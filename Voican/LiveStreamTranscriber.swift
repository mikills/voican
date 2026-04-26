import AVFoundation
import Foundation
@preconcurrency import WhisperKit

typealias LiveConfirmedSegmentsHandler = @Sendable ([ConfirmedSegmentSnapshot]) -> Void
typealias LiveAudioLevelHandler = @Sendable (Float) -> Void

protocol LiveStreamTranscribing: AnyObject, Sendable {
    func prepare() async throws
    func start() async throws
    func stop() async
}

protocol LiveStreamTranscriberFactoryProviding: Sendable {
    func makeLiveStreamTranscriber(
        model: ModelChoice,
        onConfirmedSegments: @escaping LiveConfirmedSegmentsHandler,
        onAudioLevel: @escaping LiveAudioLevelHandler
    ) async throws -> any LiveStreamTranscribing
}

enum LiveDictationConstants {
    static let heldBackSegmentsForConfirmation: Int = 0
    static let silenceThreshold: Float = 0.3
}

enum LiveStreamTranscriberError: Error, LocalizedError {
    case tokenizerUnavailable
    case microphonePermissionDenied

    var errorDescription: String? {
        switch self {
        case .tokenizerUnavailable:
            return "Tokenizer is not available for the loaded model."
        case .microphonePermissionDenied:
            return "Microphone permission was not granted for live transcription."
        }
    }
}

// Record via audioProcessor.startRecordingLive, loop, call pipeline.transcribe(audioArray:).
final class WhisperKitLiveStreamTranscriber: LiveStreamTranscribing, @unchecked Sendable {
    private let pipeline: WhisperKit
    private let decodingOptions: DecodingOptions
    private let onConfirmedSegments: LiveConfirmedSegmentsHandler
    private let onAudioLevel: LiveAudioLevelHandler
    private let stateLock = NSLock()
    private var streamTranscriber: AudioStreamTranscriber?
    private var latestConfirmedSnapshots: [ConfirmedSegmentSnapshot] = []
    private var latestUnconfirmedSnapshots: [ConfirmedSegmentSnapshot] = []

    init(
        pipeline: WhisperKit,
        decodingOptions: DecodingOptions,
        onConfirmedSegments: @escaping LiveConfirmedSegmentsHandler,
        onAudioLevel: @escaping LiveAudioLevelHandler
    ) {
        self.pipeline = pipeline
        self.decodingOptions = decodingOptions
        self.onConfirmedSegments = onConfirmedSegments
        self.onAudioLevel = onAudioLevel
    }

    func prepare() async throws {
        guard let tokenizer = pipeline.tokenizer else {
            throw LiveStreamTranscriberError.tokenizerUnavailable
        }

        let micGranted = await AudioProcessor.requestRecordPermission()
        guard micGranted else {
            throw LiveStreamTranscriberError.microphonePermissionDenied
        }

        let streamTranscriber = AudioStreamTranscriber(
            audioEncoder: pipeline.audioEncoder,
            featureExtractor: pipeline.featureExtractor,
            segmentSeeker: pipeline.segmentSeeker,
            textDecoder: pipeline.textDecoder,
            tokenizer: tokenizer,
            audioProcessor: pipeline.audioProcessor,
            decodingOptions: decodingOptions,
            requiredSegmentsForConfirmation: LiveDictationConstants.heldBackSegmentsForConfirmation,
            silenceThreshold: LiveDictationConstants.silenceThreshold
        ) { [weak self] oldState, newState in
            self?.handleStateChange(from: oldState, to: newState)
        }
        self.streamTranscriber = streamTranscriber
        resetSnapshots()
    }

    func start() async throws {
        if streamTranscriber == nil {
            try await prepare()
        }

        guard let streamTranscriber else { return }
        try await streamTranscriber.startStreamTranscription()
    }

    func stop() async {
        guard let streamTranscriber else { return }
        await streamTranscriber.stopStreamTranscription()
        flushTrailingSnapshots()
        self.streamTranscriber = nil
    }

    private func handleStateChange(
        from oldState: AudioStreamTranscriber.State,
        to newState: AudioStreamTranscriber.State
    ) {
        let confirmedSnapshots = newState.confirmedSegments.map { segment in
            ConfirmedSegmentSnapshot(
                startTime: TimeInterval(segment.start),
                endTime: TimeInterval(segment.end),
                text: segment.text
            )
        }
        let unconfirmedSnapshots = newState.unconfirmedSegments.map { segment in
            ConfirmedSegmentSnapshot(
                startTime: TimeInterval(segment.start),
                endTime: TimeInterval(segment.end),
                text: segment.text
            )
        }
        let level = Self.measureLevel(from: newState.bufferEnergy)

        stateLock.lock()
        latestConfirmedSnapshots = confirmedSnapshots
        latestUnconfirmedSnapshots = unconfirmedSnapshots
        stateLock.unlock()

        onAudioLevel(level)

        let oldConfirmedSnapshots = oldState.confirmedSegments.map { segment in
            ConfirmedSegmentSnapshot(
                startTime: TimeInterval(segment.start),
                endTime: TimeInterval(segment.end),
                text: segment.text
            )
        }
        guard confirmedSnapshots != oldConfirmedSnapshots else {
            return
        }
        onConfirmedSegments(confirmedSnapshots)
    }

    private func flushTrailingSnapshots() {
        stateLock.lock()
        let snapshots = latestConfirmedSnapshots + latestUnconfirmedSnapshots
        stateLock.unlock()

        guard !snapshots.isEmpty else { return }
        onConfirmedSegments(snapshots)
    }

    private func resetSnapshots() {
        stateLock.lock()
        latestConfirmedSnapshots = []
        latestUnconfirmedSnapshots = []
        stateLock.unlock()
    }

    private static func measureLevel(from relativeEnergy: [Float]) -> Float {
        guard let level = relativeEnergy.suffix(6).max() else { return 0 }
        return min(max(level, 0), 1)
    }
}
