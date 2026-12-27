import Foundation

/// Read-only preview statistics for the advanced workout editor.
/// Never creates recorded distances or changes the saved workout recipe.
enum ATHLTHPlannedWorkoutMetrics {
    /// Select only the requested section. Never remove part of an interval or
    /// strength group to work around an exercise already in the workout.
    static func coachSupplement(
        existing: [WorkoutTemplateBlock], proposed source: [WorkoutTemplateBlock], phase: WorkoutPhaseKind
    ) -> [WorkoutTemplateBlock] {
        // A set and its rest belong together. Merge per-set steps into one
        // exercise first, or the rest between sets would be lost below.
        let proposed = ATHLTHWorkoutSetExpansion.collapsingLegacySets(in: source)
        let existingIDs = Set(existing.compactMap(\.exerciseID))
        let existingNames = Set(existing.filter { $0.kind == .exercise }.map {
            ATHLTHExerciseReferenceResolver.key($0.title)
        })
        func duplicates(_ block: WorkoutTemplateBlock) -> Bool {
            guard block.kind == .exercise else { return false }
            return block.exerciseID.map { existingIDs.contains($0) } == true ||
                existingNames.contains(ATHLTHExerciseReferenceResolver.key(block.title))
        }
        let phases = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(
            for: proposed, visiblePhases: Set(WorkoutPhaseKind.allCases))
        let groups = Set(proposed.indices.compactMap { index -> UUID? in
            phases[index] == phase && !proposed[index].isRestOrActiveRecovery ? proposed[index].groupID : nil
        })
        let rejectedGroups = Set(proposed.filter(duplicates).compactMap(\.groupID))
        let selected = proposed.indices.compactMap { index -> WorkoutTemplateBlock? in
            let block = proposed[index]
            if let group = block.groupID {
                return groups.contains(group) && !rejectedGroups.contains(group) ? block : nil
            }
            guard phases[index] == phase, !duplicates(block) else { return nil }
            // An independent passive break without its preceding movement has
            // no meaning after filtering. Movement-level rests are retained.
            if block.kind == .rest { return nil }
            return block
        }
        guard selected.contains(where: { !$0.isRestOrActiveRecovery &&
            ($0.kind == .exercise || $0.kind == .run || $0.wellnessKind != nil) }) else { return [] }
        return selected
    }

    /// Add one complete phase at a group-safe boundary; retain every original
    /// field (including legacy assessment metadata), apart from sequence.
    static func coachAppending(
        _ additions: [WorkoutTemplateBlock], to original: [WorkoutTemplateBlock], phase: WorkoutPhaseKind
    ) -> [WorkoutTemplateBlock] {
        let inserted = ATHLTHWorkoutPhasePlacement.insertingRecipe(additions, into: original, destination: phase)
        let originals = Dictionary(original.map { ($0.editorDragID, $0) }, uniquingKeysWith: { first, _ in first })
        return inserted.map { block in
            guard var saved = originals[block.editorDragID] else { return block }
            saved.sequence = block.sequence
            return saved
        }
    }

    static func coachPreservesOriginal(_ original: [WorkoutTemplateBlock], in revised: [WorkoutTemplateBlock]) -> Bool {
        let ids = Set(original.map(\.editorDragID))
        let retained = revised.filter { ids.contains($0.editorDragID) }
        guard retained.map(\.editorDragID) == original.map(\.editorDragID), revised.count > original.count else { return false }
        return zip(original, retained).allSatisfy { pair in
            var copy = pair.1
            copy.sequence = pair.0.sequence
            return copy == pair.0
        }
    }

    /// Count only authored strength movements, never cardio, wellness,
    /// recovery, free strength placeholders, or expanded sets/rounds.
    static func strengthExerciseCount(for blocks: [WorkoutTemplateBlock]) -> Int {
        blocks.filter { block in
            guard block.kind == .exercise,
                  !block.isRestOrActiveRecovery,
                  block.wellnessKind == nil,
                  !ATHLTHFreeStrengthRecipePolicy.isFreeStrength(block) else { return false }
            let normalized = ATHLTHRunningLibraryExerciseAdapter.adapt(block)
            return ATHLTHWorkoutSportMode.forBlock(normalized) == .strength
        }.count
    }

