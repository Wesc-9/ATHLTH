import Foundation
import Supabase

enum ATHLTHCompetitionExerciseRegistrationError: LocalizedError {
    case rejected(status: Int, code: String?)
    case invalidReceipt

    var errorDescription: String? {
        switch self {
        case .invalidReceipt:
            return ATHLTHLocalization.choose(english: "The competition server did not confirm the exercise's identity. Try again.", norwegian: "Konkurranseserveren bekreftet ikke øvelsens identitet. Prøv igjen.")
        case let .rejected(status, code):
            switch status {
            case 401, 403: return ATHLTHLocalization.choose(english: "Your session has expired or you do not have access. Sign in again.", norwegian: "Økten din er utløpt eller du mangler tilgang. Logg inn på nytt.")
            case 409: return ATHLTHLocalization.choose(english: "This exercise is not open for competitions yet. Choose another one.", norwegian: "Denne øvelsen er ikke åpnet for konkurranser ennå. Velg en annen.")
            case 422:
                if code == "measurement_type" {
                    return ATHLTHLocalization.choose(english: "The exercise requires a different result measurement. Choose another exercise or a supported target.", norwegian: "Øvelsen krever en annen resultatmåling. Velg en annen øvelse eller et støttet mål.")
                }
                return ATHLTHLocalization.choose(english: "The exercise is not approved for competition yet. Try another exercise.", norwegian: "Øvelsen er ikke godkjent for konkurranse ennå. Prøv en annen øvelse.")
            case 429: return ATHLTHLocalization.choose(english: "Too many requests. Try again in a moment.", norwegian: "For mange forespørsler. Prøv igjen om litt.")
            case 500...599: return ATHLTHLocalization.choose(english: "The competition server could not confirm the exercise right now. Try again.", norwegian: "Konkurranseserveren kunne ikke bekrefte øvelsen akkurat nå. Prøv igjen.")
            default: return ATHLTHLocalization.choose(english: "The competition server rejected the entry. Try again.", norwegian: "Konkurranseserveren avviste registreringen. Prøv igjen.")
            }
        }
    }

    static func message(for error: Error) -> String {
        if let registration = error as? Self {
            return registration.errorDescription ?? ATHLTHLocalization.choose(english: "Could not confirm the exercise.", norwegian: "Kunne ikke bekrefte øvelsen.")
        }
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return ATHLTHLocalization.choose(english: "You are not connected to the internet. Try again when you are back online.", norwegian: "Du er ikke tilkoblet internett. Prøv igjen når forbindelsen er tilbake.")
            case .timedOut:
                return ATHLTHLocalization.choose(english: "The registration took too long. Try again.", norwegian: "Registreringen tok for lang tid. Prøv igjen.")
            default: break
            }
        }
        return ATHLTHLocalization.choose(english: "Could not confirm the exercise. Check that you are signed in and try again.", norwegian: "Kunne ikke bekrefte øvelsen. Kontroller at du er innlogget og prøv igjen.")
    }
}

struct ATHLTHTournamentExerciseCandidateRemote: Decodable, Identifiable {
    let id: UUID
    let tournamentID: UUID
    let exerciseID: UUID?
    let activityTemplateID: UUID?
    let suggestedBy: UUID
    let createdAt: Date
    let selectedPosition: Int?
    enum CodingKeys: String, CodingKey {
        case id
        case tournamentID = "tournament_id"
        case exerciseID = "exercise_id"
        case activityTemplateID = "activity_template_id"
        case suggestedBy = "suggested_by"
        case createdAt = "created_at"
        case selectedPosition = "selected_position"
    }
    var lookupID: UUID { activityTemplateID ?? exerciseID ?? id }
}

struct ATHLTHTournamentActivityTemplateRemote: Decodable, Identifiable {
    let id: UUID
    let title: String
    let activityType: ATHLTHTournamentActivity
    let metric: String?
    let targetValue: Double?
    var slug: String? = nil
    enum CodingKeys: String, CodingKey {
        case id,title,metric,slug
        case activityType = "activity_type"
        case targetValue = "target_value"
    }

    var competitionSelection: ATHLTHTournamentExerciseSearchResult {
        ATHLTHTournamentExerciseSearchResult(id: id, name: title,
            isActivityTemplate: true, metric: metric ?? "", activity: activityType,
            targetValue: targetValue, slug: slug)
    }
}

