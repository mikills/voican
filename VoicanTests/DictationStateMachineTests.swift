import XCTest

@testable import Voican

final class DictationStateMachineTests: XCTestCase {

    // MARK: - Happy path

    func testHappyPathPasteMode() throws {
        var machine = DictationStateMachine()

        try machine.transition(.startRecording)
        XCTAssertEqual(machine.phase, .recording)

        try machine.transition(.stopRecording)
        XCTAssertEqual(machine.phase, .processing)

        try machine.transition(.beginInsertion)
        XCTAssertEqual(machine.phase, .inserting)

        try machine.transition(.succeed)
        XCTAssertEqual(machine.phase, .success)

        try machine.transition(.reset)
        XCTAssertEqual(machine.phase, .idle)
    }

    func testHappyPathCopyOnlyMode() throws {
        var machine = DictationStateMachine()

        try machine.transition(.startRecording)
        XCTAssertEqual(machine.phase, .recording)

        try machine.transition(.stopRecording)
        XCTAssertEqual(machine.phase, .processing)

        try machine.transition(.succeed)
        XCTAssertEqual(machine.phase, .success)
    }

    // MARK: - Cancel paths

    func testCancelFromRecording() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.cancel)
        XCTAssertEqual(machine.phase, .idle)
    }

    func testCancelFromProcessing() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.stopRecording)
        try machine.transition(.cancel)
        XCTAssertEqual(machine.phase, .idle)
    }

    func testCancelFromInserting() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.stopRecording)
        try machine.transition(.beginInsertion)
        try machine.transition(.cancel)
        XCTAssertEqual(machine.phase, .idle)
    }

    // MARK: - Fail paths

    func testFailFromRecording() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.fail(.audioCaptureFailed(.underlying(FailureDetails("test")))))
        if case .error = machine.phase {
        } else {
            XCTFail("Expected .error phase, got \(machine.phase)")
        }
    }

    func testFailFromProcessing() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.stopRecording)
        try machine.transition(.fail(.transcriptionFailed(FailureDetails("test"))))
        if case .error = machine.phase {
        } else {
            XCTFail("Expected .error phase, got \(machine.phase)")
        }
    }

    func testFailFromInserting() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.stopRecording)
        try machine.transition(.beginInsertion)
        try machine.transition(.fail(.insertionFailed(FailureDetails("test"))))
        if case .error = machine.phase {
        } else {
            XCTFail("Expected .error phase, got \(machine.phase)")
        }
    }

    func testFailFromIdle() throws {
        var machine = DictationStateMachine()
        try machine.transition(.fail(.shellSetupFailed(FailureDetails("test"))))
        if case .error = machine.phase {
        } else {
            XCTFail("Expected .error phase, got \(machine.phase)")
        }
    }

    // MARK: - Reset paths

    func testResetFromIdleIsIdempotent() throws {
        var machine = DictationStateMachine()
        try machine.transition(.reset)
        XCTAssertEqual(machine.phase, .idle)
    }

    func testResetFromSuccess() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.stopRecording)
        try machine.transition(.succeed)
        try machine.transition(.reset)
        XCTAssertEqual(machine.phase, .idle)
    }

    func testResetFromError() throws {
        var machine = DictationStateMachine()
        try machine.transition(.fail(.microphoneDenied))
        try machine.transition(.reset)
        XCTAssertEqual(machine.phase, .idle)
    }

    func testResetFromRecording() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.reset)
        XCTAssertEqual(machine.phase, .idle)
    }

    // MARK: - Restart after success/error

    func testCanStartRecordingAfterSuccess() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        try machine.transition(.stopRecording)
        try machine.transition(.succeed)
        try machine.transition(.startRecording)
        XCTAssertEqual(machine.phase, .recording)
    }

    func testCanStartRecordingAfterError() throws {
        var machine = DictationStateMachine()
        try machine.transition(.fail(.microphoneDenied))
        try machine.transition(.startRecording)
        XCTAssertEqual(machine.phase, .recording)
    }

    // MARK: - Invalid transitions

    func testInvalidTransitionThrows() {
        var machine = DictationStateMachine()
        XCTAssertThrowsError(try machine.transition(.beginInsertion))
    }

    func testCannotStopWhenIdle() {
        var machine = DictationStateMachine()
        XCTAssertThrowsError(try machine.transition(.stopRecording))
    }

    func testCannotBeginInsertionFromRecording() throws {
        var machine = DictationStateMachine()
        try machine.transition(.startRecording)
        XCTAssertThrowsError(try machine.transition(.beginInsertion))
    }

    // MARK: - DictationPhase helpers

    func testCanStartDictationPhaseHelpers() {
        XCTAssertTrue(DictationPhase.idle.canStartDictation)
        XCTAssertTrue(DictationPhase.success.canStartDictation)
        let errorDescriptor = ErrorDescriptor(
            title: "", message: "", recoverySuggestion: "", recoveryAction: nil)
        XCTAssertTrue(DictationPhase.error(errorDescriptor).canStartDictation)
        XCTAssertFalse(DictationPhase.recording.canStartDictation)
        XCTAssertFalse(DictationPhase.processing.canStartDictation)
        XCTAssertFalse(DictationPhase.inserting.canStartDictation)
    }

    func testCanStopDictationPhaseHelpers() {
        XCTAssertTrue(DictationPhase.recording.canStopDictation)
        XCTAssertTrue(DictationPhase.processing.canStopDictation)
        XCTAssertTrue(DictationPhase.inserting.canStopDictation)
        XCTAssertFalse(DictationPhase.idle.canStopDictation)
        XCTAssertFalse(DictationPhase.success.canStopDictation)
        let errorDescriptor = ErrorDescriptor(
            title: "", message: "", recoverySuggestion: "", recoveryAction: nil)
        XCTAssertFalse(DictationPhase.error(errorDescriptor).canStopDictation)
    }
}
