import SwiftUI

private enum ATHLTHTournamentLobbyTab: String, CaseIterable, Identifiable {
    case rules, members, exercises, chat
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rules: return ATHLTHLocalization.choose(english: "Rules", norwegian: "Regler")
        case .members: return ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere")
        case .exercises: return ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser")
        case .chat: return "Chat"
        }
    }
}

private struct ATHLTHTournamentReplacementSelection: Identifiable {
    let id: UUID
    let name: String
}

/// Competition-specific sections embedded in the universal lobby. All visible actions call
/// server-authorized RPCs; no local ready/vote/message state is treated as
/// authoritative until the server confirms and the view reloads.
struct ATHLTHTournamentLobbyView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    let tournament: ATHLTHTournamentRemote
    let entries: [ATHLTHTournamentRemoteEntry]
    let names: [UUID: String]
    let matches: [ATHLTHTournamentRemoteMatch]
    var openChatInitially = false
    var requestedSection: String? = nil
    var navigationRequest = UUID()
    var paceGate: ATHLTHCompetitionPaceGate = .unavailable
    var changedExerciseIDs: Set<UUID> = []
    var removedExerciseCount = 0
    let onChange: @MainActor () async -> Void

    @State private var tab: ATHLTHTournamentLobbyTab = .rules
    @State private var candidates: [ATHLTHTournamentExerciseCandidateRemote] = []
    @State private var votes: [ATHLTHTournamentExerciseVoteRemote] = []
    @State private var exerciseNames: [UUID: String] = [:]
    @State private var messages: [ATHLTHTournamentLobbyMessageRemote] = []
    @State private var inviteRequests: [ATHLTHTournamentInviteRequestRemote] = []
    @State private var replacements: [ATHLTHTournamentPlayerChangeRemote] = []
    @State private var replacementVotes: [ATHLTHTournamentPlayerChangeVoteRemote] = []
    @State private var exerciseQuery = ""
    @State private var exerciseResults: [ATHLTHTournamentExerciseSearchResult] = []
    @State private var chatText = ""
    @State private var announcing = false
    @State private var busy = false
    @State private var loading = true
    @State private var reloading = false
    @State private var hasLoaded = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var errorMessage: String?
    @State private var showAllAthletes = false
    @State private var pendingForfeit: ATHLTHTournamentReplacementSelection?
    @State private var replacementSelection: ATHLTHTournamentReplacementSelection?

    private let cloud = ATHLTHTournamentLobbyCloudService()
    private var userID: UUID { session.profile.userID }
    private var isOwner: Bool { userID == tournament.ownerID }
    private var myEntry: ATHLTHTournamentRemoteEntry? {
        entries.first { $0.userID == userID }
    }
    private var accepted: [ATHLTHTournamentRemoteEntry] {
        entries.filter { $0.response == "accepted" && $0.removedAt == nil }
    }
    private var isAccepted: Bool {
        accepted.contains { $0.userID == userID }
    }
    private var readyCount: Int { accepted.filter(\.isReady).count }
    private var finalized: Bool { tournament.exerciseSelectionFinalizedAt != nil }
    private var hasAcceptedRules: Bool {
        tournament.rulesConfirmedAt != nil &&
        myEntry?.agreedRuleVersion == tournament.ruleVersion
    }
    private var selectedCandidates: [ATHLTHTournamentExerciseCandidateRemote] {
        candidates.filter { $0.selectedPosition != nil }
            .sorted { ($0.selectedPosition ?? 0) < ($1.selectedPosition ?? 0) }
    }
    private var candidatePeriodOpen: Bool {
        tournament.status == "inviting" && !finalized &&
        (tournament.exerciseMode != .vote ||
         Date() < (tournament.proposalsCloseAt ?? .distantPast))
    }
    private var ballotOpen: Bool {
        tournament.status == "inviting" && !finalized &&
        tournament.exerciseMode == .vote &&
        Date() >= (tournament.proposalsCloseAt ?? .distantFuture) &&
        Date() < (tournament.votesCloseAt ?? .distantPast)
    }
    private var canSuggest: Bool {
        candidatePeriodOpen && tournament.rulesConfirmedAt != nil &&
        (tournament.exerciseMode == .owner ? isOwner : isAccepted)
    }
    private var myVotes: Set<UUID> {
        Set(votes.filter { $0.voterID == userID }.map(\.candidateID))
    }
    private var neededReady: Int { max(0, accepted.count - readyCount) }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            hero

            ATHLTHLobbyTabs(tabs: ATHLTHTournamentLobbyTab.allCases, selection: $tab,
                            title: { $0.title })

            if let errorMessage {
                Label(errorMessage,systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(12)
                    .background(ATHLTHArenaV3Style.panel())
            }
            if loading {
                ProgressView("Henter lobby…")
                    .frame(maxWidth: .infinity,minHeight: 130)
            } else {
                switch tab {
                case .rules:
                    ATHLTHLobbyApprovalCard(
                        resolved: accepted.filter { $0.agreedRuleVersion == tournament.ruleVersion && tournament.rulesConfirmedAt != nil }.count,
                        total: accepted.count
                    ) {
                        ATHLTHTournamentLobbyRulesView(
                            tournament: tournament,
                            entries: entries,
                            names: names,
                            onChange: onChange
                        )
                    }
                case .members: participantsContent
                case .exercises: exercisesContent
                case .chat: chatContent
                }
            }
        }
        .task(id: tournament.id) {
            if let requestedSection, let destination = ATHLTHTournamentLobbyTab(rawValue: requestedSection) {
                tab = destination
            } else if openChatInitially { tab = .chat }
            await reload()
        }
        .onChange(of: navigationRequest) { _, _ in
            if let requestedSection, let destination = ATHLTHTournamentLobbyTab(rawValue: requestedSection) { tab = destination }
        }
        .task(id: exerciseQuery) {
            guard canSuggest && exerciseQuery.trimmingCharacters(
                in: .whitespacesAndNewlines).count >= 2 else {
                exerciseResults = []
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(300))
                try Task.checkCancellation()
                let result = try await cloud.searchCompetitionExercises(
                    exerciseQuery,
                    allowed: tournament.allowedActivities
                )
                if !Task.isCancelled { exerciseResults = result }
            } catch {
                if !Task.isCancelled {
                    errorMessage = ATHLTHLocalization.choose(english: "Could not search the exercise library.", norwegian: "Kunne ikke søke i øvelsesbiblioteket.")
                }
            }
        }
        .onChange(of: messages.last?.id) { _, _ in
            markChatRead()
        }
        .onChange(of: tab) { _, _ in
            markChatRead()
        }
        .task(id: tab) {
            if tab == .chat, hasLoaded,
               let updated = try? await cloud.messages(tournamentID: tournament.id),
               !Task.isCancelled { messages = updated }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
                guard scenePhase == .active, !busy else { continue }
                if tab == .chat {
                    if let updated = try? await cloud.messages(
                        tournamentID: tournament.id
                    ) {
                        if !Task.isCancelled { messages = updated }
                    }
                } else {
                    // Chat has its own refresh; avoid loading it on every
                    // participant, exercise or rule status poll.
                    await onChange()
                    guard !Task.isCancelled else { return }
                    await reload(includeMessages: false)
                }
            }
        }
        .fullScreenCover(item: $replacementSelection) { selected in
            ATHLTHTournamentReplacementPicker(
                personToReplace: selected.name
            ) { replacement in
                await perform {
                    try await cloud.requestReplacement(
                        tournamentID: tournament.id,
                        oldID: selected.id,
                        newID: replacement
                    )
                }
            }
            .environmentObject(social)
        }
        .sheet(item: $pendingForfeit) { selected in
            ATHLTHCompetitionConfirmationCard(
                title: ATHLTHLocalization.choose(english: "Give a walkover?", norwegian: "Gi walkover?"),
                message: ATHLTHLocalization.choose(english: "Previously approved results are kept. Undecided matches are recorded as losses for the participant who is removed.", norwegian: "Tidligere godkjente resultater bevares. Uavgjorte kamper registreres som tap for deltakeren som fjernes."),
                actionTitle: ATHLTHLocalization.choose(english: "Give walkover", norwegian: "Gi walkover"),
                onConfirm: {
                    Task {
                        await perform {
                            try await cloud.forfeit(
                                tournamentID: tournament.id, playerID: selected.id
                            )
                        }
                    }
                }
            )
        }
    }

    // Lifecycle is already shown by the universal status card above the tabs.
    // Keep only the competition-specific selection information here.
    private var hero: some View {
        ATHLTHTrainTogetherSurface(spacing: 8) {
            HStack {
                Label(finalized ? ATHLTHLocalization.choose(english: "The exercises are decided", norwegian: "Øvelsene er bestemt") :
                      tournament.exerciseMode == .vote ? ATHLTHLocalization.choose(english: "Suggestions and voting", norwegian: "Forslag og avstemning") : ATHLTHLocalization.choose(english: "Exercises being set up", norwegian: "Øvelser under oppsett"),
                      systemImage: finalized ? "checkmark.circle" : "list.bullet.rectangle")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 6)
                Text(tournament.exerciseMode == .open && !finalized
                     ? ATHLTHLocalization.choose(english: "\(candidates.count) suggested", norwegian: "\(candidates.count) foreslått")
                     : ATHLTHLocalization.choose(english: "\(selectedCandidates.count)/\(tournament.exerciseCount) selected", norwegian: "\(selectedCandidates.count)/\(tournament.exerciseCount) valgt"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
        }
    }

    private func markChatRead() {
        guard tab == .chat, scenePhase == .active, session.signedIn else { return }
        ATHLTHLobbyReadCursor.markRead(room: tournament.id, viewer: userID, competition: true,
            through: messages.filter { $0.authorID != userID }.map(\.createdAt).max())
    }

    private var participantsContent: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Deltakere")
                    .font(.system(size: 23,weight: .regular,design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Button { Task { await reload() } } label: {
                    Label("Oppdater",systemImage: "arrow.clockwise")
                        .font(.caption.weight(.medium))
                }
                .tint(ATHLTHArenaV3Style.gold)
            }

            if tournament.status == "inviting" && isAccepted {
                Button {
                    Task {
                        await perform {
                            let goingReady = !(myEntry?.isReady ?? false)
                            if goingReady {
                                let gate = try await ATHLTHCompetitionPaceGate.load(tournament.id)
                                guard gate.permitsOwnReady else {
                                    throw NSError(domain: "ATHLTH.CompetitionReady", code: 409,
                                        userInfo: [NSLocalizedDescriptionKey: gate.detail])
                                }
                            }
                            try await cloud.ready(
                                tournamentID: tournament.id,
                                value: goingReady
                            )
                            await onChange()
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: myEntry?.isReady == true
                              ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                        VStack(alignment: .leading,spacing: 4) {
                            Text(myEntry?.isReady == true ? ATHLTHLocalization.choose(english: "You are ready", norwegian: "Du er klar") : ATHLTHLocalization.choose(english: "I'm ready", norwegian: "Jeg er klar"))
                                .font(.headline)
                            Text(!finalized
                                 ? ATHLTHLocalization.choose(english: "The exercises must be decided first", norwegian: "Øvelsene må bestemmes først")
                                 : !hasAcceptedRules
                                 ? ATHLTHLocalization.choose(english: "Approve the rules in the Rules tab first", norwegian: "Godkjenn reglene under fanen Regler først")
                                 : ATHLTHLocalization.choose(english: "Everyone must confirm before the competition starts", norwegian: "Alle må bekrefte før konkurransen starter"))
                                .font(.caption)
                                .opacity(0.8)
                        }
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(ATHLTHArenaV3Style.ink,
                                in: RoundedRectangle(cornerRadius: 19))
                }
                .buttonStyle(.plain)
                .disabled((myEntry?.isReady != true && !paceGate.permitsOwnReady) || !finalized || !hasAcceptedRules || busy)
                .opacity(finalized && hasAcceptedRules ? 1 : 0.55)
            }

            VStack(spacing: 0) {
                ForEach(Array((showAllAthletes
                     ? entries : Array(entries.prefix(12))).enumerated()),
                    id: \.element.userID) { index, person in
                    HStack(spacing: 11) {
                        if person.userID == userID {
                            let own = session.profile
                            SocialAvatar(profile: SocialProfileCard(userID: own.userID, username: own.username,
                                displayName: own.displayName, bio: own.bio, avatarURL: own.avatarURL?.absoluteString,
                                profileVisibility: nil, createdAt: nil, updatedAt: nil), size: 36)
                        } else if let profile = social.profile(for: person.userID) {
                            SocialAvatar(profile: profile, size: 36)
                        } else {
                            Text(String(name(person.userID).prefix(1)).uppercased())
                                .font(.caption.weight(.medium))
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                                .frame(width: 36,height: 36)
                                .background(ATHLTHArenaV3Style.cream,in: Circle())
                        }
                        VStack(alignment: .leading,spacing: 3) {
                            HStack(spacing: 6) {
                                Text(name(person.userID))
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                if person.userID == tournament.ownerID {
                                    Text("Arrangør")
                                        .font(.system(size: 10,weight: .semibold)).minimumScaleFactor(0.8)
                                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                                }
                            }
                            Text(participantStatus(person))
                                .font(.caption2)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        Spacer(minLength: 4)
                        if person.isReady {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                        } else {
                            Image(systemName: "circle.dotted")
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        if !tournament.isDuel && isOwner && person.userID != userID &&
                           person.removedAt == nil &&
                           (tournament.status == "inviting" ||
                            tournament.status == "active") {
                            Menu {
                                Button("Erstatt deltaker",systemImage: "person.crop.circle.badge.plus") {
                                    replacementSelection = .init(
                                        id: person.userID,name: name(person.userID))
                                }
                                Button("Gi walkover",systemImage: "flag.fill",role: .destructive) {
                                    pendingForfeit = .init(
                                        id: person.userID,name: name(person.userID))
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .frame(width: 28,height: 28)
                                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            }
                        }
                    }
                    .padding(.vertical,10)
                    if index < min(entries.count, showAllAthletes ? entries.count : 12)-1 {
                        Divider().opacity(0.55)
                    }
                }
                if entries.count > 12 {
                    Button(showAllAthletes ? ATHLTHLocalization.choose(english: "Show less", norwegian: "Vis færre") : ATHLTHLocalization.choose(english: "Show all \(entries.count)", norwegian: "Vis alle \(entries.count)")) {
                        showAllAthletes.toggle()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .frame(maxWidth: .infinity)
                    .padding(10)
                }
            }
            .padding(.horizontal,15)
            .background(ATHLTHArenaV3Style.panel())

            if tournament.status == "inviting" {
                Text(accepted.isEmpty ? ATHLTHLocalization.choose(english: "Waiting for the participants to accept the invitation.", norwegian: "Venter på at deltakerne godtar invitasjonen.") :
                     neededReady == 0 ? ATHLTHLocalization.choose(english: "All accepted participants have tapped Ready.", norwegian: "Alle godtatte deltakere har trykket klar.")
                     : ATHLTHLocalization.choose(english: "\(neededReady) participants still need to tap Ready.", norwegian: "\(neededReady) deltakere mangler å trykke klar."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }

            additionalInviteContent
            replacementRequestsContent

            if isOwner {
                Label(tournament.approvePlayerChanges
                      ? ATHLTHLocalization.choose(english: "Player changes require consent from all remaining players.", norwegian: "Spillerbytter krever samtykke fra alle gjenværende spillere.")
                      : ATHLTHLocalization.choose(english: "Player changes require the new participant to accept.", norwegian: "Spillerbytter krever at ny deltaker takker ja."),
                      systemImage: "checkmark.shield")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
        }
    }

    private var exercisesContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Øvelser")
                    .font(.system(size: 23,weight: .regular,design: .serif))
                Spacer()
                Text(tournament.exerciseMode.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            .foregroundStyle(ATHLTHArenaV3Style.ink)

            if tournament.exerciseMode == .vote {
                VStack(alignment: .leading,spacing: 5) {
                    if let close = tournament.proposalsCloseAt,
                       Date() < close {
                        Label(ATHLTHLocalization.choose(english: "Suggestions until ", norwegian: "Forslag til ") +
                              close.formatted(date: .abbreviated,time: .shortened),
                              systemImage: "pencil.line")
                    } else if let close = tournament.votesCloseAt, !finalized {
                        Label(ATHLTHLocalization.choose(english: "Vote by ", norwegian: "Stem innen ") +
                              close.formatted(date: .abbreviated,time: .shortened),
                              systemImage: "checkmark.seal")
                    } else {
                        Label("Avstemningen er avsluttet",systemImage: "checkmark.seal")
                    }
                    Text(ATHLTHLocalization.choose(english: "You get up to \(tournament.exerciseCount) votes, one per exercise. Voting is optional. Ties are settled by a saved random draw.", norwegian: "Du får inntil \(tournament.exerciseCount) stemmer, én på hver øvelse. Det er frivillig å stemme. Ved likt antall avgjør lagret loddtrekning."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                .font(.subheadline.weight(.medium))
                .padding(15)
                .background(ATHLTHArenaV3Style.panel())
            }

            if canSuggest {
                VStack(alignment: .leading,spacing: 9) {
                    Text("Foreslå fra øvelsesbiblioteket")
                        .font(.subheadline.weight(.medium))
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        TextField("Søk etter en øvelse",text: $exerciseQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .padding(12)
                    .background(ATHLTHArenaV3Style.cream,
                                in: RoundedRectangle(cornerRadius: 12))
                    ForEach(exerciseResults) { exercise in
                        Button {
                            Task {
                                await perform {
                                    if exercise.isActivityTemplate {
                                        try await cloud.suggestTemplate(
                                            tournamentID: tournament.id,
                                            templateID: exercise.id
                                        )
                                    } else {
                                        try await cloud.suggest(
                                            tournamentID: tournament.id,
                                            exerciseID: exercise.id
                                        )
                                    }
                                    exerciseQuery = ""
                                }
                            }
                        } label: {
                            HStack {
                                Text(exercise.name)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "plus.circle")
                            }
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHArenaV3Style.ink)
                            .padding(.vertical,7)
                        }
                        .disabled(busy || candidates.contains {
                            $0.lookupID == exercise.id
                        })
                    }
                }
                .padding(15)
                .background(ATHLTHArenaV3Style.panel())
            }

            if !changedExerciseIDs.isEmpty || removedExerciseCount > 0 {
                Label("Endret siden sist gjennomgåtte oppsett", systemImage: "asterisk")
                    .font(.caption).foregroundStyle(.red)
                if removedExerciseCount > 0 {
                    Text(ATHLTHLocalization.choose(english: "\(removedExerciseCount) exercises removed", norwegian: "\(removedExerciseCount) øvelser fjernet")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if candidates.isEmpty {
                Text(tournament.rulesConfirmedAt == nil
                 ? ATHLTHLocalization.choose(english: "Approve the rule set before you can choose exercises.", norwegian: "Godkjenn regelsettet før dere kan velge øvelser.")
                 : ATHLTHLocalization.choose(english: "No exercises suggested yet.", norwegian: "Ingen øvelser foreslått ennå."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .frame(maxWidth: .infinity,minHeight: 100)
                    .background(ATHLTHArenaV3Style.panel())
            } else {
                VStack(spacing: 0) {
                    ForEach(candidates.sorted(by: candidateOrder)) { candidate in
                        let totalVotes = votes.filter {
                            $0.candidateID == candidate.id
                        }.count
                        HStack(spacing: 11) {
                            Image(systemName: candidate.selectedPosition != nil
                                  ? "checkmark.seal.fill" : "figure.strengthtraining.traditional")
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                                .frame(width: 29)
                            VStack(alignment: .leading,spacing: 4) {
                                HStack(spacing: 4) {
                                    Text(exerciseNames[candidate.lookupID] ?? ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse"))
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                                    if changedExerciseIDs.contains(candidate.id) {
                                        Image(systemName: "asterisk").font(.caption2.weight(.bold))
                                            .foregroundStyle(.red).accessibilityLabel("Endret")
                                    }
                                }
                                Text(candidate.selectedPosition.map {
                                    ATHLTHLocalization.choose(english: "Exercise \($0) · selected", norwegian: "Øvelse \($0) · valgt")
                                } ?? (tournament.exerciseMode == .vote
                                       ? ATHLTHLocalization.choose(english: "\(totalVotes) votes", norwegian: "\(totalVotes) stemmer")
                                       : ATHLTHLocalization.choose(english: "Suggested by ", norwegian: "Foreslått av ") + name(candidate.suggestedBy)))
                                    .italic(changedExerciseIDs.contains(candidate.id))
                                    .font(.caption2)
                                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            }
                            Spacer()
                            if ballotOpen && isAccepted {
                                Button {
                                    Task {
                                        await perform {
                                            try await cloud.vote(
                                                candidateID: candidate.id,
                                                selected: !myVotes.contains(candidate.id)
                                            )
                                        }
                                    }
                                } label: {
                                    Image(systemName: myVotes.contains(candidate.id)
                                          ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                                }
                                .disabled(busy || (!myVotes.contains(candidate.id)
                                                 && myVotes.count>=tournament.exerciseCount))
                                .accessibilityLabel(myVotes.contains(candidate.id)
                                                    ? ATHLTHLocalization.choose(english: "Remove vote", norwegian: "Fjern stemme") : ATHLTHLocalization.choose(english: "Vote for the exercise", norwegian: "Stem på øvelsen"))
                            }
                        }
                        .padding(.vertical,12)
                        Divider().opacity(0.45)
                    }
                }
                .padding(.horizontal,15)
                .background(ATHLTHArenaV3Style.panel())
            }
            if ballotOpen {
                Text(ATHLTHLocalization.choose(english: "\(myVotes.count) of \(tournament.exerciseCount) votes used", norwegian: "\(myVotes.count) av \(tournament.exerciseCount) stemmer brukt"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }

            if isOwner && tournament.exerciseMode == .vote &&
               tournament.status == "inviting" && !finalized &&
               Date() >= (tournament.votesCloseAt ?? .distantFuture) &&
               candidates.count < tournament.exerciseCount {
                VStack(alignment: .leading, spacing: 9) {
                    Label("For få øvelsesforslag til å fullføre avstemningen.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Åpne forslag og avstemning på nytt") {
                        Task {
                            await perform {
                                try await cloud.extendBallot(
                                    tournamentID: tournament.id
                                )
                                await onChange()
                            }
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    Text("Forslagsfristen forlenges med 24 timer og stemmefristen med 48 timer. Gamle stemmer nullstilles for å gi alle kandidatene lik sjanse.")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                .padding(15)
                .background(ATHLTHArenaV3Style.panel())
            }

            if isOwner && tournament.status == "inviting" && !finalized {
                Button {
                    Task {
                        await perform {
                            try await cloud.finalize(tournamentID: tournament.id)
                            await onChange()
                        }
                    }
                } label: {
                    Label("Fastsett øvelsene",systemImage: "checkmark.seal")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity,minHeight: 48)
                        .background(ATHLTHArenaV3Style.ink,in: Capsule())
                }
                .disabled(busy ||
                          (tournament.exerciseMode == .open
                           ? candidates.isEmpty
                           : candidates.count<tournament.exerciseCount) ||
                          (tournament.exerciseMode == .vote &&
                            Date() < (tournament.votesCloseAt ?? .distantFuture)))
                .opacity(tournament.exerciseMode == .open
                         ? (candidates.isEmpty ? 0.5 : 1)
                         : (candidates.count>=tournament.exerciseCount ? 1 : 0.5))
            }
            if finalized {
                Label("Øvelsene er låst for denne turneringen.",
                      systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
        }
    }

    private var chatContent: some View {
        VStack(alignment: .leading,spacing: 13) {
            HStack {
                Text("Lobbychat")
                    .font(.system(size: 23,weight: .regular,design: .serif))
                Spacer()
                Button { Task { await reload() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .tint(ATHLTHArenaV3Style.gold)
            }
            Text("Meldinger er synlige for inviterte deltakere. Kun godtatte deltakere kan skrive.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)

            LazyVStack(alignment: .leading,spacing: 12) {
                if messages.isEmpty {
                    Text("Ingen meldinger ennå. Si hei til deltakerne!")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .frame(maxWidth: .infinity,minHeight: 90)
                }
                ForEach(messages) { message in
                    HStack {
                        if message.authorID == userID { Spacer(minLength: 44) }
                        VStack(alignment: .leading,spacing: 5) {
                            HStack {
                                Text(message.authorID.map { name($0) } ?? "ATHLTH")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                                Spacer(minLength: 6)
                                Text(message.createdAt.formatted(
                                    date: .omitted,time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            }
                            if message.kind == "system" {
                                Label("Konkurranseoppdatering",
                                      systemImage: "trophy")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                            }
                            if message.kind == "announcement" {
                                Label("Beskjed fra arrangøren",
                                      systemImage: "megaphone")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                            }
                            Text(message.content)
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHArenaV3Style.ink)
                                .fixedSize(horizontal: false,vertical: true)
                        }
                        .padding(12)
                        .background(message.authorID == userID
                            ? ATHLTHArenaV3Style.cream
                            : Color.white,
                            in: RoundedRectangle(cornerRadius: 14))
                        if message.authorID != userID { Spacer(minLength: 44) }
                    }
                }
            }
            .padding(.vertical,5)

            if isAccepted && (tournament.status == "inviting" ||
                              tournament.status == "active") {
                if isOwner {
                    Toggle("Beskjed fra arrangøren",isOn: $announcing)
                        .font(.caption)
                        .tint(ATHLTHArenaV3Style.gold)
                }
                HStack(alignment: .bottom,spacing: 9) {
                    TextField("Skriv en melding…",text: $chatText,axis: .vertical)
                        .lineLimit(1...4)
                        .font(.subheadline)
                        .padding(12)
                        .background(ATHLTHArenaV3Style.panel())
                    Button {
                        let message = chatText
                        Task {
                            await perform {
                                try await cloud.sendMessage(
                                    tournamentID: tournament.id,
                                    text: message,
                                    announcement: isOwner && announcing
                                )
                                chatText = ""
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 41,height: 41)
                            .background(ATHLTHArenaV3Style.ink,in: Circle())
                    }
                    .disabled(busy || chatText.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty ||
                        chatText.count>1000)
                }
            }
        }
    }

    private var replacementRequestsContent: some View {
        VStack(alignment: .leading,spacing: 10) {
            ForEach(replacements.filter {
                $0.status == "pending" &&
                ($0.newPlayerID == userID || isAccepted || isOwner)
            }) { request in
                VStack(alignment: .leading,spacing: 10) {
                    Label("Foreslått spillerbytte",systemImage: "person.crop.circle.badge.checkmark")
                        .font(.subheadline.weight(.semibold))
                    Text(name(request.oldPlayerID) + " → " +
                         name(request.newPlayerID))
                        .font(.subheadline)
                    if request.newPlayerID == userID &&
                       !request.newPlayerAccepted {
                        HStack {
                            Button("Godta plassen") {
                                Task {
                                    await perform {
                                        try await cloud.respondReplacement(
                                            requestID: request.id,accept: true)
                                        await onChange()
                                    }
                                }
                            }
                            Button("Avslå") {
                                Task {
                                    await perform {
                                        try await cloud.respondReplacement(
                                            requestID: request.id,accept: false)
                                        await onChange()
                                    }
                                }
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .tint(ATHLTHArenaV3Style.gold)
                    } else if request.requiresApproval && isAccepted &&
                              request.oldPlayerID != userID &&
                              !replacementVotes.contains(where: {
                                  $0.requestID == request.id && $0.voterID == userID
                              }) {
                        Text("Alle gjenværende deltakere må godkjenne.")
                            .font(.caption)
                        HStack(spacing: 18) {
                            Button("Godkjenn") {
                                Task {
                                    await perform {
                                        try await cloud.voteReplacement(
                                            requestID: request.id,approve: true)
                                        await onChange()
                                    }
                                }
                            }
                            Button("Avvis") {
                                Task {
                                    await perform {
                                        try await cloud.voteReplacement(
                                            requestID: request.id,approve: false)
                                        await onChange()
                                    }
                                }
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .tint(ATHLTHArenaV3Style.gold)
                    } else {
                        Text(request.newPlayerAccepted
                             ? ATHLTHLocalization.choose(english: "Waiting for approval from the other players", norwegian: "Venter på godkjenning fra øvrige spillere")
                             : ATHLTHLocalization.choose(english: "Waiting for a reply from the new player", norwegian: "Venter på svar fra den nye spilleren"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                }
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .padding(15)
                .background(ATHLTHArenaV3Style.panel())
            }
        }
    }

    private var mayInviteMore: Bool {
        !tournament.isDuel && tournament.status == "inviting" &&
        (isOwner || (tournament.invitationPermission == "participants" && isAccepted))
    }

    private var mayApproveInvite: Bool {
        !tournament.isDuel && tournament.status == "inviting" &&
        (isOwner && tournament.joinApproval == "admin" ||
         isAccepted && tournament.joinApproval == "participants")
    }

    @ViewBuilder
    private var additionalInviteContent: some View {
        if mayInviteMore {
            VStack(alignment: .leading, spacing: 11) {
                Text("Inviter flere")
                    .font(.headline)
                Text(tournament.invitationPermission == "admin"
                    ? ATHLTHLocalization.choose(english: "The organizer invites new participants.", norwegian: "Arrangøren inviterer nye deltakere.")
                    : ATHLTHLocalization.choose(english: "All approved participants can suggest new participants.", norwegian: "Alle godkjente deltakere kan foreslå nye deltakere."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                let choices = social.mutualFollows.filter { person in
                    !entries.contains(where: { $0.userID == person.userID }) &&
                    !inviteRequests.contains(where: {
                        $0.nomineeID == person.userID && $0.state == "pending"
                    })
                }
                if choices.isEmpty {
                    Text("Ingen nye gjensidige venner å invitere.")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                ForEach(choices.prefix(20), id: \.userID) { person in
                    Button {
                        Task {
                            await perform {
                                try await cloud.proposeInvite(
                                    tournamentID: tournament.id,
                                    nomineeID: person.userID
                                )
                                await onChange()
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "person.crop.circle.badge.plus")
                            Text(person.resolvedName)
                            Spacer()
                            Image(systemName: "plus.circle")
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        .padding(10)
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
            }
            .padding(15)
            .background(ATHLTHArenaV3Style.panel())
        }
        let pending = inviteRequests.filter { $0.state == "pending" }
        if !pending.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Venter på godkjenning")
                    .font(.headline)
                Text(tournament.joinApproval == "participants"
                    ? ATHLTHLocalization.choose(english: "All approved participants must agree.", norwegian: "Alle godkjente deltakere må si ja.")
                    : ATHLTHLocalization.choose(english: "The organizer approves new invitations.", norwegian: "Arrangøren godkjenner nye invitasjoner."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                ForEach(pending) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        let friend = social.mutualFollows.first {
                            $0.userID == item.nomineeID
                        }
                        Text(friend?.resolvedName ?? ATHLTHLocalization.choose(english: "New participant", norwegian: "Ny deltaker"))
                            .font(.subheadline.weight(.semibold))
                        if mayApproveInvite {
                            HStack {
                                Button("Godkjenn") {
                                    Task {
                                        await perform {
                                            try await cloud.reviewInvite(
                                                requestID: item.id, approved: true
                                            )
                                            await onChange()
                                        }
                                    }
                                }
                                Button("Avslå") {
                                    Task {
                                        await perform {
                                            try await cloud.reviewInvite(
                                                requestID: item.id, approved: false
                                            )
                                            await onChange()
                                        }
                                    }
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .tint(ATHLTHArenaV3Style.gold)
                            .disabled(busy)
                        } else {
                            Text("Avventer beslutning")
                                .font(.caption)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                    }
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(15)
            .background(ATHLTHArenaV3Style.panel())
        }
    }

    private func name(_ id: UUID) -> String {
        if id == userID { return session.profile.username }
        return names[id] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver")
    }

    private func participantStatus(_ entry: ATHLTHTournamentRemoteEntry) -> String {
        if entry.removedAt != nil { return ATHLTHLocalization.choose(english: "Removed", norwegian: "Tatt ut") }
        if entry.response == "invited" { return ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert") }
        if entry.response == "declined" { return ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått") }
        if tournament.exerciseSelectionFinalizedAt != nil &&
           entry.agreedRuleVersion != tournament.ruleVersion {
            return ATHLTHLocalization.choose(english: "Must approve the rules", norwegian: "Må godkjenne reglene")
        }
        return entry.isReady ? ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar") : ATHLTHLocalization.choose(english: "Not ready", norwegian: "Ikke klar")
    }

    private func candidateOrder(_ a: ATHLTHTournamentExerciseCandidateRemote,
                                _ b: ATHLTHTournamentExerciseCandidateRemote) -> Bool {
        if let ai=a.selectedPosition,let bi=b.selectedPosition { return ai<bi }
        if a.selectedPosition != nil { return true }
        if b.selectedPosition != nil { return false }
        return a.createdAt<b.createdAt
    }

    @MainActor
    private func perform(_ operation: @escaping @MainActor () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        errorMessage = nil
        do {
            try await operation()
            await reload()
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    @MainActor
    private func reload(includeMessages: Bool = true) async {
        guard !reloading else { return }
        let accountID = userID
        reloading = true
        loading = !hasLoaded
        defer { loading = false; reloading = false }
        do {
            async let allCandidates = cloud.candidates(tournamentID: tournament.id)
            async let allVotes = cloud.exerciseVotes(tournamentID: tournament.id)
            let fetchMessages = includeMessages || !hasLoaded
            let previousMessages = messages
            async let allMessages: [ATHLTHTournamentLobbyMessageRemote] = fetchMessages
                ? cloud.messages(tournamentID: tournament.id) : previousMessages
            async let allChanges = cloud.playerChanges(tournamentID: tournament.id)
            async let allInvites = cloud.inviteRequests(tournamentID: tournament.id)
            let candidateRows = try await allCandidates
            let voteRows = try await allVotes
            let messageRows = try await allMessages
            let changes = try await allChanges
            let extraInvites = try await allInvites
            async let names = cloud.candidateNames(candidateRows)
            async let approvals = cloud.changeVotes(
                requestIDs: changes.map(\.id)
            )
            let resolvedNames = try await names
            let resolvedApprovals = try await approvals
            try Task.checkCancellation()
            guard session.signedIn, session.profile.userID == accountID else { return }
            inviteRequests = extraInvites
            candidates = candidateRows
            votes = voteRows
            if fetchMessages { messages = messageRows; markChatRead() }
            replacements = changes
            exerciseNames = resolvedNames
            replacementVotes = resolvedApprovals
            hasLoaded = true
            errorMessage = nil
        } catch {
            if !Task.isCancelled && !(error is CancellationError) {
                errorMessage = ATHLTHLocalization.choose(english: "Could not refresh the lobby: ", norwegian: "Kunne ikke oppdatere lobbyen: ") + error.localizedDescription
            }
        }
    }
}

/// Intentionally a small sheet rather than a second full-screen wizard.
private struct ATHLTHTournamentReplacementPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    let personToReplace: String
    let onSelect: @MainActor (UUID) async -> Void
    @State private var query = ""
    @State private var found: [SocialProfileCard] = []
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading,spacing: 15) {
                Text(ATHLTHLocalization.choose(english: "Replace \(personToReplace)", norwegian: "Erstatt \(personToReplace)"))
                    .font(.system(size: 24,design: .serif))
                Text("Ny deltaker må takke ja. Dersom det kreves enstemmighet, må også alle gjenværende deltakere godkjenne.")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                TextField("Søk etter brukernavn",text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(15)
                    .background(ATHLTHArenaV3Style.panel())
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(found,id: \.userID) { person in
                            Button {
                                Task {
                                    await onSelect(person.userID)
                                    dismiss()
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "person.crop.circle")
                                    Text(person.username ?? person.resolvedName)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "plus.circle")
                                }
                                .padding(14)
                                .foregroundStyle(ATHLTHArenaV3Style.ink)
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(18)
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(english: "Player change", norwegian: "Spillerbytte"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Lukk") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium,.large])
        .task(id: query) {
            guard query.count >= 2 else { found=[]; return }
            let values=await social.searchQuickTrainPartners(query)
            if !Task.isCancelled { found=values }
        }
    }
}
