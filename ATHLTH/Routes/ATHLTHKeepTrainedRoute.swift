import CoreLocation
import SwiftUI

/// The route of the latest workout that was started without saving it. Kept
/// on this device, for this account, until the athlete answers after the
/// workout or starts another run or walk.
enum ATHLTHUnsavedTrainedRoute {
    struct Entry: Codable {
        let route: TrainingRoute
        let launchedAt: Date
    }

    private static let storageName = "unsavedTrainedRoute.v1"

    /// Call when a run or walk has started. A saved route, or none, clears
    /// the previous question.
    static func remember(
        _ route: TrainingRoute?, savedRouteIDs: Set<UUID>, owner: UUID,
        now: Date = Date(), defaults: UserDefaults = .standard
    ) {
        guard let route, route.coordinates.count >= 2, !savedRouteIDs.contains(route.id) else {
            clear(owner: owner, defaults: defaults)
            return
        }
        AccountLocalStorage.write(Entry(route: route, launchedAt: now),
                                  name: storageName, userID: owner, defaults: defaults)
    }

    /// The Watch may start a little later than the phone sent the workout.
    static func route(
        workoutStartedAt start: Date, savedRouteIDs: Set<UUID>, owner: UUID,
        defaults: UserDefaults = .standard
    ) -> TrainingRoute? {
        guard let entry = AccountLocalStorage.read(Entry.self, name: storageName, userID: owner, defaults: defaults),
              !savedRouteIDs.contains(entry.route.id),
              (-120...3 * 3600).contains(start.timeIntervalSince(entry.launchedAt)) else { return nil }
        return entry.route
    }

    static func clear(owner: UUID, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: AccountLocalStorage.key(storageName, userID: owner))
    }
}

/// Asked once after the workout, when the athlete knows whether the route
/// was worth keeping.
struct ATHLTHKeepTrainedRouteCard: View {
    @EnvironmentObject private var session: AppSessionStore
    let route: TrainingRoute
    let owner: UUID
    let onDecline: () -> Void
    @State private var saved = false

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(saved ? tr("Route saved in My routes", "Ruten er lagret i Mine ruter")
                        : tr("Keep this route?", "Vil du beholde ruten?"),
                  systemImage: saved ? "checkmark.circle.fill" : "map")
                .font(.headline)
            Text(route.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if !saved {
                HStack(spacing: 10) {
                    Button(action: keep) {
                        Text(tr("Save route", "Lagre rute")).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHPlanDesign.accentInk)
                    .accessibilityIdentifier("athlth-keep-trained-route")
                    Button(action: decline) {
                        Text(tr("No thanks", "Nei takk")).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
    }

    private func keep() {
        guard session.profile.userID == owner else { return }
        session.saveTrainedRoute(route)
        ATHLTHUnsavedTrainedRoute.clear(owner: owner)
        saved = true
    }

    private func decline() {
        ATHLTHUnsavedTrainedRoute.clear(owner: owner)
        onDecline()
    }
}

/// The workout builder refers to its route by ID, so an unsaved route is held
/// for the workout when the builder or advanced setup takes over.
struct ATHLTHKeepRouteForBuilder: ViewModifier {
    let builderNeedsRoute: Bool
    let advancedSetup: Bool
    let keep: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: builderNeedsRoute) { _, needed in if needed { keep() } }
            .onChange(of: advancedSetup) { _, advanced in if advanced { keep() } }
    }
}

/// Routes picked for one workout without being saved. The workout overview
/// refers to routes by ID, also after the app has been reopened.
@MainActor
enum ATHLTHWorkoutOnlyRoutes {
    private static let storageName = "workoutOnlyRoutes.v1"
    private static let releasedName = "releasedWorkoutRoutes.v1"
    private static let maximumCount = 8
    private static var loaded: (owner: UUID, routes: [TrainingRoute])?
    private static var inUse: (owner: UUID, ids: Set<UUID>)?

    static func routes(owner: UUID) -> [TrainingRoute] {
        if let loaded, loaded.owner == owner { return loaded.routes }
        let stored = AccountLocalStorage.read([TrainingRoute].self, name: storageName, userID: owner) ?? []
        loaded = (owner, stored)
        return stored
    }

    static func route(_ id: UUID, owner: UUID) -> TrainingRoute? {
        routes(owner: owner).first { $0.id == id }
    }

