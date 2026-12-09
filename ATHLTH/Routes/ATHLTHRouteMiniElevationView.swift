import CoreLocation
import Foundation
import SwiftUI

/// Shared, read-only projection of the route's *sourced* elevation data.
/// A route without altitude samples must not be given a synthetic hill profile.
enum ATHLTHRouteMiniElevationPolicy {
    struct Summary {
        let profile: [Double]
        let ascentMeters: Double?
        let descentMeters: Double?
        let difficulty: String?
        var isTerrainEstimate = false

        var hasContent: Bool {
            profile.count >= 2 || ascentMeters != nil ||
            descentMeters != nil || difficulty != nil
        }
    }

    static func summary(
        for route: TrainingRoute,
        published: PublicTrailRecord? = nil
    ) -> Summary {
        let ordered = ATHLTHRouteDetailsPolicy.ordered(route)
        // GPS tracks with just two altitude fixes and hundreds of missing
        // values do not constitute a trustworthy elevation profile.
        let track = ordered.compactMap { validAltitude($0.altitude) }
        let completeEnough = track.count >= 2 &&
            Double(track.count) / Double(max(ordered.count, 1)) >= 0.5
        let publishedProfile = (published?.elevationProfile ?? [])
            .compactMap { validAltitude($0) }
        let fullProfile: [Double]
        if publishedProfile.count >= 2 {
            fullProfile = publishedProfile
        } else if completeEnough {
            fullProfile = track
        } else {
            fullProfile = []
        }

        // Calculate ascent/descent using the unsampled valid profile, not the
        // 72 display points. Preserve published ascent and loss when supplied.
        let calculated = ATHLTHRouteDetailsPolicy.ascentDescent(fullProfile)
        let ascent = validNonnegative(published?.elevationGainMeters) ??
            validNonnegative(route.elevationGainMeters) ?? calculated?.ascent
        let descent = validNonnegative(published?.elevationLossMeters) ??
            calculated?.descent

        let sourceDifficulty = published?.difficulty?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let difficulty = sourceDifficulty.flatMap { value -> String? in
            guard !value.isEmpty else { return nil }
            // Long provider prose belongs on the full details page.
            return String(value.prefix(44))
        }

        return Summary(
            profile: sampled(fullProfile, maximum: 72),
            ascentMeters: ascent,
            descentMeters: descent,
            difficulty: difficulty
        )
    }

    static func terrainSummary(_ values: [Double], difficulty: String? = nil) -> Summary? {
        guard values.count >= 2, values.allSatisfy({ validAltitude($0) != nil }) else { return nil }
        // Suppress isolated terrain spikes, then sum all positive differences.
        // Do not discard a gradual climb just because each step is under 3 m.
        var filtered = values
        if values.count > 2 {
            for i in 1..<(values.count - 1) {
                filtered[i] = [values[i - 1], values[i], values[i + 1]].sorted()[1]
            }
        }
        var ascent = 0.0
        var descent = 0.0
        for (a, b) in zip(filtered, filtered.dropFirst()) {
            ascent += max(0, b - a)
            descent += max(0, a - b)
        }
        return Summary(profile: sampled(filtered, maximum: 72),
                       ascentMeters: ascent, descentMeters: descent,
                       difficulty: difficulty, isTerrainEstimate: true)
    }

    private static func validAltitude(_ value: Double?) -> Double? {
        guard let value, value.isFinite,
              (-500...9000).contains(value) else { return nil }
        return value
    }

    private static func validNonnegative(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0,
              value <= 100_000 else { return nil }
        return value
    }

    private static func sampled(_ values: [Double], maximum: Int) -> [Double] {
        let limit = max(2, maximum)
        guard values.count > limit else { return values }
        return (0..<limit).map { index in
            let fraction = Double(index) / Double(limit - 1)
            let source = Int((fraction * Double(values.count - 1)).rounded())
            return values[source]
        }
    }
}

