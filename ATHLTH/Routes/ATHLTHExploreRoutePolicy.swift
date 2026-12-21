import CoreLocation
import Foundation
import MapKit

/// Display-only geometry. Never replace the GPS route used for navigation,
/// training evidence or saved routes with a simplified preview.
enum ATHLTHExploreRoutePolicy {
    static func isLoop(_ points: [CLLocationCoordinate2D]) -> Bool {
        guard let first = points.first, let last = points.last,
              CLLocationCoordinate2DIsValid(first),
              CLLocationCoordinate2DIsValid(last) else { return false }
        return CLLocation(latitude: first.latitude, longitude: first.longitude)
            .distance(from: CLLocation(latitude: last.latitude,
                                       longitude: last.longitude)) < 35
    }

    /// Ramer-Douglas-Peucker with a fixed point budget: unlike a fixed stride,
    /// keeps sharp turns and switchbacks even when the data is very dense.
    static func displayPoints(
        _ points: [CLLocationCoordinate2D],
        maximum: Int
    ) -> [CLLocationCoordinate2D] {
        let valid = points.filter(CLLocationCoordinate2DIsValid)
        let budget = max(2, maximum)
        guard valid.count > budget else { return valid }

        let midLatitude = valid[valid.count / 2].latitude * .pi / 180
        let xScale = 111_320 * max(0.01, abs(cos(midLatitude)))
        let yScale = 111_132.0
        let planar = valid.map { (x: $0.longitude * xScale, y: $0.latitude * yScale) }

        func reduced(_ squaredTolerance: Double) -> [Int] {
            var kept = [Bool](repeating: false, count: valid.count)
            kept[0] = true
            kept[valid.count - 1] = true
            var stack: [(Int, Int)] = [(0, valid.count - 1)]

            while let (start, end) = stack.popLast() {
                if Task.isCancelled { return [0, valid.count - 1] }
                guard end > start + 1 else { continue }
                let a = planar[start]
                let b = planar[end]
                let dx = b.x - a.x
                let dy = b.y - a.y
                let denominator = dx * dx + dy * dy
                var maxSquared = squaredTolerance
                var best: Int?

                for index in (start + 1)..<end {
                    let candidate = planar[index]
                    let t = denominator > 0
                        ? min(1, max(0, ((candidate.x - a.x) * dx +
                                             (candidate.y - a.y) * dy) / denominator))
                        : 0
                    let deltaX = candidate.x - (a.x + t * dx)
                    let deltaY = candidate.y - (a.y + t * dy)
                    let distance = deltaX * deltaX + deltaY * deltaY
                    if distance > maxSquared {
                        maxSquared = distance
                        best = index
                    }
                }

                if let best {
                    kept[best] = true
                    stack.append((start, best))
                    stack.append((best, end))
                }
            }
            return kept.indices.filter { kept[$0] }
        }

        let xs = planar.map { $0.x }
        let ys = planar.map { $0.y }
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return [] }
        var lower = 0.0
        var upper = hypot(maxX - minX, maxY - minY) + 1
        var best = [0, valid.count - 1]

