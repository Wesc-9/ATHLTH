import Foundation
import Supabase

// Arena multiplayer uses separate tables from existing single Challenges,
// Club Challenges and the editorial Weekly Challenge. The database owns
// privacy checks, atomic invitations and approval permissions.
/// Club Arena seasons are separate from editorial Weekly Challenges.
/// Member points are already awarded through participant-approved series.
struct ATHLTHArenaClubSeason: Decodable, Identifiable {
    let id: UUID
    let clubID: UUID
    let title: String
    let startsOn: String
    let endsOn: String
    /// A deleted creator is anonymized server-side; season results remain.
    let createdBy: UUID?

    enum CodingKeys: String, CodingKey {
        case id, title
        case clubID = "club_id"
        case startsOn = "starts_on"
        case endsOn = "ends_on"
        case createdBy = "created_by"
    }
}

struct ATHLTHArenaSeasonStandingsRow: Decodable, Identifiable {
    let userID: UUID
    let points: Double
    let competitions: Int64
    var id: UUID { userID }
    enum CodingKeys: String, CodingKey {
        case points, competitions
        case userID = "user_id"
    }
}

/// Server-only aggregate: never reveals inaccessible competitions or GPS data.
struct ATHLTHArenaSeasonCloseout: Decodable {
    let linkedCompetitions: Int
    let incompleteCompetitions: Int
    let unresolvedCompetitions: Int

    enum CodingKeys: String, CodingKey {
        case linkedCompetitions = "linked_competitions"
        case incompleteCompetitions = "incomplete_competitions"
        case unresolvedCompetitions = "unresolved_competitions"
    }
}

struct ATHLTHArenaSeasonSeriesLink: Decodable, Identifiable {
    let seasonID: UUID
    let seriesID: UUID
    var id: UUID { seriesID }
    enum CodingKeys: String, CodingKey {
        case seasonID = "season_id"
        case seriesID = "series_id"
    }
}

private struct ATHLTHArenaCreateSeasonParams: Encodable {
    let clubID: UUID
    let title: String
    let startsOn: String
    let endsOn: String
    enum CodingKeys: String, CodingKey {
        case clubID = "p_club"
        case title = "p_title"
        case startsOn = "p_starts_on"
        case endsOn = "p_ends_on"
    }
}

private struct ATHLTHArenaAttachSeasonParams: Encodable {
    let seasonID: UUID
    let seriesID: UUID
    enum CodingKeys: String, CodingKey {
        case seasonID = "p_season"
        case seriesID = "p_series"
    }
}

private struct ATHLTHArenaSeasonIDParams: Encodable {
    let seasonID: UUID
    enum CodingKeys: String, CodingKey {
        case seasonID = "p_season"
    }
}

struct ATHLTHArenaRemoteSeries: Decodable, Identifiable {
    let id: UUID
    let ownerID: UUID?
    let clubID: UUID?
    let title: String
    let scope: ATHLTHArenaScope
    let scoring: ATHLTHArenaScoring
    let durationDays: Int
    let status: String
    let startsAt: Date?
    let endsAt: Date?
    let completedAt: Date?
    let completionReason: String?

    enum CodingKeys: String, CodingKey {
        case id, title, scope, scoring, status
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case completedAt = "completed_at"
        case completionReason = "completion_reason"
        case ownerID = "owner_id"
        case clubID = "club_id"
        case durationDays = "duration_days"
    }
}

struct ATHLTHArenaRemoteMember: Decodable, Identifiable {
    let slotID: UUID
    let seriesID: UUID
    let userID: UUID?
    let response: String
    let points: Double
    let createdAt: Date

    var id: UUID { slotID }
    var isDeleted: Bool { userID == nil || response == "deleted" }

    enum CodingKeys: String, CodingKey {
        case response, points
        case createdAt = "created_at"
        case slotID = "slot_id"
        case seriesID = "series_id"
        case userID = "user_id"
    }
}

/// A roster overlay only: the official source of points remains the
/// accepted, server-settled Arena series member score.
struct ATHLTHArenaTeamAssignment: Decodable, Identifiable {
    let slotID: UUID
    let seriesID: UUID
    let teamIndex: Int
    var id: UUID { slotID }

    enum CodingKeys: String, CodingKey {
        case slotID = "slot_id"
        case seriesID = "series_id"
        case teamIndex = "team_index"
    }
}

private struct ATHLTHArenaTeamLineupParams: Encodable {
    let seriesID: UUID
    let firstTeamSlots: [UUID]
    let secondTeamSlots: [UUID]

    enum CodingKeys: String, CodingKey {
        case seriesID = "p_series_id"
        case firstTeamSlots = "p_first_team_slots"
        case secondTeamSlots = "p_second_team_slots"
    }
}

/// A server-frozen planning order for a same-route team relay.
/// Does not independently record a handoff or award any points.
struct ATHLTHArenaRelayLeg: Decodable, Identifiable {
    let slotID: UUID
    let seriesID: UUID
    let teamIndex: Int
    let legOrder: Int
    let routeRoundID: UUID
    var id: UUID { slotID }

    enum CodingKeys: String, CodingKey {
        case slotID = "slot_id"
        case seriesID = "series_id"
        case teamIndex = "team_index"
        case legOrder = "leg_order"
        case routeRoundID = "route_round_id"
    }
}

/// One voluntarily reported elapsed time for the assigned relay leg.
/// This is neither GPS evidence nor an independently verified result.
struct ATHLTHArenaRelayLegReport: Decodable, Identifiable {
    let slotID: UUID
    let seriesID: UUID
    let elapsedSeconds: Double
    let submittedAt: Date
    var id: UUID { slotID }

