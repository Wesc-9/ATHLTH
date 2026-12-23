import SwiftUI

struct ATHLTHTournamentCoachDraft: Decodable {
    let title: String
    let exerciseIDs: [UUID]
    let exerciseNames: [String]
    let startMode: String
    let environment: String
    let releaseEvery: Int
    let completionHours: Int
    let allowedRules: String
    let prohibitedRules: String
    let explanation: String
}

/// Local selection over server-supported catalog entries. The free-text goal
/// never goes to the catalog service or an external language model.
enum ATHLTHTournamentCoachFocus: String, CaseIterable, Identifiable {
    case free, popular, fun, chest, back, legs, shoulders, arms, core, glutes, calves
    var id: String { rawValue }
    var title: String {
        switch self {
        case .free: ATHLTHLocalization.choose(english: "Free rein", norwegian: "Frie tøyler")
        case .popular: ATHLTHLocalization.choose(english: "Well-known favorites", norwegian: "Kjente favoritter")
        case .fun: ATHLTHLocalization.choose(english: "Varied and fun", norwegian: "Variert og gøy")
        case .chest: ATHLTHLocalization.choose(english: "Chest", norwegian: "Bryst")
        case .back: ATHLTHLocalization.choose(english: "Back", norwegian: "Rygg")
        case .legs: ATHLTHLocalization.choose(english: "Legs", norwegian: "Bein")
        case .shoulders: ATHLTHLocalization.choose(english: "Shoulders", norwegian: "Skuldre")
        case .arms: ATHLTHLocalization.choose(english: "Arms", norwegian: "Armer")
        case .core: ATHLTHLocalization.choose(english: "Abs and core", norwegian: "Mage og kjerne")
        case .glutes: ATHLTHLocalization.choose(english: "Glutes", norwegian: "Sete")
        case .calves: ATHLTHLocalization.choose(english: "Calves", norwegian: "Legger")
        }
    }
    /// True when the athlete names this muscle group in either language,
    /// whatever language the app shows.
    func isNamed(in prompt: String) -> Bool {
        let norwegian: [String]
        let english: [String]
        switch self {
        case .chest: (norwegian, english) = (["bryst"], ["chest"])
        case .back: (norwegian, english) = (["rygg"], ["back"])
        case .legs: (norwegian, english) = (["bein", "lår"], ["leg", "legs"])
        case .shoulders: (norwegian, english) = (["skuldre"], ["shoulder", "shoulders"])
        case .arms: (norwegian, english) = (["armer"], ["arm", "arms"])
        case .core: (norwegian, english) = (["mage", "kjerne"], ["core", "abs"])
        case .glutes: (norwegian, english) = (["sete"], ["glute", "glutes"])
        case .calves: (norwegian, english) = (["legger"], ["calf", "calves"])
        default: return false
        }
        // Norwegian compounds such as "ryggøkt" count. English needs whole
        // words, or "score" would mean core.
        let words = Set(prompt.split { !$0.isLetter }.map(String.init))
        return norwegian.contains { prompt.contains($0) } || english.contains { words.contains($0) }
    }
    var aliases: [String] {
        switch self {
        case .chest: ["chest", "bench press", "push up", "bryst", "pector"]
        case .back: ["back", "row", "pull up", "pulldown", "rygg", "latissimus"]
        case .legs: ["legs", "squat", "lunge", "thigh", "quad", "hamstring", "bein", "lår"]
        case .shoulders: ["shoulder", "deltoid", "skulder", "lateral raise"]
        case .arms: ["arms", "biceps", "triceps", "curl", "arm"]
        case .core: ["core", "abs", "abdom", "crunch", "mage", "kjerne"]
        case .glutes: ["glute", "hip thrust", "sete"]
        case .calves: ["calf", "calves", "gastrocnemius", "legg"]
        default: []
        }
    }
    var isMuscle: Bool { !aliases.isEmpty }
}

