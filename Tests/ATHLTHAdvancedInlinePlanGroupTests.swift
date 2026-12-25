import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHAdvancedInlinePlanGroupTests: XCTestCase {
    func testActivityChipsDistinguishRunningTreadmillAndStrength() throws {
        let runner = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                $0.type == .intervals
            }
        ).plannedSession()
        let chest = try XCTUnwrap(
            ATHLTHCuratedStrengthWorkouts.entries.first {
                $0.tags.contains("chest")
            }
        ).plannedSession()

        let treadmill = ATHLTHPlanStructuredWorkoutBlueprint(
            title: "Treadmill", kind: .running, durationMinutes: 20,
            routeID: nil,
            blocks: ATHLTHRunningExercisePreset.treadmill.blocks(in: .main)
        ).applying(to: nil)
    }

    func testRunningSubfilterKeepsIntervalsWithoutShowingEasyRuns() throws {
        let interval = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                $0.type == .intervals
            }
        )
        let easy = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                $0.type == .easy
            }
        )
        let filter = ATHLTHWorkoutDiscoveryFilter(runningType: .intervals)
        XCTAssertTrue(filter.matches(interval))
        XCTAssertFalse(filter.matches(easy))
    }
}
