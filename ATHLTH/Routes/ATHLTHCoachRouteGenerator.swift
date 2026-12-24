import CoreLocation
import Foundation
@preconcurrency import MapKit

/// A local, consent-free route brief. The map provider computes the geometry;
/// AI text never becomes route coordinates or a claimed surface measurement.
struct ATHLTHCoachRouteBrief: Equatable {
    enum StartMode: String, CaseIterable, Identifiable {
        case current, nearby
        var id: String { rawValue }
        var title: String {
            switch self {
            case .current: return ATHLTHLocalization.choose(english: "My location", norwegian: "Der jeg er")
            case .nearby: return ATHLTHLocalization.choose(english: "Nearby start", norwegian: "Start i nærheten")
            }
        }
    }

    enum Surface: String, CaseIterable, Identifiable {
        case mixed, asphalt, gravel, path, mountain
        var id: String { rawValue }
        var title: String {
            switch self {
            case .mixed: return ATHLTHLocalization.choose(english: "Mixed", norwegian: "Blandet")
            case .asphalt: return ATHLTHLocalization.choose(english: "Asphalt", norwegian: "Asfalt")
            case .gravel: return ATHLTHLocalization.choose(english: "Gravel", norwegian: "Grus")
            case .path: return ATHLTHLocalization.choose(english: "Trail", norwegian: "Sti")
            case .mountain: return ATHLTHLocalization.choose(english: "Mountain hike", norwegian: "Fjelltur")
            }
        }
    }

    enum Setting: String, CaseIterable, Identifiable {
        case any, streets, central, quietNature
        var id: String { rawValue }
        var title: String {
            switch self {
            case .any: return ATHLTHLocalization.choose(english: "No preference", norwegian: "Ingen preferanse")
            case .streets: return ATHLTHLocalization.choose(english: "Near roads", norwegian: "Nær veier")
            case .central: return ATHLTHLocalization.choose(english: "Near city centre", norwegian: "Nær sentrum")
            case .quietNature: return ATHLTHLocalization.choose(english: "Quiet nature", norwegian: "Rolig natur")
            }
        }
    }

