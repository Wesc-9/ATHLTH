import CoreLocation
import Foundation
import MapKit

/// Map-only route picking and signposting. This must never modify the saved
/// track, its GPS evidence or the start/finish used by the workout engine.
enum ATHLTHExploreRouteMapPolicy {
    // Public-data credit occupies 26 pt, inset 13 pt from the map bottom.
    // Keep a visible gap above that credit without guessing the tab safe area.
    static let browseDockAttributionClearance: CGFloat = 45

    static func showsBrowseControls(hasRoute: Bool, hasEvent: Bool, hasPublicWorkout: Bool) -> Bool {
        !hasRoute && !hasEvent && !hasPublicWorkout
    }

    /// The same category drives route strokes, symbols and collision priority.
    enum BrowseKind: Int, Equatable {
        case owned = 0, saved, community, publicTrail

        static func resolve(isMine: Bool, isSaved: Bool, isPublicTrail: Bool) -> Self {
            if isMine { return .owned }
            if isSaved { return .saved }
            return isPublicTrail ? .publicTrail : .community
        }
    }

    struct BrowseMarker {
        let id: UUID
        let title: String
        let point: CGPoint
        let kind: BrowseKind
    }

    struct BrowseMarkerLayout: Equatable {
        var markerIDs: Set<UUID> = []
        var labelIDs: Set<UUID> = []
    }

    /// Screen-space decluttering is applied only to already loaded routes.
    /// Never remove their polylines, exact identities or library entries.
    static func browseMarkerLayout(
        _ candidates: [BrowseMarker],
        region: MKCoordinateRegion?,
        viewport: CGSize,
        reserved: [CGRect] = []
    ) -> BrowseMarkerLayout {
        let latitude = region?.span.latitudeDelta ?? .infinity
        let longitude = region?.span.longitudeDelta ?? .infinity
        let detailed = latitude > 0 && longitude > 0 && latitude <= 0.035 && longitude <= 0.075
        let neighborhood = latitude > 0 && longitude > 0 && latitude <= 0.09 && longitude <= 0.17
        let markerSpacing: CGFloat = detailed ? 32 : 39
        let labelBudget = detailed ? 12 : neighborhood ? 4 : 0
        let usableViewport = viewport.width.isFinite && viewport.height.isFinite &&
            viewport.width > 0 && viewport.height > 0
        let viewportRect = CGRect(origin: .zero, size: viewport)
        let prioritized = candidates.enumerated().sorted {
            if $0.element.kind != $1.element.kind {
                return $0.element.kind.rawValue < $1.element.kind.rawValue
            }
            return $0.offset < $1.offset
        }.map { $0.element }

        var accepted: [BrowseMarker] = []
        var result = BrowseMarkerLayout()
        for candidate in prioritized {
            let point = candidate.point
            guard point.x.isFinite, point.y.isFinite,
                  !result.markerIDs.contains(candidate.id),
                  !usableViewport || viewportRect.insetBy(dx: -12, dy: -12).contains(point),
                  !reserved.contains(where: { $0.insetBy(dx: -6, dy: -6).contains(point) }),
                  !accepted.contains(where: { hypot($0.point.x - point.x, $0.point.y - point.y) < markerSpacing })
            else { continue }
            accepted.append(candidate)
            result.markerIDs.insert(candidate.id)
        }

        guard labelBudget > 0 else { return result }
        let iconRects = accepted.map {
            CGRect(x: $0.point.x - 12, y: $0.point.y - 12, width: 24, height: 24)
        }
        var names = Set<String>()
        var labelRects: [CGRect] = []
        for marker in accepted {
            guard result.labelIDs.count < labelBudget else { break }
            let normalized = marker.title.split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").lowercased()
            guard !normalized.isEmpty, !names.contains(normalized) else { continue }
            let width = min(134, max(30, CGFloat(marker.title.count) * 5.8 + 12))
            let rect = CGRect(x: marker.point.x - width / 2, y: marker.point.y + 14,
                              width: width, height: 16)
            guard !usableViewport || viewportRect.contains(rect),
                  !(iconRects + reserved).contains(where: { $0.intersects(rect) }),
                  !labelRects.contains(where: { $0.insetBy(dx: -5, dy: -3).intersects(rect) })
            else { continue }
            names.insert(normalized)
            labelRects.append(rect)
            result.labelIDs.insert(marker.id)
        }
        return result
    }

    struct Candidate {
        let id: UUID
        let points: [CLLocationCoordinate2D]
    }

