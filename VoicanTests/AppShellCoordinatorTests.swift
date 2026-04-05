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