struct ATHLTHTournamentExerciseSearchResult: Identifiable {
    let id: UUID
    let name: String
    let isActivityTemplate: Bool
    var metric: String = "repetitions"
    var activity: ATHLTHTournamentActivity = .strength
    var targetValue: Double? = nil
    var slug: String? = nil

    /// Presets are immutable server-backed entries, not editable measure drafts.
    var canCustomizeMeasure: Bool { !isActivityTemplate && activity == .strength }

    var hasSupportedMetric: Bool {
        switch metric {
        case "distance", "duration":
            return (activity == .running || activity == .walking) &&
                targetValue.map { $0.isFinite && $0 > 0 } == true
        case "repetitions", "time":
            return activity == .strength
        default:
            return false
        }
    }

    var resultDescription: String {
        switch metric {
        case "distance":
            guard let targetValue, targetValue.isFinite, targetValue > 0 else { return ATHLTHLocalization.choose(english: "Unknown distance target", norwegian: "Ukjent distansemål") }
            let distance = targetValue >= 1000
                ? (targetValue / 1000).formatted(.number.precision(.fractionLength(0...2))) + " km"
                : targetValue.formatted() + " m"
            return ATHLTHLocalization.choose(english: "Fastest time · ", norwegian: "Raskest tid · ") + distance
        case "duration":
            guard let targetValue, targetValue.isFinite, targetValue > 0 else { return ATHLTHLocalization.choose(english: "Unknown time target", norwegian: "Ukjent tidsmål") }
            let duration = targetValue.truncatingRemainder(dividingBy: 60) == 0
                ? (targetValue / 60).formatted() + " min"
                : targetValue.formatted() + ATHLTHLocalization.choose(english: " sec", norwegian: " sek")
            return ATHLTHLocalization.choose(english: "Longest distance · ", norwegian: "Lengst distanse · ") + duration
        case "repetitions": return ATHLTHLocalization.choose(english: "Most repetitions", norwegian: "Flest repetisjoner")
        case "time": return ATHLTHLocalization.choose(english: "Longest hold", norwegian: "Lengst holdetid")
        default: return ATHLTHLocalization.choose(english: "Result target not available", norwegian: "Resultatmål ikke tilgjengelig")
        }
    }
}

struct ATHLTHTournamentRuleProposalRemote: Decodable, Identifiable {
    let id: UUID
    let tournamentID: UUID
    let proposerID: UUID
    let allowedActivities: [ATHLTHTournamentActivity]
    let cadenceDays: Int
    let completionHours: Int
    let rotationMode: ATHLTHTournamentRotationMode
    let restWeekdays: [Int]
    let proofMode: ATHLTHTournamentProofMode
    let winPoints: Int
    let drawPoints: Int
    let publicResults: Bool
    let allowExtensions: Bool
    let createdAt: Date
    enum CodingKeys: String, CodingKey {
        case id
        case tournamentID = "tournament_id"
        case proposerID = "proposer_id"
        case allowedActivities = "allowed_activities"
        case cadenceDays = "cadence_days"
        case completionHours = "completion_hours"
        case rotationMode = "rotation_mode"
        case restWeekdays = "rest_weekdays"
        case proofMode = "proof_mode"
        case winPoints = "win_points"
        case drawPoints = "draw_points"
        case publicResults = "public_results"
        case allowExtensions = "allow_extensions"
        case createdAt = "created_at"
    }
}

struct ATHLTHTournamentRuleVoteRemote: Decodable {
    let proposalID: UUID
    let voterID: UUID
    enum CodingKeys: String, CodingKey {
        case proposalID = "proposal_id"
        case voterID = "voter_id"
    }
}

private struct ATHLTHTournamentProposeRulesParams: Encodable {
    let p_tournament: UUID
    let p_allowed_activities: [String]
    let p_cadence_days: Int
    let p_completion_hours: Int
    let p_rotation_mode: String
    let p_rest_weekdays: [Int]
    let p_proof_mode: String
    let p_win_points: Int
    let p_draw_points: Int
    let p_public_results: Bool
    let p_allow_extensions: Bool
}

private struct ATHLTHTournamentVoteRulesParams: Encodable {
    let p_proposal: UUID
}

private struct ATHLTHTournamentSuggestActivityParams: Encodable {
    let p_tournament: UUID
    let p_template: UUID
}

struct ATHLTHTournamentExerciseVoteRemote: Decodable {
    let candidateID: UUID
    let voterID: UUID
    enum CodingKeys: String, CodingKey {
        case candidateID = "candidate_id"
        case voterID = "voter_id"
    }
}

