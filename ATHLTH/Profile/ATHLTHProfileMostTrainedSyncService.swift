import CryptoKit
import Foundation
import Supabase

/// Only completed exercise/interval/route names and aggregate counts are
/// synchronized. Raw workout samples, GPS coordinates and HealthKit records
/// never enter this account-private profile preview.
@MainActor
enum ATHLTHProfileMostTrainedSyncService {
    typealias Item = ATHLTHProfileHighlights.TrainedItem

    private static let keyPrefix = "most-trained.v1."

    private struct Detail: Codable {
        let identity: String
        let kind: String
        let count: Int
        let lastCompleted: Date
    }

    private struct CloudRow: Codable {
        let user_id: UUID
        let record_key: String
        let display_value: String
        let supporting_detail: String

        @MainActor
        var item: Item? {
            guard record_key.hasPrefix(ATHLTHProfileMostTrainedSyncService.keyPrefix),
                  let data = supporting_detail.data(using: .utf8),
                  let detail = try? JSONDecoder().decode(Detail.self, from: data),
                  let kind = ATHLTHProfileHighlights.ActivityKind(rawValue: detail.kind),
                  kind != .all,
                  detail.count > 0, detail.count < 1_000_000,
                  !detail.identity.isEmpty,
                  !display_value.isEmpty
            else { return nil }
            return Item(id: detail.identity, title: display_value, kind: kind,
                        count: detail.count, lastCompleted: detail.lastCompleted)
        }
    }

    private static func key(for item: Item) -> String {
        let hash = SHA256.hash(data: Data(item.id.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return keyPrefix + hash
    }

    /// A device may have only some of the user's HealthKit history. Never
    /// replace a richer cloud snapshot with a smaller local session count.
    /// Totals are best-known per activity, not an unsafe sum of overlapping
    /// device histories.
    static func merged(local: [Item], remote: [Item]) -> [Item] {
        var byID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count ? lhs : rhs }
            return lhs.lastCompleted >= rhs.lastCompleted ? lhs : rhs
        })
        for item in local where item.count > 0 {
            if let previous = byID[item.id] {
                if item.count > previous.count ||
                    (item.count == previous.count &&
                     item.lastCompleted > previous.lastCompleted) {
                    byID[item.id] = item
                }
            } else {
                byID[item.id] = item
            }
        }
        return byID.values.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            if $0.lastCompleted != $1.lastCompleted {
                return $0.lastCompleted > $1.lastCompleted
            }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    /// Fetch the verified signed-in account before comparing the device's
    /// completed history. Empty local history is a read, never a deletion.
    static func synchronize(userID: UUID, local: [Item]) async -> [Item] {
        let client = SupabaseEnvironment.client
        // Offline account restoration may precede Keychain-backed Supabase
        // restoration on a newly installed iPad. Retry briefly while it
        // finishes rather than treating the account as having zero history.
        for _ in 0..<4 where client.auth.currentUser == nil {
            guard !Task.isCancelled else { return local }
            do { try await Task.sleep(for: .milliseconds(600)) }
            catch { return local }
        }
        guard client.auth.currentUser?.id == userID else { return local }
        do {
            let rows: [CloudRow] = try await client
                .from("athlth_profile_record_values")
                .select("user_id,record_key,display_value,supporting_detail")
                .eq("user_id", value: userID)
                .like("record_key", pattern: keyPrefix + "%")
                .limit(250)
                .execute().value

            guard !Task.isCancelled, client.auth.currentUser?.id == userID
            else { return local }

            let remote = rows.filter { $0.user_id == userID }.compactMap(\.item)
            let best = merged(local: local, remote: remote)

            let remoteByID = Dictionary(
                remote.map { ($0.id, $0) },
                uniquingKeysWith: { old, new in
                    new.count > old.count ? new : old
                }
            )
            // Home displays at most three, but keep a small account-backed
            // candidate set for each filter without saving full history.
            let localIDs = Set(local.map(\.id))
            let candidates = best.filter { item in
                guard localIDs.contains(item.id) else {
                    return false
                }
                guard let old = remoteByID[item.id] else { return true }
                return item.count > old.count ||
                    (item.count == old.count && item.lastCompleted > old.lastCompleted)
            }.prefix(120)

            var writes: [CloudRow] = []
            for item in candidates {
                let detail = Detail(identity: item.id, kind: item.kind.rawValue,
                                    count: item.count, lastCompleted: item.lastCompleted)
                guard let encoded = try? JSONEncoder().encode(detail),
                      let value = String(data: encoded, encoding: .utf8),
                      value.count <= 240 else { continue }
                writes.append(CloudRow(
                    user_id: userID, record_key: key(for: item),
                    display_value: String(item.title.prefix(120)),
                    supporting_detail: value
                ))
            }

            if !writes.isEmpty {
                guard !Task.isCancelled, client.auth.currentUser?.id == userID
                else { return local }
                try await client.from("athlth_profile_record_values")
                    .upsert(writes, onConflict: "user_id,record_key").execute()
            }
            return best
        } catch {
            // Offline-first: never replace the locally verified preview with
            // an empty card on a network error.
            return local
        }
    }
}


