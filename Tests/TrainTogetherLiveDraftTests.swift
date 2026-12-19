import CoreLocation
import Foundation
import XCTest
@testable import ATHLTH

final class TrainTogetherLiveDraftTests: XCTestCase {
    func testRecipeReviewMarksOnlyDifferentSourcePositionsAndRemovedSteps() {
        let before = ATHLTHLobbyRecipeReview(revision: 1, fingerprints: ["a", "b", "c"])
        let updated = ATHLTHLobbyRecipeReview(revision: 2, fingerprints: ["a", "d"])
        let result = updated.changes(from: before)
        XCTAssertEqual(result.indices, Set([1]))
        XCTAssertEqual(result.removed, 1)
        XCTAssertTrue(updated.changes(from: nil).indices.isEmpty)
        XCTAssertTrue(updated.changes(from: updated).indices.isEmpty)
        let added = ATHLTHLobbyRecipeReview(revision: 3, fingerprints: ["a", "d", "e"])
        XCTAssertEqual(added.changes(from: updated).indices, Set([2]))
    }

    func testLobbyReadCursorIsIsolatedByAccountRoomAndKind() {
        let a = UUID(), b = UUID(), room = UUID()
        let time = Date(timeIntervalSince1970: 1_000)
        let key = ATHLTHLobbyReadCursor.key(room: room, viewer: a, competition: false)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        ATHLTHLobbyReadCursor.markRead(room: room, viewer: a, competition: false, through: time)
        ATHLTHLobbyReadCursor.markRead(room: room, viewer: a, competition: false, through: time.addingTimeInterval(-1))
        XCTAssertEqual(ATHLTHLobbyReadCursor.lastRead(room: room, viewer: a, competition: false), time)
        XCTAssertEqual(ATHLTHLobbyReadCursor.lastRead(room: room, viewer: b, competition: false).timeIntervalSince1970, 0)
        XCTAssertEqual(ATHLTHLobbyReadCursor.lastRead(room: room, viewer: a, competition: true).timeIntervalSince1970, 0)
    }

    func testPreparationAvatarOnlyUsesConfirmedMilestones() {
        var marker = ATHLTHLobbyTrackMarker(id: UUID(), name: "Guest", profile: nil, accepted: false)
        XCTAssertEqual(marker.preparationStage, 0)
        marker.approvedForStart = true
        marker.readyForStart = true
        XCTAssertEqual(marker.preparationStage, 0)
        marker = ATHLTHLobbyTrackMarker(id: marker.id, name: marker.name, profile: nil, accepted: true)
        XCTAssertEqual(marker.preparationStage, 1)
        marker.readyForStart = true
        XCTAssertEqual(marker.preparationStage, 1)
        marker.approvedForStart = true
        marker.readyForStart = false
        XCTAssertEqual(marker.preparationStage, 2)
        marker.readyForStart = true
        XCTAssertEqual(marker.preparationStage, 3)
    }

    func testCancelledLobbyOverridesAllPreparationAndExecutionStates() {
        XCTAssertEqual(ATHLTHLobbyPhase.resolve(total: 2, accepted: 2, approved: 2, ready: 2,
            started: true, training: true, completed: false, cancelled: true), .cancelled)
        XCTAssertEqual(ATHLTHLobbyPhase.resolve(total: 2, accepted: 2, approved: 0, ready: 0,
            started: false, training: false, completed: false, cancelled: true), .cancelled)
    }

    func testLiveSamplesExpireAndRecoverWithoutNewScreen() {
        let now = Date()
        var marker = ATHLTHLobbyTrackMarker(id: UUID(), name: "A", profile: nil, accepted: true)
        marker.measuredAt = now.addingTimeInterval(-20)
        XCTAssertFalse(marker.stale(at: now))
        XCTAssertTrue(marker.stale(at: now.addingTimeInterval(1)))
        marker.measuredAt = now.addingTimeInterval(2)
        XCTAssertTrue(marker.stale(at: now))
        XCTAssertFalse(marker.stale(at: now.addingTimeInterval(2)))
    }

    func testSharedDistanceGoalsAndComparableHistory() {
        XCTAssertNil(ATHLTHSharedRecapPolicy.distanceProgress(meters: 100, kilometers: 0))
        XCTAssertNil(ATHLTHSharedRecapPolicy.distanceProgress(meters: .nan, kilometers: 5))
        XCTAssertNil(ATHLTHSharedRecapPolicy.distanceProgress(meters: 5000, kilometers: nil))
        XCTAssertEqual(ATHLTHSharedRecapPolicy.distanceProgress(meters: 4999, kilometers: 5), 0.99)
        XCTAssertEqual(ATHLTHSharedRecapPolicy.distanceProgress(meters: 5000, kilometers: 5), 1)
        XCTAssertEqual(ATHLTHSharedRecapPolicy.distanceProgress(meters: 6000, kilometers: 5), 1.2)
        XCTAssertTrue(ATHLTHSharedRecapPolicy.comparableDistance(4750, current: 5000))
        XCTAssertFalse(ATHLTHSharedRecapPolicy.comparableDistance(5251, current: 5000))
        XCTAssertFalse(ATHLTHSharedRecapPolicy.comparableDistance(5, current: 5))
    }

    func testAutomaticCardioConsentRequiresBothCurrentRecordingTokens() throws {
        let sender = UUID(), recipient = UUID(), a = UUID(), b = UUID()
        let consent = SharedCardioAutomaticConsent(sender: a, recipient: b)
        XCTAssertTrue(consent.permits(userID: sender, senderID: sender, recipientID: recipient, local: a, peer: b))
        XCTAssertTrue(consent.permits(userID: recipient, senderID: sender, recipientID: recipient, local: b, peer: a))
        XCTAssertFalse(consent.permits(userID: recipient, senderID: sender, recipientID: recipient, local: nil, peer: a))
        XCTAssertFalse(consent.permits(userID: sender, senderID: sender, recipientID: recipient, local: a, peer: UUID()))
        XCTAssertFalse(consent.permits(userID: UUID(), senderID: sender, recipientID: recipient, local: a, peer: b))
        XCTAssertEqual(try JSONDecoder().decode(SharedCardioAutomaticConsent.self,
            from: JSONEncoder().encode(consent)), consent)
    }


