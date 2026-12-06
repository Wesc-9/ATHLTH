import ActivityKit
import Foundation
import WidgetKit

@MainActor
enum ATHLTHSurfaceCoordinator {
    private static var lastWidgetReloadAt: Date?
    private static var lastSnapshotWriteAt: Date?
    private static var accountSurfacesEnabled = false
    private static var accountGeneration: UInt64 = 0
    private static var remoteWorkout: ATHLTHSurfaceWorkoutSnapshot?
    private static var lastRemoteWidgetReloadAt: Date?

    /// The remote activity is presentation-only; the owner device records
    /// the workout. Never start a HealthKit workout on the spectator iPad.
    static func setRemoteWorkout(_ workout: ATHLTHSurfaceWorkoutSnapshot?) {
        let previousRemote = remoteWorkout
        var shared = ATHLTHSurfaceSharedStore.load()
        let previousDisplayed = shared.activeWorkout
        let now = Date()

        if let workout {
            // Spectator relay packets are not allowed to overwrite a newer
            // local workout or resurrect a terminal Watch/iPhone session.
            guard ATHLTHSurfaceWorkoutOrdering.accepts(
                incoming: workout,
                current: previousDisplayed,
                terminal: shared.lastFinishedWorkout,
                recentFinished: shared.recentFinishedWorkouts ?? [],
                now: now
            ) else { return }
            if let previousDisplayed, let previousRemote,
               !ATHLTHSurfaceWorkoutOrdering.sameSession(
                   previousDisplayed, previousRemote
               ) {
                return
            }
            if previousDisplayed != nil && previousRemote == nil &&
               !ATHLTHDeviceRole.isIPad {
                // A local iPhone recording is authoritative. On iPad,
                // previousRemote is nil after app relaunch even though the
                // prior read-only widget snapshot still exists in App Group.
                return
            }
        } else if let previousDisplayed {
            // Removing remote access must not erase a local recording. iPad
            // is always a spectator and may clear its restored cached state.
            if !ATHLTHDeviceRole.isIPad {
                guard let previousRemote,
                      ATHLTHSurfaceWorkoutOrdering.sameSession(
                          previousDisplayed, previousRemote
                      ) else {
                    remoteWorkout = nil
                    return
                }
            }
        }

        remoteWorkout = workout
        shared.activeWorkout = workout
        shared.updatedAt = now
        ATHLTHSurfaceSharedStore.save(shared)

        let changedSession = previousDisplayed?.startedAt != workout?.startedAt ||
            previousDisplayed?.state != workout?.state ||
            previousDisplayed?.currentStep != workout?.currentStep ||
            previousDisplayed?.runningIntervalOrdinal != workout?.runningIntervalOrdinal ||
            previousDisplayed?.runningInRecovery != workout?.runningInRecovery ||
            (previousDisplayed == nil) != (workout == nil)
        let stale = lastRemoteWidgetReloadAt.map {
            now.timeIntervalSince($0) >= 20
        } ?? true
        if changedSession || stale {
            WidgetCenter.shared.reloadTimelines(ofKind: "ATHLTHHomeWidget")
            WidgetCenter.shared.reloadTimelines(ofKind: "ATHLTHLockScreenWidget")
            lastRemoteWidgetReloadAt = now
        }
    }

