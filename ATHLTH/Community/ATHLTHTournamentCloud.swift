import Foundation
import Supabase

/// Server-owned competitions, separate from the legacy private draft store.
/// A fixture has no winner until the opponent independently approves it.
struct ATHLTHTournamentRemote: Decodable, Identifiable {
    let id: UUID
    let ownerID: UUID
    let clubID: UUID?
    let seasonID: UUID?
    let title: String
    let format: ATHLTHTournamentFormat
    let groupSize: Int
    let qualifiersPerGroup: Int
    let winPoints: Int
    let drawPoints: Int
    let status: String
    let singleEventMode: Bool
    let raceSignalAt: Date?
    let exerciseMode: ATHLTHTournamentExerciseMode
    let exerciseCount: Int
    let proposalsCloseAt: Date?
    let votesCloseAt: Date?
    let approvePlayerChanges: Bool
    let exerciseSelectionFinalizedAt: Date?
    let allowedActivities: [ATHLTHTournamentActivity]
    let rulesAuthority: ATHLTHTournamentRulesAuthority
    let cadenceDays: Int
    let completionHours: Int
    let rulesConfirmedAt: Date?
    let rotationMode: ATHLTHTournamentRotationMode
    let restWeekdays: [Int]
    let proofMode: ATHLTHTournamentProofMode
    let publicResults: Bool
    let allowExtensions: Bool
    let ruleVersion: Int
    let rulesFrozenAt: Date?
    let createdAt: Date
    let startedAt: Date?
    let completedAt: Date?
    let plannedStartsAt: Date?
    let startMode: String
    let raceRules: ATHLTHCompetitionRaceRules
    let requiredEnvironment: String
    let meetingPlace: String?
    let meetingLat: Double?
    let meetingLon: Double?
    let simpleMode: Bool
    let invitationDays: Int
    let unansweredPolicy: String
    let replacementUntil: Date?
    let allowFeedPost: Bool
    let feedPublishedAt: Date?
    let releaseMode: String
    let releaseEvery: Int
    let releaseUnit: String
    let invitationPermission: String
    let joinApproval: String
    let allowedActions: String
    let prohibitedActions: String
    let prizeFirst: String
    let prizeSecond: String
    let prizeThird: String
    let loserConsequence: String

    var selectedBranchesLabel: String {
        let titles = ATHLTHTournamentActivity.allCases.filter { allowedActivities.contains($0) }.map(\.title)
        guard !titles.isEmpty else { return ATHLTHLocalization.choose(english: "Discipline not specified", norwegian: "Gren ikke angitt") }
        return ATHLTHLocalization.choose(english: "Selected discipline: ", norwegian: "Valgt gren: ") + titles.joined(separator: " og ")
    }

    var isDuel: Bool { raceRules.duelMode == true }
    var isRematch: Bool { isDuel && raceRules.previousCompetitionID != nil }
    var seasonLabel: String? { singleEventMode ? nil : ATHLTHLocalization.choose(english: "Season \(raceRules.seasonNumber ?? 1)", norwegian: "Sesong \(raceRules.seasonNumber ?? 1)") }
    var minimumAthletes: Int { isDuel ? 2 : singleEventMode ? 3 : format == .cup ? 4 : 2 }

    var displayFormatTitle: String {
        isDuel ? ATHLTHLocalization.choose(english: "Duel", norwegian: "Duell") : singleEventMode ? ATHLTHLocalization.choose(english: "Single competition", norwegian: "Enkeltkonkurranse") : format.title
    }
    var displayFormatSymbol: String {
        isDuel ? "person.2.fill" : singleEventMode ? "flag.checkered" : format.symbol
    }

    enum CodingKeys: String, CodingKey {
        case id, title, format, status
        case singleEventMode = "single_event_mode"
        case raceSignalAt = "race_signal_at"
        case exerciseMode = "exercise_mode"
        case exerciseCount = "exercise_count"
        case proposalsCloseAt = "proposals_close_at"
        case votesCloseAt = "votes_close_at"
        case approvePlayerChanges = "approve_player_changes"
        case exerciseSelectionFinalizedAt = "exercise_selection_finalized_at"
        case allowedActivities = "allowed_activities"
        case rulesAuthority = "rules_authority"
        case cadenceDays = "cadence_days"
        case completionHours = "completion_hours"
        case rulesConfirmedAt = "rules_confirmed_at"
        case rotationMode = "rotation_mode"
        case restWeekdays = "rest_weekdays"
        case proofMode = "proof_mode"
        case publicResults = "public_results"
        case allowExtensions = "allow_extensions"
        case ruleVersion = "rule_version"
        case rulesFrozenAt = "rules_frozen_at"
        case ownerID = "owner_id"
        case clubID = "club_id"
        case seasonID = "season_id"
        case groupSize = "group_size"
        case qualifiersPerGroup = "qualifiers_per_group"
        case winPoints = "win_points"
        case drawPoints = "draw_points"
        case createdAt = "created_at"
        case startedAt = "started_at"
        case completedAt = "completed_at"
        case plannedStartsAt = "planned_starts_at"
        case startMode = "start_mode"
        case raceRules = "race_rules"
        case requiredEnvironment = "required_environment"
        case meetingPlace = "meeting_place"
        case meetingLat = "meeting_lat"
        case meetingLon = "meeting_lon"
        case simpleMode = "simple_mode"
        case invitationDays = "invitation_days"
        case unansweredPolicy = "unanswered_policy"
        case replacementUntil = "replacement_until"
        case allowFeedPost = "allow_feed_post"
        case feedPublishedAt = "feed_published_at"
        case releaseMode = "release_mode"
        case releaseEvery = "release_every"
        case releaseUnit = "release_unit"
        case invitationPermission = "invitation_permission"
        case joinApproval = "join_approval"
        case allowedActions = "allowed_actions"
        case prohibitedActions = "prohibited_actions"
        case prizeFirst = "prize_first"
        case prizeSecond = "prize_second"
        case prizeThird = "prize_third"
        case loserConsequence = "loser_consequence"
    }
}

