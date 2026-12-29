import Foundation
import Supabase

/// One weekly challenge for a club, before it has started.
struct ATHLTHClubWeeklyItem: Codable, Hashable, Identifiable {
    var id = UUID().uuidString
    /// The ATHLTH suggestion it was made from, if any.
    var suggestion: String?
    var title = ""
    var summary = ""
    var metric: CommunityGroupChallengeMetric = .workouts
    var target: Double = 10
    /// nil counts every kind of workout.
    var activity: String?
    var image: String?
    /// Every member has the goal alone. nil means that the club shares it.
    var individual: Bool?

    enum CodingKeys: String, CodingKey {
        case id, suggestion, title, summary, metric, target, activity, image
        case individual = "each"
    }

    var isPerMember: Bool { individual == true }

    static let metrics: [CommunityGroupChallengeMetric] =
        [.workouts, .distanceKM, .activeMinutes, .strengthVolume, .strengthReps]
    static let activities: [String?] = [nil, "running", "walking", "cycling", "strength"]

    var artwork: ATHLTHStandardArtwork? { ATHLTHStandardArtwork(reference: image) }

    var isReady: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && title.count <= 160 && summary.count <= 800
            && target > 0 && target <= 100_000_000
    }

    var configuration: CommunityGroupActivityConfiguration? {
        activity.map {
            CommunityGroupActivityConfiguration(
                activityType: $0, mode: $0 == "strength" ? .strength : .free,
                distanceKilometers: nil, route: nil, runningWorkout: nil,
                strengthDurationMinutes: nil, strengthExercises: nil)
        }
    }

    /// Kilos and repetitions only exist in strength workouts, and a strength
    /// workout has no distance. The other choice follows along.
    mutating func choose(metric new: CommunityGroupChallengeMetric) {
        metric = new
        if new == .strengthVolume || new == .strengthReps { activity = "strength" }
        if new == .distanceKM && activity == "strength" { activity = nil }
    }

    mutating func choose(activity new: String?) {
        activity = new
        if new != "strength" && (metric == .strengthVolume || metric == .strengthReps) { metric = .workouts }
        if new == "strength" && metric == .distanceKM { metric = .workouts }
    }
}

/// Goals for a whole club, made from what one member usually manages in a week.
enum ATHLTHClubWeeklyGoal {
    enum Level: String, CaseIterable, Identifiable {
        case light, fitting, tough
        var id: String { rawValue }
        var factor: Double {
            switch self {
            case .light: 0.6
            case .fitting: 1
            case .tough: 1.5
            }
        }
        var title: String {
            switch self {
            case .light: ATHLTHLocalization.choose(english: "Light", norwegian: "Lett")
            case .fitting: ATHLTHLocalization.choose(english: "Just right", norwegian: "Passe")
            case .tough: ATHLTHLocalization.choose(english: "Tough", norwegian: "Tøft")
            }
        }
    }

    static func perMember(_ metric: CommunityGroupChallengeMetric, activity: String?) -> Double {
        switch metric {
        case .distanceKM:
            switch activity {
            case "cycling": 40
            case "walking": 10
            case "running": 12
            default: 20
            }
        case .activeMinutes: 120
        case .strengthVolume: 5_000
        case .strengthReps: 250
        default: activity == nil ? 3 : 2
        }
    }

    static func target(perMember: Double, people: Int, level: Level = .fitting,
                       metric: CommunityGroupChallengeMetric) -> Double {
        rounded(perMember * Double(max(people, 1)) * level.factor, metric: metric)
    }

    /// A number people remember: 120 km, never 118.8.
    static func rounded(_ value: Double, metric: CommunityGroupChallengeMetric) -> Double {
        let unit = step(for: value, metric: metric)
        return max((value / unit).rounded() * unit, unit)
    }

    static func step(for value: Double, metric: CommunityGroupChallengeMetric) -> Double {
        switch metric {
        case .distanceKM: value < 20 ? 1 : value < 100 ? 5 : 10
        case .activeMinutes: value < 120 ? 10 : 30
        case .strengthVolume: value < 20_000 ? 500 : 1_000
        case .strengthReps: value < 2_000 ? 50 : 100
        default: 1
        }
    }