/// Profile visibility is separate from feed/content privacy. These switches
/// live in the same owner-only, account-synchronized record table.
enum ATHLTHProfileSharedSection: String, CaseIterable, Identifiable {
    case achievements, gear, competitions, trainingProfile, mostTrained, clubs, workouts, photos
    var id: String { rawValue }
    var title: String {
        switch self {
        case .achievements: return ATHLTHLocalization.choose(english: "Achievements", norwegian: "Utmerkelser")
        case .gear: return ATHLTHLocalization.choose(english: "My gear", norwegian: "Mitt utstyr")
        case .competitions: return ATHLTHLocalization.choose(english: "Competition statistics", norwegian: "Konkurransestatistikk")
        case .trainingProfile: return ATHLTHLocalization.choose(english: "Training profile", norwegian: "Treningsprofil")
        case .mostTrained: return ATHLTHLocalization.choose(english: "Most trained", norwegian: "Mest trent")
        case .clubs: return ATHLTHLocalization.choose(english: "My clubs", norwegian: "Mine klubber")
        case .workouts: return ATHLTHLocalization.choose(english: "Published workouts", norwegian: "Publiserte økter")
        case .photos: return ATHLTHLocalization.choose(english: "Published photos", norwegian: "Publiserte bilder")
        }
    }
}

struct ATHLTHSharedProfileProjection: Codable, Hashable, Sendable {
    var allowed: [String]
    var durations: [String: Double]
    var counts: [String: Int]
    var selection: [String]
    var records: [String: String]
    func permits(_ section: ATHLTHProfileSharedSection) -> Bool { allowed.contains(section.rawValue) }
    var shares: [ATHLTHDigitalTrainingProfile.ActivityShare] {
        let total = durations.values.filter { $0.isFinite && $0 > 0 }.reduce(0, +)
        guard total.isFinite, total > 0 else { return [] }
        return ATHLTHDigitalTrainingProfile.ActivityCategory.allCases.compactMap { category in
            guard let value = durations[category.rawValue], value.isFinite, value > 0 else { return nil }
            return .init(category: category, seconds: value, fraction: value / total)
        }
    }
    var topRows: [ATHLTHProfileTopRow] {
        ATHLTHDigitalTrainingProfile.ActivityCategory.allCases.compactMap { category -> ATHLTHProfileTopRow? in
            guard let count = counts[category.rawValue], count > 0 else { return nil }
            return .init(id: category.rawValue, title: category.title, count: count)
        }.sorted { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
    }
}

/// A lower count is not, by itself, proof of deletion (another device
/// may have partial HealthKit history). A verified deletion can correct
/// precisely the last summary written by this device, but never another
/// device's newer snapshot. State stays account-private and local.
struct ATHLTHProfileSummaryRevision: Codable, Equatable {
    struct Payload: Codable, Equatable {
        let counts: String
        let durations: String
        var total: Int? {
            guard let bytes = counts.data(using: .utf8),
                  let values = try? JSONDecoder().decode([String: Int].self, from: bytes),
                  values.values.allSatisfy({ $0 >= 0 && $0 <= 9_999_999 }) else { return nil }
            return values.values.reduce(0, +)
        }
    }