    func testLobbyWaitingNamesDependOnStage() {
        var marker = ATHLTHLobbyTrackMarker(id: UUID(), name: "Guest", profile: nil, accepted: true)
        XCTAssertFalse(marker.waiting(for: .waitingAcceptance))
        XCTAssertFalse(marker.waiting(for: .waitingApproval))
        marker.approvedForStart = false
        marker.readyForStart = false
        XCTAssertTrue(marker.waiting(for: .waitingApproval))
        XCTAssertTrue(marker.waiting(for: .waitingReady))
        XCTAssertFalse(marker.waiting(for: .completed))
        XCTAssertFalse(marker.waiting(for: .cancelled))
    }

    func testDistanceGapRequiresTwoRecentComparableMeasurements() {
        let now = Date()
        let a = ATHLTHLobbyTrackMarker(id: UUID(), name: "A", profile: nil, accepted: true,
                                       measuredAt: now, liveMeters: 1010)
        var b = ATHLTHLobbyTrackMarker(id: UUID(), name: "B", profile: nil, accepted: true,
                                       measuredAt: now.addingTimeInterval(-4), liveMeters: 950)
        XCTAssertEqual(ATHLTHLobbyTrackMarker.distanceGap([a,b], now: now), 60)
        XCTAssertNil(ATHLTHLobbyTrackMarker.distanceGap([a,a], now: now))
        XCTAssertNil(ATHLTHLobbyTrackMarker.distanceGap([a,b], now: now.addingTimeInterval(21)))
        b.measuredAt = now.addingTimeInterval(-6)
        XCTAssertNil(ATHLTHLobbyTrackMarker.distanceGap([a,b], now: now))
        b.measuredAt = now
        b.liveMeters = .nan
        XCTAssertNil(ATHLTHLobbyTrackMarker.distanceGap([a,b], now: now))
    }

    func testClosedLobbyCannotReopenWithStalePhaseOrCountdown() {
        let now = Date()
        var room = SocialWorkoutSessionRecord(id: UUID(), creatorID: UUID(), title: "Shared",
            workoutKind: "running", status: .active, startedAt: now, createdAt: now, workoutPhase: .planned)
        XCTAssertTrue(room.acceptsGroupStart)
        room.coordinatedStartAt = now
        XCTAssertFalse(room.acceptsGroupStart)
        room.status = .cancelled
        XCTAssertEqual(room.resolvedWorkoutPhase, .cancelled)
        XCTAssertTrue(room.lobbyClosed)
        room.coordinatedStartAt = nil
        room.status = .completed
        XCTAssertTrue(room.lobbyClosed)
        XCTAssertFalse(room.acceptsGroupStart)
        room.status = .active
        room.workoutPhase = .active
        XCTAssertFalse(room.acceptsGroupStart)
        room.workoutPhase = .completed
        XCTAssertTrue(room.lobbyClosed)
    }

    func testIndependentRecordingEntersExecutionWithoutCoordinatedStart() {
        let now = Date()
        var room = SocialWorkoutSessionRecord(id: UUID(), creatorID: UUID(), title: "Shared",
            workoutKind: "running", status: .active, startedAt: now, createdAt: now, workoutPhase: .planned)
        XCTAssertFalse(room.hasEnteredWorkoutExecution())
        XCTAssertTrue(room.hasEnteredWorkoutExecution(participantStarted: true))
        room.workoutPhase = .active
        XCTAssertTrue(room.hasEnteredWorkoutExecution())
        XCTAssertNil(room.coordinatedStartAt)
        room.workoutPhase = .completed
        XCTAssertTrue(room.hasEnteredWorkoutExecution())
    }

    func testSharedOrderSurvivesUnavailableReadButClearsOnConfirmedEnd() {
        typealias Policy = SharedWorkoutOrderRefreshPolicy
        let room = UUID(), source = UUID(), sender = UUID(), recipient = UUID()
        let payload = SharedWorkoutActionPayload(title: "Shared order", order: [UUID(), UUID()])
        func action(_ status: String, override: SharedWorkoutActionPayload? = nil) -> SharedWorkoutAction {
            SharedWorkoutAction(id: UUID(), sourceID: source, sessionID: room,
                senderID: sender, recipientID: recipient, kind: "sync", payload: override ?? payload, status: status)
        }
        let accepted = action("accepted")
        XCTAssertEqual(Policy.decision(actions: [accepted], phoneRecording: true), .apply(accepted))
        XCTAssertEqual(Policy.decision(actions: nil, phoneRecording: true), .retain)
        XCTAssertEqual(Policy.decision(actions: [], phoneRecording: true), .clear)
        XCTAssertEqual(Policy.decision(actions: [action("cancelled")], phoneRecording: true), .clear)
        XCTAssertEqual(Policy.decision(actions: [action("pending")], phoneRecording: true), .clear)
        XCTAssertEqual(Policy.decision(actions: [accepted], phoneRecording: false), .clear)
        let id = UUID()
        let invalid = action("accepted", override: .init(title: "Duplicate", order: [id, id]))
        XCTAssertEqual(Policy.decision(actions: [invalid], phoneRecording: true), .clear)
    }

    func testClockReplacementRequiresAcceptedAndExpiredOriginalClock() {
        let now = Date()
        let action = SharedWorkoutAction(id: UUID(), sourceID: UUID(), sessionID: UUID(),
            senderID: UUID(), recipientID: UUID(), kind: "clock", payload: .init(title: "Round", duration: 30),
            status: "accepted", respondedAt: now)
        XCTAssertFalse(action.clockCanBeReplaced(at: now.addingTimeInterval(38)))
        XCTAssertTrue(action.clockCanBeReplaced(at: now.addingTimeInterval(41)))
        let pending = SharedWorkoutAction(id: UUID(), sourceID: action.sourceID, sessionID: action.sessionID,
            senderID: action.senderID, recipientID: action.recipientID, kind: "clock", payload: action.payload, status: "pending")
        XCTAssertFalse(pending.clockCanBeReplaced(at: now.addingTimeInterval(100)))
    }


