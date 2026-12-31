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
            [.overview, .chat, .events]
        )
        XCTAssertEqual(Set(CommunityGroupsTab.visibleTabs).count, 3)
        // Only those who run the club have the last one.
        XCTAssertEqual(CommunityGroupsTab.tabs(managing: false), CommunityGroupsTab.visibleTabs)
        XCTAssertEqual(CommunityGroupsTab.tabs(managing: true), CommunityGroupsTab.visibleTabs + [.manage])
        // About the club opens from the menu, on top of the overview.
        XCTAssertEqual(CommunityGroupsTab(rawValue: "Members"), .members)
        XCTAssertEqual(CommunityGroupsTab.members.primaryTab, .overview)
        XCTAssertEqual(CommunityGroupsTab(rawValue: "Events"), .events)
        XCTAssertEqual(CommunityGroupsTab(rawValue: "Challenges"), .challenges)
    }

    func testEveryLinkStillLeadsToItsContent() {
        XCTAssertNil(CommunityGroupsTab.overview.page)
        XCTAssertNil(CommunityGroupsTab.chat.page)
        XCTAssertNil(CommunityGroupsTab.events.page)
        XCTAssertEqual(CommunityGroupsTab.activities.page, .log)
        XCTAssertEqual(CommunityGroupsTab.challenges.page, .competitions)
        XCTAssertEqual(CommunityGroupsTab.members.page, .about)
        for tab in CommunityGroupsTab.allCases {
            XCTAssertTrue(CommunityGroupsTab.tabs(managing: true).contains(tab.primaryTab), tab.rawValue)
            XCTAssertEqual(tab.primaryTab, tab.page == nil ? tab : .overview)
        }
        XCTAssertEqual(Set(CommunityGroupsTab.allCases.compactMap(\.page)), Set(CommunityClubPage.allCases))
    }

    func testANewSessionStartsOnTheChosenDayButNeverInThePast() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 16, minute: 30)))
        let soon = now.addingTimeInterval(3_600)
        let friday = try XCTUnwrap(calendar.date(byAdding: .day, value: 3, to: now))
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        XCTAssertEqual(CommunityClubCalendarPolicy.suggestedStart(on: now, now: now, calendar: calendar), soon)
        XCTAssertEqual(CommunityClubCalendarPolicy.suggestedStart(on: yesterday, now: now, calendar: calendar), soon)
        XCTAssertEqual(CommunityClubCalendarPolicy.suggestedStart(on: friday, now: now, calendar: calendar),
                       friday.addingTimeInterval(3_600))
    }

    func testCupsAndLeaguesFillTheirDaysInTheClubCalendar() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 22)))
        func day(_ offset: Int) -> Date { now.addingTimeInterval(Double(offset) * 86_400) }
        func period(_ status: String, planned: Date? = nil, started: Date? = nil,
                    ends: Date? = nil, completed: Date? = nil) -> ClosedRange<Date>? {
            CommunityClubCalendarPolicy.competitionPeriod(
                status: status, planned: planned, started: started, created: day(-3),
                ends: ends, completed: completed, now: now)
        }
        func days(_ period: ClosedRange<Date>) -> [Int] {
            (-5...8).filter { CommunityClubCalendarPolicy.includes(period, on: day($0), calendar: calendar) }
        }
        // Planned for later: not on the days before it starts.
        XCTAssertEqual(days(try XCTUnwrap(period("inviting", planned: day(2), ends: day(5)))), [2, 3, 4, 5])
        // A planned start without an end is shown on the day it starts.
        XCTAssertEqual(days(try XCTUnwrap(period("inviting", planned: day(2)))), [2])
        // Running without an end: until today, never into the future.
        XCTAssertEqual(days(try XCTUnwrap(period("active", started: day(-1)))), [-1, 0])
        XCTAssertEqual(days(try XCTUnwrap(period("completed", started: day(-2), ends: day(6), completed: day(-1)))), [-2, -1])
        XCTAssertNil(period("cancelled", planned: day(1)))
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
