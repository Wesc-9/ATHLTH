import CoreLocation
import Foundation

/// The walk or easy jog from a chosen start to the training place.
/// The start is not always "where I am now": a workout planned for later
/// can begin at home or another place. The journey is a warm-up step.
/// It does not decide whether the workout is strength, running or anything else.
enum ATHLTHTripWarmup {
    static let minimumMeters = 80.0
    static let walkingSecondsPerKilometer = 720.0
    static let easyRunSecondsPerKilometer = 390.0
    /// On the warm-up step only. Sport classification ignores this tag.
    static let blockTag = "trip-warmup"

    struct Plan: Equatable {
        var title: String
        var walking: Bool
        var distanceMeters: Double
        var durationSeconds: TimeInterval
    }

    /// A chosen place wins. Current location is only the fallback for
    /// "where I am now", and an invalid coordinate is never a start.
    static func startCoordinate(
        chosen: CLLocationCoordinate2D?,
        current: CLLocationCoordinate2D?
    ) -> CLLocationCoordinate2D? {
        if let chosen, CLLocationCoordinate2DIsValid(chosen) { return chosen }
        if let current, CLLocationCoordinate2DIsValid(current) { return current }
        return nil
    }

    /// The route is the trip, not the venue. Walking is the warm-up.
    /// Running is the same path, chosen on that step.
    static func title(walking: Bool, norwegian: Bool) -> String {
        if norwegian {
            return walking ? "Gå til treningssted" : "Løp til treningssted"
        }
        return walking ? "Walk to the training place" : "Run to the training place"
    }

    static func plan(distanceMeters: Double, running: Bool, norwegian: Bool) -> Plan? {
        guard distanceMeters.isFinite, distanceMeters >= minimumMeters else { return nil }
        let walking = !running
        let seconds = distanceMeters / 1_000 * (walking ? walkingSecondsPerKilometer : easyRunSecondsPerKilometer)
        return Plan(
            title: title(walking: walking, norwegian: norwegian),
            walking: walking,
            distanceMeters: distanceMeters,
            durationSeconds: seconds
        )
    }
}
