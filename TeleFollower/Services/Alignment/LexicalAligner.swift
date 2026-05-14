import Foundation

struct LexicalAlignmentResult: Hashable {
    var matchedScriptWordIndex: Int
    var score: Double
    var matchedCount: Int
    var reason: String
}

enum LexicalAligner {
    static func bestForwardMatch(
        transcriptWords: [TranscriptWord],
        scriptWords: [ScriptWord],
        cursorWordIndex: Int,
        window: Int = AlignmentTuning.forwardWindowWords
    ) -> LexicalAlignmentResult? {
        let candidates = scriptWords
            .filter { $0.id > cursorWordIndex && $0.id <= cursorWordIndex + window }
        guard !candidates.isEmpty else { return nil }
        let transcript = transcriptWords.filter { $0.confidence >= AlignmentTuning.minimumUsefulWordConfidence }
        guard !transcript.isEmpty else { return nil }

        var best: LexicalAlignmentResult?
        for prefixLength in 1...candidates.count {
            let scriptPrefix = Array(candidates.prefix(prefixLength))
            let score = sequenceScore(transcript: transcript, script: scriptPrefix)
            let normalized = score / Double(max(1, scriptPrefix.count))
            let exactMatches = matchedTokenCount(transcript: transcript, script: scriptPrefix)
            let result = LexicalAlignmentResult(
                matchedScriptWordIndex: scriptPrefix.last?.id ?? cursorWordIndex,
                score: normalized,
                matchedCount: exactMatches,
                reason: "lexical forward score \(String(format: "%.2f", normalized))"
            )
            if best == nil || result.score > best!.score {
                best = result
            }
        }
        guard let best, best.score >= 0.62, best.matchedCount >= min(3, transcript.count) else { return nil }
        return best
    }

    static func recoveryMatch(
        transcriptWords: [TranscriptWord],
        scriptWords: [ScriptWord],
        cursorWordIndex: Int
    ) -> Int {
        let candidates = scriptWords
            .filter { $0.id > cursorWordIndex && $0.id <= cursorWordIndex + 20 }
            .map(\.normalized)
        guard !candidates.isEmpty else { return 0 }
        let transcript = transcriptWords
            .filter { $0.confidence >= AlignmentTuning.minimumUsefulWordConfidence }
            .map(\.normalized)
        var count = 0
        for token in transcript where candidates.contains(token) {
            count += 1
        }
        return count
    }

    static func backwardRereadMatch(
        transcriptWords: [TranscriptWord],
        scriptWords: [ScriptWord],
        cursorWordIndex: Int
    ) -> Int? {
        guard cursorWordIndex > 0 else { return nil }
        let lower = max(0, cursorWordIndex - AlignmentTuning.backwardWindowWords)
        let candidates = scriptWords.filter { $0.id >= lower && $0.id < cursorWordIndex }
        let transcriptTokens = transcriptWords
            .filter { $0.confidence >= AlignmentTuning.minimumUsefulWordConfidence }
            .map(\.normalized)
        guard transcriptTokens.count >= 3 else { return nil }
        for candidate in candidates.reversed() {
            let window = scriptWords.filter { $0.id >= candidate.id && $0.id < min(scriptWords.count, candidate.id + transcriptTokens.count + 2) }
            let matches = matchedTokenCount(transcriptTokens: transcriptTokens, scriptTokens: window.map(\.normalized))
            if matches >= min(3, transcriptTokens.count) {
                return candidate.id
            }
        }
        return nil
    }

    static func tokenScore(transcript: TranscriptWord, script: ScriptWord) -> Double {
        let confidenceWeight = confidenceWeight(transcript.confidence)
        if transcript.normalized == script.normalized {
            return 1.0 * confidenceWeight
        }
        if TextNormalizer.stem(transcript.normalized) == TextNormalizer.stem(script.normalized) {
            return 0.55 * confidenceWeight
        }
        if TextNormalizer.phoneticKey(transcript.normalized) == TextNormalizer.phoneticKey(script.normalized) {
            return 0.35 * confidenceWeight
        }
        return -0.18
    }

    private static func sequenceScore(transcript: [TranscriptWord], script: [ScriptWord]) -> Double {
        let rows = transcript.count + 1
        let cols = script.count + 1
        var matrix = Array(repeating: Array(repeating: 0.0, count: cols), count: rows)

        for row in 1..<rows {
            matrix[row][0] = matrix[row - 1][0] - 0.08
        }
        for col in 1..<cols {
            matrix[0][col] = matrix[0][col - 1] - 0.28
        }

        for row in 1..<rows {
            for col in 1..<cols {
                let match = matrix[row - 1][col - 1] + tokenScore(transcript: transcript[row - 1], script: script[col - 1])
                let insertion = matrix[row - 1][col] - 0.08
                let deletion = matrix[row][col - 1] - 0.28
                matrix[row][col] = max(match, insertion, deletion)
            }
        }
        return matrix[rows - 1][cols - 1]
    }

    private static func matchedTokenCount(transcript: [TranscriptWord], script: [ScriptWord]) -> Int {
        matchedTokenCount(transcriptTokens: transcript.map(\.normalized), scriptTokens: script.map(\.normalized))
    }

    private static func matchedTokenCount(transcriptTokens: [String], scriptTokens: [String]) -> Int {
        var matches = 0
        var remainingScriptTokens = scriptTokens
        for token in transcriptTokens where !token.isEmpty {
            if let index = remainingScriptTokens.firstIndex(of: token) {
                matches += 1
                remainingScriptTokens.remove(at: index)
            }
        }
        return matches
    }

    private static func confidenceWeight(_ confidence: Double) -> Double {
        if confidence >= AlignmentTuning.fullWeightConfidence { return 1.0 }
        if confidence < AlignmentTuning.minimumUsefulWordConfidence { return 0.1 }
        return 0.35 + ((confidence - AlignmentTuning.minimumUsefulWordConfidence) / 0.20) * 0.65
    }
}
