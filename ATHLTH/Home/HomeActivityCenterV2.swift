import CoreLocation
import MapKit
import SwiftUI
import UIKit

// MARK: - Activity Center V2
//
// Home deliberately uses one premium activity card at a time. The previous
// Activity Center started several enrichment jobs and rendered realistic 3D
// MapKit snapshots for multiple workouts directly inside the Home feed. This
// replacement keeps the same workout data and detail destinations, but makes
// the Home surface deterministic, light and defensive around GPS input.

// MARK: - Outdoor card

// MARK: - Strength card

// MARK: - Generic card

// MARK: - Crash-safe route preview

enum HomeActivityRouteSanitizer {
    static func validLocations(
        _ locations: [CLLocation]
    ) -> [CLLocation] {
        locations.filter {
            isValid($0.coordinate)
        }
    }

    static func sampledCoordinates(
        from locations: [CLLocation],
        maximumCount: Int
    ) -> [CLLocationCoordinate2D] {
        sampled(
            validLocations(locations)
                .map(\.coordinate),
            maximumCount: maximumCount
        )
    }

    static func sampled(
        _ coordinates:
            [CLLocationCoordinate2D],
        maximumCount: Int
    ) -> [CLLocationCoordinate2D] {
        let valid =
            coordinates.filter(isValid)

        guard maximumCount > 1,
              valid.count > maximumCount
        else {
            return valid
        }

        let lastIndex = valid.count - 1
        let step =
            Double(lastIndex) /
            Double(maximumCount - 1)

        return (0..<maximumCount).map {
            index in

            valid[
                min(
                    Int(
                        (
                            Double(index) *
                            step
                        )
                        .rounded()
                    ),
                    lastIndex
                )
            ]
        }
    }

    static func isValid(
        _ coordinate:
            CLLocationCoordinate2D
    ) -> Bool {
        coordinate.latitude.isFinite &&
        coordinate.longitude.isFinite &&
        CLLocationCoordinate2DIsValid(
            coordinate
        )
    }
}

