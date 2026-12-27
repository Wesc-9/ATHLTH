import SwiftUI

/// The single place where sets, repetitions, load and rest are edited for an
/// exercise. The overview card above only reads the same recipe.
struct ATHLTHStrengthTargetsEditor: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var block: WorkoutTemplateBlock
    /// Sets, rest and timing belong to the full step editor.
    var showsStructure = false
    var usesResistanceLevel = false
    var isBodyweight = false

    private static let weightRange = 0.0...500.0
    private static let weightStep = 2.5

    // Held buttons repeat, so every action reads the live recipe instead of a
    // value captured when the row was drawn.
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var sets: Int { block.setCount ?? 1 }
    private var rest: Double { block.restBetweenSetsSeconds ?? 90 }
    private var isTimed: Bool { block.durationSeconds != nil }
    private var isStandalone: Bool { block.groupID == nil }
    private var customizesSets: Bool { block.individualSetTargets?.isEmpty == false }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsStructure && isStandalone {
                ATHLTHTargetControl(
                    title: tr("Sets", "Sett"), value: String(sets),
                    canDecrease: sets > 1, canIncrease: sets < 20,
                    onDecrease: { setSets(sets - 1) }, onIncrease: { setSets(sets + 1) }
                )
                Divider()
            }
            perSideToggle
            Divider()
            if !customizesSets {
                if !isTimed {
                    repetitionsControl
                    Divider()
                }
                if !usesResistanceLevel {
                    weightControl
                    Divider()
                }
            }
            if usesResistanceLevel {
                resistanceControl
                Divider()
            }
            if showsStructure && isStandalone && sets > 1 {
                restControl
                Divider()
            }
            if showsStructure {
                timedSection
                Divider()
            }
            if customizesSets { individualSets }
            if sets > 1 && isStandalone { customizeButton }
        }
    }

    private var perSideToggle: some View {
        Toggle(isOn: Binding(get: { block.isPerSide }, set: { block.isUnilateral = $0 })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ATHLTHOneSidedExercise.toggleTitle)
                if block.isPerSide {
                    Text(isTimed
                        ? tr("The time counts for each side.", "Tiden gjelder for hver side.")
                        : tr("The repetitions count for each side.", "Repetisjonene gjelder for hver side."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        }
        .tint(ATHLTHTrainDesign.bronze)
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .frame(minHeight: 52)
    }

    private var repetitionsControl: some View {
        let value = block.repetitions ?? 10
        return ATHLTHTargetControl(
            title: block.isPerSide
                ? tr("Reps per side", "Reps per side")
                : tr("Repetitions", "Repetisjoner"), value: String(value),
            canDecrease: value > 1, canIncrease: value < 300,
            onDecrease: { block.repetitions = max(1, (block.repetitions ?? 10) - 1) },
            onIncrease: { block.repetitions = min(300, (block.repetitions ?? 10) + 1) }
        )
    }

    private var weightControl: some View {
        let value = block.targetWeightKilograms ?? 0
        return ATHLTHTargetControl(
            title: isBodyweight ? tr("Added weight", "Ekstra vekt") : tr("Weight", "Vekt"),
            value: weightText(value),
            canDecrease: value > Self.weightRange.lowerBound,
            canIncrease: value < Self.weightRange.upperBound,
            onDecrease: { block.targetWeightKilograms = steppedWeight(block.targetWeightKilograms ?? 0, by: -Self.weightStep) },
            onIncrease: { block.targetWeightKilograms = steppedWeight(block.targetWeightKilograms ?? 0, by: Self.weightStep) }
        )
    }

    private var resistanceControl: some View {
        let value = block.targetResistanceLevel ?? 5
        return ATHLTHTargetControl(
            title: tr("Resistance", "Motstand"), value: "\(value)/10",
            canDecrease: value > 1, canIncrease: value < 10,
            onDecrease: { setResistance((block.targetResistanceLevel ?? 5) - 1) }, onIncrease: { setResistance((block.targetResistanceLevel ?? 5) + 1) }
        )
    }

    private var restControl: some View {
        ATHLTHTargetControl(
            title: tr("Rest between sets", "Pause mellom sett"),
            value: rest > 0 ? ATHLTHWorkoutDurationEstimator.conciseDuration(rest) : tr("None", "Ingen"),
            canDecrease: rest > 0, canIncrease: rest < 600,
            onDecrease: { block.restBetweenSetsSeconds = max(0, rest - 15) },
            onIncrease: { block.restBetweenSetsSeconds = min(600, rest + 15) }
        )
    }

    @ViewBuilder private var timedSection: some View {
        Toggle(tr("Timed exercise", "Tidsstyrt øvelse"),
               isOn: Binding(get: { isTimed }, set: { setTimed($0) }))
            .tint(ATHLTHTrainDesign.bronze)
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .frame(minHeight: 52)
        if isTimed {
            ATHLTHPlannedDurationEditor(durationSeconds: $block.durationSeconds)
                .padding(.bottom, 14)
        }
    }

    private var customizeButton: some View {
        Button {
            block.individualSetTargets = block.individualSetTargets == nil
                ? ATHLTHWorkoutSetExpansion.targets(for: block) : nil
        } label: {
            Label(block.individualSetTargets == nil
                    ? tr("Customize each set", "Tilpass hvert sett")
                    : tr("Use same targets for all sets", "Bruk samme mål for alle sett"),
                  systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var individualSets: some View {
        VStack(spacing: 8) {
            ForEach(Array((block.individualSetTargets ?? []).indices), id: \.self) { index in
                individualSet(index)
            }
        }
        .padding(.top, 14)
    }

    private func individualSet(_ index: Int) -> some View {
        let name = tr("Set", "Sett") + " \(index + 1)"
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
        return VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .padding(.leading, 6)
            layout {
                if !isTimed { individualRepetitions(index, name: name) }
                if !usesResistanceLevel { individualWeight(index, name: name) }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(ATHLTHPlanDesign.selectedSurface.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
    }

    private func individualRepetitions(_ index: Int, name: String) -> some View {
        let value = repetitions(index)
        return ATHLTHTargetControl(
            title: tr("Reps", "Reps"), value: String(value), compact: true, accessibilityPrefix: name,
            canDecrease: value > 1, canIncrease: value < 300,
            onDecrease: { updateTarget(index) { $0.repetitions = max(1, repetitions(index) - 1) } },
            onIncrease: { updateTarget(index) { $0.repetitions = min(300, repetitions(index) + 1) } }
        )
    }

    private func individualWeight(_ index: Int, name: String) -> some View {
        let value = weight(index)
        return ATHLTHTargetControl(
            title: isBodyweight ? tr("Added weight", "Ekstra vekt") : tr("Weight", "Vekt"),
            value: weightText(value), compact: true, accessibilityPrefix: name,
            canDecrease: value > Self.weightRange.lowerBound,
            canIncrease: value < Self.weightRange.upperBound,
            onDecrease: { updateTarget(index) { $0.weightKilograms = steppedWeight(weight(index), by: -Self.weightStep) } },
            onIncrease: { updateTarget(index) { $0.weightKilograms = steppedWeight(weight(index), by: Self.weightStep) } }
        )
    }

    private func weightText(_ value: Double) -> String {
        guard value > 0 else { return isBodyweight ? tr("None", "Ingen") : tr("Not set", "Ikke satt") }
        let locale = Locale(identifier: ATHLTHLocalization.isNorwegian ? "nb_NO" : "en_GB")
        return value.formatted(.number.precision(.fractionLength(0...2)).locale(locale)) + " kg"
    }

    private func steppedWeight(_ value: Double, by step: Double) -> Double {
        min(max(value + step, Self.weightRange.lowerBound), Self.weightRange.upperBound)
    }

    private func target(_ index: Int) -> ATHLTHStrengthSetTarget? {
        guard let targets = block.individualSetTargets, targets.indices.contains(index) else { return nil }
        return targets[index]
    }

    private func repetitions(_ index: Int) -> Int {
        target(index)?.repetitions ?? block.repetitions ?? 10
    }

    private func weight(_ index: Int) -> Double {
        target(index)?.weightKilograms ?? block.targetWeightKilograms ?? 0
    }

    private func updateTarget(_ index: Int, _ change: (inout ATHLTHStrengthSetTarget) -> Void) {
        guard var targets = block.individualSetTargets, targets.indices.contains(index) else { return }
        change(&targets[index])
        block.individualSetTargets = targets
    }

    private func setSets(_ count: Int) {
        block.setCount = min(max(count, 1), 20)
        if block.individualSetTargets != nil {
            block.individualSetTargets = ATHLTHWorkoutSetExpansion.targets(for: block)
        }
    }

    private func setResistance(_ level: Int) {
        block.targetResistanceLevel = min(max(level, 1), 10)
        block.targetWeightKilograms = nil
    }

    private func setTimed(_ active: Bool) {
        let suggested = ATHLTHPlankDefaults.duration(name: block.title, slug: block.exerciseSlug) ?? 60
        block.durationSeconds = active ? Double(suggested) : nil
        block.repetitions = active ? nil : (block.repetitions ?? 10)
        guard var targets = block.individualSetTargets else { return }
        for index in targets.indices {
            targets[index].repetitions = active ? nil : (targets[index].repetitions ?? 10)
        }
        block.individualSetTargets = targets
    }
}
