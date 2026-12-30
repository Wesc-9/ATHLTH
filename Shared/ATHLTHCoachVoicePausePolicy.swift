import Foundation

/// Pauses routine/structured Audio Coach speech without changing independent
/// Route Guardian, target or Ghost voice choices and without gating haptics,
/// timers, HealthKit capture or location recording.
enum ATHLTHCoachVoicePausePolicy {
    static func allowsSpeech(
        coachEnabled: Bool,
        speechPaused: Bool,
        priority: ATHLTHGuidancePriority
    ) -> Bool {
        switch priority {
        case .routineCoach, .structuredStep:
            return coachEnabled && !speechPaused
        case .targetCritical:
            // Zones, pace and countdowns are Audio Coach too. A mute during the
            // workout keeps them, but a coach that is off never speaks.
            return coachEnabled
        case .ghostPeriodic, .ghostImportant, .routeCritical:
            // Ghost and navigation are add-ons of their own. They are only
            // asked to speak when they are on for this workout.
            return true
        }
    }
}
