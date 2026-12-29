import XCTest
@testable import ATHLTH

final class ATHLTHClubWeeklyPlanTests: XCTestCase {
    private let oslo = TimeZone(identifier: "Europe/Oslo")!

    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    func testClubSuggestionsAreCompleteAndNotTheCommunityOnes() {
        let all = ATHLTHClubWeeklySuggestion.all
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertEqual(Set(all.map(\.norwegian)).count, all.count)
        // The weekly challenges the whole community gets, in both languages.
        let community: Set<String> = [
            "Fresh Start", "Steady Four", "Endurance Hours", "Three-Day Rhythm", "Half Marathon Week",
            "Community Distance Cup", "Easy Ninety", "Four-Day Flow", "Five Sessions", "Gentle Ten",
            "Time Challenge", "Distance 40", "Two to Start", "Community 25", "Five-Day Streak", "One Hour",
            "Active 150", "Community Session Cup", "Short and Sweet", "Steady 20", "Community Time Cup",
            "Two-Day Spark", "Four Session Challenge", "Three to Thrive", "Two Active Hours", "30K Challenge",
            "New Year Kickoff", "Heart Run", "17. mai Miles", "Halloween Night Run", "Christmas Run", "Finish Strong",
            "Frisk start", "Fire gode økter", "Ti rolige kilometer", "To økter er nok", "Kort og godt", "Jevne 20 km",
            "Vinterkilometer", "Påskejakten", "Vårstart", "Sommerrekken", "Tilbake til rutinen", "Sterk avslutning"
        ]
        for idea in all {
            XCTAssertFalse(community.contains(idea.english), idea.id)
            XCTAssertFalse(community.contains(idea.norwegian), idea.id)
            let item = idea.item(people: 8)
            XCTAssertTrue(item.isReady, idea.id)
            XCTAssertNotNil(item.artwork, idea.id)
            var same = item
            same.choose(metric: item.metric)
            XCTAssertEqual(same, item, "\(idea.id) mixes a goal and an activity that do not fit")
        }
        for month in 1...12 {
            let kinds = Set(ATHLTHClubWeeklySuggestion.available(month: month).map(\.category))
            XCTAssertEqual(kinds, Set(ATHLTHClubWeeklySuggestion.Category.allCases), "Month \(month)")
        }
    }

    func testGoalsFollowTheClubAndAreEasyToRemember() throws {
        typealias Goal = ATHLTHClubWeeklyGoal
        XCTAssertEqual(Goal.target(perMember: 12, people: 1, metric: .distanceKM), 12)
        XCTAssertEqual(Goal.target(perMember: 12, people: 9, metric: .distanceKM), 110)
        XCTAssertEqual(Goal.target(perMember: 3, people: 0, metric: .workouts), 3)
        XCTAssertEqual(Goal.target(perMember: 1, people: 1, level: .light, metric: .workouts), 1)
        XCTAssertEqual(Goal.target(perMember: 5_000, people: 7, metric: .strengthVolume), 35_000)
        let light = Goal.target(perMember: 120, people: 8, level: .light, metric: .activeMinutes)
        let tough = Goal.target(perMember: 120, people: 8, level: .tough, metric: .activeMinutes)
        XCTAssertLessThan(light, 960)
        XCTAssertGreaterThan(tough, 960)
        let marathon = try XCTUnwrap(ATHLTHClubWeeklySuggestion.all.first { $0.id == "shared-marathon" })
        XCTAssertEqual(marathon.item(people: 1).target, 42.2, accuracy: 0.01)
        XCTAssertEqual(marathon.item(people: 8).target, 84.4, accuracy: 0.01)
    }

