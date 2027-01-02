import SwiftUI

/// Only server-supported exercise and activity-template IDs can enter a
/// competition. No fictitious IDs or local workout copies are created.
struct ATHLTHCompetitionExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: ExerciseLibraryStore
    let allowed: Set<ATHLTHTournamentActivity>
    let selected: Set<UUID>
    var templatesOnly: Bool? = nil
    /// A short list of real library exercises, not the old running and walking templates.
    var curatedPresets = false
    var selectionLimit = 12
    var allowsHoldDrafts = false
    var onLibraryCardio: ((ATHLTHTournamentActivity, ATHLTHCardioChoice) -> Void)? = nil
    var onCustom: (() -> Void)? = nil
    let onSelect: (ATHLTHTournamentExerciseSearchResult) -> Void
    @State private var query = ""
    @State private var results: [ATHLTHTournamentExerciseSearchResult] = []
    @State private var added: Set<UUID> = []
    @State private var loading = true
    @State private var failure = false
    @State private var retry = 0
    @State private var filter: ATHLTHTournamentActivity?
    @State private var registering: UUID?
    @State private var registrationTask: Task<Void, Never>?
    @State private var registrationFailed = false
    @State private var registrationMessage = ATHLTHLocalization.choose(english: "Could not confirm the exercise.", norwegian: "Kunne ikke bekrefte øvelsen.")
    @State private var inspectedItem: ATHLTHTournamentExerciseSearchResult?
    @State private var showingExerciseDetails = false
    @State private var catalogMemo = ATHLTHProjectionMemo<CatalogKey, LocalCatalog>()

    private struct CatalogKey: Equatable {
        let revision: Int
        let norwegian: Bool
        let allowed: Set<ATHLTHTournamentActivity>
        let holds: Bool
        let cardio: Bool
        let curated: Bool
    }

    /// Everything from the shared library that a competition can measure.
    private struct LocalCatalog {
        var items: [UUID: ATHLTHTournamentExerciseSearchResult] = [:]
        var order: [UUID] = []
        var cardio: [UUID: ATHLTHCardioChoice] = [:]
        var activities: [UUID: ATHLTHExerciseBrowseActivity] = [:]
        var revision = ""
    }

    private var browseStrengthCatalog: Bool {
        (curatedPresets || templatesOnly == false) && allowed.contains(.strength)
    }

    private var browseLocalCatalog: Bool {
        browseStrengthCatalog || (templatesOnly == false && onLibraryCardio != nil)
    }

    private static let excludedNativeSlugs: Set<String> = [
        "athlth-native-test-bodyweight-squat", "athlth-native-single-leg-balance"
    ]

    private var localCatalog: LocalCatalog {
        let key = CatalogKey(revision: library.catalogRevision, norwegian: ATHLTHLocalization.isNorwegian,
                             allowed: allowed, holds: allowsHoldDrafts, cardio: onLibraryCardio != nil,
                             curated: curatedPresets)
        return catalogMemo.value(for: key) {
            var catalog = LocalCatalog()
            if key.curated {
                if key.allowed.contains(.strength) {
                    for entry in Self.curatedCompetitionEntries(in: library) {
                        let timed = entry.exercise.snapshot.defaultStrengthTargetKind == .time
                        guard !timed || (key.holds && Self.supportsCompetitionHold(entry)) else { continue }
                        catalog.items[entry.id] = .init(id: entry.id, name: entry.name, isActivityTemplate: false,
                                                        metric: timed ? "time" : "repetitions")
                        catalog.activities[entry.id] = .strength
                        catalog.order.append(entry.id)
                    }
                }
            } else if key.allowed.contains(.strength) {
                for entry in Self.strengthEntries(in: library, query: "") {
                    let timed = entry.exercise.snapshot.defaultStrengthTargetKind == .time
                    // Leave out what has no result measure instead of
                    // showing exercises that can never be added.
                    guard !timed || (key.holds && Self.supportsCompetitionHold(entry)) else { continue }
                    catalog.items[entry.id] = .init(id: entry.id, name: entry.name, isActivityTemplate: false,
                                                    metric: timed ? "time" : "repetitions")
                    catalog.activities[entry.id] = .strength
                }
            }
            if key.cardio && !key.curated {
                let entries = library.selectableExercises
                for activity in [ATHLTHTournamentActivity.walking, .running] where key.allowed.contains(activity) {
                    for choice in ATHLTHCardioChoice.allCases {
                        guard let entry = choice.libraryEntry(walking: activity == .walking, entries: entries) else { continue }
                        catalog.items[entry.id] = .init(id: entry.id, name: choice.title(walking: activity == .walking),
                                                        isActivityTemplate: false, metric: "cardioChoice", activity: activity)
                        catalog.cardio[entry.id] = choice
                        catalog.activities[entry.id] = activity == .walking ? .walking : .running
                    }
                }
            }
            catalog.revision = [String(key.revision), key.allowed.map(\.rawValue).sorted().joined(separator: ","),
                                String(key.holds), String(key.cardio), String(key.curated)].joined(separator: "/")
            return catalog
        }
    }

    private func isLibraryCardio(_ item: ATHLTHTournamentExerciseSearchResult) -> Bool {
        !item.isActivityTemplate && item.metric == "cardioChoice" && onLibraryCardio != nil
    }

    @MainActor
    static func strengthEntries(in library: ExerciseLibraryStore, query: String) -> [ExerciseLibraryEntry] {
        library.search(query: query).filter { entry in
            (entry.source == .athlthCatalog || entry.source == .repDB) &&
            !excludedNativeSlugs.contains(entry.sourceIdentifier ?? "") &&
            !ATHLTHRunningLibraryExerciseAdapter.isInclineTreadmill(title: entry.name, slug: entry.sourceIdentifier) &&
            ATHLTHFreeStrengthLibraryPresentation.includesInExerciseResults(
                sourceIdentifier: entry.sourceIdentifier) &&
            ATHLTHExerciseBrowseActivity.single(name: entry.name,
                category: entry.category, bodyPart: entry.bodyPart) == .strength
        }
    }

    /// Common competition movements, in the order they are offered.
    /// Running and walking stay in their own entry, not in this list.
    static let curatedCompetitionSlugs: [String] = [
        "iron-grip", "wall-sit", "plank", "side-plank", "weighted-plank",
        "push-up", "pull-up", "chin-up", "back-squat", "bench-press",
        "deadlift", "overhead-press", "front-squat", "romanian-deadlift",
        "burpee", "walking-lunge", "power-clean", "kettlebell-swing"
    ]

    /// The selectable library row: the native exercise, or its reviewed RepDB
    /// original when that is the one the athlete can actually pick.
    @MainActor
    static func curatedCompetitionEntries(in library: ExerciseLibraryStore) -> [ExerciseLibraryEntry] {
        var bySource: [String: ExerciseLibraryEntry] = [:]
        for entry in strengthEntries(in: library, query: "") {
            if let source = entry.sourceIdentifier, bySource[source] == nil {
                bySource[source] = entry
            }
        }
        var result: [ExerciseLibraryEntry] = []
        var seen = Set<UUID>()
        for slug in curatedCompetitionSlugs {
            let native = "athlth-native-" + slug
            let entry = bySource[native] ?? ATHLTHExerciseReferenceResolver.reviewedNativeDuplicates[native]
                .flatMap { bySource[$0] } ?? bySource[slug]
            if let entry, seen.insert(entry.id).inserted {
                result.append(entry)
            }
        }
        return result
    }

    private func displayName(_ item: ATHLTHTournamentExerciseSearchResult) -> String {
        guard !item.isActivityTemplate, !isLibraryCardio(item),
              let entry = library.entry(withID: item.id) else {
            return item.name
        }
        return library.localizedExerciseName(entry)
    }

    private var visible: [ATHLTHTournamentExerciseSearchResult] {
        results.filter {
            $0.activity.isAvailableForCreation && allowed.contains($0.activity) &&
            (filter == nil || $0.activity == filter) &&
            (templatesOnly == nil || $0.isActivityTemplate == templatesOnly)
        }.sorted { displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending }
    }

    var body: some View {
        Group {
            if curatedPresets { curatedList } else if browseLocalCatalog { sharedLibrary } else { serverList }
        }
        .onDisappear { registrationTask?.cancel() }
        .alert(ATHLTHLocalization.choose(english: "Could not add the exercise", norwegian: "Kunne ikke legge til øvelsen"), isPresented: $registrationFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(registrationMessage)
        }
    }

    /// The same library as in Train, limited to exercises a competition can score.
    private var sharedLibrary: some View {
        let catalog = localCatalog
        let onlyStrength = Set(catalog.activities.values) == [.strength]
        return NavigationStack {
            ExerciseLibraryView(
                source: .library,
                initialActivity: onlyStrength ? .strength : nil,
                selectionTitle: ATHLTHLocalization.choose(english: "Library exercises", norwegian: "Bibliotekøvelser"),
                selectionActionTitle: ATHLTHLocalization.choose(english: "Add to competition", norwegian: "Legg til i konkurransen"),
                pickerRules: .init(
                    activities: catalog.activities,
                    revision: catalog.revision,
                    selected: selected.union(added),
                    working: registering,
                    canAdd: { entry in catalog.items[entry.id].map(canSelect) ?? false }
                ),
                onSelect: { entry in
                    if let item = catalog.items[entry.id] { select(item) }
                }
            )
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let onCustom {
                    Button {
                        onCustom()
                        dismiss()
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Custom result target (draft)", norwegian: "Egendefinert resultatmål (utkast)"),
                              systemImage: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.plain)
                    .disabled(selected.union(added).count >= selectionLimit)
                    .background(.regularMaterial)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    /// The same exercises as in the library, limited to the usual competition set.
    private var curatedList: some View {
        let catalog = localCatalog
        let queryText = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayed = catalog.order.compactMap { catalog.items[$0] }.filter { item in
            guard queryText.count >= 2 else { return true }
            return displayName(item).localizedStandardContains(queryText) ||
                item.name.localizedStandardContains(queryText)
        }
        return NavigationStack {
            List {
                Section {
                    if displayed.isEmpty {
                        Text(queryText.isEmpty
                             ? ATHLTHLocalization.choose(english: "No competition-approved exercises are available.", norwegian: "Ingen konkurransegodkjente øvelser er tilgjengelige.")
                             : (queryText.count == 1
                                ? ATHLTHLocalization.choose(english: "Type at least two characters.", norwegian: "Skriv minst to tegn.")
                                : ATHLTHLocalization.choose(english: "No results. Try another search.", norwegian: "Ingen treff. Prøv et annet søk.")))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(displayed) { item in row(item) }
                    }
                } header: {
                    Text(ATHLTHLocalization.choose(english: "The most common competition exercises",
                                                   norwegian: "De vanligste konkurranseøvelsene"))
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, prompt: ATHLTHLocalization.choose(english: "Search for an exercise", norwegian: "Søk etter øvelse"))
            .navigationTitle(ATHLTHLocalization.choose(english: "Preset exercises", norwegian: "Ferdige øvelser"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var serverList: some View {
        NavigationStack {
            let displayed = visible
            List {
                Section {
                    Picker(ATHLTHLocalization.choose(english: "Training form", norwegian: "Treningsform"), selection: $filter) {
                        Text(ATHLTHLocalization.choose(english: "All disciplines", norwegian: "Alle grener")).tag(nil as ATHLTHTournamentActivity?)
                        ForEach(ATHLTHTournamentActivity.allCases.filter { allowed.contains($0) && $0.isAvailableForCreation }) {
                            Text($0.title).tag(Optional($0))
                        }
                    }
                    if loading && displayed.isEmpty {
                        ProgressView("Henter bibliotek")
                    } else if failure {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Kunne ikke hente biblioteket.")
                            Button("Prøv igjen") { retry += 1 }
                        }
                    } else if displayed.isEmpty {
                        Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? ATHLTHLocalization.choose(english: "No competition-approved exercises are available.", norwegian: "Ingen konkurransegodkjente øvelser er tilgjengelige.")
                            : (query.count == 1
                                ? ATHLTHLocalization.choose(english: "Type at least two characters.", norwegian: "Skriv minst to tegn.") : ATHLTHLocalization.choose(english: "No results. Try another search.", norwegian: "Ingen treff. Prøv et annet søk.")))
                            .foregroundStyle(.secondary)
                    }
                }
                if let onCustom {
                    Section {
                        Button {
                            onCustom()
                            dismiss()
                        } label: {
                            Label("Egendefinert resultatmål (utkast)", systemImage: "slider.horizontal.3")
                        }
                        .disabled(selected.union(added).count >= selectionLimit)
                    }
                }
                if !displayed.filter(\.isActivityTemplate).isEmpty {
                    Section("Forhåndsdefinerte konkurranseøvelser og treningsøkter") {
                        ForEach(displayed.filter(\.isActivityTemplate)) { item in row(item) }
                    }
                }
                if !displayed.filter({ !$0.isActivityTemplate }).isEmpty {
                    Section {
                        ForEach(displayed.filter { !$0.isActivityTemplate }) { item in row(item) }
                    } header: {
                        Text("Øvelser")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, prompt: ATHLTHLocalization.choose(english: "Search for an exercise or workout", norwegian: "Søk etter øvelse eller treningsøkt"))
            .navigationTitle(templatesOnly == true ? ATHLTHLocalization.choose(english: "Preset exercises", norwegian: "Ferdige øvelser") : templatesOnly == false ? ATHLTHLocalization.choose(english: "Library exercises", norwegian: "Bibliotekøvelser") : ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ferdig") { dismiss() }.fontWeight(.semibold)
                }
            }
            .task(id: query + "|" + (filter?.rawValue ?? "all") + "|" + String(retry)) {
                loading = true
                failure = false
                results = []
                do {
                    if !query.isEmpty { try await Task.sleep(for: .milliseconds(300)) }
                    let activities = (filter.map { [$0] } ?? Array(allowed)).filter(\.isAvailableForCreation)
                    let fetched = try await ATHLTHTournamentLobbyCloudService()
                        .searchCompetitionExercises(query, allowed: activities, browse: true, templatesOnly: templatesOnly)
                    guard !Task.isCancelled else { return }
                    results = fetched
                    loading = false
                } catch {
                    guard !Task.isCancelled else { return }
                    failure = true
                    loading = false
                }
            }
            .navigationDestination(isPresented: $showingExerciseDetails) {
                if let item = inspectedItem,
                   let entry = library.entry(withID: item.id) {
                    ExerciseDetailView(
                        entry: entry,
                        selectionTitle: isSelected(item) ? ATHLTHLocalization.choose(english: "Already selected", norwegian: "Allerede valgt") : ATHLTHLocalization.choose(english: "Choose exercise", norwegian: "Velg øvelse"),
                        onSelect: { _ in select(item) },
                        selectionDisabled: !canSelect(item)
                    )
                }
            }
        }
    }

    static func supportsCompetitionHold(_ entry: ExerciseLibraryEntry) -> Bool {
        entry.exercise.snapshot.defaultStrengthTargetKind == .time &&
            (entry.exercise.snapshot.isTimeOnlyBodyweightStrength ||
             ATHLTHPlankDefaults.duration(name: entry.name, slug: entry.sourceIdentifier) != nil)
    }

    private func canDraftHold(_ item: ATHLTHTournamentExerciseSearchResult) -> Bool {
        guard allowsHoldDrafts, browseStrengthCatalog, item.metric == "time",
              let entry = library.entry(withID: item.id) else { return false }
        return Self.supportsCompetitionHold(entry)
    }

    private func isSelected(_ item: ATHLTHTournamentExerciseSearchResult) -> Bool {
        selected.contains(item.id) || added.contains(item.id)
    }

    private func canSelect(_ item: ATHLTHTournamentExerciseSearchResult) -> Bool {
        !isSelected(item) && (item.hasSupportedMetric || isLibraryCardio(item)) &&
        (!browseLocalCatalog || item.metric != "time" || canDraftHold(item)) &&
        registering == nil && selected.union(added).count < selectionLimit
    }

    private func select(_ item: ATHLTHTournamentExerciseSearchResult) {
        guard canSelect(item) else { return }
        if isLibraryCardio(item) {
            guard let choice = localCatalog.cardio[item.id] else { return }
            onLibraryCardio?(item.activity, choice)
            dismiss()
            return
        }
        guard browseLocalCatalog else {
            added.insert(item.id)
            onSelect(item)
            return
        }
        let holdOnly = canDraftHold(item)
        guard item.metric == "repetitions" || holdOnly,
              let entry = library.entry(withID: item.id),
              entry.source == .athlthCatalog || entry.source == .repDB,
              let sourceID = entry.sourceIdentifier else { return }
        registering = item.id
        registrationTask = Task { @MainActor in
            defer { registering = nil }
            do {
                try await ATHLTHTournamentLobbyCloudService().registerCompetitionExercise(
                    id: item.id, source: entry.source == .repDB ? "repDB" : "athlthCatalog",
                    sourceIdentifier: sourceID, holdOnly: holdOnly)
                try Task.checkCancellation()
                added.insert(item.id)
                onSelect(item)
            } catch {
                if !Task.isCancelled {
                    registrationMessage = ATHLTHCompetitionExerciseRegistrationError.message(for: error)
                    registrationFailed = true
                }
            }
        }
    }

    private func row(_ item: ATHLTHTournamentExerciseSearchResult) -> some View {
        let entry = item.isActivityTemplate ? nil : library.entry(withID: item.id)
        return HStack(spacing: 10) {
            Button {
                if entry != nil {
                    inspectedItem = item
                    showingExerciseDetails = true
                } else {
                    select(item)
                }
            } label: {
                HStack(spacing: 12) {
                    if let entry {
                        ExerciseArtwork(entry: entry, size: 56)
                            .equatable()
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: item.activity.symbol)
                            .font(.title3)
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                            .frame(width: 56, height: 56)
                            .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(displayName(item))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHArenaV3Style.ink)
                            .lineLimit(2)
                        Text(item.isActivityTemplate ? item.resultDescription :
                            item.activity.title)
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(entry == nil && !canSelect(item))
            .accessibilityHint(entry != nil ? ATHLTHLocalization.choose(english: "Open exercise details", norwegian: "Åpne øvelsesdetaljer") : ATHLTHLocalization.choose(english: "Choose exercise", norwegian: "Velg øvelse"))

            Button {
                select(item)
            } label: {
                Group {
                    if registering == item.id {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: isSelected(item) ? "checkmark.circle.fill" : "plus.circle")
                            .font(.title3)
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }
                }
                .frame(width: 44, height: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSelect(item))
            .accessibilityLabel(isSelected(item) ? ATHLTHLocalization.choose(english: "Already selected", norwegian: "Allerede valgt") : ATHLTHLocalization.choose(english: "Choose ", norwegian: "Velg ") + displayName(item))
        }
    }
}
