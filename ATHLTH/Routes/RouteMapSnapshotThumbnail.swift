import ImageIO
import MapKit
import Supabase
import SwiftUI
import UIKit

/// Shared, geometry-only route direction hints for maps and map thumbnails.
/// A closed loop is NOT assumed to be an out-and-back: the return path must
/// substantially overlap the outbound path before a turnaround is shown.
enum ATHLTHRouteDirectionGeometry {
    struct Arrow: Identifiable {
        let id: Int
        let coordinate: CLLocationCoordinate2D
        let bearingDegrees: Double
        let returning: Bool
    }

    static func turnaroundIndex(
        _ coordinates: [CLLocationCoordinate2D]
    ) -> Int? {
        guard coordinates.count >= 6,
              coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else { return nil }
        let locations = coordinates.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
        }
        guard let first = locations.first, let last = locations.last,
              first.distance(from: last) <= 110 else { return nil }
        var pathLength = 0.0
        for i in 1..<locations.count {
            pathLength += locations[i].distance(from: locations[i - 1])
        }
        guard pathLength >= 450 else { return nil }
        guard let farthest = locations.indices.max(by: {
            first.distance(from: locations[$0]) <
            first.distance(from: locations[$1])
        }), farthest > 2, farthest < locations.count - 3 else { return nil }
        let farDistance = first.distance(from: locations[farthest])
        guard farDistance >= 160 else { return nil }

        // Compare a small number of outbound samples against the reverse
        // leg, not against the entire path. Crossings in a loop do not count.
        let strideOut = max(1, farthest / 12)
        let strideReturn = max(1, (locations.count - farthest) / 180)
        let samples = Array(stride(from: 1, through: farthest - 1, by: strideOut))
        guard samples.count >= 3 else { return nil }
        let overlaps = samples.filter { outboundIndex in
            stride(from: farthest + 1, through: locations.count - 1,
                   by: strideReturn).contains { returnIndex in
                locations[outboundIndex].distance(from: locations[returnIndex]) <= 40
            }
        }
        return Double(overlaps.count) / Double(samples.count) >= 0.6
            ? farthest : nil
    }

    static func arrows(
        for coordinates: [CLLocationCoordinate2D]
    ) -> [Arrow] {
        guard coordinates.count >= 3,
              coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else { return [] }
        return arrows(for: coordinates, knownTurnaround: turnaroundIndex(coordinates))
    }

    fileprivate static func arrows(
        for coordinates: [CLLocationCoordinate2D], knownTurnaround turn: Int?
    ) -> [Arrow] {
        guard coordinates.count >= 3 else { return [] }
        let indices: [(Int, Bool)] = {
            if let turn {
                // Space the markers along different legs so two overlapping
                // road geometries are still readable on a small preview.
                return [
                    (max(1, turn / 4), false),
                    (min(coordinates.count - 2,
                         turn + max(1, (coordinates.count - turn) / 3)), true)
                ]
            }
            return [(max(1, coordinates.count / 3), false),
                    (min(coordinates.count - 2, coordinates.count * 2 / 3), false)]
        }()
        return indices.enumerated().map { index, entry in
            let position = entry.0
            let from = coordinates[position]
            let to = coordinates[min(position + 1, coordinates.count - 1)]
            let fromLat = from.latitude * .pi / 180
            let toLat = to.latitude * .pi / 180
            let delta = (to.longitude - from.longitude) * .pi / 180
            let y = sin(delta) * cos(toLat)
            let x = cos(fromLat) * sin(toLat) -
                sin(fromLat) * cos(toLat) * cos(delta)
            return Arrow(
                id: index,
                coordinate: from,
                bearingDegrees: atan2(y, x) * 180 / .pi,
                returning: entry.1
            )
        }
    }
}