    var observed: Payload? = nil
    var published: Payload? = nil
    var publishedAt: Date?

    func mayPublish(_ next: Payload, replacing remote: Payload?, deletion: Date?) -> Bool {
        guard let proposed = next.total else { return false }
        guard let remote else { return proposed > 0 }
        guard let existing = remote.total, remote != next else { return false }
        if proposed < existing {
            guard published == remote, let publishedAt, let deletion else { return false }
            return deletion > publishedAt
        }
        // Unchanged device history must not undo another device's correction.
        if observed == next && published != remote { return false }
        if proposed == existing && published != remote && next.counts != remote.counts { return false }
        return true
    }
}

/// The last summary this app has seen on the account.
struct ATHLTHProfileSummaryConfirmation: Equatable {
    static let validity: TimeInterval = 10 * 60

    let owner: UUID
    let payload: ATHLTHProfileSummaryRevision.Payload
    let date: Date

    func covers(owner: UUID, payload: ATHLTHProfileSummaryRevision.Payload, now: Date) -> Bool {
        let age = now.timeIntervalSince(date)
        return self.owner == owner && self.payload == payload && age >= 0 && age < Self.validity
    }
}

@MainActor
enum ATHLTHSharedProfileService {
    private struct Row: Codable {
        let user_id: UUID
        let record_key: String
        let display_value: String
        var supporting_detail: String = ""
    }
    private static let prefix = "profile-share.v1."
    private static let summaryKey = "profile-summary.v1"
    private static let revisionKey = "profileSharedSummaryRevision.v1"
    private static let deletionKey = "profileSharedSummaryDeletion.v1"
    private static var confirmed: ATHLTHProfileSummaryConfirmation?

    static func noteLocalDeletion(owner: UUID) {
        AccountLocalStorage.write(Date.now, name: deletionKey, userID: owner)
    }
    static func hiddenSections(owner: UUID) async throws -> Set<String> {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == owner else { throw CancellationError() }
        let rows: [Row] = try await client.from("athlth_profile_record_values")
            .select("user_id,record_key,display_value,supporting_detail")
            .eq("user_id", value: owner).like("record_key", pattern: prefix + "%").execute().value
        guard client.auth.currentUser?.id == owner, !Task.isCancelled else { throw CancellationError() }
        return Set(rows.filter { $0.user_id == owner && $0.display_value == "hidden" }.map { String($0.record_key.dropFirst(prefix.count)) })
    }
    static func setVisible(_ visible: Bool, section: ATHLTHProfileSharedSection, owner: UUID) async throws {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == owner else { throw CancellationError() }
        try await client.from("athlth_profile_record_values")
            .upsert(Row(user_id: owner, record_key: prefix + section.rawValue,
                        display_value: visible ? "visible" : "hidden"), onConflict: "user_id,record_key").execute()
        guard client.auth.currentUser?.id == owner else { throw CancellationError() }
    }

