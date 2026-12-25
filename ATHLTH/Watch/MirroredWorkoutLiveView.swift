import SwiftUI
import AVFoundation

struct MirroredWorkoutLiveView: View {
    @EnvironmentObject private var mirroring: WorkoutMirroringStore
    @EnvironmentObject private var liveSharing: ATHLTHCrossDeviceWorkoutStore
    @EnvironmentObject private var appSession: AppSessionStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var socialCompanion = SocialWorkoutCompanionStore()
    @State private var showingTreadmillInclineEditor = false
    @State private var treadmillInclineDraft = 0.0
    // Watch may explicitly request AI conversation; the live card no longer
    // advertises an AI-chat button.
    @State private var showingAIConversation = false
    @State private var showingAddRunningWorkout = false
    @State private var showingAddWalkingPart = false
    @State private var showingAddStrengthWorkout = false
    @State private var showingStrengthExerciseLibrary = false
    @State private var pendingStrengthExercise: ExerciseLibraryEntry?
    private enum LiveAction: Equatable {
        case add, finish, pauseWholeWorkout
    }
    @State private var pendingLiveAction: LiveAction?
    @State private var pendingActionWorkoutStart: Date?

    private enum AddAction: String, Identifiable {
        case interval, walking, exercise, workout, incline, returnRoute
        var id: String { rawValue }
        var title: String {
            switch self {
            case .interval: return ATHLTHLocalization.choose(english: "Add interval workout", norwegian: "Legg til intervalløkt")
            case .walking: return ATHLTHLocalization.choose(english: "Add walking interval", norwegian: "Legg til gåintervall")
            case .exercise: return ATHLTHLocalization.choose(english: "Add exercise", norwegian: "Legg til øvelse")
            case .workout: return ATHLTHLocalization.choose(english: "Add workout", norwegian: "Legg til treningsøkt")
            case .incline: return ATHLTHLocalization.choose(english: "Adjust treadmill incline", norwegian: "Juster stigning på mølle")
            case .returnRoute: return ATHLTHLocalization.choose(english: "Run back to start", norwegian: "Løp tilbake til start")
            }
        }
        var subtitle: String {
            switch self {
            case .interval, .workout: return ATHLTHLocalization.choose(english: "Choose from your library", norwegian: "Velg fra biblioteket")
            case .walking: return ATHLTHLocalization.choose(english: "Time or distance", norwegian: "Tid eller distanse")
            case .exercise: return ATHLTHLocalization.choose(english: "Choose a single exercise", norwegian: "Velg en enkeltøvelse")
            case .incline: return ATHLTHLocalization.choose(english: "Adjust your current treadmill", norwegian: "Endre stigning under økten")
            case .returnRoute: return ATHLTHLocalization.choose(english: "Continue the same recording", norwegian: "Fortsett samme økt")
            }
        }
        var symbol: String {
            switch self {
            case .interval: return "figure.run"
            case .walking: return "figure.walk"
            case .exercise: return "dumbbell"
            case .workout: return "rectangle.stack"
            case .incline: return "arrow.up.right"
            case .returnRoute: return "arrow.uturn.backward"
            }
        }
    }
    @State private var showingSpotifyControls = false
    @State private var showingBeltSpeedEditor = false
    @State private var paceSamples: [(elapsed: Double, distance: Double)] = []
    @State private var rollingPaceSeconds: TimeInterval?
    @State private var paceWorkoutStart: Date?

