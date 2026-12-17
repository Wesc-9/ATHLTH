import Foundation

/// Positions new independent blocks in the requested training phase without
/// splitting an existing interval or superset group. Saved order remains the
/// execution order; this policy only governs initial insertion.
enum ATHLTHWorkoutPhasePlacement {
    static func insertionIndex(
        for phase: WorkoutPhaseKind,
        in blocks: [WorkoutTemplateBlock]
    ) -> Int {
        let candidate: Int
        switch phase {
        case .warmup:
            candidate = blocks.indices.first {
                ATHLTHWorkoutPhaseDeletionPolicy.presentedPhase(
                    at: $0, in: blocks, visiblePhases: [.warmup, .main, .cooldown, .recovery]
                ) != .warmup
            } ?? blocks.count
        case .main, .recovery:
            let boundary = blocks.firstIndex { $0.resolvedPhase == .cooldown }
                ?? blocks.count
            // Append to the actual selected category, before any separate
            // category that follows it. Preserve legacy group recoveries.
            let lastInPhase = blocks.indices.prefix(boundary).last {
                ATHLTHWorkoutPhaseDeletionPolicy.presentedPhase(
                    at: $0, in: blocks, visiblePhases: [.warmup, .main, .cooldown, .recovery]
                ) == phase
            }
            candidate = lastInPhase.map { $0 + 1 } ?? boundary
        case .cooldown:
            candidate = blocks.count
        }

        guard candidate > 0, candidate < blocks.count,
              let previousGroup = blocks[candidate - 1].groupID,
              previousGroup == blocks[candidate].groupID
        else { return candidate }

        // A phase boundary inside an interval group would corrupt
        // interval rounds. Insert before that entire group instead.
        var position = candidate
        while position > 0, blocks[position - 1].groupID == previousGroup {
            position -= 1
        }
        return position
    }
    /// Rebuild only the immutable sequence field without discarding any
    /// exercise, intensity, cycling or interval-group metadata.
    static func renumbered(
        _ block: WorkoutTemplateBlock,
        sequence: Int
    ) -> WorkoutTemplateBlock {
        var next = block
        next.sequence = sequence
        next.assessmentMethod = ATHLTHAssessmentMethod.normalized(block.assessmentMethod, for: next)
        if next.assessmentMethod == nil { next.assessmentScope = nil }
        return next
    }

    /// Insert a complete ordered recipe in one operation. Never insert each
    /// effort/recovery individually using its own phase boundary.
    static func insertingRecipe(
        _ source: [WorkoutTemplateBlock], into blocks: [WorkoutTemplateBlock],
        destination: WorkoutPhaseKind?
    ) -> [WorkoutTemplateBlock] {
        guard !source.isEmpty else { return blocks }
        var groupIDs: [UUID: UUID] = [:]
        func fresh(_ id: UUID) -> UUID {
            if let value = groupIDs[id] { return value }
            let value = UUID()
            groupIDs[id] = value
            return value
        }
        let copies = source.map { original -> WorkoutTemplateBlock in
            var copy = original
            copy.editorDragID = UUID()
            if let destination {
                // Recoveries retain their execution phase; the visible
                // section is determined from their interval group.
                if original.groupKind == .intervals && original.isRestOrActiveRecovery {
                    copy.phase = .recovery
                } else {
                    copy.phase = destination
                }
            }
            if let id = original.groupID { copy.groupID = fresh(id) }
            if let id = original.executionGroupID { copy.executionGroupID = fresh(id) }
            return copy
        }
        let index = destination.map { insertionIndex(for: $0, in: blocks) } ?? blocks.count
        var result = blocks
        result.insert(contentsOf: copies, at: index)
        return result.enumerated().map { renumbered($0.element, sequence: $0.offset + 1) }
    }

