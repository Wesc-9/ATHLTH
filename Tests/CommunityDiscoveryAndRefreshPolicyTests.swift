import Foundation
import XCTest
@testable import ATHLTH

final class CommunityDiscoveryAndRefreshPolicyTests: XCTestCase {
    func testDiscoveryMatchesCaseAccentsAndWhitespace() {
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "  lop  TROMS  ",
            in: ["Løpeklubb", "Trøms", "Utholdenhet"]
        ))
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "styrke",
            in: ["STYRKEKLUBBEN"]
        ))
    }

    func testDiscoveryNeedsEverySearchWordButDoesNotNeedOneField() {
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "fjell bodø",
            in: ["Fjelltrening", "Bodø"]
        ))
        XCTAssertFalse(ATHLTHCommunityDiscoveryPolicy.matches(
            "fjell oslo",
            in: ["Fjelltrening", "Bodø"]
        ))
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "",
            in: []
        ))
    }

    func testAllDiscoveryCategoriesHaveDistinctIdentifiersAndTitles() {
        let categories = ATHLTHCommunityDiscoveryCategory.allCases
        XCTAssertEqual(categories.count, 4)
        XCTAssertEqual(Set(categories.map(\.id)).count, categories.count)
        XCTAssertFalse(categories.contains { $0.localizedTitle.isEmpty })
    }

    func testRefreshGroupsProblemsByAffectedArea() {
        let areas = ATHLTHCommunityRefreshPolicy.failedAreas(
            events: false,
            clubs: true,
            weekly: false,
            friends: false,
            messages: true,
            live: false
        )
        XCTAssertEqual(areas, [.clubs, .messages])
        let notice = ATHLTHCommunityRefreshPolicy.notice(for: areas)
        XCTAssertNotNil(notice)
        XCTAssertFalse(notice?.isEmpty ?? true)
    }

    func testSuccessfulRefreshRemovesErrorNotice() {
        let areas = ATHLTHCommunityRefreshPolicy.failedAreas(
            events: false, clubs: false, weekly: false,
            friends: false, messages: false, live: false
        )
        XCTAssertTrue(areas.isEmpty)
        XCTAssertNil(ATHLTHCommunityRefreshPolicy.notice(for: areas))
    }

    func testRefreshNoticeDeduplicatesAreas() {
        let notice = ATHLTHCommunityRefreshPolicy.notice(
            for: [.events, .events, .clubs]
        )
        XCTAssertNotNil(notice)
        XCTAssertEqual(notice?.components(separatedBy: ",").count, 2)
    }
}

final class ATHLTHClubHubCompactPolicyTests: XCTestCase {
    func testPreviewLimitsHeightAndKeepsPinnedClubFirst() {
        func club(_ name: String) -> CommunityGroupRecord {
            CommunityGroupRecord(id: UUID(), creatorID: UUID(), name: name,
                summary: "", locationName: "", visibility: "public", imageURL: nil,
                headerImageURL: nil, featuredChallengeID: nil, joinMode: "open",
                membersCanCreateContent: true, createdAt: Date(), updatedAt: Date())
        }
        let clubs = ["A", "B", "C", "D"].map(club)
        let ordered = ATHLTHClubHubPolicy.pinnedFirst(clubs, pinnedID: clubs[3].id)
        XCTAssertEqual(ordered.map(\.name), ["D", "A", "B", "C"])
        XCTAssertEqual(ATHLTHClubHubPolicy.membershipPreview(ordered).map(\.name), ["D", "A", "B"])
        XCTAssertEqual(ATHLTHClubHubPolicy.pinnedFirst(clubs, pinnedID: UUID()), clubs)
        XCTAssertEqual(ATHLTHClubHubPolicy.discoveryPreviewLimit(membershipCount: 0), 2)
        XCTAssertEqual(ATHLTHClubHubPolicy.discoveryPreviewLimit(membershipCount: 2), 1)
        XCTAssertEqual(ATHLTHClubHubPolicy.discoveryPreviewLimit(membershipCount: 3), 0)
        XCTAssertEqual(ATHLTHClubHubPolicy.discoveryPreviewLimit(membershipCount: 8), 0)
    }

    func testCancellationIsNotAnOperationFailure() {
        XCTAssertTrue(ATHLTHCommunityGroupErrorPolicy.isCancellation(CancellationError()))
        XCTAssertTrue(ATHLTHCommunityGroupErrorPolicy.isCancellation(URLError(.cancelled)))
        XCTAssertFalse(ATHLTHCommunityGroupErrorPolicy.isCancellation(URLError(.notConnectedToInternet)))
    }

    func testKnownActivityHeadlinesLocalizeWithoutChangingCustomTitles() {
        XCTAssertEqual(ATHLTHClubActivityPresentation.norwegianHeadline("New member joined"), "Nytt medlem i klubben")
        XCTAssertEqual(ATHLTHClubActivityPresentation.norwegianHeadline("New event: Intervall"), "Nytt arrangement: Intervall")
        XCTAssertEqual(ATHLTHClubActivityPresentation.norwegianHeadline("New challenge: 5 km"), "Ny utfordring: 5 km")
        XCTAssertEqual(ATHLTHClubActivityPresentation.norwegianHeadline("Lørdagstur"), "Lørdagstur")
        XCTAssertEqual(ATHLTHClubActivityPresentation.icon(kind: "member_joined"), "person.badge.plus")
    }
}
