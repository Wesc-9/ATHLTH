import Foundation
import Supabase

/// A restore must never replace the persisted workout journal while any
/// recorder owns an active or terminating workout, including a Watch-only one.
enum TrainingBackupRestoreSafetyPolicy {
    static func allowsRestore(
        phoneActive: Bool,
        strengthActive: Bool,
        mirroredWatchActive: Bool,
        watchReportedActive: Bool
    ) -> Bool {
        !phoneActive && !strengthActive &&
            !mirroredWatchActive && !watchReportedActive
    }
}

struct TrainingBackupChangeTracker {
    private(set) var revision: UInt64 = 0
    var isDirty = false

    mutating func markDirty() {
        revision &+= 1
        isDirty = true
    }

    mutating func didUpload(revision capturedRevision: UInt64) {
        isDirty = revision != capturedRevision
    }
}

struct TrainingBackupPayload: Codable, Equatable {
    let version: Int
    let ownerID: UUID
    let records: [String: Data]

    static let names = ["training", "goals", "strengthHistory", "runningLibrary", "exerciseLibrary", "coach", "phoneHistory"]

    /// Heart rate and calories from Apple Health never leave with a copy.
    static func withoutHealthMeasurements(_ log: StrengthWorkoutLog) -> StrengthWorkoutLog {
        var copy = log
        copy.healthMetrics = LinkedHealthWorkoutMetrics(
            healthKitWorkoutUUID: log.healthMetrics.healthKitWorkoutUUID, duration: nil,
            activeCalories: nil, averageHeartRate: nil, maxHeartRate: nil)
        return copy
    }

    static func withoutTracksAndMeasurements(_ workout: PhoneWorkout) -> PhoneWorkout {
        var copy = workout
        copy.points = []
        copy.ghostTrack = nil
        copy.plannedRouteCoordinates = nil
        copy.measuredActiveCalories = nil
        copy.measuredAverageHeartRate = nil
        copy.measuredMaximumHeartRate = nil
        if var minutes = copy.recordedRunningMinutes {
            for index in minutes.indices { minutes[index].watchHeartRateBPM = nil }
            copy.recordedRunningMinutes = minutes
        }
        copy.healthRoutePending = nil
        copy.healthExportPending = nil
        return copy
    }

    static func capture(userID: UUID) throws -> Self {
        var records: [String: Data] = [:]
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for name in names {
            if name == "strengthHistory" {
                let logs = try WorkoutHistoryDatabase.load(StrengthWorkoutLog.self, name, userID)
                records[name] = try encoder.encode(logs.map(withoutHealthMeasurements))
            } else if name == "phoneHistory" {
                let logs = try WorkoutHistoryDatabase.load(PhoneWorkout.self, name, userID)
                records[name] = try encoder.encode(logs.map(withoutTracksAndMeasurements))
            } else if let data = UserDefaults.standard.data(forKey: AccountLocalStorage.key(name, userID: userID)) {
                if name == "training" {
                    _ = try JSONDecoder().decode(AccountTrainingContent.self, from: data)
                    guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw BackupError.invalidBackup }
                    object.removeValue(forKey: "onboardingProfile")
                    records[name] = try JSONSerialization.data(withJSONObject: object, options: .sortedKeys)
                } else {
                    records[name] = data
                }
            }
        }
        return Self(version: 1, ownerID: userID, records: records)
    }

    func validate(for userID: UUID) throws {
        guard version == 1, ownerID == userID,
              Set(records.keys).isSubset(of: Set(Self.names)) else { throw BackupError.invalidBackup }
        for data in records.values { _ = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) }
        // Decode each public model before replacing anything on this device.
        let decoder = JSONDecoder()
        if let data = records["phoneHistory"] {
            let rows = try decoder.decode([PhoneWorkout].self, from: data)
            guard Set(rows.map(\.id)).count == rows.count else { throw BackupError.invalidBackup }
        }
        if let data = records["training"] {
            _ = try decoder.decode(AccountTrainingContent.self, from: data)
        }
        if let data = records["goals"] { _ = try decoder.decode([ATHLTHGoal].self, from: data) }
        if let data = records["strengthHistory"] {
            let rows = try decoder.decode([StrengthWorkoutLog].self, from: data)
            guard Set(rows.map(\.id)).count == rows.count else { throw BackupError.invalidBackup }
        }
        if let data = records["runningLibrary"] { _ = try decoder.decode([RunningWorkoutTemplate].self, from: data) }
        if let data = records["exerciseLibrary"] { _ = try decoder.decode([Exercise].self, from: data) }
    }
}

