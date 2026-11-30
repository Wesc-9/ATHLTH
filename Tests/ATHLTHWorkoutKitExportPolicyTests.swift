import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutKitExportPolicyTests: XCTestCase {
    private func recipe(steps: [WatchRunningWorkoutStep]) -> WatchPreparedWorkoutTransfer {
        WatchPreparedWorkoutTransfer(id: UUID(), title: "Intervals", summary: "",
            kind: .running, routeID: nil,
            runningWorkout: WatchRunningWorkoutTransfer(title: "Intervals", steps: steps),
            audioCoach: nil, updatedAt: Date())
    }

    private func step(phase: String = "work", seconds: Double = 60) -> WatchRunningWorkoutStep {
        WatchRunningWorkoutStep(id: UUID(), title: "Interval", measure: .time,
            distanceMeters: nil, durationSeconds: seconds, intensityText: nil, phase: phase)
    }

    func testPlainIntervalsCanExport() {
        XCTAssertTrue(ATHLTHWorkoutKitExportPolicy.canExport(recipe(steps: [
            step(phase: "warmup"), step(), step(phase: "recovery"), step(phase: "cooldown")
        ])))
    }

    func testRejectsUnrepresentableTargetsAndRoutes() {
        var target = step()
        target.targetHeartRateZone = 3
        XCTAssertFalse(ATHLTHWorkoutKitExportPolicy.canExport(recipe(steps: [target])))
        var routed = recipe(steps: [step()])
        routed.routeID = UUID()
        XCTAssertFalse(ATHLTHWorkoutKitExportPolicy.canExport(routed))
        XCTAssertFalse(ATHLTHWorkoutKitExportPolicy.canExport(recipe(steps: [step(seconds: .nan)])))
        XCTAssertFalse(ATHLTHWorkoutKitExportPolicy.canExport(recipe(steps: [step(), step(phase: "warmup")])))
    }

    func testSharedWorkoutCannotBypassLobbyViaWorkoutKit() {
        var shared = recipe(steps: [step()])
        XCTAssertTrue(ATHLTHWorkoutKitExportPolicy.canExport(shared))
        shared.sharedLobbySourceID = UUID()
        XCTAssertFalse(ATHLTHWorkoutKitExportPolicy.canExport(shared))
    }

    func testTodayAdapterPreservesSharedLobbySource() throws {
        let source = UUID()
        let today = WatchTodayWorkoutTransfer(planID: UUID(), workoutID: UUID(),
            title: "Shared run", summary: "", kind: .running,
            scheduledStart: Date(), durationMinutes: 30, distanceKilometers: nil,
            routeID: nil, runningWorkout: nil, audioCoach: nil, updatedAt: Date(),
            sharedLobbySourceID: source)
        let encoded = try JSONEncoder().encode(today)
        let decoded = try JSONDecoder().decode(WatchTodayWorkoutTransfer.self, from: encoded)
        let prepared = try XCTUnwrap(ATHLTHWatchTodayLaunchAdapter.prepared(from: decoded))
        XCTAssertEqual(prepared.sharedLobbySourceID, source)
        XCTAssertEqual(prepared.plannedSessionID, today.workoutID)
    }

}