    enum CodingKeys: String, CodingKey {
        case slotID = "slot_id"
        case seriesID = "series_id"
        case elapsedSeconds = "elapsed_seconds"
        case submittedAt = "submitted_at"
    }
}

/// Immutable server-recorded changes to self-reported relay times.
/// History starts at migration activation; it is not GPS verification.
struct ATHLTHArenaRelayLegHistory: Decodable, Identifiable {
    let id: UUID
    let seriesID: UUID
    let slotID: UUID
    let action: String
    let previousSeconds: Double?
    let currentSeconds: Double?
    let changedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, action
        case seriesID = "series_id"
        case slotID = "slot_id"
        case previousSeconds = "previous_seconds"
        case currentSeconds = "current_seconds"
        case changedAt = "changed_at"
    }
}

/// A provisional comparison only; never a verified race or awarded
/// team score. The participants must still review the source reports.
struct ATHLTHArenaRelayComparison: Equatable {
    let firstTeamSeconds: Double
    let secondTeamSeconds: Double
    let leadingTeam: Int?
    let marginSeconds: Double
}

struct ATHLTHArenaRelayTeamProgress: Equatable {
    let team: Int
    let completedLegs: Int
    let totalLegs: Int
    /// Only present when every stage has a single valid reported time.
    let completeTotalSeconds: Double?
}

/// Pure, defensive display calculations only; never decides official scores.
enum ATHLTHArenaRelayProgress {
    static func team(
        _ team: Int,
        legs: [ATHLTHArenaRelayLeg],
        reports: [ATHLTHArenaRelayLegReport]
    ) -> ATHLTHArenaRelayTeamProgress? {
        guard team == 1 || team == 2 else { return nil }
        let stages = legs.filter { $0.teamIndex == team }
        guard stages.count >= 2,
              Set(stages.map(\.slotID)).count == stages.count,
              Set(stages.map(\.legOrder)) == Set(1...stages.count),
              Set(stages.map(\.seriesID)).count == 1,
              Set(stages.map(\.routeRoundID)).count == 1
        else { return nil }

        let bySlot = Dictionary(grouping: reports, by: \.slotID)
        let validTimes = stages.compactMap { leg -> Double? in
            guard let matches = bySlot[leg.slotID],
                  matches.count == 1,
                  let report = matches.first,
                  report.seriesID == leg.seriesID,
                  report.elapsedSeconds.isFinite,
                  (10...86_400).contains(report.elapsedSeconds)
            else { return nil }
            return report.elapsedSeconds
        }

        return ATHLTHArenaRelayTeamProgress(
            team: team,
            completedLegs: validTimes.count,
            totalLegs: stages.count,
            completeTotalSeconds: validTimes.count == stages.count
                ? validTimes.reduce(0,+) : nil
        )
    }

    /// One safe reported time for a frozen leg. Duplicate, foreign-series
    /// and impossible values are hidden instead of displayed as valid times.
    static func reportedTime(
        for leg: ATHLTHArenaRelayLeg,
        reports: [ATHLTHArenaRelayLegReport]
    ) -> Double? {
        let matches = reports.filter { $0.slotID == leg.slotID }
        guard matches.count == 1,
              let record = matches.first,
              record.seriesID == leg.seriesID,
              record.elapsedSeconds.isFinite,
              (10...86_400).contains(record.elapsedSeconds)
        else { return nil }
        return record.elapsedSeconds
    }

    /// Reported team times may be compared only for equal, complete teams
    /// racing the exact same frozen route in one competition. This is a
    /// read-only suggestion and deliberately never allocates Arena points.
    static func provisionalComparison(
        legs: [ATHLTHArenaRelayLeg],
        reports: [ATHLTHArenaRelayLegReport]
    ) -> ATHLTHArenaRelayComparison? {
        guard let first = team(1, legs: legs, reports: reports),
              let second = team(2, legs: legs, reports: reports),
              first.totalLegs == second.totalLegs,
              first.totalLegs >= 2,
              legs.count == first.totalLegs + second.totalLegs,
              Set(legs.map(\.slotID)).count == legs.count,
              Set(legs.map(\.seriesID)).count == 1,
              Set(legs.map(\.routeRoundID)).count == 1,
              let one = first.completeTotalSeconds,
              let two = second.completeTotalSeconds,
              one.isFinite, two.isFinite,
              one > 0, two > 0
        else { return nil }
        let gap = abs(one - two)
        return ATHLTHArenaRelayComparison(
            firstTeamSeconds: one,
            secondTeamSeconds: two,
            leadingTeam: gap < 0.5 ? nil : (one < two ? 1 : 2),
            marginSeconds: gap
        )
    }

    /// Returns the earliest leg without one valid, same-series report.
    /// This means "not reported", not that the runner is currently racing:
    /// there is no electronic baton exchange or verified start order yet.
    static func nextUnreportedLeg(
        for team: Int,
        legs: [ATHLTHArenaRelayLeg],
        reports: [ATHLTHArenaRelayLegReport]
    ) -> ATHLTHArenaRelayLeg? {
        guard let progress = self.team(team, legs: legs, reports: reports),
              progress.completeTotalSeconds == nil else { return nil }
        let ordered = legs.filter { $0.teamIndex == team }
            .sorted { $0.legOrder < $1.legOrder }
        for leg in ordered {
            let matching = reports.filter { $0.slotID == leg.slotID }
            guard matching.count == 1,
                  matching[0].seriesID == leg.seriesID,
                  matching[0].elapsedSeconds.isFinite,
                  (10...86_400).contains(matching[0].elapsedSeconds)
            else { return leg }
        }
        return nil
    }
}

