import SwiftUI

/// Shared scope selector for pace and heart rate. Every eligible index is
/// the original recipe index, never a filtered or expanded display index.
struct ATHLTHWorkoutPaceTargetPicker: View {
    let steps: [WorkoutTemplateBlock]
    let commonSeconds: Int
    let maximumBPM: Double?
    @Binding var scope: ATHLTHWorkoutPacePlan.Scope
    @Binding var selectedIndices: Set<Int>
    @Binding var individualPaces: [Int: Int]
    var isHeartRate: Bool = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var eligible: Set<Int> { Set(ATHLTHWorkoutPacePlan.eligibleIndices(in: steps)) }
    private var work: Set<Int> { Set(ATHLTHWorkoutPacePlan.suggestedWorkIndices(in: steps)) }
    private var isSelective: Bool { scope == .selectedSteps || scope == .individual }

    private var scopeSelection: Binding<ATHLTHWorkoutPacePlan.Scope> {
        Binding(get: { scope == .individual ? .selectedSteps : scope },
                set: { scope = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Apply target to", "Målet gjelder"))
                .font(.subheadline.weight(.semibold))
            Picker(tr("Target scope", "Målomfang"), selection: scopeSelection) {
                Text(tr("Whole workout", "Hele økten")).tag(ATHLTHWorkoutPacePlan.Scope.allWorkout)
                Text(tr("Main set", "Hoveddel")).tag(ATHLTHWorkoutPacePlan.Scope.allWork)
                Text(tr("Select steps", "Velg deler")).tag(ATHLTHWorkoutPacePlan.Scope.selectedSteps)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("athlth-pace-scope")

            if isSelective {
                HStack {
                    Text(tr("\(selectedIndices.intersection(eligible).count) selected",
                            "\(selectedIndices.intersection(eligible).count) valgt"))
                        .fontWeight(.semibold)
                    Spacer()
                    Button(tr("Main set", "Hoveddel")) { selectedIndices = work }
                    Button(tr("Select all", "Velg alle")) { selectedIndices = eligible }
                }
                .font(.caption)
                .tint(ATHLTHPlanDesign.accentInk)
                if !isHeartRate {
                    Toggle(tr("Individual pace per step", "Individuell fart per del"), isOn: Binding(
                        get: { scope == .individual },
                        set: { scope = $0 ? .individual : .selectedSteps }
                    ))
                    .font(.caption)
                    .tint(ATHLTHPlanDesign.accentInk)
                }
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(ATHLTHWorkoutPhaseOutline.sections(for: steps)) { section in
                        let indices = section.indices.filter { eligible.contains($0) }
                        if !indices.isEmpty {
                            HStack {
                                Text(phaseTitle(section.phase))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                Spacer()
                                Button {
                                    if Set(indices).isSubset(of: selectedIndices) {
                                        selectedIndices.subtract(indices)
                                    } else {
                                        selectedIndices.formUnion(indices)
                                    }
                                } label: {
                                    Image(systemName: Set(indices).isSubset(of: selectedIndices)
                                        ? "checkmark.circle.fill" : "circle")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .accessibilityLabel(tr("Select section", "Velg kategori") + " " + phaseTitle(section.phase))
                            }
                            .padding(.top, 3)
                            ForEach(indices, id: \.self) { index in stepRow(index) }
                        }
                    }
                }
            } else {
                Label(
                    tr("Target applies to \(scope == .allWorkout ? eligible.count : work.count) active steps.",
                       "Målet gjelder \(scope == .allWorkout ? eligible.count : work.count) aktive deløkter."),
                    systemImage: "checkmark.circle"
                )
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Label(tr("Active and passive recoveries keep their original targets.",
                     "Aktive og passive pauser beholder sine opprinnelige mål."),
                  systemImage: "lock")
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("athlth-pace-target-picker")
    }

    private func phaseTitle(_ phase: WorkoutPhaseKind) -> String {
        phase == .cooldown ? tr("Cool-down", "Avslutning") : phase.title
    }

    private func stepRow(_ index: Int) -> some View {
        let step = steps[index]
        let selected = selectedIndices.contains(index)
        return VStack(alignment: .leading, spacing: 7) {
            Button {
                if selected { selectedIndices.remove(index) }
                else { selectedIndices.insert(index) }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.secondaryInk)
                        .frame(width: 30, height: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHWorkoutNameSuggestion.cardioPhaseTitle(step) ?? step.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(2)
                        Text(step.targetText ?? phaseTitle(step.resolvedPhase))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer(minLength: 0)
                    Text("\(index + 1)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("athlth-pace-step-\(index)")

            if !isHeartRate && scope == .individual && selected {
                Stepper(value: Binding(
                    get: { individualPaces[index] ?? commonSeconds },
                    set: { individualPaces[index] = $0 }
                ), in: 120...959, step: 5) {
                    Text(String(format: "%d:%02d min/km",
                                (individualPaces[index] ?? commonSeconds) / 60,
                                (individualPaces[index] ?? commonSeconds) % 60))
                        .font(.caption.weight(.medium).monospacedDigit())
                }
                .tint(ATHLTHPlanDesign.accentInk)
                .padding(.leading, 39)
            }
        }
        .padding(9)
        .background(selected ? ATHLTHPlanDesign.selectedSurface : Color.white,
                    in: RoundedRectangle(cornerRadius: 12))
    }
}
