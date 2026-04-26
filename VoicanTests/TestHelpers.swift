import Carbon
import XCTest

@testable import Voican

final class MockAudioCapturing: AudioCapturing {
    var levelHandler: (@Sendable (Float) -> Void)?

    var startRecordingResult: Result<URL, Error> = .success(URL(fileURLWithPath: "/tmp/test.wav"))
    var stopRecordingResult: Result<URL, Error> = .success(URL(fileURLWithPath: "/tmp/test.wav"))
    var cancelCallCount = 0
    var startCallCount = 0
    var stopCallCount = 0

    func startRecording() throws -> URL {
        startCallCount += 1
        return try startRecordingResult.get()
    }

    func stopRecording() throws -> URL {
        stopCallCount += 1
        return try stopRecordingResult.get()
    }

    func cancel() {
        cancelCallCount += 1
    }
}

final class FakeSpeechTranscriber: @unchecked Sendable, SpeechTranscriber {
    var warmupResult: Result<Void, Error> = .success(())
    var transcribeResult: Result<TranscriptionResult, Error> = .success(
        TranscriptionResult(text: "Hello world.", segments: [])
    )
    var cancelCallCount = 0
    var warmupCallCount = 0
    var transcribeCallCount = 0

    func warmup(model: ModelChoice) async throws {
        warmupCallCount += 1
        try warmupResult.get()
    }

    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        transcribeCallCount += 1
        return try transcribeResult.get()
    }

    func cancel() async {
        cancelCallCount += 1
    }
}

final class BlockingSpeechTranscriber: @unchecked Sendable, SpeechTranscriber {
    var warmupResult: Result<Void, Error> = .success(())
    private let lock = NSLock()
    private var transcribeContinuation: CheckedContinuation<TranscriptionResult, Error>?
    private var transcribeStartContinuation: CheckedContinuation<Void, Never>?

    private(set) var cancelCallCount = 0
    private(set) var transcribeCallCount = 0

    func warmup(model: ModelChoice) async throws {
        try warmupResult.get()
    }

    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        let startContinuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            transcribeCallCount += 1
            let continuation = transcribeStartContinuation
            transcribeStartContinuation = nil
            return continuation
        }
        startContinuation?.resume()

        return try await withCheckedThrowingContinuation { continuation in
            lock.withLock {
                transcribeContinuation = continuation
            }
        }
    }

    func cancel() async {
        lock.withLock {
            cancelCallCount += 1
        }
    }

    func waitForTranscribeStart() async {
        if lock.withLock({ transcribeCallCount > 0 }) {
            return
        }

        await withCheckedContinuation { continuation in
            let shouldResumeImmediately = lock.withLock { () -> Bool in
                if transcribeCallCount > 0 {
                    return true
                }

                transcribeStartContinuation = continuation
                return false
            }

            if shouldResumeImmediately {
                continuation.resume()
            }
        }
    }

    func completeTranscription(
        with result: Result<TranscriptionResult, Error> = .success(
            TranscriptionResult(text: "Hello world.", segments: [])
        )
    ) {
        let continuation = lock.withLock { () -> CheckedContinuation<TranscriptionResult, Error>? in
            let continuation = transcribeContinuation
            transcribeContinuation = nil
            return continuation
        }

        switch result {
        case .success(let transcriptionResult):
            continuation?.resume(returning: transcriptionResult)
        case .failure(let error):
            continuation?.resume(throwing: error)
        }
    }
}

final class ControlledWarmupTranscriber: @unchecked Sendable, SpeechTranscriber {
    private let lock = NSLock()
    private var warmupContinuation: CheckedContinuation<Void, Error>?
    private var warmupStartContinuation: CheckedContinuation<Void, Never>?
    private(set) var warmupCallCount = 0

    func warmup(model: ModelChoice) async throws {
        let startContinuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            warmupCallCount += 1
            let c = warmupStartContinuation
            warmupStartContinuation = nil
            return c
        }
        startContinuation?.resume()

