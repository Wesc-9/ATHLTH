import SwiftUI

// The Arena hub deliberately keeps tournaments in a separate draft namespace.
// Existing server-owned Arena series, approved scores, club seasons and
// Challenge invitations remain untouched and are linked to their real details.
enum ATHLTHTournamentFormat: String, Codable, CaseIterable, Identifiable {
    case league
    case groups
    case cup
    var id: String { rawValue }
    var title: String {
        switch self {
        case .league: return ATHLTHLocalization.choose(english: "League", norwegian: "Liga")
        case .groups: return ATHLTHLocalization.choose(english: "Group league", norwegian: "Gruppeliga")
        case .cup: return "Cup"
        }
    }
    var subtitle: String {
        switch self {
        case .league: return ATHLTHLocalization.choose(english: "One table, everyone meets everyone", norwegian: "Én tabell, alle møter alle")
        case .groups: return ATHLTHLocalization.choose(english: "Small groups with their own table", norwegian: "Små grupper med egen tabell")
        case .cup: return ATHLTHLocalization.choose(english: "One against one, knockout until a single winner remains", norwegian: "Én mot én, utslag til én vinner står igjen")
        }
    }
    var symbol: String {
        switch self {
        case .league: return "list.number"
        case .groups: return "square.grid.2x2"
        case .cup: return "trophy"
        }
    }
}

enum ATHLTHTournamentActivity: String, Codable, CaseIterable, Identifiable {
    case running, strength, cycling, walking, swimming, hiking
    /// Keep legacy cases decodable, but only expose operational activities for new competitions.
    static let supportedForCreation: Set<Self> = [.running, .walking, .strength]
    var isAvailableForCreation: Bool { Self.supportedForCreation.contains(self) }
    static func canCreate(with activities: Set<Self>) -> Bool {
        !activities.isEmpty && activities.isSubset(of: supportedForCreation)
    }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .cycling: return ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
        case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gange")
        case .swimming: return ATHLTHLocalization.choose(english: "Swimming", norwegian: "Svømming")
        case .hiking: return ATHLTHLocalization.choose(english: "Hiking", norwegian: "Tur")
        }
    }
    var symbol: String {
        switch self {
        case .running: return "figure.run"
        case .strength: return "dumbbell"
        case .cycling: return "bicycle"
        case .walking: return "figure.walk"
        case .swimming: return "figure.pool.swim"
        case .hiking: return "figure.hiking"
        }
    }
}

enum ATHLTHTournamentRulesAuthority: String, Codable, CaseIterable, Identifiable {
    case owner, group
    var id: String { rawValue }
    var title: String { self == .owner ? ATHLTHLocalization.choose(english: "The organizer decides", norwegian: "Arrangøren bestemmer") : ATHLTHLocalization.choose(english: "The whole group decides", norwegian: "Hele gruppen bestemmer") }
    var subtitle: String {
        self == .owner ? ATHLTHLocalization.choose(english: "The rules are set when you are invited.", norwegian: "Reglene er fastsatt ved invitasjon.") :
          ATHLTHLocalization.choose(english: "Everyone can suggest and vote. The majority decides before the start.", norwegian: "Alle kan foreslå og stemme. Flertallet bestemmer før start.")
    }
}

enum ATHLTHTournamentCadence {
    // Any interval from daily to every fourth week, not only presets.
    static let options = Array(1...28)
    static func title(for days: Int) -> String {
        switch days {
        case 1: return ATHLTHLocalization.choose(english: "Every day", norwegian: "Hver dag")
        case 2: return ATHLTHLocalization.choose(english: "Every other day", norwegian: "Annenhver dag")
        case 7: return ATHLTHLocalization.choose(english: "Every week", norwegian: "Hver uke")
        case 14: return ATHLTHLocalization.choose(english: "Every other week", norwegian: "Annenhver uke")
        case 28: return ATHLTHLocalization.choose(english: "Every four weeks", norwegian: "Hver fjerde uke")
        default: return ATHLTHLocalization.choose(english: "Every \(days) days", norwegian: "Hver \(days). dag")
        }
    }
    static let completionHours = [
        6, 12, 18, 24, 36, 48, 72, 96, 120, 168, 240, 336, 672
    ]
    static func window(_ hours: Int) -> String {
        if hours >= 24 && hours.isMultiple(of: 24) {
            let days = hours / 24
            return days == 1 ? ATHLTHLocalization.choose(english: "24 hours", norwegian: "24 timer") : ATHLTHLocalization.choose(english: "\(days) days", norwegian: "\(days) dager")
        }
        return ATHLTHLocalization.choose(english: "\(hours) hours", norwegian: "\(hours) timer")
    }
}

enum ATHLTHTournamentRotationMode: String, Codable, CaseIterable, Identifiable {
    case all, sequence, shuffle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return ATHLTHLocalization.choose(english: "Same exercises every round", norwegian: "Samme øvelser hver runde")
        case .sequence: return ATHLTHLocalization.choose(english: "One new exercise per round", norwegian: "Én ny øvelse per runde")
        case .shuffle: return ATHLTHLocalization.choose(english: "Random without repeats", norwegian: "Tilfeldig uten gjentakelser")
        }
    }
    var detail: String {
        switch self {
        case .all: return ATHLTHLocalization.choose(english: "All approved exercises are included in every round.", norwegian: "Alle godkjente øvelser inngår i hver runde.")
        case .sequence: return ATHLTHLocalization.choose(english: "The next exercise follows the fixed list.", norwegian: "Neste øvelse følger den fastsatte listen.")
        case .shuffle: return ATHLTHLocalization.choose(english: "The draw is saved. An exercise is only repeated once all have been used.", norwegian: "Trekningen lagres. En øvelse gjentas først når alle har vært brukt.")
        }
    }
}

enum ATHLTHTournamentProofMode: String, Codable, CaseIterable, Identifiable {
    case opponent, verified
    var id: String { rawValue }
    var title: String {
        self == .opponent ? ATHLTHLocalization.choose(english: "The opponent approves", norwegian: "Motstanderen godkjenner") :
          ATHLTHLocalization.choose(english: "Verified workout", norwegian: "Verifisert treningsøkt")
    }
}

