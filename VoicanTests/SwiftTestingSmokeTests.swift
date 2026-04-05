import Testing

@testable import Voican

struct SwiftTestingSmokeTests {
    @Test("App settings validation falls back for empty shortcut modifiers")
    func appSettingsValidationFallsBackToDefaults() {
        var settings = AppSettings()
        settings.shortcut = GlobalShortcut(keyCode: 49, modifiers: [])

        #expect(settings.validated() == AppSettings())
    }

    @Test("Global shortcut strips unsupported function modifier")
    func globalShortcutStripsUnsupportedFunctionModifier() {
        let shortcut = GlobalShortcut(keyCode: 49, modifiers: [.control, .function])

        #expect(shortcut.displayString == "⌃Space")
    }
}
