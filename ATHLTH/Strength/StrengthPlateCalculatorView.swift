import SwiftUI

/// The set the calculator was opened for. A set that is finished on the
/// watch in the meantime must never be changed from here.
struct StrengthPlateCalculatorTarget: Identifiable, Equatable {
    let exerciseID: UUID
    let setID: UUID
    let exerciseName: String
    let totalKilograms: Double
    let barKilograms: Double
    var id: UUID { setID }
}

/// One line under the weight field: what to put on each side of the bar.
struct StrengthPlatesPerSideButton: View {
    let totalKilograms: Double
    let barKilograms: Double
    let availablePlates: Set<Double>
    let action: () -> Void

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var plates: String {
        guard let load = StrengthPlateLoading.load(
            totalKilograms: totalKilograms, barKilograms: barKilograms,
            available: availablePlates
        ) else { return tr("Lighter than the bar", "Lettere enn stangen") }
        if !load.isExact { return tr("See plates", "Se skiver") }
        if load.isBarOnly { return tr("Bar only", "Bare stangen") }
        return tr("Each side ", "Hver side ") + StrengthPlateLoading.perSideText(load.stacks)
    }

    var body: some View {
        let total = StrengthPlateLoading.kilogramsText(totalKilograms) + " kg"
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "dumbbell")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(plates)
                    .fontWeight(.semibold)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(tr("\(total) in all", "\(total) totalt"))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .font(.caption)
            .monospacedDigit()
            .padding(.horizontal, 11)
            .frame(minHeight: 38)
            .background(
                ATHLTHPlanDesign.selectedSurface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(tr(
            "\(plates). Total with bar \(total)", "\(plates). Totalt med stang \(total)"
        ))
        .accessibilityHint(tr("Opens the plate calculator", "Åpner skivekalkulatoren"))
        .accessibilityIdentifier("athlth-strength-plates-per-side")
    }
}

