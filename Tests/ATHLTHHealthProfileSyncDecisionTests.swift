import XCTest
@testable import ATHLTH

final class ATHLTHHealthProfileSyncDecisionTests: XCTestCase {
    func testFirstDeviceNeverOverwritesExistingDifferentProfile() {
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: nil, localIsEmpty: false), .conflict)
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: nil, localIsEmpty: true), .download)
    }

    func testOneSidedChangesAndConcurrentEdits() {
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: "a", localIsEmpty: false), .download)
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: "b", localIsEmpty: false), .upload)
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: "c", localIsEmpty: false), .conflict)
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "a", acknowledged: nil, localIsEmpty: false), .unchanged)
    }
}
