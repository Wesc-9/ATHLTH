import SwiftUI

/// Opened on demand, so the planner never has to compute strength history
/// while the athlete scrolls through days and workouts.
struct TrainingPlanProgressDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var goalStore: GoalStore

    let planID: UUID

    @State private var showAllMuscles = false
    @State private var showAllExercises = false
    @State private var showAllWeeks = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let plan = session.trainingPlan(withID: planID) {
                    let overall = session.trainingPlanProgress(
                        plan,
                        healthWorkouts: health.workouts,
                        strengthHistory: strength.workoutHistory
                    )

                    LazyVStack(alignment: .leading, spacing: 16) {
                        header(plan: plan)
                        planSleepGoalCard(plan: plan)
                        linkedGoalsCard(plan: plan)
                        overallCard(overall)
                        if plan.builderProfile?.coachPreferences != nil {
                            coachGoalProgressCard(plan)
                        }
                            let report = TrainingPlanStrengthReport.make(
                                plan: plan, strengthHistory: strength.workoutHistory
                            )
                            let guidance = TrainingPlanLoadAdvisor.evaluate(
                                plan: plan, strengthHistory: strength.workoutHistory
                            )
                            if health.hasRequestedAuthorization {
                                recoveryContextCard
                            }
                            strengthCard(report)
                            exerciseCard(report)
                            if !guidance.isEmpty {
                                adjustmentCard(guidance)
                            }
                            muscleCard(report)
                            weeklyCard(report, currentWeek: overall.currentWeek)
                            sourceNote
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 18)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                } else {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(
                            english: "Training plan unavailable",
                            norwegian: "Treningsplanen er ikke tilgjengelig"
                        ),
                        systemImage: "calendar.badge.exclamationmark"
                    )
                    .padding()
                }
            }
            .scrollIndicators(.hidden)
            .background(
                ATHLTHPremiumCanvas(
                    accent: ATHLTHTheme.accent.opacity(0.25)
                )
            )
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Plan progress",
                    norwegian: "Planprogresjon"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Done",
                            norwegian: "Ferdig"
                        )
                    ) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func coachGoalProgressCard(_ plan: TrainingPlan) -> some View {
        let preferences = plan.builderProfile?.coachPreferences
        let outcome = preferences?.primaryOutcome ?? (preferences?.outcomes.count == 1 ? preferences?.outcomes.first : nil)
        let goal = outcome.flatMap { ATHLTHAIProgramIntake.Outcome(rawValue: $0) }
        let strategy = ATHLTHCoachGoalStrategy.goal(for: goal)
        let allowed = CoachHistoryPermission.isEnabled(userID: session.profile.userID)
        let ids = Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).filter {
            $0.kind == .strength && !$0.isExplicitRestDay && $0.cancelledAt == nil &&
            !session.isPlanSessionSkipped(planID: plan.id, sessionID: $0.id)
        }.map(\.id))
        let logs = allowed ? strength.workoutHistory.filter { log in
            log.plannedSessionID.map { ids.contains($0) } == true
        } : []
        let review = ATHLTHCoachStrengthComparableHistory.latestReview(history: logs)
        return VStack(alignment: .leading, spacing: 9) {
            Label(ATHLTHLocalization.choose(english: "Progress toward your goal", norwegian: "Fremgang mot målet"), systemImage: "target")
                .font(.headline)
            if let goal {
                Text(goal.title).font(.subheadline.weight(.semibold))
            }
            if let strategy {
                Text(ATHLTHCoachGoalStrategy.principle(strategy))
                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            }
            if let review {
                Text(ATHLTHLocalization.choose(
                    english: "Last comparable linked strength session: \(review.metTargets) of \(review.comparedExercises) exercise targets met.",
                    norwegian: "Siste sammenlignbare koblede styrkeøkt: \(review.metTargets) av \(review.comparedExercises) øvelsesmål nådd."))
                    .font(.subheadline)
                if review.needsReview > 0 {
                    Text(ATHLTHLocalization.choose(english: "Review execution and recovery before increasing load.", norwegian: "Vurder gjennomføring og restitusjon før belastningen økes."))
                        .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                }
            } else {
                Text(ATHLTHLocalization.choose(
                    english: allowed ? "Not enough comparable linked strength evidence yet." : "Enable Coach History to assess recorded exercise targets.",
                    norwegian: allowed ? "Foreløpig ikke nok sammenlignbare koblede styrkedata." : "Aktiver Coach-historikk for å vurdere registrerte øvelsesmål."))
                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            }
            Text(ATHLTHLocalization.choose(
                english: "Adherence, strength performance and changes in muscle size are different measures. Completed sessions alone do not establish goal achievement.",
                norwegian: "Gjennomføring, styrkeprestasjon og endring i muskelmasse er ulike mål. Fullførte økter alene viser ikke at målet er nådd."))
                .font(.caption2).foregroundStyle(ATHLTHTheme.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func header(plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(
                ATHLTHLocalization.choose(
                    english: "YOUR DEVELOPMENT",
                    norwegian: "DIN UTVIKLING"
                )
            )
            .font(.system(size: 10, weight: .bold))
            .tracking(1.7)
            .foregroundStyle(ATHLTHTheme.accentDeep)

            Text(plan.title)
                .font(.system(size: 29, weight: .semibold, design: .serif))
                .foregroundStyle(ATHLTHTheme.primaryText)

            Text(
                ATHLTHLocalization.choose(
                    english: "See what you planned and what ATHLTH actually recorded.",
                    norwegian: "Se hva du planla, og hva ATHLTH faktisk har registrert."
                )
            )
            .font(.subheadline)
            .foregroundStyle(ATHLTHTheme.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Plan-specific goal evidence is kept separate from program completion.
    // A completed workout must never be presented as proof of a race time or 1RM.
    @ViewBuilder
    private func planSleepGoalCard(plan: TrainingPlan) -> some View {
        if let minutes = goalStore.planSleepTargetMinutes(for: plan.id, ownerID: session.profile.userID) {
            ATHLTHPlanSurface {
                HStack(spacing: 12) {
                    Image(systemName: "moon.stars.fill")
                        .foregroundStyle(ATHLTHTheme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ATHLTHLocalization.choose(english: "Sleep goal", norwegian: "Søvnmål"))
                            .font(.headline)
                        Text(ATHLTHLocalization.choose(english: "Per night · private", norwegian: "Per natt · privat"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    Spacer(minLength: 8)
                    Text((Double(minutes) / 60).formatted(.number.precision(.fractionLength(0...1))) + " " + ATHLTHLocalization.choose(english: "h", norwegian: "t"))
                        .font(.title2.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(ATHLTHTheme.primaryText)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder
    private func linkedGoalsCard(plan: TrainingPlan) -> some View {
        let linkedGoals = goalStore.goals
            .filter { $0.linkedTrainingPlanID == plan.id && $0.status == .active && $0.isPlanSleepGoal != true }
            .sorted {
                if $0.isPrimary != $1.isPrimary { return $0.isPrimary }
                return $0.createdAt < $1.createdAt
            }
        if !linkedGoals.isEmpty {
            let completedSessionIDs = Set(
                plan.weeks.flatMap(\.days).flatMap(\.sessions).compactMap { workout -> UUID? in
                    session.isPlanSessionCompleted(
                        planID: plan.id, sessionID: workout.id,
                        healthWorkouts: health.workouts,
                        strengthHistory: strength.workoutHistory
                    ) ? workout.id : nil
                }
            )
            ATHLTHPlanSurface {
                VStack(alignment: .leading, spacing: 13) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Goals linked to this plan",
                            norwegian: "Mål knyttet til treningsplanen"
                        ),
                        systemImage: "target"
                    )
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.primaryText)

                    ForEach(Array(linkedGoals.enumerated()), id: \.element.id) { index, goal in
                        let evidence = ATHLTHTrainGoalEvidence.evaluate(
                            goal: goal, plan: plan,
                            strengthHistory: strength.workoutHistory,
                            completedSessionIDs: completedSessionIDs
                        )
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(goal.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHTheme.primaryText)
                                Spacer(minLength: 8)
                                Text(index == 0
                                     ? ATHLTHLocalization.choose(english: "Main", norwegian: "Hovedmål")
                                     : ATHLTHLocalization.choose(english: "Secondary", norwegian: "Delmål"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                            if let target = goal.target {
                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "Target", norwegian: "Målverdi"
                                    ) + ": " + target.targetValue.formatted() + " " + target.unit
                                )
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                            if let fraction = evidence.completionFraction {
                                ProgressView(value: fraction)
                                    .tint(ATHLTHTheme.accent)
                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "Verified plan-specific progress",
                                        norwegian: "Dokumentert fremgang i denne planen"
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            } else {
                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "No comparable plan-specific result yet. The plan may still be progressing.",
                                        norwegian: "Ingen sammenlignbare resultater fra denne planen ennå. Planen kan likevel være i fremgang."
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                            if let deadline = goal.deadline {
                                Label(
                                    deadline.formatted(date: .abbreviated, time: .omitted),
                                    systemImage: "calendar"
                                )
                                .font(.caption2)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if index < linkedGoals.count - 1 {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func overallCard(_ progress: TrainingPlanProgressSnapshot) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 13) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Program completion",
                        norwegian: "Gjennomføring av programmet"
                    ),
                    systemImage: "checkmark.circle"
                )
                .font(.headline)
                .foregroundStyle(ATHLTHTheme.primaryText)

                HStack(alignment: .firstTextBaseline) {
                    Text("\(progress.completedSessions) / \(progress.totalSessions)")
                        .font(.system(size: 31, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Spacer()
                    Text("\(Int((progress.completionFraction * 100).rounded())) %")
                        .font(.title3.bold())
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .monospacedDigit()
                }
                ProgressView(value: progress.completionFraction)
                    .tint(ATHLTHTheme.accent)

                HStack(spacing: 15) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "\(progress.skippedSessions) skipped",
                            norwegian: "\(progress.skippedSessions) hoppet over"
                        ),
                        systemImage: "forward.fill"
                    )
                    Label(
                        ATHLTHLocalization.choose(
                            english: "\(progress.missed.count) missed",
                            norwegian: "\(progress.missed.count) ikke gjennomført"
                        ),
                        systemImage: "clock"
                    )
                }
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)

                Text(
                    ATHLTHLocalization.choose(
                        english: "Includes confirmed workout matches and sessions manually marked as completed. Future workouts remain planned.",
                        norwegian: "Inkluderer bekreftede treningsøkter og økter som er markert fullført manuelt. Fremtidige økter forblir planlagt."
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }


    private var recoveryContextCard: some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Recovery & training plan",
                        norwegian: "Restitusjon og treningsplan"
                    ),
                    systemImage: "heart.text.square"
                )
                .font(.headline)
                .foregroundStyle(ATHLTHTheme.primaryText)

                Text(recoveryPlanGuidance)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Label(
                    ATHLTHLocalization.choose(
                        english: "Guidance only. Your plan is not changed automatically.",
                        norwegian: "Kun veiledning. Planen endres ikke automatisk."
                    ),
                    systemImage: "hand.raised"
                )
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
    }

    private var recoveryPlanGuidance: String {
        switch health.recovery.state {
        case .ready:
            return ATHLTHLocalization.choose(
                english: "Your recovery signals are favorable. Follow your plan if you feel ready.",
                norwegian: "Restitusjonssignalene er gode. Følg planen dersom du føler deg klar."
            )
        case .balanced:
            return ATHLTHLocalization.choose(
                english: "Recovery looks balanced. Keep your plan flexible and consider how you feel.",
                norwegian: "Restitusjonen virker balansert. Behold fleksibiliteten i planen og kjenn etter hvordan du føler deg."
            )
        case .takeItEasy:
            return ATHLTHLocalization.choose(
                english: "Some signals are below your baseline. Consider less intensity or extra recovery before a demanding session.",
                norwegian: "Noen signaler ligger under ditt nivå. Vurder lavere intensitet eller ekstra hvile før en krevende økt."
            )
        case .recover:
            return ATHLTHLocalization.choose(
                english: "Your signals are below baseline. Consider rest or low-intensity activity before the next demanding session.",
                norwegian: "Signalene ligger under ditt nivå. Vurder hvile eller aktivitet med lav intensitet før neste krevende økt."
            )
        case .buildingBaseline:
            return ATHLTHLocalization.choose(
                english: "More recent sleep, HRV and resting heart-rate data are needed before comparing recovery with your plan.",
                norwegian: "ATHLTH trenger flere opplysninger om søvn, HRV og hvilepuls før restitusjonen kan vurderes opp mot treningsplanen."
            )
        }
    }

    private func strengthCard(_ report: TrainingPlanStrengthReport) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Recorded strength",
                        norwegian: "Registrert styrke"
                    ),
                    systemImage: "dumbbell.fill"
                )
                .font(.headline)
                .foregroundStyle(ATHLTHTheme.primaryText)

                HStack(spacing: 12) {
                    metric(
                        value: "\(report.loggedSessionCount)",
                        caption: ATHLTHLocalization.choose(
                            english: "Logged sessions",
                            norwegian: "Loggførte økter"
                        )
                    )
                    metric(
                        value: "\(report.totalPerformedStrengthSets)",
                        caption: ATHLTHLocalization.choose(
                            english: "Work sets",
                            norwegian: "Arbeidssett"
                        )
                    )
                    metric(
                        value: report.totalRecordedVolumeKilograms
                            .formatted(.number.precision(.fractionLength(0))) + " kg",
                        caption: ATHLTHLocalization.choose(
                            english: "Volume",
                            norwegian: "Volum"
                        )
                    )
                }
                Text(
                    ATHLTHLocalization.choose(
                        english: "Volume means recorded weight × reps. Timed sets, unloaded movements and warm-up sets are not assigned made-up kilogram values.",
                        norwegian: "Volum betyr registrert vekt × repetisjoner. Tidsbaserte sett, øvelser uten oppgitt vekt og oppvarmingssett får ikke beregnet kunstige kilo."
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func exerciseCard(_ report: TrainingPlanStrengthReport) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Exercise development",
                        norwegian: "Utvikling per øvelse"
                    ),
                    systemImage: "chart.line.uptrend.xyaxis"
                )
                .font(.headline)

                if report.exerciseSummaries.isEmpty {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Recorded exercise details will appear here after you complete a planned strength session.",
                            norwegian: "Øvelsesresultatene vises her når du har gjennomført en planlagt styrkeøkt."
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                } else {
                    let displayed = showAllExercises
                        ? report.exerciseSummaries
                        : Array(report.exerciseSummaries.prefix(5))

                    ForEach(displayed) { exercise in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(exercise.name)
                                    .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 8)
                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "\(exercise.loggedSessions) sessions",
                                        norwegian: "\(exercise.loggedSessions) økter"
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 12) {
                                Label(
                                    "\(exercise.workingSets)",
                                    systemImage: "checkmark.circle"
                                )
                                Text(
                                    exercise.volumeKilograms.formatted(
                                        .number.precision(.fractionLength(0))
                                    ) + " kg"
                                )
                                if let maximum = exercise.peakWeightKilograms {
                                    Label(
                                        maximum.formatted(
                                            .number.precision(.fractionLength(0...1))
                                        ) + " kg",
                                        systemImage: "arrow.up"
                                    )
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .monospacedDigit()
                        }
                        if exercise.id != displayed.last?.id {
                            Divider().opacity(0.4)
                        }
                    }

                    if report.exerciseSummaries.count > 5 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showAllExercises.toggle()
                            }
                        } label: {
                            Label(
                                showAllExercises
                                    ? ATHLTHLocalization.choose(
                                        english: "Show fewer exercises",
                                        norwegian: "Vis færre øvelser"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Show all exercises",
                                        norwegian: "Vis alle øvelser"
                                    ),
                                systemImage: showAllExercises
                                    ? "chevron.up" : "chevron.down"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                }

                Text(
                    ATHLTHLocalization.choose(
                        english: "Working sets · recorded total load · highest logged working weight. Exercises with different names are not automatically treated as identical.",
                        norwegian: "Arbeidssett · registrert totalbelastning · høyeste loggførte arbeidsvekt. Øvelser med ulike navn slås ikke automatisk sammen."
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func adjustmentCard(
        _ advice: [TrainingPlanLoadAdvisor.Advice]
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 13) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Adjusting your next workout",
                        norwegian: "Tilpass neste økt"
                    ),
                    systemImage: "slider.horizontal.3"
                )
                .font(.headline)

                Text(
                    ATHLTHLocalization.choose(
                        english: "Conservative suggestions based on achieved rep targets, prescribed weight and logged reps in reserve (RIR).",
                        norwegian: "Forsiktige forslag basert på oppnådde repetisjonsmål, planlagt vekt og registrerte repetisjoner i reserve (RIR)."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                ForEach(advice) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(item.exerciseName)
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 4)
                            Text(
                                item.workoutDate.formatted(
                                    date: .abbreviated,
                                    time: .omitted
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }

                        Text(guidanceTitle(item.verdict))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)

                        if let kilograms = item.suggestedNextWeightKilograms {
                            Label(
                                ATHLTHLocalization.format(
                                    english: "Consider %.1f kg next time",
                                    norwegian: "Vurder %.1f kg neste gang",
                                    kilograms
                                ),
                                systemImage: "scalemass"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                        }

                        Text(guidanceExplanation(item.verdict))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if item.id != advice.last?.id {
                        Divider().opacity(0.45)
                    }
                }

                Label(
                    ATHLTHLocalization.choose(
                        english: "Advisory only. The plan is never changed automatically.",
                        norwegian: "Kun anbefalinger. Treningsplanen endres aldri automatisk."
                    ),
                    systemImage: "hand.raised"
                )
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
    }

    private func guidanceTitle(
        _ verdict: TrainingPlanLoadAdvisor.Verdict
    ) -> String {
        switch verdict {
        case .considerIncrease:
            return ATHLTHLocalization.choose(
                english: "A small increase may be appropriate",
                norwegian: "En liten økning kan vurderes"
            )
        case .targetMet:
            return ATHLTHLocalization.choose(
                english: "Targets met",
                norwegian: "Målene er oppnådd"
            )
        case .reviewTargets:
            return ATHLTHLocalization.choose(
                english: "Review the next session",
                norwegian: "Vurder neste økt"
            )
        }
    }

    private func guidanceExplanation(
        _ verdict: TrainingPlanLoadAdvisor.Verdict
    ) -> String {
        switch verdict {
        case .considerIncrease:
            return ATHLTHLocalization.choose(
                english: "All planned working sets were achieved at their specified load, with at least 2 actual reps in reserve. Consider a small, controlled load increase next time.",
                norwegian: "Alle planlagte arbeidssett ble gjennomført med oppgitt belastning og minst 2 faktiske repetisjoner i reserve. Vurder en liten og kontrollert vektøkning neste gang."
            )
        case .targetMet:
            return ATHLTHLocalization.choose(
                english: "The recorded reps reached the plan. Maintain the load until effort and execution support further progression.",
                norwegian: "Registrerte repetisjoner nådde målet. Behold belastningen til innsats og utførelse tilsier videre progresjon."
            )
        case .reviewTargets:
            return ATHLTHLocalization.choose(
                english: "The planned work sets, reps or prescribed load were not all achieved. Consider keeping the same load or adjusting the next workout.",
                norwegian: "Ikke alle planlagte sett, repetisjoner eller belastningsmål ble oppnådd. Vurder å beholde belastningen eller justere neste økt."
            )
        }
    }

    private func muscleCard(_ report: TrainingPlanStrengthReport) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Muscle-group focus",
                        norwegian: "Muskelgrupper"
                    ),
                    systemImage: "figure.strengthtraining.traditional"
                )
                .font(.headline)

                HStack(spacing: 14) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Planned",
                            norwegian: "Planlagt"
                        ),
                        systemImage: "circle.fill"
                    )
                    .foregroundStyle(ATHLTHTheme.accentDeep.opacity(0.6))

                    Label(
                        ATHLTHLocalization.choose(
                            english: "Logged",
                            norwegian: "Loggført"
                        ),
                        systemImage: "circle.fill"
                    )
                    .foregroundStyle(ATHLTHTheme.vitality)
                }
                .font(.caption2)

                if report.muscles.isEmpty {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Add exercises to your strength days to see the distribution.",
                            norwegian: "Legg til øvelser på styrkedagene for å se fordelingen."
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                } else {
                    let visible = showAllMuscles
                        ? report.muscles
                        : Array(report.muscles.prefix(6))

                    ForEach(visible) { muscle in
                        muscleRow(muscle)
                    }

                    if report.muscles.count > 6 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showAllMuscles.toggle()
                            }
                        } label: {
                            Label(
                                showAllMuscles
                                    ? ATHLTHLocalization.choose(
                                        english: "Show fewer",
                                        norwegian: "Vis færre"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Show all muscles",
                                        norwegian: "Vis alle muskelgrupper"
                                    ),
                                systemImage: showAllMuscles
                                    ? "chevron.up" : "chevron.down"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                }

                Text(
                    ATHLTHLocalization.choose(
                        english: "Primary muscle groups only. One compound exercise may count toward several muscles; this is a set distribution, not a measure of muscle growth.",
                        norwegian: "Kun primære muskelgrupper. Én sammensatt øvelse kan telle på flere muskler. Dette viser settfordeling, ikke målt muskelvekst."
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func muscleRow(_ muscle: TrainingPlanStrengthReport.Muscle) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(muscle.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(
                    ATHLTHLocalization.choose(
                        english: "\(muscle.plannedWorkingSets) planned · \(muscle.performedWorkingSets) logged",
                        norwegian: "\(muscle.plannedWorkingSets) planlagt · \(muscle.performedWorkingSets) registrert"
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            GeometryReader { geometry in
                let total = max(muscle.plannedWorkingSets, muscle.performedWorkingSets, 1)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(ATHLTHTheme.accent.opacity(0.12))
                    Capsule()
                        .fill(ATHLTHTheme.accentDeep.opacity(0.48))
                        .frame(
                            width: geometry.size.width
                                * CGFloat(muscle.plannedWorkingSets)
                                / CGFloat(total)
                        )
                    Capsule()
                        .fill(ATHLTHTheme.vitality)
                        .frame(
                            width: geometry.size.width
                                * CGFloat(muscle.performedWorkingSets)
                                / CGFloat(total)
                        )
                        .frame(height: 4)
                }
            }
            .frame(height: 8)
        }
    }

    private func weeklyCard(
        _ report: TrainingPlanStrengthReport,
        currentWeek: Int
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Week-by-week",
                        norwegian: "Uke for uke"
                    ),
                    systemImage: "calendar"
                )
                .font(.headline)

                let visible = showAllWeeks
                    ? report.weeks
                    : Array(report.weeks.prefix(8))

                ForEach(visible) { week in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "Week \(week.number)",
                                        norwegian: "Uke \(week.number)"
                                    )
                                )
                                .font(.subheadline.weight(.semibold))
                                if week.number == currentWeek {
                                    Circle()
                                        .fill(ATHLTHTheme.accentDeep)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "\(week.plannedSessions) sessions planned · \(week.loggedStrengthSessions) strength sessions logged",
                                    norwegian: "\(week.plannedSessions) økter planlagt · \(week.loggedStrengthSessions) styrkeøkter loggført"
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 0)

                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(week.performedWorkingSets) / \(week.plannedWorkingSets)")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Logged / planned sets",
                                    norwegian: "Logget / planlagte sett"
                                )
                            )
                            .font(.system(size: 10)).minimumScaleFactor(0.8)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)

                    if week.id != visible.last?.id {
                        Divider().opacity(0.4)
                    }
                }

                if report.weeks.count > 8 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showAllWeeks.toggle()
                        }
                    } label: {
                        Label(
                            showAllWeeks
                                ? ATHLTHLocalization.choose(
                                    english: "Show fewer weeks",
                                    norwegian: "Vis færre uker"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Show all weeks",
                                    norwegian: "Vis alle uker"
                                ),
                            systemImage: showAllWeeks
                                ? "chevron.up" : "chevron.down"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                }
            }
        }
    }

    private func metric(value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.72)
                .lineLimit(1)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sourceNote: some View {
        Text(
            ATHLTHLocalization.choose(
                english: "Detailed sets and volume are based only on completed ATHLTH strength logs explicitly linked to this plan. Apple Health and manually completed sessions can count toward overall completion, but cannot provide exercise-level numbers here.",
                norwegian: "Detaljerte sett og volum hentes bare fra fullførte ATHLTH-styrkelogger som er knyttet direkte til planen. Apple Health og manuelt fullførte økter kan telle i total fremdrift, men gir ikke øvelsesdetaljer her."
            )
        )
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
    }
}
