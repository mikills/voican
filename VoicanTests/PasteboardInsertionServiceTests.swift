import ApplicationServices
import XCTest
@testable import Voican

@MainActor
final class PasteboardInsertionServiceTests: XCTestCase {
    func testPasteIntoActiveAppPostsSingleCommandVSequence() async throws {
        let permissionController = PastePermissionController()
        permissionController.accessibilityStatusValue = .granted
        let keyboardEventPoster = KeyboardEventPosterSpy()
        let pasteboard = PasteboardSpy()
        let activator = FrontmostApplicationActivatorSpy()
        let sleeper = SleeperSpy()
        let service = PasteboardInsertionService(
            permissionController: permissionController,
            keyboardEventPoster: keyboardEventPoster,
            pasteboard: pasteboard,
            frontmostApplicationActivator: activator,
            sleeper: sleeper
        )
        var settings = AppSettings()
        settings.insertionMode = .pasteIntoActiveApp
        settings.preserveClipboard = false

        try await service.insert(text: "hello", settings: settings)

        XCTAssertEqual(
            keyboardEventPoster.events,
            [
                SyntheticKeyEvent(keyCode: 9, keyDown: true, flags: .maskCommand),
                SyntheticKeyEvent(keyCode: 9, keyDown: false, flags: []),
            ]
        )
        XCTAssertEqual(activator.prepareCallCount, 1)
        XCTAssertEqual(sleeper.durations, [.milliseconds(50)])
    }

    func testCopyOnlyDoesNotPostSyntheticPasteEvents() async throws {
        let permissionController = PastePermissionController()
        let keyboardEventPoster = KeyboardEventPosterSpy()
        let pasteboard = PasteboardSpy()
        let activator = FrontmostApplicationActivatorSpy()
        let service = PasteboardInsertionService(
            permissionController: permissionController,
            keyboardEventPoster: keyboardEventPoster,
            pasteboard: pasteboard,
            frontmostApplicationActivator: activator,
            sleeper: SleeperSpy()
        )
        var settings = AppSettings()
        settings.insertionMode = .copyOnly

        try await service.insert(text: "hello", settings: settings)

        XCTAssertTrue(keyboardEventPoster.events.isEmpty)
        XCTAssertEqual(activator.prepareCallCount, 0)
    }

    func testClipboardRestoreRestoresSnapshotWhenClipboardDidNotChange() async throws {
        let permissionController = PastePermissionController()
        permissionController.accessibilityStatusValue = .granted
        let keyboardEventPoster = KeyboardEventPosterSpy()
        let pasteboard = PasteboardSpy()
        let sleeper = SleeperSpy()
        pasteboard.loadString("before")
        let service = PasteboardInsertionService(
            permissionController: permissionController,
            keyboardEventPoster: keyboardEventPoster,
            pasteboard: pasteboard,
            frontmostApplicationActivator: FrontmostApplicationActivatorSpy(),
            sleeper: sleeper
        )
        var settings = AppSettings()
        settings.insertionMode = .pasteIntoActiveApp
        settings.preserveClipboard = true

        try await service.insert(text: "hello", settings: settings)

        XCTAssertEqual(pasteboard.string(forType: .string), "before")
        XCTAssertEqual(sleeper.durations, [.milliseconds(50), .milliseconds(350)])
    }

    func testClipboardRestoreDoesNotOverwriteNewClipboardContents() async throws {
        let permissionController = PastePermissionController()
        permissionController.accessibilityStatusValue = .granted
        let keyboardEventPoster = KeyboardEventPosterSpy()
        let pasteboard = PasteboardSpy()
        let sleeper = RestoreMutatingSleeperSpy(pasteboard: pasteboard)
        pasteboard.loadString("before")
        let service = PasteboardInsertionService(
            permissionController: permissionController,
            keyboardEventPoster: keyboardEventPoster,
            pasteboard: pasteboard,
            frontmostApplicationActivator: FrontmostApplicationActivatorSpy(),
            sleeper: sleeper
        )
        var settings = AppSettings()
        settings.insertionMode = .pasteIntoActiveApp
        settings.preserveClipboard = true

        try await service.insert(text: "hello", settings: settings)

        XCTAssertEqual(pasteboard.string(forType: .string), "user copied something else")
    }