    func testAGoalForEachMemberDoesNotDependOnTheClub() throws {
        let reflex = try XCTUnwrap(ATHLTHClubWeeklySuggestion.all.first { $0.id == "reflex-week" })
        XCTAssertEqual(reflex.item(people: 40, individual: true).target, 3)
        XCTAssertTrue(reflex.item(people: 40, individual: true).isPerMember)
        XCTAssertEqual(reflex.item(people: 40).target, 120)
        XCTAssertFalse(reflex.item(people: 40).isPerMember)
        // Ideas about sharing are not offered to each member.
        let individual = ATHLTHClubWeeklySuggestion.available(month: 1, individual: true)
        XCTAssertFalse(individual.contains { $0.id == "shared-marathon" || $0.id == "relay-baton" })
        for month in 1...12 {
            let kinds = Set(ATHLTHClubWeeklySuggestion.available(month: month, individual: true).map(\.category))
            XCTAssertEqual(kinds, Set(ATHLTHClubWeeklySuggestion.Category.allCases), "Month \(month)")
        }
        let starts = [try date("2027-01-11T05:00:00Z"), try date("2027-01-18T05:00:00Z")]
        XCTAssertTrue(ATHLTHClubWeeklySuggestion.series(starts: starts, people: 9, already: [], individual: true)
            .allSatisfy(\.isPerMember))
        // Plans saved before the choice existed are shared.
        let old = #"{"id":"a","title":"A","summary":"","metric":"workouts","target":4}"#
        XCTAssertFalse(try JSONDecoder().decode(ATHLTHClubWeeklyItem.self, from: Data(old.utf8)).isPerMember)
    }

    func testOnlyThoseWhoReachTheGoalAloneHaveMadeIt() throws {
        let club = UUID(), id = UUID(), strong = UUID(), halfway = UUID()
        func challenge(individual: Bool?) throws -> CommunityGroupChallengeRecord {
            let field = individual.map { ",\"goal_per_member\":\($0)" } ?? ""
            let row = """
            {"id":"\(id)","group_id":"\(club)","creator_id":"\(strong)","title":"Fire hver","summary":"",
             "metric":"workouts","target_value":4,"starts_at":"2027-01-11T05:00:00Z","ends_at":"2027-01-17T22:59:59Z",
             "challenge_kind":"weekly","status":"upcoming","organizer_kind":"group","scoring_mode":"cumulative",
             "route_verification_enabled":false,"route_tolerance_meters":100,"join_required":true,
             "created_at":"2027-01-10T05:00:00Z","updated_at":"2027-01-10T05:00:00Z"\(field)}
            """
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(CommunityGroupChallengeRecord.self, from: Data(row.utf8))
        }
        func workout(_ user: UUID, status: String = "not_required", challenge: UUID) -> CommunityGroupChallengeWorkoutRecord {
            CommunityGroupChallengeWorkoutRecord(
                challengeID: challenge, userID: user, workoutID: UUID(), contribution: 1, routeMatchPercent: nil,
                verificationStatus: status, isManual: false, manualNote: nil, createdAt: Date())
        }
        let rows = (0..<4).map { _ in workout(strong, challenge: id) }
            + (0..<3).map { _ in workout(halfway, challenge: id) }
            + [workout(halfway, status: "unverified", challenge: id), workout(halfway, challenge: UUID())]
        let own = try challenge(individual: true)
        XCTAssertTrue(own.isGoalPerMember)
        XCTAssertEqual(own.finishers(rows), [strong])
        XCTAssertFalse(try challenge(individual: false).isGoalPerMember)
        XCTAssertFalse(try challenge(individual: nil).isGoalPerMember)
    }

    func testRolesAreOrderedAndCoachesAreShown() {
        typealias Role = ATHLTHClubMemberRole
        let order = [Role.rank("owner"), Role.rank("admin"), Role.rank("contributor"),
                     Role.rank("member", isCoach: true), Role.rank("member")]
        XCTAssertEqual(order, order.sorted())
        XCTAssertEqual(Set(order).count, 5)
        XCTAssertNotEqual(Role.title("member", isCoach: true), Role.title("member"))
        XCTAssertTrue(Role.title("admin", isCoach: true).hasPrefix(Role.title("admin")))
    }

