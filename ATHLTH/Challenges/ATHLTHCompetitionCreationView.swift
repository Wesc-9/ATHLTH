import SwiftUI
import UIKit

/// Shared competition entry. Every format publishes through the tournament service.
enum ATHLTHCompetitionFormat: String, CaseIterable, Identifiable {
    case duel, single, league, cup
    var id: String { rawValue }

    var title: String {
        switch self {
        case .duel: ATHLTHLocalization.choose(english: "Duel", norwegian: "Duell")
        case .single: ATHLTHLocalization.choose(english: "Single competition", norwegian: "Enkeltkonkurranse")
        case .league: ATHLTHLocalization.choose(english: "League", norwegian: "Liga")
        case .cup: "Cup"
        }
    }
    var subtitle: String {
        switch self {
        case .duel: return ATHLTHLocalization.choose(
            english: "One opponent, one or more exercises.",
            norwegian: "Én motstander. Én eller flere øvelser.")
        case .single: return ATHLTHLocalization.choose(
            english: "One shared competition with one or more exercises, for three or more athletes.",
            norwegian: "Én felles konkurranse med én eller flere øvelser.")
        case .league: return ATHLTHLocalization.choose(
            english: "Compete in multiple exercises and collect points in a league table.",
            norwegian: "Konkurrer i flere øvelser og samle poeng i en ligatabell.")
        case .cup: return ATHLTHLocalization.choose(
            english: "Knockout rounds lead to one champion.",
            norwegian: "Utslagsrunder frem til én vinner.")
        }
    }
    var symbol: String {
        switch self {
        case .duel: "person.2.fill"
        case .single: "person.3.sequence.fill"
        case .league: "list.number"
        case .cup: "trophy.fill"
        }
    }
}

/// Pure entry policy. A tournament or duel cannot be published with
/// nonexistent rivals, duplicated participants or invalid measures.
enum ATHLTHCompetitionCreationPolicy {
    /// Short and neutral for both sides: what is contested, then who.
    static func duelName(owner: String, opponent: String?, branches: [String],
                         exercises: [String] = [],
                         norwegian: Bool = ATHLTHLocalization.isNorwegian) -> String {
        let opponentName = opponent?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rival = opponentName.flatMap { $0.isEmpty ? nil : $0 } ?? (norwegian ? "motstander" : "opponent")
        let subject = contestLabel(branches: branches, exercises: exercises, norwegian: norwegian)
        let prefix = subject.map { String($0.prefix(36)) + " · " } ?? ""
        let namesBudget = max(2, 80 - prefix.count - 4)
        let firstBudget = min(owner.count, namesBudget / 2)
        let secondBudget = max(1, namesBudget - firstBudget)
        return String((prefix + String(owner.prefix(firstBudget)) + " vs " +
            String(rival.prefix(secondBudget))).prefix(80))
    }

    /// Leagues, cups and shared competitions: the exercises set them apart,
    /// and the date does until any are chosen.
    static func groupName(format: String, branches: [String], exercises: [String],
                          date: Date = Date(),
                          norwegian: Bool = ATHLTHLocalization.isNorwegian) -> String {
        let locale = Locale(identifier: norwegian ? "nb_NO" : "en_GB")
        let subject = contestLabel(branches: branches, exercises: exercises, norwegian: norwegian)
            ?? date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
        return String((format + " · " + subject).prefix(80))
    }

    /// The first exercise and how many more, otherwise the disciplines.
    private static func contestLabel(branches: [String], exercises: [String],
                                     norwegian: Bool) -> String? {
        if let first = exercises.first {
            return exercises.count == 1 ? first : "\(first) +\(exercises.count - 1)"
        }
        return branches.isEmpty ? nil : branches.joined(separator: norwegian ? " og " : " and ")
    }

    /// The canonical activity grid never hides unsupported categories.
    /// Do not silently map cycling, mobility or custom to a different sport.
    /// These categories stay visible but cannot create unscorable events.
    static func quickStartActivity(for type: ATHLTHPlannedWorkoutType) -> ATHLTHQuickStartActivity? {
        switch type {
        case .running: return .running
        case .walking: return .walking
        case .strength: return .strength
        case .cycling, .mobility, .custom: return nil
        }
    }

