import Foundation

enum WearableDisplayMetric: String, CaseIterable, Identifiable {
    case sleep, steps, hrv, restingHeartRate
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sleep: return ATHLTHLocalization.choose(english: "Sleep", norwegian: "Søvn")
        case .steps: return ATHLTHLocalization.choose(english: "Steps", norwegian: "Skritt")
        case .hrv: return "HRV"
        case .restingHeartRate: return ATHLTHLocalization.choose(english: "Resting heart rate", norwegian: "Hvilepuls")
        }
    }
}

enum WearableDisplayPreference: String, CaseIterable, Identifiable {
    case automatic, appleHealth, garmin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return ATHLTHLocalization.choose(english: "Automatic", norwegian: "Automatisk")
        case .appleHealth: return ATHLTHLocalization.choose(english: "Apple Health first", norwegian: "Apple Health først")
        case .garmin: return ATHLTHLocalization.choose(english: "Garmin first", norwegian: "Garmin først")
        }
    }
}

struct GarminDisplayReading: Equatable {
    let metric: WearableDisplayMetric
    let value: Double

    var sourceLabel: String { metric == .hrv ? ATHLTHLocalization.choose(english: "Garmin overnight", norwegian: "Garmin natt") : "Garmin" }
    var formattedValue: String {
        switch metric {
        case .sleep:
            let minutes = Int((value / 60).rounded())
            return "\(minutes / 60)\(ATHLTHMetricText.hourUnit) \(minutes % 60)m"
        case .steps: return Int(value.rounded(.down)).formatted()
        case .hrv: return "\(Int(value.rounded())) ms"
        case .restingHeartRate: return "\(Int(value.rounded())) bpm"
        }
    }
}

enum WearableDisplaySourcePolicy {
    /// A display choice, not a health-data write or merged readiness baseline.
    /// Garmin overnight HRV remains separately labelled. Never sum sources.
    static func garminReading(metric: WearableDisplayMetric, apple: Double?,
                              garmin: Double?, preference: WearableDisplayPreference) -> GarminDisplayReading? {
        func valid(_ value: Double?) -> Bool {
            guard let value, value.isFinite, value >= 0, value < 1_000_000_000 else { return false }
            return metric == .steps || value > 0
        }
        guard let garmin, valid(garmin) else { return nil }
        if preference != .garmin && valid(apple) { return nil }
        return GarminDisplayReading(metric: metric, value: garmin)
    }
}
