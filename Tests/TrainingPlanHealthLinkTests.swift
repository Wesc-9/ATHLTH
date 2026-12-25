import Foundation
import HealthKit
import XCTest
@testable import ATHLTH

final class TrainingPlanHealthLinkTests: XCTestCase {
    @MainActor
    private func makeStore() -> (AppSessionStore, UserDefaults, String) {
        let suite = "TrainingPlanHealthLinkTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (AppSessionStore(defaults: defaults), defaults, suite)
    }

    private func workout(
        activity: HKWorkoutActivityType,
        startedAt: Date
    ) -> WorkoutSummary {
        let duration: TimeInterval = 30 * 60
        return WorkoutSummary(
            workout: HKWorkout(
                activityType: activity,
                start: startedAt,
                end: startedAt.addingTimeInterval(duration),
                duration: duration,
                totalEnergyBurned: nil,
                totalDistance: nil,
                metadata: nil
            )
        )
    }

    @MainActor
    private func addRun(
        store: AppSessionStore,
        planID: UUID,
        dayID: UUID,
        time: Date
    ) -> PlannedSession {
        let run = PlannedSession(
            id: UUID(),
            title: "Easy run",
            kind: .running,
            scheduledStart: time,
            durationMinutes: 30,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [],
            notes: nil,
            runningWorkout: nil
        )
        store.addSession(run, toDay: dayID, inPlan: planID)
        return run
    }

    @MainActor
    func testSameDayHealthRunDoesNotSilentlyCompletePlan() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Calendar.current.date(from: DateComponents(
            year: 2030, month: 1, day: 8
        ))!
        guard let plan = store.createTrainingPlan(
            title: "Running", summary: "", weekCount: 1, startDate: start
        ) else { return XCTFail("Expected plan") }

        let session = addRun(
            store: store, planID: plan.id,
            dayID: plan.weeks[0].days[0].id,
            time: start
        )
        let healthRun = workout(activity: .running, startedAt: start)
        let unlinked = store.trainingPlanProgress(
            store.trainingPlan(withID: plan.id)!,
            healthWorkouts: [healthRun],
            strengthHistory: [],
            referenceDate: start.addingTimeInterval(86_400)
        )
        XCTAssertEqual(unlinked.totalSessions, 1)
        XCTAssertEqual(unlinked.completedSessions, 0)

        XCTAssertTrue(store.linkHealthWorkout(
            healthRun, toPlan: plan.id, sessionID: session.id
        ))
        let linked = store.trainingPlanProgress(
            store.trainingPlan(withID: plan.id)!,
            healthWorkouts: [healthRun],
            strengthHistory: [],
            referenceDate: start.addingTimeInterval(86_400)
        )
        XCTAssertEqual(linked.completedSessions, 1)
        XCTAssertEqual(linked.missed.count, 0)

