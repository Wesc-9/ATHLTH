import CoreLocation

/// Where an out-and-back route turns. Used by both the map and the route card,
/// so that the marker and the distance always describe the same place.
enum ATHLTHExploreRouteTurnPolicy {
    struct Turn {
        let index: Int
        let coordinate: CLLocationCoordinate2D
        /// Share of the travelled distance, 0...1.
        let fraction: Double
    }

    static func turn(
        in points: [CLLocationCoordinate2D], source: String?
    ) -> Turn? {
        guard points.count >= 3, points.allSatisfy(CLLocationCoordinate2DIsValid) else { return nil }
        var travelled = [0.0]
        travelled.reserveCapacity(points.count)
        for (a, b) in zip(points, points.dropFirst()) {
            travelled.append(travelled[travelled.count - 1]
                + CLLocation(latitude: a.latitude, longitude: a.longitude)
                    .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)))
        }
        guard let total = travelled.last, total.isFinite, total > 0 else { return nil }

        let index: Int
        if let measured = ATHLTHRouteDirectionGeometry.turnaroundIndex(points) {
            index = measured
        } else if (source ?? "").lowercased().contains("out_and_back") {
            // Built as out and back: the turn is halfway by definition.
            index = travelled.firstIndex { $0 >= total / 2 } ?? points.count / 2
        } else {
            return nil
        }
        guard index > 0, index < points.count - 1 else { return nil }
        return Turn(index: index, coordinate: points[index], fraction: travelled[index] / total)
    }
}
