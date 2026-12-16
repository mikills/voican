import AppKit
import XCTest

@testable import Voican

@MainActor
final class LiveDictationTestHarness {
    let streamFactory = FakeLiveStreamTranscriberFactory()
    let inserterHub = FakeLiveInserterHub()
    let pasteboard = PasteboardHarness()
    let permissionController = PastePermissionControllerStub()
    let frontmostProvider = FrontmostAppProviderStub()
    let logger = AppLogger()

    var settings: AppSettings = {
        var settings = AppSettings()
        settings.insertionMode = .live
        return settings
    }()

    init() {
        permissionController.accessibilityStatusValue = .granted
    }

    func makeService() -> LiveDictationService {
        LiveDictationService(
            streamTranscriberFactory: streamFactory,
            inserterBuilder: { [inserterHub] target in
                inserterHub.makeInserter(target: target)
            },
            pasteboard: pasteboard,
            permissionController: permissionController,
            frontmostApplicationProvider: { [frontmostProvider] in
                frontmostProvider.next.map { LiveDictationTarget(bundleIdentifier: $0.bundleIdentifier) }
            },
            settingsProvider: { [weak self] in self?.settings ?? AppSettings() },
            logger: logger
        )
    }

    func simulateConfirmedSegments(_ segments: [ConfirmedSegmentSnapshot]) async {
        guard let handler = streamFactory.lastHandler else {
            XCTFail("No confirmed-segments handler was captured by the stream factory.")
            return
        }
        handler(segments)
    }

    func waitForInsertCount(
        _ expectedCount: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        await waitUntilLiveCondition(file: file, line: line) {
            self.inserterHub.totalInsertCount == expectedCount
        }
    }
}

@MainActor
func waitUntilLiveCondition(
    timeout: Duration = .seconds(1),
    interval: Duration = .milliseconds(10),
    file: StaticString = #filePath,
    line: UInt = #line,
    _ predicate: @escaping @MainActor () -> Bool
) async {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while !predicate() {
        if clock.now >= deadline {
            XCTFail("Condition was not satisfied before timeout.", file: file, line: line)
            return
        }
        try? await Task.sleep(for: interval)
    }
}

@MainActor
final class FakeLiveStreamTranscriberFactory: LiveStreamTranscriberFactoryProviding {
    nonisolated(unsafe) var lastHandler: LiveConfirmedSegmentsHandler?
    nonisolated(unsafe) var lastAudioLevelHandler: LiveAudioLevelHandler?
    nonisolated(unsafe) var lastTranscriber: FakeLiveStreamTranscriber?
    nonisolated(unsafe) var requestedModels: [ModelChoice] = []
    nonisolated(unsafe) var didStart = false
    nonisolated(unsafe) var didStop = false
    nonisolated(unsafe) var makeError: Error?
    nonisolated(unsafe) var streamError: Error?
    nonisolated(unsafe) var prepareError: Error?
    nonisolated(unsafe) var segmentsOnStop: [ConfirmedSegmentSnapshot] = []

    nonisolated func makeLiveStreamTranscriber(
        model: ModelChoice,
        onConfirmedSegments: @escaping LiveConfirmedSegmentsHandler,
        onAudioLevel: @escaping LiveAudioLevelHandler
    ) async throws -> any LiveStreamTranscribing {
        requestedModels.append(model)
        if let makeError {
            throw makeError
        }
        lastHandler = onConfirmedSegments
        lastAudioLevelHandler = onAudioLevel
        let transcriber = FakeLiveStreamTranscriber(onStart: { [weak self] in
            self?.didStart = true
        }, onStop: { [weak self] in
            self?.didStop = true
            guard let self, !self.segmentsOnStop.isEmpty else { return }
            self.lastHandler?(self.segmentsOnStop)
        })
        transcriber.errorDuringStream = streamError
        transcriber.prepareError = prepareError
        lastTranscriber = transcriber
        return transcriber
    }
}

final class FakeLiveStreamTranscriber: LiveStreamTranscribing, @unchecked Sendable {
    private let onStart: @Sendable () -> Void
    private let onStop: @Sendable () -> Void
    var errorDuringStream: Error?
    var prepareError: Error?

