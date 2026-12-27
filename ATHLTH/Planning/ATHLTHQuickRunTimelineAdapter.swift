import Foundation

/// Executes the same chronological WorkoutTemplateBlock timeline built in
/// Plan -> From Scratch without creating a separate running editor or recorder.
/// Translates Basic goals to the same persisted workout timeline as
/// Advanced. A pace/zone goal remains open-ended until athlete finishes it.
enum ATHLTHBasicRunGoalRecipe {
    static func make(
        id: UUID,
        title: String,
        kind: ATHLTHBasicRunGoalKind,
        distanceKilometers: Int,
        timeMinutes: Int,
        paceSecondsPerKilometer: Int,
        heartRateZone: Int,
        environment: RunEnvironment,
        selectedGoals: Set<ATHLTHBasicRunGoalKind>? = nil
    ) -> PlannedSession {
        // Preserve the original single-goal API used by saved workouts.
        // Multiple simultaneous goals use the same one-step recording engine.
        let goals = selectedGoals?.isEmpty == false ? selectedGoals! : Set([kind])
        var step = WorkoutTemplateBlock(
            sequence: 1, kind: .run,
            title: ATHLTHLocalization.choose(
                english: "Goal-based run", norwegian: "Målstyrt løping"
            ),
            exerciseSlug: nil,
            distanceMeters: goals.contains(.distance)
                ? Double(max(1, distanceKilometers) * 1_000) : nil,
            repetitions: nil,
            durationSeconds: goals.contains(.time)
                ? TimeInterval(max(1, timeMinutes) * 60) : nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil,
            phase: .main
        )
        step.cardioActivity = .running
        if goals.contains(.distance) && goals.contains(.time) {
            step.notes = ATHLTHLocalization.format(
                english: "Target time: %d minutes. Distance ends this phase.",
                norwegian: "Tidsmål: %d minutter. Distanse avslutter denne delen.",
                max(1, timeMinutes)
            )
        }
        if goals.contains(.pace) {
            step.targetPaceSecondsPerKilometer =
                Double(min(max(180, paceSecondsPerKilometer), 900))
        }
        if goals.contains(.heartRateZone) {
            step.targetHeartRateZone = min(max(heartRateZone, 1), 5)
        }
        var result = PlannedSession(
            id: id, title: title.isEmpty ? step.title : title,
            kind: .running, scheduledStart: nil,
            durationMinutes: goals.contains(.time) ? max(1, timeMinutes) : nil,
            targetDistanceKilometers: goals.contains(.distance)
                ? Double(max(1, distanceKilometers)) : nil,
            targetPaceSecondsPerKilometer: step.targetPaceSecondsPerKilometer,
            routeID: nil, exercises: [], notes: nil
        )
        result.workoutBlocks = [step]
        return ATHLTHQuickRunTimelineAdapter.withEnvironment(
            result, environment: environment
        )
    }
}

enum ATHLTHQuickRunTimelineAdapter {
    static func completionMeasure(for block: WorkoutTemplateBlock) -> WatchRunningStepMeasure {
        if let meters = block.distanceMeters, meters.isFinite, meters > 0 { return .distance }
        if let seconds = block.durationSeconds, seconds.isFinite, seconds > 0 { return .time }
        return .open
    }

    static func isFreeStep(_ steps: [WatchRunningWorkoutStep]) -> Bool {
        guard steps.count == 1, let step = steps.first else { return false }
        return step.measure == .open && step.phase == "work" &&
            step.targetPaceMinSecondsPerKilometer == nil && step.targetPaceMaxSecondsPerKilometer == nil &&
            step.targetHeartRateZone == nil && step.targetHeartRatePercentMin == nil &&
            step.targetHeartRatePercentMax == nil && step.intensityText == nil &&
            (step.targetTreadmillInclinePercent ?? 0) == 0 && step.climb == nil
    }