struct ATHLTHTournamentLobbyMessageRemote: Decodable, Identifiable {
    let id: UUID
    /// Nil identifies trusted, server-generated competition updates.
    let authorID: UUID?
    let content: String
    let kind: String
    let createdAt: Date
    enum CodingKeys: String, CodingKey {
        case id,content,kind
        case authorID = "author_id"
        case createdAt = "created_at"
    }
}

struct ATHLTHTournamentPlayerChangeRemote: Decodable, Identifiable {
    let id: UUID
    let tournamentID: UUID
    let oldPlayerID: UUID
    let newPlayerID: UUID
    let initiatedBy: UUID
    let status: String
    let newPlayerAccepted: Bool
    let requiresApproval: Bool
    let createdAt: Date
    let appliedAt: Date?
    enum CodingKeys: String, CodingKey {
        case id,status
        case tournamentID = "tournament_id"
        case oldPlayerID = "old_player_id"
        case newPlayerID = "new_player_id"
        case initiatedBy = "initiated_by"
        case newPlayerAccepted = "new_player_accepted"
        case requiresApproval = "requires_approval"
        case createdAt = "created_at"
        case appliedAt = "applied_at"
    }
}

struct ATHLTHTournamentPlayerChangeVoteRemote: Decodable {
    let requestID: UUID
    let voterID: UUID
    let approved: Bool
    enum CodingKeys: String, CodingKey {
        case requestID = "request_id"
        case voterID = "voter_id"
        case approved
    }
}

struct ATHLTHTournamentLibraryExerciseRemote: Decodable, Identifiable {
    let id: UUID
    let name: String
    let competitionHoldOnly: Bool

    enum CodingKeys: String, CodingKey {
        case id, name
        case competitionHoldOnly = "competition_hold_only"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        competitionHoldOnly = try values.decodeIfPresent(Bool.self, forKey: .competitionHoldOnly) ?? false
    }

    /// Hold-only catalog rows are timed competitions. Repetition is the
    /// default for every other published strength exercise.
    var competitionSelection: ATHLTHTournamentExerciseSearchResult {
        ATHLTHTournamentExerciseSearchResult(
            id: id, name: name, isActivityTemplate: false,
            metric: competitionHoldOnly ? "time" : "repetitions"
        )
    }
}

struct ATHLTHTournamentMatchExerciseRemote: Decodable, Identifiable {
    let id: UUID
    let matchID: UUID
    let candidateID: UUID
    let position: Int
    let deadlineAt: Date
    let scheduledAt: Date
    let state: String
    let winnerID: UUID?
    enum CodingKeys: String, CodingKey {
        case id,position,state
        case matchID = "match_id"
        case candidateID = "candidate_id"
        case deadlineAt = "deadline_at"
        case scheduledAt = "scheduled_at"
        case winnerID = "winner_id"
    }
}

struct ATHLTHTournamentExerciseCompletionRemote: Decodable {
    let matchExerciseID: UUID
    let userID: UUID
    let submittedAt: Date
    let reviewStatus: String
    let measuredScore: Double?
    let autoApproved: Bool?
    enum CodingKeys: String, CodingKey {
        case reviewStatus = "review_status"
        case measuredScore = "measured_score"
        case autoApproved = "auto_approved"
        case matchExerciseID = "match_exercise_id"
        case userID = "user_id"
        case submittedAt = "submitted_at"
    }
}

private struct ATHLTHTournamentSuggestParams: Encodable {
    let p_tournament: UUID
    let p_exercise: UUID
}
private struct ATHLTHTournamentVoteParams: Encodable {
    let p_candidate: UUID
    let p_voted: Bool
}
private struct ATHLTHTournamentReadyParams: Encodable {
    let p_tournament: UUID
    let p_ready: Bool
}
private struct ATHLTHTournamentMessageParams: Encodable {
    let p_tournament: UUID
    let p_content: String
    let p_announcement: Bool
}
private struct ATHLTHTournamentForfeitParams: Encodable {
    let p_tournament: UUID
    let p_player: UUID
}
private struct ATHLTHTournamentChangeParams: Encodable {
    let p_tournament: UUID
    let p_old: UUID
    let p_new: UUID
}
private struct ATHLTHTournamentRespondChangeParams: Encodable {
    let p_request: UUID
    let p_accept: Bool
}
private struct ATHLTHTournamentVoteChangeParams: Encodable {
    let p_request: UUID
    let p_approve: Bool
}
private struct ATHLTHTournamentExerciseAttemptParams: Encodable {
    let p_match_exercise: UUID
    let p_evidence_note: String
    let p_source_workout: UUID?
    enum CodingKeys: String, CodingKey {
        case p_match_exercise,p_evidence_note,p_source_workout
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(p_match_exercise,forKey: .p_match_exercise)
        try values.encode(p_evidence_note,forKey: .p_evidence_note)
        try values.encode(p_source_workout,forKey: .p_source_workout)
    }
}

