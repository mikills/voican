import XCTest

@testable import Voican

@MainActor
final class DictationFlowCoordinatorTests: XCTestCase {
    func testStartDictationTransitionsToRecordingWhenDependenciesAreReady() async {
        let audioCapture = MockAudioCapturing()
        let coordinator = makeCoordinator(audioCapture: audioCapture)
        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()

        XCTAssertEqual(phases.last, .recording)
        XCTAssertEqual(audioCapture.startCallCount, 1)
    }

    func testStartDictationPresentsMicrophoneDeniedWhenAccessNotGranted() async {
        let coordinator = makeCoordinator(requestMicrophoneAccess: { _ in .denied })
        var failures: [AppFailure] = []
        coordinator.onFailure = { failures.append($0) }
        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()

        XCTAssertEqual(failures, [.microphoneDenied])
        XCTAssertEqual(phases.last, .error(AppErrorMapper.map(.microphoneDenied)))
    }

    func testCancellingDuringPendingStartPreventsRecordingFromBeginning() async {
        let audioCapture = MockAudioCapturing()
        let permissionRequester = ControlledPermissionRequester()
        let coordinator = makeCoordinator(
            audioCapture: audioCapture,
            requestMicrophoneAccess: permissionRequester.request(trigger:)
        )

        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await permissionRequester.waitForRequest()

        coordinator.stopOrCancel(trigger: .menu)
        permissionRequester.resume(with: .granted)
        await Task.yield()

        XCTAssertTrue(phases.isEmpty)
        XCTAssertEqual(audioCapture.startCallCount, 0)
    }

    func testCopyOnlyFlowPublishesTranscriptAndNotifiesClipboard() async throws {
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let inserter = FakeTextInserter()
        let notifier = FakeClipboardNotifier()
        let recordingURL = try makeTestRecordingURL()
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)

        let coordinator = makeCoordinator(
            settings: {
                var settings = AppSettings()
                settings.insertionMode = .copyOnly
                return settings
            }(),
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: inserter,
            clipboardNotifier: notifier
        )

        var transcripts: [(String, String)] = []
        coordinator.onTranscriptProduced = { transcripts.append(($0, $1)) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()
        coordinator.stopOrCancel(trigger: .menu)
        try? await Task.sleep(for: .milliseconds(40))

        XCTAssertEqual(transcriber.transcribeCallCount, 1)
        XCTAssertEqual(inserter.insertedTexts, ["Hello world."])
        XCTAssertEqual(transcripts.map(\.0), ["Hello world."])
        XCTAssertEqual(notifier.notifyCallCount, 1)
    }

    func testCancelDuringProcessingTransitionsBackToIdleAndIgnoresStaleCompletion() async throws {
        let audioCapture = MockAudioCapturing()
        let transcriber = BlockingSpeechTranscriber()
        let inserter = FakeTextInserter()
        let recordingURL = try makeTestRecordingURL()
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)

        let coordinator = makeCoordinator(
            settings: {
                var settings = AppSettings()
                settings.insertionMode = .copyOnly
                return settings
            }(),
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: inserter
        )

        var phases: [DictationPhase] = []
        var transcripts: [(String, String)] = []
        coordinator.onPhaseChange = { phases.append($0) }
        coordinator.onTranscriptProduced = { transcripts.append(($0, $1)) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()
        coordinator.stopOrCancel(trigger: .menu)
        await transcriber.waitForTranscribeStart()

        await waitUntil { phases.last == .processing }

        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil { phases.last == .idle }
        XCTAssertEqual(transcriber.cancelCallCount, 1)

        transcriber.completeTranscription()
        await Task.yield()

        XCTAssertTrue(transcripts.isEmpty)
        XCTAssertTrue(inserter.insertedTexts.isEmpty)
        XCTAssertEqual(phases.last, .idle)
    }

    func testEndToEndFlowPublishesExpectedPhaseSequence() async throws {
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let inserter = FakeTextInserter()
        let recordingURL = try makeTestRecordingURL()
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)

        let coordinator = makeCoordinator(
            settings: {
                var settings = AppSettings()
                settings.insertionMode = .pasteIntoActiveApp
                return settings
            }(),
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: inserter
        )

        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await waitUntil { phases.contains(.recording) }

        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil { phases.last == .success }

