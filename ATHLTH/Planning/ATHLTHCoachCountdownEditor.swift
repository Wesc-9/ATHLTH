import SwiftUI

/// Which countdown the athlete opened.
struct ATHLTHCoachCountdownRequest: Identifiable {
    let id = UUID()
    /// Start with one ready countdown when none exists yet.
    var addsFirst = true
}

/// Spoken numbers for the last seconds of an interval: how many, and before what.
struct ATHLTHCoachCountdownEditor: View {
    @Binding var draft: AudioCoachDraft
    let addsFirst: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var rules: [ATHLTHCoachBoundaryCountdownRule]
    @State private var intoRest: Int?
    @State private var outOfRest: Int?

    init(draft: Binding<AudioCoachDraft>, addsFirst: Bool) {
        _draft = draft
        self.addsFirst = addsFirst
        let prompts = draft.wrappedValue.smartPrompts
        var saved = prompts.boundaryCountdownRules ?? []
        if saved.isEmpty && addsFirst {
            var first = ATHLTHCoachBoundaryCountdownRule()
            first.seconds = 5
            saved = [first]
        }
        _rules = State(initialValue: saved)
        _intoRest = State(initialValue: prompts.intervalCountdownToRecoverySeconds)
        _outOfRest = State(initialValue: prompts.intervalCountdownFromRecoverySeconds)
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tr("Count the last seconds", "Tell ned de siste sekundene"))
                        .font(.system(size: 27, weight: .medium, design: .serif))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(tr("Coach says every second, down to one. Works when the part has a set time.",
                            "Coachen sier hvert sekund ned til én. Virker når delen har en fast tid."))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    ForEach($rules) { $rule in
                        card($rule)
                    }
                    Button {
                        var rule = ATHLTHCoachBoundaryCountdownRule()
                        rule.seconds = 5
                        rules.append(rule)
                    } label: {
                        Label(tr("Add countdown", "Legg til nedtelling"), systemImage: "plus.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 13))
                    .disabled(rules.count >= 20)
                    restCard
                }
                .padding(18)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Countdown", "Nedtelling"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save", "Lagre")) { save() }
                }
            }
        }
    }

    private func card(_ rule: Binding<ATHLTHCoachBoundaryCountdownRule>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(spoken(rule.wrappedValue.seconds))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button(role: .destructive) {
                    let id = rule.wrappedValue.id
                    rules.removeAll { $0.id == id }
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Remove countdown", "Fjern nedtelling"))
            }
            secondsPicker(rule.seconds)
            Picker(tr("Applies to", "Gjelder"), selection: rule.scope) {
                ForEach(ATHLTHCoachBoundaryCountdownRule.Scope.allCases) { Text($0.title).tag($0) }
            }
            Picker(tr("When", "Når"), selection: rule.boundary) {
                ForEach(ATHLTHCoachBoundaryCountdownRule.Boundary.allCases) { Text($0.title).tag($0) }
            }
            Picker(tr("Afterwards", "Etterpå"), selection: rule.after) {
                ForEach(ATHLTHCoachCountdownAfter.allCases) { Text($0.title).tag($0) }
            }
        }
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }

    private func secondsPicker(_ seconds: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Stepper(tr("Start with \(seconds.wrappedValue) seconds left",
                       "Start når det gjenstår \(seconds.wrappedValue) sek"),
                    value: seconds, in: 1...30)
            HStack(spacing: 8) {
                ForEach(ATHLTHCoachSecondCountdown.offeredLengths, id: \.self) { value in
                    Button("\(value)") { seconds.wrappedValue = value }
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(seconds.wrappedValue == value
                                    ? ATHLTHPlanDesign.selectedSurface : Color.gray.opacity(0.08),
                                    in: Capsule())
                        .accessibilityAddTraits(seconds.wrappedValue == value ? .isSelected : [])
                }
            }
        }
    }

    private var restCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Interval rest", "Intervallpause"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            restRow(tr("Count down to the rest", "Tell ned til pausen"), $intoRest)
            restRow(tr("Count down to the next effort", "Tell ned til neste drag"), $outOfRest)
        }
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func restRow(_ title: String, _ value: Binding<Int?>) -> some View {
        Toggle(title, isOn: Binding(
            get: { value.wrappedValue != nil },
            set: { value.wrappedValue = $0 ? 5 : nil }
        ))
        .tint(ATHLTHPlanDesign.accentInk)
        if value.wrappedValue != nil {
            secondsPicker(Binding(
                get: { value.wrappedValue ?? 5 },
                set: { value.wrappedValue = $0 }
            ))
        }
    }

    /// The numbers as they are heard, shortened in the middle for long counts.
    private func spoken(_ seconds: Int) -> String {
        let numbers = stride(from: seconds, through: 1, by: -1).map(String.init)
        guard numbers.count > 6 else { return numbers.joined(separator: " · ") }
        return (numbers.prefix(3) + ["…"] + numbers.suffix(2)).joined(separator: " · ")
    }

    private func save() {
        draft.smartPrompts.boundaryCountdownRules = rules.isEmpty ? nil : rules
        draft.smartPrompts.intervalCountdownToRecoverySeconds = intoRest
        draft.smartPrompts.intervalCountdownFromRecoverySeconds = outOfRest
        dismiss()
    }
}
