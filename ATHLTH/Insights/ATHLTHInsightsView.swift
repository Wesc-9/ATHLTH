import Combine
import SwiftUI
import UIKit

/// Every Insights section starts on the same baseline below the cover.
enum ATHLTHInsightsCoverLayout {
    static func contentTopInset(accessibilitySize: Bool) -> CGFloat {
        // Leave more room for the longer header at accessibility text sizes.
        accessibilitySize ? -16 : -26
    }
}

struct ATHLTHInsightsView: View {
    var onSelectTab: (Int) -> Void = { _ in }
    var isActive: Bool = true
    var studioLayout: Bool = false
    @State private var openedTodayWorkout: ATHLTHTodayWorkoutSelection?

    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @State private var recordingProjection = ATHLTHRecordedWorkoutProjection()
    @State private var trainingWeekReview: ATHLTHTrainingWeekReview.Snapshot?
    @State private var recordedSummary = ATHLTHInsightsRecordedSummary()
    @EnvironmentObject private var session: AppSessionStore
    #if ATHLTH_GARMIN_PERSONAL && DEBUG
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared
    @Environment(\.scenePhase) private var garminScenePhase
    #endif
    @Environment(\.scenePhase) private var recoveryScenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedSection: ATHLTHInsightsSection = .overview
    @StateObject private var checkInStore = RecoverySorenessStore()
    @State private var dailyFormHistory: [ATHLTHDailyFormPolicy.Day] = []
    @State private var workoutFeedbackSummary: String?
    @State private var showingCheckIn = false
    @State private var showingReadinessExplanation = false
    @State private var recoverySnapshot = RecoveryTrendSnapshot.empty
    @State private var reports: [ATHLTHPeriodReport] = []
    @State private var muscleSummary: ATHLTHInsightsMuscleSummary = .empty
    @State private var motionInsight: ATHLTHMotionHistoryInsight?
    @State private var muscleRecoveryStatuses: [MuscleRecoveryStatus] = []
    @State private var muscleRecoveryRequest = UUID()
    @State private var muscleRecoveryTask: Task<Void, Never>?
    @State private var recoverySignalsTask: Task<Void, Never>?
    @State private var pendingMuscleRecoveryInput: MuscleRecoveryInput?

    private struct MuscleRecoveryInput: Equatable {
        let owner: UUID
        let history: [StrengthWorkoutLog]
        let ratings: [String: RecoverySorenessLevel]
        let load: RecoveryTrainingLoadSummary
    }

    private func cancelMuscleRecovery() {
        muscleRecoveryTask?.cancel()
        muscleRecoveryTask = nil
        pendingMuscleRecoveryInput = nil
        muscleRecoveryRequest = UUID()
    }
    @State private var recoveryHistory = ATHLTHRecoveryHistorySummary()
    @State private var recoveryHistoryRevision: Data?
    @State private var recoveryHistoryDay: Date?

    @State private var trendSnapshot: HealthProgressSnapshot?
    @State private var isLoadingTrend = false
    @State private var trendError: String?
    @State private var showingScenarioCoach = false
    @State private var scenarioCoachPrompt = ""
    // Compute history aggregates only when the Health workout snapshot changes,
    // not every time SwiftUI recreates cards while the user scrolls.
    @State private var sessionBaselines = InsightsSessionBaselines.empty
    @State private var cachedPersonalFindings: [ATHLTHPersonalInsight] = []
    @State private var lastInsightsRefreshAt: Date?
    @State private var lastInsightsRefreshAccountID: UUID?
    @State private var lastInsightsWorkouts: [WorkoutSummary]?
    private struct ProjectionInput<Item: Equatable>: Equatable {
        let account: UUID
        let day: Date
        let timeZone: String
        let items: [Item]
    }
    @State private var workoutProjectionGate = ATHLTHProjectionChangeGate<ProjectionInput<WorkoutSummary>>()
    @State private var muscleProjectionGate = ATHLTHProjectionChangeGate<ProjectionInput<StrengthWorkoutLog>>()