    func testPasteIntoActiveAppWithoutClipboardPreservationSkipsRestoreStage() async throws {
        let permissionController = PastePermissionController()
        permissionController.accessibilityStatusValue = .granted
        let keyboardEventPoster = KeyboardEventPosterSpy()
        let pasteboard = PasteboardSpy()
        let sleeper = SleeperSpy()
        let service = PasteboardInsertionService(
            permissionController: permissionController,
            keyboardEventPoster: keyboardEventPoster,
            pasteboard: pasteboard,
            frontmostApplicationActivator: FrontmostApplicationActivatorSpy(),
            sleeper: sleeper
        )
        var settings = AppSettings()
        settings.insertionMode = .pasteIntoActiveApp
        settings.preserveClipboard = false

        try await service.insert(text: "hello", settings: settings)

        XCTAssertEqual(sleeper.durations, [.milliseconds(50)])
        XCTAssertEqual(pasteboard.string(forType: .string), "hello")
    }

    func testPasteIntoActiveAppThrowsWhenAccessibilityPermissionIsDenied() async {
        let permissionController = PastePermissionController()
        permissionController.accessibilityStatusValue = .denied
        let keyboardEventPoster = KeyboardEventPosterSpy()
        let activator = FrontmostApplicationActivatorSpy()
        let service = PasteboardInsertionService(
            permissionController: permissionController,
            keyboardEventPoster: keyboardEventPoster,
            pasteboard: PasteboardSpy(),
            frontmostApplicationActivator: activator,
            sleeper: SleeperSpy()
        )
        var settings = AppSettings()
        settings.insertionMode = .pasteIntoActiveApp

        await XCTAssertThrowsErrorAsync(try await service.insert(text: "hello", settings: settings)) {
            XCTAssertEqual($0 as? AppFailure, .accessibilityDenied)
        }

        XCTAssertTrue(keyboardEventPoster.events.isEmpty)
        XCTAssertEqual(activator.prepareCallCount, 0)
    }

    func testLiveModeTypesWithoutTouchingClipboard() async throws {
        let permissionController = PastePermissionController()
        permissionController.accessibilityStatusValue = .granted
        let keyboardEventPoster = KeyboardEventPosterSpy()
        let pasteboard = PasteboardSpy()
        pasteboard.loadString("before")
        let activator = FrontmostApplicationActivatorSpy()
        let sleeper = SleeperSpy()
        let service = PasteboardInsertionService(
            permissionController: permissionController,
            keyboardEventPoster: keyboardEventPoster,
            pasteboard: pasteboard,
            frontmostApplicationActivator: activator,
            sleeper: sleeper
        )
        var settings = AppSettings()
        settings.insertionMode = .live

        let initialChangeCount = pasteboard.changeCount
        try await service.insert(text: "hello", settings: settings)

        XCTAssertEqual(keyboardEventPoster.textEvents, ["hello"])
        XCTAssertTrue(keyboardEventPoster.events.isEmpty)
        XCTAssertEqual(pasteboard.string(forType: .string), "before")
        XCTAssertEqual(pasteboard.changeCount, initialChangeCount)
        XCTAssertEqual(activator.prepareCallCount, 1)
        XCTAssertEqual(sleeper.durations, [.milliseconds(50)])
    }

