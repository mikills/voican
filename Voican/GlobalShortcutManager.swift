import AppKit
import Carbon
import Foundation

protocol GlobalShortcutControlling: AnyObject {
    var handler: (@Sendable () -> Void)? { get set }
    func register(shortcut: GlobalShortcut) throws
    func unregister()
}

protocol CarbonHotKeySysteming {
    func registerHotKey(
        keyCode: UInt32,
        modifiers: UInt32,
        hotKeyID: EventHotKeyID,
        hotKeyRef: inout EventHotKeyRef?
    ) -> OSStatus
    func unregisterHotKey(_ hotKeyRef: EventHotKeyRef)
    func installHotKeyHandler(
        userData: UnsafeMutableRawPointer,
        handlerRef: inout EventHandlerRef?
    ) -> OSStatus
    func removeEventHandler(_ handlerRef: EventHandlerRef)
}

struct CarbonHotKeySystem: CarbonHotKeySysteming {
    func registerHotKey(
        keyCode: UInt32,
        modifiers: UInt32,
        hotKeyID: EventHotKeyID,
        hotKeyRef: inout EventHotKeyRef?
    ) -> OSStatus {
        RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    func unregisterHotKey(_ hotKeyRef: EventHotKeyRef) {
        UnregisterEventHotKey(hotKeyRef)
    }

    func installHotKeyHandler(
        userData: UnsafeMutableRawPointer,
        handlerRef: inout EventHandlerRef?
    ) -> OSStatus {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        return InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                GlobalShortcutManager.handleHotKeyPressed(userData: userData)
            },
            1,
            &eventType,
            userData,
            &handlerRef
        )
    }

    func removeEventHandler(_ handlerRef: EventHandlerRef) {
        RemoveEventHandler(handlerRef)
    }
}

// Carbon event registration calls back through an unmanaged pointer on the app event target.
// The manager stays process-global and all externally visible effects are marshaled onto MainActor.
final class GlobalShortcutManager: GlobalShortcutControlling, @unchecked Sendable {
    var handler: (@Sendable () -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var callbackContext: UnsafeMutableRawPointer?
    private let logger: AppLogger
    private let carbonSystem: any CarbonHotKeySysteming

    init(logger: AppLogger, carbonSystem: any CarbonHotKeySysteming = CarbonHotKeySystem()) {
        self.logger = logger
        self.carbonSystem = carbonSystem
        installHandlerIfNeeded()
    }

    deinit {
        unregister()
        if let ref = eventHandlerRef {
            carbonSystem.removeEventHandler(ref)
            eventHandlerRef = nil
        }
        if let callbackContext {
            Unmanaged<GlobalShortcutHandlerContext>.fromOpaque(callbackContext).release()
            self.callbackContext = nil
        }
    }

    func register(shortcut: GlobalShortcut) throws {
        unregister()

        let hotKeyID = EventHotKeyID(signature: OSType(0x564F4943), id: 1)
        let status = carbonSystem.registerHotKey(
            keyCode: shortcut.keyCode,
            modifiers: shortcut.carbonModifiers,
            hotKeyID: hotKeyID,
            hotKeyRef: &hotKeyRef
        )

        guard status == noErr else {
            throw AppFailure.invalidShortcut
        }

        logger.debug(.app, "hotkey_registered", metadata: ["shortcut": shortcut.displayString])
    }

    func unregister() {
        if let hotKeyRef {
            carbonSystem.unregisterHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        let status = carbonSystem.installHotKeyHandler(
            userData: installCallbackContext(),
            handlerRef: &eventHandlerRef
        )

        if status != noErr {
            logger.error(.app, "hotkey_handler_install_failed", metadata: ["status": "\(status)"])
        }
    }

    private func installCallbackContext() -> UnsafeMutableRawPointer {
        if let callbackContext {
            return callbackContext
        }

        let context = Unmanaged.passRetained(GlobalShortcutHandlerContext(manager: self)).toOpaque()
        callbackContext = context
        return context
    }

    static func handleHotKeyPressed(userData: UnsafeMutableRawPointer?) -> OSStatus {
        guard let userData else { return noErr }
        let context = Unmanaged<GlobalShortcutHandlerContext>.fromOpaque(userData)
            .takeUnretainedValue()
        guard let manager = context.manager else { return noErr }
        Task { @MainActor in
            manager.handler?()
        }
        return noErr
    }
}

// This context is retained by Carbon and read from its callback thread.
// It only stores a weak manager reference, so unchecked sendability is bounded.
private final class GlobalShortcutHandlerContext: @unchecked Sendable {
    weak var manager: GlobalShortcutManager?

    init(manager: GlobalShortcutManager) {
        self.manager = manager
    }
}
