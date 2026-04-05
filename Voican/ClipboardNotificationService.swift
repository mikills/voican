import Foundation
import UserNotifications

protocol ClipboardNotificationDelivering: Sendable {
    func notifyTranscriptCopied() async
}

protocol UserNotificationCenterControlling: Sendable {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
}

// UNUserNotificationCenter may invoke delegate callbacks off the caller's actor context.
// The delegate itself is stateless, so the unchecked conformance is limited to framework interop.
final class VoicanNotificationCenterDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = VoicanNotificationCenterDelegate()

    private override init() {}

    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

// The notification center is framework-owned and used as a thin forwarding wrapper.
// No mutable app state is shared through this object beyond the underlying center reference.
final class UserNotificationCenterController: UserNotificationCenterControlling, @unchecked Sendable {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await center.requestAuthorization(options: options)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }
}

actor ClipboardNotificationService: ClipboardNotificationDelivering {
    private let notificationCenter: UserNotificationCenterControlling
    private let logger: AppLogger

    init(
        notificationCenter: UserNotificationCenterControlling = UserNotificationCenterController(),
        logger: AppLogger
    ) {
        self.notificationCenter = notificationCenter
        self.logger = logger
    }

    func notifyTranscriptCopied() async {
        do {
            guard try await ensureAuthorization() else { return }

            let content = UNMutableNotificationContent()
            content.title = "Transcript Copied"
            content.body = "Voican copied your dictation to the clipboard."
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: "voican.clipboard-copy.\(UUID().uuidString)",
                content: content,
                trigger: nil
            )

            try await notificationCenter.add(request)
            logger.event(.insertion, "clipboard_copy_notification_delivered")
        } catch {
            logger.error(
                .insertion,
                "clipboard_copy_notification_failed",
                metadata: ["reason": error.localizedDescription]
            )
        }
    }

    private func ensureAuthorization() async throws -> Bool {
        switch await notificationCenter.authorizationStatus() {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            let granted = try await notificationCenter.requestAuthorization(options: [.alert, .sound])
            if !granted {
                logger.debug(.insertion, "clipboard_copy_notification_declined")
            }
            return granted
        case .denied:
            logger.debug(.insertion, "clipboard_copy_notification_denied")
            return false
        @unknown default:
            logger.debug(.insertion, "clipboard_copy_notification_unknown_status")
            return false
        }
    }
}
