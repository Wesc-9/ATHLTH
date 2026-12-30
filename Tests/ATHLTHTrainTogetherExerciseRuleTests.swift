import XCTest
@testable import ATHLTH

final class ATHLTHTrainTogetherExerciseRuleTests: XCTestCase {
    private func steps(_ done: [Bool], groups: [UUID?]? = nil) -> [TrainTogetherExerciseStep] {
        done.enumerated().map {
            TrainTogetherExerciseStep(index: $0.offset, groupID: groups?[$0.offset] ?? nil, done: $0.element)
        }
    }

    private func partner(_ done: [Bool], current: Int) -> TrainTogetherPartnerSteps {
        TrainTogetherPartnerSteps(userID: UUID(), name: "Kari", currentIndex: current, steps: steps(done))
    }

    func testWaitsOnlyAfterMyExerciseAndUntilThePartnerFinishesIt() {
        let behind = partner([false, false], current: 0)
        XCTAssertTrue(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([false, false]), currentIndex: 0, partners: [behind]).isEmpty)
        XCTAssertEqual(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([true, false]), currentIndex: 0, partners: [behind]).count, 1)
        XCTAssertTrue(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([true, false]), currentIndex: 0, partners: [partner([true, false], current: 0)]).isEmpty)
        XCTAssertTrue(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([true, false]), currentIndex: 0, partners: [partner([false, false], current: 1)]).isEmpty)
    }

    func testSupersetIsOneStepAndAFinishedWorkoutNeverWaits() {
        let group = UUID()
        let mine = steps([true, true, false], groups: [group, group, nil])
        XCTAssertEqual(TrainTogetherExerciseRule.partnersStillWorking(
            mine: mine, currentIndex: 1, partners: [partner([true, false, false], current: 1)]).count, 1)
        XCTAssertTrue(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([true, true]), currentIndex: 1, partners: [partner([false, false], current: 0)]).isEmpty)
    }

    private func turn(_ pace: String?, starts: Bool, mine: Int, theirs: Int, current: Int = 0) -> TrainTogetherSetTurn? {
        TrainTogetherExerciseRule.setTurn(
            pace: pace, iStart: starts,
            mine: TrainTogetherExerciseStep(index: 0, done: false, doneSets: mine),
            partner: TrainTogetherPartnerSteps(userID: UUID(), name: "Kari", currentIndex: current,
                steps: [TrainTogetherExerciseStep(index: 0, done: false, doneSets: theirs)]))
    }

    func testAlternatingSetsAlwaysGiveExactlyOneAthleteTheTurn() {
        for (mine, theirs) in [(0, 0), (1, 0), (1, 1), (0, 1)] {
            let organizer = turn("alternate", starts: true, mine: mine, theirs: theirs)
            let guest = turn("alternate", starts: false, mine: theirs, theirs: mine)
            XCTAssertNotEqual(organizer == .mine, guest == .mine)
        }
        XCTAssertEqual(turn("alternate", starts: true, mine: 0, theirs: 0), .mine)
        XCTAssertNil(turn("alternate", starts: true, mine: 0, theirs: 0, current: 1))
    }

    func testWaitingAfterEachSetOnlyHoldsTheOneWhoIsAhead() {
        XCTAssertEqual(turn("together", starts: true, mine: 2, theirs: 1), .partner("Kari"))
        XCTAssertNil(turn("together", starts: true, mine: 1, theirs: 1))
        XCTAssertNil(turn("together", starts: true, mine: 1, theirs: 2))
        XCTAssertNil(turn(nil, starts: true, mine: 2, theirs: 0))
    }

    func testPartsOnlyNameTheOneThePartnerHasNotFinished() {
        func part(_ id: String, _ done: Bool) -> SocialWorkoutProgressItem {
            SocialWorkoutProgressItem(id: id, title: id, completed: done, current: false)
        }
        let mine = [part("Row", true), part("Run", false)]
        XCTAssertEqual(TrainTogetherExerciseRule.partPartnerIsStillDoing(
            mine: mine, partner: [part("Row", false), part("Run", false)]), "Row")
        XCTAssertNil(TrainTogetherExerciseRule.partPartnerIsStillDoing(mine: mine, partner: mine))
        XCTAssertNil(TrainTogetherExerciseRule.partPartnerIsStillDoing(mine: mine, partner: []))
    }

    func testRulesSurviveSavingAndSharing() throws {
        var rules = TrainTogetherRules(oneAtATime: true)
        rules.setPace = "alternate"
        rules.competitionMetric = "reps"
        XCTAssertEqual(try JSONDecoder().decode(TrainTogetherRules.self, from: JSONEncoder().encode(rules)), rules)
    }

    func testBothPhonesMakeTheSameAgreedCompetition() {
        let session = UUID()
        XCTAssertEqual(TrainTogetherAgreedCompetition.id(for: session), TrainTogetherAgreedCompetition.id(for: session))
        XCTAssertNotEqual(TrainTogetherAgreedCompetition.id(for: session), TrainTogetherAgreedCompetition.id(for: UUID()))
        XCTAssertEqual(TrainTogetherAgreedCompetition.payload("reps")?.wholeWorkout, true)
        XCTAssertEqual(TrainTogetherAgreedCompetition.payload("distance")?.competitionCardioBasis, "distance")
        XCTAssertNil(TrainTogetherAgreedCompetition.payload("unknown"))
    }

    private func liveSet(_ number: Int, reps: Int?, kilograms: Double?, counts: Bool = true, sides: Int = 1) -> SocialWorkoutLiveSetSnapshot {
        SocialWorkoutLiveSetSnapshot(number: number, reps: reps, weightKilograms: kilograms, completed: true,
                                     counts: counts, sides: sides)
    }

    private func score(_ basis: String, _ sets: [SocialWorkoutLiveSetSnapshot]) -> Double? {
        TrainTogetherLiveScore.value(basis: basis, exercises: [
            SocialWorkoutLiveExerciseSnapshot(name: "Squat", exerciseIndex: 0, current: true, sets: sets)
        ], distance: nil, occurrence: nil)
    }

    func testLiveScoreCountsWorkingSetsAndNeverGuessesHiddenNumbers() {
        let sets = [liveSet(1, reps: 10, kilograms: 20, counts: false), liveSet(2, reps: 8, kilograms: 100),
                    liveSet(3, reps: 6, kilograms: 10, sides: 2)]
        XCTAssertEqual(score("reps", sets), 14)
        XCTAssertEqual(score("volume", sets), 920)
        XCTAssertEqual(score("weight", sets), 100)
        XCTAssertNil(score("volume", [liveSet(1, reps: nil, kilograms: nil)]))
        XCTAssertEqual(score("volume", []), 0)
    }

    func testSharedTargetIsOneOfTheServerMetrics() {
        let volume = TrainTogetherAgreedCompetition.payload("teamVolume", target: 5_000)
        XCTAssertEqual(volume?.metric, "cooperative")
        XCTAssertEqual(volume?.target, 5_000)
        XCTAssertEqual(volume.flatMap(TrainTogetherLiveScore.basis), "volume")
        XCTAssertEqual(TrainTogetherAgreedCompetition.payload("teamDistance").flatMap(TrainTogetherLiveScore.basis), "distance")
        XCTAssertTrue(TrainTogetherAgreedCompetition.targets("reps").isEmpty)
    }

    /// The type the organizer picked follows the workout; older ones are read
    /// from their content.
    func testSharedWorkoutShowsTheChosenType() throws {
        let workout = PlannedSession(
            id: UUID(), title: "Tur", kind: .custom, scheduledStart: nil,
            durationMinutes: 45, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
        var payload = SocialWorkoutInvitePayload(workout: workout)
        XCTAssertNil(payload.activityType)
        XCTAssertEqual(post("walking", payload).activityType, .walking)
        XCTAssertEqual(post("strength", nil).activityType, .strength)

        payload.activityType = ATHLTHPlannedWorkoutType.cycling.rawValue
        let restored = try JSONDecoder().decode(
            SocialWorkoutInvitePayload.self, from: JSONEncoder().encode(payload))
        XCTAssertEqual(post("custom", restored).activityType, .cycling)
        payload.activityType = "something-newer"
        XCTAssertEqual(post("running", payload).activityType, .running)
    }

    private func post(_ kind: String, _ payload: SocialWorkoutInvitePayload?) -> TrainTogetherPost {
        TrainTogetherPost(
            id: UUID(), creatorID: UUID(), creatorDisplayName: "Kari", creatorUsername: nil,
            creatorAvatarURL: nil, title: "Tur", workoutKind: kind, scheduledStart: Date(),
            durationMinutes: 45, distanceKilometers: nil, level: "all", broadArea: "Hamar",
            note: nil, maxGuests: 2, acceptedGuests: 0, status: .open, participationMode: nil,
            joinPolicy: nil, workoutPayload: payload, sourcePlannedSessionID: nil,
            socialWorkoutSessionID: nil, createdAt: Date(), updatedAt: nil)
    }
}
