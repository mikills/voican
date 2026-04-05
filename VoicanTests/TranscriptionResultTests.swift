import XCTest

@testable import Voican

final class TranscriptionResultTests: XCTestCase {

    // MARK: - Helpers

    private func makeResult(text: String) -> TranscriptionResult {
        TranscriptionResult(text: text, segments: [])
    }

    // MARK: - Preview formatting

    func testShortTrimmedTextIsReturnedVerbatim() {
        let result = makeResult(text: "\n  Hello, world.  \t")

        XCTAssertEqual(result.preview, "Hello, world.")
    }

    func testTextExactlyAtMaxLengthIsNotTruncated() {
        let text = String(repeating: "a", count: 96)
        let result = makeResult(text: text)

        XCTAssertEqual(result.preview, text)
        XCTAssertFalse(result.preview.hasSuffix("…"))
    }

    func testTextOneCharacterOverLimitTruncatesWithUnicodeEllipsis() {
        let text = String(repeating: "b", count: 97)
        let result = makeResult(text: text)

        XCTAssertEqual(result.preview.count, 96)
        XCTAssertTrue(result.preview.hasSuffix("…"))
        XCTAssertFalse(result.preview.hasSuffix("..."))

        let preservedPrefix = result.preview.dropLast()
        XCTAssertEqual(preservedPrefix.count, 95)
        XCTAssertTrue(preservedPrefix.allSatisfy { $0 == "b" })
    }

    func testWhitespaceIsTrimmedBeforeLengthCheck() {
        let core = String(repeating: "c", count: 97)
        let result = makeResult(text: "   \(core)   ")

        XCTAssertEqual(result.preview.count, 96)
        XCTAssertTrue(result.preview.hasSuffix("…"))
    }

    // MARK: - Segments passthrough

    func testSegmentsAreStoredIndependentlyOfPreview() {
        let segment = TranscriptionSegment(startTime: 0.0, endTime: 1.0, text: "Hello")
        let result = TranscriptionResult(text: "Hello", segments: [segment])
        XCTAssertEqual(result.segments.count, 1)
        XCTAssertEqual(result.segments[0].text, "Hello")
        XCTAssertEqual(result.preview, "Hello")
    }

    func testWhisperKitSegmentDeduplicationCollapsesEquivalentSegments() {
        let segments = [
            TranscriptionSegment(startTime: 0.0, endTime: 1.0, text: "One, two, three."),
            TranscriptionSegment(startTime: 0.0, endTime: 1.0, text: " One,   two, three. "),
            TranscriptionSegment(startTime: 1.0, endTime: 2.0, text: "Four."),
        ]

        let deduplicated = WhisperKitTranscriber.deduplicatedSegments(segments)

        XCTAssertEqual(deduplicated.map(\.text), ["One, two, three.", "Four."])
    }

    func testWhisperKitSegmentDeduplicationKeepsRepeatedPhraseAtDifferentTimes() {
        let segments = [
            TranscriptionSegment(startTime: 0.0, endTime: 1.0, text: "One, two, three."),
            TranscriptionSegment(startTime: 2.0, endTime: 3.0, text: "One, two, three."),
        ]

        let deduplicated = WhisperKitTranscriber.deduplicatedSegments(segments)

        XCTAssertEqual(deduplicated.map(\.startTime), [0.0, 2.0])
    }

    func testWhisperKitWindowTextMergingCollapsesIdenticalRepeatedWindows() {
        let merged = WhisperKitTranscriber.mergeOverlappingTexts([
            "For fuck's sake, I still do it three times.",
            "For fuck's sake, I still do it three times.",
        ])

        XCTAssertEqual(merged, "For fuck's sake, I still do it three times.")
    }

    func testWhisperKitWindowTextMergingStitchesOverlappingWindows() {
        let merged = WhisperKitTranscriber.mergeOverlappingTexts([
            "one two three",
            "three four five",
        ])

        XCTAssertEqual(merged, "one two three four five")
    }

    func testWhisperKitSentenceCollapseRemovesRepeatedRuns() {
        let collapsed = WhisperKitTranscriber.collapseRepeatedSentenceRuns(
            in: "For fuck's sake, I still do it three times. For fuck's sake, I still do it three times."
        )

        XCTAssertEqual(collapsed, "For fuck's sake, I still do it three times.")
    }

    func testWhisperKitSentenceCollapseKeepsShortIntentionalRepeats() {
        let collapsed = WhisperKitTranscriber.collapseRepeatedSentenceRuns(
            in: "Go now. Go now."
        )

        XCTAssertEqual(collapsed, "Go now. Go now.")
    }

    func testWhisperKitAssembledTranscriptPrefersStitchedWindowText() {
        let assembled = WhisperKitTranscriber.assembledTranscriptText(
            windowTexts: [
                "For fuck's sake, I still do it three times.",
                "For fuck's sake, I still do it three times.",
            ],
            segmentTexts: [
                "For fuck's sake, I still do it three times.",
                "For fuck's sake, I still do it three times.",
            ],
            fallbackText: "For fuck's sake, I still do it three times. For fuck's sake, I still do it three times."
        )

        XCTAssertEqual(assembled, "For fuck's sake, I still do it three times.")
    }
}
