import Foundation
import Supabase

enum AIProgramGenerationMode: String, Codable, CaseIterable, Identifiable {
    case generate
    case complete

    var id: String { rawValue }

    var title: String {
        switch self {
        case .generate: return "Generate from Goals"
        case .complete: return "Complete Program"
        }
    }

    var actionTitle: String {
        switch self {
        case .generate: return "Generate Program"
        case .complete: return "Complete Program"
        }
    }
}

struct AIProgramGoalInput: Codable, Hashable {
    let id: UUID
    let title: String
    let category: String
    let deadline: String?
    let targetSummary: String?
    let whyItMatters: String?
    let notes: String?
    let milestones: [String]

    init(focus: TrainingFocus) {
        id = UUID()
        title = "Build a sustainable \(focus.title.lowercased()) routine"
        category = "generalFitness"
        deadline = nil
        targetSummary = nil
        whyItMatters = nil
        notes = "Use the confirmed experience, equipment and availability. No performance target has been selected."
        milestones = []
    }

    init(goal: ATHLTHGoal) {
        id = goal.id
        title = goal.title
        category = goal.category.rawValue
        deadline = goal.deadline.map {
            ISO8601DateFormatter().string(from: $0)
        }

        if let target = goal.target {
            var parts = [
                target.metric.rawValue,
                String(target.targetValue),
                target.unit
            ]
            if let activity = target.activity {
                parts.append(activity.rawValue)
            }
            if let exerciseName = target.exerciseName,
               !exerciseName.isEmpty {
                parts.append(exerciseName)
            }
            targetSummary = parts.joined(separator: " · ")
        } else {
            targetSummary = nil
        }

        whyItMatters = goal.whyItMatters
        notes = goal.notes
        milestones = goal.milestones.map {
            "\($0.title): \($0.targetDescription)"
        }
    }
}

/// The policy layer is deliberately independent of UI, network calls and
/// HealthKit. The planner, review and future Coach entry points can share
/// the same deterministic decisions. Defaults are conservative product
/// choices, not individualized medical prescriptions or research cutoffs.
enum ATHLTHUniversalCoachPolicy {
    static let evidenceVersion = "2026.12.v12"

