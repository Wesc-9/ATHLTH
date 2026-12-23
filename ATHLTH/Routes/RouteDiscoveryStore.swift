import CoreLocation
import Foundation
import MapKit
import Supabase

struct CommunityRouteRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let ownerID: UUID
    let title: String
    let visibility: ProfileVisibility
    let coordinates: [RouteCoordinate]
    let distanceKilometers: Double
    let elevationGainMeters: Double?
    let startName: String?
    let endName: String?
    let expectedTravelTimeSeconds: TimeInterval?
    let routeSource: String?
    let tags: [String]?
    let surfacePercentages: [String: Int]?
    let centerLatitude: Double
    let centerLongitude: Double
    let createdAt: Date
    let updatedAt: Date
    var previewOnly: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case title
        case visibility
        case coordinates
        case distanceKilometers = "distance_kilometers"
        case elevationGainMeters = "elevation_gain_meters"
        case startName = "start_name"
        case endName = "end_name"
        case expectedTravelTimeSeconds = "expected_travel_time_seconds"
        case routeSource = "route_source"
        case tags
        case surfacePercentages = "surface_percentages"
        case centerLatitude = "center_latitude"
        case centerLongitude = "center_longitude"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case previewOnly = "preview_only"
    }

    var centerCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: centerLatitude,
            longitude: centerLongitude
        )
    }

    var trainingRoute: TrainingRoute {
        TrainingRoute(
            id: id,
            ownerID: ownerID,
            title: title,
            visibility: visibility,
            coordinates: coordinates,
            distanceKilometers: distanceKilometers,
            elevationGainMeters: elevationGainMeters,
            importedFilename: nil,
            createdAt: createdAt,
            startName: startName,
            endName: endName,
            expectedTravelTimeSeconds: expectedTravelTimeSeconds,
            routeSource: routeSource,
            tags: tags,
            surfacePercentages: surfacePercentages
        )
    }
}

/// A bounded local lookup prevents the global newest-routes page from
/// crowding older routes out of the Explore map in a particular city.
struct RouteDiscoveryNearbyBounds {
    let minLatitude: Double
    let maxLatitude: Double
    let minLongitude: Double?
    let maxLongitude: Double?

    init?(coordinate: CLLocationCoordinate2D, radiusKilometers: Double) {
        guard CLLocationCoordinate2DIsValid(coordinate),
              coordinate.latitude.isFinite,
              coordinate.longitude.isFinite,
              radiusKilometers.isFinite,
              radiusKilometers > 0 else { return nil }

        let latitudeDelta = radiusKilometers / 111.2
        let latitudeRadians = coordinate.latitude * .pi / 180
        let longitudeDelta = radiusKilometers /
            (111.2 * max(0.01, abs(cos(latitudeRadians))))
        minLatitude = max(-90, coordinate.latitude - latitudeDelta)
        maxLatitude = min(90, coordinate.latitude + latitudeDelta)

        // Near the dateline/poles the longitude range wraps. Use the
        // latitude-only server filter and exact distance check locally.
        if longitudeDelta >= 180 ||
            coordinate.longitude - longitudeDelta < -180 ||
            coordinate.longitude + longitudeDelta > 180 {
            minLongitude = nil
            maxLongitude = nil
        } else {
            minLongitude = coordinate.longitude - longitudeDelta
            maxLongitude = coordinate.longitude + longitudeDelta
        }
    }
}

/// The exact visible viewport is the source of truth for Explore searches.
/// Bounds are intentionally not tied to the user's GPS position.
struct RouteDiscoveryRegionBounds {
    let center: CLLocationCoordinate2D
    let latitudeSpan: Double
    let longitudeSpan: Double
    let south: Double
    let north: Double
    let west: Double?
    let east: Double?

    init?(region: MKCoordinateRegion) {
        let latitude = region.center.latitude
        let longitude = region.center.longitude
        let latDelta = region.span.latitudeDelta
        let lonDelta = region.span.longitudeDelta
        guard CLLocationCoordinate2DIsValid(region.center),
              latDelta.isFinite, lonDelta.isFinite,
              latDelta > 0, lonDelta > 0 else { return nil }

        center = region.center
        latitudeSpan = latDelta
        longitudeSpan = lonDelta
        south = max(-90, latitude - latDelta / 2)
        north = min(90, latitude + latDelta / 2)
        if lonDelta >= 360 ||
            longitude - lonDelta / 2 < -180 ||
            longitude + lonDelta / 2 > 180 {
            west = nil
            east = nil
        } else {
            west = longitude - lonDelta / 2
            east = longitude + lonDelta / 2
        }
    }