private struct ATHLTHArenaNextRelayRunnerParams: Encodable {
    let seriesID: UUID
    let fromSlotID: UUID

    enum CodingKeys: String, CodingKey {
        case seriesID = "p_series_id"
        case fromSlotID = "p_from_slot_id"
    }
}

private struct ATHLTHArenaReportRelayLegParams: Encodable {
    let seriesID: UUID
    let slotID: UUID
    let elapsedSeconds: Double?

    enum CodingKeys: String, CodingKey {
        case seriesID = "p_series_id"
        case slotID = "p_slot_id"
        case elapsedSeconds = "p_elapsed_seconds"
    }
}

private struct ATHLTHArenaRelayLineupParams: Encodable {
    let seriesID: UUID
    let routeRoundID: UUID?
    let firstTeamSlots: [UUID]
    let secondTeamSlots: [UUID]

    enum CodingKeys: String, CodingKey {
        case seriesID = "p_series_id"
        case routeRoundID = "p_route_round_id"
        case firstTeamSlots = "p_first_team_slots"
        case secondTeamSlots = "p_second_team_slots"
    }
}

struct ATHLTHArenaRemoteProposal: Decodable, Identifiable {
    let id: UUID
    let seriesID: UUID
    let proposedBy: UUID?
    let template: ATHLTHArenaRoundTemplate
    let title: String
    let rules: String
    let position: Int
    let targetDistanceMeters: Double?
    let routeSnapshot: ChallengeRouteSnapshot?

    enum CodingKeys: String, CodingKey {
        case id, template, title, rules, position
        case targetDistanceMeters = "target_distance_meters"
        case routeSnapshot = "route_snapshot"
        case seriesID = "series_id"
        case proposedBy = "proposed_by"
    }
}

struct ATHLTHArenaRemoteApproval: Decodable {
    let roundID: UUID
    let userID: UUID

    enum CodingKeys: String, CodingKey {
        case roundID = "round_id"
        case userID = "user_id"
    }
}

struct ATHLTHArenaRemoteMessage: Decodable, Identifiable {
    let id: UUID
    let seriesID: UUID
    let senderID: UUID?
    let body: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, body
        case seriesID = "series_id"
        case senderID = "sender_id"
        case createdAt = "created_at"
    }
}

struct ATHLTHArenaReplacement: Decodable, Identifiable {
    let id: UUID
    let seriesID: UUID
    let slotID: UUID
    let nomineeID: UUID?
    let status: String
    enum CodingKeys: String, CodingKey {
        case id, status
        case seriesID = "series_id"
        case slotID = "slot_id"
        case nomineeID = "nominee_id"
    }
}

struct ATHLTHArenaReplacementVote: Decodable {
    let proposalID: UUID
    let voterID: UUID
    let accepted: Bool
    enum CodingKeys: String, CodingKey {
        case accepted
        case proposalID = "proposal_id"
        case voterID = "voter_id"
    }
}

struct ATHLTHArenaRoundResult: Decodable, Identifiable {
    let id: UUID
    let seriesID: UUID
    let roundID: UUID
    let proposedBy: UUID?
    let rankedSlots: [UUID]
    let evidenceNote: String
    let status: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, status
        case seriesID = "series_id"
        case roundID = "round_id"
        case proposedBy = "proposed_by"
        case rankedSlots = "ranked_slots"
        case evidenceNote = "evidence_note"
        case createdAt = "created_at"
    }
}

struct ATHLTHArenaRoundResultVote: Decodable {
    let resultID: UUID
    let userID: UUID
    let accepted: Bool
    enum CodingKeys: String, CodingKey {
        case accepted
        case resultID = "result_id"
        case userID = "user_id"
    }
}

struct ATHLTHArenaRoundPoints: Decodable {
    let roundID: UUID
    let slotID: UUID
    let points: Double
    enum CodingKeys: String, CodingKey {
        case points
        case roundID = "round_id"
        case slotID = "slot_id"
    }
}

private struct ATHLTHArenaInvitationChangeParams: Encodable {
    let seriesID: UUID
    let oldUserID: UUID
    let replacementUserID: UUID?
    enum CodingKeys: String, CodingKey {
        case seriesID = "p_series"
        case oldUserID = "p_old_user"
        case replacementUserID = "p_replacement"
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(seriesID, forKey: .seriesID)
        try values.encode(oldUserID, forKey: .oldUserID)
        if let replacementUserID {
            try values.encode(replacementUserID, forKey: .replacementUserID)
        } else {
            try values.encodeNil(forKey: .replacementUserID)
        }
    }
}

struct ATHLTHArenaInvitationReceipt: Decodable {
    let slotID: UUID
    let response: String

    enum CodingKeys: String, CodingKey {
        case slotID = "slot_id"
        case response
    }

    static func confirms(_ receipts: [Self], expected: String) -> Bool {
        receipts.count == 1 && receipts[0].response == expected
    }
}

private struct ATHLTHArenaStartParams: Encodable {
    let series: UUID
    enum CodingKeys: String, CodingKey { case series = "p_series" }
}

private struct ATHLTHArenaOutcomeParams: Encodable {
    let round: UUID
    let slots: [UUID]
    let evidence: String
    enum CodingKeys: String, CodingKey {
        case round = "p_round"
        case slots = "p_slots"
        case evidence = "p_evidence"
    }
}

private struct ATHLTHArenaOutcomeVoteParams: Encodable {
    let result: UUID
    let accept: Bool
    enum CodingKeys: String, CodingKey {
        case result = "p_result"
        case accept = "p_accept"
    }
}