    /// Fit all valid route vertices into the unobstructed part of the map.
    /// The returned rect includes the space occupied by overlay controls.
    /// Only the camera changes; the route itself is never resampled here.
    static func focusRect(
        points: [CLLocationCoordinate2D],
        viewport: CGSize,
        top: CGFloat,
        bottom: CGFloat,
        leading: CGFloat = 0,
        trailing: CGFloat = 0
    ) -> MKMapRect? {
        let width = Double(viewport.width)
        let height = Double(viewport.height)
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              [top, bottom, leading, trailing].allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let left = Double(leading) + 24
        let right = Double(trailing) + 24
        let upper = Double(top) + 20
        let lower = Double(bottom) + 24
        let usableWidth = width - left - right
        let usableHeight = height - upper - lower
        guard usableWidth >= 48, usableHeight >= 48 else { return nil }

        // Unwrap longitudes relative to the first valid vertex so a route
        // crossing the date line is not framed as an entire world map.
        let world = MKMapRect.world.size.width
        var firstX: Double?
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for coordinate in points where CLLocationCoordinate2DIsValid(coordinate) {
            let point = MKMapPoint(coordinate)
            guard point.x.isFinite, point.y.isFinite else { continue }
            let anchor = firstX ?? point.x
            firstX = anchor
            let x = point.x - ((point.x - anchor) / world).rounded() * world
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        guard firstX != nil, minX.isFinite, minY.isFinite else { return nil }
        let centerY = (minY + maxY) / 2
        let latitude = MKMapPoint(x: 0, y: centerY).coordinate.latitude
        let minimumSpan = 120 * MKMapPointsPerMeterAtLatitude(latitude)
        let scale = max(max(maxX - minX, minimumSpan) / usableWidth,
                        max(maxY - minY, minimumSpan) / usableHeight)
        guard scale.isFinite, scale > 0 else { return nil }

        let rectWidth = width * scale
        let rectHeight = height * scale
        let centerX = (minX + maxX) / 2 + (right - left) * scale / 2
        let shiftedY = centerY + (lower - upper) * scale / 2
        return MKMapRect(x: centerX - rectWidth / 2, y: shiftedY - rectHeight / 2,
                         width: rectWidth, height: rectHeight)
    }

    /// Convert a tap to the closest actual *segment*, not the closest
    /// downsampled GPS point. A fixed 240 m radius used to select nearby
    /// unrelated streets and overlapping routes at normal city zoom levels.
    static func nearestRouteID(
        to coordinate: CLLocationCoordinate2D,
        candidates: [Candidate],
        toleranceMeters: Double,
        preferredID: UUID? = nil
    ) -> UUID? {
        guard CLLocationCoordinate2DIsValid(coordinate),
              toleranceMeters.isFinite, toleranceMeters > 0 else { return nil }
        let threshold = min(65, max(6, toleranceMeters))
        let target = MKMapPoint(coordinate)
        let metersPerPoint = MKMetersPerMapPointAtLatitude(coordinate.latitude)
        guard metersPerPoint.isFinite, metersPerPoint > 0 else { return nil }

        var matched: [(id: UUID, meters: Double)] = []
        for candidate in candidates {
            guard candidate.points.count >= 2 else { continue }
            var best = Double.infinity
            var previous: MKMapPoint?
            for value in candidate.points {
                guard CLLocationCoordinate2DIsValid(value) else {
                    previous = nil
                    continue
                }
                let current = MKMapPoint(value)
                if let previous {
                    let dx = current.x - previous.x
                    let dy = current.y - previous.y
                    let squared = dx * dx + dy * dy
                    let fraction = squared > 0
                        ? min(1, max(0, ((target.x - previous.x) * dx +
                                        (target.y - previous.y) * dy) / squared))
                        : 0
                    let nearestX = previous.x + fraction * dx
                    let nearestY = previous.y + fraction * dy
                    let meters = hypot(target.x - nearestX, target.y - nearestY) *
                        metersPerPoint
                    best = min(best, meters)
                }
                previous = current
            }
            if best <= threshold { matched.append((candidate.id, best)) }
        }
        guard let closest = matched.min(by: { $0.meters < $1.meters })
        else { return nil }

        // Keep the already highlighted route on overlapping lines unless a
        // different route is *clearly* closer. Other routes remain selectable
        // through their own exact-ID annotation buttons.
        if let preferredID,
           let preferred = matched.first(where: { $0.id == preferredID }),
           preferred.meters <= closest.meters + min(5, threshold * 0.25) {
            return preferredID
        }
        return closest.id
    }

    /// Turns are selected from *actual changes in the route geometry*, not
    /// a single arbitrary index a third of the way through the polyline.
    /// These are visual travel-direction hints, not turn-by-turn navigation.
    struct Cue: Identifiable {
        let id: Int
        let coordinate: CLLocationCoordinate2D
        /// North = 0 degrees, clockwise positive.
        let bearingDegrees: Double
    }

    static func directionCues(
        for points: [CLLocationCoordinate2D],
        maximum: Int = 7
    ) -> [Cue] {
        guard points.count >= 3, maximum > 0,
              points.allSatisfy(CLLocationCoordinate2DIsValid) else { return [] }

        struct Turn {
            let index: Int
            let degrees: Double
            let coordinate: CLLocationCoordinate2D
            let bearing: Double
        }

        let locations = points.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
        }
        var accumulated = [Double](repeating: 0, count: points.count)
        for i in 1..<points.count {
            accumulated[i] = accumulated[i - 1] +
                locations[i].distance(from: locations[i - 1])
        }
        let total = accumulated[points.count - 1]
        guard total >= 160 else { return [] }

        var turns: [Turn] = []
        for index in 1..<(points.count - 1) {
            let preceding = locations[index].distance(from: locations[index - 1])
            let following = locations[index + 1].distance(from: locations[index])
            guard preceding >= 16, following >= 16,
                  accumulated[index] >= 65,
                  total - accumulated[index] >= 65 else { continue }
            let inbound = bearing(from: points[index - 1], to: points[index])
            let outbound = bearing(from: points[index], to: points[index + 1])
            let change = abs((outbound - inbound + 540)
                .truncatingRemainder(dividingBy: 360) - 180)
            guard change >= 32 else { continue }
            let distance = min(12, following * 0.3)
            let fraction = min(0.45, distance / following)
            let marker = CLLocationCoordinate2D(
                latitude: points[index].latitude +
                    (points[index + 1].latitude - points[index].latitude) * fraction,
                longitude: points[index].longitude +
                    (points[index + 1].longitude - points[index].longitude) * fraction
            )
            turns.append(Turn(index: index, degrees: change,
                              coordinate: marker, bearing: outbound))
        }

        // Prioritize meaningful junctions, keep visual separation, and cap
        // annotations for long routes. Do not pretend that every turn is an
        // actual surveyed road junction.
        let ranked = turns.sorted { $0.degrees > $1.degrees }
        var accepted: [Turn] = []
        for turn in ranked {
            guard accepted.count < min(maximum, 9) else { break }
            let location = CLLocation(latitude: turn.coordinate.latitude,
                                      longitude: turn.coordinate.longitude)
            if accepted.allSatisfy({
                location.distance(from: CLLocation(
                    latitude: $0.coordinate.latitude,
                    longitude: $0.coordinate.longitude
                )) >= 90
            }) {
                accepted.append(turn)
            }
        }
        return accepted.sorted { $0.index < $1.index }.map {
            Cue(id: $0.index, coordinate: $0.coordinate,
                bearingDegrees: $0.bearing)
        }
    }

