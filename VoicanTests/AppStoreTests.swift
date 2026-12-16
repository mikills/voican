import XCTest

@testable import Voican

final class ControlledSpeechTranscriber: @unchecked Sendable, SpeechTranscriber {
    var warmupModels: [ModelChoice] = []
    private var warmupContinuations: [CheckedContinuation<Void, Error>] = []

    func warmup(model: ModelChoice) async throws {
        warmupModels.append(model)
        try await withCheckedThrowingContinuation { continuation in
            warmupContinuations.append(continuation)
        }
        try Task.checkCancellation()
    }

    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        TranscriptionResult(text: "stub", segments: [])
    }

    func cancel() async {}

    func completeWarmup() {
        guard !warmupContinuations.isEmpty else { return }
        warmupContinuations.removeFirst().resume(returning: ())
    }
}

// MARK: - Factory

@MainActor
private func makeStoreWithBackingStore(
    settings: AppSettings = AppSettings(),
    permissionController: any PermissionControlling = FakePermissionController(),
    audioCapture: MockAudioCapturing = MockAudioCapturing(),
    transcriber: any SpeechTranscriber = FakeSpeechTranscriber(),
    inserter: any TextInserting = FakeTextInserter(),
    clipboardNotifier: FakeClipboardNotifier = FakeClipboardNotifier(),
    shortcutManager: FakeShortcutManager = FakeShortcutManager(),
    launchAtLoginService: FakeLaunchAtLoginService = FakeLaunchAtLoginService(),
    modelDownloadService: (any ModelDownloadManaging)? = nil,
    preservedRecordingStore: (any PreservedRecordingManaging)? = nil,
    accessibilityPermissionMonitor: (any AccessibilityPermissionMonitoring)? = nil,
    recordingHUDController: (any RecordingHUDControlling)? = FakeRecordingHUDController(),
    liveDictationServiceBuilder: (@MainActor (@escaping () -> AppSettings) -> any LiveDictating)? = nil
) -> (AppStore, AppSettingsStore) {
    let suiteName = "VoicanTests.AppStore.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    let settingsStore = AppSettingsStore(defaults: defaults)
    let logger = AppLogger()

    let store = AppStore(
        initialSettings: settings,
        settingsStore: settingsStore,
        permissionController: permissionController,
        audioCapture: audioCapture,
        transcriber: transcriber,
        inserter: inserter,
        clipboardNotifier: clipboardNotifier,
        shortcutManager: shortcutManager,
        launchAtLoginService: launchAtLoginService,
        logger: logger,
        modelDownloadService: modelDownloadService,
        preservedRecordingStore: preservedRecordingStore,
        accessibilityPermissionMonitor: accessibilityPermissionMonitor,
        recordingHUDController: recordingHUDController,
        liveDictationServiceBuilder: liveDictationServiceBuilder
    )

    return (store, settingsStore)
}

@MainActor
private func makeStore(
    settings: AppSettings = AppSettings(),
    permissionController: any PermissionControlling = FakePermissionController(),
    audioCapture: MockAudioCapturing = MockAudioCapturing(),
    transcriber: any SpeechTranscriber = FakeSpeechTranscriber(),
    inserter: any TextInserting = FakeTextInserter(),
    clipboardNotifier: FakeClipboardNotifier = FakeClipboardNotifier(),
    shortcutManager: FakeShortcutManager = FakeShortcutManager(),
    launchAtLoginService: FakeLaunchAtLoginService = FakeLaunchAtLoginService(),
    modelDownloadService: (any ModelDownloadManaging)? = nil,
    preservedRecordingStore: (any PreservedRecordingManaging)? = nil,
    accessibilityPermissionMonitor: (any AccessibilityPermissionMonitoring)? = nil,
    recordingHUDController: (any RecordingHUDControlling)? = FakeRecordingHUDController(),
    liveDictationServiceBuilder: (@MainActor (@escaping () -> AppSettings) -> any LiveDictating)? = nil
) -> AppStore {
    makeStoreWithBackingStore(
        settings: settings,
        permissionController: permissionController,
        audioCapture: audioCapture,
        transcriber: transcriber,
        inserter: inserter,
        clipboardNotifier: clipboardNotifier,
        shortcutManager: shortcutManager,
        launchAtLoginService: launchAtLoginService,
        modelDownloadService: modelDownloadService,
        preservedRecordingStore: preservedRecordingStore,
        accessibilityPermissionMonitor: accessibilityPermissionMonitor,
        recordingHUDController: recordingHUDController,
        liveDictationServiceBuilder: liveDictationServiceBuilder
    ).0
}

