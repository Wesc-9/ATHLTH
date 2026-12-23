import CoreLocation
import Foundation

/// Keeps the Watch map on the runner, with the running direction up and most
/// of the picture showing what comes next.
enum ATHLTHRouteCamera {
    struct View: Equatable {
        var latitude: Double
        var longitude: Double
        var heading: Double
        var distance: Double

        var center: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    /// Nil when nothing worth moving the map for has changed.
    static func next(
        user: CLLocationCoordinate2D,
        courseDegrees: Double?,
        routeBearing: Double?,
        turnDistanceMeters: Double?,
        previous: View?
    ) -> View? {
        guard CLLocationCoordinate2DIsValid(user) else { return nil }
        let course = courseDegrees.flatMap { $0.isFinite && (0...360).contains($0) ? $0 : nil }
        // Standing still gives no course: keep the map as it is, do not spin it.
        var heading = course ?? previous?.heading ?? routeBearing ?? 0
        if let previous, difference(heading, previous.heading) < 12 { heading = previous.heading }
        let distance: Double = turnDistanceMeters.map { $0 <= 120 } == true ? 520 : 850
        let center = coordinate(from: user, bearing: heading, meters: distance * 0.12)
        let view = View(latitude: center.latitude, longitude: center.longitude, heading: heading, distance: distance)
        if let previous, previous.heading == heading, previous.distance == distance,
           meters(previous.center, center) < 5 { return nil }
        return view
    }

    static func difference(_ first: Double, _ second: Double) -> Double {
        abs((first - second + 540).truncatingRemainder(dividingBy: 360) - 180)
    }

    static func meters(_ first: CLLocationCoordinate2D, _ second: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: first.latitude, longitude: first.longitude)
            .distance(from: CLLocation(latitude: second.latitude, longitude: second.longitude))
    }

    static func coordinate(from start: CLLocationCoordinate2D, bearing: Double, meters: Double) -> CLLocationCoordinate2D {
        let radians = bearing * .pi / 180
        let north = meters * cos(radians) / 111_320
        let scale = max(cos(start.latitude * .pi / 180), 0.01)
        let east = meters * sin(radians) / (111_320 * scale)
        return .init(latitude: start.latitude + north, longitude: start.longitude + east)
    }

    static func bearing(from first: CLLocationCoordinate2D, to second: CLLocationCoordinate2D) -> Double {
        let scale = cos(first.latitude * .pi / 180)
        let north = second.latitude - first.latitude
        let east = (second.longitude - first.longitude) * scale
        let degrees = atan2(east, north) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}

/// The part of the route around the runner.
struct ATHLTHRouteWindow {
    var passed: [CLLocationCoordinate2D] = []
    var ahead: [CLLocationCoordinate2D] = []
    /// Set when the finish is inside the window.
    var finish: CLLocationCoordinate2D?
    /// Direction of the route from the nearest point.
    var bearing: Double?

    static func make(
        route: [CLLocationCoordinate2D], cumulativeMeters: [Double], nearestIndex: Int,
        behind: Double = 200, ahead: Double = 1_200
    ) -> ATHLTHRouteWindow {
        guard route.count >= 2, cumulativeMeters.count == route.count, route.indices.contains(nearestIndex) else { return .init() }
        let origin = cumulativeMeters[nearestIndex]
        let lower = cumulativeMeters.firstIndex { $0 >= origin - behind } ?? nearestIndex
        // One point past the limit, so a long straight still reaches the edge.
        let upper = cumulativeMeters.firstIndex { $0 > origin + ahead } ?? route.count - 1
        var window = ATHLTHRouteWindow()
        window.passed = Array(route[min(lower, nearestIndex)...nearestIndex])
        window.ahead = Array(route[nearestIndex...max(upper, nearestIndex)])
        if upper == route.count - 1 { window.finish = route.last }
        let next = cumulativeMeters.firstIndex { $0 >= origin + 25 } ?? route.count - 1
        if next > nearestIndex { window.bearing = ATHLTHRouteCamera.bearing(from: route[nearestIndex], to: route[next]) }
        return window
    }
}

/// Pressing the Digital Crown and side button together takes a screenshot and
/// also asks the workout to pause. watchOS does not say which one was meant,
/// so the first press only asks. A second press, or a tap, confirms.
struct ATHLTHSystemPauseGate {
    enum Answer { case ask, confirm, ignore }
    static let window: TimeInterval = 5
    private var askedAt: Date?

    mutating func request(at now: Date) -> Answer {
        if let askedAt {
            let age = now.timeIntervalSince(askedAt)
            // The same press can be delivered twice.
            if (0..<0.5).contains(age) { return .ignore }
            if (0.5...Self.window).contains(age) {
                self.askedAt = nil
                return .confirm
            }
        }
        askedAt = now
        return .ask
    }

    mutating func reset() { askedAt = nil }
}
