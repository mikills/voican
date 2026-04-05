import Foundation

@MainActor
final class SettingsCoordinator {
    private let settingsStore: AppSettingsStore
    private let shortcutManager: GlobalShortcutControlling
    private let launchAtLoginService: LaunchAtLoginControlling
    private let logger: AppLogger

    init(
        settingsStore: AppSettingsStore,
        shortcutManager: GlobalShortcutControlling,
        launchAtLoginService: LaunchAtLoginControlling,
        logger: AppLogger
    ) {
        self.settingsStore = settingsStore
        self.shortcutManager = shortcutManager
        self.launchAtLoginService = launchAtLoginService
        self.logger = logger
    }

    func registerCurrentShortcut(_ settings: AppSettings) throws {
        try shortcutManager.register(shortcut: settings.shortcut)
    }

    func apply(
        currentSettings: AppSettings,
        mutate: (inout AppSettings) -> Void
    ) throws -> AppSettings {
        let previous = currentSettings
        var updated = currentSettings
        mutate(&updated)
        guard updated != previous else { return currentSettings }

        do {
            try settingsStore.persist(updated)

            if previous.shortcut != updated.shortcut {
                try shortcutManager.register(shortcut: updated.shortcut)
            }

            if previous.launchAtLogin != updated.launchAtLogin {
                try launchAtLoginService.setEnabled(updated.launchAtLogin)
            }

            return updated
        } catch let failure as AppFailure {
            rollback(to: previous)
            throw failure
        } catch {
            rollback(to: previous)
            throw AppFailure.settingsPersistenceFailed(FailureDetails(error.localizedDescription))
        }
    }

    private func rollback(to previous: AppSettings) {
        do {
            try settingsStore.persist(previous)
        } catch {
            logger.error(
                .app, "rollback_persist_failed", metadata: ["error": error.localizedDescription])
        }

        do {
            try shortcutManager.register(shortcut: previous.shortcut)
        } catch {
            logger.error(
                .app, "rollback_shortcut_failed", metadata: ["error": error.localizedDescription])
        }

        do {
            try launchAtLoginService.setEnabled(previous.launchAtLogin)
        } catch {
            logger.error(
                .app, "rollback_launch_at_login_failed",
                metadata: ["error": error.localizedDescription])
        }
    }
}