    enum RouteShape: String, CaseIterable, Identifiable {
        case automatic, oneWay, outAndBack, loop
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: return ATHLTHLocalization.choose(
                english: "Automatic (several route types)", norwegian: "Automatisk (flere rutetyper)")
            case .oneWay: return ATHLTHLocalization.choose(
                english: "One way (A–B)", norwegian: "Én vei (A–B)")
            case .outAndBack: return ATHLTHLocalization.choose(
                english: "Out and back (A–B–A)", norwegian: "Tur-retur (A–B–A)")
            case .loop: return ATHLTHLocalization.choose(
                english: "Loop (return to A)", norwegian: "Rundløype (tilbake til A)")
            }
        }
    }

    enum Activity: String, CaseIterable, Identifiable {
        case walking, running
        var id: String { rawValue }
        var title: String {
            switch self {
            case .walking: return ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")
            case .running: return ATHLTHLocalization.choose(english: "Run", norwegian: "Løp")
            }
        }
        var defaultPace: Double { self == .walking ? 12 : 6 }
    }

    enum Elevation: String, CaseIterable, Identifiable {
        case flat, any, hilly
        var id: String { rawValue }
        var title: String {
            switch self {
            case .flat: return ATHLTHLocalization.choose(english: "Mostly flat", norwegian: "Mest mulig flatt")
            case .any: return ATHLTHLocalization.choose(english: "Any elevation", norwegian: "Ingen preferanse")
            case .hilly: return ATHLTHLocalization.choose(english: "Hilly", norwegian: "Kupert")
            }
        }
    }

    enum HikePreference: String, CaseIterable, Identifiable {
        case any, forest, nature, mountain, water, cabin
        var id: String { rawValue }
        var title: String {
            switch self {
            case .any: ATHLTHLocalization.choose(english: "No preference", norwegian: "Ingen preferanse")
            case .forest: ATHLTHLocalization.choose(english: "Forest and countryside", norwegian: "Skog og mark")
            case .nature: ATHLTHLocalization.choose(english: "Nature and views", norwegian: "Natur og utsikt")
            case .mountain: ATHLTHLocalization.choose(english: "Mountains", norwegian: "Fjell")
            case .water: ATHLTHLocalization.choose(english: "By the water", norwegian: "Ved vann")
            case .cabin: ATHLTHLocalization.choose(english: "Mountain cabin", norwegian: "Turisthytte")
            }
        }
    }

    enum Surrounding: String, CaseIterable, Identifiable {
        case forest, coast, mountain, water, park, city
        var id: String { rawValue }
        var title: String {
            switch self {
            case .forest: ATHLTHLocalization.choose(english: "Forest and countryside", norwegian: "Skog og mark")
            case .coast: ATHLTHLocalization.choose(english: "Along the coast", norwegian: "Langs sjøen")
            case .mountain: ATHLTHLocalization.choose(english: "Mountains and views", norwegian: "Fjell og utsikt")
            case .water: ATHLTHLocalization.choose(english: "By the water", norwegian: "Ved vann")
            case .park: ATHLTHLocalization.choose(english: "Parks and green areas", norwegian: "Park og grøntområder")
            case .city: ATHLTHLocalization.choose(english: "City and town centre", norwegian: "By og sentrum")
            }
        }
        /// Fixed Norwegian wording for the map search, independent of the app language.
        var searchName: String {
            switch self {
            case .forest: "Skog og mark"
            case .coast: "Langs sjøen"
            case .mountain: "Fjell og utsikt"
            case .water: "Ved vann"
            case .park: "Park og grøntområder"
            case .city: "By og sentrum"
            }
        }
        var terms: [String] {
            switch self {
            case .forest: ["skog", "marka", "forest", "woodland"]
            case .coast: ["kyst", "sjø", "fjord", "coast", "seaside"]
            case .mountain: ["fjell", "topp", "mountain", "summit"]
            case .water: ["vann", "vatn", "innsjø", "lake", "elv", "river"]
            case .park: ["park", "grøntområde", "greenway"]
            case .city: ["sentrum", "byvandring", "city centre", "urban"]
            }
        }
    }
    var surroundings: Set<Surrounding> = []
    var hikePreference: HikePreference? = nil
    var activity: Activity = .running
    var elevation: Elevation = .flat

    mutating func selectActivity(_ value: Activity) {
        guard value != activity else { return }
        activity = value
        paceMinutesPerKilometer = value.defaultPace
    }

    var useDistance = true
    var distanceKilometers = 5.0
    // Nil preserves the exact-distance mode used by plans and existing callers.
    var maximumDistanceKilometers: Double? = nil
    var useDuration = false
    var durationMinutes = 30
    var paceMinutesPerKilometer = 6.0
    var surface: Surface = .mixed
    var setting: Setting = .any
    var startMode: StartMode = .current
    var startRadiusKilometers = 2.0
    /// Automatic offers out-and-back, loop and point-to-point side by side.
    var routeShape: RouteShape = .automatic
    /// Compatibility with existing sources that explicitly select a loop.
    var isLoop: Bool {
        get { routeShape == .loop }
        set { routeShape = newValue ? .loop : .outAndBack }
    }
    var prefersNatureRoute: Bool {
        setting == .quietNature || surface == .path || surface == .mountain ||
            (!surroundings.isEmpty && !surroundings.contains(.city))
    }
    var avoidBusyRoads = true
    var preferLessClimbing: Bool {
        get { elevation == .flat }
        set { elevation = newValue ? .flat : .any }
    }

    var targetMeters: Double {
        if useDistance {
            let midpoint = (distanceKilometers + (maximumDistanceKilometers ?? distanceKilometers)) / 2 * 1000
            return maximumDistanceKilometers == nil ? midpoint : max(800, midpoint)
        }
        return (Double(durationMinutes) / paceMinutesPerKilometer) * 1000
    }

    var distanceRangeMeters: ClosedRange<Double>? {
        guard useDistance, let upper = maximumDistanceKilometers,
              distanceKilometers.isFinite, upper.isFinite,
              distanceKilometers >= 0, upper >= 0.8, upper <= 30,
              distanceKilometers <= upper else { return nil }
        return (distanceKilometers * 1000)...(upper * 1000)
    }

    /// Accept a decimal pace or a minutes:seconds entry; blank is optional.
    static func parsePace(_ value: String) -> Double? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        let result: Double
        if parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]),
           minutes >= 0, (0..<60).contains(seconds) {
            result = Double(minutes) + Double(seconds) / 60
        } else if parts.count == 1, let decimal = Double(value.replacingOccurrences(of: ",", with: ".")) {
            result = decimal
        } else { return nil }
        return result.isFinite && (2...60).contains(result) ? result : nil
    }

    var validationMessage: String? {
        if useDistance, maximumDistanceKilometers != nil, distanceRangeMeters == nil {
            return ATHLTHLocalization.choose(english: "Choose a valid distance range.", norwegian: "Velg et gyldig distanseintervall.")
        }
        guard useDistance || useDuration else {
            return ATHLTHLocalization.choose(
                english: "Select distance, duration or both.",
                norwegian: "Velg distanse, tid eller begge deler."
            )
        }
        guard targetMeters.isFinite, (800...30000).contains(targetMeters) else {
            return ATHLTHLocalization.choose(
                english: "Choose a route between 0.8 and 30 km.",
                norwegian: "Velg en rute på 0,8–30 km."
            )
        }
        return nil
    }
}

struct ATHLTHCoachRouteSuggestion: Identifiable {
    let id = UUID()
    let coordinates: [CLLocationCoordinate2D]
    let start: CLLocationCoordinate2D
    let distanceMeters: Double
    let predictedRunMinutes: Double
    let distanceFromUserMeters: Double
    let score: Double
    let variation: Int
    let shape: ATHLTHCoachRouteBrief.RouteShape
    var sourceTrail: PublicTrailRecord? = nil
    /// Neither MapKit's walking directions nor an AI estimate verifies surface.
    let verifiedSurfaceKilometers: [String: Double] = [:]
}

/// Offers a small number of verified MapKit pedestrian geometries and
/// evaluates the *actual* returned distance instead of sketching a circle
/// or inventing an asphalt/gravel split. MapKit is not a trail routing engine.
@MainActor
enum ATHLTHCoachRouteGenerator {
    enum GeneratorError: LocalizedError {
        case invalidLocation, noNearbyStart, noWalkingRoute, noDistanceMatch, noNatureMatch, tooManyRequests

