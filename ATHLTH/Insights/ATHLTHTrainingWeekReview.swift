import Foundation

/// One read-only projection of recorded workouts for Home, Insights and
/// consented local Coach reviews. No planned session or social post is evidence.
enum ATHLTHTrainingWeekReview {
    struct Week: Equatable, Identifiable {
        let start: Date
        let end: Date
        let workouts: Int
        let activeDays: Int
        let seconds: Double
        let activities: [WorkoutActivity: Int]
        var id: Date { start }
        var dominantActivity: WorkoutActivity? {
            activities.sorted {
                $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value
            }.first?.key
        }
    }

    struct Snapshot: Equatable {
        /// Closed Monday-to-Monday weeks, ordered oldest to newest.
        let weeks: [Week]
        let current: Week
        let recordedWorkoutCount: Int
        var lastCompleted: Week? { weeks.last }
        var preceding: Week? { weeks.dropLast().last }
        var changePercent: Double? {
            guard let current = lastCompleted, let prior = preceding, prior.seconds > 0 else { return nil }
            let change = (current.seconds / prior.seconds - 1) * 100
            return change.isFinite ? change : nil
        }
        var weeksWithActivity: Int { weeks.suffix(8).filter { $0.workouts > 0 }.count }
        var largestMilestone: Int? {
            [10, 25, 50, 100, 250, 500, 1000, 2500, 5000].last { recordedWorkoutCount >= $0 }
        }
        var nextMilestone: Int? {
            [10, 25, 50, 100, 250, 500, 1000, 2500, 5000].first { recordedWorkoutCount < $0 }
        }
    }

    static func calculate(_ workouts: [WorkoutSummary], now: Date = .now, calendar: Calendar = .current) -> Snapshot? {
        guard now.timeIntervalSinceReferenceDate.isFinite else { return nil }
        var cal = calendar
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        guard let currentStart = cal.dateInterval(of: .weekOfYear, for: now)?.start,
              let currentEnd = cal.date(byAdding: .day, value: 7, to: currentStart) else { return nil }
        let recorded = WorkoutSummary.completedHistory(workouts, from: .distantPast, through: now)
        struct Bucket {
            var count = 0
            var days = Set<Date>()
            var seconds = 0.0
            var activities: [WorkoutActivity: Int] = [:]
        }
        var buckets: [Date: Bucket] = [:]
        let starts = (-12...0).compactMap { cal.date(byAdding: .weekOfYear, value: $0, to: currentStart) }
        guard starts.count == 13, let earliest = starts.first else { return nil }
        for workout in recorded where workout.startDate >= earliest {
            guard let start = cal.dateInterval(of: .weekOfYear, for: workout.startDate)?.start else { continue }
            var bucket = buckets[start, default: Bucket()]
            bucket.count += 1
            bucket.days.insert(cal.startOfDay(for: workout.startDate))
            bucket.seconds += workout.duration
            bucket.activities[workout.activity, default: 0] += 1
            buckets[start] = bucket
        }
        let weeks = starts.enumerated().map { index, start in
            let bucket = buckets[start, default: Bucket()]
            return Week(start: start, end: index + 1 < starts.count ? starts[index + 1] : currentEnd,
                        workouts: bucket.count, activeDays: bucket.days.count, seconds: bucket.seconds,
                        activities: bucket.activities)
        }
        guard let current = weeks.last else { return nil }
        return Snapshot(weeks: Array(weeks.dropLast()), current: current, recordedWorkoutCount: recorded.count)
    }

    static func localizedActivity(_ activity: WorkoutActivity) -> String {
        switch activity {
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
        case .cycling: return ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
        case .swimming: return ATHLTHLocalization.choose(english: "Swimming", norwegian: "Svømming")
        case .hiking: return ATHLTHLocalization.choose(english: "Hiking", norwegian: "Fottur")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .hiit: return "HIIT"
        case .rowing: return ATHLTHLocalization.choose(english: "Rowing", norwegian: "Roing")
        case .elliptical: return ATHLTHLocalization.choose(english: "Elliptical", norwegian: "Ellipsemaskin")
        case .stairClimbing: return ATHLTHLocalization.choose(english: "Stairs", norwegian: "Trapp")
        case .yoga: return "Yoga"
        case .coreTraining: return ATHLTHLocalization.choose(english: "Core", norwegian: "Kjerne")
        case .other: return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
        }
    }
}