    var body: some View {
        NavigationStack {
            // Match Train's single vertically scrolling editorial cover.
            // This ScrollView expands behind the status bar; the cover alone
            // compensates for the real device top inset so controls stay safe.
            Group {
                if studioLayout {
                    studioInsightsContent
                } else {
                    phoneInsightsContent
                }
            }
            .background(ATHLTHInsightsStyle.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showingScenarioCoach) {
                RecoveryCoachInboxDestinationView(
                    initialQuestion: scenarioCoachPrompt,
                    submitInitialQuestion: true
                )
            }
            .sheet(item: $openedTodayWorkout) { selection in
                if let planID = selection.planID {
                    PlannedWorkoutDetailView(planID: planID, workout: selection.workout, isHealthCompleted: false)
                } else {
                    HomeWeeklyStandaloneWorkoutDetailView(workout: selection.workout)
                }
            }
            .sheet(isPresented: $showingCheckIn) {
                RecoverySorenessLogView(store: checkInStore)
            }
            .sheet(isPresented: $showingReadinessExplanation) {
                ATHLTHReadinessExplanationSheet(
                    recovery: health.recovery,
                    sleep: health.sleep,
                    heart: health.heart,
                    assessment: dailyFormAssessment
                )
            }
            .refreshable {
                guard isActive else { return }
                if !health.shouldDeferAutomaticHealthWork {
                    await health.refreshAll()
                }
                await loadTrend()
                await loadRecoverySignals()
            }
            .task(id: "\(isActive)-\(session.profile.userID.uuidString)") {
                guard isActive else { return }
                checkInStore.reloadFromStorage()
                refreshDailyFormHistory()
                refreshRecoveryHistory()
                updateWorkoutProjection(health.workouts)
                updateMuscleProjection(strength.workoutHistory)
                // Keep the already-rendered insight snapshots on quick tab
                // returns, but invalidate on new workouts/account switches.
                let accountID = session.profile.userID
                let currentWorkouts = health.workouts
                if lastInsightsRefreshAccountID == accountID,
                   lastInsightsWorkouts == currentWorkouts,
                   let lastInsightsRefreshAt,
                   Date().timeIntervalSince(lastInsightsRefreshAt) < 90 {
                    return
                }

                let signpost = ATHLTHPerformance.begin("InsightsTabRefresh")
                async let trendLoad: Void = loadTrend()
                async let recoveryLoad: Void = loadRecoverySignals()
                _ = await (trendLoad, recoveryLoad)
                ATHLTHPerformance.end("InsightsTabRefresh", id: signpost)
                guard !Task.isCancelled, session.profile.userID == accountID else { return }
                lastInsightsRefreshAt = Date()
                lastInsightsRefreshAccountID = accountID
                lastInsightsWorkouts = currentWorkouts
            }
            .onReceive(health.$workouts.removeDuplicates()) { workouts in
                guard isActive else { return }
                updateWorkoutProjection(workouts)
                scheduleRecoverySignalsRefresh()
            }
            .onReceive(strength.$workoutHistory.removeDuplicates()) { history in
                guard isActive else { return }
                updateMuscleProjection(history)
                updateWorkoutProjection(health.workouts)
            }
            .onChange(of: phone.historyRevision) { _, _ in
                guard isActive else { return }
                updateWorkoutProjection(health.workouts)
            }
            .onChange(of: session.profile.userID) { _, _ in
                workoutProjectionGate.reset()
                muscleProjectionGate.reset()
                lastInsightsWorkouts = nil
                reports = []
                trainingWeekReview = nil
                recordedSummary = .init()
                muscleSummary = .empty
                motionInsight = nil
                muscleRecoveryStatuses = []
                recoverySignalsTask?.cancel()
                recoverySignalsTask = nil
                cancelMuscleRecovery()
                recoveryHistory = .init()
                recoveryHistoryRevision = nil
                recoveryHistoryDay = nil
                if isActive { refreshRecoveryHistory() }
                sessionBaselines = .empty
                cachedPersonalFindings = []
                dailyFormHistory = []
                checkInStore.reloadFromStorage()
                refreshDailyFormHistory()
                recoverySnapshot = .empty
                trendSnapshot = nil
                lastInsightsRefreshAt = nil
            }
            .onChange(of: isActive) { _, active in
                if !active {
                    cancelMuscleRecovery()
                    recoverySignalsTask?.cancel()
                    recoverySignalsTask = nil
                }
            }
            .onChange(of: recoveryScenePhase) { _, phase in
                if phase == .active && isActive {
                    checkInStore.reloadFromStorage()
                    refreshMuscleRecovery(strength.workoutHistory)
                    scheduleRecoverySignalsRefresh()
                } else if phase == .background {
                    recoverySignalsTask?.cancel()
                    recoverySignalsTask = nil
                    cancelMuscleRecovery()
                }
            }
            .onDisappear {
                cancelMuscleRecovery()
                recoverySignalsTask?.cancel()
                recoverySignalsTask = nil
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                guard isActive else { return }
                checkInStore.reloadFromStorage()
                refreshDailyFormHistory()
                refreshRecoveryHistory()
                updateWorkoutProjection(health.workouts)
                updateMuscleProjection(strength.workoutHistory)
            }
            .onReceive(NotificationCenter.default.publisher(
                for: Notification.Name("athlth.dailyCheckInDidUpdate")
            )) { _ in
                checkInStore.reloadFromStorage()
                refreshDailyFormHistory()
                refreshMuscleRecovery(strength.workoutHistory)
                updatePersonalFindings()
            }
            .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)) { notification in
                guard isActive, notification.object as? UUID == session.profile.userID else { return }
                refreshRecoveryHistory()
                updateWorkoutProjection(health.workouts)
                refreshMuscleRecovery(strength.workoutHistory)
                scheduleRecoverySignalsRefresh()
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("athlth.workoutFeedbackDidUpdate"))) { _ in
                if isActive { refreshWorkoutFeedback() }
            }
        }
    }

    private var phoneInsightsContent: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ATHLTHInsightsCoverHero(
                        imageName: insightsHeroImage,
                        subtitle: insightsHeroSubtitle,
                        selection: $selectedSection
                    )
                    .padding(.horizontal, -17)
                    // Section transitions may animate the content below,
                    // but must not animate the hero's measured dimensions.
                    .transaction { transaction in
                        transaction.animation = nil
                    }

                    LazyVStack(alignment: .leading, spacing: 16) {
                        switch selectedSection {
                        case .overview:
                            overviewSection
                        case .training:
                            trainingSection
                        case .development:
                            developmentSection
                        }
                    }
                    // Keep the first card on the same baseline across tabs.
                    .padding(.top, ATHLTHInsightsCoverLayout.contentTopInset(
                        accessibilitySize: dynamicTypeSize.isAccessibilitySize
                    ))
                    .padding(.bottom, 40)
                    .zIndex(1)
                }
                .padding(.horizontal, 17)
                .frame(maxWidth: ATHLTHTrainDesign.readingWidth)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .athlthScrollPhaseProbe(.insights)
            .ignoresSafeArea(.container, edges: .top)
            .background(ATHLTHInsightsStyle.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
    }

    private var studioInsightsContent: some View {
        GeometryReader { geometry in
            let wide = ATHLTHStudioWorkspaceLayout.usesDetailRail(width: geometry.size.width, accessibility: dynamicTypeSize.isAccessibilitySize)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(tr("Insights", "Innsikt"))
                            .font(.system(.largeTitle, design: .serif).weight(.semibold))
                            .foregroundStyle(ATHLTHInsightsStyle.ink)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                    }
                    ATHLTHInsightsNavigation(selection: $selectedSection)
                    if selectedSection == .overview && wide {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], alignment: .leading, spacing: 16) {
                            readinessOverviewCard
                            if !cachedPersonalFindings.isEmpty { personalInsightsHighlights }
                            muscleRecoveryCard
                            ATHLTHInsightsDailyRhythmCard()
                            ATHLTHInsightsSleepStagesCard()
                            ATHLTHInsightsHealthLibraryEntry()
                        }
                    } else {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            switch selectedSection {
                            case .overview: overviewSection
                            case .training: trainingSection
                            case .development: developmentSection
                            }
                        }
                    }
                }
                .padding(wide ? 24 : 16)
                .frame(maxWidth: 1440)
                .frame(maxWidth: .infinity)
            }
            .athlthScrollPhaseProbe(.insights)
        }
        .accessibilityIdentifier("athlth-ipad-insights-shared-dashboard")
    }

    private func updateWorkoutProjection(_ healthWorkouts: [WorkoutSummary]) {
        guard session.signedIn else { return }
        let owner = session.profile.userID
        let workouts = recordingProjection.recordings(account: owner,
            health: health.healthDataAvailable && health.hasRequestedAuthorization ? healthWorkouts : [],
            strength: strength.recordingAccountID == owner ? strength.workoutHistory : [],
            endurance: phone.recordingAccountID == owner ? phone.history.compactMap { WorkoutSummary(localPhoneWorkout: $0) } : [])
        let now = Date()
        let calendar = Calendar.current
        let input = ProjectionInput(account: session.profile.userID,
                                    day: calendar.startOfDay(for: now),
                                    timeZone: calendar.timeZone.identifier, items: workouts)
        guard workoutProjectionGate.changed(input) else { return }
        let signpost = ATHLTHPerformance.begin("InsightsWorkoutDerivedData")
        defer { ATHLTHPerformance.end("InsightsWorkoutDerivedData", id: signpost) }
        let updated = InsightsSessionBaselines.calculate(workouts: workouts, at: now)
        if sessionBaselines != updated { sessionBaselines = updated }
        reports = workouts.isEmpty && !(health.hasRequestedAuthorization && health.healthDataAvailable)
            ? [] : ATHLTHPeriodReport.completedPeriods(workouts, now: now, calendar: calendar)
        trainingWeekReview = ATHLTHTrainingWeekReview.calculate(workouts, now: now, calendar: calendar)
        recordedSummary = ATHLTHInsightsRecordedSummary.calculate(workouts, now: now, calendar: calendar)
    }

    private func updateMuscleProjection(_ history: [StrengthWorkoutLog]) {
        refreshMuscleRecovery(history)
        let now = Date()
        let calendar = Calendar.current
        let input = ProjectionInput(account: session.profile.userID,
                                    day: calendar.startOfDay(for: now),
                                    timeZone: calendar.timeZone.identifier, items: history)
        guard muscleProjectionGate.changed(input) else { return }
        let signpost = ATHLTHPerformance.begin("InsightsMuscleDerivedData")
        defer { ATHLTHPerformance.end("InsightsMuscleDerivedData", id: signpost) }
        muscleSummary = ATHLTHInsightsMuscleSummary.make(from: history, at: now)
        motionInsight = session.signedIn ? ATHLTHMotionHistoryInsight.make(history: history) : nil
    }

    private var muscleRecoveryCard: some View {
        let owner = session.profile.userID
        return ATHLTHInsightsMuscleCard(statuses: muscleRecoveryStatuses,
            sorenessRatings: checkInStore.todayRatings,
            onSoreness: { group, level in
                guard session.signedIn, session.profile.userID == owner else { return }
                let scoped = RecoverySorenessStore(accountID: owner)
                scoped.set(level, for: group)
                checkInStore.reloadFromStorage()
                refreshMuscleRecovery(strength.workoutHistory)
            })
            .id(owner)
    }

    private func scheduleRecoverySignalsRefresh() {
        guard isActive, recoveryScenePhase == .active else { return }
        recoverySignalsTask?.cancel()
        let owner = session.profile.userID
        recoverySignalsTask = Task { @MainActor in
            // Imports can publish several changes at once; query HealthKit once.
            do { try await Task.sleep(nanoseconds: 500_000_000) }
            catch { return }
            guard !Task.isCancelled, isActive, session.profile.userID == owner else { return }
            await loadRecoverySignals()
        }
    }

    private func refreshMuscleRecovery(_ history: [StrengthWorkoutLog]) {
        guard isActive else { return }
        let input = MuscleRecoveryInput(owner: session.profile.userID,
            history: history, ratings: checkInStore.todayRatings,
            load: recoverySnapshot.trainingLoad)
        // Coalesce identical in-flight requests, not completed results:
        // elapsed recovery still advances even without a new workout.
        guard pendingMuscleRecoveryInput != input else { return }
        cancelMuscleRecovery()
        let request = muscleRecoveryRequest
        pendingMuscleRecoveryInput = input
        muscleRecoveryTask = Task { @MainActor in
            let snapshot = await RecoveryDerivedSnapshotBuilder.build(
                history: input.history, sorenessRatings: input.ratings, activityLoad: input.load
            )
            guard !Task.isCancelled, session.profile.userID == input.owner,
                  muscleRecoveryRequest == request else { return }
            if muscleRecoveryStatuses != snapshot.statuses {
                muscleRecoveryStatuses = snapshot.statuses
            }
            pendingMuscleRecoveryInput = nil
            muscleRecoveryTask = nil
        }
    }

    // Each tab uses a distinct existing licensed image, following the
    // approved screenshot. Keep text readable and avoid external image loads.
    private var insightsHeroImage: String {
        switch selectedSection {
        case .overview: return "ProgressHero"
        case .training: return "GoalMountain"
        case .development: return "GoalProgress"
        }
    }

    private var insightsHeroSubtitle: String {
        switch selectedSection {
        case .overview:
            return tr("Understand your body. Train smarter.",
                      "Forstå kroppen din. Tren smartere.")
        case .training: return tr("Training", "Trening")
        case .development: return tr("Progress over time", "Utvikling over tid")
        }
    }

    private var overviewSection: some View {
        Group {
            readinessOverviewCard
            if !cachedPersonalFindings.isEmpty { personalInsightsHighlights }
            muscleRecoveryCard
            ATHLTHInsightsDailyRhythmCard()
            ATHLTHInsightsSleepStagesCard()
            ATHLTHInsightsHealthLibraryEntry()
        }
    }
    private var trainingSection: some View {
        Group {
            ATHLTHInsightsTrainingSignalsCard(
                reports: reports, weekReview: trainingWeekReview,
                recordedSummary: session.signedIn ? recordedSummary : .init()
            )
            if session.signedIn, let motionInsight { motionInsightCard(motionInsight) }
            recoveryHistoryCard
        }
    }

    private func motionInsightCard(_ insight: ATHLTHMotionHistoryInsight) -> some View {
        insightsPaper {
            Label("ATHLTH Motion", systemImage: "waveform.path")
                .font(.headline)
                .foregroundStyle(ATHLTHInsightsStyle.ink)
            Text(insight.exerciseName + " · " + tr("\(insight.reps) confirmed reps", "\(insight.reps) bekreftede reps"))
                .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            HStack {
                Text(String(format: "%.1f s/rep", insight.currentAverage)).font(.title2.weight(.semibold))
                Spacer()
                if let previous = insight.previousAverage {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(String(format: "%.1f s/rep", previous)).font(.subheadline.weight(.semibold))
                        Text(tr("Previous comparable set", "Forrige sammenlignbare sett")).font(.caption2)
                    }
                }
            }.foregroundStyle(ATHLTHInsightsStyle.ink)
            Text(String(format: tr("%.1f s estimated active movement", "%.1f s estimert aktiv bevegelse"), insight.activeSeconds))
                .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            if insight.slowerFinalReps {
                Text(tr("Later reps were slower. Tempo choice, technique and fatigue can all contribute.",
                        "Senere reps var langsommere. Valgt tempo, teknikk og tretthet kan alle spille inn."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if let rpe = insight.rpe {
                Text(String(format: "RPE %.1f", rpe)).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if let rir = insight.rir {
                Text(String(format: "RIR %.1f", rir)).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
    }

    private func refreshRecoveryHistory() {
        let owner = session.profile.userID
        let revision = StructuredWorkoutCompletionStore.storageRevision(userID: owner)
        let day = Calendar.current.startOfDay(for: Date())
        guard revision != recoveryHistoryRevision || day != recoveryHistoryDay else { return }
        recoveryHistoryRevision = revision
        recoveryHistoryDay = day
        recoveryHistory = ATHLTHRecoveryHistorySummary.make(
            from: StructuredWorkoutCompletionStore.load(userID: owner)
        )
    }

    private var recoveryHistoryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(tr("Recovery & wellbeing", "Restitusjon og velvære"), systemImage: "leaf")
                .font(.headline)
                .foregroundStyle(ATHLTHInsightsStyle.ink)
            Text(tr("Last 7 days · guided sessions", "Siste 7 dager · veiledede økter"))
                .font(.caption)
                .foregroundStyle(ATHLTHTrainDesign.secondary)
            if recoveryHistory.sessions == 0 {
                Text(tr("No completed guided recovery sessions in this period.",
                        "Ingen gjennomførte veiledede restitusjonsøkter i perioden."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            } else {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(recoveryHistory.sessions)").font(.title2.weight(.semibold).monospacedDigit())
                        Text(tr("Sessions", "Økter")).font(.caption)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Int(recoveryHistory.seconds / 60)) min").font(.title2.weight(.semibold).monospacedDigit())
                        Text(tr("Active time", "Aktiv tid")).font(.caption)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(recoveryHistory.activeDays)/7").font(.title2.weight(.semibold).monospacedDigit())
                        Text(tr("Days", "Dager")).font(.caption)
                    }
                }
                .foregroundStyle(ATHLTHInsightsStyle.ink)
                ForEach(recoveryHistory.recent) { item in
                    Divider()
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.title).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(item.endedAt.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }
            }
            Text(tr("Recorded guided activity, not a measure of how recovered you are.",
                    "Registrert veiledet aktivitet, ikke et mål på hvor restituert du er."))
                .font(.caption)
                .foregroundStyle(ATHLTHTrainDesign.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .athlthInsightsSurface()
    }

    private var developmentSection: some View {
        Group {
            whatChangedCard
            if session.signedIn { recordedHighlightsCard }
            personalInsightsLibrary
            ATHLTHInsightsDailyCheckInCard(store: checkInStore) {
                showingCheckIn = true
            }
            dailyFormHistoryCard
            if let workoutFeedbackSummary {
                VStack(alignment: .leading, spacing: 7) {
                    Label(tr("Workout experience", "Opplevd treningsbelastning"), systemImage: "chart.bar")
                        .font(.headline)
                    Text(workoutFeedbackSummary).font(.subheadline).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .athlthInsightsSurface()
            }
            whatIfCard
        }
    }

    private var recordedHighlightsCard: some View {
        insightsPaper {
            Label(tr("Personal records", "Personlige rekorder"), systemImage: "rosette")
                .font(ATHLTHTrainDesign.cardTitle)
                .foregroundStyle(ATHLTHInsightsStyle.ink)
            if let run = recordedSummary.longestRun, let distance = run.distanceMeters {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Longest recorded run", "Lengste registrerte løp"))
                            .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
                        Text((distance / 1000).formatted(.number.precision(.fractionLength(2))) + " km")
                            .font(.title2.weight(.semibold)).monospacedDigit()
                        Text(run.startDate.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2).foregroundStyle(ATHLTHInsightsStyle.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "figure.run").font(.title2)
                        .foregroundStyle(ATHLTHInsightsStyle.accent).accessibilityHidden(true)
                }
            }
            if let workout = recordedSummary.longestWorkout {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Longest recorded workout", "Lengste registrerte økt"))
                            .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
                        Text(formatDuration(workout.duration))
                            .font(.title2.weight(.semibold)).monospacedDigit()
                        Text(workout.startDate.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2).foregroundStyle(ATHLTHInsightsStyle.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "timer").font(.title2)
                        .foregroundStyle(ATHLTHInsightsStyle.accent).accessibilityHidden(true)
                }
            }
            if !recordedSummary.hasRecordedHistory {
                Text(tr("No recorded workouts yet.", "Ingen registrerte økter ennå."))
                    .font(.subheadline).foregroundStyle(ATHLTHInsightsStyle.muted)
            }
            NavigationLink {
                PerformanceStatsView(stats: nil)
            } label: {
                HStack {
                    Text(tr("All records and progress", "Alle rekorder og prestasjoner"))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHInsightsStyle.accent)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(ATHLTHInsightsStyle.ink)
    }

    /// All observations are compared locally. No health data is sent to
    /// external services simply by browsing Insights.
    /// Run local historical analysis when a source changes, never as a
    /// computed property invoked repeatedly by SwiftUI scroll rendering.
    @MainActor
    private func updatePersonalFindings() {
        cachedPersonalFindings = ATHLTHPersonalInsightEngine.findings(
            days: recoverySnapshot.days,
            checkIns: checkInStore.entries,
            stepsChangePercent: trendSnapshot?.stepsChangePercent,
            trainingChangePercent: trendSnapshot?.trainingDurationChangePercent,
            averageDailySteps: trendSnapshot?.averageDailySteps
        )
    }

    private func refreshDailyFormHistory() {
        dailyFormHistory = ATHLTHDailyFormPolicy.history(checkInStore.entries, days: 7)
        refreshWorkoutFeedback()
    }

    private func refreshWorkoutFeedback() {
        guard session.signedIn else { workoutFeedbackSummary = nil; return }
        let values = ATHLTHPostWorkoutFeedbackStore.entries(account: session.profile.userID)
            .filter { $0.finishedAt >= Date().addingTimeInterval(-28 * 86_400) }
        let exertions = values.compactMap(\.exertion)
        guard !values.isEmpty else { workoutFeedbackSummary = nil; return }
        var lines = [tr("\(values.count) workout ratings in the last 28 days.", "\(values.count) øktvurderinger siste 28 dager.")]
        if !exertions.isEmpty {
            let average = Double(exertions.reduce(0, +)) / Double(exertions.count)
            lines.append(tr("Average reported exertion: \(String(format: "%.1f", average))/10.", "Gjennomsnittlig opplevd intensitet: \(String(format: "%.1f", average))/10."))
        }
        let lower = values.filter { ($0.preWorkoutEnergy ?? 6) <= 2 }.compactMap(\.exertion)
        let higher = values.filter { ($0.preWorkoutEnergy ?? 0) >= 4 }.compactMap(\.exertion)
        if lower.count >= 3, higher.count >= 3 {
            let lowMean = Double(lower.reduce(0, +)) / Double(lower.count)
            let highMean = Double(higher.reduce(0, +)) / Double(higher.count)
            lines.append(tr("With low reported energy, average exertion was \(String(format: "%.1f", lowMean))/10 (n=\(lower.count)); with high energy, \(String(format: "%.1f", highMean))/10 (n=\(higher.count)). Observed association, not proof of cause.",
                            "Ved lav opplevd energi var snittintensiteten \(String(format: "%.1f", lowMean))/10 (n=\(lower.count)); ved høy energi \(String(format: "%.1f", highMean))/10 (n=\(higher.count)). Observert sammenheng, ikke bevis for årsak."))
        }
        workoutFeedbackSummary = lines.joined(separator: "\n\n")
    }

    private var dailyFormAssessment: ATHLTHDailyFormPolicy.Assessment {
        ATHLTHDailyFormPolicy.assess(
            entry: checkInStore.todayEntry, measuredScore: health.recovery.score)
    }

    private var dailyFormHistoryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Daily form · last 7 days", "Dagsform · siste 7 dager"))
                .font(.headline)
            ForEach(dailyFormHistory) { day in
                HStack(spacing: 5) {
                    Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                        .frame(minWidth: 38, alignment: .leading)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                    Spacer(minLength: 1)
                    historyValue(day.energy, symbol: "bolt")
                    historyValue(day.stress, symbol: "waveform.path.ecg")
                    historyValue(day.soreness, symbol: "figure.cooldown")
                    historyValue(day.motivation, symbol: "flame")
                    historyValue(day.sleep, symbol: "moon")
                }
                .font(.caption)
            }
            Text(tr("Energy · stress · soreness · motivation · sleep. Dash means unanswered.",
                    "Energi · stress · ømhet · motivasjon · søvn. Strek betyr ubesvart."))
                .font(.caption2)
                .foregroundStyle(ATHLTHTrainDesign.secondary)
        }
        .padding(16)
        .athlthInsightsSurface()
    }

    private func historyValue(_ value: Int?, symbol: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .accessibilityHidden(true)
            Text(value.map(String.init) ?? "—").monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    private var personalInsightsHighlights: some View {
        ATHLTHPersonalInsightsView(
            findings: cachedPersonalFindings,
            maxVisible: 1,
            onShowAll: {
                selectedSection = .development
            },
            onCheckIn: {
                showingCheckIn = true
            }
        )
    }

    private var personalInsightsLibrary: some View {
        ATHLTHPersonalInsightsView(
            findings: cachedPersonalFindings,
            onCheckIn: {
                showingCheckIn = true
            }
        )
    }

    @MainActor
    private func loadRecoverySignals() async {
        guard health.healthDataAvailable,
              health.hasRequestedAuthorization,
              !health.shouldDeferAutomaticHealthWork else {
            recoverySnapshot = .empty
            refreshMuscleRecovery(strength.workoutHistory)
            updatePersonalFindings()
            return
        }
        // Need enough paired days for meaningful personal comparisons.
        // HealthKit caches each time range to avoid unnecessary repeat work.
        let owner = session.profile.userID
        let updated = await health.recoveryTrendSnapshot(days: 28)
        guard !Task.isCancelled, session.profile.userID == owner else { return }
        recoverySnapshot = updated
        refreshMuscleRecovery(strength.workoutHistory)
        updatePersonalFindings()
    }

    private var dailyRecommendationTitle: String {
        guard health.recovery.score != nil else {
            return tr("See your training options", "Se treningsmulighetene dine")
        }
        switch health.recovery.state {
        case .ready: return tr("Ready for your planned session", "Klar for planlagt økt")
        case .balanced: return tr("Keep your training balanced", "Tren med god balanse")
        case .takeItEasy: return tr("Consider a lighter workout", "Vurder en lettere økt")
        case .recover: return tr("Prioritize recovery", "Prioriter restitusjon")
        case .buildingBaseline:
            return tr("Follow how you feel", "Ta hensyn til dagsformen")
        }
    }

    private var dailyRecommendationDetail: String {
        guard health.recovery.score != nil else {
            return tr("Your baseline is still being established.",
                      "Din personlige grunnlinje er ennå ikke etablert.")
        }
        return tr("Review and adapt today's plan in Train.",
                  "Se gjennom og tilpass dagens plan i Trening.")
    }

    // Retain the existing readiness icon shade when Train adopts the
    // Insights editorial accent. This screen's palette is the reference.
    private var readinessIconGold: Color {
        ATHLTHAppearance.current == .midnightNavy ? ATHLTHTheme.planGoldInk : Color(red: 0.72, green: 0.59, blue: 0.36)
    }

    private func todayWorkoutLink(_ selection: ATHLTHTodayWorkoutSelection) -> some View {
        let targets = Set(selection.workout.exercises.flatMap { exercise in
            exercise.embeddedExercise.primaryMuscles.flatMap { StrengthMuscleResolver.regions(for: $0) }
        })
        let recovering = muscleRecoveryStatuses.filter {
            !targets.isDisjoint(with: ATHLTHMuscleRecoveryPresentation.regions($0.muscleGroup)) &&
            !ATHLTHMuscleRecoveryPresentation.isReady($0)
        }
        return VStack(alignment: .leading, spacing: 6) {
            if !recovering.isEmpty {
                Text(tr("Still recovering", "Fortsatt under restitusjon") + " · " +
                    recovering.map { recoveryCoachMuscleName($0.muscleGroup) }.joined(separator: ", "))
                    .font(.caption)
            }
            Button { openedTodayWorkout = selection } label: {
                Label(tr("Open today's workout", "Åpne dagens økt") + " · " + selection.workout.title,
                      systemImage: "calendar")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
        }
    }

    private var readinessOverviewCard: some View {
        let assessment = dailyFormAssessment
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Image(systemName: pulseIcon)
                    .foregroundStyle(readinessIconGold)
                Text(tr("Today's readiness", "Dagens form"))
                    .font(.system(size: 20, weight: .medium, design: .serif))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                Spacer(minLength: 2)
                Text(Date.now.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            }

            HStack(alignment: .center, spacing: 17) {
                ZStack {
                    Circle()
                        .trim(from: 0.10, to: 0.90)
                         .stroke(ATHLTHInsightsStyle.track, style:
                            StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(90))
                    Circle()
                        .trim(from: 0.10,
                              to: 0.10 + 0.80 * CGFloat(assessment.displayScore ?? 0) / 100)
                        .stroke(
                            AngularGradient(
                                colors: [ATHLTHAppearance.current == .midnightNavy ? ATHLTHTheme.planGoldRule : Color(red: 0.89, green: 0.84, blue: 0.76),
                                         ATHLTHInsightsStyle.accent],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .rotationEffect(.degrees(90))
                    VStack(spacing: 2) {
                        Text(assessment.displayScore.map(String.init) ?? "—")
                            .font(.system(size: 37, weight: .regular, design: .serif))
                            .monospacedDigit()
                            .foregroundStyle(ATHLTHTrainDesign.ink)
                        Text(readinessRingCaption)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(width: 135, height: 135)
                .accessibilityLabel(tr("Readiness score", "Dagsformscore") +
                    ": " + (assessment.displayScore.map(String.init) ?? tr("Unavailable", "Ikke tilgjengelig")))

                VStack(alignment: .leading, spacing: 9) {
                    Text(pulseTitle.capitalized)
                        .font(.system(size: 27, weight: .regular, design: .serif))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                    Text(pulseDetail)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        showingReadinessExplanation = true
                    } label: {
                        Label(tr("See details", "Se detaljer"),
                              systemImage: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(tr(
                        "Opens a score breakdown without leaving Insights",
                        "Åpner en detaljert forklaring uten å forlate Innsikt"
                    ))
                }
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 6),
                               count: dynamicTypeSize > .large ? 2 : 4),
                spacing: 6
            ) {
                readinessMetric(tr("Sleep", "Søvn"), sleepValue, "moon.stars.fill",
                                garmin: garminReading(.sleep))
                readinessMetric(tr("Resting HR", "Hvilepuls"), restingHRValue, "heart.fill",
                                garmin: garminReading(.restingHeartRate))
                readinessMetric("HRV", hrvValue, "waveform.path.ecg",
                                garmin: garminReading(.hrv))
                Button {
                    showingCheckIn = true
                } label: {
                    readinessMetric(
                        tr("Check-in", "Innsjekk"),
                        assessment.subjectiveScore.map { "\($0)/100" }
                            ?? (checkInStore.hasTodayCheckIn
                                ? tr("Update", "Oppdater")
                                : tr("Check in", "Sjekk inn")),
                        "checklist"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Daily check-in", "Daglig innsjekk"))
                .accessibilityValue(assessment.subjectiveScore.map { "\($0)/100" }
                    ?? (checkInStore.hasTodayCheckIn
                        ? tr("Registered", "Registrert")
                        : tr("Not registered", "Ikke registrert")))
                .accessibilityHint(tr("Opens your check-in to enter or edit answers",
                                      "Åpner innsjekken for å registrere eller endre svar"))
                .accessibilityIdentifier("athlth-readiness-check-in")
            }
            if isActive, let selection = ATHLTHTodayWorkoutSelection.next(session: session, health: health, strength: strength) {
                todayWorkoutLink(selection)
            } else if isActive {
                Button { onSelectTab(1) } label: {
                    Label(tr("See training options", "Se treningsmulighetene"), systemImage: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            if garminReading(.sleep) != nil || garminReading(.restingHeartRate) != nil || garminReading(.hrv) != nil {
                Text(tr("Garmin measurements are displayed here. Measured recovery still uses the Apple Health baseline.",
                        "Garmin-målinger vises her. Målt restitusjon bruker fortsatt grunnlinjen fra Apple Helse."))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
        .padding(18)
        .athlthInsightsSurface()
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        .task(id: "\(isActive)|\(session.profile.userID)|\(garminStore.connected)|\(garminScenePhase)") {
            guard isActive, garminScenePhase == .active, session.signedIn, !session.previewModeEnabled else { return }
            garminStore.refresh(account: session.profile.userID)
        }
        #endif
    }

    private func garminReading(_ metric: WearableDisplayMetric) -> GarminDisplayReading? {
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        guard garminScenePhase == .active, session.signedIn, !session.previewModeEnabled,
              let snapshot = garminStore.snapshot(for: session.profile.userID),
              Calendar.current.isDateInToday(snapshot.measurementDay) else { return nil }
        let apple: Double?
        let garmin: Double?
        switch metric {
        case .sleep: apple = health.sleep.totalAsleep; garmin = snapshot.sleepSeconds
        case .restingHeartRate: apple = health.heart.restingHeartRate; garmin = snapshot.restingHeartRate
        case .hrv: apple = health.heart.hrvMilliseconds; garmin = snapshot.overnightHRV
        case .steps: apple = health.training.stepsToday; garmin = snapshot.steps.map(Double.init)
        }
        return WearableDisplaySourcePolicy.garminReading(metric: metric, apple: apple,
            garmin: garmin, preference: garminStore.preference(for: session.profile.userID))
        #else
        return nil
        #endif
    }

    private func readinessMetric(_ title: String, _ value: String, _ icon: String,
                                 garmin: GarminDisplayReading? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(readinessIconGold)
                .font(.caption)
            Text(garmin?.formattedValue ?? value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.67)
            Text(garmin.map { title + " · " + $0.sourceLabel } ?? title)
                .font(.caption2)
                .foregroundStyle(ATHLTHTrainDesign.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
        .background(ATHLTHTrainDesign.canvas.opacity(0.88),
                    in: RoundedRectangle(cornerRadius: 14))
    }

    private func insightsPaper<Content: View>(
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(18)
            .athlthInsightsSurface()
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var whatChangedCard: some View {
        insightsPaper {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "What changed?", norwegian: "Hva har endret seg?"))
                        .font(.title3.weight(.bold))

                    Text(ATHLTHLocalization.choose(english: "Meaningful differences versus your previous 28 days.", norwegian: "Utviklingen sammenlignet med de foregående 28 dagene."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "sparkles")
                    .foregroundStyle(ATHLTHTheme.premiumGold)
            }

            if isLoadingTrend {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
            } else if whatChangedItems.isEmpty {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: "equal.circle.fill")
                        .font(.title3)
                        .foregroundStyle(ATHLTHTheme.accent)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(english: "No major shift detected", norwegian: "Ingen store endringer"))
                            .font(.subheadline.weight(.semibold))

                        Text(
                            health.hasRequestedAuthorization
                                ? tr("Your recent pattern is similar, or there is not enough comparable data yet.", "Mønsteret er stabilt, eller det er foreløpig for lite sammenlignbare data.")
                                : tr("Connect Apple Health to compare your trends.", "Koble til Apple Helse for å sammenligne utviklingen.")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer()
                }
                .padding(.top, 12)
            } else {
                let items = Array(whatChangedItems.prefix(3))

                VStack(spacing: 0) {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 11) {
                            Image(systemName: item.icon)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(item.tint)
                                .frame(width: 34, height: 34)
                                .background(
                                    item.tint.opacity(0.10),
                                    in: RoundedRectangle(
                                        cornerRadius: 11,
                                        style: .continuous
                                    )
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHTheme.primaryText)

                                Text(item.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10)

                        if item.id != items.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    private var whatIfCard: some View {
        ATHLTHInsightsWhatIfView(
            baselines: sessionBaselines,
            muscleSummary: muscleSummary,
            onAskCoach: { prompt in
                scenarioCoachPrompt = prompt
                showingScenarioCoach = true
            },
            onOpenTrain: {
                onSelectTab(1)
            }
        )
    }


    private var readinessRingCaption: String {
        if dailyFormAssessment.displayScore != nil { return pulseTitle.capitalized }
        guard let diagnostic = health.recovery.diagnostics else {
            return tr("Loading", "Henter data")
        }
        if !diagnostic.failedSignals.isEmpty {
            return tr("Read failed", "Lesefeil")
        }
        if diagnostic.completeDays >= diagnostic.requiredDays {
            return tr("Outdated", "Utdatert")
        }
        return "\(diagnostic.completeDays)/\(diagnostic.requiredDays) " +
            tr("days", "dager")
    }

    private var pulseTitle: String {
        switch dailyFormAssessment.displayState(measuredState: health.recovery.state) {
        case .ready:
            return ATHLTHLocalization.choose(english: "STRONG", norwegian: "STERK")
        case .balanced:
            return ATHLTHLocalization.choose(english: "BALANCED", norwegian: "BALANSERT")
        case .takeItEasy:
            return tr("TAKE IT EASY", "TA DET ROLIG")
        case .recover:
            return ATHLTHLocalization.choose(english: "RECOVER", norwegian: "RESTITUSJON")
        case .buildingBaseline:
            if let diagnostic = health.recovery.diagnostics {
                if !diagnostic.failedSignals.isEmpty {
                    return tr("DATA UNAVAILABLE", "DATA UTILGJENGELIG")
                }
                if diagnostic.completeDays >= diagnostic.requiredDays {
                    return tr("NEEDS NEW DATA", "TRENGER NYE DATA")
                }
            }
            return ATHLTHLocalization.choose(english: "LEARNING", norwegian: "KARTLEGGER")
        }
    }

    private var pulseIcon: String {
        switch dailyFormAssessment.displayState(measuredState: health.recovery.state) {
        case .ready:
            return "bolt.heart.fill"
        case .balanced:
            return "circle.hexagongrid.fill"
        case .takeItEasy:
            return "gauge.with.dots.needle.33percent"
        case .recover:
            return "bed.double.fill"
        case .buildingBaseline:
            return "waveform.path.ecg"
        }
    }

    private var pulseDetail: String {
        let assessment = dailyFormAssessment
        if assessment.hasCheckInWarning {
            return assessment.recommendation.title + ". " + assessment.explanation
        }
        switch dailyFormAssessment.displayState(measuredState: health.recovery.state) {
        case .ready:
            return tr("Your recovery signals support a normal training day.",
                      "Restitusjonssignalene støtter en normal treningsdag.")
        case .balanced:
            return tr("Your signals are steady. Adjust the plan to how you feel.",
                      "Signalene er stabile. Tilpass planen til hvordan du føler deg.")
        case .takeItEasy:
            return tr("Some signals are below your recent baseline. Keep intensity flexible.",
                      "Noen signaler ligger under normalen din. Tilpass intensiteten.")
        case .recover:
            return tr("Your recent signals suggest prioritizing a lighter day.",
                      "De siste signalene tyder på at en roligere dag kan være lurt.")
        case .buildingBaseline:
            return health.recovery.diagnostics == nil
                ? tr("Reading Apple Health measurements.",
                     "Henter målinger fra Apple Helse.")
                : health.recovery.detail
        }
    }

    private var sleepValue: String {
        guard health.sleep.totalAsleep > 0 else { return "—" }
        return formatDuration(health.sleep.totalAsleep)
    }

    private var hrvValue: String {
        health.heart.hrvMilliseconds.map {
            "\(Int($0.rounded())) ms"
        } ?? "—"
    }

    private var restingHRValue: String {
        health.heart.restingHeartRate.map {
            "\(Int($0.rounded())) bpm"
        } ?? "—"
    }

    private var whatChangedItems: [InsightsChangeItem] {
        guard let snapshot = trendSnapshot else {
            return []
        }

        var items: [InsightsChangeItem] = []

        appendChange(
            to: &items,
            percent: snapshot.trainingDurationChangePercent,
            threshold: 8,
            noun: tr("Training time", "Treningstid"),
            icon: "clock.arrow.circlepath",
            tint: ATHLTHTheme.accent
        )

        appendChange(
            to: &items,
            percent: snapshot.workoutDistanceChangePercent,
            threshold: 8,
            noun: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
            icon: "point.topleft.down.to.point.bottomright.curvepath",
            tint: .blue
        )

        appendChange(
            to: &items,
            percent: snapshot.workoutChangePercent,
            threshold: 10,
            noun: tr("Workout frequency", "Øktfrekvens"),
            icon: "calendar.badge.clock",
            tint: ATHLTHTheme.vitality
        )

        appendChange(
            to: &items,
            percent: snapshot.sleepChangePercent,
            threshold: 5,
            noun: tr("Average sleep", "Gjennomsnittlig søvn"),
            icon: "moon.stars.fill",
            tint: .purple
        )

        appendChange(
            to: &items,
            percent: snapshot.stepsChangePercent,
            threshold: 10,
            noun: ATHLTHLocalization.choose(english: "Daily steps", norwegian: "Daglige steg"),
            icon: "figure.walk",
            tint: .orange
        )

        return items.sorted {
            abs($0.percent) > abs($1.percent)
        }
    }

    private func appendChange(
        to items: inout [InsightsChangeItem],
        percent: Double?,
        threshold: Double,
        noun: String,
        icon: String,
        tint: Color
    ) {
        guard let percent, percent.isFinite,
              abs(percent) >= threshold
        else {
            return
        }

        let direction = percent >= 0 ? "up" : "down"
        let title = "\(noun): \(percent >= 0 ? tr("increased", "økt") : tr("reduced", "redusert")) \(Int(abs(percent).rounded())) %"

        items.append(
            InsightsChangeItem(
                id: "\(noun)-\(direction)",
                title: title,
                detail: tr("Compared with the previous 28 days.", "Sammenlignet med foregående 28 dager."),
                icon: icon,
                tint: tint,
                percent: percent
            )
        )
    }

    @MainActor
    private func loadTrend() async {
        guard health.healthDataAvailable else {
            trendSnapshot = nil
            trendError = "Apple Health is unavailable on this device."
            updatePersonalFindings()
            return
        }

        guard health.hasRequestedAuthorization else {
            trendSnapshot = nil
            trendError = "Connect Apple Health to compare your recent trends."
            updatePersonalFindings()
            return
        }

        isLoadingTrend = true
        trendError = nil
        defer { isLoadingTrend = false }

        let calendar = Calendar.current
        let end = Date()
        let start =
            calendar.date(
                byAdding: .day,
                value: -28,
                to: end
            ) ??
            end.addingTimeInterval(-2_419_200)
        let previousStart =
            calendar.date(
                byAdding: .day,
                value: -28,
                to: start
            ) ??
            start.addingTimeInterval(-2_419_200)

        let owner = session.profile.userID
        do {
            let updated = try await health.progressSnapshot(
                startDate: start,
                endDate: end,
                previousStartDate: previousStart,
                previousEndDate: start,
                grouping: .week
            )
            guard !Task.isCancelled, session.profile.userID == owner else { return }
            trendSnapshot = updated
            updatePersonalFindings()
        } catch {
            guard !Task.isCancelled, session.profile.userID == owner else { return }
            trendSnapshot = nil
            trendError = error.localizedDescription
            updatePersonalFindings()
        }
    }

    private func formatDuration(
        _ duration: TimeInterval
    ) -> String {
        guard duration > 0 else { return "—" }

        let totalMinutes = max(
            Int((duration / 60).rounded()),
            0
        )
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return minutes == 0
                ? "\(hours)h"
                : "\(hours)h \(minutes)m"
        }

        return "\(minutes)m"
    }
}

private struct InsightsChangeItem: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let tint: Color
    let percent: Double
}

/// Compact companion to ATHLTHTrainTodayCoverView: same borderless
/// status-bar artwork, warm editorial type and overlaid section control.
private struct ATHLTHInsightsCoverHero: View {
    let imageName: String
    let subtitle: String
    @Binding var selection: ATHLTHInsightsSection

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var headingSize: CGFloat = 43
    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.defaultTheme.rawValue

    var body: some View {
        // Match Train Today while retaining the original artwork for every section.
        let _ = appearanceTheme
        let isMidnight = ATHLTHTheme.isMidnight
        let highlight = isMidnight
            ? Color(red: 0.94, green: 0.97, blue: 1.0)
            : ATHLTHInsightsStyle.canvas
        let lowerWash = isMidnight
            ? Color(red: 0.72, green: 0.82, blue: 0.94)
            : ATHLTHInsightsStyle.canvas

        GeometryReader { geometry in
            let safeTop = max(geometry.safeAreaInsets.top,
                              ATHLTHCoverSafeArea.statusBarTop)

            ZStack(alignment: .topLeading) {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
                    // Keep the cover cropped to the final container bounds.
                    // Do not interpolate its frame when Insights sections
                    // change: that briefly stretches the artwork on screen.
                    .frame(width: geometry.size.width,
                           height: geometry.size.height)
                    .clipped()
                    .saturation(isMidnight ? 0.84 : 1.0)
                    .colorMultiply(isMidnight ? Color(red: 0.88, green: 0.95, blue: 1.0) : .white)
                    .transaction { transaction in
                        transaction.animation = nil
                    }
                    .accessibilityHidden(true)

                // Train's bright readable cover treatment instead of the
                // opaque dark overlay previously obscuring the Insights art.
                LinearGradient(
                    stops: [
                        .init(color: highlight
                            .opacity(0.91), location: 0),
                        .init(color: highlight
                            .opacity(0.73), location: 0.39),
                        .init(color: .clear, location: 0.88)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .allowsHitTesting(false)

                LinearGradient(
                    colors: [.clear, lowerWash.opacity(0.28)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 0) {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            eyebrow
                            ATHLTHInsightsNavigation(selection: $selection)
                        }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 7) {
                                eyebrow
                                Spacer(minLength: 3)
                                ATHLTHInsightsNavigation(selection: $selection)
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                eyebrow
                                ATHLTHInsightsNavigation(selection: $selection)
                            }
                        }
                    }

                    Text(ATHLTHLocalization.choose(
                        english: "Insights", norwegian: "Innsikt"
                    ))
                    .font(.system(size: min(headingSize, 59),
                                  weight: .regular, design: .serif))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .padding(.top, 22)
                    .accessibilityAddTraits(.isHeader)

                    Text(subtitle)
                        .font(.system(.title3, design: .serif))
                        .foregroundStyle(ATHLTHInsightsStyle.ink.opacity(0.74))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 7)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 24 + safeTop)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .topLeading)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: 0, bottomLeading: 25,
                                   bottomTrailing: 25, topTrailing: 0),
                style: .continuous
            ))
        }
        // Deliberately shorter than Train Today (378 pt), but includes the
        // same measured status-bar bleed on phones with a Dynamic Island.
        .frame(height: (dynamicTypeSize.isAccessibilitySize ? 360 : 292)
                      + ATHLTHCoverSafeArea.statusBarTop)
        .accessibilityElement(children: .contain)
    }

    private var eyebrow: some View {
        Text(ATHLTHLocalization.choose(english: "INSIGHTS", norwegian: "INNSIKT"))
            .font(.caption2.weight(.semibold))
            .tracking(2.4)
            .foregroundStyle(ATHLTHInsightsStyle.ink.opacity(0.74))
            .lineLimit(1)
    }
}