    static func publishSnapshot(
        health: HealthKitManager,
        session: AppSessionStore,
        goals: GoalStore,
        workout: WatchWorkoutLiveSnapshot?
    ) {
        guard session.signedIn else {
            clearAccountSurfaces()
            return
        }
        accountSurfacesEnabled = true
        let next = nextWorkout(
            in: session.activePlan,
            referenceDate: Date()
        )

        let activeWorkout: ATHLTHSurfaceWorkoutSnapshot?

        if let snapshot = workout,
           snapshot.state == .preparing ||
            snapshot.state == .running ||
            snapshot.state == .paused {
            activeWorkout = ATHLTHSurfaceWorkoutSnapshot(
                title: snapshot.kind.title,
                systemImage: snapshot.kind.systemImage,
                state: snapshot.state.rawValue,
                startedAt: snapshot.startedAt,
                elapsedTime: snapshot.elapsedTime,
                distanceMeters: snapshot.distanceMeters,
                heartRate: snapshot.heartRate,
                updatedAt: snapshot.capturedAt,
                currentStep: snapshot.runningStepTitle ?? snapshot.strengthExerciseName,
                nextStep: snapshot.runningNextStepTitle ?? snapshot.strengthNextExerciseName,
                runningIntervalOrdinal: snapshot.runningIntervalOrdinal,
                runningIntervalTotal: snapshot.runningIntervalTotal,
                runningInRecovery: snapshot.runningInRecovery,
                runningStepRemainingSeconds: snapshot.runningStepRemainingSeconds,
                strengthRestEndsAt: snapshot.strengthRestEndsAt,
                strengthSetIndex: snapshot.strengthSetIndex,
                strengthSetCount: snapshot.strengthSetCount
            )
        } else if let remoteWorkout,
                  Date().timeIntervalSince(remoteWorkout.updatedAt) < 35 {
            activeWorkout = remoteWorkout
        } else {
            activeWorkout = nil
        }

        let goal = goals.primaryGoal

        let previous = ATHLTHSurfaceSharedStore.load()
        let orderedWorkout: ATHLTHSurfaceWorkoutSnapshot?
        if let activeWorkout {
            if ATHLTHSurfaceWorkoutOrdering.accepts(
                incoming: activeWorkout,
                current: previous.activeWorkout,
                terminal: previous.lastFinishedWorkout,
                recentFinished: previous.recentFinishedWorkouts ?? []
            ) {
                orderedWorkout = activeWorkout
            } else {
                // An old capture must not overwrite a newer persisted
                // widget status or reopen an already ended recording.
                orderedWorkout = previous.activeWorkout
            }
        } else {
            orderedWorkout = nil
        }

        let surfaceSnapshot = ATHLTHSurfaceSnapshot(
            recoveryScore: health.recovery.score,
            recoveryState: health.recovery.state.title,
            nextWorkoutTitle: next?.session.title,
            nextWorkoutDate: next?.date,
            primaryGoalTitle: goal?.title,
            primaryGoalProgress: goal.map {
                ATHLTHGoalProgressPolicy.progress(
                    for: $0,
                    profile: ATHLTHTrainingProfile.load(userID: session.profile.userID),
                    latestBodyWeightKilograms: health.personalDetails.weightKilograms
                )
            },
            activeWorkout: orderedWorkout,
            lastFinishedWorkout: previous.lastFinishedWorkout,
            recentFinishedWorkouts: previous.recentFinishedWorkouts,
            updatedAt: Date()
        )

        let workoutTransition =
            previous.activeWorkout?.startedAt != surfaceSnapshot.activeWorkout?.startedAt ||
            previous.activeWorkout?.state != surfaceSnapshot.activeWorkout?.state ||
            previous.activeWorkout?.currentStep != surfaceSnapshot.activeWorkout?.currentStep ||
            previous.activeWorkout?.nextStep != surfaceSnapshot.activeWorkout?.nextStep ||
            previous.activeWorkout?.runningIntervalOrdinal != surfaceSnapshot.activeWorkout?.runningIntervalOrdinal ||
            previous.activeWorkout?.runningIntervalTotal != surfaceSnapshot.activeWorkout?.runningIntervalTotal ||
            previous.activeWorkout?.runningInRecovery != surfaceSnapshot.activeWorkout?.runningInRecovery ||
            previous.activeWorkout?.strengthRestEndsAt != surfaceSnapshot.activeWorkout?.strengthRestEndsAt ||
            previous.activeWorkout?.strengthSetIndex != surfaceSnapshot.activeWorkout?.strengthSetIndex ||
            previous.activeWorkout?.strengthSetCount != surfaceSnapshot.activeWorkout?.strengthSetCount ||
            (previous.activeWorkout == nil) != (surfaceSnapshot.activeWorkout == nil)

        let surfaceChanged =
            previous.recoveryScore !=
                surfaceSnapshot.recoveryScore ||
            previous.recoveryState !=
                surfaceSnapshot.recoveryState ||
            previous.nextWorkoutTitle !=
                surfaceSnapshot.nextWorkoutTitle ||
            previous.nextWorkoutDate !=
                surfaceSnapshot.nextWorkoutDate ||
            previous.primaryGoalTitle !=
                surfaceSnapshot.primaryGoalTitle ||
            previous.primaryGoalProgress !=
                surfaceSnapshot.primaryGoalProgress

        let shouldWriteLiveSnapshot =
            surfaceSnapshot.activeWorkout != nil &&
            (
                lastSnapshotWriteAt.map {
                    Date().timeIntervalSince($0) >= 3
                } ?? true
            )

        if surfaceChanged ||
            workoutTransition ||
            surfaceSnapshot.activeWorkout == nil ||
            shouldWriteLiveSnapshot {
            ATHLTHSurfaceSharedStore.save(surfaceSnapshot)
            lastSnapshotWriteAt = Date()
        }

        // Native timers continue ticking without new data, but distance,
        // heart rate and step labels need periodic WidgetKit refreshes.
        // Throttle to protect battery and avoid excessive reload requests.
        let refreshSeconds: TimeInterval =
            surfaceSnapshot.activeWorkout == nil ? 300 : 45
        let shouldReloadForAge =
            lastWidgetReloadAt.map {
                Date().timeIntervalSince($0) >= refreshSeconds
            } ?? true

        if surfaceChanged ||
            workoutTransition ||
            shouldReloadForAge {
            WidgetCenter.shared.reloadTimelines(
                ofKind: "ATHLTHHomeWidget"
            )
            WidgetCenter.shared.reloadTimelines(
                ofKind: "ATHLTHLockScreenWidget"
            )
            lastWidgetReloadAt = Date()
        }
    }