        XCTAssertEqual(phases, [.recording, .processing, .inserting, .success])
        XCTAssertEqual(audioCapture.startCallCount, 1)
        XCTAssertEqual(audioCapture.stopCallCount, 1)
        XCTAssertEqual(transcriber.transcribeCallCount, 1)
        XCTAssertEqual(inserter.insertedTexts, ["Hello world."])
    }

    func testCancelDuringInsertionTransitionsBackToIdleAndPreventsSuccess() async throws {
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let inserter = BlockingTextInserter()
        let recordingURL = try makeTestRecordingURL()
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)

        let coordinator = makeCoordinator(
            settings: {
                var settings = AppSettings()
                settings.insertionMode = .pasteIntoActiveApp
                return settings
            }(),
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: inserter
        )

        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()
        coordinator.stopOrCancel(trigger: .menu)
        await inserter.waitForInsertStart()

        await waitUntil { phases.last == .inserting }

        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil { phases.last == .idle }

        inserter.finishInsertion()
        await Task.yield()

        XCTAssertEqual(transcriber.cancelCallCount, 1)
        XCTAssertEqual(inserter.cancelCallCount, 1)
        XCTAssertEqual(phases.last, .idle)
        XCTAssertFalse(phases.contains(.success))
    }

    func testStartingNewDictationCancelsPendingResetAndDoesNotRevertToIdle() async throws {
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let inserter = FakeTextInserter()
        let sleepController = ControlledSleepController()
        let firstRecordingURL = try makeTestRecordingURL()
        let secondRecordingURL = try makeTestRecordingURL()
        audioCapture.startRecordingResult = .success(firstRecordingURL)
        audioCapture.stopRecordingResult = .success(firstRecordingURL)

        let coordinator = makeCoordinator(
            settings: {
                var settings = AppSettings()
                settings.insertionMode = .copyOnly
                return settings
            }(),
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: inserter,
            sleep: sleepController.sleep(for:)
        )

        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()
        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil { phases.last == .success }
        await sleepController.waitForSleepToBeScheduled()

        audioCapture.startRecordingResult = .success(secondRecordingURL)
        audioCapture.stopRecordingResult = .success(secondRecordingURL)
        coordinator.startDictation(trigger: .menu)

        await waitUntil { audioCapture.startCallCount == 2 && phases.last == .recording }
        await Task.yield()

        XCTAssertEqual(phases.last, .recording)
    }

    func testModelUnavailableDuringTranscriptionPreservesRecordingAndEnrichesFailure() async throws {
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let preservedRecordingStore = FakePreservedRecordingStore()
        let recordingURL = try makeTestRecordingURL()
        let preservedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("wav")
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)
        transcriber.transcribeResult = .failure(AppFailure.modelUnavailable(FailureDetails("Model files missing.")))
        preservedRecordingStore.preservedURL = preservedURL

        let coordinator = makeCoordinator(
            audioCapture: audioCapture,
            transcriber: transcriber,
            preservedRecordingStore: preservedRecordingStore
        )

        var failures: [AppFailure] = []
        var phases: [DictationPhase] = []
        coordinator.onFailure = { failures.append($0) }
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()
        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil {
            if case .error = phases.last {
                return true
            }
            return false
        }

        XCTAssertEqual(preservedRecordingStore.preservedRequests.count, 1)
        XCTAssertEqual(preservedRecordingStore.preservedRequests.first?.0, recordingURL)
        XCTAssertEqual(preservedRecordingStore.preservedRequests.first?.1, "model-unavailable")
        XCTAssertEqual(
            failures,
            [.modelUnavailable(FailureDetails("Model files missing. Preserved at \(preservedURL.path)."))]
        )
    }

    func testLiveModeDispatchesToLiveDictationServiceAndSkipsAudioCapture() async throws {
        let audioCapture = MockAudioCapturing()
        let liveService = FakeLiveDictationService()
        var settings = AppSettings()
        settings.insertionMode = .live
        let coordinator = makeCoordinator(
            settings: settings,
            audioCapture: audioCapture,
            liveDictationService: liveService
        )

        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()
        await waitUntil { phases.last == .recording }

        XCTAssertEqual(liveService.startCallCount, 1)
        XCTAssertEqual(audioCapture.startCallCount, 0)

        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil { phases.last == .success }

        XCTAssertEqual(liveService.stopCallCount, 1)
        XCTAssertEqual(audioCapture.stopCallCount, 0)
    }

    func testLiveModeStartsOnASelectedWhisperModel() async {
        let liveService = FakeLiveDictationService()
        var settings = AppSettings(selectedModel: .whisperSmall)
        settings.insertionMode = .live
        let coordinator = makeCoordinator(settings: settings, liveDictationService: liveService)

        coordinator.startDictation(trigger: .menu)
        await waitUntil { liveService.startCallCount == 1 }

        XCTAssertEqual(liveService.startedModels, [.whisperSmall])
    }

    func testLiveModeSkipsWhisperModelsThatAreNotOnDisk() async {
        let liveService = FakeLiveDictationService()
        var settings = AppSettings(selectedModel: .cohereNano)
        settings.insertionMode = .live
        let coordinator = makeCoordinator(
            settings: settings,
            modelAvailabilityFailure: { model in
                model == .whisperLargeV3Turbo ? .modelUnavailable(FailureDetails("Not downloaded.")) : nil
            },
            liveDictationService: liveService
        )

        coordinator.startDictation(trigger: .menu)
        await waitUntil { liveService.startCallCount == 1 }

        XCTAssertEqual(liveService.startedModels, [.whisperSmall])
    }

    func testLiveModeFailsBeforeRecordingWhenNoWhisperModelIsOnDisk() async {
        let liveService = FakeLiveDictationService()
        var settings = AppSettings(selectedModel: .cohereNano)
        settings.insertionMode = .live
        let coordinator = makeCoordinator(
            settings: settings,
            modelAvailabilityFailure: { model in
                model.supportsLiveDictation ? .modelUnavailable(FailureDetails("Not downloaded.")) : nil
            },
            liveDictationService: liveService
        )
        var phases: [DictationPhase] = []
        var failures: [AppFailure] = []
        coordinator.onPhaseChange = { phases.append($0) }
        coordinator.onFailure = { failures.append($0) }

        coordinator.startDictation(trigger: .menu)
        await waitUntil { !failures.isEmpty }

        XCTAssertEqual(failures, [.liveModelUnavailable])
        XCTAssertEqual(liveService.startCallCount, 0)
        XCTAssertFalse(phases.contains(.recording))
    }

    func testLiveSessionStopsLiveServiceEvenIfInsertionModeChangesMidSession() async throws {
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let liveService = FakeLiveDictationService()
        var settings = AppSettings()
        settings.insertionMode = .live
        let logger = AppLogger()
        let modelLifecycleCoordinator = ModelLifecycleCoordinator(
            transcriber: transcriber,
            logger: logger,
            downloadService: FakeModelDownloadService()
        )
        let coordinator = DictationFlowCoordinator(
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: FakeTextInserter(),
            clipboardNotifier: FakeClipboardNotifier(),
            logger: logger,
            modelLifecycleCoordinator: modelLifecycleCoordinator,
            preservedRecordingStore: FakePreservedRecordingStore(),
            liveDictationService: liveService,
            settingsProvider: { settings },
            requestMicrophoneAccess: { _ in .granted },
            modelAvailabilityFailure: { _ in nil },
            modelUnavailableDetailsProvider: { details, _ in details }
        )

        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await waitUntil { phases.last == .recording }

        settings.insertionMode = .copyOnly
        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil { phases.last == .success }

        XCTAssertEqual(liveService.stopCallCount, 1)
        XCTAssertEqual(audioCapture.stopCallCount, 0)
    }

    func testBatchModeDoesNotInvokeLiveDictationService() async throws {
        let audioCapture = MockAudioCapturing()
        let liveService = FakeLiveDictationService()
        let recordingURL = try makeTestRecordingURL()
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)

        var settings = AppSettings()
        settings.insertionMode = .copyOnly
        let coordinator = makeCoordinator(
            settings: settings,
            audioCapture: audioCapture,
            liveDictationService: liveService
        )

        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await waitUntil { phases.contains(.recording) }
        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil { phases.last == .success }

        XCTAssertEqual(liveService.startCallCount, 0)
        XCTAssertEqual(liveService.stopCallCount, 0)
        XCTAssertEqual(audioCapture.startCallCount, 1)
        XCTAssertEqual(audioCapture.stopCallCount, 1)
    }

    func testCancellingDuringLiveWarmupPreventsSessionFromStarting() async throws {
        let liveService = FakeLiveDictationService()
        let warmupController = ControlledWarmupTranscriber()
        var settings = AppSettings()
        settings.insertionMode = .live
        let logger = AppLogger()
        let modelLifecycleCoordinator = ModelLifecycleCoordinator(
            transcriber: warmupController,
            logger: logger,
            downloadService: FakeModelDownloadService()
        )

        let coordinator = DictationFlowCoordinator(
            audioCapture: MockAudioCapturing(),
            transcriber: warmupController,
            inserter: FakeTextInserter(),
            clipboardNotifier: FakeClipboardNotifier(),
            logger: logger,
            modelLifecycleCoordinator: modelLifecycleCoordinator,
            preservedRecordingStore: FakePreservedRecordingStore(),
            liveDictationService: liveService,
            settingsProvider: { settings },
            requestMicrophoneAccess: { _ in .granted },
            modelAvailabilityFailure: { _ in nil },
            modelUnavailableDetailsProvider: { details, _ in details }
        )

        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        // Trigger warmup so awaitWarmupIfNeeded() will block on the continuation.
        modelLifecycleCoordinator.warmup(model: settings.selectedModel)
        await warmupController.waitForWarmupStart()

        // Start dictation — transitions to .recording, then hangs at awaitWarmupIfNeeded.
        coordinator.startDictation(trigger: .menu)
        await waitUntil { phases.last == .recording }

        // User hits stop while warmup is still pending.
        coordinator.stopOrCancel(trigger: .menu)

        // Resume warmup so startLiveSessionFlow can reach the cancellation check.
        warmupController.completeWarmup()
        await Task.yield()
        await Task.yield()

        XCTAssertEqual(liveService.startCallCount, 0)
    }

    func testRecordingTooShortPresentsFailureAndResetsToIdle() async throws {
        let audioCapture = MockAudioCapturing()
        let transcriber = FakeSpeechTranscriber()
        let sleepController = ControlledSleepController()
        let recordingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("wav")
        try Data(count: 512).write(to: recordingURL)
        audioCapture.startRecordingResult = .success(recordingURL)
        audioCapture.stopRecordingResult = .success(recordingURL)

        let coordinator = makeCoordinator(
            audioCapture: audioCapture,
            transcriber: transcriber,
            sleep: sleepController.sleep(for:)
        )

        var failures: [AppFailure] = []
        var phases: [DictationPhase] = []
        coordinator.onFailure = { failures.append($0) }
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.startDictation(trigger: .menu)
        await Task.yield()
        coordinator.stopOrCancel(trigger: .menu)
        await waitUntil {
            if case .error = phases.last {
                return true
            }
            return false
        }
        await sleepController.waitForSleepToBeScheduled()

        XCTAssertEqual(failures, [.recordingTooShort])
        XCTAssertEqual(transcriber.transcribeCallCount, 0)

        sleepController.resumeSleep()
        await waitUntil { phases.last == .idle }
    }
}