@MainActor
enum RouteMapSnapshotCache {
    private static let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        // Enough for recently scrolled tiles, while capping decoded memory.
        cache.countLimit = 32
        cache.totalCostLimit = 24 * 1_024 * 1_024
        return cache
    }()

    // Coalesce identical thumbnails and limit simultaneous expensive
    // MapKit snapshots. Scroll cells can disappear without starting more
    // than two renders in parallel on the main actor.
    private struct PendingRender {
        let token: UUID
        let task: Task<UIImage?, Never>
    }
    private static var pending: [String: PendingRender] = [:]
    private static var activeRenders = 0
    private static var scrollingOwners: Set<UUID> = []

    static func setScrolling(_ scrolling: Bool, owner: UUID) {
        if scrolling {
            let wasIdle = scrollingOwners.isEmpty
            scrollingOwners.insert(owner)
            if wasIdle {
                // MapKit snapshot tasks must not draw long routes on the
                // main actor during an active scroll animation.
                for render in pending.values { render.task.cancel() }
                pending.removeAll()
            }
        } else {
            scrollingOwners.remove(owner)
        }
    }

    private final class TraceBox: NSObject {
        let points: [CGPoint]
        init(_ points: [CGPoint]) { self.points = points }
    }
    private static let traces: NSCache<NSString, TraceBox> = {
        let cache = NSCache<NSString, TraceBox>()
        cache.countLimit = 100
        return cache
    }()

    static func tracePoints(for route: TrainingRoute, key: String) -> [CGPoint] {
        let id = key as NSString
        if let cached = traces.object(forKey: id) { return cached.points }
        let coordinates = route.coordinates.sorted { $0.sequence < $1.sequence }
            .map(\.coordinate)
        // The canonical GPS track stays intact. This only limits work needed
        // to draw a small placeholder while map tiles load.
        let strideBy = max(1, (coordinates.count + 239) / 240)
        var sampled = Swift.stride(from: 0, to: coordinates.count, by: strideBy)
            .map { coordinates[$0] }
        if let last = coordinates.last, coordinates.count > 1,
           sampled.last?.latitude != last.latitude ||
           sampled.last?.longitude != last.longitude {
            sampled.append(last)
        }
        let points = ATHLTHOfflineRouteTraceGeometry.normalizedPoints(sampled)
        traces.setObject(TraceBox(points), forKey: id)
        return points
    }

    // Small previews do not benefit from full 3x device pixel density.
    // A 2x cap cuts decoded pixel memory and rendering work on 3x screens.
    private static var thumbnailScale: CGFloat {
        min(UIScreen.main.scale, 2)
    }

    private static func cacheImage(_ image: UIImage, key: NSString) {
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height }
            ?? Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        images.setObject(image, forKey: key, cost: cost)
    }

    private static var generation: UInt64 = 0

    static func clearCache() {
        generation &+= 1
        for render in pending.values { render.task.cancel() }
        pending.removeAll()
        traces.removeAllObjects()
        images.removeAllObjects()
    }

    static func cachedImage(requestID: String) -> UIImage? {
        images.object(forKey: requestID as NSString)
    }

    /// Immediate raster for the workout editor, shown until the map is ready
    /// and kept when the phone is offline. Never requests MapKit tiles.
    static func workoutTraceImage(for route: TrainingRoute, requestID: String) -> UIImage? {
        let key = requestID + "|workout-trace"
        if let image = cachedImage(requestID: key) { return image }
        let coordinates = route.coordinates.sorted { $0.sequence < $1.sequence }.map(\.coordinate)
        let strideBy = max(1, (coordinates.count + 239) / 240)
        var sampled = Swift.stride(from: 0, to: coordinates.count, by: strideBy).map { coordinates[$0] }
        if let last = coordinates.last, coordinates.count > 1 { sampled.append(last) }
        let side: CGFloat = 88
        let points = ATHLTHOfflineLiveRouteProjection.project(
            planned: sampled, recorded: [], position: nil,
            size: CGSize(width: side, height: side), follow: false
        ).planned
        guard points.count >= 2 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let cg = context.cgContext
            cg.setStrokeColor(UIColor(red: 0.19, green: 0.29, blue: 0.38, alpha: 1).cgColor)
            cg.setLineWidth(4)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            let pixelPoints = points
            cg.addLines(between: pixelPoints)
            cg.strokePath()
            if let start = pixelPoints.first, let end = pixelPoints.last {
                cg.setFillColor(UIColor(red: 0.19, green: 0.29, blue: 0.38, alpha: 1).cgColor)
                cg.fillEllipse(in: CGRect(x: start.x - 3, y: start.y - 3, width: 6, height: 6))
                cg.setFillColor(UIColor(red: 0.69, green: 0.45, blue: 0.19, alpha: 1).cgColor)
                cg.fillEllipse(in: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6))
            }
        }
        cacheImage(image, key: key as NSString)
        return image
    }

    private static func validPreviewSize(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite &&
            size.width > 0 && size.height > 0
    }

    static func image(
        for route: TrainingRoute,
        size: CGSize,
        requestID: String,
        compact: Bool = false
    ) async -> UIImage? {
        guard validPreviewSize(size), !Task.isCancelled else { return nil }
        if let cached = cachedImage(requestID: requestID) { return cached }
        guard scrollingOwners.isEmpty else { return nil }
        if let running = pending[requestID] { return await running.task.value }

        let token = UUID()
        let task = Task { await render(route: route, size: size, requestID: requestID, compact: compact) }
        pending[requestID] = PendingRender(token: token, task: task)
        let result = await task.value
        if pending[requestID]?.token == token {
            pending.removeValue(forKey: requestID)
        }
        return result
    }

    private static func render(
        route: TrainingRoute,
        size: CGSize,
        requestID: String,
        compact: Bool
    ) async -> UIImage? {
        // Avoid several MapKit instances allocating and compositing images
        // during a single scroll frame. Awaiting yields instead of blocking.
        while activeRenders >= 2 {
            if Task.isCancelled || !scrollingOwners.isEmpty { return nil }
            try? await Task.sleep(nanoseconds: 70_000_000)
        }
        guard !Task.isCancelled, scrollingOwners.isEmpty else { return nil }
        activeRenders += 1
        defer { activeRenders -= 1 }

        if let cached = cachedImage(requestID: requestID) { return cached }
        let signpost = ATHLTHPerformance.begin("RouteThumbnailRender")
        defer { ATHLTHPerformance.end("RouteThumbnailRender", id: signpost) }
        let requestedGeneration = generation
        let coordinates = route.coordinates.sorted { $0.sequence < $1.sequence }
            .map(\.coordinate)
        guard coordinates.count >= 2,
              coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else { return nil }

        let options = MKMapSnapshotter.Options()
        options.region = region(for: coordinates)
        options.size = size
        options.scale = thumbnailScale
        options.mapType = .standard
        options.showsBuildings = false
        options.pointOfInterestFilter = .excludingAll
        if compact {
            options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        }

        do {
            let snapshot = try await MKMapSnapshotter(options: options).start()
            guard !Task.isCancelled, scrollingOwners.isEmpty else { return nil }
            let rendered = drawRoute(coordinates, on: snapshot, size: size, compact: compact)
            guard requestedGeneration == generation else { return nil }
            cacheImage(rendered, key: requestID as NSString)
            return rendered
        } catch {
            return nil
        }
    }

    static func image(
        for coordinates: [CLLocationCoordinate2D],
        size: CGSize,
        requestID: String
    ) async -> UIImage? {
        guard validPreviewSize(size), !Task.isCancelled else { return nil }
        let key = requestID as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard coordinates.count >= 2, scrollingOwners.isEmpty,
              coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else { return nil }
        if let running = pending[requestID] { return await running.task.value }
        let token = UUID()
        let task = Task { await renderCoordinates(coordinates, size: size, requestID: requestID) }
        pending[requestID] = PendingRender(token: token, task: task)
        let result = await task.value
        if pending[requestID]?.token == token { pending.removeValue(forKey: requestID) }
        return result
    }

    private static func renderCoordinates(
        _ coordinates: [CLLocationCoordinate2D], size: CGSize, requestID: String
    ) async -> UIImage? {
        let key = requestID as NSString
        // Coordinate-only thumbnails share the same two-render budget.
        while activeRenders >= 2 {
            if Task.isCancelled || !scrollingOwners.isEmpty { return nil }
            try? await Task.sleep(nanoseconds: 70_000_000)
        }
        guard !Task.isCancelled, scrollingOwners.isEmpty else { return nil }
        activeRenders += 1
        defer { activeRenders -= 1 }
        if let cached = images.object(forKey: key) { return cached }
        let signpost = ATHLTHPerformance.begin("CoordinateThumbnailRender")
        defer { ATHLTHPerformance.end("CoordinateThumbnailRender", id: signpost) }
        let currentGeneration = generation
        let options = MKMapSnapshotter.Options()
        options.region = region(for: coordinates)
        options.size = size
        options.scale = thumbnailScale
        options.mapType = .standard
        options.showsBuildings = false
        options.pointOfInterestFilter = .excludingAll
        do {
            let snapshot = try await MKMapSnapshotter(options: options).start()
            guard !Task.isCancelled, scrollingOwners.isEmpty else { return nil }
            let rendered = drawRoute(coordinates, on: snapshot, size: size)
            guard currentGeneration == generation else { return nil }
            cacheImage(rendered, key: key)
            return rendered
        } catch { return nil }
    }

    /// Static point preview shares the route thumbnail cache and render budget.
    /// The caller supplies an explicitly saved meeting coordinate, never GPS.
    static func meetingPointImage(latitude: Double, longitude: Double) async -> UIImage? {
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        let requestID = "meeting-point-v1:\(latitude.bitPattern):\(longitude.bitPattern)"
        if let cached = cachedImage(requestID: requestID) { return cached }
        if let running = pending[requestID] { return await running.task.value }
        guard scrollingOwners.isEmpty else { return nil }
        let token = UUID()
        let task = Task { await renderMeetingPoint(coordinate, requestID: requestID) }
        pending[requestID] = PendingRender(token: token, task: task)
        let result = await task.value
        if pending[requestID]?.token == token { pending.removeValue(forKey: requestID) }
        return result
    }

    private static func renderMeetingPoint(
        _ coordinate: CLLocationCoordinate2D, requestID: String
    ) async -> UIImage? {
        while activeRenders >= 2 {
            guard !Task.isCancelled, scrollingOwners.isEmpty else { return nil }
            try? await Task.sleep(nanoseconds: 70_000_000)
        }
        guard !Task.isCancelled, scrollingOwners.isEmpty else { return nil }
        if let cached = cachedImage(requestID: requestID) { return cached }
        activeRenders += 1
        defer { activeRenders -= 1 }
        let requestedGeneration = generation
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: coordinate,
            latitudinalMeters: 650, longitudinalMeters: 1_500)
        options.size = CGSize(width: 420, height: 168)
        options.scale = thumbnailScale
        options.mapType = .standard
        options.showsBuildings = false
        options.pointOfInterestFilter = .excludingAll
        do {
            let snapshot = try await MKMapSnapshotter(options: options).start()
            guard !Task.isCancelled, requestedGeneration == generation,
                  scrollingOwners.isEmpty else { return nil }
            cacheImage(snapshot.image, key: requestID as NSString)
            return snapshot.image
        } catch {
            return nil
        }
    }

    private static func region(
        for coordinates:
            [CLLocationCoordinate2D]
    ) -> MKCoordinateRegion {
        // Compute bounds in one pass without allocating latitude and
        // longitude arrays or traversing a long GPS track four times.
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
            )
        }
        var minLatitude = first.latitude
        var maxLatitude = first.latitude
        var minLongitude = first.longitude
        var maxLongitude = first.longitude
        for coordinate in coordinates.dropFirst() {
            minLatitude = min(minLatitude, coordinate.latitude)
            maxLatitude = max(maxLatitude, coordinate.latitude)
            minLongitude = min(minLongitude, coordinate.longitude)
            maxLongitude = max(maxLongitude, coordinate.longitude)
        }

        let center =
            CLLocationCoordinate2D(
                latitude:
                    (
                        minLatitude +
                        maxLatitude
                    ) / 2,
                longitude:
                    (
                        minLongitude +
                        maxLongitude
                    ) / 2
            )

        return MKCoordinateRegion(
            center: center,
            span:
                MKCoordinateSpan(
                    latitudeDelta:
                        max(
                            (
                                maxLatitude -
                                minLatitude
                            ) * 1.32,
                            0.0045
                        ),
                    longitudeDelta:
                        max(
                            (
                                maxLongitude -
                                minLongitude
                            ) * 1.32,
                            0.0045
                        )
                )
        )
    }

    private static func drawRoute(
        _ coordinates:
            [CLLocationCoordinate2D],
        on snapshot:
            MKMapSnapshotter.Snapshot,
        size: CGSize,
        compact: Bool = false
    ) -> UIImage {
        let format =
            UIGraphicsImageRendererFormat()
        format.scale =
            thumbnailScale
        format.opaque = true

        return UIGraphicsImageRenderer(
            size: size,
            format: format
        )
        .image { renderer in
            snapshot.image.draw(
                in:
                    CGRect(
                        origin: .zero,
                        size: size
                    )
            )

            let points =
                coordinates.map {
                    snapshot.point(
                        for: $0
                    )
                }

            guard points.count >= 2
            else {
                return
            }

            let path =
                UIBezierPath()
            path.move(
                to: points[0]
            )
            for point in
                points.dropFirst() {
                path.addLine(
                    to: point
                )
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round

            let context =
                renderer.cgContext

            context.saveGState()
            context.setLineCap(.round)
            context.setLineJoin(.round)

            context.addPath(
                path.cgPath
            )
            context.setStrokeColor(
                UIColor.white
                    .withAlphaComponent(0.92)
                    .cgColor
            )
            context.setLineWidth(compact ? 9 : 7)
            context.strokePath()

            context.addPath(
                path.cgPath
            )
            context.setStrokeColor(
                UIColor(
                    ATHLTHTheme.vitality
                ).cgColor
            )
            context.setLineWidth(compact ? 5.5 : 4)
            context.strokePath()

            // Direction arrows would cover the map in a small row icon.
            let turn = compact ? nil
                : ATHLTHRouteDirectionGeometry.turnaroundIndex(coordinates)
            // Reuse the turnaround calculation for marker placement and arrows.
            for arrow in compact ? []
                : ATHLTHRouteDirectionGeometry.arrows(for: coordinates, knownTurnaround: turn) {
                let location = snapshot.point(for: arrow.coordinate)
                guard location.x.isFinite, location.y.isFinite else { continue }
                context.saveGState()
                context.translateBy(x: location.x, y: location.y)
                context.rotate(by: CGFloat(arrow.bearingDegrees * .pi / 180))
                context.setFillColor(UIColor.white.cgColor)
                context.fillEllipse(in: CGRect(x: -10, y: -10, width: 20, height: 20))
                context.setFillColor(UIColor(
                    arrow.returning ? ATHLTHTheme.accentDeep :
                        ATHLTHTheme.premiumGold
                ).cgColor)
                context.move(to: CGPoint(x: 0, y: -7))
                context.addLine(to: CGPoint(x: -5.5, y: 6))
                context.addLine(to: CGPoint(x: 0, y: 3))
                context.addLine(to: CGPoint(x: 5.5, y: 6))
                context.closePath()
                context.fillPath()
                context.restoreGState()
            }
            if let turn {
                drawMarker(
                    at: points[turn],
                    fill: UIColor(ATHLTHTheme.premiumGold),
                    context: context
                )
            }

            if let start =
                    points.first,
               let finish =
                    points.last {
                drawMarker(
                    at: start,
                    fill:
                        UIColor(
                            ATHLTHTheme
                                .accentDeep
                        ),
                    context: context
                )
                drawMarker(
                    at: finish,
                    fill:
                        UIColor(
                            ATHLTHTheme
                                .vitality
                        ),
                    context: context
                )
            }

            context.restoreGState()
        }
    }

    private static func drawMarker(
        at point: CGPoint,
        fill: UIColor,
        context: CGContext
    ) {
        let outer =
            CGRect(
                x: point.x - 6,
                y: point.y - 6,
                width: 12,
                height: 12
            )
        context.setFillColor(
            UIColor.white.cgColor
        )
        context.fillEllipse(
            in: outer
        )

        let inner =
            outer.insetBy(
                dx: 2.5,
                dy: 2.5
            )
        context.setFillColor(
            fill.cgColor
        )
        context.fillEllipse(
            in: inner
        )
    }
}

