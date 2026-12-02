import Foundation
import XCTest
@testable import ATHLTH

/// The iPad live companion is a spectator, never a second workout recorder.
/// Missing metrics stay unknown and counters do not run on after sync stalls.
final class ATHLTHiPadLiveWorkoutTests: XCTestCase {
    private func snapshot(
        paused: Bool? = false,
        elapsed: TimeInterval = 540,
        capturedAt: Date? = Date(timeIntervalSince1970: 1_000),
        stepRemaining: TimeInterval? = 70,
        completedSets: Int? = nil,
        totalSets: Int? = nil
    ) -> ATHLTHCrossDeviceWorkoutSnapshot {
        ATHLTHCrossDeviceWorkoutSnapshot(
            sessionID: UUID(),
            kind: "running",
            title: "4 × 4",
            startedAt: Date(timeIntervalSince1970: 460),
            elapsedSeconds: elapsed,
            distanceMeters: 1_400,
            currentStep: "Effort 2",
            nextStep: "Recovery",
            completedSets: completedSets,
            totalSets: totalSets,
            paused: paused,
            runningIntervalOrdinal: 2,
            runningIntervalTotal: 4,
            runningInRecovery: false,
            runningStepRemainingSeconds: stepRemaining,
            capturedAt: capturedAt
        )
    }

    func testPresenceHeartbeatRefreshesOnSessionSourceAndExpiryWithoutSlowingMetrics() {
        let id = UUID(), now = Date(timeIntervalSince1970: 1000)
        func needs(_ candidate: UUID, _ source: String, _ last: Date?) -> Bool {
            ATHLTHCrossDevicePresenceRefreshPolicy.needsWrite(sessionID: candidate, source: source,
                previousSessionID: id, previousSource: "watch", previousWrite: last, now: now)
        }
        XCTAssertFalse(needs(id, "watch", now.addingTimeInterval(-4)))
        XCTAssertFalse(needs(id, "watch", now.addingTimeInterval(-11)))
        XCTAssertTrue(needs(id, "watch", now.addingTimeInterval(-12)))
        XCTAssertTrue(needs(id, "watch", now.addingTimeInterval(1)))
        XCTAssertTrue(needs(id, "watch", nil))
        XCTAssertTrue(needs(UUID(), "watch", now))
        XCTAssertTrue(needs(id, "iphone", now))
    }

    func testStrengthSpectatorUsesActiveClockNotWallTime() {
        let started = Date(timeIntervalSince1970: 1_900_000_000)
        let id = UUID()
        let state = ATHLTHWorkoutSessionState(
            workoutID: id, plannedSessionID: nil,
            recordingOwner: .iPhone, activity: .strength,
            phase: .paused, engine: .strength,
            startedAt: started, activeElapsedSeconds: 45,
            stageIndex: 1, stageCount: 4
        )
        let view = ATHLTHStrengthSpectatorLivePolicy.resolve(
            workoutID: id, startedAt: started,
            recordingOwner: .iPhone, local: state,
            journalElapsedSeconds: 180, mirror: nil, accountID: UUID(),
            at: started.addingTimeInterval(900)
        )
        XCTAssertEqual(view.elapsedSeconds, 45)
        XCTAssertEqual(view.kind, "strength")
        XCTAssertTrue(view.paused)
        let recovered = ATHLTHStrengthSpectatorLivePolicy.resolve(
            workoutID: id, startedAt: started,
            recordingOwner: .iPhone, local: nil,
            journalElapsedSeconds: 50, mirror: nil, accountID: UUID(),
            at: started.addingTimeInterval(900)
        )
        XCTAssertEqual(recovered.elapsedSeconds, 50)
        XCTAssertEqual(recovered.kind, "strength")
    }

    func testStrengthSpectatorTrustsOnlyMatchingWatchHybridPhase() throws {
        let started = Date(timeIntervalSince1970: 1_900_000_000)
        let owner = UUID(), id = UUID()
        let state = ATHLTHWorkoutSessionState(
            workoutID: id, plannedSessionID: nil,
            recordingOwner: .appleWatch, activity: .strength,
            phase: .work, engine: .strength,
            startedAt: started, activeElapsedSeconds: 60,
            stageIndex: 0, stageCount: 4
        )
        var mirror = WatchWorkoutLiveSnapshot(
            kind: .strength, state: .running, startedAt: started,
            capturedAt: started.addingTimeInterval(180),
            elapsedTime: 165, heartRate: 155,
            activeCalories: 55, distanceMeters: 800,
            averageHeartRate: nil, maxHeartRate: nil,
            routePointCount: 0
        )
        mirror.strengthWorkoutID = id
        mirror.universalWorkoutID = id
        mirror.accountOwnerID = owner
        mirror.strengthHybridRunningActive = true
        let at = mirror.capturedAt
        func resolve(_ snapshot: WatchWorkoutLiveSnapshot?,
                     for account: UUID = owner,
                     at date: Date = started.addingTimeInterval(180))
            -> ATHLTHStrengthSpectatorPresentation {
            ATHLTHStrengthSpectatorLivePolicy.resolve(
                workoutID: id, startedAt: started,
                recordingOwner: .appleWatch, local: state,
                journalElapsedSeconds: 60, mirror: snapshot,
                accountID: account, at: date
            )
        }

        let running = resolve(mirror)
        XCTAssertEqual(running.kind, "running")
        XCTAssertEqual(running.elapsedSeconds, 165)
        XCTAssertFalse(running.paused)
        mirror.strengthHybridRunningActive = false
        mirror.strengthRecoveryActive = true
        let rest = resolve(mirror)
        XCTAssertEqual(rest.kind, "recovery")
        XCTAssertEqual(rest.elapsedSeconds, 165)
        mirror.state = .paused
        XCTAssertTrue(resolve(mirror).paused)
        XCTAssertEqual(resolve(mirror).kind, "recovery")

        XCTAssertEqual(resolve(mirror, for: UUID()).kind, "strength")
        XCTAssertEqual(resolve(mirror, for: UUID()).elapsedSeconds, 60)
        XCTAssertEqual(resolve(mirror, at: at.addingTimeInterval(60)).kind,
                       "strength")
        mirror.state = .running
        mirror.universalWorkoutID = UUID()
        XCTAssertEqual(resolve(mirror).kind, "strength")
        // Matching a timestamp alone is never permission to take over
        // a new or unrelated strength session.
        mirror.universalWorkoutID = id
        mirror.strengthWorkoutID = UUID()
        XCTAssertEqual(resolve(mirror).kind, "strength")
    }

