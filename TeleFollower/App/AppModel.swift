import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings
    @Published var library: ScriptLibrary
    @Published var runtime = RuntimeStatus()
    @Published var scriptText = ""
    @Published var draftScriptText = ""
    @Published var isEditingScript = true
    @Published var isProcessingScript = false
    @Published var structuralScript: StructuralScript?
    @Published var cursor = StructuralCursor.start
    @Published var transcriptLines: [String] = []
    @Published var lastDecision: AlignmentDecision?
    @Published var showSettings = false

    private let settingsStore = JSONFileStore<AppSettings>(url: AppPaths.settingsFile)
    private let libraryStore = JSONFileStore<ScriptLibrary>(url: AppPaths.libraryFile)
    private let processor = ScriptProcessor()
    private let credentials = CredentialsStore()
    private let deepgramClient = DeepgramStreamingClient()
    private var audioEngine: AudioCaptureEngine
    private var alignmentEngine: AlignmentEngine?
    private var hotkeyManager: GlobalHotkeyManager?
    private var rollingFinalWords: [TranscriptWord] = []
    private var currentFileURL: URL?
    private var liveEmbeddingTask: Task<[Double]?, Never>?
    private var hasSentAudioInCurrentRun = false
    private static let scriptContentTypes: [UTType] = {
        var types: [UTType] = [.plainText, .text, .utf8PlainText]
        if let markdown = UTType(filenameExtension: "md") {
            types.append(markdown)
        }
        if let markdown = UTType(filenameExtension: "markdown") {
            types.append(markdown)
        }
        return types
    }()

    var canProcessDraft: Bool {
        !isProcessingScript && !draftScriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canStartMic: Bool {
        !isProcessingScript && (structuralScript != nil || canProcessDraft)
    }

    var micButtonTitle: String {
        runtime.listening ? "Stop" : "Start"
    }

    init() {
        let storedSettings = settingsStore.load(default: AppSettings())
        var loadedSettings = storedSettings
        loadedSettings.applyUsabilityMigrations()
        self.settings = loadedSettings
        self.library = libraryStore.load(default: ScriptLibrary())
        self.audioEngine = AudioCaptureEngine(settings: loadedSettings)
        audioEngine.delegate = self
        deepgramClient.delegate = self
        if loadedSettings != storedSettings {
            try? settingsStore.save(loadedSettings)
        }
        installHotkeys()
    }

    func newScript() {
        stopListening()
        scriptText = ""
        draftScriptText = ""
        structuralScript = nil
        alignmentEngine = nil
        currentFileURL = nil
        cursor = .start
        transcriptLines.removeAll()
        lastDecision = nil
        runtime.preprocessing = "No script"
        runtime.degradedReason = nil
        runtime.lastError = nil
        isEditingScript = true
    }

    func openScriptPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.scriptContentTypes
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    let text = try self?.scriptText(from: url) ?? ""
                    await self?.loadScript(text, fileURL: url)
                } catch {
                    self?.runtime.lastError = error.localizedDescription
                }
            }
        }
    }

    func saveScriptPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = Self.scriptContentTypes
        panel.nameFieldStringValue = currentFileURL?.lastPathComponent ?? "Script.txt"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    let text = self?.isEditingScript == true ? self?.draftScriptText : self?.scriptText
                    try text?.write(to: url, atomically: true, encoding: .utf8)
                    self?.currentFileURL = url
                } catch {
                    self?.runtime.lastError = error.localizedDescription
                }
            }
        }
    }

    func pasteScriptFromClipboard() async {
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            runtime.lastError = "Clipboard does not contain script text."
            return
        }
        await loadScript(text, fileURL: nil)
    }

    func editCurrentScript() {
        stopListening()
        draftScriptText = scriptText
        isEditingScript = true
        runtime.preprocessing = scriptText.isEmpty ? "No script" : "Editing script"
        runtime.degradedReason = nil
        runtime.lastError = nil
    }

    func draftScriptDidChange() {
        guard isEditingScript else { return }
        runtime.preprocessing = draftScriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No script" : "Editing script"
        runtime.degradedReason = nil
        runtime.lastError = nil
    }

    func commitDraftScript() async {
        guard canProcessDraft else {
            runtime.lastError = "Script is empty."
            return
        }
        await loadScript(draftScriptText, fileURL: currentFileURL)
    }

    func openRecent(_ recent: RecentScript) {
        guard let fileURL = recent.fileURL else {
            runtime.lastError = "Recent script has no file path."
            return
        }
        Task { @MainActor in
            do {
                let text = try scriptText(from: fileURL)
                await loadScript(text, fileURL: fileURL)
            } catch {
                runtime.lastError = "Could not open \(fileURL.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }

    func loadScript(_ text: String, fileURL: URL? = nil) async {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            runtime.lastError = "Script is empty."
            return
        }
        stopListening()
        scriptText = text
        draftScriptText = text
        currentFileURL = fileURL
        cursor = .start
        lastDecision = nil
        transcriptLines.removeAll()
        isEditingScript = false
        isProcessingScript = true
        runtime.preprocessing = "Preparing script"
        runtime.degradedReason = nil
        runtime.lastError = nil
        let script = processor.processFast(script: text)
        structuralScript = script
        alignmentEngine = AlignmentEngine(script: script)
        cursor = alignmentEngine?.cursor ?? .start
        runtime.preprocessing = "Ready: \(script.sentences.count) sentences, \(script.groups.count) groups"
        runtime.degradedReason = script.degradedReason
        isProcessingScript = false
        updateLibrary(script: script, fileURL: fileURL)
    }

    func toggleListening() {
        if runtime.listening {
            stopListening()
        } else {
            Task { await startListening() }
        }
    }

    func startListening() async {
        if isEditingScript || structuralScript == nil {
            await commitDraftScript()
        }
        guard !isProcessingScript else {
            return
        }
        guard let script = structuralScript else {
            runtime.lastError = "Load or paste a script before starting the mic."
            return
        }
        guard let deepgramKey = credentials.value(for: .deepgramAPIKey) else {
            runtime.lastError = "DEEPGRAM_API_KEY is missing."
            return
        }
        runtime.listenState = .starting
        runtime.transcription = "Requesting mic access"
        runtime.lastError = nil
        hasSentAudioInCurrentRun = false
        Task { @MainActor in
            let granted = await audioEngine.requestPermission()
            guard runtime.listenState == .starting else { return }
            guard granted else {
                runtime.listenState = .idle
                runtime.transcription = "Mic off"
                runtime.lastError = "Microphone permission was denied."
                return
            }
            do {
                runtime.listenState = .connecting
                runtime.transcription = "Opening Deepgram stream"
                audioEngine.update(settings: settings)
                deepgramClient.start(apiKey: deepgramKey, settings: settings, keyterms: script.keyterms)
                try audioEngine.start()
            } catch {
                deepgramClient.stop()
                runtime.lastError = error.localizedDescription
                runtime.listenState = .error
                runtime.transcription = "Mic failed"
            }
        }
    }

    func stopListening() {
        audioEngine.stop()
        deepgramClient.stop()
        runtime.listenState = .idle
        runtime.transcription = "Mic off"
        liveEmbeddingTask?.cancel()
        liveEmbeddingTask = nil
    }

    func togglePresentationMode() {
        runtime.presentationMode.toggle()
    }

    func relocateCursor(to wordID: Int) {
        guard let alignmentEngine else { return }
        let decision = alignmentEngine.relocate(to: wordID)
        apply(decision)
    }

    func persistSettings() {
        settings.applyUsabilityMigrations()
        do {
            try settingsStore.save(settings)
            audioEngine.update(settings: settings)
        } catch {
            runtime.lastError = error.localizedDescription
        }
    }

    func credentialValue(_ key: CredentialKey) -> String {
        credentials.value(for: key) ?? ""
    }

    func setCredentialValue(_ value: String, for key: CredentialKey) {
        do {
            try credentials.setValue(value, for: key)
        } catch {
            runtime.lastError = error.localizedDescription
        }
    }

    private func handleTranscriptionEvent(_ event: TranscriptionEvent) {
        if event.isFinal {
            rollingFinalWords.append(contentsOf: event.words)
            rollingFinalWords = Array(rollingFinalWords.suffix(80))
            transcriptLines.append(event.transcript)
            transcriptLines = Array(transcriptLines.suffix(12))
        }

        let embedding = requestLiveEmbeddingIfUseful()
        let decision = alignmentEngine?.ingest(
            event: event,
            semanticEmbedding: embedding
        )
        if let decision {
            apply(decision)
        }
    }

    private func requestLiveEmbeddingIfUseful() -> [Double]? {
        guard rollingFinalWords.count >= AlignmentTuning.semanticJumpMinimumWords,
              structuralScript?.sentences.contains(where: { $0.embedding?.isEmpty == false }) == true,
              let openAIKey = credentials.value(for: .openAIAPIKey),
              liveEmbeddingTask == nil else { return nil }
        let text = rollingFinalWords.suffix(28).map(\.word).joined(separator: " ")
        let model = settings.embeddingModel
        liveEmbeddingTask = Task {
            let client = OpenAIClient(apiKey: openAIKey)
            return try? await client.embeddings(for: [text], model: model).first
        }
        return nil
    }

    private func pollLiveEmbeddingIfReady() async -> [Double]? {
        guard let task = liveEmbeddingTask else { return nil }
        let vector = await task.value
        liveEmbeddingTask = nil
        return vector
    }

    private func apply(_ decision: AlignmentDecision) {
        lastDecision = decision
        cursor = alignmentEngine?.cursor ?? cursor
        runtime.alignment = decision.mode.rawValue
        if cursor.committedWordIndex >= 0, let script = structuralScript {
            updateLibrary(script: script, fileURL: currentFileURL)
        }
    }

    private func updateLibrary(script: StructuralScript, fileURL: URL?) {
        let title = fileURL?.deletingPathExtension().lastPathComponent
            ?? script.originalText.components(separatedBy: .newlines).first?.prefix(48).description
            ?? "Untitled Script"
        library.upsert(RecentScript(
            title: title,
            contentHash: script.contentHash,
            fileURL: fileURL,
            lastOpenedAt: Date(),
            lastCursor: cursor
        ))
        try? libraryStore.save(library)
    }

    private func scriptText(from url: URL) throws -> String {
        var encoding = String.Encoding.utf8
        let raw = try String(contentsOf: url, usedEncoding: &encoding)
        let fileExtension = url.pathExtension.lowercased()
        if fileExtension == "md" || fileExtension == "markdown" {
            return MarkdownScriptCleaner.plainText(from: raw)
        }
        return raw
    }

    private func applyDeepgramStatus(_ status: String) {
        switch status {
        case "Connecting to Deepgram":
            runtime.listenState = .connecting
            runtime.transcription = "Opening Deepgram stream"
        case "Deepgram stream ready":
            runtime.listenState = .ready
            runtime.transcription = "Ready: speak now"
        case "Deepgram stream configured":
            if runtime.listenState == .connecting {
                runtime.listenState = .ready
            }
            runtime.transcription = "Ready: speak now"
        case "Speech started":
            runtime.listenState = .hearingSpeech
            runtime.transcription = "Hearing speech"
        case "Utterance end":
            runtime.listenState = .ready
            runtime.transcription = "Ready for next line"
        case "Disconnected":
            if runtime.listenState != .idle {
                runtime.listenState = .idle
                runtime.transcription = "Mic off"
            }
        default:
            if status.hasPrefix("Reconnecting") {
                runtime.listenState = .connecting
                runtime.transcription = status
            } else {
                runtime.transcription = status
            }
        }
    }

    private func installHotkeys() {
        hotkeyManager = GlobalHotkeyManager()
        hotkeyManager?.registerDefaults(
            startStop: { [weak self] in
                Task { @MainActor in self?.toggleListening() }
            },
            presentation: { [weak self] in
                Task { @MainActor in self?.togglePresentationMode() }
            }
        )
    }
}

extension AppModel: AudioCaptureEngineDelegate {
    nonisolated func audioCaptureEngine(_ engine: AudioCaptureEngine, didCapturePCM16 data: Data) {
        Task { @MainActor in
            let sent = self.deepgramClient.sendAudio(data)
            if sent && !self.hasSentAudioInCurrentRun {
                self.hasSentAudioInCurrentRun = true
                if self.runtime.listenState == .ready || self.runtime.listenState == .connecting {
                    self.runtime.listenState = .streamingAudio
                    self.runtime.transcription = "Mic audio streaming"
                }
            }
        }
    }

    nonisolated func audioCaptureEngine(_ engine: AudioCaptureEngine, didFail error: Error) {
        Task { @MainActor in
            self.runtime.lastError = error.localizedDescription
            self.runtime.listenState = .error
            self.runtime.transcription = "Mic failed"
        }
    }
}

extension AppModel: DeepgramStreamingClientDelegate {
    nonisolated func deepgramClient(_ client: DeepgramStreamingClient, didReceive event: TranscriptionEvent) {
        Task { @MainActor in
            if let embedding = await self.pollLiveEmbeddingIfReady() {
                let decision = self.alignmentEngine?.ingest(
                    event: event,
                    semanticEmbedding: embedding
                )
                if let decision { self.apply(decision) }
            }
            self.handleTranscriptionEvent(event)
        }
    }

    nonisolated func deepgramClient(_ client: DeepgramStreamingClient, didChangeStatus status: String) {
        Task { @MainActor in
            self.applyDeepgramStatus(status)
        }
    }

    nonisolated func deepgramClient(_ client: DeepgramStreamingClient, didFail error: Error) {
        Task { @MainActor in
            self.audioEngine.stop()
            self.deepgramClient.stop()
            self.runtime.lastError = error.localizedDescription
            self.runtime.listenState = .error
            self.runtime.transcription = "Stopped: transcription error"
        }
    }
}