enum ATHLTHTournamentExerciseMode: String, Codable, CaseIterable, Identifiable {
    case owner, open, vote
    var id: String { rawValue }
    var title: String {
        switch self {
        case .owner: return ATHLTHLocalization.choose(english: "The organizer chooses", norwegian: "Arrangøren velger")
        case .open: return ATHLTHLocalization.choose(english: "Everyone can add", norwegian: "Alle kan legge til")
        case .vote: return ATHLTHLocalization.choose(english: "Suggestions and voting", norwegian: "Forslag og avstemning")
        }
    }
    var detail: String {
        switch self {
        case .owner: return ATHLTHLocalization.choose(english: "The organizer sets up all the exercises.", norwegian: "Arrangøren setter opp alle øvelsene.")
        case .open: return ATHLTHLocalization.choose(english: "The participants fill a shared exercise program.", norwegian: "Deltakerne fyller opp et felles øvelsesprogram.")
        case .vote: return ATHLTHLocalization.choose(english: "Everyone suggests. Each person gets as many votes as there are exercises to choose.", norwegian: "Alle foreslår. Hver får like mange stemmer som øvelser som velges.")
        }
    }
    var symbol: String {
        switch self {
        case .owner: return "person.crop.circle"
        case .open: return "person.3"
        case .vote: return "checkmark.seal"
        }
    }
}

/// A practice round is entirely separate from official fixtures. It must
/// never feed the table, elimination engine, ranking or season points.
struct ATHLTHTournamentWarmupRound: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String

}

/// Local tournament specification. Optional season/warm-up fields are decoded
/// with defaults to keep tournament drafts created in v2.0.9 readable.
struct ATHLTHTournamentDraft: Codable, Identifiable {
    var id: UUID
    var ownerID: UUID
    var clubID: UUID?
    var seasonID: UUID?
    var title: String
    var format: ATHLTHTournamentFormat
    var singleEventMode: Bool
    var groupSize: Int
    var qualifiersPerGroup: Int
    var participants: [ATHLTHTournamentParticipant]
    var warmupRounds: [ATHLTHTournamentWarmupRound]
    var exerciseMode: ATHLTHTournamentExerciseMode
    var exerciseCount: Int
    var proposalsCloseAt: Date?
    var votesCloseAt: Date?
    var approvePlayerChanges: Bool
    var allowedActivities: [ATHLTHTournamentActivity]
    var rulesAuthority: ATHLTHTournamentRulesAuthority
    var cadenceDays: Int
    var completionHours: Int
    var rotationMode: ATHLTHTournamentRotationMode
    var restWeekdays: [Int]
    var proofMode: ATHLTHTournamentProofMode
    var publicResults: Bool
    var allowExtensions: Bool
    var winPoints: Int
    var drawPoints: Int
    var competitionSettings: ATHLTHTournamentCompetitionSettings
    var createdAt: Date

    init(
        id: UUID = UUID(),
        ownerID: UUID,
        clubID: UUID?,
        seasonID: UUID? = nil,
        title: String,
        format: ATHLTHTournamentFormat,
        singleEventMode: Bool = false,
        groupSize: Int,
        qualifiersPerGroup: Int,
        participants: [ATHLTHTournamentParticipant],
        warmupRounds: [ATHLTHTournamentWarmupRound] = [],
        exerciseMode: ATHLTHTournamentExerciseMode = .owner,
        exerciseCount: Int = 4,
        proposalsCloseAt: Date? = nil,
        votesCloseAt: Date? = nil,
        approvePlayerChanges: Bool = false,
        allowedActivities: [ATHLTHTournamentActivity] = [.strength],
        rulesAuthority: ATHLTHTournamentRulesAuthority = .owner,
        cadenceDays: Int = 7,
        completionHours: Int = 48,
        rotationMode: ATHLTHTournamentRotationMode = .all,
        restWeekdays: [Int] = [],
        proofMode: ATHLTHTournamentProofMode = .opponent,
        publicResults: Bool = false,
        allowExtensions: Bool = true,
        winPoints: Int = 3,
        drawPoints: Int = 1,
        competitionSettings: ATHLTHTournamentCompetitionSettings = .init(),
        createdAt: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.clubID = clubID
        self.seasonID = clubID == nil ? nil : seasonID
        self.title = title
        self.format = format
        self.singleEventMode = singleEventMode
        self.groupSize = groupSize
        self.qualifiersPerGroup = qualifiersPerGroup
        self.participants = participants
        self.warmupRounds = Array(warmupRounds.prefix(12))
        self.exerciseMode = exerciseMode
        self.exerciseCount = min(12,max(1,exerciseCount))
        self.proposalsCloseAt = proposalsCloseAt
        self.votesCloseAt = votesCloseAt
        self.approvePlayerChanges = approvePlayerChanges
        self.allowedActivities = Array(Set(allowedActivities)).sorted {
            $0.rawValue < $1.rawValue
        }
        self.rulesAuthority = rulesAuthority
        self.cadenceDays = cadenceDays
        self.completionHours = completionHours
        self.rotationMode = rotationMode
        self.restWeekdays = Array(Set(restWeekdays.filter {
            (1...7).contains($0)
        })).sorted()
        self.proofMode = proofMode
        self.publicResults = publicResults
        self.allowExtensions = allowExtensions
        self.winPoints = winPoints
        self.drawPoints = drawPoints
        self.competitionSettings = competitionSettings
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, ownerID, clubID, seasonID, title, format, singleEventMode, groupSize
        case qualifiersPerGroup, participants, warmupRounds, createdAt
        case exerciseMode, exerciseCount, proposalsCloseAt, votesCloseAt,
             approvePlayerChanges, allowedActivities, rulesAuthority,
             cadenceDays, completionHours, rotationMode,
             restWeekdays, proofMode, publicResults, allowExtensions,
             winPoints, drawPoints, competitionSettings
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        ownerID = try values.decode(UUID.self, forKey: .ownerID)
        clubID = try values.decodeIfPresent(UUID.self, forKey: .clubID)
        seasonID = clubID == nil ? nil :
            try values.decodeIfPresent(UUID.self, forKey: .seasonID)
        title = try values.decode(String.self, forKey: .title)
        format = try values.decode(ATHLTHTournamentFormat.self, forKey: .format)
        singleEventMode = try values.decodeIfPresent(Bool.self,
                                 forKey: .singleEventMode) ?? false
        groupSize = try values.decode(Int.self, forKey: .groupSize)
        qualifiersPerGroup = try values.decode(Int.self, forKey: .qualifiersPerGroup)
        participants = try values.decode([ATHLTHTournamentParticipant].self,
                                          forKey: .participants)
        warmupRounds = Array(try values.decodeIfPresent(
            [ATHLTHTournamentWarmupRound].self, forKey: .warmupRounds
        )?.prefix(12) ?? [])
        exerciseMode = try values.decodeIfPresent(
            ATHLTHTournamentExerciseMode.self, forKey: .exerciseMode
        ) ?? .owner
        exerciseCount = min(12, max(1, try values.decodeIfPresent(
            Int.self, forKey: .exerciseCount
        ) ?? 4))
        proposalsCloseAt = try values.decodeIfPresent(Date.self,
            forKey: .proposalsCloseAt)
        votesCloseAt = try values.decodeIfPresent(Date.self,
            forKey: .votesCloseAt)
        approvePlayerChanges = try values.decodeIfPresent(Bool.self,
            forKey: .approvePlayerChanges) ?? false
        allowedActivities = try values.decodeIfPresent(
            [ATHLTHTournamentActivity].self, forKey: .allowedActivities
        ) ?? [.strength]
        rulesAuthority = try values.decodeIfPresent(
            ATHLTHTournamentRulesAuthority.self, forKey: .rulesAuthority
        ) ?? .owner
        cadenceDays = try values.decodeIfPresent(Int.self, forKey: .cadenceDays) ?? 7
        completionHours = try values.decodeIfPresent(Int.self,
            forKey: .completionHours) ?? 48
        rotationMode = try values.decodeIfPresent(
            ATHLTHTournamentRotationMode.self,forKey: .rotationMode
        ) ?? .all
        restWeekdays = try values.decodeIfPresent([Int].self,
            forKey: .restWeekdays) ?? []
        proofMode = try values.decodeIfPresent(
            ATHLTHTournamentProofMode.self,forKey: .proofMode
        ) ?? .opponent
        publicResults = try values.decodeIfPresent(Bool.self,
            forKey: .publicResults) ?? false
        allowExtensions = try values.decodeIfPresent(Bool.self,
            forKey: .allowExtensions) ?? true
        winPoints = try values.decodeIfPresent(Int.self,
            forKey: .winPoints) ?? 3
        drawPoints = try values.decodeIfPresent(Int.self,
            forKey: .drawPoints) ?? 1
        competitionSettings = try values.decodeIfPresent(
            ATHLTHTournamentCompetitionSettings.self,
            forKey: .competitionSettings
        ) ?? .init()
        createdAt = try values.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(ownerID, forKey: .ownerID)
        try values.encodeIfPresent(clubID, forKey: .clubID)
        try values.encodeIfPresent(seasonID, forKey: .seasonID)
        try values.encode(title, forKey: .title)
        try values.encode(format, forKey: .format)
        try values.encode(singleEventMode, forKey: .singleEventMode)
        try values.encode(groupSize, forKey: .groupSize)
        try values.encode(qualifiersPerGroup, forKey: .qualifiersPerGroup)
        try values.encode(participants, forKey: .participants)
        try values.encode(warmupRounds, forKey: .warmupRounds)
        try values.encode(exerciseMode, forKey: .exerciseMode)
        try values.encode(exerciseCount, forKey: .exerciseCount)
        try values.encodeIfPresent(proposalsCloseAt, forKey: .proposalsCloseAt)
        try values.encodeIfPresent(votesCloseAt, forKey: .votesCloseAt)
        try values.encode(approvePlayerChanges, forKey: .approvePlayerChanges)
        try values.encode(allowedActivities, forKey: .allowedActivities)
        try values.encode(rulesAuthority, forKey: .rulesAuthority)
        try values.encode(cadenceDays, forKey: .cadenceDays)
        try values.encode(completionHours, forKey: .completionHours)
        try values.encode(rotationMode, forKey: .rotationMode)
        try values.encode(restWeekdays, forKey: .restWeekdays)
        try values.encode(proofMode, forKey: .proofMode)
        try values.encode(publicResults, forKey: .publicResults)
        try values.encode(allowExtensions, forKey: .allowExtensions)
        try values.encode(winPoints, forKey: .winPoints)
        try values.encode(drawPoints, forKey: .drawPoints)
        try values.encode(competitionSettings, forKey: .competitionSettings)
        try values.encode(createdAt, forKey: .createdAt)
    }
}

