import Foundation

/// How long one participant can expect to spend on a competition exercise.
/// Only a time limit set by the rules is exact; everything else is a rough
/// planning figure, shown with "Ca." and never used for scoring.
enum ATHLTHCompetitionTimeEstimate {
    struct Value: Equatable {
        let seconds: Int
        let exact: Bool

        var minutes: Int { max(1, (seconds + 59) / 60) }
    }

    /// Warm-up sets and rest around one maximal lift.
    static let maximalLiftSeconds = 300
    /// Getting ready, one set and recovery.
    static let setSeconds = 180
    static let runningSecondsPerKM = 360
    static let walkingSecondsPerKM = 720
    /// Used when the rules give neither a time limit nor a distance.
    static let openCardioSeconds = 900

    static func value(for draft: ATHLTHCompetitionMeasureDraft) -> Value {
        let attempts = max(1, draft.attempts)
        if let known = draft.knownAttemptSeconds {
            return Value(seconds: known * attempts, exact: true)
        }
        let one: Int
        switch draft.measure {
        case .heaviest, .heaviestForReps, .relativeStrength:
            one = maximalLiftSeconds
        case .mostReps, .repsAtWeight, .repsInTime, .volume, .holdTime, .fastestReps:
            one = setSeconds
        default:
            one = draft.measure.needsDistance
                ? cardioSeconds(meters: Double(draft.distanceMeters), walking: draft.activity == .walking)
                : openCardioSeconds
        }
        return Value(seconds: one * attempts, exact: false)
    }

    /// A saved route, using the same pace as an ordinary run or walk.
    /// The figure is planning only and is never a result.
    static func route(kilometers: Double, walking: Bool) -> Value? {
        guard kilometers.isFinite, kilometers > 0, kilometers <= 500 else { return nil }
        return Value(seconds: cardioSeconds(meters: kilometers * 1_000, walking: walking), exact: false)
    }

    /// A library exercise added with its own result target and one attempt.
    static func value(metric: String, targetValue: Double?, walking: Bool) -> Value? {
        let target = targetValue.flatMap { $0.isFinite && $0 > 0 && $0 <= 500_000 ? $0 : nil }
        switch metric {
        case "duration":
            return target.map { Value(seconds: Int($0.rounded(.up)), exact: true) }
        case "distance":
            return target.map { Value(seconds: cardioSeconds(meters: $0, walking: walking), exact: false) }
        case "repetitions", "time":
            return Value(seconds: setSeconds, exact: false)
        default:
            return nil
        }
    }

    private static func cardioSeconds(meters: Double, walking: Bool) -> Int {
        let pace = walking ? walkingSecondsPerKM : runningSecondsPerKM
        return max(60, Int((meters / 1_000 * Double(pace)).rounded(.up)))
    }
}
