import Foundation
import Supabase

/// Ready athletes, invitations, rosters and audiences for Train Together.
/// Workouts, requests and meetups stay in `TrainTogetherMarketplaceStore`.
@MainActor
final class TrainTogetherSocialHubStore: ObservableObject {
    @Published private(set) var readyAthletes: [TrainTogetherReadyAthlete] = []
    @Published private(set) var myReady: TrainTogetherReadyStatus?
    @Published private(set) var invites: [TrainTogetherInvite] = []
    @Published private(set) var rosters: [UUID: TrainTogetherRoster] = [:]
    @Published private(set) var clubs: [TrainTogetherClubReference] = []
    @Published private(set) var adultConfirmed = false
    @Published private(set) var maybePostIDs: Set<UUID> = []
    @Published private(set) var isWorking = false
    @Published private(set) var waitlistPostIDs: Set<UUID> = []
    @Published private(set) var waitlistCounts: [UUID: Int] = [:]
    @Published private(set) var habits: [TrainTogetherHabit] = []
    @Published private(set) var myHabit: TrainTogetherMyHabit?
    @Published private(set) var partners: [TrainTogetherPartner] = []
    @Published var errorMessage: String?
    /// The server hides a declined invitation from its sender, so remember
    /// what was sent from this screen.
    @Published private var sentHere: Set<String> = []

    private let client = SupabaseEnvironment.client

    private var userID: UUID? { client.auth.currentUser?.id }

    func refresh() async {
        guard let owner = userID else { return }
        async let ready: Void = loadReady(owner: owner)
        async let invitations: Void = loadInvites(owner: owner)
        async let memberships: Void = loadClubs(owner: owner)
        async let confirmation: Void = loadAdultConfirmation(owner: owner)
        async let interest: Void = loadInterest(owner: owner)
        async let waiting: Void = loadWaitlist(owner: owner)
        async let routines: Void = loadHabits(owner: owner)
        async let companions: Void = loadPartners(owner: owner)
        _ = await (ready, invitations, memberships, confirmation, interest, waiting, routines, companions)
    }

    func loadRosters(for postIDs: [UUID]) async {
        guard let owner = userID, !postIDs.isEmpty else { return }
        do {
            let rows: [TrainTogetherRoster] = try await client
                .rpc("train_together_roster", params: TrainTogetherRosterParams(postIDs: Array(postIDs.prefix(200))))
                .execute()
                .value
            guard userID == owner else { return }
            var updated = rosters
            for row in rows { updated[row.postID] = row }
            if updated != rosters { rosters = updated }
        } catch {
            // The list works without rosters; keep the last known values.
        }
    }

    private func loadReady(owner: UUID) async {
        do {
            let others: [TrainTogetherReadyAthlete] = try await client
                .rpc("list_train_together_ready")
                .execute()
                .value
            let mine: [TrainTogetherReadyStatus] = try await client
                .from("train_together_ready")
                .select()
                .eq("user_id", value: owner)
                .limit(1)
                .execute()
                .value
            guard userID == owner else { return }
            if readyAthletes != others { readyAthletes = others }
            let current = mine.first.flatMap { $0.endsAt > Date() ? $0 : nil }
            if myReady != current { myReady = current }
        } catch {
            report(error)
        }
    }

    private func loadInvites(owner: UUID) async {
        do {
            let rows: [TrainTogetherInvite] = try await client
                .from("train_together_invites")
                .select()
                .order("created_at", ascending: false)
                .limit(100)
                .execute()
                .value
            guard userID == owner else { return }
            if invites != rows { invites = rows }
        } catch {
            report(error)
        }
    }

    private struct Membership: Decodable {
        let groupID: UUID
        enum CodingKeys: String, CodingKey { case groupID = "group_id" }
    }

    private func loadClubs(owner: UUID) async {
        do {
            let memberships: [Membership] = try await client
                .from("community_group_members")
                .select("group_id")
                .eq("user_id", value: owner)
                .limit(50)
                .execute()
                .value
            var rows: [TrainTogetherClubReference] = []
            if !memberships.isEmpty {
                rows = try await client
                    .from("community_groups")
                    .select("id,name")
                    .in("id", values: memberships.map { $0.groupID.uuidString })
                    .order("name", ascending: true)
                    .execute()
                    .value
            }
            guard userID == owner else { return }
            if clubs != rows { clubs = rows }
        } catch {
            // Without clubs the club audience is simply not offered.
        }
    }

    private struct AdultRow: Codable {
        let userID: UUID
        enum CodingKeys: String, CodingKey { case userID = "user_id" }
    }