/// Kartverket's documented point API accepts at most 50 east/north pairs.
/// Sample along the entire path by distance, not only existing vertex indices.
@MainActor
enum ATHLTHRouteTerrainElevation {
    private struct Response: Decodable {
        struct Point: Decodable {
            let x: Double
            let y: Double
            let z: Double?
            let terreng: String?
        }
        let punkter: [Point]
    }
    private struct Key: Hashable {
        let owner: UUID
        let id: UUID
    }
    private struct Entry {
        let coordinates: [RouteCoordinate]
        let heights: [Double]
    }
    private struct Flight {
        let id: UUID
        let coordinates: [RouteCoordinate]
        let task: Task<[Double]?, Never>
    }
    private static var cache: [Key: Entry] = [:]
    private static var order: [Key] = []
    private static var flights: [Key: Flight] = [:]
    private static let terrainSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 12
        configuration.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: configuration)
    }()

    static func cached(_ route: TrainingRoute) -> [Double]? {
        let key = Key(owner: route.ownerID, id: route.id)
        if let entry = cache[key], entry.coordinates == route.coordinates { return entry.heights }
        return cache.first(where: { $0.key.owner == route.ownerID &&
            $0.value.coordinates == route.coordinates })?.value.heights
    }

    static func sample(_ route: TrainingRoute) -> [CLLocationCoordinate2D] {
        let points = ATHLTHRouteDetailsPolicy.ordered(route).map(\.coordinate)
        guard points.count >= 2, points.allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else { return [] }
        var cumulative = [0.0]
        for (a, b) in zip(points, points.dropFirst()) {
            cumulative.append(cumulative.last! + CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)))
        }
        guard let total = cumulative.last, total.isFinite, total > 0 else { return [] }
        let count = max(2, min(400, Int(min(399, ceil(total / 25))) + 1))
        var segment = 1
        return (0..<count).map { index in
            if index == 0 { return points[0] }
            if index == count - 1 { return points[points.count - 1] }
            let target = total * Double(index) / Double(count - 1)
            while segment < cumulative.count - 1 && cumulative[segment] < target { segment += 1 }
            let length = cumulative[segment] - cumulative[segment - 1]
            let t = length > 0 ? (target - cumulative[segment - 1]) / length : 0
            let a = points[segment - 1], b = points[segment]
            return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                          longitude: a.longitude + (b.longitude - a.longitude) * t)
        }
    }

    /// Two concurrent candidates at most, matching the service connection
    /// budget. Cancellation is forwarded to every pending lookup.
    static func loadBatch(_ routes: [TrainingRoute]) async -> [UUID: [Double]] {
        var output: [UUID: [Double]] = [:]
        for start in stride(from: 0, to: routes.count, by: 2) {
            guard !Task.isCancelled else { return [:] }
            let batch = Array(routes[start..<min(start + 2, routes.count)])
            let tasks = batch.map { route in
                Task { @MainActor in await load(route) }
            }
            let values = await withTaskCancellationHandler {
                var result: [UUID: [Double]] = [:]
                for (route, task) in zip(batch, tasks) {
                    if let heights = await task.value { result[route.id] = heights }
                }
                return result
            } onCancel: {
                for task in tasks { task.cancel() }
            }
            guard !Task.isCancelled else { return [:] }
            output.merge(values) { _, new in new }
        }
        return output
    }

    static func load(_ route: TrainingRoute) async -> [Double]? {
        if let values = cached(route) { return values }
        let key = Key(owner: route.ownerID, id: route.id)
        if let flight = flights[key], flight.coordinates == route.coordinates {
            return await flight.task.value
        }
        flights.removeValue(forKey: key)?.task.cancel()
        guard flights.count < 2, !Task.isCancelled else { return nil }
        let token = UUID()
        let task = Task { @MainActor in await fetch(route) }
        flights[key] = Flight(id: token, coordinates: route.coordinates, task: task)
        let heights = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard flights[key]?.id == token else { return nil }
        flights.removeValue(forKey: key)
        guard !Task.isCancelled, let heights else { return nil }
        order.removeAll { $0 == key }
        order.append(key)
        cache[key] = Entry(coordinates: route.coordinates, heights: heights)
        while order.count > 24 { cache.removeValue(forKey: order.removeFirst()) }
        return heights
    }

    private static func fetch(_ route: TrainingRoute) async -> [Double]? {
        let deadline = Date().addingTimeInterval(12)
        let points = sample(route)
        // Only use the Norwegian terrain service in its approximate coverage.
        guard points.count >= 2, points.allSatisfy({
            (57...81).contains($0.latitude) && (4...36).contains($0.longitude)
        }) else { return nil }
        var heights: [Double] = []
        for start in stride(from: 0, to: points.count, by: 50) {
            guard !Task.isCancelled, deadline.timeIntervalSinceNow > 0 else { return nil }
            let batch = Array(points[start..<min(start + 50, points.count)])
            guard let encoded = try? JSONEncoder().encode(batch.map { [$0.longitude, $0.latitude] }),
                  let pairs = String(data: encoded, encoding: .utf8),
                  var url = URLComponents(string: "https://ws.geonorge.no/hoydedata/v1/punkt") else { return nil }
            url.queryItems = [URLQueryItem(name: "koordsys", value: "4326"),
                              URLQueryItem(name: "punkter", value: pairs)]
            guard let endpoint = url.url else { return nil }
            var request = URLRequest(url: endpoint)
            request.timeoutInterval = min(5, max(0.1, deadline.timeIntervalSinceNow))
            request.httpShouldHandleCookies = false
            guard let (data, response) = try? await terrainSession.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let decoded = try? JSONDecoder().decode(Response.self, from: data),
                  decoded.punkter.count == batch.count else { return nil }
            for (point, expected) in zip(decoded.punkter, batch) {
                // Never interpret bathymetric depth as a runnable elevation.
                let terrain = point.terreng?.lowercased() ?? ""
                guard abs(point.x - expected.longitude) < 0.0001,
                      abs(point.y - expected.latitude) < 0.0001,
                      !terrain.contains("hav"), !terrain.contains("sjø"),
                      let height = point.z, height.isFinite,
                      (-20...9000).contains(height) else { return nil }
                heights.append(height)
            }
        }
        guard !Task.isCancelled, deadline.timeIntervalSinceNow >= 0,
              heights.count == points.count else { return nil }
        return heights
    }
}