enum BackupError: LocalizedError {
    case changedDuringRestore, invalidBackup, tooLarge, accountChanged, consentRequired, activeWorkout
    var errorDescription: String? {
        switch self {
        case .changedDuringRestore: return ATHLTHLocalization.choose(
            english: "Local data changed. Check your latest workouts and try restoring again.",
            norwegian: "Lokale data ble endret. Sjekk de siste øktene og prøv å gjenopprette på nytt.")
        case .invalidBackup: return ATHLTHLocalization.choose(english: "This backup is incompatible or belongs to another account. Nothing was restored.", norwegian: "Sikkerhetskopien passer ikke eller tilhører en annen konto. Ingenting ble gjenopprettet.")
        case .tooLarge: return ATHLTHLocalization.choose(english: "This backup is too large. Your local data is safe; contact support.", norwegian: "Sikkerhetskopien er for stor. Dataene på telefonen er trygge. Kontakt support.")
        case .accountChanged: return ATHLTHLocalization.choose(english: "Your account changed. Please try again.", norwegian: "Kontoen ble endret. Prøv igjen.")
        case .activeWorkout: return ATHLTHLocalization.choose(english: "Finish your active iPhone or Apple Watch workout before restoring a backup.", norwegian: "Avslutt den aktive økten på iPhone eller Apple Watch før du gjenoppretter.")
        case .consentRequired: return ATHLTHLocalization.choose(english: "Enable cloud backup before uploading training data.", norwegian: "Slå på sikkerhetskopiering før du laster opp treningsdata.")
        }
    }
}

struct TrainingBackupRow: Codable, Identifiable {
    let user_id: UUID
    let device_id: UUID
    let payload: TrainingBackupPayload
    let updated_at: Date
    var id: UUID { device_id }
}

/// The list never needs the training data itself, which can be many megabytes.
struct TrainingBackupSummary: Decodable, Identifiable, Equatable {
    let device_id: UUID
    let updated_at: Date
    var id: UUID { device_id }
}

@MainActor
final class TrainingBackupStore: ObservableObject {
    @Published private(set) var status = ATHLTHLocalization.choose(english: "Cloud backup is off until you choose to enable it.", norwegian: "Sikkerhetskopiering er av til du slår den på.")
    @Published private(set) var enabled = false
    @Published private(set) var isBusy = false
    @Published private(set) var available: [TrainingBackupSummary] = []
    private var lastPayload: TrainingBackupPayload?
    private var accountID: UUID?
    private var changes = TrainingBackupChangeTracker()
    private var isDirty: Bool {
        get { changes.isDirty }
        set { changes.isDirty = newValue }
    }
    private var scheduledBackupTask: Task<Void, Never>?
    @Published private(set) var lastSuccessfulBackupAt: Date?
    private let automaticBackupDelay: Duration = .seconds(20)
    private let client = SupabaseEnvironment.client
    let deviceID: UUID

