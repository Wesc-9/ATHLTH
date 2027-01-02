import Supabase
import SwiftUI

/// Challenge another club: who, in what, when and how many. Everything else
/// has a sensible value and waits under «Flere valg».
struct ATHLTHClubChallengeView: View {
    let initialClubID: UUID?
    let onSent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var draft: ATHLTHClubChallengeDraft
    @State private var opponentClub: CommunityGroupRecord?
    @State private var choosingOpponent = false
    @State private var choosingCoach = false
    @State private var showsMore = false
    @State private var creatingClub = false
    @State private var findingClub = false
    @State private var clubsLoaded = false
    @State private var saving = false
    @State private var error: String?
    @State private var editing: ExerciseTarget?

    private enum ExerciseTarget: Identifiable {
        case new, first
        case round(UUID)
        var id: String {
            switch self {
            case .new: return "new"
            case .first: return "first"
            case .round(let id): return id.uuidString
            }
        }
    }

    init(initialClubID: UUID?, opponentID: UUID? = nil, onSent: @escaping () -> Void) {
        self.initialClubID = initialClubID
        self.onSent = onSent
        _draft = State(initialValue: ATHLTHClubChallengeDraft(source: initialClubID, opponent: opponentID))
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var manageable: [CommunityGroupRecord] {
        guard session.signedIn else { return [] }
        return groups.groups.filter { groups.canStartCompetition($0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var sourceClub: CommunityGroupRecord? { manageable.first { $0.id == draft.source } }
    private var opponent: CommunityGroupRecord? {
        opponentClub ?? (groups.groups + groups.searchResults).first { $0.id == draft.opponent }
    }
    private var suggestedTitle: String {
        draft.resolvedTitle(sourceName: sourceClub?.name ?? "", opponentName: opponent?.name ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Opened from «Konkurranse», where no club is chosen yet.
                    if initialClubID == nil { AnyView(ownClubCard) }
                    if initialClubID != nil || !manageable.isEmpty {
                        cover.equatable()
                        exercisesCard.equatable()
                        timeCard.equatable()
                        teamCard
                        coachCard
                        moreCard
                        if draft.missing() == nil { summaryCard }
                    }
                }
                .padding(16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .tint(ATHLTHPlanDesign.accentInk)
            .navigationTitle(initialClubID == nil ? tr("Club duel", "Klubbduell") : tr("Challenge a club", "Utfordre en klubb"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }.disabled(saving)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if initialClubID != nil || !manageable.isEmpty { sendBar }
            }
        }
        .sheet(isPresented: $creatingClub) { CommunityGroupCreateView() }
        .sheet(isPresented: $findingClub, onDismiss: {
            Task { await groups.refresh(force: true) }
        }) { ATHLTHClubFinderView() }
        .sheet(isPresented: $choosingOpponent) {
            ATHLTHClubOpponentPicker(excluded: Set([draft.source].compactMap { $0 }), circleOf: draft.source) { club in
                opponentClub = club
                draft.opponent = club.id
            }
        }
        .sheet(item: $editing) { exerciseSheet($0) }
        .sheet(isPresented: $choosingCoach) {
            if let source = draft.source {
                ATHLTHClubCoachPicker(
                    clubID: source, title: tr("Coach for the match", "Trener for oppgjøret"),
                    note: ATHLTHClubMatchText.coachNote, selected: draft.coach,
                    clearTitle: tr("Choose later", "Velg senere")
                ) { user in
                    draft.coach = user
                    choosingCoach = false
                }
            }
        }
        .onChange(of: draft.source) { _, _ in draft.coach = nil }
        .onAppear {
            if sourceClub == nil { draft.source = manageable.first?.id }
        }
        .onChange(of: manageable.map(\.id)) { _, ids in
            if draft.source.map({ !ids.contains($0) }) ?? true { draft.source = ids.first }
        }
        .task { await loadChosenOpponent() }
        .task {
            if groups.groups.isEmpty { await groups.refresh() }
            await groups.loadCoachRoles()
            clubsLoaded = true
        }
        .onChange(of: session.profile.userID) { _, _ in dismiss() }
        .interactiveDismissDisabled(saving)
    }

    /// «Utfordre på nytt» only knows the club's ID.
    private func loadChosenOpponent() async {
        guard let id = draft.opponent, opponent == nil else { return }
        let club = try? await groups.clubCards(ids: [id]).first
        guard !Task.isCancelled, draft.opponent == id, opponent == nil else { return }
        if let club { opponentClub = club } else { draft.opponent = nil }
    }

    // MARK: Clubs

    /// Mine first, and those I can start for before the others.
    private var ownClubs: [CommunityGroupRecord] {
        let able = Set(manageable.map(\.id))
        let others = groups.groups
            .filter { !able.contains($0.id) && (groups.isMember(of: $0) || groups.isOwner(of: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return manageable + others
    }

    private var ownClubCard: some View {
        let clubs = ownClubs
        return ATHLTHClubSectionCard(title: tr("Which club do you compete for?", "Hvilken klubb konkurrerer du for?")) {
            if clubs.isEmpty && !clubsLoaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            }
            VStack(spacing: 0) {
                ForEach(clubs) { club in
                    if club.id != clubs.first?.id { Divider() }
                    ownClubRow(club)
                }
            }
            if manageable.isEmpty && clubsLoaded {
                if !clubs.isEmpty { Divider() }
                clubChoice("magnifyingglass", tr("Find a club to join", "Finn en klubb å bli medlem i"),
                           tr("The owner, an admin or a coach starts for the club", "Eier, admin eller trener starter for klubben")) {
                    findingClub = true
                }
                .accessibilityIdentifier("athlth-club-duel-find-club")
                Divider()
                clubChoice("plus", tr("Start your own club", "Etabler egen klubb"),
                           tr("Then you can challenge other clubs", "Da kan du utfordre andre klubber")) {
                    creatingClub = true
                }
                .accessibilityIdentifier("athlth-club-duel-create-club")
            }
        }
    }

    private func clubChoice(_ symbol: String, _ title: String, _ detail: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 44, height: 44)
                    .background(ATHLTHPlanDesign.ink.opacity(0.06), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func ownClubRow(_ club: CommunityGroupRecord) -> some View {
        let canStart = manageable.contains { $0.id == club.id }
        let isChosen = canStart && draft.source == club.id
        let detail: String
        if canStart {
            let role = groups.role(in: club) ?? "member"
            detail = ATHLTHClubMemberRole.title(role, isCoach: groups.isCoach(in: club.id))
        } else {
            detail = tr("Only the owner, admins and coaches can start", "Bare eier, admin og trener kan starte")
        }
        return Button {
            draft.source = club.id
            if draft.opponent == club.id { draft.opponent = nil; opponentClub = nil }
        } label: {
            HStack(spacing: 12) {
                ATHLTHClubCrest(imageURL: club.imageURL, themeKey: club.themeKey, size: 44)
                    .saturation(canStart ? 1 : 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(club.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(1)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                if canStart {
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isChosen ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.ink.opacity(0.2))
                }
            }
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!canStart)
        .opacity(canStart ? 1 : 0.5)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func coverClub(_ club: CommunityGroupRecord) -> ATHLTHClubChallengeCover.Club {
        .init(id: club.id, name: club.name, imageURL: club.imageURL, themeKey: club.themeKey)
    }

    private var cover: ATHLTHClubChallengeCover {
        ATHLTHClubChallengeCover(
            title: draft.title, suggestedTitle: suggestedTitle,
            own: sourceClub.map(coverClub),
            ownChoices: initialClubID == nil ? [] : manageable.map(coverClub),
            opponent: opponent.map(coverClub),
            onTitle: { draft.title = $0 },
            onOwn: { id in
                draft.source = id
                if draft.opponent == id { draft.opponent = nil; opponentClub = nil }
            },
            onOpponent: { choosingOpponent = true })
    }

    // MARK: What

    private var exercisesCard: ATHLTHClubExercisesCard {
        var lines: [ATHLTHClubExercisesCard.Line] = []
        if draft.measurement.isComplete {
            lines.append(.init(round: nil, symbol: draft.measurement.symbol, name: draft.measurement.name,
                               detail: draft.measurement.kindTitle + " · " + sizeText(draft.teamSize)))
        }
        if draft.format == "team" {
            for round in draft.extraRounds {
                lines.append(.init(
                    round: round.id, symbol: round.measurement.symbol, name: round.resolvedTitle,
                    detail: [round.measurement.kindTitle, sizeText(round.teamSize), ATHLTHClubDateText.moment(round.startsAt)]
                        .joined(separator: " · ")))
            }
        }
        return ATHLTHClubExercisesCard(
            lines: lines,
            canAdd: lines.isEmpty || (draft.format == "team" && draft.extraRounds.count < 7),
            onAdd: { editing = draft.measurement.isComplete ? .new : .first },
            onEdit: { id in
                if let id { editing = .round(id) } else { editing = .first }
            },
            onRemove: { id in
                withAnimation(.easeInOut(duration: 0.2)) { draft.removeExercise(id) }
            })
    }

    private func exerciseSheet(_ target: ExerciseTarget) -> some View {
        let edit: ATHLTHClubExerciseEdit
        let round: UUID?
        var isFirst = false
        switch target {
        case .first:
            edit = .init(measurement: draft.measurement, teamSize: draft.teamSize,
                         startsAt: draft.startsAt, endsAt: draft.endsAt)
            round = nil
            isFirst = true
        case .new:
            let next = draft.nextRound()
            edit = .init(measurement: next.measurement, teamSize: next.teamSize, startsAt: next.startsAt, endsAt: next.endsAt)
            round = nil
        case .round(let id):
            let current = draft.extraRounds.first { $0.id == id } ?? draft.nextRound()
            edit = .init(measurement: current.measurement, teamSize: current.teamSize,
                         startsAt: current.startsAt, endsAt: current.endsAt)
            round = id
        }
        let savesFirst = isFirst
        return ATHLTHClubExerciseSheet(
            edit: edit, isNew: savesFirst ? !draft.measurement.isComplete : round == nil,
            hasOwnTeamAndTime: !savesFirst, earliest: draft.earliestStart(ofRound: round),
            sizes: ATHLTHClubChallengeDraft.teamSizes(draft.aggregation), sizeText: { sizeText($0) }
        ) { result in
            if savesFirst {
                draft.measurement = result.measurement
            } else {
                draft.save(result, round: round)
            }
        }
    }

    // MARK: When

    private var timeCard: ATHLTHClubTimeCard {
        let now = Date()
        return ATHLTHClubTimeCard(
            startsAt: draft.startsAt, endsAt: draft.endsAt, earliest: now.addingTimeInterval(3_600),
            registration: moment(draft.registration(now: now)), lineup: moment(draft.lineup(now: now)),
            onStart: { draft.moveStart(to: $0) }, onEnd: { draft.moveEnd(to: $0) })
    }

    private func moment(_ date: Date) -> String { ATHLTHClubDateText.moment(date) }

    // MARK: Teams

    private var teamCard: some View {
        ATHLTHClubSectionCard(title: tr("How do you count?", "Hvordan teller dere?")) {
            VStack(spacing: 0) {
                scoringRow("average", tr("Team average", "Snittet av laget"),
                           tr("The usual choice", "Det vanligste valget"))
                Divider()
                scoringRow("total", tr("Team total", "Laget samlet"),
                           tr("All results added together", "Alle resultatene lagt sammen"))
                Divider()
                scoringRow("best", tr("Best result", "Beste resultat"),
                           tr("Only the best on each team counts", "Bare den beste på hvert lag teller"))
                Divider()
                scoringRow("points", tr("One against one", "Én mot én"),
                           tr("Each athlete meets one opponent. A win is 1 point, a draw ½.",
                              "Hver utøver møter én motstander. Seier gir 1 poeng, uavgjort ½."))
            }
            Divider()
            Stepper(value: $draft.teamSize, in: ATHLTHClubChallengeDraft.teamSizes(draft.aggregation)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sizeText(draft.teamSize))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    if draft.aggregation == "points" {
                        Text(draft.teamSize == 1
                             ? tr("One athlete from each club", "Én utøver fra hver klubb")
                             : tr("\(draft.teamSize) athletes from each club", "\(draft.teamSize) utøvere fra hver klubb"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            }
        }
    }

    /// One against one is counted in duels, everything else in athletes.
    private func sizeText(_ size: Int) -> String {
        guard draft.aggregation == "points" else {
            return tr("\(size) from each club", "\(size) fra hver klubb")
        }
        return size == 1 ? tr("1 duel", "1 duell") : tr("\(size) duels", "\(size) dueller")
    }

    private var coachCard: some View {
        ATHLTHClubSectionCard(title: tr("Who is the coach?", "Hvem er trener?")) {
            Button { choosingCoach = true } label: {
                HStack(spacing: 12) {
                    if let coach = draft.coach, let profile = groups.profileCard(for: coach) {
                        SocialAvatar(profile: profile, size: 44)
                    } else {
                        Image(systemName: "clipboard")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHPlanDesign.ink.opacity(0.06), in: Circle())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(draft.coach.map { groups.profileCard(for: $0)?.resolvedName ?? tr("Club member", "Klubbmedlem") }
                             ?? tr("Choose a coach", "Velg trener"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(draft.coach == nil
                             ? tr("Optional. The club's own coach is used otherwise.", "Valgfritt. Ellers gjelder klubbens faste trener.")
                             : tr("Picks your team for this match", "Tar ut laget deres til oppgjøret"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(draft.source == nil)
        }
    }

    private func scoringRow(_ value: String, _ title: String, _ detail: String) -> some View {
        Button { draft.count(by: value) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: draft.aggregation == value ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(draft.aggregation == value ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.ink.opacity(0.2))
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(draft.aggregation == value ? .isSelected : [])
    }

    // MARK: More

    private var moreCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) { showsMore.toggle() }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("More options", "Flere valg"))
                            .font(.system(.title3, design: .serif).weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(tr("Type, deadlines and rules", "Type, frister og regler"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .rotationEffect(.degrees(showsMore ? 180 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showsMore ? tr("Open", "Åpen") : tr("Closed", "Lukket"))
            if showsMore {
                AnyView(formatOptions)
                Divider()
                AnyView(deadlineOptions)
                Divider()
                AnyView(shortTeamOptions)
                Divider()
                AnyView(ruleOptions)
            }
        }
        .font(.subheadline)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    private func optionRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).foregroundStyle(ATHLTHPlanDesign.ink)
            Spacer(minLength: 8)
            content().labelsHidden().pickerStyle(.menu)
        }
        .frame(minHeight: 44)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var formatOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            optionRow(tr("Type", "Type")) {
                Picker(tr("Type", "Type"), selection: $draft.format) {
                    Text(tr("Team match", "Lagoppgjør")).tag("team")
                    Text(tr("League", "Liga")).tag("league")
                    Text("Cup").tag("cup")
                }
            }
            if draft.format != "team" {
                note(tr("A league or cup is only an agreement for now. It does not start by itself.",
                        "Liga og cup er foreløpig bare en avtale. De starter ikke av seg selv."))
            }
        }
    }

    private var deadlineOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(tr("Set the deadlines yourself", "Sett fristene selv"), isOn: Binding(
                get: { draft.ownDeadlines },
                set: { isOn in
                    if isOn {
                        let now = Date()
                        draft.ownRegistration = draft.registration(now: now)
                        draft.ownLineup = draft.lineup(now: now)
                    }
                    draft.ownDeadlines = isOn
                }
            ))
            if draft.ownDeadlines {
                DatePicker(tr("Sign-up closes", "Påmeldingen stenger"), selection: $draft.ownRegistration)
                DatePicker(tr("Teams ready", "Lagene er klare"), selection: $draft.ownLineup)
            }
            optionRow(tr("Who picks the team?", "Hvem velger laget?")) {
                Picker(tr("Who picks the team?", "Hvem velger laget?"), selection: $draft.selectionMode) {
                    Text(tr("The coach", "Treneren")).tag("manual")
                    Text(tr("Automatic", "Automatisk")).tag("automatic")
                }
            }
            if draft.selectionMode == "automatic" {
                note(tr("Only athletes who have agreed to it are picked automatically.",
                        "Bare utøvere som har sagt ja til det, velges automatisk."))
            }
        }
    }

    private var shortTeamOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            optionRow(tr("If a team is short", "Hvis et lag ikke blir fullt")) {
                Picker(tr("If a team is short", "Hvis et lag ikke blir fullt"), selection: $draft.shortTeamPolicy) {
                    Text(tr("Call it off", "Avlys")).tag("cancel")
                    Text(tr("Start anyway", "Start likevel")).tag("normal")
                    Text(tr("Start with a handicap", "Start med handicap")).tag("handicap")
                }
            }
            if draft.shortTeamPolicy != "cancel", draft.teamSize > 2 {
                Stepper(tr("At least \(min(draft.minimumTeamSize, draft.teamSize)) per team",
                           "Minst \(min(draft.minimumTeamSize, draft.teamSize)) per lag"),
                        value: $draft.minimumTeamSize, in: 2...max(2, draft.teamSize))
            }
            note(draft.shortTeamPolicy == "handicap"
                 ? tr("The total is scaled up to the agreed team size.",
                      "Samlet resultat regnes om til den avtalte lagstørrelsen.")
                 : draft.shortTeamPolicy == "normal"
                    ? tr("Only confirmed athletes count.", "Bare bekreftede utøvere teller.")
                    : tr("The match is called off if a team is not full by the deadline.",
                         "Oppgjøret avlyses hvis et lag ikke er fullt innen fristen."))
        }
    }

    @ViewBuilder
    private var ruleOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            if draft.aggregation == "points" {
                Toggle(tr("Yellow card for a missing result", "Gult kort for den som ikke leverer"), isOn: $draft.yellowCards)
                Toggle(tr("The captain counts double", "Kapteinen teller dobbelt"), isOn: $draft.captainDouble)
                optionRow(tr("Bonus for the best athlete", "Bonus til beste utøver")) {
                    Picker(tr("Bonus for the best athlete", "Bonus til beste utøver"), selection: $draft.mvpPoints) {
                        Text(tr("None", "Ingen")).tag(0)
                        ForEach(1...3, id: \.self) { points in Text(tr("+\(points) pts", "+\(points) p")).tag(points) }
                    }
                }
                if draft.yellowCards {
                    note(tr("A yellow card costs 1 point, or 2 for the captain.", "Gult kort koster 1 poeng, eller 2 for kapteinen."))
                }
            } else {
                optionRow(tr("Penalty for a missing result", "Straff for den som ikke leverer")) {
                    Picker(tr("Penalty for a missing result", "Straff for den som ikke leverer"), selection: $draft.absencePercent) {
                        Text(tr("None", "Ingen")).tag(0)
                        ForEach([1, 2, 5, 10, 15, 20, 25], id: \.self) { percent in Text("\(percent) %").tag(percent) }
                    }
                }
                if draft.absencePercent > 0 {
                    note(tr("The team result gets \(draft.absencePercent)% worse for each absent athlete, double for the captain.",
                            "Lagets resultat blir \(draft.absencePercent) % dårligere for hver som mangler, dobbelt for kapteinen."))
                }
            }
        }
    }

    // MARK: Sending

    private var summaryCard: some View {
        ATHLTHClubSectionCard(title: tr("This is what you send", "Dette sender dere")) {
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var summary: String {
        let own = sourceClub?.name ?? "", other = opponent?.name ?? ""
        let names = ([draft.measurement.name] + draft.extraRounds.map(\.resolvedTitle)).filter { !$0.isEmpty }
        let what = names.formatted(.list(type: .and))
        let count: String
        switch draft.aggregation {
        case "total": count = tr("All results on the team are added together.", "Alle resultatene på laget legges sammen.")
        case "best": count = tr("The best result on each team counts.", "Det beste resultatet på hvert lag teller.")
        case "points": count = tr("Athletes meet one against one.", "Utøverne møtes én mot én.")
        default: count = tr("The team average counts.", "Snittet av laget teller.")
        }
        let intro = what.isEmpty
            ? tr("\(own) challenges \(other).", "\(own) utfordrer \(other).")
            : tr("\(own) challenges \(other): \(what).", "\(own) utfordrer \(other): \(what).")
        let size = draft.aggregation == "points" && draft.teamSize == 1
            ? tr("One athlete from each club. ", "Én utøver fra hver klubb. ")
            : tr("\(draft.teamSize) from each club. ", "\(draft.teamSize) fra hver klubb. ")
        return intro + " " + size + count + " "
            + tr("It starts \(moment(draft.startsAt)). \(other) must approve before \(moment(draft.registration(now: Date()))).",
                 "Det starter \(moment(draft.startsAt)). \(other) må godkjenne før \(moment(draft.registration(now: Date()))).")
    }

    private var hint: String? {
        switch draft.missing() {
        case .club: return tr("Choose a club where you are owner, admin or coach.", "Velg en klubb der du er eier, admin eller trener.")
        case .opponent: return tr("Choose the club you want to meet", "Velg klubben dere vil møte")
        case .measurement: return tr("Add an exercise", "Legg til en øvelse")
        case .title: return tr("The name must have 3 to 80 characters", "Navnet må ha 3 til 80 tegn")
        case .dates: return tr("Check the times: sign-up, teams, start, end", "Sjekk tidene: påmelding, lag, start og slutt")
        case .rounds: return tr("Fill in every exercise, one after the other", "Fyll ut alle øvelsene, den ene etter den andre")
        case nil: return nil
        }
    }

    private var sendBar: some View {
        VStack(spacing: 8) {
            if let message = error ?? hint {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .multilineTextAlignment(.center)
            }
            Button { Task { await send() } } label: {
                ATHLTHClubCapsuleLabel(title: saving ? tr("Sending…", "Sender …") : tr("Send challenge", "Send utfordring"),
                                       symbol: "paperplane.fill")
            }
            .buttonStyle(.plain)
            .disabled(saving || hint != nil)
            .opacity(saving || hint != nil ? 0.45 : 1)
            .accessibilityIdentifier("athlth-club-challenge-send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    @MainActor
    private func send() async {
        guard !saving, let source = draft.source, manageable.contains(where: { $0.id == source }),
              let entries = draft.parameters(title: suggestedTitle), let first = entries.first else { return }
        saving = true
        error = nil
        let account = session.profile.userID, coach = draft.coach
        defer { saving = false }
        do {
            if entries.count > 1 {
                let series: UUID = try await SupabaseEnvironment.client.rpc("arena_propose_club_series",
                    params: ATHLTHClubSeriesParams(p_title: suggestedTitle, p_rounds: entries)).execute().value
                await attachSeries(series, entries: entries, measurements: [draft.measurement] + draft.extraRounds.map(\.measurement))
                // The challenge is sent either way. The coach can be set in the lobby.
                if let coach { try? await ATHLTHClubCoachService.setCoach(coach, club: source, series: series) }
            } else {
                let match: UUID = try await SupabaseEnvironment.client.rpc("arena_propose_club_match_v6",
                    params: first).execute().value
                await attach(match, draft.measurement)
                if let coach { try? await ATHLTHClubCoachService.setMatchCoach(coach, club: source, match: match) }
            }
            guard session.profile.userID == account else { return }
            onSent()
            dismiss()
        } catch {
            guard session.profile.userID == account else { return }
            self.error = "\(error)".contains("Resolve the existing proposal first")
                ? tr("You already have an unanswered challenge with this club. Answer or withdraw it first.",
                     "Dere har allerede en ubesvart utfordring med denne klubben. Svar på den eller trekk den først.")
                : tr("The challenge could not be sent. Check the connection and try again.",
                     "Kunne ikke sende utfordringen. Sjekk nettet og prøv igjen.")
        }
    }

    /// Route and format stay on the agreement. The measured result is unchanged.
    private func attach(_ match: UUID, _ item: ATHLTHClubMeasurement) async {
        guard item.routeID != nil || item.formatKind != nil else { return }
        struct Params: Encodable {
            let p_match: UUID
            let p_course: UUID?
            let p_course_name: String?
            let p_format_kind: String?
        }
        try? await SupabaseEnvironment.client.rpc("arena_set_club_match_detail", params: Params(
            p_match: match, p_course: item.routeID,
            p_course_name: item.routeName.isEmpty ? nil : String(item.routeName.prefix(120)),
            p_format_kind: item.formatKind)).execute()
    }

    private func attachSeries(_ series: UUID, entries: [ATHLTHClubMatchCreateParams],
                              measurements: [ATHLTHClubMeasurement]) async {
        struct Row: Decodable { let id: UUID; let title: String }
        let rows: [Row] = (try? await SupabaseEnvironment.client.from("arena_club_match_proposals")
            .select("id,title").eq("series_id", value: series).execute().value) ?? []
        var used = Set<UUID>()
        for (entry, item) in zip(entries, measurements) {
            guard let row = rows.first(where: { $0.title == entry.p_title && used.insert($0.id).inserted }) else { continue }
            await attach(row.id, item)
        }
    }
}

/// Opens the challenge on its own, straight from the club's page. The club's
/// matches follow only when a challenge was sent.
struct ATHLTHClubChallengeFlow: ViewModifier {
    /// Nil when the club is chosen in the challenge itself.
    let clubID: UUID?
    @Binding var isPresented: Bool
    @State private var sent = false
    @State private var showsMatches = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isPresented, onDismiss: {
                guard sent else { return }
                sent = false
                showsMatches = true
            }) {
                ATHLTHClubChallengeView(initialClubID: clubID) { sent = true }
            }
            .navigationDestination(isPresented: $showsMatches) {
                ATHLTHClubMatchHubView(initialClubID: clubID)
            }
    }
}

// MARK: - Opponent

/// Friendly clubs and rivals first, then the others.
struct ATHLTHClubOpponentPicker: View {
    let excluded: Set<UUID>
    /// The club whose friends and rivals are suggested.
    let circleOf: UUID?
    var title: String? = nil
    let onSelect: (CommunityGroupRecord) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    @State private var search = ""
    @State private var searching = false
    @State private var circle = ATHLTHClubCircle()

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var clubs: [CommunityGroupRecord] {
        var seen = excluded.union(circle.ids)
        return (groups.groups + groups.searchResults).filter {
            seen.insert($0.id).inserted &&
                ATHLTHCommunityDiscoveryPolicy.matches(search, in: [$0.name, $0.locationName])
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ATHLTHLibrarySearchField(text: $search, englishPlaceholder: "Club or place",
                                             norwegianPlaceholder: "Klubb eller sted")
                    if searching { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(ATHLTHClubCircle.Kind.allCases) { kind in suggestions(kind) }
                    if hasSuggestions && !clubs.isEmpty { heading(tr("Other clubs", "Andre klubber")) }
                    ForEach(clubs) { club in row(club) }
                    if clubs.isEmpty && !searching && !hasSuggestions {
                        ContentUnavailableView(
                            search.isEmpty ? tr("Find a club", "Finn en klubb") : tr("No clubs found", "Fant ingen klubber"),
                            systemImage: "shield",
                            description: Text(tr("Search by club name or place. Private clubs also show up in the search.",
                                                 "Søk på klubbnavn eller sted. Private klubber dukker også opp i søket."))
                        )
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(title ?? tr("Choose opponent", "Velg motstander"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
        }
        .task(id: search) {
            guard search.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else { searching = false; return }
            searching = true
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            await groups.search(search)
            if !Task.isCancelled { searching = false }
        }
        .task(id: circleOf) {
            guard let circleOf else { return }
            // Without the list, every club can still be found below.
            let found = try? await groups.clubCircle(of: circleOf)
            if let found, !Task.isCancelled { circle = found }
        }
    }

    private func suggested(_ kind: ATHLTHClubCircle.Kind) -> [CommunityGroupRecord] {
        circle.matching(kind, search: search, excluding: excluded)
    }

    private var hasSuggestions: Bool {
        ATHLTHClubCircle.Kind.allCases.contains { !suggested($0).isEmpty }
    }

    @ViewBuilder
    private func suggestions(_ kind: ATHLTHClubCircle.Kind) -> some View {
        let found = suggested(kind)
        if !found.isEmpty {
            heading(kind.title)
            ForEach(found) { club in row(club) }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ club: CommunityGroupRecord) -> some View {
        Button {
            onSelect(club)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                ATHLTHClubCrest(imageURL: club.imageURL, themeKey: club.themeKey, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(club.name)
                        .font(.system(.headline, design: .serif))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    if !club.placeLine.isEmpty {
                        Text(club.placeLine)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(12)
            .athlthPlanCard(radius: 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - The same exercise choices as a normal competition

/// Library, running, walking, sprint, formats, routes and the usual exercises.
struct ATHLTHClubCompetitionExerciseMenu: View {
    let selected: ATHLTHClubMeasurement
    let onPick: (ATHLTHClubMeasurement) -> Void

    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @State private var library: Library?
    @State private var showingCardio = false
    @State private var showingRoute = false
    @State private var showingFormats = false
    @State private var routeActivity: WorkoutKind = .running
    @State private var pendingRoute: TrainingRoute?
    @State private var pendingFormat: WorkoutBlockGroupKind?
    @State private var cardioEdit: ATHLTHCompetitionCardioEdit?
    @State private var cardioError: String?
    @State private var saving = false

    private enum Library: String, Identifiable {
        case all, presets
        var id: String { rawValue }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if selected.isComplete {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selected.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(selected.kindTitle)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .athlthPlanCard(radius: 18)
            }
            if saving {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            VStack(spacing: 0) {
                row(tr("Exercise library", "Øvelsesbibliotek"), symbol: "books.vertical",
                    detail: tr("All exercises, with filters", "Alle øvelser, med filtre")) { library = .all }
                divider
                row(tr("Running and walking", "Løping og gange"), symbol: "figure.run",
                    detail: tr("Distance, time or treadmill", "Distanse, tid eller tredemølle")) {
                    pendingFormat = nil
                    showingCardio = true
                }
                divider
                row("Sprint", symbol: "bolt",
                    detail: tr("Fastest time. Starts at 100 m.", "Raskest tid. Starter på 100 m.")) {
                    pendingFormat = nil
                    store(ATHLTHCompetitionCardioTarget(activity: .running, treadmill: false, metric: .distance, value: 100))
                }
                divider
                row(tr("Preset exercises", "Ferdige øvelser"), symbol: "checkmark.seal",
                    detail: tr("The most common competition exercises", "De vanligste konkurranseøvelsene")) { library = .presets }
                divider
                row("Format", symbol: "square.stack.3d.up",
                    detail: tr("Intervals, circuit or most reps for time", "Intervaller, sirkel eller flest repetisjoner på tid")) {
                    showingFormats = true
                }
                divider
                row(tr("Route", "Rute"), symbol: "point.topleft.down.curvedto.point.bottomright.up",
                    detail: tr("A saved route, walked or run. Fastest time.", "En lagret rute, gått eller løpt. Raskest tid.")) {
                    showingRoute = true
                }
            }
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(ATHLTHPlanDesign.ink.opacity(0.08), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
            .disabled(saving)
            .opacity(saving ? 0.5 : 1)
        }
        .sheet(item: $library, onDismiss: { pendingFormat = nil }) { mode in
            ATHLTHCompetitionExercisePicker(
                allowed: mode == .presets ? [.strength] : [.strength, .running, .walking],
                selected: [], templatesOnly: false, curatedPresets: mode == .presets,
                allowsHoldDrafts: false,
                onLibraryCardio: mode == .presets ? nil : { activity, choice in
                    library = nil
                    guard choice != .incline else {
                        cardioError = tr("Incline can be saved as a competition draft. A club challenge cannot send it yet.",
                                         "Stigning kan lagres som utkast i en konkurranse. En klubbutfordring kan ikke sende det ennå.")
                        return
                    }
                    openCardio(activity, choice: choice)
                }
            ) { item in
                let format = pendingFormat
                pendingFormat = nil
                library = nil
                var measurement = ATHLTHClubMeasurement(metric: item.metric == "weight" ? "weight" : "repetitions")
                measurement.exerciseID = item.id
                measurement.formatKind = format?.rawValue
                measurement.name = exerciseLibrary.entry(withID: item.id)
                    .map { exerciseLibrary.localizedExerciseName($0) } ?? item.name
                onPick(measurement)
            }
        }
        .sheet(isPresented: $showingCardio) {
            ATHLTHCompetitionCardioPicker(
                activities: [.running, .walking], activityOnly: false, start: nil, exerciseCount: 0,
                onQuickAdd: { activity, choice in
                    store(ATHLTHCompetitionCardioTarget(activity: activity, treadmill: choice == .treadmill))
                },
                onSetUp: { activity, choice in
                    guard choice != .incline else {
                        cardioError = tr("Incline can be saved as a competition draft. A club challenge cannot send it yet.",
                                         "Stigning kan lagres som utkast i en konkurranse. En klubbutfordring kan ikke sende det ennå.")
                        return
                    }
                    openCardio(activity, choice: choice)
                })
        }
        .modifier(ATHLTHCompetitionCardioEditing(edit: $cardioEdit, error: $cardioError) { _, target in
            store(target)
        })
        .sheet(isPresented: $showingFormats) {
            NavigationStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(ATHLTHWorkoutFormatCatalogue.kinds(allowsStrength: true), id: \.self) { kind in
                            ATHLTHWorkoutFormatRow(kind: kind) {
                                pendingFormat = kind
                                showingFormats = false
                                if kind == .intervals { showingCardio = true } else { library = .all }
                            }
                        }
                    }
                    .padding(16)
                }
                .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                .navigationTitle("Format")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Close", "Lukk")) { showingFormats = false }
                    }
                }
            }
        }
        .sheet(isPresented: $showingRoute) {
            NavigationStack {
                SavedRoutesView(
                    selectionTitle: tr("Competition route", "Konkurranserute"),
                    onSelect: { route in
                        showingRoute = false
                        let meters = max(50, Int((route.distanceKilometers * 1_000).rounded()))
                        pendingRoute = route
                        store(ATHLTHCompetitionCardioTarget(
                            activity: routeActivity == .walking ? .walking : .running,
                            treadmill: false, metric: .distance, value: meters))
                    },
                    quickStartActivity: routeActivity)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Close", "Lukk")) { showingRoute = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(routeActivity == .walking ? tr("Walk", "Gå") : tr("Run", "Løp")) {
                            routeActivity = routeActivity == .walking ? .running : .walking
                        }
                    }
                }
            }
        }
    }

    private func openCardio(_ activity: ATHLTHTournamentActivity, choice: ATHLTHCardioChoice) {
        cardioEdit = ATHLTHCompetitionCardioEdit(id: UUID(), target: ATHLTHCompetitionCardioTarget(
            activity: activity, treadmill: choice == .treadmill,
            metric: .duration, value: ATHLTHCompetitionCardioTarget.defaultSeconds))
    }

    /// The server keeps a running or walking target as the same activity template a competition uses.
    private func store(_ target: ATHLTHCompetitionCardioTarget) {
        guard !saving, target.isValid else { return }
        let route = pendingRoute
        let format = pendingFormat
        pendingRoute = nil
        pendingFormat = nil
        saving = true
        Task {
            defer { saving = false }
            do {
                let item = try await ATHLTHTournamentLobbyCloudService().competitionCardioTarget(target)
                var measurement = ATHLTHClubMeasurement(metric: target.metric == .distance ? "time" : "distance")
                measurement.templateID = item.id
                measurement.formatKind = format?.rawValue
                if let route {
                    measurement.routeID = route.id
                    measurement.routeName = String(route.title.prefix(120))
                    measurement.name = measurement.routeName
                } else {
                    measurement.name = item.name
                }
                onPick(measurement)
            } catch {
                cardioError = tr("Check your connection and try again.", "Sjekk nettet og prøv igjen.")
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(ATHLTHPlanDesign.ink.opacity(0.08)).frame(height: 0.7).padding(.leading, 66)
    }

    private func row(_ title: String, symbol: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 40, height: 40)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk.opacity(0.7))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title + ". " + detail)
    }
}

// MARK: - Measurement

enum ATHLTHClubExerciseChoice {
    /// The kinds of exercise a club match can be held in.
    static let categories = ["strength", "core", "strength-endurance", "carry", "conditioning"]
}

/// Fastest, longest, most or heaviest, and then in what.
struct ATHLTHClubMeasurementEditor: View {
    @Binding var measurement: ATHLTHClubMeasurement
    @State private var templates: [ATHLTHClubArenaTemplate] = []
    @State private var failed = false
    @State private var retry = 0
    @State private var choosingExercise = false
    @State private var cardioEdit: ATHLTHCompetitionCardioEdit?
    @State private var cardioError: String?
    @State private var savingCardio = false
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private struct Kind: Identifiable {
        let metric: String
        let symbol: String
        let title: String
        let detail: String
        var id: String { metric }
    }

    private var kinds: [Kind] {
        [Kind(metric: "time", symbol: "stopwatch", title: tr("Fastest", "Raskest"), detail: tr("Same distance", "Samme distanse")),
         Kind(metric: "distance", symbol: "point.topleft.down.to.point.bottomright.curvepath",
              title: tr("Farthest", "Lengst"), detail: tr("Same time", "Samme tid")),
         Kind(metric: "repetitions", symbol: "repeat", title: tr("Most", "Flest"), detail: tr("Repetitions", "Repetisjoner")),
         Kind(metric: "weight", symbol: "scalemass", title: tr("Heaviest", "Tyngst"), detail: tr("One lift", "Ett løft"))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(kinds) { kindButton($0) }
            }
            if measurement.usesTemplate {
                templateMenu
            } else {
                exerciseButton
                if measurement.metric == "weight" { weightOptions }
            }
        }
        .task(id: "\(measurement.metric)|\(retry)") { await loadTemplates() }
        .sheet(isPresented: $choosingExercise) {
            // The whole library from Train, without what has no result to compare.
            ATHLTHCompetitionExercisePicker(allowed: [.strength], selected: [], templatesOnly: false) { item in
                measurement.exerciseID = item.id
                measurement.name = exerciseLibrary.entry(withID: item.id)
                    .map { exerciseLibrary.localizedExerciseName($0) } ?? item.name
                choosingExercise = false
            }
        }
        .modifier(ATHLTHCompetitionCardioEditing(edit: $cardioEdit, error: $cardioError) { _, target in
            saveCardio(target)
        })
    }

    /// The athlete's own distance or time becomes something both clubs can use.
    private func saveCardio(_ target: ATHLTHCompetitionCardioTarget) {
        guard !savingCardio else { return }
        savingCardio = true
        Task {
            defer { savingCardio = false }
            do {
                let item = try await ATHLTHTournamentLobbyCloudService().competitionCardioTarget(target)
                measurement.change(to: target.metric == .distance ? "time" : "distance")
                measurement.templateID = item.id
                measurement.name = item.name
            } catch {
                cardioError = tr("Check your connection and try again.", "Sjekk nettet og prøv igjen.")
            }
        }
    }

    private func kindButton(_ kind: Kind) -> some View {
        let isSelected = measurement.metric == kind.metric
        return Button { measurement.change(to: kind.metric) } label: {
            HStack(spacing: 10) {
                Image(systemName: kind.symbol)
                    .font(.headline)
                    .foregroundStyle(isSelected ? CommunityClubTheme.midnight.highlight : ATHLTHPlanDesign.accentInk)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.title).font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white : ATHLTHPlanDesign.ink)
                    Text(kind.detail).font(.caption)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.7) : ATHLTHPlanDesign.secondaryInk)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(isSelected ? CommunityClubTheme.midnight.forest : ATHLTHPlanDesign.ink.opacity(0.05),
                        in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func valueLabel(_ title: String, value: String, isChosen: Bool, symbol: String) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isChosen ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.accentInk)
                .multilineTextAlignment(.trailing)
            Image(systemName: symbol).font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .frame(minHeight: 46)
        .contentShape(.rect)
    }

    @ViewBuilder
    private var templateMenu: some View {
        let title = measurement.metric == "time" ? tr("Distance", "Distanse") : tr("Duration", "Varighet")
        if failed {
            Button { retry += 1 } label: {
                valueLabel(title, value: tr("Could not load. Try again", "Kunne ikke hente. Prøv igjen"),
                           isChosen: false, symbol: "arrow.clockwise")
            }
            .buttonStyle(.plain)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
                if templates.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                }
                // An own distance or time is not among the ready-made ones.
                if let id = measurement.templateID, !templates.isEmpty, !templates.contains(where: { $0.id == id }) {
                    templateRow(ATHLTHClubArenaTemplate(id: id, title: measurement.name))
                    Divider()
                }
                ForEach(templates) { item in
                    if item.id != templates.first?.id { Divider() }
                    templateRow(item)
                }
                Text(measurement.metric == "time"
                     ? tr("Your own distance", "Egen distanse") : tr("Your own time", "Egen varighet"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .padding(.top, 18)
                    .padding(.bottom, 4)
                ForEach([false, true], id: \.self) { walking in
                    ForEach([ATHLTHCardioChoice.ordinary, .treadmill]) { choice in
                        cardioRow(choice, walking: walking)
                        if !(walking && choice == .treadmill) { Divider() }
                    }
                }
            }
        }
    }

    /// Running and walking from the library, with a distance or time of your own.
    private func cardioRow(_ choice: ATHLTHCardioChoice, walking: Bool) -> some View {
        Button {
            let isDistance = measurement.metric == "time"
            cardioEdit = ATHLTHCompetitionCardioEdit(id: UUID(), target: ATHLTHCompetitionCardioTarget(
                activity: walking ? .walking : .running, treadmill: choice == .treadmill,
                metric: isDistance ? .distance : .duration, value: isDistance ? 5_000 : 1_800))
        } label: {
            HStack(spacing: 12) {
                Image(systemName: choice.symbol(walking: walking))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(choice.title(walking: walking))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 8)
                Image(systemName: "plus.circle")
                    .font(.title3)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(savingCardio)
    }

    private func templateRow(_ item: ATHLTHClubArenaTemplate) -> some View {
        let isChosen = item.id == measurement.templateID
        return Button { choose(item) } label: {
            HStack(spacing: 12) {
                Text(item.title)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isChosen ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.ink.opacity(0.2))
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func choose(_ item: ATHLTHClubArenaTemplate) {
        measurement.templateID = item.id
        measurement.name = item.title
    }

    private var exerciseButton: some View {
        Button { choosingExercise = true } label: {
            valueLabel(tr("Exercise", "Øvelse"),
                       value: measurement.exerciseID == nil ? tr("Choose from the library", "Velg fra biblioteket") : measurement.name,
                       isChosen: measurement.exerciseID != nil, symbol: "chevron.right")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-club-challenge-exercise")
    }

    private var weightOptions: some View {
        VStack(spacing: 4) {
            Stepper(measurement.weightReps == 1
                    ? tr("1 repetition", "1 repetisjon")
                    : tr("\(measurement.weightReps) repetitions", "\(measurement.weightReps) repetisjoner"),
                    value: $measurement.weightReps, in: 1...100)
                .frame(minHeight: 44)
            HStack {
                Text(tr("The weight is", "Vekten er"))
                Spacer()
                Picker(tr("The weight is", "Vekten er"), selection: $measurement.weightBasis) {
                    Text(tr("Total weight", "Totalvekt")).tag("totalKilograms")
                    Text(tr("Per hand", "Per hånd")).tag("kilogramsPerHand")
                    Text(tr("Weight stack", "Vektmagasin")).tag("machineStackKilograms")
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            .frame(minHeight: 44)
        }
        .font(.subheadline)
        .foregroundStyle(ATHLTHPlanDesign.ink)
    }

    private func loadTemplates() async {
        guard measurement.usesTemplate else { templates = []; failed = false; return }
        let metric = measurement.metric
        templates = []
        do {
            let rows: [ATHLTHClubArenaTemplate] = try await SupabaseEnvironment.client
                .from("athlth_tournament_activity_templates").select("id,title")
                .eq("is_active", value: true).eq("metric", value: metric == "time" ? "distance" : "duration")
                // Targets that others have chosen are not ready-made ones.
                .filter("slug", operator: "not.like", value: "custom-%")
                .order("title").limit(100).execute().value
            guard !Task.isCancelled, metric == measurement.metric else { return }
            templates = rows.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            failed = false
        } catch {
            guard !Task.isCancelled else { return }
            templates = []; failed = true
        }
    }
}
