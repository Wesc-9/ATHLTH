import Foundation

/// The story of records that come from the training history itself: when it was
/// set, what it beat and the next target. Apple Health records have their own.
struct ATHLTHRecordTrail: Equatable {
    var dateText: String?
    var improvementText: String?
    var nextTargetText: String?

    enum Unit: Equatable {
        case weight, volume, reps, sets, exercises, calories, seconds, workouts, distance

        func text(_ value: Double) -> String {
            switch self {
            case .weight:
                return value.rounded() == value
                    ? ATHLTHLocalization.format(english: "%.0f kg", norwegian: "%.0f kg", value)
                    : ATHLTHLocalization.format(english: "%.1f kg", norwegian: "%.1f kg", value)
            case .volume: return Self.whole(value) + " kg"
            case .reps: return Self.whole(value) + " reps"
            case .sets: return Self.whole(value) + ATHLTHLocalization.choose(english: " sets", norwegian: " sett")
            case .exercises: return Self.whole(value) + ATHLTHLocalization.choose(english: " exercises", norwegian: " øvelser")
            case .calories: return Self.whole(value) + " kcal"
            case .seconds: return ATHLTHRecordFormat.gap(Int(value.rounded()))
            case .workouts: return Self.whole(value) + ATHLTHLocalization.choose(english: " workouts", norwegian: " økter")
            case .distance:
                return ATHLTHRecordFormat.distance(value, digits: value.truncatingRemainder(dividingBy: 1_000) == 0 ? 0 : 1)
            }
        }

        private static func whole(_ value: Double) -> String {
            let locale = Locale(identifier: ATHLTHLocalization.isNorwegian ? "nb_NO" : "en_US")
            return Int(value.rounded()).formatted(.number.locale(locale))
        }

        /// The next round number, close enough to be worth trying.
        func next(after value: Double) -> Double {
            let step: Double
            switch self {
            case .weight: step = 2.5
            case .volume: step = value < 1_000 ? 50 : value < 10_000 ? 500 : value < 100_000 ? 1_000 : 50_000
            case .reps: step = value < 30 ? 1 : 10
            case .sets, .exercises: step = 1
            case .calories: step = 50
            case .seconds: step = value < 120 ? 10 : 30
            case .workouts: step = value < 10 ? 1 : value < 250 ? 25 : 50
            case .distance: step = value < 20_000 ? 1_000 : value < 100_000 ? 5_000 : 25_000
            }
            // A tiny margin keeps 100.0000001 kg from asking for 100 kg again.
            return ((value / step + 0.000_001).rounded(.down) + 1) * step
        }
    }

    enum Period { case day, week, month }

    /// One result. `tie` separates equal scores, such as reps at the same weight.
    struct Point: Equatable {
        let date: Date
        let score: Double
        var tie: Double = 0

        fileprivate func beats(_ other: Point) -> Bool {
            score == other.score ? tie > other.tie : score > other.score
        }
    }

    /// The first time the best result was reached, against the best before it.
    static func make(points: [Point], unit: Unit, tieUnit: Unit? = nil, period: Period = .day) -> ATHLTHRecordTrail? {
        var best: Point?
        for point in points.sorted(by: { $0.date < $1.date }) where point.score.isFinite && point.score > 0 {
            if best.map({ point.beats($0) }) ?? true { best = point }
        }
        guard let best else { return nil }
        var previous: Point?
        for point in points where point.date < best.date && point.score.isFinite && point.score > 0 {
            if previous.map({ point.beats($0) }) ?? true { previous = point }
        }
        var trail = ATHLTHRecordTrail()
        trail.dateText = text(for: best.date, period: period)
        trail.nextTargetText = target(unit.text(unit.next(after: best.score)))
        if let previous {
            if best.score > previous.score {
                let gap = unit.text(best.score - previous.score)
                trail.improvementText = ATHLTHLocalization.choose(
                    english: "\(gap) more than your last record", norwegian: "\(gap) mer enn forrige rekord")
            } else if let tieUnit, best.tie > previous.tie {
                let gap = tieUnit.text(best.tie - previous.tie)
                trail.improvementText = ATHLTHLocalization.choose(
                    english: "\(gap) more at the same weight", norwegian: "\(gap) mer på samme vekt")
            }
        }
        return trail
    }

