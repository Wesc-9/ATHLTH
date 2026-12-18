import XCTest
@testable import ATHLTH

final class ATHLTHCoachPlanModernIntakeTests: XCTestCase {
    private func completeBase() -> ATHLTHAIProgramIntake {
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
        // Explicit enum case: `.none` on the optional property means nil.
        intake.injuryStatus = ATHLTHAIProgramIntake.InjuryStatus.none
        return intake
    }

    func testSingleWorkoutIntakeFixesOnlyScheduleFields() {
        var intake = completeBase()
        intake.coachChoosesFrequency = true
        intake.healthSharingAuthorized = false
        let calendar = Calendar(identifier: .gregorian)
        let tuesday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 24))!
        intake.restrictToSingleWorkout(on: tuesday, calendar: calendar)
        XCTAssertEqual(intake.durationWeeks, 1)
        XCTAssertEqual(intake.sessionsPerWeek, 1)
        XCTAssertEqual(intake.availableDays, [2])
        XCTAssertFalse(intake.coachChoosesFrequency)
        XCTAssertFalse(intake.varyWeeks)
        XCTAssertEqual(intake.trainingTypes, [.running])
        XCTAssertEqual(intake.sessionDurationMinutes, 45)
        XCTAssertFalse(intake.healthSharingAuthorized)
        XCTAssertTrue(intake.isComplete)
    }

    func testNoInjuriesIsAnExplicitAnswerRatherThanMissingInput() {
        let intake = completeBase()
        XCTAssertEqual(intake.injuryStatus?.rawValue, "none")
        XCTAssertFalse(intake.validationIssues.contains("injuryStatus"))
        XCTAssertTrue(intake.isComplete, "Unexpected intake issues: \(intake.validationIssues)")
    }

    func testAnyWeekCountAndWorkoutMinutesWithinSupportedRange() {
        var intake = completeBase()
        intake.durationWeeks = 13
        intake.sessionDurationMinutes = 37
        XCTAssertTrue(intake.isComplete, "Unexpected intake issues: \(intake.validationIssues)")

        intake.durationWeeks = 0
        XCTAssertTrue(intake.validationIssues.contains("durationWeeks"))
        intake.durationWeeks = 53
        XCTAssertTrue(intake.validationIssues.contains("durationWeeks"))
        intake.durationWeeks = 13

        intake.sessionDurationMinutes = 9
        XCTAssertTrue(intake.validationIssues.contains("sessionDurationMinutes"))
        intake.sessionDurationMinutes = 181
        XCTAssertTrue(intake.validationIssues.contains("sessionDurationMinutes"))
    }

    func testTwoInjuriesKeepIndependentConditionsAndConsent() throws {
        var intake = completeBase()
        intake.injuryStatus = .considerations
        intake.injuries = [
            .init(area: "Knees", condition: .avoidLoading),
            .init(area: "Shoulders", condition: .trainLightly)
        ]
        intake.injuryNotes = "Some private details"
        XCTAssertTrue(intake.isComplete)
        XCTAssertNil(intake.sharedInjurySafetyNotes)
        XCTAssertFalse(intake.coachContext.contains("Knees"))
        XCTAssertFalse(intake.coachContext.contains("Shoulders"))
        XCTAssertFalse(intake.coachContext.contains("Some private details"))

        intake.healthSharingAuthorized = true
        XCTAssertTrue(intake.isComplete)
        let shared = try XCTUnwrap(intake.sharedInjurySafetyNotes)
        XCTAssertTrue(shared.contains("Knees"))
        XCTAssertTrue(shared.contains("Shoulders"))
        XCTAssertTrue(shared.contains("Do not prescribe loading"))
        XCTAssertTrue(shared.contains("Only gentle, low-load movements"))
        XCTAssertFalse(intake.coachContext.contains("Knees"))
        XCTAssertTrue(intake.avoidLowerBodyTraining)
    }

    func testIncompleteInjuryRowsAreRejectedInsteadOfBorrowingAnotherCondition() {
        var intake = completeBase()
        intake.injuryStatus = .considerations
        intake.injuries = [
            .init(area: "Knees", condition: .someLimitations),
            .init(area: "Shoulders", condition: nil)
        ]
        XCTAssertTrue(intake.validationIssues.contains("injuryEntries"))
        intake.injuries[1].condition = .trainLightly
        XCTAssertFalse(intake.validationIssues.contains("injuryEntries"))
        intake.injuries.removeFirst()
        XCTAssertEqual(intake.injuries.first?.area, "Shoulders")
        XCTAssertEqual(intake.injuries.first?.condition, .trainLightly)
        XCTAssertFalse(intake.avoidLowerBodyTraining)
    }

    func testLegacySingleInjuryRemainsSupported() throws {
        var intake = completeBase()
        intake.injuryStatus = .considerations
        intake.injuryAreas = ["Knees"]
        intake.injurySeverity = .moderate
        intake.injuryRestriction = .avoidAffectedArea
        intake.healthSharingAuthorized = true
        XCTAssertTrue(intake.isComplete)
        XCTAssertTrue(try XCTUnwrap(intake.sharedInjurySafetyNotes).contains("Knees"))
    }
    func testUnansweredInjuryAndNoEquipmentSelectionsAreOptional() {
        var intake = completeBase()
        intake.injuryStatus = nil
        intake.equipment = []
        XCTAssertTrue(intake.isComplete, "\(intake.validationIssues)")
        XCTAssertFalse(intake.validationIssues.contains("injuryStatus"))
        XCTAssertFalse(intake.validationIssues.contains("equipment"))
        XCTAssertTrue(intake.coachContext.contains("Injury status was not provided"))
        XCTAssertTrue(intake.coachContext.contains(
            "Assume all standard equipment is available"
        ))
        XCTAssertNil(intake.sharedInjurySafetyNotes)
    }

    func testCoachCanChooseFrequencyAndDurationWhenAthleteAllowsIt() {
        var intake = completeBase()
        intake.sessionsPerWeek = nil
        intake.sessionDurationMinutes = nil
        intake.coachChoosesFrequency = true
        intake.coachChoosesDuration = true
        XCTAssertTrue(intake.isComplete, "\(intake.validationIssues)")
        XCTAssertTrue(intake.coachContext.contains(
            "Coach chooses within available weekdays"
        ))
        XCTAssertTrue(intake.coachContext.contains(
            "Coach chooses 10–180 minutes"
        ))
        intake.coachChoosesFrequency = false
        XCTAssertTrue(intake.validationIssues.contains("sessionsPerWeek"))
        intake.coachChoosesDuration = false
        XCTAssertTrue(intake.validationIssues.contains("sessionDurationMinutes"))
    }

    func testCyclingAloneIsAValidCoachTrainingChoice() {
        var intake = completeBase()
        intake.trainingTypes = []
        intake.includesCycling = true
        XCTAssertEqual(intake.resolvedTrainingFocus, .generalFitness)
        XCTAssertFalse(intake.validationIssues.contains("trainingTypes"))
        XCTAssertTrue(intake.coachContext.contains("Cycling"))
    }

    func testUnavailableEquipmentIsIndependentOfAvailableEquipment() {
        var intake = completeBase()
        intake.equipment = []
        intake.unavailableEquipment = ["Treadmill", "Squat rack"]
        XCTAssertTrue(intake.isComplete, "\(intake.validationIssues)")
        XCTAssertTrue(intake.coachContext.contains(
            "Unavailable equipment (never prescribe): Squat rack, Treadmill"
        ))
        XCTAssertTrue(intake.coachContext.contains(
            "Assume all standard equipment is available except explicitly excluded"
        ))
    }

    func testStrongerOutcomeRequiresRealLiftAndWeight() {
        var intake = completeBase()
        intake.outcomes = [.stronger]
        XCTAssertTrue(intake.validationIssues.contains("targetExerciseName"))
        XCTAssertTrue(intake.validationIssues.contains("targetLiftKilograms"))
        intake.targetExerciseName = "Benkpress"
        intake.targetLiftKilograms = 100
        XCTAssertTrue(intake.isComplete, "\(intake.validationIssues)")
        XCTAssertTrue(intake.coachContext.contains("100 kg in Benkpress"))
    }

    func testStandaloneStrengthAvoidsConditioningAndMobilityUnlessRequested() {
        XCTAssertFalse(ATHLTHUniversalCoachPolicy.isControlledStrengthMovement(
            name: "Burpee med lengdehopp", requestedGoal: "build muscle"))
        XCTAssertFalse(ATHLTHUniversalCoachPolicy.isControlledStrengthMovement(
            name: "Half Moon Pose", requestedGoal: "stronger"))
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.isControlledStrengthMovement(
            name: "Burpee med lengdehopp", requestedGoal: "Burpee med lengdehopp"))
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.isControlledStrengthMovement(
            name: "Bench Press", requestedGoal: "build muscle"))
    }

    func testCorePulldownIsNotClassifiedAsBackTraining() {
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.movementPattern(
            name: "Banded Dead Bug Pulldown", primaryMuscles: "Abdominals"), "core")
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.movementPattern(
            name: "Lat Pulldown", primaryMuscles: "Latissimus dorsi"), "pull")
    }

    func testFoundationalResistanceExercisesReceivePriority() {
        XCTAssertGreaterThan(
            ATHLTHUniversalCoachPolicy.singleStrengthPriority(name: "Bench Press", primaryMuscles: "Chest"),
            ATHLTHUniversalCoachPolicy.singleStrengthPriority(name: "Unusual Chest Movement", primaryMuscles: "Chest"))
        XCTAssertGreaterThan(
            ATHLTHUniversalCoachPolicy.singleStrengthPriority(name: "Squat", primaryMuscles: "Quadriceps"),
            ATHLTHUniversalCoachPolicy.singleStrengthPriority(name: "Unusual Leg Movement", primaryMuscles: "Quadriceps"))
    }

    func testReviewedExerciseProfilesMatchPermanentCatalogIDs() {
        let seated = ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "seated-leg-curl")
        XCTAssertEqual(seated, ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "athlth-native-seated-leg-curl"))
        XCTAssertEqual(seated?.family, "knee-flexion")
        XCTAssertEqual(seated?.evidenceID, "seated-leg-curl-2021")
        XCTAssertEqual(seated?.compound, false)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "leg-press")?.compound, true)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "leg-extension")?.compound, false)
        XCTAssertNotEqual(ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "leg-press")?.family,
                          ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "leg-extension")?.family)
        XCTAssertNotEqual(ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "lat-pulldown")?.family,
                          ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "seated-cable-row")?.family)
        XCTAssertNotEqual(ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "rear-delt-fly")?.family,
                          ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "lateral-raise")?.family)
        XCTAssertNil(ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "unreviewed-movement"))
        XCTAssertNil(ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "overhead-triceps-stretch"))
    }

    func testExerciseResearchIsGoalSpecificAndHasTraceableSources() {
        let ids = Set(ATHLTHUniversalCoachPolicy.evidenceSources.map(\.id))
        for slug in ["seated-leg-curl", "cable-overhead-tricep-extension", "leg-extension", "hip-thrust", "standing-calf-raise"] {
            let evidence = ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: slug)?.evidenceID
            XCTAssertTrue(evidence.map { ids.contains($0) } ?? false)
            XCTAssertGreaterThan(ATHLTHUniversalCoachPolicy.strengthEvidenceBonus(sourceIdentifier: slug, intent: .hypertrophy), 0)
            XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthEvidenceBonus(sourceIdentifier: slug, intent: .maximalStrength), 0)
        }
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthEvidenceBonus(sourceIdentifier: "lying-leg-curl", intent: .hypertrophy), 0)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthEvidenceBonus(sourceIdentifier: "unreviewed-movement", intent: .hypertrophy), 0)
    }

    func testWarmupFitsActualStrengthRecipeWithoutChangingSetsOrRest() throws {
        let main = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: "Press",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 10,
            durationSeconds: nil, targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        let seconds = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: [main]))
        let prepared = ATHLTHUniversalCoachPolicy.traditionalStrengthPreparation([main], minutes: 15)
        XCTAssertEqual(prepared.first?.resolvedPhase, .warmup)
        XCTAssertEqual(prepared.first?.durationSeconds, 240)
        XCTAssertEqual(prepared.last?.repetitions, main.repetitions)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: prepared), seconds + 240)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.traditionalStrengthPreparation(prepared, minutes: 15), prepared)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.traditionalStrengthPreparation([main], minutes: 0), [main])
    }

    func testSingleWorkoutPreparationPreservesGeneralAndAddsAdjacentLibraryPractice() throws {
        let id = UUID()
        let movement = ExerciseSnapshot(name: "Bench press", instructions: [],
            primaryMuscles: ["Chest"], equipment: ["Barbell"], imageURL: nil)
        var main = WorkoutTemplateBlock(sequence: 2, kind: .exercise, title: "Bench press",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 8,
            durationSeconds: nil, targetWeightKilograms: 40, loadNote: nil,
            notes: nil, phase: .main)
        main.exerciseID = id
        main.exerciseSnapshot = movement
        main.setCount = 3
        main.restBetweenSetsSeconds = 90
        let note = WorkoutTemplateBlock(sequence: 1, kind: .note, title: "Warmup",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 120,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)

        let prepared = try XCTUnwrap(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            [note, main], kind: .strength, include: true, skip: false, maximumMinutes: 15))
        XCTAssertEqual(prepared.count, 3)
        XCTAssertEqual(prepared.first, note)
        let practice = try XCTUnwrap(prepared.dropFirst().first)
        XCTAssertEqual(practice.kind, .exercise)
        XCTAssertEqual(practice.resolvedPhase, .warmup)
        XCTAssertEqual(practice.exerciseID, id)
        XCTAssertEqual(practice.exerciseSnapshot, movement)
        XCTAssertNil(practice.targetWeightKilograms)
        XCTAssertEqual(practice.targetEffortRPE, 3)
        XCTAssertEqual(practice.setCount, 1)
        XCTAssertEqual(prepared.last, ATHLTHWorkoutPhasePlacement.renumbered(main, sequence: 3))
        XCTAssertLessThanOrEqual(try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: prepared)), 900)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            prepared, kind: .strength, include: true, skip: false, maximumMinutes: 15), prepared)

        let skipped = try XCTUnwrap(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            prepared, kind: .strength, include: false, skip: true, maximumMinutes: 15))
        XCTAssertEqual(skipped.count, 1)
        XCTAssertEqual(skipped.first?.resolvedPhase, .main)
        XCTAssertEqual(skipped.first?.setCount, 3)
        XCTAssertEqual(skipped.first?.restBetweenSetsSeconds, 90)
        XCTAssertEqual(skipped.first?.targetWeightKilograms, 40)
    }

    func testLongStrengthPreparationUsesDistinctMovementsWithinBudget() throws {
        let first = ExerciseSnapshot(name: "Bench press", instructions: [],
            primaryMuscles: ["Chest"], equipment: ["Barbell"], imageURL: nil)
        let second = ExerciseSnapshot(name: "Seated row", instructions: [],
            primaryMuscles: ["Back"], equipment: ["Cable"], imageURL: nil)
        let exercises = [first, second].map {
            PlannedExercise(id: UUID(), exerciseID: UUID(), embeddedExercise: $0,
                sets: 3, reps: 8, targetWeightKilograms: 40, targetRPE: 8, restSeconds: 90, notes: nil)
        }
        let main = ATHLTHUniversalCoachPolicy.uniformStrengthBlocks(exercises)
        let prepared = try XCTUnwrap(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            main, kind: .strength, include: true, skip: false, maximumMinutes: 25))
        let general = prepared.filter { $0.resolvedPhase == .warmup && $0.kind == .note }
        XCTAssertEqual(general.count, 1)
        XCTAssertEqual(prepared.first?.kind, .note)
        XCTAssertGreaterThanOrEqual(general.first?.durationSeconds ?? 0, 60)
        let warmup = prepared.filter { $0.resolvedPhase == .warmup && $0.kind == .exercise }
        XCTAssertEqual(warmup.map(\.exerciseID), main.filter { $0.kind == .exercise }.map(\.exerciseID))
        // Both lifts are prescribed at RPE 8; allow two light practice
        // sets for each, without taking time away from working-set recovery.
        XCTAssertEqual(warmup.map(\.setCount), [2, 2])
        XCTAssertTrue(warmup.allSatisfy { $0.targetWeightKilograms == nil && $0.targetEffortRPE == 3 })
        for index in prepared.indices where prepared[index].kind == .exercise && prepared[index].resolvedPhase == .warmup {
            XCTAssertTrue(prepared.indices.contains(index + 1))
            guard prepared.indices.contains(index + 1) else { continue }
            XCTAssertEqual(prepared[index + 1].resolvedPhase, .main)
            XCTAssertEqual(prepared[index + 1].exerciseID, prepared[index].exerciseID)
        }
        let retainedWork = prepared.filter { $0.resolvedPhase != .warmup }
            .enumerated().map { ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1) }
        XCTAssertEqual(retainedWork, main)
        XCTAssertEqual(prepared.filter { $0.resolvedPhase == .main }.map(\.setCount), [3, 3])
        XCTAssertLessThanOrEqual(try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: prepared)), 1500)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            prepared, kind: .strength, include: true, skip: false, maximumMinutes: 25), prepared)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            prepared, kind: .strength, include: false, skip: true, maximumMinutes: 25), main)
        XCTAssertNil(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            main, kind: .strength, include: true, skip: false, maximumMinutes: 10))
    }

    @MainActor func testExecutableGeneralWarmupUsesNativeTimerAndPreservesDuration() throws {
        let main = WorkoutTemplateBlock(sequence: 2, kind: .exercise, title: "Press",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 8,
            durationSeconds: nil, targetWeightKilograms: 40, loadNote: nil, notes: nil, phase: .main)
        let general = WorkoutTemplateBlock(sequence: 1, kind: .note, title: "Warmup",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 240, targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        let original = [general, main]
        let materialized = ATHLTHUniversalCoachPolicy.executableGeneralStrengthPreparation(
            original, library: [], rowingAvailable: false)
        let warmup = try XCTUnwrap(materialized.first)
        XCTAssertTrue(ATHLTHFreeStrengthRecipePolicy.isPortableCoachWarmup(warmup))
        XCTAssertEqual(warmup.durationSeconds, 240)
        XCTAssertEqual(warmup.targetEffortRPE, 2)
        XCTAssertEqual(warmup.restBetweenSetsSeconds, 0)
        XCTAssertEqual(materialized.last, main)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: original),
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: materialized))
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.executableGeneralStrengthPreparation(
            materialized, library: [], rowingAvailable: false), materialized)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            materialized, kind: .strength, include: false, skip: true, maximumMinutes: 15)?.map(\.kind), [.exercise])
        var malformed = warmup
        malformed.targetWeightKilograms = 20
        XCTAssertFalse(ATHLTHFreeStrengthRecipePolicy.isPortableCoachWarmup(malformed))
        let logs = StrengthWorkoutStore.strengthExerciseLogsFromBlocks(materialized)
        XCTAssertTrue(logs.first?.exercise.isFreeStrengthTimer == true)
        XCTAssertEqual(logs.first?.sets.first?.plannedDurationSeconds, 240)
        XCTAssertEqual(logs.first?.sets.first?.isWarmUp, true)
    }

    @MainActor func testGeneralWarmupSelectsExactRowingOnlyWhenAvailable() throws {
        let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
            name: "Rowing Machine", instructions: [], primaryMuscles: ["Back"],
            secondaryMuscles: [], equipment: ["Rowing Machine"], imageURL: nil,
            isVisibleOutsideOwnerLibrary: true)
        let rower = ExerciseLibraryEntry(id: exercise.id, exercise: exercise, source: .repDB,
            sourceIdentifier: "rowing-machine", summary: nil, tips: [], category: "cardio",
            difficulty: "Beginner", bodyPart: "Back", imageStartURL: nil, imagePeakURL: nil)
        var main = WorkoutTemplateBlock(sequence: 2, kind: .exercise, title: "Bench press",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: 40, loadNote: nil, notes: nil, phase: .main)
        main.exerciseSnapshot = ExerciseSnapshot(name: "Bench press", instructions: [],
            primaryMuscles: ["Chest"], equipment: ["Barbell"], imageURL: nil)
        let general = WorkoutTemplateBlock(sequence: 1, kind: .note, title: "Warmup",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 240,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        let prepared = ATHLTHUniversalCoachPolicy.executableGeneralStrengthPreparation(
            [general, main], library: [rower], rowingAvailable: true)
        XCTAssertEqual(prepared.first?.exerciseID, rower.id)
        XCTAssertEqual(prepared.first?.durationSeconds, 240)
        XCTAssertEqual(prepared.first?.targetResistanceLevel, 2)
        XCTAssertNil(prepared.first?.repetitions)
        XCTAssertEqual(prepared.first?.resolvedPhase, .warmup)
        XCTAssertEqual(prepared.last, main)
        let unavailable = ATHLTHUniversalCoachPolicy.executableGeneralStrengthPreparation(
            [general, main], library: [rower], rowingAvailable: false)
        XCTAssertTrue(ATHLTHFreeStrengthRecipePolicy.isPortableCoachWarmup(try XCTUnwrap(unavailable.first)))

        var rowingWork = main
        rowingWork.exerciseID = rower.id
        rowingWork.exerciseSlug = rower.sourceIdentifier
        rowingWork.exerciseSnapshot = rower.exercise.snapshot
        rowingWork.title = rower.name
        rowingWork.repetitions = nil
        rowingWork.durationSeconds = 300
        rowingWork.targetWeightKilograms = nil
        rowingWork.targetResistanceLevel = 6
        rowingWork.targetEffortRPE = 7
        let both = ATHLTHUniversalCoachPolicy.executableGeneralStrengthPreparation(
            [general, rowingWork], library: [rower], rowingAvailable: true)
        XCTAssertEqual(both.map(\.exerciseID), [rower.id, rower.id])
        XCTAssertEqual(both.map(\.targetResistanceLevel), [2, 6])
        XCTAssertEqual(both.map(\.targetEffortRPE), [2, 7])
        XCTAssertEqual(both.expandedForExecution().map(\.targetResistanceLevel), [2, 6])
        let decoded = try JSONDecoder().decode([WorkoutTemplateBlock].self, from: JSONEncoder().encode(both))
        XCTAssertEqual(decoded.map(\.targetResistanceLevel), [2, 6])
        let logs = StrengthWorkoutStore.strengthExerciseLogsFromBlocks(decoded)
        XCTAssertEqual(logs.map { $0.sets.first?.plannedResistanceLevel }, [2, 6])
        XCTAssertTrue(logs.allSatisfy { $0.sets.first?.resolvedLoadKind == .resistanceLevel })
        XCTAssertTrue(logs.allSatisfy { $0.sets.first?.plannedWeightKilograms == nil })
        XCTAssertTrue(ATHLTHPlanDraftValidator.nativeBlockIssues(decoded).isEmpty)
        var invalid = decoded[1]
        invalid.targetResistanceLevel = 11
        XCTAssertTrue(ATHLTHPlanDraftValidator.nativeBlockIssues([invalid]).contains("invalid_native_target"))
    }

    func testRelatedPressesReduceOnlyExtraPracticeAndKeepMainWork() throws {
        func block(_ slug: String, _ sequence: Int, effort: Int) -> WorkoutTemplateBlock {
            var value = WorkoutTemplateBlock(sequence: sequence, kind: .exercise, title: slug,
                exerciseSlug: slug, distanceMeters: nil, repetitions: 8, durationSeconds: nil,
                targetWeightKilograms: 40, loadNote: nil, notes: nil, phase: .main)
            value.exerciseID = UUID()
            value.exerciseSnapshot = ExerciseSnapshot(name: slug, instructions: [],
                primaryMuscles: ["Chest"], equipment: ["Barbell"], imageURL: nil)
            value.targetEffortRPE = effort
            value.setCount = 3
            value.restBetweenSetsSeconds = 90
            return value
        }
        let first = block("bench-press", 1, effort: 8)
        var second = block("incline-bench-press", 2, effort: 8)
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.sharesRecentPreparation(second, earlier: [first]))
        let result = try XCTUnwrap(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            [first, second], kind: .strength, include: true, skip: false, maximumMinutes: 45))
        XCTAssertEqual(result.filter { $0.resolvedPhase == .warmup && $0.kind == .exercise }.map(\.setCount), [2, 1])
        XCTAssertEqual(result.filter { $0.resolvedPhase == .main }.map(\.setCount), [3, 3])
        second.targetEffortRPE = 9
        let heavy = try XCTUnwrap(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            [first, second], kind: .strength, include: true, skip: false, maximumMinutes: 45))
        XCTAssertEqual(heavy.filter { $0.resolvedPhase == .warmup && $0.kind == .exercise }.map(\.setCount), [2, 2])
        second.exerciseSlug = nil
        XCTAssertFalse(ATHLTHUniversalCoachPolicy.sharesRecentPreparation(second, earlier: [first]))
    }

    func testEasyCardioShortensOnlyGeneralPreparation() {
        var general = ATHLTHFreeStrengthRecipePolicy.make(phase: .warmup)
        general.durationSeconds = 300
        general.targetEffortRPE = 2
        var practice = WorkoutTemplateBlock(sequence: 2, kind: .exercise, title: "Press",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        practice.setCount = 2
        var work = practice
        work.phase = .main
        let recipe = [general, practice, work]
        var cardio = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Treadmill",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 600,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        cardio.targetEffortRPE = 3
        let result = ATHLTHUniversalCoachPolicy.preparationAfterEasyCardio(recipe, cardio: [cardio])
        XCTAssertEqual(result.first?.durationSeconds, 180)
        XCTAssertEqual(Array(result.dropFirst()), [practice, work])
        cardio.targetEffortRPE = 8
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.preparationAfterEasyCardio(recipe, cardio: [cardio]), recipe)
        cardio.targetEffortRPE = nil
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.preparationAfterEasyCardio(recipe, cardio: [cardio]), recipe)
    }

    func testSingleWorkoutAutomaticPreparationDoesNotInventWarmupWhenAbsent() {
        let main = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: "Press",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 10,
            durationSeconds: nil, targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            [main], kind: .strength, include: false, skip: false, maximumMinutes: 15), [main])
    }

    func testUniformStrengthKeepsThreeSetsAndRestOnOneExercise() throws {
        let id = UUID()
        let movement = ExerciseSnapshot(name: "Squat", instructions: [],
            primaryMuscles: ["Quads"], equipment: ["Barbell"], imageURL: nil)
        let exercise = PlannedExercise(id: UUID(), exerciseID: id, embeddedExercise: movement,
            sets: 3, reps: 8, targetWeightKilograms: 30, targetRPE: 7, restSeconds: 90, notes: nil)
        let blocks = ATHLTHUniversalCoachPolicy.uniformStrengthBlocks([exercise])
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks.first?.exerciseID, id)
        XCTAssertEqual(blocks.first?.setCount, 3)
        XCTAssertEqual(blocks.first?.restBetweenSetsSeconds, 90)
        XCTAssertEqual(blocks.first?.targetEffortRPE, 7)
        XCTAssertEqual(blocks.first?.targetWeightKilograms, 30)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks), 321)
        XCTAssertEqual(blocks.expandedForExecution().filter { $0.kind == .exercise }.count, 3)
    }

    func testConventionalCoachRecipeIncludesRestBetweenExercisesOnly() throws {
        let movement = ExerciseSnapshot(name: "Press", instructions: [],
            primaryMuscles: ["Chest"], equipment: ["Barbell"], imageURL: nil)
        let exercises = (0..<2).map { _ in
            PlannedExercise(id: UUID(), exerciseID: UUID(), embeddedExercise: movement,
                sets: 3, reps: 8, targetWeightKilograms: 30, targetRPE: 7, restSeconds: 90, notes: nil)
        }
        let blocks = ATHLTHUniversalCoachPolicy.uniformStrengthBlocks(exercises)
        XCTAssertEqual(blocks.map(\.kind), [.exercise, .rest, .exercise])
        XCTAssertEqual(blocks.map(\.sequence), [1, 2, 3])
        XCTAssertEqual(blocks[1].durationSeconds, 90)
        XCTAssertEqual(blocks[1].resolvedPhase, .recovery)
        XCTAssertEqual(blocks.last?.setCount, 3)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks), 732)
    }

    func testSkippingWarmupDoesNotLeaveItsRecoveryOrRemoveMainRecovery() throws {
        let warmup = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Walk",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 120,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        var rest = warmup
        rest.sequence = 2
        rest.kind = .rest
        rest.phase = .recovery
        rest.durationSeconds = 30
        var work = warmup
        work.sequence = 3
        work.phase = .main
        work.durationSeconds = 240
        var mainRest = rest
        mainRest.sequence = 4
        var nextWork = work
        nextWork.sequence = 5
        let remaining = try XCTUnwrap(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            [warmup, rest, work, mainRest, nextWork], kind: .running,
            include: false, skip: true, maximumMinutes: 20))
        XCTAssertEqual(remaining.map(\.sequence), [1, 2, 3])
        XCTAssertEqual(remaining.map(\.kind), [.run, .rest, .run])
        XCTAssertEqual(remaining.map(\.durationSeconds), [240, 30, 240])
    }

    func testSingleCoachPrefillRecognizesMultipleMusclesAndExcludedEquipment() {
        let parsed = ATHLTHSingleCoachTextPrefill.parse("45 minutter bryst og rygg uten stang, på treningssenter")
        XCTAssertEqual(parsed.minutes, 45)
        XCTAssertEqual(parsed.muscles, ["Chest", "Back"])
        XCTAssertEqual(parsed.location, .gym)
        XCTAssertEqual(parsed.exclusions, ["Barbell & plates"])
        XCTAssertEqual(parsed.activity, .strength)
    }

    func testSingleCoachPrefillDoesNotInventAnswersOrInterpretPain() {
        XCTAssertEqual(ATHLTHSingleCoachTextPrefill.parse("Gjør økten bedre"), .init())
        XCTAssertEqual(ATHLTHSingleCoachTextPrefill.parse("Jeg har vondt i ryggen"), .init())
        XCTAssertNil(ATHLTHSingleCoachTextPrefill.parse("30 til 45 min").minutes)
        XCTAssertNil(ATHLTHSingleCoachTextPrefill.parse("maks 45 min").minutes)
        XCTAssertNil(ATHLTHSingleCoachTextPrefill.parse("ikke 45 min").minutes)
        XCTAssertTrue(ATHLTHSingleCoachTextPrefill.parse("Bryst, ikke rygg").muscles == ["Chest"])
    }

    func testSingleCoachPrefillDoesNotSelectOneOfConflictingActivities() {
        let parsed = ATHLTHSingleCoachTextPrefill.parse("løping eller styrke, 40 min")
        XCTAssertNil(parsed.activity)
        XCTAssertEqual(parsed.minutes, 40)
    }

    func testCoachChatCanCaptureHypertrophyGoal() {
        let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en økt for muskelvekst i bryst")
        XCTAssertEqual(intake.strengthGoal, "hypertrophy")
        XCTAssertEqual(intake.focus, .chest)
    }

    func testFavoritePreferenceUsesOnlyValidExerciseIDs() {
        let first = UUID()
        let second = UUID()
        let favorites = ATHLTHUniversalCoachPolicy.favoriteExerciseIDs([first.uuidString, "not-an-id", first.uuidString])
        XCTAssertEqual(favorites, [first])
        XCTAssertGreaterThan(ATHLTHUniversalCoachPolicy.favoriteBonus(id: first, favorites: favorites), 0)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.favoriteBonus(id: second, favorites: favorites), 0)
    }

    func testCardioChatPreservesExplicitWorkoutPurpose() {
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en løpeøkt med intervaller").enduranceGoal, "intervals")
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en rolig gåtur").enduranceGoal, "easy")
    }

    func testReviewedRegionalEmphasisUsesStableIDsWithoutInventedEvidence() {
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.regionalEmphasis(sourceIdentifier: "athlth-native-incline-bench-press").contains("clavicular-pectoralis"))
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.regionalEmphasis(sourceIdentifier: "face-pull").contains("posterior-deltoid"))
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.regionalEmphasis(sourceIdentifier: "hip-adduction").contains("hip-adductors"))
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.regionalEmphasis(sourceIdentifier: "unknown").isEmpty)
        XCTAssertNil(ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "face-pull")?.evidenceID)
    }

    func testPlannedEnduranceRolesDoNotAssumeFutureTrainingSuccess() {
        typealias P = ATHLTHUniversalCoachPolicy
        var evidence = P.AerobicEvidence()
        for _ in 0..<8 { evidence.record(minutes: 40, distanceMeters: 6000) }
        XCTAssertEqual(P.plannedEndurancePurpose(ordinal: 0, phase: .build, evidence: evidence, towardTarget: false, extraRecovery: false, speedGoal: true), .easy)
        XCTAssertEqual(P.plannedEndurancePurpose(ordinal: 1, phase: .build, evidence: evidence, towardTarget: false, extraRecovery: false, speedGoal: true), .threshold)
        XCTAssertEqual(P.plannedEndurancePurpose(ordinal: 2, phase: .build, evidence: evidence, towardTarget: false, extraRecovery: false, speedGoal: true), .longEasy)
        XCTAssertEqual(P.plannedEndurancePurpose(ordinal: 1, phase: .lighter, evidence: evidence, towardTarget: false, extraRecovery: false, speedGoal: true), .easy)
        XCTAssertEqual(P.plannedEndurancePurpose(ordinal: 1, phase: .build, evidence: evidence, towardTarget: true, extraRecovery: false, speedGoal: true), .easy)
        XCTAssertEqual(P.plannedEndurancePurpose(ordinal: 1, phase: .build, evidence: nil, towardTarget: false, extraRecovery: false, speedGoal: true), .easy)
        XCTAssertEqual(P.enduranceMinutes(requested: 90, evidence: evidence, purpose: .longEasy), 40)
        XCTAssertEqual(P.enduranceMinutes(requested: 90, evidence: evidence, purpose: .easy, towardTarget: true), 30)
    }

    func testThresholdRecipeRequiresExposureAndDoesNotInventPace() {
        typealias P = ATHLTHUniversalCoachPolicy
        var evidence = P.AerobicEvidence()
        for _ in 0..<8 { evidence.record(minutes: 40, distanceMeters: 6000) }
        let trained = P.runningRecipe(requested: 40, evidence: evidence, speedFocus: false, purpose: .threshold)
        XCTAssertEqual(trained.filter { $0.targetEffortRPE == 6 }.count, 2)
        XCTAssertEqual(trained.compactMap(\.durationSeconds).reduce(0, +), 2400)
        XCTAssertTrue(trained.allSatisfy { $0.targetPaceSecondsPerKilometer == nil && $0.targetHeartRateZone == nil })
        let unknown = P.runningRecipe(requested: 40, evidence: nil, speedFocus: false, purpose: .threshold)
        XCTAssertTrue(unknown.allSatisfy { ($0.targetEffortRPE ?? 0) <= 3 })
        XCTAssertFalse(P.EndurancePreference.choices(running: false).contains(.threshold))
    }

    func testWeeklyExposureComparisonAndStrengthContinuityAreBounded() {
        typealias P = ATHLTHUniversalCoachPolicy
        var evidence = P.AerobicEvidence()
        for _ in 0..<8 { evidence.record(minutes: 40, distanceMeters: nil) }
        XCTAssertEqual(P.recordedWeeklyMinutes(evidence), 80)
        XCTAssertFalse(P.exceedsRecordedWeeklyMinutes(80, evidence: evidence))
        XCTAssertTrue(P.exceedsRecordedWeeklyMinutes(81, evidence: evidence))
        XCTAssertFalse(P.exceedsRecordedWeeklyMinutes(200, evidence: nil))
        let ids = Set((0..<4).map { _ in UUID() })
        XCTAssertEqual(P.strengthContinuityBonus(previous: ids, candidate: ids, varyWeeks: false), 28)
        XCTAssertEqual(P.strengthContinuityBonus(previous: ids, candidate: ids, varyWeeks: true), 12)
        XCTAssertEqual(P.strengthContinuityBonus(previous: ids, candidate: [], varyWeeks: false), 0)
    }

    func testRaceGoalRecognitionAndReviewWindows() {
        typealias P = ATHLTHUniversalCoachPolicy
        XCTAssertEqual(P.raceDistance("Løpe 5 km"), .fiveK)
        XCTAssertEqual(P.raceDistance("10K konkurranse"), .tenK)
        XCTAssertEqual(P.raceDistance("Half marathon"), .halfMarathon)
        XCTAssertEqual(P.raceDistance("Maraton"), .marathon)
        XCTAssertNil(P.raceDistance("5 km og 10 km"))
        XCTAssertNil(P.raceDistance("110 km"))
        XCTAssertNil(P.raceDistance("7.5 km"))
        XCTAssertEqual(P.raceDistance("10,0 km"), .tenK)
        XCTAssertEqual(P.raceDistance("21,0975 km"), .halfMarathon)
        XCTAssertEqual(P.raceDistance("42,195 km"), .marathon)
        XCTAssertTrue(P.inTargetReviewWindow(remainingDays: 13, race: .marathon))
        XCTAssertFalse(P.inTargetReviewWindow(remainingDays: 13, race: .fiveK))
        XCTAssertFalse(P.inTargetReviewWindow(remainingDays: -1, race: .marathon))
        XCTAssertEqual(P.raceQualityPurpose(.fiveK), .intervals)
        XCTAssertEqual(P.raceQualityPurpose(.marathon), .steady)
    }

    func testHillRecipeRequiresConfirmedOutdoorSettingAndRecentExposure() {
        typealias P = ATHLTHUniversalCoachPolicy
        var evidence = P.AerobicEvidence()
        for _ in 0..<8 { evidence.record(minutes: 40, distanceMeters: 6000) }
        let hills = P.runningRecipe(requested: 30, evidence: evidence, speedFocus: false, purpose: .hills, outdoorsConfirmed: true)
        XCTAssertEqual(hills.filter { $0.targetEffortRPE == 5 }.count, 3)
        XCTAssertEqual(hills.compactMap(\.durationSeconds).reduce(0, +), 1800)
        XCTAssertTrue(hills.allSatisfy { $0.isIndoor == false && $0.targetGradientPercent == nil && $0.treadmillInclinePercent == nil })
        let unconfirmed = P.runningRecipe(requested: 30, evidence: evidence, speedFocus: false, purpose: .hills)
        XCTAssertTrue(unconfirmed.allSatisfy { ($0.targetEffortRPE ?? 0) <= 3 })
        let unknown = P.runningRecipe(requested: 30, evidence: nil, speedFocus: false, purpose: .hills, outdoorsConfirmed: true)
        XCTAssertTrue(unknown.allSatisfy { ($0.targetEffortRPE ?? 0) <= 3 })
    }


    func testTrainingMixRoundsLegacyValuesAndPreservesFivePercentSteps() {
        typealias Allocation = ATHLTHCoachModeAllocation
        var weights: [ATHLTHCoachMode: Int] = [.strength: 81, .running: 19]
        weights = Allocation.normalized(weights)
        XCTAssertEqual(weights, [.strength: 80, .running: 20])
        XCTAssertEqual(Allocation.setting(.strength, percent: 85, in: weights), [.strength: 85, .running: 15])
        XCTAssertEqual(Allocation.setting(.running, percent: 0, in: weights), [.strength: 95, .running: 5])
        for modeCount in 1...ATHLTHCoachMode.allCases.count {
            let modes = Array(ATHLTHCoachMode.allCases.prefix(modeCount))
            var mix = Allocation.normalized(Dictionary(uniqueKeysWithValues: modes.map { ($0, 1) }))
            for mode in modes {
                for percent in stride(from: 0, through: 100, by: 5) {
                    mix = Allocation.setting(mode, percent: percent, in: mix)
                    XCTAssertEqual(mix.values.reduce(0, +), 100)
                    XCTAssertEqual(Set(mix.keys), Set(modes))
                    XCTAssertTrue(mix.values.allSatisfy { $0 >= 5 && $0.isMultiple(of: 5) })
                    XCTAssertEqual(Allocation.normalized(mix), mix)
                }
            }
        }
        XCTAssertEqual(Allocation.targets(weights: [.strength: 80, .running: 20], total: 16), [.strength: 13, .running: 3])
    }

    func testEasyEnduranceDurationUsesVerifiedBudgetWithoutAutomaticDiscount() {
        typealias P = ATHLTHUniversalCoachPolicy
        var evidence = P.AerobicEvidence()
        for _ in 0..<4 { evidence.record(minutes: 60, distanceMeters: nil) }
        XCTAssertEqual(P.enduranceMinutes(requested: 60, evidence: evidence, purpose: .easy), 60)
        XCTAssertEqual(P.enduranceMinutes(requested: 60, evidence: evidence, purpose: .easy, lighter: true), 48)
        XCTAssertEqual(P.enduranceMinutes(requested: 60, evidence: nil, purpose: .easy), 15)
    }

    func testSpecificBicepsGoalRejectsUnrelatedMainExercises() {
        typealias P = ATHLTHUniversalCoachPolicy
        func block(_ name: String, muscles: [String], phase: WorkoutPhaseKind = .main) -> WorkoutTemplateBlock {
            var value = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: name,
                exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
                targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: phase)
            value.exerciseSnapshot = ExerciseSnapshot(name: name, instructions: [], primaryMuscles: muscles,
                equipment: ["Dumbbells"], imageURL: nil)
            value.setCount = 3
            return value
        }
        let curl = block("Curl", muscles: ["Biceps", "Biceps brachii"])
        let press = block("Press", muscles: ["Chest", "Triceps"])
        let warmup = block("Warmup", muscles: ["Shoulders"], phase: .warmup)
        XCTAssertTrue(P.matchesExclusiveMuscleGoal([warmup, curl], targets: ["Biceps"]))
        XCTAssertFalse(P.matchesExclusiveMuscleGoal([curl, press], targets: ["Biceps"]))
        XCTAssertFalse(P.matchesExclusiveMuscleGoal([press], targets: ["Biceps"]))
        XCTAssertFalse(P.matchesExclusiveMuscleGoal([warmup], targets: ["Biceps"]))
        XCTAssertEqual(P.directGoalSets([warmup, curl, press], muscle: "Biceps"), 3)
        XCTAssertEqual(P.directGoalSets([curl, press], muscle: "Triceps"), 3)
        XCTAssertEqual(P.directGoalSets([press], muscle: "Biceps"), 0)
    }

    func testComplementaryTrainingRequiresAnExplicitChoice() {
        var intake = ATHLTHAIProgramIntake()
        intake.muscleGroups = ["Biceps"]
        XCTAssertFalse(intake.includesComplementaryTraining)
        intake.includesComplementaryTraining = true
        XCTAssertTrue(intake.includesComplementaryTraining)
        XCTAssertEqual(intake.muscleGroups, ["Biceps"])
    }

    func testSuggestedGoalMixPreservesSelectedActivitiesAndExistingPreferences() {
        typealias Policy = ATHLTHCoachGoalStrategy
        let original: [ATHLTHCoachMode: Int] = [.strength: 30, .running: 50, .walking: 20]
        let recommended = Policy.recommendedMix(original, goal: .hypertrophy)
        XCTAssertEqual(Set(recommended.keys), Set(original.keys))
        XCTAssertEqual(recommended.values.reduce(0, +), 100)
        XCTAssertEqual(recommended[.strength], 65)
        XCTAssertTrue(recommended.values.allSatisfy { $0 >= 5 && $0.isMultiple(of: 5) })
        XCTAssertEqual(Policy.recommendedMix(recommended, goal: .hypertrophy), recommended)
        XCTAssertEqual(Policy.recommendedMix(original, goal: nil), original)
        XCTAssertEqual(Policy.recommendedMix([.running: 100], goal: .hypertrophy), [.running: 100])
        XCTAssertFalse(Policy.supports(.running, goal: .hypertrophy))
        XCTAssertTrue(Policy.supports(.running, goal: .endurance))
        XCTAssertTrue(Policy.supports(.yoga, goal: .mobility))
    }

    func testGoalQualityGateRejectsMissingPrimaryActivity() {
        let draft = AIProgramDraft(title: "Empty", summary: "", weeks: [])
        XCTAssertTrue(ATHLTHCoachGoalStrategy.qualityIssues(draft, ceiling: nil, targets: [],
            exclusive: false, primary: .hypertrophy, selected: [.strength, .running])
            .contains("missing_primary_activity"))
    }
}
