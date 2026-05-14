import Foundation

final class ScriptProcessor {
    private let cacheStore: ScriptCacheStore
    private let credentials: CredentialsStore

    init(cacheStore: ScriptCacheStore = ScriptCacheStore(), credentials: CredentialsStore = CredentialsStore()) {
        self.cacheStore = cacheStore
        self.credentials = credentials
    }

    func processFast(script text: String) -> StructuralScript {
        let hash = Hashing.sha256Hex(text)
        let annotation = HeuristicScriptAnnotator().annotate(text)
        var structuralScript = ScriptStructureBuilder.build(
            text: text,
            contentHash: hash,
            annotation: annotation,
            provider: "local-heuristic",
            degradedReason: nil
        )
        do {
            try cacheStore.save(structuralScript)
        } catch {
            structuralScript.degradedReason = "Cache write failed: \(error.localizedDescription)"
        }
        return structuralScript
    }

    func process(script text: String, settings: AppSettings) async -> StructuralScript {
        let hash = Hashing.sha256Hex(text)
        if let cached = cacheStore.cachedScript(for: hash), cached.version == StructuralScript.currentVersion {
            return cached
        }

        let localAnnotation = HeuristicScriptAnnotator().annotate(text)
        var provider = "local-heuristic"
        var degradedReason: String?
        var annotation = localAnnotation
        var embeddings: [[Double]] = []
        let openAIKey = credentials.value(for: .openAIAPIKey)

        if let openAIKey {
            let client = OpenAIClient(apiKey: openAIKey)
            do {
                let llmAnnotation = try await client.preprocess(script: text, model: settings.openAIModel)
                if ScriptStructureBuilder.annotationLooksUsable(llmAnnotation, for: text) {
                    annotation = llmAnnotation
                    provider = "openai:\(settings.openAIModel)"
                } else {
                    degradedReason = "OpenAI preprocessing returned unusable offsets; local structural segmentation is active."
                }
            } catch {
                degradedReason = "OpenAI preprocessing failed: \(error.localizedDescription). Local structural segmentation is active."
            }

            do {
                let sentenceTexts = annotation.sentences.map { sentence in
                    ScriptStructureBuilder.substring(text, start: sentence.startChar, end: sentence.endChar)
                }
                embeddings = try await client.embeddings(for: sentenceTexts, model: settings.embeddingModel)
            } catch {
                let prefix = degradedReason.map { "\($0) " } ?? ""
                degradedReason = "\(prefix)Sentence embeddings unavailable: \(error.localizedDescription)."
            }
        } else {
            degradedReason = "OPENAI_API_KEY is missing; local structural segmentation and lexical alignment are active."
        }

        var structuralScript = ScriptStructureBuilder.build(
            text: text,
            contentHash: hash,
            annotation: annotation,
            provider: provider,
            degradedReason: degradedReason
        )

        if embeddings.count == structuralScript.sentences.count {
            for index in structuralScript.sentences.indices {
                structuralScript.sentences[index].embedding = embeddings[index]
            }
        }

        do {
            try cacheStore.save(structuralScript)
        } catch {
            structuralScript.degradedReason = [structuralScript.degradedReason, "Cache write failed: \(error.localizedDescription)"]
                .compactMap { $0 }
                .joined(separator: " ")
        }
        return structuralScript
    }
}

struct HeuristicScriptAnnotator {
    func annotate(_ text: String) -> LLMAnnotatedScript {
        let sentenceRanges = splitSentences(text)
        let sentences = sentenceRanges.enumerated().map { index, range in
            let groups = detectGroups(in: text, sentenceRange: range, sentenceIndex: index)
            let sentenceText = ScriptStructureBuilder.substring(text, start: range.location, end: range.upperBound)
            return LLMAnnotatedScript.Sentence(
                id: "s\(index)",
                startChar: range.location,
                endChar: range.upperBound,
                isAnchor: isAnchor(sentenceText: sentenceText, index: index),
                beatIndex: index,
                groups: groups
            )
        }
        return LLMAnnotatedScript(sentences: sentences, keyterms: TextNormalizer.distinctiveTerms(from: text))
    }

