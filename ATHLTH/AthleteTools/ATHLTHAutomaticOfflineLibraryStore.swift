import Foundation
import Network
import SwiftUI

/// A path hint, not proof of server availability. Until NWPathMonitor has
/// reported its first result, keep the existing startup behaviour.
@MainActor
enum ATHLTHNetworkAvailability {
    static var connected: Bool?
    static var permitsNetworkAttempt: Bool { connected != false }
}

/// Automatically protects ordinary saved plans without an "offline pack"
/// button. Original plans, workouts and routes remain in AppSessionStore's
/// account-local journal. This cache only adds optional static map previews
/// and downloaded exercise illustrations.
enum ATHLTHOfflineLibraryPreparationPolicy {
    static func routeIDs(in plan: TrainingPlan) -> Set<UUID> {
        let sessions = plan.weeks.flatMap(\.days).flatMap(\.sessions)
        return Set(
            sessions.compactMap(\.routeID) +
            sessions.flatMap(\.resolvedWorkoutBlocks).compactMap(\.routeID) +
            sessions.compactMap { $0.runningWorkout?.routeID } +
            sessions.flatMap { $0.runningWorkouts ?? [] }.compactMap(\.routeID)
        )
    }

    static func relatedRoutes(
        for plan: TrainingPlan, from routes: [TrainingRoute]
    ) -> [TrainingRoute] {
        let referenced = routeIDs(in: plan)
        return routes.filter { route in
            referenced.contains(route.id) || route.sharedSourceRouteID.map { referenced.contains($0) } == true
        }
    }

    static func needsLocalSnapshot(
        plan: TrainingPlan, routes: [TrainingRoute],
        existing: AthleteOfflinePack?
    ) -> Bool {
        guard let existing else { return true }
        let referencedRoutes = relatedRoutes(for: plan, from: routes)
        // Most foreground and tab refreshes have not edited the plan.
        // A structural equality fast path avoids four full JSON encodes on
        // the MainActor. If anything differs, retain the original canonical
        // encoded comparison to preserve exact offline invalidation rules.
        if plan == existing.plan && referencedRoutes == existing.routes {
            return false
        }
        let encoder = JSONEncoder()
        // Dictionary keys otherwise may encode in a different order and
        // repeatedly invalidate a perfectly good offline snapshot.
        encoder.outputFormatting = [.sortedKeys]
        // Codable equality also detects nested workout target and route
        // changes, not merely the plan title/date.
        guard let planned = try? encoder.encode(plan),
              let stored = try? encoder.encode(existing.plan),
              let related = try? encoder.encode(
                referencedRoutes
              ),
              let storedRoutes = try? encoder.encode(existing.routes)
        else { return true }
        return planned != stored || related != storedRoutes
    }

    static func needsMedia(
        plan: TrainingPlan, routes: [TrainingRoute],
        existing: AthleteOfflinePack?
    ) -> Bool {
        guard let existing else { return true }
        let mapIDs = Set(relatedRoutes(for: plan, from: routes)
            .filter { $0.coordinates.count >= 2 }.map(\.id))
        let images = Set(exerciseImageSources(in: plan).keys)
        return !mapIDs.isSubset(of: Set(existing.mapRouteIDs)) ||
            !images.isSubset(of: Set(existing.exerciseImageIDs))
    }

    // A plan exercise can retain its row ID when the selected exercise or
    // illustration changes. A cached bitmap is reusable only for the same URL.
    static func reusableExerciseImageIDs(current: [UUID: URL], previous: [UUID: URL], cached: Set<UUID>) -> Set<UUID> {
        Set(cached.filter { id in
            guard let source = current[id], source.scheme == "https" else { return false }
            return previous[id] == source
        })
    }

    static func exerciseImageSources(in plan: TrainingPlan) -> [UUID: URL] {
        let exercises = plan.weeks.flatMap(\.days).flatMap(\.sessions).flatMap(\.exercises)
        return Dictionary(exercises.compactMap { exercise -> (UUID, URL)? in
            guard let url = exercise.embeddedExercise.imageURL, url.scheme == "https" else { return nil }
            return (exercise.id, url)
        }, uniquingKeysWith: { first, _ in first })
    }

    static func canRetryMedia(
        lastAttempt: Date?, now: Date, retryAfter: TimeInterval = 15 * 60
    ) -> Bool {
        guard let lastAttempt else { return true }
        return now.timeIntervalSince(lastAttempt) >= retryAfter
    }
}