    /// «4 workouts each», or «40 workouts together».
    static func text(_ value: Double, metric: CommunityGroupChallengeMetric, perMember: Bool) -> String {
        let amount = text(value, metric: metric)
        return perMember
            ? ATHLTHLocalization.choose(english: "\(amount) each", norwegian: "\(amount) hver")
            : ATHLTHLocalization.choose(english: "\(amount) together", norwegian: "\(amount) sammen")
    }

    static func text(_ value: Double, metric: CommunityGroupChallengeMetric) -> String {
        let number = value.formatted(.number.precision(.fractionLength(value == value.rounded() ? 0 : 1)))
        switch metric {
        case .distanceKM: return number + " km"
        case .activeMinutes: return number + " min"
        case .strengthVolume: return number + " kg"
        case .strengthReps: return number + " " + ATHLTHLocalization.choose(english: "reps", norwegian: "repetisjoner")
        case .workouts:
            return number + " " + (value == 1
                ? ATHLTHLocalization.choose(english: "workout", norwegian: "økt")
                : ATHLTHLocalization.choose(english: "workouts", norwegian: "økter"))
        default: return number
        }
    }
}

/// Weekdays and times for a club that repeats every week.
enum ATHLTHClubWeeklyCalendar {
    private static func gregorian(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// The first moment after `date` on this weekday (1 is Monday) and minute.
    static func next(weekday: Int, minute: Int, after date: Date, zone: TimeZone = .current) -> Date {
        let match = DateComponents(hour: minute / 60, minute: minute % 60, second: 0, weekday: weekday % 7 + 1)
        return gregorian(zone).nextDate(after: date, matching: match, matchingPolicy: .nextTime)
            ?? date.addingTimeInterval(604_800)
    }

    /// Lasts to the end of the last day, not to the minute it started.
    static func end(of start: Date, days: Int, zone: TimeZone = .current) -> Date {
        let calendar = gregorian(zone)
        let day = calendar.date(byAdding: .day, value: max(days, 1), to: calendar.startOfDay(for: start))
            ?? start.addingTimeInterval(Double(max(days, 1)) * 86_400)
        return day.addingTimeInterval(-1)
    }

    /// Weekly challenges that already have a week.
    static func taken(by challenges: [CommunityGroupChallengeRecord]) -> [ClosedRange<Date>] {
        challenges.filter {
            $0.challengeKind == "weekly" && $0.status != "cancelled" && $0.status != "draft"
                && $0.endsAt >= $0.startsAt
        }.map { $0.startsAt...$0.endsAt }
    }

    static func isFree(_ start: Date, days: Int, zone: TimeZone = .current, taken: [ClosedRange<Date>]) -> Bool {
        let finish = end(of: start, days: days, zone: zone)
        return !taken.contains { $0.lowerBound < finish && $0.upperBound > start }
    }

    /// The next free weeks, in the same order as the server takes them.
    static func starts(weekday: Int, minute: Int, days: Int, after date: Date, count: Int,
                       zone: TimeZone = .current, taken: [ClosedRange<Date>] = []) -> [Date] {
        var result: [Date] = []
        var moment = date
        // A year ahead is more than any plan holds.
        for _ in 0..<(count + 53) where result.count < count {
            moment = next(weekday: weekday, minute: minute, after: moment, zone: zone)
            if isFree(moment, days: days, zone: zone, taken: taken) { result.append(moment) }
        }
        return result
    }

    /// What the club page shows: the one that runs now, otherwise the next one.
    static func featured(_ challenges: [CommunityGroupChallengeRecord], chosen: UUID?,
                         now: Date) -> CommunityGroupChallengeRecord? {
        let weekly = challenges.filter {
            $0.challengeKind == "weekly" && $0.status != "draft" && $0.status != "cancelled" && $0.endsAt >= now
        }.sorted { $0.startsAt < $1.startsAt }
        let running = weekly.filter { $0.startsAt <= now }
        return running.first { $0.id == chosen } ?? running.first
            ?? weekly.first { $0.id == chosen } ?? weekly.first
    }

    static func text(_ date: Date, zone: TimeZone = .current) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        style.timeZone = zone
        return date.formatted(style)
    }
}

/// The saved plan of a club. Everyone in the club can read it.
struct ATHLTHClubWeeklyPlan: Decodable, Hashable {
    let groupID: UUID
    let enabled: Bool
    let weekday: Int
    let startMinute: Int
    let durationDays: Int
    let repeats: Bool
    let timeZone: String
    let items: [ATHLTHClubWeeklyItem]
    let nextIndex: Int
    let nextStartAt: Date?

