import Foundation
import Supabase

/// What the server says about both sides of an upcoming club match.
struct ATHLTHClubLobby: Decodable, Equatable {
    struct Player: Decodable, Equatable, Identifiable {
        let userID: UUID
        let username: String?
        let name: String?
        let avatarURL: String?
        let slot: Int?
        let response: String?
        let source: String?
        var id: UUID { userID }

        var displayName: String {
            let clean = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !clean.isEmpty { return clean }
            if let username, !username.isEmpty { return "@" + username }
            return ATHLTHLocalization.choose(english: "Club member", norwegian: "Klubbmedlem")
        }

        enum CodingKeys: String, CodingKey {
            case userID = "user_id"
            case username, name, slot, response, source
            case avatarURL = "avatar_url"
        }
    }

    struct Team: Decodable, Equatable, Identifiable {
        let clubID: UUID
        let name: String
        let imageURL: String?
        let themeKey: String?
        let own: Bool
        let canSetCoach: Bool
        let locked: Bool
        let memberCount: Int
        /// Nil for a private club that keeps this to itself.
        let readyCount: Int?
        let viewerReady: Bool
        let ready: [Player]
        let captain: Player?
        let coach: Player?
        let lineup: [Player]
        let bench: [Player]
        var id: UUID { clubID }

        enum CodingKeys: String, CodingKey {
            case clubID = "club_id"
            case name, own, locked, ready, captain, coach, lineup, bench
            case imageURL = "image_url"
            case themeKey = "theme_key"
            case canSetCoach = "can_set_coach"
            case memberCount = "member_count"
            case readyCount = "ready_count"
            case viewerReady = "viewer_ready"
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            clubID = try values.decode(UUID.self, forKey: .clubID)
            name = try values.decode(String.self, forKey: .name)
            imageURL = try values.decodeIfPresent(String.self, forKey: .imageURL)
            themeKey = try values.decodeIfPresent(String.self, forKey: .themeKey)
            own = try values.decodeIfPresent(Bool.self, forKey: .own) ?? false
            canSetCoach = try values.decodeIfPresent(Bool.self, forKey: .canSetCoach) ?? false
            locked = try values.decodeIfPresent(Bool.self, forKey: .locked) ?? false
            memberCount = try values.decodeIfPresent(Int.self, forKey: .memberCount) ?? 0
            readyCount = try values.decodeIfPresent(Int.self, forKey: .readyCount)
            viewerReady = try values.decodeIfPresent(Bool.self, forKey: .viewerReady) ?? false
            ready = try values.decodeIfPresent([Player].self, forKey: .ready) ?? []
            captain = try values.decodeIfPresent(Player.self, forKey: .captain)
            coach = try values.decodeIfPresent(Player.self, forKey: .coach)
            lineup = try values.decodeIfPresent([Player].self, forKey: .lineup) ?? []
            bench = try values.decodeIfPresent([Player].self, forKey: .bench) ?? []
        }
    }

    let matchID: UUID
    let teams: [Team]

    enum CodingKeys: String, CodingKey {
        case matchID = "match_id"
        case teams
    }

    private struct Params: Encodable { let p_match: UUID }

    static func load(_ matchID: UUID) async throws -> ATHLTHClubLobby {
        try await SupabaseEnvironment.client
            .rpc("arena_club_match_lobby", params: Params(p_match: matchID))
            .execute()
            .value
    }
}