    static func hold(_ route: TrainingRoute, owner: UUID) {
        let updated = Array(([route] + routes(owner: owner).filter { $0.id != route.id }).prefix(maximumCount))
        loaded = (owner, updated)
        AccountLocalStorage.write(updated, name: storageName, userID: owner)
    }

    /// Remembers routes that no workout on this device refers to any longer.
    static func noteUse(_ ids: Set<UUID>, owner: UUID) {
        if let before = inUse, before.owner == owner {
            let gone = before.ids.subtracting(ids)
            if !gone.isEmpty {
                AccountLocalStorage.write(released(owner: owner).union(gone), name: releasedName, userID: owner)
            }
        }
        inUse = (owner, ids)
    }

    static func released(owner: UUID) -> Set<UUID> {
        AccountLocalStorage.read(Set<UUID>.self, name: releasedName, userID: owner) ?? []
    }

    static func clearReleased(owner: UUID) {
        UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key(releasedName, userID: owner))
    }
}

extension TrainingRoute {
    var followsWorkoutOnly: Bool { workoutOnly == true }

    /// An independent private copy that keeps the original creator.
    func privateCopy(
        for owner: UUID, id newID: UUID = UUID(), sourceOwnerID: UUID? = nil, sourceRouteID: UUID? = nil
    ) -> TrainingRoute {
        var copy = TrainingRoute(
            id: newID, ownerID: owner, title: title, visibility: .privateOnly,
            coordinates: coordinates, distanceKilometers: distanceKilometers,
            elevationGainMeters: elevationGainMeters, importedFilename: importedFilename,
            createdAt: Date(), startName: startName, endName: endName,
            expectedTravelTimeSeconds: expectedTravelTimeSeconds, routeSource: "shared"
        )
        copy.tags = tags
        copy.surfacePercentages = surfacePercentages
        copy.sharedSourceOwnerID = self.sharedSourceOwnerID ?? sourceOwnerID ?? ownerID
        copy.sharedSourceRouteID = self.sharedSourceRouteID ?? sourceRouteID ?? id
        return copy
    }
}

extension PlannedSession {
    /// Every route this workout refers to.
    var routeReferences: Set<UUID> {
        var ids = [routeID, runningWorkout?.routeID]
        ids += (runningWorkouts ?? []).map(\.routeID)
        ids += (workoutBlocks ?? []).map(\.routeID)
        return Set(ids.compactMap { $0 })
    }
}

extension AppSessionStore {
    /// My routes: only what the athlete has chosen to save.
    var libraryRoutes: [TrainingRoute] { savedRoutes.filter { !$0.followsWorkoutOnly } }

    /// Saved routes, and the originals they were copied from.
    var libraryRouteIDs: Set<UUID> {
        Set(libraryRoutes.flatMap { [$0.id, $0.sharedSourceRouteID].compactMap { $0 } })
    }

    /// My routes, and the route already chosen for the workout being edited.
    func routeChoices(including id: UUID?) -> [TrainingRoute] {
        let library = libraryRoutes
        guard let id, !library.contains(where: { $0.id == id }), let chosen = workoutRoute(id) else { return library }
        return [chosen] + library
    }

    /// A saved route, or one that only follows a workout.
    func workoutRoute(_ id: UUID?) -> TrainingRoute? {
        guard let id else { return nil }
        return savedRoutes.first { $0.id == id } ?? ATHLTHWorkoutOnlyRoutes.route(id, owner: profile.userID)
    }

    /// Every route a workout can refer to, also one still being set up.
    var workoutRoutes: [TrainingRoute] {
        let held = ATHLTHWorkoutOnlyRoutes.routes(owner: profile.userID)
        guard !held.isEmpty else { return savedRoutes }
        let known = Set(savedRoutes.map(\.id))
        return savedRoutes + held.filter { !known.contains($0.id) }
    }

    func isRouteSaved(_ id: UUID) -> Bool { savedRoutes.contains { $0.id == id && !$0.followsWorkoutOnly } }

    func holdWorkoutRoute(_ route: TrainingRoute) {
        guard !savedRoutes.contains(where: { $0.id == route.id }) else { return }
        ATHLTHWorkoutOnlyRoutes.hold(route, owner: profile.userID)
    }

