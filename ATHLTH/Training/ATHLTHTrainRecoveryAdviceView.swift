import SwiftUI

/// A local-only, consent-aware planning aid. HealthKit summary values are
/// only considered after explicit opt-in in this screen; no AI calls.
struct ATHLTHTrainRecoveryAdviceView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore

    let planID: UUID

    @State private var energy = 0
    @State private var useHealthSignals = false
    @State private var pendingID: UUID?
    @State private var pendingVersion = 0
    @State private var pendingEnergy: Int?
    @State private var pendingReadiness: RecoveryReadinessSummary?
    @State private var showingConfirmation = false
    @State private var resultMessage: String?
    @State private var showUndoConfirmation = false
    @State private var undoWorkoutID: UUID?
    @State private var selectedRecoveryRecipe: ATHLTHRecoveryRecipe?
    @State private var muscleStatuses: [MuscleRecoveryStatus] = []
    @State private var muscleRequest = UUID()
    @State private var loadingMuscleEvidence = false

    @State private var dailyEntry: RecoverySorenessEntry?
    @State private var pendingCheckIn: RecoverySorenessEntry?
    @State private var pendingOwner: UUID?
    @State private var pendingDay: Date?
    private var ink: Color { ATHLTHTrainDesign.ink }
    private var muted: Color { ATHLTHTrainDesign.secondary }
    private var accent: Color { ATHLTHTrainDesign.bronze }
    private var paper: Color { ATHLTHTrainDesign.canvas }
    private var line: Color { ATHLTHTrainDesign.rule }

    private var localHistory: [StrengthWorkoutLog] {
        guard session.signedIn, strength.recordingAccountID == session.profile.userID else { return [] }
        return strength.workoutHistory
    }

    private var reportsIllness: Bool {
        ATHLTHDailyFormPolicy.assess(entry: dailyEntry, measuredScore: nil).illnessReported
    }

    private var plan: TrainingPlan? {
        session.trainingPlan(withID: planID)
    }

    /// Missing or stale HealthKit input must not imply an accurate score.
    private var freshReadiness: RecoveryReadinessSummary? {
        guard useHealthSignals, health.healthDataAvailable, health.hasRequestedAuthorization else { return nil }
        return ATHLTHTrainRecoveryAdvisor.freshReadiness(health.recovery,
            sleepEnd: health.sleep.sleepEnd, hrvDate: health.heart.hrvDate,
            restingDate: health.heart.restingHeartRateDate)
    }

    private var selectedEnergy: Int? {
        (1...5).contains(energy) ? energy : nil
    }

    private var completedIDs: Set<UUID> {
        guard let plan else { return [] }
        return Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).compactMap {
            session.isPlanSessionCompleted(
                planID: planID, sessionID: $0.id,
                healthWorkouts: health.workouts,
                strengthHistory: localHistory
            ) ? $0.id : nil
        })
    }

    private var skippedIDs: Set<UUID> {
        guard let plan else { return [] }
        return Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).compactMap {
            session.isPlanSessionSkipped(planID: planID, sessionID: $0.id)
                ? $0.id : nil
        })
    }

    private var proposals: [ATHLTHTrainRecoveryAdvisor.Proposal] {
        guard let plan else { return [] }
        return ATHLTHTrainRecoveryAdvisor.proposals(
            plan: plan,
            completedIDs: completedIDs,
            skippedIDs: skippedIDs,
            strengthHistory: localHistory,
            selfReportedEnergy: selectedEnergy,
            readiness: freshReadiness
        )
    }

    private var recoverableWorkouts: [PlannedSession] {
        guard let plan, plan.weeks.contains(where: { week in
            week.days.contains { day in
                day.sessions.contains { $0.recoveryOriginalExercises != nil || $0.recoveryOriginalBlocks != nil }
            }
        }) else { return [] }
        let today = Calendar.current.startOfDay(for: Date())
        let done = completedIDs
        let skipped = skippedIDs
        return plan.weeks.flatMap { week in
            week.days.flatMap { day in
                day.sessions.filter { workout in
                    guard workout.recoveryOriginalExercises != nil || workout.recoveryOriginalBlocks != nil,
                          !done.contains(workout.id), !skipped.contains(workout.id),
                          let date = ATHLTHTrainRecoveryAdvisor.scheduledDay(for: workout, week: week.weekNumber,
                              day: day.dayIndex, plan: plan) else { return false }
                    return date >= today
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heading
                    inputCard
                    if reportsIllness {
                        Label(tr("You reported feeling unwell today. Coach is holding workout suggestions. Your plan is unchanged.",
                                 "Du har meldt at du føler deg syk i dag. Coach viser ingen øktforslag nå. Planen er uendret."),
                              systemImage: "moon.zzz")
                            .foregroundStyle(ink)
                            .padding(16)
                            .recoverySurface(border: line)
                    } else {
                        recoveryRecipeCard
                        if let plan {
                            let suggestions = proposals
                            if suggestions.isEmpty {
                                noProposals
                            } else {
                                ForEach(suggestions) { proposal in
                                    proposedCard(proposal, planVersion: plan.version)
                                }
                            }
                        }
                    }
                    let adjusted = recoverableWorkouts
                    if !adjusted.isEmpty { undoSection(adjusted) }
                    Label(tr(
                        "This is training guidance, not a medical assessment. Only you can decide whether to change a session.",
                        "Dette er treningsveiledning, ikke en medisinsk vurdering. Du bestemmer selv om en økt skal endres."
                    ), systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(muted)
                }
                .frame(maxWidth: 710, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(18)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .task(id: useHealthSignals) { await refreshMuscleEvidence() }
            .onChange(of: strength.workoutHistory) { _, _ in
                Task { await refreshMuscleEvidence() }
            }
            .onChange(of: session.profile.userID) { _, _ in
                energy = 0
                dailyEntry = nil
                pendingID = nil
                pendingCheckIn = nil
                pendingOwner = nil
                pendingDay = nil
                pendingEnergy = nil
                pendingReadiness = nil
                undoWorkoutID = nil
                showingConfirmation = false
                showUndoConfirmation = false
                selectedRecoveryRecipe = nil
                resultMessage = nil
                muscleStatuses = []
                muscleRequest = UUID()
                useHealthSignals = false
                Task { await refreshMuscleEvidence() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                energy = 0
                pendingID = nil
                showingConfirmation = false
                Task { await refreshMuscleEvidence() }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("athlth.dailyCheckInDidUpdate"))) { _ in
                Task { await refreshMuscleEvidence() }
            }
            .sheet(item: $selectedRecoveryRecipe) { recipe in
                ATHLTHRecoveryRestPlanningSheet(
                    planID: planID, includesRestDay: false, initialRecipe: recipe
                )
            }
            .background(paper.ignoresSafeArea())
            .navigationTitle(tr("Recovery suggestions", "Restitusjonsforslag"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
            .confirmationDialog(
                tr("Adjust this workout?", "Vil du justere treningsøkten?"),
                isPresented: $showingConfirmation,
                titleVisibility: .visible
            ) {
                Button(tr("Use lighter workout", "Bruk lettere økt")) {
                    approve()
                }
                Button(tr("Keep original workout", "Behold opprinnelig økt"),
                       role: .cancel) {
                    pendingID = nil
                }
            } message: {
                Text(tr(
                    "Only this upcoming workout's planned strength targets change. Recorded results remain untouched and you can undo the adjustment.",
                    "Bare planlagte styrkemål i denne kommende økten endres. Registrerte resultater beholdes, og du kan angre."
                ))
            }
            .confirmationDialog(
                tr("Restore original targets?", "Gjenopprette opprinnelige mål?"),
                isPresented: $showUndoConfirmation,
                titleVisibility: .visible
            ) {
                Button(tr("Restore workout", "Gjenopprett økt")) {
                    undo()
                }
                Button(tr("Cancel", "Avbryt"), role: .cancel) {
                    undoWorkoutID = nil
                }
            } message: {
                Text(tr(
                    "The original plan is restored only if no later manual changes were made.",
                    "Opprinnelige treningsmål gjenopprettes bare hvis økten ikke er redigert manuelt etterpå."
                ))
            }
            .alert(tr("Training plan", "Treningsplan"),
                   isPresented: Binding(
                    get: { resultMessage != nil },
                    set: { if !$0 { resultMessage = nil } }
                   )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(resultMessage ?? "")
            }
        }
        .preferredColorScheme(.light)
    }

    @MainActor
    private func refreshMuscleEvidence() async {
        let owner = session.profile.userID
        let request = UUID()
        muscleRequest = request
        muscleStatuses = []
        loadingMuscleEvidence = true
        defer { if muscleRequest == request { loadingMuscleEvidence = false } }
        dailyEntry = RecoverySorenessStore(accountID: owner).todayEntry
        if reportsIllness {
            pendingID = nil
            showingConfirmation = false
            selectedRecoveryRecipe = nil
            return
        }
        let ratings = dailyEntry?.ratings ?? [:]
        let history = localHistory
        var load = RecoveryTrendSnapshot.empty.trainingLoad
        // HealthKit movement evidence is used only after the existing opt-in.
        if useHealthSignals && health.healthDataAvailable && health.hasRequestedAuthorization &&
            !health.shouldDeferAutomaticHealthWork {
            load = await health.recoveryTrendSnapshot(days: 28).trainingLoad
        }
        let snapshot = await RecoveryDerivedSnapshotBuilder.build(
            history: history, sorenessRatings: ratings, activityLoad: load
        )
        guard !Task.isCancelled, session.profile.userID == owner, muscleRequest == request else { return }
        muscleStatuses = snapshot.statuses
    }

    private func muscleLabel(_ key: String) -> String {
        let labels: [String: String] = [
            "Chest": "Bryst", "Back": "Rygg", "Lower Back": "Korsrygg", "Shoulders": "Skuldre",
            "Arms": "Armer", "Core": "Kjerne", "Glutes": "Sete", "Quads": "Fremside lår",
            "Hamstrings": "Bakside lår", "Calves": "Legger", "Adductors": "Innside lår",
            "Hip Flexors": "Hofteleddsbøyere", "Shins": "Fremside legg", "Feet": "Føtter"
        ]
        return tr(key, labels[key] ?? key)
    }

    private var recoveryRecipeCard: some View {
        let suggestion = ATHLTHTrainRecoveryAdvisor.wellnessSuggestion(
            statuses: muscleStatuses, selfReportedEnergy: selectedEnergy, readiness: freshReadiness
        )
        return VStack(alignment: .leading, spacing: 10) {
            Text(tr("Optional recovery workout", "Forslag til restitusjonsøkt"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if loadingMuscleEvidence {
                ProgressView(tr("Reading training history", "Vurderer treningshistorikk"))
                    .font(.caption)
            } else if let suggestion {
                let recipe = suggestion.recipe
                Text(recipe.title + " · \(recipe.minutes) min")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                if !suggestion.muscleGroups.isEmpty {
                    Label(tr("Estimated load", "Beregnet muskelbelastning") + ": " +
                          suggestion.muscleGroups.map(muscleLabel).joined(separator: ", "),
                          systemImage: "figure.strengthtraining.traditional")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                Text(suggestion.preferRest
                     ? tr("Rest is a good choice today. Calm breathing is optional; avoid painful or strenuous movement.",
                          "Hvile er et godt valg i dag. Rolig pust er valgfritt; unngå smertefulle eller krevende bevegelser.")
                     : suggestion.limitedEvidence
                     ? tr("Not enough muscle evidence. This is a general optional routine, not a personalized recovery assessment.",
                          "For lite muskeldata. Dette er en generell, valgfri rutine, ikke en personlig restitusjonsvurdering.")
                     : tr("Based on the same muscle load estimates as Insights. Optional movement for wellbeing; adjust to comfort.",
                          "Basert på samme muskelberegning som Innsikt. Frivillig bevegelse for velvære; tilpass etter hvordan det føles."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Button {
                    selectedRecoveryRecipe = recipe
                } label: {
                    Label(tr("Review and schedule", "Se gjennom og planlegg"), systemImage: "calendar.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8) }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(tr("TRAIN SMARTER, ON YOUR TERMS", "TREN SMARTERE, PÅ DINE PREMISSER"))
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(accent)
            Text(tr("Make room for recovery.", "Gi kroppen rom til å hente seg inn."))
                .font(.system(size: 30, weight: .regular, design: .serif))
                .foregroundStyle(ink)
            Text(plan?.title ?? "")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ink)
            Text(tr(
                "Check how you feel. ATHLTH can offer a lighter version of a strength workout for today or tomorrow; the choice is yours.",
                "Sjekk dagsformen. ATHLTH kan foreslå en lettere styrkeøkt for i dag eller i morgen, men du bestemmer."
            ))
            .font(.subheadline)
            .foregroundStyle(muted)
        }
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("HOW DO YOU FEEL?", "HVORDAN ER DAGSFORMEN?"))
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(accent)
            Picker(tr("Energy level", "Energinivå"), selection: $energy) {
                Text(tr("Not selected", "Ikke valgt")).tag(0)
                Text("1").tag(1)
                Text("2").tag(2)
                Text("3").tag(3)
                Text("4").tag(4)
                Text("5").tag(5)
            }
            .pickerStyle(.segmented)
            if let reported = dailyEntry?.energy, (1...5).contains(reported), energy != reported {
                Button(tr("Use today's check-in", "Bruk dagens registrering") + " · \(reported)/5") {
                    energy = reported
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(accent)
            }
            Text(tr(
                "1 = very low energy · 5 = full of energy. Optional and not uploaded.",
                "1 = svært lite energi · 5 = masse energi. Frivillig og sendes ikke ut av appen."
            ))
            .font(.caption)
            .foregroundStyle(muted)

            Divider().overlay(line)
            Toggle(
                tr("Consider Apple Health recovery signals",
                   "Ta hensyn til restitusjonssignaler fra Apple Health"),
                isOn: $useHealthSignals
            )
            .tint(accent)
            .font(.subheadline)
            Text(tr(
                "Off by default. When enabled, the already-authorized sleep, HRV, resting heart rate and movement history is evaluated locally. Nothing is sent to an AI service.",
                "Av som standard. Når du slår på, vurderes allerede godkjente data om søvn, HRV, hvilepuls og bevegelseshistorikk lokalt. Ingen opplysninger sendes til en AI-tjeneste."
            ))
            .font(.caption)
            .foregroundStyle(muted)

            if useHealthSignals {
                Label(
                    freshReadiness == nil
                        ? tr("Not enough recent and reliable health data. No recovery score is assumed.",
                             "Mangler oppdaterte og tilstrekkelige helsedata. Ingen restitusjonsscore antas.")
                        : tr("Recent readiness available: \(freshReadiness?.state.title ?? "").",
                             "Oppdatert dagsform tilgjengelig: \(freshReadiness?.state.title ?? "")."),
                    systemImage: freshReadiness == nil
                        ? "clock.badge.questionmark" : "checkmark.shield"
                )
                .font(.caption)
                .foregroundStyle(muted)
            }
        }
        .padding(17)
        .recoverySurface(border: line)
    }

    private var noProposals: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: "leaf")
                .font(.system(size: 26, weight: .ultraLight))
                .foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("No concrete adjustment suggested",
                        "Ingen konkret tilpasning foreslått"))
                    .font(.system(size: 20, weight: .regular, design: .serif))
                    .foregroundStyle(ink)
                Text(tr(
                    "A suggestion appears only when current inputs point to a possible need for an easier session and an upcoming strength workout has editable targets. You can always adjust your plan manually.",
                    "Et forslag vises når det finnes tegn på behov for en lettere økt, og en kommende styrkeøkt har redigerbare treningsmål. Du kan alltid endre planen manuelt."
                ))
                .font(.caption)
                .foregroundStyle(muted)
            }
        }
        .padding(17)
        .recoverySurface(border: line)
    }

    private func proposedCard(
        _ item: ATHLTHTrainRecoveryAdvisor.Proposal,
        planVersion: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 11) {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.workoutTitle)
                        .font(.system(size: 22, weight: .regular, design: .serif))
                        .foregroundStyle(ink)
                    Text(item.scheduledDay.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption)
                        .foregroundStyle(muted)
                }
                Spacer()
            }

            ForEach(item.signals, id: \.self) { signal in
                Label(signalText(signal), systemImage: "circle.dotted")
                    .font(.caption)
                    .foregroundStyle(muted)
            }

            HStack(spacing: 9) {
                comparison(tr("WORK SETS", "ARBEIDSSETT"),
                           "\(item.beforeWorkingSets)", "\(item.afterWorkingSets)")
                if let current = item.beforeWeight, let lighter = item.afterWeight {
                    comparison(tr("PEAK WEIGHT", "HØYESTE VEKT"),
                               "\(current.formatted()) kg", "\(lighter.formatted()) kg")
                }
            }

            Text(tr(
                "Example adaptation: fewer working sets and 10% less prescribed working weight. Warm-up sets and completed results are preserved.",
                "Forslag: færre arbeidssett og omtrent 10 % lavere planlagt arbeidsvekt. Oppvarmingssett og registrerte resultater beholdes."
            ))
            .font(.caption)
            .foregroundStyle(muted)

            Button {
                pendingCheckIn = dailyEntry
                pendingOwner = session.profile.userID
                pendingDay = item.scheduledDay
                pendingID = item.workoutID
                pendingVersion = planVersion
                pendingEnergy = selectedEnergy
                pendingReadiness = freshReadiness
                showingConfirmation = true
            } label: {
                HStack {
                    Spacer()
                    Text(tr("Review lighter workout", "Vurder lettere treningsøkt"))
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(height: 44)
                .padding(.horizontal, 13)
                .background(ATHLTHTheme.accentDeep, in: RoundedRectangle(cornerRadius: 11))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .recoverySurface(border: line)
    }

    private func comparison(_ label: String, _ before: String, _ after: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.8)
                .tracking(0.6)
                .foregroundStyle(muted)
            HStack(spacing: 7) {
                Text(before)
                Image(systemName: "arrow.right").font(.caption2)
                Text(after)
                    .foregroundStyle(accent)
            }
            .font(.subheadline.weight(.medium))
            .minimumScaleFactor(0.8)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(paper, in: RoundedRectangle(cornerRadius: 10))
    }

    private func undoSection(_ adjusted: [PlannedSession]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(tr("PREVIOUS ADJUSTMENTS", "TIDLIGERE TILPASNINGER"))
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(accent)
            ForEach(adjusted) { workout in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(workout.title)
                            .font(.subheadline.weight(.medium))
                        Text(tr("Recovery-adjusted workout", "Restitusjonstilpasset økt"))
                            .font(.caption)
                            .foregroundStyle(muted)
                    }
                    Spacer()
                    Button(tr("Undo", "Angre")) {
                        undoWorkoutID = workout.id
                        showUndoConfirmation = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ink)
                }
                .padding(13)
                .background(paper, in: RoundedRectangle(cornerRadius: 11))
            }
        }
        .padding(16)
        .recoverySurface(border: line)
    }

    private func signalText(_ signal: ATHLTHTrainRecoveryAdvisor.Signal) -> String {
        switch signal {
        case .lowSelfReportedEnergy:
            return tr("You reported low energy", "Du oppga lavt energinivå")
        case .lowRecentReadiness:
            return tr("Recent authorized recovery signals suggest taking it easier",
                      "Oppdaterte restitusjonssignaler kan tale for en roligere økt")
        case .denseRecentStrengthTraining:
            return tr("Three or more completed strength sessions in the last 72 hours",
                      "Tre eller flere fullførte styrkeøkter de siste 72 timene")
        }
    }

    private func approve() {
        defer {
            pendingCheckIn = nil
            pendingOwner = nil
            pendingDay = nil
            pendingEnergy = nil
            pendingReadiness = nil
            pendingID = nil
        }
        guard let workoutID = pendingID, pendingOwner == session.profile.userID,
              session.signedIn, pendingEnergy == selectedEnergy, freshReadiness == pendingReadiness,
              pendingCheckIn?.feelsUnwell != true,
              RecoverySorenessStore(accountID: session.profile.userID).todayEntry == pendingCheckIn,
              proposals.contains(where: { $0.workoutID == workoutID && $0.scheduledDay == pendingDay })
        else {
            resultMessage = tr("The plan or daily check-in changed. Review the suggestion again.",
                               "Planen eller dagsformen er endret. Vurder forslaget på nytt.")
            return
        }
        let success = session.applyRecoveryAdjustment(
            planID: planID,
            workoutID: workoutID,
            expectedVersion: pendingVersion,
            energy: pendingEnergy,
            readiness: freshReadiness,
            healthWorkouts: health.workouts,
            strengthHistory: localHistory
        )
        resultMessage = success
            ? tr("Workout targets updated. You can undo the adjustment here.",
                 "Økten er justert. Du kan angre tilpasningen her.")
            : tr("No changes saved. Your plan or available signals may have changed.",
                 "Ingen endringer er lagret. Planen eller tilgjengelige signaler kan ha endret seg.")
    }

    private func undo() {
        guard let workoutID = undoWorkoutID else { return }
        let success = session.undoRecoveryAdjustment(
            planID: planID, workoutID: workoutID,
            healthWorkouts: health.workouts,
            strengthHistory: localHistory
        )
        undoWorkoutID = nil
        resultMessage = success
            ? tr("Original workout targets restored.", "Opprinnelige treningsmål er gjenopprettet.")
            : tr("Nothing changed. The workout may have been manually edited, completed or moved to a past day.",
                 "Ingen endringer. Økten kan ha blitt redigert manuelt, gjennomført eller flyttet til en tidligere dag.")
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

private extension View {
    func recoverySurface(border: Color) -> some View {
        self.background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .stroke(border, lineWidth: 0.7)
            }
    }
}