    /// A saved workout is a whole recipe, not content targeted to the
    /// currently selected section. Merge corresponding sections while
    /// preserving the relative order and identity of existing steps.
    /// New group IDs are scoped to this import, including repeated imports
    /// of the same template. Recovery follows its group, not its raw phase.
    static func importingWorkout(
        _ source: [WorkoutTemplateBlock], into blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        guard !source.isEmpty else { return blocks }
        let copies = insertingRecipe(source, into: [], destination: nil)
        func buckets(_ recipe: [WorkoutTemplateBlock]) -> [WorkoutPhaseKind: [WorkoutTemplateBlock]] {
            let phases = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(
                for: recipe, visiblePhases: Set(WorkoutPhaseKind.allCases)
            )
            var groupPhases: [UUID: WorkoutPhaseKind] = [:]
            for index in recipe.indices where !recipe[index].isRestOrActiveRecovery {
                if let id = recipe[index].groupID, groupPhases[id] == nil {
                    groupPhases[id] = phases[index]
                }
            }
            var result: [WorkoutPhaseKind: [WorkoutTemplateBlock]] = [:]
            var previous: WorkoutPhaseKind?
            for index in recipe.indices {
                var block = recipe[index]
                var phase = block.groupID.flatMap { groupPhases[$0] } ?? phases[index]
                // A legacy ungrouped passive rest immediately following an
                // effort is part of that section, not a separate final pause.
                if block.groupID == nil && block.kind == .rest &&
                    block.resolvedPhase == .recovery, let previous {
                    phase = previous
                }
                // Ungrouped legacy pauses must remain with their section
                // even when neighboring exercises change after a merge.
                if block.groupID == nil && block.isRestOrActiveRecovery && phase != block.resolvedPhase {
                    block.phase = phase
                }
                result[phase, default: []].append(block)
                previous = phase
            }
            return result
        }
        let existing = buckets(blocks)
        let imported = buckets(copies)
        let merged = WorkoutPhaseKind.allCases.flatMap { phase in
            (existing[phase] ?? []) + (imported[phase] ?? [])
        }
        return merged.enumerated().map { renumbered($0.element, sequence: $0.offset + 1) }
    }

    /// Move a selected activity (or its entire interval/superset group) to
    /// another part of the workout. Phase and physical timeline order must
    /// change together so previews, execution and Watch get one recipe.
    static func relocatingSelection(
        at selectedIndex: Int,
        to phase: WorkoutPhaseKind,
        in blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        guard blocks.indices.contains(selectedIndex) else { return blocks }
        let selected = blocks[selectedIndex]
        let affectedIndices = blocks.indices.filter { index in
            if let groupID = selected.groupID {
                return blocks[index].groupID == groupID
            }
            return index == selectedIndex
        }

        // Preserve the existing order when the requested phase already
        // matches every member. This avoids unexpected jumps on reselect.
        let presented = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(
            for: blocks, visiblePhases: [.warmup, .main, .recovery, .cooldown]
        )
        if affectedIndices.allSatisfy({ presented[$0] == phase }) {
            return blocks
        }

        let members = affectedIndices.map { index -> WorkoutTemplateBlock in
            var copy = blocks[index]
            // An interval's recovery keeps its execution phase while the
            // complete group follows the destination in the visible timeline.
            copy.phase = copy.groupKind == .intervals && copy.isRestOrActiveRecovery
                ? .recovery : phase
            copy.assessmentMethod = ATHLTHAssessmentMethod.normalized(
                copy.assessmentMethod, for: copy
            )
            if copy.assessmentMethod == nil { copy.assessmentScope = nil }
            return copy
        }
        let affected = Set(affectedIndices)
        var remaining = blocks.enumerated().compactMap { index, item in
            affected.contains(index) ? nil : item
        }

        // Insert as one indivisible section at the phase boundary, never
        // within the repetitions or recovery steps of an adjacent group.
        let destination = insertionIndex(for: phase, in: remaining)
        remaining.insert(contentsOf: members, at: destination)
        return remaining.enumerated().map { index, item in
            renumbered(item, sequence: index + 1)
        }
    }

}


/// Removes a whole visible workout category and all of its actual workout
/// steps. Presentation can show legacy recovery steps inside Hoveddel when
/// there is no separate Pause category; deleting Hoveddel must remove those
/// rows too, otherwise they would reappear after the next render or save.
enum ATHLTHWorkoutPhaseDeletionPolicy {
    /// Context-free behavior remains valid for a standalone recovery in the
    /// guided-day planner. The full Studio uses the context-aware overload so
    /// interval recoveries follow their efforts, including active recoveries.
    static func presentedPhase(
        for block: WorkoutTemplateBlock,
        visiblePhases: Set<WorkoutPhaseKind>
    ) -> WorkoutPhaseKind {
        if block.isActiveRecovery {
            return block.resolvedPhase
        }
        return block.resolvedPhase == .recovery && !visiblePhases.contains(.recovery)
            ? .main : block.resolvedPhase
    }

