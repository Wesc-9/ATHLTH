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
        case .league: return "Liga"
        case .groups: return "Gruppeliga"
        case .cup: return "Cup"
        }
    }
    var subtitle: String {
        switch self {
        case .league: return "Én tabell, alle møter alle"
        case .groups: return "Små grupper med egen tabell"
        case .cup: return "Én mot én, utslag til én vinner står igjen"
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
        case .running: return "Løping"
        case .strength: return "Styrke"
        case .cycling: return "Sykling"
        case .walking: return "Gange"
        case .swimming: return "Svømming"
        case .hiking: return "Tur"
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
    var title: String { self == .owner ? "Arrangøren bestemmer" : "Hele gruppen bestemmer" }
    var subtitle: String {
        self == .owner ? "Reglene er fastsatt ved invitasjon." :
          "Alle kan foreslå og stemme. Flertallet bestemmer før start."
    }
}

enum ATHLTHTournamentCadence {
    // Any interval from daily to every fourth week, not only presets.
    static let options = Array(1...28)
    static func title(for days: Int) -> String {
        switch days {
        case 1: return "Hver dag"
        case 2: return "Annenhver dag"
        case 7: return "Hver uke"
        case 14: return "Annenhver uke"
        case 28: return "Hver fjerde uke"
        default: return "Hver \(days). dag"
        }
    }
    static let completionHours = [
        6, 12, 18, 24, 36, 48, 72, 96, 120, 168, 240, 336, 672
    ]
    static func window(_ hours: Int) -> String {
        if hours >= 24 && hours.isMultiple(of: 24) {
            let days = hours / 24
            return days == 1 ? "24 timer" : "\(days) dager"
        }
        return "\(hours) timer"
    }
}

enum ATHLTHTournamentRotationMode: String, Codable, CaseIterable, Identifiable {
    case all, sequence, shuffle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "Samme øvelser hver runde"
        case .sequence: return "Én ny øvelse per runde"
        case .shuffle: return "Tilfeldig uten gjentakelser"
        }
    }
    var detail: String {
        switch self {
        case .all: return "Alle godkjente øvelser inngår i hver runde."
        case .sequence: return "Neste øvelse følger den fastsatte listen."
        case .shuffle: return "Trekningen lagres. En øvelse gjentas først når alle har vært brukt."
        }
    }
}

enum ATHLTHTournamentProofMode: String, Codable, CaseIterable, Identifiable {
    case opponent, verified
    var id: String { rawValue }
    var title: String {
        self == .opponent ? "Motstanderen godkjenner" :
          "Verifisert treningsøkt"
    }
}

enum ATHLTHTournamentExerciseMode: String, Codable, CaseIterable, Identifiable {
    case owner, open, vote
    var id: String { rawValue }
    var title: String {
        switch self {
        case .owner: return "Arrangøren velger"
        case .open: return "Alle kan legge til"
        case .vote: return "Forslag og avstemning"
        }
    }
    var detail: String {
        switch self {
        case .owner: return "Arrangøren setter opp alle øvelsene."
        case .open: return "Deltakerne fyller opp et felles øvelsesprogram."
        case .vote: return "Alle foreslår. Hver får like mange stemmer som øvelser som velges."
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

    var countsForPoints: Bool { false }
    var countsForAdvancement: Bool { false }
    var mayEliminate: Bool { false }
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
                matchups.append((first, "Frirunde"))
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

    func includes(status: String, isMember: Bool, isInvited: Bool) -> Bool {
        guard isMember || isInvited else { return false }
        switch self {
        case .active:
            return !isInvited && ["active", "inviting"].contains(status)
        case .invitations:
            return isInvited && status == "inviting"
        case .finished:
            return ["completed", "cancelled"].contains(status)
        }
    }

    var title: String {
        switch self {
        case .active: return "Pågående"
        case .invitations: return "Invitasjoner"
        case .finished: return "Fullført"
        }
    }
}

enum ATHLTHArenaV3Style {
    static var ink: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.primaryText : Color(red: 0.075, green: 0.080, blue: 0.10) }
    static var secondary: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.mutedText : Color(red: 0.46, green: 0.46, blue: 0.49) }
    static var gold: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.planGoldInk : Color(red: 0.49, green: 0.35, blue: 0.20) }
    static var cream: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.canvasTop : Color(red: 0.975, green: 0.965, blue: 0.946) }
    static var line: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.planGoldRule : Color(red: 0.88, green: 0.86, blue: 0.83) }
    static func panel() -> some View {
        RoundedRectangle(cornerRadius: 21, style: .continuous)
            .fill(Color.white.opacity(0.92))
            .overlay(RoundedRectangle(cornerRadius: 21)
                .stroke(line.opacity(0.65), lineWidth: 0.7))
    }
}

