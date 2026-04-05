import AVFoundation
import XCTest

@testable import Voican

final class AudioCaptureServiceTests: XCTestCase {

    func testStartRecordingSurfacesRecoverableFailureWhenTargetFormatCannotBeCreated() {
        let service = AudioCaptureService(targetFormatProvider: { nil })

        XCTAssertThrowsError(try service.startRecording()) {
            XCTAssertEqual($0 as? AppFailure, .audioCaptureFailed(.targetFormatUnavailable))
        }
    }
}
