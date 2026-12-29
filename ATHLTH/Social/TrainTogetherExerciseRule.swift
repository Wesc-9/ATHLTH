import SwiftUI

/// One strength exercise, reduced to what the shared exercise order needs.
struct TrainTogetherExerciseStep: Equatable {
    var index: Int
    var groupID: UUID? = nil
    var occurrenceID: UUID? = nil
    var done: Bool
}

struct TrainTogetherPartnerSteps: Equatable {
    let userID: UUID
    let name: String
    let currentIndex: Int?
    let steps: [TrainTogetherExerciseStep]
}

/// How athletes move through a shared strength workout. "Free" lets everyone
/// choose their own order; "one at a time" opens the next exercise when all of
/// them have finished the current one.
enum TrainTogetherExerciseRule {
    static let oneAtATime = "oneAtATime"

    static func applies(to workout: PlannedSession) -> Bool {
        !workout.exercises.isEmpty || workout.resolvedWorkoutBlocks.contains { $0.kind == .exercise }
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
                let match = partner.steps.first { $0.occurrenceID != nil && $0.occurrenceID == own.occurrenceID }
                    ?? partner.steps.first { $0.index == index }
                // An exercise they do not have never holds anyone back.
                return match.map { !$0.done } ?? false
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
                        done: !exercise.sets.isEmpty && exercise.sets.allSatisfy { $0.resolved ?? $0.completed }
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

/// The rule as shown in the shared room, where changing it is an ordinary edit
/// that both athletes approve again.
struct TrainTogetherExerciseRuleCard: View {
    let waits: Bool
    let canChange: Bool
    var disabled = false
    let onChange: (Bool) -> Void

    private var freeTitle: String { ATHLTHLocalization.choose(english: "Free order", norwegian: "Fritt") }
    private var togetherTitle: String {
        ATHLTHLocalization.choose(english: "One at a time", norwegian: "Én øvelse av gangen")
    }

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 8) {
            Text(ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelsene")).font(.headline)
            if canChange {
                Picker(ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelsene"),
                       selection: Binding(get: { waits }, set: { onChange($0) })) {
                    Text(freeTitle).tag(false)
                    Text(togetherTitle).tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(disabled)
            } else {
                Text(waits ? togetherTitle : freeTitle).font(.subheadline.weight(.semibold))
            }
            Text(waits
                ? ATHLTHLocalization.choose(
                    english: "The next exercise opens when you have both finished.",
                    norwegian: "Neste øvelse åpnes når begge er ferdige.")
                : ATHLTHLocalization.choose(
                    english: "Each of you takes the exercises in any order.",
                    norwegian: "Hver tar øvelsene i den rekkefølgen man vil."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
