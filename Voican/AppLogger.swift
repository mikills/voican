import Foundation
import OSLog

enum LogCategory: String, CaseIterable, Sendable {
    case app
    case audio
    case transcription
    case insertion
    case permissions
}

// Logging is called from both main-actor UI code and background task completions.
// The logger caches category instances and guards debug transcript inclusion behind a lock.
final class AppLogger: @unchecked Sendable {
    private static let subsystem = "io.voican.Voican"
    private let lock = NSLock()
    private let loggers: [LogCategory: Logger]
    private var debugLoggingEnabled: Bool

    init(debugLoggingEnabled: Bool = false) {
        self.debugLoggingEnabled = debugLoggingEnabled
        self.loggers = Dictionary(uniqueKeysWithValues: LogCategory.allCases.map {
            ($0, Logger(subsystem: Self.subsystem, category: $0.rawValue))
        })
    }

    func setDebugLoggingEnabled(_ enabled: Bool) {
        lock.lock()
        debugLoggingEnabled = enabled
        lock.unlock()
    }

    func event(
        _ category: LogCategory,
        _ name: String,
        metadata: [String: String] = [:],
        transcript: String? = nil
    ) {
        let logger = logger(for: category)
        let message = renderPublicMessage(name: name, metadata: metadata)
        if let transcript, shouldIncludeTranscript() {
            logger.notice("\(message, privacy: .public) transcript=\(transcript, privacy: .private)")
        } else {
            logger.notice("\(message, privacy: .public)")
        }
    }

    func debug(
        _ category: LogCategory,
        _ name: String,
        metadata: [String: String] = [:],
        transcript: String? = nil
    ) {
        let logger = logger(for: category)
        let message = renderPublicMessage(name: name, metadata: metadata)
        if let transcript, shouldIncludeTranscript() {
            logger.debug("\(message, privacy: .public) transcript=\(transcript, privacy: .private)")
        } else {
            logger.debug("\(message, privacy: .public)")
        }
    }

    func error(
        _ category: LogCategory,
        _ name: String,
        metadata: [String: String] = [:],
        transcript: String? = nil
    ) {
        let logger = logger(for: category)
        let message = renderPublicMessage(name: name, metadata: metadata)
        if let transcript, shouldIncludeTranscript() {
            logger.error("\(message, privacy: .public) transcript=\(transcript, privacy: .private)")
        } else {
            logger.error("\(message, privacy: .public)")
        }
    }

    private func logger(for category: LogCategory) -> Logger {
        loggers[category] ?? Logger(subsystem: Self.subsystem, category: category.rawValue)
    }

    private func renderPublicMessage(name: String, metadata: [String: String]) -> String {
        var parts = ["event=\(name)"]
        for key in metadata.keys.sorted() {
            parts.append("\(key)=\(metadata[key] ?? "")")
        }
        return parts.joined(separator: " ")
    }

    private func shouldIncludeTranscript() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return debugLoggingEnabled
    }
}