    enum SessionIntensity: String, CaseIterable, Identifiable {
        case automatic, easy, moderate, demanding
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: ATHLTHLocalization.choose(english: "Coach chooses", norwegian: "Coach velger")
            case .easy: ATHLTHLocalization.choose(english: "Easy", norwegian: "Rolig")
            case .moderate: ATHLTHLocalization.choose(english: "Moderate", norwegian: "Moderat")
            case .demanding: ATHLTHLocalization.choose(english: "Demanding", norwegian: "Krevende")
            }
        }
        var effortCeiling: Int? {
            switch self { case .easy: 6; case .moderate: 7; case .automatic, .demanding: nil }
        }
        func endurance(_ selected: EndurancePreference, recovery: Bool) -> EndurancePreference {
            if recovery || self == .easy { return .easy }
            if self == .moderate { return .steady }
            if self == .demanding && selected == .automatic { return .intervals }
            return selected
        }
    }
    enum ExercisePreference: String, CaseIterable, Identifiable {
        case balanced, favorites, novel
        var id: String { rawValue }
        var title: String {
            switch self {
            case .balanced: ATHLTHLocalization.choose(english: "Mix", norwegian: "Kombiner begge")
            case .favorites: ATHLTHLocalization.choose(english: "Favorites", norwegian: "Prioriter favoritter")
            case .novel: ATHLTHLocalization.choose(english: "New exercises", norwegian: "Prioriter nye øvelser")
            }
        }
    }
    enum SessionVariation: String, CaseIterable, Identifiable {
        case automatic, progression, varied
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: ATHLTHLocalization.choose(english: "Coach chooses", norwegian: "Coach velger")
            case .progression: ATHLTHLocalization.choose(english: "Progression", norwegian: "Progresjon")
            case .varied: ATHLTHLocalization.choose(english: "Variation", norwegian: "Mer variasjon")
            }
        }
    }
    static func sessionMinuteCeiling(_ minutes: Int, flexible: Bool) -> Int {
        let bounded = min(180, max(5, minutes))
        return flexible ? min(180, bounded + min(5, max(1, bounded / 10))) : bounded
    }
    static func movementPreferenceBonus(favorite: Bool, familiar: Bool, preference: ExercisePreference, variation: SessionVariation, historyAvailable: Bool) -> Int {
        let favoriteScore = favorite ? (preference == .favorites ? 24 : preference == .balanced ? 8 : 0) : 0
        guard historyAvailable else { return favoriteScore }
        let familiarity = familiar ? (preference == .novel || variation == .varied ? -10 : variation == .progression ? 28 : 18) : 0
        return favoriteScore + familiarity
    }

    /// Shared coarse movement classification. Muscle metadata is a fallback,
    /// not proof of joint loading or a clinical biomechanical assessment.
    static func movementPattern(name: String, primaryMuscles: String) -> String {
        let name = ATHLTHExerciseReferenceResolver.key(name)
        let muscles = ATHLTHExerciseReferenceResolver.key(primaryMuscles)
        if ["squat", "leg press", "lunge", "split squat", "step up", "knebøy", "utfall"].contains(where: { name.contains($0) }) { return "knee" }
        if ["deadlift", "hip thrust", "glute bridge", "hip hinge", "leg curl", "markløft"].contains(where: { name.contains($0) }) { return "hip" }
        // A dead bug with a pulldown is still a core exercise, not a back pull.
        if ["plank", "crunch", "dead bug", "pallof", "bird dog", "sit up", "situp", "planke"].contains(where: { name.contains($0) }) { return "core" }
        if ["row", "pulldown", "pull up", "chin up", "nedtrekk", "roing"].contains(where: { name.contains($0) }) { return "pull" }
        if ["press", "push up", "pushup", "chest fly", "armheving"].contains(where: { name.contains($0) }) { return "push" }
        if muscles.contains("quadriceps") || muscles.contains("quads") { return "knee" }
        if muscles.contains("hamstring") || muscles.contains("glute") { return "hip" }
        if muscles.contains("back") || muscles.contains("latissimus") { return "pull" }
        if muscles.contains("chest") || muscles.contains("pector") || muscles.contains("shoulder") { return "push" }
        if muscles.contains("abdom") || muscles.contains("core") { return "core" }
        return "accessory"
    }

    static func movementPattern(_ entry: ExerciseLibraryEntry) -> String {
        movementPattern(name: entry.canonicalName, primaryMuscles: entry.exercise.primaryMuscles.joined(separator: " "))
    }

    /// Controlled resistance exercises are the default for a dedicated
    /// strength session. An explicitly requested movement can still be used.
    static func isControlledStrengthMovement(name: String, requestedGoal: String) -> Bool {
        let key = ATHLTHExerciseReferenceResolver.key(name)
        guard !key.isEmpty else { return false }
        let goal = ATHLTHExerciseReferenceResolver.key(requestedGoal)
        if goal.contains(key) { return true }
        return !["burpee", "length jump", "broad jump", "box jump", "jump squat",
                 "jumping lunge", "lengdehopp", "spensthopp", "half moon",
                 "halfmoon", "halvmåne", "halvmane", "yoga", "warrior pose",
                 "downward dog", "tree pose", "stretch", "uttøying", "uttoying",
                 "mobility", "jumping jack", "mountain climber"].contains { key.contains($0) }
    }

    /// Prefer recognizable, controlled work for each movement family over
    /// obscure variants. Other compatible library exercises remain eligible.
    static func singleStrengthPriority(name: String, primaryMuscles: String) -> Int {
        let key = ATHLTHExerciseReferenceResolver.key(name)
        let pattern = movementPattern(name: name, primaryMuscles: primaryMuscles)
        let foundations: [String: [String]] = [
            "knee": ["squat", "leg press", "split squat", "lunge", "knebøy", "kneb o y", "beinpress", "utfall"],
            "hip": ["deadlift", "hip thrust", "glute bridge", "leg curl", "markløft", "markloft", "hofteløft"],
            "push": ["bench press", "chest press", "shoulder press", "push up", "benkpress", "brystpress", "skulderpress", "armheving"],
            "pull": ["row", "lat pulldown", "pull up", "chin up", "nedtrekk", "roing"],
            "core": ["plank", "dead bug", "pallof", "crunch", "planke"]
        ]
        return foundations[pattern, default: []].contains(where: { key.contains($0) }) ? 1 : 0
    }

    /// Reviewed movement families are editorial programming metadata, not
    /// efficacy scores. Match permanent catalog identifiers, never localized
    /// display names or private exercises with coincidentally similar names.
    struct StrengthExerciseProfile: Equatable {
        let family: String
        let compound: Bool
        let evidenceID: String?

        /// Qualitative movement taxonomy for the reviewed catalog only.
        /// Not measured joint stress, muscle activation or injury risk.
        var jointActions: Set<String> {
            switch family {
            case "horizontal-push", "incline-push", "decline-push":
                return ["shoulder-horizontal-adduction", "elbow-extension"]
            case "chest-fly", "incline-fly": return ["shoulder-horizontal-adduction"]
            case "horizontal-pull": return ["shoulder-extension", "elbow-flexion", "scapular-retraction"]
            case "vertical-pull": return ["shoulder-adduction", "elbow-flexion"]
            case "vertical-push": return ["shoulder-elevation", "elbow-extension"]
            case "lateral-deltoid": return ["shoulder-abduction"]
            case "rear-deltoid": return ["shoulder-horizontal-abduction"]
            case "elbow-flexion", "elbow-flexion-shoulder-extended", "elbow-flexion-shoulder-flexed",
                 "pronated-elbow-flexion", "neutral-elbow-flexion": return ["elbow-flexion"]
            case "overhead-elbow-extension", "elbow-extension": return ["elbow-extension"]
            case "knee-squat", "unilateral-knee": return ["knee-extension", "hip-extension"]
            case "knee-extension": return ["knee-extension"]
            case "hip-hinge", "hip-extension": return ["hip-extension"]
            case "trunk-hip-extension": return ["hip-extension", "trunk-extension"]
            case "knee-flexion": return ["knee-flexion"]
            case "hip-abduction": return ["hip-abduction"]
            case "hip-adduction": return ["hip-adduction"]
            case "straight-knee-calf", "bent-knee-calf": return ["ankle-plantarflexion"]
            case "trunk-flexion": return ["trunk-flexion"]
            case "anti-extension": return ["resist-trunk-extension"]
            case "anti-rotation": return ["resist-trunk-rotation"]
            case "lateral-trunk-stability": return ["resist-lateral-trunk-flexion"]
            default: return []
            }
        }

        var positionEmphasis: String? {
            switch family {
            case "elbow-flexion-shoulder-extended": return "shoulder-extended"
            case "elbow-flexion-shoulder-flexed": return "shoulder-flexed"
            case "overhead-elbow-extension": return "overhead"
            case "straight-knee-calf": return "knee-extended"
            case "bent-knee-calf": return "knee-flexed"
            case "neutral-elbow-flexion": return "neutral-grip"
            case "pronated-elbow-flexion": return "pronated-grip"
            default: return nil
            }
        }
    }

    private static let strengthFamilies: [String: StrengthExerciseProfile] = {
        var result: [String: StrengthExerciseProfile] = [:]
        func add(_ family: String, _ compound: Bool, _ ids: [String], evidence: String? = nil) {
            for id in ids {
                result[id] = StrengthExerciseProfile(family: family, compound: compound, evidenceID: evidence)
            }
        }
        add("horizontal-push", true, ["bench-press", "db-bench-press", "dumbbell-bench-press", "chest-press-machine", "smith-machine-bench-press", "push-up", "wide-grip-bench-press", "wide-grip-push-ups", "single-arm-dumbbell-bench-press", "incline-push-ups"])
        add("incline-push", true, ["incline-bench-press", "incline-dumbbell-bench-press", "smith-machine-incline-bench-press", "incline-db-press", "incline-bench-ez-bar-press", "decline-push-up"])
        add("decline-push", true, ["decline-bench-press", "decline-bench-press-barbell", "decline-bench-press-ez-bar"])
        add("chest-fly", false, ["cable-fly", "pec-deck", "decline-db-fly"])
        add("incline-fly", false, ["incline-dumbbell-fly"])
        add("vertical-pull", true, ["lat-pulldown", "pull-up", "assisted-pull-ups", "neutral-grip-pull-ups", "wide-grip-pull-ups", "reverse-grip-lat-pulldown"])
        add("horizontal-pull", true, ["seated-cable-row", "chest-supported-row", "chest-supported-db-row", "chest-supported-machine-row", "seal-row", "barbell-row", "reverse-grip-bent-over-row", "t-bar-row", "single-arm-db-row", "single-arm-chest-supported-dumbbell-row", "wide-grip-seated-cable-row"])
        add("vertical-push", true, ["dumbbell-shoulder-press", "overhead-press", "seated-dumbbell-press", "arnold-press", "landmine-press", "single-arm-machine-shoulder-press"])
        add("lateral-deltoid", false, ["lateral-raise", "single-arm-plate-loaded-lateral-raise"])
        add("rear-deltoid", false, ["rear-delt-fly", "cable-reverse-fly", "face-pull"])
        add("elbow-flexion", false, ["barbell-curl", "dumbbell-curl"])
        // Different shoulder positions and resistance profiles are distinct
        // programming options, not proof of selective biceps-head isolation.
        add("elbow-flexion-shoulder-extended", false, ["bayesian-curl", "incline-db-curl"])
        add("elbow-flexion-shoulder-flexed", false, ["preacher-curl"])
        add("pronated-elbow-flexion", false, ["reverse-curl"])
        add("neutral-elbow-flexion", false, ["hammer-curl", "incline-hammer-curl", "single-arm-hammer-curl"])
        add("overhead-elbow-extension", false, ["overhead-triceps-extension", "overhead-tricep-extension", "barbell-overhead-extension", "single-arm-dumbbell-overhead-tricep-extension"])
        add("overhead-elbow-extension", false, ["cable-overhead-tricep-extension"], evidence: "overhead-triceps-2023")
        add("elbow-extension", false, ["triceps-pushdown", "tricep-pushdown", "single-arm-tricep-pushdown", "tricep-kickback"])
        add("knee-squat", true, ["back-squat", "front-squat", "belt-squat", "pendulum-squat", "safety-bar-squat", "leg-press", "goblet-squat", "hack-squat"])
        add("unilateral-knee", true, ["bulgarian-split-squat", "reverse-lunge", "walking-lunge", "step-up", "step-ups"])
        add("knee-extension", false, ["leg-extension"], evidence: "knee-extension-2026")
        add("hip-hinge", true, ["romanian-deadlift", "b-stance-barbell-deadlift", "deadlift"])
        add("trunk-hip-extension", true, ["back-extension", "reverse-hyperextension"])
        add("knee-flexion", false, ["lying-leg-curl", "nordic-hamstring-curl", "assisted-nordic-curl", "leg-curl"])
        add("knee-flexion", false, ["seated-leg-curl"], evidence: "seated-leg-curl-2021")
        add("hip-extension", true, ["hip-thrust"], evidence: "glute-hypertrophy-2025")
        add("hip-extension", true, ["smith-machine-hip-thrust", "dumbbell-hip-thrust", "glute-bridge"])
        add("hip-abduction", false, ["hip-abduction"])
        add("hip-adduction", false, ["hip-adduction"])
        add("straight-knee-calf", false, ["standing-calf-raise"], evidence: "standing-calf-2023")
        add("bent-knee-calf", false, ["seated-calf-raise", "bent-knee-calf-raise"])
        add("trunk-flexion", false, ["cable-crunch", "decline-crunch", "reverse-crunches", "hanging-leg-raise"])
        add("anti-extension", false, ["plank", "dead-bug", "ab-wheel-rollout"])
        add("anti-rotation", false, ["pallof-press"])
        add("lateral-trunk-stability", false, ["side-plank"])
        return result
    }()

    static func strengthProfile(sourceIdentifier: String?) -> StrengthExerciseProfile? {
        guard let id = sourceIdentifier?.lowercased() else { return nil }
        let slug = id.hasPrefix("athlth-native-") ? String(id.dropFirst("athlth-native-".count)) : id
        return strengthFamilies[slug]
    }

    static func strengthProfile(_ entry: ExerciseLibraryEntry) -> StrengthExerciseProfile? {
        guard entry.source != .custom else { return nil }
        return strengthProfile(sourceIdentifier: entry.sourceIdentifier)
    }

    static func favoriteBonus(id: UUID, favorites: Set<UUID>) -> Int {
        favorites.contains(id) ? 10 : 0
    }

    /// Soft preferences never expand the eligibility allow-list.
    static func favoriteExerciseIDs(_ itemIDs: [String]) -> Set<UUID> {
        Set(itemIDs.compactMap { UUID(uuidString: $0) })
    }

    /// The same final gate for all newly authored recipes. Do not impose
    /// arbitrary physiological thresholds or reject deliberate group repeats.
    static func passesRecipeQualityGate(_ workout: PlannedSession, libraryIDs: Set<UUID>,
                                       maximumMinutes: Int?) -> Bool {
        let blocks = workout.resolvedWorkoutBlocks
        guard !blocks.isEmpty, !blocks.exceedsExecutionLimit,
              ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(workout, ids: libraryIDs),
              ATHLTHPlanDraftValidator.nativeBlockIssues(blocks).isEmpty,
              ATHLTHPlanDraftValidator.timedGroupIssues(blocks).isEmpty else { return false }
        if let maximumMinutes {
            guard let estimate = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks,
                defaultActivity: workout.kind == .walking ? .walking : .running),
                maximumMinutes > 0, estimate.isFinite, estimate > 0,
                estimate <= Double(maximumMinutes) * 60 else { return false }
        }
        return true
    }

    /// Shared deterministic preference between already validated strength
    /// recipes. This is an editorial comparison, not a physiological score.
    /// Count warm-up separately and never reward artificial rest or extra
    /// work simply for its duration.
    static func strengthRecipePreference(_ workout: PlannedSession,
        dose: ATHLTHCoachStrengthComparableHistory.MuscleDose,
        successfulKeys: Set<String>) -> Int {
        guard workout.kind == .strength else { return 0 }
        let blocks = workout.resolvedWorkoutBlocks
        let working = blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        let snapshots = working.compactMap(\.exerciseSnapshot)
        let primary = Set(snapshots.flatMap { ATHLTHCoachStrengthComparableHistory.doseMuscleKeys($0.primaryMuscles) })
        let secondary = Set(snapshots.flatMap { ATHLTHCoachStrengthComparableHistory.doseMuscleKeys($0.secondaryMuscles ?? []) })
        let success = Set(snapshots.compactMap { ATHLTHCoachStrengthComparableHistory.identityKey(for: $0) })
            .intersection(successfulKeys).count
        let doseCost = dose.penalty(primary: primary, secondary: secondary)
        // Penalize excessive repeats of the same catalog movement in an
        // ordinary recipe; grouped/timed methods intentionally repeat.
        let conventional = working.filter { $0.groupID == nil && $0.groupKind == nil && ($0.setCount ?? 1) > 1 }
        let keys = conventional.compactMap { block in
            block.exerciseSnapshot.flatMap { ATHLTHCoachStrengthComparableHistory.identityKey(for: $0) }
        }
        let repeats = max(0, keys.count - Set(keys).count)
        return min(12, success * 4) - doseCost - min(12, repeats * 3)
    }

    /// Exact primary muscle match and family similarity are preferable to
    /// unrelated exercises that merely share one secondary muscle.
    static func substitutionScore(original: ExerciseLibraryEntry, candidate: ExerciseLibraryEntry,
                                  favoriteIDs: Set<UUID>) -> Int {
        let primary = Set(original.exercise.primaryMuscles.map(ATHLTHExerciseReferenceResolver.key))
        let candidatePrimary = Set(candidate.exercise.primaryMuscles.map(ATHLTHExerciseReferenceResolver.key))
        guard !primary.isEmpty, !primary.isDisjoint(with: candidatePrimary) else { return -100 }
        let sameFamily = strengthProfile(original).flatMap { originalProfile in
            strengthProfile(candidate).map { $0.family == originalProfile.family }
        } ?? false
        return (sameFamily ? 50 : 0) + (primary == candidatePrimary ? 25 : 0)
            + primary.intersection(candidatePrimary).count * 5
            + favoriteBonus(id: candidate.id, favorites: favoriteIDs)
    }

    /// Qualitative emphasis hints, not measured activation or isolation.
    /// Do not synthesize regional metadata for unreviewed catalog IDs.
    static func regionalEmphasis(sourceIdentifier: String?) -> Set<String> {
        guard let family = strengthProfile(sourceIdentifier: sourceIdentifier)?.family else { return [] }
        switch family {
        case "incline-push", "incline-fly": return ["clavicular-pectoralis"]
        case "horizontal-push", "decline-push", "chest-fly": return ["pectoralis"]
        case "vertical-pull": return ["latissimus"]
        case "horizontal-pull": return ["upper-back"]
        case "vertical-push": return ["anterior-deltoid"]
        case "lateral-deltoid": return ["lateral-deltoid"]
        case "rear-deltoid": return ["posterior-deltoid"]
        case "overhead-elbow-extension": return ["triceps-long-head"]
        case "knee-extension": return ["quadriceps", "rectus-femoris"]
        case "knee-squat", "unilateral-knee": return ["quadriceps", "gluteus-maximus"]
        case "knee-flexion", "hip-hinge": return ["hamstrings"]
        case "hip-extension": return ["gluteus-maximus"]
        case "hip-abduction": return ["hip-abductors"]
        case "hip-adduction": return ["hip-adductors"]
        case "straight-knee-calf": return ["gastrocnemius", "soleus"]
        case "bent-knee-calf": return ["soleus"]
        default: return []
        }
    }

    static func regionalEmphasis(_ entry: ExerciseLibraryEntry) -> Set<String> {
        guard entry.source != .custom else { return [] }
        return regionalEmphasis(sourceIdentifier: entry.sourceIdentifier)
    }

    static func regionalGoalBonus(_ goal: String, entry: ExerciseLibraryEntry) -> Int {
        let query = goal.lowercased()
        let aliases: [String: [String]] = [
            "clavicular-pectoralis": ["upper chest", "øvre bryst"],
            "latissimus": ["lats", "latissimus", "brede rygg"],
            "upper-back": ["upper back", "øvre rygg"],
            "anterior-deltoid": ["front delt", "fremre skulder"],
            "lateral-deltoid": ["side delt", "side shoulder", "midtre skulder", "side skulder"],
            "posterior-deltoid": ["rear delt", "bakre skulder"],
            "triceps-long-head": ["long head of triceps", "triceps lange hode", "lange tricepshodet"],
            "rectus-femoris": ["rectus femoris"],
            "hamstrings": ["hamstrings", "bakside lår"],
            "gluteus-maximus": ["gluteus maximus"],
            "hip-abductors": ["hip abductors", "hofteabduktorer", "side sete"],
            "hip-adductors": ["hip adductors", "innside lår"],
            "gastrocnemius": ["gastrocnemius"],
            "soleus": ["soleus"]
        ]
        return regionalEmphasis(entry).contains { region in
            aliases[region, default: []].contains { query.contains($0) }
        } ? 12 : 0
    }

    static func strengthFamily(_ entry: ExerciseLibraryEntry) -> String {
        if let profile = strengthProfile(entry) { return profile.family }
        // Unknown catalog entries remain usable; coarse pattern diversity
        // is only a fallback and does not establish anatomical equivalence.
        return movementPattern(entry)
    }

    static func compoundStrengthMovement(_ entry: ExerciseLibraryEntry) -> Bool {
        strengthProfile(entry)?.compound ?? ["knee", "hip", "push", "pull"].contains(movementPattern(entry))
    }

    /// Both strength composers use the same ordering. Explicit priority
    /// first, then foundational movements, with complementary patterns
    /// interleaved when available. Never infer safe load from exercise name.
    static func strengthOrder(patterns: [String], compound: [Bool], priority: Set<Int>) -> [Int] {
        guard patterns.count == compound.count else { return Array(patterns.indices) }
        var remaining = Array(patterns.indices)
        var result: [Int] = []
        while !remaining.isEmpty {
            let tier = remaining.map { priority.contains($0) ? 0 : compound[$0] ? 1 : 2 }.min() ?? 2
            let eligible = remaining.filter { (priority.contains($0) ? 0 : compound[$0] ? 1 : 2) == tier }
            guard let first = eligible.first else { break }
            let lastPattern = result.last.map { patterns[$0] }
            let opposite = lastPattern == "push" ? "pull" : lastPattern == "pull" ? "push" : nil
            let next = tier == 1 ? eligible.first(where: { patterns[$0] == opposite }) ?? first : first
            result.append(next)
            remaining.removeAll { $0 == next }
        }
        return result
    }

    static func strengthOrder(_ entries: [ExerciseLibraryEntry], priorityNames: [String]) -> [ExerciseLibraryEntry] {
        let names = priorityNames.map(ATHLTHExerciseReferenceResolver.key)
        let priority = Set(entries.indices.filter { index in
            let name = ATHLTHExerciseReferenceResolver.key(entries[index].canonicalName)
            return name.count > 3 && names.contains(where: { $0.contains(name) })
        })
        return strengthOrder(patterns: entries.map(movementPattern),
            compound: entries.map(compoundStrengthMovement), priority: priority).map { entries[$0] }
    }

    static func strengthEvidenceBonus(sourceIdentifier: String?, intent: StrengthIntent) -> Int {
        guard intent == .hypertrophy, strengthProfile(sourceIdentifier: sourceIdentifier)?.evidenceID != nil else { return 0 }
        return 6 // small preference, not an estimate of effect size
    }

    @MainActor
    static func exerciseSuitability(_ entry: ExerciseLibraryEntry, intent: StrengthIntent) -> Int {
        let uses = Set(ExerciseLibraryStore.exerciseUseCases(entry))
        let category = entry.category?.lowercased() ?? ""
        var score = strengthProfile(entry) == nil ? 0 : 12
        if uses.contains("strength") || category == "strength" { score += 8 }
        switch intent {
        case .hypertrophy:
            if uses.contains("hypertrophy") { score += 8 }
            if entry.source != .custom {
                score += strengthEvidenceBonus(sourceIdentifier: entry.sourceIdentifier, intent: intent)
            }
        case .maximalStrength:
            if compoundStrengthMovement(entry) { score += 10 }
        case .general: break
        }
        if ["mobility", "stretch", "stretching", "yoga", "cardio", "plyometric", "plyometrics"].contains(category) { score -= 24 }
        if entry.difficulty?.lowercased() == "advanced" { score -= 8 }
        return score
    }

    @MainActor
    static func suitableTraditionalStrength(_ entry: ExerciseLibraryEntry, requestedGoal: String) -> Bool {
        let name = ATHLTHExerciseReferenceResolver.key(entry.canonicalName)
        let goal = ATHLTHExerciseReferenceResolver.key(requestedGoal)
        if !name.isEmpty && goal.contains(name) { return true }
        let category = entry.category?.lowercased() ?? ""
        guard !["mobility", "stretch", "stretching", "yoga", "cardio", "plyometric", "plyometrics"].contains(category) else { return false }
        return isControlledStrengthMovement(name: entry.canonicalName, requestedGoal: requestedGoal)
    }

    /// Insert preparation only into the actual executable recipe and only
    /// within the requested time. Never replace work or shorten set rest.
    /// The single-session target is not the weekly plan's fixed exercise count.
    /// Longer full-body sessions can cover more patterns. Focused sessions
    /// have a lower ceiling to avoid multiplying work for the same muscle.
    static func singleSessionStrengthExerciseCount(minutes: Int, fullBody: Bool,
                                                    broadFocus: Bool, available: Int) -> Int {
        let desired = minutes >= 45
            ? min(fullBody ? 7 : broadFocus ? 6 : 5, max(4, (minutes + 7) / 8))
            : min(5, max(2, minutes / 10))
        return min(desired, available)
    }

    /// Fit a conventional single-session recipe against the same duration
    /// estimator the universal player uses. Prefer complete 2–3-set
    /// prescriptions to rejecting a long candidate or returning one set.
    /// Never increase RPE, weight, rest or the selected muscle/equipment pool.
    static func fitSingleStrengthWork(_ source: [WorkoutTemplateBlock], minutes: Int,
                                      reserveSeconds: Int, allowThirdSet: Bool) -> [WorkoutTemplateBlock] {
        guard !source.isEmpty, source.allSatisfy({ $0.groupID == nil &&
            ($0.kind == .exercise || $0.kind == .rest) &&
            $0.individualSetTargets?.isEmpty != false }) else { return source }
        let budget = Double(max(0, minutes * 60 - reserveSeconds))
        var result = source
        func changeSets(_ index: Int, to count: Int) {
            let prior = result[index].setCount ?? 1
            guard prior != count else { return }
            result[index].setCount = count
            // A suggested load was calculated for a different set count.
            // Preserve intensity but ask the athlete to choose the load.
            result[index].targetWeightKilograms = nil
        }
        func estimate() -> Double {
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: result) ?? .infinity
        }
        func totalWorkingSets() -> Int {
            result.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
                .reduce(0) { $0 + ($1.setCount ?? 1) }
        }
        if estimate() > budget || totalWorkingSets() > 18 {
            for index in result.indices.reversed() where result[index].kind == .exercise &&
                (result[index].setCount ?? 1) > 2 {
                changeSets(index, to: 2)
                if estimate() <= budget && totalWorkingSets() <= 18 { break }
            }
        }
        while (estimate() > budget || totalWorkingSets() > 18), result.filter({ $0.kind == .exercise }).count > 2 {
            guard let last = result.lastIndex(where: { $0.kind == .exercise }) else { break }
            result.removeSubrange(last..<result.endIndex)
            while result.last?.kind == .rest { result.removeLast() }
        }
        guard estimate() <= budget, totalWorkingSets() <= 18 else { return [] }
        if allowThirdSet, minutes >= 45 {
            // Bounded dose, no filler or automatic fourth/fifth sets.
            // Keep a complete session <= 18 conventional working sets.
            for index in result.indices where result[index].kind == .exercise &&
                result[index].resolvedPhase == .main && result[index].setCount == 2 {
                guard totalWorkingSets() < 18 else { break }
                let previous = result[index]
                changeSets(index, to: 3)
                if estimate() > budget { result[index] = previous }
            }
        }
        return result.enumerated().map { ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1) }
    }

    /// Standard working sets in a single Coach session. ACSM (2026) advises
    /// 2–3 sets per exercise for strength and reviews favour multiple sets
    /// over one, so three is the default and two is kept for easy days.
    static let standardCoachSets = 3

    /// Fit one conventional session to its time without thinning it out.
    /// Fewer complete exercises come before fewer sets, and every exercise
    /// keeps the same number of sets. At most 18 working sets in total.
    static func fitCoachStrength(_ source: [WorkoutTemplateBlock], budgetSeconds: Double,
                                 shortensRest: Bool, keeping required: Set<UUID> = []) -> [WorkoutTemplateBlock] {
        func isWork(_ block: WorkoutTemplateBlock) -> Bool {
            block.kind == .exercise && block.resolvedPhase == .main
        }
        func fits(_ blocks: [WorkoutTemplateBlock]) -> Bool {
            let sets = blocks.filter(isWork).reduce(0) { $0 + ($1.setCount ?? 1) }
            guard sets <= 18, let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) else { return false }
            return seconds <= budgetSeconds
        }
        var result = source
        if !fits(result) && shortensRest {
            for index in result.indices {
                if let rest = result[index].restBetweenSetsSeconds { result[index].restBetweenSetsSeconds = min(rest, 90) }
                if result[index].kind == .rest, let rest = result[index].durationSeconds {
                    result[index].durationSeconds = min(rest, 90)
                }
            }
        }
        while !fits(result), result.filter(isWork).count > 2,
              let last = result.lastIndex(where: { block in
                  isWork(block) && !(block.exerciseID.map { required.contains($0) } ?? false)
              }) {
            result.remove(at: last)
            // Remove the recovery that belonged to it, never leaving a
            // pause first, last or twice in a row.
            if last < result.count, result[last].kind == .rest {
                result.remove(at: last)
            } else if last > 0, result[last - 1].kind == .rest {
                result.remove(at: last - 1)
            }
        }
        if !fits(result) {
            for index in result.indices where isWork(result[index]) && (result[index].setCount ?? 1) > 2 {
                result[index].setCount = 2
                // A suggested load belonged to another number of sets.
                result[index].targetWeightKilograms = nil
            }
        }
        guard fits(result) else { return [] }
        return result.enumerated().map { ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1) }
    }

    /// Keep working-set rest and RPE intact. Allocate a real preparation and
    /// easy finish for longer workouts; do not manufacture extra heavy sets
    /// or fill the remaining time with arbitrary pauses.
    static func fitLongStrengthSession(_ source: [WorkoutTemplateBlock], minutes: Int,
                                      fullBody: Bool) -> [WorkoutTemplateBlock] {
        let budget = Double(minutes * 60)
        var work = source
        while work.filter({ $0.kind == .exercise }).count > 2,
              let elapsed = ATHLTHWorkoutDurationEstimator.previewSeconds(for: work),
              elapsed > budget - 300 {
            guard let last = work.lastIndex(where: { $0.kind == .exercise }) else { break }
            work.removeSubrange(last..<work.endIndex)
            while work.last?.kind == .rest { work.removeLast() }
        }
        guard let elapsed = ATHLTHWorkoutDurationEstimator.previewSeconds(for: work),
              elapsed <= budget else { return [] }
        var result = traditionalStrengthPreparation(work, minutes: minutes)
        // Extend the actual preparation only to a meaningful upper bound.
        if let index = result.firstIndex(where: { $0.resolvedPhase == .warmup && $0.kind == .note }),
           let seconds = result[index].durationSeconds {
            let extra = min(240, max(0, floor((budget - elapsed - seconds - 180) / 30) * 30))
            result[index].durationSeconds = seconds + extra
        }
        if let used = ATHLTHWorkoutDurationEstimator.previewSeconds(for: result) {
            let remaining = floor((budget - used) / 30) * 30
            // Easy movement is a real, explicitly labelled closing phase.
            // A full-body session may include up to ten minutes of easy
            // conditioning; a focused session only a short cooldown.
            let finish = min(fullBody ? 600 : 300, remaining)
            if finish >= 120 {
                result.append(WorkoutTemplateBlock(sequence: result.count + 1, kind: .note,
                    title: ATHLTHLocalization.choose(english: "Easy cooldown and movement", norwegian: "Rolig nedtrapping og bevegelse"),
                    exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                    durationSeconds: finish, targetWeightKilograms: nil, loadNote: nil,
                    notes: ATHLTHLocalization.choose(english: "Walk comfortably and gradually lower effort. Skip if you need rest.",
                        norwegian: "Gå i behagelig tempo og senk intensiteten gradvis. Hopp over ved behov for hvile."),
                    phase: .cooldown))
            }
        }
        return result.enumerated().map { ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1) }
    }

    static func traditionalStrengthPreparation(_ blocks: [WorkoutTemplateBlock], minutes: Int) -> [WorkoutTemplateBlock] {
        guard !blocks.isEmpty, !blocks.contains(where: { $0.resolvedPhase == .warmup }),
              blocks.contains(where: { $0.kind == .exercise }),
              let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks),
              seconds.isFinite else { return blocks }
        let remaining = Double(minutes * 60) - seconds
        guard remaining >= 60 else { return blocks }
        let preparation = min(minutes >= 45 ? 300 : 240, floor(remaining / 30) * 30)
        let patterns = Set(blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }.map {
            movementPattern(name: $0.title, primaryMuscles: $0.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? "")
        })
        let warmupNotes: String
        if patterns.contains("push") && patterns.contains("pull") {
            warmupNotes = ATHLTHLocalization.choose(
                english: "Begin with easy rowing if an ergometer is available, or easy walking and dynamic shoulder movements. Keep effort low; do not fatigue your shoulders or back before working sets.",
                norwegian: "Start med rolig roing hvis romaskin er tilgjengelig, eller rolig gange og dynamiske skulderbevegelser. Hold intensiteten lav; ikke slit ut skuldre eller rygg før arbeidssettene.")
        } else if patterns.contains("knee") || patterns.contains("hip") {
            warmupNotes = ATHLTHLocalization.choose(
                english: "Start with easy walking and controlled hip, knee and ankle movements. Increase effort gradually.",
                norwegian: "Start med rolig gange og kontrollerte bevegelser i hofte, kne og ankel. Øk intensiteten gradvis.")
        } else {
            warmupNotes = ATHLTHLocalization.choose(
                english: "Choose easy walking, rowing or dynamic movements appropriate to today's exercises. Use a light band only if available.",
                norwegian: "Velg rolig gange, roing eller dynamiske bevegelser tilpasset dagens øvelser. Bruk lett strikk hvis tilgjengelig.")
        }
        let warmup = WorkoutTemplateBlock(sequence: 1, kind: .note,
            title: ATHLTHLocalization.choose(english: "General warm-up", norwegian: "Generell oppvarming"),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: preparation,
            targetWeightKilograms: nil, loadNote: nil,
            notes: warmupNotes, phase: .warmup)
        return ([warmup] + blocks).enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
        }
    }

    /// Explicit warm-up must exist in the actual recipe, inside the time budget.
    /// Existing preparation is retained; never shorten strength rest or hard intervals.
    static func explicitSingleWorkoutWarmup(_ blocks: [WorkoutTemplateBlock], kind: WorkoutKind,
                                           maximumMinutes: Int?) -> [WorkoutTemplateBlock]? {
        guard !blocks.isEmpty else { return nil }
        if blocks.contains(where: { $0.resolvedPhase == .warmup }) { return blocks }
        guard let elapsed = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks,
            defaultActivity: kind == .walking ? .walking : .running) else { return nil }
        var result = blocks
        let available = maximumMinutes.map { max(0, Double($0 * 60) - elapsed) } ?? 240
        var seconds = min(240, floor(available / 30) * 30)
        if kind == .running || kind == .walking {
            // Reallocate easy continuous activity if the full budget is already used.
            if seconds < 60, let index = result.firstIndex(where: {
                $0.resolvedPhase == .main && $0.kind == .run && $0.groupID == nil &&
                $0.distanceMeters == nil && ($0.targetEffortRPE ?? 3) <= 3 && ($0.durationSeconds ?? 0) >= 180
            }) {
                seconds = min(180, (result[index].durationSeconds ?? 0) - 60)
                result[index].durationSeconds = (result[index].durationSeconds ?? 0) - seconds
            }
            guard seconds >= 60 else { return nil }
            var warmup = WorkoutTemplateBlock(sequence: 1, kind: .run,
                title: ATHLTHLocalization.choose(english: "Easy warm-up", norwegian: "Rolig oppvarming"),
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: seconds,
                targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
            warmup.cardioActivity = .walking
            warmup.targetEffortRPE = 2
            warmup.isIndoor = result.first(where: { $0.kind == .run })?.isIndoor
            result.insert(warmup, at: 0)
        } else {
            guard seconds >= 60 else { return nil }
            let warmup = WorkoutTemplateBlock(sequence: 1, kind: .note,
                title: ATHLTHLocalization.choose(english: "General warm-up", norwegian: "Generell oppvarming"),
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: seconds,
                targetWeightKilograms: nil, loadNote: nil,
                notes: ATHLTHLocalization.choose(english: "Choose easy walking, rowing, jogging, dynamic movement or a light resistance band as available. Gradually prepare today's muscle groups.", norwegian: "Velg rolig gange, roing, jogging, dynamiske bevegelser eller lett strikk etter tilgjengelig utstyr. Forbered dagens muskelgrupper gradvis."), phase: .warmup)
            result.insert(warmup, at: 0)
        }
        return result.enumerated().map { ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1) }
    }

    /// Newly composed conventional exercises have a uniform prescription.
    /// Keep their working sets on one parent block, not a series of separate
    /// exercise cards. Existing individually authored targets use the normal bridge.
    static func uniformStrengthBlocks(_ exercises: [PlannedExercise]) -> [WorkoutTemplateBlock] {
        var blocks: [WorkoutTemplateBlock] = []
        for (index, exercise) in exercises.enumerated() {
            var block = WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .exercise,
                title: exercise.embeddedExercise.name, exerciseSlug: nil,
                distanceMeters: nil, repetitions: exercise.reps, durationSeconds: nil,
                targetWeightKilograms: exercise.targetWeightKilograms, loadNote: nil,
                notes: exercise.notes, phase: .main)
            block.exerciseID = exercise.exerciseID
            block.exerciseSnapshot = exercise.embeddedExercise
            block.setCount = exercise.sets
            block.restBetweenSetsSeconds = exercise.sets > 1 ? Double(exercise.restSeconds ?? 60) : nil
            block.targetEffortRPE = exercise.targetRPE.flatMap {
                $0.isFinite && (1...10).contains($0) ? Int($0.rounded()) : nil
            }
            blocks.append(block)
            // Recovery between movements is an explicit step. Reuse the
            // exercise's recovery target; never add a final trailing pause.
            if index < exercises.count - 1, let rest = exercise.restSeconds, rest > 0 {
                blocks.append(WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .rest,
                    title: ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"),
                    exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                    durationSeconds: Double(rest), targetWeightKilograms: nil, loadNote: nil,
                    notes: nil, phase: .recovery))
            }
        }
        return blocks
    }

    /// Remove a whole optional phase, including its associated recoveries,
    /// but never split a format spanning phases or strip main-set rest.
    static func removingOptionalPhase(_ phase: WorkoutPhaseKind, from blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        let sections = ATHLTHWorkoutPhaseOutline.sections(for: blocks)
        let removedIndices = Set(sections.filter { $0.phase == phase }.flatMap(\.indices))
        let preservedGroups = Set(blocks.enumerated().compactMap { index, block in
            removedIndices.contains(index) ? nil : block.groupID
        })
        return blocks.enumerated().filter { index, block in
            !removedIndices.contains(index) || block.groupID.map { preservedGroups.contains($0) } == true
        }.enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered($0.element.element, sequence: $0.offset + 1)
        }
    }

    /// Single-session choice is enforced on the executable timeline before ranking.
    /// For conventional strength, preserve general warm-up and place optional
    /// light practice directly before the corresponding main exercise.
    static func singleWorkoutPreparation(_ blocks: [WorkoutTemplateBlock], kind: WorkoutKind,
                                         include: Bool, skip: Bool,
                                         maximumMinutes: Int?) -> [WorkoutTemplateBlock]? {
        guard !blocks.isEmpty else { return nil }
        if skip {
            let remaining = removingOptionalPhase(.warmup, from: blocks)
            guard !remaining.contains(where: { $0.resolvedPhase == .warmup }),
                  remaining.contains(where: { $0.resolvedPhase == .main && ($0.kind == .exercise || $0.kind == .run) }) else { return nil }
            return remaining.enumerated().map {
                ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
            }
        }
        guard kind == .strength else {
            return include ? explicitSingleWorkoutWarmup(blocks, kind: kind, maximumMinutes: maximumMinutes) : blocks
        }
        let hasWarmup = blocks.contains { $0.resolvedPhase == .warmup }
        var result = blocks
        if include && !hasWarmup {
            guard let prepared = explicitSingleWorkoutWarmup(result, kind: kind, maximumMinutes: maximumMinutes) else { return nil }
            result = prepared
        }
        // Preserve an explicitly authored library warm-up or grouped format.
        // Coach-built general preparation has no exercise-specific targets yet.
        let hasSpecificPreparation = result.contains {
            $0.resolvedPhase == .warmup && $0.kind == .exercise
        }
        let hasGeneralPreparation = result.contains {
            $0.resolvedPhase == .warmup && ($0.kind == .note || $0.kind == .run)
        }
        if hasGeneralPreparation && !hasSpecificPreparation {
            var seen = Set<UUID>()
            let sources = result.indices.filter { index in
                let block = result[index]
                guard block.resolvedPhase == .main, block.kind == .exercise,
                      block.groupID == nil, block.individualSetTargets?.isEmpty != false,
                      block.durationSeconds == nil, let id = block.exerciseID,
                      block.exerciseSnapshot != nil, (block.repetitions ?? 0) > 0,
                      (block.targetEffortRPE ?? 6) >= 6 else { return false }
                return seen.insert(id).inserted
            }
            func practice(_ source: WorkoutTemplateBlock, sets: Int) -> WorkoutTemplateBlock {
                var block = WorkoutTemplateBlock(sequence: 1, kind: .exercise,
                    title: source.title, exerciseSlug: source.exerciseSlug,
                    distanceMeters: nil, repetitions: 8, durationSeconds: nil,
                    targetWeightKilograms: nil, loadNote: nil,
                    notes: ATHLTHLocalization.choose(english: "Start light and increase gradually if another warm-up set is prescribed; stay well short of fatigue. Rest as needed before working sets.", norwegian: "Start lett og øk gradvis dersom flere oppvarmingssett er planlagt. Unngå utmattelse, og ta nødvendig pause før arbeidssettene."),
                    phase: .warmup)
                block.exerciseID = source.exerciseID
                block.exerciseSnapshot = source.exerciseSnapshot
                block.targetEffortRPE = 3
                block.setCount = sets
                block.restBetweenSetsSeconds = sets > 1 ? 45 : nil
                return block
            }
            func fits(_ candidate: [WorkoutTemplateBlock]) -> Bool {
                guard let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: candidate) else { return false }
                return maximumMinutes.map { seconds <= Double($0 * 60) } ?? true
            }
            let mainSeconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: result) ?? 0
            let limit = (maximumMinutes ?? 0) >= 45 ? 3 :
                (mainSeconds >= 15 * 60 || (maximumMinutes ?? 0) >= 20) ? 2 : 1
            // Track inserted rows so the original work order is retained.
            // Prioritize the first movement if the budget can only fit one.
            var inserted = 0
            for index in sources where inserted < limit {
                let position = index + inserted
                let source = result[position]
                let earlierWork = Array(result.prefix(position))
                let alreadyPrepared = sharesRecentPreparation(source, earlier: earlierWork)
                // Related movements can still need their own technique set.
                // Only reduce the extra ramp-up set, not all preparation.
                var candidate = result
                candidate.insert(practice(source, sets: 1), at: position)
                guard fits(candidate) else { continue }
                let effort = source.targetEffortRPE ?? 0
                if effort >= 9 || (!alreadyPrepared && (effort >= 8 ||
                    (inserted == 0 && effort >= 7 && (maximumMinutes ?? 0) >= 45))) {
                    var extended = candidate
                    extended[position] = practice(source, sets: 2)
                    if fits(extended) { candidate = extended }
                }
                result = candidate
                inserted += 1
            }
        }
        guard let duration = ATHLTHWorkoutDurationEstimator.previewSeconds(for: result),
              maximumMinutes.map({ duration <= Double($0 * 60) }) ?? true else { return nil }
        return result.enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
        }
    }

    /// Related, reviewed joint actions and overlapping primary muscles are
    /// conservative evidence of prior *planned* preparation, not measured
    /// tissue temperature or proof of readiness. Unknown metadata is neutral.
    static func sharesRecentPreparation(_ source: WorkoutTemplateBlock,
                                       earlier: [WorkoutTemplateBlock]) -> Bool {
        guard source.kind == .exercise, source.resolvedPhase == .main,
              let profile = strengthProfile(sourceIdentifier: source.exerciseSlug),
              !profile.jointActions.isEmpty, let snapshot = source.exerciseSnapshot else { return false }
        let muscles = ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(snapshot.primaryMuscles)
        guard !muscles.isEmpty else { return false }
        let previous = earlier.filter { $0.resolvedPhase == .main && $0.kind == .exercise }.suffix(2)
        return previous.contains { block in
            guard block.groupID == nil, block.durationSeconds == nil,
                  (block.repetitions ?? 0) > 0,
                  let earlierProfile = strengthProfile(sourceIdentifier: block.exerciseSlug),
                  earlierProfile.jointActions == profile.jointActions,
                  let earlierSnapshot = block.exerciseSnapshot else { return false }
            let earlierMuscles = ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(earlierSnapshot.primaryMuscles)
            return !muscles.isDisjoint(with: earlierMuscles)
        }
    }

    /// Shorten only a Coach-authored general timed preparation after an
    /// explicitly scheduled easy cardio segment. Keep local mobility and
    /// every specific exercise ramp-up; never change the main prescription.
    static func preparationAfterEasyCardio(_ blocks: [WorkoutTemplateBlock],
                                          cardio: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        guard !cardio.isEmpty,
              cardio.allSatisfy({ $0.kind == .run && $0.groupID == nil &&
                  ($0.targetEffortRPE ?? 0) >= 1 && ($0.targetEffortRPE ?? 0) <= 3 &&
                  $0.durationSeconds.map { $0.isFinite && $0 > 0 } == true }),
              cardio.reduce(0.0, { $0 + ($1.durationSeconds ?? 0) }) >= 360,
              let first = blocks.first,
              first.resolvedPhase == .warmup,
              ATHLTHFreeStrengthRecipePolicy.isFreeStrength(first),
              first.groupID == nil, (first.setCount ?? 1) == 1,
              first.targetEffortRPE == 2, let duration = first.durationSeconds,
              duration.isFinite, duration > 120 else { return blocks }
        var result = blocks
        result[0].durationSeconds = max(120, duration - 120)
        return result
    }

    /// Materialize general timed preparation only after exercise-specific
    /// practice has been placed. Preserve the exact clock and working sets.
    /// The caller supplies an equipment- and permission-filtered library.
    static func executableGeneralStrengthPreparation(_ blocks: [WorkoutTemplateBlock],
        library: [ExerciseLibraryEntry], rowingAvailable: Bool, history: [StrengthWorkoutLog] = []) -> [WorkoutTemplateBlock] {
        let main = blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        guard !main.isEmpty else { return blocks }
        let workingIDs = Set(main.compactMap(\.exerciseID))
        let patterns = Set(main.map {
            movementPattern(name: $0.title, primaryMuscles: $0.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? "")
        })
        let pool = library.filter {
            $0.exercise.origin == .publicCatalog && $0.exercise.sharedSourceExerciseID == nil &&
                !workingIDs.contains($0.id) && $0.difficulty?.lowercased() != "advanced"
        }
        let free = pool.first { $0.sourceIdentifier == ATHLTHFreeStrengthRecipePolicy.sourceSlug }
        // Unlike accessory movement choices, rowing may deliberately appear
        // in both phases using the same identity with distinct prescriptions.
        let rower = rowingAvailable ? ATHLTHExerciseReferenceResolver.rowingMachine(in: library.filter {
            $0.exercise.origin == .publicCatalog && $0.exercise.sharedSourceExerciseID == nil
        }) : nil
        // Only use exact reviewed names from the actual eligible library.
        // A strength rowing movement is never a substitute for an ergometer.
        let upper = patterns.contains("push") || patterns.contains("pull")
        let lower = patterns.contains("knee") || patterns.contains("hip")
        let upperNames = ["arm circles", "shoulder circles", "thoracic rotation",
                          "standing arm circles", "band pull apart", "band pull aparts"]
        let lowerNames = ["leg swings", "standing leg swings", "hip circles", "ankle circles",
                          "hip rotations", "bodyweight squat", "bodyweight squats"]
        let coreNames = ["cat cow", "cat cow stretch", "bird dog", "dead bug"]
        let names = upper && !lower ? upperNames + coreNames :
            lower ? lowerNames + coreNames : coreNames + upperNames
        let movement = names.lazy.compactMap { name in
            pool.first { ATHLTHExerciseReferenceResolver.key($0.canonicalName) == name }
        }.first
        let observation: ATHLTHCoachStrengthComparableHistory.MachineObservation? = rower.flatMap { entry in
            guard !history.isEmpty, main.contains(where: {
                $0.exerciseID == entry.id && $0.durationSeconds != nil && $0.targetResistanceLevel == nil
            }) else { return nil }
            return ATHLTHCoachStrengthComparableHistory.recentMachineObservation(
                for: entry.exercise.snapshot, history: history)
        }
        var usedGeneral = false
        return blocks.map { source in
            if source.resolvedPhase == .main, source.kind == .exercise,
               let rower, source.exerciseID == rower.id,
               source.durationSeconds != nil, source.targetResistanceLevel == nil {
                var work = source
                // Editable starting suggestion only. An explicit level is
                // never overwritten, and resistance is not a proxy for RPE.
                work.targetResistanceLevel = rowingWorkLevel(previous: observation,
                    seconds: source.durationSeconds ?? 0)
                work.targetWeightKilograms = nil
                return work
            }
            guard source.kind == .note, source.resolvedPhase == .warmup,
                  source.groupID == nil, source.exerciseID == nil,
                  source.exerciseSlug == nil, source.exerciseSnapshot == nil,
                  source.wellnessKind == nil, source.activityTag == nil,
                  let seconds = source.durationSeconds, seconds.isFinite,
                  (1...900).contains(seconds) else { return source }
            // Do not repeat the same selected movement across several
            // authored preparation segments. The native timer is the fallback.
            let selected = usedGeneral ? nil : (upper ? (rower ?? movement) : (movement ?? rower))
            usedGeneral = true
            var block = ATHLTHFreeStrengthRecipePolicy.make(phase: .warmup, exerciseID: free?.id)
            block.sequence = source.sequence
            block.durationSeconds = seconds
            block.targetEffortRPE = 2
            block.restBetweenSetsSeconds = 0
            if let selected {
                block.title = selected.name
                block.exerciseID = selected.id
                block.exerciseSlug = selected.sourceIdentifier
                block.exerciseSnapshot = selected.exercise.snapshot
                if selected.id == rower?.id { block.targetResistanceLevel = 2 }
                block.notes = selected.id == rower?.id
                    ? ATHLTHLocalization.choose(
                        english: "Row easily at a conversational effort. Use light resistance; do not fatigue yourself before the working sets.",
                        norwegian: "Ro rolig i pratetempo. Bruk lett motstand, og unngå å bli sliten før arbeidssettene.")
                    : ATHLTHLocalization.choose(
                        english: "Move slowly and comfortably, without external load or fatigue. Keep the effort easy throughout.",
                        norwegian: "Beveg deg rolig og kontrollert, uten ekstra belastning eller utmattelse. Hold intensiteten lav hele tiden.")
            } else {
                block.exerciseSnapshot = free?.exercise.snapshot
                block.notes = upper && !lower
                    ? ATHLTHLocalization.choose(
                        english: "Easy movement and controlled shoulder and arm mobility. Increase effort gradually without fatigue.",
                        norwegian: "Rolig bevegelse og kontrollerte skulder- og armbevegelser. Øk intensiteten gradvis uten å bli sliten.")
                    : lower
                    ? ATHLTHLocalization.choose(
                        english: "Walk in place and gently move hips, knees and ankles. Increase effort gradually without fatigue.",
                        norwegian: "Gå rolig på stedet og beveg hofter, knær og ankler kontrollert. Øk intensiteten gradvis uten å bli sliten.")
                    : ATHLTHLocalization.choose(
                        english: "Easy whole-body movement and comfortable mobility. Keep the effort low before working sets.",
                        norwegian: "Rolig bevegelse av hele kroppen og behagelig mobilitet. Hold intensiteten lav før arbeidssettene.")
            }
            return block
        }
    }

    /// Prefer coverage of distinct known patterns without inventing exercises.
    /// Keep the original ranking within each pattern, and fill from the same
    /// eligible catalog when fewer patterns are available.
    /// Patterns the workout already trains come after the missing ones.
    static func balancedIndices(patterns: [String], count: Int, covered: Set<String> = []) -> [Int] {
        guard count > 0 else { return [] }
        var seen = Set<String>()
        let distinct = patterns.indices.filter { patterns[$0] != "accessory" && seen.insert(patterns[$0]).inserted }
        let diverse = distinct.filter { !covered.contains(patterns[$0]) } + distinct.filter { covered.contains(patterns[$0]) }
        let used = Set(diverse)
        return Array((diverse + patterns.indices.filter { !used.contains($0) }).prefix(count))
    }

    /// Distribute compatible cardio sessions by count, not elapsed time.
    /// Round the running target at each prefix so short plans are balanced.
    static func wantsOutdoor(nextCount: Int, outdoorCount: Int, percent: Int) -> Bool {
        let target = (max(0, nextCount) * min(100, max(0, percent)) + 50) / 100
        return outdoorCount < target
    }

    /// Never reinterpret outdoor terrain or route-specific work as treadmill
    /// work. Only ordinary cardio recipes are transferable between environments.
    static func canTransferCardio(_ workout: PlannedSession) -> Bool {
        let blocks = workout.resolvedWorkoutBlocks
        return [.running, .walking].contains(workout.kind) && workout.routeID == nil &&
            !blocks.isEmpty && blocks.contains { $0.kind == .run } &&
            blocks.allSatisfy {
                ($0.kind == .run || $0.kind == .rest || $0.kind == .note) &&
                $0.routeID == nil && $0.targetTerrainType == nil &&
                $0.targetElevationGainMeters == nil && $0.targetGradientPercent == nil &&
                $0.treadmillInclinePercent == nil
            }
    }

    static func aerobicEvidence(workouts: [WorkoutSummary], now: Date = Date()) -> [ATHLTHCoachMode: AerobicEvidence] {
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        var seen = Set<UUID>()
        var result: [ATHLTHCoachMode: AerobicEvidence] = [:]
        var runs: [ATHLTHCoachRunningIntelligence.Exposure] = []
        for workout in workouts where workout.startDate >= cutoff && workout.endDate <= now &&
            workout.startDate <= workout.endDate &&
            workout.duration.isFinite && (60...86_400).contains(workout.duration) && seen.insert(workout.id).inserted {
            let mode: ATHLTHCoachMode?
            switch workout.activity {
            case .running: mode = .running
            case .walking, .hiking: mode = .walking
            case .cycling: mode = .cycling
            case .rowing: mode = .rowing
            case .stairClimbing: mode = .stairClimber
            default: mode = nil
            }
            if let mode {
                result[mode, default: .init()].record(minutes: Int(workout.duration / 60), distanceMeters: workout.distanceMeters)
                if mode == .running { runs.append(.init(workout)) }
            }
        }
        if let review = ATHLTHCoachRunningIntelligence.recentExposureReview(history: runs, now: now) {
            result[.running]?.recentExposureReview = review
        }
        return result
    }

    /// Shared dated evidence for new workouts and plans. Only completed,
    /// recent, nonduplicate recordings are used; future logs are excluded.
    static func datedStrengthEvidence(history: [StrengthWorkoutLog], anchor: Date,
                                      now: Date = Date(), calendar: Calendar = .current)
        -> (sessions: [(position: Int, sessions: [String])], muscles: [Int: Set<String>]) {
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        let day = calendar.startOfDay(for: anchor)
        var sessions: [(position: Int, sessions: [String])] = []
        var muscles: [Int: Set<String>] = [:]
        let independent = ATHLTHCoachStrengthComparableHistory.independentCompletedWorkouts(
            history.filter { $0.startedAt >= cutoff && ATHLTHCoachStrengthComparableHistory.hasWorkingSetExposure($0) },
            now: now, earliest: cutoff)
        for log in independent {
            guard log.isFinished, let end = log.endedAt,
                  log.startedAt >= cutoff, log.startedAt <= end, end <= now,
                  log.startedAt.timeIntervalSinceReferenceDate.isFinite,
                  end.timeIntervalSinceReferenceDate.isFinite else { continue }
            let position = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: log.startedAt)).day ?? 0
            let completed = log.exercises.filter { exercise in
                exercise.isEmbeddedRunningInterval != true && !exercise.isWarmUpExercise &&
                    exercise.sets.contains { $0.countsTowardTrainingLoad && $0.isWarmUp != true && $0.plannedSetType != .warmUp }
            }
            guard !completed.isEmpty else { continue }
            sessions.append((position, completed.map { $0.exercise.name }))
            for exercise in completed {
                muscles[position, default: []].formUnion(exercise.exercise.primaryMuscles.map(ATHLTHExerciseReferenceResolver.key))
            }
        }
        return (sessions, muscles)
    }

    /// Descriptive coaching signals, not injury risk or readiness scores.
    /// Thresholds are UI heuristics for review, never automatic load targets.
    enum TrainingReviewSignal: Equatable { case increasedVolume, concentratedIntensity, reviewTrend, insufficientEvidence }
    static func trainingReviewSignal(volumeChangePercent: Double?, highIntensityFraction: Double?,
                                     hasRecoveryMeasurement: Bool) -> TrainingReviewSignal {
        if let volumeChangePercent, volumeChangePercent.isFinite, volumeChangePercent >= 50 { return .increasedVolume }
        if let highIntensityFraction, highIntensityFraction.isFinite,
           (0.25...1).contains(highIntensityFraction) { return .concentratedIntensity }
        if volumeChangePercent?.isFinite == true ||
            highIntensityFraction.map({ $0.isFinite && (0...1).contains($0) }) == true ||
            hasRecoveryMeasurement { return .reviewTrend }
        return .insufficientEvidence
    }

    enum StrengthIntent: Equatable { case general, hypertrophy, maximalStrength }
    struct StrengthPrescription: Equatable {
        let sets: Int
        let reps: Int
        let rpe: Double
        let restSeconds: Int
        var estimatedSeconds: Int { sets * 45 + max(0, sets - 1) * restSeconds + 60 }
    }

    static func intent(goal: String) -> StrengthIntent {
        let value = goal.lowercased()
        if ["maksstyrke", "maksimal styrke", "maksimalstyrke", "maximal strength", "maximum strength", "powerlifting", "styrkeløft"].contains(where: { value.contains($0) }) {
            return .maximalStrength
        }
        if ["hypertrophy", "hypertrofi", "muskelvekst", "bygge muskler", "build muscle", "muscle growth"].contains(where: { value.contains($0) }) {
            return .hypertrophy
        }
        return .general
    }

    /// A session's explicit strength objective takes precedence over the
    /// broader plan. Unspecified or unrecognized session text inherits the
    /// plan instead of accidentally overriding its objective.
    static func strengthIntent(sessionGoal: String, trainingGoal: String) -> StrengthIntent {
        let session = intent(goal: sessionGoal)
        if session != .general { return session }
        let normalized = sessionGoal.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["general", "general fitness", "general strength", "generell styrke",
            "generell fysisk form", "generell form", "allmenn styrke"].contains(normalized) {
            return .general
        }
        return intent(goal: trainingGoal)
    }

    static func strengthPrescription(intent: StrengthIntent, hasRecordedExperience: Bool,
                                     compound: Bool, minutes: Int) -> StrengthPrescription {
        let sets = hasRecordedExperience && minutes >= 35 ? 3 : 2
        switch intent {
        case .maximalStrength where hasRecordedExperience && compound:
            return StrengthPrescription(sets: sets, reps: 5, rpe: 7, restSeconds: 180)
        case .hypertrophy:
            return StrengthPrescription(sets: sets, reps: compound ? 8 : 12,
                                        rpe: hasRecordedExperience ? 8 : 7,
                                        restSeconds: compound ? 120 : 90)
        default:
            return StrengthPrescription(sets: sets, reps: 10, rpe: 7,
                                        restSeconds: compound ? 120 : 90)
        }
    }

    /// v12: soft editorial ranking, not a dose ceiling or physiological model.
    /// Strength is lift-specific; muscle growth counts direct and indirect
    /// work separately. Fractional weighting is not a validated muscle dose.
    static func sessionConcentrationPenalty(intent: StrengthIntent,
        directByLift: [String: Int], directByMuscle: [String: Int],
        indirectByMuscle: [String: Int]) -> Int {
        func bounded(_ n: Int) -> Double { Double(min(40, max(0, n))) }
        func cost(_ excess: Double) -> Double { min(24, excess * (excess + 1) / 2) }
        switch intent {
        case .maximalStrength:
            return Int(min(24, directByLift.values.reduce(0.0) {
                $0 + cost(max(0, bounded($1) - 3))
            }))
        case .hypertrophy:
            let muscles = Set(directByMuscle.keys).union(indirectByMuscle.keys)
            return Int(min(24, muscles.reduce(0.0) { total, muscle in
                let weighted = bounded(directByMuscle[muscle, default: 0])
                    + 0.5 * bounded(indirectByMuscle[muscle, default: 0])
                return total + cost(max(0, weighted - 8))
            }))
        case .general: return 0
        }
    }

    static func sessionConcentrationPenalty(_ blocks: [WorkoutTemplateBlock],
                                             intent: StrengthIntent) -> Int {
        var lifts: [String: Int] = [:]
        var direct: [String: Int] = [:]
        var indirect: [String: Int] = [:]
        for block in blocks where block.kind == .exercise && block.resolvedPhase == .main &&
            block.groupID == nil && block.groupKind == nil &&
            block.individualSetTargets?.isEmpty != false && (block.repetitions ?? 0) > 0 {
            guard let snapshot = block.exerciseSnapshot else { continue }
            let sets = min(40, max(1, block.setCount ?? 1))
            if let identity = ATHLTHCoachStrengthComparableHistory.identityKey(for: snapshot) {
                lifts[identity, default: 0] += sets
            }
            let primary = Set(ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(snapshot.primaryMuscles))
            let secondary = Set(ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(snapshot.secondaryMuscles ?? []))
                .subtracting(primary)
            for muscle in primary { direct[muscle, default: 0] += sets }
            for muscle in secondary { indirect[muscle, default: 0] += sets }
        }
        return sessionConcentrationPenalty(intent: intent, directByLift: lifts,
            directByMuscle: direct, indirectByMuscle: indirect)
    }

    static func weeklyOverlapPenalty(direct: [String: Int], secondary: [String: Int],
        previousDirect: [String: Int], previousSecondary: [String: Int]) -> Int {
        let directOverlap = direct.reduce(0) { total, pair in
            total + min(pair.value, previousDirect[pair.key, default: 0]) * 2
                + min(pair.value, previousSecondary[pair.key, default: 0])
        }
        let secondaryOverlap = secondary.reduce(0) { total, pair in
            total + min(pair.value, previousDirect[pair.key, default: 0])
        }
        return min(30, directOverlap + secondaryOverlap)
    }

    enum ConcurrentPriority: Equatable { case balanced, hypertrophy, maximalStrength, explosive, endurance }

    static func concurrentPriority(trainingGoal: String, sessionGoal: String) -> ConcurrentPriority {
        func recognized(_ goal: String) -> ConcurrentPriority? {
            let value = goal.lowercased()
            if ["eksplosiv", "explosive", "spenst", "power development"].contains(where: { value.contains($0) }) {
                return .explosive
            }
            switch intent(goal: value) {
            case .maximalStrength: return .maximalStrength
            case .hypertrophy: return .hypertrophy
            case .general: break
            }
            if ["løping", "running", "utholdenhet", "endurance", "maraton", "marathon", "5 km", "10 km"].contains(where: { value.contains($0) }) {
                return .endurance
            }
            return nil
        }
        return recognized(trainingGoal) ?? recognized(sessionGoal) ?? .balanced
    }

    /// Applies only to Coach-generated running, after existing exposure
    /// gates. Do not change activity allocation or saved authored recipes.
    static func concurrentRunningPurpose(_ proposed: EndurancePreference,
        priority: ConcurrentPriority, adjacentStrength: Bool) -> EndurancePreference {
        guard [.steady, .threshold, .intervals, .hills].contains(proposed) else { return proposed }
        switch priority {
        case .endurance, .hypertrophy: return proposed
        case .explosive, .maximalStrength:
            if adjacentStrength { return .easy }
            if proposed == .threshold { return .intervals }
            if proposed == .hills { return .easy }
            return proposed
        case .balanced:
            return proposed == .threshold ? .intervals : proposed
        }
    }

    /// Use recorded duration as context, not an assumed readiness score.
    /// No history means uncertain capacity; it does not prove inactivity.
    static func aerobicDurationPenalty(minutes: Int, recentLongest: Int?) -> Int {
        guard minutes > 0 else { return 0 }
        let reference = max(10, recentLongest ?? 30)
        return max(0, minutes - reference) * 2
    }

    /// Planning evidence only. An absent record means uncertainty, not
    /// a clinical fitness classification. Never infer pace or max HR.
    struct AerobicEvidence: Equatable {
        var completed = 0
        var longestMinutes = 0
        var longestDistanceMeters = 0.0
        var totalMinutes = 0
        var recentExposureReview: ATHLTHCoachRunningIntelligence.ExposureReview? = nil

        var reviewBeforeExtending: Bool {
            guard let review = recentExposureReview else { return false }
            return review.longerThanPrevious || review.fartherThanPrevious
        }

        var planningLongestMinutes: Int {
            guard reviewBeforeExtending, let prior = recentExposureReview?.previousLongestMinutes else { return longestMinutes }
            return min(longestMinutes, prior)
        }

        mutating func record(minutes: Int, distanceMeters: Double?) {
            guard (1...1440).contains(minutes) else { return }
            completed += 1
            longestMinutes = max(longestMinutes, minutes)
            totalMinutes += minutes
            if let distanceMeters, distanceMeters.isFinite, distanceMeters > 0 {
                longestDistanceMeters = max(longestDistanceMeters, distanceMeters)
            }
        }
        var hasRegularExposure: Bool { completed >= 4 && longestMinutes >= 20 }
    }

    /// Availability is a ceiling, not a training prescription. These are
    /// conservative product defaults, not a medical readiness assessment.
    /// Only verified recent training permits a higher automatic frequency.
    static func automaticWeeklyFrequency(available: Int, recentStrengthDays: Int,
                                         recentAerobicSessions: Int,
                                         experience: String? = nil,
                                         sessionMinutes: Int = 60,
                                         reportedWeeklySessions: Int? = nil,
                                         extraRecovery: Bool = false) -> Int {
        let strengthDays = max(0, min(28, recentStrengthDays))
        let aerobicSessions = max(0, min(28, recentAerobicSessions))
        let observed = max(strengthDays, aerobicSessions)
        let combined = min(28, strengthDays + aerobicSessions)
        // The modalities can overlap on a day, so use the larger count
        // as the reliable lower bound; mixed history is only supporting evidence.
        let target = observed >= 16 ? 5 :
            (observed >= 12 || (observed >= 8 && combined >= 16) ? 4 :
                (observed >= 8 ? 3 : 2))
        // Long sessions and beginners need additional room for recovery.
        // Self-reported experience alone never increases the history-based dose.
        let experienceLimit = experience == "beginner" ? 3 : 5
        let durationLimit = sessionMinutes >= 90 ? 3 : 5
        // A confirmed current routine can include sessions outside HealthKit.
        // Use it for scheduling frequency, not as evidence of load tolerance,
        // specific exercise experience, pace, or high-intensity capacity.
        // Prescription and recovery safeguards still apply independently.
        let routine = reportedWeeklySessions.map { max(0, min(5, $0)) } ?? 0
        let schedulingTarget = routine > 0 ? routine : target
        let recoveryLimit = extraRecovery ? 3 : 5
        return min(max(0, available), min(schedulingTarget, min(experienceLimit,
            min(durationLimit, recoveryLimit))))
    }

    /// Choose the most evenly spaced permitted weekdays across the repeating
    /// seven-day cycle. At most 127 subsets; no randomness or extra sessions.
    static func spacedWeekdays(_ days: [Int], count: Int, rotation: Int = 0) -> Set<Int> {
        let values = Array(Set(days.filter { (1...7).contains($0) })).sorted()
        let n = min(max(0, count), values.count)
        guard n > 0 else { return [] }
        if n == values.count { return Set(values) }
        let remainder = rotation % values.count
        let offset = remainder < 0 ? remainder + values.count : remainder
        let preferred = Array(values.dropFirst(offset)) +
            Array(values.prefix(offset))
        var best: [Int] = []
        var bestCost = Int.max
        for mask in 1..<(1 << values.count) where mask.nonzeroBitCount == n {
            let picked = values.indices.filter { mask & (1 << $0) != 0 }.map { values[$0] }
            let gaps = picked.indices.map { i in
                i + 1 < picked.count ? picked[i + 1] - picked[i] : picked[0] + 7 - picked[i]
            }
            let spacing = gaps.reduce(0) { $0 + (7 - $1 * n) * (7 - $1 * n) }
            let tie = picked.reduce(0) { $0 + (preferred.firstIndex(of: $1) ?? 0) }
            let cost = spacing * 100 + tie
            if cost < bestCost { best = picked; bestCost = cost }
        }
        return Set(best)
    }

    enum PlanWeekPhase: Equatable { case foundation, build, lighter }
    static func phase(week: Int, totalWeeks: Int) -> PlanWeekPhase {
        guard totalWeeks >= 4 else { return .build }
        if (week + 1).isMultiple(of: 4) { return .lighter }
        return week == 0 ? .foundation : .build
    }

    /// No fabricated load progression. Keep the same movements, and use
    /// one fewer working set/round in lighter weeks. Do not mutate library
    /// recipes or independently authored individual-set prescriptions.
    static func reducedStrengthBlocks(_ blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        var result = blocks
        for index in result.indices {
            if let rounds = result[index].groupRounds,
               let kind = result[index].groupKind,
               [WorkoutBlockGroupKind.circuit, .superset, .emom].contains(kind) {
                result[index].groupRounds = max(kind == .circuit && rounds >= 2 ? 2 : 1, rounds - 1)
            } else if result[index].groupKind == .amrap,
                      let clock = result[index].groupClockSeconds, clock >= 180 {
                result[index].groupClockSeconds = max(180, clock - 60)
            } else if result[index].kind == .exercise, result[index].groupID == nil,
                      result[index].individualSetTargets?.isEmpty != false,
                      let count = result[index].setCount {
                result[index].setCount = max(1, count - 1)
            }
        }
        return result
    }

    static func aerobicBudget(requested: Int, evidence: AerobicEvidence?, week: Int = 0) -> Int {
        let base = min(max(5, requested), max(5, evidence?.planningLongestMinutes ?? 15))
        // A proposed future workout is not new completed evidence.
        return (week + 1).isMultiple(of: 4) && base >= 20 ? max(15, base * 4 / 5) : base
    }

    /// Distinct session purposes, bounded by recorded exposure. The exact
    /// frequency and duration fractions are conservative product defaults,
    /// not a validated individualized endurance prescription.
    /// Recognize explicit distance goals only. These profiles are planning
    /// defaults; none establishes that a runner is ready for the event.
    enum RaceDistance: String, Equatable {
        case fiveK, tenK, halfMarathon, marathon
        var meters: Double {
            switch self {
            case .fiveK: return 5000
            case .tenK: return 10000
            case .halfMarathon: return 21097.5
            case .marathon: return 42195
            }
        }
        var reviewDays: Int {
            switch self {
            case .fiveK, .tenK: return 7
            case .halfMarathon: return 10
            case .marathon: return 14
            }
        }
        var title: String {
            switch self {
            case .fiveK: return "5 km"
            case .tenK: return "10 km"
            case .halfMarathon: return ATHLTHLocalization.choose(english: "Half marathon", norwegian: "Halvmaraton")
            case .marathon: return ATHLTHLocalization.choose(english: "Marathon", norwegian: "Maraton")
            }
        }
    }

    static func raceDistance(_ text: String) -> RaceDistance? {
        let key = text.lowercased()
        let patterns: [(RaceDistance, String)] = [
            (.fiveK, #"(?<![\d.,])\b5(?:[.,]0+)?\s*(?:km|k)\b"#),
            (.tenK, #"(?<![\d.,])\b10(?:[.,]0+)?\s*(?:km|k)\b"#),
            (.halfMarathon, #"\b(?:halvmaraton|halvmarathon|half[ -]?marathon)\b|(?<![\d.,])\b21[.,](?:0975|097|1)\s*km\b"#),
            (.marathon, #"\b(?:maraton|marathon)\b|(?<![\d.,])\b42[.,](?:195|2)\s*km\b"#)
        ]
        // Remove the full half-marathon phrase before checking marathon.
        let halfPattern = patterns[2].1
        let withoutHalf = key.replacingOccurrences(of: halfPattern, with: "", options: .regularExpression)
        let matches = patterns.filter { item in
            let source = item.0 == .marathon ? withoutHalf : key
            return source.range(of: item.1, options: .regularExpression) != nil
        }
        return matches.count == 1 ? matches.first?.0 : nil
    }

    static func inTargetReviewWindow(remainingDays: Int, race: RaceDistance?) -> Bool {
        (0..<(race?.reviewDays ?? 7)).contains(remainingDays)
    }

    static func raceQualityPurpose(_ race: RaceDistance) -> EndurancePreference {
        switch race {
        case .fiveK: return .intervals
        case .tenK, .halfMarathon: return .threshold
        case .marathon: return .steady
        }
    }

    static func plannedEndurancePurpose(ordinal: Int, phase: PlanWeekPhase,
                                        evidence: AerobicEvidence?, towardTarget: Bool,
                                        extraRecovery: Bool, speedGoal: Bool,
                                        race: RaceDistance? = nil) -> EndurancePreference {
        guard phase == .build, !towardTarget, !extraRecovery,
              evidence?.hasRegularExposure == true,
              evidence?.reviewBeforeExtending != true else { return .easy }
        // One controlled quality opportunity in a generated week; prefer
        // a familiar easy run first. Do not infer threshold pace from GPS.
        if ordinal == 1 {
            if let race { return endurancePurpose(raceQualityPurpose(race), evidence: evidence) }
            return speedGoal && (evidence?.completed ?? 0) >= 8 ? .threshold : .steady
        }
        if ordinal >= 2 && ordinal.isMultiple(of: 2) { return .longEasy }
        return .easy
    }

    static func endurancePurpose(_ preference: EndurancePreference, evidence: AerobicEvidence?) -> EndurancePreference {
        guard evidence?.hasRegularExposure == true, evidence?.reviewBeforeExtending != true else { return .easy }
        if preference == .threshold && (evidence?.completed ?? 0) < 8 { return .steady }
        if preference == .hills && (evidence?.completed ?? 0) < 8 { return .easy }
        return preference == .automatic ? .easy : preference
    }

    static func enduranceMinutes(requested: Int, evidence: AerobicEvidence?, purpose: EndurancePreference,
                                 lighter: Bool = false, towardTarget: Bool = false) -> Int {
        let base = aerobicBudget(requested: requested, evidence: evidence)
        if towardTarget { return max(5, base * 3 / 4) }
        if lighter { return max(5, base * 4 / 5) }
        // Easy describes intensity, not an automatic time discount.
        // Retain the verified exposure cap and explicit recovery/taper cuts.
        return base
    }

    /// Logged exposure is a comparison point, not a proven safe weekly cap.
    /// Four-week history may omit workouts recorded outside ATHLTH/HealthKit.
    static func recordedWeeklyMinutes(_ evidence: AerobicEvidence?) -> Int? {
        guard let evidence, evidence.hasRegularExposure,
              evidence.totalMinutes >= evidence.longestMinutes else { return nil }
        return max(1, Int((Double(evidence.totalMinutes) / 4).rounded()))
    }

    static func exceedsRecordedWeeklyMinutes(_ minutes: Int, evidence: AerobicEvidence?) -> Bool {
        guard let baseline = recordedWeeklyMinutes(evidence) else { return false }
        return minutes > baseline
    }

    /// Keep a small core of comparable movements across weeks. Recovery,
    /// equipment, selected muscles and safety restrictions still take priority.
    static func strengthContinuityBonus(previous: Set<UUID>, candidate: Set<UUID>, varyWeeks: Bool) -> Int {
        min(varyWeeks ? 12 : 28, previous.intersection(candidate).count * (varyWeeks ? 4 : 10))
    }

    static func walkingRecipeTitle(_ blocks: [WorkoutTemplateBlock], purpose: EndurancePreference) -> String {
        if blocks.contains(where: { $0.resolvedPhase == .main && $0.targetEffortRPE == 5 }) {
            return ATHLTHLocalization.choose(english: "Brisk walking intervals", norwegian: "Gåintervaller med rask gange")
        }
        if blocks.contains(where: { $0.resolvedPhase == .main && $0.targetEffortRPE == 4 }) {
            return ATHLTHLocalization.choose(english: "Steady endurance walk", norwegian: "Jevn utholdenhetsgåing")
        }
        if purpose == .longEasy {
            return ATHLTHLocalization.choose(english: "Longer easy walk", norwegian: "Lengre rolig gåtur")
        }
        return ATHLTHLocalization.choose(english: "Personalised easy walk", norwegian: "Tilpasset rolig gåøkt")
    }

    static func runningRecipeTitle(_ blocks: [WorkoutTemplateBlock], purpose: EndurancePreference) -> String {
        let main = blocks.filter { $0.resolvedPhase == .main }
        if purpose == .hills && main.contains(where: { $0.targetEffortRPE == 5 }) {
            return ATHLTHLocalization.choose(english: "Controlled uphill intervals", norwegian: "Kontrollerte bakkedrag")
        }
        if main.contains(where: { $0.targetEffortRPE == 6 && ($0.durationSeconds ?? 0) >= 240 }) {
            return ATHLTHLocalization.choose(english: "Controlled threshold-oriented run", norwegian: "Kontrollert terskelorientert økt")
        }
        if main.contains(where: { $0.targetEffortRPE == 6 }) {
            return ATHLTHLocalization.choose(english: "Controlled speed intervals", norwegian: "Kontrollerte fartsintervaller")
        }
        if main.contains(where: { $0.targetEffortRPE == 4 }) {
            return ATHLTHLocalization.choose(english: "Steady endurance run", norwegian: "Jevn utholdenhetsløping")
        }
        if main.contains(where: { $0.kind == .run && $0.cardioActivity == .running }) &&
            blocks.contains(where: { $0.resolvedPhase == .recovery && $0.cardioActivity == .walking }) {
            return ATHLTHLocalization.choose(english: "Easy run / walk", norwegian: "Rolig løp og gange")
        }
        if purpose == .longEasy && !blocks.contains(where: { $0.resolvedPhase == .recovery }) {
            return ATHLTHLocalization.choose(english: "Longer easy run", norwegian: "Lengre rolig løpetur")
        }
        return ATHLTHLocalization.choose(english: "Easy personalised run", norwegian: "Tilpasset rolig løpeøkt")
    }

    static func runningRecipe(requested: Int, evidence: AerobicEvidence?,
                              speedFocus: Bool, week: Int = 0,
                              steadyFocus: Bool = false,
                              purpose: EndurancePreference = .automatic,
                              outdoorsConfirmed: Bool = false) -> [WorkoutTemplateBlock] {
        let minutes = aerobicBudget(requested: requested, evidence: evidence, week: week)
        let experienced = evidence?.hasRegularExposure == true
        // Frequency gates harder training, not whether all easy work must
        // be chopped into intervals. Respect the recorded duration ceiling.
        let supportsContinuousEasy = experienced ||
            ((evidence?.completed ?? 0) > 0 && (evidence?.planningLongestMinutes ?? 0) >= 20)
        let requestedPurpose = purpose != .automatic ? purpose : (speedFocus ? .intervals : steadyFocus ? .steady : .easy)
        let eligiblePurpose = requestedPurpose == .hills && !outdoorsConfirmed ? .easy : requestedPurpose
        let resolvedPurpose = endurancePurpose(eligiblePurpose, evidence: evidence)
        var blocks: [WorkoutTemplateBlock] = []
        func add(_ title: String, seconds: Int, phase: WorkoutPhaseKind, walking: Bool, rpe: Int) {
            guard seconds > 0 else { return }
            let motion = ATHLTHIntervalCardioExercise(walking: walking, treadmill: false)
            var block = WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .run,
                title: motion.title, exerciseSlug: motion.slug, distanceMeters: nil,
                repetitions: nil, durationSeconds: Double(seconds), targetWeightKilograms: nil,
                loadNote: nil, notes: title, phase: phase)
            block.cardioActivity = walking ? .walking : .running
            block.targetEffortRPE = rpe
            blocks.append(block)
        }
        func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
        let warmup = minutes >= 12 ? 300 : 60
        let cooldown = minutes >= 12 ? 180 : 60
        let available = minutes * 60 - warmup - cooldown
        add(tr("Easy warm-up", "Rolig oppvarming"), seconds: warmup, phase: .warmup, walking: !experienced, rpe: 2)
        if resolvedPurpose == .hills && available >= 540 {
            // A voluntary familiar gentle hill, not a mapped route or a
            // fabricated grade. Walking down replaces fast downhill efforts.
            for _ in 0..<3 {
                add(tr("Controlled uphill effort", "Kontrollert motbakkedrag"), seconds: 60, phase: .main, walking: false, rpe: 5)
                blocks[blocks.count - 1].notes = tr("Use a familiar gentle hill; keep effort controlled. Choose flat easy running if no suitable hill is available.", "Bruk en kjent, slak bakke og hold innsatsen kontrollert. Løp rolig på flatmark hvis egnet bakke mangler.")
                add(tr("Easy recovery walk", "Rolig gåpause"), seconds: 120, phase: .recovery, walking: true, rpe: 2)
            }
            add(tr("Easy run", "Rolig løping"), seconds: available - 540, phase: .main, walking: false, rpe: 3)
        } else if resolvedPurpose == .threshold && available >= 840 {
            // Controlled sustained work, not a measured lactate threshold.
            // No guessed HR zone, pace or laboratory-equivalent target.
            for _ in 0..<2 {
                add(tr("Controlled sustained effort", "Kontrollert terskelorientert drag"), seconds: 300, phase: .main, walking: false, rpe: 6)
                add(tr("Easy recovery", "Rolig aktiv pause"), seconds: 120, phase: .recovery, walking: false, rpe: 2)
            }
            add(tr("Easy run", "Rolig løping"), seconds: available - 840, phase: .main, walking: false, rpe: 3)
        } else if resolvedPurpose == .intervals && available >= 480 {
            let repeats = min(4, available / 180)
            for _ in 0..<repeats {
                add(tr("Controlled faster running", "Kontrollert fartsdrag"), seconds: 60, phase: .main, walking: false, rpe: 6)
                add(tr("Easy recovery", "Rolig aktiv pause"), seconds: 120, phase: .recovery, walking: true, rpe: 2)
            }
            add(tr("Easy run", "Rolig løping"), seconds: available - repeats * 180, phase: .main, walking: false, rpe: 3)
        } else if !supportsContinuousEasy {
            // A short introductory run/walk is a real recipe, not a loop
            // that creates arbitrary repetitions to consume the time budget.
            let repeats = min(4, max(1, available / 120))
            let jogSeconds = min(120, max(60, (available - repeats * 60) / repeats))
            let walkingSeconds = available - repeats * jogSeconds
            for round in 0..<repeats {
                add(tr("Easy conversational jog", "Rolig jogg i pratetempo"), seconds: jogSeconds, phase: .main, walking: false, rpe: 3)
                add(tr("Easy walking recovery", "Rolig gåpause"),
                    seconds: walkingSeconds / repeats + (round < walkingSeconds % repeats ? 1 : 0),
                    phase: .recovery, walking: true, rpe: 2)
            }
        } else {
            let steady = resolvedPurpose == .steady || resolvedPurpose == .threshold
            add(steady ? tr("Steady aerobic run", "Jevn utholdenhetsløping") : tr("Easy conversational run. Walk if needed.", "Rolig løping i pratetempo. Gå ved behov."),
                seconds: available, phase: .main, walking: false, rpe: steady ? 4 : 3)
        }
        add(tr("Easy cooldown", "Rolig avslutning"), seconds: cooldown, phase: .cooldown, walking: true, rpe: 2)
        if outdoorsConfirmed {
            for index in blocks.indices { blocks[index].isIndoor = false }
        }
        return blocks
    }

    /// Bind freshly composed cardio to the same six movement choices as the
    /// universal library. A portable native identity is allowed only when
    /// the catalog has not loaded, never for an excluded or invented entry.
    @MainActor
    static func bindCoachCardio(_ source: [WorkoutTemplateBlock],
                                library: [ExerciseLibraryEntry],
                                allowPortable: Bool = false) -> [WorkoutTemplateBlock]? {
        var result: [WorkoutTemplateBlock] = []
        var entriesByChoice: [String: ExerciseLibraryEntry] = [:]
        var lookedUp = Set<String>()
        for var block in source {
            guard block.kind == .run, block.routeID == nil else {
                result.append(block)
                continue
            }
            let walking = block.cardioActivity == .walking
            let indoors = block.isIndoor == true
            let choice: ATHLTHCardioChoice = indoors
                ? ((block.treadmillInclinePercent ?? 0) > 0 ? .incline : .treadmill)
                : .ordinary
            let native = ATHLTHIntervalCardioExercise(walking: walking, treadmill: indoors)
            let key = choice.rawValue + (walking ? "-walk" : "-run")
            if lookedUp.insert(key).inserted {
                entriesByChoice[key] = choice.libraryEntry(walking: walking, entries: library)
            }
            if let entry = entriesByChoice[key] {
                block.exerciseID = entry.id
                block.exerciseSlug = entry.sourceIdentifier ?? native.slug
                block.exerciseSnapshot = entry.exercise.snapshot
            } else {
                guard allowPortable, choice != .incline else { return nil }
                block.exerciseID = nil
                block.exerciseSlug = native.slug
                block.exerciseSnapshot = nil
            }
            block.title = choice.title(walking: walking)
            block.cardioActivity = walking ? .walking : .running
            result.append(block)
        }
        return result
    }

    /// Low-impact interval alternative only with recent cycling exposure
    /// and confirmed equipment. Efforts are vigorous, not maximal.
    static func bikeHIIT(requested: Int, evidence: AerobicEvidence?, equipmentConfirmed: Bool) -> [WorkoutTemplateBlock] {
        guard equipmentConfirmed, evidence?.hasRegularExposure == true,
              aerobicBudget(requested: requested, evidence: evidence) >= 20 else { return [] }
        var blocks: [WorkoutTemplateBlock] = []
        func add(_ title: String, seconds: Int, phase: WorkoutPhaseKind, rpe: Int) {
            var block = WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .note,
                title: title, exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: Double(seconds), targetWeightKilograms: nil, loadNote: nil,
                notes: nil, phase: phase)
            block.activityTag = "hiit"
            block.targetEffortRPE = rpe
            blocks.append(block)
        }
        add(ATHLTHLocalization.choose(english: "Easy stationary cycling", norwegian: "Rolig oppvarming på ergometersykkel"), seconds: 360, phase: .warmup, rpe: 2)
        for _ in 0..<5 {
            add(ATHLTHLocalization.choose(english: "Bike effort, controlled", norwegian: "Kontrollert sykkeldrag"), seconds: 60, phase: .main, rpe: 7)
            add(ATHLTHLocalization.choose(english: "Easy pedalling", norwegian: "Rolig tråkking"), seconds: 90, phase: .recovery, rpe: 2)
        }
        add(ATHLTHLocalization.choose(english: "Easy cycling cooldown", norwegian: "Rolig nedtrapping på sykkel"), seconds: 240, phase: .cooldown, rpe: 2)
        guard blocks.compactMap(\.durationSeconds).reduce(0, +) <= Double(aerobicBudget(requested: requested, evidence: evidence) * 60) else { return [] }
        return blocks
    }

    static func isDemanding(_ blocks: [WorkoutTemplateBlock]) -> Bool {
        blocks.contains {
            ($0.targetEffortRPE ?? 0) >= 8 || ($0.targetHeartRateZone ?? 0) >= 4 ||
                ($0.activityTag == "hiit" && ($0.targetEffortRPE ?? 0) >= 7)
        }
    }

    static func nearbyDemandPenalty(demanding: Bool, at position: Int, history: Set<Int>) -> Int {
        guard demanding else { return 0 }
        return history.filter { abs($0 - position) == 1 }.count * 35
    }

    /// Practical planning defaults, not universal physiological thresholds.
    /// Circuit stations are performed continuously, allowing a short setup
    /// transition as needed. Recovery is prescribed between complete rounds.
    static func circuitRoundRestSeconds(intent: StrengthIntent = .general,
                                        hasRecordedExperience: Bool,
                                        targetRPE: Int,
                                        stationCount: Int,
                                        extraRecovery: Bool = false) -> Int {
        var seconds = 60
        if !hasRecordedExperience || targetRPE >= 7 { seconds = max(seconds, 90) }
        if extraRecovery || targetRPE >= 8 || intent == .hypertrophy {
            seconds = max(seconds, 120)
        }
        if targetRPE >= 9 || intent == .maximalStrength { seconds = 180 }
        if stationCount >= 5 { seconds = min(180, seconds + 30) }
        return seconds
    }

    /// Adapt only the Coach's working copy of a library recipe. Preserve
    /// longer authored recovery and explicit internal exercise prescriptions.
    static func circuitRecoveryForCoach(_ source: [WorkoutTemplateBlock],
                                        intent: StrengthIntent,
                                        hasRecordedExperience: Bool,
                                        extraRecovery: Bool) -> [WorkoutTemplateBlock] {
        guard source.contains(where: { $0.groupKind == .circuit }) else { return source }
        var blocks = ATHLTHCircuitRoundRestPolicy.normalized(source)
        let ids = Set(blocks.compactMap { $0.groupKind == .circuit ? $0.groupID : nil })
        for id in ids {
            let stations = blocks.filter { $0.groupID == id && !$0.isRestOrActiveRecovery }
            guard !stations.isEmpty,
                  let last = blocks.lastIndex(where: { $0.groupID == id }),
                  blocks[last].isRestOrActiveRecovery else { continue }
            let effort = stations.map { $0.targetEffortRPE ?? 7 }.max() ?? 7
            let recommended = circuitRoundRestSeconds(intent: intent,
                hasRecordedExperience: hasRecordedExperience, targetRPE: effort,
                stationCount: stations.count, extraRecovery: extraRecovery)
            blocks[last].durationSeconds = max(blocks[last].durationSeconds ?? 0, Double(recommended))
        }
        return blocks
    }

    static func rowingWorkLevel(previous: ATHLTHCoachStrengthComparableHistory.MachineObservation?,
                                seconds: Double) -> Int {
        guard let prior = previous, let effort = prior.effort, effort.isFinite,
              (1...10).contains(prior.level), seconds.isFinite, seconds > 0,
              Double(prior.seconds) >= seconds else { return 4 }
        return max(1, prior.level - (effort >= 8 ? 1 : 0))
    }

    /// Compose independent pairs with a single preparation and finish.
    /// Search at most six stations so a greedy match cannot strand a pair.
    static func pairedStrength(_ stations: [WorkoutTemplateBlock], patterns: [String],
                               rounds: Int, restSeconds: Int, minutes: Int,
                               warmupSeconds: Int = 300, cooldownSeconds: Int = 180) -> [WorkoutTemplateBlock] {
        guard [2, 4, 6].contains(stations.count), stations.count == patterns.count,
              (2...3).contains(rounds), (15...180).contains(minutes),
              stations.allSatisfy({ $0.resolvedPhase == .main }) else { return [] }
        func matching(_ indices: [Int]) -> [[Int]]? {
            guard let first = indices.first else { return [] }
            for other in indices.dropFirst() where patterns[first] != patterns[other] {
                if let rest = matching(indices.filter { $0 != first && $0 != other }) {
                    return [[first, other]] + rest
                }
            }
            return nil
        }
        guard let pairs = matching(Array(stations.indices)) else { return [] }
        for dose in stride(from: rounds, through: 2, by: -1) {
            var blocks: [WorkoutTemplateBlock] = []
            for (index, pair) in pairs.enumerated() {
                let group = groupedStrength(pair.map { stations[$0] }, method: .superset,
                    rounds: dose, restSeconds: restSeconds, warmupSeconds: warmupSeconds,
                    cooldownSeconds: cooldownSeconds)
                guard let start = group.first, let end = group.last else { return [] }
                if index == 0 { blocks.append(start) }
                else {
                    blocks.append(WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .rest,
                        title: ATHLTHLocalization.choose(english: "Between pairs", norwegian: "Mellom supersett"),
                        exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                        durationSeconds: Double(restSeconds), targetWeightKilograms: nil,
                        loadNote: nil, notes: nil, phase: .recovery))
                }
                blocks.append(contentsOf: group.dropFirst().dropLast())
                if index == pairs.count - 1 { blocks.append(end) }
            }
            let recipe = blocks.enumerated().map {
                ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
            }
            if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: recipe),
               seconds <= Double(minutes * 60) { return recipe }
        }
        return []
    }

    /// Grouped strength work remains a native editable workout. The group
    /// owns rounds, so independent sets must not multiply the actual dose.
    /// This returns the COMPLETE recipe, including exactly one warm-up and
    /// cooldown. Callers may specify phase durations but must not wrap it
    /// in another pair of phases.
    static func groupedStrength(_ source: [WorkoutTemplateBlock],
                                method: WorkoutBlockGroupKind,
                                rounds: Int, restSeconds: Int,
                                warmupSeconds: Int = 300,
                                cooldownSeconds: Int = 180) -> [WorkoutTemplateBlock] {
        guard method == .circuit || method == .superset,
              source.count >= method.minimumStrengthExercises,
              (1...4).contains(rounds), (30...180).contains(restSeconds),
              method != .circuit || restSeconds >= 60,
              (1...14_400).contains(warmupSeconds),
              (1...14_400).contains(cooldownSeconds),
              source.allSatisfy({ $0.kind == .exercise && ($0.repetitions ?? 0) > 0 }) else { return [] }
        let id = UUID()
        var members = source.enumerated().map { index, item -> WorkoutTemplateBlock in
            var block = ATHLTHWorkoutPhasePlacement.renumbered(item, sequence: index + 1)
            block.editorDragID = UUID()
            block.phase = .main
            block.setCount = nil
            block.individualSetTargets = nil
            block.restBetweenSetsSeconds = nil
            block.groupID = id
            block.groupKind = method
            block.groupRounds = rounds
            block.groupClockSeconds = nil
            block.targetWeightKilograms = nil
            block.repetitions = min(12, max(6, block.repetitions ?? 8))
            block.targetEffortRPE = 6
            return block
        }
        if rounds > 1 {
            var pause = WorkoutTemplateBlock(sequence: members.count + 1, kind: .rest,
                title: ATHLTHLocalization.choose(english: "Between rounds", norwegian: "Mellom runder"),
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: Double(restSeconds), targetWeightKilograms: nil,
                loadNote: nil, notes: nil, phase: .main)
            pause.groupID = id
            pause.groupKind = method
            pause.groupRounds = rounds
            members.append(pause)
        }
        // Real, executable warm-up/cooldown phases. These are outside the
        // group so they run once, not once per round.
        let warmup = WorkoutTemplateBlock(sequence: 1, kind: .note,
            title: ATHLTHLocalization.choose(english: "Easy movement and practice repetitions", norwegian: "Rolig oppvarming og øving på bevegelsene"),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: Double(warmupSeconds),
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        let cooldown = WorkoutTemplateBlock(sequence: members.count + 2, kind: .note,
            title: ATHLTHLocalization.choose(english: "Easy cooldown", norwegian: "Rolig avslutning"),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: Double(cooldownSeconds),
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .cooldown)
        return ([warmup] + members + [cooldown]).enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
        }
    }

    /// Native timed stations: EMOM clock per station, AMRAP clock per group.
    /// No independent sets, additional rest, or inferred external load.
    static func timedStrength(_ source: [WorkoutTemplateBlock],
                              method: WorkoutBlockGroupKind,
                              hasRecordedExperience: Bool,
                              minutes: Int) -> [WorkoutTemplateBlock] {
        guard hasRecordedExperience, minutes >= 15,
              method == .emom || method == .amrap,
              (2...3).contains(source.count),
              source.allSatisfy({ $0.kind == .exercise && ($0.repetitions ?? 0) > 0 }) else { return [] }
        let id = UUID()
        let rounds = method == .emom ? 3 : 1
        let clock = method == .emom ? 60.0 : 360.0
        let groupSeconds = method == .emom ? clock * Double(rounds * source.count) : clock
        guard groupSeconds + 480 <= Double(minutes * 60) else { return [] }
        let members = source.enumerated().map { index, item -> WorkoutTemplateBlock in
            var block = ATHLTHWorkoutPhasePlacement.renumbered(item, sequence: index + 2)
            block.editorDragID = UUID()
            block.phase = .main
            block.setCount = nil
            block.individualSetTargets = nil
            block.restBetweenSetsSeconds = nil
            block.durationSeconds = nil
            block.distanceMeters = nil
            block.groupID = id
            block.groupKind = method
            block.groupRounds = rounds
            block.groupClockSeconds = clock
            block.targetWeightKilograms = nil
            block.repetitions = method == .emom ? 5 : 6
            block.targetEffortRPE = 6
            block.notes = method == .emom
                ? ATHLTHLocalization.choose(english: "Finish comfortably and rest until the next minute. Skip if technique deteriorates.", norwegian: "Fullfør kontrollert og hvil resten av minuttet. Hopp over hvis teknikken svikter.")
                : ATHLTHLocalization.choose(english: "Controlled rounds, with breaks as needed. Do not race or train to failure.", norwegian: "Kontrollerte runder med pauser ved behov. Ikke jag repetisjoner eller tren til utmattelse.")
            return block
        }
        let warmup = WorkoutTemplateBlock(sequence: 1, kind: .note,
            title: ATHLTHLocalization.choose(english: "Easy movement and practice repetitions", norwegian: "Rolig oppvarming og øving på bevegelsene"),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 300,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        let cooldown = WorkoutTemplateBlock(sequence: members.count + 2, kind: .note,
            title: ATHLTHLocalization.choose(english: "Easy cooldown", norwegian: "Rolig avslutning"),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 180,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .cooldown)
        return [warmup] + members + [cooldown]
    }

    /// Require two recent independent, successful, comparable sessions.
    /// A missed/ambiguous latest workout blocks stale historical loading.
    static func dropSetEvidence(history: [StrengthWorkoutLog], now: Date = Date()) -> [String: Double] {
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        var observations: [String: [Double?]] = [:]
        var seen = Set<UUID>()
        for workout in history.sorted(by: { ($0.endedAt ?? $0.startedAt) > ($1.endedAt ?? $1.startedAt) }) {
            let date = workout.endedAt ?? workout.startedAt
            guard workout.isFinished, workout.startedAt <= now, date <= now, date >= cutoff,
                  seen.insert(workout.id).inserted else { continue }
            let exercises = Dictionary(grouping: workout.exercises.compactMap { exercise -> (String, StrengthExerciseLog)? in
                guard let key = ATHLTHCoachStrengthComparableHistory.identityKey(for: exercise.exercise) else { return nil }
                return (key, exercise)
            }, by: { $0.0 })
            for (key, entries) in exercises where observations[key, default: []].count < 2 {
                var value: Double?
                if entries.count == 1, let exercise = entries.first?.1,
                   let evidence = ATHLTHCoachStrengthComparableHistory.targetEvidence(for: exercise),
                   evidence.metAllTargets {
                    let sets = exercise.sets.filter { $0.countsTowardTrainingLoad && $0.isWarmUp != true && $0.plannedSetType != .warmUp }
                    if sets.count >= 2 && sets.allSatisfy({ set in
                        (set.resolvedCompletedReps ?? 0) >= 8 &&
                        (set.rpe.map { $0.isFinite && $0 <= 8 } ?? set.rir.map { $0.isFinite && $0 >= 2 } ?? false)
                    }) {
                        value = evidence.minimumRecordedWeightKg
                    }
                }
                observations[key, default: []].append(value)
            }
        }
        return observations.compactMapValues { samples in
            guard samples.count == 2, let first = samples[0], let second = samples[1],
                  first.isFinite, second.isFinite, min(first, second) > 0 else { return nil }
            return min(first, second)
        }
    }

    /// A controlled two-stage descending-load accessory, not a failure test.
    /// Loads are editable conservative fractions of comparable recorded load.
    /// Equipment increments must be confirmed by the athlete.
    static func dropSet(_ source: WorkoutTemplateBlock, verifiedLoad: Double?) -> [WorkoutTemplateBlock] {
        guard source.kind == .exercise, let load = verifiedLoad, load.isFinite,
              load >= 2.5, load <= 500 else { return [] }
        let first = floor(load * 0.8 * 2) / 2
        let second = floor(load * 0.6 * 2) / 2
        guard first > second, second > 0 else { return [] }
        let id = UUID()
        return [first, second].enumerated().map { index, weight in
            var block = ATHLTHWorkoutPhasePlacement.renumbered(source, sequence: index + 1)
            block.editorDragID = UUID()
            block.phase = .main
            block.groupID = id
            block.groupKind = .dropSet
            block.groupRounds = 1
            block.groupClockSeconds = nil
            block.setCount = nil
            block.individualSetTargets = nil
            block.restBetweenSetsSeconds = nil
            block.durationSeconds = nil
            block.repetitions = 8
            block.targetWeightKilograms = weight
            block.targetEffortRPE = 7
            block.notes = ATHLTHLocalization.choose(
                english: "Suggested load from comparable completed sessions. Confirm the available increment and reduce if needed; stop before failure.",
                norwegian: "Vektforslag fra sammenlignbare gjennomførte økter. Bekreft tilgjengelig vekttrinn og reduser ved behov; stopp før utmattelse.")
            return block
        }
    }

    static func methodPreferenceBonus(_ method: WorkoutBlockGroupKind?, goal: String) -> Int {
        let text = goal.lowercased()
        switch method {
        case .emom: return text.contains("emom") ? 45 : 0
        case .amrap: return text.contains("amrap") ? 45 : 0
        case .dropSet: return text.contains("dropsett") || text.contains("drop set") || text.contains("dropset") ? 35 : 0
        case .circuit: return text.contains("sirkel") || text.contains("circuit") ? 35 : 0
        case .superset: return text.contains("supersett") || text.contains("superset") ? 35 : 0
        default: return 0
        }
    }

    static func methodPenalty(_ method: WorkoutBlockGroupKind?, intent: StrengthIntent,
                              minutes: Int) -> Int {
        guard let method else { return 0 }
        if intent == .maximalStrength { return 65 }
        switch method {
        case .circuit: return intent == .general && minutes <= 35 ? -12 : 12
        case .superset: return minutes <= 35 ? -8 : 4
        case .emom: return intent == .general && minutes <= 30 ? 3 : 24
        case .amrap: return intent == .general && minutes <= 25 ? 8 : 30
        case .dropSet: return intent == .hypertrophy && minutes <= 35 ? 4 : 30
        case .intervals: return 0
        }
    }

    static func shorterReviewDuration(_ minutes: Int) -> Int? {
        guard minutes >= 20 else { return nil }
        return max(15, Int(Double(minutes) * 0.8))
    }

    /// Only reviewed, versioned evidence enters the runtime. Discovery of a
    /// paper is not approval; no untrusted abstracts or remote prompts are
    /// injected into the planner. See docs/coach-evidence.md for review rules.
    struct EvidenceSource: Equatable {
        let id: String
        let year: Int
        let reference: String
        let url: String
        let principle: String
        let limitation: String
    }

    static let evidenceReviewedOn = "2026-12-21"
    static let evidenceSources: [EvidenceSource] = [
        .init(id: "acsm-rt-2026", year: 2026, reference: "ACSM resistance training position stand",
            url: "https://doi.org/10.1249/MSS.0000000000003897",
            principle: "Prioritize progressive, goal-specific resistance training, appropriate load, major muscle coverage and repeatable exercises. Failure is not required.",
            limitation: "Healthy adults; chronic training evidence does not identify a universally optimal single workout."),
        .init(id: "advanced-rt-2026", year: 2026, reference: "Cowley et al., Sports Medicine systematic review and network meta-analysis",
            url: "https://doi.org/10.1007/s40279-026-02428-1",
            principle: "Advanced methods are not consistently superior for hypertrophy. Choose them for goal, experience and time rather than novelty.",
            limitation: "Heterogeneous methods; limited direct evidence for specific formats, including supersets."),
        .init(id: "exercise-variation-2022", year: 2022, reference: "Kassiano et al., systematic review",
            url: "https://pubmed.ncbi.nlm.nih.gov/35438660/",
            principle: "Use systematic complementary exercise variation rather than random rotation or redundant variants.",
            limitation: "Small and heterogeneous evidence base; no universal exercise ranking."),
        .init(id: "exercise-order-2021", year: 2021, reference: "Nunes et al., systematic review and meta-analysis",
            url: "https://pubmed.ncbi.nlm.nih.gov/32077380/",
            principle: "Place the priority strength exercise early; exercise order is not established as a major hypertrophy determinant.",
            limitation: "Strength gains are exercise-specific; order depends on the athlete's goal."),
        .init(id: "seated-leg-curl-2021", year: 2021, reference: "Maeo et al., seated versus prone leg curl",
            url: "https://doi.org/10.1249/MSS.0000000000002523",
            principle: "For hamstring hypertrophy, consider seated leg curl when appropriate; complement knee flexion with hip-hinge work.",
            limitation: "Direct comparison in a small sample; does not establish superiority over all hamstring exercises."),
        .init(id: "overhead-triceps-2023", year: 2023, reference: "Maeo et al., overhead versus neutral cable elbow extension",
            url: "https://pubmed.ncbi.nlm.nih.gov/35819335/",
            principle: "For triceps hypertrophy, consider overhead cable extension when tolerated and available.",
            limitation: "Specific cable protocol; not a universal shoulder position or clinical recommendation."),
        .init(id: "knee-extension-2026", year: 2026, reference: "Knee extension versus leg press comparative study",
            url: "https://pubmed.ncbi.nlm.nih.gov/41630124/",
            principle: "Knee extension can complement leg press for rectus femoris development; both train the quadriceps.",
            limitation: "Single comparative study; do not replace all multi-joint leg work."),
        .init(id: "glute-hypertrophy-2025", year: 2025, reference: "Gluteus maximus hypertrophy systematic review and meta-analysis",
            url: "https://doi.org/10.3389/fphys.2025.1542334",
            principle: "Hip thrust and squat/leg press are compatible glute training options; choose according to desired muscle emphasis.",
            limitation: "Heterogeneous protocols; not a universal ranking of hip exercises."),
        .init(id: "standing-calf-2023", year: 2023, reference: "Standing versus seated calf-raise training",
            url: "https://pubmed.ncbi.nlm.nih.gov/38156065/",
            principle: "Standing calf raises may preferentially develop gastrocnemius; seated raises remain an alternative.",
            limitation: "Small direct comparison; similar soleus changes in that study."),
        .init(id: "running-exposure-2025", year: 2025, reference: "BJSM prospective cohort, 5205 runners",
            url: "https://doi.org/10.1136/bjsports-2024-109380",
            principle: "Review abrupt single-run distance increases against recent completed exposure; avoid assuming a safe increase.",
            limitation: "Observational association, not an individual injury prediction or guaranteed safe threshold."),
        .init(id: "endurance-taper-2023", year: 2023, reference: "Wang et al., endurance taper systematic review and meta-analysis",
            url: "https://pubmed.ncbi.nlm.nih.gov/37163550/",
            principle: "Reduce training volume before a competition while individualizing frequency and intensity to prior training.",
            limitation: "Studies include trained endurance athletes and mixed sports. ATHLTH review windows are product defaults, not validated optimal race tapers."),
        .init(id: "uphill-running-2026", year: 2026, reference: "Uphill running systematic review and meta-analysis",
            url: "https://pubmed.ncbi.nlm.nih.gov/42536523/",
            principle: "Uphill running can be a useful sport-specific stimulus; introduce it according to experience and terrain availability.",
            limitation: "Many protocols use maximal uphill sprints; the controlled submaximal ATHLTH recipe is an editorial alternative, not the studied protocol."),
        .init(id: "session-volume-2026", year: 2026, reference: "Remmert et al., per-session volume systematic review and meta-regression",
            url: "https://doi.org/10.1007/s40279-026-02590-6",
            principle: "Additional sets may help with diminishing returns. Distinguish lift-specific work for strength from direct and indirect muscle work for hypertrophy; consider distributing concentrated work.",
            limitation: "Abstract and publisher preview reviewed; high-volume data are sparse and fractional weighting is not empirically established. Estimates are not individual maximums."),
        .init(id: "concurrent-intervals-2026", year: 2026, reference: "Tundidor-Duque et al., concurrent training randomized trial",
            url: "https://doi.org/10.1249/MSS.0000000000004228",
            principle: "Concurrent running and resistance training can support muscle growth and aerobic fitness; protect heavy strength or explosive quality when that is the main goal. Consider shorter intervals when both outcomes matter.",
            limitation: "Abstract reviewed; 32 active men, eight weeks, squat-based program, matched interval volume. No universal interference rule or validated ATHLTH interval duration."),
        .init(id: "who-activity", year: 2020, reference: "WHO physical activity guidelines",
            url: "https://www.who.int/europe/news-room/fact-sheets/item/physical-activity",
            principle: "Match aerobic activity and effort to current capacity; regular activity matters. Walking is a valid aerobic activity.",
            limitation: "Weekly public-health guidance is not a prescription for one workout.")
    ]

    /// Approved principles, not new literature or executable remote instructions.
    /// Used by general education as well as candidate ranking.
    static var coachEducationContext: String {
        evidenceSources.map { source in
            source.id + ": " + source.principle + " Limitation: " + source.limitation
        }.joined(separator: "\n")
    }

    static func references(ids: [String]) -> [EvidenceSource] {
        let allowed = Set(ids)
        return evidenceSources.filter { allowed.contains($0.id) }
    }

    static func generalReferences(mode: ATHLTHCoachMode) -> [String] {
        switch mode {
        case .strength: return ["acsm-rt-2026", "exercise-variation-2022", "session-volume-2026"]
        case .running: return ["running-exposure-2025", "who-activity"]
        case .walking, .cycling, .rowing, .stairClimber: return ["who-activity"]
        case .circuit: return ["acsm-rt-2026", "advanced-rt-2026"]
        default: return []
        }
    }

    /// Narrow education fallback. No personal inference or numeric prescription.
    /// Only attach references to these reviewed, deterministic explanations.
    static func educationAnswer(_ question: String, norwegian: Bool) -> (answer: String, ids: [String], questions: [String])? {
        let q = question.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        func tr(_ en: String, _ no: String) -> String { norwegian ? no : en }
        guard !["skad", "smerte", "vondt", "syk", "feber", "svimmel", "gravid", "injur", "pain", "illness", "dizzy", "pregnan", "chest pain", "brystsmer", "besvim", "faint", "medisin", "medication", "operasjon", "surgery"].contains(where: { q.contains($0) }) else { return nil }
        let distance = q.range(of: #"\b\d+(?:[.,]\d+)?\s*km\b"#, options: .regularExpression) != nil
        let running = ["løp", "jogg", "running", "run "].contains { q.contains($0) }
        if distance && running && !["historikk", "statistikk", "snittpuls", "average heart rate", "history", "report", "rapport"].contains(where: { q.contains($0) }) {
            return (tr("A run at that distance can be an option if it matches your recent completed running and current capacity. If it is substantially longer than your familiar runs, consider a shorter easy run or run/walk. Without your training history I cannot determine whether that distance suits you today. An easy conversational effort is a reasonable starting option.",
                       "En løpetur på den distansen kan være et alternativ dersom den passer med det du nylig har løpt og kapasiteten din nå. Hvis den er vesentlig lengre enn de vanlige turene dine, vurder en kortere rolig tur eller en kombinasjon av løp og gange. Uten treningshistorikken din kan jeg ikke avgjøre om distansen passer i dag. Rolig pratetempo kan være et godt utgangspunkt."),
                    ["running-exposure-2025", "who-activity"],
                    [tr("How should I adapt the intensity?", "Hvordan bør jeg tilpasse intensiteten?")])
        }
        if ["til utmattelse", "til failure", "muskelutmattelse", "training to failure", "train to failure"].contains(where: { q.contains($0) }) {
            return (tr("Training to muscular failure is not required for strength or muscle growth. Choose repeatable working sets, appropriate effort and enough rest for the goal. More fatigue is not automatically a better workout.",
                       "Du trenger ikke trene til muskulær utmattelse for å øke styrke eller muskelmasse. Velg arbeidssett du kan gjennomføre med god kvalitet, passende innsats og nok pause for målet ditt. Mer utmattelse gir ikke automatisk en bedre økt."),
                    ["acsm-rt-2026"],
                    [tr("How can I choose the right rest?", "Hvordan velger jeg riktig pause?")])
        }
        return nil
    }

    static var rankingContext: String {
        "Use athlete-specific goals, repeatable movements, suitable volume, intensity and recovery. Choose appropriate rather than maximal difficulty. " +
        evidenceSources.map(\.principle).joined(separator: " ") +
        " Keep easy work easy. For circuit training, use no scheduled station rest or a short setup transition (typically 0–20 s); prescribe about 60–180 s between complete rounds according to effort, goal, experience and recovery needs. Preserve longer recovery when appropriate. Do not add a round pause after the final round. Never shorten necessary recovery to squeeze in additional work. Never infer medical safety or a safe load increase from absent evidence."
    }

    enum EndurancePreference: String, CaseIterable, Identifiable {
        case automatic, easy, steady, threshold, longEasy, intervals, hills
        static func choices(running: Bool, outdoors: Bool = false) -> [Self] {
            allCases.filter { choice in
                if choice == .hills { return running && outdoors }
                return running || choice != .threshold
            }
        }
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: return ATHLTHLocalization.choose(english: "Coach chooses", norwegian: "La Coach velge")
            case .easy: return ATHLTHLocalization.choose(english: "Easy / recovery", norwegian: "Rolig / restitusjon")
            case .steady: return ATHLTHLocalization.choose(english: "Steady endurance", norwegian: "Jevn utholdenhet")
            case .threshold: return ATHLTHLocalization.choose(english: "Threshold-oriented", norwegian: "Terskelorientert")
            case .hills: return ATHLTHLocalization.choose(english: "Controlled hills", norwegian: "Kontrollerte bakkedrag")
            case .longEasy: return ATHLTHLocalization.choose(english: "Longer easy session", norwegian: "Lengre rolig økt")
            case .intervals: return ATHLTHLocalization.choose(english: "Controlled intervals", norwegian: "Kontrollerte intervaller")
            }
        }
        var symbol: String {
            switch self {
            case .automatic: return "sparkles"
            case .easy: return "leaf"
            case .steady: return "heart"
            case .threshold: return "speedometer"
            case .hills: return "mountain.2"
            case .longEasy: return "clock"
            case .intervals: return "timer"
            }
        }
    }

    static func walkingRecipe(requested: Int, evidence: AerobicEvidence?,
                              preference: EndurancePreference) -> [WorkoutTemplateBlock] {
        let minutes = aerobicBudget(requested: requested, evidence: evidence)
        var result: [WorkoutTemplateBlock] = []
        func add(_ en: String, _ no: String, _ seconds: Int, _ phase: WorkoutPhaseKind, _ rpe: Int) {
            guard seconds > 0 else { return }
            var block = WorkoutTemplateBlock(sequence: result.count + 1, kind: .run,
                title: ATHLTHIntervalCardioExercise.walk.title,
                exerciseSlug: ATHLTHIntervalCardioExercise.walk.slug, distanceMeters: nil, repetitions: nil,
                durationSeconds: Double(seconds), targetWeightKilograms: nil,
                loadNote: nil, notes: ATHLTHLocalization.choose(english: en, norwegian: no), phase: phase)
            block.cardioActivity = .walking
            block.targetEffortRPE = rpe
            result.append(block)
        }
        let warm = min(180, minutes * 60 / 4)
        let cool = min(120, minutes * 60 / 4)
        let main = minutes * 60 - warm - cool
        add("Easy warm-up walk", "Rolig oppvarmingsgåing", warm, .warmup, 2)
        let resolved = endurancePurpose(preference, evidence: evidence)
        if resolved == .intervals && main >= 360 {
            let rounds = min(5, main / 180)
            for _ in 0..<rounds {
                add("Brisk walk", "Rask gange", 120, .main, 5)
                add("Easy walk", "Rolig gange", 60, .recovery, 2)
            }
            add("Steady walk", "Jevn gange", main - rounds * 180, .main, 3)
        } else {
            add("Steady walk", "Jevn gange", main, .main,
                resolved == .steady ? 4 : 3)
        }
        add("Easy cooldown walk", "Rolig avslutning", cool, .cooldown, 2)
        return result
    }

    static func selectedMuscleMatches(_ primary: String, groups: Set<String>) -> Set<String> {
        // Biceps femoris is a hamstring, not elbow flexor. Match its
        // anatomical name before broad aliases such as "biceps".
        let primary = primary.lowercased()
            .replacingOccurrences(of: "biceps_femoris", with: "hamstrings")
            .replacingOccurrences(of: "biceps-femoris", with: "hamstrings")
            .replacingOccurrences(of: "biceps femoris", with: "hamstrings")
        let keys: [String: [String]] = [
            "Legs": ["quadriceps", "quads", "hamstring", "calf", "gastrocnemius", "soleus", "adductor", "leg", "lår", "legg", "bein"],
            "Glutes": ["glute", "sete"], "Chest": ["chest", "pector", "bryst"],
            "Back": ["back", "latissimus", "trapezius", "rhomboid", "rygg"],
            "Shoulders": ["shoulder", "deltoid", "skulder"],
            "Arms": ["biceps", "triceps", "forearm", "upper arm", "arms", "armer", "underarm", "overarm"],
            "Biceps": ["biceps"],
            "Triceps": ["triceps", "elbow extensor", "albueekstensor"],
            "Core": ["abdom", "core", "oblique", "kjerne"]
        ]
        return Set(groups.filter { group in
            keys[group, default: []].contains(where: { primary.contains($0) })
        })
    }

    static func matchesExclusiveMuscleGoal(_ blocks: [WorkoutTemplateBlock], targets: Set<String>) -> Bool {
        guard !targets.isEmpty else { return true }
        let working = blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        return !working.isEmpty && working.allSatisfy { block in
            let primary = ATHLTHExerciseReferenceResolver.key(block.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? "")
            return !selectedMuscleMatches(primary, groups: targets).isEmpty
        }
    }

    /// Comparable direct sets only; do not count an exercise twice for
    /// matching aliases, or assign set equivalents to timed formats.
    static func directGoalSets(_ blocks: [WorkoutTemplateBlock], muscle: String) -> Int {
        blocks.reduce(0) { sum, block in
            guard block.kind == .exercise, block.resolvedPhase == .main,
                  block.groupID == nil, block.individualSetTargets?.isEmpty != false,
                  (block.repetitions ?? 0) > 0 else { return sum }
            let primary = ATHLTHExerciseReferenceResolver.key(block.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? "")
            return selectedMuscleMatches(primary, groups: [muscle]).isEmpty
                ? sum : sum + max(1, block.setCount ?? 1)
        }
    }

    static func reviewExplanation(mode: ATHLTHCoachMode) -> String {
        switch mode {
        case .strength:
            return ATHLTHLocalization.choose(english: "Review working sets, rest and exercise selection. Progress only when technique and recorded targets support it.", norwegian: "Kontroller arbeidssett, pauser og øvelsesvalg. Øk først når teknikk og gjennomførte mål støtter det.")
        case .running, .cycling, .rowing, .stairClimber, .walking:
            return ATHLTHLocalization.choose(english: "Review duration and intensity against your recent training and current capacity. Adjust effort to how you feel.", norwegian: "Kontroller varighet og intensitet mot nylig trening og nåværende kapasitet. Tilpass innsatsen til dagsformen.")
        default:
            return ATHLTHLocalization.choose(english: "Review the actual activity and targets before applying. Keep effort compatible with the rest of your plan.", norwegian: "Kontroller aktiviteten og målene før godkjenning. Tilpass belastningen til resten av planen.")
        }
    }
}