        store.unlinkHealthWorkout(
            planID: plan.id, sessionID: session.id
        )
        let reverted = store.trainingPlanProgress(
            store.trainingPlan(withID: plan.id)!,
            healthWorkouts: [healthRun],
            strengthHistory: [],
            referenceDate: start.addingTimeInterval(86_400)
        )
        XCTAssertEqual(reverted.completedSessions, 0)
    }

    @MainActor
    func testHealthLinkMustMatchActivityAndCannotCountTwice() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Calendar.current.date(from: DateComponents(
            year: 2030, month: 1, day: 8
        ))!
        guard let plan = store.createTrainingPlan(
            title: "Two sessions", summary: "", weekCount: 1, startDate: start
        ) else { return XCTFail("Expected plan") }
        let first = addRun(
            store: store, planID: plan.id,
            dayID: plan.weeks[0].days[0].id, time: start
        )
        let second = addRun(
            store: store, planID: plan.id,
            dayID: plan.weeks[0].days[1].id, time: start
        )
        let walking = workout(activity: .walking, startedAt: start)
        let running = workout(activity: .running, startedAt: start)

        XCTAssertFalse(store.linkHealthWorkout(
            walking, toPlan: plan.id, sessionID: first.id
        ))
        XCTAssertTrue(store.linkHealthWorkout(
            running, toPlan: plan.id, sessionID: first.id
        ))
        XCTAssertFalse(store.linkHealthWorkout(
            running, toPlan: plan.id, sessionID: second.id
        ))
        let progress = store.trainingPlanProgress(
            store.trainingPlan(withID: plan.id)!,
            healthWorkouts: [walking, running],
            strengthHistory: [],
            referenceDate: start
        )
        XCTAssertEqual(progress.completedSessions, 1)
    }

    @MainActor
    func testCompletedHealthLinkedWorkoutCannotBeEditedUntilExplicitlyUnlinked() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Calendar.current.date(from: DateComponents(
            year: 2030, month: 1, day: 8
        ))!
        guard let plan = store.createTrainingPlan(
            title: "Edited session", summary: "", weekCount: 1, startDate: start
        ) else { return XCTFail("Expected plan") }

        var planned = addRun(
            store: store, planID: plan.id,
            dayID: plan.weeks[0].days[0].id, time: start
        )
        let healthRun = workout(activity: .running, startedAt: start)
        XCTAssertTrue(store.linkHealthWorkout(
            healthRun, toPlan: plan.id, sessionID: planned.id
        ))
        XCTAssertTrue(store.isPlanSessionCompleted(
            planID: plan.id,
            sessionID: planned.id,
            healthWorkouts: [healthRun],
            strengthHistory: []
        ))

        planned.kind = .walking
        store.updateSession(planned, inPlan: plan.id)

        // A linked completed workout is immutable from a stale plan editor.
        // This prevents retroactive changes to an already recorded activity.
        let lockedSession = store.trainingPlan(withID: plan.id)?
            .weeks.flatMap(\.days).flatMap(\.sessions)
            .first(where: { $0.id == planned.id })
        XCTAssertEqual(lockedSession?.kind, .running)
        XCTAssertTrue(store.isPlanSessionCompleted(
            planID: plan.id, sessionID: planned.id,
            healthWorkouts: [healthRun], strengthHistory: []
        ))

        // If the athlete explicitly unlinks the completion, editing is valid,
        // but the old Health record must never count for the new activity.
        store.unlinkHealthWorkout(planID: plan.id, sessionID: planned.id)
        store.updateSession(planned, inPlan: plan.id)
        let edited = store.trainingPlan(withID: plan.id)?
            .weeks.flatMap(\.days).flatMap(\.sessions)
            .first(where: { $0.id == planned.id })
        XCTAssertEqual(edited?.kind, .walking)
        XCTAssertNil(store.linkedHealthWorkoutID(
            planID: plan.id, sessionID: planned.id
        ))
        XCTAssertFalse(store.isPlanSessionCompleted(
            planID: plan.id, sessionID: planned.id,
            healthWorkouts: [healthRun], strengthHistory: []
        ))
        let progress = store.trainingPlanProgress(
            store.trainingPlan(withID: plan.id)!,
            healthWorkouts: [healthRun],
            strengthHistory: [],
            referenceDate: start
        )
        XCTAssertEqual(progress.completedSessions, 0)
    }

    @MainActor
    func testCanonicalCompletionKeepsPlanProgressAndSessionStateInSync() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let today = Calendar.current.startOfDay(for: Date())
        guard let plan = store.createTrainingPlan(
            title: "Consistent progress", summary: "",
            weekCount: 1, startDate: today
        ) else {
            return XCTFail("Expected plan")
        }
        let planned = addRun(
            store: store, planID: plan.id,
            dayID: plan.weeks[0].days[0].id, time: today
        )
        let healthRun = workout(activity: .running, startedAt: today)

        func completion() -> Bool {
            store.isPlanSessionCompleted(
                planID: plan.id,
                sessionID: planned.id,
                healthWorkouts: [healthRun],
                strengthHistory: []
            )
        }

        func count() -> Int {
            guard let updated = store.trainingPlan(withID: plan.id) else {
                return -1
            }
            return store.trainingPlanProgress(
                updated, healthWorkouts: [healthRun],
                strengthHistory: [], referenceDate: today
            ).completedSessions
        }

        XCTAssertFalse(completion())
        XCTAssertEqual(count(), 0)
        XCTAssertTrue(store.linkHealthWorkout(
            healthRun, toPlan: plan.id, sessionID: planned.id
        ))
        XCTAssertTrue(completion())
        XCTAssertEqual(count(), 1)

        store.setPlanSessionSkipped(
            planID: plan.id, sessionID: planned.id, skipped: true
        )
        XCTAssertFalse(completion())
        XCTAssertEqual(count(), 0)

        store.setPlanSessionSkipped(
            planID: plan.id, sessionID: planned.id, skipped: false
        )
        XCTAssertTrue(completion())
        XCTAssertEqual(count(), 1)

        store.unlinkHealthWorkout(
            planID: plan.id, sessionID: planned.id
        )
        XCTAssertFalse(completion())
        XCTAssertEqual(count(), 0)

        store.setPlanSessionManuallyCompleted(
            planID: plan.id, sessionID: planned.id, completed: true
        )
        XCTAssertTrue(completion())
        XCTAssertEqual(count(), 1)
    }

    @MainActor
    func testLinkedWorkoutRemovedFromHealthIsNotCounted() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Calendar.current.date(from: DateComponents(
            year: 2030, month: 1, day: 8
        ))!
        guard let plan = store.createTrainingPlan(
            title: "Deleted workout", summary: "",
            weekCount: 1, startDate: start
        ) else { return XCTFail("Expected plan") }
        let planned = addRun(
            store: store, planID: plan.id,
            dayID: plan.weeks[0].days[0].id, time: start
        )
        let healthRun = workout(activity: .running, startedAt: start)
        XCTAssertTrue(store.linkHealthWorkout(
            healthRun, toPlan: plan.id, sessionID: planned.id
        ))
        // Health is read and covers the day, but the linked run is gone. An empty
        // list means that Health is not read yet, which never undoes a workout.
        let other = workout(activity: .running, startedAt: start.addingTimeInterval(-30 * 86_400))
        let progress = store.trainingPlanProgress(
            store.trainingPlan(withID: plan.id)!,
            healthWorkouts: [other],
            strengthHistory: [],
            referenceDate: start
        )
        XCTAssertEqual(progress.completedSessions, 0)
    }

    @MainActor
    func testOnlyExplicitIPhonePlanOriginAutoLinksAHealthRun() throws {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let today = Calendar.current.startOfDay(for: Date())
        let plan = try XCTUnwrap(store.createTrainingPlan(
            title: "Plan-linked run", summary: "",
            weekCount: 1, startDate: today
        ))
        let first = addRun(
            store: store, planID: plan.id,
            dayID: plan.weeks[0].days[0].id, time: today
        )
        let second = addRun(
            store: store, planID: plan.id,
            dayID: plan.weeks[0].days[1].id, time: today
        )
        let healthRun = workout(activity: .running, startedAt: today)
        var phone = PhoneWorkout(
            walking: false, start: today, lastCheckpoint: today
        )
        phone.end = today.addingTimeInterval(1_800)
        phone.healthID = healthRun.id

        // A same-day workout with no explicit plan origin must be ignored.
        store.reconcilePlanLinkedPhoneWorkouts(
            [phone], healthWorkouts: [healthRun]
        )
        XCTAssertNil(store.linkedHealthWorkoutID(
            planID: plan.id, sessionID: first.id
        ))
        phone.plannedPlanID = plan.id
        phone.plannedSessionID = first.id
        store.reconcilePlanLinkedPhoneWorkouts(
            [phone], healthWorkouts: [healthRun]
        )
        XCTAssertEqual(store.linkedHealthWorkoutID(
            planID: plan.id, sessionID: first.id
        ), healthRun.id)
        XCTAssertNil(store.linkedHealthWorkoutID(
            planID: plan.id, sessionID: second.id
        ))
        // Reprocessing on HealthKit refresh must not credit a second session.
        store.reconcilePlanLinkedPhoneWorkouts(
            [phone], healthWorkouts: [healthRun]
        )
        XCTAssertTrue(store.isPlanSessionCompleted(
            planID: plan.id, sessionID: first.id,
            healthWorkouts: [healthRun], strengthHistory: []
        ))
        XCTAssertFalse(store.isPlanSessionCompleted(
            planID: plan.id, sessionID: second.id,
            healthWorkouts: [healthRun], strengthHistory: []
        ))

        // Explicit unlink must not be undone by the next Health refresh.
        store.unlinkHealthWorkout(planID: plan.id, sessionID: first.id)
        store.reconcilePlanLinkedPhoneWorkouts(
            [phone], healthWorkouts: [healthRun]
        )
        XCTAssertNil(store.linkedHealthWorkoutID(
            planID: plan.id, sessionID: first.id
        ))
        // Manual re-link remains possible after choosing the Health workout.
        XCTAssertTrue(store.linkHealthWorkout(
            healthRun, toPlan: plan.id, sessionID: first.id
        ))
    }

    @MainActor
    func testCompletedRunStaysCompletedWhenItsRecordingIsNoLongerLoaded() throws {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Calendar.current.startOfDay(for: Date())
        let plan = try XCTUnwrap(store.createTrainingPlan(
            title: "Marathon", summary: "", weekCount: 16, startDate: start))
        let planned = addRun(store: store, planID: plan.id, dayID: plan.weeks[0].days[0].id, time: start)
        let run = workout(activity: .running, startedAt: start)
        XCTAssertTrue(store.linkHealthWorkout(run, toPlan: plan.id, sessionID: planned.id))
        func completed(_ loaded: [WorkoutSummary]) throws -> (Bool, Int) {
            let current = try XCTUnwrap(store.trainingPlan(withID: plan.id))
            return (store.isPlanSessionCompleted(planID: plan.id, sessionID: planned.id,
                                                healthWorkouts: loaded, strengthHistory: []),
                    store.trainingPlanProgress(current, healthWorkouts: loaded, strengthHistory: [],
                                               referenceDate: start).completedSessions)
        }
        let later = workout(activity: .running, startedAt: start.addingTimeInterval(95 * 86_400))
        let earlier = workout(activity: .running, startedAt: start.addingTimeInterval(-30 * 86_400))

        var result = try completed([])
        XCTAssertTrue(result.0, "Apple Health is not read yet")
        XCTAssertEqual(result.1, 1)
        result = try completed([later])
        XCTAssertTrue(result.0, "Older than the loaded months")
        XCTAssertEqual(result.1, 1)
        result = try completed([later, earlier])
        XCTAssertFalse(result.0, "Deleted in Apple Health")
        XCTAssertEqual(result.1, 0)
    }
}
