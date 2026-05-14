import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings
    @Published var library: ScriptLibrary
    @Published var runtime = RuntimeStatus()
    @Published var scriptText = ""
    @Published var structuralScript: StructuralScript?
    @Published var cursor = StructuralCursor.start
    @Published var transcriptLines: [String] = []
    @Published var tangentCaptures: [TangentCapture] = []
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
    private var activeTangent: TangentCapture?
    private var currentFileURL: URL?
    private var liveEmbeddingTask: Task<[Double]?, Never>?

    init() {
        let loadedSettings = settingsStore.load(default: AppSettings())
        self.settings = loadedSettings
        self.library = libraryStore.load(default: ScriptLibrary())
        self.audioEngine = AudioCaptureEngine(settings: loadedSettings)
        audioEngine.delegate = self
        deepgramClient.delegate = self
        installHotkeys()
    }

    func openScriptPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    let text = try String(contentsOf: url, encoding: .utf8)
                    await self?.loadScript(text, fileURL: url)
                } catch {
                    self?.runtime.lastError = error.localizedDescription
                }
            }
        }
    }

    func saveScriptPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = currentFileURL?.lastPathComponent ?? "Script.txt"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try self?.scriptText.write(to: url, atomically: true, encoding: .utf8)
                    self?.currentFileURL = url
                } catch {
                    self?.runtime.lastError = error.localizedDescription
                }
            }
        }
    }

    func loadScript(_ text: String, fileURL: URL? = nil) async {
        stopListening()
        scriptText = text
        currentFileURL = fileURL
        cursor = .start
        lastDecision = nil
        transcriptLines.removeAll()
        tangentCaptures.removeAll()
        runtime.preprocessing = "Preprocessing script"
        runtime.degradedReason = nil
        let script = await processor.process(script: text, settings: settings)
        structuralScript = script
        alignmentEngine = AlignmentEngine(script: script)
        cursor = alignmentEngine?.cursor ?? .start
        runtime.preprocessing = "Ready: \(script.sentences.count) sentences, \(script.groups.count) groups"
        runtime.degradedReason = script.degradedReason
        updateLibrary(script: script, fileURL: fileURL)
    }

    func toggleListening() {
        runtime.listening ? stopListening() : startListening()
    }

    func startListening() {
        guard let script = structuralScript else {
            runtime.lastError = "Load a script before listening."
            return
        }
        guard let deepgramKey = credentials.value(for: .deepgramAPIKey) else {
            runtime.lastError = "DEEPGRAM_API_KEY is missing."
            return
        }
        Task {
            let granted = await audioEngine.requestPermission()
            await MainActor.run {
                guard granted else {
                    runtime.lastError = "Microphone permission was denied."
                    return
                }
                do {
                    audioEngine.update(settings: settings)
                    deepgramClient.start(apiKey: deepgramKey, settings: settings, keyterms: script.keyterms)
                    try audioEngine.start()
                    runtime.listening = true
                    runtime.transcription = "Connecting"
                    runtime.lastError = nil
                } catch {
                    runtime.lastError = error.localizedDescription
                    runtime.listening = false
                }
            }
        }
    }

    func stopListening() {
        audioEngine.stop()
        deepgramClient.stop()
        runtime.listening = false
        runtime.transcription = "Idle"
        activeTangent = nil
        liveEmbeddingTask?.cancel()
    }

    func toggleTangentMode() {
        runtime.tangentMode.toggle()
        if runtime.tangentMode {
            activeTangent = TangentCapture()
        } else {
            finishActiveTangent()
        }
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

        if runtime.tangentMode || alignmentEngine?.mode == .parked || alignmentEngine?.mode == .searching {
            appendToTangentIfNeeded(event)
        }

        let embedding = requestLiveEmbeddingIfUseful()
        let decision = alignmentEngine?.ingest(
            event: event,
            semanticEmbedding: embedding,
            tangentMode: runtime.tangentMode
        )
        if let decision {
            apply(decision)
        }
    }

    private func requestLiveEmbeddingIfUseful() -> [Double]? {
        guard rollingFinalWords.count >= AlignmentTuning.semanticJumpMinimumWords,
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

    private func appendToTangentIfNeeded(_ event: TranscriptionEvent) {
        guard event.isFinal, !event.transcript.isEmpty else { return }
        if activeTangent == nil {
            activeTangent = TangentCapture()
        }
        var tangent = activeTangent ?? TangentCapture()
        if !tangent.transcript.isEmpty {
            tangent.transcript += " "
        }
        tangent.transcript += event.transcript
        activeTangent = tangent
    }

    private func finishActiveTangent() {
        guard var tangent = activeTangent, !tangent.transcript.isEmpty else {
            activeTangent = nil
            return
        }
        tangent.endedAt = Date()
        tangentCaptures.insert(tangent, at: 0)
        activeTangent = nil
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
            self.deepgramClient.sendAudio(data)
        }
    }

    nonisolated func audioCaptureEngine(_ engine: AudioCaptureEngine, didFail error: Error) {
        Task { @MainActor in
            self.runtime.lastError = error.localizedDescription
        }
    }
}

extension AppModel: DeepgramStreamingClientDelegate {
    nonisolated func deepgramClient(_ client: DeepgramStreamingClient, didReceive event: TranscriptionEvent) {
        Task { @MainActor in
            if let embedding = await self.pollLiveEmbeddingIfReady() {
                let decision = self.alignmentEngine?.ingest(
                    event: event,
                    semanticEmbedding: embedding,
                    tangentMode: self.runtime.tangentMode
                )
                if let decision { self.apply(decision) }
            }
            self.handleTranscriptionEvent(event)
        }
    }

    nonisolated func deepgramClient(_ client: DeepgramStreamingClient, didChangeStatus status: String) {
        Task { @MainActor in
            self.runtime.transcription = status
        }
    }

    nonisolated func deepgramClient(_ client: DeepgramStreamingClient, didFail error: Error) {
        Task { @MainActor in
            self.runtime.lastError = error.localizedDescription
            self.runtime.transcription = "Transcription error"
        }
    }
}
