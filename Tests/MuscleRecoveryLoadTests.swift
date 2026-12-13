import XCTest
import CoreGraphics
@testable import ATHLTH

final class MuscleRecoveryMinuteWeightingTests: XCTestCase {
    func testEveryCanonicalRepDBMuscleMapsIntoRecovery() {
        // All distinct anatomy keys in the 637-exercise public snapshot.
        let sourceNames = [
            "abductors", "adductors", "anterior_deltoid",
            "biceps_brachii", "brachialis", "brachioradialis",
            "erector_spinae", "forearm_extensors", "forearm_flexors",
            "forearms", "gastrocnemius", "gluteus_maximus",
            "gluteus_medius", "hamstrings", "hip_flexors",
            "lateral_deltoid", "latissimus_dorsi", "obliques",
            "pectoralis_major", "posterior_deltoid",
            "quadratus_lumborum", "quadriceps", "rectus_abdominis",
            "rhomboids", "serratus_anterior", "soleus",
            "supraspinatus", "tibialis_anterior",
            "transverse_abdominis", "trapezius", "triceps_brachii"
        ]
        for name in sourceNames {
            XCTAssertNotNil(
                MuscleRecoveryEngine.normalizedMuscleGroup(name),
                "Unrecognized RepDB anatomy: \(name)"
            )
        }
    }

    func testErectorsAndLateralDeltoidAreNeverAssignedWrongArea() {
        XCTAssertEqual(
            MuscleRecoveryEngine.normalizedMuscleGroup("erector_spinae"),
            "Lower Back"
        )
        XCTAssertEqual(
            MuscleRecoveryEngine.normalizedMuscleGroup("lateral_deltoid"),
            "Shoulders"
        )
        XCTAssertEqual(
            MuscleRecoveryEngine.normalizedMuscleGroup("abductors"),
            "Glutes"
        )
        XCTAssertEqual(
            MuscleRecoveryEngine.normalizedMuscleGroup("adductors"),
            "Adductors"
        )
        XCTAssertEqual(
            MuscleRecoveryEngine.normalizedMuscleGroup("gastrocnemius"),
            "Calves"
        )
        XCTAssertEqual(
            MuscleRecoveryEngine.normalizedMuscleGroup("hip_flexors"),
            "Hip Flexors"
        )
        XCTAssertEqual(
            MuscleRecoveryEngine.normalizedMuscleGroup("tibialis_anterior"),
            "Shins"
        )
    }

    func testLegacyBackExtensionsHaveAnatomicalMuscleFallback() {
        let regions = StrengthMuscleResolver.fallbackRegions(
            forExerciseName: "Machine Back Extension"
        )
        XCTAssertTrue(regions.contains(.lowerBack))
    }

    @MainActor
    func testTwentyCoreEssentialsHaveOriginalNorwegianInstructions() {
        let ids = ExerciseLibraryStore.originalCoreSlugs
        XCTAssertEqual(ids.count, 20)
        XCTAssertEqual(Set(ids).count, 20)
        for id in ids {
            XCTAssertNotNil(
                ExerciseLibraryStore.norwegianExerciseNames[id],
                "Missing Norwegian search alias for \(id)"
            )
            XCTAssertEqual(
                ExerciseLibraryStore.norwegianCoreInstructions[id]?.count,
                2,
                "Missing ATHLTH how-to instructions for \(id)"
            )
        }
        let terms = ExerciseLibraryStore.searchableNorwegianTerms(
            sourceIdentifier: "plank",
            bodyPart: "Core",
            primaryMuscles: ["rectus_abdominis"]
        )
        XCTAssertTrue(terms.contains("mage"))
        XCTAssertTrue(terms.contains("Planke"))
    }

    func testShortRunStaysLowLoadAndMostlyReady() {
        let status =
            MuscleRecoveryStatus(
                muscleGroup: "Calves",
                lastTrainedAt: Date(),
                completedSets: 0,
                runningMinutes: 20,
                walkingMinutes: 0,
                estimatedRecoveryHours: 16,
                soreness: .none
            )

        XCTAssertLessThan(
            status.currentLoadScore,
            0.20
        )
        XCTAssertGreaterThan(
            status.readinessScore,
            0.80
        )
        XCTAssertEqual(
            status.loadTitle,
            ATHLTHLocalization.choose(
                english: "Ready",
                norwegian: "Klar"
            )
        )
    }

