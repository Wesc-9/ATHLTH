import SwiftUI

/// Shows the exact Home recommendation without changing its workout or
/// start-flow semantics. The execution actions remain in the pinned footer.
struct HomeDailyRecommendedWorkoutSheet: View {
    let workout: PlannedSession
    let isPlanWorkout: Bool
    let canStartWithWatch: Bool
    let onOpenPlannedWorkout: () -> Void
    let onStartOnPhone: () -> Void
    let onStartOnWatch: () -> Void
    var onSendToWatch: (() -> Void)? = nil
    var onDelayOnPhone: ((TimeInterval) -> Void)? = nil
    var onDelayOnWatch: (() -> Void)? = nil

    var isCalendarWorkout = false
    var canStart = true
    var isCancelled = false
    var isCompleted = false
    var onResume: (() -> Void)? = nil
    var onChooseDevice: (() -> Void)? = nil
    var calendarPlanID: UUID? = nil
    var opensStandaloneDetailsInline = false
    @State private var showingStandaloneDetails = false
    var onEdit: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    @State private var confirmingDeletion = false
    @State private var confirmingCancellation = false
    @State private var editedWorkout: PlannedSession?
    @State private var editWasSaved = false

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var calendarSession: AppSessionStore
    private var calendarRoutes: [TrainingRoute] { calendarSession.savedRoutes }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var planIDForEditing: UUID? {
        calendarPlanID ?? HomeWeeklyProgressCalendar.containingPlanID(for: workout, in: calendarSession.activePlan)
    }

    private func liveRecord() -> PlannedSession? {
        if let planID = planIDForEditing {
            return calendarSession.trainingPlan(withID: planID)?.weeks.flatMap(\.days)
                .flatMap(\.sessions).first { $0.id == workout.id }
        }
        return calendarSession.standalonePlannedSessions.first { $0.id == workout.id }
    }

    /// Everything that is still ahead can be changed. A workout with others is
    /// changed in its own invitation, so that everyone sees it.
    private var canEditHere: Bool {
        guard calendarSession.signedIn, isCalendarWorkout, !isCompleted, !isCancelled, onResume == nil,
              !workout.isExplicitRestDay, workout.trainTogetherMode == nil, workout.cancelledAt == nil,
              !PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout(workout),
              ATHLTHStructuredCaptureAdmission.activeWorkoutID != workout.id,
              calendarSession.recordedTimes(for: workout.id) == nil else { return false }
        return liveRecord() != nil
    }

    private func beginEditing() {
        if let onEdit {
            onEdit()
            dismiss()
        } else {
            editedWorkout = liveRecord()
        }
    }

    private func save(_ edited: PlannedSession, start: Date, original: PlannedSession) -> Bool {
        guard canEditHere, let live = liveRecord(), live == original else { return false }
        let updated = live.applyingCalendarEdit(edited, start: start)
        if let planID = planIDForEditing {
            calendarSession.updateSession(updated, inPlan: planID)
        } else {
            calendarSession.updateStandalonePlannedSession(updated)
        }
        editWasSaved = liveRecord() == updated
        return editWasSaved
    }

    private var isEndurance: Bool { workout.kind == .running || workout.kind == .walking }

