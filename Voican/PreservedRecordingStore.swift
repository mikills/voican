import Foundation

@MainActor
protocol PreservedRecordingManaging: AnyObject {
    func preserveRecordingForRetry(at audioURL: URL, reason: String) -> URL?
    func pruneRetainedRecordings()
}

@MainActor
final class PreservedRecordingStore: PreservedRecordingManaging {
    static let maxRetainedRecordings = 20
    static let maxRetentionInterval: TimeInterval = 7 * 24 * 60 * 60

    private let rootURL: URL
    private let logger: AppLogger
    private let fileManager: FileManager
    private let dateProvider: () -> Date

    init(
        rootURL: URL = AppSettings.preservedRecordingsRootURL,
        logger: AppLogger,
        fileManager: FileManager = .default,
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.rootURL = rootURL
        self.logger = logger
        self.fileManager = fileManager
        self.dateProvider = dateProvider
    }

    func preserveRecordingForRetry(at audioURL: URL, reason: String) -> URL? {
        let extensionName = audioURL.pathExtension.isEmpty ? "wav" : audioURL.pathExtension
        let preservedURL = rootURL
            .appendingPathComponent(
                "\(reason)-\(Int(dateProvider().timeIntervalSince1970))-\(UUID().uuidString)",
                isDirectory: false
            )
            .appendingPathExtension(extensionName)

        do {
            try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
            try fileManager.moveItem(at: audioURL, to: preservedURL)
            logger.event(
                .audio,
                "recording_preserved",
                metadata: [
                    "reason": reason,
                    "path": preservedURL.path,
                ]
            )
            pruneRetainedRecordings()
            return preservedURL
        } catch {
            logger.error(
                .audio,
                "recording_preserve_failed",
                metadata: ["error": error.localizedDescription]
            )
            return nil
        }
    }

    func pruneRetainedRecordings() {
        guard fileManager.fileExists(atPath: rootURL.path) else {
            return
        }

        let entries = recordingEntries()
        let expirationDate = dateProvider().addingTimeInterval(-Self.maxRetentionInterval)

        var removalURLs = entries
            .filter { $0.modifiedDate < expirationDate }
            .map(\.url)

        let retainedEntries = entries
            .filter { $0.modifiedDate >= expirationDate }
            .sorted { $0.modifiedDate > $1.modifiedDate }

        if retainedEntries.count > Self.maxRetainedRecordings {
            removalURLs.append(
                contentsOf: retainedEntries
                    .dropFirst(Self.maxRetainedRecordings)
                    .map(\.url)
            )
        }

        guard !removalURLs.isEmpty else {
            return
        }

        let uniqueRemovalURLs = Array(Set(removalURLs))
        var removedCount = 0
        for url in uniqueRemovalURLs {
            do {
                try fileManager.removeItem(at: url)
                removedCount += 1
            } catch {
                logger.error(
                    .audio,
                    "recording_prune_failed",
                    metadata: [
                        "path": url.path,
                        "error": error.localizedDescription,
                    ]
                )
            }
        }

        if removedCount > 0 {
            logger.event(
                .audio,
                "recording_prune_finish",
                metadata: ["removed": "\(removedCount)"]
            )
        }
    }

    private func recordingEntries() -> [RecordingEntry] {
        let resourceKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .creationDateKey,
            .contentModificationDateKey,
        ]

        let urls = (try? fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: Array(resourceKeys),
            options: [.skipsHiddenFiles]
        )) ?? []

        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: resourceKeys),
                  values.isRegularFile != false
            else {
                return nil
            }

            return RecordingEntry(
                url: url,
                modifiedDate: values.contentModificationDate ?? values.creationDate ?? .distantPast
            )
        }
    }
}

private struct RecordingEntry {
    let url: URL
    let modifiedDate: Date
}