    func testVeryShortStrengthSessionDoesNotCreateHighLoad() {
        let status =
            MuscleRecoveryStatus(
                muscleGroup: "Quads",
                lastTrainedAt: Date(),
                completedSets: 1,
                strengthMinutes: 5,
                estimatedRecoveryHours: 8,
                soreness: .none
            )

        XCTAssertLessThan(
            status.currentLoadScore,
            0.20
        )
        XCTAssertGreaterThan(
            status.readinessScore,
            0.80
        )
    }

    func testLongStrengthSessionCanCreateMeaningfulLoad() {
        let status =
            MuscleRecoveryStatus(
                muscleGroup: "Quads",
                lastTrainedAt: Date(),
                completedSets: 10,
                strengthMinutes: 60,
                estimatedRecoveryHours: 42,
                soreness: .none
            )

        XCTAssertGreaterThan(
            status.currentLoadScore,
            0.60
        )
        XCTAssertLessThan(
            status.readinessScore,
            0.40
        )
    }

    func testRedThresholdRequiresVeryHighRecentLoad() {
        let moderate =
            MuscleRecoveryStatus(
                muscleGroup: "Calves",
                lastTrainedAt: Date(),
                completedSets: 0,
                runningMinutes: 90,
                estimatedRecoveryHours: 40,
                soreness: .none
            )

        let veryHigh =
            MuscleRecoveryStatus(
                muscleGroup: "Calves",
                lastTrainedAt: Date(),
                completedSets: 0,
                runningMinutes: 180,
                estimatedRecoveryHours: 52,
                soreness: .none
            )

        XCTAssertLessThan(
            moderate.currentLoadScore,
            0.84
        )
        XCTAssertGreaterThanOrEqual(
            veryHigh.currentLoadScore,
            0.84
        )
    }

    func testRecoveredRecordedMuscleReturnsToOneHundredPercent() {
        let status = MuscleRecoveryStatus(
            muscleGroup: "Quads",
            lastTrainedAt: Date().addingTimeInterval(-96 * 3600),
            completedSets: 10, strengthMinutes: 60,
            estimatedRecoveryHours: 42, soreness: .none
        )
        XCTAssertEqual(status.readinessScore, 1, accuracy: 0.0001)
    }

    func testSorenessCanKeepRecoveredMuscleBelowOneHundredPercent() {
        let status = MuscleRecoveryStatus(
            muscleGroup: "Quads",
            lastTrainedAt: Date().addingTimeInterval(-96 * 3600),
            completedSets: 10, strengthMinutes: 60,
            estimatedRecoveryHours: 42, soreness: .moderate
        )
        XCTAssertLessThan(status.readinessScore, 1)
    }