    func testAGoalAndAnActivityAlwaysFitTogether() {
        var item = ATHLTHClubWeeklyItem(title: "A")
        item.choose(metric: .strengthVolume)
        XCTAssertEqual(item.activity, "strength")
        item.choose(activity: "running")
        XCTAssertEqual(item.metric, .workouts)
        item.choose(metric: .distanceKM)
        XCTAssertEqual(item.activity, "running")
        item.choose(activity: "strength")
        XCTAssertEqual(item.metric, .workouts)
        XCTAssertEqual(item.configuration?.mode, .strength)
        item.choose(activity: nil)
        XCTAssertNil(item.configuration)
    }

    func testWeeksStartAtTheChosenTimeAlsoWhenTheClockChanges() throws {
        // Tuesday 23 March 2027. Summer time starts on Sunday 28 March.
        let now = try date("2027-03-23T11:00:00Z")
        let starts = ATHLTHClubWeeklyCalendar.starts(weekday: 1, minute: 360, days: 7, after: now, count: 2, zone: oslo)
        let expected = [try date("2027-03-29T04:00:00Z"), try date("2027-04-05T04:00:00Z")]
        XCTAssertEqual(starts, expected)
        let monday = try date("2027-03-22T05:00:00Z")
        XCTAssertEqual(ATHLTHClubWeeklyCalendar.end(of: monday, days: 7, zone: oslo), try date("2027-03-28T21:59:59Z"))
        let sunday = ATHLTHClubWeeklyCalendar.next(weekday: 7, minute: 20 * 60, after: now, zone: oslo)
        XCTAssertEqual(sunday, try date("2027-03-28T18:00:00Z"))
    }

    func testAWeekThatIsTakenIsSkipped() throws {
        let now = try date("2027-01-05T12:00:00Z")
        let first = try date("2027-01-04T05:00:00Z"), last = try date("2027-01-13T05:00:00Z")
        let starts = ATHLTHClubWeeklyCalendar.starts(weekday: 1, minute: 360, days: 7, after: now, count: 1,
                                                    zone: oslo, taken: [first...last])
        XCTAssertEqual(starts, [try date("2027-01-18T05:00:00Z")])
    }

    func testAnAutomaticListIsVariedAndNeverRepeatsWhatIsThere() throws {
        let now = try date("2027-01-05T12:00:00Z")
        let starts = ATHLTHClubWeeklyCalendar.starts(weekday: 1, minute: 360, days: 7, after: now, count: 8, zone: oslo)
        let first = ATHLTHClubWeeklySuggestion.series(starts: starts, people: 6, already: [])
        XCTAssertEqual(first.count, 8)
        let ids = first.compactMap(\.suggestion)
        XCTAssertEqual(Set(ids).count, 8)
        let kinds = ids.compactMap { id in ATHLTHClubWeeklySuggestion.all.first { $0.id == id }?.category }
        for (one, next) in zip(kinds, kinds.dropFirst()) { XCTAssertNotEqual(one, next) }
        let more = ATHLTHClubWeeklySuggestion.series(starts: Array(starts.prefix(4)), people: 6, already: first)
        XCTAssertTrue(Set(more.compactMap(\.suggestion)).isDisjoint(with: ids))
    }

