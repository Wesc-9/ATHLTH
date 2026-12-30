import XCTest
@testable import ATHLTH

final class ATHLTHClubChallengeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_550_400)

    private func ready() -> ATHLTHClubChallengeDraft {
        var draft = ATHLTHClubChallengeDraft(source: UUID(), opponent: UUID(), now: now)
        draft.measurement.templateID = UUID()
        draft.measurement.name = "Løp 5 km"
        return draft
    }

    func testANewChallengeOnlyNeedsAnOpponentAndSomethingToCompeteIn() throws {
        var draft = ATHLTHClubChallengeDraft(now: now)
        XCTAssertEqual(draft.missing(now: now), .club)
        draft.source = UUID()
        XCTAssertEqual(draft.missing(now: now), .opponent)
        draft.opponent = draft.source
        XCTAssertEqual(draft.missing(now: now), .opponent, "A club cannot meet itself")
        draft.opponent = UUID()
        XCTAssertEqual(draft.missing(now: now), .measurement)
        draft.measurement.templateID = UUID()
        XCTAssertNil(draft.missing(now: now))
        XCTAssertGreaterThanOrEqual(draft.startsAt.timeIntervalSince(now), 3 * 86_400)
        XCTAssertEqual(draft.resolvedTitle(sourceName: String(repeating: "a", count: 60), opponentName: String(repeating: "b", count: 60)).count, 80)
    }

    func testDeadlinesAlwaysFitBeforeTheStart() {
        let leads: [TimeInterval] = [3_600, 6 * 3_600, 86_400, 3 * 86_400, 30 * 86_400]
        for lead in leads {
            let start = now.addingTimeInterval(lead)
            let deadlines = ATHLTHClubChallengeDraft.deadlines(start: start, now: now)
            XCTAssertGreaterThan(deadlines.registration, now, "\(lead)")
            XCTAssertGreaterThan(deadlines.lineup, deadlines.registration)
            XCTAssertGreaterThan(start, deadlines.lineup)
        }
        var draft = ready()
        let length = draft.endsAt.timeIntervalSince(draft.startsAt)
        draft.moveStart(to: now.addingTimeInterval(20 * 86_400))
        XCTAssertEqual(draft.endsAt.timeIntervalSince(draft.startsAt), length, accuracy: 1)
        draft.ownDeadlines = true
        draft.ownLineup = draft.startsAt.addingTimeInterval(60)
        XCTAssertEqual(draft.missing(now: now), .dates)
    }

    func testWhatIsSentFollowsTheChoices() throws {
        var draft = ready()
        draft.absencePercent = 10
        draft.captainDouble = true
        let first = try XCTUnwrap(draft.parameters(title: "A mot B", now: now)?.first)
        XCTAssertEqual(first.p_template, draft.measurement.templateID)
        XCTAssertNil(first.p_exercise)
        XCTAssertEqual(first.p_absence_percent, 10)
        XCTAssertFalse(first.p_captain_double, "Only used when athletes meet one against one")
        XCTAssertEqual(first.p_minimum_team_size, 3)

        draft.aggregation = "points"
        draft.measurement.change(to: "weight")
        XCTAssertNil(draft.measurement.templateID)
        XCTAssertNil(draft.parameters(title: "A mot B", now: now), "The exercise must be chosen again")
        draft.measurement.exerciseID = UUID()
        let points = try XCTUnwrap(draft.parameters(title: "A mot B", now: now)?.first)
        XCTAssertEqual(points.p_absence_percent, 0)
        XCTAssertTrue(points.p_captain_double)
        XCTAssertNotNil(points.p_exercise)
    }

    func testOneAgainstOneIsOneAthleteFromEachClub() throws {
        var draft = ready()
        draft.shortTeamPolicy = "normal"
        draft.count(by: "points")
        XCTAssertEqual(draft.teamSize, 1)
        let duel = try XCTUnwrap(draft.parameters(title: "A mot B", now: now)?.first)
        XCTAssertEqual(duel.p_team_size, 1)
        XCTAssertEqual(duel.p_minimum_team_size, 1)
        draft.teamSize = 4
        draft.count(by: "points")
        XCTAssertEqual(draft.teamSize, 4, "Choosing the same again changes nothing")
        draft.teamSize = 1
        draft.addRound()
        draft.count(by: "total")
        XCTAssertEqual(draft.teamSize, 3)
        XCTAssertEqual(draft.extraRounds.first?.teamSize, 2)
        XCTAssertFalse(ATHLTHClubChallengeDraft.teamSizes("average").contains(1))
    }

    func testSeveralExercisesFollowEachOther() throws {
        var draft = ready()
        draft.addRound()
        XCTAssertEqual(draft.missing(now: now), .rounds)
        draft.extraRounds[0].measurement.exerciseID = UUID()
        draft.extraRounds[0].measurement.name = "Knebøy"
        let entries = try XCTUnwrap(draft.parameters(title: "A mot B", now: now))
        XCTAssertEqual(entries.map(\.p_title), ["Løp 5 km", "Knebøy"])
        XCTAssertEqual(entries[0].p_registration_deadline, entries[1].p_registration_deadline)
        XCTAssertGreaterThanOrEqual(entries[1].p_starts_at, entries[0].p_ends_at)
        draft.extraRounds[0].startsAt = draft.startsAt
        XCTAssertEqual(draft.missing(now: now), .rounds)
    }

    func testLaterExercisesFollowWhenTheTimeChanges() throws {
        var draft = ready()
        let first = draft.nextRound()
        draft.save(.init(measurement: first.measurement, teamSize: 2, startsAt: first.startsAt, endsAt: first.endsAt), round: nil)
        draft.addRound()
        func gaps() -> [TimeInterval] {
            [draft.extraRounds[0].startsAt.timeIntervalSince(draft.endsAt),
             draft.extraRounds[1].startsAt.timeIntervalSince(draft.extraRounds[0].endsAt)]
        }
        XCTAssertEqual(gaps(), [7_200, 7_200])
        draft.moveStart(to: draft.startsAt.addingTimeInterval(5 * 86_400))
        draft.moveEnd(to: draft.endsAt.addingTimeInterval(86_400))
        XCTAssertEqual(gaps(), [7_200, 7_200])
        draft.moveEnd(to: draft.startsAt)
        XCTAssertEqual(draft.endsAt.timeIntervalSince(draft.startsAt), 3_600, "Never ends before it starts")

        let id = draft.extraRounds[0].id
        XCTAssertEqual(draft.earliestStart(ofRound: id), draft.endsAt)
        draft.save(.init(measurement: ATHLTHClubMeasurement(metric: "weight"), teamSize: 4,
                         startsAt: draft.extraRounds[0].startsAt,
                         endsAt: draft.extraRounds[0].endsAt.addingTimeInterval(3_600)), round: id)
        XCTAssertEqual(gaps(), [7_200, 7_200])
        XCTAssertLessThan(draft.extraRounds[0].lineupDeadline, draft.extraRounds[0].startsAt)

        draft.removeExercise(nil)
        XCTAssertEqual(draft.measurement.metric, "weight", "The second exercise takes the first place")
        XCTAssertEqual(draft.teamSize, 4)
        XCTAssertEqual(draft.extraRounds.count, 1)
        draft.removeExercise(draft.extraRounds[0].id)
        draft.removeExercise(nil)
        XCTAssertFalse(draft.measurement.isComplete)
    }

    func testACalledOffMatchIsNeverShownAsAgreed() {
        func stage(_ status: String, _ state: String? = nil, signUp: Double = 1, teams: Double = 2,
                   start: Double = 3, end: Double = 10, canAnswer: Bool = false) -> ATHLTHClubMatchStage {
            func day(_ value: Double) -> Date { now.addingTimeInterval(value * 86_400) }
            return .resolve(status: status, scheduleState: state, registrationCloses: day(signUp), lineupCloses: day(teams),
                            startsAt: day(start), endsAt: day(end), canAnswer: canAnswer, now: now)
        }
        XCTAssertEqual(stage("accepted", "cancelled"), .calledOff)
        XCTAssertEqual(stage("accepted", "cancelled").group, .past)
        XCTAssertEqual(stage("accepted"), .signUp)
        XCTAssertEqual(stage("accepted", signUp: -1), .selection)
        XCTAssertEqual(stage("accepted", signUp: -2, teams: -1), .starting)
        XCTAssertEqual(stage("accepted", signUp: -3, teams: -2, start: -1), .live)
        XCTAssertEqual(stage("accepted", signUp: -9, teams: -8, start: -7, end: -1), .finished)
        XCTAssertEqual(stage("accepted", "completed"), .finished)
        XCTAssertEqual(stage("pending"), .awaitingOpponent)
        XCTAssertEqual(stage("pending", canAnswer: true), .awaitingYou)
        XCTAssertEqual(stage("pending", signUp: -1, canAnswer: true), .unanswered)
        XCTAssertEqual(stage("declined").group, .past)
        XCTAssertEqual(stage("cancelled"), .withdrawn)
    }
}
