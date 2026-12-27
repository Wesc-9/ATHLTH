import Foundation

/// Make the library's Running cardio exercise use the exact same run step
/// editor and execution model as 'Add running exercise'. This also upgrades
/// an older Running row when the athlete explicitly opens it for editing.
enum ATHLTHCardioChoice: String, Codable, CaseIterable, Identifiable, Hashable {
    case ordinary, treadmill, incline
    var id: Self { self }
    func title(walking: Bool) -> String {
        switch (walking, self) {
        case (true, .ordinary): return ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")
        case (true, .treadmill): return ATHLTHLocalization.choose(english: "Treadmill walking", norwegian: "Gå på tredemølle")
        case (true, .incline): return ATHLTHLocalization.choose(english: "Incline treadmill walk", norwegian: "Gå på tredemølle med stigning")
        case (false, .ordinary): return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case (false, .treadmill): return ATHLTHLocalization.choose(english: "Treadmill running", norwegian: "Løping på tredemølle")
        case (false, .incline): return ATHLTHLocalization.choose(english: "Incline treadmill running", norwegian: "Løping på tredemølle med stigning")
        }
    }
    func symbol(walking: Bool) -> String {
        self == .ordinary ? (walking ? "figure.walk" : "figure.run") : "figure.run.treadmill"
    }
    @MainActor
    func libraryEntry(walking: Bool, entries: [ExerciseLibraryEntry]) -> ExerciseLibraryEntry? {
        entries.first { entry in
            guard entry.source != .custom else { return false }
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let slug = entry.sourceIdentifier
            let inclined = ATHLTHRunningLibraryExerciseAdapter.isInclineTreadmill(title: name, slug: slug)
            switch (walking, self) {
            case (true, .ordinary): return slug == "walking" || ["walking", "walk", "gå", "gange"].contains(name)
            case (false, .ordinary): return slug == "running" || ["running", "run", "løping", "løp"].contains(name)
            case (true, .treadmill): return !inclined && ATHLTHRunningLibraryExerciseAdapter.isWalkingTreadmill(name, slug: slug)
            case (false, .treadmill): return !inclined && (["treadmill-running", "treadmill-run", "athlth-native-treadmill-running"].contains(slug ?? "") || ATHLTHRunningLibraryExerciseAdapter.isBasicTreadmillRunTitle(name))
            case (true, .incline): return inclined && ATHLTHRunningLibraryExerciseAdapter.isWalkingTreadmill(name, slug: slug)
            case (false, .incline): return inclined && !ATHLTHRunningLibraryExerciseAdapter.isWalkingTreadmill(name, slug: slug)
            }
        }
    }
    @MainActor
    func libraryBlock(walking: Bool, entries: [ExerciseLibraryEntry], phase: WorkoutPhaseKind) -> WorkoutTemplateBlock? {
        guard let entry = libraryEntry(walking: walking, entries: entries) else { return nil }
        return ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: phase)
    }
}

enum ATHLTHRunningLibraryExerciseAdapter {
    static func isInclineTreadmill(title: String, slug: String?) -> Bool {
        let key = title.lowercased()
        return ["incline-treadmill-walk", "incline-treadmill-running", "athlth-native-incline-treadmill-running"].contains(slug ?? "") ||
            (["incline", "stigning"].contains { key.contains($0) } &&
             ["treadmill", "tredemølle", "mølle"].contains { key.contains($0) })
    }
    static func supportsIncline(_ block: WorkoutTemplateBlock) -> Bool {
        if ["treadmill-running", "treadmill-run", "athlth-native-treadmill-running", "treadmill-walking", "athlth-native-treadmill-walking"].contains(block.exerciseSlug ?? "") { return false }
        return isInclineTreadmill(title: block.title, slug: block.exerciseSlug)
    }
    static let hillRunningSlug = "athlth-native-hill-running"
    static let hillWalkingSlug = "athlth-native-hill-walking"
    /// Outdoor uphill cardio with a chosen gradient. Never a treadmill.
    static func isHill(_ block: WorkoutTemplateBlock) -> Bool {
        [hillRunningSlug, hillWalkingSlug].contains(block.exerciseSlug ?? "")
    }
    static func hillTitle(walking: Bool) -> String {
        walking ? ATHLTHLocalization.choose(english: "Uphill Walking", norwegian: "Gå i bakke")
            : ATHLTHLocalization.choose(english: "Uphill Running", norwegian: "Løping i bakke")
    }

