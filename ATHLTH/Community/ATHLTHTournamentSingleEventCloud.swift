import Foundation
import Supabase

struct ATHLTHTournamentSingleEventResult: Decodable, Identifiable {
    let userID: UUID
    let progress: String
    let score: Double?
    let rank: Int?
    var id: UUID { userID }

    enum CodingKeys: String, CodingKey {
        case progress, score, rank
        case userID = "user_id"
    }

    var statusLabel: String {
        switch progress {
        case "finished": return ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")
        case "awaiting_review": return ATHLTHLocalization.choose(english: "Completed · awaiting approval", norwegian: "Gjennomført · avventer godkjenning")
        case "rejected": return ATHLTHLocalization.choose(english: "Must submit a new result", norwegian: "Må levere nytt resultat")
        case "not_ready": return ATHLTHLocalization.choose(english: "Not ready", norwegian: "Ikke klar")
        default: return ATHLTHLocalization.choose(english: "Waiting for the start", norwegian: "Venter på start")
        }
    }
}

struct ATHLTHTournamentEligibleWorkout: Decodable, Identifiable {
    let id: UUID
    let sourceWorkoutID: UUID?
    let startedAt: Date?
    let endedAt: Date?
    let distanceMeters: Double?
    let durationSeconds: Double?
    let volumeKilograms: Double?

    /// Only completed, identified workouts within the actual event window.
    /// This is a presentation filter; the server must still authorize results.
    func isWithinCompetitionWindow(after: Date, deadline: Date?, now: Date = Date()) -> Bool {
        guard sourceWorkoutID != nil, let startedAt, let endedAt,
              startedAt.timeIntervalSince1970.isFinite,
              endedAt.timeIntervalSince1970.isFinite,
              after.timeIntervalSince1970.isFinite,
              now.timeIntervalSince1970.isFinite,
              startedAt >= after, endedAt > startedAt, endedAt <= now else { return false }
        if let deadline {
            guard deadline.timeIntervalSince1970.isFinite, endedAt <= deadline else { return false }
        }
        return true
    }

    enum CodingKeys: String, CodingKey {
        case id
        case sourceWorkoutID = "source_workout_id"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case distanceMeters = "distance_meters"
        case durationSeconds = "duration_seconds"
        case volumeKilograms = "volume_kilograms"
    }
}

private struct ATHLTHTournamentSingleEventIDParams: Encodable {
    let p_tournament: UUID
}
private struct ATHLTHTournamentSingleEventSubmitParams: Encodable {
    let p_tournament: UUID
    let p_score: Double
    let p_laps: Int?
    let p_evidence: String
    let p_source_workout: UUID?
    private enum CodingKeys: String, CodingKey {
        case p_tournament,p_score,p_laps,p_evidence,p_source_workout
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(p_tournament, forKey: .p_tournament)
        try values.encode(p_score, forKey: .p_score)
        try values.encode(p_laps, forKey: .p_laps)
        try values.encode(p_evidence, forKey: .p_evidence)
        try values.encode(p_source_workout, forKey: .p_source_workout)
    }
}
private struct ATHLTHTournamentSingleEventReviewParams: Encodable {
    let p_tournament: UUID
    let p_athlete: UUID
    let p_approve: Bool
}

struct ATHLTHTournamentSingleEventCloud {
    private let client = SupabaseEnvironment.client

    func statuses(tournamentID: UUID) async throws
    -> [ATHLTHTournamentSingleEventResult] {
        try await client.rpc("athlth_tournament_single_event_status",
          params: ATHLTHTournamentSingleEventIDParams(
              p_tournament: tournamentID
          )).execute().value
    }

    func eligibleWorkouts(userID: UUID, after: Date)
    async throws -> [ATHLTHTournamentEligibleWorkout] {
        guard client.auth.currentUser?.id == userID else { return [] }
        let rows: [ATHLTHTournamentEligibleWorkout] = try await client.from("social_challenge_attempts")
            .select("id,source_workout_id,started_at,ended_at,distance_meters,duration_seconds,volume_kilograms")
            .eq("user_id", value: userID)
            .eq("verification", value: "athlth")
            .eq("is_eligible", value: true)
            .gte("started_at", value: ISO8601DateFormatter().string(from: after))
            .order("started_at", ascending: false)
            .limit(30).execute().value
        guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return [] }
        return rows.filter { $0.isWithinCompetitionWindow(after: after, deadline: nil) }
    }

    func submit(tournamentID: UUID, score: Double, laps: Int?,
                evidence: String, workoutID: UUID?) async throws {
        try await client.rpc(
          "athlth_tournament_single_event_submit",
          params: ATHLTHTournamentSingleEventSubmitParams(
            p_tournament: tournamentID,
            p_score: score, p_laps: laps,
            p_evidence: evidence,
            p_source_workout: workoutID
          )
        ).execute()
    }

    func review(tournamentID: UUID, athlete: UUID,
                approve: Bool) async throws {
        try await client.rpc(
          "athlth_tournament_single_event_review",
          params: ATHLTHTournamentSingleEventReviewParams(
            p_tournament: tournamentID, p_athlete: athlete,
            p_approve: approve
          )
        ).execute()
    }
}

