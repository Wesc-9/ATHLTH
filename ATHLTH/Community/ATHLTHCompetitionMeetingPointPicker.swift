import SwiftUI
import MapKit
import CoreLocation
import Combine
import UIKit

/// A single on-demand location fix. Never starts continuous tracking, never
/// requests background authorization, and never writes the athlete's position
/// into the competition unless a meeting pin is explicitly selected.
@MainActor
private final class ATHLTHCompetitionMeetingLocationRequest: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var coordinate: CLLocationCoordinate2D?
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    private let manager = CLLocationManager()
    private var waiting = false
    private var requestedFix = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func locate() {
        guard !waiting else { return }
        error = nil
        // An earlier fix must not be delivered again as the answer to this one.
        coordinate = nil
        waiting = true
        requestedFix = false
        loading = true
        advance()
    }

    private func advance() {
        guard waiting else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            guard !requestedFix else { return }
            requestedFix = true
            manager.requestLocation()
        case .denied, .restricted:
            finish(error: ATHLTHLocalization.choose(english: "Location is not available. You can change location access in Settings or search for an address.", norwegian: "Posisjon er ikke tilgjengelig. Du kan endre stedstilgang i Innstillinger eller søke etter en adresse."))
        @unknown default:
            finish(error: ATHLTHLocalization.choose(english: "Could not get your location. Search for a place instead.", norwegian: "Kunne ikke hente posisjon. Søk etter et sted i stedet."))
        }
    }

    func cancel() {
        waiting = false
        requestedFix = false
        loading = false
        manager.stopUpdatingLocation()
    }

    private func finish(error: String? = nil) {
        cancel()
        self.error = error
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.advance() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last else { return }
        let latitude = fix.coordinate.latitude
        let longitude = fix.coordinate.longitude
        let accuracy = fix.horizontalAccuracy
        let age = abs(fix.timestamp.timeIntervalSinceNow)
        Task { @MainActor [weak self] in
            guard let self, self.waiting else { return }
            guard accuracy >= 0, age <= 120 else {
                self.finish(error: ATHLTHLocalization.choose(english: "The location was out of date. Try again.", norwegian: "Posisjonen var ikke oppdatert. Prøv igjen."))
                return
            }
            self.coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            self.finish()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.waiting else { return }
            self.finish(error: ATHLTHLocalization.choose(english: "Could not get your location. Try again or search for an address.", norwegian: "Kunne ikke hente posisjonen. Prøv igjen eller søk etter en adresse."))
        }
    }
}

/// Training places around one point, twenty at a time. The radius grows only
/// while the nearer ring is empty, and a failed lookup is not shown as
/// "nothing nearby".
@MainActor
private final class ATHLTHNearbyPlacesLoader: ObservableObject {
    static let pageSize = 20
    @Published private(set) var items: [MKMapItem] = []
    @Published private(set) var visible = 0
    @Published private(set) var loading = false
    @Published private(set) var exhausted = false
    @Published private(set) var failed = false
    private var ring = 0
    private var seen: Set<String> = []

    func showMore(around anchor: CLLocationCoordinate2D) async {
        guard !loading, !exhausted else { return }
        loading = true
        failed = false
        defer { loading = false }
        let target = visible + Self.pageSize
        let radii = ATHLTHNearbyTrainingPlacePolicy.radiiMeters
        while items.count < target && ring < radii.count {
            guard !Task.isCancelled else { return }
            let outcome = await ATHLTHNearbyTrainingPlaceSearch.collect(
                around: anchor, radius: radii[ring], excluding: seen
            )
            guard !Task.isCancelled else { return }
            if !outcome.answered && outcome.items.isEmpty {
                failed = true
                break
            }
            for item in outcome.items { seen.insert(ATHLTHNearbyTrainingPlaceSearch.key(item)) }
            items += outcome.items
            let found = outcome.items.count
            ring += 1
            if found > 0 { break }
        }
        visible = min(target, items.count)
        exhausted = !failed && ring >= radii.count && visible >= items.count
    }
}

