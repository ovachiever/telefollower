import Foundation

struct TranscriptWord: Codable, Hashable, Identifiable {
    var id: UUID
    var word: String
    var start: TimeInterval
    var end: TimeInterval
    var confidence: Double

    init(id: UUID = UUID(), word: String, start: TimeInterval, end: TimeInterval, confidence: Double) {
        self.id = id
        self.word = word
        self.start = start
        self.end = end
        self.confidence = confidence
    }

    var normalized: String {
        TextNormalizer.normalizeToken(word)
    }
}

struct TranscriptionEvent: Identifiable, Codable, Hashable {
    var id: UUID
    var transcript: String
    var words: [TranscriptWord]
    var isFinal: Bool
    var speechFinal: Bool
    var receivedAt: Date

    init(
        id: UUID = UUID(),
        transcript: String,
        words: [TranscriptWord],
        isFinal: Bool,
        speechFinal: Bool,
        receivedAt: Date = Date()
    ) {
        self.id = id
        self.transcript = transcript
        self.words = words
        self.isFinal = isFinal
        self.speechFinal = speechFinal
        self.receivedAt = receivedAt
    }

    var highConfidenceWords: [TranscriptWord] {
        words.filter { $0.confidence >= AlignmentTuning.minimumUsefulWordConfidence }
    }

    var normalizedText: String {
        words.map(\.normalized).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct TangentCapture: Identifiable, Codable, Hashable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date?
    var transcript: String

    init(id: UUID = UUID(), startedAt: Date = Date(), endedAt: Date? = nil, transcript: String = "") {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.transcript = transcript
    }
}
