import Charts
import MapKit
import PhotosUI
import SwiftUI
import UIKit

private enum WorkoutHistoryFilter: String, CaseIterable, Identifiable {
    case all
    case running
    case walking
    case strength

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .running: return "Run"
        case .walking: return "Walk"
        case .strength: return "Strength"
        }
    }

    func includes(_ activity: WorkoutActivity) -> Bool {
        switch self {
        case .all:
            return true
        case .running:
            return activity == .running
        case .walking:
            return activity == .walking
        case .strength:
            return activity == .strength
        }
    }
}

struct WorkoutHistoryPreviewSection: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore

    @State private var workouts: [SocialPublishableWorkout] = []
    @State private var loading = false

    var body: some View {
        ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Recent Activity", norwegian: "Siste aktivitet"))
                        .font(.title3.bold())
                    Text(ATHLTHLocalization.choose(english: "Your latest completed workouts.", norwegian: "Dine siste fullførte treningsøkter."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                NavigationLink {
                    WorkoutHistoryView()
                } label: {
                    Text(ATHLTHLocalization.choose(english: "See All", norwegian: "Se alle"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accent)
                }
            }

            if loading && workouts.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
            } else if workouts.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.title2)
                        .foregroundStyle(ATHLTHTheme.accent)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(english: "No workouts yet", norwegian: "Ingen treningsøkter ennå"))
                            .font(.subheadline.weight(.semibold))
                        Text(ATHLTHLocalization.choose(english: "Completed workouts will appear here automatically.", norwegian: "Fullførte økter vises automatisk her."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .padding(.top, 12)
            } else {
                VStack(spacing: 10) {
                    ForEach(workouts.prefix(3)) { workout in
                        NavigationLink {
                            WorkoutHistoryDetailView(workout: workout)
                        } label: {
                            WorkoutHistoryRow(workout: workout)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
            }
        }
        .task {
            await load()
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }

        let healthItems: [SocialPublishableWorkout]
        if health.hasRequestedAuthorization,
           let summaries = try? await health.workoutHistory() {
            healthItems = summaries.map { summary in
                // The same single Watch workout owns the linked strength log,
                // including timed cardio sets and their measurement provenance.
                // Never show it a second time as an independent running entry.
                if let linkedStrength = strength.workoutHistory.first(where: {
                    $0.healthMetrics.healthKitWorkoutUUID == summary.id
                }) {
                    return SocialPublishableWorkout(strengthWorkout: linkedStrength)
                }
                return SocialPublishableWorkout(summary: summary)
            }
        } else {
            healthItems = []
        }

        let localStrength = strength.workoutHistory
            .filter {
                $0.isFinished &&
                $0.healthMetrics.healthKitWorkoutUUID == nil
            }
            .map(SocialPublishableWorkout.init)

        workouts = (healthItems + localStrength)
            .sorted { $0.startDate > $1.startDate }
    }
}

struct WorkoutHistoryView: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore

    let startDate: Date?
    let endDate: Date?

    @State private var workouts: [SocialPublishableWorkout] = []
    @State private var filter: WorkoutHistoryFilter = .all
    @State private var loading = false
    #if ATHLTH_GARMIN_PERSONAL && DEBUG
    @EnvironmentObject private var garminSession: AppSessionStore
    @Environment(\.scenePhase) private var garminScenePhase
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared
    private var garminAccount: UUID? {
        garminScenePhase == .active && garminSession.signedIn && !garminSession.previewModeEnabled
            ? garminSession.profile.userID : nil
    }
    private var garminWorkouts: [GarminImportedActivity] {
        guard let account = garminAccount, let snapshot = garminStore.snapshot(for: account) else { return [] }
        return snapshot.workouts.filter { item in
            filter.includes(GarminHistoryMatchPolicy.activity(for: item)) &&
            (startDate.map { item.workout.startedAt >= $0 } ?? true) &&
            (endDate.map { item.workout.startedAt <= $0 } ?? true)
        }
    }
    #endif

    init(
        startDate: Date? = nil,
        endDate: Date? = nil
    ) {
        self.startDate = startDate
        self.endDate = endDate
    }

    private var filtered: [SocialPublishableWorkout] {
        workouts.filter { workout in
            guard filter.includes(workout.activity) else {
                return false
            }

            if let startDate,
               workout.startDate < startDate {
                return false
            }

            if let endDate,
               workout.startDate > endDate {
                return false
            }

            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker(ATHLTHLocalization.choose(english: "Workout type", norwegian: "Treningsform"), selection: $filter) {
                ForEach(WorkoutHistoryFilter.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .padding()

            #if ATHLTH_GARMIN_PERSONAL && DEBUG
            let rows = GarminUnifiedHistoryRow.merge(local: filtered, garmin: garminWorkouts)
            #else
            let rows = filtered.map { GarminUnifiedHistoryRow.local($0) }
            #endif

            if loading && rows.isEmpty {
                Spacer()
                ProgressView(ATHLTHLocalization.choose(english: "Loading workout history…", norwegian: "Laster treningshistorikk…"))
                Spacer()
            } else if rows.isEmpty {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(english: "No workouts", norwegian: "Ingen treningsøkter"),
                    systemImage: "figure.run.circle",
                    description: Text(ATHLTHLocalization.choose(english: "Completed workouts from Apple Health and ATHLTH will appear here.", norwegian: "Fullførte økter fra Apple Health og ATHLTH vises her."))
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 11) {
                        ForEach(rows) { row in
                            switch row {
                            case .local(let workout):
                                NavigationLink {
                                    WorkoutHistoryDetailView(workout: workout)
                                } label: {
                                    WorkoutHistoryRow(workout: workout)
                                        .padding(12)
                                        .background(ATHLTHUnifiedDesign.surface, in: RoundedRectangle(cornerRadius: 18))
                                }
                                .buttonStyle(.plain)
                            case .garmin(let item, let possibleDuplicate):
                                #if ATHLTH_GARMIN_PERSONAL && DEBUG
                                if let account = garminAccount {
                                    NavigationLink {
                                        GarminReadOnlyWorkoutDetail(accountID: account, activityID: item.workout.id)
                                    } label: {
                                        GarminExistingWorkoutRow(item: item, possibleDuplicate: possibleDuplicate)
                                            .padding(12)
                                            .background(ATHLTHUnifiedDesign.surface, in: RoundedRectangle(cornerRadius: 18))
                                    }
                                    .buttonStyle(.plain)
                                }
                                #else
                                EmptyView()
                                #endif
                            }
                        }
                    }
                    .padding()
                }
            }
        }
        .background(ATHLTHUnifiedDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Workout History", norwegian: "Treningshistorikk"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
        .refreshable {
            await load(forceRefresh: true)
            #if ATHLTH_GARMIN_PERSONAL && DEBUG
            if let account = garminAccount { garminStore.refresh(account: account, force: true) }
            #endif
        }
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        .task(id: "\(garminAccount?.uuidString ?? "")|\(garminStore.connected)") {
            if let account = garminAccount { garminStore.refresh(account: account) }
        }
        #endif
    }

    private func load(forceRefresh: Bool = false) async {
        loading = true
        defer { loading = false }

        if forceRefresh && health.hasRequestedAuthorization {
            await health.refreshAll()
        }

        let healthItems: [SocialPublishableWorkout]
        if health.hasRequestedAuthorization,
           let summaries = try? await health.workoutHistory() {
            healthItems = summaries.map { summary in
                // The same single Watch workout owns the linked strength log,
                // including timed cardio sets and their measurement provenance.
                // Never show it a second time as an independent running entry.
                if let linkedStrength = strength.workoutHistory.first(where: {
                    $0.healthMetrics.healthKitWorkoutUUID == summary.id
                }) {
                    return SocialPublishableWorkout(strengthWorkout: linkedStrength)
                }
                return SocialPublishableWorkout(summary: summary)
            }
        } else {
            healthItems = []
        }

        let localStrength = strength.workoutHistory
            .filter {
                $0.isFinished &&
                $0.healthMetrics.healthKitWorkoutUUID == nil
            }
            .map(SocialPublishableWorkout.init)

        workouts = (healthItems + localStrength)
            .sorted { $0.startDate > $1.startDate }
    }
}

struct WorkoutHistoryRow: View {
    @EnvironmentObject private var session: AppSessionStore
    let workout: SocialPublishableWorkout

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: workout.presentationIcon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.accent)
                .frame(width: 42, height: 42)
                .background(
                    ATHLTHTheme.accent.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 12)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(ATHLTHCompletedWorkoutNames.name(for: workout.id, userID: session.profile.userID) ?? workout.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(workout.startDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(workout.summaryText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(workout.source)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Image(systemName: "chevron.right")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
        }
    }
}

// Bounded, process-local cache of derived personal records only.
@MainActor
private enum ATHLTHSummaryRecordCache {
    struct Key: Hashable {
        let userID: UUID
        let workoutID: UUID
        let historyRevision: UUID
    }
    private static var values: [Key: [StrengthWorkoutPersonalRecord]] = [:]
    static func value(for key: Key) -> [StrengthWorkoutPersonalRecord]? {
        values[key]
    }
    static func insert(_ records: [StrengthWorkoutPersonalRecord], for key: Key) {
        if values.count >= 16 { values.removeAll(keepingCapacity: true) }
        values[key] = records
    }
}

struct WorkoutHistoryDetailView: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var pets: ATHLTHPetStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var phoneRecorder: IPhoneWorkoutStore
    @EnvironmentObject private var strengthWorkoutStore: StrengthWorkoutStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let workout: SocialPublishableWorkout

    @State private var cachedSoloGhostResult: ATHLTHSoloGhostComparison.Result?
    @State private var activity: SocialActivityRecord?
    @State private var healthDetail = WorkoutDetail()
    @State private var healthDetailLoaded = false
    @State private var replayContext: WorkoutAIInsightContext?
    @State private var recordsExpanded = false
    @State private var recordsLoaded = false
    @State private var summaryRecords: [StrengthWorkoutPersonalRecord] = []
    @State private var muscleMapExpanded = false
    @State private var exercisesExpanded = false
    @State private var expandedStrengthLog: StrengthWorkoutLog?
    @State private var splitsExpanded = false
    @State private var splitsLoaded = false
    @State private var kilometerSplits: [ATHLTHRunningResultInsights.KilometerSplit] = []
    @State private var pulseExpanded = false
    @State private var pulseLoaded = false
    @State private var pulseZones: [Double] = []
    @State private var pulseChartPoints: [ATHLTHRunningHeartRatePoint] = []
    @State private var replayRequested = false
    @State private var replayLoaded = false
    @State private var showingReview = false
    @State private var startingGhostRace = false
    @State private var ghostRaceError: String?
    @State private var ghostCaptureDevice: WorkoutCaptureDevice = .iPhone

    private var ghostDeviceReady: Bool {
        switch ghostCaptureDevice {
        case .iPhone: return phoneRecorder.active == nil
        case .appleWatch: return watchConnection.isReady && !watchConnection.workoutLaunchInProgress
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                hero
                metricGrid
                if workout.activity == .strength {
                    strengthDetailsCard
                    hybridCard
                    summaryMuscleCard
                    summaryRecordsCard
                }
                pulseZoneCard
                if workout.activity == .running || workout.activity == .walking {
                    splitsCard
                }

                // A single location rule across History, Run and Strength:
                // venue check-in for indoor; a real saved map for outdoor GPS.
                ATHLTHWorkoutLocationSection(
                    workout: workout,
                    hasRecordedGPS: healthDetailLoaded &&
                        ATHLTHWorkoutExperienceEngine.hasValidGPSLocation(
                            in: healthDetail
                        ),
                    isLoadingGPS: !healthDetailLoaded
                ) {
                    if healthDetailLoaded {
                        WorkoutLocationMapCard(
                            detail: healthDetail,
                            activity: workout.activity
                        )
                    }
                }

                DisclosureGroup(isExpanded: $replayRequested) {
                    if replayLoaded {
                        ATHLTHWorkoutReplayCard(workout: workout, context: replayContext)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    }
                } label: {
                    Label("ATHLTH Replay", systemImage: "sparkles")
                        .font(.headline)
                }
                .padding()
                .task(id: replayRequested) {
                    guard replayRequested, !replayLoaded else { return }
                    let context = await health.athlthReplayContext(
                        for: workout,
                        maximumHeartRateBPM: session.onboardingProfile?.maximumHeartRateBPM
                    )
                    guard !Task.isCancelled else { return }
                    replayContext = context
                    replayLoaded = true
                }

                if workout.activity == .running {
                    if let result = cachedSoloGhostResult {
                        ATHLTHSoloGhostHistoryCard(result: result)
                        NavigationLink {
                            GhostFriendRaceHubView(openInvitationOnAppear: true, preferredWorkoutID: workout.id)
                        } label: {
                            Label("Utfordre en venn", systemImage: "person.2")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                    }
                    ghostRaceCard
                }

                if workout.activity == .running &&
                   ATHLTHThreeMinuteAllOut.isTestTitle(workout.title) {
                    ATHLTHThreeMinuteAllOutMeasurementsView(
                        workoutID: workout.id,
                        userID: session.profile.userID
                    )
                    ATHLTHThreeMinuteAllOutProtocol()
                }
                workoutGearCard

                ATHLTHUnifiedCard {
                    HStack {
                        Text("Workout Review")
                            .font(.headline)
                        Spacer()

                        Button(activity == nil ? "Add" : "Edit") {
                            showingReview = true
                        }
                        .font(.caption.weight(.semibold))
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        reviewRow(
                            "Visibility",
                            activity.flatMap {
                                ProfileVisibility(rawValue: $0.visibility)?.title
                            } ?? "Not shared"
                        )

                        reviewRow(
                            "Effort",
                            effortText
                        )

                        if let names = activity?.metadata?["with_names"],
                           !names.isEmpty {
                            reviewRow("Trained with", names)
                        }

                        if let caption = activity?.metadata?["caption"],
                           !caption.isEmpty {
                            Divider()
                            Text(caption)
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text("No description added.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 10)
                }

                ATHLTHUnifiedCard {
                    ATHLTHSectionHeader(title: "Source")
                    HStack {
                        Label(workout.source, systemImage: sourceIcon)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("Saved in ATHLTH")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                }
            }
            .padding()
        }
        .background(ATHLTHUnifiedDesign.canvas.ignoresSafeArea())
        .navigationTitle("Workout")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: workout.id) {
            cachedSoloGhostResult = nil
            healthDetailLoaded = false
            let shouldRefreshGear = gear.items.isEmpty
            async let gearRefresh: Void = {
                if shouldRefreshGear {
                    await gear.refresh()
                }
            }()

            async let activityResult = social.workoutActivity(for: workout.id)
            let detail = await health.workoutDetail(for: workout.id)
            guard !Task.isCancelled else { return }
            healthDetail = detail
            healthDetailLoaded = true
            if workout.activity == .running {
                cachedSoloGhostResult = ATHLTHRunningPerformanceHistory.soloGhostResult(
                    userID: session.profile.userID, workoutID: workout.id)
            }
            activity = await activityResult
            await gearRefresh
        }
        .alert(
            "Ghost Race",
            isPresented: Binding(
                get: { ghostRaceError != nil },
                set: { visible in
                    if !visible {
                        ghostRaceError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ghostRaceError ?? "")
        }
        .sheet(isPresented: $showingReview, onDismiss: {
            Task {
                activity = await social.workoutActivity(for: workout.id)
                await gear.refresh()
            }
        }) {
            PostWorkoutReviewView(
                workout: workout,
                wasAutoPublished: activity != nil
            )
        }
    }

    @ViewBuilder
    private var hybridCard: some View {
        if let count = workout.strengthCardioExerciseCount, count > 0 {
            ATHLTHUnifiedCard {
                Label(ATHLTHLocalization.choose(english: "Cardio within workout", norwegian: "Kondisjon i økten"), systemImage: "figure.run")
                    .font(.headline)
                VStack(spacing: 8) {
                    reviewRow(ATHLTHLocalization.choose(english: "Cardio exercises", norwegian: "Kondisjonsøvelser"), "\(count)")
                    if let seconds = workout.strengthCardioDurationSeconds, seconds > 0 {
                        reviewRow(ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"), durationText(Double(seconds)))
                    }
                    if let meters = workout.strengthCardioMeasuredMeters, meters.isFinite, meters > 0 {
                        reviewRow(ATHLTHLocalization.choose(english: "Measured distance", norwegian: "Målt distanse"), String(format: "%.2f km", meters / 1000))
                    }
                    if let meters = workout.strengthCardioEstimatedMeters, meters.isFinite, meters > 0 {
                        reviewRow(ATHLTHLocalization.choose(english: "Estimated distance", norwegian: "Estimert distanse"), String(format: "%.2f km", meters / 1000))
                    }
                }
                .padding(.top, 8)
            }
        }
    }

    @ViewBuilder
    private var summaryRecordsCard: some View {
        if workout.strengthExerciseCount != nil {
            if !recordsLoaded || !summaryRecords.isEmpty {
                ATHLTHUnifiedCard {
                    DisclosureGroup(isExpanded: $recordsExpanded) {
                        if recordsLoaded {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(summaryRecords, id: \.id) { record in
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: "rosette")
                                            .foregroundStyle(ATHLTHTheme.accent)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(record.exerciseName)
                                                .font(.subheadline.weight(.semibold))
                                            Text(record.value)
                                                .font(.headline)
                                                .foregroundStyle(ATHLTHTheme.accent)
                                            if !record.previousValue.isEmpty {
                                                Text(ATHLTHLocalization.choose(english: "Previously", norwegian: "Tidligere") + ": " + record.previousValue)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                        } else {
                            ProgressView()
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Personal records", norwegian: "Personlige rekorder"), systemImage: "trophy")
                            .font(.headline)
                    }
                }
                .task(id: recordsExpanded) {
                    guard recordsExpanded, !recordsLoaded else { return }
                    if let log = strengthWorkoutStore.workoutHistory.first(where: {
                        $0.isFinished && ($0.id == workout.id || $0.healthMetrics.healthKitWorkoutUUID == workout.id)
                    }) {
                        let key = ATHLTHSummaryRecordCache.Key(
                            userID: session.profile.userID,
                            workoutID: workout.id,
                            historyRevision: strengthWorkoutStore.workoutHistoryRevision
                        )
                        if let cached = ATHLTHSummaryRecordCache.value(for: key) {
                            summaryRecords = cached
                        } else {
                            summaryRecords = strengthWorkoutStore.workoutPersonalRecords(for: log)
                            ATHLTHSummaryRecordCache.insert(summaryRecords, for: key)
                        }
                    }
                    recordsLoaded = true
                }
            }
        }
    }

    @ViewBuilder
    private var summaryMuscleCard: some View {
        if let groups = workout.strengthMuscleGroups, !groups.isEmpty {
            ATHLTHUnifiedCard {
                DisclosureGroup(isExpanded: $muscleMapExpanded) {
                    if muscleMapExpanded {
                        StrengthMuscleMapView(profile: summaryMuscleProfile, compact: true)
                            .frame(height: 180)
                        Text(groups.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Trained muscles", norwegian: "Trente muskler"), systemImage: "figure.strengthtraining.traditional")
                        .font(.headline)
                }
            }
        }
    }

    private var summaryMuscleProfile:
        StrengthMuscleProfile {
        var scores:
            [StrengthMuscleRegion: Double] =
                [:]

        for muscle in
            workout.strengthMuscleGroups ??
            [] {
            for region in
                StrengthMuscleResolver
                    .regions(
                        for: muscle
                    ) {
                scores[
                    region,
                    default: 0
                ] += 1
            }
        }

        return StrengthMuscleProfile(
            activations:
                StrengthMuscleRegion
                    .allCases
                    .compactMap {
                        region in

                        guard let score =
                                scores[
                                    region
                                ],
                              score > 0
                        else {
                            return nil
                        }

                        return StrengthMuscleActivation(
                            region: region,
                            score: score
                        )
                    }
        )
    }

    @ViewBuilder
    private var strengthDetailsCard: some View {
        if workout.strengthPerformedExerciseSummaries?.isEmpty == false || workout.strengthExerciseCount != nil {
            ATHLTHUnifiedCard {
                DisclosureGroup(isExpanded: $exercisesExpanded) {
                    if exercisesExpanded {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if let log = expandedStrengthLog {
                                ForEach(log.exercises.indices, id: \.self) { index in
                                    let exercise = log.exercises[index]
                                    let sets = exercise.sets.filter(\.isCompleted)
                                    if !sets.isEmpty {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 10) {
                                                if let entry = exerciseLibrary.entryForLiveArtwork(exercise.exercise),
                                                   entry.imageStartURL != nil || entry.sourceIdentifier?.hasPrefix("athlth-core-") == true {
                                                    ExerciseArtwork(entry: entry, size: 40).equatable()
                                                        .accessibilityHidden(true)
                                                } else {
                                                    Image(systemName: "dumbbell.fill")
                                                        .foregroundStyle(ATHLTHTheme.accent)
                                                        .frame(width: 40, height: 40)
                                                        .accessibilityHidden(true)
                                                }
                                                Text(exercise.exercise.displayName)
                                                    .font(.subheadline.weight(.semibold))
                                            }
                                            ForEach(sets.indices, id: \.self) { setIndex in
                                                let set = sets[setIndex]
                                                HStack {
                                                    Text("\(setIndex + 1).")
                                                    if let reps = set.resolvedCompletedReps { Text("\(reps) reps") }
                                                    if let weight = set.completedWeightKilograms, set.recordsWeight != false, set.resolvedTargetKind == .reps { Text(String(format: "%.1f kg", weight)) }
                                                    if let seconds = set.resolvedCompletedDurationSeconds, seconds > 0 { Text(durationText(Double(seconds))) }
                                                    Spacer(minLength: 0)
                                                }.font(.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }
                            } else if let exercises = workout.strengthPerformedExerciseSummaries {
                            ForEach(exercises.indices, id: \.self) { index in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "dumbbell.fill")
                                        .foregroundStyle(ATHLTHTheme.accent)
                                    Text(exercises[index])
                                        .font(.subheadline)
                                    Spacer(minLength: 0)
                                }
                            }
                            }
                        }
                        .padding(.top, 8)
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Completed exercises", norwegian: "Gjennomførte øvelser"), systemImage: "list.bullet")
                        .font(.headline)
                }
            }
            .task(id: exercisesExpanded) {
                guard exercisesExpanded, expandedStrengthLog == nil else { return }
                expandedStrengthLog = strengthWorkoutStore.workoutHistory.first {
                    $0.isFinished && ($0.id == workout.id || $0.healthMetrics.healthKitWorkoutUUID == workout.id)
                }
            }
        }
    }

    private var splitsCard: some View {
        ATHLTHUnifiedCard {
            DisclosureGroup(isExpanded: $splitsExpanded) {
                if !splitsLoaded {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if kilometerSplits.isEmpty {
                    Text(ATHLTHLocalization.choose(english: "No verified kilometer splits", norwegian: "Ingen registrerte kilometertider"))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    if kilometerSplits.count > 1 {
                        Chart(kilometerSplits) { split in
                            BarMark(
                                x: .value("Kilometer", split.kilometer),
                                y: .value("Seconds per kilometer", split.durationSeconds)
                            )
                            .foregroundStyle(ATHLTHTheme.accent)
                        }
                        .chartYAxis {
                            AxisMarks { value in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let seconds = value.as(Double.self) {
                                        Text(durationText(seconds))
                                    }
                                }
                            }
                        }
                        .frame(height: 140)
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Pace per kilometer", norwegian: "Tempo per kilometer"))
                    }
                    LazyVStack(spacing: 8) {
                        ForEach(kilometerSplits) { split in
                            HStack {
                                Text("\(split.kilometer) km")
                                Spacer()
                                Text(durationText(split.durationSeconds) + " /km").monospacedDigit()
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.top, 8)
                }
            } label: {
                Label(ATHLTHLocalization.choose(english: "Kilometer splits", norwegian: "Kilometertider"), systemImage: "speedometer")
                    .font(.headline)
            }
        }
        .task(id: splitsExpanded) {
            guard splitsExpanded, !splitsLoaded else { return }
            var splits: [ATHLTHRunningResultInsights.KilometerSplit] = []
            if workout.isIndoor != true {
                splits = await health.runningDistanceKilometerSplits(for: workout.id)
                if splits.isEmpty {
                    if !healthDetailLoaded {
                        let detail = await health.workoutDetail(for: workout.id)
                        guard !Task.isCancelled else { return }
                        healthDetail = detail
                        healthDetailLoaded = true
                    }
                    splits = ATHLTHRunningResultInsights.kilometerSplits(from: healthDetail.route, reportedDistanceMeters: workout.distanceMeters)
                }
            }
            guard !Task.isCancelled else { return }
            if splits.isEmpty {
                let history = ATHLTHRunningPerformanceHistory.load(userID: session.profile.userID)
                let recorded = ATHLTHRunningPerformanceHistory.match(workoutID: workout.id, endDate: workout.endDate, duration: workout.duration, candidates: history)
                splits = ATHLTHRunningResultInsights.kilometerSplits(from: recorded?.minutes ?? [], reportedDistanceMeters: workout.distanceMeters)
            }
            guard !Task.isCancelled else { return }
            kilometerSplits = splits.filter { $0.durationSeconds.isFinite && $0.durationSeconds > 0 }
            splitsLoaded = true
        }
    }

    private var pulseZoneCard: some View {
        ATHLTHUnifiedCard {
            DisclosureGroup(isExpanded: $pulseExpanded) {
                if !pulseLoaded {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if pulseZones.isEmpty && pulseChartPoints.isEmpty {
                    Text(ATHLTHLocalization.choose(english: "No recorded heart rate timeline", norwegian: "Ingen registrert pulstidslinje"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    if !pulseChartPoints.isEmpty {
                        Chart(pulseChartPoints.indices, id: \.self) { index in
                            PointMark(x: .value("Time", pulseChartPoints[index].date), y: .value("BPM", pulseChartPoints[index].bpm))
                                .foregroundStyle(ATHLTHTheme.accent)
                                .symbolSize(8)
                        }
                        .frame(height: 140)
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Recorded heart rate", norwegian: "Registrert puls"))
                    }
                    let total = pulseZones.reduce(0, +)
                    ForEach(pulseZones.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(ATHLTHLocalization.choose(english: "Zone", norwegian: "Sone") + " \(index + 1)")
                                Spacer()
                                Text(durationText(pulseZones[index])).monospacedDigit()
                            }
                            .font(.caption.weight(.semibold))
                            ProgressView(value: pulseZones[index], total: total)
                                .tint(ATHLTHTheme.accent)
                        }
                        .padding(.vertical, 3)
                    }
                }
            } label: {
                Label(ATHLTHLocalization.choose(english: "Heart rate zones", norwegian: "Pulssoner"), systemImage: "heart.fill")
                    .font(.headline)
            }
        }
        .task(id: pulseExpanded) {
            guard pulseExpanded, !pulseLoaded else { return }
            let points = await health.runningHeartRateTimeline(for: workout.id)
            guard !Task.isCancelled else { return }
            let maximum = ATHLTHHeartRateZones.resolvedMaximumBPM(
                configured: session.onboardingProfile?.maximumHeartRateBPM,
                dateOfBirth: session.onboardingProfile?.dateOfBirth
            )
            let seconds = ATHLTHRunningHeartRateAnalysis.zoneDurations(points, maximumBPM: maximum).map(\.seconds)
            guard !Task.isCancelled else { return }
            pulseChartPoints = ATHLTHRunningHeartRateAnalysis.chartPoints(
                ATHLTHRunningHeartRateAnalysis.validPoints(points, from: workout.startDate, through: workout.endDate)
            )
            pulseZones = seconds.reduce(0, +) > 0 ? seconds : []
            pulseLoaded = true
        }
    }

    private var ghostRaceCard: some View {
        ATHLTHUnifiedCard {
            HStack(spacing: 13) {
                Image(systemName: "figure.run.circle.fill")
                    .font(.title2)
                    .foregroundStyle(ATHLTHTheme.vitality)
                    .frame(width: 46, height: 46)
                    .background(
                        ATHLTHTheme.vitalitySoft,
                        in: RoundedRectangle(
                            cornerRadius: 14
                        )
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Race this workout", norwegian: "Konkurrer mot denne økten"))
                        .font(.headline)

                    Text(
                        healthDetailLoaded &&
                        healthDetail.route.count >= 2
                            ? ATHLTHLocalization.choose(english: "Replay your recorded GPS effort.", norwegian: "Løp mot din registrerte GPS-økt.")
                            : ATHLTHLocalization.choose(english: "A recorded GPS route is required.", norwegian: "En registrert GPS-rute er påkrevd.")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    Task {
                        await startGhostRace()
                    }
                } label: {
                    if startingGhostRace {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Race")
                            .font(.caption.weight(.bold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.vitality)
                .disabled(
                    startingGhostRace ||
                    !healthDetailLoaded ||
                    healthDetail.route.count < 2 ||
                    !ghostDeviceReady
                )
            }
            Picker(ATHLTHLocalization.choose(english: "Recording device", norwegian: "Registreringsenhet"), selection: $ghostCaptureDevice) {
                Text("iPhone").tag(WorkoutCaptureDevice.iPhone)
                Text("Apple Watch").tag(WorkoutCaptureDevice.appleWatch)
            }
            .pickerStyle(.segmented)
            .padding(.top, 10)
        }
    }

    @MainActor
    private func startGhostRace() async {
        guard workout.activity == .running else {
            return
        }

        guard ghostDeviceReady, !startingGhostRace else {
            ghostRaceError = ATHLTHLocalization.choose(
                english: "Finish the active recording or connect your chosen device.",
                norwegian: "Avslutt aktiv registrering eller koble til valgt enhet.")
            return
        }

        startingGhostRace = true
        defer {
            startingGhostRace = false
        }

        do {
            try await GhostRaceStartService.start(
                workout: workout,
                detail: healthDetail,
                ownerID: session.profile.userID,
                ghostRace: ghostRace,
                watchConnection: watchConnection,
                phoneWorkout: phoneRecorder,
                captureDevice: ghostCaptureDevice,
                settings: settings,
                maximumHeartRateBPM: ATHLTHHeartRateZones.resolvedMaximumBPM(
                    configured: session.onboardingProfile?.maximumHeartRateBPM,
                    dateOfBirth: session.onboardingProfile?.dateOfBirth
                )
            )
        } catch {
            ghostRaceError = error.localizedDescription
        }
    }

    private var assignedGear: [ProfileGearItem] {
        let selectedIDs = gear.gearIDs(for: workout.id)
        return gear.items.filter {
            selectedIDs.contains($0.id)
        }
        .sorted {
            if $0.category == .shoes &&
                $1.category != .shoes {
                return true
            }
            if $1.category == .shoes &&
                $0.category != .shoes {
                return false
            }
            return $0.name.localizedCaseInsensitiveCompare(
                $1.name
            ) == .orderedAscending
        }
    }

    private var workoutGearCard: some View {
        ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Gear")
                        .font(.headline)

                    Text(
                        assignedGear.isEmpty
                            ? "No gear attached to this workout."
                            : "Equipment used for this workout."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Button(
                    assignedGear.isEmpty ? "Add" : "Edit"
                ) {
                    showingReview = true
                }
                .font(.caption.weight(.semibold))
            }

            if !assignedGear.isEmpty {
                VStack(spacing: 0) {
                    ForEach(assignedGear) { item in
                        NavigationLink {
                            ProfileGearDetailView(item: item)
                        } label: {
                            HStack(spacing: 11) {
                                ProfileGearCategoryIcon(
                                    category: item.category,
                                    size: 18
                                )
                                .frame(width: 38, height: 38)
                                .background(
                                    ATHLTHTheme.surfaceSage.opacity(0.55),
                                    in: RoundedRectangle(
                                        cornerRadius: 11
                                    )
                                )

                                VStack(
                                    alignment: .leading,
                                    spacing: 2
                                ) {
                                    Text(item.name)
                                        .font(
                                            .subheadline
                                                .weight(.semibold)
                                        )
                                        .foregroundStyle(.primary)

                                    if item.category == .shoes {
                                        let stats =
                                            gear.usageStats(for: item)
                                        Text(
                                            String(
                                                format: "%.0f km total",
                                                stats.totalDistanceMeters /
                                                    1_000
                                            )
                                        )
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    } else {
                                        Text(item.category.title)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)

                        if item.id != assignedGear.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(.top, 8)
            }
        }
    }

    private var hero: some View {
        ATHLTHUnifiedCard {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: workout.presentationIcon)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accent)
                    .frame(width: 54, height: 54)
                    .background(ATHLTHTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHCompletedWorkoutNames.name(for: workout.id, userID: session.profile.userID) ?? workout.title)
                        .font(.title2.bold())
                    Text(workout.startDate.formatted(date: .complete, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Label(workout.source, systemImage: sourceIcon)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let venue = workout.plannedTrainingPlaceName {
                        Label(venue, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var metricGrid: some View {
        let metrics = historicalMetrics
        return ATHLTHWorkoutMetricGrid(
            metrics: metrics,
            columnCount: metrics.count <= 2 ? 2 : 3
        )
    }

    private var historicalMetrics: [ATHLTHWorkoutDisplayMetric] {
        var metrics = [
            ATHLTHWorkoutDisplayMetric(
                icon: "timer",
                label: ATHLTHLocalization.choose(
                    english: "Time", norwegian: "Tid"
                ),
                value: durationText(workout.duration)
            )
        ]

        if let distance = workout.distanceMeters,
           distance.isFinite, distance > 0 {
            metrics.append(
                ATHLTHWorkoutDisplayMetric(
                    icon: "point.topleft.down.to.point.bottomright.curvepath",
                    label: ATHLTHLocalization.choose(
                        english: "Distance", norwegian: "Distanse"
                    ),
                    value: String(format: "%.2f km", distance / 1_000)
                )
            )
        }

        if let calories = workout.activeEnergyKilocalories,
           calories.isFinite, calories > 0 {
            metrics.append(
                ATHLTHWorkoutDisplayMetric(
                    icon: "flame.fill",
                    label: ATHLTHLocalization.choose(
                        english: "Energy", norwegian: "Energi"
                    ),
                    value: String(format: "%.0f kcal", calories)
                )
            )
        }
        if (workout.activity == .running || workout.activity == .walking),
           let distance = workout.distanceMeters, distance.isFinite, distance > 0,
           workout.duration.isFinite, workout.duration > 0 {
            let pace = workout.duration / (distance / 1000)
            if pace.isFinite, pace >= 1, pace < 86400 {
                metrics.append(ATHLTHWorkoutDisplayMetric(
                    icon: "speedometer",
                    label: ATHLTHLocalization.choose(english: "Avg pace", norwegian: "Snittempo"),
                    value: durationText(pace) + " /km"
                ))
            }
        }
        if let pulse = workout.recordedAverageHeartRate, pulse.isFinite, pulse > 0 {
            metrics.append(ATHLTHWorkoutDisplayMetric(
                icon: "heart.fill",
                label: ATHLTHLocalization.choose(english: "Avg HR", norwegian: "Snittpuls"),
                value: String(format: "%.0f bpm", Double(pulse))
            ))
        }
        if workout.activity == .strength {
            if let count = workout.strengthExerciseCount, count > 0 {
                metrics.append(ATHLTHWorkoutDisplayMetric(icon: "dumbbell.fill", label: ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"), value: "\(count)"))
            }
            if let reps = workout.strengthTotalReps, reps > 0 {
                metrics.append(ATHLTHWorkoutDisplayMetric(icon: "repeat", label: ATHLTHLocalization.choose(english: "Reps", norwegian: "Repetisjoner"), value: "\(reps)"))
            }
            if let volume = workout.strengthTotalVolumeKilograms, volume.isFinite, volume > 0 {
                metrics.append(ATHLTHWorkoutDisplayMetric(icon: "scalemass", label: ATHLTHLocalization.choose(english: "Volume", norwegian: "Volum"), value: String(format: "%.0f kg", volume)))
            }
        }
        return metrics
    }

    private func reviewRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private var effortText: String {
        guard let raw = activity?.metadata?["effort"],
              let effort = Int(raw)
        else {
            return "Not rated"
        }

        return "\(effort)/10 · \(PostWorkoutReviewView.effortLabel(effort))"
    }

    private var sourceIcon: String {
        if workout.source.contains("Garmin") {
            return "watch.analog"
        }

        if workout.source.contains("Watch") {
            return "applewatch"
        }

        if workout.source.contains("Health") {
            return "heart.fill"
        }

        return "figure.strengthtraining.traditional"
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded()), 0)
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let remainder = total % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }

        return String(format: "%d:%02d", minutes, remainder)
    }
}

struct WorkoutLocationMapCard: View {
    let detail: WorkoutDetail
    let activity: WorkoutActivity

    @State private var mapExpanded = false

    private var routeCoordinates: [CLLocationCoordinate2D] {
        let valid = detail.route.lazy.map(\.coordinate).filter {
            ATHLTHWorkoutExperienceEngine.isValidCoordinate($0)
        }
        // Only the display polyline is reduced; recorded GPS remains intact.
        let coordinates = Array(valid)
        guard coordinates.count > 1500 else { return coordinates }
        let stride = Double(coordinates.count - 1) / 1499
        return (0..<1500).map { coordinates[Int((Double($0) * stride).rounded())] }
    }

    private var singleLocation: CLLocation? {
        if let workoutLocation = detail.workoutLocation,
           ATHLTHWorkoutExperienceEngine.isValidCoordinate(
               workoutLocation.coordinate
           ) {
            return workoutLocation
        }

        return detail.route.first {
            ATHLTHWorkoutExperienceEngine.isValidCoordinate($0.coordinate)
        }
    }

    private var isRoute: Bool {
        detail.route.lazy.filter { ATHLTHWorkoutExperienceEngine.isValidCoordinate($0.coordinate) }.prefix(2).count >= 2
    }

    private var mapRegion: MKCoordinateRegion {
        let coordinates: [CLLocationCoordinate2D]

        if isRoute {
            coordinates = routeCoordinates
        } else if let singleLocation {
            coordinates = [singleLocation.coordinate]
        } else {
            coordinates = []
        }

        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                span: MKCoordinateSpan(
                    latitudeDelta: 0.01,
                    longitudeDelta: 0.01
                )
            )
        }

        var minLatitude = first.latitude
        var maxLatitude = first.latitude
        var minLongitude = first.longitude
        var maxLongitude = first.longitude

        for coordinate in coordinates.dropFirst() {
            minLatitude = min(minLatitude, coordinate.latitude)
            maxLatitude = max(maxLatitude, coordinate.latitude)
            minLongitude = min(minLongitude, coordinate.longitude)
            maxLongitude = max(maxLongitude, coordinate.longitude)
        }

        let latitudeDelta = max((maxLatitude - minLatitude) * 1.45, 0.004)
        let longitudeDelta = max((maxLongitude - minLongitude) * 1.45, 0.004)

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: (minLatitude + maxLatitude) / 2,
                longitude: (minLongitude + maxLongitude) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: latitudeDelta,
                longitudeDelta: longitudeDelta
            )
        )
    }

    var body: some View {
        ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isRoute ? "Route" : "Workout Location")
                        .font(.headline)

                    Text(
                        isRoute
                            ? "GPS route from Apple Health"
                            : locationSubtitle
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Image(
                    systemName:
                        isRoute
                            ? "point.topleft.down.to.point.bottomright.curvepath"
                            : "mappin.and.ellipse"
                )
                .foregroundStyle(ATHLTHTheme.accent)
            }

            DisclosureGroup(isExpanded: $mapExpanded) {
            if mapExpanded {
            let coordinates = routeCoordinates
            Map(initialPosition: .region(mapRegion)) {
                if isRoute {
                    MapPolyline(coordinates: coordinates)
                        .stroke(ATHLTHTheme.accent, lineWidth: 5)

                    if let start = coordinates.first {
                        Marker("Start", coordinate: start)
                            .tint(.green)
                    }

                    if let finish = coordinates.last {
                        Marker("Finish", coordinate: finish)
                            .tint(.red)
                    }
                } else if let singleLocation {
                    Marker(
                        activity == .strength
                            ? "Training location"
                            : "Workout location",
                        coordinate: singleLocation.coordinate
                    )
                    .tint(ATHLTHTheme.accent)
                }
            }
            .frame(height: 220)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
            )
            .padding(.top, 10)
            }
            } label: {
                Text(ATHLTHLocalization.choose(english: "Show map", norwegian: "Vis kart"))
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    private var locationSubtitle: String {
        if activity == .strength {
            return "Location saved with this strength workout"
        }

        return "Location saved with this workout"
    }
}

private struct PostWorkoutGhostSplit:
    Identifiable,
    Hashable {
    let kilometer: Int
    let userSplitSeconds: TimeInterval
    let ghostSplitSeconds: TimeInterval

    var id: Int { kilometer }

    var signedSegmentDeltaSeconds:
        TimeInterval {
        ghostSplitSeconds -
        userSplitSeconds
    }
}

struct PostWorkoutReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var pets: ATHLTHPetStore
    @EnvironmentObject private var notifications: ATHLTHNotificationStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var strengthWorkoutStore: StrengthWorkoutStore
    @EnvironmentObject private var workoutCompletion: WorkoutCompletionCoordinator
    @EnvironmentObject private var ghostRace:
        GhostRaceStore

    let workout: SocialPublishableWorkout
    let wasAutoPublished: Bool
    let requiresDecision: Bool
    let initialVisibilityOverride: ProfileVisibility?

    init(
        workout: SocialPublishableWorkout,
        wasAutoPublished: Bool,
        initialVisibilityOverride: ProfileVisibility? = nil,
        requiresDecision: Bool = false
    ) {
        self.workout = workout
        self.wasAutoPublished = wasAutoPublished
        self.requiresDecision = requiresDecision
        self.initialVisibilityOverride = initialVisibilityOverride
    }

    @State private var visibility: ProfileVisibility = .privateOnly
    @State private var descriptionText = ""
    @State private var reviewName: String? = nil
    @State private var nameDraft = ""
    @State private var editingReviewName = false
    @State private var sportsZoneSeconds: [Double] = []
    @State private var selectedSportCategory: ATHLTHSportCategory?
    @State private var effort = 5.0
    @State private var showingFeedPrivacyConfirmation = false
    @State private var feedPrivacyError: String?
    @State private var selectedFriendIDs: Set<UUID> = []
    @State private var selectedGearIDs: Set<UUID> = []
    @State private var selectedPetIDs: Set<UUID> = []
    @State private var saving = false
    @State private var alreadyPublished = false
    @State private var replayContext: WorkoutAIInsightContext?
    @State private var completionWaitingSeconds: TimeInterval?
    @State private var completionRoute: [CLLocation] = []
    @State private var completionHealthDistanceSplits: [ATHLTHRunningResultInsights.KilometerSplit] = []
    @State private var completionMeasuredPulse: [ATHLTHRunningHeartRatePoint] = []
    @State private var isAdvancedReview = false
    @State private var showingKilometerDetails = false
    @State private var showingTrainingPartners = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var selectedPhotoPreviews: [Data] = []
    @State private var mediaErrorMessage: String?
    @State private var strengthReviewPersonalRecords: [StrengthWorkoutPersonalRecord] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    summaryCard
                    if workout.isSports {
                        ATHLTHUnifiedCard {
                            Picker(ATHLTHLocalization.choose(english: "Sport", norwegian: "Idrett"), selection: $selectedSportCategory) {
                                Text(ATHLTHLocalization.choose(english: "General sports", norwegian: "Generell idrett")).tag(Optional<ATHLTHSportCategory>.none)
                                ForEach(ATHLTHSportCategory.allCases) { category in
                                    Text(category.title).tag(Optional(category))
                                }
                            }
                            .tint(ATHLTHTheme.accentDeep)
                            .accessibilityIdentifier("athlth-review-sport-category")
                        }
                    }
                    if workout.activity == .running &&
                       ATHLTHThreeMinuteAllOut.isTestTitle(workout.title) {
                        ATHLTHThreeMinuteAllOutMeasurementsView(
                            workoutID: workout.id,
                            userID: session.profile.userID
                        )
                        ATHLTHThreeMinuteAllOutProtocol()
                    }
                    if workout.activity != .strength {
                        resultStrip
                        if workout.isSports && !sportsZoneSeconds.isEmpty { sportsZonesCard }
                        if workout.activity == .running || workout.activity == .walking {
                            kilometerSplitsDisclosure
                        }
                    }
                    if let recorded = completedPhoneStepResults, !recorded.isEmpty {
                        recordedIntervalsReviewCard(recorded)
                    }

                    if let result =
                            relevantGhostResult,
                       let reference =
                            ghostRace.reference {
                        ghostRaceReviewCard(
                            result: result,
                            reference: reference
                        )
                    }

                    if let solo = ATHLTHRunningPerformanceHistory.soloGhostResult(
                        userID: session.profile.userID, workoutID: workout.id) {
                        ATHLTHSoloGhostHistoryCard(result: solo)
                    }

                    reflectionCard

                    if visibility != .privateOnly,
                       social.privacy?.recentActivityVisibility == "private" ||
                       social.privacy?.shareRecentActivity == false {
                        blockedActivityVisibilityNotice
                    }

                    ATHLTHUnifiedCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(
                                ATHLTHLocalization.choose(
                                    english: "Share this workout with friends",
                                    norwegian: "Del denne økten med venner"
                                ),
                                isOn: Binding(
                                    get: { visibility != .privateOnly },
                                    set: { enabled in
                                        visibility = enabled ? .friends : .privateOnly
                                        if enabled && (
                                            social.privacy?.shareRecentActivity != true ||
                                            social.privacy?.recentActivityVisibility == "private"
                                        ) {
                                            showingFeedPrivacyConfirmation = true
                                        }
                                    }
                                )
                            )
                            .font(.subheadline.weight(.semibold))
                            .tint(ATHLTHPlanDesign.accentInk)

                            Text(ATHLTHLocalization.choose(
                                english: "Only a basic workout summary is shared. Heart rate, zones, calories and raw HealthKit data stay private.",
                                norwegian: "Bare en enkel øktoppsummering deles. Puls, pulssoner, kalorier og rå Apple Helse-data forblir private."
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }

                    ATHLTHWorkoutReplayCard(
                        workout: workout,
                        context: replayContext
                    )

                    if isAdvancedReview {
                        if let impact =
                                workoutCompletion.impact(
                                    for: workout.id
                                ),
                           !impact.items.isEmpty {
                            impactCard(impact)
                        }

                        workoutPhotoCard

                        sectionLabel(
                            ATHLTHLocalization.choose(
                                english: "DETAILS & SHARING",
                                norwegian: "DETALJER & DELING"
                            ),
                            subtitle:
                                ATHLTHLocalization.choose(
                                    english:
                                        "Optional details for your training history and activity.",
                                    norwegian:
                                        "Valgfrie detaljer for treningshistorikken og aktiviteten din."
                                )
                        )

                        WorkoutGearSelectionCard(
                            selectedGearIDs: $selectedGearIDs,
                            activity: workout.activity
                        )
                        ATHLTHWorkoutPetSelectionCard(selectedPetIDs: $selectedPetIDs)

                        compactTrainTogetherButton
                    }

                    if isAdvancedReview {
                        visibilityCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(
                ATHLTHPremiumCanvas(
                    accent:
                        ATHLTHPlanDesign.accent.opacity(0.18)
                )
            )
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Workout Complete",
                    norwegian: "Økt fullført"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement: .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: requiresDecision ? "Save privately" : "Cancel",
                            norwegian: requiresDecision ? "Lagre privat" : "Avbryt"
                        )
                    ) {
                        guard !saving else { return }
                        if requiresDecision {
                            visibility = .privateOnly
                            Task { await save() }
                        } else {
                            dismiss()
                        }
                    }
                }

                ToolbarItem(
                    placement: .confirmationAction
                ) {
                    Button {
                        withAnimation(
                            .easeInOut(
                                duration: 0.18
                            )
                        ) {
                            isAdvancedReview
                                .toggle()
                        }
                    } label: {
                        Text(
                            isAdvancedReview
                                ? ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Less",
                                        norwegian:
                                            "Mindre"
                                    )
                                : ATHLTHLocalization.choose(
                                    english: "More", norwegian: "Mer"
                                )
                        )
                        .font(
                            .caption.weight(
                                .bold
                            )
                        )
                        .padding(
                            .horizontal,
                            10
                        )
                        .frame(height: 32)
                        .foregroundStyle(
                            isAdvancedReview
                                ? Color.white
                                : completionAccent
                        )
                        .background(
                            isAdvancedReview
                                ? completionAccent
                                : completionAccent
                                    .opacity(0.10),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .sheet(
                isPresented:
                    $showingTrainingPartners
            ) {
                NavigationStack {
                    ScrollView {
                        ATHLTHUnifiedCard {
                            WorkoutFriendPicker(
                                selectedFriendIDs:
                                    $selectedFriendIDs
                            )
                        }
                        .padding(16)
                    }
                    .navigationTitle(
                        ATHLTHLocalization.choose(
                            english:
                                "Train Together",
                            norwegian:
                                "Tren sammen"
                        )
                    )
                    .navigationBarTitleDisplayMode(
                        .inline
                    )
                    .toolbar {
                        ToolbarItem(
                            placement:
                                .confirmationAction
                        ) {
                            Button(
                                ATHLTHLocalization.choose(
                                    english: "Done",
                                    norwegian: "Ferdig"
                                )
                            ) {
                                showingTrainingPartners =
                                    false
                            }
                        }
                    }
                    .task {
                        if social
                            .trainingPartners
                            .isEmpty {
                            await social.refresh()
                        }
                    }
                }
                .presentationDetents([
                    .medium,
                    .large
                ])
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                saveBar
            }
            .interactiveDismissDisabled(requiresDecision)
            .alert(ATHLTHLocalization.choose(english: "Workout name", norwegian: "Navn på økten"), isPresented: $editingReviewName) {
                TextField(ATHLTHLocalization.choose(english: "Workout name", norwegian: "Øktnavn"), text: $nameDraft)
                Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                    reviewName = ATHLTHCompletedWorkoutNames.clean(nameDraft) ?? completionWorkoutTitle
                }
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
            }
            .confirmationDialog(
                ATHLTHLocalization.choose(
                    english: "Allow friends to see your shared workouts?",
                    norwegian: "Vil du la venner se delte treningsøkter?"
                ),
                isPresented: $showingFeedPrivacyConfirmation,
                titleVisibility: .visible
            ) {
                Button(ATHLTHLocalization.choose(
                    english: "Enable for friends", norwegian: "Aktiver for venner"
                )) {
                    Task { await enableSharedActivityForFriends() }
                }
                Button(ATHLTHLocalization.choose(
                    english: "Keep private", norwegian: "Behold privat"
                ), role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "Your profile's Recent Activity is private. Enabling it for friends can also reveal older workouts you already shared with friends or publicly. Your private workout recordings remain private.",
                    norwegian: "Siste aktivitet på profilen din er privat. Aktivering for venner kan også gjøre tidligere økter du har delt med venner eller offentlig synlige. Private treningsopptak forblir private."
                ))
            }
            .task {
                async let reviewLoad: Void =
                    loadExistingReview()
                async let replayLoad: Void =
                    loadReplayContext()
                async let routeLoad: Void =
                    loadCompletionRoute()
                async let pulseLoad: Void =
                    loadCompletionPulse()
                async let distanceSplitLoad: Void =
                    loadCompletionHealthDistanceSplits()
                async let mediaLoad: Void =
                    social.refreshWorkoutMedia()

                _ = await (
                    reviewLoad,
                    replayLoad,
                    routeLoad,
                    pulseLoad,
                    distanceSplitLoad,
                    mediaLoad
                )
                await automaticallyShareNewWorkoutIfConsented()
            }
            // Refresh only the matching review when the phone's final Health export settles.
            .onChange(of: phoneWorkout.lastCompletedWorkout?.id) { _, _ in
                guard let finished = phoneWorkout.lastCompletedWorkout,
                      (finished.healthID ?? finished.id) == workout.id else { return }
                Task { @MainActor in
                    async let route: Void = loadCompletionRoute()
                    async let pulse: Void = loadCompletionPulse()
                    async let splits: Void = loadCompletionHealthDistanceSplits()
                    async let replay: Void = loadReplayContext()
                    _ = await (route, pulse, splits, replay)
                }
            }
            // PR comparisons traverse earlier strength history. Cache once
            // per completed workout; a change to RPE, visibility or another
            // review field must never repeat this expensive calculation.
            .task(id: completedStrengthLog?.id) {
                guard let finished = completedStrengthLog else {
                    strengthReviewPersonalRecords = []
                    return
                }
                strengthReviewPersonalRecords =
                    strengthWorkoutStore.workoutPersonalRecords(for: finished)
            }
            .onChange(
                of: selectedPhotoItems
            ) { _, items in
                Task {
                    await loadSelectedPhotos(
                        items
                    )
                }
            }
        }
    }

    /// Prefer workout-associated HealthKit distance over route geometry;
    /// preserve the existing GPS and indoor recorded-minute fallbacks.
    private var reviewedKilometerSplits: [ATHLTHRunningResultInsights.KilometerSplit] {
        if !completionHealthDistanceSplits.isEmpty {
            return completionHealthDistanceSplits
        }
        let routeSplits = ATHLTHRunningResultInsights.kilometerSplits(
            from: completionRoute, reportedDistanceMeters: workout.distanceMeters)
        if !routeSplits.isEmpty { return routeSplits }
        return ATHLTHRunningResultInsights.kilometerSplits(
            from: reviewedRunningMinutes,
            reportedDistanceMeters: workout.distanceMeters
        )
    }

    private var reviewedRunningMinutes: [ATHLTHRecordedRunningMinute] {
        let history = ATHLTHRunningPerformanceHistory.load(
            userID: session.profile.userID
        )
        let recorded = ATHLTHRunningPerformanceHistory.match(
            workoutID: workout.id,
            endDate: workout.endDate,
            duration: workout.duration,
            candidates: history
        )
        if let minutes = recorded?.minutes, !minutes.isEmpty { return minutes }
        guard let phone = phoneWorkout.lastCompletedWorkout,
              phone.id == workout.id || phone.healthID == workout.id
        else { return [] }
        return phone.recordedRunningMinutes ?? []
    }

    private var kilometerSplitsDisclosure: some View {
        let splits = reviewedKilometerSplits
        let measuredByKilometer = ATHLTHRunningKilometerPulseAnalysis.results(
            for: splits,
            measuredPulse: completionMeasuredPulse,
            recordedMinutes: reviewedRunningMinutes,
            athleteMaximumBPM:
                session.onboardingProfile?.maximumHeartRateBPM.map(Double.init)
        )
        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.24)) {
                    showingKilometerDetails.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "figure.run")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "Your kilometre splits",
                            norwegian: "Dine kilometersplitt"
                        ))
                        .font(.headline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text("\(splits.count) " + ATHLTHLocalization.choose(
                            english: "verified km splits", norwegian: "registrerte kilometersplitt"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer()
                    Image(systemName: showingKilometerDetails
                          ? "chevron.up" : "chevron.down")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showingKilometerDetails {
                Divider().padding(.horizontal, 14)
                if splits.isEmpty {
                    Text(ATHLTHLocalization.choose(
                        english: "No verified kilometer timestamps were recorded. We won't invent splits from the workout average.",
                        norwegian: "Det finnes ikke nok registrerte kilometermålinger. Vi beregner ikke fiktive splittider fra øktens snitt."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(16)
                } else {
                    HStack(spacing: 6) {
                        Text("KM").frame(width: 26, alignment: .leading)
                        Text(ATHLTHLocalization.choose(
                            english: "Pace", norwegian: "Tempo"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(ATHLTHLocalization.choose(
                            english: "Pulse", norwegian: "Puls"))
                            .frame(width: 58, alignment: .trailing)
                        Text(ATHLTHLocalization.choose(
                            english: "Zone", norwegian: "Sone"))
                            .frame(width: 37, alignment: .trailing)
                        Text(ATHLTHLocalization.choose(
                            english: "Time", norwegian: "Tid"))
                            .frame(width: 43, alignment: .trailing)
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.horizontal, 15)
                    .padding(.top, 12)
                    ForEach(splits) { split in
                        let seconds = Int(split.durationSeconds.rounded())
                        let pulse = measuredByKilometer[split.kilometer]
                        HStack(spacing: 6) {
                            Text("\(split.kilometer)")
                                .frame(width: 26, alignment: .leading)
                            Text(String(format: "%d:%02d/km",
                                        seconds / 60, seconds % 60))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(pulse.map { "\($0.averageBPM)" } ?? "—")
                                .frame(width: 58, alignment: .trailing)
                            Text(pulse?.observedZone.map { "Z\($0)" } ?? "—")
                                .foregroundStyle(
                                    pulse?.observedZone == nil
                                        ? ATHLTHPlanDesign.secondaryInk
                                        : ATHLTHPlanDesign.accentInk
                                )
                                .frame(width: 37, alignment: .trailing)
                            Text(String(format: "%d:%02d",
                                        seconds / 60, seconds % 60))
                                .frame(width: 43, alignment: .trailing)
                        }
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 10)
                        if split.id != splits.last?.id {
                            Divider().padding(.horizontal, 15)
                        }
                    }
                    Text(ATHLTHLocalization.choose(
                        english: "Only completed kilometres. Pulse is measured within each kilometre (bpm); zones use your profile maximum. — means no usable measurement or zone.",
                        norwegian: "Kun fullførte kilometer. Puls er målt per kilometer (bpm), og soner bruker makspuls fra profilen. — betyr manglende måling eller sone."
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding([.horizontal, .bottom], 15)
                }
            }
        }
        .athlthPlanCard(radius: 22)
    }

    private var completedPhoneStepResults: [ATHLTHRecordedRunningStep]? {
        guard let completed = phoneWorkout.lastCompletedWorkout,
              completed.id == workout.id || completed.healthID == workout.id else {
            return nil
        }
        return (completed.recordedRunningSteps ?? [])
            .sorted { $0.index < $1.index }
    }

    private func recordedIntervalsReviewCard(
        _ steps: [ATHLTHRecordedRunningStep]
    ) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Image(systemName: "timer")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(ATHLTHLocalization.choose(
                    english: "TIME PER WORKOUT PHASE",
                    norwegian: "TID PER ØKTDEL"
                ))
                .font(.caption.weight(.bold))
                .tracking(1)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            }
            Text(ATHLTHLocalization.choose(
                english: "Actual active time recorded for each part of the workout.",
                norwegian: "Registrert aktiv tid på oppvarming, drag, pauser og nedjogging."
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

            ForEach(steps, id: \.index) { step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        if let speed = step.actualSpeedKilometersPerHour {
                            Text(String(format: "%.1f km/t", speed))
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    Spacer()
                    Text(ATHLTHRunStepCountdown.display(step.activeSeconds))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                if step.index != steps.last?.index {
                    Divider().overlay(ATHLTHPlanDesign.warmDivider)
                }
            }
        }
        .padding(17)
        .athlthPlanCard(radius: 19)
    }

    /// Workout social IDs may refer to the HealthKit workout rather than
    /// the internal strength journal. Match either ID; never use an unrelated
    /// previous session's sets to populate a new completion review.
    private var completedStrengthLog: StrengthWorkoutLog? {
        guard workout.activity == .strength else { return nil }
        return strengthWorkoutStore.workoutHistory.first {
            $0.id == workout.id ||
            $0.healthMetrics.healthKitWorkoutUUID == workout.id
        }
    }

    @ViewBuilder
    private var summaryCard: some View {
        if workout.activity == .strength {
            ATHLTHStrengthCompletionReview(
                workout: workout,
                log: completedStrengthLog,
                personalRecords: strengthReviewPersonalRecords,
                muscleProfile: completionMuscleProfile,
                reviewTitle: reviewName ?? completionWorkoutTitle,
                editTitle: openReviewNameEditor
            )
        } else {
            nonStrengthSummaryCard
        }
    }

    private var nonStrengthSummaryCard: some View {
        ZStack(alignment: .bottomLeading) {
            summaryBackground

            LinearGradient(
                colors: [
                    Color.clear,
                    Color.black.opacity(0.16),
                    Color.black.opacity(0.74)
                ],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )

            VStack(
                alignment: .leading,
                spacing: 0
            ) {
                HStack {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "WORKOUT COMPLETE",
                            norwegian: "ØKT FULLFØRT"
                        ),
                        systemImage:
                            "checkmark.circle.fill"
                    )
                    .font(.caption2.bold())
                    .tracking(1.8)

                    Spacer()

                    Label(
                        workout.isIndoor == true &&
                        (workout.activity == .running || workout.activity == .walking)
                            ? ATHLTHLocalization.choose(
                                english: "TREADMILL", norwegian: "TREDEMØLLE")
                            : workout.source.uppercased(),
                        systemImage: workout.isIndoor == true &&
                            workout.activity == .running
                            ? "figure.run.treadmill" : workout.presentationIcon
                    )
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.0)
                    .padding(.horizontal, 11)
                    .frame(height: 29)
                    .background(Color.black.opacity(0.29), in: Capsule())
                }

                Spacer()

                Button(action: openReviewNameEditor) {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text(reviewName ?? heroHeadline)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .lineLimit(2).minimumScaleFactor(0.72)
                        Image(systemName: "pencil").font(.subheadline.weight(.semibold))
                    }
                }.buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Edit workout name", norwegian: "Rediger øktnavn"))

                Text(heroSubtitle)
                    .font(.system(size: 20, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.93))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.top, 5)

                Text(
                    workout.startDate.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    Color.white.opacity(0.72)
                )
                .padding(.top, 5)
            }
            .foregroundStyle(.white)
            .padding(20)
        }
        .frame(height: 225)
        .clipShape(
            RoundedRectangle(
                cornerRadius: 30,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 30,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.08),
                lineWidth: 0.8
            )
        }
        .shadow(
            color: Color.black.opacity(0.10),
            radius: 22,
            y: 12
        )
    }

    private var heroHeadline: String {
        if workout.isIndoor == true, workout.activity == .running {
            return ATHLTHLocalization.choose(
                english: "Indoor running", norwegian: "Løping innendørs")
        }
        if workout.isIndoor == true, workout.activity == .walking {
            return ATHLTHLocalization.choose(
                english: "Indoor walking", norwegian: "Gange innendørs")
        }
        return completionWorkoutTitle
    }

    private var heroSubtitle: String {
        if workout.isIndoor == true,
           workout.activity == .running || workout.activity == .walking {
            let trimmed = workout.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "iPhone Run" ||
                trimmed == "iPhone Walk" || trimmed == "Running" ||
                trimmed == "Walking" {
                return ATHLTHLocalization.choose(
                    english: "Treadmill", norwegian: "Tredemølle")
            }
            return trimmed
        }
        return completionActivityTitle
    }

    private func openReviewNameEditor() {
        nameDraft = reviewName ?? completionWorkoutTitle
        editingReviewName = true
    }

    private var completionActivityTitle: String {
        if workout.isSports { return selectedSportCategory?.title ?? workout.sportsActivityTitle }
        switch workout.activity {
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåtur")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .cycling: return ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
        case .swimming: return ATHLTHLocalization.choose(english: "Swimming", norwegian: "Svømming")
        case .hiking: return ATHLTHLocalization.choose(english: "Hiking", norwegian: "Fottur")
        case .hiit: return "HIIT"
        case .rowing: return ATHLTHLocalization.choose(english: "Rowing", norwegian: "Roing")
        case .elliptical: return ATHLTHLocalization.choose(english: "Elliptical", norwegian: "Ellipsemaskin")
        case .stairClimbing: return ATHLTHLocalization.choose(english: "Stair climbing", norwegian: "Trappetrening")
        case .yoga: return "Yoga"
        case .coreTraining: return ATHLTHLocalization.choose(english: "Core training", norwegian: "Kjernetrening")
        case .other: return ATHLTHLocalization.choose(english: "Workout", norwegian: "Treningsøkt")
        }
    }

    private var completionWorkoutTitle: String {
        if workout.isSports { return selectedSportCategory?.title ?? workout.sportsActivityTitle }
        let original = workout.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if original.isEmpty || original == "Økt completed" { return completionActivityTitle }
        let genericEnglish = [
            workout.activity.rawValue,
            "\(workout.activity.rawValue) completed",
            "Run completed",
            "Walk completed",
            "Løp completed",
            "Styrke completed"
        ]
        guard genericEnglish.contains(where: {
            $0.caseInsensitiveCompare(original) == .orderedSame
        }) else {
            return original
        }
        let norwegianTitle: String
        switch workout.activity {
        case .running: norwegianTitle = "Løpeøkt fullført"
        case .walking: norwegianTitle = "Gåtur fullført"
        case .strength: norwegianTitle = "Styrkeøkt fullført"
        default: norwegianTitle = "\(completionActivityTitle) fullført"
        }
        return ATHLTHLocalization.choose(
            english: "\(workout.activity.rawValue) completed",
            norwegian: norwegianTitle
        )
    }

    @ViewBuilder
    private var summaryBackground: some View {
        if workout.isIndoor == true,
           workout.activity == .running || workout.activity == .walking {
            Image("TreadmillRecentCardHero")
                .resizable()
                .scaledToFill()
                .athlthBoundedFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

        } else if (workout.activity == .running ||
                workout.activity == .walking),
           completionRoute.count >= 2 {
            Map(
                initialPosition:
                    .region(
                        completionRouteRegion
                    )
            ) {
                MapPolyline(
                    coordinates:
                        completionRoute.map(
                            \.coordinate
                        )
                )
                .stroke(
                    ATHLTHPlanDesign.accent,
                    lineWidth: 5
                )
            }
            .id(completionRoute.count)
            .allowsHitTesting(false)

        } else if
            workout.activity == .strength,
            !completionMuscleProfile
                .activations.isEmpty {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(
                            red: 0.31,
                            green: 0.24,
                            blue: 0.17
                        ),
                        Color(
                            red: 0.10,
                            green: 0.09,
                            blue: 0.09
                        )
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                HStack {
                    Spacer()

                    StrengthMuscleMapView(
                        profile:
                            completionMuscleProfile,
                        compact: true
                    )
                    .frame(
                        width: 190,
                        height: 172
                    )
                    .padding(.trailing, 10)
                    .opacity(0.92)
                }
            }

        } else if workout.activity == .strength {
            Image("StrengthFeedGym")
                .resizable()
                .scaledToFill()
                .athlthBoundedFill()
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
                .clipped()

        } else {
            LinearGradient(
                colors: [
                    completionAccent.opacity(0.92),
                    Color(
                        red: 0.07,
                        green: 0.08,
                        blue: 0.11
                    )
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(
                systemName:
                    workout.activity.icon
            )
            .font(
                .system(
                    size: 132,
                    weight: .medium
                )
            )
            .symbolRenderingMode(
                .hierarchical
            )
            .foregroundStyle(
                Color.white.opacity(0.10)
            )
            .offset(x: 118, y: -4)
        }
    }

    private var completionMuscleProfile:
        StrengthMuscleProfile {
        var scores:
            [StrengthMuscleRegion: Double] =
                [:]

        for muscle in
            workout.strengthMuscleGroups ??
            [] {
            for region in
                StrengthMuscleResolver
                    .regions(
                        for: muscle
                    ) {
                scores[
                    region,
                    default: 0
                ] += 1
            }
        }

        return StrengthMuscleProfile(
            activations:
                StrengthMuscleRegion
                    .allCases
                    .compactMap {
                        region in

                        guard let score =
                                scores[
                                    region
                                ],
                              score > 0
                        else {
                            return nil
                        }

                        return StrengthMuscleActivation(
                            region: region,
                            score: score
                        )
                    }
        )
    }

    private var completionRouteRegion:
        MKCoordinateRegion {
        let coordinates =
            completionRoute.map(
                \.coordinate
            )

        guard let first =
                coordinates.first
        else {
            return MKCoordinateRegion(
                center:
                    CLLocationCoordinate2D(
                        latitude: 0,
                        longitude: 0
                    ),
                span:
                    MKCoordinateSpan(
                        latitudeDelta: 0.02,
                        longitudeDelta: 0.02
                    )
            )
        }

        var minLatitude =
            first.latitude
        var maxLatitude =
            first.latitude
        var minLongitude =
            first.longitude
        var maxLongitude =
            first.longitude

        for coordinate in
            coordinates.dropFirst() {
            minLatitude =
                min(
                    minLatitude,
                    coordinate.latitude
                )
            maxLatitude =
                max(
                    maxLatitude,
                    coordinate.latitude
                )
            minLongitude =
                min(
                    minLongitude,
                    coordinate.longitude
                )
            maxLongitude =
                max(
                    maxLongitude,
                    coordinate.longitude
                )
        }

        let latitudeDelta =
            max(
                (
                    maxLatitude -
                    minLatitude
                ) * 1.35,
                0.004
            )
        let longitudeDelta =
            max(
                (
                    maxLongitude -
                    minLongitude
                ) * 1.35,
                0.004
            )

        return MKCoordinateRegion(
            center:
                CLLocationCoordinate2D(
                    latitude:
                        (
                            minLatitude +
                            maxLatitude
                        ) / 2,
                    longitude:
                        (
                            minLongitude +
                            maxLongitude
                        ) / 2
                ),
            span:
                MKCoordinateSpan(
                    latitudeDelta:
                        latitudeDelta,
                    longitudeDelta:
                        longitudeDelta
                )
        )
    }

    @ViewBuilder
    private var resultStrip: some View {
        if workout.isSports {
            sportsResultsGrid
        } else if workout.activity == .running || workout.activity == .walking {
            enduranceResultsGrid
        } else {
            compactResultStrip
        }
    }

    private var sportsResultsGrid: some View {
        let summary = completionMetrics
        var metrics: [(String, String, String)] = [(ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"), summary.durationText, "timer")]
        if summary.distanceMeters != nil {
            metrics.append((ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"), summary.distanceText, "location.fill"))
        }
        if summary.speedKilometersPerHour != nil {
            metrics.append((ATHLTHLocalization.choose(english: "Avg speed", norwegian: "Snittfart"), summary.speedText, "speedometer"))
        }
        if summary.activeCalories != nil { metrics.append((ATHLTHLocalization.choose(english: "Energy", norwegian: "Energi"), summary.calorieText, "flame.fill")) }
        if summary.averageHeartRate != nil { metrics.append((ATHLTHLocalization.choose(english: "Avg HR", norwegian: "Snittpuls"), summary.averagePulseText, "heart.fill")) }
        if summary.maximumHeartRate != nil { metrics.append((ATHLTHLocalization.choose(english: "Max HR", norwegian: "Makspuls"), summary.maximumPulseText, "heart.text.square.fill")) }
        if let elevation = replayContext?.elevationGainMeters, elevation.isFinite, elevation > 0 { metrics.append((ATHLTHLocalization.choose(english: "Elevation", norwegian: "Høydemeter"), String(format: "+%.0f m", elevation), "mountain.2.fill")) }
        return ATHLTHUnifiedCard {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 17) {
                ForEach(metrics.indices, id: \.self) { index in
                    completionStat(metrics[index].0, value: metrics[index].1, icon: metrics[index].2, tint: completionAccent)
                }
            }
        }
    }

    private var sportsZonesCard: some View {
        let total = sportsZoneSeconds.reduce(0, +)
        let colors: [Color] = [.gray, .brown.opacity(0.55), .brown, .orange, .red]
        return ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(ATHLTHLocalization.choose(english: "Heart rate zones", norwegian: "Pulssoner")).font(.headline)
                Text(ATHLTHLocalization.choose(english: "High intensity (Z4–Z5)", norwegian: "Høy intensitet (Z4–Z5)") + " · " + durationText(sportsZoneSeconds[3] + sportsZoneSeconds[4])).font(.subheadline.weight(.semibold))
                ForEach(0..<5, id: \.self) { index in
                    HStack(spacing: 8) {
                        Text("Z\(index + 1)").font(.caption.weight(.bold)).frame(width: 26, alignment: .leading)
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.gray.opacity(0.12))
                                Capsule().fill(colors[index]).frame(width: proxy.size.width * CGFloat(total > 0 ? sportsZoneSeconds[index] / total : 0))
                            }
                        }.frame(height: 7)
                        Text(durationText(sportsZoneSeconds[index])).font(.caption.monospacedDigit()).frame(width: 56, alignment: .trailing)
                        Text(String(format: "%.0f %%", total > 0 ? sportsZoneSeconds[index] / total * 100 : 0)).font(.caption.monospacedDigit()).frame(width: 45, alignment: .trailing)
                    }
                }
                Text(ATHLTHLocalization.choose(english: "Percentages reflect recorded time in zones, not the entire session. Unmeasured gaps are excluded.", norwegian: "Prosentene viser registrert tid i sonene, ikke hele økten. Perioder uten målinger er utelatt.")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// All values here are backed by the completed workout or HealthKit.
    /// Missing pulse, energy, reliable GPS stillness or incline shows a dash.
    private var enduranceResultsGrid: some View {
        let summary = completionMetrics
        return VStack(spacing: 0) {
            completionStatsRow(
                (ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                 summary.durationText, "stopwatch", completionAccent),
                (ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                 summary.distanceText, "location.fill", completionAccent),
                (ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo"),
                 summary.paceText, "speedometer", completionAccent)
            )

            Rectangle().fill(ATHLTHTheme.divider.opacity(0.62)).frame(height: 0.7)

            completionStatsRow(
                (ATHLTHLocalization.choose(english: "Avg HR", norwegian: "Puls snitt"),
                 summary.averagePulseText, "heart.fill", .red),
                (ATHLTHLocalization.choose(english: "Max HR", norwegian: "Puls maks"),
                 summary.maximumPulseText, "heart.text.square.fill", .red),
                (ATHLTHLocalization.choose(english: "Calories", norwegian: "Kalorier"),
                 summary.calorieText, "flame.fill", completionAccent)
            )

            Rectangle().fill(ATHLTHTheme.divider.opacity(0.62)).frame(height: 0.7)

            completionStatsRow(
                (ATHLTHLocalization.choose(english: "Avg speed", norwegian: "Hastighet snitt"),
                 summary.speedText, "speedometer", completionAccent),
                (ATHLTHLocalization.choose(english: "Waiting time", norwegian: "Ventetid"),
                 completionWaitingSeconds.map { waitingTimeText($0) } ?? "—",
                 "pause.circle", completionAccent),
                (workout.isIndoor == true
                    ? ATHLTHLocalization.choose(english: "Incline", norwegian: "Stigning")
                    : ATHLTHLocalization.choose(english: "Elevation", norwegian: "Høydemeter"),
                 elevationOrInclineText, "mountain.2.fill", completionAccent)
            )
            if completionWaitingSeconds != nil {
                Text(ATHLTHLocalization.choose(
                    english: "Estimated GPS stillness (stops of 10 s or longer). Pauses without location data may be missing.",
                    norwegian: "Anslått GPS-stillstand (stopp på minst 10 sek). Pauser uten posisjonsdata kan mangle."
                ))
                .font(.system(size: 10))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            LinearGradient(
                colors: [ATHLTHPlanDesign.surface, ATHLTHPlanDesign.canvas],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 25, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 25, style: .continuous)
                .stroke(ATHLTHPlanDesign.warmDivider, lineWidth: 0.8)
        }
    }

    private func completionStatsRow(
        _ left: (String, String, String, Color),
        _ middle: (String, String, String, Color),
        _ right: (String, String, String, Color)
    ) -> some View {
        HStack(spacing: 0) {
            completionStat(left.0, value: left.1, icon: left.2, tint: left.3)
            Rectangle()
                .fill(ATHLTHPlanDesign.warmDivider.opacity(0.70))
                .frame(width: 1, height: 55)
            completionStat(middle.0, value: middle.1, icon: middle.2, tint: middle.3)
            Rectangle()
                .fill(ATHLTHPlanDesign.warmDivider.opacity(0.70))
                .frame(width: 1, height: 55)
            completionStat(right.0, value: right.1, icon: right.2, tint: right.3)
        }
        .frame(minHeight: 87)
    }

    private func completionStat(
        _ title: String,
        value: String,
        icon: String,
        tint: Color
    ) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Text(value)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.60)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var completionMetrics: ATHLTHWorkoutSummaryEngine {
        ATHLTHWorkoutSummaryEngine(
            duration: workout.duration,
            distanceMeters: workout.distanceMeters ?? (workout.isSports ? replayContext?.distanceMeters : nil),
            activeCalories: workout.activeEnergyKilocalories ?? replayContext?.activeEnergyKilocalories,
            averageHeartRate: replayContext?.averageHeartRateBPM ?? workout.recordedAverageHeartRate,
            maximumHeartRate: replayContext?.maxHeartRateBPM ?? workout.recordedMaximumHeartRate,
            activity: workout.isSports ? "sports" : workout.activity == .running ? "running" : workout.activity == .walking ? "walking" : "other"
        )
    }

    private var completionDistanceText: String { completionMetrics.distanceText }
    private var completionPaceText: String { completionMetrics.paceText }
    private func bpmText(_ value: Double?) -> String { ATHLTHWorkoutSummaryEngine.pulseText(value) }
    private var calorieText: String { completionMetrics.calorieText }
    private var averageSpeedText: String { completionMetrics.speedText }

    private var elevationOrInclineText: String {
        if workout.isIndoor == true {
            guard let recorded = phoneWorkout.history.first(where: {
                $0.id == workout.id || $0.healthID == workout.id
            })?.treadmillInclinePercent,
            recorded.isFinite else { return "—" }
            return String(format: "%.0f %%", recorded)
        }
        guard let elevation = replayContext?.elevationGainMeters,
              elevation.isFinite, elevation >= 0 else { return "—" }
        return String(format: "+%.0f m", elevation)
    }

    private var compactResultStrip: some View {
        HStack(spacing: 0) {
            resultMetric(
                title: ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                value: durationText(
                    workout.duration
                ),
                icon: "timer"
            )

            resultDivider

            if let distance =
                    workout.distanceMeters,
               distance > 0 {
                resultMetric(
                    title: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                    value: String(
                        format: "%.2f km",
                        distance / 1_000
                    ),
                    icon: "location.fill"
                )

                resultDivider

                resultMetric(
                    title: ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo"),
                    value: averagePaceText(
                        duration:
                            workout.duration,
                        distanceMeters:
                            distance
                    ),
                    icon: "speedometer"
                )
            } else if
                workout.activity == .strength,
                let exerciseCount =
                    workout.strengthExerciseCount,
                exerciseCount > 0 {
                resultMetric(
                    title: ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"),
                    value: "\(exerciseCount)",
                    icon: "dumbbell.fill"
                )

                resultDivider

                resultMetric(
                    title: ATHLTHLocalization.choose(english: "Volume", norwegian: "Volum"),
                    value:
                        strengthVolumeText ??
                        "—",
                    icon:
                        "scalemass.fill"
                )
            } else if let calories =
                        workout
                            .activeEnergyKilocalories,
                      calories > 0 {
                resultMetric(
                    title: ATHLTHLocalization.choose(english: "Energy", norwegian: "Energi"),
                    value: String(
                        format: "%.0f kcal",
                        calories
                    ),
                    icon: "flame.fill"
                )
            } else {
                resultMetric(
                    title: ATHLTHLocalization.choose(english: "Activity", norwegian: "Aktivitet"),
                    value:
                        workout.activity.rawValue,
                    icon:
                        workout.activity.icon
                )
            }
        }
        .padding(.vertical, 15)
        .padding(.horizontal, 6)
        .background(
            Color.white.opacity(0.88),
            in: RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.96),
                lineWidth: 0.8
            )
        }
    }

    private func resultMetric(
        title: String,
        value: String,
        icon: String
    ) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(
                    .system(
                        size: 13,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    completionAccent
                )

            Text(value)
                .font(
                    .subheadline.weight(
                        .bold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Text(title)
                .font(.caption2)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
        }
        .frame(maxWidth: .infinity)
    }

    private var resultDivider: some View {
        Rectangle()
            .fill(
                ATHLTHTheme.divider.opacity(0.80)
            )
            .frame(width: 1, height: 42)
    }

    private func impactCard(
        _ impact: WorkoutCompletionImpact
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 14
        ) {
            HStack(
                alignment: .top,
                spacing: 12
            ) {
                VStack(
                    alignment: .leading,
                    spacing: 4
                ) {
                    Text("WHAT THIS WORKOUT CHANGED")
                        .font(.caption2.weight(.bold))
                        .tracking(1.65)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )

                    Text("Your session is already connected across ATHLTH.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(
                            ATHLTHTheme.primaryText
                        )
                }

                Spacer(minLength: 8)

                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(completionAccent)
                    .frame(width: 38, height: 38)
                    .background(
                        completionAccent.opacity(0.09),
                        in: RoundedRectangle(
                            cornerRadius: 12,
                            style: .continuous
                        )
                    )
            }

            VStack(spacing: 0) {
                ForEach(
                    Array(impact.items.prefix(5))
                ) { item in
                    HStack(
                        alignment: .top,
                        spacing: 12
                    ) {
                        Image(
                            systemName:
                                item.systemImage
                        )
                        .font(
                            .system(
                                size: 15,
                                weight: .semibold
                            )
                        )
                        .foregroundStyle(
                            impactTint(
                                item.kind
                            )
                        )
                        .frame(
                            width: 36,
                            height: 36
                        )
                        .background(
                            impactTint(
                                item.kind
                            )
                            .opacity(0.09),
                            in: RoundedRectangle(
                                cornerRadius: 11,
                                style: .continuous
                            )
                        )

                        VStack(
                            alignment: .leading,
                            spacing: 3
                        ) {
                            Text(item.title)
                                .font(
                                    .subheadline
                                        .weight(.semibold)
                                )
                                .foregroundStyle(
                                    ATHLTHTheme.primaryText
                                )

                            Text(item.detail)
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme.mutedText
                                )
                                .fixedSize(
                                    horizontal: false,
                                    vertical: true
                                )
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 10)

                    if item.id !=
                        impact.items
                            .prefix(5)
                            .last?
                            .id {
                        Divider()
                            .opacity(0.58)
                            .padding(.leading, 48)
                    }
                }
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [
                    completionAccent.opacity(0.055),
                    Color.white.opacity(0.95)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                completionAccent.opacity(0.10),
                lineWidth: 0.8
            )
        }
    }

    private func impactTint(
        _ kind: WorkoutCompletionImpactKind
    ) -> Color {
        switch kind {
        case .goal:
            return ATHLTHTheme.vitality
        case .challenge:
            return .orange
        case .gear:
            return .blue
        case .achievement:
            return .purple
        }
    }

    private var relevantGhostResult:
        GhostRaceResult? {
        guard workout.activity == .running,
              let result =
                ghostRace.result,
              ghostRace.reference != nil
        else {
            return nil
        }

        // sourceWorkoutID belongs to the Ghost reference, not the run that
        // just finished. Match the result to the review by finish time and
        // final elapsed time so an older Ghost result can never leak into a
        // later ordinary workout review.
        let finishDelta =
            abs(
                result.finishedAt
                    .timeIntervalSince(
                        workout.endDate
                    )
            )
        let durationDelta =
            abs(
                result.elapsedTime -
                workout.duration
            )

        guard finishDelta <= 15 * 60,
              durationDelta <=
                max(
                    180,
                    workout.duration *
                        0.25
                )
        else {
            return nil
        }

        return result
    }

    private func ghostRaceReviewCard(
        result: GhostRaceResult,
        reference: GhostRaceReference
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 16
        ) {
            HStack(
                alignment: .top,
                spacing: 12
            ) {
                Image(
                    systemName:
                        "figure.run.circle.fill"
                )
                .font(
                    .system(
                        size: 19,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    completionAccent
                )
                .frame(
                    width: 42,
                    height: 42
                )
                .background(
                    completionAccent
                        .opacity(0.09),
                    in:
                        RoundedRectangle(
                            cornerRadius: 13,
                            style: .continuous
                        )
                )

                VStack(
                    alignment: .leading,
                    spacing: 3
                ) {
                    Text("GHOST RACE")
                        .font(
                            .caption2
                                .weight(.bold)
                        )
                        .tracking(1.7)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )

                    Text(
                        ghostResultHeadline(
                            result
                        )
                    )
                    .font(
                        .title3
                            .weight(.bold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )

                    Text(
                        ghostResultSubtitle(
                            result,
                            reference:
                                reference
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                }

                Spacer(
                    minLength: 4
                )

                Text(
                    ghostOverallDeltaText(
                        result
                    )
                )
                .font(
                    .headline
                        .monospacedDigit()
                )
                .foregroundStyle(
                    ghostResultTint(
                        result
                    )
                )
                .padding(
                    .horizontal,
                    10
                )
                .frame(
                    minHeight: 34
                )
                .background(
                    ghostResultTint(
                        result
                    )
                    .opacity(0.09),
                    in: Capsule()
                )
            }

            HStack(spacing: 8) {
                ghostMetric(
                    title:
                        ATHLTHLocalization
                            .choose(
                                english:
                                    "Your time",
                                norwegian:
                                    "Din tid"
                            ),
                    value:
                        durationText(
                            workout.duration
                        )
                )

                ghostMetric(
                    title:
                        ATHLTHLocalization
                            .choose(
                                english:
                                    "Ghost time",
                                norwegian:
                                    "Ghost-tid"
                            ),
                    value:
                        durationText(
                            result
                                .referenceDuration
                        )
                )

                ghostMetric(
                    title:
                        ATHLTHLocalization
                            .choose(
                                english:
                                    "Lead changes",
                                norwegian:
                                    "Lederskifter"
                            ),
                    value:
                        "\(result.leadChangeCount)"
                )
            }

            if result.maximumLeadMeters > 1 ||
                result.maximumDeficitMeters > 1 {
                HStack(spacing: 8) {
                    if result.maximumLeadMeters >
                        1 {
                        Label(
                            ATHLTHLocalization
                                .format(
                                    english:
                                        "Max lead %@",
                                    norwegian:
                                        "Maks foran %@",
                                    compactGhostDistance(
                                        result
                                            .maximumLeadMeters
                                    )
                                ),
                            systemImage:
                                "arrow.up.right"
                        )
                        .foregroundStyle(
                            .green
                        )
                    }

                    if result.maximumDeficitMeters >
                        1 {
                        Label(
                            ATHLTHLocalization
                                .format(
                                    english:
                                        "Max behind %@",
                                    norwegian:
                                        "Maks bak %@",
                                    compactGhostDistance(
                                        result
                                            .maximumDeficitMeters
                                    )
                                ),
                            systemImage:
                                "arrow.down.right"
                        )
                        .foregroundStyle(
                            .orange
                        )
                    }

                    Spacer(
                        minLength: 0
                    )
                }
                .font(
                    .caption
                        .weight(.semibold)
                )
            }

            let splits =
                ghostSplitComparisons(
                    reference:
                        reference
                )

            if !splits.isEmpty {
                Divider()
                    .opacity(0.60)

                VStack(
                    alignment: .leading,
                    spacing: 10
                ) {
                    HStack {
                        Text(
                            ATHLTHLocalization
                                .choose(
                                    english:
                                        "GHOST SPLIT COMPARISON",
                                    norwegian:
                                        "GHOST-DUELL PER KILOMETER"
                                )
                        )
                        .font(
                            .caption2
                                .weight(.bold)
                        )
                        .tracking(1.35)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )

                        Spacer()

                        Text(
                            ATHLTHLocalization
                                .choose(
                                    english:
                                        "You · Ghost",
                                    norwegian:
                                        "Du · Ghost"
                                )
                        )
                        .font(.caption2)
                        .foregroundStyle(
                            .secondary
                        )
                    }

                    ForEach(splits) {
                        split in
                        ghostSplitRow(
                            split
                        )

                        if split.id !=
                            splits.last?.id {
                            Divider()
                                .opacity(
                                    0.45
                                )
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [
                    completionAccent
                        .opacity(0.055),
                    Color.white
                        .opacity(0.96)
                ],
                startPoint:
                    .topLeading,
                endPoint:
                    .bottomTrailing
            ),
            in:
                RoundedRectangle(
                    cornerRadius: 26,
                    style: .continuous
                )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                completionAccent
                    .opacity(0.11),
                lineWidth: 0.8
            )
        }
    }

    private func ghostMetric(
        title: String,
        value: String
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 3
        ) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
                .lineLimit(1)

            Text(value)
                .font(
                    .subheadline
                        .weight(.bold)
                        .monospacedDigit()
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )
                .lineLimit(1)
                .minimumScaleFactor(
                    0.75
                )
        }
        .padding(
            .horizontal,
            11
        )
        .padding(
            .vertical,
            9
        )
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .background(
            Color.primary
                .opacity(0.035),
            in:
                RoundedRectangle(
                    cornerRadius: 14,
                    style: .continuous
                )
        )
    }

    private func ghostSplitRow(
        _ split: PostWorkoutGhostSplit
    ) -> some View {
        HStack(spacing: 10) {
            Text(
                "\(split.kilometer) km"
            )
            .font(
                .subheadline
                    .weight(.bold)
            )
            .frame(
                width: 48,
                alignment: .leading
            )

            Text(
                splitPaceText(
                    split.userSplitSeconds
                )
            )
            .font(
                .subheadline
                    .weight(.semibold)
                    .monospacedDigit()
            )
            .frame(
                maxWidth: .infinity,
                alignment: .leading
            )

            Text(
                splitPaceText(
                    split.ghostSplitSeconds
                )
            )
            .font(
                .caption
                    .monospacedDigit()
            )
            .foregroundStyle(
                ATHLTHTheme
                    .mutedText
            )
            .frame(
                width: 62,
                alignment: .trailing
            )

            Text(
                ghostSplitDeltaText(
                    split
                        .signedSegmentDeltaSeconds
                )
            )
            .font(
                .caption
                    .weight(.bold)
                    .monospacedDigit()
            )
            .foregroundStyle(
                split
                    .signedSegmentDeltaSeconds >=
                    0
                    ? Color.green
                    : Color.orange
            )
            .frame(
                width: 54,
                alignment: .trailing
            )
        }
    }

    /// Both summary cards must show identical measured user kilometres.
    /// Ghost provides only the comparison timeline, never another estimate
    /// of the runner's pace from differently rescaled GPS coordinates.
    private func ghostSplitComparisons(
        reference: GhostRaceReference
    ) -> [PostWorkoutGhostSplit] {
        guard let officialDistance = workout.distanceMeters,
              officialDistance >= 1_000,
              reference.points.count >= 2
        else { return [] }

        let ghostDistance = max(
            reference.points.last?.cumulativeMeters ??
                reference.routeDistanceMeters,
            0
        )
        let sharedKilometers = Int(
            floor(min(officialDistance, ghostDistance) / 1_000)
        )
        guard sharedKilometers > 0 else { return [] }

        var comparisons: [PostWorkoutGhostSplit] = []
        var previousGhostElapsed: TimeInterval = 0

        for split in reviewedKilometerSplits {
            guard (1...sharedKilometers).contains(split.kilometer),
                  split.durationSeconds.isFinite,
                  split.durationSeconds > 0,
                  let ghostElapsed = ghostElapsedAtDistance(
                      Double(split.kilometer) * 1_000,
                      reference: reference
                  ),
                  ghostElapsed.isFinite,
                  ghostElapsed > previousGhostElapsed
            else { continue }

            comparisons.append(
                PostWorkoutGhostSplit(
                    kilometer: split.kilometer,
                    userSplitSeconds: split.durationSeconds,
                    ghostSplitSeconds: ghostElapsed - previousGhostElapsed
                )
            )
            previousGhostElapsed = ghostElapsed
        }
        return comparisons
    }

    private func routeCumulativeDistances(
        _ locations: [CLLocation]
    ) -> [Double] {
        guard !locations.isEmpty
        else {
            return []
        }

        var values =
            Array(
                repeating: 0.0,
                count:
                    locations.count
            )

        guard locations.count > 1
        else {
            return values
        }

        for index in
            1..<locations.count {
            values[index] =
                values[index - 1] +
                max(
                    locations[index]
                        .distance(
                            from:
                                locations[
                                    index - 1
                                ]
                        ),
                    0
                )
        }

        return values
    }

    private func userElapsedAtDistance(
        _ targetMeters: Double,
        locations: [CLLocation],
        rawCumulative: [Double],
        rawTotal: Double,
        officialDistance: Double,
        firstTimestamp: Date,
        timestampSpan: TimeInterval
    ) -> TimeInterval? {
        guard locations.count ==
                rawCumulative.count,
              locations.count >= 2,
              rawTotal > 0,
              officialDistance > 0
        else {
            return nil
        }

        let targetRawDistance =
            min(
                max(
                    targetMeters /
                    officialDistance,
                    0
                ),
                1
            ) *
            rawTotal

        guard let upperIndex =
                rawCumulative
                    .firstIndex(
                        where: {
                            $0 >=
                                targetRawDistance
                        }
                    )
        else {
            return workout.duration
        }

        if upperIndex == 0 {
            return 0
        }

        let lowerIndex =
            upperIndex - 1
        let lowerDistance =
            rawCumulative[
                lowerIndex
            ]
        let upperDistance =
            rawCumulative[
                upperIndex
            ]
        let span =
            max(
                upperDistance -
                lowerDistance,
                0.001
            )
        let fraction =
            min(
                max(
                    (
                        targetRawDistance -
                        lowerDistance
                    ) / span,
                    0
                ),
                1
            )

        let lowerProgress:
            Double
        let upperProgress:
            Double

        if timestampSpan > 10,
           workout.duration > 0 {
            lowerProgress =
                min(
                    max(
                        locations[
                            lowerIndex
                        ]
                        .timestamp
                        .timeIntervalSince(
                            firstTimestamp
                        ) /
                        timestampSpan,
                        0
                    ),
                    1
                )
            upperProgress =
                min(
                    max(
                        locations[
                            upperIndex
                        ]
                        .timestamp
                        .timeIntervalSince(
                            firstTimestamp
                        ) /
                        timestampSpan,
                        0
                    ),
                    1
                )
        } else {
            lowerProgress =
                lowerDistance /
                rawTotal
            upperProgress =
                upperDistance /
                rawTotal
        }

        let progress =
            lowerProgress +
            (
                upperProgress -
                lowerProgress
            ) *
            fraction

        return workout.duration *
            progress
    }

    private func ghostElapsedAtDistance(
        _ targetMeters: Double,
        reference: GhostRaceReference
    ) -> TimeInterval? {
        let points =
            reference.points

        guard points.count >= 2,
              let upperIndex =
                points.firstIndex(
                    where: {
                        $0.cumulativeMeters >=
                            targetMeters
                    }
                )
        else {
            return nil
        }

        if upperIndex == 0 {
            return points[0]
                .elapsedTime
        }

        let lower =
            points[
                upperIndex - 1
            ]
        let upper =
            points[
                upperIndex
            ]
        let distanceSpan =
            max(
                upper.cumulativeMeters -
                lower.cumulativeMeters,
                0.001
            )
        let fraction =
            min(
                max(
                    (
                        targetMeters -
                        lower.cumulativeMeters
                    ) /
                    distanceSpan,
                    0
                ),
                1
            )

        return lower.elapsedTime +
            (
                upper.elapsedTime -
                lower.elapsedTime
            ) *
            fraction
    }

    private func ghostResultHeadline(
        _ result: GhostRaceResult
    ) -> String {
        guard result.completedRoute,
              let signed =
                result.signedTimeSeconds
        else {
            return ATHLTHLocalization
                .choose(
                    english:
                        "Ghost comparison saved",
                    norwegian:
                        "Ghost-sammenligning lagret"
                )
        }

        if abs(signed) < 1 {
            return ATHLTHLocalization
                .choose(
                    english:
                        "Dead even with your Ghost",
                    norwegian:
                        "Helt likt med Ghost"
                )
        }

        return signed > 0
            ? ATHLTHLocalization
                .choose(
                    english:
                        "You beat your Ghost",
                    norwegian:
                        "Du slo Ghost"
                )
            : ATHLTHLocalization
                .choose(
                    english:
                        "Ghost finished ahead",
                    norwegian:
                        "Ghost kom foran"
                )
    }

    private func ghostResultSubtitle(
        _ result: GhostRaceResult,
        reference: GhostRaceReference
    ) -> String {
        if !result.completedRoute {
            return ATHLTHLocalization
                .choose(
                    english:
                        "ATHLTH could not confirm the full reference route, but the race data below is still useful.",
                    norwegian:
                        "ATHLTH kunne ikke bekrefte hele referanseruten, men løpsdataene under er fortsatt nyttige."
                )
        }

        return ATHLTHLocalization
            .format(
                english:
                    "Against %@ · %@",
                norwegian:
                    "Mot %@ · %@",
                reference.title,
                ghostOverallDeltaDetail(
                    result
                )
            )
    }

    private func ghostOverallDeltaText(
        _ result: GhostRaceResult
    ) -> String {
        guard let signed =
                result.signedTimeSeconds,
              result.completedRoute
        else {
            return "—"
        }

        let prefix =
            signed > 0
                ? "−"
                : signed < 0
                    ? "+"
                    : "±"

        return prefix +
            compactGhostDuration(
                abs(signed)
            )
    }

    private func ghostOverallDeltaDetail(
        _ result: GhostRaceResult
    ) -> String {
        guard let signed =
                result.signedTimeSeconds,
              result.completedRoute
        else {
            return ATHLTHLocalization
                .choose(
                    english:
                        "route comparison incomplete",
                    norwegian:
                        "rutesammenligning ufullstendig"
                )
        }

        if abs(signed) < 1 {
            return ATHLTHLocalization
                .choose(
                    english:
                        "same finish time",
                    norwegian:
                        "samme sluttid"
                )
        }

        return ATHLTHLocalization
            .format(
                english:
                    signed > 0
                        ? "%@ ahead"
                        : "%@ behind",
                norwegian:
                    signed > 0
                        ? "%@ foran"
                        : "%@ bak",
                compactGhostDuration(
                    abs(signed)
                )
            )
    }

    private func ghostResultTint(
        _ result: GhostRaceResult
    ) -> Color {
        guard let signed =
                result.signedTimeSeconds,
              result.completedRoute
        else {
            return .secondary
        }

        return signed >= 0
            ? .green
            : .orange
    }

    private func ghostSplitDeltaText(
        _ signedSeconds:
            TimeInterval
    ) -> String {
        if abs(signedSeconds) < 0.5 {
            return "±0s"
        }

        let prefix =
            signedSeconds >= 0
                ? "−"
                : "+"

        return prefix +
            compactGhostDuration(
                abs(signedSeconds)
            )
    }

    private func compactGhostDuration(
        _ seconds: TimeInterval
    ) -> String {
        let total =
            max(
                Int(
                    seconds
                        .rounded()
                ),
                0
            )

        if total < 60 {
            return "\(total)s"
        }

        return String(
            format:
                "%d:%02d",
            total / 60,
            total % 60
        )
    }

    private func compactGhostDistance(
        _ meters: Double
    ) -> String {
        if meters >= 1_000 {
            return String(
                format:
                    "%.2f km",
                meters / 1_000
            )
        }

        return "\(Int(meters.rounded())) m"
    }

    private func splitPaceText(
        _ seconds:
            TimeInterval
    ) -> String {
        let total =
            max(
                Int(
                    seconds
                        .rounded()
                ),
                0
            )

        return String(
            format:
                "%d:%02d",
            total / 60,
            total % 60
        )
    }

    private var reflectionCard: some View {
        VStack(
            alignment: .leading,
            spacing: 18
        ) {
            HStack(
                alignment: .top,
                spacing: 14
            ) {
                VStack(
                    alignment: .leading,
                    spacing: 4
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "HOW DID IT FEEL?",
                            norwegian: "HVORDAN FØLTES ØKTEN?"
                        )
                    )
                        .font(.caption2.weight(.bold))
                        .tracking(1.7)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )

                    Text(
                        Self.effortLabel(
                            Int(effort)
                        )
                    )
                    .font(.title3.weight(.bold))
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                }

                Spacer()

                HStack(
                    alignment: .firstTextBaseline,
                    spacing: 2
                ) {
                    Text("\(Int(effort))")
                        .font(
                            .system(
                                size: 36,
                                weight: .bold,
                                design: .rounded
                            )
                        )
                        .monospacedDigit()
                        .foregroundStyle(
                            completionAccent
                        )

                    Text("/10")
                        .font(.subheadline)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                }
            }

            Slider(
                value: $effort,
                in: 1...10,
                step: 1
            )
            .tint(completionAccent)

            HStack {
                Text(ATHLTHLocalization.choose(english: "Easy", norwegian: "Lett"))
                Spacer()
                Text(ATHLTHLocalization.choose(english: "Max", norwegian: "Maks"))
            }
            .font(.caption2)
            .foregroundStyle(
                ATHLTHTheme.mutedText
            )
            .padding(.top, -8)

            if isAdvancedReview {
                Divider()
                    .opacity(0.65)

                VStack(
                    alignment: .leading,
                    spacing: 9
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Quick note",
                            norwegian: "Kort notat"
                        )
                    )
                    .font(
                        .subheadline.weight(
                            .semibold
                        )
                    )

                    TextField(
                        ATHLTHLocalization.choose(
                            english:
                                "What stood out about this workout?",
                            norwegian:
                                "Hva skilte seg ut med denne økten?"
                        ),
                        text: $descriptionText,
                        axis: .vertical
                    )
                    .lineLimit(2...5)
                    .padding(13)
                    .background(
                        Color.black.opacity(
                            0.035
                        ),
                        in:
                            RoundedRectangle(
                                cornerRadius: 15,
                                style:
                                    .continuous
                            )
                    )
                }
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [
                    ATHLTHPlanDesign.selectedSurface,
                    ATHLTHPlanDesign.surface
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                completionAccent.opacity(0.10),
                lineWidth: 0.8
            )
        }
    }

    private var workoutPhotoCard: some View {
        VStack(
            alignment: .leading,
            spacing: 14
        ) {
            HStack(
                alignment: .top,
                spacing: 12
            ) {
                VStack(
                    alignment: .leading,
                    spacing: 4
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "PHOTOS FROM THIS WORKOUT",
                            norwegian:
                                "BILDER FRA ØKTEN"
                        )
                    )
                    .font(
                        .caption2.weight(.bold)
                    )
                    .tracking(1.65)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Add moments you want to keep on your profile.",
                            norwegian:
                                "Legg til øyeblikk du vil beholde på profilen."
                        )
                    )
                    .font(
                        .subheadline.weight(
                            .semibold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                }

                Spacer()

                PhotosPicker(
                    selection:
                        $selectedPhotoItems,
                    maxSelectionCount: 6,
                    matching: .images
                ) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Add",
                            norwegian: "Legg til"
                        ),
                        systemImage:
                            "photo.badge.plus"
                    )
                    .font(
                        .caption.weight(
                            .bold
                        )
                    )
                    .foregroundStyle(
                        completionAccent
                    )
                    .padding(
                        .horizontal,
                        11
                    )
                    .frame(height: 34)
                    .background(
                        completionAccent
                            .opacity(0.09),
                        in: Capsule()
                    )
                }
            }

            if !selectedPhotoPreviews.isEmpty ||
                !existingWorkoutMedia.isEmpty {
                ScrollView(
                    .horizontal,
                    showsIndicators: false
                ) {
                    HStack(spacing: 9) {
                        ForEach(
                            Array(
                                selectedPhotoPreviews
                                    .enumerated()
                            ),
                            id: \.offset
                        ) { _, data in
                            if let image =
                                UIImage(data: data) {
                                Image(
                                    uiImage: image
                                )
                                .resizable()
                                .scaledToFill()
                                .frame(
                                    width: 92,
                                    height: 92
                                )
                                .clipShape(
                                    RoundedRectangle(
                                        cornerRadius: 16,
                                        style:
                                            .continuous
                                    )
                                )
                            }
                        }

                        ForEach(
                            existingWorkoutMedia
                        ) { media in
                            ATHLTHStorageImage(
                                url:
                                    URL(
                                        string:
                                            media.imageURL
                                    )
                            ) { phase in
                                switch phase {
                                case .success(
                                    let image
                                ):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                default:
                                    ZStack {
                                        Color.black
                                            .opacity(
                                                0.04
                                            )
                                        Image(
                                            systemName:
                                                "photo"
                                        )
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .mutedText
                                        )
                                    }
                                }
                            }
                            .frame(
                                width: 92,
                                height: 92
                            )
                            .clipShape(
                                RoundedRectangle(
                                    cornerRadius: 16,
                                    style:
                                        .continuous
                                )
                            )
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image(
                        systemName:
                            "photo.on.rectangle.angled"
                    )
                    .font(
                        .system(
                            size: 18,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        completionAccent
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Up to 6 photos. They will appear in Photos & highlights on your profile.",
                            norwegian:
                                "Opptil 6 bilder. De vises under Bilder og høydepunkter på profilen."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                }
                .padding(12)
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
                .background(
                    Color.black.opacity(
                        0.025
                    ),
                    in: RoundedRectangle(
                        cornerRadius: 15,
                        style: .continuous
                    )
                )
            }

            if let mediaErrorMessage {
                Label(
                    mediaErrorMessage,
                    systemImage:
                        "exclamationmark.circle"
                )
                .font(.caption)
                .foregroundStyle(.red)
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [
                    completionAccent
                        .opacity(0.055),
                    Color.white.opacity(0.95)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                completionAccent.opacity(
                    0.10
                ),
                lineWidth: 0.8
            )
        }
    }

    private var existingWorkoutMedia:
        [WorkoutMediaRecord] {
        social.workoutMedia.filter {
            $0.workoutID == workout.id
        }
    }

    private var compactTrainTogetherButton:
        some View {
        Button {
            showingTrainingPartners = true
        } label: {
            HStack(spacing: 11) {
                Image(
                    systemName:
                        "person.2.fill"
                )
                .font(
                    .system(
                        size: 15,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    completionAccent
                )
                .frame(
                    width: 34,
                    height: 34
                )
                .background(
                    completionAccent
                        .opacity(0.09),
                    in: Circle()
                )

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Train Together",
                            norwegian:
                                "Tren sammen"
                        )
                    )
                    .font(
                        .subheadline.weight(
                            .semibold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )

                    Text(
                        selectedFriendIDs
                            .isEmpty
                            ? ATHLTHLocalization
                                .choose(
                                    english:
                                        "Add training partners",
                                    norwegian:
                                        "Legg til treningspartnere"
                                )
                            : ATHLTHLocalization
                                .format(
                                    english:
                                        "%d selected",
                                    norwegian:
                                        "%d valgt",
                                    selectedFriendIDs
                                        .count
                                )
                    )
                    .font(.caption2)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }

                Spacer()

                if !selectedFriendIDs
                    .isEmpty {
                    Text(
                        "\(selectedFriendIDs.count)"
                    )
                    .font(
                        .caption.weight(
                            .bold
                        )
                    )
                    .foregroundStyle(
                        completionAccent
                    )
                    .padding(
                        .horizontal,
                        9
                    )
                    .frame(height: 26)
                    .background(
                        completionAccent
                            .opacity(0.09),
                        in: Capsule()
                    )
                }

                Image(
                    systemName:
                        "chevron.right"
                )
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
            }
            .padding(
                .horizontal,
                14
            )
            .frame(height: 58)
            .background(
                Color.white.opacity(
                    0.90
                ),
                in: RoundedRectangle(
                    cornerRadius: 20,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 20,
                    style: .continuous
                )
                .stroke(
                    Color.black.opacity(
                        0.045
                    ),
                    lineWidth: 0.8
                )
            }
        }
        .buttonStyle(.plain)
    }

    /// A post-level audience does not override the separate server-enforced
    /// Recent Activity audience. Explain the effective audience before saving.
    private var blockedActivityVisibilityNotice: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 10) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Friends cannot see this shared workout yet",
                        norwegian: "Venner kan ikke se denne delte økten ennå"
                    ),
                    systemImage: "eye.slash"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)

                Text(ATHLTHLocalization.choose(
                    english: "Recent Activity is turned off in Social Privacy. The workout may say Friends or Public, but the profile setting still hides it.",
                    norwegian: "Siste aktivitet er slått av under Sosialt personvern. Økten kan stå som Venner eller Offentlig, men profilinnstillingen skjuler den fortsatt."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                Button {
                    showingFeedPrivacyConfirmation = true
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Allow shared activity for friends",
                            norwegian: "Tillat delte aktiviteter for venner"
                        ),
                        systemImage: "person.2"
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHPlanDesign.accentInk)
                if let feedPrivacyError {
                    Text(feedPrivacyError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .accessibilityIdentifier("athlth-shared-activity-privacy-warning")
    }

    @MainActor
    private func enableSharedActivityForFriends() async {
        guard var updated = social.privacy else {
            feedPrivacyError = ATHLTHLocalization.choose(
                english: "Privacy settings are unavailable. Try again.",
                norwegian: "Personverninnstillinger er ikke tilgjengelige. Prøv igjen."
            )
            return
        }
        guard updated.profileVisibility != "private" else {
            feedPrivacyError = ATHLTHLocalization.choose(
                english: "Your entire profile is private. Change profile visibility in Social Privacy first.",
                norwegian: "Hele profilen er privat. Endre profilsynlighet under Sosialt personvern først."
            )
            return
        }
        updated.shareRecentActivity = true
        updated.recentActivityVisibility = "friends"
        switch await social.updatePrivacy(updated) {
        case .success:
            feedPrivacyError = nil
        case .failure:
            feedPrivacyError = ATHLTHLocalization.choose(
                english: "Could not update sharing. Check your connection.",
                norwegian: "Kunne ikke endre deling. Sjekk tilkoblingen."
            )
        }
    }

    private var visibilityCard: some View {
        ATHLTHUnifiedCard {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                HStack {
                    Label(
                        "Visibility",
                        systemImage: "eye.fill"
                    )
                    .font(.headline)

                    Spacer()

                    Text(
                        visibility.title
                    )
                    .font(
                        .caption.weight(
                            .semibold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }

                Picker(
                    "Visibility",
                    selection: $visibility
                ) {
                    ForEach(
                        ProfileVisibility.allCases
                    ) { option in
                        Text(option.title)
                            .tag(option)
                    }
                }
                .pickerStyle(.segmented)

                visibilityExplanation
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if settings
                    .autoPublishCompletedWorkouts {
                    Label(
                        alreadyPublished
                            ? "Shared with friends. Set Private and save to hide it."
                            : "Automatic sharing requires a finished workout and your consent.",
                        systemImage: "bolt.fill"
                    )
                    .font(
                        .caption.weight(
                            .semibold
                        )
                    )
                    .foregroundStyle(
                        completionAccent
                    )
                }
            }
        }
    }

    private var saveBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(ATHLTHTheme.divider.opacity(0.55))
                .frame(height: 0.7)

            HStack(spacing: 12) {
                Menu {
                    ForEach(ProfileVisibility.allCases) { option in
                        Button {
                            visibility = option
                        } label: {
                            Label(
                                option.title,
                                systemImage: visibility == option
                                    ? "checkmark.circle.fill" : "eye"
                            )
                        }
                    }
                } label: {
                    HStack(alignment: .bottom, spacing: 7) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "Workout review", norwegian: "Øktoppsummering"
                            ))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            Text(visibility == .privateOnly
                                 ? ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
                                 : visibility.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(ATHLTHTheme.primaryText)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .padding(.bottom, 3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Change who can see this workout",
                    norwegian: "Endre hvem som kan se denne økten"
                ))

                Spacer(minLength: 2)

                Button {
                    Task { await save() }
                } label: {
                    HStack(spacing: 10) {
                        if saving {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: visibility == .privateOnly
                                ? "checkmark" : "square.and.arrow.up")
                                .font(.system(size: 19, weight: .semibold))
                        }
                        Text(saveButtonTitle)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(minWidth: 160, minHeight: 54)
                    .background(
                        LinearGradient(
                            colors: [
                                ATHLTHPlanDesign.accentInk,
                                ATHLTHPlanDesign.ink
                            ],
                            startPoint: .leading, endPoint: .trailing
                        ),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(saving)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
        .background(.regularMaterial)
    }

    private func sectionLabel(
        _ title: String,
        subtitle: String
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 3
        ) {
            Text(title)
                .font(.caption2.weight(.bold))
                .tracking(1.7)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .padding(.horizontal, 2)
        .padding(.top, 4)
    }

    // The same accessible bronze accent across all workouts as Training Plan.
    private var completionAccent: Color {
        ATHLTHPlanDesign.accentInk
    }

    private var strengthVolumeText: String? {
        guard let volume =
                workout
                    .strengthTotalVolumeKilograms,
              volume > 0
        else {
            return nil
        }

        if volume >= 1_000 {
            return String(
                format: "%.1f t",
                volume / 1_000
            )
        }

        return String(
            format: "%.0f kg",
            volume
        )
    }

    private var saveButtonTitle: String {
        if visibility == .privateOnly {
            return ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")
        }

        if alreadyPublished || wasAutoPublished {
            return ATHLTHLocalization.choose(english: "Update", norwegian: "Oppdater")
        }

        return ATHLTHLocalization.choose(
            english: "Save & Share",
            norwegian: "Lagre og del"
        )
    }

    private func averagePaceText(
        duration: TimeInterval,
        distanceMeters: Double
    ) -> String {
        guard distanceMeters > 0 else {
            return "—"
        }

        let secondsPerKilometer =
            duration /
            (distanceMeters / 1_000)

        guard secondsPerKilometer.isFinite,
              secondsPerKilometer > 0
        else {
            return "—"
        }

        let total =
            max(
                Int(
                    secondsPerKilometer
                        .rounded()
                ),
                0
            )

        return String(
            format: "%d:%02d/km",
            total / 60,
            total % 60
        )
    }

    private func muscleGroupsText(
        limit: Int
    ) -> String? {
        guard let groups = workout.strengthMuscleGroups,
              !groups.isEmpty
        else {
            return nil
        }

        let cleanGroups = groups.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .capitalized
        }
        .filter { !$0.isEmpty }

        guard !cleanGroups.isEmpty else {
            return nil
        }

        let shown = Array(cleanGroups.prefix(max(limit, 1)))
        let remaining = cleanGroups.count - shown.count
        let base = shown.joined(separator: " · ")

        return remaining > 0
            ? "\(base) +\(remaining)"
            : base
    }

    @ViewBuilder
    private var visibilityExplanation: some View {
        switch visibility {
        case .privateOnly:
            Text("Only you can see this workout in ATHLTH.")
        case .friends:
            Text("Friends allowed by your social privacy settings can see it.")
        case .publicProfile:
            Text("Visible on your ATHLTH profile to people allowed to view public activity.")
        }
    }

    @MainActor
    private func loadReplayContext() async {
        replayContext = await health.athlthReplayContext(
            for: workout,
            maximumHeartRateBPM:
                session.onboardingProfile?.maximumHeartRateBPM
        )
    }

    @MainActor
    private func loadCompletionHealthDistanceSplits() async {
        completionHealthDistanceSplits = []
        guard (workout.activity == .running || workout.activity == .walking),
              workout.isIndoor != true else { return }
        let splits = await health.runningDistanceKilometerSplits(for: workout.id)
        guard !Task.isCancelled else { return }
        completionHealthDistanceSplits = splits
    }

    @MainActor
    private func loadCompletionPulse() async {
        guard workout.activity == .running || workout.activity == .walking || workout.isSports
        else {
            completionMeasuredPulse = []
            return
        }
        completionMeasuredPulse = await health.runningHeartRateTimeline(
            for: workout.id
        )
        if workout.isSports {
            let maximum = ATHLTHHeartRateZones.resolvedMaximumBPM(
                configured: session.onboardingProfile?.maximumHeartRateBPM,
                dateOfBirth: session.onboardingProfile?.dateOfBirth
            )
            let seconds = ATHLTHRunningHeartRateAnalysis.zoneDurations(
                completionMeasuredPulse, maximumBPM: maximum
            ).map(\.seconds)
            sportsZoneSeconds = seconds.reduce(0, +) > 0 ? seconds : []
        }
    }

    private func waitingTimeText(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    @MainActor
    private func loadCompletionRoute() async {
        guard workout.activity == .running ||
                workout.activity == .walking
        else {
            completionRoute = []
            completionWaitingSeconds = nil
            return
        }

        let detail = await health.workoutDetail(for: workout.id)
        completionRoute = detail.route
            .filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 }
            .sorted { $0.timestamp < $1.timestamp }

        completionWaitingSeconds = workout.isIndoor == true
            ? nil
            : ATHLTHStationaryTimeEstimator.waitingSeconds(
                from: completionRoute,
                workoutDuration: workout.duration
            )
    }

    private func loadExistingReview() async {
        if workout.isSports {
            selectedSportCategory = ATHLTHSportCategory.load(userID: session.profile.userID)[workout.id.uuidString] ?? workout.sportCategory
        }
        if reviewName == nil { reviewName = ATHLTHCompletedWorkoutNames.name(for: workout.id, userID: session.profile.userID) }
        visibility = initialVisibilityOverride ?? (
            settings.workoutSharingChoiceCompleted
                ? (settings.defaultActivityVisibility == .privateOnly ? .privateOnly : .friends)
                : .privateOnly
        )
        selectedFriendIDs =
            social.workoutAssociatedFriendIDs(
                for: workout.id
            )

        if gear.items.isEmpty {
            await gear.refresh()
        }
        selectedGearIDs = gear.gearIDs(
            for: workout.id
        )
        if pets.pets.isEmpty { await pets.refresh() }
        selectedPetIDs = pets.petIDs(for: workout.id)

        if let activity = await social.workoutActivity(for: workout.id) {
            alreadyPublished = true
            if workout.isSports, let raw = activity.metadata?["sport_category"], let category = ATHLTHSportCategory(rawValue: raw) {
                selectedSportCategory = selectedSportCategory ?? category
            }
            if reviewName == nil, let stored = activity.metadata?["custom_workout_title"],
               let clean = ATHLTHCompletedWorkoutNames.clean(stored) {
                reviewName = clean
                ATHLTHCompletedWorkoutNames.save(clean, for: workout.id, userID: session.profile.userID)
            }

            if let existingVisibility = ProfileVisibility(rawValue: activity.visibility) {
                visibility = existingVisibility
            }

            if let caption = activity.metadata?["caption"] {
                descriptionText = caption
            }

            if let rawEffort = activity.metadata?["effort"],
               let existingEffort = Double(rawEffort) {
                effort = min(max(existingEffort, 1), 10)
            }
        }
    }

    @MainActor
    private func automaticallyShareNewWorkoutIfConsented() async {
        guard requiresDecision,
              !alreadyPublished,
              visibility != .privateOnly,
              FriendFeedSharingPreference.isEnabled(userID: session.profile.userID),
              social.privacy?.userID == session.profile.userID,
              social.privacy?.shareRecentActivity == true,
              social.privacy?.recentActivityVisibility == "friends"
        else { return }

        // Safe across re-opening a completion screen and across devices.
        if await social.isWorkoutPublished(workout.id) {
            alreadyPublished = true
            return
        }

        let posted = await social.publishWorkout(
            workout,
            visibility: .friends,
            includeHealthData: false
        )
        if posted {
            alreadyPublished = true
            visibility = .friends
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }

        let gearSaved = await gear.saveGearUsage(
            for: workout,
            gearIDs: selectedGearIDs
        )

        if gearSaved {
            notifications.syncGearUsageAlerts(
                from: gear
            )
        }
        let petsSaved = await pets.savePetUsage(
            for: workout, petIDs: selectedPetIDs)

        let categorized = selectedSportCategory.map { workout.categorizedSport($0) } ?? workout
        var reviewWorkout = reviewName.map { categorized.renamed($0) } ?? categorized
        if reviewName == nil { reviewWorkout.title = completionWorkoutTitle }
        let reviewSaved = await social.saveWorkoutReview(
            reviewWorkout,
            visibility: visibility,
            description: descriptionText,
            effort: Int(effort),
            friendIDs: selectedFriendIDs,
            creatorName: session.profile.displayName,
            creatorUsername: session.profile.username,
            includeHealthData: false,
            pulseSamples: completionMeasuredPulse,
            maximumHeartRateBPM: session.onboardingProfile?.maximumHeartRateBPM.map(Double.init)
        )

        let mediaSaved =
            await uploadSelectedPhotos()

        if gearSaved &&
            petsSaved &&
            reviewSaved &&
            mediaSaved {
            if let reviewName { ATHLTHCompletedWorkoutNames.save(reviewName, for: workout.id, userID: session.profile.userID) }
            if workout.isSports, let selectedSportCategory {
                ATHLTHSportCategory.save(selectedSportCategory, workoutID: workout.id, userID: session.profile.userID)
            }
            dismiss()
        }
    }

    private func loadSelectedPhotos(
        _ items: [PhotosPickerItem]
    ) async {
        var loaded: [Data] = []

        for item in items.prefix(6) {
            guard let data =
                    try? await item
                        .loadTransferable(
                            type: Data.self
                        ),
                  let prepared =
                    preparedWorkoutPhotoData(
                        from: data
                    )
            else {
                continue
            }

            loaded.append(prepared)
        }

        await MainActor.run {
            selectedPhotoPreviews =
                loaded
            mediaErrorMessage = nil
        }
    }

    @MainActor
    private func uploadSelectedPhotos()
        async -> Bool
    {
        guard !selectedPhotoPreviews
            .isEmpty
        else {
            return true
        }

        mediaErrorMessage = nil

        for jpeg in
            selectedPhotoPreviews {
            let uploaded =
                await social
                    .uploadWorkoutMedia(
                        workoutID:
                            workout.id,
                        jpegData: jpeg,
                        caption:
                            descriptionText
                    )

            if !uploaded {
                mediaErrorMessage =
                    ATHLTHLocalization.choose(
                        english:
                            "A photo could not be uploaded. Try again.",
                        norwegian:
                            "Et bilde kunne ikke lastes opp. Prøv igjen."
                    )
                return false
            }
        }

        selectedPhotoItems = []
        selectedPhotoPreviews = []
        return true
    }

    private func preparedWorkoutPhotoData(
        from data: Data
    ) -> Data? {
        guard let image =
                UIImage(data: data)
        else {
            return nil
        }

        let maximumDimension:
            CGFloat = 2_048
        let sourceSize = image.size
        let sourceMaximum =
            max(
                sourceSize.width,
                sourceSize.height
            )

        guard sourceMaximum > 0 else {
            return nil
        }

        if sourceMaximum <=
            maximumDimension {
            return image.jpegData(
                compressionQuality: 0.82
            )
        }

        let scale =
            maximumDimension /
            sourceMaximum
        let targetSize =
            CGSize(
                width:
                    max(
                        1,
                        sourceSize.width *
                        scale
                    ),
                height:
                    max(
                        1,
                        sourceSize.height *
                        scale
                    )
            )

        let renderer =
            UIGraphicsImageRenderer(
                size: targetSize
            )
        let resized =
            renderer.image { _ in
                image.draw(
                    in: CGRect(
                        origin: .zero,
                        size: targetSize
                    )
                )
            }

        return resized.jpegData(
            compressionQuality: 0.82
        )
    }

    static func effortLabel(_ effort: Int) -> String {
        switch effort {
        case ...2: return ATHLTHLocalization.choose(english: "Very easy", norwegian: "Svært lett")
        case 3...4: return ATHLTHLocalization.choose(english: "Easy", norwegian: "Lett")
        case 5...6: return ATHLTHLocalization.choose(english: "Moderate", norwegian: "Moderat")
        case 7...8: return ATHLTHLocalization.choose(english: "Hard", norwegian: "Hard")
        case 9: return ATHLTHLocalization.choose(english: "Very hard", norwegian: "Svært hard")
        default: return ATHLTHLocalization.choose(english: "Maximum", norwegian: "Maksimal")
        }
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded()), 0)
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let remainder = total % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }

        return String(format: "%d:%02d", minutes, remainder)
    }
}


/// Conservative stationary-time estimate from continuous recorded GPS fixes.
/// It never infers waiting during unrecorded GPS gaps or indoor treadmill use.
enum ATHLTHStationaryTimeEstimator {
    static func waitingSeconds(
        from samples: [CLLocation],
        workoutDuration: TimeInterval
    ) -> TimeInterval? {
        guard workoutDuration.isFinite, workoutDuration > 0 else { return nil }

        let good = samples
            .filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 20 }
            .sorted { $0.timestamp < $1.timestamp }
        guard good.count >= 4 else { return nil }

        var observedSeconds: TimeInterval = 0
        var waitingSeconds: TimeInterval = 0
        var candidateSeconds: TimeInterval = 0
        var candidatePairs = 0
        func finishCandidate() {
            if candidateSeconds >= 10, candidatePairs >= 2 {
                waitingSeconds += candidateSeconds
            }
            candidateSeconds = 0
            candidatePairs = 0
        }

        for index in 1..<good.count {
            let previous = good[index - 1]
            let next = good[index]
            let delta = next.timestamp.timeIntervalSince(previous.timestamp)
            // Never treat a gap in HealthKit location samples as a pause.
            guard delta >= 1, delta <= 20 else {
                finishCandidate()
                continue
            }
            observedSeconds += delta

            let displacement = previous.distance(from: next)
            let inferredSpeed = displacement / delta
            let limitedDrift = displacement <= max(
                3.5, min(max(previous.horizontalAccuracy,
                             next.horizontalAccuracy) * 0.65, 9)
            )
            // Speed < 0 signals that a GPS speed fix is unavailable.
            let speedAllowsStop = next.speed < 0 || next.speed <= 0.55
            if limitedDrift && inferredSpeed <= 0.55 && speedAllowsStop {
                candidateSeconds += delta
                candidatePairs += 1
            } else {
                finishCandidate()
            }
        }
        finishCandidate()

        // Sparse tracks are not evidence of zero waiting time.
        // Require a meaningful portion of the workout to be represented.
        // A tiny route fragment must never report zero waiting for a long run.
        guard observedSeconds >= max(30, workoutDuration * 0.45) else { return nil }
        return min(waitingSeconds, workoutDuration)
    }
}

private struct ATHLTHSoloGhostHistoryCard: View {
    let result: ATHLTHSoloGhostComparison.Result
    private var title: String {
        switch result.outcome {
        case .ahead: return ATHLTHLocalization.choose(english: "You beat the ghost", norwegian: "Du slo ghosten")
        case .behind: return ATHLTHLocalization.choose(english: "The ghost won", norwegian: "Ghosten vant")
        case .tied: return ATHLTHLocalization.choose(english: "Tie", norwegian: "Uavgjort")
        case .incomplete: return ATHLTHLocalization.choose(english: "Goal not completed", norwegian: "Målet ble ikke fullført")
        }
    }
    var body: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("Ghost Race", systemImage: "flag.checkered")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(title).font(.system(.title2, design: .serif).weight(.semibold))
                Text(String(format: "%.0f", abs(result.timeGapSeconds)) + " " +
                    ATHLTHLocalization.choose(
                        english: result.timeGapSeconds >= 0 ? "sec ahead" : "sec behind",
                        norwegian: result.timeGapSeconds >= 0 ? "sek foran" : "sek bak"))
                    .font(.headline.monospacedDigit())
                if let stats = result.sampledStats {
                    Divider()
                    LabeledContent("Største målte ledelse", value: String(format: "%.0f m", stats.largestLeadMeters))
                    LabeledContent("Største målte etterslep", value: String(format: "%.0f m", stats.largestDeficitMeters))
                    LabeledContent("Observerte lederskifter", value: "\(stats.observedLeadChanges)")
                    Text("Basert på registrerte minuttpunkter. Korte endringer mellom målingene kan mangle.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
