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
                    ? ATHLTHLocalization.choose(english: "The organizer decides", norwegian: "Arrangøren bestemmer") : ATHLTHLocalization.choose(english: "The group decides", norwegian: "Gruppen bestemmer"),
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
                        Text(ATHLTHLocalization.choose(english: "Approval deadline: \(hours) hours. Undisputed results are approved automatically after the deadline, not as sensor-verified measurements.", norwegian: "Godkjenningsfrist: \(hours) timer. Ubestridte resultater godkjennes automatisk etter fristen, ikke som sensorverifiserte målinger.")).font(.caption)
                    }
                    ForEach(entries.filter { tournament.raceRules.handicap(for: $0.userID) > 0 }, id: \.userID) { athlete in
                        Text("Handicap: " + (names[athlete.userID] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver")) + " · " + String(tournament.raceRules.handicap(for: athlete.userID)) + " %").font(.caption)
                    }
                    ForEach(scoredCandidates.filter { $0.selectedPosition != nil }.sorted { ($0.selectedPosition ?? 0) < ($1.selectedPosition ?? 0) }) { item in
                        let metric = scoredMetrics[item.lookupID] ?? "repetitions"
                        let unit = metric == "duration" ? "m" : metric == "distance" || metric == "time" ? ATHLTHLocalization.choose(english: "sec", norwegian: "sek") : ATHLTHLocalization.choose(english: "repetitions", norwegian: "repetisjoner")
                        let rule = tournament.raceRules.manualStrengthRule(libraryID: item.exerciseID)
                        VStack(alignment: .leading, spacing: 5) {
                            ATHLTHWorkoutMovementHeader(
                                title: scoredNames[item.lookupID] ?? ATHLTHLocalization.choose(english: "Competition exercise", norwegian: "Konkurranseøvelse"),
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
                    compactValue(ATHLTHLocalization.choose(english: "New exercise", norwegian: "Ny øvelse"),
                        ATHLTHTournamentCadence.title(for: tournament.cadenceDays))
                    compactValue(ATHLTHLocalization.choose(english: "Completion time", norwegian: "Gjennomføringstid"),
                        ATHLTHTournamentCadence.window(tournament.completionHours))
                }

                Divider().opacity(0.5)
                HStack(spacing: 12) {
                    compactValue(ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"),
                        tournament.rotationMode.title)
                    if tournament.raceRules.scoringMode != nil && tournament.singleEventMode {
                        compactValue(ATHLTHLocalization.choose(english: "Exercise points", norwegian: "Øvelsespoeng"), tournament.raceRules.scoringSummary)
                    } else {
                        compactValue(tournament.raceRules.scoringMode != nil ? ATHLTHLocalization.choose(english: "Table points", norwegian: "Tabellpoeng") : ATHLTHLocalization.choose(english: "Points", norwegian: "Poeng"),
                            ATHLTHLocalization.choose(english: "\(tournament.winPoints) win · \(tournament.drawPoints) draw", norwegian: "\(tournament.winPoints) seier · \(tournament.drawPoints) uavgjort"))
                    }
                }
                if !tournament.restWeekdays.isEmpty {
                    Text(ATHLTHLocalization.choose(english: "Rest days: ", norwegian: "Hviledager: ") +
                         tournament.restWeekdays.compactMap { day in
                            (1...7).contains(day) ? [ATHLTHLocalization.choose(english: "Mon", norwegian: "Man"),ATHLTHLocalization.choose(english: "Tue", norwegian: "Tir"),ATHLTHLocalization.choose(english: "Wed", norwegian: "Ons"),ATHLTHLocalization.choose(english: "Thu", norwegian: "Tor"),ATHLTHLocalization.choose(english: "Fri", norwegian: "Fre"),ATHLTHLocalization.choose(english: "Sat", norwegian: "Lør"),ATHLTHLocalization.choose(english: "Sun", norwegian: "Søn")][day-1] : nil
                         }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                Divider().opacity(0.5)
                VStack(alignment: .leading, spacing: 8) {
                    Label(
                        tournament.startMode == "when_ready"
                            ? ATHLTHLocalization.choose(english: "Starts automatically when everyone has approved and tapped Ready", norwegian: "Starter automatisk når alle har godkjent og trykket Klar")
                            : tournament.startMode == "scheduled"
                            ? ATHLTHLocalization.choose(english: "Starts at the agreed time when everyone is ready", norwegian: "Starter ved avtalt tidspunkt når alle er klare")
                            : ATHLTHLocalization.choose(english: "The organizer starts manually when everyone is ready", norwegian: "Arrangøren starter manuelt når alle er klare"),
                        systemImage: "checkmark.circle"
                    )
                    if tournament.requiredEnvironment != "any" {
                        Label(ATHLTHLocalization.choose(english: "Allowed training environment: ", norwegian: "Tillatt treningsmiljø: ") + (ATHLTHCompetitionEnvironment(rawValue: tournament.requiredEnvironment)?.title ?? ATHLTHLocalization.choose(english: "Unknown", norwegian: "Ukjent")),
                              systemImage: "checkmark.shield")
                    }
                    if let place = tournament.meetingPlace.map(ATHLTHMapPointPlaceholder.localized), !place.isEmpty {
                        Label(ATHLTHLocalization.choose(english: "Meeting point: ", norwegian: "Møtepunkt: ") + place,
                              systemImage: "mappin.and.ellipse")
                    }
                    Label(
                        tournament.plannedStartsAt.map {
                            ATHLTHLocalization.choose(english: "Earliest start: ", norwegian: "Tidligste start: ") + $0.formatted(
                                date: .abbreviated, time: .shortened
                            )
                        } ?? ATHLTHLocalization.choose(english: "Starts when invitations and rules are approved", norwegian: "Start når invitasjoner og regler er godkjent"),
                        systemImage: "calendar"
                    )
                    if let end = tournament.raceRules.endDate {
                        Label(ATHLTHLocalization.choose(english: "End: ", norwegian: "Slutt: ") + end.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar.badge.clock")
                    }
                    if !tournament.singleEventMode || tournament.raceRules.exerciseScoringVersion == 2 {
                    Label(
                        tournament.releaseMode == "all_at_start"
                            ? ATHLTHLocalization.choose(english: "All exercises available from the start", norwegian: "Alle øvelser tilgjengelig fra start")
                            : tournament.releaseMode == "everyone_finished"
                            ? ATHLTHLocalization.choose(english: "Next exercise: when everyone has finished", norwegian: "Neste øvelse: når alle er ferdige")
                            : ATHLTHLocalization.choose(english: "Next exercise: every \(tournament.releaseEvery) ", norwegian: "Neste øvelse: hver \(tournament.releaseEvery) ") +
                                (tournament.releaseUnit == "month" ? ATHLTHLocalization.choose(english: "month(s)", norwegian: "måned(er)")
                                : tournament.releaseUnit == "day" ? ATHLTHLocalization.choose(english: "day(s)", norwegian: "dag(er)")
                                : tournament.releaseUnit == "hour" ? ATHLTHLocalization.choose(english: "hour(s)", norwegian: "time(r)")
                                : ATHLTHLocalization.choose(english: "minute(s)", norwegian: "minutt(er)")),
                        systemImage: "arrow.forward.circle"
                    )
                    Label(
                        ATHLTHLocalization.choose(english: "Deadline per exercise: \(tournament.completionHours) hours · ", norwegian: "Frist per øvelse: \(tournament.completionHours) timer · ") +
                        ATHLTHLocalization.choose(english: "not completed: 0 points", norwegian: "ikke gjennomført: 0 poeng"),
                        systemImage: "clock.badge.exclamationmark"
                    )
                    } else {
                        Label("Alle øvelser i samme konkurranse", systemImage: "list.bullet")
                    }
                    Label(ATHLTHLocalization.choose(english: "Invitations: reply within \(tournament.invitationDays) days", norwegian: "Invitasjoner: svar innen \(tournament.invitationDays) dager"),
                          systemImage: "clock")
                    Label(tournament.unansweredPolicy == "continue"
                          ? ATHLTHLocalization.choose(english: "Unanswered: start without those who do not accept", norwegian: "Ubesvarte: start uten dem som ikke godtar")
                          : tournament.unansweredPolicy == "replace"
                          ? ATHLTHLocalization.choose(english: "Unanswered: time to find a replacement", norwegian: "Ubesvarte: tid til å finne erstatter")
                          : ATHLTHLocalization.choose(english: "Unanswered: the competition is called off", norwegian: "Ubesvarte: konkurransen avlyses"),
                          systemImage: "person.crop.circle.badge.questionmark")
                    Label(tournament.allowFeedPost
                          ? ATHLTHLocalization.choose(english: "After finishing: the organizer can share the result in the friends feed", norwegian: "Etter avslutning: arrangøren kan dele resultatet i vennefeeden")
                          : ATHLTHLocalization.choose(english: "After finishing: sharing to the feed is not allowed", norwegian: "Etter avslutning: deling i feed er ikke tillatt"),
                          systemImage: "square.and.arrow.up")
                    Label(
                        tournament.invitationPermission == "admin"
                            ? ATHLTHLocalization.choose(english: "Invitations: organizer only", norwegian: "Invitasjoner: kun arrangør")
                            : ATHLTHLocalization.choose(english: "Invitations: approved participants", norwegian: "Invitasjoner: godkjente deltakere"),
                        systemImage: "person.badge.plus"
                    )
                    Label(
                        tournament.joinApproval == "open"
                            ? ATHLTHLocalization.choose(english: "New participants: no extra approval", norwegian: "Nye deltakere: ingen ekstra godkjenning")
                            : tournament.joinApproval == "participants"
                                ? ATHLTHLocalization.choose(english: "New participants: everyone must approve", norwegian: "Nye deltakere: alle må godkjenne")
                                : ATHLTHLocalization.choose(english: "New participants: only the admin approves", norwegian: "Nye deltakere: kun admin godkjenner"),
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
                            ruleLine(ATHLTHLocalization.choose(english: "Allowed", norwegian: "Tillatt"), tournament.allowedActions)
                        }
                        if !tournament.prohibitedActions.isEmpty {
                            ruleLine(ATHLTHLocalization.choose(english: "Not allowed", norwegian: "Ikke tillatt"), tournament.prohibitedActions)
                        }
                        if !tournament.prizeFirst.isEmpty {
                            ruleLine(ATHLTHLocalization.choose(english: "1st place", norwegian: "1. plass"), tournament.prizeFirst)
                        }
                        if !tournament.prizeSecond.isEmpty {
                            ruleLine(ATHLTHLocalization.choose(english: "2nd place", norwegian: "2. plass"), tournament.prizeSecond)
                        }
                        if !tournament.prizeThird.isEmpty {
                            ruleLine(ATHLTHLocalization.choose(english: "3rd place", norwegian: "3. plass"), tournament.prizeThird)
                        }
                        if !tournament.loserConsequence.isEmpty {
                            ruleLine(ATHLTHLocalization.choose(english: "Agreement after the competition", norwegian: "Avtale etter konkurransen"), tournament.loserConsequence)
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
                            ? ATHLTHLocalization.choose(english: "Deadline extensions allowed before the final result", norwegian: "Fristutsettelser tillatt før endelig resultat")
                            : ATHLTHLocalization.choose(english: "No deadline extensions", norwegian: "Ingen fristutsettelser"),
                        systemImage: "calendar.badge.clock"
                    )
                    Label(
                        tournament.publicResults
                            ? ATHLTHLocalization.choose(english: "The results table is public · Lobby chat is private", norwegian: "Resultattabellen er offentlig · Lobbychat er privat")
                            : ATHLTHLocalization.choose(english: "Results for participants only", norwegian: "Resultater kun for deltakere"),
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
                          ? ATHLTHLocalization.choose(english: "You have approved rule version \(tournament.ruleVersion)", norwegian: "Du har godkjent regelversjon \(tournament.ruleVersion)")
                          : ATHLTHLocalization.choose(english: "I have read and approve all the rules", norwegian: "Jeg har lest og godkjenner alle reglene"),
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
                    Text(ATHLTHLocalization.choose(english: "Majority required: at least \(acceptedCount / 2 + 1) of \(acceptedCount) accepted participants. Each participant can vote for one option.", norwegian: "Flertall kreves: minst \(acceptedCount / 2 + 1) av \(acceptedCount) godtatte deltakere. Hver deltaker kan stemme på ett alternativ."))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)

                    if pendingCount > 0 {
                        Label(ATHLTHLocalization.choose(english: "Waiting for replies from \(pendingCount) invited before the rules can be locked.", norwegian: "Avventer svar fra \(pendingCount) inviterte før reglene kan låses."),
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
                Text(names[proposal.proposerID] ?? ATHLTHLocalization.choose(english: "The organizer's suggestion", norwegian: "Arrangørens forslag"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(ATHLTHLocalization.choose(english: "\(votesFor) votes", norwegian: "\(votesFor) stemmer"))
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
                 ATHLTHLocalization.choose(english: " · \(proposal.winPoints) points per win", norwegian: " · \(proposal.winPoints) poeng ved seier"))
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            if !proposal.restWeekdays.isEmpty {
                Text(ATHLTHLocalization.choose(english: "Rest days: ", norwegian: "Hviledager: ") +
                     proposal.restWeekdays.map { String($0) }.joined(separator: ", "))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if isAccepted {
                Button {
                    Task { await vote(proposal.id) }
                } label: {
                    Label(mine ? ATHLTHLocalization.choose(english: "Your vote", norwegian: "Din stemme") : ATHLTHLocalization.choose(english: "Vote for this", norwegian: "Stem på dette"),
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
            .navigationTitle(ATHLTHLocalization.choose(english: "Rule suggestion", norwegian: "Regelforslag"))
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
