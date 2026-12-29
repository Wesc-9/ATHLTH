import SwiftUI

/// Questions live in the Audio Coach next to the other commands. ATHLTH
/// Motion is only how they are answered, and can be turned on from here.
struct ATHLTHCoachQuestionsCard: View {
    @Binding var draft: AudioCoachDraft
    @EnvironmentObject private var session: AppSessionStore
    @AppStorage(ATHLTHCoachQuestionListener.enabledOwnerKey) private var motionOwner = ""
    @AppStorage(ATHLTHCoachQuestionListener.calibrationKey) private var storedCalibration = Data()
    @State private var editing: ATHLTHCoachQuestion?
    @State private var showingMotion = false

    private var ink: Color { ATHLTHPlanDesign.ink }
    private var dim: Color { ATHLTHPlanDesign.secondaryInk }
    private var gold: Color { ATHLTHTheme.premiumGold }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var questions: [ATHLTHCoachQuestion] { draft.coachQuestions ?? [] }
    private var motionOn: Bool { motionOwner == session.profile.userID.uuidString }
    private var motionReady: Bool {
        ATHLTHCoachQuestionListener.savedCalibration(in: storedCalibration, owner: session.profile.userID) != nil
    }

    var body: some View {
        // Shown to every account that can turn ATHLTH Motion on.
        if session.signedIn && !session.previewModeEnabled {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "questionmark.bubble")
                    .foregroundStyle(questions.isEmpty ? dim : gold)
                    .frame(width: 34, height: 34)
                    .background(ATHLTHTheme.planPaleGold, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Questions", "Spørsmål"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                    Text(tr("Strength workouts. Nod for yes, shake your head for no.",
                            "Styrkeøkter. Nikk for ja, rist på hodet for nei."))
                        .font(.caption)
                        .foregroundStyle(dim)
                }
                Spacer(minLength: 0)
                addMenu
            }
            if !questions.isEmpty {
                motionRow
                ForEach(questions) { question in
                    Divider()
                    questionRow(question)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(ATHLTHTheme.planGoldRule, lineWidth: 0.8) }
        .accessibilityIdentifier("athlth-coach-questions")
        .sheet(item: $editing) { question in
            ATHLTHCoachQuestionEditor(question: question, isNew: !questions.contains { $0.id == question.id }) { updated in
                var list = questions
                if let index = list.firstIndex(where: { $0.id == updated.id }) {
                    list[index] = updated
                } else {
                    list.append(updated)
                }
                draft.coachQuestions = list
            } onDelete: {
                let list = questions.filter { $0.id != question.id }
                draft.coachQuestions = list.isEmpty ? nil : list
            }
        }
        .sheet(isPresented: $showingMotion) {
            NavigationStack {
                ATHLTHMotionSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Done", "Ferdig")) { showingMotion = false }
                        }
                    }
            }
        }
    }

    private var addMenu: some View {
        Menu {
            Section(tr("Suggestions", "Forslag")) {
                ForEach(ATHLTHCoachQuestion.suggestions) { suggestion in
                    Button(suggestion.spokenText(reps: nil)) {
                        var value = suggestion
                        value.id = UUID()
                        draft.coachQuestions = questions + [value]
                    }
                }
            }
            Button(tr("Write my own", "Lag mitt eget"), systemImage: "square.and.pencil") {
                editing = ATHLTHCoachQuestion(moment: .restStart, text: "")
            }
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .foregroundStyle(gold)
                .frame(minWidth: 44, minHeight: 44)
        }
        .disabled(questions.count >= 12)
        .accessibilityLabel(tr("Add question", "Legg til spørsmål"))
    }

    @ViewBuilder
    private var motionRow: some View {
        if !motionOn {
            HStack {
                Text(tr("ATHLTH Motion is off. Questions are not asked.",
                        "ATHLTH Motion er av. Spørsmålene stilles ikke."))
                    .font(.caption)
                    .foregroundStyle(dim)
                Spacer(minLength: 8)
                Button(tr("Turn on", "Slå på")) {
                    motionOwner = session.profile.userID.uuidString
                    // The setup is needed once before an answer counts.
                    showingMotion = true
                }
                .buttonStyle(.borderedProminent)
                .tint(gold)
                .accessibilityIdentifier("athlth-coach-questions-motion")
            }
        } else if !motionReady {
            HStack {
                Text(tr("Set up your AirPods first. Until then, the questions are not asked.",
                        "Sett opp AirPods først. Til da stilles ikke spørsmålene."))
                    .font(.caption)
                    .foregroundStyle(dim)
                Spacer(minLength: 8)
                Button(tr("Set up", "Sett opp")) { showingMotion = true }
                    .buttonStyle(.borderedProminent)
                    .tint(gold)
                    .accessibilityIdentifier("athlth-coach-questions-setup")
            }
        } else {
            Button { showingMotion = true } label: {
                Label(tr("ATHLTH Motion is ready", "ATHLTH Motion er klar"),
                      systemImage: "gyroscope")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 36)
            }
            .buttonStyle(.plain)
        }
    }

    private func questionRow(_ question: ATHLTHCoachQuestion) -> some View {
        HStack(spacing: 8) {
            Button { editing = question } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(question.spokenText(reps: nil))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ink)
                    Text(question.moment.title + " · " + tr("Yes", "Ja") + ": " + question.yes.action.title)
                        .font(.caption)
                        .foregroundStyle(dim)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Toggle(question.spokenText(reps: nil), isOn: Binding(
                get: { question.enabled },
                set: { value in
                    draft.coachQuestions = questions.map {
                        var copy = $0
                        if copy.id == question.id { copy.enabled = value }
                        return copy
                    }
                }
            ))
            .labelsHidden()
            .tint(gold)
        }
    }
}

/// Three steps: when, what to ask, and what each answer does.
private struct ATHLTHCoachQuestionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var question: ATHLTHCoachQuestion
    let isNew: Bool
    let onSave: (ATHLTHCoachQuestion) -> Void
    let onDelete: () -> Void

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("1. When", "1. Når")) {
                    Picker(tr("Ask", "Spør"), selection: $question.moment) {
                        ForEach(ATHLTHCoachQuestion.Moment.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    TextField(tr("Question", "Spørsmål"), text: $question.text, axis: .vertical)
                        .lineLimit(1...3)
                } header: {
                    Text(tr("2. What to ask", "2. Hva skal den spørre om"))
                } footer: {
                    Text(tr("Write {reps} to say the reps of the set you just did.",
                            "Skriv {reps} for å si antall reps i settet du nettopp tok."))
                }
                reaction(tr("3. If yes", "3. Hvis ja"), $question.yes)
                reaction(tr("If no", "Hvis nei"), $question.no)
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save", "Lagre")) {
                        var value = question
                        value.text = String(value.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
                        onSave(value)
                        dismiss()
                    }
                    .disabled(question.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func reaction(_ title: String, _ value: Binding<ATHLTHCoachQuestion.Reaction>) -> some View {
        Section(title) {
            Picker(tr("Do this", "Gjør dette"), selection: value.action) {
                ForEach(ATHLTHCoachQuestion.Action.allCases) { Text($0.title).tag($0) }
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
