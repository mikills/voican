import AppKit
import SwiftUI

@MainActor
final class StatusBarController: NSObject {
    private let store: AppStore
    private let settingsPresenter: any SettingsPresenting
    private let statusItem: NSStatusItem
    private let statusItemButtonProvider: (NSStatusItem) -> NSStatusBarButton?

    init(
        store: AppStore,
        settingsPresenter: any SettingsPresenting,
        statusItem: NSStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength),
        statusItemButtonProvider: @escaping (NSStatusItem) -> NSStatusBarButton? = { $0.button }
    ) throws {
        self.store = store
        self.settingsPresenter = settingsPresenter
        self.statusItem = statusItem
        self.statusItemButtonProvider = statusItemButtonProvider
        super.init()

        try configureStatusItem()
        observePhase()
    }

    private func observePhase() {
        withObservationTracking {
            _ = store.phase
            _ = store.lastTranscriptPreview
            _ = store.settings.insertionMode
        } onChange: { [weak self] in
            // This intentionally re-registers observation on the next main-actor turn.
            // Rapid state changes may coalesce, which is fine because this controller only
            // needs the menu bar UI to converge on the latest visible state.
            Task { @MainActor [weak self] in
                self?.updateStatusItemAppearance()
                self?.rebuildMenu()
                self?.observePhase()
            }
        }
    }

    private func configureStatusItem() throws {
        guard let button = statusItemButtonProvider(statusItem) else {
            throw AppFailure.stateViolation(.statusItemButtonUnavailable)
        }
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        updateStatusItemAppearance()
        rebuildMenu()
    }

    private func updateStatusItemAppearance() {
        guard let button = statusItem.button else { return }

        if store.phase == .idle {
            if let image = NSImage(named: "MenuBarIcon")?.copy() as? NSImage {
                image.isTemplate = true
                image.size = NSSize(width: 18, height: 18)
                button.image = image
            }
            button.contentTintColor = nil
        } else {
            let symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            if let image = NSImage(
                systemSymbolName: store.menuBarSymbolName, accessibilityDescription: "Voican")?
                .withSymbolConfiguration(symbolConfiguration)
            {
                image.isTemplate = true
                button.image = image
            }
            button.contentTintColor = NSColor(store.phase.displayColor)
        }
        button.toolTip = "Voican \(store.phaseDescription)"
    }

    private func rebuildMenu() {
        let menu = NSMenu()

        let statusTitle = "\(store.phase.displayTitle) — \(store.phase.displaySubtitle)"
        let headerItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        if let preview = store.lastTranscriptPreview, !preview.isEmpty {
            menu.addItem(.separator())
            let truncated = preview.count > 40 ? String(preview.prefix(37)) + "…" : preview
            let previewItem = NSMenuItem(title: truncated, action: nil, keyEquivalent: "")
            previewItem.isEnabled = false
            menu.addItem(previewItem)
        }

        menu.addItem(.separator())

        if store.canStop {
            let stopItem = NSMenuItem(
                title: "Stop", action: #selector(stopDictation), keyEquivalent: "")
            stopItem.target = self
            menu.addItem(stopItem)
        } else {
            let startItem = NSMenuItem(
                title: "Start Dictation", action: #selector(startDictation), keyEquivalent: "")
            startItem.target = self
            startItem.isEnabled = store.canStart
            menu.addItem(startItem)
        }

        let importItem = NSMenuItem(
            title: "Transcribe Audio File…",
            action: #selector(importAudioFile),
            keyEquivalent: ""
        )
        importItem.target = self
        importItem.isEnabled = store.canImportAudioFile
        menu.addItem(importItem)

        menu.addItem(.separator())

        let modeItem = NSMenuItem(title: "Mode", action: nil, keyEquivalent: "")
        let modeMenu = NSMenu(title: "Mode")
        for mode in InsertionMode.allCases {
            let item = NSMenuItem(
                title: mode.title, action: #selector(selectInsertionMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = store.settings.insertionMode == mode ? .on : .off
            modeMenu.addItem(item)
        }
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(
            title: "Quit Voican", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func startDictation() {
        store.startDictation(trigger: .menu)
    }

    @objc private func stopDictation() {
        store.stopOrCancel(trigger: .menu)
    }

    @objc private func importAudioFile() {
        store.importAudioFile()
    }

    @objc private func openSettings() {
        settingsPresenter.show()
    }

    @objc private func selectInsertionMode(_ sender: NSMenuItem) {
        guard
            let rawValue = sender.representedObject as? String,
            let mode = InsertionMode(rawValue: rawValue)
        else { return }

        store.updateInsertionMode(mode)
        rebuildMenu()
    }
}
