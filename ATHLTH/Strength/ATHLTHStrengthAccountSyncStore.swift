import Combine
import Foundation
import Supabase

/// Minimal completed-strength record for account sync.
/// This purpose-built DTO cannot carry HealthKit identifiers/metrics, sleep,
/// HRV, live HR, GPS positions or workout-place details.
struct ATHLTHStrengthSyncDocument: Codable, Equatable {
    let id: UUID
    let plannedSessionID: UUID?
    let captureDevice: WorkoutCaptureDevice
    let trackingMode: StrengthTrackingMode
    let title: String
    let startedAt: Date
    let endedAt: Date
    let exercises: [StrengthExerciseLog]

    init?(workout: StrengthWorkoutLog) {
        guard workout.isFinished,
              let ended = workout.endedAt, ended >= workout.startedAt else {
            return nil
        }
        id = workout.id
        plannedSessionID = workout.plannedSessionID
        captureDevice = workout.captureDevice
        trackingMode = workout.trackingMode
        title = workout.title
        startedAt = workout.startedAt
        endedAt = ended
        exercises = Self.sanitizedExercises(workout.exercises)
    }

    // Apply the same privacy boundary on both encoding and reconstruction.
    // Codable decoding can bypass init(workout:), including old cloud rows.
    private static func sanitizedExercises(_ exercises: [StrengthExerciseLog]) -> [StrengthExerciseLog] {
        exercises.map { original in
            var value = original
            value.exercise.instructions = []
            value.targetHeartRateZone = nil
            value.sets = original.sets.map { source in
                var set = source
                set.plannedNote = nil
                set.watchAverageHeartRateBPM = nil
                set.watchMaximumHeartRateBPM = nil
                set.watchMeasuredDistanceMeters = nil
                set.watchActiveDurationSeconds = nil
                set.hybridTargetHeartRateZone = nil
                return set
            }
            return value
        }
    }

    func asWorkout() -> StrengthWorkoutLog {
        StrengthWorkoutLog(
            id: id,
            plannedSessionID: plannedSessionID,
            watchSessionID: nil,
            captureDevice: captureDevice,
            trackingMode: trackingMode,
            title: title,
            startedAt: startedAt,
            endedAt: endedAt,
            exercises: Self.sanitizedExercises(exercises),
            healthMetrics: LinkedHealthWorkoutMetrics(
                healthKitWorkoutUUID: nil,
                duration: nil,
                activeCalories: nil,
                averageHeartRate: nil,
                maxHeartRate: nil
            )
        )
    }
}