    static func sport(_ activity: ATHLTHQuickStartActivity) -> ATHLTHChallengeSport {
        switch activity {
        case .running: .running
        case .walking: .walking
        case .strength: .strength
        }
    }
    static func tournamentActivity(
        _ activity: ATHLTHQuickStartActivity
    ) -> ATHLTHTournamentActivity {
        switch activity {
        case .running: .running
        case .walking: .walking
        case .strength: .strength
        }
    }
    static func minOpponents(_ format: ATHLTHCompetitionFormat) -> Int {
        switch format {
        case .duel: 1
        case .single: 2
        case .league: 1
        case .cup: 3
        }
    }

    static func maxOpponents(_ format: ATHLTHCompetitionFormat) -> Int {
        format == .duel ? 1 : 20
    }

    /// The allowed number of people including the organizer, such as "3–21".
    static func participantText(_ format: ATHLTHCompetitionFormat) -> String {
        let lowest = minOpponents(format) + 1
        let highest = maxOpponents(format) + 1
        let range = lowest == highest ? "\(lowest)" : "\(lowest)–\(highest)"
        return ATHLTHLocalization.choose(english: "\(range) participants", norwegian: "\(range) deltakere")
    }

    // The format chooser never depends on a completed roster. These checks
    // are applied before review and again before publishing from Rules.
    static func canCompleteSetup(name: String, ownerID: UUID, opponents: Set<UUID>,
                                 format: ATHLTHCompetitionFormat) -> Bool {
        let length = name.trimmingCharacters(in: .whitespacesAndNewlines).count
        return (3...80).contains(length) && !opponents.contains(ownerID) &&
            opponents.count >= minOpponents(format) &&
            opponents.count <= maxOpponents(format)
    }

    static func setupIssue(name: String, ownerID: UUID, opponents: Set<UUID>,
                           availableFriends: Set<UUID>, format: ATHLTHCompetitionFormat) -> String? {
        if !opponents.isSubset(of: availableFriends) { return ATHLTHLocalization.choose(english: "Check participants missing from your friends list.", norwegian: "Sjekk deltakere som mangler i vennelisten.") }
        if !(3...80).contains(name.trimmingCharacters(in: .whitespacesAndNewlines).count) {
            return ATHLTHLocalization.choose(english: "The name must be 3–80 characters.", norwegian: "Navnet må ha 3–80 tegn.")
        }
        let missing = minOpponents(format) - opponents.count
        if missing > 0 { return missing == 1 ? ATHLTHLocalization.choose(english: "Add one more participant.", norwegian: "Legg til én deltaker til.") : ATHLTHLocalization.choose(english: "Add \(missing) more participants.", norwegian: "Legg til \(missing) deltakere til.") }
        if opponents.count > maxOpponents(format) {
            return ATHLTHLocalization.choose(
                english: "No more than \(maxOpponents(format) + 1) participants, including you.",
                norwegian: "Maks \(maxOpponents(format) + 1) deltakere, inkludert deg.")
        }
        return canCompleteSetup(name: name, ownerID: ownerID, opponents: opponents, format: format)
            ? nil : ATHLTHLocalization.choose(english: "Check the participant list.", norwegian: "Sjekk deltakerlisten.")
    }

    static func opponentsAfterFormatChange(
        _ chosen: Set<UUID>, format: ATHLTHCompetitionFormat, preferred: UUID?
    ) -> Set<UUID> {
        guard format == .duel, chosen.count > 1 else { return chosen }
        if let preferred, chosen.contains(preferred) { return [preferred] }
        return Set(chosen.sorted { $0.uuidString < $1.uuidString }.prefix(1))
    }

