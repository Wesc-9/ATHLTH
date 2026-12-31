import SwiftUI

/// What the week plan can add to a day. The raw values are stored in drafts.
enum ATHLTHAdvancedPlanAddKind: String, CaseIterable {
    case exercise, workout, stretching
}

/// The shared exercise library, opened straight from a day in the plan. A
/// strength exercise gets its sets and rest before it is added; a run or a
/// ready-made interval is added as it is.
struct ATHLTHPlanExerciseLibraryPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var configuring: ExerciseLibraryEntry?
    @State private var didAdd = false
    let phase: WorkoutPhaseKind
    @State private var added: [UUID: Int] = [:]
    /// True when the athlete wants to choose another exercise right away.
    let onAdd: ([WorkoutTemplateBlock], Bool) -> Void

    private var addedCount: Int { added.values.reduce(0, +) }

    var body: some View {
        NavigationStack {
            ExerciseLibraryView(
                insertionPhase: phase,
                onSelectCompound: { recipe in
                    add(ATHLTHIntervalRecipeEditing.forEditing(recipe))
                },
                selectionTitle: ATHLTHLocalization.choose(english: "Add exercise", norwegian: "Legg til øvelse"),
                selectedExerciseCounts: added,
                selectionActionTitle: ATHLTHLocalization.choose(english: "Add to workout", norwegian: "Legg til i økten"),
                onSelect: { entry in choose(entry) }
            )
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if addedCount > 0 { ATHLTHExercisesAddedBar(count: addedCount) { dismiss() } }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { dismiss() }
                        .accessibilityIdentifier("plan-exercise-library-close")
                }
            }
        }
        .presentationDetents([.large])
        .sheet(item: $configuring) { entry in
            NavigationStack {
                ATHLTHAdvancedExerciseConfigurationView(
                    entry: entry, phase: phase,
                    onAdd: { blocks in add(measured(blocks, entry)) },
                    onAddMore: { blocks in
                        // The page closes at once, so a second tap finds nothing to add.
                        guard !didAdd, configuring != nil else { return }
                        configuring = nil
                        added[entry.id, default: 0] += 1
                        onAdd(measured(blocks, entry), true)
                    }
                )
            }
            .presentationDetents([.large])
        }
    }

    private func measured(_ blocks: [WorkoutTemplateBlock], _ entry: ExerciseLibraryEntry) -> [WorkoutTemplateBlock] {
        blocks.map { block in
            guard block.kind == .exercise else { return block }
            var result = block
            result.assessmentMethod = ATHLTHAssessmentMethod.normalized(entry.exercise.assessmentMethod, for: block)
            return result
        }
    }

    private func choose(_ entry: ExerciseLibraryEntry) {
        let block = ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: phase)
        if block.kind == .exercise { configuring = entry } else { add([block]) }
    }

    /// A second tap while the page closes must not add it twice.
    private func add(_ blocks: [WorkoutTemplateBlock]) {
        guard !didAdd, !blocks.isEmpty else { return }
        didAdd = true
        onAdd(blocks, false)
    }
}