    /// What the recorder should measure during this step, if anything.
    static func climbTarget(_ block: WorkoutTemplateBlock) -> ATHLTHClimbTarget? {
        if isStairs(block) { return .init(kind: .stairs, steps: stairSteps(block)) }
        if isHill(block) { return .init(kind: .hill, gradientPercent: block.targetGradientPercent) }
        return nil
    }

    static let stairRunningSlug = "athlth-native-stair-running"
    static let stairWalkingSlug = "athlth-native-stair-walking"
    /// A typical stair riser, used to estimate height from a step count.
    static let stairStepHeightMeters = ATHLTHClimbMath.stairStepHeightMeters
    static func isStairs(_ block: WorkoutTemplateBlock) -> Bool {
        [stairRunningSlug, stairWalkingSlug].contains(block.exerciseSlug ?? "")
    }
    /// Steps are kept as planned height, so no saved format has to change.
    static func stairSteps(_ block: WorkoutTemplateBlock) -> Int? {
        guard isStairs(block), let metres = block.targetElevationGainMeters,
              metres.isFinite, metres > 0, metres <= 2_000 else { return nil }
        return Int((metres / stairStepHeightMeters).rounded())
    }
    static func settingStairSteps(_ steps: Int, on block: inout WorkoutTemplateBlock) {
        block.targetElevationGainMeters = steps > 0 ? Double(steps) * stairStepHeightMeters : nil
    }
    static func stairText(_ block: WorkoutTemplateBlock) -> String? {
        guard let steps = stairSteps(block), let metres = block.targetElevationGainMeters else { return nil }
        let height = Int(metres.rounded())
        return ATHLTHLocalization.choose(english: "\(steps) steps · ≈\(height) m up",
                                         norwegian: "\(steps) trinn · ≈\(height) hm")
    }

    static func isBasicTreadmillRunTitle(_ title: String) -> Bool {
        ["løping på tredemølle", "løp på tredemølle", "løping på mølle", "løp på mølle", "treadmill running",
         "treadmill run", "running on a treadmill", "running (treadmill)", "tredemølle", "treadmill"]
            .contains(title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    static func isWalkingTreadmill(_ title: String, slug: String?) -> Bool {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["walking on a treadmill", "treadmill walking", "gå på mølle", "gå på tredemølle", "gåing på tredemølle", "gange på tredemølle", "gåing på tredemølle med stigning", "gå på tredemølle med stigning", "incline treadmill walk"].contains(normalized) || ["incline-treadmill-walk", "treadmill-walking", "athlth-native-treadmill-walking"].contains(slug ?? "")
    }

    static func isTreadmill(_ block: WorkoutTemplateBlock) -> Bool {
        isBasicTreadmillRunTitle(block.title) || isInclineTreadmill(title: block.title, slug: block.exerciseSlug) || isWalkingTreadmill(block.title, slug: block.exerciseSlug) || ["treadmill-running", "athlth-native-treadmill-running", "treadmill-run"].contains(block.exerciseSlug ?? "")
    }

    @MainActor
    static func block(for entry: ExerciseLibraryEntry, phase: WorkoutPhaseKind) -> WorkoutTemplateBlock {
        let hold = ATHLTHPlankDefaults.duration(name: entry.name, slug: entry.sourceIdentifier)
        var block = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: entry.name,
            exerciseSlug: entry.sourceIdentifier, distanceMeters: nil,
            repetitions: hold == nil ? 10 : nil, durationSeconds: hold.map { Double($0) },
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: phase)
        block.exerciseID = entry.id
        block.exerciseSnapshot = entry.source == .custom && entry.exercise.isVisibleOutsideOwnerLibrary
            ? ATHLTHExerciseReferenceResolver.shareableSnapshot(entry.exercise) : nil
        block.setCount = 3
        block.restBetweenSetsSeconds = 90
        block = adapt(block)
        block.assessmentMethod = ATHLTHAssessmentMethod.normalized(entry.exercise.assessmentMethod, for: block)
        return block
    }

    static func adapt(_ source: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        if source.kind == .run, isTreadmill(source) {
            var updated = source
            updated.isIndoor = true
            updated.routeID = nil
            updated.treadmillInclinePercent = supportsIncline(source) ? max(0.5, source.treadmillInclinePercent ?? 0.5) : 0
            return updated
        }
        guard source.kind == .exercise, source.groupID == nil else { return source }
        if isStairs(source) {
            var block = source
            let walking = source.exerciseSlug == stairWalkingSlug
            block.kind = .run
            block.cardioActivity = walking ? .walking : .running
            block.title = walking ? ATHLTHLocalization.choose(english: "Stair Walking", norwegian: "Gå i trapp")
                : ATHLTHLocalization.choose(english: "Stair Running", norwegian: "Løping i trapp")
            // Outdoors to begin with; a stairwell can still be chosen.
            block.isIndoor = false
            block.treadmillInclinePercent = nil
            block.setCount = nil
            block.restBetweenSetsSeconds = nil
            block.repetitions = nil
            block.targetWeightKilograms = nil
            block.loadNote = nil
            return block
        }
        if isHill(source) {
            var block = source
            let walking = source.exerciseSlug == hillWalkingSlug
            block.kind = .run
            block.cardioActivity = walking ? .walking : .running
            block.title = hillTitle(walking: walking)
            block.isIndoor = false
            block.treadmillInclinePercent = nil
            block.targetGradientPercent = source.targetGradientPercent ?? 5
            block.setCount = nil
            block.restBetweenSetsSeconds = nil
            block.repetitions = nil
            block.targetWeightKilograms = nil
            block.loadNote = nil
            return block
        }
        let normalized = source.title.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let walkingTreadmill = isWalkingTreadmill(source.title, slug: source.exerciseSlug)
        let isTreadmill = Self.isTreadmill(source) && !walkingTreadmill
        let isRunning = [
            "running", "run", "løping", "løp", "jogging", "jogg"
        ].contains(normalized)
        let isWalking = ["walking", "walk", "gå", "gåing", "gange"].contains(normalized) || source.exerciseSlug == "walking" || walkingTreadmill
        guard isRunning || isTreadmill || isWalking else { return source }

        var block = source
        block.kind = .run
        block.cardioActivity = isWalking ? .walking : .running
        let choice: ATHLTHCardioChoice = isInclineTreadmill(title: source.title, slug: source.exerciseSlug) ? .incline : (isTreadmill || walkingTreadmill ? .treadmill : .ordinary)
        block.title = choice.title(walking: isWalking)
        if isTreadmill || walkingTreadmill {
            block.isIndoor = true
            block.routeID = nil
            block.treadmillInclinePercent = choice == .incline ? max(0.5, block.treadmillInclinePercent ?? 0.5) : 0
        }
        block.setCount = nil
        block.restBetweenSetsSeconds = nil
        block.repetitions = nil
        block.targetWeightKilograms = nil
        block.loadNote = nil
        // Retain exerciseID, exerciseSlug and shareable exerciseSnapshot:
        // the user's original library selection is not lost.
        return block
    }
}


/// The interval role and the chosen library activity are independent.
/// Never turn an active recovery into a strength exercise or change its targets.
enum ATHLTHIntervalCardioExercise: String, CaseIterable, Hashable {
    case run, walk, treadmillRun, treadmillWalk, inclineRun, inclineWalk

