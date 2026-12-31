import Foundation
import Supabase
import SwiftUI

/// Data that only the club page needs: cheers, records and the most active
/// member of each month.
@MainActor
final class ATHLTHClubHubModel: ObservableObject {
    struct Record: Decodable, Equatable, Identifiable {
        let recordKey: String
        let userID: UUID
        let value: Double
        let completedAt: Date
        var id: String { recordKey }

        enum CodingKeys: String, CodingKey {
            case recordKey = "record_key"
            case userID = "user_id"
            case value
            case completedAt = "completed_at"
        }
    }

    struct Month: Decodable, Equatable, Identifiable {
        let monthStart: String
        let userID: UUID
        let workoutCount: Int
        var id: String { monthStart }

        enum CodingKeys: String, CodingKey {
            case monthStart = "month_start"
            case userID = "user_id"
            case workoutCount = "workout_count"
        }
    }

    private struct Cheer: Codable {
        let activityID: UUID
        let userID: UUID
        let groupID: UUID

        enum CodingKeys: String, CodingKey {
            case activityID = "activity_id"
            case userID = "user_id"
            case groupID = "group_id"
        }
    }

    private struct Sharing: Decodable {
        let sharesRecords: Bool
        enum CodingKeys: String, CodingKey { case sharesRecords = "shares_records" }
    }

    private struct GroupParams: Encodable { let p_group_id: UUID }
    private struct SharingParams: Encodable { let p_group_id: UUID; let p_share: Bool }

    @Published private(set) var cheers: [UUID: Set<UUID>] = [:]
    @Published private(set) var records: [Record] = []
    @Published private(set) var months: [Month] = []
    @Published private(set) var sharesRecords = false
    @Published private(set) var competitions: [ATHLTHTournamentRemote] = []

    private var client: SupabaseClient { SupabaseEnvironment.client }

    /// Keeps what is shown when the request fails.
    func loadCompetitions(groupID: UUID) async {
        guard let rows = try? await ATHLTHTournamentCloudService().clubTournaments(groupID) else { return }
        competitions = rows
    }

    func load(groupID: UUID, userID: UUID) async {
        async let cheerRows: [Cheer] = client
            .from("community_group_activity_cheers")
            .select("activity_id,user_id,group_id")
            .eq("group_id", value: groupID)
            .limit(1_000)
            .execute().value
        async let recordRows: [Record] = client
            .rpc("get_community_group_records", params: GroupParams(p_group_id: groupID))
            .execute().value
        async let monthRows: [Month] = client
            .rpc("get_community_group_monthly_top", params: GroupParams(p_group_id: groupID))
            .execute().value
        async let sharingRows: [Sharing] = client
            .from("community_group_members")
            .select("shares_records")
            .eq("group_id", value: groupID)
            .eq("user_id", value: userID)
            .limit(1)
            .execute().value

        // Each part is optional: one failing request must not empty the others.
        let loadedCheers = try? await cheerRows
        let loadedRecords = try? await recordRows
        let loadedMonths = try? await monthRows
        let loadedSharing = try? await sharingRows
        if let loadedCheers {
            var byActivity: [UUID: Set<UUID>] = [:]
            for cheer in loadedCheers {
                byActivity[cheer.activityID, default: []].insert(cheer.userID)
            }
            if cheers != byActivity { cheers = byActivity }
        }
        if let loadedRecords, records != loadedRecords { records = loadedRecords }
        if let loadedMonths, months != loadedMonths { months = loadedMonths }
        if let loadedSharing {
            let shares = loadedSharing.first?.sharesRecords ?? false
            if sharesRecords != shares { sharesRecords = shares }
        }
    }

    func toggleCheer(activityID: UUID, groupID: UUID, userID: UUID) async {
        let had = cheers[activityID]?.contains(userID) ?? false
        if had {
            cheers[activityID]?.remove(userID)
        } else {
            cheers[activityID, default: []].insert(userID)
        }
        do {
            if had {
                try await client.from("community_group_activity_cheers").delete()
                    .eq("activity_id", value: activityID)
                    .eq("user_id", value: userID)
                    .execute()
            } else {
                try await client.from("community_group_activity_cheers")
                    .insert(Cheer(activityID: activityID, userID: userID, groupID: groupID))
                    .execute()
            }
        } catch {
            // Put the button back the way the server still has it.
            if had {
                cheers[activityID, default: []].insert(userID)
            } else {
                cheers[activityID]?.remove(userID)
            }
        }
    }

    /// Sign up for, or withdraw from, a group session.
    func setAttendance(eventID: UUID, going: Bool) async {
        let params = CommunityGroupEventRSVPParams(
            eventID: eventID,
            status: going ? ATHLTHCommunityRSVPDecision.going.rawValue
                          : ATHLTHCommunityRSVPDecision.notGoing.rawValue
        )
        _ = try? await client.rpc("set_community_group_event_rsvp", params: params).execute()
    }

    func setRecordSharing(_ share: Bool, groupID: UUID, userID: UUID) async -> Bool {
        do {
            try await client
                .rpc("set_community_group_record_sharing", params: SharingParams(p_group_id: groupID, p_share: share))
                .execute()
            sharesRecords = share
            await load(groupID: groupID, userID: userID)
            return true
        } catch {
            return false
        }
    }
}