    /// Presentation only. A 4×4 is still [work, active recovery, work, ...]
    /// in its original recording recipe. Never change stored phases or sort
    /// independently by work/rest type. An independent active pause (for
    /// example a guided day starting with recovery) remains a Pause section.
    static func presentedPhase(
        at index: Int,
        in blocks: [WorkoutTemplateBlock],
        visiblePhases: Set<WorkoutPhaseKind>
    ) -> WorkoutPhaseKind {
        guard blocks.indices.contains(index) else { return .main }
        let block = blocks[index]
        let groupPhase = block.groupID.flatMap { id in
            block.groupKind == .intervals
                ? blocks.first(where: { $0.groupID == id && !$0.isRestOrActiveRecovery })?.resolvedPhase
                : nil
        }
        let inline = ATHLTHCoachPreparationProjection.inlineIndices(ATHLTHCoachPreparationProjection.byMainIndex(blocks))
        return presentedPhase(at: index, in: blocks, visiblePhases: visiblePhases,
                              groupPhase: groupPhase, inlinePreparation: inline.contains(index))
    }

    /// Classify the complete recipe in linear time. Keep the first
    /// non-recovery member of each group exactly as the single-row policy.
    static func presentedPhases(
        for blocks: [WorkoutTemplateBlock],
        visiblePhases: Set<WorkoutPhaseKind>
    ) -> [WorkoutPhaseKind] {
        var firstEffortPhase: [UUID: WorkoutPhaseKind] = [:]
        for block in blocks where !block.isRestOrActiveRecovery {
            if let id = block.groupID, firstEffortPhase[id] == nil {
                firstEffortPhase[id] = block.resolvedPhase
            }
        }
        let inline = ATHLTHCoachPreparationProjection.inlineIndices(ATHLTHCoachPreparationProjection.byMainIndex(blocks))
        return blocks.indices.map { index in
            let block = blocks[index]
            let groupPhase = block.groupKind == .intervals
                ? block.groupID.flatMap { firstEffortPhase[$0] } : nil
            return presentedPhase(at: index, in: blocks,
                                  visiblePhases: visiblePhases, groupPhase: groupPhase,
                                  inlinePreparation: inline.contains(index))
        }
    }

    private static func presentedPhase(
        at index: Int, in blocks: [WorkoutTemplateBlock],
        visiblePhases: Set<WorkoutPhaseKind>, groupPhase: WorkoutPhaseKind?, inlinePreparation: Bool
    ) -> WorkoutPhaseKind {
        let block = blocks[index]
        if inlinePreparation { return .main }
        // Group membership takes precedence over individual recovery phase.
        if let groupPhase { return groupPhase }
        guard block.isRestOrActiveRecovery else {
            return presentedPhase(for: block, visiblePhases: visiblePhases)
        }
        // Explicitly authored recovery in a workout section belongs there.
        // Legacy standalone recovery uses phase=.recovery as before.
        if block.isActiveRecovery && block.resolvedPhase != .recovery {
            return block.resolvedPhase
        }

        if index > 0 {
            let previous = blocks[index - 1]
            // Explicit intervals have an immutable shared ID even when
            // active recovery keeps phase=.recovery and an easy 6 km/h pace.
            if let id = block.groupID, block.groupKind == .intervals,
               previous.groupID == id, previous.groupKind == .intervals,
               previous.kind == .run && !previous.isActiveRecovery {
                return previous.resolvedPhase
            }

            // Older ungrouped recipes may still interleave run/recovery/run.
            // The next effort is necessary: do not swallow a standalone
            // active recovery placed after a completed workout.
            if block.groupID == nil, previous.groupID == nil,
               previous.kind == .run, !previous.isRestOrActiveRecovery,
               index + 1 < blocks.count {
                let next = blocks[index + 1]
                if next.kind == .run, !next.isRestOrActiveRecovery,
                   next.groupID == nil,
                   previous.resolvedPhase == next.resolvedPhase,
                   previous.cardioActivity == next.cardioActivity {
                    return previous.resolvedPhase
                }
            }
        }
        return presentedPhase(for: block, visiblePhases: visiblePhases)
    }

    /// Any explicit section is listed once, but a transient recovery phase
    /// in a bundled interval must not produce an empty Pause card.
    static func orderedVisiblePhases(
        for blocks: [WorkoutTemplateBlock],
        visiblePhases: Set<WorkoutPhaseKind>
    ) -> [WorkoutPhaseKind] {
        orderedVisiblePhases(for: blocks, visiblePhases: visiblePhases,
                             classified: presentedPhases(for: blocks, visiblePhases: visiblePhases))
    }