        for _ in 0..<13 {
            if Task.isCancelled { return [] }
            let middle = (lower + upper) / 2
            let indices = reduced(middle * middle)
            if indices.count > budget {
                lower = middle
            } else {
                best = indices
                upper = middle
            }
        }
        return best.map { valid[$0] }
    }

    /// Round only the painted line. Keep the original display/hit-test sample,
    /// the exact endpoints and the stored track unchanged. A short quadratic
    /// curve stays within a few metres of the original corner; hairpins and
    /// very short segments retain their exact shape.
    static func roundedPaintPoints(
        _ points: [CLLocationCoordinate2D],
        maximumCornerMeters: Double = 10
    ) -> [CLLocationCoordinate2D] {
        guard points.count >= 3, maximumCornerMeters.isFinite, maximumCornerMeters > 0,
              points.allSatisfy(CLLocationCoordinate2DIsValid) else { return points }
        var result: [CLLocationCoordinate2D] = [points[0]]
        result.reserveCapacity(points.count * 3)
        for index in 1..<(points.count - 1) {
            let a = MKMapPoint(points[index - 1])
            let b = MKMapPoint(points[index])
            let c = MKMapPoint(points[index + 1])
            let dx = b.x - a.x, dy = b.y - a.y
            let ex = c.x - b.x, ey = c.y - b.y
            let incoming = hypot(dx, dy), outgoing = hypot(ex, ey)
            let before = a.distance(to: b), after = b.distance(to: c)
            guard abs(dx) < MKMapRect.world.size.width / 2,
                  abs(ex) < MKMapRect.world.size.width / 2,
                  incoming > 0, outgoing > 0, before >= 4, after >= 4 else {
                result.append(points[index]); continue
            }
            let cosine = (dx * ex + dy * ey) / (incoming * outgoing)
            // Straight segments do not need more vertices. Keep switchbacks.
            guard cosine < 0.96, cosine > -0.85 else {
                result.append(points[index]); continue
            }
            let cut = min(maximumCornerMeters, min(before, after) * 0.20)
            let entry = MKMapPoint(x: b.x - dx * cut / before, y: b.y - dy * cut / before)
            let exit = MKMapPoint(x: b.x + ex * cut / after, y: b.y + ey * cut / after)
            let middle = MKMapPoint(x: (entry.x + 2 * b.x + exit.x) / 4,
                                    y: (entry.y + 2 * b.y + exit.y) / 4)
            result.append(contentsOf: [entry.coordinate, middle.coordinate, exit.coordinate])
        }
        result.append(points[points.count - 1])
        return result
    }

    /// A closed loop reduced to identical endpoints cannot be painted.
    /// Do not replace a visible preview with a degenerate async result.
    static func hasVisibleGeometry(_ points: [CLLocationCoordinate2D]) -> Bool {
        guard let first = points.first(where: CLLocationCoordinate2DIsValid) else { return false }
        return points.contains { point in
            CLLocationCoordinate2DIsValid(point) &&
                (point.latitude != first.latitude || point.longitude != first.longitude)
        }
    }

    /// Cheap, deterministic initial display while detailed geometry is prepared
    /// off the main actor. It never modifies the original workout track.
    static func quickDisplayPoints(_ points: [CLLocationCoordinate2D], maximum: Int) -> [CLLocationCoordinate2D] {
        let valid = points.filter(CLLocationCoordinate2DIsValid)
        let budget = max(2, maximum)
        guard valid.count > budget else { return valid }
        return (0..<budget).map { index in
            valid[Int((Double(index) * Double(valid.count - 1) / Double(budget - 1)).rounded())]
        }
    }

    static func preparedDisplayPoints(_ points: [CLLocationCoordinate2D], maximum: Int) async -> [CLLocationCoordinate2D] {
        let task = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return [CLLocationCoordinate2D]() }
            return displayPoints(points, maximum: maximum)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// This copy is used only when starting a workout in the opposite direction.
    /// The underlying saved/public route and its identity remain unchanged.
    static func reversedForWorkout(_ route: TrainingRoute) -> TrainingRoute {
        var result = route
        result.coordinates = route.coordinates.reversed().enumerated().map {
            var point = $0.element
            point.sequence = $0.offset
            return point
        }
        result.startName = route.endName
        result.endName = route.startName
        return result
    }

    struct Center: Hashable {
        let id: UUID
        let latitude: Double
        let longitude: Double
    }

    struct Cluster: Identifiable {
        let id: String
        let coordinate: CLLocationCoordinate2D
        let routeIDs: [UUID]
        var count: Int { routeIDs.count }
    }

    /// At broad zoom, replace dozens of overlapping pins/polylines with
    /// stable geographic buckets. Clustering never discards any route data.
    static func clusters(
        _ centers: [Center],
        region: MKCoordinateRegion
    ) -> [Cluster] {
        guard region.span.latitudeDelta.isFinite,
              region.span.longitudeDelta.isFinite else { return [] }
        let latitudeCell = max(0.015, region.span.latitudeDelta / 6)
        let longitudeCell = max(0.015, region.span.longitudeDelta / 6)

        var buckets: [String: [Center]] = [:]
        for item in centers where item.latitude.isFinite && item.longitude.isFinite &&
            abs(item.latitude) <= 90 && abs(item.longitude) <= 180 {
            let y = Int(floor(item.latitude / latitudeCell))
            let x = Int(floor(item.longitude / longitudeCell))
            buckets["\(x):\(y)", default: []].append(item)
        }

        return buckets.map { key, members in
            Cluster(
                id: key,
                coordinate: CLLocationCoordinate2D(
                    latitude: members.reduce(0) { $0 + $1.latitude } /
                        Double(members.count),
                    longitude: members.reduce(0) { $0 + $1.longitude } /
                        Double(members.count)
                ),
                routeIDs: members.map(\.id)
            )
        }
        .sorted { $0.id < $1.id }
    }
}