    /// Seed the existing studio with a single course at the athlete's
    /// chosen phase. The route is not a second independent workout.
    static func routeBlock(
        routeID: UUID, title: String, distanceMeters: Double,
        phase: WorkoutPhaseKind
    ) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: title,
            exerciseSlug: nil, distanceMeters: distanceMeters,
            repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: phase
        )
        block.cardioActivity = .running
        block.routeID = routeID
        block.isIndoor = false
        return block
    }

    /// A library exercise is a session-local recipe, not a newly saved
    /// library workout. Keep the full ordered work/recovery group intact.
    static func exerciseWorkout(
        from blocks: [WorkoutTemplateBlock],
        environment: RunEnvironment
    ) -> PlannedSession {
        let main = blocks.filter { $0.kind == .run && !$0.isActiveRecovery }
        let title = main.first?.groupID.flatMap {
            ATHLTHIntervalRecipeEditing.summary(for: $0, in: blocks)?.displayName
        } ?? main.first?.title ?? ATHLTHLocalization.choose(
            english: "Running exercise", norwegian: "Løpeøvelse")
        var workout = PlannedSession(
            id: UUID(), title: title, kind: .running,
            scheduledStart: nil,
            durationMinutes: ATHLTHWorkoutDurationEstimator.minutes(for: blocks),
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        workout.workoutBlocks = blocks
        let resolved: RunEnvironment = blocks.contains { $0.kind == .run && $0.treadmillInclinePercent != nil }
            ? .treadmill : environment == .treadmill ? .indoor : environment
        return withEnvironment(workout, environment: resolved)
    }

    /// A library run is projected only to seed the shared studio; its
    /// source template is never mutated unless the user saves a new one.
    static func editorBlocks(from template: RunningWorkoutTemplate) -> [WorkoutTemplateBlock] {
        var source = PlannedSession(
            id: UUID(), title: template.title, kind: .running,
            scheduledStart: nil, durationMinutes: nil,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: template.routeID, exercises: [], notes: nil
        )
        source.runningWorkout = template
        source.runningWorkouts = [template]
        var blocks = ATHLTHUnifiedWorkout.editorBlocks(from: source)
        if let environment = template.launchRunEnvironment {
            for index in blocks.indices where blocks[index].kind == .run {
                blocks[index].isIndoor = environment != .outdoor
                blocks[index].treadmillInclinePercent = environment == .treadmill
                    ? (blocks[index].treadmillInclinePercent ?? 0) : nil
                if environment != .outdoor { blocks[index].routeID = nil }
                // A legacy projected movement has only a portable reference.
                // Update it with the explicitly selected environment.
                refreshPortableCardioReference(&blocks[index])
            }
        }
        return ATHLTHCardioRecipePolicy.normalized(blocks)
    }

    private static func refreshPortableCardioReference(_ block: inout WorkoutTemplateBlock) {
        guard block.kind == .run, block.routeID == nil,
              block.exerciseID == nil, block.exerciseSnapshot == nil,
              block.exerciseSlug == nil || ATHLTHIntervalCardioExercise.allCases.contains(where: { $0.slug == block.exerciseSlug })
        else { return }
        let treadmill = block.treadmillInclinePercent != nil
        let walking = block.cardioActivity == .walking
        block.exerciseSlug = ATHLTHIntervalCardioExercise(walking: walking, treadmill: treadmill).slug
    }

    static func validationError(for workout: PlannedSession) -> String? {
        let blocks = ATHLTHUniversalWorkoutExecutionRecipe(workout: workout).blocks
        let runs = blocks.filter { $0.kind == .run }
        guard !runs.isEmpty else {
            return ATHLTHLocalization.choose(
                english: "Add a running phase before starting.",
                norwegian: "Legg til en løpedel før du starter."
            )
        }
        // Run/walk intervals are one endurance session, not a hybrid.
        // Preserve every walking, running and recovery step in the original
        // timeline. Strength, cycling and wellness still need their own
        // validated capture route and must never be silently flattened.
        guard blocks.allSatisfy({ $0.kind == .run || $0.kind == .rest }),
              runs.allSatisfy({
                  $0.activityTag != "cycling" &&
                  ($0.cardioActivity == nil ||
                   $0.cardioActivity == .running ||
                   $0.cardioActivity == .walking)
              }),
              runs.contains(where: { $0.cardioActivity != .walking }) else {
            return ATHLTHLocalization.choose(
                english: "A running workout may include walking intervals and recoveries. Other sports need their own workout mode.",
                norwegian: "En løpeøkt kan ha gåintervaller og pauser. Andre treningsformer trenger sin egen treningsmodus."
            )
        }
        guard Set(runs.map { $0.isIndoor == true }).count == 1 else {
            return ATHLTHLocalization.choose(
                english: "Use only outdoor or indoor running phases in one run.",
                norwegian: "Bruk enten ute- eller innendørs løping i én økt."
            )
        }
        guard !blocks.exceedsExecutionLimit else { return [WorkoutTemplateBlock].executionLimitMessage }
        let expanded = blocks.expandedForExecution()
        guard !expanded.isEmpty,
              expanded.allSatisfy({ block in
                  if let distance = block.distanceMeters,
                     (!distance.isFinite || distance <= 0) { return false }
                  if let seconds = block.durationSeconds,
                     (!seconds.isFinite || seconds <= 0) { return false }
                  // WatchRunningStepMeasure.open intentionally requires the
                  // athlete to press Next. Hills, partner recovery and test
                  // phases must not receive invented pause lengths.
                  return true
              }) else {
            return ATHLTHLocalization.choose(
                english: "Check the distance and duration of each phase.",
                norwegian: "Kontroller distanse og varighet for hver deløkt."
            )
        }
        return nil
    }

    static func environment(for workout: PlannedSession) -> RunEnvironment {
        if workout.resolvedWorkoutBlocks.contains(where: { $0.kind == .run && $0.isIndoor == true && $0.treadmillInclinePercent != nil }) { return .treadmill }
        if workout.workoutCategory == "treadmill" { return .treadmill }
        if workout.workoutCategory == "indoor" { return .indoor }
        let runs = ATHLTHUniversalWorkoutExecutionRecipe(workout: workout).blocks.filter { $0.kind == .run }
        guard runs.contains(where: { $0.isIndoor == true }) else { return .outdoor }
        return runs.contains(where: { $0.treadmillInclinePercent != nil })
            ? .treadmill : .indoor
    }

    /// Apply the choice from Workout Details to the full ordered running
    /// recipe before iPhone/Watch transfer. The selected library template
    /// remains unchanged. Outdoor routes/route Ghost cannot follow indoors.
    static func withEnvironment(
        _ workout: PlannedSession,
        environment: RunEnvironment
    ) -> PlannedSession {
        var copy = workout
        var recipe = ATHLTHUniversalWorkoutExecutionRecipe(workout: workout).blocks
        let explicitlyUsesTreadmill = recipe.contains { $0.kind == .run && $0.treadmillInclinePercent != nil }
        for index in recipe.indices where recipe[index].kind == .run {
            recipe[index].isIndoor = environment != .outdoor
            if environment != .treadmill {
                recipe[index].treadmillInclinePercent = nil
            } else if !explicitlyUsesTreadmill {
                // Compatibility for older saved treadmill workouts.
                recipe[index].treadmillInclinePercent = 0
            }
            if environment != .outdoor {
                recipe[index].routeID = nil
            }
            refreshPortableCardioReference(&recipe[index])
        }
        copy.workoutBlocks = ATHLTHCardioRecipePolicy.normalized(recipe)
        switch environment {
        case .outdoor: copy.workoutCategory = "running"
        case .indoor: copy.workoutCategory = "indoor"
        case .treadmill: copy.workoutCategory = "treadmill"
        }
        if environment != .outdoor {
            copy.routeID = nil
            copy.routeAlertConfiguration = nil
            copy.ghostTargetDurationSeconds = nil
            copy.ghostUpdates = nil
        }
        return copy
    }

    static func transfer(
        from workout: PlannedSession,
        title: String,
        routeAlerts: WatchRouteAlertConfiguration,
        autoPauseEnabled: Bool
    ) -> WatchRunningWorkoutTransfer? {
        guard validationError(for: workout) == nil else { return nil }

        let steps = ATHLTHUniversalWorkoutExecutionRecipe(workout: workout).blocks.expandedForExecution().map { block in
            let measure = completionMeasure(for: block)
            let phase: String
            if block.isRestOrActiveRecovery || block.resolvedPhase == .recovery {
                phase = "recovery"
            } else {
                switch block.resolvedPhase {
                case .warmup: phase = "warmup"
                case .main: phase = "work"
                case .recovery: phase = "recovery"
                case .cooldown: phase = "cooldown"
                }
            }
            let pace = block.targetPaceSecondsPerKilometer
            let effort = block.targetEffortRPE.map { "RPE \($0)" }
            let coachText = [block.notes, effort]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: ". ")
            return WatchRunningWorkoutStep(
                id: UUID(),
                title: block.title,
                measure: measure,
                distanceMeters: block.distanceMeters,
                durationSeconds: block.durationSeconds,
                intensityText: effort,
                targetPaceMinSecondsPerKilometer: pace,
                targetPaceMaxSecondsPerKilometer: pace.map { max($0, block.targetPaceMaxSecondsPerKilometer ?? $0) },
                phase: phase,
                targetHeartRateZone: block.targetHeartRateZone,
                targetHeartRatePercentMin: block.targetHeartRatePercentMin,
                targetHeartRatePercentMax: block.targetHeartRatePercentMax,
                targetTreadmillInclinePercent: block.isIndoor == true ? block.treadmillInclinePercent : nil,
                ghostFollowsRecovery: phase == "recovery" && block.kind != .rest,
                ghostSourceSegmentID: block.ghostSegmentID,
                coachBrief: coachText.isEmpty ? nil : coachText,
                recoveryStyle: phase == "recovery" ? (block.kind == .rest ? .passive : .activeJog) : nil,
                manuallyAdvance: block.manuallyAdvance,
                climb: ATHLTHRunningLibraryExerciseAdapter.climbTarget(block)
            )
        }
        var liveSteps = steps
        // An open-ended goal is still a structured work step. Only a
        // genuinely target-free single run may discard its workout identity.
        let openSingle = isFreeStep(liveSteps)
        if openSingle { liveSteps[0].phase = "free" }
        var result = WatchRunningWorkoutTransfer(
            title: title,
            steps: liveSteps,
            sourceWorkoutID: openSingle ? nil : workout.id,
            routeAlerts: routeAlerts,
            autoPauseEnabled: autoPauseEnabled
        )
        // Timed steps advance normally. The shared running engine exposes
        // manual Next independently for every open-ended step.
        result.autoAdvanceTimedSteps = workout.resolvedRunningWorkouts.allSatisfy { $0.autoAdvanceTimedSteps != false }
        // An open warm-up must always expose the manual transition button.
        result.autoStartMainAfterWarmup = !steps.contains {
            $0.phase == "warmup" && $0.measure == .open
        }
        return result
    }
}
