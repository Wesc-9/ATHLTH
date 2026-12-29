import CryptoKit
import SwiftUI

/// One strength exercise, reduced to what the shared exercise order needs.
struct TrainTogetherExerciseStep: Equatable {
    var index: Int
    var groupID: UUID? = nil
    var occurrenceID: UUID? = nil
    var done: Bool
    var doneSets = 0
}

enum TrainTogetherSetTurn: Equatable {
    case mine
    case partner(String)
}

struct TrainTogetherPartnerSteps: Equatable {
    let userID: UUID
    let name: String
    let currentIndex: Int?
    let steps: [TrainTogetherExerciseStep]
}

/// How athletes move through a shared workout. "Free" lets everyone
/// choose their own order; "one at a time" opens the next exercise when all of
/// them have finished the current one.
enum TrainTogetherExerciseRule {
    static let oneAtATime = "oneAtATime"

    private static func match(_ own: TrainTogetherExerciseStep,
                              in partner: TrainTogetherPartnerSteps) -> TrainTogetherExerciseStep? {
        partner.steps.first { $0.occurrenceID != nil && $0.occurrenceID == own.occurrenceID }
            ?? partner.steps.first { $0.index == own.index }
    }

    /// Whose set it is. Only a hint, and only while both are on the same
    /// exercise: a partner without a connection must never stop a set.
    static func setTurn(pace: String?, iStart: Bool, mine: TrainTogetherExerciseStep,
                        partner: TrainTogetherPartnerSteps) -> TrainTogetherSetTurn? {
        guard !mine.done, let theirs = match(mine, in: partner), !theirs.done,
              partner.currentIndex == theirs.index else { return nil }
        switch pace {
        case "alternate":
            return mine.doneSets < theirs.doneSets || (mine.doneSets == theirs.doneSets && iStart)
                ? .mine : .partner(partner.name)
        case "together":
            return mine.doneSets > theirs.doneSets ? .partner(partner.name) : nil
        default:
            return nil
        }
    }

    /// The last part I finished that my partner has not finished yet, for
    /// workouts that report parts instead of sets.
    static func partPartnerIsStillDoing(mine: [SocialWorkoutProgressItem],
                                        partner: [SocialWorkoutProgressItem]) -> String? {
        guard let last = mine.last(where: \.completed), mine.contains(where: { !$0.completed }),
              let theirs = partner.first(where: { $0.id == last.id }), !theirs.completed else { return nil }
        return last.title
    }

    /// Exercises done together (a superset or circuit) count as one step.
    static func block(containing index: Int, in steps: [TrainTogetherExerciseStep]) -> ClosedRange<Int> {
        var lower = index
        var upper = index
        if let group = steps[index].groupID {
            while lower > 0, steps[lower - 1].groupID == group { lower -= 1 }
            while upper + 1 < steps.count, steps[upper + 1].groupID == group { upper += 1 }
        }
        return lower...upper
    }

    /// The partners who have not finished the exercise I just finished. Empty
    /// while I still have sets left, so a started exercise is never interrupted.
    static func partnersStillWorking(
        mine: [TrainTogetherExerciseStep],
        currentIndex: Int,
        partners: [TrainTogetherPartnerSteps]
    ) -> [TrainTogetherPartnerSteps] {
        guard mine.indices.contains(currentIndex) else { return [] }
        let block = block(containing: currentIndex, in: mine)
        guard block.allSatisfy({ mine[$0].done }), mine.contains(where: { !$0.done }) else { return [] }
        return partners.filter { partner in
            if let current = partner.currentIndex, current > block.upperBound { return false }
            // Nothing received from them yet.
            guard !partner.steps.isEmpty else { return true }
            return block.contains { index in
                let own = mine[index]
                // An exercise they do not have never holds anyone back.
                return match(own, in: partner).map { !$0.done } ?? false
            }
        }
    }
}