/// Shared Coach activity identity. WorkoutKind alone cannot distinguish
/// cycling, rowing and other tagged sports. Keep the universal engine schema.
enum ATHLTHCoachMode: String, CaseIterable, Identifiable {
    case strength, running, walking, cycling, rowing
    case stairClimber = "stairclimber"
    case hiit, circuit, functional, mobility, yoga, meditation, sports, other, custom

    var id: String { rawValue }
    var title: String {
        if self == .custom { return ATHLTHLocalization.choose(english: "Custom / hybrid", norwegian: "Egendefinert / hybrid") }
        return ATHLTHWorkoutSportMode(category: rawValue).title
    }
    var symbol: String {
        self == .custom ? "slider.horizontal.3" : ATHLTHWorkoutSportMode(category: rawValue).systemImage
    }
    var requiresLibraryRecipe: Bool { [.hiit, .functional, .sports, .other, .custom].contains(self) }

    static func classify(blocks: [WorkoutTemplateBlock], kind: WorkoutKind) -> Self {
        let profile = ATHLTHUnifiedActivityProfile(blocks: blocks, fallbackKind: kind)
        let main = blocks.filter { $0.resolvedPhase == .main && !$0.isRestOrActiveRecovery }
        let relevant = main.isEmpty ? blocks : main
        let efforts = relevant.filter { $0.kind == .exercise }
        if profile.category == "strength", !efforts.isEmpty,
           efforts.allSatisfy({ $0.groupKind == .circuit && $0.groupID != nil }) {
            return .circuit
        }
        if profile.category == "mobility" && relevant.contains(where: {
            $0.wellnessKind == .yoga || $0.activityTag?.lowercased() == "yoga"
        }) { return .yoga }
        if profile.category == "recovery" && relevant.contains(where: { $0.wellnessKind == .meditation }) { return .meditation }
        if profile.category == "treadmill" { return .running }
        return Self(rawValue: profile.category) ?? .custom
    }

