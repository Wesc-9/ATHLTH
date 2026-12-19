import Foundation

/// Route identity only applies while a matching outdoor route step exists.
/// The metrics always come from the remaining workout timeline.
enum ATHLTHPlannedRoutePreviewPolicy {
    /// Distinct route IDs in execution order. Repeated use of the same
    /// route remains separate in the recipe, but not in this lookup.
    static func explicitRouteIDs(in blocks: [WorkoutTemplateBlock]) -> [UUID] {
        var seen = Set<UUID>()
        return blocks.compactMap { block in
            guard block.kind == .run,
                  let id = block.routeID, seen.insert(id).inserted else { return nil }
            return id
        }
    }

    /// Each authored route belongs to its own outdoor block. The session
    /// ID is only a backwards-compatible fallback for legacy recipes.
    static func routeID(for block: WorkoutTemplateBlock, in blocks: [WorkoutTemplateBlock],
                        selectedRouteID: UUID?, routeTitle: String?) -> UUID? {
        guard block.kind == .run else { return nil }
        if let id = block.routeID { return id }
        guard block.isIndoor != true else { return nil }
        guard explicitRouteIDs(in: blocks).isEmpty, let selectedRouteID else { return nil }
        if let routeTitle, block.title == routeTitle { return selectedRouteID }
        let eligible = blocks.filter {
            $0.kind == .run && $0.isIndoor != true && ($0.distanceMeters ?? 0) > 0 && $0.routeID == nil
        }
        return eligible.count == 1 && eligible[0].editorDragID == block.editorDragID ? selectedRouteID : nil
    }

    static func activeRouteID(
        selectedRouteID: UUID?,
        routeTitle: String?,
        blocks: [WorkoutTemplateBlock]
    ) -> UUID? {
        if let first = explicitRouteIDs(in: blocks).first { return first }
        guard let selectedRouteID else { return nil }
        return blocks.contains { block in
            block.kind == .run && block.isIndoor != true &&
                (block.routeID == selectedRouteID ||
                 (block.routeID == nil && routeTitle != nil &&
                  block.title == routeTitle))
        } ? selectedRouteID : nil
    }

    static func selectedRouteIDAfterDeleting(
        _ block: WorkoutTemplateBlock,
        selectedRouteID: UUID?,
        routeTitle: String?
    ) -> UUID? {
        guard let selectedRouteID else { return nil }
        let removedRoute = block.kind == .run &&
            (block.routeID == selectedRouteID ||
             (block.routeID == nil && routeTitle != nil &&
              block.title == routeTitle))
        return removedRoute ? nil : selectedRouteID
    }

    /// A route's stored geometry/distance, not an editable cardio target, is authoritative.
    static func lockingRoute(_ block: WorkoutTemplateBlock, id: UUID, distanceMeters: Double) -> WorkoutTemplateBlock {
        guard block.kind == .run, distanceMeters.isFinite, distanceMeters > 0 else { return block }
        var updated = block
        updated.routeID = id
        updated.distanceMeters = distanceMeters
        updated.durationSeconds = nil
        updated.isIndoor = false
        updated.treadmillInclinePercent = nil
        return updated
    }

    static func distanceKilometers(for blocks: [WorkoutTemplateBlock]) -> Double? {
        let meters = blocks.compactMap(\.distanceMeters)
            .filter { $0.isFinite && $0 > 0 }
            .reduce(0, +)
        return meters.isFinite && meters > 0 ? meters / 1_000 : nil
    }
}
