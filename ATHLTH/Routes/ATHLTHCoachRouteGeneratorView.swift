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
    @State private var useMapCenter: Bool

    @State private var brief: ATHLTHCoachRouteBrief

    init(
        initialBrief: ATHLTHCoachRouteBrief = ATHLTHCoachRouteBrief(),
        initialSearchCenter: CLLocationCoordinate2D? = nil,
        onRouteSaved: ((TrainingRoute) -> Void)? = nil
    ) {
        self.onRouteSaved = onRouteSaved
        self.initialSearchCenter = initialSearchCenter
        _useMapCenter = State(initialValue: initialSearchCenter != nil)
        _brief = State(initialValue: initialBrief)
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
                        tr("Describe the run. ATHLTH Coach will find walkable routes in Apple Maps.",
                           "Beskriv turen. ATHLTH Coach finner gangbare ruteforslag i Apple Maps."),
                        systemImage: "figure.run"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                }
                .listRowBackground(ATHLTHPlanDesign.selectedSurface)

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

                Section(tr("Distance and time", "Distanse og tid")) {
                    Toggle(tr("Distance", "Distanse"), isOn: $brief.useDistance)
                        .tint(ATHLTHTrainDesign.bronze)
                    if brief.useDistance {
                        HStack {
                            Slider(value: $brief.distanceKilometers,
                                   in: 1...30, step: 0.5)
                            Text(String(format: "%.1f km", brief.distanceKilometers))
                                .monospacedDigit().frame(minWidth: 72, alignment: .trailing)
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
                            ForEach(Array(stride(from: 4.0, through: 12.0, by: 0.5)),
                                    id: \.self) { pace in
                                Text(String(format: "%.1f min/km", pace)).tag(pace)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    Text(tr(
                        "Time is estimated from distance and your selected pace, not Apple Maps walking time.",
                        "Tiden anslås fra distanse og valgt løpstempo, ikke gangtiden i Apple Maps."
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
                            ForEach([0.5, 1.0, 2.0, 5.0, 10.0], id: \.self) {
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
                        "A–B is preferred. Automatic also tries A–B–A when needed. Only verified routes within 5% of your target are shown.",
                        "A–B foretrekkes. Automatisk prøver også A–B–A ved behov. Bare bekreftede ruter innenfor 5 % av målet vises."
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
                    Toggle(tr("Prefer less climbing", "Foretrekk færre høydemeter"),
                           isOn: $brief.preferLessClimbing)
                    Text(tr(
                        "Important: walking directions do not certify surface, traffic, elevation or mountain-trail safety. These preferences are not enforced until verified map data is available.",
                        "Viktig: Gangruter dokumenterer ikke underlag, trafikk, høydemeter eller sikkerhet på fjellstier. Disse preferansene kan ikke håndheves før kartdataene er verifisert."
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
                            Label(tr("Find route suggestions", "Finn ruteforslag"),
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
                                             ? tr("Best distance match", "Nærmest ønsket distanse")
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
                            Map(position: $mapPosition) {
                                MapPolyline(coordinates: selected.coordinates)
                                    .stroke(ATHLTHTrainDesign.bronze, lineWidth: 5)
                                Annotation(tr("Start", "Start"), coordinate: selected.start) {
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
            .navigationTitle(tr("ATHLTH Coach Route Builder", "Lag rute med ATHLTH Coach"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
            .task { locationStore.start() }
            .onDisappear { locationStore.stop() }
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
                suggestions = []
                selectedID = nil
            }
            .onChange(of: brief) { _, _ in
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
            Text(tr(
                "Asphalt — · Gravel — · Trail — · Unknown 100%",
                "Asfalt — · Grus — · Sti — · Ukjent 100 %"
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(tr(
                "Surface percentages are not yet available from this map provider. Unknown is shown instead of inventing values. Verify terrain and access before running.",
                "Underlagsandeler er foreløpig ikke tilgjengelige fra kartleverandøren. Vi viser ukjent i stedet for å gjette. Kontroller terreng og fremkommelighet før turen."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            Text(tr(
                "Verified route distance is within 5% of your target.",
                "Beregnet rutelengde er innenfor 5 % av målet ditt."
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
        if let distance = workout.targetDistanceKilometers, distance.isFinite, (0.8...30).contains(distance) {
            updated.useDistance = true
            updated.distanceKilometers = distance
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
        terrainRequestedID = nil
        terrainResults = [:]
        terrainFailureID = nil
        isGenerating = true
        suggestions = []
        selectedID = nil
        failureMessage = nil
        Task { @MainActor in
            do {
                let results = try await ATHLTHCoachRouteGenerator.generate(
                    brief: selectedBrief, location: location
                )
                guard brief == selectedBrief, useMapCenter == selectedMapCenter else {
                    isGenerating = false
                    return
                }
                suggestions = results
                selectedID = results.first?.id
                if let first = results.first { updateMap(for: first) }
            } catch {
                failureMessage = error.localizedDescription
            }
            isGenerating = false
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
                  targetMeters: brief.targetMeters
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
