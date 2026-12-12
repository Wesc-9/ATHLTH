import Combine
import Foundation
import XCTest
@testable import ATHLTH

/// Train is a persistent tab and can refresh when foregrounded, when the
/// calendar day rolls over, and on account changes. A no-op refresh must
/// not rebroadcast the entire training-plan graph or schedule a disk write.
@MainActor
final class ATHLTHPlanRefreshPerformanceTests: XCTestCase {
    private func samplePlan() -> TrainingPlan {
        let today = Calendar.current.startOfDay(for: Date())
        return TrainingPlan(
            id: UUID(), ownerID: UUID(), title: "Training",
            summary: "", visibility: .privateOnly, version: 1,
            weeks: [TrainingPlanWeek(
                id: UUID(), weekNumber: 1, title: "Week",
                days: (1...7).map { day in
                    TrainingPlanDay(
                        id: UUID(), dayIndex: day, title: "", sessions: []
                    )
                }
            )],
            tags: [], createdAt: today, updatedAt: today,
            startDate: today
        )
    }

    func testPersonalPlanLinkProjectionOnlyHidesExplicitLinkedCopies() {
        let scheduled = UUID(), otherScheduled = UUID(), staleSource = UUID()
        let linked = UUID(), second = UUID(), unrelated = UUID(), stale = UUID()
        let result = ATHLTHPersonalPlanLinks.projection(
            scheduledIDs: [scheduled, otherScheduled],
            templates: [
                (linked, ["saved-source:" + scheduled.uuidString]),
                (second, ["saved-source:" + otherScheduled.uuidString]),
                (unrelated, ["ordinary-tag"]),
                (stale, ["saved-source:" + staleSource.uuidString])
            ],
            favoriteIDs: [linked.uuidString, unrelated.uuidString]
        )
        XCTAssertEqual(result.hiddenCopyIDs, [linked, second])
        XCTAssertEqual(result.matchedFavorites,
                       [linked.uuidString, unrelated.uuidString, scheduled.uuidString])
        XCTAssertFalse(result.matchedFavorites.contains(otherScheduled.uuidString))
    }

    func testRepeatedNoOpPlanRefreshDoesNotInvalidateObservers() throws {
        let suite = "ATHLTHPlanPerformance.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let plan = samplePlan()
        let store = AppSessionStore(activePlan: plan, defaults: defaults)
        store.refreshActivePlanForToday()
        XCTAssertEqual(store.activePlan?.id, plan.id)

        var publications = 0
        let subscription = store.objectWillChange.sink {
            publications += 1
        }
        defer { subscription.cancel() }

        for _ in 0..<6 {
            store.refreshActivePlanForToday()
        }
        XCTAssertEqual(
            publications, 0,
            "An unchanged plan must not repeatedly publish or schedule saves."
        )
        XCTAssertEqual(store.activePlan?.id, plan.id)
    }

    func testProjectionMemoCachesNilAndInvalidatesEveryInputChange() {
        let memo = ATHLTHProjectionMemo<[Int], Int?>()
        var computations = 0
        func projected(_ key: [Int]) -> Int? {
            memo.value(for: key) {
                computations += 1
                return key.isEmpty ? nil : key.reduce(0, +)
            }
        }
        XCTAssertNil(projected([]))
        XCTAssertNil(projected([]))
        XCTAssertEqual(computations, 1)
        XCTAssertEqual(projected([1, 2]), 3)
        XCTAssertEqual(projected([1, 2]), 3)
        XCTAssertEqual(computations, 2)
        XCTAssertEqual(projected([1, 3]), 4)
        XCTAssertEqual(computations, 3)
        memo.clear()
        XCTAssertEqual(projected([1, 3]), 4)
        XCTAssertEqual(computations, 4)
    }

