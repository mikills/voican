import AppKit
import Foundation

@MainActor
final class AppRuntime {
    let store: AppStore
    let settingsWindowController: SettingsWindowController
    let statusBarController: StatusBarController?

    init(
        isRunningTests: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
        storeFactory: @MainActor () -> AppStore = { AppStore.live() },
        settingsWindowControllerFactory: @MainActor (AppStore) -> SettingsWindowController = {
            SettingsWindowController(store: $0)
        },
        statusBarControllerFactory: @MainActor (AppStore, any SettingsPresenting) throws -> StatusBarController = {
            try StatusBarController(store: $0, settingsPresenter: $1)
        },
        bootstrap: @MainActor (AppStore) -> Void = { $0.bootstrapIfNeeded() },
        reportFailure: @MainActor (AppStore, AppFailure) -> Void = { $0.reportFailure($1) }
    ) {
        let store = storeFactory()
        self.store = store

        let settingsWindowController = settingsWindowControllerFactory(store)
        self.settingsWindowController = settingsWindowController

        if isRunningTests {
            self.statusBarController = nil
            return
        }

        do {
            self.statusBarController = try statusBarControllerFactory(store, settingsWindowController)
        } catch let failure as AppFailure {
            self.statusBarController = nil
            reportFailure(store, failure)
        } catch {
            self.statusBarController = nil
            reportFailure(store, .shellSetupFailed(FailureDetails(error.localizedDescription)))
        }

        bootstrap(store)
    }
}
