import AppKit
import XCTest

@testable import Voican

@MainActor
final class AppRuntimeTests: XCTestCase {

    func testInitSkipsStatusBarAndBootstrapWhenRunningTests() {
        let store = makeRuntimeTestStore()
        let bootstrapCallCount = Counter()
        let statusBarFactoryCallCount = Counter()

        let runtime = AppRuntime(
            isRunningTests: true,
            storeFactory: { store },
            statusBarControllerFactory: { _, _ in
                statusBarFactoryCallCount.increment()
                return try makeRuntimeStatusBarController(store: store)
            },
            bootstrap: { _ in bootstrapCallCount.increment() }
        )

        XCTAssertIdentical(runtime.store, store)
        XCTAssertNil(runtime.statusBarController)
        XCTAssertEqual(statusBarFactoryCallCount.value, 0)
        XCTAssertEqual(bootstrapCallCount.value, 0)
    }

    func testInitBuildsStatusBarAndBootstrapsWhenNotRunningTests() throws {
        let store = makeRuntimeTestStore()
        let bootstrapCallCount = Counter()

        let runtime = AppRuntime(
            isRunningTests: false,
            storeFactory: { store },
            statusBarControllerFactory: { _, presenter in
                try makeRuntimeStatusBarController(store: store, settingsPresenter: presenter)
            },
            bootstrap: { _ in bootstrapCallCount.increment() }
        )

        XCTAssertNotNil(runtime.statusBarController)
        XCTAssertEqual(bootstrapCallCount.value, 1)
        cleanupStatusItem(for: runtime.statusBarController)
    }

    func testInitReportsShellSetupFailureForUnexpectedStatusBarError() {
        let store = makeRuntimeTestStore()
        let reportedFailures = FailureRecorder()
        let bootstrapCallCount = Counter()

        let runtime = AppRuntime(
            isRunningTests: false,
            storeFactory: { store },
            statusBarControllerFactory: { _, _ in
                throw NSError(domain: "VoicanTests", code: 7, userInfo: [NSLocalizedDescriptionKey: "boom"])
            },
            bootstrap: { _ in bootstrapCallCount.increment() },
            reportFailure: { _, failure in reportedFailures.append(failure) }
        )

        XCTAssertNil(runtime.statusBarController)
        XCTAssertEqual(reportedFailures.value, [.shellSetupFailed(FailureDetails("boom"))])
        XCTAssertEqual(bootstrapCallCount.value, 1)
    }
}

@MainActor
private func makeRuntimeTestStore() -> AppStore {
    AppStore(
        initialSettings: AppSettings(),
        settingsStore: AppSettingsStore(defaults: UserDefaults(suiteName: "VoicanTests.Runtime.\(UUID().uuidString)")!),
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
private func makeRuntimeStatusBarController(
    store: AppStore,
    settingsPresenter: any SettingsPresenting = FakeRuntimeSettingsPresenter()
) throws -> StatusBarController {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    return try StatusBarController(
        store: store,
        settingsPresenter: settingsPresenter,
        statusItem: statusItem
    )
}

@MainActor
private func cleanupStatusItem(for controller: StatusBarController?) {
    guard let statusItem = Mirror(reflecting: controller as Any).descendant("statusItem") as? NSStatusItem else {
        return
    }
    NSStatusBar.system.removeStatusItem(statusItem)
}

@MainActor
private final class FakeRuntimeSettingsPresenter: SettingsPresenting {
    func show() {}
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int { lock.withLock { storage } }

    func increment() {
        lock.withLock { storage += 1 }
    }
}

private final class FailureRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [AppFailure] = []

    var value: [AppFailure] { lock.withLock { storage } }

    func append(_ failure: AppFailure) {
        lock.withLock { storage.append(failure) }
    }
}
