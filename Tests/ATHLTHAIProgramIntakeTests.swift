import XCTest
@testable import ATHLTH

final class ATHLTHAIProgramIntakeTests: XCTestCase {
    func testExplicitSessionStrengthGoalOverridesBroaderPlan() {
        typealias Policy = ATHLTHUniversalCoachPolicy
        XCTAssertEqual(Policy.strengthIntent(sessionGoal: "muskelvekst",
            trainingGoal: "maksstyrke"), .hypertrophy)
        XCTAssertEqual(Policy.strengthIntent(sessionGoal: "maksstyrke",
            trainingGoal: "muskelvekst"), .maximalStrength)
        XCTAssertEqual(Policy.strengthIntent(sessionGoal: "generell styrke",
            trainingGoal: "muskelvekst"), .general)
        XCTAssertEqual(Policy.strengthIntent(sessionGoal: "Rygg",
            trainingGoal: "muskelvekst"), .hypertrophy)
        let strength = Policy.strengthPrescription(intent: .maximalStrength,
            hasRecordedExperience: true, compound: true, minutes: 40)
        let hypertrophy = Policy.strengthPrescription(intent: .hypertrophy,
            hasRecordedExperience: true, compound: true, minutes: 40)
        XCTAssertLessThan(strength.reps, hypertrophy.reps)
        XCTAssertGreaterThan(strength.restSeconds, hypertrophy.restSeconds)
        XCTAssertEqual(Policy.strengthPrescription(intent: .maximalStrength,
            hasRecordedExperience: false, compound: true, minutes: 40).reps, 10)
    }

