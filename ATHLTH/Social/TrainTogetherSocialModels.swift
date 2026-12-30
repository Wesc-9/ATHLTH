import Foundation
import SwiftUI

/// Who can discover a Train Together workout or a "ready" athlete.
enum TrainTogetherVisibility: String, CaseIterable, Identifiable, Hashable {
    case friends
    case extended
    case club
    case everyone = "public"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .friends: return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        case .extended: return ATHLTHLocalization.choose(english: "Friends of friends", norwegian: "Venner av venner")
        case .club: return ATHLTHLocalization.choose(english: "My club", norwegian: "Klubben")
        case .everyone: return ATHLTHLocalization.choose(english: "Everyone", norwegian: "Alle")
        }
    }

    /// Reaches people the host does not know, so only adults may choose it.
    var requiresAdult: Bool { self == .everyone || self == .extended }
}

enum TrainTogetherFormat: String, CaseIterable, Identifiable, Hashable {
    case partner
    case group
    case event

    var id: String { rawValue }

    /// Guests, not counting the host.
    var guestRange: ClosedRange<Int> {
        switch self {
        case .partner: return 1...2
        case .group: return 2...11
        case .event: return 12...199
        }
    }

    var title: String {
        switch self {
        case .partner: return ATHLTHLocalization.choose(english: "Training partner", norwegian: "Treningspartner")
        case .group: return ATHLTHLocalization.choose(english: "Small group", norwegian: "Liten gruppe")
        case .event: return ATHLTHLocalization.choose(english: "Large group workout", norwegian: "Stor fellesøkt")
        }
    }

    var subtitle: String {
        switch self {
        case .partner:
            return ATHLTHLocalization.choose(english: "One or two people.", norwegian: "Én eller to personer.")
        case .group:
            return ATHLTHLocalization.choose(english: "3–12 people with a shared live lobby.",
                                             norwegian: "3–12 personer med felles lobby.")
        case .event:
            return ATHLTHLocalization.choose(english: "Up to 200, with pace groups and replies.",
                                             norwegian: "Opptil 200, med fartsgrupper og svar.")
        }
    }

    var systemImage: String {
        switch self {
        case .partner: return "person.2"
        case .group: return "person.3"
        case .event: return "flag.2.crossed"
        }
    }
}

struct TrainTogetherPaceGroup: Codable, Hashable, Identifiable {
    var id: String
    var label: String
    var pace: String
}

/// Pace groups come from another athlete's device. A malformed value must
/// never stop the whole workout list from loading.
struct TrainTogetherPaceGroups: Codable, Hashable {
    var items: [TrainTogetherPaceGroup]

    init(items: [TrainTogetherPaceGroup]) {
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        items = (try? container.decode([TrainTogetherPaceGroup].self)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(items)
    }
}

/// How the signed-in athlete relates to a host or a ready athlete.
enum TrainTogetherRelation: String, Hashable {
    case me = "self"
    case friend
    case club
    case everyone = "public"

    init(serverValue: String?) {
        self = serverValue.flatMap(TrainTogetherRelation.init(rawValue:)) ?? .everyone
    }

    var title: String {
        switch self {
        case .me: return ATHLTHLocalization.choose(english: "You", norwegian: "Du")
        case .friend: return ATHLTHLocalization.choose(english: "Friend", norwegian: "Venn")
        case .club: return ATHLTHLocalization.choose(english: "Club", norwegian: "Klubb")
        case .everyone: return ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
        }
    }

    var ink: Color {
        switch self {
        case .friend: return Color(red: 0.12, green: 0.42, blue: 0.29)
        case .club, .me: return ATHLTHTrainTogetherDesign.accent
        case .everyone: return Color(red: 0.42, green: 0.31, blue: 0.12)
        }
    }

    var fill: Color {
        switch self {
        case .friend: return Color(red: 0.89, green: 0.96, blue: 0.93)
        case .club, .me: return ATHLTHTrainTogetherDesign.accentSoft
        case .everyone: return Color(red: 0.95, green: 0.92, blue: 0.86)
        }
    }
}

struct TrainTogetherRelationTag: View {
    let relation: TrainTogetherRelation

    var body: some View {
        Text(relation.title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(relation.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(relation.fill, in: Capsule())
    }
}

/// The type of workout, in the same navy and gold as the setup page.
struct TrainTogetherTypeTag: View {
    let type: ATHLTHPlannedWorkoutType
    /// On photos and navy cards the tag is light instead.
    var onDark = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: type.symbol)
                .foregroundStyle(ATHLTHSetupStyle.champagne)
                .accessibilityHidden(true)
            Text(type.title)
                .foregroundStyle(.white)
        }
        .font(.caption2.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(onDark ? Color.white.opacity(0.16) : ATHLTHSetupStyle.midnight, in: Capsule())
    }
}

enum TrainTogetherAudienceFilter: String, CaseIterable, Identifiable {
    case all
    case friends
    case club
    case everyone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return ATHLTHLocalization.choose(english: "All", norwegian: "Alle")
        case .friends: return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        case .club: return ATHLTHLocalization.choose(english: "Club", norwegian: "Klubben")
        case .everyone: return ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
        }
    }

    func includes(_ relation: TrainTogetherRelation) -> Bool {
        switch self {
        case .all: return true
        case .friends: return relation == .friend
        case .club: return relation == .club
        case .everyone: return relation == .everyone
        }
    }
}

