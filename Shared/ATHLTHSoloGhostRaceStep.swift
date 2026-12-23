import Foundation

extension WatchRunningWorkoutTransfer {
    /// The step that is the actual race. A warm-up may come before it.
    var soloGhostStepIndex: Int? {
        guard soloGhostRace == true else { return nil }
        return steps.firstIndex { $0.ghostPaceSecondsPerKilometer != nil }
    }
}
