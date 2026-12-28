import Foundation
import SwiftUI
import UIKit

@MainActor
enum ATHLTHWorkoutFinishNavigation {
    static let returnHome = Notification.Name("athlth.workout.returnHome")

    static func requestHome(ownerID: UUID) {
        NotificationCenter.default.post(name: returnHome, object: ownerID)
    }
}

/// Actual values confirmed on the live screen, never fabricated from a plan.
struct StructuredWorkoutStepResult: Codable, Hashable {
    var stepID: String
    var title: String
    var groupKind: WorkoutBlockGroupKind?
    var round: Int?
    var repetitions: Int?
    var weightKilograms: Double?
    var elapsedSeconds: TimeInterval
    var completed: Bool
}

/// Shared deterministic recipe for the structured iPhone player.
/// AMRAP is time-limited, not a fixed 20-round interval. Expanding just
/// one round at a time avoids a bogus "completed" result from unused steps.
enum ATHLTHStructuredAMRAPProgression {
    static func initialSteps(from source: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        var oneRound = source
        for index in oneRound.indices where oneRound[index].groupKind == .amrap {
            oneRound[index].groupRounds = 1
        }
        return oneRound.expandedForExecution()
    }

    static func appendingNextRound(
        to steps: [WorkoutTemplateBlock],
        after index: Int,
        startedAt: Date?,
        now: Date
    ) -> [WorkoutTemplateBlock]? {
        guard steps.indices.contains(index),
              let id = steps[index].executionGroupID,
              steps[index].executionGroupKind == .amrap,
              let startedAt,
              let limit = steps[index].executionGroupClockSeconds,
              limit.isFinite, limit > 0,
              now.timeIntervalSince(startedAt) < limit,
              index + 1 == steps.count ||
                 steps[index + 1].executionGroupID != id
        else { return nil }
        let recipe = steps.filter {
            $0.executionGroupID == id && $0.executionRound == 1
        }
        guard !recipe.isEmpty, recipe.count <= 20 else { return nil }
        let nextRound = (steps[index].executionRound ?? 1) + 1
        let copies = recipe.map { origin -> WorkoutTemplateBlock in
            var next = origin
            next.editorDragID = UUID()
            next.executionRound = nextRound
            next.executionTotalRounds = nil
            next.title = origin.title + " · \(nextRound)"
            return next
        }
        var updated = steps
        updated.insert(contentsOf: copies, at: index + 1)
        return updated.enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered(
                $0.element, sequence: $0.offset + 1
            )
        }
    }
}

/// The recording cursor is account-scoped and survives app termination.
/// This is not a saved workout completion and is removed on finish/discard.
struct ATHLTHStructuredWorkoutCheckpoint: Codable {
    var workoutID: UUID
    /// Original linked training-plan identity. Optional for decoding
    /// legacy, unlinked checkpoints without a destructive migration.
    var sourcePlanID: UUID? = nil
    /// The original display title allows read-only recovery after app launch
    /// without inventing a new workout, plan or exercise template.
    var sourceTitle: String? = nil
    /// Stable completion receipt even if history commits before a crash
    /// prevents checkpoint cleanup. Optional for old checkpoints.
    var completionID: UUID? = nil
    var savedAt: Date
    var startedAt: Date
    var stepEnteredAt: Date
    var currentIndex: Int
    var completedIDs: Set<String>
    var results: [String: StructuredWorkoutStepResult]
    var modeStarts: [UUID: Date]
    var executionBlocks: [WorkoutTemplateBlock]
    var emomWaiting: Bool
    var timedOutGroups: Set<UUID>
    var enteredReps: Int
    var enteredWeight: String
    var pausedAt: Date? = nil
    var completedPauseSeconds: TimeInterval? = nil
}

/// A restore may enter from the calendar, the library, or the original
/// plan. An explicit, conflicting plan ID is never allowed to reassign an
/// active recording. A missing route ID inherits only the original checkpoint
/// identity; legacy checkpoints remain readable.
enum ATHLTHStructuredPlanRecoveryPolicy {
    static func allowsRestore(
        savedPlanID: UUID?,
        requestedPlanID: UUID?
    ) -> Bool {
        savedPlanID == nil || requestedPlanID == nil ||
            savedPlanID == requestedPlanID
    }

    static func effectivePlanID(
        savedPlanID: UUID?,
        requestedPlanID: UUID?
    ) -> UUID? {
        guard allowsRestore(
            savedPlanID: savedPlanID, requestedPlanID: requestedPlanID
        ) else { return nil }
        return savedPlanID ?? requestedPlanID
    }
}

struct StructuredWorkoutCompletion: Identifiable, Codable, Hashable {
    let id: UUID
    let workoutTemplateID: UUID?
    let sourceWorkoutID: UUID
    let title: String
    let category: String?
    let startedAt: Date
    let endedAt: Date
    let completedBlockCount: Int
    let totalBlockCount: Int
    // Optional for compatibility with previously saved workout history.
    var sourcePlanID: UUID? = nil
    /// Optional so older histories continue decoding.
    var actualStepResults: [StructuredWorkoutStepResult]? = nil
    var timedOutModes: [String]? = nil
    var activeDurationSeconds: TimeInterval? = nil
    /// Explicit capture metadata; old receipts remain readable.
    var isWellnessSession: Bool? = nil

    var duration: TimeInterval {
        if let activeDurationSeconds, activeDurationSeconds.isFinite,
           activeDurationSeconds >= 0 { return activeDurationSeconds }
        return max(endedAt.timeIntervalSince(startedAt), 0)
    }
}

enum StructuredWorkoutCompletionStore {
    private static let storageName =
        "structuredWorkoutHistory"

    // The actual stored payload is the revision, not a wall-clock TTL.
    // Account changes, writes and deletes invalidate the consumer's memo.
    static func storageRevision(userID: UUID) -> Data? {
        UserDefaults.standard.data(forKey: AccountLocalStorage.key(storageName, userID: userID))
    }

    static func load(
        userID: UUID
    ) -> [StructuredWorkoutCompletion] {
        AccountLocalStorage.read(
            [StructuredWorkoutCompletion].self,
            name: storageName,
            userID: userID
        ) ?? []
    }

    @discardableResult
    static func save(
        _ completion: StructuredWorkoutCompletion,
        userID: UUID,
        defaults: UserDefaults = .standard
    ) -> Bool {
        let key = AccountLocalStorage.key(storageName, userID: userID)
        var history: [StructuredWorkoutCompletion] = []
        if defaults.object(forKey: key) != nil {
            guard let existing = AccountLocalStorage.read(
                [StructuredWorkoutCompletion].self, name: storageName,
                userID: userID, defaults: defaults
            ) else { return false }
            history = existing
        }
        // A planned session is a single completion target. Reopening its
        // recording screen must not generate a second history entry.
        // Unlinked library workouts remain repeatable.
        if let planID = completion.sourcePlanID,
           history.contains(where: {
               $0.sourcePlanID == planID &&
               $0.sourceWorkoutID == completion.sourceWorkoutID &&
               $0.totalBlockCount > 0 &&
               $0.completedBlockCount == $0.totalBlockCount
           }) {
            return true
        }
        // Crash recovery can generate a different completion receipt for
        // the SAME persisted recording. Use its immutable source ID AND
        // original start as the idempotency key, not just the receipt UUID.
        // A later, newly started unlinked library session has a new start
        // and remains repeatable even with the same template workout ID.
        if history.contains(where: {
            $0.sourceWorkoutID == completion.sourceWorkoutID &&
                $0.startedAt == completion.startedAt
        }) {
            return true
        }
        history.removeAll {
            $0.id == completion.id
        }
        history.insert(completion, at: 0)

        if history.count > 200 {
            history = Array(history.prefix(200))
        }

        do {
            try AccountLocalStorage.writeChecked(
                history, name: storageName, userID: userID,
                defaults: defaults
            )
            guard AccountLocalStorage.read(
                [StructuredWorkoutCompletion].self,
                name: storageName, userID: userID, defaults: defaults
            )?.contains(where: { $0.id == completion.id }) == true
            else { return false }
            ATHLTHTrainingDataChangeSignal.post(userID: userID)
            return true
        } catch {
            return false
        }
    }
}

/// Evening presentation is available only for dedicated timed wellness
/// sessions, never ordinary workouts that happen to contain a cooldown.
enum ATHLTHRecoveryEveningModePolicy {
    static func isAvailable(for workout: PlannedSession, blocks: [WorkoutTemplateBlock]) -> Bool {
        guard !workout.isExplicitRestDay,
              workout.kind == .recovery || workout.kind == .mobility,
              !blocks.isEmpty,
              blocks.contains(where: { $0.wellnessKind != nil }) else { return false }
        return blocks.allSatisfy {
            $0.wellnessKind != nil || $0.kind == .rest
        }
    }
}

