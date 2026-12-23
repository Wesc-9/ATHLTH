import Foundation

/// How a digital pacer spreads its effort. Every shape keeps the chosen
/// average pace and therefore the exact same finish time.
struct ATHLTHGhostPacePlan: Codable, Hashable {
    enum Shape: String, Codable, CaseIterable, Identifiable {
        case even
        case negativeSplit
        case progressive
        case fastStart

        var id: String { rawValue }
    }

    var shape: Shape = .even
    /// Seconds per kilometre slower and faster than the average pace.
    var variationSeconds: Double = 10

    static let variationChoices: [Double] = [5, 10, 15, 20, 30]
}

/// The pacer's position over time. One closed-form model shared by iPhone,
/// Watch, voice and results, so they can never disagree about the lead.
struct ATHLTHSoloGhostTimeline: Equatable {
    let averagePace: Double
    /// Total race distance. Nil means an open run, which is always even.
    let totalMeters: Double?
    let shape: ATHLTHGhostPacePlan.Shape
    let variation: Double

    init?(averagePace: Double, targetMeters: Double? = nil,
          targetSeconds: Double? = nil, plan: ATHLTHGhostPacePlan? = nil) {
        guard averagePace.isFinite, (120...1_800).contains(averagePace) else { return nil }
        self.averagePace = averagePace
        let total = targetMeters ?? targetSeconds.map { $0 * 1_000 / averagePace }
        let requested = plan?.variationSeconds ?? 0
        // Keep the fastest part physically sensible for very quick targets.
        let limit = min(averagePace * 0.2, averagePace - 100)
        if let total, total.isFinite, total > 0, let plan, plan.shape != .even,
           requested.isFinite, requested > 0, limit > 0 {
            totalMeters = total
            shape = plan.shape
            variation = min(requested, limit)
        } else {
            totalMeters = total.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            shape = .even
            variation = 0
        }
    }

    init?(step: WatchRunningWorkoutStep) {
        guard let pace = step.ghostPaceSecondsPerKilometer else { return nil }
        self.init(averagePace: pace, targetMeters: step.distanceMeters,
                  targetSeconds: step.durationSeconds, plan: step.ghostPacePlan)
    }

    var totalSeconds: Double? { totalMeters.map { $0 * averagePace / 1_000 } }

    /// Seconds the ghost needs to reach a distance.
    func elapsed(atMeters meters: Double) -> Double {
        let meters = max(0, meters)
        guard shape != .even, let total = totalMeters else { return meters * averagePace / 1_000 }
        let x = min(meters, total)
        let slow = averagePace + variation
        let fast = averagePace - variation
        let inside: Double
        switch shape {
        case .even:
            inside = x * averagePace
        case .negativeSplit:
            inside = min(x, total / 2) * slow + max(0, x - total / 2) * fast
        case .fastStart:
            inside = min(x, total / 2) * fast + max(0, x - total / 2) * slow
        case .progressive:
            inside = slow * x - variation * x * x / total
        }
        return (inside + (meters - x) * averagePace) / 1_000
    }

    /// Metres the ghost has covered after a number of seconds.
    func meters(atElapsed seconds: Double) -> Double {
        let seconds = max(0, seconds)
        guard shape != .even, let total = totalMeters, let finish = totalSeconds else {
            return seconds * 1_000 / averagePace
        }
        guard seconds < finish else { return total + (seconds - finish) * 1_000 / averagePace }
        let slow = averagePace + variation
        let fast = averagePace - variation
        switch shape {
        case .even:
            return seconds * 1_000 / averagePace
        case .negativeSplit, .fastStart:
            let first = shape == .negativeSplit ? slow : fast
            let second = shape == .negativeSplit ? fast : slow
            let half = total / 2 * first / 1_000
            return seconds <= half ? seconds * 1_000 / first
                : total / 2 + (seconds - half) * 1_000 / second
        case .progressive:
            let root = max(0, slow * slow - 4 * variation / total * seconds * 1_000)
            return min(total, (slow - root.squareRoot()) * total / (2 * variation))
        }
    }

    /// The ghost's own pace at a share of the race, 0 to 1.
    func pace(atProgress progress: Double) -> Double {
        let p = min(max(progress, 0), 1)
        switch shape {
        case .even: return averagePace
        case .negativeSplit: return p < 0.5 ? averagePace + variation : averagePace - variation
        case .fastStart: return p < 0.5 ? averagePace - variation : averagePace + variation
        case .progressive: return averagePace + variation * (1 - 2 * p)
        }
    }

    func pace(atElapsed seconds: Double) -> Double {
        guard let totalMeters else { return averagePace }
        return pace(atProgress: meters(atElapsed: seconds) / totalMeters)
    }

    /// When the ghost changes gear, for shapes with one clear change.
    var shiftElapsed: Double? {
        guard shape == .negativeSplit || shape == .fastStart, let totalMeters else { return nil }
        return elapsed(atMeters: totalMeters / 2)
    }

    /// Positive means the runner is ahead.
    func lead(elapsed: Double, meters: Double) -> Double? {
        guard elapsed.isFinite, meters.isFinite, elapsed >= 0, meters >= 0 else { return nil }
        let lead = meters - self.meters(atElapsed: elapsed)
        return lead.isFinite ? lead : nil
    }

    /// Seconds between the ghost and the runner at the runner's position.
    func timeGap(elapsed: Double, meters: Double) -> Double? {
        guard elapsed.isFinite, meters.isFinite, elapsed >= 0, meters >= 0 else { return nil }
        let gap = self.elapsed(atMeters: meters) - elapsed
        return gap.isFinite ? gap : nil
    }
}