/// Follows the partners while the rule is on. It draws nothing and only writes
/// when something the rule needs has changed, so the workout stays smooth.
struct TrainTogetherPartnerStepsMonitor: View {
    let sessionID: UUID
    @Binding var partners: [TrainTogetherPartnerSteps]?
    @EnvironmentObject private var social: SocialStore
    @StateObject private var companion = SocialWorkoutCompanionStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .task(id: scenePhase == .active ? sessionID : nil) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    await companion.refresh(sessionID: sessionID, includeChat: false)
                    guard !Task.isCancelled else { return }
                    // Keep the last known progress through a short outage.
                    if companion.errorMessage == nil {
                        let next = snapshot()
                        if partners != next { partners = next }
                    }
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                }
            }
    }

    /// Only partners who are training right now can hold the next exercise.
    private func snapshot() -> [TrainTogetherPartnerSteps] {
        social.workoutParticipants
            .filter {
                $0.sessionID == sessionID && $0.userID != social.currentUserID &&
                    ($0.state == .creator || $0.state == .accepted) &&
                    $0.workoutStartedAt != nil && $0.workoutFinishedAt == nil && $0.launchFailedAt == nil
            }
            .sorted { $0.userID.uuidString < $1.userID.uuidString }
            .map { person in
                let state = companion.liveStates.first {
                    $0.sessionID == sessionID && $0.userID == person.userID &&
                        $0.updatedAt >= (person.workoutStartedAt ?? .distantPast)
                }
                let steps = (state?.payload.exercises ?? []).map { exercise in
                    TrainTogetherExerciseStep(
                        index: exercise.exerciseIndex,
                        groupID: exercise.groupID,
                        occurrenceID: exercise.occurrenceID,
                        done: !exercise.sets.isEmpty && exercise.sets.allSatisfy { $0.resolved ?? $0.completed },
                        doneSets: exercise.sets.filter { $0.resolved ?? $0.completed }.count
                    )
                }
                return TrainTogetherPartnerSteps(
                    userID: person.userID,
                    name: person.displayNameSnapshot.split(separator: " ").first.map(String.init)
                        ?? person.displayNameSnapshot,
                    currentIndex: state?.payload.exerciseIndex,
                    steps: steps
                )
            }
    }
}