    private func loadAdultConfirmation(owner: UUID) async {
        do {
            let rows: [AdultRow] = try await client
                .from("train_together_adult_confirmations")
                .select("user_id")
                .eq("user_id", value: owner)
                .limit(1)
                .execute()
                .value
            guard userID == owner else { return }
            adultConfirmed = !rows.isEmpty
        } catch {
            // Ask again rather than assuming a confirmation.
        }
    }

    func confirmAdult() async {
        guard let owner = userID else { return }
        adultConfirmed = true
        do {
            try await client
                .from("train_together_adult_confirmations")
                .upsert(AdultRow(userID: owner))
                .execute()
        } catch {
            report(error)
        }
    }

    private struct InterestRow: Decodable {
        let postID: UUID
        enum CodingKeys: String, CodingKey { case postID = "post_id" }
    }

    private func loadInterest(owner: UUID) async {
        do {
            let rows: [InterestRow] = try await client
                .from("train_together_interest")
                .select("post_id")
                .eq("user_id", value: owner)
                .limit(200)
                .execute()
                .value
            guard userID == owner else { return }
            maybePostIDs = Set(rows.map(\.postID))
        } catch {
            // Optional decoration only.
        }
    }

    // MARK: - Waitlist, usual training times and partners

    private func loadWaitlist(owner: UUID) async {
        do {
            let rows: [InterestRow] = try await client
                .from("train_together_waitlist")
                .select("post_id")
                .eq("user_id", value: owner)
                .limit(200)
                .execute()
                .value
            guard userID == owner else { return }
            waitlistPostIDs = Set(rows.map(\.postID))
        } catch {
            // Keep the last known values.
        }
    }

    func loadWaitlistCount(postID: UUID) async {
        do {
            let rows: [TrainTogetherWaitlistCount] = try await client
                .rpc("train_together_waitlist_counts", params: TrainTogetherRosterParams(postIDs: [postID]))
                .execute()
                .value
            waitlistCounts[postID] = rows.first?.waiting ?? 0
        } catch {
            // Optional decoration only.
        }
    }

    func setWaitlist(postID: UUID, waiting: Bool) async -> Bool {
        await perform {
            try await self.client
                .rpc("set_train_together_waitlist",
                     params: TrainTogetherWaitlistParams(postID: postID, waiting: waiting))
                .execute()
            if waiting {
                self.waitlistPostIDs.insert(postID)
            } else {
                self.waitlistPostIDs.remove(postID)
            }
            await self.loadWaitlistCount(postID: postID)
        }
    }

    private func loadHabits(owner: UUID) async {
        do {
            let mine: [TrainTogetherMyHabit] = try await client
                .from("train_together_habits")
                .select("user_id,sports,days,dayparts,area,audience")
                .eq("user_id", value: owner)
                .limit(1)
                .execute()
                .value
            let others: [TrainTogetherHabit] = try await client
                .rpc("list_train_together_habits")
                .execute()
                .value
            guard userID == owner else { return }
            myHabit = mine.first
            habits = others
        } catch {
            // Keep the last known values.
        }
    }

    func saveHabit(_ habit: TrainTogetherMyHabit) async -> Bool {
        await perform {
            try await self.client
                .from("train_together_habits")
                .upsert(habit)
                .execute()
            self.myHabit = habit
        }
    }

    func clearHabit() async -> Bool {
        guard let owner = userID else { return false }
        return await perform {
            try await self.client
                .from("train_together_habits")
                .delete()
                .eq("user_id", value: owner)
                .execute()
            self.myHabit = nil
        }
    }

    private func loadPartners(owner: UUID) async {
        do {
            let rows: [TrainTogetherPartner] = try await client
                .rpc("list_train_together_partners")
                .execute()
                .value
            guard userID == owner else { return }
            partners = rows
        } catch {
            // Keep the last known values.
        }
    }

    // MARK: - Ready

    func saveReady(_ status: TrainTogetherReadyStatus) async -> Bool {
        await perform {
            try await self.client
                .from("train_together_ready")
                .upsert(status)
                .execute()
            self.myReady = status
        }
    }

    func clearReady() async -> Bool {
        guard let owner = userID else { return false }
        return await perform {
            try await self.client
                .from("train_together_ready")
                .delete()
                .eq("user_id", value: owner)
                .execute()
            self.myReady = nil
        }
    }

    // MARK: - Invitations

    func pendingInvites(for recipient: UUID) -> [TrainTogetherInvite] {
        invites.filter { $0.recipientID == recipient && $0.state == "pending" }
    }

