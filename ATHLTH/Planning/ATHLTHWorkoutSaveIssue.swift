import Foundation

/// The first thing that keeps a workout from being saved or started, in words
/// the athlete can act on.
enum ATHLTHWorkoutSaveIssue: Equatable {
    case needsExercise
    case tooFewExercises(group: UUID, kind: WorkoutBlockGroupKind, missing: Int)
    case dropSetWeightMissing(block: UUID)
    case dropSetWeightNotLower(block: UUID)
    case needsLength(block: UUID, title: String)

    static func first(in blocks: [WorkoutTemplateBlock], hasTraining: Bool, lengthMissing: Bool) -> Self? {
        guard hasTraining else { return .needsExercise }

        var order: [UUID] = []
        var stations: [UUID: [WorkoutTemplateBlock]] = [:]
        var kinds: [UUID: WorkoutBlockGroupKind] = [:]
        for block in blocks {
            guard let group = block.groupID, let kind = block.groupKind, kind.isStrengthGroup else { continue }
            if kinds[group] == nil {
                kinds[group] = kind
                order.append(group)
            }
            if block.kind == .exercise { stations[group, default: []].append(block) }
        }
        for group in order {
            guard let kind = kinds[group] else { continue }
            let members = stations[group] ?? []
            if members.count < kind.minimumStrengthExercises {
                return .tooFewExercises(group: group, kind: kind,
                                        missing: kind.minimumStrengthExercises - members.count)
            }
            guard kind == .dropSet else { continue }
            var previous = Double.infinity
            for stage in members {
                guard let weight = stage.targetWeightKilograms, weight.isFinite, weight > 0 else {
                    return .dropSetWeightMissing(block: stage.editorDragID)
                }
                guard weight < previous else { return .dropSetWeightNotLower(block: stage.editorDragID) }
                previous = weight
            }
        }

        if lengthMissing, let block = blocks.first(where: {
            !$0.isRestOrActiveRecovery && ATHLTHWorkoutDurationEstimator.previewSeconds(for: [$0]) == nil
        }) {
            return .needsLength(block: block.editorDragID,
                                title: ATHLTHWorkoutNameSuggestion.displayStepTitle(block))
        }
        return nil
    }

    var message: String {
        func tr(_ english: String, _ norwegian: String) -> String {
            ATHLTHLocalization.choose(english: english, norwegian: norwegian)
        }
        switch self {
        case .needsExercise:
            return tr("Add an exercise or activity first", "Legg til en øvelse eller aktivitet først")
        case let .tooFewExercises(_, kind, missing):
            let number = ATHLTHLocalization.isNorwegian
                ? [1: (kind == .dropSet ? "ett" : "én"), 2: "to", 3: "tre"][missing] ?? String(missing)
                : [1: "one", 2: "two", 3: "three"][missing] ?? String(missing)
            if kind == .dropSet {
                return tr("The drop set needs \(number) more " + (missing == 1 ? "stage" : "stages"),
                          "Dropsettet trenger \(number) vekttrinn til")
            }
            let name: String
            switch kind {
            case .superset: name = tr("The superset", "Supersettet")
            case .circuit: name = tr("The circuit", "Sirkeltreningen")
            default: name = kind.title
            }
            return tr("\(name) needs \(number) more " + (missing == 1 ? "exercise" : "exercises"),
                      "\(name) trenger \(number) " + (missing == 1 ? "øvelse til" : "øvelser til"))
        case .dropSetWeightMissing:
            return tr("A stage in the drop set has no weight", "Et trinn i dropsettet mangler vekt")
        case .dropSetWeightNotLower:
            return tr("The weight in the drop set must go down for each stage",
                      "Vekten i dropsettet må gå ned for hvert trinn")
        case let .needsLength(_, title):
            return tr("Add time, distance or reps to “\(title)”", "Legg inn tid, distanse eller reps på «\(title)»")
        }
    }
}