    /// Travel arrows are distinct from turn-only hints. Place the first arrow
    /// on the outgoing leg even if it is straight; sample by actual travelled
    /// distance rather than vertex count. Never imply a turn on a straight road.
    static func travelCues(for points: [CLLocationCoordinate2D], maximum: Int = 6) -> [Cue] {
        guard points.count >= 2, maximum > 0,
              points.allSatisfy(CLLocationCoordinate2DIsValid) else { return [] }
        let locations = points.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        var cumulative = [0.0]
        for i in 1..<points.count {
            cumulative.append(cumulative[i - 1] + locations[i].distance(from: locations[i - 1]))
        }
        guard let total = cumulative.last, total.isFinite, total >= 12 else { return [] }
        func sample(_ meters: Double) -> (coordinate: CLLocationCoordinate2D, heading: Double)? {
            let target = min(total, max(0, meters))
            // Binary-search travelled distance rather than walking every
            // vertex once for every cue on a dense track.
            var lower = 1, upper = cumulative.count - 1
            while lower < upper {
                let middle = (lower + upper) / 2
                if cumulative[middle] < target { lower = middle + 1 }
                else { upper = middle }
            }
            var i = lower
            while i < cumulative.count && cumulative[i] <= cumulative[i - 1] {
                i += 1
            }
            guard i < cumulative.count else { return nil }
            let a = points[i - 1], b = points[i]
            let fraction = (target - cumulative[i - 1]) / (cumulative[i] - cumulative[i - 1])
            let longitudeDelta = ((b.longitude - a.longitude + 540).truncatingRemainder(dividingBy: 360)) - 180
            let longitude = ((a.longitude + fraction * longitudeDelta + 540).truncatingRemainder(dividingBy: 360)) - 180
            return (CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * fraction,
                                          longitude: longitude),
                    bearing(from: a, to: CLLocationCoordinate2D(latitude: b.latitude, longitude: a.longitude + longitudeDelta)))
        }
        var accepted: [Cue] = []
        func add(_ meters: Double, id: Int, separation: Double) {
            guard accepted.count < maximum, let point = sample(meters) else { return }
            let position = CLLocation(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
            guard accepted.allSatisfy({
                position.distance(from: CLLocation(latitude: $0.coordinate.latitude,
                                                    longitude: $0.coordinate.longitude)) >= separation
            }) else { return }
            accepted.append(Cue(id: id, coordinate: point.coordinate, bearingDegrees: point.heading))
        }
        // Keep the departure arrow even if the route retraces the same segment.
        add(min(8, total * 0.10), id: -1, separation: 0)
        // Detect turns on dense GPS tracks using distance-based bearings.
        var turns: [(meters: Double, change: Double)] = []
        let step = max(12, total / 1200)
        for meters in stride(from: 24.0, to: max(24, total - 24), by: step) {
            guard let before = sample(meters - 12), let center = sample(meters),
                  let after = sample(meters + 12) else { continue }
            let inbound = bearing(from: before.coordinate, to: center.coordinate)
            let outbound = bearing(from: center.coordinate, to: after.coordinate)
            let change = abs((outbound - inbound + 540).truncatingRemainder(dividingBy: 360) - 180)
            if change >= 35 { turns.append((meters, change)) }
        }
        for (index, turn) in turns.sorted(by: { $0.change > $1.change }).enumerated() {
            if accepted.count >= max(1, maximum * 2 / 3) { break }
            add(turn.meters + 12, id: 10000 + index, separation: 55)
        }
        let spacing = max(100, total / Double(max(2, maximum - 1)))
        for (index, meters) in stride(from: spacing, to: max(spacing, total - 30), by: spacing).enumerated() {
            add(meters, id: 20000 + index, separation: 55)
        }
        return accepted
    }

