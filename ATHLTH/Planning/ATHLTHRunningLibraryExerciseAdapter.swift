import Foundation

/// Make the library's Running cardio exercise use the exact same run step
/// editor and execution model as 'Add running exercise'. This also upgrades
/// an older Running row when the athlete explicitly opens it for editing.
enum ATHLTHCardioChoice: CaseIterable, Identifiable, Hashable {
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
        return ["incline-treadmill-walk", "athlth-native-incline-treadmill-running"].contains(slug ?? "") ||
            (["incline", "stigning"].contains { key.contains($0) } &&
             ["treadmill", "tredemølle", "mølle"].contains { key.contains($0) })
    }
    static func supportsIncline(_ block: WorkoutTemplateBlock) -> Bool {
        isTreadmill(block)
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
            updated.treadmillInclinePercent = source.treadmillInclinePercent ?? 0
            return updated
        }
        guard source.kind == .exercise, source.groupID == nil else { return source }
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
            block.treadmillInclinePercent = block.treadmillInclinePercent ?? 0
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
    case run, walk, treadmillRun, treadmillWalk

    var walking: Bool { self == .walk || self == .treadmillWalk }
    var treadmill: Bool { self == .treadmillRun || self == .treadmillWalk }
    var cardioChoice: ATHLTHCardioChoice { treadmill ? .treadmill : .ordinary }
    var title: String { cardioChoice.title(walking: walking) }
    var slug: String {
        switch self {
        case .run: return "running"
        case .walk: return "walking"
        case .treadmillRun: return "treadmill-running"
        case .treadmillWalk: return "treadmill-walking"
        }
    }

    init(walking: Bool, treadmill: Bool) {
        self = treadmill ? (walking ? .treadmillWalk : .treadmillRun) : (walking ? .walk : .run)
    }

    init(block: WorkoutTemplateBlock) {
        let walking = block.cardioActivity == .walking ||
            (block.cardioActivity == nil && (block.exerciseSlug == "walking" ||
                ATHLTHRunningLibraryExerciseAdapter.isWalkingTreadmill(block.title, slug: block.exerciseSlug) ||
                (block.isActiveRecovery && block.exerciseSlug == nil && block.exerciseID == nil)))
        let treadmill = block.treadmillInclinePercent != nil ||
            ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block)
        self = treadmill ? (walking ? .treadmillWalk : .treadmillRun) : (walking ? .walk : .run)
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

    static func addingMissingReference(_ block: WorkoutTemplateBlock, includeOrdinaryRuns: Bool = false) -> WorkoutTemplateBlock {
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
        block.treadmillInclinePercent = treadmill ? (source.treadmillInclinePercent ?? 0) : nil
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
