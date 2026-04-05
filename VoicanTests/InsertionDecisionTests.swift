import XCTest

@testable import Voican

/// Verifies the raw string values of InsertionMode cases, which are persisted
/// to UserDefaults via JSON encoding. Changing these values is a breaking change.
final class InsertionDecisionTests: XCTestCase {
    func testCopyOnlyRawValue() {
        XCTAssertEqual(InsertionMode.copyOnly.rawValue, "copyOnly")
    }

    func testPasteIntoActiveAppRawValue() {
        XCTAssertEqual(InsertionMode.pasteIntoActiveApp.rawValue, "pasteIntoActiveApp")
    }

    func testAllCasesHaveNonEmptyTitles() {
        for mode in InsertionMode.allCases {
            XCTAssertFalse(mode.title.isEmpty, "\(mode.rawValue) has an empty title")
            XCTAssertFalse(mode.description.isEmpty, "\(mode.rawValue) has an empty description")
        }
    }
}
