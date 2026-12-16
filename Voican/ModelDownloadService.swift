import Foundation
import WhisperKit

typealias ModelDownloadProgressHandler = @Sendable (Double?) -> Void

@MainActor
protocol ModelDownloadManaging: AnyObject {
    func isModelAvailable(_ model: ModelChoice) -> Bool
    func download(_ model: ModelChoice, progressHandler: ModelDownloadProgressHandler?) async throws
    func cancel()
}

enum ModelDownloadStatus: Equatable {
    case notDownloaded
    case downloading(progress: Double?)
    case downloaded
    case failed(String)

    var progressFraction: Double? {
        switch self {
        case .downloading(let progress):
            return progress
        case .notDownloaded, .downloaded, .failed:
            return nil
        }
    }

    var description: String {
        switch self {
        case .notDownloaded:
            return "Not downloaded"
        case .downloading(let progress):
            if let progress {
                return "Downloading… \(Int((progress * 100).rounded()))%"
            }
            return "Downloading…"
        case .downloaded:
            return "Downloaded"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }
}

@MainActor
final class ModelDownloadService: ModelDownloadManaging {
    private let logger: AppLogger
    private var activeTask: Task<Void, Error>?
    private var activeCacheRoot: URL?
    private var activeStagingDirectory: URL?

    init(logger: AppLogger) {
        self.logger = logger
    }

    func isModelAvailable(_ model: ModelChoice) -> Bool {
        AppSettings.isValidModelDirectory(AppSettings.resolvedModelDirectory(for: model), for: model)
    }

    func download(_ model: ModelChoice, progressHandler: ModelDownloadProgressHandler? = nil) async throws {
        let modelDir = AppSettings.defaultModelDirectory(for: model)
        let cacheRoot = AppSettings.modelDownloadCacheURL.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        let stagingDirectory = AppSettings.defaultModelsRootURL.appendingPathComponent(
            ".\(model.localStorageFolderName).partial-\(UUID().uuidString)",
            isDirectory: true
        )
        let progressCallback = Self.makeProgressCallback(progressHandler)
        logger.event(.app, "model_download_start", metadata: ["model": model.rawValue])

        activeCacheRoot = cacheRoot
        activeStagingDirectory = stagingDirectory

        let task = Task {
            let fm = FileManager.default
            try fm.createDirectory(
                at: AppSettings.defaultModelsRootURL,
                withIntermediateDirectories: true
            )
            try fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
            try? fm.removeItem(at: stagingDirectory)

            let downloadedURL: URL
            switch model.engine {
            case .whisperKit:
                downloadedURL = try await WhisperKit.download(
                    variant: model.localStorageFolderName,
                    downloadBase: cacheRoot,
                    useBackgroundSession: false,
                    progressCallback: progressCallback
                )
            case .cohere:
                downloadedURL = try await CohereNanoModelDownloader.download(
                    model,
                    into: cacheRoot,
                    progressHandler: progressHandler
                )
            }

            try Task.checkCancellation()
            try Self.installModel(
                from: downloadedURL,
                stagingAt: stagingDirectory,
                finalDestination: modelDir
            )
            try? fm.removeItem(at: cacheRoot)
        }

        activeTask = task
        defer {
            activeTask = nil
            activeCacheRoot = nil
            activeStagingDirectory = nil
        }

        do {
            try await task.value
        } catch is CancellationError {
            cleanupPartialDownload()
            throw CancellationError()
        } catch {
            cleanupPartialDownload()
            // A cancelled URLSession transfer surfaces as a URL error, not a CancellationError.
            if task.isCancelled {
                throw CancellationError()
            }
            throw AppFailure.modelDownloadFailed(FailureDetails(error.localizedDescription))
        }

        logger.event(.app, "model_download_finish", metadata: ["model": model.rawValue])
    }

    func cancel() {
        activeTask?.cancel()
        cleanupPartialDownload()
        activeTask = nil
        activeCacheRoot = nil
        activeStagingDirectory = nil
    }

    private func cleanupPartialDownload() {
        let fm = FileManager.default
        if let activeCacheRoot {
            try? fm.removeItem(at: activeCacheRoot)
        }
        if let activeStagingDirectory {
            try? fm.removeItem(at: activeStagingDirectory)
        }
    }

    private static func installModel(
        from source: URL,
        stagingAt stagingDirectory: URL,
        finalDestination destination: URL
    ) throws {
        let fm = FileManager.default
        let parent = destination.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        try? fm.removeItem(at: stagingDirectory)
        do {
            try fm.moveItem(at: source, to: stagingDirectory)
        } catch {
            try fm.copyItem(at: source, to: stagingDirectory)
        }

        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }

        try fm.moveItem(at: stagingDirectory, to: destination)
    }

    nonisolated private static func makeProgressCallback(
        _ progressHandler: ModelDownloadProgressHandler?
    ) -> (@Sendable (Progress) -> Void)? {
        guard let progressHandler else {
            return nil
        }

        return { progress in
            let fraction = progress.totalUnitCount > 0 ? progress.fractionCompleted : nil
            progressHandler(fraction)
        }
    }
}