    func contains(latitude: Double, longitude: Double) -> Bool {
        guard latitude.isFinite, longitude.isFinite,
              latitude >= south, latitude <= north else { return false }
        if longitudeSpan >= 360 { return true }
        let delta = abs(
            (longitude - center.longitude + 540)
                .truncatingRemainder(dividingBy: 360) - 180
        )
        return delta <= longitudeSpan / 2
    }
}

private struct CommunityRouteWrite: Encodable {
    let id: UUID
    let ownerID: UUID
    let title: String
    let visibility: ProfileVisibility
    let coordinates: [RouteCoordinate]
    let distanceKilometers: Double
    let elevationGainMeters: Double?
    let startName: String?
    let endName: String?
    let expectedTravelTimeSeconds: TimeInterval?
    let routeSource: String?
    let tags: [String]?
    let surfacePercentages: [String: Int]?
    let centerLatitude: Double
    let centerLongitude: Double
    let createdAt: Date
    let updatedAt: Date
    var marketplaceShape: String? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case title
        case visibility
        case coordinates
        case distanceKilometers = "distance_kilometers"
        case elevationGainMeters = "elevation_gain_meters"
        case startName = "start_name"
        case endName = "end_name"
        case expectedTravelTimeSeconds = "expected_travel_time_seconds"
        case routeSource = "route_source"
        case tags
        case surfacePercentages = "surface_percentages"
        case centerLatitude = "center_latitude"
        case centerLongitude = "center_longitude"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case marketplaceShape = "marketplace_shape"
    }
}

enum ATHLTHRoutePublicationStatus: Equatable {
    case privateRoute, notUploaded, pending, approved, rejected, unavailable

    var title: String {
        switch self {
        case .privateRoute: return ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
        case .notUploaded: return ATHLTHLocalization.choose(english: "Saved locally · not published", norwegian: "Lagret lokalt · ikke publisert")
        case .pending: return ATHLTHLocalization.choose(english: "Awaiting review", norwegian: "Venter på godkjenning")
        case .approved: return ATHLTHLocalization.choose(english: "Approved for sharing", norwegian: "Godkjent for deling")
        case .rejected: return ATHLTHLocalization.choose(english: "Not approved for sharing", norwegian: "Ikke godkjent for deling")
        case .unavailable: return ATHLTHLocalization.choose(english: "Publication status unavailable", norwegian: "Publiseringsstatus utilgjengelig")
        }
    }
}

@MainActor
final class SupabaseRouteDiscoveryService {
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    func loadDiscoverableRoutes(
        limit: Int = 48
    ) async throws -> [CommunityRouteRecord] {
        // Community surfaces only need a bounded discovery window. Keeping
        // hundreds of full GPS polylines resident at once creates avoidable
        // JSON, memory and MapKit pressure. Full owned routes remain stored
        // separately in AppSessionStore.
        try await client
            .from("community_routes")
            .select()
            .order("created_at", ascending: false)
            .limit(min(max(limit, 12), 80))
            .execute()
            .value
    }

    func loadDiscoverableRoutes(
        near location: CLLocation,
        radiusKilometers: Double = 50,
        limit: Int = 80
    ) async throws -> [CommunityRouteRecord] {
        guard let bounds = RouteDiscoveryNearbyBounds(
            coordinate: location.coordinate,
            radiusKilometers: radiusKilometers
        ) else { return [] }

        var query = client.from("community_routes")
            .select()
            .gte("center_latitude", value: bounds.minLatitude)
            .lte("center_latitude", value: bounds.maxLatitude)

        if let west = bounds.minLongitude,
           let east = bounds.maxLongitude {
            query = query.gte("center_longitude", value: west)
                .lte("center_longitude", value: east)
        }

        let candidates: [CommunityRouteRecord] = try await query
            .order("created_at", ascending: false)
            .limit(min(max(limit, 12), 100))
            .execute()
            .value

        let maxDistance = radiusKilometers * 1_000
        return candidates.filter { route in
            CLLocation(
                latitude: route.centerLatitude,
                longitude: route.centerLongitude
            ).distance(from: location) <= maxDistance
        }
    }

