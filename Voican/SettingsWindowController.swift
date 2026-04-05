import AppKit
import SwiftUI

@MainActor
protocol SettingsPresenting: AnyObject {
    func show()
}

@MainActor
final class SettingsWindowController: SettingsPresenting {

    private var window: NSWindow?
    private let store: AppStore

    init(store: AppStore) {
        self.store = store
    }

    func show() {
        if let window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }
        let hostingController = NSHostingController(rootView: SettingsView(store: store))
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Voican Settings"
        window.styleMask = [.titled, .closable, .resizable]
        window.setContentSize(NSSize(width: 680, height: 560))
        window.center()

        self.window = window

        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
