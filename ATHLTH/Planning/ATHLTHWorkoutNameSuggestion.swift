import Foundation

/// Display-only suggestion until the user saves a nameless workout.
/// Never writes into the editor's TextField binding.
enum ATHLTHWorkoutNameSuggestion {
    static func suggested(
        activity: ATHLTHPlannedWorkoutType?,
        blocks: [WorkoutTemplateBlock],
        durationMinutes: Int?,
        routeTitle: String?
    ) -> String {
        // Neutral builders derive their name from the same phase-aware
        // activity as the header, rather than counting a warm-up as hybrid.
        if activity == nil || activity == .custom,
           let detected = ATHLTHUnifiedActivityProfile.detected(blocks: blocks),
           detected.category == "strength" || detected.category == "hybrid" {
            let label = detected.category == "strength"
                ? ATHLTHLocalization.choose(english: "Strength workout", norwegian: "Styrkeøkt")
                : ATHLTHLocalization.choose(english: "Hybrid workout", norwegian: "Hybridøkt")
            if let minutes = durationMinutes, minutes > 0 {
                return "\(label) • \(minutes) min"
            }
            return label
        }
        let hasRun = blocks.contains { $0.kind == .run && $0.cardioActivity != .walking }
        let hasWalk = blocks.contains { $0.kind == .run && $0.cardioActivity == .walking }
        let hasStrength = blocks.contains {
            $0.kind == .exercise &&
            !["running", "run", "løping", "walking", "walk", "gåing"].contains(
                $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            )
        }
        let hasCycle = blocks.contains { $0.activityTag == "cycling" }
        let isHybrid = [hasRun, hasWalk, hasStrength, hasCycle].filter { $0 }.count > 1
        // Library presets are now explicit effort/recovery rows instead of
        // compact repeat groups; keep the automatic "Interval workout" name.
        let hasExplicitIntervals = blocks.indices.contains { index in
            index + 2 < blocks.count &&
            blocks[index].kind == .run &&
            blocks[index + 1].kind == .rest &&
            blocks[index + 2].kind == .run
        }
        let isInterval = blocks.contains { $0.groupKind == .intervals } ||
            hasExplicitIntervals
        let isTreadmill = blocks.contains {
            $0.kind == .run && $0.treadmillInclinePercent != nil
        }

        let label: String
        if isHybrid && (activity == nil || activity == .custom) {
            label = ATHLTHLocalization.choose(english: "Hybrid workout", norwegian: "Hybridøkt")
        } else if isInterval {
            label = ATHLTHLocalization.choose(english: "Interval workout", norwegian: "Intervalløkt")
        } else if isTreadmill {
            label = ATHLTHLocalization.choose(english: "Treadmill run", norwegian: "Tredemølle")
        } else if let activity, activity != .custom {
            label = activity == .strength
                ? ATHLTHLocalization.choose(english: "Strength workout", norwegian: "Styrkeøkt")
                : activity.title
        } else if hasStrength {
            label = ATHLTHLocalization.choose(english: "Strength workout", norwegian: "Styrkeøkt")
        } else if hasRun {
            label = ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        } else if hasWalk {
            label = ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
        } else if hasCycle {
            label = ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
        } else {
            label = ATHLTHLocalization.choose(english: "Workout", norwegian: "Treningsøkt")
        }

        if let minutes = durationMinutes, minutes > 0 {
            return "\(label) • \(minutes) min"
        }
        if let routeTitle, !routeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(label) • \(routeTitle)"
        }
        return label
    }

    /// Phase headers describe when; generic endurance rows describe the actual activity.
    /// Preserve named drills, routes, explicit walking and non-cardio warm-ups.
    static func cardioPhaseTitle(_ block: WorkoutTemplateBlock) -> String? {
        guard block.kind == .run,
              block.resolvedPhase == .warmup || block.resolvedPhase == .cooldown,
              block.routeID == nil else { return nil }
        let title = block.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let generic = ["oppvarming", "warm-up", "warm up", "warmup",
                       "nedjogging", "nedjogg", "nedtrapping", "cool-down", "cool down", "cooldown",
                       "jogging", "jogg", "easy jog", "rolig jogg", "running", "run", "løping"]
        guard generic.contains(title) || ATHLTHCardioRecipePolicy.namedPhaseMovement(title) != nil else { return nil }
        let choice = ATHLTHIntervalCardioExercise(block: block)
        if choice.treadmill { return choice.title }
        return (block.cardioActivity ?? (choice.walking ? .walking : .running)).title
    }

    static func displayStepTitle(_ source: WorkoutTemplateBlock) -> String {
        let block = ATHLTHZonedLocalization.normalizeLegacyImportedStep(source)
        if ATHLTHFreeStrengthRecipePolicy.isFreeStrength(block) {
            return ATHLTHLocalization.choose(
                english: "Free strength training", norwegian: "Fri styrketrening"
            )
        }
        if let activityTitle = cardioPhaseTitle(block) { return activityTitle }
        // Recipes store the original exercise reference and title, not a
        // language-specific copy. Resolve the display name on every locale
        // change; do not rename the saved exercise or change its identity.
        if block.kind == .exercise, ATHLTHLocalization.isNorwegian {
            if let reviewed = NorwegianExerciseText.name(for: block.exerciseSlug),
               !reviewed.isEmpty {
                return reviewed
            }
            let key = block.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch key {
            case "knee armhevings", "knee push-up", "knee push-ups", "knee push up", "knee push ups":
                return "Armheving på knær"
            case "ball pike", "stability ball pike", "swiss ball pike":
                return "Pike med treningsball"
            case "hack knebøy", "hack squat":
                return "Hackknebøy"
            default:
                if block.exerciseSlug != nil {
                    return ATHLTHExerciseNameLocalization.norwegianName(for: block.title)
                }
            }
        }
        // Older imported/existing recipes can contain an English default,
        // even when the app is now displayed in Norwegian.
        switch block.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "running", "run", "free running", "fri løping":
            return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case "walking", "walk", "free walking", "fri gå", "gå":
            return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gå")
        case "rest", "recovery":
            return ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause")
        default:
            return block.title
        }
    }
}