    static func target(_ text: String) -> String {
        ATHLTHLocalization.choose(english: "Next target: \(text)", norwegian: "Neste mål: \(text)")
    }

    private static func text(for date: Date, period: Period) -> String {
        let locale = Locale(identifier: ATHLTHLocalization.isNorwegian ? "nb_NO" : "en_US")
        let day = date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale))
        switch period {
        case .day: return ATHLTHLocalization.choose(english: "Set \(day)", norwegian: "Satt \(day)")
        case .week: return ATHLTHLocalization.choose(english: "The week of \(day)", norwegian: "Uken fra \(day)")
        case .month: return date.formatted(Date.FormatStyle(locale: locale).month(.wide).year()).capitalized(with: locale)
        }
    }
}

extension ATHLTHRecordTrail {
    @MainActor
    static func make(for kind: ProfileFeaturedRecordKind, strength: [StrengthWorkoutLog],
                     workouts: [WorkoutSummary]) -> ATHLTHRecordTrail? {
        let finished = strength.filter(\.isFinished)

        func efforts(bodyweight: Bool, where matches: (String) -> Bool = { _ in true }) -> [(date: Date, weight: Double, reps: Int)] {
            var result: [(date: Date, weight: Double, reps: Int)] = []
            for workout in finished {
                for exercise in workout.exercises where matches(exercise.exercise.name) {
                    for set in exercise.sets where set.countsTowardTrainingLoad {
                        let date = set.completedAt ?? workout.endedAt ?? workout.startedAt
                        for effort in StrengthWorkoutStore.repWeightEfforts(in: set, includeBodyweight: bodyweight) {
                            result.append((date: date, weight: effort.weight, reps: effort.reps))
                        }
                    }
                }
            }
            return result
        }
        func sets(_ value: (StrengthSetLog) -> Double?) -> [Point] {
            finished.flatMap { workout in
                workout.exercises.flatMap(\.sets).compactMap { set in
                    value(set).map { Point(date: set.completedAt ?? workout.endedAt ?? workout.startedAt, score: $0) }
                }
            }
        }
        func sessions(_ value: (StrengthWorkoutLog) -> Double?) -> [Point] {
            finished.compactMap { workout in
                value(workout).map { Point(date: workout.endedAt ?? workout.startedAt, score: $0) }
            }
        }
        func grouped(_ component: Calendar.Component, _ values: [(date: Date, value: Double)]) -> [Point] {
            let calendar = Calendar.current
            let groups = Dictionary(grouping: values) {
                calendar.dateInterval(of: component, for: $0.date)?.start ?? calendar.startOfDay(for: $0.date)
            }
            return groups.map { start, rows in Point(date: start, score: rows.reduce(0) { $0 + $1.value }) }
        }
        func weighted(_ rows: [(date: Date, weight: Double, reps: Int)]) -> ATHLTHRecordTrail? {
            make(points: rows.map { Point(date: $0.date, score: $0.weight, tie: Double($0.reps)) }, unit: .weight, tieUnit: .reps)
        }
        func totalOnly(_ value: Double, _ unit: Unit) -> ATHLTHRecordTrail? {
            guard value > 0 else { return nil }
            return ATHLTHRecordTrail(nextTargetText: target(unit.text(unit.next(after: value))))
        }

        let runs = workouts.filter { $0.activity == .running }
        let runDistances = runs.map { (date: $0.startDate, value: max($0.distanceMeters ?? 0, 0)) }

        switch kind {
        case .strengthBenchPress, .strengthBackSquat, .strengthDeadlift, .strengthShoulderPress, .strengthFrontSquat:
            return weighted(efforts(bodyweight: false, where: kind.matchesExercise))
        case .strengthPullUps, .strengthDips, .strengthChinUps:
            let rows = efforts(bodyweight: true, where: kind.matchesExercise).filter { $0.reps <= 20 }
            return make(points: rows.map { Point(date: $0.date, score: Double($0.reps), tie: $0.weight) }, unit: .reps)
        case .strengthHeaviestSet:
            return weighted(efforts(bodyweight: false))
        case .strengthBestRepPR:
            return weighted(efforts(bodyweight: true).filter { $0.reps <= 20 })
        case .strengthEstimatedOneRM:
            let rows = efforts(bodyweight: false).filter { $0.reps <= 12 }
            return make(points: rows.map { row in
                // Same rounding as the shown value, so the gap adds up.
                let estimate = row.weight * (1 + Double(row.reps) / 30)
                return Point(date: row.date, score: (estimate * 10).rounded() / 10)
            }, unit: .weight)
        case .strengthWorkoutVolume:
            return make(points: sessions { $0.totalVolumeKilograms }, unit: .volume)
        case .strengthMostSets:
            return make(points: sessions { Double($0.totalCompletedSets) }, unit: .sets)
        case .strengthMostReps:
            return make(points: sessions { workout in
                Double(workout.exercises.flatMap(\.sets).filter(\.isCompleted).reduce(0) { $0 + max($1.completedReps ?? 0, 0) })
            }, unit: .reps)
        case .strengthMostExercises:
            return make(points: sessions { Double($0.exercises.filter(\.isCompleted).count) }, unit: .exercises)
        case .strengthMostCalories:
            return make(points: sessions { $0.healthMetrics.activeCalories }, unit: .calories)
        case .strengthBestSingleSetVolume:
            return make(points: sets { $0.volumeKilograms }, unit: .volume)
        case .strengthBestExerciseVolume:
            let points = finished.flatMap { workout in
                workout.exercises.map { exercise in
                    Point(date: workout.endedAt ?? workout.startedAt, score: exercise.sets.reduce(0) { $0 + $1.volumeKilograms })
                }
            }
            return make(points: points, unit: .volume)
        case .strengthMostRepsInSet:
            return make(points: sets { $0.countsTowardTrainingLoad ? $0.resolvedCompletedReps.map(Double.init) : nil }, unit: .reps)
        case .strengthLongestTimedSet:
            return make(points: sets { set in
                guard set.isCompleted, set.resolvedTargetKind == .time else { return nil }
                return set.resolvedCompletedDurationSeconds.map(Double.init)
            }, unit: .seconds)
        case .strengthBestWeeklyVolume:
            let rows = finished.map { (date: $0.startedAt, value: max($0.totalVolumeKilograms, 0)) }
            return make(points: grouped(.weekOfYear, rows), unit: .volume, period: .week)
        case .strengthMostWorkoutsInWeek:
            let rows = finished.map { (date: $0.startedAt, value: 1.0) }
            return make(points: grouped(.weekOfYear, rows), unit: .workouts, period: .week)
        case .strengthWorkoutCount:
            return totalOnly(Double(finished.count), .workouts)
        case .strengthLifetimeVolume:
            return totalOnly(finished.reduce(0) { $0 + max($1.totalVolumeKilograms, 0) }, .volume)
        case .bestWeeklyRunningDistance:
            return make(points: grouped(.weekOfYear, runDistances), unit: .distance, period: .week)
        case .bestRunningMonth:
            return make(points: grouped(.month, runDistances), unit: .distance, period: .month)
        case .mostRunsInWeek:
            let rows = runs.map { (date: $0.startDate, value: 1.0) }
            return make(points: grouped(.weekOfYear, rows), unit: .workouts, period: .week)
        default:
            return nil
        }
    }
}
