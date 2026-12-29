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
    private var activity: ATHLTHQuestionActivity {
        draft.standardActivity == nil || draft.standardActivity?.includesStrength == true ? .strength : .running
    }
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
                    Text(tr("In addition to the ones you have chosen in ATHLTH Motion.",
                            "I tillegg til dem du har valgt i ATHLTH Motion."))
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
            ATHLTHCoachQuestionEditor(question: question, isNew: !questions.contains { $0.id == question.id },
                                      activity: activity) { updated in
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
                ForEach(ATHLTHMotionQuestions.suggestions(
                    for: activity,
                    besides: questions + ATHLTHCoachQuestionListener.everyWorkoutQuestions.filter(\.enabled)
                )) { suggestion in
                    Button(suggestion.spokenText(reps: nil)) {
                        var value = suggestion
                        value.id = UUID()
                        value.enabled = true
                        draft.coachQuestions = questions + [value]
                    }
                }
            }
            Button(tr("Write my own", "Lag mitt eget"), systemImage: "square.and.pencil") {
                editing = ATHLTHCoachQuestion(moment: activity == .strength ? .restStart : .distance, text: "")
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
                    Text(question.whenText + " · " + tr("Yes", "Ja") + ": " + question.yes.action.title)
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