    var walking: Bool { self == .walk || self == .treadmillWalk || self == .inclineWalk }
    var treadmill: Bool { self != .walk && self != .run }
    var inclined: Bool { self == .inclineRun || self == .inclineWalk }
    var cardioChoice: ATHLTHCardioChoice { inclined ? .incline : (treadmill ? .treadmill : .ordinary) }
    var title: String { cardioChoice.title(walking: walking) }
    var slug: String {
        switch self {
        case .run: return "running"
        case .walk: return "walking"
        case .treadmillRun: return "treadmill-running"
        case .treadmillWalk: return "treadmill-walking"
        case .inclineRun: return "athlth-native-incline-treadmill-running"
        case .inclineWalk: return "incline-treadmill-walk"
        }
    }

    init(walking: Bool, treadmill: Bool, inclined: Bool = false) {
        self = treadmill ? (inclined ? (walking ? .inclineWalk : .inclineRun) : (walking ? .treadmillWalk : .treadmillRun)) : (walking ? .walk : .run)
    }

    init(block: WorkoutTemplateBlock) {
        let walking = block.cardioActivity == .walking ||
            (block.cardioActivity == nil && (block.exerciseSlug == "walking" ||
                ATHLTHRunningLibraryExerciseAdapter.isWalkingTreadmill(block.title, slug: block.exerciseSlug) ||
                (block.isActiveRecovery && block.exerciseSlug == nil && block.exerciseID == nil)))
        let treadmill = block.treadmillInclinePercent != nil ||
            ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block)
        self.init(walking: walking, treadmill: treadmill, inclined: ATHLTHRunningLibraryExerciseAdapter.supportsIncline(block) || (!ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) && (block.treadmillInclinePercent ?? 0) > 0))
    }

    /// Preserve explicit custom/route references. Legacy unbound interval
    /// cardio gets a portable library slug even while the catalog is loading.
    private static func eligible(_ block: WorkoutTemplateBlock, includeOrdinaryRuns: Bool) -> Bool {
        guard block.kind == .run, block.routeID == nil else { return false }
        if block.groupKind == .intervals || block.isActiveRecovery { return true }
        // Imported ordinary cardio steps also need a real library movement.
        // Do not reinterpret a timed instruction or a different sport.
        return includeOrdinaryRuns && block.activityTag == nil && block.wellnessKind == nil &&
            (block.cardioActivity == nil || block.cardioActivity == .running || block.cardioActivity == .walking)
    }

    static func addingMissingReference(_ block: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        addingMissingReference(block, includeOrdinaryRuns: false)
    }

    static func addingMissingReference(_ block: WorkoutTemplateBlock, includeOrdinaryRuns: Bool) -> WorkoutTemplateBlock {
        guard eligible(block, includeOrdinaryRuns: includeOrdinaryRuns),
              block.exerciseID == nil, block.exerciseSnapshot == nil,
              block.routeID == nil, block.exerciseSlug == nil || block.exerciseSlug == ""
        else { return block }
        var result = block
        let choice = Self(block: block)
        result.exerciseSlug = choice.slug
        if result.cardioActivity == nil {
            result.cardioActivity = choice.walking ? .walking : .running
        }
        return result
    }

    @MainActor
    func applying(to source: WorkoutTemplateBlock,
                  entries: [ExerciseLibraryEntry]) -> WorkoutTemplateBlock {
        var block = source
        block.cardioActivity = walking ? .walking : .running
        block.exerciseID = nil
        block.exerciseSnapshot = nil
        block.exerciseSlug = slug
        block.routeID = nil
        block.isIndoor = treadmill
        block.treadmillInclinePercent = treadmill ? (inclined ? max(0.5, source.treadmillInclinePercent ?? 0.5) : 0) : nil
        if block.isActiveRecovery {
            block.title = ATHLTHLocalization.choose(english: "Active recovery", norwegian: "Aktiv pause")
        } else {
            block.title = title
        }
        return Self.bindingMissingReferences([block], entries: entries).first ?? block
    }

    @MainActor
    static func bindingMissingReferences(_ blocks: [WorkoutTemplateBlock],
                                         entries: [ExerciseLibraryEntry],
                                         includeOrdinaryRuns: Bool = false) -> [WorkoutTemplateBlock] {
        // Four library lookups at most per edit transaction, never per frame.
        var references: [Self: ExerciseLibraryEntry] = [:]
        var attempted = Set<Self>()
        return blocks.map { original in
            var block = addingMissingReference(original, includeOrdinaryRuns: includeOrdinaryRuns)
            guard eligible(block, includeOrdinaryRuns: includeOrdinaryRuns),
                  block.exerciseID == nil, block.exerciseSnapshot == nil, block.routeID == nil else { return block }
            let choice = Self(block: block)
            guard block.exerciseSlug == choice.slug else { return block }
            if attempted.insert(choice).inserted {
                references[choice] = choice.cardioChoice.libraryEntry(walking: choice.walking, entries: entries)
            }
            if let entry = references[choice] {
                block.exerciseID = entry.id
                block.exerciseSlug = entry.sourceIdentifier ?? choice.slug
                if block.cardioActivity == nil {
                    block.cardioActivity = choice.walking ? .walking : .running
                }
            }
            return block
        }
    }
}