    static func canPublish(
        name: String,
        ownerID: UUID,
        opponents: Set<UUID>,
        format: ATHLTHCompetitionFormat,
        metric: ATHLTHChallengeScoring,
        activity: ATHLTHQuickStartActivity,
        distanceKM: Double,
        durationMinutes: Double,
        exerciseName: String,
        hasRoute: Bool = false,
        endsAt: Date,
        now: Date
    ) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...80).contains(trimmed.count),
              !opponents.contains(ownerID),
              opponents.count >= minOpponents(format),
              opponents.count <= 20,
              (format != .duel || opponents.count == 1),
              (format != .duel ||
               (endsAt > now.addingTimeInterval(600) &&
                endsAt <= now.addingTimeInterval(90 * 86_400)))
        else { return false }
        guard format == .duel else { return true }

        switch activity {
        case .running, .walking:
            guard [.fastestDistance, .fastestRoute, .farthestInTime, .mostDistance]
                .contains(metric) else { return false }
            if metric == .fastestRoute { return hasRoute }
            if metric == .fastestDistance {
                return distanceKM.isFinite && (0.1...500).contains(distanceKM)
            }
            if metric == .farthestInTime {
                return durationMinutes.isFinite &&
                    ((10.0 / 60.0)...1_440.0).contains(durationMinutes)
            }
        case .strength:
            guard [.workoutVolume, .mostReps, .heaviestWeight, .exerciseVolume]
                .contains(metric) else { return false }
            if metric != .workoutVolume {
                return !exerciseName.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty
            }
        }
        return true
    }
}

/// iPad uses a live review alongside the editor; phones retain the review step.
@MainActor
enum ATHLTHCompetitionWorkspacePolicy {
    static var usesLiveSummary: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    static func sidebarWidth(available: CGFloat) -> CGFloat? {
        guard available >= 900 else { return nil }
        return min(440, max(320, available * 0.33))
    }
}

/// One adaptive workspace for both creation stages. Independent scroll
/// surfaces keep the overview accessible without moving the editor.
struct ATHLTHCompetitionWorkspace: View {
    let editor: AnyView
    let summary: AnyView
    @State private var compactSummaryExpanded = false

