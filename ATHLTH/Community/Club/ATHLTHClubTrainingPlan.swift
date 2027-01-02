import Foundation
import CryptoKit
import Supabase

/// Club plans stay on the club. A calendar follow is hidden from the personal library.
enum ATHLTHClubPlanSeparation {
    static let followTag = "athlth-club-follow"
    static func activatedTag(_ planID: UUID) -> String { "athlth-club-activated:" + planID.uuidString }
    static func isHiddenFromPersonalLibrary(_ plan: TrainingPlan) -> Bool {
        plan.tags.contains(followTag)
    }

    /// Catalog workouts get the same id on every phone. A club's own plan already has stable ids.
    static func stabilized(_ plan: TrainingPlan, catalogID: UUID?) -> TrainingPlan {
        guard let catalogID else { return plan }
        var copy = plan
        copy.weeks = plan.weeks.enumerated().map { weekIndex, week in
            var changed = week
            changed.days = week.days.map { day in
                var changedDay = day
                changedDay.sessions = day.sessions.enumerated().compactMap { slot, session in
                    replacing(session, id: sessionID(catalogID, week: weekIndex, day: day.dayIndex, slot: slot))
                }
                return changedDay
            }
            return changed
        }
        return copy
    }

    static func sessionID(_ catalog: UUID, week: Int, day: Int, slot: Int) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("\(catalog.uuidString)|\(week)|\(day)|\(slot)".utf8)))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private static func replacing(_ session: PlannedSession, id: UUID) -> PlannedSession? {
        guard var object = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(session)) as? [String: Any] else { return nil }
        object["id"] = id.uuidString
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(PlannedSession.self, from: data)
    }
}

struct ATHLTHClubPlanProgress: Decodable, Equatable {
    let session_id: UUID
    let user_id: UUID
    let status: String
    let moved_to: String?
}

/// The plan the whole club follows, taken from the club library.
struct ATHLTHClubPlanItem: Decodable, Identifiable, Equatable {
    let id: UUID
    let catalog_id: UUID
    let title: String
    /// Set when it is a copy of someone's own plan. Otherwise from ATHLTH.
    let author_id: UUID?
}

struct ATHLTHClubTrainingPlan: Decodable, Equatable {
    let starts_on: String
    let weeks: Int
    let item: ATHLTHClubPlanItem

    var start: Date? { ATHLTHClubPlanCalendar.date(starts_on) }
}

/// Days are written without a time zone: the plan starts on the same Monday
/// for everyone.
enum ATHLTHClubPlanCalendar {
    static func date(_ text: String, calendar: Calendar = .current) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var day = DateComponents()
        day.year = parts[0]
        day.month = parts[1]
        day.day = parts[2]
        return calendar.date(from: day)
    }

    static func text(_ date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 2000, day.month ?? 1, day.day ?? 1)
    }

    static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        let back = (calendar.component(.weekday, from: day) + 5) % 7
        return calendar.date(byAdding: .day, value: -back, to: day) ?? day
    }

    /// Whole weeks since the start: 0 in the first week, negative before it.
    static func week(start: Date, now: Date, calendar: Calendar = .current) -> Int {
        let from = calendar.startOfDay(for: start), to = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        return Int((Double(days) / 7).rounded(.down))
    }

    static func end(start: Date, weeks: Int, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: max(weeks, 1) * 7 - 1, to: start) ?? start
    }

    /// A member who joins later gets what is left, from this week.
    static func remaining(_ plan: TrainingPlan, start: Date, now: Date,
                          calendar: Calendar = .current) -> TrainingPlan? {
        let gone = max(0, week(start: start, now: now, calendar: calendar))
        guard gone < plan.weeks.count else { return nil }
        var copy = plan
        copy.weeks = plan.weeks.dropFirst(gone).enumerated().map { index, week in
            var changed = week
            changed.weekNumber = index + 1
            return changed
        }
        if gone > 0 {
            // The blocks point at week numbers that have moved.
            copy.trainingBlocks = nil
        }
        copy.startDate = calendar.date(byAdding: .day, value: gone * 7, to: calendar.startOfDay(for: start))
        copy.endDate = nil
        return copy
    }
}

@MainActor
final class ATHLTHClubTrainingPlanModel: ObservableObject {
    enum Content {
        case own(TrainingPlan), catalog(TrainingPlanCatalogEntry)
        var weeks: Int {
            switch self {
            case .own(let plan): min(max(plan.weeks.count, 1), 52)
            case .catalog(let entry): min(max(entry.durationWeeks, 1), 52)
            }
        }
    }
    private struct Payload: Decodable { let payload: String? }
    private struct SetParams: Encodable {
        let p_club: UUID
        let p_item: UUID?
        let p_starts_on: String?
        let p_weeks: Int?
    }

