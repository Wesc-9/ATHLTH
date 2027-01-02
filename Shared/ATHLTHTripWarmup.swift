import CoreLocation
import Foundation

/// The walk or easy run from a chosen start to the training place.
/// The start is not always "where I am now": a workout planned for later
/// can begin at home or another place. Strength capture cannot also record
/// that outdoor route on iPhone, so the same trip is opened in Maps instead
/// of being inserted as a block.
enum ATHLTHTripWarmup {
    static let minimumMeters = 80.0
    static let walkingSecondsPerKilometer = 720.0
    static let easyRunSecondsPerKilometer = 390.0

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

    static func title(placeName: String, norwegian: Bool) -> String {
        let name = placeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = name.isEmpty
            ? (norwegian ? "treningsstedet" : "the training place")
            : name
        return norwegian ? "Til \(place)" : "To \(place)"
    }

    static func plan(placeName: String, distanceMeters: Double, running: Bool, norwegian: Bool) -> Plan? {
        guard distanceMeters.isFinite, distanceMeters >= minimumMeters else { return nil }
        let walking = !running
        let seconds = distanceMeters / 1_000 * (walking ? walkingSecondsPerKilometer : easyRunSecondsPerKilometer)
        return Plan(
            title: title(placeName: placeName, norwegian: norwegian),
            walking: walking,
            distanceMeters: distanceMeters,
            durationSeconds: seconds
        )
    }

    /// An outdoor route inside a strength recipe stops the iPhone from starting it.
    static func keepsRouteInsideWorkout(hasStrengthExercise: Bool) -> Bool {
        !hasStrengthExercise
    }
}