    static func classify(_ workout: PlannedSession) -> Self {
        classify(blocks: workout.resolvedWorkoutBlocks, kind: workout.kind)
    }
}

/// One reusable allocation policy for any number of selected training modes.
/// Every selected mode has a positive share; rounding never loses a slot.
// Shared goal strategy. These are transparent planning preferences, not
// clinical thresholds or claims of an individually optimal prescription.
enum ATHLTHCoachGoalStrategy {
    enum Goal: String, CaseIterable {
        case hypertrophy, strength, endurance, fitness, mobility, wellbeing, weightManagement
    }

    static func goal(for outcome: ATHLTHAIProgramIntake.Outcome?) -> Goal? {
        switch outcome {
        case .buildMuscle: return .hypertrophy
        case .stronger: return .strength
        case .endurance: return .endurance
        case .betterFitness: return .fitness
        case .mobility: return .mobility
        case .wellbeing: return .wellbeing
        case .weightManagement: return .weightManagement
        case nil: return nil
        }
    }

    static func supports(_ mode: ATHLTHCoachMode, goal: Goal) -> Bool {
        switch goal {
        case .hypertrophy, .strength: return [.strength, .circuit].contains(mode)
        case .endurance: return [.running, .walking, .cycling, .rowing, .stairClimber].contains(mode)
        case .mobility: return [.mobility, .yoga].contains(mode)
        case .fitness, .weightManagement: return [.strength, .circuit, .running, .walking, .cycling, .rowing, .stairClimber, .functional, .sports, .hiit].contains(mode)
        case .wellbeing: return [.walking, .mobility, .yoga, .meditation, .strength, .cycling, .running].contains(mode)
        }
    }

    /// Advisory only. Preserve every selected activity and retain the user's
    /// relative preferences within each group. Never add a new mode.
    static func recommendedMix(_ input: [ATHLTHCoachMode: Int], goal: Goal?) -> [ATHLTHCoachMode: Int] {
        let weights = ATHLTHCoachModeAllocation.normalized(input)
        guard let goal, weights.count > 1 else { return weights }
        let main = weights.filter { supports($0.key, goal: goal) }
        let other = weights.filter { !supports($0.key, goal: goal) }
        guard !main.isEmpty, !other.isEmpty else { return weights }
        let current = main.values.reduce(0, +)
        let target = min(100 - 5 * other.count, max(current, 65, 5 * main.count))
        guard target > current else { return weights }
        // Reserve one 5% unit per selected mode before proportional allocation.
        func distribute(_ values: [ATHLTHCoachMode: Int], percent: Int) -> [ATHLTHCoachMode: Int] {
            let extra = ATHLTHCoachModeAllocation.targets(weights: values, total: percent / 5 - values.count)
            return values.mapValues { _ in 5 }.merging(extra.mapValues { $0 * 5 }, uniquingKeysWith: +)
        }
        return distribute(main, percent: target).merging(distribute(other, percent: 100 - target), uniquingKeysWith: +)
    }

    static func principle(_ goal: Goal) -> String {
        func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
        switch goal {
        case .hypertrophy: return tr("Prioritize relevant, recoverable working sets and comparable progression, not session length.", "Prioriter relevante arbeidssett, restitusjon og sammenlignbar progresjon fremfor øktlengde.")
        case .strength: return tr("Practise the target lift, prioritize quality sets and adequate rest. Increase load only with evidence.", "Prioriter måløvelsen, gode arbeidssett og tilstrekkelige pauser. Øk belastningen først når grunnlaget støtter det.")
        case .endurance: return tr("Build consistent activity and easy volume around demonstrated exposure; add intensity selectively.", "Bygg kontinuitet og rolig mengde ut fra dokumentert kapasitet. Legg inn intensitet selektivt.")
        case .fitness: return tr("Combine sustainable aerobic and strength work, separating demanding sessions when practical.", "Kombiner gjennomførbar utholdenhets- og styrketrening. Fordel krevende økter når det er praktisk.")
        case .mobility: return tr("Prefer regular, comfortable movement through relevant ranges; do not force painful positions.", "Prioriter regelmessig, komfortabel bevegelse i relevante bevegelsesutslag. Ikke press inn i smerte.")
        case .wellbeing: return tr("Prefer manageable, enjoyable activity with recovery; do not maximize fatigue.", "Prioriter overkommelig aktivitet du trives med, og restitusjon fremfor maksimal belastning.")
        case .weightManagement: return tr("Prioritize sustainable activity and strength maintenance. Do not infer weight change from exercise alone.", "Prioriter varig aktivitet og vedlikehold av styrke. Ikke anslå vektendring ut fra trening alene.")
        }
    }

    /// Keep approved adaptive suggestions inside the athlete's saved time budget.
    /// Unknown native duration cannot authorize a longer workout.
    static func respectsTimeLimit(_ workout: PlannedSession, preferences: ATHLTHSavedCoachPlanPreferences?) -> Bool {
        guard let preferences, !preferences.automaticDuration,
              let ceiling = preferences.requestedSessionMinutes else { return true }
        guard let estimate = ATHLTHWorkoutDurationEstimator.previewSeconds(for: workout.resolvedWorkoutBlocks,
            defaultActivity: workout.kind == .walking ? .walking : .running),
              estimate.isFinite else { return false }
        return estimate <= Double(ceiling * 60) && (workout.durationMinutes ?? ceiling + 1) <= ceiling
    }

    /// Hard constraints and explicit goal coverage. Soft dose, recovery
    /// and progression concerns are surfaced separately as review advice.
    static func qualityIssues(_ draft: AIProgramDraft, ceiling: Int?, targets: Set<String>,
                              exclusive: Bool, primary: Goal?, selected: Set<ATHLTHCoachMode>) -> [String] {
        let workouts = draft.weeks.flatMap(\.days).flatMap(\.sessions)
        var issues: [String] = []
        if let ceiling, workouts.contains(where: { item in
            guard let workout = item.authoredWorkout,
                  let estimate = ATHLTHWorkoutDurationEstimator.previewSeconds(for: workout.resolvedWorkoutBlocks,
                    defaultActivity: workout.kind == .walking ? .walking : .running) else { return true }
            return !estimate.isFinite || estimate > Double(ceiling * 60) ||
                (item.durationMinutes ?? ceiling + 1) > ceiling
        }) { issues.append("time_limit") }
        let actual = workouts.compactMap(\.authoredWorkout)
        if actual.count != workouts.count { issues.append("missing_native_workout") }
        let strength = actual.filter { $0.kind == .strength }
        if exclusive && !targets.isEmpty && strength.contains(where: {
            !ATHLTHUniversalCoachPolicy.matchesExclusiveMuscleGoal($0.resolvedWorkoutBlocks, targets: targets)
        }) { issues.append("unrelated_strength") }
        if !targets.isEmpty && !strength.isEmpty {
            let covered = strength.flatMap(\.resolvedWorkoutBlocks).filter { $0.kind == .exercise && $0.resolvedPhase == .main }
                .reduce(into: Set<String>()) { result, block in
                    let primary = ATHLTHExerciseReferenceResolver.key(block.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? "")
                    result.formUnion(ATHLTHUniversalCoachPolicy.selectedMuscleMatches(primary, groups: targets))
                }
            if !targets.isSubset(of: covered) { issues.append("missing_muscle_goal") }
        }
        if let primary, selected.contains(where: { supports($0, goal: primary) }),
           !actual.contains(where: { supports(ATHLTHCoachMode.classify($0), goal: primary) }) {
            issues.append("missing_primary_activity")
        }
        return issues
    }
}

enum ATHLTHCoachModeAllocation {
    static func targets(weights: [ATHLTHCoachMode: Int], total: Int) -> [ATHLTHCoachMode: Int] {
        let positive = weights.filter { $0.value > 0 }
        let sum = positive.values.reduce(0, +)
        guard total > 0, sum > 0 else { return [:] }
        var result = positive.mapValues { total * $0 / sum }
        let order = positive.keys.sorted {
            let lhs = total * positive[$0, default: 0] % sum
            let rhs = total * positive[$1, default: 0] % sum
            if lhs != rhs { return lhs > rhs }
            return $0.rawValue < $1.rawValue
        }
        for mode in order.prefix(total - result.values.reduce(0, +)) { result[mode, default: 0] += 1 }
        return result
    }

    static func normalized(_ weights: [ATHLTHCoachMode: Int]) -> [ATHLTHCoachMode: Int] {
        let positive = weights.filter { $0.value > 0 }
        guard !positive.isEmpty else { return [:] }
        let units = 20
        guard positive.count <= units else { return targets(weights: positive, total: 100) }
        if positive.values.reduce(0, +) == 100 && positive.values.allSatisfy({ $0.isMultiple(of: 5) }) {
            return positive
        }
        // Allocate whole 5% units, preserving proportions where possible.
        var allocation = targets(weights: positive, total: units)
        for mode in positive.keys.sorted(by: { $0.rawValue < $1.rawValue }) where allocation[mode, default: 0] == 0 {
            if let donor = allocation.keys.filter({ allocation[$0, default: 0] > 1 }).sorted(by: {
                let a = allocation[$0, default: 0], b = allocation[$1, default: 0]
                return a == b ? $0.rawValue < $1.rawValue : a > b
            }).first {
                allocation[donor, default: 0] -= 1
                allocation[mode] = 1
            }
        }
        return allocation.mapValues { $0 * 5 }
    }

    static func toggle(_ mode: ATHLTHCoachMode, in weights: [ATHLTHCoachMode: Int]) -> [ATHLTHCoachMode: Int] {
        var result = weights
        if result.removeValue(forKey: mode) == nil {
            result[mode] = max(1, 100 / (result.count + 1))
        }
        return normalized(result)
    }

    static func setting(_ mode: ATHLTHCoachMode, percent: Int,
                        in weights: [ATHLTHCoachMode: Int]) -> [ATHLTHCoachMode: Int] {
        guard weights[mode] != nil, weights.count > 1 else { return weights }
        let current = normalized(weights)
        let others = current.filter { $0.key != mode }
        let chosen = min(100 - others.count * 5, max(5, Int((Double(percent) / 5).rounded()) * 5))
        var result = targets(weights: others, total: (100 - chosen) / 5)
        for other in others.keys.sorted(by: { $0.rawValue < $1.rawValue }) where result[other, default: 0] == 0 {
            if let donor = result.keys.filter({ result[$0, default: 0] > 1 }).sorted(by: {
                let a = result[$0, default: 0], b = result[$1, default: 0]
                return a == b ? $0.rawValue < $1.rawValue : a > b
            }).first {
                result[donor, default: 0] -= 1
                result[other] = 1
            }
        }
        result = result.mapValues { $0 * 5 }
        result[mode] = chosen
        return result
    }

    static func remaining(weights: [ATHLTHCoachMode: Int], existing: [ATHLTHCoachMode: Int], slots: Int) -> [ATHLTHCoachMode: Int] {
        let full = targets(weights: weights, total: slots + existing.values.reduce(0, +))
        let deficits = full.map { ($0.key, max(0, $0.value - existing[$0.key, default: 0])) }
        let desired = Dictionary(uniqueKeysWithValues: deficits)
        return targets(weights: desired.values.contains(where: { $0 > 0 }) ? desired : weights, total: slots)
    }

    static func next(targets: [ATHLTHCoachMode: Int], counts: [ATHLTHCoachMode: Int], previous: ATHLTHCoachMode?) -> ATHLTHCoachMode? {
        let total = targets.values.reduce(0, +)
        let step = counts.values.reduce(0, +) + 1
        return targets.keys.filter { counts[$0, default: 0] < targets[$0, default: 0] }.sorted {
            let lhs = targets[$0, default: 0] * step - counts[$0, default: 0] * total
            let rhs = targets[$1, default: 0] * step - counts[$1, default: 0] * total
            if lhs != rhs { return lhs > rhs }
            if ($0 == previous) != ($1 == previous) { return $0 != previous }
            return $0.rawValue < $1.rawValue
        }.first
    }
}

/// Session-count distribution, not a percentage of minutes or intensity.
enum ATHLTHCoachActivityMix: String, CaseIterable, Identifiable {
    case inherit, strength, running, walking, strengthRunning, strengthWalking, runningWalking
    var id: String { rawValue }

    var title: String {
        let names: (String, String)
        switch self {
        case .inherit: names = ("Use plan preferences", "Bruk planens valg")
        case .strength: names = ("Strength only", "Kun styrke")
        case .running: names = ("Running only", "Kun løping")
        case .walking: names = ("Walking only", "Kun gåing")
        case .strengthRunning: names = ("Strength & running", "Styrke og løping")
        case .strengthWalking: names = ("Strength & walking", "Styrke og gåing")
        case .runningWalking: names = ("Running & walking", "Løping og gåing")
        }
        return ATHLTHLocalization.choose(english: names.0, norwegian: names.1)
    }

    var pair: (WorkoutKind, WorkoutKind)? {
        switch self {
        case .strengthRunning: return (.strength, .running)
        case .strengthWalking: return (.strength, .walking)
        case .runningWalking: return (.running, .walking)
        default: return nil
        }
    }

    func weights(primaryPercent: Int) -> [WorkoutKind: Int] {
        if let pair {
            let value = min(95, max(5, primaryPercent))
            return [pair.0: value, pair.1: 100 - value]
        }
        switch self {
        case .strength: return [.strength: 100]
        case .running: return [.running: 100]
        case .walking: return [.walking: 100]
        default: return [:]
        }
    }
}

/// Whole-plan quotas include the protected sessions that already exist.
/// Largest-remainder apportionment rounds to actual workout slots.
enum ATHLTHCoachActivityQuota {
    static func targets(weights: [WorkoutKind: Int], total: Int) -> [WorkoutKind: Int] {
        let positive = weights.filter { $0.value > 0 }
        let sum = positive.values.reduce(0, +)
        guard total > 0, sum > 0 else { return [:] }
        var result = positive.mapValues { total * $0 / sum }
        let order = positive.keys.sorted {
            let l = total * positive[$0, default: 0] % sum
            let r = total * positive[$1, default: 0] % sum
            if l != r { return l > r }
            if positive[$0] != positive[$1] { return positive[$0, default: 0] > positive[$1, default: 0] }
            return $0.rawValue < $1.rawValue
        }
        let remaining = total - result.values.reduce(0, +)
        for kind in order.prefix(remaining) { result[kind, default: 0] += 1 }
        return result
    }

    /// Interleave the remaining quota across dates, instead of completing
    /// every strength session before scheduling the first run.
    static func remainingTargets(weights: [WorkoutKind: Int], existing: [WorkoutKind: Int], slots: Int) -> [WorkoutKind: Int] {
        let full = targets(weights: weights, total: slots + existing.values.reduce(0, +))
        let deficits = full.map { kind, total in (kind, max(0, total - existing[kind, default: 0])) }
        let positive = Dictionary(uniqueKeysWithValues: deficits)
        return targets(weights: positive, total: slots)
    }

