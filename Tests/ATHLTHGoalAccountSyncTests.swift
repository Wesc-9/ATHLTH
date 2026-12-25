import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHGoalAccountSyncTests: XCTestCase {
    private func item(
        id: UUID = UUID(), title: String = "Run 10 km",
        image: String? = nil, lastSavedAt: Date? = nil
    ) -> ATHLTHCloudGoal {
        ATHLTHCloudGoal(
            goal: ATHLTHGoal(
                id: id, title: title, category: .endurance,
                lastSavedAt: lastSavedAt, dataSource: .manual
            ),
            coverBase64: image
        )
    }

    @MainActor
    func testPlanSleepGoalIsOptionalPrivateAndPlanScoped() throws {
        let store = GoalStore()
        let owner = UUID()
        let plan = UUID()
        let other = UUID()
        let date = Date()
        store.switchAccount(owner)
        defer {
            for goal in store.goals { store.delete(goal.id) }
            store.switchAccount(nil)
        }
        XCTAssertNil(store.planSleepTargetMinutes(for: plan, ownerID: owner))
        store.setPlanSleepTarget(minutes: 450, for: plan, ownerID: owner, startDate: date, deadline: nil)
        let target = try XCTUnwrap(store.goals.first)
        XCTAssertEqual(target.target?.targetValue, 27000)
        XCTAssertEqual(target.privacy, .privateOnly)
        XCTAssertFalse(target.isPrimary)
        XCTAssertTrue(target.milestones.isEmpty)
        XCTAssertNil(store.planSleepTargetMinutes(for: plan, ownerID: UUID()))
        store.setLinkedPlan(other, goalIDs: [target.id])
        store.setLinkedPlan(plan, goalIDs: [])
        XCTAssertEqual(store.planSleepTargetMinutes(for: plan, ownerID: owner), 450)
        XCTAssertNil(store.planSleepTargetMinutes(for: other, ownerID: owner))
        store.setPlanSleepTarget(minutes: 480, for: plan, ownerID: owner, startDate: date, deadline: nil)
        XCTAssertEqual(store.goals.count, 1)
        XCTAssertEqual(store.planSleepTargetMinutes(for: plan, ownerID: owner), 480)
        store.setPlanSleepTarget(minutes: nil, for: plan, ownerID: owner, startDate: date, deadline: nil)
        XCTAssertTrue(store.goals.isEmpty)
    }

    func testGoalUpdateDoesNotIntroduceLocalBodyMeasurements() {
        let goal = item()
        let reading = ATHLTHBodyMeasurement(metric: .weight, value: 68, date: Date(timeIntervalSince1970: 1_800_000_000))
        let fresh = ATHLTHCloudGoalDocument(goals: [], measurements: [])
        XCTAssertTrue(fresh.replacingGoals([goal]).measurements.isEmpty)
        let legacy = ATHLTHCloudGoalDocument(goals: [], measurements: [reading])
        XCTAssertEqual(legacy.replacingGoals([goal]).measurements, [reading])
        XCTAssertEqual(legacy.replacingGoals([goal]).goals, [goal])
    }

    func testFreshIPadImportsAnExistingIPhoneGoal() {
        let remote = item()
        let outcome = ATHLTHGoalMergePolicy.reconcile(
            base: [], local: [], remote: [remote]
        )
        XCTAssertEqual(outcome.merged, [remote])
        XCTAssertTrue(outcome.conflictingIDs.isEmpty)
    }

    func testIndependentOfflineGoalEditsMergeWithoutDataLoss() {
        let local = item(title: "Strength")
        let remote = item(title: "Marathon")
        let outcome = ATHLTHGoalMergePolicy.reconcile(
            base: [], local: [local], remote: [remote]
        )
        XCTAssertEqual(Set(outcome.merged.map(\.id)), Set([local.id, remote.id]))
        XCTAssertTrue(outcome.conflictingIDs.isEmpty)
    }

    func testGoalDeletionIsNotResurrectedOnOtherDevice() {
        let existing = item()
        let outcome = ATHLTHGoalMergePolicy.reconcile(
            base: [existing], local: [], remote: [existing]
        )
        XCTAssertTrue(outcome.merged.isEmpty)
        XCTAssertTrue(outcome.conflictingIDs.isEmpty)
    }

    func testMostRecentlySavedGoalWinsWithoutPrompt() {
        let id = UUID()
        let older = Date(timeIntervalSince1970: 1_800_000_000)
        let newer = older.addingTimeInterval(60)
        let existing = item(id: id, title: "Original")
        let local = item(id: id, title: "iPhone edit", lastSavedAt: newer)
        let remote = item(id: id, title: "iPad edit", lastSavedAt: older)
        let outcome = ATHLTHGoalMergePolicy.reconcile(
            base: [existing], local: [local], remote: [remote]
        )
        XCTAssertEqual(outcome.merged, [local])
        XCTAssertTrue(outcome.conflictingIDs.isEmpty)
    }

    func testCloudNewerGoalWinsWithoutPrompt() {
        let id = UUID()
        let older = Date(timeIntervalSince1970: 1_800_000_000)
        let newer = older.addingTimeInterval(60)
        let existing = item(id: id, title: "Original")
        let local = item(id: id, title: "iPhone edit", lastSavedAt: older)
        let remote = item(id: id, title: "iPad edit", lastSavedAt: newer)
        let outcome = ATHLTHGoalMergePolicy.reconcile(
            base: [existing], local: [local], remote: [remote]
        )
        XCTAssertEqual(outcome.merged, [remote])
        XCTAssertTrue(outcome.conflictingIDs.isEmpty)
    }

    func testConcurrentDeleteIsNeverResurrected() {
        let id = UUID()
        let existing = item(id: id, title: "Original")
        let remoteEdit = item(id: id, title: "Changed", lastSavedAt: .now)
        let outcome = ATHLTHGoalMergePolicy.reconcile(
            base: [existing], local: [], remote: [remoteEdit]
        )
        XCTAssertTrue(outcome.merged.isEmpty)
        XCTAssertTrue(outcome.conflictingIDs.isEmpty)
    }

    func testChangedCoverUsesMostRecentSave() {
        let id = UUID()
        let older = Date(timeIntervalSince1970: 1_800_000_000)
        let newer = older.addingTimeInterval(60)
        let existing = item(id: id, image: "one")
        let local = item(id: id, image: "two", lastSavedAt: older)
        let remote = item(id: id, image: "three", lastSavedAt: newer)
        let outcome = ATHLTHGoalMergePolicy.reconcile(
            base: [existing], local: [local], remote: [remote]
        )
        XCTAssertEqual(outcome.merged, [remote])
        XCTAssertTrue(outcome.conflictingIDs.isEmpty)
    }
}
