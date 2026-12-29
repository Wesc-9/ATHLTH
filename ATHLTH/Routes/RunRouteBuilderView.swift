@preconcurrency import MapKit
import SwiftUI

private struct RunRouteNearbyLine: Identifiable {
    let id: UUID
    let coordinates: [CLLocationCoordinate2D]
    let kind: ATHLTHExploreRouteMapPolicy.BrowseKind
}

struct RunRouteBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.athlthStudioFullscreenEditing) private var studioFullscreenEditing
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var routeDiscovery: RouteDiscoveryStore

    @StateObject private var startSearch = RunRouteLocationSearchModel()
    @StateObject private var endSearch = RunRouteLocationSearchModel()
    @StateObject private var viaSearch = RunRouteLocationSearchModel()
    var initialSearchCenter: CLLocationCoordinate2D? = nil
    /// Called only after a route is saved to the owner's route collection.
    /// Existing builder entry points may omit the callback.
    var onRouteSaved: (() -> Void)? = nil
    var onSavedRoute: ((TrainingRoute) -> Void)? = nil
    /// Opened to pick a route: the main action hands it to the caller.
    var selectsRouteForWorkout = false
    /// The caller can use the route without finding it in the saved routes.
    var savingRouteIsOptional = false
    @State private var savesRouteForLater = false
    @State private var coachRouteForWorkout: TrainingRoute?
    @StateObject private var searchLocation = HomeLocationStore()
    /// Precise one-shot position for the location button in Start and Finish.
    /// `searchLocation` is deliberately coarse and only biases search results.
    @StateObject private var preciseLocation = ChallengeLocationStore()
    @State private var locatingEndpoint: RunRouteMapPointMode?
    @State private var searchMapCenter: CLLocationCoordinate2D?

    @State private var startItem: MKMapItem?
    @State private var endItem: MKMapItem?
    @State private var viaPoints: [RunRouteViaPoint] = []
    @State private var showingViaSearch = false
    @State private var mapPointMode: RunRouteMapPointMode = .automatic
    @State private var mapUndoStack: [RunRouteMapSnapshot] = []
    @State private var mapInitiallyCentered = false
    // Fit the first calculated route once. Subsequent via edits must preserve
    // the athlete's chosen pan and zoom instead of re-centering the map.
    @State private var hasFittedCalculatedRoute = false
    @State private var routeCalculationID = UUID()
    @State private var pendingDirections: MKDirections?
    @State private var pendingRouteSignature: String?
    @State private var builderVisible = false
    @State private var returnOnSamePath = false
    @State private var alternatives: [RunRouteAlternative] = []
    @State private var selectedAlternativeID: UUID?
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var mapLayer: ExploreMapLayer = .standard
    @EnvironmentObject private var publicTrailDiscovery: PublicTrailDiscoveryStore
    @State private var nearbyRegion: MKCoordinateRegion?
    @State private var lastCalculatedSignature = ""

    @State private var title = ""
    @State private var visibility: ProfileVisibility = .publicProfile
    @State private var hideSharedStartNearHome = false
    @State private var hideSharedEndNearHome = false
    @State private var draftSurfaces: [String: Int] = [:]
    @State private var showingRouteMetadataEditor = false
    @State private var isCalculating = false
    @State private var errorMessage: String?
    @State private var savedMessage: String?
    @State private var isSavingRoute = false
    @State private var completedSave: TrainingRoute?
    @State private var showingCoachRouteGenerator = false
    @State private var routeToTrain: TrainingRoute?
    @State private var routeToSchedule: TrainingRoute?

    private var selectedAlternative: RunRouteAlternative? {
        guard let outbound = alternatives.first(where: { $0.id == selectedAlternativeID })
        else { return nil }
        guard returnOnSamePath, outbound.coordinates.count >= 2 else { return outbound }
        // A → B → A: retrace the *same verified walking path*, rather than
        // drawing an unvalidated straight line or inventing a new road.
        return RunRouteAlternative(
            name: outbound.name,
            distanceMeters: outbound.distanceMeters * 2,
            expectedTravelTime: outbound.expectedTravelTime * 2,
            coordinates: outbound.coordinates +
                Array(outbound.coordinates.dropLast().reversed()),
            startCoordinate: outbound.startCoordinate,
            endCoordinate: outbound.startCoordinate
        )
    }

    private var canOfferReturn: Bool {
        guard let start = startItem?.placemark.coordinate,
              let finish = endItem?.placemark.coordinate else { return false }
        return CLLocation(latitude: start.latitude, longitude: start.longitude)
            .distance(from: CLLocation(latitude: finish.latitude,
                                       longitude: finish.longitude)) > 50
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                hero
                Button {
                    showingCoachRouteGenerator = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "Create a running route with Coach",
                                norwegian: "Lag en løperute med Coach"
                            ))
                            .font(.subheadline.weight(.semibold))
                            Text(ATHLTHLocalization.choose(
                                english: "Choose distance, time, terrain and start location",
                                norwegian: "Velg distanse, tid, terreng og startsted"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 17)
                    )
                }
                .buttonStyle(.plain)
                routeNameCard
                if visibility != .privateOnly {
                    homePrivacyCard
                }
                endpointsCard
                // Keep all variable-height lists below the map. Adding a via
                // point must never change the layout above the map viewport.
                routeMap

                if !viaPoints.isEmpty {
                    viaPointsCard
                }
                if selectedAlternative != nil {
                    routeDetailsCard
                }

                if isCalculating {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Building running route…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                }

                if !alternatives.isEmpty {
                    if canOfferReturn {
                        outAndBackChoice
                    }
                    if alternatives.count > 1 {
                        alternativesCard
                    }
                }
            }
            .padding()
            .padding(.bottom, 10)
        }
        .task { mapLayer = ExploreMapLayer.savedInExplore(userID: session.profile.userID) }
        .task(id: "\(nearbyRegion?.center.latitude ?? 0),\(nearbyRegion?.center.longitude ?? 0)") {
            // Wait until the map has settled before loading what is nearby.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let region = nearbyRegion else { return }
            async let routes: Void = routeDiscovery.refreshVisibleRegion(region)
            async let trails: Void = publicTrailDiscovery.refresh(in: region, force: false)
            _ = await (routes, trails)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Keep the inset height stable during every route recalculation.
            // Toggling it with selectedAlternative moves the map's scroll offset.
            if RunRouteBuilderViewportPolicy.reserveSaveFooter(
                hasStart: startItem != nil, hasFinish: endItem != nil
            ) {
                saveRouteFooter
            }
        }
        .onAppear { builderVisible = true }
        .onDisappear {
            builderVisible = false
            cancelRouteCalculation()
        }
        .task {
            if let initialSearchCenter {
                centerMapInitially(on: initialSearchCenter)
            }
            searchLocation.start()
        }
        .onChange(of: searchLocation.location?.coordinate.latitude) { _, _ in
            if let coordinate = searchLocation.location?.coordinate {
                centerMapInitially(on: coordinate)
            }
        }
        .background(
            LinearGradient(
                colors: [
                    ATHLTHTheme.canvasTop,
                    ATHLTHTheme.canvasBottom
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .navigationTitle("Create Running Route")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingRouteMetadataEditor) {
            NavigationStack {
                ScrollView {
                    ATHLTHRouteMetadataForm(
                        surfacePercentages: $draftSurfaces
                    )
                }
                .navigationTitle(ATHLTHLocalization.choose(
                    english: "Surface",
                    norwegian: "Underlag"
                ))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Done", norwegian: "Ferdig"
                        )) { showingRouteMetadataEditor = false }
                    }
                }
            }
        }
        .sheet(isPresented: $showingCoachRouteGenerator, onDismiss: {
            // Close this screen only after Coach has closed.
            guard let route = coachRouteForWorkout else { return }
            coachRouteForWorkout = nil
            onRouteSaved?()
            onSavedRoute?(route)
            dismiss()
        }) {
            ATHLTHCoachRouteGeneratorView(
                initialSearchCenter: searchMapCenter ?? initialSearchCenter,
                selectsRouteForWorkout: selectsRouteForWorkout,
                savingRouteIsOptional: savingRouteIsOptional,
                onRouteSaved: { route in
                    if selectsRouteForWorkout {
                        coachRouteForWorkout = route
                        return
                    }
                    onRouteSaved?()
                    onSavedRoute?(route)
                }
            )
        }
        .alert("ATHLTH", isPresented: Binding(
            get: { errorMessage != nil || savedMessage != nil },
            set: { presented in
                if !presented {
                    errorMessage = nil
                    savedMessage = nil
                }
            }
        )) {
            Button("OK", role: .cancel) {
                errorMessage = nil
                savedMessage = nil
                if let route = completedSave {
                    completedSave = nil
                    onRouteSaved?()
                    onSavedRoute?(route)
                    dismiss()
                }
            }
        } message: {
            Text(errorMessage ?? savedMessage ?? "")
        }
    }

    // Training Plan's ink, champagne accents, light panels and serif heading.
    private var hero: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 52, height: 52)
                .background(
                    ATHLTHPlanDesign.selectedSurface,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 6) {
                Text(ATHLTHLocalization.choose(
                    english: "ATHLTH ROUTE PLANNER",
                    norwegian: "ATHLTH RUTEBYGGER"
                ))
                .font(.caption2.weight(.bold))
                .tracking(1.6)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)

                HStack(spacing: 8) {
                    Text(ATHLTHLocalization.choose(
                        english: "Build your route",
                        norwegian: "Bygg ruten din"
                    ))
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text("A → B")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: Capsule()
                        )
                }
                Text(routeBuilderSubtitle)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .routeBuilderCard()
    }

    private var effectiveRouteTitle:
        String {
        let custom =
            title.trimmingCharacters(
                in: .whitespacesAndNewlines
            )

        if !custom.isEmpty {
            return custom
        }

        if startItem != nil,
           endItem != nil {
            return returnOnSamePath
                ? "\(startDisplayName) → \(endDisplayName) → \(startDisplayName)"
                : "\(startDisplayName) → \(endDisplayName)"
        }

        return ATHLTHLocalization.choose(
            english: "Running route",
            norwegian: "Løperute"
        )
    }

    private var automaticRouteTitle:
        String? {
        guard startItem != nil,
              endItem != nil
        else {
            return nil
        }

        return "\(startDisplayName) → \(endDisplayName)"
    }

    private var routeNameCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "character.cursor.ibeam")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 34, height: 34)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 10))

                Text(ATHLTHLocalization.choose(
                    english: "Route name", norwegian: "Rutenavn"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(ATHLTHLocalization.choose(
                    english: "Optional", norwegian: "Valgfritt"))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Spacer(minLength: 0)
                Menu {
                    Picker(ATHLTHLocalization.choose(
                        english: "Visibility", norwegian: "Synlighet"),
                        selection: $visibility) {
                        Label(ATHLTHLocalization.choose(
                            english: "Private", norwegian: "Privat"),
                            systemImage: "lock.fill").tag(ProfileVisibility.privateOnly)
                        Label(ATHLTHLocalization.choose(
                            english: "Friends", norwegian: "Venner"),
                            systemImage: "person.2").tag(ProfileVisibility.friends)
                        Label(ATHLTHLocalization.choose(
                            english: "Public", norwegian: "Offentlig"),
                            systemImage: "globe").tag(ProfileVisibility.publicProfile)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: visibility == .privateOnly ? "lock.fill"
                              : visibility == .friends ? "person.2" : "globe")
                        Text(visibility == .privateOnly
                             ? ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
                             : visibility == .friends
                             ? ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
                             : ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig"))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
                }
            }

            TextField(ATHLTHLocalization.choose(
                english: "Give the route a name", norwegian: "Gi ruten et navn"),
                text: $title)
                .textInputAutocapitalization(.words)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 13))

            Button {
                showingRouteMetadataEditor = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "road.lanes")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "Surface",
                            norwegian: "Underlag"
                        ))
                        .font(.subheadline.weight(.semibold))
                        Text(ATHLTHExploreRouteMapPolicy.surfaceLabel(percentages: draftSurfaces))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                .padding(11)
                .background(
                    ATHLTHPlanDesign.selectedSurface,
                    in: RoundedRectangle(cornerRadius: 12)
                )
            }
            .buttonStyle(.plain)

            if title.isEmpty, let automaticRouteTitle {
                Text(automaticRouteTitle)
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if visibility == .publicProfile {
                Text(ATHLTHLocalization.choose(
                    english: "Public routes may appear in Explore.",
                    norwegian: "Offentlige ruter kan vises i Utforsk."))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .padding(15)
        .routeBuilderCard()
    }

    private var homePrivacyCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(
                ATHLTHLocalization.choose(
                    english: "Protect your home on this route",
                    norwegian: "Skjul hjemmepunkt på denne ruten"
                ),
                systemImage: "house.fill"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink)

            Toggle(
                ATHLTHLocalization.choose(
                    english: "Start is at home · hide 250 m",
                    norwegian: "Start ved hjemmet · skjul 250 m"
                ),
                isOn: $hideSharedStartNearHome
            )
            Toggle(
                ATHLTHLocalization.choose(
                    english: "Finish is at home · hide 250 m",
                    norwegian: "Slutt ved hjemmet · skjul 250 m"
                ),
                isOn: $hideSharedEndNearHome
            )

            Text(ATHLTHLocalization.choose(
                english: "Select only the route ends near your home. Shared maps will remove the surrounding 250 m; your private original stays complete. Check that your route name does not reveal your address.",
                norwegian: "Marker bare endene som ligger ved hjemmet. 250 m rundt disse skjules på den delte ruten, men din egen rute beholdes. Kontroller at rutenavnet ikke avslører adressen."
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(15)
        .routeBuilderCard()
    }

    private var endpointsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(ATHLTHLocalization.choose(
                    english: "Route", norwegian: "Rute"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                Text(ATHLTHLocalization.choose(
                    english: "\(viaPoints.count) via points",
                    norwegian: "\(viaPoints.count) via-punkter"
                ))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Button {
                    rememberMapState()
                    let oldStart = startItem
                    startItem = endItem
                    endItem = oldStart
                    viaPoints.reverse()
                    invalidateCalculatedRoute()
                    Task { await calculateRoutesIfReady(force: true) }
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Swap", norwegian: "Bytt"),
                        systemImage: "arrow.up.arrow.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            RunRouteSearchField(
                title: "Start",
                icon: "circle.fill",
                tint: ATHLTHPlanDesign.accentInk,
                model: startSearch,
                selectedItem: startItem,
                referenceCoordinate: searchLocation.location?.coordinate
                    ?? searchMapCenter ?? initialSearchCenter,
                isLocating: locatingEndpoint == .start,
                locationDisabled: locatingEndpoint != nil,
                onUseCurrentLocation: {
                    Task { await useCurrentLocation(for: .start) }
                }
            ) { item in
                rememberMapState()
                startItem = item
                startSearch.clear()
                invalidateCalculatedRoute()
                Task { await calculateRoutesIfReady(force: true) }
            }

            routeConnector

            if showingViaSearch {
                RunRouteSearchField(
                    title: "Via",
                    icon: "mappin.and.ellipse",
                    tint: ATHLTHTheme.premiumGold,
                    model: viaSearch,
                    selectedItem: nil,
                    referenceCoordinate: startItem?.placemark.coordinate
                        ?? searchLocation.location?.coordinate
                        ?? searchMapCenter ?? initialSearchCenter,
                    onUseCurrentLocation: nil
                ) { item in
                    addViaPoint(item)
                }
                routeConnector
            }

            RunRouteSearchField(
                title: ATHLTHLocalization.choose(
                    english: "Finish", norwegian: "Mål"),
                icon: "flag.checkered",
                tint: ATHLTHPlanDesign.accentInk,
                model: endSearch,
                selectedItem: endItem,
                referenceCoordinate: startItem?.placemark.coordinate
                    ?? searchLocation.location?.coordinate
                    ?? searchMapCenter ?? initialSearchCenter,
                isLocating: locatingEndpoint == .finish,
                locationDisabled: locatingEndpoint != nil,
                onUseCurrentLocation: {
                    Task { await useCurrentLocation(for: .finish) }
                }
            ) { item in
                rememberMapState()
                endItem = item
                endSearch.clear()
                invalidateCalculatedRoute()
                Task { await calculateRoutesIfReady(force: true) }
            }

            HStack(spacing: 9) {
                Button {
                    showingViaSearch.toggle()
                    if !showingViaSearch { viaSearch.clear() }
                } label: {
                    Label(showingViaSearch
                          ? ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")
                          : ATHLTHLocalization.choose(english: "Via point", norwegian: "Via-punkt"),
                          systemImage: showingViaSearch ? "checkmark" : "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .padding(.horizontal, 11)
                        .frame(height: 35)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                if startItem != nil && endItem != nil {
                    Button {
                        Task { await calculateRoutesIfReady(force: true) }
                    } label: {
                        Label(selectedAlternative == nil
                            ? ATHLTHLocalization.choose(english: "Build route", norwegian: "Bygg rute")
                            : ATHLTHLocalization.choose(english: "Update route", norwegian: "Oppdater rute"),
                            systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 35)
                            .background(ATHLTHPlanDesign.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isCalculating)
                }
            }
            .padding(.top, 2)
        }
        .padding(15)
        .routeBuilderCard()
    }

    private var routeMap: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "map.fill")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 33, height: 33)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "Build on the map", norwegian: "Tegn ruten i kartet"
                    ))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(mapInstruction)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 0)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    modeButton(.automatic,
                        text: ATHLTHLocalization.choose(english: "Automatic", norwegian: "Automatisk"),
                        icon: "hand.tap")
                    modeButton(.start, text: "Start", icon: "circle.fill")
                    modeButton(.finish,
                        text: ATHLTHLocalization.choose(english: "Finish", norwegian: "Mål"),
                        icon: "flag.checkered")
                    modeButton(.via, text: "Via",
                               icon: "point.3.connected.trianglepath.dotted")
                }
            }

            MapReader { proxy in
                Map(position: $mapPosition) {
                    ForEach(nearbyLines) { line in
                        MapPolyline(coordinates: line.coordinates)
                            .stroke(line.kind.browseColor, style: StrokeStyle(
                                lineWidth: line.kind.browseLineWidth, lineCap: .round, lineJoin: .round))
                    }
                    if let route = selectedAlternative,
                       route.coordinates.count >= 2 {
                        MapPolyline(coordinates: route.coordinates)
                            .stroke(Color.white.opacity(0.96), style: StrokeStyle(
                                lineWidth: 10, lineCap: .round, lineJoin: .round))
                            .mapOverlayLevel(level: .aboveLabels)
                        MapPolyline(coordinates: route.coordinates)
                            .stroke(ATHLTHTheme.accent, style: StrokeStyle(
                                lineWidth: 6.4, lineCap: .round, lineJoin: .round))
                            .mapOverlayLevel(level: .aboveLabels)
                    }
                    if let startItem {
                        Annotation("Start", coordinate: startItem.placemark.coordinate) {
                            Image(systemName: "figure.run")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(ATHLTHPlanDesign.accentInk, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                    ForEach(Array(viaPoints.enumerated()), id: \.element.id) { index, point in
                        Annotation("Via \(index + 1)", coordinate: point.item.placemark.coordinate) {
                            Text("\(index + 1)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .frame(width: 27, height: 27)
                                .background(ATHLTHTheme.premiumGold, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                    if let endItem {
                        Annotation(ATHLTHLocalization.choose(english: "Finish", norwegian: "Mål"), coordinate: endItem.placemark.coordinate) {
                            Image(systemName: "flag.checkered")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.red, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                }
                .mapStyle(mapLayer.style)
                .mapControls {
                    MapCompass()
                    MapScaleView()
                }
                .onMapCameraChange(frequency: .onEnd) { context in
                    searchMapCenter = context.region.center
                    // Nearby routes are only readable when zoomed in.
                    nearbyRegion = context.region.span.latitudeDelta < 0.25 ? context.region : nil
                }
                .onTapGesture { point in
                    guard let coordinate = proxy.convert(point, from: .local),
                          CLLocationCoordinate2DIsValid(coordinate) else { return }
                    handleMapTap(at: coordinate)
                }
            }
            .frame(height: studioFullscreenEditing ? 490 : 345)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20)
                .stroke(ATHLTHPlanDesign.warmDivider, lineWidth: 1))
            .overlay(alignment: .topLeading) {
                if let route = selectedAlternative {
                    Label(String(format: "%.2f km", route.distanceMeters / 1_000),
                          systemImage: "figure.run")
                        .font(.caption.bold())
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .padding(12)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let route = selectedAlternative {
                    Button {
                        // Explicit recentering only when the athlete requests it.
                        updateMapRegion(for: route)
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Show full route",
                                norwegian: "Vis hele ruten"
                            ),
                            systemImage: "arrow.up.left.and.arrow.down.right"
                        )
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(12)
                }
            }
            .overlay(alignment: .bottom) {
                if !isCalculating && selectedAlternative == nil {
                    Text(mapInstruction)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                        .allowsHitTesting(false)
                }
            }

            HStack(spacing: 12) {
                nearbyLegend(.publicTrail, ATHLTHLocalization.choose(english: "Public trail", norwegian: "Offentlig tursti"))
                nearbyLegend(.community, ATHLTHLocalization.choose(english: "Others", norwegian: "Andres ruter"))
                nearbyLegend(.owned, ATHLTHLocalization.choose(english: "Yours", norwegian: "Dine ruter"))
                Spacer(minLength: 0)
                Menu {
                    Picker(ATHLTHLocalization.choose(english: "Map layer", norwegian: "Kartlag"), selection: $mapLayer) {
                        ForEach(ExploreMapLayer.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Image(systemName: "square.3.layers.3d")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Map layers", norwegian: "Kartlag"))
            }

            HStack(spacing: 8) {
                Button {
                    undoMapEdit()
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Undo", norwegian: "Angre"),
                          systemImage: "arrow.uturn.backward")
                }
                .disabled(mapUndoStack.isEmpty)

                Button {
                    clearMapPoints()
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Clear", norwegian: "Nullstill"),
                          systemImage: "trash")
                }
                .disabled(startItem == nil && endItem == nil && viaPoints.isEmpty)
                Spacer(minLength: 0)
                if let coordinate = searchLocation.location?.coordinate,
                   CLLocationCoordinate2DIsValid(coordinate) {
                    Button {
                        rememberMapState()
                        startItem = mapItem(coordinate, name: coordinateName(coordinate))
                        startSearch.clear()
                        invalidateCalculatedRoute()
                        Task { await calculateRoutesIfReady(force: true) }
                        if let item = startItem {
                            Task { await nameCurrentPosition(coordinate, role: .start, expectedItem: item) }
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "My location", norwegian: "Min posisjon"),
                              systemImage: "location.fill")
                    }
                }
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .tint(ATHLTHPlanDesign.accentInk)
        }
        .padding(15)
        .routeBuilderCard()
    }

    private var mapInstruction: String {
        switch mapPointMode {
        case .automatic:
            if startItem == nil {
                return ATHLTHLocalization.choose(
                    english: "Tap the map to choose a starting point",
                    norwegian: "Trykk i kartet for å velge startpunkt")
            }
            if endItem == nil {
                return ATHLTHLocalization.choose(
                    english: "Tap the map to choose a finish",
                    norwegian: "Trykk i kartet for å velge mål")
            }
            return ATHLTHLocalization.choose(
                english: "Tap the map to add a via point",
                norwegian: "Trykk i kartet for å legge til et via-punkt")
        case .start:
            return ATHLTHLocalization.choose(english: "Tap for start", norwegian: "Trykk for startpunkt")
        case .finish:
            return ATHLTHLocalization.choose(english: "Tap for finish", norwegian: "Trykk for mål")
        case .via:
            return ATHLTHLocalization.choose(english: "Tap for via point", norwegian: "Trykk for via-punkt")
        }
    }

    private func modeButton(
        _ mode: RunRouteMapPointMode, text: String, icon: String
    ) -> some View {
        Button { mapPointMode = mode } label: {
            Label(text, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .frame(height: 36)
                .foregroundStyle(mapPointMode == mode ? Color.white : ATHLTHPlanDesign.ink)
                .background(mapPointMode == mode
                    ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.warmSurface,
                    in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mapPointMode == mode ? .isSelected : [])
    }

    private func centerMapInitially(on coordinate: CLLocationCoordinate2D) {
        guard !mapInitiallyCentered, CLLocationCoordinate2DIsValid(coordinate)
        else { return }
        mapInitiallyCentered = true
        mapPosition = .region(MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
        ))
    }

    private func rememberMapState() {
        mapUndoStack.append(RunRouteMapSnapshot(
            start: startItem, finish: endItem, via: viaPoints))
        if mapUndoStack.count > 30 { mapUndoStack.removeFirst() }
    }

    private func cancelRouteCalculation() {
        routeCalculationID = UUID()
        pendingDirections?.cancel()
        pendingDirections = nil
        pendingRouteSignature = nil
        isCalculating = false
    }

    private func invalidateCalculatedRoute() {
        cancelRouteCalculation()
        lastCalculatedSignature = ""
        alternatives = []
        selectedAlternativeID = nil
        returnOnSamePath = false
        errorMessage = nil
    }

    private func mapItem(_ coordinate: CLLocationCoordinate2D, name: String) -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }

    /// Fills Start or Finish with a fresh position. A late answer never
    /// replaces a point the athlete chose while the position was loading.
    @MainActor
    private func useCurrentLocation(for endpoint: RunRouteMapPointMode) async {
        guard endpoint == .start || endpoint == .finish,
              locatingEndpoint == nil else { return }
        let previousItem = endpoint == .start ? startItem : endItem
        locatingEndpoint = endpoint
        let location = await preciseLocation.requestCurrentLocation()
        locatingEndpoint = nil

        let currentItem = endpoint == .start ? startItem : endItem
        guard builderVisible, currentItem === previousItem else { return }
        guard let coordinate = location?.coordinate,
              CLLocationCoordinate2DIsValid(coordinate) else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Could not find your exact position. Check that ATHLTH has access to Precise Location in iOS Settings, or search for an address.",
                norwegian: "Fant ikke den nøyaktige posisjonen din. Sjekk at ATHLTH har tilgang til nøyaktig posisjon i iOS-innstillingene, eller søk etter en adresse.")
            return
        }

        rememberMapState()
        let item = mapItem(coordinate, name: coordinateName(coordinate))
        if endpoint == .start {
            startItem = item
            startSearch.clear()
        } else {
            endItem = item
            endSearch.clear()
        }
        invalidateCalculatedRoute()
        Task { await nameCurrentPosition(coordinate, role: endpoint, expectedItem: item) }
        await calculateRoutesIfReady(force: true)
    }

    /// "My position" is saved as the place it was, never as wherever the
    /// athlete is later. Only the street is named, and the exact coordinate
    /// is kept.
    @MainActor
    private func nameCurrentPosition(_ coordinate: CLLocationCoordinate2D, role: RunRouteMapPointMode,
                                     expectedItem: MKMapItem) async {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(
            location, preferredLocale: Locale(identifier: "nb_NO")).first,
              let label = [placemark.thoroughfare, placemark.locality]
                .compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) })
                .first(where: { !$0.isEmpty }) else { return }
        if role == .start, startItem === expectedItem {
            startItem = mapItem(coordinate, name: label)
        } else if role == .finish, endItem === expectedItem {
            endItem = mapItem(coordinate, name: label)
        }
    }

    private var nearbyLines: [RunRouteNearbyLine] {
        let saved = session.libraryRoutes.prefix(40).map {
            RunRouteNearbyLine(id: $0.id, coordinates: $0.coordinates.map(\.coordinate),
                               kind: $0.sharedSourceRouteID == nil ? .owned : .saved)
        }
        guard let region = nearbyRegion else { return [] }
        let others = routeDiscovery.localRoutes.filter { $0.ownerID != session.profile.userID }.prefix(40).map {
            RunRouteNearbyLine(id: $0.id, coordinates: $0.coordinates.map(\.coordinate), kind: .community)
        }
        let trails = publicTrailDiscovery.trails.prefix(60).map {
            RunRouteNearbyLine(id: $0.id, coordinates: $0.coordinates.map(\.coordinate), kind: .publicTrail)
        }
        // Trails first, so the athlete's own routes are drawn on top.
        return (Array(trails) + Array(others) + Array(saved)).filter { line in
            line.coordinates.contains {
                abs($0.latitude - region.center.latitude) <= region.span.latitudeDelta / 2 &&
                    abs($0.longitude - region.center.longitude) <= region.span.longitudeDelta / 2
            }
        }
    }

    private func nearbyLegend(_ kind: ATHLTHExploreRouteMapPolicy.BrowseKind, _ title: String) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(kind.browseColor).frame(width: 14, height: 4)
            Text(title).font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(1)
        }
    }

    /// A coordinate-only pin is still valid without network/geocoding access.
    /// Never mislabel it as a real street address before lookup completes.
    private func coordinateName(_ coordinate: CLLocationCoordinate2D) -> String {
        String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
    }

    /// Reverse geocoding is deliberately independent of route calculation.
    /// A delayed response is applied only to the exact selected pin.
    @MainActor
    private func resolveMapPointAddress(
        coordinate: CLLocationCoordinate2D,
        role: RunRouteMapPointMode,
        viaID: UUID? = nil,
        expectedItem: MKMapItem
    ) async {
        let location = CLLocation(latitude: coordinate.latitude,
                                  longitude: coordinate.longitude)
        let geocoder = CLGeocoder()
        guard let placemark = try? await geocoder.reverseGeocodeLocation(
            location, preferredLocale: Locale(identifier: "nb_NO")
        ).first else { return }

        let street = [placemark.thoroughfare, placemark.subThoroughfare]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard let label = RunRouteAddressPresentation.name(
            street: street,
            fallbackName: placemark.name,
            locality: placemark.locality
        ) else { return }

        let item = MKMapItem(placemark: MKPlacemark(placemark: placemark))
        item.name = label
        let matches: (MKMapItem?) -> Bool = { selected in
            selected === expectedItem
        }

        switch role {
        case .start:
            guard matches(startItem) else { return }
            startItem = item
        case .finish:
            guard matches(endItem) else { return }
            endItem = item
        case .via:
            guard let viaID,
                  let index = viaPoints.firstIndex(where: { $0.id == viaID }),
                  matches(viaPoints[index].item) else { return }
            viaPoints[index] = RunRouteViaPoint(id: viaID, item: item)
        case .automatic:
            break
        }
        // The coordinates are unchanged; don't discard route alternatives.
    }

    private func handleMapTap(at coordinate: CLLocationCoordinate2D) {
        let action = RunRouteMapPointMode.resolve(
            mode: mapPointMode, hasStart: startItem != nil, hasFinish: endItem != nil)
        if action == .via && (startItem == nil || endItem == nil) {
            errorMessage = ATHLTHLocalization.choose(
                english: "Choose start and finish before adding via points.",
                norwegian: "Velg start og mål før du legger til via-punkter.")
            return
        }
        rememberMapState()
        var newViaID: UUID?
        switch action {
        case .start:
            startItem = mapItem(coordinate, name: coordinateName(coordinate))
            startSearch.clear()
        case .finish:
            endItem = mapItem(coordinate, name: coordinateName(coordinate))
            endSearch.clear()
        case .via:
            let point = RunRouteViaPoint(
                item: mapItem(coordinate, name: coordinateName(coordinate)))
            newViaID = point.id
            viaPoints.append(point)
        case .automatic:
            break
        }
        invalidateCalculatedRoute()
        let target: MKMapItem?
        switch action {
        case .start: target = startItem
        case .finish: target = endItem
        case .via: target = viaPoints.last?.item
        case .automatic: target = nil
        }
        if let target {
            Task {
                await resolveMapPointAddress(
                    coordinate: coordinate, role: action,
                    viaID: newViaID, expectedItem: target)
            }
        }
        Task { await calculateRoutesIfReady(force: true) }
    }

    private func undoMapEdit() {
        guard let previous = mapUndoStack.popLast() else { return }
        startItem = previous.start
        endItem = previous.finish
        viaPoints = previous.via
        startSearch.clear()
        endSearch.clear()
        viaSearch.clear()
        invalidateCalculatedRoute()
        Task { await calculateRoutesIfReady(force: true) }
    }

    private func clearMapPoints() {
        guard startItem != nil || endItem != nil || !viaPoints.isEmpty else { return }
        rememberMapState()
        startItem = nil
        endItem = nil
        viaPoints = []
        startSearch.clear()
        endSearch.clear()
        viaSearch.clear()
        mapPointMode = .automatic
        hasFittedCalculatedRoute = false
        invalidateCalculatedRoute()
    }

    private var outAndBackChoice: some View {
        Toggle(isOn: $returnOnSamePath) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.uturn.backward")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 35, height: 35)
                    .background(
                        ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "Run back to start", norwegian: "Løp tilbake til start"
                    ))
                    .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(
                        english: "Retrace the same route after reaching B.",
                        norwegian: "Følg den samme ruten tilbake etter punkt B."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        }
        .tint(ATHLTHPlanDesign.accentInk)
        .padding(14)
        .routeBuilderCard()
        .onChange(of: returnOnSamePath) { _, _ in
            if let selectedAlternative {
                updateMapRegion(for: selectedAlternative)
            }
        }
    }

    private var alternativesCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(ATHLTHLocalization.choose(
                    english: "Choose route", norwegian: "Velg trasé"))
                    .font(.headline)
                Spacer()
                Text(ATHLTHLocalization.choose(english: "\(alternatives.count) option\(alternatives.count == 1 ? "" : "s")", norwegian: "\(alternatives.count) \(alternatives.count == 1 ? "alternativ" : "alternativer")"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(alternatives) { alternative in
                Button {
                    selectedAlternativeID = alternative.id
                    updateMapRegion(for: alternative)
                } label: {
                    HStack(spacing: 12) {
                        Image(
                            systemName: selectedAlternativeID == alternative.id
                                ? "checkmark.circle.fill"
                                : "circle"
                        )
                        .foregroundStyle(
                            selectedAlternativeID == alternative.id
                                ? ATHLTHTheme.accent
                                : .secondary
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            Text(alternative.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)

                            Text(
                                String(
                                    format: "%.2f km · %@ · %@",
                                    alternative.distanceMeters / 1_000,
                                    alternative.expectedTravelTime.routeBuilderDuration,
                                    ATHLTHLocalization.choose(
                                        english: "walkable route", norwegian: "gangbar trasé")
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }
                    .padding(12)
                    .background(
                        selectedAlternativeID == alternative.id
                            ? ATHLTHTheme.accent.opacity(0.07)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 15)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
        .routeBuilderCard()
    }

    /// Via-point controls are deliberately below the map so editing points
    /// cannot push the map vertically within its parent ScrollView.
    private var viaPointsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(ATHLTHLocalization.choose(
                english: "Via points", norwegian: "Via-punkter"
            ))
            .font(.headline)
            .foregroundStyle(ATHLTHPlanDesign.ink)

            ForEach(Array(viaPoints.enumerated()), id: \.element.id) { index, point in
                viaPointRow(point, index: index)
            }
        }
        .padding(15)
        .routeBuilderCard()
    }

    private var routeDetailsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ATHLTHLocalization.choose(
                english: "Route overview", norwegian: "Ruteoversikt"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)

            if let route = selectedAlternative {
                HStack(spacing: 7) {
                    routeMetric(
                        icon: "point.topleft.down.to.point.bottomright.curvepath",
                        value: String(format: "%.2f km",
                                      route.distanceMeters / 1_000),
                        label: ATHLTHLocalization.choose(
                            english: "Distance", norwegian: "Distanse")
                    )
                    routeMetric(
                        icon: "clock",
                        value: "\(max(1, Int(ceil(route.distanceMeters / 1_000 * 6)))) min",
                        label: ATHLTHLocalization.choose(
                            english: "Running time", norwegian: "Løpetid")
                    )
                    routeMetric(
                        icon: "mappin.and.ellipse",
                        value: "\(viaPoints.count)",
                        label: "Via"
                    )
                }
                Label(ATHLTHLocalization.choose(
                    english: "Running time at 6:00 min/km; Apple Maps uses walkable paths.",
                    norwegian: "Løpetid ved 6:00 min/km. Apple Maps beregner gangbare traséer."),
                    systemImage: "info.circle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .routeBuilderCard()
    }

    private func routeMetric(
        icon: String, value: String, label: String
    ) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(label)
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .padding(.vertical, 3)
        .background(ATHLTHPlanDesign.selectedSurface,
                    in: RoundedRectangle(cornerRadius: 12))
    }

    private var saveRouteFooter: some View {
        VStack(spacing: 0) {
            Divider().overlay(ATHLTHPlanDesign.warmDivider)
            if selectsRouteForWorkout && savingRouteIsOptional {
                ATHLTHSaveRouteForLaterToggle(isOn: $savesRouteForLater)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
            }
            if !selectsRouteForWorkout {
                Text(ATHLTHLocalization.choose(
                    english: "Train or plan without saving. You can save the route after the workout.",
                    norwegian: "Tren eller planlegg uten å lagre. Du kan lagre ruten etter økten."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            HStack(spacing: 10) {
            if !selectsRouteForWorkout {
                // Asks after the workout whether the route is worth keeping.
                Button {
                    routeToTrain = makeRoute()
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Train now", norwegian: "Tren nå"),
                          systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 50)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(selectedAlternative == nil || isCalculating || isSavingRoute || completedSave != nil)
                .opacity(selectedAlternative == nil || isCalculating || isSavingRoute ? 0.55 : 1)
                .accessibilityIdentifier("athlth-route-builder-train-now")
                .sheet(item: $routeToTrain) { route in
                    ATHLTHRouteQuickTrainSheet(route: route)
                }
                Button {
                    routeToSchedule = makeRoute()
                } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 50, height: 50)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(selectedAlternative == nil || isCalculating || isSavingRoute || completedSave != nil)
                .opacity(selectedAlternative == nil || isCalculating || isSavingRoute ? 0.55 : 1)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Plan workout", norwegian: "Planlegg økt"))
                .accessibilityIdentifier("athlth-route-builder-schedule")
                .sheet(item: $routeToSchedule) { route in
                    ATHLTHScheduleRouteSheet(route: route) { date, walking in
                        schedule(route, at: date, walking: walking)
                    }
                }
            }
            Button(action: saveRoute) {
                Label(
                    isSavingRoute
                        ? ATHLTHLocalization.choose(english: "Saving…", norwegian: "Lagrer…")
                        : selectsRouteForWorkout
                            ? (savingRouteIsOptional
                                ? ATHLTHLocalization.choose(english: "Use route", norwegian: "Bruk ruten")
                                : ATHLTHLocalization.choose(english: "Save and use route", norwegian: "Lagre og bruk ruten"))
                            : ATHLTHLocalization.choose(english: "Save route", norwegian: "Lagre rute"),
                    systemImage: selectsRouteForWorkout ? "checkmark.circle.fill" : "square.and.arrow.down.fill"
                )
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(
                    ATHLTHPlanDesign.accent,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(selectedAlternative == nil || isCalculating || isSavingRoute || completedSave != nil)
            .opacity(selectedAlternative == nil || isCalculating || isSavingRoute ? 0.55 : 1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(ATHLTHPlanDesign.canvas)
    }

    private var startDisplayName: String {
        RunRouteLocationSearchModel.displayName(for: startItem)
    }

    private var endDisplayName: String {
        RunRouteLocationSearchModel.displayName(for: endItem)
    }

    @MainActor
    private func directions(_ request: MKDirections.Request, calculationID: UUID) async throws -> MKDirections.Response {
        guard calculationID == routeCalculationID, !Task.isCancelled else { throw CancellationError() }
        let query = MKDirections(request: request)
        pendingDirections = query
        let response = try await query.calculate()
        guard calculationID == routeCalculationID, !Task.isCancelled else { throw CancellationError() }
        pendingDirections = nil
        return response
    }

    @MainActor
    private func calculateRoutesIfReady(
        force: Bool = false
    ) async {
        guard builderVisible, !Task.isCancelled, let startItem,
              let endItem
        else {
            return
        }

        let signature = routeSignature
        guard pendingRouteSignature != signature else { return }

        if !force,
           !alternatives.isEmpty,
           signature == lastCalculatedSignature {
            return
        }

        cancelRouteCalculation()
        let calculationID = routeCalculationID
        pendingRouteSignature = signature
        isCalculating = true
        errorMessage = nil
        defer {
            if routeCalculationID == calculationID {
                pendingDirections = nil
                pendingRouteSignature = nil
                isCalculating = false
            }
        }

        do {
            let mapped: [RunRouteAlternative]

            if viaPoints.isEmpty {
                let request = MKDirections.Request()
                request.source = startItem
                request.destination = endItem
                request.transportType = .walking
                request.requestsAlternateRoutes = true

                let response = try await directions(request, calculationID: calculationID)

                mapped = response.routes
                    .prefix(3)
                    .enumerated()
                    .map { index, route in
                        RunRouteAlternative(
                            name: route.name.isEmpty
                                ? ATHLTHLocalization.choose(english: "Route \(index + 1)", norwegian: "Rute \(index + 1)")
                                : route.name,
                            distanceMeters: route.distance,
                            expectedTravelTime:
                                route.expectedTravelTime,
                            coordinates:
                                route.polyline
                                    .routeBuilderCoordinates,
                            startCoordinate:
                                startItem.placemark.coordinate,
                            endCoordinate:
                                endItem.placemark.coordinate
                        )
                    }
                    .filter {
                        $0.coordinates.count >= 2
                    }
            } else {
                mapped = [
                    try await calculateRouteThroughViaPoints(
                        calculationID: calculationID, start: startItem,
                        finish: endItem
                    )
                ]
            }

            // Stale MapKit requests must not overwrite newer point selections.
            guard routeCalculationID == calculationID,
                  signature == routeSignature else { return }
            guard !mapped.isEmpty else { throw RunRouteBuilderError.noRoute }

            alternatives = mapped
            selectedAlternativeID = mapped.first?.id
            lastCalculatedSignature = signature

            if let first = mapped.first,
               RunRouteBuilderViewportPolicy.autoFitFirstRoute(
                   hasAlreadyFitted: hasFittedCalculatedRoute
               ) {
                hasFittedCalculatedRoute = true
                updateMapRegion(for: first)
            }
        } catch is CancellationError {
            return
        } catch {
            if routeCalculationID == calculationID {
                alternatives = []
                selectedAlternativeID = nil
                errorMessage = error.localizedDescription
            }
        }
    }

    private var routeConnector: some View {
        Rectangle()
            .fill(.secondary.opacity(0.22))
            .frame(width: 2, height: 10)
            .padding(.leading, 19)
    }

    private func viaPointRow(
        _ point: RunRouteViaPoint,
        index: Int
    ) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(
                    ATHLTHTheme.premiumGold,
                    in: Circle()
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("Via \(index + 1)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(viaDisplayName(point))
                    .font(.subheadline)
                    .lineLimit(1)
            }

            Spacer()

            if viaPoints.count > 1 {
                Button {
                    moveViaPoint(
                        from: index,
                        offset: -1
                    )
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(index == 0)

                Button {
                    moveViaPoint(
                        from: index,
                        offset: 1
                    )
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(
                    index == viaPoints.count - 1
                )
            }

            Button(role: .destructive) {
                removeViaPoint(point.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            ATHLTHPlanDesign.selectedSurface,
            in: RoundedRectangle(
                cornerRadius: 13,
                style: .continuous
            )
        )
    }

    private func addViaPoint(
        _ item: MKMapItem
    ) {
        rememberMapState()
        viaPoints.append(RunRouteViaPoint(item: item))
        invalidateCalculatedRoute()
        viaSearch.clear()
        showingViaSearch = false

        Task {
            await calculateRoutesIfReady(force: true)
        }
    }

    private func removeViaPoint(
        _ id: UUID
    ) {
        rememberMapState()
        viaPoints.removeAll { $0.id == id }
        invalidateCalculatedRoute()

        Task {
            await calculateRoutesIfReady(force: true)
        }
    }

    private func moveViaPoint(
        from index: Int,
        offset: Int
    ) {
        let destination = index + offset

        guard viaPoints.indices.contains(index),
              viaPoints.indices.contains(destination)
        else {
            return
        }

        rememberMapState()
        viaPoints.swapAt(index, destination)
        invalidateCalculatedRoute()

        Task {
            await calculateRoutesIfReady(force: true)
        }
    }

    private func viaDisplayName(
        _ point: RunRouteViaPoint
    ) -> String {
        RunRouteLocationSearchModel.displayName(
            for: point.item
        )
    }

    private var routeSignature: String {
        var items: [MKMapItem] = []

        if let startItem {
            items.append(startItem)
        }

        items.append(contentsOf: viaPoints.map(\.item))

        if let endItem {
            items.append(endItem)
        }

        return items
            .map { item in
                let coordinate =
                    item.placemark.coordinate
                return String(
                    format: "%.6f,%.6f",
                    coordinate.latitude,
                    coordinate.longitude
                )
            }
            .joined(separator: "|")
    }

    @MainActor
    private func calculateRouteThroughViaPoints(
        calculationID: UUID, start: MKMapItem,
        finish: MKMapItem
    ) async throws -> RunRouteAlternative {
        let points =
            [start] +
            viaPoints.map(\.item) +
            [finish]

        var coordinates:
            [CLLocationCoordinate2D] = []
        var distance: CLLocationDistance = 0
        var travelTime: TimeInterval = 0

        for index in 0..<(points.count - 1) {
            let request = MKDirections.Request()
            request.source = points[index]
            request.destination = points[index + 1]
            request.transportType = .walking
            request.requestsAlternateRoutes = false

            let response = try await directions(request, calculationID: calculationID)

            guard let route = response.routes.first
            else {
                throw RunRouteBuilderError.noRoute
            }

            let segment =
                route.polyline.routeBuilderCoordinates

            guard segment.count >= 2 else {
                throw RunRouteBuilderError.noRoute
            }

            if coordinates.isEmpty {
                coordinates.append(
                    contentsOf: segment
                )
            } else {
                coordinates.append(
                    contentsOf: segment.dropFirst()
                )
            }

            distance += route.distance
            travelTime += route.expectedTravelTime
        }

        return RunRouteAlternative(
            name: viaPoints.count == 1
                ? ATHLTHLocalization.choose(english: "Via route", norwegian: "Rute via punkt")
                : ATHLTHLocalization.choose(english: "Via route · \(viaPoints.count) points", norwegian: "Rute via \(viaPoints.count) punkter"),
            distanceMeters: distance,
            expectedTravelTime: travelTime,
            coordinates: coordinates,
            startCoordinate:
                start.placemark.coordinate,
            endCoordinate:
                finish.placemark.coordinate
        )
    }

    private func updateMapRegion(for alternative: RunRouteAlternative) {
        guard !alternative.coordinates.isEmpty else { return }

        let lats = alternative.coordinates.map(\.latitude)
        let longs = alternative.coordinates.map(\.longitude)

        guard let minLat = lats.min(),
              let maxLat = lats.max(),
              let minLong = longs.min(),
              let maxLong = longs.max()
        else {
            return
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLong + maxLong) / 2
        )

        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.35, 0.01),
            longitudeDelta: max((maxLong - minLong) * 1.35, 0.01)
        )

        mapPosition = .region(
            MKCoordinateRegion(
                center: center,
                span: span
            )
        )
    }

    private func makeRoute() -> TrainingRoute? {
        guard let selectedAlternative else { return nil }

        let coordinates = selectedAlternative.coordinates.enumerated().map {
            RouteCoordinate(
                latitude: $0.element.latitude,
                longitude: $0.element.longitude,
                altitude: nil,
                sequence: $0.offset
            )
        }

        return TrainingRoute(
            id: UUID(),
            ownerID: session.profile.userID,
            title: effectiveRouteTitle,
            visibility: visibility,
            coordinates: coordinates,
            distanceKilometers: selectedAlternative.distanceMeters / 1_000,
            elevationGainMeters: nil,
            importedFilename: nil,
            createdAt: Date(),
            startName: startDisplayName,
            endName: returnOnSamePath ? startDisplayName : endDisplayName,
            expectedTravelTimeSeconds: selectedAlternative.expectedTravelTime,
            routeSource: returnOnSamePath
                ? "apple_maps_walking_out_and_back" : "apple_maps_walking",
            tags: [],
            surfacePercentages: ATHLTHRouteDetailsPolicy.cleanedSurfaces(draftSurfaces),
            hideSharedStartNearHome: hideSharedStartNearHome,
            hideSharedEndNearHome: hideSharedEndNearHome
        )
    }

    /// Plans the workout with the route, which stays out of My routes.
    private func schedule(_ route: TrainingRoute, at date: Date, walking: Bool) {
        guard session.signedIn, route.ownerID == session.profile.userID, date >= Date() else { return }
        let kept = session.keepRouteForWorkout(route)
        session.addStandalonePlannedSession(PlannedSession(
            id: UUID(), title: route.title, kind: walking ? .walking : .running, scheduledStart: date,
            durationMinutes: nil, targetDistanceKilometers: route.distanceKilometers,
            targetPaceSecondsPerKilometer: nil, routeID: kept.id, exercises: [], notes: nil))
        routeToSchedule = nil
        dismiss()
    }

    private func saveRoute() {
        guard !isSavingRoute, completedSave == nil, let route = makeRoute() else { return }

        if selectsRouteForWorkout && savingRouteIsOptional && !savesRouteForLater {
            // Not saved, so nothing is published either.
            onSavedRoute?(route)
            dismiss()
            return
        }

        guard ATHLTHRouteHomePrivacyPolicy.sharedVersion(of: route) != nil else {
            errorMessage = ATHLTHRouteHomePrivacyError.insufficientSafeRoute.localizedDescription
            return
        }

        session.addImportedRoute(route)
        if route.visibility == .privateOnly {
            onRouteSaved?()
            onSavedRoute?(route)
            Task { await routeDiscovery.publish(route) }
            dismiss()
            return
        }

        isSavingRoute = true
        Task { @MainActor in
            let status = await routeDiscovery.publishAndCheck(route)
            isSavingRoute = false
            completedSave = route
            savedMessage = ATHLTHLocalization.choose(
                english: "Route saved to your library. ",
                norwegian: "Ruten er lagret i biblioteket ditt. "
            ) + status.title + (status == .pending
                ? ATHLTHLocalization.choose(english: ". Others can see it after approval.", norwegian: ". Andre kan se den etter godkjenning.")
                : status == .unavailable || status == .notUploaded
                    ? ATHLTHLocalization.choose(english: ". Open route details to retry or check status.", norwegian: ". Åpne rutedetaljer for å prøve igjen eller sjekke status.")
                    : ".")
        }
    }

    private var routeBuilderSubtitle: String {
        ATHLTHLocalization.choose(
            english: "Search by address or tap the map to shape your running route.",
            norwegian: "Søk etter adresser, eller trykk i kartet for å bygge løperuten."
        )
    }

}

private struct RunRouteSearchField: View {
    let title: String
    let icon: String
    let tint: Color
    @ObservedObject var model: RunRouteLocationSearchModel
    let selectedItem: MKMapItem?
    let referenceCoordinate: CLLocationCoordinate2D?
    var isLocating = false
    var locationDisabled = false
    let onUseCurrentLocation: (() -> Void)?
    let onSelect: (MKMapItem) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ZStack(alignment: .leading) {
                        TextField(
                            selectedItem == nil
                                ? ATHLTHLocalization.choose(
                                    english: "Search address or place",
                                    norwegian: "Søk etter adresse eller sted")
                                : "",
                            text: $model.query
                        )
                        .focused($isFocused)
                        .font(.subheadline)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        if model.query.isEmpty, let selectedItem {
                            Text(RunRouteLocationSearchModel.displayName(
                                for: selectedItem))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .allowsHitTesting(false)
                        }
                    }
                }

                if !model.query.isEmpty {
                    Button {
                        model.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }

                if let onUseCurrentLocation {
                    Button {
                        isFocused = false
                        onUseCurrentLocation()
                    } label: {
                        Group {
                            if isLocating {
                                ProgressView()
                            } else {
                                Image(systemName: "location.fill")
                                    .foregroundStyle(tint)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(locationDisabled)
                    // Full tap target without making the field taller.
                    .padding(.vertical, -6)
                    .padding(.trailing, -8)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Use my position for \(title)",
                        norwegian: "Bruk min posisjon for \(title)"))
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                ATHLTHPlanDesign.selectedSurface,
                in: RoundedRectangle(
                    cornerRadius: 13,
                    style: .continuous
                )
            )

            if !model.suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.suggestions.prefix(6)) { suggestion in
                        Button {
                            Task {
                                if let item = await model.resolve(suggestion) {
                                    onSelect(item)
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(suggestion.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    if !suggestion.subtitle.isEmpty {
                                        Text(suggestion.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 6)
                                if let distance = model.distanceLabel(for: suggestion) {
                                    Text(distance)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        .monospacedDigit()
                                        .fixedSize(horizontal: true, vertical: false)
                                        .accessibilityLabel(
                                            ATHLTHLocalization.choose(
                                                english: "Distance \(distance)",
                                                norwegian: "Avstand \(distance)"
                                            )
                                        )
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 9)
                            .padding(.horizontal, 12)
                        }
                        .buttonStyle(.plain)

                        if suggestion.id != model.suggestions.prefix(6).last?.id {
                            Divider()
                        }
                    }
                }
                .background(
                    ATHLTHTheme.card,
                    in: RoundedRectangle(
                        cornerRadius: 15,
                        style: .continuous
                    )
                )
            }
        }
        .onAppear {
            model.setReferenceCoordinate(referenceCoordinate)
        }
        .onChange(of: referenceCoordinate?.latitude) { _, _ in
            model.setReferenceCoordinate(referenceCoordinate)
        }
        .onChange(of: referenceCoordinate?.longitude) { _, _ in
            model.setReferenceCoordinate(referenceCoordinate)
        }
    }
}

private struct RunRouteResolvedLocation: Sendable {
    let latitude: Double
    let longitude: Double
    let name: String
}

@MainActor
final class RunRouteLocationSearchModel:
    NSObject,
    ObservableObject,
    MKLocalSearchCompleterDelegate
{
    @Published var query = "" {
        didSet {
            // SwiftUI may write the same value again when keyboard focus moves.
            // Such a write must not remove the already calculated distances.
            guard oldValue != query else { return }
            distanceTask?.cancel()
            suggestions = []
            suggestionDistances = [:]
            distanceRefreshKeys = []
            completer.queryFragment = query
        }
    }

    @Published private(set) var suggestions:
        [RunRouteLocationSuggestion] = []
    @Published private(set) var suggestionDistances: [String: CLLocationDistance] = [:]

    private let completer = MKLocalSearchCompleter()
    private var referenceCoordinate: CLLocationCoordinate2D?
    private var distanceTask: Task<Void, Never>?
    // A stable result set should not restart all six MapKit geocodes on
    // focus changes or duplicate completer callbacks.
    private var distanceRefreshKeys: [String] = []

    func setReferenceCoordinate(_ coordinate: CLLocationCoordinate2D?) {
        if let coordinate, let current = referenceCoordinate {
            let movement = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                .distance(from: CLLocation(latitude: current.latitude, longitude: current.longitude))
            if movement < 25 { return }
        } else if coordinate == nil && referenceCoordinate == nil {
            return
        }
        referenceCoordinate = coordinate
        refreshSuggestionDistances(force: true)
    }

    func distanceLabel(for suggestion: RunRouteLocationSuggestion) -> String? {
        guard let meters = suggestionDistances[suggestion.distanceKey] else { return nil }
        if meters < 1_000 {
            return "\(Int((meters / 10).rounded() * 10)) m"
        }
        return String(format: "%.1f km", meters / 1_000)
    }

    private func refreshSuggestionDistances(force: Bool = false) {
        guard !query.isEmpty, let referenceCoordinate else { return }
        let results = Array(suggestions.prefix(6))
        let keys = results.map(\.distanceKey)
        guard !keys.isEmpty else { return }
        guard force || keys != distanceRefreshKeys else { return }
        distanceRefreshKeys = keys
        distanceTask?.cancel()

        // Keep existing values visible until fresher ones are available.
        // Only an actual query change or a deliberate clear removes them.
        distanceTask = Task { @MainActor [weak self] in
            let origin = CLLocation(
                latitude: referenceCoordinate.latitude,
                longitude: referenceCoordinate.longitude
            )
            for suggestion in results {
                guard !Task.isCancelled, let self else { return }
                // These are straight-line distances to geocoded MapKit places,
                // not walking-route lengths or estimates from a text label.
                if !force, self.suggestionDistances[suggestion.distanceKey] != nil {
                    continue
                }
                guard let place = await self.resolve(suggestion),
                      !Task.isCancelled else { continue }
                let point = place.placemark.coordinate
                let meters = origin.distance(
                    from: CLLocation(latitude: point.latitude, longitude: point.longitude)
                )
                self.suggestionDistances[suggestion.distanceKey] = meters
            }
        }
    }

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [
            .address,
            .pointOfInterest
        ]
    }

    nonisolated func completerDidUpdateResults(
        _ completer: MKLocalSearchCompleter
    ) {
        let mapped = completer.results
            .prefix(12)
            .map {
                RunRouteLocationSuggestion(
                    title: $0.title,
                    subtitle: $0.subtitle
                )
            }

        Task { @MainActor [weak self] in
            guard let self, !self.query.isEmpty else { return }
            // MapKit can send an empty or repeated batch when the keyboard
            // dismisses. Retain the visible choices and distance labels.
            let currentKeys = self.suggestions.map(\.distanceKey)
            let incomingKeys = mapped.map(\.distanceKey)
            guard RunRouteSearchSuggestionPolicy.shouldReplaceResults(
                query: self.query,
                currentKeys: currentKeys,
                incomingKeys: incomingKeys
            ) else { return }
            self.suggestions = mapped
            self.refreshSuggestionDistances()
        }
    }

    nonisolated func completer(
        _ completer: MKLocalSearchCompleter,
        didFailWithError error: Error
    ) {
        // Preserve the last valid suggestions and the independent distance
        // lookups when MapKit temporarily fails or keyboard focus changes.
        // The next nonempty completion batch can refresh them.
    }

    func clear() {
        distanceTask?.cancel()
        query = ""
        suggestions = []
        suggestionDistances = [:]
        distanceRefreshKeys = []
    }

    func resolve(
        _ suggestion: RunRouteLocationSuggestion
    ) async -> MKMapItem? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = [
            suggestion.title,
            suggestion.subtitle
        ]
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
        if let referenceCoordinate {
            request.region = MKCoordinateRegion(
                center: referenceCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.8, longitudeDelta: 0.8)
            )
        }

        let fallbackName =
            suggestion.title.isEmpty
                ? suggestion.subtitle
                : suggestion.title

        let resolved:
            RunRouteResolvedLocation? =
                await withCheckedContinuation {
                    (
                        continuation:
                            CheckedContinuation<
                                RunRouteResolvedLocation?,
                                Never
                            >
                    ) in

                    MKLocalSearch(request: request)
                        .start { response, _ in
                            guard let item =
                                    response?
                                        .mapItems
                                        .first
                            else {
                                continuation.resume(
                                    returning: nil
                                )
                                return
                            }

                            let coordinate =
                                item.placemark
                                    .coordinate
                            let name =
                                item.name?
                                    .trimmingCharacters(
                                        in:
                                            .whitespacesAndNewlines
                                    )

                            continuation.resume(
                                returning:
                                    RunRouteResolvedLocation(
                                        latitude:
                                            coordinate.latitude,
                                        longitude:
                                            coordinate.longitude,
                                        name:
                                            name?.isEmpty == false
                                                ? name!
                                                : fallbackName
                                    )
                            )
                        }
                }

        guard let resolved else {
            return nil
        }

        let placemark = MKPlacemark(
            coordinate:
                CLLocationCoordinate2D(
                    latitude:
                        resolved.latitude,
                    longitude:
                        resolved.longitude
                )
        )
        let item = MKMapItem(
            placemark: placemark
        )
        item.name = resolved.name
        return item
    }

    static func displayName(
        for item: MKMapItem?
    ) -> String {
        guard let item else {
            return "—"
        }

        if let name = item.name,
           !name.isEmpty {
            return name
        }

        let placemark = item.placemark
        return [
            placemark.thoroughfare,
            placemark.locality
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }
}

/// Keep an active search stable through keyboard dismissal and repeated
/// MapKit completion callbacks, but never retain a different query's results.
enum RunRouteSearchSuggestionPolicy {
    static func shouldReplaceResults(
        query: String, currentKeys: [String], incomingKeys: [String]
    ) -> Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !incomingKeys.isEmpty
            && incomingKeys != currentKeys
    }
}

/// Keep a resolved map label short and avoid repeating the same town twice.
/// A failed reverse-geocode keeps the explicit coordinate label instead.
enum RunRouteAddressPresentation {
    static func name(
        street: String, fallbackName: String?, locality: String?
    ) -> String? {
        let cleanStreet = street.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = (fallbackName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTown = (locality ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = !cleanStreet.isEmpty ? cleanStreet : cleanName
        guard !primary.isEmpty || !cleanTown.isEmpty else { return nil }
        if primary.isEmpty { return cleanTown }
        if cleanTown.isEmpty ||
            primary.localizedCaseInsensitiveCompare(cleanTown) == .orderedSame {
            return primary
        }
        return "\(primary), \(cleanTown)"
    }
}

struct RunRouteLocationSuggestion:
    Identifiable,
    Sendable
{
    let id = UUID()
    let title: String
    let subtitle: String

    var distanceKey: String { title + "|" + subtitle }
}

enum RunRouteMapPointMode: String, CaseIterable {
    case automatic, start, finish, via

    static func resolve(
        mode: RunRouteMapPointMode, hasStart: Bool, hasFinish: Bool
    ) -> RunRouteMapPointMode {
        guard mode == .automatic else { return mode }
        if !hasStart { return .start }
        if !hasFinish { return .finish }
        return .via
    }
}

private struct RunRouteMapSnapshot {
    let start: MKMapItem?
    let finish: MKMapItem?
    let via: [RunRouteViaPoint]
}

/// Pure viewport policy. Keeps the save footer stable while MapKit rebuilds
/// alternatives and prevents each new via pin from overriding manual zoom.
enum RunRouteBuilderViewportPolicy {
    static func reserveSaveFooter(hasStart: Bool, hasFinish: Bool) -> Bool {
        hasStart && hasFinish
    }

    static func autoFitFirstRoute(hasAlreadyFitted: Bool) -> Bool {
        !hasAlreadyFitted
    }
}

private struct RunRouteViaPoint: Identifiable {
    let id: UUID
    let item: MKMapItem

    init(id: UUID = UUID(), item: MKMapItem) {
        self.id = id
        self.item = item
    }
}

private struct RunRouteAlternative: Identifiable {
    let id = UUID()
    let name: String
    let distanceMeters: CLLocationDistance
    let expectedTravelTime: TimeInterval
    let coordinates: [CLLocationCoordinate2D]
    let startCoordinate: CLLocationCoordinate2D
    let endCoordinate: CLLocationCoordinate2D
}

private enum RunRouteBuilderError: LocalizedError {
    case noRoute

    var errorDescription: String? {
        switch self {
        case .noRoute:
            return ATHLTHLocalization.choose(english: "Apple Maps could not find a walkable route between those points.", norwegian: "Apple Kart fant ingen gangbar rute mellom punktene.")
        }
    }
}

private extension MKPolyline {
    var routeBuilderCoordinates: [CLLocationCoordinate2D] {
        var result = Array(
            repeating: CLLocationCoordinate2D(),
            count: pointCount
        )
        getCoordinates(
            &result,
            range: NSRange(location: 0, length: pointCount)
        )
        return result
    }
}

private extension TimeInterval {
    var routeBuilderDuration: String {
        let minutes = max(Int((self / 60).rounded()), 1)
        let hours = minutes / 60
        let remainder = minutes % 60

        if hours > 0 {
            return "\(hours)h \(remainder)m"
        }

        return "\(minutes) min"
    }
}

private extension View {
    func routeBuilderCard() -> some View {
        self
            .background {
                RoundedRectangle(
                    cornerRadius:
                        ATHLTHTheme
                            .cornerRadius,
                    style: .continuous
                )
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white,
                            ATHLTHPlanDesign.canvas.opacity(0.70)
                        ],
                        startPoint:
                            .topLeading,
                        endPoint:
                            .bottomTrailing
                    )
                )
            }
            .overlay {
                RoundedRectangle(
                    cornerRadius:
                        ATHLTHTheme
                            .cornerRadius,
                    style: .continuous
                )
                .stroke(
                    ATHLTHPlanDesign.warmDivider,
                    lineWidth: 0.8
                )
            }
            .shadow(
                color:
                    ATHLTHTheme
                        .accentDeep
                        .opacity(0.045),
                radius: 9,
                x: 0,
                y: 4
            )
    }
}
