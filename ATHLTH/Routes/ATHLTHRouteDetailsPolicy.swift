import CoreLocation
import Foundation
import MapKit
import SwiftUI

/// Shared truth for the route detail screen and the owner's route builder.
/// Percentages are explicitly supplied by the route owner; never guessed
/// from the map style or raw road geometry.
enum ATHLTHRouteSurface: String, CaseIterable, Identifiable {
    case asphalt
    case gravel
    case trail
    case dirt
    case track
    case other

    var id: String { rawValue }
    var title: String {
        switch self {
        case .asphalt: return ATHLTHLocalization.choose(english: "Asphalt", norwegian: "Asfalt")
        case .gravel: return ATHLTHLocalization.choose(english: "Gravel", norwegian: "Grus")
        case .trail: return ATHLTHLocalization.choose(english: "Trail", norwegian: "Sti")
        case .dirt: return ATHLTHLocalization.choose(english: "Dirt road", norwegian: "Jordvei")
        case .track: return ATHLTHLocalization.choose(english: "Running track", norwegian: "Løpebane")
        case .other: return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
        }
    }
}

enum ATHLTHRouteDetailsPolicy {
    enum Shape: Equatable {
        case loop
        case outAndBack
        case pointToPoint

        var label: String {
            switch self {
            case .loop: return ATHLTHLocalization.choose(english: "Loop", norwegian: "Rundtur")
            case .outAndBack: return ATHLTHLocalization.choose(english: "Out and back", norwegian: "Tur/retur")
            case .pointToPoint: return ATHLTHLocalization.choose(english: "Point-to-point", norwegian: "A til B")
            }
        }
    }

    static func ordered(_ route: TrainingRoute) -> [RouteCoordinate] {
        route.coordinates.sorted { $0.sequence < $1.sequence }
    }

    static func shape(_ route: TrainingRoute) -> Shape {
        let coordinates = ordered(route).map(\.coordinate)
        guard let first = coordinates.first, let last = coordinates.last,
              CLLocationCoordinate2DIsValid(first),
              CLLocationCoordinate2DIsValid(last) else { return .pointToPoint }
        let source = (route.routeSource ?? "").lowercased()
        if source.contains("out_and_back") ||
            ATHLTHRouteDirectionGeometry.turnaroundIndex(coordinates) != nil {
            return .outAndBack
        }
        let separation = CLLocation(latitude: first.latitude, longitude: first.longitude)
            .distance(from: CLLocation(latitude: last.latitude, longitude: last.longitude))
        return separation < 45 ? .loop : .pointToPoint
    }

