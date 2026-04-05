import Foundation

@MainActor
final class ModelDownloadCoordinator {
    var onStatusChange: ((ModelChoice, ModelDownloadStatus) -> Void)?

    private let service: any ModelDownloadManaging
    private var statuses = Dictionary(
        uniqueKeysWithValues: ModelChoice.allCases.map { ($0, ModelDownloadStatus.notDownloaded) }
    )
    private var activeTask: Task<Void, Never>?
    private var activeDownloadToken: UUID?
    private var downloadingModel: ModelChoice?

    init(service: any ModelDownloadManaging) {
        self.service = service
    }

    func status(for model: ModelChoice) -> ModelDownloadStatus {
        statuses[model] ?? .notDownloaded
    }

    func isModelAvailable(_ model: ModelChoice) -> Bool {
        service.isModelAvailable(model)
    }

    func refreshStatuses() {
        for model in ModelChoice.allCases {
            if service.isModelAvailable(model) {
                setStatus(.downloaded, for: model)
            } else if downloadingModel == model, case .downloading(_) = status(for: model) {
                continue
            } else {
                setStatus(.notDownloaded, for: model)
            }
        }
    }

    func download(_ model: ModelChoice) {
        guard activeTask == nil else { return }

        let downloadToken = UUID()
        activeDownloadToken = downloadToken
        downloadingModel = model
        setStatus(.downloading(progress: nil), for: model)

        activeTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.activeDownloadToken == downloadToken {
                    self.activeTask = nil
                    self.downloadingModel = nil
                    self.activeDownloadToken = nil
                }
            }

            do {
                try await self.service.download(model) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.activeDownloadToken == downloadToken else { return }
                        self.setStatus(.downloading(progress: progress), for: model)
                    }
                }
                guard self.activeDownloadToken == downloadToken else { return }
                self.setStatus(.downloaded, for: model)
            } catch is CancellationError {
            } catch {
                guard self.activeDownloadToken == downloadToken else { return }
                self.setStatus(.failed(error.localizedDescription), for: model)
            }
        }
    }

    func cancel(_ model: ModelChoice) {
        activeDownloadToken = nil
        service.cancel()
        activeTask?.cancel()
        activeTask = nil
        downloadingModel = nil
        setStatus(.notDownloaded, for: model)
    }

    private func setStatus(_ status: ModelDownloadStatus, for model: ModelChoice) {
        statuses[model] = status
        onStatusChange?(model, status)
    }
}
