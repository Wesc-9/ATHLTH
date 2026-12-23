import Foundation

/// Everything the summary says about a finished Ghost Race. Built once from
/// recorded samples and the ghost's own timeline, then saved with the result.
struct ATHLTHGhostRaceReport: Codable, Hashable {
    struct Split: Codable, Hashable, Identifiable {
        let index: Int
        let startMeters: Double
        let endMeters: Double
        let runnerSeconds: Double
        let ghostSeconds: Double
        /// Total gap when the split ends. Positive means the runner leads.
        let gapAfterSeconds: Double

        var id: Int { index }
        var meters: Double { endMeters - startMeters }
        /// Positive means the runner was faster in this split.
        var gainSeconds: Double { ghostSeconds - runnerSeconds }
        var runnerPace: Double { runnerSeconds * 1_000 / max(meters, 1) }
        var ghostPace: Double { ghostSeconds * 1_000 / max(meters, 1) }
    }

    struct Point: Codable, Hashable {
        let meters: Double
        let gapSeconds: Double
    }

    /// The chosen digital pacer, so the same race can be run again.
    struct Setup: Codable, Hashable {
        let paceSeconds: Double
        let targetMeters: Double?
        let targetSeconds: Double?
        let plan: ATHLTHGhostPacePlan?
        /// Route or workout the ghost came from. Nil for a digital pacer.
        var sourceID: UUID? = nil
        /// Set when the source is a route with a target time.
        var strategyRaw: String? = nil
    }

    let outcome: ATHLTHSoloGhostComparison.Outcome
    /// The distance both are compared over.
    let meters: Double
    let targetMeters: Double?
    let runnerSeconds: Double
    let ghostSeconds: Double
    /// Metres between them when the runner stopped. Positive means ahead.
    let leadMeters: Double
    let splits: [Split]
    let points: [Point]
    let leadChanges: Int
    /// Share of the measured distance with a lead of at least one second.
    let shareAhead: Double
    /// Minute samples are coarser than continuous GPS.
    let usesMinuteSamples: Bool
    var setup: Setup? = nil

    var gapSeconds: Double { ghostSeconds - runnerSeconds }
    var runnerPace: Double { runnerSeconds * 1_000 / meters }
    var ghostPace: Double { ghostSeconds * 1_000 / meters }
    var largestLead: Point? { points.filter { $0.gapSeconds >= 1 }.max { $0.gapSeconds < $1.gapSeconds } }
    var largestDeficit: Point? { points.filter { $0.gapSeconds <= -1 }.min { $0.gapSeconds < $1.gapSeconds } }

    /// Whole splits only; a short last part would win or lose by chance.
    private var fullSplits: [Split] {
        guard let length = splits.first?.meters else { return [] }
        return splits.filter { $0.meters >= length * 0.9 }
    }
    var fastestSplit: Split? { fullSplits.count > 1 ? fullSplits.min { $0.runnerPace < $1.runnerPace } : nil }
    var slowestSplit: Split? { fullSplits.count > 1 ? fullSplits.max { $0.runnerPace < $1.runnerPace } : nil }
    var bestGain: Split? { splits.max { $0.gainSeconds < $1.gainSeconds }.flatMap { $0.gainSeconds >= 1 ? $0 : nil } }
    var worstLoss: Split? { splits.min { $0.gainSeconds < $1.gainSeconds }.flatMap { $0.gainSeconds <= -1 ? $0 : nil } }
    var splitsWon: Int { splits.filter { $0.gainSeconds >= 0.5 }.count }
    var splitsLost: Int { splits.filter { $0.gainSeconds <= -0.5 }.count }

    /// Gap at the halfway mark, read from the measured curve.
    var halfwayGap: Double? {
        guard points.count >= 5 else { return nil }
        return points.min { abs($0.meters - meters / 2) < abs($1.meters - meters / 2) }?.gapSeconds
    }

    struct Sample: Codable, Hashable {
        let elapsed: Double
        let meters: Double