    init() {
        // UserDefaults can be restored by iCloud. A new installation must get its own slot.
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("athlth-backup-device")
        if let data = try? String(contentsOf: url, encoding: .utf8), let id = UUID(uuidString: data) {
            deviceID = id
        } else {
            let id = UUID(); deviceID = id
            try? id.uuidString.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func switchAccount(_ id: UUID?) {
        scheduledBackupTask?.cancel()
        scheduledBackupTask = nil
        accountID = id
        lastPayload = nil
        isDirty = false
        available = []
        enabled = id.flatMap {
            AccountLocalStorage.read(
                Bool.self,
                name: "cloudBackupConsent",
                userID: $0
            )
        } ?? false
        lastSuccessfulBackupAt = id.flatMap {
            AccountLocalStorage.read(
                Date.self,
                name: "cloudBackupLastSuccessfulAt",
                userID: $0
            )
        }
        status =
            id == nil
                ? ATHLTHLocalization.choose(english: "Sign in to manage cloud backups.", norwegian: "Logg inn for å styre sikkerhetskopier.")
                : enabled
                    ? ATHLTHLocalization.choose(english: "Automatic backup is ready.", norwegian: "Automatisk sikkerhetskopiering er klar.")
                    : ATHLTHLocalization.choose(english: "Automatic training backup is off.", norwegian: "Automatisk sikkerhetskopiering er av.")
    }

    private struct ConsentChange: Encodable {
        let p_enabled: Bool
        let p_delete: Bool
    }
    private struct RemoteConsent: Decodable { let enabled: Bool }

    private func rememberConsent(_ value: Bool, userID: UUID) {
        enabled = value
        AccountLocalStorage.write(
            value,
            name: "cloudBackupConsent",
            userID: userID
        )
        AccountLocalStorage.write(
            Date(),
            name: "cloudBackupConsentChangedAt",
            userID: userID
        )
        lastPayload = nil

        if value {
            markDirty(userID: userID)
        } else {
            scheduledBackupTask?.cancel()
            scheduledBackupTask = nil
            isDirty = false
        }
    }

    func setEnabled(_ value: Bool) async {
        guard let userID = accountID, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        // Stop this device immediately, even if server revocation needs a retry.
        if !value { rememberConsent(false, userID: userID) }
        do {
            try checkAccount(userID)
            try await client.rpc("set_training_backup_consent", params: ConsentChange(p_enabled: value, p_delete: false)).execute()
            try checkAccount(userID)
            rememberConsent(value, userID: userID)
            status = value ? ATHLTHLocalization.choose(english: "Cloud backup enabled. Waiting for the next backup.", norwegian: "Sikkerhetskopiering er på. Venter på neste kopi.") : ATHLTHLocalization.choose(english: "Backup stopped for this account. Existing copies remain until you delete them.", norwegian: "Sikkerhetskopiering er stoppet for kontoen. Tidligere kopier beholdes til du sletter dem.")
            if value {
                // The first copy must not depend on keeping the app open for five minutes.
                isBusy = false
                await backUp(userID: userID, force: true)
            }
        } catch {
            if accountID == userID {
                status = value ? ATHLTHLocalization.choose(english: "Could not enable backup: \(error.localizedDescription)", norwegian: "Kunne ikke slå på sikkerhetskopiering: \(error.localizedDescription)") : ATHLTHLocalization.choose(english: "Stopped on this phone. Could not stop other devices; reconnect and turn backup off again: \(error.localizedDescription)", norwegian: "Stoppet på denne telefonen. Kunne ikke stoppe andre enheter. Koble til nettet og slå av på nytt: \(error.localizedDescription)")
            }
        }
    }

    func deleteCloudBackups(userID: UUID) async {
        guard !isBusy else { return }
        guard accountID == userID else { return }
        rememberConsent(false, userID: userID)
        isBusy = true
        defer { isBusy = false }
        do {
            try checkAccount(userID)
            try await client.rpc("set_training_backup_consent", params: ConsentChange(p_enabled: false, p_delete: true)).execute()
            try checkAccount(userID)
            available = []
            status = ATHLTHLocalization.choose(english: "Cloud backup records deleted. Local data is unchanged. Provider disaster-recovery copies follow its retention policy.", norwegian: "Sikkerhetskopiene er slettet. Dataene på telefonen er uendret. Leverandørens egne kopier slettes etter deres regler.")
        } catch { if accountID == userID { status = ATHLTHLocalization.choose(english: "Backup is off, but deletion failed: \(error.localizedDescription). Try again.", norwegian: "Sikkerhetskopiering er av, men slettingen mislyktes: \(error.localizedDescription). Prøv igjen.") } }
    }

    func beginChangeTracking(userID: UUID) {
        guard accountID == userID else { return }
        isDirty = false
    }

    func markDirty(userID: UUID) {
        guard accountID == userID else { return }

        changes.markDirty()
        guard enabled else { return }
        scheduleAutomaticBackup(userID: userID)
    }

    private func scheduleAutomaticBackup(userID: UUID) {
        guard scheduledBackupTask == nil,
              enabled,
              accountID == userID
        else {
            return
        }

        scheduledBackupTask = Task { @MainActor in
            try? await Task.sleep(
                for: automaticBackupDelay
            )

            guard !Task.isCancelled else { return }
            scheduledBackupTask = nil

            await backUp(userID: userID)

            if isDirty,
               enabled,
               accountID == userID {
                scheduleAutomaticBackup(
                    userID: userID
                )
            }
        }
    }

    func performFailsafeBackup(
        userID: UUID,
        maximumAge: TimeInterval = 30 * 60
    ) async {
        guard enabled,
              accountID == userID
        else {
            return
        }

        if isDirty {
            await backUp(userID: userID)
            return
        }

        guard lastSuccessfulBackupAt == nil ||
              Date().timeIntervalSince(
                lastSuccessfulBackupAt ?? .distantPast
              ) >= maximumAge
        else {
            return
        }

        // The failsafe intentionally captures once even when no dirty event
        // was observed. It protects against a future persistence path that
        // forgets to emit a dirty signal without returning to frequent polling.
        await backUp(
            userID: userID,
            force: true
        )
    }

    private func checkAccount(_ id: UUID) throws {
        guard accountID == id, client.auth.currentUser?.id == id else { throw BackupError.accountChanged }
    }

    func backUp(userID: UUID, force: Bool = false) async {
        guard enabled, !isBusy else { return }
        guard force || isDirty else { return }

        isBusy = true
        defer { isBusy = false }

        do {
            try checkAccount(userID)
            let capturedRevision = changes.revision
            let payload = try await Task.detached(priority: .utility) {
                try TrainingBackupPayload.capture(userID: userID)
            }.value
            try Task.checkCancellation()
            try checkAccount(userID)
            guard enabled else { throw BackupError.consentRequired }

            if !force,
               let lastPayload,
               payload == lastPayload {
                changes.didUpload(revision: capturedRevision)
                return
            }

            try await upload(
                payload,
                deviceID: deviceID
            )
            try checkAccount(userID)

            let completedAt = Date()
            lastPayload = payload
            // An edit may arrive while the previous snapshot is uploading.
            // Leave it pending so the scheduler uploads the newer snapshot.
            changes.didUpload(revision: capturedRevision)
            lastSuccessfulBackupAt = completedAt
            AccountLocalStorage.write(
                completedAt,
                name: "cloudBackupLastSuccessfulAt",
                userID: userID
            )
            status =
                ATHLTHLocalization.choose(english: "Backed up.", norwegian: "Sikkerhetskopiert.")
        } catch {
            if accountID == userID {
                status =
                    ATHLTHLocalization.choose(english: "Backup pending: \(error.localizedDescription) Your data remains on this phone.", norwegian: "Sikkerhetskopien venter: \(error.localizedDescription) Dataene ligger fortsatt på telefonen.")
            }
        }
    }

    private func upload(_ payload: TrainingBackupPayload, deviceID: UUID) async throws {
        try checkAccount(payload.ownerID)
        guard enabled else { throw BackupError.consentRequired }
        let consents: [RemoteConsent] = try await client.from("training_backup_consent").select("enabled").eq("user_id", value: payload.ownerID).execute().value
        try checkAccount(payload.ownerID)
        guard consents.first?.enabled == true else {
            rememberConsent(false, userID: payload.ownerID)
            throw BackupError.consentRequired
        }
        try await Task.detached(priority: .utility) {
            try payload.validate(for: payload.ownerID)
            guard try JSONEncoder().encode(payload).count <= 20_000_000 else { throw BackupError.tooLarge }
        }.value
        try Task.checkCancellation()
        try checkAccount(payload.ownerID)
        guard enabled else { throw BackupError.consentRequired }
        let row = TrainingBackupRow(user_id: payload.ownerID, device_id: deviceID, payload: payload, updated_at: Date())
        try await client.from("account_training_backups").upsert(row, onConflict: "user_id,device_id").execute()
    }

    func loadBackups(userID: UUID) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try checkAccount(userID)
            let rows: [TrainingBackupSummary] = try await client.from("account_training_backups").select("device_id,updated_at").eq("user_id", value: userID).order("updated_at", ascending: false).limit(20).execute().value
            try checkAccount(userID)
            available = rows
            if rows.isEmpty { status = ATHLTHLocalization.choose(english: "No cloud backups yet. Use Back up now to create one.", norwegian: "Ingen sikkerhetskopier ennå. Trykk Sikkerhetskopier nå for å lage en.") }
        } catch { if accountID == userID { status = error.localizedDescription } }
    }

