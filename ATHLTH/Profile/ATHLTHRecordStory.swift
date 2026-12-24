import Foundation

/// How a record is written, how much it beat the previous one, and the next
/// natural target. Built only from measured values, never from a guess.
enum ATHLTHRecordFormat {
    static func distance(_ meters: Double, digits: Int = 1) -> String {
        let kilometers = meters / 1_000
        switch digits {
        case 0: return ATHLTHLocalization.format(english: "%.0f km", norwegian: "%.0f km", kilometers)
        case 1: return ATHLTHLocalization.format(english: "%.1f km", norwegian: "%.1f km", kilometers)
        default: return ATHLTHLocalization.format(english: "%.2f km", norwegian: "%.2f km", kilometers)
        }
    }

    static func duration(_ seconds: Double) -> String {
        let total = Int((seconds / 60).rounded())
        let hours = total / 60
        let minutes = total % 60
        guard hours > 0 else { return "\(minutes) min" }
        return ATHLTHLocalization.choose(english: "\(hours)h \(minutes)m", norwegian: "\(hours) t \(minutes) min")
    }

    /// A difference between two times, such as "9 sec" or "1 min 12 sec".
    static func gap(_ seconds: Int) -> String {
        let unit = ATHLTHLocalization.choose(english: "sec", norwegian: "sek")
        guard seconds >= 60 else { return "\(seconds) \(unit)" }
        return seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(seconds % 60) \(unit)"
    }
}

extension HealthPersonalRecordKind {
    enum Measure {
        case time, pace, distance, duration, climbing, calories, steps
    }

    var measure: Measure {
        switch self {
        case .fastest400M, .fastest800M, .fastest1K, .fastestMile, .fastest3K, .fastest5K, .fastest10K,
             .fastest15K, .fastest10Mile, .fastestHalfMarathon, .fastestMarathon:
            return .time
        case .bestRunningAveragePace, .fastestFiveMinutePace, .fastestTenMinutePace, .bestWalkingAveragePace:
            return .pace
        case .longestRun, .longestRide, .longestWalkOrHike, .longestSwim:
            return .distance
        case .mostRunningElevationGain:
            return .climbing
        case .mostActiveCalories:
            return .calories
        case .mostStepsInWorkout:
            return .steps
        case .longestRunningDuration, .longestWorkout, .longestStrengthWorkout, .longestHIITWorkout,
             .longestRowingWorkout, .longestEllipticalWorkout, .longestStairClimbingWorkout,
             .longestYogaWorkout, .longestCoreWorkout:
            return .duration
        }
    }
}

extension HealthPersonalRecord {
    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    /// Nil when there was no earlier result, or the difference is too small to see.
    var improvementText: String? {
        guard let previousValue, previousValue.isFinite, previousValue > 0, value.isFinite else { return nil }
        let lowerIsBetter = kind.measure == .time || kind.measure == .pace
        let gain = lowerIsBetter ? previousValue.rounded() - value.rounded() : value - previousValue
        guard gain > 0 else { return nil }
        switch kind.measure {
        case .time:
            let gap = ATHLTHRecordFormat.gap(Int(gain))
            return tr("\(gap) faster than your last record", "\(gap) raskere enn forrige rekord")
        case .pace:
            let gap = ATHLTHRecordFormat.gap(Int(gain))
            return tr("\(gap) per km faster than your last record", "\(gap) per km raskere enn forrige rekord")
        case .distance:
            guard gain >= 50 else { return nil }
            let gap = gain < 950 ? "\(Int((gain / 10).rounded()) * 10) m" : ATHLTHRecordFormat.distance(gain)
            return tr("\(gap) longer than your last record", "\(gap) lengre enn forrige rekord")
        case .duration:
            guard gain >= 30 else { return nil }
            let gap = ATHLTHRecordFormat.duration(gain)
            return tr("\(gap) longer than your last record", "\(gap) lengre enn forrige rekord")
        case .climbing, .calories, .steps:
            guard gain >= 1 else { return nil }
            let gap = with(value: gain).formattedValue
            return tr("\(gap) more than your last record", "\(gap) mer enn forrige rekord")
        }
    }

    /// The next round number, close enough to be worth trying.
    var nextTargetValue: Double? {
        guard value.isFinite, value > 0 else { return nil }
        func below(_ step: Double) -> Double? {
            let next = ((value.rounded() / step).rounded(.up) - 1) * step
            return next > 0 ? next : nil
        }
        func above(_ step: Double) -> Double { ((value / step).rounded(.down) + 1) * step }
        switch kind.measure {
        case .time:
            if value < 180 { return below(5) }
            if value < 600 { return below(15) }
            if value < 3_600 { return below(60) }
            return below(value < 10_800 ? 300 : 900)
        case .pace: return below(5)
        case .distance:
            if kind == .longestSwim { return above(500) }
            if value < 20_000 { return above(1_000) }
            return above(value < 50_000 ? 5_000 : 10_000)
        case .duration: return above(value < 10_800 ? 900 : 1_800)
        case .climbing: return above(value < 500 ? 50 : 100)
        case .calories: return above(50)
        case .steps: return above(1_000)
        }
    }

    var nextTargetText: String? {
        guard let next = nextTargetValue else { return nil }
        switch kind.measure {
        case .time, .pace:
            let text = with(value: next).formattedValue
            return tr("Next target: under \(text)", "Neste mål: under \(text)")
        case .distance:
            let whole = next.truncatingRemainder(dividingBy: 1_000) == 0
            let text = ATHLTHRecordFormat.distance(next, digits: whole ? 0 : 1)
            return tr("Next target: \(text)", "Neste mål: \(text)")
        default:
            let text = with(value: next).formattedValue
            return tr("Next target: \(text)", "Neste mål: \(text)")
        }
    }

    private func with(value: Double) -> HealthPersonalRecord {
        .init(kind: kind, value: value, date: date)
    }
}
