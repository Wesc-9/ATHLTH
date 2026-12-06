import SwiftUI

/// One exercise on the main timeline, with optional directly editable sets.
struct ATHLTHStrengthGroupRow: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Binding var block: WorkoutTemplateBlock
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onMoveBy: (Int) -> Void
    let onMoveToPhase: (WorkoutPhaseKind) -> Void
    let onReorderMove: (CGPoint) -> Void
    let onReorderEnd: () -> Void
    var position: Int = 1

    private var reorderGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.28)
            .sequenced(before: DragGesture(
                minimumDistance: 0,
                coordinateSpace: .named("athlthWorkoutStudio")
            ))
            .onChanged { phase in
                if case .second(true, let drag?) = phase {
                    onReorderMove(drag.location)
                }
            }
            .onEnded { _ in onReorderEnd() }
    }

    @State private var expanded = false
    @State private var editingSet: SetSelection?

    private struct SetSelection: Identifiable {
        let id: Int
    }
    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink }
    private var bronze: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var setCount: Int { min(max(block.setCount ?? 1, 1), 20) }

    private func target(at index: Int) -> ATHLTHStrengthSetTarget {
        guard let targets = block.individualSetTargets,
              targets.indices.contains(index) else {
            return ATHLTHStrengthSetTarget(
                repetitions: block.repetitions,
                weightKilograms: block.targetWeightKilograms
            )
        }
        return targets[index]
    }

    private func weight(at index: Int) -> Binding<Double> {
        Binding(
            get: { target(at: index).weightKilograms ?? block.targetWeightKilograms ?? 0 },
            set: { value in
                var targets = ATHLTHWorkoutSetExpansion.targets(for: block)
                guard targets.indices.contains(index) else { return }
                targets[index].weightKilograms = value
                block.individualSetTargets = targets
            }
        )
    }

    private func reps(at index: Int) -> Binding<Int> {
        Binding(
            get: { target(at: index).repetitions ?? block.repetitions ?? 10 },
            set: { value in
                var targets = ATHLTHWorkoutSetExpansion.targets(for: block)
                guard targets.indices.contains(index) else { return }
                targets[index].repetitions = value
                block.individualSetTargets = targets
            }
        )
    }

    private var recoverySeconds: TimeInterval {
        max(0, block.restBetweenSetsSeconds ?? 0)
    }

    private var isTimed: Bool { (block.durationSeconds ?? 0) > 0 }

    private func setSummary(at index: Int) -> String {
        let value = target(at: index)
        var parts: [String] = []
        if let seconds = block.durationSeconds, seconds > 0 {
            parts.append(ATHLTHWorkoutDurationEstimator.conciseDuration(seconds))
        } else if let repetitions = value.repetitions ?? block.repetitions {
            parts.append("\(repetitions) reps")
        }
        if let weight = value.weightKilograms ?? block.targetWeightKilograms {
            parts.append(weight.formatted(.number.precision(.fractionLength(0...1))) + " kg")
        }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }

    private func setRow(_ index: Int) -> some View {
        ATHLTHPlannedWorkoutStepRow(
            block: block,
            position: recoverySeconds > 0 ? index * 2 + 1 : index + 1,
            canMoveUp: false, canMoveDown: false,
            onEdit: { editingSet = SetSelection(id: index) },
            onDelete: {}, onMoveBy: { _ in }, onMoveToPhase: { _ in },
            onReorderMove: { _ in }, onReorderEnd: {},
            allowsStructuralEditing: false,
            titleOverride: ATHLTHWorkoutNameSuggestion.displayStepTitle(block) + " · \(index + 1)/\(setCount)",
            targetSummaryOverride: setSummary(at: index)
        )
    }

    private func restRow(after index: Int) -> some View {
        // A view-only projection. The actual recovery remains on the parent
        // exercise and is expanded by the existing workout execution engine.
        let rest = WorkoutTemplateBlock(
            sequence: index * 2 + 2, kind: .rest, title: tr("Rest", "Pause"),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: recoverySeconds, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .recovery
        )
        return ATHLTHPlannedWorkoutStepRow(
            block: rest, position: index * 2 + 2,
            canMoveUp: false, canMoveDown: false,
            onEdit: onEdit, onDelete: {}, onMoveBy: { _ in }, onMoveToPhase: { _ in },
            onReorderMove: { _ in }, onReorderEnd: {},
            allowsStructuralEditing: false
        )
    }

    private func setEditor(_ index: Int) -> some View {
        NavigationStack {
            Form {
                if isTimed, let seconds = block.durationSeconds {
                    LabeledContent(tr("Duration", "Varighet"),
                                   value: ATHLTHWorkoutDurationEstimator.conciseDuration(seconds))
                    Text(tr("Change the shared set duration in the exercise settings.",
                            "Endre felles varighet i øvelsesinnstillingene."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Stepper(value: reps(at: index), in: 1...300) {
                        Text("\(reps(at: index).wrappedValue) reps")
                    }
                }
                Stepper(value: weight(at: index), in: 0...500, step: 2.5) {
                    Text(weight(at: index).wrappedValue.formatted(.number.precision(.fractionLength(0...1))) + " kg")
                }
            }
            .navigationTitle(tr("Set", "Sett") + " \(index + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { editingSet = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ATHLTHPlannedWorkoutStepRow(
                block: block,
                position: position,
                canMoveUp: canMoveUp,
                canMoveDown: canMoveDown,
                onEdit: onEdit,
                onDelete: onDelete,
                onMoveBy: onMoveBy,
                onMoveToPhase: onMoveToPhase,
                onReorderMove: onReorderMove,
                onReorderEnd: onReorderEnd,
                targetSummaryOverride: "\(setCount) " + tr("sets", "sett") + " · " + setSummary(at: 0) +
                    (recoverySeconds > 0 ? " · " + ATHLTHWorkoutDurationEstimator.conciseDuration(recoverySeconds) + " " + tr("rest", "pause") : ""),
                setsExpanded: expanded,
                onToggleSets: {
                    withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
                }
            )

            if expanded {
                LazyVStack(spacing: 3) {
                    ForEach(0..<setCount, id: \.self) { index in
                        setRow(index)
                        if index < setCount - 1 && recoverySeconds > 0 {
                            restRow(after: index)
                        }
                    }
                }
                .padding(.leading, 24)
            }
        }
        .sheet(item: $editingSet) { selection in
            setEditor(selection.id)
        }
    }
}
