import Foundation

@MainActor
protocol AccessibilityPermissionMonitoring {
    func status(prompt: Bool) -> PermissionStatus
    func stop()
    func startPolling(
        maxChecks: Int,
        onGranted: @escaping @MainActor () -> Void
    )
}

@MainActor
final class AccessibilityPermissionMonitor {
    private let permissionController: any PermissionControlling
    private var pollTask: Task<Void, Never>?
    private var activePollToken: UUID?

    init(permissionController: any PermissionControlling) {
        self.permissionController = permissionController
    }

    func status(prompt: Bool = false) -> PermissionStatus {
        permissionController.accessibilityStatus(prompt: prompt)
    }

    func stop() {
        activePollToken = nil
        pollTask?.cancel()
        pollTask = nil
    }

    func startPolling(
        maxChecks: Int,
        onGranted: @escaping @MainActor () -> Void
    ) {
        guard status() != .granted else {
            stop()
            return
        }

        stop()
        let pollToken = UUID()
        activePollToken = pollToken

        pollTask = Task { [weak self] in
            defer {
                if let self, self.activePollToken == pollToken {
                    self.pollTask = nil
                    self.activePollToken = nil
                }
            }

            for _ in 0..<maxChecks {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                guard let self else { return }

                if self.permissionController.accessibilityStatus() == .granted {
                    guard self.activePollToken == pollToken else { return }
                    onGranted()
                    return
                }
            }
        }
    }
}

extension AccessibilityPermissionMonitor: AccessibilityPermissionMonitoring {}