        var errorDescription: String? {
            switch self {
            case .invalidLocation:
                return ATHLTHLocalization.choose(
                    english: "Allow location access to find a nearby route.",
                    norwegian: "Tillat posisjonstilgang for å finne ruter i nærheten."
                )
            case .noNearbyStart:
                return ATHLTHLocalization.choose(
                    english: "No suitable start found in your chosen radius. Try a wider radius or start here.",
                    norwegian: "Fant ikke et egnet startsted innen radiusen. Øk radiusen eller start der du er."
                )
            case .noWalkingRoute:
                return ATHLTHLocalization.choose(
                    english: "Apple Maps could not find a connected walking route here. Try another start or distance.",
                    norwegian: "Apple Maps fant ingen sammenhengende gangbar rute her. Prøv et annet startsted eller distanse."
                )
            case .noNatureMatch:
                return ATHLTHLocalization.choose(
                    english: "No mapped nature or trail route matched these choices. Try a wider start area or different distance or route type.",
                    norwegian: "Fant ingen kartlagt natur- eller stirute som passer valgene. Prøv større startområde, en annen distanse eller rutetype."
                )
            case .tooManyRequests:
                return ATHLTHLocalization.choose(
                    english: "Apple Maps needs a short break after many searches. Try again in a minute.",
                    norwegian: "Apple Kart trenger en liten pause etter mange søk. Prøv igjen om et minutt."
                )
            case .noDistanceMatch:
                return ATHLTHLocalization.choose(
                    english: "No walking route matched your requested distance or range. Try another start, route type or distance.",
                    norwegian: "Fant ingen gangbar rute innenfor ønsket distanse eller intervall. Prøv et annet startsted, en annen rutetype eller distanse."
                )
            }
        }
    }

    /// A single distance is an estimate: the search aims for it, ranks the
    /// closest first and accepts routes this far off. The measured length is
    /// always the one shown and saved.
    static let acceptedDistanceError = 0.25
    /// Close enough to stop adjusting the waypoints.
    private static let aimedDistanceError = 0.05
    /// Apple Maps limits directions to about 50 a minute.
    private static let maximumLegRequests = 40
    private static let maximumLoopLegRequests = 24

    /// Only MapKit's measured, actual route length is eligible. This
    /// filter is applied before display and again when the route is saved.
    static func matchesRequestedDistance(
        actualMeters: Double, targetMeters: Double
    ) -> Bool {
        guard actualMeters.isFinite, targetMeters.isFinite,
              actualMeters > 0, targetMeters > 0 else { return false }
        return abs(actualMeters - targetMeters) <= targetMeters * acceptedDistanceError
    }

    /// A user-supplied range is strict: never apply the exact-distance tolerance
    /// to its endpoints.
    static func matchesRequestedDistance(actualMeters: Double, brief: ATHLTHCoachRouteBrief) -> Bool {
        guard brief.validationMessage == nil, actualMeters.isFinite, actualMeters > 0 else { return false }
        if let range = brief.distanceRangeMeters { return range.contains(actualMeters) }
        return matchesRequestedDistance(actualMeters: actualMeters, targetMeters: brief.targetMeters)
    }

    /// Bounded geometry correction for a new MapKit request. Do not alter the
    /// returned polyline to fake the desired length.
    static func tunedRadius(
        previousRadius: Double, actualMeters: Double, targetMeters: Double
    ) -> Double {
        guard previousRadius.isFinite, actualMeters.isFinite,
              actualMeters > 0, targetMeters.isFinite, targetMeters > 0 else {
            return previousRadius
        }
        let ratio = min(max(targetMeters / actualMeters, 0.55), 1.65)
        return min(max(previousRadius * ratio, 100), 25_000)
    }

    static func preferredShapes(
        for preference: ATHLTHCoachRouteBrief.RouteShape
    ) -> [ATHLTHCoachRouteBrief.RouteShape] {
        switch preference {
        case .automatic: return [.outAndBack, .loop, .oneWay]
        case .oneWay: return [.oneWay]
        case .outAndBack: return [.outAndBack]
        case .loop: return [.loop]
        }
    }

    /// Automatic keeps room for every route type instead of filling the list
    /// with the first one that works.
    static func suggestionLimit(
        for shape: ATHLTHCoachRouteBrief.RouteShape,
        preference: ATHLTHCoachRouteBrief.RouteShape
    ) -> Int {
        guard preference == .automatic else { return 3 }
        return shape == .oneWay ? 1 : 2
    }

    /// The first part of a walked path, ending exactly at `fraction` of its
    /// length. An out-and-back route may turn around anywhere on its path.
    static func turnaroundPath(
        _ coordinates: [CLLocationCoordinate2D], fraction: Double
    ) -> [CLLocationCoordinate2D] {
        guard fraction.isFinite, fraction > 0, fraction < 1, coordinates.count >= 2 else { return coordinates }
        let points = coordinates.map { MKMapPoint($0) }
        let lengths = zip(points, points.dropFirst()).map { $0.distance(to: $1) }
        let target = lengths.reduce(0, +) * fraction
        guard target.isFinite, target > 0 else { return coordinates }
        var travelled = 0.0
        for (index, length) in lengths.enumerated() {
            if travelled + length >= target, length > 0 {
                let ratio = (target - travelled) / length
                let a = points[index], b = points[index + 1]
                let turn = MKMapPoint(x: a.x + (b.x - a.x) * ratio, y: a.y + (b.y - a.y) * ratio)
                return Array(coordinates[...index]) + [turn.coordinate]
            }
            travelled += length
        }
        return coordinates
    }

    /// A bounded ranking penalty based only on supplied evidence. Missing
    /// terrain is not equivalent to flat terrain; a trail label is not a measured share.
    static func preferencePenalty(brief: ATHLTHCoachRouteBrief,
                                  ascentMeters: Double?, distanceMeters: Double,
                                  surfaceCategories: Set<String>) -> Double {
        var penalty = 0.0
        if brief.elevation != .any {
            if let ascentMeters, ascentMeters.isFinite, ascentMeters >= 0, distanceMeters > 0 {
                let perKm = ascentMeters / (distanceMeters / 1000)
                switch brief.elevation {
                case .flat: penalty += min(1, max(0, perKm - 5) / 30)
                case .hilly: penalty += min(1, max(0, 25 - perKm) / 25)
                case .any: break
                }
            } else { penalty += 1 }
        }
        let wanted: String?
        switch brief.surface {
        case .asphalt: wanted = "asphalt"
        case .gravel: wanted = "gravel"
        case .path, .mountain: wanted = "trail"
        case .mixed: wanted = nil
        }
        if let wanted {
            penalty += surfaceCategories.contains(wanted) ? 0 : 1
        }
        return penalty
    }

