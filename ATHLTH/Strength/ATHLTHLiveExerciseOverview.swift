import Foundation

/// One step in a live workout: a single exercise, or every station of a
/// superset, circuit or drop set, which are always trained together.
struct ATHLTHLiveExerciseUnit: Identifiable, Equatable {
    let id: UUID
    let exercises: [StrengthExerciseLog]

    var style: StrengthExerciseGroupStyle? { exercises.first?.groupID == nil ? nil : exercises.first?.groupStyle }
    var isPending: Bool { exercises.contains { !$0.isCompleted } }
    var exerciseIDs: [UUID] { exercises.map(\.id) }

    /// The station whose turn it is, so a circuit goes on in the right round.
    var nextExercise: StrengthExerciseLog? {
        var best: (exercise: StrengthExerciseLog, set: Int)?
        for exercise in exercises where !exercise.isCompleted {
            let set = exercise.sets.firstIndex { !$0.isResolved } ?? Int.max
            if let chosen = best, chosen.set <= set { continue }
            best = (exercise, set)
        }
        return best?.exercise
    }

    var rounds: Int { exercises.map(\.sets.count).max() ?? 0 }
    var currentRound: Int {
        let resolved = nextExercise?.sets.firstIndex { !$0.isResolved } ?? 0
        return min(resolved + 1, max(rounds, 1))
    }
}

/// What is left, in the order the workout will really go through it.
enum ATHLTHLiveExerciseOverview {
    struct Parts: Equatable {
        var now: ATHLTHLiveExerciseUnit?
        var upcoming: [ATHLTHLiveExerciseUnit]
        var done: [ATHLTHLiveExerciseUnit]
    }

    static func units(_ exercises: [StrengthExerciseLog]) -> [ATHLTHLiveExerciseUnit] {
        var order: [UUID] = []
        var members: [UUID: [StrengthExerciseLog]] = [:]
        for exercise in exercises {
            let key = exercise.groupID ?? exercise.id
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(exercise)
        }
        return order.map { ATHLTHLiveExerciseUnit(id: $0, exercises: members[$0] ?? []) }
    }

    /// The workout moves on to later exercises first, then returns to those
    /// that were passed over. A shared order comes before both.
    static func parts(_ exercises: [StrengthExerciseLog], currentID: UUID?, sharedOrder: [UUID] = []) -> Parts {
        let all = units(exercises)
        let position = all.firstIndex { unit in unit.exercises.contains { $0.id == currentID } }
        let now = position.map { all[$0] }.flatMap { $0.isPending ? $0 : nil }
        let start = position.map { $0 + 1 } ?? 0
        var upcoming = (Array(all.dropFirst(start)) + Array(all.prefix(start)))
            .filter { $0.isPending && $0.id != now?.id }
        if !sharedOrder.isEmpty {
            upcoming = ranked(upcoming) { exercise in
                exercise.sharedOccurrenceID.flatMap { sharedOrder.firstIndex(of: $0) }
            }
        }
        return Parts(now: now, upcoming: upcoming, done: all.filter { !$0.isPending })
    }

    /// Units without a place keep their order, after those that have one.
    static func ranked(
        _ units: [ATHLTHLiveExerciseUnit], place: (StrengthExerciseLog) -> Int?
    ) -> [ATHLTHLiveExerciseUnit] {
        var keyed: [(place: Int, offset: Int, unit: ATHLTHLiveExerciseUnit)] = []
        for (offset, unit) in units.enumerated() {
            keyed.append((unit.exercises.compactMap(place).min() ?? Int.max, offset, unit))
        }
        keyed.sort { left, right in
            left.place == right.place ? left.offset < right.offset : left.place < right.place
        }
        return keyed.map(\.unit)
    }

    /// Planned time and pauses; a repetition set is counted as 30 seconds.
    static func remainingSeconds(_ units: [ATHLTHLiveExerciseUnit], now: Date = Date()) -> Int {
        units.reduce(0) { sum, unit in
            let first = unit.exercises.first
            let left = unit.exercises.flatMap(\.sets).filter { !$0.isResolved }
            if let clock = first?.groupClockSeconds, clock > 0 {
                if unit.style == .amrap {
                    let used = first?.groupStartedAt.map { now.timeIntervalSince($0) } ?? 0
                    return sum + Int(max(clock - max(used, 0), 0))
                }
                if unit.style == .emom { return sum + left.count * Int(clock) }
            }
            return sum + left.reduce(0) { $0 + ($1.plannedDurationSeconds ?? 30) + ($1.restSeconds ?? 90) }
        }
    }