    private static func bearing(
        from a: CLLocationCoordinate2D,
        to b: CLLocationCoordinate2D
    ) -> Double {
        let midLatitude = (a.latitude + b.latitude) * .pi / 360
        let longitudeDelta = ((b.longitude - a.longitude + 540).truncatingRemainder(dividingBy: 360)) - 180
        let east = longitudeDelta * cos(midLatitude)
        let north = b.latitude - a.latitude
        return atan2(east, north) * 180 / .pi
    }

    static func estimatedTimes(
        distanceKilometers: Double,
        publicWalkSeconds: TimeInterval? = nil,
        publicRunSeconds: TimeInterval? = nil
    ) -> (walk: TimeInterval, run: TimeInterval)? {
        guard let walking = ATHLTHRouteDetailsPolicy.estimateSeconds(
            distanceKilometers: distanceKilometers, running: false),
              let running = ATHLTHRouteDetailsPolicy.estimateSeconds(
                distanceKilometers: distanceKilometers, running: true) else {
            return nil
        }
        func validated(_ value: TimeInterval?) -> TimeInterval? {
            guard let value, value.isFinite, value > 0 else { return nil }
            return value
        }
        return (walk: validated(publicWalkSeconds) ?? walking,
                run: validated(publicRunSeconds) ?? running)
    }

    /// Never infer asphalt/gravel from Apple Maps' visual style. Show the
    /// owner's percentages or the public trail's sourced surface text.
    static func surfaceLabel(
        percentages: [String: Int]?,
        publishedSummary: String? = nil
    ) -> String {
        let cleaned = ATHLTHRouteDetailsPolicy.cleanedSurfaces(percentages ?? [:])
        if !cleaned.isEmpty {
            let values = ATHLTHRouteSurface.allCases.compactMap { surface -> String? in
                guard let percent = cleaned[surface.rawValue], percent > 0 else {
                    return nil
                }
                return "\(surface.title) \(percent) %"
            }
            let unclassified = ATHLTHRouteDetailsPolicy.unclassifiedPercent(cleaned)
            let unknown = unclassified > 0
                ? ATHLTHLocalization.choose(
                    english: "Unknown \(unclassified) %",
                    norwegian: "Ukjent \(unclassified) %"
                ) : nil
            return (values + (unknown.map { [$0] } ?? [])).joined(separator: " · ")
        }
        if let summary = publishedSummary?.trimmingCharacters(in: .whitespacesAndNewlines),
           !summary.isEmpty {
            return summary
        }
        return ATHLTHLocalization.choose(
            english: "Surface unknown", norwegian: "Underlag ukjent"
        )
    }
}


/// Layout depends on the actual Studio detail width, not device model.
enum ATHLTHExploreStudioLayoutPolicy {
    static func usesWideMap(width: CGFloat) -> Bool {
        width.isFinite && width >= 700
    }

    static func previewWidth(width: CGFloat) -> CGFloat? {
        usesWideMap(width: width) ? min(480, width * 0.48) : nil
    }

    static func controlsWidth(width: CGFloat) -> CGFloat? {
        usesWideMap(width: width) ? min(680, width - 100) : nil
    }
}