    /// The route follows a planned workout on every device, but does not
    /// appear in My routes and is never shown to others.
    @discardableResult
    func keepRouteForWorkout(_ route: TrainingRoute) -> TrainingRoute {
        if let known = savedRoutes.first(where: { $0.id == route.id }) { return known }
        let kept = Self.workoutOnlyVersion(of: route, owner: profile.userID)
        savedRoutes.insert(kept, at: 0)
        return kept
    }

    /// The ID never changes here: the workout already refers to it.
    private static func workoutOnlyVersion(of route: TrainingRoute, owner: UUID) -> TrainingRoute {
        var kept = route.ownerID == owner ? route : route.privateCopy(for: owner, id: route.id)
        kept.visibility = .privateOnly
        kept.workoutOnly = true
        return kept
    }

    /// Someone else's route picked for a workout. Picking is not saving.
    /// - Parameter held: the workout is still being built, and stores its
    ///   route when the workout itself is kept.
    func routeForWorkout(from route: TrainingRoute, held: Bool) -> TrainingRoute {
        let candidates = savedRoutes + ATHLTHWorkoutOnlyRoutes.routes(owner: profile.userID)
        if let known = candidates.first(where: { $0.id == route.id || $0.sharedSourceRouteID == route.id }) {
            return known
        }
        let copy = route.privateCopy(for: profile.userID)
        guard held else { return keepRouteForWorkout(copy) }
        holdWorkoutRoute(copy)
        return copy
    }

    /// Moves a route that followed a workout to My routes.
    func saveWorkoutRoute(_ id: UUID) {
        guard !isRouteSaved(id), var route = workoutRoute(id) else { return }
        route.visibility = .privateOnly
        route.createdAt = Date()
        addImportedRoute(route)
    }

    /// Saves the route of a finished workout, privately. Sharing it stays a
    /// separate choice in the route.
    func saveTrainedRoute(_ route: TrainingRoute) {
        guard !isRouteSaved(route.id) else { return }
        if savedRoutes.contains(where: { $0.id == route.id }) {
            saveWorkoutRoute(route.id)
        } else if route.ownerID == profile.userID {
            var kept = route
            kept.visibility = .privateOnly
            addImportedRoute(kept)
        } else {
            saveSharedRoute(route, sourceOwnerID: route.ownerID, sourceRouteID: route.id)
        }
    }

    /// A stored workout must be able to find its route again later.
    func storeHeldRoutes(for workout: PlannedSession) {
        for id in workout.routeReferences where !savedRoutes.contains(where: { $0.id == id }) {
            guard let route = ATHLTHWorkoutOnlyRoutes.route(id, owner: profile.userID) else { continue }
            keepRouteForWorkout(route)
        }
    }

    private var routeReferences: Set<UUID> {
        let plans = [activePlan].compactMap { $0 } + scheduledPlans + planTemplates
        var ids = Set<UUID>()
        for plan in plans {
            for week in plan.weeks {
                for day in week.days {
                    for workout in day.sessions { ids.formUnion(workout.routeReferences) }
                }
            }
        }
        for workout in standalonePlannedSessions + savedWorkoutTemplates { ids.formUnion(workout.routeReferences) }
        return ids
    }

    /// Runs when the account's training is saved: stores held routes that a
    /// plan or workout now uses, and notes those no longer in use.
    @discardableResult
    func alignWorkoutRoutes(owner: UUID) -> Bool {
        let known = Set(savedRoutes.map(\.id))
        let held = ATHLTHWorkoutOnlyRoutes.routes(owner: owner).filter { !known.contains($0.id) }
        let following = savedRoutes.filter(\.followsWorkoutOnly)
        guard !held.isEmpty || !following.isEmpty else {
            ATHLTHWorkoutOnlyRoutes.noteUse([], owner: owner)
            return false
        }
        let used = routeReferences
        let arriving = held.filter { used.contains($0.id) }
            .map { Self.workoutOnlyVersion(of: $0, owner: owner) }
        ATHLTHWorkoutOnlyRoutes.noteUse(used.intersection((following + arriving).map(\.id)), owner: owner)
        guard !arriving.isEmpty else { return false }
        savedRoutes = arriving + savedRoutes
        return true
    }

