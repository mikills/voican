import AppKit
import Foundation
import Observation

@Observable
@MainActor
final class AppStore {
    private(set) var phase: DictationPhase
    private(set) var settings: AppSettings
    private(set) var modelStatus: ModelStatus = .idle
    private(set) var lastTranscriptPreview: String?
    private(set) var lastTranscript: String?
    private(set) var recordingMeterLevels = Array(repeating: CGFloat(0.08), count: 24)
    private(set) var microphonePermissionStatus: PermissionStatus
    private(set) var accessibilityPermissionStatus: PermissionStatus
    private(set) var smallModelDownloadStatus: ModelDownloadStatus = .notDownloaded
    private(set) var largeModelDownloadStatus: ModelDownloadStatus = .notDownloaded

    private let logger: AppLogger
    private let bootstrapCoordinator: AppBootstrapCoordinator
    private let shellCoordinator: AppShellCoordinator
    private let settingsCoordinator: SettingsCoordinator
    private let modelLifecycleCoordinator: ModelLifecycleCoordinator
    private let permissionCoordinator: PermissionCoordinator
    private let preservedRecordingStore: any PreservedRecordingManaging
    private let currentSettingsSnapshot: CurrentSettingsSnapshot
    private let dictationFlowCoordinator: DictationFlowCoordinator
    private var audioFileImportCoordinator: AudioFileImportCoordinator?

    private static let meterBarCount = 24
    private static let emptyMeterLevels = Array(repeating: CGFloat(0.08), count: meterBarCount)
    private static let accessibilityPollLimit = 120

