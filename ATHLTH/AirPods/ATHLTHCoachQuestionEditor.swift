import SwiftUI

/// Three steps: when, what to ask, and what each answer does.
struct ATHLTHCoachQuestionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var question: ATHLTHCoachQuestion
    let isNew: Bool
    /// Nil for a question that is asked when any workout starts.
    let activity: ATHLTHQuestionActivity?
    let onSave: (ATHLTHCoachQuestion) -> Void
    let onDelete: () -> Void

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var moments: [ATHLTHCoachQuestion.Moment] {
        activity.map(ATHLTHCoachQuestion.Moment.choices(for:)) ?? [.workoutStart]
    }

    private var actions: [ATHLTHCoachQuestion.Action] {
        let all = ATHLTHCoachQuestion.Action.choices(for: activity ?? .strength)
        guard question.moment == .workoutStart else { return all }
        // Nothing has been done yet when the workout starts.
        return all.filter { ![.completeSet, .addRest, .readStatus].contains($0) }
    }

    private var needsAmount: Bool { question.moment == .distance || question.moment == .time }
    private var knowsReps: Bool { question.moment == .setDone || question.moment == .restStart }

    var body: some View {
        NavigationStack {
            Form {
                when
                Section {
                    TextField(tr("Question", "Spørsmål"), text: $question.text, axis: .vertical)
                        .lineLimit(1...3)
                } header: {
                    Text(tr("2. What to ask", "2. Hva skal den spørre om"))
                } footer: {
                    if knowsReps {
                        Text(tr("Write {reps} to say the number of reps in the set.",
                                "Skriv {reps} for å si antall reps i settet."))
                    }
                }
                reaction(tr("3. If you nod", "3. Hvis du nikker"), $question.yes)
                reaction(tr("If you shake your head", "Hvis du rister på hodet"), $question.no)
                if !isNew {
                    Section {
                        Button(tr("Delete question", "Slett spørsmål"), role: .destructive) {
                            onDelete()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(tr("Question", "Spørsmål"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: question.moment) { _, _ in
                if !actions.contains(question.yes.action) { question.yes.action = .nothing }
                if !actions.contains(question.no.action) { question.no.action = .nothing }
                question.amount = nil
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save", "Lagre")) { save() }
                        .disabled(question.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var when: some View {
        Section {
            if moments.count > 1 {
                Picker(tr("Ask", "Spør"), selection: $question.moment) {
                    ForEach(moments) { Text($0.title).tag($0) }
                }
            } else {
                Text(question.moment.title)
            }
            if needsAmount {
                Stepper(value: amount, in: amountRange, step: question.moment == .time ? 5 : 1) {
                    Text(question.moment == .time
                        ? tr("\(Int(amount.wrappedValue)) minutes", "\(Int(amount.wrappedValue)) minutter")
                        : tr("\(Int(amount.wrappedValue)) km", "\(Int(amount.wrappedValue)) km"))
                }
                Toggle(tr("Ask again each time", "Spør igjen hver gang"), isOn: Binding(
                    get: { question.repeats == true }, set: { question.repeats = $0 }
                ))
            }
        } header: {
            Text(tr("1. When", "1. Når"))
        } footer: {
            if question.moment == .halfway {
                Text(tr("Asked when the workout has a route or a planned length.",
                        "Stilles når økten har en rute eller en planlagt lengde."))
            } else if question.moment == .setDone {
                Text(tr("Asked when the reps have had time to be done, and again after a while if you do not answer.",
                        "Stilles når du har hatt tid til repetisjonene, og igjen litt senere hvis du ikke svarer."))
            }
        }
    }

    private var amount: Binding<Double> {
        Binding(get: { question.resolvedAmount }, set: { question.amount = $0 })
    }
    private var amountRange: ClosedRange<Double> { question.moment == .time ? 5...240 : 1...50 }

    private func save() {
        var value = question
        value.text = String(value.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        if needsAmount {
            value.amount = value.resolvedAmount
        } else {
            value.amount = nil
            value.repeats = nil
        }
        onSave(value)
        dismiss()
    }

    private func reaction(_ title: String, _ value: Binding<ATHLTHCoachQuestion.Reaction>) -> some View {
        Section(title) {
            Picker(tr("Do this", "Gjør dette"), selection: value.action) {
                ForEach(actions) { Text($0.title).tag($0) }
            }
            if value.wrappedValue.action == .say {
                TextField(tr("Sentence", "Setning"), text: Binding(
                    get: { value.wrappedValue.message ?? "" },
                    set: { value.wrappedValue.message = String($0.prefix(160)) }
                ), axis: .vertical)
            }
        }
    }
}