    static func nextSpread(targets: [WorkoutKind: Int], counts: [WorkoutKind: Int],
                           previous: WorkoutKind?) -> WorkoutKind? {
        let total = targets.values.reduce(0, +)
        let step = counts.values.reduce(0, +) + 1
        guard total > 0 else { return nil }
        return targets.keys.filter { counts[$0, default: 0] < targets[$0, default: 0] }.sorted {
            let l = targets[$0, default: 0] * step - counts[$0, default: 0] * total
            let r = targets[$1, default: 0] * step - counts[$1, default: 0] * total
            if l != r { return l > r }
            if ($0 == previous) != ($1 == previous) { return $0 != previous }
            return $0.rawValue < $1.rawValue
        }.first
    }

    static func next(weights: [WorkoutKind: Int], targets: [WorkoutKind: Int],
                     counts: [WorkoutKind: Int], previous: WorkoutKind?) -> WorkoutKind? {
        weights.keys.filter { weights[$0, default: 0] > 0 }.sorted {
            let l = targets[$0, default: 0] - counts[$0, default: 0]
            let r = targets[$1, default: 0] - counts[$1, default: 0]
            if l != r { return l > r }
            if ($0 == previous) != ($1 == previous) { return $0 != previous }
            return weights[$0, default: 0] > weights[$1, default: 0]
                || (weights[$0] == weights[$1] && $0.rawValue < $1.rawValue)
        }.first
    }
}

/// Explicit scope-specific training preference, not a replacement for the
/// athlete's weekly frequency, availability or equipment constraints.
enum ATHLTHCoachSessionFocus: String, CaseIterable, Identifiable {
    case automatic, strength, fullBody, upperBody, lowerBody, chest, back, shoulders, arms, glutes, core
    case running, endurance, speed, walking

    var id: String { rawValue }
    var title: String {
        let names: (String, String)
        switch self {
        case .automatic: names = ("Let Coach choose", "La Coach velge")
        case .strength: names = ("Strength", "Styrke")
        case .fullBody: names = ("Full body", "Fullkropp")
        case .upperBody: names = ("Upper body", "Overkropp")
        case .lowerBody: names = ("Lower body", "Underkropp / bein")
        case .chest: names = ("Chest & triceps", "Bryst og triceps")
        case .back: names = ("Back & biceps", "Rygg og biceps")
        case .shoulders: names = ("Shoulders", "Skuldre")
        case .arms: names = ("Arms", "Armer")
        case .glutes: names = ("Glutes & hamstrings", "Sete og bakside lår")
        case .core: names = ("Core & stability", "Mage og kjerne")
        case .running: names = ("Running", "Løping")
        case .endurance: names = ("Running endurance", "Utholdenhet / rolig løping")
        case .speed: names = ("Running speed", "Fart / intervall")
        case .walking: names = ("Walking", "Gåing")
        }
        return ATHLTHLocalization.choose(english: names.0, norwegian: names.1)
    }

    func resolvedFocus(_ fallback: TrainingFocus) -> TrainingFocus {
        switch self {
        case .automatic: return fallback
        case .running, .endurance, .speed: return .running
        case .walking: return .walking
        default: return .strength
        }
    }

    var isSpecific: Bool {
        ![Self.automatic, .strength, .running, .walking].contains(self)
    }

    func matches(_ blueprint: TrainingPlanCatalogSessionBlueprint) -> Bool {
        switch self {
        case .fullBody: return [.fullBodyA, .fullBodyC, .home].contains(blueprint)
        case .upperBody: return [.upperBody, .push, .pull].contains(blueprint)
        case .lowerBody: return [.lowerBody, .legs, .quads, .glutes].contains(blueprint)
        case .chest: return [.chest, .push].contains(blueprint)
        case .back: return [.back, .pull].contains(blueprint)
        case .shoulders: return blueprint == .shouldersCore
        case .arms: return blueprint == .arms
        case .glutes: return blueprint == .glutes
        case .core: return [.core, .shouldersCore].contains(blueprint)
        case .endurance: return [.easyRun, .longRun].contains(blueprint)
        case .speed: return [.intervalRun, .tempoRun, .hillRun].contains(blueprint)
        default: return true
        }
    }
}

/// Rank validated candidates against actual dated workout history. Penalize
/// nearby repetition rather than forcing variation even when the focus has
/// only one safe recipe. Calendar positions are relative to plan start.
enum ATHLTHCoachScheduleVariety {
    static func position(key: Int, startWeekday: Int) -> Int {
        let day = (key - 1) % 7 + 1
        return ((key - 1) / 7) * 7 + (day - startWeekday + 7) % 7
    }

    static func secondaryMuscleKeys(_ blocks: [WorkoutTemplateBlock]) -> Set<String> {
        Set(blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }.flatMap {
            ($0.exerciseSnapshot?.secondaryMuscles ?? []).map(ATHLTHExerciseReferenceResolver.key)
        }.filter { !$0.isEmpty })
    }

    static func muscleKeys(_ blocks: [WorkoutTemplateBlock]) -> Set<String> {
        Set(blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }.flatMap { block in
            (block.exerciseSnapshot?.primaryMuscles ?? []).map {
                ATHLTHExerciseReferenceResolver.key(String(describing: $0))
            }
        }.filter { !$0.isEmpty })
    }

    static func musclePenalty(_ muscles: Set<String>, at position: Int,
                              history: [Int: Set<String>]) -> Int {
        guard !muscles.isEmpty else { return 0 }
        return history.reduce(0) { result, entry in
            let distance = abs(entry.key - position)
            guard distance == 1 || distance == 2 else { return result }
            return result + muscles.intersection(entry.value).count * (distance == 1 ? 18 : 5)
        }
    }

    static func goalBonus(_ goal: String, title: String, exerciseNames: [String]) -> Int {
        let words = goal.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let aliases = ["knebøy": "squat", "benkpress": "bench press", "markløft": "deadlift",
                       "armhevinger": "push up", "pullups": "pull up", "planke": "plank"]
        let text = ATHLTHExerciseReferenceResolver.key(([title] + exerciseNames).joined(separator: " "))
        let terms = Set(words.filter { $0.count >= 4 }.map { ATHLTHExerciseReferenceResolver.key(aliases[$0] ?? $0) })
        return min(30, terms.filter { !$0.isEmpty && text.contains($0) }.count * 15)
    }

    static func penalty(title: String, exerciseNames: [String], at position: Int,
                        history: [(position: Int, sessions: [String])]) -> Int {
        let titleKey = ATHLTHExerciseReferenceResolver.key(title)
        let names = Set(exerciseNames.map(ATHLTHExerciseReferenceResolver.key).filter { !$0.isEmpty })
        var total = 0
        for day in history {
            let distance = abs(day.position - position)
            guard distance > 0, distance <= 7 else { continue }
            for session in day.sessions {
                let existingTitle = String(session.split(separator: ":", maxSplits: 1).first ?? "")
                if ATHLTHExerciseReferenceResolver.key(existingTitle) == titleKey {
                    total += distance <= 2 ? 100 : 18
                }
                if distance <= 2 {
                    let normalized = ATHLTHExerciseReferenceResolver.key(session)
                    total += names.filter { normalized.contains($0) }.count * (distance == 1 ? 12 : 4)
                }
            }
        }
        return total
    }
}

struct AIProgramExistingDay: Codable, Hashable {
    let weekNumber: Int
    let dayIndex: Int
    let dayTitle: String
    let existingSessions: [String]
}

struct AIProgramRequest: Encodable {
    let mode: String
    let startDate: String
    let weekCount: Int
    let sessionsPerWeek: Int
    let aiChoosesFrequency: Bool
    let preferredDays: [Int]
    let sessionDurationMinutes: Int
    /// Explicit permission for Coach to vary each session's length.
    var aiChoosesDuration: Bool = false
    /// If true, Coach varies the weekly workout mix and progression.
    var varyWeeks: Bool = false
    /// Self-reported experience is a ceiling for automatic frequency only.
    var trainingExperience: String? = nil
    var reportedWeeklySessions: Int? = nil
    var extraRecovery: Bool = false
    /// Local derived signal; applies only to the opening week, never
    /// predicts a future readiness measurement.
    var initialRecovery: Bool = false
    var targetDate: String? = nil
    /// Only the language code is sent; no locale-specific personal data.
    var language: String = Locale.current.language.languageCode?.identifier ?? "no"
    let userNotes: String
    // Defaults preserve existing non-injury plan-generation call sites.
    var injurySafetyNotes: String? = nil
    var excludedMovements: [String]? = nil
    /// Non-sensitive equipment exclusions must reach the generator
    /// independently of the truncated notes field.
    var unavailableEquipment: [String]? = nil
    // Optional, explicitly consented training-derived signals. Nothing is uploaded
    // until Coach History access is enabled by the athlete.
    var coachStrengthContext: ATHLTHCoachStrengthIntelligence.Snapshot? = nil
    /// Only public, bundled ATHLTH exercise names may be supplied. Never send
    /// account-owned/private exercise names without the user's permission.
    var allowedExerciseNames: [String]? = nil
    let goals: [AIProgramGoalInput]
    let existingDays: [AIProgramExistingDay]
}

struct AIProgramDraft: Codable, Hashable {
    let title: String
    let summary: String
    let weeks: [AIProgramDraftWeek]

    var sessionCount: Int {
        weeks.reduce(0) { total, week in
            total + week.days.reduce(0) { $0 + $1.sessions.count }
        }
    }

    func makeTrainingPlan(
        ownerID: UUID,
        startDate: Date,
        visibility: ProfileVisibility = .privateOnly,
        exerciseLibrary: [ExerciseLibraryEntry] = []
    ) -> TrainingPlan {
        let dayTitles = [
            "Monday", "Tuesday", "Wednesday", "Thursday",
            "Friday", "Saturday", "Sunday"
        ]

        // AI draft day indices are selected calendar weekdays (Mon=1),
        // whereas persisted plan indices are relative to the start date.
        // The same translation is already used by the manual plan builder.
        let normalizedWeeks = weeks.enumerated().map { weekOffset, week in
            let byDayIndex = Dictionary(
                uniqueKeysWithValues: week.days.map { day in
                    (
                        ATHLTHTrainingPlanSchedule.relativeDayIndex(
                            forCalendarWeekday: day.dayIndex,
                            planStart: startDate
                        ),
                        day
                    )
                }
            )

            let days = (1...7).map { dayIndex -> TrainingPlanDay in
                let generatedDay = byDayIndex[dayIndex]
                let weekday = ATHLTHTrainingPlanSchedule.calendarWeekdayIndex(
                    forRelativeDayIndex: dayIndex, planStart: startDate
                )

                return TrainingPlanDay(
                    id: UUID(),
                    dayIndex: dayIndex,
                    title: generatedDay?.title ?? dayTitles[weekday - 1],
                    sessions: generatedDay?.sessions.map {
                        $0.makePlannedSession(exerciseLibrary: exerciseLibrary)
                    } ?? []
                )
            }

            return TrainingPlanWeek(
                id: UUID(),
                weekNumber: weekOffset + 1,
                title: week.title.isEmpty
                    ? "Week \(weekOffset + 1)"
                    : week.title,
                days: days
            )
        }

        return TrainingPlan(
            id: UUID(),
            ownerID: ownerID,
            title: title,
            summary: summary,
            visibility: visibility,
            version: 1,
            weeks: normalizedWeeks,
            tags: ["ai-generated"],
            createdAt: Date(),
            updatedAt: Date(),
            startDate: Calendar.current.startOfDay(for: startDate)
        )
    }
}

extension AIProgramDraft {
    /// An AI proposal must show the same user-authored sessions that will be
    /// saved. This is only a readable preview projection: structured blocks
    /// themselves are applied to the TrainingPlan before persistence.
    /// The weekly structure was selected *before* opening Coach. Retain it
    /// even when the model returns a different title/activity or extra slots.
    /// For a matching activity, preserve AI-generated exercise suggestions.
    /// For a mismatched activity, never attach incompatible strength exercises
    /// to an athlete-selected run (or vice versa).
    func honoringWeekdayChoices(
        _ choices: [Int: ATHLTHPlanDayPreference],
        protectedDays: Set<Int> = []
    ) -> AIProgramDraft {
        guard !choices.isEmpty else { return self }
        let updated = weeks.map { week -> AIProgramDraftWeek in
            let days = week.days.map { day -> AIProgramDraftDay in
                guard let preference = choices[day.dayIndex],
                      !protectedDays.contains(day.dayIndex) else {
                    return day
                }
                let proposed = day.sessions.first
                let sameKind = proposed?.kind == preference.kind.rawValue
                let matched = AIProgramDraftSession(
                    title: preference.title,
                    kind: preference.kind.rawValue,
                    durationMinutes: min(max(preference.durationMinutes, 5), 240),
                    targetDistanceKilometers: sameKind
                        ? proposed?.targetDistanceKilometers : nil,
                    targetPaceSecondsPerKilometer: sameKind
                        ? proposed?.targetPaceSecondsPerKilometer : nil,
                    notes: sameKind ? proposed?.notes : nil,
                    exercises: sameKind ? (proposed?.exercises ?? []) : [],
                    blocks: sameKind ? proposed?.blocks : nil
                )
                return AIProgramDraftDay(
                    dayIndex: day.dayIndex, title: day.title,
                    sessions: [matched]
                )
            }
            return AIProgramDraftWeek(
                weekNumber: week.weekNumber, title: week.title, days: days
            )
        }
        return AIProgramDraft(title: title, summary: summary, weeks: updated)
    }

    func displayingLockedWorkouts(
        _ locked: [Int: ATHLTHPlanStructuredWorkoutBlueprint]
    ) -> AIProgramDraft {
        guard !locked.isEmpty else { return self }
        let updated = weeks.map { week -> AIProgramDraftWeek in
            let days = week.days.map { day -> AIProgramDraftDay in
                guard let workout = locked[day.dayIndex], workout.isValid else {
                    return day
                }
                let planned = AIProgramDraftSession(
                    title: workout.title,
                    kind: workout.kind.rawValue,
                    durationMinutes: workout.durationMinutes,
                    targetDistanceKilometers: nil,
                    targetPaceSecondsPerKilometer: nil,
                    notes: ATHLTHLocalization.choose(
                        english: "Detailed ATHLTH Studio workout is kept when saving.",
                        norwegian: "Detaljert ATHLTH Studio-økt beholdes ved lagring."
                    ),
                    exercises: []
                )
                return AIProgramDraftDay(
                    dayIndex: day.dayIndex,
                    title: day.title,
                    sessions: [planned]
                )
            }
            return AIProgramDraftWeek(
                weekNumber: week.weekNumber,
                title: week.title,
                days: days
            )
        }
        return AIProgramDraft(title: title, summary: summary, weeks: updated)
    }
}

struct AIProgramDraftWeek: Codable, Hashable {
    let weekNumber: Int
    let title: String
    let days: [AIProgramDraftDay]
}

struct AIProgramDraftDay: Codable, Hashable {
    let dayIndex: Int
    let title: String
    let sessions: [AIProgramDraftSession]
}

struct AIProgramDraftSession: Codable, Hashable {
    let title: String
    let kind: String
    let durationMinutes: Int?
    let targetDistanceKilometers: Double?
    let targetPaceSecondsPerKilometer: Double?
    let notes: String?
    let exercises: [AIProgramDraftExercise]
    /// Optional for older deployed Coach functions and stored drafts.
    var blocks: [AIProgramDraftStep]? = nil
    /// Full ATHLTH engine recipe saved by the shared Basic/Advanced editor.
    /// The AI proposal is still private until the whole plan is approved.
    /// Keeping the real PlannedSession preserves groups, sets, audio, route
    /// and exercise IDs that AIProgramDraftStep cannot represent losslessly.
    var authoredWorkout: PlannedSession? = nil
    /// Generated selection rationale, kept in the proposal rather than
    /// polluting the athlete's own workout notes. Older drafts decode nil.
    var coachReason: String? = nil

    var visibleExerciseCount: Int {
        if let authoredWorkout {
            let blocks = authoredWorkout.resolvedWorkoutBlocks
            return Set(blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
                .map { $0.exerciseID?.uuidString ??
                    ATHLTHExerciseReferenceResolver.key($0.title) }).count
        }
        return exercises.count
    }

    func makePlannedSession(
        exerciseLibrary: [ExerciseLibraryEntry] = []
    ) -> PlannedSession {
        // User-authored Basic/Advanced edits are already a validated ATHLTH
        // workout. Do not downgrade them through the compact AI contract.
        if let authoredWorkout { return authoredWorkout }
        var workout = PlannedSession(
            id: UUID(),
            title: title,
            kind: WorkoutKind(rawValue: kind) ?? .custom,
            scheduledStart: nil,
            durationMinutes: durationMinutes,
            targetDistanceKilometers: targetDistanceKilometers,
            targetPaceSecondsPerKilometer: targetPaceSecondsPerKilometer,
            routeID: nil,
            exercises: exercises.map {
                $0.makePlannedExercise(in: exerciseLibrary)
            },
            notes: notes
        )
        let resolved = (blocks ?? []).prefix(100).enumerated().compactMap {
            index, step in step.plannedBlock(
                sequence: index + 1, kind: workout.kind
            )
        }

        // ATHLTH Advanced executes a single ordered timeline. AI strength
        // responses may provide exercise sets without per-set blocks. Project
        // these through the SAME bridge used by manually planned sessions
        // so sets, rests, exercise references and RPE are not discarded.
        // Avoid executing both the AI exercise list and its projected copy.
        if workout.kind == .strength, !workout.exercises.isEmpty {
            let strengthBlocks = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
            if strengthBlocks.contains(where: { $0.kind == .exercise }) {
                ATHLTHUnifiedWorkout.apply(
                    blocks: strengthBlocks, title: workout.title,
                    routeID: workout.routeID,
                    estimatedMinutes: workout.durationMinutes, to: &workout
                )
            }
            return workout
        }

        let compatibleBlocks = resolved.filter { block in
            if workout.kind == .running || workout.kind == .walking {
                return block.kind == .run || block.kind == .rest ||
                    block.kind == .note
            }
            return true
        }
        if compatibleBlocks.contains(where: {
            $0.kind == .run || $0.kind == .exercise
        }) {
            ATHLTHUnifiedWorkout.apply(
                blocks: compatibleBlocks, title: workout.title,
                routeID: workout.routeID,
                estimatedMinutes: workout.durationMinutes, to: &workout
            )
        } else if workout.kind == .running || workout.kind == .walking {
            // A steady/easy run without explicit AI blocks is a valid Basic
            // prescription. Convert its real duration/distance into a
            // single runnable ATHLTH main block, not an empty placeholder.
            let steady = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
            if steady.contains(where: { $0.kind == .run }) {
                ATHLTHUnifiedWorkout.apply(
                    blocks: steady, title: workout.title,
                    routeID: workout.routeID,
                    estimatedMinutes: workout.durationMinutes, to: &workout
                )
            }
        }
        return workout
    }
}

/// A validated, explicit chronological AI workout step. The model never has
/// to invent a UUID or an exercise weight; missing targets remain nil.
struct AIProgramDraftStep: Codable, Hashable {
    let title: String
    let kind: String
    let phase: String
    let durationSeconds: Double?
    let distanceMeters: Double?
    let repetitions: Int?
    let targetPaceSecondsPerKilometer: Double?
    let treadmillInclinePercent: Double?
    let targetHeartRateZone: Int?
    let targetEffortRPE: Int?
    let notes: String?

    func plannedBlock(sequence: Int, kind workoutKind: WorkoutKind) -> WorkoutTemplateBlock? {
        guard let blockKind = WorkoutTemplateBlockKind(rawValue: kind),
              let resolvedPhase = WorkoutPhaseKind(rawValue: phase),
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        var block = WorkoutTemplateBlock(
            sequence: sequence, kind: blockKind,
            title: String(title.prefix(120)), exerciseSlug: nil,
            distanceMeters: distanceMeters.flatMap { $0.isFinite && $0 > 0 ? $0 : nil },
            repetitions: repetitions.flatMap { (1...100).contains($0) ? $0 : nil },
            durationSeconds: durationSeconds.flatMap { $0.isFinite && $0 > 0 ? $0 : nil },
            targetWeightKilograms: nil, loadNote: nil,
            notes: notes.map { String($0.prefix(500)) }, phase: resolvedPhase,
            targetPaceSecondsPerKilometer: targetPaceSecondsPerKilometer.flatMap {
                $0.isFinite && (120...1200).contains($0) ? $0 : nil
            },
            targetHeartRateZone: targetHeartRateZone.flatMap {
                (1...5).contains($0) ? $0 : nil
            }
        )
        block.targetEffortRPE = targetEffortRPE.flatMap {
            (1...10).contains($0) ? $0 : nil
        }
        block.treadmillInclinePercent = treadmillInclinePercent.flatMap {
            $0.isFinite && (0...20).contains($0) ? $0 : nil
        }
        if blockKind == .run {
            block.cardioActivity = workoutKind == .walking ? .walking : .running
            block.isIndoor = block.treadmillInclinePercent != nil
        } else if blockKind == .exercise {
            // The unified editor/executor needs exercise identity for AI
            // strength blocks just as it does for manually added exercises.
            // Preserve the generated name without inventing a library ID.
            block.exerciseSnapshot = ExerciseSnapshot(
                name: String(title.prefix(120)),
                instructions: [], primaryMuscles: [],
                equipment: [], imageURL: nil
            )
        }
        return block
    }
}

struct AIProgramDraftExercise: Codable, Hashable {
    let name: String
    let sets: Int
    let reps: Int?
    let targetRPE: Double?
    let restSeconds: Int?
    let notes: String?

    func makePlannedExercise(
        in library: [ExerciseLibraryEntry] = []
    ) -> PlannedExercise {
        // Match canonical licensed/ATHLTH exercises only when unambiguous.
        // Never guess a user-created movement from a similar title or
        // substitute equipment variants based on fuzzy name similarity.
        let normalized = ATHLTHExerciseReferenceResolver.key(name)
        let exact = library.filter {
            ($0.source == .repDB || $0.source == .athlthCatalog) &&
            ATHLTHExerciseReferenceResolver.key($0.canonicalName) == normalized
        }
        let alias = ATHLTHExerciseReferenceResolver.nativeSourceIdentifier(
            for: name
        )
        let native = exact.isEmpty ? library.filter {
            $0.source == .athlthCatalog && $0.sourceIdentifier == alias
        } : []
        let matched = exact.count == 1 ? exact[0] :
            native.count == 1 ? native[0] : nil
        let snapshot: ExerciseSnapshot
        if let matched {
            snapshot = ExerciseSnapshot(
                name: matched.canonicalName,
                instructions: matched.exercise.instructions,
                primaryMuscles: matched.exercise.primaryMuscles,
                secondaryMuscles: matched.exercise.secondaryMuscles,
                equipment: matched.exercise.equipment,
                imageURL: matched.exercise.imageURL
            )
        } else {
            snapshot = ExerciseSnapshot(
                name: name, instructions: [], primaryMuscles: [],
                equipment: [], imageURL: nil
            )
        }

        return PlannedExercise(
            id: UUID(), exerciseID: matched?.id,
            embeddedExercise: snapshot,
            sets: max(sets, 1), reps: reps, targetWeightKilograms: nil,
            targetRPE: targetRPE, restSeconds: restSeconds, notes: notes
        )
    }
}

private enum LocalPlanningRecipeError: LocalizedError {
    case noCompatibleRecipe
    case missingMode(String)
    case unresolvedRestrictions

    var errorDescription: String? {
        if case .missingMode(let mode) = self {
            return ATHLTHLocalization.choose(english: "No valid library workout for \(mode). Choose another mode or add an appropriate workout.", norwegian: "Ingen gyldig økt i biblioteket for \(mode). Velg en annen treningsform eller legg til en passende økt.")
        }
        if case .unresolvedRestrictions = self {
            return ATHLTHLocalization.choose(
                english: "Coach cannot safely interpret the injury or limitation as an exercise exclusion. Use a professionally reviewed workout or clarify the restrictions before generating a plan.",
                norwegian: "Coach kan ikke tolke skaden eller begrensningen sikkert som et øvelsesfilter. Bruk en faglig vurdert økt eller avklar begrensningene før planen genereres.")
        }
        return ATHLTHLocalization.choose(
            english: "No executable workout in the library matches your training focus and available equipment. Check the equipment or exercise selection.",
            norwegian: "Ingen gyldig treningsøkt i biblioteket passer treningsfokuset og tilgjengelig utstyr. Kontroller utstyr eller øvelsesvalg.")
    }
}

@MainActor
final class AIProgramService {
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    /// Local by default. Separately confirmed, non-personalized strength,
    /// running and walking planning may rank official recipes with PCC. The deterministic
    /// scheduler and final draft validation always own the actual prescription.
    func generate(
        _ request: AIProgramRequest, library: [ExerciseLibraryEntry],
        savedWorkouts: [PlannedSession], focus: TrainingFocus,
        gymAvailable: Bool, allowedEquipment: Set<String> = [], selectedDateKeys: Set<Int>? = nil,
        sessionFocus: ATHLTHCoachSessionFocus = .automatic,
        replacingDateKeys: Set<Int> = [],
        plannedMusclesByDate: [Int: Set<String>] = [:],
        sessionGoal: String = "",
        activityWeights: [WorkoutKind: Int] = [:],
        plannedKindsByDate: [Int: [WorkoutKind]] = [:],
        recentCompletedSessions: [(position: Int, sessions: [String])] = [],
        recentCompletedMuscles: [Int: Set<String>] = [:],
        modeWeights: [ATHLTHCoachMode: Int] = [:],
        plannedModesByDate: [Int: [ATHLTHCoachMode]] = [:],
        trainingGoal: String = "",
        recentLongestByMode: [ATHLTHCoachMode: Int] = [:],
        plannedDemandingKeys: Set<Int> = [],
        verifiedDropSetLoads: [String: Double] = [:],
        aerobicEvidence: [ATHLTHCoachMode: ATHLTHUniversalCoachPolicy.AerobicEvidence] = [:],
        bikeEquipmentConfirmed: Bool = false,
        singleWorkoutTraditionalOnly: Bool = false,
        singleWorkoutWarmup: Bool = false,
        singleWorkoutSkipWarmup: Bool = false,
        singleWorkoutSuggestWeights: Bool = true,
        singleWorkoutSkipCooldown: Bool = false,
        singleWorkoutPreviousTitle: String? = nil,
        singleWorkoutIntensity: ATHLTHUniversalCoachPolicy.SessionIntensity = .automatic,
        singleWorkoutExercisePreference: ATHLTHUniversalCoachPolicy.ExercisePreference = .balanced,
        singleWorkoutVariation: ATHLTHUniversalCoachPolicy.SessionVariation = .automatic,
        singleWorkoutFlexibleDuration: Bool = false,
        singleWorkoutCooldownJog: Bool = false,
        singleWorkoutStretching: Bool = false,
        composeSingleWorkout: Bool = false,
        selectedMuscleGroups: Set<String> = [],
        goalFocusedPlan: Bool = false,
        primaryGoalStrategy: ATHLTHCoachGoalStrategy.Goal? = nil,
        secondaryGoalStrategies: [ATHLTHCoachGoalStrategy.Goal] = [],
        includesComplementaryTraining: Bool = false,
        endurancePreference: ATHLTHUniversalCoachPolicy.EndurancePreference = .automatic,
        singleWorkoutIndoors: Bool? = nil,
        outdoorSharePercent: Int? = nil,
        favoriteExerciseIDs: Set<UUID> = [],
        excludedExerciseIDs: Set<UUID> = [],
        strengthHistory: [StrengthWorkoutLog] = [],
        recoveryMuscles: [RecoveryAIMuscleInput] = [],
        cloudRankingConsent: (() -> Bool)? = nil,
        onRankingProvider: ((ATHLTHIntelligenceProvider) -> Void)? = nil
    ) async throws -> AIProgramDraft {
        guard (1...52).contains(request.weekCount),
              (1...7).contains(request.sessionsPerWeek),
              !library.isEmpty else { throw AIProgramError.invalidRequest }
        let allowedDays = Set(request.preferredDays.filter { (1...7).contains($0) })
        guard !allowedDays.isEmpty else { throw AIProgramError.invalidRequest }
        let excludedIDs = Set(excludedExerciseIDs.map { ATHLTHCoachPreferences.canonicalExerciseID($0) })
        // Imported community content is available for explicit editing, but
        // is never silently promoted into an automatically generated recipe.
        let availableIDs = Set(library.filter {
            $0.exercise.sharedSourceExerciseID == nil && !excludedIDs.contains(ATHLTHCoachPreferences.canonicalExerciseID($0.id))
        }.map(\.id))
        let excluded = Set((request.excludedMovements ?? []).map(ATHLTHExerciseReferenceResolver.key))
        let unavailable = Set((request.unavailableEquipment ?? []).map(ATHLTHExerciseReferenceResolver.key))
        let bodyweight = Set(["bodyweight", "body weight", "none", "no equipment", "kroppsvekt"].map(ATHLTHExerciseReferenceResolver.key))
        let explicitGear = Set(allowedEquipment.map(ATHLTHExerciseReferenceResolver.key))
        let permittedGear = bodyweight.union(explicitGear)
        func acceptsGear(_ gear: Set<String>) -> Bool {
            guard unavailable.isDisjoint(with: gear) else { return false }
            if !explicitGear.isEmpty || !gymAvailable {
                return !gear.isEmpty && gear.isSubset(of: permittedGear)
            }
            return true
        }
        let cardioLibrary = library.filter { availableIDs.contains($0.id) && $0.exercise.origin == .publicCatalog }
        let warmupLibrary = library.filter { entry in
            guard availableIDs.contains(entry.id), entry.exercise.origin == .publicCatalog else { return false }
            let name = ATHLTHExerciseReferenceResolver.key(entry.canonicalName)
            guard !excluded.contains(where: { !$0.isEmpty && name.contains($0) }) else { return false }
            if entry.sourceIdentifier == ATHLTHFreeStrengthRecipePolicy.sourceSlug { return true }
            return acceptsGear(Set(entry.exercise.equipment.map(ATHLTHExerciseReferenceResolver.key)))
        }
        let minutes = min(180, max(5, request.sessionDurationMinutes))
        let minuteCeiling = ATHLTHUniversalCoachPolicy.sessionMinuteCeiling(minutes, flexible: composeSingleWorkout && singleWorkoutFlexibleDuration)
        let selectedEndurance = singleWorkoutIntensity.endurance(endurancePreference, recovery: request.extraRecovery)
        let effortCeiling = request.extraRecovery ? 6 : singleWorkoutIntensity.effortCeiling
        let focusKey = sessionFocus.resolvedFocus(focus).rawValue.lowercased()
        let isRunning = focusKey == "running"
        let isWalking = focusKey == "walking"
        let isStrength = focusKey == "strength"
        let isMixed = focusKey == "hybrid" || focusKey == "generalfitness"
        let distributed = (modeWeights.isEmpty
            ? Dictionary(uniqueKeysWithValues: activityWeights.compactMap { pair in
                ATHLTHCoachMode(rawValue: pair.key.rawValue).map { ($0, pair.value) }
            }) : modeWeights).filter { $0.value > 0 }

        // Unstructured medical restrictions cannot be made safe by a generic
        // fallback. Ask the athlete to resolve them instead of inventing advice.
        if request.injurySafetyNotes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false &&
            excluded.isEmpty { throw LocalPlanningRecipeError.unresolvedRestrictions }

        // Circuit is a method of resistance training when not explicitly
        // allocated its own share. Preserve separately selected circuit quotas.
        func quotaMode(_ workout: PlannedSession) -> ATHLTHCoachMode {
            let actual = ATHLTHCoachMode.classify(workout)
            return actual == .circuit && distributed[.circuit] == nil && distributed[.strength] != nil
                ? .strength : actual
        }
        let targetMuscles = selectedMuscleGroups.subtracting(["Full body"])
        let hasSpecificMuscleGoal = goalFocusedPlan && !composeSingleWorkout &&
            !selectedMuscleGroups.contains("Full body") && !targetMuscles.isEmpty
        let strictMuscleGoal = hasSpecificMuscleGoal && !includesComplementaryTraining
        let strengthIntent = ATHLTHUniversalCoachPolicy.strengthIntent(
            sessionGoal: sessionGoal, trainingGoal: trainingGoal)
        let locked = Set(request.existingDays.filter { !$0.existingSessions.isEmpty }.map {
            ($0.weekNumber - 1) * 7 + $0.dayIndex
        })
        let automaticFrequency = request.aiChoosesFrequency && request.mode == "generate" && selectedDateKeys == nil
        // Running or walking history is not proof of tolerance for frequent
        // strength sessions (or vice versa). Use evidence from selected modes.
        let strengthRequested = distributed.isEmpty ? (isStrength || isMixed) :
            distributed[.strength] != nil || distributed[.circuit] != nil
        let relevantAerobic = aerobicEvidence.filter { mode, _ in
            distributed.isEmpty ? (isMixed || (isRunning && mode == .running) ||
                (isWalking && mode == .walking)) : distributed[mode] != nil
        }
        let weeklyTarget = automaticFrequency
            ? ATHLTHUniversalCoachPolicy.automaticWeeklyFrequency(
                available: min(allowedDays.count, request.sessionsPerWeek),
                recentStrengthDays: strengthRequested ? Set(recentCompletedSessions.map(\.position)).count : 0,
                recentAerobicSessions: relevantAerobic.values.reduce(0) { $0 + $1.completed },
                experience: request.trainingExperience, sessionMinutes: minutes,
                reportedWeeklySessions: request.reportedWeeklySessions, extraRecovery: request.extraRecovery)
            : request.sessionsPerWeek
        let start = ISO8601DateFormatter().date(from: request.startDate) ?? Date()
        let calendar = Calendar.current
        let startWeekday = (calendar.component(.weekday, from: start) + 5) % 7 + 1
        let targetOffset = request.targetDate.flatMap { ISO8601DateFormatter().date(from: $0) }.flatMap {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                to: calendar.startOfDay(for: $0)).day
        }
        if request.targetDate != nil {
            guard let targetOffset, (0..<request.weekCount * 7).contains(targetOffset) else {
                throw AIProgramError.invalidRequest
            }
        }
        let chosenByWeek = (0..<request.weekCount).map { week -> Set<Int> in
            if let selectedDateKeys {
                return Set((1...7).filter { selectedDateKeys.contains(week * 7 + $0) })
            }
            let available = allowedDays.sorted().filter { day in
                let key = week * 7 + day
                let beforeTarget = targetOffset.map {
                    ATHLTHCoachScheduleVariety.position(key: key, startWeekday: startWeekday) <= $0
                } ?? true
                return beforeTarget && (request.mode != "complete" || !locked.contains(key))
            }
            let already = request.mode == "complete" ? (1...7).filter { locked.contains(week * 7 + $0) }.count : 0
            let count = min(available.count, max(0, weeklyTarget - already))
            if automaticFrequency {
                // Keep the weekday pattern stable across weeks. Variation
                // belongs in the workout and load, not in lost recovery days.
                return ATHLTHUniversalCoachPolicy.spacedWeekdays(available, count: count)
            }
            let rotated = request.varyWeeks && !available.isEmpty
                ? Array(available.dropFirst(week % available.count)) + Array(available.prefix(week % available.count))
                : available
            return Set(rotated.prefix(count))
        }
        let chosenKeys = Set(chosenByWeek.enumerated().flatMap { week, days in days.map { week * 7 + $0 } })
        guard chosenByWeek.allSatisfy({ $0.isSubset(of: allowedDays) && $0.count <= request.sessionsPerWeek }),
              selectedDateKeys.map({ $0 == chosenKeys }) ?? true,
              chosenKeys.isDisjoint(with: locked.subtracting(replacingDateKeys)) || request.mode != "complete"
        else { throw AIProgramError.invalidRequest }
        let slots = chosenKeys.count
        var kindCounts: [ATHLTHCoachMode: Int] = [:]
        let existingModes = plannedModesByDate.isEmpty
            ? plannedKindsByDate.mapValues { $0.compactMap { ATHLTHCoachMode(rawValue: $0.rawValue) } }
            : plannedModesByDate
        for (key, kinds) in existingModes where !replacingDateKeys.contains(key) {
            for kind in kinds {
                let counted = kind == .circuit && distributed[.circuit] == nil && distributed[.strength] != nil ? ATHLTHCoachMode.strength : kind
                kindCounts[counted, default: 0] += 1
            }
        }
        let quotas = ATHLTHCoachModeAllocation.remaining(weights: distributed, existing: kindCounts, slots: slots)
        guard slots > 0 else {
            return AIProgramDraft(title: ATHLTHLocalization.choose(english: "No additional workouts", norwegian: "Ingen flere økter"), summary: "",
                weeks: (0..<request.weekCount).map { week in
                    AIProgramDraftWeek(weekNumber: week + 1, title: "\(week + 1)",
                        days: (1...7).map { AIProgramDraftDay(dayIndex: $0, title: "", sessions: []) })
                })
        }