    /// Reuse the already classified recipe when the editor needs both the
    /// phase headings and the source-ordered rows for each heading.
    static func orderedVisiblePhases(
        for blocks: [WorkoutTemplateBlock],
        visiblePhases: Set<WorkoutPhaseKind>,
        classified: [WorkoutPhaseKind]
    ) -> [WorkoutPhaseKind] {
        let populated = Set(classified)
        let hasRecovery = blocks.contains(where: { $0.isRestOrActiveRecovery })
        var phases = WorkoutPhaseKind.allCases.filter { phase in
            if populated.contains(phase) { return true }
            if phase == .recovery && hasRecovery {
                return false
            }
            return visiblePhases.contains(phase)
        }
        if let recoveryIndex = classified.firstIndex(of: .recovery),
           let mainIndex = classified.firstIndex(of: .main),
           recoveryIndex < mainIndex,
           let existingRecovery = phases.firstIndex(of: .recovery) {
            phases.remove(at: existingRecovery)
            if let firstMain = phases.firstIndex(of: .main) {
                phases.insert(.recovery, at: firstMain)
            }
        }
        return phases
    }

    static func removing(
        _ phase: WorkoutPhaseKind,
        from blocks: [WorkoutTemplateBlock],
        visiblePhases: Set<WorkoutPhaseKind>
    ) -> [WorkoutTemplateBlock] {
        let presented = presentedPhases(for: blocks, visiblePhases: visiblePhases)
        let removed = blocks.indices.filter { presented[$0] == phase }
        guard !removed.isEmpty else { return blocks }
        let affectedGroups = Set(removed.compactMap { blocks[$0].groupID })
        var remaining = blocks.enumerated().compactMap { index, block in
            presented[index] == phase ? nil : block
        }

        // Deleting Main deletes its interval recoveries as well; it cannot
        // strand a detached Pause group or a broken explicit interval.
        let groupSizes = Dictionary(
            grouping: remaining.compactMap { item -> (UUID, UUID)? in
                guard let groupID = item.groupID else { return nil }
                return (groupID, item.editorDragID)
            },
            by: { $0.0 }
        ).mapValues(\.count)

        for i in remaining.indices {
            if let groupID = remaining[i].groupID,
               affectedGroups.contains(groupID),
               (groupSizes[groupID] ?? 0) < 2,
               remaining[i].groupKind?.usesGroupClock != true {
                remaining[i].groupID = nil
                remaining[i].groupKind = nil
                remaining[i].groupRounds = nil
                remaining[i].groupClockSeconds = nil
            }
        }

        return remaining.enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered(
                $0.element, sequence: $0.offset + 1
            )
        }
    }
}


// MARK: - Chronological presentation of workout phases

/// UI-only grouping. The persisted block array already defines playback
/// order, including recovery between intervals; never reorder it by phase.
enum ATHLTHWorkoutTimelinePresentation {
    struct Section: Identifiable {
        let id: Int
        let phase: WorkoutPhaseKind
        var blocks: [WorkoutTemplateBlock]

        // An interval section with four efforts and three pauses reads (4),
        // while its pause rows remain visible between the efforts.
        var activityCount: Int {
            let work = blocks.filter { !$0.isRestOrActiveRecovery }.count
            return work > 0 ? work : blocks.count
        }
    }

    static func sections(for blocks: [WorkoutTemplateBlock]) -> [Section] {
        var sections: [Section] = []
        for (index, block) in blocks.enumerated() {
            // Active recoveries inside an explicit interval share their
            // effort's visible section, even though they are actual moving
            // running steps rather than passive .rest blocks.
            let phase: WorkoutPhaseKind
            if block.kind == .rest {
                phase = sections.last?.phase ?? block.resolvedPhase
            } else if block.isActiveRecovery {
                phase = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhase(
                    at: index, in: blocks, visiblePhases: []
                )
            } else {
                phase = block.resolvedPhase
            }

            if let last = sections.indices.last, sections[last].phase == phase {
                sections[last].blocks.append(block)
            } else {
                sections.append(Section(
                    id: sections.count, phase: phase, blocks: [block]
                ))
            }
        }
        return sections
    }
}