        try await withCheckedThrowingContinuation { continuation in
            lock.withLock { warmupContinuation = continuation }
        }
    }

    func waitForWarmupStart() async {
        if lock.withLock({ warmupCallCount > 0 }) { return }
        await withCheckedContinuation { continuation in
            let immediate = lock.withLock { () -> Bool in
                if warmupCallCount > 0 { return true }
                warmupStartContinuation = continuation
                return false
            }
            if immediate { continuation.resume() }
        }
    }

    func completeWarmup() {
        let c = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            let c = warmupContinuation
            warmupContinuation = nil
            return c
        }
        c?.resume(returning: ())
    }

    func transcribe(
        audioFileURL: URL, model: ModelChoice, autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        TranscriptionResult(text: "", segments: [])
    }

    func cancel() async {}
}

final class FakeClipboardNotifier: @unchecked Sendable, ClipboardNotificationDelivering {
    var notifyCallCount = 0

    func notifyTranscriptCopied() async {
        notifyCallCount += 1
    }
}

final class FakeShortcutManager: GlobalShortcutControlling {
    var handler: (@Sendable () -> Void)?
    var registerCallCount = 0
    var unregisterCallCount = 0
    var shouldThrowOnRegister = false

    func register(shortcut: GlobalShortcut) throws {
        registerCallCount += 1
        if shouldThrowOnRegister {
            throw AppFailure.invalidShortcut
        }
    }

    func unregister() {
        unregisterCallCount += 1
    }
}

final class FakeCarbonHotKeySystem: CarbonHotKeySysteming {
    var registerStatus: OSStatus = noErr
    var installStatus: OSStatus = noErr
    var registeredShortcuts: [(keyCode: UInt32, modifiers: UInt32)] = []
    var unregisterCallCount = 0
    var removeEventHandlerCallCount = 0
    private(set) var installedUserData: UnsafeMutableRawPointer?

    private var nextHotKeyRefStorage = UnsafeMutableRawPointer.allocate(
        byteCount: 1,
        alignment: 1
    )
    private var nextEventHandlerRefStorage = UnsafeMutableRawPointer.allocate(
        byteCount: 1,
        alignment: 1
    )

    deinit {
        nextHotKeyRefStorage.deallocate()
        nextEventHandlerRefStorage.deallocate()
    }

    func registerHotKey(
        keyCode: UInt32,
        modifiers: UInt32,
        hotKeyID: EventHotKeyID,
        hotKeyRef: inout EventHotKeyRef?
    ) -> OSStatus {
        registeredShortcuts.append((keyCode, modifiers))
        if registerStatus == noErr {
            hotKeyRef = EventHotKeyRef(nextHotKeyRefStorage)
        }
        return registerStatus
    }

    func unregisterHotKey(_ hotKeyRef: EventHotKeyRef) {
        unregisterCallCount += 1
    }

    func installHotKeyHandler(
        userData: UnsafeMutableRawPointer,
        handlerRef: inout EventHandlerRef?
    ) -> OSStatus {
        installedUserData = userData
        if installStatus == noErr {
            handlerRef = EventHandlerRef(nextEventHandlerRefStorage)
        }
        return installStatus
    }

    func removeEventHandler(_ handlerRef: EventHandlerRef) {
        removeEventHandlerCallCount += 1
    }

    func triggerInstalledHandler() {
        _ = GlobalShortcutManager.handleHotKeyPressed(userData: installedUserData)
    }
}

final class FakeLaunchAtLoginService: LaunchAtLoginControlling {
    var setEnabledCallCount = 0
    var lastValue: Bool?
    var shouldThrow = false

    func setEnabled(_ enabled: Bool) throws {
        setEnabledCallCount += 1
        lastValue = enabled
        if shouldThrow {
            throw AppFailure.launchAtLoginFailed(FailureDetails("Test failure"))
        }
    }
}

