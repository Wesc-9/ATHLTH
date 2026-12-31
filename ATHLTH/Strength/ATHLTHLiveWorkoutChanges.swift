import Foundation

/// A suggestion for finishing within a chosen time. Nothing changes until
/// the athlete accepts it, and done sets are never touched.
enum ATHLTHLiveWorkoutShortening {
    struct Plan: Equatable {
        /// New number of sets, done sets included.
        var setCounts: [UUID: Int] = [:]
        var removed: [UUID] = []
        var seconds = 0
        var fits = true
        var isEmpty: Bool { setCounts.isEmpty && removed.isEmpty }
    }

    static func plan(
        _ parts: ATHLTHLiveExerciseOverview.Parts, within budget: Int, now: Date = Date()
    ) -> Plan {
        var units = parts.upcoming
        if let current = parts.now { units.insert(current, at: 0) }
        let original = units
        var plan = Plan()

        func seconds() -> Int { ATHLTHLiveExerciseOverview.remainingSeconds(units, now: now) }

        while seconds() > budget {
            if let index = longest(units) {
                units[index] = changed(units[index]) { $0.removeLast() }
            } else if let index = leastNeeded(units, keepingFirst: parts.now != nil) {
                plan.removed.append(contentsOf: units[index].exerciseIDs)
                units.remove(at: index)
            } else {
                break
            }
        }
        // Removing a whole exercise can leave room for sets that were cut.
        for index in units.indices {
            guard let before = original.first(where: { $0.id == units[index].id }) else { continue }
            while let full = before.exercises.first, let short = units[index].exercises.first,
                  before.exercises.count == 1, short.sets.count < full.sets.count {
                let cut = units[index]
                units[index] = changed(cut) { $0.append(full.sets[short.sets.count]) }
                if seconds() > budget {
                    units[index] = cut
                    break
                }
            }
            if before.exercises.count == 1, let full = before.exercises.first, let short = units[index].exercises.first,
               short.sets.count != full.sets.count {
                plan.setCounts[full.id] = short.sets.count
            }
        }
        plan.seconds = seconds()
        plan.fits = plan.seconds <= budget
        return plan
    }

    /// A plain exercise that can lose its last set and still have two.
    private static func canCut(_ unit: ATHLTHLiveExerciseUnit) -> Bool {
        guard unit.exercises.count == 1, let exercise = unit.exercises.first, exercise.groupID == nil,
              exercise.isEmbeddedRunningInterval != true, exercise.sets.count > 2,
              exercise.sets.last?.isResolved == false else { return false }
        return exercise.sets.filter { !$0.isResolved }.count > 1
    }

    private static func longest(_ units: [ATHLTHLiveExerciseUnit]) -> Int? {
        var best: (index: Int, left: Int)?
        for (index, unit) in units.enumerated() where canCut(unit) {
            let left = unit.exercises.flatMap(\.sets).filter { !$0.isResolved }.count
            if left >= (best?.left ?? 0) { best = (index, left) }
        }
        return best?.index
    }

    /// From the end, first one whose muscles are trained by something else.
    private static func leastNeeded(_ units: [ATHLTHLiveExerciseUnit], keepingFirst: Bool) -> Int? {
        let candidates = units.indices.reversed().filter { index in
            guard !(keepingFirst && index == 0), units.count > 1,
                  let exercise = units[index].exercises.first else { return false }
            return exercise.groupID == nil && exercise.isEmbeddedRunningInterval != true &&
                exercise.sets.allSatisfy { !$0.isCompleted }
        }
        let covered = candidates.first { index in
            let own = muscles(units[index])
            var others: Set<String> = []
            for other in units.indices where other != index { others.formUnion(muscles(units[other])) }
            return !own.isEmpty && own.isSubset(of: others)
        }
        return covered ?? candidates.first
    }

    private static func muscles(_ unit: ATHLTHLiveExerciseUnit) -> Set<String> {
        Set(unit.exercises.flatMap(\.exercise.primaryMuscles).map(ExerciseLibraryStore.canonicalMuscleFilter))
    }

    private static func changed(
        _ unit: ATHLTHLiveExerciseUnit, _ change: (inout [StrengthSetLog]) -> Void
    ) -> ATHLTHLiveExerciseUnit {
        var exercises = unit.exercises
        guard !exercises.isEmpty else { return unit }
        change(&exercises[0].sets)
        return ATHLTHLiveExerciseUnit(id: unit.id, exercises: exercises)
    }
}

