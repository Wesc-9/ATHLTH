import SwiftUI

/// Alternatives for one exercise in a live workout: the same movement first,
/// then others for the same muscles. Sets, reps and pauses are kept.
struct ATHLTHLiveExerciseSwapView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var library: ExerciseLibraryStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore

    let current: StrengthExerciseLog
    let onSelect: (ExerciseLibraryEntry) -> Bool

    private enum Equipment: Hashable { case all, other, bodyweight }

    @State private var similar: [ExerciseLibraryEntry] = []
    @State private var sameMuscles: [ExerciseLibraryEntry] = []
    @State private var everything: [ExerciseLibraryEntry] = []
    @State private var ownEquipment: Set<String> = []
    @State private var loaded = false
    @State private var equipment = Equipment.all
    @State private var searchText = ""
    @State private var changeFailed = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func keys(_ equipment: [String]) -> Set<String> {
        Set(equipment.map { ExerciseLibraryStore.browseEquipmentKey($0) })
    }

    private func matches(_ entry: ExerciseLibraryEntry) -> Bool {
        let gear = ExerciseLibraryStore.browseEquipment(entry)
        switch equipment {
        case .all: break
        case .other: if !ownEquipment.isDisjoint(with: keys(gear)) { return false }
        case .bodyweight: if !ExerciseLibraryStore.usesOnlyBodyweight(gear) { return false }
        }
        return searchText.isEmpty ||
            library.localizedExerciseName(entry).localizedCaseInsensitiveContains(searchText) ||
            entry.canonicalName.localizedCaseInsensitiveContains(searchText)
    }

    private func load() {
        let pending = current.sets.filter { !$0.isResolved }
        let excluded = ATHLTHCoachPreferences.excludedIDs(for: session.profile.userID)
        let liked = favorites.coachExerciseIDs(for: session.profile.userID)
        let entries = library.allExercises
        let original = entries.first { $0.id == current.exercise.libraryExerciseID } ?? entries.first {
            ATHLTHCoachStrengthComparableHistory.isSameExercise(current.exercise, $0.exercise.snapshot)
        }
        ownEquipment = keys(original.map { ExerciseLibraryStore.browseEquipment($0) } ?? current.exercise.equipment)
        let muscles = Set(current.exercise.primaryMuscles.map(ExerciseLibraryStore.canonicalMuscleFilter))

        let usable = entries.filter { entry in
            guard entry.id != original?.id, entry.canonicalName != current.exercise.name,
                  !excluded.contains(ATHLTHCoachPreferences.canonicalExerciseID(entry.id)) else { return false }
            let kind = entry.exercise.snapshot.defaultStrengthTargetKind
            return !pending.isEmpty && pending.allSatisfy { $0.resolvedTargetKind == kind }
        }
        let closest = original.map {
            ATHLTHExerciseAlternativePolicy.options(for: $0, in: usable, excludedIDs: excluded)
        } ?? []
        similar = Array(closest.prefix(12))
        let shown = Set(similar.map(\.id))

        var scored: [(entry: ExerciseLibraryEntry, score: Int)] = []
        for entry in usable where !shown.contains(entry.id) {
            guard ATHLTHUniversalCoachPolicy.suitableTraditionalStrength(entry, requestedGoal: "") else { continue }
            let groups = Set(entry.exercise.primaryMuscles.map(ExerciseLibraryStore.canonicalMuscleFilter))
            guard muscles.isEmpty || !muscles.isDisjoint(with: groups) else { continue }
            let score = original.map {
                ATHLTHUniversalCoachPolicy.substitutionScore(original: $0, candidate: entry, favoriteIDs: liked)
            } ?? 0
            scored.append((entry, score))
        }
        scored.sort { left, right in
            left.score == right.score ? left.entry.canonicalName < right.entry.canonicalName : left.score > right.score
        }
        sameMuscles = scored.map(\.entry)
        let listed = shown.union(sameMuscles.map(\.id))
        everything = usable.filter { !listed.contains($0.id) }
        loaded = true
    }

    var body: some View {
        let first = similar.filter(matches)
        let second = sameMuscles.filter(matches)
        let others = searchText.isEmpty ? [] : Array(everything.filter(matches).prefix(40))
        NavigationStack {
            List {
                Section {
                    Picker(tr("Equipment", "Utstyr"), selection: $equipment) {
                        Text(tr("All", "Alt")).tag(Equipment.all)
                        Text(tr("Other equipment", "Annet utstyr")).tag(Equipment.other)
                        Text(tr("No equipment", "Uten utstyr")).tag(Equipment.bodyweight)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("live-swap-equipment")
                } footer: {
                    Text(current.sets.contains(where: \.isResolved)
                         ? tr("The sets you have done stay. The new exercise takes over the rest.",
                              "Settene du har gjort, beholdes. Den nye øvelsen overtar resten.")
                         : tr("Sets, reps and pauses are kept. You choose the weight yourself.",
                              "Sett, reps og pauser beholdes. Vekten velger du selv."))
                }
                if !first.isEmpty {
                    Section(tr("Most alike", "Ligner mest")) { ForEach(first) { row($0) } }
                }
                if !second.isEmpty {
                    Section(tr("Same muscles", "Samme muskler")) { ForEach(second) { row($0) } }
                }
                if !others.isEmpty {
                    Section(tr("Other exercises", "Andre øvelser")) { ForEach(others) { row($0) } }
                }
                if loaded && first.isEmpty && second.isEmpty && others.isEmpty {
                    Text(tr("No matching exercises. Try All, or search for something else.",
                            "Ingen passende øvelser. Prøv «Alt», eller søk etter noe annet."))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            .overlay { if !loaded { ProgressView() } }
            .scrollContentBackground(.hidden)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .searchable(text: $searchText, prompt: tr("Search exercises", "Søk etter øvelser"))
            .navigationTitle(tr("Alternatives", "Alternativer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
            }
            .alert(tr("Cannot swap this exercise now", "Kan ikke bytte denne øvelsen nå"), isPresented: $changeFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(tr("Finish the set you are doing first.", "Avslutt settet du holder på med først."))
            }
        }
        .task {
            guard !loaded else { return }
            await Task.yield()
            load()
        }
    }

    private func row(_ entry: ExerciseLibraryEntry) -> some View {
        let gear = ExerciseLibraryStore.browseEquipment(entry).map { library.localizedEquipmentTitle($0) }.joined(separator: " + ")
        let muscles = ExerciseLibraryStore.muscleNames(entry.exercise.primaryMuscles, limit: 3)
        return Button {
            if onSelect(entry) { dismiss() } else { changeFailed = true }
        } label: {
            HStack(spacing: 12) {
                ExerciseArtwork(entry: entry, size: 52).equatable()
                VStack(alignment: .leading, spacing: 3) {
                    Text(library.localizedExerciseName(entry))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text([gear, muscles].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
