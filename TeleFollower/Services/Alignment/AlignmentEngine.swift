import Foundation

final class AlignmentEngine {
    private(set) var script: StructuralScript
    private(set) var cursor: StructuralCursor
    private(set) var mode: AlignmentMode = .tracking
    private(set) var lastDecision: AlignmentDecision?
    private var lastAdvanceAt = Date()
    private var recoveryMatches = 0
    private var parkedTranscript: [TranscriptWord] = []

    init(script: StructuralScript, cursor: StructuralCursor = .start) {
        self.script = script
        self.cursor = cursor
        if let sentence = script.sentence(containingWordID: max(0, cursor.committedWordIndex)) {
            self.cursor.blockID = sentence.id
        }
    }

    func relocate(to wordID: Int, reason: String = "manual relocation") -> AlignmentDecision {
        let clamped = min(max(-1, wordID), script.words.count - 1)
        cursor.committedWordIndex = clamped
        cursor.provisionalWordIndex = clamped
        cursor.updatedAt = Date()
        cursor.blockID = script.sentence(containingWordID: max(0, clamped))?.id
        cursor.groupID = script.word(id: max(0, clamped))?.groupID
        cursor.itemID = script.word(id: max(0, clamped))?.itemID
        cursor.wordOffset = 0
        mode = .tracking
        lastAdvanceAt = Date()
        let decision = AlignmentDecision(
            mode: mode,
            previousWordIndex: clamped,
            committedWordIndex: clamped,
            provisionalWordIndex: clamped,
            confidence: 1.0,
            reason: reason,
            timestamp: Date()
        )
        lastDecision = decision
        return decision
    }

    func ingest(
        event: TranscriptionEvent,
        semanticEmbedding: [Double]? = nil
    ) -> AlignmentDecision {
        let previous = cursor.committedWordIndex
        let usefulWords = event.words.filter { $0.confidence >= AlignmentTuning.minimumUsefulWordConfidence }

        if let rereadWord = LexicalAligner.backwardRereadMatch(
            transcriptWords: usefulWords,
            scriptWords: script.words,
            cursorWordIndex: cursor.committedWordIndex
        ) {
            return move(to: rereadWord, provisional: rereadWord, confidence: 0.74, reason: "tight-window reread", previous: previous)
        }

        switch mode {
        case .tracking:
            return handleTracking(words: usefulWords, event: event, previous: previous)
        case .groupInterior:
            return handleGroupInterior(words: usefulWords, event: event, previous: previous)
        case .parked:
            return handleParked(words: usefulWords, event: event, semanticEmbedding: semanticEmbedding, previous: previous)
        case .searching:
            return handleSearching(words: usefulWords, event: event, semanticEmbedding: semanticEmbedding, previous: previous)
        case .jumping:
            mode = .recovering
            recoveryMatches = 0
            return hold(reason: "jump committed; entering recovery", previous: previous, provisional: cursor.provisionalWordIndex)
        case .recovering:
            return handleRecovering(words: usefulWords, previous: previous)
        }
    }

    private func handleTracking(words: [TranscriptWord], event: TranscriptionEvent, previous: Int) -> AlignmentDecision {
        if shouldEnterGroupInterior() {
            mode = .groupInterior
            return handleGroupInterior(words: words, event: event, previous: previous)
        }

        if let lexical = LexicalAligner.bestForwardMatch(
            transcriptWords: words,
            scriptWords: script.words,
            cursorWordIndex: cursor.committedWordIndex
        ), let approvedTarget = structurallyApprovedTarget(for: lexical.matchedScriptWordIndex) {
            return move(
                to: event.isFinal ? approvedTarget : cursor.committedWordIndex,
                provisional: approvedTarget,
                confidence: min(0.98, lexical.score),
                reason: lexical.reason,
                previous: previous
            )
        }

        if let jump = jumpMatchDecision(words: words, event: event, previous: previous, reason: "back on script ahead") {
            return jump
        }

        return parkIfNeeded(words: words, previous: previous, reason: "no structurally approved forward match")
    }

    private func handleGroupInterior(words: [TranscriptWord], event: TranscriptionEvent, previous: Int) -> AlignmentDecision {
        guard let group = activeOrNextGroup() else {
            mode = .tracking
            return handleTracking(words: words, event: event, previous: previous)
        }
        cursor.groupID = group.id
        let transcriptTokens = words.map(\.normalized)
        let candidateItems = group.itemIDs
            .compactMap { script.item(id: $0) }
            .filter { ($0.lastWordID ?? -1) > cursor.committedWordIndex }

        if let item = verifiedGroupItem(from: candidateItems, transcriptTokens: transcriptTokens) {
            let last = item.lastWordID ?? cursor.committedWordIndex
            cursor.itemID = item.id
            mode = .groupInterior
            return move(
                to: event.isFinal ? last : cursor.committedWordIndex,
                provisional: last,
                confidence: 0.88,
                reason: "group item verified by distinguishing content",
                previous: previous
            )
        }

        if verifiedGroupExit(group: group, transcriptTokens: transcriptTokens) {
            let target = group.exitWordIDs.last ?? group.lastWordID ?? cursor.committedWordIndex
            mode = .tracking
            cursor.groupID = nil
            cursor.itemID = nil
            return move(
                to: event.isFinal ? target : cursor.committedWordIndex,
                provisional: target,
                confidence: 0.86,
                reason: "group exit verified by post-group suffix",
                previous: previous
            )
        }

        if let jump = jumpMatchDecision(words: words, event: event, previous: previous, reason: "skipped out of group") {
            return jump
        }

        mode = .groupInterior
        return parkIfNeeded(words: words, previous: previous, reason: "inside group; markers alone ignored")
    }

