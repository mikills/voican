import AppKit
import Foundation

@MainActor
final class AppBootstrapCoordinator {
    private let audioCapture: AudioCapturing
    private let settingsCoordinator: SettingsCoordinator
    private let shortcutManager: GlobalShortcutControlling
    private let preservedRecordingStore: any PreservedRecordingManaging
    private let logger: AppLogger
    private let notificationCenter: NotificationCenter

    private var didBootstrap = false
    // This token is created, replaced, and removed only on the main actor; `nonisolated(unsafe)`
    // allows cleanup from deinit, which is not actor-isolated.
    private nonisolated(unsafe) var didBecomeActiveObserver: NSObjectProtocol?

    init(
        audioCapture: AudioCapturing,
        settingsCoordinator: SettingsCoordinator,
        shortcutManager: GlobalShortcutControlling,
        preservedRecordingStore: any PreservedRecordingManaging,
        logger: AppLogger,
        notificationCenter: NotificationCenter = .default
    ) {
        self.audioCapture = audioCapture
        self.settingsCoordinator = settingsCoordinator
        self.shortcutManager = shortcutManager
        self.preservedRecordingStore = preservedRecordingStore
        self.logger = logger
        self.notificationCenter = notificationCenter
    }

    deinit {
        if let didBecomeActiveObserver {
            notificationCenter.removeObserver(didBecomeActiveObserver)
        }
    }

    func bootstrap(
        settings: AppSettings,
        onAudioLevel: @escaping @Sendable (Float) -> Void,
        onShortcut: @escaping @Sendable () -> Void,
        refreshPermissionStatuses: @escaping @Sendable () -> Void,
        refreshModelDownloadStatuses: @escaping @Sendable () -> Void,
        warmupModelIfAvailable: @escaping @Sendable (ModelChoice) -> Void,
        presentFailure: @escaping @Sendable (AppFailure) -> Void
    ) {
        guard !didBootstrap else { return }
        didBootstrap = true

        preservedRecordingStore.pruneRetainedRecordings()
        refreshPermissionStatuses()
        refreshModelDownloadStatuses()

        audioCapture.levelHandler = onAudioLevel
        shortcutManager.handler = onShortcut

        didBecomeActiveObserver = notificationCenter.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            refreshPermissionStatuses()
        }

        do {
            try settingsCoordinator.registerCurrentShortcut(settings)
        } catch let failure as AppFailure {
            presentFailure(failure)
        } catch {
            presentFailure(.invalidShortcut)
        }

        warmupModelIfAvailable(settings.selectedModel)

        logger.event(
            .app, "app_launch",
            metadata: [
                "model": settings.selectedModel.rawValue,
                "shortcut": settings.shortcut.displayString,
            ])
    }
}
