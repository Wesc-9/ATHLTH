import Foundation

/// Numbers and units written in the language chosen inside ATHLTH, which can
/// differ from the language of the phone.
enum ATHLTHMetricText {
    static var locale: Locale {
        Locale(identifier: ATHLTHLocalization.isNorwegian ? "nb_NO" : "en_GB")
    }

    static func decimal(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    static func kilometers(_ value: Double, digits: Int = 1) -> String {
        decimal(value, digits: digits) + " km"
    }

    static var hourUnit: String { ATHLTHLocalization.isNorwegian ? "t" : "h" }

    /// "48 min" or "1 t 5 min".
    static func duration(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) \(hourUnit)" : "\(minutes / 60) \(hourUnit) \(rest) min"
    }

    /// "1t 5m", for narrow places.
    static func compactDuration(minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)\(hourUnit) \(minutes % 60)m" : "\(minutes) min"
    }
}