    func testBoundedProjectionMemoReusesAndEvictsLeastRecentlyUsedValues() {
        let memo = ATHLTHBoundedProjectionMemo<Int, String>(capacity: 2)
        memo.insert("one", for: 1)
        memo.insert("two", for: 2)
        XCTAssertEqual(memo.cachedValue(for: 1), "one")
        memo.insert("three", for: 3)
        XCTAssertNil(memo.cachedValue(for: 2))
        XCTAssertEqual(memo.value(for: 1) { XCTFail("Recomputed"); return "" }, "one")
        memo.clear()
        XCTAssertNil(memo.cachedValue(for: 1))
    }

    func testIndexedPlanCompletionInvalidatesOnPlanReplacement() throws {
        let suite = "ATHLTHPlanIndex.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var plan = samplePlan()
        let workout = PlannedSession(
            id: UUID(), title: "Strength", kind: .strength,
            scheduledStart: nil, durationMinutes: 30,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        plan.weeks[0].days[0].sessions = [workout]
        let store = AppSessionStore(activePlan: plan, defaults: defaults)
        store.setPlanSessionManuallyCompleted(planID: plan.id, sessionID: workout.id, completed: true)
        XCTAssertTrue(store.isPlanSessionCompleted(planID: plan.id, sessionID: workout.id, healthWorkouts: [], strengthHistory: []))
        plan.weeks[0].days[0].sessions = []
        store.activePlan = plan
        XCTAssertFalse(store.isPlanSessionCompleted(planID: plan.id, sessionID: workout.id, healthWorkouts: [], strengthHistory: []))
    }

    func testProjectionGateDetectsSameCountMiddleEditsAndReset() {
        let gate = ATHLTHProjectionChangeGate<[Int]>()
        XCTAssertTrue(gate.changed([1, 2, 3]))
        XCTAssertFalse(gate.changed([1, 2, 3]))
        XCTAssertTrue(gate.changed([1, 8, 3]))
        XCTAssertFalse(gate.changed([1, 8, 3]))
        gate.reset()
        XCTAssertTrue(gate.changed([1, 8, 3]))
    }

    func testRefreshCoalescerCachesSuccessButNotFailureAndResets() async {
        let gate = ATHLTHRefreshCoalescer()
        var reads = 0
        await gate.run(maxAge: 60) { reads += 1; return false }
        await gate.run(maxAge: 60) { reads += 1; return true }
        await gate.run(maxAge: 60) { reads += 1; return true }
        XCTAssertEqual(reads, 2)
        await gate.run(maxAge: 60, force: true) { reads += 1; return true }
        XCTAssertEqual(reads, 3)
        gate.reset()
        await gate.run(maxAge: 60) { reads += 1; return true }
        XCTAssertEqual(reads, 4)
    }

    func testRefreshCoalescerUsesElapsedTimeAndExpiresAtBoundary() async {
        var uptime: TimeInterval = 100
        let gate = ATHLTHRefreshCoalescer(uptime: { uptime })
        var reads = 0
        await gate.run(maxAge: 60) { reads += 1; return true }
        uptime = 159
        await gate.run(maxAge: 60) { reads += 1; return true }
        XCTAssertEqual(reads, 1)
        uptime = 160
        await gate.run(maxAge: 60) { reads += 1; return true }
        XCTAssertEqual(reads, 2)
        // Fail open for a backwards or invalid elapsed reading.
        uptime = 90
        await gate.run(maxAge: 60) { reads += 1; return true }
        XCTAssertEqual(reads, 3)
    }

    func testEmptyPlansRefreshDoesNotPublish() throws {
        let suite = "ATHLTHNoPlansPerformance.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppSessionStore(defaults: defaults)
        var publications = 0
        let subscription = store.objectWillChange.sink {
            publications += 1
        }
        defer { subscription.cancel() }

        store.refreshActivePlanForToday()
        store.refreshActivePlanForToday()

        XCTAssertNil(store.activePlan)
        XCTAssertEqual(publications, 0)
    }
}