/// Small, airy cartographic elevation preview for the Explore route card.
/// The large route-detail elevation view remains unchanged.
struct ATHLTHRouteMiniElevationView: View {
    let summary: ATHLTHRouteMiniElevationPolicy.Summary
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 7) {
            HStack(spacing: 7) {
                Image(systemName: "mountain.2")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                Text(ATHLTHLocalization.choose(
                    english: "Elevation profile", norwegian: "Høydeprofil"
                ))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                Spacer(minLength: 0)
                if compact {
                    HStack(spacing: 8) {
                        if let ascent = summary.ascentMeters {
                            Label("\(Int(ascent.rounded())) m", systemImage: "arrow.up.right")
                                .accessibilityLabel(ATHLTHLocalization.choose(english: "Ascent", norwegian: "Stigning") + " \(Int(ascent.rounded())) m")
                        }
                        if let descent = summary.descentMeters {
                            Label("\(Int(descent.rounded())) m", systemImage: "arrow.down.right")
                                .accessibilityLabel(ATHLTHLocalization.choose(english: "Descent", norwegian: "Nedstigning") + " \(Int(descent.rounded())) m")
                        }
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
            }

            if summary.profile.count >= 2 {
                GeometryReader { geometry in
                    ZStack {
                        ProfileShape(samples: summary.profile, fillArea: true)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        ATHLTHTheme.premiumGold.opacity(0.38),
                                        ATHLTHTheme.premiumGold.opacity(0.025)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        ProfileShape(samples: summary.profile, fillArea: false)
                            .stroke(
                                ATHLTHTheme.accentDeep,
                                style: StrokeStyle(
                                    lineWidth: 2.1,
                                    lineCap: .round,
                                    lineJoin: .round
                                )
                            )
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
                .frame(height: compact ? 27 : 49)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Route elevation profile from available elevation data",
                    norwegian: "Rutens høydeprofil fra tilgjengelige høydedata"
                ))
                .accessibilityAddTraits(.isImage)

                if let lowest = summary.profile.min(),
                   let highest = summary.profile.max() {
                    HStack {
                        Text("\(Int(lowest.rounded())) m")
                        Spacer()
                        Text("\(Int(highest.rounded())) m")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .monospacedDigit()
                }
            }

            if !compact && (summary.ascentMeters != nil || summary.descentMeters != nil) {
                HStack(spacing: 15) {
                    if let ascent = summary.ascentMeters {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Ascent", norwegian: "Stigning"
                            ) + " \(Int(ascent.rounded())) m",
                            systemImage: "arrow.up.right"
                        )
                    }
                    if let descent = summary.descentMeters {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Descent", norwegian: "Nedstigning"
                            ) + " \(Int(descent.rounded())) m",
                            systemImage: "arrow.down.right"
                        )
                    }
                    Spacer(minLength: 0)
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(ATHLTHTheme.primaryText.opacity(0.82))
                .minimumScaleFactor(0.82)
            }

            if let difficulty = summary.difficulty {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Difficulty", norwegian: "Vanskelighetsgrad"
                    ) + ": \(difficulty)",
                    systemImage: "chart.bar"
                )
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(2)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, compact ? 6 : 10)
        .background(
            Color.white.opacity(0.42),
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(.white.opacity(0.55), lineWidth: 0.7)
        }
        .accessibilityIdentifier("athlth-explore-route-mini-elevation")
    }
}

private struct ProfileShape: Shape {
    let samples: [Double]
    let fillArea: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard samples.count >= 2,
              let minimum = samples.min(),
              let maximum = samples.max(),
              rect.width > 0, rect.height > 0 else { return path }

        let spread = maximum - minimum
        let top = rect.minY + 4
        let bottom = rect.maxY - 3
        let height = bottom - top

        for index in samples.indices {
            let x = rect.minX +
                rect.width * CGFloat(index) / CGFloat(samples.count - 1)
            let normalized = spread > 0
                ? (samples[index] - minimum) / spread : 0.5
            let y = bottom - height * CGFloat(normalized)
            let point = CGPoint(x: x, y: y)
            if index == 0 { path.move(to: point) }
            else { path.addLine(to: point) }
        }

        if fillArea {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
