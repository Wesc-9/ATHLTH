import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHLiveWorkoutEngineRouterTests: XCTestCase {
    private func block(
        _ title: String,
        kind: WorkoutTemplateBlockKind,
        sequence: Int,
        phase: WorkoutPhaseKind = .main
    ) -> WorkoutTemplateBlock {
        WorkoutTemplateBlock(
            sequence: sequence,
            kind: kind,
            title: title,
            exerciseSlug: nil,
            distanceMeters: nil,
            repetitions: nil,
            durationSeconds: 120,
            targetWeightKilograms: nil,
            loadNote: nil,
            notes: nil,
            phase: phase
        )
    }

    func testUniversalExecutionRecipeUsesSameBlocksAndOneIdentityAcrossEntrypoints() throws {
        let sourceID = UUID()
        var cycling = block(
            "Cycle", kind: .note, sequence: 1, phase: .warmup
        )
        cycling.activityTag = "cycling"
        let strength = block(
            "Squat", kind: .exercise, sequence: 2, phase: .main
        )
        let pause = block(
            "Rest", kind: .rest, sequence: 3, phase: .recovery
        )
        var running = block(
            "Run", kind: .run, sequence: 4, phase: .cooldown
        )
        running.cardioActivity = .running
        let authored = [cycling, strength, pause, running]
        var expected = authored
        expected[3].exerciseSlug = "running"

        var source = PlannedSession(
            id: sourceID, title: "Cycle + Strength + Run", kind: .custom,
            scheduledStart: nil, durationMinutes: 20,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        ATHLTHUnifiedWorkout.apply(
            blocks: authored, title: source.title, routeID: nil,
            estimatedMinutes: 20, to: &source
        )

        // The same source can arrive as a quick session, scheduled entry,
        // linked plan day or private library copy. Only its presentation
        // metadata changes; the live recipe and source ID do not.
        var scheduled = source
        scheduled.scheduledStart = Date(timeIntervalSince1970: 1_900_000_000)
        var planDay = source
        planDay.notes = "Day 1 of training plan"
        var libraryCopy = source
        libraryCopy.workoutTemplateID = UUID()
        for candidate in [source, scheduled, planDay, libraryCopy] {
            let recipe = ATHLTHUniversalWorkoutExecutionRecipe(
                workout: candidate
            )
            XCTAssertEqual(recipe.workoutID, sourceID)
            XCTAssertEqual(recipe.activityCategory, "hybrid")
            XCTAssertEqual(recipe.blocks, expected)
            XCTAssertEqual(
                try XCTUnwrap(recipe.activeRoute(at: 0)).engine, .cycling
            )
            XCTAssertEqual(
                try XCTUnwrap(recipe.activeRoute(at: 1)).engine, .strength
            )
            XCTAssertEqual(
                try XCTUnwrap(recipe.activeRoute(at: 2)).engine, .recovery
            )
            XCTAssertEqual(
                try XCTUnwrap(recipe.activeRoute(at: 3)).engine, .endurance
            )
            for index in 0..<3 {
                let transition = try XCTUnwrap(
                    recipe.transition(after: index)
                )
                XCTAssertTrue(transition.preservesWorkoutIdentity)
                XCTAssertEqual(transition.next.blockIndex, index + 1)
                XCTAssertEqual(transition.next.workoutID, sourceID)
            }
            XCTAssertNil(recipe.transition(after: 3))
        }
    }

    func testUniversalExecutionRecipeProjectsSimpleWalkingWithoutRunningControls() throws {
        var walk = PlannedSession(
            id: UUID(), title: "Walking", kind: .walking,
            scheduledStart: nil, durationMinutes: 30,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        let simple = ATHLTHUniversalWorkoutExecutionRecipe(workout: walk)
        XCTAssertEqual(simple.activityCategory, "walking")
        XCTAssertEqual(simple.blocks.first?.cardioActivity, .walking)
        XCTAssertEqual(simple.activeRoute(at: 0)?.workoutID, walk.id)
        XCTAssertEqual(simple.activeRoute(at: 0)?.engine, .endurance)
        XCTAssertNil(simple.activeRoute(at: 1))
        XCTAssertNil(simple.transition(after: 0))

        // Planning the same prescription changes only its schedule.
        walk.scheduledStart = Date(timeIntervalSince1970: 1_900_000_000)
        let scheduled = ATHLTHUniversalWorkoutExecutionRecipe(workout: walk)
        XCTAssertEqual(scheduled.blocks, simple.blocks)
        XCTAssertEqual(scheduled.workoutID, simple.workoutID)
    }

    func testHybridWorkoutSwitchesInterfaceWithoutChangingIdentity() throws {
        let workoutID = UUID()
        let blocks = [
            block("Warm-up", kind: .exercise, sequence: 1, phase: .warmup),
            block("4 x 4", kind: .run, sequence: 2),
            block("Recovery", kind: .rest, sequence: 3, phase: .recovery),
            block("Squats", kind: .exercise, sequence: 4),
            block("Cool-down", kind: .note, sequence: 5, phase: .cooldown)
        ]
        let expected: [ATHLTHLiveWorkoutEngine] = [
            .strength, .endurance, .recovery, .strength, .instructions
        ]
        let routes = try blocks.indices.map { index in
            try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
                workoutID: workoutID, blocks: blocks, index: index
            ))
        }
        XCTAssertEqual(routes.map(\.engine), expected)
        XCTAssertTrue(routes.allSatisfy { $0.workoutID == workoutID })
        for i in 1..<routes.count {
            let transition = try XCTUnwrap(
                ATHLTHLiveWorkoutEngineRouter.transition(
                    from: routes[i - 1], to: routes[i]
                )
            )
            XCTAssertTrue(transition.preservesWorkoutIdentity)
            XCTAssertTrue(transition.switchesEngine)
        }
    }

    func testConsecutiveIntervalsDoNotNeedAnotherMotor() throws {
        let workoutID = UUID()
        let blocks = [
            block("Effort 1", kind: .run, sequence: 1),
            block("Effort 2", kind: .run, sequence: 2)
        ]
        let first = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: workoutID, blocks: blocks, index: 0
        ))
        let next = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: workoutID, blocks: blocks, index: 1
        ))
        let transition = try XCTUnwrap(
            ATHLTHLiveWorkoutEngineRouter.transition(from: first, to: next)
        )
        XCTAssertFalse(transition.switchesEngine)
    }

    func testCaptureAwareRouteRejectsSilentOwnerHandoff() throws {
        let id = UUID()
        let blocks = [
            block("Run", kind: .run, sequence: 1),
            block("Strength", kind: .exercise, sequence: 2)
        ]
        let first = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: id, blocks: blocks, index: 0
        ))
        let next = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: id, blocks: blocks, index: 1
        ))
        func session(_ owner: ATHLTHWorkoutRecordingOwner) -> ATHLTHWorkoutSessionState {
            ATHLTHWorkoutSessionState(
                workoutID: id, plannedSessionID: nil,
                recordingOwner: owner, activity: .strength,
                phase: .work, engine: .strength,
                startedAt: Date(timeIntervalSince1970: 1_900_000_000),
                activeElapsedSeconds: 20, stageIndex: nil, stageCount: nil
            )
        }
        XCTAssertNotNil(ATHLTHLiveWorkoutEngineRouter.transition(
            from: first, to: next,
            previousSession: session(.appleWatch), nextSession: session(.appleWatch)
        ))
        XCTAssertNil(ATHLTHLiveWorkoutEngineRouter.transition(
            from: first, to: next,
            previousSession: session(.appleWatch), nextSession: session(.iPhone)
        ))
    }

    @MainActor
    func testRuntimeRoutingRequiresMatchingLiveRecording() throws {
        let phone = IPhoneWorkoutStore()
        let strength = StrengthWorkoutStore()
        strength.startFreestyle(watchSessionID: nil)
        let id = try XCTUnwrap(strength.activeWorkout?.id)
        let blocks = [
            block("Squat", kind: .exercise, sequence: 1),
            block("Run", kind: .run, sequence: 2)
        ]
        let first = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: id, blocks: blocks, index: 0
        ))
        let second = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: id, blocks: blocks, index: 1
        ))
        XCTAssertNotNil(try ATHLTHLiveWorkoutEngineRouter.transition(
            from: first, to: second, phone: phone, strength: strength
        ))
        let unrelated = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: UUID(), blocks: blocks, index: 1
        ))
        XCTAssertNil(try ATHLTHLiveWorkoutEngineRouter.transition(
            from: first, to: unrelated, phone: phone, strength: strength
        ))
        XCTAssertEqual(strength.activeWorkout?.id, id)
    }

    func testDifferentWorkoutCannotBeTreatedAsMotorTransition() throws {
        let blocks = [block("Squat", kind: .exercise, sequence: 1)]
        let first = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: UUID(), blocks: blocks, index: 0
        ))
        let other = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: UUID(), blocks: blocks, index: 0
        ))
        XCTAssertNil(ATHLTHLiveWorkoutEngineRouter.transition(
            from: first, to: other
        ))
        XCTAssertNil(ATHLTHLiveWorkoutEngineRouter.route(
            workoutID: first.workoutID, blocks: blocks, index: 1
        ))
    }

    func testLegacyNoteAndWellnessRouting() {
        var note = block("Notes", kind: .note, sequence: 1)
        XCTAssertEqual(
            ATHLTHLiveWorkoutEngineRouter.engine(for: note), .instructions
        )
        note.wellnessKind = .stretching
        XCTAssertEqual(
            ATHLTHLiveWorkoutEngineRouter.engine(for: note), .mobility
        )
    }
    func testCyclingStepUsesDedicatedDisplayButKeepsWorkoutIdentity() throws {
        let workoutID = UUID()
        var cycling = block("Cycling warm-up", kind: .note,
                            sequence: 1, phase: .warmup)
        cycling.activityTag = "cycling"
        cycling.targetHeartRateZone = 2
        cycling.targetEffortRPE = 4
        let strength = block("Squats", kind: .exercise, sequence: 2)
        let cooldown = block("Cool-down run", kind: .run,
                             sequence: 3, phase: .cooldown)
        let blocks = [cycling, strength, cooldown]
        let routes = try blocks.indices.map {
            try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
                workoutID: workoutID, blocks: blocks, index: $0
            ))
        }
        XCTAssertEqual(routes.map(\.engine),
                       [.cycling, .strength, .endurance])
        XCTAssertTrue(routes.allSatisfy { $0.workoutID == workoutID })
        let transition = try XCTUnwrap(
            ATHLTHLiveWorkoutEngineRouter.transition(
                from: routes[0], to: routes[1]
            )
        )
        XCTAssertTrue(transition.preservesWorkoutIdentity)
        XCTAssertTrue(transition.switchesEngine)
    }


    func testOrderedRecipeTransitionPreservesEveryStageAndSingleIdentity() throws {
        let workoutID = UUID()
        let planned = [
            block("Warm-up", kind: .run, sequence: 1, phase: .warmup),
            block("Instruction", kind: .note, sequence: 2),
            block("Rest", kind: .rest, sequence: 3, phase: .recovery),
            block("Strength", kind: .exercise, sequence: 4)
        ]
        for index in 0..<(planned.count - 1) {
            let transition = try XCTUnwrap(
                ATHLTHLiveWorkoutEngineRouter.advance(
                    workoutID: workoutID, blocks: planned, from: index
                )
            )
            XCTAssertEqual(transition.previous.blockIndex, index)
            XCTAssertEqual(transition.next.blockIndex, index + 1)
            XCTAssertTrue(transition.preservesWorkoutIdentity)
            XCTAssertEqual(transition.next.workoutID, workoutID)
        }
        XCTAssertNil(ATHLTHLiveWorkoutEngineRouter.advance(
            workoutID: workoutID, blocks: planned, from: -1
        ))
        XCTAssertNil(ATHLTHLiveWorkoutEngineRouter.advance(
            workoutID: workoutID, blocks: planned,
            from: planned.count - 1
        ))
    }

    func testDuplicateStageIdentityCannotAdvanceOrInventAnExtraWorkout() {
        let id = UUID()
        let first = block("Work", kind: .exercise, sequence: 1)
        let duplicated = block("Work", kind: .exercise, sequence: 1)
        XCTAssertNil(ATHLTHLiveWorkoutEngineRouter.advance(
            workoutID: id, blocks: [first, duplicated], from: 0
        ))
        let recovered = [
            first, block("Rest", kind: .rest, sequence: 2)
        ]
        XCTAssertNotNil(ATHLTHLiveWorkoutEngineRouter.advance(
            workoutID: id, blocks: recovered, from: 0
        ))
    }


    func testAllSportTagsShareOneRouterWithSpecificPresentation() throws {
        let sportTags: [(String, ATHLTHWorkoutSportMode, ATHLTHLiveWorkoutEngine)] = [
            ("cycling", .cycling, .cycling),
            ("rowing", .rowing, .endurance),
            ("stairClimber", .stairClimber, .endurance),
            ("hiit", .hiit, .instructions),
            ("circuit", .circuit, .instructions),
            ("functional", .functional, .instructions),
            ("yoga", .yoga, .mobility),
            ("mobility", .mobility, .mobility),
            ("sports", .sports, .instructions),
            ("other", .other, .instructions)
        ]
        let workoutID = UUID()
        for (tag, expectedMode, expectedEngine) in sportTags {
            var block = self.block(tag, kind: .note, sequence: 1)
            block.activityTag = tag
            let mode = ATHLTHWorkoutSportMode.forBlock(block)
            XCTAssertEqual(mode, expectedMode, tag)
            XCTAssertEqual(ATHLTHLiveWorkoutEngineRouter.engine(for: block),
                           expectedEngine, tag)
            XCTAssertFalse(mode.title.isEmpty, tag)
            XCTAssertFalse(mode.systemImage.isEmpty, tag)
            XCTAssertTrue(mode.showsPlannedTargets, tag)
            let route = try XCTUnwrap(ATHLTHLiveWorkoutEngineRouter.route(
                workoutID: workoutID, blocks: [block], index: 0
            ))
            XCTAssertEqual(route.workoutID, workoutID, tag)
        }

        let text = block("Instruction", kind: .note, sequence: 1)
        XCTAssertEqual(ATHLTHWorkoutSportMode.forBlock(text), .instructions)
        XCTAssertFalse(ATHLTHWorkoutSportMode.forBlock(text).showsPlannedTargets)
        XCTAssertEqual(ATHLTHWorkoutSportMode(category: "stair_climbing"),
                       .stairClimber)
    }


    func testPlannedTargetsFollowSportNotGenericEnduranceGroup() {
        var run = block("Run", kind: .run, sequence: 1)
        run.targetPaceSecondsPerKilometer = 300
        run.treadmillInclinePercent = 4
        run.targetHeartRateZone = 3
        let runningKinds = Set(
            ATHLTHUniversalPlannedTargetPolicy.targets(for: run).map(\.kind)
        )
        XCTAssertTrue(runningKinds.contains(.pace))
        XCTAssertTrue(runningKinds.contains(.incline))
        XCTAssertTrue(runningKinds.contains(.heartRateZone))

        var row = block("Row", kind: .note, sequence: 2)
        row.activityTag = "rowing"
        row.targetPaceSecondsPerKilometer = 300
        row.treadmillInclinePercent = 8
        row.targetHeartRateZone = 2
        row.targetEffortRPE = 6
        let rowKinds = Set(
            ATHLTHUniversalPlannedTargetPolicy.targets(for: row).map(\.kind)
        )
        XCTAssertTrue(rowKinds.contains(.heartRateZone))
        XCTAssertTrue(rowKinds.contains(.effort))
        XCTAssertFalse(rowKinds.contains(.pace))
        XCTAssertFalse(rowKinds.contains(.incline))
    }

    func testPlannedStrengthAndCircuitTargetsNeverPretendToBeSensorResults() {
        var strength = block("Squat", kind: .exercise, sequence: 1)
        strength.repetitions = 8
        strength.targetWeightKilograms = 65
        let strengthTargets = ATHLTHUniversalPlannedTargetPolicy.targets(
            for: strength
        )
        XCTAssertTrue(strengthTargets.contains(where: { $0.kind == .repetitions }))
        XCTAssertTrue(strengthTargets.contains(where: { $0.kind == .weight }))
        XCTAssertFalse(strengthTargets.contains(where: { $0.kind == .pace }))

        var hiit = block("HIIT", kind: .note, sequence: 2)
        hiit.activityTag = "hiit"
        hiit.targetEffortRPE = 8
        let hiitKinds = Set(
            ATHLTHUniversalPlannedTargetPolicy.targets(for: hiit).map(\.kind)
        )
        XCTAssertTrue(hiitKinds.contains(.time))
        XCTAssertTrue(hiitKinds.contains(.effort))
        XCTAssertFalse(hiitKinds.contains(.repetitions))

        let instructions = block("Technique note", kind: .note, sequence: 3)
        XCTAssertTrue(ATHLTHUniversalPlannedTargetPolicy.targets(
            for: instructions
        ).isEmpty)
    }


    func testMeditationHasOwnSportControlsNotGenericMobility() {
        var meditation = block("Meditation", kind: .note, sequence: 1)
        meditation.wellnessKind = .meditation
        let sport = ATHLTHWorkoutSportMode.forBlock(meditation)
        XCTAssertEqual(sport, .meditation)
        XCTAssertEqual(sport.engine, .mobility)
        XCTAssertFalse(sport.title.isEmpty)
        XCTAssertNotEqual(sport.title, ATHLTHWorkoutSportMode.mobility.title)
        XCTAssertTrue(sport.showsPlannedTargets)
        XCTAssertEqual(ATHLTHWorkoutSportMode(category: "meditation"), .meditation)
    }


    func testRouterAndWatchUseSameStageBoundaryForHybridRecipe() throws {
        let id = UUID()
        let planned = [
            block("Warm-up", kind: .run, sequence: 1, phase: .warmup),
            block("Rest", kind: .rest, sequence: 2, phase: .recovery),
            block("Strength", kind: .exercise, sequence: 3),
            block("Cool-down", kind: .run, sequence: 4, phase: .cooldown)
        ]
        for index in planned.indices {
            let decision = try XCTUnwrap(ATHLTHWorkoutStagePolicy.afterStage(
                at: index, totalStages: planned.count
            ))
            let route = ATHLTHLiveWorkoutEngineRouter.advance(
                workoutID: id, blocks: planned, from: index
            )
            switch decision {
            case .advance(let nextIndex):
                XCTAssertEqual(route?.next.blockIndex, nextIndex)
                XCTAssertEqual(route?.next.workoutID, id)
            case .prescriptionComplete:
                XCTAssertNil(route, "Finishing the plan must not create a new recording")
            }
        }
    }
}