    private func handleParked(
        words: [TranscriptWord],
        event: TranscriptionEvent,
        semanticEmbedding: [Double]?,
        previous: Int
    ) -> AlignmentDecision {
        parkedTranscript.append(contentsOf: words)
        if shouldEnterGroupInterior() {
            mode = .groupInterior
            return handleGroupInterior(words: words, event: event, previous: previous)
        }
        if let lexical = LexicalAligner.bestForwardMatch(
            transcriptWords: words,
            scriptWords: script.words,
            cursorWordIndex: cursor.committedWordIndex
        ), let approvedTarget = structurallyApprovedTarget(for: lexical.matchedScriptWordIndex) {
            mode = .tracking
            return move(
                to: event.isFinal ? approvedTarget : cursor.committedWordIndex,
                provisional: approvedTarget,
                confidence: min(0.94, lexical.score),
                reason: "parked local return: \(lexical.reason)",
                previous: previous
            )
        }
        if let jump = jumpMatchDecision(words: words, event: event, previous: previous, reason: "parked return ahead") {
            return jump
        }
        if Date().timeIntervalSince(lastAdvanceAt) >= AlignmentTuning.searchingAfterSeconds {
            mode = .searching
            return handleSearching(words: words, event: event, semanticEmbedding: semanticEmbedding, previous: previous)
        }
        return hold(reason: "parked", previous: previous, provisional: cursor.provisionalWordIndex)
    }

    private func handleSearching(
        words: [TranscriptWord],
        event: TranscriptionEvent,
        semanticEmbedding: [Double]?,
        previous: Int
    ) -> AlignmentDecision {
        parkedTranscript.append(contentsOf: words)
        if let jump = jumpMatchDecision(words: words, event: event, previous: previous, reason: "search return ahead") {
            return jump
        }
        if let semanticEmbedding {
            let wordCount = parkedTranscript.count
            let match = SemanticIndex(script: script).bestMatch(for: semanticEmbedding, wordCount: wordCount)
            if let match,
               match.score >= AlignmentTuning.semanticJumpThreshold,
               match.margin >= AlignmentTuning.semanticJumpMargin,
               let sentence = script.sentence(id: match.sentenceID),
               let first = sentence.firstWordID {
                mode = .jumping
                cursor.blockID = sentence.id
                cursor.groupID = nil
                cursor.itemID = nil
                parkedTranscript.removeAll(keepingCapacity: true)
                return move(
                    to: first - 1,
                    provisional: first,
                    confidence: match.score,
                    reason: "semantic phrase jump to anchor/region \(sentence.id)",
                    previous: previous
                )
            }
        }
        return hold(reason: "searching; no phrase-length semantic winner", previous: previous, provisional: cursor.provisionalWordIndex)
    }

    private func handleRecovering(words: [TranscriptWord], previous: Int) -> AlignmentDecision {
        recoveryMatches += LexicalAligner.recoveryMatch(
            transcriptWords: words,
            scriptWords: script.words,
            cursorWordIndex: cursor.committedWordIndex
        )
        if recoveryMatches >= AlignmentTuning.recoveryConfirmingMatches {
            mode = .tracking
            recoveryMatches = 0
            if let lexical = LexicalAligner.bestForwardMatch(
                transcriptWords: words,
                scriptWords: script.words,
                cursorWordIndex: cursor.committedWordIndex
            ) {
                return move(
                    to: lexical.matchedScriptWordIndex,
                    provisional: lexical.matchedScriptWordIndex,
                    confidence: 0.84,
                    reason: "recovery confirmed by lexical evidence",
                    previous: previous
                )
            }
            return hold(reason: "recovery confirmed", previous: previous, provisional: cursor.provisionalWordIndex)
        }
        return hold(reason: "recovering; waiting for confirming words", previous: previous, provisional: cursor.provisionalWordIndex)
    }

    private func jumpMatchDecision(
        words: [TranscriptWord],
        event: TranscriptionEvent,
        previous: Int,
        reason: String
    ) -> AlignmentDecision? {
        guard let lexical = LexicalAligner.bestJumpMatch(
            transcriptWords: words,
            scriptWords: script.words,
            cursorWordIndex: cursor.committedWordIndex
        ) else { return nil }

        mode = .tracking
        recoveryMatches = 0
        parkedTranscript.removeAll(keepingCapacity: true)
        return move(
            to: event.isFinal ? lexical.matchedScriptWordIndex : cursor.committedWordIndex,
            provisional: lexical.matchedScriptWordIndex,
            confidence: min(0.93, lexical.score),
            reason: "\(reason): \(lexical.reason)",
            previous: previous
        )
    }