    /// Count authored movement rows, not execution-expanded sets or
    /// interval repetitions. Stationary and active pauses are not exercises.
    static func authoredMovementCount(for blocks: [WorkoutTemplateBlock]) -> Int {
        // Every effort of one interval with the same movement is one exercise,
        // exactly like the single row the athlete sees.
        var countedIntervals: [UUID: Set<ATHLTHIntervalCardioExercise>] = [:]
        return blocks.filter { block in
            guard !block.isRestOrActiveRecovery else { return false }
            if block.kind == .run {
                guard block.groupKind == .intervals, let group = block.groupID else { return true }
                return countedIntervals[group, default: []]
                    .insert(ATHLTHIntervalCardioExercise(block: block)).inserted
            }
            if block.kind == .exercise {
                return !ATHLTHFreeStrengthRecipePolicy.isFreeStrength(block)
            }
            return block.kind == .note &&
                (block.wellnessKind != nil || block.activityTag == "cycling")
        }.count
    }

    enum RunningLocation: Equatable {
        case outdoor, indoor, treadmill, mixed
    }

    /// Coach selects equipment/location before generation. For a shared
    /// recipe, the venue is committed only after accepting the preview.
    /// Existing outdoor routes and explicit treadmill steps are hard
    /// constraints, unlike an empty editor's default venue.
    static func coachPlaceAllowed(
        _ place: ATHLTHCoachChatPlanIntake.Place,
        combined: Bool,
        shared: Bool,
        hasRoute: Bool,
        hasTreadmill: Bool
    ) -> Bool {
        if combined && place != .gym { return false }
        if shared && hasRoute { return place == .outdoors }
        if shared && hasTreadmill { return place == .gym }
        return place != .seasonal
    }

    static func coachEnvironment(
        place: ATHLTHCoachChatPlanIntake.Place,
        current: RunEnvironment
    ) -> RunEnvironment {
        if place == .outdoors { return .outdoor }
        if place == .gym && current == .treadmill { return .treadmill }
        return .indoor
    }

