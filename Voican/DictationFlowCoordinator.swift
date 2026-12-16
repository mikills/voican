import Foundation

@MainActor
final class DictationFlowCoordinator {
    var onPhaseChange: ((DictationPhase) -> Void)?
    var onFailure: ((AppFailure) -> Void)?
    var onTranscriptProduced: ((String, String) -> Void)?

    private let audioCapture: AudioCapturing
    private let transcriber: SpeechTranscriber
    private let inserter: any TextInserting
    private let clipboardNotifier: ClipboardNotificationDelivering
    private let logger: AppLogger
    private let modelLifecycleCoordinator: ModelLifecycleCoordinator
    private let preservedRecordingStore: any PreservedRecordingManaging
    private let liveDictationService: (any LiveDictating)?
    private let settingsProvider: () -> AppSettings
    private let requestMicrophoneAccess: (TriggerSource) async -> PermissionStatus
    private let modelAvailabilityFailure: (ModelChoice) -> AppFailure?
    private let modelUnavailableDetailsProvider: (FailureDetails, URL?) -> FailureDetails
    private let autoResetDelay: Duration
    private let sleep: @Sendable (Duration) async throws -> Void

    private var stateMachine = DictationStateMachine()
    private var autoResetTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?
    private var stopRecordingTask: Task<Void, Never>?
    private var processingTask: Task<Void, Never>?
    private var processingTaskToken: UUID?
    private var liveStopTask: Task<Void, Never>?
    private var liveTranscriptBuffer: String = ""
    private var activeSessionKind: ActiveSessionKind?

    private enum ActiveSessionKind {
        case batch
        case live
    }

    init(
        audioCapture: AudioCapturing,
        transcriber: SpeechTranscriber,
        inserter: any TextInserting,
        clipboardNotifier: ClipboardNotificationDelivering,
        logger: AppLogger,
        modelLifecycleCoordinator: ModelLifecycleCoordinator,
        preservedRecordingStore: any PreservedRecordingManaging,
        liveDictationService: (any LiveDictating)? = nil,
        settingsProvider: @escaping () -> AppSettings,
        requestMicrophoneAccess: @escaping (TriggerSource) async -> PermissionStatus,
        modelAvailabilityFailure: @escaping (ModelChoice) -> AppFailure?,
        modelUnavailableDetailsProvider: @escaping (FailureDetails, URL?) -> FailureDetails,
        autoResetDelay: Duration = .seconds(1.6),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { duration in
            try await Task.sleep(for: duration)
        }
    ) {
        self.audioCapture = audioCapture
        self.transcriber = transcriber
        self.inserter = inserter
        self.clipboardNotifier = clipboardNotifier
        self.logger = logger
        self.modelLifecycleCoordinator = modelLifecycleCoordinator
        self.preservedRecordingStore = preservedRecordingStore
        self.liveDictationService = liveDictationService
        self.settingsProvider = settingsProvider
        self.requestMicrophoneAccess = requestMicrophoneAccess
        self.modelAvailabilityFailure = modelAvailabilityFailure
        self.modelUnavailableDetailsProvider = modelUnavailableDetailsProvider
        self.autoResetDelay = autoResetDelay
        self.sleep = sleep

        liveDictationService?.onTranscriptAppended = { [weak self] delta in
            self?.handleLiveTranscriptAppended(delta)
        }
        liveDictationService?.onMidSessionFailure = { [weak self] failure in
            self?.handleLiveMidSessionFailure(failure)
        }
    }

    func startDictation(trigger: TriggerSource) {
        guard startTask == nil, stopRecordingTask == nil, processingTask == nil else {
            return
        }

        startTask = Task { [weak self] in
            guard let self else { return }
            defer { self.startTask = nil }
            await self.startDictationFlow(trigger: trigger)
        }
    }

    func stopOrCancel(trigger: TriggerSource) {
        // Cancel any in-flight start before allowing a stop/cancel path to proceed.
        if let startTask {
            startTask.cancel()
            self.startTask = nil
            return
        }

        switch stateMachine.phase {
        case .recording:
            if activeSessionKind == .live {
                guard liveStopTask == nil else { return }
                liveStopTask = Task { [weak self] in
                    guard let self else { return }
                    defer { self.liveStopTask = nil }
                    await self.stopLiveSessionFlow(trigger: trigger)
                }
                return
            }

            guard stopRecordingTask == nil else { return }
            stopRecordingTask = Task { [weak self] in
                guard let self else { return }
                defer { self.stopRecordingTask = nil }
                await self.stopRecordingFlow(trigger: trigger)
            }
        case .processing, .inserting:
            Task { [weak self] in
                await self?.cancelProcessingFlow(trigger: trigger)
            }
        case .idle, .success, .error:
            break
        }
    }

    func toggleDictation(trigger: TriggerSource) {
        switch stateMachine.phase {
        case .idle, .success, .error:
            startDictation(trigger: trigger)
        case .recording, .processing, .inserting:
            stopOrCancel(trigger: trigger)
        }
    }