    /// Only coarse category totals, never custom exercise/route names, timestamps,
    /// GPS, health/recovery scores or private workout information.
    static func syncSummary(owner: UUID, workouts: [WorkoutSummary], shares: [ATHLTHDigitalTrainingProfile.ActivityShare]) async {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == owner, !Task.isCancelled else { return }
        var seen = Set<UUID>()
        var counts: [String: Int] = [:]
        for workout in workouts where workout.duration.isFinite && workout.duration > 0 && seen.insert(workout.id).inserted {
            counts[ATHLTHDigitalTrainingProfile.ActivityCategory.classify(workout).rawValue, default: 0] += 1
        }
        let duration = Dictionary(uniqueKeysWithValues: shares.filter { $0.seconds.isFinite && $0.seconds > 0 }.map { ($0.category.rawValue, Int(min($0.seconds, Double(Int32.max)))) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let c = try? encoder.encode(counts), let d = try? encoder.encode(duration),
              let countsJSON = String(data: c, encoding: .utf8),
              let durationsJSON = String(data: d, encoding: .utf8),
              countsJSON.count <= 140, durationsJSON.count <= 240 else { return }
        // The account already has exactly these numbers. Opening the profile
        // again shortly after needs no new request.
        let current = ATHLTHProfileSummaryRevision.Payload(counts: countsJSON, durations: durationsJSON)
        if confirmed?.covers(owner: owner, payload: current, now: .now) == true { return }
        do {
            let old: [Row] = try await client.from("athlth_profile_record_values")
                .select("user_id,record_key,display_value,supporting_detail").eq("user_id", value: owner)
                .eq("record_key", value: summaryKey).execute().value
            guard client.auth.currentUser?.id == owner, !Task.isCancelled else { return }
            let next = ATHLTHProfileSummaryRevision.Payload(counts: countsJSON, durations: durationsJSON)
            let existing = old.first
            let remote = existing.map { ATHLTHProfileSummaryRevision.Payload(counts: $0.display_value, durations: $0.supporting_detail) }
            var revision = AccountLocalStorage.read(ATHLTHProfileSummaryRevision.self, name: revisionKey, userID: owner)
                ?? .init()
            let deletion = AccountLocalStorage.read(Date.self, name: deletionKey, userID: owner)
            if next == remote {
                revision.observed = next
                if revision.published != next {
                    revision.published = next
                    revision.publishedAt = .now
                }
                AccountLocalStorage.write(revision, name: revisionKey, userID: owner)
                confirmed = .init(owner: owner, payload: next, date: .now)
                return
            }
            guard revision.mayPublish(next, replacing: remote, deletion: deletion) else {
                revision.observed = next
                AccountLocalStorage.write(revision, name: revisionKey, userID: owner)
                return
            }
            let row = Row(user_id: owner, record_key: summaryKey, display_value: countsJSON, supporting_detail: durationsJSON)
            if let existing {
                // Compare both previous values atomically. A newer iPad
                // update wins if it arrived while this request was running.
                let updated: [Row] = try await client.from("athlth_profile_record_values")
                    .update(row).eq("user_id", value: owner).eq("record_key", value: summaryKey)
                    .eq("display_value", value: existing.display_value)
                    .eq("supporting_detail", value: existing.supporting_detail)
                    .select("user_id,record_key,display_value,supporting_detail").execute().value
                guard updated.contains(where: { $0.user_id == owner && $0.display_value == countsJSON && $0.supporting_detail == durationsJSON }) else { return }
            } else {
                // Inserting instead of upserting avoids overwriting a row
                // created by another device between the read and write.
                try await client.from("athlth_profile_record_values").insert(row).execute()
            }
            guard client.auth.currentUser?.id == owner, !Task.isCancelled else { return }
            revision.observed = next
            revision.published = next
            revision.publishedAt = .now
            AccountLocalStorage.write(revision, name: revisionKey, userID: owner)
            confirmed = .init(owner: owner, payload: next, date: .now)
        } catch { /* Offline: keep last verified account summary. */ }
    }
    static func read(target: UUID) async -> ATHLTHSharedProfileProjection? {
        let client = SupabaseEnvironment.client
        guard let owner = client.auth.currentUser?.id, !Task.isCancelled else { return nil }
        do {
            let result: ATHLTHSharedProfileProjection = try await client.rpc("athlth_read_profile_sections", params: ["target_user_id": target.uuidString]).execute().value
            guard client.auth.currentUser?.id == owner, !Task.isCancelled else { return nil }
            return result
        } catch { return nil }
    }
}