        func accepts(_ workout: PlannedSession) -> Bool {
            let kind = workout.kind
            if !distributed.isEmpty {
                guard distributed[quotaMode(workout)] != nil else { return false }
            } else {
                if isRunning && kind != .running { return false }
                if isWalking && kind != .walking { return false }
                if isStrength && kind != .strength { return false }
                if isMixed && ![WorkoutKind.running, .walking, .strength].contains(kind) { return false }
                if !isRunning && !isWalking && !isStrength && !isMixed && kind != .walking { return false }
            }
            let blocks = workout.resolvedWorkoutBlocks
            // A conservative plan preference is an actual recipe filter,
            // not merely wording passed to the language model.
            if request.extraRecovery && ATHLTHUniversalCoachPolicy.isDemanding(blocks) { return false }
            let requested = selectedMuscleGroups.subtracting(["Full body"])
            if strictMuscleGoal && kind == .strength {
                guard ATHLTHUniversalCoachPolicy.matchesExclusiveMuscleGoal(blocks, targets: requested) else { return false }
            }
            if composeSingleWorkout && kind == .strength && !requested.isEmpty && !selectedMuscleGroups.contains("Full body") {
                let coverage = blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }.reduce(into: Set<String>()) { result, block in
                    let primary = ATHLTHExerciseReferenceResolver.key(block.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? "")
                    result.formUnion(ATHLTHUniversalCoachPolicy.selectedMuscleMatches(primary, groups: requested))
                }
                guard requested.isSubset(of: coverage),
                      ATHLTHUniversalCoachPolicy.matchesExclusiveMuscleGoal(blocks, targets: requested) else { return false }
            }
            guard ATHLTHUniversalCoachPolicy.passesRecipeQualityGate(workout, libraryIDs: availableIDs,
                maximumMinutes: request.aiChoosesDuration ? nil : minuteCeiling) else { return false }
            for block in blocks {
                let name = ATHLTHExerciseReferenceResolver.key(block.title)
                if excluded.contains(where: { !$0.isEmpty && name.contains($0) }) { return false }
                if block.kind == .exercise {
                    // A native free movement timer needs no equipment; it is
                    // not a loaded "Free Training" machine or a working set.
                    if block.resolvedPhase == .warmup && ATHLTHFreeStrengthRecipePolicy.isFreeStrength(block) { continue }
                    guard let snapshot = block.exerciseSnapshot else { return false }
                    let equipment = Set(snapshot.equipment.map(ATHLTHExerciseReferenceResolver.key))
                    if !acceptsGear(equipment) { return false }
                }
            }
            return true
        }
        // A recipe can have valid library identities but still lack executable
        // targets (for example an old saved interval without any drag).
        // Reject that candidate before ranking so it cannot invalidate the
        // entire multi-week plan when another valid recipe is available.
        func executable(_ workout: PlannedSession) -> Bool {
            let item = AIProgramDraftSession(title: workout.title,
                kind: workout.kind.rawValue, durationMinutes: workout.durationMinutes,
                targetDistanceKilometers: workout.targetDistanceKilometers,
                targetPaceSecondsPerKilometer: workout.targetPaceSecondsPerKilometer,
                notes: workout.notes, exercises: [], authoredWorkout: workout)
            let draft = AIProgramDraft(title: "Candidate", summary: "",
                weeks: [AIProgramDraftWeek(weekNumber: 1, title: "Week",
                    days: (1...7).map { day in
                        AIProgramDraftDay(dayIndex: day, title: "Day",
                            sessions: day == 1 ? [item] : [])
                    })])
            return ATHLTHPlanDraftValidator.issues(in: draft, expectedWeeks: 1,
                allowedDayIndexes: [1], maximumSessionsPerWeek: 1,
                requireFullWeeks: true, requireExecutableWorkouts: true).isEmpty
        }
        var candidates: [PlannedSession] = []
        var composedIDs: Set<UUID> = []
        var candidateKeys: Set<String> = []
        func append(_ source: PlannedSession, composed: Bool = false) {
            guard !composeSingleWorkout || composed else { return }
            // Build specialized strength work from the relevant exercise pool;
            // a saved generic recipe must not bypass the prescribed dose.
            if hasSpecificMuscleGoal && source.kind == .strength && !composed { return }
            var workout = source
            let composedCardio = composed && [.running, .walking].contains(workout.kind)
            if composedCardio {
                var native = workout.resolvedWorkoutBlocks
                if let indoors = singleWorkoutIndoors {
                    for i in native.indices where native[i].kind == .run { native[i].isIndoor = indoors }
                }
                guard let bound = ATHLTHUniversalCoachPolicy.bindCoachCardio(native, library: cardioLibrary) else { return }
                workout.workoutBlocks = bound
            }
            guard ATHLTHWorkoutExerciseBinding.bind(&workout, library: library).isReady else { return }
            var blocks = workout.resolvedWorkoutBlocks
            if !composed && blocks.contains(where: { $0.groupKind == .circuit }) {
                blocks = ATHLTHUniversalCoachPolicy.circuitRecoveryForCoach(
                    blocks, intent: strengthIntent,
                    hasRecordedExperience: (request.coachStrengthContext?.completedStrengthSessions ?? 0) >= 8,
                    extraRecovery: request.extraRecovery)
                let duration = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks).map { Int(ceil($0 / 60)) }
                let title = workout.title
                let route = workout.routeID
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: route,
                    estimatedMinutes: duration, to: &workout)
            }
            if let indoors = singleWorkoutIndoors {
                // Route-based workouts cannot be converted into treadmill sessions.
                if indoors && (workout.routeID != nil || blocks.contains(where: {
                    $0.routeID != nil || $0.targetTerrainType != nil || $0.targetElevationGainMeters != nil ||
                    $0.targetGradientPercent != nil
                })) { return }
                if !indoors && blocks.contains(where: { $0.treadmillInclinePercent != nil }) { return }
                for index in blocks.indices where blocks[index].kind == .run {
                    blocks[index].isIndoor = indoors
                    if !indoors { blocks[index].treadmillInclinePercent = nil }
                }
                workout.workoutBlocks = blocks
            }
            if singleWorkoutTraditionalOnly && blocks.contains(where: { $0.groupKind?.isStrengthGroup == true }) { return }
            if composeSingleWorkout || singleWorkoutWarmup || singleWorkoutSkipWarmup {
                guard let prepared = ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
                    blocks, kind: workout.kind, include: singleWorkoutWarmup, skip: singleWorkoutSkipWarmup,
                    maximumMinutes: request.aiChoosesDuration ? nil : minuteCeiling) else { return }
                blocks = prepared
                if composeSingleWorkout && composed && workout.kind == .strength &&
                    minutes >= 45 && !singleWorkoutSkipCooldown && !singleWorkoutStretching &&
                    !blocks.contains(where: { $0.resolvedPhase == .cooldown }),
                    let used = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) {
                    let finish = min(180, floor((Double(minuteCeiling * 60) - used) / 30) * 30)
                    if finish >= 120 {
                        blocks.append(WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .note,
                            title: ATHLTHLocalization.choose(english: "Easy cooldown", norwegian: "Rolig avslutning"),
                            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: finish,
                            targetWeightKilograms: nil, loadNote: nil,
                            notes: ATHLTHLocalization.choose(english: "Relax, move comfortably and gradually lower effort.", norwegian: "Senk intensiteten gradvis og beveg deg rolig."), phase: .cooldown))
                    }
                }
                let duration = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks,
                    defaultActivity: workout.kind == .walking ? .walking : .running).map { Int(ceil($0 / 60)) }
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: workout.title, routeID: workout.routeID,
                    estimatedMinutes: duration, to: &workout)
                guard ATHLTHWorkoutExerciseBinding.bind(&workout, library: library).isReady else { return }
                blocks = workout.resolvedWorkoutBlocks
            }
            if singleWorkoutSkipCooldown {
                blocks = ATHLTHUniversalCoachPolicy.removingOptionalPhase(.cooldown, from: blocks)
                guard !blocks.contains(where: { $0.resolvedPhase == .cooldown }), let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) else { return }
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: workout.title, routeID: workout.routeID,
                    estimatedMinutes: Int(ceil(seconds / 60)), to: &workout)
            } else if singleWorkoutCooldownJog || singleWorkoutStretching {
                // Respect explicit exclusions and the existing duration gate.
                // Preserve the original recipe, including any safe cooldown.
                if singleWorkoutCooldownJog && workout.kind == .running &&
                    !blocks.contains(where: { $0.resolvedPhase == .cooldown && $0.kind == .run && $0.cardioActivity != .walking }) {
                    if let index = blocks.lastIndex(where: { $0.resolvedPhase == .cooldown && $0.kind == .run && $0.groupID == nil && $0.distanceMeters == nil }) {
                        blocks[index].cardioActivity = .running
                        blocks[index].title = ATHLTHLocalization.choose(english: "Easy cooldown jog", norwegian: "Rolig nedjogging")
                        blocks[index].targetEffortRPE = 2
                        blocks[index].targetPaceSecondsPerKilometer = nil
                        blocks[index].targetHeartRateZone = nil
                    } else {
                        var jog = WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .run,
                            title: ATHLTHLocalization.choose(english: "Easy cooldown jog", norwegian: "Rolig nedjogging"),
                            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                            durationSeconds: 180, targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .cooldown)
                        jog.cardioActivity = .running
                        jog.targetEffortRPE = 2
                        jog.isIndoor = blocks.last(where: { $0.kind == .run })?.isIndoor
                        blocks.append(jog)
                    }
                }
                if singleWorkoutStretching && !blocks.contains(where: { $0.resolvedPhase == .cooldown && $0.wellnessKind == .stretching }) {
                    var stretch = WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .note,
                        title: ATHLTHLocalization.choose(english: "Gentle stretching", norwegian: "Rolig uttøying"),
                        exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                        durationSeconds: 180, targetWeightKilograms: nil, loadNote: nil,
                        notes: ATHLTHLocalization.choose(english: "Gentle, comfortable movements; do not push into pain.", norwegian: "Rolige, komfortable bevegelser. Ikke press inn i smerte."), phase: .cooldown)
                    stretch.wellnessKind = .stretching
                    blocks.append(stretch)
                }
                if !request.aiChoosesDuration, let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks),
                    seconds > Double(minuteCeiling * 60) {
                    // Only shorten a continuous time-based main effort; never
                    // cut intervals, distance targets or strength prescriptions.
                    let excess = seconds - Double(minuteCeiling * 60)
                    if let index = blocks.indices.last(where: { blocks[$0].resolvedPhase == .main &&
                        blocks[$0].kind == .run && blocks[$0].groupID == nil && blocks[$0].distanceMeters == nil &&
                        (blocks[$0].durationSeconds ?? 0) > excess + 60 &&
                        (blocks[$0].targetEffortRPE ?? 3) <= 3 }) {
                        blocks[index].durationSeconds = (blocks[index].durationSeconds ?? 0) - excess
                    } else { return }
                }
                let duration = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks).map { Int(ceil($0 / 60)) }
                let title = workout.title
                let route = workout.routeID
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: route,
                    estimatedMinutes: duration, to: &workout)
            }
            if composeSingleWorkout, workout.kind == .strength, effortCeiling != nil || !singleWorkoutSuggestWeights {
                // No load inference when the athlete requests no suggestions
                // or the current session requires a conservative effort cap.
                if blocks.contains(where: { $0.groupKind == .dropSet }) { return }
                for i in blocks.indices where blocks[i].kind == .exercise {
                    if let effortCeiling {
                        blocks[i].targetEffortRPE = min(blocks[i].targetEffortRPE ?? effortCeiling, effortCeiling)
                    }
                    blocks[i].targetWeightKilograms = nil
                    if var targets = blocks[i].individualSetTargets {
                        for j in targets.indices { targets[j].weightKilograms = nil }
                        blocks[i].individualSetTargets = targets
                    }
                }
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: workout.title, routeID: workout.routeID,
                    estimatedMinutes: ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks).map { Int(ceil($0 / 60)) }, to: &workout)
            }
            if composeSingleWorkout && (singleWorkoutIntensity == .easy || singleWorkoutIntensity == .moderate || request.extraRecovery) {
                let mode = ATHLTHCoachMode.classify(workout)
                // A HIIT recipe cannot be made easy by relabelling its RPE.
                if mode == .hiit { return }
                let cap = request.extraRecovery || singleWorkoutIntensity == .easy ? 6 : 7
                if workout.resolvedWorkoutBlocks.contains(where: {
                    $0.resolvedPhase == .main && ($0.targetEffortRPE ?? 0) > cap
                }) { return }
            }
            if workout.kind == .strength {
                let current = workout.resolvedWorkoutBlocks
                let executablePreparation = ATHLTHUniversalCoachPolicy.executableGeneralStrengthPreparation(
                    current, library: warmupLibrary, rowingAvailable: gymAvailable, history: strengthHistory)
                if executablePreparation != current {
                    ATHLTHUnifiedWorkout.apply(blocks: executablePreparation, title: workout.title,
                        routeID: workout.routeID, estimatedMinutes: ATHLTHWorkoutDurationEstimator.previewSeconds(
                            for: executablePreparation).map { Int(ceil($0 / 60)) }, to: &workout)
                }
            }
            if composedCardio {
                guard let bound = ATHLTHUniversalCoachPolicy.bindCoachCardio(workout.resolvedWorkoutBlocks,
                    library: cardioLibrary) else { return }
                workout.workoutBlocks = bound
            }
            guard accepts(workout), executable(workout) else { return }
            let modeKey = ATHLTHCoachMode.classify(workout).rawValue
            let key: String
            if composed && workout.kind == .strength {
                // Names are for people; deduplicate executable recipes by
                // their main movement and method rather than their label.
                let recipe = workout.resolvedWorkoutBlocks.filter { $0.resolvedPhase == .main }
                    .map { ATHLTHExerciseReferenceResolver.key($0.title) + ":" + String(describing: $0.groupKind) +
                        ":" + String($0.setCount ?? 1) + ":" + String($0.repetitions ?? 0) }
                    .joined(separator: "|")
                key = modeKey + ":composed:" + recipe
            } else {
                key = modeKey + ":" + ATHLTHExerciseReferenceResolver.key(workout.title)
            }
            guard candidateKeys.insert(key).inserted else { return }
            candidates.append(workout)
            if composed { composedIDs.insert(workout.id) }
        }
        // Keep the main-actor library access and recipe validation intact,
        // but give UI rendering and cancellation a chance between batches.
        if !composeSingleWorkout && !sessionFocus.isSpecific {
            for (index, workout) in savedWorkouts.enumerated() where workout.sharedSourceOwnerID == nil && workout.sharedSourceSessionID == nil {
                if index.isMultiple(of: 8) {
                    try await Task.sleep(nanoseconds: 1_000_000)
                }
                append(workout)
            }
            for (index, item) in WorkoutTemplateCatalogStore.shared.entries.enumerated() {
                if index.isMultiple(of: 8) {
                    try await Task.sleep(nanoseconds: 1_000_000)
                }
                append(item.plannedSession())
            }
        }
        let catalogChoices: [(String, TrainingPlanCatalogSessionBlueprint)] = [
            ("race-5k-speed", .easyRun),
            ("walking-strength-foundation", .walking),
            ("strength-upper-lower-foundation", .upperBody),
            ("strength-upper-lower-foundation", .lowerBody),
            ("strength-two-day-consistency", .fullBodyA),
            ("strength-two-day-consistency", .fullBodyB),
            ("home-bodyweight-8w", .home),
            ("focus-quadriceps", .quads),
            ("strength-ppl-3", .push),
            ("strength-ppl-3", .pull),
            ("strength-ppl-3", .legs),
            ("focus-chest-triceps", .chest),
            ("focus-back-biceps", .back),
            ("focus-shoulders", .shouldersCore),
            ("focus-glutes-hamstrings", .glutes),
            ("focus-arms", .arms),
            ("focus-core-stability", .core),
            ("race-5k-speed", .intervalRun),
            ("race-10k-prep", .tempoRun),
            ("race-half-marathon", .longRun),
            ("trail-hills-foundation", .hillRun)
        ]
        for (slug, blueprint) in catalogChoices where !composeSingleWorkout && sessionFocus.matches(blueprint) {
            try await Task.sleep(nanoseconds: 1_000_000)
            guard let entry = ATHLTHCuratedTrainingPlans.entries.first(where: { $0.slug == slug }) else { continue }
            append(ATHLTHCatalogPlanSessionFactory.session(entry: entry, blueprint: blueprint, week: 1))
        }
        // Compose independent recipes from the entire eligible library,
        // not just custom movements. Select complementary movement patterns,
        // keep exact library IDs, and use conservative editable prescriptions.
        if (distributed.isEmpty ? (isStrength || isMixed) : distributed[.strength] != nil || distributed[.circuit] != nil) {
            let eligible = library.filter { entry in
                guard availableIDs.contains(entry.id),
                      entry.exercise.snapshot.defaultStrengthTargetKind == .reps else { return false }
                let gear = Set(entry.exercise.equipment.map(ATHLTHExerciseReferenceResolver.key))
                let name = ATHLTHExerciseReferenceResolver.key(entry.canonicalName)
                guard !excluded.contains(where: { !$0.isEmpty && name.contains($0) }),
                      acceptsGear(gear), !entry.exercise.primaryMuscles.isEmpty else { return false }
                if distributed[.circuit] == nil &&
                    !ATHLTHUniversalCoachPolicy.suitableTraditionalStrength(entry, requestedGoal: sessionGoal) { return false }
                if (request.coachStrengthContext?.completedStrengthSessions ?? 0) < 8,
                   entry.difficulty?.lowercased() == "advanced" { return false }
                // Avoid advanced explosive/unstable movements as generic
                // prescriptions when training experience is not verified.
                return !["snatch", "clean and jerk", "muscle up", "handstand", "depth jump", "plyometric"].contains { name.contains($0) }
            }
            func muscleText(_ entry: ExerciseLibraryEntry) -> String {
                ATHLTHExerciseReferenceResolver.key(entry.exercise.primaryMuscles.joined(separator: " "))
            }
            func movement(_ entry: ExerciseLibraryEntry) -> String {
                ATHLTHUniversalCoachPolicy.movementPattern(entry)
            }
            func matchesFocus(_ entry: ExerciseLibraryEntry, _ focus: ATHLTHCoachSessionFocus) -> Bool {
                let muscles = muscleText(entry)
                let name = ATHLTHExerciseReferenceResolver.key(entry.canonicalName)
                let pattern = movement(entry)
                switch focus {
                case .upperBody: return ["push", "pull"].contains(pattern) || ["biceps", "triceps", "deltoid"].contains { muscles.contains($0) }
                case .lowerBody: return ["knee", "hip"].contains(pattern) || muscles.contains("calf")
                case .chest: return ["chest", "pector", "triceps"].contains { muscles.contains($0) }
                case .back: return ["back", "latissimus", "biceps", "trapezius"].contains { muscles.contains($0) }
                case .shoulders: return ["shoulder", "deltoid"].contains { muscles.contains($0) }
                case .arms: return ["biceps", "triceps", "forearm"].contains { muscles.contains($0) }
                case .glutes: return ["glute", "hamstring"].contains { muscles.contains($0) }
                case .core: return pattern == "core" || muscles.contains("abdom") || muscles.contains("core")
                case .fullBody, .strength, .automatic: return pattern != "accessory" || !name.isEmpty
                default: return false
                }
            }
            let recordedDose = ATHLTHCoachStrengthComparableHistory.recentMuscleDose(strengthHistory)
            let successfulKeys = ATHLTHCoachStrengthComparableHistory.successfulExerciseKeys(strengthHistory)
            let evidence = request.coachStrengthContext?.exerciseSignals ?? []
            let recentNames = Set(evidence.filter { $0.completedSessions >= 2 }.map { ATHLTHExerciseReferenceResolver.key($0.exercise) })
            let recordedNames = Set(recentCompletedSessions.flatMap { $0.sessions }.map(ATHLTHExerciseReferenceResolver.key))
            let familiarForPreference = recentNames.union(recordedNames)
            let provenExperience = (request.coachStrengthContext?.completedStrengthSessions ?? 0) >= 8
            let intent = strengthIntent
            let basePrescription = ATHLTHUniversalCoachPolicy.strengthPrescription(
                intent: intent, hasRecordedExperience: provenExperience, compound: true, minutes: minutes)
            let reserve = composeSingleWorkout && singleWorkoutSkipWarmup ? 0 : 240
            let budget = max(0, minutes * 60 - reserve)
            let perExercise = basePrescription.estimatedSeconds +
                (composeSingleWorkout ? max(0, basePrescription.restSeconds - 60) : 0)
            let normalMaximum = min(6, max(distributed[.circuit] != nil && minutes >= 15 ? 3 : 1, budget / perExercise))
            let narrowDirectLimit = weeklyTarget >= 5 ? 1 : 2
            let requestedMuscles = selectedMuscleGroups.subtracting(["Full body"])
            let explicitMuscles = (composeSingleWorkout || hasSpecificMuscleGoal) && !selectedMuscleGroups.contains("Full body") && !requestedMuscles.isEmpty
            let isolatedArmFocus = composeSingleWorkout &&
                (requestedMuscles == ["Biceps"] || requestedMuscles == ["Triceps"])
            let maximumExercises = composeSingleWorkout && minutes >= 45
                ? ATHLTHUniversalCoachPolicy.singleSessionStrengthExerciseCount(minutes: minutes,
                    fullBody: !explicitMuscles && (!sessionFocus.isSpecific || sessionFocus == .fullBody),
                    broadFocus: requestedMuscles.count >= 2 || sessionFocus == .upperBody || sessionFocus == .lowerBody,
                    available: isolatedArmFocus ? min(3, eligible.count) : eligible.count)
                : (hasSpecificMuscleGoal && targetMuscles.count == 1
                    ? min(normalMaximum, narrowDirectLimit + (includesComplementaryTraining ? 2 : 0)) : normalMaximum)
            let profiles: [ATHLTHCoachSessionFocus] = explicitMuscles ? [.strength] :
                (composeSingleWorkout && !sessionFocus.isSpecific ? [.fullBody] :
                    (sessionFocus.isSpecific ? [sessionFocus] : [.fullBody, .upperBody, .lowerBody]))
            for profile in profiles {
                try await Task.sleep(nanoseconds: 1_000_000)
                let pool = eligible.filter {
                    if explicitMuscles {
                        if !composeSingleWorkout && includesComplementaryTraining { return true }
                        return !ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText($0), groups: requestedMuscles).isEmpty
                    }
                    return matchesFocus($0, profile)
                }
                guard !pool.isEmpty else { continue }
                let patterns: [String]
                switch profile {
                case .fullBody: patterns = ["knee", "push", "pull", "hip", "core"]
                case .upperBody: patterns = ["push", "pull", "accessory"]
                case .lowerBody: patterns = ["knee", "hip", "accessory"]
                default: patterns = ["push", "pull", "knee", "hip", "core", "accessory"]
                }
                // Compute scores in the generator's actor context once,
                // rather than invoking actor-isolated helpers inside sort.
                let scored = pool.map { item -> (entry: ExerciseLibraryEntry, score: Int) in
                    let name = ATHLTHExerciseReferenceResolver.key(item.canonicalName)
                    let base = movement(item) == "accessory" ? 0 : 12
                    let preferenceScore = composeSingleWorkout ? ATHLTHUniversalCoachPolicy.movementPreferenceBonus(
                        favorite: favoriteExerciseIDs.contains(item.id), familiar: familiarForPreference.contains(name),
                        preference: singleWorkoutExercisePreference, variation: singleWorkoutVariation,
                        historyAvailable: !familiarForPreference.isEmpty) :
                        (recentNames.contains(name) ? 18 : 0) + ATHLTHUniversalCoachPolicy.favoriteBonus(id: item.id, favorites: favoriteExerciseIDs)
                    let suitability = ATHLTHUniversalCoachPolicy.exerciseSuitability(item, intent: intent)
                    let foundation = 8 * ATHLTHUniversalCoachPolicy.singleStrengthPriority(
                        name: item.canonicalName, primaryMuscles: muscleText(item))
                    let region = ATHLTHUniversalCoachPolicy.regionalGoalBonus(sessionGoal + " " + trainingGoal, entry: item)
                    let recoveryPenalty = composeSingleWorkout ? Int(ATHLTHCoachChatWorkoutFactory.recoveryPenalty(
                        primary: item.exercise.primaryMuscles, secondary: item.exercise.secondaryMuscles,
                        muscles: recoveryMuscles).rounded()) : 0
                    let targetBonus = hasSpecificMuscleGoal && !ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText(item), groups: targetMuscles).isEmpty ? 100 : 0
                    let primary = ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(item.exercise.primaryMuscles)
                    let secondary = ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(item.exercise.secondaryMuscles)
                    let dosePenalty = recordedDose.penalty(primary: primary, secondary: secondary)
                    let successBonus = ATHLTHCoachStrengthComparableHistory.identityKey(for: item.exercise.snapshot)
                        .map { successfulKeys.contains($0) ? 6 : 0 } ?? 0
                    let score = targetBonus + base + suitability + foundation + preferenceScore + region + ATHLTHCoachScheduleVariety.goalBonus(sessionGoal, title: "", exerciseNames: [item.canonicalName]) - recoveryPenalty - dosePenalty + successBonus
                    return (item, score)
                }
                let suitabilityByID = Dictionary(scored.map { ($0.entry.id, $0.score) }, uniquingKeysWith: max)
                var ordered = scored.sorted {
                    $0.score == $1.score ? $0.entry.canonicalName < $1.entry.canonicalName : $0.score > $1.score
                }.map(\.entry)
                if composeSingleWorkout || profile == profiles.first {
                    // One bounded movement-ranking pass for a multi-week plan,
                    // then deterministic coverage and progression across profiles.
                    // Give the same private model actual exercise candidates,
                    // not only completed workouts. Keep a diverse bounded
                    // shortlist and retain the rest for deterministic coverage.
                    var shortlist: [ExerciseLibraryEntry] = []
                    var included = Set<UUID>()
                    for pattern in patterns {
                        for entry in ordered.filter({ movement($0) == pattern }).prefix(3) {
                            if included.insert(entry.id).inserted { shortlist.append(entry) }
                        }
                    }
                    for group in requestedMuscles.sorted() {
                        for entry in ordered.filter({
                            ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText($0), groups: [group]).contains(group)
                        }).prefix(2) {
                            if shortlist.count < 24 && included.insert(entry.id).inserted { shortlist.append(entry) }
                        }
                    }
                    for entry in ordered where shortlist.count < 24 {
                        if included.insert(entry.id).inserted { shortlist.append(entry) }
                    }
                    shortlist = Array(shortlist.prefix(24))
                    let options = shortlist.map { entry in
                        [entry.canonicalName, entry.exercise.primaryMuscles.joined(separator: ", "),
                         entry.exercise.equipment.joined(separator: ", "),
                         "family: " + ATHLTHUniversalCoachPolicy.strengthFamily(entry),
                         "joint actions: " + (ATHLTHUniversalCoachPolicy.strengthProfile(entry)?.jointActions.sorted().joined(separator: ", ") ?? "unreviewed"),
                         "position: " + (ATHLTHUniversalCoachPolicy.strengthProfile(entry)?.positionEmphasis ?? "unspecified"),
                         "uses: " + ExerciseLibraryStore.exerciseUseCases(entry).joined(separator: ", "),
                         "secondary: " + entry.exercise.secondaryMuscles.joined(separator: ", "),
                         "regional emphasis: " + ATHLTHUniversalCoachPolicy.regionalEmphasis(entry).sorted().joined(separator: ", ")
                        ].joined(separator: " | ")
                    }
                    if let ranking = try await ATHLTHIntelligenceEngine.localPlanningOrder(
                        options: options, context: ATHLTHUniversalCoachPolicy.rankingContext +
                            "\nRank individual movements for the requested training goal. Prefer foundational compound exercises and complementary movements, avoid redundant exercises, use the athlete's experience and available equipment, and retain comparable movements for progression across weeks. Goal: " +
                            trainingGoal + " " + sessionGoal + "\nSelected muscles: " + selectedMuscleGroups.sorted().joined(separator: ", ")) {
                        let preferred = ranking.filter { shortlist.indices.contains($0) }.map { shortlist[$0] }
                        let ids = Set(preferred.map(\.id))
                        ordered = preferred + ordered.filter { !ids.contains($0.id) }
                        // A model may reorder within a preference tier, but
                        // should not displace foundational or explicitly requested work.
                        let prioritized = ordered.enumerated().map { offset, entry in
                            let score = suitabilityByID[entry.id, default: 0]
                            return (offset: offset, entry: entry, score: score)
                        }
                        ordered = prioritized.sorted {
                            $0.score == $1.score ? $0.offset < $1.offset : $0.score > $1.score
                        }.map(\.entry)
                    }
                }
                // Keep a familiar progression candidate plus comparable
                // alternatives; do not swap every exercise on every date.
                for variant in 0..<(composeSingleWorkout ? 2 : 3) {
                    try await Task.sleep(nanoseconds: 1_000_000)
                    var picked: [ExerciseLibraryEntry] = []
                    var seen = Set<UUID>()
                    var names = Set<String>()
                    func add(_ entry: ExerciseLibraryEntry) {
                        if hasSpecificMuscleGoal && targetMuscles.count == 1 {
                            let direct = !ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText(entry), groups: targetMuscles).isEmpty
                            let alreadyDirect = picked.filter {
                                !ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText($0), groups: targetMuscles).isEmpty
                            }.count
                            if direct && alreadyDirect >= narrowDirectLimit { return }
                        }
                        guard picked.count < maximumExercises,
                              seen.insert(entry.id).inserted,
                              names.insert(ATHLTHExerciseReferenceResolver.key(entry.canonicalName)).inserted else { return }
                        picked.append(entry)
                    }
                    if explicitMuscles {
                        var uncovered = requestedMuscles
                        while !uncovered.isEmpty && picked.count < maximumExercises {
                            let choices = ordered.filter { !seen.contains($0.id) }
                            let coverageCount = choices.map {
                                ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText($0), groups: uncovered).count
                            }.max() ?? 0
                            guard coverageCount > 0 else { break }
                            let covering = choices.filter {
                                ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText($0), groups: uncovered).count == coverageCount
                            }
                            guard let first = covering.first else { break }
                            let threshold = suitabilityByID[first.id, default: 0] - 15
                            let comparable = covering.filter { suitabilityByID[$0.id, default: 0] >= threshold }
                            let best = comparable[min(variant, comparable.count - 1)]
                            let coverage = ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText(best), groups: uncovered)
                            guard !coverage.isEmpty else { break }
                            add(best)
                            uncovered.subtract(coverage)
                        }
                        guard uncovered.isEmpty else { continue }
                    }
                    if hasSpecificMuscleGoal && requestedMuscles.count == 1 && picked.count == 1 && narrowDirectLimit > 1 {
                        let direct = ordered.filter { !seen.contains($0.id) &&
                            !ATHLTHUniversalCoachPolicy.selectedMuscleMatches(muscleText($0), groups: requestedMuscles).isEmpty }
                        if let next = direct.first(where: { ATHLTHUniversalCoachPolicy.strengthFamily($0) != ATHLTHUniversalCoachPolicy.strengthFamily(picked[0]) }) ?? direct.first {
                            add(next)
                        }
                    }
                    // Preserve primary coverage; prefer a different movement
                    // family before adding another variant of the same exercise.
                    for pattern in patterns {
                        if picked.contains(where: { movement($0) == pattern }) { continue }
                        let matches = ordered.filter { movement($0) == pattern && !seen.contains($0.id) }
                        if let best = matches.first {
                            // Rotate only among similarly suitable movements. Keep
                            // the best choice when alternatives are materially worse.
                            let threshold = suitabilityByID[best.id, default: 0] - 15
                            let comparable = matches.filter { suitabilityByID[$0.id, default: 0] >= threshold }
                            add(comparable[min(variant, comparable.count - 1)])
                        }
                    }
                    var families = Set(picked.map { ATHLTHUniversalCoachPolicy.strengthFamily($0) })
                    if !(composeSingleWorkout && profile == .fullBody && minutes < 45) {
                        for entry in ordered where picked.count < maximumExercises {
                            let family = ATHLTHUniversalCoachPolicy.strengthFamily(entry)
                            if !families.contains(family) && !seen.contains(entry.id) {
                                let before = picked.count
                                add(entry)
                                if picked.count > before { families.insert(family) }
                            }
                        }
                        // For a long broad session, allow a bounded second
                        // member of an already covered family (e.g. row and
                        // another row with different equipment), but never
                        // add an off-target movement or repeat the same ID.
                        // Isolated muscle sessions must not be padded.
                        if composeSingleWorkout && minutes >= 45 &&
                            (requestedMuscles.count >= 2 || profile == .fullBody ||
                             profile == .upperBody || profile == .lowerBody) {
                            for entry in ordered where picked.count < maximumExercises {
                                let family = ATHLTHUniversalCoachPolicy.strengthFamily(entry)
                                let familyCount = picked.filter {
                                    ATHLTHUniversalCoachPolicy.strengthFamily($0) == family
                                }.count
                                if familyCount < 2 { add(entry) }
                            }
                        }
                        // A narrow focus or limited equipment may genuinely
                        // require two variants; retain the compatible fallback.
                        if picked.count < min(2, maximumExercises) {
                            for entry in ordered where picked.count < min(2, maximumExercises) { add(entry) }
                        }
                    }
                    // Put a requested strength lift first, then compound
                    // movements, preserving the original order within tiers.
                    picked = ATHLTHUniversalCoachPolicy.strengthOrder(picked, priorityNames: [sessionGoal])
                    guard !picked.isEmpty, (explicitMuscles || maximumExercises == 1 || picked.count >= 2) else { continue }
                    let exercises = picked.map { entry in
                        let prescription = ATHLTHUniversalCoachPolicy.strengthPrescription(
                            intent: intent, hasRecordedExperience: provenExperience,
                            compound: ATHLTHUniversalCoachPolicy.compoundStrengthMovement(entry), minutes: minutes)
                        let snapshot = entry.exercise.snapshot
                        let narrowGoal = hasSpecificMuscleGoal && targetMuscles.count == 1
                        let sets = narrowGoal ? min(prescription.sets, weeklyTarget >= 3 ? 2 : 3) : prescription.sets
                        // For a multi-week plan, carry a verified starting
                        // load only. Never forecast successful future sessions.
                        let progression = (composeSingleWorkout || goalFocusedPlan) && singleWorkoutSuggestWeights &&
                            !request.extraRecovery && !request.initialRecovery && singleWorkoutIntensity != .easy &&
                            singleWorkoutVariation != .varied
                            ? ATHLTHCoachStrengthComparableHistory.nextRepetitionTarget(for: snapshot,
                                history: strengthHistory, sets: sets, reps: prescription.reps,
                                allowAdditionalRep: composeSingleWorkout && intent != .maximalStrength) : nil
                        return PlannedExercise(id: UUID(), exerciseID: entry.id,
                            embeddedExercise: snapshot, sets: sets, reps: progression?.reps ?? prescription.reps,
                            targetWeightKilograms: progression?.weightKg, targetRPE: request.extraRecovery ? min(6, prescription.rpe) : prescription.rpe, restSeconds: prescription.restSeconds,
                            notes: progression?.addedRep == true
                                ? ATHLTHLocalization.choose(english: "Review one more repetition at the same recorded load; both comparable sessions already met this target.", norwegian: "Vurder én ekstra repetisjon med samme registrerte belastning; begge sammenlignbare økter oppfylte allerede dette målet.")
                                : (progression != nil
                                    ? ATHLTHLocalization.choose(english: "Suggested load from comparable completed sessions. Adjust for today's form.", norwegian: "Vektforslag fra sammenlignbare gjennomførte økter. Tilpass etter dagsform.")
                                    : ATHLTHLocalization.choose(english: "Choose a controlled load. Increase only after comparable completed targets and good technique.", norwegian: "Velg kontrollert belastning. Øk først etter sammenlignbare, gjennomførte mål og god teknikk.")))
                    }
                    let title: String
                    if explicitMuscles {
                        let names = ["Legs": "Bein", "Glutes": "Sete", "Chest": "Bryst",
                                     "Back": "Rygg", "Shoulders": "Skuldre", "Arms": "Armer", "Core": "Kjerne"]
                        let focusTitle = requestedMuscles.sorted().map { group in
                            ATHLTHLocalization.choose(english: group, norwegian: names[group] ?? group)
                        }.joined(separator: " / ")
                        let purpose = intent == .hypertrophy ? ATHLTHLocalization.choose(english: "Muscle growth", norwegian: "Muskelvekst") :
                            intent == .maximalStrength ? ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke") :
                            ATHLTHLocalization.choose(english: "Controlled strength", norwegian: "Kontrollert styrke")
                        title = focusTitle + " · " + purpose
                    } else {
                        let purpose = intent == .hypertrophy ? ATHLTHLocalization.choose(english: "Muscle growth", norwegian: "Muskelvekst") :
                            intent == .maximalStrength ? ATHLTHLocalization.choose(english: "Strength development", norwegian: "Styrkeutvikling") :
                            ATHLTHLocalization.choose(english: "Foundational strength", norwegian: "Basisstyrke")
                        title = profile.title + " · " + purpose
                    }
                    var workout = PlannedSession(id: UUID(), title: title,
                        kind: .strength, scheduledStart: nil, durationMinutes: minutes,
                        targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                        routeID: nil, exercises: exercises,
                        notes: ATHLTHLocalization.choose(english: "Coach-built from the exercise library. Increase only when targets and technique are met.", norwegian: "Satt sammen av Coach fra øvelsesbiblioteket. Øk først når mål og teknikk er oppfylt."))
                    var conventional = composeSingleWorkout
                        ? ATHLTHUniversalCoachPolicy.uniformStrengthBlocks(exercises)
                        : ATHLTHUnifiedWorkout.editorBlocks(from: workout)
                    if composeSingleWorkout && !request.aiChoosesDuration && minutes >= 45 {
                        let warmupBudget = singleWorkoutSkipWarmup ? 0 : (minutes >= 45 ? 480 : 180)
                        let cooldownBudget = singleWorkoutSkipCooldown ? 0 : (minutes >= 45 ? 180 : 0)
                        conventional = ATHLTHUniversalCoachPolicy.fitSingleStrengthWork(
                            conventional, minutes: minutes, reserveSeconds: warmupBudget + cooldownBudget,
                            allowThirdSet: !request.extraRecovery && !request.initialRecovery &&
                                singleWorkoutIntensity != .easy && variant == 0)
                        guard !conventional.isEmpty else { continue }
                    }
                    let fitted = !goalFocusedPlan && !composeSingleWorkout && minutes >= 45 && !request.aiChoosesDuration
                        ? ATHLTHUniversalCoachPolicy.fitLongStrengthSession(conventional, minutes: minutes, fullBody: profile == .fullBody)
                        : []
                    var prepared = fitted.isEmpty ? ATHLTHUniversalCoachPolicy.traditionalStrengthPreparation(
                        conventional, minutes: minutes) : fitted
                    if !composeSingleWorkout {
                        // Coach-authored conventional plan workouts use the
                        // same adjacent light practice as single workouts.
                        guard let withPractice = ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
                            prepared, kind: .strength, include: false, skip: false,
                            maximumMinutes: request.aiChoosesDuration ? nil : minuteCeiling) else { continue }
                        prepared = withPractice
                    }
                    let estimated = ATHLTHWorkoutDurationEstimator.previewSeconds(for: prepared).map { Int(ceil($0 / 60)) } ?? minutes
                    let anchorNames = prepared.filter { $0.resolvedPhase == .main && $0.kind == .exercise }
                        .map(\.title)
                    let namedTitle: String
                    if !composeSingleWorkout, !anchorNames.isEmpty {
                        namedTitle = title + " · " + anchorNames[0]
                    } else {
                        namedTitle = title
                    }
                    ATHLTHUnifiedWorkout.apply(blocks: prepared,
                        title: namedTitle, routeID: nil, estimatedMinutes: estimated, to: &workout)
                    append(workout, composed: true)

                    // Add at most one controlled accessory drop set, only
                    // with exact comparable exercise/load evidence.
                    if !request.extraRecovery, variant == 0, provenExperience, strengthIntent == .hypertrophy,
                       minutes >= 20, !verifiedDropSetLoads.isEmpty {
                        let accessory = ordered.first { entry in
                            let name = ATHLTHExerciseReferenceResolver.key(entry.canonicalName)
                            let gear = entry.exercise.equipment.map(ATHLTHExerciseReferenceResolver.key).joined(separator: " ")
                            guard ["curl", "pushdown", "leg extension", "lateral raise", "leg curl"].contains(where: { name.contains($0) }),
                                  gear.contains("machine") || gear.contains("cable"),
                                  let key = ATHLTHCoachStrengthComparableHistory.identityKey(for: entry.exercise.snapshot)
                            else { return false }
                            return verifiedDropSetLoads[key] != nil
                        }
                        if let accessory,
                           let key = ATHLTHCoachStrengthComparableHistory.identityKey(for: accessory.exercise.snapshot) {
                            let exercise = PlannedExercise(id: UUID(), exerciseID: accessory.id,
                                embeddedExercise: accessory.exercise.snapshot, sets: 1, reps: 8,
                                targetWeightKilograms: nil, targetRPE: 7, restSeconds: nil, notes: nil)
                            let single = PlannedSession(id: UUID(), title: "Coach",
                                kind: .strength, scheduledStart: nil, durationMinutes: minutes,
                                targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                                routeID: nil, exercises: [exercise], notes: nil)
                            if let block = ATHLTHUnifiedWorkout.editorBlocks(from: single).first(where: { $0.kind == .exercise }) {
                                let stages = ATHLTHUniversalCoachPolicy.dropSet(block, verifiedLoad: verifiedDropSetLoads[key])
                                let original = workout.resolvedWorkoutBlocks.filter {
                                    $0.kind != .exercise || $0.exerciseSnapshot.map {
                                        !ATHLTHCoachStrengthComparableHistory.isSameExercise($0, accessory.exercise.snapshot)
                                    } != false
                                }
                                let combined = (original.filter { $0.resolvedPhase != .cooldown } + stages + original.filter { $0.resolvedPhase == .cooldown })
                                    .enumerated().map { ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1) }
                                if !stages.isEmpty, let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: combined),
                                   seconds + 240 <= Double(minutes * 60) {
                                    let label = title + " · " + WorkoutBlockGroupKind.dropSet.title
                                    var variantWorkout = PlannedSession(id: UUID(), title: label,
                                        kind: .strength, scheduledStart: nil, durationMinutes: Int(ceil((seconds + 240) / 60)),
                                        targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                                        routeID: nil, exercises: [], notes: nil)
                                    ATHLTHUnifiedWorkout.apply(blocks: combined, title: label, routeID: nil,
                                        estimatedMinutes: Int(ceil((seconds + 240) / 60)), to: &variantWorkout)
                                    append(variantWorkout, composed: true)
                                }
                            }
                        }
                    }

                    // Compose only simple, controlled stations with verified
                    // library identity. No speed/rep-to-failure instruction.
                    // Longer-rest strength remains the primary maximal-strength method.
                    // Choose simple complementary stations directly from
                    // the eligible exercise library, rather than depending
                    // on the preceding conventional recipe's exact picks.
                    let simple = ordered.filter { entry in
                        let name = ATHLTHExerciseReferenceResolver.key(entry.canonicalName)
                        return ["squat", "push up", "pushup", "row", "glute bridge", "step up", "dead bug", "bird dog", "lunge", "chest press", "pulldown", "leg press"].contains { name.contains($0) }
                            && !["jump", "pistol", "single leg squat", "overhead squat", "explosive", "clap", "sprint", "archer", "balance dome", "bosu", "unstable"].contains { name.contains($0) }
                    }
                    let desiredPairs = minutes >= 55 && !request.extraRecovery ? 3 : (minutes >= 35 ? 2 : 1)
                    let stationPatterns = profile == .upperBody
                        ? Array(repeating: ["push", "pull"], count: desiredPairs).flatMap { $0 }
                        : ["knee", "push", "pull", "hip"]
                    var stations: [ExerciseLibraryEntry] = []
                    for pattern in stationPatterns {
                        let matching = simple.filter { entry in movement(entry) == pattern && !stations.contains(where: { $0.id == entry.id }) }
                        if !matching.isEmpty { stations.append(matching[min(variant, matching.count - 1)]) }
                    }
                    let stationExercises = stations.map { entry in
                        PlannedExercise(id: UUID(), exerciseID: entry.id,
                            embeddedExercise: entry.exercise.snapshot, sets: 1, reps: 8,
                            targetWeightKilograms: nil, targetRPE: 6, restSeconds: nil,
                            notes: nil)
                    }
                    let stationWorkout = PlannedSession(id: UUID(), title: "Coach",
                        kind: .strength, scheduledStart: nil, durationMinutes: minutes,
                        targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                        routeID: nil, exercises: stationExercises, notes: nil)
                    let groupedPool = ATHLTHUnifiedWorkout.editorBlocks(from: stationWorkout).filter { $0.kind == .exercise }
                    if profile == .fullBody, minutes >= 15,
                       (strengthIntent != .maximalStrength || distributed[.circuit] != nil),
                       groupedPool.count >= 3 {
                        let stationCount = min(4, groupedPool.count)
                        let rounds = provenExperience && !request.extraRecovery ? (minutes >= 45 ? 4 : minutes >= 24 ? 3 : 2) : 2
                        let members = ATHLTHUniversalCoachPolicy.groupedStrength(
                            Array(groupedPool.prefix(stationCount)), method: .circuit,
                            rounds: rounds, restSeconds: ATHLTHUniversalCoachPolicy.circuitRoundRestSeconds(
                                intent: strengthIntent, hasRecordedExperience: provenExperience,
                                targetRPE: 6, stationCount: stationCount, extraRecovery: request.extraRecovery))
                        if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: members) {
                            let estimate = Int(ceil(seconds / 60))
                            if estimate <= minutes {
                                let title = ATHLTHLocalization.choose(english: "Controlled full-body circuit", norwegian: "Kontrollert fullkroppssirkel") + (variant == 0 ? " · A" : " · B")
                                var circuit = PlannedSession(id: UUID(), title: title,
                                    kind: .strength, scheduledStart: nil, durationMinutes: estimate,
                                    targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                                    routeID: nil, exercises: [], notes: nil)
                                ATHLTHUnifiedWorkout.apply(blocks: members, title: title, routeID: nil, estimatedMinutes: estimate, to: &circuit)
                                circuit.notes = ATHLTHLocalization.choose(
                                    english: "Move directly between stations, allowing a short setup transition as needed. Recover between complete rounds; take extra rest if needed for technique. No racing or failure.",
                                    norwegian: "Gå direkte videre mellom øvelsene, med kort tid til å bytte stasjon ved behov. Ta pause mellom hele rundene, og ekstra pause hvis teknikken krever det. Ingen kappløp eller trening til utmattelse.")
                                append(circuit, composed: true)
                            }
                        }
                    }
                    // Optional timed methods for experienced general-fitness trainees.
                    if !request.extraRecovery, profile == .fullBody, strengthIntent == .general,
                       provenExperience, groupedPool.count >= 2,
                       distributed.isEmpty || distributed[.strength] != nil {
                        for method in [WorkoutBlockGroupKind.emom, .amrap] {
                            let count = min(method == .emom && minutes < 17 ? 2 : 3, groupedPool.count)
                            let blocks = ATHLTHUniversalCoachPolicy.timedStrength(
                                Array(groupedPool.prefix(count)), method: method,
                                hasRecordedExperience: provenExperience, minutes: minutes)
                            guard let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks),
                                  seconds <= Double(minutes * 60) else { continue }
                            let estimate = Int(ceil(seconds / 60))
                            let title = method.title + (variant == 0 ? " · A" : " · B")
                            var timed = PlannedSession(id: UUID(), title: title,
                                kind: .strength, scheduledStart: nil, durationMinutes: estimate,
                                targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                                routeID: nil, exercises: [], notes: nil)
                            ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title,
                                routeID: nil, estimatedMinutes: estimate, to: &timed)
                            append(timed, composed: true)
                        }
                    }
                    if profile == .upperBody && minutes >= 15 && strengthIntent != .maximalStrength && groupedPool.count >= 2 {
                        let pairCount = min(stations.filter { movement($0) == "push" }.count,
                                            stations.filter { movement($0) == "pull" }.count)
                        let members = ATHLTHUniversalCoachPolicy.pairedStrength(
                            Array(groupedPool.prefix(pairCount * 2)),
                            patterns: stations.prefix(pairCount * 2).map { movement($0) },
                            rounds: provenExperience && minutes >= 30 && !request.extraRecovery ? 3 : 2,
                            restSeconds: 120, minutes: minutes)
                        if !members.isEmpty, let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: members),
                           seconds <= Double(minutes * 60) {
                            let title = ATHLTHLocalization.choose(english: "Upper-body paired sets", norwegian: "Overkropp · supersett") + (variant == 0 ? " A" : " B")
                            var paired = PlannedSession(id: UUID(), title: title,
                                kind: .strength, scheduledStart: nil, durationMinutes: Int(ceil(seconds / 60)),
                                targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                                routeID: nil, exercises: [], notes: nil)
                            ATHLTHUnifiedWorkout.apply(blocks: members, title: title, routeID: nil, estimatedMinutes: Int(ceil(seconds / 60)), to: &paired)
                            append(paired, composed: true)
                        }
                    }
                }
            }
        }
        // Native timed cardio is a supported training mode, not an invented
        // movement. It is a fallback if no curated continuous recipe fits.
        let cardioKinds: [WorkoutKind] = distributed.isEmpty
            ? (isRunning ? [.running] : isWalking ? [.walking] : isMixed ? [.running, .walking] : [])
            : [WorkoutKind.running, .walking].filter { kind in
                ATHLTHCoachMode(rawValue: kind.rawValue).map { distributed[$0] != nil } ?? false
            }
        // A personalized running candidate is always considered alongside
        // library recipes. User duration is an upper budget, not a mandate.
        if cardioKinds.contains(.running), excluded.isEmpty {
            let evidence = aerobicEvidence[.running]
            let purpose: ATHLTHUniversalCoachPolicy.EndurancePreference = request.extraRecovery ? .easy :
                (composeSingleWorkout && selectedEndurance != .automatic ? selectedEndurance :
                    (sessionFocus == .speed ? .intervals : .easy))
            let blocks = ATHLTHUniversalCoachPolicy.runningRecipe(requested: minutes,
                evidence: evidence, speedFocus: false, purpose: purpose,
                outdoorsConfirmed: singleWorkoutIndoors == false)
            if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) {
                let title = ATHLTHUniversalCoachPolicy.runningRecipeTitle(blocks, purpose: ATHLTHUniversalCoachPolicy.endurancePurpose(purpose, evidence: evidence))
                var workout = PlannedSession(id: UUID(), title: title, kind: .running,
                    scheduledStart: nil, durationMinutes: Int(ceil(seconds / 60)),
                    targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                    routeID: nil, exercises: [], notes: nil)
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: nil,
                    estimatedMinutes: Int(ceil(seconds / 60)), to: &workout)
                append(workout, composed: true)
            }
        }
        // HIIT requires a real activity, intervals and available equipment.
        // No generic bare timer or automatic all-out effort.
        if distributed[.hiit] != nil && excluded.isEmpty &&
            !(composeSingleWorkout && (request.extraRecovery || singleWorkoutIntensity == .easy || singleWorkoutIntensity == .moderate)) {
            let bikeGear = ["stationary bike", "exercise bike", "ergometer bike", "bike", "bicycle", "ergometersykkel", "sykkel"].map(ATHLTHExerciseReferenceResolver.key)
            let confirmed = (bikeEquipmentConfirmed || bikeGear.contains { explicitGear.contains($0) })
                && !bikeGear.contains { unavailable.contains($0) }
            let blocks = ATHLTHUniversalCoachPolicy.bikeHIIT(requested: minutes,
                evidence: aerobicEvidence[.cycling], equipmentConfirmed: confirmed)
            if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) {
                let title = ATHLTHLocalization.choose(english: "Bike HIIT · controlled intervals", norwegian: "Sykkel-HIIT · kontrollerte drag")
                var workout = PlannedSession(id: UUID(), title: title, kind: .custom,
                    scheduledStart: nil, durationMinutes: Int(ceil(seconds / 60)),
                    targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                    routeID: nil, exercises: [], notes: nil)
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: nil,
                    estimatedMinutes: Int(ceil(seconds / 60)), to: &workout)
                append(workout, composed: true)
            }
        }
        if cardioKinds.contains(.walking) && excluded.isEmpty {
            let blocks = ATHLTHUniversalCoachPolicy.walkingRecipe(requested: minutes,
                evidence: aerobicEvidence[.walking], preference: request.extraRecovery ? .easy : selectedEndurance)
            if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) {
                let title = ATHLTHUniversalCoachPolicy.walkingRecipeTitle(blocks,
                    purpose: ATHLTHUniversalCoachPolicy.endurancePurpose(request.extraRecovery ? .easy : selectedEndurance, evidence: aerobicEvidence[.walking]))
                var workout = PlannedSession(id: UUID(), title: title, kind: .walking,
                    scheduledStart: nil, durationMinutes: Int(ceil(seconds / 60)),
                    targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                    routeID: nil, exercises: [], notes: nil)
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: nil,
                    estimatedMinutes: Int(ceil(seconds / 60)), to: &workout)
                append(workout, composed: true)
            }
        }
        for kind in cardioKinds where !composeSingleWorkout && sessionFocus != .speed && excluded.isEmpty &&
            !candidates.contains(where: { $0.kind == kind }) {
            var workout = PlannedSession(id: UUID(),
                title: kind == .running
                    ? ATHLTHLocalization.choose(english: "Easy run", norwegian: "Rolig løping")
                    : ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur"),
                kind: kind, scheduledStart: nil, durationMinutes: minutes,
                targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                routeID: nil, exercises: [], notes: nil)
            workout.workoutBlocks = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
            append(workout)
        }
        // Timed modes already supported by the shared block engine. Do not
        // fabricate a HIIT/circuit/sport prescription from a bare timer.
        for mode in distributed.keys where !mode.requiresLibraryRecipe &&
            ![ATHLTHCoachMode.strength, .running, .walking].contains(mode) &&
            !candidates.contains(where: { ATHLTHCoachMode.classify($0) == mode }) &&
            excluded.isEmpty {
            let duration = [.mobility, .yoga, .meditation].contains(mode) ? min(minutes, 20) :
                (composeSingleWorkout && [.cycling, .rowing, .stairClimber].contains(mode)
                    ? ATHLTHUniversalCoachPolicy.aerobicBudget(requested: minutes, evidence: aerobicEvidence[mode]) : minutes)
            var block = WorkoutTemplateBlock(sequence: 1, kind: .note, title: mode.title,
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: Double(duration * 60), targetWeightKilograms: nil,
                loadNote: nil, notes: nil, phase: .main)
            switch mode {
            case .yoga: block.wellnessKind = .yoga
            case .meditation: block.wellnessKind = .meditation
            case .mobility: block.wellnessKind = .stretching
            default: block.activityTag = mode.rawValue
            }
            let profile = ATHLTHUnifiedActivityProfile(blocks: [block])
            var workout = PlannedSession(id: UUID(), title: mode.title,
                kind: profile.workoutKind, scheduledStart: nil, durationMinutes: duration,
                targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                routeID: nil, exercises: [], notes: ATHLTHLocalization.choose(
                    english: "Comfortable, controlled effort. Adjust to experience and available equipment.",
                    norwegian: "Komfortabel, kontrollert innsats. Tilpass til erfaring og tilgjengelig utstyr."))
            workout.workoutBlocks = [block]
            workout.workoutCategory = profile.category
            append(workout)
        }
        guard !candidates.isEmpty else { throw LocalPlanningRecipeError.noCompatibleRecipe }
        if goalFocusedPlan {
            // The candidate shortlist must not discard the strongest goal
            // matches merely because another workout uses more of the time.
            let ranked = candidates.enumerated().map { offset, workout -> (Int, PlannedSession, Int) in
                let blocks = workout.resolvedWorkoutBlocks
                let direct = targetMuscles.reduce(0) { sum, muscle in
                    sum + min(6, ATHLTHUniversalCoachPolicy.directGoalSets(blocks, muscle: muscle))
                }
                let score = direct * 12 + ATHLTHCoachScheduleVariety.goalBonus(
                    sessionGoal, title: workout.title, exerciseNames: blocks.map(\.title))
                    + (composedIDs.contains(workout.id) ? 8 : 0)
                return (offset, workout, score)
            }
            candidates = ranked.sorted { $0.2 == $1.2 ? $0.0 < $1.0 : $0.2 > $1.2 }.map { $0.1 }
        } else {
            candidates.sort {
                abs(($0.durationMinutes ?? minutes) - minutes) < abs(($1.durationMinutes ?? minutes) - minutes)
            }
        }
        // Preserve both composed and existing recipes in the bounded shortlist.
        func shortlist(_ values: [PlannedSession], limit: Int) -> [PlannedSession] {
            let created = values.filter { composedIDs.contains($0.id) }
            let existing = values.filter { !composedIDs.contains($0.id) }
            // Do not discard an entire training method just because its
            // duration differs slightly. Retain the best fitting example of
            // each available method, while reserving room for library recipes.
            let method: (PlannedSession) -> WorkoutBlockGroupKind? = { $0.resolvedWorkoutBlocks.compactMap(\.groupKind).first }
            let rankedCreated = created.enumerated().sorted { left, right in
                let l = ATHLTHUniversalCoachPolicy.methodPreferenceBonus(method(left.element), goal: sessionGoal)
                let r = ATHLTHUniversalCoachPolicy.methodPreferenceBonus(method(right.element), goal: sessionGoal)
                return l == r ? left.offset < right.offset : l > r
            }.map(\.element)
            var seen = Set<String>()
            let diverse = rankedCreated.filter { seen.insert(method($0).map { String(describing: $0) } ?? "traditional").inserted }
            let ownLimit = min(max(0, limit - (existing.isEmpty ? 0 : 1)), max(max(1, limit / 3), diverse.count))
            let own = Array((diverse + rankedCreated.filter { candidate in !diverse.contains(where: { $0.id == candidate.id }) }).prefix(ownLimit))
            let library = Array(existing.prefix(limit - own.count))
            let ids = Set((own + library).map(\.id))
            return own + library + Array(values.filter { !ids.contains($0.id) }.prefix(max(0, limit - own.count - library.count)))
        }
        if !distributed.isEmpty {
            var balanced: [PlannedSession] = []
            let kinds = quotas.keys.filter { quotas[$0, default: 0] > 0 }.sorted { $0.rawValue < $1.rawValue }
            for kind in kinds {
                let compatible = candidates.filter { quotaMode($0) == kind }
                guard !compatible.isEmpty else { throw LocalPlanningRecipeError.missingMode(kind.title) }
                balanced.append(contentsOf: shortlist(compatible, limit: max(1, 24 / kinds.count)))
            }
            candidates = balanced
        } else {
            candidates = shortlist(candidates, limit: 24)
        }
        let labels = candidates.map { workout in
            workout.title + " · " + workout.kind.rawValue + " · " +
                String(workout.durationMinutes ?? minutes) + " min · " +
                (composedIDs.contains(workout.id) ? "Coach-composed · " : "Library recipe · ") +
                workout.resolvedWorkoutBlocks.prefix(8).map(\.title).joined(separator: ", ")
        }
        let context = "Primary training goal: " + String(trainingGoal.prefix(240)) +
            "\nRequested session focus: " + sessionFocus.title +
            (goalFocusedPlan
                ? "\nAvailable time ceiling: " + String(minutes) + " minutes. Prioritize the goal, effective recoverable training volume, specific movement selection, progression and adherence. Never add filler to use up the time. Respect equipment and restrictions."
                : "\nPreferred duration: " + String(minutes) + " minutes including preparation, rest and cooldown. Rank suitable recipes near this duration first; never override safety, equipment, or recorded aerobic exposure. Prefer meaningful training over filler; balance progression and recovery.") +
            (primaryGoalStrategy.map { "\nPrimary strategy: " + ATHLTHCoachGoalStrategy.principle($0) } ?? "") +
            (secondaryGoalStrategies.isEmpty ? "" : "\nSecondary goals, subordinate to the primary goal: " + secondaryGoalStrategies.map { ATHLTHCoachGoalStrategy.principle($0) }.joined(separator: "; ")) +
            (request.extraRecovery ? "\nPrefer low-fatigue recipes and extra recovery." : "") +
            "\n" + ATHLTHUniversalCoachPolicy.rankingContext + " " +
            request.userNotes + "\nGoals: " + request.goals.map(\.title).joined(separator: "; ")
        // Do not transmit the rich local context, even when PCC is chosen.
        // Only the separately sanitized official candidate representation is eligible.
        let privateContext = request.coachStrengthContext != nil ||
            request.injurySafetyNotes?.isEmpty == false || request.excludedMovements?.isEmpty == false ||
            !request.goals.isEmpty || request.existingDays.contains { !$0.existingSessions.isEmpty } ||
            request.reportedWeeklySessions != nil ||
            !strengthHistory.isEmpty || !recoveryMuscles.isEmpty || !aerobicEvidence.isEmpty ||
            !recentCompletedSessions.isEmpty || !recentCompletedMuscles.isEmpty ||
            !verifiedDropSetLoads.isEmpty || !favoriteExerciseIDs.isEmpty || !excludedExerciseIDs.isEmpty
        var ranked: [Int]?
        var rankingProvider: ATHLTHIntelligenceProvider = .rules
        if ATHLTHIntelligenceRoutingPolicy.supportsCloudPlanningModes(Set(distributed.keys)),
           cloudRankingConsent?() == true, !privateContext {
            ranked = try await ATHLTHIntelligenceEngine.cloudBuilderRecipeOrder(
                candidates, composedIDs: composedIDs, library: library,
                requestedMinutes: minutes, explicitRequest: true, containsPrivateContext: privateContext)
            if ranked != nil { rankingProvider = .appleCloud }
        }
        try Task.checkCancellation()
        if ranked == nil {
            ranked = try await ATHLTHIntelligenceEngine.localPlanningOrder(options: labels, context: context)
            if ranked != nil { rankingProvider = .appleLocal }
        }
        try Task.checkCancellation()
        onRankingProvider?(rankingProvider)
        // A model may return only its first few preferences. Keep all
        // validated alternatives so the scheduler can avoid repetition.
        var seenRank = Set<Int>()
        let rankedOrder = (ranked ?? []).filter { candidates.indices.contains($0) && seenRank.insert($0).inserted }
        let order = rankedOrder + candidates.indices.filter { !rankedOrder.contains($0) }
        let selected = order.map { candidates[$0] }
        func position(_ key: Int) -> Int {
            ATHLTHCoachScheduleVariety.position(key: key, startWeekday: startWeekday)
        }
        var history = request.existingDays.compactMap { day -> (position: Int, sessions: [String])? in
            let key = (day.weekNumber - 1) * 7 + day.dayIndex
            guard !replacingDateKeys.contains(key), !day.existingSessions.isEmpty else { return nil }
            return (position(key), day.existingSessions)
        }
        history.append(contentsOf: recentCompletedSessions)
        var muscleHistory = recentCompletedMuscles
        for (key, muscles) in plannedMusclesByDate where !replacingDateKeys.contains(key) {
            muscleHistory[position(key), default: []].formUnion(muscles)
        }
        // Precompute candidate metadata once for the full plan.
        let candidateNames = selected.map { workout in
            workout.resolvedWorkoutBlocks.filter { $0.resolvedPhase == .main && ($0.kind == .exercise || $0.kind == .run) }.map(\.title)
        }
        let candidateMuscles = selected.map { ATHLTHCoachScheduleVariety.muscleKeys($0.resolvedWorkoutBlocks) }
        // A plan may distribute muscle emphasis across multiple days.
        // Unlike a single session, not every workout must cover every chosen group.
        let requestedPlanMuscles = selectedMuscleGroups.subtracting(["Full body"])
        let muscleFocusBonuses = selected.map { workout -> Int in
            guard !requestedPlanMuscles.isEmpty, !selectedMuscleGroups.contains("Full body") else { return 0 }
            let covered = workout.resolvedWorkoutBlocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }.reduce(into: Set<String>()) { result, block in
                let primary = ATHLTHExerciseReferenceResolver.key(block.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? "")
                result.formUnion(ATHLTHUniversalCoachPolicy.selectedMuscleMatches(primary, groups: requestedPlanMuscles))
            }
            return covered.count * 25
        }
        let secondaryMuscles = selected.enumerated().map { index, workout in
            ATHLTHCoachScheduleVariety.secondaryMuscleKeys(workout.resolvedWorkoutBlocks).subtracting(candidateMuscles[index])
        }
        let libraryByID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let candidateVolumes = selected.map { ATHLTHPlanWeekBalanceAdvisor.muscleVolume(workouts: [$0]) }
        let concentrationPenalties = selected.map {
            ATHLTHUniversalCoachPolicy.sessionConcentrationPenalty($0.resolvedWorkoutBlocks, intent: strengthIntent)
        }
        let observedDose = ATHLTHCoachStrengthComparableHistory.recentMuscleDose(strengthHistory)
        let successfulKeys = ATHLTHCoachStrengthComparableHistory.successfulExerciseKeys(strengthHistory)
        let recipePreferences = selected.map {
            ATHLTHUniversalCoachPolicy.strengthRecipePreference($0, dose: observedDose, successfulKeys: successfulKeys)
        }
        let personalTiming = ATHLTHCoachStrengthComparableHistory.measuredTiming(strengthHistory)
        let personalDurations = selected.map { workout in
            workout.kind == .strength
                ? ATHLTHCoachStrengthComparableHistory.personalizedSeconds(workout.resolvedWorkoutBlocks, timing: personalTiming)
                    .map { Int(ceil($0 / 60)) } : nil
        }
        let volumeTargets = hasSpecificMuscleGoal ? targetMuscles :
            (selectedMuscleGroups.contains("Full body") ? Set(["Legs", "Glutes", "Chest", "Back", "Shoulders", "Arms", "Core"]) : [])
        let directTargetSets = selected.map { workout in
            Dictionary(uniqueKeysWithValues: volumeTargets.map { muscle in
                (muscle, ATHLTHUniversalCoachPolicy.directGoalSets(workout.resolvedWorkoutBlocks, muscle: muscle))
            })
        }
        // Soft planning reference only; actual dose depends on tolerance,
        // prior training and available sessions. No automatic set escalation.
        let weeklyVolumeReference = (request.coachStrengthContext?.completedStrengthSessions ?? 0) >= 8 ? 10 : 6
        let candidateAnchors = selected.map { workout -> Set<UUID> in
            guard workout.kind == .strength else { return [] }
            return Set(workout.resolvedWorkoutBlocks.compactMap { block -> UUID? in
                guard block.kind == .exercise, block.resolvedPhase == .main,
                      let id = block.exerciseID, let entry = libraryByID[id],
                      (ATHLTHUniversalCoachPolicy.strengthProfile(entry)?.compound == true ||
                       (hasSpecificMuscleGoal && !ATHLTHUniversalCoachPolicy.selectedMuscleMatches(
                           ATHLTHExerciseReferenceResolver.key(block.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? ""),
                           groups: targetMuscles).isEmpty)) else { return nil }
                return id
            })
        }
        let favoriteBonuses = selected.map { workout in
            composeSingleWorkout && singleWorkoutExercisePreference == .novel ? 0 : min(25, Set(workout.resolvedWorkoutBlocks.filter { $0.resolvedPhase == .main }.compactMap(\.exerciseID)).intersection(favoriteExerciseIDs).count * (singleWorkoutExercisePreference == .favorites ? 8 : 5))
        }
        let candidateModes = selected.map(quotaMode)
        let candidateMethods = selected.map { $0.resolvedWorkoutBlocks.compactMap(\.groupKind).first }
        let candidateDemand = selected.map { ATHLTHUniversalCoachPolicy.isDemanding($0.resolvedWorkoutBlocks) }
        let runLoadPenalty = selected.map { workout -> Int in
            guard workout.kind == .running else { return 0 }
            let evidence = aerobicEvidence[.running]
            let cap = ATHLTHUniversalCoachPolicy.aerobicBudget(requested: minutes, evidence: evidence)
            let duration = workout.durationMinutes ?? minutes
            var penalty = max(0, duration - cap) * 6
            let distance = workout.resolvedWorkoutBlocks.expandedForExecution().compactMap(\.distanceMeters).filter { $0.isFinite && $0 > 0 }.reduce(0, +)
            if let evidence, evidence.longestDistanceMeters > 0, distance > evidence.longestDistanceMeters {
                penalty += Int(min(100, (distance / evidence.longestDistanceMeters - 1) * 100))
            }
            let higherEffort = workout.resolvedWorkoutBlocks.contains {
                ($0.targetEffortRPE ?? 0) >= 6 || ($0.targetHeartRateZone ?? 0) >= 4
            }
            if (evidence?.hasRegularExposure != true || evidence?.reviewBeforeExtending == true) && higherEffort {
                penalty += 70
            }
            return penalty
        }
        var demandHistory = Set(plannedDemandingKeys.filter { !replacingDateKeys.contains($0) }.map(position))
        let hybrid = ((quotas[.strength, default: 0] + quotas[.circuit, default: 0] +
            kindCounts[.strength, default: 0] + kindCounts[.circuit, default: 0]) > 0) &&
            (quotas[.running, default: 0] + kindCounts[.running, default: 0] > 0)
        let concurrentPriority = ATHLTHUniversalCoachPolicy.concurrentPriority(
            trainingGoal: trainingGoal, sessionGoal: sessionGoal)
        var strengthPositions = Set(existingModes.filter { key, modes in
            !replacingDateKeys.contains(key) && (modes.contains(.strength) || modes.contains(.circuit))
        }.keys.map(position))
        let chosenPositions = Set(chosenKeys.map(position))
        let aerobicModes: Set<ATHLTHCoachMode> = [.running, .cycling, .rowing, .stairClimber, .walking]
        let goalBonuses = selected.enumerated().map { index, workout in
            ATHLTHCoachScheduleVariety.goalBonus(sessionGoal, title: workout.title, exerciseNames: candidateNames[index])
        }
        let progressionSignals = request.coachStrengthContext?.exerciseSignals ?? []
        let familiarNames = Set(progressionSignals.filter { $0.completedSessions >= 2 }
            .map { ATHLTHExerciseReferenceResolver.key($0.exercise) }).union(composeSingleWorkout ? Set(recentCompletedSessions.flatMap { $0.sessions }.map(ATHLTHExerciseReferenceResolver.key)) : [])
        let familiarityBonuses = candidateNames.map { names in
            let count = names.filter { familiarNames.contains(ATHLTHExerciseReferenceResolver.key($0)) }.count
            if composeSingleWorkout && (singleWorkoutVariation == .varied || singleWorkoutExercisePreference == .novel) { return -min(12, count * 4) }
            return min(12, count * (composeSingleWorkout && singleWorkoutVariation == .progression ? 6 : 4))
        }
        let daysEN = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        let daysNO = ["Mandag", "Tirsdag", "Onsdag", "Torsdag", "Fredag", "Lørdag", "Søndag"]
        var generatedCounts: [ATHLTHCoachMode: Int] = [:]
        var previousKind: ATHLTHCoachMode?
        var cardioCount = 0
        var outdoorCount = 0
        var weeks: [AIProgramDraftWeek] = []
        var previousStrengthAnchors: [Int: Set<UUID>] = [:]
        var lastQualityPosition: Int? = nil
        let raceGoal = isRunning || distributed[.running] != nil
            ? ATHLTHUniversalCoachPolicy.raceDistance(([trainingGoal, sessionGoal] + request.goals.map(\.title)).joined(separator: " ")) : nil
        for week in 0..<request.weekCount {
            try await Task.sleep(nanoseconds: 1_000_000)
            let chosen = chosenByWeek[week]
            var weekVolume: [String: Int] = [:]
            var weekDirectGoalSets: [String: Int] = [:]
            var weekSecondaryVolume: [String: Int] = [:]
            var weekEnduranceCount: [ATHLTHCoachMode: Int] = [:]
            var weekEnduranceMinutes: [ATHLTHCoachMode: Int] = [:]
            var currentStrengthAnchors: [Int: Set<UUID>] = [:]
            var weekQualityCount = 0
            let recoveryStart = request.initialRecovery && week == 0
            let phase = recoveryStart ? ATHLTHUniversalCoachPolicy.PlanWeekPhase.foundation :
                ATHLTHUniversalCoachPolicy.phase(week: week, totalWeeks: request.weekCount)
            let chronologicalDays = (1...7).sorted {
                position(week * 7 + $0) < position(week * 7 + $1)
            }
            let days = try chronologicalDays.map { weekday -> AIProgramDraftDay in
                var sessions: [AIProgramDraftSession] = []
                if chosen.contains(weekday) {
                    let datePosition = position(week * 7 + weekday)
                    let wanted = ATHLTHCoachModeAllocation.next(targets: quotas,
                        counts: generatedCounts, previous: previousKind)
                    let matchingIndices = selected.indices.filter { wanted == nil || candidateModes[$0] == wanted }
                    let alternatives = matchingIndices.filter { selected[$0].title != singleWorkoutPreviousTitle }
                    let eligibleIndices = composeSingleWorkout && singleWorkoutPreviousTitle != nil && !alternatives.isEmpty
                        ? alternatives : matchingIndices
                    let adjacentDemand = demandHistory.contains(datePosition - 1) ||
                        demandHistory.contains(datePosition + 1)
                    let preferLighter = !composeSingleWorkout && (adjacentDemand || recoveryStart)
                    let lighter = preferLighter ? eligibleIndices.filter { !candidateDemand[$0] } : []
                    let pool = lighter.isEmpty ? eligibleIndices : lighter
                    let index = pool.min { lhs, rhs in
                        func score(_ index: Int) -> Int {
                            let workout = selected[index]
                            let phasePenalty = phase == .build ? 0 :
                                (candidateDemand[index] ? 45 : 0) + (composedIDs.contains(workout.id) ? 0 : 12)
                            let initialRecoveryPenalty = recoveryStart && candidateDemand[index] ? 100 : 0
                            // A demanding preference ranks eligible strength work higher,
                            // but never overrides recovery or experience safeguards.
                            let intensityPenalty = composeSingleWorkout && !request.extraRecovery && singleWorkoutIntensity == .demanding && workout.kind == .strength && !candidateDemand[index] ? 8 : 0
                            let aerobic = workout.kind == .running || workout.kind == .walking
                            // Favor Coach-composed cardio in multi-week plans
                            // so the weekly role can be adapted without editing
                            // the original library workout or route.
                            let adaptivePenalty = !composeSingleWorkout && !composedIDs.contains(workout.id)
                                ? (aerobic ? 45 : (workout.kind == .strength ? 24 : 0)) : 0
                            let continuity = ATHLTHUniversalCoachPolicy.strengthContinuityBonus(
                                previous: previousStrengthAnchors[weekday, default: []],
                                candidate: candidateAnchors[index], varyWeeks: request.varyWeeks)
                            // Prefer distributing comparable primary working
                            // sets across the week; not a hard volume cap or
                            // a physiological recovery prediction.
                            let volumePenalty = ATHLTHUniversalCoachPolicy.weeklyOverlapPenalty(
                                direct: candidateVolumes[index].setsByMuscle,
                                secondary: candidateVolumes[index].secondarySetsByMuscle,
                                previousDirect: weekVolume, previousSecondary: weekSecondaryVolume)
                                + concentrationPenalties[index]
                            let goalDoseBonus = goalFocusedPlan && strengthIntent == .hypertrophy && !recoveryStart && phase != .lighter
                                ? min(45, directTargetSets[index].reduce(0) { sum, pair in
                                    sum + min(pair.value, max(0, weeklyVolumeReference - weekDirectGoalSets[pair.key, default: 0])) * 5
                                }) : 0
                            let actualMinutes = workout.durationMinutes ?? minutes
                            let durationTarget = aerobicModes.contains(candidateModes[index])
                                ? ATHLTHUniversalCoachPolicy.aerobicBudget(requested: minutes, evidence: aerobicEvidence[candidateModes[index]])
                                : minutes
                            let durationPenalty = request.aiChoosesDuration || (goalFocusedPlan && !composeSingleWorkout) ? 0 :
                                max(0, durationTarget - actualMinutes - 5) * (composeSingleWorkout ? 12 : 5) +
                                max(0, actualMinutes - durationTarget) * 3
                            // Only penalize likely time overruns. A slower personal
                            // pace must not reward an otherwise underfilled recipe.
                            let personalOverrun = composeSingleWorkout && !request.aiChoosesDuration
                                ? min(60, max(0, (personalDurations[index] ?? actualMinutes) - minutes) * 3) : 0
                            return personalOverrun + durationPenalty + intensityPenalty + initialRecoveryPenalty + phasePenalty + adaptivePenalty + volumePenalty - recipePreferences[index] - goalDoseBonus + index * 2 + runLoadPenalty[index] - continuity - goalBonuses[index] - familiarityBonuses[index] - favoriteBonuses[index] - muscleFocusBonuses[index] + ATHLTHCoachScheduleVariety.penalty(
                                title: workout.title, exerciseNames: candidateNames[index],
                                at: datePosition, history: history)
                                + ATHLTHCoachScheduleVariety.musclePenalty(candidateMuscles[index],
                                    at: datePosition, history: muscleHistory)
                                + ATHLTHCoachScheduleVariety.musclePenalty(secondaryMuscles[index],
                                    at: datePosition, history: muscleHistory) / 3
                                + ATHLTHUniversalCoachPolicy.methodPenalty(candidateMethods[index], intent: strengthIntent, minutes: minutes)
                                - ATHLTHUniversalCoachPolicy.methodPreferenceBonus(candidateMethods[index], goal: sessionGoal)
                                + ATHLTHUniversalCoachPolicy.nearbyDemandPenalty(
                                    demanding: candidateDemand[index], at: datePosition, history: demandHistory)
                                + (aerobicModes.contains(candidateModes[index])
                                   ? ATHLTHUniversalCoachPolicy.aerobicDurationPenalty(
                                       minutes: workout.durationMinutes ?? minutes,
                                       recentLongest: recentLongestByMode[candidateModes[index]]) : 0)
                        }
                        return score(lhs) < score(rhs)
                    } ?? 0
                    let source = selected[index]
                    let selectedMode = candidateModes[index]
                    if candidateDemand[index] { demandHistory.insert(datePosition) }
                    generatedCounts[selectedMode, default: 0] += 1
                    if selectedMode == .strength || selectedMode == .circuit { strengthPositions.insert(datePosition) }
                    previousKind = selectedMode
                    muscleHistory[datePosition, default: []].formUnion(candidateMuscles[index])
                    history.append((datePosition, [source.title + ": " +
                        source.resolvedWorkoutBlocks.map(\.title).joined(separator: ", ")]))
                    // New scheduled identity; preserve the executable recipe,
                    // not the source's invitation or old calendar metadata.
                    var workout = PlannedSession(id: UUID(), title: source.title,
                        kind: source.kind, scheduledStart: nil,
                        durationMinutes: source.durationMinutes,
                        targetDistanceKilometers: source.targetDistanceKilometers,
                        targetPaceSecondsPerKilometer: source.targetPaceSecondsPerKilometer,
                        routeID: source.routeID, exercises: source.exercises, notes: source.notes)
                    workout.workoutBlocks = source.resolvedWorkoutBlocks
                    workout.workoutCategory = source.workoutCategory
                    if composedIDs.contains(source.id), workout.kind == .strength,
                       (phase == .lighter || recoveryStart || request.extraRecovery), var blocks = workout.workoutBlocks {
                        if !composeSingleWorkout {
                            blocks = ATHLTHUniversalCoachPolicy.reducedStrengthBlocks(blocks)
                        } else {
                            // Reduce effort for a recovery request, not every
                            // two-set main movement into a single working set.
                            for i in blocks.indices where blocks[i].kind == .exercise && blocks[i].resolvedPhase == .main {
                                if let count = blocks[i].setCount, count > 2,
                                   blocks[i].groupID == nil, blocks[i].individualSetTargets?.isEmpty != false {
                                    blocks[i].setCount = 2
                                    blocks[i].targetWeightKilograms = nil
                                }
                                blocks[i].targetEffortRPE = min(6, blocks[i].targetEffortRPE ?? 6)
                            }
                        }
                        if recoveryStart {
                            for i in blocks.indices where blocks[i].kind == .exercise {
                                if let effort = blocks[i].targetEffortRPE { blocks[i].targetEffortRPE = min(6, effort) }
                            }
                        }
                        let duration = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks).map { Int(ceil($0 / 60)) } ?? workout.durationMinutes
                        let title = workout.title
                        let route = workout.routeID
                        ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title,
                            routeID: route, estimatedMinutes: duration, to: &workout)
                        workout.notes = (workout.notes ?? "") + "\n" +
                            (request.extraRecovery
                             ? ATHLTHLocalization.choose(english: "Extra recovery preference: keep effort and volume controlled.", norwegian: "Ekstra restitusjon: hold intensitet og mengde kontrollert.")
                             : (phase == .foundation
                                ? ATHLTHLocalization.choose(english: "Foundation week: fewer working sets or rounds.", norwegian: "Grunnlagsuke: færre arbeidssett eller runder.")
                                : ATHLTHLocalization.choose(english: "Recovery week: reduce sets and keep loads comfortable.", norwegian: "Roligere uke: færre sett og komfortabel belastning.")))
                    }
                    // Rebuild only Coach's own plain cardio recipe. Preserve
                    // explicit routes, distance goals, and user-authored recipes.
                    let towardTarget = !composeSingleWorkout && targetOffset.map {
                        let remaining = $0 - datePosition
                        return ATHLTHUniversalCoachPolicy.inTargetReviewWindow(remainingDays: remaining, race: raceGoal)
                    } == true
                    if composedIDs.contains(source.id), [.running, .walking].contains(workout.kind),
                       !composeSingleWorkout {
                        let running = workout.kind == .running
                        let evidence = aerobicEvidence[running ? .running : .walking]
                        let ordinal = weekEnduranceCount[selectedMode, default: 0]
                        let goalText = (trainingGoal + " " + sessionGoal).lowercased()
                        let speedGoal = sessionFocus == .speed || ["race", "speed", "konkurranse", "fart", "terskel", "5 km", "10 km"].contains { goalText.contains($0) }
                        var purpose = ATHLTHUniversalCoachPolicy.plannedEndurancePurpose(
                            ordinal: ordinal, phase: phase, evidence: evidence, towardTarget: towardTarget,
                            extraRecovery: request.extraRecovery || recoveryStart, speedGoal: speedGoal && running,
                            race: running ? raceGoal : nil)
                        if running && !towardTarget && phase == .build && !request.extraRecovery &&
                            singleWorkoutIndoors == false && ordinal == 1 &&
                            ["bakke", "motbakke", "hill"].contains(where: { goalText.contains($0) }) {
                            purpose = ATHLTHUniversalCoachPolicy.endurancePurpose(.hills, evidence: evidence)
                        }
                        if hybrid && running {
                            let nextMode = ATHLTHCoachModeAllocation.next(targets: quotas,
                                counts: generatedCounts, previous: previousKind)
                            let nextStrength = chosenPositions.contains(datePosition + 1) &&
                                (nextMode == .strength || nextMode == .circuit)
                            let adjacentStrength = strengthPositions.contains(datePosition - 1) ||
                                strengthPositions.contains(datePosition + 1) || nextStrength
                            purpose = ATHLTHUniversalCoachPolicy.concurrentRunningPurpose(
                                purpose, priority: concurrentPriority, adjacentStrength: adjacentStrength)
                        }
                        let nearQuality = lastQualityPosition.map { datePosition - $0 <= 1 } ?? false
                        let nearDemand = demandHistory.contains(datePosition - 1) || demandHistory.contains(datePosition + 1)
                        if (weekQualityCount > 0 || nearQuality || nearDemand) &&
                            [.steady, .threshold, .intervals, .hills].contains(purpose) { purpose = .easy }
                        let duration = ATHLTHUniversalCoachPolicy.enduranceMinutes(requested: minutes, evidence: evidence,
                            purpose: purpose, lighter: phase == .lighter || recoveryStart, towardTarget: towardTarget)
                        var blocks = running
                            ? ATHLTHUniversalCoachPolicy.runningRecipe(requested: duration, evidence: evidence, speedFocus: false, purpose: purpose,
                                outdoorsConfirmed: singleWorkoutIndoors == false)
                            : ATHLTHUniversalCoachPolicy.walkingRecipe(requested: duration, evidence: evidence, preference: purpose)
                        if let indoors = singleWorkoutIndoors {
                            for i in blocks.indices where blocks[i].kind == .run {
                                blocks[i].isIndoor = indoors
                                if !indoors { blocks[i].treadmillInclinePercent = nil }
                            }
                        }
                        if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) {
                            let title = running ? ATHLTHUniversalCoachPolicy.runningRecipeTitle(blocks, purpose: purpose)
                                : ATHLTHUniversalCoachPolicy.walkingRecipeTitle(blocks, purpose: purpose)
                            ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: nil,
                                estimatedMinutes: Int(ceil(seconds / 60)), to: &workout)
                            if towardTarget {
                                workout.notes = (workout.notes ?? "") + "\n" + ATHLTHLocalization.choose(
                                    english: "Reduced training before your target date; confirm the event-specific plan separately.",
                                    norwegian: "Redusert treningsmengde frem mot måldatoen. Vurder konkurransespesifikk plan separat.")
                            }
                        }
                    } else if !request.aiChoosesDuration, var blocks = workout.workoutBlocks,
                       blocks.count == 1, blocks[0].kind == .run,
                       blocks[0].distanceMeters == nil,
                       let seconds = blocks[0].durationSeconds, seconds > Double(minuteCeiling * 60) {
                        blocks[0].durationSeconds = Double(minuteCeiling * 60)
                        workout.workoutBlocks = blocks
                        workout.durationMinutes = minuteCeiling
                    }
                    // Balance compatible cardio environments without changing
                    // route, hill, treadmill or other sport-specific targets.
                    if let percent = outdoorSharePercent, singleWorkoutIndoors == nil,
                       [.running, .walking].contains(workout.kind) {
                        cardioCount += 1
                        let preferOutdoor = ATHLTHUniversalCoachPolicy.wantsOutdoor(
                            nextCount: cardioCount, outdoorCount: outdoorCount, percent: percent)
                        if ATHLTHUniversalCoachPolicy.canTransferCardio(workout),
                           var blocks = workout.workoutBlocks {
                            for i in blocks.indices where blocks[i].kind == .run { blocks[i].isIndoor = !preferOutdoor }
                            workout.workoutBlocks = blocks
                        }
                        let cardio = workout.resolvedWorkoutBlocks.filter { $0.kind == .run }
                        if !cardio.isEmpty && cardio.allSatisfy({ $0.isIndoor != true }) { outdoorCount += 1 }
                    }
                    if composedIDs.contains(source.id), [.running, .walking].contains(workout.kind) {
                        // Rebuilt or environment-adjusted recipes must not retain
                        // a stale outdoor/treadmill identity from their source.
                        guard let bound = ATHLTHUniversalCoachPolicy.bindCoachCardio(workout.resolvedWorkoutBlocks,
                            library: cardioLibrary) else { throw LocalPlanningRecipeError.noCompatibleRecipe }
                        workout.workoutBlocks = bound
                    }
                    // Use the actual expanded recipe, including rounds, rest
                    // and timed warm-up/cooldown, for the proposal summary.
                    if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: workout.resolvedWorkoutBlocks,
                        defaultActivity: workout.kind == .walking ? .walking : .running) {
                        workout.durationMinutes = Int(ceil(seconds / 60))
                    }
                    var durationReason: String?
                    if !request.aiChoosesDuration, let actual = workout.durationMinutes,
                       actual < minutes - max(5, minutes / 6) {
                        let explanation: String
                        if aerobicModes.contains(selectedMode) &&
                            ATHLTHUniversalCoachPolicy.aerobicBudget(requested: minutes, evidence: aerobicEvidence[selectedMode]) < minutes {
                            explanation = ATHLTHLocalization.choose(
                                english: "Shorter than requested: duration is limited by verified recent endurance exposure. Review your training history before extending it.",
                                norwegian: "Kortere enn ønsket: varigheten er begrenset av dokumentert utholdenhetstrening. Kontroller treningshistorikken før du forlenger økten.")
                        } else if recoveryStart || phase == .lighter || request.extraRecovery {
                            explanation = ATHLTHLocalization.choose(
                                english: "Shorter than requested to keep this recovery session within its planned load.",
                                norwegian: "Kortere enn ønsket for å holde denne restitusjonsøkten innenfor planlagt belastning.")
                        } else if goalFocusedPlan {
                            explanation = ATHLTHLocalization.choose(
                                english: "Available time is a ceiling. This recipe leaves time unused rather than adding work just to fill it.",
                                norwegian: "Tilgjengelig tid er en øvre ramme. Økten bruker ikke hele tiden fremfor å legge til arbeid bare for å fylle den.")
                        } else {
                            explanation = ATHLTHLocalization.choose(
                                english: "Shorter than requested: the compatible executable recipe did not fill the target duration. Review before approval.",
                                norwegian: "Kortere enn ønsket: den kompatible, gjennomførbare økten fyller ikke ønsket varighet. Se over før godkjenning.")
                        }
                        durationReason = ATHLTHLocalization.choose(english: "Requested \(minutes) min · estimated \(actual) min. ",
                                norwegian: "Ønsket \(minutes) min · estimert \(actual) min. ") + explanation
                        workout.notes = (workout.notes ?? "") + "\n" + (durationReason ?? "")
                    }
                    if [.running, .walking].contains(workout.kind) {
                        weekEnduranceCount[selectedMode, default: 0] += 1
                        if let duration = workout.durationMinutes { weekEnduranceMinutes[selectedMode, default: 0] += duration }
                        if workout.resolvedWorkoutBlocks.contains(where: {
                            $0.resolvedPhase == .main && (($0.targetEffortRPE ?? 0) >= 4 || ($0.targetHeartRateZone ?? 0) >= 4)
                        }) {
                            weekQualityCount += 1
                            lastQualityPosition = datePosition
                        }
                    }
                    if workout.kind == .strength { currentStrengthAnchors[weekday] = candidateAnchors[index] }
                    if workout.kind == .strength && goalFocusedPlan {
                        for muscle in volumeTargets {
                            weekDirectGoalSets[muscle, default: 0] += ATHLTHUniversalCoachPolicy.directGoalSets(workout.resolvedWorkoutBlocks, muscle: muscle)
                        }
                    }
                    let actualVolume = ATHLTHPlanWeekBalanceAdvisor.muscleVolume(workouts: [workout])
                    for (muscle, sets) in actualVolume.setsByMuscle { weekVolume[muscle, default: 0] += sets }
                    for (muscle, sets) in actualVolume.secondarySetsByMuscle { weekSecondaryVolume[muscle, default: 0] += sets }
                    var reasons = [composedIDs.contains(source.id)
                        ? ATHLTHLocalization.choose(english: "Composed from eligible library exercises or activities.", norwegian: "Satt sammen av aktuelle øvelser eller aktiviteter fra biblioteket.")
                        : ATHLTHLocalization.choose(english: "Selected an existing compatible library recipe.", norwegian: "Valgt blant kompatible treningsøkter i biblioteket.")]
                    if let durationReason { reasons.insert(durationReason, at: 0) }
                    if composeSingleWorkout, let personal = ATHLTHCoachStrengthComparableHistory.personalizedSeconds(
                        workout.resolvedWorkoutBlocks, timing: personalTiming).map({ Int(ceil($0 / 60)) }),
                       personal != workout.durationMinutes {
                        reasons.append(ATHLTHLocalization.choose(
                            english: "Estimated from your recorded training pace: about \(personal) min. Planned targets are unchanged.",
                            norwegian: "Estimert fra ditt registrerte treningstempo: ca. \(personal) min. Planlagte mål er uendret."))
                    }
                    if goalFocusedPlan, strengthIntent == .hypertrophy, workout.kind == .strength, !volumeTargets.isEmpty {
                        let dose = volumeTargets.sorted().compactMap { muscle -> String? in
                            let sets = ATHLTHUniversalCoachPolicy.directGoalSets(workout.resolvedWorkoutBlocks, muscle: muscle)
                            return sets > 0 ? "\(muscle): \(sets)" : nil
                        }
                        if !dose.isEmpty {
                            reasons.append(ATHLTHLocalization.choose(
                                english: "Comparable direct working sets by target (not additive): ",
                                norwegian: "Sammenlignbare direkte arbeidssett per mål (skal ikke summeres): ") + dose.joined(separator: " · "))
                        }
                    }
                    if preferLighter && !lighter.isEmpty && lighter.count < eligibleIndices.count {
                        reasons.append(ATHLTHLocalization.choose(
                            english: recoveryStart ? "A lighter session fits your recovery start." : "A lighter session separates demanding training days.",
                            norwegian: recoveryStart ? "En lettere økt gir deg den rolige starten du valgte." : "Du får en lettere økt fordi en av nabodagene har høy belastning."
                        ))
                    }
                    if !candidateAnchors[index].isDisjoint(with: previousStrengthAnchors[weekday, default: []]) {
                        reasons.append(ATHLTHLocalization.choose(english: "Retains familiar key movements for comparable progress across weeks.", norwegian: "Beholder sentrale øvelser fra forrige uke for sammenlignbar progresjon."))
                    }
                    if !composeSingleWorkout && [.running, .walking].contains(workout.kind),
                       ATHLTHUniversalCoachPolicy.exceedsRecordedWeeklyMinutes(
                        weekEnduranceMinutes[selectedMode, default: 0], evidence: aerobicEvidence[selectedMode]) {
                        reasons.append(ATHLTHLocalization.choose(
                            english: "Generated sessions for this activity now exceed your recorded weekly average over the last four weeks. Review the total before accepting; recordings may be incomplete.",
                            norwegian: "De foreslåtte øktene for denne aktiviteten overstiger nå ditt registrerte ukesgjennomsnitt fra de siste fire ukene. Vurder samlet mengde før du godkjenner; historikken kan være ufullstendig."))
                    }
                    if !Set(workout.resolvedWorkoutBlocks.filter { $0.resolvedPhase == .main }.compactMap(\.exerciseID)).isDisjoint(with: favoriteExerciseIDs) {
                        reasons.append(ATHLTHLocalization.choose(english: "Includes compatible exercises from your favourites.", norwegian: "Inneholder passende øvelser fra Favoritter."))
                    }
                    if strengthIntent == .hypertrophy && workout.kind == .strength {
                        let evidenceIDs = Set(workout.resolvedWorkoutBlocks.compactMap { block -> String? in
                            guard block.kind == .exercise, block.resolvedPhase == .main, let id = block.exerciseID,
                                  let entry = libraryByID[id] else { return nil }
                            return ATHLTHUniversalCoachPolicy.strengthProfile(entry)?.evidenceID
                        })
                        let references = ATHLTHUniversalCoachPolicy.evidenceSources.filter { evidenceIDs.contains($0.id) }
                        if !references.isEmpty {
                            reasons.append(ATHLTHLocalization.choose(
                                english: "Selected movements with relevant hypertrophy research: ",
                                norwegian: "Valgte øvelser med relevant forskning på muskelvekst: ") +
                                references.map { $0.reference + " (" + String($0.year) + ")" }.joined(separator: "; ") +
                                ". " + ATHLTHLocalization.choose(english: "The findings are context-specific, not universal exercise rankings.", norwegian: "Funnene gjelder bestemte sammenligninger, ikke en universell rangering av øvelser."))
                        }
                    }
                    if wanted != nil {
                        reasons.append(ATHLTHLocalization.choose(english: "Fills the planned share of \(selectedMode.title).", norwegian: "Bidrar til ønsket andel \(selectedMode.title)."))
                    }
                    if goalBonuses[index] > 0 {
                        reasons.append(ATHLTHLocalization.choose(english: "Matches terms in your stated training focus.", norwegian: "Samsvarer med ord i treningsfokuset ditt."))
                    }
                    if recoveryStart {
                        reasons.append(ATHLTHLocalization.choose(english: "Recent recovery measurements favour a controlled start; reassess before training.", norwegian: "Ferske restitusjonsmålinger taler for en kontrollert oppstart. Vurder dagsformen før økten."))
                    }
                    if phase != .build && composedIDs.contains(source.id) && workout.kind == .strength {
                        reasons.append(ATHLTHLocalization.choose(english: "Working-set volume is reviewed for this plan phase.", norwegian: "Arbeidssettene vurderes for denne fasen av planen."))
                    }
                    if workout.kind == .running, let raceGoal, !composeSingleWorkout {
                        reasons.append(ATHLTHLocalization.choose(english: "Training emphasis is adapted to the stated distance goal: ", norwegian: "Treningsfokuset er tilpasset oppgitt distansemål: ") + raceGoal.title + ".")
                        if (aerobicEvidence[.running]?.longestDistanceMeters ?? 0) < raceGoal.meters {
                            reasons.append(ATHLTHLocalization.choose(english: "Recorded distance alone does not establish event readiness. Review your preparation separately before racing.", norwegian: "Registrert distanse alene bekrefter ikke konkurranseform. Vurder forberedelsene særskilt før konkurransen."))
                        }
                    }
                    if workout.kind == .running && aerobicEvidence[.running]?.reviewBeforeExtending == true {
                        reasons.append(ATHLTHLocalization.choose(english: "Recent recorded running exposure was considered before extending duration.", norwegian: "Nylig registrert løpsmengde er vurdert før eventuell økning av varighet."))
                    }
                    sessions = [AIProgramDraftSession(title: workout.title, kind: workout.kind.rawValue,
                        durationMinutes: workout.durationMinutes, targetDistanceKilometers: workout.targetDistanceKilometers,
                        targetPaceSecondsPerKilometer: workout.targetPaceSecondsPerKilometer,
                        notes: workout.notes, exercises: [], authoredWorkout: workout,
                        coachReason: reasons.joined(separator: " "))]
                }
                return AIProgramDraftDay(dayIndex: weekday,
                    title: ATHLTHLocalization.choose(english: daysEN[weekday - 1], norwegian: daysNO[weekday - 1]), sessions: sessions)
            }
            previousStrengthAnchors = currentStrengthAnchors
            weeks.append(AIProgramDraftWeek(weekNumber: week + 1,
                title: ATHLTHLocalization.choose(english: "Week \(week + 1)", norwegian: "Uke \(week + 1)"), days: days.sorted { $0.dayIndex < $1.dayIndex }))
        }
        let draft = AIProgramDraft(title: ATHLTHLocalization.choose(english: "Coach training plan", norwegian: "Treningsplan fra Coach"),
            summary: composeSingleWorkout
                ? ATHLTHLocalization.choose(english: "Composed from compatible exercises or activities for your selected goals, equipment and time.", norwegian: "Satt sammen av aktuelle øvelser eller aktiviteter ut fra dine valgte mål, utstyr og tid.")
                : ATHLTHLocalization.choose(english: "Library and Coach-composed workouts selected for your goals and time.", norwegian: "Bibliotekøkter og egenkomponerte økter valgt ut fra mål og tid."), weeks: weeks)
        try await Task.sleep(nanoseconds: 1_000_000)
        let actualModes = draft.weeks.flatMap(\.days).flatMap(\.sessions).compactMap { $0.authoredWorkout }.map(quotaMode)
        let actualCounts = Dictionary(grouping: actualModes, by: { $0 }).mapValues(\.count)
        guard draft.sessionCount == slots,
              quotas.allSatisfy({ actualCounts[$0.key, default: 0] == $0.value }),
              distributed.isEmpty || actualCounts.keys.allSatisfy({ quotas[$0, default: 0] > 0 }),
              draft.weeks.flatMap(\.days).flatMap(\.sessions).allSatisfy({ item in
                  guard let workout = item.authoredWorkout else { return false }
                  return accepts(workout) && executable(workout)
              }) else { throw AIProgramError.invalidProgram }
        guard ATHLTHPlanDraftValidator.issues(in: draft, expectedWeeks: request.weekCount,
            allowedDayIndexes: allowedDays, maximumSessionsPerWeek: request.sessionsPerWeek,
            requireFullWeeks: true, requireExecutableWorkouts: true).isEmpty else { throw AIProgramError.invalidProgram }
        if goalFocusedPlan {
            let issues = ATHLTHCoachGoalStrategy.qualityIssues(draft,
                ceiling: request.aiChoosesDuration ? nil : minuteCeiling,
                targets: hasSpecificMuscleGoal ? targetMuscles : [], exclusive: strictMuscleGoal,
                primary: primaryGoalStrategy, selected: Set(distributed.keys))
            guard issues.isEmpty else { throw AIProgramError.invalidProgram }
        }
        return draft
    }

}

