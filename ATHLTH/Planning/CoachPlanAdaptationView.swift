import SwiftUI

struct CoachPlanAdaptationView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var goalStore: GoalStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore

    private struct WorkoutChoice: Identifiable {
        let id: UUID
        let label: String
    }

    @State private var choices: [WorkoutChoice] = []
    @State private var userNotes = ""
    @State private var dailyFormAssessment: ATHLTHDailyFormPolicy.Assessment?
    @State private var isGenerating = false
    @State private var isApplying = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var appliedRecordID: UUID?
    private let requestedPlanID: UUID?
    private let requestedWorkoutID: UUID?
    private let workoutEvidence: String?
    private let evidenceOwnerID: UUID?
    @State private var includeWorkoutEvidence = false

    init(initialNotes: String = "", planID: UUID? = nil, workoutEvidence: String? = nil,
         evidenceOwnerID: UUID? = nil, workoutID: UUID? = nil) {
        _userNotes = State(initialValue: initialNotes)
        self.requestedPlanID = planID
        self.requestedWorkoutID = workoutID
        self.workoutEvidence = workoutEvidence
        self.evidenceOwnerID = evidenceOwnerID
    }

    private var canIncludeWorkoutEvidence: Bool {
        session.signedIn && evidenceOwnerID == session.profile.userID &&
            CoachHistoryPermission.isEnabled(userID: session.profile.userID)
    }

    private let service = CoachPlanAdaptationService()

    private var plan: TrainingPlan? {
        // The iPad editor can open an owned plan that is not currently active.
        // Proposal versioning and writes still use the canonical session store.
        if let requestedPlanID {
            return session.trainingPlan(withID: requestedPlanID)
        }
        return session.activePlan
    }

    private var proposal: CoachPlanChangeProposal? {
        guard let plan,
              let proposal = session.pendingCoachPlanProposal,
              proposal.isStillValid(for: plan),
              requestedWorkoutID.map({ id in proposal.changes.allSatisfy { $0.sessionID == id } }) ?? true
        else {
            return nil
        }

        return proposal
    }

    private var recentTraining: [String] {
        guard session.signedIn, CoachHistoryPermission.isEnabled(userID: session.profile.userID) else { return [] }
        let now = Date()
        let cutoff = now.addingTimeInterval(-14 * 86_400)
        let valid = health.workouts.filter {
            $0.startDate >= cutoff && $0.startDate <= now &&
            $0.duration.isFinite && $0.duration > 0 && $0.duration <= 14 * 86_400
        }
        return Dictionary(grouping: valid, by: \.id).values.compactMap { $0.first }
            .sorted { $0.startDate > $1.startDate }
            .prefix(16)
            .map { workout in
                var pieces = [
                    workout.startDate.formatted(
                        date: .abbreviated,
                        time: .omitted
                    ),
                    workout.activity.rawValue,
                    "\(max(Int((workout.duration / 60).rounded()), 1)) min"
                ]

                if let distance = workout.distanceMeters,
                   distance.isFinite, distance > 0 {
                    pieces.append(
                        String(
                            format: "%.1f km",
                            distance / 1_000
                        )
                    )
                }

                return pieces.joined(separator: " · ")
            }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    intro

                    if let plan {
                        planContext(plan)

                        if let proposal {
                            proposalContent(proposal)
                        } else {
                            dailyFormSuggestion
                            recoverySuggestion
                            requestCard(plan)
                        }

                        historySection(planID: plan.id)
                    } else {
                        noPlanCard
                    }
                }
                .padding(20)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(
                ATHLTHPremiumCanvas(
                    accent: ATHLTHTheme.planGoldInk.opacity(0.34)
                )
            )
            .navigationTitle("ATHLTH Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) {
                        dismiss()
                    }
                }
            }
        }
        .onChange(of: session.profile.userID) { _, _ in
            userNotes = ""
            choices = []
            includeWorkoutEvidence = false
            errorMessage = nil
            infoMessage = nil
        }
        .onChange(of: userNotes) { _, _ in
            choices = []
            infoMessage = nil
            errorMessage = nil
        }
        .task(id: session.profile.userID) { refreshDailyForm() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("athlth.dailyCheckInDidUpdate"))) { _ in refreshDailyForm() }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("ADAPT YOUR PLAN", "TILPASS PLANEN"))
                .font(.caption2.weight(.bold))
                .tracking(2.4)
                .foregroundStyle(ATHLTHTheme.mutedText)

            Text(tr("Life changed. Your plan can too.", "Tilpass planen til hverdagen"))
                .font(
                    .system(
                        size: 31,
                        weight: .bold,
                        design: .serif
                    )
                )
                .foregroundStyle(ATHLTHTheme.primaryText)

            Text(
                tr("ATHLTH Coach reviews your current plan, goals and recent training, then proposes changes. Nothing is changed until you accept.", "Coach vurderer planen og foreslår én endring om gangen. Du godkjenner før noe endres.")
            )
            .font(.subheadline)
            .foregroundStyle(ATHLTHTheme.mutedText)
        }
    }

    private func planContext(_ plan: TrainingPlan) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 44, height: 44)
                .background(
                    ATHLTHTheme.accentSoft,
                    in: RoundedRectangle(
                        cornerRadius: 14,
                        style: .continuous
                    )
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(plan.title)
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.primaryText)

                Text(
                    ATHLTHLocalization.format(
                            english: "%d weeks · version %d",
                            norwegian: "%d uker · versjon %d",
                            plan.weeks.count,
                            plan.version
                        )
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }

            Spacer()

            Text(session.activePlan?.id == plan.id
                 ? ATHLTHLocalization.choose(english: "ACTIVE", norwegian: "AKTIV")
                 : ATHLTHLocalization.choose(english: "SELECTED", norwegian: "VALGT"))
                .font(.caption2.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(ATHLTHTheme.planGoldInk)
        }
        .padding(15)
        .background(
            ATHLTHTrainDesign.paper.opacity(0.78),
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
    }

    @ViewBuilder private var dailyFormSuggestion: some View {
        if let assessment = dailyFormAssessment,
           assessment.recommendation == .lighter || assessment.recommendation == .rest {
            let request = assessment.illnessReported
                ? ATHLTHLocalization.choose(english: "Suggest a recovery day today and explain how to resume the plan gradually.", norwegian: "Foreslå en hviledag i dag, og forklar hvordan jeg gradvis kan fortsette planen.")
                : ATHLTHLocalization.choose(english: "Suggest a lighter session today without changing my overall goal.", norwegian: "Foreslå en roligere økt i dag uten å endre hovedmålet.")
            VStack(alignment: .leading, spacing: 10) {
                Label(assessment.recommendation.title, systemImage: "heart.text.square")
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Text(assessment.explanation)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                Button {
                    if !userNotes.contains(request) {
                        userNotes = [userNotes, request].filter { !$0.isEmpty }.joined(separator: "\n\n")
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Add request to ATHLTH Coach", norwegian: "Legg til forespørsel til ATHLTH Coach"), systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }
                .buttonStyle(.plain)
                Text(ATHLTHLocalization.choose(english: "Your check-in values stay local. Only the request you select is added.", norwegian: "Innsjekkverdiene forblir lokale. Bare forespørselen du velger, legges til."))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            .padding(16)
            .athlthTrainPaper()
        }
    }

    private func refreshDailyForm() {
        dailyFormAssessment = session.signedIn
            ? ATHLTHDailyFormPolicy.assess(entry: RecoverySorenessStore(accountID: session.profile.userID).todayEntry, measuredScore: nil)
            : nil
    }

    @ViewBuilder private var recoverySuggestion: some View {
        if let score = health.recovery.score, health.recovery.baselineDays >= 5,
           health.recovery.state == .recover || health.recovery.state == .takeItEasy {
            let request = ATHLTHLocalization.choose(
                english: "Please suggest a lighter session today, or move the hard session to another day. Keep the overall goal and explain the changes.",
                norwegian: "Foreslå en roligere økt i dag, eller flytt den harde økten til en annen dag. Behold det overordnede målet og forklar endringene.")
            VStack(alignment: .leading, spacing: 10) {
                Label(ATHLTHLocalization.choose(english: "Recovery check", norwegian: "Dagens restitusjon"), systemImage: "heart.text.square")
                    .font(.headline).foregroundStyle(ATHLTHTheme.primaryText)
                Text(ATHLTHLocalization.choose(
                    english: "Your recent readings suggest a lower readiness score (\(score)/100). Consider reviewing today's plan together with how you feel.",
                    norwegian: "De siste målingene gir en lavere restitusjonsscore (\(score)/100). Vurder dagens plan sammen med hvordan du selv føler deg."))
                    .font(.subheadline).foregroundStyle(ATHLTHTheme.mutedText)
                Button {
                    if !userNotes.contains(request) {
                        userNotes = [userNotes, request].filter { !$0.isEmpty }.joined(separator: "\n\n")
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Ask for a lighter plan", norwegian: "Be om en roligere plan"), systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }
                .buttonStyle(.plain)
                Text(ATHLTHLocalization.choose(
                    english: "The recovery score stays on your device. Only the request you choose to add is sent to ATHLTH Coach.",
                    norwegian: "Restitusjonsscoren forblir på enheten. Bare forespørselen du velger å legge til, sendes til ATHLTH Coach."))
                    .font(.caption2).foregroundStyle(ATHLTHTheme.mutedText)
            }
            .padding(16)
            .athlthTrainPaper()
            .accessibilityIdentifier("athlth-coach-local-recovery-suggestion")
        }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func workoutChoices(_ plan: TrainingPlan, eligible: Set<UUID>) -> [WorkoutChoice] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let end = calendar.date(byAdding: .day, value: ATHLTHCoachAdaptationPolicy.horizon(userNotes),
                                      to: today) else { return [] }
        var result: [WorkoutChoice] = []
        for day in ATHLTHCoachAdaptationPolicy.calendarDays(in: plan, calendar: calendar)
            where day.date >= today && day.date < end {
            for workout in day.sessions where eligible.contains(workout.id) {
                guard !workout.isExplicitRestDay, workout.trainTogetherMode == nil, workout.cancelledAt == nil,
                      workout.scheduledStart.map({ calendar.isDate($0, inSameDayAs: day.date) }) ?? true else { continue }
                let date = workout.scheduledStart?.formatted(date: .abbreviated, time: .shortened)
                    ?? day.date.formatted(date: .abbreviated, time: .omitted)
                result.append(WorkoutChoice(id: workout.id, label: "\(date) · \(workout.title)"))
            }
        }
        return result
    }

    @ViewBuilder private func choiceList(_ plan: TrainingPlan) -> some View {
        if !choices.isEmpty {
            Text(tr("Which upcoming workout should Coach review?", "Hvilken kommende økt skal Coach vurdere?"))
                .font(.subheadline.bold())
            ForEach(choices) { choice in
                Button {
                    Task { await generate(for: plan, selected: choice.id) }
                } label: {
                    Label(choice.label, systemImage: "calendar")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(isGenerating)
            }
        }
    }

    private func requestCard(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("What changed?", "Hva har endret seg?"))
                .font(.title3.weight(.bold))

            Text(
                tr("Optional. Tell ATHLTH Coach about travel, a busy week, missed sessions or a change in availability.", "Velg et forslag eller fortell hva du vil endre.")
            )
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)

            VStack(alignment: .leading, spacing: 8) {
                ForEach([
                    ATHLTHLocalization.choose(english: "I missed a workout", norwegian: "Jeg gikk glipp av en økt"),
                    ATHLTHLocalization.choose(english: "Move a workout to another day", norwegian: "Flytt en økt til en annen dag"),
                    ATHLTHLocalization.choose(english: "I need a shorter workout", norwegian: "Jeg trenger en kortere økt"),
                    ATHLTHLocalization.choose(english: "I need less training volume", norwegian: "Jeg trenger mindre treningsmengde"),
                    ATHLTHLocalization.choose(english: "I need a rest day today", norwegian: "Jeg trenger en hviledag i dag")
                ], id: \.self) { option in
                    Button { userNotes = option } label: {
                        HStack {
                            Text(option).font(.subheadline.weight(.medium))
                            Spacer()
                            Image(systemName: userNotes == option ? "checkmark.circle.fill" : "chevron.right")
                        }
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .padding(11)
                        .background(ATHLTHTrainDesign.paleGold.opacity(userNotes == option ? 0.7 : 0.2), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }

            if ATHLTHCoachAdaptationPolicy.missedRequest(userNotes) {
                Text(tr("Choose an upcoming workout to check the spacing. Missing health data alone never marks a workout as skipped.",
                        "Velg en kommende økt for å vurdere avstanden mellom øktene. Manglende helsedata alene betyr ikke at du har hoppet over en økt."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            TextEditor(text: $userNotes)
                .accessibilityLabel(tr("Note to Coach", "Beskjed til Coach"))
                .frame(minHeight: 96)
                .padding(10)
                .scrollContentBackground(.hidden)
                .background(
                    ATHLTHTrainDesign.paper.opacity(0.74),
                    in: RoundedRectangle(
                        cornerRadius: 16,
                        style: .continuous
                    )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 16,
                        style: .continuous
                    )
                    .stroke(
                        ATHLTHTheme.accentDeep.opacity(0.10),
                        lineWidth: 1
                    )
                }

            if let workoutEvidence, evidenceOwnerID == session.profile.userID, session.signedIn {
                VStack(alignment: .leading, spacing: 8) {
                    Label(ATHLTHLocalization.choose(english: "Completed workout evidence", norwegian: "Resultater fra gjennomført økt"),
                          systemImage: "chart.bar.xaxis")
                        .font(.subheadline.weight(.semibold))
                    Text(workoutEvidence)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .textSelection(.enabled)
                    Toggle(ATHLTHLocalization.choose(
                        english: "Include this evidence in ATHLTH Coach review",
                        norwegian: "Ta med disse resultatene i ATHLTH Coach-vurderingen"),
                        isOn: $includeWorkoutEvidence)
                        .font(.subheadline)
                        .disabled(!canIncludeWorkoutEvidence)
                    if !canIncludeWorkoutEvidence {
                        Text(ATHLTHLocalization.choose(
                            english: "Training history sharing is disabled. The results stay local.",
                            norwegian: "Deling av treningshistorikk er deaktivert. Resultatene forblir lokale."))
                            .font(.caption2)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
                .padding(12)
                .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14))
            }

            if let errorMessage {
                Label(
                    errorMessage,
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.red)
            }

            if let infoMessage {
                Label(
                    infoMessage,
                    systemImage: "checkmark.circle.fill"
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.planGoldInk)
            }

            choiceList(plan)
            Button {
                Task {
                    await generate(for: plan)
                }
            } label: {
                HStack(spacing: 9) {
                    if isGenerating {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "sparkles")
                    }

                    Text(
                        isGenerating
                            ? tr("ATHLTH Coach is reviewing…", "Coach vurderer planen …")
                            : tr("Review my plan", "Vurder planen")
                    )
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .foregroundStyle(.white)
                .background(
                    ATHLTHTheme.accentDeep,
                    in: RoundedRectangle(
                        cornerRadius: 17,
                        style: .continuous
                    )
                )
            }
            .buttonStyle(.plain)
            .disabled(isGenerating)
        }
        .padding(17)
        .background(
            ATHLTHTrainDesign.paper.opacity(0.66),
            in: RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
        )
    }

    private func proposalContent(
        _ proposal: CoachPlanChangeProposal
    ) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("YOUR PLAN, ADAPTED", "FORSLAG TIL ENDRING"))
                    .font(.caption2.weight(.bold))
                    .tracking(2.2)
                    .foregroundStyle(ATHLTHTheme.planGoldInk)

                Text(proposal.headline)
                    .font(
                        .system(
                            size: 27,
                            weight: .bold,
                            design: .serif
                        )
                    )

                if !proposal.rationale.isEmpty {
                    Text(proposal.rationale)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }

            ForEach(proposal.changes) { change in
                changeCard(change)
                if change.kind == .adjustDuration,
                   let current = plan?.weeks.flatMap(\.days).flatMap(\.sessions).first(where: { $0.id == change.sessionID }),
                   let minutes = current.durationMinutes {
                    Text(tr("Current time target: \(minutes) min. Review the proposed target above.", "Nåværende tidsmål: \(minutes) min. Se foreslått tidsmål over."))
                        .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
            Label(tr("Only the proposed upcoming workout is changed. Recorded history stays unchanged.",
                     "Kun den foreslåtte kommende økten endres. Registrert historikk beholdes."), systemImage: "lock.shield")
                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)

            VStack(alignment: .leading, spacing: 5) {
                Label(
                    tr("Why these changes?", "Hvorfor denne endringen?"),
                    systemImage: "lightbulb.max.fill"
                )
                .font(.subheadline.weight(.semibold))

                Text(
                    tr("ATHLTH Coach uses the context available in ATHLTH and your note above. It does not assume missing health data means you skipped training.", "Coach vurderer planen og beskjeden din. Manglende helsedata betyr ikke at du har hoppet over en økt.")
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }
            .padding(.top, 2)

            HStack(spacing: 10) {
                Button {
                    session.dismissCoachPlanProposal()
                    infoMessage = tr("Proposal dismissed. Your plan was not changed.", "Forslaget ble avvist. Planen er uendret.")
                } label: {
                    Text(tr("Keep current plan", "Behold planen"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.bordered)

                Button {
                    Task { await apply(proposal) }
                } label: {
                    Label(
                        tr("Accept changes", "Godkjenn endringen"),
                        systemImage: "checkmark"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
                .disabled(isApplying)
            }
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }
        }
        .padding(17)
        .background(
            ATHLTHTrainDesign.paper.opacity(0.76),
            in: RoundedRectangle(
                cornerRadius: 25,
                style: .continuous
            )
        )
    }

    private func changeCard(
        _ change: CoachPlanChange
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon(for: change.kind))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 40, height: 40)
                .background(
                    ATHLTHTheme.accentSoft,
                    in: Circle()
                )

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(change.title)
                        .font(.subheadline.weight(.bold))

                    Spacer()

                    Text(label(for: change.kind).uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }

                if !change.summary.isEmpty {
                    Text(change.summary)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                }

                if let sourceDate = change.sourceDate,
                   let targetDate = change.targetDate,
                   change.kind == .moveWorkout {
                    Text(
                        sourceDate.formatted(
                            date: .abbreviated,
                            time: .omitted
                        ) +
                        " → " +
                        targetDate.formatted(
                            date: .abbreviated,
                            time: .omitted
                        )
                    )
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.planGoldInk)
                } else if let targetDate = change.targetDate {
                    Text(
                        targetDate.formatted(
                            date: .abbreviated,
                            time: .omitted
                        )
                    )
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.planGoldInk)
                }

                if !change.reason.isEmpty {
                    Text(change.reason)
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
        }
        .padding(13)
        .background(
            ATHLTHTheme.accentDeep.opacity(0.035),
            in: RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
        )
    }

    @ViewBuilder
    private func historySection(planID: UUID) -> some View {
        let records = session.coachPlanAdaptationHistory
            .filter { $0.planAfter.id == planID }
            .prefix(3)

        if !records.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("RECENT COACH CHANGES", "SISTE ENDRINGER FRA COACH"))
                    .font(.caption2.weight(.bold))
                    .tracking(2)
                    .foregroundStyle(ATHLTHTheme.mutedText)

                ForEach(Array(records)) { record in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.proposal.headline)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)

                            Text(
                                record.appliedAt.formatted(
                                    date: .abbreviated,
                                    time: .shortened
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }

                        Spacer()

                        if record.revertedAt != nil {
                            Text(tr("Undone", "Angret"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        } else {
                            Button(tr("Undo", "Angre")) {
                                if session.revertCoachPlanAdaptation(record.id) {
                                    appliedRecordID = nil
                                    infoMessage = ATHLTHLocalization.choose(english: "The previous plan version was restored.", norwegian: "Den forrige versjonen av planen er gjenopprettet.")
                                } else {
                                    errorMessage =
                                        tr("This change can no longer be undone because the plan has been edited since.", "Planen er endret siden sist. Du kan ikke lenger angre denne endringen.")
                                }
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                    .padding(13)
                    .background(
                        ATHLTHTrainDesign.paper.opacity(0.64),
                        in: RoundedRectangle(
                            cornerRadius: 17,
                            style: .continuous
                        )
                    )
                }
            }
        }
    }

    private var noPlanCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "calendar.badge.plus")
                .font(.title2)
                .foregroundStyle(ATHLTHTheme.accentDeep)

            Text(tr("Start a training plan first", "Start en treningsplan først"))
                .font(.headline)

            Text(
                tr("ATHLTH Coach needs an active plan before it can propose safe changes.", "Coach trenger en aktiv treningsplan for å foreslå endringer.")
            )
            .font(.subheadline)
            .foregroundStyle(ATHLTHTheme.mutedText)
        }
        .padding(18)
        .background(
            ATHLTHTrainDesign.paper.opacity(0.72),
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
    }

    @MainActor
    private func generate(
        for plan: TrainingPlan, selected: UUID? = nil
    ) async {
        guard !isGenerating else { return }
        guard session.signedIn, session.hasPaidAccess else {
            errorMessage = (session.signedIn ? AIProgramError.premiumRequired : AIProgramError.sessionExpired).localizedDescription
            return
        }
        isGenerating = true
        errorMessage = nil
        infoMessage = nil
        defer { isGenerating = false }

        let goals = goalStore.goals.filter {
            $0.linkedTrainingPlanID == plan.id
        }

        let resolvedGoals: [ATHLTHGoal]
        if !goals.isEmpty {
            resolvedGoals = goals
        } else if let primary = goalStore.primaryGoal {
            resolvedGoals = [primary]
        } else {
            resolvedGoals = Array(goalStore.activeGoals.prefix(3))
        }

        let requestOwner = session.profile.userID
        let request = CoachPlanAdaptationService.makeRequest(
            plan: plan,
            goals: resolvedGoals,
            recentTraining: (includeWorkoutEvidence && canIncludeWorkoutEvidence
                ? workoutEvidence.map { [$0] } ?? [] : []) + recentTraining,
            userNotes: userNotes
        )

        do {
            var eligibleIDs = ATHLTHPlanReviewEligibility.editableIDs(
                in: plan, store: session, healthWorkouts: health.workouts,
                strengthHistory: strength.workoutHistory)
            let skippedIDs = Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).filter {
                session.isPlanSessionSkipped(planID: plan.id, sessionID: $0.id)
            }.map(\.id))
            eligibleIDs.subtract(skippedIDs)
            choices = []
            if let requestedWorkoutID {
                guard eligibleIDs.contains(requestedWorkoutID) else {
                    infoMessage = tr("This workout cannot be changed anymore.", "Denne økten kan ikke lenger endres.")
                    return
                }
                eligibleIDs = [requestedWorkoutID]
            } else if selected != nil || ATHLTHCoachAdaptationPolicy.missedRequest(userNotes)
                || ATHLTHCoachLocalPlanReview.isMoveRequest(userNotes) {
                let available = workoutChoices(plan, eligible: eligibleIDs)
                guard let selected, available.contains(where: { $0.id == selected }) else {
                    choices = available
                    if available.isEmpty {
                        infoMessage = tr("No upcoming workout can be changed in this period.",
                                         "Ingen kommende økter kan endres i denne perioden.")
                    }
                    return
                }
                eligibleIDs = [selected]
            }
            let evidence = CoachHistoryPermission.isEnabled(userID: requestOwner)
                ? ATHLTHUniversalCoachPolicy.aerobicEvidence(workouts: health.workouts) : [:]
            let generated = try await service.generate(request: request, plan: plan, eligibleIDs: eligibleIDs,
                skippedIDs: skippedIDs, aerobicEvidence: evidence)
            guard session.signedIn, session.profile.userID == requestOwner else { return }

            guard requestedWorkoutID.map({ id in generated.changes.allSatisfy { $0.sessionID == id } }) ?? true else {
                errorMessage = tr("Coach returned a change outside the selected workout. Nothing was saved.", "Coach foreslo en endring utenfor valgt økt. Ingenting ble lagret.")
                return
            }
            guard !generated.changes.isEmpty else {
                infoMessage = ATHLTHLocalization.choose(
                    english: "No suitable automatic edit found. Missed sessions are not automatically added back.",
                    norwegian: "Fant ingen egnet automatisk endring. Uteblitte økter legges ikke automatisk inn på nytt.")
                return
            }

            guard session.stageCoachPlanProposal(generated) else {
                errorMessage =
                    tr("Your plan changed while ATHLTH Coach was reviewing it. Run the review again.", "Planen ble endret under vurderingen. Prøv igjen.")
                return
            }
        } catch {
            guard session.signedIn, session.profile.userID == requestOwner else { return }
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func apply(_ proposal: CoachPlanChangeProposal) async {
        guard !isApplying, session.signedIn else { return }
        let owner = session.profile.userID
        isApplying = true
        errorMessage = nil
        infoMessage = nil
        defer { isApplying = false }
        do {
            let history = health.hasRequestedAuthorization ? try await health.workoutHistory() : health.workouts
            try Task.checkCancellation()
            guard session.signedIn, session.profile.userID == owner else { return }
            guard session.applyCoachPlanProposal(proposal, healthWorkouts: history,
                                                  strengthHistory: strength.workoutHistory) else {
                errorMessage = ATHLTHLocalization.choose(
                    english: "The workout is no longer eligible or the plan changed. Nothing was saved.",
                    norwegian: "Økten kan ikke lenger endres, eller planen er oppdatert. Ingenting ble lagret.")
                return
            }
            appliedRecordID = session.coachPlanAdaptationHistory.first?.id
            infoMessage = ATHLTHLocalization.choose(english: "Approved change saved.", norwegian: "Godkjent endring lagret.")
        } catch is CancellationError {} catch {
            errorMessage = ATHLTHLocalization.choose(english: "Could not verify workout history. Nothing was saved.", norwegian: "Kunne ikke kontrollere treningshistorikken. Ingenting ble lagret.")
        }
    }

    private func icon(
        for kind: CoachPlanChangeKind
    ) -> String {
        switch kind {
        case .moveWorkout: return "arrow.right"
        case .replaceWorkout: return "arrow.triangle.2.circlepath"
        case .adjustDuration: return "timer"
        case .adjustIntensity: return "gauge.with.dots.needle.50percent"
        case .addRecovery: return "leaf.fill"
        case .removeWorkout: return "minus.circle"
        }
    }

    private func label(
        for kind: CoachPlanChangeKind
    ) -> String {
        switch kind {
        case .moveWorkout: return "Move"
        case .replaceWorkout: return "Replace"
        case .adjustDuration: return ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet")
        case .adjustIntensity: return ATHLTHLocalization.choose(english: "Intensity", norwegian: "Intensitet")
        case .addRecovery: return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon")
        case .removeWorkout: return ATHLTHLocalization.choose(english: "Remove", norwegian: "Fjern")
        }
    }
}
