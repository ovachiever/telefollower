import Foundation

struct AppSettings: Codable, Hashable {
    var fontSize: Double = 34
    var lineHeightMultiple: Double = 1.25
    var readAheadWords: Int = 16
    var vadThreshold: Float = 0.012
    var vadHangoverMilliseconds: Int = 450
    var deepgramModel: String = "nova-3"
    var language: String = "en-US"
    var openAIModel: String = "gpt-4.1"
    var embeddingModel: String = "text-embedding-3-small"
    var startStopHotkeyEnabled: Bool = true
    var presentationHotkeyEnabled: Bool = true
}

struct RuntimeStatus: Hashable {
    var listening: Bool = false
    var tangentMode: Bool = false
    var presentationMode: Bool = false
    var preprocessing: String = "No script loaded"
    var transcription: String = "Idle"
    var alignment: String = AlignmentMode.tracking.rawValue
    var degradedReason: String?
    var lastError: String?
}
