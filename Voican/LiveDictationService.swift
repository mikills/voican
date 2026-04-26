import AppKit
import Foundation

@MainActor
protocol LiveDictating: AnyObject {
    var onAudioLevel: ((Float) -> Void)? { get set }
    var onTranscriptAppended: ((String) -> Void)? { get set }
    var onMidSessionFailure: ((AppFailure) -> Void)? { get set }

    func start() async throws
    func stop() async
    func cancel() async
}

@MainActor
final class LiveDictationService: LiveDictating {
    enum Lifecycle: Equatable {
        case idle
        case running
        case stopping
    }

    typealias InserterBuilder = @MainActor (LiveDictationTarget?) -> any TextInserting

    private let streamTranscriberFactory: any LiveStreamTranscriberFactoryProviding
    private let inserterBuilder: InserterBuilder
    private let pasteboard: any PasteboardControlling
    private let permissionController: any PermissionControlling
    private let frontmostApplicationProvider: @MainActor () -> LiveDictationTarget?
    private let settingsProvider: () -> AppSettings
    private let logger: AppLogger

    private var lifecycle: Lifecycle = .idle
    private var tracker = ConfirmedSegmentTracker()
    private var transcriber: (any LiveStreamTranscribing)?
    private var pinnedTarget: LiveDictationTarget?
    private var snapshot: PasteboardSnapshot?
    private var lastKnownChangeCount: Int = 0
    private var activeInserter: (any TextInserting)?
    private var deltaStreamContinuation: AsyncStream<String>.Continuation?
    private var deltaConsumerTask: Task<Void, Never>?
    private var streamLifecycleTask: Task<Void, Never>?
    private var deltaNormalizer = LiveDeltaNormalizer()

    var onAudioLevel: ((Float) -> Void)?
    var onTranscriptAppended: ((String) -> Void)?
    var onMidSessionFailure: ((AppFailure) -> Void)?

    var isRunning: Bool { lifecycle == .running }

    init(
        streamTranscriberFactory: any LiveStreamTranscriberFactoryProviding,
        inserterBuilder: @escaping InserterBuilder,
        pasteboard: any PasteboardControlling,
        permissionController: any PermissionControlling,
        frontmostApplicationProvider: @escaping @MainActor () -> LiveDictationTarget?,
        settingsProvider: @escaping () -> AppSettings,
        logger: AppLogger
    ) {
        self.streamTranscriberFactory = streamTranscriberFactory
        self.inserterBuilder = inserterBuilder
        self.pasteboard = pasteboard
        self.permissionController = permissionController
        self.frontmostApplicationProvider = frontmostApplicationProvider
        self.settingsProvider = settingsProvider
        self.logger = logger
    }

    func start() async throws {
        guard lifecycle == .idle else { return }

        guard permissionController.accessibilityStatus(prompt: false) == .granted else {
            throw AppFailure.accessibilityDenied
        }

        let selectedModel = settingsProvider().selectedModel
        let handler: LiveConfirmedSegmentsHandler = { [weak self] segments in
            Task { @MainActor [weak self] in
                self?.handleConfirmedSegments(segments)
            }
        }
        let audioLevelHandler: LiveAudioLevelHandler = { [weak self] level in
            Task { @MainActor [weak self] in
                self?.onAudioLevel?(level)
            }
        }

        let transcriber: any LiveStreamTranscribing
        do {
            transcriber = try await streamTranscriberFactory.makeLiveStreamTranscriber(
                model: selectedModel,
                onConfirmedSegments: handler,
                onAudioLevel: audioLevelHandler
            )
        } catch let failure as AppFailure {
            throw failure
        } catch {
            throw AppFailure.transcriptionFailed(FailureDetails(error.localizedDescription))
        }
        do {
            try await transcriber.prepare()
        } catch let failure as AppFailure {
            throw failure
        } catch {
            throw AppFailure.transcriptionFailed(FailureDetails(error.localizedDescription))
        }

        pinnedTarget = frontmostApplicationProvider()
        snapshot = PasteboardSnapshot.capture(from: pasteboard)
        lastKnownChangeCount = pasteboard.changeCount
        tracker.reset()
        deltaNormalizer.reset()
        activeInserter = inserterBuilder(pinnedTarget)
        self.transcriber = transcriber

        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        deltaStreamContinuation = continuation
        deltaConsumerTask = Task { @MainActor [weak self] in
            for await delta in stream {
                await self?.paste(delta: delta)
            }
        }

        lifecycle = .running
        logger.event(.audio, "live_session_start", metadata: ["model": selectedModel.rawValue])

        streamLifecycleTask = Task { [weak self, transcriber] in
            do {
                try await transcriber.start()
            } catch is CancellationError {
                return
            } catch {
                await self?.handleStreamError(error)
            }
        }
    }

