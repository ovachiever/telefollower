import Foundation

protocol DeepgramStreamingClientDelegate: AnyObject {
    func deepgramClient(_ client: DeepgramStreamingClient, didReceive event: TranscriptionEvent)
    func deepgramClient(_ client: DeepgramStreamingClient, didChangeStatus status: String)
    func deepgramClient(_ client: DeepgramStreamingClient, didFail error: Error)
}

final class DeepgramStreamingClient: NSObject {
    weak var delegate: DeepgramStreamingClientDelegate?

    private var session: URLSession!
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var keepAliveTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var isStopping = false
    private var reconnectAttempt = 0
    private var configuration: Configuration?

    override init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func start(apiKey: String, settings: AppSettings, keyterms: [String]) {
        isStopping = false
        configuration = Configuration(apiKey: apiKey, settings: settings, keyterms: keyterms)
        connect()
    }

    @discardableResult
    func sendAudio(_ data: Data) -> Bool {
        guard let task, task.state == .running else { return false }
        task.send(.data(data)) { [weak self] error in
            guard let self, let error else { return }
            self.delegate?.deepgramClient(self, didFail: error)
        }
        return true
    }

    func stop() {
        isStopping = true
        reconnectTask?.cancel()
        receiveTask?.cancel()
        keepAliveTask?.cancel()
        sendControl(["type": "Finalize"])
        sendControl(["type": "CloseStream"])
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        delegate?.deepgramClient(self, didChangeStatus: "Disconnected")
    }

    private func connect() {
        guard let configuration else { return }
        reconnectTask?.cancel()
        var request = URLRequest(url: configuration.url)
        request.setValue("Token \(configuration.apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30
        let task = session.webSocketTask(with: request)
        self.task = task
        delegate?.deepgramClient(self, didChangeStatus: "Connecting to Deepgram")
        task.resume()
        receiveLoop()
        keepAliveLoop()
    }

    private func receiveLoop() {
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, !self.isStopping {
                do {
                    guard let message = try await self.task?.receive() else { break }
                    try self.handle(message: message)
                } catch {
                    if !self.isStopping {
                        self.delegate?.deepgramClient(self, didFail: error)
                        self.scheduleReconnect()
                    }
                    break
                }
            }
        }
    }

    private func keepAliveLoop() {
        keepAliveTask?.cancel()
        keepAliveTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, !self.isStopping {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                self.sendControl(["type": "KeepAlive"])
            }
        }
    }

    private func handle(message: URLSessionWebSocketTask.Message) throws {
        let data: Data
        switch message {
        case .data(let payload):
            data = payload
        case .string(let string):
            data = Data(string.utf8)
        @unknown default:
            return
        }
        guard let root = try? JSONDecoder().decode(DeepgramRoot.self, from: data) else { return }
        switch root.type {
        case "Results", nil:
            if let event = root.toTranscriptionEvent() {
                delegate?.deepgramClient(self, didReceive: event)
            }
        case "Metadata":
            delegate?.deepgramClient(self, didChangeStatus: "Deepgram stream configured")
        case "SpeechStarted":
            delegate?.deepgramClient(self, didChangeStatus: "Speech started")
        case "UtteranceEnd":
            delegate?.deepgramClient(self, didChangeStatus: "Utterance end")
        case "Error":
            delegate?.deepgramClient(self, didFail: NetworkError.malformedPayload(root.message ?? "Deepgram error"))
        default:
            break
        }
    }

    private func sendControl(_ payload: [String: String]) {
        guard let task, task.state == .running,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let string = String(data: data, encoding: .utf8) else { return }
        task.send(.string(string)) { _ in }
    }

    private func scheduleReconnect() {
        guard !isStopping, let configuration else { return }
        reconnectAttempt += 1
        let delay = min(12.0, pow(2.0, Double(reconnectAttempt)) * 0.5)
        delegate?.deepgramClient(self, didChangeStatus: "Reconnecting in \(String(format: "%.1f", delay))s")
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled, !self.isStopping else { return }
            self.configuration = configuration
            self.connect()
        }
    }
}

extension DeepgramStreamingClient: URLSessionWebSocketDelegate {
    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        reconnectAttempt = 0
        delegate?.deepgramClient(self, didChangeStatus: "Deepgram stream ready")
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        if !isStopping {
            scheduleReconnect()
        }
    }
}

private struct Configuration {
    var apiKey: String
    var settings: AppSettings
    var keyterms: [String]

    var url: URL {
        var components = URLComponents(string: "wss://api.deepgram.com/v1/listen")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "model", value: settings.deepgramModel),
            URLQueryItem(name: "language", value: settings.language),
            URLQueryItem(name: "encoding", value: "linear16"),
            URLQueryItem(name: "sample_rate", value: "16000"),
            URLQueryItem(name: "channels", value: "1"),
            URLQueryItem(name: "interim_results", value: "true"),
            URLQueryItem(name: "smart_format", value: "false"),
            URLQueryItem(name: "endpointing", value: "300"),
            URLQueryItem(name: "utterance_end_ms", value: "1200"),
            URLQueryItem(name: "vad_events", value: "true")
        ]
        items.append(contentsOf: keyterms.prefix(50).map { URLQueryItem(name: "keyterm", value: $0) })
        components.queryItems = items
        return components.url!
    }
}

private struct DeepgramRoot: Codable {
    struct Channel: Codable {
        var alternatives: [Alternative]
    }

    struct Alternative: Codable {
        var transcript: String?
        var confidence: Double?
        var words: [Word]?
    }

    struct Word: Codable {
        var word: String
        var start: Double?
        var end: Double?
        var confidence: Double?
        var punctuated_word: String?
    }

    var type: String?
    var channel: Channel?
    var is_final: Bool?
    var speech_final: Bool?
    var message: String?

    func toTranscriptionEvent() -> TranscriptionEvent? {
        guard let alternative = channel?.alternatives.first else { return nil }
        let transcript = alternative.transcript ?? ""
        let words = (alternative.words ?? []).map {
            TranscriptWord(
                word: $0.punctuated_word ?? $0.word,
                start: $0.start ?? 0,
                end: $0.end ?? 0,
                confidence: $0.confidence ?? alternative.confidence ?? 0.0
            )
        }
        guard !transcript.isEmpty || !words.isEmpty else { return nil }
        return TranscriptionEvent(
            transcript: transcript,
            words: words,
            isFinal: is_final ?? false,
            speechFinal: speech_final ?? false
        )
    }
}