enum ATHLTHTournamentLocalCoachPolicy {
    static func suggest(prompt: String, activities: [ATHLTHTournamentActivity],
                        exerciseCount: Int, catalog: [ATHLTHTournamentExerciseSearchResult],
                        focus requestedFocus: ATHLTHTournamentCoachFocus = .free,
                        muscleMetadata: [UUID: String] = [:], excludedIDs: Set<UUID> = []) -> ATHLTHTournamentCoachDraft? {
        let allowed = Set(activities.filter(\.isAvailableForCreation))
        guard !allowed.isEmpty, (1...12).contains(exerciseCount) else { return nil }
        let clean = prompt.lowercased()
        let environment: ATHLTHCompetitionEnvironment =
            clean.contains("kun ute") || clean.contains("only outdoor") ? .outdoor :
            clean.contains("kun treningssenter") || clean.contains("gym only") ? .gym : .any
        guard environment.canPublish(for: allowed) else { return nil }
        // Only match words against known entries. Never manufacture IDs or
        // exercise names. If an explicit muscle focus cannot be resolved,
        // ask the athlete to choose manually rather than silently ignore it.
        let inferred = ATHLTHTournamentCoachFocus.allCases.first { $0.isNamed(in: clean) }
        let preferred: ATHLTHTournamentCoachFocus =
            clean.contains("populær") || clean.contains("favoritt") || clean.contains("popular") ? .popular :
            clean.contains("gøy") || clean.contains("morsom") || clean.contains("fun") ? .fun : .free
        let focus = requestedFocus == .free ? (inferred ?? preferred) : requestedFocus
        if focus.isMuscle && !allowed.contains(.strength) { return nil }
        let familiar = ["bench press", "squat", "deadlift", "push up", "pull up", "row", "lunge", "shoulder press", "curl", "crunch"]
        let playful = ["burpee", "jump", "step up", "push up", "lunge", "mountain climber", "bear crawl", "pull up", "squat"]
        let tokens = clean.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init).filter { $0.count >= 4 }
        var seen = Set<UUID>()
        let eligible = catalog.filter { item in
            guard allowed.contains(item.activity), item.hasSupportedMetric,
                  !excludedIDs.contains(item.id), seen.insert(item.id).inserted else { return false }
            if focus.isMuscle {
                guard item.activity == .strength else { return false }
                let searchable = item.name.lowercased() + " " + (muscleMetadata[item.id] ?? "").lowercased()
                return focus.aliases.contains { searchable.contains($0) }
            }
            return true
        }
        func score(_ item: ATHLTHTournamentExerciseSearchResult) -> Int {
            let name = item.name.lowercased()
            let preference = focus == .fun ? playful : familiar
            let keywords = tokens.filter { name.contains($0) }.count * 20
            return keywords + (preference.contains { name.replacingOccurrences(of: "-", with: " ").contains($0) } ? 5 : 0)
        }
        // Shared competition recipes are not personal training prescriptions.
        // Keep selection reproducible; the organizer can explicitly revise it.
        let sorted = eligible.sorted {
            let left = score($0), right = score($1)
            if left != right { return left > right }
            let a = $0.name.lowercased(), b = $1.name.lowercased()
            return a == b ? $0.id.uuidString < $1.id.uuidString : a < b
        }
        // Every selected branch gets a supported exercise first, when the
        // requested count permits it. Then fill with distinct catalog IDs.
        var selected: [ATHLTHTournamentExerciseSearchResult] = []
        let branches = focus.isMuscle ? [ATHLTHTournamentActivity.strength] : allowed.sorted(by: { $0.rawValue < $1.rawValue })
        for activity in branches where selected.count < exerciseCount {
            if let first = sorted.first(where: { $0.activity == activity }) { selected.append(first) }
        }
        // For unrestricted strength challenges, favor coverage rather than
        // multiple near-identical movements. Competition metrics and explicit
        // focus always take precedence over personal workout programming.
        if !focus.isMuscle && (focus == .free || focus == .fun) && allowed.contains(.strength) {
            var patterns = Set(selected.filter { $0.activity == .strength }.map {
                ATHLTHUniversalCoachPolicy.movementPattern(name: $0.name, primaryMuscles: muscleMetadata[$0.id] ?? "")
            })
            for item in sorted where selected.count < exerciseCount && item.activity == .strength &&
                !selected.contains(where: { $0.id == item.id }) {
                let pattern = ATHLTHUniversalCoachPolicy.movementPattern(name: item.name, primaryMuscles: muscleMetadata[item.id] ?? "")
                if pattern != "accessory" && patterns.insert(pattern).inserted { selected.append(item) }
            }
        }
        for item in sorted where selected.count < exerciseCount && !selected.contains(where: { $0.id == item.id }) {
            selected.append(item)
        }
        guard selected.count == exerciseCount else { return nil }
        let start = clean.contains("alle er klare") || clean.contains("everyone is ready") ? "when_ready" : "manual"
        return ATHLTHTournamentCoachDraft(
            title: "Konkurranse · " + allowed.sorted(by: { $0.rawValue < $1.rawValue }).map(\.title).joined(separator: " og "),
            exerciseIDs: selected.map(\.id), exerciseNames: selected.map(\.name),
            startMode: start, environment: environment.rawValue,
            releaseEvery: 1, completionHours: 24, allowedRules: "", prohibitedRules: "",
            explanation: ATHLTHLocalization.choose(english: "Suggestions from the competition library. Well-known favorites are an editorial selection, not a measure of popularity. You can change result targets and load afterwards.", norwegian: "Forslag fra konkurransebiblioteket. Kjente favoritter er et redaksjonelt utvalg, ikke en måling av popularitet. Du kan endre resultatmål og belastning etterpå."))
    }
}