    private func splitSentences(_ text: String) -> [TextRange] {
        let nsText = text as NSString
        let length = nsText.length
        guard length > 0 else { return [] }

        var ranges: [TextRange] = []
        var start = 0
        var index = 0

        func trimAndAppend(until end: Int) {
            var lower = start
            var upper = end
            while lower < upper, CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(nsText.character(at: lower))!) {
                lower += 1
            }
            while upper > lower, CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(nsText.character(at: upper - 1))!) {
                upper -= 1
            }
            if upper > lower {
                ranges.append(TextRange(location: lower, length: upper - lower))
            }
            start = end
        }

        while index < length {
            let scalar = UnicodeScalar(nsText.character(at: index))
            let char = scalar.map(Character.init)
            let next = index + 1 < length ? UnicodeScalar(nsText.character(at: index + 1)).map(Character.init) : nil
            if char == "\n", next == "\n" {
                trimAndAppend(until: index)
                start = min(length, index + 2)
                index += 2
                continue
            }
            if char == "." || char == "!" || char == "?" {
                let isEllipsis = index + 2 < length && nsText.substring(with: NSRange(location: index, length: min(3, length - index))) == "..."
                if isEllipsis {
                    index += 3
                    continue
                }
                var probe = index + 1
                while probe < length, CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(nsText.character(at: probe))!) {
                    probe += 1
                }
                if probe >= length || CharacterSet.uppercaseLetters.contains(UnicodeScalar(nsText.character(at: probe))!) || nsText.character(at: probe) == 0x2014 {
                    trimAndAppend(until: index + 1)
                    start = index + 1
                }
            }
            index += 1
        }
        trimAndAppend(until: length)
        return ranges
    }

    private func detectGroups(in text: String, sentenceRange: TextRange, sentenceIndex: Int) -> [LLMAnnotatedScript.Group] {
        var groups: [LLMAnnotatedScript.Group] = []
        groups.append(contentsOf: detectParentheticals(in: text, sentenceRange: sentenceRange, sentenceIndex: sentenceIndex))
        groups.append(contentsOf: detectRepeatedMarkerGroups(in: text, sentenceRange: sentenceRange, sentenceIndex: sentenceIndex))
        return groups.sorted { $0.startChar < $1.startChar }
    }

    private func detectParentheticals(in text: String, sentenceRange: TextRange, sentenceIndex: Int) -> [LLMAnnotatedScript.Group] {
        let sentence = ScriptStructureBuilder.substring(text, start: sentenceRange.location, end: sentenceRange.upperBound)
        let patterns = [#"\([^)]{2,}\)"#, #"—[^—]{2,}—"#]
        var output: [LLMAnnotatedScript.Group] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let nsRange = NSRange(location: 0, length: (sentence as NSString).length)
            for match in regex.matches(in: sentence, range: nsRange) {
                let start = sentenceRange.location + match.range.location
                let end = start + match.range.length
                let item = LLMAnnotatedScript.Item(
                    id: "s\(sentenceIndex)-paren-\(start)-i0",
                    startChar: start,
                    endChar: end,
                    markerTokens: [],
                    distinguishingTokens: TextNormalizer.tokenize(ScriptStructureBuilder.substring(text, start: start, end: end)),
                    isOptional: true
                )
                output.append(LLMAnnotatedScript.Group(
                    id: "s\(sentenceIndex)-paren-\(start)",
                    kind: .parenthetical,
                    startChar: start,
                    endChar: end,
                    isOptional: true,
                    items: [item],
                    exitStartChar: end,
                    exitEndChar: min(sentenceRange.upperBound, end + 80)
                ))
            }
        }
        return output
    }

    private func detectRepeatedMarkerGroups(in text: String, sentenceRange: TextRange, sentenceIndex: Int) -> [LLMAnnotatedScript.Group] {
        let wordRanges = TextNormalizer.wordRanges(in: ScriptStructureBuilder.substring(text, start: sentenceRange.location, end: sentenceRange.upperBound))
            .map { raw, range in
                (raw: raw, normalized: TextNormalizer.normalizeToken(raw), range: TextRange(location: sentenceRange.location + range.location, length: range.length))
            }
        guard wordRanges.count >= 4 else { return [] }

        let candidateMarkers = Set(["through", "not", "from", "with", "by", "into", "without"])
        var markerPositions: [String: [Int]] = [:]
        for (index, word) in wordRanges.enumerated() where candidateMarkers.contains(word.normalized) {
            markerPositions[word.normalized, default: []].append(index)
        }

        var groups: [LLMAnnotatedScript.Group] = []
        for (marker, positions) in markerPositions where positions.count >= 2 {
            guard positionsAreNearParallel(positions, wordRanges: wordRanges) else { continue }
            let groupStartIndex = positions.first!
            let groupStart = wordRanges[groupStartIndex].range.location
            let groupEnd = repeatedMarkerGroupEnd(
                in: text,
                sentenceRange: sentenceRange,
                afterLastMarker: wordRanges[positions.last!].range.upperBound
            )
            var items: [LLMAnnotatedScript.Item] = []
            for (ordinal, position) in positions.enumerated() {
                let itemEnd: Int
                if ordinal + 1 < positions.count {
                    itemEnd = wordRanges[positions[ordinal + 1]].range.location
                } else {
                    itemEnd = groupEnd
                }
                let itemStart = wordRanges[position].range.location
                let itemText = ScriptStructureBuilder.substring(text, start: itemStart, end: itemEnd)
                let distinguishing = TextNormalizer.tokenize(itemText)
                    .filter { $0 != marker }
                    .filter { $0.count > 2 }
                items.append(LLMAnnotatedScript.Item(
                    id: "s\(sentenceIndex)-\(marker)-i\(ordinal)",
                    startChar: itemStart,
                    endChar: itemEnd,
                    markerTokens: [marker],
                    distinguishingTokens: Array(Set(distinguishing)).sorted(),
                    isOptional: false
                ))
            }
            groups.append(LLMAnnotatedScript.Group(
                id: "s\(sentenceIndex)-\(marker)-group-\(groupStart)",
                kind: marker == "not" ? .rhetoricalSequence : .enumeration,
                startChar: groupStart,
                endChar: groupEnd,
                isOptional: false,
                items: items,
                exitStartChar: groupEnd,
                exitEndChar: min(sentenceRange.upperBound, groupEnd + 120)
            ))
        }
        return groups
    }

    private func repeatedMarkerGroupEnd(in text: String, sentenceRange: TextRange, afterLastMarker markerEnd: Int) -> Int {
        let nsText = text as NSString
        let searchStart = max(markerEnd, sentenceRange.location)
        let searchLength = max(0, sentenceRange.upperBound - searchStart)
        guard searchLength > 0 else { return sentenceRange.upperBound }
        let tail = nsText.substring(with: NSRange(location: searchStart, length: searchLength)) as NSString
        var delimiter = sentenceRange.upperBound

        for marker in [",", ";", " and ", " but ", " so "] {
            let found = tail.range(of: marker, options: [.caseInsensitive])
            if found.location != NSNotFound {
                delimiter = min(delimiter, searchStart + found.location)
            }
        }

        if delimiter == searchStart {
            return sentenceRange.upperBound
        }
        return delimiter
    }

    private func positionsAreNearParallel(_ positions: [Int], wordRanges: [(raw: String, normalized: String, range: TextRange)]) -> Bool {
        guard positions.count >= 2 else { return false }
        let gaps = zip(positions, positions.dropFirst()).map { $1 - $0 }
        return gaps.allSatisfy { $0 <= 8 }
    }

    private func isAnchor(sentenceText: String, index: Int) -> Bool {
        if index == 0 { return true }
        let normalized = TextNormalizer.tokenize(sentenceText).prefix(4).joined(separator: " ")
        let starts = ["here", "heres", "but", "so", "now", "the thing", "this is", "what matters", "remember"]
        return starts.contains { normalized.hasPrefix($0) }
    }
}

