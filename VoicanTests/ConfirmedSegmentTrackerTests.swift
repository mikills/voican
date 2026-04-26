import XCTest

@testable import Voican

final class ConfirmedSegmentTrackerTests: XCTestCase {
    func testEmptyListEmitsNothing() {
        var tracker = ConfirmedSegmentTracker()
        XCTAssertNil(tracker.observe(confirmedSegments: []))
    }

    func testFirstSegmentEmitsTrimmedText() {
        var tracker = ConfirmedSegmentTracker()
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello world.")
        ])
        XCTAssertEqual(delta, "Hello world.")
    }

    func testFirstSegmentTrimsLeadingAndTrailingWhitespace() {
        var tracker = ConfirmedSegmentTracker()
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "   Hello world.  ")
        ])
        XCTAssertEqual(delta, "Hello world.")
    }

    func testAppendedSegmentEmitsOnlyNewTextWithLeadingSpace() {
        var tracker = ConfirmedSegmentTracker()
        _ = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello world.")
        ])
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello world."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "How are you?"),
        ])
        XCTAssertEqual(delta, " How are you?")
    }

    func testSameListPassedTwiceEmitsNothingTheSecondTime() {
        var tracker = ConfirmedSegmentTracker()
        let segments = [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello world.")
        ]
        _ = tracker.observe(confirmedSegments: segments)
        XCTAssertNil(tracker.observe(confirmedSegments: segments))
    }

    func testShorterThanEmittedListEmitsNothing() {
        var tracker = ConfirmedSegmentTracker()
        _ = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "One."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "Two."),
        ])
        XCTAssertNil(
            tracker.observe(confirmedSegments: [
                ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "One.")
            ])
        )
    }

    func testMultipleNewSegmentsAreJoinedWithSingleSpace() {
        var tracker = ConfirmedSegmentTracker()
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "One."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "Two."),
            ConfirmedSegmentSnapshot(startTime: 2, endTime: 3, text: "Three."),
        ])
        XCTAssertEqual(delta, "One. Two. Three.")
    }

    func testWhitespaceOnlySegmentsAreSkipped() {
        var tracker = ConfirmedSegmentTracker()
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "   "),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "Hello."),
        ])
        XCTAssertEqual(delta, "Hello.")
    }

    func testAllWhitespaceBatchEmitsNothing() {
        var tracker = ConfirmedSegmentTracker()
        XCTAssertNil(
            tracker.observe(confirmedSegments: [
                ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: " "),
                ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "\n"),
            ])
        )
    }

    func testTrailingSegmentRevisionIsIgnoredAfterEmission() {
        var tracker = ConfirmedSegmentTracker()
        _ = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "One."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "Two."),
        ])
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "One."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "TWO!"),
        ])
        XCTAssertNil(delta)
    }

    func testOutOfOrderTimestampsDoNotCrashAndAreEmittedInReceivedOrder() {
        var tracker = ConfirmedSegmentTracker()
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 5, endTime: 6, text: "Later."),
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Earlier."),
        ])
        XCTAssertEqual(delta, "Later. Earlier.")
    }

    func testDuplicateTimestampsAcrossBatchesStillGrowBasedOnCount() {
        var tracker = ConfirmedSegmentTracker()
        _ = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "One.")
        ])
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "One."),
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Two."),
        ])
        XCTAssertEqual(delta, " Two.")
    }

    func testResetRestartsEmissionFromBeginning() {
        var tracker = ConfirmedSegmentTracker()
        _ = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ])
        tracker.reset()
        let delta = tracker.observe(confirmedSegments: [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ])
        XCTAssertEqual(delta, "Hello.")
    }
}
