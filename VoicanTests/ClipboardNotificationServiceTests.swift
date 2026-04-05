import UserNotifications
import XCTest
@testable import Voican

final class ClipboardNotificationServiceTests: XCTestCase {
    func testAuthorizedStatusDeliversClipboardNotification() async {
        let center = NotificationCenterSpy(status: .authorized)
        let service = ClipboardNotificationService(
            notificationCenter: center,
            logger: AppLogger()
        )

        await service.notifyTranscriptCopied()

        XCTAssertEqual(center.requestAuthorizationCallCount, 0)
        XCTAssertEqual(center.addedRequests.count, 1)
        XCTAssertEqual(center.addedRequests.first?.content.title, "Transcript Copied")
        XCTAssertEqual(center.addedRequests.first?.content.body, "Voican copied your dictation to the clipboard.")
        XCTAssertEqual(center.addedRequests.first?.content.sound, .default)
    }

    func testNotDeterminedStatusRequestsAuthorizationBeforeDelivering() async {
        let center = NotificationCenterSpy(status: .notDetermined, requestAuthorizationResult: true)
        let service = ClipboardNotificationService(
            notificationCenter: center,
            logger: AppLogger()
        )

        await service.notifyTranscriptCopied()

        XCTAssertEqual(center.requestAuthorizationCallCount, 1)
        XCTAssertEqual(center.lastAuthorizationOptions, [.alert, .sound])
        XCTAssertEqual(center.addedRequests.count, 1)
    }

    func testDeniedStatusSkipsNotificationDelivery() async {
        let center = NotificationCenterSpy(status: .denied)
        let service = ClipboardNotificationService(
            notificationCenter: center,
            logger: AppLogger()
        )

        await service.notifyTranscriptCopied()

        XCTAssertEqual(center.requestAuthorizationCallCount, 0)
        XCTAssertEqual(center.addedRequests.count, 0)
    }

    func testNotDeterminedStatusSkipsDeliveryWhenAuthorizationRequestIsDeclined() async {
        let center = NotificationCenterSpy(status: .notDetermined, requestAuthorizationResult: false)
        let service = ClipboardNotificationService(
            notificationCenter: center,
            logger: AppLogger()
        )

        await service.notifyTranscriptCopied()

        XCTAssertEqual(center.requestAuthorizationCallCount, 1)
        XCTAssertEqual(center.addedRequests.count, 0)
    }

    func testNotificationCenterFailuresDoNotEscapeOrDeliverNotifications() async {
        for failureMode in NotificationCenterSpy.FailureMode.allCases {
            let status: UNAuthorizationStatus = failureMode == .requestAuthorization
                ? .notDetermined : .authorized
            let center = NotificationCenterSpy(status: status, requestAuthorizationResult: true)
            center.failureMode = failureMode
            let service = ClipboardNotificationService(
                notificationCenter: center,
                logger: AppLogger()
            )

            await service.notifyTranscriptCopied()

            XCTAssertEqual(center.addedRequests.count, 0, "Failure mode: \(failureMode)")
        }
    }
}

private final class NotificationCenterSpy: UserNotificationCenterControlling, @unchecked Sendable {
    enum FailureMode: CaseIterable {
        case requestAuthorization
        case add
    }

    var status: UNAuthorizationStatus
    var requestAuthorizationResult: Bool
    var failureMode: FailureMode?
    private(set) var requestAuthorizationCallCount = 0
    private(set) var lastAuthorizationOptions: UNAuthorizationOptions?
    private(set) var addedRequests: [UNNotificationRequest] = []

    init(status: UNAuthorizationStatus, requestAuthorizationResult: Bool = false) {
        self.status = status
        self.requestAuthorizationResult = requestAuthorizationResult
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        status
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestAuthorizationCallCount += 1
        lastAuthorizationOptions = options
        if failureMode == .requestAuthorization {
            throw AppFailure.settingsPersistenceFailed(FailureDetails("authorization failure"))
        }
        return requestAuthorizationResult
    }

    func add(_ request: UNNotificationRequest) async throws {
        if failureMode == .add {
            throw AppFailure.settingsPersistenceFailed(FailureDetails("delivery failure"))
        }
        addedRequests.append(request)
    }
}