struct RouteMapSnapshotThumbnail: View {
    @EnvironmentObject private var session: AppSessionStore
    let route: TrainingRoute
    var height: CGFloat = 118
    // During list momentum we keep the route vector visible and postpone
    // MapKit work until the scroll settles.
    var allowsLiveSnapshot = true

    @State private var image:
        UIImage?
    @State private var imageRequestID: String?
    @State private var identityMemo = RouteMapSnapshotIdentityMemo()

    private func offlineTrace(requestID: String) -> some View {
        let points = RouteMapSnapshotCache.tracePoints(
            for: route, key: requestID
        )
        return ZStack(alignment: .bottomLeading) {
            ATHLTHPlanDesign.selectedSurface
            if points.count >= 2 {
                Canvas { context, size in
                let inset: CGFloat = min(20, min(size.width, size.height) * 0.14)
                    let availableWidth = max(1, size.width - inset * 2)
                    let availableHeight = max(1, size.height - inset * 2)
                    let pathPoints = points.map { point in
                        CGPoint(
                            x: inset + point.x * availableWidth,
                            y: inset + point.y * availableHeight
                        )
                    }
                    var path = Path()
                    path.addLines(pathPoints)
                    context.stroke(
                        path, with: .color(.white),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round,
                                           lineJoin: .round)
                    )
                    context.stroke(
                        path, with: .color(ATHLTHPlanDesign.accentInk),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round,
                                           lineJoin: .round)
                    )
                    if let start = pathPoints.first,
                       let finish = pathPoints.last {
                        for (point, tint) in [
                            (start, ATHLTHPlanDesign.ink),
                            (finish, ATHLTHTheme.vitality)
                        ] {
                            context.fill(
                                Path(ellipseIn: CGRect(
                                    x: point.x - 5, y: point.y - 5,
                                    width: 10, height: 10
                                )),
                                with: .color(tint)
                            )
                        }
                    }
                }
            } else {
                Image(systemName: "map")
                    .font(.title2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: max(proxy.size.width, 88), height: height)
            let accountID = session.profile.userID
            let requestID = identityMemo.key(
                route: route, size: size, scale: UIScreen.main.scale, account: accountID
            )
            ZStack {
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
                .fill(
                    ATHLTHTheme
                        .surfaceStone
                )

                if imageRequestID == requestID, let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    // Never show an endless spinner with airplane mode on.
                    // Coordinates are already in the saved route, so the
                    // track can be drawn immediately without map tiles.
                    offlineTrace(requestID: requestID)
                }
            }
            .frame(
                width:
                    proxy.size.width,
                height: height
            )
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
                .stroke(
                    Color.white
                        .opacity(0.75),
                    lineWidth: 0.8
                )
            }
            .task(id: requestID + (allowsLiveSnapshot ? "|live" : "|scroll")) {
                guard proxy.size.width > 20, !Task.isCancelled else { return }
                if imageRequestID != requestID {
                    image = nil
                    imageRequestID = nil
                }
                // An offline preview is not a completed live render. When
                // scrolling stops, allow MapKit to upgrade it.

                // Cached map previews are displayed even while scrolling;
                // the async MapKit snapshotter is not started during motion.
                if let cached = RouteMapSnapshotCache.cachedImage(
                    requestID: requestID
                ) {
                    image = cached
                    imageRequestID = requestID
                    return
                }
                if let prepared = AthleteOfflinePackStore.cachedRouteSnapshot(
                    routeID: route.id, userID: accountID
                ) {
                    image = prepared
                    imageRequestID = requestID
                }
                guard allowsLiveSnapshot, !Task.isCancelled,
                      ATHLTHNetworkAvailability.permitsNetworkAttempt else { return }
                let loaded = await RouteMapSnapshotCache.image(
                    for: route, size: size, requestID: requestID
                )
                guard !Task.isCancelled, session.profile.userID == accountID else { return }
                if let loaded {
                    image = loaded
                    imageRequestID = requestID
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

}

struct GhostReplayRouteThumbnail: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var session: AppSessionStore
    let workoutID: UUID
    let ownerID: UUID
    var height: CGFloat = 86

    @State private var image: UIImage?
    @State private var resolvedID: String?
    @State private var loading = true

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let size = CGSize(width: max(width, 1), height: height)
            let accountID = session.profile.userID
            let key = [
                "replay-map-v2", accountID.uuidString, ownerID.uuidString, workoutID.uuidString,
                String(Int(width.rounded())), String(Int(height.rounded()))
            ].joined(separator: "|")
            ZStack {
                ATHLTHTheme.surfaceStone
                if resolvedID == key, let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if loading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "map")
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .task(id: key) {
                guard width > 20, !Task.isCancelled else { return }
                // Resolve the HealthKit route first; do not bypass its
                // existing access and refresh behavior with a map cache hit.
                if resolvedID != key {
                    image = nil
                    resolvedID = nil
                }
                loading = true
                let locations = await health.workoutRoute(for: workoutID)
                guard !Task.isCancelled, session.profile.userID == accountID else { return }
                guard locations.count >= 2 else {
                    image = nil
                    resolvedID = key
                    loading = false
                    return
                }
                let result = await RouteMapSnapshotCache.image(
                    for: locations.map(\.coordinate),
                    size: size,
                    requestID: key
                )
                guard !Task.isCancelled else { return }
                guard session.profile.userID == accountID else { return }
                image = result
                resolvedID = key
                loading = false
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}


/// Route covers use a private bucket with read access governed by the route's
/// current community visibility. Only the moderated publisher may upload.
@MainActor
enum ATHLTHRoutePreviewCoverStore {
    static let didChange = Notification.Name("ATHLTHRoutePreviewCoverDidChange")
    private struct RequestKey: Hashable {
        let viewer: UUID
        let owner: UUID
        let route: UUID
    }
    private struct Flight {
        let id: UUID
        let task: Task<UIImage?, Never>
    }
    private static var flights: [RequestKey: Flight] = [:]
    // No persistent cache of other users' images: visibility can change.
    private static var missing: [RequestKey: Date] = [:]
    private static let ownImages = NSCache<NSString, UIImage>()
    private static var activeDownloads = 0
    private static var downloadWaiters: [CheckedContinuation<Void, Never>] = []

    private static func acquireDownload() async {
        if activeDownloads < 3 {
            activeDownloads += 1
            return
        }
        await withCheckedContinuation { continuation in
            downloadWaiters.append(continuation)
        }
    }

    private static func releaseDownload() {
        if downloadWaiters.isEmpty {
            activeDownloads -= 1
        } else {
            downloadWaiters.removeFirst().resume()
        }
    }

    private static func decodedThumbnail(_ data: Data) async -> UIImage? {
        let worker = Task.detached(priority: .utility) { () -> CGImage? in
            guard !Task.isCancelled,
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 256,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary)
        }
        let image = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, let image else { return nil }
        return UIImage(cgImage: image)
    }

    private static func invalidate(ownerID: UUID, routeID: UUID) {
        for key in Array(flights.keys) where key.owner == ownerID && key.route == routeID {
            flights.removeValue(forKey: key)?.task.cancel()
        }
        missing = missing.filter { $0.key.owner != ownerID || $0.key.route != routeID }
        ownImages.removeObject(forKey: path(ownerID: ownerID, routeID: routeID) as NSString)
    }

    private static func path(ownerID: UUID, routeID: UUID) -> String {
        "\(ownerID.uuidString.lowercased())/\(routeID.uuidString.lowercased()).jpg"
    }

    private static func legacyFile(accountID: UUID, routeID: UUID) -> URL? {
        guard let root = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: false
        ) else { return nil }
        return root.appendingPathComponent("RoutePreviewCovers", isDirectory: true)
            .appendingPathComponent(accountID.uuidString, isDirectory: true)
            .appendingPathComponent(routeID.uuidString + ".jpg")
    }

    static func legacyData(accountID: UUID, routeID: UUID) -> Data? {
        guard let file = legacyFile(accountID: accountID, routeID: routeID) else { return nil }
        return try? Data(contentsOf: file)
    }

    static func image(viewerID: UUID, ownerID: UUID, routeID: UUID) async -> UIImage? {
        let key = RequestKey(viewer: viewerID, owner: ownerID, route: routeID)
        let objectPath = path(ownerID: ownerID, routeID: routeID)
        if viewerID == ownerID, let image = ownImages.object(forKey: objectPath as NSString) {
            return image
        }
        if let until = missing[key], until > Date() { return nil }
        if let flight = flights[key] { return await flight.task.value }
        let id = UUID()
        let task = Task<UIImage?, Never> { @MainActor in
            await acquireDownload()
            defer { releaseDownload() }
            guard !Task.isCancelled,
                  let data = try? await SupabaseEnvironment.client.storage
                    .from("route-covers").download(path: objectPath),
                  !Task.isCancelled else { return nil }
            return await decodedThumbnail(data)
        }
        flights[key] = Flight(id: id, task: task)
        let result = await task.value
        guard flights[key]?.id == id else { return nil }
        flights.removeValue(forKey: key)
        if let result, viewerID == ownerID {
            ownImages.countLimit = 24
            ownImages.totalCostLimit = 8 * 1024 * 1024
            ownImages.setObject(result, forKey: objectPath as NSString, cost: Int(result.size.width * result.size.height * 4))
        } else if result == nil {
            if missing.count >= 128 { missing.removeAll() }
            missing[key] = Date().addingTimeInterval(20)
        }
        return result
    }

    static func save(_ data: Data, accountID: UUID, routeID: UUID) async throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 960
              ] as CFDictionary),
              let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85)
        else { throw CocoaError(.fileReadCorruptFile) }
        _ = try await ATHLTHPublicImagePublisher.publish(
            jpegData: jpeg, purpose: .routeCover, entityID: routeID
        )
        if let file = legacyFile(accountID: accountID, routeID: routeID) {
            try? FileManager.default.removeItem(at: file)
        }
        invalidate(ownerID: accountID, routeID: routeID)
        NotificationCenter.default.post(name: didChange, object: routeID)
    }

    static func remove(accountID: UUID, routeID: UUID) async throws {
        _ = try await SupabaseEnvironment.client.storage.from("route-covers")
            .remove(paths: [path(ownerID: accountID, routeID: routeID)])
        if let file = legacyFile(accountID: accountID, routeID: routeID),
           FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        invalidate(ownerID: accountID, routeID: routeID)
        NotificationCenter.default.post(name: didChange, object: routeID)
    }
}