    func testSharedCardioBoundaryRequiresMatchingCompletedStageAndMeasuredDistance() throws {
        let warm = WatchRunningWorkoutStep(id: UUID(), title: "Warmup", measure: .distance,
            distanceMeters: 1000, durationSeconds: nil, intensityText: nil, phase: "warmup")
        let work = WatchRunningWorkoutStep(id: UUID(), title: "Interval", measure: .time,
            distanceMeters: nil, durationSeconds: 30, intensityText: nil, phase: "work")
        var plan = WatchRunningWorkoutTransfer(title: "Intervals", steps: [warm, work])
        XCTAssertNil(SharedWorkoutCardioBoundary.ready(plan: plan, index: 0, awaitingMain: false, elapsedInStep: 600, distanceInStep: 999))
        let boundary = try XCTUnwrap(SharedWorkoutCardioBoundary.ready(plan: plan, index: 0, awaitingMain: false, elapsedInStep: 600, distanceInStep: 1000))
        plan.steps[0].distanceMeters = 1500
        XCTAssertNotEqual(boundary, SharedWorkoutCardioBoundary.ready(plan: plan, index: 0, awaitingMain: false, elapsedInStep: 600, distanceInStep: 1500))
        plan.autoStartMainAfterWarmup = true
        XCTAssertNil(SharedWorkoutCardioBoundary.ready(plan: plan, index: 0, awaitingMain: false, elapsedInStep: 600, distanceInStep: 1500))
        XCTAssertEqual(try JSONDecoder().decode(SharedWorkoutCardioBoundary.self, from: JSONEncoder().encode(boundary)), boundary)
    }

    func testSharedWaitingDoesNotChangeSavedPlanOrHoldTerminalStage() throws {
        let work = WatchRunningWorkoutStep(id: UUID(), title: "Interval", measure: .time,
            distanceMeters: nil, durationSeconds: 30, intensityText: nil, phase: "work")
        let rest = WatchRunningWorkoutStep(id: UUID(), title: "Recovery", measure: .time,
            distanceMeters: nil, durationSeconds: 20, intensityText: nil, phase: "recovery")
        var plan = WatchRunningWorkoutTransfer(title: "Intervals", steps: [work, rest])
        plan.autoAdvanceTimedSteps = true
        let held = SharedWorkoutCardioBoundary.planForSharedWaiting(plan, index: 0, enabled: true)
        XCTAssertEqual(held.autoAdvanceTimedSteps, false)
        XCTAssertEqual(plan.autoAdvanceTimedSteps, true)
        XCTAssertEqual(held.steps, plan.steps)
        XCTAssertNil(SharedWorkoutCardioBoundary.ready(plan: held, index: 0, awaitingMain: false, elapsedInStep: 29))
        XCTAssertNotNil(SharedWorkoutCardioBoundary.ready(plan: held, index: 0, awaitingMain: false, elapsedInStep: 30))
        XCTAssertEqual(SharedWorkoutCardioBoundary.planForSharedWaiting(plan, index: 1, enabled: true), plan)
        XCTAssertEqual(SharedWorkoutCardioBoundary.planForSharedWaiting(plan, index: 0, enabled: false), plan)
    }

    func testSharedCardioBoundaryNeverSkipsUnfinishedOrAutomaticStage() throws {
        let warm = WatchRunningWorkoutStep(id: UUID(), title: "Warmup", measure: .time,
            distanceMeters: nil, durationSeconds: 60, intensityText: nil, phase: "warmup")
        let work = WatchRunningWorkoutStep(id: UUID(), title: "Interval", measure: .time,
            distanceMeters: nil, durationSeconds: 30, intensityText: nil, phase: "work")
        let rest = WatchRunningWorkoutStep(id: UUID(), title: "Recovery", measure: .time,
            distanceMeters: nil, durationSeconds: 30, intensityText: nil, phase: "recovery")
        var plan = WatchRunningWorkoutTransfer(title: "Intervals", steps: [warm, work, rest])
        XCTAssertNil(SharedWorkoutCardioBoundary.ready(plan: plan, index: 0, awaitingMain: false, elapsedInStep: 59))
        let boundary = try XCTUnwrap(SharedWorkoutCardioBoundary.ready(plan: plan, index: 0, awaitingMain: false, elapsedInStep: 60))
        XCTAssertEqual(boundary.toIndex, 1)
        XCTAssertNil(SharedWorkoutCardioBoundary.ready(plan: plan, index: 1, awaitingMain: false, elapsedInStep: 31))
        plan.autoAdvanceTimedSteps = false
        XCTAssertEqual(SharedWorkoutCardioBoundary.ready(plan: plan, index: 1, awaitingMain: false, elapsedInStep: 31)?.toIndex, 2)
        XCTAssertNil(SharedWorkoutCardioBoundary.ready(plan: plan, index: 2, awaitingMain: false, elapsedInStep: 90))
        plan.steps[1].durationSeconds = 45
        XCTAssertNotEqual(SharedWorkoutCardioBoundary.ready(plan: plan, index: 0, awaitingMain: false, elapsedInStep: 60), boundary)
        plan.autoStartMainAfterWarmup = true
        XCTAssertNil(SharedWorkoutCardioBoundary.ready(plan: plan, index: 0, awaitingMain: false, elapsedInStep: 60))
    }

    func testLateJoinRequiresOpenIndependentWorkoutAndUnstartedParticipant() {
        func permits(independent: Bool = true, active: Bool = true, hostStarted: Bool = true,
                     cancelled: Bool = false, state: SocialWorkoutParticipantState = .accepted,
                     started: Bool = false, finished: Bool = false, failed: Bool = false) -> Bool {
            ATHLTHLateSharedJoinPolicy.permits(independent: independent, active: active, hostStarted: hostStarted,
                cancelled: cancelled, state: state, started: started, finished: finished, failed: failed)
        }
        XCTAssertTrue(permits())
        XCTAssertTrue(permits(state: .invited))
        XCTAssertFalse(permits(independent: false))
        XCTAssertFalse(permits(active: false))
        XCTAssertFalse(permits(hostStarted: false))
        XCTAssertFalse(permits(cancelled: true))
        XCTAssertFalse(permits(state: .declined))
        XCTAssertFalse(permits(started: true))
        XCTAssertFalse(permits(finished: true))
        XCTAssertFalse(permits(failed: true))
    }

