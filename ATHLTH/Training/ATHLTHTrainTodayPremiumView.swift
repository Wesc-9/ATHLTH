import SwiftUI

/// A personal recommendation replaces the history shortcut only when
/// the calendar is genuinely open. Even a scheduled rest day is deliberate
/// and must not be replaced by a suggested workout.
enum ATHLTHTrainTodayDailyAdvicePolicy {
    static func isVisible(
        scheduledItemCount: Int,
        hasRecordedWorkoutToday: Bool,
        hasActiveWorkout: Bool,
        hasPersonalizedAdvice: Bool
    ) -> Bool {
        scheduledItemCount == 0 &&
        !hasRecordedWorkoutToday &&
        !hasActiveWorkout &&
        hasPersonalizedAdvice
    }
}

/// The light "I dag" surface is deliberately separate from workout recording.
/// Plans feed this view, while launching still goes through ATHLTHTrainView.
struct ATHLTHTrainTodayPremiumView: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var goalStore: GoalStore
    @ObservedObject var workoutCatalog: WorkoutTemplateCatalogStore
    /// Inactive Train tabs must not start network or catalog decoding work
    /// while the user is animating between Home and another destination.
    var isActive = true

    let plan: TrainingPlan?
    let sessions: [PlannedSession]
    let standaloneSessions: [PlannedSession]
    let completedIDs: Set<UUID>
    let healthCompletedIDs: Set<UUID>
    let completionFraction: Double
    let planPosition: String
    let hasActiveWorkout: Bool
    let activeWorkoutKind: WorkoutKind?
    let lastCompletedWorkoutKind: WorkoutKind?
    /// Live recorder-owned content replaces the scheduled action while active.
    let activeWorkoutCard: AnyView?
    let hasRecordedWorkoutToday: Bool
    /// A history-backed recommendation is shown only on genuinely open days.
    /// The parent owns its cached assessment and the existing launch flow.
    let dailyRecommendation: HomeDailyRecommendationPolicy.Advice?
    let onShowDailyRecommendationDetails: () -> Void
    let onChooseDailyRecommendedWorkout: (HomeDailyRecommendationPolicy.Advice) -> Void
    /// Already filtered for a reliable, recent HealthKit baseline by the parent.
    let todaysReadiness: RecoveryReadinessSummary?
    /// Most recently registered body mass from Apple Health, when accessible.
    let latestHealthWeightKilograms: Double?
    let onChooseSuggestedWorkout: (WorkoutTemplateCatalogEntry) -> Void
    let onOpenPlan: () -> Void
    let onCreatePlan: () -> Void
    let onOpenLibrary: () -> Void
    let onOpenWorkouts: () -> Void
    let onStartWorkout: (PlannedSession, Bool) -> Void
    let onWorkoutDetails: (PlannedSession, Bool) -> Void
    let onOpenStandaloneWorkout: (PlannedSession) -> Void
    /// Long-press actions are handled by the owning validated launch flow.
    let onSendWorkoutToWatch: (PlannedSession) -> Void
    let onDelayWorkout: (PlannedSession, TimeInterval) -> Void
    /// Changes only the selected unfinished workout after explicit approval.
    let onAcceptAlternative: (
        PlannedSession, ATHLTHDailyWorkoutAlternativeAdvisor.Suggestion
    ) -> Void
    let onUndoAlternative: (PlannedSession) -> Void

    @State private var reportedEnergy: Int?
    @State private var reportedStress: Int?
    @State private var reportedSoreness: Int?
    @State private var reportedMotivation: Int?
    @State private var reportedSleep: Int?
    @State private var reportedIllness: Bool?
    @State private var reportedMuscles: [String: RecoverySorenessLevel] = [:]
    @State private var pendingSwap: PendingSwap?
    @State private var customDelayWorkout: PlannedSession?
    @State private var customDelayMinutes = 2

    private struct PendingSwap {
        let workout: PlannedSession
        let suggestion: ATHLTHDailyWorkoutAlternativeAdvisor.Suggestion
    }

    private var selfReportedSignals: ATHLTHDailyWorkoutAlternativeAdvisor.Signals {
        .init(energy: reportedEnergy, stress: reportedStress,
              overallSoreness: reportedSoreness,
              muscleRatings: reportedMuscles, readiness: todaysReadiness,
              motivation: reportedMotivation, sleepQuality: reportedSleep, feelsUnwell: reportedIllness)
    }

    private func reloadCheckIn() {
        let current = RecoverySorenessStore(accountID: session.profile.userID)
        if reportedMotivation != current.todayMotivation { reportedMotivation = current.todayMotivation }
        if reportedSleep != current.todayEntry?.sleepQuality { reportedSleep = current.todayEntry?.sleepQuality }
        if reportedIllness != current.todayEntry?.feelsUnwell { reportedIllness = current.todayEntry?.feelsUnwell }
        if reportedEnergy != current.todayEnergy { reportedEnergy = current.todayEnergy }
        if reportedStress != current.todayStress { reportedStress = current.todayStress }
        if reportedSoreness != current.todayOverallSoreness {
            reportedSoreness = current.todayOverallSoreness
        }
        if reportedMuscles != current.todayRatings { reportedMuscles = current.todayRatings }
    }
    let onQuickTrain: (WorkoutKind) -> Void
    let onQuickCycling: () -> Void
    let onQuickCustom: (CustomQuickWorkoutActivity) -> Void
    let onQuickFreeTraining: () -> Void
    let onCompetition: () -> Void
    let onGhost: () -> Void

    @State private var quickActivityTapCounts: [String: Int] = [:]
    @State private var temporarilyFeaturedGoalID: UUID?


    private let ink = ATHLTHTrainDesign.ink
    private let muted = ATHLTHTrainDesign.secondary
    private let champagne = ATHLTHTrainDesign.bronze
    private let hairline = ATHLTHTrainDesign.rule

    // Diagnostic stages are deliberately explicit. The default preserves all
    // functionality; launch arguments allow device tests to isolate each group.
    private var diagnosticStage: Int {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-ATHLTHTrainTodayStage"),
              arguments.indices.contains(index + 1),
              let stage = Int(arguments[index + 1]) else { return 4 }
        return min(4, max(1, stage))
    }

    @ViewBuilder
    private var goalAndPlanCards: some View {
        if let plan {
            VStack(spacing: 9) {
                ATHLTHTrainDeferredContent { AnyView(activePlanSection(plan)) }
                ATHLTHTrainDeferredContent { AnyView(activeGoalSection) }
            }
        } else {
            ATHLTHTrainDeferredContent { AnyView(activeGoalSection) }
        }
    }

    // Select a single status before constructing any SwiftUI subtree.
    @inline(never)
    private func makeDailyStatusCard() -> AnyView {
        if hasActiveWorkout, let activeWorkoutCard { return activeWorkoutCard }
        if let plan {
            let scheduled = sessions.filter { !$0.isExplicitRestDay }
            if scheduled.isEmpty && sessions.contains(where: \.isExplicitRestDay) {
                return AnyView(VStack(spacing: 8) {
                    ATHLTHTrainDeferredContent { AnyView(restDayCard) }
                    if let swapped = sessions.first(where: {
                        $0.isExplicitRestDay && $0.dailyAlternativeOriginal != nil
                    }) {
                        ATHLTHTrainDeferredContent { AnyView(undoAlternativeRow(swapped)) }
                    }
                })
            }
            if !scheduled.isEmpty && scheduled.allSatisfy({ completedIDs.contains($0.id) }) {
                return AnyView(completedTodayCard(plan))
            }
            if let workout = primaryWorkout {
                return AnyView(workoutCard(workout, plan: plan))
            }
            if !hasRecordedWorkoutToday && sessions.isEmpty,
               standaloneSessions.isEmpty, let dailyRecommendation {
                return AnyView(dailyRecommendationCard(dailyRecommendation))
            }
            if !standaloneSessions.isEmpty { return AnyView(EmptyView()) }
        } else {
            if !standaloneSessions.isEmpty { return AnyView(EmptyView()) }
            if !hasRecordedWorkoutToday, let dailyRecommendation {
                return AnyView(dailyRecommendationCard(dailyRecommendation))
            }
        }
        return AnyView(adaptiveOpenDayCard)
    }

    @ViewBuilder
    private var additionalWorkoutOptions: some View {
            if primaryWorkout != nil {
                DisclosureGroup {
                    ATHLTHTrainDeferredContent { AnyView(suggestedWorkoutSection) }
                        .padding(.top, 12)
                        .task { await workoutCatalog.refresh() }
                } label: {
                    Label(tr("More training options", "Flere treningsmuligheter"),
                          systemImage: "sparkles")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ink)
                        .frame(minHeight: 48)
                }
                .tint(champagne)
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ATHLTHTrainDesign.cardSpacing) {
            if diagnosticStage >= 2 {
                ATHLTHTrainDeferredContent { AnyView(goalAndPlanCards) }
            }
            if diagnosticStage >= 3 {
                ATHLTHTrainDeferredContent { makeDailyStatusCard() }
                ATHLTHTrainDeferredContent { AnyView(remainingTodaySection) }
                ATHLTHTrainDeferredContent { AnyView(standaloneTodaySection) }
            }
            ATHLTHTrainDeferredContent { AnyView(quickTrainSection) }
            if diagnosticStage >= 4 {
                ATHLTHTrainDeferredContent { AnyView(competitionSection) }
                    .frame(maxWidth: .infinity)
                ATHLTHTrainDeferredContent { AnyView(ghostRaceShortcut) }
                    .frame(maxWidth: .infinity)
                ATHLTHTrainDeferredContent { AnyView(additionalWorkoutOptions) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: isActive) {
            guard isActive else { return }
            quickActivityTapCounts = ATHLTHQuickActivityUsage.counts(for: session.profile.userID)
            reloadCheckIn()
        }
        .task(id: session.profile.userID) {
            quickActivityTapCounts = ATHLTHQuickActivityUsage.counts(for: session.profile.userID)
            temporarilyFeaturedGoalID = nil
        }
        .sheet(item: $customDelayWorkout) { workout in
            NavigationStack {
                Form {
                    Section {
                        Stepper(value: $customDelayMinutes, in: 1...120) {
                            Text(tr("Start in \(customDelayMinutes) minutes",
                                    "Start om \(customDelayMinutes) minutter"))
                        }
                    } footer: {
                        Text(tr(
                            "The iPhone opens the workout start flow when the timer ends in the foreground. If locked, a reminder can be shown instead.",
                            "iPhone åpner oppstarten når nedtellingen er ferdig og appen er aktiv. Er telefonen låst, kan du få en påminnelse i stedet."
                        ))
                    }
                }
                .navigationTitle(tr("Delayed start", "Utsatt oppstart"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancel", "Avbryt")) {
                            customDelayWorkout = nil
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Set start", "Velg oppstart")) {
                            onDelayWorkout(workout, TimeInterval(customDelayMinutes * 60))
                            customDelayWorkout = nil
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .onReceive(NotificationCenter.default.publisher(
            for: Notification.Name("athlth.dailyCheckInDidUpdate")
        )) { _ in
            reloadCheckIn()
        }
        .confirmationDialog(
            tr("Swap today's workout?", "Bytte dagens økt?"),
            isPresented: Binding(
                get: { pendingSwap != nil },
                set: { if !$0 { pendingSwap = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pendingSwap {
                Button(tr("Use", "Bruk") + " " + pendingSwap.suggestion.title) {
                    onAcceptAlternative(pendingSwap.workout, pendingSwap.suggestion)
                    self.pendingSwap = nil
                }
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {
                pendingSwap = nil
            }
        } message: {
            Text(tr(
                "Only this unfinished workout changes. The original stays available to restore.",
                "Kun denne ufullførte økten endres. Du kan når som helst gjenopprette den opprinnelige økten."
            ))
        }
    }


    private var primaryWorkout: PlannedSession? {
        let workouts = sessions.filter { !$0.isExplicitRestDay }
        return workouts.first { !completedIDs.contains($0.id) } ?? workouts.first
    }

    /// Show an actual alternative and its reason immediately after the
    /// workout. The athlete never has to open a generic 'Adjust' tile to
    /// discover the recommendation.
    /// All actionable alternatives are visible without an intermediary tile,
    /// dropdown or navigation. The two safest choices for each signal are
    /// shown directly beneath the primary workout action.
    @inline(never)
    private func alternativeRecommendationCard(
        for workout: PlannedSession,
        alternatives: [ATHLTHDailyWorkoutAlternativeAdvisor.Suggestion]
    ) -> some View {
        let suggestion = alternatives[0]

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(tr("ATHLTH SUGGESTS", "ATHLTH FORESLÅR"))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Spacer()
            }

            Text(suggestion.reason)
                .font(.caption)
                .foregroundStyle(ink)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                ForEach(alternatives) { option in
                    Button {
                        pendingSwap = PendingSwap(
                            workout: workout, suggestion: option)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: option.choice.symbol)
                                .font(.caption.weight(.semibold))
                            Text(option.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity, minHeight: 45)
                        .foregroundStyle(
                            option.id == suggestion.id
                                ? Color.white : ATHLTHPlanDesign.accentInk)
                        .background(
                            option.id == suggestion.id
                                ? ATHLTHPlanDesign.accentInk
                                : Color.white.opacity(0.90),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(
                                    option.id == suggestion.id
                                        ? Color.clear : ATHLTHPlanDesign.outline,
                                    lineWidth: 0.8)
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(tr(
                        "Review a replacement for today's workout",
                        "Bekreft et alternativ til dagens økt"))
                }
            }

            Text(tr("Your plan changes only after confirmation.",
                    "Planen endres først når du bekrefter."))
                .font(.system(size: 10))
                .foregroundStyle(muted)
        }
        .padding(12)
        .background(
            LinearGradient(
                colors: [ATHLTHPlanDesign.selectedSurface,
                         ATHLTHPlanDesign.warmSurface],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 15)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.7)
        }
    }

    private func undoAlternativeRow(_ workout: PlannedSession) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            Text(tr("Today's alternative selected",
                    "Dagens alternative økt er valgt"))
                .font(.caption.weight(.medium))
                .foregroundStyle(ink)
            Spacer()
            Button(tr("Undo", "Angre")) {
                onUndoAlternative(workout)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
        }
        .padding(12)
        .background(ATHLTHPlanDesign.selectedSurface,
                    in: RoundedRectangle(cornerRadius: 13))
    }

    private var restDayCard: some View {
        ATHLTHTodayCompactCard(
            eyebrow: tr("REST DAY", "HVILEDAG"),
            title: tr("Recovery is on the schedule", "Restitusjon er planlagt"),
            detail: tr("View the day in your training plan.", "Se dagen i treningsplanen."),
            symbol: "moon.stars",
            actionTitle: tr("View plan", "Se treningsplanen"),
            action: onOpenPlan
        )
    }

    @inline(never)
    private func workoutCard(
        _ workout: PlannedSession, plan: TrainingPlan
    ) -> some View {
        let finished = completedIDs.contains(workout.id)
        let healthCompleted = healthCompletedIDs.contains(workout.id)
        let canStart = !finished && !hasActiveWorkout
        return VStack(alignment: .leading, spacing: 10) {
            ATHLTHTodayCompactCard(
                eyebrow: tr("TODAY'S WORKOUT", "DAGENS ØKT"),
                title: workout.title,
                detail: [workout.kind.title, workout.durationMinutes.map { "\($0) min" }]
                    .compactMap { $0 }.joined(separator: " · "),
                symbol: finished ? "checkmark.circle.fill" : workout.kind.systemImage,
                actionTitle: canStart ? tr("Start workout", "Start økt") : tr("View workout", "Se økten"),
                action: {
                    if canStart { onStartWorkout(workout, healthCompleted) }
                    else { onWorkoutDetails(workout, healthCompleted) }
                }
            )
            .contextMenu {
                Button(tr("Workout details", "Øktdetaljer")) {
                    onWorkoutDetails(workout, healthCompleted)
                }
                Button(tr("Open training plan", "Åpne treningsplan"), action: onOpenPlan)
                if canStart {
                    Button(tr("Start now", "Start nå")) { onStartWorkout(workout, healthCompleted) }
                    ForEach([30, 60, 300, 600], id: \.self) { seconds in
                        Button(seconds == 30 ? tr("30 seconds", "30 sekunder")
                            : tr("\(seconds / 60) minutes", "\(seconds / 60) minutter")) {
                            onDelayWorkout(workout, TimeInterval(seconds))
                        }
                    }
                    Button(tr("Choose duration…", "Velg tid …")) {
                        customDelayMinutes = 2
                        customDelayWorkout = workout
                    }
                    if [.running, .walking, .strength].contains(workout.kind) {
                        Button(tr("Send to Apple Watch", "Send til Apple Watch")) {
                            onSendWorkoutToWatch(workout)
                        }
                    }
                }
            }
            Button(tr("View workout details", "Se øktdetaljer")) {
                onWorkoutDetails(workout, healthCompleted)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(champagne)
            if workout.dailyAlternativeOriginal != nil {
                ATHLTHTrainDeferredContent { AnyView(undoAlternativeRow(workout)) }
            } else if canStart {
                ATHLTHTrainDeferredContent {
                    let alternatives = Array(ATHLTHDailyWorkoutAlternativeAdvisor
                        .suggestions(for: workout, signals: selfReportedSignals).prefix(2))
                    if alternatives.isEmpty { return AnyView(EmptyView()) }
                    return AnyView(alternativeRecommendationCard(for: workout, alternatives: alternatives))
                }
            }
        }
    }

    /// Keep every scheduled session reachable even while the recorder owns
    /// the main card. Opening details never launches a second recording.
    private var remainingTodaySection: some View {
        let remaining = ATHLTHTrainTodayAgendaPolicy.remainingSessions(
            sessions,
            primaryWorkoutID: primaryWorkout?.id,
            completedIDs: completedIDs,
            hasPlan: plan != nil,
            hasActiveWorkout: hasActiveWorkout
        )
        return VStack(alignment: .leading, spacing: 12) {
            if !remaining.isEmpty {
                Text(tr("ALSO TODAY", "OGSÅ I DAG"))
                    .font(.caption.weight(.semibold))
                    .tracking(1.4)
                    .foregroundStyle(champagne)
                ForEach(remaining) { workout in
                    Button {
                        onWorkoutDetails(workout, healthCompletedIDs.contains(workout.id))
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: completedIDs.contains(workout.id)
                                  ? "checkmark.circle.fill" : workout.kind.systemImage)
                                .foregroundStyle(champagne)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(workout.title)
                                    .font(.headline)
                                    .foregroundStyle(ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                ATHLTHPlannedWorkoutSummaryView(workout: workout)
                                if completedIDs.contains(workout.id) {
                                    Text(tr("Completed", "Fullført"))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(champagne)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(16)
                        .premiumTrainSurface(line: hairline)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
    // The primary CTA launches the existing workout setup, never a new
    // recording engine or an unsafely reconstructed historical session.
    private var openDayChoice: ATHLTHTrainOpenDayPolicy.Choice {
        ATHLTHTrainOpenDayPolicy.choose(
            hasRecordedToday: hasRecordedWorkoutToday,
            lastCompletedKind: lastCompletedWorkoutKind,
            activePrimaryGoal: primaryTrainGoal,
            quickTaps: quickActivityTapCounts,
            hasLibrarySuggestion: !suggestedWorkouts.isEmpty
        )
    }

    private func familiarQuickActivity(_ kind: WorkoutKind) -> QuickActivity {
        switch kind {
        case .running: return .running
        case .walking: return .walking
        case .strength: return .strength
        case .mobility: return .custom
        case .recovery, .custom: return .custom
        }
    }

    /// Reuse the existing open-day card footprint. A scheduled session,
    /// explicit rest day, live workout or completed recording takes priority.
    /// No second recommendation card is added elsewhere on Today.
    @inline(never)
    private func dailyRecommendationCard(
        _ advice: HomeDailyRecommendationPolicy.Advice
    ) -> some View {
        // A cheap eligibility check: never construct a temporary workout
        // (with a fresh UUID and step graph) during SwiftUI body evaluation.
        let hasWorkout: Bool
        switch advice.suggestedWorkout {
        case .restDay, .planned:
            hasWorkout = false
        case .historicalStrength:
            hasWorkout = advice.strengthSession != nil
        default:
            hasWorkout = true
        }
        return VStack(alignment: .leading, spacing: 8) {
            ATHLTHTodayCompactCard(
                eyebrow: tr("TODAY'S RECOMMENDATION", "DAGENS ANBEFALING"),
                title: advice.suggestedTitle.isEmpty ? advice.title : advice.suggestedTitle,
                detail: advice.shortDescription,
                symbol: "sparkles",
                actionTitle: hasWorkout ? tr("Choose workout", "Velg økt") : tr("See recommendation", "Se anbefaling"),
                onOpenLibrary: onOpenLibrary,
                action: {
                    if hasWorkout { onChooseDailyRecommendedWorkout(advice) }
                    else { onShowDailyRecommendationDetails() }
                }
            )
            HStack {
                Button(tr("Why this recommendation?", "Hvorfor denne anbefalingen?"), action: onShowDailyRecommendationDetails)
                Spacer()
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(champagne)
        }
        .accessibilityIdentifier("athlth-train-today-daily-recommendation")
    }

    private var adaptiveOpenDayCard: some View {
        let choice = openDayChoice
        let kind: QuickActivity?
        let eyebrow: String
        let title: String
        let detail: String


        switch choice {
        case .trainedToday:
            kind = nil
            eyebrow = tr("TRAINING RECORDED", "ØKT REGISTRERT")
            title = tr("You've trained today", "Du har trent i dag")
            detail = tr(
                "Your completed workout is in your history. Explore options if you want to plan ahead.",
                "Den fullførte økten ligger i historikken. Utforsk alternativer om du vil planlegge videre."
            )
        case .familiar(let workout):
            let activity = familiarQuickActivity(workout)
            kind = activity
            eyebrow = tr("BASED ON YOUR HISTORY", "BASERT PÅ HISTORIKKEN DIN")
            title = activity.title
            detail = tr(
                "You completed this activity previously. Start a new session with the familiar setup.",
                "Du har trent denne aktiviteten tidligere. Start en ny økt med det vanlige oppsettet."
            )
        case .goal(let workout):
            let activity = familiarQuickActivity(workout)
            kind = activity
            eyebrow = tr("CONNECTED TO YOUR GOAL", "KNYTTET TIL MÅLET DITT")
            title = activity.title
            detail = tr(
                "Your selected goal explicitly relates to this activity. Choose the workout that suits you today.",
                "Hovedmålet ditt er knyttet til denne aktiviteten. Velg økten som passer deg i dag."
            )
        case .favorite(let key):
            let activity = QuickActivity(rawValue: key) ?? .running
            kind = activity
            eyebrow = tr("YOUR FREQUENT CHOICE", "DITT VANLIGE VALG")
            title = activity.title
            detail = tr(
                "You often open this activity. Choose your workout details before starting.",
                "Du velger ofte denne aktiviteten. Velg øktdetaljer før du starter."
            )
        case .library:
            kind = nil
            eyebrow = tr("EXPLORE A WORKOUT", "UTFORSK EN ØKT")
            title = suggestedWorkouts.first?.title ?? tr("Find an activity", "Finn en aktivitet")
            detail = tr(
                "A workout from the existing library. Review the steps before deciding.",
                "En økt fra treningsbiblioteket. Se gjennom innholdet før du bestemmer deg."
            )
        case .explore:
            kind = nil
            eyebrow = tr("YOUR DAY, YOUR CHOICE", "DIN DAG, DITT VALG")
            title = tr("Find your next session", "Finn din neste økt")
            detail = tr(
                "Nothing is scheduled. Explore the library, start a familiar activity or take a rest day.",
                "Ingen økt er planlagt. Utforsk biblioteket, start en aktivitet eller velg en hviledag."
            )
        }

        return ATHLTHTodayCompactCard(
            eyebrow: eyebrow, title: title, detail: detail,
            symbol: kind == nil ? "square.grid.2x2" : "play.circle",
            actionTitle: kind == nil ? tr("Explore workouts", "Utforsk økter") : tr("Set up workout", "Velg økt"),
            onOpenLibrary: onOpenLibrary,
            action: {
                if let kind { openQuickActivity(kind) }
                else if case .library = choice, let suggestion = suggestedWorkouts.first {
                    onChooseSuggestedWorkout(suggestion)
                } else { onOpenLibrary() }
            }
        )
    }


    // Curated and published recipes share a single source, so useful strength
    // suggestions remain available offline as well as online.
    private var suggestedWorkouts: [WorkoutTemplateCatalogEntry] {
        return TrainWorkoutSuggestionPolicy.pick(
            workoutCatalog.entries, preferredKind: primaryWorkout?.kind
        )
    }

    @ViewBuilder
    private var suggestedWorkoutSection: some View {
        let suggestions = suggestedWorkouts
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("Popular from the library", "Populært fra biblioteket"))
                        .font(ATHLTHTrainDesign.sectionHeading)
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)
                    Spacer(minLength: 6)
                    Button(action: onOpenLibrary) {
                        HStack(spacing: 5) {
                            Text(tr("See all", "Se alle"))
                            Image(systemName: "chevron.right")
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(muted)
                    }
                    .buttonStyle(.plain)
                }
                HStack(alignment: .top, spacing: 10) {
                    ForEach(suggestions.prefix(2)) { entry in
                        Button {
                            onChooseSuggestedWorkout(entry)
                        } label: {
                            HStack(spacing: 8) {
                                Image(suggestionImage(for: entry))
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 65, height: 76)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(ink)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(suggestionSubtitle(entry))
                                        .font(.system(size: 11))
                                        .foregroundStyle(muted)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(muted)
                            }
                            .padding(7)
                            .frame(maxWidth: .infinity, minHeight: 90,
                                   alignment: .leading)
                            .athlthTrainEditorialCard(compact: true)
                            .contentShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func suggestionImage(
        for entry: WorkoutTemplateCatalogEntry
    ) -> String {
        switch entry.category.lowercased() {
        case "strength", "gym": return "StrengthQuickHero"
        case "walking", "hiking": return "GoalWalking"
        case "recovery", "mobility", "yoga": return "GoalRecovery"
        case "running", "cardio", "interval": return "GoalRunning"
        default: return "TrainHero"
        }
    }

    private func suggestionSubtitle(_ entry: WorkoutTemplateCatalogEntry) -> String {
        var parts = [entry.categoryTitle]
        if let minutes = entry.estimatedDurationMinutes, minutes > 0 {
            parts.append("\(minutes) min")
        }
        parts.append(tr(
            "\(entry.blocks.count) steps",
            "\(entry.blocks.count) steg"
        ))
        return parts.joined(separator: " · ")
    }

    // Shortcuts reuse the existing training library. No new recommendation
    // engine or Quick Train changes are needed for this navigation improvement.
    @inline(never)
    private func completedTodayCard(_ plan: TrainingPlan) -> some View {
        ATHLTHTodayCompactCard(
            eyebrow: tr("COMPLETED", "FULLFØRT"),
            title: tr("Today's training is done", "Dagens trening er fullført"),
            detail: tr("Your planned sessions are complete.", "De planlagte øktene dine er gjennomført."),
            symbol: "checkmark.circle.fill",
            actionTitle: tr("View your plan", "Se treningsplanen"),
            action: onOpenPlan
        )
    }

    // Click history reflects intentional entry choices, not completed
    // workout statistics. Ordering is per ATHLTH account on this device.
    private enum QuickActivity: String, CaseIterable, Identifiable {
        case running, walking, strength, cycling, sports, freeTraining, custom
        var id: String { rawValue }
        var isAvailable: Bool { self != .cycling }

        var image: String {
            switch self {
            case .running: return "GoalRunning"
            case .walking: return "GoalWalking"
            case .strength: return "StrengthQuickHero"
            case .cycling: return "TrainHero"
            case .sports: return "GoalAdventure"
            case .freeTraining: return "GoalAdventure"
            case .custom: return "GoalAdventure"
            }
        }

        var icon: String {
            switch self {
            case .running: return "figure.run"
            case .walking: return "figure.walk"
            case .strength: return "dumbbell.fill"
            case .cycling: return "bicycle"
            case .sports: return "sportscourt.fill"
            case .freeTraining: return "figure.cross.training"
            case .custom: return "figure.mixed.cardio"
            }
        }

        var title: String {
            switch self {
            case .running:
                return ATHLTHLocalization.choose(english: "Run", norwegian: "Løping")
            case .walking:
                return ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")
            case .strength:
                return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
            case .cycling:
                return ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
            case .sports:
                return ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett")
            case .freeTraining:
                return ATHLTHLocalization.choose(
                    english: "Free training", norwegian: "Fri trening"
                )
            case .custom:
                return ATHLTHLocalization.choose(
                    english: "Custom", norwegian: "Egendefinert"
                )
            }
        }
    }

    private func recordQuickActivityTap(_ activity: QuickActivity) {
        guard let category = ATHLTHTrainAllWorkoutCategoriesSheet.Category(rawValue: activity.rawValue) else { return }
        quickActivityTapCounts = ATHLTHQuickActivityUsage.record(category, for: session.profile.userID)
    }

    private func openQuickActivity(_ activity: QuickActivity) {
        guard !hasActiveWorkout, activity.isAvailable else { return }
        recordQuickActivityTap(activity)
        social.quickTrainFriendIDs.removeAll()
        social.discardPreparedQuickTrainFriends()
        switch activity {
        case .running: onQuickTrain(.running)
        case .walking: onQuickTrain(.walking)
        case .strength: onQuickTrain(.strength)
        case .cycling: onQuickCycling()
        case .sports: onQuickCustom(.sports)
        case .freeTraining: onQuickFreeTraining()
        case .custom: onQuickCustom(.other)
        }
    }

    /// The account's saved primary goal remains unchanged. Spotlighting
    /// another goal is a reversible display-only choice for this visit.
    private var primaryTrainGoal: ATHLTHGoal? {
        if let primary = goalStore.primaryGoal, primary.status == .active {
            return primary
        }
        return goalStore.activeGoals.first { $0.status == .active }
    }

    private var goalContextKind: WorkoutKind? {
        if hasActiveWorkout { return activeWorkoutKind }
        guard let workout = primaryWorkout,
              !completedIDs.contains(workout.id),
              !workout.isExplicitRestDay
        else { return nil }
        return workout.kind
    }

    private var goalRecommendationReason: String {
        switch goalContextKind {
        case .running:
            return tr("Matches today's run", "Passer til dagens løpeøkt")
        case .walking:
            return tr("Matches today's walk", "Passer til dagens gåøkt")
        case .strength:
            return tr("Matches today's strength training", "Passer til dagens styrkeøkt")
        case .mobility:
            return tr("Matches today's mobility work", "Passer til dagens bevegelighetstrening")
        case .recovery:
            return tr("Matches today's recovery", "Passer til dagens restitusjon")
        case .custom, .none:
            return tr("Relevant to today's workout", "Relevant for dagens trening")
        }
    }

    private var relevantGoalSuggestion: ATHLTHGoal? {
        ATHLTHTrainGoalPriority.recommend(
            goals: goalStore.activeGoals,
            primary: primaryTrainGoal,
            activity: goalContextKind,
            activePlanID: plan?.id
        )
    }

    private var visibleTrainGoal: ATHLTHGoal? {
        if let suggested = relevantGoalSuggestion,
           temporarilyFeaturedGoalID == suggested.id {
            return suggested
        }
        return primaryTrainGoal
    }

    /// One full-width, low-profile goal row directly below the active plan.
    /// Goal progress comes only from real milestones or comparable Health data.
    @ViewBuilder
    private var activeGoalSection: some View {
        if let goal = visibleTrainGoal {
            let fraction = ATHLTHTrainWeightGoalProgress.visibleFraction(
                goal: goal, latestWeightKilograms: latestHealthWeightKilograms
            )
            HStack(spacing: 0) {
                NavigationLink {
                    GoalDetailView(goalID: goal.id)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "target")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(champagne)
                            .frame(width: 36, height: 36)
                            .background(
                                ATHLTHTrainDesign.paleGold.opacity(0.38),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                            )
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("ACTIVE GOAL", "AKTIVT MÅL"))
                                .font(.system(size: 10, weight: .bold))
                                .tracking(1.2)
                                .foregroundStyle(champagne)
                            Text(goal.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let fraction {
                            Text("\(Int((fraction * 100).rounded()))%")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(ink)
                        } else if !goal.milestones.isEmpty,
                                  goal.target?.metric != .bodyWeightKilograms {
                            Text("\(goal.completedMilestones)/\(goal.milestones.count)")
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(muted)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(champagne)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    tr("Active goal", "Aktivt mål") + ": " + goal.title +
                    (fraction.map { ", \(Int(($0 * 100).rounded()))%" } ?? "")
                )

                NavigationLink {
                    GoalsHubView()
                } label: {
                    Image(systemName: "list.bullet")
                        .foregroundStyle(champagne)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("My goals", "Mine mål"))

                // Keep the existing relevant-goal switch, but don't use a
                // second row or enlarge the goal card to show it.
                if let suggested = relevantGoalSuggestion,
                   suggested.id != primaryTrainGoal?.id {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                            temporarilyFeaturedGoalID =
                                temporarilyFeaturedGoalID == suggested.id ? nil : suggested.id
                        }
                    } label: {
                        Image(systemName: temporarilyFeaturedGoalID == suggested.id
                              ? "target" : "sparkles")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(champagne)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        temporarilyFeaturedGoalID == suggested.id
                            ? tr("Show main goal", "Vis hovedmål")
                            : tr("Show relevant goal", "Vis relevant mål")
                    )
                    .accessibilityHint(goalRecommendationReason)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .athlthTrainEditorialCard(compact: true)
            .frame(maxWidth: .infinity)
        } else {
            NavigationLink {
                GoalsHubView()
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "target")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(champagne)
                        .frame(width: 36, height: 36)
                        .background(
                            ATHLTHTrainDesign.paleGold.opacity(0.38),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("GOALS", "MÅL"))
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(champagne)
                        Text(tr("My goals", "Mine mål"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(champagne)
                }
                .frame(minHeight: 48)
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .athlthTrainEditorialCard(compact: true)
                .contentShape(RoundedRectangle(cornerRadius: ATHLTHTrainDesign.compactCardRadius))
            }
            .buttonStyle(.plain)
        }
    }

    /// Today's independent calendar sessions have the same identity as Home.
    @ViewBuilder
    private var standaloneTodaySection: some View {
        if !standaloneSessions.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("SCHEDULED WORKOUTS", "PLANLAGTE ENKELTØKTER"))
                    .font(.caption.weight(.semibold))
                    .tracking(1)
                    .foregroundStyle(champagne)
                    .accessibilityAddTraits(.isHeader)

                ForEach(standaloneSessions) { workout in
                    let finished = session.recordedTimes(for: workout.id)?.endedAt != nil
                    Button {
                        onOpenStandaloneWorkout(workout)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: finished ? "checkmark.circle.fill" :
                                workout.kind.systemImage)
                                .foregroundStyle(champagne)
                                .frame(width: 36, height: 36)
                                .background(ATHLTHTrainDesign.paleGold.opacity(0.4),
                                            in: RoundedRectangle(cornerRadius: 10))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(workout.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ink)
                                    .lineLimit(2)
                                HStack(spacing: 5) {
                                    Text(workout.kind.title)
                                    if let minutes = workout.durationMinutes {
                                        Text("· \(minutes) min")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(muted)
                            }
                            Spacer(minLength: 4)
                            if finished {
                                Text(tr("Done", "Ferdig"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(champagne)
                            } else if let scheduled = workout.scheduledStart {
                                Text(scheduled, style: .time)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(muted)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(champagne)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(finished
                        ? tr("View completed workout", "Vis fullført økt")
                        : tr("Open scheduled workout", "Åpne planlagt økt"))
                    if workout.id != standaloneSessions.last?.id {
                        Divider()
                    }
                }
            }
            .padding(17)
            .premiumTrainSurface(line: hairline)
        }
    }

    private var quickTrainSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(tr("Start a workout", "Start en økt"))
                    .font(ATHLTHTrainDesign.sectionHeading)
                    .foregroundStyle(ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 3)
                Button(action: onOpenWorkouts) {
                    HStack(spacing: 5) {
                        Text(tr("See all workouts", "Se alle økter"))
                        Image(systemName: "arrow.right")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(champagne)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }

            if hasActiveWorkout {
                Text(tr("Continue your current workout above before starting another.",
                        "Fortsett den aktive økten over før du starter en ny."))
                    .font(.caption)
                    .foregroundStyle(muted)
            }

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 9),
                    count: dynamicTypeSize.isAccessibilitySize ? 2 : 3
                ),
                spacing: 9
            ) {
                // Keep six primary shortcuts; unavailable cycling remains
                // visible in the full activity catalogue.
                ForEach(QuickActivity.allCases.filter { $0 != .cycling }) { activity in
                    quickPhotoChoice(activity)
                        .disabled(hasActiveWorkout || !activity.isAvailable)
                }
            }
        }
    }

    private func quickPhotoChoice(_ activity: QuickActivity) -> some View {
        Button { openQuickActivity(activity) } label: {
            // Keep the icon on the left for all six tiles, including the
            // longer "Egendefinert" title on compact iPhones.
            HStack(spacing: 5) {
                quickChoiceIcon(activity)
                VStack(alignment: .leading, spacing: 3) {
                    Text(activity.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.65)
                        .multilineTextAlignment(.leading)
                    if !activity.isAvailable {
                        Text(tr("Coming soon", "Kommer snart"))
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
            .foregroundStyle(
                activity.isAvailable ? ink : muted.opacity(0.58)
            )
            .padding(.horizontal, 8)
            .athlthTrainEditorialCard(compact: true, enabled: activity.isAvailable)
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(activity.title)
        .accessibilityHint(
            activity.isAvailable
                ? tr("Open workout setup", "Åpner treningsoppsett")
                : tr("Coming soon", "Kommer snart")
        )
    }

    private func quickChoiceIcon(_ activity: QuickActivity) -> some View {
        Image(systemName: activity.icon)
            .font(.system(size: 19, weight: .regular))
            .foregroundStyle(
                activity.isAvailable ? champagne : muted.opacity(0.50)
            )
            .frame(width: 38, height: 38)
            .background(
                ATHLTHTrainDesign.paleGold.opacity(activity.isAvailable ? 0.44 : 0.20),
                in: Circle()
            )
            .accessibilityHidden(true)
    }

    private var competitionSection: some View {
        Button(action: onCompetition) {
            ZStack(alignment: .leading) {
                GeometryReader { imageGeometry in
                    Image("ATHLTHTrackRace")
                        .resizable()
                        .scaledToFill()
                        .saturation(0.25)
                        .frame(
                            width: imageGeometry.size.width,
                            height: 79
                        )
                        .clipped()
                        .allowsHitTesting(false)
                }
                .frame(height: 79)
                .allowsHitTesting(false)
                LinearGradient(
                    colors: [
                        ATHLTHTrainDesign.bronze.opacity(0.95),
                        Color.black.opacity(0.35)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .allowsHitTesting(false)
                HStack(spacing: 13) {
                    Image(systemName: "trophy")
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Competition", "Konkurranse"))
                            .font(.system(size: 17, weight: .medium, design: .serif))
                        Text(tr("Challenge friends. Compete together.", "Utfordre venner. Konkurrer sammen."))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(15)
            }
            .frame(height: 79)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-train-competition-entry")
    }

    private var ghostRaceShortcut: some View {
        Button(action: onGhost) {
            HStack(spacing: 13) {
                Image(systemName: "flag.checkered")
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ghost Race")
                        .font(.system(size: 17, weight: .medium, design: .serif))
                    Text(tr("Race a route, time or previous run.", "Løp mot en rute, måltid eller tidligere økt."))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        // Two short lines leave the runner and the ghost clear.
                        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 150, alignment: .leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .background { ghostRaceArtwork }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-train-ghost-race-entry")
    }

    /// The runner and the ghost stand on the right and fade into the card.
    private var ghostRaceArtwork: some View {
        GeometryReader { card in
            let width = min(card.size.width * 0.66, 300)
            Image("GhostRaceHero")
                .resizable()
                .scaledToFit()
                .frame(width: width)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.35), location: 0.22),
                            .init(color: .black, location: 0.46)
                        ],
                        startPoint: .leading, endPoint: .trailing)
                }
                // Large text runs across the picture.
                .opacity(dynamicTypeSize.isAccessibilitySize ? 0.3 : 1)
                .offset(y: -width * 0.03)
                .frame(width: card.size.width, height: card.size.height, alignment: .topTrailing)
        }
        .background(ATHLTHTheme.isMidnight
            ? ATHLTHTrainDesign.bronze : Color(red: 0.11, green: 0.14, blue: 0.21))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @inline(never)
    private func activePlanSection(_ plan: TrainingPlan) -> some View {
        let progress = min(max(completionFraction, 0), 1)
        return Button(action: onOpenPlan) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 13) {
                    Image("GoalMountain")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 86, height: 94)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(tr("ACTIVE PLAN", "AKTIV PLAN"))
                            .font(.caption2.weight(.semibold))
                            .tracking(1.2)
                            .foregroundStyle(champagne)

                        Text(plan.title)
                            .font(ATHLTHTrainDesign.cardTitle)
                            .foregroundStyle(ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(2)

                        Text(planPosition)
                            .font(.caption)
                            .foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(champagne)
                        .accessibilityHidden(true)
                }

                HStack(spacing: 10) {
                    GeometryReader { geometry in
                        Capsule()
                            .fill(ATHLTHTrainDesign.paleGold.opacity(0.6))
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(champagne)
                                    .frame(width: geometry.size.width * progress)
                            }
                    }
                    .frame(height: 6)
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ink)
                }
                .padding(.leading, 99)
            }
            .padding(15)
            .athlthTrainEditorialCard()
            .contentShape(RoundedRectangle(cornerRadius: ATHLTHTrainDesign.cardRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Active plan", "Aktiv plan") +
                            ": " + plan.title + ", " + planPosition +
                            ", \(Int((progress * 100).rounded()))%")
        .accessibilityHint(tr("Open the training plan",
                              "Åpner treningsplanen"))
    }


    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }
}

/// Numerical progress against a body-weight target using Apple Health data.
/// Never substitutes completed milestones or a sample goal for actual kilograms.
enum ATHLTHTrainWeightGoalProgress {
    struct Result {
        let initial: Double
        let latest: Double
        let target: Double

        private var direction: Double { target < initial ? -1 : 1 }
        var achievedKilograms: Double { (latest - initial) * direction }
        var targetKilograms: Double { abs(target - initial) }
        var completionFraction: Double {
            min(max(achievedKilograms / targetKilograms, 0), 1)
        }
    }

    /// A nil result tells Today to present a missing-measurement state, not
    /// an unrelated milestone percentage. Other goals keep milestone progress.
    static func visibleFraction(
        goal: ATHLTHGoal,
        latestWeightKilograms: Double?
    ) -> Double? {
        if goal.target?.metric == .bodyWeightKilograms {
            return evaluate(
                target: goal.target, latestWeightKilograms: latestWeightKilograms
            )?.completionFraction
        }
        return goal.milestones.isEmpty ? nil : goal.progress
    }

    static func evaluate(
        target: GoalTarget?,
        latestWeightKilograms: Double?
    ) -> Result? {
        guard let target, target.metric == .bodyWeightKilograms,
              let start = target.baselineValue,
              let latest = latestWeightKilograms,
              start.isFinite, start > 0,
              latest.isFinite, latest > 0,
              target.targetValue.isFinite, target.targetValue > 0,
              abs(target.targetValue - start) >= 0.2
        else { return nil }

        return Result(initial: start, latest: latest, target: target.targetValue)
    }
}

private extension View {
    func premiumTrainSurface(line: Color) -> some View {
        athlthTrainPaper()
    }
}


/// Pure, deterministic selection for Train discovery. No user profiling,
/// hidden AI prescriptions or dependence on network availability.
enum TrainWorkoutSuggestionPolicy {
    static func pick(
        _ entries: [WorkoutTemplateCatalogEntry],
        preferredKind: WorkoutKind?
    ) -> [WorkoutTemplateCatalogEntry] {
        let safe = entries.filter { entry in
            !entry.blocks.isEmpty &&
            !["Advanced", "Avansert"].contains(where: {
                entry.difficulty.localizedCaseInsensitiveCompare($0) == .orderedSame
            }) &&
            !entry.tags.contains(where: { $0.localizedCaseInsensitiveContains("hyrox") })
        }.sorted { lhs, rhs in
            if lhs.sortOrder == rhs.sortOrder {
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
            return lhs.sortOrder < rhs.sortOrder
        }
        guard !safe.isEmpty else { return [] }

        let category: String?
        switch preferredKind {
        case .running: category = "running"
        case .walking: category = "walking"
        case .strength: category = "strength"
        default: category = nil
        }

        var ordered = safe
        if let category {
            let matched = safe.filter { $0.category == category }
            let remaining = safe.filter { $0.category != category }
            ordered = matched + remaining
        } else {
            let entryLevel = safe.filter { entry in
                ["Beginner", "Nybegynner", "All levels", "Alle nivåer"].contains { level in
                    entry.difficulty.localizedCaseInsensitiveCompare(level) == .orderedSame
                }
            }
            if !entryLevel.isEmpty {
                let other = safe.filter { entry in !entryLevel.contains(where: { $0.id == entry.id }) }
                ordered = entryLevel + other
            }
        }

        guard let first = ordered.first else { return [] }
        var picked = [first]
        if let different = ordered.dropFirst().first(where: {
            $0.category != first.category
        }) {
            picked.append(different)
        } else if let second = ordered.dropFirst().first {
            picked.append(second)
        }
        return picked
    }
}

/// Never infer a rest prescription from an empty calendar. HealthKit recovery
/// is informational only when a complete recent baseline is available.
enum TrainTodayOverviewPolicy {
    enum Status: Equatable {
        case noActivePlan
        case noWorkoutInPlan
        case trainedToday
    }

    static func status(
        hasPlan: Bool,
        hasRecordedWorkoutToday: Bool
    ) -> Status {
        if hasRecordedWorkoutToday { return .trainedToday }
        return hasPlan ? .noWorkoutInPlan : .noActivePlan
    }

    /// A completed iPhone workout still counts when HealthKit access is denied
    /// or its import has not finished. Never count an active, unfinished session.
    static func hasRecordedWorkout(
        on day: Date,
        healthStartDates: [Date],
        strengthEndDates: [Date],
        phoneCompletedDates: [Date],
        calendar: Calendar = .current
    ) -> Bool {
        healthStartDates.contains { calendar.isDate($0, inSameDayAs: day) } ||
            strengthEndDates.contains { calendar.isDate($0, inSameDayAs: day) } ||
            phoneCompletedDates.contains { calendar.isDate($0, inSameDayAs: day) }
    }

    static func reliableReadiness(
        _ readiness: RecoveryReadinessSummary,
        sleepEnd: Date?,
        hrvDate: Date?,
        restingHeartRateDate: Date?,
        now: Date = Date()
    ) -> RecoveryReadinessSummary? {
        guard readiness.baselineDays >= 5,
              readiness.score != nil,
              readiness.state != .buildingBaseline,
              let sleepEnd,
              let hrvDate,
              let restingHeartRateDate else {
            return nil
        }

        let fresh = [sleepEnd, hrvDate, restingHeartRateDate].allSatisfy {
            let age = now.timeIntervalSince($0)
            return age >= 0 && age <= 48 * 3600
        }
        return fresh ? readiness : nil
    }
}


/// Small value-only presentation shared by Today status cards.
struct ATHLTHTodayCompactCard: View {
    let eyebrow: String
    let title: String
    let detail: String
    let symbol: String
    let actionTitle: String
    var onOpenLibrary: (() -> Void)? = nil
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(eyebrow)
                .font(.caption2.weight(.semibold))
                .tracking(1.2)
                .foregroundStyle(ATHLTHTrainDesign.bronze)
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(.title2, design: .serif))
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 9) {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHTrainDesign.bronze,
                                    in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)

                if let onOpenLibrary {
                    Button(action: onOpenLibrary) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHPlanDesign.warmSurface,
                                        in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Training library", norwegian: "Treningsbibliotek"
                    ))
                    .accessibilityIdentifier("athlth-train-today-library")
                }
            }
        }
        .padding(16)
        .athlthTrainPaper(emphasized: true)
    }
}
