import Foundation
import Supabase

/// The signed-in athlete's latest pass and how often a public route is used.
struct ATHLTHExploreRouteHistory: Equatable {
    struct Attempt: Decodable, Equatable {
        let activityType: String
        let startedAt: Date
        let durationSeconds: TimeInterval

        enum CodingKeys: String, CodingKey {
            case activityType = "activity_type"
            case startedAt = "started_at"
            case durationSeconds = "duration_seconds"
        }
    }

    struct Popularity: Decodable, Equatable {
        let totalAttempts: Int
        let weeklyAttempts: Int

        enum CodingKeys: String, CodingKey {
            case totalAttempts = "total_attempts"
            case weeklyAttempts = "weekly_attempts"
        }
    }

    var latest: Attempt?
    /// The server leaves this out until at least three athletes have used the route.
    var popularity: Popularity?
}

@MainActor
enum ATHLTHExploreRouteHistoryLoader {
    static func load(routeID: UUID, isTrail: Bool, account: UUID) async -> ATHLTHExploreRouteHistory {
        async let attempt = latestAttempt(routeID: routeID, isTrail: isTrail, account: account)
        async let usage = popularity(routeID: routeID)
        return ATHLTHExploreRouteHistory(latest: await attempt, popularity: await usage)
    }

    private static func latestAttempt(
        routeID: UUID, isTrail: Bool, account: UUID
    ) async -> ATHLTHExploreRouteHistory.Attempt? {
        let rows: [ATHLTHExploreRouteHistory.Attempt]? = try? await SupabaseEnvironment.client
            .from(isTrail ? "public_trail_attempt_leaderboard" : "route_attempt_leaderboard")
            .select("activity_type,started_at,duration_seconds")
            .eq(isTrail ? "trail_id" : "route_id", value: routeID)
            .eq("user_id", value: account)
            .gte("route_match_percent", value: 85)
            .order("started_at", ascending: false)
            .limit(1)
            .execute()
            .value
        return rows?.first
    }

    private static func popularity(routeID: UUID) async -> ATHLTHExploreRouteHistory.Popularity? {
        let rows: [ATHLTHExploreRouteHistory.Popularity]? = try? await SupabaseEnvironment.client
            .rpc("explore_route_popularity", params: ["p_route_ids": [routeID.uuidString.lowercased()]])
            .execute()
            .value
        return rows?.first
    }
}
