import XCTest
@testable import ATHLTH

final class ATHLTHClubCoachTests: XCTestCase {
    private var oslo: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo") ?? .current
        return calendar
    }

    private func day(_ month: Int, _ day: Int, hour: Int = 12, year: Int = 2027) throws -> Date {
        try XCTUnwrap(oslo.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }

    private func coach(from start: Date, to end: Date?, exercise: UUID? = nil) -> ATHLTHClubCoach {
        ATHLTHClubCoach(id: UUID(), group_id: UUID(), user_id: UUID(), exercise_id: exercise,
                        starts_at: start, ends_at: end)
    }

    func testARoleLastsToTheEndOfItsLastDay() throws {
        let start = try day(3, 22, hour: 21)
        XCTAssertNil(ATHLTHClubCoachLength.open.end(from: start, custom: start, calendar: oslo))
        // The clock changes on 28 March.
        let week = try XCTUnwrap(ATHLTHClubCoachLength.week.end(from: start, custom: start, calendar: oslo))
        XCTAssertEqual(week, try day(3, 30, hour: 0).addingTimeInterval(-1))
        let month = try XCTUnwrap(ATHLTHClubCoachLength.month.end(from: try day(1, 31), custom: start, calendar: oslo))
        XCTAssertEqual(month, try day(3, 1, hour: 0).addingTimeInterval(-1))
        let custom = try XCTUnwrap(ATHLTHClubCoachLength.custom.end(from: start, custom: try day(4, 2), calendar: oslo))
        XCTAssertEqual(custom, try day(4, 3, hour: 0).addingTimeInterval(-1))
        // A last day before the start still gives a role that can be saved.
        let early = try XCTUnwrap(ATHLTHClubCoachLength.custom.end(from: start, custom: try day(1, 1), calendar: oslo))
        XCTAssertGreaterThan(early, start)
        // Opening and saving a role again does not move its end.
        XCTAssertEqual(ATHLTHClubCoachLength.custom.end(from: start, custom: custom, calendar: oslo), custom)
    }

    func testOnlyARoleThatRunsNowCounts() throws {
        let now = try day(5, 1)
        XCTAssertTrue(coach(from: try day(4, 1), to: nil).isActive(at: now))
        let later = coach(from: try day(6, 1), to: nil)
        XCTAssertFalse(later.isActive(at: now))
        XCTAssertFalse(later.hasEnded(at: now))
        let ended = coach(from: try day(3, 1), to: now)
        XCTAssertFalse(ended.isActive(at: now))
        XCTAssertTrue(ended.hasEnded(at: now))
    }

    func testTheOwnerAndAdminsLeadWithoutBeingCoach() {
        XCTAssertEqual(["owner", "admin", "contributor", "member"].filter(ATHLTHClubMemberRole.leadsMatches), ["owner", "admin"])
    }

    func testPopularDaysHelpWhenASessionIsPlanned() throws {
        typealias Policy = ATHLTHClubPopularDayPolicy
        XCTAssertEqual(Policy.top([1, 0, 4, 0, 4, 2, 0]).map(\.day), [3, 5, 6])
        XCTAssertTrue(Policy.top([0, 0, 0, 0, 0, 0, 0]).isEmpty)
        XCTAssertTrue(Policy.top([]).isEmpty)
        // Friday 1 January 2027.
        let now = try day(1, 1)
        XCTAssertEqual(Policy.weekday(of: now, calendar: oslo), 5)
        XCTAssertEqual(Policy.next(1, keeping: try day(1, 20, hour: 18), now: now, calendar: oslo), try day(1, 4, hour: 18))
        XCTAssertEqual(Policy.next(5, keeping: try day(1, 20, hour: 18), now: now, calendar: oslo), try day(1, 1, hour: 18))
        XCTAssertEqual(Policy.next(5, keeping: try day(1, 20, hour: 9), now: now, calendar: oslo), try day(1, 8, hour: 9))
        XCTAssertEqual(Policy.next(7, keeping: now, now: now, calendar: oslo), try day(1, 3))
    }

    func testTheQuestionAboutTrainingDaysIsAskedOncePerClubAndAccount() throws {
        let suite = "club-days-" + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        typealias Prompt = ATHLTHClubTrainingDaysPrompt
        let club = UUID(), other = UUID(), me = UUID(), friend = UUID()
        XCTAssertFalse(Prompt.isDone(club: club, userID: me, defaults: store))
        Prompt.finish(club: club, userID: me, defaults: store)
        Prompt.finish(club: club, userID: me, defaults: store)
        XCTAssertTrue(Prompt.isDone(club: club, userID: me, defaults: store))
        XCTAssertFalse(Prompt.isDone(club: other, userID: me, defaults: store))
        XCTAssertFalse(Prompt.isDone(club: club, userID: friend, defaults: store))
        XCTAssertTrue(ATHLTHAccountPreferenceKeys.account.contains(Prompt.name))
    }

    func testTheRoleGuideFollowsTheRules() {
        func allowed(_ role: ATHLTHClubGuideRole, _ create: Bool = false) -> Set<ATHLTHClubAbility> {
            Set(ATHLTHClubAbility.allCases.filter { $0.isAllowed(for: role, membersCreate: create) })
        }
        XCTAssertEqual(allowed(.member), [.takePart])
        XCTAssertEqual(allowed(.member, true), [.takePart, .content])
        XCTAssertEqual(allowed(.coach), [.takePart, .content, .team, .compete])
        XCTAssertEqual(allowed(.contributor), [.takePart, .content, .posts, .weekly])
        XCTAssertEqual(allowed(.admin), Set(ATHLTHClubAbility.allCases).subtracting([.ownership]))
        XCTAssertEqual(allowed(.owner), Set(ATHLTHClubAbility.allCases))
        XCTAssertEqual(ATHLTHClubGuideRole(role: "member", isCoach: true), .coach)
        XCTAssertEqual(ATHLTHClubGuideRole(role: "admin", isCoach: true), .admin)
        XCTAssertEqual(ATHLTHClubGuideRole(role: "unknown", isCoach: false), .member)
    }

    func testEveryFormatUsesTheExerciseList() {
        var settings = ATHLTHTournamentCompetitionSettings()
        XCTAssertNil(settings.useExerciseList(activities: [.running]))
        XCTAssertNil(settings.selectedExerciseIDs)
        // An older draft where one sprint was the whole competition.
        settings.race.discipline = .sprint
        settings.race.targetDistanceMeters = 200
        let sprint = settings.useExerciseList(activities: [.running])
        XCTAssertEqual(sprint, .init(activity: .running, treadmill: false, metric: .distance, value: 200))
        XCTAssertEqual(sprint?.isSprint, true)
        XCTAssertEqual(settings.race.discipline, .workout)
        XCTAssertEqual(settings.selectedExerciseIDs, [])
        settings.race.discipline = .duration
        settings.race.targetDurationSeconds = 600
        XCTAssertEqual(settings.useExerciseList(activities: [.walking]),
                       .init(activity: .walking, treadmill: false, metric: .duration, value: 600))
        settings.race.discipline = .laps
        XCTAssertNil(settings.useExerciseList(activities: [.running]))
        XCTAssertEqual(settings.race.discipline, .workout)
        for meters in ATHLTHCompetitionCardioTarget.sprintMeters {
            XCTAssertTrue(ATHLTHCompetitionCardioTarget(activity: .running, treadmill: false,
                                                        metric: .distance, value: meters).isValid)
        }
    }

    func testAPrivateClubKeepsItsTeamToItself() throws {
        let json = """
        {"match_id":"\(UUID())","teams":[{"club_id":"\(UUID())","name":"Hemmelig","own":false,"locked":false,
         "member_count":null,"ready_count":null,"coach":null,"captain":null,"lineup":[],"bench":[],"members_hidden":true}]}
        """
        let lobby = try JSONDecoder().decode(ATHLTHClubLobby.self, from: Data(json.utf8))
        XCTAssertNil(lobby.teams[0].readyCount)
        XCTAssertNil(lobby.teams[0].coach)
        let answer = try JSONDecoder().decode(ATHLTHClubVisibleMembers.Answer.self, from: Data("{\"visible\":false}".utf8))
        XCTAssertFalse(answer.visible)
    }

    func testMapCreditsOpenTheRightPages() {
        XCTAssertEqual(ExploreMapCredit.link(for: "© OpenStreetMap contributors")?.host, "www.openstreetmap.org")
        XCTAssertEqual(ExploreMapCredit.link(for: "© Kartverket")?.host, "www.kartverket.no")
        XCTAssertNil(ExploreMapCredit.link(for: "Annet"))
    }

    func testTheFriendListTellsHowManyFit() {
        typealias Picker = ATHLTHCompetitionFriendPicker
        XCTAssertEqual(Picker.selectionText(chosen: 0, limit: 20, norwegian: true), "0 valgt · plass til 20")
        XCTAssertEqual(Picker.selectionText(chosen: 2, limit: 20, norwegian: true), "2 valgt · plass til 18 til")
        XCTAssertEqual(Picker.selectionText(chosen: 20, limit: 20, norwegian: true), "20 valgt · det er fullt")
        XCTAssertEqual(Picker.selectionText(chosen: 3, limit: .max, norwegian: false), "3 selected")
    }

    func testTheFirstStepsOfANewClub() throws {
        XCTAssertEqual(ATHLTHClubGettingStarted.finished(hasPicture: false, members: 1, sessions: 0, hasWeekly: false), [])
        XCTAssertEqual(ATHLTHClubGettingStarted.finished(hasPicture: true, members: 2, sessions: 1, hasWeekly: true),
                       Set(ATHLTHClubStep.allCases))
        XCTAssertEqual(ATHLTHClubGettingStarted.finished(hasPicture: false, members: 3, sessions: 0, hasWeekly: true),
                       [.members, .weekly])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "club-steps-\(UUID())"))
        let club = UUID(), account = UUID()
        XCTAssertFalse(ATHLTHClubGettingStarted.isDone(club: club, userID: account, defaults: defaults))
        ATHLTHClubGettingStarted.finish(club: club, userID: account, defaults: defaults)
        XCTAssertTrue(ATHLTHClubGettingStarted.isDone(club: club, userID: account, defaults: defaults))
        XCTAssertFalse(ATHLTHClubGettingStarted.isDone(club: club, userID: UUID(), defaults: defaults))
    }

    func testAFinishedWeekTellsHowItWent() {
        XCTAssertEqual(ATHLTHClubActivityLine.challengeResult(nil), "")
        XCTAssertEqual(ATHLTHClubActivityLine.challengeResult("42 / 40"), "42 / 40")
        let each = ATHLTHClubActivityLine.challengeResult("5 / 8 members")
        XCTAssertTrue(each.hasPrefix("5 "))
        XCTAssertFalse(each.contains("members"))
    }

    func testAPostFromTheClubNamesTheClub() throws {
        func item(_ headline: String) throws -> CommunityGroupActivityRecord {
            let row = """
            {"id":"\(UUID())","group_id":"\(UUID())","kind":"announcement","entity_id":"\(UUID())",
             "headline":"\(headline)","detail":"Hei","created_at":"2027-01-10T05:00:00Z"}
            """
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(CommunityGroupActivityRecord.self, from: Data(row.utf8))
        }
        let club = ATHLTHClubActivityLine.make(try item("New club post"), profile: nil, announcement: nil,
                                               event: nil, weeklyChallenge: false, clubName: "Testklubben")
        XCTAssertEqual(club.actor, "Testklubben")
        XCTAssertTrue(club.isFromClub)
        let person = ATHLTHClubActivityLine.make(try item("New group update"), profile: nil, announcement: nil,
                                                 event: nil, weeklyChallenge: false, clubName: "Testklubben")
        XCTAssertNotEqual(person.actor, "Testklubben")
        XCTAssertFalse(person.isFromClub)
    }

    func testThePeriodSaysWhatMatters() throws {
        let now = try day(5, 1)
        let texts = [coach(from: try day(4, 1), to: nil), coach(from: try day(4, 1), to: try day(7, 1)),
                     coach(from: try day(6, 1), to: nil), coach(from: try day(6, 1), to: try day(7, 1))].map { $0.period(at: now) }
        XCTAssertEqual(Set(texts).count, 4)
        XCTAssertFalse(texts.contains(""))
    }

    private func club(_ name: String) -> CommunityGroupRecord {
        CommunityGroupRecord(
            id: UUID(), creatorID: UUID(), name: name, summary: "", locationName: "Oslo",
            visibility: "public", imageURL: nil, headerImageURL: nil, featuredChallengeID: nil,
            joinMode: "open", membersCanCreateContent: true, createdAt: Date(), updatedAt: Date())
    }

    func testFriendsAndRivalsAreSuggestedInTheirOwnGroups() {
        let friend = club("Alfa"), rival = club("Beta"), hidden = club("Gamma")
        let circle = ATHLTHClubCircle.make(entries: [
            .init(other_club_id: rival.id, kind: "rival"), .init(other_club_id: friend.id, kind: "friend"),
            // One club is gone, and one has a kind this version does not know.
            .init(other_club_id: UUID(), kind: "friend"), .init(other_club_id: hidden.id, kind: "other")
        ], cards: [friend, rival, hidden])
        XCTAssertEqual(circle.ids, [friend.id, rival.id])
        XCTAssertEqual(circle.matching(.friend, search: "", excluding: []).map(\.id), [friend.id])
        XCTAssertEqual(circle.matching(.rival, search: "beta", excluding: []).map(\.id), [rival.id])
        XCTAssertTrue(circle.matching(.rival, search: "alfa", excluding: []).isEmpty)
        XCTAssertTrue(circle.matching(.rival, search: "", excluding: [rival.id]).isEmpty)
    }

    func testEditingAPlannedWorkoutKeepsWhatTheEditorDoesNotShow() throws {
        var planned = PlannedSession(id: UUID(), title: "Styrke", kind: .strength, scheduledStart: try day(5, 1),
                                     durationMinutes: 45, routeID: nil, exercises: [], notes: "Husk matte")
        planned.audioCoachConfiguration = .disabled
        var edited = PlannedSession(id: UUID(), title: "Styrke B", kind: .strength, scheduledStart: nil,
                                    durationMinutes: 60, routeID: nil, exercises: [], notes: nil)
        edited.gearIDs = [UUID()]
        let start = try day(5, 2)
        let result = planned.applyingCalendarEdit(edited, start: start)
        XCTAssertEqual(result.id, planned.id)
        XCTAssertEqual(result.notes, "Husk matte")
        XCTAssertEqual(result.title, "Styrke B")
        XCTAssertEqual(result.durationMinutes, 60)
        XCTAssertEqual(result.scheduledStart, start)
        XCTAssertEqual(result.gearIDs, edited.gearIDs)
    }
}