struct ATHLTHSharedEventExerciseRow: Decodable, Identifiable {
    let candidateID: UUID
    let title: String
    let metric: String
    let targetValue: Double?
    let activity: String
    let sortOrder: Int
    let opensAt: Date?
    let deadlineAt: Date?
    let userID: UUID
    let progress: String
    let score: Double?
    let evidenceNote: String?
    var id: String { candidateID.uuidString + userID.uuidString }
    enum CodingKeys: String, CodingKey {
        case candidateID = "candidate_id"
        case title, metric, activity, progress, score
        case targetValue = "target_value"
        case sortOrder = "sort_order"
        case opensAt = "opens_at"
        case deadlineAt = "deadline_at"
        case userID = "user_id"
        case evidenceNote = "evidence_note"
    }
    var unit: String {
        ATHLTHCompetitionRaceRules.ScalarResultMetric(rawValue: metric)?.unit ?? ""
    }
    var instruction: String {
        switch metric {
        case "distance": ATHLTHLocalization.choose(english: "Lowest time wins · ", norwegian: "Lavest tid vinner · ") + (targetValue.map { $0.formatted() + " m" } ?? ATHLTHLocalization.choose(english: "agreed distance", norwegian: "avtalt distanse"))
        case "duration": ATHLTHLocalization.choose(english: "Longest distance wins · ", norwegian: "Lengst distanse vinner · ") + (targetValue.map { $0.formatted() + ATHLTHLocalization.choose(english: " sec", norwegian: " sek") } ?? ATHLTHLocalization.choose(english: "agreed time", norwegian: "avtalt tid"))
        case "time": ATHLTHLocalization.choose(english: "Longest time wins", norwegian: "Lengst tid vinner")
        case "fastest_time": ATHLTHLocalization.choose(english: "Shortest time wins", norwegian: "Kortest tid vinner")
        case "kilograms": ATHLTHLocalization.choose(english: "Highest weight wins", norwegian: "Høyeste vekt vinner")
        case "volume": ATHLTHLocalization.choose(english: "Highest training volume wins", norwegian: "Høyest treningsvolum vinner")
        case "ratio": ATHLTHLocalization.choose(english: "Highest relative strength wins", norwegian: "Høyest relativ styrke vinner")
        default: ATHLTHLocalization.choose(english: "Most repetitions wins", norwegian: "Flest repetisjoner vinner")
        }
    }
    var stateLabel: String {
        switch progress {
        case "submitted": ATHLTHLocalization.choose(english: "To approve", norwegian: "Til godkjenning")
        case "approved": ATHLTHLocalization.choose(english: "Approved", norwegian: "Godkjent")
        case "auto_approved": ATHLTHLocalization.choose(english: "Approved after the reply deadline", norwegian: "Godkjent etter svarfrist")
        case "rejected": ATHLTHLocalization.choose(english: "Must be submitted again", norwegian: "Må leveres på nytt")
        case "missed": ATHLTHLocalization.choose(english: "0 points · deadline passed", norwegian: "0 poeng · frist utløpt")
        default: ATHLTHLocalization.choose(english: "Not completed", norwegian: "Ikke gjennomført")
        }
    }
    /// Calculated only from official, accepted running results. The input
    /// score can be a manually reported result, not necessarily GPS data.
    var registeredRunningPace: Double? {
        guard activity == "running", ["approved", "auto_approved"].contains(progress) else { return nil }
        return Self.runningPace(metric: metric, target: targetValue, score: score)
    }

    static func runningPace(metric: String, target: Double?, score: Double?) -> Double? {
        guard let target, let score, target.isFinite, score.isFinite, target > 0, score > 0 else { return nil }
        let pace: Double
        switch metric {
        case "distance": pace = score / target * 1000
        case "duration": pace = target / score * 1000
        default: return nil
        }
        return pace.isFinite && (1...3600).contains(pace) ? pace : nil
    }