struct ATHLTHTournamentRemoteEntry: Decodable, Identifiable {
    let tournamentID: UUID
    let userID: UUID
    let seed: Int
    let response: String
    let respondedAt: Date?
    let expiresAt: Date?
    let groupIndex: Int?
    let isReady: Bool
    let readyAt: Date?
    let removedAt: Date?
    let replacedBy: UUID?
    let agreedRuleVersion: Int?
    let agreedRulesAt: Date?
    var id: UUID { userID }

    static func confirmsInvitation(_ rows: [Self], tournamentID: UUID,
                                   owner: UUID, desired: String) -> Bool {
        guard rows.count == 1, let row = rows.first,
              desired == "accepted" || desired == "declined" else { return false }
        return row.tournamentID == tournamentID && row.userID == owner &&
            row.response == desired && row.removedAt == nil
    }

    enum CodingKeys: String, CodingKey {
        case seed, response
        case tournamentID = "tournament_id"
        case userID = "user_id"
        case respondedAt = "responded_at"
        case expiresAt = "expires_at"
        case groupIndex = "group_index"
        case isReady = "is_ready"
        case readyAt = "ready_at"
        case removedAt = "removed_at"
        case replacedBy = "replaced_by"
        case agreedRuleVersion = "agreed_rule_version"
        case agreedRulesAt = "agreed_rules_at"
    }
}

struct ATHLTHTournamentRemoteMatch: Decodable, Identifiable {
    let id: UUID
    let tournamentID: UUID
    let phase: ATHLTHTournamentPhase
    let roundNumber: Int
    let groupIndex: Int?
    let slotIndex: Int
    let homeID: UUID
    let awayID: UUID?
    let homeScore: Double?
    let awayScore: Double?
    let status: String
    let proposedBy: UUID?
    let confirmedBy: UUID?
    let confirmedAt: Date?
    let evidenceNote: String
    let scheduledAt: Date?
    let deadlineAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, phase, status
        case tournamentID = "tournament_id"
        case roundNumber = "round_number"
        case groupIndex = "group_index"
        case slotIndex = "slot_index"
        case homeID = "home_id"
        case awayID = "away_id"
        case homeScore = "home_score"
        case awayScore = "away_score"
        case proposedBy = "proposed_by"
        case confirmedBy = "confirmed_by"
        case confirmedAt = "confirmed_at"
        case evidenceNote = "evidence_note"
        case scheduledAt = "scheduled_at"
        case deadlineAt = "deadline_at"
    }

    var isVerified: Bool { status == "confirmed" }
    var isWarmup: Bool { phase == .warmup }
    var isBye: Bool { awayID == nil }
    var winnerID: UUID? {
        guard isVerified else { return nil }
        guard let awayID else { return homeID }
        guard let homeScore, let awayScore, homeScore != awayScore else {
            return nil
        }
        return homeScore > awayScore ? homeID : awayID
    }
}

/// The database is the authoritative source for official rankings and
/// playoff qualification. The iPhone never reorders tied athletes locally.
struct ATHLTHTournamentStandingRemote: Decodable, Identifiable {
    let userID: UUID
    let username: String
    let groupIndex: Int?
    let played: Int
    let wins: Int
    let draws: Int
    let losses: Int
    let scored: Double
    let conceded: Double
    let points: Int
    let rank: Int
    var id: UUID { userID }
    var difference: Double { scored - conceded }

    enum CodingKeys: String, CodingKey {
        case username, played, wins, draws, losses, scored, conceded
        case points, rank
        case userID = "user_id"
        case groupIndex = "group_index"
    }
}