    var body: some View {
        workoutNavigation
        // The mirrored Watch workout is full-screen; an alert attached to
        // the underlying app root is not reliably visible above this cover.
        // Keep the approval actions on the screen the athlete is using.
        .safeAreaInset(edge: .top, spacing: 0) {
            liveViewingApprovalBanner
        }
        .sheet(isPresented: Binding(
            get: { pendingLiveAction == .finish },
            set: { if !$0 && pendingLiveAction == .finish { clearLiveAction() } }
        )) {
            if let snapshot = mirroring.snapshot,
               snapshot.startedAt == pendingActionWorkoutStart {
                ATHLTHWorkoutFinishSheet(
                    metrics: [
                        ATHLTHWorkoutFinishMetric(
                            title: ATHLTHLocalization.choose(english: "Elapsed", norwegian: "Varighet"),
                            value: ATHLTHWorkoutSummaryEngine.durationText(snapshot.confirmedActiveDuration),
                            symbol: "clock"
                        ),
                        ATHLTHWorkoutFinishMetric(
                            title: ATHLTHLocalization.choose(english: "Calories", norwegian: "Kalorier"),
                            value: ATHLTHWorkoutSummaryEngine.calorieText(snapshot.activeCalories),
                            symbol: "flame.fill"
                        )
                    ],
                    progress: nil,
                    remainingWarning: nil,
                    saveExplanation: ATHLTHLocalization.choose(
                        english: "Finish the entire workout. Apple Watch saves your recording to Apple Health.",
                        norwegian: "Avslutt hele økten. Apple Watch lagrer opptaket i Apple Health."
                    ),
                    saving: snapshot.state == .ending ||
                        (snapshot.universalWorkoutID.map { mirroring.backgroundFinishWorkoutID == $0 } ?? false),
                    onFinish: {
                        guard isCurrentLiveAction(.finish) else { return }
                        if mirroring.requestBackgroundMirroredFinish(appSession: appSession, watchConnection: watchConnection) {
                            clearLiveAction()
                            ATHLTHWorkoutFinishNavigation.requestHome(ownerID: appSession.profile.userID)
                        }
                    },
                    onContinue: { clearLiveAction() },
                    simpleMode: true,
                    elapsedSeconds: snapshot.confirmedActiveDuration,
                    onDiscard: ATHLTHWorkoutMirrorContinuity.canRequestShortDiscard(snapshot: snapshot) &&
                        snapshot.kind != .strength ? {
                        guard isCurrentLiveAction(.finish),
                              let current = mirroring.snapshot,
                              ATHLTHWorkoutMirrorContinuity.canRequestShortDiscard(snapshot: current),
                              let id = current.universalWorkoutID else { return }
                        _ = mirroring.sendCommand(.discardShort)
                        watchConnection.sendWorkoutCommand(.discardShort, workoutID: id)
                        clearLiveAction()
                    } : nil
                )
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(english: "Pause the entire workout?", norwegian: "Pause hele treningsøkten?"),
            isPresented: Binding(
                get: { pendingLiveAction == .pauseWholeWorkout },
                set: { if !$0 && pendingLiveAction == .pauseWholeWorkout { clearLiveAction() } }
            ),
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(english: "Pause whole workout", norwegian: "Pause hele økten")) {
                if isCurrentLiveAction(.pauseWholeWorkout) { _ = mirroring.sendCommand(.pause) }
                clearLiveAction()
            }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Apple Health stops counting workout time while paused. Rest between sets does not require this.",
                norwegian: "Apple Health stopper registreringen av økttid mens den er pauset. Hvile mellom sett krever ikke dette."
            ))
        }
        .sheet(isPresented: $showingAIConversation) {
            ATHLTHVoiceCoachView(source: .mirroredWatchWorkout)
                .environmentObject(settings)
                .environmentObject(mirroring)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingStrengthExerciseLibrary) {
            NavigationStack {
                ExerciseLibraryView(
                    selectionTitle: ATHLTHLocalization.choose(
                        english: "Add to active workout", norwegian: "Legg til i økten"
                    ),
                    selectedExerciseCounts: [:],
                    allowsEquipmentScan: true
                ) { entry in
                    pendingStrengthExercise = entry
                    showingStrengthExerciseLibrary = false
                }
            }
        }
        .sheet(item: $pendingStrengthExercise) { entry in
            FreestyleExercisePrescriptionView(entry: entry) {
                strength.appendExercise(
                    entry.exercise,
                    sets: $0, reps: $1, targetKind: $2,
                    targetDurationSeconds: $3, loadKind: $4,
                    targetWeightKilograms: $5, targetResistanceLevel: $6,
                    restSeconds: $7, warmUpSets: $8, openEndedTime: $9
                )
                pendingStrengthExercise = nil
            }
        }
        .sheet(isPresented: $showingAddStrengthWorkout) {
            ActiveHybridWorkoutPicker { session, startNow in
                strength.appendWorkoutDuringSession(session, startNow: startNow)
            }
        }
        .sheet(isPresented: $showingAddWalkingPart.keepingPresentedWhenInactive(scenePhase)) {
            MirroredWalkingPartEditor { duration, distance in
                mirroring.appendWalkingPart(durationSeconds: duration, distanceMeters: distance)
            }
        }
        .sheet(isPresented: $showingAddRunningWorkout.keepingPresentedWhenInactive(scenePhase)) {
            ActiveHybridWorkoutPicker(runningOnly: true) { session, startNow in
                guard let template = session.runningWorkout else {
                    return false
                }
                return mirroring.appendRunningWorkout(
                    template, startNow: startNow
                )
            }
            .environmentObject(runningLibrary)
        }
        .sheet(
            isPresented:
                $showingTreadmillInclineEditor
        ) {
            TreadmillInclineEditorView(
                initialValue:
                    treadmillInclineDraft
            ) { value in
                _ = mirroring
                    .sendTreadmillInclinePercent(
                        value
                    )
                treadmillInclineDraft =
                    value
            }
        }
        .sheet(isPresented: $showingBeltSpeedEditor) {
            TreadmillSpeedEditorView(
                initialValue:
                    mirroring.snapshot?.manualBeltSpeedKilometersPerHour ?? 0,
                onSave: {
                    _ = mirroring.sendTreadmillBeltSpeedKilometersPerHour($0)
                },
                onHistorySave: {
                    _ = mirroring.sendTreadmillBeltSpeedKilometersPerHour($0)
                }
            )
            .presentationDetents([.large])
        }
        .onChange(of: mirroring.snapshot?.capturedAt) { _, _ in
            guard let snap = mirroring.snapshot else { return }
            updateRollingPace(with: snap)
        }
        .interactiveDismissDisabled(mirroring.hasActiveMirroredWorkout)
        .task(id: social.recordingWorkoutSessionID) {
            guard let sessionID = social.recordingWorkoutSessionID, let userID = social.currentUserID else { return }
            while !Task.isCancelled {
                if let snapshot = mirroring.snapshot, snapshot.accountOwnerID == userID,
                   Date().timeIntervalSince(snapshot.capturedAt) < 20 {
                    if snapshot.kind == .running || snapshot.kind == .walking {
                        let progress = snapshot.runningStageSummaries.flatMap { stages in
                            snapshot.socialCompletedRunningStepIndices.flatMap { done in
                                SocialWorkoutProgress.counted(planned: stages.filter { $0.phase != "recovery" && $0.phase != "rest" }.map(\.index), completed: Set(done))
                            }
                        }
                        await socialCompanion.publishCardio(sessionID: sessionID, userID: userID,
                            displayName: appSession.profile.displayName, walking: snapshot.kind == .walking,
                            title: snapshot.runningStepTitle ?? snapshot.workoutDisplayTitle,
                            distanceMeters: snapshot.distanceMeters, elapsedSeconds: snapshot.confirmedActiveDuration,
                            paceSecondsPerKilometer: snapshot.currentPaceSecondsPerKilometer, progress: progress,
                            progressItems: snapshot.runningStageSummaries.flatMap { stages in
                                snapshot.socialCompletedRunningStepIndices.map { indices in
                                    let done = Set(indices)
                                    return stages.map { stage in
                                        SocialWorkoutProgressItem(id: String(stage.index), title: stage.title,
                                            completed: done.contains(stage.index), current: stage.index == snapshot.runningStepIndex && !done.contains(stage.index),
                                            phase: stage.phase)
                                    }
                                }
                            }, heartRateBPM: ATHLTHCoachSensorFreshness.validDisplayHeartRate(
                                snapshot.heartRate, sampledAt: snapshot.coachHeartRateSampleAt) ? snapshot.heartRate : nil)
                    } else if snapshot.kind == .strength, strength.activeWorkout == nil,
                              let done = snapshot.socialCompletedStrengthExerciseCount,
                              let total = snapshot.strengthExerciseCount, total > 0 {
                        await socialCompanion.publishProgress(sessionID: sessionID, userID: userID,
                            displayName: appSession.profile.displayName, kind: WorkoutKind.strength.rawValue,
                            title: snapshot.strengthExerciseName, progress: SocialWorkoutProgress(completed: min(done,total), total: total),
                            elapsed: snapshot.confirmedActiveDuration,
                            progressItems: snapshot.socialStrengthExerciseQueue?.map { exercise in
                                SocialWorkoutProgressItem(id: String(exercise.index), title: exercise.name,
                                    completed: exercise.isCompleted == true && (exercise.skippedSets ?? 0) == 0,
                                    current: exercise.index == snapshot.strengthExerciseIndex)
                            }, heartRateBPM: ATHLTHCoachSensorFreshness.validDisplayHeartRate(
                                snapshot.heartRate, sampledAt: snapshot.coachHeartRateSampleAt) ? snapshot.heartRate : nil)
                    }
                }
                do { try await Task.sleep(for: .seconds(3)) } catch { break }
            }
        }
        .task(
            id: mirroring.snapshot?
                .capturedAt
        ) {
            await syncLivePosition()
        }
        .onChange(of: mirroring.ghostDisableRequestGeneration) { _, _ in
            if ghostRace.reference != nil {
                ghostRace.cancel()
            }
        }
        .onAppear {
            mirroring.liveViewDidAppear()
            updateScreenAwakeState()
        }
        .onDisappear {
            mirroring.liveViewDidDisappear()
            ATHLTHWorkoutScreenAwake.set(
                false,
                reason: "watch-mirrored-workout"
            )
        }
        .onChange(of: watchConnection.latestAIConversationRequestID) { _, request in
            if request != nil &&
               mirroring.hasActiveMirroredWorkout &&
               scenePhase == .active {
                // A Watch request opens a choice, never microphone capture.
                showingAIConversation = true
            }
        }
        .onChange(
            of:
                mirroring
                    .hasActiveMirroredWorkout
        ) { _, isActive in
            if !isActive {
                showingAIConversation = false
                clearLiveAction()
            }
            updateScreenAwakeState()
        }
        .onChange(of: mirroring.snapshot?.startedAt) { _, _ in
            clearLiveAction()
        }
        .onChange(
            of: scenePhase
        ) { _, _ in
            updateScreenAwakeState()
        }
        .athlthWorkoutLowLight(
            active: mirroring.snapshot?.state == .running &&
                (mirroring.snapshot?.kind == .running || mirroring.snapshot?.kind == .walking),
            obstructed: pendingLiveAction != nil || showingAIConversation ||
                 mirroring.snapshot?.liveExerciseTransitionActive == true ||
                 mirroring.snapshot?.liveExercisePauseActive == true ||
                showingAddRunningWorkout || showingAddWalkingPart || showingAddStrengthWorkout ||
                showingStrengthExerciseLibrary || pendingStrengthExercise != nil ||
                showingTreadmillInclineEditor || showingBeltSpeedEditor ||
                mirroring.snapshot?.runningStepTitle != nil ||
                mirroring.snapshot?.routeTitle != nil ||
                mirroring.snapshot?.ghostRaceTitle != nil ||
                realtime.selectedLiveGhostSessionID != nil ||
                liveSharing.incomingRequest?.isPending == true,
            interval: mirroring.snapshot?.runningStepRemainingSeconds == nil ? 5 : 1
        ) { now in
            let tr = ATHLTHWorkoutLowLightMetrics.tr
            guard let snapshot = mirroring.snapshot else {
                return ATHLTHWorkoutLowLightMetrics(title: "ATHLTH", primaryLabel: tr("Workout", "Trening"),
                    primaryValue: "—", leftLabel: tr("Distance", "Distanse"), leftValue: "—",
                    rightLabel: tr("Time", "Tid"), rightValue: "—")
            }
            let pace = ATHLTHCoachSensorFreshness.validPace(
                snapshot.currentPaceSecondsPerKilometer, sampledAt: snapshot.coachPaceSampleAt, now: now
            ) ? snapshot.currentPaceSecondsPerKilometer : nil
            let pulse = ATHLTHCoachSensorFreshness.validDisplayHeartRate(
                snapshot.heartRate, sampledAt: snapshot.coachHeartRateSampleAt, now: now
            ) ? snapshot.heartRate : nil
            let elapsed = displayedElapsedTime(snapshot: snapshot, now: now)
            let avg = ATHLTHRunningPace.average(elapsedSeconds: snapshot.confirmedActiveDuration, distanceMeters: snapshot.distanceMeters)
            let distance = String(format: "%.2f km", max(0, snapshot.distanceMeters.isFinite ? snapshot.distanceMeters : 0) / 1000)
            let walking = snapshot.kind == .walking
            return ATHLTHWorkoutLowLightMetrics(
                title: walking ? tr("Walking", "Gåtur") : tr("Running", "Løping"),
                primaryLabel: walking ? tr("Distance", "Distanse") : tr("Current pace", "Tempo nå"),
                primaryValue: walking ? distance : ATHLTHWorkoutLowLightMetrics.pace(pace),
                secondary: tr("Average pace", "Snittempo") + " · " + ATHLTHWorkoutLowLightMetrics.pace(avg),
                leftLabel: walking ? tr("Current pace", "Tempo nå") : tr("Distance", "Distanse"),
                leftValue: walking ? ATHLTHWorkoutLowLightMetrics.pace(pace) : distance,
                rightLabel: tr("Time", "Tid"), rightValue: ATHLTHWorkoutLowLightMetrics.duration(elapsed),
                footer: ATHLTHWorkoutLowLightMetrics.pulseLine(pulse, maximum:
                    snapshot.coachResolvedMaximumHeartRateBPM ??
                    ATHLTHHeartRateZones.resolvedMaximumBPM(
                        configured: appSession.onboardingProfile?.maximumHeartRateBPM,
                        dateOfBirth: appSession.onboardingProfile?.dateOfBirth,
                        usesFemaleEstimate: appSession.onboardingProfile?.healthSex == .female
                    ))
            )
        }
    }

    @ViewBuilder
    private var liveViewingApprovalBanner: some View {
        if let request = liveSharing.incomingRequest, request.isPending {
            VStack(alignment: .leading, spacing: 10) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Show this workout on iPad?",
                        norwegian: "Vise denne økten på iPad?"
                    ),
                    systemImage: "ipad.and.iphone"
                )
                .font(.subheadline.weight(.semibold))

                Text(ATHLTHLocalization.choose(
                    english: "Choose viewing only or allow supported controls for this workout. The Watch remains the recording owner.",
                    norwegian: "Velg kun visning eller tillat styring av denne økten. Klokken beholder ansvaret for registreringen."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button(ATHLTHLocalization.choose(
                        english: "Allow this workout",
                        norwegian: "Tillat denne økten"
                    )) {
                        Task {
                            await liveSharing.respondToRequest(
                                approve: true,
                                accountID: appSession.profile.userID
                            )
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHPlanDesign.accentInk)
                    .accessibilityIdentifier("athlth-watch-live-approve-ipad")

                    Button(ATHLTHLocalization.choose(
                        english: "Allow control", norwegian: "Tillat styring"
                    )) {
                        Task {
                            await liveSharing.respondToRequest(
                                approve: true, accountID: appSession.profile.userID, allowControl: true
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("athlth-watch-live-approve-ipad-control")

                    Button(ATHLTHLocalization.choose(
                        english: "Decline", norwegian: "Avslå"
                    )) {
                        Task {
                            await liveSharing.respondToRequest(
                                approve: false,
                                accountID: appSession.profile.userID
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("athlth-watch-live-decline-ipad")
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .accessibilityIdentifier("athlth-watch-live-ipad-approval-banner")
        }
    }

    /// Split the navigation tree from the sheet/dialog modifiers so SwiftUI
    /// does not have to infer the entire live screen in one expression.
    private var workoutNavigation: some View {
        NavigationStack {
            if let snapshot = mirroring.snapshot,
               snapshot.liveExerciseTransitionActive == true,
               snapshot.state == .running || snapshot.state == .paused,
               let summary = liveTransitionSummary(snapshot) {
                summary.toolbar(.hidden, for: .navigationBar)
            } else {
            ScrollView {
                VStack(spacing: 18) {
                    TrainTogetherStatusStrip()

                    if let snapshot = mirroring.snapshot {
                        if ghostRace.reference != nil &&
                            snapshot.kind == .running {
                            GhostRaceLivePanel(
                                snapshot: snapshot
                            )
                            .environmentObject(
                                ghostRace
                            )

                            Button {
                                ghostRace.cancel()
                                watchConnection.clearGhostRace()
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Turn off Ghost Race",
                                        norwegian: "Slå av Ghost Race"
                                    ),
                                    systemImage: "eye.slash"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityHint(ATHLTHLocalization.choose(
                                english: "Stop Ghost comparisons but keep recording the run",
                                norwegian: "Stopp Ghost-sammenligningen uten å avslutte løpeøkten"
                            ))
                        } else if snapshot.kind ==
                                    .running,
                                  realtime
                                    .selectedLiveGhostSessionID !=
                                    nil {
                            liveGhostRaceCard(
                                snapshot
                            )
                        }

                        if snapshot.kind == .running ||
                           snapshot.kind == .walking {
                            runningDashboard(snapshot)
                            if snapshot.routeTitle != nil {
                                mirroredRouteNextTurnCard(snapshot)
                                if snapshot.routeCanReturnToStart == true {
                                    Button {
                                        _ = mirroring.requestRunBackToStart()
                                    } label: {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "Run back to start",
                                                norwegian: "Løp tilbake til start"
                                            ),
                                            systemImage: "arrow.uturn.backward"
                                        )
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .background(
                                            ATHLTHPlanDesign.accentInk,
                                            in: RoundedRectangle(cornerRadius: 15)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityHint(ATHLTHLocalization.choose(
                                        english: "Keep recording and reverse navigation to the starting point",
                                        norwegian: "Fortsett å registrere økten og følg ruten tilbake"
                                    ))
                                }
                            }
                        } else {
                            if snapshot.kind == .strength {
                                mirroredStrengthSummary(snapshot)
                            } else {
                                mirroredOtherSportHeader(snapshot)
                            }

                            if snapshot.kind == .strength {
                                timer(snapshot)
                            } else if snapshot.kind == .cycling,
                                      ATHLTHOtherSportLiveResolver.resolve(
                                          kind: .cycling,
                                          distanceMeters: snapshot.distanceMeters
                                      ) == .measuredDistance {
                                mirroredCyclingDistance(snapshot)
                            }

                            HStack(
                                spacing: 12
                            ) {
                                metricCard(
                                    title:
                                        ATHLTHLocalization.choose(english: "Heart rate", norwegian: "Puls"),
                                    value:
                                        ATHLTHCoachSensorFreshness.validDisplayHeartRate(
                                            snapshot.heartRate,
                                            sampledAt: snapshot.coachHeartRateSampleAt
                                        )
                                            ? "\(Int(snapshot.heartRate.rounded()))"
                                            : "—",
                                    unit: "bpm",
                                    icon:
                                        "heart.fill"
                                )

                                metricCard(
                                    title:
                                        ATHLTHLocalization.choose(english: "Calories", norwegian: "Kalorier"),
                                    value:
                                        "\(Int(snapshot.activeCalories.rounded()))",
                                    unit: "kcal",
                                    icon:
                                        "flame.fill"
                                )

                                if snapshot.kind
                                    .supportsDistanceMetric &&
                                    snapshot.kind != .cycling {
                                    metricCard(
                                        title:
                                            ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                                        value:
                                            String(
                                                format:
                                                    "%.2f",
                                                snapshot
                                                    .distanceMeters /
                                                1000
                                            ),
                                        unit: "km",
                                        icon:
                                            "location.fill"
                                    )
                                }
                            }
                        }


                        if let liveSession =
                            realtime.currentSession,
                           realtime.isSharingLiveLocation {
                            NavigationLink {
                                ATHLTHLiveWorkoutMapView(
                                    session: liveSession
                                )
                            } label: {
                                ATHLTHUnifiedCard {
                                    HStack {
                                        Label(
                                            liveSession.ghostChallengeID ==
                                                nil
                                                ? ATHLTHLocalization.choose(english: "Live position", norwegian: "Posisjon direkte")
                                                : ATHLTHLocalization.choose(english: "Live Ghost Run", norwegian: "Live Ghost-løp"),
                                            systemImage:
                                                "location.circle.fill"
                                        )
                                        .font(
                                            .subheadline
                                                .weight(
                                                    .semibold
                                                )
                                        )

                                        Spacer()

                                        Image(
                                            systemName:
                                                "chevron.right"
                                        )
                                        .foregroundStyle(
                                            .secondary
                                        )
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        if snapshot.kind !=
                            .running {
                            ATHLTHUnifiedCard {
                                HStack {
                                    VStack(
                                        alignment:
                                            .leading,
                                        spacing: 5
                                    ) {
                                        Text(
                                            "Apple Watch"
                                        )
                                        .font(
                                            .headline
                                        )

                                        Text(
                                            mirroring
                                                .connectionText
                                        )
                                        .font(.caption)
                                        .foregroundStyle(
                                            .secondary
                                        )
                                    }

                                    Spacer()

                                    Label(
                                        statusTitle(
                                            snapshot
                                                .state
                                        ),
                                        systemImage:
                                            statusIcon(
                                                snapshot
                                                    .state
                                            )
                                    )
                                    .font(
                                        .caption
                                            .weight(
                                                .semibold
                                            )
                                    )
                                    .foregroundStyle(
                                        statusColor(
                                            snapshot
                                                .state
                                        )
                                    )
                                }
                            }
                        }

                        if let errorMessage = mirroring.errorMessage {
                            Label(
                                errorMessage,
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        // Workout actions live in the fixed safe-area dock
                        // below the scrollable health and Coach content.
                    } else {
                        ContentUnavailableView(
                            ATHLTHLocalization.choose(english: "Waiting for Apple Watch", norwegian: "Venter på Apple Watch"),
                            systemImage: "applewatch",
                            description: Text(mirroring.errorMessage ?? ATHLTHLocalization.choose(
                                english: "Start a workout in ATHLTH on your watch. If it’s already running, keep your watch near your iPhone while it reconnects.",
                                norwegian: "Start en økt i ATHLTH på klokken. Hvis økten allerede er i gang, hold klokken nær iPhonen mens forbindelsen gjenopprettes."
                            ))
                        )
                    }
                }
                .padding()
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let snapshot = mirroring.snapshot,
                   mirroring.hasActiveMirroredWorkout {
                    VStack(spacing: 7) {
                        ATHLTHLiveWorkoutTopStrip(
                            title: snapshot.kind.title,
                            subtitle: mirroredTopSummary(snapshot),
                            spotifyExpanded: showingSpotifyControls,
                            addEnabled: supportsMirroredAdd(snapshot) && snapshot.liveExercisePauseActive != true && !isBackgroundFinishing(snapshot),
                            finishDisabled: snapshot.state == .preparing ||
                                snapshot.state == .ending || isBackgroundFinishing(snapshot),
                            anchorsLiveAddMenu: true,
                            liveAddMenuExpanded: pendingLiveAction == .add,
                            recordingPaused: snapshot.state == .paused,
                            onToggleRecordingPause: (!isBackgroundFinishing(snapshot) && (snapshot.state == .running || snapshot.state == .paused))
                                ? { toggleMirroredRecordingPause(snapshot) } : nil,
                            onMinimize: {
                                clearLiveAction()
                                mirroring.minimizeWorkout()
                            },
                            onSpotify: {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    showingSpotifyControls.toggle()
                                }
                            },
                            onAdd: {
                                if pendingLiveAction == .add { clearLiveAction() }
                                else { beginLiveAction(.add, snapshot: snapshot) }
                            },
                            onFinish: { beginLiveAction(.finish, snapshot: snapshot) }
                        )

                        if showingSpotifyControls {
                            mirroredSpotifyBar
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 7)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                    .background(ATHLTHTheme.canvasTop)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let snapshot = mirroring.snapshot {
                    controls(snapshot)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                        .frame(maxWidth: .infinity)
                        .background(.regularMaterial)
                }
            }
            .overlayPreferenceValue(ATHLTHLiveAddMenuAnchor.self) { anchor in
                if pendingLiveAction == .add, let anchor,
                   let snapshot = mirroring.snapshot,
                   isCurrentLiveAction(.add) {
                    GeometryReader { geometry in
                        let frame = ATHLTHLiveAddMenuLayout.frame(
                            anchor: geometry[anchor], container: geometry.size)
                        ZStack(alignment: .topLeading) {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { clearLiveAction() }
                                .accessibilityHidden(true)
                            ATHLTHLiveWorkoutActionMenu(
                                actions: addActions(snapshot),
                                title: { $0.title },
                                subtitle: { $0.subtitle },
                                symbol: { $0.symbol },
                                onSelect: { selectAddAction($0) },
                                onClose: { clearLiveAction() }
                            )
                            .frame(width: frame.width)
                            .frame(maxHeight: frame.height, alignment: .top)
                            .offset(x: frame.minX, y: frame.minY)
                        }
                    }
                }
            }
            }

        }
    }

    private func toggleMirroredRecordingPause(_ snapshot: WatchWorkoutLiveSnapshot) {
        guard let current = mirroring.snapshot,
              current.startedAt == snapshot.startedAt,
              current.universalWorkoutID == snapshot.universalWorkoutID,
              current.state == snapshot.state else { return }
        if current.state == .paused { _ = mirroring.sendCommand(.resume) }
        else if current.state == .running {
            clearLiveAction()
            _ = mirroring.sendCommand(.pause)
        }
    }

    // Compatibility only: an open exercise pause from an earlier development
    // build may be resumed, but no new such pause is initiated.
    private func resumeLegacyExercisePause(_ snapshot: WatchWorkoutLiveSnapshot) {
        guard snapshot.liveExercisePauseActive == true, let index = snapshot.runningStepIndex else { return }
        _ = mirroring.advanceRunningStep(expectedIndex: index, startedAt: snapshot.startedAt)
    }

    private func liveTransitionSummary(_ snapshot: WatchWorkoutLiveSnapshot) -> ATHLTHInProgressWorkoutSummaryView? {
        guard let completed = snapshot.recordedLiveRunningSteps,
              let ids = snapshot.liveRunningStepIDs,
              let transitionIndices = snapshot.liveExerciseTransitionIndices,
              let index = snapshot.runningStepIndex, ids.indices.contains(index),
              Set(ids).count == ids.count,
              let seconds = snapshot.runningStepElapsedSeconds,
              let totals = ATHLTHInProgressWorkoutSummaryPolicy.confirmedRunningTotals(
                completed: completed, transitionIndices: Set(transitionIndices),
                currentTransitionIndex: index, currentTransitionSeconds: seconds,
                confirmedElapsed: snapshot.confirmedActiveDuration
              ) else { return nil }
        let transitions = Set(transitionIndices)
        guard let grouped = ATHLTHInProgressWorkoutSummaryPolicy.groupedRunningRows(
            completed: completed, transitionIndices: transitions,
            exercisePauseIndices: Set(snapshot.liveExercisePauseIndices ?? []))
        else { return nil }
        var rows: [ATHLTHInProgressWorkoutSummaryView.Row] = grouped.map { step in
            if step.kind != .exercise {
                return .pause(id: ids[step.index], seconds: step.seconds, ongoing: false,
                    betweenExercises: step.kind == .betweenExercises)
            }
            let pace = ATHLTHRunningPace.average(elapsedSeconds: step.seconds, distanceMeters: step.meters)
            let detail = [
                ATHLTHWorkoutSummaryEngine.durationText(step.seconds),
                ATHLTHWorkoutSummaryEngine.distanceText(step.meters),
                ATHLTHWorkoutSummaryEngine.paceText(pace)
            ].joined(separator: " · ")
            return .exercise(.init(id: ids[step.index], title: step.title,
                symbol: snapshot.kind == .walking ? "figure.walk" : "figure.run",
                detail: detail, openDetails: nil))
        }
        rows.append(.pause(id: ids[index], seconds: seconds, ongoing: true, betweenExercises: true))
        let meters = completed.filter { !transitions.contains($0.index) && $0.phase != "rest" }
            .reduce(0.0) { $0 + $1.distanceMeters }
        let next = snapshot.runningStageSummaries?.filter { $0.index > index }.map(\.title) ?? []
        let canStart = snapshot.state == .running && snapshot.runningNextStepTitle != nil
        let canQueueFree = snapshot.state == .running && snapshot.runningNextStepTitle == nil
        return ATHLTHInProgressWorkoutSummaryView(
            totals: totals, rows: rows,
            metrics: [
                ATHLTHWorkoutSummaryEngine.distanceText(meters),
                ATHLTHWorkoutSummaryEngine.calorieText(snapshot.activeCalories),
                ATHLTHWorkoutSummaryEngine.pulseText(snapshot.averageHeartRate)
            ].filter { $0 != "—" },
            upcoming: next,
            onAdd: {
                if snapshot.kind == .walking { showingAddWalkingPart = true }
                else { showingAddRunningWorkout = true }
            },
            onStartNext: canStart ? {
                _ = mirroring.advanceRunningStep(expectedIndex: index, startedAt: snapshot.startedAt)
            } : nil,
            onFinish: { beginLiveAction(.finish, snapshot: snapshot) },
            onMinimize: { mirroring.minimizeWorkout() },
            freeExerciseTitle: snapshot.kind == .walking
                ? ATHLTHLocalization.choose(english: "Add free walking", norwegian: "Legg til fri gåing")
                : ATHLTHLocalization.choose(english: "Add free running", norwegian: "Legg til fri løping"),
            onAddFreeExercise: canQueueFree ? { _ = mirroring.queueFreeExerciseAfterTransition() } : nil,
            recordingPaused: snapshot.state == .paused,
            onToggleRecordingPause: { toggleMirroredRecordingPause(snapshot) }
        )
    }

    private func isBackgroundFinishing(_ snapshot: WatchWorkoutLiveSnapshot) -> Bool {
        snapshot.universalWorkoutID.map { mirroring.backgroundFinishWorkoutID == $0 } ?? false
    }

    private func beginLiveAction(_ action: LiveAction, snapshot: WatchWorkoutLiveSnapshot) {
        guard mirroring.hasActiveMirroredWorkout, !isBackgroundFinishing(snapshot), let start = snapshot.startedAt,
              snapshot.state == .running || snapshot.state == .paused else { return }
        pendingActionWorkoutStart = start
        pendingLiveAction = action
    }

    private func clearLiveAction() {
        pendingLiveAction = nil
        pendingActionWorkoutStart = nil
    }

    private func isCurrentLiveAction(_ action: LiveAction) -> Bool {
        guard pendingLiveAction == action,
              let start = pendingActionWorkoutStart,
              mirroring.hasActiveMirroredWorkout,
              let snapshot = mirroring.snapshot,
              snapshot.startedAt == start else { return false }
        return snapshot.state == .running || snapshot.state == .paused
    }

    private func addActions(_ snapshot: WatchWorkoutLiveSnapshot) -> [AddAction] {
        switch snapshot.kind {
        case .running:
            var actions: [AddAction] = [.interval]
            if snapshot.treadmillInclinePercent != nil { actions.append(.incline) }
            if snapshot.routeCanReturnToStart == true { actions.append(.returnRoute) }
            return actions
        case .walking: return [.walking]
        case .strength: return strength.activeWorkout != nil ? [.exercise, .workout] : []
        default: return []
        }
    }

    private func selectAddAction(_ action: AddAction) {
        guard isCurrentLiveAction(.add), let snapshot = mirroring.snapshot,
              supportsMirroredAdd(snapshot), snapshot.liveExercisePauseActive != true,
              addActions(snapshot).contains(action) else {
            clearLiveAction()
            return
        }
        clearLiveAction()
        switch action {
        case .interval: showingAddRunningWorkout = true
        case .walking: showingAddWalkingPart = true
        case .exercise: showingStrengthExerciseLibrary = true
        case .workout: showingAddStrengthWorkout = true
        case .incline:
            guard let incline = snapshot.treadmillInclinePercent else { return }
            treadmillInclineDraft = incline
            showingTreadmillInclineEditor = true
        case .returnRoute: _ = mirroring.requestRunBackToStart()
        }
    }

    private func updateScreenAwakeState() {
        ATHLTHWorkoutScreenAwake.set(
            mirroring
                .hasActiveMirroredWorkout &&
                scenePhase == .active,
            reason: "watch-mirrored-workout"
        )
    }

    private func mirroredRouteNextTurnCard(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> some View {
        let offRoute = snapshot.routeCueOffRoute == true
        let cue = ATHLTHLocalization.isNorwegian
            ? snapshot.routeCueNorwegian : snapshot.routeCueEnglish
        let message = cue ?? ATHLTHLocalization.choose(
            english: "Follow the highlighted route.",
            norwegian: "Følg den markerte ruten videre."
        )
        let distance = snapshot.routeCueDistanceMeters.flatMap { meters in
            meters.isFinite && meters >= 0 ? meters : nil
        }
        return ATHLTHUnifiedCard {
            HStack(alignment: .center, spacing: 13) {
                Image(systemName: snapshot.routeCueSymbol ?? "arrow.up")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(
                        offRoute ? Color.orange : ATHLTHPlanDesign.accentInk
                    )
                    .frame(width: 48, height: 48)
                    .background(
                        ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 15)
                    )
                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHLocalization.choose(
                        english: offRoute ? "BACK TO ROUTE" : "NEXT TURN",
                        norwegian: offRoute ? "TILBAKE TIL RUTEN" : "NESTE SVING"
                    ))
                    .font(.caption2.weight(.bold))
                    .tracking(1.3)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Text(message)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 3)
                if let distance {
                    Text(distance < 1000
                        ? String(format: "%.0f m", distance)
                        : String(format: "%.1f km", distance / 1000))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(
                            offRoute ? Color.orange : ATHLTHPlanDesign.accentInk
                        )
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func liveGhostRaceCard(
        _ snapshot:
            WatchWorkoutLiveSnapshot
    ) -> some View {
        if let session =
                realtime
                    .selectedLiveGhostSession {
            let comparison =
                realtime
                    .liveGhostComparison(
                        ownDistanceMeters:
                            snapshot
                                .distanceMeters,
                        ownElapsedSeconds:
                            snapshot
                                .elapsedTime,
                        ownRouteKey:
                            snapshot
                                .routeComparisonID,
                        ownRouteProgressPercent:
                            snapshot
                                .routeProgressPercent,
                        ownRouteDeviationMeters:
                            snapshot
                                .routeDeviationMeters
                    )

            ATHLTHUnifiedCard {
                VStack(
                    alignment: .leading,
                    spacing: 14
                ) {
                    HStack {
                        VStack(
                            alignment: .leading,
                            spacing: 3
                        ) {
                            Text("LIVE GHOST")
                                .font(
                                    .caption2
                                        .weight(.bold)
                                )
                                .tracking(1.5)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .vitality
                                )

                            Text(
                                liveGhostOpponentName(
                                    session
                                )
                            )
                            .font(
                                .headline
                            )
                        }

                        Spacer()

                        Circle()
                            .fill(
                                Color.green
                            )
                            .frame(
                                width: 9,
                                height: 9
                            )

                        Text("LIVE")
                            .font(
                                .caption2
                                    .weight(.bold)
                            )
                            .foregroundStyle(
                                Color.green
                            )
                    }

                    if let comparison {
                        HStack(
                            alignment: .firstTextBaseline
                        ) {
                            VStack(
                                alignment: .leading,
                                spacing: 3
                            ) {
                                Text(
                                    comparison
                                        .userIsAhead
                                        ? ATHLTHLocalization.choose(english: "YOU ARE AHEAD", norwegian: "DU LEDER")
                                        : ATHLTHLocalization.choose(english: "GHOST IS AHEAD", norwegian: "GHOST LEDER")
                                )
                                .font(
                                    .caption
                                        .weight(.semibold)
                                )
                                .foregroundStyle(
                                    comparison
                                        .userIsAhead
                                        ? ATHLTHTheme
                                            .vitality
                                        : Color.orange
                                )

                                Text(
                                    signedDistanceText(
                                        comparison
                                            .signedDistanceMeters
                                    )
                                )
                                .font(
                                    .system(
                                        size: 34,
                                        weight: .bold,
                                        design:
                                            .rounded
                                    )
                                )
                                .monospacedDigit()
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .primaryText
                                )
                            }

                            Spacer()

                            if let seconds =
                                comparison
                                    .estimatedTimeDeltaSeconds {
                                VStack(
                                    alignment: .trailing,
                                    spacing: 3
                                ) {
                                    Text("EST. GAP")
                                        .font(
                                            .caption2
                                                .weight(
                                                    .semibold
                                                )
                                        )
                                        .foregroundStyle(
                                            .secondary
                                        )

                                    Text(
                                        signedTimeText(
                                            seconds
                                        )
                                    )
                                    .font(
                                        .title3
                                            .weight(.bold)
                                            .monospacedDigit()
                                    )

                                    Text("approx.")
                                        .font(.caption2)
                                        .foregroundStyle(
                                            .secondary
                                        )
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            Label(
                                comparison
                                    .isRouteAware
                                    ? ATHLTHLocalization.choose(english: "Route matched", norwegian: "Ruten stemmer")
                                    : String(
                                        format:
                                            "%.2f km",
                                        comparison
                                            .opponentDistanceMeters /
                                            1_000
                                    ),
                                systemImage:
                                    comparison
                                        .isRouteAware
                                        ? "point.topleft.down.to.point.bottomright.curvepath"
                                        : "figure.run"
                            )

                            Label(
                                liveGhostFreshness(
                                    comparison
                                        .updatedAt
                                ),
                                systemImage:
                                    "clock"
                            )

                            if comparison
                                .isRouteAware,
                               let own =
                                comparison
                                    .ownRouteProgressPercent,
                               let opponent =
                                comparison
                                    .opponentRouteProgressPercent {
                                Text(
                                    String(
                                        format:
                                            "%.1f%% / %.1f%%",
                                        own,
                                        opponent
                                    )
                                )
                                .monospacedDigit()
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                    } else {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)

                            Text(
                                "Waiting for the runner's next live position…"
                            )
                            .font(.caption)
                            .foregroundStyle(
                                .secondary
                            )
                        }
                    }

                    HStack(spacing: 12) {
                        NavigationLink {
                            ATHLTHLiveWorkoutMapView(
                                session: session
                            )
                        } label: {
                            Label(
                                "Live map",
                                systemImage:
                                    "map.fill"
                            )
                            .font(
                                .caption
                                    .weight(.semibold)
                            )
                            .frame(
                                maxWidth:
                                    .infinity
                            )
                        }
                        .buttonStyle(.bordered)

                        Button {
                            realtime
                                .selectLiveGhost(
                                    nil
                                )
                        } label: {
                            Label(
                                "Stop Ghost",
                                systemImage:
                                    "xmark.circle"
                            )
                            .font(
                                .caption
                                    .weight(.semibold)
                            )
                            .frame(
                                maxWidth:
                                    .infinity
                            )
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func liveGhostOpponentName(
        _ session:
            ATHLTHLiveWorkoutSession
    ) -> String {
        social.visibleProfiles
            .first {
                $0.userID ==
                    session.ownerID
            }?
            .resolvedName ??
        social.following
            .first {
                $0.userID ==
                    session.ownerID
            }?
            .resolvedName ??
        session.title
    }

    private func signedDistanceText(
        _ meters: Double
    ) -> String {
        let prefix =
            meters >= 0 ? "+" : "−"
        return String(
            format:
                "%@%.0f m",
            prefix,
            abs(meters)
        )
    }

    private func signedTimeText(
        _ seconds: TimeInterval
    ) -> String {
        let prefix =
            seconds >= 0 ? "+" : "−"
        let absolute =
            abs(seconds)

        if absolute >= 60 {
            let total =
                Int(
                    absolute.rounded()
                )
            return String(
                format:
                    "%@%d:%02d",
                prefix,
                total / 60,
                total % 60
            )
        }

        return String(
            format:
                "%@%.0f s",
            prefix,
            absolute
        )
    }

    private func liveGhostFreshness(
        _ date: Date
    ) -> String {
        let seconds =
            max(
                Int(
                    Date()
                        .timeIntervalSince(
                            date
                        )
                        .rounded()
                ),
                0
            )

        return seconds < 5
            ? ATHLTHLocalization.choose(english: "Now", norwegian: "Nå")
            : ATHLTHLocalization.choose(english: "\(seconds)s ago", norwegian: "\(seconds) s siden")
    }

    private func supportsMirroredAdd(_ snapshot: WatchWorkoutLiveSnapshot) -> Bool {
        snapshot.state == .running &&
            (ATHLTHRunningWorkoutAppendPolicy.supportsLiveAppend(snapshot.kind) ||
             (snapshot.kind == .strength && strength.activeWorkout != nil))
    }

    private func mirroredTopSummary(_ snapshot: WatchWorkoutLiveSnapshot) -> String {
        if snapshot.kind == .strength {
            if let workout = strength.activeWorkout {
                let exercises = workout.exercises.count
                let sets = workout.totalCompletedSets
                return ATHLTHLocalization.choose(
                    english: "\(exercises) exercises · \(sets) sets",
                    norwegian: "\(exercises) øvelser · \(sets) sett"
                )
            }
            if let name = snapshot.strengthExerciseName, !name.isEmpty {
                return name
            }
        }
        if snapshot.kind == .running,
           let index = snapshot.runningIntervalOrdinal,
           let count = snapshot.runningIntervalTotal,
           count > 0 {
            return ATHLTHLocalization.choose(
                english: "Interval \(index) of \(count)",
                norwegian: "Drag \(index) av \(count)"
            )
        }
        let elapsed = max(0, Int(snapshot.elapsedTime))
        let clock = elapsed >= 3600
            ? String(format: "%d:%02d:%02d",
                     elapsed / 3600, (elapsed % 3600) / 60, elapsed % 60)
            : String(format: "%02d:%02d", elapsed / 60, elapsed % 60)
        if snapshot.kind == .running || snapshot.kind == .walking {
            let kilometers = max(snapshot.distanceMeters, 0) / 1_000
            let distance = String(format: "%.2f", kilometers)
                .replacingOccurrences(of: ".", with:
                    ATHLTHLocalization.isNorwegian ? "," : ".")
            return "\(clock) · \(distance) km"
        }
        return clock
    }

    @ViewBuilder
    private func runningDashboard(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> some View {
        let hierarchy = ATHLTHPhoneLiveHierarchyResolver.resolve(
            kind: snapshot.kind
        )
        let walkFirst = hierarchy.primary == .distance
        let freshPace = ATHLTHCoachSensorFreshness.validPace(
            snapshot.currentPaceSecondsPerKilometer,
            sampledAt: snapshot.coachPaceSampleAt
        )
        let currentPace = freshPace
            ? snapshot.currentPaceSecondsPerKilometer : nil
        let averagePace = averageRunningPaceText(snapshot)
        let averagePaceLine = ATHLTHLocalization.choose(
            english: currentFreeExercise(snapshot) == nil ? "Workout average" : "Exercise average",
            norwegian: currentFreeExercise(snapshot) == nil ? "Snittempo økten" : "Snittempo øvelsen"
        ) + " · " + (averagePace == "—" ? averagePace : averagePace + " /km")
        let hasIntervalHero = snapshot.runningStepTitle != nil &&
            ((snapshot.runningStepCount ?? 0) > 1 ||
             snapshot.runningStepRemainingSeconds != nil ||
             snapshot.runningStepRemainingMeters != nil ||
             snapshot.runningAwaitingMainStart == true)
        // Never substitute whole-workout average for "current pace".
        let paceLabel = ATHLTHLocalization.choose(
            english: "CURRENT PACE", norwegian: "TEMPO NÅ")
        // Apple Watch's treadmill "current" pace can be a cumulative
        // average. Prefer measured last-30-second distance deltas indoors.
        let livePace = snapshot.treadmillInclinePercent != nil
            ? rollingPaceSeconds
            : (currentPace ?? rollingPaceSeconds)
        let paceValue = snapshot.liveExercisePauseActive == true ? "—" : (livePace.map(paceText) ?? "—")
        let exercise = currentFreeExercise(snapshot)
        let distance = exercise?.meters ?? (snapshot.distanceMeters.isFinite
            ? max(snapshot.distanceMeters, 0) : 0)

        return VStack(spacing: 12) {
            if snapshot.liveExercisePauseActive == true {
                ATHLTHUnifiedCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(ATHLTHLocalization.choose(english: "Exercise paused", norwegian: "Øvelsen er pauset"),
                              systemImage: "pause.fill")
                            .font(.headline)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                        Text(ATHLTHWorkoutSummaryEngine.durationText(snapshot.runningStepElapsedSeconds ?? 0))
                            .font(.system(size: 44, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        if let exercise {
                            Text([
                                ATHLTHWorkoutSummaryEngine.durationText(exercise.seconds),
                                ATHLTHWorkoutSummaryEngine.distanceText(exercise.meters),
                                ATHLTHWorkoutSummaryEngine.paceText(ATHLTHRunningPace.average(
                                    elapsedSeconds: exercise.seconds, distanceMeters: exercise.meters))
                            ].joined(separator: " · "))
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(ATHLTHTrainDesign.ink)
                        }
                        Text(ATHLTHLocalization.choose(english: "Workout time continues", norwegian: "Total økttid fortsetter"))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if hasIntervalHero {
                ATHLTHMirroredRunIntervalHero(snapshot: snapshot)
                    .id(snapshot.runningStepIndex)
                    .animation(.easeInOut(duration: 0.28),
                               value: snapshot.runningStepIndex)
            } else {
            ATHLTHUnifiedCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(
                            walkFirst
                                ? ATHLTHLocalization.choose(
                                    english: "WALKING", norwegian: "GÅTUR"
                                  )
                                : ATHLTHLocalization.choose(
                                    english: "RUNNING", norwegian: "LØPING"
                                  ),
                            systemImage: walkFirst ? "figure.walk" : "figure.run"
                        )
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)

                        Spacer(minLength: 5)

                        Label(
                            statusTitle(snapshot.state),
                            systemImage: statusIcon(snapshot.state)
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(statusColor(snapshot.state))
                    }

                    if let step = snapshot.runningStepTitle,
                       !step.isEmpty {
                        HStack(spacing: 7) {
                            Image(systemName: "timer")
                                .foregroundStyle(ATHLTHTheme.accent)
                            Text(step)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if let index = snapshot.runningStepIndex,
                               let count = snapshot.runningStepCount,
                               count > 1 {
                                Text("\(min(max(index + 1, 1), count))/\(count)")
                                    .monospacedDigit()
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)

                        if snapshot.runningAwaitingMainStart == true {
                            Label(ATHLTHLocalization.choose(
                                english: "Ready for main section",
                                norwegian: "Klar for hoveddel"
                            ), systemImage: "figure.run.circle.fill")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                        } else if let remaining = snapshot.runningStepRemainingSeconds,
                           remaining.isFinite {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(durationText(remaining))
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                Text(ATHLTHLocalization.choose(
                                    english: "remaining", norwegian: "igjen"
                                ))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                        }

                        if (snapshot.runningStepRemainingSeconds != nil || snapshot.runningStepRemainingMeters != nil),
                           let progress = snapshot.runningStepProgress,
                           progress.isFinite {
                            Text(ATHLTHLocalization.choose(
                                english: "CURRENT PHASE", norwegian: "AKTIV DEL"
                            ))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            ProgressView(value: min(max(progress, 0), 1))
                                .tint(ATHLTHTheme.accent)
                        }
                        if (snapshot.runningStepCount ?? 0) > 1,
                           let overall = snapshot.runningOverallProgress,
                           overall.isFinite {
                            Text(ATHLTHLocalization.choose(
                                english: "FULL WORKOUT", norwegian: "HELE ØKTEN"
                            ))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            ProgressView(value: min(max(overall, 0), 1))
                                .tint(ATHLTHTheme.accentDeep)
                        }
                        if let target = snapshot.runningStepTargetPaceSecondsPerKilometer,
                           target.isFinite, target > 0 {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Target pace", norwegian: "Måltempo"
                                ) + " · " + durationText(target) + "/km",
                                systemImage: "speedometer"
                            )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                        }
                        if let incline = snapshot.runningStepTargetTreadmillInclinePercent,
                           incline.isFinite {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Planned incline", norwegian: "Planlagt stigning"
                                ) + " · " + String(format: "%.1f %%", incline),
                                systemImage: "mountain.2"
                            )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    }

                    Text(
                        walkFirst
                            ? ATHLTHLocalization.choose(
                                english: "DISTANCE", norwegian: "DISTANSE"
                              )
                            : paceLabel
                    )
                    .font(.caption.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(ATHLTHTheme.mutedText)

                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(
                            walkFirst
                                ? String(format: "%.2f", distance / 1_000)
                                : paceValue
                        )
                        .font(.system(size: 67, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.55)
                        .lineLimit(1)
                        .foregroundStyle(ATHLTHTheme.primaryText)

                        Text(walkFirst ? "km" : "/km")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }

                    if walkFirst {
                        Text(mirroring.connectionText)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .lineLimit(1)
                    } else {
                        Text(averagePaceLine)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .accessibilityIdentifier("athlth-mirrored-average-pace")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }

            }

            if snapshot.routeTitle != nil || snapshot.routeCueEnglish != nil {
                ATHLTHUnifiedCard {
                    HStack(spacing: 12) {
                        Image(systemName: snapshot.routeCueSymbol ?? "arrow.up")
                            .font(.system(size: 27, weight: .semibold))
                            .foregroundStyle(
                                snapshot.routeCueOffRoute == true
                                    ? Color.orange : ATHLTHPlanDesign.accentInk
                            )
                            .frame(width: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(snapshot.routeCueOffRoute == true
                                ? ATHLTHLocalization.choose(
                                    english: "BACK TO ROUTE",
                                    norwegian: "TILBAKE TIL RUTEN"
                                  )
                                : ATHLTHLocalization.choose(
                                    english: "NEXT TURN",
                                    norwegian: "NESTE SVING"
                                  ))
                                .font(.caption2.weight(.bold))
                                .tracking(1)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)

                            Text(
                                ATHLTHLocalization.isNorwegian
                                    ? (snapshot.routeCueNorwegian ??
                                        "Følg den markerte ruten.")
                                    : (snapshot.routeCueEnglish ??
                                        ATHLTHLocalization.choose(english: "Follow the highlighted route.", norwegian: "Følg den markerte ruten."))
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)

                            if let distance = snapshot.routeCueDistanceMeters {
                                Text(String(format: "%.0f m", distance))
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }

            if snapshot.routeCanReturnToStart == true {
                Button {
                    _ = mirroring.requestRunBackToStart()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Continue running back to start",
                            norwegian: "Fortsett å løpe tilbake til start"
                        ),
                        systemImage: "arrow.uturn.backward"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 49)
                    .background(
                        ATHLTHPlanDesign.accentInk,
                        in: RoundedRectangle(cornerRadius: 15)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Keeps the Watch workout running and reverses route guidance",
                    norwegian: "Beholder Watch-økten og snur navigasjonen tilbake"
                ))
            }

            HStack(spacing: 10) {
                runningMetric(
                    title: walkFirst ? paceLabel : ATHLTHLocalization.choose(
                        english: "DISTANCE", norwegian: "DISTANSE"
                    ),
                    value: walkFirst
                        ? paceValue : String(format: "%.2f", distance / 1_000),
                    unit: walkFirst ? "/km" : "km",
                    detail: walkFirst ? averagePaceLine : nil
                )

                ATHLTHUnifiedCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ATHLTHLocalization.choose(
                            english: "ELAPSED", norwegian: "TID"
                        ))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(durationText(displayedElapsedTime(
                                snapshot: snapshot, now: context.date
                            )))
                            .font(.system(size: 31, weight: .bold,
                                          design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        }

                        Text(ATHLTHLocalization.choose(
                            english: "Workout time", norwegian: "Økttid"
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 92,
                           alignment: .leading)
                }
            }

            // Intervals have their own hero. Keep whole-workout average
            // visible without adding another full-height metric card.
            if hasIntervalHero && !walkFirst {
                Text(averagePaceLine)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                    .accessibilityIdentifier("athlth-mirrored-average-pace")
            }

            if let incline = snapshot.treadmillInclinePercent {
                HStack(spacing: 10) {
                    if snapshot.kind == .running {
                        Button {
                            showingBeltSpeedEditor = true
                        } label: {
                            runningMetric(
                                title: ATHLTHLocalization.choose(
                                    english: "BELT SPEED", norwegian: "MØLLEFART"),
                                value: snapshot.manualBeltSpeedKilometersPerHour.map {
                                    String(format: "%.1f", $0)
                                } ?? ATHLTHLocalization.choose(
                                    english: "Choose", norwegian: "Velg"),
                                unit: ATHLTHLocalization.choose(english: "km/h", norwegian: "km/t")
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        treadmillInclineDraft = incline
                        showingTreadmillInclineEditor = true
                    } label: {
                        runningMetric(
                            title: ATHLTHLocalization.choose(
                                english: "INCLINE", norwegian: "STIGNING"
                            ),
                            value: String(format: "%.1f", incline),
                            unit: "%"
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(
                        ATHLTHLocalization.choose(
                            english: "Adjust treadmill incline",
                            norwegian: "Juster stigning"
                        )
                    )
                }
            }

            // The zone gauge already shows the current measured pulse.
            // Do not duplicate it in a separate metric card.
            ATHLTHRunningPulseZoneGauge(
                heartRateBPM: ATHLTHCoachSensorFreshness.validDisplayHeartRate(
                    snapshot.heartRate,
                    sampledAt: snapshot.coachHeartRateSampleAt
                ) ? snapshot.heartRate : nil,
                maximumHeartRateBPM:
                    snapshot.coachResolvedMaximumHeartRateBPM ??
                    ATHLTHHeartRateZones.resolvedMaximumBPM(
                        configured: appSession.onboardingProfile?.maximumHeartRateBPM,
                        dateOfBirth: appSession.onboardingProfile?.dateOfBirth,
                        usesFemaleEstimate: appSession.onboardingProfile?.healthSex == .female
                    ),
                targetHeartRateZone: snapshot.runningStepTargetHeartRateZone ??
                    snapshot.heartRateTargetZone,
                targetMinimumBPM: snapshot.heartRateTargetMinimumBPM,
                targetMaximumBPM: snapshot.heartRateTargetMaximumBPM,
                compact: true,
                appleLiveHeartRateZones: snapshot.appleLiveHeartRateZones.flatMap(ATHLTHRecordedHeartRateZones.validated)
            )
            .accessibilityIdentifier("athlth-watch-mirrored-running-pulse-zone")

            if snapshot.runningManualAdvanceRequired == true,
               snapshot.state == .running,
               snapshot.runningNextStepTitle?.isEmpty == false || snapshot.runningAwaitingMainStart == true || snapshot.runningRouteWarmup == true,
               let stepIndex = snapshot.runningStepIndex {
                Button {
                    mirroring.advanceRunningStep(
                        expectedIndex: stepIndex, startedAt: snapshot.startedAt,
                        startMain: snapshot.runningAwaitingMainStart == true
                    )
                } label: {
                    Label(
                        (snapshot.runningAwaitingMainStart == true ||
                         snapshot.runningRouteWarmup == true)
                            ? ATHLTHLocalization.choose(
                                english: "Start main section", norwegian: "Start hoveddel"
                              )
                            : snapshot.runningStepPhase == "warmup"
                            ? ATHLTHLocalization.choose(
                                english: "End warm-up", norwegian: "Avslutt oppvarming"
                              )
                            : snapshot.runningStepPhase == "cooldown"
                            ? ATHLTHLocalization.choose(
                                english: "End cool-down", norwegian: "Avslutt nedjogging"
                              )
                            : ATHLTHLocalization.choose(
                                english: "Next phase", norwegian: "Neste del"
                              ),
                        systemImage: "arrow.right.circle.fill"
                    )
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
            }

            if let next = snapshot.runningNextStepTitle, !next.isEmpty {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Next: \(next)", norwegian: "Neste: \(next)"
                    ),
                    systemImage: "arrow.forward.circle"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func mirroredOtherSportHeader(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> some View {
        if let category = snapshot.sportCategory, snapshot.kind == .other {
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                let delayed = snapshot.state == .running &&
                    !ATHLTHPhoneMirroredClock.isFresh(snapshotAt: snapshot.capturedAt, now: tick.date)
                ATHLTHSportTimerPanel(
                    category: category,
                    elapsedText: durationText(displayedElapsedTime(snapshot: snapshot, now: tick.date)),
                    status: delayed ? ATHLTHLocalization.choose(english: "Delayed", norwegian: "Forsinket") : statusTitle(snapshot.state),
                    paused: delayed || snapshot.state == .paused
                )
            }
        } else if snapshot.kind != .strength {
            let measuredCycling =
                ATHLTHOtherSportLiveResolver.resolve(
                    kind: snapshot.kind,
                    distanceMeters: snapshot.distanceMeters
                ) == .measuredDistance

            ATHLTHUnifiedCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 9) {
                        Label(
                            snapshot.kind.title,
                            systemImage: snapshot.kind.systemImage
                        )
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)

                        Spacer(minLength: 0)

                        TimelineView(.periodic(from: .now, by: 5)) { tick in
                            let delayed = snapshot.state == .running &&
                                !ATHLTHPhoneMirroredClock.isFresh(
                                    snapshotAt: snapshot.capturedAt,
                                    now: tick.date
                                )
                            Label(
                                delayed
                                    ? ATHLTHLocalization.choose(
                                        english: "Delayed",
                                        norwegian: "Forsinket"
                                      )
                                    : statusTitle(snapshot.state),
                                systemImage: delayed
                                    ? "wifi.exclamationmark"
                                    : statusIcon(snapshot.state)
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(
                                delayed
                                    ? Color.orange
                                    : statusColor(snapshot.state)
                            )
                            .lineLimit(1)
                        }
                    }

                    if !measuredCycling {
                        Text(ATHLTHLocalization.choose(
                            english: "WORKOUT TIME", norwegian: "ØKTTID"
                        ))
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        TimelineView(.periodic(from: .now, by: 1)) { tick in
                            Text(durationText(displayedElapsedTime(
                                snapshot: snapshot, now: tick.date
                            )))
                            .font(.system(size: 62, weight: .bold,
                                          design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.60)
                            .foregroundStyle(ATHLTHTheme.primaryText)
                        }

                        Text(otherSportSubtitle(snapshot.kind))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    } else {
                        Text(otherSportSubtitle(snapshot.kind))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func otherSportSubtitle(_ kind: WatchWorkoutKind) -> String {
        switch kind {
        case .hiit:
            return ATHLTHLocalization.choose(
                english: "High-intensity session",
                norwegian: "Høyintensiv økt"
            )
        case .functional:
            return ATHLTHLocalization.choose(
                english: "Functional training",
                norwegian: "Funksjonell trening"
            )
        case .rowing:
            return ATHLTHLocalization.choose(
                english: "Rowing workout",
                norwegian: "Roøkt"
            )
        case .stairClimbing:
            return ATHLTHLocalization.choose(
                english: "Stair climbing",
                norwegian: "Trappetrening"
            )
        case .yoga:
            return ATHLTHLocalization.choose(
                english: "Yoga session", norwegian: "Yogaøkt"
            )
        case .cycling:
            return ATHLTHLocalization.choose(
                english: "Cycling workout", norwegian: "Sykkeløkt"
            )
        case .other, .running, .walking, .strength:
            return ATHLTHLocalization.choose(
                english: "Workout", norwegian: "Treningsøkt"
            )
        }
    }

    private func mirroredCyclingDistance(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(ATHLTHLocalization.choose(
                    english: "RECORDED DISTANCE",
                    norwegian: "MÅLT DISTANSE"
                ))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(String(
                        format: "%.2f",
                        max(snapshot.distanceMeters, 0) / 1_000
                    ))
                        .font(.system(size: 62, weight: .bold,
                                      design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.60)
                    Text("km")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Label(
                        durationText(displayedElapsedTime(
                            snapshot: snapshot, now: timeline.date
                        )),
                        systemImage: "clock"
                    )
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func mirroredStrengthSummary(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> some View {
        if let exercise = snapshot.strengthExerciseName {
            ATHLTHUnifiedCard {
                VStack(alignment: .leading, spacing: 9) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "CURRENT EXERCISE",
                            norwegian: "AKTUELL ØVELSE"
                        ),
                        systemImage: "dumbbell.fill"
                    )
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)

                    Text(exercise)
                        .font(.title2.weight(.bold))
                        .lineLimit(2)

                    if snapshot.state == .running {
                        TimelineView(.periodic(from: .now, by: 5)) { timeline in
                            if !ATHLTHPhoneMirroredClock.isFresh(
                                snapshotAt: snapshot.capturedAt,
                                now: timeline.date
                            ) {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Watch data delayed",
                                        norwegian: "Klokkedata forsinket"
                                    ),
                                    systemImage: "wifi.exclamationmark"
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                            }
                        }
                    }

                    if let ends = snapshot.strengthRestEndsAt {
                        TimelineView(.periodic(from: .now, by: 1)) { timeline in
                            let remaining = max(ends.timeIntervalSince(timeline.date), 0)
                            Text(remaining > 0
                                ? durationText(remaining)
                                : ATHLTHLocalization.choose(
                                    english: "READY", norwegian: "KLAR"
                                  ))
                                .font(.system(size: 44, weight: .bold,
                                              design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ATHLTHTheme.primaryText)
                        }
                    } else if let reps = snapshot.strengthReps {
                        Text("\(reps) reps")
                            .font(.system(size: 43, weight: .bold,
                                          design: .rounded))
                            .monospacedDigit()
                    }

                    HStack {
                        if let index = snapshot.strengthSetIndex,
                           let count = snapshot.strengthSetCount,
                           count > 0 {
                            Text(ATHLTHLocalization.choose(
                                english: "Set \(min(max(index + 1, 1), count)) of \(count)",
                                norwegian: "Sett \(min(max(index + 1, 1), count)) av \(count)"
                            ))
                        }
                        Spacer(minLength: 0)
                        if let weight = snapshot.strengthWeightKilograms {
                            Text(String(format: "%.1f kg", weight))
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func runningMetric(
        title: String,
        value: String,
        unit: String,
        detail: String? = nil
    ) -> some View {
        ATHLTHUnifiedCard {
            VStack(
                alignment: .leading,
                spacing: 6
            ) {
                Text(title)
                    .font(
                        .caption2
                            .weight(.bold)
                    )
                    .tracking(1.15)
                    .foregroundStyle(
                        .secondary
                    )

                Spacer(
                    minLength: 3
                )

                Text(value)
                    .font(
                        .system(
                            size: 31,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .monospacedDigit()
                    .minimumScaleFactor(
                        0.65
                    )
                    .lineLimit(1)

                Text(unit)
                    .font(
                        .caption
                            .weight(
                                .semibold
                            )
                    )
                    .foregroundStyle(
                        .secondary
                    )

                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .monospacedDigit()
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .accessibilityIdentifier("athlth-mirrored-average-pace")
                }
            }
            .frame(
                maxWidth: .infinity,
                minHeight: 92,
                alignment: .leading
            )
        }
    }


    /// 15–30-second rolling pace derived from measured Watch distance deltas.
    /// Paused samples and stale/implausible jumps never change the live value.
    private func updateRollingPace(with snapshot: WatchWorkoutLiveSnapshot) {
        guard snapshot.kind == .running || snapshot.kind == .walking else { return }
        if paceWorkoutStart != snapshot.startedAt {
            paceWorkoutStart = snapshot.startedAt
            paceSamples = []
            rollingPaceSeconds = nil
        }
        guard snapshot.state == .running,
              snapshot.elapsedTime.isFinite,
              snapshot.distanceMeters.isFinite, snapshot.distanceMeters >= 0
        else { return }
        let sample = (elapsed: snapshot.elapsedTime, distance: snapshot.distanceMeters)
        if let prev = paceSamples.last {
            guard sample.elapsed > prev.elapsed && sample.distance >= prev.distance else { return }
        }
        paceSamples.append(sample)
        paceSamples = paceSamples.filter { sample.elapsed - $0.elapsed <= 30 }
        guard let first = paceSamples.first,
              sample.elapsed - first.elapsed >= 8,
              sample.distance - first.distance >= 12
        else { return }
        let meters = sample.distance - first.distance
        let seconds = sample.elapsed - first.elapsed
        let pace = seconds * 1000 / meters
        if pace.isFinite, (120...1800).contains(pace) {
            rollingPaceSeconds = pace
        }
    }

    private var mirroredSpotifyBar: some View {
        ATHLTHLiveSpotifyExpandedBar()
    }

    private func currentFreeExercise(_ snapshot: WatchWorkoutLiveSnapshot) -> ATHLTHInProgressWorkoutSummaryPolicy.RunningRow? {
        guard snapshot.liveExercisePauseActive == true || snapshot.runningStepPhase == "free",
              let index = snapshot.runningStepIndex,
              let completed = snapshot.recordedLiveRunningSteps,
              let pauses = snapshot.liveExercisePauseIndices,
              !pauses.isEmpty || !(snapshot.liveExerciseTransitionIndices ?? []).isEmpty else { return nil }
        return ATHLTHInProgressWorkoutSummaryPolicy.currentFreeExercise(
            completed: completed,
            transitionIndices: Set(snapshot.liveExerciseTransitionIndices ?? []),
            exercisePauseIndices: Set(pauses),
            currentIndex: index, currentIsPaused: snapshot.liveExercisePauseActive == true,
            currentSeconds: snapshot.runningStepElapsedSeconds,
            currentMeters: snapshot.liveRunningStepDistanceMeters)
    }

    private func averageRunningPaceText(
        _ snapshot:
            WatchWorkoutLiveSnapshot
    ) -> String {
        let exercise = currentFreeExercise(snapshot)
        guard let pace = ATHLTHRunningPace.average(
            elapsedSeconds: exercise?.seconds ?? snapshot.elapsedTime,
            distanceMeters: exercise?.meters ?? snapshot.distanceMeters
        ) else { return "—" }

        return paceText(pace)
    }

    private func paceText(
        _ seconds:
            TimeInterval
    ) -> String {
        let total =
            max(
                Int(
                    seconds.rounded()
                ),
                0
            )
        return String(
            format: "%d:%02d",
            total / 60,
            total % 60
        )
    }

    @ViewBuilder
    private func timer(_ snapshot: WatchWorkoutLiveSnapshot) -> some View {
        ATHLTHUnifiedCard {
            VStack(spacing: 6) {
                Text(ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(
                        durationText(
                            displayedElapsedTime(
                                snapshot: snapshot,
                                now: context.date
                            )
                        )
                    )
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private func metricCard(
        title: String,
        value: String,
        unit: String,
        icon: String
    ) -> some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(ATHLTHTheme.accent)

                Text(value)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text(unit)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func controls(_ snapshot: WatchWorkoutLiveSnapshot) -> some View {
        if snapshot.state == .completed || snapshot.state == .failed {
            Button {
                mirroring.dismissSummary()
                if ghostRace.reference != nil {
                    ghostRace.dismissResult()
                }
            } label: {
                Label(
                    ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"),
                    systemImage: "checkmark"
                )
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.accent)
        } else if snapshot.liveExercisePauseActive == true && snapshot.state == .running {
            Button {
                resumeLegacyExercisePause(snapshot)
            } label: {
                Label(ATHLTHLocalization.choose(english: "Resume exercise", norwegian: "Fortsett øvelsen"),
                      systemImage: "play.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHTheme.premiumGoldSoft, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-mirrored-resume-exercise")
        } else if snapshot.supportsLiveExerciseTransition == true && snapshot.state == .running {
            Button {
                _ = mirroring.beginLiveExerciseTransition()
            } label: {
                Label(ATHLTHLocalization.choose(english: "Go to summary", norwegian: "Gå til sammendrag"),
                      systemImage: "arrow.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHTheme.premiumGoldSoft, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-mirrored-go-to-summary")
        } else if (snapshot.kind == .running || snapshot.kind == .walking),
                  snapshot.state == .running || snapshot.state == .paused {
            // Planned or otherwise non-editable sessions cannot enter the
            // open transition. Use the existing finish-review sheet instead.
            Button {
                beginLiveAction(.finish, snapshot: snapshot)
            } label: {
                Label(ATHLTHLocalization.choose(english: "Go to summary", norwegian: "Gå til sammendrag"),
                      systemImage: "arrow.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHTheme.premiumGoldSoft, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-mirrored-go-to-summary")
        } else {
            Button {
                toggleMirroredRecordingPause(snapshot)
            } label: {
                Label(
                    snapshot.state == .paused
                        ? ATHLTHLocalization.choose(
                            english: "Resume entire workout",
                            norwegian: "Fortsett hele økten"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Pause entire workout",
                            norwegian: "Pause hele økten"
                        ),
                    systemImage: snapshot.state == .paused
                        ? "play.fill" : "pause.fill"
                )
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(
                    ATHLTHTheme.premiumGoldSoft,
                    in: Capsule()
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(snapshot.state == .preparing || snapshot.state == .ending || isBackgroundFinishing(snapshot))
            .accessibilityIdentifier("athlth-mirrored-full-width-pause")
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "This pauses Apple Health, not rest between sets or intervals.",
                norwegian: "Pauser Apple Health-økten, ikke hvile mellom sett eller intervaller."
            ))
        }
    }

    private func displayedElapsedTime(
        snapshot: WatchWorkoutLiveSnapshot,
        now: Date
    ) -> TimeInterval {
        guard snapshot.state == .running else {
            return snapshot.elapsedTime
        }

        return max(
            snapshot.elapsedTime,
            snapshot.elapsedTime + now.timeIntervalSince(snapshot.capturedAt)
        )
    }

    private func durationText(_ duration: TimeInterval) -> String {
        let total = max(0, Int(duration.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60

        if hours > 0 {
            return String(
                format: "%d:%02d:%02d",
                hours,
                minutes,
                seconds
            )
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func statusTitle(
        _ state: WatchWorkoutMirrorState
    ) -> String {
        switch state {
        case .preparing: return "Starting"
        case .running: return "Live"
        case .paused: return "Paused"
        case .ending: return "Saving"
        case .completed: return ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført")
        case .failed: return ATHLTHLocalization.choose(english: "Error", norwegian: "Feil")
        }
    }

    private func statusIcon(
        _ state: WatchWorkoutMirrorState
    ) -> String {
        switch state {
        case .preparing: return "hourglass"
        case .running: return "waveform.path.ecg"
        case .paused: return "pause.circle.fill"
        case .ending: return "arrow.triangle.2.circlepath"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private func statusColor(
        _ state: WatchWorkoutMirrorState
    ) -> Color {
        switch state {
        case .running, .completed:
            return ATHLTHTheme.accent
        case .paused, .preparing, .ending:
            return .orange
        case .failed:
            return .red
        }
    }
    @MainActor
    private func syncLivePosition() async {
        guard let snapshot =
                mirroring.snapshot
        else {
            return
        }

        if snapshot.state == .completed ||
            snapshot.state == .failed {
            if realtime.currentSession != nil {
                await realtime
                    .leaveCurrentLiveWorkout()
            }
            return
        }

        guard snapshot.state == .running ||
                snapshot.state == .paused
        else {
            return
        }

        if realtime.currentSession == nil {
            guard social.privacy?
                    .shareLiveWorkoutLocation ==
                    true
            else {
                return
            }

            let activity: String
            switch snapshot.kind {
            case .walking:
                activity = "walking"
            case .cycling:
                activity = "cycling"
            case .running:
                activity = "running"
            default:
                return
            }

            let visibility =
                ATHLTHLiveWorkoutVisibility(
                    rawValue:
                        social.privacy?
                            .liveLocationVisibility ??
                        "followers"
                ) ?? .followers

            _ = await realtime
                .beginLiveWorkout(
                    title:
                        snapshot.routeTitle ??
                        snapshot.kind.title,
                    activity: activity,
                    visibility: visibility,
                    routeKey:
                        snapshot
                            .routeComparisonID,
                    routeDistanceMeters:
                        snapshot
                            .routeDistanceMeters,
                    routeTitle:
                        snapshot
                            .routeTitle
                )
        }

        await realtime
            .publishMirroredSnapshot(
                snapshot,
                includeHeartRate:
                    social.privacy?
                        .shareLiveWorkoutHeartRate ==
                    true
            )
    }

}


/// A small editor for a walking phase; it never opens a second recorder.
private struct MirroredWalkingPartEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var byDistance = false
    @State private var minutes = 5
    @State private var meters = 500
    @State private var rejected = false
    let onAppend: (Double?, Double?) -> Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(ATHLTHLocalization.choose(english: "Target", norwegian: "Mål"), selection: $byDistance) {
                        Text(ATHLTHLocalization.choose(english: "Time", norwegian: "Tid")).tag(false)
                        Text(ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    if byDistance {
                        Stepper("\(meters) m", value: $meters, in: 100...20000, step: 100)
                    } else {
                        Stepper("\(minutes) min", value: $minutes, in: 1...120)
                    }
                } footer: {
                    Text(ATHLTHLocalization.choose(
                        english: "The interval is queued in your current walk. Previous time and distance are preserved. Start it with Next phase when ready.",
                        norwegian: "Intervallet legges til i gåturen din. Tid og distanse fra før beholdes. Trykk Neste del når du er klar."
                    ))
                }
                Section {
                    Button {
                        if onAppend(byDistance ? nil : Double(minutes * 60),
                                    byDistance ? Double(meters) : nil) {
                            dismiss()
                        } else {
                            rejected = true
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Add interval", norwegian: "Legg til intervall"), systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ATHLTHPlanDesign.canvas)
            .navigationTitle(ATHLTHLocalization.choose(english: "Walking interval", norwegian: "Gåintervall"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
                }
            }
            .alert(ATHLTHLocalization.choose(english: "Interval could not be added", norwegian: "Kunne ikke legge til intervallet"), isPresented: $rejected) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(english: "Check that the Apple Watch workout is connected.", norwegian: "Kontroller at Apple Watch-økten er tilkoblet."))
            }
        }
        .tint(ATHLTHPlanDesign.accentInk)
        .presentationDetents([.medium, .large])
    }
}
