import Foundation

/// Unconfirmed intervals are not part of the workout timeline.
struct ATHLTHPendingIntervalFormatDraft: Codable, Identifiable {
    static let presentationKey = "newIntervalFormat"

    let id: UUID
    let phase: WorkoutPhaseKind
    let recipe: [WorkoutTemplateBlock]

    func canResume(in committed: [WorkoutTemplateBlock]) -> Bool {
        !committed.contains { $0.groupID == id } &&
            recipe.contains { $0.kind == .run && !$0.isRestOrActiveRecovery } &&
            recipe.allSatisfy { $0.groupID == id && $0.groupKind == .intervals }
    }
}

/// A draft is scoped to the signed-in athlete and its workout editor path.
/// Do not discard a real draft because ephemeral step IDs, source recipes or
/// the plan's optimistic-lock version change while the app is not running.
enum ATHLTHWorkoutDraftRecoveryPolicy {
    /// "Start from scratch" is an explicit new-workout action, not a request
    /// to edit a previously cached draft. A chosen activity is only metadata;
    /// ignore any implicit activity seed and start with no timeline sections.
    /// Imported/saved workouts and focused edits must retain their content.
    static func beginsNewStandaloneScratch(
        initialTitle: String,
        selectedActivity: ATHLTHPlannedWorkoutType?,
        createsStandalone: Bool,
        sourceTemplateID: UUID?,
        initialRouteID: UUID?,
        focusedBlockIndex: Int?,
        focusedExecutionStepIndex: Int?,
        opensFocusedEditor: Bool
    ) -> Bool {
        createsStandalone &&
            selectedActivity != nil &&
            initialTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            sourceTemplateID == nil &&
            initialRouteID == nil &&
            focusedBlockIndex == nil &&
            focusedExecutionStepIndex == nil &&
            !opensFocusedEditor
    }

    static func accepts(
        storedSignature: String,
        currentSignature: String,
        context: String,
        storedSourceTitle: String?,
        currentSourceTitle: String,
        storedSourceID: UUID?,
        currentSourceID: UUID?,
        savedAt: Date,
        now: Date = Date()
    ) -> Bool {
        // Identical generated signatures must not override saved source identity.
        guard storedSourceID == nil || storedSourceID == currentSourceID,
              savedAt <= now.addingTimeInterval(60 * 5) else { return false }
        if storedSignature == currentSignature { return true }

        // A changed source can be intentional. Only recover a mismatched
        // signature when this is a recent draft of the same editor context.
        guard savedAt <= now.addingTimeInterval(60 * 5),
              savedAt >= now.addingTimeInterval(-30 * 24 * 3_600)
        else { return false }
        guard storedSourceID == nil || storedSourceID == currentSourceID else {
            return false
        }

        // Advanced Plan Studio uses a stable plan draft UUID rather than
        // the older "plan-" prefix. A recreated editor can have a different
        // initial title/recipe because the parent plan saved independently.
        // The UUID + week/day/workout context is the stable identity here.
        let scopedNewProgram = context.hasPrefix("new-program-") &&
            UUID(uuidString: String(
                context.dropFirst("new-program-".count).prefix(36)
            )) != nil
        let scoped = context.hasPrefix("plan-") ||
            context.hasPrefix("catalog-copy-") ||
            context.hasPrefix("coach-") ||
            scopedNewProgram
        if scoped { return true }

        // The shared scratch editor is reused across unrelated workouts:
        // never silently replace a different explicitly selected source.
        if let storedSourceTitle {
            return storedSourceTitle == currentSourceTitle
        }
        // v1 drafts did not store the source title separately. Its old
        // signature begins with the original title followed by '|'.
        // Allow an older personal draft to survive this app update.
        if !currentSourceTitle.isEmpty {
            return storedSignature.hasPrefix(currentSourceTitle + "|")
        }
        return currentSourceID == nil
    }

    /// The plan/day/workout key already identifies the source of truth.
    /// The plan's revision number is intentionally *not* part of the identity:
    /// a passive sync must not erase unsaved exercises or intervals.
    static func canRestorePlanDraft(
        storedVersion: Int,
        currentVersion: Int,
        hasActualWorkout: Bool
    ) -> Bool {
        // Preserve an unsaved same-editor draft across passive plan refreshes.
        // The actual save still enforces the latest plan version.
        hasActualWorkout && storedVersion >= 0 && currentVersion >= 0
    }
}