    private func verifiedGroupItem(from items: [StructuralItem], transcriptTokens: [String]) -> StructuralItem? {
        guard !transcriptTokens.isEmpty else { return nil }
        for item in items {
            let distinguishing = Set(item.distinguishingTokens.filter { !$0.isEmpty })
            guard !distinguishing.isEmpty else { continue }
            let distinctMatches = distinguishing.filter { transcriptTokens.contains($0) }.count
            let required = max(1, min(distinguishing.count, Int(ceil(Double(distinguishing.count) * 0.5))))
            guard distinctMatches >= required else { continue }
            if item.markerTokens.isEmpty || item.markerTokens.contains(where: { marker in transcriptTokens.contains(marker) }) {
                return item
            }
        }
        return nil
    }

    private func verifiedGroupExit(group: StructuralGroup, transcriptTokens: [String]) -> Bool {
        guard !group.exitWordIDs.isEmpty else { return false }
        let suffixTokens = group.exitWordIDs.compactMap { script.word(id: $0)?.normalized }.filter { $0.count > 2 }
        guard !suffixTokens.isEmpty else { return false }
        let matches = suffixTokens.filter { transcriptTokens.contains($0) }.count
        return matches >= min(3, suffixTokens.count)
    }

    private func structurallyApprovedTarget(for target: Int) -> Int? {
        guard target > cursor.committedWordIndex else { return target }
        let crossedGroups = script.groups.filter { group in
            guard let first = group.firstWordID, let last = group.lastWordID else { return false }
            return first <= target && last > cursor.committedWordIndex
        }
        guard let firstCrossed = crossedGroups.sorted(by: { ($0.firstWordID ?? Int.max) < ($1.firstWordID ?? Int.max) }).first,
              let first = firstCrossed.firstWordID else {
            return target
        }
        let preGroupTarget = first - 1
        return preGroupTarget > cursor.committedWordIndex ? preGroupTarget : nil
    }

    private func shouldEnterGroupInterior() -> Bool {
        guard let next = activeOrNextGroup(),
              let first = next.firstWordID,
              let last = next.lastWordID else { return false }
        return cursor.committedWordIndex < last && cursor.committedWordIndex + 1 >= first
    }

    private func activeOrNextGroup() -> StructuralGroup? {
        if let active = script.group(id: cursor.groupID) {
            return active
        }
        return script.nextGroup(after: cursor.committedWordIndex + 1)
    }

    private func parkIfNeeded(words: [TranscriptWord], previous: Int, reason: String) -> AlignmentDecision {
        if !words.isEmpty {
            mode = .parked
            parkedTranscript.append(contentsOf: words)
            return hold(reason: reason, previous: previous, provisional: cursor.provisionalWordIndex)
        }
        return hold(reason: reason, previous: previous, provisional: cursor.provisionalWordIndex)
    }

    private func move(to committed: Int, provisional: Int, confidence: Double, reason: String, previous: Int) -> AlignmentDecision {
        let clampedCommitted = min(max(-1, committed), script.words.count - 1)
        let clampedProvisional = min(max(clampedCommitted, provisional), script.words.count - 1)
        cursor.committedWordIndex = clampedCommitted
        cursor.provisionalWordIndex = clampedProvisional
        cursor.updatedAt = Date()
        if let sentence = script.sentence(containingWordID: max(0, clampedProvisional)) {
            cursor.blockID = sentence.id
        }
        if let word = script.word(id: max(0, clampedProvisional)) {
            cursor.groupID = word.groupID
            cursor.itemID = word.itemID
            cursor.wordOffset = word.id - (script.sentence(containingWordID: word.id)?.firstWordID ?? word.id)
        }
        if clampedCommitted > previous {
            lastAdvanceAt = Date()
            parkedTranscript.removeAll(keepingCapacity: true)
        }
        let decision = AlignmentDecision(
            mode: mode,
            previousWordIndex: previous,
            committedWordIndex: clampedCommitted,
            provisionalWordIndex: clampedProvisional,
            confidence: confidence,
            reason: reason,
            timestamp: Date()
        )
        lastDecision = decision
        return decision
    }

    private func hold(reason: String, previous: Int, provisional: Int) -> AlignmentDecision {
        cursor.provisionalWordIndex = max(cursor.committedWordIndex, provisional)
        cursor.updatedAt = Date()
        let decision = AlignmentDecision(
            mode: mode,
            previousWordIndex: previous,
            committedWordIndex: cursor.committedWordIndex,
            provisionalWordIndex: cursor.provisionalWordIndex,
            confidence: 0,
            reason: reason,
            timestamp: Date()
        )
        lastDecision = decision
        return decision
    }
}