@MainActor
private func makeCoordinator(
    settings: AppSettings = AppSettings(),
    audioCapture: MockAudioCapturing = MockAudioCapturing(),
    transcriber: any SpeechTranscriber = FakeSpeechTranscriber(),
    inserter: any TextInserting = FakeTextInserter(),
    clipboardNotifier: FakeClipboardNotifier = FakeClipboardNotifier(),
    requestMicrophoneAccess: @escaping (TriggerSource) async -> PermissionStatus = { _ in .granted },
    modelAvailabilityFailure: @escaping (ModelChoice) -> AppFailure? = { _ in nil },
    preservedRecordingStore: FakePreservedRecordingStore = FakePreservedRecordingStore(),
    liveDictationService: (any LiveDictating)? = nil,
    sleep: @escaping @Sendable (Duration) async throws -> Void = { duration in
        try await Task.sleep(for: duration)
    }
) -> DictationFlowCoordinator {
    let logger = AppLogger()
    let modelLifecycleCoordinator = ModelLifecycleCoordinator(
        transcriber: transcriber,
        logger: logger,
        downloadService: FakeModelDownloadService()
    )

    return DictationFlowCoordinator(
        audioCapture: audioCapture,
        transcriber: transcriber,
        inserter: inserter,
        clipboardNotifier: clipboardNotifier,
        logger: logger,
        modelLifecycleCoordinator: modelLifecycleCoordinator,
        preservedRecordingStore: preservedRecordingStore,
        liveDictationService: liveDictationService,
        settingsProvider: { settings },
        requestMicrophoneAccess: requestMicrophoneAccess,
        modelAvailabilityFailure: modelAvailabilityFailure,
        modelUnavailableDetailsProvider: { details, preservedRecordingURL in
            guard let preservedRecordingURL else { return details }
            return FailureDetails("\(details.message) Preserved at \(preservedRecordingURL.path).")
        },
        sleep: sleep
    )
}

@MainActor
private func waitUntil(
    timeout: Duration = .seconds(1),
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
