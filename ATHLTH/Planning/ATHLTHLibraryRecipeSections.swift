import Foundation

/// A library workout decides which section its first and last part belong to.
/// Personal targets, older saved copies and imports may change the numbers,
/// but the easy run after the intervals stays the cool-down.
enum ATHLTHLibraryRecipeSections {
    @MainActor static func source(for workout: PlannedSession) -> RunningWorkoutTemplate? {
        let ids = [
            workout.workoutTemplateID,
            workout.runningWorkout?.sharedSourceWorkoutID,
            workout.runningWorkout?.id
        ].compactMap { $0 }
        guard !ids.isEmpty else { return nil }
        return RunningWorkoutLibraryStore.builtInTemplates.first { ids.contains($0.id) }
    }

    /// A personal copy of a library workout, before it becomes steps.
    static func restoring(
        _ copy: RunningWorkoutTemplate, from source: RunningWorkoutTemplate
    ) -> RunningWorkoutTemplate {
        var result = copy
        guard result.blocks.count > 1 else { return copy }
        func isSingleMainRun(_ block: RunningWorkoutBlock) -> Bool {
            block.repetitions <= 1 && (block.kind == .work || block.kind == .steady)
        }
        if source.blocks.last?.kind == .cooldown,
           !result.blocks.contains(where: { $0.kind == .cooldown }),
           let last = result.blocks.indices.last, isSingleMainRun(result.blocks[last]) {
            result.blocks[last].kind = .cooldown
        }
        if source.blocks.first?.kind == .warmup,
           !result.blocks.contains(where: { $0.kind == .warmup }),
           isSingleMainRun(result.blocks[0]) {
            result.blocks[0].kind = .warmup
        }
        return result
    }

    /// The same rule for a finished list of steps.
    static func restoring(
        _ steps: [WorkoutTemplateBlock], from source: RunningWorkoutTemplate?
    ) -> [WorkoutTemplateBlock] {
        guard steps.count > 2,
              steps.contains(where: { $0.groupKind == .intervals || $0.isRestOrActiveRecovery })
        else { return steps }
        var result = steps
        func isLooseRun(_ step: WorkoutTemplateBlock) -> Bool {
            step.kind == .run && step.groupID == nil && !step.isRestOrActiveRecovery &&
                step.resolvedPhase == .main && step.assessmentMethod == nil
        }
        if let last = result.indices.last, isLooseRun(result[last]),
           !result.contains(where: { $0.resolvedPhase == .cooldown }),
           source?.blocks.last?.kind == .cooldown || namesCooldown(result[last].title) {
            result[last].phase = .cooldown
            if result[last].durationSeconds == nil, result[last].distanceMeters == nil {
                result[last].durationSeconds = source?.blocks.last?.work.durationSeconds
            }
        }
        if isLooseRun(result[0]), !result.contains(where: { $0.resolvedPhase == .warmup }),
           source?.blocks.first?.kind == .warmup || namesWarmup(result[0].title) {
            result[0].phase = .warmup
        }
        return result
    }

    static func namesCooldown(_ title: String) -> Bool {
        named(title, ["nedjogg", "nedtrapping", "cooldown", "cool-down", "cool down"])
    }

    static func namesWarmup(_ title: String) -> Bool {
        named(title, ["oppvarming", "warmup", "warm-up", "warm up"])
    }

    private static func named(_ title: String, _ words: [String]) -> Bool {
        let name = title.lowercased()
        return words.contains { name.contains($0) }
    }
}