    init(
        initialSettings: AppSettings,
        settingsStore: AppSettingsStore,
        permissionController: any PermissionControlling,
        audioCapture: AudioCapturing,
        transcriber: SpeechTranscriber,
        inserter: any TextInserting,
        clipboardNotifier: ClipboardNotificationDelivering,
        shortcutManager: GlobalShortcutControlling,
        launchAtLoginService: LaunchAtLoginControlling,
        logger: AppLogger,
        modelDownloadService: (any ModelDownloadManaging)? = nil,
        preservedRecordingStore: (any PreservedRecordingManaging)? = nil,
        accessibilityPermissionMonitor: (any AccessibilityPermissionMonitoring)? = nil,
        recordingHUDController: (any RecordingHUDControlling)? = nil,
        liveDictationServiceBuilder: (@MainActor (@escaping () -> AppSettings) -> any LiveDictating)? = nil,
        audioFilePicker: (any AudioFileChoosing)? = nil
    ) {
        self.settings = initialSettings
        self.phase = .idle
        self.logger = logger
        self.currentSettingsSnapshot = CurrentSettingsSnapshot(initialSettings)
        let resolvedModelDownloadService = modelDownloadService ?? ModelDownloadService(logger: logger)
        self.settingsCoordinator = SettingsCoordinator(
            settingsStore: settingsStore,
            shortcutManager: shortcutManager,
            launchAtLoginService: launchAtLoginService,
            logger: logger
        )
        self.modelLifecycleCoordinator = ModelLifecycleCoordinator(
            transcriber: transcriber,
            logger: logger,
            downloadService: resolvedModelDownloadService
        )
        let resolvedAccessibilityPermissionMonitor = accessibilityPermissionMonitor
            ?? AccessibilityPermissionMonitor(permissionController: permissionController)
        self.permissionCoordinator = PermissionCoordinator(
            permissionController: permissionController,
            accessibilityMonitor: resolvedAccessibilityPermissionMonitor
        )
        self.preservedRecordingStore =
            preservedRecordingStore ?? PreservedRecordingStore(logger: logger)
        let resolvedRecordingHUDController = recordingHUDController ?? RecordingHUDController()
        self.bootstrapCoordinator = AppBootstrapCoordinator(
            audioCapture: audioCapture,
            settingsCoordinator: self.settingsCoordinator,
            shortcutManager: shortcutManager,
            preservedRecordingStore: self.preservedRecordingStore,
            logger: logger
        )
        self.shellCoordinator = AppShellCoordinator(
            recordingHUDController: resolvedRecordingHUDController,
            logger: logger
        )
        self.microphonePermissionStatus = permissionController.microphoneStatus()
        self.accessibilityPermissionStatus = resolvedAccessibilityPermissionMonitor.status(prompt: false)
        // Keep the logger in sync from the very start even though it is also created with
        // the persisted value in `live()`, so injected stores and tests behave the same way.
        self.logger.setDebugLoggingEnabled(initialSettings.debugLogging)
        let modelLifecycleCoordinator = self.modelLifecycleCoordinator
        let preservedRecordingStore = self.preservedRecordingStore
        let currentSettingsSnapshot = self.currentSettingsSnapshot
        let permissionCoordinator = self.permissionCoordinator
        let settingsProvider: () -> AppSettings = { currentSettingsSnapshot.current }
        let liveDictationService = liveDictationServiceBuilder?(settingsProvider)
        self.dictationFlowCoordinator = DictationFlowCoordinator(
            audioCapture: audioCapture,
            transcriber: transcriber,
            inserter: inserter,
            clipboardNotifier: clipboardNotifier,
            logger: logger,
            modelLifecycleCoordinator: modelLifecycleCoordinator,
            preservedRecordingStore: preservedRecordingStore,
            liveDictationService: liveDictationService,
            settingsProvider: settingsProvider,
            requestMicrophoneAccess: { trigger in
                return await permissionCoordinator.requestMicrophoneAccessIfNeeded(
                    logger: logger,
                    trigger: trigger
                )
            },
            modelAvailabilityFailure: { model in
                guard !modelLifecycleCoordinator.isModelAvailable(model) else {
                    return nil
                }
                modelLifecycleCoordinator.refreshDownloadStatuses()
                return .modelUnavailable(FailureDetails(Self.modelUnavailableDetails(for: model)))
            },
            modelUnavailableDetailsProvider: { details, preservedRecordingURL in
                Self.enrichedModelUnavailableDetails(from: details, preservedRecordingURL: preservedRecordingURL)
            }
        )
        liveDictationService?.onAudioLevel = { [weak self] level in
            self?.pushRecordingLevel(level)
        }

        self.modelLifecycleCoordinator.onModelStatusChange = { [weak self] status in
            self?.modelStatus = status
        }
        self.modelLifecycleCoordinator.onDownloadStatusChange = { [weak self] model, status in
            self?.setDownloadStatus(status, for: model)
        }
        self.permissionCoordinator.onMicrophoneStatusChange = { [weak self] status in
            self?.microphonePermissionStatus = status
        }
        self.permissionCoordinator.onAccessibilityStatusChange = { [weak self] status in
            self?.accessibilityPermissionStatus = status
        }
        self.permissionCoordinator.onAccessibilityGranted = { [weak self] in
            self?.shellCoordinator.relaunchForAccessibilityGrant()
        }
        dictationFlowCoordinator.onPhaseChange = { [weak self] phase in
            self?.applyPhase(phase)
        }
        dictationFlowCoordinator.onTranscriptProduced = { [weak self] transcript, preview in
            self?.lastTranscript = transcript
            self?.lastTranscriptPreview = preview
        }
        dictationFlowCoordinator.onFailure = { [weak self] failure in
            self?.handleFailureSideEffects(failure)
        }

        if let audioFilePicker {
            let coordinator = AudioFileImportCoordinator(
                filePicker: audioFilePicker,
                transcriber: transcriber,
                inserter: inserter,
                settingsProvider: settingsProvider,
                logger: logger
            )
            coordinator.onPhaseChange = { [weak self] phase in
                self?.applyPhase(phase)
            }
            coordinator.onTranscriptProduced = { [weak self] transcript, preview in
                self?.lastTranscript = transcript
                self?.lastTranscriptPreview = preview
            }
            coordinator.onFailure = { [weak self] failure in
                self?.presentFailure(failure)
            }
            self.audioFileImportCoordinator = coordinator
        }
    }

    @MainActor static func live() -> AppStore {
        let settingsStore = AppSettingsStore()
        let settings = settingsStore.load()
        let logger = AppLogger(debugLoggingEnabled: settings.debugLogging)
        let permissionController = PermissionController()
        let transcriber = WhisperKitTranscriber(logger: logger)
        let inserter = PasteboardInsertionService(permissionController: permissionController)

        return AppStore(
            initialSettings: settings,
            settingsStore: settingsStore,
            permissionController: permissionController,
            audioCapture: AudioCaptureService(),
            transcriber: transcriber,
            inserter: inserter,
            clipboardNotifier: ClipboardNotificationService(logger: logger),
            shortcutManager: GlobalShortcutManager(logger: logger),
            launchAtLoginService: LaunchAtLoginService(),
            logger: logger,
            liveDictationServiceBuilder: { settingsProvider in
                LiveDictationService(
                    streamTranscriberFactory: transcriber,
                    inserterBuilder: { target in
                        PasteboardInsertionService(
                            permissionController: permissionController,
                            keyboardEventPoster: SystemKeyboardEventPoster(),
                            pasteboard: SystemPasteboard(),
                            frontmostApplicationActivator: PinnedApplicationActivator(target: target),
                            sleeper: TaskSleeper()
                        )
                    },
                    pasteboard: SystemPasteboard(),
                    permissionController: permissionController,
                    frontmostApplicationProvider: {
                        NSWorkspace.shared.frontmostApplication.map(LiveDictationTarget.init(application:))
                    },
                    settingsProvider: settingsProvider,
                    logger: logger
                )
            },
            audioFilePicker: AppKitAudioFilePicker()
        )
    }

