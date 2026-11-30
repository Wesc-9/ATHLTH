import Foundation
import Supabase

struct ATHLTHCompetitionLivePosition: Decodable, Identifiable {
    let userID: UUID
    let latitude: Double
    let longitude: Double
    let accuracyMeters: Double
    let updatedAt: Date
    var id: UUID { userID }

    enum CodingKeys: String, CodingKey {
        case latitude, longitude
        case userID = "user_id"
        case accuracyMeters = "accuracy_meters"
        case updatedAt = "updated_at"
    }
}

private struct ATHLTHCompetitionPositionParams: Encodable {
    let p_tournament: UUID
    let p_latitude: Double
    let p_longitude: Double
    let p_accuracy: Double
}
private struct ATHLTHCompetitionPositionStopParams: Encodable {
    let p_tournament: UUID
}

/// Uses only GPS positions already recorded by ATHLTH's original workout
/// engine. No extra location manager, persisted trace or default sharing.
struct ATHLTHCompetitionLivePositionCloud {
    private let client = SupabaseEnvironment.client

    func share(tournamentID: UUID, userID: UUID, point: PhoneRoutePoint) async throws {
        guard client.auth.currentUser?.id == userID, !Task.isCancelled else { throw CancellationError() }
        try await client.rpc(
            "athlth_competition_share_live_position",
            params: ATHLTHCompetitionPositionParams(
                p_tournament: tournamentID,
                p_latitude: point.latitude,
                p_longitude: point.longitude,
                p_accuracy: point.accuracy
            )
        ).execute()
    }

    func visible(tournamentID: UUID, userID: UUID) async throws
        -> [ATHLTHCompetitionLivePosition] {
        guard client.auth.currentUser?.id == userID, !Task.isCancelled else { return [] }
        let rows: [ATHLTHCompetitionLivePosition] = try await client.from("athlth_competition_live_positions")
            .select("user_id,latitude,longitude,accuracy_meters,updated_at")
            .eq("tournament_id", value: tournamentID)
            .order("updated_at", ascending: false)
            .limit(128).execute().value
        guard client.auth.currentUser?.id == userID, !Task.isCancelled else { return [] }
        return rows.filter { ATHLTHCompetitionLiveWindowPolicy.freshPosition(
            timestamp: $0.updatedAt, latitude: $0.latitude, longitude: $0.longitude,
            accuracy: $0.accuracyMeters, maxAge: 25) }
    }

    func stop(tournamentID: UUID, userID: UUID) async throws {
        guard client.auth.currentUser?.id == userID else { return }
        try await client.rpc(
            "athlth_competition_stop_live_position",
            params: ATHLTHCompetitionPositionStopParams(
                p_tournament: tournamentID
            )
        ).execute()
    }
}


/// Pure client-side validity rules. The competition server still decides
/// membership, position visibility and official results.
enum ATHLTHCompetitionLiveWindowPolicy {
    static func allowsWorkout(started: Date, signal: Date, deadline: Date?, now: Date = Date()) -> Bool {
        guard started.timeIntervalSince1970.isFinite, signal.timeIntervalSince1970.isFinite,
              now.timeIntervalSince1970.isFinite, started >= signal, started <= now else { return false }
        if let deadline {
            guard deadline.timeIntervalSince1970.isFinite, now < deadline else { return false }
        }
        return true
    }

    static func freshPosition(timestamp: Date, latitude: Double, longitude: Double,
                              accuracy: Double, maxAge: TimeInterval, now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(timestamp)
        return age.isFinite && maxAge.isFinite && maxAge > 0 &&
            age >= -2 && age <= maxAge &&
            (-90...90).contains(latitude) && (-180...180).contains(longitude) &&
            (0...30).contains(accuracy)
    }

    static func mayFollow(owner: UUID, viewer: UUID, accepted: Set<UUID>,
                          route: UUID?, liveRoute: UUID?, started: Date, signal: Date?,
                          updated: Date?, deadline: Date?, now: Date = Date()) -> Bool {
        guard owner != viewer, accepted.contains(owner), accepted.contains(viewer),
              let route, route == liveRoute, let signal, let updated,
              allowsWorkout(started: started, signal: signal, deadline: deadline, now: now) else { return false }
        let age = now.timeIntervalSince(updated)
        return age.isFinite && age >= -2 && age <= 95 && updated >= started
    }
}