struct ATHLTHArenaWorkoutEvidence: Decodable, Identifiable {
    let id: UUID
    let seriesID: UUID
    let roundID: UUID
    let slotID: UUID
    let userID: UUID
    let sourceWorkoutID: UUID
    let source: String
    let activityType: String
    let startedAt: Date
    let endedAt: Date
    let metricType: String
    let metricValue: Double
    let reportedDistanceMeters: Double?
    let reportedRouteMatchPercent: Double?
    let verificationLevel: String

    enum CodingKeys: String, CodingKey {
        case id, source
        case reportedDistanceMeters = "reported_distance_meters"
        case reportedRouteMatchPercent = "reported_route_match_percent"
        case verificationLevel = "verification_level"
        case seriesID = "series_id"
        case roundID = "round_id"
        case slotID = "slot_id"
        case userID = "user_id"
        case sourceWorkoutID = "source_workout_id"
        case activityType = "activity_type"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case metricType = "metric_type"
        case metricValue = "metric_value"
    }
}

private struct ATHLTHArenaEvidenceParams: Encodable {
    let roundID: UUID
    let sourceWorkoutID: UUID
    let source: String
    let activity: String
    let startedAt: Date
    let endedAt: Date
    let metricType: String
    let metricValue: Double
    let distanceMeters: Double?

    enum CodingKeys: String, CodingKey {
        case distanceMeters = "p_distance"
        case roundID = "p_round"
        case sourceWorkoutID = "p_source_workout"
        case source = "p_source"
        case activity = "p_activity"
        case startedAt = "p_started"
        case endedAt = "p_ended"
        case metricType = "p_metric_type"
        case metricValue = "p_metric"
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(roundID, forKey: .roundID)
        try fields.encode(sourceWorkoutID, forKey: .sourceWorkoutID)
        try fields.encode(source, forKey: .source)
        try fields.encode(activity, forKey: .activity)
        try fields.encode(startedAt, forKey: .startedAt)
        try fields.encode(endedAt, forKey: .endedAt)
        try fields.encode(metricType, forKey: .metricType)
        try fields.encode(metricValue, forKey: .metricValue)
        if let distanceMeters {
            try fields.encode(distanceMeters, forKey: .distanceMeters)
        } else {
            try fields.encodeNil(forKey: .distanceMeters)
        }
    }
}

private struct ATHLTHArenaRouteEvidenceParams: Encodable {
    let roundID: UUID
    let workoutID: UUID
    let startedAt: Date
    let endedAt: Date
    let elapsedSeconds: Double
    let distanceMeters: Double
    let matchPercent: Double
    let startGapMeters: Double
    let endGapMeters: Double

    enum CodingKeys: String, CodingKey {
        case roundID = "p_round"
        case workoutID = "p_source_workout"
        case startedAt = "p_started"
        case endedAt = "p_ended"
        case elapsedSeconds = "p_elapsed_seconds"
        case distanceMeters = "p_distance_meters"
        case matchPercent = "p_route_match_percent"
        case startGapMeters = "p_start_gap_meters"
        case endGapMeters = "p_end_gap_meters"
    }
}

private struct ATHLTHArenaUnshareParams: Encodable {
    let evidenceID: UUID
    enum CodingKeys: String, CodingKey {
        case evidenceID = "p_evidence"
    }
}

private struct ATHLTHArenaNewMessage: Encodable {
    let seriesID: UUID
    let senderID: UUID
    let body: String
    enum CodingKeys: String, CodingKey {
        case body
        case seriesID = "series_id"
        case senderID = "sender_id"
    }
}
private struct ATHLTHArenaProposalReplacementParams: Encodable {
    let slot: UUID
    let nominee: UUID
    enum CodingKeys: String, CodingKey {
        case slot = "p_slot"
        case nominee = "p_nominee"
    }
}
private struct ATHLTHArenaVoteReplacementParams: Encodable {
    let proposal: UUID
    let accept: Bool
    enum CodingKeys: String, CodingKey {
        case proposal = "p_proposal"
        case accept = "p_accept"
    }
}

private struct ATHLTHArenaPublishRound: Encodable {
    let template: String
    let title: String
    let rules: String
    let targetDistanceMeters: Double?
    let routeSnapshot: ChallengeRouteSnapshot?

    enum CodingKeys: String, CodingKey {
        case template, title, rules
        case targetDistanceMeters = "target_distance_meters"
        case routeSnapshot = "route_snapshot"
    }
}

private struct ATHLTHArenaPublishRequest: Encodable {
    let title: String
    let scope: String
    let scoring: String
    let durationDays: Int
    let invitees: [UUID]
    let rounds: [ATHLTHArenaPublishRound]

    enum CodingKeys: String, CodingKey {
        case title = "p_title"
        case scope = "p_scope"
        case scoring = "p_scoring"
        case durationDays = "p_duration_days"
        case invitees = "p_invitees"
        case rounds = "p_rounds"
    }
}

private struct ATHLTHArenaPublishClubRequest: Encodable {
    let club: UUID
    let title: String
    let scoring: String
    let durationDays: Int
    let invitees: [UUID]
    let rounds: [ATHLTHArenaPublishRound]

    enum CodingKeys: String, CodingKey {
        case club = "p_club"
        case title = "p_title"
        case scoring = "p_scoring"
        case durationDays = "p_duration_days"
        case invitees = "p_invitees"
        case rounds = "p_rounds"
    }
}

private struct ATHLTHArenaNewRound: Encodable {
    let seriesID: UUID
    let proposedBy: UUID
    let template: String
    let title: String
    let rules: String
    let position: Int
    let targetDistanceMeters: Double?
    let routeSnapshot: ChallengeRouteSnapshot?

