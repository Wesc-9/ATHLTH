import XCTest
@testable import ATHLTH

final class CommunityClubCreationDraftTests: XCTestCase {
    func testDraftUsesValidPublicDefaultsAndRequiresName() {
        var draft = CommunityClubCreationDraft()
        XCTAssertEqual(draft.visibility, "public")
        XCTAssertEqual(draft.joinMode, "open")
        XCTAssertTrue(draft.membersCanCreateContent)
        XCTAssertFalse(draft.canCreate)
        draft.name = "  A "
        XCTAssertFalse(draft.canCreate)
        draft.name = "  Løpeklubb  "
        XCTAssertEqual(draft.cleanName, "Løpeklubb")
        XCTAssertTrue(draft.canCreate)
        draft.name = String(repeating: "a", count: CommunityClubCreationDraft.maxName + 1)
        XCTAssertFalse(draft.canCreate)
    }

    func testPrivateClubNeverAllowsOpenMembership() {
        var draft = CommunityClubCreationDraft()
        draft.setVisibility("private")
        XCTAssertEqual(draft.joinMode, "invite_only")
        XCTAssertEqual(draft.availableJoinModes, ["approval", "invite_only"])
        draft.setJoinMode("open")
        XCTAssertEqual(draft.joinMode, "invite_only")
        draft.setJoinMode("approval")
        XCTAssertEqual(draft.joinMode, "approval")
        draft.setVisibility("public")
        XCTAssertEqual(draft.joinMode, "approval")
    }

    func testInvalidVisibilityAndJoinModeAreIgnored() {
        var draft = CommunityClubCreationDraft()
        draft.setVisibility("unknown")
        draft.setJoinMode("unknown")
        XCTAssertEqual(draft.visibility, "public")
        XCTAssertEqual(draft.joinMode, "open")
    }
}
