import XCTest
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

    func testNoTrainingOrSorenessDoesNotInventReadiness() {
        XCTAssertTrue(MuscleRecoveryEngine.statuses(history: [], sorenessRatings: [:]).isEmpty)
    }

}