@MainActor
final class FakePermissionController: PermissionControlling {
    var microphoneStatusValue: PermissionStatus = .granted
    var requestedMicrophoneStatus: PermissionStatus = .granted
    var accessibilityStatusValue: PermissionStatus = .granted
    var openedPane: SystemSettingsPane?
    private(set) var microphoneStatusCallCount = 0
    private(set) var accessibilityStatusCallCount = 0

    func microphoneStatus() -> PermissionStatus {
        microphoneStatusCallCount += 1
        return microphoneStatusValue
    }

    func requestMicrophoneAccess() async -> PermissionStatus {
        requestedMicrophoneStatus
    }

    func accessibilityStatus(prompt: Bool) -> PermissionStatus {
        accessibilityStatusCallCount += 1
        return accessibilityStatusValue
    }

    func openSystemSettings(_ pane: SystemSettingsPane) {
        openedPane = pane
    }
}

@MainActor
final class FakeAccessibilityPermissionMonitor: AccessibilityPermissionMonitoring {
    var statusValue: PermissionStatus = .granted
    var promptedStatuses: [Bool] = []
    var stopCallCount = 0
    var startedPollingMaxChecks: [Int] = []
    var onGranted: (@MainActor () -> Void)?

    func status(prompt: Bool) -> PermissionStatus {
        promptedStatuses.append(prompt)
        return statusValue
    }

    func stop() {
        stopCallCount += 1
    }

    func startPolling(maxChecks: Int, onGranted: @escaping @MainActor () -> Void) {
        startedPollingMaxChecks.append(maxChecks)
        self.onGranted = onGranted
    }
}

@MainActor
final class FakeTextInserter: TextInserting {
    var insertedTexts: [String] = []
    var insertedSettings: [AppSettings] = []
    var result: Result<Void, Error> = .success(())
    var cancelCallCount = 0

    func insert(text: String, settings: AppSettings) async throws {
        insertedTexts.append(text)
        insertedSettings.append(settings)
        try result.get()
    }

    func cancel() async {
        cancelCallCount += 1
    }
}

@MainActor
final class BlockingTextInserter: TextInserting {
    var insertedTexts: [String] = []
    var insertedSettings: [AppSettings] = []
    private(set) var cancelCallCount = 0

    private var insertContinuation: CheckedContinuation<Void, Error>?
    private var insertStartContinuation: CheckedContinuation<Void, Never>?

    func insert(text: String, settings: AppSettings) async throws {
        insertedTexts.append(text)
        insertedSettings.append(settings)
        insertStartContinuation?.resume()
        insertStartContinuation = nil

        try await withCheckedThrowingContinuation { continuation in
            insertContinuation = continuation
        }
    }

    func waitForInsertStart() async {
        if !insertedTexts.isEmpty {
            return
        }

        await withCheckedContinuation { continuation in
            insertStartContinuation = continuation
        }
    }

    func finishInsertion(with result: Result<Void, Error> = .success(())) {
        let continuation = insertContinuation
        insertContinuation = nil

        switch result {
        case .success:
            continuation?.resume(returning: ())
        case .failure(let error):
            continuation?.resume(throwing: error)
        }
    }

    func cancel() async {
        cancelCallCount += 1
        let continuation = insertContinuation
        insertContinuation = nil
        continuation?.resume(throwing: CancellationError())
    }
}

final class ControlledSleepController: @unchecked Sendable {
    private let lock = NSLock()
    private var sleepContinuation: CheckedContinuation<Void, Error>?
    private var sleepStartContinuation: CheckedContinuation<Void, Never>?
    private var hasScheduledSleep = false

