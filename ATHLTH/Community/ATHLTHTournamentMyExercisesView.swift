import SwiftUI

/// Exercise deadlines belong to the actual match, not a generic tournament
/// calendar. One missing completion causes a walkover after the server cutoff.
struct ATHLTHTournamentMyExercisesView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    let tournament: ATHLTHTournamentRemote
    let matches: [ATHLTHTournamentRemoteMatch]
    let userID: UUID

    @State private var candidates: [ATHLTHTournamentExerciseCandidateRemote] = []
    @State private var exerciseNames: [UUID: String] = [:]
    @State private var exerciseMetrics: [UUID: String] = [:]
    @State private var exerciseDetails: [UUID: ATHLTHTournamentExerciseSearchResult] = [:]
    @State private var effectivePaces: [ATHLTHCompetitionEffectiveExercisePace] = []
    @State private var slots: [ATHLTHTournamentMatchExerciseRemote] = []
    @State private var completions: [ATHLTHTournamentExerciseCompletionRemote] = []
    @State private var reportSlot: ATHLTHTournamentMatchExerciseRemote?
    @State private var errorMessage: String?
    @State private var loading = false
    @State private var autoReporting = false

    private let cloud = ATHLTHTournamentLobbyCloudService()

    private var relevantMatches: [ATHLTHTournamentRemoteMatch] {
        matches.filter {
            !$0.isWarmup && !$0.isBye &&
            ($0.homeID == userID || $0.awayID == userID)
        }
        .sorted { a,b in
            let at = a.deadlineAt ?? .distantFuture
            let bt = b.deadlineAt ?? .distantFuture
            return at < bt
        }
    }

    var body: some View {
        VStack(alignment: .leading,spacing: 13) {
            HStack {
                Text("Mine øvelser")
                    .font(.system(size: 23,weight: .regular,design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Button {
                    Task { await reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
            }
            Text(tournament.releaseMode == "all_at_start"
                ? ATHLTHLocalization.choose(english: "All exercises in the match are available from the same start time. Do them in any order.", norwegian: "Alle øvelser i oppgjøret er tilgjengelige fra samme starttidspunkt. Gjennomfør i valgfri rekkefølge.")
                : tournament.releaseMode == "everyone_finished"
                ? ATHLTHLocalization.choose(english: "The next exercise opens when everyone has approved the previous result, or when the previous deadline has been processed. A missed exercise earns 0 points.", norwegian: "Neste øvelse åpnes når alle har godkjent forrige resultat, eller når den forrige fristen er behandlet. Uteblitt øvelse gir 0 poeng.")
                : ATHLTHLocalization.choose(english: "Each exercise has its own completion deadline. A missed exercise earns 0 points; the match is only decided once all exercises have been assessed.", norwegian: "Hver øvelse har en egen gjennomføringsfrist. Uteblitt øvelse gir 0 poeng; oppgjøret avgjøres først når alle øvelser er vurdert."))
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                .fixedSize(horizontal: false,vertical: true)

            if tournament.status == "active", ATHLTHCompetitionAutoReporting.supports(tournament) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Send gjennomføring automatisk", isOn: Binding(
                        get: { autoReporting },
                        set: { value in
                            ATHLTHCompetitionAutoReporting.setEnabled(value, tournamentID: tournament.id, userID: userID)
                            autoReporting = value
                        }))
                        .tint(ATHLTHArenaV3Style.gold)
                    if let status = ATHLTHCompetitionAutoReporting.syncStatus(tournamentID: tournament.id, userID: userID) {
                        Label(status, systemImage: "arrow.clockwise.icloud").font(.caption).foregroundStyle(ATHLTHArenaV3Style.gold)
                        Button("Prøv synkronisering") { Task { await ATHLTHCompetitionAutoReporting.retryPending(userID: userID); await reload() } }.font(.caption.weight(.medium))
                    }
                    Text("Automatisk innsending gjelder løping og gåing. Styrkeresultater leveres manuelt og bygger på tillit.")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                }.padding(15).background(ATHLTHArenaV3Style.panel())
            }
            if let errorMessage {
                Label(errorMessage,systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if loading { ProgressView("Henter øvelser…") }

            let currentMatches = relevantMatches.prefix(5)
            ForEach(Array(currentMatches)) { match in
                VStack(alignment: .leading,spacing: 10) {
                    HStack {
                        Text(match.phase == .group
                             ? ATHLTHLocalization.choose(english: "Group \((match.groupIndex ?? 0)+1)", norwegian: "Gruppe \((match.groupIndex ?? 0)+1)")
                             : ATHLTHLocalization.choose(english: "Round \(match.roundNumber)", norwegian: "Runde \(match.roundNumber)"))
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(match.status == "confirmed" ? ATHLTHLocalization.choose(english: "Decided", norwegian: "Avgjort") : ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågående"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    let exercises = slots.filter { $0.matchID == match.id }
                        .sorted { $0.position < $1.position }
                    if exercises.isEmpty {
                        Text("Øvelsesfrister vises når oppgjøret er planlagt.")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    ForEach(exercises) { slot in
                        exerciseSlotRow(slot, match: match)
                    }
                }
                .padding(15)
                .background(ATHLTHArenaV3Style.panel())
            }
        }
        .task(id: matches.map(\.id)) {
            autoReporting = ATHLTHCompetitionAutoReporting.enabled(tournamentID: tournament.id, userID: userID)
            await reload()
        }
        .fullScreenCover(item: $reportSlot) { slot in
            let candidate = candidates.first(where: { $0.id == slot.candidateID })
            let resolution = tournament.raceRules.resultRule(libraryID: candidate?.exerciseID,
                activity: candidate?.activityTemplateID != nil ? "cardio" : "strength")
            let metric = candidate.flatMap { exerciseDetails[$0.lookupID]?.metric ?? exerciseMetrics[$0.lookupID] }
            if candidate == nil || resolution == .unavailable ||
                (resolution == .standard && tournament.raceRules.scoringMode != nil &&
                    metric.flatMap(ATHLTHCompetitionRaceRules.ScalarResultMetric.init(rawValue:)) == nil) {
                NavigationStack {
                    ContentUnavailableView("Resultatregler utilgjengelige", systemImage: "exclamationmark.triangle",
                        description: Text("Lukk og hent øvelseslisten på nytt før du registrerer resultat."))
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { reportSlot = nil } } }
                }
            } else if case .manual(let rule) = resolution {
                NavigationStack {
                    Form {
                        ATHLTHManualStrengthReportFields(rule: rule, unit: rule.manualResultUnit,
                            enabled: session.signedIn && session.profile.userID == userID &&
                                slot.state == "pending" && slot.scheduledAt <= Date() && slot.deadlineAt > Date(),
                            venue: ATHLTHCompetitionEnvironment(rawValue: tournament.requiredEnvironment) ?? .any) { attempts, note in
                                    try await cloud.submitManualStrength(slotID: slot.id, attempts: attempts, evidence: note)
                                    reportSlot = nil
                                    await reload()
                                }
                    }
                    .navigationTitle(ATHLTHLocalization.choose(english: "Record result", norwegian: "Registrer resultat")).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { reportSlot = nil } } }
                    .onChange(of: session.profile.userID) { _, _ in reportSlot = nil }
                    .onChange(of: session.signedIn) { _, signedIn in if !signedIn { reportSlot = nil } }
                }
            } else {
            ATHLTHTournamentExerciseEvidenceSheet(
                requiresVerifiedWorkout: tournament.raceRules.discipline == .sprint,
                measuredMetric: tournament.raceRules.scoringMode == nil ? nil : metric,
                userID: userID,
                earliestStart: slot.scheduledAt.addingTimeInterval(
                    tournament.raceRules.discipline == .sprint ? TimeInterval(tournament.raceRules.countdownSeconds) : 0),
                exerciseName: candidates.first(where: {
                    $0.id == slot.candidateID
                }).flatMap { exerciseNames[$0.lookupID] } ?? ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse"),
                deadline: slot.deadlineAt,
                venue: ATHLTHCompetitionEnvironment(rawValue: tournament.requiredEnvironment) ?? .any
            ) { note, sourceWorkoutID, score in
                if let score {
                    try await cloud.submitMeasuredExercise(slotID: slot.id, score: score, evidence: note)
                } else {
                    try await cloud.completeExercise(slotID: slot.id, evidence: note, sourceWorkoutID: sourceWorkoutID)
                }
                await reload()
            }
            }
        }
    }

    @ViewBuilder
    private func exerciseSlotRow(
        _ slot: ATHLTHTournamentMatchExerciseRemote,
        match: ATHLTHTournamentRemoteMatch
    ) -> some View {
        let candidate = candidates.first { $0.id == slot.candidateID }
        let manualRule = tournament.raceRules.manualStrengthRule(libraryID: candidate?.exerciseID)
        let metric = (manualRule?.manualMetric ?? candidate.flatMap {
            exerciseDetails[$0.lookupID]?.metric ?? exerciseMetrics[$0.lookupID]
        }).flatMap(ATHLTHCompetitionRaceRules.ScalarResultMetric.init(rawValue:))
        let ownCompletion = completions.first {
            $0.matchExerciseID == slot.id && $0.userID == userID
        }
        let recorded = ownCompletion != nil && !(ownCompletion?.reviewStatus == "disputed" && tournament.raceRules.scoringMode != nil)
        let opponentID = match.homeID == userID
            ? match.awayID : match.homeID
        let unreviewedOpponent = completions.first {
            $0.matchExerciseID == slot.id &&
            $0.userID == opponentID &&
            $0.reviewStatus == "submitted"
        }

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center,spacing: 10) {
                ATHLTHWorkoutMovementArtwork(entry: candidate?.exerciseID.flatMap { exerciseLibrary.entry(withID: $0) },
                    symbol: candidate.flatMap { exerciseDetails[$0.lookupID]?.activity.symbol } ?? "figure.mixed.cardio",
                    size: 44)
                VStack(alignment: .leading,spacing: 4) {
                    Text(candidate.flatMap {
                        exerciseNames[$0.lookupID]
                    } ?? ATHLTHLocalization.choose(english: "Exercise \(slot.position)", norwegian: "Øvelse \(slot.position)"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    if let rule = manualRule {
                        Text(rule.manualRuleSummary)
                            .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    if let score = ownCompletion?.measuredScore,
                       let formatted = metric?.formattedResult(score) {
                        Text(ATHLTHLocalization.choose(english: "Your recorded result: ", norwegian: "Ditt registrerte resultat: ") + formatted)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ATHLTHArenaV3Style.ink)
                    }
                    if tournament.raceRules.discipline == .sprint {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let start = slot.scheduledAt.addingTimeInterval(
                                TimeInterval(tournament.raceRules.countdownSeconds))
                            let seconds = max(0, Int(ceil(start.timeIntervalSince(
                                context.date))))
                            Label(seconds == 0 ? ATHLTHLocalization.choose(english: "Start signal given", norwegian: "Startsignal gitt") :
                                  ATHLTHLocalization.choose(english: "Start lock · \(seconds) sec", norwegian: "Startsperre · \(seconds) sek"),
                                  systemImage: "timer")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                        }
                    }
                    if slot.scheduledAt > Date() {
                        Text(ATHLTHLocalization.choose(english: "Opens ", norwegian: "Åpner ") + slot.scheduledAt.formatted(
                            date: .abbreviated,time: .shortened))
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    Text(ATHLTHLocalization.choose(english: "Deadline ", norwegian: "Frist ") + slot.deadlineAt.formatted(
                        date: .abbreviated,time: .shortened))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    if tournament.releaseMode == "everyone_finished" &&
                        slot.scheduledAt >= Date(timeIntervalSince1970: 4_070_908_800) {
                        Text("Venter på at alle fullfører forrige øvelse")
                            .font(.caption2)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    if tournament.releaseMode != "" &&
                        slot.deadlineAt <= Date() &&
                        ownCompletion?.reviewStatus != "approved" &&
                        ownCompletion?.reviewStatus != "submitted" {
                        Text("0 poeng · fristen er utløpt")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    if slot.state == "walkover" {
                        Text(tournament.releaseMode == "everyone_finished" ||
                             tournament.releaseEvery > 0
                             ? ATHLTHLocalization.choose(english: "The exercise is decided", norwegian: "Øvelsen er avgjort")
                             : ATHLTHLocalization.choose(english: "Walkover recorded", norwegian: "Walkover registrert"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    } else if slot.state == "disputed" {
                        Text("Må avklares av arrangør")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 4)
                if recorded {
                    Text(ownCompletion?.reviewStatus == "approved"
                         ? (ownCompletion?.autoApproved == true ? ATHLTHLocalization.choose(english: "Approved after the reply deadline", norwegian: "Godkjent etter svarfrist") : ATHLTHLocalization.choose(english: "Approved", norwegian: "Godkjent")) :
                         ownCompletion?.reviewStatus == "disputed"
                         ? ATHLTHLocalization.choose(english: "Disputed", norwegian: "Bestridt") : ATHLTHLocalization.choose(english: "To approve", norwegian: "Til godkjenning"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                } else if match.status != "confirmed" &&
                          slot.state == "pending" &&
                          slot.deadlineAt > Date() &&
                          slot.scheduledAt.addingTimeInterval(
                             tournament.raceRules.discipline == .sprint
                             ? TimeInterval(tournament.raceRules.countdownSeconds)
                             : 0) <= Date() {
                    Button("Registrer") { reportSlot = slot }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
            }
            .padding(.vertical,8)
            if let opponent = unreviewedOpponent,
               slot.state == "pending" {
                VStack(alignment: .leading,spacing: 7) {
                    Text(opponent.measuredScore.flatMap { metric?.formattedResult($0) }.map { ATHLTHLocalization.choose(english: "Opponent's measurement: ", norwegian: "Motstanderens måling: ") + $0 } ?? ATHLTHLocalization.choose(english: "Your opponent has recorded the exercise.", norwegian: "Motstanderen har registrert øvelsen."))
                        .font(.caption)
                    HStack(spacing: 15) {
                        Button("Godkjenn") {
                            Task { await review(slot: slot,
                                athleteID: opponent.userID,
                                approved: true) }
                        }
                        Button("Bestrid") {
                            Task { await review(slot: slot,
                                athleteID: opponent.userID,
                                approved: false) }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                }
                .padding(10)
                .frame(maxWidth: .infinity,alignment: .leading)
                .background(ATHLTHArenaV3Style.cream,
                    in: RoundedRectangle(cornerRadius: 11))
            }
            if let candidate, let detail = exerciseDetails[candidate.lookupID], detail.activity == .running {
                runningPaceResults(slot: slot, detail: detail, opponentID: opponentID)
            }
        }
        .padding(10)
        .athlthWorkoutMovementSurface()
    }

    @ViewBuilder
    private func runningPaceResults(slot: ATHLTHTournamentMatchExerciseRemote,
                                    detail: ATHLTHTournamentExerciseSearchResult, opponentID: UUID?) -> some View {
        let ownTarget = effectivePaces.first { $0.candidateID == slot.candidateID && $0.userID == userID }?.secondsPerKm
        let approved = completions.filter { $0.matchExerciseID == slot.id && $0.reviewStatus == "approved" }
        let ownPace = ATHLTHSharedEventExerciseRow.runningPace(metric: detail.metric, target: detail.targetValue,
            score: approved.first { $0.userID == userID }?.measuredScore)
        let opponentTarget = effectivePaces.first { $0.candidateID == slot.candidateID && $0.userID == opponentID }?.secondsPerKm
        let opponentPace = ATHLTHSharedEventExerciseRow.runningPace(metric: detail.metric, target: detail.targetValue,
            score: approved.first { $0.userID == opponentID }?.measuredScore)
        if ownTarget != nil || ownPace != nil || opponentTarget != nil || opponentPace != nil {
            VStack(alignment: .leading, spacing: 8) {
                if ownTarget != nil || ownPace != nil {
                    Text("Du").font(.caption.weight(.semibold))
                    ATHLTHLobbyPaceComparisonRow(target: ownTarget, reported: ownPace, reportedLabel: ATHLTHLocalization.choose(english: "Approved pace", norwegian: "Godkjent tempo"))
                }
                if opponentTarget != nil || opponentPace != nil {
                    Text("Motstander").font(.caption.weight(.semibold))
                    ATHLTHLobbyPaceComparisonRow(target: opponentTarget, reported: opponentPace, reportedLabel: ATHLTHLocalization.choose(english: "Approved pace", norwegian: "Godkjent tempo"))
                }
            }
            .padding(8)
            .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    @MainActor
    private func review(
        slot: ATHLTHTournamentMatchExerciseRemote,
        athleteID: UUID, approved: Bool
    ) async {
        do {
            try await cloud.reviewExercise(
                slotID: slot.id,athleteID: athleteID,approve: approved
            )
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func reload() async {
        guard !loading else { return }
        loading = true
        defer { loading=false }
        do {
            async let selected = cloud.candidates(tournamentID: tournament.id)
            async let exercises = cloud.matchExercises(
                matchIDs: relevantMatches.map(\.id)
            )
            let newCandidates = try await selected
            let newSlots = try await exercises
            async let recorded = cloud.completions(slotIDs: newSlots.map(\.id))
            async let exerciseNamesTask = cloud.candidateNames(newCandidates)
            let ids = Array(Set(newCandidates.map(\.lookupID)))
            let newCompletions = try await recorded
            let newNames = try await exerciseNamesTask
            let newMetrics = tournament.raceRules.scoringMode != nil
                ? try await cloud.exerciseMetrics(ids: ids) : [:]
            async let detailsRequest = try? cloud.competitionExerciseDetails(ids: ids)
            async let pacesRequest = try? ATHLTHCompetitionEffectiveExercisePace.load(tournamentID: tournament.id)
            let details = await detailsRequest ?? []
            let paces = await pacesRequest ?? []
            guard !Task.isCancelled, session.signedIn, session.profile.userID == userID else { return }
            candidates = newCandidates
            slots = newSlots
            completions = newCompletions
            exerciseNames = newNames
            exerciseMetrics = newMetrics
            exerciseDetails = Dictionary(details.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            effectivePaces = paces
            errorMessage = nil
        } catch {
            guard !Task.isCancelled, session.signedIn, session.profile.userID == userID else { return }
            errorMessage = ATHLTHLocalization.choose(english: "Could not load exercise deadlines: ", norwegian: "Kunne ikke hente øvelsesfrister: ") +
                error.localizedDescription
        }
    }
}

private struct ATHLTHTournamentExerciseEvidenceSheet: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let requiresVerifiedWorkout: Bool
    let measuredMetric: String?
    let userID: UUID
    let earliestStart: Date
    let exerciseName: String
    let deadline: Date
    var venue: ATHLTHCompetitionEnvironment = .any
    let onSubmit: @MainActor (String, UUID?, Double?) async throws -> Void

    @State private var evidence = ""
    @State private var measuredText = ""
    private var measuredValue: Double? { Double(measuredText.replacingOccurrences(of: ",", with: ".")) }
    private var measuredValid: Bool {
        guard let metric = measuredMetric else { return true }
        guard let value = measuredValue,
              let rule = ATHLTHCompetitionRaceRules.ScalarResultMetric(rawValue: metric) else { return false }
        return rule.accepts(value)
    }
    @State private var verifiedWorkouts: [ATHLTHTournamentEligibleWorkout] = []
    @State private var selectedWorkoutID: UUID?
    @State private var selectedLocalID: UUID?
    @State private var submitting = false
    @State private var errorMessage: String?

    private var ownsReport: Bool { session.signedIn && session.profile.userID == userID }
    private var localWorkouts: [SocialPublishableWorkout] {
        guard ownsReport else { return [] }
        let phoneHistory = phone.recordingAccountID == userID ? phone.history : []
        let strengthHistory = strength.recordingAccountID == userID ? strength.workoutHistory : []
        let healthHistory = health.healthDataAvailable && health.hasRequestedAuthorization ? health.workouts : []
        return ATHLTHArenaWorkoutIdentity.distinct(
            (phoneHistory.filter { $0.end != nil }.map(SocialPublishableWorkout.init(phoneWorkout:)) +
             strengthHistory.filter(\.isFinished).map(SocialPublishableWorkout.init(strengthWorkout:)) +
             healthHistory.map(SocialPublishableWorkout.init(summary:)))
                .filter { $0.startDate >= earliestStart && $0.endDate <= deadline && $0.endDate <= Date() &&
                    ATHLTHArenaLocalEvidenceCheck.verify($0, health: healthHistory,
                        phone: phoneHistory, strength: strengthHistory).isUsable }
                .sorted { $0.endDate > $1.endDate })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(alignment: .leading,spacing: 17) {
                Text(exerciseName)
                    .font(.system(size: 28,design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Label(ATHLTHLocalization.choose(english: "Final deadline: ", norwegian: "Siste frist: ") +
                      deadline.formatted(date: .abbreviated,time: .shortened),
                      systemImage: "clock")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                Text("Beskriv hva du gjennomførte. Registreringen er tidsstemplet og synlig i konkurransen. Korrekt treningsresultat må fortsatt godkjennes etter konkurransereglene.")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                if venue != .any {
                    Label(venue.title, systemImage: "checkmark.shield")
                        .font(.subheadline)
                    Text(venue.detail + ATHLTHLocalization.choose(english: " Document the training environment in the description.", norwegian: " Dokumenter treningsmiljøet i beskrivelsen."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !requiresVerifiedWorkout && venue == .any && !localWorkouts.isEmpty {
                    Picker("Hent fra treningshistorikken", selection: Binding(
                        get: { selectedLocalID },
                        set: { id in
                            selectedLocalID = id
                            if let workout = localWorkouts.first(where: { $0.id == id }) {
                                evidence = ATHLTHLocalization.choose(english: "From workout history on this device: ", norwegian: "Fra lokal økthistorikk: ") + workout.title + " · " +
                                    workout.endDate.formatted(date: .abbreviated, time: .shortened)
                                if let distance = workout.distanceMeters {
                                    evidence += " · " + (distance/1000).formatted() + " km"
                                }
                                evidence += " · " + (workout.duration/60).formatted(.number.precision(.fractionLength(0...1))) + " min"
                            }
                        })) {
                        Text("Manuelt").tag(UUID?.none)
                        ForEach(localWorkouts) { workout in
                            Text(workout.title + " · " + workout.endDate.formatted(date: .abbreviated, time: .shortened))
                                .tag(Optional(workout.id))
                        }
                    }
                    Text("Kontroller at den valgte økten gjelder konkurranseøvelsen. Lokal historikk er ikke serververifisering.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let metric = measuredMetric,
                   let rule = ATHLTHCompetitionRaceRules.ScalarResultMetric(rawValue: metric) {
                    TextField(rule.inputTitle, text: $measuredText)
                        .keyboardType(rule == .repetitions ? .numberPad : .decimalPad)
                        .padding(12).background(ATHLTHArenaV3Style.panel())
                }
                TextField("Beskriv gjennomføringen",text: $evidence,axis: .vertical)
                    .lineLimit(3...6)
                    .padding(15)
                    .background(ATHLTHArenaV3Style.panel())
                if requiresVerifiedWorkout {
                    if verifiedWorkouts.isEmpty {
                        Label("Ingen verifiserte ATHLTH-økter funnet etter startsignalet. Start og fullfør en økt før du registrerer sprintresultatet.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Picker("Verifisert sprintøkt", selection: $selectedWorkoutID) {
                            Text("Velg økt").tag(UUID?.none)
                            ForEach(verifiedWorkouts) { workout in
                                Text(workout.startedAt.map {
                                    $0.formatted(date: .abbreviated,
                                                 time: .shortened)
                                } ?? ATHLTHLocalization.choose(english: "Verified workout", norwegian: "Verifisert økt"))
                                    .tag(workout.sourceWorkoutID)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
                if let errorMessage {
                    Text(errorMessage).font(.caption).foregroundStyle(.red)
                }
                Button {
                    Task {
                        guard ownsReport, !submitting, measuredValid, earliestStart <= Date(), deadline > Date(),
                              (3...500).contains(evidence.trimmingCharacters(in: .whitespacesAndNewlines).count),
                              !requiresVerifiedWorkout || verifiedWorkouts.contains(where: { $0.sourceWorkoutID == selectedWorkoutID }) else { return }
                        submitting=true
                        defer { submitting=false }
                        do {
                            try await onSubmit(evidence.trimmingCharacters(
                                in: .whitespacesAndNewlines),
                                selectedWorkoutID, measuredMetric == nil ? nil : measuredValue)
                            dismiss()
                        } catch { errorMessage=error.localizedDescription }
                    }
                } label: {
                    HStack {
                        if submitting { ProgressView().tint(.white) }
                        Text("Registrer gjennomført")
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity,minHeight: 52)
                    .background(ATHLTHArenaV3Style.ink,in: Capsule())
                }
                .disabled(submitting || !ownsReport || !measuredValid || evidence.trimmingCharacters(
                    in: .whitespacesAndNewlines).count<3 || evidence.count>500 ||
                    deadline<=Date() ||
                    (requiresVerifiedWorkout && !verifiedWorkouts.contains(where: { $0.sourceWorkoutID == selectedWorkoutID })))
                Spacer()
            }
            .padding(18)
            }
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(english: "Completion", norwegian: "Gjennomføring"))
            .navigationBarTitleDisplayMode(.inline)
            .task {
                guard ownsReport, requiresVerifiedWorkout else { return }
                let records = (try? await ATHLTHTournamentSingleEventCloud()
                    .eligibleWorkouts(userID: userID, after: earliestStart)) ?? []
                guard ownsReport, !Task.isCancelled else { return }
                verifiedWorkouts = records.filter { $0.isWithinCompetitionWindow(after: earliestStart, deadline: deadline) }
                if let selectedWorkoutID, !verifiedWorkouts.contains(where: { $0.sourceWorkoutID == selectedWorkoutID }) { self.selectedWorkoutID = nil }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Lukk") { dismiss() }
                }
            }
        }
        .onChange(of: session.profile.userID) { _, _ in dismiss() }
        .onChange(of: session.signedIn) { _, signedIn in if !signedIn { dismiss() } }
        .presentationDetents([.medium,.large])
    }
}