    init(
        onStart: @escaping @Sendable () -> Void,
        onStop: @escaping @Sendable () -> Void
    ) {
        self.onStart = onStart
        self.onStop = onStop
    }

    func prepare() async throws {
        if let prepareError {
            throw prepareError
        }
    }

    func start() async throws {
        onStart()
        if let errorDuringStream {
            throw errorDuringStream
        }
    }

    func stop() async {
        onStop()
    }
}

@MainActor
final class FakeLiveInserterHub {
    private(set) var allInsertedTexts: [String] = []
    private(set) var allInsertedSettings: [AppSettings] = []
    private(set) var pinnedTargetTokens: [String?] = []
    var failNextInsertWith: Error?
    private(set) var failureReported = false

    var totalInsertCount: Int { allInsertedTexts.count }
    var firstInsertedSettings: AppSettings? { allInsertedSettings.first }

    func makeInserter(target: LiveDictationTarget?) -> any TextInserting {
        pinnedTargetTokens.append(target?.bundleIdentifier)
        return BoundInserter(hub: self)
    }

    fileprivate func record(text: String, settings: AppSettings) throws {
        allInsertedTexts.append(text)
        allInsertedSettings.append(settings)
        if let failNextInsertWith {
            failureReported = true
            self.failNextInsertWith = nil
            throw failNextInsertWith
        }
    }
}

@MainActor
private final class BoundInserter: TextInserting {
    unowned let hub: FakeLiveInserterHub

    init(hub: FakeLiveInserterHub) {
        self.hub = hub
    }

    func insert(text: String, settings: AppSettings) async throws {
        try hub.record(text: text, settings: settings)
    }

    func cancel() async {}
}

@MainActor
final class PasteboardHarness: PasteboardControlling {
    private(set) var changeCount = 0
    private var items: [NSPasteboardItem] = []

    var pasteboardItems: [NSPasteboardItem]? { items }

    func clearContents() {
        items.removeAll()
        changeCount += 1
    }

    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        let item = NSPasteboardItem()
        guard item.setString(string, forType: type) else { return false }
        items = [item]
        changeCount += 1
        return true
    }

    func string(forType type: NSPasteboard.PasteboardType) -> String? {
        items.first?.string(forType: type)
    }

    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
        let casted = objects.compactMap { $0 as? NSPasteboardItem }
        guard casted.count == objects.count else { return false }
        items = casted
        changeCount += 1
        return true
    }

    func loadString(_ value: String) {
        clearContents()
        _ = setString(value, forType: .string)
    }
}

@MainActor
final class PastePermissionControllerStub: PermissionControlling {
    var microphoneStatusValue: PermissionStatus = .granted
    var accessibilityStatusValue: PermissionStatus = .granted

    func microphoneStatus() -> PermissionStatus {
        microphoneStatusValue
    }

    func requestMicrophoneAccess() async -> PermissionStatus {
        microphoneStatusValue
    }

    func accessibilityStatus(prompt: Bool) -> PermissionStatus {
        accessibilityStatusValue
    }

    func openSystemSettings(_ pane: SystemSettingsPane) {}
}

@MainActor
final class FrontmostAppProviderStub {
    var next: FakeRunningApplicationToken?
}

@MainActor
final class FakeLiveDictationService: LiveDictating {
    var onAudioLevel: ((Float) -> Void)?
    var onTranscriptAppended: ((String) -> Void)?
    var onMidSessionFailure: ((AppFailure) -> Void)?

    private(set) var startedModels: [ModelChoice] = []
    var startCallCount: Int { startedModels.count }
    private(set) var stopCallCount = 0
    private(set) var cancelCallCount = 0
    var startResult: Result<Void, Error> = .success(())

    func start(model: ModelChoice) async throws {
        startedModels.append(model)
        try startResult.get()
    }

    func stop() async {
        stopCallCount += 1
    }

    func cancel() async {
        cancelCallCount += 1
    }
}

@MainActor
struct FakeRunningApplicationToken: Equatable {
    let bundleIdentifier: String
}