    func testFourteenDayMovementEvidenceDoesNotAlterAcuteRatio() {
        let date = Date().addingTimeInterval(-10 * 86400)
        let load = RecoveryTrainingLoadSummary(
            acuteMinutes: 60, chronicWeeklyAverageMinutes: 120,
            muscleRunningMinutes: 45, muscleWalkingMinutes: 0,
            muscleLatestRunningAt: date
        )
        let statuses = MuscleRecoveryEngine.statuses(
            history: [], sorenessRatings: [:], activityLoad: load
        )
        XCTAssertEqual(MuscleRecoveryEngine.historyDays, 14)
        XCTAssertEqual(load.ratio ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertTrue(statuses.contains { $0.muscleGroup == "Calves" && $0.runningMinutes == 45 })
    }

    func testOldRunDoesNotBecomeNewLoadAfterShortWalk() {
        let now = Date()
        let oldRun = RecoveryMovementSession(endedAt: now.addingTimeInterval(-5 * 86400),
                                             runningMinutes: 180, walkingMinutes: 0)
        let shortWalk = RecoveryMovementSession(endedAt: now, runningMinutes: 0, walkingMinutes: 10)
        let summary = RecoveryTrainingLoadSummary(acuteMinutes: 190, chronicWeeklyAverageMinutes: 120,
                                                 muscleMovementSessions: [oldRun, shortWalk])
        let calves = MuscleRecoveryEngine.statuses(history: [], sorenessRatings: [:], activityLoad: summary)
            .first { $0.muscleGroup == "Calves" }
        XCTAssertEqual(calves?.runningMinutes, 180)
        XCTAssertEqual(calves?.readinessScore ?? 0, 1, accuracy: 0.001)
    }

    func testIndependentDosesDecayAndOverlap() {
        let now = Date()
        let doses = [
            MuscleRecoveryDose(endedAt: now.addingTimeInterval(-48 * 3600), load: 0.9, recoveryHours: 24),
            MuscleRecoveryDose(endedAt: now.addingTimeInterval(-12 * 3600), load: 0.6, recoveryHours: 24),
            MuscleRecoveryDose(endedAt: now, load: 0.2, recoveryHours: 8)
        ]
        let status = MuscleRecoveryStatus(muscleGroup: "Quads", lastTrainedAt: now,
                                          completedSets: 10, estimatedRecoveryHours: 24,
                                          soreness: .none, recoveryDoses: doses)
        XCTAssertEqual(status.currentLoadScore(at: now), 0.44, accuracy: 0.001)
        XCTAssertEqual(status.currentLoadScore(at: now.addingTimeInterval(24 * 3600)), 0, accuracy: 0.001)
    }

    func testEightyNinePercentIsReadyInInsights() {
        let now = Date()
        let status = MuscleRecoveryStatus(muscleGroup: "Core", lastTrainedAt: now, completedSets: 0,
                                          estimatedRecoveryHours: 24, soreness: .none,
                                          recoveryDoses: [MuscleRecoveryDose(endedAt: now, load: 0.11, recoveryHours: 24)])
        XCTAssertEqual(ATHLTHMuscleRecoveryPresentation.percent(status), 89)
        XCTAssertTrue(ATHLTHMuscleRecoveryPresentation.isReady(status))
    }

    func testAtlasHitTestingUsesSameAnatomyInScaledViews() {
        XCTAssertEqual(ATHLTHPremiumMuscleAtlas.region(at: CGPoint(x: 84, y: 235),
            size: CGSize(width: 200, height: 360), isFront: true), .quads)
        XCTAssertEqual(ATHLTHPremiumMuscleAtlas.region(at: CGPoint(x: 42, y: 117.5),
            size: CGSize(width: 100, height: 180), isFront: true), .quads)
        XCTAssertEqual(ATHLTHPremiumMuscleAtlas.region(at: CGPoint(x: 85, y: 200),
            size: CGSize(width: 200, height: 360), isFront: false), .glutes)
        XCTAssertNil(ATHLTHPremiumMuscleAtlas.region(at: .zero,
            size: CGSize(width: 200, height: 360), isFront: true))
    }

    func testEffortAndInclineUseOnlyValidReportedValues() {
        XCTAssertEqual(MuscleRecoveryEngine.effortMultiplier(rpe: nil, rir: nil), 1)
        XCTAssertGreaterThan(MuscleRecoveryEngine.effortMultiplier(rpe: 10, rir: nil), 1)
        XCTAssertLessThan(MuscleRecoveryEngine.effortMultiplier(rpe: nil, rir: 5), 1)
        XCTAssertEqual(MuscleRecoveryEngine.effortMultiplier(rpe: .nan, rir: nil), 1)
        XCTAssertEqual(MuscleRecoveryEngine.inclineMultiplier(percent: nil), 1)
        XCTAssertGreaterThan(MuscleRecoveryEngine.inclineMultiplier(percent: 10), 1)
        XCTAssertEqual(MuscleRecoveryEngine.inclineMultiplier(percent: 100), 1)
    }

    func testRecoveryETAUsesDoseDecayAndRespectsSoreness() throws {
        let now = Date()
        let doses = [MuscleRecoveryDose(endedAt: now, load: 0.5, recoveryHours: 10)]
        let status = MuscleRecoveryStatus(muscleGroup: "Chest", lastTrainedAt: now,
            completedSets: 8, estimatedRecoveryHours: 10, soreness: .none, recoveryDoses: doses)
        let ready = try XCTUnwrap(status.estimatedTimeToRecovery(percent: 80, now: now))
        XCTAssertEqual(ready / 3600, 6, accuracy: 0.03)
        let full = try XCTUnwrap(status.estimatedTimeToRecovery(percent: 100, now: now))
        XCTAssertEqual(full / 3600, 10, accuracy: 0.03)
        let sore = MuscleRecoveryStatus(muscleGroup: "Chest", lastTrainedAt: now,
            completedSets: 8, estimatedRecoveryHours: 10, soreness: .moderate, recoveryDoses: doses)
        XCTAssertNil(sore.estimatedTimeToRecovery(percent: 80, now: now))
        XCTAssertNil(sore.estimatedTimeToRecovery(percent: 100, now: now))
    }

    @MainActor
    func testCoachRecoveryPenaltyIsSoftAndMissingGroupsAreNeutral() {
        let chest = RecoveryAIMuscleInput(name: "Chest", recoveryPercent: 30, status: "High load", completedSets: 8)
        let ready = RecoveryAIMuscleInput(name: "Arms", recoveryPercent: 100, status: "Ready", completedSets: 0)
        let data = [chest, ready]
        let primary = ATHLTHCoachChatWorkoutFactory.recoveryPenalty(primary: ["pectoralis_major"], secondary: [], muscles: data)
        let secondary = ATHLTHCoachChatWorkoutFactory.recoveryPenalty(primary: ["biceps"], secondary: ["pectoralis_major"], muscles: data)
        XCTAssertGreaterThan(primary, 0)
        XCTAssertEqual(secondary, primary / 2, accuracy: 0.001)
        XCTAssertEqual(ATHLTHCoachChatWorkoutFactory.recoveryPenalty(primary: ["quadriceps"], secondary: [], muscles: data), 0)
        XCTAssertEqual(ATHLTHCoachChatWorkoutFactory.recoveryPenalty(primary: ["biceps"], secondary: [], muscles: data), 0)
    }

    func testNoTrainingOrSorenessDoesNotInventReadiness() {
        XCTAssertTrue(MuscleRecoveryEngine.statuses(history: [], sorenessRatings: [:]).isEmpty)
    }

    func testInsightsStartsEveryMuscleAtOneHundredWithoutData() {
        let statuses = MuscleRecoveryEngine.statuses(history: [], sorenessRatings: [:])
        let rows = ATHLTHMuscleRecoveryPresentation.rows(statuses)
        XCTAssertEqual(rows.map(\.muscleGroup), ATHLTHMuscleRecoveryPresentation.groups)
        XCTAssertEqual(rows.count, 13)
        XCTAssertTrue(rows.allSatisfy { $0.percent == 100 && !$0.hasEvidence && $0.isReady })
        XCTAssertTrue(statuses.isEmpty) // Coach still has no recorded muscle evidence.
    }

    func testInsightsKeepsActualMuscleLoadAndSorenessWhileFillingMissingGroups() throws {
        let now = Date()
        let loaded = MuscleRecoveryStatus(muscleGroup: "Core", lastTrainedAt: now,
            completedSets: 10, estimatedRecoveryHours: 24, soreness: .none,
            recoveryDoses: [MuscleRecoveryDose(endedAt: now, load: 0.5, recoveryHours: 24)])
        let soreness = MuscleRecoveryEngine.statuses(history: [], sorenessRatings: ["Chest": .moderate])
        let rows = ATHLTHMuscleRecoveryPresentation.rows([loaded] + soreness)
        let core = try XCTUnwrap(rows.first { $0.muscleGroup == "Core" })
        let chest = try XCTUnwrap(rows.first { $0.muscleGroup == "Chest" })
        let calves = try XCTUnwrap(rows.first { $0.muscleGroup == "Calves" })
        XCTAssertLessThan(core.percent, 80)
        XCTAssertLessThan(chest.percent, 80)
        XCTAssertTrue(core.hasEvidence && chest.hasEvidence)
        XCTAssertEqual(calves.percent, 100)
        XCTAssertFalse(calves.hasEvidence)
    }

    func testInsightsPrefersRecordedRecoveredMusclesWhenRankingTies() throws {
        let recovered = MuscleRecoveryStatus(muscleGroup: "Quads",
            lastTrainedAt: Date().addingTimeInterval(-96 * 3600),
            completedSets: 10, estimatedRecoveryHours: 24, soreness: .none)
        let ranked = ATHLTHMuscleRecoveryPresentation.rankedRows([recovered])
        let first = try XCTUnwrap(ranked.first)
        XCTAssertEqual(first.muscleGroup, "Quads")
        XCTAssertEqual(first.percent, 100)
        XCTAssertTrue(first.hasEvidence)
    }

}

extension MuscleRecoveryMinuteWeightingTests {
    private func completedLog(end: Date, healthID: UUID? = nil) -> StrengthWorkoutLog {
        let set = StrengthSetLog(id: UUID(), setNumber: 1, plannedReps: 8,
            plannedWeightKilograms: 15, completedReps: 8, completedWeightKilograms: 15,
            rpe: nil, completedAt: end, restSeconds: 90)
        let exercise = StrengthExerciseLog(id: UUID(), plannedExerciseID: nil,
            exercise: ExerciseSnapshot(name: "Curl", instructions: [], primaryMuscles: ["biceps"],
                secondaryMuscles: [], equipment: [], imageURL: nil),
            sets: [set], completedAt: end)
        return StrengthWorkoutLog(id: UUID(), plannedSessionID: nil, watchSessionID: nil,
            captureDevice: .iPhone, trackingMode: .advanced, title: "Test",
            startedAt: end.addingTimeInterval(-3600), endedAt: end, exercises: [exercise],
            healthMetrics: LinkedHealthWorkoutMetrics(healthKitWorkoutUUID: healthID,
                duration: nil, activeCalories: nil, averageHeartRate: nil, maxHeartRate: nil))
    }

