import SwiftUI

/// Lets the coach tick which motivating phrases Audio Coach may say.
struct ATHLTHMotivationPhrasePicker: View {
    @Binding var selection: [String]?
    let norwegian: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var ticked: Set<String>
    @State private var ownSentences: [String]
    @State private var newSentence = ""

    init(selection: Binding<[String]?>, norwegian: Bool) {
        _selection = selection
        self.norwegian = norwegian
        _ticked = State(initialValue: Set(
            ATHLTHMotivationPhrases.pool(selection.wrappedValue).map(\.id)
        ))
        _ownSentences = State(initialValue: (selection.wrappedValue ?? []).compactMap { id in
            for prefix in [ATHLTHMotivationPhrases.ownPrefix, ATHLTHMotivationPhrases.offPrefix]
            where id.hasPrefix(prefix) {
                return String(id.dropFirst(prefix.count))
            }
            return nil
        })
    }

    private var allIDs: [String] {
        ATHLTHMotivationPhrases.all.map(\.id) + ownSentences.map { ATHLTHMotivationPhrases.own($0).id }
    }

    private var trimmedSentence: String {
        String(newSentence.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
    }

    private func addSentence() {
        let text = trimmedSentence
        guard !text.isEmpty, ownSentences.count < 20 else { return }
        if !ownSentences.contains(text) { ownSentences.append(text) }
        ticked.insert(ATHLTHMotivationPhrases.own(text).id)
        newSentence = ""
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            List {
                Section(tr("My sentences", "Egne setninger")) {
                    ForEach(ownSentences, id: \.self) { text in
                        row(ATHLTHMotivationPhrases.own(text))
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            ticked.remove(ATHLTHMotivationPhrases.own(ownSentences[index]).id)
                        }
                        ownSentences.remove(atOffsets: offsets)
                    }
                    if ownSentences.count < 20 {
                        HStack {
                            TextField(tr("Write your own", "Skriv din egen"), text: $newSentence)
                                .submitLabel(.done)
                                .onSubmit(addSentence)
                            Button(action: addSentence) {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            }
                            .buttonStyle(.plain)
                            .disabled(trimmedSentence.isEmpty)
                            .accessibilityLabel(tr("Add sentence", "Legg til setning"))
                        }
                    }
                }
                Section {
                    ForEach(ATHLTHMotivationPhrases.all) { phrase in
                        row(phrase)
                    }
                } header: {
                    HStack {
                        Text("\(ticked.count) " + tr("selected", "valgt"))
                        Spacer()
                        Button(ticked.count == allIDs.count
                               ? tr("Clear all", "Fjern alle") : tr("Select all", "Velg alle")) {
                            ticked = ticked.count == allIDs.count ? [] : Set(allIDs)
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
                        addSentence()
                        selection = ATHLTHMotivationPhrases.all.map(\.id).filter(ticked.contains)
                            + ownSentences.map { text in
                                (ticked.contains(ATHLTHMotivationPhrases.own(text).id)
                                    ? ATHLTHMotivationPhrases.ownPrefix
                                    : ATHLTHMotivationPhrases.offPrefix) + text
                            }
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
