import XCTest

@testable import Voican

@MainActor
final class AppShellCoordinatorTests: XCTestCase {

    func testSyncRecordingHUDPresentsForActiveDictationPhases() {
        let hud = FakeRecordingHUDController()
        let coordinator = AppShellCoordinator(recordingHUDController: hud, logger: AppLogger())
        let store = makeShellTestStore(recordingHUDController: hud)

        for phase in [DictationPhase.recording, .processing, .inserting] {
            var resetCallCount = 0
            coordinator.syncRecordingHUD(for: phase, store: store) {
                resetCallCount += 1
            }

            XCTAssertEqual(hud.presentCallCount, [DictationPhase.recording, .processing, .inserting].firstIndex(of: phase)! + 1)
            XCTAssertEqual(hud.dismissCallCount, 0)
            XCTAssertEqual(resetCallCount, 0)
        }
    }

    func testSyncRecordingHUDDismissesAndResetsForInactivePhases() {
        let phases: [DictationPhase] = [
            .idle,
            .success,
            .error(AppErrorMapper.map(.microphoneDenied)),
        ]

        for phase in phases {
            let hud = FakeRecordingHUDController()
            let coordinator = AppShellCoordinator(recordingHUDController: hud, logger: AppLogger())
            let store = makeShellTestStore(recordingHUDController: hud)
            var resetCallCount = 0

            coordinator.syncRecordingHUD(for: phase, store: store) {
                resetCallCount += 1
            }

            XCTAssertEqual(hud.presentCallCount, 0)
            XCTAssertEqual(hud.dismissCallCount, 1)
            XCTAssertEqual(resetCallCount, 1)
        }
    }

    func testRecordingHUDUsesFrontmostDisplayVisibleFrame() {
        let visibleFrame = NSRect(x: 1440, y: 60, width: 1280, height: 800)
        let selector = StubHUDDisplaySelector(displayFrame: visibleFrame)
        let controller = RecordingHUDController(displaySelector: selector)
        let store = makeShellTestStore(recordingHUDController: FakeRecordingHUDController())

        controller.present(store: store)

        XCTAssertEqual(controller.currentPanelFrame?.origin.x, visibleFrame.maxX - 220 - 20)
        XCTAssertEqual(controller.currentPanelFrame?.origin.y, visibleFrame.maxY - 110 - 20)
        XCTAssertEqual(controller.currentPanelLevel, .statusBar)
    }

