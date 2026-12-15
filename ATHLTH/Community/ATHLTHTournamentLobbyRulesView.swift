import SwiftUI

/// Rules stay visible before and after the tournament begins. Under group
/// governance, all accepted athletes can offer alternatives and pick one
/// proposal. An absolute majority is required, not a plurality.
struct ATHLTHTournamentLobbyRulesView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let tournament: ATHLTHTournamentRemote
    let entries: [ATHLTHTournamentRemoteEntry]
    let names: [UUID: String]
    let onChange: @MainActor () async -> Void

    @State private var proposals: [ATHLTHTournamentRuleProposalRemote] = []
    @State private var scoredCandidates: [ATHLTHTournamentExerciseCandidateRemote] = []
    @State private var scoredNames: [UUID: String] = [:]
    @State private var scoredMetrics: [UUID: String] = [:]
    @State private var votes: [ATHLTHTournamentRuleVoteRemote] = []
    @State private var showingProposal = false
    @State private var busy = false
    @State private var errorMessage: String?
    private let cloud = ATHLTHTournamentLobbyCloudService()

    private var isAccepted: Bool {
        entries.contains {
            $0.userID == session.profile.userID &&
            $0.response == "accepted" && $0.removedAt == nil
        }
    }
    private var acceptedCount: Int {
        entries.filter { $0.response == "accepted" && $0.removedAt == nil }.count
    }
    private var pendingCount: Int {
        entries.filter { $0.response == "invited" && $0.removedAt == nil }.count
    }
    private var votedFor: UUID? {
        votes.first { $0.voterID == session.profile.userID }?.proposalID
    }
    private func ruleLine(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.caption.weight(.semibold))
            Text(value).font(.caption).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ATHLTHArenaV3Style.secondary)
    }

    private var rulesLocked: Bool { tournament.rulesConfirmedAt != nil }
    private var acknowledged: Bool {
        entries.first { $0.userID == session.profile.userID }?
            .agreedRuleVersion == tournament.ruleVersion
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Konkurranseregler")
                    .font(.system(size: 24, weight: .regular, design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                if rulesLocked {
                    Label("Godkjent", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
            }

            VStack(alignment: .leading, spacing: 13) {
                Label(tournament.rulesAuthority == .owner
                    ? "Arrangøren bestemmer" : "Gruppen bestemmer",
                    systemImage: tournament.rulesAuthority == .owner
                       ? "person.crop.circle" : "person.3")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)

                Text("Tillatte aktiviteter")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                FlowLayoutActivityBadges(activities: tournament.allowedActivities)
                if tournament.allowedActivities.contains(.strength) {
                    Label("Manuell registrering · bygger på tillit. Ingen automatisk verifisering.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                if tournament.raceRules.scoringMode != nil {
                    Label("Resultatene deles først når alle har levert øvelsen.", systemImage: "lock")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    Label(tournament.raceRules.scoringSummary, systemImage: "chart.bar").font(.subheadline.weight(.medium))
                    if let hours = tournament.raceRules.reviewHours {
                        Text("Godkjenningsfrist: \(hours) timer. Ubestridte resultater godkjennes automatisk etter fristen, ikke som sensorverifiserte målinger.").font(.caption)
                    }
                    ForEach(entries.filter { tournament.raceRules.handicap(for: $0.userID) > 0 }, id: \.userID) { athlete in
                        Text("Handicap: " + (names[athlete.userID] ?? "Utøver") + " · " + String(tournament.raceRules.handicap(for: athlete.userID)) + " %").font(.caption)
                    }
                    ForEach(scoredCandidates.filter { $0.selectedPosition != nil }.sorted { ($0.selectedPosition ?? 0) < ($1.selectedPosition ?? 0) }) { item in
                        let metric = scoredMetrics[item.lookupID] ?? "repetitions"
                        let unit = metric == "duration" ? "m" : metric == "distance" || metric == "time" ? "sek" : "repetisjoner"
                        let rule = tournament.raceRules.manualStrengthRule(libraryID: item.exerciseID)
                        VStack(alignment: .leading, spacing: 5) {
                            ATHLTHWorkoutMovementHeader(
                                title: scoredNames[item.lookupID] ?? "Konkurranseøvelse",
                                detail: rule?.manualRuleSummary ?? tournament.raceRules.goal(for: item.lookupID).map { $0.formatted() + " " + unit } ?? "",
                                entry: item.exerciseID.flatMap { exerciseLibrary.entry(withID: $0) },
                                symbol: item.exerciseID == nil ? "figure.mixed.cardio" : "dumbbell",
                                status: "\(tournament.raceRules.weight(for: item.lookupID))×")
                            if let details = rule?.executionRules, !details.isEmpty {
                                Text(details).font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                            }
                        }.padding(8).athlthWorkoutMovementSurface()
                    }
                }

                Divider().opacity(0.5)
                HStack(spacing: 12) {
                    compactValue("Ny øvelse",
                        ATHLTHTournamentCadence.title(for: tournament.cadenceDays))
                    compactValue("Gjennomføringstid",
                        ATHLTHTournamentCadence.window(tournament.completionHours))
                }

                Divider().opacity(0.5)
                HStack(spacing: 12) {
                    compactValue("Øvelser",
                        tournament.rotationMode.title)
                    if tournament.raceRules.scoringMode != nil && tournament.singleEventMode {
                        compactValue("Øvelsespoeng", tournament.raceRules.scoringSummary)
                    } else {
                        compactValue(tournament.raceRules.scoringMode != nil ? "Tabellpoeng" : "Poeng",
                            "\(tournament.winPoints) seier · \(tournament.drawPoints) uavgjort")
                    }
                }
                if !tournament.restWeekdays.isEmpty {
                    Text("Hviledager: " +
                         tournament.restWeekdays.compactMap { day in
                            (1...7).contains(day) ? ["Man","Tir","Ons","Tor","Fre","Lør","Søn"][day-1] : nil
                         }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                Divider().opacity(0.5)
                VStack(alignment: .leading, spacing: 8) {
                    Label(
                        tournament.startMode == "when_ready"
                            ? "Starter automatisk når alle har godkjent og trykket Klar"
                            : tournament.startMode == "scheduled"
                            ? "Starter ved avtalt tidspunkt når alle er klare"
                            : "Arrangøren starter manuelt når alle er klare",
                        systemImage: "checkmark.circle"
                    )
                    if tournament.requiredEnvironment != "any" {
                        Label("Tillatt treningsmiljø: " + (ATHLTHCompetitionEnvironment(rawValue: tournament.requiredEnvironment)?.title ?? "Ukjent"),
                              systemImage: "checkmark.shield")
                    }
                    if let place = tournament.meetingPlace, !place.isEmpty {
                        Label("Møtepunkt: " + place,
                              systemImage: "mappin.and.ellipse")
                    }
                    Label(
                        tournament.plannedStartsAt.map {
                            "Tidligste start: " + $0.formatted(
                                date: .abbreviated, time: .shortened
                            )
                        } ?? "Start når invitasjoner og regler er godkjent",
                        systemImage: "calendar"
                    )
                    if let end = tournament.raceRules.endDate {
                        Label("Slutt: " + end.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar.badge.clock")
                    }
                    if !tournament.singleEventMode || tournament.raceRules.exerciseScoringVersion == 2 {
                    Label(
                        tournament.releaseMode == "all_at_start"
                            ? "Alle øvelser tilgjengelig fra start"
                            : tournament.releaseMode == "everyone_finished"
                            ? "Neste øvelse: når alle er ferdige"
                            : "Neste øvelse: hver \(tournament.releaseEvery) " +
                                (tournament.releaseUnit == "month" ? "måned(er)"
                                : tournament.releaseUnit == "day" ? "dag(er)"
                                : tournament.releaseUnit == "hour" ? "time(r)"
                                : "minutt(er)"),
                        systemImage: "arrow.forward.circle"
                    )
                    Label(
                        "Frist per øvelse: \(tournament.completionHours) timer · " +
                        "ikke gjennomført: 0 poeng",
                        systemImage: "clock.badge.exclamationmark"
                    )
                    } else {
                        Label("Alle øvelser i samme konkurranse", systemImage: "list.bullet")
                    }
                    Label("Invitasjoner: svar innen \(tournament.invitationDays) dager",
                          systemImage: "clock")
                    Label(tournament.unansweredPolicy == "continue"
                          ? "Ubesvarte: start uten dem som ikke godtar"
                          : tournament.unansweredPolicy == "replace"
                          ? "Ubesvarte: tid til å finne erstatter"
                          : "Ubesvarte: konkurransen avlyses",
                          systemImage: "person.crop.circle.badge.questionmark")
                    Label(tournament.allowFeedPost
                          ? "Etter avslutning: arrangøren kan dele resultatet i vennefeeden"
                          : "Etter avslutning: deling i feed er ikke tillatt",
                          systemImage: "square.and.arrow.up")
                    Label(
                        tournament.invitationPermission == "admin"
                            ? "Invitasjoner: kun arrangør"
                            : "Invitasjoner: godkjente deltakere",
                        systemImage: "person.badge.plus"
                    )
                    Label(
                        tournament.joinApproval == "open"
                            ? "Nye deltakere: ingen ekstra godkjenning"
                            : tournament.joinApproval == "participants"
                                ? "Nye deltakere: alle må godkjenne"
                                : "Nye deltakere: kun admin godkjenner",
                        systemImage: "person.crop.circle.badge.checkmark"
                    )
                }
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                if !tournament.allowedActions.isEmpty ||
                    !tournament.prohibitedActions.isEmpty ||
                    !tournament.prizeFirst.isEmpty ||
                    !tournament.prizeSecond.isEmpty ||
                    !tournament.prizeThird.isEmpty ||
                    !tournament.loserConsequence.isEmpty {
                    Divider().opacity(0.5)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Tilleggsavtaler")
                            .font(.subheadline.weight(.semibold))
                        if !tournament.allowedActions.isEmpty {
                            ruleLine("Tillatt", tournament.allowedActions)
                        }
                        if !tournament.prohibitedActions.isEmpty {
                            ruleLine("Ikke tillatt", tournament.prohibitedActions)
                        }
                        if !tournament.prizeFirst.isEmpty {
                            ruleLine("1. plass", tournament.prizeFirst)
                        }
                        if !tournament.prizeSecond.isEmpty {
                            ruleLine("2. plass", tournament.prizeSecond)
                        }
                        if !tournament.prizeThird.isEmpty {
                            ruleLine("3. plass", tournament.prizeThird)
                        }
                        if !tournament.loserConsequence.isEmpty {
                            ruleLine("Avtale etter konkurransen", tournament.loserConsequence)
                        }
                        Text("Tilleggsavtalene er frivillige og krever deltakernes samtykke. ATHLTH administrerer ikke premier eller oppfølging.")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    Label(
                        "Dokumentasjon: motstanderen godkjenner resultatet",
                        systemImage: "checkmark.shield"
                    )
                    Label(
                        "Uteblivelse: walkover ved én manglende innsending",
                        systemImage: "clock.badge.exclamationmark"
                    )
                    Label(
                        "Begge uteblir: saken markeres omstridt; ingen tilfeldig vinner",
                        systemImage: "person.2.slash"
                    )
                    Label(
                        tournament.allowExtensions
                            ? "Fristutsettelser tillatt før endelig resultat"
                            : "Ingen fristutsettelser",
                        systemImage: "calendar.badge.clock"
                    )
                    Label(
                        tournament.publicResults
                            ? "Resultattabellen er offentlig · Lobbychat er privat"
                            : "Resultater kun for deltakere",
                        systemImage: "eye"
                    )
                }
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)

                if tournament.completionHours > tournament.cadenceDays * 24 {
                    Text("Noen øvelser vil overlappe. Du kan se alle fristene i oppgjørsvisningen.")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            .padding(16)
            .background(ATHLTHArenaV3Style.panel())

            if tournament.status == "inviting" && rulesLocked &&
               tournament.exerciseSelectionFinalizedAt != nil && isAccepted {
                Button {
                    Task {
                        busy=true
                        defer { busy=false }
                        do {
                            try await cloud.acceptFinalRules(
                                tournamentID: tournament.id
                            )
                            await onChange()
                            errorMessage=nil
                        } catch {
                            errorMessage=error.localizedDescription
                        }
                    }
                } label: {
                    Label(acknowledged
                          ? "Du har godkjent regelversjon \(tournament.ruleVersion)"
                          : "Jeg har lest og godkjenner alle reglene",
                          systemImage: acknowledged
                              ? "checkmark.seal.fill" : "checkmark.shield")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity,minHeight: 51)
                        .background(
                            ATHLTHArenaV3Style.ink,
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                }
                .disabled(acknowledged || busy)
                .opacity(acknowledged ? 0.75 : 1)
                Text("Godkjenn øvelser, frister, poengberegning og eventuelle tilleggsavtaler før du markerer deg klar.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }

            if tournament.rulesAuthority == .group && !rulesLocked &&
               tournament.status == "inviting" {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Velg konkurransereglene")
                        .font(.system(size: 21, weight: .regular, design: .serif))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    Text("Flertall kreves: minst \(acceptedCount / 2 + 1) av \(acceptedCount) godtatte deltakere. Hver deltaker kan stemme på ett alternativ.")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)

                    if pendingCount > 0 {
                        Label("Avventer svar fra \(pendingCount) inviterte før reglene kan låses.",
                              systemImage: "clock")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }

                    ForEach(proposals) { proposal in
                        proposalRow(proposal)
                    }

                    if isAccepted {
                        Button {
                            showingProposal = true
                        } label: {
                            Label("Foreslå et annet regelsett",
                                  systemImage: "plus.circle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                                .frame(maxWidth: .infinity, minHeight: 43)
                        }
                        .disabled(busy || proposals.count >= 16)
                    }
                }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .task(id: tournament.id) { await reload() }
        .fullScreenCover(isPresented: $showingProposal) {
            ATHLTHTournamentRuleProposalEditor(initial: tournament) { choice in
                try await cloud.proposeRules(
                    tournamentID: tournament.id,
                    activities: choice.activities,
                    cadenceDays: choice.cadenceDays,
                    completionHours: choice.completionHours,
                    rotation: choice.rotation,
                    restDays: choice.restDays,
                    proof: choice.proof,
                    winPoints: choice.winPoints,
                    drawPoints: choice.drawPoints,
                    publicResults: choice.publicResults,
                    allowExtensions: choice.allowExtensions
                )
                await reload()
                await onChange()
            }
        }
    }

    private func compactValue(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func proposalRow(_ proposal: ATHLTHTournamentRuleProposalRemote)
        -> some View {
        let votesFor = votes.filter { $0.proposalID == proposal.id }.count
        let mine = votedFor == proposal.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(names[proposal.proposerID] ?? "Arrangørens forslag")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(votesFor) stemmer")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            Text(proposal.allowedActivities.map(\.title).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            HStack {
                Text(ATHLTHTournamentCadence.title(for: proposal.cadenceDays))
                Text("·")
                Text(ATHLTHTournamentCadence.window(proposal.completionHours))
                Spacer()
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHArenaV3Style.ink)
            Text(proposal.rotationMode.title +
                 " · \(proposal.winPoints) poeng ved seier")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            if !proposal.restWeekdays.isEmpty {
                Text("Hviledager: " +
                     proposal.restWeekdays.map { String($0) }.joined(separator: ", "))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if isAccepted {
                Button {
                    Task { await vote(proposal.id) }
                } label: {
                    Label(mine ? "Din stemme" : "Stem på dette",
                          systemImage: mine ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
                .buttonStyle(.plain)
                .disabled(busy || mine)
            }
        }
        .padding(14)
        .background(ATHLTHArenaV3Style.panel())
    }

    @MainActor private func vote(_ proposalID: UUID) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await cloud.voteRules(proposalID: proposalID)
            await reload()
            await onChange()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func reload() async {
        do {
            async let available = cloud.ruleProposals(tournamentID: tournament.id)
            async let tallies = cloud.ruleVotes(tournamentID: tournament.id)
            proposals = try await available
            votes = try await tallies
            if tournament.raceRules.scoringMode != nil {
                let selected = try await cloud.candidates(tournamentID: tournament.id)
                scoredCandidates = selected
                scoredNames = try await cloud.candidateNames(selected)
                scoredMetrics = try await cloud.exerciseMetrics(ids: selected.map(\.lookupID))
            }
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct FlowLayoutActivityBadges: View {
    let activities: [ATHLTHTournamentActivity]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(activities) { activity in
                    Label(activity.title, systemImage: activity.symbol)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(ATHLTHArenaV3Style.cream, in: Capsule())
                }
            }
        }
    }
}

private struct ATHLTHTournamentRuleSelection {
    let activities: [ATHLTHTournamentActivity]
    let cadenceDays: Int
    let completionHours: Int
    let rotation: ATHLTHTournamentRotationMode
    let restDays: [Int]
    let proof: ATHLTHTournamentProofMode
    let winPoints: Int
    let drawPoints: Int
    let publicResults: Bool
    let allowExtensions: Bool
}

private struct ATHLTHTournamentRuleProposalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var activities: Set<ATHLTHTournamentActivity>
    @State private var cadenceDays: Int
    @State private var completionHours: Int
    @State private var rotation: ATHLTHTournamentRotationMode
    @State private var restDays: Set<Int>
    @State private var proof: ATHLTHTournamentProofMode
    @State private var winPoints: Int
    @State private var drawPoints: Int
    @State private var publicResults: Bool
    @State private var allowExtensions: Bool
    @State private var busy=false
    @State private var errorMessage: String?

    let onSubmit: @MainActor (ATHLTHTournamentRuleSelection) async throws -> Void

    init(initial: ATHLTHTournamentRemote,
         onSubmit: @escaping @MainActor
            (ATHLTHTournamentRuleSelection) async throws -> Void) {
        _activities=State(initialValue: Set(initial.allowedActivities))
        _cadenceDays=State(initialValue: initial.cadenceDays)
        _completionHours=State(initialValue: initial.completionHours)
        _rotation=State(initialValue: initial.rotationMode)
        _restDays=State(initialValue: Set(initial.restWeekdays))
        _proof=State(initialValue: initial.proofMode)
        _winPoints=State(initialValue: initial.winPoints)
        _drawPoints=State(initialValue: initial.drawPoints)
        _publicResults=State(initialValue: initial.publicResults)
        _allowExtensions=State(initialValue: initial.allowExtensions)
        self.onSubmit=onSubmit
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading,spacing: 18) {
                    ATHLTHTournamentRuleConfigurationSection(
                        activities: $activities,
                        authority: .constant(.group),
                        cadenceDays: $cadenceDays,
                        completionHours: $completionHours
                    )
                    ATHLTHTournamentAdvancedRulesSection(
                        rotation: $rotation,
                        restDays: $restDays,
                        winPoints: $winPoints,
                        drawPoints: $drawPoints,
                        allowExtensions: $allowExtensions,
                        publicResults: $publicResults,
                        proof: $proof
                    )
                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }
                    Button {
                        Task {
                            busy=true
                            defer { busy=false }
                            do {
                                try await onSubmit(ATHLTHTournamentRuleSelection(
                                    activities: Array(activities).sorted {
                                        $0.rawValue < $1.rawValue
                                    },
                                    cadenceDays: cadenceDays,
                                    completionHours: completionHours,
                                    rotation: rotation,
                                    restDays: Array(restDays).sorted(),
                                    proof: proof,
                                    winPoints: winPoints,
                                    drawPoints: drawPoints,
                                    publicResults: publicResults,
                                    allowExtensions: allowExtensions
                                ))
                                dismiss()
                            } catch {
                                errorMessage=error.localizedDescription
                            }
                        }
                    } label: {
                        Text("Send regelsett til avstemning")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity,minHeight: 54)
                            .background(ATHLTHArenaV3Style.ink,in: Capsule())
                    }
                    .disabled(!ATHLTHTournamentActivity.canCreate(with: activities) || busy)
                }
                .padding(18)
            }
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .navigationTitle("Regelforslag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Lukk") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium,.large])
    }
}
