import AppKit
import ApplicationServices
import Foundation

@MainActor
protocol TextInserting {
    func insert(text: String, settings: AppSettings) async throws
    func cancel() async
}

@MainActor
protocol TaskSleeping {
    func sleep(for duration: Duration) async throws
}

protocol KeyboardEventPosting {
    func postKeyEvent(keyCode: CGKeyCode, keyDown: Bool, flags: CGEventFlags) throws
    func postText(_ text: String) throws
}

@MainActor
protocol FrontmostApplicationActivating {
    func preparePasteTargetIfNeeded()
}

@MainActor
protocol PasteboardControlling: AnyObject {
    var changeCount: Int { get }
    var pasteboardItems: [NSPasteboardItem]? { get }
    func clearContents()
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool
    func string(forType type: NSPasteboard.PasteboardType) -> String?
    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool
}

struct SystemKeyboardEventPoster: KeyboardEventPosting {
    func postKeyEvent(keyCode: CGKeyCode, keyDown: Bool, flags: CGEventFlags) throws {
        guard let source = CGEventSource(stateID: .combinedSessionState),
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown)
        else {
            throw AppFailure.insertionFailed(FailureDetails("Voican could not create synthetic keyboard events."))
        }

        event.flags = flags
        event.post(tap: .cgSessionEventTap)
    }

    func postText(_ text: String) throws {
        guard let source = CGEventSource(stateID: .combinedSessionState),
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        else {
            throw AppFailure.insertionFailed(FailureDetails("Voican could not create synthetic text events."))
        }

        keyDown.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        keyUp.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
    }
}

struct TaskSleeper: TaskSleeping {
    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

@MainActor
struct FrontmostApplicationActivator: FrontmostApplicationActivating {
    func preparePasteTargetIfNeeded() {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
            frontApp != NSRunningApplication.current
        else {
            return
        }

        frontApp.activate()
    }
}

@MainActor
final class SystemPasteboard: PasteboardControlling {
    private let pasteboard: NSPasteboard

    init(_ pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    var changeCount: Int {
        pasteboard.changeCount
    }

    var pasteboardItems: [NSPasteboardItem]? {
        pasteboard.pasteboardItems
    }

    func clearContents() {
        pasteboard.clearContents()
    }

    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        pasteboard.setString(string, forType: type)
    }

    func string(forType type: NSPasteboard.PasteboardType) -> String? {
        pasteboard.string(forType: type)
    }

    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
        pasteboard.writeObjects(objects)
    }
}

@MainActor
final class PasteboardInsertionService: TextInserting {
    private let permissionController: any PermissionControlling
    private let keyboardEventPoster: any KeyboardEventPosting
    private let pasteboard: any PasteboardControlling
    private let frontmostApplicationActivator: any FrontmostApplicationActivating
    private let sleeper: any TaskSleeping

    init(
        permissionController: any PermissionControlling,
        keyboardEventPoster: any KeyboardEventPosting,
        pasteboard: any PasteboardControlling,
        frontmostApplicationActivator: any FrontmostApplicationActivating,
        sleeper: any TaskSleeping
    ) {
        self.permissionController = permissionController
        self.keyboardEventPoster = keyboardEventPoster
        self.pasteboard = pasteboard
        self.frontmostApplicationActivator = frontmostApplicationActivator
        self.sleeper = sleeper
    }

    convenience init(permissionController: any PermissionControlling) {
        self.init(
            permissionController: permissionController,
            keyboardEventPoster: SystemKeyboardEventPoster(),
            pasteboard: SystemPasteboard(),
            frontmostApplicationActivator: FrontmostApplicationActivator(),
            sleeper: TaskSleeper()
        )
    }

    func insert(text: String, settings: AppSettings) async throws {
        let workflow = PasteInsertionWorkflow(
            pasteboard: pasteboard,
            keyboardEventPoster: keyboardEventPoster,
            frontmostApplicationActivator: frontmostApplicationActivator,
            sleeper: sleeper
        )

        switch settings.insertionMode {
        case .copyOnly:
            try workflow.stageTranscript(text)
            return
        case .pasteIntoActiveApp:
            try ensureAccessibilityGranted()
            let restorationPlan = try workflow.stageTranscript(
                text,
                preserveClipboard: settings.preserveClipboard
            )
            try await workflow.pasteIntoPreparedTarget()
            if let restorationPlan {
                await workflow.restoreClipboardIfUnchanged(restorationPlan)
            }
        case .live:
            try ensureAccessibilityGranted()
            try await workflow.typeIntoPreparedTarget(text)
        }
    }