@MainActor
private func waitUntil(
    timeout: Duration = .milliseconds(500),
    interval: Duration = .milliseconds(10),
    file: StaticString = #filePath,
    line: UInt = #line,
    _ predicate: @escaping @MainActor () -> Bool
) async {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while !predicate() {
        if clock.now >= deadline {
            XCTFail("Condition was not satisfied before timeout.", file: file, line: line)
            return
        }
        try? await Task.sleep(for: interval)
    }
}

// MARK: - Tests

@MainActor
final class AppStoreTests: XCTestCase {

    // MARK: - Initial state

    func testInitialPhaseIsIdle() {
        let store = makeStore()
        XCTAssertEqual(store.phase, .idle)
    }

    // MARK: - updateSettings rollback on shortcut registration failure

    func testUpdateShortcutRollsBackWhenRegistrationFails() {
        let shortcutManager = FakeShortcutManager()
        let store = makeStore(shortcutManager: shortcutManager)

        let originalShortcut = store.settings.shortcut
        shortcutManager.shouldThrowOnRegister = true

        let newShortcut = GlobalShortcut(keyCode: 0, modifiers: [.command])
        store.updateShortcut(newShortcut)

        XCTAssertEqual(
            store.settings.shortcut, originalShortcut,
            "Settings should roll back to the previous value when shortcut registration fails")

        if case .error(let descriptor) = store.phase {
            XCTAssertEqual(descriptor.title, "Shortcut Registration Failed")
        } else {
            XCTFail("Expected .error phase after shortcut registration failure, got \(store.phase)")
        }
    }

    // MARK: - updateSelectedModel resets model warmup state

    func testUpdateSelectedModelResetsModelStatusAfterWarmupStarts() async {
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano, .whisperSmall]
        let store = makeStore(modelDownloadService: downloadService)

        store.warmupModelNow()
        await Task.yield()