    static func distancePreferencePenalty(actualMeters: Double, brief: ATHLTHCoachRouteBrief) -> Double {
        if let range = brief.distanceRangeMeters {
            // Blank lower bound means any eligible distance, but useful suggestions
            // should still prefer a substantial route over a very short one.
            let target = range.lowerBound == 0 ? range.upperBound * 0.8 : (range.lowerBound + range.upperBound) / 2
            return abs(actualMeters - target) / max(1, range.upperBound)
        }
        return abs(actualMeters - brief.targetMeters) / max(1, brief.targetMeters)
    }

    static func mappedPreferencePenalty(brief: ATHLTHCoachRouteBrief, trail: PublicTrailRecord) -> Double {
        let surface = ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages(trail.surfaceSummary)
        var penalty = preferencePenalty(brief: brief, ascentMeters: trail.elevationGainMeters,
            distanceMeters: trail.distanceKilometers * 1000, surfaceCategories: Set(surface.keys))
        if brief.avoidBusyRoads {
            // Road exposure proxy only, not measured traffic: unknown is not quiet.
            let paved = surface["asphalt"].map(Double.init)
            penalty += (paved ?? 50) / 100 * 0.35
        }
        let wanted: String?
        switch brief.surface {
        case .path, .mountain: wanted = "trail"
        case .gravel: wanted = "gravel"
        case .asphalt: wanted = "asphalt"
        case .mixed: wanted = nil
        }
        if let wanted { penalty += (100 - Double(surface[wanted] ?? 0)) / 100 * 0.75 }
        return penalty
    }