struct StructuredWorkoutSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore

    let workout: PlannedSession
    var linkedPlanID: UUID? = nil

    @StateObject private var socialCompanion = SocialWorkoutCompanionStore()
    @State private var startedAt = Date()
    @State private var completionID = UUID()
    // Never replace an already recorded plan ID on app restoration.
    @State private var activeSourcePlanID: UUID?
    @State private var currentIndex = 0
    @State private var completedBlockIDs = Set<String>()
    @State private var showingFinishConfirmation = false
    @State private var showingDiscardConfirmation = false
    @State private var hasStarted = false
    @State private var savedCompletion = false
    @State private var results: [String: StructuredWorkoutStepResult] = [:]
    @State private var modeStarts: [UUID: Date] = [:]
    @State private var stepEnteredAt = Date()
    /// Set by the switch on a pause card; replaces the saved choices.
    @State private var pauseAutoChoice: Bool?
    @State private var workAutoChoice: Bool?
    @State private var pausedAt: Date?
    @State private var completedPauseSeconds: TimeInterval = 0
    @State private var emomWaitingForMinute = false
    @State private var amrapTimedOutGroups: Set<UUID> = []
    @State private var enteredReps = 0
    @State private var enteredWeight = ""
    @State private var showAllSteps = false
    @State private var activeExecutionBlocks: [WorkoutTemplateBlock] = []
    @State private var restoringCheckpoint = false
    @State private var persistenceErrorMessage: String?
    @State private var gymMode = false
    @State private var gymControlsLocked = false
    @State private var eveningMode = false
    @State private var recoveryVoice = false
    @State private var recoveryHaptics = false
    @State private var sideCueDeliveredForStep: String?
    @State private var recoverySpeaker: StrengthAudioCoachSpeaker?
    @Environment(\.accessibilityReduceMotion) private var gymReduceMotion

    private var checkpointName: String {
        "structuredWorkoutInProgress.v1.\(workout.id.uuidString)"
    }

    /// Quick, planned and catalog sessions all enter the exact same
    /// canonical execution recipe. The checkpoint remains the only mutable
    /// live cursor, so a resumed workout cannot re-import duplicate stages.
    private var executionRecipe: ATHLTHUniversalWorkoutExecutionRecipe {
        ATHLTHUniversalWorkoutExecutionRecipe(workout: workout)
    }

    private var blocks: [WorkoutTemplateBlock] {
        activeExecutionBlocks.isEmpty
            ? ATHLTHStructuredAMRAPProgression.initialSteps(
                from: executionRecipe.blocks
            )
            : activeExecutionBlocks
    }

    private var currentBlock: WorkoutTemplateBlock? {
        let currentBlocks = blocks
        guard currentBlocks.indices.contains(currentIndex) else {
            return nil
        }
        return currentBlocks[currentIndex]
    }

    /// All workout modes share the same work/recovery lifecycle. A rest
    /// stage is recovery even inside a strength or run/walk prescription.
    private var currentStagePhase: ATHLTHWorkoutSessionPhase {
        guard let currentBlock else { return .work }
        return (currentBlock.kind == .rest || currentBlock.isActiveRecovery)
            ? .recovery : .work
    }

    /// The active screen follows the current block. Changing it does not
    /// end, restart or create another workout recording.
    private var currentLiveRoute: ATHLTHLiveWorkoutRoute? {
        ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: workout.id,
            blocks: blocks,
            index: currentIndex
        )
    }

    private var canUseEveningMode: Bool {
        ATHLTHRecoveryEveningModePolicy.isAvailable(for: workout, blocks: blocks)
    }

    private var eveningActive: Bool { eveningMode && canUseEveningMode && !savedCompletion && !gymMode }

    // Local presentation colors only; do not alter the selected ATHLTH
    // theme, system brightness, Night Shift or other workout screens.
    private var eveningCanvas: Color { Color(red: 0.055, green: 0.049, blue: 0.044) }
    private var eveningSurface: Color { Color(red: 0.105, green: 0.091, blue: 0.073) }
    private var eveningInk: Color { Color(red: 0.86, green: 0.80, blue: 0.69) }
    private var eveningMuted: Color { Color(red: 0.66, green: 0.60, blue: 0.51) }
    private var eveningAccent: Color { Color(red: 0.75, green: 0.62, blue: 0.43) }

    var body: some View {
        NavigationStack {
            checkpointObservers
        }
    }

    @ViewBuilder
    private var sessionTopControls: some View {
                    if !savedCompletion {
                        HStack(spacing: 9) {
                            ATHLTHLiveWorkoutControlButton(kind: .minimize) {
                                persistCheckpoint()
                                dismiss()
                            }
                            Spacer(minLength: 5)
                            if canUseEveningMode && !gymMode {
                                Button {
                                    eveningMode = true
                                } label: {
                                    Image(systemName: "moon.stars")
                                        .font(.title3.weight(.medium))
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .accessibilityLabel(ATHLTHLocalization.choose(english: "Evening mode", norwegian: "Kveldsmodus"))
                                .accessibilityIdentifier("athlth-recovery-evening-mode")
                            }
                            if ATHLTHDeviceRole.isIPad {
                                Button {
                                    withAnimation(gymReduceMotion ? nil : .easeInOut(duration: 0.28)) {
                                        gymMode.toggle()
                                    }
                                } label: {
                                    Label(gymMode ? ATHLTHLocalization.choose(
                                        english: "Standard view", norwegian: "Vanlig visning") : "Gym Mode",
                                        systemImage: gymMode ? "rectangle.split.2x1" : "display")
                                        .frame(minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(ATHLTHTheme.accentDeep)
                                .accessibilityIdentifier("athlth-local-gym-toggle")
                            }
                            Button {
                                toggleStructuredPause()
                            } label: {
                                Label(
                                    pausedAt == nil ? "Pause" : ATHLTHLocalization.choose(english: "Resume", norwegian: "Fortsett"),
                                    systemImage: pausedAt == nil ? "pause.fill" : "play.fill"
                                ).font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(ATHLTHTheme.accentDeep)
                            .accessibilityIdentifier("structuredWorkoutPauseToggle")
                            ATHLTHLiveWorkoutControlButton(kind: .add) {
                                showAllSteps.toggle()
                            }
                        }
                    }
    }

    @ViewBuilder
    private var standardSessionContent: some View {
        sessionTopControls
                    if gymMode && !savedCompletion {
                        localGymDisplay
                    } else {
                        sessionHeader
                    }
                    if !savedCompletion { TrainTogetherStatusStrip() }
                    if ATHLTHThreeMinuteAllOut.isRunningTest(
                        title: workout.title, blocks: workout.resolvedWorkoutBlocks
                    ) {
                        ATHLTHThreeMinuteAllOutProtocol()
                    }

                    if let currentBlock {
                        if !gymMode || savedCompletion {
                            if currentBlock.executionGroupKind != nil {
                                liveModeCard(currentBlock)
                            }
                            currentBlockCard(currentBlock)
                        }
                        if currentBlock.kind == .exercise && !savedCompletion && !gymMode {
                            actualSetInputs(currentBlock)
                        }
                    }

                    if canUseEveningMode && !gymMode && !savedCompletion {
                        recoveryGuidanceControls(isEvening: false)
                    }
                    if !gymMode || showAllSteps || savedCompletion { blockTimeline }

                    if savedCompletion {
                        completionConfirmation
                    }
    }

    private var sessionScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if eveningActive {
                    eveningContent
                } else {
                    standardSessionContent
                }
            }
                .disabled(gymControlsLocked && !savedCompletion)
                .padding(18)
                .padding(.bottom, 110)
                .frame(maxWidth: gymMode && !savedCompletion ? 1320 : 720)
                .frame(maxWidth: .infinity)
            }
            .background {
                if eveningActive {
                    eveningCanvas.ignoresSafeArea()
                } else if gymMode && !savedCompletion {
                    ATHLTHGymModeDisplay.canvas.ignoresSafeArea()
                } else {
                    ATHLTHPremiumCanvas(accent: Color.orange.opacity(0.14))
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if gymMode && !savedCompletion && ATHLTHDeviceRole.isIPad {
                    HStack {
                        Spacer()
                        ATHLTHGymControlLockButton(locked: $gymControlsLocked)
                    }
                    .padding(.horizontal, 18)
                    .background(ATHLTHGymModeDisplay.canvas)
                    .environment(\.colorScheme, .dark)
                }
            }
    }

    private var sessionPresentation: some View {
        sessionScroll
            .interactiveDismissDisabled(gymControlsLocked && !savedCompletion)
            .onChange(of: gymMode) { _, enabled in
                if !enabled { gymControlsLocked = false }
                updateScreenAwakeState()
            }
            .navigationTitle(workout.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(eveningActive ? eveningCanvas : Color.clear, for: .navigationBar)
            .toolbarBackground(eveningActive ? .visible : .automatic, for: .navigationBar)
            .toolbarColorScheme(eveningActive ? .dark : nil, for: .navigationBar)
            .toolbar {
                ToolbarItem(
                    placement: .cancellationAction
                ) {
                    Button(ATHLTHLocalization.choose(
                        english: "Close", norwegian: "Lukk"
                    )) {
                        if savedCompletion {
                            dismiss()
                        } else {
                            showingDiscardConfirmation = true
                        }
                    }
                    .disabled(gymControlsLocked && !savedCompletion)
                    .tint(eveningActive ? eveningInk : ATHLTHTheme.accentDeep)
                }
            }
            .confirmationDialog(
                ATHLTHLocalization.choose(
                    english: "Leave without saving?",
                    norwegian: "Forlate økten uten å lagre?"
                ),
                isPresented: $showingDiscardConfirmation,
                titleVisibility: .visible
            ) {
                Button(ATHLTHLocalization.choose(
                    english: "Discard workout", norwegian: "Forkast økten"
                ), role: .destructive) {
                    discardUnfinishedSession()
                }
                Button(ATHLTHLocalization.choose(
                    english: "Continue workout", norwegian: "Fortsett økten"
                ), role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "Workout progress will not be saved.",
                    norwegian: "Fremdriften i økten blir ikke lagret."
                ))
            }
            .safeAreaInset(edge: .bottom) {
                if eveningActive {
                    eveningControls
                } else {
                    bottomControls.disabled(gymControlsLocked && !savedCompletion)
                }
            }
            .alert(
                ATHLTHLocalization.choose(
                    english: "Workout was not saved",
                    norwegian: "Økten ble ikke lagret"
                ),
                isPresented: Binding(
                    get: { persistenceErrorMessage != nil },
                    set: { if !$0 { persistenceErrorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(persistenceErrorMessage ?? "")
            }
            .sheet(isPresented: $showingFinishConfirmation) {
                finishConfirmationContent
            }
    }

    private var sessionLifecycle: some View {
        sessionPresentation
            .onAppear { startOrRestoreSession() }
            .onDisappear {
                stopRecoverySpeech()
                ATHLTHWorkoutScreenAwake.set(
                    false,
                    reason:
                        "iphone-structured-workout"
                )
            }
            .onChange(
                of: scenePhase
            ) { _, phase in
                updateScreenAwakeState()
                if phase == .active {
                    checkTimedMode(at: Date())
                } else {
                    stopRecoverySpeech()
                }
                persistCheckpoint()
            }
            .onChange(
                of: savedCompletion
            ) { _, finished in
                if finished {
                    gymControlsLocked = false
                    eveningMode = false
                    recoveryVoice = false
                    recoveryHaptics = false
                    stopRecoverySpeech()
                }
                updateScreenAwakeState()
            }
            .onChange(of: currentIndex) { _, _ in
                guard !restoringCheckpoint else { return }
                setupCurrentStep()
                persistCheckpoint()
                if canUseEveningMode && !gymMode && scenePhase == .active &&
                    hasStarted && pausedAt == nil && recoveryHaptics {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                }
                speakRecoveryStep()
            }
            .onChange(of: gymMode) { _, active in
                if active { stopRecoverySpeech() }
            }
            .onChange(of: pausedAt) { _, pause in
                if pause != nil { stopRecoverySpeech() }
            }
            .onChange(of: showingFinishConfirmation) { _, reviewing in
                if reviewing { stopRecoverySpeech() }
            }
            .onChange(of: showingDiscardConfirmation) { _, reviewing in
                if reviewing { stopRecoverySpeech() }
            }
    }

    private var socialProgressSession: some View {
        sessionLifecycle
            .task(id: social.recordingWorkoutSessionID) {
                guard let sessionID = social.recordingWorkoutSessionID, let userID = social.currentUserID else { return }
                while !Task.isCancelled && !savedCompletion {
                    let work = blocks.filter { $0.kind != .rest && !$0.isActiveRecovery }
                    let current = currentBlock
                    let progress = SocialWorkoutProgress.counted(planned: work.map(\.id), completed: completedBlockIDs)
                    await socialCompanion.publishProgress(sessionID: sessionID, userID: userID,
                        displayName: session.profile.displayName, kind: workout.kind.rawValue,
                        title: current?.title, progress: progress, elapsed: activeElapsed(at: Date()),
                        progressItems: work.map { block in
                            SocialWorkoutProgressItem(id: block.id, title: block.title,
                                completed: completedBlockIDs.contains(block.id), current: block.id == current?.id)
                        })
                    do { try await Task.sleep(for: .seconds(3)) } catch { break }
                }
            }
    }

    private var checkpointObservers: some View {
        socialProgressSession
            .onChange(of: completedBlockIDs) { _, _ in
                persistCheckpoint()
            }
            .onChange(of: activeExecutionBlocks) { _, _ in
                persistCheckpoint()
            }
            .onChange(of: results) { _, _ in
                persistCheckpoint()
            }
            .onChange(of: modeStarts) { _, _ in
                persistCheckpoint()
            }
            .onChange(of: emomWaitingForMinute) { _, _ in
                persistCheckpoint()
            }
            .onChange(of: amrapTimedOutGroups) { _, _ in
                persistCheckpoint()
            }
            .onChange(of: enteredReps) { _, _ in
                persistCheckpoint()
            }
            .onChange(of: enteredWeight) { _, _ in
                persistCheckpoint()
            }
    }

    // Separate the finish sheet and admission lifecycle from the large SwiftUI
    // modifier chain so the compiler can type-check each independently.
    private var finishConfirmationContent: some View {
        let elapsedMinutes = max(0, Int(activeElapsed(at: Date()) / 60))
        let completedCount = completedBlockIDs.count
        let blockCount = blocks.count
        let metrics: [ATHLTHWorkoutFinishMetric] = [
            ATHLTHWorkoutFinishMetric(
                title: ATHLTHLocalization.choose(english: "Elapsed", norwegian: "Varighet"),
                value: "\(elapsedMinutes) min", symbol: "clock"
            ),
            ATHLTHWorkoutFinishMetric(
                title: ATHLTHLocalization.choose(english: "Completed blocks", norwegian: "Fullførte blokker"),
                value: "\(completedCount) / \(blockCount)", symbol: "checkmark.circle"
            )
        ]
        let progress: Double = blockCount == 0 ? 0 : Double(completedCount) / Double(blockCount)
        let warning: String? = completedBlockIDs.isEmpty
            ? ATHLTHLocalization.choose(
                english: amrapTimedOutGroups.isEmpty
                    ? "Complete at least one block before saving."
                    : "Time expired. You can save a zero-round effort.",
                norwegian: amrapTimedOutGroups.isEmpty
                    ? "Fullfør minst én blokk før du lagrer."
                    : "Tiden er ute. Du kan lagre en økt med null runder."
            )
            : nil
        return ATHLTHWorkoutFinishSheet(
            metrics: metrics,
            progress: progress,
            remainingWarning: warning,
            saveExplanation: ATHLTHLocalization.choose(
                english: "Your recorded steps and actual results will be retained.",
                norwegian: "Registrerte steg og faktiske resultater blir tatt vare på."
            ),
            saving: false,
            onFinish: {
                finishWorkout()
                if savedCompletion {
                    showingFinishConfirmation = false
                    dismiss()
                    ATHLTHWorkoutFinishNavigation.requestHome(ownerID: session.profile.userID)
                }
            },
            onContinue: { showingFinishConfirmation = false },
            canFinish: !savedCompletion &&
                (!completedBlockIDs.isEmpty || !amrapTimedOutGroups.isEmpty),
            elapsedSeconds: activeElapsed(at: Date()),
            onDiscard: { discardUnfinishedSession() }
        )
    }

    private func discardUnfinishedSession() {
        guard !savedCompletion else { return }
        guard removeCheckpoint() else {
            persistenceErrorMessage = ATHLTHLocalization.choose(
                english: "Could not discard the protected workout. Try again.",
                norwegian: "Kunne ikke forkaste den beskyttede økten. Prøv igjen."
            )
            return
        }
        showingFinishConfirmation = false
        ATHLTHCrossDeviceWorkoutStore.shared.endStructuredSession(workoutID: workout.id)
        spotify.finishWorkoutStepSongs(workoutID: workout.id)
        dismiss()
    }

    private func startOrRestoreSession() {
        guard !hasStarted else { return }
        guard !workout.resolvedWorkoutBlocks.exceedsExecutionLimit else {
            persistenceErrorMessage = [WorkoutTemplateBlock].executionLimitMessage
            return
        }
        guard executionRecipe.hasStructuredSteps else {
            persistenceErrorMessage = ATHLTHLocalization.choose(
                english: "This workout has no executable steps. Add a workout stage before starting.",
                norwegian: "Økten har ingen treningssteg. Legg til en deløkt før du starter."
            )
            return
        }
        let hadOriginalAdmission =
            ATHLTHStructuredCaptureAdmission.activeWorkoutID ==
                workout.id
        if hadOriginalAdmission &&
           ATHLTHStructuredCaptureAdmission.activeCheckpoint(
               for: session.profile.userID
           ) == nil {
            persistenceErrorMessage = ATHLTHLocalization.choose(
                english: "The previous workout checkpoint is unavailable or damaged. It has not been replaced.",
                norwegian: "Forrige øktsjekkpunkt kan ikke leses eller er skadet. Det er ikke overskrevet."
            )
            return
        }
        do {
            try ATHLTHStructuredCaptureAdmission.admit(
                workoutID: workout.id,
                userID: session.profile.userID
            )
        } catch {
            persistenceErrorMessage = error.localizedDescription
            return
        }
        let restored = restoreCheckpoint()
        if !restored {
            guard ATHLTHStructuredRecoveryWritePolicy
                .canCreateFreshCheckpoint(
                    alreadyAdmitted: hadOriginalAdmission,
                    restored: false
                ) else {
                persistenceErrorMessage = ATHLTHLocalization.choose(
                    english: "Workout recovery failed. The original checkpoint is preserved.",
                    norwegian: "Kunne ikke gjenopprette økten. Det opprinnelige sjekkpunktet er bevart."
                )
                return
            }
            activeExecutionBlocks = ATHLTHStructuredAMRAPProgression.initialSteps(
                from: executionRecipe.blocks
            )
            startedAt = Date()
            activeSourcePlanID = linkedPlanID
            hasStarted = true
            spotify.prepareWorkoutStepSongs(workoutID: workout.id)
            setupCurrentStep()
            guard persistCheckpoint() else {
                hasStarted = false
                ATHLTHStructuredCaptureAdmission.release(
                    workoutID: workout.id, userID: session.profile.userID
                )
                return
            }
            // Preserve the real start and the original planned ID.
            _ = session.recordPlannedWorkoutStarted(
                workoutID: workout.id,
                startedAt: startedAt,
                startedOnWatch: false
            )
            // Invitations only confirm once the protected checkpoint exists.
            Task { _ = await social.confirmCurrentJoinedWorkoutStarted() }
        }
        // Restoring a checkpoint is not a new step transition; do
        // not replay yesterday's or the current step's Spotify cue.
        if restored {
            spotify.prepareWorkoutStepSongs(workoutID: workout.id)
        }
        publishStructuredSpectatorStatus()
        updateScreenAwakeState()
    }

    private var eveningContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                Label(ATHLTHLocalization.choose(english: "Evening mode", norwegian: "Kveldsmodus"),
                      systemImage: "moon.stars.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(eveningAccent)
                Spacer(minLength: 4)
                Button {
                    eveningMode = false
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Normal view", norwegian: "Vanlig visning"),
                          systemImage: "sun.max")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(eveningInk)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-recovery-evening-exit")
            }

            if let block = currentBlock {
                VStack(alignment: .center, spacing: 18) {
                    Image(systemName: block.wellnessKind?.symbol ?? "moon")
                        .font(.system(size: 27, weight: .light))
                        .foregroundStyle(eveningAccent)
                        .accessibilityHidden(true)
                    Text(block.title)
                        .font(.title2.weight(.medium))
                        .foregroundStyle(eveningInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let effective = ATHLTHStructuredWorkoutClock.at(context.date, pause: pausedAt) ?? context.date
                        let elapsed = hasStarted ? max(0, effective.timeIntervalSince(stepEnteredAt)) : 0
                        let duration = block.durationSeconds ?? 0
                        let remaining = duration > 0 ? max(0, duration - elapsed) : elapsed
                        VStack(spacing: 12) {
                            ZStack {
                                Circle().stroke(eveningAccent.opacity(0.20), lineWidth: 5)
                                if duration > 0 {
                                    Circle()
                                        .trim(from: 0, to: min(1, remaining / duration))
                                        .stroke(eveningAccent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                }
                                VStack(spacing: 7) {
                                    Text(Self.clockText(remaining))
                                        .font(.system(size: 42, weight: .light, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(eveningInk)
                                    Text(pausedAt != nil
                                         ? ATHLTHLocalization.choose(english: "Paused", norwegian: "Pauset")
                                         : wellnessCue(for: block, elapsed: elapsed, duration: duration))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(eveningMuted)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(15)
                            }
                            .frame(width: 180, height: 180)
                            .accessibilityElement(children: .combine)
                            Text("\(currentIndex + 1) / \(blocks.count)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(eveningMuted)
                        }
                        .onChange(of: context.date) { _, date in
                            // The same live step clock and recording journal
                            // continue to drive progress in either presentation.
                            checkTimedMode(at: date)
                        }
                    }
                    if let notes = block.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.subheadline)
                            .foregroundStyle(eveningInk)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(eveningSurface, in: RoundedRectangle(cornerRadius: 26))
            }

            if blocks.indices.contains(currentIndex + 1) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.right")
                    Text(ATHLTHLocalization.choose(english: "Next", norwegian: "Neste") + ": " + blocks[currentIndex + 1].title)
                }
                .font(.caption)
                .foregroundStyle(eveningMuted)
            }
            recoveryGuidanceControls(isEvening: true)
        }
        .padding(.top, 10)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .environment(\.colorScheme, .dark)
    }

    private var eveningControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    toggleStructuredPause()
                } label: {
                    Label(pausedAt == nil
                          ? ATHLTHLocalization.choose(english: "Pause", norwegian: "Pause")
                          : ATHLTHLocalization.choose(english: "Resume", norwegian: "Fortsett"),
                          systemImage: pausedAt == nil ? "pause.fill" : "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(eveningInk)
                        .background(eveningSurface, in: RoundedRectangle(cornerRadius: 15))
                }
                .buttonStyle(.plain)
                .disabled(!hasStarted)
                Button {
                    completeCurrentAndAdvance()
                } label: {
                    Label(currentIndex >= blocks.count - 1
                          ? ATHLTHLocalization.choose(english: "Finish step", norwegian: "Fullfør")
                          : ATHLTHLocalization.choose(english: "Next step", norwegian: "Neste øvelse"),
                          systemImage: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(eveningCanvas)
                        .background(eveningAccent, in: RoundedRectangle(cornerRadius: 15))
                }
                .buttonStyle(.plain)
                .disabled(!hasStarted || pausedAt != nil || currentBlock == nil)
                .opacity(!hasStarted || pausedAt != nil ? 0.45 : 1)
            }
            Button {
                showingFinishConfirmation = true
            } label: {
                Text(ATHLTHLocalization.choose(english: "Review workout", norwegian: "Til sammendrag"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(eveningMuted)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(eveningCanvas)
    }

    private func recoveryGuidanceControls(isEvening: Bool) -> some View {
        let ink = isEvening ? eveningInk : ATHLTHPlanDesign.ink
        let accent = isEvening ? eveningAccent : ATHLTHPlanDesign.accentInk
        return VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { recoveryVoice }, set: { enabled in
                recoveryVoice = enabled
                if enabled { speakRecoveryStep() } else { stopRecoverySpeech() }
            })) {
                Label(ATHLTHLocalization.choose(english: "Voice guidance", norwegian: "Lydveiledning"),
                      systemImage: "speaker.wave.2")
                    .font(.subheadline)
                    .foregroundStyle(ink)
            }
            .accessibilityIdentifier(isEvening ? "athlth-recovery-evening-voice" : "athlth-recovery-voice")
            Toggle(isOn: $recoveryHaptics) {
                Label(ATHLTHLocalization.choose(english: "Gentle vibration", norwegian: "Lett vibrasjon"),
                      systemImage: "iphone.radiowaves.left.and.right")
                    .font(.subheadline)
                    .foregroundStyle(ink)
            }
            .accessibilityIdentifier("athlth-recovery-haptics")
        }
        .tint(accent)
        .padding(14)
        .background(isEvening ? eveningSurface : ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    @MainActor
    private func stopRecoverySpeech() {
        recoverySpeaker?.stop()
    }

    @MainActor
    private func speakRecoveryStep() {
        guard let block = currentBlock else { return }
        let message = [block.title, block.notes ?? ""].filter { !$0.isEmpty }.joined(separator: ". ")
        speakRecoveryMessage(english: message, norwegian: message)
    }

    @MainActor
    private func speakRecoveryMessage(english: String, norwegian: String) {
        guard canUseEveningMode, !gymMode, recoveryVoice, hasStarted, pausedAt == nil,
              scenePhase == .active, !showingFinishConfirmation, !savedCompletion,
              !showingDiscardConfirmation else { return }
        // Reuse the existing audio coach, with a short opt-in local cue and
        // no changes to the athlete's global coach configuration.
        stopRecoverySpeech()
        let speaker = StrengthAudioCoachSpeaker()
        recoverySpeaker = speaker
        var config = StrengthAudioCoachConfiguration()
        config.enabled = true
        config.language = ATHLTHLocalization.isNorwegian ? .norwegian : .english
        config.speechRate = eveningActive ? 0.39 : 0.46
        config.speechVolume = eveningActive ? 0.38 : 0.75
        config.duckOtherAudio = false
        speaker.speak(english: english, norwegian: norwegian, configuration: config,
                      rememberForReplay: false)
    }

    @MainActor
    private func checkRecoverySideCue(at date: Date) {
        guard canUseEveningMode, !gymMode, hasStarted, !savedCompletion,
              pausedAt == nil, scenePhase == .active, !showingFinishConfirmation,
              !showingDiscardConfirmation, let block = currentBlock,
              let duration = block.durationSeconds,
              ATHLTHWellnessSideCuePolicy.shouldNotify(
                  guideID: block.wellnessGuideID, duration: duration,
                  elapsed: date.timeIntervalSince(stepEnteredAt),
                  alreadyDelivered: sideCueDeliveredForStep == block.id
              ) else { return }
        sideCueDeliveredForStep = block.id
        if recoveryHaptics { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        speakRecoveryMessage(english: "Gently switch sides.", norwegian: "Bytt side rolig.")
    }

    private var localGymDisplay: some View {
        let guide = ATHLTHGymExerciseReference.make(
            blocks: blocks, index: currentIndex, waiting: emomWaitingForMinute)
        let guideBlock = ATHLTHGymExerciseReference.select(
            blocks: blocks, index: currentIndex, waiting: emomWaitingForMinute)
        return VStack(spacing: 14) {
            ATHLTHGymModeSplitView(guide: guide, localBlock: guideBlock) {
                VStack(spacing: 12) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        ATHLTHGymModeDisplay(snapshot: gymSnapshot(at: context.date), local: true)
                            .onChange(of: context.date) { _, date in
                                checkTimedMode(at: date)
                            }
                    }
                    if let block = currentBlock, block.kind == .exercise, !savedCompletion {
                        actualSetInputs(block)
                            .environment(\.colorScheme, .light)
                    }
                }
            }
            if spotify.isConnected {
                HStack(spacing: 16) {
                    Label(spotify.watchTrackTitle ?? "Spotify", systemImage: "music.note")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        if spotify.isPlaying { spotify.pause() } else { spotify.resume() }
                    } label: {
                        Image(systemName: spotify.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: 48, height: 48)
                    }
                    .accessibilityLabel(spotify.isPlaying ? "Pause Spotify" : ATHLTHLocalization.choose(english: "Play Spotify", norwegian: "Spill Spotify"))
                    Button { spotify.skipToNext() } label: {
                        Image(systemName: "forward.end.fill").frame(width: 48, height: 48)
                    }
                    .accessibilityLabel("Neste sang")
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHGymModeDisplay.gold)
                .padding(12)
            }
        }
        .accessibilityIdentifier("athlth-local-gym-mode")
    }

    private func gymSnapshot(at now: Date) -> ATHLTHCrossDeviceWorkoutSnapshot {
        // Reuse the same recipe snapshot for the entire display tick.
        let blocks = self.blocks
        let block = blocks.indices.contains(currentIndex) ? blocks[currentIndex] : nil
        let effective = ATHLTHStructuredWorkoutClock.at(now, pause: pausedAt) ?? now
        let remaining: TimeInterval? = block.flatMap { value in
            if let groupID = value.executionGroupID {
                let ordinal = blocks.prefix(currentIndex).filter {
                    $0.executionGroupID == groupID
                }.count
                if let groupTime = timeRemaining(for: value, at: now, ordinal: ordinal) {
                    return groupTime
                }
            }
            return value.durationSeconds.map {
                max(0, $0 - max(0, effective.timeIntervalSince(stepEnteredAt)))
            }
        }
        var snapshot = ATHLTHCrossDeviceWorkoutSnapshot(
            sessionID: workout.id, kind: block.map { ATHLTHWorkoutSportMode.forBlock($0).category } ?? workout.kind.rawValue,
            title: workout.title, startedAt: startedAt, elapsedSeconds: activeElapsed(at: now),
            distanceMeters: nil, currentStep: block?.title,
            nextStep: blocks.indices.contains(currentIndex + 1) ? blocks[currentIndex + 1].title : nil,
            completedSets: completedBlockIDs.count, totalSets: blocks.count,
            paused: pausedAt != nil, runningInRecovery: block?.kind == .rest || block?.isActiveRecovery == true || emomWaitingForMinute,
            runningStepRemainingSeconds: remaining, capturedAt: now,
            sourceDevice: "ipad", captureEvidence: "structuredManual",
            runningStepIndex: currentIndex, runningStepCount: blocks.count
        )
        snapshot.gymExerciseGuide = ATHLTHGymExerciseReference.make(
            blocks: blocks, index: currentIndex, waiting: emomWaitingForMinute)
        if let block, let kind = block.executionGroupKind, kind.usesGroupClock {
            snapshot.gymStageDuration = block.executionGroupClockSeconds ?? (kind == .emom ? 60 : 720)
        } else {
            snapshot.gymStageDuration = block?.durationSeconds
        }
        if block?.kind == .exercise {
            snapshot.strengthReps = block?.repetitions
            snapshot.strengthWeightKilograms = block?.targetWeightKilograms
        }
        return snapshot
    }

    private var sessionHeader: some View {
        ATHLTHCard {
            HStack(alignment: .top, spacing: 14) {
                Image(
                    systemName:
                        "figure.run.square.stack.fill"
                )
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 52, height: 52)
                .background(
                    Color.orange.opacity(0.10),
                    in: RoundedRectangle(
                        cornerRadius: 16,
                        style: .continuous
                    )
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        (
                            workout.workoutCategory ??
                            ATHLTHLocalization.choose(english: "Structured workout", norwegian: "Strukturert økt")
                        )
                        .uppercased()
                    )
                    .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
                    .tracking(1.6)
                    .foregroundStyle(.orange)

                    Text(workout.title)
                        .font(.title2.weight(.bold))

                    HStack(spacing: 8) {
                        Label(
                            "\(blocks.count) blocks",
                            systemImage: "list.number"
                        )

                        TimelineView(
                            .periodic(
                                from: startedAt,
                                by: 1
                            )
                        ) { context in
                            Label(
                                elapsedText(
                                    at: context.date
                                ),
                                systemImage: "timer"
                            )
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
        }
    }

    /// Focused premium mode strip: planned clock, current round/station,
    /// next action. The timer is computed from absolute dates, not tick counts,
    /// so the displayed clock remains accurate after background/resume.
    private func liveModeCard(_ block: WorkoutTemplateBlock) -> some View {
        let kind = block.executionGroupKind ?? .superset
        let index = blocks.prefix(currentIndex).filter {
            $0.executionGroupID == block.executionGroupID
        }.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(kind.title.uppercased(), systemImage: kind.symbol)
                    .font(.caption.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                Spacer()
                if let round = block.executionRound,
                   let total = block.executionTotalRounds, kind != .amrap {
                    Text(ATHLTHLocalization.choose(
                        english: "Round \(round)/\(total)",
                        norwegian: "Runde \(round)/\(total)"
                    ))
                    .font(.caption.weight(.semibold))
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let date = context.date
                let remaining = timeRemaining(for: block, at: date, ordinal: index)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if kind.usesGroupClock, let remaining {
                        Text(Self.clockText(remaining))
                            .font(.system(size: 43, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .contentTransition(.numericText())
                    } else {
                        Text("\(index + 1)")
                            .font(.system(size: 37, weight: .bold, design: .rounded))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                        Text("/")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("\(block.executionStationCount ?? 1)")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(kind == .emom
                             ? ATHLTHLocalization.choose(english: "Next minute", norwegian: "Neste minutt")
                             : kind == .amrap
                             ? ATHLTHLocalization.choose(english: "Time remaining", norwegian: "Tid igjen")
                             : ATHLTHLocalization.choose(english: "Current stage", norwegian: "Aktivt trinn"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(kind == .emom && emomWaitingForMinute
                            ? ATHLTHLocalization.choose(english: "Rest until next tick", norwegian: "Pause frem til neste minutt")
                            : block.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .multilineTextAlignment(.trailing)
                    }
                }
                .onChange(of: date) { _, next in
                    checkTimedMode(at: next)
                }
            }
            if kind == .dropSet {
                Text(ATHLTHLocalization.choose(
                    english: "Record each weight reduction separately. No rest between drops.",
                    norwegian: "Registrer hver vektreduksjon separat. Ingen pause mellom trinnene."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if kind == .amrap {
                Text(ATHLTHLocalization.choose(
                    english: "Complete as many rounds as possible before time runs out.",
                    norwegian: "Fullfør så mange runder du rekker før tiden går ut."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if kind == .emom {
                Text(ATHLTHLocalization.choose(
                    english: "Finish the task and rest until the next minute. Unfinished slots are skipped, never counted as completed.",
                    norwegian: "Fullfør oppgaven og hvil til neste minutt. Ikke fullførte minutter telles aldri som utført."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let next = blocks.dropFirst(currentIndex + 1).first,
               next.executionGroupID == block.executionGroupID {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.right")
                    Text(ATHLTHLocalization.choose(english: "Up next:", norwegian: "Neste:") +
                         " " + next.title)
                        .lineLimit(2)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHTheme.accentDeep)
            }
        }
        .padding(17)
        .background(
            Color.white.opacity(0.94),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(ATHLTHTheme.accent.opacity(0.20), lineWidth: 1)
        }
    }

    private func actualSetInputs(_ block: WorkoutTemplateBlock) -> some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                Label(ATHLTHLocalization.choose(
                    english: "Record actual result", norwegian: "Registrer faktisk resultat"
                ), systemImage: "checkmark.square")
                .font(.headline)
                if block.durationSeconds == nil {
                    HStack {
                        Text(ATHLTHLocalization.choose(
                            english: "Repetitions", norwegian: "Repetisjoner"
                        ))
                        Spacer()
                        Stepper(value: $enteredReps, in: 0...500) {
                            Text("\(enteredReps)")
                                .monospacedDigit()
                                .font(.title3.weight(.semibold))
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                } else if let target = block.durationSeconds {
                    Label(ATHLTHLocalization.choose(
                        english: "Planned: \(Int(target)) seconds",
                        norwegian: "Planlagt: \(Int(target)) sekunder"
                    ), systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: "Actual load (kg)", norwegian: "Faktisk belastning (kg)"
                    ))
                    Spacer()
                    TextField("kg", text: $enteredWeight)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 92)
                }
                if block.executionGroupKind == .dropSet {
                    Text(ATHLTHLocalization.choose(
                        english: "Use the weight actually lifted, not the previous stage's weight.",
                        norwegian: "Bruk vekten du faktisk løftet, ikke vekten fra forrige trinn."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private static func clockText(_ interval: TimeInterval) -> String {
        let seconds = max(Int(ceil(interval)), 0)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func timeRemaining(
        for block: WorkoutTemplateBlock, at date: Date, ordinal: Int
    ) -> TimeInterval? {
        guard let id = block.executionGroupID,
              let started = modeStarts[id],
              let kind = block.executionGroupKind else { return nil }
        let clockDate = ATHLTHStructuredWorkoutClock.at(date, pause: pausedAt) ?? date
        let elapsed = max(clockDate.timeIntervalSince(started), 0)
        switch kind {
        case .emom:
            return max(0, (Double(ordinal + 1) *
                (block.executionGroupClockSeconds ?? 60)) - elapsed)
        case .amrap:
            return max(0, (block.executionGroupClockSeconds ?? 720) - elapsed)
        case .superset, .circuit, .dropSet, .intervals:
            return nil
        }
    }

    private func isTimedPause(_ block: WorkoutTemplateBlock) -> Bool {
        block.isRestOrActiveRecovery && block.wellnessKind == nil &&
            block.executionGroupKind != .amrap && block.executionGroupKind != .emom &&
            (block.durationSeconds ?? 0) > 0
    }

    /// A run, walk or exercise that ends on time. Distance, route and set
    /// goals wait for the athlete, and AMRAP and EMOM keep their own clock.
    private func isTimedWork(_ block: WorkoutTemplateBlock) -> Bool {
        !block.isRestOrActiveRecovery && block.wellnessKind == nil &&
            (block.kind == .run || block.kind == .exercise) &&
            block.setCount == nil && block.routeID == nil &&
            block.executionGroupKind != .amrap && block.executionGroupKind != .emom &&
            (block.durationSeconds ?? 0) > 0
    }

    /// A pause is automatic only when chosen: on the switch, on the pause in
    /// the builder, or as the athlete's standing choice. Timed work is
    /// automatic unless the builder or the switch says manual, which is what
    /// the step's own setting shows.
    private func advancesByItself(_ block: WorkoutTemplateBlock) -> Bool {
        if isTimedWork(block) {
            return workAutoChoice ?? (block.manuallyAdvance != true)
        }
        return pauseAutoChoice
            ?? block.manuallyAdvance.map { !$0 }
            ?? StrengthAdvancedConfiguration.savedDefaults().restCues.autoContinue
            ?? false
    }

    private func setStepAdvance(_ enabled: Bool, for block: WorkoutTemplateBlock) {
        if isTimedWork(block) {
            workAutoChoice = enabled
            return
        }
        pauseAutoChoice = enabled
        var saved = StrengthAdvancedConfiguration.savedDefaults()
        saved.restCues.autoContinue = enabled
        saved.saveAsDefaults()
    }

    private func checkTimedMode(at date: Date) {
        checkRecoverySideCue(at: date)
        if hasStarted, !savedCompletion, pausedAt == nil,
           !showingFinishConfirmation, let block = currentBlock,
           isTimedPause(block) || isTimedWork(block),
           !completedBlockIDs.contains(block.id),
           let seconds = block.durationSeconds,
           date.timeIntervalSince(stepEnteredAt) >= seconds,
           advancesByItself(block) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            completeCurrentAndAdvance()
            return
        }
        // Timed wellness uses the existing step clock and completion journal.
        // Never advance while paused, while reviewing completion or before start.
        if hasStarted, !savedCompletion, pausedAt == nil,
           !showingFinishConfirmation, let block = currentBlock,
           block.wellnessKind != nil, block.executionGroupID == nil,
           block.manuallyAdvance != true, !completedBlockIDs.contains(block.id),
           let seconds = block.durationSeconds, seconds > 0,
           date.timeIntervalSince(stepEnteredAt) >= seconds {
            completeCurrentAndAdvance()
            return
        }
        guard !savedCompletion, pausedAt == nil, let block = currentBlock,
              let id = block.executionGroupID,
              let started = modeStarts[id],
              let kind = block.executionGroupKind else { return }
        let elapsed = max(date.timeIntervalSince(started), 0)
        if kind == .amrap {
            if elapsed >= (block.executionGroupClockSeconds ?? 720),
               amrapTimedOutGroups.insert(id).inserted {
                // A timed group may be followed by other workout sections.
                // Move past its unfinished stage without inventing completed
                // reps. An all-AMRAP workout is offered for review.
                if let next = blocks.indices.dropFirst(currentIndex + 1)
                    .first(where: { blocks[$0].executionGroupID != id }) {
                    currentIndex = next
                } else {
                    showingFinishConfirmation = true
                }
            }
        } else if kind == .emom {
            let ordinal = blocks.prefix(currentIndex).filter {
                $0.executionGroupID == id
            }.count
            let boundary = Double(ordinal + 1) *
                (block.executionGroupClockSeconds ?? 60)
            if elapsed >= boundary {
                if !emomWaitingForMinute { record(block, completed: false) }
                goToNextStep()
            }
        }
    }

    private func wellnessCue(for block: WorkoutTemplateBlock, elapsed: TimeInterval, duration: TimeInterval) -> String {
        let guide = ATHLTHWellnessGuide.all.first { $0.id == block.wellnessGuideID }
        if let guide, guide.category == .zen, guide.inhale > 0, guide.exhale > 0 {
            let cycle = guide.inhale + guide.exhale
            let position = Int(elapsed) % cycle
            return position < guide.inhale
                ? ATHLTHLocalization.choose(english: "Breathe in gently", norwegian: "Pust rolig inn")
                : ATHLTHLocalization.choose(english: "Breathe out gently", norwegian: "Pust rolig ut")
        }
        if let halfway = ATHLTHWellnessSideCuePolicy.switchTime(
            guideID: block.wellnessGuideID, duration: duration
        ) {
            if elapsed >= halfway && elapsed < halfway + 4 {
                return ATHLTHLocalization.choose(english: "Gently switch sides", norwegian: "Bytt side rolig")
            }
            return elapsed < halfway
                ? ATHLTHLocalization.choose(english: "Side 1 of 2", norwegian: "Side 1 av 2")
                : ATHLTHLocalization.choose(english: "Side 2 of 2", norwegian: "Side 2 av 2")
        }
        return ATHLTHLocalization.choose(english: "Time remaining", norwegian: "Tid igjen")
    }

    private func currentBlockCard(
        _ block: WorkoutTemplateBlock
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                if currentLiveRoute != nil {
                    Label(
                        ATHLTHWorkoutSportMode.forBlock(block).title,
                        systemImage: ATHLTHWorkoutSportMode.forBlock(block).systemImage
                    )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Label(
                        ATHLTHLocalization.choose(
                            english: "ONE WORKOUT", norwegian: "ÉN ØKT"
                        ),
                        systemImage: "link"
                    )
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.65))
                }
            }
            liveTargets(for: block)
            if block.wellnessKind != nil, let seconds = block.durationSeconds, seconds > 0 {
                ATHLTHWellnessArtwork(guideID: block.wellnessGuideID)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let effective = ATHLTHStructuredWorkoutClock.at(context.date, pause: pausedAt) ?? context.date
                    let elapsed = hasStarted ? max(0, effective.timeIntervalSince(stepEnteredAt)) : 0
                    let remaining = max(0, seconds - elapsed)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Self.clockText(remaining))
                            .font(.system(size: 46, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        ProgressView(value: min(1, elapsed / seconds))
                            .tint(.white)
                        Text(wellnessCue(for: block, elapsed: elapsed, duration: seconds))
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.88))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onChange(of: context.date) { _, date in checkTimedMode(at: date) }
                }
            } else if isTimedPause(block) || isTimedWork(block),
                      let seconds = block.durationSeconds {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let effective = ATHLTHStructuredWorkoutClock.at(context.date, pause: pausedAt) ?? context.date
                    let elapsed = hasStarted ? max(0, effective.timeIntervalSince(stepEnteredAt)) : 0
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Self.clockText(max(0, seconds - elapsed)))
                            .font(.system(size: 46, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        ProgressView(value: min(1, elapsed / seconds))
                            .tint(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onChange(of: context.date) { _, date in checkTimedMode(at: date) }
                }
                Toggle(isOn: Binding(
                    get: { advancesByItself(block) },
                    set: { setStepAdvance($0, for: block) }
                )) {
                    Text(ATHLTHLocalization.choose(
                        english: "Continue automatically", norwegian: "Gå videre automatisk"
                    ))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                }
                .tint(ATHLTHTheme.premiumGold)
                .frame(minHeight: 44)
                .accessibilityIdentifier(
                    isTimedPause(block) ? "athlth-pause-auto-advance" : "athlth-step-auto-advance"
                )
            }
            HStack {
                Label(block.isActiveRecovery
                          ? ATHLTHLocalization.choose(
                              english: "ACTIVE RECOVERY", norwegian: "AKTIV PAUSE")
                          : block.resolvedPhase.title.uppercased(),
                      systemImage: block.isActiveRecovery ? "figure.run"
                          : block.resolvedPhase.symbol)
                    .font(.caption2.weight(.bold))
                    .tracking(1.8)
                    .foregroundStyle(
                        Color.white.opacity(0.60)
                    )

                Spacer()

                Text(
                    "\(currentIndex + 1) / \(blocks.count)"
                )
                .font(.caption.weight(.bold))
                .foregroundStyle(
                    Color.white.opacity(0.72)
                )
            }

            HStack(alignment: .center, spacing: 15) {
                Image(systemName: block.kind.systemImage)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(
                        Color.white.opacity(0.12),
                        in: RoundedRectangle(
                            cornerRadius: 18,
                            style: .continuous
                        )
                    )

                VStack(alignment: .leading, spacing: 5) {
                    Text(block.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)

                    if let target = block.targetText {
                        Text(target)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(
                                Color.white.opacity(0.76)
                            )
                    }

                    if let notes = block.notes,
                       !notes.isEmpty {
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(
                                Color.white.opacity(0.66)
                            )
                    }
                }

                Spacer(minLength: 0)
            }

            ProgressView(
                value:
                    Double(
                        completedBlockIDs.count
                    ),
                total:
                    Double(max(blocks.count, 1))
            )
            .tint(.white)
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [
                    Color(
                        red: 0.07,
                        green: 0.08,
                        blue: 0.11
                    ),
                    Color(
                        red: 0.16,
                        green: 0.18,
                        blue: 0.24
                    )
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
        )
    }

    /// Use the same plan-only target policy for every sport. Never expose
    /// manual targets as observed GPS, power, pulse or completed repetitions.
    @ViewBuilder
    private func liveTargets(for block: WorkoutTemplateBlock) -> some View {
        let targets = ATHLTHUniversalPlannedTargetPolicy.targets(for: block)
        if !targets.isEmpty {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 120), spacing: 8)],
                alignment: .leading, spacing: 8
            ) {
                ForEach(targets, id: \.kind) { target in
                    Label(target.label, systemImage: target.systemImage)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var blockTimeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ATHLTHLocalization.choose(english: "WORKOUT", norwegian: "ØKT"))
                .font(.caption2.weight(.bold))
                .tracking(1.8)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )

            ForEach(
                Array(blocks.enumerated()).filter { index, _ in
                    showAllSteps || (index >= max(0, currentIndex - 1) &&
                        index <= currentIndex + 5)
                },
                id: \.element.id
            ) { index, block in
                Button {
                    currentIndex = index
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(
                                    blockStateTint(
                                        block,
                                        index: index
                                    )
                                    .opacity(0.11)
                                )
                                .frame(width: 38, height: 38)

                            Image(
                                systemName:
                                    completedBlockIDs.contains(
                                        block.id
                                    )
                                        ? "checkmark"
                                        : block.kind.systemImage
                            )
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(
                                blockStateTint(
                                    block,
                                    index: index
                                )
                            )
                        }

                        VStack(
                            alignment: .leading,
                            spacing: 3
                        ) {
                            Label(block.resolvedPhase.title,
                                  systemImage: block.resolvedPhase.symbol)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                            Text(block.title)
                                .font(
                                    .subheadline.weight(.semibold)
                                )
                                .foregroundStyle(
                                    ATHLTHTheme.primaryText
                                )

                            if let target =
                                block.targetText {
                                Text(target)
                                    .font(.caption)
                                    .foregroundStyle(
                                        .secondary
                                    )
                            }
                        }

                        Spacer()

                        if index == currentIndex &&
                            !savedCompletion {
                            Text(ATHLTHLocalization.choose(english: "NOW", norwegian: "NÅ"))
                                .font(
                                    .system(
                                        size: 10,
                                        weight: .bold
                                    )
                                ).minimumScaleFactor(0.8)
                                .tracking(1.1)
                                .foregroundStyle(
                                    ATHLTHTheme.accentDeep
                                )
                                .padding(.horizontal, 7)
                                .frame(height: 23)
                                .background(
                                    ATHLTHTheme.accentSoft,
                                    in: Capsule()
                                )
                        }
                    }
                    .padding(13)
                    .background(
                        Color.white.opacity(
                            index == currentIndex
                                ? 0.92
                                : 0.72
                        ),
                        in: RoundedRectangle(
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
                            index == currentIndex
                                ? ATHLTHTheme.accent
                                    .opacity(0.20)
                                : Color.white
                                    .opacity(0.75),
                            lineWidth: 0.8
                        )
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var recordedRepetitions: Int {
        results.values.filter(\.completed).compactMap(\.repetitions).reduce(0, +)
    }

    private var recordedVolume: Double {
        results.values.filter(\.completed).reduce(0) { total, result in
            total + Double(result.repetitions ?? 0) * (result.weightKilograms ?? 0)
        }
    }

    private var completionConfirmation: some View {
        ATHLTHCard {
            Label(
                ATHLTHLocalization.choose(
                    english: "Workout completed", norwegian: "Økt gjennomført"
                ),
                systemImage: "checkmark.circle.fill"
            )
            .font(.headline)
            .foregroundStyle(ATHLTHTheme.accentDeep)

            Text(
                ATHLTHLocalization.choose(
                    english: "This structured workout has been saved to your ATHLTH training history.",
                    norwegian: "Denne økten er lagret i treningshistorikken din i ATHLTH."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
            Divider().padding(.vertical, 6)
            Text("\(results.values.filter(\.completed).count) " +
                 ATHLTHLocalization.choose(english: "recorded stages", norwegian: "registrerte trinn"))
                .font(.subheadline.weight(.medium))
            Text("\(recordedRepetitions) " +
                 ATHLTHLocalization.choose(english: "repetitions", norwegian: "repetisjoner") +
                 " · " + String(format: "%.0f kg", recordedVolume))
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(Array(Set(results.values.compactMap {
                $0.groupKind?.title
            })).sorted(), id: \.self) { mode in
                Label(mode, systemImage: "checkmark.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
            }
        }
    }

    /// The original structured checkpoint is still the sole state machine.
    /// The common bottom dock is a control surface, not a second recorder.
    @ViewBuilder
    private var bottomControls: some View {
        if savedCompletion {
            Button {
                dismiss()
            } label: {
                Text(ATHLTHLocalization.choose(
                    english: "Done", norwegian: "Ferdig"
                ))
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.accentDeep)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
        } else {
            let mode = ATHLTHLiveWorkoutBottomMode.structuredActivity(
                currentBlock.map { ATHLTHWorkoutSportMode.forBlock($0) }
                    ?? .instructions,
                isFinalStep: currentIndex >= blocks.count - 1
            )
            let disabled = !hasStarted || pausedAt != nil ||
                blocks.isEmpty || emomWaitingForMinute ||
                currentBlock.flatMap { block in
                    block.executionGroupID.map {
                        amrapTimedOutGroups.contains($0)
                    }
                } == true

            ATHLTHLiveWorkoutBottomDock(
                mode: mode,
                subtitle: emomWaitingForMinute
                    ? ATHLTHLocalization.choose(
                        english: "Waiting for next minute",
                        norwegian: "Venter på neste minutt"
                    )
                    : currentBlock?.title,
                primaryDisabled: disabled,
                onPrimary: { completeCurrentAndAdvance() },
                onSecondary: { showingFinishConfirmation = true }
            ) {
                HStack {
                    Label(
                        "\(min(currentIndex + 1, blocks.count)) / \(blocks.count)",
                        systemImage: "list.number"
                    )
                    if pausedAt != nil {
                        Spacer()
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Paused", norwegian: "Pauset"
                            ),
                            systemImage: "pause.fill"
                        )
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
    }

    private func completeCurrentAndAdvance() {
        guard hasStarted, pausedAt == nil, let block = currentBlock else { return }
        if let id = block.executionGroupID,
           amrapTimedOutGroups.contains(id) { return }
        guard !emomWaitingForMinute else { return }
        record(block, completed: true)
        if block.executionGroupKind == .emom {
            // Completing a station early is an intentional rest. The next
            // station starts at the absolute minute boundary, not immediately.
            emomWaitingForMinute = true
            return
        }
        goToNextStep()
    }

    private func goToNextStep() {
        guard pausedAt == nil else { return }
        // Validate prospective AMRAP expansion BEFORE mutating the
        // persisted step array or advancing the original journal cursor.
        // Invalid or duplicated IDs cannot leave a half-applied round.
        let candidateRound: [WorkoutTemplateBlock]?
        if let block = currentBlock,
           let id = block.executionGroupID {
            candidateRound = ATHLTHStructuredAMRAPProgression.appendingNextRound(
                to: blocks,
                after: currentIndex,
                startedAt: modeStarts[id],
                now: Date()
            )
        } else {
            candidateRound = nil
        }
        let prospectiveBlocks = candidateRound ?? blocks
        guard let stageDecision = ATHLTHWorkoutStagePolicy.afterStage(
            at: currentIndex, totalStages: prospectiveBlocks.count
        ) else {
            persistenceErrorMessage = ATHLTHLocalization.choose(
                english: "The workout step order could not be verified. Your progress has been preserved.",
                norwegian: "Kunne ikke kontrollere rekkefølgen på økten. Fremdriften er bevart."
            )
            return
        }
        if case .advance = stageDecision {
            guard ATHLTHUniversalWorkoutLifecycle.nextPhase(
                for: .advance, workoutID: workout.id,
                expectedWorkoutID: workout.id, source: .structuredTimer,
                recordingOwner: .iPhone, phase: currentStagePhase,
                stageIndex: currentIndex, stageCount: prospectiveBlocks.count
            ) != nil,
            ATHLTHLiveWorkoutEngineRouter.advance(
                workoutID: workout.id,
                blocks: prospectiveBlocks,
                from: currentIndex
            ) != nil else {
                persistenceErrorMessage = ATHLTHLocalization.choose(
                    english: "The workout step order could not be verified. Your progress has been preserved.",
                    norwegian: "Kunne ikke kontrollere rekkefølgen på økten. Fremdriften er bevart."
                )
                return
            }
            if let candidateRound {
                activeExecutionBlocks = candidateRound
            }
            emomWaitingForMinute = false
            currentIndex += 1
        } else {
            emomWaitingForMinute = false
            showingFinishConfirmation = true
        }
    }

    private func record(_ block: WorkoutTemplateBlock, completed: Bool) {
        guard results[block.id] == nil else { return }
        let typedWeight = Double(enteredWeight.replacingOccurrences(of: ",", with: "."))
        let value = typedWeight.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let recorded = StructuredWorkoutStepResult(
            stepID: block.id,
            title: block.title,
            groupKind: block.executionGroupKind,
            round: block.executionRound,
            repetitions: completed && block.kind == .exercise && block.durationSeconds == nil
                ? max(0, enteredReps) : nil,
            weightKilograms: completed && block.kind == .exercise ? value : nil,
            elapsedSeconds: max((ATHLTHStructuredWorkoutClock.at(Date(), pause: pausedAt) ?? Date()).timeIntervalSince(stepEnteredAt), 0),
            completed: completed
        )
        results[block.id] = recorded
        if completed { completedBlockIDs.insert(block.id) }
    }

    private func setupCurrentStep() {
        guard let block = currentBlock else { return }
        stepEnteredAt = Date()
        enteredReps = max(block.repetitions ?? 0, 0)
        enteredWeight = block.targetWeightKilograms.map { String($0) } ?? ""
        emomWaitingForMinute = false
        // Selection is read from the canonical execution block, never from a
        // second music timer. Do not wait for playback or the network.
        let index = currentIndex
        let track = block.spotifyTrack
        Task { @MainActor in
            await spotify.playWorkoutStepSong(
                track, workoutID: workout.id, stepIndex: index
            )
        }
        if let id = block.executionGroupID, modeStarts[id] == nil {
            modeStarts[id] = Date()
        }
    }

    private func activeElapsed(at now: Date) -> TimeInterval {
        ATHLTHStructuredWorkoutClock.elapsed(
            start: startedAt, now: now, pause: pausedAt,
            pausedSeconds: completedPauseSeconds
        ) ?? 0
    }

    /// Stop all timed groups and the stage clock without changing the
    /// original workout ID, actual start, HealthKit owner, or history.
    private func toggleStructuredPause() {
        guard hasStarted, !savedCompletion,
              ATHLTHUniversalWorkoutLifecycle.nextPhase(
                  for: pausedAt == nil ? .pause : .resume,
                  workoutID: workout.id,
                  expectedWorkoutID: workout.id,
                  source: .structuredTimer,
                  recordingOwner: .iPhone,
                  phase: pausedAt == nil ? currentStagePhase : .paused
              ) != nil else { return }
        let now = Date(), oldPause = pausedAt
        let oldTotal = completedPauseSeconds
        let oldStep = stepEnteredAt, oldGroups = modeStarts
        if let pausedAt {
            guard let delta = ATHLTHStructuredWorkoutClock.resumeOffset(
                from: pausedAt, at: now
            ) else { return }
            completedPauseSeconds += delta
            stepEnteredAt = stepEnteredAt.addingTimeInterval(delta)
            modeStarts = modeStarts.mapValues { $0.addingTimeInterval(delta) }
            self.pausedAt = nil
        } else {
            pausedAt = now
        }
        guard persistCheckpoint() else {
            pausedAt = oldPause
            completedPauseSeconds = oldTotal
            stepEnteredAt = oldStep
            modeStarts = oldGroups
            return
        }
        updateScreenAwakeState()
    }

    @discardableResult
    private func persistCheckpoint() -> Bool {
        guard hasStarted, !savedCompletion, !restoringCheckpoint else {
            return false
        }
        let state = ATHLTHStructuredWorkoutCheckpoint(
            workoutID: workout.id,
            sourcePlanID: activeSourcePlanID,
            sourceTitle: workout.title,
            completionID: completionID,
            savedAt: Date(),
            startedAt: startedAt,
            stepEnteredAt: stepEnteredAt,
            currentIndex: currentIndex,
            completedIDs: completedBlockIDs,
            results: results,
            modeStarts: modeStarts,
            executionBlocks: activeExecutionBlocks,
            emomWaiting: emomWaitingForMinute,
            timedOutGroups: amrapTimedOutGroups,
            enteredReps: enteredReps,
            enteredWeight: enteredWeight,
            pausedAt: pausedAt,
            completedPauseSeconds: completedPauseSeconds
        )
        do {
            try AccountLocalStorage.writeChecked(
                state, name: checkpointName, userID: session.profile.userID
            )
            guard AccountLocalStorage.read(
                ATHLTHStructuredWorkoutCheckpoint.self,
                name: checkpointName, userID: session.profile.userID
            )?.savedAt == state.savedAt else {
                persistenceErrorMessage = ATHLTHLocalization.choose(
                    english: "Cannot verify the workout checkpoint. Keep the workout open.",
                    norwegian: "Kunne ikke kontrollere øktlagringen. Hold økten åpen."
                )
                return false
            }
        } catch {
            persistenceErrorMessage = ATHLTHLocalization.choose(
                english: "Cannot save the current workout progress. Try again.",
                norwegian: "Kunne ikke lagre fremdriften i økten. Prøv igjen."
            )
            return false
        }
        publishStructuredSpectatorStatus()
        return true
    }

    private func publishStructuredSpectatorStatus() {
        guard ATHLTHDeviceRole.isIPhone, hasStarted, !savedCompletion
        else { return }
        // No invented health metrics: the structured recorder only knows
        // elapsed time, the actual current block and completed block count.
        let stages = blocks.enumerated().map { index, block in
            ATHLTHLiveWorkoutStage(
                index: index,
                title: block.title,
                phase: block.resolvedPhase.rawValue,
                durationSeconds: block.durationSeconds,
                distanceMeters: block.distanceMeters
            )
        }
        ATHLTHCrossDeviceWorkoutStore.shared.updateStructuredSession(
            ATHLTHLocalStructuredWorkoutStatus(
                ownerID: session.profile.userID,
                workoutID: workout.id,
                title: workout.title,
                // A mixed plan's spectator must show the actual ACTIVE
                // sport at each checkpoint, never its generic plan kind.
                kind: currentBlock.map {
                    ($0.kind == .rest || $0.isActiveRecovery)
                        ? ATHLTHWorkoutSportMode.recovery.category
                        : ATHLTHWorkoutSportMode.forBlock($0).category
                } ?? String(describing: workout.kind),
                startedAt: startedAt,
                steps: stages,
                stepIndex: currentIndex,
                stepEnteredAt: stepEnteredAt,
                completedCount: completedBlockIDs.count,
                pausedAt: pausedAt,
                completedPauseSeconds: completedPauseSeconds,
                gymExerciseGuide: ATHLTHGymExerciseReference.make(
                    blocks: blocks, index: currentIndex, waiting: emomWaitingForMinute)
            )
        )
    }

    @discardableResult
    private func restoreCheckpoint() -> Bool {
        guard let saved = AccountLocalStorage.read(
            ATHLTHStructuredWorkoutCheckpoint.self,
            name: checkpointName, userID: session.profile.userID
        ), saved.workoutID == workout.id,
           ATHLTHStructuredPlanRecoveryPolicy.allowsRestore(
               savedPlanID: saved.sourcePlanID, requestedPlanID: linkedPlanID
           ),
           saved.savedAt > Date().addingTimeInterval(-7 * 24 * 3600),
           !saved.executionBlocks.isEmpty,
           saved.executionBlocks.indices.contains(saved.currentIndex),
           ATHLTHStructuredWorkoutClock.elapsed(
               start: saved.startedAt, now: Date(), pause: saved.pausedAt,
               pausedSeconds: saved.completedPauseSeconds ?? 0
           ) != nil
        else { return false }
        restoringCheckpoint = true
        activeExecutionBlocks = saved.executionBlocks
        completionID = saved.completionID ?? UUID()
        activeSourcePlanID = ATHLTHStructuredPlanRecoveryPolicy.effectivePlanID(
            savedPlanID: saved.sourcePlanID, requestedPlanID: linkedPlanID
        )
        startedAt = saved.startedAt
        stepEnteredAt = saved.stepEnteredAt
        pausedAt = saved.pausedAt
        completedPauseSeconds = saved.completedPauseSeconds ?? 0
        currentIndex = saved.currentIndex
        completedBlockIDs = saved.completedIDs
        results = saved.results
        modeStarts = saved.modeStarts
        emomWaitingForMinute = saved.emomWaiting
        amrapTimedOutGroups = saved.timedOutGroups
        enteredReps = saved.enteredReps
        enteredWeight = saved.enteredWeight
        hasStarted = true
        Task { @MainActor in
            await Task.yield()
            restoringCheckpoint = false
            checkTimedMode(at: Date())
        }
        return true
    }

    @discardableResult
    private func removeCheckpoint() -> Bool {
        let key = AccountLocalStorage.key(
            checkpointName, userID: session.profile.userID
        )
        UserDefaults.standard.removeObject(forKey: key)
        guard UserDefaults.standard.data(forKey: key) == nil else {
            return false
        }
        ATHLTHStructuredCaptureAdmission.release(
            workoutID: workout.id, userID: session.profile.userID
        )
        return true
    }

    @MainActor
    private func updateScreenAwakeState() {
        ATHLTHWorkoutScreenAwake.set(
            hasStarted && !savedCompletion && (gymMode || pausedAt == nil) &&
                scenePhase == .active,
            reason:
                "iphone-structured-workout"
        )
    }

    private func finishWorkout() {
        // All completed workouts use the original identity and one lifecycle.
        guard hasStarted, !savedCompletion,
              !completedBlockIDs.isEmpty || !amrapTimedOutGroups.isEmpty,
              ATHLTHUniversalWorkoutLifecycle.nextPhase(
                  for: .finish, workoutID: workout.id,
                  expectedWorkoutID: workout.id, source: .structuredTimer,
                  recordingOwner: .iPhone,
                  phase: pausedAt == nil ? .work : .paused
              ) != nil else { return }
        var completion =
            StructuredWorkoutCompletion(
                id: completionID,
                workoutTemplateID:
                    workout.workoutTemplateID,
                sourceWorkoutID: workout.id,
                title: workout.title,
                category:
                    workout.workoutCategory,
                startedAt: startedAt,
                endedAt: Date(),
                completedBlockCount:
                    completedBlockIDs.count,
                totalBlockCount: blocks.count,
                sourcePlanID: activeSourcePlanID
            )

        completion.isWellnessSession = ATHLTHRecoveryEveningModePolicy.isAvailable(for: workout, blocks: blocks)
        completion.activeDurationSeconds = activeElapsed(at: completion.endedAt)
        completion.actualStepResults = results.values.sorted {
            $0.stepID.compare($1.stepID, options: .numeric) == .orderedAscending
        }
        completion.timedOutModes = Array(amrapTimedOutGroups).map { $0.uuidString }
        guard StructuredWorkoutCompletionStore.save(
            completion,
            userID: session.profile.userID
        ) else {
            persistenceErrorMessage = ATHLTHLocalization.choose(
                english: "The workout could not be saved. Its unfinished checkpoint remains available.",
                norwegian: "Økten kunne ikke lagres. Den uferdige økten er bevart for nytt forsøk."
            )
            return
        }
        _ = session.recordPlannedWorkoutFinished(
            workoutID: workout.id,
            recordedStart: completion.startedAt,
            endedAt: completion.endedAt
        )
        guard removeCheckpoint() else {
            persistenceErrorMessage = ATHLTHLocalization.choose(
                english: "The completion is saved, but the active checkpoint could not be closed. Retry to release it.",
                norwegian: "Fullføringen er lagret, men det aktive checkpointet kunne ikke avsluttes. Prøv igjen."
            )
            return
        }
        ATHLTHCrossDeviceWorkoutStore.shared.endStructuredSession(
            workoutID: workout.id
        )
        spotify.finishWorkoutStepSongs(workoutID: workout.id)
        savedCompletion = true
    }

    private func elapsedText(
        at date: Date
    ) -> String {
        let seconds = max(Int(activeElapsed(at: date)), 0)

        return String(
            format: "%d:%02d:%02d",
            seconds / 3_600,
            (seconds % 3_600) / 60,
            seconds % 60
        )
    }

    private func blockStateTint(
        _ block: WorkoutTemplateBlock,
        index: Int
    ) -> Color {
        if completedBlockIDs.contains(block.id) {
            return .green
        }

        if index == currentIndex {
            return ATHLTHTheme.accentDeep
        }

        return ATHLTHTheme.mutedText
    }
}
