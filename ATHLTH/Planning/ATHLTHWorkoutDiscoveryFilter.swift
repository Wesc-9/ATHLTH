import Foundation

/// Shared, metadata-driven discovery rules for the *existing* workout
/// library. All sources (scheduled, personal, published and running) are
/// evaluated by the same criteria before returning a PlannedSession to
/// the original editor. No activity-specific recipe catalog is maintained.
struct ATHLTHWorkoutDiscoveryFilter {
    enum Duration: String, CaseIterable, Identifiable {
        case any, short, medium, long
        var id: String { rawValue }
        var title: String {
            switch self {
            case .any: return ATHLTHLocalization.choose(
                english: "Any duration", norwegian: "Alle lengder"
            )
            case .short: return ATHLTHLocalization.choose(
                english: "Under 30 min", norwegian: "Under 30 min"
            )
            case .medium: return "30–60 min"
            case .long: return ATHLTHLocalization.choose(
                english: "Over 60 min", norwegian: "Over 60 min"
            )
            }
        }
        func matches(minutes: Double?) -> Bool {
            if self == .any { return true }
            guard let minutes, minutes.isFinite, minutes > 0 else { return false }
            switch self {
            case .any: return true
            case .short: return minutes < 30
            case .medium: return (30...60).contains(minutes)
            case .long: return minutes > 60
            }
        }
    }

    var muscleGroups: Set<String> = []
    var runningType: RunningWorkoutType?
    var duration: Duration = .any
    var exerciseName: String? = nil
    var strengthStyle: WorkoutBlockGroupKind? = nil

    func matches(_ entry: WorkoutTemplateCatalogEntry) -> Bool {
        matches(entry, resolvedMuscles: [])
    }

    func matches(_ entry: WorkoutTemplateCatalogEntry, resolvedMuscles: [String]) -> Bool {
        if let strengthStyle,
           !entry.blocks.contains(where: { $0.groupKind == strengthStyle }) {
            return false
        }
        let estimatedMinutes: Int? = duration == .any ? nil :
            (entry.estimatedDurationMinutes ??
             ATHLTHWorkoutDurationEstimator.previewMinutes(for: entry.blocks))
        guard duration.matches(minutes: estimatedMinutes.map(Double.init))
        else { return false }
        if let exerciseName, !ATHLTHWorkoutLibraryExerciseIndex.containsExercise(
            exerciseName, in: entry.blocks
        ) { return false }
        if !muscleGroups.isEmpty &&
            !Self.matchesMuscles(
                tags: entry.tags, blocks: entry.blocks, chosen: muscleGroups,
                resolvedMuscles: resolvedMuscles
            ) {
            return false
        }
        if let runningType {
            return Self.matchesRunningType(
                runningType, tags: entry.tags, blocks: entry.blocks
            )
        }
        return true
    }

    func matches(
        _ workout: PlannedSession,
        catalogEntry: WorkoutTemplateCatalogEntry? = nil,
        resolvedMuscles: [String] = []
    ) -> Bool {
        if let strengthStyle,
           !workout.resolvedWorkoutBlocks.contains(where: {
               $0.groupKind == strengthStyle
           }) { return false }
        let estimatedMinutes: Int? = duration == .any ? nil :
            (workout.durationMinutes ??
             catalogEntry?.estimatedDurationMinutes ??
             ATHLTHWorkoutDurationEstimator.previewMinutes(
                for: ATHLTHUnifiedWorkout.editorBlocks(from: workout)
             ))
        guard duration.matches(minutes: estimatedMinutes.map(Double.init))
        else { return false }
        if let exerciseName, !ATHLTHWorkoutLibraryExerciseIndex.containsExercise(
            exerciseName, in: workout
        ) { return false }
        // A personal copy may carry only the source workout ID and recipe,
        // without the publisher's muscle tags. Resolve its original metadata
        // from the *same* catalog rather than guessing from a workout title.
        if !muscleGroups.isEmpty &&
            !Self.matchesMuscles(
                tags: catalogEntry?.tags ?? [],
                blocks: workout.resolvedWorkoutBlocks,
                chosen: muscleGroups, resolvedMuscles: resolvedMuscles
            ) {
            return false
        }
        if let runningType {
            if workout.resolvedRunningWorkouts.contains(where: {
                $0.type == runningType
            }) { return true }
            return Self.matchesRunningType(
                runningType, tags: catalogEntry?.tags ?? [],
                blocks: workout.resolvedWorkoutBlocks
            )
        }
        return true
    }

    func matches(_ workout: RunningWorkoutTemplate) -> Bool {
        guard strengthStyle == nil,
              runningType == nil || workout.type == runningType else { return false }
        if let exerciseName, !ATHLTHWorkoutLibraryExerciseIndex.containsExercise(
            exerciseName, in: workout.plannedSession()
        ) { return false }
        // Estimating a running workout expands interval repeats. Do not do
        // that calculation at all when the user has no duration filter.
        return duration == .any || duration.matches(
            minutes: workout.estimatedDurationSeconds.map { $0 / 60 } ??
                ATHLTHWorkoutDurationEstimator.previewMinutes(
                    for: ATHLTHUnifiedWorkout.editorBlocks(from: workout.plannedSession())
                ).map(Double.init)
        )
    }