@MainActor
final class ATHLTHStrengthAccountSyncStore: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var lastSuccessfulSync: Date?
    @Published private(set) var status = ATHLTHLocalization.choose(english: "Strength history sync waits for sign-in.", norwegian: "Styrkehistorikk venter på innlogging.")

    private struct Record: Codable {
        let user_id: UUID
        let workout_id: UUID
        let started_at: Date
        let ended_at: Date
        let document: ATHLTHStrengthSyncDocument

        init(userID: UUID, document: ATHLTHStrengthSyncDocument) {
            self.user_id = userID
            workout_id = document.id
            started_at = document.startedAt
            ended_at = document.endedAt
            self.document = document
        }

        func validatedWorkout(owner: UUID) -> StrengthWorkoutLog? {
            guard user_id == owner, workout_id == document.id,
                  ended_at >= started_at,
                  abs(document.startedAt.timeIntervalSince(started_at)) < 1,
                  abs(document.endedAt.timeIntervalSince(ended_at)) < 1,
                  document.exercises.count <= 200 else { return nil }
            return document.asWorkout()
        }
    }

    private struct Deletion: Codable {
        let user_id: UUID
        let workout_id: UUID
    }

    private static var syncingAccounts = Set<UUID>()
    private let client = SupabaseEnvironment.client
    private var accountID: UUID?
    private var task: Task<Void, Never>?
    private var lastSyncedLocalIDs: Set<UUID>?
    private var lastSyncedDeletionIDs: Set<UUID>?
    private var accountGeneration = UUID()
    private var pendingSync = false

    // Append-only synchronization: identity, rather than count, determines
    // whether a completed recording has been considered by the last read.
    static func consideredLocalIDs(captured: Set<UUID>, remote: Set<UUID>,
                                   current: Set<UUID>) -> Set<UUID> {
        current.intersection(captured.union(remote))
    }

    func switchAccount(_ id: UUID?) {
        guard accountID != id else { return }
        task?.cancel()
        task = nil
        accountID = id
        accountGeneration = UUID()
        pendingSync = false
        isBusy = false
        lastSuccessfulSync = nil
        lastSyncedLocalIDs = nil
        lastSyncedDeletionIDs = nil
        status = id == nil ? ATHLTHLocalization.choose(english: "Sign in to sync training history.", norwegian: "Logg inn for å synkronisere treningshistorikken.") :
            ATHLTHLocalization.choose(english: "Strength training history syncs automatically with your account.", norwegian: "Styrkehistorikken synkroniseres automatisk med kontoen din.")
    }

    func scheduleSync(session: AppSessionStore, strength: StrengthWorkoutStore) {
        guard session.signedIn, !session.previewModeEnabled else { return }
        let id = session.profile.userID
        switchAccount(id)
        if isBusy { pendingSync = true; return }
        task?.cancel()
        task = Task { [weak self, weak session, weak strength] in
            do { try await Task.sleep(for: .milliseconds(1000)) }
            catch { return }
            guard !Task.isCancelled, let self, let session, let strength else {
                return
            }
            await self.sync(session: session, strength: strength)
        }
    }

    func sync(session: AppSessionStore, strength: StrengthWorkoutStore, force: Bool = false) async {
        guard ATHLTHNetworkAvailability.permitsNetworkAttempt, session.signedIn, !session.previewModeEnabled,
              let owner = accountID,
              session.profile.userID == owner,
              client.auth.currentUser?.id == owner,
              strength.recordingAccountID == owner,
              !isBusy, !Self.syncingAccounts.contains(owner) else { return }
        // Periodic foreground checks are cheap when nothing changed. Local
        // completed workouts bypass this delay and publish promptly.
        if !force, let lastSuccessfulSync,
           (0..<60).contains(Date().timeIntervalSince(lastSuccessfulSync)),
           lastSyncedLocalIDs == Set(strength.workoutHistory.map(\.id)),
           lastSyncedDeletionIDs == StrengthWorkoutStore.deletedHistoryIDs(for: owner) {
            return
        }

        let generation = accountGeneration
        Self.syncingAccounts.insert(owner)
        isBusy = true
        defer {
            Self.syncingAccounts.remove(owner)
            if accountGeneration == generation {
                isBusy = false
                if pendingSync {
                    pendingSync = false
                    scheduleSync(session: session, strength: strength)
                }
            }
        }

        func ownsSync() -> Bool {
            !Task.isCancelled && accountGeneration == generation &&
                accountID == owner && session.signedIn && !session.previewModeEnabled &&
                session.profile.userID == owner && strength.recordingAccountID == owner && client.auth.currentUser?.id == owner
        }

        do {
            // Read durable deletions first. If the new schema is unavailable,
            // fail closed: do not upload stale records or claim full sync.
            let pageSize = 200
            var remoteDeletions = Set<UUID>()
            var deletionOffset = 0
            while true {
                let page: [Deletion] = try await client.from("account_strength_workout_deletions")
                    .select("user_id,workout_id").eq("user_id", value: owner)
                    .order("workout_id", ascending: true)
                    .range(from: deletionOffset, to: deletionOffset + pageSize - 1).execute().value
                guard ownsSync() else { return }
                remoteDeletions.formUnion(page.filter { $0.user_id == owner }.map(\.workout_id))
                deletionOffset += page.count
                if page.count < pageSize { break }
            }
            _ = try strength.applyAccountHistoryDeletions(remoteDeletions, for: owner)
            let localDeletions = StrengthWorkoutStore.deletedHistoryIDs(for: owner)
            var pendingDeletes = 0
            for id in localDeletions.subtracting(remoteDeletions).sorted(by: { $0.uuidString < $1.uuidString }) {
                guard ownsSync() else { return }
                do {
                    try await client.from("account_strength_workout_deletions")
                        .insert(Deletion(user_id: owner, workout_id: id)).execute()
                    guard ownsSync() else { return }
                    remoteDeletions.insert(id)
                } catch {
                    // A concurrent device may already have deleted this ID.
                    // The next read confirms it; never drop the local marker.
                    pendingDeletes += 1
                }
            }
            // First fetch every page; a truncated listing must never cause
            // a server record to be treated as missing or deleted.
            var remote: [Record] = []
            while true {
                let page: [Record] = try await client
                    .from("account_strength_workout_sync")
                    .select("user_id,workout_id,started_at,ended_at,document")
                    .eq("user_id", value: owner)
                    .order("ended_at", ascending: false)
                    .order("workout_id", ascending: true)
                    .range(from: remote.count, to: remote.count + pageSize - 1)
                    .execute().value
                guard ownsSync() else { return }
                remote.append(contentsOf: page)
                if page.count < pageSize { break }
            }

            // Invalid rows must not count as successful synchronization.
            // Keep their IDs reserved so we do not repeatedly attempt inserts
            // that cannot succeed against the existing unique server record.
            let remoteIDs = Set(remote.filter { $0.user_id == owner }.map(\.workout_id))
            let validatedRemote = remote.compactMap { $0.validatedWorkout(owner: owner) }
            let hasInvalidRemoteRows = validatedRemote.count != remote.count
            let local = strength.workoutHistory
            let deletedIDs = StrengthWorkoutStore.deletedHistoryIDs(for: owner)
            var seenLocal = Set<UUID>()
            let missing = local.compactMap { workout -> Record? in
                guard seenLocal.insert(workout.id).inserted,
                      !remoteIDs.contains(workout.id), !deletedIDs.contains(workout.id),
                      let document = ATHLTHStrengthSyncDocument(
                          workout: workout
                      ) else { return nil }
                return Record(userID: owner, document: document)
            }

            // Append-only: a stale device cannot replace a newer/sanitized
            // workout. Offline completions are retried next time when online.
            // Insert individually to survive another device winning a race
            // for the same workout ID, without losing other pending records.
            var pendingUploads = 0
            for row in missing {
                guard ownsSync() else { return }
                // Deletion may occur while the paginated request is in flight.
                guard !StrengthWorkoutStore.deletedHistoryIDs(for: owner).contains(row.workout_id) else { continue }
                do {
                    try await client.from("account_strength_workout_sync")
                        .insert(row).execute()
                } catch {
                    // Concurrent insertion may have won this ID. Verify on
                    // the next fetch, never overwrite or discard local data.
                    pendingUploads += 1
                }
            }

            guard ownsSync() else { return }
            // Local records always win for the same ID: they may contain
            // private HealthKit associations not sent to the server.
            let currentIDs = Set(strength.workoutHistory.map(\.id))
            let downloads = validatedRemote.filter { !currentIDs.contains($0.id) }
            let added = try strength.mergeAccountSyncedWorkouts(
                downloads, for: owner
            )
            let currentDeletions = StrengthWorkoutStore.deletedHistoryIDs(for: owner)
            if hasInvalidRemoteRows || pendingUploads > 0 || pendingDeletes > 0 || !currentDeletions.isSubset(of: remoteDeletions) {
                // Do not claim an incomplete upload is fully synchronized.
                lastSuccessfulSync = nil
                lastSyncedLocalIDs = nil
                lastSyncedDeletionIDs = nil
                status = ATHLTHLocalization.choose(english: "Training history changes are waiting for synchronization. Local changes are safe.", norwegian: "Endringer i treningshistorikken venter på synkronisering. Lokale endringer er bevart.")
            } else {
                lastSuccessfulSync = Date()
                lastSyncedDeletionIDs = currentDeletions
                lastSyncedLocalIDs = Self.consideredLocalIDs(
                    captured: Set(local.map(\.id)), remote: remoteIDs,
                    current: Set(strength.workoutHistory.map(\.id))
                )
                status = ATHLTHLocalization.choose(english: "Training history synced. \(added) new workouts received.", norwegian: "Treningshistorikk synkronisert. \(added) nye økter mottatt.")
            }
        } catch {
            if ownsSync() {
                // Do not expose arbitrary backend error text in the UI.
                lastSyncedLocalIDs = nil
                lastSyncedDeletionIDs = nil
                status = ATHLTHLocalization.choose(english: "Offline or sync unavailable; local workouts remain safe.", norwegian: "Synkronisering er utilgjengelig. Lokale økter er bevart.")
            }
        }
    }
}
