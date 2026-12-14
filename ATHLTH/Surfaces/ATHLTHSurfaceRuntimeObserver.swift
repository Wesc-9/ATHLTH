import SwiftUI

/// Isolates high-frequency workout mirroring updates from AppRootView.
/// The main tab hierarchy no longer needs to re-evaluate every time the Watch
/// sends a live metric snapshot.
struct ATHLTHSurfaceRuntimeObserver: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var goals: GoalStore
    @EnvironmentObject private var workoutMirroring: WorkoutMirroringStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var realtime:
        ATHLTHRealtimeSocialStore
    @EnvironmentObject private var social:
        SocialStore
    @EnvironmentObject private var watchConnection:
        AppleWatchConnectionStore

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .task {
                syncCurrentWorkoutSurfaces()
            }
            .task(id: phoneWorkout.active != nil || strengthWorkout.activeWorkout != nil) {
                guard phoneWorkout.active != nil || strengthWorkout.activeWorkout != nil else { return }
                // iPhone-only treadmill/indoor interval steps do not move
                // GPS, so a distance/route-point observer cannot update the
                // Home/Lock Screen widget. Refresh the lightweight snapshot
                // while recording, never starting a second workout.
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(5))
                    } catch {
                        break
                    }
                    if phoneWorkout.active != nil ||
                       strengthWorkout.activeWorkout != nil {
                        syncCurrentWorkoutSurfaces()
                    }
                }
            }
            .onChange(of: health.recovery) { _, _ in
                publishSurface()
            }
            .onChange(of: session.activePlan) { _, _ in
                publishSurface()
            }
            .onChange(of: goals.goals) { _, _ in
                publishSurface()
            }
            .onChange(of: workoutMirroring.snapshot) { _, snapshot in
                syncCurrentWorkoutSurfaces()
                ghostRace.update(with: snapshot)
            }
            // Disable ATHLTH autoplay as soon as the underlying recording
            // finishes, even if the live UI has already been dismissed.
            .onChange(of: phoneWorkout.active?.id) { previous, current in
                if previous != nil && current == nil {
                    spotify.endLinkedWorkoutPlaybackSession()
                }
                // Starts and stops can occur without any GPS updates.
                // ActivityKit and widgets must receive the same transition.
                syncCurrentWorkoutSurfaces()
            }
            .onChange(of: phoneWorkout.active?.structuredStepIndex) { _, _ in
                // A new interval is a state transition, not sensor telemetry.
                syncCurrentWorkoutSurfaces()
            }
            .onChange(of: phoneWorkout.active?.structuredWorkoutComplete) { _, _ in
                syncCurrentWorkoutSurfaces()
            }
            .onChange(of: workoutMirroring.hasActiveMirroredWorkout) { previous, current in
                if previous && !current {
                    spotify.endLinkedWorkoutPlaybackSession()
                }
            }
            .onChange(of: strengthWorkout.activeWorkout?.id) { previous, current in
                if previous != nil && current == nil {
                    spotify.endLinkedWorkoutPlaybackSession()
                }
                syncStrengthLiveActivity()
            }
            .onChange(of: strengthWorkout.currentExerciseIndex) { _, _ in
                syncStrengthLiveActivity()
            }
            .onChange(of: strengthWorkout.currentSetIndex) { _, _ in
                syncStrengthLiveActivity()
            }
            .onChange(of: strengthWorkout.restEndsAt) { _, _ in
                syncStrengthLiveActivity()
            }
            .onChange(of: strengthWorkout.activeWorkout?.totalCompletedSets) { _, _ in
                syncStrengthLiveActivity()
            }
            .onChange(
                of:
                    phoneWorkout
                        .active?
                        .points
                        .count
            ) { _, _ in
                syncPhoneWorkoutGuidance()
            }
            .onChange(
                of:
                    phoneWorkout
                        .active?
                        .resumedAt
            ) { _, _ in
                syncPhoneWorkoutGuidance()
            }
            .onChange(of: realtime.liveLocations) { _, _ in
                guard ghostRace.reference == nil
                else {
                    return
                }

                if phoneWorkout.active != nil {
                    syncPhoneWorkoutGuidance()
                } else {
                    syncCurrentWorkoutSurfaces()
                }
            }
            .onChange(
                of:
                    realtime
                        .selectedLiveGhostSessionID
            ) { _, _ in
                if phoneWorkout.active != nil {
                    syncPhoneWorkoutGuidance()
                } else {
                    syncCurrentWorkoutSurfaces()
                }
            }
    }

    private func syncStrengthLiveActivity() {
        syncCurrentWorkoutSurfaces()
    }

    /// Project the existing iPhone-owned StrengthWorkoutLog, never a new
    /// HealthKit session. The Watch-owned strength log is enriched from its
    /// actual mirror instead so neither device fabricates measurements.
    private func phoneStrengthSnapshot() -> WatchWorkoutLiveSnapshot? {
        guard let workout = strengthWorkout.activeWorkout,
              workout.captureDevice == .iPhone,
              workout.endedAt == nil,
              let sessionState = strengthWorkout.activeSessionState
        else { return nil }

        let now = Date()
        var snapshot = WatchWorkoutLiveSnapshot(
            kind: .strength,
            state: sessionState.phase == .paused ? .paused : .running,
            startedAt: workout.startedAt,
            capturedAt: now,
            elapsedTime: sessionState.activeElapsedSeconds,
            heartRate: workout.healthMetrics.averageHeartRate ?? 0,
            activeCalories: workout.healthMetrics.activeCalories ?? 0,
            distanceMeters: 0,
            averageHeartRate: workout.healthMetrics.averageHeartRate,
            maxHeartRate: workout.healthMetrics.maxHeartRate,
            routePointCount: 0
        )
        snapshot.strengthWorkoutID = workout.id
        snapshot.workoutDisplayTitle = workout.title
        snapshot.strengthExerciseName =
            strengthWorkout.currentExercise?.exercise.displayName
        let setCount = strengthWorkout.currentExercise?.sets.count ?? 0
        snapshot.strengthSetCount = setCount > 0 ? setCount : nil
        snapshot.strengthSetIndex = setCount > 0
            ? min(max(strengthWorkout.currentSetIndex + 1, 1), setCount)
            : nil
        snapshot.strengthReps = strengthWorkout.draftReps
        snapshot.strengthWeightKilograms =
            strengthWorkout.currentSetRecordsWeight
                ? strengthWorkout.draftWeightKilograms : nil
        snapshot.strengthRestEndsAt = strengthWorkout.restEndsAt
        snapshot.strengthNextExerciseName =
            strengthWorkout.nextPendingExercise?.exercise.displayName
        if let countdown = strengthWorkout.currentTimedSetCountdown {
            snapshot.strengthTimedSetTargetSeconds =
                strengthWorkout.draftDurationSeconds
            snapshot.strengthTimedSetSecondsAtSnapshot =
                countdown.remaining(at: now)
            snapshot.strengthTimedSetResumedAt = countdown.resumedAt
        }
        return snapshot
    }

    private func selectedWorkoutSnapshot() -> WatchWorkoutLiveSnapshot? {
        ATHLTHLiveWorkoutSnapshotSelection.resolve(
            mirroredWatch: workoutMirroring.snapshot,
            phoneWorkout: phoneWorkout.currentLiveSnapshot() ??
                phoneStrengthSnapshot()
        )
    }

    /// One presentation projection; never a second workout recorder.
    private func syncCurrentWorkoutSurfaces() {
        let selected = enrichedWorkoutSnapshot(
            selectedWorkoutSnapshot()
        )
        ATHLTHSurfaceCoordinator.syncLiveActivity(with: selected)
        publishSurface()
    }

    private func publishSurface() {
        ATHLTHSurfaceCoordinator.publishSnapshot(
            health: health,
            session: session,
            goals: goals,
            workout:
                enrichedWorkoutSnapshot(selectedWorkoutSnapshot())
        )

        syncLiveGhostWatchContext()
    }

    private func syncPhoneWorkoutGuidance() {
        guard let snapshot = phoneWorkout.currentLiveSnapshot(),
              ATHLTHLiveWorkoutSnapshotSelection.resolve(
                  mirroredWatch: workoutMirroring.snapshot,
                  phoneWorkout: snapshot
              ) == snapshot
        else {
            return
        }

        ghostRace.update(with: snapshot)

        if let reference =
                ghostRace.reference,
           let comparison =
                ghostRace.comparison {
            phoneWorkout.applyGhostComparison(
                comparison,
                title: reference.title,
                configuration:
                    phoneWorkout
                        .active?
                        .ghostAudioConfiguration
            )
        } else if let selectedSession =
                    realtime
                        .selectedLiveGhostSession,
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
                        ) {
            phoneWorkout.applyLiveGhostUpdate(
                title:
                    "Live · \(selectedSession.title)",
                distanceDelta:
                    comparison
                        .signedDistanceMeters,
                timeDelta:
                    comparison
                        .estimatedTimeDeltaSeconds ??
                    0,
                configuration:
                    phoneWorkout
                        .active?
                        .ghostAudioConfiguration
            )
        }

        let enriched =
            enrichedWorkoutSnapshot(
                phoneWorkout
                    .currentLiveSnapshot() ??
                snapshot
            )

        ATHLTHSurfaceCoordinator
            .syncLiveActivity(
                with: enriched
            )
        publishSurface()
    }

    private func syncLiveGhostWatchContext() {
        var context =
            ATHLTHLiveWorkoutContextStore
                .load()

        let nextLiveGhost:
            ATHLTHLiveGhostContext? = {
            guard ghostRace.reference == nil,
                  let snapshot =
                    workoutMirroring.snapshot,
                  snapshot.kind == .running,
                  let selectedSession =
                    realtime
                        .selectedLiveGhostSession,
                  let comparison =
                    realtime
                        .liveGhostComparison(
                            ownDistanceMeters:
                                snapshot
                                    .distanceMeters,
                            ownElapsedSeconds:
                                snapshot
                                    .elapsedTime
                        )
            else {
                return nil
            }

            let opponentName =
                social.visibleProfiles
                    .first {
                        $0.userID ==
                            comparison
                                .opponentUserID
                    }?
                    .resolvedName ??
                social.following
                    .first {
                        $0.userID ==
                            comparison
                                .opponentUserID
                    }?
                    .resolvedName ??
                "ATHLTH athlete"

            let connectionText: String
            switch realtime
                .liveGhostConnectionState {
            case .live:
                connectionText = "LIVE"
            case .delayed(let seconds):
                connectionText =
                    "Delayed · \(seconds)s"
            case .reconnecting(let seconds):
                connectionText =
                    "Reconnecting · \(seconds)s"
            case .waiting:
                connectionText = "Waiting"
            }

            return ATHLTHLiveGhostContext(
                title:
                    "Live · \(opponentName)",
                distanceDeltaMeters:
                    comparison
                        .signedDistanceMeters,
                estimatedTimeDeltaSeconds:
                    comparison
                        .estimatedTimeDeltaSeconds,
                updatedAt:
                    comparison.updatedAt,
                opponentName:
                    opponentName,
                opponentDistanceMeters:
                    comparison
                        .opponentDistanceMeters,
                ownProgressPercent:
                    comparison
                        .ownRouteProgressPercent,
                opponentProgressPercent:
                    comparison
                        .opponentRouteProgressPercent,
                connectionText:
                    connectionText,
                audio: {
                    let configuration =
                        settings
                            .ghostRaceAudioConfiguration

                    return ATHLTHLiveGhostAudioContext(
                        enabled:
                            configuration.enabled,
                        distanceIntervalMeters:
                            configuration
                                .distanceIntervalMeters,
                        timeIntervalSeconds:
                            configuration
                                .timeIntervalSeconds,
                        announceLeadChanges:
                            configuration
                                .announceLeadChanges,
                        leadChangeThresholdMeters:
                            configuration
                                .leadChangeThresholdMeters,
                        periodicDeliveryRawValue:
                            configuration
                                .resolvedPeriodicDelivery
                                .rawValue,
                        leadChangeDeliveryRawValue:
                            configuration
                                .resolvedLeadChangeDelivery
                                .rawValue,
                        importantLeadChangeDeliveryRawValue:
                            configuration
                                .resolvedImportantLeadChangeDelivery
                                .rawValue,
                        importantLeadChangeMeters:
                            configuration
                                .resolvedImportantLeadChangeMeters
                    )
                }()
            )
        }()

        guard context.liveGhost !=
                nextLiveGhost
        else {
            return
        }

        context.liveGhost =
            nextLiveGhost

        watchConnection
            .sendLiveSurfaceContext(
                context
            )
    }

    private func enrichedWorkoutSnapshot(
        _ snapshot:
            WatchWorkoutLiveSnapshot?
    ) -> WatchWorkoutLiveSnapshot? {
        guard var snapshot else {
            return nil
        }

        // The source Watch mirror can lag behind an iPhone set transition.
        // Keep its pulse/recording data, but read the current exercise and
        // rest state from the authoritative active strength session.
        if let current = strengthWorkout.activeWorkout,
           current.captureDevice == .appleWatch {
            snapshot = ATHLTHLiveWorkoutSnapshotSelection.enrichStrength(
                snapshot,
                local: strengthWorkout.watchSnapshot,
                localStartedAt: current.startedAt,
                displayName: strengthWorkout.currentExercise?.exercise.displayName
            ) ?? snapshot
        }

        if let reference =
                ghostRace.reference,
           let comparison =
                ghostRace.comparison {
            snapshot.ghostRaceTitle =
                reference.title
            snapshot.ghostDistanceDeltaMeters =
                comparison
                    .signedDistanceMeters
            snapshot.ghostTimeDeltaSeconds =
                comparison
                    .signedTimeSeconds
            return snapshot
        }

        // Fixed Ghost comparisons are now shared by Watch and iPhone.
        // Only fall through to Live Ghost when no fixed reference is active.
        guard ghostRace.reference == nil,
              snapshot.kind == .running,
              let session =
                realtime
                    .selectedLiveGhostSession,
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
        else {
            return snapshot
        }

        snapshot.ghostRaceTitle =
            "Live · \(session.title)"
        snapshot.ghostDistanceDeltaMeters =
            comparison
                .signedDistanceMeters
        snapshot.ghostTimeDeltaSeconds =
            comparison
                .estimatedTimeDeltaSeconds

        return snapshot
    }
}
