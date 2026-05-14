import Foundation

enum AlignmentMode: String, Codable, CaseIterable, Hashable {
    case tracking = "TRACKING"
    case groupInterior = "GROUP_INTERIOR"
    case parked = "PARKED"
    case searching = "SEARCHING"
    case jumping = "JUMPING"
    case recovering = "RECOVERING"
}

struct StructuralCursor: Codable, Hashable {
    var blockID: String?
    var groupID: String?
    var itemID: String?
    var wordOffset: Int
    var committedWordIndex: Int
    var provisionalWordIndex: Int
    var updatedAt: Date

    static let start = StructuralCursor(
        blockID: nil,
        groupID: nil,
        itemID: nil,
        wordOffset: 0,
        committedWordIndex: -1,
        provisionalWordIndex: -1,
        updatedAt: Date()
    )
}

struct AlignmentDecision: Codable, Hashable {
    var mode: AlignmentMode
    var previousWordIndex: Int
    var committedWordIndex: Int
    var provisionalWordIndex: Int
    var confidence: Double
    var reason: String
    var timestamp: Date
}

struct SemanticMatch: Codable, Hashable {
    var sentenceID: String
    var score: Double
    var margin: Double
    var wordCount: Int
}

enum AlignmentTuning {
    static let minimumUsefulWordConfidence = 0.70
    static let fullWeightConfidence = 0.90
    static let forwardWindowWords = 32
    static let backwardWindowWords = 20
    static let jumpMinimumWords = 3
    static let jumpMaximumTranscriptWords = 12
    static let jumpScoreThreshold = 0.74
    static let jumpMargin = 0.10
    static let jumpWindowSlack = 2
    static let parkedAfterSeconds: TimeInterval = 3.0
    static let searchingAfterSeconds: TimeInterval = 5.0
    static let semanticJumpMinimumWords = 15
    static let semanticJumpThreshold = 0.78
    static let semanticJumpMargin = 0.08
    static let transitionMargin = 0.12
    static let recoveryConfirmingMatches = 3
}
