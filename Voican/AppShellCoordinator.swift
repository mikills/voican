import AppKit
import Foundation

@MainActor
final class AppShellCoordinator {
    private let recordingHUDController: any RecordingHUDControlling
    private let logger: AppLogger
    private let appBundlePathProvider: () -> String
    private let executableURLProvider: () -> URL?

    init(
        recordingHUDController: any RecordingHUDControlling,
        logger: AppLogger,
        appBundlePathProvider: @escaping () -> String = { Bundle.main.bundlePath },
        executableURLProvider: @escaping () -> URL? = { Bundle.main.executableURL }
    ) {
        self.recordingHUDController = recordingHUDController
        self.logger = logger
        self.appBundlePathProvider = appBundlePathProvider
        self.executableURLProvider = executableURLProvider
    }

    func relaunchForAccessibilityGrant() {
        guard let executableURL = executableURLProvider() else { return }
        logger.event(.app, "accessibility_granted_relaunching")
        let task = Process()
        task.executableURL = executableURL
        task.arguments = ["--show-settings-on-launch"]
        try? task.run()
        NSApplication.shared.terminate(nil)
    }

    func syncRecordingHUD(
        for phase: DictationPhase,
        store: AppStore,
        resetRecordingMeter: () -> Void
    ) {
        switch phase {
        case .recording, .processing, .inserting:
            recordingHUDController.present(store: store)
        case .idle, .success, .error:
            recordingHUDController.dismiss()
            resetRecordingMeter()
        }
    }

    func handleFailure(
        _ failure: AppFailure,
        requestAccessibilityAccess: @escaping () -> Void
    ) {
        guard case .accessibilityDenied = failure else { return }
        presentAccessibilityPasteFallbackAlert(requestAccessibilityAccess: requestAccessibilityAccess)
    }

    private func presentAccessibilityPasteFallbackAlert(
        requestAccessibilityAccess: @escaping () -> Void
    ) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Transcript Copied to Clipboard"
        let appPath = appBundlePathProvider()
        alert.informativeText =
            "Voican could not paste into the active app because Accessibility access is not enabled. Your transcript is already on the clipboard — you can paste it manually. If Voican is already listed in Accessibility but paste still fails, remove it and re-add \(appPath)."
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "OK")

        NSApplication.shared.activate(ignoringOtherApps: true)

        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window) { response in
                if response == .alertFirstButtonReturn {
                    requestAccessibilityAccess()
                }
            }
        } else {
            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                requestAccessibilityAccess()
            }
        }
    }
}