    func testTheSavedPlanTakesTurns() throws {
        let row = """
        {"group_id":"29120000-0000-0000-0000-000000000001","enabled":true,"weekday":1,"start_minute":360,
         "duration_days":7,"repeats":true,"time_zone":"Europe/Oslo","next_index":1,
         "next_start_at":"2027-01-11T05:00:00Z","items":[
         {"id":"a","title":"Dugnaden","summary":"","metric":"active_minutes","target":300,"image":"athlth-asset://GoalRunning"},
         {"id":"b","title":"Løftet","summary":"","metric":"strength_volume_kg","target":9000,"activity":"strength"}]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let plan = try decoder.decode(ATHLTHClubWeeklyPlan.self, from: Data(row.utf8))
        XCTAssertEqual(plan.queue.map(\.id), ["b", "a"])
        let next = try XCTUnwrap(plan.next(taken: [], now: try date("2027-01-05T12:00:00Z")))
        XCTAssertEqual(next.item.id, "b")
        XCTAssertEqual(next.start, try date("2027-01-11T05:00:00Z"))

        var draft = ATHLTHClubWeeklyPlanDraft(plan: plan)
        XCTAssertEqual(draft, ATHLTHClubWeeklyPlanDraft(plan: plan))
        draft.move("a", by: -1)
        XCTAssertEqual(draft.items.map(\.id), ["a", "b"])
        draft.move("a", by: -1)
        XCTAssertEqual(draft.items.map(\.id), ["a", "b"])
        var changed = draft.items[1]
        changed.title = "Nytt navn"
        draft.put(changed)
        XCTAssertEqual(draft.items.map(\.title), ["Dugnaden", "Nytt navn"])
        XCTAssertTrue(draft.canSave)
        draft.items = []
        XCTAssertFalse(draft.canSave)
        draft.enabled = false
        XCTAssertTrue(draft.canSave)
    }
}

final class ATHLTHClubNotificationChoicesTests: XCTestCase {
    func testQuickChoicesAndSingleTopics() {
        var choices = ATHLTHClubNotificationChoices()
        XCTAssertEqual(choices.preset, .all)
        choices.apply(.important)
        XCTAssertEqual(choices.preset, .important)
        XCTAssertFalse(choices.isOn(.chat))
        XCTAssertTrue(choices.isOn(.replies))
        choices.set(.events, on: false)
        XCTAssertNil(choices.preset)
        choices.apply(.silent)
        XCTAssertFalse(choices.isOn(.events))
        XCTAssertTrue(choices.isOn(.requests), "Requests are answered also in a silent club")

        // One topic in a silent club turns on that topic only.
        choices.set(.matches, on: true)
        XCTAssertFalse(choices.muted)
        XCTAssertEqual(ATHLTHClubNotificationChoices.Topic.member.filter(choices.isOn), [.matches])
        choices.set(.matches, on: false)
        XCTAssertEqual(choices.preset, .silent)
        choices.set(.requests, on: false)
        choices.apply(.all)
        XCTAssertFalse(choices.isOn(.requests), "Quick choices leave requests alone")
        XCTAssertEqual(choices.preset, .all)
    }

    func testAPauseEndsByItself() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Oslo"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 23)))
        var choices = ATHLTHClubNotificationChoices()
        XCTAssertFalse(choices.isPaused(at: now))
        let end = ATHLTHClubNotificationChoices.Pause.morning.end(from: now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.day, .hour], from: end), DateComponents(day: 30, hour: 7))
        choices.pausedUntil = end
        XCTAssertTrue(choices.isPaused(at: now))
        XCTAssertFalse(choices.isPaused(at: end))
    }

    func testChoicesSurviveTheAccount() throws {
        var choices = ATHLTHClubNotificationChoices()
        choices.set(.posts, on: false)
        choices.set(.requests, on: false)
        let record = CommunityGroupNotificationPreferenceRecord(
            groupID: UUID(), userID: UUID(), choices: choices, updatedAt: Date(timeIntervalSince1970: 1_798_550_400))
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode(record)
        XCTAssertEqual(try decoder.decode(CommunityGroupNotificationPreferenceRecord.self, from: data), record)
        // The end of a pause must reach the server.
        let row = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(row["muted_until"] is NSNull)
        XCTAssertEqual(row["posts"] as? Bool, false)
        XCTAssertEqual(row["mode"] as? String, "all")

        // A row from before the choices existed means everything.
        let old = #"{"group_id":"29120000-0000-0000-0000-000000000001","user_id":"29120000-0000-0000-0000-000000000002","mode":"muted","updated_at":"2026-12-01T10:00:00Z"}"#
        let read = try decoder.decode(CommunityGroupNotificationPreferenceRecord.self, from: Data(old.utf8))
        XCTAssertEqual(read.choices.preset, .silent)
        XCTAssertTrue(read.choices.off.isEmpty)
    }
}