    static func generate(
        brief: ATHLTHCoachRouteBrief,
        location: CLLocation,
        startRegion: MKCoordinateRegion? = nil,
        requireSameCity: Bool = false,
        publicTrails: [PublicTrailRecord] = [],
        deprioritizedTrailIDs: Set<UUID> = [],
        seedRotation: Int = 0
    ) async throws -> [ATHLTHCoachRouteSuggestion] {
        guard location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= 500,
              CLLocationCoordinate2DIsValid(location.coordinate) else {
            throw GeneratorError.invalidLocation
        }
        guard brief.validationMessage == nil else {
            throw GeneratorError.noDistanceMatch
        }
        if brief.hikePreference != nil || brief.prefersNatureRoute || !brief.surroundings.isEmpty || !deprioritizedTrailIDs.isEmpty {
            let existing = try await existingHikes(brief: brief, location: location, region: startRegion,
                                                   requireSameCity: requireSameCity, trails: publicTrails,
                                                   deprioritizedTrailIDs: deprioritizedTrailIDs)
            if !existing.isEmpty { return existing }
            // A remote nature start must be a documented route, not a city park
            // or an arbitrary walking direction with an unknown surface.
            if (brief.prefersNatureRoute || !brief.surroundings.isEmpty) && brief.startMode == .nearby {
                throw GeneratorError.noNatureMatch
            }
        }
        let start = try await resolvedStart(brief: brief, location: location.coordinate, region: startRegion, requireSameCity: requireSameCity)
        let userDistance = location.distance(from: CLLocation(
            latitude: start.latitude, longitude: start.longitude))
        let target = brief.targetMeters
        // Search real local destinations first (parks, trails, pedestrian
        // surroundings), then keep the previous directional fallback.
        // A point-of-interest is only a routing seed, never proof of surface.
        let localSeeds = await destinationSeeds(brief: brief, start: start)
        try Task.checkCancellation()
        // A nature-oriented request must have a real POI seed; do not
        // silently substitute an arbitrary city street for a cabin or forest.
        let fallback: [DestinationSeed] = brief.hikePreference == nil && !brief.prefersNatureRoute
            ? [20.0, 105, 190, 275, 335, 60, 150, 235].map { DestinationSeed(bearing: $0, point: nil) }
            : []
        let baseSeeds = localSeeds + fallback
        let offset = baseSeeds.isEmpty ? 0 : max(0, seedRotation) % baseSeeds.count
        let seeds = Array(baseSeeds.dropFirst(offset)) + Array(baseSeeds.prefix(offset))
        var suggestions: [ATHLTHCoachRouteSuggestion] = []
        var obtainedWalkingDirections = false

        let requests = LegCounter()
        var throttled = false

        for shape in preferredShapes(for: brief.routeShape) {
            let limit = suggestionLimit(for: shape, preference: brief.routeShape)
            let requestsBefore = requests.total
            var found = 0
            for (index, seed) in seeds.enumerated() {
                if found >= limit || throttled || requests.total >= maximumLegRequests { break }
                if shape == .loop, requests.total - requestsBefore >= maximumLoopLegRequests { break }
                let divisor: Double
                switch shape {
                case .oneWay, .automatic: divisor = 1.3
                // A walked path is never shorter than the straight line, so
                // the route reaches half the distance and turns there.
                case .outAndBack: divisor = 2
                case .loop: divisor = 4.25
                }
                // Cover different feasible lengths rather than repeatedly
                // aiming at the midpoint of an intentionally flexible range.
                let seedTarget: Double
                if let range = brief.distanceRangeMeters {
                    let fractions = [0.5, 0.25, 0.75, 0.1, 0.9]
                    seedTarget = max(300, range.lowerBound + (range.upperBound - range.lowerBound) * fractions[index % fractions.count])
                } else {
                    seedTarget = target
                }
                let idealRadius = max(120, min(22_000, seedTarget / divisor))
                let localRadius = seed.point.map {
                    CLLocation(latitude: start.latitude, longitude: start.longitude)
                        .distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))
                }
                let useSeed = localRadius.map {
                    brief.hikePreference != nil ? $0 <= (brief.distanceRangeMeters?.upperBound ?? target) : (idealRadius * 0.55...idealRadius * 1.65).contains($0)
                } ?? false
                if seed.point != nil && !useSeed { continue }
                var radius = useSeed ? (localRadius ?? idealRadius) : idealRadius
                var lastMeasured = Double.infinity
                var best: (coordinates: [CLLocationCoordinate2D], meters: Double)?

                // Adjust waypoints based on real pedestrian directions and
                // keep the closest route inside the accepted distance.
                for attempt in 0..<(brief.hikePreference == nil && !brief.prefersNatureRoute ? 4 : 1) {
                    if Task.isCancelled { throw CancellationError() }
                    if requests.total >= maximumLegRequests { break }
                    let aimsAtPlace = attempt == 0 && useSeed
                    let points = routeWaypoints(
                        from: start, radius: radius, bearing: seed.bearing, shape: shape,
                        destinationOverride: aimsAtPlace ? seed.point : nil
                    )
                    do {
                        let traced = try await tracedRoute(waypoints: points, shape: shape, requests: requests)
                        obtainedWalkingDirections = true
                        var coordinates = traced.coordinates
                        var meters = traced.distance
                        if shape == .outAndBack {
                            // Turn at half the wanted distance, unless a real
                            // place at the end already fits.
                            let half = seedTarget / 2
                            let reachesPlace = aimsAtPlace && (brief.hikePreference != nil ||
                                matchesRequestedDistance(actualMeters: meters * 2, brief: brief))
                            if meters > half && !reachesPlace {
                                coordinates = turnaroundPath(coordinates, fraction: half / meters)
                                meters = half
                            }
                            // The way back follows the same verified path.
                            coordinates += Array(coordinates.dropLast().reversed())
                            meters *= 2
                        }
                        guard meters.isFinite, meters > 0, coordinates.count >= 2 else { break }
                        let difference = abs(meters - seedTarget)
                        if matchesRequestedDistance(actualMeters: meters, brief: brief) {
                            if best.map({ difference < abs($0.meters - seedTarget) }) ?? true {
                                best = (coordinates, meters)
                            }
                            if brief.distanceRangeMeters != nil || difference <= seedTarget * aimedDistanceError { break }
                        }
                        // Stop if the destination is disconnected or correcting
                        // the waypoint no longer changes the measured length.
                        if abs(meters - lastMeasured) < 15 { break }
                        lastMeasured = meters
                        let updated = tunedRadius(
                            previousRadius: radius,
                            actualMeters: meters,
                            targetMeters: seedTarget
                        )
                        if abs(updated - radius) < 20 { break }
                        radius = updated
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch let error as MKError where error.code == .loadingThrottled {
                        // More requests now would only fail as well.
                        throttled = true
                        break
                    } catch {
                        // This bearing may have no pedestrian connectivity.
                        // Try a different direction, never a straight-line route.
                        break
                    }
                }

                guard let best, !suggestions.contains(where: {
                    ATHLTHCoachRouteDiversity.isNearDuplicate($0.coordinates, best.coordinates)
                }) else { continue }
                let minutes = best.meters / 1000 * brief.paceMinutesPerKilometer
                let distanceError = distancePreferencePenalty(actualMeters: best.meters, brief: brief)
                let timeError = brief.useDuration
                    ? abs(minutes - Double(brief.durationMinutes)) /
                        max(Double(brief.durationMinutes), 1) : 0
                suggestions.append(ATHLTHCoachRouteSuggestion(
                    coordinates: best.coordinates, start: start,
                    distanceMeters: best.meters,
                    predictedRunMinutes: minutes,
                    distanceFromUserMeters: userDistance,
                    // Without a chosen type, prefer ending where the run began.
                    score: distanceError + timeError * 0.15 +
                        (shape == .oneWay ? 0.1 : 0) +
                        (shape == .loop ? ATHLTHCoachRouteDiversity.loopRetraceRatio(best.coordinates) * 0.30 : 0) +
                        Double(index) * 0.0001,
                    variation: index + 1,
                    shape: shape
                ))
                found += 1
            }
        }
        guard !suggestions.isEmpty else {
            if throttled { throw GeneratorError.tooManyRequests }
            if brief.prefersNatureRoute { throw GeneratorError.noNatureMatch }
            throw obtainedWalkingDirections
                ? GeneratorError.noDistanceMatch : GeneratorError.noWalkingRoute
        }
        return suggestions.sorted { $0.score < $1.score }
    }

    /// Prefer real published hiking geometries rather than synthesized routes.
    /// Match route metadata conservatively; a name is not proof of trail conditions.
    private static func existingHikes(brief: ATHLTHCoachRouteBrief, location: CLLocation,
                                      region: MKCoordinateRegion?, requireSameCity: Bool,
                                      trails: [PublicTrailRecord], deprioritizedTrailIDs: Set<UUID>) async throws -> [ATHLTHCoachRouteSuggestion] {
        let preference = brief.hikePreference ?? .nature
        let shapes: [ATHLTHCoachRouteBrief.RouteShape] = brief.routeShape == .automatic
            ? [.oneWay, .outAndBack, .loop] : [brief.routeShape]
        var matches: [ATHLTHCoachRouteSuggestion] = []
        for trail in trails where trail.isUsable {
            try Task.checkCancellation()
            let kind = trail.routeKind.lowercased()
            guard ["foot", "hiking", "walking", "walk"].contains(kind) else { continue }
            let metadata = [trail.name, trail.osmDescription ?? ""].joined(separator: " ").lowercased()
            if !brief.surroundings.isEmpty && !brief.surroundings.contains(where: { choice in
                choice.terms.contains(where: { metadata.contains($0) })
            }) { continue }
            if brief.prefersNatureRoute {
                let surface = ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages(trail.surfaceSummary)
                let trailEvidence = (surface["trail"] ?? 0) > 0
                let natureTerms = ["skog", "marka", "naturreservat", "fjell", "utmark", "forest", "woodland", "mountain", "nature reserve"]
                let natureEvidence = natureTerms.contains { metadata.contains($0) }
                let pathTerms = ["tursti", "skogssti", "fjellsti", "footpath", "trail"]
                let pathEvidence = trailEvidence || pathTerms.contains { metadata.contains($0) }
                if brief.setting == .quietNature && !natureEvidence && !trailEvidence { continue }
                if (brief.surface == .path || brief.surface == .mountain) && !pathEvidence { continue }
            }
            let terms: [String]
            switch preference {
            case .any, .nature: terms = []
            case .forest: terms = ["skog", "marka", "forest", "woodland"]
            case .mountain: terms = ["fjell", "topp", "mountain", "summit"]
            case .water: terms = ["vann", "vatn", "innsjø", "strand", "lake", "elv"]
            case .cabin: terms = ["turisthytte", "markastue", "dnt-hytte", "fjellstue", "turisthytt", "mountain hut"]
            }
            guard terms.isEmpty || terms.contains(where: { metadata.contains($0) }) else { continue }
            let route = trail.trainingRoute
            let coordinates = ATHLTHRouteDetailsPolicy.ordered(route).map(\.coordinate)
            guard let first = coordinates.first else { continue }
            let shape: ATHLTHCoachRouteBrief.RouteShape
            switch ATHLTHRouteDetailsPolicy.shape(route) {
            case .loop: shape = .loop
            case .outAndBack: shape = .outAndBack
            case .pointToPoint: shape = .oneWay
            }
            guard shapes.contains(shape) else { continue }
            let start = CLLocation(latitude: first.latitude, longitude: first.longitude)
            let separation = location.distance(from: start)
            // Current location must not be silently replaced with a remote trailhead.
            guard brief.startMode == .nearby, separation <= brief.startRadiusKilometers * 1000 else { continue }
            if let region {
                let lon = abs(first.longitude - region.center.longitude)
                guard abs(first.latitude - region.center.latitude) <= region.span.latitudeDelta / 2,
                      min(lon, 360 - lon) <= region.span.longitudeDelta / 2 else { continue }
            }
            let distance = zip(coordinates, coordinates.dropFirst()).reduce(0.0) {
                $0 + MKMapPoint($1.0).distance(to: MKMapPoint($1.1))
            }
            guard matchesRequestedDistance(actualMeters: distance, brief: brief) else { continue }
            let time = distance / 1000 * brief.paceMinutesPerKilometer
            let timePenalty = brief.useDuration ? abs(time - Double(brief.durationMinutes)) / Double(max(1, brief.durationMinutes)) : 0
            let distancePenalty = distancePreferencePenalty(actualMeters: distance, brief: brief)
            matches.append(ATHLTHCoachRouteSuggestion(coordinates: coordinates, start: first,
                distanceMeters: distance, predictedRunMinutes: time, distanceFromUserMeters: separation,
                score: distancePenalty + timePenalty * 0.15 + separation / 100_000 +
                    mappedPreferencePenalty(brief: brief, trail: trail) + (deprioritizedTrailIDs.contains(trail.id) ? 2 : 0),
                variation: matches.count + 1, shape: shape, sourceTrail: trail))
        }
        matches.sort { $0.score < $1.score }
        if requireSameCity, !matches.isEmpty {
            let geocoder = CLGeocoder()
            guard let city = try? await geocoder.reverseGeocodeLocation(location).first?.locality else { return [] }
            var verified: [ATHLTHCoachRouteSuggestion] = []
            for match in matches.prefix(5) {
                try Task.checkCancellation()
                let start = CLLocation(latitude: match.start.latitude, longitude: match.start.longitude)
                if let locality = try? await geocoder.reverseGeocodeLocation(start).first?.locality,
                   locality.localizedCaseInsensitiveCompare(city) == .orderedSame {
                    verified.append(match)
                }
                if verified.count == 3 { break }
            }
            return verified
        }
        var distinct: [ATHLTHCoachRouteSuggestion] = []
        for match in matches {
            guard !distinct.contains(where: {
                ATHLTHCoachRouteDiversity.isNearDuplicate($0.coordinates, match.coordinates)
            }) else { continue }
            distinct.append(match)
            if distinct.count == 3 { break }
        }
        return distinct
    }

    private static func routeWaypoints(
        from start: CLLocationCoordinate2D,
        radius: Double,
        bearing: Double,
        shape: ATHLTHCoachRouteBrief.RouteShape,
        destinationOverride: CLLocationCoordinate2D? = nil
    ) -> [CLLocationCoordinate2D] {
        let destination = destinationOverride ?? offset(
            from: start, distance: radius, bearing: bearing
        )
        if shape == .loop {
            let middle = offset(
                from: start, distance: radius, bearing: bearing + 110
            )
            return [start, destination, middle, start]
        }
        return [start, destination]
    }

    private static func tracedRoute(
        waypoints: [CLLocationCoordinate2D],
        shape: ATHLTHCoachRouteBrief.RouteShape,
        requests: LegCounter
    ) async throws -> (coordinates: [CLLocationCoordinate2D], distance: Double) {
        var coordinates: [CLLocationCoordinate2D] = []
        var meters = 0.0
        for index in waypoints.indices.dropFirst() {
            // Continue where the previous leg really ended, and close a loop
            // where it really began. Waypoints in between are only directions.
            let closesLoop = shape == .loop && index == waypoints.count - 1
            let from = coordinates.last ?? waypoints[index - 1]
            let to = closesLoop ? (coordinates.first ?? waypoints[index]) : waypoints[index]
            requests.total += 1
            let leg = try await walkingLeg(from: from, to: to, endTolerance: closesLoop ? 100 : 400)
            // Never bridge disconnected walking legs with a fabricated line.
            if let previous = coordinates.last, let next = leg.coordinates.first,
               MKMapPoint(previous).distance(to: MKMapPoint(next)) > 25 {
                throw GeneratorError.noWalkingRoute
            }
            coordinates.append(contentsOf:
                coordinates.isEmpty ? leg.coordinates : Array(leg.coordinates.dropFirst())
            )
            meters += leg.distance
        }
        return (coordinates, meters)
    }

    private static func searchQueries(for brief: ATHLTHCoachRouteBrief) -> [String] {
        if !brief.surroundings.isEmpty {
            return ATHLTHCoachRouteBrief.Surrounding.allCases.filter { brief.surroundings.contains($0) }.map { $0.searchName + " tursti" }
        }
        if let hike = brief.hikePreference {
            switch hike {
            case .any: return ["tursti", "turområde", "turparkering"]
            case .forest: return ["skog", "skogstur", "tursti"]
            case .nature: return ["naturreservat", "utsiktspunkt", "turområde"]
            case .mountain: return ["fjelltur", "fjelltopp", "tursti"]
            case .water: return ["tursti ved vann", "innsjø", "strand"]
            case .cabin: return ["turisthytte", "DNT hytte", "markastue"]
            }
        }
        if brief.surface == .path || brief.surface == .mountain || brief.setting == .quietNature {
            return ["tursti", "skogssti", "turområde", "naturreservat"]
        }
        if brief.setting == .central || brief.setting == .streets || brief.surface == .asphalt {
            return [ATHLTHLocalization.choose(english: "pedestrian path", norwegian: "gangvei"), "park"]
        }
        return [ATHLTHLocalization.choose(english: "recreation area", norwegian: "turområde"), "park"]
    }

    private static func localPlaces(brief: ATHLTHCoachRouteBrief,
                                    center: CLLocationCoordinate2D,
                                    radius: Double) async -> [CLLocationCoordinate2D] {
        var results: [CLLocationCoordinate2D] = []
        let origin = CLLocation(latitude: center.latitude, longitude: center.longitude)
        for query in searchQueries(for: brief) {
            if Task.isCancelled { break }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = MKCoordinateRegion(center: center,
                latitudinalMeters: max(radius * 2, 1000),
                longitudinalMeters: max(radius * 2, 1000))
            guard let response = try? await MKLocalSearch(request: request).start() else { continue }
            for item in response.mapItems {
                let point = item.placemark.coordinate
                guard CLLocationCoordinate2DIsValid(point) else { continue }
                let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
                let meters = origin.distance(from: location)
                guard meters >= 150, meters <= radius,
                      !results.contains(where: {
                          location.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < 100
                      }) else { continue }
                results.append(point)
                if results.count >= 12 { return results }
            }
        }
        return results
    }

    @MainActor
    private final class LegCounter {
        var total = 0
    }

    private struct DestinationSeed {
        let bearing: Double
        let point: CLLocationCoordinate2D?
    }

    private static func destinationSeeds(brief: ATHLTHCoachRouteBrief,
                                         start: CLLocationCoordinate2D) async -> [DestinationSeed] {
        let radius = max(500, min(brief.targetMeters, 15000))
        let candidates = await localPlaces(brief: brief, center: start, radius: radius)
        var seeds: [DestinationSeed] = []
        for candidate in candidates {
            let dy = candidate.latitude - start.latitude
            let dx = (candidate.longitude - start.longitude) * cos(start.latitude * .pi / 180)
            let bearing = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            guard !seeds.contains(where: { min(abs($0.bearing - bearing), 360 - abs($0.bearing - bearing)) < 30 }) else { continue }
            seeds.append(DestinationSeed(bearing: bearing, point: candidate))
            if seeds.count == 4 { break }
        }
        return seeds
    }

    private static func resolvedStart(
        brief: ATHLTHCoachRouteBrief,
        location: CLLocationCoordinate2D,
        region: MKCoordinateRegion? = nil,
        requireSameCity: Bool = false
    ) async throws -> CLLocationCoordinate2D {
        guard brief.startMode == .nearby else { return location }
        let radius = brief.startRadiusKilometers * 1000
        let current = CLLocation(latitude: location.latitude, longitude: location.longitude)
        let matches = await localPlaces(brief: brief, center: location, radius: radius)
            .map { position in
                (position, current.distance(from: CLLocation(latitude: position.latitude, longitude: position.longitude)))
            }.sorted { $0.1 < $1.1 }
        try Task.checkCancellation()
        let withinRegion = matches.filter { candidate in
            guard let region else { return true }
            let lon = abs(candidate.0.longitude - region.center.longitude)
            return abs(candidate.0.latitude - region.center.latitude) <= region.span.latitudeDelta / 2 &&
                min(lon, 360 - lon) <= region.span.longitudeDelta / 2
        }
        if requireSameCity {
            let geocoder = CLGeocoder()
            guard let locality = try await geocoder.reverseGeocodeLocation(current).first?.locality else {
                throw GeneratorError.noNearbyStart
            }
            for candidate in withinRegion.prefix(5) {
                try Task.checkCancellation()
                let place = CLLocation(latitude: candidate.0.latitude, longitude: candidate.0.longitude)
                if let candidateCity = try? await geocoder.reverseGeocodeLocation(place).first?.locality,
                   candidateCity.localizedCaseInsensitiveCompare(locality) == .orderedSame { return candidate.0 }
            }
            throw GeneratorError.noNearbyStart
        }
        guard let candidate = withinRegion.first else { throw GeneratorError.noNearbyStart }
        return candidate.0
    }

    private static func offset(
        from coordinate: CLLocationCoordinate2D,
        distance: Double, bearing: Double
    ) -> CLLocationCoordinate2D {
        let radians = bearing * .pi / 180
        let latitude = coordinate.latitude + cos(radians) * distance / 111_320
        let longitude = coordinate.longitude + sin(radians) * distance /
            max(111_320 * cos(coordinate.latitude * .pi / 180), 1000)
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    private static func walkingLeg(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        endTolerance: Double
    ) async throws -> (coordinates: [CLLocationCoordinate2D], distance: Double) {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = .walking
        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.first, route.polyline.pointCount >= 2 else {
            throw GeneratorError.noWalkingRoute
        }
        var points = [CLLocationCoordinate2D](
            repeating: CLLocationCoordinate2D(),
            count: route.polyline.pointCount
        )
        route.polyline.getCoordinates(
            &points, range: NSRange(location: 0, length: route.polyline.pointCount)
        )
        guard let first = points.first, let last = points.last,
              MKMapPoint(first).distance(to: MKMapPoint(start)) <= 200,
              MKMapPoint(last).distance(to: MKMapPoint(end)) <= endTolerance else {
            throw GeneratorError.noWalkingRoute
        }
        return (points, route.distance)
    }
}


