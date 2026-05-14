import Foundation

enum TextNormalizer {
    static let tokenPattern = #"[A-Za-z0-9]+(?:['’\-][A-Za-z0-9]+)?"#

    static func normalizeToken(_ token: String) -> String {
        token
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }

    static func tokenize(_ text: String) -> [String] {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let regex = try? NSRegularExpression(pattern: tokenPattern) else { return [] }
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).map { normalizeToken(String(text[$0])) }
        }.filter { !$0.isEmpty }
    }

    static func wordRanges(in text: String) -> [(raw: String, range: TextRange)] {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let regex = try? NSRegularExpression(pattern: tokenPattern) else { return [] }
        return regex.matches(in: text, range: range).compactMap { match in
            guard let swiftRange = Range(match.range, in: text) else { return nil }
            return (String(text[swiftRange]), TextRange(location: match.range.location, length: match.range.length))
        }
    }

    static func stem(_ token: String) -> String {
        var value = normalizeToken(token)
        for suffix in ["ingly", "edly", "ing", "edly", "ed", "ies", "s"] where value.count > suffix.count + 3 {
            if value.hasSuffix(suffix) {
                if suffix == "ies" {
                    value.removeLast(3)
                    value.append("y")
                } else {
                    value.removeLast(suffix.count)
                }
                break
            }
        }
        return value
    }

    static func phoneticKey(_ token: String) -> String {
        let value = normalizeToken(token)
        guard let first = value.first else { return "" }
        let consonants = value.dropFirst().filter { !"aeiouyhw".contains($0) }
        return String(first) + String(consonants.prefix(5))
    }

    static func distinctiveTerms(from text: String, limit: Int = 50) -> [String] {
        let stop: Set<String> = [
            "the", "and", "that", "this", "with", "from", "your", "you", "for", "are", "but", "not",
            "its", "it's", "into", "about", "there", "their", "then", "than", "through", "because"
        ]
        let rawWords = wordRanges(in: text).map(\.raw)
        var counts: [String: Int] = [:]
        var preferredCase: [String: String] = [:]
        for raw in rawWords {
            let normalized = normalizeToken(raw)
            guard normalized.count >= 5, !stop.contains(normalized) else { continue }
            counts[normalized, default: 0] += 1
            if preferredCase[normalized] == nil || raw.first?.isUppercase == true {
                preferredCase[normalized] = raw
            }
        }
        return counts
            .sorted { lhs, rhs in
                if lhs.value == rhs.value { return lhs.key < rhs.key }
                return lhs.value > rhs.value
            }
            .prefix(limit)
            .compactMap { preferredCase[$0.key] }
    }
}
