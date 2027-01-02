import AVKit
import SwiftUI
import Translation
import UIKit

enum ATHLTHLiveStrengthGalleryPage: Equatable {
    case artwork(URL)
    case placeholder
    case muscles

    static func pages(urls: [URL], hasMuscles: Bool) -> [Self] {
        var pages: [Self] = urls.map { .artwork($0) }
        if pages.isEmpty { pages = [.placeholder] }
        // Preserve every real exercise photo. The muscle atlas follows the
        // start and peak frames (or the sole available photo).
        if hasMuscles { pages.insert(.muscles, at: min(2, pages.count)) }
        return pages
    }
}

struct ActiveStrengthWorkoutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var appSession: AppSessionStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var workoutMirroring: WorkoutMirroringStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var runningWorkoutLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var social: SocialStore
    @ObservedObject private var norwegianTranslations = NorwegianExerciseAutoTranslation.shared
    @State private var instructionTranslationConfig: TranslationSession.Configuration?
    @State private var instructionLanguageStatus: LanguageAvailability.Status = .unsupported

    @StateObject private var socialCompanion =
        SocialWorkoutCompanionStore()
    @State private var partnerSteps: [TrainTogetherPartnerSteps]?
    @State private var releasedPartnerHolds: Set<UUID> = []
    @State private var showingFinishConfirmation = false
    @State private var localFinishInProgress = false
    private var finishInProgress: Bool {
        get {
            localFinishInProgress ||
                (strength.activeWorkout.map { workoutMirroring.backgroundFinishWorkoutID == $0.id } ?? false)
        }
        nonmutating set { localFinishInProgress = newValue }
    }
    @State private var presentedCompletedWorkoutID: UUID?
    @State private var finishRequestedAt: Date?
    @State private var confirmingTemplateUpdate = false
    @State private var templateUpdated = false

    private var presentedCompletedWorkout: StrengthWorkoutLog? {
        guard appSession.signedIn, strength.isLoaded(for: appSession.profile.userID),
              let id = presentedCompletedWorkoutID else { return nil }
        return strength.workoutHistory.first { $0.id == id && $0.isFinished }
    }
    @State private var watchFinishError: String?
    @State private var showingExerciseLibrary = false
    @State private var showingAppendWorkout = false

    @State private var showingAIExercisePlanner = false
    @State private var showingQuickAISuggestion = false
    @State private var pendingExercise: ExerciseLibraryEntry?
    @State private var editingSetResult:
        StrengthSetResultEditTarget?
    @State private var plateCalculator: StrengthPlateCalculatorTarget?
    @State private var availablePlates = StrengthPlateLoading.standardPlates
    @State private var editingBarMass: StrengthBarMassEditTarget?
    @State private var coachQuestionTask: Task<Void, Never>?
    @State private var coachQuestionMoment: String?
    @State private var askedCoachQuestions: Set<String> = []
    @State private var setDoneTask: Task<Void, Never>?
    @StateObject private var strengthCoach =
        StrengthAudioCoachSpeaker()
    @State private var restCueTask:
        Task<Void, Never>?
    @State private var lastPreRestCountdownSetID: UUID?
    @State private var lastSideChangeKey: String?
    @State private var lastPreRestCountdownNumber: Int?
    @State private var lastPreRestScopedCountdown: ATHLTHCoachBoundaryCountdownRule?
    @State private var lastStrengthGroupCountdownKey: String?
    @State private var lastTimedSetFollowupID: UUID?
    @State private var lastGroupFollowupIdentity: String?
    @State private var statusCoachTask:
        Task<Void, Never>?
    @State private var focusedExerciseMediaIndex = 0
    @State private var showingExerciseInstructions = false
    // UI preference only, scoped to the original workout. Never pauses,
    // ends or changes the current set when the card is hidden.
    @State private var hiddenStrengthDockWorkoutID: UUID?
    @State private var showingLiveExerciseHistory = false
    @State private var liveExerciseHistory: ATHLTHExerciseProgress.Summary?
    @State private var liveHistoryExerciseID: UUID?
    @State private var liveHistoryExerciseName: String = ""
    @State private var liveHistoryReferenceID: UUID?
    @State private var showingWorkoutReview = false
    private var activeSummaryWorkoutID: UUID? {
        get { strength.activeSummaryWorkoutID }
        nonmutating set { strength.setActiveSummaryWorkoutID(newValue) }
    }
    @State private var showingExerciseQueue = false
    @State private var isolatedSetID: UUID?
    @State private var showingSpotifyControls = false
    @State private var showingLiveAddActions = false
    @State private var expandedLiveTrainingForms = false
    @State private var liveTrainingFormRequest: LiveStrengthTrainingFormRequest?
    @State private var showingStrengthAudioCoachSettings = false
    @State private var showingVoiceCoach = false

    var body: some View {
        workoutAppearanceContent()
    }

    // Build each branch independently. The release crash occurred while
    // instantiating the nested SwiftUI types for this conditional and its
    // long presentation chain on the main thread.
    @inline(never)
    private func workoutScreenContent() -> AnyView {
        if let workout = presentedCompletedWorkout {
            return completedStrengthContent(workout)
        }
        guard let workout = strength.activeWorkout else {
            return noActiveStrengthContent()
        }
        if finishInProgress && workout.captureDevice == .appleWatch {
            return pendingWatchStrengthContent(workout)
        }
        if activeSummaryWorkoutID == workout.id && workout.captureDevice == .iPhone {
            return phoneStrengthSummaryContent(workout)
        }
        if strength.isManuallyPaused {
            return pausedStrengthContent(workout)
        }
        if workout.exercises.isEmpty {
            return emptyStrengthContent(workout)
        }
        if let exercise = strength.currentExercise {
            return focusedStrengthScreen(workout, exercise: exercise)
        }
        return readyStrengthContent()
    }

    @inline(never)
    private func completedStrengthContent(_ workout: StrengthWorkoutLog) -> AnyView {
        AnyView(strengthResultCard(workout, awaitingWatch: false))
    }

    @inline(never)
    private func pendingWatchStrengthContent(_ workout: StrengthWorkoutLog) -> AnyView {
        AnyView(awaitingWatchFinishPreview(workout))
    }

    @inline(never)
    private func phoneStrengthSummaryContent(_ workout: StrengthWorkoutLog) -> AnyView {
        AnyView(phoneActiveStrengthSummary(workout))
    }

    @inline(never)
    private func pausedStrengthContent(_ workout: StrengthWorkoutLog) -> AnyView {
        AnyView(
            ScrollView {
                ATHLTHUnifiedCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(ATHLTHLocalization.choose(english: "Workout paused", norwegian: "Økten er pauset"),
                              systemImage: "pause.fill")
                            .font(.headline)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                        Text(ATHLTHWorkoutSummaryEngine.durationText(strength.elapsedSessionSeconds(for: workout)))
                            .font(.system(size: 44, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(ATHLTHLocalization.choose(english: "Workout time is stopped", norwegian: "Total økttid er stoppet"))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
        )
    }

    @inline(never)
    private func emptyStrengthContent(_ workout: StrengthWorkoutLog) -> AnyView {
        AnyView(
            ScrollView {
                VStack(spacing: 18) {
                    TrainTogetherStatusStrip()
                    if !usesSimplePresentation(workout) {
                        addExerciseCard(workout)
                    } else {
                        simpleFreeStrengthCard(workout: workout)
                    }
                    recordingStatusCard(workout)
                }
                .padding()
            }
        )
    }

    @inline(never)
    private func focusedStrengthScreen(_ workout: StrengthWorkoutLog, exercise: StrengthExerciseLog) -> AnyView {
        AnyView(
            ScrollView {
                VStack(spacing: 12) {
                    TrainTogetherStatusStrip()
                    if let hold = partnerHold(workout) {
                        TrainTogetherPartnerWaitCard(names: hold.names) {
                            releasedPartnerHolds.insert(hold.id)
                            strength.advanceHeldForPartner = false
                        }
                    } else if let turn = partnerSetTurn(workout) {
                        TrainTogetherSetTurnCard(turn: turn)
                    }
                    focusedStrengthContent(workout: workout, exercise: exercise)
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .padding(
                    .horizontal,
                    16
                )
                .padding(.top, 12)
                .padding(
                    .bottom,
                    36
                )
            }
            .scrollIndicators(.hidden)
        )
    }

    @inline(never)
    private func readyStrengthContent() -> AnyView {
        AnyView(
            ContentUnavailableView(
                ATHLTHLocalization.choose(
                    english:
                        "Workout is ready",
                    norwegian:
                        "Økten er klar"
                ),
                systemImage:
                    "checkmark.circle",
                description: Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Finish the workout when you are done.",
                        norwegian:
                            "Avslutt økten når du er ferdig."
                    )
                )
            )
        )
    }

    @inline(never)
    private func noActiveStrengthContent() -> AnyView {
        AnyView(
            ContentUnavailableView(
                ATHLTHLocalization.choose(
                    english:
                        "No active strength workout",
                    norwegian:
                        "Ingen aktiv styrkeøkt"
                ),
                systemImage: "dumbbell",
                description: Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Start a strength session from Train.",
                        norwegian:
                            "Start en styrkeøkt fra Trening."
                    )
                )
            )
        )
    }

    // Keep presentation and lifecycle modifiers in bounded groups so
    // SwiftUI never has to resolve the whole workout as one generic type.
    // All bindings, callbacks and the NavigationStack keep their original scope.
    @inline(never)
    private func workoutPrimarySheets() -> AnyView {
        AnyView(
            workoutScreenContent()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingVoiceCoach.keepingPresentedWhenInactive(scenePhase)) {
                ATHLTHVoiceCoachView(source: .phoneStrength(strengthCoach))
                    .environmentObject(settings)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingStrengthAudioCoachSettings.keepingPresentedWhenInactive(scenePhase)) {
                if strength.activeWorkout?.captureDevice == .iPhone {
                    StrengthAudioCoachSettingsView(
                        configuration: Binding(
                            get: {
                                strength.activeWorkout?.advancedConfiguration?.audioCoach ??
                                    StrengthAudioCoachConfiguration()
                            },
                            set: { updated in
                                strength.updateActiveAudioCoachConfiguration(updated)
                                scheduleStatusCoach()
                            }
                        )
                    )
                }
            }
            .sheet(isPresented: $showingAppendWorkout.keepingPresentedWhenInactive(scenePhase)) {
                ActiveHybridWorkoutPicker(freeTreadmillStartsOnWatch: strength.activeWorkout?.captureDevice == .appleWatch, onAppendFreeTreadmill: strength.supportsFreeTreadmillPart ? {
                    strength.appendFreeTreadmillPart(startNow: $0)
                } : nil) { session, startNow in
                    strength.appendWorkoutDuringSession(
                        session,
                        startNow: startNow
                    )
                }
                .environmentObject(appSession)
                .environmentObject(runningWorkoutLibrary)
            }
            .sheet(item: $liveTrainingFormRequest.keepingPresentedItemWhenInactive(scenePhase)) { request in
                liveTrainingFormBuilder(request)
            }
            .sheet(isPresented: $showingLiveExerciseHistory.keepingPresentedWhenInactive(scenePhase)) {
                NavigationStack {
                    ScrollView {
                        if let liveExerciseHistory {
                            VStack(spacing: 14) {
                                Text(liveHistoryExerciseName)
                                    .font(.title2.weight(.semibold))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityIdentifier("athlth-live-history-exercise-name")
                                if let previous = liveExerciseHistory.sessions.first(where: { $0.id == liveHistoryReferenceID }) ??
                                    liveExerciseHistory.sessions.last,
                                   let exercise = strength.activeWorkout?.exercises.first(where: {
                                       $0.id == liveHistoryExerciseID
                                   }) {
                                    let completed = exercise.sets.filter(\.countsTowardTrainingLoad)
                                    let reps = completed.compactMap(\.resolvedCompletedReps).reduce(0, +)
                                    let weight = completed.compactMap(\.completedWeightKilograms)
                                        .filter { $0.isFinite && $0 > 0 }.max()
                                    VStack(alignment: .leading, spacing: 12) {
                                        Label(ATHLTHLocalization.choose(
                                            english: "Compare with your own result",
                                            norwegian: "Sammenlign med eget resultat"), systemImage: "flag.checkered")
                                            .font(.headline)
                                        Picker(ATHLTHLocalization.choose(english: "Reference", norwegian: "Referanse"),
                                               selection: Binding(
                                                get: { liveHistoryReferenceID ?? previous.id },
                                                set: { liveHistoryReferenceID = $0 })) {
                                            ForEach(liveExerciseHistory.sessions.reversed()) { record in
                                                Text(record.date.formatted(date: .abbreviated, time: .omitted) +
                                                     " · " + record.workoutTitle)
                                                    .tag(record.id)
                                            }
                                        }
                                        .pickerStyle(.menu)
                                        if let workout = strength.activeWorkout {
                                            Button {
                                                if strength.pinGhostReference(workoutID: workout.id,
                                                    exerciseID: exercise.id, historicalWorkoutID: previous.id) {
                                                    showingLiveExerciseHistory = false
                                                }
                                            } label: {
                                                Label(ATHLTHLocalization.choose(
                                                    english: "Pin as live Ghost", norwegian: "Fest som live Ghost"),
                                                    systemImage: "flag.checkered")
                                                    .frame(maxWidth: .infinity, minHeight: 44)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(ATHLTHPlanDesign.accentInk)
                                            .disabled(strength.currentExercise?.id != exercise.id)
                                        }
                                        HStack {
                                            Text(ATHLTHLocalization.choose(english: "Recorded sets", norwegian: "Registrerte sett"))
                                            Spacer()
                                            Text("\(completed.count) / \(previous.completedSets)").monospacedDigit()
                                        }
                                        HStack {
                                            Text(ATHLTHLocalization.choose(english: "Recorded reps", norwegian: "Registrerte reps"))
                                            Spacer()
                                            Text("\(reps) / \(previous.repetitions)").monospacedDigit()
                                        }
                                        if let previousWeight = previous.highestWeightKilograms {
                                            HStack {
                                                Text(ATHLTHLocalization.choose(english: "Top recorded weight", norwegian: "Høyeste registrerte vekt"))
                                                Spacer()
                                                Text((weight.map { String(format: "%.1f", $0) } ?? "–") + " / " +
                                                     String(format: "%.1f kg", previousWeight))
                                                    .monospacedDigit()
                                            }
                                        }
                                        Text(ATHLTHLocalization.choose(
                                            english: "Current / selected reference · actual sets only. No competition score.",
                                            norwegian: "Nå / valgt referanse · kun registrerte sett. Ingen konkurransepoeng."))
                                            .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    }
                                    .font(.subheadline)
                                    .padding(16)
                                    .athlthTrainPaper()
                                }
                                ATHLTHExerciseProgressView(progress: liveExerciseHistory)
                            }
                            .padding(16)
                        }
                    }
                    .navigationTitle(ATHLTHLocalization.choose(english: "Exercise history", norwegian: "Øvelseshistorikk"))
                    .navigationBarTitleDisplayMode(.inline)
                    .onChange(of: strength.currentExercise?.id) { _, currentID in
                        if currentID != liveHistoryExerciseID {
                            showingLiveExerciseHistory = false
                        }
                    }
                    .onChange(of: strength.currentExercise?.exercise) { oldSnapshot, newSnapshot in
                        if oldSnapshot != newSnapshot {
                            showingLiveExerciseHistory = false
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                                showingLiveExerciseHistory = false
                            }
                        }
                    }
                }
            }
        )
    }

    @inline(never)
    private func workoutLibrarySheets() -> AnyView {
        AnyView(
            workoutPrimarySheets()
            .sheet(isPresented: $showingExerciseQueue.keepingPresentedWhenInactive(scenePhase)) {
                StrengthActiveExerciseQueueView(onSingleSet: { isolatedSetID = $0 }, onContinuousTraining: { isolatedSetID = nil })
                    .environmentObject(strength)
            }
            .sheet(isPresented: $showingExerciseLibrary.keepingPresentedWhenInactive(scenePhase)) {
                NavigationStack {
                    ExerciseLibraryView(
                        selectionTitle:
                            ATHLTHLocalization.choose(
                                english: "Add to active workout",
                                norwegian: "Legg til i økten"
                            ),
                        selectedExerciseCounts: activeExerciseLibraryCounts,
                        allowsEquipmentScan: true
                    ) { entry in
                        pendingExercise = entry
                        showingExerciseLibrary = false
                    }
                }
            }
            .sheet(
                isPresented:
                    $showingAIExercisePlanner.keepingPresentedWhenInactive(scenePhase)
            ) {
                StrengthAIExercisePlannerView(
                    existingExercises:
                        activeExistingPlannedExercises,
                    recentWorkouts:
                        strength
                            .workoutHistory
                ) {
                    additions in

                    appendAIExercises(
                        additions
                    )
                }
            }
            .sheet(isPresented: $showingQuickAISuggestion.keepingPresentedWhenInactive(scenePhase)) {
                StrengthAIExercisePlannerView(
                    existingExercises: activeExistingPlannedExercises,
                    recentWorkouts: strength.workoutHistory,
                    quickSuggestion: true
                ) { additions in
                    // Only the suggested single exercise is appended.
                    appendAIExercises(Array(additions.prefix(1)))
                }
            }
            .sheet(item: $pendingExercise.keepingPresentedItemWhenInactive(scenePhase)) { entry in
                FreestyleExercisePrescriptionView(entry: entry,
                    sharedContext: social.recordingWorkoutSessionID.flatMap { SharedWorkoutActionContext.current(social: social, sessionID: $0) },
                    onSharedAdded: {
                        pendingExercise = nil
                        showingWorkoutReview = false
                        activeSummaryWorkoutID = nil
                        loadDefaultsFromCurrentSet()
                    }) {
                    strength.appendExercise(
                        entry.exercise,
                        sets: $0,
                        reps: $1,
                        targetKind: $2,
                        targetDurationSeconds: $3,
                        loadKind: $4,
                        targetWeightKilograms: $5,
                        targetResistanceLevel: $6,
                        restSeconds: $7,
                        warmUpSets: $8,
                        openEndedTime: $9
                    )
                    pendingExercise = nil
                    showingWorkoutReview = false
                    activeSummaryWorkoutID = nil
                    loadDefaultsFromCurrentSet()
                }
            }
            .sheet(
                item: $editingSetResult.keepingPresentedItemWhenInactive(scenePhase)
            ) { target in
                StrengthSetResultEditorView(
                    target: target
                ) {
                    segments,
                    distanceMeters,
                    resistanceLevel in

                    strength.updateActiveSetResult(
                        exerciseID:
                            target.exerciseID,
                        setID:
                            target.set.id,
                        segments:
                            segments,
                        distanceMeters:
                            distanceMeters,
                        resistanceLevel:
                            resistanceLevel
                    )
                    editingSetResult = nil
                    loadDefaultsFromCurrentSet()
                    showingWorkoutReview =
                        strength
                            .activeWorkout?
                            .exercises
                            .allSatisfy {
                                $0.isCompleted
                            } ?? false
                }
            }
        )
    }

    @inline(never)
    private func workoutEditingSheets() -> AnyView {
        AnyView(
            workoutLibrarySheets()
            .sheet(item: $plateCalculator.keepingPresentedItemWhenInactive(scenePhase)) { target in
                StrengthPlateCalculatorView(
                    target: target,
                    availablePlates: availablePlates,
                    onPlatesChange: { plates in
                        availablePlates = plates
                        strength.rememberAvailablePlates(plates)
                    },
                    onUse: { total, bar in
                        strength.useCalculatedLoad(
                            exerciseID: target.exerciseID, setID: target.setID,
                            totalKilograms: total, barKilograms: bar
                        )
                    }
                )
            }
            .sheet(item: $editingBarMass.keepingPresentedItemWhenInactive(scenePhase)) { edit in
                StrengthBarMassEditor(
                    initialKilograms: edit.kilograms
                ) { kilograms, remember in
                    if remember {
                        _ = strength.rememberBarWeightForExercise(
                            edit.exerciseID, kilograms: kilograms
                        )
                    } else {
                        _ = strength.setActiveExerciseBarWeight(
                            edit.exerciseID, kilograms: kilograms
                        )
                    }
                }
                .presentationDetents([.height(350)])
            }
            .sheet(isPresented: $showingFinishConfirmation.keepingPresentedWhenInactive(scenePhase)) {
                strengthFinishConfirmationSheet
                    .presentationDetents([.height(510), .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(ATHLTHTrainDesign.canvas)
                    .interactiveDismissDisabled(finishInProgress)
            }
        )
    }

    @inline(never)
    private func workoutAlertAndTranslation() -> AnyView {
        AnyView(
            workoutEditingSheets()
            .alert(
                ATHLTHLocalization.choose(
                    english: "Workout",
                    norwegian: "Treningsøkt"
                ),
                isPresented:
                    Binding(
                        get: {
                            watchFinishError != nil
                        },
                        set: { shown in
                            if !shown {
                                watchFinishError = nil
                            }
                        }
                    )
            ) {
                Button(
                    ATHLTHLocalization.choose(
                        english: "Try Again",
                        norwegian: "Prøv igjen"
                    )
                ) {
                    watchFinishError = nil

                    Task {
                        await finishWorkout()
                    }
                }

                Button(
                    "OK",
                    role: .cancel
                ) {
                    watchFinishError = nil
                }
            } message: {
                Text(
                    watchFinishError ?? ""
                )
            }
            .task(id: showingExerciseInstructions ? strength.currentExercise?.id : nil) {
                guard showingExerciseInstructions,
                      ATHLTHLocalization.isNorwegian,
                      let exercise = strength.currentExercise,
                      let entry = focusedExerciseLibraryEntry(exercise),
                      entry.source == .repDB else {
                    instructionTranslationConfig = nil
                    return
                }
                instructionTranslationConfig = nil
                instructionLanguageStatus =
                    await NorwegianExerciseAutoTranslation.availabilityStatus()
                if instructionLanguageStatus == .installed {
                    instructionTranslationConfig =
                        NorwegianExerciseAutoTranslation.configuration()
                }
            }
            .translationTask(instructionTranslationConfig) { translator in
                guard showingExerciseInstructions,
                      let exercise = strength.currentExercise,
                      let entry = focusedExerciseLibraryEntry(exercise),
                      entry.source == .repDB else { return }
                let texts = [entry.summary].compactMap { $0 }
                    + entry.exercise.instructions
                    + entry.tips
                await norwegianTranslations.translate(
                    texts: texts, using: translator, batchSize: 12
                )
            }
        )
    }

    @inline(never)
    private func workoutLifecycleContent() -> AnyView {
        AnyView(
            workoutAlertAndTranslation()
            .onAppear {
                if finalizeWatchStrengthFromMirrorIfNeeded() { return }
                if let id = strength.activeWorkout?.id, workoutMirroring.backgroundFinishErrorWorkoutID == id {
                    watchFinishError = ATHLTHLocalization.choose(
                        english: "Apple Watch has not confirmed the finish yet. Your workout is preserved. Try again or finish it on your Watch.",
                        norwegian: "Apple Watch har ennå ikke bekreftet avslutningen. Økten er bevart. Prøv igjen eller avslutt den på klokken."
                    )
                }
                loadDefaultsFromCurrentSet()
                configureAdvancedRuntime()
                scheduleRestCues(
                    for: strength.restEndsAt
                )
                scheduleStatusCoach()
                updateScreenAwakeState()
            }
            .onDisappear {
                restCueTask?.cancel()
                statusCoachTask?.cancel()
                coachQuestionTask?.cancel()
                coachQuestionMoment = nil
                setDoneTask?.cancel()

                strengthCoach.stop()

                ATHLTHWorkoutScreenAwake.set(
                    false,
                    reason:
                        "iphone-strength-workout"
                )
            }
            .onChange(
                of:
                    strength
                        .activeWorkout?
                        .id
            ) { oldValue, newValue in
                updateScreenAwakeState()
                isolatedSetID = nil

                guard oldValue != nil,
                      newValue == nil
                else {
                    return
                }

                showingVoiceCoach = false
                restCueTask?.cancel()
                statusCoachTask?.cancel()
                strengthCoach.stop()

                finishInProgress = false
                spotify.endLinkedWorkoutPlaybackSession()
                appSession.endTrainingStatus()
                if let oldValue, appSession.signedIn,
                   strength.isLoaded(for: appSession.profile.userID),
                   strength.workoutHistory.contains(where: { $0.id == oldValue && $0.isFinished }) {
                    presentedCompletedWorkoutID = oldValue
                } else {
                    dismiss()
                }
            }
            .onChange(
                of: scenePhase
            ) { _, phase in
                updateScreenAwakeState()
                if phase == .background {
                    strength.checkpoint()
                } else if phase == .active &&
                          strength.controlsEmbeddedHybridClockOnIPhone {
                    strength.advanceEmbeddedIntervalIfNeeded()
                }
            }
            .onReceive(
                Timer.publish(every: 1, on: .main, in: .common).autoconnect()
            ) { timestamp in
                guard !strength.isManuallyPaused, !strength.isPhoneRecoveryPending else { return }
                if strength.controlsEmbeddedHybridClockOnIPhone &&
                    strength.currentExercise?.isEmbeddedRunningInterval == true {
                    strength.advanceEmbeddedIntervalIfNeeded(at: timestamp)
                }
                announceSideChangeIfDue(at: timestamp)
                announceCountdownIntoStrengthRestIfDue(at: timestamp)
                announceTimedStrengthGroupCountdownIfDue(at: timestamp)
                if strength.isResting {
                    evaluateCustomStrengthEvents(restOnly: true)
                }
            }
        )
    }

    @inline(never)
    private func workoutObservationContent() -> AnyView {
        AnyView(
            workoutLifecycleContent()
            .onChange(
                of:
                    workoutMirroring
                        .snapshot?
                        .state
            ) { previousState, newState in
                if let workout = strength.activeWorkout,
                   workout.captureDevice == .appleWatch,
                   strength.currentExercise?.isEmbeddedRunningInterval == true,
                   strength.controlsEmbeddedHybridClockOnIPhone,
                   (workoutMirroring.snapshot?.kind == .strength ||
                    workoutMirroring.snapshot?.kind == .functional) {
                    if newState == .paused {
                        strength.pauseTimedSet()
                    } else if previousState == .paused &&
                              newState == .running {
                        strength.startOrResumeTimedSet()
                    }
                }
                if newState == .completed {
                    finalizeWatchStrengthFromMirrorIfNeeded()
                }
            }
            .onChange(of: strength.currentSetIndex) {
                loadDefaultsFromCurrentSet()
                evaluateCustomStrengthEvents()
            }
            .onChange(
                of:
                    strength
                        .activeWorkout?
                        .trackingMode
            ) { _, newValue in
                guard newValue == .advanced else {
                    return
                }

                configureAdvancedRuntime()
                scheduleStatusCoach()
            }
            .onChange(
                of: strength.currentExerciseIndex
            ) { oldValue, newValue in
                loadDefaultsFromCurrentSet()
                guard oldValue != newValue else {
                    return
                }

                focusedExerciseMediaIndex = 0
                showingExerciseInstructions = false
                showingWorkoutReview = false
                announceNextExerciseIfNeeded(previousIndex: oldValue)
                evaluateCustomStrengthEvents()
            }
            .onChange(
                of:
                    strength
                        .activeWorkout?
                        .totalCompletedSets
            ) { oldValue, newValue in
                guard let oldValue,
                      let newValue,
                      newValue > oldValue
                else {
                    return
                }

                announceCompletedSetIfNeeded()
                evaluateCustomStrengthEvents()
                if let id = isolatedSetID,
                   strength.activeWorkout?.exercises.contains(where: { exercise in
                       exercise.sets.contains(where: { $0.id == id && $0.isCompleted })
                   }) == true {
                    isolatedSetID = nil
                    if !finishInProgress && strength.pendingExecutionQueue.isEmpty { showingExerciseQueue = true }
                }
            }
            .onChange(of: strength.isManuallyPaused) { _, paused in
                if paused {
                    restCueTask?.cancel()
                    statusCoachTask?.cancel()
                    strengthCoach.suspendPlayback()
                } else {
                    scheduleRestCues(for: strength.restEndsAt)
                    scheduleStatusCoach()
                }
            }
            .onChange(
                of: strength.restEndsAt
            ) { _, newValue in
                scheduleRestCues(
                    for: newValue
                )
                evaluateCustomStrengthEvents()
            }
        )
    }

    @inline(never)
    private func workoutMotionContent() -> AnyView {
        AnyView(
            workoutObservationContent()
                .onChange(of: setInProgress, initial: true) { askWhenSetIsDone() }
        )
    }

    @inline(never)
    private func workoutNavigationContent() -> AnyView {
        AnyView(NavigationStack {
            workoutMotionContent()
        })
    }

    @inline(never)
    private func workoutSharedSessionContent() -> AnyView {
        AnyView(
            workoutNavigationContent()
            .task(
                id:
                    social.recordingWorkoutSessionID
            ) {
                guard
                    let sessionID =
                        social.recordingWorkoutSessionID,
                    let userID =
                        social.currentUserID
                else {
                    return
                }

                while !Task.isCancelled {
                    guard let workout =
                            strength.activeWorkout
                    else {
                        return
                    }

                    // Resolve network state first, then revalidate the exact
                    // recording/account before modifying the execution cursor.
                    let context = SharedWorkoutActionContext.current(social: social, sessionID: sessionID)
                    let actions: [SharedWorkoutAction]?
                    if let context { actions = try? await SharedWorkoutActionAPI.load(context) }
                    else { actions = nil }
                    guard !Task.isCancelled, social.currentUserID == userID,
                          social.recordingWorkoutSessionID == sessionID,
                          strength.activeWorkout?.id == workout.id else { return }
                    switch SharedWorkoutOrderRefreshPolicy.decision(
                        actions: actions, phoneRecording: strength.activeWorkout?.captureDevice == .iPhone
                    ) {
                    case .retain:
                        // Keep the accepted local execution order when a read
                        // fails. The athlete can still explicitly leave it.
                        break
                    case .clear:
                        strength.clearSharedExecutionOrder()
                    case .apply(let action):
                        guard let context, let order = action.payload.order else { break }
                        if strength.hasLocallyExitedSharedOrder(actionID: action.id, workoutID: workout.id) {
                            strength.clearSharedExecutionOrder()
                            try? await SharedWorkoutActionAPI.respond(context, action: action, status: "cancelled")
                        } else {
                            strength.applySharedExecutionOrder(order, workoutID: workout.id)
                        }
                    }
                    guard !Task.isCancelled, social.currentUserID == userID,
                          social.recordingWorkoutSessionID == sessionID,
                          let latestWorkout = strength.activeWorkout, latestWorkout.id == workout.id else { return }
                    // Publish a coherent latest snapshot, not the exercise array
                    // captured before the request plus post-request cursor indices.
                    await socialCompanion
                        .publishStrength(
                            sessionID:
                                sessionID,
                            userID:
                                userID,
                            displayName:
                                appSession
                                    .profile
                                    .displayName,
                            workout:
                                latestWorkout,
                            currentExerciseIndex:
                                strength
                                    .currentExerciseIndex,
                            currentSetIndex:
                                strength
                                    .currentSetIndex,
                            isResting:
                                strength
                                    .isResting,
                            heartRateBPM: sharedLivePulse(for: latestWorkout, userID: userID)
                        )

                    try? await Task.sleep(
                        for: .seconds(3)
                    )
                }
            }
        )
    }

    private var trainTogetherSession: SocialWorkoutSessionRecord? {
        guard let id = social.recordingWorkoutSessionID else { return nil }
        return social.workoutSessions.first { $0.id == id }
    }

    /// Set while an agreed rule needs to know how far the partner has come.
    private var exerciseRuleSessionID: UUID? {
        guard let session = trainTogetherSession, let rules = session.invitePayload?.workout.sharedRules,
              rules.oneAtATime || rules.setPace != nil else { return nil }
        return session.id
    }

    /// Whose set it is, when the partners agreed to follow each other.
    private func partnerSetTurn(_ workout: StrengthWorkoutLog) -> TrainTogetherSetTurn? {
        guard let session = trainTogetherSession,
              let pace = session.invitePayload?.workout.sharedRules.setPace,
              let partners = partnerSteps, partners.count == 1, workout.captureDevice == .iPhone,
              workout.exercises.indices.contains(strength.currentExerciseIndex) else { return nil }
        let exercise = workout.exercises[strength.currentExerciseIndex]
        let step = TrainTogetherExerciseStep(
            index: strength.currentExerciseIndex, occurrenceID: exercise.sharedOccurrenceID,
            done: exercise.isCompleted || exercise.sets.allSatisfy(\.isResolved),
            doneSets: exercise.sets.filter(\.isResolved).count)
        return TrainTogetherExerciseRule.setTurn(
            pace: pace, iStart: session.creatorID == social.currentUserID, mine: step, partner: partners[0])
    }

    /// Who I am waiting for before the next exercise, if anyone.
    private func partnerHold(_ workout: StrengthWorkoutLog) -> (id: UUID, names: [String])? {
        guard trainTogetherSession?.invitePayload?.workout.waitsForTrainingPartners == true,
              let partners = partnerSteps,
              workout.captureDevice == .iPhone,
              workout.exercises.indices.contains(strength.currentExerciseIndex) else { return nil }
        let current = strength.currentExerciseIndex
        let mine = workout.exercises.enumerated().map { index, exercise in
            TrainTogetherExerciseStep(
                index: index,
                groupID: exercise.groupID,
                occurrenceID: exercise.sharedOccurrenceID,
                done: exercise.isCompleted ||
                    (!exercise.sets.isEmpty && exercise.sets.allSatisfy(\.isResolved))
            )
        }
        let waiting = TrainTogetherExerciseRule.partnersStillWorking(
            mine: mine, currentIndex: current, partners: partners
        )
        guard !waiting.isEmpty else { return nil }
        let start = TrainTogetherExerciseRule.block(containing: current, in: mine).lowerBound
        let id = workout.exercises[start].id
        guard !releasedPartnerHolds.contains(id) else { return nil }
        return (id, waiting.map(\.name))
    }

    private var isWaitingForTrainingPartner: Bool {
        strength.activeWorkout.map { partnerHold($0) != nil } ?? false
    }

    @inline(never)
    private func workoutPartnerRuleContent() -> AnyView {
        AnyView(
            workoutSharedSessionContent()
            .background {
                if let id = exerciseRuleSessionID {
                    TrainTogetherPartnerStepsMonitor(sessionID: id, partners: $partnerSteps)
                }
            }
            .onChange(of: exerciseRuleSessionID) { _, _ in
                partnerSteps = nil
                releasedPartnerHolds = []
            }
            .onChange(of: isWaitingForTrainingPartner, initial: true) { _, waiting in
                strength.advanceHeldForPartner = waiting
            }
            .onAppear { strength.advanceHeldForPartner = isWaitingForTrainingPartner }
            // Nothing may stay held once this screen is gone.
            .onDisappear { strength.advanceHeldForPartner = false }
        )
    }

    @inline(never)
    private func workoutTopInsetContent() -> AnyView {
        AnyView(
            workoutPartnerRuleContent()
            .safeAreaInset(edge: .top, spacing: 0) {
                if let workout = strength.activeWorkout, !finishInProgress,
                   presentedCompletedWorkoutID == nil, activeSummaryWorkoutID != workout.id {
                    VStack(spacing: 6) {
                        ATHLTHLiveWorkoutTopStrip(
                            title: workout.title,
                            subtitle: strengthLiveTopSummary(workout),
                            spotifyExpanded: showingSpotifyControls,
                            addEnabled: !finishInProgress && !strength.isManuallyPaused,
                            finishDisabled: finishInProgress,
                            anchorsLiveAddMenu: true,
                            liveAddMenuExpanded: showingLiveAddActions,
                            onOverview: strength.isManuallyPaused ? nil : { showingExerciseQueue = true },
                            recordingPaused: strength.isManuallyPaused,
                            onToggleRecordingPause: strength.supportsManualWorkoutPause ? {
                                showingLiveAddActions = false
                                strength.toggleManualWorkoutPause(expectedID: workout.id)
                            } : nil,
                            onMinimize: {
                                strength.checkpoint()
                                dismiss()
                            },
                            onSpotify: {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                    showingSpotifyControls.toggle()
                                }
                            },
                            onAdd: {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                                    showingLiveAddActions.toggle()
                                }
                            },
                            onFinish: { showingFinishConfirmation = true }
                        )

                        if let next = strength.pendingExecutionQueue.first,
                           let exercise = workout.exercises.first(where: { $0.id == next.exerciseID }) {
                            Button {
                                showingExerciseQueue = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "list.number")
                                    Text(ATHLTHLocalization.choose(english: "Queue", norwegian: "I kø") + ":")
                                    Text(exercise.exercise.displayName)
                                        .lineLimit(1)
                                    if let set = exercise.sets.first(where: { $0.id == next.setID }) {
                                        Text("· " + ATHLTHLocalization.choose(english: "Set \(set.setNumber)", norwegian: "Sett \(set.setNumber)"))
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .padding(.horizontal, 8)
                                .frame(minHeight: 32)
                            }
                            .buttonStyle(.plain)
                        }

                        if showingSpotifyControls {
                            ATHLTHLiveSpotifyExpandedBar()
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        let canAskCoach = workout.captureDevice == .iPhone && appSession.canAccess(.audioCoach)
                        if workout.advancedConfiguration?.audioCoach.enabled == true {
                            HStack(spacing: 9) {
                                ATHLTHWorkoutAudioDock(
                                    showSpotifyLauncher: false,
                                    inlinePopovers: true,
                                    compactAlignment: .leading,
                                    coachVisible: true,
                                    coachEnabled: true,
                                    coachPaused: strengthCoach.speechPaused,
                                    coachManagedOnWatch: workout.captureDevice == .appleWatch,
                                    canReplayCoach: strengthCoach.canReplayLastMessage,
                                    onCoachStatus: { announceStrengthCoachStatusNow() },
                                    onCoachTogglePause: {
                                        strengthCoach.setSpeechPaused(!strengthCoach.speechPaused)
                                    },
                                    onCoachReplay: { strengthCoach.replayLastMessage() },
                                    onCoachSettings: workout.captureDevice == .iPhone
                                        ? { showingStrengthAudioCoachSettings = true }
                                        : nil
                                )
                                if canAskCoach {
                                    ATHLTHVoiceCoachLauncher { showingVoiceCoach = true }
                                }
                                Spacer(minLength: 0)
                            }
                        } else if workout.captureDevice == .iPhone {
                            HStack(spacing: 9) {
                                if canAskCoach {
                                    ATHLTHVoiceCoachLauncher { showingVoiceCoach = true }
                                    Spacer(minLength: 0)
                                }
                                Button {
                                    showingStrengthAudioCoachSettings = true
                                } label: {
                                    Label(ATHLTHLocalization.choose(english: "Coach settings", norwegian: "Coach-innstillinger"),
                                          systemImage: "slider.horizontal.3")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 7)
                    .padding(.bottom, 8)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                    .background(ATHLTHTheme.canvasTop)
                }
            }
        )
    }

    @inline(never)
    private func workoutDockAndMenuContent() -> AnyView {
        AnyView(
            workoutTopInsetContent()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let workout = strength.activeWorkout, !finishInProgress,
                   presentedCompletedWorkoutID == nil, activeSummaryWorkoutID != workout.id, !strength.isManuallyPaused, canLogOnIPhone(workout) {
                    strengthLiveDock(workout: workout)
                }
            }
            .overlayPreferenceValue(ATHLTHLiveAddMenuAnchor.self) { anchor in
                if showingLiveAddActions, let anchor, let workout = strength.activeWorkout {
                    let workoutID = workout.id
                    GeometryReader { geometry in
                        let frame = ATHLTHLiveAddMenuLayout.frame(
                            anchor: geometry[anchor], container: geometry.size)
                        ZStack(alignment: .topLeading) {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { closeLiveAddMenu() }
                                .accessibilityHidden(true)
                            ATHLTHLiveWorkoutActionMenu(
                                actions: liveAddChoices(workout),
                                title: { $0.title },
                                subtitle: { $0.subtitle },
                                symbol: { $0.symbol },
                                onSelect: { action in
                                    guard strength.activeWorkout?.id == workoutID,
                                          !finishInProgress, !strength.isManuallyPaused,
                                          !strength.isPhoneRecoveryPending else {
                                        closeLiveAddMenu()
                                        return
                                    }
                                    if action == .forms {
                                        expandedLiveTrainingForms.toggle()
                                        return
                                    }
                                    showingLiveAddActions = false
                                    expandedLiveTrainingForms = false
                                    switch action {
                                    case .exercise: showingExerciseLibrary = true
                                    case .workout, .intervals: showingAppendWorkout = true
                                    case .forms: break
                                    default:
                                        guard workout.captureDevice == .iPhone, let kind = action.groupKind else { return }
                                        liveTrainingFormRequest = .init(workoutID: workoutID, kind: kind)
                                    }
                                },
                                onClose: { closeLiveAddMenu() }
                            )
                            .frame(width: frame.width)
                            .frame(maxHeight: frame.height, alignment: .top)
                            .offset(x: frame.minX, y: frame.minY)
                            .transition(.opacity)
                        }
                    }
                }
            }
            .onChange(of: strength.activeWorkout?.id) { _, _ in
                showingLiveAddActions = false
                expandedLiveTrainingForms = false
                liveTrainingFormRequest = nil
            }
            .onChange(of: finishInProgress) { _, finishing in
                if finishing {
                    showingLiveAddActions = false
                    showingSpotifyControls = false
                }
            }
        )
    }

    @inline(never)
    private func workoutAppearanceContent() -> AnyView {
        AnyView(
            workoutDockAndMenuContent()
            // A strength workout is a true full-screen surface. Spotify can
            // temporarily move ATHLTH to the background while App Remote wakes the
            // Spotify app. When iOS restores this fullScreenCover, an explicit
            // opaque canvas prevents the underlying Home/Train hierarchy and tab
            // bar from being composited through the workout.
            .background {
                ATHLTHPremiumCanvas(
                    accent:
                        ATHLTHTheme
                            .vitality
                            .opacity(0.22)
                )
            }
            .toolbarBackground(
                ATHLTHTheme.canvasTop,
                for: .navigationBar
            )
            .toolbarBackground(
                .visible,
                for: .navigationBar
            )
            .presentationBackground(
                ATHLTHTheme.canvasTop
            )
            .athlthWorkoutLowLight(
                active: strength.activeWorkout != nil && !finishInProgress && presentedCompletedWorkoutID == nil,
                obstructed: showingLiveAddActions || showingFinishConfirmation || showingExerciseLibrary ||
                    showingAppendWorkout || showingAIExercisePlanner || showingQuickAISuggestion ||
                    pendingExercise != nil || editingSetResult != nil || plateCalculator != nil ||
                    editingBarMass != nil || showingLiveExerciseHistory || showingWorkoutReview || activeSummaryWorkoutID == strength.activeWorkout?.id && activeSummaryWorkoutID != nil ||
                    showingExerciseQueue || showingStrengthAudioCoachSettings || showingVoiceCoach || showingExerciseInstructions || strength.currentTimedSetCountdown != nil ||
                    strength.currentExercise?.isEmbeddedRunningInterval == true,
                interval: 1
            ) { now in
                let tr = ATHLTHWorkoutLowLightMetrics.tr
                let workout = strength.activeWorkout
                let exercise = strength.currentExercise
                let effectiveNow = workout?.manualPausedAt ?? now
                let rest = strength.restEndsAt.map { max(0, $0.timeIntervalSince(effectiveNow)) }
                let elapsed = workout.map { strength.elapsedSessionSeconds(for: $0, at: effectiveNow) } ?? 0
                return ATHLTHWorkoutLowLightMetrics(
                    title: tr("Strength", "Styrke"),
                    primaryLabel: workout?.manualPausedAt != nil ? tr("Workout paused", "Økten er pauset") : (rest == nil ? tr("Current exercise", "Aktiv øvelse") : tr("Rest remaining", "Pause igjen")),
                    primaryValue: rest.map(ATHLTHWorkoutLowLightMetrics.duration) ?? exercise?.exercise.displayName ?? "—",
                    secondary: rest == nil ? nil : exercise?.exercise.displayName,
                    leftLabel: tr("Set", "Sett"),
                    leftValue: exercise.map { "\(min(strength.currentSetIndex + 1, $0.sets.count))/\($0.sets.count)" } ?? "—",
                    rightLabel: tr("Time", "Tid"), rightValue: ATHLTHWorkoutLowLightMetrics.duration(elapsed)
                )
            }
        )
    }


    private func liveAddChoices(_ workout: StrengthWorkoutLog) -> [LiveStrengthAddChoice] {
        var choices: [LiveStrengthAddChoice] = [.exercise, .workout]
        if usesSimplePresentation(workout) {
            choices.append(.forms)
            guard expandedLiveTrainingForms else { return choices }
        }
        choices.append(.intervals)
        // Watch-owned sessions may append existing supported recipes;
        // ad-hoc timed-group creation needs the phone-owned group clock.
        if workout.captureDevice == .iPhone {
            choices += [.superset, .circuit, .emom, .amrap, .dropSet]
        }
        return choices
    }

    @ViewBuilder
    private func liveTrainingFormBuilder(_ request: LiveStrengthTrainingFormRequest) -> some View {
        if strength.activeWorkout?.id == request.workoutID {
            NavigationStack {
                WorkoutTemplateBuilderView(
                    initialTitle: request.kind.title,
                    initialQuickAdd: request.kind.rawValue,
                    draftContext: "active-form-\(request.workoutID.uuidString)-\(request.kind.rawValue)",
                    initialActivity: .strength,
                    initialStudioAdvanced: true,
                    onAddStandalone: { session in
                        guard strength.activeWorkout?.id == request.workoutID,
                              !strength.isManuallyPaused, !strength.isPhoneRecoveryPending,
                              !finishInProgress else { return false }
                        return strength.appendWorkoutDuringSession(session, startNow: false)
                    },
                    saveButtonTitle: ATHLTHLocalization.choose(english: "Add to workout", norwegian: "Legg til i økten")
                )
                .environmentObject(appSession)
                .environmentObject(exerciseLibrary)
                .environmentObject(settings)
                .environmentObject(strength)
            }
        }
    }

    private func closeLiveAddMenu() {
        expandedLiveTrainingForms = false
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            showingLiveAddActions = false
        }
    }

    @MainActor
    private func updateScreenAwakeState() {
        ATHLTHWorkoutScreenAwake.set(
            strength.activeWorkout != nil &&
                scenePhase == .active,
            reason:
                "iphone-strength-workout"
        )
    }

    @MainActor
    private func configureAdvancedRuntime() {
        guard let workout =
                strength.activeWorkout,
              let configuration =
                workout
                    .advancedConfiguration
        else {
            return
        }

        if workout.captureDevice == .iPhone,
           configuration.audioCoach.enabled {
            var english = "Audio Coach is ready for your strength workout."
            var norwegian = "Audio Coach er klar for styrkeøkten din."
            if workout.totalCompletedSets == 0, let exercise = strength.currentExercise {
                let target = strength.currentSet.map {
                    strengthTargetCoachPhrase(
                        set: $0, fallbackReps: nil, fallbackDurationSeconds: nil,
                        fallbackWeightKilograms: nil, fallbackResistanceLevel: nil)
                }
                english = "The workout starts. First exercise: \(exercise.exercise.displayName). \(exercise.sets.count) sets. \(target?.english ?? "")"
                norwegian = "Økten starter. Første øvelse: \(exercise.exercise.displayName). \(exercise.sets.count) sett. \(target?.norwegian ?? "")"
            }
            strengthCoach.speak(
                english: english,
                norwegian: norwegian,
                configuration:
                    configuration.audioCoach,
                cueKind: .workoutStart
            )
            if workout.totalCompletedSets == 0 {
                askCoachQuestions(.workoutStart)
            }
            evaluateCustomStrengthEvents()
        }
    }

    /// Use the existing event callbacks/timer, not a new polling task.
    /// Watch-owned workouts have their own authoritative voice scheduler.
    @MainActor
    private func evaluateCustomStrengthEvents(restOnly: Bool = false) {
        guard !finishInProgress, !strength.isManuallyPaused, !strength.isPhoneRecoveryPending,
              let workout = strength.activeWorkout,
              workout.captureDevice == .iPhone,
              let config = workout.advancedConfiguration?.audioCoach,
              config.enabled, !strengthCoach.speechPaused,
              let configured = config.customStrengthEventRules,
              !configured.isEmpty else { return }
        let rules = restOnly ? configured.filter { $0.trigger == .strengthRestEnding } : configured
        guard !rules.isEmpty else { return }
        // Do not build the exercise-queue snapshot on every rest tick.
        if restOnly {
            guard let end = strength.restEndsAt,
                  end.timeIntervalSinceNow > 0,
                  rules.contains(where: { end.timeIntervalSinceNow <= Double($0.validatedInterval) })
            else { return }
        }
        guard let snapshot = strength.watchSnapshot else { return }
        var context = ATHLTHCoachReadoutContext.make(strength: snapshot)
        context.plannedHeartRateZone = strength.currentExercise?.targetHeartRateZone ?? workout.liveHeartRateTargetZone
        strengthCoach.evaluateCustomStrengthEvents(
            workoutID: workout.id, rules: rules, context: context,
            elapsed: strength.elapsedSessionSeconds(for: workout),
            heartRate: strength.freshPhoneHeartRate(),
            maximumHeartRate: (appSession.onboardingProfile?.maximumHeartRateBPM).map(Double.init),
            configuration: config
        )
    }

    /// Speaks a fresh summary using the same set/exercise state displayed
    /// on screen. Never advances the session or changes rest deadlines.
    @MainActor
    private func announceStrengthCoachStatusNow() {
        guard let workout = strength.activeWorkout,
              workout.captureDevice == .iPhone,
              let configuration = workout.advancedConfiguration?.audioCoach,
              configuration.enabled,
              !strengthCoach.speechPaused
        else { return }

        let totalSets = workout.exercises
            .flatMap(\.sets)
            .filter { $0.hybridPhaseKind == nil }
            .count
        let exerciseName =
            strength.currentExercise?.exercise.displayName ??
            workout.title
        let now = Date()
        let english = ATHLTHStrengthCoachStatusMessage.make(
            completedSets: workout.totalCompletedSets,
            totalSets: totalSets,
            exerciseName: exerciseName,
            restEndsAt: strength.restEndsAt,
            now: now,
            norwegian: false
        )
        let norwegian = ATHLTHStrengthCoachStatusMessage.make(
            completedSets: workout.totalCompletedSets,
            totalSets: totalSets,
            exerciseName: exerciseName,
            restEndsAt: strength.restEndsAt,
            now: now,
            norwegian: true
        )
        strengthCoach.speak(
            english: english,
            norwegian: norwegian,
            configuration: configuration,
            cueKind: .manualStatus
        )
    }

    @MainActor
    private func announceCompletedSetIfNeeded() {
        guard let workout = strength.activeWorkout,
              workout.captureDevice == .iPhone,
              let coach = workout.advancedConfiguration?.audioCoach,
              coach.enabled,
              let completed = workout.exercises
                .flatMap(\.sets)
                .filter(\.isCompleted)
                .max(by: { ($0.completedAt ?? .distantPast) <
                           ($1.completedAt ?? .distantPast) })
        else { return }

        var english: [String] = []
        var norwegian: [String] = []
        if coach.announceSetComplete {
            let setNumber = completed.setNumber
            if let reps = completed.completedReps,
               let weight = completed.completedWeightKilograms {
                let formattedWeight = weight.rounded() == weight
                    ? String(Int(weight)) : String(format: "%.1f", weight)
                english.append("Set \(setNumber) complete. \(reps) reps at \(formattedWeight) kilograms.")
                norwegian.append("Sett \(setNumber) fullført. \(reps) repetisjoner på \(formattedWeight) kilo.")
            } else {
                english.append("Set \(setNumber) complete.")
                norwegian.append("Sett \(setNumber) fullført.")
            }
        }

        if let motivation = ATHLTHStrengthCoachStatusMessage.setMilestoneMotivation(
            completedSets: workout.totalCompletedSets,
            everySets: coach.resolvedMotivationEveryCompletedSets,
            personalMessage: coach.personalMotivationPhrase,
            norwegian: false
        ) {
            english.append(motivation)
        }
        if let motivation = ATHLTHStrengthCoachStatusMessage.setMilestoneMotivation(
            completedSets: workout.totalCompletedSets,
            everySets: coach.resolvedMotivationEveryCompletedSets,
            personalMessage: coach.personalMotivationPhrase,
            norwegian: true
        ) {
            norwegian.append(motivation)
        }
        guard !english.isEmpty else { return }
        strengthCoach.speak(
            english: english.joined(separator: " "),
            norwegian: norwegian.joined(separator: " "),
            configuration: coach
        )
    }

    @MainActor
    private func announceNextExerciseIfNeeded(previousIndex: Int) {
        guard let workout = strength.activeWorkout,
              workout.captureDevice == .iPhone,
              let configuration = workout.advancedConfiguration,
              configuration.audioCoach.enabled
        else { return }

        var english: [String] = []
        var norwegian: [String] = []
        if configuration.audioCoach.shouldAnnounceExerciseComplete,
           workout.exercises.indices.contains(previousIndex),
           workout.exercises[previousIndex].isCompleted {
            let name = workout.exercises[previousIndex].exercise.displayName
            english.append("Exercise completed. \(name).")
            norwegian.append("Øvelse fullført. \(name).")
        }
        if configuration.audioCoach.announceNextExercise,
           let exercise = strength.currentExercise {
            let next = nextExerciseCoachPhrase(
                workout: workout, exercise: exercise, configuration: configuration
            )
            english.append(next.english)
            norwegian.append(next.norwegian)
        }
        guard !english.isEmpty else { return }
        strengthCoach.speak(
            english: english.joined(separator: " "),
            norwegian: norwegian.joined(separator: " "),
            configuration: configuration.audioCoach
        )
    }

    private func nextExerciseCoachPhrase(
        workout: StrengthWorkoutLog,
        exercise: StrengthExerciseLog,
        configuration:
            StrengthAdvancedConfiguration
    ) -> (
        english: String,
        norwegian: String
    ) {
        var english = [
            "Next exercise. \(exercise.exercise.displayName)."
        ]
        var norwegian = [
            "Neste øvelse. \(exercise.exercise.displayName)."
        ]

        if configuration.audioCoach
            .shouldAnnounceExerciseProgress {
            english.append(
                "Exercise \(strength.currentExerciseIndex + 1) of \(workout.exercises.count)."
            )
            norwegian.append(
                "Øvelse \(strength.currentExerciseIndex + 1) av \(workout.exercises.count)."
            )
        }

        let remainingSets =
            exercise.sets
                .filter {
                    !$0.isCompleted
                }

        if !remainingSets.isEmpty {
            english.append(
                "\(remainingSets.count) sets remaining."
            )
            norwegian.append(
                "\(remainingSets.count) sett gjenstår."
            )
        }

        if let first =
                remainingSets.first {
            let target =
                strengthTargetCoachPhrase(
                    set: first,
                    fallbackReps: nil,
                    fallbackDurationSeconds:
                        nil,
                    fallbackWeightKilograms:
                        nil,
                    fallbackResistanceLevel:
                        nil
                )

            if !target.english.isEmpty {
                english.append(
                    "First target. \(target.english)"
                )
                norwegian.append(
                    "Første mål. \(target.norwegian)"
                )
            }

            let rest =
                exercise
                    .restSecondsOverride ??
                first.restSeconds ??
                configuration
                    .restCues
                    .defaultRestSeconds

            if rest > 0 {
                english.append(
                    "\(rest) seconds rest."
                )
                norwegian.append(
                    "\(rest) sekunder hvile."
                )
            }
        }

        return (
            english.joined(
                separator: " "
            ),
            norwegian.joined(
                separator: " "
            )
        )
    }

    private func nextSetCoachPhrase()
        -> (
            english: String,
            norwegian: String
        )? {
        guard
            let workout =
                strength.activeWorkout,
            let configuration =
                workout
                    .advancedConfiguration,
            configuration.audioCoach
                .shouldAnnounceNextSetDetails,
            !strength
                .currentExerciseAllSetsCompleted,
            let exercise =
                strength.currentExercise,
            let set =
                strength.currentSet
        else {
            return nil
        }

        let target =
            strengthTargetCoachPhrase(
                set: set,
                fallbackReps:
                    strength.draftReps,
                fallbackDurationSeconds:
                    strength
                        .draftDurationSeconds,
                fallbackWeightKilograms:
                    strength
                        .draftWeightKilograms,
                fallbackResistanceLevel:
                    strength
                        .draftResistanceLevel
            )

        let isLast = exercise.sets.count > 1 && set.setNumber >= exercise.sets.count
        var english =
            "\(isLast ? "Last set" : "Next set"). Set \(set.setNumber) of \(exercise.sets.count)."
        var norwegian =
            "\(isLast ? "Siste sett" : "Neste sett"). Sett \(set.setNumber) av \(exercise.sets.count)."

        if !target.english.isEmpty {
            english +=
                " \(target.english)"
            norwegian +=
                " \(target.norwegian)"
        }

        return (
            english,
            norwegian
        )
    }

    private func upcomingExerciseCoachPhrase()
        -> (
            english: String,
            norwegian: String
        )? {
        guard
            let workout =
                strength.activeWorkout,
            strength
                .currentExerciseAllSetsCompleted,
            strength.hasNextExercise
        else {
            return nil
        }

        let currentIndex =
            strength.currentExerciseIndex
        let later =
            workout.exercises.indices
                .dropFirst(
                    currentIndex + 1
                )
                .first {
                    !workout
                        .exercises[$0]
                        .isCompleted
                }
        let earlier =
            workout.exercises.indices
                .prefix(currentIndex)
                .first {
                    !workout
                        .exercises[$0]
                        .isCompleted
                }

        guard let nextIndex =
                later ?? earlier
        else {
            return nil
        }

        let exercise =
            workout.exercises[
                nextIndex
            ]
        guard let set =
                exercise.sets.first(
                    where: {
                        !$0.isCompleted
                    }
                )
        else {
            return (
                "Next exercise. \(exercise.exercise.displayName).",
                "Neste øvelse. \(exercise.exercise.displayName)."
            )
        }

        let target =
            strengthTargetCoachPhrase(
                set: set,
                fallbackReps: nil,
                fallbackDurationSeconds:
                    nil,
                fallbackWeightKilograms:
                    nil,
                fallbackResistanceLevel:
                    nil
            )

        var english =
            "Next exercise. \(exercise.exercise.displayName). \(exercise.sets.count) sets."
        var norwegian =
            "Neste øvelse. \(exercise.exercise.displayName). \(exercise.sets.count) sett."

        if !target.english.isEmpty {
            english += " \(target.english)"
            norwegian += " \(target.norwegian)"
        }

        return (
            english,
            norwegian
        )
    }

    private func strengthTargetCoachPhrase(
        set: StrengthSetLog,
        fallbackReps: Int?,
        fallbackDurationSeconds: Int?,
        fallbackWeightKilograms:
            Double?,
        fallbackResistanceLevel: Int?
    ) -> (
        english: String,
        norwegian: String
    ) {
        var english = ""
        var norwegian = ""

        switch set.resolvedTargetKind {
        case .reps:
            if let reps =
                    fallbackReps ??
                    set.plannedReps,
               reps > 0 {
                english =
                    "\(reps) reps"
                norwegian =
                    "\(reps) repetisjoner"
            }

        case .time:
            if let seconds =
                    fallbackDurationSeconds ??
                    set
                        .plannedDurationSeconds,
               seconds > 0 {
                let duration =
                    coachDurationPhrase(
                        seconds
                    )
                english =
                    duration.english
                norwegian =
                    duration.norwegian
            }
        }

        switch set.resolvedLoadKind {
        case .weightKilograms:
            if let weight =
                    fallbackWeightKilograms ??
                    set
                        .plannedWeightKilograms,
               weight > 0 {
                let formatted =
                    weight.rounded() ==
                        weight
                        ? String(
                            Int(weight)
                        )
                        : String(
                            format:
                                "%.1f",
                            weight
                        )

                english +=
                    english.isEmpty
                        ? "\(formatted) kilograms"
                        : " at \(formatted) kilograms"
                norwegian +=
                    norwegian.isEmpty
                        ? "\(formatted) kilo"
                        : " på \(formatted) kilo"
            }

        case .resistanceLevel:
            if let level =
                    fallbackResistanceLevel ??
                    set
                        .plannedResistanceLevel,
               level > 0 {
                english +=
                    english.isEmpty
                        ? "Resistance level \(level)"
                        : " at resistance level \(level)"
                norwegian +=
                    norwegian.isEmpty
                        ? "Motstand \(level)"
                        : " på motstand \(level)"
            }
        }

        if !english.isEmpty {
            english += "."
            norwegian += "."
        }

        return (
            english,
            norwegian
        )
    }

    private func coachDurationPhrase(
        _ seconds: Int
    ) -> (
        english: String,
        norwegian: String
    ) {
        let bounded =
            max(seconds, 0)
        let minutes =
            bounded / 60
        let remainder =
            bounded % 60

        if minutes > 0,
           remainder > 0 {
            return (
                "\(minutes) minutes and \(remainder) seconds",
                "\(minutes) minutter og \(remainder) sekunder"
            )
        }

        if minutes > 0 {
            return (
                "\(minutes) minutes",
                "\(minutes) minutter"
            )
        }

        return (
            "\(remainder) seconds",
            "\(remainder) sekunder"
        )
    }

    /// A timed one-sided set runs side 1, a short change and side 2 on one
    /// clock. Tap and, with Audio Coach on, say when to change and go again.
    @MainActor
    private func announceSideChangeIfDue(at now: Date) {
        guard let workout = strength.activeWorkout,
              workout.captureDevice == .iPhone,
              strength.currentExercise?.isPerSide == true,
              let countdown = strength.timedSetCountdown,
              countdown.isRunning, strength.restEndsAt == nil
        else { return }
        let part = ATHLTHOneSidedExercise.timerPart(
            remaining: countdown.remaining(at: now),
            perSide: ATHLTHOneSidedExercise.perSideSeconds(timerSeconds: countdown.targetSeconds)
        ).part
        guard part != .firstSide, countdown.remaining(at: now) > 0 else { return }
        let key = "\(countdown.setID)-\(part)"
        guard key != lastSideChangeKey else { return }
        lastSideChangeKey = key
        if workout.advancedConfiguration?.restCues.hapticsEnabled ?? true {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        guard let configuration = workout.advancedConfiguration?.audioCoach,
              configuration.enabled else { return }
        strengthCoach.speak(
            english: part == .switching ? "Switch side." : "Go.",
            norwegian: part == .switching ? "Bytt side." : "Start.",
            configuration: configuration, cueKind: .strengthSet
        )
    }

    /// A timed strength set has a real deadline. Rep-based/open sets have no
    /// predictable finish and must never invent a countdown into rest.
    @MainActor
    private func announceCountdownIntoStrengthRestIfDue(at now: Date) {
        guard let workout = strength.activeWorkout,
              workout.captureDevice == .iPhone,
              let configuration = workout.advancedConfiguration?.audioCoach,
              configuration.enabled,
              let countdown = strength.timedSetCountdown,
              countdown.isRunning, strength.restEndsAt == nil,
              let exercise = strength.currentExercise
        else {
            lastPreRestCountdownSetID = nil
            lastPreRestCountdownNumber = nil
            lastPreRestScopedCountdown = nil
            return
        }
        if lastPreRestCountdownSetID != countdown.setID {
            lastPreRestCountdownSetID = countdown.setID
            lastPreRestCountdownNumber = nil
            lastPreRestScopedCountdown = nil
        }
        let scoped = ATHLTHCoachBoundaryCountdown.forStrengthTimedSet(
            configuration.boundaryCountdownRules ?? [],
            exerciseIndex: strength.currentExerciseIndex,
            exerciseCount: workout.exercises.count,
            setIndex: strength.currentSetIndex,
            setCount: exercise.sets.count
        )
        guard let length = scoped?.resolvedSeconds ??
                configuration.resolvedCountdownToRest else { return }
        let remaining = countdown.remaining(at: now)
        if remaining <= 0 {
            guard lastTimedSetFollowupID != countdown.setID,
                  lastPreRestCountdownNumber != nil,
                  let scoped = lastPreRestScopedCountdown,
                  scoped.after != .numbersOnly else { return }
            lastTimedSetFollowupID = countdown.setID
            let detail = scoped.after == .shortAlert
                ? ("Time target reached.", "Tidsmålet er nådd.")
                : ("Time target reached. Confirm the set when ready.",
                   "Tidsmålet er nådd. Registrer settet når du er klar.")
            strengthCoach.speak(
                english: detail.0, norwegian: detail.1,
                configuration: configuration, cueKind: .strengthSet
            )
            return
        }
        guard let number = ATHLTHCoachSecondCountdown.dueNumber(
            remaining: remaining, length: length,
            previousNumber: lastPreRestCountdownNumber
        ) else { return }
        lastPreRestCountdownNumber = number
        lastPreRestScopedCountdown = scoped
        strengthCoach.speakCountdownSecond(
            number, deadline: now.addingTimeInterval(remaining),
            configuration: configuration
        )
    }

    /// An AMRAP group has one real wall-clock deadline. For an ordinary
    /// circuit/superset or open repetitions no estimated group end is voiced.
    @MainActor
    private func announceTimedStrengthGroupCountdownIfDue(at now: Date) {
        guard let workout = strength.activeWorkout,
              workout.captureDevice == .iPhone,
              let config = workout.advancedConfiguration?.audioCoach,
              config.enabled,
              let exercise = strength.currentExercise,
              exercise.groupStyle == .amrap,
              let started = exercise.groupStartedAt,
              let duration = exercise.groupClockSeconds,
              duration.isFinite, duration > 0,
              let rule = ATHLTHCoachBoundaryCountdown.forStrengthTimedGroup(
                  config.boundaryCountdownRules ?? []
              ),
              let length = rule.resolvedSeconds
        else { return }
        let deadline = started.addingTimeInterval(duration)
        let identity = "strength-group:\(workout.id):\(started.timeIntervalSince1970)"
        let previous = lastStrengthGroupCountdownKey.flatMap { key -> Int? in
            guard key.hasPrefix(identity + ":") else { return nil }
            return Int(key.split(separator: ":").last ?? "")
        }
        let remaining = deadline.timeIntervalSince(now)
        if remaining <= 0 {
            guard lastGroupFollowupIdentity != identity,
                  previous != nil, rule.after != .numbersOnly else { return }
            lastGroupFollowupIdentity = identity
            let detail = rule.after == .shortAlert
                ? ("Group time is up.", "Gruppens tid er ute.")
                : ("Group time is up. Continue when ready.",
                   "Gruppens tid er ute. Fortsett når du er klar.")
            strengthCoach.speak(
                english: detail.0, norwegian: detail.1,
                configuration: config, cueKind: .strengthSet
            )
            return
        }
        guard let number = ATHLTHCoachSecondCountdown.dueNumber(
            remaining: remaining, length: length, previousNumber: previous
        ) else { return }
        lastStrengthGroupCountdownKey = "\(identity):\(number)"
        strengthCoach.speakCountdownSecond(
            number, deadline: deadline, configuration: config
        )
    }

    @MainActor
    private func scheduleRestCues(
        for restEndsAt: Date?
    ) {
        restCueTask?.cancel()
        restCueTask = nil

        guard !strength.isManuallyPaused, let restEndsAt,
              let workout =
                strength.activeWorkout,
              workout.captureDevice ==
                .iPhone,
              let configuration =
                workout
                    .advancedConfiguration,
              configuration.restCues
                .automaticRestTimer
        else {
            return
        }

        let coachConfiguration =
            configuration.audioCoach
        let nextIndex = strength.currentExerciseIndex + 1
        let currentGroupID = strength.currentExercise?.groupID
        let upcomingGroupID = workout.exercises.indices.contains(nextIndex)
            ? workout.exercises[nextIndex].groupID : nil
        let nextGroup = strength.currentExerciseAllSetsCompleted &&
            upcomingGroupID != nil && upcomingGroupID != currentGroupID
        let scopedRest = ATHLTHCoachBoundaryCountdown.forStrengthAfterRest(
            coachConfiguration.boundaryCountdownRules ?? [],
            nextExercise: strength.currentExerciseAllSetsCompleted,
            nextGroup: nextGroup
        )
        let countdownSeconds =
            coachConfiguration
                .restCountdownSeconds
        let initialRemaining =
            max(
                Int(
                    restEndsAt
                        .timeIntervalSinceNow
                        .rounded()
                ),
                0
            )

        // The next set or exercise is said once, as the rest starts.
        var saidNext = false
        if coachConfiguration.enabled {
            let action = lastPreRestScopedCountdown?.after ?? (
                coachConfiguration.resolvedCountdownToRest == nil
                    ? nil : (coachConfiguration.afterCountdownToRest ?? .shortAlert)
            )
            let shouldAnnounce = action == nil
                ? coachConfiguration.announceRestStarted
                : action != .numbersOnly
            if shouldAnnounce {
                var text = action == .shortAlert
                    ? ("Rest started.", "Pausen starter.")
                    : ("Rest started. \(initialRemaining) seconds.",
                       "Pausen starter. \(initialRemaining) sekunder.")
                if action != .shortAlert {
                    var next: (english: String, norwegian: String)?
                    if strength.currentExerciseAllSetsCompleted {
                        if coachConfiguration.announceNextExercise {
                            next = upcomingExerciseCoachPhrase()
                        }
                    } else if let set = nextSetCoachPhrase() {
                        let name = strength.currentExercise?.exercise.displayName ?? ""
                        next = ("\(name). \(set.english)", "\(name). \(set.norwegian)")
                    }
                    if let next {
                        text = (text.0 + " " + next.english, text.1 + " " + next.norwegian)
                        saidNext = true
                    }
                }
                strengthCoach.speak(
                    english: text.0, norwegian: text.1,
                    configuration: coachConfiguration, cueKind: .strengthRest
                )
            }
        }

        let announcedNext = saidNext
        askCoachQuestions(.restStart, restEndsAt: restEndsAt)
        restCueTask =
            Task { @MainActor in
                if let duration = scopedRest?.resolvedSeconds ?? coachConfiguration.resolvedCountdownFromRest {
                    // Re-evaluate the absolute rest deadline at 120 ms cadence.
                    // Busy audio never queues a late number: missing ticks are skipped.
                    var previousNumber: Int? = nil
                    while !Task.isCancelled {
                        guard !strength.isManuallyPaused, strength.restEndsAt == restEndsAt else { return }
                        let remaining = restEndsAt.timeIntervalSinceNow
                        if remaining <= 0 { break }
                        if let number = ATHLTHCoachSecondCountdown.dueNumber(
                            remaining: remaining, length: duration,
                            previousNumber: previousNumber
                        ) {
                            previousNumber = number
                            strengthCoach.speakCountdownSecond(
                                number, deadline: restEndsAt,
                                configuration: coachConfiguration
                            )
                        }
                        do { try await Task.sleep(for: .milliseconds(120)) }
                        catch { return }
                    }
                } else {
                    let countdownDelay = restEndsAt.timeIntervalSinceNow -
                        TimeInterval(countdownSeconds)
                    if countdownDelay > 0 {
                        do { try await Task.sleep(for: .seconds(countdownDelay)) }
                        catch { return }
                    }
                    guard !Task.isCancelled, strength.restEndsAt == restEndsAt else { return }
                    // A rest shorter than the warning gets no warning.
                    if countdownDelay > 0 && coachConfiguration.enabled && coachConfiguration.announceRestCountdown {
                        strengthCoach.speak(
                            english: "\(countdownSeconds) seconds left.",
                            norwegian: "\(countdownSeconds) sekunder igjen.",
                            configuration: coachConfiguration,
                            cueKind: .strengthRest
                        )
                    }
                }

                let finalDelay =
                    restEndsAt
                        .timeIntervalSinceNow

                if finalDelay > 0 {
                    try? await Task.sleep(
                        for:
                            .seconds(
                                finalDelay
                            )
                    )
                }

                guard !Task.isCancelled, !strength.isManuallyPaused,
                      strength.activeWorkout?.id == workout.id,
                      Date().timeIntervalSince(restEndsAt) <= 4,
                      strength.restEndsAt ==
                        restEndsAt
                else {
                    return
                }

                if configuration
                    .restCues
                    .hapticsEnabled {
                    UINotificationFeedbackGenerator()
                        .notificationOccurred(
                            .success
                        )
                }

                if coachConfiguration.enabled {
                    var englishParts:
                        [String] = []
                    var norwegianParts:
                        [String] = []

                    let after = scopedRest?.after ?? (
                        coachConfiguration.resolvedCountdownFromRest == nil
                            ? nil : (coachConfiguration.afterCountdownFromRest ?? .nextStep)
                    )
                    if after == nil
                        ? coachConfiguration.announceRestComplete
                        : after != .numbersOnly {
                        englishParts.append(
                            after == .shortAlert ? "Rest complete." :
                                strength.currentExerciseAllSetsCompleted
                                    && !announcedNext ? "Rest complete. Ready for the next exercise." :
                                      "Rest complete."
                        )
                        norwegianParts.append(
                            after == .shortAlert ? "Pausen er ferdig." :
                                strength.currentExerciseAllSetsCompleted
                                    && !announcedNext ? "Pausen er ferdig. Klar for neste øvelse." :
                                      "Pausen er ferdig."
                        )
                    }

                    if announcedNext && after != .numbersOnly && after != .shortAlert {
                        englishParts.append(strength.currentExerciseAllSetsCompleted
                            ? "Start the next exercise." : "Start the next set.")
                        norwegianParts.append(strength.currentExerciseAllSetsCompleted
                            ? "Start neste øvelse." : "Start neste sett.")
                    } else if after == nil || after == .nextStep {
                    if strength
                        .currentExerciseAllSetsCompleted {
                        if coachConfiguration
                            .announceNextExercise,
                           let nextExercise =
                                upcomingExerciseCoachPhrase() {
                            englishParts.append(
                                nextExercise.english
                            )
                            norwegianParts.append(
                                nextExercise.norwegian
                            )
                        }
                    } else if let nextSet =
                                nextSetCoachPhrase() {
                        englishParts.append(
                            nextSet.english
                        )
                        norwegianParts.append(
                            nextSet.norwegian
                        )
                    }

                    }
                    if !englishParts.isEmpty {
                        strengthCoach.speak(
                            english:
                                englishParts
                                    .joined(
                                        separator:
                                            " "
                                    ),
                            norwegian:
                                norwegianParts
                                    .joined(
                                        separator:
                                            " "
                                    ),
                            configuration:
                                coachConfiguration,
                            cueKind: .strengthRest
                        )
                    }
                    askCoachQuestions(.restEnd)
                }
            }
    }

    @MainActor
    private func scheduleStatusCoach() {
        statusCoachTask?.cancel()
        statusCoachTask = nil

        guard !strength.isManuallyPaused, let workout =
                strength.activeWorkout,
              workout.captureDevice ==
                .iPhone,
              let configuration =
                workout
                    .advancedConfiguration,
              configuration.audioCoach.enabled,
              configuration.audioCoach
                .announceWorkoutStatus
        else {
            return
        }

        let interval =
            max(
                configuration.audioCoach
                    .workoutStatusIntervalMinutes,
                5
            )

        statusCoachTask =
            Task { @MainActor in
                while !Task.isCancelled {
                    try? await Task.sleep(
                        for:
                            .seconds(
                                Double(
                                    interval *
                                    60
                                )
                            )
                    )

                    guard !Task.isCancelled, !strength.isManuallyPaused,
                          let active =
                            strength.activeWorkout,
                          active.id ==
                            workout.id
                    else {
                        return
                    }

                    let exerciseName =
                        strength
                            .currentExercise?
                            .exercise
                            .displayName ??
                        active.title
                    let totalSets =
                        active.exercises
                            .flatMap(\.sets)
                            .filter { $0.hybridPhaseKind == nil }
                            .count
                    let exercisePosition =
                        min(
                            strength
                                .currentExerciseIndex +
                            1,
                            max(
                                active
                                    .exercises
                                    .count,
                                1
                            )
                        )

                    var english =
                        ATHLTHLocalization.choose(english: "\(active.totalCompletedSets) of \(totalSets) sets complete. Current exercise: \(exerciseName).", norwegian: "\(active.totalCompletedSets) av \(totalSets) sett fullført. Øvelse nå: \(exerciseName).")
                    var norwegian =
                        "\(active.totalCompletedSets) av \(totalSets) sett fullført. Nåværende øvelse: \(exerciseName)."

                    if configuration
                        .audioCoach
                        .shouldAnnounceExerciseProgress {
                        english +=
                            " Exercise \(exercisePosition) of \(active.exercises.count)."
                        norwegian +=
                            " Øvelse \(exercisePosition) av \(active.exercises.count)."
                    }

                    strengthCoach.speak(
                        english: english,
                        norwegian:
                            norwegian,
                        configuration:
                            configuration.audioCoach
                    )
                }
            }
    }

    @MainActor
    private func finishWorkout() async {
        guard !finishInProgress,
              let workout =
                strength.activeWorkout
        else {
            return
        }

        finishInProgress = true
        finishRequestedAt = Date()

        switch workout.captureDevice {
        case .appleWatch:
            // A cached completed snapshot may predate this view. Only a
            // matching terminal proof can consume the original strength log.
            if finalizeWatchStrengthFromMirrorIfNeeded() {
                if strength.activeWorkout == nil {
                    dismiss()
                    ATHLTHWorkoutFinishNavigation.requestHome(ownerID: appSession.profile.userID)
                }
                return
            }

            let owner = appSession.profile.userID
            let workoutID = workout.id
            let startedAt = workout.startedAt
            let store = strength
            let mirror = workoutMirroring
            let connection = watchConnection
            let session = appSession
            let matches: @MainActor () -> Bool = {
                session.signedIn && session.profile.userID == owner &&
                    store.isLoaded(for: owner) && store.activeWorkout?.id == workoutID
            }
            guard matches() else {
                finishInProgress = false
                return
            }
            let endedAt = finishRequestedAt ?? Date()
            if watchLinkLooksLost(workout, now: endedAt) {
                // Apple Watch is not recording this session anymore. Saving
                // here is the only way Avslutt can close the log. The hours
                // it stayed open are not counted as training. A later
                // matching Watch result still attaches HealthKit metrics.
                connection.sendWorkoutCommand(.end, workoutID: workoutID, endedAt: endedAt)
                guard store.finishWatchOwnedLogAwaitingConfirmation(
                    confirmedWatchDuration: ATHLTHWatchOwnedStrengthPhoneFinishPolicy.confirmedDuration(
                        snapshot: mirror.snapshot,
                        workoutID: workoutID,
                        workoutStartedAt: startedAt
                    ),
                    now: endedAt
                ) else {
                    finishInProgress = false
                    watchFinishError = store.completionSaveError
                    return
                }
                session.endTrainingStatus()
                finishInProgress = false
                dismiss()
                ATHLTHWorkoutFinishNavigation.requestHome(ownerID: owner)
                return
            }

            mirror.beginBackgroundFinish(
                workoutID: workoutID,
                stillPending: matches,
                send: { [weak mirror] in
                    guard matches(), let mirror else { return }
                    if let snapshot = mirror.snapshot,
                       ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
                           snapshot: snapshot, workoutID: workoutID,
                           workoutStartedAt: startedAt
                       ) {
                        _ = mirror.sendCommand(.end)
                    }
                    connection.sendWorkoutCommand(.end, workoutID: workoutID, endedAt: endedAt)
                },
                onExhausted: { [weak mirror] in
                    guard matches() else { return }
                    let snapshot = mirror?.snapshot
                    let stillLive = ATHLTHWatchOwnedStrengthPhoneFinishPolicy.mirrorIsLive(
                        canRequestFinish: snapshot.map {
                            ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
                                snapshot: $0, workoutID: workoutID,
                                workoutStartedAt: startedAt
                            )
                        } ?? false,
                        capturedAt: snapshot?.capturedAt,
                        now: Date()
                    )
                    // A fresh running mirror is still the Watch's recording.
                    // Closing it here would throw away a result that is
                    // about to arrive. A mirror that went quiet is not.
                    guard !stillLive else { return }
                    guard store.finishWatchOwnedLogAwaitingConfirmation(
                        confirmedWatchDuration: ATHLTHWatchOwnedStrengthPhoneFinishPolicy.confirmedDuration(
                            snapshot: snapshot,
                            workoutID: workoutID,
                            workoutStartedAt: startedAt
                        )
                    ) else { return }
                    session.endTrainingStatus()
                }
            )
            finishInProgress = false
            mirror.minimizeWorkout()
            dismiss()
            ATHLTHWorkoutFinishNavigation.requestHome(ownerID: owner)

            return

        case .iPhone:
            let endDate = Date()

            guard appSession.signedIn,
                  strength.activeWorkout?.id == workout.id
            else {
                finishInProgress = false
                return
            }

            // Commit the ATHLTH log before returning Home. HealthKit export
            // remains owned by the app-level completion observer.
            guard strength.finish(
                healthKitWorkoutUUID: nil,
                duration: strength.elapsedSessionSeconds(
                    for: workout, at: endDate
                )
            ) else {
                finishInProgress = false
                watchFinishError = strength.completionSaveError
                return
            }

            speakFinishSummary(for: workout, endedAt: endDate)
            appSession.endTrainingStatus()
            finishInProgress = false
            dismiss()
            ATHLTHWorkoutFinishNavigation.requestHome(ownerID: appSession.profile.userID)
            // The app-level completion observer creates exactly one
            // HealthKit workout and backfills its UUID after durable save.
            // This view deliberately does not start another HKWorkoutBuilder.
        }
    }

    /// Asks the questions for this moment, one at a time. Stops as soon as
    /// the workout has moved on, so an old answer can never change a new set.
    @MainActor
    private func askCoachQuestions(_ moment: ATHLTHCoachQuestion.Moment, restEndsAt: Date? = nil) {
        // The view can schedule the same rest again. That must not cut off
        // a question that is waiting for an answer.
        let momentKey = "\(strength.activeWorkout?.id.uuidString ?? ""):\(moment.rawValue):\(strength.activeWorkout?.totalCompletedSets ?? 0):\(restEndsAt?.timeIntervalSince1970 ?? 0)"
        guard momentKey != coachQuestionMoment else { return }
        coachQuestionMoment = momentKey
        coachQuestionTask?.cancel()
        coachQuestionTask = nil
        let owner = appSession.profile.userID
        guard appSession.signedIn, !appSession.previewModeEnabled,
              ATHLTHCoachQuestionListener.isEnabled(owner: owner),
              ATHLTHMotionWorkoutDefault.asks(owner: owner),
              let workout = strength.activeWorkout, workout.captureDevice == .iPhone,
              let coach = workout.advancedConfiguration?.audioCoach, coach.enabled else { return }
        let all = motionQuestions(coach)
        // A rest has two moments: when it starts and halfway through.
        let moments: [ATHLTHCoachQuestion.Moment] = moment == .restStart ? [.restStart, .restHalfway] : [moment]
        guard all.contains(where: { moments.contains($0.moment) }) else { return }
        let sets = workout.totalCompletedSets
        let exerciseIndex = strength.currentExerciseIndex
        let halfway = restEndsAt.map { Date().addingTimeInterval($0.timeIntervalSinceNow / 2) }
        func valid() -> Bool {
            guard !Task.isCancelled, !strength.isManuallyPaused, !strengthCoach.speechPaused,
                  appSession.profile.userID == owner,
                  let current = strength.activeWorkout, current.id == workout.id,
                  current.totalCompletedSets == sets,
                  strength.currentExerciseIndex == exerciseIndex else { return false }
            return restEndsAt == nil || strength.restEndsAt == restEndsAt
        }
        let hold = UUID()
        strength.autoContinueHold = hold
        coachQuestionTask = Task { @MainActor in
            defer { if strength.autoContinueHold == hold { strength.autoContinueHold = nil } }
            for stage in moments {
                if stage == .restHalfway, all.contains(where: { $0.moment == .restHalfway }) {
                    let delay = halfway?.timeIntervalSinceNow ?? 0
                    if delay > 0 {
                        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                    }
                }
                for question in all where question.moment == stage {
                    let key = "\(workout.id):\(question.id):\(sets):\(exerciseIndex)"
                    guard !askedCoachQuestions.contains(key),
                          await waitForQuietCoach(valid: valid), await ATHLTHMotionMusic.canAsk(question),
                          let calibration = ATHLTHCoachQuestionListener.calibration(owner: owner)
                    else { continue }
                    askedCoachQuestions.insert(key)
                    let reps = strength.activeWorkout?.exercises.flatMap(\.sets)
                        .filter(\.isCompleted)
                        .max(by: { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) })?
                        .completedReps
                    let text = question.spokenText(reps: reps)
                    strengthCoach.speak(english: text, norwegian: text, configuration: coach,
                                        cueKind: .strengthRest, rememberForReplay: false)
                    guard await waitForQuietCoach(valid: valid),
                          let answer = await ATHLTHCoachQuestionListener.listen(
                              window: calibration.responseWindow(), valid: valid),
                          valid() else { continue }
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    // "No" to "ready?" keeps the pause until the athlete taps.
                    if answer == .no, question.yes.action == .startNext {
                        strength.stopAutoContinueForThisRest()
                    }
                    react(answer == .yes ? question.yes : question.no, coach: coach)
                    if !valid() { return }
                }
            }
        }
    }

    /// The questions of this workout and the ones asked in every workout.
    private func motionQuestions(_ coach: StrengthAudioCoachConfiguration) -> [ATHLTHCoachQuestion] {
        ATHLTHMotionQuestions.active(for: .strength, workout: coach.coachQuestions,
                                     everyWorkout: ATHLTHCoachQuestionListener.everyWorkoutQuestions)
    }

    /// Changes when another set begins, so the question about the last one stops.
    private var setInProgress: String? {
        guard let workout = strength.activeWorkout, workout.captureDevice == .iPhone,
              !strength.isResting, !strength.isManuallyPaused,
              let set = strength.currentSet, !set.isResolved, set.resolvedTargetKind == .reps else { return nil }
        let started = strength.currentSetEffortClock?.startedAt.timeIntervalSince1970 ?? 0
        return "\(workout.id):\(set.id):\(started)"
    }

    /// Asks whether the set is done, so it can be logged without the phone.
    /// Only a clear yes to that question logs it.
    @MainActor
    private func askWhenSetIsDone() {
        setDoneTask?.cancel()
        setDoneTask = nil
        let owner = appSession.profile.userID
        guard let inProgress = setInProgress,
              appSession.signedIn, !appSession.previewModeEnabled,
              ATHLTHCoachQuestionListener.isEnabled(owner: owner),
              ATHLTHMotionWorkoutDefault.asks(owner: owner),
              let set = strength.currentSet,
              let coach = strength.activeWorkout?.advancedConfiguration?.audioCoach, coach.enabled,
              let question = motionQuestions(coach).first(where: { $0.moment == .setDone }) else { return }
        let delay = ATHLTHSetDonePolicy.firstQuestion(
            reps: strength.draftReps, bothSides: set.perSide == true,
            tempoSeconds: ATHLTHRepMotionTempoTarget.seconds(set.plannedTempo),
            startedByAthlete: strength.currentSetEffortClock != nil
        )
        func valid() -> Bool {
            !Task.isCancelled && setInProgress == inProgress && !strengthCoach.speechPaused
                && appSession.profile.userID == owner
        }
        setDoneTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            for _ in 0..<ATHLTHSetDonePolicy.attempts {
                guard await waitForQuietCoach(valid: valid),
                      let calibration = ATHLTHCoachQuestionListener.calibration(owner: owner) else { return }
                let text = question.spokenText(reps: strength.draftReps)
                strengthCoach.speak(english: text, norwegian: text, configuration: coach,
                                    cueKind: .strengthSet, rememberForReplay: false)
                if await waitForQuietCoach(valid: valid),
                   let answer = await ATHLTHCoachQuestionListener.listen(
                       window: calibration.responseWindow(), valid: valid), valid() {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    let reaction = answer == .yes ? question.yes : question.no
                    if reaction.action == .nothing {
                        strengthCoach.speak(english: "Okay.", norwegian: "Greit.", configuration: coach,
                                            cueKind: .strengthSet, rememberForReplay: false)
                    } else {
                        react(reaction, coach: coach)
                    }
                }
                guard valid() else { return }
                do { try await Task.sleep(for: .seconds(ATHLTHSetDonePolicy.asksAgainAfter)) } catch { return }
            }
        }
    }

    @MainActor
    private func waitForQuietCoach(valid: @MainActor () -> Bool) async -> Bool {
        do { try await Task.sleep(for: .milliseconds(600)) } catch { return false }
        for _ in 0..<200 {
            guard valid() else { return false }
            if !strengthCoach.isBusy { return true }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
        }
        return false
    }

    @MainActor
    private func react(_ reaction: ATHLTHCoachQuestion.Reaction, coach: StrengthAudioCoachConfiguration) {
        func say(_ english: String, _ norwegian: String) {
            strengthCoach.speak(english: english, norwegian: norwegian, configuration: coach,
                                cueKind: .strengthRest, rememberForReplay: false)
        }
        switch reaction.action {
        case .nothing:
            break
        case .say:
            if let message = reaction.message, !message.isEmpty { say(message, message) }
        case .completeSet:
            guard !strength.isResting, strength.currentSet?.isResolved == false else { return }
            strength.completeCurrentDraftSet()
            // Usually the finished set or the rest is announced anyway.
            if !strength.isResting && !coach.announceSetComplete { say("Logged.", "Registrert.") }
        case .readStatus:
            guard let workout = strength.activeWorkout else { return }
            func status(_ norwegian: Bool) -> String {
                ATHLTHStrengthCoachStatusMessage.make(
                    completedSets: workout.totalCompletedSets,
                    totalSets: workout.exercises.reduce(0) { $0 + $1.sets.count },
                    exerciseName: strength.currentExercise?.exercise.displayName,
                    restEndsAt: strength.restEndsAt, norwegian: norwegian)
            }
            say(status(false), status(true))
        case .startMusic, .stopMusic, .nextSong:
            ATHLTHMotionMusic.perform(reaction.action)
        case .quiet:
            say("Okay, I will be quiet.", "Greit, da er jeg stille.")
            Task { @MainActor in
                _ = await waitForQuietCoach(valid: { strength.activeWorkout != nil })
                strengthCoach.setSpeechPaused(true)
            }
        case .addRest:
            guard strength.isResting else { return }
            strength.addRest(seconds: 30)
        case .readAllExercises:
            let names = strength.activeWorkout?.exercises.map(\.exercise.displayName) ?? []
            guard !names.isEmpty else { return }
            let list = names.joined(separator: ", ")
            say("Your exercises: \(list).", "Øvelsene dine: \(list).")
        case .readNextExercise:
            if let phrase = upcomingExerciseCoachPhrase() ?? nextSetCoachPhrase() {
                say(phrase.english, phrase.norwegian)
            }
        case .startNext:
            if strength.currentExerciseAllSetsCompleted {
                guard strength.hasNextExercise else { return }
                guard !strength.advanceHeldForPartner else {
                    say("Waiting for your training partner.", "Venter på treningspartneren.")
                    return
                }
                strength.moveToNextExercise()
            }
            if strength.isResting { _ = strength.skipRest() }
            if strength.currentSet?.resolvedTargetKind == .time {
                strength.startOrResumeTimedSet()
            } else {
                strength.startCurrentSetEffort()
            }
        }
    }

    @MainActor
    private func speakFinishSummary(for workout: StrengthWorkoutLog, endedAt: Date) {
        guard let coach = workout.advancedConfiguration?.audioCoach,
              coach.enabled, coach.announceFinishSummary ?? true,
              !strengthCoach.speechPaused else { return }
        let sets = workout.totalCompletedSets
        let minutes = max(1, Int(strength.elapsedSessionSeconds(for: workout, at: endedAt) / 60))
        var english = "Workout complete."
        var norwegian = "Økten er ferdig."
        if sets > 0 {
            english += " \(sets) \(sets == 1 ? "set" : "sets") in \(minutes) \(minutes == 1 ? "minute" : "minutes")."
            norwegian += " \(sets) sett på \(minutes) \(minutes == 1 ? "minutt" : "minutter")."
        }
        // This screen closes at once and stops its own speaker.
        StrengthAudioCoachSpeaker.afterWorkout.speak(
            english: english, norwegian: norwegian, configuration: coach
        )
    }

    @MainActor
    @discardableResult
    private func finalizeWatchStrengthFromMirrorIfNeeded() -> Bool {
        guard appSession.signedIn,
              strength.isLoaded(for: appSession.profile.userID),
              let workout = strength.activeWorkout,
              workout.captureDevice == .appleWatch,
              let snapshot =
                workoutMirroring.snapshot,
              ATHLTHWorkoutMirrorContinuity.canFinishStrength(
                  snapshot: snapshot,
                  workoutID: workout.id,
                  workoutStartedAt: workout.startedAt
              )
        else {
            // Watch's completed status is NOT proof for this strength
            // workout when it belongs to another ATHLTH session.
            return false
        }

        watchFinishError = nil
        finishInProgress = false

        // The mirrored completed state is authoritative proof that the Watch
        // session ended. Finish the local strength log immediately so the UI
        // never gets stuck waiting for WCSession delivery. The later
        // WatchWorkoutResult attaches the HealthKit UUID and final metrics.
        guard strength.finish(
            healthKitWorkoutUUID: nil,
            duration:
                snapshot.confirmedActiveDuration,
            activeCalories:
                snapshot.activeCalories,
            averageHeartRate:
                snapshot.averageHeartRate,
            maxHeartRate:
                snapshot.maxHeartRate
        ) else {
            watchFinishError = strength.completionSaveError
            return true
        }
        appSession.endTrainingStatus()
        return true
    }

    private func strengthLiveTopSummary(_ workout: StrengthWorkoutLog) -> String {
        ATHLTHLocalization.choose(
            english: "\(workout.exercises.count) exercises · \(workout.totalCompletedSets) sets",
            norwegian: "\(workout.exercises.count) øvelser · \(workout.totalCompletedSets) sett"
        )
    }

    /// Reuse the detailed strength review for the pending and saved result.
    @inline(never)
    private func awaitingWatchFinishPreview(_ workout: StrengthWorkoutLog) -> some View {
        strengthResultCard(workout, awaitingWatch: true)
            .accessibilityIdentifier("athlth-watch-finish-pending-summary")
    }

    private func editableSourceTemplate(for workout: StrengthWorkoutLog) -> PlannedSession? {
        guard let id = workout.sourceWorkoutTemplateID ?? workout.plannedSessionID,
              let source = appSession.savedWorkoutTemplates.first(where: { $0.id == id }),
              source.kind == .strength else { return nil }
        if source.workoutBlocks?.isEmpty == false { return updatedBlocks(source, from: workout) == nil ? nil : source }
        guard workout.exercises.allSatisfy({ $0.groupID == nil && $0.isEmbeddedRunningInterval != true })
        else { return nil }
        return source
    }

    /// For workouts from the builder. Nil when there is nothing to update.
    private func updatedBlocks(_ source: PlannedSession, from workout: StrengthWorkoutLog) -> [WorkoutTemplateBlock]? {
        let blocks = source.resolvedWorkoutBlocks
        // The workout starts from the older list when both exist without a group.
        guard source.exercises.isEmpty || blocks.contains(where: { $0.groupKind?.isStrengthGroup == true }),
              let updated = ATHLTHLiveWorkoutPlanUpdate.blocks(blocks, from: workout),
              !ATHLTHLiveWorkoutPlanUpdate.sameRecipe(blocks, updated) else { return nil }
        return updated
    }

    private func sourceChanges(_ source: PlannedSession, workout: StrengthWorkoutLog) -> String {
        var planned: [(id: UUID?, sets: Int)] = []
        if source.workoutBlocks?.isEmpty == false {
            for block in source.resolvedWorkoutBlocks.sorted(by: { $0.sequence < $1.sequence }) where block.kind == .exercise {
                planned.append((id: block.exerciseID, sets: block.setCount ?? 1))
            }
        } else {
            for exercise in source.exercises {
                planned.append((id: exercise.exerciseID ?? exercise.id, sets: exercise.resolvedSetTargets.count))
            }
        }
        return ATHLTHLiveWorkoutPlanUpdate.summary(planned: planned, workout: workout)
    }

    private func updateSourceTemplate(from workout: StrengthWorkoutLog) -> Bool {
        guard var source = editableSourceTemplate(for: workout) else { return false }
        if source.workoutBlocks?.isEmpty == false {
            guard let updated = updatedBlocks(source, from: workout) else { return false }
            source.workoutBlocks = updated
            return appSession.updateSavedWorkoutTemplate(source, id: source.id)
        }
        let original = source.exercises
        source.exercises = workout.exercises.compactMap { exercise in
            let sets = exercise.sets.filter { $0.skippedAt == nil }
            guard let first = sets.first else { return nil }
            var planned = original.first(where: { $0.id == exercise.plannedExerciseID }) ??
                PlannedExercise(id: UUID(), exerciseID: exercise.exercise.libraryExerciseID,
                    embeddedExercise: exercise.exercise, sets: sets.count, reps: first.plannedReps,
                    targetWeightKilograms: first.plannedWeightKilograms, targetRPE: first.plannedRPE,
                    restSeconds: first.restSeconds, notes: nil)
            planned.exerciseID = exercise.exercise.libraryExerciseID
            planned.embeddedExercise = exercise.exercise
            planned.sets = sets.count
            planned.reps = first.plannedReps
            planned.targetWeightKilograms = first.plannedWeightKilograms
            planned.targetRPE = first.plannedRPE
            planned.targetRIR = first.plannedRIR
            planned.restSeconds = exercise.restSecondsOverride ?? first.restSeconds
            planned.targetKind = first.resolvedTargetKind
            planned.targetDurationSeconds = first.plannedDurationSeconds
            planned.loadKind = first.resolvedLoadKind
            planned.targetResistanceLevel = first.plannedResistanceLevel
            planned.setTargets = sets.map { set in
                PlannedExerciseSetTarget(reps: set.plannedReps, durationSeconds: set.plannedDurationSeconds,
                    weightKilograms: set.plannedWeightKilograms, resistanceLevel: set.plannedResistanceLevel,
                    restSeconds: exercise.restSecondsOverride ?? set.restSeconds, targetRPE: set.plannedRPE,
                    targetRIR: set.plannedRIR, isWarmUp: set.isWarmUp, setType: set.plannedSetType,
                    tempo: set.plannedTempo, notes: set.plannedNote)
            }
            return planned
        }
        guard !source.exercises.isEmpty else { return false }
        return appSession.updateSavedWorkoutTemplate(source, id: source.id)
    }

    private func usesSimplePresentation(_ workout: StrengthWorkoutLog) -> Bool {
        workout.simplePresentation ?? (workout.trackingMode == .simple ||
            !settings.resolvedAdvancedSetup(for: .strength))
    }

    @inline(never)
    private func strengthResultCard(
        _ workout: StrengthWorkoutLog, awaitingWatch: Bool
    ) -> some View {
        let simple = usesSimplePresentation(workout)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label(
                    awaitingWatch
                        ? ATHLTHLocalization.choose(english: "Workout summary", norwegian: "Øktoppsummering")
                        : ATHLTHLocalization.choose(english: "Workout completed", norwegian: "Økt fullført"),
                    systemImage: awaitingWatch ? "list.bullet.rectangle" : "checkmark.seal.fill"
                )
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(workout.title)
                    .font(.title.bold())
                    .foregroundStyle(ATHLTHTrainDesign.ink)

                if awaitingWatch {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(ATHLTHLocalization.choose(
                            english: "Waiting for Apple Watch to confirm the end. Your recorded sets are preserved.",
                            norwegian: "Venter på bekreftelse fra Apple Watch. De registrerte settene er bevart."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }

                Divider()
                focusedWorkoutSummaryMetricGrid(
                    workout, metrics: SummaryStaticMetrics(workout),
                    at: workout.endedAt ?? finishRequestedAt ?? Date()
                )
                HStack(spacing: 12) {
                    finishMetric(
                        title: ATHLTHLocalization.choose(english: "Completed sets", norwegian: "Fullførte sett"),
                        value: "\(workout.totalCompletedSets)", symbol: "dumbbell"
                    )
                    finishMetric(
                        title: ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"),
                        value: "\(workout.exercises.filter { $0.sets.contains(where: \.isCompleted) }.count)",
                        symbol: "list.bullet"
                    )
                }

                if let calories = workout.healthMetrics.activeCalories, calories.isFinite {
                    finishMetric(title: ATHLTHLocalization.choose(english: "Active calories", norwegian: "Aktive kalorier"),
                                 value: String(format: "%.0f kcal", calories), symbol: "flame")
                }
                if let average = workout.healthMetrics.averageHeartRate, average.isFinite {
                    finishMetric(title: ATHLTHLocalization.choose(english: "Average heart rate", norwegian: "Snittpuls"),
                                 value: String(format: "%.0f bpm", average), symbol: "heart")
                }
                if let maximum = workout.healthMetrics.maxHeartRate, maximum.isFinite {
                    finishMetric(title: ATHLTHLocalization.choose(english: "Max heart rate", norwegian: "Makspuls"),
                                 value: String(format: "%.0f bpm", maximum), symbol: "heart.fill")
                }

                Divider()
                if simple {
                    DisclosureGroup(ATHLTHLocalization.choose(
                        english: "Detailed workout results", norwegian: "Detaljer om økten")) {
                        VStack(alignment: .leading, spacing: 14) {
                            focusedWorkoutPRSummary(workout)
                            focusedWorkoutSegmentResults(workout)
                            focusedStrengthModeSummary(workout)
                            focusedWorkoutRestSummary(workout)
                            focusedWorkoutExerciseReview(workout, readOnly: true)
                        }
                        .padding(.top, 10)
                    }
                    .tint(ATHLTHPlanDesign.accentInk)
                    .accessibilityIdentifier("athlth-simple-strength-result-details")
                } else {
                    focusedWorkoutPRSummary(workout)
                    focusedWorkoutSegmentResults(workout)
                    focusedStrengthModeSummary(workout)
                    focusedWorkoutRestSummary(workout)
                    focusedWorkoutExerciseReview(workout, readOnly: true)
                }

                if !awaitingWatch {
                    if let finishedAt = workout.endedAt {
                        ATHLTHPostWorkoutFeedbackCard(workoutID: workout.id, finishedAt: finishedAt, startedAt: workout.startedAt)
                    }
                    if templateUpdated {
                        Label(ATHLTHLocalization.choose(english: "The saved workout is updated", norwegian: "Den lagrede økten er oppdatert"),
                              systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    } else if let source = editableSourceTemplate(for: workout) {
                        let changes = sourceChanges(source, workout: workout)
                        VStack(alignment: .leading, spacing: 10) {
                            if !changes.isEmpty {
                                Text(ATHLTHLocalization.choose(english: "Keep the changes for next time?",
                                                               norwegian: "Beholde endringene til neste gang?"))
                                    .font(.headline)
                                Text(ATHLTHLocalization.choose(english: "You changed: ", norwegian: "Du endret: ") + changes)
                                    .font(.subheadline)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Button {
                                confirmingTemplateUpdate = true
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Update the saved workout", norwegian: "Oppdater den lagrede økten"),
                                      systemImage: "square.and.arrow.down")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    Button {
                        dismiss()
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"))
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHPlanDesign.accentInk)
                }
            }
            .padding(18)
            .athlthTrainPaper()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .scrollIndicators(.hidden)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .confirmationDialog(ATHLTHLocalization.choose(english: "Update the saved workout?", norwegian: "Oppdatere lagret treningsøkt?"),
                            isPresented: $confirmingTemplateUpdate, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Update workout", norwegian: "Oppdater treningsøkt")) {
                templateUpdated = updateSourceTemplate(from: workout)
            }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Only the saved template's planned targets and exercise order are updated. Recorded history is unchanged.",
                norwegian: "Kun planlagte mål og øvelsesrekkefølge i den lagrede økten oppdateres. Registrert historikk endres ikke."
            ))
        }
    }

    @ViewBuilder
    private var strengthFinishConfirmationSheet: some View {
        if let workout = strength.activeWorkout {
            let plannedSetCount = workout.exercises.reduce(0) {
                $0 + $1.sets.filter { $0.hybridPhaseKind == nil }.count
                    + ($1.skippedPlannedSetCount ?? 0)
            }
            let completedSetCount = min(max(workout.totalCompletedSets, 0),
                                        max(plannedSetCount, 0))
            let remainingSets = max(plannedSetCount - completedSetCount, 0)
            let previewSeconds = finishPreviewSeconds(workout)
            ATHLTHWorkoutFinishSheet(
                metrics: [
                    ATHLTHWorkoutFinishMetric(
                        title: ATHLTHLocalization.choose(
                            english: "Elapsed", norwegian: "Varighet"
                        ),
                        value: "\(max(Int(previewSeconds / 60), 0)) min",
                        symbol: "clock"
                    ),
                    ATHLTHWorkoutFinishMetric(
                        title: ATHLTHLocalization.choose(
                            english: "Sets completed", norwegian: "Fullførte sett"
                        ),
                        value: "\(completedSetCount) / \(plannedSetCount)",
                        symbol: "dumbbell"
                    )
                ],
                progress: plannedSetCount > 0
                    ? Double(completedSetCount) / Double(plannedSetCount) : 0,
                remainingWarning: remainingSets > 0
                    ? ATHLTHLocalization.choose(
                        english: "\(remainingSets) sets remain. You can still save the session as it is.",
                        norwegian: "\(remainingSets) sett gjenstår. Du kan likevel lagre økten slik den er."
                    ) : nil,
                saveExplanation: finishSaveExplanation(for: workout),
                saving: finishInProgress,
                onFinish: {
                    guard !finishInProgress else { return }
                    showingFinishConfirmation = false
                    Task { await finishWorkout() }
                },
                onContinue: {
                    showingFinishConfirmation = false
                },
                simpleMode: usesSimplePresentation(workout),
                elapsedSeconds: previewSeconds,
                onDiscard: canDiscardActiveStrength(workout) ? {
                    guard !finishInProgress, strength.activeWorkout?.id == workout.id,
                          canDiscardActiveStrength(workout) else { return }
                    showingFinishConfirmation = false
                    if workout.captureDevice == .iPhone {
                        strength.discardActiveWorkout()
                    } else {
                        // Wait for the Watch's exact no-save receipt before
                        // discarding the corresponding iPhone exercise log.
                        if workoutMirroring.snapshot?.universalWorkoutID == workout.id {
                            _ = workoutMirroring.sendCommand(.discardShort)
                        }
                        watchConnection.sendWorkoutCommand(.discardShort, workoutID: workout.id)
                    }
                } : nil
            )
        }
    }

    private func canDiscardActiveStrength(_ workout: StrengthWorkoutLog) -> Bool {
        guard social.recordingWorkoutSessionID == nil else { return false }
        if workout.captureDevice == .iPhone { return true }
        guard workout.relayRequestID == nil,
              let snapshot = workoutMirroring.snapshot,
              ATHLTHWorkoutMirrorContinuity.canRequestShortDiscard(snapshot: snapshot),
              (snapshot.universalWorkoutID == nil || snapshot.universalWorkoutID == workout.id),
              snapshot.strengthWorkoutID == workout.id else { return false }
        return ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
            snapshot: snapshot, workoutID: workout.id, workoutStartedAt: workout.startedAt
        )
    }

    /// A Watch-owned log with no fresh mirror, after the normal connection
    /// window, is no longer a live recording.
    private func watchLinkLooksLost(_ workout: StrengthWorkoutLog, now: Date = Date()) -> Bool {
        guard workout.captureDevice == .appleWatch,
              !watchMirrorIsLive(workout, now: now),
              now.timeIntervalSince(workout.startedAt) >
                ATHLTHWatchOwnedStrengthPhoneFinishPolicy.staleMirrorAfter
        else { return false }
        return now.timeIntervalSince(workout.startedAt).isFinite
    }

    private func watchMirrorIsLive(_ workout: StrengthWorkoutLog, now: Date = Date()) -> Bool {
        guard let snapshot = workoutMirroring.snapshot else { return false }
        return ATHLTHWatchOwnedStrengthPhoneFinishPolicy.mirrorIsLive(
            canRequestFinish: ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
                snapshot: snapshot,
                workoutID: workout.id,
                workoutStartedAt: workout.startedAt
            ),
            capturedAt: snapshot.capturedAt,
            now: now
        )
    }

    /// The finish sheet must show the duration that will actually be saved.
    /// An open Watch log with no live mirror is not a day of training.
    private func finishPreviewSeconds(_ workout: StrengthWorkoutLog, now: Date = Date()) -> TimeInterval {
        guard workout.captureDevice == .appleWatch,
              watchLinkLooksLost(workout, now: now) else {
            return strength.elapsedSessionSeconds(for: workout, at: now)
        }
        let lastSet = workout.exercises.flatMap(\.sets).compactMap(\.completedAt).max()
        return ATHLTHWatchOwnedStrengthPhoneFinishPolicy.savedActiveDuration(
            startedAt: workout.startedAt,
            now: now,
            lastSetCompletedAt: lastSet,
            confirmedWatchDuration: ATHLTHWatchOwnedStrengthPhoneFinishPolicy.confirmedDuration(
                snapshot: workoutMirroring.snapshot,
                workoutID: workout.id,
                workoutStartedAt: workout.startedAt
            )
        )
    }

    private func finishMetric(title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(ATHLTHTrainDesign.secondary)
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTrainDesign.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finishSaveExplanation(for workout: StrengthWorkoutLog) -> String {
        switch workout.captureDevice {
        case .appleWatch:
            if watchLinkLooksLost(workout) {
                return ATHLTHLocalization.choose(
                    english: "Apple Watch is no longer recording this workout. ATHLTH saves it now. Heart rate and calories are added if the Watch sends them later.",
                    norwegian: "Apple Watch registrerer ikke lenger denne økten. ATHLTH lagrer den nå. Puls og kalorier legges til hvis klokken sender dem senere."
                )
            }
            return ATHLTHLocalization.choose(
                english: "Apple Watch will finish the recording. ATHLTH will update the workout when the Watch confirms it.",
                norwegian: "Apple Watch avslutter registreringen. ATHLTH oppdaterer økten når klokken bekrefter avslutningen."
            )
        case .iPhone:
            return health.canWriteWorkouts
                ? ATHLTHLocalization.choose(
                    english: "Your workout is saved in ATHLTH and also sent to Apple Health when available.",
                    norwegian: "Økten lagres i ATHLTH og sendes også til Apple Health når det er tilgjengelig."
                )
                : ATHLTHLocalization.choose(
                    english: "Your workout is saved in ATHLTH. Apple Health requires write permission.",
                    norwegian: "Økten lagres i ATHLTH. Apple Health krever skrivetilgang."
                )
        }
    }

    /// A grouped workout retains real completed-set evidence rather than
    /// inferring rounds from a plan or treating omitted sets as performance.
    @ViewBuilder
    private func focusedStrengthModeSummary(_ workout: StrengthWorkoutLog) -> some View {
        let grouped = workout.exercises.compactMap(\.groupID)
        let groupIDs = Array(Set(grouped)).sorted { $0.uuidString < $1.uuidString }
        if !groupIDs.isEmpty {
            ATHLTHPlanSurface(density: .compact) {
                VStack(alignment: .leading, spacing: 11) {
                    Label(ATHLTHLocalization.choose(
                        english: "Training modes", norwegian: "Treningsmoduser"
                    ), systemImage: "checkmark.seal")
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)

                    ForEach(groupIDs, id: \.self) { id in
                        let stations = workout.exercises.filter { $0.groupID == id }
                        let actualSets = stations.flatMap(\.sets).filter(\.isCompleted).count
                        let actualReps = stations.flatMap(\.sets)
                            .filter(\.isCompleted)
                            .compactMap(\.repetitionsBothSides).reduce(0, +)
                        let fullRounds = stations.map {
                            $0.sets.filter(\.isCompleted).count
                        }.min() ?? 0
                        let style = stations.first?.groupStyle
                        let executed = stations.flatMap(\.sets).filter(\.isCompleted)
                        let volume = executed.reduce(0) { $0 + $1.volumeKilograms }
                        let skipped = stations.reduce(0) {
                            $0 + ($1.skippedPlannedSetCount ?? 0)
                        }
                        let partialStations = max(0,
                            actualSets - fullRounds * stations.count
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(style?.title ?? ATHLTHLocalization.choose(
                                    english: "Group", norwegian: "Gruppe"
                                ))
                                .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(fullRounds) " + ATHLTHLocalization.choose(
                                    english: "full rounds", norwegian: "hele runder"
                                ))
                                .font(.caption.weight(.medium))
                            }
                            Text("\(actualSets) " + ATHLTHLocalization.choose(
                                english: "completed efforts", norwegian: "fullførte sett"
                            ) + " · \(actualReps) " + ATHLTHLocalization.choose(
                                english: "actual reps", norwegian: "faktiske repetisjoner"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            Text(String(format: "%.0f kg", volume) + " · " +
                                 ATHLTHLocalization.choose(
                                    english: "recorded training volume",
                                    norwegian: "registrert treningsvolum"
                                 ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            if style == .amrap && partialStations > 0 {
                                Text("\(partialStations) " + ATHLTHLocalization.choose(
                                    english: "additional stations in an unfinished round",
                                    norwegian: "ekstra stasjoner i en ufullført runde"
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            if style == .emom {
                                Text("\(skipped) " + ATHLTHLocalization.choose(
                                    english: "missed minute slots",
                                    norwegian: "minuttvinduer hoppet over"
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            if style == .dropSet {
                                let drops = executed.compactMap { set -> String? in
                                    guard let weight = set.completedWeightKilograms,
                                          let reps = set.resolvedCompletedReps
                                    else { return nil }
                                    return String(format: "%.1f kg × %d", weight, reps)
                                }
                                if !drops.isEmpty {
                                    Text(drops.joined(separator: " → "))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                }
                            }
                        }
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                }
            }
        }
    }

    /// Premium, light mode guidance stays above the exercise and fixed
    /// set controls. It never obscures the rep/weight entry or Watch state.
    private func focusedStrengthModeCard(
        workout: StrengthWorkoutLog,
        exercise: StrengthExerciseLog
    ) -> some View {
        let kind = exercise.groupStyle ?? .superset
        let group = workout.exercises.filter { $0.groupID == exercise.groupID }
        let station = group.firstIndex(where: { $0.id == exercise.id }) ?? 0
        return ATHLTHPlanSurface(density: .compact) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: kind == .dropSet ? "arrow.down.right"
                          : kind == .emom ? "clock.arrow.circlepath"
                          : kind == .amrap ? "timer" : "square.stack.3d.up")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Text(kind.title)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer(minLength: 4)
                    if kind != .amrap && kind != .dropSet {
                        Text("\(strength.currentSetIndex + 1)/\(exercise.sets.count)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                if kind == .emom || kind == .amrap {
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        let remaining = ATHLTHStrengthModeClockPolicy.remainingSeconds(
                            modeRaw: kind.rawValue,
                            startedAt: exercise.groupStartedAt,
                            clockSeconds: exercise.groupClockSeconds,
                            roundIndex: strength.currentSetIndex,
                            stationIndex: station,
                            stationCount: group.count,
                            at: timeline.date
                        )
                        let allowed = ATHLTHStrengthModeClockPolicy.permitsCompletion(
                            modeRaw: kind.rawValue,
                            startedAt: exercise.groupStartedAt,
                            clockSeconds: exercise.groupClockSeconds,
                            roundIndex: strength.currentSetIndex,
                            stationIndex: station,
                            stationCount: group.count,
                            at: timeline.date
                        )
                        HStack(alignment: .firstTextBaseline) {
                            Text(remaining.map {
                                let seconds = max(0, Int(ceil($0)))
                                return String(format: "%02d:%02d",
                                              seconds / 60, seconds % 60)
                            } ?? "–")
                                .font(.system(size: 38, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Spacer()
                            Text(kind == .amrap && remaining == 0
                                 ? ATHLTHLocalization.choose(
                                    english: "Time's up · review the workout",
                                    norwegian: "Tiden er ute · se over økten"
                                 )
                                 : kind == .emom && !allowed
                                 ? ATHLTHLocalization.choose(
                                    english: "Wait for your minute or skip a missed station",
                                    norwegian: "Vent på ditt minutt eller hopp over en stasjon"
                                 )
                                 : ATHLTHLocalization.choose(
                                    english: "Active work window", norwegian: "Aktivt arbeidsvindu"
                                 ))
                                .font(.caption.weight(.medium))
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        .onChange(of: timeline.date) { _, instant in
                            if kind == .emom {
                                _ = strength.reconcileCurrentEMOM(at: instant)
                            }
                        }
                    }
                } else {
                    HStack {
                        Text(ATHLTHLocalization.choose(
                            english: "Station", norwegian: "Stasjon"
                        ) + " \(station + 1)/\(max(group.count, 1))")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text(kind == .dropSet
                             ? ATHLTHLocalization.choose(
                                english: "Reduce load · no rest",
                                norwegian: "Reduser vekt · ingen pause"
                             )
                             : ATHLTHLocalization.choose(
                                english: "Next station follows", norwegian: "Neste stasjon følger"
                             ))
                            .font(.caption)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }

                if let next = strength.nextPendingExercise,
                   next.groupID == exercise.groupID {
                    Label(ATHLTHLocalization.choose(
                        english: "Next: \(next.exercise.displayName)",
                        norwegian: "Neste: \(next.exercise.displayName)"
                    ), systemImage: "arrow.right")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
        }
    }

    @ViewBuilder
    @inline(never)
    private func focusedStrengthContent(
        workout: StrengthWorkoutLog,
        exercise: StrengthExerciseLog
    ) -> some View {
        let workoutComplete =
            workout.exercises
                .allSatisfy {
                    $0.isCompleted
                }

        VStack(spacing: 14) {
            focusedWorkoutStatus(
                workout
            )

            if exercise.groupStyle != nil {
                focusedStrengthModeCard(workout: workout, exercise: exercise)
            }

            if workoutComplete {
                focusedBetweenExerciseRestCard(workout)
            }

            if strength.isFreeTrainingBetweenExercises {
                ATHLTHPlanSurface(density: .compact) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Free strength training",
                            norwegian: "Fri styrketrening"
                        ),
                        systemImage: "figure.strengthtraining.traditional"
                    )
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(ATHLTHLocalization.choose(
                        english: "The workout stays active. Add an exercise whenever you're ready.",
                        norwegian: "Økten fortsetter uten valgt øvelse. Legg til en øvelse når du er klar."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Button {
                        showingExerciseLibrary = true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Add exercise",
                                norwegian: "Legg til øvelse"
                            ),
                            systemImage: "plus"
                        )
                        .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHPlanDesign.accentInk)
                }
            } else if workoutComplete &&
                showingWorkoutReview {
                focusedWorkoutCompletionHero(
                    workout
                )

                focusedWorkoutPRSummary(
                    workout
                )

                focusedWorkoutSummaryMetrics(
                    workout
                )

                focusedWorkoutSegmentResults(workout)
                focusedStrengthModeSummary(workout)

                focusedWorkoutRestSummary(
                    workout
                )

                focusedWorkoutExerciseReview(
                    workout
                )


                // One unmistakable primary action, then three equal-width
                // secondary choices. All options keep the ongoing workout
                // active unless the athlete confirms "Finish workout".
                VStack(spacing: 10) {
                    Button {
                        showingFinishConfirmation = true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Finish workout",
                                norwegian: "Avslutt økten"
                            ),
                            systemImage: "flag.checkered"
                        )
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(
                            LinearGradient(
                                colors: [
                                    ATHLTHTheme.accentDeep,
                                    ATHLTHPlanDesign.accentInk
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: RoundedRectangle(
                                cornerRadius: 18, style: .continuous
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(ATHLTHLocalization.choose(
                        english: "Review and confirm before ending this workout.",
                        norwegian: "Se over og bekreft før treningsøkten avsluttes."
                    ))

                    HStack(alignment: .top, spacing: 8) {
                        finishedWorkoutOption(
                            symbol: "plus.circle",
                            title: ATHLTHLocalization.choose(
                                english: "Add exercise",
                                norwegian: "Legg til øvelse"
                            )
                        ) {
                            showingExerciseLibrary = true
                        }

                        finishedWorkoutOption(
                            symbol: "sparkles",
                            title: ATHLTHLocalization.choose(
                                english: "Add with AI",
                                norwegian: "Legg til fra AI"
                            )
                        ) {
                            showingQuickAISuggestion = true
                        }
                        .accessibilityHint(ATHLTHLocalization.choose(
                            english: "Tap for one recommended exercise. Touch and hold to add several.",
                            norwegian: "Trykk for én anbefalt øvelse. Hold inne for å legge til flere."
                        ))
                        .contextMenu {
                            Button {
                                showingQuickAISuggestion = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Suggest one exercise",
                                        norwegian: "Foreslå én øvelse"
                                    ),
                                    systemImage: "sparkles"
                                )
                            }
                            Button {
                                showingAIExercisePlanner = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Add several exercises",
                                        norwegian: "Legg til flere øvelser"
                                    ),
                                    systemImage: "square.stack.3d.up"
                                )
                            }
                        }

                        finishedWorkoutOption(
                            symbol: "figure.strengthtraining.traditional",
                            title: ATHLTHLocalization.choose(
                                english: "Continue without exercise",
                                norwegian: "Fortsett uten øvelse"
                            )
                        ) {
                            if strength.continueFreeTrainingBetweenExercises() {
                                showingWorkoutReview = false
                            }
                        }
                    }
                }
            } else {
                if exercise.isEmbeddedRunningInterval == true &&
                    !strength.currentExerciseAllSetsCompleted {
                    embeddedIntervalCard(exercise: exercise)
                } else {
                    focusedExerciseHero(
                        workout: workout,
                        exercise: exercise
                    )

                    if exercise.isEmbeddedRunningInterval != true {
                        Button {
                            liveHistoryExerciseID = exercise.id
                            liveHistoryExerciseName = exercise.exercise.name
                            liveExerciseHistory = ATHLTHExerciseProgress.liveSummary(
                                exercise: exercise, workouts: strength.workoutHistory
                            )
                            liveHistoryReferenceID = strength.ghostReference(for: exercise)?.result.id ??
                                liveExerciseHistory?.sessions.last?.id
                            showingLiveExerciseHistory = true
                        } label: {
                            HStack {
                                Label(ATHLTHLocalization.choose(
                                    english: "Previous results", norwegian: "Tidligere resultater"),
                                    systemImage: "clock.arrow.circlepath")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .padding(12)
                            .frame(minHeight: 44)
                            .background(ATHLTHPlanDesign.selectedSurface,
                                        in: RoundedRectangle(cornerRadius: 13))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("athlth-live-exercise-history")
                        if let ghost = strength.ghostReference(for: exercise) {
                            liveStrengthGhostCard(ghost, exercise: exercise)
                        }
                    }

                    if exercise.isEmbeddedRunningInterval != true &&
                       exercise.sets.contains(where: {
                           $0.resolvedLoadKind == .weightKilograms
                       }) {
                        focusedStrengthLoadBasisControl(
                            workout: workout,
                            exercise: exercise
                        )
                    }

                if let suggestion =
                        strength
                            .progressionSuggestion(
                                for: exercise
                            ) {
                    focusedProgressionHint(
                        suggestion
                    )
                }

                if !canLogOnIPhone(
                    workout
                ) {
                    watchInputCompanionCard(
                        workout: workout
                    )
                } else if strength
                    .currentExerciseAllSetsCompleted {
                    VStack(spacing: 12) {
                        focusedExerciseTransition(
                            workout: workout,
                            exercise: exercise
                        )

                        if let latest =
                                latestCompletedSet(
                                    in: exercise
                                ) {
                            postSetResultButton(
                                exercise: exercise,
                                set: latest
                            )
                        }
                    }
                } else if strength.isResting {
                    // Quiet, read-only recommendation. Never interrupt rest,
                    // mutate the prescription or speak unsolicited advice.
                    if workout.advancedConfiguration?.audioCoach.shouldOfferLiveSuggestions == true,
                       let next = strength.currentSet,
                       ATHLTHCoachStrengthComparableHistory.shouldReviewLiveLoad(exercise, next: next) ||
                        ATHLTHCoachStrengthComparableHistory.shouldReviewLiveMachineEffort(exercise, next: next) {
                        let machine = next.resolvedLoadKind == .resistanceLevel
                        Label(machine ? ATHLTHLocalization.choose(
                            english: "Two efforts were harder than planned. Consider slowing down, resting longer or adjusting the resistance.",
                            norwegian: "To drag var hardere enn planlagt. Vurder lavere tempo, lengre pause eller justert motstand.") :
                            ATHLTHLocalization.choose(
                                english: "Two sets below target at this load. Consider a longer rest or reduce the load before the next set.",
                                norwegian: "To sett under målet med denne vekten. Vurder lengre pause eller lavere belastning før neste sett."),
                            systemImage: "sparkles")
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityIdentifier("athlth-live-coach-load-review")
                    }
                } else {
                    // Live set registration is now anchored outside ScrollView
                    // to keep the current set visible at every scroll offset.
                    EmptyView()
                }
                }
            }

            if let upcoming = strength.nextPendingExercise,
               !workoutComplete {
                focusedNextExercisePreview(upcoming)
            }
        }
    }

    /// Displays the exact interpretation of recorded kilograms in the
    /// shared live strength screen. The owner can change the interpretation
    /// only before the first set, not retroactively for completed results.
    private func focusedStrengthLoadBasisControl(
        workout: StrengthWorkoutLog,
        exercise: StrengthExerciseLog
    ) -> some View {
        let canEdit = workout.captureDevice == .iPhone &&
            exercise.sets.allSatisfy {
                !$0.isCompleted && $0.skippedAt == nil
            }
        let basis = exercise.exercise.coachLoadBasis
        return HStack(spacing: 10) {
            Image(systemName: "scalemass")
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            VStack(alignment: .leading, spacing: 3) {
                Text(ATHLTHLocalization.choose(
                    english: "Weight registration",
                    norwegian: "Vektregistrering"
                ))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)

                Text(basis?.localizedTitle ??
                     ATHLTHLocalization.choose(
                         english: "Not specified",
                         norwegian: "Ikke angitt"
                     ))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Spacer(minLength: 4)

            if canEdit {
                Menu {
                    ForEach(ATHLTHStrengthLoadBasis.allCases, id: \.self) { option in
                        Button(option.localizedTitle) {
                            _ = strength.setActiveExerciseCoachLoadBasis(
                                exercise.id, basis: option
                            )
                        }
                    }
                    Button(ATHLTHLocalization.choose(
                        english: "Not specified",
                        norwegian: "Ikke angitt"
                    )) {
                        _ = strength.setActiveExerciseCoachLoadBasis(
                            exercise.id, basis: nil
                        )
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Change", norwegian: "Endre"
                    ), systemImage: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("active-strength-coach-load-basis")
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Only changes the unit label before any set is recorded.",
                    norwegian: "Endrer bare vektangivelsen før du har registrert sett."
                ))
            } else if workout.captureDevice == .iPhone {
                Text(ATHLTHLocalization.choose(
                    english: "Locked after logging",
                    norwegian: "Låst etter registrering"
                ))
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            ATHLTHPlanDesign.selectedSurface,
            in: RoundedRectangle(cornerRadius: 13)
        )
    }

    /// Running-only live presentation within the active strength recording.
    /// Timed 4×4/recovery phases have their own pace, HR and countdown, while
    /// Apple Watch HealthKit continues reporting ONE strength workout.
    @ViewBuilder
    private func embeddedIntervalCard(exercise: StrengthExerciseLog) -> some View {
        if let set = strength.currentSet {
            ATHLTHPlanSurface {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 9) {
                        Image(systemName: "figure.run")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 42, height: 42)
                            .background(
                                ATHLTHTheme.champagneSoft,
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "RUNNING INSIDE STRENGTH",
                                norwegian: "LØPING I STYRKEØKTEN"
                            ))
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            Text(exercise.appendedWorkoutTitle ??
                                 ATHLTHLocalization.choose(
                                     english: "Treadmill intervals",
                                     norwegian: "Mølleintervaller"
                                 ))
                                .font(.headline)
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                        }
                        Spacer()
                        Text("\(set.setNumber)/\(exercise.sets.count)")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                    }

                    Text(set.hybridPhaseTitle ?? ATHLTHLocalization.choose(
                        english: "Running", norwegian: "Løping"
                    ))
                    .font(.system(size: 27, weight: .semibold, design: .rounded))
                    .foregroundStyle(ATHLTHPlanDesign.ink)

                    if set.hybridPhaseKind == "free" && strength.activeWorkout?.captureDevice == .appleWatch {
                        Label(ATHLTHLocalization.choose(english: "Running time measured on Apple Watch", norwegian: "Løpetid registreres på Apple Watch"), systemImage: "applewatch")
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    } else if set.hybridPhaseKind == "free" {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(ATHLTHWorkoutSummaryEngine.durationText(
                                    strength.currentSetEffortClock?.elapsedSeconds(at: context.date) ?? 0))
                                    .font(.system(size: 48, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                Text(ATHLTHLocalization.choose(english: "Elapsed running time", norwegian: "Løpetid"))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                    } else if let distance = set.hybridTargetDistanceMeters {
                        HStack(alignment: .firstTextBaseline) {
                            Text(String(format: "%.2f km", distance / 1000))
                                .font(.system(size: 48, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Spacer(minLength: 2)
                            Text(ATHLTHLocalization.choose(
                                english: "GPS distance target", norwegian: "GPS-distansen du skal løpe"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    } else {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let seconds = strength.currentTimedSetCountdown?
                            .secondsRemaining(at: context.date)
                            ?? set.plannedDurationSeconds ?? 0
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(TimeInterval(seconds).clockDuration)
                                .font(.system(size: 48, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Spacer(minLength: 2)
                            Text(ATHLTHLocalization.choose(
                                english: "remaining", norwegian: "igjen"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }

                    }

                    HStack(spacing: 8) {
                        if let zone = set.hybridTargetHeartRateZone {
                            Label(ATHLTHLocalization.choose(
                                english: "Target zone \(zone)",
                                norwegian: "Målsone \(zone)"
                            ), systemImage: "heart")
                        }
                        if let pace = set.hybridTargetPaceSecondsPerKilometer {
                            Label(
                                TimeInterval(pace).clockDuration + " min/km",
                                systemImage: "speedometer"
                            )
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)

                    if strength.activeWorkout?.isOutdoorHybrid != true {
                        HStack(spacing: 10) {
                            focusedNumberField(
                                title: ATHLTHLocalization.choose(
                                    english: "Manual speed", norwegian: "Manuell fart"
                                ),
                                value: treadmillSpeedBinding,
                                suffix: ATHLTHLocalization.choose(english: "km/h", norwegian: "km/t")
                            )
                            focusedNumberField(
                                title: ATHLTHLocalization.choose(
                                    english: "Incline", norwegian: "Stigning"
                                ),
                                value: treadmillInclineBinding,
                                suffix: "%"
                            )
                        }
                    }

                    if set.hybridPhaseKind == "free" && strength.activeWorkout?.captureDevice == .appleWatch {
                        Text(ATHLTHLocalization.choose(english: "Start and finish this running part on your Watch.", norwegian: "Start og fullfør løpedelen på klokken."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    } else if set.hybridPhaseKind == "free" {
                        if strength.currentSetEffortClock == nil && !set.isResolved {
                            Button {
                                strength.startOrResumeTimedSet()
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Start running", norwegian: "Start løping"), systemImage: "play.fill")
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHPlanDesign.accentInk)
                        } else if !set.isResolved {
                            Button {
                                strength.completeCurrentDraftSet()
                                // The store already validates that every exercise
                                // is complete before entering free training.
                                _ = strength.continueFreeTrainingBetweenExercises()
                                if let current = strength.activeWorkout, current.captureDevice == .iPhone,
                                   strength.currentExerciseAllSetsCompleted {
                                    activeSummaryWorkoutID = current.id
                                } else {
                                    showingExerciseQueue = true
                                }
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Go to summary", norwegian: "Gå til sammendrag"), systemImage: "arrow.right")
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHPlanDesign.accentInk)
                        }
                    } else {
                    HStack(spacing: 10) {
                        Button {
                            if strength.currentTimedSetCountdown?.isRunning == true {
                                strength.pauseTimedSet()
                            } else {
                                strength.startOrResumeTimedSet()
                            }
                        } label: {
                            Label(
                                strength.currentTimedSetCountdown?.isRunning == true
                                    ? ATHLTHLocalization.choose(
                                        english: "Pause phase", norwegian: "Sett på pause"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Resume phase", norwegian: "Start / fortsett"
                                    ),
                                systemImage:
                                    strength.currentTimedSetCountdown?.isRunning == true
                                        ? "pause.fill" : "play.fill"
                            )
                            .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHPlanDesign.accentInk)
                        .disabled(set.hybridTargetDistanceMeters != nil)

                        Button {
                            strength.completeCurrentDraftSet()
                            if strength.currentExercise?.isEmbeddedRunningInterval == true,
                               strength.currentSet?.isCompleted == false {
                                strength.startOrResumeTimedSet()
                            }
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .frame(width: 43, height: 46)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Finish current phase now",
                            norwegian: "Fullfør fasen nå"
                        ))
                    }

                    }

                    Text(ATHLTHLocalization.choose(
                        english: "Watch pulse and any measured distance remain attached to this workout. Manually entered speed only estimates pace and distance.",
                        norwegian: "Puls og eventuell målt distanse fra klokken beholdes i samme økt. Manuell fart gir bare estimert tempo og distanse."
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        }
    }

    @ViewBuilder
    private func focusedNextExercisePreview(_ upcoming: StrengthExerciseLog) -> some View {
        let artwork = focusedExerciseMediaURLs(upcoming).first
        let first = upcoming.sets.first
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Group {
                    if let artwork {
                        focusedExerciseArtwork(url: artwork, exercise: upcoming)
                    } else {
                        focusedExerciseArtworkFallback(upcoming)
                    }
                }
                .frame(width: 94, height: 94)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHLocalization.choose(
                        english: "UP NEXT", norwegian: "NESTE ØVELSE"
                    ))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.6)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)

                    Text(upcoming.exercise.displayName)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(ATHLTHLocalization.choose(
                        english: "\(upcoming.sets.count) sets",
                        norwegian: "\(upcoming.sets.count) sett"
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                    if let duration = first?.plannedDurationSeconds,
                       duration > 0 {
                        Label(TimeInterval(duration).clockDuration,
                              systemImage: "timer")
                            .font(.caption.weight(.semibold))
                    } else if let reps = first?.plannedReps {
                        Text("\(reps) reps")
                            .font(.caption.weight(.semibold))
                    }
                    if let weight = first?.plannedWeightKilograms,
                       weight > 0 {
                        Text(String(format: "%.1f kg", weight))
                            .font(.caption.weight(.semibold))
                    }
                    if let speed = upcoming.targetSpeedKilometersPerHour,
                       speed > 0 {
                        Text(String(format: ATHLTHLocalization.choose(english: "Target speed %.1f km/h", norwegian: "Målfart %.1f km/t"), speed))
                            .font(.caption.weight(.semibold))
                    }
                    if let zone = upcoming.targetHeartRateZone {
                        Text(ATHLTHLocalization.choose(english: "Target heart rate: zone \(zone)", norwegian: "Målpuls: sone \(zone)"))
                            .font(.caption.weight(.semibold))
                    }
                }
                Spacer(minLength: 0)
            }

            Button {
                // Existing engine keeps completed sets intact and never
                // edits the original training plan.
                _ = strength.selectExerciseForNow(upcoming.id)
            } label: {
                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: "Open next exercise",
                        norwegian: "Åpne neste øvelse"
                    ))
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .padding(.horizontal, 15)
                .frame(minHeight: 44)
                .background(ATHLTHTheme.champagne, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isWaitingForTrainingPartner)
        }
        .padding(14)
        .background(
            ATHLTHTheme.card,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(ATHLTHTheme.premiumGold.opacity(0.20), lineWidth: 0.8)
        }
        .accessibilityElement(children: .contain)
    }

    /// Count the interval after the last completed exercise as rest, not as
    /// an extension of its training time. Date anchors survive app suspension.
    @inline(never)
    private func phoneActiveStrengthSummary(_ workout: StrengthWorkoutLog) -> some View {
        let projection = StrengthActiveSummaryProjection(workout: workout)
        let rows: [ATHLTHInProgressWorkoutSummaryView.Row] = projection.entries.flatMap { entry in
            let set = entry.set
            var result: [ATHLTHInProgressWorkoutSummaryView.Row] = []
            if !entry.isRecoveryPhase {
                var details: [String] = []
                if let reps = set.resolvedCompletedReps { details.append("\(reps) " + ATHLTHLocalization.choose(english: "reps", norwegian: "reps")
                    + (set.perSide == true ? " " + ATHLTHOneSidedExercise.perSideSuffix : "")) }
                if let weight = set.completedWeightKilograms, weight.isFinite, weight > 0 {
                    details.append(String(format: "%.1f kg", weight))
                }
                if let seconds = set.actualSetElapsedSeconds ?? set.watchActiveDurationSeconds ??
                    set.resolvedCompletedDurationSeconds.map({ TimeInterval($0) }), seconds.isFinite, seconds >= 0 {
                    details.append(ATHLTHWorkoutSummaryEngine.durationText(seconds))
                }
                if let distance = set.watchMeasuredDistanceMeters ?? set.resolvedCompletedDistanceMeters,
                   distance.isFinite, distance > 0 {
                    details.append(ATHLTHWorkoutSummaryEngine.distanceText(distance))
                }
                let title = set.hybridPhaseTitle ?? (entry.exercise.exercise.displayName + " · " +
                    ATHLTHLocalization.choose(english: "Set", norwegian: "Sett") + " \(set.setNumber)")
                result.append(.exercise(.init(id: set.id, title: title,
                    symbol: entry.exercise.isEmbeddedRunningInterval == true ? "figure.run" : "figure.strengthtraining.traditional",
                    detail: details.isEmpty ? ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført") : details.joined(separator: " · "),
                    openDetails: nil)))
            }
            if entry.restSeconds > 0 {
                result.append(.pause(id: set.id, seconds: entry.restSeconds, ongoing: false,
                    betweenExercises: entry.betweenExercises && !entry.isRecoveryPhase))
            }
            return result
        }
        let transition = projection.entries.filter { $0.betweenExercises && !$0.isRecoveryPhase }.reduce(0.0) { $0 + $1.restSeconds }
        let upcoming = workout.exercises.filter { !$0.isCompleted }.map { $0.exercise.displayName }
        let metrics = [
            ATHLTHLocalization.choose(english: "\(workout.totalCompletedSets) completed sets", norwegian: "\(workout.totalCompletedSets) fullførte sett")
        ]
        return TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = [workout.manualPausedAt, strength.recoveredCheckpointSavedAt].compactMap { $0 }.min() ?? context.date
            let ongoing = projection.ongoingRestSeconds(startedAt: strength.restStartedAt, at: now)
            let total = strength.elapsedSessionSeconds(for: workout, at: now)
            let recorded = min(max(projection.recordedRestSeconds, 0), total)
            let live = min(ongoing, max(total - recorded, 0))
            let transitionSeconds = min(transition, recorded) + live
            let totals = ATHLTHInProgressWorkoutSummaryPolicy.Totals(
                activeSeconds: max(0, total - recorded - live),
                exercisePauseSeconds: max(0, recorded - min(transition, recorded)),
                transitionSeconds: transitionSeconds)
            let liveRows = live > 0 ? rows + [.pause(id: workout.id, seconds: live, ongoing: true, betweenExercises: true)] : rows
            ATHLTHInProgressWorkoutSummaryView(
                totals: totals, rows: liveRows, metrics: metrics, upcoming: upcoming,
                onAdd: { showingExerciseLibrary = true },
                onStartNext: strength.hasNextExercise && strength.currentExerciseAllSetsCompleted && !strength.isManuallyPaused && !isWaitingForTrainingPartner ? {
                    strength.moveToNextExercise()
                    activeSummaryWorkoutID = nil
                } : nil,
                onFinish: { showingFinishConfirmation = true },
                recordingPaused: strength.isManuallyPaused || strength.isPhoneRecoveryPending,
                onToggleRecordingPause: strength.supportsManualWorkoutPause ? {
                    strength.toggleManualWorkoutPause(expectedID: workout.id)
                } : nil,
                onReturnToWorkout: { activeSummaryWorkoutID = nil },
                onAddWorkout: { showingAppendWorkout = true }
            )
        }
    }

    private func focusedBetweenExerciseRestCard(
        _ workout: StrengthWorkoutLog
    ) -> some View {
        let ended = workout.exercises.compactMap(\.completedAt).max()
        return TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let restStart = strength.restStartedAt ?? ended ?? timeline.date
            let seconds = max(0, timeline.date.timeIntervalSince(restStart))
            HStack(spacing: 10) {
                Image(systemName: "pause.circle")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(
                        english: "Rest after planned exercises",
                        norwegian: "Pause etter planlagte øvelser"
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Text(seconds.clockDuration)
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                }
                Spacer()
            }
            .padding(14)
            .background(
                ATHLTHPlanDesign.warmSurface,
                in: RoundedRectangle(cornerRadius: 17)
            )
        }
    }

    private func focusedWorkoutCompletionHero(
        _ workout: StrengthWorkoutLog
    ) -> some View {
        ZStack(
            alignment: .bottomLeading
        ) {
            Image(
                "StrengthPostWorkoutHero"
            )
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .athlthBoundedFill()
            .frame(height: 190)
            .clipped()

            LinearGradient(
                colors: [
                    Color.clear,
                    Color.black
                        .opacity(0.68)
                ],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(
                alignment: .leading,
                spacing: 5
            ) {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "Workout complete",
                        norwegian:
                            "Økten er gjennomført"
                    ),
                    systemImage:
                        "checkmark.seal.fill"
                )
                .font(
                    .caption.weight(.bold)
                )
                .foregroundStyle(
                    .white.opacity(0.86)
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Review before saving",
                        norwegian:
                            "Se gjennom før du lagrer"
                    )
                )
                .font(
                    .title2.weight(.bold)
                )
                .foregroundStyle(.white)

                Text(
                    ATHLTHLocalization.format(
                        english:
                            "%d exercises · %d working sets",
                        norwegian:
                            "%d øvelser · %d arbeidssett",
                        workout.exercises.count,
                        workout.totalWorkingSets
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    .white.opacity(0.82)
                )
            }
            .padding(16)
        }
        .frame(height: 190)
        .clipShape(
            RoundedRectangle(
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
                Color.white
                    .opacity(0.45),
                lineWidth: 0.8
            )
        }
    }

    @ViewBuilder
    private func focusedWorkoutPRSummary(
        _ workout: StrengthWorkoutLog
    ) -> some View {
        let records =
            strength
                .workoutPersonalRecords(
                    for: workout
                )

        if !records.isEmpty {
            VStack(
                alignment: .leading,
                spacing: 13
            ) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(
                                ATHLTHTheme
                                    .premiumGoldSoft
                            )
                            .frame(
                                width: 42,
                                height: 42
                            )

                        Image(
                            systemName:
                                "medal.fill"
                        )
                        .font(.title3)
                        .foregroundStyle(
                            ATHLTHTheme
                                .premiumGold
                        )
                    }

                    VStack(
                        alignment: .leading,
                        spacing: 2
                    ) {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "New personal records",
                                norwegian:
                                    "Nye personlige rekorder"
                            )
                        )
                        .font(
                            .headline.weight(
                                .bold
                            )
                        )

                        Text(
                            ATHLTHLocalization.format(
                                english:
                                    "%d new PRs in this workout",
                                norwegian:
                                    "%d nye PR-er i denne økten",
                                records.count
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                    }

                    Spacer()
                }

                ForEach(records) {
                    record in
                    HStack(spacing: 11) {
                        Image(
                            systemName:
                                prSystemImage(
                                    record.kind
                                )
                        )
                        .font(.subheadline)
                        .foregroundStyle(
                            ATHLTHTheme
                                .premiumGold
                        )
                        .frame(
                            width: 32,
                            height: 32
                        )
                        .background(
                            ATHLTHTheme
                                .premiumGoldSoft,
                            in: Circle()
                        )

                        VStack(
                            alignment: .leading,
                            spacing: 2
                        ) {
                            HStack(spacing: 6) {
                                Text(
                                    record
                                        .exerciseName
                                )
                                .font(
                                    .subheadline
                                        .weight(
                                            .semibold
                                        )
                                )
                                .lineLimit(1)

                                Text(
                                    prShortTitle(
                                        record.kind
                                    )
                                )
                                .font(
                                    .caption2
                                        .weight(.bold)
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .premiumGold
                                )
                                .padding(
                                    .horizontal,
                                    6
                                )
                                .padding(
                                    .vertical,
                                    2
                                )
                                .background(
                                    ATHLTHTheme
                                        .premiumGoldSoft,
                                    in: Capsule()
                                )
                            }

                            Text(
                                record.previousValue +
                                "  →  " +
                                record.value
                            )
                            .font(
                                .caption
                                    .monospacedDigit()
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                        }

                        Spacer()

                        Image(
                            systemName:
                                "sparkles"
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .premiumGold
                        )
                    }
                }
            }
            .padding(16)
            .background(
                .ultraThinMaterial,
                in:
                    RoundedRectangle(
                        cornerRadius: 22,
                        style: .continuous
                    )
            )
            .background(
                LinearGradient(
                    colors: [
                        ATHLTHTheme
                            .premiumGoldSoft
                            .opacity(0.40),
                        Color.white
                            .opacity(0.26)
                    ],
                    startPoint:
                        .topLeading,
                    endPoint:
                        .bottomTrailing
                ),
                in:
                    RoundedRectangle(
                        cornerRadius: 22,
                        style: .continuous
                    )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 22,
                    style: .continuous
                )
                .stroke(
                    ATHLTHTheme
                        .premiumGold
                        .opacity(0.23),
                    lineWidth: 1
                )
            }
        }
    }

    private func prShortTitle(
        _ kind: StrengthWorkoutPRKind
    ) -> String {
        switch kind {
        case let .repMax(reps):
            return "\(reps)RM"

        case .heaviestWeight:
            return
                ATHLTHLocalization.choose(
                    english:
                        "Heaviest",
                    norwegian:
                        "Tyngst"
                )

        case .estimatedOneRepMax:
            return
                ATHLTHLocalization.choose(
                    english:
                        "Est. 1RM",
                    norwegian:
                        "Est. 1RM"
                )
        }
    }

    private func prSystemImage(
        _ kind: StrengthWorkoutPRKind
    ) -> String {
        switch kind {
        case .repMax:
            return "trophy.fill"
        case .heaviestWeight:
            return "dumbbell.fill"
        case .estimatedOneRepMax:
            return "bolt.fill"
        }
    }

    /// Finished workout metrics never need a 1-second timeline. Keeping
    /// one active only during a live finish preview avoids repeated grid
    /// layout and formatting for historical strength workouts on iPad.
    private struct SummaryStaticMetrics {
        let recordedRest: TimeInterval
        let volume: Double
        let repetitions: Int
        let workingSets: Int

        init(_ workout: StrengthWorkoutLog) {
            recordedRest = workout.totalActualRestSeconds
            volume = workout.totalVolumeKilograms
            repetitions = workout.totalCompletedReps
            workingSets = workout.totalWorkingSets
        }
    }

    @ViewBuilder
    private func focusedWorkoutSummaryMetrics(
        _ workout: StrengthWorkoutLog
    ) -> some View {
        // Recalculate recorded set totals on a workout update, never just
        // because the live finish clock advanced by one second.
        let metrics = SummaryStaticMetrics(workout)
        if workout.isFinished {
            focusedWorkoutSummaryMetricGrid(
                workout, metrics: metrics, at: workout.endedAt ?? Date()
            )
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                focusedWorkoutSummaryMetricGrid(
                    workout, metrics: metrics, at: context.date
                )
            }
        }
    }

    private func focusedWorkoutSummaryMetricGrid(
        _ workout: StrengthWorkoutLog, metrics: SummaryStaticMetrics, at now: Date
    ) -> some View {
        let ongoingRestSeconds: TimeInterval =
            strength.activeWorkout?.id == workout.id
            ? strength.restStartedAt.map {
                max(now.timeIntervalSince($0), 0)
            } ?? 0
            : 0
        let breakdown = StrengthWorkoutResultBreakdown(
            workout: workout,
            elapsedSeconds: strength.elapsedSessionSeconds(
                for: workout, at: now
            ),
            ongoingRestSeconds: ongoingRestSeconds,
            recordedRestSeconds: metrics.recordedRest,
            includeSegments: false
        )
        let totalDuration = breakdown.totalSeconds
        let restDuration = breakdown.restSeconds
        let activeDuration = breakdown.activeSeconds

        return LazyVGrid(
            columns: [
                GridItem(
                    .flexible(),
                    spacing: 10
                ),
                GridItem(
                    .flexible(),
                    spacing: 10
                )
            ],
            spacing: 10
        ) {
            completionMetric(
                title:
                    ATHLTHLocalization.choose(
                        english:
                            "Total time",
                        norwegian:
                            "Total tid"
                    ),
                value:
                    totalDuration
                        .clockDuration,
                icon: "clock.fill"
            )

            completionMetric(
                title:
                    ATHLTHLocalization.choose(
                        english:
                            "Active time",
                        norwegian:
                            "Aktiv tid"
                    ),
                value:
                    activeDuration
                        .clockDuration,
                icon: "bolt.fill"
            )

            completionMetric(
                title:
                    ATHLTHLocalization.choose(
                        english: "Rest",
                        norwegian: "Pause"
                    ),
                value:
                    restDuration
                        .clockDuration,
                icon:
                    "pause.circle.fill"
            )

            completionMetric(
                title:
                    ATHLTHLocalization.choose(
                        english:
                            "Volume",
                        norwegian: "Volum"
                    ),
                value:
                    formatWorkoutVolume(
                        metrics.volume
                    ),
                icon: "scalemass.fill"
            )

            completionMetric(
                title:
                    ATHLTHLocalization.choose(
                        english: "Reps",
                        norwegian:
                            "Repetisjoner"
                    ),
                value:
                    "\(metrics.repetitions)",
                icon: "repeat"
            )

            completionMetric(
                title:
                    ATHLTHLocalization.choose(
                        english:
                            "Working sets",
                        norwegian:
                            "Arbeidssett"
                    ),
                value:
                    "\(metrics.workingSets)",
                icon: "list.number"
            )
        }
    }

    /// Phase 7: one presentation over the original recorded exercises/sets.
    /// Measured Watch distance must never be combined with belt-speed
    /// estimates and presented as sensor evidence.
    @ViewBuilder
    private func focusedWorkoutSegmentResults(
        _ workout: StrengthWorkoutLog
    ) -> some View {
        let result = StrengthWorkoutResultBreakdown(
            workout: workout,
            elapsedSeconds: strength.elapsedSessionSeconds(for: workout)
        )
        let segments = result.segments.filter {
            $0.completedSets > 0 &&
                ($0.isCardio || $0.registeredEffortSeconds > 0)
        }

        if !segments.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Recorded segments",
                        norwegian: "Registrerte deløkter"
                    ),
                    systemImage: "list.bullet.rectangle"
                )
                .font(.headline)

                ForEach(segments) { segment in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(segment.exerciseName)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "\(segment.completedSets) completed",
                                    norwegian: "\(segment.completedSets) fullført"
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }

                        if segment.registeredEffortSeconds > 0 {
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Recorded effort: ",
                                    norwegian: "Registrert tid: "
                                ) + segment.registeredEffortSeconds.clockDuration
                            )
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        if segment.measuredDistanceMeters > 0 {
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Watch-measured: ",
                                    norwegian: "Målt av Watch: "
                                ) + String(
                                    format: "%.2f km",
                                    segment.measuredDistanceMeters / 1_000
                                )
                            )
                            .font(.caption)
                        }
                        if segment.loggedDistanceMeters > 0 {
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Logged distance: ",
                                    norwegian: "Registrert distanse: "
                                ) + String(
                                    format: "%.2f km",
                                    segment.loggedDistanceMeters / 1_000
                                )
                            )
                            .font(.caption)
                        }
                        if segment.estimatedTreadmillDistanceMeters > 0 {
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Estimated treadmill distance: ",
                                    norwegian: "Estimert mølledistanse: "
                                ) + String(
                                    format: "%.2f km",
                                    segment.estimatedTreadmillDistanceMeters / 1_000
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    }
                }
            }
            .padding(16)
            .background(
                .ultraThinMaterial,
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
        }
    }

    private func completionMetric(
        title: String,
        value: String,
        icon: String
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 7
        ) {
            HStack(spacing: 6) {
                Image(
                    systemName: icon
                )
                .foregroundStyle(
                    ATHLTHTheme.vitality
                )

                Text(title)
                    .font(
                        .caption.weight(
                            .semibold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
            }

            Text(value)
                .font(
                    .title3
                        .monospacedDigit()
                        .weight(.bold)
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .padding(14)
        .background(
            .ultraThinMaterial,
            in:
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
            .stroke(
                Color.white
                    .opacity(0.72),
                lineWidth: 0.8
            )
        }
    }

    @ViewBuilder
    private func focusedWorkoutRestSummary(
        _ workout: StrengthWorkoutLog
    ) -> some View {
        let rests =
            workout.exercises
                .flatMap { exercise in
                    exercise.sets
                        .compactMap {
                            $0.actualRestAfterSeconds
                        }
                }

        if !rests.isEmpty {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                HStack {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Rest overview",
                            norwegian:
                                "Pauseoversikt"
                        ),
                        systemImage:
                            "stopwatch.fill"
                    )
                    .font(.headline)

                    Spacer()

                    Text(
                        ATHLTHLocalization.format(
                            english:
                                "%d rests",
                            norwegian:
                                "%d pauser",
                            rests.count
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }

                HStack(spacing: 10) {
                    restSummaryPill(
                        title:
                            ATHLTHLocalization.choose(
                                english:
                                    "Average",
                                norwegian:
                                    "Snitt"
                            ),
                        value:
                            workout
                                .averageActualRestSeconds
                                .clockDuration
                    )

                    restSummaryPill(
                        title:
                            ATHLTHLocalization.choose(
                                english:
                                    "Longest",
                                norwegian:
                                    "Lengste"
                            ),
                        value:
                            workout
                                .longestActualRestSeconds
                                .clockDuration
                    )
                }

                ForEach(
                    workout.exercises
                ) { exercise in
                    let exerciseRests =
                        exercise.sets
                            .compactMap {
                                $0.actualRestAfterSeconds
                            }

                    if !exerciseRests.isEmpty {
                        HStack {
                            Text(
                                exercise.exercise
                                    .displayName
                            )
                            .font(
                                .subheadline
                                    .weight(
                                        .semibold
                                    )
                            )
                            .lineLimit(1)

                            Spacer()

                            Text(
                                exerciseRests
                                    .map {
                                        $0.clockDuration
                                    }
                                    .joined(
                                        separator: " · "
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
                        }
                    }
                }
            }
            .padding(16)
            .background(
                .ultraThinMaterial,
                in:
                    RoundedRectangle(
                        cornerRadius: 22,
                        style: .continuous
                    )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 22,
                    style: .continuous
                )
                .stroke(
                    ATHLTHPlanDesign.accentInk
                        .opacity(0.12),
                    lineWidth: 1
                )
            }
        }
    }

    private func restSummaryPill(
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
                    ATHLTHTheme.mutedText
                )

            Text(value)
                .font(
                    .headline
                        .monospacedDigit()
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .padding(12)
        .background(
            ATHLTHTheme.premiumGoldSoft
                .opacity(0.55),
            in:
                RoundedRectangle(
                    cornerRadius: 14,
                    style: .continuous
                )
        )
    }

    private func focusedWorkoutExerciseReview(
        _ workout: StrengthWorkoutLog, readOnly: Bool = false
    ) -> some View {
        let workoutPRs =
            strength
                .workoutPersonalRecords(
                    for: workout
                )

        return VStack(
            alignment: .leading,
            spacing: 12
        ) {
            HStack {
                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Exercise results",
                            norwegian:
                                "Øvelsesresultater"
                        )
                    )
                    .font(.headline)

                    if !readOnly {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Tap a set to correct reps, weight or load splits before saving.",
                            norwegian:
                                "Trykk på et sett for å rette reps, vekt eller belastningsendringer før du lagrer."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                    }
                }

                Spacer()
            }

            ForEach(
                workout.exercises
            ) { exercise in
                completionExerciseCard(
                    exercise,
                    records:
                        workoutPRs.filter {
                            $0.exerciseID ==
                                exercise.id
                        },
                    readOnly: readOnly
                )
            }
        }
    }

    private func completionExerciseCard(
        _ exercise:
            StrengthExerciseLog,
        records:
            [StrengthWorkoutPersonalRecord],
        readOnly: Bool = false
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 10
        ) {
            HStack {
                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(
                        exercise.exercise
                            .displayName
                    )
                    .font(
                        .subheadline
                            .weight(.bold)
                    )

                    Text(
                        ATHLTHLocalization.format(
                            english:
                                "%d completed sets",
                            norwegian:
                                "%d fullførte sett",
                            exercise.sets
                                .filter {
                                    $0.isCompleted
                                }
                                .count
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    if let skipped = exercise.skippedPlannedSetCount, skipped > 0 {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "\(skipped) planned set(s) skipped",
                                norwegian: "\(skipped) planlagte sett hoppet over"
                            ),
                            systemImage: "forward.end"
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                }

                Spacer()

                if !records.isEmpty {
                    Label(
                        records.count == 1
                            ? "PR"
                            : "PR ×(records.count)",
                        systemImage:
                            "medal.fill"
                    )
                    .font(
                        .caption2.weight(
                            .bold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .premiumGold
                    )
                    .padding(
                        .horizontal,
                        8
                    )
                    .padding(
                        .vertical,
                        4
                    )
                    .background(
                        ATHLTHTheme
                            .premiumGoldSoft,
                        in: Capsule()
                    )
                }

                let volume =
                    exercise.sets
                        .reduce(0.0) {
                            $0 +
                            $1.volumeKilograms
                        }

                if volume > 0 {
                    Text(
                        formatWorkoutVolume(
                            volume
                        )
                    )
                    .font(
                        .caption
                            .monospacedDigit()
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHPlanDesign.accentInk
                    )
                }
            }

            Divider()

            ForEach(
                exercise.sets.filter {
                    $0.isCompleted
                }
            ) { set in
                Button {
                    editingSetResult =
                        StrengthSetResultEditTarget(
                            exerciseID:
                                exercise.id,
                            exerciseName:
                                exercise.exercise
                                    .displayName,
                            exercise:
                                exercise.exercise,
                            set: set
                        )
                } label: {
                    HStack(spacing: 10) {
                        Text(
                            "\(set.setNumber)"
                        )
                        .font(
                            .caption
                                .monospacedDigit()
                                .weight(.bold)
                        )
                        .foregroundStyle(
                            ATHLTHPlanDesign.accentInk
                        )
                        .frame(
                            width: 28,
                            height: 28
                        )
                        .background(
                            ATHLTHTheme
                                .vitalitySoft,
                            in: Circle()
                        )

                        VStack(
                            alignment: .leading,
                            spacing: 2
                        ) {
                            Text(
                                strengthSetResultText(
                                    set
                                )
                            )
                            .font(
                                .subheadline
                                    .weight(
                                        .semibold
                                    )
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .primaryText
                            )

                            if let rest =
                                    set
                                        .actualRestAfterSeconds {
                                Text(
                                    ATHLTHLocalization.choose(
                                        english:
                                            "Rest after set: \(rest.clockDuration)",
                                        norwegian:
                                            "Pause etter sett: \(rest.clockDuration)"
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                            }
                        }

                        Spacer()

                        if records.contains(
                            where: {
                                $0.setID ==
                                    set.id
                            }
                        ) {
                            Text("PR")
                                .font(
                                    .caption2
                                        .weight(
                                            .bold
                                        )
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .premiumGold
                                )
                                .padding(
                                    .horizontal,
                                    7
                                )
                                .padding(
                                    .vertical,
                                    3
                                )
                                .background(
                                    ATHLTHTheme
                                        .premiumGoldSoft,
                                    in: Capsule()
                                )
                        }

                        if !readOnly {
                        Image(
                            systemName:
                                "pencil"
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .accentDeep
                        )
                        .frame(
                            width: 32,
                            height: 32
                        )
                        .background(
                            Color.white
                                .opacity(0.62),
                            in: Circle()
                        )
                        }
                    }
                    .contentShape(
                        Rectangle()
                    )
                }
                .buttonStyle(.plain)
                .disabled(readOnly)

                if set.id !=
                    exercise.sets
                        .filter({
                            $0.isCompleted
                        })
                        .last?
                        .id {
                    Divider()
                }
            }
        }
        .padding(15)
        .background(
            .ultraThinMaterial,
            in:
                RoundedRectangle(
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
                Color.white
                    .opacity(0.72),
                lineWidth: 0.8
            )
        }
    }

    private func strengthSetResultText(
        _ set: StrengthSetLog
    ) -> String {
        set.perSide == true
            ? strengthSetTotalsText(set) + " · " + ATHLTHOneSidedExercise.perSideSuffix
            : strengthSetTotalsText(set)
    }

    private func strengthSetTotalsText(
        _ set: StrengthSetLog
    ) -> String {
        if let segments =
                set.effortSegments,
           segments.count > 1 {
            let parts =
                segments.compactMap {
                    segment -> String? in

                    guard let reps =
                            segment.reps
                    else {
                        return nil
                    }

                    if let weight =
                            segment
                                .weightKilograms {
                        return
                            "\(reps)×\(formatWeight(weight)) kg"
                    }

                    return "\(reps) reps"
                }

            if !parts.isEmpty {
                return parts.joined(
                    separator: " + "
                )
            }
        }

        if set.resolvedTargetKind ==
            .time {
            return
                TimeInterval(
                    set.resolvedCompletedDurationSeconds ??
                    0
                )
                .clockDuration
        }

        let reps =
            set.resolvedCompletedReps ??
            0

        if set.resolvedLoadKind ==
            .resistanceLevel {
            return
                ATHLTHLocalization.choose(
                    english:
                        "\(reps) reps · level \(set.completedResistanceLevel ?? set.plannedResistanceLevel ?? 0)",
                    norwegian:
                        "\(reps) reps · steg \(set.completedResistanceLevel ?? set.plannedResistanceLevel ?? 0)"
                )
        }

        if let weight =
                set.completedWeightKilograms {
            return
                "\(reps) × " +
                formatWeight(weight) +
                " kg"
        }

        return "\(reps) reps"
    }

    private func formatWorkoutVolume(
        _ value: Double
    ) -> String {
        if value >= 1_000 {
            let tonnes =
                value / 1_000
            return
                String(
                    format: "%.1f t",
                    tonnes
                )
        }

        return
            formatWeight(value) +
            " kg"
    }

    private func focusedWorkoutStatus(
        _ workout: StrengthWorkoutLog
    ) -> some View {
        // These values depend on the workout snapshot, not the clock.
        let totalSets = max(
            workout.exercises.reduce(0) {
                $0 + $1.sets.filter { $0.hybridPhaseKind == nil }.count
                    + ($1.skippedPlannedSetCount ?? 0)
            }, 1
        )
        let completed = min(max(workout.totalCompletedSets, 0), totalSets)
        let skipped = workout.exercises.reduce(0) { $0 + ($1.skippedPlannedSetCount ?? 0) }
        let workoutComplete = workout.exercises.allSatisfy { $0.isCompleted }
        return TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let timer = strength.currentTimedSetCountdown
            let phase = ATHLTHPhoneStrengthPhaseResolver.resolve(
                workoutComplete: workoutComplete,
                exerciseComplete: strength.currentExerciseAllSetsCompleted,
                isResting: strength.isResting,
                restEndsAt: strength.restEndsAt,
                isTimedSet: strength.currentSet?.resolvedTargetKind == .time,
                timerStarted: timer != nil,
                timerRunning: timer?.isRunning == true,
                timerRemaining: timer.map {
                    TimeInterval($0.secondsRemaining(at: timeline.date))
                },
                now: timeline.date
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(workout.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Label(
                            strength.elapsedSessionSeconds(
                                for: workout, at: timeline.date
                            ).clockDuration,
                            systemImage: "clock"
                        )
                        .font(!usesSimplePresentation(workout)
                              ? .system(size: 15, weight: .bold, design: .rounded)
                              : .title2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    }

                    Spacer(minLength: 3)

                    VStack(alignment: .trailing, spacing: 4) {
                        Label(
                            workout.captureDevice.title,
                            systemImage: workout.captureDevice == .appleWatch
                                ? "applewatch" : "iphone"
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        Text(ATHLTHLocalization.format(
                            english: "%d/%d sets",
                            norwegian: "%d/%d sett",
                            completed,
                            totalSets
                        ))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .monospacedDigit()
                        if skipped > 0 {
                            Text(ATHLTHLocalization.choose(
                                english: "\(skipped) skipped",
                                norwegian: "\(skipped) hoppet over"
                            ))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }
                    }
                }

                liveHeartRateAndZoneRow(workout)

                HStack(spacing: 7) {
                    Label(
                        strengthPhaseTitle(phase),
                        systemImage: strengthPhaseSymbol(phase)
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(
                        phase == .resting || phase == .restReady
                            ? ATHLTHTheme.premiumGold
                            : ATHLTHPlanDesign.accentInk
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }

                ProgressView(
                    value: Double(completed),
                    total: Double(totalSets)
                )
                .tint(ATHLTHPlanDesign.accentInk)
                .accessibilityLabel(
                    ATHLTHLocalization.choose(
                        english: "Completed sets",
                        norwegian: "Fullførte sett"
                    )
                )
                .accessibilityValue("\(completed) / \(totalSets)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ATHLTHTheme.card,
                in: RoundedRectangle(cornerRadius: 19, style: .continuous)
            )
        }
    }

    private func strengthPhaseTitle(
        _ phase: ATHLTHPhoneStrengthPhase
    ) -> String {
        switch phase {
        case .workingSet:
            return strength.draftWarmUp
                ? ATHLTHLocalization.choose(
                    english: "Warm-up set", norwegian: "Oppvarmingssett"
                  )
                : ATHLTHLocalization.choose(
                    english: "Working set", norwegian: "Arbeidssett"
                  )
        case .timedReady:
            return ATHLTHLocalization.choose(
                english: "Time target ready", norwegian: "Tidsmål klart"
            )
        case .timedRunning:
            return ATHLTHLocalization.choose(
                english: "Set countdown running", norwegian: "Nedtelling pågår"
            )
        case .timedPaused:
            return ATHLTHLocalization.choose(
                english: "Set countdown paused", norwegian: "Nedtelling pauset"
            )
        case .timedFinished:
            return ATHLTHLocalization.choose(
                english: "Time complete · finish set",
                norwegian: "Tiden er ute · fullfør settet"
            )
        case .resting:
            return ATHLTHLocalization.choose(
                english: "Rest between sets", norwegian: "Pause mellom sett"
            )
        case .restReady:
            return ATHLTHLocalization.choose(
                english: "Ready · continue when you choose",
                norwegian: "Klar · fortsett når du ønsker"
            )
        case .exerciseComplete:
            return ATHLTHLocalization.choose(
                english: "Exercise complete", norwegian: "Øvelse fullført"
            )
        case .workoutComplete:
            return ATHLTHLocalization.choose(
                english: "All exercises complete",
                norwegian: "Alle øvelser fullført"
            )
        }
    }

    private func strengthPhaseSymbol(
        _ phase: ATHLTHPhoneStrengthPhase
    ) -> String {
        switch phase {
        case .resting, .restReady:
            return "timer"
        case .timedReady, .timedRunning, .timedPaused, .timedFinished:
            return "stopwatch"
        case .exerciseComplete, .workoutComplete:
            return "checkmark.circle.fill"
        case .workingSet:
            return "dumbbell.fill"
        }
    }

    /// Pulse zone is always measured automatically from Watch heart rate.
    /// A workout target is a separate, optional pre-workout preference.
    private func sharedLivePulse(for workout: StrengthWorkoutLog, userID: UUID) -> Double? {
        if workout.captureDevice != .appleWatch { return strength.freshPhoneHeartRate() }
        guard let snapshot = strengthWatchSnapshot, snapshot.accountOwnerID == userID,
              ATHLTHCoachSensorFreshness.validDisplayHeartRate(snapshot.heartRate,
                                                               sampledAt: snapshot.coachHeartRateSampleAt)
        else { return nil }
        return snapshot.heartRate
    }

    private func liveHeartRateAndZoneRow(_ workout: StrengthWorkoutLog) -> some View {
        let pulse = workout.captureDevice == .appleWatch
            ? strengthWatchSnapshot?.heartRate : strength.freshPhoneHeartRate()
        let maximum = appSession.onboardingProfile?.maximumHeartRateBPM
        let maxBPM = maximum.map(Double.init)
        let observed = ATHLTHHeartRateZones.measuredZone(
            heartRateBPM: pulse, maximumBPM: maxBPM
        )
        let target = strength.currentExercise?.targetHeartRateZone ??
            workout.liveHeartRateTargetZone

        return HStack(spacing: 9) {
            Label(
                (pulse ?? 0) > 0
                    ? "\(Int((pulse ?? 0).rounded())) bpm"
                    : ATHLTHLocalization.choose(
                        english: workout.captureDevice == .appleWatch ? "Waiting for Apple Watch pulse" : "No live sensor pulse",
                        norwegian: workout.captureDevice == .appleWatch ? "Venter på puls fra Apple Watch" : "Ingen livepuls fra sensor"
                    ),
                systemImage: "heart.fill"
            )
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            Spacer(minLength: 2)

            VStack(alignment: .trailing, spacing: 3) {
                if let observed {
                    Text(ATHLTHLocalization.choose(
                        english: "Zone \(observed)",
                        norwegian: "Sone \(observed)"
                    ))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                } else {
                    // Give useful progress when the athlete has no reliable
                    // maximum heart rate, instead of displaying an error.
                    Text(ATHLTHLocalization.choose(
                        english: "\(workout.totalCompletedSets) sets logged",
                        norwegian: "\(workout.totalCompletedSets) sett registrert"
                    ))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }

                if let target {
                    Text(ATHLTHLocalization.choose(
                        english: "Target: zone \(target)",
                        norwegian: "Mål: sone \(target)"
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            ATHLTHPlanDesign.warmSurface,
            in: RoundedRectangle(cornerRadius: 13)
        )
        .accessibilityElement(children: .combine)
    }

    private func focusedExerciseHero(
        workout: StrengthWorkoutLog,
        exercise: StrengthExerciseLog
    ) -> some View {
        let pages = ATHLTHLiveStrengthGalleryPage.pages(
            urls: focusedExerciseMediaURLs(exercise),
            hasMuscles: !exercise.exercise.primaryMuscles.isEmpty ||
                !(exercise.exercise.secondaryMuscles ?? []).isEmpty
        )
        let selectedPage = min(max(focusedExerciseMediaIndex, 0), pages.count - 1)
        let showingMusclePage = pages[selectedPage] == .muscles

        return VStack(spacing: 0) {
            ZStack(
                alignment:
                    .bottomLeading
            ) {
                focusedExerciseMediaCarousel(
                    exercise,
                    pages: pages
                )
                .frame(height: 205)
                .frame(
                    maxWidth: .infinity
                )
                .clipped()

                // The anatomy page must remain fully readable; keep the
                // existing photo gradient and title only on movement photos.
                if !showingMusclePage {
                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color.black
                                .opacity(0.66)
                        ],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)

                    VStack(
                        alignment: .leading,
                        spacing: 5
                    ) {
                        Text(
                            ATHLTHLocalization.format(
                                english:
                                    "Exercise %d of %d",
                                norwegian:
                                    "Øvelse %d av %d",
                                strength
                                    .currentExerciseIndex +
                                    1,
                                workout.exercises.count
                            )
                        )
                        .font(
                            .caption
                                .weight(.semibold)
                        )
                        .foregroundStyle(
                            .white.opacity(0.78)
                        )

                        Text(
                            exercise.exercise.displayName
                        )
                        .font(
                            .title2
                                .weight(.bold)
                        )
                        .foregroundStyle(.white)
                        .lineLimit(2)

                        if !exercise
                            .exercise
                            .primaryMuscles
                            .isEmpty {
                            Text(ExerciseLibraryStore.muscleNames(exercise.exercise.primaryMuscles, limit: 3))
                            .font(.caption)
                            .foregroundStyle(
                                .white.opacity(0.78)
                            )
                            .lineLimit(1)
                        }
                    }
                    .padding(16)
                    .allowsHitTesting(false)

                }

                if pages.count > 1 {
                    VStack {
                        HStack {
                            Spacer()

                            Text(
                                "\(selectedPage + 1) / \(pages.count)"
                            )
                            .font(
                                .caption2
                                    .monospacedDigit()
                                    .weight(.bold)
                            )
                            .foregroundStyle(.white)
                            .padding(
                                .horizontal,
                                9
                            )
                            .padding(
                                .vertical,
                                5
                            )
                            .background(
                                Color.black
                                    .opacity(0.30),
                                in: Capsule()
                            )
                            .background(
                                .ultraThinMaterial,
                                in: Capsule()
                            )
                        }

                        Spacer()

                        HStack(spacing: 5) {
                            Spacer()

                            ForEach(
                                pages.indices,
                                id: \.self
                            ) { index in
                                Capsule()
                                    .fill(
                                        index ==
                                            selectedPage
                                            ? (showingMusclePage ? ATHLTHPlanDesign.ink : Color.white)
                                            : (showingMusclePage ? ATHLTHPlanDesign.ink : Color.white)
                                                .opacity(0.42)
                                    )
                                    .frame(
                                        width:
                                            index ==
                                                selectedPage
                                                ? 15
                                                : 5,
                                        height: 5
                                    )
                                    .animation(
                                        reduceMotion ? nil : .easeOut(duration: 0.18),
                                        value: focusedExerciseMediaIndex
                                    )
                            }
                        }
                    }
                    .padding(12)
                    .allowsHitTesting(false)
                }
            }
            .overlay(
                alignment: .topLeading
            ) {
                if let pr =
                        focusedExercisePRHint(
                            exercise
                        ) {
                    HStack(spacing: 5) {
                        Image(
                            systemName:
                                "trophy.fill"
                        )
                        .font(.caption2)

                        Text(pr.label)
                            .font(
                                .caption2
                                    .weight(.bold)
                            )

                        Text(pr.value)
                            .font(
                                .caption2
                                    .monospacedDigit()
                                    .weight(.semibold)
                            )
                    }
                    .foregroundStyle(
                        ATHLTHTheme
                            .premiumGold
                    )
                    .padding(
                        .horizontal,
                        9
                    )
                    .padding(
                        .vertical,
                        6
                    )
                    .background(
                        Color.black
                            .opacity(0.28),
                        in: Capsule()
                    )
                    .background(
                        .ultraThinMaterial,
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .stroke(
                                ATHLTHTheme
                                    .premiumGold
                                    .opacity(0.34),
                                lineWidth: 0.8
                            )
                    }
                    .padding(12)
                    .accessibilityLabel(
                        ATHLTHLocalization.choose(
                            english:
                                "Personal record, \(pr.label), \(pr.value)",
                            norwegian:
                                "Personlig rekord, \(pr.label), \(pr.value)"
                        )
                    )
                }
            }

            if exercise.targetSpeedKilometersPerHour != nil ||
                exercise.targetHeartRateZone != nil {
                HStack(spacing: 8) {
                    if let speed = exercise.targetSpeedKilometersPerHour {
                        Label(
                            String(format: ATHLTHLocalization.choose(english: "Target speed %.1f km/h", norwegian: "Målfart %.1f km/t"), speed),
                            systemImage: "speedometer"
                        )
                    }
                    if let zone = exercise.targetHeartRateZone {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Target zone \(zone)",
                                norwegian: "Målsone \(zone)"
                            ),
                            systemImage: "heart.text.square"
                        )
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    ATHLTHTheme.premiumGoldSoft,
                    in: RoundedRectangle(cornerRadius: 13)
                )
            }

            focusedExerciseInstructionDisclosure(
                exercise
            )

            HStack(spacing: 0) {
                focusedHeroMetric(
                    value:
                        "\((strength.currentSet?.setNumber) ?? max(exercise.sets.count, 1)) / \(max(exercise.sets.count, 1))",
                    label:
                        ATHLTHLocalization.choose(
                            english: "SET",
                            norwegian: "SETT"
                        ),
                    icon:
                        "list.number"
                )

                focusedHeroDivider

                focusedHeroMetric(
                    value:
                        currentStrengthTargetKind == .time
                            ? TimeInterval(
                                strength
                                    .draftDurationSeconds
                            )
                            .clockDuration
                            : "\(strength.draftReps)",
                    label:
                        focusedTargetLabel,
                    icon:
                        currentStrengthTargetKind == .time
                            ? "timer"
                            : "repeat"
                )

                focusedHeroDivider

                if isCurrentStrengthTreadmill {
                    focusedHeroMetric(
                        value: String(
                            format: "%.1f",
                            strength.draftTreadmillSpeedKilometersPerHour
                        ),
                        label: "KM/T",
                        icon: "speedometer"
                    )
                    focusedHeroDivider
                    focusedHeroMetric(
                        value: String(
                            format: "%.1f%%",
                            strength.draftTreadmillInclinePercent
                        ),
                        label: ATHLTHLocalization.choose(
                            english: "INCLINE", norwegian: "STIGN."
                        ),
                        icon: "mountain.2"
                    )
                } else {
                focusedHeroMetric(
                    value: currentStrengthLoadKind == .weightKilograms &&
                            !strength.currentSetRecordsWeight ? "—" :
                        currentStrengthLoadKind ==
                            .resistanceLevel
                            ? "\(strength.draftResistanceLevel)"
                            : formatWeight(
                                strength
                                    .draftWeightKilograms
                            ) + " kg",
                    label:
                        currentStrengthLoadKind == .weightKilograms &&
                            !strength.currentSetRecordsWeight
                            ? ATHLTHLocalization.choose(
                                english: "NO WEIGHT", norwegian: "UTEN VEKT"
                            )
                            : currentStrengthLoadKind == .resistanceLevel
                            ? ATHLTHLocalization.choose(
                                english: "RESIST.",
                                norwegian: "MOTST."
                            )
                            : currentBarWeightKilograms == nil
                                ? ATHLTHLocalization.choose(
                                    english: "WEIGHT", norwegian: "VEKT"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "TOTAL", norwegian: "TOTAL"
                                ),
                    icon:
                        currentStrengthLoadKind ==
                            .resistanceLevel
                            ? "dial.medium"
                            : "scalemass"
                )

                focusedHeroDivider

                focusedHeroMetric(
                    value:
                        "\(strength.draftRestSeconds)s",
                    label:
                        ATHLTHLocalization.choose(
                            english: "REST",
                            norwegian: "PAUSE"
                        ),
                    icon: "timer"
                )
                }
            }
            .padding(.vertical, 12)
            .background(ATHLTHPlanDesign.surface)
        }
        .clipShape(
            RoundedRectangle(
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
                ATHLTHPlanDesign.warmDivider,
                lineWidth: 0.8
            )
        }
        .shadow(
            color:
                Color.black
                    .opacity(0.06),
            radius: 18,
            y: 8
        )
    }


    @ViewBuilder
    private func focusedExerciseMediaCarousel(
        _ exercise: StrengthExerciseLog,
        pages: [ATHLTHLiveStrengthGalleryPage]
    ) -> some View {
        if pages.count > 1 {
            TabView(selection: $focusedExerciseMediaIndex) {
                ForEach(pages.indices, id: \.self) { index in
                    focusedExerciseGalleryPage(pages[index], exercise: exercise)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .onChange(of: pages.count) { _, count in
                if focusedExerciseMediaIndex >= count {
                    focusedExerciseMediaIndex = max(0, count - 1)
                }
            }
        } else if let page = pages.first {
            focusedExerciseGalleryPage(page, exercise: exercise)
        }
    }

    @ViewBuilder
    private func focusedExerciseGalleryPage(
        _ page: ATHLTHLiveStrengthGalleryPage,
        exercise: StrengthExerciseLog
    ) -> some View {
        switch page {
        case .artwork(let url):
            focusedExerciseArtwork(url: url, exercise: exercise)
        case .placeholder:
            focusedExerciseArtworkFallback(exercise)
        case .muscles:
            // Reuse the library's existing front/back muscle illustration.
            // No additional image download or duplicate instruction card.
            ExerciseMuscleGalleryTile(
                primaryMuscles: exercise.exercise.primaryMuscles,
                secondaryMuscles: exercise.exercise.secondaryMuscles ?? [],
                size: 190
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ATHLTHTheme.card)
            .accessibilityIdentifier("athlth-live-strength-muscle-gallery")
        }
    }

    @ViewBuilder
    private func focusedExerciseArtwork(
        url: URL,
        exercise: StrengthExerciseLog
    ) -> some View {
        if url.isFileURL,
           let image =
                UIImage(
                    contentsOfFile:
                        url.path
                ) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ATHLTHStorageImage(
                url: url
            ) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()

                case .failure:
                    focusedExerciseArtworkFallback(
                        exercise
                    )

                case .empty:
                    ZStack {
                        focusedExerciseArtworkFallback(
                            exercise
                        )

                        ProgressView()
                            .tint(
                                ATHLTHTheme
                                    .accentDeep
                            )
                    }

                @unknown default:
                    focusedExerciseArtworkFallback(
                        exercise
                    )
                }
            }
        }
    }

    private func focusedExerciseMediaURLs(
        _ exercise: StrengthExerciseLog
    ) -> [URL] {
        var values: [URL] = []

        func appendUnique(
            _ url: URL?
        ) {
            guard let url,
                  !values.contains(
                    where: {
                        $0.absoluteString ==
                            url.absoluteString
                    }
                  )
            else {
                return
            }

            values.append(url)
        }

        if let entry =
                focusedExerciseLibraryEntry(
                    exercise
                ) {
            // RepDB commonly exposes start + peak frames. Keep that
            // movement order instead of showing arbitrary alternate art.
            appendUnique(
                entry.imageStartURL
            )
            appendUnique(
                entry.imagePeakURL
            )
            appendUnique(
                entry.exercise.imageURL
            )
        }

        appendUnique(
            exercise.exercise.imageURL
        )

        return values
    }

    private func liveStrengthGhostCard(
        _ ghost: ATHLTHExerciseProgress.GhostReference, exercise: StrengthExerciseLog
    ) -> some View {
        let progress = ATHLTHExerciseProgress.GhostProgress(sets: exercise.sets)
        let reference = ghost.result
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Ghost", systemImage: "flag.checkered")
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Spacer()
                Button {
                    strength.clearGhostReference(workoutID: ghost.workoutID, exerciseID: exercise.id)
                } label: {
                    Image(systemName: "xmark.circle")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Remove Ghost", norwegian: "Fjern Ghost"))
            }
            Text(reference.date.formatted(date: .abbreviated, time: .omitted) + " · " + reference.workoutTitle)
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            ProgressView(value: progress.setProgress(against: reference))
                .tint(ATHLTHPlanDesign.accentInk)
            HStack {
                Text(ATHLTHLocalization.choose(english: "Completed sets", norwegian: "Fullførte sett"))
                Spacer()
                Text("\(progress.sets) / \(reference.completedSets)").monospacedDigit()
            }
            HStack {
                Text(ATHLTHLocalization.choose(english: "Repetitions", norwegian: "Repetisjoner"))
                Spacer()
                Text("\(progress.reps) / \(reference.repetitions)").monospacedDigit()
            }
            if reference.volumeKilograms > 0, progress.volume.isFinite {
                HStack {
                    Text(ATHLTHLocalization.choose(english: "Recorded volume", norwegian: "Registrert volum"))
                    Spacer()
                    Text(String(format: "%.0f / %.0f kg", progress.volume, reference.volumeKilograms))
                        .monospacedDigit()
                }
            }
            Text(ATHLTHLocalization.choose(
                english: "Historical comparison only. Follow your planned load; do not increase it just to beat Ghost.",
                norwegian: "Historisk sammenligning. Følg planlagt belastning; ikke øk vekten bare for å slå Ghost."))
                .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .font(.subheadline)
        .padding(14)
        .athlthTrainPaper()
        .accessibilityIdentifier("athlth-live-strength-ghost")
    }

    private func focusedExerciseLibraryEntry(
        _ exercise: StrengthExerciseLog
    ) -> ExerciseLibraryEntry? {
        exerciseLibrary.entryForLiveArtwork(exercise.exercise)
    }

    private func focusedExerciseInstructionSteps(
        _ exercise: StrengthExerciseLog
    ) -> [String] {
        // Reuse the same reviewed Norwegian text / on-device translation
        // pipeline as the exercise library. Do not render stale English
        // workout snapshots ahead of the translated catalog source.
        if let entry = focusedExerciseLibraryEntry(exercise) {
            let localized = exerciseLibrary.localizedExerciseInstructions(entry)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !localized.isEmpty { return localized }
        }
        return exercise.exercise.instructions.compactMap { raw in
            let step = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !step.isEmpty else { return nil }
            return norwegianTranslations.translated(step) ?? step
        }
    }

    private func focusedExerciseSummary(
        _ exercise: StrengthExerciseLog
    ) -> String? {
        let value = focusedExerciseLibraryEntry(exercise)
            .flatMap(exerciseLibrary.localizedExerciseSummary)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let value,
              !value.isEmpty
        else {
            return nil
        }

        return value
    }

    private func focusedExerciseTips(
        _ exercise: StrengthExerciseLog
    ) -> [String] {
        focusedExerciseLibraryEntry(exercise)
            .map(exerciseLibrary.localizedExerciseTips)?
        .map {
            $0.trimmingCharacters(
                in:
                    .whitespacesAndNewlines
            )
        }
        .filter {
            !$0.isEmpty
        } ?? []
    }

    private func focusedExercisePRHint(
        _ exercise: StrengthExerciseLog
    ) -> (
        label: String,
        value: String
    )? {
        func normalized(
            _ value: String
        ) -> String {
            value
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )
                .folding(
                    options: [
                        .diacriticInsensitive,
                        .caseInsensitive
                    ],
                    locale: .current
                )
                .lowercased()
        }

        let exerciseKey =
            normalized(
                exercise.exercise.name
            )
        let targetReps =
            strength.currentSet?
                .plannedReps ??
            strength.draftReps

        if targetReps > 0,
           let exact =
                strength
                    .repPersonalRecords
                    .first(
                        where: {
                            normalized(
                                $0.exerciseName
                            ) == exerciseKey &&
                            $0.reps ==
                                targetReps
                        }
                    ) {
            if exact.weightKilograms > 0 {
                return (
                    label:
                        "(targetReps)RM",
                    value:
                        formatWeight(
                            exact
                                .weightKilograms
                        ) + " kg"
                )
            }

            return (
                label:
                    ATHLTHLocalization.choose(
                        english: "Rep PR",
                        norwegian: "Rep-PR"
                    ),
                value:
                    "(exact.reps) reps"
            )
        }

        if let heaviest =
                strength
                    .personalRecords
                    .first(
                        where: {
                            $0.kind ==
                                .heaviestSet &&
                            normalized(
                                $0.title
                            ) == exerciseKey
                        }
                    ) {
            return (
                label:
                    ATHLTHLocalization.choose(
                        english: "PR",
                        norwegian: "PR"
                    ),
                value:
                    heaviest.value
            )
        }

        return nil
    }

    private func focusedExerciseVideoURL(_ exercise: StrengthExerciseLog) -> URL? {
        // Snapshots preserve demonstrations even when a custom exercise changes.
        exercise.exercise.videoURL ??
            focusedExerciseLibraryEntry(exercise)?.exercise.videoURL
    }

    private func focusedExerciseInstructionDisclosure(
        _ exercise: StrengthExerciseLog
    ) -> some View {
        let steps =
            focusedExerciseInstructionSteps(
                exercise
            )
        let tips =
            focusedExerciseTips(
                exercise
            )
        let summary =
            focusedExerciseSummary(
                exercise
            )
        let demoURL = focusedExerciseVideoURL(exercise)

        return VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    showingExerciseInstructions
                        .toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(
                        systemName:
                            "book.pages.fill"
                    )
                    .font(.subheadline)
                    .foregroundStyle(
                        ATHLTHTheme.vitality
                    )
                    .frame(
                        width: 30,
                        height: 30
                    )
                    .background(
                        ATHLTHTheme
                            .vitalitySoft,
                        in: RoundedRectangle(
                            cornerRadius: 10,
                            style:
                                .continuous
                        )
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 2
                    ) {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "How to do this exercise",
                                norwegian:
                                    "Slik gjør du øvelsen"
                            )
                        )
                        .font(
                            .subheadline
                                .weight(
                                    .semibold
                                )
                        )
                        .foregroundStyle(
                            ATHLTHTheme.primaryText
                        )

                        Text(
                            steps.isEmpty
                                ? ATHLTHLocalization.choose(
                                    english:
                                        "Description",
                                    norwegian:
                                        "Beskrivelse"
                                )
                                : ATHLTHLocalization.format(
                                    english:
                                        "%d steps",
                                    norwegian:
                                        "%d steg",
                                    steps.count
                                )
                        )
                        .font(.caption2)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                    }

                    Spacer()

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                showingExerciseInstructions
                                    ? "Less"
                                    : "Show",
                            norwegian:
                                showingExerciseInstructions
                                    ? "Skjul"
                                    : "Vis"
                        )
                    )
                    .font(
                        .caption
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme.accentDeep
                    )

                    Image(
                        systemName:
                            showingExerciseInstructions
                                ? "chevron.up"
                                : "chevron.down"
                    )
                    .font(.caption.bold())
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }
                .padding(
                    .horizontal,
                    14
                )
                .padding(
                    .vertical,
                    11
                )
            }
            .buttonStyle(.plain)

            if showingExerciseInstructions {
                Divider()
                    .overlay(
                        ATHLTHTheme.divider
                    )

                VStack(
                    alignment: .leading,
                    spacing: 12
                ) {
                    if let demoURL {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Demonstration",
                                    norwegian: "Demonstrasjon"
                                ),
                                systemImage: "play.rectangle"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)

                            // Play only when instructions are expanded, never automatically
                            // while the athlete is recording or resting.
                            VideoPlayer(player: AVPlayer(url: demoURL))
                                .frame(height: 190)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .id(demoURL)
                        }
                    }

                    if ATHLTHLocalization.isNorwegian,
                       let entry = focusedExerciseLibraryEntry(exercise),
                       entry.source == .repDB,
                       instructionLanguageStatus == .supported,
                       instructionTranslationConfig == nil {
                        Button {
                            instructionTranslationConfig =
                                NorwegianExerciseAutoTranslation.configuration()
                        } label: {
                            Label("Oversett instruksjonene til norsk",
                                  systemImage: "character.book.closed")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .accessibilityHint("Laster ned språkressurser etter godkjenning.")
                    }

                    if let summary {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                            .fixedSize(
                                horizontal:
                                    false,
                                vertical: true
                            )
                    }

                    if !steps.isEmpty {
                        VStack(
                            alignment: .leading,
                            spacing: 10
                        ) {
                            ForEach(
                                Array(
                                    steps.enumerated()
                                ),
                                id: \.offset
                            ) { index, step in
                                HStack(
                                    alignment: .top,
                                    spacing: 10
                                ) {
                                    Text(
                                        "\(index + 1)"
                                    )
                                    .font(
                                        .caption2
                                            .monospacedDigit()
                                            .weight(
                                                .bold
                                            )
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .vitality
                                    )
                                    .frame(
                                        width: 24,
                                        height: 24
                                    )
                                    .background(
                                        ATHLTHTheme
                                            .vitalitySoft,
                                        in: Circle()
                                    )

                                    Text(step)
                                        .font(
                                            .subheadline
                                        )
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .primaryText
                                        )
                                        .fixedSize(
                                            horizontal:
                                                false,
                                            vertical:
                                                true
                                        )
                                }
                            }
                        }
                    }

                    if !tips.isEmpty {
                        Divider()

                        VStack(
                            alignment: .leading,
                            spacing: 7
                        ) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Tips",
                                    norwegian: "Tips"
                                ),
                                systemImage:
                                    "sparkles"
                            )
                            .font(
                                .caption
                                    .weight(.bold)
                            )
                            .foregroundStyle(
                                ATHLTHTheme.vitality
                            )

                            ForEach(
                                Array(
                                    tips.enumerated()
                                ),
                                id: \.offset
                            ) { _, tip in
                                HStack(
                                    alignment: .top,
                                    spacing: 7
                                ) {
                                    Circle()
                                        .fill(
                                            ATHLTHTheme
                                                .premiumGold
                                        )
                                        .frame(
                                            width: 5,
                                            height: 5
                                        )
                                        .padding(
                                            .top,
                                            6
                                        )

                                    Text(tip)
                                        .font(.caption)
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .mutedText
                                        )
                                }
                            }
                        }
                    }

                    if demoURL == nil &&
                        summary == nil &&
                        steps.isEmpty &&
                        tips.isEmpty {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "No exercise description is available yet.",
                                norwegian:
                                    "Det finnes ingen øvelsesbeskrivelse ennå."
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                    }
                }
                .padding(
                    .horizontal,
                    14
                )
                .padding(
                    .top,
                    12
                )
                .padding(
                    .bottom,
                    14
                )
                .transition(
                    .opacity.combined(
                        with:
                            .move(
                                edge: .top
                            )
                    )
                )
            }
        }
        .background(
            Color.white
                .opacity(0.94)
        )
    }

    private func focusedExerciseArtworkFallback(
        _ exercise: StrengthExerciseLog
    ) -> some View {
        ZStack {
            LinearGradient(
                colors: [
                    ATHLTHTheme
                        .accentSoft,
                    ATHLTHTheme
                        .premiumGoldSoft
                ],
                startPoint:
                    .topLeading,
                endPoint:
                    .bottomTrailing
            )

            Image(
                systemName:
                    "figure.strengthtraining.traditional"
            )
            .font(
                .system(
                    size: 72,
                    weight: .light
                )
            )
            .foregroundStyle(
                ATHLTHTheme
                    .accentDeep
                    .opacity(0.55)
            )
        }
    }

    private func focusedHeroMetric(
        value: String,
        label: String,
        icon: String
    ) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(
                    .system(
                        size: 10,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .accentDeep
                )

            Text(value)
                .font(
                    .system(
                        size: 13,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .monospacedDigit()
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )
                .lineLimit(1)
                .minimumScaleFactor(0.68)

            Text(label)
                .font(
                    .system(
                        size: 10,
                        weight: .bold
                    )
                ).minimumScaleFactor(0.8)
                .tracking(0.6)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
        }
        .frame(maxWidth: .infinity)
    }

    private var focusedHeroDivider:
        some View {
        Rectangle()
            .fill(
                ATHLTHTheme.divider
            )
            .frame(
                width: 0.5,
                height: 44
            )
    }

    private func focusedProgressionHint(
        _ suggestion:
            StrengthProgressionSuggestion
    ) -> some View {
        HStack(spacing: 10) {
            Image(
                systemName:
                    suggestion
                        .suggestedWeightKilograms >
                    suggestion
                        .previousWeightKilograms +
                    0.01
                        ? "arrow.up.right.circle.fill"
                        : "chart.line.uptrend.xyaxis"
            )
            .font(.title3)
            .foregroundStyle(
                ATHLTHTheme.vitality
            )
            .frame(
                width: 34,
                height: 34
            )
            .background(
                ATHLTHTheme.vitality
                    .opacity(0.10),
                in: Circle()
            )

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "ATHLTH Coach · Last \(formatWeight(suggestion.previousWeightKilograms)) kg × \(suggestion.previousReps)",
                        norwegian:
                            "ATHLTH Coach · Sist \(formatWeight(suggestion.previousWeightKilograms)) kg × \(suggestion.previousReps)"
                    )
                )
                .font(
                    .caption
                        .weight(.semibold)
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )

                Text(
                    focusedProgressionTrendText(
                        suggestion
                    )
                )
                .font(.caption2)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
                .lineLimit(2)
            }

            Spacer(minLength: 4)

            Button(
                ATHLTHLocalization.choose(
                    english: "Use",
                    norwegian: "Bruk"
                )
            ) {
                strength.setDraft(
                    reps:
                        suggestion
                            .suggestedReps,
                    weightKilograms:
                        suggestion
                            .suggestedWeightKilograms
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(
            .horizontal,
            12
        )
        .padding(
            .vertical,
            10
        )
        .background(
            ATHLTHTheme
                .surfaceSage
                .opacity(0.72),
            in:
                RoundedRectangle(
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
                ATHLTHTheme.vitality
                    .opacity(0.14),
                lineWidth: 1
            )
        }
    }

    private func focusedProgressionTrendText(
        _ suggestion:
            StrengthProgressionSuggestion
    ) -> String {
        switch suggestion.recentTrend {
        case let .readyRepeated(
            readySessions,
            totalSessions
        ):
            return
                ATHLTHLocalization.format(
                    english:
                        "You had reps in reserve in %d of your last %d sessions. A small increase to %@ kg looks reasonable.",
                    norwegian:
                        "Du hadde kapasitet igjen i %d av de siste %d øktene. En liten økning til %@ kg ser fornuftig ut.",
                    readySessions,
                    totalSessions,
                    formatWeight(
                        suggestion
                            .suggestedWeightKilograms
                    )
                )

        case let .readyLatest(
            totalSessions
        ):
            return
                ATHLTHLocalization.format(
                    english:
                        "The latest of your last %d sessions looked controlled. %@ kg can be worth trying if warm-up feels good.",
                    norwegian:
                        "Den siste av de siste %d øktene så kontrollert ut. %@ kg kan være verdt å prøve hvis oppvarmingen kjennes bra.",
                    totalSessions,
                    formatWeight(
                        suggestion
                            .suggestedWeightKilograms
                    )
                )

        case let .improving(
            totalSessions
        ):
            return
                ATHLTHLocalization.format(
                    english:
                        "Load has progressed across your last %d sessions. Keep building gradually.",
                    norwegian:
                        "Belastningen har økt gjennom de siste %d øktene. Fortsett gradvis.",
                    totalSessions
                )

        case let .stable(
            totalSessions
        ):
            return
                ATHLTHLocalization.format(
                    english:
                        "Your last %d sessions are fairly stable. %@",
                    norwegian:
                        "De siste %d øktene er ganske stabile. %@",
                    totalSessions,
                    suggestion.reason ?? ""
                )

        case let .heavy(
            totalSessions
        ):
            return
                ATHLTHLocalization.format(
                    english:
                        "The latest of your last %d sessions was very hard. %@",
                    norwegian:
                        "Den siste av de siste %d øktene var svært tung. %@",
                    totalSessions,
                    suggestion.reason ?? ""
                )

        case nil:
            return
                suggestion.reason ??
                ATHLTHLocalization.choose(
                    english:
                        "Use the previous session as a reference and adjust by feel.",
                    norwegian:
                        "Bruk forrige økt som referanse og juster etter dagsform."
                )
        }
    }

    private func toggleStrengthDockDetails(for workoutID: UUID) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            hiddenStrengthDockWorkoutID = hiddenStrengthDockWorkoutID == workoutID
                ? nil : workoutID
        }
    }

    /// A single shared action surface is used for runs and strength.
    /// Strength-specific load/repetition editors remain inside its content
    /// slot, while the same main and secondary buttons handle progression.
    /// No new recording, clock or completed set is created by the dock.
    @ViewBuilder
    private func strengthLiveDock(
        workout: StrengthWorkoutLog
    ) -> some View {
        if strength.isFreeTrainingBetweenExercises || workout.exercises.isEmpty {
            ATHLTHLiveWorkoutBottomDock(
                mode: .strengthAddExercise,
                subtitle: workout.title,
                onPrimary: { showingExerciseLibrary = true },
                detailsCollapsed: hiddenStrengthDockWorkoutID == workout.id,
                onCollapse: { toggleStrengthDockDetails(for: workout.id) }
            ) {
                EmptyView()
            }
        } else if let exercise = strength.currentExercise,
                  exercise.isEmbeddedRunningInterval != true {
            if workout.exercises.allSatisfy(\.isCompleted) {
                ATHLTHLiveWorkoutBottomDock(
                    mode: .strengthFinish,
                    subtitle: workout.title,
                    primaryDisabled: finishInProgress,
                    onPrimary: { showingFinishConfirmation = true },
                    onSecondary: {
                        if workout.captureDevice == .iPhone { activeSummaryWorkoutID = workout.id }
                        else { showingExerciseQueue = true }
                    },
                    detailsCollapsed: hiddenStrengthDockWorkoutID == workout.id,
                    onCollapse: { toggleStrengthDockDetails(for: workout.id) }
                ) {
                    EmptyView()
                }
            } else if strength.currentExerciseAllSetsCompleted &&
                      strength.isResting {
                // A completed exercise may still have an active rest clock.
                // Next exercise never records or starts a completed set.
                ATHLTHLiveWorkoutBottomDock(
                    mode: .strengthExerciseRest,
                    subtitle: strength.nextPendingExercise?.exercise.name,
                    primaryDisabled: !strength.hasNextExercise || isWaitingForTrainingPartner,
                    onPrimary: { strength.moveToNextExercise() },
                    onSecondary: { strength.addRest(seconds: 30) },
                    detailsCollapsed: hiddenStrengthDockWorkoutID == workout.id,
                    onCollapse: { toggleStrengthDockDetails(for: workout.id) }
                ) {
                    strengthRestTimeDetail
                }
            } else if strength.currentExerciseAllSetsCompleted {
                ATHLTHLiveWorkoutBottomDock(
                    mode: .strengthNextExercise,
                    subtitle: strength.nextPendingExercise?.exercise.name,
                    primaryDisabled: !strength.hasNextExercise || isWaitingForTrainingPartner,
                    onPrimary: { strength.moveToNextExercise() },
                    onSecondary: { showingExerciseQueue = true },
                    detailsCollapsed: hiddenStrengthDockWorkoutID == workout.id,
                    onCollapse: { toggleStrengthDockDetails(for: workout.id) }
                ) {
                    EmptyView()
                }
            } else if strength.isResting {
                ATHLTHLiveWorkoutBottomDock(
                    mode: .strengthRest,
                    subtitle: ATHLTHLocalization.format(
                        english: "Set %d of %d",
                        norwegian: "Sett %d av %d",
                        strength.currentSet?.setNumber ??
                            min(strength.currentSetIndex + 1, exercise.sets.count),
                        max(exercise.sets.count, 1)
                    ),
                    onPrimary: {
                        strength.skipRest()
                        // A timed set also needs the countdown. A rep-based
                        // set only starts its effort clock through skipRest.
                        if strength.currentSet?.resolvedTargetKind == .time {
                            strength.startOrResumeTimedSet()
                        }
                    },
                    onSecondary: { strength.addRest(seconds: 30) },
                    detailsCollapsed: hiddenStrengthDockWorkoutID == workout.id,
                    onCollapse: { toggleStrengthDockDetails(for: workout.id) }
                ) {
                    strengthRestTimeDetail
                }
            } else {
                let needsStart = strength.currentSetEffortClock == nil ||
                    (currentStrengthTargetKind == .time &&
                     strength.currentTimedSetCountdown?.isRunning != true)
                let selectedSetID = strength.currentSet?.id
                let retainedSkips = exercise.sets.filter { $0.skippedAt != nil }.count
                let originalSetCount = exercise.sets.count +
                    max(0, (exercise.skippedPlannedSetCount ?? 0) - retainedSkips)
                ATHLTHLiveWorkoutBottomDock(
                    mode: needsStart ? .strengthReady : .strengthWorking,
                    subtitle: ATHLTHLocalization.format(
                        english: "Set %d of %d",
                        norwegian: "Sett %d av %d",
                        strength.currentSet?.setNumber ?? 1,
                        max(originalSetCount, 1)
                    ),
                    primaryDisabled: strength.currentSet == nil,
                    secondaryDisabled: selectedSetID == nil || finishInProgress,
                    skipsCurrentSet: true,
                    onPrimary: {
                        if needsStart {
                            if currentStrengthTargetKind == .time {
                                strength.startOrResumeTimedSet()
                            } else {
                                strength.startCurrentSetEffort()
                            }
                        } else {
                            strength.completeCurrentDraftSet()
                        }
                    },
                    onSecondary: {
                        // A delayed tap must never skip a different set
                        // after Watch or the group clock advances the workout.
                        guard let selectedSetID,
                              let active = strength.activeWorkout,
                              active.id == workout.id,
                              canLogOnIPhone(active),
                              !finishInProgress,
                              strength.currentExercise?.id == exercise.id,
                              strength.currentSet?.id == selectedSetID,
                              !strength.isResting else { return }
                        _ = strength.skipCurrentSet()
                    },
                    detailsCollapsed: hiddenStrengthDockWorkoutID == workout.id,
                    onCollapse: { toggleStrengthDockDetails(for: workout.id) }
                ) {
                    strengthEditableSetDetails(exercise: exercise)
                }
            }
        }
        // An embedded treadmill/running interval keeps its specialized
        // controls until hybrid execution is migrated in a later phase.
    }

    /// The one date-anchored rest countdown is read from StrengthWorkoutStore.
    /// Rest is a manual gate: zero does not auto-complete or start a new set.
    private var strengthRestTimeDetail: some View {
        VStack(alignment: .leading, spacing: 2) {
            strengthRestClock
            Toggle(isOn: Binding(
                get: { strength.restContinuesAutomatically },
                set: { strength.setRestContinuesAutomatically($0) }
            )) {
                Text(ATHLTHLocalization.choose(
                    english: "Start next automatically", norwegian: "Start neste automatisk"
                ))
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .tint(ATHLTHTheme.premiumGold)
            .frame(minHeight: 44)
            .accessibilityIdentifier("athlth-rest-auto-continue")
        }
    }

    private var strengthRestClock: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let remaining = (strength.restEndsAt ?? tick.date)
                .timeIntervalSince(tick.date)
            HStack(spacing: 10) {
                Image(systemName: "hourglass")
                    .foregroundStyle(ATHLTHTheme.premiumGold)
                Text(ATHLTHLocalization.choose(
                    english: "Remaining rest", norwegian: "Gjenstående pause"
                ))
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Spacer(minLength: 6)
                Text(remaining >= 0
                    ? remaining.clockDuration
                    : "+" + abs(remaining).clockDuration)
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityLabel(remaining >= 0
                        ? ATHLTHLocalization.choose(
                            english: "Time remaining in rest",
                            norwegian: "Tid igjen av pausen"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Extra rest time",
                            norwegian: "Ekstra pausetid"
                        ))
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    /// Keep the existing workout-specific inputs when replacing the old
    /// strength footer. Load editing, resistance, barbell/plate totals,
    /// actual effort and timed-set countdown retain their original stores.
    private func strengthEditableSetDetails(
        exercise: StrengthExerciseLog
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(ATHLTHLocalization.format(
                        english: "Set %d / %d",
                        norwegian: "Sett %d / %d",
                        strength.currentSet?.setNumber ?? 1,
                        max(exercise.sets.count, 1)
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer()
                    if exercise.isEmbeddedRunningInterval != true &&
                        strength.currentSet?.hybridPhaseKind == nil &&
                        strength.currentSet?.hybridTargetDistanceMeters == nil {
                        perSideChip(exercise.isPerSide)
                    }
                    if StrengthBarbellExercisePolicy.usesBar(exercise),
                       currentStrengthLoadKind == .weightKilograms {
                        Menu {
                            Button {
                                editingBarMass = StrengthBarMassEditTarget(
                                    exerciseID: exercise.id,
                                    kilograms: exercise.barWeightKilograms ??
                                        strength.suggestedBarWeight(for: exercise)
                                )
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Custom bar weight",
                                        norwegian: "Egendefinert stangvekt"
                                    ),
                                    systemImage: "pencil"
                                )
                            }
                            Divider()
                            ForEach(
                                StrengthBarWeightPreferences.supportedMasses,
                                id: \.self
                            ) { mass in
                                Button(String(format: "%g kg", mass)) {
                                    _ = strength.setActiveExerciseBarWeight(
                                        exercise.id, kilograms: mass
                                    )
                                }
                            }
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Bar ", norwegian: "Stang "
                                ) + String(format: "%g kg", exercise.barWeightKilograms ??
                                    strength.suggestedBarWeight(for: exercise)),
                                systemImage: "scalemass"
                            )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Bar weight. Enter plates separately; total is calculated.",
                            norwegian: "Stangvekt. Legg inn skiver separat; totalen beregnes."
                        ))
                    }
                }

                HStack(spacing: 10) {
                    if currentStrengthLoadKind == .resistanceLevel {
                        compactLiveIntegerMetric(
                            title: ATHLTHLocalization.choose(
                                english: "Resistance", norwegian: "Motstand"),
                            value: draftResistanceBinding, step: 1
                        )
                    } else if strength.currentSetRecordsWeight {
                        compactLiveDecimalMetric(
                            title: currentBarWeightKilograms == nil
                                ? ATHLTHLocalization.choose(
                                    english: "Weight", norwegian: "Vekt"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Plates total", norwegian: "Skiver totalt"
                                ),
                            value: draftPlateWeightBinding, step: 2.5
                        )
                    }
                    if currentStrengthTargetKind == .time {
                        // The canonical set target remains seconds, including
                        // 15/30/45-second holds and timed strength intervals.
                        // Only the obsolete footer rounded this up to minutes.
                        compactLiveIntegerMetric(
                            title: exercise.isPerSide
                                ? ATHLTHLocalization.choose(
                                    english: "Sec. per side", norwegian: "Sek. per side")
                                : ATHLTHLocalization.choose(
                                    english: "Seconds", norwegian: "Sekunder"),
                            value: draftDurationSecondsBinding, step: 15
                        )
                    } else {
                        compactLiveIntegerMetric(
                            title: exercise.isPerSide
                                ? ATHLTHLocalization.choose(
                                    english: "Reps per side", norwegian: "Reps per side")
                                : ATHLTHLocalization.choose(
                                    english: "Reps", norwegian: "Reps"),
                            value: draftRepsBinding, step: 1
                        )
                    }
                }

                if let bar = currentBarWeightKilograms {
                    StrengthPlatesPerSideButton(
                        totalKilograms: strength.draftWeightKilograms,
                        barKilograms: bar,
                        availablePlates: availablePlates
                    ) {
                        guard let set = strength.currentSet else { return }
                        plateCalculator = StrengthPlateCalculatorTarget(
                            exerciseID: exercise.id, setID: set.id,
                            exerciseName: exercise.exercise.displayName,
                            totalKilograms: strength.draftWeightKilograms,
                            barKilograms: bar
                        )
                    }
                    .onAppear { availablePlates = strength.availablePlates }
                }

                // Show the current execution group inside the fixed
                // controls too. The real EMOM/AMRAP clock remains in the
                // existing hero; no parallel group clock is introduced.
                if let kind = exercise.groupStyle,
                   let groupID = exercise.groupID {
                    let stations = strength.activeWorkout?.exercises.filter {
                        $0.groupID == groupID
                    } ?? []
                    let position = stations.firstIndex(where: {
                        $0.id == exercise.id
                    }) ?? 0
                    HStack(spacing: 8) {
                        Label(kind.title, systemImage: kind == .emom
                              ? "clock.arrow.circlepath"
                              : kind == .amrap ? "timer"
                              : kind == .dropSet ? "arrow.down.right"
                              : "square.stack.3d.up")
                            .font(.caption.weight(.semibold))
                        Spacer(minLength: 6)
                        Text(ATHLTHLocalization.format(
                            english: "Station %d of %d",
                            norwegian: "Stasjon %d av %d",
                            position + 1, max(stations.count, 1)
                        ))
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                    }
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityElement(children: .combine)
                }

                // Reuse the existing per-set draft bindings and checkpoint.
                // Only one configured effort metric is available at a time.
                // The choice of warm-up vs work is deliberately independent
                // from the exercise's saved prescription.
                if strength.activeWorkout?.trackingMode == .advanced {
                    HStack(alignment: .center, spacing: 12) {
                        Toggle(isOn: draftWarmUpBinding) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Warm-up set",
                                    norwegian: "Oppvarmingssett"
                                ),
                                systemImage: "flame"
                            )
                            .font(.caption.weight(.medium))
                        }
                        .tint(ATHLTHPlanDesign.accentInk)
                        .accessibilityIdentifier("strength-live-warm-up-toggle")

                        if currentEffortMetric == .rpe {
                            compactLiveDecimalMetric(
                                title: "RPE",
                                value: draftRPEBinding, step: 0.5
                            )
                            .frame(maxWidth: 148)
                            .accessibilityIdentifier("strength-live-rpe")
                        } else if currentEffortMetric == .rir {
                            compactLiveDecimalMetric(
                                title: "RIR",
                                value: draftRIRBinding, step: 0.5
                            )
                            .frame(maxWidth: 148)
                            .accessibilityIdentifier("strength-live-rir")
                        }
                    }
                }

                // One timer in one fixed place: the active countdown
                // replaces elapsed set time instead of stacking two clocks.
                // Timed holds without a countdown and rep-based sets show
                // the actual set-effort clock here.
                focusedSetTimingRow
        }
    }

    private func compactLiveDecimalMetric(
        title: String, value: Binding<Double>, step: Double
    ) -> some View {
        compactLiveMetric(
            title: title,
            decrement: { value.wrappedValue = max(0, value.wrappedValue - step) },
            increment: { value.wrappedValue = min(999, value.wrappedValue + step) }
        ) {
            TextField(
                "0",
                value: value,
                format: .number.precision(.fractionLength(0...1))
            )
            .keyboardType(.decimalPad)
        }
    }

    private func compactLiveIntegerMetric(
        title: String, value: Binding<Int>, step: Int
    ) -> some View {
        compactLiveMetric(
            title: title,
            decrement: { value.wrappedValue = max(0, value.wrappedValue - step) },
            increment: { value.wrappedValue = min(7_200, value.wrappedValue + step) }
        ) {
            TextField("0", value: value, format: .number)
                .keyboardType(.numberPad)
        }
    }

    private func compactLiveMetric<Content: View>(
        title: String,
        decrement: @escaping () -> Void,
        increment: @escaping () -> Void,
        @ViewBuilder input: () -> Content
    ) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            HStack(spacing: 3) {
                Button(action: decrement) {
                    Image(systemName: "minus")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                input()
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity)
                    .accessibilityHint(ATHLTHLocalization.choose(
                        english: "Enter a number or use the minus and plus buttons",
                        norwegian: "Skriv inn tall eller bruk minus- og plussknappene"
                    ))
                Button(action: increment) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .background(ATHLTHPlanDesign.warmSurface,
                        in: RoundedRectangle(cornerRadius: 15))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }

    private func focusedNumberField(
        title: String,
        value: Binding<Double>,
        suffix: String
    ) -> some View {
        premiumSetInputField(
            title: title,
            suffix: suffix,
            decrement: {
                value.wrappedValue =
                    max(
                        0,
                        value.wrappedValue - 0.5
                    )
            },
            increment: {
                value.wrappedValue =
                    min(
                        999.5,
                        value.wrappedValue + 0.5
                    )
            }
        ) {
            StrengthClearableNumericField(
                value: value,
                allowsDecimal: true
            )
        }
    }


    private func premiumSetInputField<Content: View>(
        title: String,
        suffix: String?,
        decrement: @escaping () -> Void,
        increment: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 8
        ) {
            HStack(spacing: 6) {
                Capsule()
                    .fill(
                        ATHLTHTheme
                            .premiumGold
                    )
                    .frame(
                        width: 3,
                        height: 14
                    )

                Text(title)
                    .font(
                        .caption
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
            }

            HStack(spacing: 8) {
                HStack(
                    alignment:
                        .firstTextBaseline,
                    spacing: 5
                ) {
                    content()
                        .frame(
                            minWidth: 34
                        )

                    if let suffix {
                        Text(suffix)
                            .font(
                                .subheadline
                                    .weight(.semibold)
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                    }
                }

                Spacer(minLength: 2)

                VStack(spacing: 3) {
                    Button(action: increment) {
                        Image(
                            systemName:
                                "chevron.up"
                        )
                        .font(
                            .system(
                                size: 12,
                                weight: .bold
                            )
                        )
                        .frame(
                            width: 34,
                            height: 27
                        )
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .frame(width: 22)

                    Button(action: decrement) {
                        Image(
                            systemName:
                                "chevron.down"
                        )
                        .font(
                            .system(
                                size: 12,
                                weight: .bold
                            )
                        )
                        .frame(
                            width: 34,
                            height: 27
                        )
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(
                    ATHLTHTheme
                        .accentDeep
                )
                .background(
                    .white.opacity(0.78),
                    in:
                        RoundedRectangle(
                            cornerRadius: 12,
                            style:
                                .continuous
                        )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 12,
                        style: .continuous
                    )
                    .stroke(
                        ATHLTHTheme
                            .premiumGold
                            .opacity(0.18),
                        lineWidth: 0.8
                    )
                }
            }
        }
        .padding(14)
        .frame(
            maxWidth: .infinity
        )
        .background(
            LinearGradient(
                colors: [
                    .white.opacity(0.92),
                    ATHLTHTheme
                        .premiumGold
                        .opacity(0.055)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in:
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
            .stroke(
                ATHLTHTheme
                    .premiumGold
                    .opacity(0.12),
                lineWidth: 0.8
            )
        }
        .shadow(
            color:
                Color.black
                    .opacity(0.035),
            radius: 12,
            x: 0,
            y: 6
        )
    }

    private var isCurrentStrengthTreadmill: Bool {
        strength.currentExercise.map {
            StrengthTreadmillWarmUpDefaults.isTreadmill($0.exercise.name)
        } ?? false
    }

    private var treadmillSpeedBinding: Binding<Double> {
        Binding(
            get: { strength.draftTreadmillSpeedKilometersPerHour },
            set: { strength.setDraft(treadmillSpeedKilometersPerHour: $0) }
        )
    }

    private var treadmillInclineBinding: Binding<Double> {
        Binding(
            get: { strength.draftTreadmillInclinePercent },
            set: { strength.setDraft(treadmillInclinePercent: $0) }
        )
    }

    /// Plate-only inputs are a presentation detail. The draft remains
    /// TOTAL kilograms for Watch synchronization, history and volume.
    private var focusedTargetLabel: String {
        let base = currentStrengthTargetKind == .time
            ? ATHLTHLocalization.choose(english: "TIME", norwegian: "TID")
            : "REPS"
        return strength.currentExercise?.isPerSide == true ? base + "/SIDE" : base
    }

    private func perSideChip(_ isOn: Bool) -> some View {
        Button {
            strength.setCurrentExercisePerSide(!isOn)
        } label: {
            Label(
                ATHLTHLocalization.choose(english: "Per side", norwegian: "Per side"),
                systemImage: isOn ? "checkmark" : "arrow.left.arrow.right"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(isOn ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(
                ATHLTHPlanDesign.accent.opacity(isOn ? 0.16 : 0.05),
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHOneSidedExercise.toggleTitle)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private var currentBarWeightKilograms: Double? {
        guard currentStrengthLoadKind == .weightKilograms,
              strength.currentSetRecordsWeight,
              let exercise = strength.currentExercise,
              StrengthBarbellExercisePolicy.usesBar(exercise)
        else { return nil }
        return exercise.barWeightKilograms ??
            strength.suggestedBarWeight(for: exercise)
    }

    private var draftPlateWeightBinding: Binding<Double> {
        Binding(
            get: {
                guard let bar = currentBarWeightKilograms else {
                    return strength.draftWeightKilograms
                }
                return StrengthBarbellLoad.plates(
                    totalKilograms: strength.draftWeightKilograms,
                    barKilograms: bar
                )
            },
            set: { value in
                guard value.isFinite else { return }
                let total = currentBarWeightKilograms.map {
                    StrengthBarbellLoad.total(
                        platesKilograms: value, barKilograms: $0
                    )
                } ?? max(0, value)
                strength.setDraft(weightKilograms: total)
            }
        )
    }

    private var draftResistanceBinding:
        Binding<Int> {
        Binding(
            get: {
                strength.draftResistanceLevel
            },
            set: { value in
                strength.setDraft(
                    resistanceLevel:
                        min(max(value, 1), 10)
                )
            }
        )
    }

    private var draftRepsBinding:
        Binding<Int> {
        Binding(
            get: {
                strength.draftReps
            },
            set: { value in
                strength.setDraft(
                    reps:
                        max(value, 0)
                )
            }
        )
    }


    /// A single timing slot below the exercise input controls and above
    /// the Complete Set action. Showing a countdown suppresses the separate
    /// elapsed set clock; recorded effort time is still tracked in the store.
    @ViewBuilder
    private var focusedSetTimingRow: some View {
        if currentStrengthTargetKind == .time,
           strength.currentTimedSetCountdown != nil {
            focusedTimedCountdown
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                let elapsed = strength.currentSetEffortClock?
                    .elapsedSeconds(at: tick.date) ?? 0
                HStack(spacing: 12) {
                    Image(systemName: "stopwatch")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "SET TIME",
                            norwegian: "SETTID"
                        ))
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.9)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                        Text(
                            ATHLTHLocalization.choose(
                                english: "Exercise total",
                                norwegian: "Øvelse totalt"
                            ) + " · " +
                            strength.currentExerciseMeasuredSeconds.clockDuration
                        )
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }

                    Spacer(minLength: 4)

                    Text(TimeInterval(elapsed).clockDuration)
                        .font(.system(
                            size: 25, weight: .bold, design: .rounded
                        ))
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 68)
                .background(
                    ATHLTHPlanDesign.accent.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 14)
                )
                .accessibilityElement(children: .combine)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Elapsed set time and exercise total",
                    norwegian: "Tid brukt i settet og totalt for øvelsen"
                ))
            }
        }
    }

    /// Shows the same date-anchored active countdown next to Start/Finish Set
    /// in the fixed bottom panel. This is shared by iPhone/Watch control modes.
    @ViewBuilder
    private var focusedTimedCountdown: some View {
        if let timer = strength.currentTimedSetCountdown {
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                let finished = timer.isFinished(at: tick.date)
                let side = countdownSide(timer, at: tick.date)
                let remaining = side.map { Int($0.remaining.rounded(.up)) }
                    ?? timer.secondsRemaining(at: tick.date)
                HStack(spacing: 10) {
                    Image(systemName: finished ? "checkmark.circle.fill"
                        : side?.part == .switching ? "arrow.left.arrow.right" : "timer")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Text(countdownStatusText(
                        finished: finished, isRunning: timer.isRunning, part: side?.part))
                        .font(.caption.weight(.semibold))
                        .lineLimit(2)
                    Spacer(minLength: 6)
                    Text(TimeInterval(remaining).clockDuration)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(
                    ATHLTHPlanDesign.accent.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .accessibilityElement(children: .combine)
            }
        }
    }





    private func countdownSide(
        _ timer: StrengthTimedSetCountdown,
        at date: Date
    ) -> (part: ATHLTHOneSidedExercise.TimerPart, remaining: TimeInterval)? {
        guard strength.currentExercise?.isPerSide == true,
              !timer.isFinished(at: date) else { return nil }
        return ATHLTHOneSidedExercise.timerPart(
            remaining: timer.remaining(at: date),
            perSide: ATHLTHOneSidedExercise.perSideSeconds(timerSeconds: timer.targetSeconds)
        )
    }

    private func countdownStatusText(
        finished: Bool,
        isRunning: Bool,
        part: ATHLTHOneSidedExercise.TimerPart?
    ) -> String {
        if finished {
            return ATHLTHLocalization.choose(
                english: "Time reached · finish when ready",
                norwegian: "Tiden er ute · fullfør når du vil")
        }
        if let part {
            let title = ATHLTHOneSidedExercise.timerPartTitle(part)
            guard !isRunning else { return title }
            return title + " · " + ATHLTHLocalization.choose(english: "paused", norwegian: "pauset")
        }
        return ATHLTHLocalization.choose(
            english: isRunning ? "Counting down" : "Countdown paused",
            norwegian: isRunning ? "Nedtelling pågår" : "Nedtelling pauset")
    }

    private func focusedExerciseTransition(
        workout: StrengthWorkoutLog,
        exercise: StrengthExerciseLog
    ) -> some View {
        TimelineView(
            .periodic(
                from: .now,
                by: 1
            )
        ) { context in
            let completedAt =
                exercise.completedAt ??
                context.date
            let elapsed =
                max(
                    context.date
                        .timeIntervalSince(
                            completedAt
                        ),
                    0
                )
            let rawRemaining =
                strength
                    .restEndsAt?
                    .timeIntervalSince(
                        context.date
                    ) ?? 0
            let remaining =
                max(
                    rawRemaining,
                    0
                )
            let overtime =
                max(
                    -rawRemaining,
                    0
                )
            let hasTimedRest =
                strength.restEndsAt != nil

            VStack(spacing: 0) {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            ATHLTHTheme
                                                .premiumGold
                                                .opacity(0.30),
                                            ATHLTHTheme
                                                .premiumGold
                                                .opacity(0.16)
                                        ],
                                        startPoint:
                                            .topLeading,
                                        endPoint:
                                            .bottomTrailing
                                    )
                                )
                                .frame(
                                    width: 48,
                                    height: 48
                                )

                            Image(
                                systemName:
                                    strength
                                        .hasNextExercise
                                        ? "arrow.right"
                                        : "checkmark"
                            )
                            .font(
                                .system(
                                    size: 19,
                                    weight: .bold
                                )
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .accentDeep
                            )
                        }

                        VStack(
                            alignment: .leading,
                            spacing: 3
                        ) {
                            Text(
                                strength
                                    .hasNextExercise
                                    ? ATHLTHLocalization.choose(
                                        english:
                                            "Exercise complete",
                                        norwegian:
                                            "Øvelse fullført"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english:
                                            "Workout exercises complete",
                                        norwegian:
                                            "Alle øvelser fullført"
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

                            if strength.hasNextExercise {
                                Text(
                                    ATHLTHLocalization.choose(
                                        english:
                                            "The rest is a recommendation — continue whenever you feel ready.",
                                        norwegian:
                                            "Pausen er en anbefaling – gå videre når du føler deg klar."
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                                .fixedSize(
                                    horizontal: false,
                                    vertical: true
                                )
                            }
                        }

                        Spacer()
                    }

                    if strength.hasNextExercise {
                        VStack(spacing: 6) {
                            Text(
                                remaining > 0
                                    ? remaining
                                        .clockDuration
                                    : hasTimedRest
                                        ? "+" +
                                            overtime
                                                .clockDuration
                                        : ATHLTHLocalization.choose(
                                            english: "Ready",
                                            norwegian: "Klar"
                                        )
                            )
                            .font(
                                .system(
                                    size: 52,
                                    weight: .bold,
                                    design: .rounded
                                )
                            )
                            .monospacedDigit()
                            .foregroundStyle(
                                remaining > 0
                                    ? ATHLTHTheme
                                        .primaryText
                                    : ATHLTHTheme
                                        .premiumGold
                            )

                            Text(
                                remaining > 0
                                    ? ATHLTHLocalization.choose(
                                        english:
                                            "Recommended rest",
                                        norwegian:
                                            "Anbefalt pause"
                                    )
                                    : hasTimedRest
                                        ? ATHLTHLocalization.choose(
                                            english:
                                                "Extra rest",
                                            norwegian:
                                                "Ekstra pause"
                                        )
                                        : ATHLTHLocalization.choose(
                                            english:
                                                "Continue when ready",
                                            norwegian:
                                                "Fortsett når du er klar"
                                        )
                            )
                            .font(
                                .caption
                                    .weight(.semibold)
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                        }

                        HStack(spacing: 6) {
                            Image(
                                systemName:
                                    "stopwatch"
                            )

                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Between exercises: \(elapsed.clockDuration)",
                                    norwegian:
                                        "Mellom øvelser: \(elapsed.clockDuration)"
                                )
                            )
                            .monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )

                        // The primary action is visually first and full width.
                        // The current exercise has completed all its sets;
                        // continuing enters set 1 of the *next exercise*.
                        Button {
                            strength.skipRest()
                            strength.moveToNextExercise()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.right.circle.fill")
                                    .font(.title3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ATHLTHLocalization.choose(
                                        english: "Continue to next exercise",
                                        norwegian: "Gå videre til neste øvelse"
                                    ))
                                    .font(.headline.weight(.semibold))
                                    Text(ATHLTHLocalization.choose(
                                        english: "Start set 1 of the next exercise",
                                        norwegian: "Start sett 1 i neste øvelse"
                                    ))
                                    .font(.caption)
                                    .opacity(0.86)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity, minHeight: 62)
                            .background(
                                ATHLTHTheme.accentDeep,
                                in: RoundedRectangle(
                                    cornerRadius: 18, style: .continuous
                                )
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isWaitingForTrainingPartner)
                        .accessibilityHint(ATHLTHLocalization.choose(
                            english: "Finish resting and open set one in the next exercise.",
                            norwegian: "Avslutt pausen og åpne første sett i neste øvelse."
                        ))

                        HStack(spacing: 10) {
                            Button {
                                if strength.addExtraSetToCurrentExercise() {
                                    showingWorkoutReview = false
                                }
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Extra set",
                                        norwegian: "Ekstra sett"
                                    ),
                                    systemImage: "plus.circle"
                                )
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .tint(ATHLTHTheme.accentDeep)

                            Button {
                                showingExerciseQueue = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Change exercise",
                                        norwegian: "Bytt øvelse"
                                    ),
                                    systemImage: "arrow.left.arrow.right"
                                )
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .tint(ATHLTHTheme.accentDeep)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 15) {
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.title2)
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                Text(ATHLTHLocalization.choose(
                                    english: "All exercises complete",
                                    norwegian: "Alle øvelser fullført"
                                ))
                                .font(.headline)
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            }
                            Text(ATHLTHLocalization.choose(
                                english: "Review your results or add a little more training.",
                                norwegian: "Se gjennom resultatene, eller legg til litt mer trening."
                            ))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                            Button {
                                if workout.captureDevice == .iPhone {
                                    activeSummaryWorkoutID = workout.id
                                } else {
                                    showingWorkoutReview = true
                                }
                            } label: {
                                Label(ATHLTHLocalization.choose(
                                    english: "Go to summary",
                                    norwegian: "Gå til sammendrag"
                                ), systemImage: "checkmark.circle")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(
                                    ATHLTHTheme.accentDeep,
                                    in: RoundedRectangle(cornerRadius: 17)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(ATHLTHLocalization.choose(
                                english: "Review and save your workout before ending it.",
                                norwegian: "Se over og lagre økten før den avsluttes."
                            ))

                            HStack(spacing: 7) {
                                finishedWorkoutOption(
                                    symbol: "plus.circle",
                                    title: ATHLTHLocalization.choose(
                                        english: "Add exercise", norwegian: "Legg til øvelse"
                                    )
                                ) {
                                    showingExerciseLibrary = true
                                }
                                finishedWorkoutOption(
                                    symbol: "repeat.circle",
                                    title: ATHLTHLocalization.choose(
                                        english: "Extra set", norwegian: "Ekstra sett"
                                    )
                                ) {
                                    if strength.addExtraSetToCurrentExercise() {
                                        showingWorkoutReview = false
                                    }
                                }
                                finishedWorkoutOption(
                                    symbol: "sparkles",
                                    title: ATHLTHLocalization.choose(
                                        english: "AI suggestion", norwegian: "AI-forslag"
                                    )
                                ) {
                                    showingQuickAISuggestion = true
                                }
                            }
                            Button {
                                showingAIExercisePlanner = true
                            } label: {
                                Label(ATHLTHLocalization.choose(
                                    english: "Add several exercises with AI",
                                    norwegian: "Legg til flere øvelser med AI"
                                ), systemImage: "sparkles.rectangle.stack")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .frame(maxWidth: .infinity, minHeight: 30)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
            }
            .background(
                .ultraThinMaterial,
                in:
                    RoundedRectangle(
                        cornerRadius: 28,
                        style: .continuous
                    )
            )
            .background(
                LinearGradient(
                    colors: [
                        Color.white
                            .opacity(0.62),
                        ATHLTHTheme
                            .premiumGoldSoft
                            .opacity(0.26),
                        ATHLTHTheme
                            .premiumGoldSoft
                            .opacity(0.18)
                    ],
                    startPoint:
                        .topLeading,
                    endPoint:
                        .bottomTrailing
                ),
                in:
                    RoundedRectangle(
                        cornerRadius: 28,
                        style: .continuous
                    )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 28,
                    style: .continuous
                )
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white
                                .opacity(0.90),
                            ATHLTHTheme
                                .premiumGold
                                .opacity(0.16),
                            ATHLTHTheme
                                .premiumGold
                                .opacity(0.12)
                        ],
                        startPoint:
                            .topLeading,
                        endPoint:
                            .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
            .shadow(
                color:
                    ATHLTHTheme
                        .accentDeep
                        .opacity(0.07),
                radius: 20,
                y: 9
            )
        }
    }

    private func libraryEntryForActiveExercise(_ exercise: StrengthExerciseLog) -> ExerciseLibraryEntry? {
        if let id = exercise.exercise.libraryExerciseID,
           let exact = exerciseLibrary.entry(withID: id) {
            return exact
        }
        return exerciseLibrary.entry(matchingLiveCanonicalName: exercise.exercise.name)
    }

    private var activeExerciseLibraryCounts: [UUID: Int] {
        guard let workout = strength.activeWorkout else { return [:] }
        var counts: [UUID: Int] = [:]
        for exercise in workout.exercises {
            if let id = libraryEntryForActiveExercise(exercise)?.id {
                counts[id, default: 0] += 1
            }
        }
        return counts
    }

    private var activeExistingPlannedExercises:
        [PlannedExercise] {
        guard let workout =
                strength.activeWorkout
        else {
            return []
        }

        return workout.exercises.map { exerciseLog in
                let matchedEntry = libraryEntryForActiveExercise(exerciseLog)

                let firstSet =
                    exerciseLog
                        .sets
                        .first

                return PlannedExercise(
                    id: exerciseLog.id,
                    exerciseID:
                        matchedEntry?.id,
                    embeddedExercise:
                        exerciseLog
                            .exercise,
                    sets:
                        max(
                            exerciseLog
                                .sets
                                .count,
                            1
                        ),
                    reps:
                        firstSet?
                            .plannedReps,
                    targetWeightKilograms:
                        firstSet?
                            .plannedWeightKilograms,
                    targetRPE:
                        firstSet?
                            .plannedRPE,
                    restSeconds:
                        firstSet?
                            .restSeconds,
                    notes: nil,
                    targetRIR:
                        firstSet?
                            .plannedRIR,
                    supersetGroupID:
                        nil,
                    progression:
                        StrengthProgressionRule
                            .none
                )
            }
    }

    private func finishedWorkoutOption(
        symbol: String,
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .minimumScaleFactor(0.75)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(
                ATHLTHPlanDesign.warmSurface,
                in: RoundedRectangle(cornerRadius: 13)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(ATHLTHPlanDesign.accentInk.opacity(0.12))
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
    }

    private func appendAIExercises(
        _ additions:
            [PlannedExercise]
    ) {
        var didAppend = false

        for planned in additions {
            guard
                let exerciseID =
                    planned.exerciseID,
                let entry =
                    exerciseLibrary
                        .allExercises
                        .first(
                            where: {
                                $0.id ==
                                    exerciseID
                            }
                        )
            else {
                continue
            }

            strength.appendExercise(
                entry.exercise,
                sets:
                    max(
                        planned.sets,
                        1
                    ),
                reps:
                    planned.reps ??
                    8,
                targetKind:
                    planned
                        .resolvedTargetKind,
                targetDurationSeconds:
                    planned
                        .resolvedTargetDurationSeconds,
                loadKind:
                    planned
                        .resolvedLoadKind,
                targetWeightKilograms:
                    planned
                        .targetWeightKilograms,
                targetResistanceLevel:
                    planned
                        .resolvedTargetResistanceLevel,
                restSeconds:
                    planned
                        .restSeconds ??
                    90,
                warmUpSets: 0
            )

            didAppend = true
        }

        if didAppend {
            showingWorkoutReview = false
            loadDefaultsFromCurrentSet()
        }
    }


    @ViewBuilder
    private func addExerciseCard(_ workout: StrengthWorkoutLog) -> some View {
        ATHLTHUnifiedCard {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(ATHLTHTheme.accent)

                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        workout.exercises.isEmpty
                            ? ATHLTHLocalization.choose(
                                english: "Choose your first exercise",
                                norwegian: "Velg første øvelse"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Add another exercise",
                                norwegian: "Legg til en øvelse"
                            )
                    )
                    .font(.headline)

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Choose from the exercise library or your own exercises while the workout keeps running.",
                            norwegian:
                                "Velg fra øvelsesbiblioteket eller dine egne øvelser mens økten fortsetter."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(spacing: 8) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Add",
                            norwegian: "Legg til"
                        )
                    ) {
                        showingExerciseLibrary = true
                    }
                    .buttonStyle(
                        .borderedProminent
                    )
                    .tint(
                        ATHLTHTheme.accent
                    )

                    Button {
                        showingAIExercisePlanner =
                            true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "AI pick",
                                norwegian: "AI velg"
                            ),
                            systemImage:
                                "sparkles"
                        )
                        .font(
                            .caption
                                .weight(
                                    .semibold
                                )
                        )
                    }
                    .buttonStyle(.bordered)
                    .tint(
                        ATHLTHTheme
                            .premiumGold
                    )
                }
            }
        }
    }

    /// Free strength uses the existing session clock, exercise library and
    /// live dock. No second clock, set or recording is created by this card.
    private func simpleFreeStrengthCard(workout: StrengthWorkoutLog) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(ATHLTHLocalization.choose(
                english: "YOUR WORKOUT", norwegian: "DIN TRENINGSØKT"),
                  systemImage: "dumbbell")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            Text(ATHLTHLocalization.choose(
                english: "Free strength training", norwegian: "Fri styrketrening"))
                .font(.title.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHLocalization.choose(
                        english: "Active time", norwegian: "Aktiv tid"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Text(finishPreviewSeconds(workout, now: context.date).clockDuration)
                        .font(.largeTitle.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .accessibilityElement(children: .combine)
                }
                .transaction { $0.animation = nil }
            }
            Divider()
            Text(ATHLTHLocalization.choose(
                english: "Train freely. Add an exercise whenever you want to log sets.",
                norwegian: "Tren fritt. Legg til en øvelse når du ønsker å registrere sett."))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Button {
                showingAIExercisePlanner = true
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Help me choose an exercise", norwegian: "Hjelp meg å velge øvelse"),
                      systemImage: "sparkles")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            // The existing sticky dock is the single Add exercise action.
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
        .accessibilityIdentifier("athlth-simple-live-strength")
    }

    private func formatWeight(
        _ value: Double
    ) -> String {
        value.rounded() == value
            ? String(Int(value))
            : String(
                format: "%.1f",
                value
            )
    }

    @ViewBuilder
    private func recordingStatusCard(_ workout: StrengthWorkoutLog) -> some View {
        ATHLTHUnifiedCard {
            HStack {
                Label(
                    workout.captureDevice == .appleWatch ? ATHLTHLocalization.choose(english: "Apple Watch workout", norwegian: "Økt på Apple Watch") : ATHLTHLocalization.choose(english: "iPhone workout", norwegian: "iPhone-økt"),
                    systemImage: workout.captureDevice == .appleWatch ? "applewatch" : "iphone"
                )
                Spacer()
                Text(
                    strengthWatchSnapshot != nil
                        ? ATHLTHLocalization.choose(english: "Live", norwegian: "Live")
                        : watchLinkLooksLost(workout)
                            ? ATHLTHLocalization.choose(english: "Not connected", norwegian: "Ikke tilkoblet")
                            : ATHLTHLocalization.choose(english: "Running continuously", norwegian: "Går kontinuerlig")
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.accent)
            }

            if let snapshot = strengthWatchSnapshot {
                Divider()
                    .padding(.vertical, 10)

                HStack(spacing: 0) {
                    strengthWatchMetric(
                        icon: "heart.fill",
                        value: snapshot.heartRate > 0
                            ? "\(Int(snapshot.heartRate.rounded()))"
                            : "—",
                        label: "BPM"
                    )

                    Divider()
                        .frame(height: 36)

                    strengthWatchMetric(
                        icon: "flame.fill",
                        value: "\(Int(snapshot.activeCalories.rounded()))",
                        label: "KCAL"
                    )

                    Divider()
                        .frame(height: 36)

                    strengthWatchMetric(
                        icon: "clock.fill",
                        value: snapshot.elapsedTime.clockDuration,
                        label: ATHLTHLocalization.choose(english: "WATCH", norwegian: "KLOKKE")
                    )
                }
            }

            Text(
                workout.captureDevice == .appleWatch && watchLinkLooksLost(workout)
                    ? ATHLTHLocalization.choose(
                        english: "Apple Watch is not sending this workout. Finish saves it here. Heart rate and calories are added if the Watch sends them later.",
                        norwegian: "Apple Watch sender ikke denne økten. Avslutt lagrer den her. Puls og kalorier legges til hvis klokken sender dem senere."
                    )
                    : workout.captureDevice == .appleWatch
                    ? ATHLTHLocalization.choose(english: "Apple Watch records heart rate, calories and duration while ATHLTH keeps weight, reps, sets and rest on this screen.", norwegian: "Apple Watch registrerer puls, kalorier og varighet, mens vekt, repetisjoner, sett og pauser styres på denne skjermen.")
                    : ATHLTHLocalization.choose(english: "A wearable is optional. The ATHLTH workout runs continuously on iPhone from Start until Finish.", norwegian: "Du trenger ikke klokke. Økten går på iPhone fra start til du avslutter.")
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 10)
        }
    }

    private var strengthWatchSnapshot: WatchWorkoutLiveSnapshot? {
        guard let snapshot = workoutMirroring.snapshot,
              snapshot.kind == .strength ||
              snapshot.kind == .functional
        else {
            return nil
        }

        return snapshot
    }

    private func canLogOnIPhone(
        _ workout: StrengthWorkoutLog
    ) -> Bool {
        guard workout.captureDevice ==
                .appleWatch
        else {
            return true
        }

        return
            workout
                .advancedConfiguration?
                .inputMode != .appleWatch
    }

    @ViewBuilder
    private func watchInputCompanionCard(
        workout: StrengthWorkoutLog
    ) -> some View {
        ATHLTHUnifiedCard {
            VStack(spacing: 10) {
                Image(systemName: "applewatch")
                    .font(.title2)
                    .foregroundStyle(
                        ATHLTHTheme.accent
                    )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Log this set on Apple Watch",
                        norwegian:
                            "Registrer dette settet på Apple Watch"
                    )
                )
                .font(.headline)
                .multilineTextAlignment(.center)

                if let restEndsAt =
                        strength.restEndsAt {
                    TimelineView(
                        .periodic(
                            from: .now,
                            by: 1
                        )
                    ) { context in
                        let remaining =
                            max(
                                restEndsAt
                                    .timeIntervalSince(
                                        context.date
                                    ),
                                0
                            )

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Rest · \(remaining.clockDuration)",
                                norwegian:
                                    "Hvile · \(remaining.clockDuration)"
                            )
                        )
                        .font(
                            .subheadline
                                .monospacedDigit()
                                .weight(.semibold)
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                    }
                } else {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "iPhone stays synchronized and can still add exercises or finish the workout.",
                            norwegian:
                                "iPhone holdes synkronisert og kan fortsatt legge til øvelser eller avslutte økten."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func strengthWatchMetric(
        icon: String,
        value: String,
        label: String
    ) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.accent)

            Text(value)
                .font(.subheadline.monospacedDigit().weight(.bold))
                .lineLimit(1)

            Text(label)
                .font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.8)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }









    private func loadDefaultsFromCurrentSet() {
        strength.reloadDraftFromCurrentSet()
    }

    /// The live dock edits real seconds without converting to whole
    /// minutes. Timed-set countdown and persistence already use seconds.
    private var draftDurationSecondsBinding: Binding<Int> {
        Binding(
            get: { strength.draftDurationSeconds },
            set: { strength.setDraft(durationSeconds: $0) }
        )
    }

    private var draftRPEBinding: Binding<Double> {
        Binding(
            get: { strength.draftRPE },
            set: { strength.setDraft(rpe: $0) }
        )
    }

    private var draftRIRBinding: Binding<Double> {
        Binding(
            get: { strength.draftRIR },
            set: { strength.setDraft(rir: $0) }
        )
    }

    private var draftWarmUpBinding: Binding<Bool> {
        Binding(
            get: { strength.draftWarmUp },
            set: { strength.setDraft(warmUp: $0) }
        )
    }

    private var currentEffortMetric:
        StrengthEffortMetric {
        strength
            .activeWorkout?
            .advancedConfiguration?
            .effortMetric ??
        .off
    }

    private var currentStrengthTargetKind:
        StrengthExerciseTargetKind {
        strength
            .currentSet?
            .resolvedTargetKind ??
        .reps
    }

    private var currentStrengthLoadKind:
        StrengthExerciseLoadKind {
        strength
            .currentSet?
            .resolvedLoadKind ??
        strength
            .currentExercise?
            .exercise
            .defaultStrengthLoadKind ??
        .weightKilograms
    }

    private func latestCompletedSet(
        in exercise: StrengthExerciseLog
    ) -> StrengthSetLog? {
        exercise.sets
            .filter(\.isCompleted)
            .max {
                ($0.completedAt ?? .distantPast) <
                ($1.completedAt ?? .distantPast)
            }
    }

    private func postSetResultButton(
        exercise: StrengthExerciseLog,
        set: StrengthSetLog
    ) -> some View {
        let supportsDistance =
            exercise.exercise
                .supportsStrengthDistanceResult

        return Button {
            editingSetResult =
                StrengthSetResultEditTarget(
                    exerciseID: exercise.id,
                    exerciseName:
                        exercise.exercise.displayName,
                    exercise:
                        exercise.exercise,
                    set: set
                )
        } label: {
            HStack {
                Image(
                    systemName:
                        supportsDistance
                            ? "ruler.fill"
                            : "pencil.line"
                )
                .foregroundStyle(
                    ATHLTHTheme.accentDeep
                )

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(
                        supportsDistance
                            ? ATHLTHLocalization.choose(
                                english:
                                    "Add rowed distance",
                                norwegian:
                                    "Legg inn rodd distanse"
                            )
                            : ATHLTHLocalization.choose(
                                english:
                                    "Edit last set",
                                norwegian:
                                    "Rediger siste sett"
                            )
                    )
                    .font(.subheadline.weight(.semibold))

                    Text(
                        supportsDistance
                            ? (
                                set.resolvedCompletedDistanceMeters.map {
                                    String(
                                        format:
                                            ATHLTHLocalization.choose(english: "%.0f m registered · tap to edit", norwegian: "%.0f m registrert · trykk for å endre"),
                                        $0
                                    )
                                } ??
                                ATHLTHLocalization.choose(
                                    english:
                                        "Enter the meter result while you rest.",
                                    norwegian:
                                        "Registrer meterresultatet mens du hviler."
                                )
                            )
                            : ATHLTHLocalization.choose(
                                english:
                                    "Correct reps or split the load before the next set.",
                                norwegian:
                                    "Rett repetisjoner eller del belastningen før neste sett."
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }

                Spacer()

                Image(
                    systemName:
                        "chevron.right"
                )
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(
                Color.white.opacity(0.88),
                in:
                    RoundedRectangle(
                        cornerRadius: 18,
                        style: .continuous
                    )
            )
        }
        .buttonStyle(.plain)
    }

}

struct FreestyleExercisePrescriptionView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var social: SocialStore

    let entry: ExerciseLibraryEntry
    let sharedContext: SharedWorkoutActionContext?
    let onSharedAdded: (() -> Void)?
    @State private var shareWithPartner: Bool
    @State private var sendingShared = false
    @State private var proposalID = UUID()
    @State private var proposalPayload: SharedWorkoutActionPayload?
    @State private var sharedError: String?
    let onAdd:
        (
            Int,
            Int?,
            StrengthExerciseTargetKind,
            Int?,
            StrengthExerciseLoadKind,
            Double?,
            Int?,
            Int?,
            Int,
            Bool
        ) -> Void

    @State private var sets = 3
    @State private var targetKind:
        StrengthExerciseTargetKind
    @State private var reps = 8
    @State private var durationSeconds: Int
    @State private var loadKind:
        StrengthExerciseLoadKind
    @State private var restSeconds = 90
    @State private var warmUpSets = 0
    @State private var wholeExerciseWarmUp = false
    @State private var hasTimeGoal = true
    @State private var useLoadTarget: Bool
    @State private var weightKilograms = 20.0
    @State private var resistanceLevel = 5

    init(
        entry: ExerciseLibraryEntry,
        initialWarmUp: Bool = false,
        sharedContext: SharedWorkoutActionContext? = nil,
        initialShare: Bool = false,
        onSharedAdded: (() -> Void)? = nil,
        onAdd: @escaping (
            Int,
            Int?,
            StrengthExerciseTargetKind,
            Int?,
            StrengthExerciseLoadKind,
            Double?,
            Int?,
            Int?,
            Int,
            Bool
        ) -> Void
    ) {
        self.entry = entry
        self.onAdd = onAdd
        self.sharedContext = sharedContext
        self.onSharedAdded = onSharedAdded
        _shareWithPartner = State(initialValue: initialShare && sharedContext != nil)

        let snapshot = entry.exercise.snapshot
        let isTreadmill =
            StrengthTreadmillWarmUpDefaults.isTreadmill(snapshot.name) ||
            StrengthTreadmillWarmUpDefaults.isTreadmill(snapshot.displayName)
        let bodyweightHold = snapshot.isTimeOnlyBodyweightStrength ||
            StrengthTimedBodyweightDefaults.isBodyweightHold(snapshot.name) ||
            StrengthTimedBodyweightDefaults.isBodyweightHold(snapshot.displayName)
        let initialTarget: StrengthExerciseTargetKind =
            isTreadmill || bodyweightHold ? .time : snapshot.defaultStrengthTargetKind
        let initialLoad = snapshot.defaultStrengthLoadKind

        // Each newly added treadmill warm-up has an editable prescription.
        // Start at 1 × 10 minutes, not three five-minute sets.
        _sets = State(initialValue:
            initialWarmUp || isTreadmill || snapshot.isTimeOnlyBodyweightStrength
                ? 1 : 3
        )
        // Enabling warm-up proposes ONE warm-up set. Athletes may add as
        // many as they need without making all 3 working sets warm-ups.
        _warmUpSets = State(initialValue: initialWarmUp || isTreadmill ? 1 : 0)
        _wholeExerciseWarmUp = State(initialValue: initialWarmUp || isTreadmill)
        _targetKind = State(initialValue: initialTarget)
        _hasTimeGoal = State(initialValue: !snapshot.isFreeStrengthTimer)
        _durationSeconds = State(
            initialValue: isTreadmill
                ? StrengthTreadmillWarmUpDefaults.durationSeconds
                : snapshot.isTimeOnlyBodyweightStrength
                    ? snapshot.defaultStrengthTargetDurationSeconds
                    : bodyweightHold
                        ? StrengthTimedBodyweightDefaults.durationSeconds
                        : snapshot.defaultStrengthTargetDurationSeconds
        )
        _loadKind = State(initialValue: initialLoad)
        _useLoadTarget = State(
            initialValue: (isTreadmill || bodyweightHold ||
                           snapshot.isTimeOnlyBodyweightStrength)
                ? false : initialLoad == .resistanceLevel
        )
        _restSeconds = State(initialValue: isTreadmill ? 0 : 90)
    }

    private var premiumInk: Color {
        ATHLTHTheme.primaryText
    }

    private var premiumBronze: Color {
        ATHLTHTheme.planGoldInk
    }

    private var premiumCanvas: Color {
        ATHLTHTheme.canvasTop
    }

    private var premiumOutline: Color {
        ATHLTHTheme.planGoldRule
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    selectedExerciseCard
                    if let sharedContext {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker(tr("Add to", "Legg til i"), selection: $shareWithPartner) {
                                Text(tr("My workout", "Min økt")).tag(false)
                                Text(tr("Shared workout", "Fellesøkten")).tag(true)
                            }.pickerStyle(.segmented).disabled(sendingShared || proposalPayload != nil)
                            Text(shareWithPartner
                                 ? tr("Added to your workout. \(sharedContext.partnerName) must accept before it is added to theirs.",
                                      "Legges til i din økt. \(sharedContext.partnerName) må godta før den legges til hos dem.")
                                 : tr("Only your workout is changed.", "Kun din økt endres."))
                                .font(.caption).foregroundStyle(.secondary)
                            if let sharedError { Text(sharedError).font(.caption).foregroundStyle(.red) }
                        }.padding(14).background(premiumCanvas, in: RoundedRectangle(cornerRadius: 16))
                    }
                    warmUpOptionsCard

                    VStack(alignment: .leading, spacing: 13) {
                        Label(
                            tr("PLANNED SETUP", "PLANLAGT OPPSETT"),
                            systemImage: "layers"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(premiumInk)
                        .padding(.leading, 4)

                        plannedSetupCard
                    }

                    Label {
                        Text(tr(
                            "These are only targets. You can edit the actual result during the workout, including split loads such as 8 × 10 kg + 2 × 8 kg.",
                            "Dette er bare planen. Under økten kan du endre faktisk resultat, også delt belastning som 8 × 10 kg + 2 × 8 kg."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "info.circle")
                            .foregroundStyle(premiumBronze)
                    }
                    .padding(17)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(premiumOutline.opacity(0.75), lineWidth: 0.8)
                    }
                    .accessibilityIdentifier("strength-add-exercise-targets-note")
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 18)
                .padding(.top, 26)
                .padding(.bottom, 42)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(premiumCanvas.ignoresSafeArea())
            .navigationTitle(tr("Add exercise", "Legg til øvelse"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) {
                        dismiss()
                    }
                    .foregroundStyle(premiumInk)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(shareWithPartner ? tr("Add & suggest", "Legg til og foreslå") : tr("Add", "Legg til")) {
                        if shareWithPartner, let sharedContext {
                            Task { await addShared(sharedContext) }
                            return
                        }
                        onAdd(
                            sets,
                            targetKind == .reps ? reps : nil,
                            targetKind,
                            targetKind == .time && hasTimeGoal
                                ? durationSeconds : nil,
                            loadKind,
                            useLoadTarget && loadKind == .weightKilograms
                                ? weightKilograms : nil,
                            useLoadTarget && loadKind == .resistanceLevel
                                ? resistanceLevel : nil,
                            restSeconds,
                            warmUpSets,
                            targetKind == .time && !hasTimeGoal
                        )
                        dismiss()
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(premiumBronze)
                    .disabled(sendingShared)
                }
            }
            .interactiveDismissDisabled(sendingShared)
        }
    }

    @MainActor private func addShared(_ context: SharedWorkoutActionContext) async {
        guard !sendingShared, let sessionID = context.sessionID,
              social.currentUserID == context.userID, social.recordingWorkoutSessionID == sessionID,
              let workout = strength.activeWorkout, !strength.isManuallyPaused else {
            sharedError = tr("The active shared workout is unavailable.", "Den aktive fellesøkten er ikke tilgjengelig.")
            return
        }
        let payload = proposalPayload ?? SharedWorkoutActionPayload(title: entry.name, exerciseID: entry.exercise.id,
            sets: sets, reps: targetKind == .reps ? reps : nil, targetKind: targetKind,
            duration: targetKind == .time && hasTimeGoal ? durationSeconds : nil,
            rest: restSeconds, warmUpSets: warmUpSets, openEnded: targetKind == .time && !hasTimeGoal)
        proposalPayload = payload
        sendingShared = true
        sharedError = nil
        defer { sendingShared = false }
        do {
            let action = try await SharedWorkoutActionAPI.propose(context, kind: "exercise", payload: payload, id: proposalID)
            guard social.currentUserID == context.userID, social.recordingWorkoutSessionID == sessionID,
                  strength.activeWorkout?.id == workout.id else { return }
            strength.appendExercise(entry.exercise, sets: payload.sets ?? sets, reps: payload.reps,
                targetKind: payload.targetKind, targetDurationSeconds: payload.duration,
                loadKind: loadKind, targetWeightKilograms: useLoadTarget && loadKind == .weightKilograms ? weightKilograms : nil,
                targetResistanceLevel: useLoadTarget && loadKind == .resistanceLevel ? resistanceLevel : nil,
                restSeconds: payload.rest, warmUpSets: payload.warmUpSets ?? 0, openEndedTime: payload.openEnded ?? false,
                queuedWatchRequestID: action.id, sharedOccurrenceID: action.id)
            guard strength.activeWorkout?.exercises.contains(where: { $0.sharedOccurrenceID == action.id }) == true else {
                sharedError = tr("Proposal sent. Add the exercise from collaboration when the workout resumes.",
                                 "Forslaget er sendt. Legg til øvelsen fra Samarbeid når økten gjenopptas.")
                return
            }
            onSharedAdded?()
            dismiss()
        } catch { sharedError = error.localizedDescription }
    }

    private var selectedExerciseCard: some View {
        HStack(spacing: 15) {
            ExerciseArtwork(entry: entry, size: 70)
                .frame(width: 76, height: 76)
                .background(premiumCanvas, in: RoundedRectangle(cornerRadius: 16))

            Rectangle()
                .fill(premiumOutline)
                .frame(width: 1, height: 61)

            VStack(alignment: .leading, spacing: 6) {
                Text(entry.name)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(premiumInk)
                    .fixedSize(horizontal: false, vertical: true)

                Text(ExerciseLibraryStore.muscleNames(entry.exercise.primaryMuscles, limit: 3))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 102, alignment: .leading)
        .padding(18)
        .background(.white, in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .stroke(premiumOutline.opacity(0.75), lineWidth: 0.8)
        }
        .accessibilityIdentifier("strength-add-exercise-selected")
    }

    private var warmUpOptionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "flame.fill")
                    .font(.title3)
                    .foregroundStyle(premiumBronze)
                    .frame(width: 48, height: 48)
                    .background(
                        premiumCanvas,
                        in: RoundedRectangle(cornerRadius: 14)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Warm-up exercise", "Oppvarmingsøvelse"))
                        .font(.headline)
                        .foregroundStyle(premiumInk)
                    Text(tr(
                        "All sets count as warm-up, not as training volume or personal records.",
                        "Alle sett blir oppvarming og teller ikke som treningsvolum eller personlig rekord."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Toggle(
                    tr("Warm-up exercise", "Oppvarmingsøvelse"),
                    isOn: Binding(
                        get: { wholeExerciseWarmUp },
                        set: { enabled in
                            wholeExerciseWarmUp = enabled
                            if enabled {
                                sets = 1
                                warmUpSets = 1
                            } else {
                                warmUpSets = 0
                            }
                        }
                    )
                )
                .labelsHidden()
                .tint(premiumBronze)
            }

            if !wholeExerciseWarmUp {
                Divider()
                    .overlay(premiumOutline)
                    .padding(.vertical, 15)

                Toggle(
                    tr("Add warm-up sets before working sets",
                       "Legg til oppvarmingssett før arbeidssett"),
                    isOn: Binding(
                        get: { warmUpSets > 0 },
                        set: { enabled in
                            warmUpSets = enabled ? 1 : 0
                        }
                    )
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(premiumInk)
                .tint(premiumBronze)
            }

            if wholeExerciseWarmUp || warmUpSets > 0 {
                Divider()
                    .overlay(premiumOutline)
                    .padding(.vertical, 15)

                HStack(spacing: 12) {
                    Image(systemName: "flame")
                        .font(.subheadline)
                        .foregroundStyle(premiumBronze)
                        .frame(width: 28)

                    Text(tr("Warm-up sets", "Oppvarmingssett"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(premiumInk)

                    Spacer(minLength: 0)

                    Text("\(warmUpSets)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(premiumInk)

                    countControl(
                        title: tr("Warm-up sets", "Oppvarmingssett"),
                        value: warmUpSets,
                        minimum: 1,
                        maximum: wholeExerciseWarmUp ? 20 : sets
                    ) { newValue in
                        if wholeExerciseWarmUp {
                            sets = newValue
                        }
                        warmUpSets = newValue
                    }
                }
                .accessibilityIdentifier("strength-add-exercise-warm-up-set-count")
            }
        }
        .padding(19)
        .background(.white, in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .stroke(premiumOutline.opacity(0.75), lineWidth: 0.8)
        }
        .accessibilityIdentifier("strength-add-exercise-warm-up")
    }

    private var plannedSetupCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            setupCountRow(
                icon: "square.stack.3d.up",
                title: tr("Sets", "Sett"),
                value: sets,
                minimum: 1,
                maximum: 20
            ) { newValue in
                sets = newValue
                warmUpSets = wholeExerciseWarmUp
                    ? newValue : min(warmUpSets, newValue)
            }

            setupDivider

            if targetKind == .time &&
                entry.exercise.snapshot.isTimeOnlyBodyweightStrength {
                Toggle(
                    tr("Use a time goal", "Bruk tidsmål"),
                    isOn: $hasTimeGoal
                )
                .font(.subheadline)
                .tint(premiumBronze)
                .padding(.vertical, 15)

                setupDivider
            }

            if targetKind != .time || hasTimeGoal {
                targetRow
            } else {
                Label(
                    tr(
                        "Start the stopwatch and finish whenever you are ready.",
                        "Start stoppeklokken og avslutt når du er ferdig."
                    ),
                    systemImage: "stopwatch"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.vertical, 20)
            }

            if !entry.exercise.snapshot.isTimeOnlyBodyweightStrength {
                setupDivider

                HStack(spacing: 12) {
                    setupIcon("dumbbell")
                    Text(
                        loadKind == .resistanceLevel
                            ? tr("Resistance target", "Motstandsmål")
                            : tr("Target weight", "Målvekt")
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(premiumInk)

                    Spacer(minLength: 4)

                    Toggle(
                        tr("Target weight", "Målvekt"),
                        isOn: $useLoadTarget
                    )
                    .labelsHidden()
                    .tint(premiumBronze)
                }
                .frame(minHeight: 67)

                if useLoadTarget {
                    loadTargetRow
                        .padding(.leading, 38)
                        .padding(.bottom, 12)
                }
            }

            setupDivider

            setupCountRow(
                icon: "timer",
                title: tr("Rest", "Hvile"),
                value: restSeconds,
                suffix: tr("sec", "sek"),
                minimum: 0,
                maximum: 600,
                step: 15
            ) { restSeconds = $0 }
        }
        .padding(.horizontal, 19)
        .padding(.vertical, 4)
        .background(.white, in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .stroke(premiumOutline.opacity(0.75), lineWidth: 0.8)
        }
        .accessibilityIdentifier("strength-add-exercise-planned-setup")
    }

    private var setupDivider: some View {
        Rectangle()
            .fill(premiumOutline.opacity(0.86))
            .frame(height: 0.7)
    }

    private func setupIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(premiumBronze)
            .frame(width: 27)
            .accessibilityHidden(true)
    }

    private func setupCountRow(
        icon: String,
        title: String,
        value: Int,
        suffix: String = "",
        minimum: Int,
        maximum: Int,
        step: Int = 1,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 12) {
            setupIcon(icon)
            Text(title + ": " + String(value) +
                 (suffix.isEmpty ? "" : " " + suffix))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(premiumInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Spacer(minLength: 4)

            countControl(
                title: title,
                value: value,
                minimum: minimum,
                maximum: maximum,
                step: step,
                onChange: onChange
            )
        }
        .frame(minHeight: 73)
    }

    private func countControl(
        title: String,
        value: Int,
        minimum: Int,
        maximum: Int,
        step: Int = 1,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 0) {
            Button {
                onChange(max(minimum, value - step))
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 46, height: 42)
                    .contentShape(Rectangle())
            }
            .disabled(value <= minimum)
            .accessibilityLabel(
                tr("Decrease", "Reduser") + " " + title
            )

            Rectangle()
                .fill(premiumOutline)
                .frame(width: 1, height: 25)

            Button {
                onChange(min(maximum, value + step))
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 46, height: 42)
                    .contentShape(Rectangle())
            }
            .disabled(value >= maximum)
            .accessibilityLabel(
                tr("Increase", "Øk") + " " + title
            )
        }
        .foregroundStyle(premiumInk)
        .background(premiumCanvas, in: Capsule())
        .overlay {
            Capsule()
                .stroke(premiumOutline.opacity(0.75), lineWidth: 0.75)
        }
        .buttonStyle(.plain)
    }

    private var loadTargetRow: some View {
        Group {
            if loadKind == .resistanceLevel {
                HStack(spacing: 11) {
                    loadMenu(
                        value: tr("Level", "Nivå") + " \(resistanceLevel)"
                    )
                    .font(.subheadline)
                    Spacer(minLength: 4)
                    countControl(
                        title: tr("Resistance", "Motstand"),
                        value: resistanceLevel,
                        minimum: 1,
                        maximum: 10
                    ) { resistanceLevel = $0 }
                }
                .frame(minHeight: 55)
            } else {
                HStack(spacing: 11) {
                    loadMenu(value: tr("Weight", "Vekt"))
                        .font(.subheadline)
                    Spacer(minLength: 4)
                    StrengthClearableNumericField(
                        value: $weightKilograms,
                        allowsDecimal: true
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 42)
                    .background(
                        premiumCanvas,
                        in: RoundedRectangle(cornerRadius: 11)
                    )
                    .accessibilityIdentifier("strength-add-exercise-weight")
                    Text("kg")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 55)
            }
        }
    }

    private func loadMenu(value: String) -> some View {
        Menu {
            Button {
                loadKind = .weightKilograms
            } label: {
                Label(
                    tr("Weight", "Vekt"),
                    systemImage: loadKind == .weightKilograms
                        ? "checkmark" : "scalemass"
                )
            }

            Button {
                loadKind = .resistanceLevel
                useLoadTarget = true
            } label: {
                Label(
                    tr("Resistance", "Motstand"),
                    systemImage: loadKind == .resistanceLevel
                        ? "checkmark" : "dial.medium"
                )
            }
        } label: {
            HStack(spacing: 6) {
                Text(value)
                    .foregroundStyle(premiumInk)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(premiumBronze)
            }
        }
    }

    private var targetRow: some View {
        HStack(spacing: 12) {
            setupIcon(targetKind == .reps ? "target" : "stopwatch")

            if entry.exercise.snapshot.isTimeOnlyBodyweightStrength {
                Text(tr("Time goal", "Tidsmål") + ": " +
                     TimeInterval(durationSeconds).clockDuration)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(premiumInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else {
                targetMenu(
                    value: targetKind == .reps
                        ? "\(reps)"
                        : TimeInterval(durationSeconds).clockDuration
                )
                .font(.subheadline.weight(.medium))
            }

            Spacer(minLength: 4)

            if targetKind == .reps {
                countControl(
                    title: tr("Target reps", "Målreps"),
                    value: reps,
                    minimum: 1,
                    maximum: 100
                ) { reps = $0 }
            } else {
                countControl(
                    title: tr("Duration", "Varighet"),
                    value: durationSeconds,
                    minimum: 15,
                    maximum: 7_200,
                    step: 15
                ) { durationSeconds = $0 }
            }
        }
        .frame(minHeight: 73)
    }

    private func targetMenu(value: String) -> some View {
        Menu {
            Button {
                targetKind = .reps
            } label: {
                Label(
                    tr("Target reps", "Målreps"),
                    systemImage: targetKind == .reps
                        ? "checkmark" : "repeat"
                )
            }

            Button {
                targetKind = .time
            } label: {
                Label(
                    tr("Duration", "Varighet"),
                    systemImage: targetKind == .time
                        ? "checkmark" : "timer"
                )
            }
        } label: {
            HStack(spacing: 6) {
                Text(targetKind.title + ": " + value)
                    .foregroundStyle(premiumInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(premiumBronze)
            }
        }
    }

}

struct StrengthSetResultEditTarget: Identifiable {
    var id: UUID {
        return self.set.id
    }
    let exerciseID: UUID
    let exerciseName: String
    let exercise: ExerciseSnapshot
    let set: StrengthSetLog
}

struct StrengthSetResultEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let target: StrengthSetResultEditTarget
    let onSave:
        (
            [StrengthSetEffortSegment],
            Double?,
            Int?
        ) -> Void

    @State private var segments:
        [StrengthSetEffortSegment]
    @State private var distanceMeters: Double
    @State private var resistanceLevel: Int
    @FocusState private var focusedWeightIndex:
        Int?

    init(
        target: StrengthSetResultEditTarget,
        onSave: @escaping (
            [StrengthSetEffortSegment],
            Double?,
            Int?
        ) -> Void
    ) {
        self.target = target
        self.onSave = onSave

        let set = target.set
        let existing =
            set.effortSegments?.isEmpty == false
                ? set.effortSegments!
                : [
                    StrengthSetEffortSegment(
                        reps:
                            set.completedReps,
                        weightKilograms:
                            set.completedWeightKilograms,
                        durationSeconds:
                            set.completedDurationSeconds,
                        distanceMeters:
                            set.completedDistanceMeters,
                        resistanceLevel:
                            set.completedResistanceLevel
                    )
                ]

        _segments = State(
            initialValue: existing
        )
        _distanceMeters = State(
            initialValue:
                set.resolvedCompletedDistanceMeters ??
                0
        )
        _resistanceLevel = State(
            initialValue:
                set.completedResistanceLevel ??
                set.plannedResistanceLevel ??
                5
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ATHLTHPremiumCanvas(
                    accent:
                        ATHLTHTheme
                            .vitality
                            .opacity(0.15)
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(
                        alignment: .leading,
                        spacing: 16
                    ) {
                        editorIntro

                        ForEach(
                            Array(
                                segments.indices
                            ),
                            id: \.self
                        ) { index in
                            segmentGhostCard(
                                index
                            )
                        }

                        if target.set
                            .resolvedTargetKind !=
                            .time {
                            addLoadChangeButton
                        }

                        if target.exercise
                            .supportsStrengthDistanceResult {
                            machineResultCard
                        }

                        exampleCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 38)
                }
                .scrollDismissesKeyboard(
                    .interactively
                )
            }
            .navigationTitle(
                "\(target.exerciseName) · " +
                ATHLTHLocalization.format(
                    english: "Set %d",
                    norwegian: "Sett %d",
                    target.set.setNumber
                )
            )
            .navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                ToolbarItem(
                    placement: .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel",
                            norwegian: "Avbryt"
                        )
                    ) {
                        dismiss()
                    }
                }

                ToolbarItem(
                    placement: .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Save",
                            norwegian: "Lagre"
                        )
                    ) {
                        save()
                    }
                    .fontWeight(.semibold)
                }
            }
            .toolbarBackground(
                .ultraThinMaterial,
                for: .navigationBar
            )
            .toolbarBackground(
                .visible,
                for: .navigationBar
            )
        }
        .presentationBackground(
            ATHLTHTheme.canvasTop
        )
    }

    private var editorIntro: some View {
        HStack(spacing: 12) {
            Image(
                systemName:
                    "slider.horizontal.3"
            )
            .font(.title3)
            .foregroundStyle(
                ATHLTHTheme.vitality
            )
            .frame(
                width: 42,
                height: 42
            )
            .background(
                ATHLTHTheme
                    .vitalitySoft,
                in: RoundedRectangle(
                    cornerRadius: 14,
                    style: .continuous
                )
            )

            VStack(
                alignment: .leading,
                spacing: 3
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Actual result",
                        norwegian: "Faktisk resultat"
                    )
                )
                .font(
                    .title3.weight(.bold)
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Adjust what you actually completed.",
                        norwegian:
                            "Juster det du faktisk gjennomførte."
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
            }

            Spacer()
        }
        .padding(.horizontal, 2)
    }

    private func segmentGhostCard(
        _ index: Int
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 14
        ) {
            HStack {
                HStack(spacing: 7) {
                    Text(
                        segments.count > 1
                            ? ATHLTHLocalization.format(
                                english: "Part %d",
                                norwegian: "Del %d",
                                index + 1
                            )
                            : ATHLTHLocalization.choose(
                                english: "Set result",
                                norwegian: "Settresultat"
                            )
                    )
                    .font(
                        .caption.weight(.bold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme.accentDeep
                    )

                    if segments.count > 1 {
                        Text(
                            "\(index + 1)/\(segments.count)"
                        )
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                    }
                }

                Spacer()

                if segments.count > 1 {
                    Button(
                        role: .destructive
                    ) {
                        focusedWeightIndex = nil
                        segments.remove(
                            at: index
                        )
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Remove",
                                norwegian: "Fjern"
                            ),
                            systemImage:
                                "minus.circle"
                        )
                        .font(
                            .caption.weight(.semibold)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()
                .overlay(
                    ATHLTHTheme
                        .divider
                )

            if target.set
                .resolvedTargetKind ==
                .time {
                ghostIntegerRow(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Duration",
                            norwegian: "Varighet"
                        ),
                    value:
                        TimeInterval(
                            durationBinding(index)
                                .wrappedValue
                        )
                        .clockDuration,
                    minus: {
                        durationBinding(index)
                            .wrappedValue =
                            max(
                                0,
                                durationBinding(index)
                                    .wrappedValue -
                                    15
                            )
                    },
                    plus: {
                        durationBinding(index)
                            .wrappedValue =
                            min(
                                7_200,
                                durationBinding(index)
                                    .wrappedValue +
                                    15
                            )
                    }
                )
            } else {
                ghostIntegerRow(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Reps",
                            norwegian: "Repetisjoner"
                        ),
                    value:
                        "\(repsBinding(index).wrappedValue)",
                    minus: {
                        repsBinding(index)
                            .wrappedValue =
                            max(
                                0,
                                repsBinding(index)
                                    .wrappedValue -
                                    1
                            )
                    },
                    plus: {
                        repsBinding(index)
                            .wrappedValue =
                            min(
                                200,
                                repsBinding(index)
                                    .wrappedValue +
                                    1
                            )
                    }
                )
            }

            if target.set
                .resolvedLoadKind ==
                .resistanceLevel {
                ghostIntegerRow(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Resistance",
                            norwegian: "Motstand"
                        ),
                    value:
                        ATHLTHLocalization.choose(
                            english:
                                "Level \(resistanceBinding(index).wrappedValue)",
                            norwegian:
                                "Steg \(resistanceBinding(index).wrappedValue)"
                        ),
                    minus: {
                        resistanceBinding(index)
                            .wrappedValue =
                            max(
                                1,
                                resistanceBinding(index)
                                    .wrappedValue -
                                    1
                            )
                    },
                    plus: {
                        resistanceBinding(index)
                            .wrappedValue =
                            min(
                                10,
                                resistanceBinding(index)
                                    .wrappedValue +
                                    1
                            )
                    }
                )
            } else {
                ghostWeightRow(index)
            }
        }
        .padding(16)
        .background(
            .ultraThinMaterial,
            in:
                RoundedRectangle(
                    cornerRadius: 24,
                    style: .continuous
                )
        )
        .background(
            LinearGradient(
                colors: [
                    Color.white
                        .opacity(0.60),
                    ATHLTHTheme
                        .surfaceSage
                        .opacity(0.28)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in:
                RoundedRectangle(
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
                focusedWeightIndex ==
                    index
                    ? ATHLTHTheme
                        .vitality
                        .opacity(0.42)
                    : Color.white
                        .opacity(0.78),
                lineWidth:
                    focusedWeightIndex ==
                        index
                        ? 1.4
                        : 0.8
            )
        }
        .shadow(
            color:
                ATHLTHTheme
                    .accentDeep
                    .opacity(0.055),
            radius: 18,
            y: 8
        )
    }

    private func ghostWeightRow(
        _ index: Int
    ) -> some View {
        HStack(spacing: 12) {
            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Weight",
                        norwegian: "Vekt"
                    )
                )
                .font(
                    .subheadline.weight(.semibold)
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Adjust by 2.5 kg or type a value",
                        norwegian:
                            "Juster 2,5 kg eller skriv inn verdi"
                    )
                )
                .font(.caption2)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
            }

            Spacer(minLength: 8)

            ghostRoundButton(
                systemImage: "minus"
            ) {
                adjustWeight(
                    at: index,
                    by: -2.5
                )
            }

            HStack(
                alignment:
                    .firstTextBaseline,
                spacing: 4
            ) {
                TextField(
                    "0",
                    value:
                        weightBinding(index),
                    format:
                        .number
                        .precision(
                            .fractionLength(
                                0...2
                            )
                        )
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(
                    .trailing
                )
                .font(
                    .title3
                        .monospacedDigit()
                        .weight(.bold)
                )
                .frame(width: 64)
                .focused(
                    $focusedWeightIndex,
                    equals: index
                )

                Text("kg")
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
            }
            .padding(.horizontal, 10)
            .frame(height: 42)
            .background(
                Color.white
                    .opacity(0.76),
                in: RoundedRectangle(
                    cornerRadius: 13,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 13,
                    style: .continuous
                )
                .stroke(
                    ATHLTHTheme
                        .premiumGold
                        .opacity(0.16),
                    lineWidth: 0.8
                )
            }

            ghostRoundButton(
                systemImage: "plus"
            ) {
                adjustWeight(
                    at: index,
                    by: 2.5
                )
            }
        }
    }

    private func ghostIntegerRow(
        title: String,
        value: String,
        minus: @escaping () -> Void,
        plus: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(
                    .subheadline.weight(.semibold)
                )

            Spacer()

            Text(value)
                .font(
                    .title3
                        .monospacedDigit()
                        .weight(.bold)
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
                .frame(
                    minWidth: 54,
                    alignment: .trailing
                )

            HStack(spacing: 1) {
                Button(action: minus) {
                    Image(
                        systemName: "minus"
                    )
                    .font(
                        .system(
                            size: 14,
                            weight: .bold
                        )
                    )
                    .frame(
                        width: 40,
                        height: 36
                    )
                }

                Rectangle()
                    .fill(
                        ATHLTHTheme
                            .divider
                    )
                    .frame(
                        width: 0.5,
                        height: 24
                    )

                Button(action: plus) {
                    Image(
                        systemName: "plus"
                    )
                    .font(
                        .system(
                            size: 14,
                            weight: .bold
                        )
                    )
                    .frame(
                        width: 40,
                        height: 36
                    )
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(
                ATHLTHTheme.accentDeep
            )
            .background(
                Color.white
                    .opacity(0.72),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .stroke(
                        Color.black
                            .opacity(0.055),
                        lineWidth: 0.8
                    )
            }
        }
    }

    private func ghostRoundButton(
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(
                systemName: systemImage
            )
            .font(
                .system(
                    size: 14,
                    weight: .bold
                )
            )
            .foregroundStyle(
                ATHLTHTheme.accentDeep
            )
            .frame(
                width: 38,
                height: 38
            )
            .background(
                Color.white
                    .opacity(0.78),
                in: Circle()
            )
            .overlay {
                Circle()
                    .stroke(
                        Color.black
                            .opacity(0.055),
                        lineWidth: 0.8
                    )
            }
        }
        .buttonStyle(.plain)
    }

    private var addLoadChangeButton:
        some View {
        Button {
            focusedWeightIndex = nil
            addSegment()
        } label: {
            HStack(spacing: 11) {
                Image(
                    systemName:
                        "plus.circle.fill"
                )
                .font(.title3)
                .foregroundStyle(
                    ATHLTHTheme.vitality
                )

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Add load change",
                            norwegian:
                                "Legg til belastningsendring"
                        )
                    )
                    .font(
                        .subheadline.weight(.semibold)
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Split the set if weight changed during the set.",
                            norwegian:
                                "Del opp settet hvis vekten ble endret underveis."
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }

                Spacer()

                Image(
                    systemName:
                        "chevron.right"
                )
                .font(.caption.bold())
                .foregroundStyle(
                    .tertiary
                )
            }
            .padding(14)
            .background(
                ATHLTHTheme
                    .surfaceSage
                    .opacity(0.66),
                in:
                    RoundedRectangle(
                        cornerRadius: 18,
                        style: .continuous
                    )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
                .stroke(
                    ATHLTHTheme.vitality
                        .opacity(0.14),
                    lineWidth: 0.8
                )
            }
        }
        .buttonStyle(.plain)
    }

    private var machineResultCard:
        some View {
        VStack(
            alignment: .leading,
            spacing: 14
        ) {
            Label(
                ATHLTHLocalization.choose(
                    english: "Machine result",
                    norwegian: "Maskinresultat"
                ),
                systemImage:
                    "gauge.with.dots.needle.50percent"
            )
            .font(.headline)
            .foregroundStyle(
                ATHLTHTheme.primaryText
            )

            HStack {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Distance",
                        norwegian: "Distanse"
                    )
                )
                .font(
                    .subheadline.weight(.semibold)
                )

                Spacer()

                TextField(
                    "0",
                    value: $distanceMeters,
                    format:
                        .number
                        .precision(
                            .fractionLength(
                                0...0
                            )
                        )
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(
                    .trailing
                )
                .font(
                    .title3
                        .monospacedDigit()
                        .weight(.bold)
                )
                .frame(width: 82)

                Text("m")
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
            }

            Divider()

            ghostIntegerRow(
                title:
                    ATHLTHLocalization.choose(
                        english: "Resistance",
                        norwegian: "Motstand"
                    ),
                value:
                    ATHLTHLocalization.choose(
                        english:
                            "Level \(resistanceLevel)",
                        norwegian:
                            "Steg \(resistanceLevel)"
                    ),
                minus: {
                    resistanceLevel =
                        max(
                            1,
                            resistanceLevel - 1
                        )
                },
                plus: {
                    resistanceLevel =
                        min(
                            10,
                            resistanceLevel + 1
                        )
                }
            )
        }
        .padding(16)
        .background(
            .ultraThinMaterial,
            in:
                RoundedRectangle(
                    cornerRadius: 22,
                    style: .continuous
                )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
            .stroke(
                Color.white
                    .opacity(0.74),
                lineWidth: 0.8
            )
        }
    }

    private var exampleCard:
        some View {
        HStack(
            alignment: .top,
            spacing: 10
        ) {
            Image(
                systemName: "sparkles"
            )
            .foregroundStyle(
                ATHLTHTheme.vitality
            )

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "Example: if 10 reps were planned at 10 kg, record 8 × 10 kg and add a second part with 2 × 8 kg. ATHLTH calculates volume from what you actually did.",
                    norwegian:
                        "Eksempel: Var målet 10 repetisjoner på 10 kg, kan du registrere 8 × 10 kg og legge til en ny del med 2 × 8 kg. ATHLTH beregner volum fra det du faktisk gjorde."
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
        .padding(14)
        .background(
            Color.white
                .opacity(0.48),
            in:
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
        )
    }

    private func save() {
        focusedWeightIndex = nil

        onSave(
            segments,
            target.exercise
                .supportsStrengthDistanceResult
                ? max(
                    distanceMeters,
                    0
                )
                : nil,
            target.set
                .resolvedLoadKind ==
                .resistanceLevel ||
            target.exercise
                .supportsStrengthDistanceResult
                ? resistanceLevel
                : nil
        )
        dismiss()
    }

    private func adjustWeight(
        at index: Int,
        by delta: Double
    ) {
        guard segments.indices
            .contains(index)
        else {
            return
        }

        let current =
            segments[index]
                .weightKilograms ??
            0
        let updated =
            max(
                0,
                current + delta
            )

        // Keep values on half-kilo boundaries after button changes while
        // preserving free manual input in the text field.
        segments[index]
            .weightKilograms =
            (updated * 2)
                .rounded() /
            2
    }

    private func addSegment() {
        let last =
            segments.last

        segments.append(
            StrengthSetEffortSegment(
                reps: 1,
                weightKilograms:
                    target.set
                        .resolvedLoadKind ==
                        .weightKilograms
                        ? last?
                            .weightKilograms ??
                            target.set
                                .completedWeightKilograms ??
                            target.set
                                .plannedWeightKilograms
                        : nil,
                resistanceLevel:
                    target.set
                        .resolvedLoadKind ==
                        .resistanceLevel
                        ? last?
                            .resistanceLevel ??
                            target.set
                                .completedResistanceLevel ??
                            target.set
                                .plannedResistanceLevel ??
                            5
                        : nil
            )
        )
    }

    private func repsBinding(
        _ index: Int
    ) -> Binding<Int> {
        Binding(
            get: {
                segments[index]
                    .reps ?? 0
            },
            set: {
                segments[index].reps =
                    max($0, 0)
            }
        )
    }

    private func durationBinding(
        _ index: Int
    ) -> Binding<Int> {
        Binding(
            get: {
                segments[index]
                    .durationSeconds ?? 0
            },
            set: {
                segments[index]
                    .durationSeconds =
                    min(
                        max($0, 0),
                        7_200
                    )
            }
        )
    }

    private func weightBinding(
        _ index: Int
    ) -> Binding<Double> {
        Binding(
            get: {
                segments[index]
                    .weightKilograms ?? 0
            },
            set: {
                segments[index]
                    .weightKilograms =
                    max($0, 0)
            }
        )
    }

    private func resistanceBinding(
        _ index: Int
    ) -> Binding<Int> {
        Binding(
            get: {
                segments[index]
                    .resistanceLevel ??
                resistanceLevel
            },
            set: {
                let value =
                    min(max($0, 1), 10)
                segments[index]
                    .resistanceLevel =
                    value
                resistanceLevel =
                    value
            }
        )
    }
}


private struct LiveStrengthTrainingFormRequest: Identifiable {
    let workoutID: UUID
    let kind: WorkoutBlockGroupKind
    var id: String { "\(workoutID.uuidString)-\(kind.rawValue)" }
}

private enum LiveStrengthAddChoice: String, Identifiable {
    case exercise, workout, forms, intervals, superset, circuit, emom, amrap, dropSet
    var id: String { rawValue }
    var groupKind: WorkoutBlockGroupKind? {
        switch self {
        case .intervals: return .intervals
        case .superset: return .superset
        case .circuit: return .circuit
        case .emom: return .emom
        case .amrap: return .amrap
        case .dropSet: return .dropSet
        default: return nil
        }
    }
    var title: String {
        if let groupKind { return groupKind.title }
        switch self {
        case .exercise: return ATHLTHLiveAddAction.exercise.title
        case .workout: return ATHLTHLiveAddAction.workout.title
        default: return ATHLTHLocalization.choose(english: "Training forms", norwegian: "Treningsformer")
        }
    }
    var subtitle: String {
        switch self {
        case .exercise: return ATHLTHLiveAddAction.exercise.subtitle
        case .workout: return ATHLTHLiveAddAction.workout.subtitle
        case .forms: return ATHLTHLocalization.choose(english: "Intervals and strength modes", norwegian: "Intervaller og styrkemoduser")
        case .intervals: return ATHLTHLocalization.choose(english: "Choose an interval session", norwegian: "Velg en intervalløkt")
        default: return ATHLTHLocalization.choose(english: "Build and queue a training group", norwegian: "Bygg og legg treningsgruppe i kø")
        }
    }
    var symbol: String {
        if let groupKind { return groupKind.symbol }
        switch self {
        case .exercise: return ATHLTHLiveAddAction.exercise.symbol
        case .workout: return ATHLTHLiveAddAction.workout.symbol
        default: return "square.stack.3d.up"
        }
    }
}

private struct StrengthExerciseGroupBuilderView: View {
    @Environment(\.dismiss) private var dismiss

    let workout: StrengthWorkoutLog
    let currentExerciseID: UUID
    let onSave:
        ([UUID], StrengthExerciseGroupStyle) -> Void
    let onUngroup: () -> Void

    @State private var selectedIDs: Set<UUID>
    @State private var style:
        StrengthExerciseGroupStyle

    init(
        workout: StrengthWorkoutLog,
        currentExerciseID: UUID,
        initialStyle: StrengthExerciseGroupStyle = .superset,
        onSave: @escaping (
            [UUID],
            StrengthExerciseGroupStyle
        ) -> Void,
        onUngroup: @escaping () -> Void
    ) {
        self.workout = workout
        self.currentExerciseID =
            currentExerciseID
        self.onSave = onSave
        self.onUngroup = onUngroup

        let current =
            workout.exercises.first {
                $0.id ==
                currentExerciseID
            }

        if let groupID = current?.groupID {
            _selectedIDs = State(
                initialValue:
                    Set(
                        workout.exercises
                            .filter {
                                $0.groupID ==
                                groupID
                            }
                            .map(\.id)
                    )
            )
        } else {
            _selectedIDs = State(
                initialValue:
                    Set([currentExerciseID])
            )
        }

        // This ad-hoc grouping sheet only edits ordinary supersets and
        // circuits. Timed modes and drop sets retain their planned identity.
        _style = State(
            initialValue:
                current?.groupStyle == .circuit ? .circuit : initialStyle
        )
    }

    private var currentIsGrouped: Bool {
        workout.exercises
            .first {
                $0.id ==
                currentExerciseID
            }?
            .groupID != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Style",
                            norwegian: "Type"
                        ),
                        selection: $style
                    ) {
                        ForEach(
                            [StrengthExerciseGroupStyle.superset, .circuit]
                        ) { option in
                            Text(option.title)
                                .tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(
                    ATHLTHLocalization.choose(
                        english: "Exercises",
                        norwegian: "Øvelser"
                    )
                ) {
                    ForEach(
                        workout.exercises.filter {
                            !$0.isCompleted ||
                            $0.id ==
                            currentExerciseID
                        }
                    ) { exercise in
                        Button {
                            if exercise.id ==
                                currentExerciseID {
                                return
                            }

                            if selectedIDs
                                .contains(
                                    exercise.id
                                ) {
                                selectedIDs.remove(
                                    exercise.id
                                )
                            } else {
                                selectedIDs.insert(
                                    exercise.id
                                )
                            }
                        } label: {
                            HStack {
                                VStack(
                                    alignment: .leading,
                                    spacing: 2
                                ) {
                                    Text(
                                        exercise
                                            .exercise
                                            .displayName
                                    )
                                    .foregroundStyle(
                                        .primary
                                    )

                                    Text(ExerciseLibraryStore.muscleNames(exercise.exercise.primaryMuscles, limit: 2))
                                    .font(.caption)
                                    .foregroundStyle(
                                        .secondary
                                    )
                                }

                                Spacer()

                                Image(
                                    systemName:
                                        selectedIDs
                                            .contains(
                                                exercise.id
                                            )
                                            ? "checkmark.circle.fill"
                                            : "circle"
                                )
                                .foregroundStyle(
                                    selectedIDs
                                        .contains(
                                            exercise.id
                                        )
                                        ? ATHLTHTheme
                                            .accent
                                        : .secondary
                                )
                            }
                        }
                        .disabled(
                            exercise.id ==
                            currentExerciseID
                        )
                    }
                }

                Section {
                    Text(
                        style == .superset
                            ? ATHLTHLocalization.choose(
                                english:
                                    "ATHLTH moves between the linked exercises before starting the rest timer.",
                                norwegian:
                                    "ATHLTH går mellom de koblede øvelsene før hviletimeren starter."
                            )
                            : ATHLTHLocalization.choose(
                                english:
                                    "Circuit mode rotates through all selected exercises, then rests before the next round.",
                                norwegian:
                                    "Sirkelmodus går gjennom alle valgte øvelser og tar deretter pause før neste runde."
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                if currentIsGrouped {
                    Section {
                        Button(
                            role: .destructive
                        ) {
                            onUngroup()
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Remove from group",
                                    norwegian:
                                        "Fjern øvelsesgruppe"
                                ),
                                systemImage:
                                    "link.badge.minus"
                            )
                        }
                    }
                }
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english:
                        "Superset / Circuit",
                    norwegian:
                        "Supersett / sirkel"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement:
                        .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel",
                            norwegian: "Avbryt"
                        )
                    ) {
                        dismiss()
                    }
                }

                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Save",
                            norwegian: "Lagre"
                        )
                    ) {
                        onSave(
                            Array(selectedIDs),
                            style
                        )
                    }
                    .disabled(
                        selectedIDs.count < 2
                    )
                }
            }
        }
    }
}

/// Small exercise artwork reuses the exercise database instead of shipping
/// an extra image. A fallback makes offline sessions equally navigable.
/// Same margins for every row, without the list's own background or lines.
private struct StrengthOverviewRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// Shows what would be cut before anything is.
private struct StrengthShortenWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @State private var minutes: Int?
    @State private var failed = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var parts: ATHLTHLiveExerciseOverview.Parts {
        ATHLTHLiveExerciseOverview.parts(
            strength.activeWorkout?.exercises ?? [], currentID: strength.currentExercise?.id)
    }

    private func name(_ id: UUID) -> String {
        strength.activeWorkout?.exercises.first { $0.id == id }?.exercise.displayName ?? ""
    }

    private func setCount(_ id: UUID) -> Int {
        strength.activeWorkout?.exercises.first { $0.id == id }?.sets.count ?? 0
    }

    var body: some View {
        let order = parts
        let left = ATHLTHLiveExerciseOverview.minutes(
            ATHLTHLiveExerciseOverview.remainingSeconds([order.now].compactMap { $0 } + order.upcoming))
        let choices = [10, 15, 20, 30, 45, 60].filter { $0 < left }
        let plan = minutes.map { ATHLTHLiveWorkoutShortening.plan(order, within: $0 * 60) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tr("About \(left) minutes left. How long do you have?",
                            "Det er ca. \(left) minutter igjen. Hvor lenge har du?"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 10)], spacing: 10) {
                        ForEach(choices, id: \.self) { choice in
                            Button { minutes = choice } label: {
                                Text("\(choice) min")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(minutes == choice ? .white : ATHLTHPlanDesign.accentInk)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(minutes == choice ? ATHLTHTheme.primaryAction : ATHLTHPlanDesign.warmSurface,
                                                in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(minutes == choice ? .isSelected : [])
                        }
                    }
                    if let plan { proposal(plan, order: order) }
                }
                .padding(16)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                if let plan, !plan.isEmpty {
                    Button {
                        if strength.applyShortening(plan) { dismiss() } else { failed = true }
                    } label: {
                        Text(tr("Use this", "Bruk forslaget"))
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                    .background(ATHLTHPlanDesign.canvas)
                    .accessibilityIdentifier("live-shorten-apply")
                }
            }
            .navigationTitle(tr("Short on time", "Kort på tid"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
            }
            .alert(tr("Cannot shorten the workout now", "Kan ikke korte ned økten nå"), isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(tr("Finish the set you are doing first.", "Avslutt settet du holder på med først."))
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func proposal(_ plan: ATHLTHLiveWorkoutShortening.Plan, order: ATHLTHLiveExerciseOverview.Parts) -> some View {
        let ids = ([order.now].compactMap { $0 } + order.upcoming).flatMap(\.exerciseIDs)
        let total = ATHLTHLiveExerciseOverview.minutes(plan.seconds)
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(ids.filter { plan.setCounts[$0] != nil || plan.removed.contains($0) }, id: \.self) { id in
                HStack {
                    Text(name(id))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer(minLength: 8)
                    Text(plan.setCounts[id].map { tr("\(setCount(id)) → \($0) sets", "\(setCount(id)) → \($0) sett") }
                         ?? tr("Removed", "Fjernes"))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .font(.subheadline)
            }
            Text(plan.fits
                 ? tr("Then about \(total) minutes are left.", "Da er det ca. \(total) minutter igjen.")
                 : tr("It cannot get shorter than about \(total) minutes without dropping what you are doing or a whole circuit.",
                      "Kortere enn ca. \(total) minutter går ikke uten å kutte det du holder på med eller en hel sirkel."))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
    }
}

private struct StrengthQueueArtwork: View {
    let exercise: StrengthExerciseLog
    var size: CGFloat = 76

    var body: some View {
        ZStack {
            ATHLTHPlanDesign.warmSurface

            if let url = exercise.exercise.imageURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "dumbbell.fill")
                            .font(.title2)
                            .foregroundStyle(ATHLTHTheme.premiumGold)
                    }
                }
            } else {
                Image(systemName: "dumbbell.fill")
                    .font(.title2)
                    .foregroundStyle(ATHLTHTheme.premiumGold)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.21, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Explicit detection prevents a bar-weight control on dumbbells,
/// resistance machines and bodyweight exercises. Smith machine bars can
/// vary, so their mass is always selected by the athlete.
enum StrengthBarbellExercisePolicy {
    static func usesBar(_ exercise: StrengthExerciseLog) -> Bool {
        usesBarEquipment(
            name: exercise.exercise.name,
            equipment: exercise.exercise.equipment
        )
    }

    static func usesBarEquipment(name: String, equipment: [String]) -> Bool {
        let terms = ([name] + equipment).joined(separator: " ").lowercased()
        if ["dumbbell", "manual", "kettlebell", "hantel", "cable",
            "kabel", "bodyweight", "egenvekt", "uten vekt", "goblet",
            "air squat", "hack squat", "no equipment"].contains(where: terms.contains) {
            return false
        }
        return ["barbell", "smith", "vektstang", "stang",
                "benkpress", "deadlift", "markløft", "knebøy",
                "back squat", "front squat", "skivestang"].contains(where: terms.contains)
    }
}

private struct StrengthActiveExerciseQueueView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var appSession: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var social: SocialStore

    let onSingleSet: (UUID) -> Void
    let onContinuousTraining: () -> Void
    @State private var detailID: UUID?
    @State private var lastTime: String?
    @State private var lastTimes: [UUID: String] = [:]
    @State private var showingShorten = false
    @State private var editMode: EditMode = .inactive
    @State private var pendingStartID: UUID?
    @State private var showingGroupBuilder = false
    @State private var showingUndoConfirmation = false
    @State private var batchExercise: StrengthExerciseLog?
    @State private var replacementExercise: StrengthExerciseLog?
    @State private var groupRestExercise: StrengthExerciseLog?
    @State private var editingGroupRounds: StrengthExerciseLog?
    @State private var editingSets: StrengthExerciseLog?
    @State private var showingEditFailure = false
    @State private var showingSelectionBlocked = false
    @State private var showingExerciseLibrary = false
    @State private var showingAppendWorkout = false
    @State private var showingCustomExerciseEditor = false
    @State private var addingWarmUp = false
    @State private var pendingExercise: ExerciseLibraryEntry?
    @State private var justCreatedExercise: ExerciseLibraryEntry?
    @State private var pendingRemovalID: UUID?
    @State private var editingTargetWeight: StrengthSetTargetWeightEdit?
    @State private var showingRemovalBlocked = false
    @State private var pendingSetCountCorrection:
        (exerciseID: UUID, targetCount: Int, correctedSets: Int)?
    @State private var showingSetCountCorrection = false
    @State private var showingSetCountEditBlocked = false

    private var groupingWorkout: StrengthWorkoutLog? {
        guard var workout = strength.activeWorkout else { return nil }
        // Ad-hoc circuits must not overwrite existing timed groups or warm-ups.
        workout.exercises = workout.exercises.filter {
            !$0.isCompleted && !$0.isWarmUpExercise && $0.groupID == nil &&
            $0.isEmbeddedRunningInterval != true &&
            $0.sets.contains(where: { !$0.isResolved })
        }
        return workout.exercises.count >= 2 ? workout : nil
    }

    private func trainSingleSet(_ exercise: StrengthExerciseLog, set: StrengthSetLog) {
        if strength.selectSetForNow(exerciseID: exercise.id, setID: set.id) {
            onSingleSet(set.id)
            dismiss()
        } else {
            showingSelectionBlocked = true
        }
    }

    private func executionQueueCard(_ workout: StrengthWorkoutLog) -> some View {
        let entries = strength.pendingExecutionQueue
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("Right after this set", "Rett etter dette settet"))
                    .font(.headline)
                Spacer()
                if !entries.isEmpty {
                    Button(ATHLTHLocalization.choose(english: "Clear", norwegian: "Tøm")) {
                        strength.clearStrengthQueue()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .buttonStyle(.plain)
                }
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                if let exercise = workout.exercises.first(where: { $0.id == entry.exerciseID }) {
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .frame(width: 26, height: 26)
                            .background(ATHLTHPlanDesign.warmSurface, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.groupID == nil ? exercise.exercise.displayName : (exercise.groupStyle?.title ?? exercise.exercise.displayName))
                                .font(.subheadline.weight(.semibold))
                            if let set = exercise.sets.first(where: { $0.id == entry.setID }) {
                                Text(ATHLTHLocalization.choose(english: "Set \(set.setNumber)", norwegian: "Sett \(set.setNumber)"))
                                    .font(.caption)
                            } else {
                                let remaining = entry.groupID.map { group in
                                    workout.exercises.filter { $0.groupID == group }.reduce(0) { $0 + $1.sets.filter { !$0.isResolved }.count }
                                } ?? exercise.sets.filter { !$0.isResolved }.count
                                Text(ATHLTHLocalization.choose(english: "\(remaining) remaining sets", norwegian: "\(remaining) gjenstående sett"))
                                    .font(.caption)
                            }
                        }
                        Spacer(minLength: 4)
                        Menu {
                            Button {
                                strength.moveQueuedStrengthToFront(entry.id)
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Move first", norwegian: "Flytt først"), systemImage: "arrow.up.to.line")
                            }
                            Button(role: .destructive) {
                                strength.removeQueuedStrength(entry.id)
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Remove from queue", norwegian: "Fjern fra kø"), systemImage: "xmark")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.title3)
                                .frame(width: 44, height: 44)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }
                        .buttonStyle(.plain)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .draggable(entry.id.uuidString)
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first.flatMap(UUID.init(uuidString:)) else { return false }
                        return strength.moveQueuedStrength(id, before: entry.id)
                    }
                }
            }
        }
        .padding(15)
        .athlthTrainPaper()
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Progress

    private func progressCard(_ workout: StrengthWorkoutLog, parts: ATHLTHLiveExerciseOverview.Parts) -> some View {
        let sets = workout.exercises.flatMap(\.sets)
        let resolved = sets.filter(\.isResolved).count
        let remaining = [parts.now].compactMap { $0 } + parts.upcoming
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("\(resolved) of \(sets.count) sets", "\(resolved) av \(sets.count) sett"))
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 8)
                if !remaining.isEmpty {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        let seconds = ATHLTHLiveExerciseOverview.remainingSeconds(remaining, now: context.date)
                        let end = context.date.addingTimeInterval(TimeInterval(seconds))
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(tr("about \(ATHLTHLiveExerciseOverview.minutes(seconds)) min left",
                                    "ca. \(ATHLTHLiveExerciseOverview.minutes(seconds)) min igjen"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Text(tr("done around ", "ferdig rundt ") + end.formatted(date: .omitted, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        .monospacedDigit()
                    }
                }
            }
            ProgressView(value: Double(resolved), total: Double(max(sets.count, 1)))
                .tint(ATHLTHTheme.primaryAction)
                .accessibilityHidden(true)
            let muscles = remainingMuscles(remaining)
            if !muscles.isEmpty {
                Text(tr("Still to train: ", "Gjenstår: ") + muscles)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !strength.isFollowingSharedOrder && !strength.isManuallyPaused &&
                ATHLTHLiveExerciseOverview.remainingSeconds(remaining) > 10 * 60 {
                Button {
                    showingShorten = true
                } label: {
                    Label(tr("Short on time?", "Kort på tid?"), systemImage: "timer")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("live-overview-shorten")
            }
            if strength.canUndoLatestStrengthSet {
                Button {
                    showingUndoConfirmation = true
                } label: {
                    Label(tr("Undo last recorded set", "Angre siste registrerte sett"), systemImage: "arrow.uturn.backward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .athlthTrainPaper()
    }

    private func remainingMuscles(_ units: [ATHLTHLiveExerciseUnit]) -> String {
        var names: [String] = []
        for muscle in units.flatMap(\.exercises).flatMap(\.exercise.primaryMuscles) {
            let name = exerciseLibrary.localizedBodyPartTitle(ExerciseLibraryStore.canonicalMuscleFilter(muscle))
            if !names.contains(name) { names.append(name) }
        }
        return names.joined(separator: " · ")
    }

    // MARK: Now

    private func nowCard(_ unit: ATHLTHLiveExerciseUnit, next: ATHLTHLiveExerciseUnit?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let style = unit.style {
                Text(style.title + " · " + tr("round \(unit.currentRound) of \(unit.rounds)",
                                               "runde \(unit.currentRound) av \(unit.rounds)"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            ForEach(unit.exercises) { exercise in
                HStack(spacing: 4) {
                    Button { detailID = exercise.id } label: {
                        exerciseLine(exercise, artwork: unit.exercises.count == 1 ? 76 : 52,
                                     active: unit.exercises.count > 1 && exercise.id == strength.currentExercise?.id)
                    }
                    .buttonStyle(.plain)
                    moreMenu(exercise, unit: unit, upcoming: [])
                }
            }
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Label(tr("Continue", "Fortsett"), systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityIdentifier("live-overview-continue")
                if let next, !strength.isFollowingSharedOrder {
                    Button {
                        postponeCurrent(startingWith: next)
                    } label: {
                        Text(tr("Do later", "Ta senere"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(ATHLTHPlanDesign.warmSurface, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .accessibilityHint(tr("Starts the next exercise and puts this one last.",
                                          "Starter neste øvelse og legger denne sist."))
                    .accessibilityIdentifier("live-overview-later")
                }
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .athlthTrainPaper(emphasized: true)
    }

    private func exerciseLine(_ exercise: StrengthExerciseLog, artwork: CGFloat, active: Bool = false) -> some View {
        HStack(spacing: 13) {
            StrengthQueueArtwork(exercise: exercise, size: artwork)
            VStack(alignment: .leading, spacing: 5) {
                Text(exercise.exercise.displayName)
                    .font(.subheadline.weight(active ? .bold : .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text((exercise.isWarmUpExercise ? tr("Warm-up · ", "Oppvarming · ") : "") +
                     ATHLTHLiveExerciseOverview.prescription(exercise))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let last = lastTimes[exercise.id] {
                    Text(tr("Last time: ", "Sist: ") + last)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .lineLimit(1)
                }
                if exercise.id == strength.currentExercise?.id || exercise.sets.contains(where: \.isResolved) {
                    setMarks(exercise)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    /// One mark for each set: done, in progress or left.
    private func setMarks(_ exercise: StrengthExerciseLog) -> some View {
        let done = exercise.sets.filter(\.isResolved).count
        return HStack(spacing: 4) {
            if exercise.sets.count <= 10 {
                ForEach(exercise.sets) { set in
                    Capsule()
                        .fill(set.isResolved ? ATHLTHTheme.primaryAction
                              : set.id == strength.currentSet?.id ? ATHLTHTheme.primaryAction.opacity(0.45)
                              : ATHLTHPlanDesign.secondaryInk.opacity(0.18))
                        .frame(width: 18, height: 5)
                }
            }
            Text("\(done)/\(exercise.sets.count)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("\(done) of \(exercise.sets.count) sets done", "\(done) av \(exercise.sets.count) sett utført"))
    }

    // MARK: Next

    @ViewBuilder
    private func upcomingRows(_ parts: ATHLTHLiveExerciseOverview.Parts) -> some View {
        if !parts.upcoming.isEmpty {
            HStack {
                heading(tr("Next", "Videre"))
                if parts.upcoming.count > 1 && !strength.isFollowingSharedOrder {
                    Button(editMode.isEditing ? tr("Finish", "Ferdig") : tr("Change order", "Endre rekkefølge")) {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("live-overview-reorder")
                }
            }
            .modifier(StrengthOverviewRow())
            if strength.isFollowingSharedOrder {
                Text(tr("You follow the order you agreed on together.", "Dere følger rekkefølgen dere har avtalt."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .modifier(StrengthOverviewRow())
            }
            ForEach(parts.upcoming) { unit in
                upcomingRow(unit, all: parts.upcoming)
                    .modifier(StrengthOverviewRow())
                    .moveDisabled(strength.isFollowingSharedOrder)
            }
            .onMove { from, to in
                var units = parts.upcoming
                units.move(fromOffsets: from, toOffset: to)
                arrange(units)
            }
        }
    }

    private func upcomingRow(_ unit: ATHLTHLiveExerciseUnit, all: [ATHLTHLiveExerciseUnit]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let style = unit.style {
                HStack {
                    Text(style.title + " · " + tr("\(unit.rounds) rounds", "\(unit.rounds) runder"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Spacer()
                    if !editMode.isEditing { startButton(unit) }
                }
                ForEach(unit.exercises) { exercise in
                    HStack(spacing: 4) {
                        Button { detailID = exercise.id } label: { exerciseLine(exercise, artwork: 44) }
                            .buttonStyle(.plain)
                        if !editMode.isEditing { moreMenu(exercise, unit: unit, upcoming: all) }
                    }
                }
            } else if let exercise = unit.exercises.first {
                HStack(spacing: 4) {
                    Button { detailID = exercise.id } label: { exerciseLine(exercise, artwork: 56) }
                        .buttonStyle(.plain)
                    if !editMode.isEditing {
                        startButton(unit)
                        moreMenu(exercise, unit: unit, upcoming: all)
                    }
                }
            }
        }
        .padding(12)
        .athlthTrainPaper()
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if unit.id != all.first?.id && !strength.isFollowingSharedOrder {
                Button { doNext(unit, in: all) } label: {
                    Label(tr("Do next", "Ta neste"), systemImage: "arrow.up.to.line")
                }
                .tint(ATHLTHTheme.primaryAction)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if unit.exercises.count == 1, let exercise = unit.exercises.first {
                Button(role: .destructive) { remove(exercise.id) } label: {
                    Label(tr("Remove", "Fjern"), systemImage: "trash")
                }
            }
        }
        .accessibilityAction(named: tr("Do next", "Ta neste")) { doNext(unit, in: all) }
    }

    private func startButton(_ unit: ATHLTHLiveExerciseUnit) -> some View {
        Button { start(unit) } label: {
            Label(tr("Start", "Start"), systemImage: "play.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(ATHLTHPlanDesign.warmSurface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Start now: ", "Start nå: ") +
                            (unit.style?.title ?? unit.exercises.first?.exercise.displayName ?? ""))
        .accessibilityIdentifier("live-overview-start")
    }

    /// The three dots: everything that is done often, without opening it.
    private func moreMenu(
        _ exercise: StrengthExerciseLog, unit: ATHLTHLiveExerciseUnit, upcoming: [ATHLTHLiveExerciseUnit]
    ) -> some View {
        Menu {
            if canEditSets(exercise) {
                Button { editingSets = exercise } label: {
                    Label(tr("Change reps, time and weight", "Endre reps, tid og vekt"), systemImage: "pencil")
                }
            }
            if strength.canReplaceStrengthExercise(exercise.id) {
                Button { replacementExercise = exercise } label: {
                    Label(tr("Find an alternative", "Finn alternativ"), systemImage: "arrow.left.arrow.right")
                }
            }
            if upcoming.count > 1 && !strength.isFollowingSharedOrder {
                Button { doNext(unit, in: upcoming) } label: {
                    Label(tr("Do next", "Ta neste"), systemImage: "arrow.up.to.line")
                }
                .disabled(upcoming.first?.id == unit.id)
                Button { withAnimation { arrange(upcoming.filter { $0.id != unit.id } + [unit]) } } label: {
                    Label(tr("Do last", "Ta sist"), systemImage: "arrow.down.to.line")
                }
                .disabled(upcoming.last?.id == unit.id)
            }
            Button { detailID = exercise.id } label: {
                Label(tr("Sets and settings", "Sett og innstillinger"), systemImage: "slider.horizontal.3")
            }
            if strength.canRemoveActiveExercise(exercise.id) {
                Button(role: .destructive) { remove(exercise.id) } label: {
                    Label(tr("Remove", "Fjern"), systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("More for ", "Mer for ") + exercise.exercise.displayName)
        .accessibilityIdentifier("live-overview-more")
    }

    /// No question first: it can be brought back with one tap.
    private func remove(_ id: UUID) {
        withAnimation {
            if !strength.removeExerciseKeepingUndo(id) { showingRemovalBlocked = true }
        }
    }

    private var undoRow: some View {
        let work = strength.lastRemovedWork
        let name = work?.exercises.count == 1 && work?.sets.isEmpty == true
            ? work?.exercises.first?.log.exercise.displayName : nil
        return HStack(spacing: 10) {
            Text(name.map { tr("Removed ", "Fjernet ") + $0 } ?? tr("The workout was shortened", "Økten er kortet ned"))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                withAnimation { if !strength.restoreRemovedWork() { showingEditFailure = true } }
            } label: {
                Text(tr("Undo", "Angre"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minWidth: 60, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("live-overview-undo")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(ATHLTHPlanDesign.warmSurface, in: RoundedRectangle(cornerRadius: 14))
    }

    /// One exercise at a time, so a long history never holds up the list.
    private func loadLastTimes(_ exercises: [StrengthExerciseLog]) async {
        var found: [UUID: String] = [:]
        for exercise in exercises where !exercise.isCompleted {
            if Task.isCancelled { return }
            found[exercise.id] = ATHLTHLiveExerciseOverview.lastTime(
                exercise, history: strength.workoutHistory, short: true)
            await Task.yield()
        }
        lastTimes = found
    }

    // MARK: Pause

    private var restCard: some View {
        let between = strength.currentExerciseAllSetsCompleted
        return HStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = Int((strength.restEndsAt?.timeIntervalSince(context.date) ?? 0).rounded(.up))
                VStack(alignment: .leading, spacing: 2) {
                    Text(left > 0 ? TimeInterval(left).clockDuration : tr("Ready", "Klar"))
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(left > 0 ? tr("Pause", "Pause") : tr("The pause is over", "Pausen er over"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 4)
            Button { strength.addRest(seconds: 15) } label: {
                Text(tr("+15 sec", "+15 sek"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(ATHLTHPlanDesign.warmSurface, in: Capsule())
            }
            Button { endRest(between: between) } label: {
                Text(between ? tr("Next exercise", "Neste øvelse") : tr("Skip", "Hopp over"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(ATHLTHTheme.primaryAction, in: Capsule())
            }
            .disabled(between && (!strength.hasNextExercise || strength.advanceHeldForPartner))
            .accessibilityIdentifier("live-overview-skip-rest")
        }
        .buttonStyle(.plain)
        .padding(14)
        .athlthTrainPaper(emphasized: true)
    }

    /// The same steps as the buttons on the workout screen.
    private func endRest(between: Bool) {
        if between {
            strength.moveToNextExercise()
        } else {
            guard strength.skipRest() else {
                showingEditFailure = true
                return
            }
            if strength.currentSet?.resolvedTargetKind == .time { strength.startOrResumeTimedSet() }
        }
        dismiss()
    }

    private var addExerciseRow: some View {
        Button {
            addingWarmUp = false
            showingExerciseLibrary = true
        } label: {
            Label(tr("Add exercise", "Legg til øvelse"), systemImage: "plus")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(ATHLTHPlanDesign.outline, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("live-overview-add")
    }

    private func doneRow(_ unit: ATHLTHLiveExerciseUnit) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(unit.exercises) { exercise in
                Button { detailID = exercise.id } label: {
                    HStack(spacing: 12) {
                        Image(systemName: exercise.sets.contains(where: \.isCompleted) ? "checkmark.circle.fill" : "forward.circle")
                            .font(.title3)
                            .foregroundStyle(ATHLTHTheme.primaryAction)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(exercise.exercise.displayName)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(ATHLTHLiveExerciseOverview.result(exercise))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Order

    private func arrange(_ units: [ATHLTHLiveExerciseUnit]) {
        if !strength.arrangeRemainingExercises(units.flatMap(\.exerciseIDs)) { showingEditFailure = true }
    }

    private func doNext(_ unit: ATHLTHLiveExerciseUnit, in all: [ATHLTHLiveExerciseUnit]) {
        withAnimation { arrange([unit] + all.filter { $0.id != unit.id }) }
    }

    /// A clock that is running is saved with the time used, so ask first.
    private func start(_ unit: ATHLTHLiveExerciseUnit) {
        guard let exercise = unit.nextExercise else { return }
        if let clock = strength.currentTimedSetCountdown, clock.elapsedSeconds() > 0,
           strength.currentSet?.isCompleted == false {
            pendingStartID = exercise.id
        } else {
            startNow(exercise.id)
        }
    }

    private func startNow(_ id: UUID) {
        if strength.startExerciseNow(id) {
            onContinuousTraining()
            dismiss()
        } else {
            showingEditFailure = true
        }
    }

    private func postponeCurrent(startingWith next: ATHLTHLiveExerciseUnit) {
        guard strength.currentTimedSetCountdown == nil, strength.currentSetEffortClock == nil else {
            showingSelectionBlocked = true
            return
        }
        guard let exercise = next.nextExercise else { return }
        withAnimation {
            if strength.startExerciseNow(exercise.id, leavingCurrentLast: true) { onContinuousTraining() }
            else { showingEditFailure = true }
        }
    }

    // MARK: One exercise

    @ViewBuilder
    private func exerciseDetail(_ id: UUID) -> some View {
        if let workout = strength.activeWorkout, let exercise = workout.exercises.first(where: { $0.id == id }) {
            let parts = ATHLTHLiveExerciseOverview.parts(
                workout.exercises, currentID: strength.currentExercise?.id,
                sharedOrder: strength.isFollowingSharedOrder ? strength.sharedExecutionOrder : [])
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    detailHeader(exercise)
                    detailActions(exercise, parts: parts)
                    detailSets(exercise)
                    detailSettings(exercise, workout: workout)
                    if strength.canRemoveActiveExercise(exercise.id) {
                        Button(role: .destructive) { requestRemoval(exercise.id) } label: {
                            Label(tr("Remove from this workout", "Fjern fra denne økten"), systemImage: "trash")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(exercise.exercise.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .task(id: exercise.exercise) {
                lastTime = ATHLTHLiveExerciseOverview.lastTime(exercise, history: strength.workoutHistory)
            }
        } else {
            Color.clear.onAppear { detailID = nil }
        }
    }

    private func detailHeader(_ exercise: StrengthExerciseLog) -> some View {
        HStack(spacing: 14) {
            StrengthQueueArtwork(exercise: exercise, size: 88)
            VStack(alignment: .leading, spacing: 6) {
                Text(ATHLTHLiveExerciseOverview.prescription(exercise))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let lastTime {
                    Text(tr("Last time: ", "Sist: ") + lastTime)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let entry = exerciseLibrary.allExercises.first(where: { $0.id == exercise.exercise.libraryExerciseID }) {
                    NavigationLink {
                        ExerciseDetailView(entry: entry, selectionTitle: nil, onSelect: nil)
                    } label: {
                        Text(tr("How to do it", "Slik gjør du øvelsen"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .athlthTrainPaper()
    }

    @ViewBuilder
    private func detailActions(_ exercise: StrengthExerciseLog, parts: ATHLTHLiveExerciseOverview.Parts) -> some View {
        if let unit = parts.upcoming.first(where: { $0.exerciseIDs.contains(exercise.id) }) {
            VStack(spacing: 10) {
                Button { start(unit) } label: {
                    Label(tr("Start now", "Start nå"), systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 14))
                }
                if parts.upcoming.count > 1 && !strength.isFollowingSharedOrder {
                    HStack(spacing: 10) {
                        orderButton(tr("Do next", "Ta neste"), icon: "arrow.up.to.line",
                                    disabled: parts.upcoming.first?.id == unit.id) {
                            doNext(unit, in: parts.upcoming)
                        }
                        orderButton(tr("Do last", "Ta sist"), icon: "arrow.down.to.line",
                                    disabled: parts.upcoming.last?.id == unit.id) {
                            arrange(parts.upcoming.filter { $0.id != unit.id } + [unit])
                        }
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func orderButton(_ title: String, icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(ATHLTHPlanDesign.warmSurface, in: RoundedRectangle(cornerRadius: 14))
        }
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }

    /// EMOM and AMRAP follow a fixed clock, so their sets are not edited one by one.
    private func canEditSets(_ exercise: StrengthExerciseLog) -> Bool {
        exercise.groupStyle != .emom && exercise.groupStyle != .amrap && !strength.isManuallyPaused &&
            exercise.sets.contains { !$0.isResolved }
    }

    private func detailSets(_ exercise: StrengthExerciseLog) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if canEditSets(exercise) {
                settingButton(tr("Change reps, time and weight", "Endre reps, tid og vekt"), icon: "pencil") {
                    editingSets = exercise
                }
                Divider()
            }
            ForEach(exercise.sets) { set in
                detailSetRow(exercise, set: set)
                Divider()
            }
            if let skipped = exercise.skippedPlannedSetCount, skipped > 0 {
                Text(tr("\(skipped) planned sets skipped", "\(skipped) planlagte sett hoppet over"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.vertical, 8)
            }
            setCountEditor(exercise)
        }
        .padding(.horizontal, 14)
        .athlthTrainPaper()
    }

    private func detailSetRow(_ exercise: StrengthExerciseLog, set: StrengthSetLog) -> some View {
        let fixedClock = exercise.groupStyle == .emom || exercise.groupStyle == .amrap
        let canEditTarget = set.isCompleted ? set.resolvedLoadKind == .weightKilograms
            : !set.isResolved && !fixedClock
        return HStack(spacing: 8) {
            Button {
                if set.isCompleted {
                    editingTargetWeight = StrengthSetTargetWeightEdit(
                        exerciseID: exercise.id, setID: set.id, setNumber: set.setNumber,
                        plannedKilograms: set.plannedWeightKilograms,
                        recordedKilograms: set.completedWeightKilograms)
                } else {
                    editingSets = exercise
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: set.isCompleted ? "checkmark.circle.fill"
                          : set.skippedAt != nil ? "forward.circle" : "circle")
                        .foregroundStyle(set.isCompleted ? ATHLTHTheme.primaryAction : ATHLTHPlanDesign.secondaryInk)
                    Text(tr("Set \(set.setNumber)", "Sett \(set.setNumber)"))
                        .fontWeight(.semibold)
                    Spacer(minLength: 6)
                    Text(ATHLTHLiveExerciseOverview.setLine(set))
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    if canEditTarget {
                        Image(systemName: "pencil")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canEditTarget)
            .accessibilityHint(set.isCompleted
                ? tr("Edit the target weight. Your recorded weight stays.", "Rediger målvekten. Vekten du registrerte, blir stående.")
                : tr("Edit this set", "Rediger settet"))
            if !set.isResolved { setMenu(exercise, set: set) }
        }
    }

    private func setMenu(_ exercise: StrengthExerciseLog, set: StrengthSetLog) -> some View {
        Menu {
            Button { trainSingleSet(exercise, set: set) } label: {
                Label(tr("Train only this set", "Tren bare dette settet"), systemImage: "play.circle")
            }
            if exercise.groupID == nil && !strength.isFollowingSharedOrder {
                Button {
                    if strength.enqueueStrength(exerciseID: exercise.id, setID: set.id, next: true) { onContinuousTraining() }
                    else { showingEditFailure = true }
                } label: {
                    Label(tr("Right after the current set", "Rett etter settet du holder på med"),
                          systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Button { batchExercise = exercise } label: {
                    Label(tr("Queue several sets", "Legg flere sett i kø"), systemImage: "checklist")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("More for set \(set.setNumber)", "Mer for sett \(set.setNumber)"))
    }

    @ViewBuilder
    private func detailSettings(_ exercise: StrengthExerciseLog, workout: StrengthWorkoutLog) -> some View {
        let rounds = exercise.groupStyle == .circuit || exercise.groupStyle == .superset
        let canReplace = strength.canReplaceStrengthExercise(exercise.id)
        let usesBar = StrengthBarbellExercisePolicy.usesBar(exercise)
        let canWarmUp = !exercise.sets.contains(where: \.isCompleted) && exercise.groupID == nil
        if canReplace || usesBar || rounds || canWarmUp {
            VStack(alignment: .leading, spacing: 0) {
                if canReplace {
                    settingButton(tr("Find an alternative", "Finn alternativ"), icon: "arrow.left.arrow.right") {
                        replacementExercise = exercise
                    }
                }
                if canWarmUp {
                    Toggle(isOn: Binding(
                        get: { exercise.isWarmUpExercise },
                        set: { _ = strength.setWarmUpExercise(exercise.id, isWarmUp: $0) }
                    )) {
                        Label(tr("Warm-up", "Oppvarming"), systemImage: "flame")
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    .tint(ATHLTHTheme.primaryAction)
                    .frame(minHeight: 50)
                }
                if usesBar { barWeightRow(exercise) }
                if rounds {
                    settingButton(tr("Coming rounds", "Kommende runder"), icon: "repeat") {
                        editingGroupRounds = exercise
                    }
                    settingButton(tr("Rest between exercises and rounds", "Pause mellom øvelser og runder"), icon: "timer") {
                        groupRestExercise = exercise
                    }
                    stationOrder(exercise, workout: workout)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .athlthTrainPaper()
        }
    }

    private func settingButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .font(.subheadline)
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Before the first round only, so nobody lands in the wrong round.
    @ViewBuilder
    private func stationOrder(_ exercise: StrengthExerciseLog, workout: StrengthWorkoutLog) -> some View {
        let stations = workout.exercises.filter { $0.groupID == exercise.groupID }
        if !strength.isFollowingSharedOrder, let index = stations.firstIndex(where: { $0.id == exercise.id }),
           stations.allSatisfy({ station in station.sets.allSatisfy { !$0.isResolved } }) {
            if index > 0 {
                settingButton(tr("Move earlier in the round", "Flytt tidligere i runden"), icon: "arrow.up") {
                    _ = strength.moveActiveExercise(exercise.id, before: stations[index - 1].id)
                }
            }
            if index < stations.count - 1 {
                settingButton(tr("Move later in the round", "Flytt senere i runden"), icon: "arrow.down") {
                    _ = strength.moveActiveExercise(stations[index + 1].id, before: exercise.id)
                }
            }
        }
    }

    private func barWeightRow(_ exercise: StrengthExerciseLog) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(tr("Bar weight", "Stangvekt"), systemImage: "scalemass")
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                Menu {
                    Button(tr("Not set", "Ikke valgt")) {
                        _ = strength.setActiveExerciseBarWeight(exercise.id, kilograms: nil)
                    }
                    ForEach([0.0, 5.0, 10.0, 15.0, 20.0, 25.0], id: \.self) { kg in
                        Button(String(format: "%.0f kg", kg)) {
                            _ = strength.setActiveExerciseBarWeight(exercise.id, kilograms: kg)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(String(format: "%.0f kg", exercise.barWeightKilograms ?? 20))
                        Image(systemName: "chevron.up.chevron.down")
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 44)
                }
            }
            .font(.subheadline)
            if exercise.barWeightKilograms != nil {
                Text(tr("Enter plates separately on the live card. ATHLTH records their total plus the bar.",
                        "Legg inn skivene separat på øktkortet. ATHLTH lagrer skivene pluss stangen som totalvekt."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.bottom, 8)
            }
        }
    }

    private var exercisePendingRemovalName: String {
        guard let id = pendingRemovalID,
              let workout = strength.activeWorkout,
              let exercise = workout.exercises.first(where: { $0.id == id })
        else {
            return ATHLTHLocalization.choose(
                english: "this exercise", norwegian: "denne øvelsen")
        }
        return exercise.exercise.displayName
    }

    private var exerciseRemovalSheet: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Image(systemName: "trash")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.red)
                    .frame(width: 49, height: 49)
                    .background(Color.red.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 15))
                Spacer()
                Button {
                    pendingRemovalID = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 34, height: 34)
                        .background(ATHLTHPlanDesign.warmSurface, in: Circle())
                }
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Cancel", norwegian: "Avbryt"))
            }

            Text(ATHLTHLocalization.choose(
                english: "Remove exercise?",
                norwegian: "Fjerne øvelsen?"
            ))
            .font(.system(size: 23, weight: .semibold, design: .serif))
            .foregroundStyle(ATHLTHPlanDesign.ink)

            Text(exercisePendingRemovalName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Text(ATHLTHLocalization.choose(
                english: "Only the workout in progress is changed. The saved training plan stays as it is. Completed sets cannot be removed.",
                norwegian: "Kun den pågående økten endres. Treningsplanen beholdes, og fullførte sett kan ikke fjernes."
            ))
            .font(.subheadline)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Button(role: .destructive) {
                if let id = pendingRemovalID {
                    let removed = strength.removeExerciseKeepingUndo(id)
                    pendingRemovalID = nil
                    if removed { detailID = nil } else { showingRemovalBlocked = true }
                }
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Remove from this workout",
                    norwegian: "Fjern fra denne økten"
                ), systemImage: "trash")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding(23)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ATHLTHPremiumCanvas(accent: ATHLTHTheme.premiumGold.opacity(0.12)))
    }

    private func requestRemoval(_ id: UUID) {
        guard strength.canRemoveActiveExercise(id) else {
            showingRemovalBlocked = true
            return
        }
        pendingRemovalID = id
    }

    private func requestSetCount(
        for exercise: StrengthExerciseLog,
        count: Int
    ) {
        guard (1...20).contains(count), count != exercise.sets.count
        else { return }

        let recorded = exercise.sets.filter(\.isCompleted).count
        if count < recorded {
            pendingSetCountCorrection = (
                exerciseID: exercise.id,
                targetCount: count,
                correctedSets: recorded - count
            )
            showingSetCountCorrection = true
        } else if !strength.adjustActiveExerciseSetCount(
            exercise.id, to: count
        ) {
            showingSetCountEditBlocked = true
        }
    }

    private func setCountEditor(_ exercise: StrengthExerciseLog) -> some View {
        let count = exercise.sets.count
        let completed = exercise.sets.filter(\.isCompleted).count
        let remaining = count - completed

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: "square.stack.3d.up")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)

                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "Number of sets",
                        norwegian: "Antall sett"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)

                    Text(ATHLTHLocalization.choose(
                        english: "\(completed) completed · \(remaining) remaining",
                        norwegian: "\(completed) utført · \(remaining) gjenstår"
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }

                Spacer(minLength: 3)

                HStack(spacing: 2) {
                    Button {
                        requestSetCount(for: exercise, count: count - 1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 39, height: 42)
                            .contentShape(Rectangle())
                    }
                    .disabled(count <= 1)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Reduce number of sets",
                        norwegian: "Reduser antall sett"
                    ))

                    Text("\(count)")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .frame(minWidth: 20)
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "\(count) planned sets",
                            norwegian: "\(count) planlagte sett"
                        ))

                    Button {
                        requestSetCount(for: exercise, count: count + 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 39, height: 42)
                            .contentShape(Rectangle())
                    }
                    .disabled(count >= 20)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Increase number of sets",
                        norwegian: "Øk antall sett"
                    ))
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .background(
                    ATHLTHPlanDesign.warmSurface,
                    in: Capsule()
                )
                .buttonStyle(.plain)
                .accessibilityIdentifier("strength-live-set-count-stepper")
            }

            if completed > 0 && remaining > 0 {
                Button {
                    requestSetCount(
                        for: exercise,
                        count: completed
                    )
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Keep \(completed) completed sets · remove \(remaining) remaining",
                            norwegian: "Behold \(completed) utført · fjern \(remaining) gjenstående"
                        ),
                        systemImage: "minus.circle"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(maxWidth: .infinity, minHeight: 39, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("strength-live-remove-pending-sets")
            } else if completed > 1 && remaining == 0 {
                Button {
                    requestSetCount(for: exercise, count: 1)
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Correct the log to 1 actually performed set…",
                            norwegian: "Korriger til 1 faktisk utført sett …"
                        ),
                        systemImage: "pencil.circle"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(maxWidth: .infinity, minHeight: 39, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("strength-live-correct-recorded-sets")
            }
        }
        .padding(.vertical, 10)
        .accessibilityIdentifier("strength-live-set-count-editor")
    }

    var body: some View {
        NavigationStack {
            Group {
                if let workout = strength.activeWorkout {
                    let parts = ATHLTHLiveExerciseOverview.parts(
                        workout.exercises, currentID: strength.currentExercise?.id,
                        sharedOrder: strength.isFollowingSharedOrder ? strength.sharedExecutionOrder : [])
                    List {
                        progressCard(workout, parts: parts)
                            .modifier(StrengthOverviewRow())
                        if let id = social.recordingWorkoutSessionID,
                           let context = SharedWorkoutActionContext.current(social: social, sessionID: id) {
                            SharedWorkoutActionPanel(context: context)
                                .athlthStablePresentationBoundary()
                                .modifier(StrengthOverviewRow())
                        }
                        if strength.isResting {
                            restCard
                                .modifier(StrengthOverviewRow())
                        }
                        if strength.canRestoreRemovedWork {
                            undoRow
                                .modifier(StrengthOverviewRow())
                        }
                        if let now = parts.now {
                            heading(tr("Now", "Nå"))
                                .modifier(StrengthOverviewRow())
                            nowCard(now, next: parts.upcoming.first)
                                .modifier(StrengthOverviewRow())
                        }
                        // Only there when something has been queued.
                        if !strength.pendingExecutionQueue.isEmpty {
                            executionQueueCard(workout)
                                .modifier(StrengthOverviewRow())
                        }
                        upcomingRows(parts)
                        addExerciseRow
                            .modifier(StrengthOverviewRow())
                        if !parts.done.isEmpty {
                            heading(tr("Done", "Utført"))
                                .modifier(StrengthOverviewRow())
                            ForEach(parts.done) { unit in
                                doneRow(unit)
                                    .modifier(StrengthOverviewRow())
                            }
                        }
                        Text(tr("Changes only apply to this workout. Your saved plan stays as it is.",
                                "Endringer gjelder bare denne økten. Den lagrede planen din blir som den er."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .modifier(StrengthOverviewRow())
                    }
                    .listStyle(.plain)
                    .environment(\.editMode, $editMode)
                    .sensoryFeedback(.selection, trigger: workout.exercises.map(\.id))
                    .task(id: workout.exercises.map(\.exercise)) { await loadLastTimes(workout.exercises) }
                    .onChange(of: parts.upcoming.count) { _, count in
                        if count < 2 { editMode = .inactive }
                    }
                } else {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(
                            english: "No active workout",
                            norwegian: "Ingen aktiv økt"
                        ),
                        systemImage: "dumbbell"
                    )
                }
            }
            .navigationDestination(item: $detailID) { id in exerciseDetail(id) }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Exercise overview",
                    norwegian: "Øvelsesoversikt"
                )
            )
            .scrollContentBackground(.hidden)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Done",
                            norwegian: "Ferdig"
                        )
                    ) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            addingWarmUp = false
                            showingExerciseLibrary = true
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Add exercise", norwegian: "Legg til øvelse"
                            ), systemImage: "dumbbell.fill")
                        }
                        Button {
                            addingWarmUp = true
                            showingExerciseLibrary = true
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Add warm-up", norwegian: "Legg til oppvarming"
                            ), systemImage: "flame")
                        }
                        Button {
                            showingAppendWorkout = true
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Add saved workout",
                                norwegian: "Legg til lagret treningsøkt"
                            ), systemImage: "rectangle.stack.badge.plus")
                        }
                        Button {
                            addingWarmUp = false
                            showingCustomExerciseEditor = true
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Create my exercise", norwegian: "Opprett egen øvelse"
                            ), systemImage: "plus.square.on.square")
                        }
                        if groupingWorkout != nil && !strength.isFollowingSharedOrder {
                            Button { showingGroupBuilder = true } label: {
                                Label(tr("Combine into superset or circuit", "Slå sammen til supersett eller sirkel"),
                                      systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Add an exercise, warm-up or custom exercise",
                        norwegian: "Legg til øvelse, oppvarming eller egen øvelse"
                    ))
                }
            }
        }
        // A single exercise should not open a half-screen sheet with
        // hundreds of points of unused empty space.
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackground(ATHLTHPlanDesign.canvas)
        .sheet(isPresented: $showingGroupBuilder) {
            if let workout = groupingWorkout,
               let first = workout.exercises.first {
                StrengthExerciseGroupBuilderView(
                    workout: workout, currentExerciseID: first.id, initialStyle: .circuit
                ) { ids, style in
                    let eligible = Set(groupingWorkout?.exercises.map(\.id) ?? [])
                    guard ids.count >= 2, Set(ids).isSubset(of: eligible) else {
                        showingGroupBuilder = false
                        return
                    }
                    strength.groupExercises(ids: ids, style: style)
                    _ = strength.arrangeRemainingExercises([])
                    onContinuousTraining()
                    showingGroupBuilder = false
                } onUngroup: {
                    showingGroupBuilder = false
                }
            }
        }
        .alert(ATHLTHLocalization.choose(
            english: "Finish the active set first", norwegian: "Avslutt pågående sett først"
        ), isPresented: $showingSelectionBlocked) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Complete or stop the current set before choosing another.",
                norwegian: "Fullfør eller stopp det pågående settet før du velger et annet."
            ))
        }
        .confirmationDialog(
            tr("Start another exercise?", "Starte en annen øvelse?"),
            isPresented: Binding(get: { pendingStartID != nil }, set: { if !$0 { pendingStartID = nil } }),
            titleVisibility: .visible, presenting: pendingStartID
        ) { id in
            Button(tr("Save the set and start", "Lagre settet og start")) { startNow(id) }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: { _ in
            Text(tr("The set you are doing is saved with the time you have used so far.",
                    "Settet du holder på med, lagres med tiden du har brukt så langt."))
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Undo mistaken result?", norwegian: "Angre feilregistrert sett?"),
                            isPresented: $showingUndoConfirmation, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Undo last set", norwegian: "Angre siste sett"), role: .destructive) {
                if !strength.undoLatestStrengthSet() { showingEditFailure = true }
            }
        } message: {
            Text(ATHLTHLocalization.choose(english: "Only undo if the set was recorded incorrectly.", norwegian: "Angre kun dersom settet ble feilregistrert."))
        }
        .alert(ATHLTHLocalization.choose(english: "Cannot change this item now", norwegian: "Kan ikke endre dette nå"), isPresented: $showingEditFailure) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $batchExercise) { exercise in
            StrengthQueueBatchPicker(exercise: exercise) { ids in
                if strength.enqueueStrengthSets(exerciseID: exercise.id, setIDs: ids) { onContinuousTraining() }
                else { showingEditFailure = true }
                batchExercise = nil
            }
        }
        .sheet(item: $replacementExercise) { exercise in
            ATHLTHLiveExerciseSwapView(current: exercise) { selected in
                strength.replacePendingStrengthExercise(exercise.id, with: selected.exercise)
            }
        }
        .sheet(isPresented: $showingShorten) {
            StrengthShortenWorkoutSheet()
        }
        .sheet(item: $editingSets) { exercise in
            StrengthEditSetsSheet(exercise: exercise)
        }
        .sheet(item: $editingGroupRounds) { exercise in
            if let groupID = exercise.groupID {
                StrengthQueueRoundsEditor(groupID: groupID)
            }
        }
        .sheet(item: $groupRestExercise) { exercise in
            StrengthQueueGroupRestEditor(exercise: exercise) { station, round in
                strength.setLiveGroupRest(exerciseID: exercise.id, station: station, round: round)
                groupRestExercise = nil
            }
        }
        .sheet(isPresented: $showingAppendWorkout) {
            ActiveHybridWorkoutPicker { planned, startNow in
                strength.appendWorkoutDuringSession(
                    planned, startNow: startNow
                )
            }
            .environmentObject(appSession)
        }
        .sheet(isPresented: $showingExerciseLibrary) {
            NavigationStack {
                ExerciseLibraryView(
                    selectionTitle: ATHLTHLocalization.choose(
                        english: addingWarmUp ? "Add warm-up" : "Add exercise",
                        norwegian: addingWarmUp ? "Legg til oppvarming" : "Legg til øvelse"
                    ),
                    allowsEquipmentScan: true
                ) { entry in
                    showingExerciseLibrary = false
                    pendingExercise = entry
                }
            }
        }
        .sheet(isPresented: $showingCustomExerciseEditor) {
            CustomExerciseEditorView(onSaved: { entry in
                justCreatedExercise = entry
            })
            .environmentObject(exerciseLibrary)
            .environmentObject(appSession)
        }
        .onChange(of: showingCustomExerciseEditor) { _, visible in
            if !visible, let created = justCreatedExercise {
                justCreatedExercise = nil
                pendingExercise = created
            }
        }
        .sheet(item: $pendingExercise) { entry in
            FreestyleExercisePrescriptionView(
                entry: entry,
                initialWarmUp: addingWarmUp,
                sharedContext: social.recordingWorkoutSessionID.flatMap { SharedWorkoutActionContext.current(social: social, sessionID: $0) }
            ) { sets, reps, targetKind, duration, loadKind, weight,
                resistance, rest, warmUpSets, openEndedTime in
                strength.appendExercise(
                    entry.exercise,
                    sets: sets,
                    reps: reps,
                    targetKind: targetKind,
                    targetDurationSeconds: duration,
                    loadKind: loadKind,
                    targetWeightKilograms: weight,
                    targetResistanceLevel: resistance,
                    restSeconds: rest,
                    warmUpSets: warmUpSets,
                    openEndedTime: openEndedTime
                )
            }
        }
        .sheet(item: $editingTargetWeight) { target in
            StrengthSetTargetWeightEditor(target: target) { updatedKilograms in
                _ = strength.updateActiveSetTargetWeight(
                    exerciseID: target.exerciseID,
                    setID: target.setID,
                    kilograms: updatedKilograms
                )
            }
            .presentationDetents([.height(322)])
            .presentationDragIndicator(.visible)
        }
        .sheet(
            isPresented: Binding(
                get: { pendingRemovalID != nil },
                set: { if !$0 { pendingRemovalID = nil } }
            )
        ) {
            exerciseRemovalSheet
                .presentationDetents([.height(342)])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Correct recorded sets?",
                norwegian: "Korrigere registrerte sett?"
            ),
            isPresented: $showingSetCountCorrection,
            titleVisibility: .visible
        ) {
            if let pending = pendingSetCountCorrection {
                Button(
                    ATHLTHLocalization.choose(
                        english: "Remove \(pending.correctedSets) incorrectly recorded sets",
                        norwegian: "Slett \(pending.correctedSets) feilregistrerte sett"
                    ),
                    role: .destructive
                ) {
                    if !strength.adjustActiveExerciseSetCount(
                        pending.exerciseID,
                        to: pending.targetCount,
                        correctRecordedSets: true
                    ) {
                        showingSetCountEditBlocked = true
                    }
                    pendingSetCountCorrection = nil
                }
            }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "This also removes saved results from the most recently listed sets in the active session. Only confirm if those sets were NOT actually performed. Your saved training plan stays unchanged.",
                norwegian: "Dette sletter også registrerte resultater fra de siste settene i den pågående økten. Bekreft kun dersom settene IKKE faktisk ble utført. Den lagrede treningsplanen endres ikke."
            ))
        }
        .alert(ATHLTHLocalization.choose(
            english: "Finish the current set first",
            norwegian: "Avslutt pågående sett først"
        ), isPresented: $showingSetCountEditBlocked) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "A running set cannot be removed. Complete or stop its timer and then adjust the number of sets.",
                norwegian: "Et pågående sett kan ikke fjernes. Fullfør eller stopp tidtakingen og juster deretter antall sett."
            ))
        }
        .alert(ATHLTHLocalization.choose(
            english: "Recorded sets are protected",
            norwegian: "Registrerte sett er beskyttet"
        ), isPresented: $showingRemovalBlocked) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "An exercise with completed sets or a running timed set cannot be deleted. Finish the active timer before removing an unrecorded exercise.",
                norwegian: "Øvelser med fullførte sett eller et pågående tidssett kan ikke slettes. Avslutt tidtakingen før du fjerner en øvelse uten registrerte sett."
            ))
        }
    }
}

private struct StrengthQueueBatchPicker: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: StrengthExerciseLog
    let onSave: (Set<UUID>) -> Void
    @State private var selection: Set<UUID> = []

    var body: some View {
        NavigationStack {
            List(exercise.sets.filter { !$0.isResolved }) { set in
                Button {
                    if selection.contains(set.id) { selection.remove(set.id) }
                    else { selection.insert(set.id) }
                } label: {
                    HStack {
                        Text(ATHLTHLocalization.choose(english: "Set \(set.setNumber)", norwegian: "Sett \(set.setNumber)"))
                        Spacer()
                        Text(set.resolvedTargetKind == .time
                             ? TimeInterval(set.plannedDurationSeconds ?? 0).clockDuration
                             : "\(set.plannedReps ?? 0) reps")
                            .foregroundStyle(.secondary)
                        Image(systemName: selection.contains(set.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                }
                .buttonStyle(.plain)
            }
            .navigationTitle(exercise.exercise.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Queue (\(selection.count))", norwegian: "Legg i kø (\(selection.count))")) {
                        onSave(selection)
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Every set that is not started, with its own reps or time, weight and pause.
private struct StrengthEditSetsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let exercise: StrengthExerciseLog

    private struct Values: Equatable {
        var reps: Double
        var seconds: Double
        var weight: Double
        var level: Double
        var rest: Double

        init(_ set: StrengthSetLog, override: Int?) {
            reps = Double(set.plannedReps ?? 0)
            seconds = Double(set.plannedDurationSeconds ?? 0)
            weight = set.plannedWeightKilograms ?? 0
            level = Double(set.plannedResistanceLevel ?? 5)
            rest = Double(override ?? set.restSeconds ?? 90)
        }
    }

    @State private var values: [UUID: Values]
    @State private var original: [UUID: Values]
    @State private var failed = false

    init(exercise: StrengthExerciseLog) {
        self.exercise = exercise
        var start: [UUID: Values] = [:]
        for set in exercise.sets where !set.isResolved {
            start[set.id] = Values(set, override: exercise.restSecondsOverride)
        }
        _values = State(initialValue: start)
        _original = State(initialValue: start)
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func isRunning(_ set: StrengthSetLog) -> Bool {
        strength.currentSet?.id == set.id &&
            (strength.currentSetEffortClock != nil || strength.currentTimedSetCountdown != nil)
    }

    private var editable: [StrengthSetLog] {
        exercise.sets.filter { !$0.isResolved && !isRunning($0) }
    }

    var body: some View {
        let open = editable
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(exercise.sets) { set in
                        if open.contains(where: { $0.id == set.id }) {
                            card(set, following: following(set, in: open))
                        } else {
                            lockedRow(set)
                        }
                    }
                    Text(tr("Only this workout changes. Sets you have done or started stay as they are.",
                            "Bare denne økten endres. Sett du har gjort eller startet, blir som de er."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(exercise.exercise.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save", "Lagre")) { save() }
                        .disabled(values == original)
                        .accessibilityIdentifier("live-edit-sets-save")
                }
            }
            .alert(tr("Some sets could not be changed", "Noen sett kunne ikke endres"), isPresented: $failed) {
                Button("OK") { dismiss() }
            } message: {
                Text(tr("They have been started or finished in the meantime.", "De er startet eller fullført i mellomtiden."))
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    /// Sets below that a value can be copied to; warm-ups stay apart.
    private func following(_ set: StrengthSetLog, in open: [StrengthSetLog]) -> [UUID] {
        open.filter { $0.setNumber > set.setNumber && ($0.isWarmUp == true) == (set.isWarmUp == true) }.map(\.id)
    }

    private func lockedRow(_ set: StrengthSetLog) -> some View {
        HStack(spacing: 10) {
            Image(systemName: set.isCompleted ? "checkmark.circle.fill" : set.isResolved ? "forward.circle" : "play.circle")
                .foregroundStyle(ATHLTHTheme.primaryAction)
            Text(tr("Set \(set.setNumber)", "Sett \(set.setNumber)"))
                .fontWeight(.semibold)
            Spacer(minLength: 6)
            Text(set.isResolved ? ATHLTHLiveExerciseOverview.setLine(set) : tr("In progress", "Pågår nå"))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .font(.subheadline)
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
    }

    private func card(_ set: StrengthSetLog, following: [UUID]) -> some View {
        let current = values[set.id]
        let differs = following.contains { values[$0] != current }
        return VStack(alignment: .leading, spacing: 10) {
            Text(tr("Set \(set.setNumber)", "Sett \(set.setNumber)") +
                 (set.isWarmUp == true ? tr(" · warm-up", " · oppvarming") : ""))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], spacing: 10) {
                if set.resolvedTargetKind == .reps {
                    tile("Reps", set, \.reps, step: 1, range: 1...999)
                } else {
                    tile(tr("Seconds", "Sekunder"), set, \.seconds, step: 5, range: 0...999)
                }
                if set.resolvedLoadKind == .weightKilograms {
                    tile(tr("Weight, kg", "Vekt, kg"), set, \.weight, step: 2.5, range: 0...999.5, decimal: true)
                } else if set.resolvedLoadKind == .resistanceLevel {
                    tile(tr("Level", "Nivå"), set, \.level, step: 1, range: 1...10)
                }
                if exercise.groupID == nil {
                    tile(tr("Pause, sec", "Pause, sek"), set, \.rest, step: 15, range: 0...600)
                }
            }
            if differs, let current {
                Button {
                    for id in following { values[id] = current }
                } label: {
                    Text(following.count == 1
                         ? tr("Use on the set below too", "Bruk på settet under også")
                         : tr("Use on the \(following.count) sets below too", "Bruk på de \(following.count) settene under også"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .athlthTrainPaper()
    }

    private func tile(
        _ title: String, _ set: StrengthSetLog, _ path: WritableKeyPath<Values, Double> & Sendable,
        step: Double, range: ClosedRange<Double>, decimal: Bool = false
    ) -> some View {
        let value = Binding<Double>(
            get: { values[set.id]?[keyPath: path] ?? 0 },
            set: { values[set.id]?[keyPath: path] = min($0, range.upperBound) }
        )
        return VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            HStack(spacing: 0) {
                stepButton("minus", title: tr("Less: ", "Mindre: ") + title) {
                    value.wrappedValue = max(value.wrappedValue - step, range.lowerBound)
                }
                StrengthClearableNumericField(value: value, allowsDecimal: decimal, size: 19, alignment: .center)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityLabel(title)
                stepButton("plus", title: tr("More: ", "Mer: ") + title) {
                    value.wrappedValue = min(value.wrappedValue + step, range.upperBound)
                }
            }
            .background(ATHLTHPlanDesign.warmSurface, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func stepButton(_ icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    /// Only what was changed is written, so nothing typed for the current set is lost.
    private func save() {
        var complete = true
        for set in exercise.sets {
            guard let new = values[set.id], let old = original[set.id], new != old else { continue }
            let saved = strength.updatePendingStrengthSet(
                exerciseID: exercise.id, setID: set.id,
                reps: new.reps != old.reps ? Int(new.reps) : nil,
                duration: new.seconds != old.seconds ? Int(new.seconds) : nil,
                weight: new.weight != old.weight ? new.weight : nil,
                rest: new.rest != old.rest ? Int(new.rest) : nil,
                resistance: new.level != old.level ? Int(new.level) : nil)
            if !saved { complete = false }
        }
        if complete { dismiss() } else { failed = true }
    }
}

private struct StrengthQueueRoundsEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let groupID: UUID
    @State private var pendingRemoval: Int?
    @State private var blocked = false

    private var stations: [StrengthExerciseLog] {
        strength.activeWorkout?.exercises.filter { $0.groupID == groupID } ?? []
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(0..<(stations.map(\.sets.count).min() ?? 0), id: \.self) { round in
                    let available = stations.allSatisfy { !$0.sets[round].isResolved && $0.sets[round].id != strength.currentSet?.id }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(ATHLTHLocalization.choose(english: "Round \(round + 1)", norwegian: "Runde \(round + 1)"))
                                .font(.headline)
                            Spacer()
                            if available {
                                Menu {
                                    if round > 0 {
                                        Button(ATHLTHLocalization.choose(english: "Move up", norwegian: "Flytt opp")) {
                                            blocked = !strength.editFutureStrengthRound(groupID: groupID, round: round, moveTo: round - 1)
                                        }
                                    }
                                    if round + 1 < (stations.map(\.sets.count).min() ?? 0) {
                                        Button(ATHLTHLocalization.choose(english: "Move down", norwegian: "Flytt ned")) {
                                            blocked = !strength.editFutureStrengthRound(groupID: groupID, round: round, moveTo: round + 1)
                                        }
                                    }
                                    Button(ATHLTHLocalization.choose(english: "Skip round", norwegian: "Hopp over runde"), role: .destructive) {
                                        pendingRemoval = round
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle").font(.title3)
                                }
                            } else {
                                Image(systemName: "lock").foregroundStyle(.secondary)
                            }
                        }
                        ForEach(stations) { exercise in
                            let set = exercise.sets[round]
                            HStack {
                                Text(exercise.exercise.displayName)
                                Spacer()
                                Text(set.resolvedTargetKind == .time
                                     ? TimeInterval(set.plannedDurationSeconds ?? 0).clockDuration
                                     : "\(set.plannedReps ?? 0) reps")
                                if set.isCompleted { Image(systemName: "checkmark.circle.fill") }
                                else if set.isResolved { Image(systemName: "forward.end") }
                            }
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "Rounds", norwegian: "Runder"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
                }
            }
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Skip this round?", norwegian: "Hoppe over denne runden?"),
                            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
                            titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Skip round", norwegian: "Hopp over runde"), role: .destructive) {
                if let round = pendingRemoval {
                    blocked = !strength.editFutureStrengthRound(groupID: groupID, round: round)
                }
                pendingRemoval = nil
            }
        }
        .alert(ATHLTHLocalization.choose(english: "Only completely pending rounds can be changed.", norwegian: "Kun runder som ikke er påbegynt kan endres."), isPresented: $blocked) {
            Button("OK", role: .cancel) {}
        }
    }
}

private struct StrengthQueueGroupRestEditor: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: StrengthExerciseLog
    let onSave: (Int, Int) -> Void
    @State private var station: Int
    @State private var round: Int

    init(exercise: StrengthExerciseLog, onSave: @escaping (Int, Int) -> Void) {
        self.exercise = exercise
        self.onSave = onSave
        _station = State(initialValue: min(max(exercise.groupStationRestSeconds ?? 0, 0), 600))
        _round = State(initialValue: min(max(exercise.groupRoundRestSeconds ?? exercise.restSecondsOverride ?? exercise.sets.first?.restSeconds ?? 90, 0), 600))
    }

    var body: some View {
        NavigationStack {
            Form {
                Stepper(ATHLTHLocalization.choose(english: "Between stations: \(station) sec", norwegian: "Mellom øvelser: \(station) sek"), value: $station, in: 0...600)
                Stepper(ATHLTHLocalization.choose(english: "Between rounds: \(round) sec", norwegian: "Mellom runder: \(round) sek"), value: $round, in: 0...600)
            }
            .navigationTitle(exercise.groupStyle?.title ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) { onSave(station, round) }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct StrengthBarMassEditTarget: Identifiable {
    let exerciseID: UUID
    let kilograms: Double
    var id: UUID { exerciseID }
}

private struct StrengthBarMassEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var kilograms: Double
    @State private var remember = false
    let onSave: (Double, Bool) -> Void

    init(
        initialKilograms: Double,
        onSave: @escaping (Double, Bool) -> Void
    ) {
        _kilograms = State(initialValue: initialKilograms)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 9) {
                        StrengthClearableNumericField(
                            value: $kilograms, allowsDecimal: true
                        )
                        Text("kg")
                    }
                    Toggle(
                        ATHLTHLocalization.choose(
                            english: "Remember for this exercise",
                            norwegian: "Husk som standard for denne øvelsen"
                        ),
                        isOn: $remember
                    )
                    Text(ATHLTHLocalization.choose(
                        english: "The value is already part of total weight. No additional kilograms are added to volume.",
                        norwegian: "Vekten er inkludert i totalvekten. Den legges ikke til på nytt i treningsvolumet."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Bar weight", norwegian: "Stangvekt"
            ))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Save", norwegian: "Lagre"
                    )) {
                        onSave(min(max(kilograms, 0), 40), remember)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) { dismiss() }
                }
            }
        }
    }
}

private struct StrengthSetTargetWeightEdit: Identifiable {
    let id = UUID()
    let exerciseID: UUID
    let setID: UUID
    let setNumber: Int
    let plannedKilograms: Double?
    let recordedKilograms: Double?
}

private struct StrengthSetTargetWeightEditor: View {
    @Environment(\.dismiss) private var dismiss
    let target: StrengthSetTargetWeightEdit
    let onSave: (Double?) -> Void
    @State private var kilograms: Double

    init(target: StrengthSetTargetWeightEdit, onSave: @escaping (Double?) -> Void) {
        self.target = target
        self.onSave = onSave
        _kilograms = State(initialValue: target.plannedKilograms ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(ATHLTHLocalization.choose(
                    english: "Set \(target.setNumber) · target weight",
                    norwegian: "Sett \(target.setNumber) · målvekt"
                ))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Close", norwegian: "Lukk"
                ))
            }
            HStack(spacing: 7) {
                StrengthClearableNumericField(
                    value: $kilograms, allowsDecimal: true
                )
                Text("kg")
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(12)
            .background(
                ATHLTHPlanDesign.warmSurface,
                in: RoundedRectangle(cornerRadius: 14)
            )
            if let recorded = target.recordedKilograms {
                Text(ATHLTHLocalization.choose(
                    english: "Actually recorded: \(String(format: "%.1f", recorded)) kg · unchanged",
                    norwegian: "Registrert vekt: \(String(format: "%.1f", recorded)) kg · endres ikke"
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Button {
                onSave(kilograms > 0 ? kilograms : nil)
                dismiss()
            } label: {
                Text(ATHLTHLocalization.choose(
                    english: "Save target weight", norwegian: "Lagre målvekt"
                ))
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    ATHLTHTheme.accentDeep,
                    in: RoundedRectangle(cornerRadius: 15)
                )
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
    }
}

private struct StrengthClearableNumericField: View {
    let value: Binding<Double>
    let allowsDecimal: Bool
    var size: CGFloat = 28
    var alignment: TextAlignment = .leading

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(allowsDecimal ? .decimalPad : .numberPad)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit()
            .multilineTextAlignment(alignment)
            .focused($isFocused)
            .onAppear {
                text = formatted(value.wrappedValue)
            }
            .onChange(of: text) { _, newText in
                // Keep the field empty while the athlete replaces the value.
                // A formatter-backed numeric TextField restores the old
                // digit on every keystroke and prevents clearing "235".
                let entry = newText.trimmingCharacters(in: .whitespacesAndNewlines)
                if entry.isEmpty {
                    value.wrappedValue = 0
                    return
                }

                let normalized = entry.replacingOccurrences(of: ",", with: ".")
                guard let parsed = Double(normalized),
                      parsed.isFinite,
                      parsed >= 0 else {
                    return
                }
                value.wrappedValue = allowsDecimal
                    ? min(parsed, 999.5)
                    : min(parsed.rounded(.towardZero), 999)
            }
            .onChange(of: value.wrappedValue) { oldValue, newValue in
                // Sync +/- buttons and changes to the current set, but do
                // not overwrite partial edits such as an empty field or "5,".
                if !isFocused || parsedValue(text) == oldValue {
                    text = formatted(newValue)
                }
            }
            .onChange(of: isFocused) { _, editing in
                if !editing {
                    text = formatted(value.wrappedValue)
                }
            }
    }

    private func parsedValue(_ input: String) -> Double? {
        Double(input.replacingOccurrences(of: ",", with: "."))
    }

    private func formatted(_ number: Double) -> String {
        if !allowsDecimal || number.rounded() == number {
            return String(Int(number))
        }
        return String(format: "%.1f", number)
    }
}

private extension TimeInterval {
    var clockDuration: String {
        let totalSeconds = max(Int(self.rounded(.down)), 0)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }
}