struct ATHLTHTournamentAthleteProgress: Decodable, Identifiable {
    let userID: UUID
    let phase: String
    let lastActivityAt: Date?
    var id: UUID { userID }
    enum CodingKeys: String, CodingKey {
        case phase
        case userID = "user_id"
        case lastActivityAt = "last_activity_at"
    }
    var label: String {
        switch phase {
        case "invited": return ATHLTHLocalization.choose(english: "Awaiting reply", norwegian: "Venter på svar")
        case "not_ready": return ATHLTHLocalization.choose(english: "Must tap Ready", norwegian: "Må trykke Klar")
        case "training": return ATHLTHLocalization.choose(english: "Working out", norwegian: "Under trening")
        case "reported": return ATHLTHLocalization.choose(english: "Finished · awaiting result", norwegian: "Ferdig · avventer resultat")
        case "finished": return ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")
        default: return ATHLTHLocalization.choose(english: "Waiting for start", norwegian: "Venter start")
        }
    }
    var symbol: String {
        switch phase {
        case "training": return "figure.run"
        case "reported", "finished": return "checkmark.circle.fill"
        case "not_ready", "invited": return "hourglass"
        default: return "clock"
        }
    }
}

private struct ATHLTHTournamentStandingsParams: Encodable {
    let p_tournament: UUID
    let p_group: Int?
}

private struct ATHLTHTournamentCreateParams: Encodable {
    let p_title: String
    let p_format: String
    let p_club: UUID?
    let p_season: UUID?
    let p_group_size: Int
    let p_qualifiers: Int
    let p_invitees: [UUID]
    let p_warmup_titles: [String]

    enum CodingKeys: String, CodingKey {
        case p_title, p_format, p_club, p_season
        case p_group_size, p_qualifiers, p_invitees, p_warmup_titles
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(p_title, forKey: .p_title)
        try values.encode(p_format, forKey: .p_format)
        // These positional RPC args are required even when the user creates
        // a personal competition. Explicit JSON nulls prevent PostgREST from
        // mistaking an omitted optional parameter for a different overload.
        try values.encode(p_club, forKey: .p_club)
        try values.encode(p_season, forKey: .p_season)
        try values.encode(p_group_size, forKey: .p_group_size)
        try values.encode(p_qualifiers, forKey: .p_qualifiers)
        try values.encode(p_invitees, forKey: .p_invitees)
        try values.encode(p_warmup_titles, forKey: .p_warmup_titles)
    }
}

private struct ATHLTHTournamentCompetitionPayload: Encodable {
    let startsAt: String?
    let startMode: String
    let environment: String
    let meetingPlace: String?
    let meetingLat: Double?
    let meetingLon: Double?
    let coachExerciseIDs: [UUID]?
    let selectedExerciseIDs: [UUID]?
    let raceRules: ATHLTHCompetitionRaceRules
    let singleEventMode: Bool
    let invitationDays: Int
    let unansweredPolicy: String
    let allowFeedPost: Bool
    let unlock: String
    let every: Int
    let unit: String
    let invitationPermission: String
    let joinApproval: String
    let allowed: String
    let prohibited: String
    let firstPrize: String
    let secondPrize: String
    let thirdPrize: String
    let loserConsequence: String

    init(_ settings: ATHLTHTournamentCompetitionSettings,
         singleEventMode: Bool = false, paceMode: String = "none", paceSeconds: Double? = nil) {
        self.singleEventMode = singleEventMode
        startsAt = settings.startsAt.map {
            ISO8601DateFormatter().string(from: $0)
        }
        startMode = settings.startMode.rawValue
        environment = settings.environment.rawValue
        meetingPlace = settings.meetingPlace.isEmpty ? nil : settings.meetingPlace
        meetingLat = settings.meetingLat
        meetingLon = settings.meetingLon
        coachExerciseIDs = settings.coachExerciseIDs.isEmpty
            ? nil : settings.coachExerciseIDs
        selectedExerciseIDs = settings.selectedExerciseIDs
        var rules = settings.race
        rules.lobbyPaceInvitationMode = ["shared", "hidden", "open"].contains(paceMode) ? paceMode : nil
        rules.lobbyPaceOwnerSeconds = rules.lobbyPaceInvitationMode == nil ? nil : paceSeconds
        raceRules = rules
        invitationDays = settings.invitationDays
        unansweredPolicy = settings.unansweredPolicy.rawValue
        allowFeedPost = settings.allowFeedPost
        unlock = settings.unlock.rawValue
        every = settings.every
        unit = settings.unit.rawValue
        invitationPermission = settings.invitationPermission.rawValue
        joinApproval = settings.joinApproval.rawValue
        allowed = settings.agreement.allowed
        prohibited = settings.agreement.prohibited
        firstPrize = settings.agreement.firstPrize
        secondPrize = settings.agreement.secondPrize
        thirdPrize = settings.agreement.thirdPrize
        loserConsequence = settings.agreement.loserConsequence
    }
}

