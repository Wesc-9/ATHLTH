import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCompetitionRaceRulesTests: XCTestCase {
    func testWinnerRequiresCompletePublishedUntiedStandings() {
        let a = UUID(), b = UUID()
        let first = ATHLTHTournamentSingleEventResult(userID: a, progress: "finished", score: 8, rank: 1)
        func winner(_ score: Double?, rank: Int?) -> UUID? {
            let other = ATHLTHTournamentSingleEventResult(userID: b, progress: "finished", score: score, rank: rank)
            return ATHLTHSharedScoreComparison.winner([other, first], expected: [a, b])
        }
        XCTAssertEqual(winner(0, rank: 2), a)
        XCTAssertNil(winner(8, rank: 2))
        XCTAssertNil(winner(5, rank: 1))
        XCTAssertNil(winner(nil, rank: 2))
        XCTAssertNil(winner(.nan, rank: 2))
        XCTAssertNil(winner(4, rank: nil))
        XCTAssertNil(ATHLTHSharedScoreComparison.winner([first], expected: [a, b]))
        XCTAssertNil(ATHLTHSharedScoreComparison.winner([first, first], expected: [a, b]))
    }

    func testOnlyPublishedRankedTotalsCanBeCompared() {
        let me = UUID(), rival = UUID()
        let mine = ATHLTHTournamentSingleEventResult(userID: me, progress: "finished", score: 0, rank: 2)
        var other = ATHLTHTournamentSingleEventResult(userID: rival, progress: "finished", score: nil, rank: 1)
        XCTAssertNil(ATHLTHSharedScoreComparison.gap([mine, other], userID: me))
        other = .init(userID: rival, progress: "finished", score: 5, rank: nil)
        XCTAssertNil(ATHLTHSharedScoreComparison.gap([mine, other], userID: me))
        other = .init(userID: rival, progress: "finished", score: 5, rank: 1)
        XCTAssertEqual(ATHLTHSharedScoreComparison.gap([mine, other], userID: me), 5)
        XCTAssertNil(ATHLTHSharedScoreComparison.gap([mine, other], userID: UUID()))
    }

    func testSharedWeightDraftRoundTripsAndRejectsOtherWeights() throws {
        let id = UUID()
        var draft = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .mostReps,
            libraryID: id, libraryName: "Front Squat")
        draft.loadMode = .shared
        draft.kilograms = 60
        draft.loadBasis = .totalKilograms
        draft.executionRules = "Fullt bevegelsesutslag"
        let restored = try JSONDecoder().decode(ATHLTHCompetitionMeasureDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertEqual(restored, draft)
        let sets = [
            ATHLTHCompetitionMeasureCalculator.CompletedSet(repetitions: 9, kilograms: 60, holdSeconds: nil),
            .init(repetitions: 20, kilograms: 40, holdSeconds: nil),
            .init(repetitions: 30, kilograms: nil, holdSeconds: nil)
        ]
        XCTAssertEqual(ATHLTHCompetitionMeasureCalculator.strength(restored, libraryID: id, sets: sets), 9)
        var rules = ATHLTHCompetitionRaceRules()
        rules.measureDrafts = [draft]
        XCTAssertFalse(rules.isOperational)
    }

    func testManualStrengthAttemptsValidateAgreedLoadTimeAndBestAttempt() {
        var rule = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .repsAtWeight,
            libraryID: UUID(), libraryName: "Front Squat")
        rule.kilograms = 60
        rule.attempts = 2
        let first = ATHLTHManualStrengthAttempt(repetitions: 8, kilograms: 60)
        let second = ATHLTHManualStrengthAttempt(repetitions: 10, kilograms: 60)
        XCTAssertEqual(ATHLTHManualStrengthAttempt.best([first, second], for: rule), 10)
        XCTAssertNil(ATHLTHManualStrengthAttempt.best([first, second, first], for: rule))
        XCTAssertNil(ATHLTHManualStrengthAttempt(repetitions: 20, kilograms: 40).result(for: rule))
        XCTAssertNil(ATHLTHManualStrengthAttempt(repetitions: 20).result(for: rule))
        rule.measure = .repsInTime
        rule.loadMode = .shared
        rule.durationSeconds = 60
        XCTAssertEqual(ATHLTHManualStrengthAttempt(repetitions: 12, kilograms: 60, seconds: 60).result(for: rule), 12)
        XCTAssertNil(ATHLTHManualStrengthAttempt(repetitions: 12, kilograms: 60, seconds: 61).result(for: rule))
        rule.measure = .fastestReps
        rule.repetitions = 10
        let fast = ATHLTHManualStrengthAttempt(repetitions: 10, kilograms: 60, seconds: 21)
        let slow = ATHLTHManualStrengthAttempt(repetitions: 10, kilograms: 60, seconds: 30)
        XCTAssertEqual(ATHLTHManualStrengthAttempt.best([fast, slow], for: rule), 21)
        XCTAssertNil(ATHLTHManualStrengthAttempt(repetitions: 9, kilograms: 60, seconds: 10).result(for: rule))
    }

    func testManualStrengthVolumeHoldAndRelativeStrength() {
        var rule = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .volume,
            libraryID: UUID(), libraryName: "Dumbbell Press")
        rule.loadBasis = .kilogramsPerHand
        let volume = ATHLTHManualStrengthAttempt(loadBasis: .kilogramsPerHand,
            volumeSets: [.init(repetitions: 10, kilograms: 20), .init(repetitions: 8, kilograms: 20)])
        XCTAssertEqual(volume.result(for: rule), 720)
        rule.loadBasis = .totalKilograms
        XCTAssertNil(volume.result(for: rule))
        rule.measure = .holdTime
        rule.loadMode = .bodyweight
        XCTAssertEqual(ATHLTHManualStrengthAttempt(kilograms: 0, seconds: 45).result(for: rule), 45)
        XCTAssertNil(ATHLTHManualStrengthAttempt(seconds: 45).result(for: rule))
        rule.measure = .relativeStrength
        XCTAssertEqual(ATHLTHManualStrengthAttempt(repetitions: 1, kilograms: 120, bodyMassKG: 80).result(for: rule), 1.5)
        XCTAssertNil(ATHLTHManualStrengthAttempt(repetitions: 1, kilograms: 120).result(for: rule))
    }

    func testManualMeasureMetricAndRuleIdentity() {
        let id = UUID()
        var rule = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .fastestReps,
            libraryID: id, libraryName: "Front Squat")
        var race = ATHLTHCompetitionRaceRules()
        race.measureDrafts = [rule]
        XCTAssertEqual(rule.manualMetric, "fastest_time")
        XCTAssertEqual(race.manualStrengthRule(libraryID: id), rule)
        XCTAssertNil(race.manualStrengthRule(libraryID: UUID()))
        XCTAssertFalse(race.isOperational)
        rule.id = UUID()
        race.measureDrafts?.append(rule)
        XCTAssertNil(race.manualStrengthRule(libraryID: id))
        XCTAssertEqual(ATHLTHCompetitionRaceRules.previewPoints(mode: .winner,
            metric: "fastest_time", values: [20, 30], handicaps: [0, 0],
            basePoints: 1, weight: 1, goal: nil), [1, 0])
    }

    func testManualPublicationUsesCatalogIdentityAndAgreedPointsWeight() {
        let runningID = UUID()
        let strengthID = UUID()
        var rule = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .repsAtWeight,
            libraryID: strengthID, libraryName: "Front Squat")
        rule.pointsWeight = 3
        var race = ATHLTHCompetitionRaceRules()
        race.measureDrafts = [rule]
        race.exerciseWeights = [ATHLTHCompetitionRaceRules.key(runningID): 2,
                                ATHLTHCompetitionRaceRules.key(UUID()): 5]
        let payload = race.manualPublication(selectedIDs: [runningID], allowed: [.running, .strength])
        XCTAssertEqual(payload?.selectedIDs, [runningID, strengthID])
        XCTAssertEqual(payload?.rules.weight(for: runningID), 2)
        XCTAssertEqual(payload?.rules.weight(for: strengthID), 3)
        XCTAssertEqual(payload?.rules.exerciseWeights?.count, 2)
        XCTAssertEqual(payload?.rules.exerciseScoringVersion, 2)
        XCTAssertNil(race.manualPublication(selectedIDs: [strengthID], allowed: [.strength]))
        XCTAssertNil(race.manualPublication(selectedIDs: [], allowed: [.running]))
        race.scoringMode = .target
        XCTAssertNil(race.manualPublication(selectedIDs: [], allowed: [.strength]))
        XCTAssertFalse(race.isOperational)
    }

    func testTimedRepetitionsMixedWithStandardExercisesCanPublish() {
        let standard = UUID()
        let timed = UUID()
        var rule = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .repsInTime,
            libraryID: timed, libraryName: "Armheving med strikk")
        rule.durationSeconds = 60
        rule.kilograms = 15
        rule.loadMode = .shared
        rule.pointsWeight = 4
        var race = ATHLTHCompetitionRaceRules()
        race.measureDrafts = [rule]
        let result = race.manualPublication(selectedIDs: [standard], allowed: [.strength])
        XCTAssertEqual(result?.selectedIDs, [standard, timed])
        XCTAssertEqual(result?.rules.weight(for: timed), 4)
        XCTAssertEqual(rule.manualMetric, "repetitions")
        var settings = ATHLTHTournamentCompetitionSettings()
        settings.selectedExerciseIDs = [standard]
        settings.race = race
        settings.environment = .gym
        XCTAssertNil(settings.validationIssue)
        settings.startMode = .scheduled
        XCTAssertNotNil(settings.validationIssue)
    }

    func testScalarResultMetricsUseSameValidationForAllFormats() {
        typealias M = ATHLTHCompetitionRaceRules.ScalarResultMetric
        XCTAssertFalse(M.distance.accepts(0))
        XCTAssertFalse(M.fastestTime.accepts(0))
        XCTAssertTrue(M.time.accepts(0))
        XCTAssertTrue(M.repetitions.accepts(12))
        XCTAssertFalse(M.repetitions.accepts(12.5))
        XCTAssertTrue(M.kilograms.accepts(12.5))
        XCTAssertFalse(M.volume.accepts(-1))
        XCTAssertFalse(M.ratio.accepts(.infinity))
        XCTAssertNil(M(rawValue: "unknown"))
    }

    func testUnifiedResultRuleNeverFallsBackForConflictingManualRules() {
        let id = UUID()
        var rule = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .repsInTime,
            libraryID: id, libraryName: "Armheving")
        var rules = ATHLTHCompetitionRaceRules()
        rules.measureDrafts = [rule]
        XCTAssertEqual(rules.resultRule(libraryID: id, activity: "strength"), .manual(rule))
        XCTAssertEqual(rules.resultRule(libraryID: UUID(), activity: "strength"), .standard)
        XCTAssertEqual(rules.resultRule(libraryID: nil, activity: "strength"), .unavailable)
        XCTAssertEqual(rules.resultRule(libraryID: nil, activity: "running"), .standard)
        rule.id = UUID()
        rules.measureDrafts?.append(rule)
        XCTAssertEqual(rules.resultRule(libraryID: id, activity: "strength"), .unavailable)
    }

    func testCompetitionPointMethodsHandleTiesAndWeights() {
        let values: [Double] = [10, 10, 8]
        let handicaps = [0, 0, 0]
        XCTAssertEqual(ATHLTHCompetitionRaceRules.previewPoints(mode: .ranking, metric: "repetitions",
            values: values, handicaps: handicaps, basePoints: 2, weight: 3, goal: nil), [18, 18, 6])
        XCTAssertEqual(ATHLTHCompetitionRaceRules.previewPoints(mode: .winner, metric: "repetitions",
            values: values, handicaps: handicaps, basePoints: 2, weight: 3, goal: nil), [6, 6, 0])
        XCTAssertEqual(ATHLTHCompetitionRaceRules.previewPoints(mode: .completion, metric: "repetitions",
            values: values, handicaps: handicaps, basePoints: 2, weight: 3, goal: nil), [6, 6, 6])
        XCTAssertEqual(ATHLTHCompetitionRaceRules.previewPoints(mode: .target, metric: "fastest_time",
            values: values, handicaps: handicaps, basePoints: 2, weight: 3, goal: 9), [0, 0, 6])
    }

    func testUnifiedDuelModeRoundTripsThroughSharedRaceRules() throws {
        var rules = ATHLTHCompetitionRaceRules()
        rules.duelMode = true
        rules.exerciseScoringVersion = 1
        rules.discipline = .workout
        let decoded = try JSONDecoder().decode(ATHLTHCompetitionRaceRules.self,
            from: JSONEncoder().encode(rules))
        XCTAssertEqual(decoded.duelMode, true)
        XCTAssertEqual(decoded.exerciseScoringVersion, 1)
        XCTAssertEqual(decoded.discipline, .workout)
        XCTAssertNil(ATHLTHCompetitionRaceRules().duelMode)
    }

    func testScoringRulesSurviveRoundTrip() throws {
        let exercise = UUID()
        let athlete = UUID()
        var rules = ATHLTHCompetitionRaceRules()
        rules.scoringMode = .target
        rules.pointsPerExercise = 3
        rules.scoringGoals = [ATHLTHCompetitionRaceRules.key(exercise): 1250]
        rules.exerciseWeights = [ATHLTHCompetitionRaceRules.key(exercise): 2]
        rules.handicapPercentages = [ATHLTHCompetitionRaceRules.key(athlete): 10]
        rules.reviewHours = 48
        let decoded = try JSONDecoder().decode(ATHLTHCompetitionRaceRules.self, from: JSONEncoder().encode(rules))
        XCTAssertEqual(decoded.effectiveScoringMode, .target)
        XCTAssertEqual(decoded.goal(for: exercise), 1250)
        XCTAssertEqual(decoded.weight(for: exercise), 2)
        XCTAssertEqual(decoded.handicap(for: athlete), 10)
        XCTAssertEqual(decoded.reviewHours, 48)
        XCTAssertTrue(decoded.isValid)
        rules.handicapPercentages = [ATHLTHCompetitionRaceRules.key(athlete): 31]
        XCTAssertFalse(rules.isValid)
    }

    func testPreviewPointsUsesServerMetricDirectionAndSharedRanks() {
        let score = ATHLTHCompetitionRaceRules.previewPoints
        XCTAssertEqual(score(.ranking, "distance", [100, 110], [0, 10], 2, 3, nil), [6, 12])
        XCTAssertEqual(score(.ranking, "duration", [100, 100, 80], [0, 0, 0], 1, 1, nil), [3, 3, 1])
        XCTAssertEqual(score(.winner, "repetitions", [10, 10], [0, 0], 2, 1, nil), [2, 2])
        XCTAssertEqual(score(.target, "distance", [100, 110], [0, 10], 1, 1, 100), [1, 1])
        XCTAssertEqual(score(.target, "time", [45, 50], [0, 10], 2, 1, 50), [0, 2])
        XCTAssertEqual(score(.closest, "duration", [90, 110], [0, 0], 1, 2, 100), [2, 2])
        XCTAssertEqual(score(.completion, "repetitions", [8, 12], [0, 0], 3, 2, nil), [6, 6])
        XCTAssertNil(score(.target, "distance", [100, 110], [0, 10], 1, 1, nil))
        XCTAssertNil(score(.ranking, "distance", [100, 110], [0, 31], 1, 1, nil))
        XCTAssertNil(score(.winner, "invalid", [100], [0], 1, 1, nil))
    }

    func testOneRaceDisciplineCanBeReusedForEachCompetitionFormat() {
        XCTAssertEqual(ATHLTHCompetitionDiscipline.allCases.count, 5)
        XCTAssertEqual(ATHLTHCompetitionSprintMode.allCases.count, 3)
        XCTAssertTrue(ATHLTHCompetitionRaceRules().isValid)
        XCTAssertTrue(ATHLTHCompetitionRaceRules().isOperational)
    }

    func testSprintStartAndWatchProvenanceFailClosedUntilMotorSupportsThem() {
        var race = ATHLTHCompetitionRaceRules()
        race.discipline = .sprint
        XCTAssertTrue(race.isOperational)
        race.sprintMode = .relay
        XCTAssertFalse(race.isOperational)
        race.sprintMode = .staggered
        XCTAssertFalse(race.isOperational)
        race.sprintMode = .massStart
        race.recordingDevice = .appleWatch
        XCTAssertFalse(race.isOperational)
        race.recordingDevice = .any
        race.sprintTarget = .route
        XCTAssertFalse(race.isValid)
        XCTAssertFalse(race.isOperational)
        race.routeID = UUID()
        race.routeName = "Felles løype"
        XCTAssertTrue(race.isValid)
        XCTAssertFalse(race.isOperational)
    }

    func testLapsDoNotNeedDistanceButRequireTheSameCourse() {
        var race = ATHLTHCompetitionRaceRules()
        race.discipline = .laps
        XCTAssertFalse(race.isValid)
        race.lapCourseName = "Tre runder rundt bygget"
        race.lapCount = 3
        race.lapVerification = .supervised
        XCTAssertTrue(race.isValid)
        XCTAssertTrue(race.isOperational)
        race.lapVerification = .gps
        XCTAssertFalse(race.isOperational)
        race.lapCount = 0
        XCTAssertFalse(race.isValid)
    }

    func testUnverifiableRecordingDeviceBlocksCompetitionSubmissionAndPublication() {
        for device in ATHLTHCompetitionRecordingDevice.allCases {
            var rules = ATHLTHCompetitionRaceRules()
            rules.recordingDevice = device
            XCTAssertEqual(device.allowsResultSubmission, device == .any)
            XCTAssertEqual(rules.isOperational, device == .any)
        }
    }

    func testOldRaceRulesDecodeWithSafeDefaults() throws {
        let legacy = try JSONDecoder().decode(
            ATHLTHCompetitionRaceRules.self,
            from: Data("{}".utf8)
        )
        XCTAssertEqual(legacy.discipline, .workout)
        XCTAssertEqual(legacy.countdownSeconds, 10)
        XCTAssertEqual(legacy.recordingDevice, .any)
        XCTAssertEqual(legacy.lapVerification, .supervised)
        let roundTrip = try JSONDecoder().decode(
            ATHLTHCompetitionRaceRules.self,
            from: JSONEncoder().encode(legacy)
        )
        XCTAssertEqual(roundTrip, legacy)
    }

    func testSingleEventDraftDoesNotCreateFictionalMatches() throws {
        let participants = (0..<3).map {
            ATHLTHTournamentParticipant(id: UUID(), username: "Utøver \($0)")
        }
        let draft = ATHLTHTournamentDraft(
            ownerID: participants[0].id, clubID: nil,
            title: "Én sprint", format: .league,
            singleEventMode: true,
            groupSize: 4, qualifiersPerGroup: 2,
            participants: participants,
            allowedActivities: [.running]
        )
        XCTAssertTrue(try ATHLTHTournamentEngine.initialFixtures(
            for: draft).isEmpty)
        let restored = try JSONDecoder().decode(
            ATHLTHTournamentDraft.self,
            from: JSONEncoder().encode(draft)
        )
        XCTAssertTrue(restored.singleEventMode)
        XCTAssertEqual(restored.participants.count, 3)
    }

    func testRunningResultPaceUsesOfficialMetricUnits() {
        XCTAssertEqual(ATHLTHSharedEventExerciseRow.runningPace(metric: "distance", target: 5000, score: 1500), 300)
        XCTAssertEqual(ATHLTHSharedEventExerciseRow.runningPace(metric: "duration", target: 1500, score: 5000), 300)
        XCTAssertNil(ATHLTHSharedEventExerciseRow.runningPace(metric: "duration", target: 1500, score: 0))
        XCTAssertNil(ATHLTHSharedEventExerciseRow.runningPace(metric: "repetitions", target: 10, score: 12))
        XCTAssertNil(ATHLTHSharedEventExerciseRow.runningPace(metric: "distance", target: nil, score: 1500))
        XCTAssertNil(ATHLTHSharedEventExerciseRow.runningPace(metric: "distance", target: 5000, score: .infinity))
    }


    func testCompetitionPaceGateSeparatesOwnReadyFromGroupStart() {
        XCTAssertFalse(ATHLTHCompetitionPaceGate.unavailable.permitsOwnReady)
        let waiting = ATHLTHCompetitionPaceGate(available: true, remaining: 1, myPending: false)
        XCTAssertTrue(waiting.permitsOwnReady)
        XCTAssertFalse(waiting.permitsStart)
        let mine = ATHLTHCompetitionPaceGate(available: true, remaining: 1, myPending: true)
        XCTAssertFalse(mine.permitsOwnReady)
        XCTAssertFalse(mine.permitsStart)
        XCTAssertTrue(ATHLTHCompetitionPaceGate(available: true, remaining: 0, myPending: false).permitsStart)
    }

    func testInclineCardioDraftPreservesActualChoiceButCannotPublish() throws {
        var draft = ATHLTHCompetitionMeasureDraft(activity: .running, measure: .fastestDistance,
            cardioChoice: .incline)
        XCTAssertFalse(draft.isValid)
        draft.treadmillInclinePercent = 5
        XCTAssertTrue(draft.isValid)
        let restored = try JSONDecoder().decode(ATHLTHCompetitionMeasureDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertEqual(restored.cardioChoice, .incline)
        XCTAssertEqual(restored.treadmillInclinePercent, 5)
        var race = ATHLTHCompetitionRaceRules()
        race.measureDrafts = [restored]
        XCTAssertFalse(race.isOperational)
        XCTAssertNil(race.manualPublication(selectedIDs: [], allowed: [.running]))
        draft.treadmillInclinePercent = 21
        XCTAssertFalse(draft.isValid)
        draft.activity = .strength
        draft.treadmillInclinePercent = 5
        XCTAssertFalse(draft.isValid)
    }

    func testIntervalDistancesExcludeRestAndRequireEveryWorkInterval() {
        var rule = ATHLTHCompetitionMeasureDraft(activity: .running, measure: .intervalDistance)
        rule.intervals = 4
        rule.workSeconds = 240
        rule.restSeconds = 180
        XCTAssertEqual(rule.knownAttemptSeconds, 1500)
        XCTAssertEqual(rule.intervalDistanceResult(workDistances: [800, 810, 790, 800]), 3200)
        XCTAssertNil(rule.intervalDistanceResult(workDistances: [800, 810, 790]))
        XCTAssertNil(rule.intervalDistanceResult(workDistances: [800, 810, 790, 800, 200]))
        XCTAssertNil(rule.intervalDistanceResult(workDistances: [800, 810, -1, 800]))
        XCTAssertNil(rule.intervalDistanceResult(workDistances: [800, 810, .infinity, 800]))
        rule.intervals = 100
        rule.workSeconds = 3600
        XCTAssertFalse(rule.isValid)
    }

    func testManualDistanceValidationRejectsImpossibleAndMissingValues() {
        XCTAssertTrue(ATHLTHCompetitionManualDistancePolicy.accepts(meters: 4000, targetSeconds: 1800))
        XCTAssertFalse(ATHLTHCompetitionManualDistancePolicy.accepts(meters: 0, targetSeconds: 1800))
        XCTAssertFalse(ATHLTHCompetitionManualDistancePolicy.accepts(meters: .infinity, targetSeconds: 1800))
        XCTAssertFalse(ATHLTHCompetitionManualDistancePolicy.accepts(meters: 5000, targetSeconds: 30))
        XCTAssertFalse(ATHLTHCompetitionManualDistancePolicy.accepts(meters: 5000, targetSeconds: nil))
    }

}