    func loadDiscoverableRoutes(
        in region: MKCoordinateRegion,
        limit: Int = 100
    ) async throws -> [CommunityRouteRecord] {
        guard let bounds = RouteDiscoveryRegionBounds(region: region)
        else { return [] }

        var query = client.from("community_routes")
            .select()
            .gte("center_latitude", value: bounds.south)
            .lte("center_latitude", value: bounds.north)

        if let west = bounds.west, let east = bounds.east {
            query = query.gte("center_longitude", value: west)
                .lte("center_longitude", value: east)
        }

        let candidates: [CommunityRouteRecord] = try await query
            .order("created_at", ascending: false)
            .limit(min(max(limit, 12), 100))
            .execute()
            .value
        return candidates.filter {
            bounds.contains(
                latitude: $0.centerLatitude,
                longitude: $0.centerLongitude
            )
        }
    }

    private struct OverviewParams: Encodable {
        let p_south: Double
        let p_north: Double
        let p_west: Double?
        let p_east: Double?
        let p_limit: Int
    }

    func loadOverviews(in region: MKCoordinateRegion) async throws -> [CommunityRouteRecord] {
        guard let bounds = RouteDiscoveryRegionBounds(region: region) else { return [] }
        let rows: [CommunityRouteRecord] = try await client
            .rpc("explore_route_overviews", params: OverviewParams(
                p_south: bounds.south, p_north: bounds.north,
                p_west: bounds.west, p_east: bounds.east, p_limit: 100
            ))
            .execute().value
        return rows.filter { bounds.contains(latitude: $0.centerLatitude, longitude: $0.centerLongitude) }
    }

    func loadFullRoute(id: UUID) async throws -> CommunityRouteRecord? {
        let rows: [CommunityRouteRecord] = try await client
            .from("community_routes").select().eq("id", value: id).limit(1).execute().value
        return rows.first
    }

    func searchRoutes(
        _ query: String,
        limit: Int = 24
    ) async throws -> [CommunityRouteRecord] {
        let clean = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard clean.count >= 2 else { return [] }

        let boundedLimit = min(max(limit, 8), 40)
        let pattern = "%\(clean)%"

        async let titleRows: [CommunityRouteRecord] = client
            .from("community_routes")
            .select()
            .ilike("title", pattern: pattern)
            .limit(boundedLimit)
            .execute()
            .value

        async let startRows: [CommunityRouteRecord] = client
            .from("community_routes")
            .select()
            .ilike("start_name", pattern: pattern)
            .limit(boundedLimit)
            .execute()
            .value

        async let endRows: [CommunityRouteRecord] = client
            .from("community_routes")
            .select()
            .ilike("end_name", pattern: pattern)
            .limit(boundedLimit)
            .execute()
            .value

        let (titles, starts, ends) = try await (
            titleRows,
            startRows,
            endRows
        )
        let rows = titles + starts + ends
        var seen = Set<UUID>()

        return rows
            .filter { seen.insert($0.id).inserted }
            .prefix(boundedLimit)
            .map { $0 }
    }

    private struct PublicationRoute: Decodable {
        let review_version: Int
        let visibility: ProfileVisibility
    }

    private struct PublicationReview: Decodable {
        let status: String
    }

    func publicationStatus(for route: TrainingRoute) async throws -> ATHLTHRoutePublicationStatus {
        if route.visibility == .privateOnly { return .privateRoute }
        let rows: [PublicationRoute] = try await client.from("community_routes")
            .select("review_version,visibility").eq("id", value: route.id)
            .eq("owner_id", value: route.ownerID).limit(1).execute().value
        guard let row = rows.first, row.visibility == route.visibility else { return .notUploaded }
        let reviews: [PublicationReview] = try await client.from("athlth_marketplace_review_versions")
            .select("status").eq("source_type", value: "community_route")
            .eq("item_id", value: route.id).eq("owner_id", value: route.ownerID)
            .eq("revision", value: row.review_version).limit(1).execute().value
        switch reviews.first?.status {
        case "approved": return .approved
        case "pending": return .pending
        case "rejected": return .rejected
        default: return .unavailable
        }
    }

