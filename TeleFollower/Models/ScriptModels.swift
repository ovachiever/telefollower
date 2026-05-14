import Foundation

struct TextRange: Codable, Hashable {
    var location: Int
    var length: Int

    var upperBound: Int { location + length }

    func contains(_ offset: Int) -> Bool {
        offset >= location && offset < upperBound
    }
}

enum StructuralGroupKind: String, Codable, CaseIterable, Hashable {
    case enumeration
    case parenthetical
    case rhetoricalSequence
    case parallelPattern
}

struct ScriptWord: Identifiable, Codable, Hashable {
    var id: Int
    var raw: String
    var normalized: String
    var textRange: TextRange
    var sentenceID: String
    var groupID: String?
    var itemID: String?
    var isOptional: Bool
}

struct StructuralItem: Identifiable, Codable, Hashable {
    var id: String
    var groupID: String
    var ordinal: Int
    var label: String
    var wordIDs: [Int]
    var markerTokens: [String]
    var distinguishingTokens: [String]
    var isOptional: Bool

    var firstWordID: Int? { wordIDs.min() }
    var lastWordID: Int? { wordIDs.max() }
}

struct StructuralGroup: Identifiable, Codable, Hashable {
    var id: String
    var sentenceID: String
    var kind: StructuralGroupKind
    var wordIDs: [Int]
    var itemIDs: [String]
    var exitWordIDs: [Int]
    var isOptional: Bool

    var firstWordID: Int? { wordIDs.min() }
    var lastWordID: Int? { wordIDs.max() }
}

struct StructuralSentence: Identifiable, Codable, Hashable {
    var id: String
    var text: String
    var textRange: TextRange
    var wordIDs: [Int]
    var groupIDs: [String]
    var isAnchor: Bool
    var beatIndex: Int
    var embedding: [Double]?

    var firstWordID: Int? { wordIDs.min() }
    var lastWordID: Int? { wordIDs.max() }
}

struct StructuralScript: Identifiable, Codable, Hashable {
    var id: String { contentHash }
    var version: Int
    var contentHash: String
    var originalText: String
    var words: [ScriptWord]
    var sentences: [StructuralSentence]
    var groups: [StructuralGroup]
    var items: [StructuralItem]
    var anchorSentenceIDs: [String]
    var keyterms: [String]
    var provider: String
    var degradedReason: String?
    var createdAt: Date

    static let currentVersion = 1

    func word(id: Int) -> ScriptWord? {
        guard id >= 0, id < words.count else { return nil }
        return words[id]
    }

    func sentence(id: String?) -> StructuralSentence? {
        guard let id else { return nil }
        return sentences.first { $0.id == id }
    }

    func group(id: String?) -> StructuralGroup? {
        guard let id else { return nil }
        return groups.first { $0.id == id }
    }

    func item(id: String?) -> StructuralItem? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    func sentence(containingWordID wordID: Int) -> StructuralSentence? {
        sentences.first { $0.wordIDs.contains(wordID) }
    }

    func nextGroup(after wordID: Int) -> StructuralGroup? {
        groups
            .filter { ($0.lastWordID ?? -1) >= wordID }
            .sorted { ($0.firstWordID ?? Int.max) < ($1.firstWordID ?? Int.max) }
            .first
    }

    func nextWords(after wordID: Int, limit: Int) -> [ScriptWord] {
        let start = max(0, wordID + 1)
        guard start < words.count else { return [] }
        return Array(words[start..<min(words.count, start + limit)])
    }
}