private struct ATHLTHTournamentVisibleExerciseParams: Encodable {
    let p_matches: [UUID]
}

private struct ATHLTHTournamentExerciseDeadlineParams: Encodable {
    let p_match_exercise: UUID
    let p_deadline: String
}

private struct ATHLTHTournamentReviewExerciseParams: Encodable {
    let p_match_exercise: UUID
    let p_athlete: UUID
    let p_approve: Bool
}

struct ATHLTHTournamentInviteRequestRemote: Decodable, Identifiable {
    let id: UUID
    let tournamentID: UUID
    let nomineeID: UUID
    let proposerID: UUID
    let state: String
    let createdAt: Date
    enum CodingKeys: String, CodingKey {
        case id,state
        case tournamentID = "tournament_id"
        case nomineeID = "nominee_id"
        case proposerID = "proposer_id"
        case createdAt = "created_at"
    }
}

private struct ATHLTHTournamentProposeInviteParams: Encodable {
    let p_tournament: UUID
    let p_nominee: UUID
}
private struct ATHLTHTournamentReviewInviteParams: Encodable {
    let p_request: UUID
    let p_approved: Bool
}

struct ATHLTHTournamentLobbyCloudService {
    private let client = SupabaseEnvironment.client

    func inviteRequests(tournamentID: UUID) async throws
      -> [ATHLTHTournamentInviteRequestRemote] {
        try await client.from("athlth_tournament_invite_requests")
            .select("id,tournament_id,nominee_id,proposer_id,state,created_at")
            .eq("tournament_id", value: tournamentID)
            .order("created_at", ascending: false)
            .limit(100).execute().value
    }

