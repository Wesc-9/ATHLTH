import Foundation

/// The advanced editor lets athletes tune individual sets without switching
/// workout formats. It replaces a compact exercise block with equivalent
/// executable exercise steps and explicit recovery blocks.
enum ATHLTHWorkoutSetExpansion {

    /// Read-only rows use the same execution recipe as the player.
    /// A view cannot invent an extra pause after the final set.
    struct ReadOnlyRow: Identifiable {
        let id: Int
        let block: WorkoutTemplateBlock
        let setNumber: Int?
        let totalSets: Int
    }

    static func readOnlyTimeline(for blocks: [WorkoutTemplateBlock]) -> [ReadOnlyRow] {
        guard !blocks.exceedsExecutionLimit else { return [] }
        let steps = blocks.expandedForExecution()
        let count = steps.filter { $0.kind == .exercise && !$0.isRestOrActiveRecovery }.count
        var number = 0
        return steps.enumerated().map { index, step in
            let isSet = step.kind == .exercise && !step.isRestOrActiveRecovery
            if isSet { number += 1 }
            return ReadOnlyRow(id: index, block: step, setNumber: isSet ? number : nil,
                               totalSets: count)
        }
    }

    /// Maintain one exercise in the recipe, with a target for each set.
    /// Increasing the set count keeps earlier manual adjustments intact.
    static func targets(for block: WorkoutTemplateBlock) -> [ATHLTHStrengthSetTarget] {
        let count = min(max(block.setCount ?? 1, 1), 20)
        let existing = block.individualSetTargets ?? []
        return (0..<count).map { index in
            if existing.indices.contains(index) { return existing[index] }
            return ATHLTHStrengthSetTarget(
                repetitions: block.repetitions,
                weightKilograms: block.targetWeightKilograms
            )
        }
    }

    /// Older "Customize each set" drafts contained a sequence of independent
    /// exercise / between-sets rest blocks. Restore only that explicit pattern;
    /// adjacent exercises without matching rest markers remain independent.
    static func collapsingLegacySets(
        in blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        var result: [WorkoutTemplateBlock] = []
        var cursor = 0
        var changed = false
        while cursor < blocks.count {
            let first = blocks[cursor]
            guard first.kind == .exercise, first.groupID == nil,
                  first.setCount == nil else {
                result.append(first)
                cursor += 1
                continue
            }
            var sets = [first]
            var next = cursor + 1
            var restSeconds: TimeInterval?
            while next + 1 < blocks.count {
                let rest = blocks[next]
                let exercise = blocks[next + 1]
                let expectedRest = rest.kind == .rest &&
                    (rest.title == "Between sets" || rest.title == "Mellom sett")
                guard expectedRest, rest.groupID == nil,
                      exercise.kind == .exercise, exercise.groupID == nil,
                      exercise.setCount == nil,
                      exercise.exerciseSlug == first.exerciseSlug,
                      exercise.exerciseID == first.exerciseID,
                      exercise.title == first.title,
                      exercise.resolvedPhase == first.resolvedPhase,
                      exercise.durationSeconds == first.durationSeconds,
                      exercise.loadNote == first.loadNote,
                      exercise.notes == first.notes,
                      exercise.targetHeartRateZone == first.targetHeartRateZone,
                      exercise.targetEffortRPE == first.targetEffortRPE,
                      exercise.targetResistanceLevel == first.targetResistanceLevel,
                      exercise.exerciseSnapshot == first.exerciseSnapshot,
                      sets.count < 20,
                      let seconds = rest.durationSeconds, seconds > 0,
                      restSeconds == nil || restSeconds == seconds else { break }
                restSeconds = seconds
                sets.append(exercise)
                next += 2
            }
            if sets.count > 1 {
                changed = true
                var parent = first
                parent.setCount = sets.count
                parent.restBetweenSetsSeconds = restSeconds
                parent.individualSetTargets = sets.map {
                    ATHLTHStrengthSetTarget(
                        repetitions: $0.repetitions,
                        weightKilograms: $0.targetWeightKilograms
                    )
                }
                result.append(parent)
                cursor = next
            } else {
                result.append(first)
                cursor += 1
            }
        }
        guard changed else { return blocks }
        return result.enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
        }
    }
    static func separateSets(in block: WorkoutTemplateBlock) -> [WorkoutTemplateBlock] {
        guard block.kind == .exercise,
              block.groupID == nil,
              let count = block.setCount,
              count > 1 else { return [block] }

        let repetitions = min(max(count, 1), 20)
        let recovery = max(block.restBetweenSetsSeconds ?? 0, 0)
        var steps: [WorkoutTemplateBlock] = []
        let individualTargets = targets(for: block)

        for index in 0..<repetitions {
            // Use one independently editable strength step per set.
            var set = WorkoutTemplateBlock(
                sequence: steps.count + 1,
                kind: .exercise,
                title: block.title,
                exerciseSlug: block.exerciseSlug,
                distanceMeters: block.distanceMeters,
                repetitions: individualTargets[index].repetitions,
                durationSeconds: block.durationSeconds,
                targetWeightKilograms: individualTargets[index].weightKilograms,
                loadNote: block.loadNote,
                notes: block.notes,
                phase: block.phase,
                targetPaceSecondsPerKilometer: block.targetPaceSecondsPerKilometer,
                targetHeartRateZone: block.targetHeartRateZone
            )
            set.targetResistanceLevel = block.targetResistanceLevel
            set.exerciseID = block.exerciseID
            set.exerciseSnapshot = block.exerciseSnapshot
            set.targetEffortRPE = block.targetEffortRPE
            set.targetRepsInReserve = block.targetRepsInReserve
            set.targetMovementTempo = block.targetMovementTempo
            set.targetRepetitionsMaximum = block.individualSetTargets?.isEmpty == false
                ? nil : block.targetRepetitionsMaximum
            steps.append(set)

            if index < repetitions - 1 && recovery > 0 {
                steps.append(WorkoutTemplateBlock(
                    sequence: steps.count + 1,
                    kind: .rest,
                    title: ATHLTHLocalization.choose(
                        english: "Between sets", norwegian: "Mellom sett"
                    ),
                    exerciseSlug: nil, distanceMeters: nil,
                    repetitions: nil, durationSeconds: recovery,
                    targetWeightKilograms: nil, loadNote: nil,
                    notes: nil, phase: .recovery
                ))
            }
        }
        return steps
    }
}