/// Bounded, distance-spaced overlap; not a safety measure.
enum ATHLTHCoachRouteDiversity {
    private static func samples(_ coordinates: [CLLocationCoordinate2D]) -> [MKMapPoint] {
        guard coordinates.count >= 2, coordinates.allSatisfy(CLLocationCoordinate2DIsValid) else { return [] }
        let points = coordinates.map { MKMapPoint($0) }
        var cumulative = [0.0]
        for (a, b) in zip(points, points.dropFirst()) {
            cumulative.append(cumulative.last! + a.distance(to: b))
        }
        guard let total = cumulative.last, total.isFinite, total > 0 else { return [] }
        let count = max(2, min(80, Int(min(79, ceil(total / 35))) + 1))
        var segment = 1
        return (0..<count).map { index in
            let target = total * Double(index) / Double(count - 1)
            while segment < points.count - 1 && cumulative[segment] < target { segment += 1 }
            let a = points[segment - 1], b = points[segment]
            let length = cumulative[segment] - cumulative[segment - 1]
            let fraction = length > 0 ? (target - cumulative[segment - 1]) / length : 0
            return MKMapPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction)
        }
    }

    /// Locate a fraction along actual travelled distance, not vertex index.
    static func coordinate(at fraction: Double, in coordinates: [CLLocationCoordinate2D]) -> CLLocationCoordinate2D? {
        guard fraction.isFinite, coordinates.count >= 2,
              coordinates.allSatisfy(CLLocationCoordinate2DIsValid) else { return nil }
        let points = coordinates.map { MKMapPoint($0) }
        var cumulative = [0.0]
        for (a, b) in zip(points, points.dropFirst()) {
            cumulative.append(cumulative.last! + a.distance(to: b))
        }
        guard let total = cumulative.last, total.isFinite, total > 0 else { return nil }
        let target = min(1, max(0, fraction)) * total
        if target == 0 { return coordinates.first }
        if target == total { return coordinates.last }
        guard let index = (1..<points.count).first(where: {
            cumulative[$0] >= target && cumulative[$0] > cumulative[$0 - 1]
        }) else { return nil }
        let ratio = (target - cumulative[index - 1]) / (cumulative[index] - cumulative[index - 1])
        let a = points[index - 1], b = points[index]
        return MKMapPoint(x: a.x + (b.x - a.x) * ratio, y: a.y + (b.y - a.y) * ratio).coordinate
    }

    /// Penalize a loop that repeatedly traverses the same segment in
    /// opposite directions. Nearby junctions alone are not enough.
    static func loopRetraceRatio(_ coordinates: [CLLocationCoordinate2D]) -> Double {
        let points = samples(coordinates)
        guard points.count >= 8 else { return 0 }
        var repeated = 0
        let segmentCount = points.count - 1
        for i in 0..<segmentCount {
            let a = points[i], b = points[i + 1]
            guard i >= 4, a.distance(to: b) >= 15 else { continue }
            let isReverse = (0..<(i - 2)).contains { j in
                a.distance(to: points[j + 1]) <= 20 &&
                b.distance(to: points[j]) <= 20 &&
                points[j].distance(to: points[j + 1]) >= 15
            }
            if isReverse { repeated += 1 }
        }
        return Double(repeated) / Double(segmentCount)
    }

    static func isNearDuplicate(_ a: [CLLocationCoordinate2D], _ b: [CLLocationCoordinate2D]) -> Bool {
        let first = samples(a), second = samples(b)
        guard !first.isEmpty, !second.isEmpty else { return false }
        func overlap(_ lhs: [MKMapPoint], _ rhs: [MKMapPoint]) -> Double {
            Double(lhs.filter { point in rhs.contains { point.distance(to: $0) <= 45 } }.count) / Double(lhs.count)
        }
        return min(overlap(first, second), overlap(second, first)) >= 0.82
    }
}
