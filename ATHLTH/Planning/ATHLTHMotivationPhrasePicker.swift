import SwiftUI

/// Lets the coach tick which motivating phrases Audio Coach may say.
struct ATHLTHMotivationPhrasePicker: View {
    @Binding var selection: [String]?
    let norwegian: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var ticked: Set<String>

    init(selection: Binding<[String]?>, norwegian: Bool) {
        _selection = selection
        self.norwegian = norwegian
        _ticked = State(initialValue: Set(
            ATHLTHMotivationPhrases.pool(selection.wrappedValue).map(\.id)
        ))
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ATHLTHMotivationPhrases.all) { phrase in
                        row(phrase)
                    }
                } header: {
                    HStack {
                        Text("\(ticked.count) " + tr("selected", "valgt"))
                        Spacer()
                        Button(ticked.count == ATHLTHMotivationPhrases.all.count
                               ? tr("Clear all", "Fjern alle") : tr("Select all", "Velg alle")) {
                            ticked = ticked.count == ATHLTHMotivationPhrases.all.count
                                ? [] : Set(ATHLTHMotivationPhrases.all.map(\.id))
                        }
                        .font(.caption.weight(.semibold))
                    }
                } footer: {
                    Text(tr("Coach picks one at random and goes through your choices before repeating.",
                            "Coachen velger tilfeldig og går gjennom alle valgene før noe gjentas."))
                }
            }
            .navigationTitle(tr("Motivating words", "Motiverende ord"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) {
                        // Everything ticked is stored as an explicit list too,
                        // so event triggers also use the random phrases.
                        selection = ATHLTHMotivationPhrases.all.map(\.id).filter(ticked.contains)
                        dismiss()
                    }
                    .disabled(ticked.isEmpty)
                }
            }
        }
    }

    private func row(_ phrase: ATHLTHMotivationPhrases.Phrase) -> some View {
        let selected = ticked.contains(phrase.id)
        return Button {
            if selected { ticked.remove(phrase.id) } else { ticked.insert(phrase.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(phrase.text(norwegian: norwegian))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
