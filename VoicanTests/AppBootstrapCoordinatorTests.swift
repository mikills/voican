import AppKit
import XCTest

@testable import Voican

@MainActor
final class AppBootstrapCoordinatorTests: XCTestCase {

    func testBootstrapIsIdempotent() {
        let audioCapture = MockAudioCapturing()
        let shortcutManager = FakeShortcutManager()
        let preservedRecordingStore = FakePreservedRecordingStore()
        let coordinator = makeBootstrapCoordinator(
            audioCapture: audioCapture,
            shortcutManager: shortcutManager,
            preservedRecordingStore: preservedRecordingStore
        )

        let refreshPermissionStatusesCallCount = Locked<Int>(0)
        let refreshModelDownloadStatusesCallCount = Locked<Int>(0)

        coordinator.bootstrap(
            settings: AppSettings(),
            onAudioLevel: { _ in },
            onShortcut: {},
            refreshPermissionStatuses: { refreshPermissionStatusesCallCount.withLock { $0 += 1 } },
            refreshModelDownloadStatuses: { refreshModelDownloadStatusesCallCount.withLock { $0 += 1 } },
            warmupModelIfAvailable: { _ in },
            presentFailure: { _ in }
        )
        coordinator.bootstrap(
            settings: AppSettings(),
            onAudioLevel: { _ in },
            onShortcut: {},
            refreshPermissionStatuses: { refreshPermissionStatusesCallCount.withLock { $0 += 1 } },
            refreshModelDownloadStatuses: { refreshModelDownloadStatusesCallCount.withLock { $0 += 1 } },
            warmupModelIfAvailable: { _ in },
            presentFailure: { _ in }
        )

        XCTAssertEqual(preservedRecordingStore.pruneCallCount, 1)
        XCTAssertEqual(shortcutManager.registerCallCount, 1)
        XCTAssertEqual(refreshPermissionStatusesCallCount.value, 1)
        XCTAssertEqual(refreshModelDownloadStatusesCallCount.value, 1)
    }

    func testBootstrapAssignsAudioAndShortcutHandlers() {
        let audioCapture = MockAudioCapturing()
        let shortcutManager = FakeShortcutManager()
        let coordinator = makeBootstrapCoordinator(
            audioCapture: audioCapture,
            shortcutManager: shortcutManager
        )

        let capturedLevels = Locked<[Float]>([])
        let shortcutCallCount = Locked<Int>(0)

        coordinator.bootstrap(
            settings: AppSettings(),
            onAudioLevel: { level in capturedLevels.withLock { $0.append(level) } },
            onShortcut: { shortcutCallCount.withLock { $0 += 1 } },
            refreshPermissionStatuses: {},
            refreshModelDownloadStatuses: {},
            warmupModelIfAvailable: { _ in },
            presentFailure: { _ in }
        )

        audioCapture.levelHandler?(0.42)
        shortcutManager.handler?()

        XCTAssertEqual(capturedLevels.value, [0.42])
        XCTAssertEqual(shortcutCallCount.value, 1)
    }

    func testBootstrapRefreshesPermissionsWhenAppBecomesActive() async {
        let notificationCenter = NotificationCenter()
        let coordinator = makeBootstrapCoordinator(notificationCenter: notificationCenter)
        let didRefresh = expectation(description: "permission refresh on activate")
        let refreshPermissionStatusesCallCount = Locked<Int>(0)

        coordinator.bootstrap(
            settings: AppSettings(),
            onAudioLevel: { _ in },
            onShortcut: {},
            refreshPermissionStatuses: {
                let count = refreshPermissionStatusesCallCount.withLock {
                    $0 += 1
                    return $0
                }
                if count == 2 {
                    didRefresh.fulfill()
                }
            },
            refreshModelDownloadStatuses: {},
            warmupModelIfAvailable: { _ in },
            presentFailure: { _ in }
        )

        notificationCenter.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await fulfillment(of: [didRefresh], timeout: 1)
    }

    func testBootstrapPresentsInvalidShortcutFailureWhenRegistrationFails() {
        let shortcutManager = FakeShortcutManager()
        shortcutManager.shouldThrowOnRegister = true
        let coordinator = makeBootstrapCoordinator(shortcutManager: shortcutManager)

        let failures = Locked<[AppFailure]>([])

        coordinator.bootstrap(
            settings: AppSettings(),
            onAudioLevel: { _ in },
            onShortcut: {},
            refreshPermissionStatuses: {},
            refreshModelDownloadStatuses: {},
            warmupModelIfAvailable: { _ in },
            presentFailure: { failure in failures.withLock { $0.append(failure) } }
        )

        XCTAssertEqual(failures.value, [.invalidShortcut])
    }

    func testBootstrapWarmsSelectedModelOnce() {
        let coordinator = makeBootstrapCoordinator()
        let warmedModels = Locked<[ModelChoice]>([])

        coordinator.bootstrap(
            settings: AppSettings(selectedModel: .whisperSmall),
            onAudioLevel: { _ in },
            onShortcut: {},
            refreshPermissionStatuses: {},
            refreshModelDownloadStatuses: {},
            warmupModelIfAvailable: { model in warmedModels.withLock { $0.append(model) } },
            presentFailure: { _ in }
        )
        coordinator.bootstrap(
            settings: AppSettings(selectedModel: .whisperLargeV3Turbo),
            onAudioLevel: { _ in },
            onShortcut: {},
            refreshPermissionStatuses: {},
            refreshModelDownloadStatuses: {},
            warmupModelIfAvailable: { model in warmedModels.withLock { $0.append(model) } },
            presentFailure: { _ in }
        )

        XCTAssertEqual(warmedModels.value, [.whisperSmall])
    }
}

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) {
        storage = value
    }

    var value: Value {
        lock.withLock { storage }
    }

    @discardableResult
    func withLock<Result>(_ body: (inout Value) -> Result) -> Result {
        lock.withLock {
            body(&storage)
        }
    }
}

@MainActor
private func makeBootstrapCoordinator(
    audioCapture: MockAudioCapturing = MockAudioCapturing(),
    shortcutManager: FakeShortcutManager = FakeShortcutManager(),
    preservedRecordingStore: FakePreservedRecordingStore = FakePreservedRecordingStore(),
    notificationCenter: NotificationCenter = NotificationCenter()
) -> AppBootstrapCoordinator {
    let settingsStore = AppSettingsStore(defaults: UserDefaults(suiteName: "VoicanTests.Bootstrap.\(UUID().uuidString)")!)
    let settingsCoordinator = SettingsCoordinator(
        settingsStore: settingsStore,
        shortcutManager: shortcutManager,
        launchAtLoginService: FakeLaunchAtLoginService(),
        logger: AppLogger()
    )

    return AppBootstrapCoordinator(
        audioCapture: audioCapture,
        settingsCoordinator: settingsCoordinator,
        shortcutManager: shortcutManager,
        preservedRecordingStore: preservedRecordingStore,
        logger: AppLogger(),
        notificationCenter: notificationCenter
    )
}
