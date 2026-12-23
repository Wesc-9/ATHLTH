import SwiftUI
import MapKit
import Supabase

private enum ATHLTHTournamentDetailTab: String, CaseIterable, Identifiable {
    case lobby, overview, matches, standings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .lobby: return "Lobby"
        case .overview: return ATHLTHLocalization.choose(english: "Overview", norwegian: "Oversikt")
        case .matches: return ATHLTHLocalization.choose(english: "Matches", norwegian: "Oppgjør")
        case .standings: return ATHLTHLocalization.choose(english: "Table", norwegian: "Tabell")
        }
    }
}

/// The same tournament ID opens from Arena, invitations and its club overview.
/// Never render a provisional match report as an official winner.
enum ATHLTHCompetitionResultPolicy {
    static func leagueWinner(_ standings: [ATHLTHTournamentStandingRemote], eligible: Set<UUID>) -> UUID? {
        let first = standings.filter { $0.groupIndex == nil && $0.rank == 1 }
        guard first.count == 1, let leader = first.first, leader.played > 0,
              eligible.contains(leader.userID) else { return nil }
        return leader.userID
    }
}

struct ATHLTHTournamentLiveDetailView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var library: ExerciseLibraryStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    @EnvironmentObject private var warmupSettings: AppSettingsStore
    @EnvironmentObject private var warmupGear: ProfileGearStore
    @EnvironmentObject private var warmupPhone: IPhoneWorkoutStore
    @EnvironmentObject private var warmupWatch: AppleWatchConnectionStore
    @EnvironmentObject private var warmupSpotify: SpotifyPlaybackStore
    @EnvironmentObject private var warmupMirroring: WorkoutMirroringStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var lobbyWidth: CGFloat = 0

    let tournament: ATHLTHTournamentRemote
    var openChatInitially = false
    var calendarOverview = false
    @Environment(\.dismiss) private var dismiss
    @State private var calendarExercisesExpanded = false
    @State private var latest: ATHLTHTournamentRemote?
    @State private var entries: [ATHLTHTournamentRemoteEntry] = []
    @State private var matches: [ATHLTHTournamentRemoteMatch] = []
    @State private var confirmedStandings: [ATHLTHTournamentStandingRemote] = []
    @State private var athleteProgress: [ATHLTHTournamentAthleteProgress] = []
    @State private var lobbyExerciseProgress: [ATHLTHSharedEventExerciseRow] = []
    @State private var names: [UUID: String] = [:]
    @State private var exerciseCandidates: [ATHLTHTournamentExerciseCandidateRemote] = []
    @State private var exerciseNames: [UUID: String] = [:]
    @State private var exerciseActivities: [UUID: ATHLTHTournamentActivity] = [:]
    @State private var exerciseLoadFailed = false
    @State private var unreadLobbyMessages = 0
    @State private var reviewedExerciseSignatures: [UUID: String]? = nil
    @State private var changedCompetitionExercises: Set<UUID> = []
    @State private var removedCompetitionExercises = 0
    @State private var exerciseReviewAccount: UUID? = nil
    @State private var paceGate: ATHLTHCompetitionPaceGate = .unavailable
    @State private var selection: ATHLTHTournamentDetailTab = .overview
    @State private var requestedLobbySection: String? = nil
    @State private var lobbyNavigationRequest = UUID()
    @State private var showingMatchReport: ATHLTHTournamentRemoteMatch?
    @State private var editingExerciseDeadlines: ATHLTHTournamentRemoteMatch?
    @State private var busy = false
    @State private var publishingFeed = false
    @State private var loading = true
    @State private var reloading = false
    @State private var reloadRequested = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var visibleMatchLimit = 80
    @State private var selectedGroup = 0
    @State private var pendingWithdrawal: UUID?
    @State private var showingCancelConfirmation = false
    @State private var nextSeasonDraft: ATHLTHTournamentDraft?
    @State private var continuationExists = false
    @State private var checkingSeasonRenewal = false
    @State private var seasonNotice: String?
    @State private var visibleSeasons: [ATHLTHTournamentRemote] = []
    @State private var showAllSeasons = false
    @State private var historyExpanded = false
    @State private var participantsExpanded = false
    @State private var launchingWarmup = false
    @State private var warmupPreferenceRevision = 0

    private let cloud = ATHLTHTournamentCloudService()

    private var current: ATHLTHTournamentRemote { latest ?? tournament }
    private var userID: UUID { session.profile.userID }
    private var myEntry: ATHLTHTournamentRemoteEntry? {
        entries.first { $0.userID == userID }
    }
    private var confirmedEntries: [ATHLTHTournamentRemoteEntry] {
        entries.filter { $0.response == "accepted" && $0.removedAt == nil }.sorted { $0.seed < $1.seed }
    }
    private var isOwner: Bool { current.ownerID == userID }
    private var pendingCount: Int { entries.filter { $0.response == "invited" && $0.removedAt == nil }.count }
    private var minimumAthletes: Int {
        current.minimumAthletes
    }
    private var readyToStart: Bool {
        (current.isDuel ? confirmedEntries.count == 2 : confirmedEntries.count >= minimumAthletes) &&
        (current.unansweredPolicy != "replace" ||
         current.replacementUntil == nil) &&
        pendingCount == 0 &&
        confirmedEntries.allSatisfy {
            $0.isReady && $0.agreedRuleVersion == current.ruleVersion
        } &&
        current.rulesConfirmedAt != nil &&
        current.exerciseSelectionFinalizedAt != nil && paceGate.permitsStart
    }
    private var visibleRoundComplete: Bool {
        matches.contains { match in
            !match.isWarmup && match.status == "confirmed" &&
            !matches.contains { other in
                other.phase == match.phase &&
                other.roundNumber == match.roundNumber &&
                other.groupIndex == match.groupIndex &&
                !other.isBye && other.status != "confirmed"
            }
        }
    }
    private var visibleGroups: [Int] {
        Array(Set(confirmedEntries.compactMap(\.groupIndex))).sorted()
    }
    private var verifiedMatches: [ATHLTHTournamentRemoteMatch] {
        matches.filter { $0.isVerified }
    }

    private var needsLobbyAction: Bool {
        guard hasLoaded, current.status == "inviting", let mine = myEntry, mine.removedAt == nil else { return false }
        if mine.response == "invited" { return mine.expiresAt.map { $0 > Date() } ?? false }
        guard mine.response == "accepted" else { return false }
        return mine.agreedRuleVersion != current.ruleVersion || !mine.isReady || paceGate.myPending ||
            (isOwner && current.exerciseSelectionFinalizedAt == nil) ||
            (isOwner && readyToStart && current.startMode == "manual")
    }

    private var showsStudioLobbyRail: Bool {
        ATHLTHDeviceRole.isIPad && ATHLTHStudioWorkspaceLayout.usesDetailRail(
            width: lobbyWidth, accessibility: dynamicTypeSize.isAccessibilitySize
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
        ATHLTHLobbyPage {
                heading
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(12)
                        .background(ATHLTHArenaV3Style.panel())
                }
                if session.signedIn, current.status == "active", current.raceRules.routeID != nil,
                   myEntry?.response == "accepted", myEntry?.removedAt == nil {
                    competitionLiveGhostCard
                }
                Group {
                    if showsStudioLobbyRail {
                        Color.clear.frame(height: 1).accessibilityHidden(true)
                    } else {
                        ATHLTHLobbyTabs(tabs: current.singleEventMode ? [.overview, .lobby] : ATHLTHTournamentDetailTab.allCases,
                                        selection: $selection, title: { $0.title })
                    }
                }
                .id("competition-lobby-navigation")
                if loading {
                    ProgressView("Laster konkurranse…")
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    switch selection {
                    case .lobby:
                        VStack(alignment: .leading, spacing: 16) {
                if current.status == "inviting" {
                    if let plan = availableWarmup { preStartWarmupCard(plan) }
                    else if canChoosePersonalWarmup { personalWarmupMenu }
                    invitationSection
                }
                if myEntry?.removedAt == nil,
                   myEntry?.response == "accepted" || myEntry?.response == "invited",
                   current.status != "cancelled" {
                    ATHLTHCompetitionPaceCard(tournamentID: current.id, userID: userID,
                        canEdit: current.status == "inviting",
                        names: names,
                        acceptedIDs: Set(confirmedEntries.filter { $0.removedAt == nil }.map(\.userID)),
                        results: lobbyExerciseProgress,
                        onGateChange: { paceGate = $0 },
                        runningExercises: exerciseCandidates.filter {
                            $0.selectedPosition != nil && exerciseActivities[$0.lookupID] == .running
                        }.sorted { ($0.selectedPosition ?? 0) < ($1.selectedPosition ?? 0) }.map {
                            ATHLTHCompetitionPaceExercise(id: $0.id, name: exerciseNames[$0.lookupID] ?? ATHLTHLocalization.choose(english: "Running exercise", norwegian: "Løpeøvelse"))
                        })
                }
                        ATHLTHTournamentLobbyView(
                            tournament: current,
                            entries: entries,
                            names: names,
                            matches: matches,
                            openChatInitially: openChatInitially,
                            requestedSection: requestedLobbySection,
                            navigationRequest: lobbyNavigationRequest,
                            paceGate: paceGate,
                            changedExerciseIDs: changedCompetitionExercises,
                            removedExerciseCount: removedCompetitionExercises
                        ) {
                            await reload()
                        }
                        }
                    case .overview:
                        VStack(alignment: .leading, spacing: 16) {
                            ATHLTHTrainTogetherSurface(spacing: 10) {
                                HStack {
                                    Text("Oversikt").font(.headline)
                                    Spacer()
                                    Text(ATHLTHLocalization.choose(english: "\(current.exerciseCount) exercises", norwegian: "\(current.exerciseCount) øvelser")).font(.caption).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 8) {
                                    overviewShortcut(ATHLTHLocalization.choose(english: "Rules", norwegian: "Regler"), symbol: "checkmark.seal", section: "rules", proxy: proxy)
                                    overviewShortcut(ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"), symbol: "list.bullet.rectangle", section: "exercises", proxy: proxy)
                                    overviewShortcut(ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere"), symbol: "person.2", section: "members", proxy: proxy)
                                    if myEntry?.removedAt == nil && ["invited", "accepted"].contains(myEntry?.response ?? "") {
                                        overviewShortcut("Chat", symbol: "bubble.left.and.bubble.right", section: "chat", proxy: proxy)
                                    }
                                }
                            }
                            if calendarOverview {
                                ATHLTHTrainTogetherSurface {
                                    DisclosureGroup(isExpanded: $calendarExercisesExpanded) { competitionExercises } label: {
                                        Label("Øvelser og deløkter", systemImage: "list.bullet.rectangle").font(.headline)
                                    }
                                }
                                .id("calendar-competition-exercises")
                                eventInformation
                                if current.status == "active" || current.status == "completed" {
                                    if current.singleEventMode { singleEventSection.id("calendar-competition-results") }
                                    else if confirmedEntries.contains(where: { $0.userID == userID && $0.removedAt == nil }) {
                                        ATHLTHTournamentMyExercisesView(tournament: current, matches: matches, userID: userID)
                                    }
                                }
                            } else if current.status != "inviting" { overview }
                        }
                    case .matches:
                        if current.singleEventMode {
                            singleEventSection
                        } else {
                        VStack(alignment: .leading,spacing: 18) {
                            if ["active", "completed"].contains(current.status),
                               confirmedEntries.contains(where: { $0.userID == userID && $0.removedAt == nil }) {
                                ATHLTHTournamentMyExercisesView(
                                    tournament: current,
                                    matches: matches,
                                    userID: userID
                                )
                            }
                            allMatchesSection
                        }
                        }
                    case .standings:
                        if current.singleEventMode {
                            singleEventSection
                        } else { standingsSection }
                    }
                }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if calendarOverview && selection == .overview {
                VStack(spacing: 8) {
                    if needsLobbyAction {
                        ATHLTHLobbyApprovalAction(title: ATHLTHLocalization.choose(english: "To approve", norwegian: "Til godkjenning")) {
                            requestedLobbySection = "rules"; lobbyNavigationRequest = UUID(); selection = .lobby
                            proxy.scrollTo("competition-lobby-navigation", anchor: .top)
                        }
                    }
                    HStack(spacing: 10) {
                        Button { selection = .lobby; proxy.scrollTo("competition-lobby-navigation", anchor: .top) } label: {
                            Label("Åpne lobby", systemImage: "person.2").frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                        if current.status == "completed" {
                            Button {
                                if current.singleEventMode { proxy.scrollTo("calendar-competition-results", anchor: .top) }
                                else { selection = .standings; proxy.scrollTo("competition-lobby-navigation", anchor: .top) }
                            } label: { Label("Se resultat", systemImage: "chart.bar.xaxis").frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(.borderedProminent)
                        } else if current.status == "active", myEntry?.response == "accepted", myEntry?.removedAt == nil {
                            Button {
                                if current.singleEventMode { calendarExercisesExpanded = true; proxy.scrollTo("calendar-competition-exercises", anchor: .top) }
                                else { selection = .matches; proxy.scrollTo("competition-lobby-navigation", anchor: .top) }
                            } label: { Label("Til øktene", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(.borderedProminent)
                        }
                    }.padding(.horizontal, 16)
                }.padding(.vertical, 10).background(ATHLTHTrainTogetherDesign.canvas)
            } else if needsLobbyAction {
                ATHLTHLobbyApprovalAction(title: ATHLTHLocalization.choose(english: "To approve", norwegian: "Til godkjenning")) {
                    requestedLobbySection = "rules"
                    lobbyNavigationRequest = UUID()
                    selection = .lobby
                    proxy.scrollTo("competition-lobby-navigation", anchor: .top)
                }
            }
        }
        .safeAreaInset(edge: .leading, spacing: 0) {
            if showsStudioLobbyRail {
                studioLobbyRail(proxy: proxy)
                    .frame(width: 190)
            }
        }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            if ATHLTHDeviceRole.isIPad { lobbyWidth = width }
        }
        .navigationTitle(current.displayFormatTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if calendarOverview {
                ToolbarItem(placement: .topBarLeading) {
                    Button { selection = selection == .lobby ? .overview : .lobby } label: { Label(selection == .lobby ? ATHLTHLocalization.choose(english: "Workout overview", norwegian: "Øktoversikt") : ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"), systemImage: "trophy") }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Ferdig") { dismiss() } }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ATHLTHTournamentGroupConversationView(tournament: current)
                } label: {
                    Image(systemName: "bubble.left.and.bubble.right")
                }
                .accessibilityLabel("Konkurransesamtale")
            }
            if isOwner && current.status == "inviting" {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingCancelConfirmation = true
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avlys"))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.red)
                    }
                    .disabled(busy)
                    .accessibilityLabel("Avlys turnering")
                }
            }
        }
        .sheet(isPresented: $showingCancelConfirmation) {
            ATHLTHCompetitionConfirmationCard(
                title: ATHLTHLocalization.choose(english: "Call off the competition?", norwegian: "Avlyse konkurransen?"),
                message: ATHLTHLocalization.choose(english: "The invitations end. The setup stays in your history.", norwegian: "Invitasjonene avsluttes. Oppsettet blir stående i historikken."),
                actionTitle: ATHLTHLocalization.choose(english: "Call off competition", norwegian: "Avlys konkurransen"),
                onConfirm: { Task { await cancel() } }
            )
        }
        .sheet(isPresented: Binding(
            get: { pendingWithdrawal != nil },
            set: { if !$0 { pendingWithdrawal = nil } }
        )) {
            ATHLTHCompetitionConfirmationCard(
                title: ATHLTHLocalization.choose(english: "Withdraw the invitation?", norwegian: "Trekke invitasjonen?"),
                message: ATHLTHLocalization.choose(english: "The participant is removed from the invitation list. Other replies are kept.", norwegian: "Deltakeren tas ut av invitasjonslisten. Andre svar beholdes."),
                actionTitle: ATHLTHLocalization.choose(english: "Withdraw invitation", norwegian: "Trekk invitasjonen"),
                onConfirm: {
                    guard let selected = pendingWithdrawal else { return }
                    pendingWithdrawal = nil
                    Task { await withdraw(selected) }
                }
            )
        }
        .refreshable { await reload() }
        .task(id: current.id) {
            if openChatInitially { selection = .lobby }
            await reload()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { break }
                guard scenePhase == .active, !busy, !Task.isCancelled else { continue }
                guard current.status == "inviting" || current.status == "active" else { break }
                await reload()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
        .onChange(of: selection) { _, selected in
            if selected == .overview { Task { await reload() } }
        }
        .fullScreenCover(item: $nextSeasonDraft) { draft in
            ATHLTHTournamentCreator(
                preset: draft.format,
                fixedClubID: draft.clubID,
                continuation: draft,
                fixedInvitees: draft.competitionSettings.race.duelMode == true ? draft.participants.filter { $0.id != userID } : nil,
                onPublished: { _ in
                    nextSeasonDraft = nil
                    continuationExists = true
                    seasonNotice = draft.competitionSettings.race.duelMode == true ? ATHLTHLocalization.choose(english: "Rematch sent as a new invitation.", norwegian: "Rematch sendt som ny invitasjon.") : ATHLTHLocalization.choose(english: "New season created. Last season's results are preserved.", norwegian: "Ny sesong opprettet. Forrige sesongs resultater er bevart.")
                    Task { await reload() }
                },
                onSave: { newDraft in
                    var stored = ATHLTHTournamentDraftStore.load(userID)
                    stored.append(newDraft)
                    ATHLTHTournamentDraftStore.save(stored, owner: userID)
                    nextSeasonDraft = nil
                    seasonNotice = draft.competitionSettings.race.duelMode == true ? ATHLTHLocalization.choose(english: "Rematch saved as a draft.", norwegian: "Rematch lagret som utkast.") : ATHLTHLocalization.choose(english: "The next season is saved as a draft in Arena.", norwegian: "Neste sesong er lagret som utkast i Arena.")
                }
            )
        }
        .alert(ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"), isPresented: Binding(
            get: { seasonNotice != nil },
            set: { if !$0 { seasonNotice = nil } }
        )) {
            Button("OK") { seasonNotice = nil }
        } message: {
            Text(seasonNotice ?? "")
        }
        .fullScreenCover(item: $editingExerciseDeadlines) { match in
            ATHLTHTournamentExerciseDeadlineEditor(match: match) {
                await reload()
            }
        }
        .fullScreenCover(item: $showingMatchReport) { match in
            ATHLTHTournamentMatchReportView(match: match, names: names) {
                home, away, note in
                try await cloud.propose(
                    matchID: match.id,
                    homeScore: home,
                    awayScore: away,
                    evidence: note
                )
                await reload()
            }
        }
    }

    private var competitionLiveGhostCard: some View {
        let accepted = Set(confirmedEntries.filter { $0.removedAt == nil }.map(\.userID))
        let sessions = realtime.visibleLiveSessions.filter { candidate in
            candidate.isActive && candidate.activity == "running" && candidate.endedAt == nil &&
            candidate.ghostChallengeID == nil &&
            ATHLTHCompetitionLiveWindowPolicy.mayFollow(owner: candidate.ownerID, viewer: userID,
                accepted: accepted, route: current.raceRules.routeID, liveRoute: candidate.routeKey,
                started: candidate.startedAt, signal: current.raceSignalAt,
                updated: candidate.updatedAt, deadline: current.raceRules.endDate)
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Live Ghost Race").font(.headline)
            Text(current.raceRules.routeName).font(.subheadline)
            Text("Følg en deltaker som deler et aktivt løp på konkurranseruten. Dette starter ikke en ny treningsøkt.")
                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            ForEach(sessions) { opponent in
                Button {
                    guard session.signedIn, current.status == "active",
                          myEntry?.response == "accepted", myEntry?.removedAt == nil,
                          ATHLTHCompetitionLiveWindowPolicy.mayFollow(owner: opponent.ownerID, viewer: userID,
                            accepted: Set(confirmedEntries.filter { $0.removedAt == nil }.map(\.userID)),
                            route: current.raceRules.routeID, liveRoute: opponent.routeKey,
                            started: opponent.startedAt, signal: current.raceSignalAt,
                            updated: opponent.updatedAt, deadline: current.raceRules.endDate) else { return }
                    realtime.selectLiveGhost(opponent)
                } label: {
                    HStack {
                        Text(names[opponent.ownerID] ?? ATHLTHLocalization.choose(english: "Participant", norwegian: "Deltaker"))
                        Spacer()
                        Image(systemName: realtime.selectedLiveGhostSession?.id == opponent.id
                              ? "checkmark.circle.fill" : "chevron.right")
                    }
                }.buttonStyle(.bordered)
            }
            if sessions.isEmpty {
                Text("Ingen synlige løpere på ruten akkurat nå.").font(.caption)
            }
            Button("Oppdater løpere") {
                Task { await realtime.refreshVisibleLiveSessions() }
            }.font(.caption)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
        .task(id: current.id) { await realtime.refreshVisibleLiveSessions() }
    }

    private func studioLobbyRail(proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(current.displayFormatTitle.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .padding(.bottom, 6)
                ForEach(current.singleEventMode ? [ATHLTHTournamentDetailTab.overview, .lobby] : ATHLTHTournamentDetailTab.allCases) { tab in
                    studioLobbyButton(tab.title,
                        symbol: tab == .overview ? "square.grid.2x2" : tab == .lobby ? "person.2" : tab == .matches ? "list.bullet.rectangle" : "chart.bar.xaxis",
                        selected: selection == tab) {
                        requestedLobbySection = nil
                        selection = tab
                        proxy.scrollTo("competition-lobby-navigation", anchor: .top)
                    }
                }
                Divider().padding(.vertical, 6)
                ForEach(["rules", "exercises", "members"], id: \.self) { section in
                    studioLobbyButton(section == "rules" ? ATHLTHLocalization.choose(english: "Rules", norwegian: "Regler") : section == "exercises" ? ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser") : ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere"),
                        symbol: section == "rules" ? "checkmark.seal" : section == "exercises" ? "list.bullet.rectangle" : "person.2",
                        selected: selection == .lobby && requestedLobbySection == section) {
                        requestedLobbySection = section
                        lobbyNavigationRequest = UUID()
                        selection = .lobby
                        proxy.scrollTo("competition-lobby-navigation", anchor: .top)
                    }
                }
                NavigationLink {
                    ATHLTHTournamentGroupConversationView(tournament: current)
                } label: {
                    Label("Samtale", systemImage: "bubble.left.and.bubble.right")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.plain)
            }
            .padding(12)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(ATHLTHTrainTogetherDesign.canvas)
        .accessibilityIdentifier("athlth-ipad-competition-lobby-rail")
    }

    private func studioLobbyButton(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(selected ? .semibold : .medium))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 8)
                .background(selected ? ATHLTHArenaV3Style.gold.opacity(0.19) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func overviewShortcut(_ title: String, symbol: String, section: String, proxy: ScrollViewProxy) -> some View {
        Button {
            requestedLobbySection = section
            lobbyNavigationRequest = UUID()
            selection = .lobby
            proxy.scrollTo("competition-lobby-navigation", anchor: .top)
        } label: {
            ATHLTHLobbyShortcutLabel(title: title, symbol: symbol,
                detail: section == "members" ? ATHLTHLocalization.choose(english: "\(confirmedEntries.count) of \(confirmedEntries.count + pendingCount)", norwegian: "\(confirmedEntries.count) av \(confirmedEntries.count + pendingCount)") : nil,
                unread: section == "chat" ? unreadLobbyMessages : 0)
        }.buttonStyle(.plain)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 9) {
                Text((current.displayFormatTitle + " · " + statusLabel).uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.8)
                    .foregroundStyle(Color(red: 0.92, green: 0.83, blue: 0.65))
                Text(current.title)
                    .font(.system(size: 33, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                ATHLTHLobbyScheduleHint(date: current.startMode == "scheduled" ? current.plannedStartsAt : nil,
                    terminalLabel: current.status == "cancelled" ? ATHLTHLocalization.choose(english: "Called off", norwegian: "Avlyst") : current.status == "completed" ? ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført") : nil,
                    started: current.status == "active")
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ATHLTHLobbyHeroBackground() }
            if hasLoaded { lobbyStatus }
            ATHLTHLobbyScheduleCard(
                date: current.startedAt ?? (current.startMode == "scheduled" ? current.plannedStartsAt : nil),
                unscheduledText: current.startMode == "manual" ? ATHLTHLocalization.choose(english: "When the organizer starts", norwegian: "Når arrangøren starter") : ATHLTHLocalization.choose(english: "When everyone is ready", norwegian: "Når alle er klare"),
                place: current.meetingPlace.flatMap { $0.isEmpty ? nil : ATHLTHMapPointPlaceholder.localized($0) } ?? ATHLTHLocalization.choose(english: "Train wherever you like", norwegian: "Tren hvor du vil"),
                workoutTitle: current.title,
                environment: current.requiredEnvironment == "any" ? ATHLTHLocalization.choose(english: "Any environment", norwegian: "Valgfritt") : ATHLTHCompetitionEnvironment(rawValue: current.requiredEnvironment)?.title,
                informationTitle: ATHLTHLocalization.choose(english: "Competition information", norwegian: "Konkurranseinformasjon")
            )
            if hasLoaded {
                ATHLTHLobbyPeopleCard(markers: entries.filter { $0.removedAt == nil && ($0.response == "accepted" || $0.response == "invited") }.map { entry in
                    let invited = entry.response == "invited"
                    let ready = current.status == "inviting" && !invited && entry.isReady
                    let activity = athleteProgress.first { $0.userID == entry.userID }
                    let label = current.status == "inviting" ? (ready ? ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar") : ATHLTHLocalization.choose(english: "Not ready", norwegian: "Ikke klar"))
                        : current.status == "active" ? (activity?.label ?? ATHLTHLocalization.choose(english: "Waiting for status", norwegian: "Venter på status")) : statusLabel
                    return ATHLTHLobbyTrackMarker(id: entry.userID, name: name(entry.userID),
                          profile: social.profile(for: entry.userID), accepted: !invited,
                          status: invited ? ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert") : label, readyForStart: ready)
                }, duel: current.isDuel)
            }
            if !current.isDuel { competitionSummary }
            HStack(spacing: 13) {
                if current.isDuel {
                    Label(ATHLTHLocalization.choose(english: "\(confirmedEntries.count)/\(confirmedEntries.count + pendingCount) confirmed", norwegian: "\(confirmedEntries.count)/\(confirmedEntries.count + pendingCount) bekreftet"), systemImage: "person.2")
                }
                if !current.singleEventMode {
                    Label(ATHLTHLocalization.choose(english: "\(verifiedMatches.filter { !$0.isWarmup }.count) approved", norwegian: "\(verifiedMatches.filter { !$0.isWarmup }.count) godkjent"),
                          systemImage: "checkmark.shield")
                }
            }
            .font(.caption)
            .foregroundStyle(ATHLTHArenaV3Style.secondary)
            if current.status == "inviting" {
                Text(current.startMode == "scheduled"
                     ? ATHLTHLocalization.choose(english: "Starts at the chosen time when everyone is ready", norwegian: "Starter ved valgt tidspunkt når alle er klare")
                     : current.startMode == "when_ready"
                     ? ATHLTHLocalization.choose(english: "Starts automatically when everyone is ready", norwegian: "Starter automatisk når alle er klare")
                     : ATHLTHLocalization.choose(english: "The organizer starts when everyone is ready", norwegian: "Arrangøren starter når alle er klare"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if current.clubID != nil {
                Label(ATHLTHLocalization.choose(english: "Club tournament", norwegian: "Klubbturnering") +
                      (current.seasonID == nil ? "" : ATHLTHLocalization.choose(english: " · Season", norwegian: " · Sesong")),
                      systemImage: "shield")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            if let season = current.seasonLabel {
                Label(season, systemImage: "calendar").font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            if current.isDuel && current.status == "completed" {
                if ATHLTHDuelRematch.canRematch(current, entries: entries, userID: userID) {
                    Button {
                        Task { await prepareRematch() }
                    } label: {
                        Label(continuationExists ? ATHLTHLocalization.choose(english: "Rematch already created", norwegian: "Rematch allerede opprettet") : ATHLTHLocalization.choose(english: "Take the rematch", norwegian: "Ta rematch"), systemImage: "arrow.clockwise.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white).frame(maxWidth: .infinity)
                            .padding(15).background(ATHLTHArenaV3Style.ink, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(.plain).disabled(checkingSeasonRenewal || continuationExists)
                    Text("Din tur til å velge øvelsene. Bruk de samme eller velg nye, og send en ny invitasjon.")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                } else if current.ownerID == userID {
                    Text("Motstanderen får velge øvelsene ved rematch.")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            if !current.singleEventMode &&
               ATHLTHTournamentSeasonContinuation.canContinue(
                format: current.format,
                status: current.status,
                ownerID: current.ownerID,
                currentUserID: userID
            ) {
                Button {
                    Task { await prepareNextSeason() }
                } label: {
                    HStack(spacing: 10) {
                        if checkingSeasonRenewal {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "arrow.clockwise.circle")
                        }
                        Text("Fortsett til neste sesong")
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(15)
                    .background(ATHLTHArenaV3Style.ink,
                                in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .disabled(checkingSeasonRenewal || continuationExists)
                .accessibilityIdentifier("athlth-tournament-next-season")
                Text(
                    ATHLTHLocalization.choose(english: "The new season gets its own table, new invitations and points reset. ", norwegian: "Ny sesong får egen tabell, nye invitasjoner og nullstilte poeng. ") +
                    ATHLTHLocalization.choose(english: "The previous season stays in your history.", norwegian: "Tidligere sesong forblir i historikken.")
                )
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if current.status == "completed" && isOwner &&
               current.allowFeedPost {
                if current.feedPublishedAt == nil {
                    Button {
                        Task { await publishToFeed() }
                    } label: {
                        HStack(spacing: 10) {
                            if publishingFeed { ProgressView() }
                            else { Image(systemName: "square.and.arrow.up") }
                            Text("Publiser konkurransen i Feed")
                            Spacer()
                            Image(systemName: "arrow.right")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        .padding(14)
                        .background(ATHLTHArenaV3Style.panel())
                    }
                    .disabled(publishingFeed)
                } else {
                    Label("Konkurransen er delt i vennefeeden",
                          systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
            }
            if current.status == "completed", let winner = champion {
                ATHLTHWinnerBadge(name: name(winner))
            }
        }
    }

    private var competitionSummary: some View {
        HStack(spacing: 0) {
            summaryMetric(ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"), value: String(current.exerciseCount), icon: "list.bullet")
            Divider().frame(height: 42)
            summaryMetric(ATHLTHLocalization.choose(english: "Confirmed", norwegian: "Bekreftet"), value: String(confirmedEntries.count), icon: "person.2")
            Divider().frame(height: 42)
            summaryMetric(ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert"), value: String(pendingCount), icon: "envelope")
        }
        .padding(.vertical, 16)
        .background(ATHLTHArenaV3Style.panel())
    }

    private func summaryMetric(_ title: String, value: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.gold)
            Text(value).font(.system(size: 25, weight: .medium, design: .serif))
                .monospacedDigit()
            Text(title).font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var lobbyStatus: some View {
        let relevant = entries.filter { $0.removedAt == nil && ($0.response == "accepted" || $0.response == "invited") }
        let total = relevant.count
        let accepted = relevant.filter { $0.response == "accepted" }
        let approved = current.rulesConfirmedAt == nil || current.exerciseSelectionFinalizedAt == nil
            ? 0 : accepted.filter { $0.agreedRuleVersion == current.ruleVersion }.count
        let ready = accepted.filter { $0.isReady && $0.agreedRuleVersion == current.ruleVersion }.count
        let effectiveApproved = current.status == "inviting" && !paceGate.permitsStart
            ? min(approved, max(0, accepted.count - 1)) : approved
        let phase = ATHLTHLobbyPhase.resolve(
            total: total, accepted: accepted.count, approved: effectiveApproved, ready: ready,
            started: current.status == "active",
            training: current.status == "active" && (athleteProgress.contains { $0.phase == "training" } || !lobbyExerciseProgress.isEmpty),
            completed: current.status == "completed", cancelled: current.status == "cancelled"
        )
        let markers = relevant.map { entry -> ATHLTHLobbyTrackMarker in
            let activity = athleteProgress.first { $0.userID == entry.userID }
            let rows = lobbyExerciseProgress.filter { $0.userID == entry.userID }
            let done = Set(rows.filter { ["approved", "auto_approved"].contains($0.progress) }.map(\.candidateID)).count
            let exerciseTotal = max(current.exerciseCount, Set(rows.map(\.candidateID)).count)
            let fraction: Double? = !rows.isEmpty && exerciseTotal > 0 ? Double(done) / Double(exerciseTotal)
                : activity?.phase == "finished" ? 1
                : current.status == "active" && activity?.phase == "training" ? nil
                : current.status == "active" && activity == nil ? nil : 0
            return .init(id: entry.userID, name: name(entry.userID), profile: social.profile(for: entry.userID),
                         accepted: entry.response == "accepted", fraction: fraction,
                         metric: !rows.isEmpty && exerciseTotal > 0 ? ATHLTHLocalization.choose(english: "\(done)/\(exerciseTotal) approved", norwegian: "\(done)/\(exerciseTotal) godkjent") : activity?.label,
                         approvedForStart: current.rulesConfirmedAt != nil && current.exerciseSelectionFinalizedAt != nil
                            ? entry.agreedRuleVersion == current.ruleVersion : nil,
                         readyForStart: entry.isReady && entry.agreedRuleVersion == current.ruleVersion && paceGate.permitsStart)
        }
        return ATHLTHLobbyStatusCard(phase: phase, total: total, accepted: accepted.count, approved: effectiveApproved, ready: ready,
                                     detail: current.status == "inviting" && myEntry?.response == "accepted" ? paceGate.detail : nil,
                                     markers: markers, viewerID: userID)
    }

    private var statusLabel: String {
        switch current.status {
        case "active": return ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågår")
        case "completed": return ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført")
        case "cancelled": return ATHLTHLocalization.choose(english: "Called off", norwegian: "Avlyst")
        default: return ATHLTHLocalization.choose(english: "Invitations", norwegian: "Invitasjoner")
        }
    }

    private var champion: UUID? {
        if current.format == .league && !current.singleEventMode && !current.isDuel {
            return ATHLTHCompetitionResultPolicy.leagueWinner(confirmedStandings,
                eligible: Set(confirmedEntries.map(\.userID)))
        }
        guard current.format == .cup || current.format == .groups else {
            return nil
        }
        let phase: ATHLTHTournamentPhase =
            current.format == .cup ? .cup : .playoff
        let rounds = matches.filter { $0.phase == phase }
        guard let last = rounds.map(\.roundNumber).max() else { return nil }
        let finals = rounds.filter { $0.roundNumber == last && !$0.isBye }
        guard finals.count == 1, let final = finals.first, final.isVerified else { return nil }
        return final.winnerID
    }

    private var canChoosePersonalWarmup: Bool {
        guard session.signedIn, let me = myEntry, current.raceRules.sharedWarmup == nil else { return false }
        return ATHLTHCompetitionWarmupPlan.permitsStart(status: current.status,
            response: me.response, removed: me.removedAt != nil, ready: me.isReady)
    }

    private var personalWarmupMenu: some View {
        Menu {
            ForEach([5, 10, 15, 20], id: \.self) { minutes in
                Button(ATHLTHLocalization.choose(english: "Walk · \(minutes) min", norwegian: "Gå · \(minutes) min")) { choosePersonalWarmup(.walking, minutes: minutes) }
                Button(ATHLTHLocalization.choose(english: "Run · \(minutes) min", norwegian: "Løping · \(minutes) min")) { choosePersonalWarmup(.running, minutes: minutes) }
            }
            if availableWarmup != nil {
                Button("Fjern oppvarming", role: .destructive) {
                    guard canChoosePersonalWarmup else { return }
                    ATHLTHCompetitionWarmupPlan.storePersonal(nil, owner: userID, competition: current.id)
                    warmupPreferenceRevision += 1
                }
            }
        } label: {
            Label(availableWarmup == nil ? ATHLTHLocalization.choose(english: "Add your own warm-up", norwegian: "Legg til egen oppvarming") : ATHLTHLocalization.choose(english: "Edit your own warm-up", norwegian: "Endre egen oppvarming"), systemImage: "figure.walk")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .disabled(busy || launchingWarmup)
    }

    private func choosePersonalWarmup(_ activity: ATHLTHTournamentActivity, minutes: Int) {
        guard canChoosePersonalWarmup, !busy, !launchingWarmup else { return }
        let plan = ATHLTHCompetitionWarmupPlan(activity: activity, durationMinutes: minutes)
        guard plan.isValid else { return }
        ATHLTHCompetitionWarmupPlan.storePersonal(plan, owner: userID, competition: current.id)
        warmupPreferenceRevision += 1
    }

    private var availableWarmup: ATHLTHCompetitionWarmupPlan? {
        _ = warmupPreferenceRevision
        guard session.signedIn, let me = myEntry,
              ATHLTHCompetitionWarmupPlan.permitsStart(status: current.status,
                  response: me.response, removed: me.removedAt != nil, ready: me.isReady) else { return nil }
        let shared = current.raceRules.sharedWarmup
        return (shared ?? ATHLTHCompetitionWarmupPlan.personal(owner: userID, competition: current.id))
            .flatMap { $0.isValid ? $0 : nil }
    }

    private func preStartWarmupCard(_ plan: ATHLTHCompetitionWarmupPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Oppvarming", systemImage: "figure.walk")
                    .font(.headline)
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Text("0 poeng").font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Text(plan.title).font(.subheadline.weight(.medium))
            if canChoosePersonalWarmup { personalWarmupMenu }
            Text("Registreres som en vanlig treningsøkt, ikke som konkurranseresultat. Marker deg klar først etter at du er ferdig.")
                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            if ATHLTHDeviceRole.isIPad {
                Text("Åpne konkurranselobbyen på iPhone for å starte oppvarmingen.")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            } else {
                Button {
                    Task { await launchPreStartWarmup(plan) }
                } label: {
                    HStack {
                        if launchingWarmup { ProgressView().controlSize(.small) }
                        Label("Start oppvarming", systemImage: "play.fill")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(.white)
                    .background(ATHLTHArenaV3Style.gold, in: Capsule())
                }.buttonStyle(.plain)
                 .disabled(launchingWarmup || busy)
            }
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    @MainActor
    private func launchPreStartWarmup(_ plan: ATHLTHCompetitionWarmupPlan) async {
        guard !launchingWarmup, !busy, !ATHLTHDeviceRole.isIPad, plan.isValid,
              availableWarmup == plan else { return }
        let owner = userID
        let event = current.id
        launchingWarmup = true
        defer { launchingWarmup = false }
        do {
            // Read current server state immediately before starting, rather
            // than trusting a stale lobby that another device may have left.
            let fresh = try await cloud.currentTournament(id: event)
            let freshEntries = try await cloud.entries(for: event)
            try Task.checkCancellation()
            guard session.signedIn, userID == owner, current.id == event,
                  let fresh, let entry = freshEntries.first(where: { $0.userID == owner }),
                  ATHLTHCompetitionWarmupPlan.permitsStart(status: fresh.status,
                    response: entry.response, removed: entry.removedAt != nil, ready: entry.isReady),
                  (fresh.raceRules.sharedWarmup ?? ATHLTHCompetitionWarmupPlan.personal(owner: owner, competition: event)) == plan else {
                errorMessage = ATHLTHLocalization.choose(english: "Warm-up is only available before the start and before you mark yourself ready.", norwegian: "Oppvarming er kun tilgjengelig før start og før du markerer deg klar.")
                return
            }
            let walking = plan.activity == .walking
            guard var block = ATHLTHCardioChoice.ordinary.libraryBlock(walking: walking,
                entries: library.selectableExercises, phase: .main) else {
                errorMessage = ATHLTHLocalization.choose(english: "The warm-up activity could not be found in the library.", norwegian: "Fant ikke oppvarmingsaktiviteten i biblioteket.")
                return
            }
            block.durationSeconds = Double(plan.durationMinutes * 60)
            block.distanceMeters = nil
            block.isIndoor = false
            var workout = PlannedSession(id: UUID(), title: "Oppvarming",
                kind: walking ? .walking : .running, scheduledStart: nil,
                durationMinutes: plan.durationMinutes, targetDistanceKilometers: nil,
                targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
            workout.workoutBlocks = [block]
            // The normal training launcher receives no competition ID,
            // score context, race target, social invitation or route.
            if walking {
                var configuration = WalkQuickStartConfiguration(captureDevice: .iPhone,
                    audioCoach: .disabled, autoPauseEnabled: false,
                    spotifyPlaylist: nil, spotifyAutoplay: false, friends: [],
                    socialMode: .physical, gearIDs: [])
                configuration.advancedWorkout = workout
                try await WorkoutLaunchCoordinator.startWalkQuick(configuration: configuration,
                    settings: warmupSettings, gear: warmupGear, phoneWorkout: warmupPhone,
                    watchConnection: warmupWatch, spotify: warmupSpotify,
                    workoutMirroring: warmupMirroring)
            } else {
                var alerts = WatchRouteAlertConfiguration.standard
                alerts.enabled = false
                var configuration = RunQuickStartConfiguration(mode: .structured,
                    route: nil, workout: nil, captureDevice: .iPhone, environment: .outdoor,
                    treadmillInclinePercent: nil, audioCoach: .disabled, routeAlerts: alerts,
                    ghostTargetDurationSeconds: nil, ghostUpdates: nil, autoPauseEnabled: false,
                    spotifyPlaylist: nil, spotifyAutoplay: false, friends: [], socialMode: .physical, gearIDs: [])
                configuration.advancedWorkout = workout
                configuration.watchCompetitionStart = false
                try await WorkoutLaunchCoordinator.startRunQuick(configuration: configuration,
                    session: session, settings: warmupSettings, gear: warmupGear,
                    phoneWorkout: warmupPhone, watchConnection: warmupWatch,
                    spotify: warmupSpotify, workoutMirroring: warmupMirroring)
            }
        } catch is CancellationError {
            return
        } catch {
            guard session.signedIn, userID == owner else { return }
            errorMessage = error.localizedDescription
        }
    }

    private var invitationSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Image(systemName: "envelope")
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Invitasjoner")
                        .font(.subheadline.weight(.semibold))
                    Text(pendingCount == 0
                         ? ATHLTHLocalization.choose(english: "Everyone invited has replied", norwegian: "Alle inviterte har svart")
                         : ATHLTHLocalization.choose(english: "\(pendingCount) awaiting reply", norwegian: "\(pendingCount) venter på svar"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                Spacer()
            }
            if let me = myEntry, me.response == "invited",
               let expires = me.expiresAt {
                Label(expires > Date()
                      ? ATHLTHLocalization.choose(english: "Reply by ", norwegian: "Svar innen ") + expires.formatted(
                            date: .abbreviated, time: .shortened)
                      : ATHLTHLocalization.choose(english: "The reply deadline has passed", norwegian: "Svarfristen er utløpt"),
                      systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(expires > Date()
                        ? ATHLTHArenaV3Style.secondary : .orange)
            }
            if myEntry?.response == "invited",
               myEntry?.expiresAt.map({ $0 > Date() }) ?? false {
                HStack(spacing: 9) {
                    Button("Godta") { Task { await respond(true) } }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHArenaV3Style.ink, in: Capsule())
                    Button("Avslå") { Task { await respond(false) } }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHArenaV3Style.cream, in: Capsule())
                }
                .font(.subheadline.weight(.semibold))
                .disabled(busy)
            } else if isOwner {
                if current.startMode == "manual" && readyToStart {
                    Button {
                        Task { await start() }
                    } label: {
                        Label("Start turneringen", systemImage: "play.fill")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 47)
                            .background(ATHLTHArenaV3Style.ink, in: Capsule())
                    }
                    .disabled(busy)
                } else {
                    Label(current.startMode == "manual"
                          ? ATHLTHLocalization.choose(english: "Waiting for everyone to be ready (at least \(minimumAthletes) participants)", norwegian: "Venter på Klar fra alle (minst \(minimumAthletes) deltakere)")
                          : ATHLTHLocalization.choose(english: "Starts automatically when everyone is ready and the start conditions are met.", norwegian: "Starter automatisk når alle er klare og startvilkårene er oppfylt."),
                          systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            if myEntry?.response == "accepted", let detail = paceGate.detail {
                Label(detail, systemImage: "speedometer")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if myEntry?.response == "accepted" &&
               myEntry?.isReady == false && !current.simpleMode {
                if current.rulesConfirmedAt != nil &&
                   myEntry?.agreedRuleVersion == current.ruleVersion &&
                   current.exerciseSelectionFinalizedAt != nil {
                    Button {
                        Task {
                            await markReady()
                        }
                    } label: {
                        Label("Jeg er klar", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(ATHLTHArenaV3Style.ink, in: Capsule())
                    }
                    .disabled(busy || !paceGate.permitsOwnReady)
                } else {
                    Button("Se og godta reglene før du trykker Klar") {
                        selection = .lobby
                    }
                    .font(.caption.weight(.semibold))
                    .tint(ATHLTHArenaV3Style.gold)
                }
            }
            if let window = current.replacementUntil, isOwner {
                VStack(alignment: .leading, spacing: 7) {
                    Label(ATHLTHLocalization.choose(english: "Replacement period until ", norwegian: "Erstatningsperiode frem til ") + window.formatted(
                        date: .abbreviated, time: .shortened),
                        systemImage: "person.crop.circle.badge.plus")
                        .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(english: "Invite a replacement from the Lobby, or continue with the current participants once at least \(minimumAthletes) have accepted.", norwegian: "Inviter en erstatter fra Lobby, eller fortsett med eksisterende deltakere når minst \(minimumAthletes) har godtatt."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    Button("Finn erstatter i Lobby") { selection = .lobby }
                        .font(.subheadline.weight(.semibold))
                        .tint(ATHLTHArenaV3Style.gold)
                    if pendingCount == 0 &&
                       confirmedEntries.count >= minimumAthletes {
                        Button("Avslutt erstatningsperioden") {
                            Task { await finishReplacement() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .tint(ATHLTHArenaV3Style.gold)
                        .disabled(busy)
                    }
                }
            }
            ForEach(entries) { entry in
                HStack(spacing: 9) {
                    Text(name(entry.userID)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(entry.response == "accepted"
                         ? (entry.isReady ? ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar") : ATHLTHLocalization.choose(english: "Not ready", norwegian: "Ikke klar")) :
                         entry.response == "declined" ? ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått") :
                         entry.response == "expired" ? ATHLTHLocalization.choose(english: "Expired", norwegian: "Utløpt") : ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert"))
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    if isOwner && entry.userID != userID &&
                       entry.response != "accepted" {
                        Button {
                            pendingWithdrawal = entry.userID
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.red.opacity(0.75))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Trekk invitasjon")
                    }
                }
                .font(.caption)
            }
        }
        .padding(16)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 17) {
            competitionExercises
            DisclosureGroup("Konkurranseregler") { eventInformation }
                .tint(ATHLTHArenaV3Style.gold)
            if !current.singleEventMode && !current.isDuel {
                DisclosureGroup("Sesonghistorikk", isExpanded: $historyExpanded) {
                    if historyExpanded { seasonHistorySection }
                }.tint(ATHLTHArenaV3Style.gold)
            }
            if !current.isDuel {
                DisclosureGroup("Deltakerstatus", isExpanded: $participantsExpanded) {
                    if participantsExpanded { athleteProgressSection }
                }.tint(ATHLTHArenaV3Style.gold)
            }
            ATHLTHCompetitionLiveMapView(
                tournament: current,
                userID: userID,
                names: names,
                isAcceptedParticipant: myEntry?.response == "accepted" && myEntry?.removedAt == nil
            )
            if current.singleEventMode {
                singleEventSection
            }
            if !current.singleEventMode {
            if let practice = matches.first(where: { $0.phase == .warmup }) {
                sectionTitle(ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"))
                Text("Disse rundene gir ingen poeng, plassering eller utslag.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                ForEach(matches.filter { $0.phase == .warmup }.prefix(12)) { game in
                    matchRow(game)
                }
            }
            HStack {
                sectionTitle(ATHLTHLocalization.choose(english: "Next match", norwegian: "Neste oppgjør"))
                Spacer()
                Button("Se alle") { selection = .matches }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            let unresolved = matches.filter { !$0.isWarmup && $0.status != "confirmed" }
            let next = unresolved.filter {
                !$0.isBye && $0.status == "scheduled" && ($0.homeID == userID || $0.awayID == userID)
            }.sorted { ($0.scheduledAt ?? .distantFuture) < ($1.scheduledAt ?? .distantFuture) }.first
            if let next {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Ditt neste oppgjør", systemImage: "flag.checkered").font(.headline)
                    if let date = next.scheduledAt {
                        Text(date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline)
                    }
                    matchRow(next)
                }.padding(18).background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 24))
            }
            let upcoming = unresolved.filter { $0.id != next?.id }.prefix(next == nil ? 4 : 3)
            if unresolved.isEmpty {
                Text(current.status == "inviting"
                     ? ATHLTHLocalization.choose(english: "The setup is shown once everyone has accepted the invitation.", norwegian: "Oppsettet vises når alle har godtatt invitasjonen.")
                     : ATHLTHLocalization.choose(english: "No unresolved matches.", norwegian: "Ingen uavklarte oppgjør."))
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .font(.subheadline)
                    .padding(15)
                    .background(ATHLTHArenaV3Style.panel())
            } else {
                ForEach(Array(upcoming)) { match in matchRow(match) }
            }
            if !confirmedEntries.isEmpty {
                HStack {
                    sectionTitle(current.format == .cup ? "Cup" : ATHLTHLocalization.choose(english: "Table", norwegian: "Tabell"))
                    Spacer()
                    Button("Se oversikt") { selection = .standings }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
                standingsSection
            }
            } // Separate events never display a fictitious league fixture.
            ATHLTHLobbyMeetingMapCard(name: ATHLTHMapPointPlaceholder.localized(current.meetingPlace ?? ""), latitude: current.meetingLat, longitude: current.meetingLon)
        }
    }

    private var seasonHistorySection: some View {
        let seasonHistory = ATHLTHTournamentSeasonContinuation.history(current: current, visible: visibleSeasons)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sesonger").font(.subheadline.bold())
                Spacer()
                if seasonHistory.count > 5 {
                    Button(showAllSeasons ? ATHLTHLocalization.choose(english: "Show less", norwegian: "Vis færre") : ATHLTHLocalization.choose(english: "See all", norwegian: "Se alle")) {
                        showAllSeasons.toggle()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
            }
            Text("Hver sesong har egne oppgjør, resultater og tabeller.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            ForEach(Array(seasonHistory.prefix(showAllSeasons ? seasonHistory.count : 5))) { season in
                if season.id == current.id {
                    seasonHistoryRow(season, isCurrent: true)
                } else {
                    NavigationLink {
                        ATHLTHTournamentLiveDetailView(tournament: season)
                    } label: {
                        seasonHistoryRow(season, isCurrent: false)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
        .accessibilityIdentifier("athlth-tournament-season-history")
    }

    private func seasonHistoryRow(_ season: ATHLTHTournamentRemote, isCurrent: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: season.status == "completed" ? "trophy" : "calendar")
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(season.seasonLabel ?? season.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Text(season.title)
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                if let date = season.completedAt ?? season.startedAt ?? season.plannedStartsAt {
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(season.status == "completed" ? ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført") :
                     season.status == "active" ? ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågår") :
                     season.status == "cancelled" ? ATHLTHLocalization.choose(english: "Called off", norwegian: "Avlyst") : ATHLTHLocalization.choose(english: "Invitations", norwegian: "Invitasjoner"))
                    .font(.caption.weight(.medium))
                if isCurrent {
                    Text("Denne sesongen").font(.caption2)
                } else {
                    Image(systemName: "chevron.right").font(.caption)
                }
            }
            .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var singleEventSection: some View {
        ATHLTHTournamentSingleEventView(
            tournament: current,
            userID: userID,
            expectedAthletes: Set(confirmedEntries.map(\.userID)),
            names: names
        ) {
            await reload()
        }
    }

    private var competitionExercises: some View {
        let selected = exerciseCandidates.filter { $0.selectedPosition != nil }
            .sorted { ($0.selectedPosition ?? 0) < ($1.selectedPosition ?? 0) }
        let visible = selected.isEmpty && current.exerciseSelectionFinalizedAt == nil
            ? exerciseCandidates : selected
        return VStack(alignment: .leading, spacing: 14) {
            sectionTitle(ATHLTHLocalization.choose(english: "Competition exercises", norwegian: "Konkurranseøvelser"))
            Text(ATHLTHLocalization.choose(english: "\(current.exerciseCount) exercises · ", norwegian: "\(current.exerciseCount) øvelser · ") + (current.exerciseSelectionFinalizedAt == nil ? ATHLTHLocalization.choose(english: "Selection not final", norwegian: "Utvalg ikke endelig") : ATHLTHLocalization.choose(english: "Confirmed setup", norwegian: "Bekreftet oppsett")))
                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            if !changedCompetitionExercises.isEmpty || removedCompetitionExercises > 0 {
                Label("Endret siden sist gjennomgåtte oppsett", systemImage: "asterisk")
                    .font(.caption).foregroundStyle(.red)
                if removedCompetitionExercises > 0 {
                    Text(ATHLTHLocalization.choose(english: "\(removedCompetitionExercises) exercises removed", norwegian: "\(removedCompetitionExercises) øvelser fjernet")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if exerciseLoadFailed {
                Text("Kunne ikke hente alle øvelsesdetaljene. Dra ned for å oppdatere.")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if visible.isEmpty {
                Text("Ingen øvelser tilgjengelig ennå.")
                    .font(.subheadline).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            ForEach(visible) { candidate in
                competitionExerciseLink(candidate)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    private func competitionExerciseLink(_ candidate: ATHLTHTournamentExerciseCandidateRemote) -> some View {
        NavigationLink {
            competitionExerciseDestination(candidate)
        } label: {
            competitionExerciseRow(candidate)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func competitionExerciseDestination(_ candidate: ATHLTHTournamentExerciseCandidateRemote) -> some View {
        if let id = candidate.exerciseID, let entry = library.entry(withID: id) {
            VStack(spacing: 0) {
                competitionExerciseRules(candidate)
                ExerciseDetailView(entry: entry, selectionTitle: nil, onSelect: nil)
            }
        } else {
            competitionExerciseFallback(candidate)
        }
    }

    private func competitionExerciseFallback(_ candidate: ATHLTHTournamentExerciseCandidateRemote) -> some View {
        let title = exerciseNames[candidate.lookupID] ?? ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse")
        let goalText = current.raceRules.goal(for: candidate.lookupID).map { value in
            ATHLTHLocalization.choose(english: "Target: ", norwegian: "Mål: ") + value.formatted()
        }
        return VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 30, design: .serif))
            Label(ATHLTHLocalization.choose(english: "Deadline per exercise: \(current.completionHours) hours", norwegian: "Frist per øvelse: \(current.completionHours) timer"), systemImage: "clock")
            Text(current.raceRules.effectiveScoringMode.detail)
            Text(current.raceRules.scoringSummary)
            if let goalText { Text(goalText) }
            Text("Øvelsesinstruksjon er ikke tilgjengelig i ditt bibliotek.")
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            Spacer()
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Exercise details", norwegian: "Øvelsesdetaljer"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func competitionExerciseRow(_ candidate: ATHLTHTournamentExerciseCandidateRemote) -> some View {
        HStack(spacing: 12) {
            competitionExerciseThumbnail(candidate)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(exerciseNames[candidate.lookupID] ?? ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse"))
                        .font(.subheadline.weight(.semibold))
                    if changedCompetitionExercises.contains(candidate.id) {
                        Image(systemName: "asterisk").font(.caption2.weight(.bold))
                            .foregroundStyle(.red).accessibilityLabel("Endret")
                    }
                }
                Text(candidate.selectedPosition == nil ? ATHLTHLocalization.choose(english: "Suggested", norwegian: "Foreslått") : ATHLTHLocalization.choose(english: "Selected exercise", norwegian: "Valgt øvelse"))
                    .italic(changedCompetitionExercises.contains(candidate.id))
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .foregroundStyle(ATHLTHArenaV3Style.ink)
    }

    @ViewBuilder
    private func competitionExerciseThumbnail(_ candidate: ATHLTHTournamentExerciseCandidateRemote) -> some View {
        if let id = candidate.exerciseID, let entry = library.entry(withID: id) {
            ExerciseArtwork(entry: entry, size: 56).equatable()
        } else if current.singleEventMode, current.exerciseCount == 1,
                  candidate.activityTemplateID != nil, let routeID = current.raceRules.routeID,
                  let route = session.savedRoutes.first(where: { $0.id == routeID || $0.sharedSourceRouteID == routeID }) {
            RouteMapSnapshotThumbnail(route: route, height: 56)
                .frame(width: 66, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            Image(systemName: candidate.activityTemplateID == nil ? "dumbbell" : "figure.run")
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(width: 56, height: 56)
                .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func competitionExerciseRules(_ candidate: ATHLTHTournamentExerciseCandidateRemote) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(current.raceRules.scoringSummary, systemImage: "trophy")
                .font(.subheadline.weight(.semibold))
            Text(current.raceRules.effectiveScoringMode.detail).font(.caption)
            if let goal = current.raceRules.goal(for: candidate.lookupID) {
                Text(ATHLTHLocalization.choose(english: "Target: ", norwegian: "Mål: ") + goal.formatted()).font(.caption)
            }
            Text(ATHLTHLocalization.choose(english: "Deadline: \(current.completionHours) hours · Weight: \(current.raceRules.weight(for: candidate.lookupID))×", norwegian: "Frist: \(current.completionHours) timer · Vekt: \(current.raceRules.weight(for: candidate.lookupID))×"))
                .font(.caption)
        }
        .foregroundStyle(ATHLTHArenaV3Style.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(ATHLTHArenaV3Style.panel())
        .padding(.horizontal, 16)
    }

    private var eventInformation: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionTitle(ATHLTHLocalization.choose(english: "Competition rules", norwegian: "Konkurranseregler"))
            if current.requiredEnvironment != "any" {
                Label(ATHLTHCompetitionEnvironment(rawValue: current.requiredEnvironment)?.title ?? ATHLTHLocalization.choose(english: "Unknown training environment", norwegian: "Ukjent treningsmiljø"), systemImage: "checkmark.shield")
                    .font(.subheadline.weight(.medium))
            }
            if let place = current.meetingPlace.map(ATHLTHMapPointPlaceholder.localized), !place.isEmpty {
                Label(place, systemImage: "mappin.and.ellipse")
                    .font(.subheadline)
            }
            if let lat = current.meetingLat, let lon = current.meetingLon {
                Button {
                    let pin = MKMapItem(placemark: MKPlacemark(
                        coordinate: CLLocationCoordinate2D(
                            latitude: lat, longitude: lon
                        )
                    ))
                    pin.name = current.meetingPlace.map(ATHLTHMapPointPlaceholder.localized) ?? ATHLTHLocalization.choose(english: "Meeting point", norwegian: "Møtepunkt")
                    pin.openInMaps()
                } label: {
                    Label("Åpne møtepunkt i Kart",
                          systemImage: "map")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
            }
            Text(current.releaseMode == "all_at_start"
                ? ATHLTHLocalization.choose(english: "All exercises are available from the start.", norwegian: "Alle øvelser er tilgjengelige fra start.")
                : current.releaseMode == "everyone_finished"
                ? ATHLTHLocalization.choose(english: "The next exercise opens when everyone has finished.", norwegian: "Neste øvelse åpnes når alle er ferdige.")
                : ATHLTHLocalization.choose(english: "The next exercise opens after the agreed interval.", norwegian: "Neste øvelse åpnes etter avtalt tidsintervall."))
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            Label(current.raceRules.scoringSummary, systemImage: "trophy")
                .font(.subheadline.weight(.medium))
            Text(current.raceRules.effectiveScoringMode.detail)
                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            if current.raceRules.recordingDevice != .any {
                Label(current.raceRules.recordingDevice.title, systemImage: "applewatch")
                    .font(.subheadline)
            }
            if !current.raceRules.equipmentRules.isEmpty {
                Text(ATHLTHLocalization.choose(english: "Equipment: ", norwegian: "Utstyr: ") + current.raceRules.equipmentRules).font(.subheadline)
            }
            Text(ATHLTHLocalization.choose(english: "Deadline per exercise: \(current.completionHours) hours", norwegian: "Frist per øvelse: \(current.completionHours) timer"))
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var athleteProgressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Status er synlig uten at skjulte resultater eller privat trening deles.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            ForEach(entries.filter { $0.removedAt == nil && ($0.response == "accepted" || $0.response == "invited") }) { entry in
                let progress = athleteProgress.first { $0.userID == entry.userID }
                HStack(spacing: 10) {
                    Image(systemName: progress?.symbol ?? "clock")
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        .frame(width: 27)
                    Text(name(entry.userID))
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(entry.response == "invited" ? ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert") : (progress?.label ?? (entry.isReady ? ATHLTHLocalization.choose(english: "Waiting for start", norwegian: "Venter start") : ATHLTHLocalization.choose(english: "Not ready", norwegian: "Ikke klar"))))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                .padding(.vertical, 5)
            }
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var allMatchesSection: some View {
        LazyVStack(alignment: .leading, spacing: 11) {
            let games = matches.sorted { a, b in
                if a.phase == .warmup && b.phase != .warmup { return true }
                if a.phase != .warmup && b.phase == .warmup { return false }
                if a.roundNumber != b.roundNumber {
                    return a.roundNumber < b.roundNumber
                }
                return a.slotIndex < b.slotIndex
            }
            if games.isEmpty {
                Text("Kampoppsettet er ikke klart ennå.")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            ForEach(Array(games.prefix(visibleMatchLimit))) { match in
                matchRow(match)
            }
            if games.count > visibleMatchLimit {
                Button("Vis flere oppgjør") {
                    visibleMatchLimit += 80
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(maxWidth: .infinity)
                .padding(12)
            }
        }
    }

    private var standingsSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            if current.format != .cup && current.status == "active" &&
               !visibleRoundComplete {
                Label("Resultater og tabell er skjult frem til alle oppgjørene i runden er godkjent.",
                      systemImage: "lock.shield")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .padding(14)
                    .background(ATHLTHArenaV3Style.panel())
            } else if current.format == .cup {
                cupTree
            } else if current.format == .groups {
                groupsTable
            } else {
                rankingTable(for: confirmedEntries, groupIndex: nil)
            }
            Text("Bare bekreftede resultater påvirker tabellen. Ved poenglikhet brukes målforskjell, score, seire og deretter en fast rekkefølge.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var groupsTable: some View {
        VStack(alignment: .leading, spacing: 13) {
            if !visibleGroups.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(visibleGroups, id: \.self) { group in
                            Button(ATHLTHLocalization.choose(english: "Group \(group + 1)", norwegian: "Gruppe \(group + 1)")) { selectedGroup = group }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 15)
                                .padding(.vertical, 10)
                                .foregroundStyle(selectedGroup == group
                                    ? Color.white : ATHLTHArenaV3Style.ink)
                                .background(selectedGroup == group
                                    ? ATHLTHArenaV3Style.ink : Color.white,
                                    in: Capsule())
                        }
                    }
                }
                let group = visibleGroups.contains(selectedGroup)
                    ? selectedGroup : visibleGroups[0]
                rankingTable(for: confirmedEntries.filter {
                    $0.groupIndex == group
                }, groupIndex: group)
                if matches.contains(where: { $0.phase == .playoff }) {
                    cupTree
                } else {
                    Text(ATHLTHLocalization.choose(english: "The top \(current.qualifiersPerGroup) from each group advance once all group results are approved.", norwegian: "Topp \(current.qualifiersPerGroup) fra hver gruppe går videre når alle grupperesultater er godkjent."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            } else {
                Text("Gruppene dannes når turneringen starter.")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
        }
    }

    private func medalColor(_ rank: Int) -> Color {
        switch rank {
        case 1: return ATHLTHArenaV3Style.gold
        case 2: return Color.gray
        default: return Color(red: 0.72, green: 0.46, blue: 0.27)
        }
    }

    private func rankingTable(
        for athletes: [ATHLTHTournamentRemoteEntry], groupIndex: Int?
    ) -> some View {
        // The authoritative qualification order comes from PostgreSQL, not
        // from an independent client tie-break calculation.
        let eligible = Set(athletes.map(\.userID))
        let rank = confirmedStandings
            .filter { $0.groupIndex == groupIndex && eligible.contains($0.userID) }
            .sorted { $0.rank < $1.rank }

        return VStack(spacing: 10) {
            HStack {
                Text("#").frame(width: 22, alignment: .leading)
                Text("Utøver")
                Spacer(minLength: 4)
                Text(ATHLTHLocalization.choose(english: "M", norwegian: "K")).frame(width: 20)
                Text(ATHLTHLocalization.choose(english: "+/−", norwegian: "MF")).frame(width: 36)
                Text("P").frame(width: 24)
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(ATHLTHArenaV3Style.secondary)

            if rank.isEmpty {
                Text(current.status == "inviting" ? ATHLTHLocalization.choose(english: "The table is shown once the participants have accepted the invitations.", norwegian: "Tabellen vises når deltakerne har godtatt invitasjonene.") :
                     ATHLTHLocalization.choose(english: "No confirmed table is available. Pull down to refresh.", norwegian: "Ingen bekreftet tabell er tilgjengelig. Dra ned for å oppdatere."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(rank) { item in
                HStack(spacing: 7) {
                    Text("\(item.rank)")
                        .frame(width: 22, alignment: .center)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        .background {
                            if (1...3).contains(item.rank) {
                                Circle().fill(medalColor(item.rank).opacity(0.22)).frame(width: 26, height: 26)
                                    .overlay { Circle().strokeBorder(medalColor(item.rank), lineWidth: 1) }
                            }
                        }
                    if let profile = social.profile(for: item.userID) {
                        SocialAvatar(profile: profile, size: 30).accessibilityHidden(true)
                    }
                    Text(item.userID == userID ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : item.username)
                        .fontWeight(item.userID == userID ? .bold : .regular)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Text("\(item.played)").frame(width: 20)
                    Text(String(format: "%+.1f", item.difference))
                        .frame(width: 36)
                        .minimumScaleFactor(0.75)
                    Text("\(item.points)")
                        .fontWeight(.semibold)
                        .frame(width: 24)
                }
                .font(.subheadline)
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .padding(.vertical, 5)
                .background(item.userID == userID ? ATHLTHTrainTogetherDesign.accentSoft : Color.clear,
                            in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .combine)
                if item.id != rank.last?.id {
                    Divider().opacity(0.5)
                }
            }
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var cupTree: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(ATHLTHLocalization.choose(english: "Knockout bracket", norwegian: "Utslagstre"))
            let bracket = matches.filter {
                $0.phase == .cup || $0.phase == .playoff
            }
            let rounds = Array(Set(bracket.map(\.roundNumber))).sorted()
            if rounds.isEmpty {
                Text("Cupoppsettet vises når turneringen starter.")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(rounds, id: \.self) { round in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(round == rounds.last && bracket.filter {
                                    $0.roundNumber == round
                                }.count == 1 ? ATHLTHLocalization.choose(english: "Final", norwegian: "Finale") : ATHLTHLocalization.choose(english: "Round \(round)", norwegian: "Runde \(round)"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                                ForEach(bracket.filter {
                                    $0.roundNumber == round
                                }.sorted { $0.slotIndex < $1.slotIndex }) { game in
                                    VStack(alignment: .leading, spacing: 9) {
                                        Text(name(game.homeID))
                                        Divider().opacity(0.6)
                                        Text(game.awayID.map(name) ?? ATHLTHLocalization.choose(english: "Bye", norwegian: "Frirunde"))
                                        if game.isVerified, game.homeScore != nil, game.awayScore != nil, let winner = game.winnerID {
                                            Label(name(winner), systemImage: "checkmark")
                                                .font(.caption2)
                                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                                        }
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                                    .frame(width: 154, alignment: .leading)
                                    .padding(14)
                                    .background(ATHLTHArenaV3Style.panel())
                                    .overlay {
                                        if game.homeID == userID || game.awayID == userID {
                                            RoundedRectangle(cornerRadius: 18).strokeBorder(ATHLTHArenaV3Style.gold, lineWidth: 1.5)
                                        }
                                    }
                                    .overlay(alignment: .trailing) {
                                        if round != rounds.last {
                                            Image(systemName: "chevron.right").font(.caption.bold())
                                                .foregroundStyle(ATHLTHArenaV3Style.gold).padding(.trailing, 6)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 5)
                }
            }
        }
    }

    private func matchRow(_ match: ATHLTHTournamentRemoteMatch)
        -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(match.isWarmup ? ATHLTHLocalization.choose(english: "WARM-UP · 0 POINTS", norwegian: "OPPVARMING · 0 POENG") :
                     match.phase == .group ? ATHLTHLocalization.choose(english: "GROUP \((match.groupIndex ?? 0) + 1)", norwegian: "GRUPPE \((match.groupIndex ?? 0) + 1)") :
                     ATHLTHLocalization.choose(english: "ROUND \(match.roundNumber)", norwegian: "RUNDE \(match.roundNumber)"))
                    .font(.caption2.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                Spacer()
                Text(match.isBye ? ATHLTHLocalization.choose(english: "Bye", norwegian: "Frirunde") :
                     match.status == "confirmed" &&
                       match.homeScore == nil ? ATHLTHLocalization.choose(english: "Finished · hidden result", norwegian: "Ferdig · skjult resultat") :
                     match.status == "confirmed" ? ATHLTHLocalization.choose(english: "Approved", norwegian: "Godkjent") :
                     match.status == "proposed" ? ATHLTHLocalization.choose(english: "Awaiting approval", norwegian: "Avventer godkjenning") :
                     match.status == "disputed" ? ATHLTHLocalization.choose(english: "Disputed", norwegian: "Bestridt") : ATHLTHLocalization.choose(english: "Undecided", norwegian: "Ikke avgjort"))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(name(match.homeID))
                        .font(.subheadline.weight(.semibold))
                    Text(match.awayID.map(name) ?? ATHLTHLocalization.choose(english: "Bye", norwegian: "Frirunde"))
                        .font(.subheadline)
                }
                Spacer()
                if match.isVerified, let home = match.homeScore,
                   let away = match.awayScore {
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(String(format: "%.1f", home))
                        Text(String(format: "%.1f", away))
                    }
                    .font(.subheadline.monospacedDigit())
                } else {
                    Image(systemName: "arrow.left.arrow.right")
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            .foregroundStyle(ATHLTHArenaV3Style.ink)

            if let deadline = match.deadlineAt, !match.isBye {
                let overdue = deadline < Date() && match.status != "confirmed"
                HStack(spacing: 6) {
                    Image(systemName: overdue ? "clock.badge.exclamationmark" : "calendar")
                    Text((overdue ? ATHLTHLocalization.choose(english: "Deadline passed · ", norwegian: "Frist passert · ") : ATHLTHLocalization.choose(english: "Deadline · ", norwegian: "Frist · ")) +
                         deadline.formatted(date: .abbreviated, time: .omitted))
                }
                .font(.caption)
                .foregroundStyle(overdue ? .orange : ATHLTHArenaV3Style.secondary)
                if overdue {
                    Text("Resultatet må fortsatt avklares – ingen blir automatisk slått ut.")
                        .font(.caption2)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                if isOwner && current.allowExtensions &&
                   current.status == "active" &&
                   match.awayID != nil && match.status != "confirmed" &&
                   deadline < Date().addingTimeInterval(22 * 86_400) {
                    Button {
                        Task { await extendDeadline(for: match) }
                    } label: {
                        Label("Forleng frist", systemImage: "calendar.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }
                    .disabled(busy)
                }
            }

            if current.status == "active", match.awayID != nil,
               match.homeID == userID || match.awayID == userID {
                if let opens = match.scheduledAt, opens > Date() {
                    Label(
                        ATHLTHLocalization.choose(english: "The round opens ", norwegian: "Runden åpner ") +
                        opens.formatted(date: .abbreviated, time: .omitted),
                        systemImage: "lock.clock"
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                } else if current.raceRules.scoringMode != nil && match.status == "disputed" && match.phase.eliminates && match.homeScore != nil && match.homeScore == match.awayScore {
                    Button("Registrer avtalt omkamp") { showingMatchReport = match }
                        .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHArenaV3Style.gold)
                    Text("Oppgjøret er uavgjort. Gjennomfør en avtalt omkamp, og få resultatet godkjent av motstanderen.").font(.caption2)
                } else if (match.status == "scheduled" || match.status == "disputed") && (current.raceRules.scoringMode == nil || match.isWarmup) {
                    Button("Foreslå resultat") { showingMatchReport = match }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                } else if match.status == "proposed",
                          match.proposedBy != userID {
                    HStack(spacing: 11) {
                        Button("Godkjenn") {
                            Task { await confirm(match.id, true) }
                        }
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        Button("Bestrid") {
                            Task { await confirm(match.id, false) }
                        }
                        .foregroundStyle(.red)
                    }
                    .font(.caption.weight(.semibold))
                    .disabled(busy)
                }
            }
            if isOwner && current.allowExtensions &&
               current.status == "active" &&
               !match.isWarmup && match.awayID != nil &&
               match.status != "confirmed" {
                Button {
                    editingExerciseDeadlines = match
                } label: {
                    Label("Juster øvelsesfrister",systemImage: "calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
            }
            if match.isWarmup {
                Text("Denne runden påvirker aldri poeng, tabell eller avansement.")
                    .font(.caption2)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 23, weight: .regular, design: .serif))
            .foregroundStyle(ATHLTHArenaV3Style.ink)
    }

    private func name(_ id: UUID) -> String {
        if id == userID {
            let handle = session.profile.username.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return handle.isEmpty ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : handle
        }
        return names[id] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver")
    }

    @MainActor private func reload() async {
        // A mutation can finish while an older poll is awaiting its response.
        // Coalesce overlapping requests into a fresh read after that poll.
        if reloading { reloadRequested = true; return }
        reloading = true
        loading = !hasLoaded
        defer { loading = false; reloading = false }
        repeat {
            reloadRequested = false
            await reloadOnce()
        } while reloadRequested && !Task.isCancelled
    }

    @MainActor private func reloadOnce() async {
        for attempt in 0...1 {
        do {
            async let allTournaments = cloud.visibleTournaments()
            async let participants = cloud.entries(for: current.id)
            async let competitionMatches = cloud.matches(for: current.id)
            async let officialRankings = cloud.standings(for: current.id)
            async let progress = cloud.athleteProgress(for: current.id)
            let all = try await allTournaments
            let newEntries = try await participants
            let newMatches = try await competitionMatches
            let updatedRankings = try await officialRankings
            // Nonparticipants may view public results but not private athlete
            // presence. That must never prevent the public detail from loading.
            let statuses = (try? await progress) ?? []
            try Task.checkCancellation()
            guard !reloadRequested else { return }
            latest = all.first { $0.id == current.id } ?? latest
            if !current.singleEventMode && !current.isDuel { visibleSeasons = all }
            continuationExists = all.contains {
                $0.raceRules.previousCompetitionID == current.id && $0.status != "cancelled"
            }
            entries = newEntries
            if current.status == "inviting", newEntries.contains(where: { $0.userID == userID && $0.removedAt == nil && ["accepted", "invited"].contains($0.response) }) {
                paceGate = (try? await ATHLTHCompetitionPaceGate.load(current.id)) ?? .unavailable
            } else {
                paceGate = .unavailable
            }
            matches = newMatches
            confirmedStandings = updatedRankings
            athleteProgress = statuses
            if current.singleEventMode && (current.status == "active" || current.status == "completed") {
                let rows = try? await ATHLTHTournamentSingleEventCloud().sharedState(tournamentID: current.id)
                if !Task.isCancelled { lobbyExerciseProgress = rows ?? [] }
            } else {
                lobbyExerciseProgress = []
            }
            hasLoaded = true
            guard !reloadRequested, !Task.isCancelled else { return }
            if let updatedNames = try? await cloud.athleteNames(for: Set(newEntries.map(\.userID))) {
                names.merge(updatedNames) { _, new in new }
            }
            let lobby = ATHLTHTournamentLobbyCloudService()
            let viewer = userID
            let roomID = current.id
            if myEntry?.removedAt == nil, ["accepted", "invited"].contains(myEntry?.response ?? ""),
               let messages = try? await lobby.messages(tournamentID: roomID),
               !Task.isCancelled, session.profile.userID == viewer, current.id == roomID {
                let cursor = ATHLTHLobbyReadCursor.lastRead(room: roomID, viewer: viewer, competition: true)
                unreadLobbyMessages = messages.filter { $0.authorID != viewer && $0.createdAt > cursor }.count
            }
            do {
                let candidates = try await lobby.candidates(tournamentID: current.id)
                guard !Task.isCancelled, session.profile.userID == viewer, current.id == roomID else { return }
                let signatures = Dictionary(candidates.map { candidate in
                    (candidate.id, ATHLTHLobbyRecipeReview.digest(Data([candidate.lookupID.uuidString,
                        candidate.selectedPosition.map { String($0) } ?? "proposed",
                        String(describing: current.raceRules.goal(for: candidate.lookupID)),
                        String(describing: current.raceRules.weight(for: candidate.lookupID)),
                        String(current.completionHours)].joined(separator: "|").utf8)))
                }, uniquingKeysWith: { first, _ in first })
                if exerciseReviewAccount != viewer {
                    exerciseReviewAccount = viewer
                    reviewedExerciseSignatures = ATHLTHLobbyReviewCache.load([UUID: String].self,
                        room: roomID, viewer: viewer, competition: true)
                }
                if reviewedExerciseSignatures == nil ||
                    (current.rulesConfirmedAt != nil && current.exerciseSelectionFinalizedAt != nil &&
                    myEntry?.agreedRuleVersion == current.ruleVersion) {
                    reviewedExerciseSignatures = signatures
                    ATHLTHLobbyReviewCache.save(signatures, room: roomID, viewer: viewer, competition: true)
                }
                let baseline = reviewedExerciseSignatures ?? signatures
                changedCompetitionExercises = Set(signatures.keys.filter { baseline[$0] != signatures[$0] })
                removedCompetitionExercises = baseline.keys.filter { signatures[$0] == nil }.count
                exerciseCandidates = candidates
                exerciseNames = try await lobby.candidateNames(candidates)
                exerciseActivities = (try? await lobby.exerciseActivities(ids: candidates.map(\.lookupID))) ?? [:]
                exerciseLoadFailed = false
            } catch {
                if !Task.isCancelled { exerciseLoadFailed = true }
            }
            errorMessage = nil
            return
        } catch {
            if Task.isCancelled { return }
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                if attempt == 0 { continue }
                return
            }
            if attempt == 0, let networkError = error as? URLError,
               [.timedOut, .networkConnectionLost, .notConnectedToInternet].contains(networkError.code) {
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                continue
            }
            errorMessage = hasLoaded
                ? ATHLTHLocalization.choose(english: "Could not refresh the competition. Showing the last loaded data. Pull down to try again.", norwegian: "Kunne ikke oppdatere konkurransen. Viser sist hentede data. Dra ned for å prøve igjen.")
                : ATHLTHLocalization.choose(english: "Could not load the competition. Pull down to try again.", norwegian: "Kunne ikke hente konkurransen. Dra ned for å prøve igjen.")
        }
        }
    }

    @MainActor private func respond(_ accepted: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let id = current.id
        do {
            try await cloud.respond(tournamentID: id, accept: accepted)
            // Refresh the affected roster and competition before the slower
            // result/ranking/exercise refresh.
            reloadRequested = reloading
            async let updatedEntries = cloud.entries(for: id)
            async let updatedTournament = cloud.currentTournament(id: id)
            let (roster, tournament) = try await (updatedEntries, updatedTournament)
            guard !Task.isCancelled, current.id == id else { return }
            entries = roster
            if let tournament { latest = tournament }
            await reload()
        } catch is CancellationError {
            return
        } catch {
            let failure = error.localizedDescription
            await reload()
            errorMessage = failure
        }
    }

    @MainActor
    private func prepareRematch() async {
        guard !checkingSeasonRenewal else { return }
        checkingSeasonRenewal = true
        defer { checkingSeasonRenewal = false }
        do {
            let existing = try await cloud.visibleTournaments()
            guard !existing.contains(where: { $0.raceRules.previousCompetitionID == current.id && $0.status != "cancelled" }) else {
                continuationExists = true
                errorMessage = ATHLTHLocalization.choose(english: "A rematch already exists.", norwegian: "En rematch finnes allerede.")
                return
            }
            let candidates = try await ATHLTHTournamentLobbyCloudService().candidates(tournamentID: current.id)
            let ids = candidates.filter { $0.selectedPosition != nil }
                .sorted { ($0.selectedPosition ?? 0) < ($1.selectedPosition ?? 0) }.map(\.lookupID)
            guard let draft = ATHLTHDuelRematch.draft(from: current, entries: entries, names: names,
                                                     userID: userID, exerciseIDs: ids) else {
                errorMessage = ATHLTHLocalization.choose(english: "Could not load the exercises from the previous duel.", norwegian: "Kunne ikke hente øvelsene fra forrige duell.")
                return
            }
            nextSeasonDraft = draft
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor
    private func prepareNextSeason() async {
        guard !checkingSeasonRenewal else { return }
        guard let candidate = ATHLTHTournamentSeasonContinuation.nextDraft(
            from: current, entries: entries,
            athleteNames: names, currentUserID: userID
        ) else {
            errorMessage = ATHLTHLocalization.choose(english: "Could not create the next season from the approved participants.", norwegian: "Klarte ikke å lage neste sesong fra godkjente deltakere.")
            return
        }
        checkingSeasonRenewal = true
        defer { checkingSeasonRenewal = false }
        do {
            let existing = try await cloud.visibleTournaments()
            if existing.contains(where: {
                $0.raceRules.previousCompetitionID == current.id && $0.status != "cancelled"
            }) || ATHLTHTournamentDraftStore.load(userID).contains(where: {
                $0.competitionSettings.race.previousCompetitionID == current.id
            }) {
                errorMessage = ATHLTHLocalization.choose(english: "A new season with the same name already exists.", norwegian: "En ny sesong med samme navn finnes allerede.")
                return
            }
            nextSeasonDraft = candidate
        } catch {
            errorMessage = ATHLTHLocalization.choose(english: "Could not check whether the next season exists: ", norwegian: "Kunne ikke kontrollere om neste sesong finnes: ") +
                error.localizedDescription
        }
    }

    @MainActor private func markReady() async {
        guard !busy, !launchingWarmup else { return }
        busy = true
        defer { busy = false }
        do {
            paceGate = try await ATHLTHCompetitionPaceGate.load(current.id)
            guard paceGate.permitsOwnReady else { errorMessage = paceGate.detail; return }
            try await ATHLTHTournamentLobbyCloudService()
                .ready(tournamentID: current.id, value: true)
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func finishReplacement() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await cloud.finishReplacement(tournamentID: current.id)
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func publishToFeed() async {
        guard !publishingFeed else { return }
        publishingFeed = true
        defer { publishingFeed = false }
        do {
            try await cloud.publishCompletedToFeed(tournamentID: current.id)
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func start() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            paceGate = try await ATHLTHCompetitionPaceGate.load(current.id)
            guard paceGate.permitsStart else { errorMessage = paceGate.detail; return }
            try await cloud.start(tournamentID: current.id)
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func withdraw(_ athlete: UUID) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await cloud.withdrawInvitation(
                tournamentID: current.id, athleteID: athlete
            )
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func cancel() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await cloud.cancelUnstarted(tournamentID: current.id)
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func extendDeadline(
        for match: ATHLTHTournamentRemoteMatch
    ) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let baseline = max(match.deadlineAt ?? Date(), Date())
            let newDeadline = baseline.addingTimeInterval(7 * 86_400)
            try await cloud.extendDeadline(
                matchID: match.id, until: newDeadline
            )
            await reload()
        } catch {
            errorMessage = ATHLTHLocalization.choose(english: "Could not extend the deadline: ", norwegian: "Kunne ikke forlenge fristen: ") +
                error.localizedDescription
        }
    }

    @MainActor private func confirm(_ id: UUID, _ accepted: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await cloud.confirm(matchID: id, approved: accepted)
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }
}

struct ATHLTHTournamentMatchReportView: View {
    @Environment(\.dismiss) private var dismiss

    let match: ATHLTHTournamentRemoteMatch
    let names: [UUID: String]
    let onSubmit: @MainActor (Double, Double, String) async throws -> Void

    @State private var homeValue = ""
    @State private var awayValue = ""
    @State private var evidence = ""
    @State private var confirmed = false
    @State private var sending = false
    @State private var errorMessage: String?

    private var home: Double? {
        Double(homeValue.replacingOccurrences(of: ",", with: "."))
    }
    private var away: Double? {
        Double(awayValue.replacingOccurrences(of: ",", with: "."))
    }
    private var valid: Bool {
        guard let home, let away else { return false }
        return home.isFinite && away.isFinite &&
            home >= 0 && away >= 0 &&
            (!match.phase.eliminates || home != away) &&
            evidence.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 &&
            confirmed && !sending
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Text(match.isWarmup ? ATHLTHLocalization.choose(english: "Warm-up round", norwegian: "Oppvarmingsrunde") : ATHLTHLocalization.choose(english: "Report match", norwegian: "Rapporter oppgjør"))
                        .font(.system(size: 29, design: .serif))
                    Text(match.isWarmup
                         ? ATHLTHLocalization.choose(english: "The result is for training only. No points or elimination.", norwegian: "Resultatet er kun til trening. Ingen poeng eller utslag.")
                         : ATHLTHLocalization.choose(english: "Your opponent must approve before the result affects the competition.", norwegian: "Motstanderen må godkjenne før resultatet påvirker konkurransen."))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    scoreField(names[match.homeID] ?? ATHLTHLocalization.choose(english: "Athlete 1", norwegian: "Utøver 1"), value: $homeValue)
                    if let other = match.awayID {
                        scoreField(names[other] ?? ATHLTHLocalization.choose(english: "Athlete 2", norwegian: "Utøver 2"), value: $awayValue)
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Resultatgrunnlag")
                            .font(.subheadline.weight(.medium))
                        TextField("Beskriv økten eller resultatet", text: $evidence, axis: .vertical)
                            .lineLimit(2...4)
                            .padding(13)
                            .background(ATHLTHArenaV3Style.panel())
                    }
                    Toggle("Jeg bekrefter at resultatene er riktige", isOn: $confirmed)
                        .font(.subheadline)
                        .tint(ATHLTHArenaV3Style.gold)
                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            if sending { ProgressView().tint(.white) }
                            Text(sending ? ATHLTHLocalization.choose(english: "Sending…", norwegian: "Sender…") : ATHLTHLocalization.choose(english: "Send for approval", norwegian: "Send til godkjenning"))
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(ATHLTHArenaV3Style.ink, in: Capsule())
                    }
                    .disabled(!valid)
                    .opacity(valid ? 1 : 0.5)
                }
                .padding(19)
            }
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(english: "Result", norwegian: "Resultat"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Lukk") { dismiss() }
                        .disabled(sending)
                }
            }
        }
        .environment(\.colorScheme, .light)
    }

    private func scoreField(_ title: String, value: Binding<String>) -> some View {
        HStack {
            Text(title).lineLimit(1)
            Spacer()
            TextField("0", text: value)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 100)
        }
        .font(.subheadline)
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
    }

    @MainActor private func submit() async {
        guard valid, let home, let away else { return }
        sending = true
        defer { sending = false }
        do {
            try await onSubmit(home, away, evidence)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}


/// Shared destructive-action presentation for competition surfaces.
struct ATHLTHCompetitionConfirmationCard: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let message: String
    let actionTitle: String
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.red)
                .frame(width: 60, height: 60)
                .background(Color.red.opacity(0.08), in: Circle())
            Text(title).font(.system(size: 27, design: .serif))
                .multilineTextAlignment(.center)
            Text(message).font(.subheadline)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                .multilineTextAlignment(.center)
            Button {
                onConfirm()
                dismiss()
            } label: {
                Text(actionTitle).font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color.red, in: Capsule())
            }.buttonStyle(.plain)
            Button("Behold / gå tilbake") { dismiss() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(24)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}


private struct ATHLTHCompetitionPaceOption: Decodable {
    let mode: String
    let suggestedSeconds: Double?
    enum CodingKeys: String, CodingKey {
        case mode
        case suggestedSeconds = "suggested_seconds"
    }
}

private struct ATHLTHCompetitionPaceGoal: Codable, Identifiable {
    let tournamentID: UUID
    let userID: UUID
    let secondsPerKm: Double?
    let visibility: String
    var id: UUID { userID }

    enum CodingKeys: String, CodingKey {
        case tournamentID = "tournament_id"
        case userID = "user_id"
        case secondsPerKm = "seconds_per_km"
        case visibility
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tournamentID, forKey: .tournamentID)
        try c.encode(userID, forKey: .userID)
        try c.encode(secondsPerKm, forKey: .secondsPerKm)
        try c.encode(visibility, forKey: .visibility)
    }
}

private struct ATHLTHCompetitionPaceProposal: Decodable {
    let revision: Int
    let proposerID: UUID
    let secondsPerKm: Double
    enum CodingKeys: String, CodingKey {
        case revision
        case proposerID = "proposer_id"
        case secondsPerKm = "seconds_per_km"
    }
}

private struct ATHLTHCompetitionPaceResponse: Decodable {
    let userID: UUID
    let decision: String
    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case decision
    }
}

private struct ATHLTHCompetitionPaceAction: Encodable {
    let p_tournament_id: UUID
    let p_expected_revision: Int
    let p_action: String
    let p_seconds: Double?

    enum CodingKeys: String, CodingKey { case p_tournament_id, p_expected_revision, p_action, p_seconds }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_tournament_id, forKey: .p_tournament_id)
        try c.encode(p_expected_revision, forKey: .p_expected_revision)
        try c.encode(p_action, forKey: .p_action)
        try c.encode(p_seconds, forKey: .p_seconds)
    }
}

private struct ATHLTHCompetitionPaceExercise: Identifiable {
    let id: UUID
    let name: String
}

struct ATHLTHCompetitionEffectiveExercisePace: Decodable, Identifiable {
    let candidateID: UUID
    let userID: UUID
    let secondsPerKm: Double?
    var id: String { candidateID.uuidString + userID.uuidString }
    enum CodingKeys: String, CodingKey {
        case candidateID = "candidate_id"
        case userID = "user_id"
        case secondsPerKm = "seconds_per_km"
    }
}

private struct ATHLTHCompetitionEffectivePaceParams: Encodable {
    let p_tournament: UUID
}

extension ATHLTHCompetitionEffectiveExercisePace {
    @MainActor static func load(tournamentID: UUID) async throws -> [Self] {
        try await SupabaseEnvironment.client.rpc("competition_effective_exercise_paces",
            params: ATHLTHCompetitionEffectivePaceParams(p_tournament: tournamentID)).execute().value
    }
}

private struct ATHLTHCompetitionExercisePaceGoal: Codable, Identifiable {
    let tournamentID: UUID
    let candidateID: UUID
    let userID: UUID
    let secondsPerKm: Double?
    let visibility: String
    var id: String { candidateID.uuidString + userID.uuidString }

    enum CodingKeys: String, CodingKey {
        case tournamentID = "tournament_id"
        case candidateID = "candidate_id"
        case userID = "user_id"
        case secondsPerKm = "seconds_per_km"
        case visibility
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tournamentID, forKey: .tournamentID)
        try c.encode(candidateID, forKey: .candidateID)
        try c.encode(userID, forKey: .userID)
        try c.encode(secondsPerKm, forKey: .secondsPerKm)
        try c.encode(visibility, forKey: .visibility)
    }
}

private struct ATHLTHCompetitionPaceCard: View {
    let tournamentID: UUID
    let userID: UUID
    let canEdit: Bool
    let names: [UUID: String]
    let acceptedIDs: Set<UUID>
    let results: [ATHLTHSharedEventExerciseRow]
    let onGateChange: (ATHLTHCompetitionPaceGate) -> Void
    let runningExercises: [ATHLTHCompetitionPaceExercise]
    @State private var exerciseGoals: [ATHLTHCompetitionExercisePaceGoal] = []
    @State private var effectiveExercisePaces: [ATHLTHCompetitionEffectiveExercisePace] = []
    @State private var editingExercise: ATHLTHCompetitionPaceExercise?
    @State private var expandedExercises = false
    @State private var option: ATHLTHCompetitionPaceOption?
    @State private var sharedProposal: ATHLTHCompetitionPaceProposal?
    @State private var responses: [ATHLTHCompetitionPaceResponse] = []
    @State private var proposing = false
    @State private var proposalRevision = 0
    @State private var actionError: String?
    @State private var goals: [ATHLTHCompetitionPaceGoal] = []
    @State private var editing = false
    @State private var pace = 330
    @State private var visibility = "visible"
    @State private var saving = false
    @State private var loadFailed = false
    @Environment(\.scenePhase) private var scenePhase

    private var own: ATHLTHCompetitionPaceGoal? { goals.first { $0.userID == userID } }
    private var myResponse: String? { responses.first { $0.userID == userID }?.decision }
    private var visibleGoals: [ATHLTHCompetitionPaceGoal] {
        let others = goals.filter { $0.userID != userID }.sorted { $0.userID.uuidString < $1.userID.uuidString }
        return Array(((own.map { [$0] } ?? []) + others).prefix(8))
    }
    private var respondedCount: Int { Set(responses.map(\.userID)).intersection(acceptedIDs).count }

    @ViewBuilder private var sharedApproval: some View {
        if let proposal = sharedProposal {
            Text("Felles måltempo").font(.subheadline.weight(.semibold))
            Text(ATHLTHLobbyGoalLine.pace(proposal.secondsPerKm)).font(.title2.weight(.semibold)).monospacedDigit()
            Text(ATHLTHLocalization.choose(english: "Suggested by ", norwegian: "Foreslått av ") + (proposal.proposerID == userID ? ATHLTHLocalization.choose(english: "you", norwegian: "deg") : names[proposal.proposerID] ?? ATHLTHLocalization.choose(english: "participant", norwegian: "deltaker")))
                .font(.caption).foregroundStyle(.secondary)
            Text(ATHLTHLocalization.choose(english: "\(respondedCount) of \(acceptedIDs.count) participants have replied · version \(proposal.revision)", norwegian: "\(respondedCount) av \(acceptedIDs.count) deltakere har svart · versjon \(proposal.revision)"))
                .font(.caption).foregroundStyle(.secondary)
            if let myResponse {
                Text(myResponse == "accept" ? ATHLTHLocalization.choose(english: "You have accepted the pace", norwegian: "Du har godtatt tempoet") : ATHLTHLocalization.choose(english: "You have declined the pace", norwegian: "Du har avvist tempoet"))
                    .font(.caption.weight(.medium))
            }
            if canEdit {
                HStack {
                    Button("Godta") {
                        Task { await respond("accept", revision: proposal.revision) }
                    }.buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                    Button("Endre") { openCounterproposal() }.buttonStyle(.bordered)
                    Button("Avvis", role: .destructive) {
                        Task { await respond("decline", revision: proposal.revision) }
                    }.buttonStyle(.bordered)
                }.font(.subheadline.weight(.semibold)).disabled(saving || loadFailed)
            }
            Text("Et nytt forslag krever nytt svar. Avvist tempo betyr ikke avvist konkurranse.")
                .font(.caption).foregroundStyle(.secondary)
        } else if canEdit {
            Button("Foreslå felles måltempo") { openCounterproposal() }
                .buttonStyle(.bordered).disabled(saving || loadFailed)
        }
    }

    private func openCounterproposal() {
        pace = Int(sharedProposal?.secondsPerKm ?? own?.secondsPerKm ?? 330)
        proposalRevision = sharedProposal?.revision ?? 0
        proposing = true
        editingExercise = nil
        editing = true
    }

    var body: some View {
        Group {
            if let option {
                ATHLTHTrainTogetherSurface(spacing: 10) {
                    Label("Måltempo", systemImage: "speedometer").font(.headline)
                    if option.mode == "shared" {
                        sharedApproval
                        Divider()
                    } else if option.mode == "hidden" {
                        Text("Velg eget måltempo eller uten måltempo. Andre ser ikke valget før konkurransen er fullført, og du kan holde det helt privat.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Personlig måltempo · ingen godkjenning kreves")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if own == nil && canEdit {
                        Text("Du har ikke valgt måltempo.").font(.caption)
                    }
                    ForEach(visibleGoals) { goal in
                        HStack {
                            Text(goal.userID == userID ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : names[goal.userID] ?? ATHLTHLocalization.choose(english: "Participant", norwegian: "Deltaker"))
                            Spacer()
                            Text(ATHLTHLobbyGoalLine.pace(goal.secondsPerKm)).monospacedDigit()
                        }.font(.subheadline)
                    }
                    if canEdit {
                        Menu {
                            Button("Sett eget måltempo") {
                                proposing = false
                                editingExercise = nil
                                pace = Int(own?.secondsPerKm ?? sharedProposal?.secondsPerKm ?? 330)
                                visibility = own?.visibility ?? (option.mode == "hidden" ? "after_finish" : "visible")
                                editing = true
                            }
                            Button("Uten måltempo") {
                                Task { await save(nil, visibility: own?.visibility ?? (option.mode == "hidden" ? "after_finish" : "visible")) }
                            }
                        } label: {
                            Label("Mitt måltempo", systemImage: "slider.horizontal.3")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered).disabled(saving || loadFailed)
                    }
                    if !runningExercises.isEmpty {
                        Divider()
                        exercisePaceSection
                    }
                    if loadFailed {
                        Text("Kunne ikke oppdatere måltempo.").font(.caption).foregroundStyle(.secondary)
                    }
                    if let actionError { Text(actionError).font(.caption).foregroundStyle(.red) }
                }
                .sheet(isPresented: $editing) {
                    NavigationStack {
                        Form {
                            Stepper(ATHLTHLobbyGoalLine.pace(Double(pace)), value: $pace, in: 60...3600, step: 5)
                            if !proposing {
                                Picker("Synlighet", selection: $visibility) {
                                    if option.mode != "hidden" { Text("Synlig").tag("visible") }
                                    Text("Etter konkurransen").tag("after_finish")
                                    Text("Kun meg").tag("private")
                                }
                            }
                        }
                        .navigationTitle(proposing ? ATHLTHLocalization.choose(english: "Shared target pace", norwegian: "Felles måltempo") : editingExercise?.name ?? ATHLTHLocalization.choose(english: "My target pace", norwegian: "Mitt måltempo"))
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { editing = false } }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Lagre") {
                                    Task {
                                        let saved: Bool
                                        if proposing {
                                            saved = await respond("propose", revision: proposalRevision, seconds: Double(pace))
                                        } else if let exercise = editingExercise {
                                            saved = await saveExercise(exercise.id, seconds: Double(pace), visibility: visibility)
                                        } else {
                                            saved = await save(Double(pace), visibility: visibility)
                                        }
                                        if saved { editing = false; editingExercise = nil }
                                    }
                                }.disabled(saving)
                            }
                        }
                    }.presentationDetents([.medium])
                }
            }
        }
        .task(id: tournamentID) {
            while !Task.isCancelled {
                if scenePhase == .active { await refresh() }
                do { try await Task.sleep(for: .seconds(20)) } catch { break }
            }
        }
    }

    @MainActor private func refresh() async {
        do {
            let client = SupabaseEnvironment.client
            let options: [ATHLTHCompetitionPaceOption] = try await client.from("athlth_competition_pace_options")
                .select().eq("tournament_id", value: tournamentID).execute().value
            let rows: [ATHLTHCompetitionPaceGoal] = options.isEmpty ? [] : try await client.from("athlth_competition_pace_goals")
                .select().eq("tournament_id", value: tournamentID).execute().value
            let overrides: [ATHLTHCompetitionExercisePaceGoal] = options.isEmpty ? [] : try await client.from("athlth_competition_exercise_pace_goals")
                .select().eq("tournament_id", value: tournamentID).eq("user_id", value: userID).execute().value
            let effective: [ATHLTHCompetitionEffectiveExercisePace] = options.isEmpty ? [] :
                try await client.rpc("competition_effective_exercise_paces",
                    params: ATHLTHCompetitionEffectivePaceParams(p_tournament: tournamentID)).execute().value
            var proposals: [ATHLTHCompetitionPaceProposal] = []
            var latestResponses: [ATHLTHCompetitionPaceResponse] = []
            if options.first?.mode == "shared" {
                proposals = try await client.from("athlth_competition_pace_proposals").select()
                    .eq("tournament_id", value: tournamentID).order("revision", ascending: false).limit(1).execute().value
                if let latest = proposals.first {
                    latestResponses = try await client.from("athlth_competition_pace_responses").select()
                        .eq("tournament_id", value: tournamentID).eq("revision", value: latest.revision).execute().value
                }
            }
            let gate = canEdit ? (try? await ATHLTHCompetitionPaceGate.load(tournamentID)) ?? .unavailable : .unavailable
            guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
            onGateChange(gate)
            option = options.first
            goals = rows
            exerciseGoals = overrides
            effectiveExercisePaces = effective
            sharedProposal = proposals.first
            responses = latestResponses
            loadFailed = false
        } catch {
            if !Task.isCancelled {
                effectiveExercisePaces = []
                exerciseGoals = []
                goals = []
                sharedProposal = nil
                responses = []
                onGateChange(.unavailable)
                loadFailed = true
            }
        }
    }

    @discardableResult @MainActor
    private func respond(_ action: String, revision: Int, seconds: Double? = nil) async -> Bool {
        guard !saving, canEdit, option?.mode == "shared" else { return false }
        saving = true
        actionError = nil
        defer { saving = false }
        do {
            let input = ATHLTHCompetitionPaceAction(p_tournament_id: tournamentID,
                p_expected_revision: revision, p_action: action, p_seconds: seconds)
            try await SupabaseEnvironment.client.rpc("respond_competition_pace", params: input).execute()
            await refresh()
            return true
        } catch {
            await refresh()
            actionError = ATHLTHLocalization.choose(english: "Could not save your reply. Check whether a new proposal has arrived.", norwegian: "Kunne ikke lagre svaret. Sjekk om et nytt forslag er kommet.")
            return false
        }
    }

    private var exercisePaceSection: some View {
        DisclosureGroup("Måltempo per løpeøvelse", isExpanded: $expandedExercises) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Hver øvelse kan ha et eget måltempo. Uten en overstyring brukes ditt generelle måltempo.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(runningExercises) { exercise in
                    exercisePaceRow(exercise)
                }
            }.padding(.top, 8)
        }
        .font(.subheadline.weight(.semibold))
        .tint(ATHLTHTrainTogetherDesign.accent)
    }

    private func exercisePaceRow(_ exercise: ATHLTHCompetitionPaceExercise) -> some View {
        let goal = exerciseGoals.first { $0.candidateID == exercise.id && $0.userID == userID }
        let value = goal == nil ? own?.secondsPerKm : goal?.secondsPerKm
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(exercise.name).font(.subheadline.weight(.semibold))
                    Text(ATHLTHLobbyGoalLine.pace(value) + (goal == nil ? ATHLTHLocalization.choose(english: " · General target", norwegian: " · Generelt mål") : ATHLTHLocalization.choose(english: " · Your own choice", norwegian: " · Eget valg")))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if canEdit {
                    Menu {
                        Button("Sett eget måltempo") {
                            proposing = false
                            editingExercise = exercise
                            pace = Int(value ?? 330)
                            visibility = goal?.visibility ?? own?.visibility ?? (option?.mode == "hidden" ? "after_finish" : "visible")
                            editing = true
                        }
                        Button("Uten måltempo") {
                            Task { await saveExercise(exercise.id, seconds: nil, visibility: goal?.visibility ?? own?.visibility ?? (option?.mode == "hidden" ? "after_finish" : "visible")) }
                        }
                        if goal != nil {
                            Button("Bruk generelt måltempo") {
                                Task { await resetExercise(exercise.id) }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }.disabled(saving || loadFailed)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Edit target pace for ", norwegian: "Endre måltempo for ") + exercise.name)
                }
            }
            ForEach(Array(effectiveExercisePaces.filter { $0.candidateID == exercise.id && $0.userID != userID }.prefix(8))) { other in
                if !results.contains(where: { $0.candidateID == exercise.id && $0.userID == other.userID && $0.registeredRunningPace != nil }) {
                    HStack {
                        Text(names[other.userID] ?? ATHLTHLocalization.choose(english: "Participant", norwegian: "Deltaker"))
                        Spacer()
                        Text(ATHLTHLobbyGoalLine.pace(other.secondsPerKm)).monospacedDigit()
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }
            let finished = results.filter { $0.candidateID == exercise.id && $0.registeredRunningPace != nil }
            if !finished.isEmpty {
                HStack {
                    Text("Deltaker")
                    Spacer()
                    Text(ATHLTHLocalization.choose(english: "Target", norwegian: "Mål"))
                    Text("Registrert").frame(minWidth: 70, alignment: .trailing)
                }.font(.caption2).foregroundStyle(.secondary)
                ForEach(Array(finished.prefix(8))) { result in
                    // Only the server may decide which effective goal can
                    // be revealed; a missing row must remain hidden.
                    let effective = effectiveExercisePaces.first { $0.candidateID == exercise.id && $0.userID == result.userID }
                    let target = result.userID == userID ? value : effective?.secondsPerKm
                    HStack {
                        Text(result.userID == userID ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : names[result.userID] ?? ATHLTHLocalization.choose(english: "Participant", norwegian: "Deltaker")).lineLimit(1)
                        Spacer()
                        Text(ATHLTHLobbyGoalLine.pace(target))
                        Text(ATHLTHLobbyGoalLine.pace(result.registeredRunningPace))
                            .frame(minWidth: 70, alignment: .trailing)
                    }.font(.caption.monospacedDigit())
                }
            }
        }
    }

    @discardableResult @MainActor
    private func saveExercise(_ candidateID: UUID, seconds: Double?, visibility: String) async -> Bool {
        guard !saving, canEdit, option != nil else { return false }
        saving = true
        actionError = nil
        defer { saving = false }
        do {
            let goal = ATHLTHCompetitionExercisePaceGoal(tournamentID: tournamentID, candidateID: candidateID,
                userID: userID, secondsPerKm: seconds, visibility: visibility)
            try await SupabaseEnvironment.client.from("athlth_competition_exercise_pace_goals")
                .upsert(goal, onConflict: "tournament_id,candidate_id,user_id").execute()
            await refresh()
            return !loadFailed
        } catch {
            actionError = ATHLTHLocalization.choose(english: "Could not save the target pace for the exercise.", norwegian: "Kunne ikke lagre måltempo for øvelsen.")
            return false
        }
    }

    @MainActor private func resetExercise(_ candidateID: UUID) async {
        guard !saving, canEdit else { return }
        saving = true
        defer { saving = false }
        do {
            try await SupabaseEnvironment.client.from("athlth_competition_exercise_pace_goals")
                .delete().eq("tournament_id", value: tournamentID).eq("candidate_id", value: candidateID)
                .eq("user_id", value: userID).execute()
            await refresh()
        } catch { actionError = ATHLTHLocalization.choose(english: "Could not restore the general target pace.", norwegian: "Kunne ikke gjenopprette generelt måltempo.") }
    }

    @discardableResult @MainActor private func save(_ seconds: Double?, visibility: String) async -> Bool {
        guard !saving, canEdit, option != nil else { return false }
        saving = true
        defer { saving = false }
        do {
            let goal = ATHLTHCompetitionPaceGoal(tournamentID: tournamentID, userID: userID,
                secondsPerKm: seconds, visibility: visibility)
            try await SupabaseEnvironment.client.from("athlth_competition_pace_goals")
                .upsert(goal, onConflict: "tournament_id,user_id").execute()
            await refresh()
            return !loadFailed
        } catch { loadFailed = true; return false }
    }
}


/// Response-only gate: counts are visible to members, never private target values.
struct ATHLTHCompetitionPaceGate: Decodable, Equatable {
    let available: Bool
    let remaining: Int
    let myPending: Bool

    enum CodingKeys: String, CodingKey {
        case available, remaining
        case myPending = "my_pending"
    }

    static let unavailable = Self(available: false, remaining: 0, myPending: false)
    var permitsOwnReady: Bool { available && !myPending }
    var permitsStart: Bool { available && remaining == 0 }
    var detail: String? {
        if !available { return ATHLTHLocalization.choose(english: "Checking pace responses", norwegian: "Kontrollerer tempovalg") }
        if myPending { return ATHLTHLocalization.choose(english: "Respond to the pace choice first", norwegian: "Svar på tempovalget først") }
        if remaining > 0 {
            return ATHLTHLocalization.choose(english: "\(remaining) participants have not responded to pace", norwegian: "\(remaining) deltakere har ikke svart på tempovalget")
        }
        return nil
    }

    private struct Parameters: Encodable { let p_tournament: UUID }
    @MainActor static func load(_ id: UUID) async throws -> Self {
        try await SupabaseEnvironment.client.rpc("competition_pace_gate", params: Parameters(p_tournament: id)).execute().value
    }
}
