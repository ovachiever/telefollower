import Foundation

struct SemanticIndex {
    var script: StructuralScript

    func bestMatch(for embedding: [Double], wordCount: Int) -> SemanticMatch? {
        guard wordCount >= AlignmentTuning.semanticJumpMinimumWords, !embedding.isEmpty else { return nil }
        var scored: [(sentence: StructuralSentence, score: Double)] = []
        for sentence in script.sentences {
            guard let vector = sentence.embedding, !vector.isEmpty else { continue }
            scored.append((sentence, cosine(embedding, vector) + (sentence.isAnchor ? 0.03 : 0.0)))
        }
        let sorted = scored.sorted { $0.score > $1.score }
        guard let best = sorted.first else { return nil }
        let second = sorted.dropFirst().first?.score ?? 0
        return SemanticMatch(
            sentenceID: best.sentence.id,
            score: best.score,
            margin: best.score - second,
            wordCount: wordCount
        )
    }

    private func cosine(_ lhs: [Double], _ rhs: [Double]) -> Double {
        let count = min(lhs.count, rhs.count)
        guard count > 0 else { return 0 }
        var dot = 0.0
        var left = 0.0
        var right = 0.0
        for index in 0..<count {
            dot += lhs[index] * rhs[index]
            left += lhs[index] * lhs[index]
            right += rhs[index] * rhs[index]
        }
        guard left > 0, right > 0 else { return 0 }
        return dot / (sqrt(left) * sqrt(right))
    }
}
