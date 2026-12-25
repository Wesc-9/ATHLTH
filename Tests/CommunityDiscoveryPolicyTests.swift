import XCTest
@testable import ATHLTH

final class CommunityDiscoveryPolicyTests: XCTestCase {
    func testDiscoveryMatchesNorwegianAndEnglishWithoutDiacritics() {
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "loping", in: ["Løping", "Styrke"]
        ))
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "fjell bodø", in: ["Fjelløp", "Bodø"]
        ))
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "  ", in: ["Klubb"]
        ))
        XCTAssertFalse(ATHLTHCommunityDiscoveryPolicy.matches(
            "trondheim", in: ["Bodø", "Fjelløp"]
        ))
    }
}

final class CommunityChallengeEditPolicyTests: XCTestCase {
    func testOnlyNotStartedClubChallengesCanBeEdited() {
        let now = Date()
        let future = now.addingTimeInterval(3600)
        let past = now.addingTimeInterval(-3600)
        let canEdit = ATHLTHCommunityChallengeEditingPolicy.canEdit

        XCTAssertTrue(canEdit(.draft, future, now))
        XCTAssertTrue(canEdit(.upcoming, future, now))
        XCTAssertFalse(canEdit(.upcoming, past, now))
        XCTAssertFalse(canEdit(.live, future, now))
        XCTAssertFalse(canEdit(.completed, future, now))
        XCTAssertFalse(canEdit(.cancelled, future, now))
    }
}