    var canSubmit: Bool {
        (progress == "pending" || progress == "rejected") &&
        opensAt.map { $0 <= Date() } == true && deadlineAt.map { $0 > Date() } == true
    }
    func accepts(_ score: Double) -> Bool {
        ATHLTHCompetitionRaceRules.ScalarResultMetric(rawValue: metric)?.accepts(score) == true
    }
}

private struct ATHLTHSharedEventSubmitParams: Encodable {
    let p_tournament: UUID
    let p_candidate: UUID
    let p_score: Double?
    let p_evidence: String
    let p_source_workout: UUID?
    enum CodingKeys: String, CodingKey {
        case p_tournament,p_candidate,p_score,p_evidence,p_source_workout
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_tournament, forKey: .p_tournament)
        try c.encode(p_candidate, forKey: .p_candidate)
        try c.encode(p_score, forKey: .p_score)
        try c.encode(p_evidence, forKey: .p_evidence)
        try c.encode(p_source_workout, forKey: .p_source_workout)
    }
}
private struct ATHLTHSharedManualStrengthParams: Encodable {
    let p_tournament: UUID
    let p_candidate: UUID
    let p_attempts: [ATHLTHManualStrengthAttempt]
    let p_evidence: String
}

/// Lightweight status; the actual photo is fetched only when requested.
struct ATHLTHManualDistanceReview: Decodable, Identifiable {
    let candidateID: UUID
    let athleteID: UUID
    let meters: Double
    let indoor: Bool
    let hasPhoto: Bool
    let approvedCount: Int
    let requiredCount: Int
    let canReview: Bool
    var id: String { candidateID.uuidString + athleteID.uuidString }
    enum CodingKeys: String, CodingKey {
        case candidateID = "candidate_id"
        case athleteID = "athlete_id"
        case meters, indoor
        case hasPhoto = "has_photo"
        case approvedCount = "approved_count"
        case requiredCount = "required_count"
        case canReview = "can_review"
    }
}

private struct ATHLTHManualDistanceSubmitParams: Encodable {
    let p_tournament: UUID
    let p_candidate: UUID
    let p_meters: Double
    let p_indoor: Bool
    let p_evidence: String
    let p_photo_base64: String?
    enum CodingKeys: String, CodingKey {
        case p_tournament, p_candidate, p_meters, p_indoor, p_evidence, p_photo_base64
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_tournament, forKey: .p_tournament)
        try c.encode(p_candidate, forKey: .p_candidate)
        try c.encode(p_meters, forKey: .p_meters)
        try c.encode(p_indoor, forKey: .p_indoor)
        try c.encode(p_evidence, forKey: .p_evidence)
        try c.encode(p_photo_base64, forKey: .p_photo_base64)
    }
}

private struct ATHLTHManualDistancePhotoParams: Encodable {
    let p_tournament: UUID
    let p_candidate: UUID
    let p_athlete: UUID
}

enum ATHLTHCompetitionManualDistancePolicy {
    static let maximumPhotoBytes = 120_000
    static func accepts(meters: Double, targetSeconds: Double?) -> Bool {
        guard let targetSeconds, targetSeconds.isFinite, targetSeconds > 0, targetSeconds <= 86_400,
              meters.isFinite, meters > 0, meters <= 500_000 else { return false }
        return meters <= targetSeconds * 60 / 3.6
    }
}

private struct ATHLTHSharedEventReviewParams: Encodable {
    let p_tournament: UUID
    let p_candidate: UUID
    let p_athlete: UUID
    let p_approve: Bool
}
extension ATHLTHTournamentSingleEventCloud {
    func sharedState(tournamentID: UUID) async throws -> [ATHLTHSharedEventExerciseRow] {
        try await client.rpc("athlth_shared_event_state",
            params: ATHLTHTournamentSingleEventIDParams(p_tournament: tournamentID)).execute().value
    }
    func submitShared(tournamentID: UUID, candidateID: UUID, score: Double?,
                      evidence: String, sourceWorkoutID: UUID?) async throws {
        try await client.rpc("athlth_shared_event_submit", params: ATHLTHSharedEventSubmitParams(
            p_tournament: tournamentID, p_candidate: candidateID, p_score: score,
            p_evidence: evidence, p_source_workout: sourceWorkoutID)).execute()
    }
    func manualDistanceReviewAvailable() async -> Bool {
        do {
            let available: Bool = try await client.rpc("athlth_manual_distance_review_available").execute().value
            return available
        } catch { return false }
    }

    func manualDistancePhotoAvailable() async -> Bool {
        do {
            let available: Bool = try await client.rpc("athlth_manual_distance_photo_available").execute().value
            return available
        } catch { return false }
    }