    /// Removes routes that followed a workout which has since been deleted.
    /// Waits for the account's plans, so a plan still on its way counts.
    func removeReleasedWorkoutRoutes() {
        let owner = profile.userID
        let released = ATHLTHWorkoutOnlyRoutes.released(owner: owner)
        guard signedIn, !trainingStorageRequiresRecovery, !released.isEmpty else { return }
        let used = routeReferences
        for id in released where !used.contains(id) &&
            savedRoutes.contains(where: { $0.id == id && $0.followsWorkoutOnly }) {
            deleteSavedRoute(id)
        }
        ATHLTHWorkoutOnlyRoutes.clearReleased(owner: owner)
    }
}

/// The route of a finished workout as something the athlete can save.
enum ATHLTHTrainedRoute {
    static func recordedSource(_ workoutID: UUID) -> String { "recorded_workout:" + workoutID.uuidString }
    static func sharedSource(_ activityID: UUID) -> String { "shared_workout:" + activityID.uuidString }

    private static let minimumMeters = 100.0

    /// From the athlete's own recording.
    static func recorded(
        _ locations: [CLLocation], workoutID: UUID, activity: WorkoutActivity, startedAt: Date,
        distanceMeters: Double?, duration: TimeInterval?, elevationGainMeters: Double? = nil, owner: UUID
    ) -> TrainingRoute? {
        let track = locations.filter {
            CLLocationCoordinate2DIsValid($0.coordinate) && ($0.horizontalAccuracy < 0 || $0.horizontalAccuracy <= 65)
        }.sorted { $0.timestamp < $1.timestamp }
        guard let last = track.last, track.count >= 2 else { return nil }
        // Dense traces are thinned out, but never lose their finish.
        let step = max(1, Int(ceil(Double(track.count) / 1_500)))
        var sampled = stride(from: 0, to: track.count, by: step).map { track[$0] }
        if (track.count - 1) % step != 0 { sampled.append(last) }
        let points = sampled.enumerated().map { index, point in
            RouteCoordinate(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude,
                            altitude: point.verticalAccuracy >= 0 ? point.altitude : nil, sequence: index)
        }
        return make(points, title: title(for: activity, on: startedAt), distanceMeters: distanceMeters,
                    duration: duration, elevationGainMeters: elevationGainMeters,
                    source: recordedSource(workoutID), owner: owner)
    }

    /// From the athlete's own post, when the recording is on another device.
    static func recorded(
        published points: [RouteCoordinate], workoutID: UUID, activity: WorkoutActivity,
        startedAt: Date, owner: UUID
    ) -> TrainingRoute? {
        make(points, title: title(for: activity, on: startedAt), distanceMeters: nil, duration: nil,
             elevationGainMeters: nil, source: recordedSource(workoutID), owner: owner)
    }

    /// From another athlete's public post: exactly the part of the route
    /// they show, never more.
    static func shared(
        _ activity: SocialActivityRecord, authorName: String, owner: UUID
    ) -> TrainingRoute? {
        guard activity.actorID != owner, activity.visibility == ProfileVisibility.publicProfile.rawValue,
              activity.metadata?["is_indoor"] != "true" else { return nil }
        let day = activity.createdAt.formatted(.dateTime.day().month(.abbreviated))
        guard var route = make(
            WorkoutRouteSharing.decode(activity.metadata?["route_preview"]),
            title: ATHLTHLocalization.choose(english: "Route from \(authorName)", norwegian: "Rute fra \(authorName)") + " · " + day,
            distanceMeters: nil, duration: nil, elevationGainMeters: nil,
            source: sharedSource(activity.id), owner: owner) else { return nil }
        // Keeps the creator, so the copy can never be published as one's own.
        route.sharedSourceOwnerID = activity.actorID
        route.sharedSourceRouteID = activity.id
        return route
    }

    /// The copy in My routes, if this route has been saved.
    static func saved(_ route: TrainingRoute, in library: [TrainingRoute]) -> TrainingRoute? {
        library.first { $0.id == route.id || $0.sharedSourceRouteID == route.id } ?? library.first {
            guard let source = route.routeSource, source.contains("_workout:") else { return false }
            return $0.routeSource == source
        }
    }