struct ATHLTHArenaV3HomeView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var challenges: ChallengeStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var tournaments: [ATHLTHTournamentDraft] = []
    @State private var legacyDrafts: [ATHLTHArenaCompetitionDraft] = []
    @State private var remoteSeries: [ATHLTHArenaRemoteSeries] = []
    @State private var officialTournaments: [ATHLTHTournamentRemote] = []
    @State private var pendingTournamentIDs: Set<UUID> = []
    @State private var myTournamentIDs: Set<UUID> = []
    @State private var tournamentError: String?
    @State private var selectedFilter: ATHLTHArenaV3Filter = .active
    @State private var showingCompetitionCreation = false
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

    private var visibleChallenges: [ATHLTHChallenge] {
        switch selectedFilter {
        case .active:
            return challengesForUser.filter {
                $0.status != .completed && $0.status != .cancelled &&
                !$0.participants.contains { p in
                    p.userID == session.profile.userID && p.state == .invited
                }
            }
        case .invitations:
            return challenges.incomingInvitations(for: session.profile.userID)
        case .finished:
            return challengesForUser.filter { $0.status == .completed || $0.status == .cancelled }
        }
    }

    private var visibleSeries: [ATHLTHArenaRemoteSeries] {
        guard loadedID == session.profile.userID else { return [] }
        return remoteSeries.filter { item in
            switch selectedFilter {
            case .active: return item.status != "completed" && item.status != "cancelled"
            case .invitations: return item.status == "draft"
            case .finished: return item.status == "completed" || item.status == "cancelled"
            }
        }
    }

    private var visibleOfficialTournaments: [ATHLTHTournamentRemote] {
        officialTournaments.filter { item in
            guard session.signedIn, loadedID == session.profile.userID else { return false }
            return selectedFilter.includes(
                status: item.status,
                isMember: myTournamentIDs.contains(item.id),
                isInvited: pendingTournamentIDs.contains(item.id)
            )
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                header
                createEntry
                competitionsList
                HStack(spacing: 11) {
                    NavigationLink {
                        CommunityGroupsView()
                    } label: {
                        secondaryEntry("Klubber", symbol: "person.3")
                    }
                    NavigationLink {
                        ATHLTHArenaSeasonsDestination()
                    } label: {
                        secondaryEntry("Sesonger", symbol: "chart.bar.xaxis")
                    }
                }
                NavigationLink {
                    ATHLTHTournamentPublicDirectoryView()
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "eye")
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                        VStack(alignment: .leading,spacing: 4) {
                            Text("Utforsk offentlige turneringer")
                                .font(.subheadline.weight(.semibold))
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
                NavigationLink {
                    GhostFriendRaceHubView()
                } label: {
                    HStack {
                        Image(systemName: "bolt")
                        Text("Live Ghost")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .padding(16)
                    .background(ATHLTHArenaV3Style.panel())
                }
                .buttonStyle(.plain)
                if let loadError {
                    Text(loadError)
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                if let tournamentError {
                    Text(tournamentError)
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 36)
            // iPad Studio has a full-width detail column. Do not confine
            // Arena to the 720 pt phone/tablet reading width.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.profile.userID) { await reload() }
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

    private var allCompetitionCount: Int {
        remoteSeries.count + myTournamentIDs.union(pendingTournamentIDs).count +
            challengesForUser.count + tournaments.count + legacyDrafts.count
    }

    private var competitionsList: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Mine konkurranser")
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Text("\(allCompetitionCount)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .monospacedDigit()
            }
            Picker("Konkurranser", selection: $selectedFilter) {
                ForEach(ATHLTHArenaV3Filter.allCases) { filter in
                    Text(filter.title).tag(filter)
                }
            }
            .pickerStyle(.segmented)

            if visibleChallenges.isEmpty && visibleSeries.isEmpty &&
               visibleOfficialTournaments.isEmpty &&
               (selectedFilter != .active ||
                (tournaments.isEmpty && legacyDrafts.isEmpty)) {
                emptyContent
            }
            ForEach(visibleOfficialTournaments.sorted {
                $0.createdAt > $1.createdAt
            }) { tournament in
                NavigationLink {
                    ATHLTHTournamentLiveDetailView(tournament: tournament)
                } label: {
                    competitionRow(
                        title: tournament.title,
                        caption: tournament.displayFormatTitle +
                            (tournament.clubID == nil ? "" : " · Klubb"),
                        status: pendingTournamentIDs.contains(tournament.id)
                            ? "Svar på invitasjon" :
                            tournament.status == "completed" ? "Fullført" :
                            tournament.status == "cancelled" ? "Avlyst" :
                            tournament.status == "inviting" ? "Invitert" : "Pågår",
                        symbol: tournament.displayFormatSymbol
                    )
                }
                .buttonStyle(.plain)
            }
            ForEach(visibleChallenges) { challenge in
                NavigationLink {
                    ChallengeDetailView(challengeID: challenge.id)
                } label: {
                    competitionRow(
                        title: challenge.title,
                        caption: "Duell · \(challenge.sport.title)",
                        status: challenge.status == .completed ? "Fullført" : "Utfordring",
                        symbol: "flag.checkered"
                    )
                }
                .buttonStyle(.plain)
            }
            ForEach(visibleSeries) { item in
                NavigationLink {
                    ATHLTHArenaOnlineDetailView(series: item)
                } label: {
                    competitionRow(
                        title: item.title,
                        caption: item.clubID == nil ? "Arena-serie" : "Klubbkonkurranse",
                        status: item.status == "completed" ? "Fullført" : "Pågår",
                        symbol: "person.3.sequence"
                    )
                }
                .buttonStyle(.plain)
            }
            if selectedFilter == .active {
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
                            caption: "Tidligere Arena-oppsett",
                            status: "Utkast",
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
                            caption: (draft.singleEventMode ? "Enkeltkonkurranse" : draft.format.title) + (draft.clubID == nil ? "" : " · Klubb"),
                            status: "Utkast",
                            symbol: (draft.singleEventMode ? "flag.checkered" : draft.format.symbol)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("ATHLTH / KONKURRANSER")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(2.2)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                Text(ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"))
                    .font(.system(size: 43, weight: .regular, design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Text("Alt du deltar i. På ett sted.")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Spacer()
            Image(systemName: "trophy")
                .font(.system(size: 28, weight: .ultraLight))
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(width: 60, height: 60)
                .background(ATHLTHArenaV3Style.panel())
        }
    }

    private var createEntry: some View {
        Button { showingCompetitionCreation = true } label: {
            HStack(spacing: 15) {
                Image(systemName: "plus")
                    .font(.title3.weight(.medium))
                    .frame(width: 47, height: 47)
                    .background(Color.white.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("Opprett konkurranse")
                        .font(.headline)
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
            .background(ATHLTHArenaV3Style.ink,
                        in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private var emptyContent: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.stack")
                .font(.title2.weight(.ultraLight))
            Text(selectedFilter == .active
                 ? "Ingen konkurranser her ennå" :
                    selectedFilter == .invitations
                 ? "Ingen invitasjoner som venter" : "Ingen avsluttede konkurranser")
                .font(.subheadline)
        }
        .foregroundStyle(ATHLTHArenaV3Style.secondary)
        .frame(maxWidth: .infinity, minHeight: 134)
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

    private func secondaryEntry(_ title: String, symbol: String) -> some View {
        HStack {
            Image(systemName: symbol)
                .foregroundStyle(ATHLTHArenaV3Style.gold)
            Text(title)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption2)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(ATHLTHArenaV3Style.ink)
        .padding(16)
        .background(ATHLTHArenaV3Style.panel())
    }

    @MainActor
    private func reload() async {
        let owner = session.profile.userID
        guard !refreshing, session.signedIn else { return }
        refreshing = true
        defer {
            refreshing = false
            if session.signedIn && session.profile.userID != owner {
                Task { await reload() }
            }
        }
        if loadedID != owner {
            officialTournaments = []
            pendingTournamentIDs = []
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
        } catch {
            guard session.signedIn, session.profile.userID == owner else { return }
            tournamentError = "Turneringer kunne ikke oppdateres: " +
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
                norwegian: "Kunne ikke oppdatere Arena-konkurransene."
            )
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
                            (tournament.status == "completed" ? "Fullført" :
                             tournament.status == "active" ? "Pågår" : "Invitasjoner"),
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
                        info: series.status == "completed" ? "Fullført" : "Pågår",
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
                        info: (season?.title ?? "Uten sesong") + " · Utkast",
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
            loadError = "Kunne ikke laste alle klubbens sesonger og konkurranser."
        }
    }
}
