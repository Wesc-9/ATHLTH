import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHProfileRefreshPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_900_000_000)

    func testRepeatedUnchangedHistoryDoesNotSyncAgain() {
        let user = UUID()
        XCTAssertFalse(ATHLTHProfileRefreshPolicy.shouldSyncMostTrained(
            userID: user, local: [], previousUserID: user,
            previousLocal: [], lastSyncedAt: now.addingTimeInterval(-60),
            now: now
        ))
    }

    func testChangedHistoryOrAccountIsSynced() {
        let user = UUID()
        let item = ATHLTHProfileHighlights.TrainedItem(
            id: "route", title: "Route", kind: .route,
            count: 1, lastCompleted: now
        )
        XCTAssertTrue(ATHLTHProfileRefreshPolicy.shouldSyncMostTrained(
            userID: user, local: [item], previousUserID: user,
            previousLocal: [], lastSyncedAt: now, now: now
        ))
        XCTAssertTrue(ATHLTHProfileRefreshPolicy.shouldSyncMostTrained(
            userID: user, local: [], previousUserID: UUID(),
            previousLocal: [], lastSyncedAt: now, now: now
        ))
    }

    func testStaleOrFirstLoadRefreshes() {
        let user = UUID()
        XCTAssertTrue(ATHLTHProfileRefreshPolicy.shouldSyncMostTrained(
            userID: user, local: [], previousUserID: user,
            previousLocal: [], lastSyncedAt: now.addingTimeInterval(-181), now: now
        ))
        XCTAssertTrue(ATHLTHProfileRefreshPolicy.shouldSyncMostTrained(
            userID: user, local: [], previousUserID: nil,
            previousLocal: [], lastSyncedAt: nil, now: now
        ))
    }

    func testAnUnchangedSummaryIsNotCheckedAgainRightAway() {
        let owner = UUID(), start = Date(timeIntervalSince1970: 1_780_000_000)
        let payload = ATHLTHProfileSummaryRevision.Payload(counts: #"{"running":4}"#, durations: #"{"running":120}"#)
        let more = ATHLTHProfileSummaryRevision.Payload(counts: #"{"running":5}"#, durations: #"{"running":160}"#)
        let confirmed = ATHLTHProfileSummaryConfirmation(owner: owner, payload: payload, date: start)
        XCTAssertTrue(confirmed.covers(owner: owner, payload: payload, now: start.addingTimeInterval(60)))
        XCTAssertFalse(confirmed.covers(owner: owner, payload: more, now: start.addingTimeInterval(60)), "A new workout is sent at once")
        XCTAssertFalse(confirmed.covers(owner: UUID(), payload: payload, now: start.addingTimeInterval(60)))
        XCTAssertFalse(confirmed.covers(owner: owner, payload: payload, now: start.addingTimeInterval(11 * 60)))
    }
}
