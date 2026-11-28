import Foundation

/// Linear-time presentation plan for a single workout phase. Keeping group
/// deduplication outside SwiftUI's ForEach avoids repeatedly walking earlier
/// rows (and recomputing interval group summaries) on every scroll update.
/// This is UI-only: exercise identities, order, and the executable recipe
/// never change.
enum ATHLTHStudioPhaseRenderRows {
    enum Kind: Equatable {
        case strengthGroup(UUID)
        case intervalGroup(UUID)
        case strengthSets
        case step
    }

    struct Item: Identifiable {
        let block: WorkoutTemplateBlock
        let position: Int
        let kind: Kind

        var id: UUID { block.editorDragID }
    }

    // Recipe equality deliberately excludes editorDragID. The presentation
    // cache must include it so restored or replaced equal recipes never
    // leave rows with stale edit/delete/reorder identities.
    struct ProjectionKey: Equatable {
        let blocks: [WorkoutTemplateBlock]
        let dragIDs: [UUID]
        let visiblePhases: Set<WorkoutPhaseKind>
        let phase: WorkoutPhaseKind
        let expanded: Bool
        let walking: Bool

        init(blocks: [WorkoutTemplateBlock], visiblePhases: Set<WorkoutPhaseKind>,
             phase: WorkoutPhaseKind, expanded: Bool, walking: Bool) {
            self.blocks = blocks
            self.dragIDs = blocks.map(\.editorDragID)
            self.visiblePhases = visiblePhases
            self.phase = phase
            self.expanded = expanded
            self.walking = walking
        }
    }

    /// One source-order index per rendered phase, shared by group headers,
    /// interval validity checks and member rows. Positions are phase-local.
    struct GroupIndex {
        struct Member {
            let offset: Int
            let element: WorkoutTemplateBlock
        }

        let members: [UUID: [Member]]

        init(_ blocks: [WorkoutTemplateBlock]) {
            var groups: [UUID: [Member]] = [:]
            for (offset, block) in blocks.enumerated() {
                if let id = block.groupID {
                    groups[id, default: []].append(Member(offset: offset, element: block))
                }
            }
            members = groups
        }

        func intervalSummary(_ id: UUID) -> ATHLTHIntervalRecipeEditing.Summary? {
            guard let group = members[id],
                  let first = group.first, let last = group.last,
                  group.count == last.offset - first.offset + 1 else { return nil }
            return ATHLTHIntervalRecipeEditing.summary(for: id, in: group.map(\.element))
        }
    }

    struct Projection {
        let rows: [WorkoutTemplateBlock]
        let durationSeconds: TimeInterval?
        let displayRows: [Item]
        let groups: GroupIndex
    }

    static func projection(for key: ProjectionKey) -> Projection {
        let classified = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(
            for: key.blocks, visiblePhases: key.visiblePhases
        )
        let rows = zip(key.blocks, classified).compactMap { pair in
            pair.1 == key.phase ? pair.0 : nil
        }
        let groups = GroupIndex(key.expanded ? rows : [])
        return Projection(
            rows: rows,
            durationSeconds: ATHLTHWorkoutDurationEstimator.previewSeconds(
                for: rows, defaultActivity: key.walking ? .walking : .running
            ),
            displayRows: key.expanded ? make(from: rows, groups: groups) : [],
            groups: groups
        )
    }

    static func make(from blocks: [WorkoutTemplateBlock]) -> [Item] {
        make(from: blocks, groups: GroupIndex(blocks))
    }

    private static func make(from blocks: [WorkoutTemplateBlock], groups: GroupIndex) -> [Item] {
        var result: [Item] = []
        result.reserveCapacity(blocks.count)

        var seenStrengthGroups = Set<UUID>()
        var seenIntervalGroups = Set<UUID>()
        var intervalValidity: [UUID: Bool] = [:]

        for (position, block) in blocks.enumerated() {
            if let groupID = block.groupID,
               block.groupKind?.isStrengthGroup == true {
                if seenStrengthGroups.insert(groupID).inserted {
                    result.append(Item(
                        block: block,
                        position: position,
                        kind: .strengthGroup(groupID)
                    ))
                }
                continue
            }

            if let groupID = block.groupID {
                let valid: Bool
                if let cached = intervalValidity[groupID] {
                    valid = cached
                } else {
                    valid = groups.intervalSummary(groupID) != nil
                    intervalValidity[groupID] = valid
                }
                if valid {
                    if seenIntervalGroups.insert(groupID).inserted {
                        result.append(Item(
                            block: block,
                            position: position,
                            kind: .intervalGroup(groupID)
                        ))
                    }
                    continue
                }
            }

            let kind: Kind = block.kind == .exercise &&
                block.groupID == nil &&
                (block.setCount ?? 1) > 1 ? .strengthSets : .step
            result.append(Item(
                block: block,
                position: position,
                kind: kind
            ))
        }
        return result
    }
}