    func hasSentInvite(postID: UUID, recipient: UUID) -> Bool {
        sentHere.contains(sentKey(postID, recipient)) ||
            invites.contains { $0.postID == postID && $0.recipientID == recipient && $0.state != "withdrawn" }
    }

    private func sentKey(_ postID: UUID, _ recipient: UUID) -> String {
        postID.uuidString + recipient.uuidString
    }

    func sendInvite(postID: UUID, recipientID: UUID, message: String?) async -> Bool {
        await perform {
            try await self.client
                .rpc("send_train_together_invite", params: TrainTogetherInviteParams(
                    postID: postID, recipientID: recipientID, message: message
                ))
                .execute()
            self.sentHere.insert(self.sentKey(postID, recipientID))
            if let owner = self.userID { await self.loadInvites(owner: owner) }
        }
    }

    func respondInvite(_ inviteID: UUID, accept: Bool) async -> Bool {
        await perform {
            try await self.client
                .rpc("respond_train_together_invite", params: TrainTogetherInviteResponseParams(
                    inviteID: inviteID, action: accept ? "accept" : "decline"
                ))
                .execute()
            if let owner = self.userID { await self.loadInvites(owner: owner) }
        }
    }

    // MARK: - Participation

    func leave(postID: UUID) async -> Bool {
        await perform {
            try await self.client
                .rpc("leave_train_together", params: TrainTogetherPostParams(postID: postID))
                .execute()
        }
    }

    func setMaybe(postID: UUID, maybe: Bool) async -> Bool {
        await perform {
            try await self.client
                .rpc("set_train_together_maybe", params: TrainTogetherMaybeParams(postID: postID, maybe: maybe))
                .execute()
            if maybe {
                self.maybePostIDs.insert(postID)
            } else {
                self.maybePostIDs.remove(postID)
            }
            await self.loadRosters(for: [postID])
        }
    }

    func setPaceGroup(postID: UUID, group: String?) async -> Bool {
        await perform {
            try await self.client
                .rpc("set_train_together_pace_group", params: TrainTogetherPaceParams(postID: postID, group: group))
                .execute()
            await self.loadRosters(for: [postID])
        }
    }

    func stopRepeating(postID: UUID) async -> Bool {
        await perform {
            try await self.client
                .from("train_together_posts")
                .update(["repeat_weekly": false])
                .eq("id", value: postID)
                .execute()
        }
    }

    // MARK: - Helpers

    private func perform(_ work: @MainActor () async throws -> Void) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        errorMessage = nil
        do {
            try await work()
            return true
        } catch {
            report(error)
            return false
        }
    }

    private func report(_ error: Error) {
        guard !Task.isCancelled, !TrainTogetherMarketplaceErrorPolicy.isCancellation(error) else { return }
        errorMessage = error.localizedDescription
    }
}

struct TrainTogetherInviteParams: Encodable {
    let postID: UUID
    let recipientID: UUID
    let message: String?

    enum CodingKeys: String, CodingKey {
        case postID = "p_post_id"
        case recipientID = "p_recipient_id"
        case message = "p_message"
    }
}

private struct TrainTogetherInviteResponseParams: Encodable {
    let inviteID: UUID
    let action: String

    enum CodingKeys: String, CodingKey {
        case inviteID = "p_invite_id"
        case action = "p_action"
    }
}

private struct TrainTogetherPostParams: Encodable {
    let postID: UUID

    enum CodingKeys: String, CodingKey {
        case postID = "p_post_id"
    }
}

private struct TrainTogetherMaybeParams: Encodable {
    let postID: UUID
    let maybe: Bool

    enum CodingKeys: String, CodingKey {
        case postID = "p_post_id"
        case maybe = "p_maybe"
    }
}

private struct TrainTogetherPaceParams: Encodable {
    let postID: UUID
    let group: String?

    enum CodingKeys: String, CodingKey {
        case postID = "p_post_id"
        case group = "p_group"
    }

    // PostgREST needs both arguments, also when the group is cleared.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(postID, forKey: .postID)
        try container.encode(group, forKey: .group)
    }
}

private struct TrainTogetherRosterParams: Encodable {
    let postIDs: [UUID]

    enum CodingKeys: String, CodingKey {
        case postIDs = "p_post_ids"
    }
}

private struct TrainTogetherWaitlistParams: Encodable {
    let postID: UUID
    let waiting: Bool

    enum CodingKeys: String, CodingKey {
        case postID = "p_post_id"
        case waiting = "p_waiting"
    }
}
