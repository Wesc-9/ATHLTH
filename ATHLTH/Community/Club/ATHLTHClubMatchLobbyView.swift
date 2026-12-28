import Supabase
import SwiftUI

/// Sign-up, line-up, bench and coach for an agreed match between two clubs.
struct ATHLTHClubMatchLobbyView: View {
    let proposal: ATHLTHClubMatchProposal

    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = ATHLTHClubLobbyModel()
    @State private var choosingClub = false
    @State private var confirmingAutomatic: UUID?
    @State private var signalRevision = UUID()
    @State private var score: ATHLTHClubMatchScore?

    private var theme: CommunityClubTheme { .midnight }
    private var teams: [ATHLTHClubLobby.Team] { model.lobby?.teams ?? [] }
    private var ownTeams: [ATHLTHClubLobby.Team] { teams.filter(\.own) }
    private var signedUpTeam: ATHLTHClubLobby.Team? { ownTeams.first(where: \.viewerReady) }
    /// An invitation to the line-up the viewer has not answered yet.
    private var invitedTeam: ATHLTHClubLobby.Team? {
        guard proposal.lineupCloses > Date() else { return nil }
        return ownTeams.first { team in
            !team.locked && team.lineup.contains {
                $0.userID == session.profile.userID && $0.response != "accepted" && $0.response != "declined"
            }
        }
    }
    private var isOpen: Bool {
        proposal.registrationCloses > Date() && proposal.scheduleState != "cancelled"
            && model.state != "cancelled"
    }
    /// The club the viewer signs up for: the one already chosen for this match,
    /// otherwise their only club in it.
    private var joinableTeams: [ATHLTHClubLobby.Team] {
        let open = ownTeams.filter { !$0.locked }
        guard let represented = model.representedClubID else { return open }
        return open.filter { $0.clubID == represented }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                VStack(spacing: 14) {
                    if let score, score.isFinal || (score.isPending && proposal.isOver) {
                        resultCard(score)
                    }
                    facts
                    if model.lobby == nil {
                        if model.failed {
                            retry
                        } else {
                            ProgressView().frame(minHeight: 160)
                        }
                    } else {
                        ForEach(teams) { team in teamCard(team) }
                        ForEach(ownTeams) { team in
                            ATHLTHClubTeamChatCard(matchID: proposal.id, team: team,
                                                   revision: signalRevision)
                        }
                        if !proposal.isOver {
                            ForEach(ownTeams) { team in readyCard(team) }
                        }
                    }
                    NavigationLink {
                        ATHLTHClubRosterView(proposal: proposal)
                    } label: {
                        HStack {
                            Label(ATHLTHLocalization.choose(english: "Team selection and rules",
                                                            norwegian: "Laguttak og regler"),
                                  systemImage: "list.clipboard")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .padding(16)
                        .athlthPlanCard(radius: 20)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: 760)
                .padding(.bottom, 24)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(ATHLTHPlanDesign.canvas)
        .safeAreaInset(edge: .bottom) { signUpBar }
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await reload() }
        .modifier(ClubSignalObserver(scope: proposal.id,
                                     owner: session.signedIn ? session.profile.userID : nil,
                                     revision: $signalRevision))
        .task(id: "\(session.profile.userID)-\(signalRevision)-\(scenePhase)") {
            guard scenePhase == .active, session.signedIn else { return }
            while !Task.isCancelled {
                await reload()
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(english: "Which club do you represent?",
                                      norwegian: "Hvilken klubb representerer du?"),
            isPresented: $choosingClub, titleVisibility: .visible
        ) {
            ForEach(joinableTeams) { team in
                Button(team.name) { signUp(team.clubID) }
            }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "You can only represent one club in this match.",
                norwegian: "Du kan bare representere én klubb i dette oppgjøret."))
        }
        .alert(
            ATHLTHLocalization.choose(english: "Accept an automatic team place?",
                                      norwegian: "Godta automatisk lagplass?"),
            isPresented: Binding(get: { confirmingAutomatic != nil },
                                 set: { if !$0 { confirmingAutomatic = nil } })
        ) {
            Button(ATHLTHLocalization.choose(english: "Accept", norwegian: "Godta")) {
                if let club = confirmingAutomatic { set(club, available: true) }
                confirmingAutomatic = nil
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {
                confirmingAutomatic = nil
            }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "If you are picked at the deadline, the team place counts as accepted. You still have to approve the Arena rules.",
                norwegian: "Hvis du velges ved fristen, regnes lagplassen som godtatt. Du må fortsatt godkjenne Arena-reglene."))
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 18) {
            HStack {
                Button { dismiss() } label: { ATHLTHClubHeaderCircle(symbol: "chevron.left") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Back", norwegian: "Tilbake"))
                Spacer()
                ATHLTHClubKicker(text: "Lobby", color: theme.cardSecondaryInk)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            ATHLTHClubVersusRow(
                left: side(proposal.challengerClubID, proposal.challengerName),
                right: side(proposal.opponentClubID, proposal.opponentName)
            )
            Text(proposal.title)
                .font(.system(.title, design: .serif).weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            ATHLTHClubCountdownPill(proposal: proposal, finished: score?.isFinal == true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 58)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [theme.leaf, theme.forest, theme.forest],
                           startPoint: .topLeading, endPoint: .bottom)
        )
        .clipShape(.rect(bottomLeadingRadius: 30, bottomTrailingRadius: 30, style: .continuous))
    }

    private func side(_ clubID: UUID, _ name: String) -> ATHLTHClubVersusRow.Side {
        let team = teams.first { $0.clubID == clubID }
        return .init(name: name, imageURL: team?.imageURL, themeKey: team?.themeKey,
                     readyCount: team?.readyCount)
    }

    private var facts: some View {
        VStack(spacing: 0) {
            fact(ATHLTHLocalization.choose(english: "Teams", norwegian: "Lag"),
                 ATHLTHLocalization.choose(english: "\(proposal.teamSize) per club",
                                           norwegian: "\(proposal.teamSize) per klubb"))
            Divider()
            fact(ATHLTHLocalization.choose(english: "Team ready", norwegian: "Lag klart"),
                 proposal.lineupCloses.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
            Divider()
            fact(ATHLTHLocalization.choose(english: "Period", norwegian: "Periode"),
                 ATHLTHClubMatchText.period(proposal))
            Divider()
            fact(ATHLTHLocalization.choose(english: "Selection", norwegian: "Uttak"),
                 proposal.selectionMode == "automatic"
                    ? ATHLTHLocalization.choose(english: "Automatic at the deadline", norwegian: "Automatisk ved fristen")
                    : ATHLTHLocalization.choose(english: "Captain or admin picks", norwegian: "Kaptein eller admin velger"))
            Divider()
            fact(ATHLTHLocalization.choose(english: "Scoring", norwegian: "Poeng"),
                 ATHLTHClubScoringRule.label(proposal.aggregation, metric: proposal.metric))
        }
        .padding(.horizontal, 16)
        .athlthPlanCard(radius: 24)
    }

    private func fact(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }

    private func resultCard(_ score: ATHLTHClubMatchScore) -> some View {
        VStack(spacing: 8) {
            ATHLTHClubKicker(text: ATHLTHLocalization.choose(english: "Result", norwegian: "Resultat"))
            if score.isFinal, let home = score.homeScore, let away = score.awayScore {
                Text(ATHLTHClubMatchText.score(home, in: proposal) + " – "
                     + ATHLTHClubMatchText.score(away, in: proposal))
                    .font(.system(.largeTitle, design: .serif).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(ATHLTHClubMatchText.verdict(score, in: proposal))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            } else {
                Text(ATHLTHLocalization.choose(english: "Waiting for the result",
                                               norwegian: "Venter på resultatet"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(ATHLTHLocalization.choose(english: "It shows when all results are approved.",
                                               norwegian: "Det vises når alle resultater er godkjent."))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .athlthPlanCard(radius: 24)
        .accessibilityElement(children: .combine)
    }

    private var retry: some View {
        VStack(spacing: 8) {
            Text(ATHLTHLocalization.choose(english: "Could not load the lobby.",
                                           norwegian: "Kunne ikke hente lobbyen."))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Button(ATHLTHLocalization.choose(english: "Try again", norwegian: "Prøv igjen")) {
                Task { await reload() }
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .athlthPlanCard(radius: 20)
    }

    // MARK: Teams

    private func teamCard(_ team: ATHLTHClubLobby.Team) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ATHLTHClubCrest(imageURL: team.imageURL, themeKey: team.themeKey, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(team.name)
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(1)
                    Text(ATHLTHLocalization.choose(
                        english: "\(team.lineup.count) of \(proposal.teamSize) picked",
                        norwegian: "\(team.lineup.count) av \(proposal.teamSize) tatt ut"))
                        .font(.footnote)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 4)
                if team.locked {
                    Label(ATHLTHLocalization.choose(english: "Locked", norwegian: "Låst"), systemImage: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }

            role(ATHLTHLocalization.choose(english: "Captain", norwegian: "Kaptein"), team.captain,
                 badge: "c.circle.fill")

            ATHLTHClubKicker(text: ATHLTHLocalization.choose(english: "Line-up", norwegian: "Lagoppstilling"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 14) {
                ForEach(1...max(proposal.teamSize, 1), id: \.self) { slot in
                    lineupSlot(team.lineup.first { $0.slot == slot }, number: slot,
                               isCaptain: team.captain?.userID)
                }
            }

            ATHLTHClubKicker(text: ATHLTHLocalization.choose(english: "Bench", norwegian: "Benk"))
            if team.bench.isEmpty {
                Text(ATHLTHLocalization.choose(english: "Nobody on the bench yet", norwegian: "Ingen på benken ennå"))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 14) {
                    ForEach(team.bench) { player in
                        playerCell(player, symbol: nil, isCaptain: false)
                    }
                }
            }

            Divider()
            HStack(spacing: 10) {
                role(ATHLTHLocalization.choose(english: "Coach", norwegian: "Trener"), team.coach,
                     badge: "figure.strengthtraining.traditional")
                Spacer(minLength: 4)
                if team.canSetCoach { coachMenu(team) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    private func role(_ title: String, _ player: ATHLTHClubLobby.Player?, badge: String) -> some View {
        HStack(spacing: 10) {
            if let player {
                ATHLTHClubPlayerAvatar(player: player, size: 36)
            } else {
                Image(systemName: badge)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 36, height: 36)
                    .background(ATHLTHPlanDesign.ink.opacity(0.05), in: Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Text(player?.displayName
                     ?? ATHLTHLocalization.choose(english: "Not chosen yet", norwegian: "Ikke valgt ennå"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(player == nil ? ATHLTHPlanDesign.secondaryInk : ATHLTHPlanDesign.ink)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func lineupSlot(_ player: ATHLTHClubLobby.Player?, number: Int, isCaptain: UUID?) -> some View {
        if let player {
            let symbol = player.response == "accepted" ? "checkmark.circle.fill"
                : player.response == "declined" ? "xmark.circle.fill" : "clock.fill"
            playerCell(player, symbol: symbol, isCaptain: player.userID == isCaptain)
        } else {
            VStack(spacing: 6) {
                Circle()
                    .strokeBorder(ATHLTHPlanDesign.ink.opacity(0.22),
                                  style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .frame(width: 52, height: 52)
                    .overlay {
                        Text("\(number)")
                            .font(.system(.headline, design: .serif))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                Text(ATHLTHLocalization.choose(english: "Open", norwegian: "Ledig"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Place \(number), open",
                                                          norwegian: "Plass \(number), ledig"))
        }
    }

    private func playerCell(_ player: ATHLTHClubLobby.Player, symbol: String?, isCaptain: Bool) -> some View {
        VStack(spacing: 6) {
            ATHLTHClubPlayerAvatar(player: player, size: 52)
                .overlay(alignment: .bottomTrailing) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.footnote)
                            .foregroundStyle(symbol == "checkmark.circle.fill" ? CommunityClubTheme.green.leaf
                                             : ATHLTHPlanDesign.secondaryInk)
                            .background(Circle().fill(.white))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isCaptain {
                        Text("C")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(theme.forest, in: Circle())
                    }
                }
            Text(player.displayName)
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isCaptain ? ATHLTHLocalization.choose(english: "Captain", norwegian: "Kaptein") : "")
    }

    private func coachMenu(_ team: ATHLTHClubLobby.Team) -> some View {
        Menu {
            ForEach(groups.members(in: team.clubID), id: \.userID) { member in
                Button {
                    Task { await model.setCoach(member.userID, clubID: team.clubID, matchID: proposal.id) }
                } label: {
                    Label(groups.profileCard(for: member.userID)?.resolvedName
                          ?? ATHLTHLocalization.choose(english: "Club member", norwegian: "Klubbmedlem"),
                          systemImage: team.coach?.userID == member.userID ? "checkmark" : "person")
                }
            }
            if team.coach != nil {
                Button(ATHLTHLocalization.choose(english: "Remove coach", norwegian: "Fjern trener"),
                       systemImage: "xmark", role: .destructive) {
                    Task { await model.setCoach(nil, clubID: team.clubID, matchID: proposal.id) }
                }
            }
        } label: {
            Text(team.coach == nil
                 ? ATHLTHLocalization.choose(english: "Choose coach", norwegian: "Velg trener")
                 : ATHLTHLocalization.choose(english: "Change", norwegian: "Bytt"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(ATHLTHPlanDesign.ink.opacity(0.06), in: Capsule())
                .frame(minHeight: 44)
        }
        .disabled(model.busy)
        .task(id: team.clubID) {
            if groups.membersByGroup[team.clubID] == nil {
                await groups.loadGroupContent(team.clubID)
            }
        }
    }

    private func readyCard(_ team: ATHLTHClubLobby.Team) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(ATHLTHLocalization.choose(english: "Ready from \(team.name)",
                                               norwegian: "Klare fra \(team.name)"))
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 8)
                Text(ATHLTHClubMatchText.ready(team.readyCount))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            if team.ready.isEmpty {
                Text(ATHLTHLocalization.choose(english: "Be the first to sign up.",
                                               norwegian: "Bli den første som melder seg på."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            ForEach(team.ready) { player in
                HStack(spacing: 10) {
                    ATHLTHClubPlayerAvatar(player: player, size: 38)
                    Text(player.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer()
                    Text(ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar"))
                        .font(.footnote)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    // MARK: Sign-up

    @ViewBuilder
    private var signUpBar: some View {
        if !ownTeams.isEmpty {
            VStack(spacing: 6) {
                if let team = invitedTeam {
                    Text(ATHLTHLocalization.choose(english: "You're picked for \(team.name)",
                                                   norwegian: "Du er tatt ut på laget til \(team.name)"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Button { reply(true) } label: {
                        bigButton(ATHLTHLocalization.choose(english: "Accept team place", norwegian: "Godta lagplass"),
                                  filled: true)
                    }
                    .disabled(model.busy)
                    Button(ATHLTHLocalization.choose(english: "Decline", norwegian: "Avslå"),
                           role: .destructive) { reply(false) }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .disabled(model.busy)
                } else if let team = signedUpTeam {
                    Button { set(team.clubID, available: false) } label: {
                        bigButton(ATHLTHLocalization.choose(english: "You're signed up · withdraw",
                                                            norwegian: "Du er påmeldt · trekk deg"),
                                  filled: false)
                    }
                    .disabled(model.busy || !isOpen || team.locked)
                } else if isOpen && !joinableTeams.isEmpty {
                    Button {
                        if joinableTeams.count > 1 {
                            choosingClub = true
                        } else if let team = joinableTeams.first {
                            signUp(team.clubID)
                        }
                    } label: {
                        bigButton(ATHLTHLocalization.choose(english: "Sign me up", norwegian: "Meld meg på"),
                                  filled: true)
                    }
                    .disabled(model.busy)
                }
                Text(model.message ?? (isOpen
                    ? ATHLTHLocalization.choose(english: "You can withdraw until the deadline.",
                                                norwegian: "Du kan trekke deg frem til fristen.")
                    : ATHLTHLocalization.choose(english: "Sign-up is closed.",
                                                norwegian: "Påmeldingen er stengt.")))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .multilineTextAlignment(.center)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial)
        }
    }

    private func bigButton(_ title: String, filled: Bool) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(filled ? Color.white : ATHLTHPlanDesign.ink)
            .frame(maxWidth: 732, minHeight: 54)
            .background(filled ? theme.forest : ATHLTHPlanDesign.surface, in: Capsule())
            .contentShape(.capsule)
    }

    private func signUp(_ clubID: UUID) {
        if proposal.selectionMode == "automatic" {
            confirmingAutomatic = clubID
        } else {
            set(clubID, available: true)
        }
    }

    private func set(_ clubID: UUID, available: Bool) {
        Task {
            await model.setAvailability(clubID, available: available, proposal: proposal)
            await reload()
        }
    }

    private func reply(_ accept: Bool) {
        Task {
            await model.reply(accept, matchID: proposal.id)
            await reload()
        }
    }

    private func reload() async {
        await model.load(proposal.id)
        // A result only exists once the match has started.
        if proposal.startsAt <= Date(),
           let loaded = try? await ATHLTHClubMatchScore.load(proposal.id) {
            score = loaded
        }
    }
}

@MainActor
final class ATHLTHClubLobbyModel: ObservableObject {
    @Published private(set) var lobby: ATHLTHClubLobby?
    @Published private(set) var representedClubID: UUID?
    @Published private(set) var state: String?
    @Published private(set) var failed = false
    @Published private(set) var busy = false
    @Published private(set) var message: String?

    private struct MatchParams: Encodable { let p_match: UUID }
    private struct Snapshot: Decodable {
        let state: String
        let represented_club: UUID?
    }
    private struct AvailabilityParams: Encodable {
        let p_match: UUID
        let p_club: UUID
        let p_available: Bool
        let p_auto_consent: Bool
    }
    private struct ReplyParams: Encodable {
        let p_match: UUID
        let p_accept: Bool
    }
    private struct CoachParams: Encodable {
        let matchID: UUID
        let clubID: UUID
        let userID: UUID?

        enum CodingKeys: String, CodingKey {
            case matchID = "p_match"
            case clubID = "p_club"
            case userID = "p_user"
        }

        func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(matchID, forKey: .matchID)
            try values.encode(clubID, forKey: .clubID)
            // «null» clears the coach, so the key must always be sent.
            try values.encode(userID, forKey: .userID)
        }
    }

    func load(_ matchID: UUID) async {
        let client = SupabaseEnvironment.client
        do {
            let loaded = try await ATHLTHClubLobby.load(matchID)
            if lobby != loaded { lobby = loaded }
            failed = false
        } catch {
            if !Task.isCancelled { failed = lobby == nil }
        }
        let snapshot: Snapshot? = try? await client
            .rpc("arena_club_schedule_snapshot", params: MatchParams(p_match: matchID))
            .execute().value
        if let snapshot {
            representedClubID = snapshot.represented_club
            state = snapshot.state
        }
    }

    func setAvailability(_ clubID: UUID, available: Bool, proposal: ATHLTHClubMatchProposal) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            try await SupabaseEnvironment.client
                .rpc("arena_set_club_availability_v2",
                     params: AvailabilityParams(p_match: proposal.id, p_club: clubID, p_available: available,
                                                p_auto_consent: available && proposal.selectionMode == "automatic"))
                .execute()
        } catch {
            message = ATHLTHLocalization.choose(english: "Could not update your sign-up. Try again.",
                                                norwegian: "Kunne ikke oppdatere påmeldingen. Prøv igjen.")
        }
    }

    func reply(_ accept: Bool, matchID: UUID) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            try await SupabaseEnvironment.client
                .rpc("arena_respond_club_roster", params: ReplyParams(p_match: matchID, p_accept: accept))
                .execute()
        } catch {
            message = ATHLTHLocalization.choose(english: "Could not reply to the team invitation.",
                                                norwegian: "Kunne ikke svare på laginvitasjonen.")
        }
    }

    func setCoach(_ userID: UUID?, clubID: UUID, matchID: UUID) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            try await SupabaseEnvironment.client
                .rpc("arena_set_match_coach",
                     params: CoachParams(matchID: matchID, clubID: clubID, userID: userID))
                .execute()
            await load(matchID)
        } catch {
            message = ATHLTHLocalization.choose(english: "Could not save the coach. Try again.",
                                                norwegian: "Kunne ikke lagre treneren. Prøv igjen.")
        }
    }
}

/// Opens the lobby from a notification, where only the match id is known.
struct ATHLTHClubMatchLobbyLoader: View {
    let matchID: UUID

    @State private var proposal: ATHLTHClubMatchProposal?
    @State private var unavailable = false

    var body: some View {
        Group {
            if let proposal {
                ATHLTHClubMatchLobbyView(proposal: proposal)
            } else if unavailable {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(english: "The match is no longer available",
                                              norwegian: "Kampen er ikke lenger tilgjengelig"),
                    systemImage: "shield.slash")
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ATHLTHPlanDesign.canvas)
            }
        }
        .task(id: matchID) {
            do {
                let rows: [ATHLTHClubMatchProposal] = try await SupabaseEnvironment.client
                    .from("arena_club_match_proposals")
                    .select(ATHLTHClubMatchProposal.selectionColumns)
                    .eq("id", value: matchID)
                    .limit(1)
                    .execute().value
                guard !Task.isCancelled else { return }
                proposal = rows.first
                unavailable = rows.isEmpty
            } catch {
                if !Task.isCancelled { unavailable = true }
            }
        }
    }
}
