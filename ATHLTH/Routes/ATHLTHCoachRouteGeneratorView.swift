@preconcurrency import MapKit
import SwiftUI

/// Coach-guided route creation. User choices stay on-device: Apple Maps
/// receives only coordinates needed to calculate pedestrian geometry.
/// The runner must approve a proposal before it becomes a saved route.
struct ATHLTHCoachRouteGeneratorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var routeDiscovery: RouteDiscoveryStore
    @StateObject private var locationStore = HomeLocationStore()
    // Independent lookup so changing the route brief does not replace the map's viewport cache.
    @StateObject private var coachTrailDiscovery = PublicTrailDiscoveryStore()
    @State private var weatherRouteID: UUID?
    @State private var routeWeatherSnapshot: CommunityEventWeatherSnapshot?
    @State private var routeWeatherLoading = false

    var onRouteSaved: ((TrainingRoute) -> Void)? = nil
    private let initialSearchCenter: CLLocationCoordinate2D?
    private let initialSearchRegion: MKCoordinateRegion?
    private let discoveryMode: Bool
    private let publicTrails: [PublicTrailRecord]
    private let completedRouteIDs: Set<UUID>
    @State private var preferNewRoutes = false
    private enum StartScope: String, CaseIterable, Identifiable {
        case current, nearby, city, map, custom
        var id: String { rawValue }
        var title: String {
            switch self {
            case .current: "Der jeg er"
            case .nearby: "I nærområdet"
            case .city: "Innenfor byen"
            case .map: "Valgt kartutsnitt"
            case .custom: "Valgt adresse eller sted"
            }
        }
    }
    @State private var startScope: StartScope
    private var useMapCenter: Bool { startScope == .map }
    @State private var paceText = ""
    @State private var startQuery = ""
    @State private var startResults: [MKMapItem] = []
    @State private var customStart: MKMapItem?
    @State private var startSearching = false
    @State private var startSearchMessage: String?
    @State private var startSearchTask: Task<Void, Never>?
    private var exactStart: Bool { startScope == .current || startScope == .custom }

    private var validPace: Bool {
        paceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            ATHLTHCoachRouteBrief.parsePace(paceText) != nil
    }

    @State private var brief: ATHLTHCoachRouteBrief

    init(
        initialBrief: ATHLTHCoachRouteBrief = ATHLTHCoachRouteBrief(),
        initialSearchCenter: CLLocationCoordinate2D? = nil,
        initialSearchRegion: MKCoordinateRegion? = nil,
        discoveryMode: Bool = false,
        publicTrails: [PublicTrailRecord] = [],
        completedRouteIDs: Set<UUID> = [],
        onRouteSaved: ((TrainingRoute) -> Void)? = nil
    ) {
        self.onRouteSaved = onRouteSaved
        self.initialSearchCenter = initialSearchCenter
        self.initialSearchRegion = initialSearchRegion
        self.discoveryMode = discoveryMode
        self.publicTrails = publicTrails
        self.completedRouteIDs = completedRouteIDs
        _startScope = State(initialValue: initialSearchCenter != nil && !discoveryMode ? .map : (initialBrief.startMode == .nearby ? .nearby : .current))
        var initial = initialBrief
        if discoveryMode {
            initial.routeShape = .loop
            if initial.maximumDistanceKilometers == nil {
                initial.distanceKilometers = 0
                initial.maximumDistanceKilometers = 5
            }
        }
        _brief = State(initialValue: initial)
        _allowTerrainLookup = State(initialValue: true)
    }
    @State private var suggestions: [ATHLTHCoachRouteSuggestion] = []
    @State private var selectedID: UUID?
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var mapCues: [ATHLTHExploreRouteMapPolicy.Cue] = []
    @State private var showingSettings = true
    @State private var showingFullMap = false
    @State private var quickTrainRoute: TrainingRoute?
    @State private var routeToSchedule: TrainingRoute?
    @State private var scheduleDate = Date().addingTimeInterval(3600)
    @State private var resultBrief: ATHLTHCoachRouteBrief?
    @State private var generationBrief: ATHLTHCoachRouteBrief?
    @State private var seedRotation = 0
    @State private var previousResult: ResultSnapshot?
    private struct ResultSnapshot {
        let brief: ATHLTHCoachRouteBrief
        let suggestions: [ATHLTHCoachRouteSuggestion]
        let selectedID: UUID?
        let terrain: [UUID: ATHLTHRouteMiniElevationPolicy.Summary]
        let surfaces: [UUID: String]
    }
    private var canUseResult: Bool {
        !isGenerating && !isInterpreting && !hasUninterpretedRequest &&
        resultBrief == brief && selected != nil
    }
    @State private var isGenerating = false
    @State private var failureMessage: String?
    @State private var customTitle = ""
    @State private var routeRequest = ""
    @State private var requestMessage: String?
    @State private var requestTask: Task<Void, Never>?
    @State private var isInterpreting = false
    @State private var interpretedRequest = ""

    private var hasUninterpretedRequest: Bool {
        let text = routeRequest.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && text != interpretedRequest
    }
    @State private var selectedPlanTitle: String?
    @State private var terrainRequestedID: UUID?
    @State private var terrainResults: [UUID: ATHLTHRouteMiniElevationPolicy.Summary] = [:]
    @State private var terrainFailureID: UUID?
    @State private var surfaceLabels: [UUID: String] = [:]
    @State private var generationTask: Task<Void, Never>?
    @State private var allowTerrainLookup: Bool

    private var selected: ATHLTHCoachRouteSuggestion? {
        suggestions.first { $0.id == selectedID }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            Form {
                if selected == nil || showingSettings {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        TextField(tr("Describe your route", "Beskriv ønsket rute"), text: $routeRequest)
                            .submitLabel(.search)
                            .onSubmit { interpretRequest() }
                            .accessibilityIdentifier("athlth-coach-route-request")
                        Button {
                            interpretRequest()
                        } label: {
                            Group {
                                if isInterpreting { ProgressView() }
                                else { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                            }
                            .frame(width: 44, height: 44)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }
                        .buttonStyle(.borderless)
                        .disabled(routeRequest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating || isInterpreting)
                        .accessibilityLabel(tr("Interpret request", "Bruk ønskene mine"))
                        if session.activePlan != nil || !session.standalonePlannedSessions.isEmpty {
                            Menu {
                                Button(action: applyTodayPlan) {
                                    Label(tr("Use today's planned workout", "Bruk dagens planlagte økt"), systemImage: "calendar")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .font(.title3)
                                    .frame(minWidth: 32, minHeight: 44)
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            }
                            .disabled(isGenerating)
                            .accessibilityLabel(tr("More route options", "Flere rutevalg"))
                        }
                    }
                    if let selectedPlanTitle {
                        Text(selectedPlanTitle).font(.caption.weight(.semibold))
                    }
                    if let requestMessage {
                        Text(requestMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if selected != nil {
                    Section {
                        Button {
                            showingSettings = false
                        } label: {
                            Label(tr("Return to route", "Tilbake til ruteforslag"), systemImage: "map")
                        }
                    }
                }

                Section(tr("Activity", "Aktivitet")) {
                    Picker(tr("Activity", "Aktivitet"), selection: Binding<String>(
                        get: { brief.hikePreference != nil ? "hike" : brief.activity.rawValue },
                        set: { value in
                            if value == "hike" {
                                brief.selectActivity(.walking)
                                brief.hikePreference = .any
                                brief.surface = .path
                                brief.setting = .quietNature
                                brief.elevation = .any
                            } else {
                                if brief.hikePreference != nil {
                                    brief.hikePreference = nil
                                    brief.surface = .mixed
                                    brief.setting = .any
                                    brief.elevation = .flat
                                }
                                brief.selectActivity(value == "walking" ? .walking : .running)
                            }
                            if let pace = ATHLTHCoachRouteBrief.parsePace(paceText) {
                                brief.paceMinutesPerKilometer = pace
                            } else {
                                brief.paceMinutesPerKilometer = brief.activity.defaultPace
                            }
                        }
                    )) {
                        Text(tr("Walk", "Gå")).tag("walking")
                        Text(tr("Run", "Løp")).tag("running")
                        Text(tr("Hike", "Tur")).tag("hike")
                    }
                    .pickerStyle(.segmented)
                    if brief.hikePreference != nil {
                        Picker("Ønsket turområde", selection: Binding(
                            get: { brief.hikePreference ?? .any },
                            set: { brief.hikePreference = $0 }
                        )) {
                            ForEach(ATHLTHCoachRouteBrief.HikePreference.allCases) { preference in
                                Text(preference.title).tag(preference)
                            }
                        }
                        Text("Coach søker etter relevante turmål og gangbare ruter. Stiforhold og tilgang er ikke verifisert.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section(tr("Distance and time", "Distanse og tid")) {
                    Toggle(tr("Distance", "Distanse"), isOn: $brief.useDistance)
                        .tint(ATHLTHTrainDesign.bronze)
                    if brief.useDistance {
                        if discoveryMode || brief.maximumDistanceKilometers != nil {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tr("From", "Fra")).font(.caption).foregroundStyle(.secondary)
                                    Picker(tr("From", "Fra"), selection: Binding(
                                        get: { brief.distanceKilometers },
                                        set: { value in
                                            brief.distanceKilometers = value
                                            brief.maximumDistanceKilometers = max(value, brief.maximumDistanceKilometers ?? value)
                                        }
                                    )) {
                                        Text(" ").tag(0.0)
                                        ForEach(distancePickerValues(including: brief.distanceKilometers), id: \.self) { km in
                                            Text(km.formatted(.number.precision(.fractionLength(0...2))) + " km").tag(km)
                                        }
                                    }
                                    .labelsHidden()
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tr("To", "Til")).font(.caption).foregroundStyle(.secondary)
                                    Picker(tr("To", "Til"), selection: Binding(
                                        get: { brief.maximumDistanceKilometers ?? brief.distanceKilometers },
                                        set: { value in
                                            brief.maximumDistanceKilometers = value
                                            brief.distanceKilometers = min(value, brief.distanceKilometers)
                                        }
                                    )) {
                                        ForEach(distancePickerValues(including: brief.maximumDistanceKilometers ?? brief.distanceKilometers), id: \.self) { km in
                                            Text(km.formatted(.number.precision(.fractionLength(0...2))) + " km").tag(km)
                                        }
                                    }
                                    .labelsHidden()
                                }
                            }
                            .pickerStyle(.menu)
                        } else {
                            HStack {
                                Slider(value: $brief.distanceKilometers,
                                       in: 1...30, step: 0.5)
                                Text(String(format: "%.1f km", brief.distanceKilometers))
                                    .monospacedDigit().frame(minWidth: 72, alignment: .trailing)
                            }
                        }
                    }
                    Toggle(tr("Duration", "Varighet"), isOn: $brief.useDuration)
                        .tint(ATHLTHTrainDesign.bronze)
                    if brief.useDuration {
                        Picker(tr("Target time", "Ønsket tid"),
                               selection: $brief.durationMinutes) {
                            ForEach(Array(Set(Array(stride(from: 15, through: 180, by: 5)) + [brief.durationMinutes])).sorted(),
                                    id: \.self) { time in
                                Text("\(time) min").tag(time)
                            }
                        }
                    }
                    HStack {
                        Text(tr("Expected pace", "Forventet tempo"))
                        Spacer()
                        TextField(" ", text: $paceText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(minWidth: 58, idealWidth: 80)
                            .accessibilityLabel(tr("Expected pace in minutes and seconds", "Forventet tempo i minutter og sekunder"))
                        Text("min/km").foregroundStyle(.secondary)
                    }
                    if !validPace {
                        Text("Skriv for eksempel 5:30 eller 5,5 min/km.")
                            .font(.caption).foregroundStyle(.orange)
                    } else if brief.useDuration && paceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Coach bruker et estimert tempo for å beregne distanse fra ønsket tid.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section(tr("Starting point", "Startsted")) {
                    Picker("Start", selection: $startScope) {
                        ForEach(StartScope.allCases.filter { $0 != .map || initialSearchRegion != nil || initialSearchCenter != nil }) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }
                    if startScope == .custom {
                        TextField("Adresse, turparkering eller holdeplass", text: $startQuery)
                            .onSubmit { searchStartPlaces() }
                        Button("Søk etter startsted", action: searchStartPlaces)
                            .disabled(startSearching || startQuery.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                        if startSearching { ProgressView().font(.caption) }
                        if let startSearchMessage { Text(startSearchMessage).font(.caption).foregroundStyle(.secondary) }
                        if let customStart {
                            Label(customStart.name ?? "Valgt startsted", systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold))
                        }
                        ForEach(Array(startResults.enumerated()), id: \.offset) { entry in
                            Button {
                                customStart = entry.element
                                startResults = []
                                generationTask?.cancel(); suggestions = []; selectedID = nil
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(entry.element.name ?? "Startsted")
                                    if let address = entry.element.placemark.title { Text(address).font(.caption2).foregroundStyle(.secondary) }
                                }
                            }.buttonStyle(.borderless)
                        }
                    }
                    if startScope == .nearby {
                        Picker(tr("Maximum distance to start", "Maks avstand til start"),
                               selection: $brief.startRadiusKilometers) {
                            ForEach(Array(Set([0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 30.0, brief.startRadiusKilometers])).sorted(), id: \.self) {
                                Text(String(format: "%.1f km", $0)).tag($0)
                            }
                        }
                    }
                }

                Section("Rutetype") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(ATHLTHCoachRouteBrief.RouteShape.allCases) { shape in
                            Button {
                                brief.routeShape = shape
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: routeShapeIcon(shape))
                                        .font(.caption.weight(.semibold))
                                    Text(routeShapeName(shape))
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 9)
                                .frame(minHeight: 36)
                                .foregroundStyle(brief.routeShape == shape ? ATHLTHTrainDesign.bronze : ATHLTHPlanDesign.ink)
                                .background(brief.routeShape == shape ? ATHLTHPlanDesign.selectedSurface : Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(brief.routeShape == shape ? ATHLTHTrainDesign.bronze : Color.clear, lineWidth: 1) }
                            }.buttonStyle(.plain)
                            .accessibilityAddTraits(brief.routeShape == shape ? .isSelected : [])
                        }
                    }
                }

                Section(tr("Terrain and surroundings", "Underlag og omgivelser")) {
                    Picker(tr("Preferred surface", "Ønsket underlag"),
                           selection: $brief.surface) {
                        ForEach(ATHLTHCoachRouteBrief.Surface.allCases) {
                            Text($0.title).tag($0)
                        }
                    }
                    Picker(tr("Surroundings", "Omgivelser"),
                           selection: $brief.setting) {
                        ForEach(ATHLTHCoachRouteBrief.Setting.allCases) {
                            Text($0.title).tag($0)
                        }
                    }
                    Menu {
                        ForEach(ATHLTHCoachRouteBrief.Surrounding.allCases) { choice in
                            Button {
                                if brief.surroundings.contains(choice) { brief.surroundings.remove(choice) }
                                else { brief.surroundings.insert(choice) }
                            } label: {
                                Label(choice.title, systemImage: brief.surroundings.contains(choice) ? "checkmark.circle.fill" : "circle")
                            }
                        }
                        Button("Nullstill omgivelser") { brief.surroundings.removeAll() }
                    } label: {
                        HStack {
                            Text("Miljø")
                            Spacer()
                            Text(brief.surroundings.isEmpty ? "Alle" : ATHLTHCoachRouteBrief.Surrounding.allCases.filter { brief.surroundings.contains($0) }.map(\.title).joined(separator: ", "))
                                .lineLimit(2).foregroundStyle(.secondary)
                        }
                    }
                    if !completedRouteIDs.isEmpty {
                        Toggle("Prioriter ruter jeg ikke har gjennomført", isOn: $preferNewRoutes)
                    }
                    Toggle(tr("Prefer quiet roads", "Foretrekk lite trafikk"),
                           isOn: $brief.avoidBusyRoads)
                    Picker(tr("Elevation", "Høydeprofil"), selection: $brief.elevation) {
                        ForEach(ATHLTHCoachRouteBrief.Elevation.allCases) { elevation in
                            Text(elevation.title).tag(elevation)
                        }
                    }
                    Text(tr("Elevation is estimated with Kartverket. Route coordinates are sent to the terrain service when you create a route.", "Høydeprofil beregnes med Kartverket når du lager en rute. Rutekoordinater sendes til høydetjenesten."))
                        .font(.caption2).foregroundStyle(.secondary)
                }

                if brief.validationMessage != nil || failureMessage != nil {
                    Section {
                        if let message = brief.validationMessage {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        }
                        if let failureMessage {
                            Label(failureMessage, systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                } else if let selected {
                    routeResultSections(selected)
                }
            }
            .disabled(isInterpreting)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                routeCreationFooter
            }
            .navigationTitle(discoveryMode ? tr("Discover a route", "Oppdag rute") : tr("ATHLTH Coach Route Builder", "Lag rute med ATHLTH Coach"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showingFullMap) {
                NavigationStack {
                    if let selected {
                        ATHLTHCoachSelectedRouteMap(item: selected, initialPosition: mapPosition,
                                                    cues: mapCues, fullScreen: true)
                            .id(selected.id)
                            .navigationTitle(tr("Route", "Rute"))
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button(tr("Done", "Ferdig")) { showingFullMap = false }
                                }
                            }
                    }
                }
            }
            .sheet(item: $quickTrainRoute) { route in
                if brief.activity == .walking {
                    ATHLTHWalkingRouteQuickTrainSheet(route: route)
                } else {
                    ATHLTHRouteQuickTrainSheet(route: route)
                }
            }
            .sheet(item: $routeToSchedule) { route in
                NavigationStack {
                    Form {
                        Section {
                            Text(route.title).font(.headline)
                            Text(String(format: "%.1f km", route.distanceKilometers))
                                .foregroundStyle(.secondary)
                            DatePicker(tr("Date and time", "Dato og tid"), selection: $scheduleDate,
                                       in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            Text(tr("The route is saved privately with the planned workout.",
                                    "Ruten lagres privat sammen med den planlagte økten."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .navigationTitle(tr("Plan workout", "Planlegg økt"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("Cancel", "Avbryt")) { routeToSchedule = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Schedule", "Planlegg")) { schedule(route) }
                                .disabled(scheduleDate < Date())
                        }
                    }
                }
            }
            .task { locationStore.start() }
            .onDisappear { generationTask?.cancel(); startSearchTask?.cancel(); requestTask?.cancel(); locationStore.stop() }
            .onChange(of: selectedID) { _, _ in terrainRequestedID = nil; weatherRouteID = nil; routeWeatherSnapshot = nil; routeWeatherLoading = false }
            .task(id: weatherRouteID) {
                guard let id = weatherRouteID, let item = selected, item.id == id else { return }
                let weather = CommunityEventWeatherStore()
                await weather.load(latitude: item.start.latitude, longitude: item.start.longitude, startsAt: Date())
                guard !Task.isCancelled, weatherRouteID == id, selectedID == id else { return }
                routeWeatherSnapshot = weather.forecastUnavailable ? nil : weather.snapshot
                routeWeatherLoading = false
            }
            .task(id: terrainRequestedID) {
                guard let id = terrainRequestedID, let item = selected, item.id == id else { return }
                let account = session.profile.userID
                let route = TrainingRoute(id: id, ownerID: account, title: "Terrain preview",
                    visibility: .privateOnly, coordinates: item.coordinates.enumerated().map {
                        RouteCoordinate(latitude: $0.element.latitude, longitude: $0.element.longitude, altitude: nil, sequence: $0.offset)
                    }, distanceKilometers: item.distanceMeters / 1000,
                    elevationGainMeters: nil, importedFilename: nil, createdAt: Date())
                let heights = await ATHLTHRouteTerrainElevation.load(route)
                guard !Task.isCancelled, terrainRequestedID == id,
                      selectedID == id, session.profile.userID == account else { return }
                if let heights, let summary = ATHLTHRouteMiniElevationPolicy.terrainSummary(heights) {
                    terrainResults[id] = summary
                    terrainFailureID = nil
                } else { terrainFailureID = id }
                terrainRequestedID = nil
            }
            .onChange(of: startScope) { _, scope in
                brief.startMode = (scope == .current || scope == .custom) ? .current : .nearby
                generationTask?.cancel()
                suggestions = []
                selectedID = nil
                previousResult = nil
                resultBrief = nil
            }
            .onChange(of: paceText) { _, text in
                brief.paceMinutesPerKilometer = ATHLTHCoachRouteBrief.parsePace(text) ?? brief.activity.defaultPace
                generationTask?.cancel()
                suggestions = []
                selectedID = nil
                previousResult = nil
                resultBrief = nil
            }
            .onChange(of: preferNewRoutes) { _, _ in
                generationTask?.cancel()
                suggestions = []
                selectedID = nil
                previousResult = nil
                resultBrief = nil
            }
            .onChange(of: allowTerrainLookup) { _, _ in
                generationTask?.cancel()
                suggestions = []
                selectedID = nil
                previousResult = nil
                resultBrief = nil
            }
            .onChange(of: brief) { _, updated in
                if (isGenerating && generationBrief == updated) || resultBrief == updated { return }
                generationTask?.cancel()
                suggestions = []
                selectedID = nil
                previousResult = nil
            }
        }
    }

    private static let standardDistances = [0.8] + Array(stride(from: 1.0, through: 30.0, by: 0.5))

    private func distancePickerValues(including value: Double) -> [Double] {
        let values = Self.standardDistances
        guard value.isFinite, (0.8...30).contains(value), !values.contains(value) else { return values }
        return (values + [value]).sorted()
    }

    // Only the chosen route owns a live map. Alternative cards are text-only,
    // so scrolling or weather updates never build duplicate map previews.
    @ViewBuilder
    private func routeResultSections(_ item: ATHLTHCoachRouteSuggestion) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    Label(item.id == suggestions.first?.id
                          ? tr("Coach recommendation", "Coach anbefaler")
                          : tr("Selected route", "Valgt rute"), systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Spacer(minLength: 4)
                    Button {
                        showingSettings = true
                    } label: {
                        Label(tr("Edit", "Endre"), systemImage: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                }
                Text(item.sourceTrail?.name ?? routeShapeName(item.shape))
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if !showingFullMap {
                    ATHLTHCoachSelectedRouteMap(item: item, initialPosition: mapPosition, cues: mapCues)
                        .equatable()
                        .id(item.id)
                }
                HStack(spacing: 12) {
                    Button {
                        showingFullMap = true
                    } label: {
                        Label(tr("Full map", "Stort kart"), systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    if item.shape == .loop && item.sourceTrail == nil {
                        Button {
                            reverseLoop(item)
                        } label: {
                            Label(tr("Reverse", "Snu retning"), systemImage: "arrow.left.arrow.right")
                        }
                        .disabled(!canUseResult)
                    }
                    Spacer(minLength: 0)
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.borderless)
                HStack(alignment: .top, spacing: 12) {
                    resultMetric("point.topleft.down.to.point.bottomright.curvepath",
                                 String(format: "%.1f km", item.distanceMeters / 1000), tr("Distance", "Distanse"))
                    resultMetric("clock", String(format: "ca. %.0f min", item.predictedRunMinutes), tr("Duration", "Varighet"))
                    resultMetric("mountain.2", (terrainResults[item.id]?.ascentMeters ?? item.sourceTrail?.elevationGainMeters)
                        .map { String(format: "≈%.0f hm", $0) } ?? "–", tr("Elevation gain", "Stigning"))
                }
                Divider()
                Label(surfaceLabels[item.id] ?? tr("Surface unknown", "Underlag ukjent"), systemImage: "road.lanes")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Label(item.shape.title, systemImage: routeShapeIcon(item.shape))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                if let trail = item.sourceTrail {
                    Text(trail.source == "kartverket_turrutebasen" ? "Kartverket · Turrutebasen" : "Kartlagt turløype · OpenStreetMap")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if isGenerating {
                    Label(tr("Finding new routes; the previous result is shown.", "Finner nye ruter · viser forrige forslag"),
                          systemImage: "hourglass").font(.caption).foregroundStyle(.secondary)
                }
                if let failureMessage {
                    Label(failureMessage, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button {
                        quickTrainRoute = makeRoute(item)
                    } label: {
                        Label(tr("Train here", "Tren her"), systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    Button {
                        scheduleDate = Date().addingTimeInterval(3600)
                        routeToSchedule = makeRoute(item)
                    } label: {
                        Label(tr("Plan workout", "Planlegg økt"), systemImage: "calendar")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
                .disabled(!canUseResult)
            }
            .padding(.vertical, 8)
        }
        .listRowBackground(ATHLTHPlanDesign.surface)

        if suggestions.count > 1 {
            Section(tr("Other routes", "Andre ruteforslag")) {
                ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, candidate in
                    Button {
                        selectedID = candidate.id
                        updateMap(for: candidate)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: selectedID == candidate.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(candidate.sourceTrail?.name ?? alternativeTitle(candidate, index: index))
                                    .font(.subheadline.weight(.semibold))
                                Text(candidate.shape.title + String(format: " · %.0f min", candidate.predictedRunMinutes) +
                                     (knownAscent(candidate).map { String(format: " · ≈%.0f hm", $0) } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(String(format: "%.1f km", candidate.distanceMeters / 1000))
                                .font(.subheadline.weight(.medium)).monospacedDigit()
                        }
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedID == candidate.id ? [.isSelected] : [])
                }
            }
        }

        Section {
            DisclosureGroup {
                terrainCheck(for: item)
                surfaceSummary(for: item)
            } label: {
                Label(tr("Terrain and surface", "Terreng og underlag"), systemImage: "mountain.2")
                    .font(.subheadline.weight(.medium))
            }
            DisclosureGroup {
                recommendationDetails(for: item)
            } label: {
                Label(tr("Why this route?", "Hvorfor denne ruten?"), systemImage: "sparkles")
                    .font(.subheadline.weight(.medium))
            }
            DisclosureGroup {
                weatherDetails(for: item)
            } label: {
                Label(tr("Weather at start", "Vær ved startstedet"), systemImage: "cloud.sun")
                    .font(.subheadline.weight(.medium))
            }
            DisclosureGroup {
                refinementControls
            } label: {
                Label(tr("Refine route", "Tilpass ruteforslaget"), systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.medium))
            }
        }
        Section {
            TextField(tr("Route name (optional)", "Rutenavn (valgfritt)"), text: $customTitle)
            Button {
                seedRotation += 1
                generate()
            } label: {
                Label(tr("Find another route", "Finn ny rute"), systemImage: "arrow.clockwise")
            }
            .disabled(isGenerating || isInterpreting || hasUninterpretedRequest)
            if previousResult != nil {
                Button {
                    restorePreviousResult()
                } label: {
                    Label(tr("Previous suggestion", "Forrige ruteforslag"), systemImage: "arrow.uturn.backward")
                }
                .disabled(isGenerating || isInterpreting)
            }
        }
    }

    private func resultMetric(_ icon: String, _ value: String, _ title: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var routeCreationFooter: some View {
        VStack(spacing: 8) {
            if hasUninterpretedRequest {
                Text(tr("Coach will interpret your request before creating a route.", "Coach tolker ønskene dine før ruten lages."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                if hasUninterpretedRequest {
                    interpretRequest()
                } else if let selected, !showingSettings, canUseResult {
                    save(selected)
                } else {
                    generate()
                }
            } label: {
                HStack(spacing: 8) {
                    if isGenerating || isInterpreting { ProgressView().tint(.white) }
                    Label(isInterpreting ? tr("Interpreting…", "Tolker ønskene…") :
                            isGenerating ? tr("Finding routes…", "Finner ruter…") :
                            (canUseResult && !showingSettings
                             ? tr("Save selected route", "Lagre rute") : tr("Create route", "Lag rute")),
                          systemImage: canUseResult && !showingSettings ? "checkmark.circle.fill" : "sparkles")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHPlanDesign.accentInk)
            .disabled(isGenerating || isInterpreting || (!hasUninterpretedRequest && (brief.validationMessage != nil || !validPace)))
            .accessibilityIdentifier("athlth-coach-route-create")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func interpretRequest() {
        let text = routeRequest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isInterpreting, !isGenerating else { return }
        let previous = brief
        isInterpreting = true
        requestMessage = nil
        requestTask?.cancel()
        requestTask = Task { @MainActor in
            defer { isInterpreting = false }
            do {
                let result = try await ATHLTHCoachRouteIntent.interpret(text, preserving: previous)
                try Task.checkCancellation()
                guard routeRequest.trimmingCharacters(in: .whitespacesAndNewlines) == text,
                      brief == previous else { return }
                let updated = result.brief
                brief = updated
                if ATHLTHCoachRouteIntent.explicitPace(in: text.lowercased()) != nil ||
                   (updated.paceMinutesPerKilometer != previous.paceMinutesPerKilometer &&
                    result.patch?.paceMinutesPerKilometer != nil) {
                    let seconds = Int((updated.paceMinutesPerKilometer * 60).rounded())
                    paceText = String(format: "%d:%02d", seconds / 60, seconds % 60)
                } else if updated.activity != previous.activity {
                    paceText = ""
                }
                if let scope = result.patch?.startScope.flatMap(StartScope.init(rawValue:)),
                   scope != .map || initialSearchRegion != nil || initialSearchCenter != nil {
                    startScope = scope
                    if scope == .custom, let query = result.patch?.startQuery?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !query.isEmpty {
                        customStart = nil
                        startQuery = String(query.prefix(200))
                        startResults = []
                        searchStartPlaces()
                    }
                } else if updated.startMode != previous.startMode {
                    startScope = updated.startMode == .nearby ? .nearby : .current
                }
                if let prefer = result.patch?.preferNewRoutes { preferNewRoutes = prefer }
                if updated != previous { selectedPlanTitle = nil }
                interpretedRequest = text
                requestMessage = result.usedAI
                    ? tr("Coach interpreted your request. Review the settings, then create a route.", "Coach har tolket ønskene dine. Kontroller innstillingene og trykk Lag rute.")
                    : tr("Local rules interpreted your request. Apple Intelligence was unavailable or could not respond. Review the settings.", "Ønskene er tolket med lokale regler. Apple Intelligence var ikke tilgjengelig eller kunne ikke svare. Kontroller innstillingene.")
            } catch is CancellationError {
                return
            } catch {
                requestMessage = tr("Could not interpret the request. Try again or choose settings manually.", "Kunne ikke tolke ønskene. Prøv igjen eller velg innstillingene manuelt.")
            }
        }
    }

    private func weatherDetails(for item: ATHLTHCoachRouteSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Vær ved startstedet", systemImage: "cloud.sun").font(.subheadline.weight(.semibold))
            if weatherRouteID == item.id {
                if routeWeatherLoading { ProgressView("Henter prognose…").font(.caption) }
                else if let weather = routeWeatherSnapshot {
                    Label(String(format: "%.0f °C", weather.temperatureCelsius), systemImage: weather.symbolName).font(.caption.weight(.semibold))
                    if let wind = weather.windSpeedKilometersPerHour { Text(String(format: "Vind: %.0f km/t", wind)).font(.caption) }
                    if let rain = weather.precipitationProbabilityPercent { Text("Sannsynlighet for nedbør: \(rain) %").font(.caption) }
                    Text(weather.forecastAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2)
                    Text("Prognose fra Open-Meteo, ikke bekreftede forhold langs ruten. Vurder is, snø og dagslys før avreise.").font(.caption2).foregroundStyle(.secondary)
                } else { Text("Værprognosen er ikke tilgjengelig.").font(.caption).foregroundStyle(.secondary) }
            } else {
                Button("Sjekk vær nå") { routeWeatherSnapshot = nil; routeWeatherLoading = true; weatherRouteID = item.id }.buttonStyle(.borderless)
                Text("Startstedets koordinater sendes til værtjenesten ved aktivt valg.").font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 5)
    }

    private var refinementControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                refinementChip("Lengre", "plus") { refineDistance(by: 1) }
                refinementChip("Kortere", "minus") { refineDistance(by: -1) }
                refinementChip("Flatere", "mountain.2") { refine { $0.elevation = .flat } }
                refinementChip("Mer natur", "leaf") { refine { $0.setting = .quietNature } }
                refinementChip("Mindre asfalt", "figure.walk") { refine { $0.surface = .path } }
                refinementChip("Ny retning", "arrow.clockwise") { seedRotation += 1; generate() }
            }
            HStack {
                TextField("Beskriv ønsket endring", text: $routeRequest)
                    .submitLabel(.search)
                    .onSubmit { showingSettings = true; interpretRequest() }
                Button {
                    showingSettings = true
                    interpretRequest()
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .buttonStyle(.borderless)
                .disabled(!hasUninterpretedRequest)
            }
            if !completedRouteIDs.isEmpty && !preferNewRoutes {
                Button("Prioriter ruter jeg ikke har gjennomført") {
                    showingSettings = true
                    preferNewRoutes = true
                }.buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 6)
        .disabled(isGenerating || isInterpreting)
    }

    private func refinementChip(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 38)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
        }.buttonStyle(.plain)
    }

    private func refine(_ edit: (inout ATHLTHCoachRouteBrief) -> Void) {
        guard !isGenerating, !isInterpreting else { return }
        var updated = brief
        edit(&updated)
        if updated != brief { brief = updated }
        seedRotation += 1
        generate()
    }

    private func refineDistance(by kilometers: Double) {
        refine { updated in
            if updated.useDistance {
                if let upper = updated.maximumDistanceKilometers {
                    let newUpper = min(30, max(0.8, upper + kilometers))
                    updated.maximumDistanceKilometers = newUpper
                    if updated.distanceKilometers > 0 {
                        updated.distanceKilometers = min(newUpper, max(0.8, updated.distanceKilometers + kilometers))
                    }
                } else {
                    updated.distanceKilometers = min(30, max(0.8, updated.distanceKilometers + kilometers))
                }
            } else {
                updated.durationMinutes = min(180, max(15, updated.durationMinutes + Int(kilometers * 10)))
            }
        }
    }

    private func knownAscent(_ item: ATHLTHCoachRouteSuggestion) -> Double? {
        terrainResults[item.id]?.ascentMeters ?? item.sourceTrail?.elevationGainMeters
    }

    private func alternativeTitle(_ item: ATHLTHCoachRouteSuggestion, index: Int) -> String {
        if index == 0 { return tr("Recommended", "Anbefalt") }
        let gains = suggestions.compactMap { candidate -> (UUID, Double)? in
            knownAscent(candidate).map { (candidate.id, $0) }
        }
        if gains.count == suggestions.count, gains.min(by: { $0.1 < $1.1 })?.0 == item.id,
           let min = gains.map({ $0.1 }).min(), let max = gains.map({ $0.1 }).max(), max - min >= 5 {
            return tr("Least ascent", "Minst stigning")
        }
        if let shortest = suggestions.min(by: { $0.distanceMeters < $1.distanceMeters }),
           shortest.id == item.id,
           (suggestions.map(\.distanceMeters).max() ?? item.distanceMeters) - item.distanceMeters >= 150 {
            return tr("Shortest", "Korteste rute")
        }
        return tr("Alternative", "Alternativ") + " \(index + 1)"
    }

    private func restorePreviousResult() {
        guard let previous = previousResult, !isGenerating else { return }
        brief = previous.brief
        resultBrief = previous.brief
        suggestions = previous.suggestions
        terrainResults = previous.terrain
        surfaceLabels = previous.surfaces
        selectedID = previous.selectedID
        previousResult = nil
        failureMessage = nil
        if let item = suggestions.first(where: { $0.id == selectedID }) { updateMap(for: item) }
        showingSettings = false
    }

    private func reverseLoop(_ item: ATHLTHCoachRouteSuggestion) {
        guard canUseResult, item.shape == .loop, item.sourceTrail == nil,
              let last = item.coordinates.last, let first = item.coordinates.first,
              MKMapPoint(last).distance(to: MKMapPoint(first)) <= 30,
              let index = suggestions.firstIndex(where: { $0.id == item.id }) else { return }
        let reversed = ATHLTHCoachRouteSuggestion(
            coordinates: Array(item.coordinates.reversed()), start: last,
            distanceMeters: item.distanceMeters, predictedRunMinutes: item.predictedRunMinutes,
            distanceFromUserMeters: item.distanceFromUserMeters, score: item.score,
            variation: item.variation, shape: item.shape)
        if let summary = terrainResults[item.id] {
            terrainResults[reversed.id] = ATHLTHRouteMiniElevationPolicy.Summary(
                profile: Array(summary.profile.reversed()), ascentMeters: summary.descentMeters,
                descentMeters: summary.ascentMeters, difficulty: summary.difficulty,
                isTerrainEstimate: summary.isTerrainEstimate)
        }
        surfaceLabels[reversed.id] = surfaceLabels[item.id]
        suggestions[index] = reversed
        selectedID = reversed.id
        updateMap(for: reversed)
        failureMessage = tr("Direction reversed. Access in the reverse direction has not been independently verified.",
                            "Retningen er snudd. Adgang i motsatt retning er ikke kontrollert på nytt.")
    }

    private func recommendationDetails(for item: ATHLTHCoachRouteSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Derfor foreslår Coach ruten", systemImage: "sparkles").font(.subheadline.weight(.semibold))
            Label("Rutens lengde og form passer valgene dine", systemImage: "checkmark.circle").font(.caption)
            if let trail = item.sourceTrail {
                Label("Bygger på en kartlagt turrute", systemImage: "map").font(.caption)
                if !completedRouteIDs.isEmpty && !completedRouteIDs.contains(trail.id) {
                    Label("Ikke funnet i din koblede økthistorikk", systemImage: "sparkle").font(.caption)
                }
            }
            if let distance = distanceToStart(item) {
                Text(String(format: "%.1f km i luftlinje til startstedet", distance / 1000)).font(.caption)
            }
            Text("Trafikk, parkering, adgang og dagens stiforhold er ikke bekreftet.").font(.caption2).foregroundStyle(.secondary)
        }.padding(.vertical, 5)
    }

    private func routeShapeIcon(_ shape: ATHLTHCoachRouteBrief.RouteShape) -> String {
        switch shape {
        case .automatic: "sparkles"
        case .oneWay: "arrow.right"
        case .outAndBack: "arrow.left.arrow.right"
        case .loop: "arrow.clockwise"
        }
    }

    private func routeShapeName(_ shape: ATHLTHCoachRouteBrief.RouteShape) -> String {
        switch shape {
        case .automatic: "Automatisk"
        case .oneWay: "Én vei · A–B"
        case .outAndBack: "Tur-retur"
        case .loop: "Rundløype"
        }
    }

    private func surfaceSummary(
        for item: ATHLTHCoachRouteSuggestion
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(tr("Surface estimate", "Estimert underlag"))
                .font(.subheadline.weight(.semibold))
            Text(surfaceLabels[item.id] ?? tr(
                "Surface unknown",
                "Underlag ukjent"
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(tr(
                "A surface label is inferred only from a matching cached Kartverket route. It is not a measurement. Traffic and current trail conditions are not verified.",
                "Underlag utledes bare fra en samsvarende, lagret Kartverket-rute. Det er ikke en måling. Trafikk og dagens stiforhold er ikke verifisert."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            Text(tr(
                "Calculated distance matches your request.",
                "Beregnet rutelengde samsvarer med distansevalget."
            ))
            .font(.caption2)
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
        }
        .padding(.vertical, 5)
    }

    private func terrainCheck(for item: ATHLTHCoachRouteSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Terrain check", "Terrengkontroll"))
                .font(.subheadline.weight(.semibold))
            if let summary = terrainResults[item.id] {
                ATHLTHRouteMiniElevationView(summary: summary)
                if let gain = summary.ascentMeters {
                    let perKm = gain / max(0.1, item.distanceMeters / 1000)
                    Text(tr("Estimated climbing", "Estimert stigning") + String(format: ": ≈%.0f hm · %.1f hm/km", gain, perKm))
                        .font(.caption.weight(.medium))
                    if brief.preferLessClimbing && perKm > 10 {
                        Label(tr("More climbing than a flat route. Consider another suggestion.", "Mer stigning enn en flat rute. Vurder et annet forslag."), systemImage: "mountain.2")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(tr("Terrain estimate from Kartverket, not a measurement of surface or traffic.", "Terrengestimat fra Kartverket, ikke målt underlag eller trafikk."))
                    .font(.caption2).foregroundStyle(.secondary)
            } else if terrainRequestedID == item.id {
                ProgressView(tr("Checking terrain…", "Sjekker terreng…")).font(.caption)
            } else {
                Button {
                    terrainFailureID = nil
                    terrainRequestedID = item.id
                } label: {
                    Label(tr("Check elevation", "Sjekk høydemeter"), systemImage: "mountain.2")
                        .font(.caption.weight(.semibold))
                }
                Text(tr("Only when selected: route coordinates are sent to Kartverket to estimate elevation.", "Kun ved aktivt valg: rutens koordinater sendes til Kartverket for å estimere høydemeter."))
                    .font(.caption2).foregroundStyle(.secondary)
                if terrainFailureID == item.id {
                    Text(tr("Terrain data unavailable for this route.", "Høydedata er ikke tilgjengelige for denne ruten."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 5)
    }

    private func applyTodayPlan() {
        let now = Date()
        var candidates = session.activePlan.map { session.plannedSessions(on: now, in: $0) } ?? []
        candidates += session.standalonePlannedSessions.filter {
            $0.scheduledStart.map { Calendar.current.isDate($0, inSameDayAs: now) } == true
        }
        guard let workout = candidates.first(where: {
            ($0.kind == .running || $0.kind == .walking) && $0.cancelledAt == nil &&
            ($0.targetDistanceKilometers.map { $0.isFinite && (0.8...30).contains($0) } == true ||
             $0.durationMinutes.map { (15...180).contains($0) } == true)
        }) else {
            requestMessage = tr("No running or walking workout with a supported distance or duration today.", "Ingen løpe- eller gåøkt med støttet distanse eller varighet i dagens plan.")
            return
        }
        var updated = brief
        updated.hikePreference = nil
        updated.selectActivity(workout.kind == .walking ? .walking : .running)
        if let distance = workout.targetDistanceKilometers, distance.isFinite, (0.8...30).contains(distance) {
            updated.useDistance = true
            updated.distanceKilometers = distance
            updated.maximumDistanceKilometers = nil
        } else { updated.useDistance = false }
        if let duration = workout.durationMinutes, (15...180).contains(duration) {
            updated.useDuration = true
            updated.durationMinutes = duration
        } else { updated.useDuration = false }
        if let pace = workout.targetPaceSecondsPerKilometer, pace.isFinite, (240...720).contains(pace) {
            updated.paceMinutesPerKilometer = pace / 60
            paceText = String(format: "%d:%02d", Int(pace) / 60, Int(pace) % 60)
        } else {
            paceText = ""
            updated.paceMinutesPerKilometer = updated.activity.defaultPace
        }
        updated.routeShape = .loop
        brief = updated
        selectedPlanTitle = workout.title
        // The explicitly selected plan replaces any pending free-text request.
        routeRequest = ""
        interpretedRequest = ""
        requestMessage = tr("Review the distance, time and pace. The planned workout is not modified.", "Kontroller distanse, tid og tempo. Den planlagte økten endres ikke.")
    }

    private func distanceToStart(_ item: ATHLTHCoachRouteSuggestion) -> Double? {
        guard startScope != .current, let user = locationStore.location else { return nil }
        return user.distance(from: CLLocation(latitude: item.start.latitude, longitude: item.start.longitude))
    }

    private func searchStartPlaces() {
        let query = startQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2, !startSearching else { return }
        startSearching = true; startSearchMessage = nil; startResults = []
        startSearchTask?.cancel()
        startSearchTask = Task { @MainActor in
            defer { startSearching = false }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            if let region = initialSearchRegion { request.region = region }
            do {
                let response = try await MKLocalSearch(request: request).start()
                guard !Task.isCancelled, startScope == .custom, startQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
                startResults = Array(response.mapItems.prefix(8))
                if startResults.isEmpty { startSearchMessage = "Fant ingen steder som passer søket." }
            } catch {
                guard !Task.isCancelled else { return }
                startSearchMessage = "Kunne ikke søke etter startsted. Prøv igjen."
            }
        }
    }

    private func generate() {
        guard !isGenerating,
              brief.validationMessage == nil, validPace else { return }
        if startScope == .custom && customStart == nil { failureMessage = "Velg et startsted fra søkeresultatene først."; return }
        let anchor = startScope == .custom ? customStart.map { CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude) } : (useMapCenter ? initialSearchCenter.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) } : locationStore.location)
        guard let location = anchor else {
            failureMessage = tr(
                "Your location is unavailable. Allow location access in Settings.",
                "Posisjonen er ikke tilgjengelig. Tillat posisjonstilgang i Innstillinger."
            )
            return
        }
        var requestBrief = brief
        requestBrief.startMode = exactStart ? .current : .nearby
        if startScope == .city { requestBrief.startRadiusKilometers = 20 }
        if startScope == .map, let region = initialSearchRegion {
            let edge = CLLocation(latitude: region.center.latitude + region.span.latitudeDelta / 2,
                                  longitude: region.center.longitude + region.span.longitudeDelta / 2)
            requestBrief.startRadiusKilometers = max(0.15, min(30, location.distance(from: edge) / 1000))
        }
        let selectedBrief = requestBrief
        let originalBrief = brief
        let selectedScope = startScope
        let checkTerrain = allowTerrainLookup
        let newRoutes = preferNewRoutes
        let account = session.profile.userID
        let rotation = seedRotation
        if let resultBrief, !suggestions.isEmpty {
            previousResult = ResultSnapshot(brief: resultBrief, suggestions: suggestions,
                selectedID: selectedID, terrain: terrainResults, surfaces: surfaceLabels)
        }
        terrainRequestedID = nil
        terrainFailureID = nil
        isGenerating = true
        generationBrief = originalBrief
        failureMessage = nil
        generationTask = Task { @MainActor in
            defer { isGenerating = false; generationBrief = nil }
            do {
                var availableTrails = publicTrails
                if selectedBrief.prefersNatureRoute || selectedBrief.hikePreference != nil || !selectedBrief.surroundings.isEmpty || newRoutes {
                    if selectedScope == .map, let region = initialSearchRegion {
                        await coachTrailDiscovery.refresh(in: region)
                    } else {
                        await coachTrailDiscovery.refresh(near: location,
                            radiusKilometers: min(20, max(3, selectedBrief.startRadiusKilometers)), force: true)
                    }
                    try Task.checkCancellation()
                    var seen = Set(coachTrailDiscovery.trails.map(\.id))
                    availableTrails = coachTrailDiscovery.trails + publicTrails.filter { seen.insert($0.id).inserted }
                }
                var results = try await ATHLTHCoachRouteGenerator.generate(
                    brief: selectedBrief, location: location,
                    startRegion: selectedScope == .map ? initialSearchRegion : nil,
                    requireSameCity: selectedScope == .city,
                    publicTrails: availableTrails,
                    deprioritizedTrailIDs: newRoutes ? completedRouteIDs : [],
                    seedRotation: rotation
                )
                var summaries: [UUID: ATHLTHRouteMiniElevationPolicy.Summary] = [:]
                var labels: [UUID: String] = [:]
                var penalties: [UUID: Double] = [:]
                for item in results {
                    try Task.checkCancellation()
                    let route = TrainingRoute(id: item.id, ownerID: account, title: "Coach preview",
                        visibility: .privateOnly, coordinates: item.coordinates.enumerated().map {
                            RouteCoordinate(latitude: $0.element.latitude, longitude: $0.element.longitude, altitude: nil, sequence: $0.offset)
                        }, distanceKilometers: item.distanceMeters / 1000, elevationGainMeters: nil,
                        importedFilename: nil, createdAt: Date())
                    let raw = item.sourceTrail?.source == "kartverket_turrutebasen" ? item.sourceTrail?.surfaceSummary : ATHLTHRouteDetailsPolicy.kartverketSurfaceRaw(for: route, candidates: availableTrails)
                    let categories = Set(ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages(raw).keys)
                    labels[item.id] = ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel(raw)
                    if checkTerrain, let heights = await ATHLTHRouteTerrainElevation.load(route),
                       let summary = ATHLTHRouteMiniElevationPolicy.terrainSummary(heights) {
                        summaries[item.id] = summary
                    }
                    penalties[item.id] = ATHLTHCoachRouteGenerator.preferencePenalty(
                        brief: selectedBrief, ascentMeters: summaries[item.id]?.ascentMeters,
                        distanceMeters: item.distanceMeters, surfaceCategories: categories)
                }
                // Measured/known preferences precede distance tie-breaking.
                func rank(_ item: ATHLTHCoachRouteSuggestion) -> Double {
                    item.score + (penalties[item.id] ?? 0)
                }
                results.sort { rank($0) < rank($1) }
                // Apple Intelligence can choose among similarly scored real candidates.
                // It gets only anonymous route facts, not coordinates or profile data.
                if !newRoutes, !interpretedRequest.isEmpty, let best = results.first {
                    let shortlist = results.filter { rank($0) <= rank(best) + 0.08 }
                    if shortlist.count > 1 {
                        let options = shortlist.map { item in
                            let ascent = summaries[item.id]?.ascentMeters.map { String(format: "%.0f m", $0) } ?? "unknown"
                            return "Distance: \(item.distanceMeters / 1000) km; elevation gain: \(ascent); surface: \(labels[item.id] ?? "unknown"); shape: \(item.shape.rawValue)"
                        }
                        let context = "Choose a route for \(selectedBrief.activity.rawValue), distance from \(selectedBrief.distanceRangeMeters.map { $0.lowerBound / 1000 } ?? selectedBrief.targetMeters / 1000) to \(selectedBrief.distanceRangeMeters.map { $0.upperBound / 1000 } ?? selectedBrief.targetMeters / 1000) km, surface \(selectedBrief.surface.rawValue), elevation \(selectedBrief.elevation.rawValue). Uphill energy cost increases with gradient (Minetti et al., 2002, doi:10.1152/japplphysiol.01177.2001). Surface compliance affects biomechanics, not a guaranteed injury outcome (doi:10.1080/14763141.2023.2236058). Prefer known evidence over unknowns. Do not infer traffic, access, scenery, or missing surface."
                        if let order = try? await ATHLTHIntelligenceEngine.localPlanningOrder(options: options, context: context),
                           let index = order.first, shortlist.indices.contains(index),
                           let actual = results.firstIndex(where: { $0.id == shortlist[index].id }) {
                            let choice = results.remove(at: actual)
                            results.insert(choice, at: 0)
                        }
                    }
                }
                try Task.checkCancellation()
                guard brief == originalBrief, startScope == selectedScope,
                      checkTerrain == allowTerrainLookup, newRoutes == preferNewRoutes, session.profile.userID == account else { return }
                terrainResults = summaries
                surfaceLabels = labels
                resultBrief = originalBrief
                suggestions = results
                selectedID = results.first?.id
                if let first = results.first {
                    updateMap(for: first)
                    showingSettings = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                failureMessage = error.localizedDescription
            }
        }
    }

    private func updateMap(for result: ATHLTHCoachRouteSuggestion) {
        mapCues = ATHLTHExploreRouteMapPolicy.travelCues(for: result.coordinates, maximum: 5)
        let latitudes = result.coordinates.map(\.latitude)
        let longitudes = result.coordinates.map(\.longitude)
        guard let minLat = latitudes.min(), let maxLat = latitudes.max(),
              let minLon = longitudes.min(), let maxLon = longitudes.max()
        else { return }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2
        )
        mapPosition = .region(MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.4, 0.009),
                longitudeDelta: max((maxLon - minLon) * 1.4, 0.009)
            )
        ))
    }

    private func makeRoute(_ selected: ATHLTHCoachRouteSuggestion) -> TrainingRoute? {
        guard canUseResult, selected.coordinates.count >= 2,
              ATHLTHCoachRouteGenerator.matchesRequestedDistance(
                  actualMeters: selected.distanceMeters,
                  brief: brief
              ) else { return nil }
        let routeTitle = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return TrainingRoute(
            id: UUID(),
            ownerID: session.profile.userID,
            title: routeTitle.isEmpty
                ? (selected.sourceTrail?.name ?? tr("ATHLTH Coach route", "Coach-rute")) +
                    String(format: " · %.1f km", selected.distanceMeters / 1000)
                : routeTitle,
            visibility: .privateOnly,
            coordinates: selected.coordinates.enumerated().map {
                RouteCoordinate(
                    latitude: $0.element.latitude,
                    longitude: $0.element.longitude,
                    altitude: nil,
                    sequence: $0.offset
                )
            },
            distanceKilometers: selected.distanceMeters / 1000,
            elevationGainMeters: nil,
            importedFilename: nil,
            createdAt: Date(),
            startName: startScope == .custom ? (customStart?.name ?? startScope.title) : startScope.title,
            endName: selected.shape == .oneWay
                ? tr("Destination", "Mål")
                : tr("Return to start", "Tilbake til start"),
            expectedTravelTimeSeconds: selected.predictedRunMinutes * 60,
            routeSource: selected.sourceTrail?.source ?? "athlth_coach_apple_walking"
        )
    }

    private func schedule(_ route: TrainingRoute) {
        guard canUseResult, route.ownerID == session.profile.userID, scheduleDate >= Date() else { return }
        session.addImportedRoute(route)
        let workout = PlannedSession(
            id: UUID(), title: route.title,
            kind: brief.activity == .walking ? .walking : .running,
            scheduledStart: scheduleDate,
            durationMinutes: selected.map { max(1, Int($0.predictedRunMinutes.rounded())) },
            targetDistanceKilometers: route.distanceKilometers,
            targetPaceSecondsPerKilometer: validPace && !paceText.isEmpty ? brief.paceMinutesPerKilometer * 60 : nil,
            routeID: route.id, exercises: [], notes: nil
        )
        session.addStandalonePlannedSession(workout)
        routeToSchedule = nil
        dismiss()
    }

    private func save(_ selected: ATHLTHCoachRouteSuggestion) {
        guard let route = makeRoute(selected) else { return }
        session.addImportedRoute(route)
        onRouteSaved?(route)
        // Reuse the existing publication path, not a parallel route database.
        Task { await routeDiscovery.publish(route) }
        dismiss()
    }
}


/// Keep camera gestures local to this map. Route geometry and cues are immutable
/// for a suggestion ID; parent edits and disclosure updates do not rebuild it.
private struct ATHLTHCoachSelectedRouteMap: View, Equatable {
    let item: ATHLTHCoachRouteSuggestion
    let cues: [ATHLTHExploreRouteMapPolicy.Cue]
    @State private var position: MapCameraPosition
    let initialPosition: MapCameraPosition
    let fullScreen: Bool

    init(item: ATHLTHCoachRouteSuggestion, initialPosition: MapCameraPosition,
         cues: [ATHLTHExploreRouteMapPolicy.Cue], fullScreen: Bool = false) {
        self.item = item
        self.cues = cues
        self.initialPosition = initialPosition
        self.fullScreen = fullScreen
        _position = State(initialValue: initialPosition)
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item.id == rhs.item.id && lhs.fullScreen == rhs.fullScreen
    }

    var body: some View {
        Map(position: $position, interactionModes: [.pan, .zoom]) {
            MapPolyline(coordinates: item.coordinates)
                .stroke(.white.opacity(0.9), lineWidth: 7)
            MapPolyline(coordinates: item.coordinates)
                .stroke(ATHLTHPlanDesign.accentInk, lineWidth: 4)
            ForEach(cues) { cue in
                Annotation("Retning", coordinate: cue.coordinate, anchor: .center) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(cue.bearingDegrees))
                        .frame(width: 16, height: 16)
                        .background(ATHLTHPlanDesign.accentInk, in: Circle())
                        .overlay { Circle().stroke(.white, lineWidth: 1) }
                }
                .annotationTitles(.hidden)
            }
            Annotation("Start", coordinate: item.coordinates.first ?? item.start) {
                Image(systemName: "mappin.circle.fill")
                    .font(.title2)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            if item.shape == .oneWay, let finish = item.coordinates.last {
                Annotation("Mål", coordinate: finish) {
                    Image(systemName: "flag.checkered.circle.fill")
                        .font(.title2)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: fullScreen ? nil : 260)
        .clipShape(RoundedRectangle(cornerRadius: fullScreen ? 0 : 16))
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { position = initialPosition }
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Vis hele ruten")
            .padding(8)
        }
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Route preview", norwegian: "Forhåndsvisning av ruten"))
    }
}