    enum CodingKeys: String, CodingKey {
        case template, title, rules, position
        case targetDistanceMeters = "target_distance_meters"
        case routeSnapshot = "route_snapshot"
        case seriesID = "series_id"
        case proposedBy = "proposed_by"
    }
}

private struct ATHLTHArenaNewApproval: Encodable {
    let roundID: UUID
    let userID: UUID

    enum CodingKeys: String, CodingKey {
        case roundID = "round_id"
        case userID = "user_id"
    }
}

enum ATHLTHArenaCloudError: LocalizedError {
    case signInRequired
    case unavailableScope
    case needInvitees
    case needRounds
    case tooManyRounds
    case invalidDraft(String)
    case invitationAlreadyHandled
    case evidenceNotFound
    case invalidRouteEvidence

    var errorDescription: String? {
        switch self {
        case .signInRequired:
            return ATHLTHLocalization.choose(
                english: "Sign in to publish a competition.",
                norwegian: "Logg inn for å publisere en konkurranse."
            )
        case .unavailableScope:
            return ATHLTHLocalization.choose(
                english: "Choose a Club before publishing a Club Arena series.",
                norwegian: "Velg en klubb før du publiserer en Arena-konkurranse."
            )
        case .needInvitees:
            return ATHLTHLocalization.choose(
                english: "Select an opponent or friends before publishing.",
                norwegian: "Velg en motstander eller venner før publisering."
            )
        case .needRounds:
            return ATHLTHLocalization.choose(
                english: "Add at least one round before publishing.",
                norwegian: "Legg til minst én runde før publisering."
            )
        case .tooManyRounds:
            return ATHLTHLocalization.choose(
                english: "A series can contain up to 16 rounds.",
                norwegian: "En serie kan inneholde maksimalt 16 runder."
            )
        case .invalidDraft(let message):
            return message
        case .invitationAlreadyHandled:
            return ATHLTHLocalization.choose(
                english: "This invitation has changed or was already answered. Refresh Arena to see the latest status.",
                norwegian: "Invitasjonen er endret eller allerede besvart. Oppdater Arena for å se siste status."
            )
        case .invalidRouteEvidence:
            return ATHLTHLocalization.choose(
                english: "This workout does not meet the route evidence requirements. Check GPS again.",
                norwegian: "Økten oppfyller ikke kravene til rutebevis. Sjekk GPS på nytt."
            )
        case .evidenceNotFound:
            return ATHLTHLocalization.choose(
                english: "The workout link is no longer available.",
                norwegian: "Øktkoblingen finnes ikke lenger."
            )
        }
    }
}

final class ATHLTHArenaCloudService: Sendable {
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    private var currentUserID: UUID? {
        client.auth.currentUser?.id
    }

    func loadSeries() async throws -> [ATHLTHArenaRemoteSeries] {
        guard currentUserID != nil else {
            return []
        }
        // Idempotent deadline reconciliation as a foreground/reconnect
        // fallback for the scheduled backend finalizer.
        let _: Int = try await client.rpc(
            "arena_refresh_my_deadlines"
        ).execute().value
        return try await client
            .from("arena_series")
            .select()
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
    }

    /// Older completed series are loaded only when the athlete requests
    /// more history. Keep the main Home/Community refresh at 100 entries
    /// rather than querying the user's entire lifetime archive every minute.
    func loadCompletedSeriesPage(
        offset: Int,
        pageSize: Int = 40
    ) async throws -> [ATHLTHArenaRemoteSeries] {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        let start = max(0, offset)
        let count = min(max(1, pageSize), 50)
        return try await client
            .from("arena_series")
            .select()
            .eq("status", value: "completed")
            .order("created_at", ascending: false)
            .range(from: start, to: start + count - 1)
            .execute()
            .value
    }

    func loadClubSeasons() async throws -> [ATHLTHArenaClubSeason] {
        guard currentUserID != nil else { return [] }
        return try await client.from("arena_club_seasons")
            .select()
            .order("starts_on", ascending: false)
            .limit(50)
            .execute().value
    }

    func loadSeasonStandings(
        seasonID: UUID
    ) async throws -> [ATHLTHArenaSeasonStandingsRow] {
        guard currentUserID != nil else { return [] }
        return try await client.rpc(
            "arena_club_season_standings",
            params: ATHLTHArenaSeasonIDParams(seasonID: seasonID)
        ).execute().value
    }

    func loadSeasonCloseout(
        seasonID: UUID
    ) async throws -> ATHLTHArenaSeasonCloseout? {
        guard currentUserID != nil else { return nil }
        let rows: [ATHLTHArenaSeasonCloseout] = try await client.rpc(
            "arena_club_season_closeout",
            params: ATHLTHArenaSeasonIDParams(seasonID: seasonID)
        ).execute().value
        return rows.first
    }

    func loadSeasonSeriesLinks(
        seasonID: UUID
    ) async throws -> [ATHLTHArenaSeasonSeriesLink] {
        guard currentUserID != nil else { return [] }
        return try await client.from("arena_club_season_series")
            .select("season_id,series_id")
            .eq("season_id", value: seasonID)
            .execute().value
    }

    func createClubSeason(
        clubID: UUID, title: String, startsOn: String, endsOn: String
    ) async throws -> UUID {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        return try await client.rpc(
            "arena_create_club_season",
            params: ATHLTHArenaCreateSeasonParams(
                clubID: clubID, title: title,
                startsOn: startsOn, endsOn: endsOn
            )
        ).execute().value
    }