@MainActor
final class
    HomeActivityRouteSnapshotRendererV2 {
    static let shared =
        HomeActivityRouteSnapshotRendererV2()

    private let cache =
        NSCache<NSString, UIImage>()

    private init() {
        // Home only ever needs a handful of recent previews. Keep this cache
        // deliberately small so Activity Center cannot become a scrolling
        // memory sink.
        cache.countLimit = 3
        cache.totalCostLimit =
            3 * 1_024 * 1_024
    }

    func clearCache() {
        cache.removeAllObjects()
    }

    static func cacheKey(
        coordinates:
            [CLLocationCoordinate2D]
    ) -> String {
        let sampled =
            HomeActivityRouteSanitizer.sampled(
                coordinates,
                maximumCount: 12
            )

        guard !sampled.isEmpty else {
            return "activity-v4-gold-empty"
        }

        return "activity-v4-gold|" +
            sampled.map {
                String(
                    format: "%.4f,%.4f",
                    $0.latitude,
                    $0.longitude
                )
            }
            .joined(separator: "|")
    }

    func image(
        coordinates:
            [CLLocationCoordinate2D]
    ) async -> UIImage? {
        let points =
            HomeActivityRouteSanitizer.sampled(
                coordinates,
                maximumCount: 96
            )

        guard points.count >= 2,
              !Task.isCancelled
        else {
            return nil
        }

        let key =
            Self.cacheKey(
                coordinates: points
            ) as NSString

        if let cached =
            cache.object(forKey: key) {
            return cached
        }

        let size =
            CGSize(
                width: 360,
                height: 210
            )

        let options =
            MKMapSnapshotter.Options()
        options.size = size
        options.scale = 1.25
        options.region =
            Self.safeRegion(
                for: points
            )
        options.traitCollection =
            UITraitCollection(
                userInterfaceStyle: .light
            )

        // A muted standard snapshot gives geographic context without the
        // visual weight, memory pressure and GPU cost of an interactive map.
        let configuration =
            MKStandardMapConfiguration(
                elevationStyle: .flat,
                emphasisStyle: .muted
            )
        configuration.showsTraffic = false
        configuration.pointOfInterestFilter =
            .excludingAll
        options.preferredConfiguration =
            configuration

        do {
            let snapshot =
                try await MKMapSnapshotter(
                    options: options
                )
                .start()

            guard !Task.isCancelled else {
                return nil
            }

            let format =
                UIGraphicsImageRendererFormat
                    .default()
            format.scale = 1.25
            format.opaque = true

            let renderer =
                UIGraphicsImageRenderer(
                    size: size,
                    format: format
                )

            let rendered =
                renderer.image { context in
                    snapshot.image.draw(
                        in: CGRect(
                            origin: .zero,
                            size: size
                        )
                    )

                    let overlay =
                        UIColor.white
                            .withAlphaComponent(
                                0.08
                            )
                    overlay.setFill()
                    context.cgContext.fill(
                        CGRect(
                            origin: .zero,
                            size: size
                        )
                    )

                    Self.drawRoute(
                        points,
                        on: snapshot
                    )
                }

            guard !Task.isCancelled else {
                return nil
            }

            let cost =
                Int(
                    rendered.size.width *
                    rendered.size.height *
                    rendered.scale *
                    rendered.scale *
                    4
                )

            cache.setObject(
                rendered,
                forKey: key,
                cost: cost
            )

            return rendered
        } catch {
            return nil
        }
    }

    private static func safeRegion(
        for points:
            [CLLocationCoordinate2D]
    ) -> MKCoordinateRegion {
        guard let first = points.first
        else {
            return MKCoordinateRegion(
                center:
                    CLLocationCoordinate2D(
                        latitude: 63.4305,
                        longitude: 10.3951
                    ),
                span:
                    MKCoordinateSpan(
                        latitudeDelta: 0.08,
                        longitudeDelta: 0.08
                    )
            )
        }

        var minLatitude = first.latitude
        var maxLatitude = first.latitude
        var minLongitude = first.longitude
        var maxLongitude = first.longitude

        for point in points.dropFirst() {
            minLatitude =
                min(
                    minLatitude,
                    point.latitude
                )
            maxLatitude =
                max(
                    maxLatitude,
                    point.latitude
                )
            minLongitude =
                min(
                    minLongitude,
                    point.longitude
                )
            maxLongitude =
                max(
                    maxLongitude,
                    point.longitude
                )
        }

        let center =
            CLLocationCoordinate2D(
                latitude:
                    (minLatitude +
                     maxLatitude) / 2,
                longitude:
                    (minLongitude +
                     maxLongitude) / 2
            )

        let latitudeDelta =
            min(
                max(
                    (
                        maxLatitude -
                        minLatitude
                    ) * 1.55,
                    0.008
                ),
                90
            )

        let longitudeDelta =
            min(
                max(
                    (
                        maxLongitude -
                        minLongitude
                    ) * 1.55,
                    0.008
                ),
                180
            )

        return MKCoordinateRegion(
            center: center,
            span:
                MKCoordinateSpan(
                    latitudeDelta:
                        latitudeDelta,
                    longitudeDelta:
                        longitudeDelta
                )
        )
    }

    private static func drawRoute(
        _ points:
            [CLLocationCoordinate2D],
        on snapshot:
            MKMapSnapshotter.Snapshot
    ) {
        let renderedPoints =
            points.map {
                snapshot.point(for: $0)
            }

        guard renderedPoints.count >= 2
        else {
            return
        }

        let path = UIBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        for (
            index,
            point
        ) in renderedPoints.enumerated() {
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }

        // ATHLTH route ribbon: soft shadow, white separation and a single
        // calm accent line. It stays readable without implying pace zones.
        UIColor.black
            .withAlphaComponent(0.18)
            .setStroke()
        path.lineWidth = 11
        path.stroke()

        UIColor.white
            .withAlphaComponent(0.96)
            .setStroke()
        path.lineWidth = 7
        path.stroke()

        // Warm, restrained metallic-gold route is an appearance-only change.
        // Coordinates, path geometry and user activity data are untouched.
        UIColor(
            red: 0.69,
            green: 0.48,
            blue: 0.20,
            alpha: 1
        )
        .setStroke()
        path.lineWidth = 4.5
        path.stroke()

        drawStart(
            renderedPoints.first
        )
        drawCourseMarker(
            renderedPoints[
                renderedPoints.count / 2
            ]
        )
        drawFinish(
            renderedPoints.last
        )
    }

    private static func drawStart(
        _ point: CGPoint?
    ) {
        guard let point else {
            return
        }

        UIColor.white.setFill()
        UIBezierPath(
            ovalIn: CGRect(
                x: point.x - 8,
                y: point.y - 8,
                width: 16,
                height: 16
            )
        )
        .fill()

        UIColor(
            red: 0.73,
            green: 0.52,
            blue: 0.25,
            alpha: 1
        )
        .setFill()

        UIBezierPath(
            ovalIn: CGRect(
                x: point.x - 4.5,
                y: point.y - 4.5,
                width: 9,
                height: 9
            )
        )
        .fill()
    }

    private static func drawCourseMarker(
        _ point: CGPoint
    ) {
        let outer =
            UIBezierPath()
        outer.move(
            to: CGPoint(
                x: point.x,
                y: point.y - 7
            )
        )
        outer.addLine(
            to: CGPoint(
                x: point.x + 7,
                y: point.y
            )
        )
        outer.addLine(
            to: CGPoint(
                x: point.x,
                y: point.y + 7
            )
        )
        outer.addLine(
            to: CGPoint(
                x: point.x - 7,
                y: point.y
            )
        )
        outer.close()

        UIColor.white
            .withAlphaComponent(0.98)
            .setFill()
        outer.fill()

        let inner =
            UIBezierPath()
        inner.move(
            to: CGPoint(
                x: point.x,
                y: point.y - 4
            )
        )
        inner.addLine(
            to: CGPoint(
                x: point.x + 4,
                y: point.y
            )
        )
        inner.addLine(
            to: CGPoint(
                x: point.x,
                y: point.y + 4
            )
        )
        inner.addLine(
            to: CGPoint(
                x: point.x - 4,
                y: point.y
            )
        )
        inner.close()

        UIColor(
            red: 0.34,
            green: 0.25,
            blue: 0.17,
            alpha: 1
        )
        .setFill()
        inner.fill()
    }

    private static func drawFinish(
        _ point: CGPoint?
    ) {
        guard let point else {
            return
        }

        UIColor.white.setFill()
        UIBezierPath(
            ovalIn: CGRect(
                x: point.x - 8,
                y: point.y - 8,
                width: 16,
                height: 16
            )
        )
        .fill()

        UIColor.black
            .withAlphaComponent(0.90)
            .setFill()
        UIBezierPath(
            ovalIn: CGRect(
                x: point.x - 5,
                y: point.y - 5,
                width: 10,
                height: 10
            )
        )
        .fill()
    }

    private static func interpolate(
        _ from: UIColor,
        _ to: UIColor,
        fraction: CGFloat
    ) -> UIColor {
        let t =
            min(max(fraction, 0), 1)

        var fr: CGFloat = 0
        var fg: CGFloat = 0
        var fb: CGFloat = 0
        var fa: CGFloat = 0
        var tr: CGFloat = 0
        var tg: CGFloat = 0
        var tb: CGFloat = 0
        var ta: CGFloat = 0

        guard from.getRed(
                &fr,
                green: &fg,
                blue: &fb,
                alpha: &fa
              ),
              to.getRed(
                &tr,
                green: &tg,
                blue: &tb,
                alpha: &ta
              )
        else {
            return from
        }

        return UIColor(
            red:
                fr + (tr - fr) * t,
            green:
                fg + (tg - fg) * t,
            blue:
                fb + (tb - fb) * t,
            alpha:
                fa + (ta - fa) * t
        )
    }
}

// MARK: - Metrics

private struct HomeActivityPaceRange {
    let fast: Double
    let average: Double
    let slow: Double
}

private extension WorkoutActivity {
    var isActivityCenterOutdoor: Bool {
        switch self {
        case .running,
             .walking,
             .cycling,
             .hiking:
            return true
        default:
            return false
        }
    }
}


// MARK: - Compact Home activity strip
