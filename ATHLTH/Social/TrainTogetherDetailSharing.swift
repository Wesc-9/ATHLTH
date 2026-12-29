import Supabase
import SwiftUI

extension SharedWorkoutDetailConsentStore {
    private struct DetailWrite: Encodable {
        let sourceID: UUID
        let details: Bool
        enum CodingKeys: String, CodingKey { case p_source_id, p_details, p_pulse }
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(sourceID, forKey: .p_source_id)
            try container.encode(details, forKey: .p_details)
            // The server keeps the pulse choice as it was.
            try container.encodeNil(forKey: .p_pulse)
        }
    }

    /// Nil when the choice could not be read.
    static func sharesDetails(sourceID: UUID, userID: UUID) async -> Bool? {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == userID else { return nil }
        guard let rows: [SharedWorkoutDetailConsent] = try? await client.from("shared_workout_detail_consents")
            .select().eq("source_id", value: sourceID).eq("user_id", value: userID).limit(1).execute().value,
            !Task.isCancelled, client.auth.currentUser?.id == userID else { return nil }
        return rows.first?.shareDetails ?? false
    }

    static func setSharesDetails(_ enabled: Bool, sourceID: UUID, userID: UUID) async -> Bool {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == userID else { return false }
        do {
            try await client.rpc("set_shared_workout_detail_preferences",
                                 params: DetailWrite(sourceID: sourceID, details: enabled)).execute()
            return true
        } catch { return false }
    }
}

/// The athlete's own choice, never the organizer's: may the partner see my
/// weights and repetitions? The server removes them as soon as it is off.
struct TrainTogetherDetailSharingToggle: View {
    let sourceID: UUID
    let userID: UUID
    let partnerName: String
    var onChange: ((Bool) async -> Void)? = nil
    @State private var enabled: Bool?
    @State private var saving = false
    @State private var failed = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var detail: String {
        if failed { return tr("Could not change this. Try again.", "Kunne ikke endre dette. Prøv igjen.") }
        return enabled == true
            ? tr("\(partnerName) sees your weights and reps.", "\(partnerName) ser vekten og repetisjonene dine.")
            : tr("\(partnerName) only sees how far you have come.", "\(partnerName) ser bare hvor langt du har kommet.")
    }