    func testLiveModeThrowsWhenAccessibilityPermissionIsDenied() async {
        let permissionController = PastePermissionController()
        permissionController.accessibilityStatusValue = .denied
        let keyboardEventPoster = KeyboardEventPosterSpy()
        let pasteboard = PasteboardSpy()
        let activator = FrontmostApplicationActivatorSpy()
        let service = PasteboardInsertionService(
            permissionController: permissionController,
            keyboardEventPoster: keyboardEventPoster,
            pasteboard: pasteboard,
            frontmostApplicationActivator: activator,
            sleeper: SleeperSpy()
        )
        var settings = AppSettings()
        settings.insertionMode = .live

        await XCTAssertThrowsErrorAsync(try await service.insert(text: "hello", settings: settings)) {
            XCTAssertEqual($0 as? AppFailure, .accessibilityDenied)
        }

        XCTAssertTrue(keyboardEventPoster.textEvents.isEmpty)
        XCTAssertEqual(activator.prepareCallCount, 0)
    }
}

@MainActor
private func XCTAssertThrowsErrorAsync(
    _ expression: @autoclosure () async throws -> Void,
    _ handler: (Error) -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await expression()
        XCTFail("Expected expression to throw.", file: file, line: line)
    } catch {
        handler(error)
    }
}

private final class PastePermissionController: PermissionControlling {
    var accessibilityStatusValue: PermissionStatus = .granted

    func microphoneStatus() -> PermissionStatus {
        .granted
    }

    func requestMicrophoneAccess() async -> PermissionStatus {
        .granted
    }

    func accessibilityStatus(prompt: Bool) -> PermissionStatus {
        accessibilityStatusValue
    }

    func openSystemSettings(_ pane: SystemSettingsPane) {}
}

private struct SyntheticKeyEvent: Equatable {
    let keyCode: CGKeyCode
    let keyDown: Bool
    let flags: CGEventFlags
}

private final class KeyboardEventPosterSpy: KeyboardEventPosting {
    private(set) var events: [SyntheticKeyEvent] = []
    private(set) var textEvents: [String] = []

    func postKeyEvent(keyCode: CGKeyCode, keyDown: Bool, flags: CGEventFlags) throws {
        events.append(SyntheticKeyEvent(keyCode: keyCode, keyDown: keyDown, flags: flags))
    }

    func postText(_ text: String) throws {
        textEvents.append(text)
    }
}

@MainActor
private final class FrontmostApplicationActivatorSpy: FrontmostApplicationActivating {
    private(set) var prepareCallCount = 0

    func preparePasteTargetIfNeeded() {
        prepareCallCount += 1
    }
}

@MainActor
private final class SleeperSpy: TaskSleeping {
    private(set) var durations: [Duration] = []

    func sleep(for duration: Duration) async throws {
        durations.append(duration)
    }
}

@MainActor
private final class RestoreMutatingSleeperSpy: TaskSleeping {
    private let pasteboard: PasteboardSpy
    private(set) var durations: [Duration] = []
    private var callCount = 0

    init(pasteboard: PasteboardSpy) {
        self.pasteboard = pasteboard
    }

    func sleep(for duration: Duration) async throws {
        durations.append(duration)
        callCount += 1
        if callCount == 2 {
            pasteboard.loadString("user copied something else")
        }
    }
}

@MainActor
private final class PasteboardSpy: PasteboardControlling {
    private(set) var changeCount = 0
    private var items: [NSPasteboardItem] = []

    var pasteboardItems: [NSPasteboardItem]? {
        items
    }

    func clearContents() {
        items.removeAll()
        changeCount += 1
    }

    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        let item = NSPasteboardItem()
        guard item.setString(string, forType: type) else {
            return false
        }
        items = [item]
        changeCount += 1
        return true
    }

    func string(forType type: NSPasteboard.PasteboardType) -> String? {
        items.first?.string(forType: type)
    }

    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
        let castItems = objects.compactMap { $0 as? NSPasteboardItem }
        guard castItems.count == objects.count else {
            return false
        }
        items = castItems
        changeCount += 1
        return true
    }

    func loadString(_ value: String) {
        clearContents()
        _ = setString(value, forType: .string)
    }
}