    static func syncLiveActivity(
        with snapshot: WatchWorkoutLiveSnapshot?
    ) {
        // WatchConnectivity completion can arrive while the tab observer
        // is suspended. Immediately clear the matching Home/Lock Screen
        // widget snapshot as well as ending its ActivityKit presentation.
        if let snapshot,
           ATHLTHLiveActivityStopPolicy.shouldDismiss(snapshot.state) {
            clearFinishedWidgetWorkout(matching: snapshot)
        }
        let generation = accountGeneration
        Task {
            guard generation == accountGeneration else { return }
            await ATHLTHLiveActivityController.shared.sync(
                with: accountSurfacesEnabled ? snapshot : nil
            )
            guard generation == accountGeneration else { return }
            let workoutIsActive = accountSurfacesEnabled &&
                snapshot.map {
                    $0.state == .preparing ||
                    $0.state == .running ||
                    $0.state == .paused
                } == true
            ATHLTHAliveController.workoutDidChange(
                isActive: workoutIsActive
            )
        }
    }

    private static func clearFinishedWidgetWorkout(
        matching finished: WatchWorkoutLiveSnapshot
    ) {
        var stored = ATHLTHSurfaceSharedStore.load()

        let closedAt = finished.capturedAt
        guard closedAt.timeIntervalSince1970.isFinite else { return }
        let reported = ATHLTHSurfaceWorkoutSnapshot(
            title: finished.kind.title,
            systemImage: finished.kind.systemImage,
            state: finished.state.rawValue,
            startedAt: finished.startedAt,
            elapsedTime: finished.elapsedTime,
            distanceMeters: finished.distanceMeters,
            heartRate: finished.heartRate,
            updatedAt: closedAt
        )
        // The source may already have started another workout on this
        // phone. Remember the older terminal result for future deduplication,
        // but NEVER clear that newer active workout's Home/Lock widget.
        let isDisplayedFinished = stored.activeWorkout.map {
            ATHLTHSurfaceWorkoutOrdering.sameSession($0, reported)
        } ?? false
        let source = isDisplayedFinished
            ? (stored.activeWorkout ?? reported) : reported
        let marker = ATHLTHSurfaceWorkoutTerminalMarker(
            workout: source, finishedAt: closedAt
        )
        let previousLatest = stored.lastFinishedWorkout?.finishedAt
        ATHLTHSurfaceWorkoutOrdering.rememberFinished(marker, in: &stored)
        if isDisplayedFinished {
            stored.activeWorkout = nil
        }
        if !isDisplayedFinished,
           (stored.activeWorkout != nil ||
            (previousLatest.map { $0 > closedAt } ?? false)) {
            // Persist the marker without another widget transition.
            ATHLTHSurfaceSharedStore.save(stored)
            return
        }
        stored.updatedAt = Date()
        ATHLTHSurfaceSharedStore.save(stored)
        lastSnapshotWriteAt = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: "ATHLTHHomeWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "ATHLTHLockScreenWidget")
        lastWidgetReloadAt = Date()
    }

