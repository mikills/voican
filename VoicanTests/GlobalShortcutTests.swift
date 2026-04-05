import Carbon
import XCTest

@testable import Voican

final class GlobalShortcutTests: XCTestCase {

    // MARK: - displayString

    func testDisplayStringExamples() {
        let cases: [(UInt32, NSEvent.ModifierFlags, String)] = [
            (49, [.control, .option], "⌃⌥Space"),
            (3, [.command, .shift], "⇧⌘F"),
            (0, [.command, .shift, .option, .control], "⌃⌥⇧⌘A"),
            (12, [.command], "⌘Q"),
            (1, [.option], "⌥S"),
        ]

        for (keyCode, modifiers, expected) in cases {
            let shortcut = GlobalShortcut(keyCode: keyCode, modifiers: modifiers)
            XCTAssertEqual(shortcut.displayString, expected)
        }
    }

    // MARK: - Disallowed modifiers are stripped

    func testFunctionModifierIsStripped() {
        let shortcut = GlobalShortcut(keyCode: 49, modifiers: [.control, .function])
        XCTAssertEqual(shortcut.displayString, "⌃Space")
    }

    func testEmptyModifiersProducesOnlyKeyName() {
        let shortcut = GlobalShortcut(keyCode: 49, modifiers: [])
        XCTAssertEqual(shortcut.displayString, "Space")
    }

    // MARK: - keyName: alpha keys

    func testKeyNameAlphaKeys() {
        let expected: [(UInt32, String)] = [
            (0, "A"), (1, "S"), (2, "D"), (3, "F"), (4, "H"),
            (5, "G"), (6, "Z"), (7, "X"), (8, "C"), (9, "V"),
            (11, "B"), (12, "Q"), (13, "W"), (14, "E"), (15, "R"),
            (16, "Y"), (17, "T"), (31, "O"), (32, "U"), (34, "I"),
            (35, "P"), (37, "L"), (38, "J"), (40, "K"), (45, "N"), (46, "M"),
        ]
        for (keyCode, name) in expected {
            let shortcut = GlobalShortcut(keyCode: keyCode, modifiers: [.control])
            XCTAssertTrue(
                shortcut.displayString.hasSuffix(name),
                "keyCode \(keyCode) should produce key name '\(name)', got '\(shortcut.displayString)'"
            )
        }
    }

    // MARK: - keyName: number and punctuation keys

    func testKeyNameNumberAndPunctuationKeys() {
        let expected: [(UInt32, String)] = [
            (18, "1"), (19, "2"), (20, "3"), (21, "4"), (22, "6"),
            (23, "5"), (24, "="), (25, "9"), (26, "7"), (27, "-"),
            (28, "8"), (29, "0"), (30, "]"), (33, "["), (39, "'"),
            (41, ";"), (42, "\\"), (43, ","), (44, "/"), (47, "."),
            (50, "`"),
        ]
        for (keyCode, name) in expected {
            let shortcut = GlobalShortcut(keyCode: keyCode, modifiers: [.control])
            XCTAssertTrue(
                shortcut.displayString.hasSuffix(name),
                "keyCode \(keyCode) should produce key name '\(name)', got '\(shortcut.displayString)'"
            )
        }
    }

    // MARK: - keyName: special keys

    func testKeyNameSpecialKeys() {
        let cases: [(UInt32, NSEvent.ModifierFlags, String)] = [
            (36, [.control], "⌃↩"),
            (48, [.control], "⌃⇥"),
            (51, [.control], "⌃⌫"),
            (76, [.control], "⌃⌤"),
            (117, [.control], "⌃⌦"),
            (123, [.control], "⌃←"),
            (124, [.control], "⌃→"),
            (125, [.control], "⌃↓"),
            (126, [.control], "⌃↑"),
            (53, [.control], "⌃Esc"),
            (49, [.command], "⌘Space"),
        ]

        for (keyCode, modifiers, expected) in cases {
            let shortcut = GlobalShortcut(keyCode: keyCode, modifiers: modifiers)
            XCTAssertEqual(shortcut.displayString, expected)
        }
    }

    // MARK: - keyName: function keys

    func testKeyNameFunctionKeys() {
        let expected: [(UInt32, String)] = [
            (122, "F1"), (120, "F2"), (99, "F3"), (118, "F4"),
            (96, "F5"), (97, "F6"), (98, "F7"), (100, "F8"),
            (101, "F9"), (109, "F10"), (103, "F11"), (111, "F12"),
        ]
        for (keyCode, name) in expected {
            let shortcut = GlobalShortcut(keyCode: keyCode, modifiers: [.control])
            XCTAssertTrue(
                shortcut.displayString.hasSuffix(name),
                "keyCode \(keyCode) should produce key name '\(name)', got '\(shortcut.displayString)'"
            )
        }
    }

    // MARK: - keyName: unknown key codes

    func testUnknownKeyCodeFallsBackToKeyN() {
        let shortcut = GlobalShortcut(keyCode: 200, modifiers: [.control])
        XCTAssertEqual(shortcut.displayString, "⌃Key 200")
    }

    // MARK: - carbonModifiers