/// One lossless migration for published, personal, coach and legacy recipes.
/// Only actual cardio and explicitly moving recoveries become exercises.
/// Generic timed rests remain passive; routes and custom identities survive.
enum ATHLTHCardioRecipePolicy {
    private static func words(_ title: String) -> Set<String> {
        Set(title.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty })
    }

    static func walkingMentioned(_ title: String) -> Bool {
        !words(title).isDisjoint(with: ["walk", "walking", "walked", "gå", "gåing", "gange", "gang", "gåtur", "gåpause", "gangoppvarming"])
    }

    static func runningMentioned(_ title: String) -> Bool {
        !words(title).isDisjoint(with: ["jog", "jogging", "jogged", "run", "running", "jogg", "løp", "løping", "nedjogg", "nedjogging"])
    }

    static func isExplicitActiveRecovery(_ title: String) -> Bool {
        let lower = title.lowercased()
        return walkingMentioned(title) || runningMentioned(title) ||
            lower.contains("active recovery") || lower.contains("aktiv pause") ||
            lower.contains("active rest") || lower.contains("aktiv restitusjon")
    }

    /// Only a plainly named single cardio movement can upgrade a legacy
    /// timed warm-up/cool-down note. Never reinterpret mobility, drills,
    /// light lifting sets or compound coaching instructions as running.
    static func namedPhaseMovement(_ title: String) -> ATHLTHIntervalCardioExercise? {
        let tokens = words(title)
        let walking = walkingMentioned(title)
        let running = runningMentioned(title)
        guard walking != running else { return nil }
        let treadmill = !tokens.isDisjoint(with: ["treadmill", "tredemølle", "mølle"])
        let allowed: Set<String> = [
            "walk", "walking", "walked", "gå", "gåing", "gange", "gang", "gåtur",
            "gangoppvarming", "jog", "jogging", "jogged", "run", "running", "jogg",
            "løp", "løping", "nedjogg", "nedjogging", "treadmill", "tredemølle", "mølle",
            "easy", "light", "gentle", "slow", "relaxed", "rolig", "lett", "sakte",
            "warm", "up", "warmup", "cool", "down", "cooldown", "oppvarming", "avslutning",
            "nedtrapping", "on", "the", "på", "med", "with", "brisk", "rask", "progressive",
            "progressiv", "incline", "stigning", "minutes", "minute", "min", "minutter",
            "sec", "sek", "seconds", "sekunder", "z", "s"
        ]
        guard tokens.isSubset(of: allowed) else { return nil }
        return .init(walking: walking, treadmill: treadmill, inclined: treadmill && (tokens.contains("incline") || tokens.contains("stigning")))
    }

    static func normalize(_ source: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        var source = source
        if source.kind == .note,
           source.resolvedPhase == .warmup || source.resolvedPhase == .cooldown,
           source.activityTag == nil, source.wellnessKind == nil,
           source.exerciseID == nil, source.exerciseSnapshot == nil, source.exerciseSlug == nil,
           source.routeID == nil,
           let movement = namedPhaseMovement(source.title) {
            source.kind = .run
            source.cardioActivity = movement.walking ? .walking : .running
            source.exerciseSlug = movement.slug
            if movement.treadmill {
                source.isIndoor = true
                source.treadmillInclinePercent = movement.inclined ? max(0.5, source.treadmillInclinePercent ?? 0.5) : 0
            }
        }
        guard source.kind == .run || source.kind == .rest,
              source.activityTag == nil || source.activityTag == "active_recovery",
              source.wellnessKind == nil else { return source }
        var block = source
        let explicitIdentity = block.exerciseID != nil || block.exerciseSnapshot != nil ||
            (block.exerciseSlug?.isEmpty == false)
        let movingRecovery = block.kind == .rest && block.resolvedPhase == .recovery &&
            (isExplicitActiveRecovery(block.title) || (block.distanceMeters ?? 0) > 0)
        if movingRecovery {
            block.kind = .run
            block.activityTag = "active_recovery"
        }
        if block.kind == .rest {
            // A passive pause is not an exercise. Do not retain the old
            // source converter's spurious running activity on it.
            if !explicitIdentity { block.cardioActivity = nil }
            return block
        }
        if block.resolvedPhase == .recovery && block.groupKind?.isStrengthGroup != true {
            block.activityTag = "active_recovery"
        }
        if !explicitIdentity {
            if let movement = namedPhaseMovement(block.title), movement.treadmill {
                block.isIndoor = true
                block.treadmillInclinePercent = block.treadmillInclinePercent ?? 0
            }
            // An explicitly authored gait must not be overwritten by a
            // stale or translated title. Only infer missing gait, or convert
            // a legacy passive-shaped block that describes moving recovery.
            if movingRecovery || block.cardioActivity == nil {
                if walkingMentioned(block.title) {
                    block.cardioActivity = .walking
                } else if runningMentioned(block.title) {
                    block.cardioActivity = .running
                } else if block.isActiveRecovery {
                    block.cardioActivity = .walking
                }
            }
        }
        // Legacy templates may carry a generic native running slug even
        // after the author explicitly selected walking or treadmill cardio.
        // Reconcile only portable native references without a bound exercise,
        // custom snapshot or route; keep all authored targets and identity.
        if block.exerciseID == nil, block.exerciseSnapshot == nil, block.routeID == nil,
           (block.cardioActivity == .walking || block.cardioActivity == .running),
           let slug = block.exerciseSlug,
           ATHLTHIntervalCardioExercise.allCases.contains(where: { $0.slug == slug }) {
            block.exerciseSlug = ATHLTHIntervalCardioExercise(block: block).slug
        }
        return ATHLTHIntervalCardioExercise.addingMissingReference(block, includeOrdinaryRuns: true)
    }

    static func normalized(_ blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        blocks.map(normalize)
    }
}
