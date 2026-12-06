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

    var onRouteSaved: ((TrainingRoute) -> Void)? = nil
    private let initialSearchCenter: CLLocationCoordinate2D?
    private let discoveryMode: Bool
    private let publicTrails: [PublicTrailRecord]
    @State private var useMapCenter: Bool

    @State private var brief: ATHLTHCoachRouteBrief

    init(
        initialBrief: ATHLTHCoachRouteBrief = ATHLTHCoachRouteBrief(),
        initialSearchCenter: CLLocationCoordinate2D? = nil,
        discoveryMode: Bool = false,
        publicTrails: [PublicTrailRecord] = [],
        onRouteSaved: ((TrainingRoute) -> Void)? = nil
    ) {
        self.onRouteSaved = onRouteSaved
        self.initialSearchCenter = initialSearchCenter
        self.discoveryMode = discoveryMode
        self.publicTrails = publicTrails
        _useMapCenter = State(initialValue: initialSearchCenter != nil && !discoveryMode)
        var initial = initialBrief
        if discoveryMode {
            initial.routeShape = .loop
            if initial.maximumDistanceKilometers == nil {
                initial.maximumDistanceKilometers = min(30, initial.distanceKilometers + 2)
            }
        }
        _brief = State(initialValue: initial)
        _allowTerrainLookup = State(initialValue: discoveryMode)
    }
    @State private var suggestions: [ATHLTHCoachRouteSuggestion] = []
    @State private var selectedID: UUID?
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var isGenerating = false
    @State private var failureMessage: String?
    @State private var customTitle = ""
    @State private var routeRequest = ""
    @State private var requestMessage: String?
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
                Section {
                    Label(
                        tr("Choose what matters. ATHLTH Coach creates a route using real map data.",
                           "Velg det som er viktig for deg. ATHLTH Coach lager en rute med ekte kartdata."),
                        systemImage: brief.activity == .walking ? "figure.walk" : "figure.run"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                }
                .listRowBackground(ATHLTHPlanDesign.selectedSurface)

                if !discoveryMode {
                Section(tr("Coach request", "Ønsket rute")) {
                    TextField(tr("e.g. Flat 8 km loop", "F.eks. flat rundløype på 8 km"), text: $routeRequest, axis: .vertical)
                        .lineLimit(1...3)
                    Button {
                        let text = routeRequest.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        brief = ATHLTHCoachRouteIntent.initialBrief(from: text)
                        selectedPlanTitle = nil
                        requestMessage = tr("Review the interpreted settings before generating.", "Kontroller innstillingene før Coach lager ruteforslag.")
                    } label: {
                        Label(tr("Interpret request", "Bruk ønskene mine"), systemImage: "sparkles")
                    }
                    .disabled(routeRequest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating)
                    if session.activePlan != nil || !session.standalonePlannedSessions.isEmpty {
                        Button(action: applyTodayPlan) {
                            Label(tr("Use today's planned workout", "Bruk dagens planlagte økt"), systemImage: "calendar")
                        }.disabled(isGenerating)
                    }
                    if let selectedPlanTitle {
                        Text(selectedPlanTitle).font(.caption.weight(.semibold))
                    }
                    if let requestMessage {
                        Text(requestMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }

                }

                Section(tr("Activity", "Aktivitet")) {
                    Picker(tr("Activity", "Aktivitet"), selection: Binding(
                        get: { brief.activity },
                        set: { brief.selectActivity($0) }
                    )) {
                        ForEach(ATHLTHCoachRouteBrief.Activity.allCases) { activity in
                            Text(activity.title).tag(activity)
                        }
                    }
                    .pickerStyle(.segmented)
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
                                        ForEach(Array(stride(from: 1.0, through: 30.0, by: 0.5)), id: \.self) { km in
                                            Text(String(format: "%.1f km", km)).tag(km)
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
                                        ForEach(Array(stride(from: 1.0, through: 30.0, by: 0.5)), id: \.self) { km in
                                            Text(String(format: "%.1f km", km)).tag(km)
                                        }
                                    }
                                    .labelsHidden()
                                }
                            }
                            .pickerStyle(.menu)
                            Text(tr("Coach can choose any distance inside this range.", "Coach kan velge fritt innenfor distanseintervallet."))
                                .font(.caption).foregroundStyle(.secondary)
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
                            ForEach(Array(stride(from: 15, through: 180, by: 5)),
                                    id: \.self) { time in
                                Text("\(time) min").tag(time)
                            }
                        }
                    }
                    HStack {
                        Text(tr("Expected pace", "Forventet tempo"))
                        Spacer()
                        Picker(tr("Pace", "Tempo"),
                               selection: $brief.paceMinutesPerKilometer) {
                            ForEach(Array(stride(from: 4.0, through: 20.0, by: 0.5)),
                                    id: \.self) { pace in
                                Text(String(format: "%.1f min/km", pace)).tag(pace)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    Text(tr(
                        "Time is estimated from distance and your selected pace, not Apple Maps walking time.",
                        "Tiden anslås fra distanse og valgt tempo, ikke gangtiden i Apple Maps."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Section(tr("Starting point", "Startsted")) {
                    if initialSearchCenter != nil {
                        Toggle(tr("Use selected map area", "Bruk valgt kartområde"), isOn: $useMapCenter)
                            .tint(ATHLTHTrainDesign.bronze)
                    }
                    Picker(tr("Start", "Start"), selection: $brief.startMode) {
                        ForEach(ATHLTHCoachRouteBrief.StartMode.allCases) {
                            Text(useMapCenter ? ($0 == .current ? tr("Map center", "Midt i kartet") : tr("Near map center", "Nær kartets sentrum")) : $0.title).tag($0)
                        }
                    }
                    if brief.startMode == .nearby {
                        Picker(tr("Maximum distance to start", "Maks avstand til start"),
                               selection: $brief.startRadiusKilometers) {
                            ForEach([0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 30.0], id: \.self) {
                                Text(String(format: "%.1f km", $0)).tag($0)
                            }
                        }
                    }
                    Picker(tr("Route type", "Rutetype"),
                           selection: $brief.routeShape) {
                        ForEach(ATHLTHCoachRouteBrief.RouteShape.allCases) { shape in
                            Text(shape.title).tag(shape)
                        }
                    }
                    Text(tr(
                        "A–B is preferred. Automatic also tries A–B–A when needed. Only routes matching your distance choice are shown.",
                        "A–B foretrekkes. Automatisk prøver også A–B–A ved behov. Bare ruter som samsvarer med distansevalget vises."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                    Toggle(tr("Prefer quiet roads", "Foretrekk lite trafikk"),
                           isOn: $brief.avoidBusyRoads)
                    Picker(tr("Elevation", "Høydeprofil"), selection: $brief.elevation) {
                        ForEach(ATHLTHCoachRouteBrief.Elevation.allCases) { elevation in
                            Text(elevation.title).tag(elevation)
                        }
                    }
                    Toggle(tr("Check elevation with Kartverket", "Sjekk høydemeter med Kartverket"),
                           isOn: $allowTerrainLookup)
                    Text(tr(
                        "When enabled, generating a route sends candidate coordinates to Kartverket for terrain estimates. Surface and traffic are not guaranteed; unknown data is marked.",
                        "Når dette er på, sendes ruteforslagenes koordinater til Kartverket ved generering for å estimere høyde. Underlag og trafikk er ikke garantert; ukjente data merkes."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Section {
                    Button {
                        generate()
                    } label: {
                        HStack {
                            Spacer()
                            if isGenerating { ProgressView().padding(.trailing, 6) }
                            Label(tr("Create route", "Lag rute"),
                                  systemImage: "sparkles")
                                .font(.headline)
                            Spacer()
                        }
                        .frame(minHeight: 38)
                    }
                    .disabled(isGenerating || brief.validationMessage != nil)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    if let message = brief.validationMessage {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                    if let failureMessage {
                        Label(failureMessage, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                if !suggestions.isEmpty {
                    Section(tr("ATHLTH Coach's route suggestions", "Ruteforslag fra coach")) {
                        ForEach(suggestions) { item in
                            Button {
                                selectedID = item.id
                                updateMap(for: item)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: selectedID == item.id
                                          ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.id == suggestions.first?.id
                                             ? tr("Coach recommendation", "Coach anbefaler")
                                             : tr("Alternative", "Alternativ") + " \(item.variation)")
                                            .font(.subheadline.weight(.semibold))
                                        Text(item.shape.title)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        Text(String(format: "%.1f km · ca. %.0f min",
                                                    item.distanceMeters / 1000,
                                                    item.predictedRunMinutes))
                                            .font(.caption)
                                        if brief.startMode == .nearby {
                                            Text(String(format: "%.1f km til start",
                                                        item.distanceFromUserMeters / 1000))
                                                .font(.caption2)
                                        }
                                    }
                                    Spacer()
                                }
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            }
                            .buttonStyle(.plain)
                        }

                        if let selected {
                            Map(position: $mapPosition, interactionModes: [.pan, .zoom]) {
                                MapPolyline(coordinates: selected.coordinates)
                                    .stroke(ATHLTHTrainDesign.bronze, lineWidth: 5)
                                ForEach(ATHLTHExploreRouteMapPolicy.travelCues(for: selected.coordinates, maximum: 9)) { cue in
                                    Annotation(tr("Direction", "Retning"), coordinate: cue.coordinate, anchor: .center) {
                                        Image(systemName: "chevron.up")
                                            .font(.system(size: cue.id == -1 ? 14 : 11, weight: .heavy))
                                            .foregroundStyle(.white)
                                            .rotationEffect(.degrees(cue.bearingDegrees))
                                            .frame(width: cue.id == -1 ? 24 : 19, height: cue.id == -1 ? 24 : 19)
                                            .background(ATHLTHTrainDesign.bronze, in: Circle())
                                            .overlay { Circle().stroke(.white, lineWidth: 1.5) }
                                    }
                                    .annotationTitles(.hidden)
                                }
                                Annotation(tr("Start", "Start"), coordinate: selected.coordinates.first ?? selected.start) {
                                    Image(systemName: "mappin.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                                }
                                if selected.shape == .oneWay,
                                   let destination = selected.coordinates.last {
                                    Annotation(tr("Finish", "Mål"), coordinate: destination) {
                                        Image(systemName: "flag.checkered.circle.fill")
                                            .font(.title2)
                                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                                    }
                                }
                            }
                            .frame(height: 235)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .accessibilityLabel(tr("Route preview", "Forhåndsvisning av ruten"))
                            surfaceSummary(for: selected)
                            terrainCheck(for: selected)

                            TextField(tr("Route name (optional)", "Rutenavn (valgfritt)"),
                                      text: $customTitle)
                            Button {
                                save(selected)
                            } label: {
                                Label(tr("Save selected route", "Lagre valgt rute"),
                                      systemImage: "checkmark.circle.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                            }
                            .tint(ATHLTHTrainDesign.bronze)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(discoveryMode ? tr("Discover a route", "Oppdag rute") : tr("ATHLTH Coach Route Builder", "Lag rute med ATHLTH Coach"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
            .task { locationStore.start() }
            .onDisappear { generationTask?.cancel(); locationStore.stop() }
            .onChange(of: selectedID) { _, _ in terrainRequestedID = nil }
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
            .onChange(of: useMapCenter) { _, _ in
                generationTask?.cancel()
                suggestions = []
                selectedID = nil
            }
            .onChange(of: allowTerrainLookup) { _, _ in
                generationTask?.cancel()
                suggestions = []
                selectedID = nil
            }
            .onChange(of: brief) { _, _ in
                generationTask?.cancel()
                // Never allow a route generated for stale preferences to be
                // confirmed after the athlete changes the request.
                suggestions = []
                selectedID = nil
            }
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
        } else if workout.kind == .walking {
            updated.paceMinutesPerKilometer = 12
        }
        updated.routeShape = .loop
        brief = updated
        selectedPlanTitle = workout.title
        requestMessage = tr("Review the distance, time and pace. The planned workout is not modified.", "Kontroller distanse, tid og tempo. Den planlagte økten endres ikke.")
    }

    private func generate() {
        guard !isGenerating,
              brief.validationMessage == nil else { return }
        let anchor = useMapCenter ? initialSearchCenter.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) } : locationStore.location
        guard let location = anchor else {
            failureMessage = tr(
                "Your location is unavailable. Allow location access in Settings.",
                "Posisjonen er ikke tilgjengelig. Tillat posisjonstilgang i Innstillinger."
            )
            return
        }
        let selectedBrief = brief
        let selectedMapCenter = useMapCenter
        let checkTerrain = allowTerrainLookup
        let account = session.profile.userID
        surfaceLabels = [:]
        terrainRequestedID = nil
        terrainResults = [:]
        terrainFailureID = nil
        isGenerating = true
        suggestions = []
        selectedID = nil
        failureMessage = nil
        generationTask = Task { @MainActor in
            defer { isGenerating = false }
            do {
                var results = try await ATHLTHCoachRouteGenerator.generate(
                    brief: selectedBrief, location: location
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
                    let raw = ATHLTHRouteDetailsPolicy.kartverketSurfaceRaw(for: route, candidates: publicTrails)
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
                if let best = results.first {
                    let shortlist = results.filter { rank($0) <= rank(best) + 0.08 }
                    if shortlist.count > 1 {
                        let options = shortlist.map { item in
                            let ascent = summaries[item.id]?.ascentMeters.map { String(format: "%.0f m", $0) } ?? "unknown"
                            return "Distance: \(item.distanceMeters / 1000) km; elevation gain: \(ascent); surface: \(labels[item.id] ?? "unknown"); shape: \(item.shape.rawValue)"
                        }
                        let context = "Choose a route for \(selectedBrief.activity.rawValue), distance from \(selectedBrief.distanceRangeMeters.map { $0.lowerBound / 1000 } ?? selectedBrief.targetMeters / 1000) to \(selectedBrief.distanceRangeMeters.map { $0.upperBound / 1000 } ?? selectedBrief.targetMeters / 1000) km, surface \(selectedBrief.surface.rawValue), elevation \(selectedBrief.elevation.rawValue). Uphill energy cost increases with gradient (Minetti et al., 2002, doi:10.1152/japplphysiol.01177.2001). Surface compliance affects biomechanics, not a guaranteed injury outcome (doi:10.1080/14763141.2023.2236058). Prefer known evidence over unknowns. Do not infer traffic, access, scenery, or missing surface."
                        if let order = try await ATHLTHIntelligenceEngine.localPlanningOrder(options: options, context: context),
                           let index = order.first, shortlist.indices.contains(index),
                           let actual = results.firstIndex(where: { $0.id == shortlist[index].id }) {
                            let choice = results.remove(at: actual)
                            results.insert(choice, at: 0)
                        }
                    }
                }
                try Task.checkCancellation()
                guard brief == selectedBrief, useMapCenter == selectedMapCenter,
                      checkTerrain == allowTerrainLookup, session.profile.userID == account else { return }
                terrainResults = summaries
                surfaceLabels = labels
                suggestions = results
                selectedID = results.first?.id
                if let first = results.first { updateMap(for: first) }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                failureMessage = error.localizedDescription
            }
        }
    }

    private func updateMap(for result: ATHLTHCoachRouteSuggestion) {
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

    private func save(_ selected: ATHLTHCoachRouteSuggestion) {
        guard selected.coordinates.count >= 2,
              ATHLTHCoachRouteGenerator.matchesRequestedDistance(
                  actualMeters: selected.distanceMeters,
                  brief: brief
              ) else { return }
        let routeTitle = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let route = TrainingRoute(
            id: UUID(),
            ownerID: session.profile.userID,
            title: routeTitle.isEmpty
                ? tr("ATHLTH Coach route", "Coach-rute") +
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
            startName: useMapCenter
                ? tr("Selected map area", "Valgt kartområde")
                : (brief.startMode == .current ? tr("My location", "Der jeg er") : tr("Nearby start", "Start i nærheten")),
            endName: selected.shape == .oneWay
                ? tr("Destination", "Mål")
                : tr("Return to start", "Tilbake til start"),
            expectedTravelTimeSeconds: selected.predictedRunMinutes * 60,
            routeSource: "athlth_coach_apple_walking"
        )
        session.addImportedRoute(route)
        onRouteSaved?(route)
        // Reuse the existing publication path, not a parallel route database.
        Task { await routeDiscovery.publish(route) }
        dismiss()
    }
}