    var body: some View {
        Toggle(isOn: Binding(get: { enabled ?? false }, set: { value in Task { await save(value) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Label(tr("Show my weights", "Vis vekten min"), systemImage: enabled == true ? "eye" : "eye.slash")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .tint(ATHLTHTrainTogetherDesign.accent)
        .disabled(enabled == nil || saving)
        .frame(minHeight: 44)
        .accessibilityIdentifier("athlth-train-together-show-weights")
        .task(id: sourceID.uuidString + userID.uuidString) {
            enabled = await SharedWorkoutDetailConsentStore.sharesDetails(sourceID: sourceID, userID: userID)
        }
    }

    @MainActor private func save(_ value: Bool) async {
        guard !saving, let previous = enabled else { return }
        saving = true
        enabled = value
        failed = false
        defer { saving = false }
        guard await SharedWorkoutDetailConsentStore.setSharesDetails(value, sourceID: sourceID, userID: userID) else {
            enabled = previous
            failed = true
            return
        }
        await onChange?(value)
    }
}

/// Where the partner is right now, with the last set when they share weights.
struct TrainTogetherPartnerNowRow: View {
    let name: String
    let payload: SocialWorkoutLivePayload

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var current: SocialWorkoutLiveExerciseSnapshot? { payload.exercises?.first(where: \.current) }

    private var place: String? {
        if let current, !current.sets.isEmpty {
            let done = current.sets.filter { $0.resolved ?? $0.completed }.count
            let set = min(done + 1, current.sets.count)
            let position = done == current.sets.count
                ? tr("done", "ferdig") : tr("set \(set) of \(current.sets.count)", "sett \(set) av \(current.sets.count)")
            return "\(current.name) · \(position)"
        }
        return payload.progressItems?.first(where: \.current)?.title ?? payload.currentTitle
    }

    private var lastSet: String? {
        guard let set = current?.sets.last(where: \.completed) else { return nil }
        var parts: [String] = []
        if let weight = set.weightKilograms, weight > 0 {
            parts.append(weight.formatted(.number.precision(.fractionLength(0...2))) + " kg")
        }
        if let reps = set.reps { parts.append("\(reps) reps") }
        else if let seconds = set.durationSeconds { parts.append("\(seconds) s") }
        return parts.isEmpty ? nil : tr("Last set: ", "Siste sett: ") + parts.joined(separator: " × ")
    }

    var body: some View {
        if let place {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: payload.isResting == true ? "pause.circle" : "location.north.circle")
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(name): \(place)").font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    if let lastSet { Text(lastSet).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("athlth-train-together-partner-now")
        }
    }
}

/// The standing while both are still training. It only uses what each athlete
/// shows the other. The final result is still confirmed by each of them.
enum TrainTogetherLiveScore {
    static func basis(_ payload: SharedWorkoutActionPayload) -> String? {
        if payload.competitionCardioBasis == "distance" { return "distance" }
        guard payload.wholeWorkout == true || payload.competitionOccurrenceID != nil else { return nil }
        let basis = payload.metric == "cooperative" ? payload.teamBasis : payload.metric
        return ["reps", "volume", "weight"].contains(basis) ? basis : nil
    }

    /// Nil when the athlete does not show the numbers, zero before the first set.
    static func value(basis: String, exercises: [SocialWorkoutLiveExerciseSnapshot],
                      distance: Double?, occurrence: UUID?) -> Double? {
        if basis == "distance" { return distance.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
        let sets = exercises.filter { occurrence == nil || $0.occurrenceID == occurrence }
            .flatMap(\.sets).filter { $0.completed && $0.counts != false }
        guard !sets.isEmpty else { return 0 }
        guard sets.contains(where: { $0.reps != nil || $0.weightKilograms != nil || $0.durationSeconds != nil })
        else { return nil }
        switch basis {
        // Counted like the final result: per side is one repetition.
        case "reps": return Double(sets.reduce(0) { $0 + ($1.reps ?? 0) })
        case "volume":
            return sets.reduce(0) { $0 + ($1.weightKilograms ?? 0) * Double(($1.reps ?? 0) * ($1.sides ?? 1)) }
        case "weight": return sets.compactMap(\.weightKilograms).max() ?? 0
        default: return nil
        }
    }

    static func text(_ value: Double, basis: String) -> String {
        switch basis {
        case "reps": return "\(Int(value)) reps"
        case "distance": return (value / 1000).formatted(.number.precision(.fractionLength(2))) + " km"
        default: return value.formatted(.number.precision(.fractionLength(0...1))) + " kg"
        }
    }
}

struct TrainTogetherLiveScoreCard: View {
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let action: SharedWorkoutAction
    let basis: String
    let partnerName: String
    let own: SocialWorkoutLivePayload?
    let partner: SocialWorkoutLivePayload?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var occurrence: UUID? { action.payload.competitionOccurrenceID }

    /// My own numbers come from this phone, also when I hide them.
    private var mine: Double? {
        let exercises = strength.activeWorkout.map {
            SocialWorkoutCompanionStore.exerciseSnapshots($0, currentExerciseIndex: -1, currentSetIndex: -1, details: true)
        } ?? own?.exercises ?? []
        return TrainTogetherLiveScore.value(basis: basis, exercises: exercises,
                                            distance: own?.distanceMeters, occurrence: occurrence)
    }

    private var theirs: Double? {
        partner.flatMap {
            TrainTogetherLiveScore.value(basis: basis, exercises: $0.exercises ?? [],
                                         distance: $0.distanceMeters, occurrence: occurrence)
        }
    }

    var body: some View {
        let mine = mine, theirs = theirs
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(action.payload.title, systemImage: "trophy")
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 4)
                Text(tr("Result", "Resultat")).font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            }
            if action.payload.metric == "cooperative", let target = action.payload.target, target > 0 {
                let total = (mine ?? 0) + (theirs ?? 0)
                ProgressView(value: min(1, total / target)).tint(ATHLTHTrainTogetherDesign.accent)
                Text(tr("\(TrainTogetherLiveScore.text(total, basis: basis)) of \(TrainTogetherLiveScore.text(target, basis: basis))",
                        "\(TrainTogetherLiveScore.text(total, basis: basis)) av \(TrainTogetherLiveScore.text(target, basis: basis))"))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            } else {
                HStack {
                    score(tr("You", "Du"), mine, leads: leads(mine, theirs))
                    Spacer()
                    score(partnerName, theirs, leads: leads(theirs, mine))
                }
            }
            if theirs == nil {
                Text(tr("\(partnerName) does not show weights and reps.", "\(partnerName) viser ikke vekt og reps."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-train-together-live-score")
    }

    private func leads(_ one: Double?, _ other: Double?) -> Bool {
        guard let one, let other else { return false }
        return one > other
    }

    private func score(_ name: String, _ value: Double?, leads: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(name).font(.caption2).lineLimit(1)
                if leads {
                    Image(systemName: "crown.fill").font(.caption2)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .accessibilityLabel(tr("In the lead", "Leder"))
                }
            }
            Text(value.map { TrainTogetherLiveScore.text($0, basis: basis) } ?? "–")
                .font(.headline.monospacedDigit())
        }
    }
}

/// The same choice after the workout. Turning it on also sends the finished
/// sets, because the server never stored them while it was off.
struct TrainTogetherSummarySharing: View {
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var session: AppSessionStore
    let sessionID: UUID
    let sourceID: UUID
    let userID: UUID
    let partnerName: String
    /// Finds the athlete's own recording of this shared workout.
    let matches: (StrengthWorkoutLog) -> Bool
    /// The compact version only shows the choice.
    var showsComparison = true
    @StateObject private var companion = SocialWorkoutCompanionStore()
    @State private var log: StrengthWorkoutLog?
    @Environment(\.scenePhase) private var scenePhase

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    /// My own row always shows my own numbers.
    private var states: [SocialWorkoutLiveStateRecord] {
        companion.liveStates.filter { $0.sessionID == sessionID }.map { state in
            guard state.userID == userID, let log else { return state }
            var payload = state.payload
            payload.exercises = SocialWorkoutCompanionStore.exerciseSnapshots(
                log, currentExerciseIndex: -1, currentSetIndex: -1, details: true)
            return SocialWorkoutLiveStateRecord(sessionID: state.sessionID, userID: state.userID,
                displayNameSnapshot: state.displayNameSnapshot, workoutKind: state.workoutKind,
                payload: payload, updatedAt: state.updatedAt)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if log != nil {
                TrainTogetherDetailSharingToggle(sourceID: sourceID, userID: userID, partnerName: partnerName) { enabled in
                    if enabled, let log {
                        await companion.publishStrength(sessionID: sessionID, userID: userID,
                            displayName: session.profile.displayName, workout: log,
                            currentExerciseIndex: -1, currentSetIndex: -1, isResting: false)
                    }
                    if showsComparison { await companion.refresh(sessionID: sessionID, includeChat: false) }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 16))
            }
            if showsComparison {
                SharedWorkoutExerciseOverview(states: states, viewerID: userID, finished: true)
            }
        }
        .task(id: strength.workoutHistoryRevision) { log = strength.workoutHistory.first(where: matches) }
        .task(id: showsComparison && scenePhase == .active ? sessionID : nil) {
            guard showsComparison, scenePhase == .active else { return }
            // The partner may turn theirs on while this summary is open.
            while !Task.isCancelled {
                await companion.refresh(sessionID: sessionID, includeChat: false)
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
            }
        }
    }
}
