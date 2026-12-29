import Supabase
import SwiftUI

private struct ATHLTHClubMatchResponseParams: Encodable {
    let p_match: UUID
    let p_decision: String
}

/// All matches between the viewer's clubs and others: what needs an answer
/// first, then what is happening, and older ones as single lines.
struct ATHLTHClubMatchHubView: View {
    let initialClubID: UUID?

    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @State private var proposals: [ATHLTHClubMatchProposal] = []
    @State private var challenge: Challenge?
    /// Just accepted, so the coach is the next thing to choose.
    @State private var coachFor: ATHLTHClubMatchProposal?
    @State private var openPast: Set<UUID> = []
    @State private var openRules: Set<UUID> = []
    @State private var reasons: [UUID: String] = [:]
    @State private var loading = false
    @State private var saving = false
    @State private var error: String?

    private struct Challenge: Identifiable {
        let id = UUID()
        var source: UUID?
        var opponent: UUID?
    }

    /// One match: a single exercise, or several under one name.
    private struct Match: Identifiable {
        let rounds: [ATHLTHClubMatchProposal]
        let current: ATHLTHClubMatchProposal
        let stage: ATHLTHClubMatchStage
        var id: UUID { current.seriesID ?? current.id }
        var first: ATHLTHClubMatchProposal { rounds.first ?? current }
        var isSeries: Bool { current.seriesID != nil }
        var title: String { current.seriesTitle ?? current.title }
        /// A long match can lose rounds on the way here. Never approve blind.
        var isWhole: Bool { !isSeries || rounds.count == first.roundCount }
    }

    private var manageable: [CommunityGroupRecord] {
        guard session.signedIn else { return [] }
        return groups.groups.filter {
            $0.visibility == "public" && groups.canManage($0) && (initialClubID == nil || $0.id == initialClubID)
        }
    }

    private func manages(_ clubID: UUID) -> Bool { manageable.contains { $0.id == clubID } }

    /// Whoever may start a match for the club may also take it back.
    private func canWithdraw(_ clubID: UUID) -> Bool {
        groups.groups.contains { $0.id == clubID && groups.canStartCompetition($0) }
    }

    private var allMatches: [Match] {
        var seen = Set<UUID>()
        return proposals.compactMap { item in
            let rounds = item.seriesID.map { id in
                proposals.filter { $0.seriesID == id }.sorted { ($0.roundNumber ?? 0) < ($1.roundNumber ?? 0) }
            } ?? [item]
            guard seen.insert(item.seriesID ?? item.id).inserted else { return nil }
            let canAnswer = manages(item.opponentClubID)
            // A match with several exercises is where its next one is.
            let current = rounds.first { $0.stage(canAnswer: canAnswer).group != .past } ?? rounds.last ?? item
            return Match(rounds: rounds, current: current, stage: current.stage(canAnswer: canAnswer))
        }
    }

    private func matches(in group: ATHLTHClubMatchStage.Group) -> [Match] {
        let found = allMatches.filter { $0.stage.group == group }
        return group == .past ? found : found.sorted { $0.current.startsAt < $1.current.startsAt }
    }