    func testLoadUsesRecordedDurationAndOneCopyOfEachSession() throws {
        let end = Date().addingTimeInterval(-60)
        let id = UUID()
        var log = completedLog(end: end, healthID: id)
        log.excludedRecoverySeconds = 900
        let duplicate = completedLog(end: end, healthID: id)
        let history = [log, log, duplicate, completedLog(end: end.addingTimeInterval(3600))]
        let status = try XCTUnwrap(MuscleRecoveryEngine.statuses(history: history,
            sorenessRatings: [:]).first(where: { $0.muscleGroup == "Arms" }))
        XCTAssertEqual(status.completedSets, 1)
        XCTAssertEqual(status.strengthMinutes, 45, accuracy: 0.001)
        log.healthMetrics.duration = 1500
        let measured = try XCTUnwrap(MuscleRecoveryEngine.statuses(history: [log],
            sorenessRatings: [:]).first(where: { $0.muscleGroup == "Arms" }))
        XCTAssertEqual(measured.strengthMinutes, 25, accuracy: 0.001)
    }

    func testSecondaryMusclesReceiveWeightedMinutesWithoutAdditionalSets() throws {
        let end = Date().addingTimeInterval(-60)
        var log = completedLog(end: end)
        log.exercises[0].exercise.primaryMuscles = ["pectoralis_major"]
        log.exercises[0].exercise.secondaryMuscles = ["triceps_brachii", "biceps_brachii", "pectoralis_major"]
        let statuses = MuscleRecoveryEngine.statuses(history: [log], sorenessRatings: [:])
        let chest = try XCTUnwrap(statuses.first { $0.muscleGroup == "Chest" })
        let arms = try XCTUnwrap(statuses.first { $0.muscleGroup == "Arms" })
        XCTAssertEqual(chest.completedSets, 1)
        XCTAssertEqual(arms.completedSets, 0)
        XCTAssertEqual(chest.strengthMinutes, 40, accuracy: 0.001)
        XCTAssertEqual(arms.strengthMinutes, 20, accuracy: 0.001)
    }