    func testCircuitRecoveryAdaptsToEffortExperienceAndGoal() {
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.circuitRoundRestSeconds(
            hasRecordedExperience: true, targetRPE: 6, stationCount: 3), 60)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.circuitRoundRestSeconds(
            hasRecordedExperience: false, targetRPE: 6, stationCount: 3), 90)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.circuitRoundRestSeconds(
            hasRecordedExperience: true, targetRPE: 8, stationCount: 4), 120)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.circuitRoundRestSeconds(
            hasRecordedExperience: true, targetRPE: 9, stationCount: 6), 180)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.circuitRoundRestSeconds(
            intent: .hypertrophy, hasRecordedExperience: true, targetRPE: 6, stationCount: 3), 120)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.circuitRoundRestSeconds(
            hasRecordedExperience: true, targetRPE: 6, stationCount: 3, extraRecovery: true), 120)
    }

    func testAutomaticFrequencyRespectsReportedOneSessionCeiling() {
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.automaticWeeklyFrequency(
            available: 7, recentStrengthDays: 16, recentAerobicSessions: 0,
            reportedWeeklySessions: 1), 1)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.automaticWeeklyFrequency(
            available: 7, recentStrengthDays: 0, recentAerobicSessions: 0,
            reportedWeeklySessions: 0), 2)
    }

    func testConfirmedRoutinePreservesFiveDaysWithoutHealthKitEvidence() {
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.automaticWeeklyFrequency(
            available: 5, recentStrengthDays: 0, recentAerobicSessions: 0,
            experience: "intermediate", sessionMinutes: 60, reportedWeeklySessions: 5), 5)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.automaticWeeklyFrequency(
            available: 4, recentStrengthDays: 0, recentAerobicSessions: 0,
            reportedWeeklySessions: 5), 4)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.automaticWeeklyFrequency(
            available: 5, recentStrengthDays: 0, recentAerobicSessions: 0,
            reportedWeeklySessions: 5, extraRecovery: true), 3)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.automaticWeeklyFrequency(
            available: 5, recentStrengthDays: 0, recentAerobicSessions: 0,
            experience: "beginner", reportedWeeklySessions: 5), 3)
    }

    func testWeekdayRotationHandlesNegativeOffsetWithoutChangingAvailability() {
        let days = [1, 3, 5, 7]
        let negative = ATHLTHUniversalCoachPolicy.spacedWeekdays(days, count: 2, rotation: -1)
        XCTAssertEqual(negative, ATHLTHUniversalCoachPolicy.spacedWeekdays(days, count: 2, rotation: 3))
        XCTAssertEqual(negative.count, 2)
        XCTAssertTrue(negative.isSubset(of: Set(days)))
    }

    func testCoachEvidenceRegistryIsVersionedAndOnlyReviewedPrinciplesAreRanked() {
        let sources = ATHLTHUniversalCoachPolicy.evidenceSources
        XCTAssertFalse(ATHLTHUniversalCoachPolicy.evidenceVersion.isEmpty)
        XCTAssertFalse(ATHLTHUniversalCoachPolicy.evidenceReviewedOn.isEmpty)
        XCTAssertEqual(Set(sources.map(\.id)).count, sources.count)
        XCTAssertTrue(sources.contains { $0.id == "acsm-rt-2026" })
        XCTAssertTrue(sources.contains { $0.id == "running-exposure-2025" })
        for source in sources {
            XCTAssertTrue(source.url.hasPrefix("https://"))
            XCTAssertFalse(source.limitation.isEmpty)
            XCTAssertTrue(ATHLTHUniversalCoachPolicy.rankingContext.contains(source.principle))
        }
    }

    func testExplicitMuscleCoverageDistinguishesSelectedPrimaryGroups() {
        let target: Set<String> = ["Chest", "Back", "Arms"]
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.selectedMuscleMatches("pectoralis major", groups: target), ["Chest"])
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.selectedMuscleMatches("latissimus dorsi biceps", groups: target), ["Back", "Arms"])
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.selectedMuscleMatches("quadriceps", groups: target).isEmpty)
    }

    func testWalkingIntervalsRemainConservativeWithoutRecordedExposure() {
        let blocks = ATHLTHUniversalCoachPolicy.walkingRecipe(requested: 45, evidence: nil, preference: .intervals)
        XCTAssertFalse(blocks.isEmpty)
        XCTAssertTrue(blocks.allSatisfy { $0.kind == .run && $0.cardioActivity == .walking })
        XCTAssertTrue(blocks.allSatisfy { ($0.targetEffortRPE ?? 0) <= 3 })
        XCTAssertEqual(blocks.compactMap(\.durationSeconds).reduce(0, +), 900, accuracy: 0.01)
        XCTAssertEqual(blocks.first?.resolvedPhase, .warmup)
        XCTAssertEqual(blocks.last?.resolvedPhase, .cooldown)
    }

    func testWalkingIntervalsUseRecordedExposureAndTimeBudget() {
        var evidence = ATHLTHUniversalCoachPolicy.AerobicEvidence()
        for _ in 0..<5 { evidence.record(minutes: 30, distanceMeters: 2500) }
        let blocks = ATHLTHUniversalCoachPolicy.walkingRecipe(requested: 20, evidence: evidence, preference: .intervals)
        XCTAssertEqual(blocks.compactMap(\.durationSeconds).reduce(0, +), 1200, accuracy: 0.01)
        XCTAssertTrue(blocks.contains { $0.targetEffortRPE == 5 && $0.resolvedPhase == .main })
        XCTAssertTrue(blocks.contains { $0.resolvedPhase == .recovery })
    }

    func testSingleWorkoutShowsOnlyWalkingRunningAndStrength() {
        XCTAssertEqual(ATHLTHAIProgramIntake.singleWorkoutActivityChoices,
                       [.walking, .running, .strength])
    }

    func testSingleWorkoutHomeEquipmentDoesNotRestrictGymOrOutdoorTraining() {
        var intake = ATHLTHAIProgramIntake()
        intake.selectSingleWorkoutLocation(.home)
        intake.equipment = ["Dumbbells"]
        intake.unavailableEquipment = ["Treadmill"]
        intake.otherEquipment = "Legacy notes"
        intake.selectSingleWorkoutLocation(.gym)
        XCTAssertEqual(intake.locations, [.gym])
        XCTAssertTrue(intake.equipment.isEmpty)
        XCTAssertTrue(intake.otherEquipment.isEmpty)
        XCTAssertEqual(intake.unavailableEquipment, ["Treadmill"])
        XCTAssertNil(intake.outdoorSharePercent)
        intake.selectSingleWorkoutLocation(.outdoors)
        XCTAssertEqual(intake.locations, [.outdoors])
        intake.selectSingleWorkoutLocation(.outdoors)
        XCTAssertTrue(intake.locations.isEmpty)
    }

    func testFreshIntakeDoesNotChooseAnythingForAthlete() {
        let intake = ATHLTHAIProgramIntake()

        XCTAssertTrue(intake.trainingTypes.isEmpty)
        XCTAssertTrue(intake.outcomes.isEmpty)
        XCTAssertTrue(intake.muscleGroups.isEmpty)
        XCTAssertNil(intake.experience)
        XCTAssertNil(intake.durationWeeks)
        XCTAssertNil(intake.sessionsPerWeek)
        XCTAssertTrue(intake.availableDays.isEmpty)
        XCTAssertNil(intake.sessionDurationMinutes)
        XCTAssertTrue(intake.locations.isEmpty)
        XCTAssertNil(intake.outdoorSharePercent)
        XCTAssertTrue(intake.equipment.isEmpty)
        XCTAssertNil(intake.injuryStatus)
        XCTAssertFalse(intake.isComplete)
    }

    func testSharedModeSelectionUsesExactWeightsAndSingleWorkoutFocus() {
        var intake = ATHLTHAIProgramIntake()
        intake.selectMode(.strength, singleWorkout: false)
        intake.selectMode(.running, singleWorkout: false)
        intake.selectMode(.cycling, singleWorkout: false)
        XCTAssertEqual(intake.sharedModeWeights.values.reduce(0, +), 100)
        XCTAssertEqual(intake.sharedModeWeights.count, 3)
        XCTAssertEqual(intake.resolvedTrainingFocus, .hybrid)
        intake.selectMode(.circuit, singleWorkout: true)
        XCTAssertEqual(intake.sharedModeWeights, [.circuit: 100])
        XCTAssertTrue(intake.validationIssues.contains("muscleGroups"))
        intake.muscleGroups = ["Full body"]
        XCTAssertEqual(intake.sharedSessionFocus, .fullBody)
        intake.selectMode(.cycling, singleWorkout: true)
        XCTAssertEqual(intake.sharedModeWeights, [.cycling: 100])
        XCTAssertFalse(intake.hasStrengthSelection)
        XCTAssertTrue(intake.muscleGroups.isEmpty)
        XCTAssertFalse(intake.validationIssues.contains("trainingTypes"))
    }

    func testStrengthPlanRequiresExplicitMuscleFocus() {
        var intake = completeIntake()
        intake.trainingTypes = [.strength]
        intake.muscleGroups = []

        XCTAssertTrue(intake.validationIssues.contains("muscleGroups"))

        intake.muscleGroups = ["Full body"]
        XCTAssertFalse(intake.validationIssues.contains("muscleGroups"))
    }

    func testGymAndOutdoorSelectionRequiresExplicitBalance() {
        var intake = completeIntake()
        intake.locations = [.gym, .outdoors]
        intake.outdoorSharePercent = nil

        XCTAssertTrue(intake.validationIssues.contains("locationBalance"))

        intake.outdoorSharePercent = 70
        XCTAssertFalse(intake.validationIssues.contains("locationBalance"))
        XCTAssertTrue(intake.coachContext.contains("70% outdoors / 30% gym"))
    }

    func testSevereKneeRestrictionIsDeliveredInDedicatedConsentField() throws {
        var intake = completeIntake()
        intake.injuryStatus = .considerations
        intake.injuryAreas = ["Knees"]
        intake.injurySeverity = .severe
        intake.injuryRestriction = .avoidLowerBody
        intake.injuryNotes = "Knee is very painful."
        intake.healthSharingAuthorized = true

        XCTAssertTrue(intake.isComplete)
        let shared = try XCTUnwrap(intake.sharedInjurySafetyNotes)
        XCTAssertTrue(shared.contains("No lower-body training"))
        XCTAssertTrue(shared.contains("Knees"))
        XCTAssertTrue(shared.contains("Knee is very painful"))
        XCTAssertFalse(intake.coachContext.contains("Knee is very painful"))
        XCTAssertFalse(intake.coachContext.contains("Knees"))
    }

    func testInjuryDetailsCannotBeSentWithoutConsent() {
        var intake = completeIntake()
        intake.injuryStatus = .considerations
        intake.injuryAreas = ["Feet / ankles"]
        intake.injurySeverity = .moderate
        intake.injuryRestriction = .avoidAffectedArea
        intake.healthSharingAuthorized = false

        XCTAssertFalse(
            intake.validationIssues.contains("healthSharingAuthorized")
        )
        XCTAssertTrue(intake.isComplete)
        XCTAssertFalse(intake.coachContext.contains("Feet / ankles"))
        XCTAssertFalse(intake.coachContext.contains("Knees"))
        XCTAssertTrue(intake.coachContext.contains("not authorized sharing"))
        XCTAssertNil(intake.sharedInjurySafetyNotes)
    }

    func testOptOutDoesNotRequireAdditionalInjuryFields() {
        var intake = completeIntake()
        intake.injuryStatus = .considerations
        intake.injuryAreas = []
        intake.injurySeverity = nil
        intake.injuryRestriction = nil
        intake.healthSharingAuthorized = false
        XCTAssertTrue(intake.isComplete)
        intake.healthSharingAuthorized = true
        XCTAssertFalse(intake.validationIssues.contains("injuryAreas"))
        XCTAssertNil(intake.sharedInjurySafetyNotes)
    }

    func testEmptyInjuryRowNeverBlocksOptionalCoachIntake() {
        var intake = completeIntake()
        intake.injuryStatus = .considerations
        intake.injuries = [.init()]
        XCTAssertTrue(intake.isComplete)
        XCTAssertNil(intake.sharedInjurySafetyNotes)
        intake.healthSharingAuthorized = true
        XCTAssertTrue(intake.isComplete)
        XCTAssertNil(intake.sharedInjurySafetyNotes)
    }

    func testPartiallyDescribedInjuryRequiresCompletion() {
        var intake = completeIntake()
        intake.injuryStatus = .considerations
        var item = ATHLTHAIProgramIntake.InjuryEntry()
        item.area = "Knees"
        intake.injuries = [item]
        XCTAssertTrue(intake.validationIssues.contains("injuryEntries"))
    }

    func testExplicitlyForbiddenExerciseNamesReachConsentedSafetyField() throws {
        var intake = completeIntake()
        intake.injuryStatus = .considerations
        intake.injuryAreas = ["Knees"]
        intake.injurySeverity = .moderate
        intake.injuryRestriction = .avoidAffectedArea
        intake.injuryNotes = "No impact at all; painful knee."
        intake.excludedMovements = "Knebøy\nLøping, hopping"
        intake.healthSharingAuthorized = true

        let shared = try XCTUnwrap(intake.sharedInjurySafetyNotes)
        XCTAssertTrue(shared.contains("No impact at all"))
        XCTAssertTrue(shared.contains("Knebøy"))
        XCTAssertTrue(shared.contains("Løping"))
        XCTAssertTrue(shared.contains("hopping"))
        XCTAssertFalse(intake.coachContext.contains("No impact at all"))

        intake.healthSharingAuthorized = false
        XCTAssertNil(intake.sharedInjurySafetyNotes)
        XCTAssertFalse(intake.coachContext.contains("Knebøy"))
    }

    func testForbiddenKneeExercisesAndEnglishSynonymsAreRejectedLocally() {
        let squat = AIProgramDraftExercise(
            name: "Barbell squats", sets: 3, reps: 8, targetRPE: nil,
            restSeconds: 90, notes: nil
        )
        let session = AIProgramDraftSession(
            title: "Strength", kind: "strength", durationMinutes: 40,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            notes: nil, exercises: [squat]
        )
        let draft = AIProgramDraft(
            title: "Test", summary: "", weeks: [
                AIProgramDraftWeek(
                    weekNumber: 1, title: "Week 1", days: [
                        AIProgramDraftDay(
                            dayIndex: 1, title: "Monday", sessions: [session]
                        )
                    ]
                )
            ]
        )
        let forbidden = ATHLTHAIInjurySafetyValidator.violations(
            in: draft, excludedMovements: ["Knebøy"], avoidLowerBody: false
        )
        XCTAssertEqual(forbidden, ["Barbell squats"])
        XCTAssertTrue(ATHLTHAIInjurySafetyValidator.violations(
            in: draft, excludedMovements: [], avoidLowerBody: true
        ).contains("Barbell squats"))
    }

    func testRunningPlanIsRejectedWhenLowerBodyLoadingIsForbidden() {
        let session = AIProgramDraftSession(
            title: "Intervals", kind: "running", durationMinutes: 45,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            notes: nil, exercises: []
        )
        let draft = AIProgramDraft(
            title: "Test", summary: "", weeks: [
                AIProgramDraftWeek(
                    weekNumber: 1, title: "Week 1", days: [
                        AIProgramDraftDay(
                            dayIndex: 1, title: "Monday", sessions: [session]
                        )
                    ]
                )
            ]
        )
        XCTAssertTrue(ATHLTHAIInjurySafetyValidator.violations(
            in: draft, excludedMovements: [], avoidLowerBody: true
        ).contains("running"))
    }

    private func completeIntake() -> ATHLTHAIProgramIntake {
        var intake = ATHLTHAIProgramIntake()
        intake.trainingTypes = [.running]
        intake.outcomes = [.betterFitness]
        intake.experience = .regular
        intake.durationWeeks = 8
        intake.sessionsPerWeek = 3
        intake.availableDays = [1, 3, 5]
        intake.sessionDurationMinutes = 45
        intake.locations = [.outdoors]
        intake.equipment = ["Bodyweight / no equipment"]
        intake.injuryStatus = .none
        return intake
    }
    func testCoachRequestSendsAutonomyAndUnavailableEquipmentSeparately() throws {
        let request = AIProgramRequest(
            mode: "generate",
            startDate: "2026-11-15T00:00:00Z",
            weekCount: 8,
            sessionsPerWeek: 5,
            aiChoosesFrequency: true,
            preferredDays: [1, 2, 3, 4, 5],
            sessionDurationMinutes: 60,
            aiChoosesDuration: true,
            userNotes: "Cycle for aerobic conditioning",
            unavailableEquipment: ["Treadmill"],
            goals: [],
            existingDays: []
        )
        let data = try JSONEncoder().encode(request)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(object["aiChoosesFrequency"] as? Bool, true)
        XCTAssertEqual(object["aiChoosesDuration"] as? Bool, true)
        XCTAssertEqual(object["unavailableEquipment"] as? [String], ["Treadmill"])
    }


}
