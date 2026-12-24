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
    @State private var loadSummary: ATHLTHInsightsLoadSummary?
    @EnvironmentObject private var session: AppSessionStore
    #if ATHLTH_GARMIN_PERSONAL && DEBUG
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared
    @Environment(\.scenePhase) private var garminScenePhase
    #endif
    @Environment(\.scenePhase) private var recoveryScenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var checkInStore = RecoverySorenessStore()
    @State private var dailyFormHistory: [ATHLTHDailyFormPolicy.Day] = []
    @State private var showingCheckIn = false
    @State private var showingReadinessExplanation = false
    @State private var recoverySnapshot = RecoveryTrendSnapshot.empty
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
    @State private var trendSnapshot: HealthProgressSnapshot?
    @State private var showingWorkoutCoach = false
    @State private var workoutCoachPrompt = ""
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
            .navigationDestination(isPresented: $showingWorkoutCoach) {
                RecoveryCoachInboxDestinationView(
                    initialQuestion: workoutCoachPrompt,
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
                    assessment: dailyFormAssessment,
                    history: dailyFormHistory
                )
            }
            .refreshable {
                guard isActive else { return }
                if !health.shouldDeferAutomaticHealthWork {
                    await health.refreshAll()
                }
                await loadRecoverySignals()
                await loadTrend()
            }
            .task(id: "\(isActive)-\(session.profile.userID.uuidString)") {
                guard isActive else { return }
                checkInStore.reloadFromStorage()
                refreshDailyFormHistory()
                updateWorkoutProjection(health.workouts)
                refreshMuscleRecovery(strength.workoutHistory)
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
                // The visible cards come first; the 56-day comparison only
                // feeds the findings further down.
                await loadRecoverySignals()
                await loadTrend()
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
                refreshMuscleRecovery(history)
                updateWorkoutProjection(health.workouts)
            }
            .onChange(of: phone.historyRevision) { _, _ in
                guard isActive else { return }
                updateWorkoutProjection(health.workouts)
            }
            .onChange(of: session.profile.userID) { _, _ in
                workoutProjectionGate.reset()
                lastInsightsWorkouts = nil
                loadSummary = nil
                muscleRecoveryStatuses = []
                recoverySignalsTask?.cancel()
                recoverySignalsTask = nil
                cancelMuscleRecovery()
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
                updateWorkoutProjection(health.workouts)
                refreshMuscleRecovery(strength.workoutHistory)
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
                updateWorkoutProjection(health.workouts)
                refreshMuscleRecovery(strength.workoutHistory)
                scheduleRecoverySignalsRefresh()
            }
        }
    }

    private var phoneInsightsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ATHLTHInsightsCoverHero(
                    imageName: "ProgressHero",
                    subtitle: tr("Understand your body. Train smarter.",
                                 "Forstå kroppen din. Tren smartere.")
                )
                .padding(.horizontal, -17)

                LazyVStack(alignment: .leading, spacing: 18) { cards }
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
    }

    private var studioInsightsContent: some View {
        GeometryReader { geometry in
            let wide = ATHLTHStudioWorkspaceLayout.usesDetailRail(width: geometry.size.width, accessibility: dynamicTypeSize.isAccessibilitySize)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tr("Insights", "Innsikt"))
                        .font(.system(.largeTitle, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHInsightsStyle.ink)
                        .accessibilityAddTraits(.isHeader)
                    if wide {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .top),
                                            GridItem(.flexible(), spacing: 16, alignment: .top)],
                                  alignment: .leading, spacing: 16) { cards }
                    } else {
                        LazyVStack(alignment: .leading, spacing: 16) { cards }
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

    /// One page with one question: what can the body take today, and what
    /// should I train? Progress over time lives in Train › Progress.
    @ViewBuilder
    private var cards: some View {
        readinessOverviewCard
        muscleRecoveryCard
        ATHLTHInsightsLoadCard(summary: session.signedIn ? loadSummary : nil)
        ATHLTHInsightsRecoveryCard(days: recoverySnapshot.days)
        if !cachedPersonalFindings.isEmpty {
            ATHLTHPersonalInsightsView(findings: cachedPersonalFindings)
        }
        ATHLTHInsightsHealthLibraryEntry()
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
        let review = ATHLTHTrainingWeekReview.calculate(workouts, now: now, calendar: calendar)
        let recent = ATHLTHInsightsRecordedSummary.calculate(workouts, now: now, calendar: calendar).recentSeconds
        let updated = ATHLTHInsightsLoadSummary.make(review: review, recentSeconds: recent)
        if loadSummary != updated { loadSummary = updated }
    }

    private var muscleRecoveryCard: some View {
        let owner = session.profile.userID
        return ATHLTHInsightsMuscleCard(statuses: muscleRecoveryStatuses,
            sorenessRatings: checkInStore.todayRatings,
            canUseCoach: session.hasPaidAccess,
            onSoreness: { group, level in
                guard session.signedIn, session.profile.userID == owner else { return }
                let scoped = RecoverySorenessStore(accountID: owner)
                scoped.set(level, for: group)
                checkInStore.reloadFromStorage()
                refreshMuscleRecovery(strength.workoutHistory)
            },
            onCreateWorkout: { createWorkout(for: $0) })
            .equatable()
            .id(owner)
    }

    /// The athlete chose this explicitly. Only muscle names are written into
    /// the question; Coach asks before using health information.
    private func createWorkout(for muscles: [String]) {
        guard session.hasPaidAccess else {
            onSelectTab(1)
            return
        }
        let list = muscles.joined(separator: ", ").lowercased()
        workoutCoachPrompt = tr("Create a strength workout for today with focus on \(list).",
                                "Lag en styrkeøkt for i dag med fokus på \(list).")
        showingWorkoutCoach = true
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
    }

    private var dailyFormAssessment: ATHLTHDailyFormPolicy.Assessment {
        ATHLTHDailyFormPolicy.assess(
            entry: checkInStore.todayEntry, measuredScore: health.recovery.score)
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
                if !ATHLTHStoreDemoGate.isActive {
                    Text(Date.now.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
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
                        .font(.subheadline)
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

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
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
        if assessment.displayScore != nil {
            return ATHLTHDailyFormSentence.text(
                assessment: assessment,
                state: assessment.displayState(measuredState: health.recovery.state),
                sleepSeconds: health.sleep.totalAsleep,
                loadRatio: recoverySnapshot.trainingLoad.ratio
            )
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

    @MainActor
    private func loadTrend() async {
        guard health.healthDataAvailable else {
            trendSnapshot = nil
            updatePersonalFindings()
            return
        }

        guard health.hasRequestedAuthorization else {
            trendSnapshot = nil
            updatePersonalFindings()
            return
        }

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
        return ATHLTHMetricText.compactDuration(minutes: totalMinutes)
    }
}

/// Compact companion to ATHLTHTrainTodayCoverView: same borderless
/// status-bar artwork, warm editorial type and overlaid section control.
private struct ATHLTHInsightsCoverHero: View {
    let imageName: String
    let subtitle: String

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
                    Text(ATHLTHLocalization.choose(
                        english: "Insights", norwegian: "Innsikt"
                    ))
                    .font(.system(size: min(headingSize, 59),
                                  weight: .regular, design: .serif))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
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
        .frame(height: (dynamicTypeSize.isAccessibilitySize ? 290 : 212)
                      + ATHLTHCoverSafeArea.statusBarTop)
        .accessibilityElement(children: .contain)
    }
}