/// Under an exercise list that stays open: how many were added, and the way out.
struct ATHLTHExercisesAddedBar: View {
    let count: Int
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(count == 1
                 ? ATHLTHLocalization.choose(english: "1 exercise added", norwegian: "1 øvelse lagt til")
                 : ATHLTHLocalization.choose(english: "\(count) exercises added", norwegian: "\(count) øvelser lagt til"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.ink)
            Spacer(minLength: 0)
            Button(action: onDone) {
                Text(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .background(ATHLTHTrainDesign.bronze, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("plan-exercise-library-done")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(ATHLTHTrainDesign.canvas)
        .sensoryFeedback(.success, trigger: count)
    }
}

/// Real per-exercise configuration, not a static detail card.
/// The returned WorkoutTemplateBlock is persisted in the planned day's recipe.
struct ATHLTHAdvancedExerciseConfigurationView: View {
    @EnvironmentObject private var library: ExerciseLibraryStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @Environment(\.dismiss) private var dismiss
    let entry: ExerciseLibraryEntry
    let phase: WorkoutPhaseKind
    let onAdd: ([WorkoutTemplateBlock]) -> Void
    let onAddMore: ([WorkoutTemplateBlock]) -> Void
    private struct EditableSet: Identifiable {
        let id = UUID()
        var weight: Double = 0
        var repetitions: Int = 10
    }
    @State private var exerciseSets: [EditableSet] = Array(repeating: EditableSet(), count: 4).map { _ in EditableSet() }
    @State private var restSeconds = 120
    @State private var notes = ""
    @State private var timedOverride: Bool?
    @State private var holdSeconds = ATHLTHPlankDefaults.seconds

    private var isTimed: Bool {
        timedOverride ?? (ATHLTHPlankDefaults.duration(name: entry.name, slug: entry.sourceIdentifier) != nil)
    }
    private let gold = ATHLTHTrainDesign.bronze
    private let secondary = ATHLTHTrainDesign.secondary

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ExerciseArtwork(entry: entry, size: 370)
                    .frame(maxWidth: .infinity)
                    .frame(height: 190)
                    .clipped()
                HStack(spacing: 10) {
                    ExerciseArtwork(entry: entry, size: 51)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(library.localizedExerciseName(entry))
                            .font(.system(size: 19, weight: .semibold, design: .serif))
                        Text([entry.bodyPart.map(library.localizedBodyPartTitle),
                              entry.exercise.equipment.first.map(library.localizedEquipmentTitle)]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(secondary)
                    }
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Label(tr("Change exercise", "Bytt øvelse"),
                              systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(gold)
                            .padding(.horizontal, 9)
                            .frame(minHeight: 32)
                            .background(ATHLTHTrainDesign.paleGold.opacity(0.55),
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Divider()
                Toggle(tr("Timed exercise", "Tidsstyrt øvelse"), isOn: Binding(
                    get: { isTimed }, set: { timedOverride = $0 }
                ))
                .tint(gold)
                if isTimed {
                    Stepper(value: $holdSeconds, in: 5...600, step: 5) {
                        Text(tr("Duration per set", "Tid per sett") + ": \(holdSeconds) " + tr("sec", "sek"))
                    }
                }
                Text(isTimed ? tr("Sets", "Sett") : tr("Sets and reps", "Sett og reps"))
                    .font(.headline)
                ForEach(exerciseSets.indices, id: \.self) { index in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.semibold))
                            .frame(width: 25, height: 31)
                            .background(ATHLTHTrainDesign.paleGold, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Weight (kg)", "Vekt (kg)"))
                                .font(.system(size: 10)).minimumScaleFactor(0.8).foregroundStyle(secondary)
                            TextField("0", value: $exerciseSets[index].weight, format: .number)
                                .keyboardType(.decimalPad)
                                .textFieldStyle(.roundedBorder)
                        }
                        if !isTimed {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr("Reps", "Reps"))
                                    .font(.system(size: 10)).minimumScaleFactor(0.8).foregroundStyle(secondary)
                                TextField("10", value: $exerciseSets[index].repetitions,
                                          format: .number)
                                    .keyboardType(.numberPad)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                        Button {
                            guard exerciseSets.count > 1 else { return }
                            exerciseSets.remove(at: index)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption).foregroundStyle(secondary)
                                .frame(width: 28, height: 42)
                        }
                        .accessibilityLabel(tr("Remove set", "Fjern sett"))
                    }
                    .frame(minHeight: 48)
                }
                Button {
                    guard exerciseSets.count < 20 else { return }
                    if let last = exerciseSets.last {
                        exerciseSets.append(EditableSet(weight: last.weight,
                                                        repetitions: last.repetitions))
                    }
                } label: {
                    Label(tr("Add set", "Legg til sett"), systemImage: "plus")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(gold)
                        .frame(maxWidth: .infinity, minHeight: 35)
                        .background(ATHLTHTrainDesign.paleGold.opacity(0.45),
                                    in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                Divider()
                Stepper(value: $restSeconds, in: 0...600, step: 15) {
                    Label(tr("Rest", "Hviletid") + ": \(restSeconds) sek",
                          systemImage: "timer")
                }
                Text(tr("Notes (optional)", "Notater (valgfritt)"))
                    .font(.subheadline.weight(.medium))
                TextField(tr("Add notes", "Legg til notater"), text: $notes, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(16)
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(tr("Add exercise", "Legg til øvelse"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    favorites.toggle(.exercise, itemID: entry.id.uuidString,
                        title: library.localizedExerciseName(entry))
                } label: {
                    Image(systemName: favorites.isFavorite(.exercise,
                          itemID: entry.id.uuidString) ? "heart.fill" : "heart")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Button { submit(onAdd) } label: {
                    Label(tr("Add exercise", "Legg til øvelse"), systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 49)
                        .background(gold, in: RoundedRectangle(cornerRadius: 17))
                }
                Button { submit(onAddMore) } label: {
                    Text(tr("Add and choose more", "Legg til og velg flere"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(gold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHTrainDesign.paleGold.opacity(0.55), in: RoundedRectangle(cornerRadius: 17))
                }
                .accessibilityIdentifier("plan-exercise-add-more")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(ATHLTHTrainDesign.canvas)
        }
    }

    private func submit(_ deliver: ([WorkoutTemplateBlock]) -> Void) {
        guard !exerciseSets.isEmpty else { return }
        let rows = exerciseSets.map {
            (reps: max(1, min($0.repetitions, 100)),
             weight: $0.weight.isFinite && $0.weight > 0 ? $0.weight : nil)
        }
        let timed = isTimed
        let duration: Double? = timed ? Double(holdSeconds) : nil
        let uniform = rows.allSatisfy {
            (timed || $0.reps == rows[0].reps) && $0.weight == rows[0].weight
        }
        // Snapshot actor-bound view/state values before entering the
        // synchronous local builder (Swift 6 concurrency safety).
        let localizedName = library.localizedExerciseName(entry)
        let sourceIdentifier = entry.sourceIdentifier
        let exerciseID = entry.id
        let configuredPhase = phase
        let savedNotes: String? = notes.isEmpty ? nil : notes
        let shareableSnapshot = entry.source == .custom &&
            entry.exercise.isVisibleOutsideOwnerLibrary
            ? ATHLTHExerciseReferenceResolver.shareableSnapshot(entry.exercise)
            : nil
        let payload: [WorkoutTemplateBlock] = {
            func block(_ row: (reps: Int, weight: Double?), index: Int) -> WorkoutTemplateBlock {
                var value = WorkoutTemplateBlock(
                    sequence: index, kind: .exercise,
                    title: localizedName,
                    exerciseSlug: sourceIdentifier,
                    distanceMeters: nil, repetitions: timed ? nil : row.reps,
                    durationSeconds: duration,
                    targetWeightKilograms: row.weight,
                    loadNote: nil, notes: savedNotes,
                    phase: configuredPhase
                )
                value.exerciseID = exerciseID
                value.exerciseSnapshot = shareableSnapshot
                return value
            }
            if uniform {
                var one = block(rows[0], index: 1)
                one.setCount = rows.count
                one.restBetweenSetsSeconds = Double(restSeconds)
                return [one]
            }
            var all: [WorkoutTemplateBlock] = []
            for index in rows.indices {
                var set = block(rows[index], index: all.count + 1)
                set.setCount = 1
                all.append(set)
                if index < rows.count - 1 && restSeconds > 0 {
                    all.append(WorkoutTemplateBlock(
                        sequence: all.count + 1, kind: .rest,
                        title: tr("Between sets", "Mellom sett"),
                        exerciseSlug: nil, distanceMeters: nil,
                        repetitions: nil, durationSeconds: Double(restSeconds),
                        targetWeightKilograms: nil, loadNote: nil,
                        notes: nil, phase: .recovery
                    ))
                }
            }
            return all
        }()
        deliver(payload)
    }
}
