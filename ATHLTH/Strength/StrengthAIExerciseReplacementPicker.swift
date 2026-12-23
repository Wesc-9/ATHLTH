import SwiftUI

/// Replaces one suggested exercise without generating a new program.
/// The caller supplies the same pre-approved library candidate list that
/// is permitted to reach the AI service.
struct StrengthAIExerciseReplacementPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: ExerciseLibraryStore
    @State private var searchText = ""

    let choices: [ExerciseLibraryEntry]
    let onPick: (ExerciseLibraryEntry) -> Void

    private var filtered: [ExerciseLibraryEntry] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return choices }
        return choices.filter {
            $0.canonicalName.localizedCaseInsensitiveContains(searchText) ||
                $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        let results = filtered
        NavigationStack {
            Group {
                if results.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(
                            english: "No matching library exercises",
                            norwegian: "Ingen passende øvelser i biblioteket"
                        ),
                        systemImage: "dumbbell",
                        description: Text(ATHLTHLocalization.choose(
                            english: "Try another search or adjust your generation filters.",
                            norwegian: "Prøv et annet søk eller juster valgene for økten."
                        ))
                    )
                } else {
                    List(results) { entry in
                        Button {
                            onPick(entry)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                ExerciseArtwork(entry: entry, size: 48).equatable()
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(library.localizedExerciseName(entry))
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(entry.source == .custom
                                        ? ATHLTHLocalization.choose(
                                            english: "My exercise",
                                            norwegian: "Min øvelse"
                                        )
                                        : ATHLTHLocalization.choose(
                                            english: "ATHLTH library",
                                            norwegian: "ATHLTH-biblioteket"
                                        ))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "plus.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Replace exercise",
                norwegian: "Bytt øvelse"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: ATHLTHLocalization.choose(
                english: "Search eligible exercises",
                norwegian: "Søk i tilgjengelige øvelser"
            ))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct StudioAlternativePicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: ExerciseLibraryStore
    let original: String
    let choices: [ExerciseLibraryEntry]
    let reference: ExerciseLibraryEntry?
    private var originalGear: [String] { reference?.exercise.equipment ?? [] }

    private func sharedMuscles(_ entry: ExerciseLibraryEntry) -> [String] {
        let keys = Set((reference?.exercise.primaryMuscles ?? []).map(ATHLTHExerciseReferenceResolver.key))
        return entry.exercise.primaryMuscles.filter { keys.contains(ATHLTHExerciseReferenceResolver.key($0)) }
    }
    let onPick: (ExerciseLibraryEntry) -> Bool

    @State private var reason = ""
    @State private var gear = ""
    @State private var search = ""
    @State private var suggestions: [ExerciseLibraryEntry] = []
    @State private var request: UUID?
    @State private var stale = false

    private func equipment(_ items: [String]) -> String {
        items.map { item in
            switch item.lowercased() {
            case "dumbbell", "dumbbells", "dumbbell pair": return library.localizedEquipmentTitle("Dumbbells")
            default: return library.localizedEquipmentTitle(item)
            }
        }.sorted().joined(separator: " + ")
    }

    private var selectedGear: String {
        gear.isEmpty ? equipment(originalGear) : gear
    }

    private var candidates: [ExerciseLibraryEntry] {
        choices.filter {
            equipment($0.exercise.equipment) == selectedGear &&
            (search.isEmpty || library.localizedExerciseName($0).localizedCaseInsensitiveContains(search)
                || $0.canonicalName.localizedCaseInsensitiveContains(search))
        }
    }

    private func invalidate() {
        request = nil
        suggestions = []
    }

    private func rank() async {
        guard let token = request else { return }
        let matches = candidates.map { (entry: $0, overlap: sharedMuscles($0).count) }
        let pool = matches.sorted { $0.overlap > $1.overlap }.prefix(24).map({ $0.entry })
        let labels = pool.map { $0.canonicalName + " / " + $0.exercise.primaryMuscles.joined(separator: ", ") }
        let context = "Replace \(original) using \(selectedGear). Preference: \(reason.prefix(400))"
        let indices = try? await ATHLTHIntelligenceEngine.localPlanningOrder(options: labels, context: context)
        guard !Task.isCancelled, request == token else { return }
        let order = indices ?? []
        suggestions = (order + pool.indices.filter { !order.contains($0) }).prefix(3).map { pool[$0] }
        request = nil
    }

    private func row(_ entry: ExerciseLibraryEntry) -> some View {
        Button {
            if onPick(entry) { dismiss() } else { stale = true }
        } label: {
            HStack {
                ExerciseArtwork(entry: entry, size: 48).equatable()
                VStack(alignment: .leading) {
                    Text(library.localizedExerciseName(entry)).foregroundStyle(.primary)
                    Text(equipment(entry.exercise.equipment)).font(.caption).foregroundStyle(.secondary)
                    if let muscle = sharedMuscles(entry).first {
                        Text(ATHLTHLocalization.choose(english: "Shared main muscle · ", norwegian: "Felles hovedmuskel · ") + library.localizedBodyPartTitle(muscle))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var body: some View {
        let results = candidates
        let options = Set(choices.map { equipment($0.exercise.equipment) } + [equipment(originalGear)])
        NavigationStack {
            List {
                Section(original) {
                    Picker("Tilgjengelig utstyr", selection: Binding(get: { selectedGear }, set: { gear = $0 })) {
                        ForEach(options.sorted(), id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Hvorfor vil du bytte?", text: $reason, axis: .vertical)
                    Button("Foreslå alternativer") { request = UUID() }
                        .disabled(results.isEmpty || request != nil)
                    if request != nil { ProgressView() }
                    Text("Samme bevegelsesmønster og minst én felles hovedmuskel. Sett og repetisjoner beholdes. Velg vekt på nytt.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if stale { Text("Økten eller utvalget har endret seg. Åpne øvelsen på nytt.") }
                if !suggestions.isEmpty {
                    Section("Coach foreslår") { ForEach(suggestions) { row($0) } }
                }
                Section("Tilgjengelige øvelser") {
                    if results.isEmpty { Text("Ingen treff. Prøv et annet utstyr eller søk.") }
                    ForEach(results.filter { !suggestions.contains($0) }) { row($0) }
                }
            }
            .navigationTitle("Finn alternativ")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: ATHLTHLocalization.choose(english: "Search exercises", norwegian: "Søk etter øvelse"))
            .onChange(of: gear) { _, _ in invalidate() }
            .onChange(of: reason) { _, text in
                invalidate()
                let lower = text.lowercased()
                for marker in ["jeg har ", "har kun ", "har bare ", "bruk ", "i have ", "use "] {
                    guard let range = lower.range(of: marker) else { continue }
                    let available = lower[range.upperBound...]
                    if let match = options.sorted(by: { $0.count > $1.count }).first(where: {
                        !$0.isEmpty && available.hasPrefix($0.lowercased())
                    }) {
                        gear = match
                        break
                    }
                }
            }
            .onChange(of: search) { _, _ in invalidate() }
            .task(id: request) { await rank() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { dismiss() } } }
        }
    }
}