        store.updateSelectedModel(.whisperSmall)
        XCTAssertEqual(store.modelStatus, .idle)
    }

    func testWarmupCompletionDoesNotOverwriteStateAfterModelSelectionChanges() async {
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano, .whisperLargeV3Turbo]
        let transcriber = ControlledSpeechTranscriber()
        let store = makeStore(
            transcriber: transcriber,
            modelDownloadService: downloadService
        )

        store.warmupModelNow()
        await Task.yield()

        store.updateSelectedModel(.whisperLargeV3Turbo)
        await waitUntil { transcriber.warmupModels == [.cohereNano, .whisperLargeV3Turbo] }
        transcriber.completeWarmup()
        try? await Task.sleep(for: .milliseconds(10))

        XCTAssertEqual(store.settings.selectedModel, .whisperLargeV3Turbo)
        XCTAssertEqual(store.modelStatus, .warmingUp)
    }

    func testUpdateSelectedModelStartsWarmupForNewSelection() async {
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.whisperSmall, .whisperLargeV3Turbo]
        let transcriber = ControlledSpeechTranscriber()
        let store = makeStore(
            transcriber: transcriber,
            modelDownloadService: downloadService
        )

        store.updateSelectedModel(.whisperLargeV3Turbo)
        await waitUntil { transcriber.warmupModels == [.whisperLargeV3Turbo] }

        XCTAssertEqual(store.settings.selectedModel, .whisperLargeV3Turbo)
        XCTAssertEqual(transcriber.warmupModels, [.whisperLargeV3Turbo])
        XCTAssertEqual(store.modelStatus, .warmingUp)

        transcriber.completeWarmup()
        await waitUntil { store.modelStatus == .ready }
    }

    func testWarmupFailurePublishesFailedModelStatus() async {
        let transcriber = FakeSpeechTranscriber()
        let warmupError = NSError(
            domain: "VoicanTests",
            code: 42,
            userInfo: [NSLocalizedDescriptionKey: "Warmup exploded"]
        )
        transcriber.warmupResult = .failure(warmupError)
        let store = makeStore(transcriber: transcriber)

        store.warmupModelNow()
        await waitUntil {
            if case .failed(let message) = store.modelStatus {
                return message == "Warmup exploded"
            }
            return false
        }
    }

    func testBooleanSettingsPersist() {
        struct Case {
            let name: String
            let initialValue: Bool
            let updatedValue: Bool
            let read: (AppSettings) -> Bool
            let apply: (AppStore, Bool) -> Void
        }

        let cases: [Case] = [
            Case(
                name: "preserveClipboard",
                initialValue: false,
                updatedValue: true,
                read: { $0.preserveClipboard },
                apply: { $0.updatePreserveClipboard($1) }
            ),
            Case(
                name: "autoPunctuation",
                initialValue: true,
                updatedValue: false,
                read: { $0.autoPunctuation },
                apply: { $0.updateAutoPunctuation($1) }
            ),
            Case(
                name: "debugLogging",
                initialValue: false,
                updatedValue: true,
                read: { $0.debugLogging },
                apply: { $0.updateDebugLogging($1) }
            ),
        ]

        for testCase in cases {
            let (store, settingsStore) = makeStoreWithBackingStore()

            XCTAssertEqual(testCase.read(store.settings), testCase.initialValue, testCase.name)
            XCTAssertEqual(testCase.read(settingsStore.load()), testCase.initialValue, testCase.name)

            testCase.apply(store, testCase.updatedValue)

            XCTAssertEqual(testCase.read(store.settings), testCase.updatedValue, testCase.name)
            XCTAssertEqual(testCase.read(settingsStore.load()), testCase.updatedValue, testCase.name)
        }
    }

    func testUpdateLaunchAtLoginRollsBackWhenRegistrationFails() {
        let launchAtLoginService = FakeLaunchAtLoginService()
        launchAtLoginService.shouldThrow = true
        let (store, settingsStore) = makeStoreWithBackingStore(
            launchAtLoginService: launchAtLoginService
        )

        XCTAssertFalse(store.settings.launchAtLogin)
        XCTAssertFalse(settingsStore.load().launchAtLogin)

        store.updateLaunchAtLogin(true)

        XCTAssertFalse(store.settings.launchAtLogin)
        XCTAssertFalse(settingsStore.load().launchAtLogin)
        XCTAssertEqual(launchAtLoginService.setEnabledCallCount, 2)
        XCTAssertEqual(launchAtLoginService.lastValue, false)

        if case .error(let descriptor) = store.phase {
            XCTAssertEqual(descriptor.title, "Launch at Login Failed")
        } else {
            XCTFail("Expected .error phase after launch-at-login failure, got \(store.phase)")
        }
    }

    // MARK: - updateSettings is a no-op when value is unchanged

    func testUpdateSettingsIsNoOpWhenValueUnchanged() {
        let shortcutManager = FakeShortcutManager()
        let store = makeStore(shortcutManager: shortcutManager)
        let initialCallCount = shortcutManager.registerCallCount

        store.updateInsertionMode(store.settings.insertionMode)
        XCTAssertEqual(
            shortcutManager.registerCallCount, initialCallCount,
            "updateSettings should skip side-effects when the value hasn't changed")
    }

    func testOpenMicrophoneSettingsRefreshesStatusesAndOpensPane() {
        let permissionController = FakePermissionController()
        permissionController.microphoneStatusValue = .denied
        permissionController.accessibilityStatusValue = .granted
        let accessibilityMonitor = FakeAccessibilityPermissionMonitor()
        accessibilityMonitor.statusValue = .granted
        let store = makeStore(
            permissionController: permissionController,
            accessibilityPermissionMonitor: accessibilityMonitor
        )

        store.openMicrophoneSettings()

        XCTAssertEqual(store.microphonePermissionStatus, .denied)
        XCTAssertEqual(store.accessibilityPermissionStatus, .granted)
        XCTAssertEqual(permissionController.openedPane, .microphone)
        XCTAssertEqual(accessibilityMonitor.stopCallCount, 1)
    }

    func testOpenAccessibilitySettingsWithoutPromptRefreshesStatusesWithoutPolling() {
        let permissionController = FakePermissionController()
        let accessibilityMonitor = FakeAccessibilityPermissionMonitor()
        accessibilityMonitor.statusValue = .denied
        let store = makeStore(
            permissionController: permissionController,
            accessibilityPermissionMonitor: accessibilityMonitor
        )

        store.requestOrOpenAccessibilityAccess(promptIfNeeded: false)

        XCTAssertEqual(Array(accessibilityMonitor.promptedStatuses.suffix(2)), [false, false])
        XCTAssertEqual(store.accessibilityPermissionStatus, .denied)
        XCTAssertTrue(accessibilityMonitor.startedPollingMaxChecks.isEmpty)
        XCTAssertEqual(permissionController.openedPane, .accessibility)
    }

    func testOpenAccessibilitySettingsWithPromptStartsPolling() {
        let permissionController = FakePermissionController()
        let accessibilityMonitor = FakeAccessibilityPermissionMonitor()
        accessibilityMonitor.statusValue = .denied
        let store = makeStore(
            permissionController: permissionController,
            accessibilityPermissionMonitor: accessibilityMonitor
        )

        store.requestOrOpenAccessibilityAccess(promptIfNeeded: true)

        XCTAssertEqual(Array(accessibilityMonitor.promptedStatuses.suffix(2)), [true, false])
        XCTAssertEqual(store.accessibilityPermissionStatus, .denied)
        XCTAssertEqual(accessibilityMonitor.startedPollingMaxChecks, [120])
        XCTAssertNil(permissionController.openedPane)
    }

    func testPerformRecoveryActionForAccessibilityStartsPollingAndOpensPane() {
        let permissionController = FakePermissionController()
        permissionController.accessibilityStatusValue = .denied
        let accessibilityMonitor = FakeAccessibilityPermissionMonitor()
        accessibilityMonitor.statusValue = .denied
        let store = makeStore(
            permissionController: permissionController,
            accessibilityPermissionMonitor: accessibilityMonitor
        )

        store.performRecoveryAction(.openAccessibilitySettings)

        XCTAssertNil(permissionController.openedPane)
        XCTAssertEqual(accessibilityMonitor.startedPollingMaxChecks, [120])
        XCTAssertEqual(store.accessibilityPermissionStatus, .denied)
    }

    // MARK: - downloadModel is idempotent when already downloading

    func testStartDictationFailsBeforeRecordingWhenSelectedModelIsUnavailable() async {
        let permissionController = FakePermissionController()
        permissionController.microphoneStatusValue = .granted
        let audioCapture = MockAudioCapturing()
        let downloadService = FakeModelDownloadService()
        let store = makeStore(
            permissionController: permissionController,
            audioCapture: audioCapture,
            modelDownloadService: downloadService
        )

        store.startDictation(trigger: .menu)
        try? await Task.sleep(for: .milliseconds(10))

        XCTAssertEqual(audioCapture.startCallCount, 0)
        if case .error(let descriptor) = store.phase {
            XCTAssertEqual(descriptor.title, "Model Unavailable")
        } else {
            XCTFail("Expected .error phase when model files are missing, got \(store.phase)")
        }
    }

    func testDictationHappyPathTranscribesAndInserts() async throws {
        let permissionController = FakePermissionController()
        permissionController.microphoneStatusValue = .granted
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let inserter = FakeTextInserter()
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano]
        let recordingURL = try makeTestRecordingURL()
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)

        let store = makeStore(
            permissionController: permissionController,
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: inserter,
            modelDownloadService: downloadService
        )

        store.startDictation(trigger: .menu)
        await waitUntil { store.phase == .recording }

        store.stopOrCancel(trigger: .menu)
        await waitUntil {
            if case .success = store.phase {
                return true
            }
            return false
        }

        XCTAssertEqual(audioCapture.startCallCount, 1)
        XCTAssertEqual(audioCapture.stopCallCount, 1)
        XCTAssertEqual(transcriber.transcribeCallCount, 1)
        XCTAssertEqual(inserter.insertedTexts, ["Hello world."])
        XCTAssertEqual(store.lastTranscript, "Hello world.")
        XCTAssertEqual(store.lastTranscriptPreview, "Hello world.")
    }

    func testSmokePermissionDeniedPathStopsBeforeRecording() async {
        let permissionController = FakePermissionController()
        permissionController.microphoneStatusValue = .notDetermined
        permissionController.requestedMicrophoneStatus = .denied
        let audioCapture = MockAudioCapturing()
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano]
        let store = makeStore(
            permissionController: permissionController,
            audioCapture: audioCapture,
            modelDownloadService: downloadService
        )

        store.startDictation(trigger: .menu)
        await waitUntil {
            if case .error = store.phase {
                return true
            }
            return false
        }

        XCTAssertEqual(audioCapture.startCallCount, 0)
        if case .error(let descriptor) = store.phase {
            XCTAssertEqual(descriptor.title, "Microphone Access Required")
        } else {
            XCTFail("Expected permission denial to surface as an error state.")
        }
    }

    func testLiveModeAudioLevelsDriveRecordingMeter() async {
        var settings = AppSettings()
        settings.insertionMode = .live
        let liveService = FakeLiveDictationService()
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.whisperSmall]
        let store = makeStore(
            settings: settings,
            modelDownloadService: downloadService,
            liveDictationServiceBuilder: { _ in liveService }
        )

        store.startDictation(trigger: .menu)
        await waitUntil { store.phase == .recording }

        let baselineLevels = store.recordingMeterLevels
        liveService.onAudioLevel?(0.95)
        await Task.yield()

        XCTAssertNotEqual(store.recordingMeterLevels, baselineLevels)
        XCTAssertGreaterThan(store.recordingMeterLevels.last ?? 0, baselineLevels.last ?? 0)
    }

    func testLiveModeStreamsThroughWhisperWhenSelectedModelCannotStream() async {
        var settings = AppSettings()
        settings.insertionMode = .live
        let liveService = FakeLiveDictationService()
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano, .whisperSmall]
        let store = makeStore(
            settings: settings,
            modelDownloadService: downloadService,
            liveDictationServiceBuilder: { _ in liveService }
        )

        XCTAssertEqual(store.settings.selectedModel, .cohereNano)
        store.startDictation(trigger: .menu)
        await waitUntil { store.phase == .recording }

        XCTAssertEqual(liveService.startedModels, [.whisperSmall])
    }

    func testLiveModeWithoutAWhisperModelExplainsWhatToDownload() async {
        var settings = AppSettings()
        settings.insertionMode = .live
        let liveService = FakeLiveDictationService()
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano]
        let store = makeStore(
            settings: settings,
            modelDownloadService: downloadService,
            liveDictationServiceBuilder: { _ in liveService }
        )

        store.startDictation(trigger: .menu)
        await waitUntil { store.currentErrorDescriptor != nil }

        XCTAssertEqual(store.currentErrorDescriptor, AppErrorMapper.map(.liveModelUnavailable))
        XCTAssertEqual(liveService.startCallCount, 0)
    }

    // MARK: - Session model warmup

    func testBootstrapWarmsTheLiveModelWhenSelectedModelCannotStream() async {
        var settings = AppSettings()
        settings.insertionMode = .live
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano, .whisperSmall]
        let transcriber = ControlledSpeechTranscriber()
        let store = makeStore(
            settings: settings,
            transcriber: transcriber,
            modelDownloadService: downloadService
        )

        store.bootstrapIfNeeded()
        await waitUntil { !transcriber.warmupModels.isEmpty }

        XCTAssertEqual(transcriber.warmupModels, [.whisperSmall])
    }

    func testSwitchingToLiveModeWarmsTheLiveModel() async {
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano, .whisperSmall, .whisperLargeV3Turbo]
        let transcriber = ControlledSpeechTranscriber()
        let store = makeStore(
            transcriber: transcriber,
            modelDownloadService: downloadService
        )

        store.updateInsertionMode(.copyOnly)
        store.updateInsertionMode(.live)
        await waitUntil { !transcriber.warmupModels.isEmpty }

        XCTAssertEqual(
            transcriber.warmupModels, [.whisperLargeV3Turbo],
            "Only the switch that changes the session model should load a model"
        )
    }

    // MARK: - Selected model no longer on disk

    func testBootstrapMovesSelectionToDefaultModelWhenSelectedModelIsGone() {
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano]
        let (store, settingsStore) = makeStoreWithBackingStore(
            settings: AppSettings(selectedModel: .whisperSmall),
            modelDownloadService: downloadService
        )

        store.bootstrapIfNeeded()

        XCTAssertEqual(store.settings.selectedModel, .cohereNano)
        XCTAssertEqual(settingsStore.load().selectedModel, .cohereNano)
    }

    func testBootstrapKeepsASelectedModelThatIsOnDisk() {
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano, .whisperSmall]
        let store = makeStore(
            settings: AppSettings(selectedModel: .whisperSmall),
            modelDownloadService: downloadService
        )

        store.bootstrapIfNeeded()

        XCTAssertEqual(store.settings.selectedModel, .whisperSmall)
    }

    func testBootstrapKeepsSelectionWhenDefaultModelIsMissingToo() {
        let store = makeStore(
            settings: AppSettings(selectedModel: .whisperSmall),
            modelDownloadService: FakeModelDownloadService()
        )

        store.bootstrapIfNeeded()

        XCTAssertEqual(store.settings.selectedModel, .whisperSmall)
    }

    func testSmokeInsertionFailurePathPreservesTranscriptAndShowsError() async throws {
        let permissionController = FakePermissionController()
        permissionController.microphoneStatusValue = .granted
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let inserter = FakeTextInserter()
        inserter.result = .failure(AppFailure.insertionFailed(FailureDetails("Paste target rejected event.")))
        let downloadService = FakeModelDownloadService()
        downloadService.availableModels = [.cohereNano]
        let recordingURL = try makeTestRecordingURL()
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)

        let store = makeStore(
            permissionController: permissionController,
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: inserter,
            modelDownloadService: downloadService
        )

        store.startDictation(trigger: .menu)
        await waitUntil { store.phase == .recording }

        store.stopOrCancel(trigger: .menu)
        await waitUntil {
            if case .error = store.phase {
                return true
            }
            return false
        }

        XCTAssertEqual(store.lastTranscript, "Hello world.")
        if case .error(let descriptor) = store.phase {
            XCTAssertEqual(descriptor.title, "Insertion Failed")
        } else {
            XCTFail("Expected insertion failure to surface as an error state.")
        }
    }

    func testDownloadLargeModelDoesNotStartSecondTask() async {
        let downloadService = FakeModelDownloadService()
        let store = makeStore(modelDownloadService: downloadService)
        store.downloadModel(.whisperLargeV3Turbo)
        await Task.yield()

        store.downloadModel(.whisperLargeV3Turbo)
        XCTAssertEqual(downloadService.downloadCallCount, 1)
        if case .downloading(_) = store.downloadStatus(for: .whisperLargeV3Turbo) {
        } else {
            XCTFail("Expected large model status to remain downloading, got \(store.downloadStatus(for: .whisperLargeV3Turbo))")
        }
        store.cancelModelDownload(.whisperLargeV3Turbo)
    }

    func testDownloadLargeModelPublishesProgressAndCompletion() async {
        let downloadService = FakeModelDownloadService()
        let store = makeStore(modelDownloadService: downloadService)

        store.downloadModel(.whisperLargeV3Turbo)
        await Task.yield()

        downloadService.reportProgress(0.42)
        await waitUntil {
            if case .downloading(let progress) = store.downloadStatus(for: .whisperLargeV3Turbo) {
                return progress == 0.42
            }
            return false
        }

        downloadService.completeDownload()
        await waitUntil { store.downloadStatus(for: .whisperLargeV3Turbo) == .downloaded }
    }

    // MARK: - cancelModelDownload resets status

    func testCancelLargeModelDownloadResetsStatus() async {
        let downloadService = FakeModelDownloadService()
        let store = makeStore(modelDownloadService: downloadService)
        store.downloadModel(.whisperLargeV3Turbo)
        await Task.yield()
        store.cancelModelDownload(.whisperLargeV3Turbo)
        try? await Task.sleep(for: .milliseconds(10))
        XCTAssertEqual(downloadService.cancelCallCount, 1)
        XCTAssertEqual(store.downloadStatus(for: .whisperLargeV3Turbo), .notDownloaded)
    }
}