    /// New exercise selections use their activity-specific default rather
    /// than the venue of the preceding step. Saved explicit choices remain
    /// unchanged, and route/treadmill requirements always win.
    static func newExerciseEnvironment(_ block: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        guard block.kind == .run || block.kind == .exercise else { return block }
        if block.kind == .run && block.routeID != nil {
            return ATHLTHPlannedRunStepEditor.applyingIndoor(false, to: block)
        }
        if ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) {
            return ATHLTHPlannedRunStepEditor.applyingIndoor(true, to: block)
        }
        guard block.isIndoor == nil else { return block }
        return ATHLTHPlannedRunStepEditor.applyingIndoor(block.kind == .exercise, to: block)
    }

    /// The shared venue is only a default for blocks without a chosen setting.
    /// A route remains outside and a treadmill remains inside even if the
    /// next activity takes place somewhere else.
    static func sharedEnvironmentBlock(_ block: WorkoutTemplateBlock, environment: RunEnvironment) -> WorkoutTemplateBlock {
        guard block.kind == .run || block.kind == .exercise else { return block }
        if block.kind == .run && block.routeID != nil {
            return ATHLTHPlannedRunStepEditor.applyingIndoor(false, to: block)
        }
        if ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) {
            return ATHLTHPlannedRunStepEditor.applyingIndoor(true, to: block)
        }
        guard block.isIndoor == nil else { return block }
        if block.kind == .run && environment == .treadmill {
            return ATHLTHWorkoutRunEnvironmentSync.applying(.treadmill, to: block)
        }
        return ATHLTHPlannedRunStepEditor.applyingIndoor(environment != .outdoor, to: block)
    }

    /// A change for the whole workout reaches every step except those the
    /// athlete has set individually. Routes stay outside, treadmills inside.
    static func applyingWorkoutEnvironment(
        _ environment: RunEnvironment,
        to blocks: [WorkoutTemplateBlock],
        keeping manualStepIDs: Set<UUID>
    ) -> [WorkoutTemplateBlock] {
        blocks.map { block in
            guard block.kind == .run || block.kind == .exercise,
                  !manualStepIDs.contains(block.editorDragID) else { return block }
            return ATHLTHPlannedRunStepEditor.applyingIndoor(environment != .outdoor, to: block)
        }
    }

    /// One editor admission rule for individual steps and imported recipes.
    static func editorEnvironmentBlock(
        _ block: WorkoutTemplateBlock,
        environment: RunEnvironment,
        shared: Bool,
        inheritsCardioDefault: Bool
    ) -> WorkoutTemplateBlock {
        if block.kind == .run, block.routeID != nil {
            return ATHLTHPlannedRunStepEditor.applyingIndoor(false, to: block)
        }
        if shared { return sharedEnvironmentBlock(block, environment: environment) }
        guard block.kind == .run else { return block }
        if ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) {
            return ATHLTHPlannedRunStepEditor.applyingIndoor(true, to: block)
        }
        guard inheritsCardioDefault else { return block }
        return ATHLTHPlannedRunStepEditor.inheritingIndoor(environment != .outdoor, to: block)
    }

    static func runningLocation(for blocks: [WorkoutTemplateBlock], sharedEnvironment: RunEnvironment? = nil) -> RunningLocation? {
        let runs = blocks.filter { $0.kind == .run && !$0.isActiveRecovery }
        func treadmill(_ block: WorkoutTemplateBlock) -> Bool {
            block.routeID == nil && (ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) ||
                (block.isIndoor == true && block.treadmillInclinePercent != nil))
        }
        if let sharedEnvironment {
            let location = workoutLocation(for: blocks, defaultIndoor: sharedEnvironment != .outdoor)
            let movements = blocks.filter { ($0.kind == .run || $0.kind == .exercise) && !$0.isRestOrActiveRecovery }
            if !movements.isEmpty && movements.allSatisfy({ $0.kind == .run && treadmill($0) }) { return .treadmill }
            if movements.isEmpty && sharedEnvironment == .treadmill { return .treadmill }
            return location
        }
        guard !runs.isEmpty else { return nil }
        if runs.allSatisfy({ treadmill($0) }) { return .treadmill }
        if runs.allSatisfy({ $0.routeID == nil && (treadmill($0) || $0.isIndoor == true) }) { return .indoor }
        if runs.allSatisfy({ $0.routeID != nil || (!treadmill($0) && $0.isIndoor != true) }) { return .outdoor }
        return .mixed
    }

    /// Overview setting is derived from all exercise settings, not just runs.
    static func workoutLocation(for blocks: [WorkoutTemplateBlock], defaultIndoor: Bool) -> RunningLocation {
        let exercises = blocks.filter { ($0.kind == .run || $0.kind == .exercise) && !$0.isRestOrActiveRecovery }
        let indoor = exercises.map { block in
            block.routeID == nil && (ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) || (block.isIndoor ?? defaultIndoor))
        }
        if indoor.isEmpty { return defaultIndoor ? .indoor : .outdoor }
        if indoor.allSatisfy({ $0 }) { return .indoor }
        if indoor.allSatisfy({ !$0 }) { return .outdoor }
        return .mixed
    }

    /// Legacy session flag remains compatible with route/ghost consumers:
    /// true means every authored movement is inside, never a mixed recipe.
    static func sharedIndoorFlag(for blocks: [WorkoutTemplateBlock], defaultIndoor: Bool) -> Bool {
        workoutLocation(for: blocks, defaultIndoor: defaultIndoor) == .indoor
    }

    static func sharedLocationTitle(for blocks: [WorkoutTemplateBlock], defaultIndoor: Bool?) -> String {
        if blocks.isEmpty && defaultIndoor == nil {
            return ATHLTHLocalization.choose(english: "Not specified", norwegian: "Ikke oppgitt")
        }
        switch workoutLocation(for: blocks, defaultIndoor: defaultIndoor ?? false) {
        case .indoor, .treadmill: return ATHLTHLocalization.choose(english: "Indoors", norwegian: "Innendørs")
        case .outdoor: return ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Utendørs")
        case .mixed: return ATHLTHLocalization.choose(english: "Indoor + outdoor", norwegian: "Inne og ute")
        }
    }

    /// Time-based distances require a real target pace. Unknown run targets
    /// invalidate the total rather than displaying an incomplete distance.
    /// An untargeted rest is stationary; a paced recovery can add distance.
    static func estimatedDistanceKilometers(
        for blocks: [WorkoutTemplateBlock]
    ) -> Double? {
        guard !blocks.isEmpty else { return nil }
        let steps = blocks.expandedForExecution()
        guard steps.count < 1_000 || !blocks.exceedsExecutionLimit else { return nil }
        var totalMeters = 0.0
        var hasMovement = false

        for step in steps where step.kind == .run || step.kind == .rest {
            if let meters = step.distanceMeters {
                guard meters.isFinite, meters > 0 else { return nil }
                totalMeters += meters
                hasMovement = true
            } else if let seconds = step.durationSeconds,
                      let pace = step.targetPaceSecondsPerKilometer {
                guard seconds.isFinite, seconds > 0,
                      pace.isFinite, pace > 0 else { return nil }
                totalMeters += seconds * 1_000 / pace
                hasMovement = true
            } else if step.kind == .run {
                // Time without target speed, or an open-ended run.
                return nil
            } else if step.activityTag == "active_recovery" {
                // Never silently count an explicitly active recovery as still.
                return nil
            }
            guard totalMeters.isFinite else { return nil }
        }
        return hasMovement && totalMeters > 0 ? totalMeters / 1_000 : nil
    }

    /// UI-only preview of the running/walking distance. In contrast to the
    /// strict target estimate above, fixed-time cardio steps may use a clearly
    /// marked illustrative pace when the athlete hasn't chosen a speed.
    /// Nothing here is written to Health, to the saved recipe, or to an
    /// actual workout result.
    struct DistancePreview: Equatable {
        let kilometers: Double
        let usesAssumedPace: Bool
        let usesEstimatedDistance: Bool
        var isPartial: Bool = false
    }

    /// Zoned's Z6 is mapped to the ATHLTH five-zone system. A source range
    /// such as Z1–Z2 must survive even if targetHeartRateZone is nil.
    static func plannedHeartRateZoneRange(
        for blocks: [WorkoutTemplateBlock]
    ) -> ClosedRange<Int>? {
        var low = 6
        var high = 0
        for block in blocks {
            if let zone = block.targetHeartRateZone, (1...5).contains(zone) {
                low = min(low, zone)
                high = max(high, zone)
            }
            if let source = block.sourceIntensityZoneLabel {
                let values = source.split(whereSeparator: { !$0.isNumber })
                    .compactMap { Int($0) }
                if !values.isEmpty && values.allSatisfy({ (1...6).contains($0) }) {
                    for value in values {
                        low = min(low, min(value, 5))
                        high = max(high, min(value, 5))
                    }
                }
            }
            if let lower = block.targetHeartRatePercentMin,
               let upper = block.targetHeartRatePercentMax,
               lower.isFinite, upper.isFinite,
               lower >= 50, upper <= 100, upper >= lower {
                let start = min(5, max(1, Int(floor((lower - 50) / 10)) + 1))
                let end = min(5, max(1, Int(ceil((upper - 50) / 10))))
                low = min(low, start)
                high = max(high, end)
            }
        }
        return high > 0 && low <= high ? low...high : nil
    }

    struct OverviewZone: Equatable {
        let range: ClosedRange<Int>
        /// True when part of the workout has no authored heart-rate target.
        let isEstimated: Bool
    }

    /// One zone span for the whole workout. Run targets alone do not describe
    /// a workout that also has strength, which normally sits around zone 2–3.
    /// The strength part is marked as an estimate and never becomes a target;
    /// a workout without any authored zone still shows none.
    static func overviewHeartRateZone(for blocks: [WorkoutTemplateBlock]) -> OverviewZone? {
        let active = blocks.filter { !$0.isRestOrActiveRecovery }
        guard let authored = plannedHeartRateZoneRange(for: active) else { return nil }
        let hasUntargetedStrength = active.contains {
            $0.kind == .exercise && plannedHeartRateZoneRange(for: [$0]) == nil &&
                ATHLTHWorkoutSportMode.forBlock(ATHLTHRunningLibraryExerciseAdapter.adapt($0)) == .strength
        }
        guard hasUntargetedStrength else {
            return OverviewZone(range: authored, isEstimated: false)
        }
        return OverviewZone(
            range: min(authored.lowerBound, 2)...max(authored.upperBound, 3),
            isEstimated: true
        )
    }

    /// Conservative pace assumptions, only for planning previews. They are
    /// never prescribed to the athlete. A 3-minute hard test is not assumed
    /// to be run at the same speed as a recovery walk.
    static func fallbackPaceSecondsPerKilometer(
        for step: WorkoutTemplateBlock,
        defaultActivity: WorkoutCardioActivity = .running
    ) -> Double {
        if step.isActiveRecovery {
            return ATHLTHRunningPlanningEstimate.assumedRecoveryPace(for: step.cardioActivity ?? .walking)
        }
        if (step.cardioActivity ?? defaultActivity) == .walking {
            return 720
        }
        let title = step.title.lowercased()
        if title.contains("gå, deretter") || title.contains("walking then") ||
            title.contains("walk then") || title.contains("walk 3min") {
            return 600
        }
        if let range = plannedHeartRateZoneRange(for: [step]) {
            switch range.lowerBound {
            case 1: return range.upperBound > 1 ? 420 : 450
            case 2: return 390
            case 3: return 345
            case 4: return 300
            default: return 270
            }
        }
        return 360
    }

    static func overviewDistance(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> DistancePreview? {
        previewDistance(for: blocks, defaultActivity: defaultActivity, allowPartial: true)
    }

    static func previewDistance(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running,
        allowPartial: Bool = false
    ) -> DistancePreview? {
        guard !blocks.isEmpty else { return nil }
        let steps = blocks.expandedForExecution()
        guard !steps.isEmpty, steps.count < 1_000 || !blocks.exceedsExecutionLimit else { return nil }
        var totalMeters = 0.0
        var assumed = false
        var estimatedDistance = false
        var partial = false
        var hasMovement = false

        for step in steps {
            if step.kind == .note && step.activityTag == "cycling" {
                // Only an explicitly partial overview may omit cycling.
                if allowPartial { partial = true; continue }
                return nil
            }
            let active = step.kind == .run ||
                (step.kind == .rest &&
                 (step.targetPaceSecondsPerKilometer != nil ||
                  step.activityTag == "active_recovery"))
            guard active else { continue }

            if let prescribed = step.targetPaceSecondsPerKilometer,
               (!prescribed.isFinite || !(120...3_600).contains(prescribed)) {
                return nil
            }

            if let meters = step.distanceMeters {
                // Explicit distances are known; don't invent a pace merely
                // because the athlete hasn't selected a tempo target.
                guard meters.isFinite, meters > 0 else { return nil }
                if let seconds = step.durationSeconds {
                    guard seconds.isFinite, seconds > 0 else { return nil }
                }
                totalMeters += meters
                hasMovement = true
            } else if let seconds = step.durationSeconds {
                guard seconds.isFinite, seconds > 0 else { return nil }
                let pace: Double
                if let prescribed = step.targetPaceSecondsPerKilometer {
                    pace = prescribed
                } else {
                    // Internal estimate only; never expose this as a
                    // user-selected target pace or measured result.
                    assumed = true
                    pace = fallbackPaceSecondsPerKilometer(
                        for: step, defaultActivity: defaultActivity
                    )
                }
                totalMeters += seconds * 1_000 / pace
                estimatedDistance = true
                hasMovement = true
            } else {
                // Do not invent a distance for an open-ended activity.
                if allowPartial { partial = true; continue }
                return nil
            }
            guard totalMeters.isFinite, totalMeters > 0 else { return nil }
        }

        guard hasMovement else { return nil }
        return DistancePreview(
            kilometers: totalMeters / 1_000,
            usesAssumedPace: assumed,
            usesEstimatedDistance: estimatedDistance,
            isPartial: partial
        )
    }

    /// Compact library metadata, using exactly the same execution expansion
    /// and pace assumptions as the overview. No history or network lookup.
    /// Open-ended workouts deliberately show an unknown distance.
    static func libraryDistanceLabel(category: String, blocks: [WorkoutTemplateBlock],
                                     explicitKilometers: Double? = nil) -> String? {
        guard category == "running" || category == "walking" else { return nil }
        let activity: WorkoutCardioActivity = category == "walking" ? .walking : .running
        let preview = previewDistance(for: blocks, defaultActivity: activity)
        let kilometers: Double
        let approximate: Bool
        if let preview {
            kilometers = preview.kilometers
            approximate = preview.usesEstimatedDistance || preview.usesAssumedPace
        } else if let explicitKilometers, explicitKilometers.isFinite, explicitKilometers > 0 {
            kilometers = explicitKilometers
            approximate = false
        } else {
            return "– km"
        }
        let formatted = kilometers.formatted(.number.precision(.fractionLength(0...1)))
        return (approximate ? "~" : "") + formatted + " km"
    }

    /// Show one pace/speed only if every running segment has the same target.
    /// Mixed-effort intervals should never be labeled with a misleading pace.
    static func commonPaceSecondsPerKilometer(
        for blocks: [WorkoutTemplateBlock]
    ) -> Double? {
        let runs = blocks.filter { $0.kind == .run && !$0.isActiveRecovery }
        guard !runs.isEmpty,
              let pace = runs.first?.targetPaceSecondsPerKilometer,
              pace.isFinite, pace > 0,
              runs.allSatisfy({
                  guard let other = $0.targetPaceSecondsPerKilometer else {
                      return false
                  }
                  return other.isFinite && other > 0 && abs(other - pace) < 0.5
              }) else { return nil }
        return pace
    }

    static func hasVariablePace(for blocks: [WorkoutTemplateBlock]) -> Bool {
        let targets = blocks.filter { $0.kind == .run && !$0.isActiveRecovery }
            .compactMap(\.targetPaceSecondsPerKilometer)
            .filter { $0.isFinite && $0 > 0 }
        guard let first = targets.first else { return false }
        return targets.contains { abs($0 - first) >= 0.5 }
    }

    /// Zero is the default treadmill setting, not useful overview metadata.
    /// Keep actual nonzero targets in the summary; never infer route gradients.
    static func overviewInclineRange(for blocks: [WorkoutTemplateBlock]) -> ClosedRange<Double>? {
        // Uphill exercises count as much as the treadmill's incline.
        let slopes = blocks.filter { $0.kind == .run }.compactMap { block in
            block.treadmillInclinePercent ??
                (ATHLTHRunningLibraryExerciseAdapter.isHill(block) ? block.targetGradientPercent : nil)
        }.filter { $0.isFinite && $0 >= 0 }
        guard let minimum = slopes.min(), let maximum = slopes.max(), maximum > 0 else { return nil }
        return minimum...maximum
    }

    static func treadmillInclineRange(
        for blocks: [WorkoutTemplateBlock]
    ) -> ClosedRange<Double>? {
        let slopes = blocks.filter { $0.kind == .run }
            .compactMap(\.treadmillInclinePercent)
            .filter { $0.isFinite && $0 >= 0 }
        guard let minimum = slopes.min(), let maximum = slopes.max() else {
            return nil
        }
        return minimum...maximum
    }
}