private struct ATHLTHTournamentConfiguredCreateParams: Encodable {
    let p_title: String
    let p_format: String
    let p_club: UUID?
    let p_season: UUID?
    let p_group_size: Int
    let p_qualifiers: Int
    let p_invitees: [UUID]
    let p_warmup_titles: [String]
    let p_exercise_mode: String
    let p_exercise_count: Int
    let p_proposals_close: String?
    let p_votes_close: String?
    let p_approve_player_changes: Bool
    let p_allowed_activities: [String]
    let p_rules_authority: String
    let p_cadence_days: Int
    let p_completion_hours: Int
    let p_rotation_mode: String
    let p_rest_weekdays: [Int]
    let p_proof_mode: String
    let p_public_results: Bool
    let p_allow_extensions: Bool
    let p_win_points: Int
    let p_draw_points: Int
    let p_setup: ATHLTHTournamentCompetitionPayload

    enum CodingKeys: String, CodingKey {
        case p_title,p_format,p_club,p_season,p_group_size,p_qualifiers,
             p_invitees,p_warmup_titles,p_exercise_mode,p_exercise_count,
             p_proposals_close,p_votes_close,p_approve_player_changes,
             p_allowed_activities,p_rules_authority,p_cadence_days,
             p_completion_hours,p_rotation_mode,p_rest_weekdays,
             p_proof_mode,p_public_results,p_allow_extensions,
             p_win_points,p_draw_points,p_setup
    }

    func encode(to encoder: Encoder) throws {
        var keyed = encoder.container(keyedBy: CodingKeys.self)
        try keyed.encode(p_title,forKey: .p_title)
        try keyed.encode(p_format,forKey: .p_format)
        try keyed.encode(p_club,forKey: .p_club)
        try keyed.encode(p_season,forKey: .p_season)
        try keyed.encode(p_group_size,forKey: .p_group_size)
        try keyed.encode(p_qualifiers,forKey: .p_qualifiers)
        try keyed.encode(p_invitees,forKey: .p_invitees)
        try keyed.encode(p_warmup_titles,forKey: .p_warmup_titles)
        try keyed.encode(p_exercise_mode,forKey: .p_exercise_mode)
        try keyed.encode(p_exercise_count,forKey: .p_exercise_count)
        try keyed.encode(p_proposals_close,forKey: .p_proposals_close)
        try keyed.encode(p_votes_close,forKey: .p_votes_close)
        try keyed.encode(p_approve_player_changes,forKey: .p_approve_player_changes)
        try keyed.encode(p_allowed_activities,forKey: .p_allowed_activities)
        try keyed.encode(p_rules_authority,forKey: .p_rules_authority)
        try keyed.encode(p_cadence_days,forKey: .p_cadence_days)
        try keyed.encode(p_completion_hours,forKey: .p_completion_hours)
        try keyed.encode(p_rotation_mode,forKey: .p_rotation_mode)
        try keyed.encode(p_rest_weekdays,forKey: .p_rest_weekdays)
        try keyed.encode(p_proof_mode,forKey: .p_proof_mode)
        try keyed.encode(p_public_results,forKey: .p_public_results)
        try keyed.encode(p_allow_extensions,forKey: .p_allow_extensions)
        try keyed.encode(p_win_points,forKey: .p_win_points)
        try keyed.encode(p_draw_points,forKey: .p_draw_points)
        try keyed.encode(p_setup,forKey: .p_setup)
    }
}

private struct ATHLTHTournamentSeasonParams: Encodable {
    let p_season: UUID
}

private struct ATHLTHTournamentIDParams: Encodable {
    let p_tournament: UUID
}

private struct ATHLTHTournamentWithdrawParams: Encodable {
    let p_tournament: UUID
    let p_athlete: UUID
}

private struct ATHLTHTournamentRespondParams: Encodable {
    let p_tournament: UUID
    let p_accept: Bool
}

private struct ATHLTHTournamentProposalParams: Encodable {
    let p_match: UUID
    let p_home_score: Double
    let p_away_score: Double
    let p_evidence: String
}

private struct ATHLTHTournamentDeadlineParams: Encodable {
    let p_match: UUID
    let p_deadline: String
}

private struct ATHLTHTournamentConfirmParams: Encodable {
    let p_match: UUID
    let p_confirm: Bool
}

private struct ATHLTHTournamentProfile: Decodable {
    let userID: UUID
    let username: String?
    let displayName: String?

    enum CodingKeys: String, CodingKey {
        case username
        case userID = "user_id"
        case displayName = "display_name"
    }