/// Background-safe, account-isolated incremental *asset* preparation.
/// Local workout data never waits for this service or for network availability.
@MainActor
final class ATHLTHAutomaticOfflineLibraryStore: ObservableObject {
    private let packs = AthleteOfflinePackStore()
    private let networkMonitor = NWPathMonitor()
    private let networkQueue = DispatchQueue(
        label: "com.athlth.offline-library.network"
    )
    private var isUnmeteredOnline = false
    private var isOnline = false
    private var signedInAccountID: UUID?
    private var latestPlans: [TrainingPlan] = []
    private var latestRoutes: [TrainingRoute] = []
    private var active = false
    private var work: Task<Void, Never>?
    private var pendingPreparation = false
    private var lastMediaAttemptByPlan: [UUID: Date] = [:]

    init() {
        networkMonitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let unmetered = connected &&
                !path.isExpensive && !path.isConstrained
            Task { @MainActor [weak self] in
                guard let self else { return }
                let reconnected = connected && !self.isOnline
                let mediaChanged = self.isUnmeteredOnline != unmetered
                self.isOnline = connected
                ATHLTHNetworkAvailability.connected = connected
                self.isUnmeteredOnline = unmetered
                if mediaChanged && unmetered { self.schedule() }
                if reconnected {
                    // Reuse the app's opt-in sync engines. This never
                    // uploads training data unless user consent exists.
                    NotificationCenter.default.post(
                        name: .athlthNetworkConnectivityRestored,
                        object: nil
                    )
                }
            }
        }
        networkMonitor.start(queue: networkQueue)
    }

    deinit {
        networkMonitor.cancel()
    }

    func update(
        userID: UUID?, plans: [TrainingPlan], routes: [TrainingRoute],
        isForeground: Bool
    ) {
        if signedInAccountID != userID {
            work?.cancel()
            pendingPreparation = false
            signedInAccountID = userID
            lastMediaAttemptByPlan = [:]
            if let userID {
                packs.load(userID: userID)
            } else {
                packs.clearActiveAccount()
            }
        }
        latestPlans = userID == nil ? [] : plans
        latestRoutes = userID == nil ? [] : routes
        active = userID != nil && isForeground
        if active {
            schedule()
        } else {
            pendingPreparation = false
            work?.cancel()
        }
    }

    private func schedule() {
        guard active, signedInAccountID != nil else { return }
        // Do not start a second preparation while the pack store is busy.
        // A changed plan is processed as soon as the prior pass unwinds.
        if work != nil { pendingPreparation = true; return }
        work = Task { [weak self] in
            guard let self else { return }
            defer {
                self.work = nil
                if self.pendingPreparation {
                    self.pendingPreparation = false
                    self.schedule()
                }
            }
            do {
                try await Task.sleep(for: .milliseconds(550))
            } catch { return }
            await self.prepareCurrentLibrary()
        }
    }

    private func prepareCurrentLibrary() async {
        guard active, let accountID = signedInAccountID else { return }
        let signpost = ATHLTHPerformance.begin("OfflineLibraryPreparation")
        defer { ATHLTHPerformance.end("OfflineLibraryPreparation", id: signpost) }
        let plans = latestPlans
        let routes = latestRoutes
        for plan in plans {
            guard !Task.isCancelled, active,
                  signedInAccountID == accountID else { return }
            let stored = packs.packs.first { $0.id == plan.id }
            if ATHLTHOfflineLibraryPreparationPolicy.needsLocalSnapshot(
                plan: plan, routes: routes, existing: stored
            ) {
                // First persist JSON plus referenced route coordinates.
                // A disconnected save must not touch the network.
                await packs.download(
                    plan: plan, routes: routes, userID: accountID,
                    includeMedia: false
                )
            }
            guard !Task.isCancelled, active,
                  signedInAccountID == accountID,
                  isUnmeteredOnline else { continue }
            let current = packs.packs.first { $0.id == plan.id }
            guard ATHLTHOfflineLibraryPreparationPolicy.needsMedia(
                plan: plan, routes: routes, existing: current
            ),
                  ATHLTHOfflineLibraryPreparationPolicy.canRetryMedia(
                    lastAttempt: lastMediaAttemptByPlan[plan.id], now: Date()
                  )
            else { continue }
            // Only optional media waits; local snapshots and explicit downloads do not.
            _ = await ATHLTHOptionalScrollWork.waitForQuiet()
            guard !Task.isCancelled, active, signedInAccountID == accountID, isUnmeteredOnline else { continue }
            lastMediaAttemptByPlan[plan.id] = Date()
            await packs.download(
                plan: plan, routes: routes, userID: accountID,
                includeMedia: true
            )
        }
    }
}