/// What was taken out of the live workout last, so it can be brought back.
struct ATHLTHLiveRemovedWork: Equatable {
    struct Exercise: Equatable {
        let log: StrengthExerciseLog
        let beforeID: UUID?
    }
    let workoutID: UUID
    var exercises: [Exercise] = []
    var sets: [UUID: [StrengthSetLog]] = [:]
    var isEmpty: Bool { exercises.isEmpty && sets.isEmpty }
}

/// Carries what changed in a finished workout back to the saved one. Used
/// only when the athlete presses the button after the workout.
enum ATHLTHLiveWorkoutPlanUpdate {
    private struct Segment {
        let occurrence: UUID
        var exercise: WorkoutTemplateBlock
        var pauses: [WorkoutTemplateBlock] = []
        var used = false
    }

    /// Nil when the workout has something the saved recipe cannot take in.
    static func blocks(_ source: [WorkoutTemplateBlock], from workout: StrengthWorkoutLog) -> [WorkoutTemplateBlock]? {
        let ordered = source.sorted { $0.sequence < $1.sequence }
        var opening: [WorkoutTemplateBlock] = []
        var segments: [Segment] = []
        for block in ordered {
            switch block.kind {
            case .exercise:
                segments.append(Segment(
                    occurrence: StrengthWorkoutStore.sharedBlockOccurrenceID(blockKey: block.id, ordinal: segments.count),
                    exercise: block))
            case .rest:
                if segments.isEmpty { opening.append(block) } else { segments[segments.count - 1].pauses.append(block) }
            default:
                return nil
            }
        }
        guard !segments.isEmpty else { return nil }

        var matches: [UUID: Int] = [:]
        for exercise in workout.exercises {
            guard let occurrence = exercise.sharedOccurrenceID,
                  let index = segments.firstIndex(where: { !$0.used && $0.occurrence == occurrence }) else { continue }
            segments[index].used = true
            matches[exercise.id] = index
        }
        for exercise in workout.exercises where matches[exercise.id] == nil {
            guard let planned = exercise.plannedExerciseID,
                  let index = segments.firstIndex(where: { !$0.used && $0.exercise.exerciseID == planned }) else { continue }
            segments[index].used = true
            matches[exercise.id] = index
        }

        // Pauses follow their exercise, also when a warm-up is put first again.
        var steps: [(phase: WorkoutPhaseKind, blocks: [WorkoutTemplateBlock])] = []
        for unit in ATHLTHLiveExerciseOverview.units(workout.exercises) {
            if unit.exercises.first?.groupID != nil {
                // A group keeps its stations, rounds and pauses as planned.
                var indices: [Int] = []
                for exercise in unit.exercises {
                    guard let index = matches[exercise.id], let group = segments[index].exercise.groupID,
                          group == segments[matches[unit.exercises[0].id] ?? index].exercise.groupID else { return nil }
                    segments[index].exercise = swapped(segments[index].exercise, to: exercise)
                    indices.append(index)
                }
                var group = indices.map { segments[$0].exercise }
                for index in indices.sorted() { group.append(contentsOf: segments[index].pauses) }
                steps.append((phase: group[0].resolvedPhase, blocks: group))
                continue
            }
            guard let exercise = unit.exercises.first else { continue }
            if exercise.isEmbeddedRunningInterval == true { return nil }
            let sets = exercise.sets.filter { $0.skippedAt == nil }
            guard !sets.isEmpty else { continue }
            if let index = matches[exercise.id] {
                guard segments[index].exercise.groupID == nil else { return nil }
                let block = prescribed(swapped(segments[index].exercise, to: exercise), sets: sets)
                steps.append((phase: block.resolvedPhase, blocks: [block] + segments[index].pauses))
            } else {
                let block = prescribed(added(exercise), sets: sets)
                steps.append((phase: block.resolvedPhase, blocks: [block]))
            }
        }
        guard !steps.isEmpty else { return nil }
        var result = opening
        for phase in WorkoutPhaseKind.allCases {
            for step in steps where step.phase == phase { result.append(contentsOf: step.blocks) }
        }
        return numbered(result)
    }

    static func numbered(_ blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        var result = blocks
        for index in result.indices { result[index].sequence = index }
        return result
    }

    static func sameRecipe(_ source: [WorkoutTemplateBlock], _ updated: [WorkoutTemplateBlock]) -> Bool {
        numbered(source.sorted { $0.sequence < $1.sequence }) == updated
    }

