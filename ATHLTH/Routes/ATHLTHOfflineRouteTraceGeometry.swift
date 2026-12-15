import CoreLocation
import Foundation
import MapKit

/// A guaranteed local preview of a saved route when no map tiles are
/// available. The input is *only* the locally stored route geometry.
enum ATHLTHOfflineRouteTraceGeometry {
    static func normalizedPoints(
        _ coordinates: [CLLocationCoordinate2D]
    ) -> [CGPoint] {
        let valid = coordinates.filter(CLLocationCoordinate2DIsValid)
        guard valid.count >= 2 else { return [] }

        // Scale longitudinal degrees by latitude so nearby north/south and
        // east/west movements are visually comparable at Norway's latitudes.
        let latitudes = valid.map(\.latitude)
        let centerLatitude = latitudes.reduce(0, +) / Double(valid.count)
        let longitudeFactor = max(
            0.01, abs(cos(centerLatitude * .pi / 180))
        )
        let xs = valid.map { $0.longitude * longitudeFactor }
        let ys = latitudes
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return [] }
        let spanX = maxX - minX
        let spanY = maxY - minY
        return xs.indices.map { index in
            CGPoint(
                x: spanX < 1e-10 ? 0.5 : (xs[index] - minX) / spanX,
                y: spanY < 1e-10 ? 0.5 : 1 - (ys[index] - minY) / spanY
            )
        }
    }
}


/// A common projection for both the planned path and the athlete's
/// recorded path. Using a single scale avoids misleading route shapes.
enum ATHLTHOfflineLiveRouteProjection {
    struct Projection {
        let planned: [CGPoint]
        let recorded: [CGPoint]
        let position: CGPoint?
    }

    static func project(planned: [CLLocationCoordinate2D], recorded: [CLLocationCoordinate2D],
                        position: CLLocationCoordinate2D?, size: CGSize, follow: Bool) -> Projection {
        let a = planned.filter(CLLocationCoordinate2DIsValid).map { MKMapPoint($0) }
        let b = recorded.filter(CLLocationCoordinate2DIsValid).map { MKMapPoint($0) }
        let p = position.flatMap { CLLocationCoordinate2DIsValid($0) ? MKMapPoint($0) : nil }
        let all = a + b + (p.map { [$0] } ?? [])
        guard let first = all.first, size.width > 0, size.height > 0 else {
            return Projection(planned: [], recorded: [], position: nil)
        }
        // Unwrap longitude relative to one anchor, including routes near
        // the antimeridian. MapKit's projected Y already grows southward.
        let world = MKMapSize.world.width
        func unwrap(_ x: Double) -> Double {
            let d = x - first.x
            return first.x + d - (d / world).rounded() * world
        }
        let xs = all.map { unwrap($0.x) }, ys = all.map(\.y)
        let inset = min(20.0, Double(min(size.width, size.height)) * 0.12)
        let width = max(1, Double(size.width) - 2 * inset)
        let height = max(1, Double(size.height) - 2 * inset)
        let minX = xs.min() ?? first.x, maxX = xs.max() ?? first.x
        let minY = ys.min() ?? first.y, maxY = ys.max() ?? first.y
        let cx: Double, cy: Double, scale: Double
        if follow, let p, let position {
            cx = unwrap(p.x); cy = p.y
            let metersPerPoint = max(0.000001, MKMetersPerMapPointAtLatitude(position.latitude))
            scale = min(width, height) / (600 / metersPerPoint)
        } else {
            cx = (minX + maxX) / 2; cy = (minY + maxY) / 2
            scale = min(width / max(1, maxX - minX), height / max(1, maxY - minY))
        }
        func convert(_ point: MKMapPoint) -> CGPoint {
            CGPoint(x: Double(size.width) / 2 + (unwrap(point.x) - cx) * scale,
                    y: Double(size.height) / 2 + (point.y - cy) * scale)
        }
        return Projection(planned: a.map(convert), recorded: b.map(convert), position: p.map(convert))
    }
}