@MainActor
struct ATHLTHTournamentCoachService {
    func suggest(prompt: String, format: ATHLTHTournamentFormat,
                 activities: [ATHLTHTournamentActivity], exerciseCount: Int,
                 focus: ATHLTHTournamentCoachFocus, library: ExerciseLibraryStore,
                 excludedIDs: Set<UUID>) async throws -> ATHLTHTournamentCoachDraft {
        let cloud = ATHLTHTournamentLobbyCloudService()
        if activities.contains(.strength), library.repDBExercises.isEmpty {
            await library.refresh()
        }
        let entries = activities.contains(.strength)
            ? ATHLTHCompetitionExercisePicker.strengthEntries(in: library, query: "").filter {
                $0.sourceIdentifier != nil && ($0.exercise.snapshot.defaultStrengthTargetKind != .time ||
                    ATHLTHCompetitionExercisePicker.supportsCompetitionHold($0))
            } : []
        let cardio = activities.filter { $0 != .strength }
        let templates = cardio.isEmpty ? [] : try await cloud.searchCompetitionExercises(
            "", allowed: cardio, browse: true, templatesOnly: true)
        let strength = entries.map {
            ATHLTHTournamentExerciseSearchResult(id: $0.id, name: $0.name, isActivityTemplate: false,
                metric: ATHLTHCompetitionExercisePicker.supportsCompetitionHold($0) ? "time" : "repetitions")
        }
        func metadataText(_ value: String?) -> String { value ?? "" }
        let metadata = Dictionary(entries.map { ($0.id, metadataText($0.bodyPart) + " " + metadataText($0.category)) },
                                  uniquingKeysWith: { first, _ in first })
        try Task.checkCancellation()
        guard let proposal = ATHLTHTournamentLocalCoachPolicy.suggest(prompt: prompt,
            activities: activities, exerciseCount: exerciseCount, catalog: strength + templates,
            focus: focus, muscleMetadata: metadata, excludedIDs: excludedIDs) else {
            throw ATHLTHTournamentCoachFailure.unavailable(ATHLTHLocalization.choose(english: "Could not find enough suitable exercises. Choose fewer or change the focus.", norwegian: "Fant ikke nok passende øvelser. Velg færre eller endre fokus."))
        }
        return proposal
    }

