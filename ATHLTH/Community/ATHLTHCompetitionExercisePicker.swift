import SwiftUI

/// Only server-supported exercise and activity-template IDs can enter a
/// competition. No fictitious IDs or local workout copies are created.
struct ATHLTHCompetitionExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: ExerciseLibraryStore
    let allowed: Set<ATHLTHTournamentActivity>
    let selected: Set<UUID>
    var templatesOnly: Bool? = nil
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

    private var browseStrengthCatalog: Bool {
        templatesOnly == false && allowed.contains(.strength)
    }

    private var browseLocalCatalog: Bool {
        browseStrengthCatalog || (templatesOnly == false && onLibraryCardio != nil)
    }

    private static let excludedNativeSlugs: Set<String> = [
        "athlth-native-test-bodyweight-squat", "athlth-native-single-leg-balance"
    ]

    @MainActor
    private func cardioSelections() -> [(ATHLTHTournamentExerciseSearchResult, ATHLTHCardioChoice)] {
        guard onLibraryCardio != nil else { return [] }
        let matching = Set(library.search(query: query).map(\.id))
        let entries = library.selectableExercises
        return [ATHLTHTournamentActivity.walking, .running].filter { allowed.contains($0) }.flatMap { activity in
            ATHLTHCardioChoice.allCases.compactMap { choice in
                guard let entry = choice.libraryEntry(walking: activity == .walking, entries: entries),
                      matching.contains(entry.id) else { return nil }
                return (ATHLTHTournamentExerciseSearchResult(id: entry.id,
                    name: choice.title(walking: activity == .walking), isActivityTemplate: false,
                    metric: "cardioChoice", activity: activity), choice)
            }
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

    private func displayName(_ item: ATHLTHTournamentExerciseSearchResult) -> String {
        guard !item.isActivityTemplate, !isLibraryCardio(item),
              let entry = library.entry(withID: item.id) else {
            return item.name
        }
        return library.localizedExerciseName(entry)
    }

    private var visible: [ATHLTHTournamentExerciseSearchResult] {
        if browseLocalCatalog {
            let strength = browseStrengthCatalog && (filter == nil || filter == .strength)
                ? Self.strengthEntries(in: library, query: query).map { entry in
                    ATHLTHTournamentExerciseSearchResult(id: entry.id, name: entry.name,
                        isActivityTemplate: false,
                        metric: entry.exercise.snapshot.defaultStrengthTargetKind == .time ? "time" : "repetitions")
                } : []
            let cardio = cardioSelections().map { $0.0 }.filter { filter == nil || filter == $0.activity }
            var seen = Set<UUID>()
            return (cardio + strength).filter { seen.insert($0.id).inserted }
                .sorted { displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending }
        }
        return results.filter {
            $0.activity.isAvailableForCreation && allowed.contains($0.activity) &&
            (filter == nil || $0.activity == filter) &&
            (templatesOnly == nil || $0.isActivityTemplate == templatesOnly)
        }.sorted { displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            let displayed = visible
            List {
                Section {
                    Picker("Treningsform", selection: $filter) {
                        Text("Alle grener").tag(nil as ATHLTHTournamentActivity?)
                        ForEach(ATHLTHTournamentActivity.allCases.filter { allowed.contains($0) && $0.isAvailableForCreation }) {
                            Text($0.title).tag(Optional($0))
                        }
                    }
                    if browseLocalCatalog {
                        Text(ATHLTHLocalization.choose(english: "\(displayed.count) exercises", norwegian: "\(displayed.count) øvelser"))
                            .font(.caption).foregroundStyle(.secondary)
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
                            : (!browseLocalCatalog && query.count == 1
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
                    } footer: {
                        if browseStrengthCatalog {
                            Link(ATHLTHLocalization.choose(english: "Exercise data by RepDB (repdb.co)", norwegian: "Øvelsesdata fra RepDB (repdb.co)"), destination: URL(string: "https://repdb.co")!)
                                .font(.caption)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, prompt: ATHLTHLocalization.choose(english: "Search for an exercise or workout", norwegian: "Søk etter øvelse eller treningsøkt"))
            .navigationTitle(templatesOnly == true ? ATHLTHLocalization.choose(english: "Presets", norwegian: "Forhåndsdefinerte") : templatesOnly == false ? ATHLTHLocalization.choose(english: "Library exercises", norwegian: "Bibliotekøvelser") : ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ferdig") { dismiss() }.fontWeight(.semibold)
                }
            }
            .task(id: (browseLocalCatalog ? "" : query) + "|" + (filter?.rawValue ?? "all") + "|" + String(retry)) {
                loading = true
                failure = false
                results = []
                if browseLocalCatalog {
                    if library.repDBExercises.isEmpty { await library.refresh(force: retry > 0) }
                    guard !Task.isCancelled else { return }
                    failure = library.repDBExercises.isEmpty && library.errorMessage != nil
                    loading = false
                    return
                }
                do {
                    if !browseLocalCatalog && !query.isEmpty { try await Task.sleep(for: .milliseconds(300)) }
                    let activities = (filter.map { [$0] } ?? Array(allowed)).filter(\.isAvailableForCreation)
                    let fetched = try await ATHLTHTournamentLobbyCloudService()
                        .searchCompetitionExercises(browseLocalCatalog ? "" : query, allowed: activities, browse: true, templatesOnly: templatesOnly)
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
        .onDisappear { registrationTask?.cancel() }
        .alert(ATHLTHLocalization.choose(english: "Could not add the exercise", norwegian: "Kunne ikke legge til øvelsen"), isPresented: $registrationFailed) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(registrationMessage)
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
            guard let choice = cardioSelections().first(where: { $0.0.id == item.id })?.1 else { return }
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
                            browseStrengthCatalog && item.metric == "time"
                                ? (canDraftHold(item) ? ATHLTHLocalization.choose(english: "Longest hold", norwegian: "Lengst holdetid") : ATHLTHLocalization.choose(english: "Time-based · result measurement not available yet", norwegian: "Tidsbasert · resultatmåling ikke tilgjengelig ennå"))
                                : isLibraryCardio(item) ? item.name : item.activity.title)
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
                        Image(systemName: isSelected(item) ? "checkmark.circle.fill" :
                            browseStrengthCatalog && item.metric == "time" && !canDraftHold(item) ? "clock" : "plus.circle")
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
