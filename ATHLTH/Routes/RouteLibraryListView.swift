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
                english: "ATHLTH routes", norwegian: "ATHLTH-ruter")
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
    var savingRouteIsOptional = false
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
    // Retained only for the legacy, non-rendered mine helpers below.
    @AppStorage("athlth.routes.picker.runPace.v1")
    private var manualRunSecondsPerKm = 0
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var hasMore = false
    @State private var catalogRequestID = UUID()
    @State private var loadedCatalogKey: String?
    @State private var nextCatalogOffset = 0
    @State private var filterRequestID = UUID()
    @State private var filterRetry = 0
    @State private var filterFailed = false
    @AppStorage("athlth.routes.browse.viewMode.v2")
    private var savedViewMode = ATHLTHRouteBrowseMode.list.rawValue
    @State private var hydratedRoutes: [UUID: TrainingRoute] = [:]
    @State private var hydratedTrailMetadata: [UUID: PublicTrailRecord] = [:]
    @State private var loadingDetails: [UUID: UUID] = [:]
    @State private var addingRouteID: UUID?
    @State private var routeSelectionError: String?
    @State private var showingMapRoute: TrainingRoute?
    @State private var routeToQuickTrain: TrainingRoute?
    @State private var preferredColumns = 0
    @State private var libraryViewWidth: CGFloat = 390
    @State private var routeCardsScrolling = false
    @State private var snapshotScrollID = UUID()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(source: RouteLibrarySource, quickStartActivity: WorkoutKind = .running,
         ghostCompetitionSetup: Bool = false, initialQuery: String = "", savingRouteIsOptional: Bool = false, onSelect: ((TrainingRoute) -> Void)? = nil) {
        self.source = source
        self.savingRouteIsOptional = savingRouteIsOptional
        _query = State(initialValue: initialQuery)
        _committedQuery = State(initialValue: initialQuery)
        _searchExpanded = State(initialValue: !initialQuery.isEmpty)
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

    private var geometryFilterKey: String {
        guard criteria.needsGeometry else { return "" }
        let ids = catalog.map { $0.id.uuidString }.joined(separator: ",")
        return "\(catalogKey)|\(criteria.key)|\(filterRetry)|\(ids)"
    }

    private var entries: [RouteLibraryEntry] {
        guard criteria.isActive else { return catalog }
        return catalog.filter { entry in
            if let length = criteria.length, !length.matches(entry.distanceKilometers) { return false }
            guard criteria.needsGeometry else { return true }
            guard let route = hydratedRoutes[entry.id] else { return false }
            return criteria.matches(route, metadata: hydratedTrailMetadata[entry.id])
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
                SavedRoutesView(onSelect: onSelect, showsFavoritesFilter: false, quickStartActivity: quickStartActivity, savingRouteIsOptional: savingRouteIsOptional)
            case .favorites:
                SavedRoutesView(onSelect: onSelect, showsFavoritesFilter: false, favoritesOnly: true, quickStartActivity: quickStartActivity, savingRouteIsOptional: savingRouteIsOptional)
            }
        }
        .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
        .onChange(of: session.profile.userID) { _, userID in
            // Account changes also matter while Mine or Favorites is open.
            catalogRequestID = UUID()
            loading = false
            loadedCatalogKey = nil
            nextCatalogOffset = 0
            catalog.removeAll()
            hydratedRoutes.removeAll()
            hydratedTrailMetadata.removeAll()
            loadingDetails.removeAll()
            hasMore = false
            errorMessage = nil
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: userID)
        }
    }

    private var routeCollectionPicker: some View {
        ATHLTHLibrarySourcePicker(
            selection: $selectedCollection,
            athlthTitle: "ATHLTH"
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
        let visibleEntries = entries
        let paces = viewMode == .largeCards ? cardPaces : nil
        let walk = paces?.walk ?? 12
        let run = manualRunSecondsPerKm > 0 ? Double(manualRunSecondsPerKm) / 60 : (paces?.run ?? 6)
        let alphabet = ATHLTHLibraryAlphabetLookup(
            items: visibleEntries, id: { $0.id }, title: { $0.title }
        )
        return ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                databaseHeader(count: visibleEntries.count)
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

                if filterFailed && criteria.needsGeometry {
                    Button(tr("Some routes couldn't be checked. Retry", "Noen ruter kunne ikke sjekkes. Prøv igjen")) {
                        filterRetry += 1
                    }
                    .font(.subheadline.weight(.semibold))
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


                if (loading && catalog.isEmpty) || (filteringGeometry && visibleEntries.isEmpty) {
                    ProgressView(tr("Loading routes…", "Henter ruter …"))
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else if visibleEntries.isEmpty && errorMessage == nil && !filterFailed {
                    ContentUnavailableView(
                        tr("No matching routes", "Ingen ruter matcher"),
                        systemImage: "map",
                        description: Text(tr(
                            "Try a different search or adjust your filters.",
                            "Prøv et annet søk eller juster filtrene."))
                    )
                    .padding(.vertical, 20)
                    if lengthFilter != 0 || criteria.isActive || !query.isEmpty {
                        Button(tr("Clear filters", "Nullstill filtre")) {
                            query = ""
                            lengthFilter = 0
                            criteria = ATHLTHRouteBrowseCriteria()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .athlthPlanCard()
                    }
                } else {
                    if viewMode == .map {
                        databaseMap(visibleEntries)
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
                        ForEach(visibleEntries) { entry in
                            Group {
                                switch viewMode {
                                case .cards:
                                    databaseCompactTile(entry)
                                case .largeCards:
                                databasePremiumCard(entry, walk: walk, run: run)
                                case .list, .map:
                                    databaseCompactRow(entry)
                                }
                            }
                            .id(entry.id)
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
            .padding(.leading, 16)
            .padding(.trailing, alphabet.targets.isEmpty ? 16 : 40)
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
        .overlay(alignment: .trailing) {
            if !alphabet.targets.isEmpty {
                ATHLTHExerciseAlphabetIndex(targets: alphabet.targets) { target in
                    proxy.scrollTo(target, anchor: .top)
                }
                .padding(.trailing, 6)
            }
        }
        }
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
            guard loadedCatalogKey != catalogKey || errorMessage != nil else { return }
            await loadCatalog()
        }
        .task(id: geometryFilterKey) {
            await hydrateFilteredCatalog()
        }
        .onChange(of: sort) { _, value in
            if value == .nearest { locationStore.refresh() }
        }
        .task(id: viewMode == .map && !criteria.needsGeometry
              ? catalogKey + "|map|" + visibleEntries.prefix(20)
                  .map { $0.id.uuidString }.joined(separator: ",")
              : "") {
            if viewMode == .map { await loadMapRouteGeometry() }
        }
        .onDisappear {
            locationStore.stop()
            RouteMapSnapshotCache.setScrolling(false, owner: snapshotScrollID)
        }
        .alert(tr("Could not add route", "Kunne ikke legge til ruten"),
               isPresented: Binding(get: { routeSelectionError != nil },
                                    set: { if !$0 { routeSelectionError = nil } })) {
            Button(tr("OK", "OK"), role: .cancel) { routeSelectionError = nil }
        } message: {
            Text(routeSelectionError ?? "")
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

    private func databaseHeader(count: Int) -> some View {
        HStack(spacing: 10) {
            Text(tr("\(count) routes", "\(count) ruter"))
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
                didSaveRouteInBuilder = onSelect == nil
            }, onSavedRoute: onSelect, selectsRouteForWorkout: onSelect != nil, savingRouteIsOptional: savingRouteIsOptional)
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

            ATHLTHRouteInlineFilters(
                criteria: $criteria,
                friendsOnly: nil,
                rangeOption: $lengthFilter, rangeTitle: catalogLengthLabel(lengthFilter),
                editRange: { showingCustomLength = true }
            )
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
        if viewMode == .largeCards {
            Menu(tr("Pace for run estimates", "Løpetempo for tidsanslag")) {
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
        }
        if lengthFilter != 0 || sort != .nearest || criteria.isActive {
            Button {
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
        case .name: return ATHLTHLocalization.choose(english: "A–Z", norwegian: "A–Å")
        }
    }

    private var publicCustomLengthSheet: some View {
        RouteLengthSheet(lower: minLength, upper: maxLength) { lower, upper in
            minLength = lower
            maxLength = upper
            criteria.length = nil
            lengthFilter = 6
        }
    }

    @State private var paceMemo = ATHLTHProjectionMemo<[WorkoutSummary], RouteCardPaces>()
    private var cardPaces: RouteCardPaces {
        let workouts = health.workouts
        return paceMemo.value(for: workouts) { RouteCardPaces(workouts: workouts) }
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
        return entry.isFriendsOnly ? catalogSourceTitle(entry) : tr("Public", "Offentlig")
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
                        if loadingDetails[entry.id] != nil {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "map")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    .padding(5)
                }
                .frame(height: height)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .task(id: routeCardsScrolling ? nil : entry.id) {
            guard !routeCardsScrolling, hydratedRoutes[entry.id] == nil else { return }
            // Ignore transient cells during a flick; explicit selections load immediately.
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            guard !Task.isCancelled else { return }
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

    private func detailSelection(for entry: RouteLibraryEntry) -> ((TrainingRoute) -> Void)? {
        guard onSelect != nil else { return nil }
        return { route in
            markRecent(entry)
            selectPublicRoute(route)
        }
    }

    /// A deliberate add action; simply opening a detail never saves the route.
    private func addPublicRoute(_ entry: RouteLibraryEntry) async {
        guard onSelect != nil, addingRouteID == nil else { return }
        let owner = session.profile.userID
        let key = catalogKey
        addingRouteID = entry.id
        defer { addingRouteID = nil }
        if hydratedRoutes[entry.id] == nil { await loadRouteDetail(entry.id) }
        guard owner == session.profile.userID, key == catalogKey,
              selectedCollection == .athlth, !Task.isCancelled else { return }
        guard let route = hydratedRoutes[entry.id], route.coordinates.count >= 2 else {
            routeSelectionError = tr("The route could not be loaded. Try again or open its details.",
                                     "Ruten kunne ikke hentes. Prøv igjen eller åpne detaljene.")
            return
        }
        markRecent(entry)
        selectPublicRoute(route)
    }

    private func publicAddButton(_ entry: RouteLibraryEntry, compact: Bool = false) -> some View {
        Button {
            Task { await addPublicRoute(entry) }
        } label: {
            ATHLTHRoutePickerAddLabel(compact: compact, loading: addingRouteID == entry.id)
        }
        .buttonStyle(.plain)
        .disabled(addingRouteID != nil)
        .accessibilityLabel(tr("Add \(entry.title) to workout", "Legg til \(entry.title) i økten"))
        .accessibilityIdentifier("athlth-route-picker-add-" + entry.id.uuidString)
    }

    private func databaseCompactTile(_ entry: RouteLibraryEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHRouteLibraryDetailLink(id: entry.id.uuidString, isPicker: onSelect != nil) {
                RouteLibraryDetailLoader(
                    routeID: entry.id,
                    sourceType: entry.sourceType ?? "community",
                    ghostCompetitionSetup: ghostCompetitionSetup,
                    onSelect: detailSelection(for: entry)
                )
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    databaseRoutePreview(entry, height: 122, radius: 15)
                        .accessibilityHidden(true)
                    Text(entry.title)
                        .font(.system(.subheadline, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2, reservesSpace: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    RouteCardNumbers(km: entry.distanceKilometers,
                                     gain: entry.elevationGainMeters ?? hydratedRoutes[entry.id]?.elevationGainMeters)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { markRecent(entry) })

            HStack(spacing: 6) {
                RouteCardTerrain(route: hydratedRoutes[entry.id], metadata: hydratedTrailMetadata[entry.id],
                                 fallback: catalogSourceTitle(entry))
                if onSelect == nil {
                    LibraryFavoriteButton(
                        kind: .route,
                        itemID: entry.id.uuidString,
                        title: entry.title,
                        subtitle: String(format: "%.1f km", entry.distanceKilometers),
                        icon: "map.fill"
                    )
                }
            }
            if onSelect != nil { publicAddButton(entry, compact: true) }
        }
        .routeLibrarySurface()
    }

    private func databasePremiumCard(_ entry: RouteLibraryEntry, walk: Double, run: Double) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Group {
                if let route = hydratedRoutes[entry.id], route.coordinates.count >= 2 {
                    Button {
                        markRecent(entry)
                        showingMapRoute = route
                    } label: {
                        RouteCardMapHeader(route: route, scrolling: routeCardsScrolling,
                                           proximity: publicStartDistance(for: route))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Explore map for \(entry.title)",
                                           "Utforsk kart for \(entry.title)"))
                } else {
                    databaseRoutePreview(entry, height: 208, radius: 17)
                }
            }

            HStack(alignment: .top, spacing: 10) {
                ATHLTHRouteLibraryDetailLink(id: entry.id.uuidString, isPicker: onSelect != nil) {
                    RouteLibraryDetailLoader(
                        routeID: entry.id,
                        sourceType: entry.sourceType ?? "community",
                        ghostCompetitionSetup: ghostCompetitionSetup,
                        onSelect: detailSelection(for: entry)
                    )
                } label: {
                    RouteCardHeading(title: entry.title, start: entry.startName, finish: entry.endName, large: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Open route details", "Åpne rutedetaljer"))
                .simultaneousGesture(TapGesture().onEnded { markRecent(entry) })

                if onSelect == nil {
                    LibraryFavoriteButton(
                        kind: .route,
                        itemID: entry.id.uuidString,
                        title: entry.title,
                        subtitle: String(format: "%.1f km", entry.distanceKilometers),
                        icon: "map.fill"
                    )
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                RouteCardTerrain(route: hydratedRoutes[entry.id], metadata: hydratedTrailMetadata[entry.id],
                                 fallback: catalogSourceTitle(entry), expanded: true)
                HStack(spacing: 10) {
                    Label(entry.isPublicTrail ? catalogSourceTitle(entry) : authorLabel(for: entry),
                          systemImage: entry.isFriendsOnly ? "person.2" : "globe.europe.africa")
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let climb = RouteCardPresentation.climb(entry.elevationGainMeters ?? hydratedRoutes[entry.id]?.elevationGainMeters) {
                        Label(climb, systemImage: "mountain.2").monospacedDigit()
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            ATHLTHRouteMetricRibbon(kilometers: entry.distanceKilometers,
                estimatedWalk: RouteCardPresentation.duration(entry.distanceKilometers, pace: walk),
                estimatedRun: RouteCardPresentation.duration(entry.distanceKilometers, pace: run))

            HStack(spacing: 12) {
                if onSelect == nil {
                    NavigationLink {
                        ChallengeCreationView(preselectedRouteID: entry.id)
                    } label: {
                        Label(tr("Challenge", "Utfordre"), systemImage: "trophy")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(ATHLTHPlanDesign.warmSurface, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                    .disabled(hydratedRoutes[entry.id] == nil)
                    Button {
                        guard let route = hydratedRoutes[entry.id] else { return }
                        markRecent(entry)
                        routeToQuickTrain = route
                    } label: {
                        Label(tr("Start workout", "Start økt"), systemImage: quickStartActivity == .walking ? "figure.walk" : "figure.run")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(ATHLTHPlanDesign.ink,
                                        in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                    .disabled((hydratedRoutes[entry.id]?.coordinates.count ?? 0) < 2)
                    .opacity((hydratedRoutes[entry.id]?.coordinates.count ?? 0) < 2 ? 0.45 : 1)
                } else {
                    publicAddButton(entry, compact: true)
                }
            }
        }
        .routeLibrarySurface(inset: 12)
    }

    private func databaseCompactRow(_ entry: RouteLibraryEntry) -> some View {
        let narrow = dynamicTypeSize.isAccessibilitySize || libraryViewWidth < 355
        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 11))
        return HStack(spacing: 6) {
            ATHLTHRouteLibraryDetailLink(id: entry.id.uuidString, isPicker: onSelect != nil) {
                RouteLibraryDetailLoader(
                    routeID: entry.id,
                    sourceType: entry.sourceType ?? "community",
                    ghostCompetitionSetup: ghostCompetitionSetup,
                    onSelect: detailSelection(for: entry)
                )
            } label: {
                layout {
                    databaseRoutePreview(entry, height: 104, radius: 15)
                        .frame(width: narrow ? nil : 108)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        RouteCardHeading(title: entry.title, start: entry.startName, finish: entry.endName)
                        RouteCardNumbers(km: entry.distanceKilometers,
                                         gain: entry.elevationGainMeters ?? hydratedRoutes[entry.id]?.elevationGainMeters)
                        RouteCardTerrain(route: hydratedRoutes[entry.id], metadata: hydratedTrailMetadata[entry.id],
                                         fallback: catalogSourceTitle(entry))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { markRecent(entry) })
            if onSelect != nil {
                publicAddButton(entry)
            } else {
                LibraryFavoriteButton(
                    kind: .route, itemID: entry.id.uuidString,
                    title: entry.title,
                    subtitle: String(format: "%.1f km", entry.distanceKilometers),
                    icon: "map.fill"
                )
            }
        }
        .routeLibrarySurface()
    }

    private func databaseMap(_ entries: [RouteLibraryEntry]) -> some View {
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
              let entry = catalog.first(where: { $0.id == id })
        else { return }
        let requestedAccount = session.profile.userID
        // Compact four-column browsing can expose many thumbnails at once.
        // Limit GPS-data requests just as the existing map snapshot renderer
        // limits MapKit work. Cancel offscreen queued requests immediately.
        // A replacement thumbnail or Add action can outlive a cancelled fetch.
        while loadingDetails.count >= 3 || loadingDetails[id] != nil {
            guard !Task.isCancelled,
                  selectedCollection == .athlth,
                  hydratedRoutes[id] == nil,
                  catalog.contains(where: { $0.id == id }),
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
              catalog.contains(where: { $0.id == id }) else { return }
        let token = UUID()
        loadingDetails[id] = token
        defer { if loadingDetails[id] == token { loadingDetails[id] = nil } }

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
                  loadingDetails[id] == token,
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
        guard !Task.isCancelled else { return }
        let token = UUID()
        filterRequestID = token
        filterFailed = false
        filteringGeometry = false
        guard selectedCollection == .athlth, criteria.needsGeometry,
              loadedCatalogKey == catalogKey else { return }
        let key = catalogKey
        let candidates = catalog.filter { entry in
            hydratedRoutes[entry.id] == nil && (criteria.length?.matches(entry.distanceKilometers) ?? true)
        }
        filteringGeometry = true
        defer { if filterRequestID == token { filteringGeometry = false } }
        // Use the same bounded GPS batches as the map, only for explicit filters.
        for start in stride(from: 0, to: candidates.count, by: 20) {
            guard !Task.isCancelled, filterRequestID == token, catalogKey == key,
                  selectedCollection == .athlth else { return }
            let batch = Array(candidates.dropFirst(start).prefix(20))
            if !(await loadGeometryBatch(batch)) {
                if !Task.isCancelled, filterRequestID == token, catalogKey == key { filterFailed = true }
                return
            }
        }
    }

    @MainActor
    private func loadMapRouteGeometry() async {
        guard viewMode == .map, !Task.isCancelled, !criteria.needsGeometry,
              loadedCatalogKey == catalogKey else { return }
        let visible = Array(entries.prefix(20))
        let ids = Set(visible.map(\.id))
        // Release any previous map's geometry after filtering or sorting.
        hydratedRoutes = hydratedRoutes.filter { ids.contains($0.key) }
        hydratedTrailMetadata = hydratedTrailMetadata.filter { ids.contains($0.key) }
        _ = await loadGeometryBatch(visible)
    }

    @MainActor
    private func loadGeometryBatch(_ visible: [RouteLibraryEntry]) async -> Bool {
        var success = true
        let key = catalogKey
        let ids = Set(visible.map(\.id))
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
                guard !Task.isCancelled, selectedCollection == .athlth,
                      catalogKey == key, loadedCatalogKey == key else { return false }
                for record in records where ids.contains(record.id) {
                    hydratedRoutes[record.id] = record.trainingRoute
                }
            } catch {
                success = false
            }
        }
        if !trailIDs.isEmpty && !Task.isCancelled {
            do {
                let records: [PublicTrailRecord] = try await SupabaseEnvironment.client
                    .from("public_trails").select()
                    .in("id", values: trailIDs.map(\.uuidString))
                    .execute().value
                guard !Task.isCancelled, selectedCollection == .athlth,
                      catalogKey == key, loadedCatalogKey == key else { return false }
                for record in records where ids.contains(record.id) && record.isUsable {
                    hydratedRoutes[record.id] = record.trainingRoute
                    hydratedTrailMetadata[record.id] = record
                }
            } catch {
                success = false
            }
        }
        return success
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
        guard !Task.isCancelled, selectedCollection == .athlth else { return }
        let key = catalogKey
        if !reset {
            guard !loading, hasMore, loadedCatalogKey == key else { return }
        } else if loadedCatalogKey != key {
            loadedCatalogKey = nil
            nextCatalogOffset = 0
            hasMore = false
            catalog.removeAll()
            hydratedRoutes.removeAll()
            hydratedTrailMetadata.removeAll()
        }
        let requestID = UUID()
        catalogRequestID = requestID
        loading = true
        errorMessage = nil
        // Keep the last successful page visible while refreshing.
        // Replacing it only on success avoids blank-grid flashes.
        let offset = reset ? 0 : nextCatalogOffset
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
                p_friends_only: false,
                p_min_length: inlineRange?.0 ?? minLength,
                p_max_length: inlineRange?.1 ?? maxLength
            )
            // ATHLTH catalogue only: indexed trails, no user-created
            // community routes. No polylines or elevation arrays are returned.
            let page: [RouteLibraryEntry] = try await SupabaseEnvironment.client
                .rpc("search_athlth_route_library", params: params).execute().value
            try Task.checkCancellation()
            guard catalogRequestID == requestID, key == catalogKey,
                  selectedCollection == .athlth else { return }
            loadedCatalogKey = key
            // A duplicate from a changing page still consumes a server offset.
            nextCatalogOffset = offset + page.count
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
            if !Task.isCancelled && catalogRequestID == requestID && key == catalogKey {
                errorMessage = error.localizedDescription
            }
        }
    }

}

struct RouteLibraryDetailLoader: View {
    let routeID: UUID
    var sourceType: String = "community"
    var ghostCompetitionSetup = false
    var onSelect: ((TrainingRoute) -> Void)? = nil
    var marketplaceRatingAction: (() -> Void)? = nil
    var onMarketplaceDownload: (() -> Void)? = nil
    var marketplaceAccessCheck: (@MainActor () async -> Bool)? = nil
    var marketplaceExtraActions: AnyView? = nil
    @State private var route: TrainingRoute?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let route {
                RouteDetailView(route: route, ghostCompetitionSetup: ghostCompetitionSetup, onSelect: onSelect,
                    marketplaceRatingAction: marketplaceRatingAction, onMarketplaceDownload: onMarketplaceDownload,
                    marketplaceAccessCheck: marketplaceAccessCheck, marketplaceExtraActions: marketplaceExtraActions)
            } else if let errorMessage {
                ContentUnavailableView {
                    Label(ATHLTHLocalization.choose(english: "Route unavailable", norwegian: "Ruten er ikke tilgjengelig"), systemImage: "map")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button(ATHLTHLocalization.choose(english: "Retry", norwegian: "Prøv igjen")) { Task { await load() } }
                }
            } else {
                ProgressView(ATHLTHLocalization.choose(english: "Loading route…", norwegian: "Henter rute …"))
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


/// A route selected from the workout sheet must navigate inside that sheet.
struct ATHLTHRouteLibraryDetailLink<Destination: View, Label: View>: View {
    let id: String
    let isPicker: Bool
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label

    var body: some View {
        if isPicker {
            NavigationLink(destination: destination, label: label)
        } else {
            ATHLTHStudioLibraryDetailLink(id: id) { destination() } label: { label() }
        }
    }
}

/// Same independent add affordance as the exercise picker.
struct ATHLTHRoutePickerAddLabel: View {
    var compact = false
    var loading = false

    private var title: String {
        ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til")
    }

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 4) {
                    symbol
                    Text(title).font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                VStack(spacing: 3) {
                    symbol
                    Text(title).font(.system(size: 10, weight: .semibold))
                }
                .frame(width: 62, height: 53)
            }
        }
        .foregroundStyle(ATHLTHTheme.accentDeep)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(ATHLTHTheme.accent.opacity(0.20), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var symbol: some View {
        if loading {
            ProgressView().controlSize(.small)
        } else {
            Image(systemName: "plus").font(.system(size: 16, weight: .semibold))
        }
    }
}
