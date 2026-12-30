import SwiftUI

/// Editing a workout that is already in the calendar. The same builder as for
/// a new workout, and nothing changes before «Lagre endringer».
struct ATHLTHPlannedWorkoutEditor: View {
    let workout: PlannedSession
    let ownerID: UUID
    let fallbackDate: Date
    /// A workout in a training plan keeps its day.
    let isInPlan: Bool
    let onSave: (PlannedSession, Date) -> Bool

    @State private var start: Date

    init(workout: PlannedSession, ownerID: UUID, fallbackDate: Date, isInPlan: Bool,
         onSave: @escaping (PlannedSession, Date) -> Bool) {
        self.workout = workout
        self.ownerID = ownerID
        self.fallbackDate = fallbackDate
        self.isInPlan = isInPlan
        self.onSave = onSave
        _start = State(initialValue: workout.scheduledStart ?? fallbackDate)
    }

    var body: some View {
        let recipe = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
        let title = workout.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let extras = ATHLTHWorkoutPlannerExtras(
            gearIDs: workout.gearIDs,
            spotifyPlaylist: workout.spotifyPlaylist,
            spotifyAutoplayOnStart: workout.spotifyAutoplayOnStart,
            spotifyIntervalTrack: workout.spotifyIntervalTrack,
            audioCoachConfiguration: workout.audioCoachConfiguration,
            routeAlertConfiguration: workout.routeAlertConfiguration,
            ghostTargetDurationSeconds: workout.ghostTargetDurationSeconds,
            ghostUpdates: workout.ghostUpdates,
            intervalGhostConfiguration: recipe.compactMap(\.intervalGhostConfiguration).first
        )
        WorkoutTemplateBuilderView(
            initialTitle: title.isEmpty ? workout.kind.title : workout.title,
            initialBlocks: recipe,
            initialRouteID: workout.routeID,
            initialDurationOverrideMinutes: workout.durationMinutes,
            initialExtras: extras,
            draftContext: "calendar-edit.\(ownerID.uuidString).\(workout.id.uuidString)",
            sourceTemplateID: workout.workoutTemplateID,
            plannedDate: workout.scheduledStart ?? fallbackDate,
            initialActivity: ATHLTHPlannedWorkoutType.from(workout),
            initialStudioAdvanced: recipe.contains(where: { $0.groupKind != nil || $0.individualSetTargets != nil }),
            onScheduledTimeChanged: { start = $0 },
            onAddStandalone: { edited in onSave(edited, start) },
            onValidateSave: { _ in
                guard isInPlan, !Calendar.current.isDate(start, inSameDayAs: workout.scheduledStart ?? fallbackDate)
                else { return nil }
                return ATHLTHLocalization.choose(
                    english: "Use Move workout to change the day of a workout in a training plan.",
                    norwegian: "Bruk Flytt økt for å endre dagen til en økt i treningsplanen."
                )
            },
            saveButtonTitle: ATHLTHLocalization.choose(english: "Save changes", norwegian: "Lagre endringer")
        )
    }
}

extension PlannedSession {
    /// The same planned workout with what the editor changed. Its identity,
    /// invitation, reminders and notes stay as they were.
    func applyingCalendarEdit(_ edited: PlannedSession, start: Date) -> PlannedSession {
        var updated = self
        updated.title = edited.title
        updated.kind = edited.kind
        updated.workoutCategory = edited.workoutCategory
        updated.durationMinutes = edited.durationMinutes
        updated.routeID = edited.routeID
        updated.scheduledStart = start
        updated.workoutBlocks = edited.workoutBlocks
        updated.exercises = edited.exercises
        updated.runningWorkout = nil
        updated.runningWorkouts = nil
        updated.gearIDs = edited.gearIDs
        updated.spotifyPlaylist = edited.spotifyPlaylist
        updated.spotifyAutoplayOnStart = edited.spotifyAutoplayOnStart
        updated.spotifyIntervalTrack = edited.spotifyIntervalTrack
        updated.audioCoachConfiguration = edited.audioCoachConfiguration
        updated.routeAlertConfiguration = edited.routeAlertConfiguration
        updated.ghostTargetDurationSeconds = edited.ghostTargetDurationSeconds
        updated.ghostUpdates = edited.ghostUpdates
        return updated
    }
}