    private func sectionTitle(_ group: ATHLTHClubMatchStage.Group) -> String {
        switch group {
        case .answer: return tr("Needs your answer", "Trenger svar fra dere")
        case .active: return tr("Agreed matches", "Avtalte oppgjør")
        case .waiting: return tr("Waiting for an answer", "Utfordringer som venter")
        case .past: return tr("Earlier", "Tidligere")
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                hero
                if loading && proposals.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Button(tr("Retry", "Prøv igjen")) { Task { await reload() } }
                } else if !loading && proposals.isEmpty {
                    ContentUnavailableView(tr("No club matches yet", "Ingen klubboppgjør ennå"),
                        systemImage: "shield",
                        description: Text(tr("Challenges you send and receive appear here.",
                                             "Utfordringer dere sender og får, vises her.")))
                }
                ForEach(ATHLTHClubMatchStage.Group.allCases, id: \.rawValue) { group in
                    let found = matches(in: group)
                    if !found.isEmpty {
                        Text(sectionTitle(group))
                            .font(.system(.title3, design: .serif).weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .padding(.top, 6)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(found) { match in
                            if group == .past { AnyView(pastRow(match)) } else { AnyView(card(match)) }
                        }
                    }
                }
                statistics
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(tr("Club vs club", "Klubb mot klubb"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: session.profile.userID) { await reload() }
        .onChange(of: session.profile.userID) { _, _ in
            proposals = []; challenge = nil; error = nil; reasons = [:]
        }
        .refreshable { await reload() }
        .sheet(item: $coachFor) { item in
            ATHLTHClubCoachPicker(
                clubID: item.opponentClubID, title: tr("Coach for the match", "Trener for oppgjøret"),
                note: ATHLTHClubMatchText.coachNote, selected: nil
            ) { user in
                coachFor = nil
                if let user { Task { await setCoach(user, for: item) } }
            }
        }
        .fullScreenCover(item: $challenge) { item in
            ATHLTHClubChallengeView(initialClubID: item.source, opponentID: item.opponent) {
                Task { await reload() }
            }
        }
    }

    private var hero: some View {
        ATHLTHClubHero(
            kicker: "ATHLTH Arena",
            title: tr("Club vs club", "Klubb mot klubb"),
            subtitle: tr("Challenge another club. When both have said yes, members can sign up.",
                         "Utfordre en annen klubb. Når begge har sagt ja, kan medlemmene melde seg på.")
        ) {
            if !manageable.isEmpty {
                Button { challenge = Challenge(source: initialClubID ?? manageable.first?.id) } label: {
                    ATHLTHClubCapsuleLabel(title: tr("Challenge a club", "Utfordre en klubb"),
                                           symbol: "plus", style: .onDark)
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
                .accessibilityIdentifier("athlth-club-challenge-start")
            }
        }
    }

    @ViewBuilder
    private var statistics: some View {
        NavigationLink {
            ATHLTHClubSeasonOverview(initialClubID: initialClubID)
        } label: {
            ATHLTHClubLinkRow(symbol: "chart.bar.xaxis",
                              title: tr("Club statistics", "Klubbstatistikk"),
                              subtitle: tr("History and season overview", "Historikk og sesongoversikt"))
        }.buttonStyle(.plain)
        NavigationLink {
            ATHLTHClubPlayerStatisticsView(initialClubID: initialClubID)
        } label: {
            ATHLTHClubLinkRow(symbol: "person.3.sequence.fill",
                              title: tr("Player statistics", "Spillerstatistikk"),
                              subtitle: tr("Matches, no-shows, captaincies and bonus",
                                           "Deltakelse, stryk, kapteinsroller og bonus"))
        }.buttonStyle(.plain)
    }

    private func side(_ id: UUID, _ name: String) -> ATHLTHClubVersusRow.Side {
        let club = (groups.groups + groups.searchResults).first { $0.id == id }
        return .init(name: name, imageURL: club?.imageURL, themeKey: club?.themeKey, readyCount: nil)
    }

    /// What the clubs meet in: «Løp 5 km», «Knebøy» or «3 øvelser».
    private func subject(_ match: Match) -> String {
        if match.isSeries {
            let count = match.first.roundCount ?? match.rounds.count
            return tr("\(count) exercises", "\(count) øvelser")
        }
        return subject(match.current)
    }

    private func subject(_ item: ATHLTHClubMatchProposal) -> String {
        if let template = item.arenaTemplateTitle { return template }
        if let entry = item.exerciseID.flatMap({ exerciseLibrary.entry(withID: $0) }) {
            return exerciseLibrary.localizedExerciseName(entry)
        }
        switch item.metric {
        case "time": return tr("On time", "På tid")
        case "distance": return tr("On distance", "På distanse")
        case "weight": return tr("On weight", "På vekt")
        default: return tr("Most repetitions", "Flest repetisjoner")
        }
    }

    // MARK: Matches going on

    private func card(_ match: Match) -> some View {
        let item = match.current
        return VStack(spacing: 0) {
            ATHLTHClubFixtureCover(
                kicker: subject(match), status: match.stage.title,
                left: side(item.challengerClubID, item.challengerName),
                right: side(item.opponentClubID, item.opponentName),
                title: match.title
            )
            VStack(alignment: .leading, spacing: 14) {
                Text(item.explanation(match.stage))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .top, spacing: 8) {
                    column(tr("Period", "Periode"), ATHLTHClubMatchText.period(item))
                    column(tr("Teams", "Lag"), tr("\(item.teamSize) v \(item.teamSize)", "\(item.teamSize) mot \(item.teamSize)"))
                    column(tr("Counts", "Teller"), counts(item.aggregation))
                }
                answers(match)
                links(match)
                rulesToggle(match)
            }
            .padding(16)
        }
        .athlthPlanCard(radius: 24)
    }

    private func column(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func counts(_ aggregation: String) -> String {
        switch aggregation {
        case "points": return tr("One on one", "Én mot én")
        case "total": return tr("Team total", "Laget samlet")
        case "best": return tr("Best result", "Beste resultat")
        default: return tr("Average", "Snittet")
        }
    }

    @ViewBuilder
    private func answers(_ match: Match) -> some View {
        let item = match.first
        if item.status == "pending" {
            if !match.isWhole {
                Text(tr("Not every exercise has loaded. Refresh before you approve.",
                        "Ikke alle øvelsene er lastet inn. Oppdater før du godkjenner."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            VStack(spacing: 4) {
                if match.stage == .awaitingYou {
                    Button { Task { await respond(item, decision: "accepted") } } label: {
                        ATHLTHClubCapsuleLabel(title: tr("Accept the challenge", "Ta utfordringen"), symbol: "checkmark")
                    }
                    .buttonStyle(.plain)
                    .disabled(!match.isWhole)
                    .opacity(match.isWhole ? 1 : 0.45)
                }
                if manages(item.opponentClubID) {
                    Button(tr("Decline", "Avslå"), role: .destructive) {
                        Task { await respond(item, decision: "declined") }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                if canWithdraw(item.challengerClubID) {
                    Button(tr("Withdraw the challenge", "Trekk utfordringen"), role: .destructive) {
                        Task { await respond(item, decision: "cancelled") }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .disabled(saving)
        }
    }

    @ViewBuilder
    private func links(_ match: Match) -> some View {
        if match.first.status == "accepted" {
            if let seriesID = match.current.seriesID {
                NavigationLink {
                    ATHLTHClubSeriesOverview(seriesID: seriesID, rounds: match.rounds)
                } label: {
                    ATHLTHClubCapsuleLabel(title: tr("Overall score", "Sammenlagt"), symbol: "trophy")
                }.buttonStyle(.plain)
                ForEach(match.rounds) { round in roundBlock(round) }
            } else {
                roundLinks(match.current, stage: match.stage)
            }
        }
    }

    /// The one thing to do now is the filled button.
    @ViewBuilder
    private func roundLinks(_ item: ATHLTHClubMatchProposal, stage: ATHLTHClubMatchStage) -> some View {
        let showsResults = stage == .live || stage == .finished
        if showsResults {
            NavigationLink { ATHLTHClubSpectatorView(proposal: item) } label: {
                ATHLTHClubCapsuleLabel(title: stage == .live ? tr("Follow live", "Følg direkte") : tr("See the result", "Se resultatet"),
                                       symbol: stage == .live ? "dot.radiowaves.left.and.right" : "trophy")
            }.buttonStyle(.plain)
        }
        NavigationLink { ATHLTHClubMatchLobbyView(proposal: item) } label: {
            ATHLTHClubCapsuleLabel(title: stage == .signUp ? tr("Sign up and see the teams", "Meld deg på og se lagene")
                                                           : tr("See the teams", "Se lagene"),
                                   symbol: "person.3.fill", style: showsResults || stage == .calledOff ? .soft : .filled)
        }.buttonStyle(.plain)
    }

    private func roundBlock(_ round: ATHLTHClubMatchProposal) -> some View {
        let stage = round.stage(canAnswer: false)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                ATHLTHClubKicker(text: tr("Exercise \(round.roundNumber ?? 1)", "Øvelse \(round.roundNumber ?? 1)"))
                Spacer(minLength: 6)
                Text(stage.title).font(.caption.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Text(round.title)
                .font(.system(.headline, design: .serif))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(subject(round) + " · " + ATHLTHClubMatchText.period(round))
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            roundLinks(round, stage: stage)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(ATHLTHPlanDesign.ink.opacity(0.035), in: .rect(cornerRadius: 18))
    }

    // MARK: Rules

    private func rulesToggle(_ match: Match) -> some View {
        let isOpen = openRules.contains(match.id)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isOpen { openRules.remove(match.id) } else { openRules.insert(match.id) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(tr("Rules and deadlines", "Regler og frister"))
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? tr("Open", "Åpen") : tr("Closed", "Lukket"))
            if isOpen {
                ForEach(match.rounds) { round in
                    if match.isSeries {
                        Text(round.title).font(.system(.headline, design: .serif)).foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    facts(round)
                }
            }
        }
    }

    private func facts(_ item: ATHLTHClubMatchProposal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                ATHLTHClubFactRow(title: tr("Exercise", "Øvelse"), value: item.measurementDetail ?? subject(item))
                Divider()
                ATHLTHClubFactRow(title: tr("Scoring", "Poeng"),
                                  value: ATHLTHClubScoringRule.label(item.aggregation, metric: item.metric))
                if item.registrationDeadline != nil {
                    Divider()
                    ATHLTHClubFactRow(title: tr("Sign-up closes", "Påmeldingen stenger"), value: moment(item.registrationCloses))
                    Divider()
                    ATHLTHClubFactRow(title: tr("Teams ready", "Lagene er klare"), value: moment(item.lineupCloses))
                    Divider()
                    ATHLTHClubFactRow(title: tr("Picks the team", "Velger laget"),
                                      value: item.selectionMode == "automatic" ? tr("Automatic", "Automatisk") : tr("The coach", "Treneren"))
                    Divider()
                    ATHLTHClubFactRow(title: tr("If a team is short", "Hvis et lag ikke blir fullt"),
                                      value: ATHLTHClubSchedulePolicy.label(item.shortTeamPolicy))
                }
                Divider()
                ATHLTHClubFactRow(title: "Start", value: moment(item.startsAt))
                Divider()
                ATHLTHClubFactRow(title: tr("End", "Slutt"), value: moment(item.endsAt))
            }
            rules(item)
        }
    }

    @ViewBuilder
    private func rules(_ item: ATHLTHClubMatchProposal) -> some View {
        let yellow = item.yellowCards == true || (item.absencePercent ?? 0) > 0
        if item.pointsMode || yellow || item.captainDouble == true || (item.mvpPoints ?? 0) > 0 {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ruleChips(item) }
                VStack(alignment: .leading, spacing: 8) { ruleChips(item) }
            }
        }
    }

    @ViewBuilder
    private func ruleChips(_ item: ATHLTHClubMatchProposal) -> some View {
        if item.pointsMode {
            ATHLTHClubRuleChip(text: tr("One against one", "Én mot én"), symbol: "flag.2.crossed.fill")
        }
        if item.yellowCards == true && item.pointsMode {
            ATHLTHClubRuleChip(text: tr("Yellow card −1 / −2", "Gult kort −1 / −2"), symbol: "rectangle.portrait.fill")
        } else if (item.absencePercent ?? 0) > 0 {
            ATHLTHClubRuleChip(text: tr("Missing result −\(item.absencePercent ?? 0)%", "Manglende resultat −\(item.absencePercent ?? 0) %"),
                               symbol: "rectangle.portrait.fill")
        }
        if item.captainDouble == true {
            ATHLTHClubRuleChip(text: tr("Captain counts double", "Kaptein teller dobbelt"), symbol: "c.circle.fill")
        }
        if (item.mvpPoints ?? 0) > 0 {
            ATHLTHClubRuleChip(text: tr("Best athlete +\(item.mvpPoints ?? 0)", "Beste utøver +\(item.mvpPoints ?? 0)"),
                               symbol: "star.fill")
        }
    }

    private func moment(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    // MARK: Earlier matches

    private func pastRow(_ match: Match) -> some View {
        let item = match.current
        let isOpen = openPast.contains(match.id)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isOpen { openPast.remove(match.id) } else { openPast.insert(match.id) }
                }
            } label: {
                HStack(spacing: 12) {
                    HStack(spacing: -10) {
                        crest(item.challengerClubID, item.challengerName)
                        crest(item.opponentClubID, item.opponentName)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("\(item.challengerName) vs \(item.opponentName)", "\(item.challengerName) mot \(item.opponentName)"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .multilineTextAlignment(.leading)
                        Text(match.stage.title + " · " + item.startsAt.formatted(.dateTime.day().month(.abbreviated)))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? tr("Open", "Åpen") : tr("Closed", "Lukket"))
            if isOpen {
                VStack(alignment: .leading, spacing: 4) {
                    Text(match.title).font(.system(.headline, design: .serif)).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(subject(match)).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Text(item.explanation(match.stage, reason: reasons[item.id]))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .task(id: item.id) { await loadReason(item, stage: match.stage) }
                if match.stage == .finished { links(match) }
                if let rematch = rematch(match) {
                    Button { challenge = rematch } label: {
                        ATHLTHClubCapsuleLabel(title: tr("Challenge again", "Utfordre på nytt"),
                                               symbol: "arrow.clockwise", style: match.stage == .finished ? .soft : .filled)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .athlthPlanCard(radius: 22)
    }

    private func crest(_ id: UUID, _ name: String) -> some View {
        let club = side(id, name)
        return ATHLTHClubCrest(imageURL: club.imageURL, themeKey: club.themeKey, size: 38)
    }

    /// The same two clubs again, from the club the viewer runs.
    private func rematch(_ match: Match) -> Challenge? {
        let item = match.current
        if manages(item.challengerClubID) { return Challenge(source: item.challengerClubID, opponent: item.opponentClubID) }
        if manages(item.opponentClubID) { return Challenge(source: item.opponentClubID, opponent: item.challengerClubID) }
        return nil
    }

    /// Why a match was called off. Only members of the clubs may read it.
    private func loadReason(_ item: ATHLTHClubMatchProposal, stage: ATHLTHClubMatchStage) async {
        guard stage == .calledOff, reasons[item.id] == nil else { return }
        let account = session.profile.userID
        guard let snapshot: ATHLTHClubScheduleSnapshot = try? await SupabaseEnvironment.client
            .rpc("arena_club_schedule_snapshot", params: ATHLTHClubMatchIDParams(p_match: item.id)).execute().value,
              let reason = snapshot.reason, !Task.isCancelled, session.profile.userID == account else { return }
        reasons[item.id] = reason
    }

    // MARK: Data

    @MainActor
    private func reload() async {
        let account = session.profile.userID
        loading = true; error = nil
        defer { if session.profile.userID == account { loading = false } }
        guard session.signedIn else { proposals = []; return }
        do {
            var request = SupabaseEnvironment.client.from("arena_club_match_proposals")
                .select(ATHLTHClubMatchProposal.selectionColumns)
            if let initialClubID {
                request = request.or("challenger_club_id.eq.\(initialClubID.uuidString),opponent_club_id.eq.\(initialClubID.uuidString)")
            }
            let rows: [ATHLTHClubMatchProposal] = try await request
                .order("created_at", ascending: false).limit(100).execute().value
            guard !Task.isCancelled, session.profile.userID == account else { return }
            proposals = rows.filter { initialClubID == nil || $0.challengerClubID == initialClubID || $0.opponentClubID == initialClubID }
        } catch {
            guard !Task.isCancelled, session.profile.userID == account else { return }
            self.error = tr("Club matches could not be loaded.", "Kunne ikke hente klubboppgjør.")
        }
    }

    @MainActor
    private func setCoach(_ user: UUID, for proposal: ATHLTHClubMatchProposal) async {
        do {
            if let series = proposal.seriesID {
                try await ATHLTHClubCoachService.setCoach(user, club: proposal.opponentClubID, series: series)
            } else {
                try await ATHLTHClubCoachService.setMatchCoach(user, club: proposal.opponentClubID, match: proposal.id)
            }
        } catch {
            self.error = tr("The challenge is accepted, but the coach was not saved. Choose the coach in the lobby.",
                            "Utfordringen er godtatt, men treneren ble ikke lagret. Velg trener i lobbyen.")
        }
    }

    @MainActor
    private func respond(_ proposal: ATHLTHClubMatchProposal, decision: String) async {
        guard !saving else { return }
        saving = true
        let account = session.profile.userID
        defer { saving = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_respond_club_match",
                params: ATHLTHClubMatchResponseParams(p_match: proposal.id, p_decision: decision)).execute()
            guard session.profile.userID == account else { return }
            await reload()
            if decision == "accepted" { coachFor = proposal }
        } catch {
            if session.profile.userID == account {
                self.error = tr("Could not update the challenge. Refresh and try again.",
                                "Kunne ikke oppdatere utfordringen. Oppdater og prøv igjen.")
            }
        }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}