    /// WatchConnectivity can deliver a durable workout result independently
    /// of the mirrored HealthKit session and without an active tab view.
    /// Close the matching lock-screen activity at receipt time.
    static func completedWatchWorkoutDidArrive(
        _ result: WatchWorkoutResult
    ) {
        syncLiveActivity(
            with: WatchWorkoutLiveSnapshot(
                kind: result.kind,
                state: .completed,
                startedAt: result.startedAt,
                capturedAt: result.endedAt,
                elapsedTime: result.duration,
                heartRate: result.averageHeartRate ?? 0,
                activeCalories: result.activeCalories,
                distanceMeters: result.distanceMeters,
                averageHeartRate: result.averageHeartRate,
                maxHeartRate: result.maxHeartRate,
                routePointCount: result.routePointCount
            )
        )
    }

    static func clearAccountSurfaces() {
        remoteWorkout = nil
        lastRemoteWidgetReloadAt = nil
        accountSurfacesEnabled = false
        accountGeneration &+= 1
        ATHLTHSurfaceSharedStore.save(.empty)
        lastWidgetReloadAt = nil
        lastSnapshotWriteAt = nil
        WidgetCenter.shared.reloadTimelines(ofKind: "ATHLTHHomeWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "ATHLTHLockScreenWidget")
        syncLiveActivity(with: nil)
    }

    private static func nextWorkout(
        in plan: TrainingPlan?,
        referenceDate: Date
    ) -> (session: PlannedSession, date: Date)? {
        guard let plan else {
            return nil
        }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: referenceDate)
        var candidates: [(PlannedSession, Date)] = []

        for week in plan.weeks {
            for day in week.days {
                for session in day.sessions {
                    if let scheduledStart = session.scheduledStart {
                        if scheduledStart >= today {
                            candidates.append((session, scheduledStart))
                        }
                        continue
                    }

                    guard let planStart = plan.startDate else {
                        continue
                    }

                    let dayOffset =
                        max(week.weekNumber - 1, 0) * 7 +
                        max(day.dayIndex - 1, 0)

                    guard let date = calendar.date(
                        byAdding: .day,
                        value: dayOffset,
                        to: calendar.startOfDay(for: planStart)
                    ),
                    date >= today
                    else {
                        continue
                    }

                    candidates.append((session, date))
                }
            }
        }

        return candidates.min { lhs, rhs in
            lhs.1 < rhs.1
        }
    }

}

@MainActor
private final class ATHLTHLiveActivityController {
    static let shared = ATHLTHLiveActivityController()

    private var lastUpdateAt: Date?
    private var lastPhase: WatchWorkoutMirrorState?
    private var lastStrengthPresentationKey: String?
    private var lastRunningPresentationKey: String?
    private var lastSessionIdentity: ATHLTHLiveActivitySessionIdentity?
    private var lastSourceCapturedAt: Date?
    /// Never re-create an already stopped Watch session from a delayed
    /// .running snapshot delivered after the terminal result.
    private var lastFinishedSessionIdentity: ATHLTHLiveActivitySessionIdentity?
    private var syncRevision: UInt64 = 0

    private init() {}

