import SwiftUI

enum ATHLTHCoachQuickAction: String, CaseIterable, Identifiable {
    case createWorkout
    case postponeWorkout
    case createPlan
    case reviewProgress

    var id: String { rawValue }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var title: String {
        switch self {
        case .createWorkout: return tr("Plan a workout", "Planlegg en økt")
        case .postponeWorkout: return tr("Postpone a workout", "Utsett en økt")
        case .createPlan: return tr("Create a plan", "Lag treningsplan")
        case .reviewProgress: return tr("Review progress", "Analyser fremgang")
        }
    }

    var symbol: String {
        switch self {
        case .createWorkout: return "dumbbell.fill"
        case .postponeWorkout: return "calendar.badge.clock"
        case .createPlan: return "calendar"
        case .reviewProgress: return "chart.line.uptrend.xyaxis"
        }
    }

    var prompt: String {
        switch self {
        case .createWorkout:
            return tr(
                "Help me create a new workout. First ask about training type, duration, equipment and experience, then suggest a session I can add.",
                "Hjelp meg å lage en ny treningsøkt. Spør først om type, varighet, utstyr og erfaring, og foreslå så en økt jeg kan legge til."
            )
        case .postponeWorkout:
            return tr(
                "Postpone my planned workout. Ask which session and new date I want, and show the changes for approval before saving.",
                "Utsett den planlagte økten min. Spør hvilken økt og ny dato jeg ønsker, og vis endringene for godkjenning før lagring."
            )
        case .createPlan:
            return tr(
                "Help me create a training plan. Ask about my goals, training days, experience and equipment before proposing a plan.",
                "Hjelp meg å lage en treningsplan. Spør om mål, treningsdager, erfaring og utstyr før du foreslår en plan."
            )
        case .reviewProgress:
            return tr(
                "Help me review my training progress. Ask what information you need and let me choose what data to share.",
                "Hjelp meg å analysere treningsfremgangen min. Spør hvilke opplysninger du trenger, og la meg velge hva jeg vil dele."
            )
        }
    }
}

struct ATHLTHCoachStarterActions: View {
    let onSelect: (ATHLTHCoachQuickAction) -> Void
    var isDisabled: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ATHLTHLocalization.choose(
                english: "ASK COACH", norwegian: "SPØR COACH"
            ))
            .font(.caption2.weight(.bold))
            .tracking(0.8)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .padding(.horizontal, 14)

            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ], spacing: 8) {
                ForEach(ATHLTHCoachQuickAction.allCases) { action in
                    Button { onSelect(action) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: action.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .frame(width: 18)
                            Text(action.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .lineLimit(2)
                                .minimumScaleFactor(0.83)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 11)
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                        .background(
                            ATHLTHPlanDesign.surface,
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(ATHLTHPlanDesign.accentInk.opacity(0.11), lineWidth: 0.8)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isDisabled)
                    .accessibilityLabel(action.title)
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.vertical, 3)
    }
}