    func testFrontmostDisplaySelectorFallsBackToMainVisibleFrame() {
        let mainScreen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: NSRect(x: 0, y: 40, width: 1440, height: 860),
            isMain: true
        )
        let secondaryScreen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 1440, y: 0, width: 1280, height: 900),
            visibleFrame: NSRect(x: 1440, y: 60, width: 1280, height: 800),
            isMain: false
        )
        let selector = FrontmostAppHUDDisplaySelector(
            frontmostApplicationProvider: { nil },
            windowInfoProvider: { [] },
            screenFramesProvider: { [mainScreen, secondaryScreen] }
        )

        XCTAssertEqual(selector.displayFrameForHUD(), mainScreen.visibleFrame)
    }

    func testFrontmostDisplaySelectorUsesOnlySingleDisplayWhenPresent() {
        let frontmostApp = NSRunningApplication.current
        let screen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: NSRect(x: 0, y: 38, width: 1512, height: 944),
            isMain: true
        )
        let selector = FrontmostAppHUDDisplaySelector(
            frontmostApplicationProvider: { frontmostApp },
            windowInfoProvider: {
                [[
                    kCGWindowOwnerPID as String: frontmostApp.processIdentifier,
                    kCGWindowLayer as String: 0,
                    kCGWindowBounds as String: CGRect(x: 120, y: 120, width: 900, height: 700).dictionaryRepresentation,
                ]]
            },
            screenFramesProvider: { [screen] }
        )

        XCTAssertEqual(selector.displayFrameForHUD(), screen.visibleFrame)
    }

    func testFrontmostDisplaySelectorUsesLargestFrontmostWindowIntersection() {
        let frontmostApp = NSRunningApplication.current
        let mainScreen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: NSRect(x: 0, y: 40, width: 1440, height: 860),
            isMain: true
        )
        let secondaryScreen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 1440, y: 0, width: 1280, height: 900),
            visibleFrame: NSRect(x: 1440, y: 60, width: 1280, height: 800),
            isMain: false
        )
        let selector = FrontmostAppHUDDisplaySelector(
            frontmostApplicationProvider: { frontmostApp },
            windowInfoProvider: {
                [[
                    kCGWindowOwnerPID as String: frontmostApp.processIdentifier,
                    kCGWindowBounds as String: CGRect(x: 1500, y: 100, width: 900, height: 700).dictionaryRepresentation,
                ]]
            },
            screenFramesProvider: { [mainScreen, secondaryScreen] }
        )

        XCTAssertEqual(selector.displayFrameForHUD(), secondaryScreen.visibleFrame)
    }

    func testFrontmostDisplaySelectorIgnoresTinyAndNonStandardLayerWindows() {
        let frontmostApp = NSRunningApplication.current
        let mainScreen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: NSRect(x: 0, y: 40, width: 1440, height: 860),
            isMain: true
        )
        let secondaryScreen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 1440, y: 0, width: 1280, height: 900),
            visibleFrame: NSRect(x: 1440, y: 60, width: 1280, height: 800),
            isMain: false
        )
        let selector = FrontmostAppHUDDisplaySelector(
            frontmostApplicationProvider: { frontmostApp },
            windowInfoProvider: {
                [
                    [
                        kCGWindowOwnerPID as String: frontmostApp.processIdentifier,
                        kCGWindowLayer as String: 3,
                        kCGWindowBounds as String: CGRect(x: 1500, y: 100, width: 900, height: 700).dictionaryRepresentation,
                    ],
                    [
                        kCGWindowOwnerPID as String: frontmostApp.processIdentifier,
                        kCGWindowLayer as String: 0,
                        kCGWindowBounds as String: CGRect(x: 1510, y: 110, width: 120, height: 90).dictionaryRepresentation,
                    ],
                    [
                        kCGWindowOwnerPID as String: frontmostApp.processIdentifier,
                        kCGWindowLayer as String: 0,
                        kCGWindowBounds as String: CGRect(x: 120, y: 100, width: 800, height: 650).dictionaryRepresentation,
                    ],
                ]
            },
            screenFramesProvider: { [mainScreen, secondaryScreen] }
        )

        XCTAssertEqual(selector.displayFrameForHUD(), mainScreen.visibleFrame)
    }

    func testFrontmostDisplaySelectorConvertsCoreGraphicsCoordinatesBeforeIntersecting() {
        let frontmostApp = NSRunningApplication.current
        let mainScreen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: NSRect(x: 0, y: 40, width: 1440, height: 860),
            isMain: true
        )
        let upperScreen = FrontmostAppHUDDisplaySelector.ScreenFrame(
            frame: NSRect(x: 0, y: 900, width: 1440, height: 900),
            visibleFrame: NSRect(x: 0, y: 940, width: 1440, height: 860),
            isMain: false
        )
        let selector = FrontmostAppHUDDisplaySelector(
            frontmostApplicationProvider: { frontmostApp },
            windowInfoProvider: {
                [[
                    kCGWindowOwnerPID as String: frontmostApp.processIdentifier,
                    kCGWindowLayer as String: 0,
                    kCGWindowBounds as String: CGRect(x: 100, y: -760, width: 900, height: 700).dictionaryRepresentation,
                ]]
            },
            screenFramesProvider: { [mainScreen, upperScreen] }
        )

        XCTAssertEqual(selector.displayFrameForHUD(), upperScreen.visibleFrame)
    }
}

@MainActor
private final class StubHUDDisplaySelector: HUDDisplaySelecting {
    private let displayFrame: NSRect?

    init(displayFrame: NSRect?) {
        self.displayFrame = displayFrame
    }

    func displayFrameForHUD() -> NSRect? {
        displayFrame
    }
}

@MainActor
private func makeShellTestStore(
    recordingHUDController: any RecordingHUDControlling
) -> AppStore {
    AppStore(
        initialSettings: AppSettings(),
        settingsStore: AppSettingsStore(defaults: UserDefaults(suiteName: "VoicanTests.Shell.\(UUID().uuidString)")!),
        permissionController: FakePermissionController(),
        audioCapture: MockAudioCapturing(),
        transcriber: FakeSpeechTranscriber(),
        inserter: FakeTextInserter(),
        clipboardNotifier: FakeClipboardNotifier(),
        shortcutManager: FakeShortcutManager(),
        launchAtLoginService: FakeLaunchAtLoginService(),
        logger: AppLogger(),
        recordingHUDController: recordingHUDController
    )
}