struct TrainTogetherPartnerWaitCard: View {
    let names: [String]
    let onContinue: () -> Void

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 8) {
            Label(ATHLTHLocalization.choose(
                english: "Waiting for \(names.formatted(.list(type: .and)))",
                norwegian: "Venter på \(names.formatted(.list(type: .and)))"
            ), systemImage: "hourglass")
                .font(.headline)
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
            Text(ATHLTHLocalization.choose(
                english: "You take one exercise at a time. The next one opens when you have both finished.",
                norwegian: "Dere tar én øvelse av gangen. Neste åpnes når begge er ferdige."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            Button(ATHLTHLocalization.choose(english: "Continue without waiting", norwegian: "Gå videre uten å vente"),
                   action: onContinue)
                .buttonStyle(.bordered)
                .tint(ATHLTHTrainTogetherDesign.accent)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("athlth-train-together-wait")
    }
}

struct TrainTogetherSetTurnCard: View {
    let turn: TrainTogetherSetTurn

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 4) {
            switch turn {
            case .mine:
                Label(ATHLTHLocalization.choose(english: "Your turn", norwegian: "Din tur"),
                      systemImage: "figure.strengthtraining.traditional")
                    .font(.headline).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            case .partner(let name):
                Label(ATHLTHLocalization.choose(english: "Wait for \(name)", norwegian: "Vent på \(name)"),
                      systemImage: "hourglass")
                    .font(.headline).foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                Text(ATHLTHLocalization.choose(english: "You can still log your set.",
                                               norwegian: "Du kan fortsatt logge settet ditt."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("athlth-train-together-turn")
    }
}

/// The competition both athletes approved together with the workout. It is an
/// ordinary mini competition, made by the organizer's phone when both train.
enum TrainTogetherAgreedCompetition {
    /// The same for both phones, so it can never be made twice.
    static func id(for sessionID: UUID) -> UUID {
        let digest = Array(SHA256.hash(data: Data("athlth-agreed-competition:\(sessionID.uuidString.lowercased())".utf8)))
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
                           digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    static func title(_ metric: String) -> String {
        switch metric {
        case "reps": ATHLTHLocalization.choose(english: "Most repetitions", norwegian: "Flest repetisjoner")
        case "volume": ATHLTHLocalization.choose(english: "Most volume", norwegian: "Størst volum")
        case "weight": ATHLTHLocalization.choose(english: "Heaviest lift", norwegian: "Tyngste løft")
        case "distance": ATHLTHLocalization.choose(english: "Longest distance", norwegian: "Lengst distanse")
        case "teamVolume": ATHLTHLocalization.choose(english: "Shared volume", norwegian: "Felles volum")
        case "teamReps": ATHLTHLocalization.choose(english: "Shared repetitions", norwegian: "Felles repetisjoner")
        case "teamDistance": ATHLTHLocalization.choose(english: "Shared distance", norwegian: "Felles distanse")
        default: ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse")
        }
    }

    /// The targets to choose from. Empty when the athletes compete.
    static func targets(_ metric: String?) -> [Double] {
        switch metric {
        case "teamVolume": [1_000, 2_500, 5_000, 10_000, 20_000]
        case "teamReps": [100, 200, 300, 500, 1_000]
        case "teamDistance": [3_000, 5_000, 10_000, 15_000, 20_000]
        default: []
        }
    }

    static func targetText(_ target: Double, metric: String) -> String {
        TrainTogetherLiveScore.text(target, basis: metric == "teamDistance" ? "distance" : metric == "teamReps" ? "reps" : "volume")
    }

    static func payload(_ metric: String, target: Double? = nil) -> SharedWorkoutActionPayload? {
        if let first = targets(metric).first {
            let distance = metric == "teamDistance"
            return SharedWorkoutActionPayload(title: title(metric), metric: "cooperative", target: target ?? first,
                competitionCardioBasis: distance ? "distance" : nil, wholeWorkout: distance ? nil : true,
                teamBasis: distance ? nil : metric == "teamReps" ? "reps" : "volume")
        }
        guard ["reps", "volume", "weight", "distance"].contains(metric) else { return nil }
        return SharedWorkoutActionPayload(title: title(metric), metric: metric,
            competitionCardioBasis: metric == "distance" ? "distance" : nil,
            wholeWorkout: metric == "distance" ? nil : true)
    }
}

/// The agreed rules behind one line that opens and closes.
struct TrainTogetherRulesMenu: View {
    let rules: TrainTogetherRules
    var canChange = true
    var disabled = false
    var expanded: Binding<Bool>? = nil
    let onChange: (TrainTogetherRules) -> Void
    @State private var ownExpanded = false

    init(rules: TrainTogetherRules, canChange: Bool = true, disabled: Bool = false,
         expanded: Binding<Bool>? = nil, onChange: @escaping (TrainTogetherRules) -> Void) {
        self.rules = rules
        self.canChange = canChange
        self.disabled = disabled
        self.expanded = expanded
        self.onChange = onChange
    }

    private var isExpanded: Bool { expanded?.wrappedValue ?? ownExpanded }

    private struct Option: Identifiable {
        let value: String
        let title: String
        var id: String { value }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var orders: [Option] {
        [Option(value: "", title: tr("Free", "Fritt")),
         Option(value: TrainTogetherExerciseRule.oneAtATime, title: tr("One at a time", "Én av gangen"))]
    }
    private var paces: [Option] {
        [Option(value: "", title: tr("Own pace", "Eget tempo")),
         Option(value: "alternate", title: tr("Take turns", "Annenhver sett")),
         Option(value: "together", title: tr("Wait after each set", "Vent etter hvert sett"))]
    }
    private var additions: [Option] {
        [Option(value: "", title: tr("Both can suggest", "Begge kan foreslå")),
         Option(value: "organizer", title: tr("Only the organiser", "Bare arrangøren"))]
    }
    private var competitions: [Option] {
        [Option(value: "", title: tr("None", "Ingen"))] +
            ["reps", "volume", "weight", "distance", "teamVolume", "teamReps", "teamDistance"].map {
                Option(value: $0, title: TrainTogetherAgreedCompetition.title($0))
            }
    }

    private var summary: String {
        var parts = [rules.oneAtATime ? orders[1].title : orders[0].title]
        if let pace = paces.first(where: { $0.value == rules.setPace }) { parts.append(pace.title) }
        if rules.newExercises == "organizer" { parts.append(tr("Organiser adds exercises", "Arrangøren legger til øvelser")) }
        if let metric = rules.competitionMetric { 
            var title = TrainTogetherAgreedCompetition.title(metric)
            if let target = rules.competitionTarget {
                title += " " + TrainTogetherAgreedCompetition.targetText(target, metric: metric)
            }
            parts.append(title)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if let expanded { expanded.wrappedValue.toggle() } else { ownExpanded.toggle() }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checklist")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Rules", "Regler"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? tr("Expanded", "Utvidet") : tr("Collapsed", "Skjult"))
            .accessibilityIdentifier("athlth-train-together-rules")

            if isExpanded {
                Divider()
                row(tr("Order", "Rekkefølge"),
                    rules.oneAtATime
                        ? tr("The next exercise or interval opens when both are done.", "Neste øvelse eller drag åpnes når begge er ferdige.")
                        : tr("Each of you follows your own order.", "Hver følger sin egen rekkefølge."),
                    options: orders, value: rules.oneAtATime ? TrainTogetherExerciseRule.oneAtATime : "") {
                    $0.oneAtATime = !$1.isEmpty
                }
                row(tr("Sets", "Sett"),
                    rules.setPace == "alternate"
                        ? tr("The app shows whose turn it is.", "Appen viser hvem sin tur det er.")
                        : rules.setPace == "together"
                            ? tr("The app says when to wait for the other.", "Appen sier fra når du bør vente på den andre.")
                            : tr("Each of you takes your own breaks.", "Hver tar sine egne pauser."),
                    options: paces, value: rules.setPace ?? "") {
                    $0.setPace = $1.isEmpty ? nil : $1
                }
                row(tr("New exercises during the workout", "Nye øvelser underveis"),
                    tr("The other accepts before it is added.", "Den andre godtar før øvelsen legges til."),
                    options: additions, value: rules.newExercises ?? "") {
                    $0.newExercises = $1.isEmpty ? nil : $1
                }
                row(tr("Competition", "Konkurranse"),
                    rules.competitionMetric == nil
                        ? tr("You can also start one during the workout.", "Dere kan også starte en underveis.")
                        : tr("Starts when both train. You each confirm your result.", "Starter når begge trener. Dere bekrefter hvert deres resultat."),
                    options: competitions, value: rules.competitionMetric ?? "") {
                    $0.competitionMetric = $1.isEmpty ? nil : $1
                    let targets = TrainTogetherAgreedCompetition.targets($0.competitionMetric)
                    $0.competitionTarget = targets.isEmpty ? nil : targets[targets.count / 2]
                    if $0.competitionMetric == nil || !targets.isEmpty { $0.loserPicks = nil }
                }
                if let metric = rules.competitionMetric {
                    let targets = TrainTogetherAgreedCompetition.targets(metric)
                    if targets.isEmpty {
                        row(tr("The loser picks", "Taperen velger"),
                            tr("The one who loses picks the next exercise.", "Den som taper, velger neste øvelse."),
                            options: [Option(value: "", title: tr("Off", "Av")), Option(value: "on", title: tr("On", "På"))],
                            value: rules.loserPicks == true ? "on" : "") {
                            $0.loserPicks = $1.isEmpty ? nil : true
                        }
                    } else {
                        row(tr("Target", "Mål"), tr("You reach it together.", "Dere når det sammen."),
                            options: targets.map {
                                Option(value: String($0), title: TrainTogetherAgreedCompetition.targetText($0, metric: metric))
                            }, value: String(rules.competitionTarget ?? targets[0])) {
                            $0.competitionTarget = Double($1)
                        }
                    }
                }
                Text(tr("Sets, new exercises and competition apply when there are two of you.",
                        "Sett, nye øvelser og konkurranse gjelder når dere er to."))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ detail: String, options: [Option], value: String,
                     set: @escaping (inout TrainTogetherRules, String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 4)
                if canChange {
                    Picker(title, selection: Binding(get: { value }, set: { chosen in
                        var changed = rules
                        set(&changed, chosen)
                        if changed != rules { onChange(changed) }
                    })) {
                        ForEach(options) { Text($0.title).tag($0.value) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(ATHLTHPlanDesign.accentInk)
                    .disabled(disabled)
                } else {
                    Text(options.first { $0.value == value }?.title ?? options[0].title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                }
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The rules in the shared room, where changing one is an ordinary edit that
/// both athletes approve again.
struct TrainTogetherRulesCard: View {
    let rules: TrainTogetherRules
    let canChange: Bool
    var disabled = false
    let onChange: (TrainTogetherRules) -> Void

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 8) {
            TrainTogetherRulesMenu(rules: rules, canChange: canChange, disabled: disabled, onChange: onChange)
        }
    }
}

/// Adds something to the workout while both are training. The partner accepts
/// it in the same way as every other shared request.
struct TrainTogetherQuickAddRow: View {
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let context: SharedWorkoutActionContext
    let allowsExercise: Bool
    let onChanged: () -> Void
    @State private var showingExercises = false
    @State private var picked: ExerciseLibraryEntry?
    @State private var showingCompetition = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        HStack(spacing: 8) {
            if allowsExercise && strength.activeWorkout != nil {
                button(tr("New exercise", "Ny øvelse"), icon: "plus") { showingExercises = true }
                    .disabled(strength.isManuallyPaused)
                    .accessibilityIdentifier("athlth-train-together-add-exercise")
            }
            button(tr("Competition", "Konkurranse"), icon: "trophy") { showingCompetition = true }
                .accessibilityIdentifier("athlth-train-together-add-competition")
        }
        .sheet(isPresented: $showingExercises) {
            NavigationStack {
                ExerciseLibraryView(selectionTitle: tr("Suggest exercise", "Foreslå øvelse")) { entry in
                    picked = entry
                    showingExercises = false
                }
            }
        }
        .sheet(item: $picked) { entry in
            FreestyleExercisePrescriptionView(entry: entry, sharedContext: context, initialShare: true,
                onSharedAdded: { picked = nil; onChanged() }) { sets, reps, kind, duration, load, weight, resistance, rest, warm, open in
                strength.appendExercise(entry.exercise, sets: sets, reps: reps, targetKind: kind,
                    targetDurationSeconds: duration, loadKind: load, targetWeightKilograms: weight,
                    targetResistanceLevel: resistance, restSeconds: rest, warmUpSets: warm, openEndedTime: open)
                picked = nil
            }
        }
        .sheet(isPresented: $showingCompetition, onDismiss: onChanged) {
            NavigationStack {
                ScrollView {
                    SharedWorkoutActionPanel(context: context, competitionsOnly: true).padding(16)
                }
                .background(ATHLTHTrainTogetherDesign.canvas)
                .navigationTitle(tr("Competition", "Konkurranse"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Close", "Lukk")) { showingCompetition = false }
                    }
                }
            }
            .presentationDetents([.large]).presentationDragIndicator(.visible)
        }
    }

    private func button(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