    private var exercisesCard: some View {
        ATHLTHTrainTogetherSurface {
            HStack {
                Text(isEndurance ? tr("The workout", "Slik er økten") : tr("Exercises", "Øvelser"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if onEdit != nil || canEditHere {
                    Button(action: beginEditing) {
                        Label(tr("Edit", "Rediger"), systemImage: "pencil")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-planned-workout-edit")
                }
            }
            ATHLTHLobbyExerciseCard(workout: workout, routes: calendarRoutes, flatPresentation: true) { EmptyView() }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button(action: {
                        if isCalendarWorkout && opensStandaloneDetailsInline { showingStandaloneDetails = true }
                        else if isCalendarWorkout { onOpenPlannedWorkout(); dismiss() } else { dismiss() }
                    }) {
                        Image(systemName: isCalendarWorkout ? "list.bullet.rectangle" : "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.ink)
                            .frame(width: 42, height: 42)
                            .background(
                                ATHLTHPlanDesign.selectedSurface,
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isCalendarWorkout ? tr("Workout details", "Øktdetaljer") : tr("Close", "Lukk"))

                    Spacer(minLength: 0)

                    Text(isCancelled
                        ? tr("Cancelled workout", "Avlyst treningsøkt")
                        : isCalendarWorkout
                            ? tr("Planned workout", "Planlagt treningsøkt")
                            : tr("Recommended workout", "Anbefalt treningsøkt"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Spacer(minLength: 0)
                    // Calendar actions are distinct: edit, cancel and delete.
                    // Never display these controls for a completed workout.
                    if isCalendarWorkout {
                        Button(tr("Done", "Ferdig")) { dismiss() }.font(.subheadline.weight(.semibold))
                    }
                    if onEdit != nil || canEditHere || onCancel != nil || onDelete != nil {
                        Menu {
                            if onEdit != nil || canEditHere {
                                Button(action: beginEditing) {
                                    Label(tr("Edit workout", "Rediger økt"),
                                          systemImage: "pencil")
                                }
                            }
                            if onCancel != nil {
                                Button {
                                    confirmingCancellation = true
                                } label: {
                                    Label(tr("Cancel workout", "Avlys økt"),
                                          systemImage: "calendar.badge.minus")
                                }
                            }
                            if onDelete != nil && !PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout(workout) {
                                Button(role: .destructive) {
                                    confirmingDeletion = true
                                } label: {
                                    Label(tr("Delete workout", "Slett økt"),
                                          systemImage: "trash")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .foregroundStyle(ATHLTHTrainDesign.ink)
                                .frame(width: 42, height: 42)
                        }
                        .accessibilityLabel(tr("Workout actions", "Økthandlinger"))
                    } else {
                        Color.clear.frame(width: 42, height: 42).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 7)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HomeDailyRecommendedWorkoutHero(workout: workout, isCalendarWorkout: isCalendarWorkout, isCancelled: isCancelled)

                        if isCalendarWorkout && !isPlanWorkout {
                            PlannedWorkoutWithdrawalButton(workout: workout)
                        }

                        if isCalendarWorkout {
                            exercisesCard
                        } else if !workout.resolvedWorkoutBlocks.isEmpty {
                            // Use the same grouped phases as the Simple
                            // workout details, never 26 flat repetitions.
                            ATHLTHWorkoutRecipePreview(
                                title: workout.title,
                                summary: "",
                                category: workout.workoutCategory ??
                                    (workout.kind == .running ? "running" :
                                     workout.kind == .walking ? "walking" : "hybrid"),
                                symbol: workout.kind.systemImage,
                                difficulty: nil,
                                durationMinutes: workout.durationMinutes,
                                blocks: workout.resolvedWorkoutBlocks,
                                embeddedInDetails: true
                            )
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                Color.white,
                                in: RoundedRectangle(cornerRadius: 19)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 19)
                                    .strokeBorder(
                                        ATHLTHPlanDesign.outline.opacity(0.75),
                                        lineWidth: 0.8
                                    )
                            }
                        }

                        if isPlanWorkout && !isCalendarWorkout {
                            Label {
                                Text(tr(
                                    "This is the workout in your plan. Open it to use the plan's existing tracking and completion rules.",
                                    "Dette er økten i treningsplanen. Åpne den for å bruke planens registrering og fullføringsregler."
                                ))
                            } icon: {
                                Image(systemName: "checkmark.seal")
                            }
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                        }
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 18)
                }
                .scrollIndicators(.hidden)
            }
            .background {
                LinearGradient(
                    colors: [
                        ATHLTHTrainDesign.paper,
                        ATHLTHPlanDesign.canvas
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }
            .alert(tr("Cancel planned workout?", "Avlyse planlagt økt?"),
                   isPresented: $confirmingCancellation) {
                Button(tr("Keep", "Behold"), role: .cancel) {}
                Button(tr("Cancel workout", "Avlys økt"), role: .destructive) {
                    onCancel?()
                    dismiss()
                }
            } message: {
                Text(tr(
                    "The session stays in your calendar as cancelled. It is not deleted.",
                    "Økten blir stående som avlyst i kalenderen. Den slettes ikke."
                ))
            }
            .alert(tr("Delete planned workout?", "Slette planlagt økt?"), isPresented: $confirmingDeletion) {
                Button(tr("Cancel", "Avbryt"), role: .cancel) {}
                Button(tr("Delete", "Slett"), role: .destructive) { onDelete?(); dismiss() }
            } message: {
                Text(tr("This removes the planned workout. Completed training stays in your history.", "Dette sletter den planlagte økten. Fullført trening beholdes i historikken."))
            }
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(item: $editedWorkout, onDismiss: {
                // The page still shows the workout as it was before the change.
                if editWasSaved { dismiss() }
            }) { original in
                ATHLTHPlannedWorkoutEditor(
                    workout: original, ownerID: calendarSession.profile.userID,
                    fallbackDate: original.scheduledStart ?? Date(), isInPlan: planIDForEditing != nil
                ) { edited, start in
                    save(edited, start: start, original: original)
                }
            }
            .sheet(isPresented: $showingStandaloneDetails) {
                HomeWeeklyStandaloneWorkoutDetailView(workout: workout)
                    .presentationDetents([.large])
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isCalendarWorkout && isCompleted {
                    ATHLTHCalendarRecordedResult(workout: workout, confirmedComplete: true, planID: calendarPlanID)
                        .padding(16).background(ATHLTHPlanDesign.canvas)
                } else if !isCancelled, let onResume {
                    Button { onResume() } label: {
                        Label("Fortsett økt", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 46)
                    }.buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                        .padding(16).background(ATHLTHPlanDesign.canvas)
                } else if canStart && !isCancelled, let onChooseDevice {
                    Button(action: onChooseDevice) {
                        Label("Start økt", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 46)
                    }.buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                        .padding(16).background(ATHLTHPlanDesign.canvas)
                } else if canStart && !isCancelled {
                    HomeDailyRecommendedWorkoutActions(
                    // Calendar plan sessions can start directly on either
                    // device; only Coach recommendations open plan details.
                    isPlanWorkout: isPlanWorkout && !isCalendarWorkout,
                    canStartWithWatch: canStartWithWatch,
                    onOpenPlannedWorkout: onOpenPlannedWorkout,
                    onStartOnPhone: onStartOnPhone,
                    onStartOnWatch: onStartOnWatch,
                    onSendToWatch: onSendToWatch,
                    onDelayOnPhone: onDelayOnPhone,
                    onDelayOnWatch: onDelayOnWatch
                )
                .disabled(!canStart)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .frame(maxWidth: 660)
                .frame(maxWidth: .infinity)
                .background {
                    ATHLTHPlanDesign.canvas
                        .ignoresSafeArea(edges: .bottom)
                }
                .overlay(alignment: .top) {
                    ATHLTHPlanDesign.outline.opacity(0.55)
                        .frame(height: 0.75)
                }
                }
            }
        }
    }
}

/// One confirmed asynchronous action for both Calendar and Train.
struct PlannedWorkoutWithdrawalButton: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var social: SocialStore
    let workout: PlannedSession
    @State private var confirming = false
    @State private var working = false
    @State private var failure: String?

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        if let current = session.standalonePlannedSessions.first(where: { $0.id == workout.id }),
           PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout(current),
           session.recordedTimes(for: current.id) == nil {
            VStack(alignment: .leading, spacing: 8) {
                Button(role: .destructive) { confirming = true } label: {
                    Label(tr("Withdraw invitation", "Trekk tilbake invitasjon"),
                          systemImage: "xmark.circle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(working)
                .accessibilityIdentifier("athlth-withdraw-planned-invitation")
                if working { ProgressView(tr("Notifying participant…", "Varsler deltakeren…")) }
                if let failure {
                    Text(failure).font(.caption).foregroundStyle(.red)
                }
            }
            .confirmationDialog(tr("Withdraw invitation?", "Trekke tilbake invitasjonen?"),
                isPresented: $confirming, titleVisibility: .visible) {
                Button(tr("Withdraw invitation", "Trekk tilbake invitasjon"), role: .destructive) {
                    working = true
                    failure = nil
                    Task {
                        defer { working = false }
                        do {
                            try await messaging.withdrawPlannedWorkout(
                                sourceID: current.id, session: session, social: social)
                            dismiss()
                        } catch { failure = error.localizedDescription }
                    }
                }
                Button(tr("Keep workout", "Behold økt"), role: .cancel) {}
            } message: {
                Text(tr("The shared workout will be cancelled for both participants. Recorded training is kept.",
                        "Fellesøkten avlyses for begge. Registrert trening beholdes."))
            }
        }
    }
}


// Calendar actions never infer a result from a title or same-day activity.
struct ATHLTHCalendarRecordedResult: View {
    let workout: PlannedSession
    var confirmedComplete = false
    var planID: UUID? = nil
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @State private var showingResult = false

    private var result: SocialPublishableWorkout? {
        guard session.signedIn else { return nil }
        let owner = session.profile.userID
        if strength.recordingAccountID == owner,
           let log = strength.workoutHistory.filter({ $0.isFinished && $0.plannedSessionID == workout.id })
                .max(by: { $0.startedAt < $1.startedAt }) {
            return SocialPublishableWorkout(strengthWorkout: log)
        }
        if phone.recordingAccountID == owner,
           let log = phone.history.filter({ $0.end != nil && $0.plannedSessionID == workout.id })
                .max(by: { $0.start < $1.start }) {
            return SocialPublishableWorkout(phoneWorkout: log)
        }
        if let resolvedPlanID = planID ?? session.activePlan?.id,
           let id = session.linkedHealthWorkoutID(planID: resolvedPlanID, sessionID: workout.id),
           let summary = health.workouts.first(where: { $0.id == id }) {
            return SocialPublishableWorkout(summary: summary)
        }
        return nil
    }

    var body: some View {
        if let result {
            Button { showingResult = true } label: {
                Label("Se resultat", systemImage: "chart.bar.xaxis")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                .sheet(isPresented: $showingResult) {
                    NavigationStack { WorkoutHistoryDetailView(workout: result) }
                        .presentationDetents([.large])
                }
        } else if confirmedComplete || session.recordedTimes(for: workout.id)?.endedAt != nil {
            Label("Fullført · Resultat ikke tilgjengelig ennå", systemImage: "checkmark.circle")
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
        }
    }
}