    func sync(
        with snapshot: WatchWorkoutLiveSnapshot?
    ) async {
        if let snapshot {
            // Invalid or outdated nonterminal packets must not cancel an
            // in-flight valid ActivityKit update just by increasing revision.
            guard ATHLTHLiveActivityDisplayPolicy.acceptsActivityCapture(
                updatedAt: snapshot.capturedAt,
                isTerminal: ATHLTHLiveActivityStopPolicy.shouldDismiss(
                    snapshot.state
                )
            ) else { return }
        }
        syncRevision &+= 1
        let revision = syncRevision

        guard let snapshot else {
            await endExistingActivities(revision: revision)
            // A newer workout may have started while ActivityKit was
            // dismissing the previous Live Activity. Do not erase the
            // newer session's controller state after this suspension.
            guard revision == syncRevision else { return }
            lastPhase = nil
            lastUpdateAt = nil
            lastStrengthPresentationKey = nil
            lastRunningPresentationKey = nil
            lastSessionIdentity = nil
            lastSourceCapturedAt = nil
            return
        }
        guard ActivityAuthorizationInfo()
            .areActivitiesEnabled
        else {
            return
        }

        let surfaceConfiguration =
            snapshot.liveSurfaceConfiguration ??
            ATHLTHLiveWorkoutPreferencesStore.load()

        if !surfaceConfiguration.dynamicIslandEnabled {
            await endExistingActivities(revision: revision)
            guard revision == syncRevision else { return }
            lastPhase = nil
            lastUpdateAt = nil
            lastStrengthPresentationKey = nil
            lastRunningPresentationKey = nil
            lastSessionIdentity = nil
            lastSourceCapturedAt = nil
            return
        }

        let identity = ATHLTHLiveActivitySessionIdentity(
            systemImage: snapshot.kind.systemImage,
            startedAt: snapshot.startedAt,
            fallbackTitle: snapshot.workoutDisplayTitle ??
                snapshot.kind.title
        )

        guard ATHLTHLiveActivitySessionIdentity.acceptsCapturedAt(
            currentIdentity: lastSessionIdentity,
            incomingIdentity: identity,
            currentCapturedAt: lastSourceCapturedAt,
            incomingCapturedAt: snapshot.capturedAt
        ) else { return }

        // The App Group marker survives iPhone process termination. A
        // delayed Watch .running snapshot cannot reopen the same Activity
        // even if ActivityKit's in-memory controller was recreated.
        let persistedSurface = ATHLTHSurfaceSharedStore.load()
        if !ATHLTHLiveActivityStopPolicy.shouldDismiss(snapshot.state) {
            let candidate = ATHLTHSurfaceWorkoutSnapshot(
                title: identity.fallbackTitle,
                systemImage: identity.systemImage,
                state: snapshot.state.rawValue,
                startedAt: identity.startedAt,
                elapsedTime: snapshot.elapsedTime,
                distanceMeters: snapshot.distanceMeters,
                heartRate: snapshot.heartRate,
                updatedAt: snapshot.capturedAt
            )
            guard !ATHLTHSurfaceWorkoutOrdering.matchesAnyFinished(
                candidate, in: persistedSurface
            ) else { return }
        }

        // The Watch's .ending means recording has stopped and only saving
        // remains. End the lock-screen timer immediately, not after the
        // completion import/summary pipeline finishes.
        let isTerminal = ATHLTHLiveActivityStopPolicy.shouldDismiss(
            snapshot.state
        )

        // A late Watch snapshot must never resurrect an already closed
        // ActivityKit session, even if it arrives after a completion receipt.
        if !isTerminal,
           !ATHLTHLiveActivityStopPolicy.mayStart(
                identity: identity,
                lastStopped: lastFinishedSessionIdentity
           ) {
            return
        }

        // A delayed completion from a previous session cannot finish the
        // Live Activity of a newly started workout.
        if isTerminal,
           let previous = lastSessionIdentity,
           !previous.matches(identity) {
            return
        }

        if lastSessionIdentity.map({ !$0.matches(identity) }) ?? true {
            lastUpdateAt = nil
            lastPhase = nil
            lastStrengthPresentationKey = nil
            lastRunningPresentationKey = nil
            lastSourceCapturedAt = nil
        }
        // A newer sample wins before ActivityKit awaits. Even when pulse
        // updates are throttled, old captures must not rewind the display.
        lastSessionIdentity = identity
        lastSourceCapturedAt = snapshot.capturedAt


        let storedLiveContext =
            ATHLTHLiveWorkoutContextStore.load()
        let snapshotLiveContext =
            snapshot.liveSurfaceContext

        let liveContext: ATHLTHLiveWorkoutContext
        if snapshotLiveContext?.challenge != nil ||
            snapshotLiveContext?.liveShare?.isSharing == true {
            liveContext = snapshotLiveContext ?? storedLiveContext
        } else {
            liveContext = storedLiveContext
        }

        // Indoor sessions have no instantaneous GPS pace. The Watch or
        // iPhone HealthKit workout still measures distance and active time:
        // publish its average pace with a truthful source label.
        let displayPace = ATHLTHRunningPace.displayPace(
            current: snapshot.currentPaceSecondsPerKilometer,
            average: ATHLTHRunningPace.average(
                elapsedSeconds: snapshot.elapsedTime,
                distanceMeters: snapshot.distanceMeters
            )
        )

        let contentState =
            ATHLTHWorkoutActivityAttributes.ContentState(
                phase: snapshot.state.rawValue,
                workoutDisplayTitle: snapshot.workoutDisplayTitle,
                elapsedTime: snapshot.elapsedTime,
                distanceMeters: snapshot.distanceMeters,
                heartRate: snapshot.heartRate,
                currentPaceSecondsPerKilometer:
                    displayPace.secondsPerKilometer,
                paceIsAverage: displayPace.isAverage,
                routeProgressPercent:
                    snapshot.routeProgressPercent,
                routeRemainingMeters:
                    snapshot.routeRemainingMeters,
                routeDeviationMeters:
                    snapshot.routeDeviationMeters,
                routeDeviationThresholdMeters:
                    snapshot.routeDeviationThresholdMeters,
                runningStepTitle:
                    snapshot.runningStepTitle,
                runningStepIndex:
                    snapshot.runningStepIndex,
                runningStepCount:
                    snapshot.runningStepCount,
                runningIntervalOrdinal: snapshot.runningIntervalOrdinal,
                runningIntervalTotal: snapshot.runningIntervalTotal,
                runningInRecovery: snapshot.runningInRecovery,
                runningStepProgress:
                    ATHLTHLiveActivityDisplayPolicy.hasCardioEndGoal(remainingSeconds: snapshot.runningStepRemainingSeconds, remainingMeters: snapshot.runningStepRemainingMeters) ? snapshot.runningStepProgress : nil,
                runningNextStepTitle:
                    snapshot.runningNextStepTitle,
                runningStepRemainingSeconds:
                    snapshot.runningStepRemainingSeconds,
                runningStepRemainingMeters:
                    snapshot.runningStepRemainingMeters,
                heartRateTargetZone:
                    snapshot.heartRateTargetZone,
                heartRateTargetMinimumBPM:
                    snapshot.heartRateTargetMinimumBPM,
                heartRateTargetMaximumBPM:
                    snapshot.heartRateTargetMaximumBPM,
                heartRateTargetStatus:
                    snapshot.heartRateTargetStatus,
                ghostRaceTitle:
                    snapshot.ghostRaceTitle,
                ghostDistanceDeltaMeters:
                    snapshot.ghostDistanceDeltaMeters,
                ghostTimeDeltaSeconds:
                    snapshot.ghostTimeDeltaSeconds,
                strengthExerciseName:
                    snapshot.strengthExerciseName,
                strengthSetIndex:
                    snapshot.strengthSetIndex,
                strengthSetCount:
                    snapshot.strengthSetCount,
                strengthReps:
                    snapshot.strengthReps,
                strengthWeightKilograms:
                    snapshot.strengthWeightKilograms,
                strengthRestEndsAt:
                    snapshot.strengthRestEndsAt,
                strengthNextExerciseName:
                    snapshot.strengthNextExerciseName,
                strengthTimedSetTargetSeconds:
                    snapshot.strengthTimedSetTargetSeconds,
                strengthTimedSetSecondsAtSnapshot:
                    snapshot.strengthTimedSetSecondsAtSnapshot,
                strengthTimedSetResumedAt:
                    snapshot.strengthTimedSetResumedAt,
                workoutKindRaw: snapshot.kind.rawValue,
                surfaceConfiguration:
                    surfaceConfiguration,
                liveContext:
                    liveContext,
                updatedAt: snapshot.capturedAt
            )

        let content = ActivityContent(
            state: contentState,
            // A delayed Watch packet should not be marked fresh for another
            // 90 seconds merely because the phone finally received it.
            staleDate: snapshot.capturedAt.addingTimeInterval(90)
        )

        let phaseChanged =
            lastPhase != snapshot.state
        let strengthPresentationKey: String? = snapshot.kind == .strength
            ? [
                snapshot.strengthExerciseName ?? "",
                String(snapshot.strengthSetIndex ?? -1),
                String(snapshot.strengthSetCount ?? -1),
                String(snapshot.strengthReps ?? -1),
                String(snapshot.strengthWeightKilograms ?? -1),
                String(snapshot.strengthTimedSetTargetSeconds ?? -1),
                String(snapshot.strengthRestEndsAt?.timeIntervalSince1970 ?? -1),
                snapshot.strengthNextExerciseName ?? "",
                String(snapshot.strengthTimedSetResumedAt?.timeIntervalSince1970 ?? -1)
              ].joined(separator: "|")
            : nil
        let strengthChanged =
            lastStrengthPresentationKey != strengthPresentationKey
        // A running step transition is an immediate UI change, not another
        // five-second heart-rate sample. The native countdown continues
        // between captures, but the next step must appear immediately.
        let runningPresentationKey =
            ATHLTHLiveActivityDisplayPolicy.runningTransitionKey(
                kindRaw: snapshot.kind.rawValue,
                stepIndex: snapshot.runningStepIndex,
                stepTitle: snapshot.runningStepTitle,
                nextStepTitle: snapshot.runningNextStepTitle,
                intervalOrdinal: snapshot.runningIntervalOrdinal,
                intervalTotal: snapshot.runningIntervalTotal,
                isRecovery: snapshot.runningInRecovery,
                awaitingMainStart: snapshot.runningAwaitingMainStart
            )
        let runningChanged =
            lastRunningPresentationKey != runningPresentationKey
        let updateIsDue =
            lastUpdateAt.map {
                Date().timeIntervalSince($0) >= 5
            } ?? true

        // Keep the five-second throttle for pulse/elapsed samples but never
        // delay a completed set, change of exercise or new rest countdown.
        if !phaseChanged &&
            !strengthChanged &&
            !runningChanged &&
            !updateIsDue &&
            !isTerminal {
            return
        }

        lastPhase = snapshot.state
        lastStrengthPresentationKey = strengthPresentationKey
        lastRunningPresentationKey = runningPresentationKey
        lastUpdateAt = Date()

        // Read each Activity only once. Filtering into a second array
        // aliases non-Sendable ActivityKit handles across suspension points
        // under Swift 6 strict concurrency.
        let activities =
            Activity<ATHLTHWorkoutActivityAttributes>.activities

        switch snapshot.state {
        case .preparing, .running, .paused:
            // Only the matching session can be reused. Close obsolete or
            // duplicate activities without retaining copied handle arrays.
            var reusedExistingActivity = false
            for activity in activities {
                let matches = identity.matches(
                    ATHLTHLiveActivitySessionIdentity(
                        systemImage: activity.attributes.systemImage,
                        startedAt: activity.attributes.startedAt,
                        fallbackTitle: activity.attributes.workoutTitle
                    )
                )

                if matches && !reusedExistingActivity {
                    reusedExistingActivity = true
                    await activity.update(content)
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
                guard revision == syncRevision else { return }
            }

            lastSessionIdentity = identity
            if !reusedExistingActivity {
                let attributes = ATHLTHWorkoutActivityAttributes(
                    workoutTitle: identity.fallbackTitle,
                    systemImage: identity.systemImage,
                    startedAt: identity.startedAt
                )
                do {
                    _ = try Activity.request(
                        attributes: attributes,
                        content: content,
                        pushType: nil
                    )
                } catch {
                    // Live Activities are presentation only. Recording is
                    // still owned exclusively by the workout engine.
                }
            }

        case .ending, .completed, .failed:
            // Ending is authoritative for the lock-screen timer. Set the
            // stopped-session guard *before* any ActivityKit await; a new
            // snapshot may arrive while an older activity is being dismissed.
            lastFinishedSessionIdentity = identity

            // Match by Watch session identity, not its display title.
            // Delayed completion must not close a different active workout.
            for activity in activities {
                let matches = identity.matches(
                    ATHLTHLiveActivitySessionIdentity(
                        systemImage: activity.attributes.systemImage,
                        startedAt: activity.attributes.startedAt,
                        fallbackTitle: activity.attributes.workoutTitle
                    )
                )
                if matches {
                    await activity.end(
                        content,
                        dismissalPolicy: .immediate
                    )
                    guard revision == syncRevision else { return }
                }
            }
            lastSessionIdentity = nil
            lastPhase = nil
            lastStrengthPresentationKey = nil
            lastRunningPresentationKey = nil
            lastUpdateAt = nil
        }
    }

    private func endExistingActivities(revision: UInt64) async {
        let activities =
            Activity<ATHLTHWorkoutActivityAttributes>
                .activities

        for activity in activities {
            // A newer workout can start while an old Activity is ending.
            // Never continue dismissing sessions after ownership changes.
            guard revision == syncRevision else { return }
            await activity.end(
                nil,
                dismissalPolicy: .immediate
            )
        }
    }
}
