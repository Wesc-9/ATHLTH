import XCTest
@testable import ATHLTH

final class ATHLTHClubExitTests: XCTestCase {
    private func member(_ id: UUID, _ role: String, _ joined: TimeInterval) -> CommunityGroupMemberRecord {
        CommunityGroupMemberRecord(groupID: UUID(), userID: id, role: role,
                                   joinedAt: Date(timeIntervalSince1970: joined))
    }

    func testSuccessorsExcludeTheOwnerAndPutAdminsFirst() {
        let owner = UUID(), admin = UUID(), oldMember = UUID(), newMember = UUID()
        let result = ATHLTHClubExit.successors(in: [
            member(newMember, "member", 30), member(owner, "owner", 1),
            member(admin, "admin", 20), member(oldMember, "member", 10)
        ], excluding: owner)
        XCTAssertEqual(result.map(\.userID), [admin, oldMember, newMember])
    }

    func testDeletingRequiresTheClubName() {
        XCTAssertTrue(ATHLTHClubExit.nameMatches("  testklubben ", club: "Testklubben"))
        XCTAssertFalse(ATHLTHClubExit.nameMatches("Testklubb", club: "Testklubben"))
        XCTAssertFalse(ATHLTHClubExit.nameMatches("", club: ""))
    }
}