    private static func title(for activity: WorkoutActivity, on date: Date) -> String {
        let name: String
        switch activity {
        case .running: name = ATHLTHLocalization.choose(english: "Recorded run", norwegian: "Registrert løpetur")
        case .walking: name = ATHLTHLocalization.choose(english: "Recorded walk", norwegian: "Registrert gåtur")
        case .cycling: name = ATHLTHLocalization.choose(english: "Recorded ride", norwegian: "Registrert sykkeltur")
        default: name = ATHLTHLocalization.choose(english: "Recorded route", norwegian: "Registrert rute")
        }
        return name + " · " + date.formatted(.dateTime.day().month(.abbreviated))
    }

    private static func make(
        _ points: [RouteCoordinate], title: String, distanceMeters: Double?, duration: TimeInterval?,
        elevationGainMeters: Double?, source: String, owner: UUID
    ) -> TrainingRoute? {
        guard points.count >= 2 else { return nil }
        let line = points.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        let drawn = zip(line, line.dropFirst()).reduce(0.0) { $0 + $1.1.distance(from: $1.0) }
        let measured = distanceMeters.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        guard drawn >= minimumMeters else { return nil }
        return TrainingRoute(
            id: UUID(), ownerID: owner, title: title, visibility: .privateOnly, coordinates: points,
            distanceKilometers: (measured ?? drawn) / 1_000, elevationGainMeters: elevationGainMeters,
            importedFilename: nil, createdAt: Date(), startName: nil, endName: nil,
            expectedTravelTimeSeconds: duration, routeSource: source
        )
    }
}

/// Offers to save the route of a finished workout, the athlete's own or one
/// another athlete shows publicly. Nothing is stored before the tap.
struct ATHLTHSaveTrainedRouteCard: View {
    @EnvironmentObject private var session: AppSessionStore
    let route: TrainingRoute
    @State private var opened: TrainingRoute?

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var saved: TrainingRoute? { ATHLTHTrainedRoute.saved(route, in: session.libraryRoutes) }

    var body: some View {
        let saved = self.saved
        HStack(spacing: 12) {
            Image(systemName: saved == nil ? "map" : "checkmark.circle.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 40, height: 40)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(saved == nil ? tr("Use this route later?", "Vil du bruke ruten senere?")
                                  : tr("Saved in My routes", "Lagret i Mine ruter"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(ATHLTHMetricText.kilometers((saved ?? route).distanceKilometers) + " · " + tr("only visible to you", "bare synlig for deg"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Spacer(minLength: 6)
            Button {
                if let saved { opened = saved } else { session.saveTrainedRoute(route) }
            } label: {
                Text(saved == nil ? tr("Save route", "Lagre rute") : tr("Open", "Åpne"))
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            .tint(ATHLTHPlanDesign.accentInk)
            .accessibilityIdentifier("athlth-save-workout-route")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
        .sheet(item: $opened) { route in
            NavigationStack {
                RouteDetailView(route: route)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("Close", "Lukk")) { opened = nil }
                        }
                    }
            }
        }
    }
}

/// Date and time for training a route. The route itself is not saved.
struct ATHLTHScheduleRouteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let route: TrainingRoute
    /// Nil when the activity is already decided.
    var walking: Bool?
    let onSchedule: (Date, Bool) -> Void
    @State private var date = Date().addingTimeInterval(3600)
    @State private var isWalking = false

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(route.title).font(.headline)
                    Text(ATHLTHMetricText.kilometers(route.distanceKilometers))
                        .foregroundStyle(.secondary)
                    if walking == nil {
                        Picker(tr("Activity", "Aktivitet"), selection: $isWalking) {
                            Text(tr("Running", "Løping")).tag(false)
                            Text(tr("Walking", "Gåtur")).tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    DatePicker(tr("Date and time", "Dato og tid"), selection: $date,
                               in: Date()..., displayedComponents: [.date, .hourAndMinute])
                } footer: {
                    Text(tr("The route follows this workout only. You can save it in My routes afterwards.",
                            "Ruten følger bare denne økten. Du kan lagre den i Mine ruter etterpå."))
                }
            }
            .navigationTitle(tr("Plan workout", "Planlegg økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Schedule", "Planlegg")) { onSchedule(date, walking ?? isWalking) }
                        .disabled(date < Date())
                        .accessibilityIdentifier("athlth-route-schedule-confirm")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