    var body: some View {
        GeometryReader { geometry in
            if let width = ATHLTHCompetitionWorkspacePolicy.sidebarWidth(available: geometry.size.width) {
                HStack(alignment: .top, spacing: 0) {
                    editor
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    ScrollView {
                        summaryContent
                    }
                    .scrollIndicators(.hidden)
                    .frame(width: width)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(ATHLTHTrainDesign.canvas)
                }
            } else {
                VStack(spacing: 0) {
                    Button {
                        compactSummaryExpanded.toggle()
                    } label: {
                        HStack {
                            Label("Sammendrag", systemImage: "list.bullet.rectangle")
                            Spacer()
                            Image(systemName: compactSummaryExpanded ? "chevron.up" : "chevron.down")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(compactSummaryExpanded ? ATHLTHLocalization.choose(english: "Expanded", norwegian: "Utvidet") : ATHLTHLocalization.choose(english: "Collapsed", norwegian: "Sammenfoldet"))
                    if compactSummaryExpanded {
                        ScrollView { summaryContent }
                            .frame(maxHeight: min(320, geometry.size.height * 0.42))
                    }
                    Divider()
                    editor
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private var summaryContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sammendrag")
                .font(ATHLTHTrainDesign.cardTitle)
                .accessibilityAddTraits(.isHeader)
            summary
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shared first step: choose the format. All details are edited in rules.
/// A local recovery checkpoint, separate from saved/published competitions.
struct ATHLTHCompetitionCreationCheckpoint: Codable {
    let owner: UUID
    let format: String
    let leagueStyle: ATHLTHTournamentFormat
    let customTitle: String
    let opponents: [UUID]
    let rules: ATHLTHTournamentDraft?
    let inRules: Bool
    let scrollID: String?
    var updatedAt: Date? = Date()

    var hasProgress: Bool { inRules || rules != nil || !opponents.isEmpty || (!customTitle.isEmpty && customTitle != ATHLTHCompetitionFormat(rawValue: format)?.title) }

    static func key(owner: UUID, entry: String) -> String {
        "athlth.competition.creation.v1." + owner.uuidString + "." + entry
    }
    static func load(owner: UUID, entry: String, defaults: UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey: key(owner: owner, entry: entry)),
              let checkpoint = try? JSONDecoder().decode(Self.self, from: data),
              checkpoint.owner == owner, checkpoint.rules.map({ $0.ownerID == owner }) ?? true
        else { return nil }
        return checkpoint
    }
    func save(entry: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key(owner: owner, entry: entry))
        }
    }
    static func clear(owner: UUID, entry: String, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(owner: owner, entry: entry))
    }
}

/// Live rule autosaves must not mutate the presenting view's SwiftUI state.
@MainActor
private final class ATHLTHCompetitionLiveCheckpoint {
    var draft: ATHLTHTournamentDraft?
    var scrollID: String?
    func reset() { draft = nil; scrollID = nil }
}

struct ATHLTHCompetitionCreationView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var checkpointOwner: UUID?
    @State private var restoredRuleScrollID: String?
    @State private var confirmDiscard = false
    @State private var closeAfterDraftDecision = false

    // Keep the caller interface for the route and activity shortcuts.
    let initialActivity: ATHLTHQuickStartActivity
    let advanced: Bool
    var initialFormat: ATHLTHCompetitionFormat? = nil
    var preselectedFriend: SocialProfileCard? = nil
    var preselectedRoute: TrainingRoute? = nil
    var preselectedDistanceKM: Double? = nil
    var preselectedExerciseID: UUID? = nil
    var choosesActivityInRules = false
    var weeklyFriendChallenge = false

    @State private var format: ATHLTHCompetitionFormat = .duel
    @State private var leagueStyle: ATHLTHTournamentFormat = .league
    @State private var competitionTitle = ""
    @State private var chosenIDs: Set<UUID> = []
    @State private var showingRules = false
    @State private var finishAfterRules = false
    @State private var ruleDraft: ATHLTHTournamentDraft?
    @State private var liveRuleCheckpoint = ATHLTHCompetitionLiveCheckpoint()
    @State private var didInitialize = false

    private var selectedPeople: [SocialProfileCard] {
        social.mutualFollows.filter { chosenIDs.contains($0.userID) }
    }

    private var checkpointEntry: String {
        (initialFormat?.rawValue ?? "any") + "." + (preselectedFriend?.userID.uuidString ?? "none") + "." +
            String(describing: initialActivity) + "." + String(choosesActivityInRules) +
            (preselectedExerciseID.map { ".exercise." + $0.uuidString } ?? "") +
            (weeklyFriendChallenge ? ".weeklyFriend" : "")
    }
    private func persistCheckpoint(inRules: Bool? = nil) {
        guard let owner = checkpointOwner, owner == session.profile.userID,
              session.signedIn, !finishAfterRules, !closeAfterDraftDecision else { return }
        let latest = liveRuleCheckpoint.draft ?? ruleDraft
        let roster = latest.map { Set($0.participants.map(\.id)).subtracting([owner]) } ?? chosenIDs
        ATHLTHCompetitionCreationCheckpoint(owner: owner, format: format.rawValue,
            leagueStyle: format == .league ? (latest?.format ?? leagueStyle) : leagueStyle,
            customTitle: latest?.title ?? competitionTitle,
            opponents: roster.sorted { $0.uuidString < $1.uuidString },
            rules: latest, inRules: inRules ?? showingRules,
            scrollID: liveRuleCheckpoint.draft == nil ? restoredRuleScrollID : liveRuleCheckpoint.scrollID).save(entry: checkpointEntry)
    }
    private func clearCheckpoint() {
        liveRuleCheckpoint.reset()
        if let owner = checkpointOwner {
            ATHLTHCompetitionCreationCheckpoint.clear(owner: owner, entry: checkpointEntry)
        }
    }

    private func acceptRuleDraft(_ draft: ATHLTHTournamentDraft) {
        ruleDraft = draft
        competitionTitle = draft.title
        chosenIDs = Set(draft.participants.map(\.id)).subtracting([draft.ownerID])
        if format == .league { leagueStyle = draft.format }
    }

    private var participants: [ATHLTHTournamentParticipant] {
        chosenIDs.sorted { $0.uuidString < $1.uuidString }.compactMap { id in
            if let person = selectedPeople.first(where: { $0.userID == id }) {
                return ATHLTHTournamentParticipant(id: id, username: person.username ?? person.resolvedName)
            }
            if let friend = preselectedFriend, friend.userID == id {
                return ATHLTHTournamentParticipant(id: id, username: friend.username ?? friend.resolvedName)
            }
            return ruleDraft?.participants.first { $0.id == id } ??
                ATHLTHTournamentParticipant(id: id, username: ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver"))
        }
    }

    var body: some View {
        Group {
            if initialFormat == nil {
                formatStep
            } else {
                // The format was already chosen in the competition menu.
                // Rules sit directly on that menu; this step must not appear.
                ATHLTHTrainDesign.canvas.ignoresSafeArea()
            }
        }
        .fullScreenCover(isPresented: $showingRules.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            if finishAfterRules { clearCheckpoint(); dismiss() }
            else if scenePhase == .active {
                if let latest = liveRuleCheckpoint.draft {
                    acceptRuleDraft(latest)
                    restoredRuleScrollID = liveRuleCheckpoint.scrollID
                    liveRuleCheckpoint.reset()
                }
                persistCheckpoint(inRules: false)
                if initialFormat != nil { dismiss() }
            }
        }) {
            ATHLTHTournamentCreator(
                preset: format == .cup ? .cup : format == .league ? leagueStyle : .league,
                fixedClubID: nil,
                singleEventMode: format == .single || format == .duel,
                duelMode: format == .duel,
                initialTitle: competitionTitle,
                continuation: ruleDraft,
                fixedInvitees: participants,
                entryFormat: format,
                entryHasRouteHint: preselectedRoute != nil || preselectedDistanceKM != nil,
                initialActivity: choosesActivityInRules ? nil :
                    ATHLTHCompetitionCreationPolicy.tournamentActivity(initialActivity),
                initialExerciseIDs: preselectedExerciseID.map { [$0] },
                weeklyFriendChallenge: weeklyFriendChallenge,
                onBack: { draft in
                    acceptRuleDraft(draft)
                    if liveRuleCheckpoint.draft != nil { restoredRuleScrollID = liveRuleCheckpoint.scrollID }
                    liveRuleCheckpoint.reset()
                    persistCheckpoint(inRules: false)
                },
                restoredScrollID: restoredRuleScrollID,
                onCheckpoint: { draft, scrollID in
                    guard !finishAfterRules, !closeAfterDraftDecision else { return }
                    liveRuleCheckpoint.draft = draft
                    liveRuleCheckpoint.scrollID = scrollID
                    persistCheckpoint(inRules: true)
                },
                onPublished: { _ in finishAfterRules = true; clearCheckpoint() },
                onSave: { draft in
                    var saved = ATHLTHTournamentDraftStore.load(session.profile.userID)
                    saved.removeAll { $0.id == draft.id }
                    saved.append(draft)
                    ATHLTHTournamentDraftStore.save(saved, owner: session.profile.userID)
                    finishAfterRules = true
                    clearCheckpoint()
                }
            )
        }
        .presentationDetents([.large])
        #if targetEnvironment(simulator)
        .task {
            // App Store video: choose each format in turn.
            guard ATHLTHStoreScene.requested == .compete else { return }
            try? await Task.sleep(for: .seconds(15))
            for choice in [ATHLTHCompetitionFormat.single, .league, .cup, .duel] {
                withAnimation(.easeInOut(duration: 0.3)) { format = choice }
                try? await Task.sleep(for: .seconds(1.6))
            }
        }
        #endif
        .onAppear {
            guard !didInitialize else { return }
            didInitialize = true
            format = initialFormat ?? .duel
            competitionTitle = weeklyFriendChallenge ?
                ATHLTHLocalization.choose(english: "Weekly friend challenge", norwegian: "Ukens venneutfordring") :
                (format == .duel ? "" : format.title)
            checkpointOwner = session.signedIn ? session.profile.userID : nil
            if let owner = checkpointOwner,
               let saved = ATHLTHCompetitionCreationCheckpoint.load(owner: owner, entry: checkpointEntry),
               let savedFormat = ATHLTHCompetitionFormat(rawValue: saved.format),
               initialFormat == nil || initialFormat == savedFormat {
                format = savedFormat
                leagueStyle = saved.leagueStyle
                competitionTitle = saved.customTitle
                chosenIDs = Set(saved.opponents)
                ruleDraft = saved.rules
                restoredRuleScrollID = saved.scrollID
                showingRules = saved.inRules || initialFormat != nil
                return
            }
            if let friend = preselectedFriend, friend.userID != session.profile.userID {
                chosenIDs = [friend.userID]
            }
            if initialFormat != nil { showingRules = true }
            persistCheckpoint()
        }
        .onChange(of: competitionTitle) { _, _ in persistCheckpoint() }
        .onChange(of: chosenIDs) { _, _ in persistCheckpoint() }
        .onChange(of: format) { _, _ in persistCheckpoint() }
        .onChange(of: leagueStyle) { _, _ in persistCheckpoint() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && !showingRules { persistCheckpoint() }
        }
        .onChange(of: session.profile.userID) { _, _ in dismiss() }
        .onChange(of: session.signedIn) { _, signedIn in if !signedIn { dismiss() } }
        .sensoryFeedback(.selection, trigger: confirmDiscard) { _, isPresented in isPresented }
        .sheet(isPresented: $confirmDiscard, onDismiss: {
            // Swipe down or continue editing closes only the decision sheet.
            // Close the setup after the sheet transition, not simultaneously.
            if closeAfterDraftDecision { dismiss() }
        }) {
            ATHLTHDiscardDraftSheet(
                kind: .competition,
                onKeepEditing: {},
                onSaveDraftAndClose: {
                    persistCheckpoint(inRules: false)
                    closeAfterDraftDecision = true
                    confirmDiscard = false
                },
                onDiscard: {
                    // Prevent a scene change during dismissal from recreating
                    // the checkpoint immediately after the explicit discard.
                    closeAfterDraftDecision = true
                    clearCheckpoint()
                    confirmDiscard = false
                }
            )
        }
    }

    private var formatStep: some View {
        NavigationStack {
            setupEditor
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Avbryt") { confirmDiscard = true }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 4) {
                    Button {
                        liveRuleCheckpoint.reset()
                        showingRules = true
                        persistCheckpoint(inRules: true)
                    } label: {
                        Label("Fortsett til regler", systemImage: "arrow.right")
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(ATHLTHTrainDesign.bronze, in: RoundedRectangle(cornerRadius: 17))
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(ATHLTHTrainDesign.canvas)
                    .accessibilityIdentifier("athlth-competition-publish")
                }
            }
        }
    }

    private var setupEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Konkurranseform").font(ATHLTHTrainDesign.sectionHeading)
                ForEach(initialFormat.map { [$0] } ?? ATHLTHCompetitionFormat.allCases) { item in
                    Button {
                        guard format != item else { return }
                        format = item
                        leagueStyle = .league
                        chosenIDs = ATHLTHCompetitionCreationPolicy.opponentsAfterFormatChange(
                            chosenIDs, format: item, preferred: preselectedFriend?.userID)
                        competitionTitle = item == .duel ? "" : item.title
                        ruleDraft = nil
                        restoredRuleScrollID = nil
                        liveRuleCheckpoint.reset()
                    } label: {
                        ATHLTHCompetitionEntryView.compactArtworkCard(
                            artwork: ATHLTHCompetitionEntryView.artworkName(for: item),
                            participants: ATHLTHCompetitionCreationPolicy.participantText(item),
                            symbol: item.symbol,
                            title: item.title,
                            subtitle: item.subtitle,
                            showsArrow: false,
                            selected: format == item
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(item.title + ", " + item.subtitle))
                    .accessibilityAddTraits(format == item ? .isSelected : [])
                    .accessibilityIdentifier("athlth-competition-setup-format-\(item.rawValue)")
                }
            }
            .padding(18)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
    }

}