    func proposeInvite(tournamentID: UUID, nomineeID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_propose_invite",
            params: ATHLTHTournamentProposeInviteParams(
                p_tournament: tournamentID, p_nominee: nomineeID
            )
        ).execute()
    }

    func reviewInvite(requestID: UUID, approved: Bool) async throws {
        try await client.rpc(
            "athlth_tournament_review_invite",
            params: ATHLTHTournamentReviewInviteParams(
                p_request: requestID, p_approved: approved
            )
        ).execute()
    }

    func candidates(tournamentID: UUID) async throws
      -> [ATHLTHTournamentExerciseCandidateRemote] {
        try await client.from("athlth_tournament_exercise_candidates")
          .select("id,tournament_id,exercise_id,activity_template_id,suggested_by,created_at,selected_position")
          .eq("tournament_id", value: tournamentID)
          .order("created_at")
          .limit(500).execute().value
    }

    func exerciseVotes(tournamentID: UUID) async throws
      -> [ATHLTHTournamentExerciseVoteRemote] {
        try await client.from("athlth_tournament_exercise_votes")
          .select("candidate_id,voter_id")
          .eq("tournament_id", value: tournamentID)
          .limit(2500).execute().value
    }

    func exerciseNames(ids: Set<UUID>) async throws
      -> [UUID: String] {
        guard !ids.isEmpty else { return [:] }
        let list: [ATHLTHTournamentLibraryExerciseRemote] = try await client
          .from("exercise_catalog").select("id,name")
          .in("id",values: Array(ids)).limit(500).execute().value
        return Dictionary(uniqueKeysWithValues: list.map { ($0.id,$0.name) })
    }

    func searchExercises(_ query: String) async throws
      -> [ATHLTHTournamentLibraryExerciseRemote] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return [] }
        return try await client.from("exercise_catalog")
          .select("id,name,competition_hold_only")
          .eq("is_published",value: true)
          .in("category", values: ["strength", "core", "strength-endurance", "carry", "conditioning"])
          .ilike("name",pattern: "%\(q)%")
          .order("name")
          .limit(100).execute().value
    }

    /// Register one source-backed identity before it enters a competition.
    /// No client-generated names, private exercises or invented IDs are accepted.
    func registerCompetitionExercise(id: UUID, source: String,
                                     sourceIdentifier: String, holdOnly: Bool = false) async throws {
        struct Registration: Encodable {
            let id: UUID
            let source: String
            let sourceIdentifier: String
            let holdOnly: Bool
        }
        struct Receipt: Decodable { let id: UUID }
        struct Rejection: Decodable { let code: String? }
        let session = try await client.auth.session
        var request = URLRequest(url: SupabaseEnvironment.projectURL
            .appendingPathComponent("functions/v1/register-competition-exercise"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("Bearer " + session.accessToken, forHTTPHeaderField: "Authorization")
        request.setValue(SupabaseEnvironment.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Registration(
            id: id, source: source, sourceIdentifier: sourceIdentifier, holdOnly: holdOnly))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ATHLTHCompetitionExerciseRegistrationError.invalidReceipt
        }
        guard (200..<300).contains(http.statusCode) else {
            let rejection = try? JSONDecoder().decode(Rejection.self, from: data)
            throw ATHLTHCompetitionExerciseRegistrationError.rejected(status: http.statusCode, code: rejection?.code)
        }
        guard let receipt = try? JSONDecoder().decode(Receipt.self, from: data), receipt.id == id else {
            throw ATHLTHCompetitionExerciseRegistrationError.invalidReceipt
        }
    }

    func searchCompetitionExercises(
        _ query: String,
        allowed: [ATHLTHTournamentActivity],
        browse: Bool = false,
        templatesOnly: Bool? = nil
    ) async throws -> [ATHLTHTournamentExerciseSearchResult] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let operationalActivities = allowed.filter(\.isAvailableForCreation)
        guard !operationalActivities.isEmpty, clean.count >= 2 || (browse && clean.isEmpty) else { return [] }
        // Browsing is explicit and bounded. The existing lobby's search-only
        // callers retain their previous minimum query length.
        var result: [ATHLTHTournamentExerciseSearchResult] = []
        if templatesOnly != false {
        let base = client.from("athlth_tournament_activity_templates")
            .select("id,title,activity_type,metric,target_value")
            .eq("is_active", value: true)
            // Targets that users have chosen are not presets for others.
            .filter("slug", operator: "not.like", value: "custom-%")
            .in("activity_type", values: operationalActivities.map(\.rawValue))
        let presets: [ATHLTHTournamentActivityTemplateRemote]
        if clean.isEmpty {
            presets = try await base.order("title").limit(40).execute().value
        } else {
            presets = try await base.ilike("title", pattern: "%\(clean)%")
                .order("title").limit(40).execute().value
        }
        result = presets.map(\.competitionSelection)
        }
        if templatesOnly != true && operationalActivities.contains(.strength) {
            let exercises: [ATHLTHTournamentLibraryExerciseRemote]
            if clean.isEmpty {
                exercises = try await client.from("exercise_catalog")
                    .select("id,name,competition_hold_only")
                    .eq("is_published", value: true)
                    .in("category", values: ["strength", "core", "strength-endurance", "carry", "conditioning"])
                    .order("name").limit(200).execute().value
            } else {
                var matches = try await searchExercises(clean)
                // The catalog includes English exercise titles.
                let aliases = ["roing": "row", "romaskin": "row", "knebøy": "squat",
                               "benkpress": "bench press", "markløft": "deadlift",
                               "armheving": "push up", "utfall": "lunge",
                               "iron grip": "jerngrep"]
                if matches.isEmpty, let alias = aliases[clean.lowercased()] {
                    matches = try await searchExercises(alias)
                }
                exercises = matches
            }
            result += exercises.map(\.competitionSelection)
        }
        return result
    }

    /// Restore identity, fixed result metric and target in one bounded lookup.
    /// A template ID must never be mistaken for a library exercise ID.
    func competitionExerciseDetails(ids: [UUID]) async throws -> [ATHLTHTournamentExerciseSearchResult] {
        guard !ids.isEmpty else { return [] }
        let templates: [ATHLTHTournamentActivityTemplateRemote] = try await client
            .from("athlth_tournament_activity_templates").select("id,title,activity_type,metric,target_value,slug")
            .in("id", values: ids).limit(500).execute().value
        let remaining = Array(Set(ids).subtracting(templates.map(\.id)))
        let catalog: [ATHLTHTournamentLibraryExerciseRemote]
        if remaining.isEmpty {
            catalog = []
        } else {
            catalog = try await client.from("exercise_catalog")
                .select("id,name,competition_hold_only")
                .in("id", values: remaining).limit(500).execute().value
        }
        return templates.map(\.competitionSelection) + catalog.map(\.competitionSelection)
    }

    /// Stores a running or walking target chosen by the user, or returns the
    /// identical one that already exists.
    func competitionCardioTarget(_ target: ATHLTHCompetitionCardioTarget) async throws
      -> ATHLTHTournamentExerciseSearchResult {
        struct Parameters: Encodable {
            let p_activity: String
            let p_treadmill: Bool
            let p_metric: String
            let p_target: Int
        }
        let id: UUID = try await client.rpc("athlth_competition_cardio_target", params: Parameters(
            p_activity: target.activity.rawValue, p_treadmill: target.treadmill,
            p_metric: target.metric.rawValue, p_target: target.value)).execute().value
        guard let detail = try await competitionExerciseDetails(ids: [id]).first else {
            throw URLError(.badServerResponse)
        }
        return detail
    }

    func exerciseActivities(ids: [UUID]) async throws -> [UUID: ATHLTHTournamentActivity] {
        guard !ids.isEmpty else { return [:] }
        let templates: [ATHLTHTournamentActivityTemplateRemote] = try await client
            .from("athlth_tournament_activity_templates").select("id,title,activity_type,metric")
            .in("id", values: ids).limit(500).execute().value
        var result = Dictionary(uniqueKeysWithValues: templates.map { ($0.id, $0.activityType) })
        let remaining = Set(ids).subtracting(templates.map(\.id))
        let catalog = try await exerciseNames(ids: remaining)
        for id in catalog.keys { result[id] = .strength }
        return result
    }

    func exerciseMetrics(ids: [UUID]) async throws -> [UUID: String] {
        guard !ids.isEmpty else { return [:] }
        let list: [ATHLTHTournamentActivityTemplateRemote] = try await client
            .from("athlth_tournament_activity_templates").select("id,title,activity_type,metric")
            .in("id", values: ids).limit(500).execute().value
        var metrics = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.metric ?? "repetitions") })
        let remaining = Array(Set(ids).subtracting(metrics.keys))
        guard !remaining.isEmpty else { return metrics }
        // Catalog holds are not activity templates. Their result is time.
        let holds: [ATHLTHTournamentLibraryExerciseRemote] = try await client
            .from("exercise_catalog").select("id,name,competition_hold_only")
            .in("id", values: remaining)
            .eq("competition_hold_only", value: true)
            .limit(500).execute().value
        for hold in holds { metrics[hold.id] = "time" }
        return metrics
    }

    func candidateNames(
        _ candidates: [ATHLTHTournamentExerciseCandidateRemote]
    ) async throws -> [UUID: String] {
        let catalogIds = Set(candidates.compactMap(\.exerciseID))
        let presetIDs = Array(Set(candidates.compactMap(\.activityTemplateID)))
        var titles = try await exerciseNames(ids: catalogIds)
        if !presetIDs.isEmpty {
            let templates: [ATHLTHTournamentActivityTemplateRemote] = try await client
                .from("athlth_tournament_activity_templates")
                .select("id,title,activity_type")
                .in("id",values: presetIDs)
                .limit(500).execute().value
            for template in templates {
                titles[template.id] = template.title
            }
        }
        return titles
    }

    func suggestTemplate(tournamentID: UUID, templateID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_suggest_activity_template",
            params: ATHLTHTournamentSuggestActivityParams(
                p_tournament: tournamentID,p_template: templateID
            )
        ).execute()
    }

    func ruleProposals(tournamentID: UUID) async throws
      -> [ATHLTHTournamentRuleProposalRemote] {
        try await client.from("athlth_tournament_rule_proposals")
            .select("id,tournament_id,proposer_id,allowed_activities,cadence_days,completion_hours,rotation_mode,rest_weekdays,proof_mode,win_points,draw_points,public_results,allow_extensions,created_at")
            .eq("tournament_id",value: tournamentID)
            .order("created_at")
            .limit(16).execute().value
    }

    func ruleVotes(tournamentID: UUID) async throws
      -> [ATHLTHTournamentRuleVoteRemote] {
        try await client.from("athlth_tournament_rule_votes")
            .select("proposal_id,voter_id")
            .eq("tournament_id",value: tournamentID)
            .limit(128).execute().value
    }

    func proposeRules(
        tournamentID: UUID,
        activities: [ATHLTHTournamentActivity],
        cadenceDays: Int,
        completionHours: Int,
        rotation: ATHLTHTournamentRotationMode,
        restDays: [Int],
        proof: ATHLTHTournamentProofMode,
        winPoints: Int,
        drawPoints: Int,
        publicResults: Bool,
        allowExtensions: Bool
    ) async throws {
        try await client.rpc("athlth_tournament_propose_all_rules",
            params: ATHLTHTournamentProposeRulesParams(
                p_tournament: tournamentID,
                p_allowed_activities: activities.map(\.rawValue),
                p_cadence_days: cadenceDays,
                p_completion_hours: completionHours,
                p_rotation_mode: rotation.rawValue,
                p_rest_weekdays: restDays,
                p_proof_mode: proof.rawValue,
                p_win_points: winPoints,
                p_draw_points: drawPoints,
                p_public_results: publicResults,
                p_allow_extensions: allowExtensions
            )
        ).execute()
    }

    func voteRules(proposalID: UUID) async throws {
        try await client.rpc("athlth_tournament_vote_rules",
            params: ATHLTHTournamentVoteRulesParams(p_proposal: proposalID)
        ).execute()
    }

    func suggest(tournamentID: UUID, exerciseID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_suggest_exercise",
            params: ATHLTHTournamentSuggestParams(
                p_tournament: tournamentID,p_exercise: exerciseID)
        ).execute()
    }

    func vote(candidateID: UUID, selected: Bool) async throws {
        try await client.rpc("athlth_tournament_vote_exercise",
            params: ATHLTHTournamentVoteParams(
                p_candidate: candidateID,p_voted: selected)
        ).execute()
    }

    func finalize(tournamentID: UUID) async throws {
        try await client.rpc("athlth_tournament_finalize_exercises",
          params: ATHLTHTournamentIDParamsPublic(p_tournament: tournamentID)
        ).execute()
    }

    func extendBallot(tournamentID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_extend_ballot",
            params: ATHLTHTournamentIDParamsPublic(
                p_tournament: tournamentID
            )
        ).execute()
    }

    func acceptFinalRules(tournamentID: UUID) async throws {
        try await client.rpc(
            "athlth_tournament_acknowledge_rules",
            params: ATHLTHTournamentIDParamsPublic(
                p_tournament: tournamentID
            )
        ).execute()
    }

    func ready(tournamentID: UUID, value: Bool) async throws {
        try await client.rpc("athlth_tournament_set_ready",
          params: ATHLTHTournamentReadyParams(
            p_tournament: tournamentID,p_ready: value)
        ).execute()
    }

    func messages(tournamentID: UUID) async throws
      -> [ATHLTHTournamentLobbyMessageRemote] {
        let rows: [ATHLTHTournamentLobbyMessageRemote] = try await client
          .from("athlth_tournament_lobby_messages")
          .select("id,author_id,content,kind,created_at")
          .eq("tournament_id",value: tournamentID)
          .order("created_at",ascending: false)
          .limit(80).execute().value
        return Array(rows.reversed())
    }

    func sendMessage(tournamentID: UUID,text: String,
                     announcement: Bool = false) async throws {
        try await client.rpc(
          "athlth_tournament_send_lobby_message",
          params: ATHLTHTournamentMessageParams(
            p_tournament: tournamentID,
            p_content: text,p_announcement: announcement)
        ).execute()
    }

    func playerChanges(tournamentID: UUID) async throws
      -> [ATHLTHTournamentPlayerChangeRemote] {
        try await client.from("athlth_tournament_player_change")
          .select("id,tournament_id,old_player_id,new_player_id,initiated_by,status,new_player_accepted,requires_approval,created_at,applied_at")
          .eq("tournament_id",value: tournamentID)
          .order("created_at",ascending: false).limit(60).execute().value
    }

    func changeVotes(requestIDs: [UUID]) async throws
      -> [ATHLTHTournamentPlayerChangeVoteRemote] {
        guard !requestIDs.isEmpty else { return [] }
        return try await client.from("athlth_tournament_player_change_votes")
          .select("request_id,voter_id,approved")
          .in("request_id",values: requestIDs)
          .limit(2000).execute().value
    }

    func forfeit(tournamentID: UUID,playerID: UUID) async throws {
        try await client.rpc("athlth_tournament_forfeit_player",
          params: ATHLTHTournamentForfeitParams(
            p_tournament: tournamentID,p_player: playerID)
        ).execute()
    }

    func requestReplacement(tournamentID: UUID,
                            oldID: UUID,newID: UUID) async throws {
        try await client.rpc("athlth_tournament_request_replacement",
          params: ATHLTHTournamentChangeParams(
            p_tournament: tournamentID,p_old: oldID,p_new: newID)
        ).execute()
    }

    func respondReplacement(requestID: UUID,accept: Bool) async throws {
        try await client.rpc("athlth_tournament_respond_replacement",
          params: ATHLTHTournamentRespondChangeParams(
            p_request: requestID,p_accept: accept)
        ).execute()
    }

    func voteReplacement(requestID: UUID,approve: Bool) async throws {
        try await client.rpc("athlth_tournament_vote_replacement",
          params: ATHLTHTournamentVoteChangeParams(
            p_request: requestID,p_approve: approve)
        ).execute()
    }

    func matchExercises(matchIDs: [UUID]) async throws
      -> [ATHLTHTournamentMatchExerciseRemote] {
        guard !matchIDs.isEmpty else { return [] }
        var all: [ATHLTHTournamentMatchExerciseRemote] = []
        for start in stride(from: 0,to: matchIDs.count,by: 150) {
            let end = min(start + 150,matchIDs.count)
            let batch: [ATHLTHTournamentMatchExerciseRemote] = try await client
              .rpc("athlth_tournament_visible_match_exercises",
                   params: ATHLTHTournamentVisibleExerciseParams(
                       p_matches: Array(matchIDs[start..<end])
                   )).execute().value
            all.append(contentsOf: batch)
        }
        return all
    }

    func completions(slotIDs: [UUID]) async throws
      -> [ATHLTHTournamentExerciseCompletionRemote] {
        guard !slotIDs.isEmpty else { return [] }
        var all: [ATHLTHTournamentExerciseCompletionRemote] = []
        for start in stride(from: 0,to: slotIDs.count,by: 150) {
            let end = min(start + 150,slotIDs.count)
            let batch: [ATHLTHTournamentExerciseCompletionRemote] = try await client
              .from("athlth_tournament_exercise_completions")
              .select("match_exercise_id,user_id,submitted_at,review_status,measured_score,auto_approved")
              .in("match_exercise_id",values: Array(slotIDs[start..<end]))
              .limit(1000).execute().value
            all.append(contentsOf: batch)
        }
        return all
    }

    func setExerciseDeadline(
        slotID: UUID, deadline: Date
    ) async throws {
        try await client.rpc(
            "athlth_tournament_set_exercise_deadline",
            params: ATHLTHTournamentExerciseDeadlineParams(
                p_match_exercise: slotID,
                p_deadline: ISO8601DateFormatter().string(from: deadline)
            )
        ).execute()
    }

    func reviewExercise(slotID: UUID,
                        athleteID: UUID,
                        approve: Bool) async throws {
        try await client.rpc("athlth_tournament_review_exercise",
            params: ATHLTHTournamentReviewExerciseParams(
                p_match_exercise: slotID,
                p_athlete: athleteID,
                p_approve: approve
            )
        ).execute()
    }

    func submitManualStrength(slotID: UUID, attempts: [ATHLTHManualStrengthAttempt], evidence: String) async throws {
        struct Params: Encodable {
            let p_match_exercise: UUID
            let p_attempts: [ATHLTHManualStrengthAttempt]
            let p_evidence_note: String
        }
        try await client.rpc("athlth_tournament_submit_manual_strength", params: Params(
            p_match_exercise: slotID, p_attempts: attempts, p_evidence_note: evidence)).execute()
    }

    func submitMeasuredExercise(slotID: UUID, score: Double, evidence: String) async throws {
        struct Params: Encodable {
            let p_match_exercise: UUID
            let p_score: Double
            let p_evidence_note: String
        }
        try await client.rpc("athlth_tournament_submit_measured_exercise", params: Params(
            p_match_exercise: slotID, p_score: score, p_evidence_note: evidence)).execute()
    }

    func completeExercise(
        slotID: UUID, evidence: String, sourceWorkoutID: UUID? = nil
    ) async throws {
        try await client.rpc("athlth_tournament_complete_exercise",
          params: ATHLTHTournamentExerciseAttemptParams(
            p_match_exercise: slotID,p_evidence_note: evidence,
            p_source_workout: sourceWorkoutID)
        ).execute()
    }
}

/// Local to the lobby client. The older Cloud service keeps its own private
/// RPC request structs, and nothing in its public API needs to be exposed.
private struct ATHLTHTournamentIDParamsPublic: Encodable {
    let p_tournament: UUID
}
