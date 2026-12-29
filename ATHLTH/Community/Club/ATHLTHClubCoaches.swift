import Foundation
import Supabase

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// A coach role in a club, for a period or until it is ended.
struct ATHLTHClubCoach: Identifiable, Decodable, Hashable {
    let id: UUID
    let group_id: UUID
    let user_id: UUID
    let exercise_id: UUID?
    let starts_at: Date
    let ends_at: Date?

    func isActive(at now: Date = Date()) -> Bool {
        starts_at <= now && (ends_at.map { $0 > now } ?? true)
    }

    func hasEnded(at now: Date = Date()) -> Bool { ends_at.map { $0 <= now } ?? false }

    /// A coach for one exercise only counts there.
    func coaches(_ exercise: UUID?) -> Bool { exercise_id == nil || exercise_id == exercise }

    /// «Til 29. jan. 2027», «Fra 1. feb. 2027» or nothing special.
    func period(at now: Date = Date()) -> String {
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }
        if starts_at > now {
            guard let ends_at else { return tr("From \(day(starts_at))", "Fra \(day(starts_at))") }
            return day(starts_at) + " – " + day(ends_at)
        }
        guard let ends_at else { return tr("No end date", "Uten sluttdato") }
        return ends_at > now ? tr("Until \(day(ends_at))", "Til \(day(ends_at))")
            : tr("Ended \(day(ends_at))", "Avsluttet \(day(ends_at))")
    }
}

/// How long someone is to be a coach.
enum ATHLTHClubCoachLength: String, CaseIterable, Identifiable {
    case open, week, month, season, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .open: tr("No end", "Uten slutt")
        case .week: tr("1 week", "1 uke")
        case .month: tr("1 month", "1 måned")
        case .season: tr("3 months", "3 måneder")
        case .custom: tr("Choose date", "Velg dato")
        }
    }

    /// The role lasts to the end of its last day.
    func end(from start: Date, custom: Date, calendar: Calendar = .current) -> Date? {
        let last: Date?
        switch self {
        case .open: return nil
        case .week: last = calendar.date(byAdding: .day, value: 7, to: start)
        case .month: last = calendar.date(byAdding: .month, value: 1, to: start)
        case .season: last = calendar.date(byAdding: .month, value: 3, to: start)
        case .custom: last = max(custom, start)
        }
        guard let last, let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else {
            return nil
        }
        return next.addingTimeInterval(-1)
    }
}

enum ATHLTHClubCoachService {
    private struct SetParams: Encodable {
        let p_club: UUID
        let p_user: UUID
        let p_exercise: UUID?
        let p_starts: Date
        let p_ends: Date?
        let p_replaces: UUID?
    }
    private struct RemoveParams: Encodable { let p_assignment: UUID }
    private struct MatchParams: Encodable {
        let p_match: UUID
        let p_club: UUID
        let p_user: UUID?
        enum CodingKeys: String, CodingKey { case p_match, p_club, p_user }
        // «null» clears the coach, so the key must always be sent.
        func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(p_match, forKey: .p_match)
            try values.encode(p_club, forKey: .p_club)
            try values.encode(p_user, forKey: .p_user)
        }
    }
    private struct MatchRow: Decodable { let id: UUID }

    static func load(clubs: [UUID]) async throws -> [ATHLTHClubCoach] {
        try await SupabaseEnvironment.client
            .from("community_group_captains").select()
            .in("group_id", values: clubs.map(\.uuidString))
            .order("starts_at").execute().value
    }

    static func save(club: UUID, user: UUID, exercise: UUID?, starts: Date, ends: Date?, replaces: UUID?) async throws {
        try await SupabaseEnvironment.client.rpc("community_set_captain", params: SetParams(
            p_club: club, p_user: user, p_exercise: exercise, p_starts: starts, p_ends: ends,
            p_replaces: replaces)).execute()
    }

    static func remove(_ id: UUID) async throws {
        try await SupabaseEnvironment.client
            .rpc("community_remove_captain", params: RemoveParams(p_assignment: id)).execute()
    }

    static func setMatchCoach(_ user: UUID?, club: UUID, match: UUID) async throws {
        try await SupabaseEnvironment.client
            .rpc("arena_set_match_coach", params: MatchParams(p_match: match, p_club: club, p_user: user)).execute()
    }

    /// A challenge with several exercises is several matches with one coach.
    static func setCoach(_ user: UUID, club: UUID, series: UUID) async throws {
        let rows: [MatchRow] = try await SupabaseEnvironment.client
            .from("arena_club_match_proposals").select("id").eq("series_id", value: series).execute().value
        for row in rows { try await setMatchCoach(user, club: club, match: row.id) }
    }
}
