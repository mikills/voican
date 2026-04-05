import Foundation
import os.log

struct AppSettings: Codable, Equatable, Sendable {
    var shortcut: GlobalShortcut = .default
    var selectedModel: ModelChoice = .whisperSmall
    var insertionMode: InsertionMode = .pasteIntoActiveApp
    var preserveClipboard: Bool = false
    var autoPunctuation: Bool = true
    var debugLogging: Bool = false
    var launchAtLogin: Bool = false

    static var appSupportRootURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Voican", isDirectory: true)
    }

    static var defaultModelsRootURL: URL {
        appSupportRootURL.appendingPathComponent("models", isDirectory: true)
    }

    static var preservedRecordingsRootURL: URL {
        appSupportRootURL.appendingPathComponent("preserved-recordings", isDirectory: true)
    }

    static var modelDownloadCacheURL: URL {
        appSupportRootURL.appendingPathComponent("model-download-cache", isDirectory: true)
    }

    static func defaultModelDirectory(for model: ModelChoice) -> URL {
        defaultModelsRootURL.appendingPathComponent(model.localStorageFolderName, isDirectory: true)
    }

    static func bundledModelDirectory(for model: ModelChoice) -> URL? {
        guard let bundledFolderName = model.bundledFolderName else {
            return nil
        }
        return Bundle.main.resourceURL?
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent(bundledFolderName, isDirectory: true)
    }

    static func isValidModelDirectory(_ url: URL) -> Bool {
        let fm = FileManager.default
        let requiredFiles = [
            "AudioEncoder.mlmodelc",
            "MelSpectrogram.mlmodelc",
            "TextDecoder.mlmodelc",
            "config.json",
            "generation_config.json",
        ]

        for name in requiredFiles {
            let path = url.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: path.path, isDirectory: &isDirectory) else {
                return false
            }

            if name.hasSuffix(".mlmodelc"), !isDirectory.boolValue {
                return false
            }
        }

        return true
    }

    /// Resolves the directory that should be passed to WhisperKit.
    ///
    /// Priority:
    /// 1. Bundle Resources (`Voican.app/Contents/Resources/models/…`) — present
    ///    in the model-bundled DMG build produced by the `package` CI job.
    /// 2. Application Support (`~/Library/Application Support/Voican/models/…`)
    ///    — populated by the in-app download flow.
    static func resolvedModelDirectory(for model: ModelChoice) -> URL {
        if let bundled = bundledModelDirectory(for: model), isValidModelDirectory(bundled) {
            return bundled
        }
        return defaultModelDirectory(for: model)
    }

    func validated() -> AppSettings {
        guard !shortcut.modifiers.isEmpty else {
            return AppSettings()
        }
        return self
    }
}

final class AppSettingsStore {
    private let defaults: UserDefaults
    private let storageKey = "Voican.appSettings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AppSettings {
        guard let data = defaults.data(forKey: storageKey) else {
            return AppSettings()
        }

        do {
            return try JSONDecoder().decode(AppSettings.self, from: data).validated()
        } catch {
            os_log(
                .error, "Voican: settings decode failed, resetting to defaults: %{public}@",
                "\(error)")
            defaults.removeObject(forKey: storageKey)
            return AppSettings()
        }
    }

    func persist(_ settings: AppSettings) throws {
        do {
            let data = try JSONEncoder().encode(settings)
            defaults.set(data, forKey: storageKey)
        } catch {
            throw AppFailure.settingsPersistenceFailed(FailureDetails(error.localizedDescription))
        }
    }
}