    static func cleanedTags(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value -> String? in
            let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= 28 else { return nil }
            let key = clean.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                    locale: Locale(identifier: "nb_NO"))
            guard seen.insert(key).inserted else { return nil }
            return clean
        }.prefix(8).map { $0 }
    }

    static func cleanedSurfaces(_ values: [String: Int]) -> [String: Int] {
        var result: [String: Int] = [:]
        var remaining = 100
        for item in ATHLTHRouteSurface.allCases {
            guard let value = values[item.rawValue], value > 0, remaining > 0 else { continue }
            let percent = min(remaining, max(0, value))
            result[item.rawValue] = percent
            remaining -= percent
        }
        return result
    }

    /// Turrutebasen's classifications describe documented surface types,
    /// not the percentage coverage of a complete assembled route.
    static func kartverketSurfacePercentages(_ raw: String?) -> [String: Int] {
        func category(_ value: String) -> ATHLTHRouteSurface? {
            switch value {
            case "1", "asfalt/betong", "asfalt", "betong": return .asphalt
            case "2", "grus", "grusdekke": return .gravel
            case "3", "naturlig grunn": return .trail
            default: return nil
            }
        }
        let parts = (raw ?? "").lowercased().split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var values: [String: Int] = [:]
        var categories = Set<String>()
        var containsShare = false
        for part in parts {
            let words = part.split(separator: " ")
            if let last = words.last, last.hasSuffix("%"),
               let percent = Int(last.dropLast()) {
                containsShare = true
                if let surface = category(words.dropLast().joined(separator: " ")) {
                    values[surface.rawValue, default: 0] += min(100, max(0, percent))
                }
            } else if let surface = category(part) {
                categories.insert(surface.rawValue)
            }
        }
        if containsShare { return cleanedSurfaces(values) }
        if categories.count == 1, let only = categories.first { return [only: 100] }
        return [:] // Legacy mixed labels contain no measured proportions.
    }

    static func compactSurfaceLabel(_ percentages: [String: Int]) -> String? {
        let values = cleanedSurfaces(percentages)
        let sorted = ATHLTHRouteSurface.allCases.filter { (values[$0.rawValue] ?? 0) > 0 }
            .sorted {
                let a = values[$0.rawValue] ?? 0, b = values[$1.rawValue] ?? 0
                return a == b ? $0.rawValue < $1.rawValue : a > b
            }
        return sorted.isEmpty ? nil : sorted.map(\.title).joined(separator: " / ")
    }

    static func kartverketSurfaceLabel(_ raw: String?) -> String? {
        let percentages = kartverketSurfacePercentages(raw)
        if (raw ?? "").contains("%"), let label = compactSurfaceLabel(percentages) { return label }
        let values = (raw ?? "").lowercased().split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let labels = values.compactMap { value -> String? in
            switch value {
            case "1", "asfalt/betong", "asfalt", "betong":
                return ATHLTHLocalization.choose(english: "Asphalt/concrete", norwegian: "Asfalt/betong")
            case "2", "grus", "grusdekke":
                return ATHLTHLocalization.choose(english: "Gravel", norwegian: "Grus")
            case "3", "naturlig grunn":
                return ATHLTHLocalization.choose(english: "Natural ground", norwegian: "Naturlig grunn")
            default: return nil
            }
        }
        var seen = Set<String>()
        let unique = labels.filter { seen.insert($0).inserted }
        return unique.isEmpty ? nil : unique.joined(separator: " / ")
    }

    /// Prefer an explicit source identity. For an athlete-authored route,
    /// match only a near-identical cached Kartverket route, in both
    /// directions. No private GPS coordinates are transmitted by this lookup.
    static func kartverketSurface(for route: TrainingRoute, candidates: [PublicTrailRecord]) -> String? {
        kartverketSurfaceLabel(kartverketSurfaceRaw(for: route, candidates: candidates))
    }

    static func kartverketSurfaceRaw(for route: TrainingRoute, candidates: [PublicTrailRecord]) -> String? {
        let source = candidates.filter { $0.source == "kartverket_turrutebasen" }
        if let exact = source.first(where: { $0.id == route.id || $0.id == route.sharedSourceRouteID }) {
            return exact.surfaceSummary
        }
        guard route.distanceKilometers > 0, route.coordinates.count >= 2,
              let start = ordered(route).first?.coordinate,
              let finish = ordered(route).last?.coordinate else { return nil }
        let startPoint = MKMapPoint(start)
        let finishPoint = MKMapPoint(finish)
        let nearby = source.filter { trail in
            guard abs(trail.distanceKilometers - route.distanceKilometers) <= route.distanceKilometers * 0.08,
                  trail.coordinates.count >= 2,
                  let first = trail.coordinates.min(by: { $0.sequence < $1.sequence }),
                  let last = trail.coordinates.max(by: { $0.sequence < $1.sequence })
            else { return false }
            let a = MKMapPoint(first.coordinate), b = MKMapPoint(last.coordinate)
            return (a.distance(to: startPoint) <= 25 && b.distance(to: finishPoint) <= 25) ||
                (b.distance(to: startPoint) <= 25 && a.distance(to: finishPoint) <= 25)
        }
        // Avoid unbounded geometry work and ambiguous source guesses.
        guard !nearby.isEmpty, nearby.count <= 12 else { return nil }
        let points = ordered(route).map { MKMapPoint($0.coordinate) }
        func follows(_ from: [MKMapPoint], _ to: [MKMapPoint]) -> Bool {
            guard from.count >= 2, to.count >= 2 else { return false }
            // Test both routes at bounded, evenly distributed vertices.
            let count = min(64, from.count)
            for i in 0..<count {
                let p = from[i * (from.count - 1) / (count - 1)]
                let near = zip(to, to.dropFirst()).contains { a, b in
                    let dx = b.x - a.x, dy = b.y - a.y
                    let length = dx * dx + dy * dy
                    let t = length > 0 ? min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0
                    return p.distance(to: MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)) <= 15
                }
                if !near { return false }
            }
            return true
        }
        let matching = nearby.filter { candidate in
            let other = candidate.coordinates.sorted { $0.sequence < $1.sequence }.map { MKMapPoint($0.coordinate) }
            return follows(points, other) && follows(other, points)
        }
        guard matching.count == 1, let match = matching.first else { return nil }
        return match.surfaceSummary
    }

    static func unclassifiedPercent(_ values: [String: Int]) -> Int {
        max(0, 100 - cleanedSurfaces(values).values.reduce(0, +))
    }

    static func estimateSeconds(distanceKilometers: Double, running: Bool) -> TimeInterval? {
        guard distanceKilometers.isFinite, distanceKilometers > 0 else { return nil }
        // General estimates only. Do not imply personalized pace or map routing.
        return distanceKilometers * (running ? 6 : 12) * 60
    }

    static func elevationSamples(_ route: TrainingRoute, maximum: Int = 160) -> [Double] {
        let altitudes = ordered(route).compactMap { point -> Double? in
            guard let altitude = point.altitude, altitude.isFinite,
                  altitude >= -500, altitude <= 9000 else { return nil }
            return altitude
        }
        guard altitudes.count >= 2 else { return [] }
        let limit = max(2, maximum)
        guard altitudes.count > limit else { return altitudes }
        let strideCount = max(1, (altitudes.count - 1) / (limit - 1) + 1)
        var samples = Swift.stride(from: 0, to: altitudes.count, by: strideCount)
            .map { altitudes[$0] }
        if let last = altitudes.last, samples.last != last { samples.append(last) }
        return samples
    }

    static func ascentDescent(_ elevations: [Double]) -> (ascent: Double, descent: Double)? {
        guard elevations.count >= 2 else { return nil }
        var ascent = 0.0
        var descent = 0.0
        for index in 1..<elevations.count {
            let delta = elevations[index] - elevations[index - 1]
            // Reject tiny GPS vertical jitter without making up elevation.
            if delta >= 3 { ascent += delta }
            if delta <= -3 { descent += -delta }
        }
        return (ascent, descent)
    }
}