    /// "Ny rekkefølge · 1 øvelse byttet". Empty when the structure is as planned.
    static func summary(planned: [(id: UUID?, sets: Int)], workout: StrengthWorkoutLog) -> String {
        let logs = workout.exercises
        let plannedIDs = planned.compactMap(\.id)
        let swaps = logs.filter { $0.substitutedFromExerciseName != nil }.count
        var pool = plannedIDs
        var kept: [UUID] = []
        var addedCount = 0
        var setsChanged = false
        for exercise in logs {
            if let id = exercise.plannedExerciseID, let index = pool.firstIndex(of: id) {
                pool.remove(at: index)
                kept.append(id)
                if exercise.groupID == nil, let plan = planned.first(where: { $0.id == id }),
                   plan.sets != exercise.sets.filter({ $0.skippedAt == nil }).count { setsChanged = true }
            } else if exercise.substitutedFromExerciseName == nil {
                addedCount += 1
            }
        }
        var order = plannedIDs
        for id in pool { if let index = order.lastIndex(of: id) { order.remove(at: index) } }

        var parts: [String] = []
        if order != kept { parts.append(tr("new order", "ny rekkefølge")) }
        if swaps > 0 { parts.append(tr("\(swaps) swapped", "\(swaps) byttet")) }
        if addedCount > 0 { parts.append(tr("\(addedCount) added", "\(addedCount) lagt til")) }
        if !pool.isEmpty { parts.append(tr("\(pool.count) removed", "\(pool.count) fjernet")) }
        if setsChanged { parts.append(tr("different number of sets", "endret antall sett")) }
        return parts.joined(separator: " · ")
    }

    private static func swapped(_ block: WorkoutTemplateBlock, to exercise: StrengthExerciseLog) -> WorkoutTemplateBlock {
        guard exercise.substitutedFromExerciseName != nil else { return block }
        var result = block
        result.title = exercise.exercise.name
        result.exerciseID = exercise.exercise.libraryExerciseID
        result.exerciseSlug = nil
        result.exerciseSnapshot = exercise.exercise
        result.targetWeightKilograms = nil
        result.targetResistanceLevel = nil
        result.individualSetTargets = nil
        result.loadNote = nil
        result.notes = nil
        result.targetMovementTempo = nil
        result.targetRepsInReserve = nil
        result.sourceLoadAlternativesKilograms = nil
        return result
    }

    private static func added(_ exercise: StrengthExerciseLog) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 0, kind: .exercise, title: exercise.exercise.name, exerciseSlug: nil,
            distanceMeters: nil, repetitions: nil, durationSeconds: nil, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: exercise.isWarmUpExercise ? .warmup : .main)
        block.exerciseID = exercise.exercise.libraryExerciseID
        block.exerciseSnapshot = exercise.exercise
        return block
    }

    /// The planned targets, never the results.
    private static func prescribed(_ block: WorkoutTemplateBlock, sets: [StrengthSetLog]) -> WorkoutTemplateBlock {
        guard let first = sets.first else { return block }
        var result = block
        if (block.setCount ?? 1) != sets.count { result.setCount = sets.count }
        if first.resolvedTargetKind == .time {
            if let seconds = first.plannedDurationSeconds { result.durationSeconds = TimeInterval(seconds) }
            result.repetitions = nil
        } else {
            result.durationSeconds = nil
            if (block.repetitions ?? 10) != (first.plannedReps ?? 10) { result.repetitions = first.plannedReps }
        }
        if first.resolvedLoadKind == .weightKilograms {
            let loads = Set(sets.map(\.plannedWeightKilograms)), reps = Set(sets.map(\.plannedReps))
            if loads.count == 1 && reps.count == 1 && result.individualSetTargets == nil {
                result.targetWeightKilograms = first.plannedWeightKilograms
            } else {
                result.individualSetTargets = sets.map {
                    ATHLTHStrengthSetTarget(repetitions: $0.plannedReps, weightKilograms: $0.plannedWeightKilograms)
                }
            }
        } else if let level = first.plannedResistanceLevel, level != (block.targetResistanceLevel ?? 5) {
            result.targetResistanceLevel = level
        }
        if let rest = first.restSeconds, sets.count > 1, Double(rest) != (block.restBetweenSetsSeconds ?? 90) {
            result.restBetweenSetsSeconds = Double(rest)
        }
        return result
    }

    private static func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}
