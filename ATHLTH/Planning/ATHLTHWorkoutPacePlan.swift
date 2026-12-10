import Foundation

/// Scoped personal targets are overlays on the unchanged source recipe.
/// The original pace-plan carrier also transports a scoped HR target so
/// legacy running templates use the existing expanded-timeline save path.
struct ATHLTHWorkoutPacePlan: Equatable {
    enum Scope: String, CaseIterable, Identifiable {
        case allWorkout
        case allWork
        case selectedSteps
        case individual
        var id: String { rawValue }
    }

    var scope: Scope
    var sharedPaceSecondsPerKilometer: Int
    var selectedIndices: [Int] = []
    var individualPaces: [Int: Int] = [:]
    var sharedHeartRateZone: Int? = nil

    static func isEligible(_ block: WorkoutTemplateBlock) -> Bool {
        block.kind == .run && !block.isRestOrActiveRecovery &&
            block.resolvedPhase != .recovery &&
            (block.activityTag == nil) && block.wellnessKind == nil
    }

    static func eligibleIndices(in blocks: [WorkoutTemplateBlock]) -> [Int] {
        blocks.indices.filter { isEligible(blocks[$0]) }
    }

    static func suggestedWorkIndices(in blocks: [WorkoutTemplateBlock]) -> [Int] {
        eligibleIndices(in: blocks).filter { blocks[$0].resolvedPhase == .main }
    }

    func includes(_ block: WorkoutTemplateBlock, at index: Int) -> Bool {
        guard Self.isEligible(block) else { return false }
        switch scope {
        case .allWorkout: return true
        case .allWork: return block.resolvedPhase == .main
        case .selectedSteps, .individual: return selectedIndices.contains(index)
        }
    }

    func pace(for block: WorkoutTemplateBlock, at index: Int) -> Int? {
        guard sharedHeartRateZone == nil, includes(block, at: index) else { return nil }
        let target = scope == .individual
            ? individualPaces[index] ?? sharedPaceSecondsPerKilometer
            : sharedPaceSecondsPerKilometer
        return (120...959).contains(target) ? target : nil
    }

    func zone(for block: WorkoutTemplateBlock, at index: Int) -> Int? {
        guard includes(block, at: index), let zone = sharedHeartRateZone,
              (1...5).contains(zone) else { return nil }
        return zone
    }
}