/// Free strength is an open *timed* activity, not an exercise with
/// repetitions or set recoveries. All plan/quick/library editors must use
/// the same persisted block and preserve the existing strength engine.
enum ATHLTHFreeStrengthRecipePolicy {
    static let sourceSlug = "athlth-native-free-strength-training"
    static let defaultDurationSeconds: TimeInterval = 45 * 60

    static func isFreeStrength(_ block: WorkoutTemplateBlock) -> Bool {
        block.kind == .exercise &&
            (block.exerciseSlug == sourceSlug ||
             block.exerciseSlug == "free-strength-training")
    }

    /// Portable built-in timer, not an invented exercise identity. Admit only
    /// the canonical, unweighted warm-up shape when the catalog is unavailable.
    static func isPortableCoachWarmup(_ block: WorkoutTemplateBlock) -> Bool {
        block.kind == .exercise && block.exerciseSlug == sourceSlug &&
            block.resolvedPhase == .warmup && block.exerciseID == nil &&
            block.exerciseSnapshot == nil && block.groupID == nil &&
            block.groupKind == nil && block.executionGroupID == nil &&
            block.routeID == nil && block.distanceMeters == nil &&
            block.repetitions == nil && block.targetWeightKilograms == nil && block.targetResistanceLevel == nil &&
            block.individualSetTargets == nil && block.setCount == 1 &&
            block.targetEffortRPE == 2 &&
            (block.restBetweenSetsSeconds ?? 0) == 0 &&
            (block.durationSeconds.map { $0.isFinite && (1...900).contains($0) } ?? false) &&
            ["free strength training", "fri styrketrening"].contains(
                ATHLTHExerciseReferenceResolver.key(block.title))
    }

    static func normalized(_ source: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        guard isFreeStrength(source) else { return source }
        var block = source
        block.setCount = 1
        block.repetitions = nil
        block.individualSetTargets = nil
        // A portable Coach timer explicitly carries zero. Legacy multi-set
        // prescriptions have no between-set rest once reduced to one timer.
        block.restBetweenSetsSeconds = source.resolvedPhase == .warmup &&
            source.setCount == 1 && source.restBetweenSetsSeconds == 0 ? 0 : nil
        block.targetWeightKilograms = nil
        block.targetResistanceLevel = nil
        if block.durationSeconds == nil || (block.durationSeconds ?? 0) <= 0 {
            block.durationSeconds = defaultDurationSeconds
        }
        block.title = ATHLTHLocalization.choose(
            english: "Free strength training", norwegian: "Fri styrketrening"
        )
        return block
    }

    static func make(
        phase: WorkoutPhaseKind = .main,
        exerciseID: UUID? = nil
    ) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 0,
            kind: .exercise,
            title: ATHLTHLocalization.choose(
                english: "Free strength training", norwegian: "Fri styrketrening"
            ),
            exerciseSlug: sourceSlug,
            distanceMeters: nil, repetitions: nil,
            durationSeconds: defaultDurationSeconds,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: phase
        )
        block.setCount = 1
        block.exerciseID = exerciseID
        return block
    }
}
