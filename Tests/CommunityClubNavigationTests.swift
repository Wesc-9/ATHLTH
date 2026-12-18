import XCTest
@testable import ATHLTH

final class CommunityClubNavigationTests: XCTestCase {
    func testClubChatAcknowledgesIncomingOnceAndPollsOnlySentMessages() {
        let owner = UUID()
        let group = UUID()
        func message(_ sender: UUID) -> CommunityGroupMessageRecord {
            CommunityGroupMessageRecord(id: UUID(), groupID: group, senderID: sender,
                senderName: "Test", body: "Hello", createdAt: Date())
        }
        let incoming = message(UUID())
        let outgoing = message(owner)
        let page = [incoming, outgoing]
        XCTAssertEqual(ClubChatReadPolicy.receiptIDs(page, owner: owner, acknowledge: true),
                       [incoming.id, outgoing.id])
        XCTAssertEqual(ClubChatReadPolicy.receiptIDs(page, owner: owner, acknowledge: false), [outgoing.id])
        XCTAssertTrue(ClubChatReadPolicy.receiptIDs([incoming], owner: owner, acknowledge: false).isEmpty)
    }

    func testReadMarkerRequiresLoadedPageAndDoesNotClearNewerInboxPreview() {
        let now = Date(timeIntervalSince1970: 1234)
        XCTAssertFalse(ClubChatReadPolicy.mayAcknowledge(visible: nil, latest: now))
        XCTAssertFalse(ClubChatReadPolicy.mayAcknowledge(visible: now, latest: now.addingTimeInterval(1)))
        XCTAssertTrue(ClubChatReadPolicy.mayAcknowledge(visible: now, latest: now))
        XCTAssertTrue(ClubChatReadPolicy.mayAcknowledge(visible: now, latest: nil))
    }

    func testClubSectionsHaveDirectDestinations() {
        XCTAssertEqual(
            CommunityGroupsTab.visibleTabs,
            [.overview, .activities, .events, .challenges, .chat, .members]
        )
        XCTAssertEqual(Set(CommunityGroupsTab.visibleTabs).count, 6)
        XCTAssertEqual(CommunityGroupsTab(rawValue: "Events"), .events)
        XCTAssertEqual(CommunityGroupsTab(rawValue: "Challenges"), .challenges)
    }

    func testClubActivitiesHaveDistinctSections() {
        XCTAssertEqual(CommunityGroupActivityCategory.allCases, [.events, .challenges])
        XCTAssertNotEqual(
            CommunityGroupActivityCategory.events.localizedTitle,
            CommunityGroupActivityCategory.challenges.localizedTitle
        )
    }

    func testHistoricalEventAndChallengeTabCasesRemainResolvable() {
        XCTAssertTrue(CommunityGroupsTab.allCases.contains(.events))
        XCTAssertTrue(CommunityGroupsTab.allCases.contains(.challenges))
    }
}
