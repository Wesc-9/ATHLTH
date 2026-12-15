import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHArenaInvitationReceiptTests: XCTestCase {
    private func receipt(_ response: String, slotID: UUID = UUID()) -> ATHLTHArenaInvitationReceipt {
        let json = """
        {"slot_id":"\(slotID.uuidString)","response":"\(response)"}
        """
        return try! JSONDecoder().decode(
            ATHLTHArenaInvitationReceipt.self,
            from: Data(json.utf8)
        )
    }

    func testSuccessfulAcceptRequiresExactlyOneUpdatedRow() {
        XCTAssertTrue(ATHLTHArenaInvitationReceipt.confirms(
            [receipt("accepted")], expected: "accepted"
        ))
    }

    func testSuccessfulDeclineRequiresExactlyOneUpdatedRow() {
        XCTAssertTrue(ATHLTHArenaInvitationReceipt.confirms(
            [receipt("declined")], expected: "declined"
        ))
    }

    func testSecondDeviceStaleZeroRowResponseIsNotSuccess() {
        XCTAssertFalse(ATHLTHArenaInvitationReceipt.confirms(
            [], expected: "accepted"
        ))
    }

    func testDuplicateUpdatedRowsAreNotReportedAsSuccess() {
        XCTAssertFalse(ATHLTHArenaInvitationReceipt.confirms(
            [receipt("accepted"), receipt("accepted")], expected: "accepted"
        ))
    }

    func testMismatchedResponseIsNotReportedAsSuccess() {
        XCTAssertFalse(ATHLTHArenaInvitationReceipt.confirms(
            [receipt("declined")], expected: "accepted"
        ))
    }

    func testTournamentInvitationRequiresExactCurrentMember() throws {
        let tournament = UUID(), owner = UUID()
        func entry(response: String, user: UUID? = nil, id: UUID? = nil, removed: Bool = false) throws -> ATHLTHTournamentRemoteEntry {
            let json = """
            {"tournament_id":"\((id ?? tournament).uuidString)","user_id":"\((user ?? owner).uuidString)","seed":1,"response":"\(response)","is_ready":false,"removed_at":\(removed ? "0" : "null")}
            """
            return try JSONDecoder().decode(ATHLTHTournamentRemoteEntry.self, from: Data(json.utf8))
        }
        func confirms(_ rows: [ATHLTHTournamentRemoteEntry], _ desired: String = "accepted") -> Bool {
            ATHLTHTournamentRemoteEntry.confirmsInvitation(rows, tournamentID: tournament, owner: owner, desired: desired)
        }
        XCTAssertTrue(confirms([try entry(response: "accepted")]))
        XCTAssertTrue(confirms([try entry(response: "declined")], "declined"))
        XCTAssertFalse(confirms([]))
        XCTAssertFalse(confirms([try entry(response: "invited")]))
        XCTAssertFalse(confirms([try entry(response: "declined")]))
        XCTAssertFalse(confirms([try entry(response: "accepted", user: UUID())]))
        XCTAssertFalse(confirms([try entry(response: "accepted", id: UUID())]))
        XCTAssertFalse(confirms([try entry(response: "accepted", removed: true)]))
        XCTAssertFalse(confirms([try entry(response: "accepted"), try entry(response: "accepted")]))
    }
}