enum ScriptStructureBuilder {
    static func annotationLooksUsable(_ annotation: LLMAnnotatedScript, for text: String) -> Bool {
        let length = (text as NSString).length
        guard !annotation.sentences.isEmpty else { return false }
        return annotation.sentences.allSatisfy { sentence in
            sentence.startChar >= 0 && sentence.endChar <= length && sentence.startChar < sentence.endChar
        }
    }

    static func build(
        text: String,
        contentHash: String,
        annotation: LLMAnnotatedScript,
        provider: String,
        degradedReason: String?
    ) -> StructuralScript {
        let allWordRanges = TextNormalizer.wordRanges(in: text)
        var words: [ScriptWord] = []
        var sentences: [StructuralSentence] = []
        var groups: [StructuralGroup] = []
        var items: [StructuralItem] = []

        for sentenceAnnotation in annotation.sentences.sorted(by: { $0.startChar < $1.startChar }) {
            let sentenceID = sentenceAnnotation.id
            let sentenceWords = allWordRanges.enumerated().filter { _, word in
                word.range.location >= sentenceAnnotation.startChar && word.range.upperBound <= sentenceAnnotation.endChar
            }

            for (wordID, word) in sentenceWords {
                if words.contains(where: { $0.id == wordID }) { continue }
                words.append(ScriptWord(
                    id: wordID,
                    raw: word.raw,
                    normalized: TextNormalizer.normalizeToken(word.raw),
                    textRange: word.range,
                    sentenceID: sentenceID,
                    groupID: nil,
                    itemID: nil,
                    isOptional: false
                ))
            }

            let sentenceWordIDs = sentenceWords.map(\.0)
            let structuralSentence = StructuralSentence(
                id: sentenceID,
                text: substring(text, start: sentenceAnnotation.startChar, end: sentenceAnnotation.endChar),
                textRange: TextRange(location: sentenceAnnotation.startChar, length: sentenceAnnotation.endChar - sentenceAnnotation.startChar),
                wordIDs: sentenceWordIDs,
                groupIDs: sentenceAnnotation.groups.map(\.id),
                isAnchor: sentenceAnnotation.isAnchor,
                beatIndex: sentenceAnnotation.beatIndex,
                embedding: nil
            )
            sentences.append(structuralSentence)

            for groupAnnotation in sentenceAnnotation.groups {
                let groupWordIDs = wordsInRange(allWordRanges, start: groupAnnotation.startChar, end: groupAnnotation.endChar)
                let exitWordIDs = wordsInRange(
                    allWordRanges,
                    start: groupAnnotation.exitStartChar ?? groupAnnotation.endChar,
                    end: groupAnnotation.exitEndChar ?? min(sentenceAnnotation.endChar, groupAnnotation.endChar + 80)
                ).filter { !groupWordIDs.contains($0) }

                groups.append(StructuralGroup(
                    id: groupAnnotation.id,
                    sentenceID: sentenceID,
                    kind: groupAnnotation.kind,
                    wordIDs: groupWordIDs,
                    itemIDs: groupAnnotation.items.map(\.id),
                    exitWordIDs: exitWordIDs,
                    isOptional: groupAnnotation.isOptional
                ))

                for itemAnnotation in groupAnnotation.items {
                    let itemWordIDs = wordsInRange(allWordRanges, start: itemAnnotation.startChar, end: itemAnnotation.endChar)
                    items.append(StructuralItem(
                        id: itemAnnotation.id,
                        groupID: groupAnnotation.id,
                        ordinal: groupAnnotation.items.firstIndex(where: { $0.id == itemAnnotation.id }) ?? 0,
                        label: substring(text, start: itemAnnotation.startChar, end: itemAnnotation.endChar),
                        wordIDs: itemWordIDs,
                        markerTokens: itemAnnotation.markerTokens.map(TextNormalizer.normalizeToken).filter { !$0.isEmpty },
                        distinguishingTokens: itemAnnotation.distinguishingTokens.map(TextNormalizer.normalizeToken).filter { !$0.isEmpty },
                        isOptional: itemAnnotation.isOptional || groupAnnotation.isOptional
                    ))
                }
            }
        }

        words.sort { $0.id < $1.id }
        for index in words.indices {
            if let group = groups.first(where: { $0.wordIDs.contains(words[index].id) }) {
                words[index].groupID = group.id
                words[index].isOptional = group.isOptional
            }
            if let item = items.first(where: { $0.wordIDs.contains(words[index].id) }) {
                words[index].itemID = item.id
                words[index].isOptional = words[index].isOptional || item.isOptional
            }
        }

        let keyterms = Array(Array(Set(annotation.keyterms + TextNormalizer.distinctiveTerms(from: text))).sorted().prefix(50))

        return StructuralScript(
            version: StructuralScript.currentVersion,
            contentHash: contentHash,
            originalText: text,
            words: words,
            sentences: sentences,
            groups: groups,
            items: items,
            anchorSentenceIDs: sentences.filter(\.isAnchor).map(\.id),
            keyterms: keyterms,
            provider: provider,
            degradedReason: degradedReason,
            createdAt: Date()
        )
    }

    static func substring(_ text: String, start: Int, end: Int) -> String {
        let nsText = text as NSString
        let safeStart = max(0, min(nsText.length, start))
        let safeEnd = max(safeStart, min(nsText.length, end))
        return nsText.substring(with: NSRange(location: safeStart, length: safeEnd - safeStart))
    }

    private static func wordsInRange(_ wordRanges: [(raw: String, range: TextRange)], start: Int, end: Int) -> [Int] {
        wordRanges.enumerated().compactMap { index, word in
            word.range.location >= start && word.range.upperBound <= end ? index : nil
        }
    }
}
