@preconcurrency import CoreLocation
import MapKit
import Combine
import Supabase
import SwiftUI
import UIKit

@MainActor
final class HomeLocationStore: NSObject, ObservableObject, CLLocationManagerDelegate, @unchecked Sendable {
    @Published private(set) var location: CLLocation?
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var isUpdating = false
    @Published var errorMessage: String?

    private let manager = CLLocationManager()
    private var acceptsLocationUpdates = false

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 75
        manager.pausesLocationUpdatesAutomatically = true
    }

    var canShowUserLocation: Bool {
        authorizationStatus == .authorizedWhenInUse ||
        authorizationStatus == .authorizedAlways
    }

    func start() {
        acceptsLocationUpdates = true
        authorizationStatus = manager.authorizationStatus

        switch authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()

        case .authorizedAlways, .authorizedWhenInUse:
            isUpdating = true
            manager.requestLocation()

        case .denied, .restricted:
            isUpdating = false
            errorMessage =
                ATHLTHLocalization.choose(english: "Location access is needed to center Around You on your current position.", norwegian: "Posisjonstilgang er nødvendig for å vise det som er rundt deg.")

        @unknown default:
            break
        }
    }

    func refresh() {
        acceptsLocationUpdates = true
        guard canShowUserLocation else {
            start()
            return
        }

        isUpdating = true
        manager.requestLocation()
    }

    func stop() {
        acceptsLocationUpdates = false
        manager.stopUpdatingLocation()
        isUpdating = false
    }

    nonisolated func locationManagerDidChangeAuthorization(
        _ manager: CLLocationManager
    ) {
        let status = manager.authorizationStatus

        Task { @MainActor [weak self] in
            guard let self else { return }

            self.authorizationStatus = status
            guard self.acceptsLocationUpdates else { return }

            if self.canShowUserLocation {
                self.errorMessage = nil
                self.isUpdating = true
                self.manager.requestLocation()
            } else if status == .denied || status == .restricted {
                self.isUpdating = false
                self.errorMessage =
                    ATHLTHLocalization.choose(english: "Location access is off. Enable it in iOS Settings to show nearby routes and events.", norwegian: "Posisjonstilgang er av. Slå den på i iOS-innstillingene for å se ruter og arrangementer i nærheten.")
            }
        }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard let newest = locations.last else { return }

        let latitude = newest.coordinate.latitude
        let longitude = newest.coordinate.longitude
        let altitude = newest.altitude
        let horizontalAccuracy = newest.horizontalAccuracy
        let verticalAccuracy = newest.verticalAccuracy
        let course = newest.course
        let speed = newest.speed
        let timestamp = newest.timestamp

        Task { @MainActor [weak self] in
            guard let self, self.acceptsLocationUpdates else { return }
            self.location = CLLocation(
                coordinate: CLLocationCoordinate2D(
                    latitude: latitude,
                    longitude: longitude
                ),
                altitude: altitude,
                horizontalAccuracy: horizontalAccuracy,
                verticalAccuracy: verticalAccuracy,
                course: course,
                speed: speed,
                timestamp: timestamp
            )
            self.isUpdating = false
            self.errorMessage = nil
        }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        let temporarilyUnavailable = (error as? CLError)?.code == .locationUnknown
        let message = error.localizedDescription

        Task { @MainActor [weak self] in
            guard let self, self.acceptsLocationUpdates else { return }
            // requestLocation is one-shot: a transient failure must not leave
            // the visible map showing an endless loading state.
            self.isUpdating = false
            self.errorMessage = temporarilyUnavailable ? nil : message
        }
    }
}

private struct AroundYouRouteItem: Identifiable {
    let id: UUID
    let title: String
    let distanceKilometers: Double
    let elevationGainMeters: Double?
    let coordinates: [RouteCoordinate]
    let ownerID: UUID
    let isMine: Bool
    let isSaved: Bool
    let isPublicTrail: Bool
    let trainingRoute: TrainingRoute
    let centerCoordinate: CLLocationCoordinate2D?
    let renderCoordinates: [CLLocationCoordinate2D]
    let paintCoordinates: [CLLocationCoordinate2D]
    let renderBounds: (south: Double, north: Double, west: Double, east: Double)?
    var browseKind: ATHLTHExploreRouteMapPolicy.BrowseKind {
        .resolve(isMine: isMine, isSaved: isSaved, isPublicTrail: isPublicTrail)
    }

    init(
        id: UUID,
        title: String,
        distanceKilometers: Double,
        elevationGainMeters: Double?,
        coordinates: [RouteCoordinate],
        ownerID: UUID,
        isMine: Bool,
        isSaved: Bool = false,
        isPublicTrail: Bool = false,
        trainingRoute: TrainingRoute,
        preparedCoordinates: [CLLocationCoordinate2D]? = nil
    ) {
        self.id = id
        self.title = title
        self.distanceKilometers = distanceKilometers
        self.elevationGainMeters = elevationGainMeters
        self.coordinates = coordinates
        self.ownerID = ownerID
        self.isMine = isMine
        self.isSaved = isSaved
        self.isPublicTrail = isPublicTrail
        self.trainingRoute = trainingRoute

        if coordinates.isEmpty {
            centerCoordinate = nil
            renderCoordinates = []
            paintCoordinates = []
            renderBounds = nil
            return
        }

        let latitude =
            coordinates.reduce(0) { $0 + $1.latitude } /
            Double(coordinates.count)
        let longitude =
            coordinates.reduce(0) { $0 + $1.longitude } /
            Double(coordinates.count)

        let visualCenter = CLLocationCoordinate2D(
            latitude: latitude,
            longitude: longitude
        )

        // Map cards do not need the full GPS density. Keeping a compact
        // display/hit-test sample cuts transient allocations while panning
        // Explore without changing the stored route itself.
        renderCoordinates = preparedCoordinates ?? ATHLTHExploreRoutePolicy.displayPoints(
            coordinates.map(\.coordinate),
            maximum: 160
        )
        paintCoordinates = ATHLTHExploreRoutePolicy.roundedPaintPoints(renderCoordinates)
        // The centroid of a loop may fall in the water or beside another
        // trail. Its exact-ID route pin must sit on the route actually drawn.
        centerCoordinate = renderCoordinates.min(by: { lhs, rhs in
            let latitudeWeight = max(0.05,
                abs(cos(visualCenter.latitude * .pi / 180)))
            let left = pow(lhs.latitude - visualCenter.latitude, 2) +
                pow((lhs.longitude - visualCenter.longitude) * latitudeWeight, 2)
            let right = pow(rhs.latitude - visualCenter.latitude, 2) +
                pow((rhs.longitude - visualCenter.longitude) * latitudeWeight, 2)
            return left < right
        }) ?? visualCenter

        // Precompute geometry bounds once per route item instead of walking
        // every polyline again whenever the user pans or zooms the map.
        if let first = renderCoordinates.first {
            var south = first.latitude
            var north = first.latitude
            var west = first.longitude
            var east = first.longitude
            for point in renderCoordinates.dropFirst() {
                south = min(south, point.latitude)
                north = max(north, point.latitude)
                west = min(west, point.longitude)
                east = max(east, point.longitude)
            }
            renderBounds = (south, north, west, east)
        } else {
            renderBounds = nil
        }

    }
}

/// A single-entry revision cache: no unbounded accumulation of old filter
/// combinations or stale account data. The caller supplies a cheap key.
final class ExploreRouteRevisionMemo<Value> {
    private var entry: (key: String, value: Value)?

    func value(for key: String, build: () -> Value) -> Value {
        if let entry, entry.key == key { return entry.value }
        let result = build()
        entry = (key, result)
        return result
    }

    func clear() { entry = nil }
}

/// Cache expensive route samples once per content revision, not per camera
/// update. This is a plain reference cache; it does not publish UI changes.
@MainActor
private final class AroundYouRoutePresentationCache {
    private var items: [UUID: AroundYouRouteItem] = [:]
    private let filteredMemo = ExploreRouteRevisionMemo<[AroundYouRouteItem]>()
    private var preparedIDs: Set<UUID> = []

    func filtered(key: String, build: () -> [AroundYouRouteItem]) -> [AroundYouRouteItem] {
        filteredMemo.value(for: key, build: build)
    }

    func clear() {
        items.removeAll()
        preparedIDs.removeAll()
        filteredMemo.clear()
    }

    func item(
        for route: TrainingRoute,
        isMine: Bool,
        isSaved: Bool,
        isPublicTrail: Bool = false
    ) -> AroundYouRouteItem {
        if let current = items[route.id],
           current.trainingRoute == route,
           current.isMine == isMine,
           current.isSaved == isSaved,
           current.isPublicTrail == isPublicTrail {
            return current
        }
        if items[route.id]?.trainingRoute.coordinates != route.coordinates { preparedIDs.remove(route.id) }
        let value = AroundYouRouteItem(
            id: route.id,
            title: route.title,
            distanceKilometers: route.distanceKilometers,
            elevationGainMeters: route.elevationGainMeters,
            coordinates: route.coordinates,
            ownerID: route.ownerID,
            isMine: isMine,
            isSaved: isSaved,
            isPublicTrail: isPublicTrail,
            trainingRoute: route,
            preparedCoordinates: preparedIDs.contains(route.id) ? items[route.id]?.renderCoordinates :
                ATHLTHExploreRoutePolicy.quickDisplayPoints(route.coordinates.map(\.coordinate), maximum: 160)
        )
        items[route.id] = value
        return value
    }

    func needsPreparation(_ item: AroundYouRouteItem) -> Bool {
        item.coordinates.count > 160 && !preparedIDs.contains(item.id)
    }

    func install(_ points: [CLLocationCoordinate2D], for item: AroundYouRouteItem) {
        guard points.count >= 2, let current = items[item.id],
              current.trainingRoute.coordinates == item.trainingRoute.coordinates else { return }
        items[item.id] = AroundYouRouteItem(id: current.id, title: current.title,
            distanceKilometers: current.distanceKilometers, elevationGainMeters: current.elevationGainMeters,
            coordinates: current.coordinates, ownerID: current.ownerID, isMine: current.isMine,
            isSaved: current.isSaved, isPublicTrail: current.isPublicTrail, trainingRoute: current.trainingRoute,
            preparedCoordinates: points)
        preparedIDs.insert(item.id)
        filteredMemo.clear()
    }

    func removeAbsent(_ ids: Set<UUID>) {
        guard items.count != ids.count ||
                !Set(items.keys).isSubset(of: ids) else { return }
        items = items.filter { ids.contains($0.key) }
        preparedIDs.formIntersection(ids)
    }
}

/// Panning and zooming mark a pending search without loading new data.
enum ExploreVisibleRegionSearchPolicy {
    /// Only one map-area search pill may be visible. Once tapped, it turns
    /// into a progress indicator in the exact same place.
    static func showsSearchControl(
        hasVisibleRegion: Bool,
        needsSearch: Bool,
        isSearching: Bool
    ) -> Bool {
        hasVisibleRegion && (needsSearch || isSearching)
    }

    static func needsSearch(
        current: MKCoordinateRegion,
        lastSearched: MKCoordinateRegion
    ) -> Bool {
        let lat = max(0.0003, abs(lastSearched.span.latitudeDelta) * 0.05)
        let lon = max(0.0003, abs(lastSearched.span.longitudeDelta) * 0.05)
        return abs(current.center.latitude - lastSearched.center.latitude) > lat ||
            abs(current.center.longitude - lastSearched.center.longitude) > lon ||
            abs(current.span.latitudeDelta - lastSearched.span.latitudeDelta) > lat ||
            abs(current.span.longitudeDelta - lastSearched.span.longitudeDelta) > lon
    }
}

private enum AroundYouFilter: String, CaseIterable, Identifiable, Codable {
    case all = "All"
    case routes = "Routes"
    case places = "Places"
    case events = "Events"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return ATHLTHLocalization.choose(english: "All", norwegian: "Alle")
        case .routes: return ATHLTHLocalization.choose(english: "Routes", norwegian: "Ruter")
        case .places: return ATHLTHLocalization.choose(english: "Places", norwegian: "Steder")
        case .events: return ATHLTHLocalization.choose(english: "Events", norwegian: "Eventer")
        }
    }
}

private enum ExploreRouteLengthFilter:
    String,
    CaseIterable,
    Identifiable, Codable {
    case any = "Any distance"
    case under3 = "Under 3 km"
    case threeToFive = "3–5 km"
    case fiveToTen = "5–10 km"
    case tenToTwenty = "10–20 km"
    case twentyPlus = "20+ km"

    var id: String { rawValue }

    func matches(_ kilometers: Double) -> Bool {
        switch self {
        case .any:
            return true
        case .under3:
            return kilometers < 3
        case .threeToFive:
            return kilometers >= 3 &&
                kilometers < 5
        case .fiveToTen:
            return kilometers >= 5 &&
                kilometers < 10
        case .tenToTwenty:
            return kilometers >= 10 &&
                kilometers < 20
        case .twentyPlus:
            return kilometers >= 20
        }
    }
}

private enum ExploreRouteSort:
    String,
    CaseIterable,
    Identifiable, Codable {
    case nearest = "Nearest"
    case shortest = "Shortest"
    case longest = "Longest"
    case newest = "Newest"

    var id: String { rawValue }
}

private enum ExploreMapLayer: String, CaseIterable, Identifiable, Codable {
    case standard, terrain, satellite
    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: return ATHLTHLocalization.choose(english: "Standard", norwegian: "Standard")
        case .terrain: return ATHLTHLocalization.choose(english: "Terrain", norwegian: "Terreng")
        case .satellite: return ATHLTHLocalization.choose(english: "Satellite", norwegian: "Satellitt")
        }
    }
    var style: MapStyle {
        switch self {
        case .standard: return .standard(elevation: .flat, pointsOfInterest: .excludingAll)
        case .terrain: return .standard(elevation: .realistic, pointsOfInterest: .excludingAll)
        case .satellite: return .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
        }
    }
}

private struct ExploreRouteCardMetrics {
    let shape: ATHLTHRouteDetailsPolicy.Shape
    let elevation: ATHLTHRouteMiniElevationPolicy.Summary
    let surface: String
    let estimates: (walk: TimeInterval, run: TimeInterval)?
}

private struct ExploreRouteRanking: Decodable {
    struct Group: Decodable {
        let overall: [RouteAttemptRecord]
        let personal: [RouteAttemptRecord]
        let rank: Int?
    }
    let totalCount: Int
    let groups: [String: Group]
    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case groups
    }
}

private struct ExploreRoutePopularity: Decodable {
    let routeID: UUID
    let totalAttempts: Int
    let weeklyAttempts: Int

    enum CodingKeys: String, CodingKey {
        case routeID = "route_id"
        case totalAttempts = "total_attempts"
        case weeklyAttempts = "weekly_attempts"
    }
}

struct ExploreSelectedGeometry {
    let routeID: UUID
    let forward: [CLLocationCoordinate2D]
    let reverse: [CLLocationCoordinate2D]
    let paintedForward: [CLLocationCoordinate2D]
    let paintedReverse: [CLLocationCoordinate2D]
    let forwardCues: [ATHLTHExploreRouteMapPolicy.Cue]
    let reverseCues: [ATHLTHExploreRouteMapPolicy.Cue]

    init(route: TrainingRoute, prepared: [CLLocationCoordinate2D]? = nil) {
        routeID = route.id
        let ordered = route.coordinates.sorted { $0.sequence < $1.sequence }.map(\.coordinate)
        let points = prepared ?? ATHLTHExploreRoutePolicy.displayPoints(ordered, maximum: 600)
        forward = points
        reverse = Array(points.reversed())
        let painted = ATHLTHExploreRoutePolicy.roundedPaintPoints(points, maximumCornerMeters: 10)
        paintedForward = painted
        paintedReverse = Array(painted.reversed())
        forwardCues = ATHLTHExploreRouteMapPolicy.travelCues(for: painted, maximum: 6)
        reverseCues = ATHLTHExploreRouteMapPolicy.travelCues(for: Array(painted.reversed()), maximum: 6)
    }
}

private enum ExploreCreationMode: String, Identifiable {
    case manual, coach, discover
    var id: String { rawValue }
}

/// Public marketplace cards expose only a broad city/area, never exact
/// meetup coordinates. Keep map eligibility isolated and regression-testable.
enum ExplorePublicWorkoutMapPolicy {
    static func canDisplay(
        status: TrainTogetherPostStatus,
        broadArea: String,
        scheduledStart: Date,
        asOf now: Date = Date()
    ) -> Bool {
        guard status == .open || status == .full,
              scheduledStart > now.addingTimeInterval(-2 * 3_600)
        else { return false }

        let area = broadArea.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return !area.isEmpty &&
            !["online", "remote", "på avstand", "digitalt"].contains(area)
    }
}

private struct ExploreTrainTogetherAreaPin: Identifiable {
    let post: TrainTogetherPost
    let coordinate: CLLocationCoordinate2D
    var id: UUID { post.id }
}

// Nominal destination types keep the expensive destination initializers out
// of the route preview's construction path. SwiftUI builds their body when
// the navigation destination is presented.
@MainActor
private struct ExploreRoutePreviewChallengeDestination: View {
    let routeID: UUID

    var body: some View {
        ChallengeCreationView(preselectedRouteID: routeID)
    }
}

@MainActor
private struct ExploreRoutePreviewDetailDestination: View {
    let route: TrainingRoute
    let ghostCompetitionSetup: Bool

    var body: some View {
        if ghostCompetitionSetup {
            RouteDetailView(route: route, ghostCompetitionSetup: true)
        } else {
            RouteDetailView(route: route)
        }
    }
}

