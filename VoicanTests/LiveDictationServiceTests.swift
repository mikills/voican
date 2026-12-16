import AppKit
import XCTest

@testable import Voican

@MainActor
final class LiveDictationServiceTests: XCTestCase {
    func testStartRequiresAccessibilityPermission() async {
        let harness = LiveDictationTestHarness()
        harness.permissionController.accessibilityStatusValue = .denied

        let service = harness.makeService()

        do {
            try await service.start(model: .whisperSmall)
            XCTFail("Expected accessibilityDenied to be thrown.")
        } catch let failure as AppFailure {
            XCTAssertEqual(failure, .accessibilityDenied)
        } catch {
            XCTFail("Expected AppFailure, got \(error).")
        }

        XCTAssertFalse(harness.streamFactory.didStart)
        XCTAssertEqual(harness.inserterHub.totalInsertCount, 0)
    }

    func testStartStreamsWithTheRequestedModel() async throws {
        let harness = LiveDictationTestHarness()
        harness.settings.selectedModel = .cohereNano
        let service = harness.makeService()

        try await service.start(model: .whisperLargeV3Turbo)

        XCTAssertEqual(harness.streamFactory.requestedModels, [.whisperLargeV3Turbo])
        await service.stop()
    }

    func testConfirmedDeltasFlowToInserterInOrder() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)

        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello world.")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello world."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "How are you?"),
        ])

        await service.stop()

        XCTAssertEqual(
            harness.inserterHub.allInsertedTexts,
            ["Hello world", " How are you?"]
        )
    }

    func testStopWithNoActivityIsNoOp() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await service.stop()

        XCTAssertEqual(harness.inserterHub.totalInsertCount, 0)
    }

    func testStopFlushesQueuedDeltasBeforeReturning() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)

        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "First.")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "First."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "Second."),
        ])

        await service.stop()

        XCTAssertEqual(
            harness.inserterHub.allInsertedTexts,
            ["First", " Second"]
        )
    }

    func testClipboardSnapshotAndRestoreOccurExactlyOncePerSession() async throws {
        let harness = LiveDictationTestHarness()
        harness.pasteboard.loadString("original clipboard")
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)

        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "World."),
        ])

        await service.stop()

        XCTAssertEqual(harness.pasteboard.string(forType: .string), "original clipboard")
    }

    func testInserterIsBuiltOnceAtStartWithPinnedTarget() async throws {
        let harness = LiveDictationTestHarness()
        harness.frontmostProvider.next = FakeRunningApplicationToken(bundleIdentifier: "com.example.notes")

        let service = harness.makeService()
        try await service.start(model: .whisperSmall)

        // User switches apps mid-session.
        harness.frontmostProvider.next = FakeRunningApplicationToken(bundleIdentifier: "com.example.slack")

        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "World."),
        ])
        await service.stop()

        XCTAssertEqual(harness.inserterHub.pinnedTargetTokens.count, 1)
        XCTAssertEqual(harness.inserterHub.pinnedTargetTokens.first, "com.example.notes")
        XCTAssertEqual(harness.inserterHub.allInsertedTexts, ["Hello", " World"])
    }

    func testPreserveClipboardAndInsertionModeAreOverriddenForLivePaste() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hi.")
        ])
        await service.stop()

        let pasteSettings = try XCTUnwrap(harness.inserterHub.firstInsertedSettings)
        XCTAssertEqual(pasteSettings.insertionMode, .live)
        XCTAssertFalse(pasteSettings.preserveClipboard)
    }

    func testConfirmedDeltasDoNotTouchClipboardDuringSession() async throws {
        let harness = LiveDictationTestHarness()
        harness.pasteboard.loadString("original clipboard")
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        let changeCountAtStart = harness.pasteboard.changeCount

        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "World.")
        ])

        XCTAssertEqual(harness.pasteboard.string(forType: .string), "original clipboard")
        XCTAssertEqual(harness.pasteboard.changeCount, changeCountAtStart)

        await service.stop()
    }

    func testUnchangedConfirmedSegmentsProduceNoPastes() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        let first = [
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ]
        await harness.simulateConfirmedSegments(first)
        await harness.simulateConfirmedSegments(first)
        await harness.simulateConfirmedSegments(first)
        await service.stop()

        XCTAssertEqual(harness.inserterHub.allInsertedTexts, ["Hello"])
    }

    func testTranscriptAppendedCallbackReceivesDeltas() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        var deltas: [String] = []
        service.onTranscriptAppended = { deltas.append($0) }

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "World."),
        ])
        await service.stop()

        XCTAssertEqual(deltas, ["Hello", " World"])
    }

    func testLiveDeltaMapsSpokenPunctuationCommandsToSymbols() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello comma")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello comma"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "world question mark"),
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello comma"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "world question mark"),
            ConfirmedSegmentSnapshot(startTime: 2, endTime: 3, text: "done full stop"),
        ])
        await service.stop()

        XCTAssertEqual(harness.inserterHub.allInsertedTexts, ["hello,", " world?", " done."])
    }

    func testLiveDeltaMapsApplePunctuationAliases() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "one point")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "one point"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "two dot"),
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "one point"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "two dot"),
            ConfirmedSegmentSnapshot(startTime: 2, endTime: 3, text: "three colon"),
        ])
        await service.stop()

        XCTAssertEqual(harness.inserterHub.allInsertedTexts, ["one.", " two.", " three:"])
    }

    func testLiveDeltaPreservesQuestionMarkEmittedDirectlyByModel() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "is this working?")
        ])
        await service.stop()

        XCTAssertEqual(harness.inserterHub.allInsertedTexts, ["is this working?"])
    }

    func testLiveDeltaMapsSplitSpokenPunctuationCommandsAcrossChunks() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello question")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello question"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "mark there"),
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello question"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "mark there"),
            ConfirmedSegmentSnapshot(startTime: 2, endTime: 3, text: "full"),
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello question"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "mark there"),
            ConfirmedSegmentSnapshot(startTime: 2, endTime: 3, text: "full"),
            ConfirmedSegmentSnapshot(startTime: 3, endTime: 4, text: "stop"),
        ])
        await service.stop()

        XCTAssertEqual(harness.inserterHub.allInsertedTexts, ["hello", "? there", "."])
    }

    func testLiveDeltaSuppressesModelAddedTrailingSentencePunctuation() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "This is me testing.")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "This is me testing."),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "thing out."),
        ])
        await service.stop()

        XCTAssertEqual(harness.inserterHub.allInsertedTexts, ["This is me testing", " thing out"])
    }

    func testLiveDeltaDropsBracketedNonSpeechArtifacts() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "[ Silence]")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "[ Silence]"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "[BLANK AUDIO]"),
        ])
        await service.stop()

        XCTAssertTrue(harness.inserterHub.allInsertedTexts.isEmpty)
    }

    func testLiveDeltaDropsEmbeddedNonSpeechArtifacts() async throws {
        let harness = LiveDictationTestHarness()
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello [ Silence]")
        ])
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "hello [ Silence]"),
            ConfirmedSegmentSnapshot(startTime: 1, endTime: 2, text: "world [BLANK AUDIO]"),
        ])
        await service.stop()

        XCTAssertEqual(harness.inserterHub.allInsertedTexts, ["hello", " world"])
    }

    func testInserterFailureDuringSessionReportsMidSessionFailure() async throws {
        let harness = LiveDictationTestHarness()
        harness.inserterHub.failNextInsertWith = AppFailure.insertionFailed(FailureDetails("boom"))
        let service = harness.makeService()

        var failures: [AppFailure] = []
        service.onMidSessionFailure = { failures.append($0) }

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ])
        await waitUntilLiveCondition { !failures.isEmpty }

        XCTAssertEqual(failures.count, 1)
        if case .insertionFailed = failures.first {
            // ok
        } else {
            XCTFail("Expected insertionFailed, got \(String(describing: failures.first))")
        }
    }

    func testFactoryFailureOnStartIsThrown() async {
        let harness = LiveDictationTestHarness()
        struct BogusError: Error {}
        harness.streamFactory.makeError = BogusError()
        let service = harness.makeService()

        do {
            try await service.start(model: .whisperSmall)
            XCTFail("Expected start to throw.")
        } catch let failure as AppFailure {
            if case .transcriptionFailed = failure {
                // ok
            } else {
                XCTFail("Expected transcriptionFailed, got \(failure)")
            }
        } catch {
            XCTFail("Expected AppFailure, got \(error)")
        }
    }

    func testStreamPrepareFailureOnStartIsThrownBeforeSessionRuns() async {
        let harness = LiveDictationTestHarness()
        struct PrepareFailed: Error, LocalizedError {
            var errorDescription: String? { "prepare failed" }
        }
        harness.streamFactory.prepareError = PrepareFailed()
        let service = harness.makeService()

        do {
            try await service.start(model: .whisperSmall)
            XCTFail("Expected start to throw.")
        } catch let failure as AppFailure {
            if case .transcriptionFailed = failure {
                // ok
            } else {
                XCTFail("Expected transcriptionFailed, got \(failure)")
            }
        } catch {
            XCTFail("Expected AppFailure, got \(error)")
        }

        XCTAssertFalse(service.isRunning)
        XCTAssertFalse(harness.streamFactory.didStart)
    }

    func testStreamTranscriberErrorDuringSessionReportsMidSessionFailure() async throws {
        let harness = LiveDictationTestHarness()
        struct StreamDied: Error, LocalizedError {
            var errorDescription: String? { "stream died" }
        }
        harness.streamFactory.streamError = StreamDied()
        let service = harness.makeService()

        var failures: [AppFailure] = []
        service.onMidSessionFailure = { failures.append($0) }

        try await service.start(model: .whisperSmall)
        await waitUntilLiveCondition { !failures.isEmpty }

        XCTAssertEqual(failures.count, 1)
        if case .transcriptionFailed = failures.first {
            // ok
        } else {
            XCTFail("Expected transcriptionFailed, got \(String(describing: failures.first))")
        }
        XCTAssertFalse(service.isRunning)
    }

    func testClipboardRestoredOnlyWhenUnchangedExternally() async throws {
        let harness = LiveDictationTestHarness()
        harness.pasteboard.loadString("original")
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await harness.simulateConfirmedSegments([
            ConfirmedSegmentSnapshot(startTime: 0, endTime: 1, text: "Hello.")
        ])

        // Simulate the user copying something during the live session.
        harness.pasteboard.loadString("user copied this")

        await service.stop()

        XCTAssertEqual(
            harness.pasteboard.string(forType: .string),
            "user copied this",
            "Teardown must not overwrite clipboard content the user changed during the session."
        )
    }

    func testClipboardRestoredWhenUnchangedExternally() async throws {
        let harness = LiveDictationTestHarness()
        harness.pasteboard.loadString("original")
        let service = harness.makeService()

        try await service.start(model: .whisperSmall)
        await service.stop()

        XCTAssertEqual(
            harness.pasteboard.string(forType: .string),
            "original",
            "Teardown should restore clipboard when no external changes occurred."
        )
    }
}