struct ATHLTHTournamentParticipant: Identifiable, Codable, Hashable {
    var id: UUID
    var username: String
}

enum ATHLTHTournamentDraftStore {
    private static func key(_ userID: UUID) -> String {
        "athlth.arena.tournament.drafts.v1." + userID.uuidString
    }

    static func load(_ owner: UUID) -> [ATHLTHTournamentDraft] {
        guard let data = UserDefaults.standard.data(forKey: key(owner)) else {
            return []
        }
        return (try? JSONDecoder().decode([ATHLTHTournamentDraft].self, from: data)) ?? []
    }

    static func save(_ drafts: [ATHLTHTournamentDraft], owner: UUID) {
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        UserDefaults.standard.set(data, forKey: key(owner))
    }
}

enum ATHLTHTournamentStructure {
    // Distribute athletes deterministically; no random winners or invented
    // results are displayed until a server-approved result exists.
    static func groups(_ members: [ATHLTHTournamentParticipant], size: Int)
        -> [[ATHLTHTournamentParticipant]] {
        guard !members.isEmpty else { return [] }
        let count = max(1, Int(ceil(Double(members.count) / Double(max(2, size)))))
        var groups = Array(repeating: [ATHLTHTournamentParticipant](), count: count)
        for (index, athlete) in members.enumerated() {
            groups[index % count].append(athlete)
        }
        return groups
    }

    static func leagueMatchCount(_ count: Int) -> Int {
        max(0, count * (count - 1) / 2)
    }

    static func bracketSize(_ count: Int) -> Int {
        var capacity = 2
        while capacity < max(count, 2) { capacity *= 2 }
        return capacity
    }

    static func firstCupRound(_ athletes: [ATHLTHTournamentParticipant])
        -> [(String, String)] {
        guard !athletes.isEmpty else { return [] }
        let size = bracketSize(athletes.count)
        let byes = size - athletes.count
        var matchups: [(String, String)] = []
        var next = 0
        for match in 0..<(size / 2) {
            let first = athletes[next].username
            next += 1
            if match < byes {
                // Spread byes across separate matches. Two byes must never
                // face each other while real contestants are paired elsewhere.
                matchups.append((first, ATHLTHLocalization.choose(english: "Bye", norwegian: "Frirunde")))
            } else {
                let second = athletes[next].username
                next += 1
                matchups.append((first, second))
            }
        }
        return matchups
    }
}

enum ATHLTHArenaV3Filter: String, CaseIterable, Identifiable {
    case active, invitations, finished
    var id: String { rawValue }

    func includes(status: String, isMember: Bool, isInvited: Bool,
                  isOwner: Bool = false, hasOutgoing: Bool = false) -> Bool {
        guard isMember || isInvited || isOwner else { return false }
        let terminal = ["completed", "cancelled"].contains(status)
        switch self {
        case .active:
            return !terminal && !isInvited && ["active", "inviting"].contains(status)
                && !(status == "inviting" && isOwner && hasOutgoing)
        case .invitations:
            return !terminal && ["inviting", "active"].contains(status)
                && (isInvited || hasOutgoing)
        case .finished:
            return terminal
        }
    }

