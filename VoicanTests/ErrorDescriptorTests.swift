import XCTest

@testable import Voican

final class ErrorDescriptorTests: XCTestCase {

    // MARK: - Microphone

    func testMicrophoneDeniedMapping() {
        let descriptor = AppErrorMapper.map(.microphoneDenied)

        XCTAssertEqual(descriptor.title, "Microphone Access Required")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertFalse(descriptor.recoverySuggestion.isEmpty)
        XCTAssertEqual(descriptor.recoveryAction, .openMicrophoneSettings)
    }

    // MARK: - Accessibility

    func testAccessibilityDeniedMapping() {
        let descriptor = AppErrorMapper.map(.accessibilityDenied)

        XCTAssertEqual(descriptor.title, "Transcript Copied to Clipboard")
        XCTAssertTrue(descriptor.message.contains("could not paste"))
        XCTAssertEqual(descriptor.recoveryAction, .openAccessibilitySettings)
    }

    func testAccessibilityDeniedRecoverySuggestionContainsBundlePath() {
        let descriptor = AppErrorMapper.map(.accessibilityDenied)

        XCTAssertTrue(
            descriptor.recoverySuggestion.contains(Bundle.main.bundlePath),
            "Recovery suggestion should reference the current app bundle path")
    }

    // MARK: - Audio

    func testAudioCaptureFailedMapping() {
        let details = "Microphone disconnected mid-session."
        let descriptor = AppErrorMapper.map(.audioCaptureFailed(.underlying(FailureDetails(details))))

        XCTAssertEqual(descriptor.title, "Recording Failed")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertEqual(descriptor.recoverySuggestion, details)
        XCTAssertNil(descriptor.recoveryAction)
    }

    // MARK: - Transcription runtime

    func testModelUnavailableMentionsSettingsDownloadOrReinstall() {
        let details = "Model files missing."
        let descriptor = AppErrorMapper.map(.modelUnavailable(FailureDetails(details)))

        XCTAssertEqual(descriptor.title, "Model Unavailable")
        XCTAssertTrue(descriptor.recoverySuggestion.contains("download the selected model"))
        XCTAssertTrue(descriptor.recoverySuggestion.contains("Settings"))
        XCTAssertTrue(descriptor.recoverySuggestion.lowercased().contains("reinstall"))
        XCTAssertTrue(descriptor.recoverySuggestion.contains(details))
        XCTAssertNil(descriptor.recoveryAction)
    }

    func testLiveModelUnavailableNamesTheModelsToDownload() {
        let descriptor = AppErrorMapper.map(.liveModelUnavailable)

        XCTAssertEqual(descriptor.title, "Live Mode Needs a Whisper Model")
        XCTAssertTrue(descriptor.recoverySuggestion.contains("Settings"))
        XCTAssertTrue(descriptor.recoverySuggestion.contains("Whisper Small"))
        XCTAssertTrue(descriptor.recoverySuggestion.contains("Whisper Large v3 Turbo"))
        XCTAssertNil(descriptor.recoveryAction)
    }

    // MARK: - Transcription

    func testTranscriptionFailedMapping() {
        let details = "The model returned an empty result."
        let descriptor = AppErrorMapper.map(.transcriptionFailed(FailureDetails(details)))

        XCTAssertEqual(descriptor.title, "Transcription Failed")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertEqual(descriptor.recoverySuggestion, details)
        XCTAssertNil(descriptor.recoveryAction)
    }

    func testRecordingTooShortMapping() {
        let descriptor = AppErrorMapper.map(.recordingTooShort)

        XCTAssertEqual(descriptor.title, "Nothing Captured")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertFalse(descriptor.recoverySuggestion.isEmpty)
        XCTAssertNil(descriptor.recoveryAction)
    }

    // MARK: - Insertion

    func testInsertionFailedMapping() {
        let details = "CGEvent creation failed."
        let descriptor = AppErrorMapper.map(.insertionFailed(FailureDetails(details)))

        XCTAssertEqual(descriptor.title, "Insertion Failed")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertEqual(descriptor.recoverySuggestion, details)
        XCTAssertNil(descriptor.recoveryAction)
    }

    // MARK: - Launch at login

    func testLaunchAtLoginFailedMapping() {
        let details = "SMAppService returned an error."
        let descriptor = AppErrorMapper.map(.launchAtLoginFailed(FailureDetails(details)))

        XCTAssertEqual(descriptor.title, "Launch at Login Failed")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertEqual(descriptor.recoverySuggestion, details)
        XCTAssertNil(descriptor.recoveryAction)
    }

    // MARK: - Shortcut

    func testInvalidShortcutMapping() {
        let descriptor = AppErrorMapper.map(.invalidShortcut)

        XCTAssertEqual(descriptor.title, "Shortcut Registration Failed")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertFalse(descriptor.recoverySuggestion.isEmpty)
        XCTAssertNil(descriptor.recoveryAction)
    }

    // MARK: - Model download

    func testModelDownloadFailedMapping() {
        let details = "Network connection lost."
        let descriptor = AppErrorMapper.map(.modelDownloadFailed(FailureDetails(details)))

        XCTAssertEqual(descriptor.title, "Model Download Failed")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertEqual(descriptor.recoverySuggestion, details)
        XCTAssertNil(descriptor.recoveryAction)
    }

    // MARK: - Settings persistence

    func testSettingsPersistenceFailedMapping() {
        let details = "UserDefaults write failed."
        let descriptor = AppErrorMapper.map(.settingsPersistenceFailed(FailureDetails(details)))

        XCTAssertEqual(descriptor.title, "Settings Save Failed")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertEqual(descriptor.recoverySuggestion, details)
        XCTAssertNil(descriptor.recoveryAction)
    }

    // MARK: - State violation

    func testStateViolationMapping() {
        let details = "Invalid transition from .idle using .stopRecording."
        let descriptor = AppErrorMapper.map(
            .stateViolation(.invalidDictationTransition(phase: ".idle", event: ".stopRecording"))
        )

        XCTAssertEqual(descriptor.title, "Unexpected App State")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertEqual(descriptor.recoverySuggestion, details)
        XCTAssertNil(descriptor.recoveryAction)
    }

    func testShellSetupFailedMapping() {
        let details = "Status item failed to initialize."
        let descriptor = AppErrorMapper.map(.shellSetupFailed(FailureDetails(details)))

        XCTAssertEqual(descriptor.title, "App Shell Setup Failed")
        XCTAssertFalse(descriptor.message.isEmpty)
        XCTAssertEqual(descriptor.recoverySuggestion, details)
        XCTAssertNil(descriptor.recoveryAction)
    }
}
