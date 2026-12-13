import Foundation
import Combine
import CryptoKit
import Supabase

enum ATHLTHHealthProfileSyncDecision {
    enum Action: Equatable { case unchanged, upload, download, conflict }
    static func choose(local: String, remote: String, acknowledged: String?, localIsEmpty: Bool) -> Action {
        if local == remote { return .unchanged }
        if let acknowledged {
            if local == acknowledged { return .download }
            if remote == acknowledged { return .upload }
            return .conflict
        }
        return localIsEmpty ? .download : .conflict
    }
}

@MainActor
final class ATHLTHHealthProfileSyncStore: ObservableObject {
    static let shared = ATHLTHHealthProfileSyncStore()
    @Published private(set) var enabled = false
    @Published private(set) var pendingRevocation = false
    @Published private(set) var isBusy = false
    @Published private(set) var hasConflict = false
    @Published private(set) var status = ""
    private let client = SupabaseEnvironment.client
    private let storageName = "healthProfileSyncConsent.v1"
    private var owner: UUID?
    private var generation = UUID()
    private var scheduled: Task<Void, Never>?
    private var lastConsentProbe: Date?

    private struct Consent: Codable {
        let id: UUID
        var acknowledged: String?
        var revokePending: Bool = false
    }
    private struct Remote: Decodable {
        let revision: Int64
        let consent_id: UUID?
        let body_base64: String?
    }
    private struct Change: Encodable {
        let p_action: String
        let p_expected_revision: Int64
        let p_consent_id: UUID
        let p_body_base64: String?
        enum CodingKeys: String, CodingKey {
            case p_action, p_expected_revision, p_consent_id, p_body_base64
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(p_action, forKey: .p_action)
            try c.encode(p_expected_revision, forKey: .p_expected_revision)
            try c.encode(p_consent_id, forKey: .p_consent_id)
            if let p_body_base64 { try c.encode(p_body_base64, forKey: .p_body_base64) }
            else { try c.encodeNil(forKey: .p_body_base64) }
        }
    }
    enum Request { case automatic, enable, revoke, useLocal, useRemote }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
    private func consent(_ id: UUID) -> Consent? {
        AccountLocalStorage.read(Consent.self, name: storageName, userID: id)
    }
    private func setConsent(_ value: Consent?, userID: UUID) {
        if let value { AccountLocalStorage.write(value, name: storageName, userID: userID) }
        else { UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key(storageName, userID: userID)) }
        enabled = value != nil && value?.revokePending == false
        pendingRevocation = value?.revokePending == true
    }
    func switchAccount(_ userID: UUID?) {
        guard owner != userID else { return }
        scheduled?.cancel()
        scheduled = nil
        generation = UUID()
        owner = userID
        lastConsentProbe = nil
        let saved = userID.flatMap { consent($0) }
        enabled = saved != nil && saved?.revokePending == false
        pendingRevocation = saved?.revokePending == true
        isBusy = false
        hasConflict = false
        status = ""
    }
    func schedule(session: AppSessionStore) {
        switchAccount(session.signedIn && !session.previewModeEnabled ? session.profile.userID : nil)
        guard owner != nil, session.onboardingCompleted else { return }
        // Discover an existing account-wide consent without asking the user
        // again on every device. No profile is uploaded during discovery.
        if !enabled, !pendingRevocation, let lastConsentProbe,
           Date().timeIntervalSince(lastConsentProbe) < 20 { return }
        guard !isBusy else { return } // foreground cadence reconciles any in-flight edits
        scheduled?.cancel()
        scheduled = Task { [weak self, weak session] in
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            guard !Task.isCancelled, let self, let session else { return }
            await self.perform(.automatic, session: session)
        }
    }

    func perform(_ request: Request, session: AppSessionStore) async {
        switchAccount(session.signedIn && !session.previewModeEnabled ? session.profile.userID : nil)
        guard let id = owner, !isBusy, session.onboardingCompleted else { return }
        var saved = consent(id)
        if case .revoke = request {
            guard var previous = saved else { return }
            previous.revokePending = true
            setConsent(previous, userID: id)
            saved = previous
            hasConflict = false
        }
        if client.auth.currentUser?.id != id {
            status = tr("Waiting for account connection.", "Venter på kontotilkobling.")
            return
        }
        let stamp = generation
        isBusy = true
        defer { if generation == stamp { isBusy = false } }
        func owns() -> Bool {
            !Task.isCancelled && generation == stamp && owner == id &&
                session.signedIn && session.onboardingCompleted && !session.previewModeEnabled && session.profile.userID == id &&
                client.auth.currentUser?.id == id
        }
        do {
            let rows: [Remote] = try await client.from("health_profile_account_state")
                .select("revision,consent_id,body_base64").eq("user_id", value: id).limit(1).execute().value
            guard owns() else { return }
            lastConsentProbe = Date()
            let row = rows.first
            if let saved, saved.revokePending {
                if let row, row.consent_id == saved.id {
                    _ = try await change(.init(p_action: "revoke", p_expected_revision: row.revision,
                        p_consent_id: saved.id, p_body_base64: nil))
                    guard owns() else { return }
                }
                // An old consent cannot revoke a later, newly authorized generation.
                setConsent(nil, userID: id)
                hasConflict = false
                status = tr("Sync disabled. Local profile retained.", "Synkronisering avslått. Lokal profil beholdt.")
                return
            }

            if case .automatic = request {
                if let token = row?.consent_id {
                    if saved?.id != token {
                        // Only a server-side explicit consent authorizes this.
                        saved = Consent(id: token, acknowledged: nil)
                        setConsent(saved, userID: id)
                    }
                } else {
                    if saved != nil {
                        setConsent(nil, userID: id)
                        status = tr("Account sync was disabled.", "Kontosynkronisering er slått av.")
                    }
                    hasConflict = false
                    return
                }
            }
            let local = session.onboardingProfile?.accountHealthBasics ?? .empty
            guard Self.valid(local) else { throw SyncError.invalid }
            let localData = try data(local)
            let localHash = fingerprint(localData)
            if case .enable = request {
                if let row, let token = row.consent_id {
                    saved = saved?.id == token ? saved : Consent(id: token, acknowledged: nil)
                    setConsent(saved, userID: id)
                } else {
                    guard session.checkpointTrainingContent(), owns() else { throw SyncError.invalid }
                    let token = UUID()
                    let revision = try await change(.init(p_action: "enable", p_expected_revision: row?.revision ?? 0,
                        p_consent_id: token, p_body_base64: localData.base64EncodedString()))
                    guard owns(), revision > (row?.revision ?? 0) else { return }
                    setConsent(Consent(id: token, acknowledged: localHash), userID: id)
                    hasConflict = false
                    status = tr("Profile synchronized.", "Profilen er synkronisert.")
                    return
                }
            }
            guard var current = saved else { return }
            guard let row, row.consent_id == current.id, let body = row.body_base64 else {
                setConsent(nil, userID: id)
                hasConflict = false
                status = tr("Account consent changed. Enable again if you wish.", "Kontosamtykket er endret. Aktiver på nytt om ønskelig.")
                return
            }
            guard let bytes = Data(base64Encoded: body), bytes.count <= 12_288 else {
                throw SyncError.invalid
            }
            let remote = try JSONDecoder().decode(HealthProfileBasics.self, from: bytes)
            guard Self.valid(remote) else { throw SyncError.invalid }
            let remoteHash = fingerprint(try data(remote))
            let explicitResolution: Bool
            switch request {
            case .useLocal, .useRemote: explicitResolution = true
            default: explicitResolution = false
            }
            if !explicitResolution,
               ATHLTHHybridHealthProfilePolicy.hasUnknownConflict(remote,
                 current: session.onboardingProfile?.healthBasics ?? .empty,
                 sources: session.onboardingProfile?.resolvedHealthFieldSources ?? [:]) {
                hasConflict = true
                status = tr("An older local value has an unknown source. Review your profile before choosing.", "En eldre lokal verdi har ukjent kilde. Kontroller profilen før du velger.")
                return
            }
            let action: ATHLTHHealthProfileSyncDecision.Action
            switch request {
            case .useLocal: action = .upload
            case .useRemote: action = .download
            default: action = ATHLTHHealthProfileSyncDecision.choose(local: localHash, remote: remoteHash,
                acknowledged: current.acknowledged, localIsEmpty: !local.hasAnyValue)
            }
            switch action {
            case .conflict:
                hasConflict = true
                status = tr("Different profile values. Choose which copy to keep.", "Ulike profilverdier. Velg hvilken kopi du vil beholde.")
                return
            case .unchanged: current.acknowledged = localHash
            case .upload:
                guard owns(), session.checkpointTrainingContent() else { throw SyncError.invalid }
                let revision = try await change(.init(p_action: "write", p_expected_revision: row.revision,
                    p_consent_id: current.id, p_body_base64: localData.base64EncodedString()))
                guard owns(), revision > row.revision else { return }
                current.acknowledged = localHash
            case .download:
                guard owns() else { return }
                session.applyAccountHealthProfile(remote)
                guard session.checkpointTrainingContent() else { throw SyncError.invalid }
                current.acknowledged = remoteHash
            }
            setConsent(current, userID: id)
            hasConflict = false
            status = tr("Profile synchronized.", "Profilen er synkronisert.")
        } catch {
            guard owns() else { return }
            status = tr("Sync pending. Try again when connected.", "Synkronisering venter. Prøv igjen når du er tilkoblet.")
        }
    }

    private static func valid(_ basics: HealthProfileBasics) -> Bool {
        if let bpm = basics.maximumHeartRateBPM, !(100...240).contains(bpm) { return false }
        if let weight = basics.weightKilograms, !weight.isFinite || weight <= 0 { return false }
        if let height = basics.heightCentimeters, !height.isFinite || height <= 0 { return false }
        if let birth = basics.dateOfBirth, birth > Date() { return false }
        return true
    }
    private enum SyncError: Error { case invalid }
    private func change(_ args: Change) async throws -> Int64 {
        try await client.rpc("change_health_profile_state", params: args).execute().value
    }
    private func data(_ basics: HealthProfileBasics) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(basics)
    }
    private func fingerprint(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}