    func testLegacyLiveSnapshotDecodesWithoutSharedIdentityOrDetails() throws {
        let json = #"{"name":"Knebøy","exerciseIndex":2,"current":true,"sets":[{"number":1,"completed":true}]}"#
        let old = try JSONDecoder().decode(SocialWorkoutLiveExerciseSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(old.occurrenceID)
        XCTAssertNil(old.localExerciseID)
        XCTAssertNil(old.sets.first?.weightKilograms)
        XCTAssertNil(old.sets.first?.setID)
        XCTAssertEqual(SocialWorkoutProgress.strength([old])?.completed, 1)
    }

    func testSharedSetSnapshotKeepsStableIdentityAndActualSeparateFromPlan() throws {
        let occurrence = UUID(), local = UUID(), set = UUID()
        let snapshot = SocialWorkoutLiveExerciseSnapshot(name: "Knebøy", exerciseIndex: 3, current: true,
            sets: [.init(number: 1, reps: 9, weightKilograms: 115, completed: true,
                         setID: set, plannedReps: 10, plannedWeightKilograms: 120)],
            occurrenceID: occurrence, localExerciseID: local)
        let decoded = try JSONDecoder().decode(SocialWorkoutLiveExerciseSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded.occurrenceID, occurrence)
        XCTAssertEqual(decoded.sets.first?.setID, set)
        XCTAssertEqual(decoded.sets.first?.reps, 9)
        XCTAssertEqual(decoded.sets.first?.plannedReps, 10)
    }

    func testSharedActionPayloadContainsNoPersonalWeightTargets() throws {
        let payload = SharedWorkoutActionPayload(title: "Knebøy", exerciseID: UUID(), sets: 3,
            reps: 10, targetKind: .reps, rest: 90)
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(payload), encoding: .utf8))
        XCTAssertFalse(json.contains("weightKilograms"))
        XCTAssertFalse(json.contains("plannedWeight"))
        XCTAssertEqual(try JSONDecoder().decode(SharedWorkoutActionPayload.self, from: Data(json.utf8)), payload)
    }

    @MainActor
    func testRepeatWeeklyKeepsLocalHourAcrossDaylightSavingChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Oslo"))
        let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 23, hour: 18)))
        let dates = TrainTogetherLiveDraftRoomView.repeatDates(start: first, count: 4, calendar: calendar)
        XCTAssertEqual(dates.count, 4)
        XCTAssertEqual(dates.map { calendar.component(.hour, from: $0) }, [18,18,18,18])
        XCTAssertEqual(dates.map { calendar.component(.weekday, from: $0) }, Array(repeating: calendar.component(.weekday, from: first), count: 4))
        XCTAssertEqual(Set(dates).count, 4)
    }

    private func workout(kind: WorkoutKind) -> PlannedSession {
        PlannedSession(
            id: UUID(),
            title: "Felles økt",
            kind: kind,
            scheduledStart: nil,
            durationMinutes: 45,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [],
            notes: nil
        )
    }

    private func decodedDraft(
        workout: PlannedSession,
        ownerApproved: Int?,
        partnerApproved: Int?,
        editMode: String
    ) throws -> TrainTogetherLiveDraft {
        let snapshot = try XCTUnwrap(
            String(data: JSONEncoder().encode(workout), encoding: .utf8)
        )
        let payload: [String: Any] = [
            "source_workout_id": workout.id.uuidString,
            "owner_id": UUID().uuidString,
            "partner_id": UUID().uuidString,
            "edit_mode": editMode,
            "participation_mode": "remote",
            "workout_snapshot": snapshot,
            "revision": 4,
            "owner_approved_revision": ownerApproved as Any? ?? NSNull(),
            "partner_approved_revision": partnerApproved as Any? ?? NSNull()
        ]
        return try JSONDecoder().decode(
            TrainTogetherLiveDraft.self,
            from: JSONSerialization.data(withJSONObject: payload)
        )
    }

    @MainActor
    func testSharedMeetingPickerPreservesExplicitPlaceAndDoesNotSaveDeviceLocation() {
        let selected = PlannedWorkoutMeetingPoint(name: "Gym", address: "Testgata 1", latitude: 63.4, longitude: 10.4)
        let updated = ATHLTHCompetitionMeetingPointPicker.sharedPoint(latitude: 63.4, longitude: 10.4,
            address: "Testgata 1", instructions: " Ved inngangen ", selected: selected)
        XCTAssertEqual(updated?.name, "Gym")
        XCTAssertEqual(updated?.address, "Testgata 1")
        XCTAssertEqual(updated?.instructions, "Ved inngangen")
        XCTAssertNil(ATHLTHCompetitionMeetingPointPicker.sharedPoint(latitude: nil, longitude: nil,
            address: "", instructions: "", selected: selected))
        XCTAssertNil(ATHLTHCompetitionMeetingPointPicker.sharedPoint(latitude: 91, longitude: 10,
            address: "Ugyldig", instructions: "", selected: nil))
        let newPoint = ATHLTHCompetitionMeetingPointPicker.sharedPoint(latitude: 60, longitude: 11,
            address: "Ny adresse", instructions: String(repeating: "a", count: 220), selected: selected)
        XCTAssertEqual(newPoint?.name, "Ny adresse")
        XCTAssertEqual(newPoint?.instructions?.count, 200)
    }

    @MainActor
    func testMeetingInstructionsRoundTripAndLegacySnapshot() throws {
        var source = workout(kind: .strength)
        source.meetingPoint = PlannedWorkoutMeetingPoint(name: "Gym", address: "Testgata 1",
            latitude: 63.4, longitude: 10.4, instructions: "Ved hovedinngangen")
        let snapshot = TrainTogetherLiveDraftStore.invitationSnapshot(source)
        let decoded = try JSONDecoder().decode(PlannedSession.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded.meetingPoint?.instructions, "Ved hovedinngangen")
        let oldJSON = #"{"name":"Gym","address":"Testgata 1","latitude":63.4,"longitude":10.4}"#
        let legacy = try JSONDecoder().decode(PlannedWorkoutMeetingPoint.self, from: Data(oldJSON.utf8))
        XCTAssertNil(legacy.instructions)
    }

    func testMeetingCheckInRequiresFreshAccurateNearbyPosition() {
        let now = Date()
        let meeting = PlannedWorkoutMeetingPoint(name: "Gym", address: "Testgata 1", latitude: 63.4, longitude: 10.4)
        func fix(_ latitude: Double, accuracy: Double, age: Double = 0) -> CLLocation {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: 10.4),
                       altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 10,
                       timestamp: now.addingTimeInterval(-age))
        }
        XCTAssertEqual(ATHLTHMeetingCheckInPolicy.evaluate(fix(63.4, accuracy: 10), meeting: meeting, now: now), .confirmed)
        XCTAssertEqual(ATHLTHMeetingCheckInPolicy.evaluate(fix(63.41, accuracy: 10), meeting: meeting, now: now), .outside)
        XCTAssertEqual(ATHLTHMeetingCheckInPolicy.evaluate(fix(63.4, accuracy: 100), meeting: meeting, now: now), .inaccurate)
        XCTAssertEqual(ATHLTHMeetingCheckInPolicy.evaluate(fix(63.4, accuracy: 10, age: 60), meeting: meeting, now: now), .inaccurate)
        XCTAssertEqual(ATHLTHMeetingCheckInPolicy.evaluate(fix(63.4, accuracy: -1), meeting: meeting, now: now), .inaccurate)
        XCTAssertEqual(ATHLTHMeetingCheckInPolicy.evaluate(fix(63.4012, accuracy: 30), meeting: meeting, now: now), .inaccurate)
    }

    func testDraftResponseScopeRejectsOtherRoomAccountAndCancellation() {
        let owner = UUID(), room = UUID()
        typealias Policy = ATHLTHTrainTogetherDraftAdmission
        XCTAssertTrue(Policy.permitsResponse(sourceID: room, ownerID: owner,
            currentSourceID: room, currentOwnerID: owner, cancelled: false))
        XCTAssertFalse(Policy.permitsResponse(sourceID: room, ownerID: owner,
            currentSourceID: UUID(), currentOwnerID: owner, cancelled: false))
        XCTAssertFalse(Policy.permitsResponse(sourceID: room, ownerID: owner,
            currentSourceID: room, currentOwnerID: UUID(), cancelled: false))
        XCTAssertFalse(Policy.permitsResponse(sourceID: room, ownerID: owner,
            currentSourceID: room, currentOwnerID: owner, cancelled: true))
    }

    func testRevisionComparisonIsScopedToRoomAndParticipants() throws {
        let first = try decodedDraft(workout: workout(kind: .running),
            ownerApproved: 4, partnerApproved: 4, editMode: "collaborative")
        let other = try decodedDraft(workout: workout(kind: .running),
            ownerApproved: nil, partnerApproved: nil, editMode: "collaborative")
        XCTAssertTrue(ATHLTHTrainTogetherDraftAdmission.accepts(other, over: first))
        // Encode a valid same-room row with the original participants.
        let snapshot = first.workoutSnapshot
        var row: [String: Any] = [
            "source_workout_id": first.sourceWorkoutID.uuidString,
            "owner_id": first.ownerID.uuidString, "partner_id": first.partnerID.uuidString,
            "edit_mode": first.editMode, "participation_mode": first.participationMode,
            "workout_snapshot": snapshot, "revision": 3,
            "owner_approved_revision": 3, "partner_approved_revision": 3
        ]
        func decode() throws -> TrainTogetherLiveDraft {
            try JSONDecoder().decode(TrainTogetherLiveDraft.self, from: JSONSerialization.data(withJSONObject: row))
        }
        XCTAssertFalse(ATHLTHTrainTogetherDraftAdmission.accepts(try decode(), over: first))
        row["revision"] = 4
        XCTAssertFalse(ATHLTHTrainTogetherDraftAdmission.accepts(try decode(), over: first))
        row["revision"] = 5
        XCTAssertTrue(ATHLTHTrainTogetherDraftAdmission.accepts(try decode(), over: first))
        row["partner_id"] = UUID().uuidString
        XCTAssertFalse(ATHLTHTrainTogetherDraftAdmission.accepts(try decode(), over: first))
    }

    func testBothMustApproveTheSameRevisionBeforeReady() throws {
        let session = workout(kind: .running)
        let pending = try decodedDraft(
            workout: session, ownerApproved: 4, partnerApproved: 3,
            editMode: "collaborative"
        )
        XCTAssertTrue(pending.ownerApproved)
        XCTAssertFalse(pending.partnerApproved)
        XCTAssertFalse(pending.bothApproved)
        let approved = try decodedDraft(
            workout: session, ownerApproved: 4, partnerApproved: 4,
            editMode: "collaborative"
        )
        XCTAssertTrue(approved.bothApproved)
    }

    func testReadOnlyInviteKeepsWorkoutVisible() throws {
        let session = workout(kind: .strength)
        let draft = try decodedDraft(
            workout: session, ownerApproved: nil, partnerApproved: nil,
            editMode: "view_only"
        )
        XCTAssertFalse(draft.isCollaborative)
        XCTAssertEqual(draft.workout?.id, session.id)
    }

    func testPlanningModelAcceptsEveryWorkoutKind() throws {
        for kind: WorkoutKind in [.running, .walking, .strength,
                                  .mobility, .recovery, .custom] {
            let session = workout(kind: kind)
            let draft = try decodedDraft(
                workout: session, ownerApproved: nil, partnerApproved: nil,
                editMode: "collaborative"
            )
            XCTAssertEqual(draft.workout?.kind, kind)
        }
    }

    @MainActor
    func testSharedEditorSelectedRouteMakesVenueOutdoor() {
        var original = workout(kind: .running)
        original.trainTogetherIndoor = true
        original.invitedPartnerID = UUID()
        var edited = workout(kind: .running)
        edited.routeID = UUID()
        var run = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Run",
            exerciseSlug: nil, distanceMeters: 500, repetitions: nil,
            durationSeconds: nil, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main)
        run.routeID = edited.routeID
        run.isIndoor = false
        edited.workoutBlocks = [run]
        let result = TrainTogetherLiveDraftStore.mergingEditorRecipe(edited, into: original)
        XCTAssertEqual(result.id, original.id)
        XCTAssertEqual(result.invitedPartnerID, original.invitedPartnerID)
        XCTAssertEqual(result.trainTogetherIndoor, false)
        XCTAssertEqual(result.routeID, edited.routeID)
        XCTAssertEqual(result.workoutBlocks?.first?.routeID, edited.routeID)
        XCTAssertEqual(result.workoutBlocks?.first?.isIndoor, false)
        XCTAssertEqual(result.workoutBlocks?.first?.distanceMeters, 500)
    }

    @MainActor
    func testSharedEditorPreservesOutdoorRouteWithIndoorStrengthOnEveryRevision() {
        var source = workout(kind: .custom)
        source.trainTogetherIndoor = false
        var route = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Route",
            exerciseSlug: nil, distanceMeters: 4364, repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        route.routeID = UUID()
        route.isIndoor = false
        var strength = WorkoutTemplateBlock(sequence: 2, kind: .exercise, title: "Squat",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
            targetWeightKilograms: 25, loadNote: nil, notes: nil, phase: .main)
        strength.isIndoor = true
        var edited = source
        edited.routeID = route.routeID
        edited.trainTogetherIndoor = true
        edited.workoutBlocks = [route, strength]
        let merged = TrainTogetherLiveDraftStore.mergingEditorRecipe(edited, into: source)
        let reopened = TrainTogetherLiveDraftStore.mergingEditorRecipe(merged, into: merged)
        XCTAssertEqual(reopened.id, source.id)
        XCTAssertEqual(reopened.routeID, route.routeID)
        XCTAssertEqual(reopened.workoutBlocks?.map(\.isIndoor), [false, true])
        XCTAssertEqual(reopened.workoutBlocks?.last?.targetWeightKilograms, 25)
        XCTAssertEqual(reopened.trainTogetherIndoor, false)
    }

    @MainActor
    func testSharedEditorPreservesInvitationIdentityAndDate() {
        var original = workout(kind: .running)
        original.scheduledStart = Date(timeIntervalSince1970: 1_800_000_000)
        original.invitedPartnerID = UUID()
        original.allowInviteeExercises = false
        original.notes = "Meeting instructions"
        var edited = workout(kind: .strength)
        edited.title = "New recipe"
        edited.durationMinutes = 30
        let result = TrainTogetherLiveDraftStore.mergingEditorRecipe(edited, into: original)
        XCTAssertEqual(result.id, original.id)
        XCTAssertEqual(result.scheduledStart, original.scheduledStart)
        XCTAssertEqual(result.invitedPartnerID, original.invitedPartnerID)
        XCTAssertEqual(result.allowInviteeExercises, false)
        XCTAssertEqual(result.notes, original.notes)
        XCTAssertEqual(result.title, edited.title)
        XCTAssertEqual(result.durationMinutes, edited.durationMinutes)
    }

    @MainActor
    func testMinimizedLobbyListKeepsMultipleRoomsAndDeduplicatesBySource() {
        let owner = UUID(), other = UUID(), first = UUID(), second = UUID()
        let a = SocialStore.PlannedLobbyReturn(id: first, ownerID: owner, title: "A")
        let b = SocialStore.PlannedLobbyReturn(id: second, ownerID: owner, title: "B")
        let updated = SocialStore.PlannedLobbyReturn(id: first, ownerID: owner, title: "A updated")
        let foreign = SocialStore.PlannedLobbyReturn(id: UUID(), ownerID: other, title: "Other account")
        let rooms = SocialStore.upsertingMinimizedLobby(b, into: [a, foreign])
        XCTAssertEqual(rooms.map(\.id), [second, first])
        XCTAssertEqual(SocialStore.upsertingMinimizedLobby(updated, into: rooms), [updated, b])
    }

    func testConcurrentLobbyReadsNeverRegressSameRoom() {
        var order = SocialWorkoutLobbyReadOrder()
        let room = UUID(), other = UUID()
        let first = order.begin()
        let second = order.begin()
        XCTAssertTrue(order.accept(second, room: room))
        XCTAssertFalse(order.accept(first, room: room))
        XCTAssertTrue(order.accept(first, room: other))
        XCTAssertFalse(order.accept(second, room: room))
    }

    func testBroadLobbyReadCannotEraseNewerRoomAndViceVersa() {
        var order = SocialWorkoutLobbyReadOrder()
        let room = UUID()
        let broad = order.begin()
        let individual = order.begin()
        XCTAssertTrue(order.accept(individual, room: room))
        XCTAssertFalse(order.accept(broad))
        let delayedRoom = order.begin()
        let freshBroad = order.begin()
        XCTAssertTrue(order.accept(freshBroad))
        XCTAssertFalse(order.accept(delayedRoom, room: room))
        let freshRoom = order.begin()
        XCTAssertTrue(order.accept(freshRoom, room: room))
    }

    func testLobbyRefreshRejectsResponsesFromPriorAccountOrAuthenticationLifetime() {
        let originalAccount = UUID()
        let generation = UUID()
        let request = SocialWorkoutLobbyRefreshScope(accountID: originalAccount,
            cacheGeneration: generation, authenticationToken: "session-a")
        let otherAccount = SocialWorkoutLobbyRefreshScope(accountID: UUID(),
            cacheGeneration: generation, authenticationToken: "session-b")
        let switchedBack = SocialWorkoutLobbyRefreshScope(accountID: originalAccount,
            cacheGeneration: generation, authenticationToken: "new-session-a")
        let resetCache = SocialWorkoutLobbyRefreshScope(accountID: originalAccount,
            cacheGeneration: UUID(), authenticationToken: "session-a")

        XCTAssertTrue(request.permits(request, isCancelled: false))
        XCTAssertFalse(request.permits(request, isCancelled: true))
        XCTAssertFalse(request.permits(nil, isCancelled: false))
        XCTAssertFalse(request.permits(otherAccount, isCancelled: false))
        XCTAssertFalse(request.permits(switchedBack, isCancelled: false))
        XCTAssertFalse(request.permits(resetCache, isCancelled: false))
    }

    func testRoomPushRequiresRecipientAndExactEntityType() {
        let source = UUID()
        let user = UUID()
        let payload: [AnyHashable: Any] = [
            "athlth_entity_type": "shared_workout_room",
            "athlth_kind": "train_together_chat",
            "athlth_entity_id": source.uuidString,
            "athlth_recipient_id": user.uuidString
        ]
        XCTAssertEqual(ATHLTHSharedWorkoutRoomRoute.resolve(userInfo: payload)?.sourceID, source)
        XCTAssertEqual(ATHLTHSharedWorkoutRoomRoute.resolve(userInfo: payload)?.recipientID, user)
        var missing = payload
        missing.removeValue(forKey: "athlth_recipient_id")
        XCTAssertNil(ATHLTHSharedWorkoutRoomRoute.resolve(userInfo: missing))
        var foreign = payload
        foreign["athlth_entity_type"] = "train_together_post"
        XCTAssertNil(ATHLTHSharedWorkoutRoomRoute.resolve(userInfo: foreign))
    }

    func testSharedProgressCountsCompletionNotExerciseOrder() {
        let progress = SocialWorkoutProgress.counted(planned: ["d", "a", "c", "b"], completed: Set(["b", "d", "unknown"]))
        XCTAssertEqual(progress?.completed, 2)
        XCTAssertEqual(progress?.total, 4)
        XCTAssertEqual(progress?.fraction, 0.5)
        XCTAssertNil(SocialWorkoutProgress.counted(planned: [String](), completed: Set<String>()))
        XCTAssertEqual(SocialWorkoutProgress.counted(planned: ["a", "a", "b"], completed: Set(["a"]))?.total, 2)
    }

    func testRemoteSessionCanChooseSynchronizedStart() throws {
        var payload = SocialWorkoutInvitePayload(
            workout: workout(kind: .running),
            participationMode: .remote
        )
        // Older remote invitations without an explicit field retain
        // independent starts. Newly approved ones choose false.
        XCTAssertTrue(payload.resolvedStartIndependently)
        payload.startIndependently = false
        let restored = try JSONDecoder().decode(
            SocialWorkoutInvitePayload.self,
            from: JSONEncoder().encode(payload)
        )
        XCTAssertFalse(restored.resolvedStartIndependently)
    }

    @MainActor
    func testInvitationDoesNotExposePersonalPaceOrGhostTarget() {
        var source = workout(kind: .running)
        source.targetPaceSecondsPerKilometer = 330
        source.targetDistanceKilometers = 4
        source.ghostTargetDurationSeconds = 1320
        let shared = TrainTogetherLiveDraftStore.invitationSnapshot(source)
        XCTAssertNil(shared.targetPaceSecondsPerKilometer)
        XCTAssertNil(shared.ghostTargetDurationSeconds)
        XCTAssertEqual(shared.targetDistanceKilometers, 4)
        XCTAssertEqual(source.targetPaceSecondsPerKilometer, 330)
    }

    func testLobbyPaceGoalEncodesExplicitNullForNoGoal() throws {
        let row = LobbyPaceGoal(sourceWorkoutID: UUID(), userID: UUID(), choice: "none", secondsPerKm: nil)
        let data = try JSONEncoder().encode(row)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(object["seconds_per_km"] is NSNull)
        XCTAssertEqual(object["ghost_enabled"] as? Bool, false)
    }

    func testLobbyGhostUsesPersonalPaceAndRouteDistance() {
        XCTAssertEqual(ATHLTHGhostPaceTimeConversion.targetDuration(paceText: ATHLTHLobbyGoalLine.pace(330), distanceKilometers: 4), 1320)
        XCTAssertNil(ATHLTHGhostPaceTimeConversion.targetDuration(paceText: "–", distanceKilometers: 4))
    }


    func testRoomPresenceRejectsStaleFutureAndUnknownStatus() {
        let now = Date(timeIntervalSince1970: 10000)
        typealias Policy = ATHLTHTrainTogetherRoomStatusPolicy
        XCTAssertEqual(Policy.visiblePresence("editing", updatedAt: now, now: now), "editing")
        XCTAssertEqual(Policy.visiblePresence("viewing", updatedAt: now.addingTimeInterval(-40), now: now), "viewing")
        XCTAssertNil(Policy.visiblePresence("viewing", updatedAt: now.addingTimeInterval(-41), now: now))
        XCTAssertNil(Policy.visiblePresence("editing", updatedAt: now.addingTimeInterval(1), now: now))
        XCTAssertNil(Policy.visiblePresence("away", updatedAt: now, now: now))
        XCTAssertNil(Policy.visiblePresence("accepted", updatedAt: now, now: now))
    }

    func testReadyCountRequiresCurrentApprovalAndResolvedProposals() {
        typealias Policy = ATHLTHTrainTogetherRoomStatusPolicy
        XCTAssertTrue(Policy.countsAsReady(accepted: true, approved: true, ready: true, proposalsResolved: true))
        XCTAssertFalse(Policy.countsAsReady(accepted: false, approved: true, ready: true, proposalsResolved: true))
        XCTAssertFalse(Policy.countsAsReady(accepted: true, approved: false, ready: true, proposalsResolved: true))
        XCTAssertFalse(Policy.countsAsReady(accepted: true, approved: true, ready: false, proposalsResolved: true))
        XCTAssertFalse(Policy.countsAsReady(accepted: true, approved: true, ready: true, proposalsResolved: false))
    }

    func testSharedLobbyPhasePreservesAcceptanceApprovalAndReadyGates() {
        func phase(_ accepted: Int, _ approved: Int, _ ready: Int) -> ATHLTHLobbyPhase {
            .resolve(total: 2, accepted: accepted, approved: approved, ready: ready,
                     started: false, training: false, completed: false, cancelled: false)
        }
        XCTAssertEqual(phase(1, 1, 1), .waitingAcceptance)
        XCTAssertEqual(phase(2, 1, 1), .waitingApproval)
        XCTAssertEqual(phase(2, 2, 1), .waitingReady)
        XCTAssertEqual(phase(2, 2, 2), .ready)
    }

    func testInvitationAcceptanceDoesNotRequireWorkoutRevisionApproval() {
        XCTAssertTrue(ATHLTHLobbyAcceptancePolicy.accepted(decision: .accepted, approved: false))
        XCTAssertFalse(ATHLTHLobbyAcceptancePolicy.accepted(decision: nil, approved: false))
        XCTAssertTrue(ATHLTHLobbyAcceptancePolicy.accepted(decision: nil, approved: true))
        XCTAssertFalse(ATHLTHLobbyAcceptancePolicy.accepted(decision: .declined, approved: true))
    }

    func testLobbyPhaseDoesNotMistakeCountdownForTraining() {
        XCTAssertEqual(ATHLTHLobbyPhase.resolve(total: 2, accepted: 2, approved: 2, ready: 2,
                                               started: true, training: false, completed: false, cancelled: false), .waitingExecution)
        XCTAssertEqual(ATHLTHLobbyPhase.resolve(total: 2, accepted: 2, approved: 2, ready: 2,
                                               started: true, training: true, completed: false, cancelled: false), .training)
        XCTAssertEqual(ATHLTHLobbyPhase.resolve(total: 2, accepted: 2, approved: 2, ready: 2,
                                               started: true, training: false, completed: true, cancelled: true), .cancelled)
    }

    func testLobbyTrackUsesInvitationSegmentAndMeasuredTraining() {
        let id = UUID()
        XCTAssertEqual(ATHLTHLobbyTrackMarker(id: id, name: "Runner", profile: nil, accepted: false).position, 0)
        XCTAssertEqual(ATHLTHLobbyTrackMarker(id: id, name: "Runner", profile: nil, accepted: true, fraction: 0).position, 0.25)
        XCTAssertEqual(ATHLTHLobbyTrackMarker(id: id, name: "Runner", profile: nil, accepted: true, fraction: 0.5).position, 0.625)
        XCTAssertEqual(ATHLTHLobbyTrackMarker(id: id, name: "Runner", profile: nil, accepted: true, fraction: 1).position, 1)
        XCTAssertNil(ATHLTHLobbyTrackMarker(id: id, name: "Runner", profile: nil, accepted: true).position)
    }

    func testPacePrivacyEncodesSeparatelyFromGoalAndGhost() throws {
        let row = LobbyPaceGoal(sourceWorkoutID: UUID(), userID: UUID(), choice: "personal",
                               secondsPerKm: 330, ghostEnabled: true, visibility: "private")
        let decoded = try JSONDecoder().decode(LobbyPaceGoal.self, from: JSONEncoder().encode(row))
        XCTAssertEqual(decoded.visibility, "private")
        XCTAssertEqual(decoded.secondsPerKm, 330)
        XCTAssertTrue(decoded.ghostEnabled)
    }


    func testSharedPaceProposalRequiresOnlyOtherAthleteResponse() {
        let owner = UUID(), partner = UUID()
        let first = ATHLTHLobbyPaceProposal(revision: 1, actorID: owner, proposerID: owner, action: "propose", secondsPerKm: 330)
        XCTAssertFalse(first.needsResponse(from: owner))
        XCTAssertTrue(first.needsResponse(from: partner))
        let counter = ATHLTHLobbyPaceProposal(revision: 2, actorID: partner, proposerID: partner, action: "propose", secondsPerKm: 345)
        XCTAssertTrue(counter.needsResponse(from: owner))
        XCTAssertFalse(counter.needsResponse(from: partner))
        let accepted = ATHLTHLobbyPaceProposal(revision: 3, actorID: owner, proposerID: partner, action: "accept", secondsPerKm: 345)
        XCTAssertFalse(accepted.needsResponse(from: owner))
        XCTAssertFalse(accepted.needsResponse(from: partner))
    }


    func testLobbyPaceGateAllowsOnlyResolvedCoordinatedStart() {
        XCTAssertTrue(ATHLTHLobbyPaceGate.ready.permitsCoordinatedStart)
        XCTAssertFalse(ATHLTHLobbyPaceGate.waitingShared.permitsCoordinatedStart)
        XCTAssertFalse(ATHLTHLobbyPaceGate.waitingPersonal.permitsCoordinatedStart)
        XCTAssertFalse(ATHLTHLobbyPaceGate.unavailable.permitsCoordinatedStart)
    }


    func testRouteFreeLobbyGhostUsesOriginalWorkoutAndPrivateOptIn() {
        var original = workout(kind: .running)
        original.targetDistanceKilometers = 4
        let goal = LobbyPaceGoal(sourceWorkoutID: original.id, userID: UUID(),
            choice: "personal", secondsPerKm: 330, ghostEnabled: true, visibility: "private")
        let local = LobbyPaceGoal.applyingLocalGoal(goal, to: original, routes: [])
        XCTAssertEqual(local.id, original.id)
        XCTAssertEqual(local.targetDistanceKilometers, 4)
        XCTAssertEqual(local.targetPaceSecondsPerKilometer, 330)
        XCTAssertNil(local.ghostTargetDurationSeconds)
        XCTAssertEqual(local.lobbyRouteFreeGhostEnabled, true)
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(from: local, routeAlerts: .standard)
        XCTAssertEqual(transfer.sourceWorkoutID, original.id)
        XCTAssertEqual(transfer.intervalGhostConfiguration?.defaultPaceSecondsPerKilometer, 330)
        XCTAssertEqual(transfer.intervalGhostConfiguration?.isEnabled, true)
        XCTAssertNotEqual(original.lobbyRouteFreeGhostEnabled, true)
    }

    @MainActor
    func testRouteFreeLobbyGhostIsNotIncludedInSharedSnapshot() {
        var original = workout(kind: .running)
        original.lobbyRouteFreeGhostEnabled = true
        original.targetPaceSecondsPerKilometer = 330
        let snapshot = TrainTogetherLiveDraftStore.invitationSnapshot(original)
        XCTAssertNil(snapshot.lobbyRouteFreeGhostEnabled)
        XCTAssertNil(snapshot.targetPaceSecondsPerKilometer)
    }


    func testLobbyApprovalSummaryCountsOutstandingTopics() {
        let pending = ATHLTHLobbyApprovalSummary(workoutApproved: true, dateResolved: true,
            needsPaceResponse: true, paceResolved: false)
        XCTAssertEqual(pending.resolved, 2)
        XCTAssertEqual(pending.total, 3)
        let noPace = ATHLTHLobbyApprovalSummary(workoutApproved: true, dateResolved: false,
            needsPaceResponse: false, paceResolved: false)
        XCTAssertEqual(noPace.resolved, 1)
        XCTAssertEqual(noPace.total, 2)
    }

    func testReportedLobbyAverageRejectsMissingOrInvalidSamples() {
        XCTAssertEqual(ATHLTHLobbyPaceComparisonRow.reportedAverage(distanceMeters: 5000, elapsedSeconds: 1500), 300)
        XCTAssertNil(ATHLTHLobbyPaceComparisonRow.reportedAverage(distanceMeters: 0, elapsedSeconds: 100))
        XCTAssertNil(ATHLTHLobbyPaceComparisonRow.reportedAverage(distanceMeters: 5000, elapsedSeconds: .infinity))
        XCTAssertNil(ATHLTHLobbyPaceComparisonRow.reportedAverage(distanceMeters: nil, elapsedSeconds: 1500))
    }

}


final class ATHLTHSharedLobbyPresentationPolicyTests: XCTestCase {
    func testCheckInAutomaticVisibilityDoesNotPrecedeApprovalOrArrivalWindow() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(ATHLTHSharedLobbyPresentationPolicy.checkInIsRelevant(scheduledStart: now, now: now, approved: false))
        XCTAssertFalse(ATHLTHSharedLobbyPresentationPolicy.checkInIsRelevant(scheduledStart: now.addingTimeInterval(7200), now: now, approved: true))
        XCTAssertTrue(ATHLTHSharedLobbyPresentationPolicy.checkInIsRelevant(scheduledStart: now.addingTimeInterval(1800), now: now, approved: true))
        XCTAssertTrue(ATHLTHSharedLobbyPresentationPolicy.checkInIsRelevant(scheduledStart: nil, now: now, approved: true))
    }
}