/// Reused on the route creation screen and the owner's route detail page.
/// All fields remain optional; unselected surface means "unknown".
struct ATHLTHRouteMetadataForm: View {
    @Binding var surfacePercentages: [String: Int]
    var sourceSurface: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(ATHLTHLocalization.choose(english: "Surface", norwegian: "Underlag"))
                        .font(.headline)
                    Spacer()
                    Text("\(ATHLTHRouteDetailsPolicy.unclassifiedPercent(surfacePercentages)) % " +
                        ATHLTHLocalization.choose(english: "unknown", norwegian: "ukjent"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(ATHLTHLocalization.choose(
                    english: "Choose the approximate proportions. If you know only one surface, selecting it sets 100%.",
                    norwegian: "Velg omtrentlige andeler. Velger du ett underlag, settes det til 100 %."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                if let sourceSurface {
                    Label(sourceSurface + " · Kartverket", systemImage: "map")
                        .font(.subheadline.weight(.medium))
                    Text(ATHLTHLocalization.choose(
                        english: "Documented surface type; proportions are not available.",
                        norwegian: "Dokumentert underlagstype; prosentfordeling er ikke tilgjengelig."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                ForEach(ATHLTHRouteSurface.allCases) { surface in
                    let value = surfacePercentages[surface.rawValue]
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            if value != nil {
                                surfacePercentages.removeValue(forKey: surface.rawValue)
                            } else {
                                let occupied = surfacePercentages.values.reduce(0, +)
                                if occupied == 0 {
                                    surfacePercentages[surface.rawValue] = 100
                                } else if occupied < 100 {
                                    // Explicitly account for previously unknown surface.
                                    surfacePercentages[surface.rawValue] = 100 - occupied
                                } else if let largest = surfacePercentages.max(
                                    by: { $0.value < $1.value }
                                ) {
                                    // Adding another surface should be usable
                                    // immediately, not be stuck at 0% until
                                    // the athlete finds another slider.
                                    let allocation = surfacePercentages.count == 1
                                        ? 50 : min(25, max(5, largest.value / 2))
                                    surfacePercentages[largest.key] =
                                        max(0, largest.value - allocation)
                                    surfacePercentages[surface.rawValue] = allocation
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: value != nil ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                Text(surface.title)
                                Spacer()
                                if let value { Text("\(value) %").monospacedDigit() }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        }
                        .buttonStyle(.plain)
                        if value != nil {
                            Slider(
                                value: Binding(
                                    get: { Double(surfacePercentages[surface.rawValue] ?? 0) },
                                    set: { proposed in
                                        let other = surfacePercentages
                                            .filter { $0.key != surface.rawValue }
                                            .values.reduce(0, +)
                                        surfacePercentages[surface.rawValue] =
                                            min(max(0, 100 - other), Int(proposed.rounded()))
                                    }
                                ),
                                in: 0...100,
                                step: 5
                            )
                            .tint(ATHLTHPlanDesign.accentInk)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if surfacePercentages.isEmpty {
                    Text(ATHLTHLocalization.choose(
                        english: "Surface unknown – nothing has been assumed.",
                        norwegian: "Underlag ukjent – ingenting er antatt."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
    }

}
