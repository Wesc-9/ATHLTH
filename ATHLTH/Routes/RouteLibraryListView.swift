import CoreLocation
import SwiftUI
import Supabase

enum RouteLibrarySource {
    case database, mine
}

/// The library has two explicit data sources. Public discovery must never
/// be treated as the user's private, locally saved route collection.
enum RouteLibraryCollection: String, CaseIterable, Identifiable {
    case publicRoutes
    case savedRoutes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .publicRoutes:
            return ATHLTHLocalization.choose(
                english: "Public routes", norwegian: "Offentlige")
        case .savedRoutes:
            return ATHLTHLocalization.choose(
                english: "My saved routes", norwegian: "Mine lagrede")
        }
    }

    var symbol: String {
        switch self {
        case .publicRoutes: return "globe.europe.africa"
        case .savedRoutes: return "bookmark.fill"
        }
    }
}

// Shared visual language with My Routes, with public-only content in Routes.
// Friends means mutually followed route owners, never friends-only visibility.
enum PublicRouteBrowseFilter: String, CaseIterable, Identifiable {
    case all, friends
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return ATHLTHLocalization.choose(english: "All", norwegian: "Alle")
        case .friends:
            return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        }
    }
    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .friends: return "person.2.fill"
        }
    }

    func toggled(_ option: Self) -> Self {
        ATHLTHLibraryFilterLayout.toggled(self, option, all: .all)
    }
}

private enum RouteLibrarySort: String, CaseIterable, Identifiable {
    case newest = "Newest"
    case nearest = "Nearest"
    case shortest = "Shortest"
    case longest = "Longest"
    case leastClimbing = "Least climbing"
    case mostClimbing = "Most climbing"
    case name = "Name A–Z"
    var id: String { rawValue }
}

struct RouteLibraryEntry: Decodable, Identifiable {
    let id: UUID
    let ownerID: UUID
    let title: String
    let distanceKilometers: Double
    let elevationGainMeters: Double?
    let startName: String?
    let endName: String?
    let centerLatitude: Double?
    let centerLongitude: Double?
    let createdAt: Date
    // Only small catalogue fields are decoded. GPS is loaded on detail.
    let sourceType: String?
    let visibility: String?
    let sourceLabel: String?

    var isPublicTrail: Bool { sourceType == "public_trail" }
    var isFriendsOnly: Bool { visibility == "friends" }

    enum CodingKeys: String, CodingKey {
        case id, title
        case ownerID = "owner_id"
        case distanceKilometers = "distance_kilometers"
        case elevationGainMeters = "elevation_gain_meters"
        case startName = "start_name"
        case endName = "end_name"
        case centerLatitude = "center_latitude"
        case centerLongitude = "center_longitude"
        case createdAt = "created_at"
        case sourceType = "source_type"
        case visibility, sourceLabel = "source_label"
    }

    init(route: TrainingRoute) {
        id = route.id
        ownerID = route.ownerID
        title = route.title
        distanceKilometers = route.distanceKilometers
        elevationGainMeters = route.elevationGainMeters
        startName = route.startName
        endName = route.endName
        centerLatitude = route.discoveryCenterCoordinate?.latitude
        centerLongitude = route.discoveryCenterCoordinate?.longitude
        createdAt = route.createdAt
        sourceType = "community"
        visibility = nil
        sourceLabel = route.routeSource
    }

    func distance(from location: CLLocation?) -> Double? {
        guard let location, let centerLatitude, let centerLongitude else { return nil }
        return location.distance(from: CLLocation(latitude: centerLatitude, longitude: centerLongitude)) / 1000
    }
}