/// Shows the loaded bar and lets the athlete choose bar, weight and the
/// plates the gym has. Nothing in the workout changes before "Use".
struct StrengthPlateCalculatorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let target: StrengthPlateCalculatorTarget
    let onPlatesChange: (Set<Double>) -> Void
    /// Total and bar. False when the set is no longer the current one.
    let onUse: (Double, Double) -> Bool

    @State private var total: Double
    @State private var bar: Double
    @State private var plates: Set<Double>
    @State private var setIsGone = false

    init(
        target: StrengthPlateCalculatorTarget,
        availablePlates: Set<Double>,
        onPlatesChange: @escaping (Set<Double>) -> Void,
        onUse: @escaping (Double, Double) -> Bool
    ) {
        self.target = target
        self.onPlatesChange = onPlatesChange
        self.onUse = onUse
        _total = State(initialValue: max(target.totalKilograms, 0))
        _bar = State(initialValue: target.barKilograms)
        _plates = State(initialValue: availablePlates)
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func kg(_ value: Double) -> String {
        StrengthPlateLoading.kilogramsText(value) + " kg"
    }

    private var load: StrengthPlateLoading.Load? {
        StrengthPlateLoading.load(
            totalKilograms: total, barKilograms: bar, available: plates
        )
    }

    var body: some View {
        let load = self.load
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text(target.exerciseName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)

                    weightControl

                    VStack(spacing: 14) {
                        StrengthLoadedBarView(stacks: load?.stacks ?? [])
                            .frame(height: 122)
                            .accessibilityHidden(true)
                        result(load)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 18)
                    .frame(maxWidth: .infinity)
                    .background(
                        ATHLTHPlanDesign.surface,
                        in: RoundedRectangle(cornerRadius: 23, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 23, style: .continuous)
                            .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.7), lineWidth: 0.8)
                    }

                    barPicker
                    platePicker
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { useButton(load) }
            .navigationTitle(tr("Plate calculator", "Skivekalkulator"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var weightControl: some View {
        HStack(spacing: 10) {
            stepButton("minus", tr("2.5 kilograms less", "2,5 kilo mindre")) {
                total = max(bar, total - 2.5)
            }
            VStack(spacing: 2) {
                Text(kg(total))
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                Text(tr("Total with bar", "Totalt med stang"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            stepButton("plus", tr("2.5 kilograms more", "2,5 kilo mer")) {
                total = min(StrengthPlateLoading.maximumKilograms, max(total, bar) + 2.5)
            }
        }
    }

    private func stepButton(
        _ symbol: String, _ label: String, action: @escaping () -> Void
    ) -> some View {
        Button {
            setIsGone = false
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 54, height: 54)
                .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func result(_ load: StrengthPlateLoading.Load?) -> some View {
        if let load {
            VStack(spacing: 5) {
                Text(load.isBarOnly
                    ? tr("Bar only", "Bare stangen")
                    : StrengthPlateLoading.perSideText(load.stacks) + " kg")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .multilineTextAlignment(.center)
                if !load.isBarOnly {
                    Text(tr("on each side", "på hver side"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                if !load.isExact {
                    Text(tr(
                        "\(kg(total)) does not add up with these plates. Closest below is \(kg(load.totalKilograms)).",
                        "\(kg(total)) går ikke opp med disse skivene. Nærmeste under er \(kg(load.totalKilograms))."
                    ))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .multilineTextAlignment(.center)
                    .padding(.top, 5)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(tr(
                "The weight is lighter than the bar.", "Vekten er lettere enn stangen."
            ))
            .font(.subheadline)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    private var barPicker: some View {
        HStack {
            Text(tr("Bar", "Stang"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Spacer()
            Menu {
                Picker(tr("Bar", "Stang"), selection: $bar) {
                    ForEach(barChoices, id: \.self) { mass in
                        Text(kg(mass)).tag(mass)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(kg(bar)).monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
            }
            .accessibilityLabel(tr("Bar \(kg(bar))", "Stang \(kg(bar))"))
        }
        .onChange(of: bar) { _, _ in setIsGone = false }
    }

    private var barChoices: [Double] {
        Array(Set(StrengthBarWeightPreferences.supportedMasses + [target.barKilograms])).sorted()
    }

    private var platePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Plates in the gym", "Skiver på gymmet"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 8),
                    count: dynamicTypeSize.isAccessibilitySize ? 2 : 4
                ),
                spacing: 8
            ) {
                ForEach(StrengthPlateLoading.allPlates, id: \.self) { plate in
                    plateChip(plate)
                }
            }
            Text(tr(
                "Your choice is remembered on your account.",
                "Valget huskes på kontoen din."
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    private func plateChip(_ plate: Double) -> some View {
        let chosen = plates.contains(plate)
        return Button {
            setIsGone = false
            if chosen { plates.remove(plate) } else { plates.insert(plate) }
            onPlatesChange(plates)
        } label: {
            Text(StrengthPlateLoading.kilogramsText(plate))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(chosen ? Color.white : ATHLTHPlanDesign.secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(
                    chosen ? ATHLTHTheme.primaryAction : ATHLTHPlanDesign.surface,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            ATHLTHPlanDesign.outline.opacity(chosen ? 0 : 0.8), lineWidth: 0.8
                        )
                }
                .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kg(plate))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func useButton(_ load: StrengthPlateLoading.Load?) -> some View {
        VStack(spacing: 8) {
            if setIsGone {
                Text(tr(
                    "That set is already finished, so the weight was not changed.",
                    "Settet er allerede ferdig, så vekten ble ikke endret."
                ))
                .font(.footnote.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .multilineTextAlignment(.center)
            }
            Button {
                guard let load else { return }
                if onUse(load.totalKilograms, bar) { dismiss() } else { setIsGone = true }
            } label: {
                Text(load.map {
                    tr("Use \(kg($0.totalKilograms)) in the set", "Bruk \(kg($0.totalKilograms)) i settet")
                } ?? tr("Use in the set", "Bruk i settet"))
                .monospacedDigit()
            }
            .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
            .disabled(load == nil || setIsGone)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
    }
}

/// One end of the bar, heaviest plate closest to the middle.
private struct StrengthLoadedBarView: View {
    let stacks: [StrengthPlateLoading.Stack]

    private var plates: [Double] {
        stacks.flatMap { Array(repeating: $0.kilograms, count: $0.count) }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(ATHLTHPlanDesign.secondaryInk.opacity(0.32))
                .frame(height: 9)
            HStack(spacing: 3) {
                Color.clear.frame(width: 44, height: 1)
                RoundedRectangle(cornerRadius: 3)
                    .fill(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 11, height: 30)
                ForEach(Array(plates.enumerated()), id: \.offset) { _, plate in
                    plateShape(plate)
                }
                Spacer(minLength: 26)
            }
        }
    }

    private func plateShape(_ plate: Double) -> some View {
        let size = Self.size(plate)
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(ATHLTHTheme.primaryAction.opacity(plate >= 10 ? 1 : 0.72))
            .frame(minWidth: 5, maxWidth: size.width)
            .frame(height: size.height)
            .overlay {
                if plates.count <= 6, plate >= 5 {
                    Text(StrengthPlateLoading.kilogramsText(plate))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
    }

    static func size(_ plate: Double) -> CGSize {
        switch plate {
        case 25: CGSize(width: 32, height: 122)
        case 20: CGSize(width: 29, height: 118)
        case 15: CGSize(width: 26, height: 106)
        case 10: CGSize(width: 24, height: 90)
        case 5: CGSize(width: 20, height: 68)
        case 2.5: CGSize(width: 14, height: 54)
        case 1.25: CGSize(width: 11, height: 44)
        default: CGSize(width: 9, height: 36)
        }
    }
}
