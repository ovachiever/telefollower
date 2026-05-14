import XCTest
@testable import TeleFollower

final class AlignmentEngineTests: XCTestCase {
    func testGroupMarkerAloneDoesNotAdvance() {
        let script = makeScript("We arrive through meditation, through psychedelics, through near-death, and then integrate.")
        let group = try! XCTUnwrap(script.groups.first(where: { $0.kind == .enumeration }))
        let engine = AlignmentEngine(script: script)
        _ = engine.relocate(to: (group.firstWordID ?? 1) - 1)

        let decision = engine.ingest(event: event("through through through"))

        XCTAssertEqual(decision.committedWordIndex, (group.firstWordID ?? 1) - 1)
        XCTAssertTrue(decision.reason.contains("markers alone ignored") || decision.reason.contains("inside group"))
    }

    func testGroupAdvancementRequiresDistinguishingContentAndAllowsSkipping() {
        let script = makeScript("We arrive through meditation, through psychedelics, through near-death, and then integrate.")
        let group = try! XCTUnwrap(script.groups.first(where: { $0.kind == .enumeration }))
        let items = group.itemIDs.compactMap { script.item(id: $0) }
        XCTAssertGreaterThanOrEqual(items.count, 3)
        let engine = AlignmentEngine(script: script)
        _ = engine.relocate(to: (group.firstWordID ?? 1) - 1)

        let firstDecision = engine.ingest(event: event("through meditation"))
        XCTAssertEqual(firstDecision.committedWordIndex, items[0].lastWordID)

        let skipDecision = engine.ingest(event: event("through near-death"))
        XCTAssertEqual(skipDecision.committedWordIndex, items[2].lastWordID)
    }

    func testGroupExitRequiresPostGroupSuffix() {
        let script = makeScript("We arrive through meditation, through psychedelics, through near-death, and then integrate.")
        let group = try! XCTUnwrap(script.groups.first(where: { $0.kind == .enumeration }))
        let items = group.itemIDs.compactMap { script.item(id: $0) }
        let engine = AlignmentEngine(script: script)
        _ = engine.relocate(to: items[0].lastWordID ?? 0)

        let markerOnly = engine.ingest(event: event("through through"))
        XCTAssertEqual(markerOnly.committedWordIndex, items[0].lastWordID)

        let exit = engine.ingest(event: event("and then integrate"))
        XCTAssertEqual(exit.committedWordIndex, group.exitWordIDs.last)
    }

    func testLowConfidenceTranscriptDoesNotAdvance() {
        let script = makeScript("Here is the opening line. Here is the next line.")
        let engine = AlignmentEngine(script: script)

        let decision = engine.ingest(event: event("Here is the opening line", confidence: 0.42))

        XCTAssertEqual(decision.committedWordIndex, -1)
    }

    func testOffScriptSpeechParksAndReturnAfterSkippedScriptJumpsAhead() throws {
        let skippedWords = (1...48).map { "skippedsegment\($0)" }.joined(separator: " ")
        let script = makeScript("Opening anchor starts here. \(skippedWords). Final destination arrives quickly now.")
        let engine = AlignmentEngine(script: script)
        let opening = engine.ingest(event: event("Opening anchor starts here"))
        let offScript = engine.ingest(event: event("banana calendar purple coffee"))

        XCTAssertEqual(offScript.committedWordIndex, opening.committedWordIndex)
        XCTAssertEqual(offScript.mode, .parked)

        let returnDecision = engine.ingest(event: event("Final destination arrives quickly"))
        let target = try XCTUnwrap(script.words.first(where: { $0.normalized == "quickly" })?.id)

        XCTAssertEqual(returnDecision.committedWordIndex, target)
        XCTAssertEqual(returnDecision.mode, .tracking)
        XCTAssertTrue(returnDecision.reason.contains("ahead phrase"))
    }

    func testInterimReturnAfterSkipMovesProvisionalCursorImmediately() throws {
        let skippedWords = (1...48).map { "skippedsegment\($0)" }.joined(separator: " ")
        let script = makeScript("Opening anchor starts here. \(skippedWords). Final destination arrives quickly now.")
        let engine = AlignmentEngine(script: script)
        let opening = engine.ingest(event: event("Opening anchor starts here"))
        _ = engine.ingest(event: event("banana calendar purple coffee"))

        let interim = engine.ingest(event: event("Final destination arrives quickly", isFinal: false))
        let target = try XCTUnwrap(script.words.first(where: { $0.normalized == "quickly" })?.id)

        XCTAssertEqual(interim.committedWordIndex, opening.committedWordIndex)
        XCTAssertEqual(interim.provisionalWordIndex, target)
        XCTAssertEqual(interim.mode, .tracking)
    }

    private func makeScript(_ text: String) -> StructuralScript {
        let annotation = HeuristicScriptAnnotator().annotate(text)
        return ScriptStructureBuilder.build(
            text: text,
            contentHash: Hashing.sha256Hex(text),
            annotation: annotation,
            provider: "test",
            degradedReason: nil
        )
    }

    private func event(_ text: String, confidence: Double = 0.96, isFinal: Bool = true) -> TranscriptionEvent {
        let words = TextNormalizer.tokenize(text).enumerated().map { index, token in
            TranscriptWord(
                word: token,
                start: Double(index) * 0.2,
                end: Double(index + 1) * 0.2,
                confidence: confidence
            )
        }
        return TranscriptionEvent(transcript: text, words: words, isFinal: isFinal, speechFinal: isFinal)
    }
}