    var canStart: Bool { phase.canStartDictation }
    var canStop: Bool { phase.canStopDictation }
    var canImportAudioFile: Bool {
        phase.canStartDictation && audioFileImportCoordinator != nil
    }

    var phaseDescription: String {
        switch phase {
        case .idle:
            return "Idle"
        case .recording:
            return "Recording"
        case .processing:
            return "Processing"
        case .inserting:
            return "Inserting"
        case .success:
            return "Ready"
        case .error(let descriptor):
            return descriptor.title
        }
    }

    var currentErrorDescriptor: ErrorDescriptor? {
        if case .error(let descriptor) = phase {
            return descriptor
        }
        return nil
    }

    var menuBarSymbolName: String {
        switch phase {
        case .idle:
            return "waveform.circle"
        case .recording:
            return "waveform.circle.fill"
        case .processing, .inserting:
            return "hourglass.circle.fill"
        case .success:
            return "checkmark.circle.fill"
        case .error:
            return "exclamationmark.circle.fill"
        }
    }

    func bootstrapIfNeeded() {
        bootstrapCoordinator.bootstrap(
            settings: settings,
            onAudioLevel: { [weak self] level in
                Task { @MainActor [weak self] in
                    self?.pushRecordingLevel(level)
                }
            },
            onShortcut: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.toggleDictation(trigger: .globalShortcut)
                }
            },
            refreshPermissionStatuses: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.refreshPermissionStatuses()
                }
            },
            refreshModelDownloadStatuses: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.refreshModelDownloadStatuses()
                }
            },
            warmupModelIfAvailable: { [weak self] model in
                Task { @MainActor [weak self] in
                    guard let self, self.isModelAvailable(model) else { return }
                    self.modelLifecycleCoordinator.warmup(model: model)
                }
            },
            presentFailure: { [weak self] failure in
                Task { @MainActor [weak self] in
                    self?.presentFailure(failure)
                }
            }
        )
    }

    func startDictation(trigger: TriggerSource) {
        resetRecordingMeter()
        dictationFlowCoordinator.startDictation(trigger: trigger)
    }

    func stopOrCancel(trigger: TriggerSource) {
        if audioFileImportCoordinator?.isActive == true {
            audioFileImportCoordinator?.cancel()
            return
        }
        dictationFlowCoordinator.stopOrCancel(trigger: trigger)
    }

    func importAudioFile() {
        guard canImportAudioFile else { return }
        resetRecordingMeter()
        audioFileImportCoordinator?.start()
    }

    func toggleDictation(trigger: TriggerSource) {
        if phase.canStartDictation {
            startDictation(trigger: trigger)
        } else {
            stopOrCancel(trigger: trigger)
        }
    }

    func updateShortcut(_ shortcut: GlobalShortcut) {
        updateSettings { $0.shortcut = shortcut }
    }

    func updateInsertionMode(_ mode: InsertionMode) {
        updateSettings { $0.insertionMode = mode }
    }

    func updateSelectedModel(_ model: ModelChoice) {
        guard modelLifecycleCoordinator.prepareForModelSelection(model) else {
            return
        }
        updateSettings {
            $0.selectedModel = model
        }
        modelLifecycleCoordinator.warmup(model: model)
    }

    func isModelAvailable(_ model: ModelChoice) -> Bool {
        modelLifecycleCoordinator.isModelAvailable(model)
    }

    func downloadSmallModel() {
        downloadModel(.whisperSmall)
    }

    func downloadLargeModel() {
        downloadModel(.whisperLargeV3Turbo)
    }

    func cancelSmallModelDownload() {
        cancelModelDownload(.whisperSmall)
    }

    func cancelLargeModelDownload() {
        cancelModelDownload(.whisperLargeV3Turbo)
    }

    private func downloadModel(_ model: ModelChoice) {
        modelLifecycleCoordinator.download(model)
    }

    private func cancelModelDownload(_ model: ModelChoice) {
        modelLifecycleCoordinator.cancelDownload(model)
    }

    func updatePreserveClipboard(_ enabled: Bool) {
        updateSettings { $0.preserveClipboard = enabled }
    }

    func updateAutoPunctuation(_ enabled: Bool) {
        updateSettings { $0.autoPunctuation = enabled }
    }

    func updateDebugLogging(_ enabled: Bool) {
        updateSettings { $0.debugLogging = enabled }
    }

    func updateLaunchAtLogin(_ enabled: Bool) {
        updateSettings { $0.launchAtLogin = enabled }
    }

    func openMicrophoneSettings() {
        permissionCoordinator.openMicrophoneSettings()
    }

    func requestOrOpenAccessibilityAccess(promptIfNeeded: Bool = false) {
        permissionCoordinator.requestOrOpenAccessibilityAccess(
            promptIfNeeded: promptIfNeeded,
            pollLimit: Self.accessibilityPollLimit
        )
    }

    func performRecoveryAction(_ action: RecoveryAction) {
        permissionCoordinator.performRecoveryAction(action, pollLimit: Self.accessibilityPollLimit)
    }

    func warmupModelNow() {
        modelLifecycleCoordinator.warmup(model: settings.selectedModel)
    }

    private func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        do {
            settings = try settingsCoordinator.apply(currentSettings: settings, mutate: mutate)
            currentSettingsSnapshot.update(settings)
            logger.setDebugLoggingEnabled(settings.debugLogging)
        } catch let failure as AppFailure {
            presentFailure(failure)
        } catch {
            presentFailure(.settingsPersistenceFailed(FailureDetails(error.localizedDescription)))
        }
    }

    func reportFailure(_ failure: AppFailure) {
        presentFailure(failure)
    }

    private func presentFailure(_ failure: AppFailure) {
        applyPhase(.error(AppErrorMapper.map(failure)))
        handleFailureSideEffects(failure)
    }

    private func applyPhase(_ phase: DictationPhase) {
        self.phase = phase
        shellCoordinator.syncRecordingHUD(for: phase, store: self) { [weak self] in
            self?.resetRecordingMeter()
        }
    }

    func refreshPermissionStatuses() {
        permissionCoordinator.refreshStatuses()
    }

    private func refreshModelDownloadStatuses() {
        modelLifecycleCoordinator.refreshDownloadStatuses()
    }

    private func setDownloadStatus(_ status: ModelDownloadStatus, for model: ModelChoice) {
        switch model {
        case .whisperSmall:
            smallModelDownloadStatus = status
        case .whisperLargeV3Turbo:
            largeModelDownloadStatus = status
        }
    }

    private static func modelUnavailableDetails(for model: ModelChoice) -> String {
        let resolvedPath = AppSettings.resolvedModelDirectory(for: model).path
        return "\(model.title) is not available locally. Expected model files at \(resolvedPath)."
    }

    private static func enrichedModelUnavailableDetails(
        from details: FailureDetails,
        preservedRecordingURL: URL?
    ) -> FailureDetails {
        guard let preservedRecordingURL else {
            return details
        }
        return FailureDetails(
            "\(details.message) Your recording was preserved at \(preservedRecordingURL.path) so you can retry after fixing the model."
        )
    }

    private func pushRecordingLevel(_ level: Float) {
        let clampedLevel = min(max(CGFloat(level), 0), 1)
        let previous = recordingMeterLevels.last ?? 0.08
        let smoothedLevel = max(0.08, previous * 0.55 + clampedLevel * 0.45)

        recordingMeterLevels.append(smoothedLevel)
        if recordingMeterLevels.count > Self.meterBarCount {
            recordingMeterLevels.removeFirst(recordingMeterLevels.count - Self.meterBarCount)
        }
    }

    private func resetRecordingMeter() {
        recordingMeterLevels = Self.emptyMeterLevels
    }

    private func handleFailureSideEffects(_ failure: AppFailure) {
        let descriptor = AppErrorMapper.map(failure)
        logger.error(
            .app, "error", metadata: ["title": descriptor.title, "message": descriptor.message])

        shellCoordinator.handleFailure(failure) { [weak self] in
            self?.requestOrOpenAccessibilityAccess(promptIfNeeded: true)
        }
    }
}

@MainActor
private final class CurrentSettingsSnapshot {
    private(set) var current: AppSettings

    init(_ initialSettings: AppSettings) {
        self.current = initialSettings
    }

    func update(_ settings: AppSettings) {
        current = settings
    }
}
