import Foundation

@MainActor
final class PermissionCoordinator {
    var onMicrophoneStatusChange: ((PermissionStatus) -> Void)?
    var onAccessibilityStatusChange: ((PermissionStatus) -> Void)?
    var onAccessibilityGranted: (() -> Void)?

    private let permissionController: any PermissionControlling
    private let accessibilityMonitor: any AccessibilityPermissionMonitoring

    init(
        permissionController: any PermissionControlling,
        accessibilityMonitor: any AccessibilityPermissionMonitoring
    ) {
        self.permissionController = permissionController
        self.accessibilityMonitor = accessibilityMonitor
    }

    func refreshStatuses() {
        let microphoneStatus = permissionController.microphoneStatus()
        onMicrophoneStatusChange?(microphoneStatus)

        let accessibilityStatus = accessibilityMonitor.status(prompt: false)
        onAccessibilityStatusChange?(accessibilityStatus)
        if accessibilityStatus == .granted {
            accessibilityMonitor.stop()
        }
    }

    func requestMicrophoneAccessIfNeeded(logger: AppLogger, trigger: TriggerSource) async -> PermissionStatus {
        let currentStatus = permissionController.microphoneStatus()
        onMicrophoneStatusChange?(currentStatus)
        guard currentStatus != .granted else {
            return .granted
        }

        logger.event(
            .permissions, "microphone_permission_requested",
            metadata: ["trigger": trigger.rawValue])
        let grantedStatus = await permissionController.requestMicrophoneAccess()
        onMicrophoneStatusChange?(grantedStatus)
        return grantedStatus
    }

    func openMicrophoneSettings() {
        refreshStatuses()
        permissionController.openSystemSettings(.microphone)
    }

    func requestOrOpenAccessibilityAccess(promptIfNeeded: Bool, pollLimit: Int) {
        let promptedStatus = accessibilityMonitor.status(prompt: promptIfNeeded)
        onAccessibilityStatusChange?(promptedStatus)
        refreshStatuses()

        if promptIfNeeded {
            accessibilityMonitor.startPolling(maxChecks: pollLimit) { [weak self] in
                self?.onAccessibilityStatusChange?(.granted)
                self?.onAccessibilityGranted?()
            }
            return
        }

        permissionController.openSystemSettings(.accessibility)
    }

    func performRecoveryAction(_ action: RecoveryAction, pollLimit: Int) {
        switch action {
        case .openMicrophoneSettings:
            openMicrophoneSettings()
        case .openAccessibilitySettings:
            requestOrOpenAccessibilityAccess(promptIfNeeded: true, pollLimit: pollLimit)
        }
    }
}
