import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutPacePlanTests: XCTestCase {
    private func run(
        _ sequence: Int, phase: WorkoutPhaseKind,
        zoneLabel: String? = nil
    ) -> WorkoutTemplateBlock {
        var step = WorkoutTemplateBlock(
            sequence: sequence, kind: .run, title: "Run \(sequence)",
            exerciseSlug: nil, distanceMeters: 2_000,
            repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: phase
        )
        step.sourceIntensityZoneLabel = zoneLabel
        if zoneLabel != nil {
            step.targetHeartRatePercentMin = 80
            step.targetHeartRatePercentMax = 90
        }
        return step
    }

    func testSharedTargetChangesOnlyWorkNotWarmupOrRecovery() {
        let original = [
            run(1, phase: .warmup),
            run(2, phase: .main, zoneLabel: "Z4"),
            run(3, phase: .recovery),
            run(4, phase: .main, zoneLabel: "Z4")
        ]
        let selected = ATHLTHWorkoutPacePlan(
            scope: .allWork, sharedPaceSecondsPerKilometer: 305
        )
        let updated = ATHLTHWorkoutQuickGoalApplier.apply(.pacePlan(selected), to: original)
        XCTAssertNil(updated[0].targetPaceSecondsPerKilometer)
        XCTAssertEqual(updated[1].targetPaceSecondsPerKilometer, 305)
        XCTAssertNil(updated[2].targetPaceSecondsPerKilometer)
        XCTAssertEqual(updated[3].targetPaceSecondsPerKilometer, 305)
        XCTAssertEqual(updated[1].sourceIntensityZoneLabel, "Z4")
        XCTAssertEqual(updated[1].targetHeartRatePercentMin, 80)
        XCTAssertEqual(updated[1].targetHeartRatePercentMax, 90)
        XCTAssertNil(original[1].targetPaceSecondsPerKilometer)
    }

    func testCheckedTargetsCanIncludeWarmupButNeverRecoveryOrRest() {
        let original = [
            run(1, phase: .warmup),
            run(2, phase: .main),
            run(3, phase: .recovery),
            WorkoutTemplateBlock(
                sequence: 4, kind: .rest, title: "Passive pause",
                exerciseSlug: nil, distanceMeters: nil,
                repetitions: nil, durationSeconds: 90,
                targetWeightKilograms: nil, loadNote: nil,
                notes: nil, phase: .recovery
            )
        ]
        let selection = ATHLTHWorkoutPacePlan(
            scope: .selectedSteps, sharedPaceSecondsPerKilometer: 370,
            selectedIndices: [0, 2, 3]
        )
        let updated = ATHLTHWorkoutQuickGoalApplier.apply(.pacePlan(selection), to: original)
        XCTAssertEqual(updated[0].targetPaceSecondsPerKilometer, 370)
        XCTAssertNil(updated[1].targetPaceSecondsPerKilometer)
        XCTAssertNil(updated[2].targetPaceSecondsPerKilometer)
        XCTAssertNil(updated[3].targetPaceSecondsPerKilometer)
        XCTAssertEqual(updated[3].durationSeconds, 90)
    }

    func testIndividualTargetsFollowOriginalStepOrder() {
        let original = [run(1, phase: .warmup), run(2, phase: .main), run(3, phase: .main)]
        let plan = ATHLTHWorkoutPacePlan(
            scope: .individual, sharedPaceSecondsPerKilometer: 330,
            selectedIndices: [1, 2],
            individualPaces: [1: 300, 2: 315]
        )
        let updated = ATHLTHWorkoutQuickGoalApplier.apply(.pacePlan(plan), to: original)
        XCTAssertNil(updated[0].targetPaceSecondsPerKilometer)
        XCTAssertEqual(updated[1].targetPaceSecondsPerKilometer, 300)
        XCTAssertEqual(updated[2].targetPaceSecondsPerKilometer, 315)
        XCTAssertEqual(updated.map(\.sequence), original.map(\.sequence))
        XCTAssertEqual(updated.map(\.distanceMeters), original.map(\.distanceMeters))
    }
    @MainActor
    func testTenKPaceCatalogKeepsItsEightStepsAndSourceZones() throws {
        let source = try XCTUnwrap(
            ATHLTHZonedPlanLibrary.workoutCatalogEntries.first {
                $0.slug == "zoned-rp-002" // Source workout: 10K Pace, eight steps
            }
        )
        XCTAssertEqual(source.blocks.count, 8)
        let personal = ATHLTHWorkoutLibraryPersonalization.blankTargets(source.blocks)
        XCTAssertEqual(personal.count, 8)
        let plan = ATHLTHWorkoutPacePlan(
            scope: .allWork,
            sharedPaceSecondsPerKilometer: 300
        )
        let updated = ATHLTHWorkoutQuickGoalApplier.apply(
            .pacePlan(plan), to: personal
        )
        XCTAssertEqual(updated.count, 8)
        XCTAssertEqual(updated.map(\.title), personal.map(\.title))
        XCTAssertEqual(updated.map(\.durationSeconds),
                       personal.map(\.durationSeconds))
        XCTAssertEqual(updated.map(\.distanceMeters),
                       personal.map(\.distanceMeters))
        XCTAssertEqual(updated.map(\.sourceIntensityZoneLabel),
                       personal.map(\.sourceIntensityZoneLabel))
        XCTAssertTrue(updated.contains {
            $0.resolvedPhase == .main &&
                $0.targetPaceSecondsPerKilometer == 300
        })
    }


    func testWholeWorkoutAndScopedPulseTargetsNeverTouchEitherPauseType() {
        var active = run(3, phase: .main)
        active.activityTag = "active_recovery"
        active.targetHeartRateZone = 1
        var passive = run(4, phase: .recovery)
        passive.kind = .rest
        let source = [run(1, phase: .warmup), run(2, phase: .main),
                      active, passive, run(5, phase: .cooldown)]
        let all = ATHLTHWorkoutPacePlan(scope: .allWorkout, sharedPaceSecondsPerKilometer: 320)
        let paced = ATHLTHWorkoutQuickGoalApplier.apply(.pacePlan(all), to: source)
        XCTAssertEqual(paced.map(\.targetPaceSecondsPerKilometer), [320, 320, nil, nil, 320])
        let pulse = ATHLTHWorkoutPacePlan(scope: .allWorkout,
            sharedPaceSecondsPerKilometer: 0, sharedHeartRateZone: 4)
        let zoned = ATHLTHWorkoutQuickGoalApplier.apply(.pacePlan(pulse), to: source)
        XCTAssertEqual(zoned.map(\.targetHeartRateZone), [4, 4, 1, nil, 4])
        var chosen = pulse
        chosen.scope = .selectedSteps
        chosen.selectedIndices = [0, 2, 3, 4]
        let selected = ATHLTHWorkoutQuickGoalApplier.apply(.pacePlan(chosen), to: source)
        XCTAssertEqual(selected.map(\.targetHeartRateZone), [4, nil, 1, nil, 4])
        XCTAssertEqual(zoned[2], source[2])
        XCTAssertEqual(zoned[3], source[3])
        XCTAssertEqual(zoned.map(\.durationSeconds), source.map(\.durationSeconds))
    }

}