    var preferredName: String {
        let handle = username?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (handle?.isEmpty == false) ? handle! :
            (displayName?.isEmpty == false ? displayName! : ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver"))
    }
}

private struct ATHLTHTournamentInvitationID: Decodable {
    let tournamentID: UUID
    enum CodingKeys: String, CodingKey {
        case tournamentID = "tournament_id"
    }
}

private struct ATHLTHTournamentReplacementOfferID: Decodable {
    let tournamentID: UUID
    enum CodingKeys: String, CodingKey {
        case tournamentID = "tournament_id"
    }
}

private struct ATHLTHTournamentConversationPreview: Decodable {
    let tournamentID: UUID
    let content: String
    let kind: String
    let createdAt: Date
    enum CodingKeys: String, CodingKey {
        case content, kind
        case tournamentID = "tournament_id"
        case createdAt = "created_at"
    }
}

private struct ATHLTHTournamentSimpleCreateParams: Encodable {
    let p_title: String
    let p_format: String
    let p_activity: String
    let p_invitees: [UUID]
    let p_starts_at: String?
}

struct ATHLTHTournamentCloudService {
    private let client = SupabaseEnvironment.client

    /// Single-step Basic creation. The server chooses a real activity
    /// template, confirms the owner's preset and keeps invite consent simple.
    func createSimple(
        title: String,
        format: ATHLTHTournamentFormat,
        activity: ATHLTHTournamentActivity,
        invitees: [UUID],
        startsAt: Date?
    ) async throws -> UUID {
        try await client.rpc(
            "athlth_tournament_create_simple",
            params: ATHLTHTournamentSimpleCreateParams(
                p_title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                p_format: format.rawValue,
                p_activity: activity.rawValue,
                p_invitees: invitees,
                p_starts_at: startsAt.map {
                    ISO8601DateFormatter().string(from: $0)
                }
            )
        ).execute().value
    }

    func createSimpleSingleEvent(
        title: String, activity: ATHLTHTournamentActivity,
        invitees: [UUID], startsAt: Date?
    ) async throws -> UUID {
        guard invitees.count >= 2 else {
            throw ATHLTHTournamentEngineError.tooFewParticipants
        }
        return try await client.rpc(
            "athlth_tournament_create_simple_event",
            params: ATHLTHTournamentSimpleCreateParams(
                p_title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                p_format: ATHLTHTournamentFormat.league.rawValue,
                p_activity: activity.rawValue,
                p_invitees: invitees,
                p_starts_at: startsAt.map {
                    ISO8601DateFormatter().string(from: $0)
                }
            )
        ).execute().value
    }

