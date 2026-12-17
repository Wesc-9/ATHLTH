import XCTest
@testable import ATHLTH

final class CommunityClubNavigationTests: XCTestCase {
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