    func restore(
        _ backup: TrainingBackupSummary,
        userID: UUID,
        canApply: @MainActor () -> Bool
    ) async -> Bool {
        guard enabled, !isBusy, canApply() else { return false }
        isBusy = true
        defer { isBusy = false }
        do {
            try checkAccount(userID)
            let rows: [TrainingBackupRow] = try await client.from("account_training_backups").select()
                .eq("user_id", value: userID).eq("device_id", value: backup.device_id).limit(1).execute().value
            try checkAccount(userID)
            guard let row = rows.first, row.user_id == userID else { throw BackupError.invalidBackup }
            let revision = changes.revision
            let incoming = row.payload
            let recovery = try await Task.detached(priority: .utility) {
                try incoming.validate(for: userID)
                return try TrainingBackupPayload.capture(userID: userID)
            }.value
            try Task.checkCancellation()
            try checkAccount(userID)
            guard changes.revision == revision else { throw BackupError.changedDuringRestore }
            guard canApply() else { throw BackupError.activeWorkout }
            try await upload(recovery, deviceID: UUID())
            try Task.checkCancellation()
            try checkAccount(userID)
            guard enabled else { throw BackupError.consentRequired }
            guard changes.revision == revision else { throw BackupError.changedDuringRestore }
            // The workout may have started while the recovery snapshot was
            // uploading. Never overwrite its live persistence journal.
            guard canApply() else { throw BackupError.activeWorkout }
            var restoredRecords = row.payload.records
            if let data = restoredRecords["training"] {
                var training = try JSONDecoder().decode(AccountTrainingContent.self, from: data)
                training.onboardingProfile = AccountLocalStorage.read(AccountTrainingContent.self, name: "training", userID: userID)?.onboardingProfile
                restoredRecords["training"] = try JSONEncoder().encode(training)
            }
            // Stage the complete, already-validated snapshot before touching
            // any local keys. An interrupted restore is replayed at next launch
            // before account stores are initialized.
            try TrainingBackupRestoreJournal.stage(
                records: restoredRecords,
                userID: userID
            )
            try TrainingBackupRestoreJournal.finishPending()
            lastPayload = nil
            markDirty(userID: userID)
            status = ATHLTHLocalization.choose(english: "Training data restored. Your previous data is also backed up.", norwegian: "Treningsdataene er gjenopprettet. De forrige dataene er også kopiert.")
            return true
        } catch {
            if accountID == userID { status = error.localizedDescription }
            return false
        }
    }
}