    var title: String {
        switch self {
        case .active: return ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågående")
        case .invitations: return ATHLTHLocalization.choose(english: "Invitations", norwegian: "Invitasjoner")
        case .finished: return ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført")
        }
    }
}

enum ATHLTHArenaV3Style {
    static var ink: Color { ATHLTHPlanDesign.ink }
    static var secondary: Color { ATHLTHPlanDesign.secondaryInk }
    static var gold: Color { ATHLTHPlanDesign.accentInk }
    static var cream: Color { ATHLTHPlanDesign.canvas }
    static var line: Color { ATHLTHPlanDesign.outline }
    static func panel() -> some View {
        RoundedRectangle(cornerRadius: ATHLTHPlanDesign.cardRadius, style: .continuous)
            .fill(ATHLTHPlanDesign.surface)
            .overlay(RoundedRectangle(cornerRadius: ATHLTHPlanDesign.cardRadius)
                .strokeBorder(line.opacity(0.65), lineWidth: 0.7).allowsHitTesting(false))
    }
}

struct ATHLTHArenaV3HomeView: View {
    var onClose: (() -> Void)? = nil
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var challenges: ChallengeStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var tournaments: [ATHLTHTournamentDraft] = []
    @State private var legacyDrafts: [ATHLTHArenaCompetitionDraft] = []
    @State private var remoteSeries: [ATHLTHArenaRemoteSeries] = []
    @State private var officialTournaments: [ATHLTHTournamentRemote] = []
    @State private var pendingTournamentIDs: Set<UUID> = []
    @State private var outgoingTournamentIDs: Set<UUID> = []
    @State private var outgoingError = false
    @State private var hasLoaded = false
    @State private var refreshRequested = false
    @State private var myTournamentIDs: Set<UUID> = []
    @State private var tournamentError: String?
    @State private var selectedFilter: ATHLTHArenaV3Filter = .active
    @State private var showingCompetitionCreation = false
    @State private var showingGhost = false
    @State private var closeAfterGhost = false
    @State private var refreshing = false
    @State private var loadError: String?
    @State private var loadedID: UUID?
    private let cloud = ATHLTHArenaCloudService()
    private let tournamentCloud = ATHLTHTournamentCloudService()

    private var challengesForUser: [ATHLTHChallenge] {
        challenges.visibleChallenges.filter { c in
            c.creatorID == session.profile.userID ||
            c.participants.contains { $0.userID == session.profile.userID }
        }
    }

    private var receivedChallenges: [ATHLTHChallenge] {
        challenges.incomingInvitations(for: session.profile.userID)
    }

    private var sentChallenges: [ATHLTHChallenge] {
        challengesForUser.filter { challenge in
            challenge.creatorID == session.profile.userID &&
            challenge.status != .completed && challenge.status != .cancelled &&
            challenge.participants.contains { $0.userID != session.profile.userID && $0.state == .invited }
        }
    }

    private var replyCount: Int {
        guard session.signedIn else { return 0 }
        return receivedChallenges.count + officialTournaments.filter {
            ATHLTHArenaV3Filter.invitations.includes(status: $0.status,
                isMember: false, isInvited: pendingTournamentIDs.contains($0.id))
        }.count
    }

    private var visibleChallenges: [ATHLTHChallenge] { userChallenges(selectedFilter) }

    private func userChallenges(_ filter: ATHLTHArenaV3Filter) -> [ATHLTHChallenge] {
        switch filter {
        case .active:
            return challengesForUser.filter {
                $0.status != .completed && $0.status != .cancelled &&
                !$0.participants.contains { p in
                    p.userID == session.profile.userID && p.state == .invited
                }
            }
        case .invitations:
            return receivedChallenges + sentChallenges.filter { sent in
                !receivedChallenges.contains { $0.id == sent.id }
            }
        case .finished:
            return challengesForUser.filter { $0.status == .completed }
        }
    }

    private var visibleSeries: [ATHLTHArenaRemoteSeries] {
        guard loadedID == session.profile.userID else { return [] }
        return remoteSeries.filter { item in
            switch selectedFilter {
            case .active: return item.status != "completed" && item.status != "cancelled"
            case .invitations: return false
            case .finished: return item.status == "completed"
            }
        }
    }

    private var visibleOfficialTournaments: [ATHLTHTournamentRemote] {
        userTournaments(selectedFilter).filter { selectedFilter != .finished || $0.status == "completed" }
    }