    func publish(_ route: TrainingRoute, insertOnly: Bool = false) async throws {
        // Sanitize at the final outbound boundary. UI-only cropping would
        // still expose the original GPS trace through community_routes.
        guard let shared = ATHLTHRouteHomePrivacyPolicy.sharedVersion(of: route)
        else { throw ATHLTHRouteHomePrivacyError.insufficientSafeRoute }
        guard let center = shared.discoveryCenterCoordinate else {
            throw ATHLTHRouteHomePrivacyError.insufficientSafeRoute
        }

        let payload = CommunityRouteWrite(
            id: shared.id,
            ownerID: shared.ownerID,
            title: shared.title,
            visibility: shared.visibility,
            coordinates: shared.coordinates,
            distanceKilometers: shared.distanceKilometers,
            elevationGainMeters: shared.elevationGainMeters,
            startName: shared.startName,
            endName: shared.endName,
            expectedTravelTimeSeconds: shared.expectedTravelTimeSeconds,
            routeSource: shared.routeSource,
            tags: shared.tags ?? [],
            surfacePercentages: shared.surfacePercentages ?? [:],
            centerLatitude: center.latitude,
            centerLongitude: center.longitude,
            createdAt: shared.createdAt,
            updatedAt: Date(),
            marketplaceShape: {
                switch ATHLTHRouteDetailsPolicy.shape(shared) {
                case .loop: return "loop"
                case .pointToPoint: return "oneWay"
                case .outAndBack: return "returnTrip"
                }
            }()
        )

        if insertOnly {
            // Never overwrite a concurrent update or a more restrictive
            // visibility setting during background reconciliation.
            try await client.from("community_routes").insert(payload).execute()
        } else {
            try await client.from("community_routes").upsert(payload, onConflict: "id").execute()
        }
    }

    private struct ExistingPublicationID: Decodable { let id: UUID }
    private struct HistoricalReview: Decodable { let item_id: UUID }

    func repairMissingPublications(_ routes: [TrainingRoute], ownerID: UUID) async throws {
        let candidates = routes.filter {
            $0.ownerID == ownerID && $0.visibility != .privateOnly &&
            ATHLTHPersonalSharePolicy.route($0, ownerID: ownerID)
        }
        guard !candidates.isEmpty else { return }
        let ids = candidates.map { $0.id.uuidString.lowercased() }
        let existing: [ExistingPublicationID] = try await client.from("community_routes")
            .select("id").eq("owner_id", value: ownerID).in("id", values: ids).execute().value
        let existingIDs = Set(existing.map(\.id))
        let missing = candidates.filter { !existingIDs.contains($0.id) }
        guard !missing.isEmpty else { return }
        let history: [HistoricalReview] = try await client.from("athlth_marketplace_review_versions")
            .select("item_id").eq("source_type", value: "community_route")
            .eq("owner_id", value: ownerID)
            .in("item_id", values: missing.map { $0.id.uuidString.lowercased() }).execute().value
        let historicalIDs = Set(history.map(\.item_id))
        for route in missing where !historicalIDs.contains(route.id) {
            try Task.checkCancellation()
            // Previously reviewed/deleted routes are not resurrected. Existing
            // records are never changed by the automatic repair.
            do { try await publish(route, insertOnly: true) }
            catch { continue }
        }
    }

    func ownedRouteIDs(ownerID: UUID) async throws -> [UUID] {
        let rows: [ExistingPublicationID] = try await client.from("community_routes")
            .select("id").eq("owner_id", value: ownerID)
            .order("created_at", ascending: false).limit(500).execute().value
        return rows.map(\.id)
    }

    func loadOwnedRoutes(ids: [UUID], ownerID: UUID) async throws -> [CommunityRouteRecord] {
        try await client.from("community_routes")
            .select().eq("owner_id", value: ownerID)
            .in("id", values: ids.map { $0.uuidString.lowercased() })
            .execute().value
    }

    func remove(routeID: UUID) async throws {
        try await client
            .from("community_routes")
            .delete()
            .eq("id", value: routeID)
            .execute()
    }
}

@MainActor
final class RouteDiscoveryStore: ObservableObject {
    @Published private(set) var routes: [CommunityRouteRecord] = []
    /// Explore-specific geographic page, independent of other route lists.
    @Published private(set) var localRoutes: [CommunityRouteRecord] = []
    @Published private(set) var searchResults: [CommunityRouteRecord] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingNearby = false
    @Published var errorMessage: String?