extension TrainTogetherPost {
    var trainingKind: WorkoutKind {
        switch workoutKind {
        case WorkoutKind.running.rawValue: return .running
        case WorkoutKind.walking.rawValue: return .walking
        case WorkoutKind.strength.rawValue: return .strength
        default: return .custom
        }
    }

    /// What the organizer chose. Older workouts are read from their content.
    var activityType: ATHLTHPlannedWorkoutType {
        if let chosen = workoutPayload?.activityType.flatMap(ATHLTHPlannedWorkoutType.init(rawValue:)) {
            return chosen
        }
        switch trainingKind {
        case .running: return .running
        case .walking: return .walking
        case .strength: return .strength
        default: return workoutPayload.map { ATHLTHPlannedWorkoutType.from($0.workout) } ?? .custom
        }
    }

    var resolvedFormat: TrainTogetherFormat {
        format.flatMap(TrainTogetherFormat.init(rawValue:)) ?? .partner
    }

    var resolvedVisibility: TrainTogetherVisibility {
        visibility.flatMap(TrainTogetherVisibility.init(rawValue:)) ?? .everyone
    }

    var isLargeGroup: Bool { resolvedFormat == .event }

    var paceGroupItems: [TrainTogetherPaceGroup] { paceGroups?.items ?? [] }

    var isUpcomingAndListed: Bool {
        (status == .open || status == .full) && scheduledStart > Date()
    }
}

struct TrainTogetherRosterPerson: Decodable, Hashable, Identifiable {
    let userID: UUID
    let name: String
    let avatarURL: String?
    let paceGroup: String?

    var id: UUID { userID }

    var card: SocialProfileCard {
        TrainTogetherProfileCard.make(userID: userID, username: nil, name: name, avatarURL: avatarURL)
    }

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case name
        case avatarURL = "avatar_url"
        case paceGroup = "pace_group"
    }
}

struct TrainTogetherRoster: Decodable, Hashable {
    let postID: UUID
    let hostRelation: String
    let hostMutualCount: Int
    let friendCount: Int
    let friends: [TrainTogetherRosterPerson]
    let maybeCount: Int
    let paceCounts: [String: Int]
    let participants: [TrainTogetherRosterPerson]

    enum CodingKeys: String, CodingKey {
        case postID = "post_id"
        case hostRelation = "host_relation"
        case hostMutualCount = "host_mutual_count"
        case friendCount = "friend_count"
        case friends
        case maybeCount = "maybe_count"
        case paceCounts = "pace_counts"
        case participants
    }
}

struct TrainTogetherReadyAthlete: Decodable, Hashable, Identifiable {
    let userID: UUID
    let displayName: String
    let username: String?
    let avatarURL: String?
    let relation: String
    let sports: [String]
    let startsAt: Date
    let endsAt: Date
    let area: String
    let note: String?
    let mutualCount: Int

    var id: UUID { userID }
    var resolvedRelation: TrainTogetherRelation { TrainTogetherRelation(serverValue: relation) }

    var card: SocialProfileCard {
        TrainTogetherProfileCard.make(userID: userID, username: username, name: displayName, avatarURL: avatarURL)
    }

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case displayName = "display_name"
        case username
        case avatarURL = "avatar_url"
        case relation
        case sports
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case area
        case note
        case mutualCount = "mutual_count"
    }
}

struct TrainTogetherReadyStatus: Codable, Hashable {
    let userID: UUID
    var sports: [String]
    var startsAt: Date
    var endsAt: Date
    var area: String
    var note: String?
    var audience: String
    var adultConfirmed: Bool

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case sports
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case area
        case note
        case audience
        case adultConfirmed = "adult_confirmed"
    }

    // `note` is written even when empty, so clearing it replaces the old text.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(userID, forKey: .userID)
        try container.encode(sports, forKey: .sports)
        try container.encode(startsAt, forKey: .startsAt)
        try container.encode(endsAt, forKey: .endsAt)
        try container.encode(area, forKey: .area)
        try container.encode(note, forKey: .note)
        try container.encode(audience, forKey: .audience)
        try container.encode(adultConfirmed, forKey: .adultConfirmed)
    }
}

