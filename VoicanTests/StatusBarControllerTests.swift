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

    func testMenuIncludesInsertionModeSwitcherWithCurrentModeChecked() throws {
        var settings = AppSettings()
        settings.insertionMode = .live
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        _ = try StatusBarController(
            store: makeStatusBarStore(initialSettings: settings),
            settingsPresenter: FakeSettingsPresenter(),
            statusItem: statusItem
        )

        let modeMenu = try XCTUnwrap(statusItem.menu?.item(withTitle: "Mode")?.submenu)
        XCTAssertEqual(modeMenu.item(withTitle: "Paste into Active App")?.state, .off)
        XCTAssertEqual(modeMenu.item(withTitle: "Copy Only")?.state, .off)
        XCTAssertEqual(modeMenu.item(withTitle: "Live")?.state, .on)

        NSStatusBar.system.removeStatusItem(statusItem)
    }

    func testSelectingInsertionModeFromMenuUpdatesStore() throws {
        let store = makeStatusBarStore()
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let controller = try StatusBarController(
            store: store,
            settingsPresenter: FakeSettingsPresenter(),
            statusItem: statusItem
        )

        let liveItem = try XCTUnwrap(
            statusItem.menu?.item(withTitle: "Mode")?.submenu?.item(withTitle: "Live"))
        XCTAssertNotNil(liveItem.action)
        NSApp.sendAction(liveItem.action!, to: liveItem.target, from: liveItem)

        XCTAssertEqual(store.settings.insertionMode, .live)
        XCTAssertEqual(statusItem.menu?.item(withTitle: "Mode")?.submenu?.item(withTitle: "Live")?.state, .on)
        _ = controller

        NSStatusBar.system.removeStatusItem(statusItem)
    }
}

@MainActor
private func makeStatusBarStore(initialSettings: AppSettings = AppSettings()) -> AppStore {
    AppStore(
        initialSettings: initialSettings,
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