struct ATHLTHRoutePreviewCover: View {
    @EnvironmentObject private var session: AppSessionStore
    let route: TrainingRoute
    var allowsLiveSnapshot = true
    @State private var image: UIImage?
    @State private var loadedKey: String?
    @State private var refreshID = UUID()

    private var ownerID: UUID { route.sharedSourceOwnerID ?? route.ownerID }
    private var routeID: UUID { route.sharedSourceRouteID ?? route.id }
    private var key: String {
        "\(session.profile.userID)-\(ownerID)-\(routeID)-\(route.visibility.rawValue)-\(refreshID)"
    }

    private func reload() async {
        let request = key
        let account = session.profile.userID
        let owner = ownerID
        let id = routeID
        image = nil
        loadedKey = nil
        let isPublicTrail = owner == PublicTrailRecord.publicSourceOwnerID ||
            route.routeSource == "openstreetmap" || route.routeSource == "kartverket_turrutebasen"
        var result: UIImage?
        if !isPublicTrail {
            result = await ATHLTHRoutePreviewCoverStore.image(viewerID: account, ownerID: owner, routeID: id)
        }
        guard !Task.isCancelled, request == key else { return }
        if result == nil, owner == account,
           let data = ATHLTHRoutePreviewCoverStore.legacyData(accountID: account, routeID: id) {
            result = UIImage(data: data)
        }
        image = result
        loadedKey = request
    }

    var body: some View {
        Group {
            if loadedKey == key, let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                RouteMapSnapshotThumbnail(route: route, height: 72, allowsLiveSnapshot: allowsLiveSnapshot)
            }
        }
        .frame(width: 78, height: 72)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .task(id: key) { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: ATHLTHRoutePreviewCoverStore.didChange)) { notification in
            if notification.object as? UUID == routeID { refreshID = UUID() }
        }
        .accessibilityHidden(true)
    }
}
