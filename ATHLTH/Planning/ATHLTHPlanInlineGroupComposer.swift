import SwiftUI

/// Creates valid, executable workout groups. Incomplete supersets are kept
/// only in transient UI state and can never be persisted as fake exercises.
enum ATHLTHPlanInlineGroupFactory {
    static func intervals(
        rounds: Int, workSeconds: Int, recoverySeconds: Int,
        includeFinalRecovery: Bool
    ) -> [WorkoutTemplateBlock] {
        guard (1...ATHLTHIntervalRecipeEditing.maximumRounds).contains(rounds),
              workSeconds > 0, recoverySeconds > 0 else { return [] }
        let id = UUID()
        var result: [WorkoutTemplateBlock] = []
        for index in 1...rounds {
            var effort = WorkoutTemplateBlock(
                sequence: result.count + 1, kind: .run,
                title: ATHLTHLocalization.choose(
                    english: "Effort \(index)", norwegian: "Drag \(index)"
                ), exerciseSlug: "running", distanceMeters: nil,
                repetitions: nil, durationSeconds: Double(workSeconds),
                targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main
            )
            effort.cardioActivity = .running
            effort.groupID = id
            effort.groupKind = .intervals
            effort.groupRounds = 1
            result.append(effort)

            if index < rounds || includeFinalRecovery {
                var rest = WorkoutTemplateBlock(
                    sequence: result.count + 1, kind: .rest,
                    title: ATHLTHLocalization.choose(
                        english: "Recovery \(index)", norwegian: "Pause \(index)"
                    ), exerciseSlug: nil, distanceMeters: nil,
                    repetitions: nil, durationSeconds: Double(recoverySeconds),
                    targetWeightKilograms: nil, loadNote: nil,
                    notes: nil, phase: .main
                )
                rest = ATHLTHActiveRecovery.convert(rest, active: true)
                rest.cardioActivity = .walking
                rest.exerciseSlug = "walking"
                rest.groupID = id
                rest.groupKind = .intervals
                rest.groupRounds = 1
                result.append(rest)
            }
        }
        return result
    }

    static func superset(
        first: WorkoutTemplateBlock,
        second: WorkoutTemplateBlock,
        rounds: Int, restSeconds: Int
    ) -> [WorkoutTemplateBlock] {
        guard first.kind == .exercise, second.kind == .exercise,
              (1...20).contains(rounds), restSeconds >= 0 else { return [] }
        let id = UUID()
        var members = [first, second].enumerated().map { index, source -> WorkoutTemplateBlock in
            var block = ATHLTHWorkoutPhasePlacement.renumbered(
                source, sequence: index + 1
            )
            block.editorDragID = UUID()
            block.phase = .main
            // Superset rounds, not each exercise's independent set count,
            // define repetition during iPhone/Watch execution.
            block.setCount = nil
            block.restBetweenSetsSeconds = nil
            block.groupID = id
            block.groupKind = .superset
            block.groupRounds = rounds
            return block
        }
        if restSeconds > 0 && rounds > 1 {
            var pause = WorkoutTemplateBlock(
                sequence: 3, kind: .rest,
                title: ATHLTHLocalization.choose(
                    english: "Between rounds", norwegian: "Mellom runder"
                ), exerciseSlug: nil, distanceMeters: nil,
                repetitions: nil, durationSeconds: Double(restSeconds),
                targetWeightKilograms: nil, loadNote: nil,
                notes: nil, phase: .main
            )
            pause.groupID = id
            pause.groupKind = .superset
            pause.groupRounds = rounds
            members.append(pause)
        }
        return members
    }
}