struct TrainTogetherInvite: Decodable, Hashable, Identifiable {
    let id: UUID
    let postID: UUID
    let senderID: UUID
    let recipientID: UUID
    let senderDisplayName: String
    let senderAvatarURL: String?
    let message: String?
    let state: String
    let createdAt: Date

    var senderCard: SocialProfileCard {
        TrainTogetherProfileCard.make(userID: senderID, username: nil, name: senderDisplayName, avatarURL: senderAvatarURL)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case postID = "post_id"
        case senderID = "sender_id"
        case recipientID = "recipient_id"
        case senderDisplayName = "sender_display_name"
        case senderAvatarURL = "sender_avatar_url"
        case message
        case state
        case createdAt = "created_at"
    }
}

struct TrainTogetherClubReference: Decodable, Hashable, Identifiable {
    let id: UUID
    let name: String
}

enum TrainTogetherProfileCard {
    static func make(userID: UUID, username: String?, name: String, avatarURL: String?) -> SocialProfileCard {
        SocialProfileCard(
            userID: userID,
            username: username,
            displayName: name,
            bio: nil,
            avatarURL: avatarURL,
            profileVisibility: "public",
            createdAt: nil,
            updatedAt: nil
        )
    }
}

/// The athlete a new workout should invite as soon as it is published.
struct TrainTogetherInvitee: Hashable, Identifiable {
    let id: UUID
    let name: String
}

enum TrainTogetherDayLabel {
    static func title(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return ATHLTHLocalization.choose(english: "Today", norwegian: "I dag")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return ATHLTHLocalization.choose(english: "Tomorrow", norwegian: "I morgen")
        }
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        if days > 0 && days < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

struct TrainTogetherWaitlistCount: Decodable {
    let postID: UUID
    let waiting: Int

    enum CodingKeys: String, CodingKey {
        case postID = "post_id"
        case waiting
    }
}

/// The signed-in athlete's own usual training times. Opt-in.
struct TrainTogetherMyHabit: Codable, Equatable {
    var userID: UUID
    var sports: [String]
    var days: [Int]
    var dayparts: [String]
    var area: String
    var audience: String

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case sports, days, dayparts, area, audience
    }
}

struct TrainTogetherHabit: Decodable, Identifiable, Hashable {
    let userID: UUID
    let displayName: String
    let username: String?
    let avatarURL: String?
    let relation: String
    let sports: [String]
    let days: [Int]
    let dayparts: [String]
    let area: String

    var id: UUID { userID }

    var card: SocialProfileCard {
        TrainTogetherProfileCard.make(userID: userID, username: username, name: displayName, avatarURL: avatarURL)
    }

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case displayName = "display_name"
        case username
        case avatarURL = "avatar_url"
        case relation, sports, days, dayparts, area
    }
}

enum TrainTogetherDaypart: String, CaseIterable, Identifiable {
    case morning
    case day
    case evening

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morning: return ATHLTHLocalization.choose(english: "Morning", norwegian: "Morgen")
        case .day: return ATHLTHLocalization.choose(english: "Daytime", norwegian: "Dagtid")
        case .evening: return ATHLTHLocalization.choose(english: "Evening", norwegian: "Kveld")
        }
    }
}

enum TrainTogetherWeekday {
    /// ISO numbering: 1 is Monday.
    static func title(_ day: Int) -> String {
        let english = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let norwegian = ["Man", "Tir", "Ons", "Tor", "Fre", "Lør", "Søn"]
        guard (1...7).contains(day) else { return "" }
        return ATHLTHLocalization.choose(english: english[day - 1], norwegian: norwegian[day - 1])
    }
}

/// Someone the signed-in athlete has signed up for workouts with.
struct TrainTogetherPartner: Decodable, Identifiable, Hashable {
    let userID: UUID
    let displayName: String
    let avatarURL: String?
    let workouts: Int
    let weekStreak: Int

    var id: UUID { userID }

    var card: SocialProfileCard {
        TrainTogetherProfileCard.make(userID: userID, username: nil, name: displayName, avatarURL: avatarURL)
    }

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case displayName = "display_name"
        case avatarURL = "avatar_url"
        case workouts
        case weekStreak = "week_streak"
    }
}

/// `athlth://session/<id>`, used by the QR code. The database still decides
/// whether the person scanning it may see the workout.
struct ATHLTHTrainTogetherLink: Identifiable, Equatable {
    let id: UUID

    var appURL: URL { URL(string: "athlth://session/\(id.uuidString.lowercased())")! }

    static func parse(_ url: URL) -> Self? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "athlth", parts.host?.lowercased() == "session",
              parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil,
              parts.port == nil, parts.path.first == "/",
              let id = UUID(uuidString: String(parts.path.dropFirst())) else { return nil }
        return .init(id: id)
    }
}