private struct ATHLTHNearbyPlacesSheet<Row: View>: View {
    let anchor: CLLocationCoordinate2D
    let row: (MKMapItem) -> Row
    @Environment(\.dismiss) private var dismiss
    @StateObject private var loader = ATHLTHNearbyPlacesLoader()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(loader.items.prefix(loader.visible).enumerated()), id: \.offset) { index, item in
                        row(item)
                        if index < loader.visible - 1 { Divider() }
                    }
                    footer
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .foregroundStyle(ATHLTHArenaV3Style.ink)
            .tint(ATHLTHArenaV3Style.gold)
            .navigationTitle(ATHLTHLocalization.choose(english: "Training places nearby", norwegian: "Treningssteder i nærheten"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var footer: some View {
        Group {
            if loader.failed {
                Button(ATHLTHLocalization.choose(english: "Could not load places. Try again", norwegian: "Kunne ikke hente steder. Prøv igjen")) {
                    Task { await loader.showMore(around: anchor) }
                }
            } else if loader.exhausted {
                Text(loader.items.isEmpty
                     ? ATHLTHLocalization.choose(english: "No training places within 100 km.", norwegian: "Ingen treningssteder innen 100 km.")
                     : ATHLTHLocalization.choose(english: "No more places within 100 km.", norwegian: "Ingen flere steder innen 100 km."))
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            } else {
                ProgressView()
                    .task(id: loader.visible) { await loader.showMore(around: anchor) }
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, minHeight: 60)
    }
}

/// Shared map picker. Address and meeting instructions are edited locally
/// until Done. GPS lap selection uses separate coordinates and cannot replace
/// a competition meeting point.
struct ATHLTHCompetitionMeetingPointPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var settings: ATHLTHTournamentCompetitionSettings
    var lapPointOnly = false
    var initialSharedPoint: PlannedWorkoutMeetingPoint? = nil
    var onSaveSharedPoint: (@MainActor (PlannedWorkoutMeetingPoint?) async -> String?)? = nil
    // Direct Train Together setup owns the remaining optional instructions.
    // Other consumers retain the explicit Done confirmation.
    var confirmsNearbySelection = false
    /// Overview uses the same picker with its own title. Nil keeps "Choose meeting point".
    var screenTitle: String? = nil
    var removalTitle: String? = nil
    @State private var selectedSharedPoint: PlannedWorkoutMeetingPoint?
    @State private var savingSharedPoint = false
    @State private var sharedSaveError: String?
    @StateObject private var location = ATHLTHCompetitionMeetingLocationRequest()
    @FocusState private var addressFocused: Bool
    @State private var address = ""
    @State private var instructions = ""
    @State private var pin: CLLocationCoordinate2D?
    @State private var userCoordinate: CLLocationCoordinate2D?
    @State private var position: MapCameraPosition = .automatic
    @State private var initialized = false
    @State private var initialLocationPending = false
    @State private var suggestions: [MKMapItem] = []
    @State private var nearby: [MKMapItem] = []
    @State private var searchAnchor: CLLocationCoordinate2D?
    @State private var nearbyRefresh = UUID()
    @State private var reverseLookupID: UUID?
    @State private var searching = false
    @State private var loadingNearby = false
    @State private var searchMessage: String?
    @State private var nearbyMessage: String?
    @State private var selectsCurrentLocation = false
    @State private var showingAllPlaces = false
    @State private var nearbyFailed = false
    @State private var placeFromList: MKMapItem?

    private var query: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var combined: String {
        ATHLTHTournamentCompetitionSettings.combinedMeetingPlace(address: address, description: instructions)
    }
    private var canFinish: Bool {
        if lapPointOnly { return pin != nil }
        if onSaveSharedPoint != nil {
            // Shared workouts require an explicitly selected coordinate, or
            // a completely empty draft to deliberately remove the point.
            return pin != nil || (query.isEmpty && instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        return combined.count <= 240 && (instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !query.isEmpty || pin != nil)
    }
    private var addressBinding: Binding<String> {
        Binding(get: { address }, set: { value in
            address = value
            // A manually changed address must not retain a different old pin.
            selectsCurrentLocation = false
            pin = nil
            selectedSharedPoint = nil
            reverseLookupID = nil
            suggestions = []
            searchMessage = nil
        })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    addressSearch
                    mapCard
                    nearbyCard
                    if !lapPointOnly { instructionCard }
                    if let sharedSaveError {
                        Text(sharedSaveError).font(.caption).foregroundStyle(.red)
                    }
                    if let error = location.error {
                        Text(error).font(.caption).foregroundStyle(.orange)
                    }
                    Button(removalTitle ?? (lapPointOnly ? ATHLTHLocalization.choose(english: "Remove selected pin", norwegian: "Fjern valgt pinne") : ATHLTHLocalization.choose(english: "Remove meeting point", norwegian: "Fjern møtepunkt")), role: .destructive) {
                        address = ""
                        instructions = ""
                        pin = nil
                        selectedSharedPoint = nil
                        reverseLookupID = nil
                        suggestions = []
                        searchMessage = nil
                        if lapPointOnly {
                            settings.race.lapCourseLatitude = nil
                            settings.race.lapCourseLongitude = nil
                            dismiss()
                        }
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .disabled(savingSharedPoint)
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .foregroundStyle(ATHLTHArenaV3Style.ink)
            .tint(ATHLTHArenaV3Style.gold)
            .navigationTitle(screenTitle ?? (lapPointOnly ? ATHLTHLocalization.choose(english: "Choose lap checkpoint", norwegian: "Velg rundepassasje") : ATHLTHLocalization.choose(english: "Choose meeting point", norwegian: "Velg møtepunkt")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() }.disabled(savingSharedPoint) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ferdig") {
                        if onSaveSharedPoint != nil {
                            Task { await saveSharedPoint() }
                        } else { commit(); dismiss() }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canFinish || savingSharedPoint)
                }
            }
            .interactiveDismissDisabled(savingSharedPoint)
            .onAppear { restore() }
            .onDisappear { location.cancel() }
            .onReceive(location.$coordinate) { fix in
                guard let fix else { return }
                userCoordinate = fix
                if selectsCurrentLocation {
                    selectsCurrentLocation = false
                    initialLocationPending = false
                    select(fix)
                    return
                }
                let isInitialLocation = initialLocationPending
                initialLocationPending = false
                // A late automatic fix must not move the map away from a
                // meeting pin or a region the athlete has already chosen.
                if isInitialLocation && (pin != nil || position.positionedByUser) { return }
                focus(fix)
                refreshNearby(around: fix)
            }
            .task(id: query + "|" + String(addressFocused)) {
                await autocomplete()
            }
            .task(id: nearbyRefresh) {
                await loadNearby()
            }
            .task(id: reverseLookupID) {
                await resolveTappedAddress()
            }
        }
    }

    private var addressSearch: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Adresse eller sted").font(.subheadline.weight(.semibold))
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                TextField("Søk etter adresse eller sted", text: addressBinding)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.search)
                    .focused($addressFocused)
                    .onSubmit { addressFocused = false }
                if searching {
                    ProgressView().controlSize(.small)
                } else if !address.isEmpty {
                    Button {
                        addressBinding.wrappedValue = ""
                        addressFocused = true
                    } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Tøm adresse")
                }
                Button {
                    addressFocused = false
                    initialLocationPending = false
                    selectsCurrentLocation = true
                    location.locate()
                } label: {
                    Group {
                        if selectsCurrentLocation && location.loading { ProgressView().controlSize(.small) }
                        else { Image(systemName: "location.fill").font(.system(size: 15, weight: .semibold)) }
                    }
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .frame(width: 34, height: 34)
                    .background(ATHLTHArenaV3Style.cream, in: Circle())
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(location.loading)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Use where I am now", norwegian: "Velg stedet jeg er nå"))
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(.white, in: RoundedRectangle(cornerRadius: 13))
            if addressFocused && !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(suggestions.enumerated()), id: \.offset) { index, item in
                        placeRow(item, showDistance: false) { choose(item) }
                        if index < suggestions.count - 1 { Divider() }
                    }
                }
                .padding(.horizontal, 12)
                .background(ATHLTHArenaV3Style.panel())
            }
            if let searchMessage, addressFocused {
                Text(searchMessage).font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
        }
    }

    private var mapCard: some View {
        MapReader { proxy in
            Map(position: $position) {
                if let pin {
                    Marker(pinTitle, coordinate: pin)
                        .tint(ATHLTHArenaV3Style.gold)
                }
                if let userCoordinate {
                    Annotation(ATHLTHLocalization.choose(english: "My location", norwegian: "Min posisjon"), coordinate: userCoordinate) {
                        Circle().fill(.blue)
                            .frame(width: 16, height: 16)
                            .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
                            .shadow(radius: 2)
                    }
                }
            }
            .mapStyle(.standard)
            .onTapGesture { point in
                guard let coordinate = proxy.convert(point, from: .local) else { return }
                addressFocused = false
                selectsCurrentLocation = false
                select(coordinate)
            }
            .overlay(alignment: .topTrailing) {
                Button {
                    addressFocused = false
                    initialLocationPending = false
                    selectsCurrentLocation = false
                    location.locate()
                } label: {
                    Group {
                        if location.loading { ProgressView() }
                        else { Image(systemName: "location.fill").font(.system(size: 19, weight: .semibold)) }
                    }
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .frame(width: 46, height: 46)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                }
                .buttonStyle(.plain)
                .disabled(location.loading)
                .accessibilityLabel("Vis min posisjon")
                .padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 17))
        }
        .frame(height: lapPointOnly ? 320 : 290)
    }

    private var nearbyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(ATHLTHLocalization.choose(english: "Training places nearby", norwegian: "Treningssteder i nærheten"), systemImage: "mappin.and.ellipse")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                Spacer(minLength: 8)
                if searchAnchor != nil && !loadingNearby {
                    Button(ATHLTHLocalization.choose(english: "See more", norwegian: "Se mer")) {
                        addressFocused = false
                        showingAllPlaces = true
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("athlth-meeting-places-more")
                }
            }
            if loadingNearby {
                ProgressView(ATHLTHLocalization.choose(english: "Loading places nearby…", norwegian: "Henter steder i nærheten…")).font(.caption)
            } else if nearby.isEmpty {
                Text(nearbyMessage ?? ATHLTHLocalization.choose(english: "Tap the location button or choose an address to see gyms, sports halls and courts nearby.", norwegian: "Trykk på posisjonsknappen eller velg en adresse for å se treningssentre, idrettshaller og baner i nærheten."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                if nearbyFailed, let anchor = searchAnchor {
                    Button(ATHLTHLocalization.choose(english: "Could not load places. Try again", norwegian: "Kunne ikke hente steder. Prøv igjen")) {
                        refreshNearby(around: anchor)
                    }
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 32)
                }
            } else {
                ForEach(Array(nearby.enumerated()), id: \.offset) { index, item in
                    placeRow(item, showDistance: true) {
                        guard !savingSharedPoint else { return }
                        choose(item, confirm: confirmsNearbySelection && onSaveSharedPoint != nil && !lapPointOnly)
                    }
                    if index < nearby.count - 1 { Divider() }
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
        .sheet(isPresented: $showingAllPlaces, onDismiss: {
            // Chosen after the list is gone, as choosing may close the picker.
            guard let item = placeFromList, !savingSharedPoint else { return }
            placeFromList = nil
            choose(item, confirm: confirmsNearbySelection && onSaveSharedPoint != nil && !lapPointOnly)
        }) {
            if let anchor = searchAnchor {
                ATHLTHNearbyPlacesSheet(anchor: anchor) { item in
                    placeRow(item, showDistance: true) {
                        placeFromList = item
                        showingAllPlaces = false
                    }
                }
            }
        }
    }

    private var instructionCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(screenTitle == nil
                 ? "Nærmere møtebeskrivelse"
                 : ATHLTHLocalization.choose(english: "More detail", norwegian: "Nærmere beskrivelse"))
                .font(.subheadline.weight(.semibold))
            TextField("F.eks. hovedinngangen, ved resepsjonen",
                      text: $instructions, axis: .vertical)
                .lineLimit(2...4)
                .padding(13)
                .background(.white, in: RoundedRectangle(cornerRadius: 13))
            Text("Valgfritt. Beskriv hvor på den valgte adressen dere skal møtes. Din posisjon deles ikke automatisk.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            if onSaveSharedPoint == nil && combined.count > 240 {
                Text("Adresse og beskrivelse kan til sammen være maks 240 tegn.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func placeRow(_ item: MKMapItem, showDistance: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: showDistance ? "figure.run.circle" : "mappin.circle")
                    .font(.title2)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name ?? item.placemark.title ?? ATHLTHLocalization.choose(english: "Selected place", norwegian: "Valgt sted"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    if let subtitle = item.placemark.title, subtitle != item.name {
                        Text(subtitle).font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 6)
                if showDistance, let anchor = searchAnchor {
                    Text(distanceLabel(from: anchor, to: item.placemark.coordinate))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                Image(systemName: "chevron.right").font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func restore() {
        guard !initialized else { return }
        initialized = true
        if onSaveSharedPoint != nil {
            if let initial = initialSharedPoint {
                selectedSharedPoint = initial
                address = initial.address.isEmpty ? initial.name : initial.address
                instructions = initial.instructions ?? ""
                let coordinate = CLLocationCoordinate2D(latitude: initial.latitude, longitude: initial.longitude)
                if CLLocationCoordinate2DIsValid(coordinate) {
                    pin = coordinate
                    focus(coordinate)
                    refreshNearby(around: coordinate)
                    return
                }
            }
            initialLocationPending = true
            location.locate()
            return
        }
        if !lapPointOnly {
            address = ATHLTHMapPointPlaceholder.localized(settings.meetingAddress ?? settings.meetingPlace)
            instructions = settings.meetingDescription ?? ""
        }
        let latitude = lapPointOnly ? settings.race.lapCourseLatitude : settings.meetingLat
        let longitude = lapPointOnly ? settings.race.lapCourseLongitude : settings.meetingLon
        if let latitude, let longitude {
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            pin = coordinate
            focus(coordinate)
            refreshNearby(around: coordinate)
        } else {
            // Reuse the manual, foreground-only location request on first open.
            // This only centers the map; it never selects a meeting pin.
            initialLocationPending = true
            location.locate()
        }
    }

    @MainActor private func saveSharedPoint() async {
        guard let onSaveSharedPoint, canFinish, !savingSharedPoint else { return }
        savingSharedPoint = true
        sharedSaveError = nil
        defer { savingSharedPoint = false }
        let point = Self.sharedPoint(latitude: pin?.latitude, longitude: pin?.longitude,
            address: address, instructions: instructions, selected: selectedSharedPoint)
        if let failure = await onSaveSharedPoint(point) {
            sharedSaveError = failure
        } else { dismiss() }
    }

    // No device location is accepted here: only the explicitly selected pin.
    static func sharedPoint(latitude: Double?, longitude: Double?, address: String,
                            instructions: String, selected: PlannedWorkoutMeetingPoint?) -> PlannedWorkoutMeetingPoint? {
        guard let latitude, let longitude,
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) else { return nil }
        let clean = String(instructions.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        var point = selected.flatMap { $0.latitude == latitude && $0.longitude == longitude ? $0 : nil }
            ?? PlannedWorkoutMeetingPoint(name: address.isEmpty ? ATHLTHMapPointPlaceholder.text : address,
                address: address, latitude: latitude, longitude: longitude)
        point.instructions = clean.isEmpty ? nil : clean
        return point
    }

    private func commit() {
        if lapPointOnly {
            settings.race.lapCourseLatitude = pin?.latitude
            settings.race.lapCourseLongitude = pin?.longitude
        } else {
            settings.setMeetingPoint(address: address, description: instructions,
                                     latitude: pin?.latitude, longitude: pin?.longitude)
        }
    }

    private func focus(_ coordinate: CLLocationCoordinate2D) {
        withAnimation(.easeInOut(duration: 0.35)) {
            position = .region(MKCoordinateRegion(center: coordinate,
                latitudinalMeters: 1_500, longitudinalMeters: 1_500))
        }
    }

    /// A point on the map or where the athlete stands; the address follows.
    private func select(_ coordinate: CLLocationCoordinate2D) {
        pin = coordinate
        selectedSharedPoint = nil
        address = ATHLTHMapPointPlaceholder.text
        suggestions = []
        searchMessage = nil
        reverseLookupID = UUID()
        refreshNearby(around: coordinate)
        focus(coordinate)
    }

    private func choose(_ item: MKMapItem, confirm: Bool = false) {
        addressFocused = false
        reverseLookupID = nil
        let coordinate = item.placemark.coordinate
        pin = coordinate
        address = addressLabel(item)
        selectedSharedPoint = PlannedWorkoutMeetingPoint(name: item.name ?? address,
            address: item.placemark.title ?? address, latitude: coordinate.latitude, longitude: coordinate.longitude)
        suggestions = []
        searchMessage = nil
        if confirm {
            // Persist exactly the explicitly tapped venue, including its name,
            // address, coordinates and current instructions, before dismissing.
            Task { await saveSharedPoint() }
        } else {
            focus(coordinate)
            refreshNearby(around: coordinate)
        }
    }

    private func addressLabel(_ item: MKMapItem) -> String {
        let street = item.placemark.title ?? ""
        let name = item.name ?? ""
        if street.isEmpty { return name.isEmpty ? ATHLTHMapPointPlaceholder.text : name }
        if name.isEmpty || street.localizedCaseInsensitiveContains(name) { return street }
        return name + ", " + street
    }

    private func refreshNearby(around coordinate: CLLocationCoordinate2D) {
        searchAnchor = coordinate
        nearby = []
        nearbyMessage = nil
        nearbyFailed = false
        nearbyRefresh = UUID()
    }

    private func region(around coordinate: CLLocationCoordinate2D) -> MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate, latitudinalMeters: 16_000, longitudinalMeters: 16_000)
    }

    private func autocomplete() async {
        guard addressFocused, query.count >= 2 else {
            suggestions = []
            searching = false
            return
        }
        let requested = query
        searching = true
        defer { if !Task.isCancelled { searching = false } }
        do {
            try await Task.sleep(for: .milliseconds(320))
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = requested
            request.resultTypes = [.address, .pointOfInterest]
            if let anchor = searchAnchor { request.region = region(around: anchor) }
            let response = try await MKLocalSearch(request: request).start()
            guard !Task.isCancelled, requested == query, addressFocused else { return }
            suggestions = Array(response.mapItems.prefix(5))
            searchMessage = suggestions.isEmpty ? ATHLTHLocalization.choose(english: "No results. You can type the address manually.", norwegian: "Ingen treff. Du kan skrive adressen manuelt.") : nil
        } catch {
            guard !Task.isCancelled, requested == query, addressFocused else { return }
            suggestions = []
            searchMessage = ATHLTHLocalization.choose(english: "No address suggestions available. You can type the address manually.", norwegian: "Ingen adresseforslag tilgjengelig. Du kan skrive adressen manuelt.")
        }
    }

    private func loadNearby() async {
        guard let anchor = searchAnchor else { return }
        let generation = nearbyRefresh
        loadingNearby = true
        defer { if generation == nearbyRefresh { loadingNearby = false } }
        let radii = ATHLTHNearbyTrainingPlacePolicy.radiiMeters
        var result: [MKMapItem] = []
        var seen: Set<String> = []
        var answered = false
        var reached = 0
        for (index, radius) in radii.enumerated() {
            guard !Task.isCancelled, generation == nearbyRefresh else { return }
            let outcome = await ATHLTHNearbyTrainingPlaceSearch.collect(
                around: anchor, radius: radius, excluding: seen
            )
            guard !Task.isCancelled, generation == nearbyRefresh else { return }
            answered = answered || outcome.answered
            reached = index
            for item in outcome.items { seen.insert(ATHLTHNearbyTrainingPlaceSearch.key(item)) }
            result += outcome.items
            if !outcome.items.isEmpty || !ATHLTHNearbyTrainingPlacePolicy.shouldWiden(foundInRing: outcome.items.count, ring: index) {
                break
            }
        }
        guard !Task.isCancelled, generation == nearbyRefresh else { return }
        nearby = Array(result.prefix(ATHLTHNearbyTrainingPlacePolicy.inlineLimit))
        nearbyFailed = result.isEmpty && !answered
        if result.isEmpty && answered {
            let kilometers = Int((radii[min(reached, radii.count - 1)] / 1_000).rounded())
            nearbyMessage = ATHLTHLocalization.choose(
                english: "No training places within \(kilometers) km. You can still search or pick a spot on the map.",
                norwegian: "Ingen treningssteder innen \(kilometers) km. Du kan fortsatt søke eller velge på kartet."
            )
        } else if nearbyFailed {
            nearbyMessage = ATHLTHLocalization.choose(
                english: "Could not load training places. You can still search or pick a spot on the map.",
                norwegian: "Kunne ikke hente treningssteder. Du kan fortsatt søke eller velge på kartet."
            )
        } else {
            nearbyMessage = nil
        }
    }

    private var pinTitle: String {
        if lapPointOnly { return ATHLTHLocalization.choose(english: "Lap checkpoint", norwegian: "Rundepassasje") }
        if screenTitle != nil { return ATHLTHLocalization.choose(english: "Training place", norwegian: "Treningssted") }
        return ATHLTHLocalization.choose(english: "Meeting point", norwegian: "Møtepunkt")
    }

    private func resolveTappedAddress() async {
        guard let id = reverseLookupID, let pin else { return }
        let geocoder = CLGeocoder()
        let result = try? await geocoder.reverseGeocodeLocation(CLLocation(latitude: pin.latitude, longitude: pin.longitude))
        guard !Task.isCancelled, reverseLookupID == id, let placemark = result?.first else { return }
        let street = [placemark.thoroughfare, placemark.subThoroughfare].compactMap { $0 }.joined(separator: " ")
        let city = [placemark.postalCode, placemark.locality].compactMap { $0 }.joined(separator: " ")
        let label = [street, city].filter { !$0.isEmpty }.joined(separator: ", ")
        if !label.isEmpty { address = label }
    }

    private func distance(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: from.latitude, longitude: from.longitude)
            .distance(from: CLLocation(latitude: to.latitude, longitude: to.longitude))
    }

    private func distanceLabel(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> String {
        let meters = distance(from: from, to: to)
        if meters < 1_000 { return "\(Int(meters.rounded())) m" }
        return (meters / 1_000).formatted(.number.precision(.fractionLength(1))) + " km"
    }
}


/// Compact shared rules/review preview. The selected meeting point is the
/// only coordinate used; no location permission or live map tracking.
struct ATHLTHCompetitionMeetingPointPreview: View {
    let settings: ATHLTHTournamentCompetitionSettings
    var editable = false

    private struct Point: Hashable {
        let latitude: Double
        let longitude: Double
    }

    @State private var renderedPoint: Point?
    @State private var snapshot: UIImage?
    @State private var attemptedPoint: Point?

    private var point: Point? {
        guard let latitude = settings.meetingLat, let longitude = settings.meetingLon,
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        else { return nil }
        return Point(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.title3)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Møtested")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    Text(settings.meetingDisplayAddress)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let description = settings.meetingDisplayDescription {
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                if editable {
                    Text("Endre")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
            }
            if let point {
                mapPreview(point)
            } else {
                Label("Kartutsnitt vises når et punkt er valgt på kartet.", systemImage: "map")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: point) {
            guard let point else {
                snapshot = nil
                renderedPoint = nil
                attemptedPoint = nil
                return
            }
            if renderedPoint == point, snapshot != nil { return }
            snapshot = nil
            renderedPoint = nil
            attemptedPoint = nil
            let image = await RouteMapSnapshotCache.meetingPointImage(
                latitude: point.latitude, longitude: point.longitude)
            guard !Task.isCancelled, self.point == point else { return }
            snapshot = image
            renderedPoint = image == nil ? nil : point
            attemptedPoint = point
        }
    }

    private func mapPreview(_ point: Point) -> some View {
        Color.clear
            .aspectRatio(2.5, contentMode: .fit)
            .overlay {
                if renderedPoint == point, let snapshot {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFit()
                        .overlay {
                            // The snapshot is centered on the saved coordinate.
                            // Align the bottom of the pin to that center.
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 29, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, ATHLTHArenaV3Style.gold)
                                .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
                                .offset(y: -12)
                        }
                } else {
                    VStack(spacing: 6) {
                        if attemptedPoint != point {
                            ProgressView().controlSize(.small)
                            Text("Henter kart…").font(.caption)
                        } else {
                            Image(systemName: "map").font(.title3)
                            Text("Kartutsnitt utilgjengelig").font(.caption)
                        }
                    }
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            .background(ATHLTHArenaV3Style.cream)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel("Kartutsnitt av valgt møtested")
            .allowsHitTesting(false)
    }
}
