import AppKit
import XCTest

@testable import Voican

@MainActor
final class StatusBarControllerTests: XCTestCase {

    func testInitThrowsWhenStatusItemButtonIsUnavailable() {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        XCTAssertThrowsError(
            try StatusBarController(
                store: makeStatusBarStore(),
                settingsPresenter: FakeSettingsPresenter(),
                statusItem: statusItem,
                statusItemButtonProvider: { _ in nil }
            )
        ) {
            XCTAssertEqual($0 as? AppFailure, .stateViolation(.statusItemButtonUnavailable))
        }

        NSStatusBar.system.removeStatusItem(statusItem)
    }
}

@MainActor
private func makeStatusBarStore() -> AppStore {
    AppStore(
        initialSettings: AppSettings(),
        settingsStore: AppSettingsStore(defaults: UserDefaults(suiteName: "VoicanTests.StatusBar.\(UUID().uuidString)")!),
        permissionController: FakePermissionController(),
        audioCapture: MockAudioCapturing(),
        transcriber: FakeSpeechTranscriber(),
        inserter: FakeTextInserter(),
        clipboardNotifier: FakeClipboardNotifier(),
        shortcutManager: FakeShortcutManager(),
        launchAtLoginService: FakeLaunchAtLoginService(),
        logger: AppLogger(),
        recordingHUDController: FakeRecordingHUDController()
    )
}

@MainActor
private final class FakeSettingsPresenter: SettingsPresenting {
    func show() {}
}