    private func ensureAccessibilityGranted() throws {
        guard permissionController.accessibilityStatus() == .granted else {
            throw AppFailure.accessibilityDenied
        }
    }

    func cancel() async {}
}

@MainActor
private struct PasteInsertionWorkflow {
    private static let targetActivationDelay: Duration = .milliseconds(50)
    private static let clipboardRestoreDelay: Duration = .milliseconds(350)
    // Carbon key code 9 is the hardware-position shortcut key for Command-V.
    // On macOS, command shortcuts are resolved by key position, so this remains
    // the correct paste shortcut across keyboard layouts.
    private static let pasteShortcutKeyCode: CGKeyCode = 9

    let pasteboard: any PasteboardControlling
    let keyboardEventPoster: any KeyboardEventPosting
    let frontmostApplicationActivator: any FrontmostApplicationActivating
    let sleeper: any TaskSleeping

    func stageTranscript(_ text: String) throws {
        try copyTranscript(text)
    }

    func stageTranscript(
        _ text: String,
        preserveClipboard: Bool
    ) throws -> PasteboardRestorationPlan? {
        let snapshot = preserveClipboard ? PasteboardSnapshot.capture(from: pasteboard) : nil
        try copyTranscript(text)
        guard let snapshot else { return nil }

        return PasteboardRestorationPlan(
            snapshot: snapshot,
            transcript: text,
            transcriptChangeCount: pasteboard.changeCount
        )
    }

    func pasteIntoPreparedTarget() async throws {
        frontmostApplicationActivator.preparePasteTargetIfNeeded()
        try await sleeper.sleep(for: Self.targetActivationDelay)
        try simulatePaste()
    }

    func typeIntoPreparedTarget(_ text: String) async throws {
        frontmostApplicationActivator.preparePasteTargetIfNeeded()
        try await sleeper.sleep(for: Self.targetActivationDelay)
        try keyboardEventPoster.postText(text)
    }

    func restoreClipboardIfUnchanged(_ plan: PasteboardRestorationPlan) async {
        do {
            try await sleeper.sleep(for: Self.clipboardRestoreDelay)
        } catch {
            return
        }

        guard pasteboard.changeCount == plan.transcriptChangeCount,
            pasteboard.string(forType: .string) == plan.transcript
        else {
            return
        }

        plan.snapshot.restore(to: pasteboard)
    }

    private func copyTranscript(_ text: String) throws {
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            throw AppFailure.insertionFailed(
                FailureDetails("The transcript could not be written to the system clipboard."))
        }
    }

    private func simulatePaste() throws {
        try keyboardEventPoster.postKeyEvent(
            keyCode: Self.pasteShortcutKeyCode,
            keyDown: true,
            flags: .maskCommand
        )
        try keyboardEventPoster.postKeyEvent(
            keyCode: Self.pasteShortcutKeyCode,
            keyDown: false,
            flags: []
        )
    }
}

private struct PasteboardRestorationPlan: Sendable {
    let snapshot: PasteboardSnapshot
    let transcript: String
    let transcriptChangeCount: Int
}

struct PasteboardSnapshot: Sendable {
    private let items: [[String: Data]]

    @MainActor
    static func capture(from pasteboard: any PasteboardControlling) -> PasteboardSnapshot {
        let archived = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.reduce(into: [String: Data]()) { result, type in
                result[type.rawValue] = item.data(forType: type)
            }
        }
        return PasteboardSnapshot(items: archived)
    }

    @MainActor
    func restore(to pasteboard: any PasteboardControlling) {
        pasteboard.clearContents()
        let restoredItems = items.map { payload -> NSPasteboardWriting in
            let item = NSPasteboardItem()
            for (type, data) in payload {
                item.setData(data, forType: NSPasteboard.PasteboardType(type))
            }
            return item
        }
        _ = pasteboard.writeObjects(restoredItems)
    }
}
