import Foundation

/// Shared preflight guard before appending intervals to a live iPhone/Watch run.
/// When free running, both "start now" and "queue for manual start"
/// are valid. An active structured block cannot be replaced, only queued.
enum ATHLTHRunningWorkoutAppendPolicy {
    /// Free running already counts toward total time and distance. Do not
    /// insert the template's suggested warm-up as a second workout phase.
    static func stepsAfterExistingFreeRun(
        _ steps: [WatchRunningWorkoutStep]
    ) -> [WatchRunningWorkoutStep] {
        Array(steps.drop(while: { $0.phase == "warmup" }))
    }

    /// One explicit, unbounded free segment; only the original recorder
    /// supplies elapsed seconds/meters. No new HealthKit session or timer.
    static func freeRunningStage(walking: Bool = false) -> WatchRunningWorkoutStep {
        WatchRunningWorkoutStep(
            id: UUID(),
            title: ATHLTHLocalization.choose(
                english: walking ? "Free walking" : "Free running",
                norwegian: walking ? "Fri gåing" : "Fri løping"
            ),
            measure: .open,
            distanceMeters: nil,
            durationSeconds: nil,
            intensityText: nil,
            phase: "free"
        )
    }

    static func transitionStage() -> WatchRunningWorkoutStep {
        WatchRunningWorkoutStep(
            id: UUID(),
            title: ATHLTHLocalization.choose(english: "Between exercises", norwegian: "Pause mellom øvelser"),
            measure: .open, distanceMeters: nil, durationSeconds: nil,
            intensityText: nil, phase: "rest", manuallyAdvance: true,
            isLiveExerciseTransition: true
        )
    }

    static func exercisePauseStage() -> WatchRunningWorkoutStep {
        var step = transitionStage()
        step.title = ATHLTHLocalization.choose(english: "Exercise paused", norwegian: "Øvelsen er pauset")
        step.isLiveExerciseTransition = nil
        step.isLiveExercisePause = true
        return step
    }

    static func canBeginLivePause(steps: [WatchRunningWorkoutStep], index: Int,
                                  complete: Bool, awaitingStart: Bool) -> Bool {
        steps.count <= 148 && canBeginLiveTransition(
            steps: steps, index: index, complete: complete, awaitingStart: awaitingStart)
    }

    /// This first integration is deliberately limited to open free stages
    /// without queued work, so prescribed/competitive steps cannot be skipped.
    static func canBeginLiveTransition(steps: [WatchRunningWorkoutStep], index: Int,
                                       complete: Bool, awaitingStart: Bool) -> Bool {
        guard !complete, !awaitingStart, steps.count < 150 else { return false }
        if steps.isEmpty { return index == 0 }
        guard index == steps.count - 1, let current = steps.last else { return false }
        return current.measure == .open && current.phase == "free" &&
            current.isLiveExerciseTransition != true && current.isLiveExercisePause != true
    }

    static func supportsLiveAppend(_ kind: WatchWorkoutKind) -> Bool {
        kind == .running || kind == .walking
    }

    /// A walking part has one explicit time or distance target, not a
    /// running template or a change to the original HealthKit activity.
    static func walkingPart(durationSeconds: Double?, distanceMeters: Double?) -> WatchRunningWorkoutTransfer? {
        guard (durationSeconds != nil) != (distanceMeters != nil) else { return nil }
        let title = ATHLTHLocalization.choose(english: "Walking interval", norwegian: "Gåintervall")
        let step = WatchRunningWorkoutStep(
            id: UUID(), title: title, measure: durationSeconds != nil ? .time : .distance,
            distanceMeters: distanceMeters, durationSeconds: durationSeconds,
            intensityText: nil, phase: "interval"
        )
        guard canAppend(hasInProgressStructuredSteps: false, startNow: false, steps: [step]) else { return nil }
        return WatchRunningWorkoutTransfer(title: title, steps: [step])
    }

    static func canAppend(
        hasInProgressStructuredSteps: Bool,
        startNow: Bool,
        steps: [WatchRunningWorkoutStep]
    ) -> Bool {
        guard !steps.isEmpty, steps.count <= 150 else { return false }

        guard steps.allSatisfy({ step in
            switch step.measure {
            case .time:
                return step.durationSeconds.map {
                    $0.isFinite && (15...7_200).contains($0)
                } == true
            case .distance:
                return step.distanceMeters.map {
                    $0.isFinite && (10...100_000).contains($0)
                } == true
            case .open:
                return true
            }
        }) else { return false }

        // Free running has no active structured block: selecting intervals
        // must be allowed to queue an OPEN phase until the user taps Next.
        // An existing structured workout may only accept queued additions.
        return !hasInProgressStructuredSteps || !startNow
    }
}