    func testUnmappedExerciseDoesNotTransferItsMinutesToKnownMuscles() throws {
        let end = Date().addingTimeInterval(-60)
        var log = completedLog(end: end)
        var unknown = completedLog(end: end).exercises[0]
        unknown.exercise.name = "Unmapped test movement"
        unknown.exercise.primaryMuscles = []
        unknown.exercise.secondaryMuscles = []
        log.exercises.append(unknown)
        let statuses = MuscleRecoveryEngine.statuses(history: [log], sorenessRatings: [:])
        let arms = try XCTUnwrap(statuses.first { $0.muscleGroup == "Arms" })
        XCTAssertEqual(arms.strengthMinutes, 30, accuracy: 0.001)
        XCTAssertEqual(arms.completedSets, 1)
        XCTAssertTrue(MuscleRecoveryEngine.unmappedExerciseNames(history: [log]).contains("Unmapped test movement"))
    }

    func testNoSorenessAloneDoesNotInventMuscleReadiness() {
        XCTAssertTrue(MuscleRecoveryEngine.statuses(history: [],
            sorenessRatings: ["Quads": .none]).isEmpty)
    }

    func testRecentStrengthRejectsEmptyInvalidAndRepeatedWatchLogs() {
        let now = Date()
        var empty = completedLog(end: now)
        empty.exercises = []
        var invalid = completedLog(end: now)
        invalid.startedAt = now.addingTimeInterval(1)
        var first = completedLog(end: now)
        var duplicate = completedLog(end: now)
        first.watchSessionID = UUID()
        duplicate.watchSessionID = first.watchSessionID
        let separate = completedLog(end: now)
        let result = MuscleRecoveryEngine.recordedStrength(
            [empty, invalid, first, duplicate, separate], since: now.addingTimeInterval(-7200), now: now)
        XCTAssertEqual(result.map(\.id), [first.id, separate.id])
    }
}