enum AIProgramError: LocalizedError, Equatable {
    case noGoals
    case unavailable
    case rateLimited(retryAfterSeconds: Int)
    case premiumRequired
    case sessionExpired
    case unsafeProgram
    case invalidProgram
    case invalidRequest

    var canRetry: Bool {
        self == .unavailable || self == .invalidProgram
    }

    var cooldownSeconds: Int? {
        guard case .rateLimited(let seconds) = self else { return nil }
        return seconds
    }

    var errorDescription: String? {
        switch self {
        case .noGoals:
            return ATHLTHLocalization.choose(
                english: "Choose at least one goal before generating a program.",
                norwegian: "Velg minst ett mål før treningsplanen lages."
            )
        case .unavailable:
            return ATHLTHLocalization.choose(
                english: "ATHLTH Coach is temporarily unavailable. Your choices are saved in this form. Please try again.",
                norwegian: "ATHLTH Coach er midlertidig utilgjengelig. Valgene dine er fortsatt her. Prøv igjen."
            )
        case .rateLimited(let seconds):
            let minutes = max(1, Int(ceil(Double(seconds) / 60.0)))
            return ATHLTHLocalization.choose(
                english: "ATHLTH Coach is temporarily busy. Try again in about \(minutes) min. Your choices are preserved.",
                norwegian: "ATHLTH Coach er midlertidig opptatt. Prøv igjen om omtrent \(minutes) min. Valgene dine er beholdt."
            )
        case .premiumRequired:
            return ATHLTHLocalization.choose(
                english: "An active ATHLTH+ subscription or trial is needed to use Coach.",
                norwegian: "Du trenger aktivt ATHLTH+-abonnement eller prøveperiode for å bruke Coach."
            )
        case .sessionExpired:
            return ATHLTHLocalization.choose(
                english: "Your sign-in session has expired. Sign in again and retry.",
                norwegian: "Innloggingen din har utløpt. Logg inn på nytt og prøv igjen."
            )
        case .unsafeProgram:
            return ATHLTHLocalization.choose(
                english: "Coach suggested an exercise you excluded. No plan was saved. Review the restrictions and try again.",
                norwegian: "Coach foreslo en øvelse du har utelukket. Ingen plan ble lagret. Kontroller begrensningene og prøv igjen."
            )
        case .invalidProgram:
            return ATHLTHLocalization.choose(
                english: "Coach could not finish a valid plan. Your choices are preserved. Please try again.",
                norwegian: "Coach klarte ikke å fullføre en gyldig treningsplan. Valgene dine er beholdt. Prøv igjen."
            )
        case .invalidRequest:
            return ATHLTHLocalization.choose(
                english: "Some plan choices need checking before Coach can continue.",
                norwegian: "Kontroller planvalgene før Coach kan fortsette."
            )
        }
    }
}
