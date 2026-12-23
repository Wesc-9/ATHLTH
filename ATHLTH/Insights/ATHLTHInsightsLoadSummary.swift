import Foundation

/// The last seven days against the athlete's own normal week. Recorded time
/// only: it does not claim to measure intensity or fatigue.
struct ATHLTHInsightsLoadSummary: Equatable {
    enum Status: Equatable {
        case learning, lower, normal, higher, muchHigher
    }

    struct Bar: Identifiable, Equatable {
        let start: Date
        let seconds: Double
        let isCurrentWeek: Bool
        var id: Date { start }
    }

    let recentSeconds: Double
    /// Average of the last eight completed weeks, once three had training.
    let normalSeconds: Double?
    let bars: [Bar]

    static let minimumActiveWeeks = 3

    var ratio: Double? {
        guard let normalSeconds, normalSeconds > 0 else { return nil }
        let value = recentSeconds / normalSeconds
        return value.isFinite ? value : nil
    }

    var status: Status {
        guard let ratio else { return .learning }
        switch ratio {
        case ..<0.75: return .lower
        case 0.75...1.25: return .normal
        case 1.25...1.5: return .higher
        default: return .muchHigher
        }
    }

    static func make(review: ATHLTHTrainingWeekReview.Snapshot?, recentSeconds: Double) -> Self? {
        guard let review, review.recordedWorkoutCount > 0 else { return nil }
        // Weeks before the first recorded workout say nothing about "normal".
        let known = Array(review.weeks.suffix(8).drop(while: { $0.workouts == 0 }))
        let active = known.filter { $0.workouts > 0 }.count
        let normal = active >= minimumActiveWeeks
            ? known.reduce(0) { $0 + $1.seconds } / Double(known.count) : nil
        let bars = review.weeks.suffix(7).map {
            Bar(start: $0.start, seconds: $0.seconds, isCurrentWeek: false)
        } + [Bar(start: review.current.start, seconds: review.current.seconds, isCurrentWeek: true)]
        return Self(recentSeconds: recentSeconds, normalSeconds: normal, bars: bars)
    }
}