    func testCarbonModifiersExamples() {
        let cases: [(NSEvent.ModifierFlags, UInt32)] = [
            ([.control, .option], UInt32(controlKey) | UInt32(optionKey)),
            ([.command], UInt32(cmdKey)),
            ([.shift], UInt32(shiftKey)),
            ([.command, .option, .control, .shift],
             UInt32(cmdKey) | UInt32(optionKey) | UInt32(controlKey) | UInt32(shiftKey)),
            ([], 0),
        ]

        for (modifiers, expected) in cases {
            let shortcut = GlobalShortcut(keyCode: 49, modifiers: modifiers)
            XCTAssertEqual(shortcut.carbonModifiers, expected)
        }
    }

    // MARK: - Codable round-trip

    func testCodableRoundTrip() throws {
        let original = GlobalShortcut(keyCode: 49, modifiers: [.control, .option])
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(GlobalShortcut.self, from: data)
        XCTAssertEqual(original, decoded)
        XCTAssertEqual(original.displayString, decoded.displayString)
        XCTAssertEqual(original.carbonModifiers, decoded.carbonModifiers)
    }

    func testDefaultShortcut() {
        let shortcut = GlobalShortcut.default
        XCTAssertEqual(shortcut.keyCode, 49)
        XCTAssertTrue(shortcut.modifiers.contains(.control))
        XCTAssertTrue(shortcut.modifiers.contains(.option))
        XCTAssertEqual(shortcut.displayString, "⌃⌥Space")
    }

    // MARK: - capture(from:) — indirect via displayString

    func testModifiersRawValueRoundTrip() {
        let original = GlobalShortcut(keyCode: 3, modifiers: [.command, .shift])
        let reconstructed = NSEvent.ModifierFlags(rawValue: original.modifiersRawValue)
            .intersection([.command, .option, .control, .shift])
        XCTAssertTrue(reconstructed.contains(.command))
        XCTAssertTrue(reconstructed.contains(.shift))
        XCTAssertFalse(reconstructed.contains(.option))
        XCTAssertFalse(reconstructed.contains(.control))
    }

    @MainActor
    func testManagerRegisterUsesCarbonSystemWithShortcutValues() throws {
        let carbonSystem = FakeCarbonHotKeySystem()
        let manager = GlobalShortcutManager(logger: AppLogger(), carbonSystem: carbonSystem)
        let shortcut = GlobalShortcut(keyCode: 49, modifiers: [.control, .option])

        try manager.register(shortcut: shortcut)

        XCTAssertEqual(carbonSystem.registeredShortcuts.count, 1)
        XCTAssertEqual(carbonSystem.registeredShortcuts.first?.keyCode, 49)
        XCTAssertEqual(carbonSystem.registeredShortcuts.first?.modifiers, shortcut.carbonModifiers)
    }

    @MainActor
    func testManagerRegisterFailureThrowsInvalidShortcut() {
        let carbonSystem = FakeCarbonHotKeySystem()
        carbonSystem.registerStatus = OSStatus(eventHotKeyExistsErr)
        let manager = GlobalShortcutManager(logger: AppLogger(), carbonSystem: carbonSystem)

        XCTAssertThrowsError(
            try manager.register(shortcut: GlobalShortcut(keyCode: 49, modifiers: [.control]))
        ) {
            XCTAssertEqual($0 as? AppFailure, .invalidShortcut)
        }
    }

    @MainActor
    func testManagerRegisterUnregistersPreviousHotKeyBeforeReplacingIt() throws {
        let carbonSystem = FakeCarbonHotKeySystem()
        let manager = GlobalShortcutManager(logger: AppLogger(), carbonSystem: carbonSystem)

        try manager.register(shortcut: GlobalShortcut(keyCode: 49, modifiers: [.control]))
        try manager.register(shortcut: GlobalShortcut(keyCode: 3, modifiers: [.command]))

        XCTAssertEqual(carbonSystem.unregisterCallCount, 1)
        XCTAssertEqual(carbonSystem.registeredShortcuts.map(\.keyCode), [49, 3])
    }

    @MainActor
    func testManagerInstalledCarbonHandlerInvokesManagerHandler() async {
        let carbonSystem = FakeCarbonHotKeySystem()
        let manager = GlobalShortcutManager(logger: AppLogger(), carbonSystem: carbonSystem)
        let didInvokeHandler = expectation(description: "hotkey handler invoked")
        manager.handler = {
            didInvokeHandler.fulfill()
        }

        carbonSystem.triggerInstalledHandler()

        await fulfillment(of: [didInvokeHandler], timeout: 1)
    }

    @MainActor
    func testManagerDeinitRemovesInstalledHandlerAndRegisteredHotKey() throws {
        let carbonSystem = FakeCarbonHotKeySystem()
        var manager: GlobalShortcutManager? = GlobalShortcutManager(
            logger: AppLogger(),
            carbonSystem: carbonSystem
        )

        try manager?.register(shortcut: GlobalShortcut(keyCode: 49, modifiers: [.control]))
        manager = nil

        XCTAssertEqual(carbonSystem.unregisterCallCount, 1)
        XCTAssertEqual(carbonSystem.removeEventHandlerCallCount, 1)
    }
}
