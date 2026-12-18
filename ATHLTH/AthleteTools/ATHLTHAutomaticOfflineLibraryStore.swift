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
        let elapsed = now.timeIntervalSince(lastAttempt)
        return elapsed < 0 || elapsed >= retryAfter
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
    private var latestWorkouts: [PlannedSession] = []
    private var latestFavoriteExerciseIDs: [UUID] = []
    private weak var exerciseLibrary: ExerciseLibraryStore?
    private var lastArtworkAttempt: [URL: Date] = [:]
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
        workouts: [PlannedSession] = [], favoriteExerciseIDs: [UUID] = [],
        library: ExerciseLibraryStore? = nil, isForeground: Bool
    ) {
        if signedInAccountID != userID {
            work?.cancel()
            pendingPreparation = false
            signedInAccountID = userID
            lastMediaAttemptByPlan = [:]
            lastArtworkAttempt = [:]
            if let userID {
                packs.load(userID: userID)
            } else {
                packs.clearActiveAccount()
            }
        }
        latestPlans = userID == nil ? [] : plans
        latestRoutes = userID == nil ? [] : routes
        latestWorkouts = userID == nil ? [] : workouts
        latestFavoriteExerciseIDs = userID == nil ? [] : favoriteExerciseIDs
        exerciseLibrary = library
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

    // Keep optional image work out of a long scroll. Retry through the
    // existing coalesced scheduler without delaying local JSON snapshots.
    private func mediaWindow(owner: UUID) async -> Bool {
        let quiet = await ATHLTHOptionalScrollWork.waitForQuiet()
        guard !Task.isCancelled, active, signedInAccountID == owner, isUnmeteredOnline else { return false }
        if !quiet { pendingPreparation = true }
        return quiet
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
        }
        // The normal exercise renderer reads this same account-scoped
        // image cache. No synthetic training plans or library entries.
        if isUnmeteredOnline {
            guard await mediaWindow(owner: accountID) else { return }
            await prepareExerciseArtwork(owner: accountID, plans: plans)
        }
        for plan in plans {
            guard !Task.isCancelled, active,
                  signedInAccountID == accountID,
                  isUnmeteredOnline else { return }
            let current = packs.packs.first { $0.id == plan.id }
            guard ATHLTHOfflineLibraryPreparationPolicy.needsMedia(
                plan: plan, routes: routes, existing: current
            ),
                  ATHLTHOfflineLibraryPreparationPolicy.canRetryMedia(
                    lastAttempt: lastMediaAttemptByPlan[plan.id], now: Date()
                  )
            else { continue }
            // Only optional media waits; local snapshots and explicit downloads do not.
            guard await mediaWindow(owner: accountID) else { return }
            lastMediaAttemptByPlan[plan.id] = Date()
            await packs.download(
                plan: plan, routes: routes, userID: accountID,
                includeMedia: true
            )
        }
    }

    private func prepareExerciseArtwork(owner: UUID, plans: [TrainingPlan]) async {
        guard let library = exerciseLibrary else { return }
        let sessions = latestWorkouts + plans.flatMap(\.weeks).flatMap(\.days).flatMap(\.sessions)
        var urls: [URL] = []
        func append(_ entry: ExerciseLibraryEntry?) {
            guard let entry else { return }
            urls.append(contentsOf: [entry.imageStartURL, entry.imagePeakURL, entry.exercise.imageURL].compactMap { $0 })
        }
        // Favorites and saved standalone sessions are considered first.
        for id in latestFavoriteExerciseIDs { append(library.entry(withID: id)) }
        for session in sessions {
            for exercise in session.exercises {
                urls.append(contentsOf: [exercise.embeddedExercise.imageURL].compactMap { $0 })
                if let exerciseID = exercise.exerciseID {
                    append(library.entry(withID: exerciseID))
                }
            }
            for block in session.resolvedWorkoutBlocks where block.kind == .exercise {
                append(library.entryForWorkoutArtwork(block))
                if let image = block.exerciseSnapshot?.imageURL { urls.append(image) }
            }
        }
        var seen = Set<URL>()
        let candidates = urls.filter { ATHLTHOfflineExerciseArtworkPolicy.isEligible($0) && seen.insert($0).inserted }
        var attempts = 0
        for url in candidates {
            guard active, signedInAccountID == owner, isUnmeteredOnline, !Task.isCancelled else { return }
            if await ATHLTHOfflineExerciseArtworkCache.shared.cachedURL(url, owner: owner) != nil { continue }
            guard ATHLTHOfflineLibraryPreparationPolicy.canRetryMedia(lastAttempt: lastArtworkAttempt[url], now: Date()) else { continue }
            guard attempts < 24 else { break }
            guard await mediaWindow(owner: owner) else { return }
            attempts += 1
            lastArtworkAttempt[url] = Date()
            await ATHLTHOfflineExerciseArtworkCache.shared.prepare(url, owner: owner)
        }
    }

}