    /// "3 sett · 10 reps · 20 kg"
    static func prescription(_ exercise: StrengthExerciseLog) -> String {
        let sets = exercise.sets
        var parts = [setCount(sets.count)]
        if exercise.isEmbeddedRunningInterval == true {
            let seconds = sets.compactMap(\.plannedDurationSeconds).reduce(0, +)
            parts = [tr("\(sets.count) parts", "\(sets.count) deler")]
            if seconds > 0 { parts.append(time(seconds)) }
            return parts.joined(separator: " · ")
        }
        if sets.first?.resolvedTargetKind == .time {
            let seconds = sets.compactMap(\.plannedDurationSeconds).filter { $0 > 0 }
            if let low = seconds.min(), let high = seconds.max() {
                parts.append(low == high ? time(low) : time(low) + "–" + time(high))
            } else {
                parts.append(tr("open time", "fri tid"))
            }
        } else {
            let reps = sets.compactMap(\.plannedReps)
            if let low = reps.min(), let high = reps.max() {
                parts.append(low == high ? "\(low) reps" : "\(low)–\(high) reps")
            }
        }
        if sets.first?.resolvedLoadKind == .weightKilograms {
            let loads = sets.compactMap(\.plannedWeightKilograms).filter { $0 > 0 }
            if let low = loads.min(), let high = loads.max() {
                parts.append(low == high ? weight(low) : number(low) + "–" + weight(high))
            }
        } else if let level = sets.compactMap(\.plannedResistanceLevel).first {
            parts.append(tr("level \(level)", "nivå \(level)"))
        }
        if let speed = exercise.targetSpeedKilometersPerHour, speed > 0 {
            parts.append(number(speed) + " " + tr("km/h", "km/t"))
        }
        if let zone = exercise.targetHeartRateZone { parts.append(tr("zone \(zone)", "sone \(zone)")) }
        return parts.joined(separator: " · ")
    }

    /// What was really done, never the plan.
    static func result(_ exercise: StrengthExerciseLog) -> String {
        let done = exercise.sets.filter(\.isCompleted)
        guard !done.isEmpty else { return tr("Skipped", "Hoppet over") }
        var parts = [setCount(done.count)]
        let reps = done.compactMap(\.resolvedCompletedReps)
        if !reps.isEmpty {
            parts.append(reps.count <= 5 ? reps.map(String.init).joined(separator: ", ") + " reps"
                                         : "\(reps.reduce(0, +)) reps")
        } else {
            let seconds = done.compactMap(\.resolvedCompletedDurationSeconds).reduce(0, +)
            if seconds > 0 { parts.append(time(seconds)) }
        }
        if let top = done.compactMap(\.completedWeightKilograms).filter({ $0 > 0 }).max() { parts.append(weight(top)) }
        return parts.joined(separator: " · ")
    }

    static func setLine(_ set: StrengthSetLog) -> String {
        var parts: [String] = []
        if set.resolvedTargetKind == .time {
            let seconds = (set.isCompleted ? set.resolvedCompletedDurationSeconds : nil) ?? set.plannedDurationSeconds ?? 0
            parts.append(seconds > 0 ? time(seconds) : tr("open time", "fri tid"))
        } else if let reps = (set.isCompleted ? set.resolvedCompletedReps : nil) ?? set.plannedReps {
            parts.append("\(reps) reps")
        }
        if set.resolvedLoadKind == .weightKilograms {
            let load = set.isCompleted ? set.completedWeightKilograms : set.plannedWeightKilograms
            if let load, load > 0 { parts.append(weight(load)) }
        } else if let level = (set.isCompleted ? set.completedResistanceLevel : nil) ?? set.plannedResistanceLevel {
            parts.append(tr("level \(level)", "nivå \(level)"))
        }
        return parts.joined(separator: " · ")
    }

    static func lastTime(
        _ exercise: StrengthExerciseLog, history: [StrengthWorkoutLog], short: Bool = false
    ) -> String? {
        guard let last = ATHLTHExerciseProgress.liveSummary(exercise: exercise, workouts: history).sessions.last
        else { return nil }
        var parts = short ? [] : [last.date.formatted(.dateTime.day().month(.abbreviated))]
        parts.append(setCount(last.completedSets))
        if last.repetitions > 0 { parts.append("\(last.repetitions) reps") }
        if let top = last.highestWeightKilograms, top > 0 {
            parts.append(tr("up to ", "opptil ") + weight(top))
        }
        return parts.joined(separator: " · ")
    }

    static func minutes(_ seconds: Int) -> Int { Int((Double(max(seconds, 0)) / 60).rounded(.up)) }

    private static func setCount(_ count: Int) -> String {
        tr(count == 1 ? "1 set" : "\(count) sets", "\(count) sett")
    }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    private static func weight(_ value: Double) -> String { number(value) + " kg" }

    private static func time(_ seconds: Int) -> String {
        if seconds < 60 { return tr("\(seconds) sec", "\(seconds) sek") }
        if seconds % 60 == 0 { return "\(seconds / 60) min" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private static func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}
