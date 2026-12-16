import Foundation
import XCTest
@testable import Voican

@MainActor
final class AppSettingsStoreTests: XCTestCase {
    func testDefaultModelDirectoryUsesStableOfflineLocation() {
        let path = AppSettings.defaultModelDirectory(for: .whisperLargeV3Turbo).path
        let appSupportFolder = AppSettings.appSupportFolderName(
            bundleIdentifier: Bundle.main.bundleIdentifier)

        XCTAssertTrue(
            path.hasSuffix(
                "/Library/Application Support/\(appSupportFolder)/models/openai_whisper-large-v3-v20240930_626MB"
            )
        )
    }

    func testDebugBuildsKeepTheirDataApartFromAnInstalledRelease() {
        XCTAssertEqual(AppSettings.appSupportFolderName(bundleIdentifier: "io.voican.Voican"), "Voican")
        XCTAssertEqual(
            AppSettings.appSupportFolderName(bundleIdentifier: "io.voican.Voican.dev"), "Voican Dev")
        XCTAssertEqual(AppSettings.appSupportFolderName(bundleIdentifier: nil), "Voican")
    }

    /// The test host is a full app launch. With the release bundle identifier it would treat an
    /// installed Voican as a duplicate of itself and terminate it.
    func testTestHostDoesNotShareTheReleaseBundleIdentifier() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "io.voican.Voican.dev")
    }

    func testModelIdentifiersSavedByEarlierVersionsStillDecode() {
        XCTAssertEqual(ModelChoice(rawValue: "whisperSmall"), .whisperSmall)
        XCTAssertEqual(ModelChoice(rawValue: "whisperLargeV3Turbo"), .whisperLargeV3Turbo)
    }

    func testEveryWhisperModelIsListedAsLiveCapable() {
        XCTAssertEqual(
            Set(ModelChoice.liveCapableModels),
            Set(ModelChoice.allCases.filter(\.supportsLiveDictation))
        )
    }

    // MARK: - Session model

    func testBatchSessionsUseTheSelectedModel() {
        var settings = AppSettings(selectedModel: .cohereNano)
        settings.insertionMode = .pasteIntoActiveApp

        XCTAssertEqual(settings.sessionModel(isAvailable: { _ in false }), .cohereNano)
    }

    func testLiveSessionsKeepASelectedWhisperModel() {
        var settings = AppSettings(selectedModel: .whisperSmall)
        settings.insertionMode = .live

        XCTAssertEqual(settings.sessionModel(isAvailable: { _ in true }), .whisperSmall)
    }

    func testLiveSessionsFallBackToTheMostAccurateWhisperModelOnDisk() {
        var settings = AppSettings(selectedModel: .cohereNano)
        settings.insertionMode = .live

        XCTAssertEqual(settings.sessionModel(isAvailable: { _ in true }), .whisperLargeV3Turbo)
        XCTAssertEqual(settings.sessionModel(isAvailable: { $0 == .whisperSmall }), .whisperSmall)
    }

    func testLiveSessionsHaveNoModelWithoutAWhisperModelOnDisk() {
        var settings = AppSettings(selectedModel: .cohereNano)
        settings.insertionMode = .live

        XCTAssertNil(settings.sessionModel(isAvailable: { $0 == .cohereNano }))
    }

    func testPersistAndReloadSettings() throws {
        let suiteName = "VoicanTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let store = AppSettingsStore(defaults: defaults)
        var settings = AppSettings()
        settings.debugLogging = true
        settings.insertionMode = .copyOnly

        try store.persist(settings)

        XCTAssertEqual(store.load(), settings)
    }

    func testPersistAndReloadSettingsRetainsAllFields() throws {
        let suiteName = "VoicanTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let store = AppSettingsStore(defaults: defaults)
        let settings = AppSettings(
            shortcut: GlobalShortcut(keyCode: 3, modifiers: [.command, .shift]),
            selectedModel: .whisperLargeV3Turbo,
            insertionMode: .copyOnly,
            preserveClipboard: true,
            autoPunctuation: false,
            debugLogging: true,
            launchAtLogin: true
        )

        try store.persist(settings)

        XCTAssertEqual(store.load(), settings)
    }

    func testLoadResetsInvalidPersistedShortcutToDefaults() throws {
        let suiteName = "VoicanTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        var settings = AppSettings()
        settings.shortcut = GlobalShortcut(keyCode: 49, modifiers: [])
        let data = try JSONEncoder().encode(settings)
        defaults.set(data, forKey: "Voican.appSettings")

        let loaded = AppSettingsStore(defaults: defaults).load()

        XCTAssertEqual(loaded.shortcut, .default)
        XCTAssertEqual(loaded.selectedModel, settings.selectedModel)
    }

    func testLoadFallsBackToDefaultsWhenStoredDataIsCorrupt() {
        let suiteName = "VoicanTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(Data([0xFF, 0x00, 0x01]), forKey: "Voican.appSettings")

        let loaded = AppSettingsStore(defaults: defaults).load()

        XCTAssertEqual(loaded, AppSettings())
        XCTAssertNil(defaults.data(forKey: "Voican.appSettings"))
    }

    func testValidModelDirectoryRequiresWhisperKitAssets() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: tempRoot.appendingPathComponent("AudioEncoder.mlmodelc", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: tempRoot.appendingPathComponent("MelSpectrogram.mlmodelc", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: tempRoot.appendingPathComponent("TextDecoder.mlmodelc", isDirectory: true),
            withIntermediateDirectories: true
        )
        FileManager.default.createFile(
            atPath: tempRoot.appendingPathComponent("config.json").path, contents: Data()
        )
        FileManager.default.createFile(
            atPath: tempRoot.appendingPathComponent("generation_config.json").path, contents: Data()
        )

        XCTAssertTrue(AppSettings.isValidModelDirectory(tempRoot, for: .whisperSmall))
        XCTAssertFalse(
            AppSettings.isValidModelDirectory(tempRoot, for: .cohereNano),
            "A Whisper folder must not pass as a Cohere model"
        )
    }

    func testValidModelDirectoryRequiresCohereAssets() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        for bundleName in ["cohere_encoder_v3.mlmodelc", "cohere_decoder_cache_external_v4.mlmodelc"] {
            try FileManager.default.createDirectory(
                at: tempRoot.appendingPathComponent(bundleName, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        XCTAssertFalse(
            AppSettings.isValidModelDirectory(tempRoot, for: .cohereNano),
            "Missing vocab.json should make the model directory invalid"
        )

        FileManager.default.createFile(
            atPath: tempRoot.appendingPathComponent("vocab.json").path, contents: Data()
        )
        XCTAssertTrue(AppSettings.isValidModelDirectory(tempRoot, for: .cohereNano))
    }

    func testValidModelDirectoryRejectsMissingRequiredAsset() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: tempRoot.appendingPathComponent("AudioEncoder.mlmodelc", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: tempRoot.appendingPathComponent("MelSpectrogram.mlmodelc", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: tempRoot.appendingPathComponent("TextDecoder.mlmodelc", isDirectory: true),
            withIntermediateDirectories: true
        )
        FileManager.default.createFile(
            atPath: tempRoot.appendingPathComponent("config.json").path, contents: Data()
        )

        XCTAssertFalse(
            AppSettings.isValidModelDirectory(tempRoot, for: .whisperSmall),
            "Missing generation_config.json should make the model directory invalid"
        )
    }

    func testPreservedRecordingStoreMovesRecordingIntoManagedFolder() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let sourceURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("wav")
        try Data(count: 2_048).write(to: sourceURL)
        defer { try? FileManager.default.removeItem(at: sourceURL) }

        let store = PreservedRecordingStore(
            rootURL: rootURL,
            logger: AppLogger(),
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_000) }
        )

        let preservedURL = store.preserveRecordingForRetry(
            at: sourceURL,
            reason: "model-unavailable"
        )

        XCTAssertNotNil(preservedURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: preservedURL?.path ?? ""),
            "The preserved recording should exist in the managed recordings directory"
        )
        XCTAssertTrue(preservedURL?.path.hasPrefix(rootURL.path) == true)
    }

    func testPreservedRecordingStorePrunesExpiredAndOverflowRecordings() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let expirationDate = now.addingTimeInterval(
            -PreservedRecordingStore.maxRetentionInterval - 60
        )

        for index in 0..<(PreservedRecordingStore.maxRetainedRecordings + 5) {
            let fileURL = rootURL
                .appendingPathComponent("recording-\(index)")
                .appendingPathExtension("wav")
            try Data(count: 16).write(to: fileURL)
            let modifiedDate = now.addingTimeInterval(TimeInterval(-index * 60))
            try FileManager.default.setAttributes(
                [.modificationDate: modifiedDate],
                ofItemAtPath: fileURL.path
            )
        }

        let expiredURL = rootURL.appendingPathComponent("expired").appendingPathExtension("wav")
        try Data(count: 16).write(to: expiredURL)
        try FileManager.default.setAttributes(
            [.modificationDate: expirationDate],
            ofItemAtPath: expiredURL.path
        )

        let store = PreservedRecordingStore(
            rootURL: rootURL,
            logger: AppLogger(),
            dateProvider: { now }
        )

        store.pruneRetainedRecordings()

        let remainingURLs = try FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        let remainingNames = Set(remainingURLs.map(\.lastPathComponent))

        XCTAssertEqual(remainingURLs.count, PreservedRecordingStore.maxRetainedRecordings)
        XCTAssertFalse(
            remainingNames.contains(expiredURL.lastPathComponent),
            "Expired preserved recordings should be removed during pruning"
        )
        XCTAssertFalse(
            remainingNames.contains("recording-24.wav"),
            "The oldest overflow recordings should be removed once the retention cap is exceeded"
        )
        XCTAssertTrue(
            remainingNames.contains("recording-0.wav"),
            "The newest preserved recordings should be retained"
        )
    }
}