    func sleep(for duration: Duration) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let startContinuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                    hasScheduledSleep = true
                    sleepContinuation = continuation
                    let continuation = sleepStartContinuation
                    sleepStartContinuation = nil
                    return continuation
                }
                startContinuation?.resume()
            }
        } onCancel: {
            self.resumeSleep(with: .failure(CancellationError()))
        }
    }

    func waitForSleepToBeScheduled() async {
        if lock.withLock({ hasScheduledSleep }) {
            return
        }

        await withCheckedContinuation { continuation in
            let shouldResumeImmediately = lock.withLock { () -> Bool in
                if hasScheduledSleep {
                    return true
                }

                sleepStartContinuation = continuation
                return false
            }

            if shouldResumeImmediately {
                continuation.resume()
            }
        }
    }

    func resumeSleep() {
        resumeSleep(with: .success(()))
    }

    private func resumeSleep(with result: Result<Void, Error>) {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            let continuation = sleepContinuation
            sleepContinuation = nil
            hasScheduledSleep = false
            return continuation
        }

        switch result {
        case .success:
            continuation?.resume(returning: ())
        case .failure(let error):
            continuation?.resume(throwing: error)
        }
    }
}

@MainActor
final class FakeRecordingHUDController: RecordingHUDControlling {
    private(set) var presentCallCount = 0
    private(set) var dismissCallCount = 0

    func present(store: AppStore) {
        presentCallCount += 1
    }

    func dismiss() {
        dismissCallCount += 1
    }
}

@MainActor
final class FakeModelDownloadService: ModelDownloadManaging {
    var availableModels = Set<ModelChoice>()
    var downloadCallCount = 0
    var cancelCallCount = 0
    private var progressHandler: ModelDownloadProgressHandler?
    private var continuation: CheckedContinuation<Void, Error>?

    func isModelAvailable(_ model: ModelChoice) -> Bool {
        availableModels.contains(model)
    }

    func download(_ model: ModelChoice, progressHandler: ModelDownloadProgressHandler?) async throws {
        downloadCallCount += 1
        self.progressHandler = progressHandler
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
        }
        try Task.checkCancellation()
        availableModels.insert(model)
    }

    func cancel() {
        cancelCallCount += 1
        progressHandler = nil
        continuation?.resume(throwing: CancellationError())
        continuation = nil
    }

    func completeDownload() {
        continuation?.resume(returning: ())
        continuation = nil
        progressHandler = nil
    }

    func reportProgress(_ progress: Double?) {
        progressHandler?(progress)
    }
}

@MainActor
final class FakePreservedRecordingStore: PreservedRecordingManaging {
    var preservedURL: URL?
    private(set) var preservedRequests: [(URL, String)] = []
    private(set) var pruneCallCount = 0

    func preserveRecordingForRetry(at audioURL: URL, reason: String) -> URL? {
        preservedRequests.append((audioURL, reason))
        return preservedURL
    }

    func pruneRetainedRecordings() {
        pruneCallCount += 1
    }
}

final class ControlledPermissionRequester: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<PermissionStatus, Never>?
    private var requestStartContinuation: CheckedContinuation<Void, Never>?
    private(set) var requestCallCount = 0

    func request(trigger: TriggerSource) async -> PermissionStatus {
        let startContinuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            requestCallCount += 1
            let continuation = requestStartContinuation
            requestStartContinuation = nil
            return continuation
        }
        startContinuation?.resume()

        return await withCheckedContinuation { continuation in
            lock.withLock {
                self.continuation = continuation
            }
        }
    }

    func waitForRequest() async {
        if lock.withLock({ requestCallCount > 0 }) {
            return
        }

        await withCheckedContinuation { continuation in
            let shouldResumeImmediately = lock.withLock { () -> Bool in
                if requestCallCount > 0 {
                    return true
                }

                requestStartContinuation = continuation
                return false
            }

            if shouldResumeImmediately {
                continuation.resume()
            }
        }
    }

    func resume(with status: PermissionStatus) {
        let continuation = lock.withLock { () -> CheckedContinuation<PermissionStatus, Never>? in
            let continuation = self.continuation
            self.continuation = nil
            return continuation
        }
        continuation?.resume(returning: status)
    }
}

@MainActor
func makeTestRecordingURL() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathExtension("wav")
    try Data(count: 2_048).write(to: url)
    return url
}