    private let service: SupabaseRouteDiscoveryService
    private var lastRefreshAt: Date?
    private var lastNearbyRefreshAt: Date?
    private var lastNearbyCenter: CLLocation?
    private var lastNearbyRadius: Double?
    private var searchGeneration: UInt64 = 0
    private var nearbyGeneration: UInt64 = 0
    private var viewportTask: Task<Void, Never>?
    private var repairAccount: UUID?
    private var repairCursor = 0
    private var lastRepairAt: Date?
    private var repairingPublications = false

    init(
        service: SupabaseRouteDiscoveryService =
            SupabaseRouteDiscoveryService()
    ) {
        self.service = service
    }

    func refresh(force: Bool = false) async {
        if !force,
           let lastRefreshAt,
           Date().timeIntervalSince(lastRefreshAt) < 180,
           !routes.isEmpty {
            return
        }

        guard !isLoading else { return }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loadedRoutes = try await service.loadDiscoverableRoutes()

            guard !Task.isCancelled else { return }

            routes = loadedRoutes
            lastRefreshAt = Date()
            errorMessage = nil
        } catch is CancellationError {
            // Pull-to-refresh and SwiftUI view tasks may legitimately
            // cancel an in-flight discovery request. Do not surface
            // cancellation as a user-facing Community error.
            return
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    func refreshNearby(
        near location: CLLocation,
        radiusKilometers: Double = 50,
        force: Bool = false
    ) async {
        guard CLLocationCoordinate2DIsValid(location.coordinate),
              radiusKilometers.isFinite, radiusKilometers > 0 else { return }

        if !force,
           let lastNearbyRefreshAt,
           let lastNearbyCenter, lastNearbyRadius == radiusKilometers,
           Date().timeIntervalSince(lastNearbyRefreshAt) < 180,
           location.distance(from: lastNearbyCenter) < min(1_500, radiusKilometers * 100) {
            return
        }

        // Home is lower priority than a deliberate Explore viewport search.
        guard !isLoadingNearby else { return }
        nearbyGeneration &+= 1
        let generation = nearbyGeneration
        isLoadingNearby = true
        defer { if nearbyGeneration == generation { isLoadingNearby = false } }

        do {
            let found = try await service.loadDiscoverableRoutes(
                near: location,
                radiusKilometers: radiusKilometers
            )
            guard !Task.isCancelled, nearbyGeneration == generation else { return }
            localRoutes = found
            lastNearbyCenter = location
            lastNearbyRadius = radiusKilometers
            lastNearbyRefreshAt = Date()
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            if nearbyGeneration == generation, localRoutes.isEmpty && routes.isEmpty {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Replace the Explore viewport result rather than appending all previous
    /// areas. Other screens keep their existing global route catalogue.
    func refreshVisibleRegion(
        _ region: MKCoordinateRegion
    ) async {
        guard RouteDiscoveryRegionBounds(region: region) != nil else { return }
        nearbyGeneration &+= 1
        let generation = nearbyGeneration
        viewportTask?.cancel()
        isLoadingNearby = true
        let task = Task { @MainActor in
            defer {
                if nearbyGeneration == generation { isLoadingNearby = false }
            }
            do {
                let found = try await service.loadOverviews(in: region)
                guard !Task.isCancelled, nearbyGeneration == generation else { return }
                localRoutes = found
                lastNearbyRefreshAt = nil
                lastNearbyCenter = nil
                lastNearbyRadius = nil
                errorMessage = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, nearbyGeneration == generation else { return }
                // Leave the previous usable viewport on screen during errors.
                errorMessage = error.localizedDescription
            }
        }
        viewportTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if nearbyGeneration == generation { viewportTask = nil }
    }

    func loadFullExploreRoute(id: UUID) async throws -> TrainingRoute? {
        try await service.loadFullRoute(id: id)?.trainingRoute
    }

    func search(_ query: String) async {
        searchGeneration &+= 1
        let generation = searchGeneration
        let requestedQuery = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard requestedQuery.count >= 2 else {
            searchResults = []
            return
        }

        do {
            let results = try await service.searchRoutes(requestedQuery)
            guard !Task.isCancelled, generation == searchGeneration else { return }
            searchResults = results
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, generation == searchGeneration else { return }
            searchResults = []
        }
    }

    func clearSearch() {
        searchGeneration &+= 1
        searchResults = []
    }

    func publicationStatus(for route: TrainingRoute) async -> ATHLTHRoutePublicationStatus {
        do { return try await service.publicationStatus(for: route) }
        catch { return .unavailable }
    }

    func publishAndCheck(_ route: TrainingRoute) async -> ATHLTHRoutePublicationStatus {
        do {
            do {
                try await service.publish(route)
            } catch let error as URLError where error.code == .timedOut || error.code == .networkConnectionLost {
                try await Task.sleep(for: .seconds(1))
                try await service.publish(route)
            }
            let status = try await service.publicationStatus(for: route)
            await refresh(force: true)
            return status
        } catch {
            errorMessage = error.localizedDescription
            return .unavailable
        }
    }

    func publish(_ route: TrainingRoute) async {
        _ = await publishAndCheck(route)
    }

    func remove(routeID: UUID) async {
        do {
            try await service.remove(routeID: routeID)
            routes.removeAll { $0.id == routeID }
            localRoutes.removeAll { $0.id == routeID }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Saved routes live on the device. Bring the account's own copies back
    /// after a new installation or on another device.
    /// Returns false when the account could not be read.
    func restoreOwnedRoutes(into session: AppSessionStore) async -> Bool {
        let ownerID = session.profile.userID
        guard session.signedIn, !session.previewModeEnabled else { return true }
        do {
            let accountIDs = try await service.ownedRouteIDs(ownerID: ownerID)
            guard session.profile.userID == ownerID else { return true }
            let missing = session.missingOwnedRouteIDs(among: accountIDs)
            for start in stride(from: 0, to: missing.count, by: 20) {
                try Task.checkCancellation()
                let batch = Array(missing[start..<min(start + 20, missing.count)])
                let rows = try await service.loadOwnedRoutes(ids: batch, ownerID: ownerID)
                guard session.profile.userID == ownerID else { return true }
                session.restoreOwnedRoutes(rows.map(\.trainingRoute), ownerID: ownerID)
            }
            return true
        } catch {
            return Task.isCancelled || error is CancellationError
        }
    }

    func reconcileMissingPublications(_ ownedRoutes: [TrainingRoute], ownerID: UUID) async {
        guard !repairingPublications else { return }
        if repairAccount != ownerID {
            repairAccount = ownerID
            repairCursor = 0
            lastRepairAt = nil
        }
        if let lastRepairAt, Date().timeIntervalSince(lastRepairAt) < 300 { return }
        let eligible = ownedRoutes.filter {
            $0.ownerID == ownerID && $0.visibility != .privateOnly &&
            ATHLTHPersonalSharePolicy.route($0, ownerID: ownerID)
        }.sorted { $0.id.uuidString < $1.id.uuidString }
        guard !eligible.isEmpty else { return }
        if repairCursor >= eligible.count { repairCursor = 0 }
        let batch = Array(eligible.dropFirst(repairCursor).prefix(20))
        repairingPublications = true
        defer { repairingPublications = false }
        do {
            try await service.repairMissingPublications(batch, ownerID: ownerID)
            guard !Task.isCancelled, repairAccount == ownerID else { return }
            repairCursor += batch.count
            lastRepairAt = Date()
        } catch { lastRepairAt = Date() }
    }

    func nearbyRoutes(
        from location: CLLocation,
        radiusKilometers: Double = 35
    ) -> [CommunityRouteRecord] {
        guard CLLocationCoordinate2DIsValid(location.coordinate),
              radiusKilometers.isFinite, radiusKilometers > 0 else { return [] }
        let radiusMeters = radiusKilometers * 1_000
        let matches = routes.compactMap { route -> (route: CommunityRouteRecord, meters: Double)? in
            let center = CLLocationCoordinate2D(latitude: route.centerLatitude, longitude: route.centerLongitude)
            guard CLLocationCoordinate2DIsValid(center) else { return nil }
            let meters = CLLocation(latitude: center.latitude, longitude: center.longitude).distance(from: location)
            guard meters.isFinite, meters >= 0, meters <= radiusMeters else { return nil }
            return (route, meters)
        }
        return matches.sorted { $0.meters < $1.meters }.map { $0.route }
    }
}

extension TrainingRoute {
    var discoveryCenterCoordinate: CLLocationCoordinate2D? {
        guard !coordinates.isEmpty else { return nil }

        let latitude =
            coordinates.reduce(0) { $0 + $1.latitude } /
            Double(coordinates.count)
        let longitude =
            coordinates.reduce(0) { $0 + $1.longitude } /
            Double(coordinates.count)

        return CLLocationCoordinate2D(
            latitude: latitude,
            longitude: longitude
        )
    }
}
