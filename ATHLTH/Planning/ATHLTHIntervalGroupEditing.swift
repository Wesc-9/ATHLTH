import Foundation

/// Makes a compact interval group individually editable using the same steps
/// as live execution. No persisted schema or workout engine is changed.
enum ATHLTHIntervalGroupEditing {
    static func canIndividualize(in blocks: [WorkoutTemplateBlock], groupID: UUID) -> Bool {
        editableRange(in: blocks, groupID: groupID) != nil
    }

    static func individualSteps(
        in blocks: [WorkoutTemplateBlock], groupID: UUID,
        keepingEditableGroup: Bool = false
    ) -> [WorkoutTemplateBlock]? {
        guard let range = editableRange(in: blocks, groupID: groupID) else { return nil }
        var expanded = Array(blocks[range]).expandedForExecution()
        if keepingEditableGroup {
            // A single explicitly stored round groups the UI only. Never
            // recreate the old repeating two-block execution semantics.
            for index in expanded.indices {
                expanded[index].groupID = groupID
                expanded[index].groupKind = .intervals
                expanded[index].groupRounds = 1
            }
        } else {
            // Individual editing explicitly detaches the expanded recipe
            // from both source grouping and live execution grouping.
            for index in expanded.indices {
                expanded[index].groupID = nil
                expanded[index].groupKind = nil
                expanded[index].groupRounds = nil
                expanded[index].executionGroupKind = nil
                expanded[index].executionGroupID = nil
                expanded[index].executionRound = nil
                expanded[index].executionTotalRounds = nil
                expanded[index].executionGroupClockSeconds = nil
                expanded[index].executionStationCount = nil
            }
        }
        var result = blocks
        result.replaceSubrange(range, with: expanded)
        return result.enumerated().map { index, block in
            ATHLTHWorkoutPhasePlacement.renumbered(block, sequence: index + 1)
        }
    }

    private static func editableRange(
        in blocks: [WorkoutTemplateBlock], groupID: UUID
    ) -> ClosedRange<Int>? {
        let indices = blocks.indices.filter { blocks[$0].groupID == groupID }
        guard let first = indices.first, let last = indices.last,
              indices.count == last - first + 1,
              blocks[first].groupKind == .intervals else { return nil }
        let members = Array(blocks[first...last])
        let rounds = blocks[first].groupRounds ?? 1
        guard (1...ATHLTHIntervalRecipeEditing.maximumRounds).contains(rounds) else { return nil }
        // Reject an over-limit draft rather than silently truncate its recipe.
        let expected = members.count * rounds -
            (rounds > 1 && members.last?.isRestOrActiveRecovery == true ? 1 : 0)
        guard expected <= 1_000, blocks.count - members.count + expected <= ATHLTHIntervalRecipeEditing.maximumEditableBlocks else {
            return nil
        }
        return first...last
    }
}