    private func startDictationFlow(trigger: TriggerSource) async {
        guard stateMachine.phase.canStartDictation else { return }
        autoResetTask?.cancel()
        autoResetTask = nil

        if case .success = stateMachine.phase {
            try? stateMachine.transition(.reset)
            publishPhase()
        }

        let microphoneStatus = await requestMicrophoneAccess(trigger)
        guard !Task.isCancelled else { return }
        guard microphoneStatus == .granted else {
            presentFailure(.microphoneDenied)
            return
        }

        let settings = settingsProvider()
        let modelAvailabilityFailure = self.modelAvailabilityFailure
        guard
            let sessionModel = settings.sessionModel(isAvailable: {
                modelAvailabilityFailure($0) == nil
            })
        else {
            presentFailure(.liveModelUnavailable)
            return
        }
        if let failure = modelAvailabilityFailure(sessionModel) {
            presentFailure(failure)
            return
        }

        if settings.insertionMode == .live {
            await startLiveSessionFlow(trigger: trigger, model: sessionModel)
            return
        }

        do {
            try stateMachine.transition(.startRecording)
            activeSessionKind = .batch
            publishPhase()
            _ = try audioCapture.startRecording()
            logger.event(.audio, "recording_start", metadata: ["trigger": trigger.rawValue])
        } catch let failure as AppFailure {
            activeSessionKind = nil
            presentFailure(failure)
        } catch {
            activeSessionKind = nil
            presentFailure(.audioCaptureFailed(.underlying(FailureDetails(error.localizedDescription))))
        }
    }

    private func startLiveSessionFlow(trigger: TriggerSource, model: ModelChoice) async {
        guard let liveDictationService else {
            presentFailure(.stateViolation(.invalidDictationTransition(
                phase: "\(stateMachine.phase)",
                event: "liveModeUnavailable"
            )))
            return
        }

        do {
            liveTranscriptBuffer = ""
            try stateMachine.transition(.startRecording)
            activeSessionKind = .live
            publishPhase()
            await modelLifecycleCoordinator.awaitWarmupIfNeeded()
            guard !Task.isCancelled else {
                try? stateMachine.transition(.cancel)
                activeSessionKind = nil
                publishPhase()
                return
            }
            try await liveDictationService.start(model: model)
            logger.event(
                .audio,
                "live_recording_start",
                metadata: ["trigger": trigger.rawValue, "model": model.rawValue]
            )
        } catch let failure as AppFailure {
            try? stateMachine.transition(.cancel)
            activeSessionKind = nil
            publishPhase()
            presentFailure(failure)
        } catch {
            try? stateMachine.transition(.cancel)
            activeSessionKind = nil
            publishPhase()
            presentFailure(.transcriptionFailed(FailureDetails(error.localizedDescription)))
        }
    }

    private func stopLiveSessionFlow(trigger: TriggerSource) async {
        guard let liveDictationService, stateMachine.phase == .recording else { return }

        await liveDictationService.stop()
        let finalTranscript = liveTranscriptBuffer
        liveTranscriptBuffer = ""
        activeSessionKind = nil

        try? stateMachine.transition(.finishLiveSession)
        publishPhase()
        logger.event(
            .audio,
            "live_recording_stop",
            metadata: ["trigger": trigger.rawValue]
        )

        if !finalTranscript.isEmpty {
            onTranscriptProduced?(finalTranscript, finalTranscript)
        }
        scheduleResetToIdle()
    }

    private func handleLiveTranscriptAppended(_ delta: String) {
        liveTranscriptBuffer += delta
    }

    private func handleLiveMidSessionFailure(_ failure: AppFailure) {
        liveTranscriptBuffer = ""
        activeSessionKind = nil
        if stateMachine.phase == .recording {
            try? stateMachine.transition(.cancel)
            publishPhase()
        }
        presentFailure(failure)
    }

    private func stopRecordingFlow(trigger: TriggerSource) async {
        guard stateMachine.phase == .recording else { return }

        do {
            let audioURL = try audioCapture.stopRecording()
            try stateMachine.transition(.stopRecording)
            activeSessionKind = nil
            publishPhase()
            logger.event(.audio, "recording_stop", metadata: ["trigger": trigger.rawValue])
            beginProcessing(audioURL: audioURL)
        } catch let failure as AppFailure {
            presentFailure(failure)
        } catch {
            presentFailure(.audioCaptureFailed(.underlying(FailureDetails(error.localizedDescription))))
        }
    }

    private func cancelProcessingFlow(trigger: TriggerSource) async {
        switch stateMachine.phase {
        case .processing, .inserting:
            break
        case .idle, .recording, .success, .error:
            return
        }

        processingTaskToken = nil
        processingTask?.cancel()
        processingTask = nil
        audioCapture.cancel()
        await transcriber.cancel()
        await inserter.cancel()
        try? stateMachine.transition(.cancel)
        activeSessionKind = nil
        publishPhase()
        logger.event(.app, "dictation_cancelled", metadata: ["trigger": trigger.rawValue])
    }

