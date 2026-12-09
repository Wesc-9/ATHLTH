import Foundation

/// Canonical navigation contract for the plan-creation experience.
/// Both simple and advanced modes create the same persisted TrainingPlan.
enum ATHLTHPlanJourneyStep: Int, CaseIterable {
    case mode
    case goal
    case basics
    case source
    case profile // Legacy draft stage; new plans skip this question screen.
    case approach
    case week
    case review
    // Dedicated goal-creation screen before plan schedule; appended so legacy
    // raw step values remain stable for old drafts and test fixtures.
    case goalDetails
}

enum ATHLTHPlanJourney {
    static func sequence(advanced: Bool) -> [ATHLTHPlanJourneyStep] {
        // Keep the old argument for source compatibility; both stored
        // profile types now enter and edit through the same journey.
        [.goal, .goalDetails, .basics, .week, .review]
    }

    static func displayedCount(advanced: Bool) -> Int {
        // Goal creation has a dedicated step before schedule setup. The
        // planning method remains part of the setup page.
        sequence(advanced: advanced).count
    }

    static func position(
        of step: ATHLTHPlanJourneyStep,
        advanced: Bool
    ) -> Int? {
        let index = sequence(advanced: advanced)
            .firstIndex(of: step)
            .map { $0 + 1 }
        return index
    }

    /// Resume only known stages. Unrecognized legacy values fall back to
    /// the mode choice instead of silently dropping the entire draft.
    static func restoredStep(_ stored: String, advanced: Bool) -> ATHLTHPlanJourneyStep {
        guard let candidate = ATHLTHPlanJourneyStep.allCases.first(where: {
            String(describing: $0) == stored
        }) else { return .goal }
        // Migrate old planning-method and profile screens into the new
        // combined setup, keeping chosen day/week preferences in the draft.
        if candidate == .mode { return .goal }
        if candidate == .profile || candidate == .approach {
            return .basics
        }
        // Source is retained as a valid legacy branch; it is not in today's
        // standard simple/advanced progression.
        if candidate == .source { return .source }
        return sequence(advanced: advanced).contains(candidate) ? candidate : .goal
    }

    static func next(
        after step: ATHLTHPlanJourneyStep,
        advanced: Bool
    ) -> ATHLTHPlanJourneyStep? {
        let path = sequence(advanced: advanced)
        guard let position = path.firstIndex(of: step),
              position + 1 < path.count else {
            return nil
        }
        return path[position + 1]
    }

    static func previous(
        before step: ATHLTHPlanJourneyStep,
        advanced: Bool
    ) -> ATHLTHPlanJourneyStep? {
        let path = sequence(advanced: advanced)
        guard let position = path.firstIndex(of: step),
              position > 0 else {
            return nil
        }
        return path[position - 1]
    }
}


/// An iOS background/foreground transition is not a navigation event.
/// If the SwiftUI hierarchy is still mounted, the exact current card,
/// sheet, scroll position and nested picker must remain untouched.
/// Only a cold scene mount or an actually dismissed sheet may be recovered.
enum ATHLTHPlanEditorContinuityPolicy {
    static func shouldRestore(
        coldMount: Bool,
        unexpectedlyDismissed: Bool,
        editorIsPresented: Bool
    ) -> Bool {
        !editorIsPresented && (coldMount || unexpectedlyDismissed)
    }

    static func shouldKeepNestedEditor(
        sceneIsActive: Bool,
        incomingSelectionIsNil: Bool
    ) -> Bool {
        !sceneIsActive && incomingSelectionIsNil
    }
}

/// Serializes native iPad sheet transitions, including the interval between
/// a nil binding and UIKit's actual dismissal callback.
enum ATHLTHPlanModalTransitionPolicy {
    enum Action: Equatable { case none, present, dismiss }
    enum WakeRoute: Equatable { case none, exercise, running, auxiliary(String) }

    static func wakeRoute(actuallyBackgrounded: Bool, hasVisibleMenu: Bool,
                          exercise: Bool, running: Bool, auxiliary: String?) -> WakeRoute {
        guard actuallyBackgrounded, !hasVisibleMenu else { return .none }
        if exercise { return .exercise }
        if running { return .running }
        if let auxiliary { return .auxiliary(auxiliary) }
        return .none
    }
    static func action(requestedID: String?, inFlightID: String?, isPresented: Bool) -> Action {
        if let inFlightID {
            return isPresented && requestedID != inFlightID ? .dismiss : .none
        }
        return requestedID == nil || isPresented ? .none : .present
    }
}