        /// Every five seconds at first, slightly wider on very long races so
        /// a marathon stays a small recording.
        static func append(elapsed: Double, meters: Double, to track: inout [Sample], force: Bool = false) {
            guard elapsed.isFinite, meters.isFinite, elapsed > 0, meters >= 0 else { return }
            if let last = track.last {
                guard elapsed > last.elapsed, meters >= last.meters,
                      force || elapsed - last.elapsed >= max(5, elapsed / 720) else { return }
            }
            track.append(Sample(elapsed: elapsed, meters: meters))
        }
    }

    /// Returns nil for unusable input. Sparse recordings still give the
    /// overall comparison, but no invented splits.
    static func build(
        samples: [Sample], elapsed: Double, meters: Double, targetMeters: Double?,
        outcome: ATHLTHSoloGhostComparison.Outcome, leadMeters: Double,
        ghostSeconds total: Double, leadChanges: Int? = nil, usesMinuteSamples: Bool,
        ghostElapsed: (Double) -> Double
    ) -> Self? {
        guard elapsed.isFinite, meters.isFinite, total.isFinite, leadMeters.isFinite,
              elapsed >= 10, meters >= 50, total > 0 else { return nil }
        var track = [Sample(elapsed: 0, meters: 0)]
        for sample in samples where sample.elapsed.isFinite && sample.meters.isFinite {
            guard let last = track.last, sample.elapsed > last.elapsed, sample.meters >= last.meters,
                  sample.elapsed < elapsed, sample.meters < meters else { continue }
            track.append(sample)
        }
        track.append(Sample(elapsed: elapsed, meters: meters))
        let longestHole = zip(track, track.dropFirst()).map { $1.elapsed - $0.elapsed }.max() ?? .infinity
        let measured = track.count >= 5 && longestHole <= 150

        func runner(_ distance: Double) -> Double {
            guard let upper = track.firstIndex(where: { $0.meters >= distance }), upper > 0 else { return 0 }
            let a = track[upper - 1], b = track[upper]
            guard b.meters > a.meters else { return b.elapsed }
            return a.elapsed + (b.elapsed - a.elapsed) * (distance - a.meters) / (b.meters - a.meters)
        }
        // The finish always uses the verified totals, never an interpolation.
        func gap(_ distance: Double) -> Double {
            distance >= meters ? total - elapsed : ghostElapsed(distance) - runner(distance)
        }

        var splits: [Split] = []
        var points: [Point] = []
        var changes = 0
        var ahead = 0
        if measured {
            let length = meters < 3_000 ? 500.0 : 1_000.0
            var start = 0.0
            while start < meters {
                var end = min(start + length, meters)
                if meters - end < length * 0.1 { end = meters }
                let runnerEnd = end >= meters ? elapsed : runner(end)
                let ghostEnd = end >= meters ? total : ghostElapsed(end)
                splits.append(Split(index: splits.count + 1, startMeters: start, endMeters: end,
                                    runnerSeconds: runnerEnd - runner(start),
                                    ghostSeconds: ghostEnd - ghostElapsed(start),
                                    gapAfterSeconds: ghostEnd - runnerEnd))
                start = end
            }
            let count = 100
            var sign = 0
            for step in 0...count {
                let distance = meters * Double(step) / Double(count)
                let value = step == 0 ? 0 : gap(distance)
                points.append(Point(meters: distance, gapSeconds: value))
                if value >= 1 { ahead += 1 }
                let current = value >= 1 ? 1 : value <= -1 ? -1 : 0
                if current != 0 {
                    if sign != 0 && sign != current { changes += 1 }
                    sign = current
                }
            }
        }
        return Self(outcome: outcome, meters: meters, targetMeters: targetMeters,
                    runnerSeconds: elapsed, ghostSeconds: total, leadMeters: leadMeters,
                    splits: splits, points: points, leadChanges: leadChanges ?? changes,
                    shareAhead: points.isEmpty ? 0 : Double(ahead) / Double(points.count - 1),
                    usesMinuteSamples: usesMinuteSamples)
    }
}
