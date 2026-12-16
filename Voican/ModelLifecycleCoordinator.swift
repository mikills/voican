import Foundation

@MainActor
final class ModelLifecycleCoordinator {
    var onModelStatusChange: ((ModelStatus) -> Void)?
    var onDownloadStatusChange: ((ModelChoice, ModelDownloadStatus) -> Void)?

    private let transcriber: SpeechTranscriber
    private let logger: AppLogger
    private let downloads: ModelDownloadCoordinator

    private var warmupTask: Task<Void, Never>?
    private var warmupTaskToken: UUID?

    init(
        transcriber: SpeechTranscriber,
        logger: AppLogger,
        downloadService: any ModelDownloadManaging
    ) {
        self.transcriber = transcriber
        self.logger = logger
        self.downloads = ModelDownloadCoordinator(service: downloadService)
        self.downloads.onStatusChange = { [weak self] model, status in
            self?.onDownloadStatusChange?(model, status)
        }
    }

    func refreshDownloadStatuses() {
        downloads.refreshStatuses()
    }

    func isModelAvailable(_ model: ModelChoice) -> Bool {
        downloads.isModelAvailable(model)
    }

    func prepareForModelSelection(_ model: ModelChoice) -> Bool {
        guard !model.requiresDownload || downloads.isModelAvailable(model) else {
            return false
        }

        resetWarmupState()
        publishModelStatus(.idle)
        return true
    }

    func download(_ model: ModelChoice) {
        downloads.download(model)
    }

    func cancelDownload(_ model: ModelChoice) {
        downloads.cancel(model)
    }

    func warmup(model: ModelChoice) {
        guard warmupTask == nil else { return }
        let warmupToken = UUID()
        warmupTaskToken = warmupToken

        warmupTask = Task { [weak self] in
            guard let self else { return }
            self.publishModelStatus(.warmingUp)
            self.logger.event(
                .transcription, "model_warmup_start",
                metadata: ["model": model.rawValue])

            do {
                try await self.transcriber.warmup(model: model)
                guard self.warmupTaskToken == warmupToken else { return }
                self.publishModelStatus(.ready)
                self.logger.event(
                    .transcription, "model_warmup_finish",
                    metadata: ["model": model.rawValue])
            } catch is CancellationError {
                guard self.warmupTaskToken == warmupToken else { return }
                self.publishModelStatus(.idle)
            } catch let failure as AppFailure {
                guard self.warmupTaskToken == warmupToken else { return }
                let descriptor = AppErrorMapper.map(failure)
                self.publishModelStatus(.failed(descriptor.message))
                self.logger.error(
                    .transcription, "model_warmup_failed",
                    metadata: ["reason": descriptor.message])
            } catch {
                guard self.warmupTaskToken == warmupToken else { return }
                self.publishModelStatus(.failed(error.localizedDescription))
                self.logger.error(
                    .transcription, "model_warmup_failed",
                    metadata: ["reason": error.localizedDescription])
            }

            guard self.warmupTaskToken == warmupToken else { return }
            self.warmupTask = nil
            self.warmupTaskToken = nil
        }
    }

    /// Drops a warmup that is still running and loads `model` instead.
    func restartWarmup(model: ModelChoice) {
        resetWarmupState()
        warmup(model: model)
    }

    func awaitWarmupIfNeeded() async {
        if let warmupTask {
            await warmupTask.value
        }
    }

    func markReady() {
        publishModelStatus(.ready)
    }

    func markFailed(_ message: String) {
        publishModelStatus(.failed(message))
    }

    private func resetWarmupState() {
        warmupTask?.cancel()
        warmupTask = nil
        warmupTaskToken = nil
    }

    private func publishModelStatus(_ status: ModelStatus) {
        onModelStatusChange?(status)
    }
}