struct RouteLibraryListView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var recents: LibraryRecentsStore
    @StateObject private var locationStore = HomeLocationStore()
    let source: RouteLibrarySource
    /// Preserve the originating sport when choosing a route from Train.
    var quickStartActivity: WorkoutKind = .running
    var ghostCompetitionSetup = false
    var onSelect: ((TrainingRoute) -> Void)? = nil
    @State private var criteria = ATHLTHRouteBrowseCriteria()
    @State private var filteringGeometry = false

    @State private var selectedCollection: ATHLTHUnifiedLibraryScope = .athlth
    @State private var didSaveRouteInBuilder = false
    @State private var catalog: [RouteLibraryEntry] = []
    @State private var query = ""
    @State private var committedQuery = ""
    @State private var searchExpanded = false
    @FocusState private var routeSearchFocused: Bool
    @State private var sort: RouteLibrarySort = .nearest
    @State private var lengthFilter = 0
    @State private var showingCustomLength = false
    @AppStorage("athlth.routes.picker.minLength.v1") private var minLength = 0.0
    @AppStorage("athlth.routes.picker.maxLength.v1") private var maxLength = 20.0
    @State private var publicFilter: PublicRouteBrowseFilter = .all
    // Retained only for the legacy, non-rendered mine helpers below.
    @State private var favoritesOnly = false
    @AppStorage("athlth.routes.picker.runPace.v1")
    private var manualRunSecondsPerKm = 0
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var hasMore = false
    @State private var catalogRequestID = UUID()
    @AppStorage("athlth.routes.browse.viewMode.v2")
    private var savedViewMode = ATHLTHRouteBrowseMode.list.rawValue
    @State private var hydratedRoutes: [UUID: TrainingRoute] = [:]
    @State private var hydratedTrailMetadata: [UUID: PublicTrailRecord] = [:]
    @State private var loadingDetails: Set<UUID> = []
    @State private var showingMapRoute: TrainingRoute?
    @State private var routeToQuickTrain: TrainingRoute?
    @State private var preferredColumns = 0
    @State private var libraryViewWidth: CGFloat = 390
    @State private var routeCardsScrolling = false
    @State private var snapshotScrollID = UUID()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(source: RouteLibrarySource, quickStartActivity: WorkoutKind = .running,
         ghostCompetitionSetup: Bool = false, onSelect: ((TrainingRoute) -> Void)? = nil) {
        self.source = source
        self.quickStartActivity = quickStartActivity
        self.ghostCompetitionSetup = ghostCompetitionSetup
        self.onSelect = onSelect
        _selectedCollection = State(initialValue: source == .mine ? .mine : .athlth)
    }

    private var viewMode: ATHLTHRouteBrowseMode {
        ATHLTHRouteBrowseMode(rawValue: savedViewMode) ?? .list
    }

    private var viewModeBinding: Binding<ATHLTHRouteBrowseMode> {
        Binding(get: { viewMode }, set: { savedViewMode = $0.rawValue })
    }

    private var catalogKey: String {
        [session.profile.userID.uuidString,
         committedQuery, sort.rawValue, String(lengthFilter), criteria.length?.rawValue ?? "",
         lengthFilter == 6 ? String(minLength) : "",
         lengthFilter == 6 ? String(maxLength) : "",
         String(publicFilter == .friends),
         // Only nearest sorting depends on GPS. Other sorts should not
         // invalidate the network catalogue when the location changes.
         sort == .nearest
             ? String(Int(((locationStore.location?.coordinate.latitude ?? 0) * 50).rounded()))
             : "",
         sort == .nearest
             ? String(Int(((locationStore.location?.coordinate.longitude ?? 0) * 50).rounded()))
             : ""
        ].joined(separator: "|")
    }

    private var entries: [RouteLibraryEntry] {
        if selectedCollection == .athlth {
            return catalog.filter { entry in
                if let length = criteria.length, !length.matches(entry.distanceKilometers) { return false }
                guard criteria.needsGeometry else { return true }
                guard let route = hydratedRoutes[entry.id] else { return false }
                return criteria.matches(route, metadata: hydratedTrailMetadata[entry.id])
            }
        }

        let values = session.savedRoutes.map(RouteLibraryEntry.init(route:))
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return values.filter { entry in
            let matchesSearch = search.isEmpty ||
                [entry.title, entry.startName ?? "", entry.endName ?? ""]
                    .contains { $0.localizedCaseInsensitiveContains(search) }
            let length = entry.distanceKilometers
            let matchesLength: Bool
            switch lengthFilter {
            case 1: matchesLength = length < 5
            case 2: matchesLength = length >= 5 && length < 10
            case 3: matchesLength = length >= 10 && length < 21.1
            case 4: matchesLength = length >= 21.1
            default: matchesLength = true
            }
            let favoriteMatches =
                !favoritesOnly ||
                favorites.isFavorite(
                    .route,
                    itemID: entry.id.uuidString
                )
            return matchesSearch &&
                matchesLength &&
                favoriteMatches
        }.sorted { left, right in
            func ascending(_ a: Double?, _ b: Double?, descending: Bool = false) -> Bool {
                switch (a, b) {
                case let (a?, b?) where a != b: return descending ? a > b : a < b
                case (_?, nil): return true
                case (nil, _?): return false
                default: return left.id.uuidString < right.id.uuidString
                }
            }
            switch sort {
            case .newest:
                if left.createdAt != right.createdAt { return left.createdAt > right.createdAt }
            case .nearest:
                if locationStore.location != nil {
                    return ascending(left.distance(from: locationStore.location), right.distance(from: locationStore.location))
                }
            case .shortest: return ascending(left.distanceKilometers, right.distanceKilometers)
            case .longest: return ascending(left.distanceKilometers, right.distanceKilometers, descending: true)
            case .leastClimbing: return ascending(left.elevationGainMeters, right.elevationGainMeters)
            case .mostClimbing: return ascending(left.elevationGainMeters, right.elevationGainMeters, descending: true)
            case .name: break
            }
            let comparison = left.title.localizedStandardCompare(right.title)
            return comparison == .orderedSame
                ? left.id.uuidString < right.id.uuidString
                : comparison == .orderedAscending
        }
    }

    @ViewBuilder
    var body: some View {
        VStack(spacing: 0) {
            routeCollectionPicker
            switch selectedCollection {
            case .athlth:
                databaseBrowseView
            case .mine:
                SavedRoutesView(onSelect: onSelect, showsFavoritesFilter: false)
            case .favorites:
                SavedRoutesView(onSelect: onSelect, showsFavoritesFilter: false, favoritesOnly: true)
            }
        }
        .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
    }

    private var routeCollectionPicker: some View {
        ATHLTHLibrarySourcePicker(
            selection: $selectedCollection,
            athlthTitle: tr("Public", "Offentlig")
        )
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 3)
            .accessibilityIdentifier("routes-source-filter")
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var databaseBrowseView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                databaseHeader
                databaseFilters

                if sort == .nearest && locationStore.location == nil {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "location.slash")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(tr(
                            "Location unavailable. Showing routes by name until distance can be calculated.",
                            "Posisjon er ikke tilgjengelig. Viser ruter etter navn til avstand kan beregnes."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .padding(12)
                    .athlthPlanCard()
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Button(tr("Try again", "Prøv igjen")) {
                        Task { await loadCatalog() }
                    }
                    .font(.subheadline.weight(.semibold))
                }


                if (loading && catalog.isEmpty) || (filteringGeometry && entries.isEmpty) {
                    ProgressView(tr("Loading routes…", "Henter ruter …"))
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else if entries.isEmpty && errorMessage == nil {
                    ContentUnavailableView(
                        tr("No matching routes", "Ingen ruter matcher"),
                        systemImage: "map",
                        description: Text(tr(
                            publicFilter == .friends
                                ? "Only routes shared by mutually following friends appear here."
                                : "Try a different search or adjust your filters.",
                            publicFilter == .friends
                                ? "Her vises ruter fra brukere som følger hverandre gjensidig."
                                : "Prøv et annet søk eller juster filtrene."))
                    )
                    .padding(.vertical, 20)
                    if publicFilter != .all || lengthFilter != 0 || criteria.isActive || !query.isEmpty {
                        Button(tr("Clear filters", "Nullstill filtre")) {
                            query = ""
                            lengthFilter = 0
                            publicFilter = .all
                            criteria = ATHLTHRouteBrowseCriteria()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .athlthPlanCard()
                    }
                } else {
                    if viewMode == .map {
                        databaseMap
                    }

                    LazyVGrid(
                        columns: viewMode.forcesSingleColumn
                            ? [GridItem(.flexible())]
                            : ATHLTHLibraryResponsiveLayout.columns(
                            mode: viewMode == .list || viewMode == .map ? .list : .grid,
                            width: libraryViewWidth,
                            accessibilityText: dynamicTypeSize.isAccessibilitySize,
                            preferredMinimumCardWidth: 104,
                            preferredColumns: preferredColumns
                        ),
                        spacing: 10
                    ) {
                        ForEach(entries) { entry in
                            switch viewMode {
                            case .cards:
                                databaseCompactTile(entry)
                            case .largeCards:
                                databasePremiumCard(entry)
                            case .list, .map:
                                databaseCompactRow(entry)
                            }
                        }
                    }
                }

                if hasMore {
                    Button {
                        Task { await loadCatalog(reset: false) }
                    } label: {
                        HStack {
                            Spacer()
                            if loading { ProgressView().tint(ATHLTHPlanDesign.accentInk) }
                            Text(tr("Load more routes", "Last flere ruter"))
                            Image(systemName: "arrow.down.circle")
                            Spacer()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minHeight: 48)
                        .athlthPlanCard()
                    }
                    .buttonStyle(.plain)
                    .disabled(loading)
                    .task(id: catalog.count) {
                        guard hasMore, !loading, !catalog.isEmpty, !criteria.isActive else { return }
                        await loadCatalog(reset: false)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 76)
            .frame(maxWidth: .infinity)
        }
        .onScrollPhaseChange { _, phase in
            routeCardsScrolling = phase.isScrolling
            RouteMapSnapshotCache.setScrolling(
                phase.isScrolling, owner: snapshotScrollID
            )
        }
        .athlthScrollPhaseProbe(.routes)
        .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
        .tint(ATHLTHTheme.accentDeep)
        .navigationTitle(tr("Routes", "Ruter"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                createRouteLink
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            libraryViewWidth = width
        }
        .onAppear {
            preferredColumns = ATHLTHLibraryColumnPreference.load(
                userID: session.profile.userID
            )
        }
        .onChange(of: session.profile.userID) { _, userID in
            // Never carry a former account's friends-only metadata into
            // another account while the new RLS-protected page is loading.
            catalogRequestID = UUID()
            catalog.removeAll()
            hydratedRoutes.removeAll()
            hydratedTrailMetadata.removeAll()
            loadingDetails.removeAll()
            hasMore = false
            errorMessage = nil
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: userID)
        }
        .onChange(of: social.mutualFollows.map(\.userID)) { _, _ in
            // A follow or unfollow immediately refreshes the visible list.
            Task { await loadCatalog() }
        }
        .onChange(of: preferredColumns) { _, count in
            ATHLTHLibraryColumnPreference.save(count, userID: session.profile.userID)
        }
        .refreshable { await loadCatalog() }
        .task(id: query) {
            // Avoid one database roundtrip for every keystroke.
            do { try await Task.sleep(for: .milliseconds(250)) }
            catch { return }
            guard !Task.isCancelled else { return }
            committedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Favorites and recents are independent of server-side route filters.
        // Do not refresh them for every search, sort or GPS-key change.
        .task {
            recents.refresh()
            await favorites.refresh()
        }
        .task(id: catalogKey) {
            if sort == .nearest { locationStore.start() }
            await loadCatalog()
        }
        .task(id: criteria.key + "|" + catalog.map { $0.id.uuidString }.joined(separator: ",")) {
            await hydrateFilteredCatalog()
        }
        .onChange(of: sort) { _, value in
            if value == .nearest { locationStore.refresh() }
        }
        .task(id: viewMode == .map
              ? catalogKey + "|map|" + entries.prefix(20)
                  .map { $0.id.uuidString }.joined(separator: ",")
                  + "|filter:\(publicFilter.rawValue)"
              : "") {
            if viewMode == .map { await loadMapRouteGeometry() }
        }
        // All browse layouts now display route maps, so switching between
        // list / compact / premium must not evict already loaded GPS previews.
        .onChange(of: publicFilter) { _, _ in
            // Favorites filter is local; server sorting and pagination persist.
            if viewMode == .map {
                Task { await loadMapRouteGeometry() }
            }
        }
        .onDisappear {
            locationStore.stop()
            RouteMapSnapshotCache.setScrolling(false, owner: snapshotScrollID)
        }
        .sheet(isPresented: $showingCustomLength) { publicCustomLengthSheet }
        .sheet(item: $routeToQuickTrain) { route in
            if quickStartActivity == .walking {
                ATHLTHWalkingRouteQuickTrainSheet(route: route)
            } else {
                ATHLTHRouteQuickTrainSheet(route: route)
            }
        }
        .fullScreenCover(item: $showingMapRoute) { route in
            SavedRouteFullscreenMap(route: route)
        }
    }

    private var databaseHeader: some View {
        HStack(spacing: 10) {
            Text(tr("\(entries.count) routes", "\(entries.count) ruter"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                searchExpanded.toggle()
                if !searchExpanded {
                    routeSearchFocused = false
                    query = ""
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Search routes", "Søk i ruter"))
            ATHLTHRouteBrowseModePicker(
                selection: viewModeBinding,
                columns: $preferredColumns,
                compactHeader: true,
                additionalMenuContent: { AnyView(databaseMenuActions) },
                additionalFilterCount: (lengthFilter == 0 ? 0 : 1) + (sort == .nearest ? 0 : 1) + (criteria.isActive ? 1 : 0)
            )
        }
    }

    private var createRouteLink: some View {
        NavigationLink {
            RunRouteBuilderView(onRouteSaved: {
                didSaveRouteInBuilder = true
            })
            .onDisappear {
                guard didSaveRouteInBuilder else { return }
                didSaveRouteInBuilder = false
                // A newly saved private route will never appear in
                // public search. Reveal it in the owned-route library.
                // Reset any persistent restrictive filters once so the
                // new route is actually visible, newest first.
                UserDefaults.standard.set(
                    "all", forKey: "athlth.routes.picker.visibility.v1"
                )
                UserDefaults.standard.set(
                    0, forKey: "athlth.routes.picker.length.v1"
                )
                UserDefaults.standard.set(
                    "newest", forKey: "athlth.routes.picker.sort.v1"
                )
                selectedCollection = .mine
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(width: 44, height: 44)
                .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                .overlay { Circle().strokeBorder(ATHLTHPlanDesign.outline) }
        }
        .accessibilityLabel(tr("Create route", "Opprett rute"))
    }

    private var databaseFilters: some View {
        VStack(alignment: .leading, spacing: 8) {
            if searchExpanded {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                TextField(tr("Search routes or places", "Søk etter ruter eller steder"),
                          text: $query)
                    .focused($routeSearchFocused)
                    .onAppear { routeSearchFocused = true }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .accessibilityLabel(tr("Clear search", "Tøm søk"))
                }
            }
            .padding(14)
            .background(ATHLTHPlanDesign.surface,
                        in: RoundedRectangle(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .stroke(ATHLTHPlanDesign.outline)
            }

            }

            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PublicRouteBrowseFilter.allCases) { option in
                    Button {
                        publicFilter = publicFilter.toggled(option)
                        lengthFilter = 0
                        sort = .nearest
                    } label: {
                        HStack(spacing: 6) {
                            Label(option.title, systemImage: option.symbol)
                            if publicFilter == option && option != .all {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                        }
                        .athlthLibraryFilterChrome(selected: publicFilter == option)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(publicFilter == option ? [.isSelected] : [])
                }
            }
            .padding(.trailing, 16)
            }
            .padding(.trailing, -16)
            ATHLTHRouteInlineFilters(criteria: $criteria)
                .padding(.trailing, -16)
        }
    }

    @ViewBuilder
    private var databaseMenuActions: some View {
        Menu(tr("Sort by", "Sorter etter")) {
            ForEach(RouteLibrarySort.allCases) { option in
                Button {
                    sort = sort == option ? .nearest : option
                } label: {
                    Label(routeSortLabel(option), systemImage: sort == option ? "checkmark" : "arrow.up.arrow.down")
                }
            }
        }
        Menu(tr("Route length", "Rutelengde")) {
            ForEach(0..<6, id: \.self) { option in
                Button {
                    lengthFilter = lengthFilter == option ? 0 : option
                } label: {
                    Label(catalogLengthLabel(option), systemImage: lengthFilter == option ? "checkmark" : "ruler")
                }
            }
            Button {
                if lengthFilter == 6 { lengthFilter = 0 }
                else { showingCustomLength = true }
            } label: {
                Label(tr("Custom range", "Egendefinert lengde"), systemImage: lengthFilter == 6 ? "checkmark" : "slider.horizontal.3")
            }
        }
        Menu(tr("Estimated running pace", "Estimert løpetempo")) {
            Button {
                manualRunSecondsPerKm = 0
            } label: {
                Label(tr("Automatic / my workouts", "Automatisk / mine økter"), systemImage: manualRunSecondsPerKm == 0 ? "checkmark" : "figure.run")
            }
            ForEach([300, 360, 420, 480], id: \.self) { seconds in
                Button {
                    manualRunSecondsPerKm = manualRunSecondsPerKm == seconds ? 0 : seconds
                } label: {
                    Label("\(seconds / 60):00 min/km", systemImage: manualRunSecondsPerKm == seconds ? "checkmark" : "figure.run")
                }
            }
        }
        Text(tr("Route times are estimates", "Rutetider er estimater"))
        if lengthFilter != 0 || sort != .nearest || publicFilter != .all || criteria.isActive {
            Button {
                publicFilter = .all
                lengthFilter = 0
                criteria = ATHLTHRouteBrowseCriteria()
                sort = .nearest
            } label: {
                Label(tr("Clear filters", "Nullstill filtre"), systemImage: "arrow.counterclockwise")
            }
        }
    }

    private func catalogLengthLabel(_ option: Int) -> String {
        switch option {
        case 1: return "< 3 km"
        case 2: return "3–5 km"
        case 3: return "5–10 km"
        case 4: return "10–20 km"
        case 5: return "20+ km"
        case 6: return String(format: "%.0f–%.0f km", minLength, maxLength)
        default: return tr("All lengths", "Alle lengder")
        }
    }

    private func routeSortLabel(_ value: RouteLibrarySort) -> String {
        switch value {
        case .newest: return tr("Newest", "Nyeste")
        case .nearest: return tr("Nearest route", "Nærmest rute")
        case .shortest: return tr("Shortest", "Korteste")
        case .longest: return tr("Longest", "Lengste")
        case .leastClimbing: return tr("Least climbing", "Minst stigning")
        case .mostClimbing: return tr("Most climbing", "Mest stigning")
        case .name: return "A–Å"
        }
    }

    private var publicCustomLengthSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text(tr("Route length", "Rutelengde"))
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                Text(tr("Choose the range of distances you want to see.",
                        "Velg lengdeintervallet for rutene du vil se."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("From \(Int(minLength)) km", "Fra \(Int(minLength)) km"))
                    Slider(value: $minLength, in: 0...100, step: 1)
                        .tint(ATHLTHTheme.accentDeep)
                        .onChange(of: minLength) { _, value in
                            if value > maxLength { maxLength = value }
                        }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("To \(Int(maxLength)) km", "Til \(Int(maxLength)) km"))
                    Slider(value: $maxLength, in: 0...100, step: 1)
                        .tint(ATHLTHTheme.accentDeep)
                        .onChange(of: maxLength) { _, value in
                            if value < minLength { minLength = value }
                        }
                }
                Spacer()
                Button(tr("Show routes", "Vis ruter")) {
                    if maxLength < minLength { maxLength = minLength }
                    lengthFilter = 6
                    showingCustomLength = false
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(.white)
                .background(ATHLTHPlanDesign.ink,
                            in: RoundedRectangle(cornerRadius: 15))
            }
            .padding(22)
            .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
            .navigationTitle(tr("Filter", "Filter"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("Done", "Ferdig")) {
                        if maxLength < minLength { maxLength = minLength }
                        lengthFilter = 6
                        showingCustomLength = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func recentPace(for activity: WorkoutActivity, fallback: Double) -> Double {
        let paces = health.workouts
            .filter { $0.activity == activity && ($0.distanceMeters ?? 0) >= 1_000 }
            .sorted { $0.startDate > $1.startDate }
            .prefix(10)
            .compactMap { $0.paceMinutesPerKilometer }
            .filter { pace in
                activity == .running ? (pace >= 3 && pace <= 12) : (pace >= 8 && pace <= 22)
            }
            .sorted()
        return paces.count >= 3 ? paces[paces.count / 2] : fallback
    }

    private var walkPaceMinutes: Double { recentPace(for: .walking, fallback: 12) }
    private var runPaceMinutes: Double {
        manualRunSecondsPerKm > 0
            ? Double(manualRunSecondsPerKm) / 60
            : recentPace(for: .running, fallback: 6)
    }

    private func estimatedDuration(kilometers: Double, paceMinutes: Double) -> String {
        let minutes = max(1, Int((kilometers * paceMinutes).rounded()))
        if minutes >= 60 {
            let hours = minutes / 60
            let remainder = minutes % 60
            return remainder == 0 ? "\(hours) t" : "\(hours) t \(remainder) min"
        }
        return "\(minutes) min"
    }

    private func publicRouteMetric(value: String, caption: String, icon: String) -> some View {
        VStack(spacing: 5) {
            Label(caption, systemImage: icon)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    private func publicStartDistance(for route: TrainingRoute) -> Double? {
        guard let current = locationStore.location,
              let start = route.coordinates.min(by: { $0.sequence < $1.sequence })?.coordinate
        else { return nil }
        return current.distance(
            from: CLLocation(latitude: start.latitude, longitude: start.longitude)
        ) / 1_000
    }

    private func authorLabel(for entry: RouteLibraryEntry) -> String {
        if let friend = social.mutualFollows.first(where: { $0.userID == entry.ownerID }) {
            return friend.resolvedName
        }
        return tr("Public", "Offentlig")
    }

    /// Compact image-first route tile for 2/3-column iPhone grids and
    /// wider iPad collections. Full metrics and actions remain in Details.
    private func catalogSourceTitle(_ entry: RouteLibraryEntry) -> String {
        if entry.isFriendsOnly {
            return tr("Mutual friend", "Gjensidig venn")
        }
        if entry.isPublicTrail {
            return tr("Public trail", "Offentlig turrute")
        }
        return tr("Public route", "Offentlig rute")
    }

    private func catalogSourceSymbol(_ entry: RouteLibraryEntry) -> String {
        if entry.isFriendsOnly { return "person.2.fill" }
        return entry.isPublicTrail ? "figure.hiking" : "point.topleft.down.to.point.bottomright.curvepath"
    }

    /// Real route geometry in the catalog. The thumbnail immediately draws
    /// the GPS track offline, then resolves the cached MapKit image after
    /// scrolling stops. The metadata-only catalog still loads quickly.
    private func databaseRoutePreview(
        _ entry: RouteLibraryEntry,
        height: CGFloat,
        radius: CGFloat = 12
    ) -> some View {
        Group {
            if let route = hydratedRoutes[entry.id],
               route.coordinates.count >= 2 {
                RouteMapSnapshotThumbnail(
                    route: route,
                    height: height,
                    allowsLiveSnapshot: !routeCardsScrolling
                )
            } else {
                ZStack {
                    ATHLTHPlanDesign.selectedSurface
                    VStack(spacing: 5) {
                        if loadingDetails.contains(entry.id) {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "map")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Text(tr(
                            "Route map preview", "Forhåndsvisning av rutekart"
                        ))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }
                    .padding(5)
                }
                .frame(height: height)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .task(id: entry.id) {
            await loadRouteDetail(entry.id)
        }
        .accessibilityLabel(tr(
            "Route map preview for \(entry.title)",
            "Rutekart for \(entry.title)"
        ))
    }

    private func selectPublicRoute(_ route: TrainingRoute) {
        guard let onSelect else { return }
        if let local = session.savedRoutes.first(where: { $0.id == route.id || $0.sharedSourceRouteID == route.id }) {
            onSelect(local)
        } else {
            session.saveSharedRoute(route, sourceOwnerID: route.ownerID, sourceRouteID: route.id)
            if let local = session.savedRoutes.first(where: { $0.sharedSourceRouteID == route.id }) {
                onSelect(local)
            }
        }
    }

    private func publicSelectionButton(_ entry: RouteLibraryEntry) -> some View {
        Button {
            guard let route = hydratedRoutes[entry.id] else { return }
            markRecent(entry)
            selectPublicRoute(route)
        } label: {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 38, height: 42)
        }
        .buttonStyle(.plain)
        .disabled(hydratedRoutes[entry.id] == nil)
        .accessibilityLabel(tr("Use route", "Bruk rute"))
    }

    private func databaseCompactTile(_ entry: RouteLibraryEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHStudioLibraryDetailLink(id: entry.id.uuidString) {
                RouteLibraryDetailLoader(
                    routeID: entry.id,
                    sourceType: entry.sourceType ?? "community",
                    ghostCompetitionSetup: ghostCompetitionSetup
                )
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    databaseRoutePreview(entry, height: 100, radius: 11)

                    Text(entry.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(String(format: "%.1f km", entry.distanceKilometers))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { markRecent(entry) })

            HStack(spacing: 6) {
                if let climb = entry.elevationGainMeters {
                    Label("\(Int(climb.rounded())) hm", systemImage: "mountain.2")
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .lineLimit(1)
                } else {
                    Text(catalogSourceTitle(entry))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if onSelect != nil { publicSelectionButton(entry) }
                LibraryFavoriteButton(
                    kind: .route,
                    itemID: entry.id.uuidString,
                    title: entry.title,
                    subtitle: String(format: "%.1f km", entry.distanceKilometers),
                    icon: "map.fill"
                )
            }
        }
        .padding(10)
        .background(.white, in: RoundedRectangle(cornerRadius: 17))
        .overlay {
            RoundedRectangle(cornerRadius: 17)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.70), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
    }

    private func databasePremiumCard(_ entry: RouteLibraryEntry) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Group {
                if let route = hydratedRoutes[entry.id] {
                    Button {
                        markRecent(entry)
                        showingMapRoute = route
                    } label: {
                        ZStack(alignment: .bottomTrailing) {
                            RouteMapSnapshotThumbnail(
                                route: route, height: 190,
                                allowsLiveSnapshot: !routeCardsScrolling
                            )
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 17))
                            Label(tr("Explore", "Utforsk"),
                                  systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(.regularMaterial, in: Capsule())
                                .padding(10)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Explore map for \(entry.title)",
                                           "Utforsk kart for \(entry.title)"))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 17)
                            .fill(ATHLTHPlanDesign.selectedSurface)
                        VStack(spacing: 6) {
                            Image(systemName: "map")
                                .font(.title2)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            Text(tr("Loading route preview", "Henter rutekart"))
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    .frame(height: 190)
                }
            }
            .task(id: entry.id) { await loadRouteDetail(entry.id) }

            HStack(alignment: .top, spacing: 10) {
                ATHLTHStudioLibraryDetailLink(id: entry.id.uuidString) {
                    RouteLibraryDetailLoader(
                        routeID: entry.id,
                        sourceType: entry.sourceType ?? "community",
                        ghostCompetitionSetup: ghostCompetitionSetup
                    )
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.title)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        let endpoints = [entry.startName, entry.endName]
                            .compactMap { $0 }
                            .filter { !$0.isEmpty }
                        if !endpoints.isEmpty {
                            Text(endpoints.joined(separator: " → "))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                LibraryFavoriteButton(
                    kind: .route,
                    itemID: entry.id.uuidString,
                    title: entry.title,
                    subtitle: String(format: "%.1f km", entry.distanceKilometers),
                    icon: "map.fill"
                )
                Menu {
                    if hydratedRoutes[entry.id] != nil {
                        NavigationLink {
                            ChallengeCreationView(preselectedRouteID: entry.id)
                        } label: {
                            Label(tr("Create challenge", "Opprett utfordring"),
                                  systemImage: "trophy.fill")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 36, height: 36)
                        .background(ATHLTHPlanDesign.warmSurface, in: Circle())
                }
            }

            HStack(spacing: 7) {
                Label(authorLabel(for: entry),
                      systemImage: publicFilter == .friends
                          ? "person.2.fill" : "globe.europe.africa.fill")
                if let route = hydratedRoutes[entry.id],
                   let proximity = publicStartDistance(for: route) {
                    Label(String(format: "%.1f km %@", proximity,
                                 tr("to start", "til start")),
                          systemImage: "location")
                }
                if let climb = entry.elevationGainMeters {
                    Label("\(Int(climb.rounded())) hm", systemImage: "mountain.2")
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            ATHLTHRouteMetricRibbon(
                kilometers: entry.distanceKilometers,
                estimatedWalk: estimatedDuration(
                    kilometers: entry.distanceKilometers,
                    paceMinutes: walkPaceMinutes
                ),
                estimatedRun: estimatedDuration(
                    kilometers: entry.distanceKilometers,
                    paceMinutes: runPaceMinutes
                )
            )

            HStack(spacing: 12) {
                ATHLTHStudioLibraryDetailLink(id: entry.id.uuidString) {
                    RouteLibraryDetailLoader(
                        routeID: entry.id,
                        sourceType: entry.sourceType ?? "community",
                        ghostCompetitionSetup: ghostCompetitionSetup
                    )
                } label: {
                    Label(tr("Details", "Detaljer"), systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .simultaneousGesture(TapGesture().onEnded {
                    markRecent(entry)
                })
                Button {
                    guard let route = hydratedRoutes[entry.id] else { return }
                    markRecent(entry)
                    if onSelect != nil { selectPublicRoute(route) }
                    else { routeToQuickTrain = route }
                } label: {
                    Label(onSelect != nil ? tr("Use route", "Bruk rute") : tr("Start workout", "Start økt"),
                          systemImage: onSelect != nil ? "checkmark.circle" : "figure.run")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(ATHLTHPlanDesign.ink,
                                    in: RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)
                .disabled(hydratedRoutes[entry.id] == nil)
                .opacity(hydratedRoutes[entry.id] == nil ? 0.45 : 1)
            }
        }
        .padding(12)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.70), lineWidth: 0.8)
        }
    }

    private func databaseCompactRow(_ entry: RouteLibraryEntry) -> some View {
        HStack(spacing: 10) {
            ATHLTHStudioLibraryDetailLink(id: entry.id.uuidString) {
                RouteLibraryDetailLoader(
                    routeID: entry.id,
                    sourceType: entry.sourceType ?? "community",
                    ghostCompetitionSetup: ghostCompetitionSetup
                )
            } label: {
                HStack(spacing: 10) {
                    databaseRoutePreview(entry, height: 82, radius: 12)
                        .frame(width: 104)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(2)
                        HStack(spacing: 7) {
                            Text(String(format: "%.1f km", entry.distanceKilometers))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            if let climb = entry.elevationGainMeters {
                                Text("· \(Int(climb.rounded())) hm")
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        Text(catalogSourceTitle(entry))
                            .font(.caption2)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            .buttonStyle(.plain)
            if onSelect != nil { publicSelectionButton(entry) }
            LibraryFavoriteButton(
                kind: .route, itemID: entry.id.uuidString,
                title: entry.title,
                subtitle: String(format: "%.1f km", entry.distanceKilometers),
                icon: "map.fill"
            )
        }
        .padding(11)
        .athlthPlanCard()
    }

    private var databaseMap: some View {
        VStack(alignment: .leading, spacing: 9) {
            let routes = entries.prefix(20).compactMap { hydratedRoutes[$0.id] }
            if routes.isEmpty {
                ProgressView(tr("Loading route map…", "Henter rutekart …"))
                    .frame(maxWidth: .infinity, minHeight: 250)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 17))
            } else {
                SavedRouteOverviewMap(routes: routes) { route in
                    showingMapRoute = route
                }
                .frame(height: 310)
                .clipShape(RoundedRectangle(cornerRadius: 19))
            }
            Text(tr(
                "Map displays up to 20 currently loaded routes. The list below shows every filtered result.",
                "Kartet viser inntil 20 innlastede ruter. Listen under viser alle filtrerte treff."))
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    @MainActor
    private func loadRouteDetail(_ id: UUID) async {
        guard selectedCollection == .athlth,
              hydratedRoutes[id] == nil,
              !loadingDetails.contains(id),
              let entry = catalog.first(where: { $0.id == id })
        else { return }
        let requestedAccount = session.profile.userID
        // Compact four-column browsing can expose many thumbnails at once.
        // Limit GPS-data requests just as the existing map snapshot renderer
        // limits MapKit work. Cancel offscreen queued requests immediately.
        while loadingDetails.count >= 3 {
            guard !Task.isCancelled,
                  selectedCollection == .athlth,
                  session.profile.userID == requestedAccount else { return }
            do {
                try await Task.sleep(for: .milliseconds(80))
            } catch {
                return
            }
        }
        guard !Task.isCancelled,
              selectedCollection == .athlth,
              session.profile.userID == requestedAccount,
              hydratedRoutes[id] == nil,
              !loadingDetails.contains(id),
              catalog.contains(where: { $0.id == id }) else { return }
        loadingDetails.insert(id)
        defer { loadingDetails.remove(id) }

        do {
            let resolved: TrainingRoute?
            var trailMetadata: PublicTrailRecord?
            if entry.isPublicTrail {
                let trail = try await SupabasePublicTrailDiscoveryService().fetch(id: id)
                trailMetadata = trail
                resolved = trail?.trainingRoute
            } else {
                let record: CommunityRouteRecord = try await SupabaseEnvironment.client
                    .from("community_routes").select()
                    .eq("id", value: id).single().execute().value
                resolved = record.trainingRoute
            }
            guard !Task.isCancelled,
                  session.profile.userID == requestedAccount,
                  selectedCollection == .athlth,
                  catalog.contains(where: { $0.id == id })
            else { return }
            if let resolved { hydratedRoutes[id] = resolved }
            if let trailMetadata { hydratedTrailMetadata[id] = trailMetadata }
        } catch {
            // A route may be removed, or its friends-only permission revoked.
        }
    }

    @MainActor
    private func hydrateFilteredCatalog() async {
        guard selectedCollection == .athlth, criteria.needsGeometry else {
            filteringGeometry = false
            return
        }
        let key = criteria.key
        let account = session.profile.userID
        let candidates = catalog.filter { entry in
            criteria.length?.matches(entry.distanceKilometers) ?? true
        }
        filteringGeometry = true
        defer { if criteria.key == key && session.profile.userID == account { filteringGeometry = false } }
        // Fetch details only for the currently loaded catalog pages when a
        // surface or shape filter explicitly needs them. The normal list
        // stays metadata-only and continues using lazy thumbnail loading.
        for entry in candidates where hydratedRoutes[entry.id] == nil {
            guard !Task.isCancelled, criteria.key == key, session.profile.userID == account else { return }
            await loadRouteDetail(entry.id)
        }
    }

    @MainActor
    private func loadMapRouteGeometry() async {
        // Map is explicit opt-in. Fetch at most 20 full routes, separated by
        // canonical table; browse cards never download GPS or MapKit images.
        guard viewMode == .map, !Task.isCancelled, !criteria.needsGeometry else { return }
        let visible = Array(entries.prefix(20))
        let ids = Set(visible.map(\.id))
        // Release any previous map's geometry after filtering or sorting.
        hydratedRoutes = hydratedRoutes.filter { ids.contains($0.key) }
        hydratedTrailMetadata = hydratedTrailMetadata.filter { ids.contains($0.key) }

        let communityIDs = visible.filter {
            !$0.isPublicTrail && hydratedRoutes[$0.id] == nil
        }.map(\.id)
        let trailIDs = visible.filter {
            $0.isPublicTrail && hydratedRoutes[$0.id] == nil
        }.map(\.id)

        if !communityIDs.isEmpty {
            do {
                let records: [CommunityRouteRecord] = try await SupabaseEnvironment.client
                    .from("community_routes").select()
                    .in("id", values: communityIDs.map(\.uuidString))
                    .execute().value
                guard !Task.isCancelled, viewMode == .map else { return }
                for record in records where ids.contains(record.id) {
                    hydratedRoutes[record.id] = record.trainingRoute
                }
            } catch {
                // Existing catalogue entries still navigate to a protected detail.
            }
        }
        if !trailIDs.isEmpty {
            do {
                let records: [PublicTrailRecord] = try await SupabaseEnvironment.client
                    .from("public_trails").select()
                    .in("id", values: trailIDs.map(\.uuidString))
                    .execute().value
                guard !Task.isCancelled, viewMode == .map else { return }
                for record in records where ids.contains(record.id) && record.isUsable {
                    hydratedRoutes[record.id] = record.trainingRoute
                    hydratedTrailMetadata[record.id] = record
                }
            } catch {
                // Indexed trails may have been removed or refreshed meanwhile.
            }
        }
    }

    private var mineFilterCard: some View {
        ATHLTHCard {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(
                        ATHLTHLocalization.string(
                            "Sort by"
                        )
                    )
                    .font(.body)

                    Spacer()

                    Picker(
                        "Sort by",
                        selection: $sort
                    ) {
                        ForEach(
                            RouteLibrarySort
                                .allCases
                        ) { option in
                            Text(
                                option.rawValue
                            )
                            .tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(
                        ATHLTHTheme
                            .accentDeep
                    )
                }
                .padding(.vertical, 2)

                Divider()
                    .padding(.vertical, 12)

                HStack(spacing: 12) {
                    Text(
                        ATHLTHLocalization.string(
                            "Route length"
                        )
                    )

                    Spacer()

                    Picker(
                        "Route length",
                        selection:
                            $lengthFilter
                    ) {
                        Text("Any length")
                            .tag(0)
                        Text("Under 5 km")
                            .tag(1)
                        Text("5–10 km")
                            .tag(2)
                        Text("10–21.1 km")
                            .tag(3)
                        Text("21.1 km and more")
                            .tag(4)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(
                        ATHLTHTheme
                            .accentDeep
                    )
                }

                Divider()
                    .padding(.vertical, 12)

                Toggle(
                    isOn:
                        $favoritesOnly
                ) {
                    Label(
                        ATHLTHLocalization.string(
                            "Favorites only"
                        ),
                        systemImage:
                            "star.fill"
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .accentDeep
                    )
                }
                .tint(
                    ATHLTHTheme.vitality
                )

                if sort == .nearest {
                    Divider()
                        .padding(.vertical, 12)

                    VStack(
                        alignment: .leading,
                        spacing: 8
                    ) {
                        if locationStore
                            .isUpdating {
                            ProgressView(
                                "Finding your location…"
                            )
                        } else if locationStore
                            .location == nil {
                            Text(
                                "Location is unavailable. Routes are shown by name until your position is available."
                            )
                            .font(.caption)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )

                            Button(
                                "Use my location"
                            ) {
                                locationStore
                                    .refresh()
                            }
                            .font(
                                .subheadline
                                    .weight(
                                        .semibold
                                    )
                            )
                        }

                        Text(
                            "Nearest is the straight-line distance to the route's centre, not travel distance to its start."
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                    }
                }
            }
        }
        .athlthLightweightCardChrome()
    }

    @ViewBuilder
    private func routeRow(
        _ entry: RouteLibraryEntry
    ) -> some View {
        if source == .mine,
           let route =
                session.savedRoutes
                    .first(
                        where: {
                            $0.id ==
                            entry.id
                        }
                    ) {
            mineRouteCard(
                entry: entry,
                route: route
            )
            .listRowInsets(
                EdgeInsets(
                    top: 8,
                    leading: 16,
                    bottom: 8,
                    trailing: 16
                )
            )
            .listRowBackground(
                Color.clear
            )
            .listRowSeparator(
                .hidden
            )
        } else {
            databaseRouteRow(
                entry
            )
        }
    }

    private func mineRouteCard(
        entry: RouteLibraryEntry,
        route: TrainingRoute
    ) -> some View {
        ATHLTHCard {
            ZStack(
                alignment: .topTrailing
            ) {
                ATHLTHStudioLibraryDetailLink(id: route.id.uuidString) {
                    RouteDetailView(
                        route: route,
                        ghostCompetitionSetup: ghostCompetitionSetup
                    )
                } label: {
                    VStack(
                        alignment: .leading,
                        spacing: 13
                    ) {
                        RouteMapSnapshotThumbnail(
                            route: route,
                            height: 118
                        )

                        HStack(
                            alignment: .center,
                            spacing: 12
                        ) {
                            VStack(
                                alignment:
                                    .leading,
                                spacing: 5
                            ) {
                                HStack(
                                    spacing: 6
                                ) {
                                    Image(
                                        systemName:
                                            "figure.run"
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .vitality
                                    )

                                    Text(
                                        "ROUTE"
                                    )
                                    .font(
                                        .caption2
                                            .weight(
                                                .bold
                                            )
                                    )
                                    .tracking(1.2)
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .mutedText
                                    )
                                }

                                Text(
                                    entry.title
                                )
                                .font(
                                    .headline
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .primaryText
                                )
                                .lineLimit(2)

                                HStack(
                                    spacing: 8
                                ) {
                                    Text(
                                        settings
                                            .measurementPreference
                                            .distance(
                                                fromKilometers:
                                                    entry
                                                        .distanceKilometers
                                            )
                                    )

                                    if let elevation =
                                            entry
                                                .elevationGainMeters {
                                        Text("·")
                                        Text(
                                            ATHLTHLocalization
                                                .format(
                                                    "%d m ascent",
                                                    Int(
                                                        elevation
                                                    )
                                                )
                                        )
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )

                                if let start =
                                        entry.startName,
                                   !start.isEmpty {
                                    Text(start)
                                        .font(
                                            .caption
                                        )
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .mutedText
                                        )
                                        .lineLimit(1)
                                }

                                if sort == .nearest,
                                   let distance =
                                        entry.distance(
                                            from:
                                                locationStore
                                                    .location
                                        ) {
                                    Label(
                                        ATHLTHLocalization
                                            .format(
                                                "%@ away",
                                                settings
                                                    .measurementPreference
                                                    .distance(
                                                        fromKilometers:
                                                            distance
                                                    )
                                            ),
                                        systemImage:
                                            "location"
                                    )
                                    .font(
                                        .caption
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .vitality
                                    )
                                }
                            }

                            Spacer(
                                minLength: 8
                            )

                            Image(
                                systemName:
                                    "chevron.right"
                            )
                            .font(
                                .subheadline
                                    .weight(
                                        .bold
                                    )
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                                    .opacity(0.65)
                            )
                        }
                    }
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    TapGesture()
                        .onEnded {
                            markRecent(
                                entry
                            )
                        }
                )

                LibraryFavoriteButton(
                    kind: .route,
                    itemID:
                        entry.id
                            .uuidString,
                    title:
                        entry.title,
                    subtitle:
                        settings
                            .measurementPreference
                            .distance(
                                fromKilometers:
                                    entry
                                        .distanceKilometers
                            ),
                    icon: "map.fill"
                )
                .padding(10)
            }
        }
        .athlthLightweightCardChrome()
    }

    private func databaseRouteRow(
        _ entry: RouteLibraryEntry
    ) -> some View {
        HStack(spacing: 8) {
            ATHLTHStudioLibraryDetailLink(id: entry.id.uuidString) {
                RouteLibraryDetailLoader(
                    routeID: entry.id,
                    sourceType: entry.sourceType ?? "community",
                    ghostCompetitionSetup: ghostCompetitionSetup
                )
            } label: {
                VStack(
                    alignment: .leading,
                    spacing: 5
                ) {
                    Text(entry.title)
                        .font(.headline)

                    HStack(spacing: 10) {
                        Text(
                            settings
                                .measurementPreference
                                .distance(
                                    fromKilometers:
                                        entry
                                            .distanceKilometers
                                )
                        )

                        if let elevation =
                                entry
                                    .elevationGainMeters {
                            Text(
                                ATHLTHLocalization
                                    .format(
                                        "%d m ascent",
                                        Int(
                                            elevation
                                        )
                                    )
                            )
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )

                    if let start =
                            entry.startName,
                       !start.isEmpty {
                        Text(start)
                            .font(.caption)
                            .foregroundStyle(
                                .secondary
                            )
                    }

                    if sort == .nearest,
                       let distance =
                            entry.distance(
                                from:
                                    locationStore
                                        .location
                            ) {
                        Label(
                            ATHLTHLocalization
                                .format(
                                    "%@ away",
                                    settings
                                        .measurementPreference
                                        .distance(
                                            fromKilometers:
                                                distance
                                        )
                                ),
                            systemImage:
                                "location"
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme.accent
                        )
                    }
                }
                .padding(.vertical, 5)
            }
            .simultaneousGesture(
                TapGesture()
                    .onEnded {
                        markRecent(
                            entry
                        )
                    }
            )

            LibraryFavoriteButton(
                kind: .route,
                itemID:
                    entry.id.uuidString,
                title: entry.title,
                subtitle:
                    settings
                        .measurementPreference
                        .distance(
                            fromKilometers:
                                entry
                                    .distanceKilometers
                        ),
                icon: "map.fill"
            )
        }
    }

    private func markRecent(
        _ entry: RouteLibraryEntry
    ) {
        recents.markUsed(
            .route,
            itemID:
                entry.id.uuidString,
            title:
                entry.title,
            subtitle:
                settings
                    .measurementPreference
                    .distance(
                        fromKilometers:
                            entry
                                .distanceKilometers
                    ),
            icon: "map.fill"
        )
    }

    @MainActor
    private func loadCatalog(reset: Bool = true) async {
        if !reset && loading { return }
        let requestID = UUID()
        catalogRequestID = requestID
        loading = true
        errorMessage = nil
        // Keep the last successful page visible while refreshing.
        // Replacing it only on success avoids blank-grid flashes.
        let offset = reset ? 0 : catalog.count
        defer { if catalogRequestID == requestID { loading = false } }
        do {
            // The server returns only ~50 small records; no artificial
            // delay is needed before starting the request.
            // The existing server range filter runs before paging; the local
            // predicate also excludes exact upper-bound overlap at 5/10 km.
            let inlineRange: (Double, Double)? = {
                switch criteria.length {
                case .short: return (0, 5)
                case .medium: return (5, 10)
                case .long: return (10, Double.greatestFiniteMagnitude)
                case nil: return nil
                }
            }()
            let params = RouteCatalogSearchParameters(
                p_query: String(committedQuery.prefix(200)),
                p_sort: sort == .nearest && locationStore.location == nil ? "Name A–Z" : sort.rawValue,
                p_length: inlineRange == nil ? lengthFilter : 6,
                p_latitude: locationStore.location?.coordinate.latitude,
                p_longitude: locationStore.location?.coordinate.longitude,
                p_offset: offset,
                p_friends_only: publicFilter == .friends,
                p_min_length: inlineRange?.0 ?? minLength,
                p_max_length: inlineRange?.1 ?? maxLength
            )
            // One RLS-protected 50-item metadata page: public community,
            // indexed trail data, and mutual friends' routes. No polylines
            // or elevation arrays are returned.
            let page: [RouteLibraryEntry] = try await SupabaseEnvironment.client
                .rpc("search_shared_route_library", params: params).execute().value
            try Task.checkCancellation()
            guard catalogRequestID == requestID else { return }
            if reset {
                catalog = page
                // Release GPS geometry from old filtered results while keeping
                // previews for IDs still present in the refreshed catalog.
                let allowedIDs = Set(page.map(\.id))
                hydratedRoutes = hydratedRoutes.filter {
                    allowedIDs.contains($0.key)
                }
                hydratedTrailMetadata = hydratedTrailMetadata.filter { allowedIDs.contains($0.key) }
            } else {
                let existingIDs = Set(catalog.map(\.id))
                catalog.append(contentsOf: page.filter { !existingIDs.contains($0.id) })
            }
            hasMore = page.count == 50
        } catch {
            if !Task.isCancelled && catalogRequestID == requestID {
                errorMessage = error.localizedDescription
            }
        }
    }

}

struct RouteLibraryDetailLoader: View {
    let routeID: UUID
    var sourceType: String = "community"
    var ghostCompetitionSetup = false
    @State private var route: TrainingRoute?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let route {
                RouteDetailView(route: route, ghostCompetitionSetup: ghostCompetitionSetup)
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Route unavailable", systemImage: "map")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await load() } }
                }
            } else {
                ProgressView("Loading route…")
            }
        }
        .task(id: routeID.uuidString + "|" + sourceType) { await load() }
    }

    @MainActor
    private func load() async {
        errorMessage = nil
        route = nil
        do {
            if sourceType == "public_trail" || sourceType == "auto" {
                // Favorites saved in older versions may not carry a source
                // marker. Try the public trails table first, then community.
                let record = try await SupabasePublicTrailDiscoveryService()
                    .fetch(id: routeID)
                try Task.checkCancellation()
                if let record {
                    route = record.trainingRoute
                } else if sourceType == "auto" {
                    let community: CommunityRouteRecord =
                        try await SupabaseEnvironment.client
                        .from("community_routes").select()
                        .eq("id", value: routeID).single().execute().value
                    try Task.checkCancellation()
                    route = community.trainingRoute
                } else {
                    errorMessage = ATHLTHLocalization.choose(
                        english: "This trail is no longer available.",
                        norwegian: "Denne turruten er ikke lenger tilgjengelig."
                    )
                }
            } else {
                // PostgreSQL RLS is rechecked at the time of opening, so
                // revoking a mutual follow immediately revokes friends access.
                let record: CommunityRouteRecord = try await SupabaseEnvironment.client
                    .from("community_routes").select()
                    .eq("id", value: routeID).single().execute().value
                try Task.checkCancellation()
                route = record.trainingRoute
            }
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }
}

private struct RouteLibraryGhostSurfaceModifier:
    ViewModifier {
    let enabled: Bool

    @ViewBuilder
    func body(
        content: Content
    ) -> some View {
        if enabled {
            content
                .listStyle(.plain)
                .scrollContentBackground(
                    .hidden
                )
                .background(
                    LinearGradient(
                        colors: [
                            ATHLTHTheme
                                .canvasTop,
                            ATHLTHTheme
                                .canvasBottom
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                )
        } else {
            content
        }
    }
}

struct RouteCatalogSearchParameters: Encodable {
    let p_query: String
    let p_sort: String
    let p_length: Int
    let p_latitude: Double?
    let p_longitude: Double?
    let p_offset: Int
    let p_friends_only: Bool
    let p_min_length: Double
    let p_max_length: Double
}
