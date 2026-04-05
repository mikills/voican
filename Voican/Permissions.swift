import AppKit
import ApplicationServices
import AVFoundation
import Foundation

enum SystemSettingsPane {
    case microphone
    case accessibility
}

@MainActor
protocol PermissionControlling {
    func microphoneStatus() -> PermissionStatus
    func requestMicrophoneAccess() async -> PermissionStatus
    func accessibilityStatus(prompt: Bool) -> PermissionStatus
    func openSystemSettings(_ pane: SystemSettingsPane)
}

extension PermissionControlling {
    func accessibilityStatus() -> PermissionStatus {
        accessibilityStatus(prompt: false)
    }
}

@MainActor
struct PermissionController {
    func microphoneStatus() -> PermissionStatus {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return .granted
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        @unknown default:
            return .denied
        }
    }

    func requestMicrophoneAccess() async -> PermissionStatus {
        if microphoneStatus() == .granted {
            return .granted
        }

        let granted = await AVCaptureDevice.requestAccess(for: .audio)

        return granted ? .granted : .denied
    }

    func accessibilityStatus(prompt: Bool = false) -> PermissionStatus {
        if prompt {
            let promptKey = "AXTrustedCheckOptionPrompt"
            let options = [promptKey: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options) ? .granted : .denied
        }

        return AXIsProcessTrusted() ? .granted : .denied
    }

    func openSystemSettings(_ pane: SystemSettingsPane) {
        let urlString: String
        switch pane {
        case .microphone:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .accessibility:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }

        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}

extension PermissionController: PermissionControlling {}
