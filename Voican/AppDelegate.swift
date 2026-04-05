import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // NSApplicationDelegateAdaptor constructs this type before the SwiftUI app can hand over
    // the settings presenter, so this remains an explicitly configured app-shell dependency.
    private weak var settingsPresenter: (any SettingsPresenting)?

    func configure(settingsPresenter: any SettingsPresenting) {
        self.settingsPresenter = settingsPresenter
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        eliminateDuplicateVoicanProcesses()
        VoicanNotificationCenterDelegate.shared.install()
        NSApplication.shared.setActivationPolicy(.accessory)
        installMainMenu()

        if ProcessInfo.processInfo.arguments.contains("--show-settings-on-launch") {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                self.openSettings()
            }
        }
    }

    private func eliminateDuplicateVoicanProcesses() {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else {
            return
        }

        let currentProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        let duplicateProcesses = NSRunningApplication.runningApplications(
            withBundleIdentifier: bundleIdentifier
        )
        .filter { $0.processIdentifier != currentProcessIdentifier }

        guard !duplicateProcesses.isEmpty else {
            return
        }

        for application in duplicateProcesses {
            if !application.terminate() {
                _ = application.forceTerminate()
            }
        }
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Quit Voican",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(
            NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        )
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(
            withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApplication.shared.mainMenu = mainMenu
    }

    @objc private func openSettings() {
        guard let settingsPresenter else {
            assertionFailure("Settings presenter was not configured before AppDelegate attempted to open settings.")
            return
        }
        settingsPresenter.show()
    }
}
