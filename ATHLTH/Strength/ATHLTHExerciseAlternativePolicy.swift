import Foundation

/// Which library exercises can stand in for another one in a planned workout.
@MainActor
enum ATHLTHExerciseAlternativePolicy {
    /// Main muscles of the candidate that belong to a muscle group the
    /// original also trains. The catalogs name the same muscle differently.
    static func sharedMuscles(_ original: ExerciseLibraryEntry, _ candidate: ExerciseLibraryEntry) -> [String] {
        let groups = Set(original.exercise.primaryMuscles.map(ExerciseLibraryStore.canonicalMuscleFilter))
        return candidate.exercise.primaryMuscles.filter {
            groups.contains(ExerciseLibraryStore.canonicalMuscleFilter($0))
        }
    }

    /// Same movement, a shared main muscle and countable repetitions, with
    /// the closest match first. Equipment never hides an exercise here: many
    /// bodyweight movements are stored without any, and the athlete filters it.
    static func options(for original: ExerciseLibraryEntry, in library: [ExerciseLibraryEntry],
                        excludedIDs: Set<UUID> = []) -> [ExerciseLibraryEntry] {
        let movement = ATHLTHUniversalCoachPolicy.movementPattern(original)
        return library.filter { entry in
            entry.id != original.id && (entry.source == .repDB || entry.source == .athlthCatalog) &&
            !excludedIDs.contains(ATHLTHCoachPreferences.canonicalExerciseID(entry.id)) &&
            !sharedMuscles(original, entry).isEmpty &&
            entry.exercise.snapshot.defaultStrengthTargetKind == .reps &&
            ATHLTHUniversalCoachPolicy.suitableTraditionalStrength(entry, requestedGoal: "") &&
            ATHLTHUniversalCoachPolicy.movementPattern(entry) == movement
        }
        .map { (entry: $0, score: ATHLTHUniversalCoachPolicy.substitutionScore(
            original: original, candidate: $0, favoriteIDs: [])) }
        .sorted { $0.score == $1.score ? $0.entry.canonicalName < $1.entry.canonicalName : $0.score > $1.score }
        .map { $0.entry }
    }
}
