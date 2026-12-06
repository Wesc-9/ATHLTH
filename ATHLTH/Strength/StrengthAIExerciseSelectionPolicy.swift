import Foundation

/// The generator may only consider exercises present in this athlete's
/// loaded ATHLTH exercise library. "Mine øvelser" is the account-local custom
/// section; the full library also includes bundled ATHLTH/RepDB exercises.
enum StrengthAIExerciseSourceFilter: String, CaseIterable, Identifiable {
    case library
    case mine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library:
            ATHLTHLocalization.choose(
                english: "Full library", norwegian: "Hele biblioteket"
            )
        case .mine:
            ATHLTHLocalization.choose(
                english: "My exercises", norwegian: "Mine øvelser"
            )
        }
    }
}

/// Pure, testable allow-list policy used at request, preview and apply time.
/// The service also validates model IDs against the submitted candidates.
/// A renamed exercise never acquires identity by matching its display name.
@MainActor
enum StrengthAIExerciseSelectionPolicy {
    /// Compatibility wrapper for callers that require one specific muscle.
    static func available(
        from library: [ExerciseLibraryEntry],
        excluding existingIDs: Set<UUID>,
        source: StrengthAIExerciseSourceFilter,
        focus: String?,
        equipment: String?
    ) -> [ExerciseLibraryEntry] {
        available(
            from: library, excluding: existingIDs, source: source,
            focuses: focus.map { [$0] } ?? [], equipment: equipment
        )
    }

    static func available(
        from library: [ExerciseLibraryEntry],
        excluding existingIDs: Set<UUID>,
        source: StrengthAIExerciseSourceFilter,
        focuses: [String],
        equipment: String?,
        includeTimed: Bool = false,
        primaryOnly: Bool = false,
        additionalFilter: (ExerciseLibraryEntry) -> Bool = { _ in true }
    ) -> [ExerciseLibraryEntry] {
        let selectedFocuses = Set(focuses.map {
            ExerciseLibraryStore.canonicalMuscleFilter($0)
        })
        return library.filter { entry in
            guard !existingIDs.contains(entry.id),
                  (entry.exercise.snapshot.defaultStrengthTargetKind == .reps || includeTimed),
                  additionalFilter(entry)
            else { return false }

            if source == .mine && entry.source != .custom { return false }

            if let equipment, !equipment.isEmpty,
               !entry.exercise.equipment.contains(where: {
                   $0.localizedCaseInsensitiveCompare(equipment) == .orderedSame
               }) {
                return false
            }

            if !selectedFocuses.isEmpty {
                let groups = [entry.bodyPart].compactMap { $0 } +
                    entry.exercise.primaryMuscles +
                    (primaryOnly ? [] : entry.exercise.secondaryMuscles)
                guard groups.contains(where: {
                    selectedFocuses.contains(
                        ExerciseLibraryStore.canonicalMuscleFilter($0)
                    )
                }) else { return false }
            }

            return true
        }
        .sorted { left, right in
            if left.source != right.source {
                if left.source == .custom { return true }
                if right.source == .custom { return false }
                if left.source == .athlthCatalog { return true }
                if right.source == .athlthCatalog { return false }
            }
            return left.canonicalName.localizedCaseInsensitiveCompare(
                right.canonicalName
            ) == .orderedAscending
        }
    }

    static func verified(
        _ exercises: [StrengthAIExerciseSuggestion],
        allowedIDs: Set<UUID>,
        existingIDs: Set<UUID>,
        requiredCount: Int
    ) -> Bool {
        guard requiredCount > 0, exercises.count == requiredCount else {
            return false
        }
        let ids = exercises.map(\.exerciseID)
        return Set(ids).count == ids.count &&
            ids.allSatisfy {
                allowedIDs.contains($0) && !existingIDs.contains($0)
            }
    }
}


/// Manual substitutions are local suggestions, not an AI candidate allow-list.
/// Include the full selectable library, including canonical RepDB entries.
@MainActor
enum ATHLTHManualExerciseReplacementPolicy {
    private static func keys(_ values: [String]) -> Set<String> {
        Set(values.map(ATHLTHExerciseReferenceResolver.key))
    }

    private static func isPushUp(_ entry: ExerciseLibraryEntry) -> Bool {
        let name = ATHLTHExerciseReferenceResolver.key(entry.canonicalName)
        return name.contains("push up") || name.contains("pushup") ||
            name.contains("armheving")
    }

    private static func equipment(_ entry: ExerciseLibraryEntry) -> Set<String> {
        let gear = keys(entry.exercise.equipment)
        let bodyweight: Set<String> = ["bodyweight", "body weight", "kroppsvekt", "none", "no equipment"]
        return gear.subtracting(bodyweight)
    }

    static func alternatives(for source: ExerciseLibraryEntry,
                             in library: [ExerciseLibraryEntry]) -> [ExerciseLibraryEntry] {
        let muscles = keys(source.exercise.primaryMuscles)
        let gear = equipment(source)
        let movement = ATHLTHUniversalCoachPolicy.movementPattern(source)
        let pushUp = isPushUp(source)
        return library.filter { entry in
            guard entry.id != source.id,
                  !ATHLTHExerciseReferenceResolver.areReviewedAliases(source.id, entry.id),
                  entry.exercise.snapshot.defaultStrengthTargetKind == .reps,
                  equipment(entry) == gear else { return false }
            // Recognize the same reviewed exercise family even where the
            // broader classifier labels a bodyweight movement accessory.
            if pushUp && isPushUp(entry) { return true }
            return movement != "accessory" && !muscles.isEmpty &&
                !muscles.isDisjoint(with: keys(entry.exercise.primaryMuscles)) &&
                ATHLTHUniversalCoachPolicy.movementPattern(entry) == movement
        }.sorted { lhs, rhs in
            let leftSameFamily = pushUp && isPushUp(lhs)
            let rightSameFamily = pushUp && isPushUp(rhs)
            if leftSameFamily != rightSameFamily { return leftSameFamily }
            return lhs.canonicalName.localizedStandardCompare(rhs.canonicalName) == .orderedAscending
        }
    }
}
