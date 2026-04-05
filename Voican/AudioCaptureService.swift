@preconcurrency import AVFoundation
import Foundation

protocol AudioCapturing: AnyObject {
    var levelHandler: (@Sendable (Float) -> Void)? { get set }
    func startRecording() throws -> URL
    func stopRecording() throws -> URL
    func cancel()
}

// This service is shared across AVAudioEngine callbacks and UI-driven control paths.
// Internal mutable state is guarded by `lock`, so the unchecked conformance is bounded.
final class AudioCaptureService: AudioCapturing, @unchecked Sendable {
    var levelHandler: (@Sendable (Float) -> Void)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _levelHandler
        }
        set {
            lock.lock()
            _levelHandler = newValue
            lock.unlock()
        }
    }

    private lazy var engine = AVAudioEngine()
    private lazy var targetFormatResult: Result<AVAudioFormat, AppFailure> = Self.makeTargetFormat(using: targetFormatProvider)
    private let engineQueue = DispatchQueue(label: "io.voican.AudioCaptureService.engine")
    private let targetFormatProvider: @Sendable () -> AVAudioFormat?

    private let lock = NSLock()
    private var _levelHandler: (@Sendable (Float) -> Void)?
    private var audioFile: AVAudioFile?
    private var outputURL: URL?
    private var converter: AVAudioConverter?
    private var pendingError: Error?

    // AVAudioConverter may request the same source buffer multiple times during one synchronous
    // conversion pass. This narrow one-shot gate keeps that handoff explicit and localized.
    private final class OneShotInputGate: @unchecked Sendable {
        private let lock = NSLock()
        private var hasProvidedInput = false

        func takeInput() -> Bool {
            lock.withLock {
                guard !hasProvidedInput else { return false }
                hasProvidedInput = true
                return true
            }
        }
    }

    init(targetFormatProvider: @escaping @Sendable () -> AVAudioFormat? = {
        AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        )
    }) {
        self.targetFormatProvider = targetFormatProvider
    }

    func startRecording() throws -> URL {
        lock.lock()
        guard outputURL == nil else {
            lock.unlock()
            throw AppFailure.audioCaptureFailed(.recordingAlreadyActive)
        }

        pendingError = nil
        lock.unlock()

        let targetFormat = try resolvedTargetFormat()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.inputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AppFailure.audioCaptureFailed(.unsupportedInputConversion)
        }

        let outputDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("VoicanRecordings", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true, attributes: nil)
        let fileURL = outputDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("wav")

        let file = try AVAudioFile(
            forWriting: fileURL,
            settings: targetFormat.settings,
            commonFormat: targetFormat.commonFormat,
            interleaved: targetFormat.isInterleaved
        )

        lock.lock()
        self.audioFile = file
        self.converter = converter
        self.outputURL = fileURL
        lock.unlock()

        do {
            try engineQueue.sync {
                inputNode.removeTap(onBus: 0)
                inputNode.installTap(onBus: 0, bufferSize: 1_024, format: inputFormat) {
                    [weak self] buffer, _ in
                    self?.handleIncomingBuffer(buffer)
                }

                engine.prepare()
                try engine.start()
            }
        } catch {
            cleanup(deleteFile: true)
            throw AppFailure.audioCaptureFailed(.underlying(FailureDetails(error.localizedDescription)))
        }

        return fileURL
    }

    func stopRecording() throws -> URL {
        engineQueue.sync {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }

        lock.lock()
        let url = outputURL
        let error = pendingError
        audioFile = nil
        converter = nil
        outputURL = nil
        pendingError = nil
        lock.unlock()

        guard let url else {
            throw AppFailure.audioCaptureFailed(.missingActiveRecording)
        }

        if let error {
            try? FileManager.default.removeItem(at: url)
            if let failure = error as? AppFailure {
                throw failure
            }
            throw AppFailure.audioCaptureFailed(.underlying(FailureDetails(error.localizedDescription)))
        }

        return url
    }

    func cancel() {
        cleanup(deleteFile: true)
    }

    private func handleIncomingBuffer(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        guard pendingError == nil, let converter, let audioFile else {
            lock.unlock()
            return
        }
        let levelHandler = _levelHandler
        lock.unlock()

        levelHandler?(measureLevel(from: buffer))

        // `startRecording` already resolved and cached this format, so the tap only runs after success.
        guard case .success(let targetFormat) = targetFormatResult else { return }

        let frameCapacity = AVAudioFrameCount((Double(buffer.frameLength) * targetFormat.sampleRate / buffer.format.sampleRate).rounded(.up))
        guard let convertedBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: max(frameCapacity, AVAudioFrameCount(1))) else {
            lock.lock()
            pendingError = AppFailure.audioCaptureFailed(.conversionBufferAllocationFailed)
            lock.unlock()
            return
        }

        let inputGate = OneShotInputGate()
        var conversionError: NSError?
        let status = converter.convert(to: convertedBuffer, error: &conversionError) { _, outStatus in
            guard inputGate.takeInput() else {
                outStatus.pointee = .noDataNow
                return nil
            }

            outStatus.pointee = .haveData
            return buffer
        }

        if let conversionError {
            lock.lock()
            pendingError = conversionError
            lock.unlock()
            return
        }

        guard status != .error else {
            lock.lock()
            pendingError = AppFailure.audioCaptureFailed(.conversionFailed)
            lock.unlock()
            return
        }

        guard convertedBuffer.frameLength > 0 else { return }

        do {
            try audioFile.write(from: convertedBuffer)
        } catch {
            lock.lock()
            pendingError = error
            lock.unlock()
        }
    }

    private func measureLevel(from buffer: AVAudioPCMBuffer) -> Float {
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }

        if let channelData = buffer.floatChannelData {
            let channel = channelData[0]
            var sumSquares: Float = 0

            for index in 0..<frameCount {
                let sample = channel[index]
                sumSquares += sample * sample
            }

            let rms = sqrt(sumSquares / Float(frameCount))
            return normalizedLevel(fromRMS: rms)
        }

        if let channelData = buffer.int16ChannelData {
            let channel = channelData[0]
            var sumSquares: Float = 0

            for index in 0..<frameCount {
                let sample = Float(channel[index]) / Float(Int16.max)
                sumSquares += sample * sample
            }

            let rms = sqrt(sumSquares / Float(frameCount))
            return normalizedLevel(fromRMS: rms)
        }

        return 0
    }

    private func normalizedLevel(fromRMS rms: Float) -> Float {
        let safeRMS = max(rms, 0.000_01)
        let db = 20 * log10(safeRMS)
        let floorDB: Float = -50
        let normalized = (db - floorDB) / abs(floorDB)
        return min(max(normalized, 0), 1)
    }

    private func cleanup(deleteFile: Bool) {
        engineQueue.sync {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }

        lock.lock()
        let url = outputURL
        audioFile = nil
        converter = nil
        pendingError = nil
        outputURL = nil
        lock.unlock()

        if deleteFile, let url {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func resolvedTargetFormat() throws -> AVAudioFormat {
        try targetFormatResult.get()
    }

    private static func makeTargetFormat(
        using provider: () -> AVAudioFormat?
    ) -> Result<AVAudioFormat, AppFailure> {
        guard let format = provider() else {
            return .failure(.audioCaptureFailed(.targetFormatUnavailable))
        }

        return .success(format)
    }
}
