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

    private func event(starts: Date, hours: Double = 1, weekly: Bool = false, until: Date? = nil) -> CommunityGroupEventRecord {
        CommunityGroupEventRecord(
            id: UUID(), groupID: UUID(), creatorID: UUID(), title: "Løping", summary: "", activityType: "running",
            startsAt: starts, endsAt: starts.addingTimeInterval(hours * 3_600), meetingName: "", imageURL: nil,
            activityConfiguration: nil, status: "upcoming", organizerKind: .person, organizerUserID: nil, capacity: 12,
            rsvpDeadline: starts.addingTimeInterval(-3_600), meetingLatitude: nil, meetingLongitude: nil,
            repeatRule: weekly ? "weekly" : nil, repeatUntil: until, seriesID: nil, createdAt: starts, updatedAt: starts)
    }

    func testAttendanceOpensAnHourBeforeAndBelongsToTheRightWeek() {
        let start = Date(timeIntervalSince1970: 1_798_740_000), end = start.addingTimeInterval(3_600)
        XCTAssertFalse(ATHLTHClubAttendancePolicy.canCheckIn(start: start, end: end, now: start.addingTimeInterval(-3_601)))
        XCTAssertTrue(ATHLTHClubAttendancePolicy.canCheckIn(start: start, end: end, now: start.addingTimeInterval(-3_600)))
        XCTAssertTrue(ATHLTHClubAttendancePolicy.canCheckIn(start: start, end: end, now: end.addingTimeInterval(3_600)))
        XCTAssertFalse(ATHLTHClubAttendancePolicy.canCheckIn(start: start, end: end, now: end.addingTimeInterval(3_601)))
        XCTAssertTrue(ATHLTHClubAttendancePolicy.canMark(start: start, now: start.addingTimeInterval(13 * 86_400)))
        XCTAssertFalse(ATHLTHClubAttendancePolicy.canMark(start: start, now: start.addingTimeInterval(15 * 86_400)))

        let week: TimeInterval = 7 * 86_400
        let weekly = event(starts: start, weekly: true)
        // An hour after it ended the last one is still shown, two days later the next.
        XCTAssertEqual(ATHLTHClubAttendancePolicy.defaultStart(weekly, now: start.addingTimeInterval(week + 2 * 3_600)),
                       start.addingTimeInterval(week))
        XCTAssertEqual(ATHLTHClubAttendancePolicy.defaultStart(weekly, now: start.addingTimeInterval(week + 2 * 86_400)),
                       start.addingTimeInterval(2 * week))
        XCTAssertEqual(ATHLTHClubAttendancePolicy.defaultStart(event(starts: start), now: start.addingTimeInterval(week)), start)
        XCTAssertEqual(ATHLTHClubAttendancePolicy.dayKey(Date(timeIntervalSince1970: 1_798_761_599)), "2026-12-31")
    }

    func testTheClubPlanStartsOnMondayAndLateMembersGetWhatIsLeft() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Oslo"))
        func day(_ month: Int, _ day: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        }
        let monday = try day(10, 19)
        XCTAssertEqual(ATHLTHClubPlanCalendar.monday(of: try day(10, 25), calendar: calendar), monday)
        XCTAssertEqual(ATHLTHClubPlanCalendar.date("2026-10-19", calendar: calendar), monday)
        XCTAssertEqual(ATHLTHClubPlanCalendar.text(monday, calendar: calendar), "2026-10-19")
        // Summer time ends on 25 October.
        XCTAssertEqual(ATHLTHClubPlanCalendar.week(start: monday, now: try day(10, 25), calendar: calendar), 0)
        XCTAssertEqual(ATHLTHClubPlanCalendar.week(start: monday, now: try day(10, 26), calendar: calendar), 1)
        XCTAssertEqual(ATHLTHClubPlanCalendar.week(start: monday, now: try day(10, 18), calendar: calendar), -1)

        let weeks = (1...4).map { TrainingPlanWeek(id: UUID(), weekNumber: $0, title: "Uke \($0)", days: []) }
        let plan = TrainingPlan(id: UUID(), ownerID: UUID(), title: "Plan", summary: "", visibility: .privateOnly, version: 1,
                                weeks: weeks, tags: [], createdAt: monday, updatedAt: monday)
        let rest = try XCTUnwrap(ATHLTHClubPlanCalendar.remaining(plan, start: monday, now: try day(11, 4), calendar: calendar))
        XCTAssertEqual(rest.weeks.map(\.title), ["Uke 3", "Uke 4"])
        XCTAssertEqual(rest.weeks.map(\.weekNumber), [1, 2])
        XCTAssertEqual(rest.startDate, try day(11, 2))
        XCTAssertNil(ATHLTHClubPlanCalendar.remaining(plan, start: monday, now: try day(11, 16), calendar: calendar))
        XCTAssertEqual(ATHLTHClubPlanCalendar.remaining(plan, start: monday, now: try day(10, 1), calendar: calendar)?.weeks.count, 4)
    }

    func testCopiedSessionsKeepTheClockAndFiltersFollowTheClub() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Oslo"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 20, hour: 18)))
        let moved = ATHLTHClubSessionCopy.moved(start, days: 7, calendar: calendar)
        XCTAssertEqual(calendar.component(.hour, from: moved), 18)
        XCTAssertEqual(calendar.component(.day, from: moved), 27)
        let options = ATHLTHClubSessionCopy.options(event(starts: start, hours: 2, weekly: true), start: moved)
        XCTAssertEqual(options.endsAt, moved.addingTimeInterval(7_200))
        XCTAssertEqual(options.rsvpDeadline, moved.addingTimeInterval(-3_600))
        XCTAssertEqual(options.capacity, 12)
        XCTAssertFalse(options.repeatWeekly)

        XCTAssertEqual(ATHLTHClubCalendarFilter.choices(["running"], hasMine: false), [])
        XCTAssertEqual(ATHLTHClubCalendarFilter.choices(["running"], hasMine: true), [.all, .mine])
        XCTAssertEqual(ATHLTHClubCalendarFilter.choices(["strength", "running", "other"], hasMine: false),
                       [.all, .activity("running"), .activity("strength")])
        XCTAssertTrue(ATHLTHClubCalendarFilter.mine.includes(activity: "running", isMine: true))
        XCTAssertFalse(ATHLTHClubCalendarFilter.activity("strength").includes(activity: "running", isMine: true))

        calendar.firstWeekday = 2
        let october = CommunityClubCalendarPolicy.month(containing: start, calendar: calendar)
        XCTAssertEqual(october.count % 7, 0)
        XCTAssertEqual(october.filter { calendar.component(.month, from: $0) == 10 }.count, 31)
        XCTAssertEqual(calendar.component(.weekday, from: try XCTUnwrap(october.first)), 2)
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
