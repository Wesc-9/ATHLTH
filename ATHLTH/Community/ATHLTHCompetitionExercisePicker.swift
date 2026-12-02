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
    var onCustom: (() -> Void)? = nil
    let onSelect: (ATHLTHTournamentExerciseSearchResult) -> Void
    @State private var query = ""
    @State private var results: [ATHLTHTournamentExerciseSearchResult] = []
    @State private var added: Set<UUID> = []
    @State private var loading = true
    @State private var failure = false
    @State private var retry = 0
    @State private var filter: ATHLTHTournamentActivity?

    private var browseStrengthCatalog: Bool {
        templatesOnly == false && allowed == [.strength]
    }

    private func displayName(_ item: ATHLTHTournamentExerciseSearchResult) -> String {
        guard !item.isActivityTemplate, let entry = library.entry(withID: item.id) else {
            return item.name
        }
        return library.localizedExerciseName(entry)
    }

    private var visible: [ATHLTHTournamentExerciseSearchResult] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return results.filter {
            $0.activity.isAvailableForCreation && allowed.contains($0.activity) &&
            (filter == nil || $0.activity == filter) &&
            (templatesOnly == nil || $0.isActivityTemplate == templatesOnly) &&
            (!browseStrengthCatalog || clean.isEmpty ||
                $0.name.localizedCaseInsensitiveContains(clean) ||
                displayName($0).localizedCaseInsensitiveContains(clean))
        }.sorted { displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Treningsform", selection: $filter) {
                        Text("Alle grener").tag(nil as ATHLTHTournamentActivity?)
                        ForEach(ATHLTHTournamentActivity.allCases.filter { allowed.contains($0) && $0.isAvailableForCreation }) {
                            Text($0.title).tag(Optional($0))
                        }
                    }
                    if loading {
                        ProgressView("Henter bibliotek")
                    } else if failure {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Kunne ikke hente biblioteket.")
                            Button("Prøv igjen") { retry += 1 }
                        }
                    } else if visible.isEmpty {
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
                if !visible.filter(\.isActivityTemplate).isEmpty {
                    Section("Forhåndsdefinerte konkurranseøvelser og treningsøkter") {
                        ForEach(visible.filter(\.isActivityTemplate)) { item in row(item) }
                    }
                }
                if !visible.filter({ !$0.isActivityTemplate }).isEmpty {
                    Section("Øvelser") {
                        ForEach(visible.filter { !$0.isActivityTemplate }) { item in row(item) }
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
        }
    }

    private func row(_ item: ATHLTHTournamentExerciseSearchResult) -> some View {
        let alreadySelected = selected.contains(item.id) || added.contains(item.id)
        return Button {
            guard !alreadySelected, item.hasSupportedMetric, selected.union(added).count < selectionLimit else { return }
            added.insert(item.id)
            onSelect(item)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.activity.symbol)
                    .font(.title3)
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .frame(width: 36, height: 36)
                    .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(displayName(item)).font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    Text(item.isActivityTemplate ? item.resultDescription : item.activity.title).font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                Spacer()
                Image(systemName: alreadySelected ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .disabled(alreadySelected || !item.hasSupportedMetric || selected.union(added).count >= selectionLimit)
    }
}
