import Foundation

/// A personal copy is a genuinely customized workout, not another name
/// for the same executable recipe. Original/library IDs are never changed.
enum ATHLTHRunningWorkoutCopyPolicy {
    static func normalizedName(_ name: String) -> String {
        ATHLTHWorkoutSearch.normalized(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func hasChanges(
        _ candidate: RunningWorkoutTemplate,
        comparedTo source: RunningWorkoutTemplate
    ) -> Bool {
        let baseline = source.isBuiltIn
            ? ATHLTHRunningLibraryDefaults.unpersonalized(source) : source
        if candidate.type != baseline.type || candidate.routeID != baseline.routeID ||
            candidate.blocks.count != baseline.blocks.count {
            return true
        }
        // Blocks carry identity UUIDs, which must not count as an edit.
        for (left, right) in zip(candidate.blocks, baseline.blocks) {
            let sameIdentity = RunningWorkoutBlock(
                id: right.id, kind: left.kind, title: left.title,
                repetitions: left.repetitions, work: left.work,
                recovery: left.recovery, notes: left.notes,
                repetitionOverrides: left.repetitionOverrides,
                spotifyPlaylist: left.spotifyPlaylist,
                intervalMotivation: left.intervalMotivation,
                recoveryStyle: left.recoveryStyle,
                spokenReport: left.spokenReport
            )
            if sameIdentity != right { return true }
        }
        return (candidate.autoAdvanceTimedSteps ?? true) != (baseline.autoAdvanceTimedSteps ?? true) ||
            (candidate.autoStartMainAfterWarmup ?? false) != (baseline.autoStartMainAfterWarmup ?? false) ||
            candidate.intervalCoachCueEverySeconds != baseline.intervalCoachCueEverySeconds ||
            candidate.intervalCoachCountdownSeconds != baseline.intervalCoachCountdownSeconds ||
            candidate.intervalGhostPaceSecondsPerKilometer != baseline.intervalGhostPaceSecondsPerKilometer ||
            (candidate.intervalGhostFollowRecovery ?? false) != (baseline.intervalGhostFollowRecovery ?? false) ||
            (candidate.intervalGhostPaceSecondsPerKilometer != nil &&
             candidate.intervalGhostRecoverySlowdownPercent != baseline.intervalGhostRecoverySlowdownPercent) ||
            (candidate.coachBrief ?? "").trimmingCharacters(in: .whitespacesAndNewlines) !=
                (baseline.coachBrief ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func saveError(
        _ candidate: RunningWorkoutTemplate,
        comparedTo source: RunningWorkoutTemplate
    ) -> String? {
        guard !normalizedName(candidate.title).isEmpty else {
            return ATHLTHLocalization.choose(
                english: "Give this workout a name.",
                norwegian: "Gi treningsøkten et navn."
            )
        }
        guard normalizedName(candidate.title) != normalizedName(source.title) else {
            return ATHLTHLocalization.choose(
                english: "Give your copy a different name from the original.",
                norwegian: "Gi kopien et annet navn enn originaløkten."
            )
        }
        guard hasChanges(candidate, comparedTo: source) else {
            return ATHLTHLocalization.choose(
                english: "Change the workout itself before saving a copy. Renaming alone is not enough.",
                norwegian: "Endre selve økten før du lagrer en kopi. Det holder ikke å bare endre navnet."
            )
        }
        return nil
    }
}

/// Keeps the built-in running prescription, including author-provided
/// heart-rate zones, while clearing only athlete-specific pace, ghost, and
/// treadmill choices. A preset Z5 interval must remain Z5 when copied.
enum ATHLTHRunningLibraryDefaults {
    static func unpersonalized(_ source: RunningWorkoutTemplate) -> RunningWorkoutTemplate {
        var result = source
        result.intervalGhostPaceSecondsPerKilometer = nil
        result.blocks = source.blocks.map { sourceBlock in
            var block = sourceBlock
            block.work = blankTarget(block.work)
            if let recovery = block.recovery {
                block.recovery = blankTarget(recovery)
            }
            block.repetitionOverrides = block.repetitionOverrides?.map { original in
                var item = original
                if let work = item.work {
                    item.work = blankTarget(work)
                }
                if let recovery = item.recovery {
                    item.recovery = blankTarget(recovery)
                }
                item.ghostPaceSecondsPerKilometer = nil
                return item
            }
            return block
        }
        return result
    }

    private static func blankTarget(_ source: RunningStepTarget) -> RunningStepTarget {
        var target = source
        target.intensity.paceMinSecondsPerKilometer = nil
        target.intensity.paceMaxSecondsPerKilometer = nil
        // An authored zone is part of the training protocol, not a
        // measurement or an athlete-specific BPM value.
        if target.intensity.kind == .pace ||
           (target.intensity.kind == .heartRateZone &&
            target.intensity.heartRateZone == nil) {
            target.intensity.kind = .none
        }
        target.treadmillInclinePercent = nil
        return target
    }
}

@MainActor
final class RunningWorkoutLibraryStore: ObservableObject {
    @Published private(set) var customTemplates: [RunningWorkoutTemplate] = []

    @Published private(set) var hasUnassignedLegacyWorkouts = false
    private var accountID: UUID?

    init() {}

    func switchAccount(_ userID: UUID?) {
        guard accountID != userID else { return }
        accountID = userID
        customTemplates = []
        hasUnassignedLegacyWorkouts = false
        guard let userID else { return }
        if let stored = AccountLocalStorage.read([RunningWorkoutTemplate].self, name: "runningLibrary", userID: userID) {
            customTemplates = stored
            if UserDefaults.standard.string(forKey: "legacy.runningOwner") == nil,
               UserDefaults.standard.string(forKey: "legacy.trainingOwner") == nil {
                hasUnassignedLegacyWorkouts = !Self.loadCustomTemplates().isEmpty
            }
        } else {
            let legacyOwner = UserDefaults.standard.string(forKey: "legacy.runningOwner")
                ?? UserDefaults.standard.string(forKey: "legacy.trainingOwner")
            if legacyOwner == userID.uuidString {
                customTemplates = Self.loadCustomTemplates()
                UserDefaults.standard.set(userID.uuidString, forKey: "legacy.runningOwner")
                persist()
            } else if legacyOwner == nil {
                hasUnassignedLegacyWorkouts = !Self.loadCustomTemplates().isEmpty
            }
        }
    }

    func restoreUnassignedDeviceWorkouts() {
        guard let accountID, hasUnassignedLegacyWorkouts else { return }
        let existing = Set(customTemplates.map(\.id))
        customTemplates += Self.loadCustomTemplates().filter { !existing.contains($0.id) }
        UserDefaults.standard.set(accountID.uuidString, forKey: "legacy.runningOwner")
        hasUnassignedLegacyWorkouts = false
        persist()
    }

    var allTemplates: [RunningWorkoutTemplate] {
        Self.builtInTemplates + customTemplates.sorted {
            $0.updatedAt > $1.updatedAt
        }
    }

    /// Finds a user's saved copy without changing the immutable source workout.
    /// Older copies are recognized by their original title.
    func savedCopy(for source: RunningWorkoutTemplate) -> RunningWorkoutTemplate? {
        guard source.isBuiltIn else { return nil }
        let originals = Self.builtInNames[source.id] ?? [ATHLTHWorkoutSearch.normalized(source.title)]
        return customTemplates.sorted { $0.updatedAt > $1.updatedAt }.first { candidate in
            if candidate.sharedSourceWorkoutID == source.id { return true }
            guard candidate.sharedSourceWorkoutID == nil else { return false }
            let name = ATHLTHWorkoutSearch.normalized(candidate.title)
            return originals.contains { name == $0 || name == $0 + " copy" }
        }
    }

    /// Curated, recognizable sessions. Reuse the actual library templates
    /// instead of duplicating workouts in a separate discovery catalog.
    static let featuredIntervalNumbers: [Int] = [51, 52, 53, 26, 5, 54]

    /// Returns false when the athlete attempts to save an unchanged copy or
    /// reuse the source title. Callers may display the validation explanation.
    @discardableResult
    func save(_ template: RunningWorkoutTemplate) -> Bool {
        guard accountID != nil else { return false }
        var copy = template
        let isNewCopy = !customTemplates.contains(where: { $0.id == copy.id })
        // Even manually constructed variants cannot impersonate the immutable
        // title of a built-in workout.
        if isNewCopy && Self.isBuiltInName(copy.title) {
            return false
        }
        if let sourceID = copy.sharedSourceWorkoutID,
           let source = Self.builtInTemplates.first(where: { $0.id == sourceID }) ??
                customTemplates.first(where: { $0.id == sourceID }),
           ATHLTHRunningWorkoutCopyPolicy.saveError(copy, comparedTo: source) != nil {
            return false
        }
        // Never mutate the immutable catalog source (even if a caller passed
        // its ID through the editor).
        guard !copy.isBuiltIn else { return false }
        copy.updatedAt = Date()
        if let index = customTemplates.firstIndex(where: { $0.id == copy.id }) {
            customTemplates[index] = copy
        } else {
            customTemplates.append(copy)
        }
        persist()
        return true
    }

    var libraryOwnerID: UUID? { accountID }

    /// Workouts that came from the account, changed or made on another phone.
    func storeAccountCopies(_ templates: [RunningWorkoutTemplate]) {
        guard accountID != nil, !templates.isEmpty else { return }
        let ids = Set(templates.map(\.id))
        customTemplates = customTemplates.filter { !ids.contains($0.id) } + templates
        persist()
    }

    func delete(_ id: UUID) {
        customTemplates.removeAll { $0.id == id }
        if let accountID { ATHLTHAccountLibraryDeletions.record(.runningWorkout, id, userID: accountID) }
        persist()
    }

    func saveShared(
        _ source: RunningWorkoutTemplate,
        sourceOwnerID: UUID?,
        sourceWorkoutID: UUID?
    ) -> RunningWorkoutTemplate {
        var copy = RunningWorkoutTemplate(
            id: UUID(),
            title: source.title,
            type: source.type,
            summary: source.summary,
            blocks: source.blocks,
            routeID: source.routeID,
            isBuiltIn: false,
            createdAt: Date(),
            updatedAt: Date()
        )
        copy.autoAdvanceTimedSteps = source.autoAdvanceTimedSteps
        copy.intervalGhostPaceSecondsPerKilometer =
            source.intervalGhostPaceSecondsPerKilometer
        copy.coachBrief = source.coachBrief
        copy.intervalGhostFollowRecovery = source.intervalGhostFollowRecovery
        copy.intervalGhostRecoverySlowdownPercent =
            source.intervalGhostRecoverySlowdownPercent
        copy.sharedSourceOwnerID =
            source.sharedSourceOwnerID ?? sourceOwnerID
        copy.sharedSourceWorkoutID =
            source.sharedSourceWorkoutID ?? sourceWorkoutID ?? source.id

        // A shared workout is not a valid *saved* copy until it is edited
        // and renamed. Do not append a byte-identical shared source.
        // The returned draft can be opened in the editor for customization.
        copy.title = String((source.title + " – Min variant")
            .prefix(ATHLTHLibraryName.maximumWorkoutCharacters))
        return copy
    }

    /// Produces an editable, *unsaved* draft. No copy is added to Mine until
    /// the athlete changes the recipe, gives it a distinct name and saves.
    func duplicate(_ source: RunningWorkoutTemplate) -> RunningWorkoutTemplate {
        let draftSource = source.isBuiltIn
            ? ATHLTHRunningLibraryDefaults.unpersonalized(source) : source
        // The immutable source ID stays untouched.
        var editable = RunningWorkoutTemplate(
            id: UUID(),
            title: String((source.title + " – Min variant")
                .prefix(ATHLTHLibraryName.maximumWorkoutCharacters)),
            type: draftSource.type,
            summary: draftSource.summary,
            blocks: draftSource.blocks,
            routeID: draftSource.routeID,
            isBuiltIn: false,
            createdAt: Date(),
            updatedAt: Date()
        )
        editable.autoAdvanceTimedSteps = draftSource.autoAdvanceTimedSteps
        editable.autoStartMainAfterWarmup = draftSource.autoStartMainAfterWarmup
        editable.intervalCoachCueEverySeconds = draftSource.intervalCoachCueEverySeconds
        editable.intervalCoachCountdownSeconds = draftSource.intervalCoachCountdownSeconds
        editable.intervalGhostPaceSecondsPerKilometer =
            draftSource.intervalGhostPaceSecondsPerKilometer
        editable.intervalGhostFollowRecovery =
            draftSource.intervalGhostFollowRecovery
        editable.intervalGhostRecoverySlowdownPercent =
            draftSource.intervalGhostRecoverySlowdownPercent
        editable.coachBrief = draftSource.coachBrief
        editable.sharedSourceOwnerID = source.sharedSourceOwnerID
        editable.sharedSourceWorkoutID = source.sharedSourceWorkoutID ?? source.id
        return editable
    }

    private func persist() {
        guard let accountID else { return }
        AccountLocalStorage.write(customTemplates, name: "runningLibrary", userID: accountID)
        ATHLTHTrainingDataChangeSignal.post(userID: accountID)
    }

    private static func loadCustomTemplates() -> [RunningWorkoutTemplate] {
        guard let url = storageURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(
                  [RunningWorkoutTemplate].self,
                  from: data
              )
        else {
            return []
        }

        return decoded
    }

    private static var storageURL: URL? {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("ATHLTH", isDirectory: true)
            .appendingPathComponent("running-workout-templates.json")
    }

    private static func rpe(_ value: Double) -> RunningIntensityTarget {
        RunningIntensityTarget(
            kind: .rpe,
            paceMinSecondsPerKilometer: nil,
            paceMaxSecondsPerKilometer: nil,
            heartRateZone: nil,
            rpe: value
        )
    }

    private static func template(
        _ number: Int,
        title: String,
        type: RunningWorkoutType,
        summary: String,
        blocks: [RunningWorkoutBlock]
    ) -> RunningWorkoutTemplate {
        RunningWorkoutTemplate(
            id: UUID(
                uuidString: String(
                    format: "A1000000-0000-0000-0000-%012d",
                    number
                )
            )!,
            title: title,
            type: type,
            summary: summary,
            blocks: blocks,
            routeID: nil,
            isBuiltIn: true,
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    private static func timeBlock(
        _ kind: RunningBlockKind,
        _ title: String,
        minutes: Double,
        intensity: RunningIntensityTarget,
        repetitions: Int = 1,
        recoverySeconds: TimeInterval? = nil,
        recoveryStyle: ATHLTHRunningRecoveryStyle? = nil
    ) -> RunningWorkoutBlock {
        RunningWorkoutBlock(
            kind: kind,
            title: title,
            repetitions: repetitions,
            work: .time(minutes * 60, intensity: intensity),
            recovery: recoverySeconds.map {
                .time($0, intensity: .easy)
            },
            recoveryStyle: recoveryStyle ?? (recoverySeconds == nil ? nil : .activeJog)
        )
    }

    private static func distanceBlock(
        _ kind: RunningBlockKind,
        _ title: String,
        meters: Double,
        intensity: RunningIntensityTarget,
        repetitions: Int = 1,
        recoverySeconds: TimeInterval? = nil,
        recoveryMeters: Double? = nil
    ) -> RunningWorkoutBlock {
        let recovery: RunningStepTarget?
        if let recoveryMeters {
            recovery = .distance(recoveryMeters, intensity: .easy)
        } else if let recoverySeconds {
            recovery = .time(recoverySeconds, intensity: .easy)
        } else {
            recovery = nil
        }

        return RunningWorkoutBlock(
            kind: kind,
            title: title,
            repetitions: repetitions,
            work: .distance(meters, intensity: intensity),
            recovery: recovery,
            recoveryStyle: recovery == nil ? nil : .activeJog
        )
    }

    static let builtInTemplates: [RunningWorkoutTemplate] = makeBuiltInTemplates()

    static func library(norwegian: Bool) -> [RunningWorkoutTemplate] {
        ATHLTHLocalization.inLanguage(norwegian: norwegian) { makeBuiltInTemplates() }
    }

    /// Normalized names in both languages. A copy saved in Norwegian must be
    /// recognized after the app has changed to English.
    static let builtInNames: [UUID: Set<String>] = {
        var names: [UUID: Set<String>] = [:]
        for template in library(norwegian: true) + library(norwegian: false) {
            names[template.id, default: []].insert(ATHLTHWorkoutSearch.normalized(template.title))
        }
        return names
    }()

    static func isBuiltInName(_ title: String) -> Bool {
        let name = ATHLTHWorkoutSearch.normalized(title)
        return builtInNames.values.contains { $0.contains(name) }
    }

    private static func makeBuiltInTemplates() -> [RunningWorkoutTemplate] {
        [
        // Ready-to-run intervals. The last effort transitions directly to
        // cooldown: the recovery is only inserted between repetitions.
        template(
            51,
            title: ATHLTHLocalization.choose(english: "4 × 4 intervals", norwegian: "4 × 4 intervaller"),
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "10 min warm-up · 4 × 4 min efforts · 2 min active recovery · 10 min cool-down.", norwegian: "10 min oppvarming · 4 × 4 min drag · 2 min aktiv pause · 10 min nedjogging."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 10, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Interval", norwegian: "Intervall"), minutes: 4, intensity: rpe(8),
                          repetitions: 4, recoverySeconds: 120, recoveryStyle: .activeJog),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            52,
            title: ATHLTHLocalization.choose(english: "30/30 – 20 reps", norwegian: "30/30 – 20 drag"),
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "12 min warm-up · 20 × 30 sec fast / 30 sec easy (between reps only) · 10 min cool-down.", norwegian: "12 min oppvarming · 20 × 30 sek raskt / 30 sek rolig (kun mellom dragene) · 10 min nedjogging."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "30 sec fast", norwegian: "30 sek raskt"), minutes: 0.5, intensity: rpe(8),
                          repetitions: 20, recoverySeconds: 30, recoveryStyle: .activeJog),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            53,
            title: ATHLTHLocalization.choose(english: "45/15 – 15 reps", norwegian: "45/15 – 15 drag"),
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "12 min warm-up · 15 × 45 sec fast / 15 sec easy (between reps only) · 10 min cool-down.", norwegian: "12 min oppvarming · 15 × 45 sek raskt / 15 sek rolig (kun mellom dragene) · 10 min nedjogging."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "45 sec fast", norwegian: "45 sek raskt"), minutes: 0.75, intensity: rpe(8),
                          repetitions: 15, recoverySeconds: 15, recoveryStyle: .activeJog),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            54,
            title: ATHLTHLocalization.choose(english: "5 × 3 minutes", norwegian: "5 × 3 minutter"),
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "12 min warm-up · 5 × 3 min controlled hard / 90 sec active recovery · 10 min cool-down.", norwegian: "12 min oppvarming · 5 × 3 min kontrollert hardt / 90 sek aktiv pause · 10 min nedjogging."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "3 min interval", norwegian: "3 min intervall"), minutes: 3, intensity: rpe(8),
                          repetitions: 5, recoverySeconds: 90, recoveryStyle: .activeJog),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            1,
            title: ATHLTHLocalization.choose(english: "Easy 30", norwegian: "Rolig løping · 30 min"),
            type: .easy,
            summary: ATHLTHLocalization.choose(english: "30 minutes at a relaxed conversational effort.", norwegian: "30 minutter i rolig snakketempo."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Easy running", norwegian: "Rolig løping"), minutes: 30, intensity: .easy)
            ]
        ),
        template(
            2,
            title: ATHLTHLocalization.choose(english: "Recovery 25", norwegian: "Restitusjonsløp · 25 min"),
            type: .recovery,
            summary: ATHLTHLocalization.choose(english: "Short recovery run with low effort throughout.", norwegian: "Kort restitusjonsløp med lav intensitet hele veien."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Recovery running", norwegian: "Restitusjonsløping"), minutes: 25, intensity: rpe(3))
            ]
        ),
        template(
            3,
            title: ATHLTHLocalization.choose(english: "Long Run 15K", norwegian: "Langtur · 15 km"),
            type: .longRun,
            summary: ATHLTHLocalization.choose(english: "A steady 15 km long run at an easy, controlled effort.", norwegian: "15 km langtur i jevnt, rolig og kontrollert tempo."),
            blocks: [
                distanceBlock(.steady, ATHLTHLocalization.choose(english: "Long run", norwegian: "Langtur"), meters: 15_000, intensity: .easy)
            ]
        ),
        template(
            4,
            title: ATHLTHLocalization.choose(english: "Tempo 3 × 10", norwegian: "Tempo · 3 × 10 min"),
            type: .tempo,
            summary: ATHLTHLocalization.choose(english: "Three controlled ten-minute tempo blocks with short easy recoveries.", norwegian: "Tre kontrollerte tempodrag på ti minutter med korte, rolige pauser."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 10, intensity: .easy),
                timeBlock(.work, "Tempo", minutes: 10, intensity: rpe(7), repetitions: 3, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            5,
            title: "6 × 400 m",
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "12 min warm-up · 6 × 400 m fast / 90 sec active recovery · 10 min cool-down.", norwegian: "12 min oppvarming · 6 × 400 m raskt / 90 sek aktiv pause · 10 min nedjogging."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "400 m interval", norwegian: "400 m intervall"), meters: 400, intensity: rpe(8), repetitions: 6, recoverySeconds: 90),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            6,
            title: "4 × 1 km",
            type: .threshold,
            summary: ATHLTHLocalization.choose(english: "Four kilometre repeats around threshold effort.", norwegian: "Fire drag på én kilometer rundt terskelintensitet."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "1 km repeats", norwegian: "1 km-drag"), meters: 1_000, intensity: rpe(8), repetitions: 4, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            7,
            title: ATHLTHLocalization.choose(english: "8 × 60 sec Hills", norwegian: "8 × 60 sek bakkedrag"),
            type: .hills,
            summary: ATHLTHLocalization.choose(english: "Eight strong uphill efforts with easy recovery between reps.", norwegian: "Åtte harde bakkedrag med rolig pause mellom dragene."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Uphill reps", norwegian: "Bakkedrag"), minutes: 1, intensity: rpe(9), repetitions: 8, recoverySeconds: 90),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            8,
            title: ATHLTHLocalization.choose(english: "Fartlek 10 × 1", norwegian: "Fartslek · 10 × 1 min"),
            type: .fartlek,
            summary: ATHLTHLocalization.choose(english: "Ten one-minute surges with one minute easy between.", norwegian: "Ti fartsøkninger på ett minutt med ett rolig minutt mellom."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 10, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Fast / easy", norwegian: "Raskt / rolig"), minutes: 1, intensity: rpe(8), repetitions: 10, recoverySeconds: 60),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            9,
            title: ATHLTHLocalization.choose(english: "Easy 20", norwegian: "Rolig løping · 20 min"),
            type: .easy,
            summary: ATHLTHLocalization.choose(english: "A short, relaxed run for low-stress aerobic volume.", norwegian: "Kort, rolig løpetur med lav belastning for aerob utholdenhet."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Easy running", norwegian: "Rolig løping"), minutes: 20, intensity: .easy)
            ]
        ),
        template(
            10,
            title: ATHLTHLocalization.choose(english: "Easy 40", norwegian: "Rolig løping · 40 min"),
            type: .easy,
            summary: ATHLTHLocalization.choose(english: "Forty minutes of comfortable, conversational running.", norwegian: "40 minutter med behagelig løping i snakketempo."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Easy running", norwegian: "Rolig løping"), minutes: 40, intensity: .easy)
            ]
        ),
        template(
            11,
            title: ATHLTHLocalization.choose(english: "Easy 50", norwegian: "Rolig løping · 50 min"),
            type: .easy,
            summary: ATHLTHLocalization.choose(english: "Fifty minutes at an easy effort with no pace pressure.", norwegian: "50 minutter med rolig innsats uten krav til tempo."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Easy running", norwegian: "Rolig løping"), minutes: 50, intensity: .easy)
            ]
        ),
        template(
            12,
            title: ATHLTHLocalization.choose(english: "Easy 60", norwegian: "Rolig løping · 60 min"),
            type: .easy,
            summary: ATHLTHLocalization.choose(english: "One hour of easy aerobic running at a controlled effort.", norwegian: "En time med rolig aerob løping i kontrollert tempo."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Easy running", norwegian: "Rolig løping"), minutes: 60, intensity: .easy)
            ]
        ),
        template(
            13,
            title: ATHLTHLocalization.choose(english: "Recovery 20", norwegian: "Restitusjonsløp · 20 min"),
            type: .recovery,
            summary: ATHLTHLocalization.choose(english: "Twenty minutes of very light running to keep the legs moving.", norwegian: "20 minutter med svært lett løping for å holde beina i bevegelse."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Recovery running", norwegian: "Restitusjonsløping"), minutes: 20, intensity: rpe(2.5))
            ]
        ),
        template(
            14,
            title: ATHLTHLocalization.choose(english: "Recovery 30", norwegian: "Restitusjonsløp · 30 min"),
            type: .recovery,
            summary: ATHLTHLocalization.choose(english: "Thirty minutes of gentle running at an intentionally low effort.", norwegian: "30 minutter med lett løping og bevisst lav intensitet."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Recovery running", norwegian: "Restitusjonsløping"), minutes: 30, intensity: rpe(3))
            ]
        ),
        template(
            15,
            title: ATHLTHLocalization.choose(english: "Shakeout 15", norwegian: "Lett jogg · 15 min"),
            type: .recovery,
            summary: ATHLTHLocalization.choose(english: "A very short shakeout for the day before a hard session or race.", norwegian: "Svært kort og rolig jogg dagen før en hard økt eller konkurranse."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Shakeout", norwegian: "Lett jogg"), minutes: 15, intensity: rpe(2.5))
            ]
        ),
        template(
            16,
            title: ATHLTHLocalization.choose(english: "Long Run 8K", norwegian: "Langtur · 8 km"),
            type: .longRun,
            summary: ATHLTHLocalization.choose(english: "An approachable eight-kilometre long run at easy effort.", norwegian: "En overkommelig langtur på åtte kilometer i rolig tempo."),
            blocks: [
                distanceBlock(.steady, ATHLTHLocalization.choose(english: "Long run", norwegian: "Langtur"), meters: 8_000, intensity: .easy)
            ]
        ),
        template(
            17,
            title: ATHLTHLocalization.choose(english: "Long Run 10K", norwegian: "Langtur · 10 km"),
            type: .longRun,
            summary: ATHLTHLocalization.choose(english: "Ten kilometres of steady easy running.", norwegian: "Ti kilometer i jevnt og rolig tempo."),
            blocks: [
                distanceBlock(.steady, ATHLTHLocalization.choose(english: "Long run", norwegian: "Langtur"), meters: 10_000, intensity: .easy)
            ]
        ),
        template(
            18,
            title: ATHLTHLocalization.choose(english: "Long Run 12K", norwegian: "Langtur · 12 km"),
            type: .longRun,
            summary: ATHLTHLocalization.choose(english: "Twelve kilometres at a sustainable conversational effort.", norwegian: "Tolv kilometer i et behagelig snakketempo."),
            blocks: [
                distanceBlock(.steady, ATHLTHLocalization.choose(english: "Long run", norwegian: "Langtur"), meters: 12_000, intensity: .easy)
            ]
        ),
        template(
            19,
            title: ATHLTHLocalization.choose(english: "Long Run 18K", norwegian: "Langtur · 18 km"),
            type: .longRun,
            summary: ATHLTHLocalization.choose(english: "Eighteen kilometres of controlled aerobic running.", norwegian: "18 kilometer med kontrollert aerob innsats."),
            blocks: [
                distanceBlock(.steady, ATHLTHLocalization.choose(english: "Long run", norwegian: "Langtur"), meters: 18_000, intensity: .easy)
            ]
        ),
        template(
            20,
            title: ATHLTHLocalization.choose(english: "Long Run 90", norwegian: "Langtur · 90 min"),
            type: .longRun,
            summary: ATHLTHLocalization.choose(english: "Ninety minutes at an easy effort for aerobic endurance.", norwegian: "90 minutter med rolig innsats for aerob utholdenhet."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Long run", norwegian: "Langtur"), minutes: 90, intensity: .easy)
            ]
        ),
        template(
            21,
            title: ATHLTHLocalization.choose(english: "Tempo 20 Continuous", norwegian: "Sammenhengende tempo · 20 min"),
            type: .tempo,
            summary: ATHLTHLocalization.choose(english: "A continuous twenty-minute tempo segment between easy running.", norwegian: "Et sammenhengende tempodrag på 20 minutter mellom rolige løpsdeler."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, "Tempo", minutes: 20, intensity: rpe(7)),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            22,
            title: ATHLTHLocalization.choose(english: "Tempo 2 × 15", norwegian: "Tempo · 2 × 15 min"),
            type: .tempo,
            summary: ATHLTHLocalization.choose(english: "Two longer tempo blocks with three minutes easy between.", norwegian: "To lengre tempodrag med tre rolige minutter mellom."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, "Tempo", minutes: 15, intensity: rpe(7), repetitions: 2, recoverySeconds: 180),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            23,
            title: ATHLTHLocalization.choose(english: "Tempo 4 × 8", norwegian: "Tempo · 4 × 8 min"),
            type: .tempo,
            summary: ATHLTHLocalization.choose(english: "Four controlled eight-minute tempo blocks with short recoveries.", norwegian: "Fire kontrollerte tempodrag på åtte minutter med korte pauser."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, "Tempo", minutes: 8, intensity: rpe(7), repetitions: 4, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            24,
            title: ATHLTHLocalization.choose(english: "Tempo 5 × 6", norwegian: "Tempo · 5 × 6 min"),
            type: .tempo,
            summary: ATHLTHLocalization.choose(english: "Five six-minute tempo repetitions with ninety seconds easy.", norwegian: "Fem tempodrag på seks minutter med 90 sekunder rolig pause."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, "Tempo", minutes: 6, intensity: rpe(7), repetitions: 5, recoverySeconds: 90),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            25,
            title: ATHLTHLocalization.choose(english: "Threshold 3 × 1 km", norwegian: "Terskel · 3 × 1 km"),
            type: .threshold,
            summary: ATHLTHLocalization.choose(english: "Three kilometre repeats at controlled threshold effort.", norwegian: "Tre drag på én kilometer med kontrollert terskelintensitet."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "Threshold reps", norwegian: "Terskeldrag"), meters: 1_000, intensity: rpe(8), repetitions: 3, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            26,
            title: ATHLTHLocalization.choose(english: "5 × 1 km threshold", norwegian: "5 × 1 km terskel"),
            type: .threshold,
            summary: ATHLTHLocalization.choose(english: "15 min warm-up · 5 × 1 km controlled hard / 2 min easy jog · 10 min cool-down.", norwegian: "15 min oppvarming · 5 × 1 km kontrollert hardt / 2 min rolig jogg · 10 min nedjogging."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "1 km threshold rep", norwegian: "1 km terskeldrag"), meters: 1_000, intensity: rpe(7.5), repetitions: 5, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            27,
            title: ATHLTHLocalization.choose(english: "Threshold 3 × 2 km", norwegian: "Terskel · 3 × 2 km"),
            type: .threshold,
            summary: ATHLTHLocalization.choose(english: "Three longer threshold repeats with easy recovery between.", norwegian: "Tre lengre terskeldrag med rolig pause mellom."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "Threshold reps", norwegian: "Terskeldrag"), meters: 2_000, intensity: rpe(8), repetitions: 3, recoverySeconds: 180),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            28,
            title: ATHLTHLocalization.choose(english: "Threshold 4 × 6 min", norwegian: "Terskel · 4 × 6 min"),
            type: .threshold,
            summary: ATHLTHLocalization.choose(english: "Four six-minute threshold efforts with two minutes easy.", norwegian: "Fire terskeldrag på seks minutter med to rolige minutter mellom."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Threshold", norwegian: "Terskel"), minutes: 6, intensity: rpe(8), repetitions: 4, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            29,
            title: ATHLTHLocalization.choose(english: "Threshold 5 × 5 min", norwegian: "Terskel · 5 × 5 min"),
            type: .threshold,
            summary: ATHLTHLocalization.choose(english: "Five five-minute threshold efforts with ninety seconds easy.", norwegian: "Fem terskeldrag på fem minutter med 90 sekunder rolig pause."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Threshold", norwegian: "Terskel"), minutes: 5, intensity: rpe(8), repetitions: 5, recoverySeconds: 90),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            30,
            title: "8 × 200 m",
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "Eight quick 200 m repetitions with short jogging recovery.", norwegian: "Åtte raske drag på 200 meter med kort joggepause."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "200 m repeats", norwegian: "200 m-drag"), meters: 200, intensity: rpe(8.5), repetitions: 8, recoveryMeters: 200),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            31,
            title: "10 × 400 m",
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "Ten 400 m repetitions with controlled recovery.", norwegian: "Ti drag på 400 meter med kontrollert pause."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "400 m repeats", norwegian: "400 m-drag"), meters: 400, intensity: rpe(8.5), repetitions: 10, recoverySeconds: 90),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            32,
            title: "5 × 800 m",
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "Five 800 m intervals at a strong controlled effort.", norwegian: "Fem intervaller på 800 meter med hard, kontrollert innsats."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "800 m repeats", norwegian: "800 m-drag"), meters: 800, intensity: rpe(8.5), repetitions: 5, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            33,
            title: "6 × 800 m",
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "Six 800 m repetitions with two minutes easy recovery.", norwegian: "Seks drag på 800 meter med to minutter rolig pause."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "800 m repeats", norwegian: "800 m-drag"), meters: 800, intensity: rpe(8.5), repetitions: 6, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            34,
            title: "12 × 1 min",
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "Twelve one-minute hard efforts with 60 seconds of active recovery between.", norwegian: "Tolv harde ettminuttsdrag med 60 sekunder aktiv pause mellom."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Fast reps", norwegian: "Raske drag"), minutes: 1, intensity: rpe(9), repetitions: 12, recoverySeconds: 60, recoveryStyle: .activeJog),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            35,
            title: "8 × 2 min",
            type: .intervals,
            summary: ATHLTHLocalization.choose(english: "Eight two-minute hard repetitions with equal easy recovery.", norwegian: "Åtte harde tominuttsdrag med like lange, rolige pauser."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 12, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Fast reps", norwegian: "Raske drag"), minutes: 2, intensity: rpe(8.5), repetitions: 8, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            36,
            title: ATHLTHLocalization.choose(english: "Fartlek 6 × 2", norwegian: "Fartslek · 6 × 2 min"),
            type: .fartlek,
            summary: ATHLTHLocalization.choose(english: "Six two-minute surges with ninety seconds relaxed running.", norwegian: "Seks fartsøkninger på to minutter med 90 sekunder rolig løping."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 10, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Surges", norwegian: "Fartsøkninger"), minutes: 2, intensity: rpe(8), repetitions: 6, recoverySeconds: 90),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            37,
            title: ATHLTHLocalization.choose(english: "Fartlek Ladder", norwegian: "Pyramidefartslek"),
            type: .fartlek,
            summary: ATHLTHLocalization.choose(english: "A 1-2-3-4-3-2-1 minute ladder with easy running between efforts.", norwegian: "Drag på 1–2–3–4–3–2–1 min med rolig løping mellom."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 10, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "1 min fast", norwegian: "1 min raskt"), minutes: 1, intensity: rpe(8), recoverySeconds: 60),
                timeBlock(.work, ATHLTHLocalization.choose(english: "2 min fast", norwegian: "2 min raskt"), minutes: 2, intensity: rpe(8), recoverySeconds: 60),
                timeBlock(.work, ATHLTHLocalization.choose(english: "3 min fast", norwegian: "3 min raskt"), minutes: 3, intensity: rpe(8), recoverySeconds: 90),
                timeBlock(.work, ATHLTHLocalization.choose(english: "4 min fast", norwegian: "4 min raskt"), minutes: 4, intensity: rpe(8), recoverySeconds: 120),
                timeBlock(.work, ATHLTHLocalization.choose(english: "3 min fast", norwegian: "3 min raskt"), minutes: 3, intensity: rpe(8), recoverySeconds: 90),
                timeBlock(.work, ATHLTHLocalization.choose(english: "2 min fast", norwegian: "2 min raskt"), minutes: 2, intensity: rpe(8), recoverySeconds: 60),
                timeBlock(.work, ATHLTHLocalization.choose(english: "1 min fast", norwegian: "1 min raskt"), minutes: 1, intensity: rpe(8)),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            38,
            title: ATHLTHLocalization.choose(english: "Fartlek 5-4-3-2-1", norwegian: "Fartslek · 5–4–3–2–1 min"),
            type: .fartlek,
            summary: ATHLTHLocalization.choose(english: "Descending five-to-one-minute efforts with two minutes easy between.", norwegian: "Drag fra fem til ett minutt med to rolige minutter mellom."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 10, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "5 min fast", norwegian: "5 min raskt"), minutes: 5, intensity: rpe(7.5), recoverySeconds: 120),
                timeBlock(.work, ATHLTHLocalization.choose(english: "4 min fast", norwegian: "4 min raskt"), minutes: 4, intensity: rpe(8), recoverySeconds: 120),
                timeBlock(.work, ATHLTHLocalization.choose(english: "3 min fast", norwegian: "3 min raskt"), minutes: 3, intensity: rpe(8), recoverySeconds: 120),
                timeBlock(.work, ATHLTHLocalization.choose(english: "2 min fast", norwegian: "2 min raskt"), minutes: 2, intensity: rpe(8.5), recoverySeconds: 120),
                timeBlock(.work, ATHLTHLocalization.choose(english: "1 min fast", norwegian: "1 min raskt"), minutes: 1, intensity: rpe(9)),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            39,
            title: ATHLTHLocalization.choose(english: "Fartlek 12 × 30 sec", norwegian: "Fartslek · 12 × 30 sek"),
            type: .fartlek,
            summary: ATHLTHLocalization.choose(english: "Twelve short surges to add speed without a rigid interval session.", norwegian: "Tolv korte fartsøkninger uten en fastlåst intervalløkt."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 10, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "30 sec surge", norwegian: "30 sek fartsøkning"), minutes: 0.5, intensity: rpe(8.5), repetitions: 12, recoverySeconds: 60),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            40,
            title: ATHLTHLocalization.choose(english: "10 × 45 sec Hills", norwegian: "10 × 45 sek bakkedrag"),
            type: .hills,
            summary: ATHLTHLocalization.choose(english: "Ten compact uphill efforts with a relaxed return recovery.", norwegian: "Ti korte bakkedrag med rolig retur som pause."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Uphill reps", norwegian: "Bakkedrag"), minutes: 0.75, intensity: rpe(9), repetitions: 10, recoverySeconds: 75),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            41,
            title: ATHLTHLocalization.choose(english: "6 × 90 sec Hills", norwegian: "6 × 90 sek bakkedrag"),
            type: .hills,
            summary: ATHLTHLocalization.choose(english: "Six longer hill repetitions at strong controlled effort.", norwegian: "Seks lengre bakkedrag med hard, kontrollert innsats."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Uphill reps", norwegian: "Bakkedrag"), minutes: 1.5, intensity: rpe(8.5), repetitions: 6, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            42,
            title: ATHLTHLocalization.choose(english: "Hill Pyramid", norwegian: "Bakkepyramide"),
            type: .hills,
            summary: ATHLTHLocalization.choose(english: "A varied uphill ladder from 30 to 90 seconds and back down.", norwegian: "Varierte bakkedrag fra 30 til 90 sekunder og tilbake."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                timeBlock(.work, ATHLTHLocalization.choose(english: "30 sec uphill", norwegian: "30 sek motbakke"), minutes: 0.5, intensity: rpe(8), recoverySeconds: 60),
                timeBlock(.work, ATHLTHLocalization.choose(english: "45 sec uphill", norwegian: "45 sek motbakke"), minutes: 0.75, intensity: rpe(8), recoverySeconds: 75),
                timeBlock(.work, ATHLTHLocalization.choose(english: "60 sec uphill", norwegian: "60 sek motbakke"), minutes: 1, intensity: rpe(8.5), recoverySeconds: 90),
                timeBlock(.work, ATHLTHLocalization.choose(english: "90 sec uphill", norwegian: "90 sek motbakke"), minutes: 1.5, intensity: rpe(8.5), recoverySeconds: 120),
                timeBlock(.work, ATHLTHLocalization.choose(english: "60 sec uphill", norwegian: "60 sek motbakke"), minutes: 1, intensity: rpe(8.5), recoverySeconds: 90),
                timeBlock(.work, ATHLTHLocalization.choose(english: "45 sec uphill", norwegian: "45 sek motbakke"), minutes: 0.75, intensity: rpe(8), recoverySeconds: 75),
                timeBlock(.work, ATHLTHLocalization.choose(english: "30 sec uphill", norwegian: "30 sek motbakke"), minutes: 0.5, intensity: rpe(8)),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            43,
            title: ATHLTHLocalization.choose(english: "5K Pace 5 × 1 km", norwegian: "5 km-fart · 5 × 1 km"),
            type: .racePace,
            summary: ATHLTHLocalization.choose(english: "Five one-kilometre repetitions around a strong 5K-style effort.", norwegian: "Fem drag på én kilometer rundt konkurranseintensitet for 5 km."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "5K effort", norwegian: "5 km-intensitet"), meters: 1_000, intensity: rpe(8.5), repetitions: 5, recoverySeconds: 120),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            44,
            title: ATHLTHLocalization.choose(english: "10K Pace 3 × 2 km", norwegian: "10 km-fart · 3 × 2 km"),
            type: .racePace,
            summary: ATHLTHLocalization.choose(english: "Three two-kilometre blocks around a controlled 10K-style effort.", norwegian: "Tre drag på to kilometer rundt kontrollert konkurranseintensitet for 10 km."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "10K effort", norwegian: "10 km-intensitet"), meters: 2_000, intensity: rpe(8), repetitions: 3, recoverySeconds: 180),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            45,
            title: ATHLTHLocalization.choose(english: "Half Marathon Pace 2 × 4 km", norwegian: "Halvmaratonfart · 2 × 4 km"),
            type: .racePace,
            summary: ATHLTHLocalization.choose(english: "Two longer blocks at a steady half-marathon-style effort.", norwegian: "To lengre drag med jevn halvmaratonintensitet."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "Half marathon effort", norwegian: "Halvmaratonintensitet"), meters: 4_000, intensity: rpe(7), repetitions: 2, recoverySeconds: 180),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            46,
            title: ATHLTHLocalization.choose(english: "Marathon Pace 3 × 3 km", norwegian: "Maratonfart · 3 × 3 km"),
            type: .racePace,
            summary: ATHLTHLocalization.choose(english: "Three three-kilometre blocks at a controlled marathon-style effort.", norwegian: "Tre drag på tre kilometer med kontrollert maratonintensitet."),
            blocks: [
                timeBlock(.warmup, ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), minutes: 15, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "Marathon effort", norwegian: "Maratonintensitet"), meters: 3_000, intensity: rpe(6.5), repetitions: 3, recoverySeconds: 180),
                timeBlock(.cooldown, ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedjogging"), minutes: 10, intensity: .easy)
            ]
        ),
        template(
            47,
            title: ATHLTHLocalization.choose(english: "Progression 45", norwegian: "Progressiv løping · 45 min"),
            type: .progression,
            summary: ATHLTHLocalization.choose(english: "Start easy, build through a steady middle section, and finish strong.", norwegian: "Start rolig, øk til jevn innsats midtveis og avslutt sterkere."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Easy start", norwegian: "Rolig start"), minutes: 15, intensity: .easy),
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Steady middle", norwegian: "Jevn midtdel"), minutes: 15, intensity: rpe(5)),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Strong finish", norwegian: "Sterk avslutning"), minutes: 15, intensity: rpe(7))
            ]
        ),
        template(
            48,
            title: ATHLTHLocalization.choose(english: "Progression 60", norwegian: "Progressiv løping · 60 min"),
            type: .progression,
            summary: ATHLTHLocalization.choose(english: "A one-hour progression from easy running to a controlled strong finish.", norwegian: "En times progressiv løping fra rolig start til kontrollert, sterk avslutning."),
            blocks: [
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Easy start", norwegian: "Rolig start"), minutes: 20, intensity: .easy),
                timeBlock(.steady, ATHLTHLocalization.choose(english: "Steady middle", norwegian: "Jevn midtdel"), minutes: 20, intensity: rpe(5.5)),
                timeBlock(.work, ATHLTHLocalization.choose(english: "Strong finish", norwegian: "Sterk avslutning"), minutes: 20, intensity: rpe(7))
            ]
        ),
        template(
            49,
            title: ATHLTHLocalization.choose(english: "Progressive 10K", norwegian: "Progressiv løping · 10 km"),
            type: .progression,
            summary: ATHLTHLocalization.choose(english: "Ten kilometres split into easy, steady and strong closing sections.", norwegian: "Ti kilometer fordelt på rolig start, jevn midtdel og sterk avslutning."),
            blocks: [
                distanceBlock(.steady, ATHLTHLocalization.choose(english: "Easy start", norwegian: "Rolig start"), meters: 4_000, intensity: .easy),
                distanceBlock(.steady, ATHLTHLocalization.choose(english: "Steady middle", norwegian: "Jevn midtdel"), meters: 3_000, intensity: rpe(5.5)),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "Strong finish", norwegian: "Sterk avslutning"), meters: 3_000, intensity: rpe(7))
            ]
        ),
        template(
            50,
            title: ATHLTHLocalization.choose(english: "Fast Finish Long Run 16K", norwegian: "Langtur med rask avslutning · 16 km"),
            type: .progression,
            summary: ATHLTHLocalization.choose(english: "Twelve easy kilometres followed by four kilometres at a stronger controlled effort.", norwegian: "Tolv rolige kilometer etterfulgt av fire kilometer med høyere, kontrollert intensitet."),
            blocks: [
                distanceBlock(.steady, ATHLTHLocalization.choose(english: "Easy long run", norwegian: "Rolig langtur"), meters: 12_000, intensity: .easy),
                distanceBlock(.work, ATHLTHLocalization.choose(english: "Fast finish", norwegian: "Rask avslutning"), meters: 4_000, intensity: rpe(7))
            ]
        )
        ]
    }

}
