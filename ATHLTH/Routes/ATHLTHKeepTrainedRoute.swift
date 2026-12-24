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

/// The workout builder finds its route by ID among the saved ones, so an
/// unsaved route is kept when the builder or advanced setup takes over.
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