/// Shared compact day/summary presentation; all values are planned targets.
enum ATHLTHPlanWorkoutRowMetrics {
    static func text(for workout: ATHLTHPlanStructuredWorkoutBlueprint) -> String {
        let profile = ATHLTHUnifiedActivityProfile(blocks: workout.blocks, fallbackKind: workout.kind)
        var parts = [profile.displayTitle, "\(workout.durationMinutes) min"]
        let strength = ATHLTHPlannedWorkoutMetrics.strengthExerciseCount(for: workout.blocks)
        if strength > 0 {
            parts.append(ATHLTHLocalization.choose(english: "\(strength) exercises", norwegian: "\(strength) øvelser"))
        }
        if let distance = ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: workout.blocks) {
            parts.append(distance.formatted(.number.precision(.fractionLength(0...2))) + " km")
        } else if strength == 0 && !["running", "walking", "treadmill", "cycling"].contains(profile.category) {
            let movements = ATHLTHPlannedWorkoutMetrics.authoredMovementCount(for: workout.blocks)
            if movements > 0 {
                parts.append(ATHLTHLocalization.choose(english: "\(movements) exercises", norwegian: "\(movements) øvelser"))
            }
        }
        let active = workout.blocks.filter { !$0.isRestOrActiveRecovery }
        let rpes = active.compactMap(\.targetEffortRPE).filter { (1...10).contains($0) }
        let zones = active.compactMap(\.targetHeartRateZone).filter { (1...5).contains($0) }
        if let low = rpes.min(), let high = rpes.max() {
            parts.append(low == high ? "RPE \(low)" : "RPE \(low)–\(high)")
        } else if let low = zones.min(), let high = zones.max() {
            parts.append(low == high ? "Z\(low)" : "Z\(low)–Z\(high)")
        }
        return parts.joined(separator: " · ")
    }
}
