import Foundation

/// Where the time went in a finished strength workout, built only from what
/// was recorded. Every second lands in one place, and time that cannot be
/// split into training and pause is kept apart instead of being guessed.
struct ATHLTHFinishedWorkoutTimeline: Equatable {
    struct SetRow: Identifiable, Equatable {
        let set: StrengthSetLog
        let exerciseID: UUID
        let exerciseName: String
        /// Nil when the set was finished without the clock running.
        let work: TimeInterval?
        let unmeasured: TimeInterval
        /// Pause until the next set of the same exercise.
        var pauseAfter: TimeInterval = 0
        var id: UUID { self.set.id }
    }

    /// Consecutive sets of one exercise, or of one superset or circuit.
    struct Block: Identifiable, Equatable {
        let id: UUID
        let unitID: UUID
        var exercises: [StrengthExerciseLog]
        let pauseBefore: TimeInterval
        let start: Date
        var end: Date
        var rows: [SetRow]
        let isReturn: Bool

        var style: StrengthExerciseGroupStyle? { exercises.first?.groupID == nil ? nil : exercises.first?.groupStyle }
        var work: TimeInterval { rows.reduce(0) { $0 + ($1.work ?? 0) } }
        var pause: TimeInterval { rows.reduce(0) { $0 + $1.pauseAfter } }
        var unmeasured: TimeInterval { rows.reduce(0) { $0 + $1.unmeasured } }
        var total: TimeInterval { work + pause + unmeasured }
        var reps: Int { rows.reduce(0) { $0 + max($1.set.resolvedCompletedReps ?? 0, 0) } }
        var volume: Double { rows.reduce(0) { $0 + max($1.set.volumeKilograms, 0) } }
    }

    private(set) var blocks: [Block] = []
    private(set) var total: TimeInterval = 0
    /// From the start of the workout until the first set began.
    private(set) var before: TimeInterval = 0
    /// From the last set until the workout was ended.
    private(set) var after: TimeInterval = 0
    let paused: TimeInterval
    let end: Date

    var work: TimeInterval { blocks.reduce(0) { $0 + $1.work } }
    var betweenSets: TimeInterval { blocks.reduce(0) { $0 + $1.pause } }
    var betweenExercises: TimeInterval { blocks.dropFirst().reduce(0) { $0 + $1.pauseBefore } }
    var unmeasured: TimeInterval { blocks.reduce(0) { $0 + $1.unmeasured } }

    init(workout: StrengthWorkoutLog) {
        var events: [(exercise: StrengthExerciseLog, set: StrengthSetLog, at: Date)] = []
        for exercise in workout.exercises {
            for set in exercise.sets where set.isCompleted {
                if let at = set.completedAt { events.append((exercise, set, at)) }
            }
        }
        events.sort { left, right in
            left.at == right.at ? left.set.setNumber < right.set.setNumber : left.at < right.at
        }
        let finish = max(workout.endedAt ?? events.last?.at ?? workout.startedAt, workout.startedAt)
        end = finish
        paused = Self.valid(workout.excludedRecoverySeconds) ?? 0
        total = workout.recordedTransitionSeconds(from: workout.startedAt, until: finish)

        var cursor = workout.startedAt
        var carried: TimeInterval = 0
        var recordedRest: TimeInterval = 0
        var seen = Set<UUID>()
        for event in events {
            let done = min(max(event.at, cursor), finish)
            let available = workout.recordedTransitionSeconds(from: cursor, until: done)
            cursor = done
            // A recovery interval is a pause, whatever it was called in the plan.
            if event.set.hybridPhaseKind == "rest" || event.set.hybridPhaseKind == "recovery" {
                carried += available
                continue
            }
            let measured = Self.effort(event.set).map { min($0, available) }
            let gap = measured.map { available - $0 } ?? min(recordedRest, available)
            let row = SetRow(
                set: event.set, exerciseID: event.exercise.id, exerciseName: event.exercise.exercise.displayName,
                work: measured, unmeasured: measured == nil ? available - gap : 0)
            let pause = gap + carried
            carried = 0
            recordedRest = max(Self.valid(event.set.actualRestAfterSeconds) ?? 0,
                               Self.valid(event.exercise.transitionToNextExerciseSeconds) ?? 0)

            let unit = event.exercise.groupID ?? event.exercise.id
            if let last = blocks.indices.last, blocks[last].unitID == unit {
                blocks[last].rows[blocks[last].rows.count - 1].pauseAfter = pause
                blocks[last].rows.append(row)
                blocks[last].end = done
                if !blocks[last].exercises.contains(where: { $0.id == event.exercise.id }) {
                    blocks[last].exercises.append(event.exercise)
                }
            } else {
                if blocks.isEmpty { before = pause }
                blocks.append(Block(
                    id: event.set.id, unitID: unit, exercises: [event.exercise], pauseBefore: pause,
                    start: done.addingTimeInterval(-(measured ?? (available - gap))), end: done,
                    rows: [row], isReturn: seen.contains(unit)))
                seen.insert(unit)
            }
        }
        after = blocks.isEmpty ? 0 : workout.recordedTransitionSeconds(from: cursor, until: finish) + carried
    }

    private static func effort(_ set: StrengthSetLog) -> TimeInterval? {
        if let seconds = valid(set.actualSetElapsedSeconds) ?? valid(set.watchActiveDurationSeconds) { return seconds }
        guard set.resolvedTargetKind == .time else { return nil }
        return valid(set.resolvedCompletedDurationSeconds.map(TimeInterval.init))
    }

    private static func valid(_ seconds: TimeInterval?) -> TimeInterval? {
        guard let seconds, seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }
}
