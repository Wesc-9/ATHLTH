import Foundation
import Supabase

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
}