    func testTimerExtrapolatesOnlyBrieflyAndNeverPastSourceTTL() {
        let now = Date(timeIntervalSince1970: 1_020)
        let remote = snapshot()
        XCTAssertEqual(ATHLTHiPadLiveMetrics.elapsed(remote, at: now), 548)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.remaining(remote, at: now), 62)
        XCTAssertTrue(ATHLTHiPadLiveMetrics.isDelayed(remote, at: now))
        XCTAssertEqual(ATHLTHiPadLiveMetrics.duration(548), "09:08")
    }

    func testUnknownOrFutureSourceStateDoesNotAdvanceIPadClock() {
        let now = Date(timeIntervalSince1970: 1_000)
        var frame = snapshot(paused: nil, capturedAt: now, stepRemaining: 70)
        frame.strengthRestEndsAt = now.addingTimeInterval(70)
        let later = now.addingTimeInterval(5)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.elapsed(frame, at: later), 540)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.remaining(frame, at: later), 70)
        XCTAssertEqual(ATHLTHGymModeClock.restRemaining(frame, at: later), 70)
        frame.paused = false
        XCTAssertEqual(ATHLTHiPadLiveMetrics.elapsed(frame, at: now.addingTimeInterval(-10)), 540)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.remaining(frame, at: later), 65)
        XCTAssertEqual(ATHLTHGymModeClock.restRemaining(frame, at: later), 65)
        frame.capturedAt = nil
        XCTAssertEqual(ATHLTHiPadLiveMetrics.elapsed(frame, at: later), 540)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.remaining(frame, at: later), 70)
    }

    func testPausePreservesRecordedElapsedAndCountdown() {
        let now = Date(timeIntervalSince1970: 1_030)
        let paused = snapshot(paused: true)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.elapsed(paused, at: now), 540)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.remaining(paused, at: now), 70)
    }

    func testMissingSensorDataDoesNotInventNumbers() {
        XCTAssertEqual(ATHLTHiPadLiveMetrics.heartRate(nil), "—")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.pace(nil), "—")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.calories(nil), "—")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.distance(nil), "—")
        XCTAssertNil(ATHLTHiPadLiveMetrics.normalized(Double.nan))
        XCTAssertNil(ATHLTHiPadLiveMetrics.normalized(5))
    }

    func testAveragePaceUsesActualDistanceAndElapsed() {
        let workout = snapshot(elapsed: 600)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.averagePace(workout), "7:09")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.pace(300), "5:00")
    }

    func testOlderPrivateSnapshotDecodesWithoutNewOptionalTelemetry() throws {
        let original = snapshot()
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(
            ATHLTHCrossDeviceWorkoutSnapshot.self, from: encoded
        )
        XCTAssertNil(decoded.sourceDevice)
        XCTAssertNil(decoded.heartRateBPM)
        XCTAssertNil(decoded.currentPaceSecondsPerKilometer)
        XCTAssertEqual(decoded.elapsedSeconds, 540)
        XCTAssertEqual(decoded.runningIntervalOrdinal, 2)
    }

    @MainActor
    func testIpadReceivesExplicitStrengthLoadBasisOnlyWhenKnown() throws {
        var workout = snapshot()
        workout.strengthLoadBasisRaw = "kilogramsPerHand"
        workout.strengthWeightKilograms = 18
        // Only strength workouts should carry a strength-specific weight
        // interpretation into the spectator payload.
        let running = ATHLTHCrossDeviceWorkoutStore.boundedSpectatorSnapshot(
            workout
        )
        XCTAssertNil(running.strengthLoadBasisRaw)

        let data = try JSONEncoder().encode(workout)
        var decoded = try JSONDecoder().decode(
            ATHLTHCrossDeviceWorkoutSnapshot.self, from: data
        )
        decoded = ATHLTHCrossDeviceWorkoutSnapshot(
            sessionID: decoded.sessionID,
            kind: "strength",
            title: decoded.title,
            startedAt: decoded.startedAt,
            elapsedSeconds: decoded.elapsedSeconds,
            distanceMeters: nil,
            currentStep: "Shoulder press",
            nextStep: nil,
            completedSets: 1,
            totalSets: 3,
            strengthWeightKilograms: 18,
            strengthLoadBasisRaw: "kilogramsPerHand"
        )
        let bounded = ATHLTHCrossDeviceWorkoutStore.boundedSpectatorSnapshot(
            decoded
        )
        XCTAssertEqual(bounded.strengthLoadBasisRaw, "kilogramsPerHand")
        XCTAssertEqual(
            bounded.strengthLoadBasisRaw.flatMap(
                ATHLTHStrengthLoadBasis.init(rawValue:)
            ),
            .kilogramsPerHand
        )
    }

    @MainActor
    func testIpadRejectsUnknownOrInventedWeightBasis() {
        var workout = ATHLTHCrossDeviceWorkoutSnapshot(
            sessionID: UUID(),
            kind: "strength",
            title: "Strength",
            startedAt: Date(),
            elapsedSeconds: 90,
            distanceMeters: nil,
            currentStep: "Press",
            nextStep: nil,
            completedSets: 0,
            totalSets: 3
        )
        XCTAssertNil(workout.strengthLoadBasisRaw)
        workout.strengthLoadBasisRaw = "unsupported"
        XCTAssertNil(ATHLTHCrossDeviceWorkoutStore.boundedSpectatorSnapshot(
            workout
        ).strengthLoadBasisRaw)
        workout.strengthLoadBasisRaw = "totalKilograms"
        XCTAssertEqual(ATHLTHCrossDeviceWorkoutStore.boundedSpectatorSnapshot(
            workout
        ).strengthLoadBasisRaw, "totalKilograms")
    }

    @MainActor
    func testPrivateIpadStrengthSyncPreservesWeightBasisWithoutGuessingLegacy() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil)
        var exercise = Exercise(
            id: UUID(), origin: .custom, ownerID: UUID(),
            name: "Dumbbell Press", instructions: [],
            primaryMuscles: ["shoulders"], secondaryMuscles: [],
            equipment: ["dumbbells"], imageURL: nil,
            isVisibleOutsideOwnerLibrary: false
        )
        exercise.coachLoadBasis = .kilogramsPerHand
        store.appendExercise(
            exercise, sets: 2, reps: 8,
            targetWeightKilograms: 20, restSeconds: 0
        )
        let snapshot = try XCTUnwrap(
            ATHLTHPrivateLiveStrengthSnapshot.make(from: store)
        )
        XCTAssertEqual(snapshot.plannedLoadBasisRaw, "kilogramsPerHand")
        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(
            ATHLTHPrivateLiveStrengthSnapshot.self, from: encoded
        )
        XCTAssertEqual(decoded.plannedLoadBasisRaw, "kilogramsPerHand")

        // A previous app version has no such field; nil is intentional.
        var dictionary = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        dictionary.removeValue(forKey: "plannedLoadBasisRaw")
        let legacy = try JSONDecoder().decode(
            ATHLTHPrivateLiveStrengthSnapshot.self,
            from: JSONSerialization.data(withJSONObject: dictionary)
        )
        XCTAssertNil(legacy.plannedLoadBasisRaw)
        XCTAssertEqual(legacy.plannedWeightKilograms, 20)
    }

    func testStrengthSetsAreReadOnlyAndNeverExceedTotal() {
        let workout = snapshot(completedSets: 12, totalSets: 10)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.sets(workout), "10 / 10")
    }

    func testLiveViewPermissionCannotTransferFromPreviousWorkout() {
        let now = Date(timeIntervalSince1970: 2_100_000_000)
        let owner = UUID()
        var request = ATHLTHLiveViewRequest(
            userID: owner, requestID: UUID(),
            requestedAt: now.addingTimeInterval(-20),
            expiresAt: now.addingTimeInterval(90),
            status: "pending", respondedAt: nil, approvedSessionID: nil
        )
        XCTAssertTrue(ATHLTHLiveViewSessionRequestPolicy.mayPromptOwner(
            request, accountID: owner,
            sourceStartedAt: now.addingTimeInterval(-50), at: now
        ))
        XCTAssertFalse(ATHLTHLiveViewSessionRequestPolicy.mayPromptOwner(
            request, accountID: owner,
            sourceStartedAt: now.addingTimeInterval(-5), at: now
        ))
        XCTAssertFalse(ATHLTHLiveViewSessionRequestPolicy.mayPromptOwner(
            request, accountID: UUID(),
            sourceStartedAt: now.addingTimeInterval(-50), at: now
        ))
        request.status = "denied"
        XCTAssertFalse(ATHLTHLiveViewSessionRequestPolicy.mayPromptOwner(
            request, accountID: owner,
            sourceStartedAt: now.addingTimeInterval(-50), at: now
        ))
    }


    @MainActor
    func testPrivateStrengthMirrorCountsSkippedEMOMOnlyOnce() throws {
        let id = UUID()
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: "Squat",
            exerciseSlug: "squat", distanceMeters: nil,
            repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: 20, loadNote: nil,
            notes: nil, phase: .main
        )
        block.groupID = id
        block.groupKind = .emom
        block.groupRounds = 1
        block.groupClockSeconds = 60
        var plan = PlannedSession(
            id: UUID(), title: "iPad mirror", kind: .strength,
            scheduledStart: nil, durationMinutes: 5,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        plan.workoutBlocks = [block]
        let store = StrengthWorkoutStore()
        store.start(session: plan, watchSessionID: nil, trackingMode: .advanced, captureDevice: .iPhone)
        XCTAssertTrue(store.skipCurrentSet())
        let snapshot = try XCTUnwrap(
            ATHLTHPrivateLiveStrengthSnapshot.make(from: store)
        )
        XCTAssertEqual(snapshot.totalPlannedSets, 1)
        XCTAssertEqual(snapshot.skippedSets, 1)
        XCTAssertEqual(snapshot.exercises.first?.plannedSets, 1)
        XCTAssertEqual(snapshot.exercises.first?.skippedSets, 1)
        XCTAssertEqual(snapshot.completedSets, 0)
    }


    func testIpadReconnectAcceptsOnlyFreshOwnerApprovedTelemetry() {
        let now = Date(timeIntervalSince1970: 2_100_000_000)
        var remote = ATHLTHCrossDeviceWorkoutSnapshot(
            sessionID: UUID(), kind: "strength", title: "Strength",
            startedAt: now.addingTimeInterval(-600), elapsedSeconds: 600,
            distanceMeters: nil, currentStep: "Squat", nextStep: nil,
            completedSets: 2, totalSets: 6
        )
        remote.capturedAt = now.addingTimeInterval(-3)
        XCTAssertTrue(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            remote,
            updatedAt: now.addingTimeInterval(-2),
            expiresAt: now.addingTimeInterval(28),
            at: now
        ))
        remote.capturedAt = now.addingTimeInterval(-80)
        XCTAssertFalse(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            remote,
            updatedAt: now.addingTimeInterval(-1),
            expiresAt: now.addingTimeInterval(28),
            at: now
        ), "A relay heartbeat must not revive an old Watch sensor snapshot.")
        remote.capturedAt = now.addingTimeInterval(-2)
        XCTAssertFalse(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            remote,
            updatedAt: now.addingTimeInterval(-40),
            expiresAt: now.addingTimeInterval(28),
            at: now
        ))
        XCTAssertFalse(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            remote,
            updatedAt: now.addingTimeInterval(-1),
            expiresAt: now.addingTimeInterval(-1),
            at: now
        ))
    }

    func testLegacyIpadSnapshotWithoutCaptureDateUsesOnlyFreshHeartbeat() {
        let now = Date(timeIntervalSince1970: 2_100_000_000)
        let old = ATHLTHCrossDeviceWorkoutSnapshot(
            sessionID: UUID(), kind: "running", title: "Run",
            startedAt: now.addingTimeInterval(-120),
            elapsedSeconds: 120, distanceMeters: 500,
            currentStep: nil, nextStep: nil,
            completedSets: nil, totalSets: nil
        )
        XCTAssertNil(old.capturedAt)
        XCTAssertTrue(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            old, updatedAt: now.addingTimeInterval(-5),
            expiresAt: now.addingTimeInterval(25), at: now
        ))
        XCTAssertFalse(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            old, updatedAt: now.addingTimeInterval(-50),
            expiresAt: now.addingTimeInterval(25), at: now
        ))
        var invalid = old
        invalid.elapsedSeconds = .infinity
        XCTAssertFalse(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            invalid, updatedAt: now.addingTimeInterval(-1),
            expiresAt: now.addingTimeInterval(25), at: now
        ))
    }


    func testWatchSpectatorKeepsOneSessionIDAfterReconnect() throws {
        let owner = UUID()
        let workoutID = UUID()
        let start = Date(timeIntervalSince1970: 1_900_000_000)
        var mirror = WatchWorkoutLiveSnapshot(
            kind: .cycling, state: .running,
            startedAt: start, capturedAt: start.addingTimeInterval(60),
            elapsedTime: 45, heartRate: 120,
            activeCalories: 30, distanceMeters: 100,
            averageHeartRate: nil, maxHeartRate: nil,
            routePointCount: 0
        )
        mirror.accountOwnerID = owner
        mirror.universalWorkoutID = workoutID
        XCTAssertTrue(ATHLTHWatchSpectatorSessionPolicy.canRelay(
            mirror, to: owner
        ))
        XCTAssertEqual(
            ATHLTHWatchSpectatorSessionPolicy.verifiedID(mirror), workoutID
        )
        mirror.state = .paused
        mirror.capturedAt = start.addingTimeInterval(120)
        XCTAssertEqual(
            ATHLTHWatchSpectatorSessionPolicy.verifiedID(mirror), workoutID
        )
        XCTAssertFalse(ATHLTHWatchSpectatorSessionPolicy.canRelay(
            mirror, to: UUID()
        ))
        XCTAssertFalse(ATHLTHWatchSpectatorSessionPolicy.canRelay(
            mirror, to: nil
        ))
        mirror.accountOwnerID = nil
        XCTAssertFalse(ATHLTHWatchSpectatorSessionPolicy.canRelay(
            mirror, to: owner
        ))
    }

    func testWatchSpectatorAndUniversalLiveAgreeOnActiveSport() throws {
        let owner = UUID(), workoutID = UUID()
        let started = Date(timeIntervalSince1970: 1_900_000_000)
        let recordedAt = started.addingTimeInterval(110)
        for kind: WatchWorkoutKind in [
            .running, .walking, .strength, .cycling, .rowing,
            .stairClimbing, .hiit, .functional, .yoga, .other
        ] {
            var mirror = WatchWorkoutLiveSnapshot(
                kind: kind, state: .running, startedAt: started,
                capturedAt: recordedAt, elapsedTime: 95,
                heartRate: 120, activeCalories: 20, distanceMeters: 0,
                averageHeartRate: nil, maxHeartRate: nil, routePointCount: 0
            )
            mirror.accountOwnerID = owner
            mirror.universalWorkoutID = workoutID
            if kind == .strength { mirror.strengthWorkoutID = workoutID }
            let live = try XCTUnwrap(
                ATHLTHUniversalActiveCapture.mirroredWatch(
                    mirror, for: owner, at: recordedAt
                )
            )
            XCTAssertEqual(
                ATHLTHWatchSpectatorSessionPolicy.activeCategory(mirror),
                live.activityCategory, kind.rawValue
            )
            if kind == .strength {
                mirror.strengthHybridRunningActive = true
                XCTAssertEqual(
                    ATHLTHWatchSpectatorSessionPolicy.activeCategory(mirror),
                    "running"
                )
                mirror.strengthRecoveryActive = true
                XCTAssertEqual(
                    ATHLTHWatchSpectatorSessionPolicy.activeCategory(mirror),
                    "recovery"
                )
                mirror.strengthRecoveryActive = false
                mirror.strengthHybridRunningActive = false
                XCTAssertEqual(
                    ATHLTHWatchSpectatorSessionPolicy.activeCategory(mirror),
                    "strength"
                )
            }
        }
    }

    func testWatchSpectatorNeverInventsMeasuredHybridPace() {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        var mirror = WatchWorkoutLiveSnapshot(
            kind: .strength, state: .running, startedAt: now,
            capturedAt: now.addingTimeInterval(30), elapsedTime: 20,
            heartRate: 120, activeCalories: 10, distanceMeters: 0,
            averageHeartRate: nil, maxHeartRate: nil, routePointCount: 0
        )
        mirror.strengthHybridRunningActive = true
        mirror.currentPaceSecondsPerKilometer = 290
        XCTAssertEqual(
            ATHLTHWatchSpectatorSessionPolicy.activeCategory(mirror), "running"
        )
        XCTAssertNil(ATHLTHWatchSpectatorSessionPolicy.measuredPace(mirror),
                     "Strength HealthKit cannot prove running pace")
        mirror.kind = .running
        mirror.coachPaceSampleAt = mirror.capturedAt
        XCTAssertEqual(
            ATHLTHWatchSpectatorSessionPolicy.measuredPace(
                mirror, at: mirror.capturedAt
            ), 290
        )
        mirror.kind = .walking
        XCTAssertEqual(
            ATHLTHWatchSpectatorSessionPolicy.measuredPace(
                mirror, at: mirror.capturedAt
            ), 290
        )
        mirror.kind = .cycling
        XCTAssertNil(ATHLTHWatchSpectatorSessionPolicy.measuredPace(mirror))
        mirror.kind = .running
        mirror.currentPaceSecondsPerKilometer = .infinity
        XCTAssertNil(ATHLTHWatchSpectatorSessionPolicy.measuredPace(mirror))
        mirror.currentPaceSecondsPerKilometer = -3
        XCTAssertNil(ATHLTHWatchSpectatorSessionPolicy.measuredPace(mirror))
    }

    func testOneWatchSensorProvenanceForAllLiveAndCoachSports() throws {
        let started = Date(timeIntervalSince1970: 1_900_000_000)
        let now = started.addingTimeInterval(140)
        for kind in WatchWorkoutKind.allCases {
            var watch = WatchWorkoutLiveSnapshot(
                kind: kind, state: .running, startedAt: started,
                capturedAt: now, elapsedTime: 130,
                heartRate: 142, activeCalories: 95,
                distanceMeters: 3_200, averageHeartRate: nil,
                maxHeartRate: nil, routePointCount: 0
            )
            watch.coachHeartRateSampleAt = now.addingTimeInterval(-2)
            watch.coachPaceSampleAt = now.addingTimeInterval(-2)
            watch.currentPaceSecondsPerKilometer = 305

            XCTAssertEqual(
                ATHLTHWatchVerifiedLiveMetrics.measuredDistanceMeters(
                    from: watch
                ) != nil,
                kind.supportsDistanceMetric,
                "No fictional distance for \(kind.rawValue)"
            )
            XCTAssertEqual(
                ATHLTHWatchVerifiedLiveMetrics.measuredPaceSecondsPerKilometer(
                    from: watch, at: now
                ),
                (kind == .running || kind == .walking) ? 305 : nil,
                "Only native run/walk may claim measured pace"
            )
            XCTAssertEqual(
                ATHLTHWatchSpectatorSessionPolicy.measuredPace(
                    watch, at: now
                ),
                ATHLTHWatchVerifiedLiveMetrics.measuredPaceSecondsPerKilometer(
                    from: watch, at: now
                )
            )
            XCTAssertEqual(
                ATHLTHWatchVerifiedLiveMetrics.measuredHeartRateBPM(
                    from: watch, at: now
                ), 142
            )
            XCTAssertEqual(
                ATHLTHWatchVerifiedLiveMetrics.measuredActiveCalories(
                    from: watch
                ), 95
            )

            // The active running segment inside a strength HealthKit
            // recording is still a STRENGTH sensor source.
            if kind == .strength {
                watch.strengthHybridRunningActive = true
                XCTAssertEqual(
                    ATHLTHWatchLiveSportPolicy.activityCategory(watch),
                    "running"
                )
                XCTAssertNil(
                    ATHLTHWatchVerifiedLiveMetrics
                        .measuredPaceSecondsPerKilometer(from: watch, at: now)
                )
                XCTAssertNil(
                    ATHLTHWatchVerifiedLiveMetrics
                        .measuredDistanceMeters(from: watch)
                )
            }
        }
    }

    func testOldAndStaleWatchSensorsDoNotMasqueradeAsMeasured() {
        let now = Date(timeIntervalSince1970: 1_900_000_150)
        var watch = WatchWorkoutLiveSnapshot(
            kind: .running, state: .running,
            startedAt: now.addingTimeInterval(-120),
            capturedAt: now, elapsedTime: 110, heartRate: 150,
            activeCalories: 25, distanceMeters: 500,
            averageHeartRate: nil, maxHeartRate: nil,
            routePointCount: 0
        )
        watch.currentPaceSecondsPerKilometer = 300
        XCTAssertNil(
            ATHLTHWatchVerifiedLiveMetrics.measuredPaceSecondsPerKilometer(
                from: watch, at: now
            )
        )
        XCTAssertNil(
            ATHLTHWatchVerifiedLiveMetrics.measuredHeartRateBPM(
                from: watch, at: now
            )
        )
        watch.coachPaceSampleAt = now.addingTimeInterval(-10)
        watch.coachHeartRateSampleAt = now.addingTimeInterval(-14)
        XCTAssertNil(
            ATHLTHWatchVerifiedLiveMetrics.measuredPaceSecondsPerKilometer(
                from: watch, at: now
            )
        )
        XCTAssertNil(
            ATHLTHWatchVerifiedLiveMetrics.measuredHeartRateBPM(
                from: watch, at: now
            )
        )
        watch.coachPaceSampleAt = now.addingTimeInterval(-1)
        watch.coachHeartRateSampleAt = now.addingTimeInterval(-1)
        XCTAssertEqual(
            ATHLTHWatchVerifiedLiveMetrics.measuredPaceSecondsPerKilometer(
                from: watch, at: now
            ), 300
        )
        XCTAssertEqual(
            ATHLTHWatchVerifiedLiveMetrics.measuredHeartRateBPM(
                from: watch, at: now
            ), 150
        )
        watch.currentPaceSecondsPerKilometer = .infinity
        watch.activeCalories = .nan
        watch.distanceMeters = .infinity
        XCTAssertNil(
            ATHLTHWatchVerifiedLiveMetrics.measuredPaceSecondsPerKilometer(
                from: watch, at: now
            )
        )
        XCTAssertNil(
            ATHLTHWatchVerifiedLiveMetrics.measuredActiveCalories(from: watch)
        )
        XCTAssertNil(
            ATHLTHWatchVerifiedLiveMetrics.measuredDistanceMeters(from: watch)
        )
    }

    func testWatchSpectatorRejectsConflictingStrengthIDs() {
        var mirror = WatchWorkoutLiveSnapshot(
            kind: .strength, state: .running,
            startedAt: Date(), capturedAt: Date(),
            elapsedTime: 10, heartRate: 100, activeCalories: 5,
            distanceMeters: 0, averageHeartRate: nil,
            maxHeartRate: nil, routePointCount: 0
        )
        mirror.strengthWorkoutID = UUID()
        mirror.universalWorkoutID = UUID()
        XCTAssertTrue(
            ATHLTHWatchSpectatorSessionPolicy.hasContradictoryIdentity(mirror)
        )
        XCTAssertNil(ATHLTHWatchSpectatorSessionPolicy.verifiedID(mirror))
        mirror.universalWorkoutID = mirror.strengthWorkoutID
        XCTAssertFalse(
            ATHLTHWatchSpectatorSessionPolicy.hasContradictoryIdentity(mirror)
        )
        XCTAssertEqual(
            ATHLTHWatchSpectatorSessionPolicy.verifiedID(mirror),
            mirror.strengthWorkoutID
        )
    }



    @MainActor
    func testManualAndStructuredSpectatorsCannotPublishFakeSensors() {
        for evidence in ["manualTimer", "structuredManual"] {
            var source = snapshot()
            source.captureEvidence = evidence
            source.heartRateBPM = 155
            source.activeCalories = 160
            source.currentPaceSecondsPerKilometer = 270
            source.liveLatitude = 63.4
            source.liveLongitude = 10.4
            source.livePositionAt = .now
            let result = ATHLTHCrossDeviceWorkoutStore.boundedSpectatorSnapshot(
                source
            )
            XCTAssertEqual(result.sessionID, source.sessionID)
            XCTAssertEqual(result.elapsedSeconds, source.elapsedSeconds)
            XCTAssertNil(result.distanceMeters)
            XCTAssertNil(result.heartRateBPM)
            XCTAssertNil(result.activeCalories)
            XCTAssertNil(result.currentPaceSecondsPerKilometer)
            XCTAssertNil(result.liveLatitude)
            XCTAssertNil(result.liveLongitude)
            XCTAssertNil(result.livePositionAt)
        }
    }

    @MainActor
    func testSportsCannotAccidentallyInheritRunningPaceInIpadRelay() {
        for sport in ["cycling", "rowing", "hiit", "functional", "yoga", "strength"] {
            var source = ATHLTHCrossDeviceWorkoutSnapshot(
                sessionID: UUID(), kind: sport, title: sport,
                startedAt: Date(), elapsedSeconds: 1200,
                distanceMeters: 4000,
                currentStep: nil, nextStep: nil,
                completedSets: nil, totalSets: nil
            )
            source.captureEvidence = "watchHealthKit"
            source.currentPaceSecondsPerKilometer = 280
            source.targetPaceSecondsPerKilometer = 300
            let result = ATHLTHCrossDeviceWorkoutStore.boundedSpectatorSnapshot(source)
            XCTAssertNil(result.currentPaceSecondsPerKilometer, sport)
            XCTAssertNil(result.targetPaceSecondsPerKilometer, sport)
            if !ATHLTHSpectatorSportMetricPolicy.supportsDistance(sport) {
                XCTAssertNil(result.distanceMeters, sport)
            }
        }
        XCTAssertTrue(ATHLTHSpectatorSportMetricPolicy.supportsDistance("cycling"))
        XCTAssertTrue(ATHLTHSpectatorSportMetricPolicy.supportsDistance("rowing"))
        XCTAssertFalse(ATHLTHSpectatorSportMetricPolicy.supportsRunningPace("cycling"))
        XCTAssertFalse(ATHLTHSpectatorSportMetricPolicy.supportsDistance("yoga"))
    }

    func testOptionalEvidenceSurvivesOldSnapshotDecoding() throws {
        let old = try JSONEncoder().encode(snapshot())
        let read = try JSONDecoder().decode(ATHLTHCrossDeviceWorkoutSnapshot.self, from: old)
        XCTAssertNil(read.captureEvidence)
    }


    @MainActor
    func testIpadCyclingAndRowingUseSportSpecificAverageUnits() {
        func sensorSport(_ category: String, meters: Double, elapsed: Double)
            -> ATHLTHCrossDeviceWorkoutSnapshot {
            var s = ATHLTHCrossDeviceWorkoutSnapshot(
                sessionID: UUID(), kind: category, title: category,
                startedAt: Date(), elapsedSeconds: elapsed,
                distanceMeters: meters, currentStep: nil, nextStep: nil,
                completedSets: nil, totalSets: nil
            )
            s.captureEvidence = "watchHealthKit"
            return ATHLTHCrossDeviceWorkoutStore.boundedSpectatorSnapshot(s)
        }
        let cycling = sensorSport("cycling", meters: 30_000, elapsed: 3_600)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.averageSpeed(cycling), "30.0")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.averageRowingSplit(cycling), "—")
        let rowing = sensorSport("rowing", meters: 5_000, elapsed: 1_200)
        XCTAssertEqual(ATHLTHiPadLiveMetrics.averageRowingSplit(rowing), "2:00")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.averageSpeed(rowing), "—")
    }

    func testIpadManualSpectatorNeverInfersSportSpeedOrRowingSplit() {
        for category in ["cycling", "rowing"] {
            var s = ATHLTHCrossDeviceWorkoutSnapshot(
                sessionID: UUID(), kind: category, title: category,
                startedAt: Date(), elapsedSeconds: 500,
                distanceMeters: 3_000, currentStep: nil,
                nextStep: nil, completedSets: nil, totalSets: nil
            )
            s.captureEvidence = "manualTimer"
            XCTAssertEqual(ATHLTHiPadLiveMetrics.averageSpeed(s), "—")
            XCTAssertEqual(ATHLTHiPadLiveMetrics.averageRowingSplit(s), "—")
        }
    }


    func testEverySportUsesOneUniversalSpectatorSymbolPolicy() {
        for kind in [
            "running", "walking", "strength", "cycling", "rowing",
            "stairClimbing", "hiit", "circuit", "functional",
            "yoga", "mobility", "meditation", "sports", "other"
        ] {
            let snapshot = ATHLTHCrossDeviceWorkoutSnapshot(
                sessionID: UUID(), kind: kind, title: kind,
                startedAt: Date(), elapsedSeconds: 20,
                distanceMeters: nil, currentStep: nil, nextStep: nil,
                completedSets: nil, totalSets: nil
            )
            XCTAssertEqual(
                snapshot.symbol,
                ATHLTHWorkoutSportMode(category: kind).systemImage,
                kind
            )
        }
    }


    func testStructuredSpectatorRebuildsOriginalMixedWorkoutAfterRestart() throws {
        let owner = UUID(), id = UUID(), plan = UUID()
        let now = Date(timeIntervalSince1970: 1_900_000_300)
        let started = now.addingTimeInterval(-240)
        let cycling = WorkoutTemplateBlock(
            sequence: 1, kind: .note, title: "Cycle",
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: 300,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main
        )
        var tagged = cycling
        tagged.activityTag = "cycling"
        let strength = WorkoutTemplateBlock(
            sequence: 2, kind: .exercise, title: "Squats",
            exerciseSlug: "squat", distanceMeters: nil,
            repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: 60, loadNote: nil,
            notes: nil, phase: .main
        )
        let checkpoint = ATHLTHStructuredWorkoutCheckpoint(
            workoutID: id, sourcePlanID: plan, sourceTitle: "Mixed session",
            savedAt: now, startedAt: started,
            stepEnteredAt: started.addingTimeInterval(120),
            currentIndex: 1, completedIDs: [tagged.id],
            results: [:], modeStarts: [:],
            executionBlocks: [tagged, strength],
            emomWaiting: false, timedOutGroups: [],
            enteredReps: 0, enteredWeight: ""
        )
        let restored = try XCTUnwrap(
            ATHLTHLocalStructuredWorkoutStatus.restored(
                from: checkpoint, ownerID: owner
            )
        )
        XCTAssertEqual(restored.ownerID, owner)
        XCTAssertEqual(restored.workoutID, id)
        XCTAssertEqual(restored.kind, "strength")
        XCTAssertEqual(restored.title, "Mixed session")
        XCTAssertEqual(restored.completedCount, 1)
        let snapshot = try XCTUnwrap(
            ATHLTHStructuredSpectatorSnapshot.make(restored, at: now)
        )
        XCTAssertEqual(snapshot.sessionID, id)
        XCTAssertEqual(snapshot.kind, "strength")
        XCTAssertEqual(snapshot.elapsedSeconds, 240)
        XCTAssertEqual(snapshot.captureEvidence, "structuredManual")
        XCTAssertEqual(snapshot.currentStep, "Squats")
        XCTAssertNil(snapshot.distanceMeters)
        XCTAssertNil(snapshot.heartRateBPM)
        XCTAssertNil(snapshot.liveLatitude)
        XCTAssertEqual(snapshot.runningStepIndex, 1)
    }

    func testStructuredSpectatorRecoveryRetainsPausedClockAndNoFakeSensors() throws {
        let owner = UUID(), id = UUID()
        let started = Date(timeIntervalSince1970: 1_900_000_000)
        let step = WorkoutTemplateBlock(
            sequence: 1, kind: .note, title: "Yoga",
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: 600,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main
        )
        var yoga = step
        yoga.activityTag = "yoga"
        let saved = ATHLTHStructuredWorkoutCheckpoint(
            workoutID: id, savedAt: started.addingTimeInterval(180),
            startedAt: started, stepEnteredAt: started,
            currentIndex: 0, completedIDs: [], results: [:],
            modeStarts: [:], executionBlocks: [yoga],
            emomWaiting: false, timedOutGroups: [],
            enteredReps: 0, enteredWeight: "",
            pausedAt: started.addingTimeInterval(180),
            completedPauseSeconds: 0
        )
        let restored = try XCTUnwrap(
            ATHLTHLocalStructuredWorkoutStatus.restored(
                from: saved, ownerID: owner
            )
        )
        let snapshot = try XCTUnwrap(
            ATHLTHStructuredSpectatorSnapshot.make(
                restored, at: started.addingTimeInterval(360)
            )
        )
        XCTAssertTrue(snapshot.paused == true)
        XCTAssertEqual(snapshot.elapsedSeconds, 180)
        XCTAssertEqual(snapshot.kind, "yoga")
        XCTAssertFalse(snapshot.title.isEmpty) // Locale-specific fallback
        XCTAssertNil(snapshot.activeCalories)
        XCTAssertNil(snapshot.currentPaceSecondsPerKilometer)
    }


    func testStructuredSpectatorCannotRestoreInvalidOriginalCheckpoint() {
        let owner = UUID(), started = Date(timeIntervalSince1970: 1_900_000_000)
        let block = WorkoutTemplateBlock(
            sequence: 1, kind: .note, title: "Mobility",
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: 120,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main
        )
        let invalid = ATHLTHStructuredWorkoutCheckpoint(
            workoutID: UUID(), savedAt: started,
            startedAt: started, stepEnteredAt: started,
            currentIndex: 1, completedIDs: [], results: [:],
            modeStarts: [:], executionBlocks: [block],
            emomWaiting: false, timedOutGroups: [],
            enteredReps: 0, enteredWeight: ""
        )
        XCTAssertNil(ATHLTHLocalStructuredWorkoutStatus.restored(
            from: invalid, ownerID: owner
        ))
        var corruptPause = invalid
        corruptPause.currentIndex = 0
        corruptPause.completedPauseSeconds = -.infinity
        XCTAssertNil(ATHLTHLocalStructuredWorkoutStatus.restored(
            from: corruptPause, ownerID: owner
        ))
    }

    func testIPadAccessSheetSurvivesTransientPresenceHeartbeatGap() {
        XCTAssertTrue(ATHLTHiPadLiveAccessPresentationPolicy.retainsCard(
            signedIn: true, hasApprovedLive: false, hasPresence: true,
            sheetOpen: false, requestState: .idle
        ))
        XCTAssertTrue(ATHLTHiPadLiveAccessPresentationPolicy.retainsCard(
            signedIn: true, hasApprovedLive: false, hasPresence: false,
            sheetOpen: true, requestState: .pending
        ), "Permission sheet must not disappear when presence is polled")
        XCTAssertTrue(ATHLTHiPadLiveAccessPresentationPolicy.retainsCard(
            signedIn: true, hasApprovedLive: false, hasPresence: false,
            sheetOpen: false, requestState: .pending
        ), "Keep the resend path available until the request is resolved")
        XCTAssertTrue(ATHLTHiPadLiveAccessPresentationPolicy.retainsCard(
            signedIn: true, hasApprovedLive: false, hasPresence: false,
            sheetOpen: false, requestState: .sending
        ))
    }

    func testIPadAccessDoesNotRemainVisibleAfterAccountChangeOrIdle() {
        XCTAssertFalse(ATHLTHiPadLiveAccessPresentationPolicy.retainsCard(
            signedIn: false, hasApprovedLive: true, hasPresence: true,
            sheetOpen: true, requestState: .pending
        ), "Signing out must dismiss private-session controls")
        XCTAssertFalse(ATHLTHiPadLiveAccessPresentationPolicy.retainsCard(
            signedIn: true, hasApprovedLive: false, hasPresence: false,
            sheetOpen: false, requestState: .idle
        ), "Healthy idle iPad should not show a spurious live workout")
        XCTAssertFalse(ATHLTHiPadLiveAccessPresentationPolicy.retainsCard(
            signedIn: true, hasApprovedLive: false, hasPresence: false,
            sheetOpen: false, requestState: .approved
        ), "An old approval is not a live telemetry session")
    }

    func testTwoIPadLiveWindowsCannotDisableEachOthersKeepAwake() {
        var leases = ATHLTHiPadKeepAwakeLeaseState()
        let windowA = UUID(), windowB = UUID()
        XCTAssertNil(leases.setEnabled(
            false, for: windowA, currentIdleTimerDisabled: false
        ))
        XCTAssertEqual(leases.setEnabled(
            true, for: windowA, currentIdleTimerDisabled: false
        ), true)
        XCTAssertEqual(leases.setEnabled(
            true, for: windowB, currentIdleTimerDisabled: true
        ), true)
        XCTAssertEqual(leases.activeWindowIDs.count, 2)
        XCTAssertEqual(leases.setEnabled(
            false, for: windowA, currentIdleTimerDisabled: true
        ), true, "Closing one window must not lock the screen on the other")
        XCTAssertEqual(leases.setEnabled(
            false, for: windowB, currentIdleTimerDisabled: true
        ), false, "Only the last window restores the original app state")
        XCTAssertTrue(leases.activeWindowIDs.isEmpty)
        XCTAssertNil(leases.originalIdleTimerDisabled)
    }

    func testIPadKeepAwakeLeaseRestoresExistingScreenAwakeOwnership() {
        var leases = ATHLTHiPadKeepAwakeLeaseState()
        let first = UUID(), second = UUID()
        XCTAssertEqual(leases.setEnabled(
            true, for: first, currentIdleTimerDisabled: true
        ), true)
        XCTAssertEqual(leases.setEnabled(
            true, for: second, currentIdleTimerDisabled: true
        ), true)
        XCTAssertEqual(leases.setEnabled(
            false, for: first, currentIdleTimerDisabled: true
        ), true)
        XCTAssertEqual(leases.setEnabled(
            false, for: second, currentIdleTimerDisabled: true
        ), true, "Never clear an idle-timer disable set before iPad Live")
        XCTAssertNil(leases.setEnabled(
            false, for: first, currentIdleTimerDisabled: true
        ), "Duplicate disappear must not overwrite another subsystem")
    }

    func testIPadKeepAwakeReacquisitionUsesNewBaseline() {
        var leases = ATHLTHiPadKeepAwakeLeaseState()
        let token = UUID()
        XCTAssertEqual(leases.setEnabled(
            true, for: token, currentIdleTimerDisabled: false
        ), true)
        XCTAssertEqual(leases.setEnabled(
            false, for: token, currentIdleTimerDisabled: true
        ), false)
        XCTAssertEqual(leases.setEnabled(
            true, for: token, currentIdleTimerDisabled: true
        ), true)
        XCTAssertEqual(leases.setEnabled(
            false, for: token, currentIdleTimerDisabled: true
        ), true)
    }

    func testIPadLiveAccessRequestExpiresOfflineWithoutGrantingPermission() {
        let expires = Date(timeIntervalSince1970: 1_900_000_120)
        XCTAssertFalse(ATHLTHiPadLiveRequestExpiryPolicy.isExpired(
            state: .pending, expiry: expires,
            at: expires.addingTimeInterval(-1)
        ))
        XCTAssertTrue(ATHLTHiPadLiveRequestExpiryPolicy.isExpired(
            state: .pending, expiry: expires, at: expires
        ))
        XCTAssertTrue(ATHLTHiPadLiveRequestExpiryPolicy.isExpired(
            state: .sending, expiry: expires,
            at: expires.addingTimeInterval(20)
        ), "Even an unresolved server request must expire on the iPad")
        XCTAssertFalse(ATHLTHiPadLiveRequestExpiryPolicy.isExpired(
            state: .approved, expiry: expires,
            at: expires.addingTimeInterval(20)
        ), "A grant cannot be inferred from the local timer")
        XCTAssertFalse(ATHLTHiPadLiveRequestExpiryPolicy.isExpired(
            state: .pending, expiry: nil,
            at: expires.addingTimeInterval(20)
        ))
    }

    func testIPadKeepAwakeLeaseCanReleaseForBackgroundAndReacquire() {
        var leases = ATHLTHiPadKeepAwakeLeaseState()
        let a = UUID(), b = UUID()
        XCTAssertEqual(leases.setEnabled(
            true, for: a, currentIdleTimerDisabled: false
        ), true)
        XCTAssertEqual(leases.setEnabled(
            true, for: b, currentIdleTimerDisabled: true
        ), true)
        // One scene becomes inactive without its view disappearing.
        XCTAssertEqual(leases.setEnabled(
            false, for: a, currentIdleTimerDisabled: true
        ), true)
        XCTAssertEqual(leases.setEnabled(
            false, for: b, currentIdleTimerDisabled: true
        ), false)
        XCTAssertEqual(leases.setEnabled(
            true, for: a, currentIdleTimerDisabled: false
        ), true)
        XCTAssertEqual(leases.setEnabled(
            false, for: a, currentIdleTimerDisabled: true
        ), false)
    }

    func testMultipleIPadWindowsUseOneSharedSpectatorPoller() {
        var lease = ATHLTHCrossDevicePollingLease()
        let primary = UUID(), secondary = UUID(), third = UUID()
        XCTAssertTrue(lease.claim(primary))
        XCTAssertTrue(lease.claim(primary), "One scene may retain its lease")
        XCTAssertFalse(lease.claim(secondary),
                       "Second Stage Manager scene must not run duplicate polls")
        XCTAssertFalse(lease.claim(third))
        lease.release(secondary)
        XCTAssertEqual(lease.ownerToken, primary,
                       "A standby window cannot release an active poller")
        lease.release(primary)
        XCTAssertTrue(lease.claim(secondary),
                      "Remaining scene takes over after the owner disappears")
        lease.release(secondary)
        XCTAssertTrue(lease.claim(third))
    }

    func testSpectatorPollerLeaseResetInvalidatesOldAccount() {
        var lease = ATHLTHCrossDevicePollingLease()
        let priorAccountScene = UUID(), currentAccountScene = UUID()
        XCTAssertTrue(lease.claim(priorAccountScene))
        lease.reset()
        XCTAssertNil(lease.ownerToken)
        XCTAssertTrue(lease.claim(currentAccountScene))
        lease.release(priorAccountScene)
        XCTAssertEqual(lease.ownerToken, currentAccountScene,
                       "A previous account must never cancel new-account polling")
    }

    func testIPadExpiredLiveFrameDoesNotRewindToOlderNetworkData() {
        let now = Date(timeIntervalSince1970: 2_100_000_000)
        var current = snapshot()
        current.capturedAt = now.addingTimeInterval(-5)
        var older = current
        older.capturedAt = now.addingTimeInterval(-7)
        // Call the policy directly: function values erase Swift argument labels.
        XCTAssertEqual(ATHLTHCrossDeviceSnapshotOrderPolicy.decision(
            current: current, incoming: older,
            currentExpiry: now.addingTimeInterval(20), at: now
        ), .keepCurrent)
        XCTAssertEqual(ATHLTHCrossDeviceSnapshotOrderPolicy.decision(
            current: current, incoming: older,
            currentExpiry: now.addingTimeInterval(-1), at: now
        ), .clearExpired)
        XCTAssertEqual(ATHLTHCrossDeviceSnapshotOrderPolicy.decision(
            current: current, incoming: nil,
            currentExpiry: now.addingTimeInterval(20), at: now
        ), .acceptIncoming,
        "A revoked/expired database row must clear a previously live session")
        let newSession = ATHLTHCrossDeviceWorkoutSnapshot(
            sessionID: UUID(), kind: older.kind, title: older.title,
            startedAt: older.startedAt, elapsedSeconds: older.elapsedSeconds,
            distanceMeters: older.distanceMeters,
            currentStep: older.currentStep, nextStep: older.nextStep,
            completedSets: older.completedSets, totalSets: older.totalSets
        )
        XCTAssertEqual(ATHLTHCrossDeviceSnapshotOrderPolicy.decision(
            current: current, incoming: newSession,
            currentExpiry: now.addingTimeInterval(20), at: now
        ), .acceptIncoming, "A new source session can replace an old one")
    }

    func testIPadRejectsImpossibleElapsedAndNeverConvertsBadNumbers() {
        let now = Date(timeIntervalSince1970: 2_100_000_000)
        var remote = ATHLTHCrossDeviceWorkoutSnapshot(
            sessionID: UUID(), kind: "running", title: "Free run",
            startedAt: now.addingTimeInterval(-600),
            elapsedSeconds: 600, distanceMeters: 2000,
            currentStep: nil, nextStep: nil,
            completedSets: nil, totalSets: nil
        )
        remote.capturedAt = now.addingTimeInterval(-2)
        XCTAssertTrue(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            remote, updatedAt: now.addingTimeInterval(-1),
            expiresAt: now.addingTimeInterval(25), at: now
        ))
        remote.elapsedSeconds = 1_000_000_000
        XCTAssertFalse(ATHLTHCrossDeviceLiveReadPolicy.accepts(
            remote, updatedAt: now.addingTimeInterval(-1),
            expiresAt: now.addingTimeInterval(25), at: now
        ))
        XCTAssertEqual(ATHLTHiPadLiveMetrics.duration(.infinity), "—")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.duration(.nan), "—")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.duration(Double.greatestFiniteMagnitude), "—")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.calories(Double.greatestFiniteMagnitude), "—")
        XCTAssertEqual(ATHLTHiPadLiveMetrics.duration(0), "00:00")
    }

    func testIPadLiveSceneMinimizeSurvivesSnapshotLossAndReconnect() {
        var scene = ATHLTHiPadSceneLivePresentationState()
        let id = UUID()
        scene.receive(sessionID: id, autoExpand: true)
        XCTAssertTrue(scene.isExpanded)
        scene.minimize(sessionID: id)
        XCTAssertFalse(scene.isExpanded)
        scene.receive(sessionID: nil, autoExpand: false)
        scene.receive(sessionID: id, autoExpand: true)
        XCTAssertFalse(scene.isExpanded,
                       "Reconnecting the same session must respect manual minimize")
        scene.expand(sessionID: id)
        XCTAssertTrue(scene.isExpanded,
                      "Athlete can explicitly reopen the existing session")
    }

    func testIPadLiveScenesCannotExpandOrMinimizeEachOther() {
        var first = ATHLTHiPadSceneLivePresentationState()
        var second = ATHLTHiPadSceneLivePresentationState()
        let session = UUID()
        first.receive(sessionID: session, autoExpand: true)
        second.receive(sessionID: session, autoExpand: false)
        XCTAssertTrue(first.isExpanded)
        XCTAssertFalse(second.isExpanded)
        second.expand(sessionID: session)
        first.minimize(sessionID: session)
        XCTAssertFalse(first.isExpanded)
        XCTAssertTrue(second.isExpanded,
                      "A second Stage Manager window must remain open")
        second.receive(sessionID: UUID(), autoExpand: false)
        XCTAssertFalse(second.isExpanded)
    }

    func testGymGuideUsesActualExerciseAndLooksAheadOnlyDuringRecovery() {
        let first = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: "Squat",
            exerciseSlug: "squat", distanceMeters: nil,
            repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: 20, loadNote: nil, notes: nil, phase: .main
        )
        let rest = WorkoutTemplateBlock(
            sequence: 2, kind: .rest, title: "Rest",
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: 30,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main
        )
        let next = WorkoutTemplateBlock(
            sequence: 3, kind: .exercise, title: "Press",
            exerciseSlug: "press", distanceMeters: nil,
            repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: 10, loadNote: nil, notes: nil, phase: .main
        )
        let blocks = [first, rest, next]
        XCTAssertEqual(ATHLTHGymExerciseReference.select(blocks: blocks, index: 0)?.id, first.id)
        XCTAssertEqual(ATHLTHGymExerciseReference.select(blocks: blocks, index: 1)?.id, next.id)
        XCTAssertEqual(ATHLTHGymExerciseReference.make(blocks: blocks, index: 1)?.upcoming, true)
        XCTAssertNil(ATHLTHGymExerciseReference.select(blocks: [first, rest], index: 1))
        XCTAssertNil(ATHLTHGymExerciseReference.select(blocks: blocks, index: 3))
    }

    func testGymRingRequiresKnownDuration() {
        XCTAssertEqual(ATHLTHGymModeClock.fraction(remaining: 30, duration: 60), 0.5)
        XCTAssertEqual(ATHLTHGymModeClock.fraction(remaining: 0, duration: 60), 0)
        XCTAssertEqual(ATHLTHGymModeClock.fraction(remaining: 90, duration: 60), 1)
        XCTAssertNil(ATHLTHGymModeClock.fraction(remaining: 30, duration: nil))
        XCTAssertNil(ATHLTHGymModeClock.fraction(remaining: 30, duration: 0))
        XCTAssertNil(ATHLTHGymModeClock.fraction(remaining: .nan, duration: 60))
    }

    func testGymClockPrioritizesSourceRestAndNeverRunsPastExtrapolationLimit() {
        let now = Date(timeIntervalSince1970: 1_000)
        var frame = snapshot(capturedAt: now, stepRemaining: 70)
        frame.strengthRestEndsAt = now.addingTimeInterval(30)
        XCTAssertEqual(ATHLTHGymModeClock.countdown(frame, at: now), 30)
        XCTAssertEqual(ATHLTHGymModeClock.countdown(frame, at: now.addingTimeInterval(4)), 26)
        XCTAssertEqual(ATHLTHGymModeClock.countdown(frame, at: now.addingTimeInterval(60)), 22)
        frame.paused = true
        XCTAssertEqual(ATHLTHGymModeClock.countdown(frame, at: now.addingTimeInterval(4)), 30)
    }

    func testGymClockFallsBackToRealStepAndDoesNotInventCountdown() {
        let now = Date(timeIntervalSince1970: 1_000)
        var frame = snapshot(capturedAt: now, stepRemaining: 3)
        XCTAssertEqual(ATHLTHGymModeClock.countdown(frame, at: now.addingTimeInterval(8)), 0)
        frame.strengthRestEndsAt = now.addingTimeInterval(-1)
        XCTAssertNil(ATHLTHGymModeClock.restRemaining(frame, at: now))
        frame.runningStepRemainingSeconds = nil
        XCTAssertNil(ATHLTHGymModeClock.countdown(frame, at: now))
        frame.strengthRestEndsAt = now.addingTimeInterval(100_000)
        XCTAssertNil(ATHLTHGymModeClock.countdown(frame, at: now))
    }

    func testIPadControlRequiresFreshSnapshotAndCompatiblePauseState() {
        let now = Date(timeIntervalSince1970: 1_000)
        var frame = snapshot(capturedAt: now)
        let policy = ATHLTHiPadLiveMetrics.self
        XCTAssertFalse(policy.permitsControl(.pause, snapshot: frame, at: now))
        frame.controlGrantID = UUID()
        frame.supportedControls = [.pause, .resume, .next, .skipRest, .end]
        XCTAssertTrue(policy.permitsControl(.pause, snapshot: frame, at: now))
        XCTAssertTrue(policy.permitsControl(.next, snapshot: frame, at: now))
        XCTAssertFalse(policy.permitsControl(.resume, snapshot: frame, at: now))
        XCTAssertFalse(policy.permitsControl(.end, snapshot: frame, at: now.addingTimeInterval(15)))
        XCTAssertFalse(policy.permitsControl(.pause, snapshot: frame, at: now.addingTimeInterval(-6)))
        frame.paused = true
        XCTAssertFalse(policy.permitsControl(.pause, snapshot: frame, at: now))
        XCTAssertFalse(policy.permitsControl(.next, snapshot: frame, at: now))
        XCTAssertFalse(policy.permitsControl(.skipRest, snapshot: frame, at: now))
        XCTAssertTrue(policy.permitsControl(.resume, snapshot: frame, at: now))
        XCTAssertTrue(policy.permitsControl(.end, snapshot: frame, at: now))
        frame.paused = nil
        XCTAssertFalse(policy.permitsControl(.pause, snapshot: frame, at: now))
        frame.capturedAt = nil
        XCTAssertFalse(policy.permitsControl(.end, snapshot: frame, at: now))
    }

    func testRemoteControlRequiresOriginalAccountSessionDeviceGrantAndFreshCommand() {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        let account = UUID(), session = UUID(), grant = UUID()
        let command = ATHLTHRemoteWorkoutControlCommand(
            id: UUID(), userID: account, sessionID: session,
            targetDeviceID: "phone-a", grantID: grant, action: .pause,
            expectedStep: nil, expectedRestEnd: nil, requestedAt: now,
            expiresAt: now.addingTimeInterval(25))
        let policy = ATHLTHRemoteWorkoutControlPolicy.self
        XCTAssertTrue(policy.accepts(command, accountID: account, sessionID: session,
            deviceID: "phone-a", grantID: grant, available: [.pause, .end], at: now))
        XCTAssertFalse(policy.accepts(command, accountID: UUID(), sessionID: session,
            deviceID: "phone-a", grantID: grant, available: [.pause], at: now))
        XCTAssertFalse(policy.accepts(command, accountID: account, sessionID: UUID(),
            deviceID: "phone-a", grantID: grant, available: [.pause], at: now))
        XCTAssertFalse(policy.accepts(command, accountID: account, sessionID: session,
            deviceID: "phone-b", grantID: grant, available: [.pause], at: now))
        XCTAssertFalse(policy.accepts(command, accountID: account, sessionID: session,
            deviceID: "phone-a", grantID: UUID(), available: [.pause], at: now))
        XCTAssertFalse(policy.accepts(command, accountID: account, sessionID: session,
            deviceID: "phone-a", grantID: grant, available: [.resume], at: now))
        XCTAssertFalse(policy.accepts(command, accountID: account, sessionID: session,
            deviceID: "phone-a", grantID: grant, available: [.pause], at: now.addingTimeInterval(26)))
    }

    func testDeviceHeartbeatExpiresAndRejectsFutureClock() {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        let heartbeat = ATHLTHWorkoutDeviceHeartbeat(userID: UUID(), deviceID: "phone-a",
            watchPaired: true, watchInstalled: true, watchReachable: true, observedAt: now)
        XCTAssertTrue(heartbeat.isFresh(at: now))
        XCTAssertTrue(heartbeat.isFresh(at: now.addingTimeInterval(35)))
        XCTAssertFalse(heartbeat.isFresh(at: now.addingTimeInterval(36)))
        XCTAssertFalse(heartbeat.isFresh(at: now.addingTimeInterval(-6)))
    }

    func testLegacyLiveSnapshotHasNoImplicitControlGrant() throws {
        let original = snapshot()
        let decoded = try JSONDecoder().decode(ATHLTHCrossDeviceWorkoutSnapshot.self,
            from: JSONEncoder().encode(original))
        XCTAssertNil(decoded.controlGrantID)
        XCTAssertNil(decoded.controlDeviceID)
        XCTAssertNil(decoded.supportedControls)
    }

    func testIPadLiveSceneResetOnAccountChange() {
        var scene = ATHLTHiPadSceneLivePresentationState()
        let oldID = UUID()
        scene.receive(sessionID: oldID, autoExpand: true)
        scene.minimize(sessionID: oldID)
        scene.resetForAccountChange()
        XCTAssertNil(scene.lastSeenSessionID)
        XCTAssertNil(scene.minimizedSessionID)
        XCTAssertFalse(scene.isExpanded)
        let nextID = UUID()
        scene.receive(sessionID: nextID, autoExpand: true)
        XCTAssertTrue(scene.isExpanded)
    }

}
