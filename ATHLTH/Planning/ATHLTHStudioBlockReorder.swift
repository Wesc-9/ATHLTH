import Foundation

/// Reorder one workout step or its entire interval/superset group.
/// The stored timeline, not just its visual position, is updated.
enum ATHLTHStudioBlockReorder {
    static func moving(
        _ id: UUID,
        to phase: WorkoutPhaseKind,
        over targetID: UUID?,
        in source: [WorkoutTemplateBlock],
        insertBeforeTarget: Bool = false
    ) -> [WorkoutTemplateBlock] {
        guard let original = source.firstIndex(where: { $0.editorDragID == id }) else {
            return source
        }

        let groupID = source[original].groupID
        let movingIndices = source.indices.filter { index in
            if let groupID { return source[index].groupID == groupID }
            return index == original
        }
        let movingIDs = Set(movingIndices.map { source[$0].editorDragID })
        if let targetID, movingIDs.contains(targetID) { return source }

        let members = movingIndices.map { index -> WorkoutTemplateBlock in
            var item = source[index]
            item.phase = phase
            return item
        }
        var remaining = source.filter { !movingIDs.contains($0.editorDragID) }

        let destination: Int
        if let targetID,
           let oldTargetIndex = source.firstIndex(where: { $0.editorDragID == targetID }),
           let targetIndex = remaining.firstIndex(where: { $0.editorDragID == targetID }) {
            let target = remaining[targetIndex]
            // Do not split an existing group while dropping on any member.
            let groupIndices = remaining.indices.filter { index in
                guard let group = target.groupID else { return index == targetIndex }
                return remaining[index].groupID == group
            }
            let movingDown = !insertBeforeTarget && movingIndices[0] < oldTargetIndex
            destination = movingDown
                ? (groupIndices.last ?? targetIndex) + 1
                : (groupIndices.first ?? targetIndex)
        } else {
            destination = ATHLTHWorkoutPhasePlacement.insertionIndex(
                for: phase, in: remaining
            )
        }
        remaining.insert(contentsOf: members, at: destination)
        return remaining.enumerated().map { index, block in
            ATHLTHWorkoutPhasePlacement.renumbered(block, sequence: index + 1)
        }
    }
}


/// Native drag tokens carry only opaque library/recipe identifiers, never
/// health data or exercise prescriptions. A move is valid only in the editor
/// which issued its transient token; other windows may only copy library items.
enum ATHLTHStudioDragPayload: Equatable {
    case exercise(UUID)
    case block(editor: UUID, id: UUID)

    var encoded: String {
        switch self {
        case .exercise(let id):
            return "athlth-exercise:" + id.uuidString
        case .block(let editor, let id):
            return "athlth-block:" + editor.uuidString + ":" + id.uuidString
        }
    }

    static func decode(_ values: [String]) -> Self? {
        guard values.count == 1, let value = values.first, value.utf8.count <= 100 else { return nil }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2, parts[0] == "athlth-exercise",
           let id = UUID(uuidString: String(parts[1])) {
            return .exercise(id)
        }
        if parts.count == 3, parts[0] == "athlth-block",
           let editor = UUID(uuidString: String(parts[1])),
           let id = UUID(uuidString: String(parts[2])) {
            return .block(editor: editor, id: id)
        }
        return nil
    }

    func localBlockID(in editor: UUID) -> UUID? {
        guard case .block(let source, let id) = self, source == editor else { return nil }
        return id
    }
}