    func attachSeasonSeries(
        seasonID: UUID, seriesID: UUID
    ) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        try await client.rpc(
            "arena_attach_club_season_series",
            params: ATHLTHArenaAttachSeasonParams(
                seasonID: seasonID, seriesID: seriesID
            )
        ).execute()
    }

    /// The backend checks Club admin permission, season deadline and
    /// draft-only competition status before detaching the link.
    func detachSeasonSeries(
        seasonID: UUID, seriesID: UUID
    ) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        try await client.rpc(
            "arena_detach_club_season_series",
            params: ATHLTHArenaAttachSeasonParams(
                seasonID: seasonID, seriesID: seriesID
            )
        ).execute()
    }

    func loadMembers(seriesID: UUID) async throws -> [ATHLTHArenaRemoteMember] {
        try await client
            .from("arena_series_members")
            .select()
            .eq("series_id", value: seriesID)
            .execute()
            .value
    }

    func loadTeamAssignments(
        seriesID: UUID
    ) async throws -> [ATHLTHArenaTeamAssignment] {
        try await client
            .from("arena_series_team_assignments")
            .select("slot_id,series_id,team_index")
            .eq("series_id", value: seriesID)
            .execute().value
    }

    /// Server locks the roster once the series starts. Clients cannot
    /// directly insert or update team assignments.
    func saveTeamAssignments(
        seriesID: UUID,
        first: [UUID],
        second: [UUID]
    ) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        try await client.rpc(
            "arena_save_team_lineup",
            params: ATHLTHArenaTeamLineupParams(
                seriesID: seriesID,
                firstTeamSlots: first,
                secondTeamSlots: second
            )
        ).execute()
    }

    func loadRelayReports(
        seriesID: UUID
    ) async throws -> [ATHLTHArenaRelayLegReport] {
        try await client
            .from("arena_relay_leg_reports")
            .select("slot_id,series_id,elapsed_seconds,submitted_at")
            .eq("series_id", value: seriesID)
            .execute().value
    }

    /// Read-only history of changes to submitted leg times.
    /// Accessible only to members authorized for the Arena series by RLS.
    func loadRelayHistory(seriesID: UUID) async throws -> [ATHLTHArenaRelayLegHistory] {
        try await client
            .from("arena_relay_leg_history")
            .select("id,series_id,slot_id,action,previous_seconds,current_seconds,changed_at")
            .eq("series_id", value: seriesID)
            .order("changed_at", ascending: false)
            .limit(50)
            .execute().value
    }

    /// The server checks actor identity, assigned slot and active window.
    /// Passing nil withdraws an athlete's own report.
    func reportRelayLeg(
        seriesID: UUID,
        slotID: UUID,
        seconds: Double?
    ) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        try await client.rpc(
            "arena_report_relay_leg",
            params: ATHLTHArenaReportRelayLegParams(
                seriesID: seriesID,
                slotID: slotID,
                elapsedSeconds: seconds
            )
        ).execute()
    }

    /// Sends at most one opt-in inbox reminder to the next runner,
    /// after preceding relay legs have been reported. False means no
    /// eligible next leg or a reminder was already sent.
    func notifyNextRelayRunner(
        seriesID: UUID, fromSlotID: UUID
    ) async throws -> Bool {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        return try await client.rpc(
            "arena_notify_next_relay_runner",
            params: ATHLTHArenaNextRelayRunnerParams(
                seriesID: seriesID, fromSlotID: fromSlotID
            )
        ).execute().value
    }

    func loadRelayLegs(seriesID: UUID) async throws -> [ATHLTHArenaRelayLeg] {
        try await client
            .from("arena_series_relay_legs")
            .select("slot_id,series_id,team_index,leg_order,route_round_id")
            .eq("series_id", value: seriesID)
            .order("leg_order")
            .execute().value
    }

    /// Only the organizer may configure an equal-size, single-route draft
    /// relay. The server validates every slot and freezes it at series start.
    func saveRelayLineup(
        seriesID: UUID,
        routeRoundID: UUID?,
        first: [UUID],
        second: [UUID]
    ) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        try await client.rpc(
            "arena_save_relay_lineup",
            params: ATHLTHArenaRelayLineupParams(
                seriesID: seriesID,
                routeRoundID: routeRoundID,
                firstTeamSlots: first,
                secondTeamSlots: second
            )
        ).execute()
    }

    func loadProposals(seriesID: UUID) async throws -> [ATHLTHArenaRemoteProposal] {
        try await client
            .from("arena_round_proposals")
            .select()
            .eq("series_id", value: seriesID)
            .order("position")
            .execute()
            .value
    }

    func loadApprovals(roundIDs: [UUID]) async throws -> [ATHLTHArenaRemoteApproval] {
        guard !roundIDs.isEmpty else { return [] }
        return try await client
            .from("arena_round_approvals")
            .select()
            .in("round_id", values: roundIDs)
            .execute()
            .value
    }

    func loadGroupMessages(seriesID: UUID) async throws -> [ATHLTHArenaRemoteMessage] {
        try await client
            .from("arena_series_messages")
            .select()
            .eq("series_id", value: seriesID)
            .order("created_at", ascending: true)
            .limit(200)
            .execute()
            .value
    }

    func sendGroupMessage(seriesID: UUID, body: String) async throws {
        guard let senderID = currentUserID else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        let message = String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        guard !message.isEmpty else { return }
        try await client.from("arena_series_messages")
            .insert(ATHLTHArenaNewMessage(seriesID: seriesID, senderID: senderID, body: message))
            .execute()
    }

    func loadReplacements(seriesID: UUID) async throws -> [ATHLTHArenaReplacement] {
        try await client.from("arena_replacement_proposals")
            .select()
            .eq("series_id", value: seriesID)
            .order("created_at", ascending: false)
            .execute().value
    }

    func loadReplacementVotes(proposalID: UUID) async throws -> [ATHLTHArenaReplacementVote] {
        try await client.from("arena_replacement_votes")
            .select()
            .eq("proposal_id", value: proposalID)
            .execute().value
    }

    func proposeReplacement(slotID: UUID, nomineeID: UUID) async throws {
        guard currentUserID != nil else { throw ATHLTHArenaCloudError.signInRequired }
        let _: UUID = try await client.rpc(
            "arena_propose_replacement",
            params: ATHLTHArenaProposalReplacementParams(slot: slotID, nominee: nomineeID)
        ).execute().value
    }

    func voteReplacement(proposalID: UUID, approve: Bool) async throws {
        guard currentUserID != nil else { throw ATHLTHArenaCloudError.signInRequired }
        let _: String = try await client.rpc(
            "arena_vote_replacement",
            params: ATHLTHArenaVoteReplacementParams(proposal: proposalID, accept: approve)
        ).execute().value
    }

    func loadRoundResults(seriesID: UUID) async throws -> [ATHLTHArenaRoundResult] {
        try await client.from("arena_round_results")
            .select()
            .eq("series_id", value: seriesID)
            .order("created_at", ascending: false)
            .execute().value
    }

    func loadResultVotes(resultIDs: [UUID]) async throws -> [ATHLTHArenaRoundResultVote] {
        guard !resultIDs.isEmpty else { return [] }
        return try await client.from("arena_round_result_votes")
            .select()
            .in("result_id", values: resultIDs)
            .execute().value
    }

    func loadAwardedPoints(seriesID: UUID) async throws -> [ATHLTHArenaRoundPoints] {
        let rounds = try await loadProposals(seriesID: seriesID)
        guard !rounds.isEmpty else { return [] }
        return try await client.from("arena_round_points")
            .select()
            .in("round_id", values: rounds.map(\.id))
            .execute().value
    }

    func startSeries(seriesID: UUID) async throws {
        guard currentUserID != nil else { throw ATHLTHArenaCloudError.signInRequired }
        let _: String = try await client.rpc(
            "arena_start_series",
            params: ATHLTHArenaStartParams(series: seriesID)
        ).execute().value
    }

    func proposeRoundOutcome(
        roundID: UUID,
        rankedSlots: [UUID],
        evidence: String
    ) async throws {
        guard currentUserID != nil else { throw ATHLTHArenaCloudError.signInRequired }
        let _: UUID = try await client.rpc(
            "arena_propose_result",
            params: ATHLTHArenaOutcomeParams(
                round: roundID, slots: rankedSlots, evidence: evidence
            )
        ).execute().value
    }

    func voteRoundOutcome(resultID: UUID, accept: Bool) async throws {
        guard currentUserID != nil else { throw ATHLTHArenaCloudError.signInRequired }
        let _: String = try await client.rpc(
            "arena_vote_result",
            params: ATHLTHArenaOutcomeVoteParams(result: resultID, accept: accept)
        ).execute().value
    }

    func loadWorkoutEvidence(seriesID: UUID) async throws -> [ATHLTHArenaWorkoutEvidence] {
        try await client.from("arena_workout_evidence")
            .select()
            .eq("series_id", value: seriesID)
            .order("started_at", ascending: false)
            .limit(300)
            .execute().value
    }

    /// Explicit user action only. Sends a workout UUID, time, source and
    /// minimum relevant metric, never heart rate, GPS track or health profile.
    func shareWorkoutEvidence(
        roundID: UUID,
        workout: SocialPublishableWorkout,
        metricType: String,
        metricValue: Double
    ) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        let source: String
        switch workout.source {
        case "ATHLTH":
            source = "athlth_strength"
        case "iPhone":
            source = "iphone"
        default:
            source = "apple_health"
        }
        let activity: String
        switch workout.activity {
        case .running: activity = "running"
        case .walking: activity = "walking"
        case .strength: activity = "strength"
        default: activity = "other"
        }
        let _: UUID = try await client.rpc(
            "arena_share_evidence_v2",
            params: ATHLTHArenaEvidenceParams(
                roundID: roundID,
                sourceWorkoutID: workout.id,
                source: source,
                activity: activity,
                startedAt: workout.startDate,
                endedAt: workout.endDate,
                metricType: metricType,
                metricValue: metricValue,
                distanceMeters: workout.distanceMeters
            )
        ).execute().value
    }

    /// The device compares GPS points locally, then shares just the result.
    /// This is a participant report, NOT independent GPS attestation.
    func shareRouteWorkoutEvidence(
        roundID: UUID,
        workout: SocialPublishableWorkout,
        matchPercent: Double,
        startGapMeters: Double,
        endGapMeters: Double
    ) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        guard workout.activity == .running,
              workout.isIndoor != true,
              let distance = workout.distanceMeters,
              distance.isFinite, distance > 0,
              workout.duration.isFinite, (0...86_400).contains(workout.duration),
              workout.duration > 0,
              distance <= workout.duration * 15,
              matchPercent.isFinite, (90...100).contains(matchPercent),
              startGapMeters.isFinite, (0...120).contains(startGapMeters),
              endGapMeters.isFinite, (0...120).contains(endGapMeters) else {
            throw ATHLTHArenaCloudError.invalidRouteEvidence
        }
        let _: UUID = try await client.rpc(
            "arena_share_route_evidence",
            params: ATHLTHArenaRouteEvidenceParams(
                roundID: roundID,
                workoutID: workout.id,
                startedAt: workout.startDate,
                endedAt: workout.endDate,
                elapsedSeconds: workout.duration,
                distanceMeters: distance,
                matchPercent: matchPercent,
                startGapMeters: startGapMeters,
                endGapMeters: endGapMeters
            )
        ).execute().value
    }

    func withdrawWorkoutEvidence(id: UUID) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        let success: Bool = try await client.rpc(
            "arena_unshare_evidence",
            params: ATHLTHArenaUnshareParams(evidenceID: id)
        ).execute().value
        guard success else {
            throw ATHLTHArenaCloudError.evidenceNotFound
        }
    }

    /// All writes happen in one server-side transaction. If any invitee
    /// disallows invitations or a round is invalid, nothing is published.
    func publish(_ draft: ATHLTHArenaCompetitionDraft) async throws -> UUID {
        guard let currentUserID, currentUserID == draft.ownerID else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        guard draft.scope != .club || draft.clubID != nil else {
            throw ATHLTHArenaCloudError.unavailableScope
        }
        if let issue = ATHLTHArenaDraftValidation.issue(for: draft) {
            throw ATHLTHArenaCloudError.invalidDraft(issue.message)
        }
        let invitees = Array(Set(draft.participantIDs))
            .filter { $0 != currentUserID }
            .sorted { $0.uuidString < $1.uuidString }
        guard !invitees.isEmpty,
              (draft.scope != .duel || invitees.count == 1) else {
            throw ATHLTHArenaCloudError.needInvitees
        }
        guard !draft.rounds.isEmpty else {
            throw ATHLTHArenaCloudError.needRounds
        }
        guard draft.rounds.count <= 16 else {
            throw ATHLTHArenaCloudError.tooManyRounds
        }

        let params = ATHLTHArenaPublishRequest(
            title: draft.title,
            scope: draft.scope.rawValue,
            scoring: draft.scoring.rawValue,
            durationDays: draft.durationDays,
            invitees: invitees,
            rounds: draft.rounds.map {
                ATHLTHArenaPublishRound(
                    template: $0.template.rawValue,
                    title: $0.title,
                    rules: $0.rules,
                    targetDistanceMeters: $0.targetDistanceMeters,
                    routeSnapshot: $0.routeSnapshot
                )
            }
        )
        if draft.scope == .club, let clubID = draft.clubID {
            let clubParams = ATHLTHArenaPublishClubRequest(
                club: clubID,
                title: draft.title,
                scoring: draft.scoring.rawValue,
                durationDays: draft.durationDays,
                invitees: invitees,
                rounds: params.rounds
            )
            let publishedID: UUID = try await client
                .rpc("arena_publish_club_series", params: clubParams)
                .execute()
                .value
            return publishedID
        }

        let publishedID: UUID = try await client
            .rpc("arena_publish_series", params: params)
            .execute()
            .value
        return publishedID
    }

    func changeInvitation(
        seriesID: UUID,
        oldUserID: UUID,
        replacementUserID: UUID?
    ) async throws {
        guard currentUserID != nil else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        let _: String = try await client.rpc(
            "arena_change_invitation",
            params: ATHLTHArenaInvitationChangeParams(
                seriesID: seriesID,
                oldUserID: oldUserID,
                replacementUserID: replacementUserID
            )
        ).execute().value
    }

    /// Require one affected invitation row. A stale second-device response
    /// must not be reported as success after its invitation was replaced.
    func respond(seriesID: UUID, accept: Bool) async throws {
        guard let userID = currentUserID else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        let desiredResponse = accept ? "accepted" : "declined"
        func verify() async throws -> Bool {
            let rows: [ATHLTHArenaInvitationReceipt] = try await client.from("arena_series_members")
                .select("slot_id,response").eq("series_id", value: seriesID)
                .eq("user_id", value: userID).limit(2).execute().value
            guard currentUserID == userID, !Task.isCancelled else { throw CancellationError() }
            return ATHLTHArenaInvitationReceipt.confirms(rows, expected: desiredResponse)
        }
        var confirmed = false
        do {
            let changed: [ATHLTHArenaInvitationReceipt] = try await client
                .from("arena_series_members").update(["response": desiredResponse])
                .eq("series_id", value: seriesID).eq("user_id", value: userID)
                .eq("response", value: "invited").select("slot_id,response").execute().value
            confirmed = ATHLTHArenaInvitationReceipt.confirms(changed, expected: desiredResponse)
        } catch is CancellationError { throw CancellationError() }
        catch {
            guard try await verify() else { throw error }
            confirmed = true
        }
        if !confirmed { confirmed = try await verify() }
        guard currentUserID == userID, !Task.isCancelled else { throw CancellationError() }
        guard confirmed else { throw ATHLTHArenaCloudError.invitationAlreadyHandled }
        await MainActor.run {
            NotificationCenter.default.post(name: .athlthCompetitionInvitationConfirmed,
                object: nil, userInfo: ["owner": userID, "id": seriesID, "kind": "arena", "response": desiredResponse])
        }
    }

    func propose(
        seriesID: UUID,
        round: ATHLTHArenaRoundDraft,
        position: Int
    ) async throws {
        guard let userID = currentUserID else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        try await client
            .from("arena_round_proposals")
            .insert(ATHLTHArenaNewRound(
                seriesID: seriesID,
                proposedBy: userID,
                template: round.template.rawValue,
                title: round.title,
                rules: round.rules,
                position: min(max(position, 0), 100),
                targetDistanceMeters: round.targetDistanceMeters,
                routeSnapshot: round.routeSnapshot
            ))
            .execute()
    }

    func approve(roundID: UUID) async throws {
        guard let userID = currentUserID else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        try await client
            .from("arena_round_approvals")
            .insert(ATHLTHArenaNewApproval(roundID: roundID, userID: userID))
            .execute()
    }
}

extension Notification.Name {
    static let athlthCompetitionInvitationConfirmed = Notification.Name("athlthCompetitionInvitationConfirmed")
}
