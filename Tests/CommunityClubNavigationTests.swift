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
            [.overview, .chat, .events, .members]
        )
        XCTAssertEqual(Set(CommunityGroupsTab.visibleTabs).count, 4)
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

    func testUnifiedActivitySectionsAndLegacyLinks() {
        XCTAssertEqual(CommunityClubActivitySection.allCases, [.calendar, .events, .challenges, .log])
        XCTAssertEqual(CommunityGroupsTab.activities.primaryTab, .events)
        XCTAssertEqual(CommunityGroupsTab.activities.activitySection, .log)
        XCTAssertEqual(CommunityGroupsTab.challenges.primaryTab, .events)
        XCTAssertEqual(CommunityGroupsTab.challenges.activitySection, .challenges)
        XCTAssertEqual(CommunityGroupsTab.events.activitySection, .calendar)
    }

    func testCalendarWeekCrossesMonthBoundaryAndStartsMonday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        calendar.firstWeekday = 2
        let reference = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31)))
        let days = CommunityClubCalendarPolicy.week(containing: reference, calendar: calendar)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.map { calendar.component(.day, from: $0) }, [28, 29, 30, 31, 1, 2, 3])
        XCTAssertEqual(calendar.component(.weekday, from: try XCTUnwrap(days.first)), 2)
    }

    func testHistoricalEventAndChallengeTabCasesRemainResolvable() {
        XCTAssertTrue(CommunityGroupsTab.allCases.contains(.events))
        XCTAssertTrue(CommunityGroupsTab.allCases.contains(.challenges))
    }
}
