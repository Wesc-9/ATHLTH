import SwiftUI
import XCTest
@testable import ATHLTH

final class ATHLTHStudioAdaptiveWorkspaceTests: XCTestCase {
    func testSplitLeavesEnoughRoomForWorkoutEditor() {
        let width = ATHLTHStudioWorkspaceLayout.planWidth(
            totalWidth: 950,
            fraction: 0.8
        )
        XCTAssertEqual(width, 406, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(950 - width - 14, 530)
    }

    func testPlanColumnDoesNotShrinkBelowUsableWidth() {
        let width = ATHLTHStudioWorkspaceLayout.planWidth(
            totalWidth: 1180,
            fraction: 0.1
        )
        XCTAssertEqual(width, 275, accuracy: 0.01)
    }

    func testDragPersistsAndClampsPreferredFraction() {
        let larger = ATHLTHStudioWorkspaceLayout.persistedFraction(
            totalWidth: 1200,
            currentFraction: 0.32,
            dragDelta: 180
        )
        XCTAssertEqual(larger, 0.47, accuracy: 0.001)

        XCTAssertEqual(
            ATHLTHStudioWorkspaceLayout.persistedFraction(
                totalWidth: 1200,
                currentFraction: 0.50,
                dragDelta: 400
            ),
            0.53,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ATHLTHStudioWorkspaceLayout.persistedFraction(
                totalWidth: 1200,
                currentFraction: 0.32,
                dragDelta: -300
            ),
            0.26,
            accuracy: 0.001
        )
    }
    @MainActor
    func testWorkoutWorkbenchOpensThirdPanelForSelectedExerciseInOverview() {
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: true, planned: true, advanced: false, width: 1194, accessibility: false, inspectorRequested: true), 3)
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: true, planned: true, advanced: false, width: 900, accessibility: false, inspectorRequested: true), 2)
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: false, planned: true, advanced: false, width: 1194, accessibility: false, inspectorRequested: true), 1)
    }

    @MainActor
    func testWorkoutWorkbenchUsesTwoPanelsUntilAnExerciseIsSelectedInOverview() {
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: true, planned: true, advanced: true, width: 1194, accessibility: false), 3)
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: true, planned: true, advanced: false, width: 1194, accessibility: false), 2)
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: true, planned: true, advanced: true, width: 750, accessibility: false), 1)
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: false, planned: true, advanced: true, width: 1194, accessibility: false), 1)
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: true, planned: true, advanced: true, width: 1194, accessibility: true), 1)
        XCTAssertEqual(ATHLTHWorkoutStudioLayoutPolicy.panelCount(isIPad: true, planned: false, advanced: true, width: 1194, accessibility: false), 1)
    }

    @MainActor
    func testWorkoutWorkbenchResizePreservesCentralColumnAtSmallestWideWidth() {
        for total in [CGFloat(976), 1170, 1342] {
            let widths = ATHLTHWorkoutStudioLayoutPolicy.widths(
                total: total, summaryFraction: 0.39, inspectorFraction: 0.39, advanced: true
            )
            XCTAssertGreaterThanOrEqual(widths.summary, 255)
            XCTAssertGreaterThanOrEqual(widths.inspector, 290)
            XCTAssertGreaterThanOrEqual(total - 52 - widths.summary - widths.inspector, 310)
        }
    }

    @MainActor
    func testSimpleWorkbenchDoesNotAllocateInspectorSpace() {
        let widths = ATHLTHWorkoutStudioLayoutPolicy.widths(
            total: 696, summaryFraction: 0.39, inspectorFraction: 0.39, advanced: false
        )
        XCTAssertEqual(widths.inspector, 0)
        XCTAssertGreaterThanOrEqual(696 - 26 - widths.summary, 320)
    }

    func testWorkbenchUndoRedoKeepsRecipeAndPhasesTogether() {
        var history = ATHLTHWorkoutWorkbenchHistory()
        let original = ATHLTHWorkoutWorkbenchHistory.Recipe(blocks: [], phases: [], routeID: nil)
        let edited = ATHLTHWorkoutWorkbenchHistory.Recipe(blocks: [], phases: [.main], routeID: nil)
        history.reset(to: original)
        XCTAssertFalse(history.canUndo)
        history.record(edited)
        XCTAssertTrue(history.canUndo)
        XCTAssertEqual(history.undo(), original)
        history.record(original)
        XCTAssertTrue(history.canRedo)
        XCTAssertEqual(history.redo(), edited)
        XCTAssertFalse(history.canRedo)
    }

    func testUndoRedoRestoresEditorIdentityAndOwnedBlocks() throws {
        var history = ATHLTHWorkoutWorkbenchHistory()
        let originalBlock = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "Run", exerciseSlug: nil,
            distanceMeters: nil, repetitions: nil, durationSeconds: 300,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        var replacement = originalBlock
        replacement.editorDragID = UUID()
        XCTAssertEqual(originalBlock, replacement)
        let original = ATHLTHWorkoutWorkbenchHistory.Recipe(
            blocks: [originalBlock], phases: [.main], routeID: nil,
            ownedBlockIDs: [originalBlock.editorDragID], runMode: .structured)
        let edited = ATHLTHWorkoutWorkbenchHistory.Recipe(
            blocks: [replacement], phases: [.main], routeID: nil,
            ownedBlockIDs: [], runMode: .structured)
        history.reset(to: original)
        history.record(edited)
        XCTAssertTrue(history.canUndo)
        let restored = try XCTUnwrap(history.undo())
        XCTAssertEqual(restored.blocks.first?.editorDragID, originalBlock.editorDragID)
        XCTAssertEqual(restored.ownedBlockIDs, [originalBlock.editorDragID])
        history.record(restored)
        XCTAssertTrue(history.canRedo)
        XCTAssertEqual(history.redo(), edited)
    }

    func testUndoRedoRestoresFreeVersusStructuredMode() throws {
        var history = ATHLTHWorkoutWorkbenchHistory()
        let original = ATHLTHWorkoutWorkbenchHistory.Recipe(
            blocks: [], phases: [], routeID: nil, runMode: .free)
        let edited = ATHLTHWorkoutWorkbenchHistory.Recipe(
            blocks: [], phases: [], routeID: nil, runMode: .structured)
        history.reset(to: original)
        history.record(edited)
        XCTAssertEqual(history.undo()?.runMode, .free)
        XCTAssertTrue(history.matchesCurrent(original))
        history.record(original)
        XCTAssertEqual(history.redo()?.runMode, .structured)
    }

    func testSharedEditorHistoryRetainsAtMostThirtyEdits() {
        var history = ATHLTHWorkoutWorkbenchHistory()
        history.reset(to: .init(blocks: [], phases: [], routeID: nil))
        for i in 1...40 {
            history.record(.init(blocks: [], phases: i.isMultiple(of: 2) ? [.warmup] : [.main], routeID: nil))
        }
        var steps = 0
        while history.undo() != nil { steps += 1 }
        XCTAssertEqual(steps, 30)
    }

    func testWorkbenchNewEditInvalidatesRedoAndRouteChangesResetHistory() {
        var history = ATHLTHWorkoutWorkbenchHistory()
        let original = ATHLTHWorkoutWorkbenchHistory.Recipe(blocks: [], phases: [], routeID: nil)
        history.reset(to: original)
        history.record(.init(blocks: [], phases: [.main], routeID: nil))
        _ = history.undo()
        history.record(.init(blocks: [], phases: [.warmup], routeID: nil))
        XCTAssertFalse(history.canRedo)
        history.record(.init(blocks: [], phases: [.main], routeID: UUID()))
        XCTAssertFalse(history.canUndo)
        XCTAssertFalse(history.canRedo)
    }


    @MainActor
    func testDetailRailUsesActualAvailableWidthAndAccessibilityFallback() {
        XCTAssertFalse(ATHLTHStudioWorkspaceLayout.usesDetailRail(width: 500, accessibility: false))
        XCTAssertFalse(ATHLTHStudioWorkspaceLayout.usesDetailRail(width: 759, accessibility: false))
        XCTAssertTrue(ATHLTHStudioWorkspaceLayout.usesDetailRail(width: 760, accessibility: false))
        XCTAssertTrue(ATHLTHStudioWorkspaceLayout.usesDetailRail(width: 1194, accessibility: false))
        XCTAssertFalse(ATHLTHStudioWorkspaceLayout.usesDetailRail(width: 1194, accessibility: true))
        XCTAssertFalse(ATHLTHStudioWorkspaceLayout.usesDetailRail(width: .infinity, accessibility: false))
        XCTAssertFalse(ATHLTHStudioWorkspaceLayout.usesDetailRail(width: .nan, accessibility: false))
    }


    @MainActor
    func testPlannedStudioDispatcherPreservesDropReturnAndPayload() {
        let id = UUID(), target = UUID()
        var delivered = 0
        let actions = ATHLTHPlannedStudioActions(
            canDropLibraryExercise: true, canMoveNativeBlock: true, canInspectInterval: true
        ) { action in
            delivered += 1
            switch action {
            case let .dropLibraryExercise(actualID, phase, actualTarget):
                XCTAssertEqual(actualID, id)
                XCTAssertEqual(phase, .main)
                XCTAssertEqual(actualTarget, target)
                return true
            case let .nativeMove(actualID, phase, actualTarget):
                XCTAssertEqual(actualID, id)
                XCTAssertEqual(phase, .warmup)
                XCTAssertNil(actualTarget)
                return false
            default:
                XCTFail("Unexpected action")
                return false
            }
        }
        XCTAssertTrue(actions.perform(.dropLibraryExercise(id, .main, target)))
        XCTAssertFalse(actions.perform(.nativeMove(id, .warmup, nil)))
        XCTAssertEqual(delivered, 2)
    }

    @MainActor
    func testPlannedStudioDispatcherBlocksUnavailablePresentationActions() {
        var delivered = 0
        let actions = ATHLTHPlannedStudioActions(
            canDropLibraryExercise: false, canMoveNativeBlock: false, canInspectInterval: false
        ) { action in
            delivered += 1
            if case .addIntervals(.main) = action { return true }
            XCTFail("Unavailable action reached the editor")
            return false
        }
        XCTAssertFalse(actions.perform(.dropLibraryExercise(UUID(), .main, nil)))
        XCTAssertFalse(actions.perform(.nativeMove(UUID(), .main, nil)))
        XCTAssertFalse(actions.perform(.inspectInterval(UUID(), true)))
        XCTAssertTrue(actions.perform(.addIntervals(.main)))
        XCTAssertEqual(delivered, 1)
    }

}