    private func beginProcessing(audioURL: URL) {
        guard processingTask == nil else { return }

        let processingToken = UUID()
        processingTaskToken = processingToken
        processingTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.processingTaskToken == processingToken {
                    self.processingTask = nil
                    self.processingTaskToken = nil
                }
            }
            await self.transcribeAndInsert(audioURL: audioURL, processingToken: processingToken)
        }
    }

    private func transcribeAndInsert(audioURL: URL, processingToken: UUID) async {
        var cleanupURL: URL? = audioURL
        defer {
            if let cleanupURL {
                try? FileManager.default.removeItem(at: cleanupURL)
            }
        }

        let minimumUsableSize: UInt64 = 1_024
        if let attrs = try? FileManager.default.attributesOfItem(atPath: audioURL.path),
            let fileSize = attrs[.size] as? UInt64,
            fileSize < minimumUsableSize
        {
            logger.event(
                .transcription, "empty_recording_skipped", metadata: ["bytes": "\(fileSize)"])
            presentFailure(.recordingTooShort)
            scheduleResetToIdle()
            return
        }

        await modelLifecycleCoordinator.awaitWarmupIfNeeded()
        guard isCurrentProcessingToken(processingToken) else { return }

        let settings = settingsProvider()

        do {
            logger.event(
                .transcription, "inference_start",
                metadata: ["model": settings.selectedModel.rawValue])
            let result = try await transcriber.transcribe(
                audioFileURL: audioURL,
                model: settings.selectedModel,
                autoPunctuation: settings.autoPunctuation
            )
            guard isCurrentProcessingToken(processingToken) else { return }
            modelLifecycleCoordinator.markReady()
            onTranscriptProduced?(result.text, result.preview)
            logger.event(
                .transcription,
                "inference_finish",
                metadata: ["characters": "\(result.text.count)"],
                transcript: result.text
            )

            switch settings.insertionMode {
            case .pasteIntoActiveApp, .live:
                // If the user flipped the mode to .live mid-batch, fall through to paste —
                // the batch result is already in hand and restarting live would drop it.
                try stateMachine.transition(.beginInsertion)
                publishPhase()
                logger.event(
                    .insertion, "insertion_start",
                    metadata: ["mode": settings.insertionMode.rawValue])
            case .copyOnly:
                logger.event(
                    .insertion, "clipboard_copy_start",
                    metadata: ["mode": settings.insertionMode.rawValue])
            }

            try await inserter.insert(text: result.text, settings: settings)
            logger.event(
                .insertion, "insertion_finish", metadata: ["mode": settings.insertionMode.rawValue])

            guard isCurrentProcessingToken(processingToken) else { return }
            try stateMachine.transition(.succeed)
            publishPhase()
            scheduleResetToIdle()

            if settings.insertionMode == .copyOnly {
                let clipboardNotifier = self.clipboardNotifier
                Task {
                    await clipboardNotifier.notifyTranscriptCopied()
                }
            }
        } catch let failure as AppFailure {
            guard isCurrentProcessingToken(processingToken) else { return }
            switch failure {
            case .modelUnavailable(let details):
                let preservedRecordingURL = preservedRecordingStore.preserveRecordingForRetry(
                    at: audioURL,
                    reason: "model-unavailable"
                )
                if preservedRecordingURL != nil {
                    cleanupURL = nil
                }
                let enrichedFailure = AppFailure.modelUnavailable(
                    modelUnavailableDetailsProvider(details, preservedRecordingURL)
                )
                modelLifecycleCoordinator.markFailed(AppErrorMapper.map(enrichedFailure).message)
                presentFailure(enrichedFailure)
            case .transcriptionFailed:
                modelLifecycleCoordinator.markFailed(AppErrorMapper.map(failure).message)
                presentFailure(failure)
            default:
                presentFailure(failure)
            }
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentProcessingToken(processingToken) else { return }
            modelLifecycleCoordinator.markFailed(error.localizedDescription)
            presentFailure(.transcriptionFailed(FailureDetails(error.localizedDescription)))
        }
    }

    private func publishPhase() {
        onPhaseChange?(stateMachine.phase)
    }

    private func presentFailure(_ failure: AppFailure) {
        let descriptor = AppErrorMapper.map(failure)
        do {
            try stateMachine.transition(.fail(failure))
            activeSessionKind = nil
            publishPhase()
        } catch {
            activeSessionKind = nil
            onPhaseChange?(.error(descriptor))
        }
        onFailure?(failure)
    }

    private func scheduleResetToIdle() {
        autoResetTask?.cancel()
        autoResetTask = Task { [weak self] in
            guard let self else { return }

            do {
                try await self.sleep(self.autoResetDelay)
            } catch is CancellationError {
                return
            } catch {
                return
            }

            guard !Task.isCancelled else { return }
            try? self.stateMachine.transition(.reset)
            self.activeSessionKind = nil
            self.publishPhase()
        }
    }

    private func isCurrentProcessingToken(_ processingToken: UUID) -> Bool {
        processingTaskToken == processingToken && !Task.isCancelled
    }
}