struct ATHLTHCoachProposalCard: View {
    let proposal: RecoveryCoachProposal
    /// The workout is already in My workouts; the card says so itself.
    var isSaved = false
    let onAdd: () -> Void
    let onSave: () -> Void

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label(
                    proposal.isWorkout ? tr("WORKOUT PROPOSAL", "ØKTFORSLAG") :
                        tr("TRAINING PLAN", "TRENINGSPLAN"),
                    systemImage: proposal.isWorkout ? "dumbbell.fill" : "calendar"
                )
                .font(.caption2.weight(.bold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .tracking(0.6)
                Spacer()
                if isSaved {
                    Label(tr("In My workouts", "I Mine økter"), systemImage: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .frame(minHeight: 34)
                } else {
                    Button(action: onSave) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 34, height: 34)
                            .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        proposal.isWorkout ? tr("Save in My Workouts", "Lagre i Mine økter") :
                            tr("Save in My Plans", "Lagre i Mine planer")
                    )
                }
            }
            Text(proposal.title)
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if !proposal.summary.isEmpty {
                Text(proposal.summary)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            HStack(spacing: 10) {
                Label("\(proposal.durationMinutes) min", systemImage: "clock")
                if proposal.isPlan {
                    Text("\(proposal.weekCount) " + tr("weeks", "uker"))
                    Text("\(proposal.sessionsPerWeek)" + tr(" / week", " / uke"))
                } else {
                    Text("\(proposal.steps.count) " + tr("parts", "deler"))
                }
            }
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            if proposal.isWorkout {
                ForEach(Array(proposal.steps.prefix(5).enumerated()), id: \.offset) { _, step in
                    HStack {
                        Text(step.title)
                            .lineLimit(1)
                        Spacer(minLength: 5)
                        Text(step.sets > 0 ? "\(step.sets) × \(step.repetitions)" :
                             "\(step.minutes) min")
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .font(.caption)
                }
                if proposal.steps.count > 5 {
                    Text("+ \(proposal.steps.count - 5) " + tr("more", "til"))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            Button(action: onAdd) {
                Label(tr("Add", "Legg til"), systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHPlanDesign.accentInk)
            Text(tr(
                "Review before adding. You choose your own pace and working weights.",
                "Gjennomgå før du legger til. Du bestemmer selv fart og treningsvekter."
            ))
            .font(.caption2)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .padding(14)
        .background(.white.opacity(0.97), in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(ATHLTHPlanDesign.accentInk.opacity(0.18), lineWidth: 1)
        }
    }
}


/// Only the latest answer gets contextual actions. Suggestions are requests,
/// not permission to mutate the calendar, save a plan or share health data.
enum ATHLTHCoachFollowUpAction: Hashable, Identifiable {
    case build, alternatives, adjust, recommended, explain, otherIdeas, assessDistance, findRoute
    case question(String)

    var id: Self { self }
    var title: String {
        switch self {
        case .build: return ATHLTHLocalization.choose(english: "Build workout", norwegian: "Bygg økt")
        case .alternatives: return ATHLTHLocalization.choose(english: "Show alternatives", norwegian: "Vis alternativer")
        case .adjust: return ATHLTHLocalization.choose(english: "Adjust workout", norwegian: "Tilpass økten")
        case .recommended: return ATHLTHLocalization.choose(english: "Show recommended workout", norwegian: "Vis anbefalt økt")
        case .explain: return ATHLTHLocalization.choose(english: "Explain more", norwegian: "Fortell mer")
        case .otherIdeas: return ATHLTHLocalization.choose(english: "Other ideas", norwegian: "Andre forslag")
        case .assessDistance: return ATHLTHLocalization.choose(english: "Use my training data", norwegian: "Vurder med mine data")
        case .findRoute: return ATHLTHLocalization.choose(english: "Find route", norwegian: "Finn rute")
        case .question(let text): return text
        }
    }
    var symbol: String {
        switch self {
        case .build: return "plus.circle"
        case .alternatives, .otherIdeas: return "square.stack"
        case .adjust: return "slider.horizontal.3"
        case .recommended: return "sparkles"
        case .assessDistance: return "chart.bar"
        case .findRoute: return "map"
        case .explain, .question: return "arrow.turn.down.right"
        }
    }

    static func suggestions(for answer: RecoveryCoachMessage, question: String,
                            previousIntake: ATHLTHCoachChatWorkoutIntake?) -> [Self] {
        guard answer.role == .assistant, answer.workoutIntake == nil, answer.planIntake == nil,
              answer.chatPlanDraft == nil, answer.localPlanReview == nil,
              answer.planReviewPlanID == nil else { return [] }
        if answer.workoutDrafts?.isEmpty == false {
            guard answer.workoutDrafts?.contains(where: { !$0.used }) == true else { return [] }
            guard let previousIntake else { return [.explain] }
            return previousIntake.treadmillMinutes != nil ? [.adjust, .explain] : [.alternatives, .adjust, .explain]
        }
        if answer.proposal != nil { return [.explain] }
        let text = question.lowercased()
        // Classify the user's actual request, not arbitrary AI output.
        let workoutWords = ["løp", "running", " run ", "jogg", "gåtur", "walking",
                            "styrke", "strength", "treningsøkt", "workout", "intervall",
                            "knebøy", "benkpress", "bryst", "leg day", "restitusjonsøkt"]
        let training = workoutWords.contains { text.contains($0) }
        let unsafeOrReadOnly = ["skade", "smerte", "brystsmer", "injury", "pain", "dizzy", "svimmel",
                                "sykdom", "feber", "gravid", "pregnan", "statistikk", "historikk",
                                "snittpuls", "average heart rate", "rapport", "report",
                                "utsett", "flytt", "postpone", "reschedule", "slett", "delete"]
            .contains { text.contains($0) }
        if ATHLTHCoachRunningIntelligence.proposedDistance(question) != nil {
            return answer.personalDistanceAssessment == true
                ? [.recommended, .build, .findRoute]
                : [.assessDistance, .build, .findRoute]
        }
        if training && !unsafeOrReadOnly {
            let hybrid = ATHLTHCoachChatWorkoutIntake.explicitHybridSplit(question) != nil
            if hybrid { return [.build, .explain] }
            return [.recommended, .build, .alternatives]
        }
        var result: [Self] = []
        var seen = Set<String>()
        for raw in answer.followUpQuestions ?? [] {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (5...90).contains(text.count), !text.contains("\n"),
                  text.hasSuffix("?"), seen.insert(text.lowercased()).inserted else { continue }
            result.append(.question(text))
            if result.count == 2 { break }
        }
        // There is nothing to explain about a greeting.
        if ATHLTHCoachSmallTalk.isSmallTalk(question) { return result }
        return result.isEmpty ? [.explain, .otherIdeas] : result + [.explain]
    }
}

struct ATHLTHCoachFollowUpChips: View {
    let actions: [ATHLTHCoachFollowUpAction]
    let onSelect: (ATHLTHCoachFollowUpAction) -> Void
    var disabled = false

    var body: some View {
        ATHLTHCoachChipLayout(spacing: 6, rowSpacing: 6) {
            ForEach(actions) { action in
                Button { onSelect(action) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: action.symbol).font(.caption.weight(.semibold))
                        Text(action.title).font(.caption.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44, alignment: .leading)
                    .background(ATHLTHPlanDesign.surface, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
            }
        }
        .accessibilityIdentifier("athlth-coach-contextual-actions")
    }
}
