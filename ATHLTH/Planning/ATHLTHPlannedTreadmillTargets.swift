import Foundation

/// Conversion is shared by speed and pace inputs: both persist as seconds/km.
enum ATHLTHPlannedTreadmillTargets {
    static let kilometersPerMile = 1.609344
    static func displaySpeed(_ kmh: Double, measurement: MeasurementPreference) -> Double {
        measurement == .metric ? kmh : kmh / kilometersPerMile
    }
    static func canonicalSpeed(_ speed: Double, measurement: MeasurementPreference) -> Double {
        measurement == .metric ? speed : speed * kilometersPerMile
    }
    static func displayPace(_ secondsPerKm: Double, measurement: MeasurementPreference) -> Double {
        measurement == .metric ? secondsPerKm : secondsPerKm * kilometersPerMile
    }
    static func canonicalPace(_ secondsPerDisplayUnit: Double, measurement: MeasurementPreference) -> Double {
        measurement == .metric ? secondsPerDisplayUnit : secondsPerDisplayUnit / kilometersPerMile
    }

    static func pace(forSpeed kilometersPerHour: Double) -> Double {
        3_600 / min(max(kilometersPerHour, 1), 25)
    }

    static func speed(forPace secondsPerKilometer: Double) -> Double {
        min(max(3_600 / max(secondsPerKilometer, 1), 1), 25)
    }
}