    func submitManualDistance(tournamentID: UUID, candidateID: UUID, meters: Double,
                              indoor: Bool, evidence: String, photo: Data?) async throws {
        guard photo.map({ $0.count <= ATHLTHCompetitionManualDistancePolicy.maximumPhotoBytes }) ?? true else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        if photo != nil, !(await manualDistancePhotoAvailable()) {
            throw NSError(domain: "ATHLTHCompetition", code: 7,
                userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "Photo proof is not available for approval yet.", norwegian: "Bildebevis er ikke tilgjengelig for godkjenning ennå.")])
        }
        // Do not retry with the legacy result endpoint. A missing server
        // capability must never result in automatic approval of a correction.
        try await client.rpc("athlth_shared_manual_distance_submit", params: ATHLTHManualDistanceSubmitParams(
            p_tournament: tournamentID, p_candidate: candidateID, p_meters: meters,
            p_indoor: indoor, p_evidence: evidence, p_photo_base64: photo?.base64EncodedString())).execute()
    }

    func manualDistanceReviews(tournamentID: UUID) async throws -> [ATHLTHManualDistanceReview] {
        try await client.rpc("athlth_shared_manual_distance_list",
            params: ATHLTHTournamentSingleEventIDParams(p_tournament: tournamentID)).execute().value
    }

    func manualDistancePhoto(tournamentID: UUID, candidateID: UUID, athleteID: UUID) async throws -> Data? {
        let base64: String? = try await client.rpc("athlth_shared_manual_distance_photo",
            params: ATHLTHManualDistancePhotoParams(p_tournament: tournamentID, p_candidate: candidateID, p_athlete: athleteID)).execute().value
        guard let base64, base64.count <= 160_000, let data = Data(base64Encoded: base64),
              data.count <= ATHLTHCompetitionManualDistancePolicy.maximumPhotoBytes else { return nil }
        return data
    }

    func submitManualStrength(tournamentID: UUID, candidateID: UUID,
                              attempts: [ATHLTHManualStrengthAttempt], evidence: String) async throws {
        try await client.rpc("athlth_shared_event_submit_manual_strength", params: ATHLTHSharedManualStrengthParams(
            p_tournament: tournamentID, p_candidate: candidateID, p_attempts: attempts,
            p_evidence: evidence)).execute()
    }

    func reviewShared(tournamentID: UUID, candidateID: UUID, athleteID: UUID, approve: Bool) async throws {
        try await client.rpc("athlth_shared_event_review", params: ATHLTHSharedEventReviewParams(
            p_tournament: tournamentID, p_candidate: candidateID, p_athlete: athleteID,
            p_approve: approve)).execute()
    }
}

struct ATHLTHCompetitionLocalTarget: Decodable, Identifiable {
    let targetID: UUID
    let candidateID: UUID
    let libraryExerciseID: UUID?
    let activity: String
    let metric: String
    let targetValue: Double?
    let opensAt: Date
    let deadlineAt: Date
    let progress: String
    var id: UUID { targetID }
    enum CodingKeys: String, CodingKey {
        case targetID = "target_id"
        case candidateID = "candidate_id"
        case libraryExerciseID = "library_exercise_id"
        case activity, metric, progress
        case targetValue = "target_value"
        case opensAt = "opens_at"
        case deadlineAt = "deadline_at"
    }
}
private struct ATHLTHCompetitionLocalTargetsParams: Encodable {
    let p_tournament: UUID
    let p_user: UUID
}
private struct ATHLTHCompetitionLocalSubmitParams: Encodable {
    let p_tournament: UUID
    let p_user: UUID
    let p_target: UUID
    let p_workout: UUID
    let p_score: Double
    let p_started: String
    let p_ended: String
}
extension ATHLTHTournamentSingleEventCloud {
    func localTargets(tournamentID: UUID, userID: UUID) async throws -> [ATHLTHCompetitionLocalTarget] {
        try await client.rpc("athlth_competition_local_targets", params: ATHLTHCompetitionLocalTargetsParams(
            p_tournament: tournamentID, p_user: userID)).execute().value
    }
    func submitLocal(tournamentID: UUID, userID: UUID, targetID: UUID, workoutID: UUID,
                     score: Double, started: Date, ended: Date) async throws -> Bool {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return try await client.rpc("athlth_competition_submit_local_measurement",
            params: ATHLTHCompetitionLocalSubmitParams(p_tournament: tournamentID, p_user: userID,
                p_target: targetID, p_workout: workoutID, p_score: score,
                p_started: formatter.string(from: started), p_ended: formatter.string(from: ended))).execute().value
    }
}
