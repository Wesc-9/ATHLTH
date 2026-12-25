import Foundation
import SwiftUI

/// Real recorded heart-rate time; this is NOT a readiness or performance score.
/// Percentages exclude gaps and readings below 50% of the user's HRmax.
struct ATHLTHInsightZoneDistribution: Equatable {
    let zoneSeconds: [Double]
    let matchedWorkouts: Int
    let maximumHeartRateBPM: Int

    var totalSeconds: Double { zoneSeconds.reduce(0, +) }

    func fraction(for index: Int) -> Double {
        guard zoneSeconds.indices.contains(index), totalSeconds > 0 else {
            return 0
        }
        return zoneSeconds[index] / totalSeconds
    }
}

/// Read-only, deduplicated workout projection, shared by the visible Insights cards.
struct ATHLTHInsightsRecordedSummary: Equatable {
    enum Category: String, CaseIterable, Identifiable {
        case strength, running, walking, sports, other
        var id: String { rawValue }
        var title: String {
            switch self {
            case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
            case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
            case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
            case .sports: return ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett")
            case .other: return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
            }
        }
        var icon: String {
            switch self {
            case .strength: return "dumbbell.fill"
            case .running: return "figure.run"
            case .walking: return "figure.walk"
            case .sports: return "sportscourt.fill"
            case .other: return "figure.mixed.cardio"
            }
        }
        static func classify(_ workout: WorkoutSummary) -> Self {
            if workout.isSports { return .sports }
            switch workout.activity {
            case .strength, .coreTraining: return .strength
            case .running: return .running
            case .walking, .hiking: return .walking
            default: return .other
            }
        }
    }
    struct Entry: Identifiable, Equatable {
        let category: Category
        let seconds: Double
        let sessions: Int
        var id: Category { category }
    }
    var entries: [Entry] = []
    var recentSeconds: Double = 0
    var recentSessions = 0
    var recentActiveDays = 0
    var hasRecordedHistory = false
    var longestRun: WorkoutSummary?
    var longestWorkout: WorkoutSummary?
    var totalSeconds: Double { entries.reduce(0) { $0 + $1.seconds } }

    static func calculate(_ workouts: [WorkoutSummary], now: Date, calendar: Calendar) -> Self {
        let completed = WorkoutSummary.completedHistory(workouts, from: .distantPast, through: now)
        let today = calendar.startOfDay(for: now)
        let monthStart = calendar.date(byAdding: .day, value: -27, to: today) ?? today
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        var result = Self()
        result.hasRecordedHistory = !completed.isEmpty
        var days = Set<Date>()
        var counts: [Category: Int] = [:]
        var seconds: [Category: Double] = [:]
        for workout in completed {
            if result.longestWorkout.map({ workout.duration > $0.duration }) ?? true {
                result.longestWorkout = workout
            }
            if Category.classify(workout) == .running, let distance = workout.distanceMeters,
               distance.isFinite, distance > 0,
               result.longestRun.map({ distance > ($0.distanceMeters ?? 0) }) ?? true {
                result.longestRun = workout
            }
            guard workout.startDate >= monthStart else { continue }
            let category = Category.classify(workout)
            counts[category, default: 0] += 1
            seconds[category, default: 0] += workout.duration
            if workout.startDate >= weekStart {
                result.recentSeconds += workout.duration
                result.recentSessions += 1
                days.insert(calendar.startOfDay(for: workout.startDate))
            }
        }
        result.recentActiveDays = days.count
        result.entries = Category.allCases.compactMap { category in
            guard let duration = seconds[category], duration > 0 else { return nil }
            return Entry(category: category, seconds: duration, sessions: counts[category, default: 0])
        }
        return result
    }
}