struct AroundYouExploreView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var community: CommunityEventStore
    @EnvironmentObject private var routeDiscovery: RouteDiscoveryStore
    @EnvironmentObject private var publicTrailDiscovery: PublicTrailDiscoveryStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var workoutMirroring: WorkoutMirroringStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var challenges: ChallengeStore
    @StateObject private var marketplace = TrainTogetherMarketplaceStore()

    @ObservedObject var locationStore: HomeLocationStore
    var embeddedInTab: Bool = false
    var embeddedInStudio: Bool = false
    @State private var studioMapWidth: CGFloat = 0
    @State private var studioMapHeight: CGFloat = 0
    /// Prevent offscreen MapKit refreshes while preserving route/camera state.
    var isActive = true

    @State private var lastMapRefreshAt: Date?
    @State private var selectedPublicationStatus: ATHLTHRoutePublicationStatus?
    @State private var selectedPublicationRouteID: UUID?
    @State private var lastMapRefreshAccountID: UUID?
    @State private var ranking: ExploreRouteRanking?
    @State private var rankingKey: String?
    @State private var rankingLoading = false
    @State private var rankingFailed = false
    @State private var rankingRetry = 0

    @State private var filter: AroundYouFilter = .all
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var lastObservedMapCamera: MapCamera?
    @State private var is3DMapEnabled = false
    @State private var hasCenteredOnUser = false
    @State private var selectedRoute: TrainingRoute?
    @State private var routePreviewLevel: ExploreRoutePreviewLevel = .standard
    @State private var routeContext: TrainingRoute?
    @State private var showMapSearch = false
    @State private var selectedRouteIsOverview = false
    @State private var hydrationFailed = false
    @State private var hydrationRetry = 0
    @State private var selectedGeometry: ExploreSelectedGeometry?
    @State private var reverseSelectedRoute = false
    @State private var routePreviewAreas: [UUID: String] = [:]
    @State private var routeTerrainRevision = UUID()
    @State private var routeCardRevision = UUID()
    @State private var routeCardMemo = ExploreRouteRevisionMemo<ExploreRouteCardMetrics>()
    @State private var routeTerrainLoading = false
    @State private var routePresentationCache = AroundYouRoutePresentationCache()
    @State private var routeCatalogRevision: UInt64 = 0
    @State private var mapGeometryRevision: UInt64 = 0
    @State private var selectedGeometryTask: Task<Void, Never>?
    @State private var selectedEvent: CommunityEventItem?
    @State private var eventToOpen: CommunityEventItem?
    @State private var selectedPublicWorkout: TrainTogetherPost?
    @State private var publicWorkoutToOpen: TrainTogetherPost?
    @State private var publicWorkoutPins: [ExploreTrainTogetherAreaPin] = []
    @State private var cachedPublicAreaCenters: [String: CLLocationCoordinate2D] = [:]
    @State private var routeActionMessage: String?
    @State private var routeActionError: String?
    @State private var startingRoute = false
    @State private var routeToSchedule: TrainingRoute?
    @State private var schedulingOwner: UUID?
    @State private var routeScheduleDate = Date()
    @State private var scheduleWalking = false
    @State private var routeToStart: TrainingRoute?
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var hasRequestedInitialVisibleSearch = false
    @State private var lastSearchedRegion: MKCoordinateRegion?
    @State private var shouldSearchVisibleArea = false
    @State private var isSearchingVisibleArea = false
    @State private var activeSearchCenter: CLLocation?
    @State private var suppressNextSearchPrompt = false
    @State private var showOwnedRoutesOnly: Bool = false
    @State private var routeLengthFilter: ExploreRouteLengthFilter = .any
    @State private var routeSort: ExploreRouteSort = .nearest
    @State private var mapLayer: ExploreMapLayer = .standard
    @State private var surfaceFilter: String = "any"
    @State private var shapeFilter: String = "any"
    @State private var visibilityFilter: String = "any"
    @State private var climbFilter: String = "any"
    @State private var durationFilter: String = "any"
    @State private var historyFilter: String = "any"
    @State private var customMinimum: Double = 0.0
    @State private var customMaximum: Double = 100.0
    @State private var creationMode: ExploreCreationMode?
    @State private var showDiscoveryList = false
    @State private var routePopularity: [UUID: ExploreRoutePopularity] = [:]
    @State private var popularityCacheKey: String?
    @State private var popularityFetchedAt: Date?
    @State private var discoveryTargetKilometers = 5.0
    @State private var discoveryTargetReason = ATHLTHLocalization.choose(english: "Suggestions around 5 km.", norwegian: "Forslag nær 5 km.")
    @State private var popularityLoading = false
    @State private var popularityFailed = false
    @State private var discoveryCreationMode: ExploreCreationMode?
    @State private var showFacilities = false
    @State private var showFacilityPins: Bool = true
    @State private var facilityPins: [ExploreFacilityPin] = []
    @State private var selectedFacility: ExploreFacilityPin?
    @State private var equipmentByPlace: [String: [String: ExploreEquipmentStatus]] = [:]
    @State private var exploreLoadedAccount: UUID?
    @State private var exploreSyncAccount: UUID?
    @State private var exploreSyncMessage = ""
    @State private var facilitySearchGeneration = UUID()
    @State private var facilityCachedRegion: MKCoordinateRegion?
    @State private var facilityCachedAt: Date?
    @State private var facilityCachedCategories = ""
    @State private var facilityCategories: String = "gym,sport,track,outdoor,swimming,cycling"
    @State private var facilityFavorites: String = ""
    @State private var facilityFavoritesOnly: Bool = false
    @State private var showPersonalMap = false
    @State private var showHeatmap = false
    @State private var routeFocusRequest = UUID()
    @State private var routePreviewSize: CGSize = .zero
    @State private var showAdvancedFilters = false
    @State private var pendingCreatedRoute: TrainingRoute?

    @MapContentBuilder
    private var publicWorkoutMapAnnotations: some MapContent {
                    if filter == .all || filter == .events {
                        ForEach(nearbyPublicWorkoutPins) { pin in
                            Annotation(
                                pin.post.broadArea,
                                coordinate: pin.coordinate,
                                anchor: .bottom
                            ) {
                                Button {
                                    selectPublicWorkout(pin.post)
                                } label: {
                                    Image(
                                        systemName: pin.post.workoutKind == "strength"
                                            ? "dumbbell.fill"
                                            : "person.2.fill"
                                    )
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 37, height: 37)
                                    .background(ATHLTHTheme.vitality, in: Circle())
                                    .overlay {
                                        Circle().stroke(.white, lineWidth: 2.5)
                                    }
                                    .shadow(color: .black.opacity(0.20), radius: 5, y: 2)
                                    .scaleEffect(
                                        selectedPublicWorkout?.id == pin.post.id
                                            ? 1.13 : 1
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(
                                    ATHLTHLocalization.choose(
                                        english: "Public Train Together workout: ",
                                        norwegian: "Offentlig Tren sammen-økt: "
                                    ) + pin.post.title
                                )
                            }
                        }
                    }

    }

    @MapContentBuilder
    private var eventMapAnnotations: some MapContent {
                    if filter == .all || filter == .events {
                        ForEach(nearbyEvents.prefix(30)) { item in
                            if let coordinate =
                                eventCoordinate(item) {
                                Annotation(
                                    item.event.title,
                                    coordinate: coordinate,
                                    anchor: .bottom
                                ) {
                                    Button {
                                        selectEvent(item)
                                    } label: {
                                        Image(systemName: item.event.activityType.systemImage)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 36, height: 36)
                                            .background(Color.purple, in: Circle())
                                            .overlay {
                                                Circle()
                                                    .stroke(.white, lineWidth: 2.5)
                                            }
                                            .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                                            .scaleEffect(selectedEvent?.id == item.id ? 1.15 : 1)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(
                                        ATHLTHLocalization.choose(
                                            english: "View event: ",
                                            norwegian: "Vis arrangement: "
                                        ) + item.event.title
                                    )
                                }
                            }
                        }
                    }


    }

    // Use only an in-memory route in the simulator compatibility session.
    // Never write it to a user's library or perform fixture network lookups.
    private var isExploreRoutePreviewSmoke: Bool {
        #if targetEnvironment(simulator)
        session.previewModeEnabled &&
            ProcessInfo.processInfo.arguments.contains("--athlth-explore-route-preview-smoke")
        #else
        false
        #endif
    }

    private var studioWideMap: Bool {
        embeddedInStudio && ATHLTHExploreStudioLayoutPolicy.usesWideMap(width: studioMapWidth)
    }

    // This content is embedded twice by ViewThatFits and in the MapReader
    // overlay. Keep its concrete branch types out of the MapKit type graph.
    private var selectionPreviewContent: AnyView {
        if let event = selectedEvent {
            return AnyView(eventPreviewCard(event))
        } else if let post = selectedPublicWorkout {
            return AnyView(publicWorkoutPreviewCard(post))
        } else if let route = selectedRoute {
            if selectedRouteIsOverview {
                return AnyView(overviewLoadingCard(route))
            }
            return routePreviewCard(route)
        }
        return AnyView(EmptyView())
    }

    private var routePreviewHeightFraction: CGFloat {
        switch routePreviewLevel {
        case .compact: 0.30
        case .standard: 0.62
        case .expanded: 0.82
        }
    }

    private var selectionPreview: some View {
        Group {
            if selectedRoute != nil {
                ViewThatFits(in: .vertical) {
                    selectionPreviewContent.fixedSize(horizontal: false, vertical: true)
                    ScrollView { selectionPreviewContent }
                }
                .frame(maxHeight: studioMapHeight > 0 ? max(180, studioMapHeight * routePreviewHeightFraction) : 500,
                       alignment: .bottom)
            } else {
                selectionPreviewContent
            }
        }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                if selectedRoute != nil { updateRoutePreviewSize(size) }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .zIndex(10)
    }

    @ViewBuilder
    private var studioSelectionPreview: some View {
        if selectedEvent != nil || selectedPublicWorkout != nil || selectedRoute != nil {
            // Leave the map visible and keep the attribution and tools reachable.
            ViewThatFits(in: .vertical) {
                selectionPreviewContent.fixedSize(horizontal: false, vertical: true)
                ScrollView { selectionPreviewContent }
            }
            .frame(maxWidth: ATHLTHExploreStudioLayoutPolicy.previewWidth(width: studioMapWidth) ?? .infinity)
            .frame(maxHeight: max(160, studioMapHeight * routePreviewHeightFraction), alignment: .bottom)
            .padding(.horizontal, studioWideMap ? 16 : 12)
            .padding(.bottom, 32)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                if selectedRoute != nil { updateRoutePreviewSize(size) }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .zIndex(10)
        }
    }

    private var mapAndLifecycleContent: some View {
        ZStack {
            MapReader { proxy in
                let projectedFacilities = projectedFacilityLayout(using: proxy)
                let displayFacilities = projectedFacilities.map(\.facility)
                let facilityLabels = facilityLabelIDs(projectedFacilities)
                let browseRoutes = (filter == .all || filter == .routes) && !shouldClusterMapRoutes
                    ? mapVisibleRoutes : []
                let routeLayout = projectedRouteLayout(browseRoutes, using: proxy,
                    facilities: projectedFacilities, facilityLabels: facilityLabels)
                Map(position: $mapPosition) {
                    if locationStore.canShowUserLocation {
                        if selectedRoute == nil,
                           let userCoordinate = locationStore.location?.coordinate,
                           let avatarURL = session.profile.avatarURL {
                            Annotation(
                                ATHLTHLocalization.choose(
                                    english: "My location",
                                    norwegian: "Min posisjon"
                                ),
                                coordinate: userCoordinate,
                                anchor: .center
                            ) {
                                ATHLTHStorageImage(url: avatarURL) { phase in
                                    if case .success(let image) = phase {
                                        image
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        Circle().fill(.black)
                                    }
                                }
                                .frame(width: 33, height: 33)
                                .clipShape(Circle())
                                .overlay {
                                    Circle()
                                        .stroke(.white, lineWidth: 2.5)
                                }
                                .background {
                                    Circle()
                                        .fill(Color.blue.opacity(0.27))
                                        .frame(width: 44, height: 44)
                                }
                                .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                                .accessibilityLabel(
                                    ATHLTHLocalization.choose(
                                        english: "Your current location",
                                        norwegian: "Din nåværende posisjon"
                                    )
                                )
                            }
                            .annotationTitles(.hidden)
                        } else {
                            // Keep MapKit's normal dot when no profile photo
                            // has been uploaded (or location is not yet fixed).
                            UserAnnotation()
                        }
                    }

                    if filter == .all || filter == .routes {
                        if shouldClusterMapRoutes {
                            ForEach(mapRouteClusters) { cluster in
                                Annotation(
                                    cluster.count == 1
                                        ? ATHLTHLocalization.choose(english: "Route", norwegian: "Rute") : ATHLTHLocalization.choose(english: "\(cluster.count) routes", norwegian: "\(cluster.count) ruter"),
                                    coordinate: cluster.coordinate
                                ) {
                                    Button {
                                        zoomToCluster(cluster.coordinate)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "figure.run")
                                            if cluster.count > 1 {
                                                Text("\(cluster.count)")
                                                    .monospacedDigit()
                                            }
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(ATHLTHTheme.primaryText)
                                        .padding(.horizontal, 8)
                                        .frame(height: 28)
                                        .background(.regularMaterial, in: Capsule())
                                        .overlay {
                                            Capsule().stroke(
                                                Color.white.opacity(0.8),
                                                lineWidth: 0.8
                                            )
                                        }
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(
                                        "\(cluster.count) ruter. Trykk for å zoome inn."
                                    )
                                }
                                .annotationTitles(.hidden)
                            }
                        } else {
                            browseRouteMapContent(browseRoutes, layout: routeLayout)
                            selectedRouteMapContent(using: proxy)
                        }
                    }

                    if selectedRoute == nil {
                        eventMapAnnotations
                        publicWorkoutMapAnnotations
                    }

                    ForEach(displayFacilities) { facility in
                        Annotation("", coordinate: facility.item.placemark.coordinate, anchor: .center) {
                            Button {
                                selectedFacility = facility
                            } label: {
                                ExploreFacilityMapSymbol(name: facility.name, symbol: facility.symbol,
                                    showsLabel: facilityLabels.contains(facility.id),
                                    isFavorite: isFavoriteFacility(facility), satellite: mapLayer == .satellite)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(facility.name)
                            .accessibilityHint(facility.category.title)
                        }
                        .annotationTitles(.hidden)
                    }

                }
                .mapStyle(is3DMapEnabled && mapLayer == .standard ? .standard(elevation: .realistic, pointsOfInterest: .excludingAll) : mapLayer.style)
                .accessibilityIdentifier("athlth-explore-map")
                // Keep the map behind Dynamic Island, not its controls.
                .ignoresSafeArea(
                    .container,
                    edges: embeddedInTab && !embeddedInStudio ? .top : []
                )
                .mapControls {
                    MapCompass()
                    MapScaleView()
                }
                .onMapCameraChange(
                    frequency: .onEnd
                ) { context in
                    visibleRegion = context.region
                    lastObservedMapCamera = context.camera
                    is3DMapEnabled = context.camera.pitch > 15

                    if suppressNextSearchPrompt {
                        // Programmatic camera changes must not erase a
                        // previously pending manual search.
                        suppressNextSearchPrompt = false
                    } else if let lastSearchedRegion {
                        shouldSearchVisibleArea =
                            ExploreVisibleRegionSearchPolicy.needsSearch(
                                current: context.region,
                                lastSearched: lastSearchedRegion
                            )
                    } else {
                        shouldSearchVisibleArea = true
                    }

                    if isActive, selectedRoute == nil,
                       hasCenteredOnUser,
                       !hasRequestedInitialVisibleSearch {
                        hasRequestedInitialVisibleSearch = true
                        Task { await searchVisibleArea() }
                    }
                }
                .onTapGesture { point in
                    // A tap on an event or public workout annotation must
                    // not be reinterpreted as a nearby route-polyline tap.
                    guard selectedEvent == nil,
                          selectedPublicWorkout == nil,
                          selectedFacility == nil,
                          let coordinate = proxy.convert(
                            point,
                            from: .local
                          ) else {
                        return
                    }

                    // Annotation buttons own facility selection. Reuse the
                    // projection to prevent their taps selecting a route too.
                    if projectedFacilities.contains(where: {
                        (abs($0.point.x - point.x) <= 16 && abs($0.point.y - point.y) <= 22) ||
                        (facilityLabels.contains($0.facility.id) && abs($0.point.x - point.x) <= 47 &&
                         point.y >= $0.point.y - 25 && point.y <= $0.point.y - 8)
                    }) { return }
                    guard (filter == .all || filter == .routes), !shouldClusterMapRoutes else { return }

                    // Convert 16 screen points to actual map meters at
                    // this zoom level. Never use the old fixed 240 m radius.
                    let shifted = proxy.convert(
                        CGPoint(x: point.x + 16, y: point.y),
                        from: .local
                    )
                    let tolerance = shifted.map {
                        CLLocation(latitude: coordinate.latitude,
                                   longitude: coordinate.longitude)
                            .distance(from: CLLocation(
                                latitude: $0.latitude, longitude: $0.longitude
                            ))
                    } ?? 18

                    // Explicit map pins keep their exact route identities
                    // even if MapKit also dispatches the parent tap gesture.
                    let pinned = browseRoutes.compactMap { route
                        -> (AroundYouRouteItem, Double)? in
                        guard routeLayout.markerIDs.contains(route.id),
                              let center = route.centerCoordinate else {
                            return nil
                        }
                        let meters = CLLocation(
                            latitude: center.latitude,
                            longitude: center.longitude
                        ).distance(from: CLLocation(
                            latitude: coordinate.latitude,
                            longitude: coordinate.longitude
                        ))
                        return meters <= max(10, tolerance * 1.4)
                            ? (route, meters) : nil
                    }.min { $0.1 < $1.1 }
                    if let pinned {
                        selectRoute(pinned.0.trainingRoute)
                        return
                    }
                    selectRoute(
                        nearestTo: coordinate,
                        toleranceMeters: tolerance
                    )
                }
                .overlay(alignment: .bottomTrailing) {
                    if !publicTrailDiscovery
                        .trails
                        .isEmpty {
                        HStack(spacing: 5) {
                            Image(
                                systemName: "map.fill"
                            )
                            Text(
                                publicTrailDiscovery
                                    .attribution
                            )
                        }
                        .font(
                            .system(
                                size: 9,
                                weight: .semibold
                            )
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .primaryText
                                .opacity(0.72)
                        )
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(
                            .ultraThinMaterial,
                            in: Capsule()
                        )
                        // Open-data credit opposite MapKit's lower-left legal link.
                        // Never hide or reposition Apple's required attribution.
                        .padding(.trailing, 10)
                        // Keep required OSM/Kartverket credit visible while
                        // sitting closer to the bottom safe-area boundary.
                        .padding(.bottom, 13)
                    }
                }
                .overlay(alignment: studioWideMap ? .bottomLeading : .bottom) {
                    if embeddedInStudio {
                        studioSelectionPreview
                    } else {
                        selectionPreview
                    }
                }
                .animation(
                    .spring(
                        response: 0.34,
                        dampingFraction: 0.86
                    ),
                    value: selectedRoute?.id
                )
                .animation(.spring(response: 0.34, dampingFraction: 0.86),
                           value: selectedEvent?.id)
                .animation(.spring(response: 0.34, dampingFraction: 0.86),
                           value: selectedPublicWorkout?.id)
            }

            // Categories stay in the safe-area top overlay; area search
            // appears directly below them only when the viewport needs it.
            if ATHLTHExploreRouteMapPolicy.showsBrowseControls(
                hasRoute: selectedRoute != nil,
                hasEvent: selectedEvent != nil,
                hasPublicWorkout: selectedPublicWorkout != nil
            ) {
                exploreFloatingControls
                    .frame(maxWidth: embeddedInStudio
                        ? (ATHLTHExploreStudioLayoutPolicy.controlsWidth(width: studioMapWidth) ?? 460)
                        : 460)
                    .padding(.trailing, embeddedInStudio && !studioWideMap ? 44 : 0)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                exploreMapQuickActions
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: .trailing
                    )
                    .padding(.trailing, embeddedInStudio ? 16 : 12)
                    .padding(.bottom, embeddedInStudio ? 0 : 72)

                VStack(spacing: 6) {
                    exploreActionDock
                        .frame(maxWidth: 420)
                        .padding(.horizontal, 8)
                    exploreSearchRow
                }
                .frame(maxWidth: 460)
                .padding(.horizontal, 14)
                // Keep all required attributions in their existing positions.
                .padding(.bottom, ATHLTHExploreRouteMapPolicy.browseDockAttributionClearance)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            studioMapWidth = size.width
            studioMapHeight = size.height
        }
        .background(ATHLTHPremiumCanvas())
        .navigationTitle(
            embeddedInStudio ? ATHLTHLocalization.choose(english: "Explore", norwegian: "Utforsk") :
                (embeddedInTab ? "" : "Around You")
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(
            embeddedInTab && !embeddedInStudio ? .hidden : .visible,
            for: .navigationBar
        )
        .toolbar(
            embeddedInTab && !embeddedInStudio ? .visible : .hidden,
            for: .tabBar
        )
        .task(id: "\(isActive)-\(session.profile.userID.uuidString)") {
            guard isActive else { return }
            let accountID = session.profile.userID
            if lastMapRefreshAccountID == accountID,
               let lastMapRefreshAt,
               Date().timeIntervalSince(lastMapRefreshAt) < 90 {
                return
            }
            let signpost = ATHLTHPerformance.begin("ExploreTabRefresh")
            // Fetch public events separately; refresh only a known viewport.
            async let eventsRefresh: Void = community.refresh()
            async let publicWorkoutsRefresh: Void = marketplace.refresh()
            // Refresh only the previously searched viewport on tab re-entry.
            // Do not move the camera or reload every route in the catalogue.
            if lastMapRefreshAccountID == accountID,
               !isSearchingVisibleArea, let region = lastSearchedRegion {
                await routeDiscovery.refreshVisibleRegion(region)
            }
            _ = await (eventsRefresh, publicWorkoutsRefresh)
            ATHLTHPerformance.end("ExploreTabRefresh", id: signpost)
            guard !Task.isCancelled else { return }
            lastMapRefreshAccountID = accountID
            lastMapRefreshAt = Date()
        }
        .task(id: "route-repair-\(isActive)-\(session.profile.userID)-\(session.signedIn)") {
            guard isActive, session.signedIn, !session.previewModeEnabled,
                  ATHLTHNetworkAvailability.permitsNetworkAttempt else { return }
            await routeDiscovery.reconcileMissingPublications(session.savedRoutes, ownerID: session.profile.userID)
        }
        .task(id: "\(isActive)-\(publicWorkoutLookupKey)") {
            guard isActive else { return }
            await resolvePublicWorkoutAreas()
        }
        .task(id: "\(isActive)-hydrate-\(session.profile.userID)-\(selectedRoute?.id.uuidString ?? "")-\(selectedRouteIsOverview)-\(hydrationRetry)") {
            guard isActive, selectedRouteIsOverview, let route = selectedRoute else { return }
            let account = session.profile.userID
            hydrationFailed = false
            do {
                guard let full = try await routeDiscovery.loadFullExploreRoute(id: route.id),
                      full.coordinates.count >= 2 else {
                    if !Task.isCancelled { hydrationFailed = true }
                    return
                }
                guard !Task.isCancelled, session.profile.userID == account,
                      selectedRoute?.id == route.id, selectedRouteIsOverview else { return }
                selectRoute(full, fullyLoaded: true)
            } catch {
                guard !Task.isCancelled, session.profile.userID == account,
                      selectedRoute?.id == route.id else { return }
                hydrationFailed = true
            }
        }
        .task(id: "\(isActive)-\(selectedRoute.map { previewRankingKey($0) } ?? "")-\(rankingRetry)") {
            guard isActive, let selectedRoute else { return }
            if isExploreRoutePreviewSmoke {
                rankingKey = previewRankingKey(selectedRoute)
                rankingLoading = false
                return
            }
            await loadPreviewRanking(selectedRoute)
        }
        .task(id: "\(isActive)-publication-\(session.profile.userID)-\(selectedRoute?.id.uuidString ?? "")-\(selectedRoute?.visibility.rawValue ?? "")") {
            selectedPublicationStatus = nil
            selectedPublicationRouteID = nil
            guard isActive, let route = selectedRoute, route.ownerID == session.profile.userID,
                  route.sharedSourceRouteID == nil, route.visibility != .privateOnly else { return }
            let status = await routeDiscovery.publicationStatus(for: route)
            guard !Task.isCancelled, selectedRoute?.id == route.id,
                  selectedRoute?.visibility == route.visibility,
                  session.profile.userID == route.ownerID else { return }
            selectedPublicationRouteID = route.id
            selectedPublicationStatus = status
        }
        .task(id: "\(isActive)-area-\(selectedRoute?.id.uuidString ?? "")") {
            guard isActive, !isExploreRoutePreviewSmoke, let selectedRoute else { return }
            await resolveRoutePreviewArea(selectedRoute)
        }
        .task(id: "\(isActive)-terrain-\(selectedRoute?.id.uuidString ?? "")-\(selectedRoute?.visibility.rawValue ?? "")-\(selectedRouteIsOverview)") {
            guard isActive, !selectedRouteIsOverview, let route = selectedRoute else { return }
            routeTerrainRevision = UUID()
            let published = publicTrailDiscovery.trails.first { $0.id == route.id || $0.id == route.sharedSourceRouteID }
            let summary = ATHLTHRouteMiniElevationPolicy.summary(for: route, published: published)
            // Never send hidden home endpoints or private geometry automatically.
            guard summary.ascentMeters == nil, route.visibility == .publicProfile,
                  route.hideSharedStartNearHome != true, route.hideSharedEndNearHome != true else { return }
            routeTerrainLoading = true
            defer { routeTerrainLoading = false }
            _ = await ATHLTHRouteTerrainElevation.load(route)
            if !Task.isCancelled { routeTerrainRevision = UUID() }
        }
    }

    var body: some View {
        mapAndLifecycleContent
        .task(id: selectedRouteFocusKey) {
            guard isActive, selectedRoute != nil else { return }
            // Wait for the actual card size instead of guessing a fixed height.
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            guard !Task.isCancelled else { return }
            focusSelectedRouteInViewport()
        }
        .onReceive(Publishers.Merge3(
            session.$savedRoutes.dropFirst().map { _ in () },
            routeDiscovery.$localRoutes.dropFirst().map { _ in () },
            publicTrailDiscovery.$trails.dropFirst().map { _ in () }
        ).receive(on: RunLoop.main)) { _ in
            routeCatalogRevision &+= 1
            routeCardMemo.clear()
            // Metadata-only changes must not refocus the map or rerun
            // geometry preparation when returning from RouteDetailView.
            if var selected = selectedRoute,
               let owned = session.savedRoutes.first(where: {
                   $0.id == selected.id && $0.ownerID == session.profile.userID &&
                       $0.sharedSourceRouteID == nil
               }), selected.surfacePercentages != owned.surfacePercentages {
                selected.surfacePercentages = owned.surfacePercentages
                selectedRoute = selected
            }
        }
        .onChange(of: session.profile.userID) { _, _ in
            routePresentationCache.clear()
            routeCatalogRevision &+= 1
            showMapSearch = false
            routeContext = nil
            selectedRoute = nil
            selectedGeometry = nil
            routeCardMemo.clear()
            routePreviewAreas.removeAll()
            selectedRouteIsOverview = false
            selectedGeometryTask?.cancel()
            ranking = nil
            rankingKey = nil
            rankingFailed = false
            rankingLoading = false
            showHeatmap = false
            showPersonalMap = false
            routePopularity = [:]
            popularityCacheKey = nil
            popularityFetchedAt = nil
            discoveryTargetKilometers = 5
            discoveryTargetReason = ATHLTHLocalization.choose(english: "Suggestions around 5 km.", norwegian: "Forslag nær 5 km.")
        }
        .onAppear {
            guard isActive else { return }
            #if targetEnvironment(simulator)
            if isExploreRoutePreviewSmoke {
                if selectedRoute == nil {
                    let route = TrainingRoute(
                        id: UUID(), ownerID: session.profile.userID,
                        title: "ATHLTH route preview regression",
                        visibility: .privateOnly,
                        coordinates: [
                            RouteCoordinate(latitude: 63.43, longitude: 10.39, altitude: nil, sequence: 0),
                            RouteCoordinate(latitude: 63.435, longitude: 10.40, altitude: nil, sequence: 1)
                        ],
                        distanceKilometers: 1, elevationGainMeters: 20,
                        importedFilename: nil, createdAt: Date()
                    )
                    selectRoute(route, fullyLoaded: true)
                }
                return
            }
            #endif
            locationStore.start()
            if selectedRoute == nil { centerOnUser() }
        }
        .onDisappear {
            locationStore.stop()
            selectedGeometryTask?.cancel()
        }
        .task(id: geometryPreparationKey) {
            guard isActive, !shouldClusterMapRoutes, (filter == .all || filter == .routes) else { return }
            let candidates = mapVisibleRoutes.filter { $0.id != selectedRoute?.id && routePresentationCache.needsPreparation($0) }
            let account = session.profile.userID
            var completed = 0
            for item in candidates {
                guard !Task.isCancelled, account == session.profile.userID else { return }
                let points = await ATHLTHExploreRoutePolicy.preparedDisplayPoints(item.coordinates.map(\.coordinate), maximum: 160)
                guard !Task.isCancelled, account == session.profile.userID else { return }
                routePresentationCache.install(points, for: item)
                completed += 1
                if completed.isMultiple(of: 8) { mapGeometryRevision &+= 1 }
            }
            if !completed.isMultiple(of: 8) { mapGeometryRevision &+= 1 }
        }
        .onChange(of: isActive) { _, active in
            if active {
                locationStore.start()
                if !hasCenteredOnUser { centerOnUser() }
            } else {
                locationStore.stop()
            }
        }
        .onChange(of: locationStore.location?.timestamp) { _, _ in
            if !hasCenteredOnUser && selectedRoute == nil {
                centerOnUser()
            }
        }
        .task(id: "\(session.profile.userID)-\(session.signedIn)-\(session.previewModeEnabled)-\(isActive)") {
            await loadExploreAccountPreferences()
        }
        .onChange(of: explorePreferences) { _, value in
            guard exploreLoadedAccount == session.profile.userID,
                  session.signedIn, !session.previewModeEnabled else { return }
            let id = session.profile.userID
            let previous = AccountLocalStorage.read(ExploreAccountCache.self, name: "explorePreferences.v1", userID: id)
            guard previous?.preferences != value else { return }
            AccountLocalStorage.write(ExploreAccountCache(preferences: value, editedAt: Date(), pending: true),
                                      name: "explorePreferences.v1", userID: id)
            Task { await syncExploreAccountPreferences(userID: id) }
        }
        .task(id: facilitySearchKey) {
            guard facilitySearchKey != "inactive", let region = visibleRegion else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await refreshFacilityPins(in: region)
        }
        .onChange(of: filter) { _, nextFilter in
            selectedFacility = nil
            if nextFilter == .routes, let route = pendingCreatedRoute {
                pendingCreatedRoute = nil
                focusExploreRoute(route)
                return
            }
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedRoute = nil
                selectedEvent = nil
                selectedPublicWorkout = nil
            }
        }
        .athlthStudioEditor(item: $creationMode, useFullScreen: embeddedInStudio) { mode in
            if mode == .coach || mode == .discover {
                ATHLTHCoachRouteGeneratorView(initialSearchCenter: visibleRegion?.center, initialSearchRegion: visibleRegion, discoveryMode: mode == .discover, publicTrails: publicTrailDiscovery.trails, completedRouteIDs: exploreCoachCompletedRouteIDs, onRouteSaved: { route in
                    pendingCreatedRoute = route
                    creationMode = nil
                })
            } else {
                NavigationStack {
                    RunRouteBuilderView(initialSearchCenter: visibleRegion?.center, onSavedRoute: { route in
                        pendingCreatedRoute = route
                        creationMode = nil
                    })
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { creationMode = nil }
                        }
                    }
                }
            }
        }
        .onChange(of: creationMode) { _, mode in
            if mode == nil, let route = pendingCreatedRoute {
                if filter == .routes {
                    pendingCreatedRoute = nil
                    focusExploreRoute(route)
                } else {
                    filter = .routes
                }
            }
        }
        .sheet(item: $routeContext) { route in
            ExploreRouteConditionsView(route: route, allowNetwork: !session.previewModeEnabled)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showMapSearch) {
            ExploreMapSearchView(routes: mapSearchRoutes, region: visibleRegion,
                allowNetwork: !session.previewModeEnabled,
                onRoute: { route in
                    if filter == .all || filter == .routes {
                        selectRoute(route)
                    } else {
                        pendingCreatedRoute = route
                        filter = .routes
                    }
                },
                onPlace: { item in
                    selectedRoute = nil
                    selectedEvent = nil
                    selectedPublicWorkout = nil
                    let coordinate = item.placemark.coordinate
                    guard CLLocationCoordinate2DIsValid(coordinate) else { return }
                    withAnimation(.easeInOut(duration: 0.28)) {
                        mapPosition = .region(MKCoordinateRegion(center: coordinate,
                            span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)))
                    }
                })
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showAdvancedFilters) {
            NavigationStack { exploreAdvancedFilters }
        }
        .sheet(isPresented: $showDiscoveryList, onDismiss: {
            if let mode = discoveryCreationMode {
                discoveryCreationMode = nil
                creationMode = mode
            }
        }) {
            NavigationStack { exploreDiscoveryList }
                .task(id: session.profile.userID) {
                    prepareDiscoveryRecommendations()
                }
        }
        .sheet(isPresented: $showFacilities) {
            ExploreTrainingPlacesView(region: visibleRegion)
        }
        .sheet(item: $selectedFacility) { facility in
            ExploreFacilityDetailView(
                facility: facility,
                location: locationStore.location,
                isFavorite: isFavoriteFacility(facility),
                toggleFavorite: { toggleFavoriteFacility(facility) },
                equipment: Binding(
                    get: { facility.item.identifier.map { equipmentByPlace[$0.rawValue] ?? [:] } ?? [:] },
                    set: { value in
                        guard let id = facility.item.identifier?.rawValue else { return }
                        equipmentByPlace[id] = value
                    }
                )
            )
            .presentationDetents([.height(340), .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showPersonalMap) {
            ExplorePersonalWorkoutMap(workouts: exploreOwnHistory)
        }
        .sheet(isPresented: $showHeatmap) {
            ExploreRouteHeatmapView(
                accountID: session.profile.userID,
                region: visibleRegion,
                routes: mapVisibleRoutes.filter {
                    ExploreHeatmapPolicy.canShow($0.trainingRoute)
                }
            )
        }
        .athlthStudioEditor(item: $eventToOpen, useFullScreen: embeddedInStudio) { item in
            NavigationStack {
                CommunityEventDetailView(eventID: item.id)
                    .toolbar {
                        if embeddedInStudio {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                                    eventToOpen = nil
                                }
                            }
                        }
                    }
            }
        }
        .athlthStudioEditor(item: $publicWorkoutToOpen, useFullScreen: embeddedInStudio) { post in
            NavigationStack {
                TrainTogetherPostDetailView(postID: post.id)
                    .environmentObject(marketplace)
                    .toolbar {
                        if embeddedInStudio {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                                    publicWorkoutToOpen = nil
                                }
                            }
                        }
                    }
            }
        }
        .sheet(item: $routeToSchedule) { route in
            NavigationStack {
                Form {
                    Text(route.title).font(.headline)
                    Picker(ATHLTHLocalization.choose(english: "Activity", norwegian: "Aktivitet"), selection: $scheduleWalking) {
                        Text(ATHLTHLocalization.choose(english: "Run", norwegian: "Løping")).tag(false)
                        Text(ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")).tag(true)
                    }
                    DatePicker(ATHLTHLocalization.choose(english: "Start time", norwegian: "Starttid"),
                               selection: $routeScheduleDate, in: Date()...)
                }
                .navigationTitle(ATHLTHLocalization.choose(english: "Schedule route", norwegian: "Planlegg rute"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { routeToSchedule = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(english: "Schedule", norwegian: "Planlegg")) {
                            scheduleSelectedRoute(route)
                        }
                        .disabled(!session.signedIn || schedulingOwner != session.profile.userID || routeScheduleDate <= Date())
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .athlthStudioEditor(item: $routeToStart, useFullScreen: embeddedInStudio) { route in
            RunQuickStartSheet(
                trainingDeviceProvider:
                    watchConnection.isReady
                        ? .appleWatch
                        : .none,
                watchConnected: watchConnection.isReady,
                initialRoute: route
            ) { configuration in
                await launchRunFromExplore(configuration)
            }
        }
        .alert(
            "ATHLTH",
            isPresented: Binding(
                get: {
                    routeActionMessage != nil ||
                    routeActionError != nil
                },
                set: { visible in
                    if !visible {
                        routeActionMessage = nil
                        routeActionError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(
                routeActionError ??
                routeActionMessage ??
                ""
            )
        }
    }

    private var exploreFloatingControls: some View {
        VStack(spacing: 8) {
            exploreCategoryPicker
            exploreVisibleAreaControl
            exploreTrailStatusOverlay
        }
        .padding(.horizontal, 12)
    }

    private var exploreActionDock: some View {
        ExploreBottomActionDock(
            hasSavedRoutes: !session.savedRoutes.isEmpty,
            onDiscover: { creationMode = .discover },
            onRecommendations: { showDiscoveryList = true },
            onManualRoute: { creationMode = .manual },
            onCoachRoute: { creationMode = .coach }
        )
    }

    private var exploreSearchRow: some View {
        HStack(spacing: 8) {
            Button { showMapSearch = true } label: {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                    Text(ATHLTHLocalization.choose(english: "Search places or routes", norwegian: "Søk etter sted eller rute"))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .padding(.horizontal, 13)
                .frame(minHeight: 44)
                .background(.regularMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-explore-search")
            Button {
                locationStore.start()
                centerOnUser()
            } label: {
                ExploreMapToolIcon(symbol: "location.north.fill", active: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Center on my location", norwegian: "Sentrer på min posisjon"))
        }
    }

    private var exploreCategoryPicker: some View {
        Picker("Map filter", selection: $filter) {
            ForEach(AroundYouFilter.allCases) { option in
                Text(option.title).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .padding(3)
        .background(.regularMaterial, in: Capsule())
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Map filters", norwegian: "Kartfiltre"))
        .accessibilityIdentifier("athlth-explore-category-picker")
    }

    @ViewBuilder
    private var exploreVisibleAreaControl: some View {
        if selectedRoute == nil && ExploreVisibleRegionSearchPolicy.showsSearchControl(
            hasVisibleRegion: visibleRegion != nil,
            needsSearch: shouldSearchVisibleArea,
            isSearching: isSearchingVisibleArea
        ) {
            Button {
                Task {
                    await searchVisibleArea()
                }
            } label: {
                HStack(spacing: 6) {
                    if isSearchingVisibleArea {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(
                            systemName:
                                "magnifyingglass"
                        )
                    }

                    Text(ATHLTHLocalization.choose(
                        english: isSearchingVisibleArea
                            ? "Searching visible map area…" : "Search this area",
                        norwegian: isSearchingVisibleArea
                            ? "Søker i kartutsnittet…" : "Søk i dette området"
                    ))
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(
                    ATHLTHTheme.primaryText.opacity(0.72)
                )
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(
                    .regularMaterial,
                    in: Capsule()
                )
                .overlay {
                    Capsule().stroke(
                        Color.white.opacity(0.55), lineWidth: 0.8
                    )
                }
            }
            .buttonStyle(.plain)
            .disabled(isSearchingVisibleArea)
            .accessibilityIdentifier("athlth-explore-search-visible-area")        }
    }

    private var exploreMapQuickActions: some View {
        VStack(spacing: 8) {
            Button { showAdvancedFilters = true } label: {
                ExploreMapToolIcon(symbol: "slider.horizontal.3", active: hasExploreFilters)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Advanced filters", norwegian: "Avanserte filtre"))

            Menu {
                Picker(ATHLTHLocalization.choose(english: "Map layer", norwegian: "Kartlag"), selection: $mapLayer) {
                    ForEach(ExploreMapLayer.allCases) { layer in
                        Text(layer.title).tag(layer)
                    }
                }
                Button { showPersonalMap = true } label: {
                    Label(ATHLTHLocalization.choose(english: "My activity map", norwegian: "Mitt treningskart"), systemImage: "map")
                }
                Button { showHeatmap = true } label: {
                    Label("Heatmap", systemImage: "flame")
                }
            } label: {
                ExploreMapToolIcon(symbol: "square.3.layers.3d", active: mapLayer != .standard)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Map layers", norwegian: "Kartlag"))

            Button(action: toggleMapPitch) {
                Text(is3DMapEnabled ? "2D" : "3D")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: 48, height: 48)
                    .background(
                        .regularMaterial,
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(
                                is3DMapEnabled
                                    ? ATHLTHInsightsStyle.accent.opacity(0.78)
                                    : .white.opacity(0.72),
                                lineWidth: 1
                            )
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: is3DMapEnabled ? "Switch to 2D map" : "Switch to 3D map",
                norwegian: is3DMapEnabled ? "Bytt til 2D-kart" : "Bytt til 3D-kart"
            ))
        }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private func toggleMapPitch() {
        // Preserve the current center, distance and heading while tilting.
        // Switching pitch alone must not prompt a new area search.
        let shouldEnable3D = !is3DMapEnabled
        let camera: MapCamera
        if let observed = lastObservedMapCamera {
            camera = MapCamera(
                centerCoordinate: observed.centerCoordinate,
                distance: observed.distance,
                heading: observed.heading,
                pitch: shouldEnable3D ? 55 : 0
            )
        } else {
            // If the map has not resolved a region yet, do not jump
            // to an unrelated city just to enable 3D.
            guard let center = visibleRegion?.center
                ?? locationStore.location?.coordinate else {
                return
            }
            camera = MapCamera(
                centerCoordinate: center,
                distance: 4_000,
                heading: 0,
                pitch: shouldEnable3D ? 55 : 0
            )
        }
        suppressNextSearchPrompt = true
        is3DMapEnabled = shouldEnable3D
        withAnimation(.easeInOut(duration: 0.4)) {
            mapPosition = .camera(camera)
        }
    }

    @ViewBuilder
    private var exploreTrailStatusOverlay:
        some View {
        // The main search button already shows this loading state in place.
        // Never stack a second "Searching visible map area" pill beneath it.
        if !ExploreVisibleRegionSearchPolicy.showsSearchControl(
            hasVisibleRegion: visibleRegion != nil,
            needsSearch: shouldSearchVisibleArea,
            isSearching: isSearchingVisibleArea
        ) &&
            ((publicTrailDiscovery.isLoading ||
              publicTrailDiscovery.isWarmingCache) &&
             publicTrailDiscovery.trails.isEmpty) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)

                Text(ATHLTHLocalization.choose(
                    english: publicTrailDiscovery.isWarmingCache
                        ? "Finding public trails…" : "Loading public trails…",
                    norwegian: publicTrailDiscovery.isWarmingCache
                        ? "Finner turstier…" : "Henter turstier…"
                ))
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                .ultraThinMaterial,
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .stroke(
                        Color.white.opacity(0.68),
                        lineWidth: 1
                    )
            }
        } else if let publicTrailError =
                    publicTrailDiscovery
                        .errorMessage,
                  publicTrailDiscovery
                    .trails.isEmpty {
            HStack(spacing: 7) {
                Image(
                    systemName:
                        "exclamationmark.triangle"
                )
                Text(publicTrailError)
                    .lineLimit(2)
            }
            .font(.caption)
            .foregroundStyle(
                ATHLTHTheme.primaryText
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                .ultraThinMaterial,
                in:
                    RoundedRectangle(
                        cornerRadius: 13,
                        style: .continuous
                    )
            )
        }
    }

    private func selectEvent(_ event: CommunityEventItem) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            selectedRoute = nil
            selectedPublicWorkout = nil
            selectedEvent = event
        }
    }

    private func selectPublicWorkout(_ post: TrainTogetherPost) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            selectedRoute = nil
            selectedEvent = nil
            selectedPublicWorkout = post
        }
    }

    /// Same card treatment as the route preview, followed by the existing
    /// full event page (including participation, route and event chat).
    private func eventPreviewCard(_ item: CommunityEventItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Image(systemName: item.event.activityType.systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.purple)
                    .frame(width: 43, height: 43)
                    .background(Color.purple.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.event.title)
                        .font(.headline)
                        .lineLimit(2)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Text(item.event.summary.isEmpty
                         ? ATHLTHLocalization.choose(
                            english: "Community event",
                            norwegian: "Arrangement")
                         : item.event.summary)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)

                Button {
                    selectedEvent = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    ATHLTHLocalization.choose(
                        english: "Close event preview",
                        norwegian: "Lukk arrangementsvisning"
                    )
                )
            }

            HStack(spacing: 8) {
                Label(item.event.startsAt.formatted(
                    .dateTime.day().month(.abbreviated).hour().minute()),
                    systemImage: "calendar")
                if !item.event.meetingName.isEmpty {
                    Label(item.event.meetingName, systemImage: "mappin")
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHTheme.mutedText)

            Button {
                eventToOpen = item
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "View event details",
                        norwegian: "Se arrangementet"
                    ),
                    systemImage: "arrow.up.right"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 43)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.accentDeep)
        }
        .padding(15)
        .background(.regularMaterial,
                    in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .stroke(.white.opacity(0.75), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 14, y: 7)
    }

    private func publicWorkoutPreviewCard(_ post: TrainTogetherPost) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 43, height: 43)
                    .background(ATHLTHTheme.vitality,
                                in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 3) {
                    Text(post.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Public Train Together · approximate area",
                            norwegian: "Offentlig Tren sammen · omtrentlig område"
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
                Spacer(minLength: 0)
                Button {
                    selectedPublicWorkout = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    ATHLTHLocalization.choose(
                        english: "Close workout preview",
                        norwegian: "Lukk øktvisning"
                    )
                )
            }

            HStack(spacing: 8) {
                Label(post.scheduledStart.formatted(
                    .dateTime.day().month(.abbreviated).hour().minute()),
                    systemImage: "calendar")
                Label(post.broadArea, systemImage: "mappin")
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHTheme.mutedText)

            Button {
                publicWorkoutToOpen = post
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "View workout and join",
                        norwegian: "Se økt og påmelding"
                    ),
                    systemImage: "arrow.up.right"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 43)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.vitality)
        }
        .padding(15)
        .background(.regularMaterial,
                    in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .stroke(.white.opacity(0.75), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 14, y: 7)
    }

    @MapContentBuilder
    private func browseRouteMapContent(
        _ routes: [AroundYouRouteItem],
        layout: ATHLTHExploreRouteMapPolicy.BrowseMarkerLayout
    ) -> some MapContent {
        ForEach(routes.filter { $0.id != selectedRoute?.id }) { route in
            let dimmed = selectedRoute != nil
            let kind = route.browseKind
            MapPolyline(coordinates: route.paintCoordinates)
                .stroke(dimmed ? Color.secondary.opacity(0.20) : kind.browseColor,
                    style: StrokeStyle(lineWidth: backgroundRouteWidth(dimmed ? 2 : kind.browseLineWidth),
                                       lineCap: .round, lineJoin: .round))
            if layout.markerIDs.contains(route.id), let center = route.centerCoordinate {
                Annotation("", coordinate: center, anchor: .center) {
                    Button { selectRoute(route.trainingRoute) } label: {
                        ExploreRouteBrowseMarker(kind: kind, title: route.title,
                            showsLabel: layout.labelIDs.contains(route.id), satellite: mapLayer == .satellite)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.format(
                        english: "Preview %@", norwegian: "Forhåndsvis %@", route.title))
                    .accessibilityHint(kind.browseTitle)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    // A dedicated overlay, independent of the background route ForEach.
    // Explicitly place both strokes above map labels and all ordinary routes.
    @MapContentBuilder
    private func selectedRouteMapContent(using proxy: MapProxy) -> some MapContent {
        if selectedRoute != nil {
            let points = selectedPaintCoordinates
            if let start = points.first, let finish = points.last, points.count >= 2 {
                MapPolyline(coordinates: points)
                    .stroke(Color.white.opacity(0.94), style: StrokeStyle(
                        lineWidth: 8, lineCap: .round, lineJoin: .round
                    ))
                    .mapOverlayLevel(level: .aboveLabels)
                MapPolyline(coordinates: points)
                    .stroke(selectedRouteLineColor, style: StrokeStyle(
                        lineWidth: 5.2, lineCap: .round, lineJoin: .round
                    ))
                    .mapOverlayLevel(level: .aboveLabels)
            let loop = CLLocation(
                latitude: start.latitude,
                longitude: start.longitude
            ).distance(from: CLLocation(
                latitude: finish.latitude,
                longitude: finish.longitude
            )) < 35

            Annotation(loop ? ATHLTHLocalization.choose(english: "Start and finish", norwegian: "Start og mål") : "Start",
                       coordinate: start, anchor: .center) {
                HStack(spacing: 4) {
                    if let departure = selectedDirectionCues.first {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12, weight: .heavy))
                            .rotationEffect(.degrees(cueRotation(departure, using: proxy)))
                    } else {
                        Image(systemName: loop ? "flag.checkered" : "circle.fill")
                            .font(.system(size: 9, weight: .bold))
                    }
                    Text(loop ? "S/M" : "S")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(ATHLTHTheme.accentDeep,
                            in: Capsule())
                .overlay {
                    Capsule().stroke(.white, lineWidth: 1.5)
                }
                .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
                .accessibilityLabel(loop
                    ? ATHLTHLocalization.choose(english: "Loop: start and finish", norwegian: "Rundløype: start og mål")
                    : ATHLTHLocalization.choose(english: "Route start", norwegian: "Rutens start"))
                .allowsHitTesting(false)
            }
            .annotationTitles(.hidden)

            if !loop {
                Annotation(ATHLTHLocalization.choose(english: "Finish", norwegian: "Mål"), coordinate: finish,
                           anchor: .center) {
                    Image(systemName: "flag.checkered")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(
                            ATHLTHTheme.premiumGold,
                            in: Circle()
                        )
                        .overlay {
                            Circle().stroke(.white, lineWidth: 1.5)
                        }
                        .shadow(color: .black.opacity(0.14),
                                radius: 3, y: 1)
                        .accessibilityLabel("Rutens mål")
                        .allowsHitTesting(false)
                }
                .annotationTitles(.hidden)
            }

            ForEach(visibleDirectionCues(using: proxy, start: start, finish: finish)) { cue in
                Annotation(cue.id == -1 ? ATHLTHLocalization.choose(english: "Run this way first", norwegian: "Løp denne veien først") : ATHLTHLocalization.choose(english: "Direction", norwegian: "Retning"),
                           coordinate: cue.coordinate, anchor: .center) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(cueRotation(cue, using: proxy)))
                        .frame(width: 18, height: 18)
                        .background(selectedRouteLineColor, in: Circle())
                        .overlay { Circle().strokeBorder(.white.opacity(0.95), lineWidth: 1) }
                        .accessibilityLabel(cue.id == -1 ? ATHLTHLocalization.choose(english: "Starting direction", norwegian: "Startretning") : ATHLTHLocalization.choose(english: "Direction along the selected route", norwegian: "Retning langs valgt rute"))
                        .allowsHitTesting(false)
                }
                .annotationTitles(.hidden)
            }
            }
        }
    }

    private var selectedPaintCoordinates: [CLLocationCoordinate2D] {
        guard let route = selectedRoute else { return [] }
        if let selectedGeometry, selectedGeometry.routeID == route.id,
           ATHLTHExploreRoutePolicy.hasVisibleGeometry(selectedGeometry.forward) {
            return reverseSelectedRoute ? selectedGeometry.paintedReverse : selectedGeometry.paintedForward
        }
        let fallback = ATHLTHExploreRoutePolicy.quickDisplayPoints(route.coordinates.sorted { $0.sequence < $1.sequence }.map(\.coordinate), maximum: 160)
        let paint = ATHLTHExploreRoutePolicy.roundedPaintPoints(fallback)
        return reverseSelectedRoute ? Array(paint.reversed()) : paint
    }

    private var selectedDirectionCues: [ATHLTHExploreRouteMapPolicy.Cue] {
        guard let selectedRoute, let selectedGeometry,
              selectedGeometry.routeID == selectedRoute.id else { return [] }
        return reverseSelectedRoute ? selectedGeometry.reverseCues : selectedGeometry.forwardCues
    }

    private func visibleDirectionCues(
        using proxy: MapProxy,
        start: CLLocationCoordinate2D,
        finish: CLLocationCoordinate2D
    ) -> [ATHLTHExploreRouteMapPolicy.Cue] {
        // Project into the same viewport as the annotations. Never stack
        // arrows on the start/finish badges or on other arrows at this zoom.
        var occupied = [start, finish].compactMap { proxy.convert($0, to: .local) }
        let viewport = CGRect(x: 0, y: 0, width: studioMapWidth, height: studioMapHeight).insetBy(dx: -16, dy: -16)
        var result: [ATHLTHExploreRouteMapPolicy.Cue] = []
        for cue in selectedDirectionCues {
            guard result.count < 5,
                  let point = proxy.convert(cue.coordinate, to: .local),
                  point.x.isFinite, point.y.isFinite,
                  (studioMapWidth <= 0 || studioMapHeight <= 0 || viewport.contains(point)),
                  !occupied.contains(where: { hypot($0.x - point.x, $0.y - point.y) < 46 })
            else { continue }
            occupied.append(point)
            result.append(cue)
        }
        return result
    }

    private func cueRotation(_ cue: ATHLTHExploreRouteMapPolicy.Cue, using proxy: MapProxy) -> Double {
        // Use the projected tangent so arrows remain aligned in a rotated or
        // tilted map, rather than appearing to point across the street.
        let radians = cue.bearingDegrees * .pi / 180
        let latitude = cue.coordinate.latitude
        let ahead = CLLocationCoordinate2D(
            latitude: latitude + cos(radians) * 0.00012,
            longitude: cue.coordinate.longitude + sin(radians) * 0.00012 /
                max(0.05, abs(cos(latitude * .pi / 180)))
        )
        if CLLocationCoordinate2DIsValid(ahead),
           let origin = proxy.convert(cue.coordinate, to: .local),
           let target = proxy.convert(ahead, to: .local) {
            let dx = Double(target.x - origin.x), dy = Double(target.y - origin.y)
            if dx.isFinite, dy.isFinite, hypot(dx, dy) > 0.1 {
                return atan2(dx, -dy) * 180 / .pi
            }
        }
        return cue.bearingDegrees - (lastObservedMapCamera?.heading ?? 0)
    }

    private var selectedRouteLineColor: Color {
        Color(red: 0.64, green: 0.43, blue: 0.19)
    }

    private func scheduleSelectedRoute(_ route: TrainingRoute) {
        guard session.signedIn, schedulingOwner == session.profile.userID,
              routeToSchedule?.id == route.id, routeScheduleDate > Date(), route.coordinates.count >= 2 else { return }
        let local: TrainingRoute
        if let saved = session.savedRoutes.first(where: {
            ($0.id == route.id || $0.sharedSourceRouteID == route.id) && $0.coordinates == route.coordinates
        }) {
            local = saved
        } else {
            // Preserve direction on the scheduled workout without modifying the original.
            session.saveSharedRoute(route)
            guard let copy = session.savedRoutes.first,
                  copy.sharedSourceRouteID == (route.sharedSourceRouteID ?? route.id) else { return }
            local = copy
        }
        let workout = PlannedSession(id: UUID(), title: route.title, kind: scheduleWalking ? .walking : .running,
            scheduledStart: routeScheduleDate, durationMinutes: nil, targetDistanceKilometers: route.distanceKilometers,
            targetPaceSecondsPerKilometer: nil, routeID: local.id, exercises: [], notes: nil)
        session.addStandalonePlannedSession(workout)
        routeToSchedule = nil
    }

    private func routeForWorkout(_ route: TrainingRoute) -> TrainingRoute {
        reverseSelectedRoute
            ? ATHLTHExploreRoutePolicy.reversedForWorkout(route)
            : route
    }

    private func selectRoute(
        _ route: TrainingRoute,
        fullyLoaded: Bool = false
    ) {
        selectedEvent = nil
        selectedPublicWorkout = nil
        if selectedRoute?.id != route.id { routePreviewLevel = .standard }
        routeFocusRequest = UUID()
        routeCardRevision = UUID()
        selectedRouteIsOverview = !fullyLoaded &&
            !session.savedRoutes.contains(where: { $0.id == route.id && $0.coordinates == route.coordinates }) &&
            routeDiscovery.localRoutes.contains(where: {
                $0.id == route.id && $0.previewOnly == true && $0.coordinates == route.coordinates
            })
        hydrationFailed = false
        if selectedRoute != route || selectedGeometry == nil {
            selectedGeometryTask?.cancel()
            let points = route.coordinates.sorted { $0.sequence < $1.sequence }.map(\.coordinate)
            selectedGeometry = ExploreSelectedGeometry(route: route, prepared: ATHLTHExploreRoutePolicy.quickDisplayPoints(points, maximum: 160))
            selectedGeometryTask = Task {
                let prepared = await ATHLTHExploreRoutePolicy.preparedDisplayPoints(points, maximum: 600)
                guard !Task.isCancelled, selectedRoute == route,
                      ATHLTHExploreRoutePolicy.hasVisibleGeometry(prepared) else { return }
                selectedGeometry = ExploreSelectedGeometry(route: route, prepared: prepared)
            }
        }
        withAnimation(
            .spring(
                response: 0.34,
                dampingFraction: 0.86
            )
        ) {
            reverseSelectedRoute = false
            selectedRoute = route
        }
    }

    private func selectRoute(
        nearestTo coordinate: CLLocationCoordinate2D,
        toleranceMeters: Double
    ) {
        guard filter == .all || filter == .routes else { return }
        let visibleRoutes = mapVisibleRoutes
        let candidates = visibleRoutes.map {
            ATHLTHExploreRouteMapPolicy.Candidate(
                id: $0.id, points: $0.renderCoordinates
            )
        }
        guard let id = ATHLTHExploreRouteMapPolicy.nearestRouteID(
            to: coordinate, candidates: candidates,
            toleranceMeters: toleranceMeters,
            preferredID: selectedRoute?.id
        ), let matched = visibleRoutes.first(where: { $0.id == id })
        else {
            // An unrelated tap must not unexpectedly replace or dismiss
            // the selected route card.
            return
        }
        selectRoute(matched.trainingRoute)
    }

    private func routeEstimatedMinutes(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes >= 60 {
            let hours = minutes / 60
            let remainder = minutes % 60
            return remainder == 0 ? ATHLTHLocalization.choose(english: "\(hours) h", norwegian: "\(hours) t") : ATHLTHLocalization.choose(english: "\(hours) h \(remainder) min", norwegian: "\(hours) t \(remainder) min")
        }
        return "\(minutes) min"
    }

    private func routePreviewSurface(for route: TrainingRoute) -> String {
        let published = publicTrailDiscovery.trails.first { $0.id == route.id || $0.id == route.sharedSourceRouteID }
        // The selected map route is a geometry snapshot. Its owner's
        // current saved metadata is authoritative, including an explicit
        // empty selection. Never substitute a stale copy for a saved edit.
        let owned = session.savedRoutes.first {
            $0.id == route.id && $0.ownerID == session.profile.userID &&
                $0.sharedSourceRouteID == nil
        }
        let community = routeDiscovery.localRoutes.first { $0.id == route.id }
        let percentages: [String: Int]?
        if let owned {
            percentages = owned.surfacePercentages
        } else if let community, let current = community.surfacePercentages {
            percentages = current
        } else {
            percentages = route.surfacePercentages
        }
        if let compact = ATHLTHRouteDetailsPolicy.compactSurfaceLabel(percentages ?? [:]) { return compact }
        let raw = ATHLTHRouteDetailsPolicy.kartverketSurfaceRaw(for: route, candidates: publicTrailDiscovery.trails)
        if let compact = ATHLTHRouteDetailsPolicy.compactSurfaceLabel(
            ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages(raw)) { return compact }
        let publishedSummary = published?.source == "kartverket_turrutebasen"
            ? ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel(published?.surfaceSummary)
            : published?.surfaceSummary
        return ATHLTHExploreRouteMapPolicy.surfaceLabel(
            percentages: nil,
            publishedSummary: ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel(raw) ?? publishedSummary
        )
    }

    private func overviewLoadingCard(_ route: TrainingRoute) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text(route.title).font(.headline)
                if hydrationFailed {
                    Text("Kunne ikke hente hele ruten.").font(.caption).foregroundStyle(.secondary)
                    Button("Prøv igjen") { hydrationRetry += 1 }
                        .font(.caption.weight(.semibold))
                } else {
                    ProgressView("Henter fullstendig rute…").font(.caption)
                }
            }
            Spacer()
            Button {
                selectedRoute = nil
                selectedRouteIsOverview = false
                selectedGeometryTask?.cancel()
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }.buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    // Build 167 crashed in Swift's type decoder while constructing this card
    // inside MapReader. Bound the concrete type of each independent section,
    // rather than erasing only the final deeply nested VStack.
    @inline(never)
    private func routePreviewCard(
        _ route: TrainingRoute
    ) -> AnyView {
        let activity = previewRankingActivity(route)
        let group = previewRankingGroup(route, activity: activity)
        let topThree = group?.overall ?? []
        let personalTopThree = group?.personal ?? []
        let saved = isRouteSaved(route)
        let creator = creatorProfile(for: route)
        let metrics = routeCardMemo.value(for: "\(route.id)|\(routeCardRevision)|\(routeCatalogRevision)|\(routeTerrainRevision)") {
            let published = publicTrailDiscovery.trails.first { $0.id == route.id || $0.id == route.sharedSourceRouteID }
            let measured = ATHLTHRouteMiniElevationPolicy.summary(for: route, published: published)
            let elevation = measured.ascentMeters == nil
                ? (ATHLTHRouteTerrainElevation.cached(route).flatMap {
                    ATHLTHRouteMiniElevationPolicy.terrainSummary($0, difficulty: measured.difficulty)
                } ?? measured)
                : measured
            return ExploreRouteCardMetrics(shape: ATHLTHRouteDetailsPolicy.shape(route),
                elevation: elevation,
                surface: routePreviewSurface(for: route),
                estimates: ATHLTHExploreRouteMapPolicy.estimatedTimes(distanceKilometers: route.distanceKilometers,
                    publicWalkSeconds: published?.estimatedWalkSeconds, publicRunSeconds: published?.estimatedRunSeconds))
        }
        let shape = metrics.shape
        let elevation = metrics.elevation

        return AnyView(VStack(
            alignment: .leading,
            spacing: 7
        ) {
            AnyView(HStack(
                alignment: .top,
                spacing: 10
            ) {
                ATHLTHRoutePreviewCover(route: route)

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(route.title)
                        .font(.headline)
                        .foregroundStyle(
                            ATHLTHTheme.primaryText
                        )
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        creatorAvatar(route: route, profile: creator)
                            .scaleEffect(0.47)
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                        Text(creatorLabel(route: route, profile: creator))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .lineLimit(1)
                    }
                    Text([
                        routePreviewAreas[route.id],
                        routePreviewVisibility(route.visibility),
                        metrics.surface
                    ].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
                    if route.ownerID == session.profile.userID,
                       route.sharedSourceRouteID == nil, route.visibility != .privateOnly,
                       selectedPublicationRouteID == route.id,
                       let status = selectedPublicationStatus, status != .approved {
                        Label(status.title, systemImage: status == .pending ? "clock" : "exclamationmark.circle")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    ExploreRoutePreviewSizeControl(level: $routePreviewLevel)
                    if route.ownerID !=
                        session.profile.userID {
                        Button {
                            toggleSavedRoute(
                                route
                            )
                        } label: {
                            Image(
                                systemName:
                                    saved
                                        ? "bookmark.fill"
                                        : "bookmark"
                            )
                            .font(
                                .system(
                                    size: 12,
                                    weight: .semibold
                                )
                            )
                            .foregroundStyle(
                                saved
                                    ? ATHLTHTheme.vitality
                                    : ATHLTHTheme.accentDeep
                            )
                            .frame(
                                width: 30,
                                height: 30
                            )
                            .background(
                                Color.white.opacity(0.48),
                                in: Circle()
                            )
                            .overlay {
                                Circle()
                                    .stroke(
                                        Color.white.opacity(0.68),
                                        lineWidth: 0.7
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            saved
                                ? ATHLTHLocalization.choose(english: "Remove saved route", norwegian: "Fjern lagret rute")
                                : ATHLTHLocalization.choose(english: "Save route", norwegian: "Lagre rute")
                        )
                    }

                    Button {
                        withAnimation(
                            .easeInOut(
                                duration: 0.18
                            )
                        ) {
                            selectedRoute = nil
                        }
                    } label: {
                        Image(
                            systemName: "xmark"
                        )
                        .font(
                            .system(
                                size: 10,
                                weight: .bold
                            )
                        )
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                        .frame(
                            width: 30,
                            height: 30
                        )
                        .background(
                            Color.primary.opacity(0.055),
                            in: Circle()
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "Close route preview"
                    )
                }
            })

            AnyView(ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    routeDistanceMetrics(route, elevation: elevation)
                    previewMetric(value: shape.label, icon: routeShapeIcon(shape))
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        routeDistanceMetrics(route, elevation: elevation)
                    }
                    previewMetric(value: shape.label, icon: routeShapeIcon(shape))
                }
            })

            if routePreviewLevel != .compact {
            AnyView(VStack(alignment: .leading, spacing: 8) {
                // Distinct walking/running times, never the one ambiguous
                // expectedTravelTimeSeconds from the old map card.
                if let estimates = metrics.estimates {
                    HStack(spacing: 8) {
                        Label(
                            ATHLTHLocalization.choose(english: "Walk · ~", norwegian: "Gå · ~") + routeEstimatedMinutes(estimates.walk),
                            systemImage: "figure.walk"
                        )
                        Spacer(minLength: 6)
                        Label(
                            ATHLTHLocalization.choose(english: "Run · ~", norwegian: "Løp · ~") + routeEstimatedMinutes(estimates.run),
                            systemImage: "figure.run"
                        )
                        Spacer(minLength: 6)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText.opacity(0.88))
                }

            }
            .foregroundStyle(ATHLTHTheme.mutedText))

            // Compact read-only profile, elevation gain/loss and sourced
            // difficulty. Never render fake elevation or guessed grades.
            if elevation.hasContent {
                ATHLTHRouteMiniElevationView(summary: elevation, compact: true)
            }

            if elevation.isTerrainEstimate || isPublicTrailRoute(route) {
                Text([
                    elevation.isTerrainEstimate ? ATHLTHLocalization.choose(english: "Terrain estimate · Kartverket", norwegian: "Terrengestimat · Kartverket") : nil,
                    isPublicTrailRoute(route) ? publicTrailDiscovery.attribution : nil
                ].compactMap { $0 }.joined(separator: " · "))
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)
            }

            }

            if routePreviewLevel != .compact {
            AnyView(HStack(spacing: 8) {
                Text(activity == "walking"
                     ? ATHLTHLocalization.choose(english: "Walking times", norwegian: "Gangtider")
                     : ATHLTHLocalization.choose(english: "Running times", norwegian: "Løpetider"))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                Spacer(minLength: 0)
                if let position = group?.rank {
                    Label("#\(position)", systemImage: "trophy")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }
                if activity == "running", personalTopThree.first != nil {
                    NavigationLink {
                        ExploreRoutePreviewDetailDestination(route: route, ghostCompetitionSetup: true)
                    } label: {
                        Image(systemName: "figure.run.circle")
                            .font(.title3)
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                    .accessibilityLabel("Utfordre egen tid med Ghost Race")
                }
                if let challengeRoute = route.ownerID == session.profile.userID ? route : savedRouteCopy(for: route) {
                    NavigationLink {
                        ExploreRoutePreviewChallengeDestination(routeID: challengeRoute.id)
                    } label: {
                        Image(systemName: "person.2")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                    .accessibilityLabel("Utfordre venner")
                    .accessibilityIdentifier("athlth-explore-route-challenge")
                }
            })
            AnyView(HStack(alignment: .top, spacing: 8) {
                previewTimesCard(
                    title: ATHLTHLocalization.choose(english: "Top 3 overall", norwegian: "Topp 3 totalt"),
                    icon: "trophy",
                    attempts: topThree,
                    personal: false,
                    loading: previewLeaderboardIsLoading(for: route)
                )
                previewTimesCard(
                    title: ATHLTHLocalization.choose(english: "My top 3", norwegian: "Mine topp 3"),
                    icon: "stopwatch",
                    attempts: personalTopThree,
                    personal: true,
                    loading: previewLeaderboardIsLoading(for: route)
                )
            }
            .fixedSize(horizontal: false, vertical: true))
            }

            AnyView(HStack(spacing: 8) {
                Menu {
                    Button {
                        routeContext = routeForWorkout(route)
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Weather and places along route", norwegian: "Vær og steder langs ruten"), systemImage: "cloud.sun")
                    }
                    if let start = routeForWorkout(route).coordinates.first {
                        Button {
                            let destination = MKMapItem(placemark: MKPlacemark(coordinate: start.coordinate))
                            destination.name = route.title
                            destination.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Directions to start", norwegian: "Veien til start"), systemImage: "location")
                        }
                    }
                    Button {
                        routeToStart = routeForWorkout(route)
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Start now", norwegian: "Start nå"), systemImage: "play.fill")
                    }
                    if !embeddedInStudio, !isPublicTrailRoute(route), settings.trainingDeviceProvider == .appleWatch {
                        Button {
                            Task { await startRouteOnWatch(routeForWorkout(route)) }
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Start on Apple Watch", norwegian: "Start på Apple Watch"), systemImage: "applewatch")
                        }
                        .disabled(startingRoute || !watchConnection.isReady)
                    }
                    if session.signedIn {
                        Button {
                            schedulingOwner = session.profile.userID
                            routeScheduleDate = Date().addingTimeInterval(3600)
                            scheduleWalking = isPublicTrailRoute(route)
                            routeToSchedule = routeForWorkout(route)
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Schedule workout", norwegian: "Planlegg økt"), systemImage: "calendar")
                        }
                    }
                } label: {
                    routePreviewActionLabel(title: ATHLTHLocalization.choose(english: "Use in workout", norwegian: "Bruk i økt"),
                                            icon: "figure.run")
                }
                .disabled(route.coordinates.count < 2)

                NavigationLink {
                    ExploreRoutePreviewDetailDestination(route: route, ghostCompetitionSetup: false)
                } label: {
                    routePreviewActionLabel(
                        title:
                            ATHLTHLocalization.choose(
                                english:
                                    "Details",
                                norwegian:
                                    "Detaljer"
                            ),
                        icon:
                            "chevron.right",
                        iconTrailing: true
                    )
                }
                .buttonStyle(.plain)
            })
        }
        .padding(14)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.72),
                lineWidth: 1
            )
        }
        .shadow(
            color: .black.opacity(0.12),
            radius: 18,
            y: 7
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("athlth-explore-route-preview"))
    }

    private func routePreviewActionLabel(
        title: String,
        icon: String,
        iconTrailing: Bool = false
    ) -> some View {
        HStack(spacing: 6) {
            if !iconTrailing {
                Image(
                    systemName: icon
                )
            }

            Text(title)

            if iconTrailing {
                Image(
                    systemName: icon
                )
            }
        }
        .font(
            .caption.weight(.semibold)
        )
        .foregroundStyle(
            ATHLTHTheme.primaryText
                .opacity(0.82)
        )
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background(
            Color.white.opacity(0.48),
            in: RoundedRectangle(
                cornerRadius: 14,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 14,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.68),
                lineWidth: 0.8
            )
        }
    }

    private func toggleSavedRoute(
        _ route: TrainingRoute
    ) {
        if isRouteSaved(route) {
            if let savedRoute =
                savedRouteCopy(
                    for: route
                ) {
                session.deleteSavedRoute(
                    savedRoute.id
                )
                routeActionMessage =
                    ATHLTHLocalization.choose(english: "Route removed from My Routes.", norwegian: "Ruten er fjernet fra Mine ruter.")
            }
        } else {
            session.saveSharedRoute(
                route,
                sourceOwnerID:
                    route.ownerID,
                sourceRouteID:
                    route.id
            )
            routeActionMessage =
                ATHLTHLocalization.choose(english: "Route saved to My Routes.", norwegian: "Ruten er lagret i Mine ruter.")
        }
    }

    private func publicTrailID(
        for route: TrainingRoute
    ) -> UUID {
        route.sharedSourceRouteID ??
            route.id
    }

    private func previewRankingKey(_ route: TrainingRoute) -> String {
        let trail = isPublicTrailRoute(route)
        return "\(session.profile.userID)|\(trail ? "trail" : "community")|\(trail ? publicTrailID(for: route) : route.id)"
    }

    private func previewRankingActivity(_ route: TrainingRoute) -> String {
        // No activity tabs on the map card. Never rank walks against runs.
        if let running = previewRankingGroup(route, activity: "running"),
           !running.overall.isEmpty || !running.personal.isEmpty { return "running" }
        if let walking = previewRankingGroup(route, activity: "walking"),
           !walking.overall.isEmpty || !walking.personal.isEmpty { return "walking" }
        return "running"
    }

    private func previewRankingGroup(_ route: TrainingRoute, activity: String) -> ExploreRouteRanking.Group? {
        guard rankingKey == previewRankingKey(route) else { return nil }
        return ranking?.groups[activity + ":" + (reverseSelectedRoute ? "reverse" : "forward")]
    }

    private func previewLeaderboardIsLoading(for route: TrainingRoute) -> Bool {
        rankingKey != previewRankingKey(route) || rankingLoading
    }

    private func loadPreviewRanking(_ route: TrainingRoute) async {
        let key = previewRankingKey(route)
        let isTrail = isPublicTrailRoute(route)
        rankingKey = key
        ranking = nil
        rankingFailed = false
        rankingLoading = true
        defer {
            if rankingKey == key && !Task.isCancelled { rankingLoading = false }
        }
        do {
            let result: ExploreRouteRanking = try await SupabaseEnvironment.client
                .rpc("explore_route_preview", params: [
                    "p_route_id": (isTrail ? publicTrailID(for: route) : route.id).uuidString.lowercased(),
                    "p_source": isTrail ? "trail" : "community"
                ])
                .execute().value
            guard !Task.isCancelled, rankingKey == key,
                  selectedRoute.map({ previewRankingKey($0) }) == key else { return }
            ranking = result
        } catch {
            guard !Task.isCancelled, rankingKey == key else { return }
            rankingFailed = true
        }
    }

    private func routePreviewVisibility(_ visibility: ProfileVisibility) -> String {
        switch visibility {
        case .publicProfile: return ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
        case .privateOnly: return ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
        case .friends: return ATHLTHLocalization.choose(english: "Followers", norwegian: "Følgere")
        }
    }

    private func resolveRoutePreviewArea(_ route: TrainingRoute) async {
        guard routePreviewAreas[route.id] == nil,
              let point = route.coordinates.first?.coordinate,
              CLLocationCoordinate2DIsValid(point) else { return }
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        guard let mark = try? await geocoder.reverseGeocodeLocation(location).first,
              !Task.isCancelled else { return }
        if let area = [mark.locality, mark.subAdministrativeArea].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            if routePreviewAreas.count >= 128 { routePreviewAreas.removeAll(keepingCapacity: true) }
            routePreviewAreas[route.id] = area
        }
    }

    private func previewTimesCard(title: String, icon: String, attempts: [RouteAttemptRecord], personal: Bool, loading: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if loading && attempts.isEmpty {
                ProgressView().controlSize(.small)
            } else if rankingFailed && attempts.isEmpty {
                Button("Prøv igjen") { rankingRetry += 1 }
                    .font(.caption2)
            } else if attempts.isEmpty {
                Text(personal ? ATHLTHLocalization.choose(english: "No personal qualifying times yet", norwegian: "Ingen egne kvalifiserende tider ennå") : ATHLTHLocalization.choose(english: "No qualifying times yet", norwegian: "Ingen kvalifiserende tider ennå"))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(Array(attempts.enumerated()), id: \.element.id) { index, attempt in
                    HStack(spacing: 4) {
                        Text("\(index + 1).")
                        if !personal { Text(compactAthleteName(attempt)).lineLimit(1) }
                        Spacer(minLength: 2)
                        Text(routeClock(attempt.durationSeconds)).monospacedDigit()
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 62, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white.opacity(0.42), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func routeDistanceMetrics(
        _ route: TrainingRoute,
        elevation: ATHLTHRouteMiniElevationPolicy.Summary
    ) -> some View {
        previewMetric(value: String(format: "%.1f km", route.distanceKilometers), icon: "figure.run")
        if let distance = distanceToRouteStart(route, reversed: reverseSelectedRoute) {
            previewMetric(value: distance, icon: "location.fill")
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Distance to start", norwegian: "Avstand til start") + ": " + distance)
        }
        previewMetric(value: elevation.ascentMeters.map {
            "\(elevation.isTerrainEstimate ? "≈" : "")\(Int($0.rounded())) " + ATHLTHLocalization.choose(english: "m", norwegian: "hm")
        } ?? (routeTerrainLoading ? "…" : "—"), icon: "mountain.2")
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Elevation gain", norwegian: "Høydemeter"))
    }

    private func routeShapeIcon(_ shape: ATHLTHRouteDetailsPolicy.Shape) -> String {
        switch shape {
        case .loop: return "arrow.trianglehead.clockwise"
        case .outAndBack: return "arrow.left.arrow.right"
        case .pointToPoint: return "arrow.right"
        }
    }

    private func previewMetric(
        value: String,
        icon: String
    ) -> some View {
        Label(value, systemImage: icon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(
                ATHLTHTheme.primaryText.opacity(0.78)
            )
            .padding(.horizontal, 8)
            .frame(height: 27)
            .background(
                Color.primary.opacity(0.04),
                in: Capsule()
            )
            .lineLimit(1)
    }


    @ViewBuilder
    private func creatorAvatar(
        route: TrainingRoute,
        profile: SocialProfileCard?
    ) -> some View {
        if isPublicTrailRoute(route) {
            Circle()
                .fill(
                    ATHLTHTheme.vitalitySoft
                )
                .overlay {
                    Image(
                        systemName: "map.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.vitality
                    )
                }
                .frame(
                    width: 38,
                    height: 38
                )
        } else if let url = creatorAvatarURL(
            route: route,
            profile: profile
        ) {
            ATHLTHStorageImage(url: url) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    creatorAvatarFallback
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(Circle())
        } else {
            creatorAvatarFallback
                .frame(width: 38, height: 38)
        }
    }

    private var creatorAvatarFallback: some View {
        Circle()
            .fill(ATHLTHTheme.accentSoft)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.accent
                    )
            }
    }

    private func creatorProfile(
        for route: TrainingRoute
    ) -> SocialProfileCard? {
        social.visibleProfiles.first {
            $0.userID == route.ownerID
        }
    }

    private func creatorLabel(
        route: TrainingRoute,
        profile: SocialProfileCard?
    ) -> String {
        if isPublicTrailRoute(route) {
            if route.routeSource ==
                "kartverket_turrutebasen" {
                return "Public Trail · Kartverket"
            }

            return "Public Trail · OpenStreetMap"
        }

        if route.ownerID == session.profile.userID {
            let username = session.profile.username
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

            return username.isEmpty
                ? ATHLTHLocalization.choose(english: "Created by you", norwegian: "Laget av deg")
                : ATHLTHLocalization.choose(english: "Created by @\(username)", norwegian: "Laget av @\(username)")
        }

        if let username = profile?.username,
           !username.isEmpty {
            return ATHLTHLocalization.choose(english: "Created by @\(username)", norwegian: "Laget av @\(username)")
        }

        if let profile {
            return ATHLTHLocalization.choose(english: "Created by \(profile.resolvedName)", norwegian: "Laget av \(profile.resolvedName)")
        }

        return ATHLTHLocalization.choose(english: "Created by ATHLTH athlete", norwegian: "Laget av en ATHLTH-utøver")
    }

    private func creatorAvatarURL(
        route: TrainingRoute,
        profile: SocialProfileCard?
    ) -> URL? {
        if route.ownerID == session.profile.userID {
            return session.profile.avatarURL
        }

        guard let value = profile?.avatarURL else {
            return nil
        }

        return URL(string: value)
    }

    private func isPublicTrailRoute(
        _ route: TrainingRoute
    ) -> Bool {
        route.routeSource == "openstreetmap" ||
        route.routeSource == "kartverket_turrutebasen" ||
        route.ownerID ==
            PublicTrailRecord
                .publicSourceOwnerID ||
        route.sharedSourceOwnerID ==
            PublicTrailRecord
                .publicSourceOwnerID
    }

    private func savedRouteCopy(
        for route: TrainingRoute
    ) -> TrainingRoute? {
        session.savedRoutes.first {
            $0.id == route.id ||
            $0.sharedSourceRouteID == route.id
        }
    }

    private func isRouteSaved(
        _ route: TrainingRoute
    ) -> Bool {
        if route.ownerID == session.profile.userID {
            return true
        }

        return session.savedRoutes.contains {
            $0.id == route.id ||
            $0.sharedSourceRouteID == route.id
        }
    }

    private func distanceToRouteStart(
        _ route: TrainingRoute, reversed: Bool = false
    ) -> String? {
        guard let userLocation =
                locationStore.location,
              let first = reversed ? route.coordinates.last : route.coordinates.first
        else {
            return nil
        }

        let start = CLLocation(
            latitude: first.latitude,
            longitude: first.longitude
        )
        let meters =
            userLocation.distance(from: start)

        if meters < 1_000 {
            return "\(Int(meters.rounded())) m"
        }

        return String(
            format: "%.1f km",
            meters / 1_000
        )
    }

    private func compactAthleteName(
        _ attempt: RouteAttemptRecord
    ) -> String {
        if let username = attempt.username,
           !username.isEmpty {
            return "@\(username)"
        }

        let name = attempt.athleteName
        if name.count > 12 {
            return String(name.prefix(11)) + "…"
        }

        return name
    }

    private func routeClock(
        _ duration: TimeInterval
    ) -> String {
        let seconds =
            max(Int(duration.rounded()), 0)
        let hours = seconds / 3_600
        let minutes =
            (seconds % 3_600) / 60
        let remainder = seconds % 60

        if hours > 0 {
            return String(
                format: "%d:%02d:%02d",
                hours,
                minutes,
                remainder
            )
        }

        return String(
            format: "%d:%02d",
            minutes,
            remainder
        )
    }

    @MainActor
    private func launchRunFromExplore(
        _ configuration: RunQuickStartConfiguration
    ) async -> String? {
        let owner = session.profile.userID
        var lobbyID: UUID?
        if !configuration.friends.isEmpty {
            let previousID = social.activeWorkoutSession?.id
            guard await social.beginWorkoutWithFriends(
                title: configuration.title, kind: .running,
                friends: configuration.friends,
                creatorName: session.profile.displayName,
                creatorUsername: session.profile.username,
                invitePayload: configuration.trainTogetherInvitePayload(savedRoutes: session.savedRoutes),
                creatorCaptureDevice: configuration.captureDevice
            ) else {
                return social.errorMessage ?? ATHLTHLocalization.choose(
                    english: "Could not start with friends.", norwegian: "Kunne ikke starte med venner."
                )
            }
            if let lobby = social.activeWorkoutSession, lobby.creatorID == owner, lobby.id != previousID {
                lobbyID = lobby.id
            }
        }
        guard !Task.isCancelled, session.profile.userID == owner else {
            return ATHLTHLocalization.choose(english: "Start cancelled.", norwegian: "Start avbrutt.")
        }
        do {
            try await WorkoutLaunchCoordinator.startRunQuick(
                configuration: configuration, session: session, settings: settings,
                gear: gear, phoneWorkout: phoneWorkout, watchConnection: watchConnection,
                spotify: spotify, ghostRace: ghostRace, workoutMirroring: workoutMirroring
            )
            if !embeddedInStudio && configuration.captureDevice == .iPhone && phoneWorkout.active != nil {
                routeActionMessage = ATHLTHLocalization.choose(
                    english: "Recording on iPhone.", norwegian: "Opptaket er i gang på iPhone."
                )
            } else if !embeddedInStudio && configuration.captureDevice == .iPhone && phoneWorkout.hasPendingLaunch {
                routeActionMessage = ATHLTHLocalization.choose(
                    english: "Waiting for GPS on iPhone.", norwegian: "Venter på GPS på iPhone."
                )
            } else {
                routeActionMessage = ATHLTHLocalization.choose(
                    english: "Start request sent. Check the selected device.",
                    norwegian: "Startforespørsel sendt. Sjekk valgt enhet."
                )
            }
            return nil
        } catch {
            if let lobbyID, session.profile.userID == owner {
                await social.cancelActiveWorkout(sessionID: lobbyID)
            }
            return error.localizedDescription
        }
    }

    private func startRouteOnWatch(
        _ route: TrainingRoute
    ) async {
        guard watchConnection.isReady else {
            routeActionError =
                ATHLTHLocalization.choose(english: "Apple Watch is not ready.", norwegian: "Apple Watch er ikke klar.")
            return
        }

        startingRoute = true
        defer { startingRoute = false }

        do {
            try watchConnection.sendRoute(route)
            watchConnection.sendWorkoutRouteSelection(
                route.id
            )
            try await watchConnection
                .startWorkoutOnWatch(.running)

            watchConnection.sendRunningWorkout(
                WatchRunningWorkoutTransfer(
                    title: route.title,
                    steps: [],
                    routeAlerts:
                        settings.routeAlertConfiguration
                )
            )

            routeActionMessage =
                ATHLTHLocalization.choose(english: "\(route.title) started on Apple Watch.", norwegian: "\(route.title) startet på Apple Watch.")
        } catch {
            routeActionError =
                error.localizedDescription
        }
    }

    /// Render only routes crossing the visible viewport before applying the
    /// 60-route drawing limit. Previously nearby off-screen routes consumed
    /// the first 35 slots and hid real trails in towns like Bodø.
    private func backgroundRouteWidth(_ base: CGFloat) -> CGFloat {
        guard let span = visibleRegion?.span.latitudeDelta, span.isFinite else { return base }
        let scale: CGFloat = span < 0.015 ? 1.15 : span > 0.08 ? 0.82 : 1
        return max(2, base * scale)
    }

    private var shouldClusterMapRoutes: Bool {
        guard selectedRoute == nil, let region = visibleRegion else {
            return false
        }
        return region.span.latitudeDelta >= 0.20 ||
            region.span.longitudeDelta >= 0.25
    }

    private var mapRouteClusters: [ATHLTHExploreRoutePolicy.Cluster] {
        guard let region = visibleRegion else { return [] }
        let halfLatitude = region.span.latitudeDelta * 0.58
        let halfLongitude = region.span.longitudeDelta * 0.58
        let centers = nearbyRoutes.compactMap { route
            -> ATHLTHExploreRoutePolicy.Center? in
            guard let coordinate = route.centerCoordinate,
                  abs(coordinate.latitude - region.center.latitude) <= halfLatitude,
                  abs(coordinate.longitude - region.center.longitude) <= halfLongitude
            else { return nil }
            return ATHLTHExploreRoutePolicy.Center(
                id: route.id,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
        }
        return ATHLTHExploreRoutePolicy.clusters(centers, region: region)
    }

    private func zoomToCluster(_ coordinate: CLLocationCoordinate2D) {
        guard let region = visibleRegion else { return }
        withAnimation(.easeInOut(duration: 0.28)) {
            mapPosition = .region(MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(
                    latitudeDelta: max(0.025, region.span.latitudeDelta * 0.4),
                    longitudeDelta: max(0.025, region.span.longitudeDelta * 0.4)
                )
            ))
        }
    }

    private var exploreOwnHistory: [PhoneWorkout] {
        guard phoneWorkout.recordingAccountID == session.profile.userID else { return [] }
        return phoneWorkout.history.filter { $0.end != nil }
    }

    private var exploreLinkedRouteIDs: Set<UUID> {
        Set(exploreOwnHistory.compactMap { $0.plannedComparisonRouteID ?? $0.plannedRouteID })
    }

    private var exploreCoachCompletedRouteIDs: Set<UUID> {
        let linked = exploreLinkedRouteIDs
        return linked.union(session.savedRoutes.compactMap { route in
            linked.contains(route.id) ? route.sharedSourceRouteID : nil
        })
    }

    private var hasExploreFilters: Bool {
        routeLengthFilter != .any || routeSort != .nearest || showOwnedRoutesOnly ||
        surfaceFilter != "any" || shapeFilter != "any" || visibilityFilter != "any" ||
        climbFilter != "any" || durationFilter != "any" || historyFilter != "any" ||
        customMinimum > 0 || customMaximum < 100 || !showFacilityPins ||
        facilityCategories != ExploreFacilityCategory.defaultSelection || facilityFavoritesOnly
    }

    private func resetExploreFilters() {
        routeLengthFilter = .any; routeSort = .nearest; showOwnedRoutesOnly = false
        surfaceFilter = "any"; shapeFilter = "any"; visibilityFilter = "any"
        climbFilter = "any"; durationFilter = "any"; historyFilter = "any"
        customMinimum = 0; customMaximum = 100
        showFacilityPins = true
        facilityCategories = ExploreFacilityCategory.defaultSelection
        facilityFavoritesOnly = false
    }

    private func matchesExploreFilters(_ item: AroundYouRouteItem, trail: PublicTrailRecord?, linkedIDs: Set<UUID>) -> Bool {
        let route = item.trainingRoute
        if visibilityFilter != "any" && route.visibility.rawValue != visibilityFilter { return false }
        if historyFilter == "saved" && !item.isSaved { return false }
        if historyFilter == "linked" || historyFilter == "unlinked" {
            let linked = linkedIDs.contains(route.id) || route.sharedSourceRouteID.map { linkedIDs.contains($0) } == true
            if linked != (historyFilter == "linked") { return false }
        }
        if surfaceFilter != "any" {
            let surfaces = ATHLTHRouteDetailsPolicy.cleanedSurfaces(route.surfacePercentages ?? [:])
            if surfaceFilter == "mixed" {
                guard surfaces.values.filter({ $0 > 0 }).count > 1 else { return false }
            } else if (surfaces[surfaceFilter] ?? 0) <= 0 { return false }
        }
        if shapeFilter != "any" {
            let shape = ATHLTHRouteDetailsPolicy.shape(route)
            switch shapeFilter {
            case "loop": if shape != .loop { return false }
            case "return": if shape != .outAndBack { return false }
            case "point": if shape != .pointToPoint { return false }
            default: break
            }
        }
        if climbFilter != "any" {
            let measured = ATHLTHRouteMiniElevationPolicy.summary(for: route, published: trail)
            guard let gain = measured.ascentMeters else { return false }
            let perKm = gain / max(0.1, route.distanceKilometers)
            if climbFilter == "flat" && perKm > 10 { return false }
            if climbFilter == "rolling" && (perKm <= 10 || perKm > 30) { return false }
            if climbFilter == "steep" && perKm <= 30 { return false }
        }
        if durationFilter != "any" {
            guard let estimates = ATHLTHExploreRouteMapPolicy.estimatedTimes(
                distanceKilometers: route.distanceKilometers,
                publicWalkSeconds: trail?.estimatedWalkSeconds, publicRunSeconds: trail?.estimatedRunSeconds
            ) else { return false }
            switch durationFilter {
            case "run30": if estimates.run > 1800 { return false }
            case "run60": if estimates.run > 3600 { return false }
            case "walk60": if estimates.walk > 3600 { return false }
            default: break
            }
        }
        return true
    }

    private func exploreChoice(_ title: String, selection: Binding<String>, options: [(String, String)]) -> some View {
        Picker(title, selection: selection) {
            ForEach(options, id: \.0) { item in Text(item.1).tag(item.0) }
        }
    }

    private var exploreAdvancedFilters: some View {
        Form {
            Section("Kart") {
                Picker("Vis på kartet", selection: $filter) {
                    ForEach(AroundYouFilter.allCases) { Text($0.title).tag($0) }
                }
                Picker("Kartlag", selection: $mapLayer) {
                    ForEach(ExploreMapLayer.allCases) { Text($0.title).tag($0) }
                }
            }
            Section("Treningssteder") {
                if !exploreSyncMessage.isEmpty {
                    Text(exploreSyncMessage).font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Vis treningssteder", isOn: $showFacilityPins)
                ForEach(ExploreFacilityCategory.allCases) { category in
                    Toggle(isOn: Binding(
                        get: { enabledFacilityCategories.contains(category) },
                        set: { enabled in
                            var categories = enabledFacilityCategories
                            if enabled { categories.insert(category) } else { categories.remove(category) }
                            facilityCategories = ExploreFacilityCategory.selectionString(categories)
                        }
                    )) { Label(category.title, systemImage: category.symbol) }
                    .disabled(!showFacilityPins)
                }
                Toggle("Kun favoritter", isOn: $facilityFavoritesOnly)
                    .disabled(!showFacilityPins)
                Text("Steder vises først når du zoomer inn på kartet.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Utforsk") {
                Button("Finn treningssteder") { showAdvancedFilters = false; showFacilities = true }
                Button("Se eksisterende ruter") { showAdvancedFilters = false; showDiscoveryList = true }
                Button("Mitt private aktivitetskart") { showAdvancedFilters = false; showPersonalMap = true }
                Button("Offentlig popularitetskart") { showAdvancedFilters = false; showHeatmap = true }
                Button("Oppdag rute") { showAdvancedFilters = false; creationMode = .discover }
            }
            Section(ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")) {
                HStack {
                    Text("Min. \(customMinimum, specifier: "%.0f") km")
                    Slider(value: $customMinimum, in: 0...100, step: 1)
                        .onChange(of: customMinimum) { _, value in
                            if customMaximum < value { customMaximum = value }
                            routeLengthFilter = .any
                        }
                }
                HStack {
                    Text("Maks. \(customMaximum, specifier: "%.0f") km")
                    Slider(value: $customMaximum, in: 0...100, step: 1)
                        .onChange(of: customMaximum) { _, value in
                            if customMinimum > value { customMinimum = value }
                            routeLengthFilter = .any
                        }
                }
                Picker("Distanse", selection: $routeLengthFilter) {
                    ForEach(ExploreRouteLengthFilter.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            Section(ATHLTHLocalization.choose(english: "Route", norwegian: "Rute")) {
                exploreChoice(ATHLTHLocalization.choose(english: "Surface", norwegian: "Underlag"), selection: $surfaceFilter,
                    options: [("any", ATHLTHLocalization.choose(english: "All", norwegian: "Alle")), ("mixed", ATHLTHLocalization.choose(english: "Mixed", norwegian: "Blandet"))] + ATHLTHRouteSurface.allCases.map { ($0.rawValue, $0.title) })
                exploreChoice(ATHLTHLocalization.choose(english: "Route type", norwegian: "Løypetype"), selection: $shapeFilter,
                    options: [("any",ATHLTHLocalization.choose(english: "All", norwegian: "Alle")),("loop",ATHLTHLocalization.choose(english: "Loop", norwegian: "Rundløype")),("return",ATHLTHLocalization.choose(english: "Out and back", norwegian: "Tur/retur")),("point",ATHLTHLocalization.choose(english: "A to B", norwegian: "A til B"))])
                exploreChoice(ATHLTHLocalization.choose(english: "Elevation gain", norwegian: "Høydemeter"), selection: $climbFilter,
                    options: [("any",ATHLTHLocalization.choose(english: "All", norwegian: "Alle")),("flat",ATHLTHLocalization.choose(english: "Flat ≤10 m/km", norwegian: "Flat ≤10 hm/km")),("rolling",ATHLTHLocalization.choose(english: "Rolling 10–30 m/km", norwegian: "Kupert 10–30 hm/km")),("steep",ATHLTHLocalization.choose(english: "Hilly >30 m/km", norwegian: "Bratt >30 hm/km"))])
                exploreChoice(ATHLTHLocalization.choose(english: "Estimated duration", norwegian: "Estimert varighet"), selection: $durationFilter,
                    options: [("any",ATHLTHLocalization.choose(english: "All", norwegian: "Alle")),("run30",ATHLTHLocalization.choose(english: "Run ≤30 min", norwegian: "Løp ≤30 min")),("run60",ATHLTHLocalization.choose(english: "Run ≤60 min", norwegian: "Løp ≤60 min")),("walk60",ATHLTHLocalization.choose(english: "Walk ≤60 min", norwegian: "Gå ≤60 min"))])
                Text("Ruter uten dokumentert underlag eller høyde vises ikke når slike filtre er aktive.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Synlighet og historikk") {
                Toggle("Kun mine og lagrede", isOn: $showOwnedRoutesOnly)
                exploreChoice(ATHLTHLocalization.choose(english: "Visibility", norwegian: "Synlighet"), selection: $visibilityFilter,
                    options: [("any",ATHLTHLocalization.choose(english: "All", norwegian: "Alle")),("public",ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")),("friends",ATHLTHLocalization.choose(english: "Followers", norwegian: "Følgere")),("private",ATHLTHLocalization.choose(english: "Private", norwegian: "Privat"))])
                exploreChoice(ATHLTHLocalization.choose(english: "Workouts linked to the route", norwegian: "Økter knyttet til ruten"), selection: $historyFilter,
                    options: [("any",ATHLTHLocalization.choose(english: "All", norwegian: "Alle")),("linked",ATHLTHLocalization.choose(english: "Completed with a linked workout", norwegian: "Gjennomført med koblet økt")),("unlinked",ATHLTHLocalization.choose(english: "No linked workout", norwegian: "Ingen koblet økt")),("saved",ATHLTHLocalization.choose(english: "Saved routes", norwegian: "Lagrede ruter"))])
                Text("Historikkfilteret bruker ferdige ATHLTH-økter på iPhone med koblet rute-ID.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Sorter", selection: $routeSort) {
                    ForEach(ExploreRouteSort.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            Button("Nullstill filtre", action: resetExploreFilters)
        }
        .navigationTitle("Kartfiltre")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Ferdig") { showAdvancedFilters = false }
            }
        }
    }

    private var exploreDiscoveryList: some View {
        let routes = mapVisibleRoutes
        let target = discoveryTargetKilometers
        let suggested = routes.sorted {
            abs($0.distanceKilometers - target) < abs($1.distanceKilometers - target)
        }
        let linked = exploreLinkedRouteIDs
        let popular = routes.filter { (routePopularity[$0.id]?.totalAttempts ?? 0) > 0 }
            .sorted { (routePopularity[$0.id]?.totalAttempts ?? 0) > (routePopularity[$1.id]?.totalAttempts ?? 0) }
        let weekly = popular.filter { (routePopularity[$0.id]?.weeklyAttempts ?? 0) > 0 }
            .sorted { (routePopularity[$0.id]?.weeklyAttempts ?? 0) > (routePopularity[$1.id]?.weeklyAttempts ?? 0) }
        let newRoutes = routes.filter { !linked.contains($0.id) && !($0.trainingRoute.sharedSourceRouteID.map { linked.contains($0) } ?? false) }
        return List {
            Section {
                Button {
                    discoveryCreationMode = .coach
                    showDiscoveryList = false
                } label: { Label("Lag en ny rute med ATHLTH Coach", systemImage: "sparkles") }
                Button {
                    discoveryCreationMode = .manual
                    showDiscoveryList = false
                } label: { Label("Lag egen rute", systemImage: "plus") }
            }
            if routes.isEmpty {
                Text("Ingen ruter i kartområdet med valgte filtre. Søk i et større område eller endre filtrene.")
                    .foregroundStyle(.secondary)
            } else {
                Section("Forslag til deg") {
                    ForEach(Array(suggested.prefix(6))) { item in exploreDiscoveryRow(item) }
                    Text(discoveryTargetReason)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Populært i kartområdet") {
                    if popularityLoading {
                        ProgressView()
                    } else if popularityFailed {
                        Text("Popularitet kunne ikke lastes.").font(.caption).foregroundStyle(.secondary)
                    } else if popular.isEmpty {
                        Text("Ikke nok kvalifiserte forsøk fra forskjellige utøvere ennå.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(popular.prefix(6))) { item in exploreDiscoveryRow(item) }
                    }
                }
                if !weekly.isEmpty {
                    Section("Populært siste 7 dager") {
                        ForEach(Array(weekly.prefix(6))) { item in exploreDiscoveryRow(item) }
                    }
                }
                Section("Ikke registrert på iPhone") {
                    ForEach(Array(newRoutes.prefix(10))) { item in exploreDiscoveryRow(item) }
                }
                Section("Nylig opprettet") {
                    ForEach(Array(routes.filter { !$0.isPublicTrail }.sorted {
                        $0.trainingRoute.createdAt > $1.trainingRoute.createdAt
                    }.prefix(6))) { item in exploreDiscoveryRow(item) }
                }
                Section("Ruter i kartområdet") {
                    ForEach(routes) { item in exploreDiscoveryRow(item) }
                }
            }
        }
        .navigationTitle(ATHLTHLocalization.choose(english: "Browse routes", norwegian: "Se eksisterende ruter"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(session.profile.userID)-\(routes.map(\.id.uuidString).sorted().joined(separator: ","))") {
            await loadExplorePopularity(routes)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Lukk") { showDiscoveryList = false } }
        }
    }

    private func prepareDiscoveryRecommendations() {
        // Called only when the user opens Discover. No extra HealthKit fetch,
        // route import, location read, or network transfer is performed.
        let today = Date()
        var planned = session.activePlan.map { session.plannedSessions(on: today, in: $0) } ?? []
        planned += session.standalonePlannedSessions.filter {
            $0.scheduledStart.map { Calendar.current.isDate($0, inSameDayAs: today) } == true
        }
        if let workout = planned.first(where: {
            ($0.kind == .running || $0.kind == .walking) && $0.cancelledAt == nil &&
            ($0.targetDistanceKilometers.map { $0.isFinite && $0 > 0 } == true ||
             $0.durationMinutes.map { $0 > 0 } == true)
        }) {
            let pace = workout.targetPaceSecondsPerKilometer.flatMap {
                $0.isFinite && $0 > 0 ? $0 : nil
            } ?? (workout.kind == .walking ? 720 : 360)
            discoveryTargetKilometers = workout.targetDistanceKilometers.flatMap {
                $0.isFinite && $0 > 0 ? $0 : nil
            } ?? (Double(workout.durationMinutes ?? 30) * 60 / pace)
            discoveryTargetReason = ATHLTHLocalization.choose(english: "Suggestions for today's workout: \(workout.title).", norwegian: "Forslag til dagens økt: \(workout.title).")
            return
        }
        let health = settings.appleHealthIntegrationEnabled ? HealthKitManager.shared.workouts : []
        let healthIDs = Set(health.map(\.id))
        var seen = Set<UUID>()
        var samples: [(Date, Double)] = []
        for workout in health where workout.activity == .running && workout.isIndoor != true {
            guard seen.insert(workout.id).inserted,
                  let meters = workout.distanceMeters, meters.isFinite, meters > 500 else { continue }
            samples.append((workout.startDate, meters))
        }
        for workout in exploreOwnHistory where !workout.walking && workout.runEnvironment != .treadmill {
            guard workout.distanceMeters.isFinite, workout.distanceMeters > 500,
                  seen.insert(workout.id).inserted,
                  workout.healthID.map({ !healthIDs.contains($0) }) ?? true else { continue }
            samples.append((workout.start, workout.distanceMeters))
        }
        let recent = samples.sorted { $0.0 > $1.0 }.prefix(8)
        discoveryTargetKilometers = recent.isEmpty ? 5 : recent.reduce(0.0) { $0 + $1.1 / 1000 } / Double(recent.count)
        discoveryTargetReason = recent.isEmpty ? ATHLTHLocalization.choose(english: "Suggestions around 5 km.", norwegian: "Forslag nær 5 km.") :
            ATHLTHLocalization.choose(english: "Suggestions based on recent runs in your available training history.", norwegian: "Forslag basert på nyere løpeturer i tilgjengelig treningshistorikk.")
    }

    private func loadExplorePopularity(_ routes: [AroundYouRouteItem]) async {
        let account = session.profile.userID
        let ids = Array(Set(routes.filter { $0.trainingRoute.visibility == .publicProfile }.map { $0.id.uuidString.lowercased() })).sorted()
        let key = account.uuidString + "|" + ids.joined(separator: ",")
        if key == popularityCacheKey, let date = popularityFetchedAt,
           Date().timeIntervalSince(date) < 120 {
            popularityLoading = false
            return
        }
        routePopularity = [:]
        popularityFailed = false
        guard !ids.isEmpty else { popularityLoading = false; return }
        popularityLoading = true
        defer { if !Task.isCancelled { popularityLoading = false } }
        do {
            let rows: [ExploreRoutePopularity] = try await SupabaseEnvironment.client
                .rpc("explore_route_popularity", params: ["p_route_ids": ids])
                .execute().value
            guard !Task.isCancelled, session.profile.userID == account else { return }
            routePopularity = Dictionary(rows.map { ($0.routeID, $0) }, uniquingKeysWith: { first, _ in first })
            popularityCacheKey = key
            popularityFetchedAt = Date()
        } catch {
            guard !Task.isCancelled, session.profile.userID == account else { return }
            popularityFailed = true
        }
    }

    private func exploreDiscoveryRow(_ item: AroundYouRouteItem) -> some View {
        Button {
            showDiscoveryList = false
            focusExploreRoute(item.trainingRoute)
        } label: {
            HStack(spacing: 10) {
                ATHLTHRoutePreviewCover(route: item.trainingRoute, allowsLiveSnapshot: false)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text("\(item.distanceKilometers, specifier: "%.1f") km · \(ATHLTHRouteDetailsPolicy.shape(item.trainingRoute).label)")
                        .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    if let stats = routePopularity[item.id] {
                        Text(ATHLTHLocalization.choose(english: "\(stats.totalAttempts) qualified attempts", norwegian: "\(stats.totalAttempts) kvalifiserte forsøk"))
                            .font(.caption2).foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }
            .foregroundStyle(ATHLTHTheme.primaryText)
        }
        .buttonStyle(.plain)
    }

    private func focusExploreRoute(_ route: TrainingRoute) {
        selectRoute(route)
    }

    private func updateRoutePreviewSize(_ size: CGSize) {
        let rounded = CGSize(width: ceil(size.width / 8) * 8,
                             height: ceil(size.height / 8) * 8)
        if routePreviewSize != rounded { routePreviewSize = rounded }
    }

    private var selectedRouteFocusKey: String {
        guard let route = selectedRoute else { return "none" }
        return "\(route.id)|\(routeFocusRequest)|\(isActive)|\(Int(studioMapWidth))|\(Int(studioMapHeight))|\(routePreviewSize.width)|\(routePreviewSize.height)"
    }

    private func focusSelectedRouteInViewport() {
        guard let route = selectedRoute, routePreviewSize.height > 0,
              studioMapWidth > 0, studioMapHeight > 0 else { return }
        // The wide iPad places the card on the left; use the available
        // space to its right. On iPhone use the map above the card.
        let sideBySide = studioWideMap && studioMapWidth - routePreviewSize.width >= 180
        // Both phone and Studio hide browsing controls in selection mode.
        let top: CGFloat = embeddedInStudio ? 28 : 22
        guard let rect = ATHLTHExploreRouteMapPolicy.focusRect(
            points: route.coordinates.map(\.coordinate),
            viewport: CGSize(width: studioMapWidth, height: studioMapHeight),
            top: top,
            bottom: sideBySide ? 20 : routePreviewSize.height,
            leading: sideBySide ? routePreviewSize.width : 0
        ) else { return }
        suppressNextSearchPrompt = true
        withAnimation(.easeInOut(duration: 0.30)) {
            mapPosition = .rect(rect)
        }
    }

    private var geometryPreparationKey: String {
        guard isActive, (filter == .all || filter == .routes), !shouldClusterMapRoutes else { return "inactive" }
        return "\(session.profile.userID)-\(routeCatalogRevision)-" + mapVisibleRoutes.map(\.id.uuidString).joined(separator: ",")
    }

    private var mapSearchRoutes: [TrainingRoute] {
        var seen = Set<UUID>()
        return ((selectedRoute.map { [$0] } ?? []) + session.savedRoutes + nearbyRoutes.map(\.trainingRoute))
            .filter { seen.insert($0.id).inserted }
    }

    private var mapVisibleRoutes: [AroundYouRouteItem] {
        let _ = mapGeometryRevision
        let routes = nearbyRoutes
        // Selection is never culled by the viewport or 60-route budget.
        // Draw it last, over the dimmed background routes.
        let selectedItem = selectedRoute.map { route in
            routes.first(where: { $0.id == route.id }) ??
                routePresentationCache.item(for: route,
                    isMine: route.ownerID == session.profile.userID,
                    isSaved: isRouteSaved(route))
        }
        let backgroundRoutes = routes.lazy.filter { $0.id != selectedItem?.id }
        let budget = selectedItem == nil ? 60 : 59
        guard let visibleRegion else {
            return Array(backgroundRoutes.prefix(budget)) + (selectedItem.map { [$0] } ?? [])
        }
        let paddingLatitude = max(0.003, abs(visibleRegion.span.latitudeDelta) * 0.08)
        let paddingLongitude = max(0.003, abs(visibleRegion.span.longitudeDelta) * 0.08)
        let south = visibleRegion.center.latitude -
            visibleRegion.span.latitudeDelta / 2 - paddingLatitude
        let north = visibleRegion.center.latitude +
            visibleRegion.span.latitudeDelta / 2 + paddingLatitude
        let west = visibleRegion.center.longitude -
            visibleRegion.span.longitudeDelta / 2 - paddingLongitude
        let east = visibleRegion.center.longitude +
            visibleRegion.span.longitudeDelta / 2 + paddingLongitude
        return Array(backgroundRoutes.filter { route in
            guard let bounds = route.renderBounds else { return false }
            return bounds.north >= south && bounds.south <= north &&
                bounds.east >= west && bounds.west <= east
        }.prefix(budget)) + (selectedItem.map { [$0] } ?? [])
    }

    private var nearbyRoutes: [AroundYouRouteItem] {
        let location = activeSearchCenter ?? locationStore.location
        // Rebuild only on route data, filter or meaningful search-center changes.
        // Camera animation, selection, leaderboard and photo updates reuse the catalog.
        let centerKey = location.flatMap { value -> String? in
            guard CLLocationCoordinate2DIsValid(value.coordinate) else { return nil }
            return "\(Int((value.coordinate.latitude * 1000).rounded())):\(Int((value.coordinate.longitude * 1000).rounded()))"
        } ?? "none"
        let historyKey = historyFilter == "any" ? "none" : String(phoneWorkout.historyRevision)
        let key = [session.profile.userID.uuidString, String(routeCatalogRevision), centerKey, historyKey,
            routeLengthFilter.rawValue, routeSort.rawValue, String(showOwnedRoutesOnly), surfaceFilter,
            shapeFilter, visibilityFilter, climbFilter, durationFilter, historyFilter,
            String(customMinimum), String(customMaximum)].joined(separator: "|")
        return routePresentationCache.filtered(key: key) { buildNearbyRoutes() }
    }

    private func buildNearbyRoutes() -> [AroundYouRouteItem] {
        var routesByID:
            [UUID: AroundYouRouteItem] = [:]
        // Set lookups avoid scanning every saved route for every public or
        // community route as accounts grow into hundreds of saved tracks.
        let savedIDs = Set(session.savedRoutes.map(\.id))
        let savedSourceIDs = Set(
            session.savedRoutes.compactMap(\.sharedSourceRouteID)
        )

        // Only results from the searched viewport are on this map.
        // Saved/owned routes are merged below from the on-device library.
        for record in routeDiscovery.localRoutes {
            let route = record.trainingRoute
            routesByID[route.id] = routePresentationCache.item(
                for: route,
                isMine: route.ownerID == session.profile.userID,
                isSaved: savedIDs.contains(route.id) ||
                    savedSourceIDs.contains(route.id)
            )
        }

        for route in session.savedRoutes {
            routesByID[route.id] = routePresentationCache.item(
                for: route,
                isMine: route.ownerID == session.profile.userID &&
                    route.sharedSourceRouteID == nil,
                isSaved: true
            )
        }

        for trail in publicTrailDiscovery.trails {
            let route = trail.trainingRoute
            routesByID[route.id] = routePresentationCache.item(
                for: route,
                isMine: false,
                isSaved: savedSourceIDs.contains(route.id),
                isPublicTrail: true
            )
        }
        routePresentationCache.removeAbsent(Set(routesByID.keys))

        let linkedIDs = historyFilter == "any" ? Set<UUID>() : exploreLinkedRouteIDs
        let trails: [UUID: PublicTrailRecord] = climbFilter == "any" && durationFilter == "any" ? [:] : Dictionary(publicTrailDiscovery.trails.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let values = Array(routesByID.values).filter {
            routeLengthFilter.matches($0.distanceKilometers) &&
            $0.distanceKilometers >= customMinimum && $0.distanceKilometers <= customMaximum &&
            (!showOwnedRoutesOnly || $0.isMine || $0.isSaved) &&
            matchesExploreFilters($0, trail: trails[$0.id], linkedIDs: linkedIDs)
        }

        guard let location =
                activeSearchCenter ??
                locationStore.location
        else {
            return values.sorted {
                if routeSort == .newest { return $0.trainingRoute.createdAt > $1.trainingRoute.createdAt }
                return routeSort == .longest
                    ? $0.distanceKilometers > $1.distanceKilometers
                    : $0.distanceKilometers < $1.distanceKilometers
            }
        }

        let candidates =
            values.compactMap {
                route ->
                    (
                        AroundYouRouteItem,
                        CLLocationDistance
                    )?
                in
                guard let center =
                        route.centerCoordinate
                else {
                    return nil
                }

                let distance = CLLocation(
                    latitude: center.latitude,
                    longitude: center.longitude
                )
                .distance(from: location)

                // No fixed GPS radius: zoomed-out areas can be wider.
                return (route, distance)
            }

        return candidates
            .sorted { lhs, rhs in
                // Own and saved routes must not be pushed off the 35-route
                // map cap by a nearby collection of public trail fragments.
                if lhs.0.isMine != rhs.0.isMine { return lhs.0.isMine }
                if lhs.0.isSaved != rhs.0.isSaved { return lhs.0.isSaved }
                switch routeSort {
                case .nearest:
                    return lhs.1 < rhs.1
                case .shortest:
                    return lhs.0.distanceKilometers <
                        rhs.0.distanceKilometers
                case .longest:
                    return lhs.0.distanceKilometers > rhs.0.distanceKilometers
                case .newest:
                    return lhs.0.trainingRoute.createdAt > rhs.0.trainingRoute.createdAt
                }
            }
            .map(\.0)
    }

    /// Only marketplace listings can become public map pins.
    /// Private invitations and private meeting coordinates are NEVER used.
    private var publicMapPosts: [TrainTogetherPost] {
        marketplace.posts.filter { post in
            ExplorePublicWorkoutMapPolicy.canDisplay(
                status: post.status,
                broadArea: post.broadArea,
                scheduledStart: post.scheduledStart
            )
        }
    }

    private var publicWorkoutLookupKey: String {
        publicMapPosts
            .prefix(30)
            .map { $0.id.uuidString + ":" + $0.broadArea }
            .sorted()
            .joined(separator: "|")
    }

    private var nearbyPublicWorkoutPins: [ExploreTrainTogetherAreaPin] {
        guard let center = activeSearchCenter ?? locationStore.location else {
            return publicWorkoutPins
        }
        return publicWorkoutPins.filter { pin in
            CLLocation(
                latitude: pin.coordinate.latitude,
                longitude: pin.coordinate.longitude
            ).distance(from: center) <= 50_000
        }
    }

    @MainActor
    private func resolvePublicWorkoutAreas() async {
        let posts = Array(publicMapPosts.prefix(30))
        var resolved: [ExploreTrainTogetherAreaPin] = []

        for post in posts {
            if Task.isCancelled { return }
            let area = post.broadArea.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            let key = area.lowercased()

            if let center = cachedPublicAreaCenters[key] {
                resolved.append(.init(post: post, coordinate: center))
                continue
            }

            // Apple Maps resolves an approximate public city/area.
            // train_together_post_meetups is never accessed here.
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = area
            request.resultTypes = .address
            do {
                let result = try await MKLocalSearch(request: request).start()
                guard let coordinate = result.mapItems.first?.placemark.coordinate
                else { continue }
                cachedPublicAreaCenters[key] = coordinate
                resolved.append(.init(post: post, coordinate: coordinate))
            } catch {
                // A location lookup failure must not hide other workouts.
                continue
            }
        }

        if !Task.isCancelled {
            publicWorkoutPins = resolved
        }
    }

    private var nearbyEvents:
        [CommunityEventItem] {
        let candidates =
            community.upcomingEvents.filter {
                $0.event.visibility ==
                    ProfileVisibility
                        .publicProfile
                        .rawValue
            }

        guard let location =
                activeSearchCenter ??
                locationStore.location
        else {
            return candidates
        }

        return candidates
            .compactMap {
                item ->
                    (
                        CommunityEventItem,
                        CLLocationDistance
                    )?
                in
                guard let coordinate =
                        eventCoordinate(item)
                else {
                    return nil
                }

                let distance = CLLocation(
                    latitude:
                        coordinate.latitude,
                    longitude:
                        coordinate.longitude
                )
                .distance(from: location)

                guard distance <= 50_000
                else {
                    return nil
                }

                return (item, distance)
            }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    private func challengeCoordinate(
        _ challenge: ATHLTHChallenge
    ) -> CLLocationCoordinate2D? {
        if let meetup = challenge.rules.meetup {
            return CLLocationCoordinate2D(
                latitude: meetup.latitude,
                longitude: meetup.longitude
            )
        }

        guard let coordinates =
                challenge.rules.route?.coordinates,
              !coordinates.isEmpty
        else {
            return nil
        }

        let latitude =
            coordinates.reduce(0) {
                $0 + $1.latitude
            } / Double(coordinates.count)
        let longitude =
            coordinates.reduce(0) {
                $0 + $1.longitude
            } / Double(coordinates.count)

        return CLLocationCoordinate2D(
            latitude: latitude,
            longitude: longitude
        )
    }

    private func eventCoordinate(
        _ item: CommunityEventItem
    ) -> CLLocationCoordinate2D? {
        guard let latitude =
                item.event.latitude,
              let longitude =
                item.event.longitude
        else {
            return nil
        }

        return CLLocationCoordinate2D(
            latitude: latitude,
            longitude: longitude
        )
    }

    @MainActor
    private func searchVisibleArea() async {
        guard !isSearchingVisibleArea,
              let requestedRegion = visibleRegion,
              RouteDiscoveryRegionBounds(region: requestedRegion) != nil
        else { return }

        hasRequestedInitialVisibleSearch = true
        isSearchingVisibleArea = true
        defer { isSearchingVisibleArea = false }

        // Capture the viewport at tap time. A later pan never changes the
        // request in flight or triggers another request automatically.
        activeSearchCenter = CLLocation(
            latitude: requestedRegion.center.latitude,
            longitude: requestedRegion.center.longitude
        )
        withAnimation(.easeInOut(duration: 0.16)) {
            selectedRoute = nil
            selectedEvent = nil
            selectedPublicWorkout = nil
        }

        async let trails: Void = publicTrailDiscovery.refresh(
            in: requestedRegion,
            // Reuse a recent in-memory trail response on initial entry.
            // An explicit later area search still requests fresh results.
            force: lastSearchedRegion != nil
        )
        async let routes: Void = routeDiscovery.refreshVisibleRegion(
            requestedRegion
        )
        _ = await (trails, routes)

        guard !Task.isCancelled else { return }
        lastSearchedRegion = requestedRegion
        shouldSearchVisibleArea = visibleRegion.map {
            ExploreVisibleRegionSearchPolicy.needsSearch(
                current: $0,
                lastSearched: requestedRegion
            )
        } ?? false
    }

    private var explorePreferences: ExploreAccountPreferences {
        ExploreAccountPreferences(
            filter: filter,
            showOwnedRoutesOnly: showOwnedRoutesOnly,
            routeLengthFilter: routeLengthFilter,
            routeSort: routeSort,
            mapLayer: mapLayer,
            surfaceFilter: surfaceFilter,
            shapeFilter: shapeFilter,
            visibilityFilter: visibilityFilter,
            climbFilter: climbFilter,
            durationFilter: durationFilter,
            historyFilter: historyFilter,
            customMinimum: customMinimum,
            customMaximum: customMaximum,
            showFacilityPins: showFacilityPins,
            facilityCategories: facilityCategories,
            facilityFavorites: facilityFavorites,
            facilityFavoritesOnly: facilityFavoritesOnly,
            equipmentByPlace: equipmentByPlace
        )
    }

    private func applyExplorePreferences(_ value: ExploreAccountPreferences) {
        filter = value.filter
        showOwnedRoutesOnly = value.showOwnedRoutesOnly
        routeLengthFilter = value.routeLengthFilter
        routeSort = value.routeSort
        mapLayer = value.mapLayer
        surfaceFilter = value.surfaceFilter
        shapeFilter = value.shapeFilter
        visibilityFilter = value.visibilityFilter
        climbFilter = value.climbFilter
        durationFilter = value.durationFilter
        historyFilter = value.historyFilter
        customMinimum = value.customMinimum
        customMaximum = value.customMaximum
        showFacilityPins = value.showFacilityPins
        facilityCategories = value.facilityCategories
        facilityFavorites = value.facilityFavorites
        facilityFavoritesOnly = value.facilityFavoritesOnly
        equipmentByPlace = value.equipmentByPlace
    }

    @MainActor
    private func loadExploreAccountPreferences() async {
        let id = session.profile.userID
        guard session.signedIn, !session.previewModeEnabled else {
            if exploreLoadedAccount != nil {
                exploreLoadedAccount = nil
                applyExplorePreferences(ExploreAccountPreferences())
            }
            return
        }
        if exploreLoadedAccount != id {
            exploreLoadedAccount = nil
            let local = AccountLocalStorage.read(ExploreAccountCache.self, name: "explorePreferences.v1", userID: id)
            let value = local?.preferences ?? ExploreAccountPreferences()
            // Seed the cache before applying so the observer does not mistake
            // account restoration for an edit made on this device.
            if local == nil {
                AccountLocalStorage.write(ExploreAccountCache(preferences: value, editedAt: .distantPast, pending: false),
                                          name: "explorePreferences.v1", userID: id)
            }
            applyExplorePreferences(value)
            exploreLoadedAccount = id
        }
        guard isActive else { return }
        await syncExploreAccountPreferences(userID: id)
    }

    @MainActor
    private func syncExploreAccountPreferences(userID: UUID) async {
        let client = SupabaseEnvironment.client
        guard exploreLoadedAccount == userID, session.signedIn, !session.previewModeEnabled,
              session.profile.userID == userID, client.auth.currentUser?.id == userID,
              exploreSyncAccount == nil else { return }
        exploreSyncAccount = userID
        defer {
            if exploreSyncAccount == userID { exploreSyncAccount = nil }
        }
        func ownsAccount() -> Bool {
            exploreLoadedAccount == userID && session.signedIn && !session.previewModeEnabled &&
                session.profile.userID == userID && client.auth.currentUser?.id == userID
        }
        do {
            let rows: [ExploreAccountRemote] = try await client.from("athlth_explore_account_state")
                .select("preferences,edited_at").eq("user_id", value: userID).limit(1).execute().value
            guard ownsAccount() else { return }
            let remote = rows.first
            guard var local = AccountLocalStorage.read(ExploreAccountCache.self, name: "explorePreferences.v1", userID: userID) else { return }
            if let remote, !local.pending {
                local = ExploreAccountCache(preferences: remote.preferences, editedAt: remote.edited_at, pending: false)
                AccountLocalStorage.write(local, name: "explorePreferences.v1", userID: userID)
                applyExplorePreferences(local.preferences)
            }
            // Retain pending local edits until the server acknowledges them.
            // A second edit during upload is picked up by this same loop.
            while ownsAccount(), let pending = AccountLocalStorage.read(ExploreAccountCache.self, name: "explorePreferences.v1", userID: userID), pending.pending {
                try await client.from("athlth_explore_account_state").upsert(
                    ExploreAccountWrite(user_id: userID, preferences: pending.preferences, edited_at: pending.editedAt),
                    onConflict: "user_id"
                ).execute()
                guard ownsAccount() else { return }
                if AccountLocalStorage.read(ExploreAccountCache.self, name: "explorePreferences.v1", userID: userID) == pending {
                    var acknowledged = pending
                    acknowledged.pending = false
                    AccountLocalStorage.write(acknowledged, name: "explorePreferences.v1", userID: userID)
                }
            }
            exploreSyncMessage = ""
        } catch {
            if ownsAccount() { exploreSyncMessage = ATHLTHLocalization.choose(english: "Saved on this device. Account sync is pending.", norwegian: "Lagret på enheten. Kontosynkronisering venter.") }
        }
    }

    private var enabledFacilityCategories: Set<ExploreFacilityCategory> {
        Set(facilityCategories.split(separator: ",").compactMap { ExploreFacilityCategory(rawValue: String($0)) })
    }

    private var facilitySearchKey: String {
        guard isActive, showFacilityPins, (filter == .all || filter == .places),
              selectedRoute == nil, let region = visibleRegion,
              ExploreFacilityPin.shouldShow(in: region), !enabledFacilityCategories.isEmpty else { return "inactive" }
        return facilityCategories + String(format: "|%.3f|%.3f|%.3f|%.3f",
            region.center.latitude, region.center.longitude, region.span.latitudeDelta, region.span.longitudeDelta)
    }

    private var visibleFacilityPins: [ExploreFacilityPin] {
        guard facilitySearchKey != "inactive", let region = visibleRegion else { return [] }
        let categories = enabledFacilityCategories
        return facilityPins.filter {
            categories.contains($0.category) && ExploreFacilityPin.contains($0.item.placemark.coordinate, in: region)
                && (!facilityFavoritesOnly || isFavoriteFacility($0))
        }
    }

    private struct ProjectedFacility {
        let facility: ExploreFacilityPin
        let point: CGPoint
    }

    private func projectedRouteLayout(
        _ routes: [AroundYouRouteItem], using proxy: MapProxy,
        facilities: [ProjectedFacility], facilityLabels: Set<String>
    ) -> ATHLTHExploreRouteMapPolicy.BrowseMarkerLayout {
        guard selectedRoute == nil else { return .init() }
        let candidates = routes.compactMap { route -> ATHLTHExploreRouteMapPolicy.BrowseMarker? in
            guard let coordinate = route.centerCoordinate,
                  let point = proxy.convert(coordinate, to: .local) else { return nil }
            return .init(id: route.id, title: route.title, point: point, kind: route.browseKind)
        }
        // MapReader may not have a projection until the first layout.
        guard !candidates.isEmpty else {
            return .init(markerIDs: Set(routes.filter { $0.centerCoordinate != nil }.map(\.id)))
        }
        let reserved = facilities.flatMap { item -> [CGRect] in
            let icon = CGRect(x: item.point.x - 12, y: item.point.y - 12, width: 24, height: 24)
            if facilityLabels.contains(item.facility.id) {
                return [icon, CGRect(x: item.point.x - 47, y: item.point.y - 25, width: 94, height: 14)]
            }
            return [icon]
        }
        return ATHLTHExploreRouteMapPolicy.browseMarkerLayout(
            candidates, region: visibleRegion,
            viewport: CGSize(width: studioMapWidth, height: studioMapHeight), reserved: reserved)
    }

    private func projectedFacilityLayout(using proxy: MapProxy) -> [ProjectedFacility] {
        let pins = visibleFacilityPins
        let favorites = Set(facilityFavorites.split(separator: "\n").map(String.init))
        // Stable partition: favorites win collisions, others keep distance order.
        let prioritized = pins.filter { favorites.contains(favoriteFacilityKey($0)) } +
            pins.filter { !favorites.contains(favoriteFacilityKey($0)) }
        var result: [ProjectedFacility] = []
        for facility in prioritized {
            guard let point = proxy.convert(facility.item.placemark.coordinate, to: .local),
                  point.x.isFinite, point.y.isFinite else { continue }
            guard !result.contains(where: { hypot($0.point.x - point.x, $0.point.y - point.y) < 26 }) else { continue }
            result.append(ProjectedFacility(facility: facility, point: point))
        }
        return result
    }

    private func facilityLabelIDs(_ projected: [ProjectedFacility]) -> Set<String> {
        guard let region = visibleRegion,
              region.span.latitudeDelta <= 0.045, region.span.longitudeDelta <= 0.10 else { return [] }
        let icons = projected.map {
            CGRect(x: $0.point.x - 10, y: $0.point.y - 10, width: 20, height: 20)
        }
        var accepted: [CGRect] = []
        var ids = Set<String>()
        for item in projected {
            let width = min(94.0, max(20.0, CGFloat(item.facility.name.count) * 4.5 + 8))
            let label = CGRect(x: item.point.x - width / 2, y: item.point.y - 24, width: width, height: 13)
            guard !icons.contains(where: { $0.intersects(label) }),
                  !accepted.contains(where: { $0.insetBy(dx: -3, dy: -2).intersects(label) }) else { continue }
            accepted.append(label)
            ids.insert(item.facility.id)
        }
        return ids
    }

    private func favoriteFacilityKey(_ facility: ExploreFacilityPin) -> String {
        facility.item.identifier?.rawValue ?? ""
    }

    private func isFavoriteFacility(_ facility: ExploreFacilityPin) -> Bool {
        facilityFavorites.split(separator: "\n").contains { String($0) == favoriteFacilityKey(facility) }
    }

    private func toggleFavoriteFacility(_ facility: ExploreFacilityPin) {
        var values = Set(facilityFavorites.split(separator: "\n").map(String.init))
        let key = favoriteFacilityKey(facility)
        guard !key.isEmpty else { return }
        if values.contains(key) { values.remove(key) } else { values.insert(key) }
        facilityFavorites = values.sorted().joined(separator: "\n")
    }

    @MainActor
    private func refreshFacilityPins(in region: MKCoordinateRegion) async {
        guard facilitySearchKey != "inactive" else { return }
        let categories = facilityCategories
        if let cached = facilityCachedRegion, let date = facilityCachedAt,
           facilityCachedCategories == categories, Date().timeIntervalSince(date) < 180,
           ExploreFacilityPin.covers(cached, region) { return }
        let generation = UUID()
        facilitySearchGeneration = generation
        let searchRegion = MKCoordinateRegion(center: region.center, span: MKCoordinateSpan(
            latitudeDelta: region.span.latitudeDelta * 1.35,
            longitudeDelta: region.span.longitudeDelta * 1.35))
        var found: [ExploreFacilityPin] = []
        for category in ExploreFacilityCategory.allCases where enabledFacilityCategories.contains(category) {
            guard !Task.isCancelled, generation == facilitySearchGeneration, facilitySearchKey != "inactive" else { return }
            found += await ExploreFacilityPin.search(category, region: searchRegion)
        }
        guard !Task.isCancelled, generation == facilitySearchGeneration, facilityCategories == categories,
              facilitySearchKey != "inactive" else { return }
        let center = MKMapPoint(region.center)
        var seen = Set<String>()
        facilityPins = Array(found.sorted {
            MKMapPoint($0.item.placemark.coordinate).distance(to: center) <
                MKMapPoint($1.item.placemark.coordinate).distance(to: center)
        }.filter { seen.insert($0.id).inserted }.prefix(48))
        facilityCachedRegion = searchRegion
        facilityCachedCategories = categories
        facilityCachedAt = Date()
    }

    private func centerOnUser() {
        guard let location =
                locationStore.location
        else {
            return
        }

        let coordinate = location.coordinate
        activeSearchCenter = location
        // Initial recenter starts a single automatic viewport search. Later
        // taps on recenter require manual search if the viewport changed.
        suppressNextSearchPrompt = !hasRequestedInitialVisibleSearch
        hasCenteredOnUser = true

        withAnimation(
            .easeInOut(duration: 0.35)
        ) {
            mapPosition = .region(
                MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(
                        latitudeDelta: 0.12,
                        longitudeDelta: 0.12
                    )
                )
            )
        }
    }
}


private enum ExploreEquipmentStatus: String, Codable, CaseIterable, Identifiable {
    case available, unavailable, unknown
    var id: String { rawValue }
    var title: String {
        switch self {
        case .available: ATHLTHLocalization.choose(english: "Yes", norwegian: "Ja")
        case .unavailable: ATHLTHLocalization.choose(english: "No", norwegian: "Nei")
        case .unknown: ATHLTHLocalization.choose(english: "Unknown", norwegian: "Ukjent")
        }
    }
}

private struct ExploreAccountPreferences: Codable, Equatable {
    var filter: AroundYouFilter = .all
    var showOwnedRoutesOnly: Bool = false
    var routeLengthFilter: ExploreRouteLengthFilter = .any
    var routeSort: ExploreRouteSort = .nearest
    var mapLayer: ExploreMapLayer = .standard
    var surfaceFilter: String = "any"
    var shapeFilter: String = "any"
    var visibilityFilter: String = "any"
    var climbFilter: String = "any"
    var durationFilter: String = "any"
    var historyFilter: String = "any"
    var customMinimum: Double = 0.0
    var customMaximum: Double = 100.0
    var showFacilityPins: Bool = true
    var facilityCategories: String = "gym,sport,track,outdoor,swimming,cycling"
    var facilityFavorites: String = ""
    var facilityFavoritesOnly: Bool = false
    var equipmentByPlace: [String: [String: ExploreEquipmentStatus]] = [:]
}

private struct ExploreAccountCache: Codable, Equatable {
    var preferences: ExploreAccountPreferences
    var editedAt: Date
    var pending: Bool
}

private struct ExploreAccountRemote: Decodable {
    let preferences: ExploreAccountPreferences
    let edited_at: Date
}

private struct ExploreAccountWrite: Encodable {
    let user_id: UUID
    let preferences: ExploreAccountPreferences
    let edited_at: Date
}

private enum ExploreFacilityCategory: String, CaseIterable, Identifiable {
    case gym, sport, track, outdoor, swimming, cycling
    var id: String { rawValue }
    var title: String {
        switch self {
        case .gym: ATHLTHLocalization.choose(english: "Gym", norwegian: "Treningssenter")
        case .sport: ATHLTHLocalization.choose(english: "Sports facility", norwegian: "Idrettsanlegg")
        case .track: ATHLTHLocalization.choose(english: "Running track", norwegian: "Friidrettsbane")
        case .outdoor: ATHLTHLocalization.choose(english: "Outdoor gym", norwegian: "Utendørs treningspark")
        case .swimming: ATHLTHLocalization.choose(english: "Swimming pool", norwegian: "Svømmehall")
        case .cycling: ATHLTHLocalization.choose(english: "Cycling facility", norwegian: "Sykkelanlegg")
        }
    }
    /// Fixed Apple Maps query and picker value, independent of the app language.
    var searchQuery: String {
        switch self {
        case .gym: "Treningssenter"
        case .sport: "Idrettsanlegg"
        case .track: "Friidrettsbane"
        case .outdoor: "Utendørs treningspark"
        case .swimming: "Svømmehall"
        case .cycling: "Sykkelanlegg"
        }
    }
    var symbol: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .sport: "sportscourt.fill"
        case .track: "figure.run"
        case .outdoor: "figure.strengthtraining.traditional"
        case .swimming: "figure.pool.swim"
        case .cycling: "bicycle"
        }
    }
    static var defaultSelection: String { selectionString(Set(allCases)) }
    static func selectionString(_ categories: Set<Self>) -> String {
        allCases.filter { categories.contains($0) }.map(\.rawValue).joined(separator: ",")
    }
}

// The conditions panel loads only after an explicit request. Route samples
// are approximate, never uploaded automatically during map rendering.
enum ExploreRouteConditionsPolicy {
    static func samples(_ route: TrainingRoute) -> [CLLocationCoordinate2D] {
        let points = route.coordinates.sorted { $0.sequence < $1.sequence }
            .map(\.coordinate).filter { CLLocationCoordinate2DIsValid($0) }
        guard let first = points.first, let last = points.last else { return [] }
        if points.count == 1 { return [first] }
        var cumulative: [Double] = [0]
        for (a, b) in zip(points, points.dropFirst()) {
            cumulative.append((cumulative.last ?? 0) + MKMapPoint(a).distance(to: MKMapPoint(b)))
        }
        guard let distance = cumulative.last, distance.isFinite, distance > 0 else { return [first] }
        let midpoint = cumulative.firstIndex { $0 >= distance / 2 } ?? points.count / 2
        return [first, points[midpoint], last]
    }

    static func distance(_ coordinate: CLLocationCoordinate2D, to route: TrainingRoute) -> Double? {
        let points = route.coordinates.sorted { $0.sequence < $1.sequence }
            .map(\.coordinate).filter { CLLocationCoordinate2DIsValid($0) }
        guard points.count >= 2, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        let p = MKMapPoint(coordinate)
        var best = Double.infinity
        for (a, b) in zip(points, points.dropFirst()) {
            let x = MKMapPoint(a), y = MKMapPoint(b)
            let dx = y.x - x.x, dy = y.y - x.y
            let denominator = dx * dx + dy * dy
            let t = denominator > 0 ? max(0, min(1, ((p.x - x.x) * dx + (p.y - x.y) * dy) / denominator)) : 0
            let closest = MKMapPoint(x: x.x + t * dx, y: x.y + t * dy)
            best = min(best, p.distance(to: closest))
        }
        return best.isFinite ? best : nil
    }
}

private struct ExploreRouteWeather: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double?
        let wind_speed_10m: Double?
        let precipitation: Double?
        let is_day: Int?
    }
    struct Daily: Decodable {
        let sunset: [Double?]?
    }
    let current: Current?
    let daily: Daily?
    let timezone: String?
}

@MainActor
private struct ExploreRouteConditionsView: View {
    @Environment(\.dismiss) private var dismiss
    let route: TrainingRoute
    let allowNetwork: Bool
    @State private var weather: [ExploreRouteWeather] = []
    @State private var places: [Place] = []
    @State private var weatherError = false
    @State private var placesError = false
    @State private var weatherRequest = 0
    @State private var placeRequest = 0
    @State private var weatherLoading = false
    @State private var placesLoading = false

    private struct Place: Identifiable {
        let item: MKMapItem
        let distance: Double
        let category: String
        var id: String {
            let p = item.placemark.coordinate
            return "\(item.name ?? "")|\(p.latitude)|\(p.longitude)"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(route.title).font(.headline)
                    Text("Hent informasjon ved behov. Vær bruker omtrentlige rutepunkter hos Open-Meteo. Stedssøk bruker rutens områder i Apple Kart.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Vær og dagslys") {
                    Button(weatherLoading ? ATHLTHLocalization.choose(english: "Loading weather…", norwegian: "Henter vær…") : ATHLTHLocalization.choose(english: "Get weather along the route", norwegian: "Hent vær langs ruten")) {
                        weatherRequest += 1
                    }.disabled(!allowNetwork || weatherLoading)
                    if weatherLoading { ProgressView() }
                    if weatherError { Text("Vær kunne ikke hentes. Prøv igjen.").foregroundStyle(.secondary) }
                    ForEach(Array(weather.enumerated()), id: \.offset) { entry in
                        weatherRow(entry.element, index: entry.offset)
                    }
                    if !weather.isEmpty {
                        Text("Open-Meteo · Modellberegnet vær ved utvalgte punkter nå, ikke en prognose for hele økten. Solnedgang er ikke en garanti for lysforhold langs terrenget.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Section("Fasiliteter nær ruten") {
                    Button(placesLoading ? ATHLTHLocalization.choose(english: "Searching…", norwegian: "Søker…") : ATHLTHLocalization.choose(english: "Find water, toilets and gyms", norwegian: "Finn vann, toaletter og trening")) {
                        placeRequest += 1
                    }.disabled(!allowNetwork || placesLoading)
                    if placesLoading { ProgressView() }
                    if placesError { Text("Stedssøket var helt eller delvis utilgjengelig.").foregroundStyle(.secondary) }
                    if placeRequest > 0 && !placesLoading && places.isEmpty && !placesError {
                        Text("Ingen treff ved de undersøkte rutepunktene.").foregroundStyle(.secondary)
                    }
                    ForEach(places) { place in
                        Button { place.item.openInMaps() } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(place.item.name ?? categoryTitle(place.category)).font(.subheadline.weight(.semibold))
                                Text(ATHLTHLocalization.choose(english: "\(categoryTitle(place.category)) · approx. \(Int(place.distance.rounded())) m from the route as the crow flies", norwegian: "\(place.category) · ca. \(Int(place.distance.rounded())) m fra ruten i luftlinje"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.buttonStyle(.plain)
                    }
                    Text("Utvalgte områder nær ruten, ikke fullstendig dekning. Tilgang, åpningstid og drikkevannskvalitet er ikke bekreftet.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Forhold langs ruten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("Lukk") { dismiss() }
            } }
            .task(id: weatherRequest) { if weatherRequest > 0 { await loadWeather() } }
            .task(id: placeRequest) { if placeRequest > 0 { await loadPlaces() } }
        }
    }

    private func weatherRow(_ value: ExploreRouteWeather, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(weather.count == 1 ? ATHLTHLocalization.choose(english: "Route area", norwegian: "Ruteområdet") : index == 0 ? "Start" : index == weather.count - 1 ? ATHLTHLocalization.choose(english: "Finish", norwegian: "Mål") : ATHLTHLocalization.choose(english: "Halfway", norwegian: "Midtveis"))
                .font(.subheadline.weight(.semibold))
            if let current = value.current {
                HStack(spacing: 14) {
                    if let temperature = current.temperature_2m {
                        Label(String(format: "%.0f °C", temperature), systemImage: "thermometer")
                    }
                    if let wind = current.wind_speed_10m {
                        Label(String(format: "%.1f m/s", wind), systemImage: "wind")
                    }
                    if let precipitation = current.precipitation {
                        Label(String(format: "%.1f mm", precipitation), systemImage: "drop")
                    }
                }.font(.caption)
                if let isDay = current.is_day {
                    Text(isDay == 1 ? ATHLTHLocalization.choose(english: "Daylight now", norwegian: "Dagslys nå") : ATHLTHLocalization.choose(english: "Dark now", norwegian: "Mørkt nå")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let values = value.daily?.sunset, let sunset = values.first ?? nil, sunset.isFinite, sunset > 0 {
                let date = Date(timeIntervalSince1970: sunset)
                let zone = value.timezone.flatMap { TimeZone(identifier: $0) }
                let formatter = DateFormatter()
                let _ = configure(formatter, zone: zone)
                Text(ATHLTHLocalization.choose(english: "Sunset: ", norwegian: "Solnedgang: ") + formatter.string(from: date)).font(.caption)
                if date > Date(), value.current?.is_day == 1 {
                    Text("Ca. \(max(0, Int(date.timeIntervalSinceNow / 60))) min til solnedgang")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Solnedgang ikke tilgjengelig").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func configure(_ formatter: DateFormatter, zone: TimeZone?) {
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        formatter.timeZone = zone ?? .current
    }

    private func loadWeather() async {
        guard allowNetwork else { return }
        let points = ExploreRouteConditionsPolicy.samples(route)
        guard !points.isEmpty else { weatherError = true; return }
        weatherLoading = true
        weatherError = false
        weather = []
        defer { if !Task.isCancelled { weatherLoading = false } }
        // Round to roughly a kilometre: no exact private start/end coordinates.
        let locale = Locale(identifier: "en_US_POSIX")
        func coordinates(_ values: [Double]) -> String {
            values.map { String(format: "%.2f", locale: locale, $0) }.joined(separator: ",")
        }
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        url?.queryItems = [
            URLQueryItem(name: "latitude", value: coordinates(points.map(\.latitude))),
            URLQueryItem(name: "longitude", value: coordinates(points.map(\.longitude))),
            URLQueryItem(name: "current", value: "temperature_2m,wind_speed_10m,precipitation,is_day"),
            URLQueryItem(name: "daily", value: "sunset"),
            URLQueryItem(name: "wind_speed_unit", value: "ms"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_days", value: "1")
        ]
        guard let endpoint = url?.url else { weatherError = true; return }
        do {
            var request = URLRequest(url: endpoint)
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled else { return }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                weatherError = true; return
            }
            let decoder = JSONDecoder()
            if let values = try? decoder.decode([ExploreRouteWeather].self, from: data) {
                weather = values
            } else {
                weather = [try decoder.decode(ExploreRouteWeather.self, from: data)]
            }
            weatherError = weather.isEmpty
        } catch {
            guard !Task.isCancelled else { return }
            weatherError = true
        }
    }

    private func categoryTitle(_ category: String) -> String {
        switch category {
        case "Drikkevann": ATHLTHLocalization.choose(english: "Drinking water", norwegian: category)
        case "Offentlig toalett": ATHLTHLocalization.choose(english: "Public toilet", norwegian: category)
        case "Treningssenter": ATHLTHLocalization.choose(english: "Gym", norwegian: category)
        default: category
        }
    }

    private func loadPlaces() async {
        guard allowNetwork else { return }
        placesLoading = true
        placesError = false
        places = []
        defer { if !Task.isCancelled { placesLoading = false } }
        let samples = ExploreRouteConditionsPolicy.samples(route)
        var seen = Set<String>()
        var found: [Place] = []
        for point in samples {
            for category in ["Drikkevann", "Offentlig toalett", "Treningssenter"] {
                guard !Task.isCancelled else { return }
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = category
                request.resultTypes = .pointOfInterest
                request.region = MKCoordinateRegion(center: point,
                    latitudinalMeters: 1400, longitudinalMeters: 1400)
                do {
                    let response = try await MKLocalSearch(request: request).start()
                    guard !Task.isCancelled else { return }
                    for item in response.mapItems.prefix(8) {
                        guard let distance = ExploreRouteConditionsPolicy.distance(item.placemark.coordinate, to: route),
                              distance <= 500 else { continue }
                        let place = Place(item: item, distance: distance, category: category)
                        if seen.insert(place.id).inserted { found.append(place) }
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    placesError = true
                }
            }
        }
        places = Array(found.sorted { $0.distance < $1.distance }.prefix(20))
    }
}

struct ExploreRouteGradeSegment: Identifiable {
    let id: Int
    let points: [CLLocationCoordinate2D]
    let gradient: Double
    var color: Color {
        if gradient >= 6 { return .red }
        if gradient >= 2 { return .orange }
        if gradient <= -2 { return .blue }
        return ATHLTHTheme.premiumGold
    }
}

enum ExploreRouteMapStylePolicy {
    struct Surface {
        let name: String
        let percent: Int
        var color: Color {
            let value = name.lowercased()
            if value.contains("asphalt") || value.contains("asfalt") || value.contains("paved") { return .gray }
            if value.contains("gravel") || value.contains("grus") { return .orange }
            if value.contains("trail") || value.contains("sti") || value.contains("dirt") { return .brown }
            return ATHLTHTheme.premiumGold
        }
    }

    static func dominantSurface(_ route: TrainingRoute) -> Surface? {
        let surfaces = ATHLTHRouteDetailsPolicy.cleanedSurfaces(route.surfacePercentages ?? [:])
        guard let top = surfaces.sorted(by: {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }).first, top.value > 50 else { return nil }
        return Surface(name: top.key, percent: top.value)
    }

    static func gradeSegments(_ route: TrainingRoute, reversed: Bool) -> [ExploreRouteGradeSegment] {
        let sorted = route.coordinates.sorted { $0.sequence < $1.sequence }
        let points = reversed ? Array(sorted.reversed()) : sorted
        guard points.count >= 2 else { return [] }
        let strideSize = max(1, Int(ceil(Double(points.count - 1) / 48)))
        var result: [ExploreRouteGradeSegment] = []
        var start = 0
        while start < points.count - 1 {
            let end = min(points.count - 1, start + strideSize)
            let section = Array(points[start...end])
            if let first = section.first?.altitude, let last = section.last?.altitude,
               first.isFinite, last.isFinite,
               section.allSatisfy({ $0.altitude?.isFinite == true && CLLocationCoordinate2DIsValid($0.coordinate) }) {
                var distance: Double = 0
                for (a, b) in zip(section, section.dropFirst()) {
                    distance += MKMapPoint(a.coordinate).distance(to: MKMapPoint(b.coordinate))
                }
                if distance >= 10, distance.isFinite {
                    let gradient = (last - first) / distance * 100
                    if gradient.isFinite {
                        result.append(ExploreRouteGradeSegment(id: start,
                            points: ATHLTHExploreRoutePolicy.quickDisplayPoints(section.map(\.coordinate), maximum: 32),
                            gradient: gradient))
                    }
                }
            }
            start = end
        }
        return result
    }
}

/// One lightweight action surface, separate from MapKit's camera controls.
/// Uses the existing discovery/list/editor destinations instead of creating
/// another route library or initiating additional searches.
private struct ExploreBottomActionDock: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let hasSavedRoutes: Bool
    let onDiscover: () -> Void
    let onRecommendations: () -> Void
    let onManualRoute: () -> Void
    let onCoachRoute: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                discoverButton
                secondaryActions
            }
            VStack(spacing: 4) {
                discoverButton
                secondaryActions
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(3)
        .background(ATHLTHTheme.card.opacity(0.97), in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .strokeBorder(.white.opacity(0.85), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        // Keep the dock's identifier on its own accessibility container.
        // Without this boundary SwiftUI can expose the parent identifier on
        // its buttons instead of their individual identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("athlth-explore-bottom-actions")
    }

    private var discoverButton: some View {
        Button(action: onDiscover) {
            Label(
                ATHLTHLocalization.choose(english: "Discover a route", norwegian: "Oppdag rute"),
                systemImage: "sparkles"
            )
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(.white)
            .background(ATHLTHTheme.accentDeep, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-explore-discover-route")
    }

    private var secondaryActions: some View {
        HStack(spacing: 2) {
            Button(action: onRecommendations) {
                actionIcon("list.bullet", title: ATHLTHLocalization.choose(english: "For you", norwegian: "For deg"))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-explore-for-you")

            Menu {
                Button(action: onManualRoute) {
                    Label(ATHLTHLocalization.choose(english: "Create route manually", norwegian: "Lag egen rute"),
                          systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                Button(action: onCoachRoute) {
                    Label(ATHLTHLocalization.choose(english: "Create with ATHLTH Coach", norwegian: "Lag rute med ATHLTH Coach"),
                          systemImage: "sparkles")
                }
            } label: {
                actionIcon("plus", title: ATHLTHLocalization.choose(english: "Create", norwegian: "Lag rute"))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-explore-create-route")

            NavigationLink {
                SavedRoutesView()
            } label: {
                actionIcon("bookmark", title: ATHLTHLocalization.choose(english: "My routes", norwegian: "Mine ruter"))
                    .overlay(alignment: .topTrailing) {
                        if hasSavedRoutes {
                            Circle()
                                .fill(ATHLTHTheme.premiumGold)
                                .frame(width: 6, height: 6)
                                .padding(5)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-explore-saved-routes")
        }
    }

    private func actionIcon(_ symbol: String, title: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .accessibilityHidden(true)
            if !dynamicTypeSize.isAccessibilitySize {
                Text(title)
                    .font(.caption2.weight(.medium))
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .foregroundStyle(ATHLTHTheme.primaryText)
        .padding(.horizontal, 4)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

private struct ExploreMapToolIcon: View {
    let symbol: String
    let active: Bool
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(active ? ATHLTHTheme.premiumGold : ATHLTHTheme.accentDeep)
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.72), lineWidth: 1) }
    }
}

@MainActor
private struct ExploreMapSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let routes: [TrainingRoute]
    let region: MKCoordinateRegion?
    let allowNetwork: Bool
    let onRoute: (TrainingRoute) -> Void
    let onPlace: (MKMapItem) -> Void
    @State private var query = ""
    @State private var placeQuery = ""
    @State private var searchingPlaces = false
    @State private var places: [MKMapItem] = []
    @State private var searching = false
    @State private var searchFailed = false
    @State private var comparisonIDs: Set<UUID> = []

    private var matches: [TrainingRoute] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Array(routes.filter { term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) }.prefix(40))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(ATHLTHLocalization.choose(english: "Search type", norwegian: "Søketype"), selection: $searchingPlaces) {
                        Text(ATHLTHLocalization.choose(english: "Routes", norwegian: "Ruter")).tag(false)
                        Text(ATHLTHLocalization.choose(english: "Places", norwegian: "Steder")).tag(true)
                    }.pickerStyle(.segmented)
                }
                if !comparisonIDs.isEmpty && !searchingPlaces {
                    Section(ATHLTHLocalization.choose(english: "Compare routes", norwegian: "Sammenlign ruter")) {
                        ForEach(routes.filter { comparisonIDs.contains($0.id) }, id: \.id) { route in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(route.title).font(.headline)
                                Text("\(route.distanceKilometers, specifier: "%.1f") km")
                                if let elevation = route.elevationGainMeters {
                                    Text("\(Int(elevation.rounded())) hm")
                                }
                                Text(ATHLTHRouteDetailsPolicy.shape(route).label)
                                    .foregroundStyle(.secondary)
                                if let surface = ATHLTHRouteDetailsPolicy.compactSurfaceLabel(route.surfacePercentages ?? [:]) {
                                    Text(surface).foregroundStyle(.secondary)
                                }
                                if let estimates = ATHLTHExploreRouteMapPolicy.estimatedTimes(
                                    distanceKilometers: route.distanceKilometers, publicWalkSeconds: nil, publicRunSeconds: nil) {
                                    Text(ATHLTHLocalization.choose(english: "Estimated", norwegian: "Estimert") +
                                         " · " + ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå") +
                                         " " + String(Int((estimates.walk / 60).rounded())) + " min · " +
                                         ATHLTHLocalization.choose(english: "Run", norwegian: "Løp") +
                                         " " + String(Int((estimates.run / 60).rounded())) + " min")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .font(.subheadline)
                        }
                        Button(ATHLTHLocalization.choose(english: "Clear comparison", norwegian: "Nullstill sammenligning")) {
                            comparisonIDs.removeAll()
                        }
                    }
                }
                if !searchingPlaces {
                Section(ATHLTHLocalization.choose(english: "Loaded routes", norwegian: "Tilgjengelige ruter")) {
                    if matches.isEmpty {
                        Text(ATHLTHLocalization.choose(english: "No matching loaded routes", norwegian: "Ingen treff blant innlastede ruter"))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(matches, id: \.id) { route in
                        HStack {
                            Button {
                                onRoute(route)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(route.title).font(.subheadline.weight(.semibold))
                                    Text("\(route.distanceKilometers, specifier: "%.1f") km").font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain)
                            Button {
                                if comparisonIDs.contains(route.id) { comparisonIDs.remove(route.id) }
                                else if comparisonIDs.count < 2 { comparisonIDs.insert(route.id) }
                            } label: {
                                Image(systemName: comparisonIDs.contains(route.id) ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundStyle(ATHLTHTheme.accentDeep)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.borderless)
                            .disabled(comparisonIDs.count == 2 && !comparisonIDs.contains(route.id))
                            .accessibilityLabel(ATHLTHLocalization.choose(english: "Compare route", norwegian: "Sammenlign rute") + " " + route.title)
                        }
                    }
                }
                } else {
                Section(ATHLTHLocalization.choose(english: "Places and addresses", norwegian: "Steder og adresser")) {
                    if searching { ProgressView() }
                    else if searchFailed { Text(ATHLTHLocalization.choose(english: "Search unavailable. Try again.", norwegian: "Søket er utilgjengelig. Prøv igjen.")) }
                    else if !allowNetwork { Text(ATHLTHLocalization.choose(english: "Place search is unavailable in preview", norwegian: "Stedssøk er utilgjengelig i forhåndsvisning")).foregroundStyle(.secondary) }
                    else if placeQuery.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 { Text(ATHLTHLocalization.choose(english: "Enter at least three characters", norwegian: "Skriv minst tre tegn")).foregroundStyle(.secondary) }
                    else if places.isEmpty { Text(ATHLTHLocalization.choose(english: "No places found", norwegian: "Ingen steder funnet")).foregroundStyle(.secondary) }
                    ForEach(Array(places.enumerated()), id: \.offset) { entry in
                        Button {
                            onPlace(entry.element)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.element.name ?? ATHLTHLocalization.choose(english: "Place", norwegian: "Sted"))
                                if let address = entry.element.placemark.title {
                                    Text(address).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                }
            }
            .searchable(text: searchingPlaces ? $placeQuery : $query, prompt: searchingPlaces
                ? ATHLTHLocalization.choose(english: "Place or address", norwegian: "Sted eller adresse")
                : ATHLTHLocalization.choose(english: "Route name", norwegian: "Rutenavn"))
            .navigationTitle(ATHLTHLocalization.choose(english: "Explore", norwegian: "Utforsk"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { dismiss() }
                    .accessibilityIdentifier("athlth-explore-search-close")
            } }
            .task(id: "\(searchingPlaces)|\(placeQuery)") {
                places = []
                searchFailed = false
                searching = false
                let term = placeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                // Private route titles stay on device. Only the explicitly
                // selected place-search mode sends the entered text to MapKit.
                guard searchingPlaces, allowNetwork, term.count >= 3 else { return }
                searching = true
                do {
                    try await Task.sleep(for: .milliseconds(450))
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = term
                    if let region { request.region = region }
                    request.resultTypes = [.address, .pointOfInterest]
                    let result = try await MKLocalSearch(request: request).start()
                    guard !Task.isCancelled else { return }
                    places = Array(result.mapItems.prefix(15))
                    searching = false
                } catch {
                    guard !Task.isCancelled else { return }
                    searching = false
                    searchFailed = true
                }
            }
        }
    }
}

private enum ExploreRoutePreviewLevel: Int, CaseIterable, Identifiable {
    case compact, standard, expanded
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .compact: ATHLTHLocalization.choose(english: "Compact", norwegian: "Kompakt")
        case .standard: ATHLTHLocalization.choose(english: "Standard", norwegian: "Standard")
        case .expanded: ATHLTHLocalization.choose(english: "Expanded", norwegian: "Utvidet")
        }
    }
}

private struct ExploreRoutePreviewSizeControl: View {
    @Binding var level: ExploreRoutePreviewLevel
    var body: some View {
        Button {
            change(by: level == .expanded ? -2 : 1)
        } label: {
            Image(systemName: level == .expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .frame(width: 30, height: 30)
                .background(Color.primary.opacity(0.055), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .gesture(DragGesture(minimumDistance: 14).onEnded { value in
            guard abs(value.translation.height) > abs(value.translation.width) else { return }
            change(by: value.translation.height < 0 ? 1 : -1)
        })
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { change(by: level == .expanded ? -2 : 1) }
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Route card size", norwegian: "Størrelse på rutekort"))
        .accessibilityValue(level.title)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(by: 1)
            case .decrement: change(by: -1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("athlth-explore-route-preview-size")
    }

    private func change(by delta: Int) {
        let next = max(0, min(2, level.rawValue + delta))
        withAnimation(.easeInOut(duration: 0.22)) {
            level = ExploreRoutePreviewLevel(rawValue: next) ?? .standard
        }
    }
}

private extension ATHLTHExploreRouteMapPolicy.BrowseKind {
    var browseColor: Color {
        switch self {
        case .owned: Color(red: 0.60, green: 0.39, blue: 0.13)
        case .saved: Color(red: 0.12, green: 0.20, blue: 0.29)
        case .community: Color(red: 0.31, green: 0.42, blue: 0.55)
        case .publicTrail: Color(red: 0.24, green: 0.43, blue: 0.38)
        }
    }

    var browseLineWidth: CGFloat {
        switch self {
        case .owned: 3.8
        case .saved: 3.4
        case .community: 2.6
        case .publicTrail: 2.2
        }
    }

    var browseSymbol: String {
        switch self {
        case .owned: "person.fill"
        case .saved: "bookmark.fill"
        case .community: "figure.run"
        case .publicTrail: "figure.hiking"
        }
    }

    var browseTitle: String {
        switch self {
        case .owned: ATHLTHLocalization.choose(english: "Your route", norwegian: "Din rute")
        case .saved: ATHLTHLocalization.choose(english: "Saved route", norwegian: "Lagret rute")
        case .community: ATHLTHLocalization.choose(english: "Community route", norwegian: "Fellesskapsrute")
        case .publicTrail: ATHLTHLocalization.choose(english: "Public trail", norwegian: "Offentlig turrute")
        }
    }
}

private struct ExploreRouteBrowseMarker: View {
    let kind: ATHLTHExploreRouteMapPolicy.BrowseKind
    let title: String
    let showsLabel: Bool
    let satellite: Bool

    private var emphasized: Bool { kind == .owned || kind == .saved }

    var body: some View {
        VStack(spacing: 2) {
            Color.clear.frame(width: 1, height: 16)
            Image(systemName: kind.browseSymbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(emphasized ? Color.white : kind.browseColor)
                .frame(width: 22, height: 22)
                .background(emphasized ? kind.browseColor : Color.white.opacity(0.96), in: Circle())
                .overlay { Circle().stroke(emphasized ? Color.white : kind.browseColor.opacity(0.72), lineWidth: 1) }
                .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
            if showsLabel {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(satellite ? Color.white : Color.black.opacity(0.82))
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: 134)
                    .frame(height: 16)
                    .background(satellite ? Color.black.opacity(0.65) : Color.white.opacity(0.88), in: Capsule())
            } else {
                Color.clear.frame(width: 1, height: 16)
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
    }
}

private struct ExploreFacilityMapSymbol: View {
    let name: String
    let symbol: String
    let showsLabel: Bool
    let isFavorite: Bool
    let satellite: Bool

    var body: some View {
        VStack(spacing: 1) {
            Text(name)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(satellite ? Color.white : Color.black.opacity(0.82))
                .lineLimit(1)
                .padding(.horizontal, 3)
                .frame(maxWidth: 94)
                .frame(width: showsLabel ? nil : 1, height: 11)
                .clipped()
                .shadow(color: satellite ? .black : .white, radius: 1, x: 0, y: 0)
                .opacity(showsLabel ? 1 : 0)
                .animation(.easeInOut(duration: 0.16), value: showsLabel)
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isFavorite ? ATHLTHTheme.accentDeep : Color.black.opacity(0.82))
                .frame(width: 17, height: 17)
                .background(Color.white, in: Circle())
                .overlay { Circle().stroke(isFavorite ? ATHLTHTheme.premiumGold : Color.black.opacity(0.12), lineWidth: isFavorite ? 1.2 : 0.5) }
            Color.clear.frame(width: 1, height: 11)
        }
        .frame(minWidth: 32, minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct ExploreFacilityPin: Identifiable {
    let item: MKMapItem
    let category: ExploreFacilityCategory
    var name: String { item.name ?? category.title }
    var symbol: String { category.symbol }
    var id: String {
        let point = item.placemark.coordinate
        return name.lowercased().replacingOccurrences(of: "\n", with: " ") + String(format: "|%.4f|%.4f", point.latitude, point.longitude)
    }

    static func shouldShow(in region: MKCoordinateRegion) -> Bool {
        region.span.latitudeDelta > 0 && region.span.longitudeDelta > 0 &&
            region.span.latitudeDelta <= 0.065 && region.span.longitudeDelta <= 0.15
    }

    static func contains(_ point: CLLocationCoordinate2D, in region: MKCoordinateRegion) -> Bool {
        CLLocationCoordinate2DIsValid(point) &&
            abs(point.latitude - region.center.latitude) <= region.span.latitudeDelta / 2 &&
            abs(point.longitude - region.center.longitude) <= region.span.longitudeDelta / 2
    }

    static func covers(_ outer: MKCoordinateRegion, _ inner: MKCoordinateRegion) -> Bool {
        abs(outer.center.latitude - inner.center.latitude) + inner.span.latitudeDelta / 2 <= outer.span.latitudeDelta / 2 &&
            abs(outer.center.longitude - inner.center.longitude) + inner.span.longitudeDelta / 2 <= outer.span.longitudeDelta / 2
    }

    @MainActor
    static func search(_ category: ExploreFacilityCategory, region: MKCoordinateRegion) async -> [Self] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = category.searchQuery
        request.region = region
        request.resultTypes = .pointOfInterest
        guard let response = try? await MKLocalSearch(request: request).start(), !Task.isCancelled else { return [] }
        return Array(response.mapItems.filter { contains($0.placemark.coordinate, in: region) }.prefix(16))
            .map { Self(item: $0, category: category) }
    }
}

private struct ExploreFacilityDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var workoutPlaces: WorkoutPlaceCheckInStore
    let facility: ExploreFacilityPin
    let location: CLLocation?
    @State var isFavorite: Bool
    let toggleFavorite: () -> Void
    @Binding var equipment: [String: ExploreEquipmentStatus]
    @State private var showEquipment = false


    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ExploreFacilityBrandIcon(facility: facility)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(facility.name).font(.title2.weight(.semibold))
                        Text(facility.category.title).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button {
                        toggleFavorite()
                        isFavorite.toggle()
                    } label: {
                        Image(systemName: isFavorite ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 44, height: 44)
                    }.buttonStyle(.plain)
                    .accessibilityLabel(isFavorite ? ATHLTHLocalization.choose(english: "Remove favorite", norwegian: "Fjern favoritt") : ATHLTHLocalization.choose(english: "Save favorite", norwegian: "Lagre favoritt"))
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").frame(width: 36, height: 36)
                    }.buttonStyle(.plain).accessibilityLabel("Lukk")
                }
                Divider()
                Menu {
                    Button {
                        facility.item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                    } label: {
                        Label("Veibeskrivelse", systemImage: "location.fill")
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.and.ellipse")
                        Text(facility.item.placemark.title ?? facility.name)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Vis veibeskrivelse")
                .accessibilityIdentifier("athlth-explore-facility-address")
                if let location {
                    let coordinate = facility.item.placemark.coordinate
                    let meters = location.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
                    Label(meters < 1000 ? ATHLTHLocalization.choose(english: "\(Int(meters.rounded())) m away", norwegian: "\(Int(meters.rounded())) m unna") : String(format: ATHLTHLocalization.choose(english: "%.1f km away", norwegian: "%.1f km unna"), meters / 1000), systemImage: "location")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ExploreFacilityOpeningHoursView(facility: facility)
                if let placeID = facility.item.identifier?.rawValue {
                    let count = workoutPlaces.visitCount(placeID: placeID)
                    Label("\(count) økter registrert med dette stedet", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline)
                    Text("Privat økthistorikk. Registrert sted er ikke bekreftet fysisk oppmøte.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if let url = facility.item.url {
                    Link(destination: url) { Label("Nettside", systemImage: "globe") }
                }
                if let phone = facility.item.phoneNumber,
                   let url = URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }) {
                    Link(destination: url) { Label(phone, systemImage: "phone") }
                }
                if let placeID = facility.item.identifier?.rawValue {
                    Button {
                        showEquipment = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "dumbbell")
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Treningsutstyr").font(.subheadline.weight(.medium))
                                Text("Se utstyr og bidra med endringer")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showEquipment) {
                        ExploreCommunityEquipmentView(placeID: placeID, placeName: facility.name, personalEquipment: $equipment)
                            .presentationDetents([.large])
                            .presentationDragIndicator(.visible)
                    }
                }
            }
            .padding(20)
            .padding(.top, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task { await workoutPlaces.refresh() }
    }
}

/// Only accepts simple, explicit schedules. Unsupported rules (including
/// seasonal and overnight rules except midnight closing) fall back to Apple Maps.
struct ExploreWeeklyOpeningHours: Equatable, Codable {
    struct Interval: Equatable, Codable {
        let start: Int
        let end: Int
        var title: String {
            func time(_ minutes: Int) -> String {
                String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
            }
            return start == 0 && end == 1440 ? ATHLTHLocalization.choose(english: "Open 24 hours", norwegian: "Døgnåpent") : "\(time(start))–\(time(end))"
        }
    }
    // Monday = 0, Sunday = 6; holiday hours are separate.
    let days: [Int: [Interval]]
    let holidays: [Interval]?

    static func parse(_ raw: String) -> Self? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value == "24/7" {
            let all = [Interval(start: 0, end: 1440)]
            return Self(days: Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, all) }), holidays: all)
        }
        let names = ["Mo","Tu","We","Th","Fr","Sa","Su"]
        var days: [Int: [Interval]] = [:]
        var holidays: [Interval]?
        for rule in value.split(separator: ";", omittingEmptySubsequences: false) {
            let trimmed = rule.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = trimmed.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard parts.count == 2 else { return nil }
            let selector = String(parts[0])
            let hours = String(parts[1]).trimmingCharacters(in: .whitespaces)
            var intervals: [Interval] = []
            if hours != "off" && hours != "closed" {
                for range in hours.split(separator: ",", omittingEmptySubsequences: false) {
                    let times = range.trimmingCharacters(in: .whitespaces).split(separator: "-", omittingEmptySubsequences: false)
                    guard times.count == 2,
                          let a = parseTime(String(times[0])), var b = parseTime(String(times[1])),
                          a < 1440 else { return nil }
                    if b == 0 && a > 0 { b = 1440 }
                    guard b > a, b <= 1440 else { return nil }
                    intervals.append(Interval(start: a, end: b))
                }
                guard !intervals.isEmpty else { return nil }
                intervals.sort { $0.start < $1.start }
                for pair in zip(intervals, intervals.dropFirst()) where pair.0.end > pair.1.start { return nil }
            }
            for token in selector.split(separator: ",", omittingEmptySubsequences: false) {
                if token == "PH" {
                    guard holidays == nil else { return nil }
                    holidays = intervals
                    continue
                }
                let ends = token.split(separator: "-", omittingEmptySubsequences: false)
                guard (1...2).contains(ends.count),
                      let first = names.firstIndex(of: String(ends[0])),
                      let last = names.firstIndex(of: String(ends[ends.count - 1])),
                      first <= last else { return nil }
                for day in first...last {
                    guard days[day] == nil else { return nil }
                    days[day] = intervals
                }
            }
        }
        guard !days.isEmpty else { return nil }
        // Do not infer closure for unspecified weekdays.
        return Self(days: days, holidays: holidays)
    }

    private static func parseTime(_ value: String) -> Int? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0...24).contains(h), (0...59).contains(m), h != 24 || m == 0 else { return nil }
        return h * 60 + m
    }

    static func dayIndex(at date: Date, calendar: Calendar) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    func intervals(at date: Date, calendar: Calendar) -> [Interval]? {
        if Self.isNorwegianHoliday(date, calendar: calendar) { return holidays }
        return days[Self.dayIndex(at: date, calendar: calendar)]
    }

    func isOpen(at date: Date, calendar: Calendar) -> Bool? {
        guard let intervals = intervals(at: date, calendar: calendar) else { return nil }
        let minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return intervals.contains { $0.start <= minutes && minutes < $0.end }
    }

    // Gregorian Easter computation; also suppress ordinary hours on special
    // Norwegian holiday-eve dates unless the source explicitly covers all days.
    static func isNorwegianHoliday(_ date: Date, calendar: Calendar) -> Bool {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let month = c.month, let day = c.day else { return true }
        if [(1,1),(5,1),(5,17),(12,25),(12,26)].contains(where: { $0.0 == month && $0.1 == day }) { return true }
        let a = y % 19, b = y / 100, cc = y % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30, i = cc / 4, k = cc % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let n = h + l - 7 * m + 114
        guard let easter = calendar.date(from: DateComponents(year: y, month: n / 31, day: n % 31 + 1)) else { return true }
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: easter), to: calendar.startOfDay(for: date)).day
        return offset.map { [-3,-2,0,1,39,49,50].contains($0) } ?? true
    }
}

private struct ExploreOpeningHoursRecord: Codable {
    let schedule: ExploreWeeklyOpeningHours
    let source: String
    let sourceURL: URL?
    let fetchedAt: Date
    let allYearConfirmed: Bool
}

@MainActor
private enum ExploreOpeningHoursLookup {
    private struct OverpassResponse: Decodable {
        struct Element: Decodable {
            struct Center: Decodable { let lat: Double; let lon: Double }
            let lat: Double?
            let lon: Double?
            let center: Center?
            let tags: [String: String]?
        }
        let elements: [Element]
    }
    private struct CacheEntry: Codable {
        let result: ExploreOpeningHoursRecord?
        let date: Date
    }
    private static let cacheKey = "explore.openingHours.weekly.v1"
    private static let refreshInterval: TimeInterval = 7 * 24 * 60 * 60
    private static let cacheLimit = 256
    // Keep successful and unavailable lookups across app launches. The cache
    // contains only public venue schedules, not user location or account data.
    private static var cache: [String: CacheEntry] = {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              data.count <= 1_000_000,
              let entries = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else { return [:] }
        return entries.filter { Date().timeIntervalSince($0.value.date) < refreshInterval }
    }()
    private static var inFlight = Set<String>()

    static func load(_ facility: ExploreFacilityPin) async -> ExploreOpeningHoursRecord? {
        guard facility.item.placemark.isoCountryCode == "NO" else { return nil }
        let key = facility.item.identifier?.rawValue ?? facility.id
        if let cached = cache[key], Date().timeIntervalSince(cached.date) < refreshInterval {
            // Do not extend the validity of a manually verified pilot schedule.
            if let result = cached.result, result.allYearConfirmed,
               Date().timeIntervalSince(result.fetchedAt) >= 30 * 86400 { return nil }
            return cached.result
        }
        guard inFlight.insert(key).inserted else { return nil }
        defer { inFlight.remove(key) }

        // Verified official source for the pilot venue, not a chain-wide assumption.
        // Expire this snapshot after 30 days; OSM/native fallback remains available.
        let placemark = facility.item.placemark
        let street = placemark.thoroughfare?.lowercased() ?? ""
        let name = normalized(facility.name)
        if name.hasPrefix("feel24"), street == "gamle kirkevei", placemark.subThoroughfare == "22",
           placemark.locality?.localizedCaseInsensitiveContains("Trondheim") == true,
           let checked = ISO8601DateFormatter().date(from: "2026-12-06T00:00:00Z"),
           Date().timeIntervalSince(checked) < 30 * 86400,
           let schedule = ExploreWeeklyOpeningHours.parse("Mo-Su,PH 05:00-24:00") {
            let record = ExploreOpeningHoursRecord(schedule: schedule, source: "Feel24 Buran",
                sourceURL: URL(string: "https://feel24.no/treningssentre/treningssenter-trondheim/buran"),
                fetchedAt: checked, allYearConfirmed: true)
            cacheResult(record, key: key)
            return record
        }

        // Public Overpass is a limited TestFlight pilot, not a bulk POI service.
        // Persist a small daily budget; requests are for the selected venue only.
        let defaults = UserDefaults.standard
        let day = Calendar.current.startOfDay(for: Date())
        if defaults.object(forKey: "explore.hours.budgetDay") as? Date != day {
            defaults.set(day, forKey: "explore.hours.budgetDay")
            defaults.set(0, forKey: "explore.hours.budgetCount")
        }
        let count = defaults.integer(forKey: "explore.hours.budgetCount")
        guard count < 10 else { return nil }
        let coordinate = placemark.coordinate
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        let lat = String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), coordinate.latitude)
        let lon = String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), coordinate.longitude)
        let query = "[out:json][timeout:8];nwr(around:100,\(lat),\(lon))[\"name\"][\"opening_hours\"];out body center 30;"
        guard var components = URLComponents(string: "https://overpass-api.de/api/interpreter") else { return nil }
        components.queryItems = [URLQueryItem(name: "data", value: query)]
        guard let url = components.url else { return nil }
        defaults.set(count + 1, forKey: "explore.hours.budgetCount")
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            request.setValue("ATHLTH/3.1.6 (selected venue opening hours pilot)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled else { return nil }
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200, data.count <= 262144 else {
                cacheResult(nil, key: key)
                return nil
            }
            let result = try JSONDecoder().decode(OverpassResponse.self, from: data)
            let center = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let matches = result.elements.compactMap { element -> (String, Double)? in
                guard let tags = element.tags, let candidate = tags["name"],
                      normalized(candidate) == name, let hours = tags["opening_hours"],
                      let latitude = element.lat ?? element.center?.lat,
                      let longitude = element.lon ?? element.center?.lon else { return nil }
                let point = CLLocation(latitude: latitude, longitude: longitude)
                let distance = center.distance(from: point)
                guard distance <= 75 else { return nil }
                // If OSM has a street/house number, reject disagreement.
                if let address = tags["addr:street"], !street.isEmpty, normalized(address) != normalized(street) { return nil }
                if let number = tags["addr:housenumber"], let appleNumber = placemark.subThoroughfare, number != appleNumber { return nil }
                return (hours, distance)
            }
            let distinct = Set(matches.map { $0.0 })
            guard distinct.count == 1, let hours = distinct.first,
                  let schedule = ExploreWeeklyOpeningHours.parse(hours) else {
                cacheResult(nil, key: key)
                return nil
            }
            let record = ExploreOpeningHoursRecord(schedule: schedule, source: "© OpenStreetMap contributors",
                sourceURL: URL(string: "https://www.openstreetmap.org/copyright"), fetchedAt: Date(), allYearConfirmed: false)
            cacheResult(record, key: key)
            return record
        } catch {
            if !Task.isCancelled { cacheResult(nil, key: key) }
            return nil
        }
    }

    private static func cacheResult(_ result: ExploreOpeningHoursRecord?, key: String) {
        cache = cache.filter { Date().timeIntervalSince($0.value.date) < refreshInterval }
        if cache[key] == nil, cache.count >= cacheLimit,
           let oldest = cache.min(by: { $0.value.date < $1.value.date })?.key {
            cache.removeValue(forKey: oldest)
        }
        cache[key] = CacheEntry(result: result, date: Date())
        if let data = try? JSONEncoder().encode(cache), data.count <= 1_000_000 {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "nb_NO"))
            .filter { $0.isLetter || $0.isNumber }.lowercased()
    }
}

private struct ExploreFacilityOpeningHoursView: View {
    let facility: ExploreFacilityPin
    @State private var record: ExploreOpeningHoursRecord?
    @State private var loading = true
    @State private var expanded = false
    @State private var showApplePlaceDetails = false

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo") ?? .current
        return calendar
    }

    private func title(_ intervals: [ExploreWeeklyOpeningHours.Interval]?) -> String {
        guard let intervals else { return ATHLTHLocalization.choose(english: "Not listed", norwegian: "Ikke oppgitt") }
        return intervals.isEmpty ? ATHLTHLocalization.choose(english: "Closed", norwegian: "Stengt") : intervals.map(\.title).joined(separator: ", ")
    }

    var body: some View {
        Group {
            if let record {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let now = context.date
                    let day = ExploreWeeklyOpeningHours.dayIndex(at: now, calendar: calendar)
                    let parts = calendar.dateComponents([.month, .day], from: now)
                    let eve = parts.month == 12 && (parts.day == 24 || parts.day == 31)
                    let specialUnknown = eve && !record.allYearConfirmed
                    let intervals = specialUnknown ? nil : record.schedule.intervals(at: now, calendar: calendar)
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "clock").foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Dagens åpningstid").font(.caption).foregroundStyle(.secondary)
                                    Text(title(intervals)).font(.subheadline.weight(.medium))
                                }
                                Spacer(minLength: 4)
                                if !specialUnknown, let open = record.schedule.isOpen(at: now, calendar: calendar) {
                                    Text(open ? ATHLTHLocalization.choose(english: "Open now", norwegian: "Åpent nå") : ATHLTHLocalization.choose(english: "Closed", norwegian: "Stengt"))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(open ? Color.green : Color.secondary)
                                }
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            }
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if expanded {
                            let names = [ATHLTHLocalization.choose(english: "Monday", norwegian: "Mandag"),ATHLTHLocalization.choose(english: "Tuesday", norwegian: "Tirsdag"),ATHLTHLocalization.choose(english: "Wednesday", norwegian: "Onsdag"),ATHLTHLocalization.choose(english: "Thursday", norwegian: "Torsdag"),ATHLTHLocalization.choose(english: "Friday", norwegian: "Fredag"),ATHLTHLocalization.choose(english: "Saturday", norwegian: "Lørdag"),ATHLTHLocalization.choose(english: "Sunday", norwegian: "Søndag")]
                            ForEach(0..<7, id: \.self) { index in
                                HStack {
                                    Text(names[index]).fontWeight(index == day ? .semibold : .regular)
                                    Spacer()
                                    Text(title(record.schedule.days[index]))
                                        .fontWeight(index == day ? .semibold : .regular)
                                        .foregroundStyle(.secondary)
                                }.font(.caption)
                            }
                            if let holidays = record.schedule.holidays {
                                HStack {
                                    Text("Helligdager")
                                    Spacer()
                                    Text(title(holidays)).foregroundStyle(.secondary)
                                }.font(.caption)
                            }
                            if let url = record.sourceURL {
                                Link(ATHLTHLocalization.choose(english: "Source: \(record.source)", norwegian: "Kilde: \(record.source)"), destination: url)
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            if !record.allYearConfirmed {
                                Text("Ordinære åpningstider. Avvik kan forekomme.")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            appleButton
                        }
                    }
                }
            } else if loading {
                HStack {
                    Label("Åpningstider", systemImage: "clock")
                    Spacer()
                    ProgressView().controlSize(.small)
                }.font(.subheadline).foregroundStyle(.secondary)
            } else {
                appleButton
            }
        }
        .mapItemDetailSheet(isPresented: $showApplePlaceDetails, item: facility.item, displaysMap: true)
        .task(id: facility.id) {
            loading = true
            expanded = false
            record = await ExploreOpeningHoursLookup.load(facility)
            loading = false
        }
    }

    private var appleButton: some View {
        Button {
            showApplePlaceDetails = true
        } label: {
            HStack {
                Label("Åpningstider i Apple Kart", systemImage: "clock")
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .foregroundStyle(ATHLTHTheme.primaryText)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Logos are fetched only for the selected detail card, never for map pins.
/// Explicit source registry avoids arbitrary website scraping or bulk downloads.
@MainActor
private struct ExploreFacilityBrandIcon: View {
    let facility: ExploreFacilityPin
    @State private var logo: UIImage?
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        cache.totalCostLimit = 2_000_000
        return cache
    }()

    private var logoURL: URL? {
        let name = facility.name.lowercased()
        let host = facility.item.url?.host?.lowercased() ?? ""
        guard facility.category == .gym, name.hasPrefix("feel24") || host == "feel24.no" || host.hasSuffix(".feel24.no") else { return nil }
        // Official Feel24 website's logo image; no bundled brand assets.
        return URL(string: "https://cdn.sanity.io/images/3rghyqle/production/f9ed7d3f2e99e4295a7776596f5beb0b637db23e-500x134.png?w=220&auto=format")
    }

    var body: some View {
        Group {
            if let logo {
                Image(uiImage: logo).resizable().scaledToFit().padding(5)
            } else {
                Image(systemName: facility.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
            }
        }
        .frame(width: logo == nil ? 46 : 78, height: 46)
        .background(ATHLTHTheme.champagneSoft, in: RoundedRectangle(cornerRadius: 14))
        .task(id: logoURL) {
            logo = nil
            guard let url = logoURL else { return }
            let key = url.absoluteString as NSString
            if let cached = Self.cache.object(forKey: key) { logo = cached; return }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 8
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      http.mimeType?.hasPrefix("image/") == true else { return }
                var data = Data()
                for try await byte in bytes {
                    guard !Task.isCancelled, data.count < 262_144 else { return }
                    data.append(byte)
                }
                guard !Task.isCancelled, let image = UIImage(data: data),
                      image.size.width <= 1024, image.size.height <= 1024 else { return }
                Self.cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
                logo = image
            } catch { /* Keep the ordinary ATHLTH symbol on failure. */ }
        }
        .accessibilityHidden(true)
    }
}

private struct ExploreCommunityEquipmentRow: Decodable {
    let equipment_key: String
    let community_status: String
    let my_status: String
}

private struct ExploreEquipmentSummaryRequest: Encodable {
    let p_place_id: String
}

private struct ExploreEquipmentVoteRequest: Encodable {
    let p_place_id: String
    let p_equipment_key: String
    let p_status: String
}

private struct ExploreCommunityEquipmentView: View {
    @Environment(\.dismiss) private var dismiss
    let placeID: String
    let placeName: String
    @Binding var personalEquipment: [String: ExploreEquipmentStatus]
    @State private var rows: [String: ExploreCommunityEquipmentRow] = [:]
    @State private var search = ""
    @State private var showOnlyAvailable = false
    @State private var isLoading = true
    @State private var submitting: String?
    @State private var message: String?

    // Norwegian names are the stable keys used by the shared equipment votes.
    private static let equipment = [
        "Manualer", "Vektstang", "Vektskiver", "Knebøystativ", "Treningsbenk",
        "Kabelapparat", "Smith-maskin", "Beinpress", "Nedtrekk", "Pull-up-stang",
        "Kettlebells", "Treningsstrikk", "Tredemølle", "Romaskin", "Spinningsykkel",
        "Ellipsemaskin", "Trappemaskin", "Treningstau", "Medisinball"
    ]

    private static let englishEquipment = [
        "Manualer": "Dumbbells", "Vektstang": "Barbell", "Vektskiver": "Weight plates",
        "Knebøystativ": "Squat rack", "Treningsbenk": "Workout bench",
        "Kabelapparat": "Cable machine", "Smith-maskin": "Smith machine",
        "Beinpress": "Leg press", "Nedtrekk": "Lat pulldown", "Pull-up-stang": "Pull-up bar",
        "Treningsstrikk": "Resistance bands", "Tredemølle": "Treadmill",
        "Romaskin": "Rowing machine", "Spinningsykkel": "Spin bike",
        "Ellipsemaskin": "Elliptical", "Trappemaskin": "Stair climber",
        "Treningstau": "Battle ropes", "Medisinball": "Medicine ball"
    ]

    private static func displayName(_ name: String) -> String {
        ATHLTHLocalization.choose(english: englishEquipment[name] ?? name, norwegian: name)
    }

    private var visibleNames: [String] {
        Self.equipment.filter { name in
            (search.isEmpty || Self.displayName(name).localizedCaseInsensitiveContains(search)) &&
            (!showOnlyAvailable || rows[name.lowercased()]?.community_status == "available")
        }.sorted { Self.displayName($0).localizedStandardCompare(Self.displayName($1)) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(placeName).font(.headline)
                    Text("Nyere tilbakemeldinger avgjør automatisk hva som vises. Bidra bare med utstyr du selv har sjekket.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Vis kun tilgjengelig", isOn: $showOnlyAvailable)
                    if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
                    if isLoading { ProgressView("Henter treningsutstyr") }
                }
                Section("Treningsutstyr") {
                    ForEach(visibleNames, id: \.self) { name in
                        equipmentRow(name)
                    }
                    if visibleNames.isEmpty && !isLoading {
                        Text("Ingen treff").foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $search, prompt: ATHLTHLocalization.choose(english: "Search equipment", norwegian: "Søk etter utstyr"))
            .navigationTitle("Treningsutstyr")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lukk") { dismiss() }
                }
            }
            .task(id: placeID) { await refresh() }
            .refreshable { await refresh() }
        }
    }

    private func equipmentRow(_ name: String) -> some View {
        let key = name.lowercased()
        let row = rows[key]
        let status = row?.community_status ?? "unknown"
        let myStatus = row?.my_status ?? "unknown"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Self.displayName(name)).font(.subheadline.weight(.medium))
                Spacer()
                if status == "available" {
                    Text("Tilgjengelig").font(.caption.weight(.medium)).foregroundStyle(.green)
                } else if status == "unavailable" {
                    Text("Ikke tilgjengelig").font(.caption).foregroundStyle(.secondary)
                } else if !isLoading {
                    Text("Ingen opplysninger").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                ForEach(ExploreEquipmentStatus.allCases) { vote in
                    Button {
                        Task { await submit(name: name, vote: vote) }
                    } label: {
                        Text(vote.title)
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(myStatus == vote.rawValue ? ATHLTHTheme.champagneSoft : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(myStatus == vote.rawValue ? ATHLTHTheme.accentDeep : ATHLTHTheme.primaryText)
                    }
                    .buttonStyle(.plain)
                    .disabled(submitting != nil || isLoading)
                    .accessibilityLabel("\(Self.displayName(name)): \(vote.title)")
                    .accessibilityAddTraits(myStatus == vote.rawValue ? .isSelected : [])
                }
            }
            if submitting == key { ProgressView().controlSize(.small) }
        }.padding(.vertical, 3)
    }

    @MainActor
    private func refresh() async {
        let client = SupabaseEnvironment.client
        guard let account = client.auth.currentUser?.id else {
            isLoading = false
            message = ATHLTHLocalization.choose(english: "Sign in to view and contribute equipment.", norwegian: "Logg inn for å se og bidra med treningsutstyr.")
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let result: [ExploreCommunityEquipmentRow] = try await client.rpc(
                "explore_equipment_summary", params: ExploreEquipmentSummaryRequest(p_place_id: placeID)
            ).execute().value
            guard !Task.isCancelled, client.auth.currentUser?.id == account else { return }
            rows = Dictionary(uniqueKeysWithValues: result.map { ($0.equipment_key, $0) })
            message = nil
        } catch {
            if !Task.isCancelled { message = ATHLTHLocalization.choose(english: "Couldn't load the equipment. Pull down to try again.", norwegian: "Kunne ikke hente utstyret. Dra ned for å prøve igjen.") }
        }
    }

    @MainActor
    private func submit(name: String, vote: ExploreEquipmentStatus) async {
        let client = SupabaseEnvironment.client
        guard submitting == nil, let account = client.auth.currentUser?.id else { return }
        submitting = name.lowercased()
        defer { submitting = nil }
        do {
            try await client.rpc("submit_explore_equipment_vote", params: ExploreEquipmentVoteRequest(
                p_place_id: placeID, p_equipment_key: name.lowercased(), p_status: vote.rawValue
            )).execute()
            guard !Task.isCancelled, client.auth.currentUser?.id == account else { return }
            if vote == .unknown { personalEquipment.removeValue(forKey: name) }
            else { personalEquipment[name] = vote }
            await refresh()
        } catch {
            if !Task.isCancelled { message = ATHLTHLocalization.choose(english: "Your change wasn't sent. Wait a moment and try again.", norwegian: "Endringen ble ikke sendt. Vent litt og prøv igjen.") }
        }
    }
}

private struct ExploreTrainingPlacesView: View {
    @Environment(\.dismiss) private var dismiss
    let region: MKCoordinateRegion?
    @State private var category = "Treningssenter"
    @State private var results: [MKMapItem] = []
    @State private var loading = false
    @State private var error: String?
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Treningssted", selection: $category) {
                    ForEach(ExploreFacilityCategory.allCases) {
                        Text($0.title).tag($0.searchQuery)
                    }
                }.pickerStyle(.menu)
                if let region {
                    Map(position: $position) {
                        ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                            Marker(item.name ?? ATHLTHLocalization.choose(english: "Training place", norwegian: "Treningssted"), coordinate: item.placemark.coordinate)
                                .tint(ATHLTHTheme.premiumGold)
                        }
                    }.frame(height: 240).clipShape(RoundedRectangle(cornerRadius: 16))
                        .onAppear { position = .region(region) }
                }
                if loading { ProgressView("Søker i kartområdet…") }
                else if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
                else if results.isEmpty { Text("Ingen treff i valgt kartområde.").foregroundStyle(.secondary) }
                List {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                        Button {
                            position = .region(MKCoordinateRegion(center: item.placemark.coordinate,
                                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)))
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name ?? ATHLTHLocalization.choose(english: "Training place", norwegian: "Treningssted")).font(.subheadline.weight(.semibold))
                                if let address = item.placemark.title { Text(address).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }.listStyle(.plain)
            }
            .padding()
            .navigationTitle("Treningssteder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { dismiss() } } }
            .task(id: category) {
                guard let region else { error = ATHLTHLocalization.choose(english: "Choose a map area in Explore first.", norwegian: "Velg først et kartområde i Utforsk."); return }
                loading = true; error = nil; results = []
                let query = category
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.region = region
                request.resultTypes = .pointOfInterest
                do {
                    let response = try await MKLocalSearch(request: request).start()
                    guard !Task.isCancelled, category == query else { return }
                    let halfLat = abs(region.span.latitudeDelta) / 2
                    let halfLon = abs(region.span.longitudeDelta) / 2
                    results = Array(response.mapItems.filter {
                        abs($0.placemark.coordinate.latitude - region.center.latitude) <= halfLat &&
                        abs($0.placemark.coordinate.longitude - region.center.longitude) <= halfLon
                    }.prefix(30))
                    loading = false
                } catch {
                    guard !Task.isCancelled, category == query else { return }
                    self.error = error.localizedDescription
                    loading = false
                }
            }
        }
    }
}

private struct ExplorePersonalWorkoutMap: View {
    @Environment(\.dismiss) private var dismiss
    let workouts: [PhoneWorkout]
    @State private var position: MapCameraPosition = .automatic
    @State private var tracks: [Track] = []
    @State private var preparing = false
    @State private var heatmap = false
    @State private var period = 0

    private struct Track: Identifiable {
        let id: UUID
        let points: [CLLocationCoordinate2D]
    }

    private var visible: [PhoneWorkout] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? .distantPast
        return Array(workouts.filter { $0.points.count >= 2 && (period == 0 || $0.start >= cutoff) }.sorted { $0.start > $1.start }.prefix(50))
    }

    var body: some View {
        let items = visible
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Label("\(items.count) økter", systemImage: "figure.run")
                    Spacer()
                    Text(String(format: "%.1f km", items.reduce(0.0) { $0 + $1.distanceMeters } / 1000))
                }.font(.subheadline.weight(.semibold))
                Picker("Periode", selection: $period) {
                    Text("Siste 50 økter").tag(0)
                    Text("Siste 30 dager").tag(1)
                }.pickerStyle(.segmented)
                Toggle("Vis som personlig varmekart", isOn: $heatmap)
                if items.isEmpty {
                    ContentUnavailableView("Ingen registrerte GPS-økter", systemImage: "map")
                } else {
                    Map(position: $position) {
                        ForEach(tracks) { track in
                            MapPolyline(coordinates: track.points)
                                .stroke(ATHLTHTheme.premiumGold.opacity(heatmap ? 0.20 : 0.75), style: StrokeStyle(lineWidth: heatmap ? 8 : 3, lineCap: .round, lineJoin: .round))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(alignment: .top) {
                        if preparing {
                            ProgressView("Forbereder aktivitetskart…")
                                .font(.caption)
                                .padding(10).background(.regularMaterial, in: Capsule())
                                .padding(.top, 8)
                        }
                    }
                }
                Text(heatmap ? ATHLTHLocalization.choose(english: "Overlapping GPS tracks show stronger color. Private view on this device only, up to 50 workouts.", norwegian: "Overlappende GPS-spor gir sterkere farge. Kun privat visning på enheten, maksimalt 50 økter.") : ATHLTHLocalization.choose(english: "Private map of up to 50 GPS workouts recorded on iPhone. The routes are not shared with other users.", norwegian: "Privat kart over opptil 50 GPS-økter registrert på iPhone. Rutene deles ikke med andre brukere."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("Mitt aktivitetskart")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { dismiss() } } }
            .task(id: period) {
                tracks = []
                preparing = true
                defer { preparing = false }
                var prepared: [Track] = []
                for workout in items {
                    guard !Task.isCancelled else { return }
                    let points = workout.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    let simplified = await ATHLTHExploreRoutePolicy.preparedDisplayPoints(points, maximum: 400)
                    if simplified.count >= 2 { prepared.append(Track(id: workout.id, points: simplified)) }
                    // Yield between tracks; publish one completed batch to MapKit.
                    await Task.yield()
                }
                guard !Task.isCancelled else { return }
                tracks = prepared
            }
        }
    }
}


/// Heatmap v1 visualizes aggregate popularity of already-public route
/// geometry, never individual GPS traces, hidden endpoints or private routes.
enum ExploreHeatmapPolicy {
    static func canShow(_ route: TrainingRoute) -> Bool {
        route.visibility == .publicProfile &&
        route.sharedSourceRouteID == nil &&
        route.hideSharedStartNearHome != true &&
        route.hideSharedEndNearHome != true
    }

    static func band(_ count: Int) -> Int {
        switch count {
        case 3..<10: return 1
        case 10..<30: return 2
        case 30...: return 3
        default: return 0
        }
    }
}

private struct ExploreRouteHeatmapView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    let accountID: UUID
    let region: MKCoordinateRegion?
    let routes: [AroundYouRouteItem]
    @State private var position: MapCameraPosition = .automatic
    @State private var stats: [UUID: ExploreRoutePopularity] = [:]
    @State private var loading = true
    @State private var failed = false
    @State private var weekly = true
    @State private var retry = 0

    private struct HeatTrack: Identifiable {
        let route: AroundYouRouteItem
        let band: Int
        var id: UUID { route.id }
    }

    private var heatRoutes: [HeatTrack] {
        routes.prefix(60).compactMap { route in
            guard ExploreHeatmapPolicy.canShow(route.trainingRoute),
                  let stat = stats[route.id] else { return nil }
            let band = ExploreHeatmapPolicy.band(weekly ? stat.weeklyAttempts : stat.totalAttempts)
            guard band > 0, route.renderCoordinates.count >= 2 else { return nil }
            return HeatTrack(route: route, band: band)
        }
    }

    var body: some View {
        let tracks = heatRoutes
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Periode", selection: $weekly) {
                    Text("Siste 7 dager").tag(true)
                    Text("Alle tider").tag(false)
                }.pickerStyle(.segmented)
                Map(position: $position) {
                    ForEach(tracks) { track in
                        MapPolyline(coordinates: track.route.renderCoordinates)
                            .stroke(ATHLTHTheme.premiumGold.opacity(track.band == 1 ? 0.45 : track.band == 2 ? 0.72 : 0.96),
                                    style: StrokeStyle(lineWidth: CGFloat(3 + track.band * 2), lineCap: .round, lineJoin: .round))
                    }
                }
                .mapStyle(.standard(elevation: .flat))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(alignment: .top) {
                    if loading {
                        ProgressView("Henter popularitet…").padding(10)
                            .background(.regularMaterial, in: Capsule()).padding(10)
                    }
                }
                HStack(spacing: 12) {
                    ForEach([1, 2, 3], id: \.self) { band in
                        HStack(spacing: 4) {
                            Capsule().fill(ATHLTHTheme.premiumGold.opacity(band == 1 ? 0.45 : band == 2 ? 0.72 : 0.96))
                                .frame(width: 22, height: CGFloat(3 + band * 2))
                            Text(band == 1 ? "3–9" : band == 2 ? "10–29" : "30+")
                                .font(.caption2)
                        }
                    }
                    Spacer()
                }
                Text("Kvalifiserte forsøk på offentlige ruter. Bare ruter med minst tre ulike utøvere i valgt periode vises. Individuelle GPS-spor og private ruter vises aldri.")
                    .font(.caption).foregroundStyle(.secondary)
                if failed {
                    Button("Kunne ikke laste. Prøv igjen") { retry += 1 }
                        .font(.caption.weight(.semibold))
                } else if !loading && tracks.isEmpty {
                    Text("Ikke nok kvalifiserte forsøk i dette kartområdet ennå.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Viser rutene i kartutsnittet du åpnet Heatmap fra. Gå tilbake til Utforsk for å søke i et annet område.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("ATHLTH Heatmap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { dismiss() } } }
            .task(id: retry) {
                if let region { position = .region(region) }
                await load()
            }
            .onChange(of: session.profile.userID) { _, _ in
                stats = [:]
                dismiss()
            }
        }
    }

    private func load() async {
        guard session.profile.userID == accountID else { return }
        loading = true
        failed = false
        stats = [:]
        defer { if !Task.isCancelled { loading = false } }
        let ids = Array(Set(routes.prefix(60).filter {
            ExploreHeatmapPolicy.canShow($0.trainingRoute)
        }.map { $0.id.uuidString.lowercased() })).sorted()
        guard !ids.isEmpty else { return }
        do {
            let rows: [ExploreRoutePopularity] = try await SupabaseEnvironment.client
                .rpc("explore_route_popularity", params: ["p_route_ids": ids])
                .execute().value
            guard !Task.isCancelled, session.profile.userID == accountID else { return }
            stats = Dictionary(rows.map { ($0.routeID, $0) }, uniquingKeysWith: { first, _ in first })
        } catch {
            guard !Task.isCancelled, session.profile.userID == accountID else { return }
            failed = true
        }
    }
}