    enum CodingKeys: String, CodingKey {
        case enabled, weekday, repeats, items
        case groupID = "group_id"
        case startMinute = "start_minute"
        case durationDays = "duration_days"
        case timeZone = "time_zone"
        case nextIndex = "next_index"
        case nextStartAt = "next_start_at"
    }

    var zone: TimeZone { TimeZone(identifier: timeZone) ?? .current }

    /// The list from the next challenge on.
    var queue: [ATHLTHClubWeeklyItem] {
        guard items.indices.contains(nextIndex) else { return items }
        let rest = Array(items[nextIndex...])
        return repeats ? rest + items[..<nextIndex] : rest
    }

    func next(taken: [ClosedRange<Date>], now: Date = Date()) -> (item: ATHLTHClubWeeklyItem, start: Date)? {
        guard enabled, let item = queue.first else { return nil }
        // One minute back, so the planned start itself is among the answers.
        let from = max(nextStartAt?.addingTimeInterval(-60) ?? now, now)
        guard let start = ATHLTHClubWeeklyCalendar.starts(
            weekday: weekday, minute: startMinute, days: durationDays, after: from, count: 1,
            zone: zone, taken: taken).first else { return nil }
        return (item, start)
    }
}

/// The plan while it is being changed. Nothing is stored before Save.
struct ATHLTHClubWeeklyPlanDraft: Hashable {
    static let limit = 26

    var enabled = true
    var weekday = 1
    var startMinute = 6 * 60
    var durationDays = 7
    var repeats = true
    var timeZone = TimeZone.current.identifier
    var items: [ATHLTHClubWeeklyItem] = []

    init() {}

    init(plan: ATHLTHClubWeeklyPlan?) {
        guard let plan else { return }
        enabled = plan.enabled
        weekday = plan.weekday
        startMinute = plan.startMinute
        durationDays = plan.durationDays
        repeats = plan.repeats
        timeZone = plan.timeZone
        items = plan.queue
    }

    var zone: TimeZone { TimeZone(identifier: timeZone) ?? .current }
    var canSave: Bool { (!enabled || !items.isEmpty) && items.count <= Self.limit && items.allSatisfy(\.isReady) }

    /// Adds a new challenge last, or replaces the one it was opened from.
    mutating func put(_ item: ATHLTHClubWeeklyItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else if items.count < Self.limit {
            items.append(item)
        }
    }

    mutating func move(_ id: String, by offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        items.swapAt(index, index + offset)
    }
}

/// Loads and saves the plan. It belongs to the club, not to the phone.
@MainActor
final class ATHLTHClubWeeklyPlanModel: ObservableObject {
    @Published private(set) var plan: ATHLTHClubWeeklyPlan?
    @Published private(set) var loaded = false

    private struct SaveParams: Encodable {
        let p_group_id: UUID
        let p_enabled: Bool
        let p_weekday: Int
        let p_start_minute: Int
        let p_duration_days: Int
        let p_repeats: Bool
        let p_time_zone: String
        let p_items: [ATHLTHClubWeeklyItem]
    }

    private var client: SupabaseClient { SupabaseEnvironment.client }

    func load(groupID: UUID) async {
        do {
            let rows: [ATHLTHClubWeeklyPlan] = try await client
                .from("community_club_weekly_plans")
                .select()
                .eq("group_id", value: groupID)
                .limit(1)
                .execute().value
            if plan != rows.first { plan = rows.first }
            if !loaded { loaded = true }
        } catch {
            // The club page works without it, and the next visit tries again.
        }
    }

    func save(_ draft: ATHLTHClubWeeklyPlanDraft, groupID: UUID) async -> Bool {
        do {
            let saved: ATHLTHClubWeeklyPlan = try await client
                .rpc("save_club_weekly_plan_v1", params: SaveParams(
                    p_group_id: groupID, p_enabled: draft.enabled, p_weekday: draft.weekday,
                    p_start_minute: draft.startMinute, p_duration_days: draft.durationDays,
                    p_repeats: draft.repeats, p_time_zone: draft.timeZone, p_items: draft.items))
                .execute().value
            plan = saved
            loaded = true
            return true
        } catch {
            return false
        }
    }
}