    @Published private(set) var plan: ATHLTHClubTrainingPlan?
    /// False until the server has answered, so nothing is offered too early.
    @Published private(set) var loaded = false

    private static var client: SupabaseClient { SupabaseEnvironment.client }

    func load(groupID: UUID) async {
        do {
            let rows: [ATHLTHClubTrainingPlan] = try await Self.client
                .from("community_group_training_plans")
                .select("starts_on,weeks,item:community_group_library_items(id,catalog_id,title,author_id)")
                .eq("group_id", value: groupID).limit(1).execute().value
            guard !Task.isCancelled else { return }
            if plan != rows.first { plan = rows.first }
            loaded = true
        } catch {
            // What is shown stays.
        }
    }

    func set(_ item: ATHLTHClubPlanItem?, start: Date?, weeks: Int?, groupID: UUID) async -> Bool {
        do {
            try await Self.client.rpc("set_club_training_plan", params: SetParams(
                p_club: groupID, p_item: item?.id,
                p_starts_on: start.map { ATHLTHClubPlanCalendar.text($0) }, p_weeks: weeks)).execute()
            await load(groupID: groupID)
            return true
        } catch {
            return false
        }
    }

    static func library(groupID: UUID) async throws -> [ATHLTHClubPlanItem] {
        try await client
            .from("community_group_library_items").select("id,catalog_id,title,author_id")
            .eq("group_id", value: groupID).eq("kind", value: "plan")
            .order("created_at", ascending: false).limit(100).execute().value
    }

    static func content(_ item: ATHLTHClubPlanItem) async throws -> Content {
        if item.author_id != nil {
            let row: Payload = try await client
                .from("community_group_library_items").select("payload")
                .eq("id", value: item.id).single().execute().value
            return .own(try JSONDecoder().decode(TrainingPlan.self, from: Data((row.payload ?? "").utf8)))
        }
        let entry: TrainingPlanCatalogEntry = try await client
            .from("training_plan_catalog")
            .select("id,slug,title,summary,category,goal,level,duration_weeks,sessions_per_week,workout_pattern,tags,sort_order,catalog_version")
            .eq("id", value: item.catalog_id).eq("is_published", value: true).single().execute().value
        return .catalog(entry)
    }

    static func progress(groupID: UUID, itemID: UUID) async throws -> [ATHLTHClubPlanProgress] {
        try await client.from("community_group_plan_progress")
            .select("session_id,user_id,status,moved_to")
            .eq("group_id", value: groupID).eq("item_id", value: itemID)
            .limit(500).execute().value
    }

    static func setProgress(groupID: UUID, itemID: UUID, sessionID: UUID, status: String, movedTo: Date?) async throws {
        struct Params: Encodable {
            let p_club: UUID
            let p_item: UUID
            let p_session: UUID
            let p_status: String
            let p_moved_to: String?
        }
        try await client.rpc("set_club_plan_progress", params: Params(
            p_club: groupID, p_item: itemID, p_session: sessionID, p_status: status,
            p_moved_to: movedTo.map { ATHLTHClubPlanCalendar.text($0) })).execute()
    }
}

/// Sessions the athlete chose to follow. A finish reports itself; nothing is
/// written for members who have not joined.
enum ATHLTHClubPlanProgressSync {
    private struct Link: Codable, Equatable {
        let session: UUID
        let group: UUID
        let item: UUID
    }

    static func remember(_ sessions: [UUID], group: UUID, item: UUID, user: UUID) {
        var links = load(user).filter { !sessions.contains($0.session) }
        links.append(contentsOf: sessions.map { Link(session: $0, group: group, item: item) })
        guard let data = try? JSONEncoder().encode(links) else { return }
        UserDefaults.standard.set(data, forKey: key(user))
    }

    static func report(sessionID: UUID, user: UUID, status: String, movedTo: Date? = nil) {
        guard let link = load(user).first(where: { $0.session == sessionID }) else { return }
        Task {
            try? await ATHLTHClubTrainingPlanModel.setProgress(
                groupID: link.group, itemID: link.item, sessionID: sessionID,
                status: status, movedTo: movedTo)
        }
    }

    private static func key(_ user: UUID) -> String { "athlth.club-plan-links." + user.uuidString }

    private static func load(_ user: UUID) -> [Link] {
        guard let data = UserDefaults.standard.data(forKey: key(user)) else { return [] }
        return (try? JSONDecoder().decode([Link].self, from: data)) ?? []
    }
}
