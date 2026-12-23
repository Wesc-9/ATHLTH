import Foundation

/// What the first card shows during a Ghost Race, on iPhone and Watch.
/// One model, so both screens always tell the same story.
struct ATHLTHGhostDuelState: Equatable {
    var opponent: String
    /// Race time and distance, without any warm-up.
    var elapsed: Double
    var meters: Double
    /// Positive means the runner is ahead. Nil while a fresh position is missing.
    var gapSeconds: Double?
    var leadMeters: Double?
    var targetMeters: Double?
    var ghostFinishSeconds: Double?
    var finished = false

    enum Leader { case runner, ghost, level }

    var leader: Leader? {
        guard let gapSeconds, gapSeconds.isFinite else { return nil }
        return gapSeconds >= 0.5 ? .runner : gapSeconds <= -0.5 ? .ghost : .level
    }

    /// The time the ghost needed to reach the place where the runner is now.
    var ghostSecondsHere: Double? {
        gapSeconds.flatMap { $0.isFinite ? max(0, elapsed + $0) : nil }
    }

    var runnerProgress: Double? {
        guard let targetMeters, targetMeters > 0, meters.isFinite else { return nil }
        return min(max(meters / targetMeters, 0), 1)
    }

    var ghostProgress: Double? {
        guard let targetMeters, targetMeters > 0, let leadMeters, leadMeters.isFinite else { return nil }
        return min(max((meters - leadMeters) / targetMeters, 0), 1)
    }

    /// Based on the average so far; too uncertain in the first 200 metres.
    var projectedFinishSeconds: Double? {
        guard let targetMeters, meters >= 200, elapsed > 0 else { return nil }
        return meters >= targetMeters ? elapsed : elapsed * targetMeters / meters
    }

    /// Average pace needed for the rest of the race to finish level. Nil when
    /// the ghost is already in, or when the pace is not realistic.
    var paceToWin: Double? {
        guard !finished, let targetMeters, let ghostFinishSeconds, targetMeters - meters >= 50 else { return nil }
        let pace = (ghostFinishSeconds - elapsed) * 1_000 / (targetMeters - meters)
        return (120...1_800).contains(pace) ? pace : nil
    }

    static func clock(_ seconds: Double) -> String {
        let value = seconds.isFinite ? max(Int(seconds.rounded(.down)), 0) : 0
        return value >= 3_600 ? String(format: "%d:%02d:%02d", value / 3_600, value / 60 % 60, value % 60)
            : String(format: "%d:%02d", value / 60, value % 60)
    }

    static func pace(_ seconds: Double) -> String {
        let value = seconds.isFinite ? max(Int(seconds.rounded()), 0) : 0
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}