    /// Only actual exercise metadata, not the name of a workout, decides
    /// its muscles. "Arms" and "legs" expand to their anatomical groups.
    static func matchesMuscles(
        tags: [String],
        blocks: [WorkoutTemplateBlock],
        chosen: Set<String>,
        resolvedMuscles: [String] = []
    ) -> Bool {
        guard !chosen.isEmpty else { return true }
        let tokens = Set((tags + resolvedMuscles + blocks.flatMap {
            ($0.exerciseSnapshot?.primaryMuscles ?? []) +
            ($0.exerciseSnapshot?.secondaryMuscles ?? [])
        }).map(normalize))
        let canonical = Set(tokens.map { token in
            ExerciseLibraryStore.canonicalMuscleFilter(anatomicalTag(token))
        })
        return chosen.contains { selected in
            let group = ExerciseLibraryStore.canonicalMuscleFilter(anatomicalTag(normalize(selected)))
            // Capitalized values are the shared exercise-library filter IDs.
            // Legacy lower-case filters retain their historical broad aliases.
            if selected == group { return canonical.contains(group) }
            return canonical.contains(group) || aliases(for: normalize(selected)).contains(where: tokens.contains)
        }
    }

    private static func anatomicalTag(_ token: String) -> String {
        switch token {
        case "bryst", "pectorals": return "chest"
        case "rygg": return "back"
        case "skuldre", "delts": return "shoulders"
        case "mage", "kjerne", "mage og kjerne": return "core"
        case "sete", "setemuskler": return "glutes"
        case "legger": return "calves"
        case "bein", "lår", "forside lår", "bakside lår", "lower body", "underkropp": return "legs"
        case "underarmer": return "forearms"
        default: return token
        }
    }

    private static func aliases(for muscle: String) -> Set<String> {
        switch muscle {
        case "chest": return ["chest", "bryst", "pectoral", "pectorals", "pecs"]
        case "back": return ["back", "rygg", "lats", "latissimus", "upper back", "lower back"]
        case "shoulders": return ["shoulders", "skuldre", "delts", "deltoids"]
        case "arms": return ["arms", "armer", "biceps", "triceps", "forearms", "underarmer"]
        case "biceps": return ["biceps"]
        case "triceps": return ["triceps"]
        case "core": return ["core", "kjerne", "abs", "mage", "abdominals"]
        case "glutes": return ["glutes", "setemuskler", "sete"]
        case "legs": return ["legs", "bein", "lower body", "underkropp",
                              "quads", "quadriceps", "hamstrings", "calves", "legger"]
        case "quads": return ["quads", "quadriceps", "forside lår"]
        case "hamstrings": return ["hamstrings", "bakside lår"]
        case "calves": return ["calves", "legger"]
        case "fullbody": return ["fullbody", "full body", "fullkropp"]
        default: return [normalize(muscle)]
        }
    }

    private static func matchesRunningType(
        _ selected: RunningWorkoutType,
        tags: [String],
        blocks: [WorkoutTemplateBlock]
    ) -> Bool {
        let wanted = normalize(selected.rawValue)
        let labels = Set(tags.map(normalize))
        let synonyms: [String]
        switch selected {
        case .easy: synonyms = ["easy", "easy run", "rolig", "base"]
        case .recovery: synonyms = ["recovery", "recovery run", "restitusjon"]
        case .longRun: synonyms = ["longrun", "long run", "long", "langtur"]
        case .tempo: synonyms = ["tempo", "tempo run"]
        case .threshold: synonyms = ["threshold", "terskel"]
        case .intervals: synonyms = ["interval", "intervals", "intervall", "intervaller"]
        case .fartlek: synonyms = ["fartlek"]
        case .hills: synonyms = ["hills", "hill", "bakke", "bakkeløp"]
        case .racePace: synonyms = ["racepace", "race pace", "konkurransefart"]
        case .progression: synonyms = ["progression", "progressiv"]
        case .custom: synonyms = ["custom", "egendefinert"]
        }
        if labels.contains(wanted) ||
            labels.contains(normalize(selected.title)) ||
            synonyms.contains(where: labels.contains) { return true }
        // Older catalog recipes may encode intervals in their structured
        // block group, even when they do not carry a running-type tag.
        if wanted.contains("interval") {
            return blocks.contains { $0.groupKind == .intervals }
        }
        return false
    }

    private static func normalize(_ value: String) -> String {
        value.lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}


// Source and favorite filters must be applied to every library section before
// pagination, including saved and calendar workouts. "Mine" means workouts
// saved/created in the athlete's library, not copies shown from a training plan.
struct ATHLTHWorkoutLibrarySourceFilter {
    var favoritesOnly = false
    var mineOnly = false

    func matches(
        isPersonal: Bool,
        isFavorite: @autoclosure () -> Bool
    ) -> Bool {
        (!mineOnly || isPersonal) && (!favoritesOnly || isFavorite())
    }
}

/// Stable workout-library activity order, independent of locale, source or
/// catalog arrival order. Unknown future categories follow the known types.
enum ATHLTHWorkoutLibraryCategoryOrder {
    static func ordered(_ categories: [String]) -> [String] {
        let preferred = ["Running", "Strength", "Walking", "Recovery",
                         "Cycling", "Mobility", "Hybrid", "Cardio", "Stretching", "Other"]
        let unique = Set(categories.map { $0 == "Custom" ? "Hybrid" : $0 })
            .subtracting(["All"])
        let remaining = unique.subtracting(preferred).sorted()
        return ["All"] + preferred.filter { unique.contains($0) } + remaining
    }
}
