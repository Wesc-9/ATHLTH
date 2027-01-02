import Foundation

/// Safe bridge from the unified planner to the existing one-session hybrid
/// strength recorder. Each part is appended to ONE parent StrengthWorkoutLog;
/// parts are not separate HealthKit workouts. GPS/distance-only runs are
/// intentionally unsupported until a single HealthKit capture coordinator
/// can cover outdoor and strength metrics reliably.
enum ATHLTHHybridWorkoutLaunchPlan {
    /// An explicitly chosen treadmill duration, not an invented GPS target.
    static func quickTreadmillPart(minutes: Int) -> PlannedSession? {
        guard (1...120).contains(minutes) else { return nil }
        let title = ATHLTHLocalization.choose(english: "Treadmill running", norwegian: "Løping på mølle")
        var part = PlannedSession(id: UUID(), title: title, kind: .running,
            scheduledStart: nil, durationMinutes: minutes,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil)
        part.workoutCategory = "treadmill"
        part.workoutBlocks = [WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: title, exerciseSlug: nil,
            distanceMeters: nil, repetitions: nil, durationSeconds: Double(minutes * 60),
            targetWeightKilograms: nil, loadNote: nil, notes: nil,
            phase: .main, isIndoor: true)]
        return part
    }

    static func isCandidate(_ workout: PlannedSession) -> Bool {
        let projected = ATHLTHTripWarmup.withoutJourneys(
            ATHLTHUnifiedWorkout.editorBlocks(from: workout)
        )
        return projected.contains(where: { $0.kind == .run }) &&
            projected.contains(where: { $0.kind == .exercise })
    }

    /// Only explicitly outdoor timed running blocks qualify for one
    /// Watch-owned cross-training + GPS recording. No guess from a
    /// session title, a saved route, or a treadmill pace target.
    static func isOutdoorTimedHybrid(_ workout: PlannedSession) -> Bool {
        let runBlocks = workout.resolvedWorkoutBlocks.filter { $0.kind == .run }
        return workout.workoutCategory != "treadmill" &&
            !runBlocks.isEmpty &&
            runBlocks.allSatisfy { $0.isIndoor == false }
    }

    static func parts(
        for workout: PlannedSession,
        allowOutdoorGPS: Bool = false
    ) -> [PlannedSession]? {
        guard isCandidate(workout),
              workout.routeID == nil,
              workout.resolvedRunningWorkouts.allSatisfy({ $0.routeID == nil }),
              !workout.resolvedWorkoutBlocks.exceedsExecutionLimit,
              ATHLTHTripWarmup.withoutJourneys(workout.resolvedWorkoutBlocks)
                .allSatisfy({ $0.routeID == nil })
        else { return nil }

        // No silent outdoor->treadmill conversion: a clear treadmill marker
        // is required before the user can start a mixed live recording.
        let sourceBlocks = ATHLTHTripWarmup.withoutJourneys(workout.resolvedWorkoutBlocks)
        let explicitlyIndoor = workout.workoutCategory == "treadmill" ||
            (workout.workoutCategory != "running" &&
             sourceBlocks.filter({ $0.kind == .run })
                 .allSatisfy({ $0.isIndoor == true }) &&
             sourceBlocks.contains(where: { $0.kind == .run }))
        let outdoorGPS = allowOutdoorGPS && isOutdoorTimedHybrid(workout)
        guard explicitlyIndoor || outdoorGPS else { return nil }

        let result: [PlannedSession]
        if !sourceBlocks.isEmpty {
            // Advanced blocks already describe the exact ordering.
            // Keep contiguous movement types as one component, retaining
            // recovery with the preceding motor.
            guard !sourceBlocks.contains(where: { $0.kind == .note }) else {
                return nil
            }
            var groups: [[WorkoutTemplateBlock]] = []
            var mode: WorkoutTemplateBlockKind?
            for block in sourceBlocks {
                let nextMode: WorkoutTemplateBlockKind =
                    block.kind == .rest ? (mode ?? .rest) : block.kind
                if !groups.isEmpty && nextMode == mode {
                    groups[groups.count - 1].append(block)
                } else {
                    groups.append([block])
                    mode = nextMode
                }
            }
            // A leading standalone pause cannot be represented faithfully.
            guard groups.allSatisfy({
                $0.contains(where: { $0.kind == .run || $0.kind == .exercise })
            }) else { return nil }
            // A format cannot straddle two different recorders. Otherwise
            // both components could expand the same group independently.
            var seenGroups = Set<UUID>()
            for group in groups {
                let ids = Set(group.compactMap(\.groupID))
                guard seenGroups.isDisjoint(with: ids) else { return nil }
                seenGroups.formUnion(ids)
            }
            result = groups.map { group in
                var part = stripped(workout)
                part.workoutBlocks = group
                part.kind = group.contains(where: { $0.kind == .run })
                    ? .running : .strength
                return part
            }
        } else {
            // Legacy planner stores interval templates and PlannedExercise
            // independently. Project them into the same canonical phase order
            // without replacing per-set data with derived snapshots.
            // Project the running template separately. When strength and
            // running are projected together, between-set strength rests
            // share the .rest/.recovery representation and must NOT become
            // extra treadmill intervals. The strength phase keeps its own
            // rest metadata through PlannedExercise.
            var runningOnly = workout
            runningOnly.exercises = []
            let projected = ATHLTHUnifiedWorkout.editorBlocks(from: runningOnly)
            var parts: [PlannedSession] = []
            let runSections = ATHLTHWorkoutTimelinePresentation.sections(for: projected)
            for phase: WorkoutPhaseKind in [.warmup, .main, .recovery, .cooldown] {
                let phaseExercises = workout.exercises.filter { exercise in
                    (exercise.workoutPhase ??
                        (exercise.isWarmUpExercise ? .warmup : .main)) == phase
                }
                let runBlocks = runSections.filter { $0.phase == phase }
                    .flatMap(\.blocks)
                    .filter { $0.kind == .run || $0.kind == .rest }

                // Warm-up strength before run warm-up; main/cooldown run
                // before supplementary strength in the same phase.
                if phase == .warmup && !phaseExercises.isEmpty {
                    parts.append(strengthPart(workout, exercises: phaseExercises))
                }
                if !runBlocks.isEmpty {
                    var part = stripped(workout)
                    part.kind = .running
                    part.workoutBlocks = runBlocks
                    parts.append(part)
                }
                if phase != .warmup && !phaseExercises.isEmpty {
                    parts.append(strengthPart(workout, exercises: phaseExercises))
                }
            }
            result = parts
        }

        guard !result.isEmpty,
              result.contains(where: { $0.kind == .running }),
              result.contains(where: { $0.kind == .strength })
        else { return nil }

        // Validate the same expanded steps that will be added to the live
        // recording, before any recording owner is allocated.
        for part in result where part.kind == .running {
            guard let blocks = part.workoutBlocks,
                  validatedCardioSteps(blocks, outdoorGPS: outdoorGPS) != nil
            else { return nil }
        }
        return result
    }

    /// One preflight for planned hybrids and live appends. Compact interval
    /// rounds must be materialized exactly once, including between-round
    /// recoveries; never count an indoor distance goal as timed treadmill work.
    static func validatedCardioSteps(
        _ source: [WorkoutTemplateBlock], outdoorGPS: Bool
    ) -> [WorkoutTemplateBlock]? {
        guard !source.isEmpty, !source.exceedsExecutionLimit,
              source.allSatisfy({ ($0.kind == .run || $0.kind == .rest) && $0.routeID == nil })
        else { return nil }
        let steps = source.expandedForExecution()
        guard steps.contains(where: { $0.kind == .run }),
              steps.allSatisfy({ block in
                  (block.kind != .run || (outdoorGPS
                      ? block.isIndoor == false : block.isIndoor != false)) &&
                  (
                      (block.distanceMeters == nil &&
                       block.durationSeconds.map {
                           $0.isFinite && (15...7_200).contains($0)
                       } == true) ||
                      (outdoorGPS && block.kind == .run &&
                       block.durationSeconds == nil &&
                       block.distanceMeters.map {
                           $0.isFinite && (100...50_000).contains($0)
                       } == true)
                  )
              })
        else { return nil }
        return steps
    }

    private static func stripped(_ workout: PlannedSession) -> PlannedSession {
        var part = workout
        part.exercises = []
        part.runningWorkout = nil
        part.runningWorkouts = nil
        part.workoutBlocks = nil
        part.routeID = nil
        part.targetDistanceKilometers = nil
        part.targetPaceSecondsPerKilometer = nil
        return part
    }

    private static func strengthPart(
        _ workout: PlannedSession,
        exercises: [PlannedExercise]
    ) -> PlannedSession {
        var part = stripped(workout)
        part.kind = .strength
        part.exercises = exercises
        return part
    }
}