    func register(_ proposal: ATHLTHTournamentCoachDraft, library: ExerciseLibraryStore) async throws {
        let cloud = ATHLTHTournamentLobbyCloudService()
        for id in proposal.exerciseIDs {
            try Task.checkCancellation()
            if let entry = library.entry(withID: id) {
                guard entry.source != .custom, let sourceID = entry.sourceIdentifier else {
                    throw ATHLTHTournamentCoachFailure.unavailable(ATHLTHLocalization.choose(english: "The exercise is not available for competition.", norwegian: "Øvelsen er ikke tilgjengelig for konkurranse."))
                }
                try await cloud.registerCompetitionExercise(id: id,
                    source: entry.source == .repDB ? "repDB" : "athlthCatalog", sourceIdentifier: sourceID,
                    holdOnly: ATHLTHCompetitionExercisePicker.supportsCompetitionHold(entry))
            }
        }
        let details = try await cloud.competitionExerciseDetails(ids: proposal.exerciseIDs)
        guard Set(details.map(\.id)) == Set(proposal.exerciseIDs) else {
            throw ATHLTHTournamentCoachFailure.unavailable(ATHLTHLocalization.choose(english: "Could not confirm all the exercises.", norwegian: "Kunne ikke bekrefte alle øvelsene."))
        }
    }
}

private enum ATHLTHTournamentCoachFailure: LocalizedError {
    case unavailable(String)
    var errorDescription: String? {
        switch self { case .unavailable(let message): return message }
    }
}

/// ATHLTH Coach proposes real catalogue exercises and simple tournament
/// rules. It does not publish or change participant consent on its own.
struct ATHLTHTournamentCoachWizard: View {
    @Environment(\.dismiss) private var dismiss
    let format: ATHLTHTournamentFormat
    let activities: [ATHLTHTournamentActivity]
    var excludedIDs: Set<UUID> = []
    var maximumCount: Int = 12
    var replacesSelection = false
    let onApply: (ATHLTHTournamentCoachDraft) -> Void