    func stop() async {
        guard lifecycle == .running else { return }
        lifecycle = .stopping

        await transcriber?.stop()
        // Stop may trigger one last confirmed-segment callback from the transcriber.
        // Give that main-actor hop a chance to enqueue its final delta before closing the stream.
        await Task.yield()
        deltaStreamContinuation?.finish()
        await deltaConsumerTask?.value
        await streamLifecycleTask?.value

        teardown()
        logger.event(.audio, "live_session_stop")
    }

    func cancel() async {
        guard lifecycle == .running || lifecycle == .stopping else { return }
        lifecycle = .stopping

        await transcriber?.stop()
        await Task.yield()
        deltaStreamContinuation?.finish()
        deltaConsumerTask?.cancel()
        _ = await deltaConsumerTask?.value
        _ = await streamLifecycleTask?.value

        teardown()
        logger.event(.audio, "live_session_cancel")
    }

    private func handleConfirmedSegments(_ segments: [ConfirmedSegmentSnapshot]) {
        guard lifecycle.allowsConfirmedDeltaProcessing else { return }
        guard let delta = tracker.observe(confirmedSegments: segments) else { return }
        guard let normalizedDelta = normalizeLiveDelta(delta) else { return }
        onTranscriptAppended?(normalizedDelta)
        deltaStreamContinuation?.yield(normalizedDelta)
    }

    private func paste(delta: String) async {
        guard lifecycle.allowsConfirmedDeltaProcessing, let inserter = activeInserter else { return }
        var pasteSettings = settingsProvider()
        pasteSettings.insertionMode = .live
        pasteSettings.preserveClipboard = false

        do {
            try await inserter.insert(text: delta, settings: pasteSettings)
        } catch {
            await handlePasteError(error)
        }
    }

    private func handleStreamError(_ error: Error) async {
        logger.error(
            .audio,
            "live_stream_error",
            metadata: ["message": error.localizedDescription]
        )
        let failure: AppFailure
        if let appFailure = error as? AppFailure {
            failure = appFailure
        } else {
            failure = .transcriptionFailed(FailureDetails(error.localizedDescription))
        }
        scheduleCancelAfterMidSessionFailure(failure)
    }

    private func handlePasteError(_ error: Error) async {
        logger.error(
            .insertion,
            "live_paste_error",
            metadata: ["message": error.localizedDescription]
        )
        let failure: AppFailure
        if let appFailure = error as? AppFailure {
            failure = appFailure
        } else {
            failure = .insertionFailed(FailureDetails(error.localizedDescription))
        }
        scheduleCancelAfterMidSessionFailure(failure)
    }

    // Error handlers run inside the delta-consumer or stream-lifecycle tasks, so calling
    // `cancel()` directly would deadlock on `await deltaConsumerTask?.value`. We flip the
    // lifecycle and close the delta stream here so the owning task exits promptly, then
    // detach the real teardown and the failure callback onto a fresh main-actor task.
    private func scheduleCancelAfterMidSessionFailure(_ failure: AppFailure) {
        guard lifecycle == .running else { return }
        lifecycle = .stopping
        deltaStreamContinuation?.finish()
        Task { @MainActor [weak self] in
            await self?.cancel()
            self?.onMidSessionFailure?(failure)
        }
    }

    private func teardown() {
        let clipboardChangedExternally = pasteboard.changeCount != lastKnownChangeCount
        if let snapshot, !clipboardChangedExternally {
            snapshot.restore(to: pasteboard)
        }
        snapshot = nil
        pinnedTarget = nil
        activeInserter = nil
        transcriber = nil
        deltaStreamContinuation = nil
        deltaConsumerTask = nil
        streamLifecycleTask = nil
        deltaNormalizer.reset()
        lifecycle = .idle
    }

    private func normalizeLiveDelta(_ delta: String) -> String? {
        deltaNormalizer.normalize(delta)
    }
}

private extension LiveDictationService.Lifecycle {
    var allowsConfirmedDeltaProcessing: Bool {
        self == .running || self == .stopping
    }
}

@MainActor
struct LiveDictationTarget: Sendable {
    let bundleIdentifier: String?
    private let activateTarget: @MainActor @Sendable () -> Void

    init(bundleIdentifier: String?, activateTarget: @escaping @MainActor @Sendable () -> Void = {}) {
        self.bundleIdentifier = bundleIdentifier
        self.activateTarget = activateTarget
    }

    init(application: NSRunningApplication) {
        self.init(bundleIdentifier: application.bundleIdentifier) {
            guard application != NSRunningApplication.current else { return }
            application.activate()
        }
    }

    func activate() {
        activateTarget()
    }
}

@MainActor
struct PinnedApplicationActivator: FrontmostApplicationActivating {
    let target: LiveDictationTarget?

    func preparePasteTargetIfNeeded() {
        target?.activate()
    }
}