    func create(from draft: ATHLTHTournamentDraft, paceMode: String = "none", paceSeconds: Double? = nil) async throws -> UUID {
        guard paceMode == "none" || (draft.allowedActivities.contains(.running) &&
            ["shared", "hidden", "open"].contains(paceMode) &&
            (paceSeconds.map { $0.isFinite && (60...3600).contains($0) } ?? true)) else {
            throw NSError(domain: "ATHLTHCompetition", code: 4, userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "Invalid target pace.", norwegian: "Ugyldig måltempo.")])
        }
        guard ATHLTHTournamentActivity.canCreate(with: Set(draft.allowedActivities)) else {
            throw NSError(domain: "ATHLTHCompetition", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "Choose only available competition disciplines: running, walking or strength.", norwegian: "Velg kun tilgjengelige konkurransegrener: løping, gange eller styrke.")])
        }
        var publicationSettings = draft.competitionSettings
        // New workout-based shared events opt in only when the complete
        // unanimous-review server contract is available. Older events keep
        // their frozen rules, and no existing training data is modified.
        if draft.singleEventMode, publicationSettings.race.discipline == .workout,
           draft.allowedActivities.contains(where: { $0 == .running || $0 == .walking }) {
            if await ATHLTHTournamentSingleEventCloud().manualDistanceReviewAvailable() {
                publicationSettings.race.manualDistanceReview = true
            } else if publicationSettings.race.manualDistanceReview == true {
                throw NSError(domain: "ATHLTHCompetition", code: 6,
                    userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "Approval of manual distance is not available on the server.", norwegian: "Godkjenning av manuell distanse er ikke tilgjengelig på serveren.")])
            }
        }
        if !publicationSettings.race.plannedMeasures.isEmpty {
            publicationSettings.normalizeEditorSelections()
        }
        if let issue = publicationSettings.validationIssue {
            throw NSError(domain: "ATHLTHCompetition", code: 5,
                userInfo: [NSLocalizedDescriptionKey: issue])
        }
        guard publicationSettings.environmentsCanPublish(activities: Set(draft.allowedActivities)) else {
            throw NSError(domain: "ATHLTHCompetition", code: 1,
                userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "Different training environment requirements per exercise cannot be published yet.", norwegian: "Ulike treningsmiljøkrav per øvelse kan ikke publiseres ennå.")])
        }
        publicationSettings.removeRedundantEnvironmentOverrides(activities: Set(draft.allowedActivities))
        if !publicationSettings.race.plannedMeasures.isEmpty {
            guard draft.exerciseMode == .owner, draft.proofMode == .opponent,
                  let publication = publicationSettings.race.manualPublication(
                    selectedIDs: publicationSettings.selectedExerciseIDs ?? [], allowed: Set(draft.allowedActivities),
                    singleEvent: draft.singleEventMode),
                  publication.selectedIDs.count == draft.exerciseCount else {
                throw NSError(domain: "ATHLTHCompetition", code: 3,
                    userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "Custom strength targets require a valid, fixed exercise list and manual logging.", norwegian: "Tilpassede styrkemål krever en gyldig, fast øvelsesliste og manuell registrering.")])
            }
            publicationSettings.selectedExerciseIDs = publication.selectedIDs
            publicationSettings.race = publication.rules
        }
        let duel = draft.competitionSettings.race.duelMode == true
        guard (duel ? (draft.singleEventMode && draft.participants.count == 2) :
            draft.participants.count >= (draft.singleEventMode ? 3 : draft.format == .cup ? 4 : 2)) else {
            throw ATHLTHTournamentEngineError.tooFewParticipants
        }
        try ATHLTHTournamentEngine.validate(
            draft.participants,
            groupSize: draft.groupSize,
            qualifiersPerGroup: draft.qualifiersPerGroup
        )
        let targets = draft.participants.filter { $0.id != draft.ownerID }
        let timestamp = ISO8601DateFormatter()
        return try await client.rpc(
            "athlth_tournament_create_competition",
            params: ATHLTHTournamentConfiguredCreateParams(
                p_title: draft.title,
                p_format: draft.format.rawValue,
                p_club: draft.clubID,
                p_season: draft.seasonID,
                p_group_size: draft.groupSize,
                p_qualifiers: draft.qualifiersPerGroup,
                p_invitees: targets.map(\.id),
                p_warmup_titles: draft.warmupRounds.map(\.title),
                p_exercise_mode: draft.exerciseMode.rawValue,
                p_exercise_count: draft.exerciseCount,
                p_proposals_close: draft.proposalsCloseAt.map {
                    timestamp.string(from: $0)
                },
                p_votes_close: draft.votesCloseAt.map {
                    timestamp.string(from: $0)
                },
                p_approve_player_changes: draft.approvePlayerChanges,
                p_allowed_activities: draft.allowedActivities.map(\.rawValue),
                p_rules_authority: draft.rulesAuthority.rawValue,
                p_cadence_days: draft.cadenceDays,
                p_completion_hours: draft.competitionSettings.completionHours,
                p_rotation_mode: draft.rotationMode.rawValue,
                p_rest_weekdays: draft.restWeekdays,
                p_proof_mode: draft.proofMode.rawValue,
                p_public_results: draft.publicResults,
                p_allow_extensions: draft.allowExtensions,
                p_win_points: draft.winPoints,
                p_draw_points: draft.drawPoints,
                p_setup: ATHLTHTournamentCompetitionPayload(
                    publicationSettings,
                    singleEventMode: draft.singleEventMode,
                    paceMode: paceMode, paceSeconds: paceSeconds
                )
            )
        ).execute().value
    }

    /// Fetch only the latest message preview per visible conversation;
    /// one batched query instead of one network request per row.
    func tournamentMessagePreviews(ids: [UUID]) async throws -> [UUID: String] {
        guard !ids.isEmpty else { return [:] }
        var recent: [UUID: String] = [:]
        for start in stride(from: 0, to: ids.count, by: 100) {
            let batch = Array(ids[start..<min(start + 100, ids.count)])
            let records: [ATHLTHTournamentConversationPreview] = try await client
                .from("athlth_tournament_lobby_messages")
                .select("tournament_id,content,kind,created_at")
                .in("tournament_id", values: batch)
                .order("created_at", ascending: false)
                .limit(300)
                .execute().value
            for record in records where recent[record.tournamentID] == nil {
                recent[record.tournamentID] =
                    String(record.content.prefix(110))
            }
        }
        return recent
    }

    /// Single-row refresh immediately before an explicit competition launch.
    func currentTournament(id: UUID) async throws -> ATHLTHTournamentRemote? {
        let rows: [ATHLTHTournamentRemote] = try await client
            .from("athlth_tournaments").select().eq("id", value: id).limit(1).execute().value
        return rows.first
    }

    func visibleTournaments() async throws -> [ATHLTHTournamentRemote] {
        var list: [ATHLTHTournamentRemote] = []
        let pageSize = 200
        var offset = 0
        repeat {
            let page: [ATHLTHTournamentRemote] = try await client
                .from("athlth_tournaments")
                .select()
                .order("created_at", ascending: false)
                .range(from: offset, to: offset + pageSize - 1)
                .execute().value
            list += page
            if page.count < pageSize { break }
            offset += pageSize
        } while offset < 5_000
        return list
    }

    func athleteProgress(
        for tournamentID: UUID
    ) async throws -> [ATHLTHTournamentAthleteProgress] {
        try await client.rpc(
            "athlth_tournament_participant_progress",
            params: ATHLTHTournamentIDParams(p_tournament: tournamentID)
        ).execute().value
    }

    func standings(for tournamentID: UUID) async throws
        -> [ATHLTHTournamentStandingRemote] {
        // Includes league and group-stage scores but never warmup or cup
        // rounds. Row-level security restricts the returned tournament.
        return try await client.rpc(
            "athlth_tournament_standings",
            params: ATHLTHTournamentStandingsParams(
                p_tournament: tournamentID, p_group: nil
            )
        ).execute().value
    }

    /// Inbox rooms belong only to current invited/accepted members.
    /// Declined or removed athletes must not retain a ghost conversation.
    func conversationTournamentIDs(userID: UUID) async throws -> Set<UUID> {
        var ids = Set<UUID>()
        var offset = 0
        repeat {
            let page: [ATHLTHTournamentInvitationID] = try await client
                .from("athlth_tournament_entries")
                .select("tournament_id")
                .eq("user_id", value: userID)
                .in("response", values: ["invited", "accepted"])
                .is("removed_at", value: nil)
                .range(from: offset, to: offset + 199)
                .execute().value
            ids.formUnion(page.map(\.tournamentID))
            if page.count < 200 { break }
            offset += page.count
        } while offset < 5_000
        return ids
    }

    func myTournamentIDs(userID: UUID) async throws -> Set<UUID> {
        // The club may have competitions visible to members. Arena's "Mine"
        // tab lists only events where this athlete is actually an entrant,
        // not every event visible through club membership.
        var ids = Set<UUID>()
        let pageSize = 250
        var offset = 0
        repeat {
            let page: [ATHLTHTournamentInvitationID] = try await client
                .from("athlth_tournament_entries")
                .select("tournament_id")
                .eq("user_id", value: userID)
                .neq("response", value: "declined")
                .range(from: offset, to: offset + pageSize - 1)
                .execute().value
            ids.formUnion(page.map(\.tournamentID))
            if page.count < pageSize { break }
            offset += pageSize
        } while offset < 5_000
        ids.formUnion(try await pendingReplacementTournamentIDs(userID: userID))
        return ids
    }

    private func pendingReplacementTournamentIDs(userID: UUID) async throws
        -> Set<UUID> {
        let records: [ATHLTHTournamentReplacementOfferID] = try await client
            .from("athlth_tournament_player_change")
            .select("tournament_id")
            .eq("new_player_id",value: userID)
            .eq("status",value: "pending")
            .limit(200)
            .execute().value
        return Set(records.map(\.tournamentID))
    }

    func pendingInvitationIDs(userID: UUID) async throws -> Set<UUID> {
        let pending: [ATHLTHTournamentInvitationID] = try await client
            .from("athlth_tournament_entries")
            .select("tournament_id")
            .eq("user_id", value: userID)
            .eq("response", value: "invited")
            .limit(500)
            .execute().value
        var ids = Set(pending.map(\.tournamentID))
        ids.formUnion(try await pendingReplacementTournamentIDs(userID: userID))
        return ids
    }

    /// Outstanding invitations sent by the organizer. Use actual entry
    /// responses rather than treating all inviting tournaments as pending.
    /// RLS remains authoritative; callers supply only their owned tournaments.
    func outgoingInvitationIDs(ownedTournamentIDs: [UUID]) async throws -> Set<UUID> {
        guard let owner = client.auth.currentUser?.id else {
            throw ATHLTHArenaCloudError.signInRequired
        }
        let ids = Array(Set(ownedTournamentIDs)).sorted { $0.uuidString < $1.uuidString }
        var result = Set<UUID>()
        for start in stride(from: 0, to: ids.count, by: 50) {
            let batch = Array(ids[start..<min(start + 50, ids.count)])
            let pageSize = 250
            var offset = 0
            while true {
                try Task.checkCancellation()
                guard client.auth.currentUser?.id == owner else { throw CancellationError() }
                let page: [ATHLTHTournamentInvitationID] = try await client
                    .from("athlth_tournament_entries")
                    .select("tournament_id")
                    .in("tournament_id", values: batch)
                    .neq("user_id", value: owner)
                    .eq("response", value: "invited")
                    .is("removed_at", value: nil)
                    .order("tournament_id")
                    .order("user_id")
                    .range(from: offset, to: offset + pageSize - 1)
                    .execute().value
                try Task.checkCancellation()
                guard client.auth.currentUser?.id == owner else { throw CancellationError() }
                result.formUnion(page.map(\.tournamentID))
                if page.count < pageSize || batch.allSatisfy({ result.contains($0) }) { break }
                offset += pageSize
            }
        }
        return result
    }

    func entries(for tournamentID: UUID) async throws
        -> [ATHLTHTournamentRemoteEntry] {
        return try await client.from("athlth_tournament_entries")
            .select()
            .eq("tournament_id", value: tournamentID)
            .order("seed")
            .limit(128)
            .execute().value
    }

    func matches(for tournamentID: UUID) async throws
        -> [ATHLTHTournamentRemoteMatch] {
        // The raw table is intentionally score-restricted. Always load
        // the server-filtered feed: other athletes' league scores remain
        // sealed until every match in that round is confirmed.
        return try await client
            .rpc("athlth_tournament_visible_matches",
                 params: ATHLTHTournamentIDParams(p_tournament: tournamentID))
            .execute().value
    }

    func athleteNames(for IDs: Set<UUID>) async throws -> [UUID: String] {
        guard !IDs.isEmpty else { return [:] }
        let records: [ATHLTHTournamentProfile] = try await client
            .from("social_profile_cards")
            .select("user_id,username,display_name")
            .in("user_id", values: Array(IDs))
            .limit(150)
            .execute().value
        return Dictionary(uniqueKeysWithValues:
            records.map { ($0.userID, $0.preferredName) }
        )
    }

    func clubSeasonScores(
        seasonID: UUID
    ) async throws -> [ATHLTHArenaSeasonStandingsRow] {
        return try await client.rpc(
            "athlth_tournament_season_scores",
            params: ATHLTHTournamentSeasonParams(p_season: seasonID)
        ).execute().value
    }

    func respond(tournamentID: UUID, accept: Bool) async throws {
        guard let owner = client.auth.currentUser?.id else { throw ATHLTHArenaCloudError.signInRequired }
        let desired = accept ? "accepted" : "declined"
        func confirmed() async throws -> Bool {
            let rows: [ATHLTHTournamentRemoteEntry] = try await client.from("athlth_tournament_entries")
                .select().eq("tournament_id", value: tournamentID)
                .eq("user_id", value: owner).limit(1).execute().value
            guard client.auth.currentUser?.id == owner, !Task.isCancelled else { throw CancellationError() }
            return ATHLTHTournamentRemoteEntry.confirmsInvitation(rows, tournamentID: tournamentID, owner: owner, desired: desired)
        }
        do {
            try await client.rpc(
                "athlth_tournament_respond",
                params: ATHLTHTournamentRespondParams(p_tournament: tournamentID, p_accept: accept)
            ).execute()
        } catch is CancellationError { throw CancellationError() }
        catch {
            guard try await confirmed() else { throw error }
        }
        guard try await confirmed() else { throw ATHLTHArenaCloudError.invitationAlreadyHandled }
        await MainActor.run {
            NotificationCenter.default.post(name: .athlthCompetitionInvitationConfirmed,
                object: nil, userInfo: ["owner": owner, "id": tournamentID, "kind": "tournament", "response": desired])
        }
    }

    func withdrawInvitation(
        tournamentID: UUID, athleteID: UUID
    ) async throws {
        try await client.rpc(
            "athlth_tournament_withdraw_invite",
            params: ATHLTHTournamentWithdrawParams(
                p_tournament: tournamentID, p_athlete: athleteID
            )
        ).execute()
    }

    func cancelUnstarted(tournamentID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_cancel",
            params: ATHLTHTournamentIDParams(p_tournament: tournamentID)
        ).execute()
    }

    func finishReplacement(tournamentID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_finish_replacement",
            params: ATHLTHTournamentIDParams(p_tournament: tournamentID)
        ).execute()
    }

    func publishCompletedToFeed(tournamentID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_publish_feed",
            params: ATHLTHTournamentIDParams(p_tournament: tournamentID)
        ).execute()
    }

    func start(tournamentID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_start",
            params: ATHLTHTournamentIDParams(p_tournament: tournamentID)
        ).execute()
    }

    func propose(
        matchID: UUID, homeScore: Double, awayScore: Double,
        evidence: String
    ) async throws {
        guard homeScore.isFinite, awayScore.isFinite,
              homeScore >= 0, awayScore >= 0 else {
            throw ATHLTHTournamentEngineError.invalidApprovers
        }
        try await client.rpc(
            "athlth_tournament_propose_result",
            params: ATHLTHTournamentProposalParams(
                p_match: matchID,
                p_home_score: homeScore,
                p_away_score: awayScore,
                p_evidence: String(evidence.prefix(400))
            )
        ).execute()
    }

    func extendDeadline(matchID: UUID, until date: Date) async throws {
        let stamp = ISO8601DateFormatter().string(from: date)
        try await client.rpc(
            "athlth_tournament_extend_deadline",
            params: ATHLTHTournamentDeadlineParams(
                p_match: matchID, p_deadline: stamp
            )
        ).execute()
    }

    func confirm(matchID: UUID, approved: Bool) async throws {
        try await client.rpc(
            "athlth_tournament_confirm_result",
            params: ATHLTHTournamentConfirmParams(
                p_match: matchID, p_confirm: approved
            )
        ).execute()
    }
}
