import SwiftUI

/// What the coach asks in every workout: when it starts, in strength
/// training, and on runs and walks.
struct ATHLTHMotionQuestionsSection: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @State private var editing: Editing?

    private struct Editing: Identifiable {
        let question: ATHLTHCoachQuestion
        let isNew: Bool
        let part: Part
        var id: UUID { question.id }
    }

    private enum Part: CaseIterable, Identifiable {
        case start, strength, running
        var id: Self { self }

        var activity: ATHLTHQuestionActivity? {
            switch self {
            case .start: return nil
            case .strength: return .strength
            case .running: return .running
            }
        }

        func contains(_ question: ATHLTHCoachQuestion) -> Bool {
            switch self {
            case .start: return question.moment == .workoutStart
            case .strength: return question.moment != .workoutStart && question.moment.activities.contains(.strength)
            case .running: return question.moment != .workoutStart && question.moment.activities.contains(.running)
            }
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var questions: [ATHLTHCoachQuestion] { settings.motionQuestions ?? ATHLTHMotionQuestions.standard }

    var body: some View {
        ForEach(Part.allCases) { part in
            ATHLTHSettingsGroup(title: title(part)) {
                PremiumSettingsCard {
                    ForEach(questions.filter(part.contains)) { question in
                        row(question, in: part)
                        Divider().padding(.leading, 18)
                    }
                    addMenu(part)
                }
                if part == .running {
                    Text(tr("The questions need Audio Coach in the workout. Music needs Spotify. While running, nod or shake calmly and clearly.",
                            "Spørsmålene krever at Audio Coach er på i økten. Musikk krever Spotify. Når du løper, nikker eller rister du rolig og tydelig."))
                        .font(.caption).foregroundStyle(ATHLTHTheme.mutedText).padding(.horizontal, 16)
                }
            }
        }
        .sheet(item: $editing) { item in
            ATHLTHCoachQuestionEditor(question: item.question, isNew: item.isNew,
                                      activity: item.part.activity) { updated in
                store(updated)
            } onDelete: {
                settings.motionQuestions = questions.filter { $0.id != item.question.id }
            }
        }
    }

    private func title(_ part: Part) -> String {
        switch part {
        case .start: return tr("When you start", "Når du starter")
        case .strength: return tr("Strength", "Styrke")
        case .running: return tr("Running and walking", "Løping og gåtur")
        }
    }

    private func row(_ question: ATHLTHCoachQuestion, in part: Part) -> some View {
        HStack(spacing: 12) {
            Button { editing = Editing(question: question, isNew: false, part: part) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(question.spokenText(reps: nil))
                        .font(.body.weight(.medium))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Text(detail(question, in: part))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Edit the question", "Rediger spørsmålet"))
            Toggle(question.spokenText(reps: nil), isOn: Binding(
                get: { question.enabled },
                set: { on in
                    var copy = question
                    copy.enabled = on
                    store(copy)
                }
            ))
            .labelsHidden()
            .tint(ATHLTHTheme.accentDeep)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
    }

    private func detail(_ question: ATHLTHCoachQuestion, in part: Part) -> String {
        var parts: [String] = []
        if part != .start { parts.append(question.whenText) }
        if question.yes.action != .nothing { parts.append(tr("Yes", "Ja") + ": " + result(question.yes)) }
        if question.no.action != .nothing { parts.append(tr("No", "Nei") + ": " + result(question.no)) }
        return parts.joined(separator: " · ")
    }

    private func result(_ reaction: ATHLTHCoachQuestion.Reaction) -> String {
        guard reaction.action == .say, let message = reaction.message, !message.isEmpty else {
            return reaction.action.title
        }
        return "«\(message)»"
    }

    private func addMenu(_ part: Part) -> some View {
        Menu {
            let suggestions = ATHLTHMotionQuestions.standard.filter { suggestion in
                part.contains(suggestion) && !questions.contains { $0.id == suggestion.id }
            }
            if !suggestions.isEmpty {
                Section(tr("Suggestions", "Forslag")) {
                    ForEach(suggestions) { suggestion in
                        Button(suggestion.spokenText(reps: nil)) {
                            var value = suggestion
                            value.enabled = true
                            store(value)
                        }
                    }
                }
            }
            Button(tr("Write my own", "Lag mitt eget"), systemImage: "square.and.pencil") {
                editing = Editing(question: emptyQuestion(part), isNew: true, part: part)
            }
        } label: {
            Label(tr("Add a question", "Legg til spørsmål"), systemImage: "plus")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .disabled(questions.count >= ATHLTHMotionQuestions.maximum)
    }

    private func emptyQuestion(_ part: Part) -> ATHLTHCoachQuestion {
        switch part {
        case .start: return ATHLTHCoachQuestion(moment: .workoutStart, text: "")
        case .strength: return ATHLTHCoachQuestion(moment: .restStart, text: "")
        case .running: return ATHLTHCoachQuestion(moment: .distance, text: "", amount: 1, repeats: true)
        }
    }

    private func store(_ question: ATHLTHCoachQuestion) {
        var list = questions
        if let index = list.firstIndex(where: { $0.id == question.id }) {
            list[index] = question
        } else {
            list.append(question)
        }
        settings.motionQuestions = list
    }
}