    private func userTournaments(_ filter: ATHLTHArenaV3Filter) -> [ATHLTHTournamentRemote] {
        officialTournaments.filter { item in
            guard session.signedIn, loadedID == session.profile.userID else { return false }
            return filter.includes(
                status: item.status,
                isMember: myTournamentIDs.contains(item.id),
                isInvited: pendingTournamentIDs.contains(item.id),
                isOwner: item.ownerID == session.profile.userID,
                hasOutgoing: outgoingTournamentIDs.contains(item.id)
            )
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                header
                createEntry
                ghostEntry
                competitionsList
                if selectedFilter == .active {
                    NavigationLink {
                        AnyView(ATHLTHTournamentPublicDirectoryView())
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: "trophy")
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                            VStack(alignment: .leading,spacing: 4) {
                                Text("Utforsk offentlige turneringer")
                                    .font(.system(.headline, design: .serif))
                                Text("Tabeller, cuptrær og godkjente resultater")
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                        .padding(16)
                        .background(ATHLTHArenaV3Style.panel())
                    }
                    .buttonStyle(.plain)
                }
                if loadError != nil || tournamentError != nil || outgoingError {
                    Button {
                        Task { await reload() }
                    } label: {
                        Label("Kunne ikke oppdatere alle konkurransene. Prøv igjen.",
                              systemImage: "arrow.clockwise")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(refreshing)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, onClose == nil ? 16 : 2)
            .padding(.bottom, 36)
            // iPad Studio has a full-width detail column. Do not confine
            // Arena to the 720 pt phone/tablet reading width.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(onClose == nil ? .automatic : .hidden, for: .navigationBar)
        .task(id: session.profile.userID) {
            await reload()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                if scenePhase == .active { await reload() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthCompetitionInvitationConfirmed)) { _ in
            Task { await reload() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
        .refreshable { await reload() }
        .onAppear { Task { await reload() } }
        .fullScreenCover(isPresented: $showingCompetitionCreation, onDismiss: {
            Task { await reload() }
        }) {
            ATHLTHCompetitionCreationView(
                initialActivity: .running, advanced: true,
                choosesActivityInRules: true
            )
        }
    }

    private var ghostEntry: some View {
        Button { showingGhost = true } label: {
            HStack(spacing: 11) {
                Image(systemName: "flag.checkered")
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ghost Race")
                        .font(.system(.headline, design: .serif))
                    Text(ATHLTHLocalization.choose(
                        english: "Race a route, time or previous run.",
                        norwegian: "Løp mot en rute, måltid eller tidligere økt."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ATHLTHArenaV3Style.ink)
            .padding(16)
            .background(ATHLTHArenaV3Style.panel())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-competition-ghost")
        .fullScreenCover(isPresented: $showingGhost, onDismiss: {
            if closeAfterGhost {
                closeAfterGhost = false
                onClose?()
            }
        }) {
            NavigationStack {
                ATHLTHSoloGhostSetupView(onStarted: {
                    closeAfterGhost = true
                    showingGhost = false
                })
            }
        }
    }

    private var shownCompetitionCount: Int {
        if selectedFilter == .finished {
            return visibleOfficialTournaments.count + visibleChallenges.count + visibleSeries.count
        }
        let official = Set(userTournaments(.active).map(\.id)).union(userTournaments(.invitations).map(\.id))
        let duels = Set(userChallenges(.active).map(\.id)).union(userChallenges(.invitations).map(\.id))
        return official.count + duels.count + visibleSeries.count + tournaments.count + legacyDrafts.count
    }

    private var competitionsList: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Mine konkurranser")
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Text("\(shownCompetitionCount)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .monospacedDigit()
                    .padding(8)
                    .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
            }
            filterBar

            if shownCompetitionCount == 0 {
                emptyContent
            }
            if selectedFilter == .finished {
                finishedRows
            } else {
                if !invitationIDs.isEmpty { invitationRows }
                activeRows
            }
            if selectedFilter == .active {
                if !legacyDrafts.isEmpty || !tournaments.isEmpty {
                    Text("Utkast").font(.headline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                ForEach(legacyDrafts) { draft in
                    NavigationLink {
                        ATHLTHArenaDraftDetailView(
                            draft: draft,
                            onSave: saveLegacy,
                            onPublished: { id in
                                legacyDrafts.removeAll { $0.id == id }
                                ATHLTHArenaDraftStorage.save(
                                    legacyDrafts, for: session.profile.userID
                                )
                                Task { await reload() }
                            }
                        )
                    } label: {
                        competitionRow(
                            title: draft.title,
                            caption: ATHLTHLocalization.choose(english: "Earlier Arena setup", norwegian: "Tidligere Arena-oppsett"),
                            status: ATHLTHLocalization.choose(english: "Draft", norwegian: "Utkast"),
                            symbol: "square.stack"
                        )
                    }
                    .buttonStyle(.plain)
                }
                ForEach(tournaments) { draft in
                    NavigationLink {
                        ATHLTHTournamentDraftDetailView(
                            draft: draft,
                            onPublished: { _ in
                                tournaments.removeAll { $0.id == draft.id }
                                ATHLTHTournamentDraftStore.save(
                                    tournaments, owner: session.profile.userID
                                )
                                Task { await reload() }
                            }
                        )
                    } label: {
                        competitionRow(
                            title: draft.title,
                            caption: (draft.singleEventMode ? ATHLTHLocalization.choose(english: "Single competition", norwegian: "Enkeltkonkurranse") : draft.format.title) + (draft.clubID == nil ? "" : ATHLTHLocalization.choose(english: " · Club", norwegian: " · Klubb")),
                            status: ATHLTHLocalization.choose(english: "Draft", norwegian: "Utkast"),
                            symbol: (draft.singleEventMode ? "flag.checkered" : draft.format.symbol)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var invitationIDs: Set<UUID> {
        Set(userTournaments(.invitations).map(\.id))
            .union(receivedChallenges.map(\.id)).union(sentChallenges.map(\.id))
    }

    @ViewBuilder
    private var activeRows: some View {
        let listed = invitationIDs
        let running = visibleOfficialTournaments.filter { !listed.contains($0.id) }
        let duels = visibleChallenges.filter { !listed.contains($0.id) }
        if !listed.isEmpty && (!running.isEmpty || !duels.isEmpty || !visibleSeries.isEmpty) {
            invitationHeading(ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågår"),
                              count: running.count + duels.count + visibleSeries.count)
        }
        ForEach(running.sorted { $0.createdAt > $1.createdAt }) { tournament in
            NavigationLink {
                AnyView(ATHLTHTournamentLiveDetailView(tournament: tournament))
            } label: {
                competitionRow(
                    title: tournament.title,
                    caption: tournament.displayFormatTitle +
                        (tournament.clubID == nil ? "" : ATHLTHLocalization.choose(english: " · Club", norwegian: " · Klubb")),
                    status: tournament.status == "inviting"
                        ? ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert")
                        : ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågår"),
                    symbol: tournament.displayFormatSymbol
                )
            }
            .buttonStyle(.plain)
        }
        ForEach(duels) { challenge in
            NavigationLink {
                AnyView(ChallengeDetailView(challengeID: challenge.id))
            } label: {
                competitionRow(
                    title: challenge.title,
                    caption: ATHLTHLocalization.choose(english: "Duel · \(challenge.sport.title)", norwegian: "Duell · \(challenge.sport.title)"),
                    status: ATHLTHLocalization.choose(english: "Challenge", norwegian: "Utfordring"),
                    symbol: "flag.checkered"
                )
            }
            .buttonStyle(.plain)
        }
        ForEach(visibleSeries) { item in
            NavigationLink {
                AnyView(ATHLTHArenaOnlineDetailView(series: item))
            } label: {
                competitionRow(
                    title: item.title,
                    caption: item.clubID == nil ? ATHLTHLocalization.choose(english: "Arena series", norwegian: "Arena-serie") : ATHLTHLocalization.choose(english: "Club competition", norwegian: "Klubbkonkurranse"),
                    status: ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågår"),
                    symbol: "person.3.sequence"
                )
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var finishedRows: some View {
        ForEach(visibleOfficialTournaments.sorted { $0.createdAt > $1.createdAt }) { tournament in
            NavigationLink {
                AnyView(ATHLTHTournamentLiveDetailView(tournament: tournament))
            } label: {
                finishedCard(title: tournament.title, detail: tournament.displayFormatTitle,
                             date: tournament.createdAt)
            }
            .buttonStyle(.plain)
        }
        ForEach(visibleChallenges) { challenge in
            NavigationLink {
                AnyView(ChallengeDetailView(challengeID: challenge.id))
            } label: {
                finishedCard(title: challenge.title,
                             detail: ATHLTHLocalization.choose(english: "Duel · ", norwegian: "Duell · ") + challenge.sport.title,
                             date: challenge.createdAt)
            }
            .buttonStyle(.plain)
        }
        ForEach(visibleSeries) { item in
            NavigationLink {
                AnyView(ATHLTHArenaOnlineDetailView(series: item))
            } label: {
                finishedCard(title: item.title,
                             detail: item.clubID == nil ? ATHLTHLocalization.choose(english: "Arena series", norwegian: "Arena-serie") : ATHLTHLocalization.choose(english: "Club competition", norwegian: "Klubbkonkurranse"),
                             date: item.completedAt)
            }
            .buttonStyle(.plain)
        }
    }

    private func finishedCard(title: String, detail: String, date: Date?) -> some View {
        HStack(spacing: 15) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 20))
                .foregroundStyle(LinearGradient(colors: [ATHLTHTheme.onDarkAccent, ATHLTHTheme.planGoldInk],
                                                startPoint: .top, endPoint: .bottom))
                .frame(width: 52, height: 52)
                .background(LinearGradient(colors: [ATHLTHTheme.accentDeep, ATHLTHTheme.primaryAction],
                                           startPoint: .bottomLeading, endPoint: .topTrailing), in: Circle())
                .overlay(Circle().strokeBorder(ATHLTHTheme.planGoldInk.opacity(0.7), lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(.headline, design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text([detail, date?.formatted(date: .abbreviated, time: .omitted)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
        .overlay(alignment: .leading) {
            Capsule().fill(ATHLTHTheme.planGoldInk)
                .frame(width: 2.5, height: 34)
                .accessibilityHidden(true)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 3) {
            ForEach([ATHLTHArenaV3Filter.active, .finished]) { filter in
                Button {
                    selectedFilter = filter
                } label: {
                    HStack(spacing: 4) {
                        Text(filter == .active ? ATHLTHLocalization.choose(english: "Active", norwegian: "Aktive") : filter.title).font(.subheadline.weight(selectedFilter == filter ? .semibold : .regular))
                        if filter == .active && replyCount > 0 {
                            Text(replyCount.formatted())
                                .font(.caption2.weight(.bold)).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).frame(minHeight: 19)
                                .background(Color.red, in: Capsule())
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if selectedFilter == filter {
                            Capsule().fill(ATHLTHPlanDesign.surface)
                                .overlay(Capsule().strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8))
                        }
                    }
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedFilter == filter ? .isSelected : [])
            }
        }
        .padding(3)
        .background(ATHLTHTheme.surfaceStone, in: Capsule())
    }

    private var invitationRows: some View {
        let invited = userTournaments(.invitations)
        let incoming = invited.filter { pendingTournamentIDs.contains($0.id) }
        let outgoing = invited.filter { !pendingTournamentIDs.contains($0.id) }
        return VStack(alignment: .leading, spacing: 11) {
            if !incoming.isEmpty || !receivedChallenges.isEmpty {
                invitationHeading(ATHLTHLocalization.choose(english: "Received", norwegian: "Mottatt"), count: incoming.count + receivedChallenges.count)
                ForEach(incoming.sorted { $0.createdAt > $1.createdAt }) { tournament in
                    NavigationLink {
                        AnyView(ATHLTHTournamentLiveDetailView(tournament: tournament))
                    } label: {
                        invitationCard(title: tournament.title, detail: tournament.displayFormatTitle,
                                       symbol: tournament.displayFormatSymbol, incoming: true)
                    }.buttonStyle(.plain)
                }
                ForEach(receivedChallenges) { challenge in
                    NavigationLink { AnyView(ChallengeDetailView(challengeID: challenge.id)) } label: {
                        invitationCard(title: challenge.title, detail: ATHLTHLocalization.choose(english: "Duel · ", norwegian: "Duell · ") + challenge.sport.title,
                                       symbol: "flag.checkered", incoming: true)
                    }.buttonStyle(.plain)
                }
            }
            if !outgoing.isEmpty || !sentChallenges.isEmpty {
                invitationHeading(ATHLTHLocalization.choose(english: "Sent", norwegian: "Sendt"), count: outgoing.count + sentChallenges.count)
                ForEach(outgoing.sorted { $0.createdAt > $1.createdAt }) { tournament in
                    NavigationLink { AnyView(ATHLTHTournamentLiveDetailView(tournament: tournament)) } label: {
                        invitationCard(title: tournament.title, detail: tournament.displayFormatTitle,
                                       symbol: "paperplane", incoming: false)
                    }.buttonStyle(.plain)
                }
                ForEach(sentChallenges) { challenge in
                    NavigationLink { AnyView(ChallengeDetailView(challengeID: challenge.id)) } label: {
                        invitationCard(title: challenge.title, detail: ATHLTHLocalization.choose(english: "Duel · ", norwegian: "Duell · ") + challenge.sport.title,
                                       symbol: "paperplane", incoming: false)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func invitationHeading(_ title: String, count: Int) -> some View {
        Text(title.uppercased() + " · " + count.formatted())
            .font(.caption.weight(.semibold)).tracking(1.4)
            .foregroundStyle(ATHLTHArenaV3Style.secondary)
            .padding(.top, 5)
    }

    private func invitationCard(title: String, detail: String, symbol: String, incoming: Bool) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 13) {
                Image(systemName: symbol)
                    .font(.title2.weight(.light))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .frame(width: incoming ? 64 : 44, height: incoming ? 64 : 44)
                    .background(ATHLTHTheme.cardWarm, in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    Text(detail).font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    Label(incoming ? ATHLTHLocalization.choose(english: "Reply needed", norwegian: "Svar kreves") : ATHLTHLocalization.choose(english: "Awaiting reply", norwegian: "Venter på svar"),
                          systemImage: incoming ? "exclamationmark.circle" : "clock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(incoming ? Color.red : ATHLTHArenaV3Style.secondary)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if incoming {
                // Open the authoritative invitation detail for response, including
                // deadlines, replacement offers and rule/pace agreements.
                Text("Se invitasjon og svar")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text("ATHLTH / KONKURRANSE")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.8)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                Spacer(minLength: 0)
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ATHLTHArenaV3Style.ink)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHArenaV3Style.ink.opacity(0.055), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Lukk og gå tilbake til Hjem")
                    .accessibilityIdentifier("athlth-competition-close")
                }
            }
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"))
                        .font(.system(.largeTitle, design: .serif))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                        .minimumScaleFactor(0.7)
                    Text("Alt du deltar i. På ett sted.")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    Rectangle().fill(LinearGradient(colors: [ATHLTHTheme.planGoldInk,
                        ATHLTHTheme.onDarkAccent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 36, height: 1.5).padding(.top, 8)
                }
                Spacer(minLength: 0)
                ATHLTHCompetitionTrophyArtwork()
                    .frame(width: 106, height: 112)
                    .accessibilityHidden(true)
            }
        }
        .padding(.bottom, 5)
    }

    private var createEntry: some View {
        Button { showingCompetitionCreation = true } label: {
            HStack(spacing: 15) {
                Image(systemName: "plus")
                    .font(.title3.weight(.medium))
                    .frame(width: 47, height: 47)
                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Opprett konkurranse")
                        .font(.system(.title3, design: .serif).weight(.semibold))
                    Text("Duell, enkeltkonkurranse, liga eller cup")
                        .font(.caption)
                        .opacity(0.76)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
            }
            .foregroundStyle(.white)
            .padding(17)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [ATHLTHTheme.accentDeep, ATHLTHTheme.primaryAction],
                        startPoint: .bottomLeading, endPoint: .topTrailing),
                        in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20)
                .strokeBorder(ATHLTHTheme.onDarkAccent.opacity(0.55), lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }

    private var emptyContent: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.stack")
                .font(.title2.weight(.ultraLight))
            if refreshing && !hasLoaded {
                ProgressView()
                Text("Henter konkurranser …").font(.subheadline)
            } else if loadError != nil || tournamentError != nil || outgoingError {
                Text("Kunne ikke bekrefte om det finnes flere konkurranser.")
                    .font(.subheadline).multilineTextAlignment(.center)
            } else {
                Text(selectedFilter == .active
                     ? ATHLTHLocalization.choose(english: "No competitions here yet", norwegian: "Ingen konkurranser her ennå") :
                        selectedFilter == .invitations
                     ? ATHLTHLocalization.choose(english: "No pending invitations", norwegian: "Ingen invitasjoner som venter") : ATHLTHLocalization.choose(english: "No finished competitions", norwegian: "Ingen avsluttede konkurranser"))
                    .font(.subheadline)
            }
        }
        .foregroundStyle(ATHLTHArenaV3Style.secondary)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 82)
        .background(ATHLTHArenaV3Style.panel())
    }

    private func competitionRow(title: String, caption: String,
                                status: String, symbol: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .light))
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(width: 42, height: 42)
                .background(ATHLTHArenaV3Style.cream,
                            in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Text(caption + " · " + status)
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Spacer(minLength: 2)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    @MainActor
    private func reload() async {
        let owner = session.profile.userID
        guard session.signedIn else { return }
        if refreshing { refreshRequested = true; return }
        refreshing = true
        defer {
            refreshing = false
            if session.signedIn && (session.profile.userID != owner || refreshRequested) {
                refreshRequested = false
                Task { await reload() }
            }
        }
        if loadedID != owner {
            officialTournaments = []
            pendingTournamentIDs = []
            outgoingTournamentIDs = []
            outgoingError = false
            hasLoaded = false
            loadError = nil
            tournamentError = nil
            myTournamentIDs = []
            remoteSeries = []
            tournaments = []
            legacyDrafts = []
            loadedID = owner
        }
        tournaments = ATHLTHTournamentDraftStore.load(owner)
        legacyDrafts = ATHLTHArenaDraftStorage.load(for: owner)
        do {
            async let official = tournamentCloud.visibleTournaments()
            async let pending = tournamentCloud.pendingInvitationIDs(userID: owner)
            async let membership = tournamentCloud.myTournamentIDs(userID: owner)
            let (records, invited, memberIDs) = try await (official, pending, membership)
            guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
            officialTournaments = records
            pendingTournamentIDs = invited
            myTournamentIDs = memberIDs
            tournamentError = nil
            let owned = records.filter { $0.ownerID == owner && ["inviting", "active"].contains($0.status) }.map(\.id)
            do {
                let sent = try await tournamentCloud.outgoingInvitationIDs(ownedTournamentIDs: owned)
                guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
                outgoingTournamentIDs = sent
                outgoingError = false
            } catch {
                guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
                outgoingError = true
            }
        } catch {
            guard session.signedIn, session.profile.userID == owner else { return }
            tournamentError = ATHLTHLocalization.choose(english: "Tournaments could not be refreshed: ", norwegian: "Turneringer kunne ikke oppdateres: ") +
                error.localizedDescription
        }
        do {
            let loaded = try await cloud.loadSeries()
            guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
            remoteSeries = loaded
            loadError = nil
        } catch {
            guard session.signedIn, session.profile.userID == owner else { return }
            loadError = ATHLTHLocalization.choose(
                english: "Could not refresh the Arena competitions.",
                norwegian: "Kunne ikke oppdatere konkurransene."
            )
        }
        if session.signedIn && session.profile.userID == owner && !Task.isCancelled {
            hasLoaded = true
        }
    }

    private func saveLegacy(_ draft: ATHLTHArenaCompetitionDraft) {
        legacyDrafts.removeAll { $0.id == draft.id }
        legacyDrafts.insert(draft, at: 0)
        ATHLTHArenaDraftStorage.save(legacyDrafts, for: session.profile.userID)
    }

    private func save(_ draft: ATHLTHTournamentDraft) {
        tournaments.removeAll { $0.id == draft.id }
        tournaments.insert(draft, at: 0)
        ATHLTHTournamentDraftStore.save(tournaments, owner: session.profile.userID)
    }
}

private struct ATHLTHCompetitionTrophyArtwork: View {
    var body: some View {
        ZStack {
            // Local sculpted metal artwork: hollow rim, cast handles, a
            // turned stem and real-looking static specular reflections.
            RadialGradient(colors: [Color(red: 0.92, green: 0.77, blue: 0.46).opacity(0.16), .clear],
                           center: .center, startRadius: 0, endRadius: 62)
                .allowsHitTesting(false)
            ATHLTHGoldPrestigeCupArtwork(size: 94, isUnlocked: true)
            // Engrave the approved brand artwork, not a redrawn pulse symbol.
            Color(red: 0.30, green: 0.17, blue: 0.04)
                .frame(width: 22, height: 18)
                .mask {
                    Image("ATHLTHOfficialBrandMaster")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 28, height: 28)
                        .colorInvert()
                        .contrast(2)
                        .luminanceToAlpha()
                }
                .opacity(0.80)
                .shadow(color: Color.white.opacity(0.35), radius: 0.35, x: 0, y: 0.6)
                .offset(y: -21)
        }
        .accessibilityHidden(true)
    }
}

/// The same local club drafts are listed at both destinations, without
/// duplicating tournament records or publishing a competition prematurely.
/// Club-owned seasons are live records, fetched using the existing
/// club-season RLS rules. Drafts reference their season without creating
/// duplicate competition records or awarding any points.
struct ATHLTHArenaClubTournamentSection: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.scenePhase) private var scenePhase
    let clubID: UUID
    let isOrganizer: Bool

    @State private var drafts: [ATHLTHTournamentDraft] = []
    @State private var remote: [ATHLTHArenaRemoteSeries] = []
    @State private var officialTournaments: [ATHLTHTournamentRemote] = []
    @State private var seasons: [ATHLTHArenaClubSeason] = []
    @State private var manageableClubs: [ATHLTHArenaClubChoice] = []
    @State private var showingCreate = false
    @State private var showingCreateSeason = false
    @State private var loadError: String?

    private let cloud = ATHLTHArenaCloudService()
    private let tournamentCloud = ATHLTHTournamentCloudService()
    private let directory = ATHLTHArenaClubDirectory()

    private var canManage: Bool {
        isOrganizer && manageableClubs.contains { $0.id == clubID }
    }

    private var orderedSeasons: [ATHLTHArenaClubSeason] {
        seasons.sorted { $0.startsOn > $1.startsOn }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Cuper og ligaer")
                    .font(.system(size: 22, weight: .regular, design: .serif))
                Spacer()
                if canManage {
                    Menu {
                        Button("Opprett cup eller liga", systemImage: "trophy") {
                            showingCreate = true
                        }
                        Button("Opprett sesong", systemImage: "calendar.badge.plus") {
                            showingCreateSeason = true
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                            .frame(width: 40, height: 40)
                            .background(ATHLTHArenaV3Style.cream, in: Circle())
                    }
                    .accessibilityLabel("Opprett klubbturnering eller sesong")
                }
            }
            .foregroundStyle(ATHLTHArenaV3Style.ink)

            if let loadError {
                Text(loadError)
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }

            HStack {
                Text("Sesonger")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Text("\(seasons.count)")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if seasons.isEmpty {
                Text("Samle ligaer og cuper i én sesong, med egen oversikt og resultathistorikk.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(orderedSeasons) { season in
                NavigationLink {
                    ATHLTHArenaSeasonDetailView(
                        season: season,
                        canManage: canManage
                    )
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar")
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                            .frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(season.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHArenaV3Style.ink)
                            Text(ATHLTHArenaSeasonDate.label(season.startsOn) + " – " +
                                ATHLTHArenaSeasonDate.label(season.endsOn))
                                .font(.caption)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    .padding(12)
                    .background(ATHLTHArenaV3Style.panel())
                }
                .buttonStyle(.plain)
            }

            Divider().opacity(0.45)

            HStack {
                Text("Konkurranser")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Text("\(drafts.count + remote.count + officialTournaments.count)")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if drafts.isEmpty && remote.isEmpty && officialTournaments.isEmpty {
                Text("Når klubben oppretter en liga eller cup, vises den her og i deltakernes Arena.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(officialTournaments.sorted {
                $0.createdAt > $1.createdAt
            }) { tournament in
                NavigationLink {
                    ATHLTHTournamentLiveDetailView(tournament: tournament)
                } label: {
                    competitionRow(
                        title: tournament.title,
                        info: tournament.displayFormatTitle + " · " +
                            (tournament.status == "completed" ? ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført") :
                             tournament.status == "active" ? ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågår") : ATHLTHLocalization.choose(english: "Invitations", norwegian: "Invitasjoner")),
                        symbol: tournament.displayFormatSymbol
                    )
                }
                .buttonStyle(.plain)
            }
            ForEach(remote) { series in
                NavigationLink {
                    ATHLTHArenaOnlineDetailView(series: series)
                } label: {
                    competitionRow(
                        title: series.title,
                        info: series.status == "completed" ? ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført") : ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågår"),
                        symbol: "trophy"
                    )
                }
                .buttonStyle(.plain)
            }
            ForEach(drafts) { draft in
                NavigationLink {
                    ATHLTHTournamentDraftDetailView(
                        draft: draft,
                        onPublished: { _ in
                            var all = ATHLTHTournamentDraftStore.load(
                                session.profile.userID
                            )
                            all.removeAll { $0.id == draft.id }
                            ATHLTHTournamentDraftStore.save(
                                all, owner: session.profile.userID
                            )
                            Task { await reload() }
                        }
                    )
                } label: {
                    let season = seasons.first { $0.id == draft.seasonID }
                    competitionRow(
                        title: draft.title,
                        info: (season?.title ?? ATHLTHLocalization.choose(english: "No season", norwegian: "Uten sesong")) + ATHLTHLocalization.choose(english: " · Draft", norwegian: " · Utkast"),
                        symbol: (draft.singleEventMode ? "flag.checkered" : draft.format.symbol)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
        .task(id: clubID) { await reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
        .fullScreenCover(isPresented: $showingCreate) {
            ATHLTHTournamentCreator(
                preset: .league, fixedClubID: clubID,
                onPublished: { _ in Task { await reload() } }
            ) { draft in
                var all = ATHLTHTournamentDraftStore.load(session.profile.userID)
                all.removeAll { $0.id == draft.id }
                all.insert(draft, at: 0)
                ATHLTHTournamentDraftStore.save(all, owner: session.profile.userID)
                drafts = all.filter { $0.clubID == clubID }
            }
        }
        .fullScreenCover(isPresented: $showingCreateSeason) {
            ATHLTHArenaSeasonCreateView(
                clubs: manageableClubs.filter { $0.id == clubID },
                preselectedClubID: clubID
            ) {
                Task { await reload() }
            }
        }
    }

    private func competitionRow(
        title: String, info: String, symbol: String
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .lineLimit(2)
                Text(info)
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .padding(12)
        .background(ATHLTHArenaV3Style.panel())
    }

    @MainActor
    private func reload() async {
        drafts = ATHLTHTournamentDraftStore.load(session.profile.userID)
            .filter { $0.clubID == clubID }
        do {
            async let eligibleClubs = directory.manageableClubs()
            async let seasonRecords = cloud.loadClubSeasons()
            async let competitions = cloud.loadSeries()
            async let tournaments = tournamentCloud.visibleTournaments()
            let allowed = try await eligibleClubs
            let allSeasons = try await seasonRecords
            let allSeries = try await competitions
            let allTournaments = try await tournaments
            manageableClubs = allowed
            seasons = allSeasons.filter { $0.clubID == clubID }
            remote = allSeries.filter { $0.clubID == clubID }
            officialTournaments = allTournaments.filter { $0.clubID == clubID }
            loadError = nil
        } catch {
            loadError = ATHLTHLocalization.choose(english: "Could not load all of the club's seasons and competitions.", norwegian: "Kunne ikke laste alle klubbens sesonger og konkurranser.")
        }
    }
}
