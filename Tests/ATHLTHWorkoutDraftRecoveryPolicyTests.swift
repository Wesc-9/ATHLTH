import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutDraftRecoveryPolicyTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testPlanDraftSurvivesRecreatedRunningBlockIdentifiers() {
        XCTAssertTrue(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "30/30|first-generated-blocks",
            currentSignature: "30/30|new-generated-blocks",
            context: "plan-abc-day-def-workout-new",
            storedSourceTitle: "30/30 – 20 drag",
            currentSourceTitle: "30/30 – 20 drag",
            storedSourceID: nil,
            currentSourceID: nil,
            savedAt: now.addingTimeInterval(-60),
            now: now
        ))
    }

    func testRecentCatalogCopyRecoversWhenSourceRecipeRegenerated() {
        let source = UUID()
        XCTAssertTrue(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "original-timeline-id",
            currentSignature: "regenerated-timeline-id",
            context: "catalog-copy-running-30-30",
            storedSourceTitle: "30/30 – 20 drag",
            currentSourceTitle: "30/30 – 20 drag",
            storedSourceID: source,
            currentSourceID: source,
            savedAt: now.addingTimeInterval(-3_600),
            now: now
        ))
    }

    func testOldSharedScratchDraftWillNotReplaceAnotherWorkout() {
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "workout-one",
            currentSignature: "workout-two",
            context: "shared-template",
            storedSourceTitle: "Strength Session",
            currentSourceTitle: "30/30 – 20 drag",
            storedSourceID: nil,
            currentSourceID: nil,
            savedAt: now.addingTimeInterval(-30),
            now: now
        ))
    }

    func testUnrelatedSourceIdentityCannotRecover() {
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "first",
            currentSignature: "second",
            context: "catalog-copy-running-workout",
            storedSourceTitle: "First workout",
            currentSourceTitle: "Second workout",
            storedSourceID: UUID(),
            currentSourceID: UUID(),
            savedAt: now.addingTimeInterval(-60),
            now: now
        ))
    }

    func testDiscardStaleContextMismatchRatherThanReplaceNewWorkout() {
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "old",
            currentSignature: "new",
            context: "plan-abc-day-def-workout-new",
            storedSourceTitle: "Old workout",
            currentSourceTitle: "New workout",
            storedSourceID: nil,
            currentSourceID: nil,
            savedAt: now.addingTimeInterval(-35 * 24 * 3_600),
            now: now
        ))
    }

    func testMatchingSignatureCannotRestoreDifferentSource() {
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "same", currentSignature: "same",
            context: "catalog-copy-running", storedSourceTitle: "Running",
            currentSourceTitle: "Running", storedSourceID: UUID(),
            currentSourceID: UUID(), savedAt: now, now: now))
    }

    func testMatchingSignatureKeepsOlderStoredDraft() {
        XCTAssertTrue(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "stable-saved-workout",
            currentSignature: "stable-saved-workout",
            context: "shared-template",
            storedSourceTitle: nil,
            currentSourceTitle: "Any workout",
            storedSourceID: nil,
            currentSourceID: nil,
            savedAt: now.addingTimeInterval(-50 * 24 * 3_600),
            now: now
        ))
    }

    func testNewScratchWorkoutStartsWithoutImplicitRunningOrMainSet() {
        // Applies even if an older launcher passed a default one-kilometre
        // running block. The new activity picker is metadata only.
        for activity in ATHLTHPlannedWorkoutType.allCases {
            XCTAssertTrue(ATHLTHWorkoutDraftRecoveryPolicy.beginsNewStandaloneScratch(
                initialTitle: "",
                selectedActivity: activity,
                createsStandalone: true,
                sourceTemplateID: nil,
                initialRouteID: nil,
                focusedBlockIndex: nil,
                focusedExecutionStepIndex: nil,
                opensFocusedEditor: false
            ), "\(activity.rawValue) should start with an empty timeline")
        }
    }

    func testEditingAnExistingWorkoutMustNotClearItsBlocks() {
        let savedID = UUID()
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.beginsNewStandaloneScratch(
            initialTitle: "",
            selectedActivity: .running,
            createsStandalone: true,
            sourceTemplateID: savedID,
            initialRouteID: nil,
            focusedBlockIndex: nil,
            focusedExecutionStepIndex: nil,
            opensFocusedEditor: false
        ))
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.beginsNewStandaloneScratch(
            initialTitle: "Intervals",
            selectedActivity: .running,
            createsStandalone: true,
            sourceTemplateID: nil,
            initialRouteID: nil,
            focusedBlockIndex: nil,
            focusedExecutionStepIndex: nil,
            opensFocusedEditor: false
        ))
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.beginsNewStandaloneScratch(
            initialTitle: "",
            selectedActivity: .running,
            createsStandalone: false,
            sourceTemplateID: nil,
            initialRouteID: nil,
            focusedBlockIndex: nil,
            focusedExecutionStepIndex: nil,
            opensFocusedEditor: false
        ))
    }

    func testPlanRevisionRefreshDoesNotDiscardUnsavedSteps() {
        XCTAssertTrue(ATHLTHWorkoutDraftRecoveryPolicy.canRestorePlanDraft(
            storedVersion: 17,
            currentVersion: 18,
            hasActualWorkout: true
        ))
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.canRestorePlanDraft(
            storedVersion: 17,
            currentVersion: 18,
            hasActualWorkout: false
        ))
    }

    @MainActor
    func testLegacyIntervalRecipeRoundTripsAsDraftWithoutLosingPauses() throws {
        let source = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["30/30 – 20 drag", "30/30 – 20 reps"].contains($0.title)
            }
        )
        let original = source.plannedSession()
        let draft = PlannedSession(
            id: UUID(),
            title: original.title,
            kind: original.kind,
            scheduledStart: nil,
            durationMinutes: original.durationMinutes,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [],
            notes: original.notes
        )
        var selected = draft
        selected.runningWorkout = original.runningWorkout
        selected.runningWorkouts = original.runningWorkouts

        let encoded = try JSONEncoder().encode(selected)
        let recovered = try JSONDecoder().decode(PlannedSession.self, from: encoded)
        let steps = ATHLTHUnifiedWorkout.editorBlocks(from: recovered)
        XCTAssertEqual(steps.count, 41)
        XCTAssertEqual(steps.first?.resolvedPhase, .warmup)
        XCTAssertEqual(steps.last?.resolvedPhase, .cooldown)
        // The catalogue defaults to active walking, not passive rest.
        // Check the actual recovery semantics, duration and ordering, not
        // the localized display title.
        let recoveries = steps.filter { $0.resolvedPhase == .recovery }
        XCTAssertEqual(recoveries.count, 19)
        XCTAssertTrue(recoveries.allSatisfy {
            $0.isActiveRecovery && $0.cardioActivity == .walking &&
            $0.durationSeconds == 30
        })
        let main = Array(steps.dropFirst().dropLast())
        for (index, step) in main.enumerated() {
            XCTAssertEqual(step.resolvedPhase, index.isMultiple(of: 2) ? .main : .recovery)
            XCTAssertEqual(step.durationSeconds, 30)
        }
    }

    func testPreMigrationNamedWorkoutDraftRecoversAfterNewBlockIDs() {
        XCTAssertTrue(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "30/30 – 20 drag|old-generated-ids|duration",
            currentSignature: "30/30 – 20 drag|fresh-generated-ids|duration",
            context: "shared-template",
            storedSourceTitle: nil,
            currentSourceTitle: "30/30 – 20 drag",
            storedSourceID: nil,
            currentSourceID: nil,
            savedAt: now.addingTimeInterval(-600),
            now: now
        ))
    }


    func testNewPlanStudioRestoresUnsavedActivePauseAndWalkAfterRelaunch() {
        let programID = UUID()
        let context = "new-program-\(programID.uuidString)-week-0-day-2-workout-0"
        XCTAssertTrue(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "Aktiv pause|old-main-phase-ids",
            currentSignature: "Din økt|recreated-source-blocks",
            context: context,
            storedSourceTitle: "Aktiv pause",
            currentSourceTitle: "Din økt",
            storedSourceID: nil,
            currentSourceID: nil,
            savedAt: now.addingTimeInterval(-60),
            now: now
        ))
    }

    func testLegacyUnscopedPlanDraftDoesNotOverwriteDifferentWorkout() {
        XCTAssertFalse(ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: "Active pause|old",
            currentSignature: "Strength|new",
            context: "new-program-week-0-day-2-workout-0",
            storedSourceTitle: "Active pause",
            currentSourceTitle: "Strength",
            storedSourceID: nil,
            currentSourceID: nil,
            savedAt: now.addingTimeInterval(-60),
            now: now
        ))
    }
}
