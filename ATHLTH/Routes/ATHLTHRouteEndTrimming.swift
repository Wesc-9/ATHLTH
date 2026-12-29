import CoreLocation
import Foundation

/// Leaves out the first and last part of a route, and their names, before it is
/// given to someone else. Used for messages and for the club library.
enum ATHLTHRouteEndTrimming {
    static let meters: CLLocationDistance = 250

    /// A route that is too short comes back with the same points.
    static func trimmed(_ route: TrainingRoute) -> TrainingRoute {
        var copy = route
        // Never export named endpoints when privacy settings hide them.
        copy.startName = nil
        copy.endName = nil
        guard route.coordinates.count > 4 else { return copy }

        let kept = points(route.coordinates)
        guard kept.count >= 2 else { return copy }

        copy.coordinates = kept.enumerated().map { index, point in
            RouteCoordinate(latitude: point.latitude, longitude: point.longitude,
                            altitude: point.altitude, sequence: index)
        }
        copy.distanceKilometers = zip(copy.coordinates, copy.coordinates.dropFirst())
            .reduce(0) { $0 + distance($1.0, $1.1) } / 1_000
        return copy
    }

    private static func distance(_ a: RouteCoordinate, _ b: RouteCoordinate) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private static func points(_ coordinates: [RouteCoordinate]) -> [RouteCoordinate] {
        guard coordinates.count > 2 else { return coordinates }
        var start = 0
        var walked: CLLocationDistance = 0
        while start + 1 < coordinates.count {
            walked += distance(coordinates[start], coordinates[start + 1])
            start += 1
            if walked >= meters { break }
        }
        var end = coordinates.count - 1
        walked = 0
        while end - 1 > start {
            walked += distance(coordinates[end], coordinates[end - 1])
            end -= 1
            if walked >= meters { break }
        }
        guard start < end else { return coordinates }
        return Array(coordinates[start...end])
    }
}
