import Foundation
import XCTest

@testable import Voican

@MainActor
final class SettingsCoordinatorTests: XCTestCase {

    func testApplyRollsBackPersistedShortcutWhenRegistrationFails() throws {
        let suiteName = "VoicanTests.SettingsCoordinator.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settingsStore = AppSettingsStore(defaults: defaults)
        let shortcutManager = FakeShortcutManager()
        let coordinator = SettingsCoordinator(
            settingsStore: settingsStore,
            shortcutManager: shortcutManager,
            launchAtLoginService: FakeLaunchAtLoginService(),
            logger: AppLogger()
        )
        let original = AppSettings()
        try settingsStore.persist(original)
        shortcutManager.shouldThrowOnRegister = true
        let replacement = GlobalShortcut(keyCode: 3, modifiers: [.command])

        XCTAssertThrowsError(
            try coordinator.apply(currentSettings: original) { $0.shortcut = replacement }
        ) {
            XCTAssertEqual($0 as? AppFailure, .invalidShortcut)
        }

        XCTAssertEqual(settingsStore.load(), original)
        XCTAssertEqual(shortcutManager.registerCallCount, 2)
        XCTAssertEqual(shortcutManager.unregisterCallCount, 0)
    }
}
