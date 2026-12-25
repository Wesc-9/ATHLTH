import Foundation

/// Recording-device preference is independent of the source used for health data.
enum ATHLTHPreferredWatch: String, CaseIterable, Identifiable {
    case automatic, appleWatch, garmin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return ATHLTHLocalization.choose(english: "Automatic", norwegian: "Automatisk")
        case .appleWatch: return "Apple Watch"
        case .garmin: return "Garmin"
        }
    }
}

enum ATHLTHWatchLaunchPolicy {
    /// Never silently start on a different watch when a specific default is unavailable.
    /// An automatic preference with multiple live devices requires explicit selection.
    static func resolve(preference: ATHLTHPreferredWatch, apple: Bool, garmin: Bool) -> ATHLTHPreferredWatch? {
        switch preference {
        case .automatic:
            if apple && !garmin { return .appleWatch }
            if garmin && !apple { return .garmin }
            return nil
        case .appleWatch: return apple ? .appleWatch : nil
        case .garmin: return garmin ? .garmin : nil
        }
    }
}
