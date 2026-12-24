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
        var matches: [(entry: ExerciseLibraryEntry, score: Int)] = []
        // Written as separate steps: one long expression is too slow to compile.
        for entry in library {
            guard entry.id != original.id else { continue }
            guard entry.source == .repDB || entry.source == .athlthCatalog else { continue }
            guard !excludedIDs.contains(ATHLTHCoachPreferences.canonicalExerciseID(entry.id)) else { continue }
            guard !sharedMuscles(original, entry).isEmpty else { continue }
            guard entry.exercise.snapshot.defaultStrengthTargetKind == .reps else { continue }
            guard ATHLTHUniversalCoachPolicy.suitableTraditionalStrength(entry, requestedGoal: "") else { continue }
            guard ATHLTHUniversalCoachPolicy.movementPattern(entry) == movement else { continue }
            let score = ATHLTHUniversalCoachPolicy.substitutionScore(
                original: original, candidate: entry, favoriteIDs: [])
            matches.append((entry: entry, score: score))
        }
        matches.sort { left, right in
            if left.score != right.score { return left.score > right.score }
            return left.entry.canonicalName < right.entry.canonicalName
        }
        return matches.map { $0.entry }
    }
}
