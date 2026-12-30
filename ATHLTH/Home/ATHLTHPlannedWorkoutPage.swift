import SwiftUI

/// What the athlete chose on the page of a planned workout.
enum ATHLTHPlannedWorkoutAction: Equatable {
    case start(WorkoutCaptureDevice)
    case sendToWatch
    case startLater(seconds: TimeInterval)
    case startLaterOnWatch
    case resume
    case openPlan(UUID)
    case delete

    /// Everything but deleting shows something from the shared engine.
    var opensEngine: Bool { self != .delete }
}

/// Another tab asks the one engine for planned workouts to act.
struct ATHLTHPlannedWorkoutRequest: Identifiable, Equatable {
    let id = UUID()
    let ownerID: UUID
    let workoutID: UUID
    let action: ATHLTHPlannedWorkoutAction
}

extension AppSessionStore {
    /// The plan that holds a workout, the active one first.
    func planID(containing workoutID: UUID) -> UUID? {
        plansForLookup.first { plan in
            plan.weeks.flatMap(\.days).flatMap(\.sessions).contains { $0.id == workoutID }
        }?.id
    }

    func workoutInPlan(_ workoutID: UUID) -> PlannedSession? {
        plansForLookup.flatMap(\.weeks).flatMap(\.days).flatMap(\.sessions)
            .first { $0.id == workoutID }
    }

    private var plansForLookup: [TrainingPlan] {
        [activePlan].compactMap { $0 } + scheduledPlans
    }
}

/// The one page for a planned workout, wherever it is opened. It decides what
/// can be done and never records anything itself.
struct ATHLTHPlannedWorkoutPage: View {
    let workout: PlannedSession
    /// The invitation of a workout with others has been withdrawn.
    var isWithdrawn = false
    let perform: (ATHLTHPlannedWorkoutAction) -> Void

    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var workoutMirroring: WorkoutMirroringStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore

    private var planID: UUID? {
        session.planID(containing: workout.id)
    }

    private var isCompleted: Bool {
        if session.recordedTimes(for: workout.id)?.endedAt != nil { return true }
        guard let planID else { return false }
        return session.isPlanSessionCompleted(
            planID: planID, sessionID: workout.id,
            healthWorkouts: health.workouts, strengthHistory: strengthWorkout.workoutHistory)
    }

    private var isCancelled: Bool {
        if isWithdrawn || workout.cancelledAt != nil { return true }
        return planID.map { session.isPlanSessionSkipped(planID: $0, sessionID: workout.id) } ?? false
    }

    private var isOngoing: Bool {
        let owner = session.profile.userID
        if phoneWorkout.recordingAccountID == owner,
           phoneWorkout.active?.plannedSessionID == workout.id { return true }
        if strengthWorkout.recordingAccountID == owner,
           strengthWorkout.activeWorkout?.plannedSessionID == workout.id { return true }
        return ATHLTHStructuredCaptureAdmission.activeWorkoutID == workout.id
            || workoutMirroring.matchesCalendarWorkout(workout.id, owner: owner)
    }

    /// The Watch is recording it, but its live view is not on this iPhone.
    private var isOnWatch: Bool {
        guard let times = session.recordedTimes(for: workout.id), times.endedAt == nil else { return false }
        return times.startedOnWatch && watchConnection.hasActiveWatchWorkout
    }

    var body: some View {
        let completed = isCompleted
        let cancelled = isCancelled
        let canResume = session.signedIn && !completed && !cancelled && isOngoing
        if workout.trainTogetherMode != nil {
            NavigationStack {
                PlannedWorkoutLobbyView(workout: workout, onStartWorkout: { _, device in
                    perform(.start(device))
                }, calendarOverview: true, onResumeWorkout: canResume ? { perform(.resume) } : nil)
            }
        } else {
            overview(completed: completed, cancelled: cancelled, canResume: canResume)
        }
    }

    private func overview(completed: Bool, cancelled: Bool, canResume: Bool) -> some View {
        let plan = planID
        let canDelete = !completed && !cancelled && !PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout(workout)
        return HomeDailyRecommendedWorkoutSheet(
            workout: workout,
            isPlanWorkout: plan != nil,
            canStartWithWatch: watchConnection.isReady,
            onOpenPlannedWorkout: { if let plan { perform(.openPlan(plan)) } },
            onStartOnPhone: { perform(.start(.iPhone)) },
            onStartOnWatch: { perform(.start(.appleWatch)) },
            onSendToWatch: { perform(.sendToWatch) },
            onDelayOnPhone: { perform(.startLater(seconds: $0)) },
            onDelayOnWatch: { perform(.startLaterOnWatch) },
            isCalendarWorkout: true,
            // An attempt that was never finished does not lock the workout.
            canStart: !completed && !cancelled && !canResume && !isOnWatch && !workout.isExplicitRestDay,
            isCancelled: cancelled,
            isCompleted: completed,
            isBeingRecorded: isOnWatch,
            onResume: canResume ? { perform(.resume) } : nil,
            calendarPlanID: plan,
            onDelete: canDelete ? { perform(.delete) } : nil
        )
    }
}
