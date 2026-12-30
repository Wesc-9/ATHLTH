import XCTest
@testable import ATHLTH

final class ATHLTHCoachChatWorkoutTests: XCTestCase {
    func testRowingLevelUsesOnlyComparableRecordedEffort() {
        typealias Observation = ATHLTHCoachStrengthComparableHistory.MachineObservation
        let easy = Observation(level: 6, seconds: 300, meters: nil, effort: 6)
        let hard = Observation(level: 6, seconds: 300, meters: nil, effort: 9)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.rowingWorkLevel(previous: easy, seconds: 300), 6)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.rowingWorkLevel(previous: hard, seconds: 300), 5)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.rowingWorkLevel(previous: easy, seconds: 600), 4)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.rowingWorkLevel(previous: nil, seconds: 300), 4)
    }

    func testCompositeDurationsAndExplicitTotal() throws {
        typealias Intake = ATHLTHCoachChatWorkoutIntake
        for (input, minutes) in [("1 time og 30 minutter", 90), ("1,5 timer", 90),
                                 ("1 t 15 min", 75), ("one hour and 20 minutes", 80),
                                 ("10 min oppvarming i en 60 min styrkeøkt", 60),
                                 ("5 min pause, totalt 45 min", 45), ("60min", 60)] {
            XCTAssertEqual(Intake.requestedMinutes(in: input), minutes, input)
        }
        let previous = Intake.prefilled(from: "Lag en 30 min styrkeøkt")
        XCTAssertEqual(Intake.durationFollowUp("1 time og 30 minutter", previous: previous)?.minutes, 90)
        XCTAssertEqual(Intake.prefilled(from: "20 min løping og 40 min styrke").minutes, 60)
    }

    @MainActor func testMultipleSupersetsKeepOneWarmupAndRespectTime() throws {
        let patterns = ["push", "pull", "hip", "knee", "pull", "pull"]
        let stations = patterns.enumerated().map { index, pattern -> WorkoutTemplateBlock in
            var block = WorkoutTemplateBlock(sequence: index + 1, kind: .exercise,
                title: pattern, exerciseSlug: nil, distanceMeters: nil, repetitions: 8,
                durationSeconds: nil, targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
            block.exerciseID = UUID()
            return block
        }
        for minutes in [60, 90] {
            let blocks = ATHLTHUniversalCoachPolicy.pairedStrength(stations, patterns: patterns,
                rounds: 3, restSeconds: 75, minutes: minutes)
            XCTAssertEqual(Set(blocks.compactMap(\.groupID)).count, 3)
            XCTAssertTrue(ATHLTHPlanDraftValidator.nativeBlockIssues(blocks).isEmpty)
            let steps = blocks.expandedForExecution()
            XCTAssertEqual(steps.filter { $0.resolvedPhase == .warmup }.count, 1)
            XCTAssertEqual(steps.filter { $0.resolvedPhase == .cooldown }.count, 1)
            XCTAssertEqual(steps.filter { $0.kind == .exercise }.count, 18)
            XCTAssertEqual(steps.filter { $0.kind == .rest }.count, 8)
            let seconds = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks))
            XCTAssertLessThanOrEqual(seconds, Double(minutes * 60))
        }
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.pairedStrength(stations, patterns: patterns,
            rounds: 3, restSeconds: 120, minutes: 15).isEmpty)
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.pairedStrength(stations,
            patterns: Array(repeating: "push", count: 6), rounds: 2, restSeconds: 75, minutes: 60).isEmpty)
    }

    func testLocalIntentPatchPreservesPreviousChoicesAndLiteralTime() throws {
        var previous = ATHLTHCoachChatWorkoutIntake()
        previous.focus = .chest
        previous.place = .home
        previous.strengthGoal = "hypertrophy"
        previous.minutes = 30
        previous.submitted = true
        let patch = ATHLTHCoachWorkoutIntentPatch(action: "revise", minutes: 45)
        let result = try XCTUnwrap(patch.resolve(source: "Gjør den til 60 min", baseline: .init(), previous: previous))
        XCTAssertEqual(result.intake.minutes, 60)
        XCTAssertEqual(result.intake.focus, .chest)
        XCTAssertEqual(result.intake.place, .home)
        XCTAssertEqual(result.intake.strengthGoal, "hypertrophy")
        XCTAssertFalse(result.intake.submitted)
        XCTAssertFalse(result.needsReview)
    }

    func testExplicitHybridSplitDoesNotTreatFirstDurationAsTotal() throws {
        let request = "Lag 20 min løping og 40 min styrke"
        let split = try XCTUnwrap(ATHLTHCoachChatWorkoutIntake.explicitHybridSplit(request))
        XCTAssertEqual(split.running, 20)
        XCTAssertEqual(split.strength, 40)
        let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: request)
        XCTAssertEqual(intake.minutes, 60)
        XCTAssertEqual(intake.treadmillMinutes, 20)
        XCTAssertTrue(intake.isStrengthFocus)
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.explicitHybridSplit("20 min løping og 60 min styrke")?.strength, 60)
        XCTAssertNil(ATHLTHCoachChatWorkoutIntake.explicitHybridSplit("90 min løping og 100 min styrke"))
        for request in ["Lag 40 min styrke og 20 min løping på tredemølle",
                        "Create 40 min strength training and 20 min running on the treadmill"] {
            let reversed = try XCTUnwrap(ATHLTHCoachChatWorkoutIntake.explicitHybridSplit(request))
            XCTAssertEqual(reversed.running, 20)
            XCTAssertEqual(reversed.strength, 40)
            let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: request)
            XCTAssertEqual(intake.minutes, 60)
            XCTAssertEqual(intake.treadmillMinutes, 20)
        }
        XCTAssertNil(ATHLTHCoachChatWorkoutIntake.explicitHybridSplit("100 min styrke og 90 min løping"))
    }

    func testRegionalFocusKeepsTheParentMuscleAndRequestedDuration() throws {
        let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en økt med øvre bryst på 60 min")
        XCTAssertEqual(intake.activeRegions, [.upperChest])
        XCTAssertTrue(intake.activeMuscleGroups.contains(.chest))
        XCTAssertEqual(intake.minutes, 60)
        let patch = ATHLTHCoachWorkoutIntentPatch(action: "create", regionalFocus: ["rearShoulder"])
        let resolved = try XCTUnwrap(patch.resolve(source: "Bakside skuldre", baseline: .init(), previous: nil))
        XCTAssertEqual(resolved.intake.activeRegions, [.rearShoulder])
        XCTAssertTrue(resolved.intake.activeMuscleGroups.contains(.shoulders))
    }

    func testOfflineExerciseRevisionRequiresAnExplicitReplacement() {
        let patch = ATHLTHCoachWorkoutIntentPatch.explicitExerciseRevision("Bytt ut Armheving med Benkpress")
        XCTAssertEqual(patch?.action, "revise")
        XCTAssertEqual(patch?.excludeExercises, ["Armheving"])
        XCTAssertEqual(patch?.includeExercises, ["Benkpress"])
        XCTAssertNil(ATHLTHCoachWorkoutIntentPatch.explicitExerciseRevision("Hva er forskjellen på armheving og benkpress?"))
    }

    @MainActor func testCombinedWorkoutRequiresCoverageAndExactLibraryNames() throws {
        let entries = (1...8).map { number -> ExerciseLibraryEntry in
            let muscle = number <= 4 ? "Chest" : "Triceps"
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: "Movement \(number)", instructions: [], primaryMuscles: [muscle],
                secondaryMuscles: [], equipment: ["Dumbbell"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: nil, summary: nil, tips: [],
                category: "Strength", difficulty: nil, bodyPart: muscle, imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.muscleGroups = [.chest, .triceps]
        intake.minutes = 60
        intake.requiredExerciseNames = ["Movement 1"]
        intake.excludedExerciseNames = ["Movement 2"]
        let draft = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).first)
        let ids = Set(draft.workout.resolvedWorkoutBlocks.compactMap(\.exerciseID))
        XCTAssertTrue(ids.contains(entries[0].id))
        XCTAssertFalse(ids.contains(entries[1].id))
        XCTAssertTrue(entries.suffix(4).contains { ids.contains($0.id) })
        XCTAssertTrue(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(draft.workout, library: entries))
        intake.requiredExerciseNames = ["Not in library"]
        XCTAssertTrue(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).isEmpty)
    }

    func testCombinedMuscleIntentAndExerciseRevision() throws {
        let baseline = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en økt for bryst og triceps på 60 min")
        XCTAssertEqual(baseline.activeMuscleGroups, [.chest, .triceps])
        XCTAssertEqual(baseline.minutes, 60)
        let patch = ATHLTHCoachWorkoutIntentPatch(action: "revise", includeExercises: ["Benkpress"], excludeExercises: ["Armheving"])
        let updated = try XCTUnwrap(patch.resolve(source: "Bytt Armheving med Benkpress", baseline: .init(), previous: baseline))
        XCTAssertEqual(updated.intake.activeMuscleGroups, [.chest, .triceps])
        XCTAssertEqual(updated.intake.requiredExerciseNames, ["Benkpress"])
        XCTAssertEqual(updated.intake.excludedExerciseNames, ["Armheving"])
        XCTAssertEqual(updated.intake.minutes, 60)
        let invented = ATHLTHCoachWorkoutIntentPatch(action: "revise", includeExercises: ["Unknown lift"])
        XCTAssertTrue(try XCTUnwrap(invented.resolve(source: "Gjør den bedre", baseline: .init(), previous: baseline)).needsReview)
    }

    func testLocalRecipeChoiceCannotDiscardRequestedDuration() {
        XCTAssertEqual(ATHLTHCoachWorkoutIntentPatch.durationComparableIndices([36, 58, 60], requested: 60), [1, 2])
        XCTAssertEqual(ATHLTHCoachWorkoutIntentPatch.durationComparableIndices([nil, 70, 0], requested: 60), [])
        XCTAssertEqual(ATHLTHCoachWorkoutIntentPatch.durationComparableIndices([35, 37, 39], requested: 60), [1, 2])
    }

    func testLocalIntentRejectsUnknownValuesAndUnsupportedConstraints() throws {
        let patch = ATHLTHCoachWorkoutIntentPatch(action: "create", focus: "invented", minutes: 999,
            method: "unknown", unsupportedConstraint: true)
        let result = try XCTUnwrap(patch.resolve(source: "Lag en økt", baseline: .init(), previous: nil))
        XCTAssertEqual(result.intake.focus, .fullBody)
        XCTAssertEqual(result.intake.minutes, 30)
        XCTAssertTrue(result.needsReview)
        XCTAssertNil(ATHLTHCoachWorkoutIntentPatch(action: "revise").resolve(source: "Endre den", baseline: .init(), previous: nil))
        XCTAssertNil(ATHLTHCoachWorkoutIntentPatch(action: "none").resolve(source: "Hvorfor trener vi?", baseline: .init(), previous: nil))
        XCTAssertNil(ATHLTHCoachWorkoutIntentPatch.validatedChoice(0, count: 3))
        XCTAssertNil(ATHLTHCoachWorkoutIntentPatch.validatedChoice(4, count: 3))
        XCTAssertEqual(ATHLTHCoachWorkoutIntentPatch.validatedChoice(2, count: 3), 1)
    }

    func testRequestAndPrefill() {
        let request = "Gi meg tre alternative økter for å trene rygg om en uke"
        XCTAssertTrue(ATHLTHCoachChatWorkoutIntake.isRequest(request))
        let now = Date()
        let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: request, now: now)
        XCTAssertEqual(intake.focus, .back)
        XCTAssertEqual(intake.alternatives, 3)
        XCTAssertEqual(intake.date, Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: now)))
        XCTAssertFalse(ATHLTHCoachChatWorkoutIntake.isRequest("Utsett økten min"))
    }
    func testExplicitDurationAndFollowUpOverrideEarlierChoices() {
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en 60min økt").minutes, 60)
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: "Planlegg en økt på én time").minutes, 60)
        var previous = ATHLTHCoachChatWorkoutIntake()
        previous.focus = .chest
        previous.submitted = true
        let revised = ATHLTHCoachChatWorkoutIntake.durationFollowUp("Jeg ba om 60min", previous: previous)
        XCTAssertEqual(revised?.minutes, 60)
        XCTAssertEqual(revised?.focus, .chest)
        XCTAssertEqual(revised?.submitted, false)
    }

    func testExtendedDurationIsAcceptedAcrossCoachIntakeAndRevision() throws {
        let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en 90 min styrkeøkt")
        XCTAssertEqual(intake.minutes, 90)
        XCTAssertEqual(intake.durationRange.upperBound, 180)
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en økt på 2 timer").minutes, 120)
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.durationFollowUp("180 min", previous: intake)?.minutes, 180)
        XCTAssertNil(ATHLTHCoachChatWorkoutIntake.durationFollowUp("181 min", previous: intake))
        let patch = ATHLTHCoachWorkoutIntentPatch(action: "revise", minutes: 120)
        XCTAssertEqual(try XCTUnwrap(patch.resolve(source: "Gjør den til 120 min", baseline: .init(), previous: intake)).intake.minutes, 120)
        var recovery = intake
        recovery.focus = .recovery
        XCTAssertEqual(recovery.durationRange.upperBound, 60)
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.maximumHybridRun(total: 180), 120)
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.maximumHybridRun(total: 20), 5)
    }

    @MainActor func testExtendedAerobicBudgetUsesRecordedEvidenceNotRequestedTimeAlone() throws {
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .running
        intake.enduranceGoal = "easy"
        intake.minutes = 120
        let conservative = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: []).first)
        XCTAssertEqual(conservative.requestedMinutes, 120)
        XCTAssertEqual(conservative.workout.durationMinutes, 15)
        var evidence = ATHLTHUniversalCoachPolicy.AerobicEvidence()
        for _ in 0..<4 { evidence.record(minutes: 100, distanceMeters: nil) }
        let longer = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: [], aerobicEvidence: [.running: evidence]).first)
        XCTAssertEqual(longer.workout.durationMinutes, 100)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: longer.workout.resolvedWorkoutBlocks), 6000)
    }

    @MainActor func testLongCoachGenerationPerformance() {
        let entries = (1...9).map { number -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: "Movement \(number)", instructions: [], primaryMuscles: ["Back"],
                secondaryMuscles: [], equipment: ["Dumbbell"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: nil, summary: nil, tips: [],
                category: "Strength", difficulty: nil, bodyPart: "Back", imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .back
        let baseline = intake
        measure {
            for minutes in [60, 90] {
                var request = baseline
                request.minutes = minutes
                let draft = ATHLTHCoachChatWorkoutFactory.makeDrafts(request, library: entries).first
                XCTAssertNotNil(draft)
                XCTAssertLessThanOrEqual(draft?.workout.durationMinutes ?? Int.max, minutes)
            }
        }
    }

    @MainActor func testLongStrengthSessionUsesRealAdditionalTimeWithoutFakingDuration() throws {
        let entries = (1...9).map { number -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: "Movement \(number)", instructions: [], primaryMuscles: ["Back"],
                secondaryMuscles: [], equipment: ["Dumbbell"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: nil, summary: nil, tips: [],
                category: "Strength", difficulty: nil, bodyPart: "Back", imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .back
        let short = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).first)
        intake.minutes = 60
        let long = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).first)
        let seconds = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: long.workout.resolvedWorkoutBlocks))
        let repeatedCatalog = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries + entries).first)
        XCTAssertEqual(repeatedCatalog.requestedMinutes, 60)
        XCTAssertTrue(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(repeatedCatalog.workout, library: entries))
        XCTAssertEqual(long.requestedMinutes, 60)
        XCTAssertEqual(long.workout.durationMinutes, Int(ceil(seconds / 60)))
        XCTAssertGreaterThan(long.workout.durationMinutes ?? 0, short.workout.durationMinutes ?? 0)
        XCTAssertLessThanOrEqual(seconds, 3600)
        XCTAssertTrue(long.workout.resolvedWorkoutBlocks.contains { $0.resolvedPhase == .warmup })
        XCTAssertTrue(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(long.workout, library: entries))
        intake.minutes = 90
        let extended = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).first)
        let extendedSeconds = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: extended.workout.resolvedWorkoutBlocks))
        XCTAssertEqual(extended.requestedMinutes, 90)
        XCTAssertEqual(extended.workout.durationMinutes, Int(ceil(extendedSeconds / 60)))
        XCTAssertGreaterThanOrEqual(extendedSeconds, seconds)
        XCTAssertLessThanOrEqual(extendedSeconds, 5400)
        XCTAssertTrue(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(extended.workout, library: entries))
    }

    func testStrengthAndRunningAreDividedByShare() {
        XCTAssertEqual(ATHLTHCoachWorkoutMix.runShares(total: 30), 10...50)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.runMinutes(share: 10, total: 30), 3)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.runMinutes(share: 10, total: 60), 6)
        // A share that leaves too little strength moves to the closest that fits.
        XCTAssertEqual(ATHLTHCoachWorkoutMix.fitted(90, total: 60), 75)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.runMinutes(share: 90, total: 60), 45)
        for total in stride(from: 20, through: 180, by: 5) {
            let shares = ATHLTHCoachWorkoutMix.runShares(total: total)
            XCTAssertLessThan(shares.lowerBound, shares.upperBound, "\(total)")
            for share in stride(from: shares.lowerBound, through: shares.upperBound, by: ATHLTHCoachWorkoutMix.step) {
                let run = ATHLTHCoachWorkoutMix.runMinutes(share: share, total: total)
                XCTAssertGreaterThanOrEqual(run, ATHLTHCoachChatWorkoutIntake.minimumHybridRun)
                XCTAssertLessThanOrEqual(run, ATHLTHCoachChatWorkoutIntake.maximumHybridRun(total: total))
                XCTAssertGreaterThanOrEqual(total - run, 15)
            }
        }
    }

    func testStrengthAndRunningCanBothBeOnAndOneStaysOn() {
        let strength = ATHLTHCoachWorkoutMix.Selection(strength: true, running: false)
        let both = ATHLTHCoachWorkoutMix.Selection(strength: true, running: true)
        let running = ATHLTHCoachWorkoutMix.Selection(strength: false, running: true)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.tapped(.running, in: strength), both)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.tapped(.strength, in: both), running)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.tapped(.running, in: both), strength)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.tapped(.strength, in: strength), strength)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.tapped(.running, in: running), running)
        // From walking or recovery, a tap starts with that one alone.
        let neither = ATHLTHCoachWorkoutMix.Selection(strength: false, running: false)
        XCTAssertEqual(ATHLTHCoachWorkoutMix.tapped(.running, in: neither), running)
    }

    @MainActor func testTenPercentRunningGivesAShortRunBeforeStrength() throws {
        func entry(_ name: String, slug: String?, muscles: [String], equipment: [String], category: String) -> ExerciseLibraryEntry {
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: name, instructions: [], primaryMuscles: muscles,
                secondaryMuscles: [], equipment: equipment, imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: slug, summary: nil, tips: [],
                category: category, difficulty: nil, bodyPart: muscles.first, imageStartURL: nil, imagePeakURL: nil)
        }
        var library = (1...9).map {
            entry("Movement \($0)", slug: nil, muscles: ["Back"], equipment: ["Dumbbell"], category: "Strength")
        }
        library.append(entry("Treadmill running", slug: "treadmill-running", muscles: ["Legs"], equipment: ["Treadmill"], category: "Cardio"))
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .back
        intake.minutes = 30
        intake.treadmillMinutes = ATHLTHCoachWorkoutMix.runMinutes(share: 10, total: 30)
        let draft = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: library).first)
        let blocks = draft.workout.resolvedWorkoutBlocks
        XCTAssertEqual(blocks.first?.kind, .run)
        XCTAssertEqual(blocks.filter { $0.kind == .run }.compactMap(\.durationSeconds), [180])
        XCTAssertTrue(blocks.contains { $0.kind == .exercise && $0.resolvedPhase == .main })
        XCTAssertEqual(draft.requestedRunMinutes, 3)
    }

    @MainActor func testEmptyLibraryCannotInventStrengthExercises() {
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .back
        intake.alternatives = 3
        XCTAssertTrue(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: []).isEmpty)
    }
    func testDistanceSetupKeepsExplicitUserTargetAndEnvironment() {
        XCTAssertEqual(ATHLTHCoachRunningIntelligence.proposedDistance("Hva om jeg springer 5 km?"), 5)
        XCTAssertNil(ATHLTHCoachRunningIntelligence.proposedDistance("Hva om jeg løper 3–5 km?"))
        XCTAssertNil(ATHLTHCoachRunningIntelligence.proposedDistance("Vondt når jeg løper 5 km"))
        var intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Planlegg løping 5 km på tredemølle uten oppvarming")
        intake.prepareCardioSetup(from: "Planlegg løping 5 km på tredemølle uten oppvarming")
        XCTAssertEqual(intake.cardioSetup?.setting, .treadmill)
        XCTAssertEqual(intake.cardioSetup?.distanceKilometers, 5)
        XCTAssertEqual(intake.cardioSetup?.warmup, false)
        XCTAssertEqual(intake.focus, .running)
    }

    func testWarmupLanguageDoesNotBecomeArmTraining() {
        for question in ["Planlegg løping 5 km på tredemølle med oppvarming",
                         "Plan a running workout 5 km on a treadmill without warmup"] {
            var intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: question)
            intake.prepareCardioSetup(from: question)
            XCTAssertEqual(intake.focus, .running, question)
            XCTAssertEqual(intake.cardioSetup?.setting, .treadmill, question)
            XCTAssertEqual(intake.cardioSetup?.distanceKilometers, 5, question)
            XCTAssertEqual(intake.cardioSetup?.warmup, !question.contains("without"), question)
        }
        var walk = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Planlegg gåtur på tredemølle uten oppvarming")
        walk.prepareCardioSetup(from: "Planlegg gåtur på tredemølle uten oppvarming")
        XCTAssertEqual(walk.focus, .walking)
        XCTAssertEqual(walk.cardioSetup?.setting, .treadmill)
        XCTAssertEqual(walk.cardioSetup?.warmup, false)
        for question in ["Planlegg armtrening", "Tren armer", "Armøkt", "Arm workout"] {
            XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: question).focus, .arms, question)
        }
    }

    @MainActor func testUpcomingEventProtectsTrainingAndDistanceCorrectionPreservesSetting() {
        let now = Date(timeIntervalSince1970: 1800000000)
        let empty = ATHLTHCoachTrainingContext.Snapshot(planTitle: nil, planVersion: nil, upcoming: [], goalTitles: [])
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.protectsUpcomingTraining(empty,
            eventDeadlines: [now.addingTimeInterval(86400)], on: now))
        XCTAssertFalse(ATHLTHUniversalCoachPolicy.protectsUpcomingTraining(empty, eventDeadlines: [], on: now))
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.dailyTrainingLevel(readiness: .ready, sessions28: 10,
            daysSinceRelevantSession: 3, recentRelevantLoad: false, recoveryWarning: false,
            otherTrainingToday: false, supportsProgression: true, protectsUpcoming: true), .easy)
        var intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Planlegg 5 km løping på tredemølle uten oppvarming")
        intake.prepareCardioSetup(from: "Planlegg 5 km løping på tredemølle uten oppvarming")
        let updated = ATHLTHCoachChatWorkoutIntake.cardioDistanceFollowUp("Hva med 8 km?", previous: intake)
        XCTAssertEqual(updated?.cardioSetup?.distanceKilometers, 8)
        XCTAssertEqual(updated?.cardioSetup?.setting, .treadmill)
        XCTAssertEqual(updated?.cardioSetup?.warmup, false)
        XCTAssertNil(ATHLTHCoachChatWorkoutIntake.cardioDistanceFollowUp("Smerter etter 8 km", previous: intake))
    }

    @MainActor func testSharedTrainingLevelsAndStrengthCaps() {
        func level(_ gap: Int?, _ readiness: HomeDailyRecommendationPolicy.Readiness,
                   fatigue: Bool = false, today: Bool = false, progression: Bool = true)
            -> ATHLTHUniversalCoachPolicy.DailyTrainingLevel {
            ATHLTHUniversalCoachPolicy.dailyTrainingLevel(readiness: readiness, sessions28: 10,
                daysSinceRelevantSession: gap, recentRelevantLoad: false, recoveryWarning: fatigue,
                otherTrainingToday: today, supportsProgression: progression)
        }
        XCTAssertEqual(level(7, .ready), .normal)
        XCTAssertEqual(level(3, .ready), .progression)
        XCTAssertEqual(level(3, .ready, progression: false), .normal)
        XCTAssertEqual(level(3, .ready, fatigue: true), .easy)
        XCTAssertEqual(level(3, .ready, today: true), .easy)
        XCTAssertEqual(level(3, .recover), .recovery)
        XCTAssertEqual(level(3, .unavailable), .easy)
        XCTAssertEqual(level(21, .ready), .easy)
        let base = ATHLTHUniversalCoachPolicy.StrengthPrescription(sets: 3, reps: 8, rpe: 8, restSeconds: 120)
        let easy = ATHLTHUniversalCoachPolicy.strengthPrescriptionForDailyLevel(base, level: .easy)
        XCTAssertEqual(easy.sets, 2)
        XCTAssertEqual(easy.rpe, 6)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthPrescriptionForDailyLevel(base, level: .normal).rpe, 7)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthPrescriptionForDailyLevel(base, level: .progression), base)
    }

    @MainActor func testCoachIntensityRespectsEstablishedFitnessAfterShortBreak() {
        func purpose(_ days: Int?, _ readiness: HomeDailyRecommendationPolicy.Readiness,
                     _ recent: Bool = false, _ experienced: Bool = true,
                     _ uncertain: Bool = false, _ familiarDistance: Bool = true) -> ATHLTHUniversalCoachPolicy.EndurancePreference {
            ATHLTHCoachRunningIntelligence.recommendedPurpose(experienced: experienced,
                completed: 10, daysSinceRun: days, readiness: readiness, recentRun: recent,
                budget: 30, familiarDistance: familiarDistance, recoveryUncertain: uncertain)
        }
        XCTAssertEqual(purpose(7, .ready), .steady)
        XCTAssertEqual(purpose(4, .ready), .intervals)
        XCTAssertEqual(purpose(4, .balanced), .steady)
        XCTAssertEqual(purpose(21, .ready), .easy)
        XCTAssertEqual(purpose(7, .takeItEasy), .easy)
        XCTAssertEqual(purpose(7, .unavailable), .easy)
        XCTAssertEqual(purpose(7, .ready, false, false), .easy)
        XCTAssertEqual(purpose(7, .ready, false, true, true), .easy)
        XCTAssertEqual(purpose(7, .ready, false, true, false, false), .easy)
        XCTAssertEqual(purpose(1, .ready, true), .easy)
    }

    @MainActor func testDistanceRecommendationUsesPlannedLoadAndDoesNotExposeMuscleNumbers() {
        let advice = ATHLTHCoachRunningIntelligence.distanceRecommendation(kilometers: 5,
            workouts: [], context: nil, indoor: false, plannedToday: 1, norwegian: true)
        XCTAssertTrue(advice.walking)
        XCTAssertFalse(advice.keepDistance)
        let unknown = ATHLTHCoachRunningIntelligence.distanceRecommendation(kilometers: 5,
            workouts: [], context: nil, indoor: false, plannedToday: 0, norwegian: true)
        XCTAssertFalse(unknown.keepDistance)
        let assessment = ATHLTHCoachRunningIntelligence.distanceAssessment(kilometers: 5, history: [],
            context: .withoutHealthData, indoor: false, plannedToday: 0, norwegian: true)
        XCTAssertFalse(assessment.contains("Estimert muskelrestitusjon"))
        XCTAssertTrue(assessment.contains("historikken kan være ufullstendig"))
    }

    @MainActor func testReviewedCoachEducationUsesExistingRegistry() throws {
        let answer = try XCTUnwrap(ATHLTHUniversalCoachPolicy.educationAnswer("Hva om jeg løper 5 km?", norwegian: true))
        XCTAssertEqual(Set(answer.ids), Set(["running-exposure-2025", "who-activity"]))
        XCTAssertTrue(answer.answer.contains("Uten treningshistorikken"))
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.references(ids: answer.ids).count, 2)
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.references(ids: ["invented-study"]).isEmpty)
        XCTAssertNil(ATHLTHUniversalCoachPolicy.educationAnswer("Jeg har smerter når jeg løper 5 km", norwegian: true))
        let message = RecoveryCoachMessage(role: .assistant, text: answer.answer, evidenceIDs: answer.ids,
            evidencePolicyVersion: ATHLTHUniversalCoachPolicy.evidenceVersion)
        let decoded = try JSONDecoder().decode(RecoveryCoachMessage.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(decoded.evidenceIDs, answer.ids)
        XCTAssertEqual(decoded.evidencePolicyVersion, ATHLTHUniversalCoachPolicy.evidenceVersion)
    }

    @MainActor func testContextualCoachFollowUpsForRunningAdvice() {
        let reply = RecoveryCoachMessage(role: .assistant, text: "En rolig løpetur kan passe.")
        XCTAssertEqual(ATHLTHCoachFollowUpAction.suggestions(for: reply, question: "Hva om jeg løper 5 km?", previousIntake: nil),
                       [.assessDistance, .build, .findRoute])
        XCTAssertFalse(ATHLTHCoachFollowUpAction.suggestions(for: reply, question: "Jeg har smerter når jeg løper", previousIntake: nil).contains(.build))
        let personal = RecoveryCoachMessage(role: .assistant, text: "Vurdert", personalDistanceAssessment: true)
        XCTAssertEqual(ATHLTHCoachFollowUpAction.suggestions(for: personal, question: "Hva om jeg løper 5 km?", previousIntake: nil),
                       [.recommended, .build, .findRoute])
        let form = RecoveryCoachMessage(role: .assistant, text: "Bekreft", workoutIntake: ATHLTHCoachChatWorkoutIntake())
        XCTAssertTrue(ATHLTHCoachFollowUpAction.suggestions(for: form, question: "Løp", previousIntake: nil).isEmpty)
    }

    @MainActor func testCoachFollowUpQuestionsRemainAttachedToAnswer() throws {
        let answer = RecoveryCoachMessage(role: .assistant, text: "Hei", followUpQuestions: ["Hva er målet ditt?"])
        let decoded = try JSONDecoder().decode(RecoveryCoachMessage.self, from: JSONEncoder().encode(answer))
        XCTAssertEqual(decoded.followUpQuestions, answer.followUpQuestions)
        XCTAssertEqual(ATHLTHCoachFollowUpAction.suggestions(for: decoded, question: "Hvordan blir jeg sterkere?", previousIntake: nil),
                       [.question("Hva er målet ditt?"), .explain])
    }

    @MainActor func testAlternativesUseOnlyAvailableDistinctLibraryIDs() {
        let entries = (1...5).map { number -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: "Back movement \(number)", instructions: [], primaryMuscles: ["Back"],
                secondaryMuscles: [], equipment: ["Dumbbell"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: number == 1 ? .custom : .athlthCatalog, sourceIdentifier: nil,
                summary: nil, tips: [], category: "Strength", difficulty: nil,
                bodyPart: "Back", imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .back
        intake.alternatives = 3
        let drafts = ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries)
        XCTAssertEqual(drafts.count, 3)
        let ids = drafts.map { Set($0.workout.resolvedWorkoutBlocks.compactMap(\.exerciseID)) }
        XCTAssertEqual(Set(ids).count, 3)
        XCTAssertTrue(ids.first?.contains(entries[0].id) == true)
        XCTAssertTrue(drafts.allSatisfy { ATHLTHCoachLibraryGate.hasOnlyLibraryReferences($0.workout, library: entries) })
        XCTAssertFalse(drafts.contains { ATHLTHCoachLibraryGate.hasOnlyLibraryReferences($0.workout, library: []) })
    }

    @MainActor func testFocusedAlternativesRemainDistinctAndHonorExclusions() {
        let entries = (1...6).map { index -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: "Back movement \(index)", instructions: [], primaryMuscles: ["Back"],
                secondaryMuscles: [], equipment: ["Dumbbell"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: nil,
                summary: nil, tips: [], category: "Strength", difficulty: nil,
                bodyPart: "Back", imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .back
        intake.alternatives = 3
        let drafts = ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries,
            favoriteExerciseIDs: [entries[0].id, entries[1].id],
            excludedExerciseIDs: [entries[0].id])
        XCTAssertEqual(drafts.count, 3)
        let selected = drafts.map { Set($0.workout.resolvedWorkoutBlocks.compactMap(\.exerciseID)) }
        XCTAssertEqual(Set(selected).count, 3)
        XCTAssertTrue(selected.first?.contains(entries[1].id) == true)
        XCTAssertFalse(selected.contains { $0.contains(entries[0].id) })
    }

    @MainActor func testSharedStrengthDoesNotUseAdvancedExerciseFromInitiator() {
        let entries = (1...3).map { index -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: "Back movement \(index)", instructions: [], primaryMuscles: ["Back"],
                secondaryMuscles: [], equipment: ["Dumbbell"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: nil,
                summary: nil, tips: [], category: "Strength",
                difficulty: index == 1 ? "Advanced" : "Beginner",
                bodyPart: "Back", imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .back
        intake.minutes = 20
        intake.forTogether = true
        let drafts = ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries,
            favoriteExerciseIDs: [entries[0].id])
        XCTAssertEqual(drafts.count, 1)
        XCTAssertFalse(drafts.flatMap { $0.workout.resolvedWorkoutBlocks }.contains {
            $0.exerciseID == entries[0].id || $0.targetWeightKilograms != nil
        })
    }

    func testCoreRequestSynonyms() {
        for request in ["Lag en økt for mage", "Create an abs workout", "Create an abdominal workout"] {
            XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: request).focus, .core)
        }
    }

    @MainActor func testCoreDraftUsesTimedHoldsAndExcludesAdvancedForBeginner() {
        let entries = ["plank", "side-plank", "hollow-body-hold", "strict-toes-to-bar"].map { slug -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: slug, instructions: [], primaryMuscles: ["Core"],
                secondaryMuscles: [], equipment: ["Bodyweight"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: "athlth-native-" + slug,
                summary: nil, tips: [], category: "core",
                difficulty: slug == "strict-toes-to-bar" ? "Advanced" : "Beginner",
                bodyPart: "Core", imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .core
        intake.minutes = 30
        let drafts = ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries)
        XCTAssertEqual(drafts.count, 1)
        let blocks = drafts.flatMap { $0.workout.resolvedWorkoutBlocks }.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        XCTAssertFalse(blocks.isEmpty)
        XCTAssertTrue(blocks.allSatisfy { $0.durationSeconds == 20 && $0.repetitions == nil })
        XCTAssertFalse(blocks.contains { $0.exerciseID == entries[3].id })
    }

    @MainActor func testChatRunningUsesSharedEvidenceBoundedRecipe() throws {
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .running
        intake.minutes = 45
        let novice = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: []).first)
        XCTAssertEqual(novice.workout.durationMinutes, 15)
        XCTAssertTrue(novice.workout.resolvedWorkoutBlocks.allSatisfy { ($0.targetEffortRPE ?? 0) <= 3 })
        XCTAssertTrue(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(novice.workout, ids: []))
        // Portable native references are permitted, not arbitrary slugs or IDs.
        var invalidWorkout = novice.workout
        var invalidBlocks = try XCTUnwrap(invalidWorkout.workoutBlocks)
        invalidBlocks[0].exerciseSlug = "unreviewed-coach-movement"
        invalidWorkout.workoutBlocks = invalidBlocks
        XCTAssertFalse(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(invalidWorkout, ids: []))
        invalidBlocks[0].exerciseSlug = "walking"
        invalidBlocks[0].exerciseID = UUID()
        invalidWorkout.workoutBlocks = invalidBlocks
        XCTAssertFalse(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(invalidWorkout, ids: []))
        var evidence = ATHLTHUniversalCoachPolicy.AerobicEvidence()
        for _ in 0..<4 { evidence.record(minutes: 30, distanceMeters: 4500) }
        let experienced = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: [],
            aerobicEvidence: [.running: evidence]).first)
        XCTAssertEqual(experienced.workout.durationMinutes, 30)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: experienced.workout.resolvedWorkoutBlocks), 1800)
    }

    @MainActor func testSixtyMinuteEasyRunWithSparseLongHistoryDoesNotCreateTwentyTwoIntervals() throws {
        let entries = ["running", "walking"].map { slug -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: slug.capitalized, instructions: [], primaryMuscles: ["Full Body"],
                secondaryMuscles: [], equipment: ["Bodyweight"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: slug, summary: nil, tips: [],
                category: "cardio", difficulty: nil, bodyPart: "Full Body", imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .running
        intake.place = .outdoors
        intake.minutes = 60
        intake.enduranceGoal = "easy"
        var evidence = ATHLTHUniversalCoachPolicy.AerobicEvidence()
        evidence.record(minutes: 52, distanceMeters: 6700)
        XCTAssertFalse(evidence.hasRegularExposure)
        let draft = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries,
            aerobicEvidence: [.running: evidence]).first)
        let blocks = draft.workout.resolvedWorkoutBlocks
        XCTAssertEqual(blocks.map(\.resolvedPhase), [.warmup, .main, .cooldown])
        XCTAssertEqual(blocks.map(\.durationSeconds), [300, 2640, 180])
        XCTAssertEqual(draft.workout.durationMinutes, 52)
        XCTAssertEqual(blocks[1].exerciseID, entries[0].id)
        XCTAssertTrue(blocks.allSatisfy { $0.exerciseID != nil })
        XCTAssertTrue(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(draft.workout, library: entries))
        XCTAssertTrue(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: [entries[0]],
            aerobicEvidence: [.running: evidence]).isEmpty, "Do not invent a missing library movement")
    }

    func testNewRunnerUsesBoundedIntroductoryRunWalkRatherThanFiller() {
        let blocks = ATHLTHUniversalCoachPolicy.runningRecipe(requested: 60, evidence: nil,
            speedFocus: false, purpose: .easy)
        let main = blocks.filter { $0.resolvedPhase == .main }
        XCTAssertLessThanOrEqual(main.count, 4)
        XCTAssertEqual(blocks.compactMap(\.durationSeconds).reduce(0, +), 900)
        XCTAssertEqual(blocks.first?.resolvedPhase, .warmup)
        XCTAssertEqual(blocks.last?.resolvedPhase, .cooldown)
        XCTAssertTrue(blocks.allSatisfy { $0.exerciseSlug == "running" || $0.exerciseSlug == "walking" })
    }

    func testSharedPatternCoverageUsesDistinctPatternsBeforeDuplicates() {
        let patterns = ["push", "push", "pull", "knee", "hip", "accessory"]
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.balancedIndices(patterns: patterns, count: 4), [0, 2, 3, 4])
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.balancedIndices(patterns: ["pull", "pull"], count: 2), [0, 1])
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.movementPattern(name: "Goblet squat", primaryMuscles: "Quadriceps"), "knee")
    }

    @MainActor func testChatAndStudioCanCreateNativeCircuitWithoutInventingWeights() throws {
        let entries = [("Goblet squat", "Quadriceps"), ("Push up", "Chest"), ("Cable row", "Back")].map { name, muscle -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: name, instructions: [], primaryMuscles: [muscle], secondaryMuscles: [],
                equipment: ["Dumbbell"], imageURL: nil, isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise, source: .athlthCatalog,
                sourceIdentifier: nil, summary: nil, tips: [], category: "Strength", difficulty: "Beginner",
                bodyPart: muscle, imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en sirkeløkt")
        intake.minutes = 20
        XCTAssertEqual(intake.method, .circuit)
        let draft = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).first)
        let blocks = draft.workout.resolvedWorkoutBlocks
        // A timed warm-up can itself be an exercise. Only main exercises are stations.
        let stations = blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        let warmup = try XCTUnwrap(blocks.first { $0.resolvedPhase == .warmup })
        XCTAssertNil(warmup.groupID)
        XCTAssertEqual(stations.count, 3)
        XCTAssertTrue(stations.allSatisfy { $0.groupKind == .circuit && $0.groupRounds == 2 && $0.targetWeightKilograms == nil })
        XCTAssertTrue(ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(draft.workout, library: entries))
        XCTAssertLessThanOrEqual(draft.workout.durationMinutes ?? 99, 20)
        XCTAssertEqual(Set(stations.compactMap(\.exerciseID)), Set(entries.map(\.id)))
        let pauses = blocks.filter { $0.kind == .rest }
        XCTAssertEqual(pauses.count, 1)
        let pause = try XCTUnwrap(pauses.first)
        XCTAssertEqual(pause.durationSeconds, 90)
        XCTAssertEqual(pause.groupID, stations.first?.groupID)
        XCTAssertEqual(pause.groupRounds, 2)

        // Verify the real execution order and the duration, not only the editor.
        let playback = blocks.expandedForExecution()
        let group = playback.filter { $0.executionGroupKind == .circuit }
        XCTAssertEqual(group.map(\.kind), [.exercise, .exercise, .exercise, .rest, .exercise, .exercise, .exercise])
        XCTAssertEqual(group.filter { $0.kind == .exercise }.compactMap(\.exerciseID),
                       stations.compactMap(\.exerciseID) + stations.compactMap(\.exerciseID))
        XCTAssertEqual(group.filter { $0.kind == .rest }.map(\.durationSeconds), [90])
        XCTAssertEqual(group.filter { $0.kind == .rest }.map(\.executionRound), [1])
        XCTAssertEqual(playback.first?.resolvedPhase, .warmup)
        XCTAssertEqual(playback.last?.resolvedPhase, .cooldown)
        XCTAssertEqual(playback.filter { $0.resolvedPhase == .warmup }.map(\.durationSeconds), [180])
        XCTAssertEqual(playback.filter { $0.resolvedPhase == .cooldown }.map(\.durationSeconds), [120])
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks), 720)
        XCTAssertEqual(draft.workout.durationMinutes, 12)

        // Three rounds must include exactly two between-round pauses.
        let threeRound = ATHLTHUniversalCoachPolicy.groupedStrength(stations, method: .circuit,
            rounds: 3, restSeconds: 75)
        let threeRoundPlayback = threeRound.expandedForExecution()
        XCTAssertEqual(threeRoundPlayback.filter { $0.kind == .exercise }.count, 9)
        XCTAssertEqual(threeRoundPlayback.filter { $0.kind == .rest }.map(\.executionRound), [1, 2])
        XCTAssertEqual(threeRoundPlayback.filter { $0.kind == .rest }.map(\.durationSeconds), [75, 75])
        // Studio retains the shared policy's default five-minute warm-up
        // and three-minute cooldown, once per workout rather than per round.
        XCTAssertEqual(threeRoundPlayback.filter { $0.resolvedPhase == .warmup }.map(\.durationSeconds), [300])
        XCTAssertEqual(threeRoundPlayback.filter { $0.resolvedPhase == .cooldown }.map(\.durationSeconds), [180])
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: threeRound), 1125)

        // The same station rule applies to supersets, not conventional strength.
        intake.method = .superset
        let paired = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).first)
        let pairedBlocks = paired.workout.resolvedWorkoutBlocks
        XCTAssertEqual(pairedBlocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }.count, 2)
        let pairedPlayback = pairedBlocks.expandedForExecution().filter { $0.executionGroupKind == .superset }
        XCTAssertEqual(pairedPlayback.map(\.kind), [.exercise, .exercise, .rest, .exercise, .exercise])
        XCTAssertEqual(pairedPlayback.filter { $0.kind == .rest }.map(\.durationSeconds), [75])
        let pairedTimeline = pairedBlocks.expandedForExecution()
        XCTAssertEqual(pairedTimeline.filter { $0.resolvedPhase == .warmup }.map(\.durationSeconds), [180])
        XCTAssertEqual(pairedTimeline.filter { $0.resolvedPhase == .cooldown }.map(\.durationSeconds), [120])
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: pairedBlocks), 595)

        intake.method = .traditional
        let traditional = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).first)
        // One row per exercise, three sets with their own rest.
        let rows = traditional.workout.resolvedWorkoutBlocks.filter {
            $0.kind == .exercise && $0.resolvedPhase == .main
        }
        XCTAssertEqual(rows.map(\.setCount), [3, 3])
        XCTAssertTrue(rows.allSatisfy { ($0.restBetweenSetsSeconds ?? 0) >= 90 })
        intake.method = .emom
        XCTAssertTrue(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).isEmpty)
        intake.method = .amrap
        XCTAssertTrue(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).isEmpty)
    }

    /// Regression: suggestions arrived as loose sets without rest.
    @MainActor func testImprovingAWorkoutAddsCompleteExercisesForMissingMovements() throws {
        let entries = [("Bench press", "Chest"), ("Push up", "Chest"), ("Incline press", "Chest"),
                       ("Cable row", "Back"), ("Goblet squat", "Quadriceps")].map { name, muscle -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: name, instructions: [], primaryMuscles: [muscle], secondaryMuscles: [],
                equipment: ["Dumbbell"], imageURL: nil, isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise, source: .athlthCatalog,
                sourceIdentifier: nil, summary: nil, tips: [], category: "Strength", difficulty: "Beginner",
                bodyPart: muscle, imageStartURL: nil, imagePeakURL: nil)
        }
        let pushUp = entries[1]
        var existing = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: pushUp.canonicalName,
            exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        existing.exerciseID = pushUp.id
        existing.exerciseSnapshot = pushUp.exercise.snapshot
        existing.setCount = 3
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .fullBody
        intake.minutes = 20
        let draft = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries,
            excludedExerciseIDs: [pushUp.id], complementing: [existing]).first)
        let additions = ATHLTHPlannedWorkoutMetrics.coachSupplement(existing: [existing],
            proposed: draft.workout.resolvedWorkoutBlocks, phase: .main)
        XCTAssertEqual(Set(additions.map(\.title)), ["Cable row", "Goblet squat"])
        XCTAssertEqual(additions.map(\.setCount), [3, 3])
        XCTAssertTrue(additions.allSatisfy { ($0.restBetweenSetsSeconds ?? 0) >= 90 })
        let seconds = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: additions))
        XCTAssertLessThanOrEqual(seconds, 1_200)
    }

    @MainActor func testShortTimeDropsExercisesBeforeSetsAndKeepsRequiredOnes() {
        let blocks = ATHLTHUniversalCoachPolicy.uniformStrengthBlocks((1...4).map { number in
            let id = UUID()
            let snapshot = Exercise(id: id, origin: .publicCatalog, ownerID: nil, name: "Movement \(number)",
                instructions: [], primaryMuscles: ["Back"], secondaryMuscles: [], equipment: ["Dumbbell"],
                imageURL: nil, isVisibleOutsideOwnerLibrary: true).snapshot
            return PlannedExercise(id: UUID(), exerciseID: id, embeddedExercise: snapshot, sets: 3, reps: 10,
                targetWeightKilograms: nil, targetRPE: 7, restSeconds: 120, notes: nil)
        })
        let last = blocks.last?.exerciseID
        let fitted = ATHLTHUniversalCoachPolicy.fitCoachStrength(blocks, budgetSeconds: 840,
            shortensRest: true, keeping: Set([last].compactMap { $0 }))
        let work = fitted.filter { $0.kind == .exercise }
        XCTAssertEqual(work.map(\.setCount), [3, 3])
        XCTAssertEqual(work.last?.exerciseID, last)
        XCTAssertEqual(fitted.map(\.kind), [.exercise, .rest, .exercise])
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.fitCoachStrength(blocks, budgetSeconds: 60, shortensRest: true).isEmpty)
    }

    func testSubmittedIntakePersists() throws {
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.submitted = true
        let message = RecoveryCoachMessage(role: .assistant, text: "Form", workoutIntake: intake)
        let restored = try JSONDecoder().decode(RecoveryCoachMessage.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(restored.workoutIntake, intake)
    }
    @MainActor
    func testExplicitRecoveryRequestUsesAuthoredGuidesAndDurationBudget() {
        let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Planlegg en restitusjonsøkt etter løping på 10 minutter")
        XCTAssertEqual(intake.focus, .recovery)
        XCTAssertEqual(intake.recoveryGoal, "post-run")
        XCTAssertEqual(intake.minutes, 10)
        let drafts = ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: [])
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts.first?.workout.durationMinutes, 10)
        XCTAssertTrue(drafts.first?.workout.resolvedWorkoutBlocks.allSatisfy {
            $0.wellnessGuideID != nil && $0.wellnessKind != nil
        } == true)
    }

    @MainActor func testSharedCoachCanGenerateGymShouldersAfterOutdoorDefault() throws {
        let names = ["Dumbbell shoulder press", "Dumbbell lateral raise",
                     "Dumbbell front raise", "Dumbbell reverse fly"]
        let entries = names.map { name -> ExerciseLibraryEntry in
            let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: name, instructions: [], primaryMuscles: ["Shoulders"],
                secondaryMuscles: [], equipment: ["Dumbbell"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: true)
            return ExerciseLibraryEntry(id: exercise.id, exercise: exercise,
                source: .athlthCatalog, sourceIdentifier: nil,
                summary: nil, tips: [], category: "Strength", difficulty: "Beginner",
                bodyPart: "Shoulders", imageStartURL: nil, imagePeakURL: nil)
        }
        var intake = ATHLTHCoachChatWorkoutIntake()
        intake.focus = .fullBody
        intake.muscleGroups = [.shoulders]
        intake.method = .traditional
        intake.forTogether = true
        intake.minutes = 60
        intake.alternatives = 1
        intake.place = .outdoors
        XCTAssertTrue(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).isEmpty)
        XCTAssertTrue(ATHLTHPlannedWorkoutMetrics.coachPlaceAllowed(.gym,
            combined: false, shared: true, hasRoute: false, hasTreadmill: false))
        intake.place = .gym
        let draft = try XCTUnwrap(ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: entries).first)
        let work = draft.workout.resolvedWorkoutBlocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        XCTAssertGreaterThanOrEqual(work.count, 2)
        XCTAssertTrue(work.allSatisfy { $0.targetWeightKilograms == nil })
        XCTAssertTrue(work.allSatisfy { block in entries.contains { $0.id == block.exerciseID } })
        let seconds = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: draft.workout.resolvedWorkoutBlocks))
        XCTAssertLessThanOrEqual(seconds, 3_600)
    }

}
