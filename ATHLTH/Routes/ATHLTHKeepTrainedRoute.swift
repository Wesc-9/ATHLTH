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
        if !session.savedRoutes.contains(where: { $0.id == route.id }) {
            // Kept privately. Sharing stays an active choice in the route.
            var kept = route
            kept.visibility = .privateOnly
            session.addImportedRoute(kept)
        }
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
    private static let maximumCount = 3
    private static var loaded: (owner: UUID, routes: [TrainingRoute])?

    private static func routes(owner: UUID) -> [TrainingRoute] {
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
}

extension AppSessionStore {
    /// A saved route, or one held only for the workout being set up.
    func workoutRoute(_ id: UUID?) -> TrainingRoute? {
        guard let id else { return nil }
        return savedRoutes.first { $0.id == id } ?? ATHLTHWorkoutOnlyRoutes.route(id, owner: profile.userID)
    }

    func isRouteSaved(_ id: UUID) -> Bool { savedRoutes.contains { $0.id == id } }

    func holdWorkoutRoute(_ route: TrainingRoute) {
        guard !isRouteSaved(route.id) else { return }
        ATHLTHWorkoutOnlyRoutes.hold(route, owner: profile.userID)
    }

    /// A saved workout must be able to find its route again later.
    func saveWorkoutOnlyRoutes(_ ids: Set<UUID>) {
        for id in ids where !savedRoutes.contains(where: { $0.id == id || $0.sharedSourceRouteID == id }) {
            guard var route = ATHLTHWorkoutOnlyRoutes.route(id, owner: profile.userID) else { continue }
            route.visibility = .privateOnly
            addImportedRoute(route)
        }
    }
}
