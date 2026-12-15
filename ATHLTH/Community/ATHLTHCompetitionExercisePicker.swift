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
    @State private var inspectedItem: ATHLTHTournamentExerciseSearchResult?
    @State private var showingExerciseDetails = false

    private var browseStrengthCatalog: Bool {
        templatesOnly == false && allowed.contains(.strength)
    }

    @MainActor
    static func strengthEntries(in library: ExerciseLibraryStore, query: String) -> [ExerciseLibraryEntry] {
        library.search(query: query).filter { entry in
            (entry.source == .athlthCatalog || entry.source == .repDB) &&
            ATHLTHFreeStrengthLibraryPresentation.includesInExerciseResults(
                sourceIdentifier: entry.sourceIdentifier) &&
            ATHLTHExerciseBrowseActivity.single(name: entry.name,
                category: entry.category, bodyPart: entry.bodyPart) == .strength
        }
    }

    private func displayName(_ item: ATHLTHTournamentExerciseSearchResult) -> String {
        guard !item.isActivityTemplate, let entry = library.entry(withID: item.id) else {
            return item.name
        }
        return library.localizedExerciseName(entry)
    }

    private var visible: [ATHLTHTournamentExerciseSearchResult] {
        if browseStrengthCatalog {
            guard filter == nil || filter == .strength else { return [] }
            // Use exactly the same public, deduplicated, localized catalog
            // and search index as the Exercises library. No server page cap.
            return Self.strengthEntries(in: library, query: query).map { entry in
                ATHLTHTournamentExerciseSearchResult(id: entry.id, name: entry.name,
                    isActivityTemplate: false,
                    metric: entry.exercise.snapshot.defaultStrengthTargetKind == .time ? "time" : "repetitions")
            }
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
                    if !browseStrengthCatalog {
                    Picker("Treningsform", selection: $filter) {
                        Text("Alle grener").tag(nil as ATHLTHTournamentActivity?)
                        ForEach(ATHLTHTournamentActivity.allCases.filter { allowed.contains($0) && $0.isAvailableForCreation }) {
                            Text($0.title).tag(Optional($0))
                        }
                    }
                    }
                    if browseStrengthCatalog {
                        Text("\(displayed.count) øvelser")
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
                            ? "Ingen konkurransegodkjente øvelser er tilgjengelige."
                            : (!browseStrengthCatalog && query.count == 1
                                ? "Skriv minst to tegn." : "Ingen treff. Prøv et annet søk."))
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
                            Link("Exercise data by RepDB (repdb.co)", destination: URL(string: "https://repdb.co")!)
                                .font(.caption)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, prompt: "Søk etter øvelse eller treningsøkt")
            .navigationTitle(templatesOnly == true ? "Forhåndsdefinerte" : templatesOnly == false ? "Bibliotekøvelser" : "Legg til")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ferdig") { dismiss() }.fontWeight(.semibold)
                }
            }
            .task(id: (browseStrengthCatalog ? "" : query) + "|" + (filter?.rawValue ?? "all") + "|" + String(retry)) {
                loading = true
                failure = false
                results = []
                if browseStrengthCatalog {
                    if library.repDBExercises.isEmpty { await library.refresh(force: retry > 0) }
                    guard !Task.isCancelled else { return }
                    failure = library.repDBExercises.isEmpty && library.errorMessage != nil
                    loading = false
                    return
                }
                do {
                    if !browseStrengthCatalog && !query.isEmpty { try await Task.sleep(for: .milliseconds(300)) }
                    let activities = (filter.map { [$0] } ?? Array(allowed)).filter(\.isAvailableForCreation)
                    let fetched = try await ATHLTHTournamentLobbyCloudService()
                        .searchCompetitionExercises(browseStrengthCatalog ? "" : query, allowed: activities, browse: true, templatesOnly: templatesOnly)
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
                        selectionTitle: isSelected(item) ? "Allerede valgt" : "Velg øvelse",
                        onSelect: { _ in select(item) },
                        selectionDisabled: !canSelect(item)
                    )
                }
            }
        }
        .onDisappear { registrationTask?.cancel() }
        .alert("Kunne ikke legge til øvelsen", isPresented: $registrationFailed) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Kontroller internettilkoblingen og prøv igjen. Øvelsen må bekreftes av konkurranseserveren.")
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
        !isSelected(item) && item.hasSupportedMetric &&
        (!browseStrengthCatalog || item.metric != "time" || canDraftHold(item)) &&
        registering == nil && selected.union(added).count < selectionLimit
    }

    private func select(_ item: ATHLTHTournamentExerciseSearchResult) {
        guard canSelect(item) else { return }
        guard browseStrengthCatalog else {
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
                if !Task.isCancelled { registrationFailed = true }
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
                                ? (canDraftHold(item) ? "Lengst holdetid" : "Tidsbasert · resultatmåling ikke tilgjengelig ennå")
                                : item.activity.title)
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
            .accessibilityHint(entry != nil ? "Åpne øvelsesdetaljer" : "Velg øvelse")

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
            .accessibilityLabel(isSelected(item) ? "Allerede valgt" : "Velg " + displayName(item))
        }
    }
}
