import Foundation
import os.log

struct AppSettings: Codable, Equatable, Sendable {
    var shortcut: GlobalShortcut = .default
    var selectedModel: ModelChoice = .cohereNano
    var insertionMode: InsertionMode = .pasteIntoActiveApp
    var preserveClipboard: Bool = false
    var autoPunctuation: Bool = true
    var debugLogging: Bool = false
    var launchAtLogin: Bool = false

    static var appSupportRootURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(
                appSupportFolderName(bundleIdentifier: Bundle.main.bundleIdentifier),
                isDirectory: true
            )
    }

    /// Debug builds run as `io.voican.Voican.dev` and keep their models and recordings apart
    /// from an installed release build, so a dev or test run never touches its data.
    static func appSupportFolderName(bundleIdentifier: String?) -> String {
        bundleIdentifier?.hasSuffix(".dev") == true ? "Voican Dev" : "Voican"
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

    static func isValidModelDirectory(_ url: URL, for model: ModelChoice) -> Bool {
        let fm = FileManager.default

        for name in model.requiredFiles {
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

    /// Resolves the directory that should be passed to the model's engine.
    ///
    /// Priority:
    /// 1. Bundle Resources (`Voican.app/Contents/Resources/models/…`) — present
    ///    in the model-bundled DMG build produced by the `package` CI job.
    /// 2. Application Support (`~/Library/Application Support/Voican/models/…`)
    ///    — populated by the in-app download flow.
    static func resolvedModelDirectory(for model: ModelChoice) -> URL {
        if let bundled = bundledModelDirectory(for: model), isValidModelDirectory(bundled, for: model) {
            return bundled
        }
        return defaultModelDirectory(for: model)
    }

    /// The model a dictation session runs on. Live mode streams through Whisper, so when the
    /// selected model cannot stream it falls back to the most accurate Whisper model on disk.
    /// Returns `nil` when live mode has no Whisper model to use.
    func sessionModel(isAvailable: (ModelChoice) -> Bool) -> ModelChoice? {
        guard insertionMode == .live, !selectedModel.supportsLiveDictation else {
            return selectedModel
        }
        return ModelChoice.liveCapableModels.first(where: isAvailable)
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
