import Foundation

enum ListenState: String, Hashable {
    case idle
    case starting
    case connecting
    case ready
    case streamingAudio
    case hearingSpeech
    case error

    var isActive: Bool {
        switch self {
        case .idle, .error:
            return false
        case .starting, .connecting, .ready, .streamingAudio, .hearingSpeech:
            return true
        }
    }
}

struct AppSettings: Codable, Hashable {
    var fontSize: Double = 34
    var lineHeightMultiple: Double = 1.25
    var readAheadWords: Int = 16
    var vadThreshold: Float = 0.003
    var vadHangoverMilliseconds: Int = 450
    var deepgramModel: String = "nova-3"
    var language: String = "en-US"
    var openAIModel: String = "gpt-5.5"
    var embeddingModel: String = "text-embedding-3-small"
    var startStopHotkeyEnabled: Bool = true
    var presentationHotkeyEnabled: Bool = true

    mutating func applyUsabilityMigrations() {
        if openAIModel == "gpt-4.1" {
            openAIModel = "gpt-5.5"
        }
        if abs(vadThreshold - 0.012) < 0.0001 {
            vadThreshold = 0.003
        }
    }
}

struct RuntimeStatus: Hashable {
    var listenState: ListenState = .idle
    var listening: Bool { listenState.isActive }
    var presentationMode: Bool = false
    var preprocessing: String = "No script"
    var transcription: String = "Mic off"
    var alignment: String = AlignmentMode.tracking.rawValue
    var degradedReason: String?
    var lastError: String?
}