    @EnvironmentObject private var library: ExerciseLibraryStore
    @State private var focus: ATHLTHTournamentCoachFocus = .free
    @State private var goal = ""
    @State private var count = 4
    @State private var proposal: ATHLTHTournamentCoachDraft?
    @State private var busy = false
    @State private var errorMessage: String?
    private let service = ATHLTHTournamentCoachService()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Label(replacesSelection ? ATHLTHLocalization.choose(english: "Improve competition exercises", norwegian: "Forbedre konkurranseøvelser") : ATHLTHLocalization.choose(english: "Find competition exercises", norwegian: "Finn konkurranseøvelser"), systemImage: "sparkles")
                        .font(.system(size: 25, design: .serif))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    Text(replacesSelection
                         ? ATHLTHLocalization.choose(english: "Coach suggests a new exercise list. Nothing is replaced until you approve the suggestion.", norwegian: "Coach foreslår en ny øvelsesliste. Ingenting erstattes før du godkjenner forslaget.")
                         : ATHLTHLocalization.choose(english: "Choose a focus or give Coach free rein. The suggestion is added to the exercises you have already chosen.", norwegian: "Velg et fokus eller gi Coach frie tøyler. Forslaget legges til øvelsene du allerede har valgt."))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)

                    Picker("Fokus", selection: $focus) {
                        ForEach(ATHLTHTournamentCoachFocus.allCases.filter { !$0.isMuscle || activities.contains(.strength) }) { item in
                            Text(item.title).tag(item)
                        }
                    }.pickerStyle(.menu)
                        .disabled(busy)
                        .padding(15).background(ATHLTHArenaV3Style.panel())
                    TextField(
                        "Ønsker (valgfritt), f.eks. korte, morsomme øvelser",
                        text: $goal, axis: .vertical
                    )
                    .lineLimit(3...5)
                    .disabled(busy)
                    .padding(15)
                    .background(ATHLTHArenaV3Style.panel())
                    .onChange(of: goal) { _, updated in
                        if updated.count > 500 {
                            goal = String(updated.prefix(500))
                        }
                    }

                    Stepper(ATHLTHLocalization.choose(english: "Number of exercises: up to \(count)", norwegian: "Antall øvelser: inntil \(count)"),
                            value: $count, in: 1...max(1, maximumCount))
                        .disabled(busy)
                        .padding(15)
                        .background(ATHLTHArenaV3Style.panel())

                    Text("Forslaget velges lokalt fra øvelsesbiblioteket. Ingen helse- eller deltakerdata sendes ut.")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)

                    Button {
                        Task { await generate() }
                    } label: {
                        HStack(spacing: 9) {
                            if busy { ProgressView().tint(.white) }
                            Image(systemName: "sparkles")
                            Text(busy ? ATHLTHLocalization.choose(english: "ATHLTH Coach is setting up…", norwegian: "ATHLTH Coach setter opp…") : ATHLTHLocalization.choose(english: "Create competition suggestion", norwegian: "Lag konkurranseforslag"))
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 49)
                        .background(ATHLTHArenaV3Style.ink, in: Capsule())
                    }
                    .disabled(busy || activities.isEmpty || maximumCount < 1 || count > maximumCount)
                    .onChange(of: focus) { _, _ in proposal = nil }
                    .onChange(of: count) { _, _ in proposal = nil }
                    .onChange(of: goal) { _, _ in proposal = nil }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    if let proposal {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(proposal.title)
                                .font(.system(size: 23, design: .serif))
                            Text(proposal.explanation)
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            Divider()
                            Text("Øvelser fra biblioteket")
                                .font(.subheadline.weight(.semibold))
                            ForEach(proposal.exerciseNames.indices, id: \.self) { index in
                                let entry = library.entry(withID: proposal.exerciseIDs[index])
                                let label = entry.map { library.localizedExerciseName($0) } ?? proposal.exerciseNames[index]
                                VStack(alignment: .leading, spacing: 3) {
                                    Label("\(index + 1). \(label)", systemImage: "checkmark.circle")
                                        .font(.subheadline)
                                    if let entry, ATHLTHCompetitionExercisePicker.supportsCompetitionHold(entry) {
                                        Text("Lengst holdetid").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Divider()
                            Button {
                                Task { await apply(proposal) }
                            } label: {
                                Label(replacesSelection ? ATHLTHLocalization.choose(english: "Replace with the suggestion", norwegian: "Erstatt med forslaget") : ATHLTHLocalization.choose(english: "Add the exercises", norwegian: "Legg til øvelsene"),
                                      systemImage: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(ATHLTHArenaV3Style.gold,
                                                in: Capsule())
                            }.disabled(busy)
                        }
                        .padding(16)
                        .background(ATHLTHArenaV3Style.panel())
                    }
                }
                .padding(18)
            }
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .interactiveDismissDisabled(busy)
            .onAppear { count = min(count, max(1, maximumCount)) }
            .navigationTitle("ATHLTH Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lukk") { dismiss() }.disabled(busy)
                }
            }
        }
    }

    @MainActor
    private func apply(_ proposal: ATHLTHTournamentCoachDraft) async {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        defer { busy = false }
        do {
            try await service.register(proposal, library: library)
            try Task.checkCancellation()
            onApply(proposal)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor
    private func generate() async {
        guard !busy else { return }
        busy = true
        proposal = nil
        errorMessage = nil
        defer { busy = false }
        do {
            let next = try await service.suggest(
                prompt: goal, format: format,
                activities: activities, exerciseCount: count, focus: focus,
                library: library, excludedIDs: excludedIDs
            )
            if next.exerciseIDs.isEmpty {
                errorMessage = ATHLTHLocalization.choose(english: "No available exercises found. Try another target.", norwegian: "Fant ingen tilgjengelige øvelser. Prøv et annet mål.")
            } else {
                proposal = next
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
