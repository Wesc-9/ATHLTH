import Foundation
import SwiftUI

struct PlannedWorkoutDetailView: View {
    @EnvironmentObject private var liveSharing: ATHLTHCrossDeviceWorkoutStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.athlthStudioFullscreenEditing) private var studioFullscreenEditing
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore

    let planID: UUID
    let workout: PlannedSession
    let isHealthCompleted: Bool
    var simplePresentation = false
    // Reuses the owning Train tab launch flow for unstructured sessions.
    var onStartWorkout: ((UUID, PlannedSession) -> Void)? = nil

    @State private var shareThisWorkoutOnIPad = false
    @State private var showingEditor = false
    @State private var showingTrainingPlacePicker = false
    @State private var showingStructuredWorkout = false
    @State private var selectedLegacyExercise: WorkoutTemplateBlock?
    @State private var showingHealthLinkPicker = false
    @State private var preparedShare: MessageShareDraft?
    @State private var shareError: String?
    @State private var showingMovePlannedWorkout = false
    @State private var showingCancelPlannedWorkout = false
    @State private var showingRemovePlannedWorkoutConfirmation = false
    @State private var removalError: String?

    private var currentWorkout: PlannedSession {
        guard let plan = session.trainingPlan(withID: planID) else {
            return workout
        }

        for week in plan.weeks {
            for day in week.days {
                if let updated = day.sessions.first(
                    where: { $0.id == workout.id }
                ) {
                    return updated
                }
            }
        }

        return workout
    }

    private var isSkipped: Bool {
        session.isPlanSessionSkipped(
            planID: planID,
            sessionID: currentWorkout.id
        )
    }

    private var isManuallyCompleted: Bool {
        session.isPlanSessionManuallyCompleted(
            planID: planID,
            sessionID: currentWorkout.id
        )
    }

    private var storedLinkedHealthID: UUID? {
        session.linkedHealthWorkoutID(
            planID: planID, sessionID: currentWorkout.id
        )
    }

    private var linkedHealthWorkout: WorkoutSummary? {
        guard let linkedID = storedLinkedHealthID else { return nil }
        return health.workouts.first { $0.id == linkedID }
    }

    private var hasRecordedStrengthWorkout: Bool {
        strength.workoutHistory.contains {
            $0.isFinished && $0.plannedSessionID == currentWorkout.id
        }
    }

    private var matchingHealthWorkouts: [WorkoutSummary] {
        health.workouts
            .filter { item in
                switch currentWorkout.kind {
                case .running: return item.activity == .running
                case .walking: return item.activity == .walking ||
                    item.activity == .hiking
                case .strength: return item.activity == .strength
                case .mobility: return item.activity == .yoga ||
                    item.activity == .coreTraining
                case .recovery: return false
                case .custom: return item.activity == .hiit ||
                    item.activity == .rowing ||
                    item.activity == .cycling ||
                    item.activity == .stairClimbing ||
                    item.activity == .other
                }
            }
            .sorted { $0.startDate > $1.startDate }
            .prefix(30)
            .map { $0 }
    }

    private var isCompleted: Bool {
        guard !currentWorkout.isExplicitRestDay else { return false }
        return session.isPlanSessionCompleted(
            planID: planID,
            sessionID: currentWorkout.id,
            healthWorkouts: health.workouts,
            strengthHistory: strength.workoutHistory
        ) || (
            isHealthCompleted &&
            !session.isPlanSessionSkipped(
                planID: planID, sessionID: currentWorkout.id
            )
        )
    }

    private var canRescheduleOrCancel: Bool {
        guard !currentWorkout.isExplicitRestDay, !isCompleted, !isSkipped,
              currentWorkout.cancelledAt == nil, currentWorkout.trainTogetherMode == nil,
              session.recordedTimes(for: currentWorkout.id) == nil,
              storedLinkedHealthID == nil, !isManuallyCompleted, !hasRecordedStrengthWorkout,
              let plan = session.trainingPlan(withID: planID),
              plan.weeks.flatMap(\.days).flatMap(\.sessions).contains(where: { $0.id == currentWorkout.id })
        else { return false }
        return true
    }

    private var canMoveScheduledWorkout: Bool {
        guard canRescheduleOrCancel,
              let plan = session.trainingPlan(withID: planID),
              let original = ATHLTHTrainWorkoutMovePolicy.originalDate(for: currentWorkout.id, in: plan),
              original >= Calendar.current.startOfDay(for: .now),
              let bounds = ATHLTHTrainWorkoutMovePolicy.allowedDates(startDate: plan.startDate, weekCount: plan.weeks.count)
        else { return false }
        return bounds.lowerBound != bounds.upperBound || !Calendar.current.isDate(original, inSameDayAs: bounds.lowerBound)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    if !isCompleted && !currentWorkout.isExplicitRestDay {
                        ATHLTHLiveWorkoutPrestartToggle(
                            isOn: $shareThisWorkoutOnIPad
                        )
                    }
                    if simplePresentation {
                        simpleInstructions
                        if !currentWorkout.isStructuredWorkout,
                           let onStartWorkout,
                           !isCompleted,
                           !session.isPlanSessionSkipped(
                               planID: planID, sessionID: currentWorkout.id
                           ),
                           (currentWorkout.kind == .running ||
                            currentWorkout.kind == .walking ||
                            currentWorkout.kind == .strength),
                           session.trainingPlan(withID: planID)?
                               .weeks.flatMap(\.days).flatMap(\.sessions)
                               .contains(where: { $0.id == currentWorkout.id }) == true {
                            Button {
                                // Revalidate all five launch prerequisites at tap time:
                                // plan ownership, workout type, not skipped,
                                // not completed, and a current persisted session.
                                guard let persisted = session.trainingPlan(withID: planID)?
                                    .weeks.flatMap(\.days).flatMap(\.sessions)
                                    .first(where: { $0.id == currentWorkout.id }),
                                    !persisted.isStructuredWorkout,
                                    (persisted.kind == .running ||
                                     persisted.kind == .walking ||
                                     persisted.kind == .strength),
                                    !session.isPlanSessionSkipped(
                                        planID: planID, sessionID: persisted.id
                                    ),
                                    !session.isPlanSessionCompleted(
                                        planID: planID, sessionID: persisted.id,
                                        healthWorkouts: health.workouts,
                                        strengthHistory: strength.workoutHistory
                                    )
                                else { return }
                                liveSharing.prepareOneWorkoutSharing(
                                    shareThisWorkoutOnIPad
                                )
                                onStartWorkout(planID, persisted)
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Start workout",
                                        norwegian: "Start økt"
                                    ),
                                    systemImage: "play.fill"
                                )
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHTheme.accentDeep)
                        }
                    }
                    overviewCard

                    if (currentWorkout.kind == .running ||
                        currentWorkout.kind == .walking) {
                        runGuidanceCard
                    }

                    if !simplePresentation && !currentWorkout.exercises.isEmpty {
                        strengthCard
                    }

                    if !simplePresentation && !currentWorkout.resolvedRunningWorkouts.isEmpty {
                        runningCard(
                            currentWorkout.resolvedRunningWorkouts
                        )
                    }

                    if currentWorkout.isStructuredWorkout {
                        if !simplePresentation { structuredWorkoutCard }
                        structuredWorkoutStartButton
                    }

                    if !simplePresentation, !currentWorkout.isStructuredWorkout, !isCompleted,
                       !currentWorkout.isExplicitRestDay, let onStartWorkout,
                       !session.isPlanSessionSkipped(planID: planID, sessionID: currentWorkout.id) {
                        Button { onStartWorkout(planID, currentWorkout) } label: {
                            Label(ATHLTHLocalization.choose(english: "Start workout", norwegian: "Start økt"),
                                  systemImage: "play.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 52)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accentDeep)
                    }

                    if let notes = cleanNotes {
                        notesCard(notes)
                    }

                    if currentWorkout.isExplicitRestDay {
                        ATHLTHCard {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Rest day · no training or completion required",
                                    norwegian: "Hviledag · ingen trening eller fullføring kreves"
                                ),
                                systemImage: "moon.stars.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.recoveryBlue)
                        }
                    } else {
                        completionCard
                    }
                }
                .padding(20)
                .padding(.bottom, 28)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(
                LinearGradient(
                    colors: [
                        ATHLTHTheme.canvasTop,
                        ATHLTHTheme.canvasBottom
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            )
            .navigationTitle(
                currentWorkout.isExplicitRestDay
                    ? ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag")
                    : ATHLTHLocalization.choose(english: "Workout", norwegian: "Treningsøkt")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    if !currentWorkout.isExplicitRestDay {
                        Button {
                            do {
                                preparedShare = try ATHLTHShareDraftFactory.workout(
                                currentWorkout,
                                library: exerciseLibrary.allExercises,
                                ownerID: session.profile.userID
                            )
                        } catch {
                            shareError = error.localizedDescription
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Share workout", norwegian: "Del treningsøkt"
                    ))
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    if !isCompleted && !isSkipped &&
                        session.recordedTimes(for: currentWorkout.id) == nil {
                        Menu {
                            if canMoveScheduledWorkout {
                                Button {
                                    showingMovePlannedWorkout = true
                                } label: {
                                    Label(ATHLTHLocalization.choose(english: "Move workout", norwegian: "Flytt økt"), systemImage: "calendar.badge.clock")
                                }
                            }
                            if canRescheduleOrCancel {
                                Button(role: .destructive) {
                                    showingCancelPlannedWorkout = true
                                } label: {
                                    Label(ATHLTHLocalization.choose(english: "Cancel workout", norwegian: "Avlys økt"), systemImage: "calendar.badge.minus")
                                }
                            }
                            Button(role: .destructive) {
                                showingRemovePlannedWorkoutConfirmation = true
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Remove workout", norwegian: "Slett økt"), systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel(
                            ATHLTHLocalization.choose(
                                english: "Workout actions",
                                norwegian: "Økthandlinger"
                            )
                        )
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if !currentWorkout.isExplicitRestDay && !isCompleted &&
                        !isSkipped && currentWorkout.cancelledAt == nil &&
                        session.recordedTimes(for: currentWorkout.id) == nil {
                        Button(ATHLTHLocalization.choose(english: "Edit", norwegian: "Rediger")) {
                            showingEditor = true
                        }
                    }
                }
            }
            .athlthStablePresentationBoundary()
            .sheet(isPresented: $showingMovePlannedWorkout) {
                ATHLTHScheduledPlanWorkoutMoveSheet(planID: planID, workoutID: currentWorkout.id)
                    .presentationDetents([.medium, .large])
            }
            .athlthStablePresentationBoundary()
            .confirmationDialog(
                ATHLTHLocalization.choose(english: "Cancel this workout?", norwegian: "Avlyse denne økten?"),
                isPresented: $showingCancelPlannedWorkout,
                titleVisibility: .visible
            ) {
                Button(ATHLTHLocalization.choose(english: "Cancel workout", norwegian: "Avlys økten"), role: .destructive) {
                    guard canRescheduleOrCancel,
                          session.cancelPlannedWorkout(currentWorkout.id, healthWorkouts: health.workouts, strengthHistory: strength.workoutHistory) else {
                        removalError = ATHLTHLocalization.choose(english: "The workout has changed or started.", norwegian: "Økten er endret eller påbegynt.")
                        return
                    }
                }
                Button(ATHLTHLocalization.choose(english: "Keep workout", norwegian: "Behold økten"), role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(english: "It stays in the calendar as cancelled.", norwegian: "Økten blir stående som avlyst i kalenderen."))
            }
            .confirmationDialog(
                ATHLTHLocalization.choose(
                    english: "Remove this planned workout?",
                    norwegian: "Fjerne denne planlagte økten?"
                ),
                isPresented: $showingRemovePlannedWorkoutConfirmation,
                titleVisibility: .visible
            ) {
                Button(
                    ATHLTHLocalization.choose(
                        english: "Remove workout",
                        norwegian: "Fjern økten"
                    ),
                    role: .destructive
                ) {
                    removeCurrentPlannedWorkout()
                }
                Button(
                    ATHLTHLocalization.choose(
                        english: "Cancel",
                        norwegian: "Avbryt"
                    ),
                    role: .cancel
                ) {}
            } message: {
                Text(currentWorkout.title)
            }
            .athlthStablePresentationBoundary()
            .alert(
                ATHLTHLocalization.choose(
                    english: "Could not remove workout",
                    norwegian: "Kunne ikke fjerne økten"
                ),
                isPresented: Binding(
                    get: { removalError != nil },
                    set: { if !$0 { removalError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(removalError ?? "")
            }
            .athlthStablePresentationBoundary()
            .sheet(isPresented: $showingTrainingPlacePicker) {
                ATHLTHPlanTrainingPlacePicker(
                    initial: currentWorkout.plannedTrainingPlace
                ) { place in
                    var updated = currentWorkout
                    updated.plannedTrainingPlace = place
                    session.updateSession(updated, inPlan: planID)
                }
                .environmentObject(session)
            }
            .athlthStablePresentationBoundary()
            .athlthStudioEditor(isPresented: $showingEditor, useFullScreen: studioFullscreenEditing) {
                SessionEditorView(
                    planID: planID,
                    workout: currentWorkout
                )
            }
            .athlthStablePresentationBoundary()
            .sheet(isPresented: $showingHealthLinkPicker) {
                healthLinkPicker
            }
            .sheet(item: $preparedShare) { draft in
                ATHLTHShareSheet(draft: draft)
            }
            .alert(
                ATHLTHLocalization.choose(
                    english: "Could not share workout",
                    norwegian: "Kunne ikke dele treningsøkt"
                ),
                isPresented: Binding(
                    get: { shareError != nil },
                    set: { if !$0 { shareError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(shareError ?? "")
            }
            .athlthStablePresentationBoundary()
            .sheet(item: $selectedLegacyExercise) { block in
                ATHLTHLinkedExerciseDetailView(block: block)
            }
            .athlthStablePresentationBoundary()
            .fullScreenCover(
                isPresented:
                    $showingStructuredWorkout
            ) {
                StructuredWorkoutSessionView(
                    workout: currentWorkout,
                    linkedPlanID: planID
                )
                .environmentObject(session)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func removeCurrentPlannedWorkout() {
        guard !isCompleted, !isSkipped,
              let plan = session.trainingPlan(withID: planID),
              let day = plan.weeks.flatMap(\.days).first(where: {
                  $0.sessions.contains(where: { $0.id == currentWorkout.id })
              })
        else {
            removalError = ATHLTHLocalization.choose(
                english: "The workout is already completed or has changed.",
                norwegian: "Økten er allerede fullført eller er endret."
            )
            return
        }
        let removed = session.removePlanStudioWorkout(
            planID: planID,
            workoutID: currentWorkout.id,
            dayID: day.id,
            expectedVersion: plan.version,
            healthWorkouts: health.workouts,
            strengthHistory: strength.workoutHistory
        )
        if removed {
            dismiss()
        } else {
            removalError = ATHLTHLocalization.choose(
                english: "Could not remove the saved workout. Try again.",
                norwegian: "Kunne ikke fjerne den lagrede økten. Prøv igjen."
            )
        }
    }

    // Keep the switch outside SwiftUI's ViewBuilder: assignments in a
    // result-builder switch evaluate to Void and break Swift 6 compilation.
    private var simpleActivityDescription: String {
        switch currentWorkout.kind {
        case .walking:
            return ATHLTHLocalization.choose(
                english: "Go for a comfortable walk.",
                norwegian: "Gå en tur i et tempo som passer deg."
            )
        case .running:
            return ATHLTHLocalization.choose(
                english: "Run at a pace that feels comfortable.",
                norwegian: "Løp i et tempo som føles behagelig."
            )
        case .strength:
            return ATHLTHLocalization.choose(
                english: "Complete your strength session at your own pace.",
                norwegian: "Gjennomfør styrkeøkten i ditt eget tempo."
            )
        default:
            return ATHLTHLocalization.choose(
                english: "Complete the planned workout at your own pace.",
                norwegian: "Gjennomfør den planlagte økten i ditt eget tempo."
            )
        }
    }

    private var simpleInstructions: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(ATHLTHLocalization.choose(
                    english: "What you'll do",
                    norwegian: "Dette skal du gjøre"
                ))
                .font(.headline)
                let minutes = currentWorkout.durationMinutes
                Text(simpleActivityDescription)
                    .font(.subheadline)
                if let minutes, minutes > 0 {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "About \(minutes) minutes",
                            norwegian: "Omtrent \(minutes) minutter"
                        ),
                        systemImage: "clock"
                    )
                    .font(.subheadline.weight(.semibold))
                }
                if !currentWorkout.isStructuredWorkout && !isCompleted && onStartWorkout == nil {
                    Text(ATHLTHLocalization.choose(
                        english: "Start the workout from the Train tab. Return here to record completion.",
                        norwegian: "Start treningen fra Tren-fanen. Kom tilbake hit for å registrere at økten er gjennomført."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        ATHLTHCard {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: currentWorkout.kind.systemImage)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accent)
                    .frame(width: 52, height: 52)
                    .background(
                        ATHLTHTheme.accentSoft,
                        in: RoundedRectangle(cornerRadius: 16)
                    )

                VStack(alignment: .leading, spacing: 6) {
                    Text(currentWorkout.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(ATHLTHTheme.primaryText)

                    HStack(spacing: 7) {
                        Text(currentWorkout.kind.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.mutedText)

                        Circle()
                            .fill(ATHLTHTheme.mutedText.opacity(0.55))
                            .frame(width: 3, height: 3)

                        Label(
                            isCompleted
                                ? ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført")
                                : ATHLTHLocalization.choose(english: "Planned", norwegian: "Planlagt"),
                            systemImage: isCompleted
                                ? "checkmark.circle.fill"
                                : "calendar"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            isCompleted
                                ? ATHLTHTheme.accent
                                : ATHLTHTheme.mutedText
                        )
                    }
                }

                Spacer()
            }
        }
    }

    private var overviewCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle(ATHLTHLocalization.choose(english: "Plan details", norwegian: "Om økten"))

                if let scheduledStart = currentWorkout.scheduledStart {
                    detailRow(
                        icon: "clock",
                        title: "Scheduled",
                        value: scheduledStart.formatted(
                            date: .omitted,
                            time: .shortened
                        )
                    )
                }

                if let meeting = currentWorkout.meetingPoint {
                    detailRow(
                        icon: "mappin.and.ellipse",
                        title: ATHLTHLocalization.choose(
                            english: "Meeting point",
                            norwegian: "Møtested"
                        ),
                        value: meeting.name
                    )

                    if let mapsURL = URL(string:
                        "https://maps.apple.com/?ll=\(meeting.latitude),\(meeting.longitude)"
                    ) {
                        Link(destination: mapsURL) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "View in Maps",
                                    norwegian: "Vis i Kart"
                                ),
                                systemImage: "map"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                        }
                    }
                }

                Button {
                    showingTrainingPlacePicker = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "Training place",
                                norwegian: "Treningssted"
                            ))
                            .font(.caption.weight(.semibold))
                            Text(currentWorkout.plannedTrainingPlace?.name ??
                                 ATHLTHLocalization.choose(
                                     english: "Choose place",
                                     norwegian: "Velg treningssted"
                                 ))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                    }
                    .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .disabled(isCompleted || currentWorkout.isExplicitRestDay)

                if let minutes = currentWorkout.reminderMinutesBefore,
                   minutes > 0 {
                    detailRow(
                        icon: "bell",
                        title: ATHLTHLocalization.choose(
                            english: "Reminder",
                            norwegian: "Påminnelse"
                        ),
                        value: PlannedWorkoutReminderChoice.title(minutes)
                    )
                }

                if let duration = currentWorkout.durationMinutes {
                    detailRow(
                        icon: "timer",
                        title: ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"),
                        value: "\(duration) min"
                    )
                }

                if let distance = currentWorkout.targetDistanceKilometers {
                    detailRow(
                        icon: "point.topleft.down.to.point.bottomright.curvepath",
                        title: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                        value: String(format: "%.1f km", distance)
                    )
                }

                // Planned distance is separate from estimated distance.
                // The latter is never considered recorded progress.
                if currentWorkout.kind == .running ||
                   currentWorkout.kind == .walking {
                    if currentWorkout.targetDistanceKilometers == nil,
                       let estimated = ATHLTHRunningEstimate.distanceMeters(
                           for: currentWorkout.resolvedWorkoutBlocks
                       ) {
                        detailRow(
                            icon: "point.topleft.down.to.point.bottomright.curvepath",
                            title: ATHLTHLocalization.choose(
                                english: "Estimated distance",
                                norwegian: "Estimert distanse"
                            ),
                            value: String(format: "~%.2f km", estimated / 1_000)
                        )
                    } else if currentWorkout.targetDistanceKilometers == nil,
                              currentWorkout.resolvedWorkoutBlocks.isEmpty,
                              let pace = currentWorkout.targetPaceSecondsPerKilometer,
                              pace > 0, pace.isFinite,
                              let minutes = currentWorkout.durationMinutes,
                              minutes > 0 {
                        detailRow(
                            icon: "point.topleft.down.to.point.bottomright.curvepath",
                            title: ATHLTHLocalization.choose(
                                english: "Estimated distance",
                                norwegian: "Estimert distanse"
                            ),
                            value: String(format: "~%.2f km",
                                          Double(minutes) * 60 / pace)
                        )
                    }
                }

                if let pace = currentWorkout.targetPaceSecondsPerKilometer {
                    detailRow(
                        icon: "speedometer",
                        title: ATHLTHLocalization.choose(english: "Target pace", norwegian: "Måltempo"),
                        value: paceText(pace)
                    )
                }

                if let routeID = currentWorkout.routeID,
                   let route = session.workoutRoute(routeID) {
                    detailRow(
                        icon: "map",
                        title: ATHLTHLocalization.choose(english: "Route", norwegian: "Rute"),
                        value: route.title
                    )
                }

                if let playlist =
                    WorkoutLaunchCoordinator
                        .resolvedSpotifyPlaylist(
                            workout: currentWorkout,
                            session: session
                        ) {
                    detailRow(
                        icon: "music.note.list",
                        title: "Spotify",
                        value: playlist.name
                    )
                } else if currentWorkout.spotifyAutoplayOnStart == false {
                    detailRow(
                        icon: "speaker.slash",
                        title: "Spotify",
                        value: ATHLTHLocalization.choose(english: "Off", norwegian: "Av")
                    )
                }

                if currentWorkout.scheduledStart == nil &&
                    currentWorkout.durationMinutes == nil &&
                    currentWorkout.targetDistanceKilometers == nil &&
                    currentWorkout.targetPaceSecondsPerKilometer == nil &&
                    currentWorkout.routeID == nil {
                    Text("No additional targets are set for this workout.")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
        }
    }

    private var runGuidanceCard:
        some View {
        ATHLTHCard {
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                HStack(spacing: 11) {
                    Image(
                        systemName:
                            "waveform.and.mic"
                    )
                    .font(
                        .system(
                            size: 17,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .premiumGold
                    )
                    .frame(
                        width: 40,
                        height: 40
                    )
                    .background(
                        ATHLTHTheme
                            .premiumGoldSoft,
                        in: RoundedRectangle(
                            cornerRadius: 12,
                            style: .continuous
                        )
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 2
                    ) {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Audio Coach and run guidance",
                                norwegian:
                                    "Audio Coach og løpsveiledning"
                            )
                        )
                        .font(
                            .headline
                        )

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "What will help you during this workout",
                                norwegian:
                                    "Hjelpen som følger deg gjennom økten"
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                    }

                    Spacer()

                    Button(
                        ATHLTHLocalization.choose(
                            english: "Edit",
                            norwegian: "Rediger"
                        )
                    ) {
                        guard !isCompleted, !isSkipped,
                              currentWorkout.cancelledAt == nil,
                              session.recordedTimes(for: currentWorkout.id) == nil
                        else { return }
                        showingEditor = true
                    }
                    .disabled(isCompleted || isSkipped ||
                              currentWorkout.cancelledAt != nil ||
                              session.recordedTimes(for: currentWorkout.id) != nil)
                    .font(
                        .caption
                            .weight(.semibold)
                    )
                    .buttonStyle(.plain)
                    .foregroundStyle(
                        ATHLTHTheme
                            .accentDeep
                    )
                }

                HStack(spacing: 8) {
                    plannedGuidanceTile(
                        title: "Audio Coach",
                        subtitle:
                            runGuidanceAudioCoachEnabled
                                ? ATHLTHLocalization.choose(
                                    english: "On",
                                    norwegian: "På"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Off",
                                    norwegian: "Av"
                                ),
                        icon:
                            "waveform.and.person.filled",
                        active:
                            runGuidanceAudioCoachEnabled
                    )

                    if currentWorkout.kind ==
                        .running {
                        plannedGuidanceTile(
                            title: "Ghost Race",
                            subtitle:
                                ghostDetailText,
                            icon:
                                "figure.run.circle.fill",
                            active:
                                currentWorkout
                                    .ghostTargetDurationSeconds != nil
                        )

                        plannedGuidanceTile(
                            title:
                                ATHLTHLocalization.choose(
                                    english: "Navigation",
                                    norwegian: "Navigasjon"
                                ),
                            subtitle:
                                routeGuardianDetailText,
                            icon:
                                "location.fill",
                            active:
                                (
                                    currentWorkout
                                        .routeAlertConfiguration ??
                                    settings
                                        .routeAlertConfiguration
                                )
                                .enabled &&
                                currentWorkout
                                    .routeID != nil
                        )
                    }
                }

                if let target =
                        currentWorkout
                            .targetAlertConfiguration,
                   target.heartRateEnabled ||
                    target.paceAlertsEnabled {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Live target alerts are configured",
                            norwegian:
                                "Live-mål og varsler er satt opp"
                        ),
                        systemImage:
                            "scope"
                    )
                    .font(
                        .caption
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        .orange
                    )
                }
            }
        }
    }

    private var runGuidanceAudioCoachEnabled:
        Bool {
        currentWorkout
            .audioCoachConfiguration?
            .enabled ??
        settings.defaultAudioCoachConfiguration(for: currentWorkout).enabled
    }

    private var ghostDetailText:
        String {
        guard let seconds =
                currentWorkout
                    .ghostTargetDurationSeconds
        else {
            return ATHLTHLocalization.choose(
                english: "Off",
                norwegian: "Av"
            )
        }

        return GhostTargetTimeFormatter
            .string(seconds)
    }

    private var routeGuardianDetailText:
        String {
        guard currentWorkout.routeID != nil
        else {
            return ATHLTHLocalization.choose(
                english: "No route",
                norwegian: "Ingen rute"
            )
        }

        let configuration =
            currentWorkout
                .routeAlertConfiguration ??
            settings
                .routeAlertConfiguration

        return configuration.enabled
            ? ATHLTHLocalization.format(
                english: "%.0f m",
                norwegian: "%.0f m",
                configuration
                    .deviationMeters
            )
            : ATHLTHLocalization.choose(
                english: "Off",
                norwegian: "Av"
            )
    }

    private func plannedGuidanceTile(
        title: String,
        subtitle: String,
        icon: String,
        active: Bool
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 6
        ) {
            Image(
                systemName: icon
            )
            .font(
                .system(
                    size: 14,
                    weight: .semibold
                )
            )
            .foregroundStyle(
                active
                    ? ATHLTHTheme
                        .vitality
                    : ATHLTHTheme
                        .mutedText
            )

            Text(title)
                .font(
                    .system(
                        size: 11,
                        weight: .semibold
                    )
                )
                .lineLimit(1)

            Text(subtitle)
                .font(
                    .system(
                        size: 10,
                        weight: .medium
                    )
                ).minimumScaleFactor(0.8)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
                .lineLimit(1)
        }
        .frame(
            maxWidth: .infinity,
            minHeight: 72,
            alignment: .leading
        )
        .padding(10)
        .background(
            active
                ? ATHLTHTheme
                    .vitalitySoft
                    .opacity(0.70)
                : Color.primary
                    .opacity(0.035),
            in: RoundedRectangle(
                cornerRadius: 14,
                style: .continuous
            )
        )
    }

    private var strengthCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 13) {
                sectionTitle(ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"))

                ForEach(Array(currentWorkout.exercises.enumerated()), id: \.element.id) { index, exercise in
                    HStack(alignment: .top, spacing: 11) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ATHLTHTheme.accent)
                            .frame(width: 28, height: 28)
                            .background(
                                ATHLTHTheme.accentSoft,
                                in: Circle()
                            )

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(exercise.embeddedExercise.displayName)
                                    .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 0)
                                Button {
                                    var step = WorkoutTemplateBlock(
                                        sequence: index + 1, kind: .exercise,
                                        title: exercise.embeddedExercise.name,
                                        exerciseSlug: nil, distanceMeters: nil,
                                        repetitions: exercise.reps,
                                        durationSeconds: nil,
                                        targetWeightKilograms: exercise.targetWeightKilograms,
                                        loadNote: nil, notes: exercise.notes, phase: .main
                                    )
                                    step.exerciseID = exercise.exerciseID
                                    step.exerciseSnapshot = exercise.embeddedExercise
                                    selectedLegacyExercise = step
                                } label: {
                                    Image(systemName: "info.circle")
                                        .font(.subheadline)
                                        .foregroundStyle(ATHLTHTheme.accentDeep)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(ATHLTHLocalization.choose(
                                    english: "Exercise information",
                                    norwegian: "Øvelsesinformasjon"
                                ))
                            }

                            Text(exerciseSummary(exercise))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)

                            if exercise.hasIndividualSetTargets {
                                VStack(spacing: 5) {
                                    ForEach(
                                        Array(
                                            exercise
                                                .resolvedSetTargets
                                                .enumerated()
                                        ),
                                        id: \.element.id
                                    ) { setIndex, target in
                                        HStack(spacing: 7) {
                                            Text(
                                                ATHLTHLocalization.choose(
                                                    english:
                                                        "Set \(setIndex + 1)",
                                                    norwegian:
                                                        "Sett \(setIndex + 1)"
                                                )
                                            )
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(
                                                ATHLTHTheme.primaryText
                                            )
                                            .frame(
                                                width: 42,
                                                alignment: .leading
                                            )

                                            Text(
                                                individualSetSummary(
                                                    target,
                                                    exercise: exercise
                                                )
                                            )
                                            .font(
                                                .caption2
                                                .monospacedDigit()
                                            )
                                            .foregroundStyle(
                                                ATHLTHTheme.mutedText
                                            )
                                            .lineLimit(1)

                                            Spacer()
                                        }
                                        .padding(.horizontal, 9)
                                        .frame(minHeight: 29)
                                        .background(
                                            Color.primary.opacity(0.025),
                                            in: RoundedRectangle(
                                                cornerRadius: 9,
                                                style: .continuous
                                            )
                                        )
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }

                        Spacer()
                    }

                    if index < currentWorkout.exercises.count - 1 {
                        Divider()
                    }
                }
            }
        }
    }

    private func runningCard(
        _ runningWorkouts: [RunningWorkoutTemplate]
    ) -> some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(
                    runningWorkouts.count == 1
                        ? ATHLTHLocalization.choose(english: "Running workout", norwegian: "Løpeøkt")
                        : ATHLTHLocalization.choose(english: "Running workouts", norwegian: "Løpeøkter")
                )

                ForEach(
                    Array(runningWorkouts.enumerated()),
                    id: \.element.id
                ) { index, runningWorkout in
                    HStack(spacing: 11) {
                        Image(systemName: runningWorkout.type.systemImage)
                            .font(.title3)
                            .foregroundStyle(ATHLTHTheme.accent)
                            .frame(width: 38, height: 38)
                            .background(
                                ATHLTHTheme.accentSoft,
                                in: RoundedRectangle(cornerRadius: 12)
                            )

                        VStack(alignment: .leading, spacing: 3) {
                            Text(runningWorkout.title)
                                .font(.subheadline.weight(.semibold))

                            Text(
                                ATHLTHLocalization.format(
                                    english: "%@ · %d blocks",
                                    norwegian: "%@ · %d blokker",
                                    runningWorkout.type.title,
                                    runningWorkout.blocks.count
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)

                            if !runningWorkout.summary.isEmpty {
                                Text(runningWorkout.summary)
                                    .font(.caption2)
                                    .foregroundStyle(
                                        ATHLTHTheme.mutedText
                                    )
                                    .fixedSize(
                                        horizontal: false,
                                        vertical: true
                                    )
                            }
                        }

                        Spacer()
                    }

                    if index < runningWorkouts.count - 1 {
                        Divider()
                    }
                }
            }
        }
    }


    private var structuredWorkoutCard: some View {
        ATHLTHWorkoutRecipePreview(
            title: currentWorkout.title,
            summary: currentWorkout.notes ?? "",
            category: currentWorkout.workoutCategory ??
                (currentWorkout.kind == .strength ? "strength" :
                 currentWorkout.kind == .running ? "running" :
                 currentWorkout.kind == .walking ? "walking" : "hybrid"),
            symbol: currentWorkout.kind.systemImage,
            difficulty: nil,
            durationMinutes: currentWorkout.durationMinutes,
            blocks: currentWorkout.resolvedWorkoutBlocks,
            onUpdateBlock: isCompleted || isSkipped ||
                currentWorkout.cancelledAt != nil ||
                session.recordedTimes(for: currentWorkout.id) != nil
                ? nil : { index, updatedBlock in
                    // Editing one scheduled part updates the original plan
                    // session, not a second workout or detached copy.
                    var updated = currentWorkout
                    var editable = updated.resolvedWorkoutBlocks
                    guard editable.indices.contains(index) else { return }
                    editable[index] = updatedBlock
                    updated.workoutBlocks = editable
                    session.updateSession(updated, inPlan: planID)
                }
        )
    }

    private var structuredWorkoutStartButton:
        some View {
        Button {
            // Recheck persisted ownership and status at tap time. A detail
            // sheet may outlive edits, deletions or a completion elsewhere.
            guard let persisted = session.trainingPlan(withID: planID)?
                .weeks.flatMap(\.days).flatMap(\.sessions)
                .first(where: { $0.id == currentWorkout.id }),
                persisted.isStructuredWorkout,
                !session.isPlanSessionSkipped(planID: planID, sessionID: persisted.id),
                !session.isPlanSessionCompleted(
                    planID: planID, sessionID: persisted.id,
                    healthWorkouts: health.workouts,
                    strengthHistory: strength.workoutHistory
                )
            else { return }
            liveSharing.prepareOneWorkoutSharing(shareThisWorkoutOnIPad)
            if let onStartWorkout {
                onStartWorkout(planID, persisted)
            } else {
                WorkoutLaunchCoordinator
                    .startLinkedSpotifyIfNeeded(
                        workout: persisted,
                        session: session,
                        settings: settings,
                        spotify: spotify
                    )
                showingStructuredWorkout = true
            }
        } label: {
            Label(
                ATHLTHLocalization.choose(english: "Start workout", norwegian: "Start økt"),
                systemImage: "play.fill"
            )
            .font(.headline)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
        }
        .buttonStyle(.borderedProminent)
        .tint(ATHLTHTheme.accentDeep)
        .disabled(isCompleted || session.isPlanSessionSkipped(
            planID: planID, sessionID: currentWorkout.id
        ))
    }

    private func notesCard(_ notes: String) -> some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 9) {
                sectionTitle(ATHLTHLocalization.choose(english: "Notes", norwegian: "Notater"))

                Text(notes)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var healthLinkPicker: some View {
        NavigationStack {
            List {
                if matchingHealthWorkouts.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(
                            english: "No matching workouts available",
                            norwegian: "Ingen passende økter tilgjengelig"
                        ),
                        systemImage: "heart.text.square"
                    )
                } else {
                    ForEach(matchingHealthWorkouts) { item in
                        Button {
                            if session.linkHealthWorkout(
                                item,
                                toPlan: planID,
                                sessionID: currentWorkout.id
                            ) {
                                showingHealthLinkPicker = false
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "heart.circle")
                                    .foregroundStyle(ATHLTHTheme.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.activity.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                    Text(item.startDate.formatted(
                                        date: .abbreviated,
                                        time: .shortened
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "link")
                                    .foregroundStyle(ATHLTHTheme.accent)
                            }
                        }
                        .disabled(
                            session.linkedHealthWorkoutsByPlanSession.values
                                .contains(item.id) &&
                            session.linkedHealthWorkoutID(
                                planID: planID,
                                sessionID: currentWorkout.id
                            ) != item.id
                        )
                    }
                }
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Link workout",
                    norwegian: "Koble til økt"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel", norwegian: "Avbryt"
                        )
                    ) {
                        showingHealthLinkPicker = false
                    }
                }
            }
        }
    }

    /// Use the same persisted evidence that credits the training plan.
    /// An unfinished structured session must never appear as a completion.
    private var recordedStructuredCompletion: StructuredWorkoutCompletion? {
        guard currentWorkout.isStructuredWorkout else { return nil }
        return StructuredWorkoutCompletionStore.load(
            userID: session.profile.userID
        )
        .filter {
            $0.sourceWorkoutID == currentWorkout.id &&
            $0.completedBlockCount > 0
        }
        .max(by: { $0.endedAt < $1.endedAt })
    }

    private var completionCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle(
                    ATHLTHLocalization.choose(
                        english: "Completion",
                        norwegian: "Gjennomføring"
                    )
                )

                if isSkipped {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "This workout was skipped",
                            norwegian: "Denne økten ble hoppet over"
                        ),
                        systemImage: "forward.end.circle"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText)

                    Text(ATHLTHLocalization.choose(
                        english: "Restore the workout in your plan before recording it as completed.",
                        norwegian: "Gjenopprett økten i planen før du registrerer den som gjennomført."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                } else if (isCompleted && !isManuallyCompleted) ||
                    storedLinkedHealthID != nil {
                    Label(
                        isCompleted
                            ? ATHLTHLocalization.choose(
                                english: "Completed with a recorded workout",
                                norwegian: "Fullført med registrert treningsøkt"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Linked workout is unavailable or no longer matches",
                                norwegian: "Den koblede økten er utilgjengelig eller passer ikke lenger"
                            ),
                        systemImage: isCompleted
                            ? "checkmark.circle.fill"
                            : "exclamationmark.triangle"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)

                    if isCompleted, let completion = recordedStructuredCompletion {
                        VStack(alignment: .leading, spacing: 5) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "\(completion.completedBlockCount) of \(completion.totalBlockCount) blocks completed",
                                    norwegian: "\(completion.completedBlockCount) av \(completion.totalBlockCount) blokker gjennomført"
                                ),
                                systemImage: "list.bullet.clipboard"
                            )
                            Label(
                                completion.endedAt.formatted(
                                    date: .abbreviated,
                                    time: .shortened
                                ),
                                systemImage: "calendar.badge.checkmark"
                            )
                        }
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .accessibilityElement(children: .combine)
                    }

                    if storedLinkedHealthID != nil {
                        Button {
                            session.unlinkHealthWorkout(
                                planID: planID, sessionID: currentWorkout.id
                            )
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Unlink Apple Health workout",
                                    norwegian: "Fjern koblingen til Apple Health"
                                ),
                                systemImage: "link.badge.minus"
                            )
                        }
                        .buttonStyle(.bordered)
                    }

                    if isManuallyCompleted {
                        Button {
                            session.setPlanSessionManuallyCompleted(
                                planID: planID,
                                sessionID: currentWorkout.id,
                                completed: false
                            )
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Undo manual completion",
                                    norwegian: "Angre manuell fullføring"
                                ),
                                systemImage: "arrow.uturn.backward"
                            )
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    Button {
                        session.setPlanSessionManuallyCompleted(
                            planID: planID,
                            sessionID: currentWorkout.id,
                            completed: !isManuallyCompleted
                        )
                    } label: {
                        Label(
                            isManuallyCompleted
                                ? ATHLTHLocalization.choose(
                                    english: "Undo manual completion",
                                    norwegian: "Angre manuell fullføring"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Mark as completed",
                                    norwegian: "Marker som fullført"
                                ),
                            systemImage: isManuallyCompleted
                                ? "arrow.uturn.backward.circle.fill"
                                : "checkmark.circle.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTheme.accent)

                    Text(
                        ATHLTHLocalization.choose(
                            english: "Manual completion updates only this plan, not Apple Health.",
                            norwegian: "Manuell fullføring oppdaterer bare planen, ikke Apple Health."
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }

                if !isSkipped && linkedHealthWorkout == nil &&
                    !isHealthCompleted && !isCompleted {
                    Button {
                        showingHealthLinkPicker = true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Link an Apple Health workout",
                                norwegian: "Koble til en Apple Health-økt"
                            ),
                            systemImage: "heart.text.square"
                        )
                    }
                    .buttonStyle(.bordered)
                    .disabled(matchingHealthWorkouts.isEmpty)
                }

                if !simplePresentation {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Only workouts you explicitly link are credited to this plan. Other Health workouts are never matched by date alone.",
                            norwegian: "Bare økter du selv kobler til, telles i denne planen. Andre Health-økter matches aldri kun på dato."
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var cleanNotes: String? {
        guard let notes = currentWorkout.notes?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !notes.isEmpty
        else {
            return nil
        }

        return notes
    }

    @ViewBuilder
    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.bold))
            .tracking(1.1)
            .foregroundStyle(ATHLTHTheme.mutedText)
    }

    @ViewBuilder
    private func detailRow(
        icon: String,
        title: String,
        value: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.accent)
                .frame(width: 34, height: 34)
                .background(
                    ATHLTHTheme.accentSoft,
                    in: RoundedRectangle(cornerRadius: 11)
                )

            Text(title)
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.mutedText)

            Spacer()

            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .multilineTextAlignment(.trailing)
        }
    }

    private func individualSetSummary(
        _ target: PlannedExerciseSetTarget,
        exercise: PlannedExercise
    ) -> String {
        var parts: [String] = []

        if exercise.resolvedTargetKind == .reps {
            if let reps = target.reps {
                parts.append(
                    ATHLTHLocalization.choose(
                        english: "\(reps) reps",
                        norwegian: "\(reps) reps"
                    ) + (exercise.isPerSide ? " " + ATHLTHOneSidedExercise.perSideSuffix : "")
                )
            }
        } else if let duration =
                    target.durationSeconds {
            let minutes =
                duration / 60
            let seconds =
                duration % 60
            parts.append(
                minutes > 0
                    ? String(
                        format: "%d:%02d",
                        minutes,
                        seconds
                    )
                    : "\(seconds)s"
            )
            if exercise.isPerSide { parts.append(ATHLTHOneSidedExercise.perSideSuffix) }
        }

        if exercise.resolvedLoadKind ==
            .weightKilograms,
           let weight =
                target.weightKilograms {
            parts.append(
                String(
                    format: "%.1f kg",
                    weight
                )
            )
        } else if exercise.resolvedLoadKind ==
                    .resistanceLevel,
                  let level =
                    target.resistanceLevel {
            parts.append(
                ATHLTHLocalization.choose(
                    english:
                        "Resistance \(level)",
                    norwegian:
                        "Motstand \(level)"
                )
            )
        }

        if let rest =
                target.restSeconds {
            parts.append(
                ATHLTHLocalization.choose(
                    english: "\(rest)s rest",
                    norwegian: "\(rest)s hvile"
                )
            )
        }

        if let rpe =
                target.targetRPE {
            parts.append(
                String(
                    format: "RPE %.1f",
                    rpe
                )
            )
        }

        if let rir =
                target.targetRIR {
            parts.append(
                String(
                    format: "RIR %.1f",
                    rir
                )
            )
        }

        if target.isWarmUp == true {
            parts.append(
                ATHLTHLocalization.choose(
                    english: "Warm-up",
                    norwegian: "Oppvarming"
                )
            )
        } else if let setType =
                    target.setType,
                  setType != .work {
            parts.append(
                setType.title
            )
        }

        if let tempo =
                target.tempo?
                    .trimmingCharacters(
                        in:
                            .whitespacesAndNewlines
                    ),
           !tempo.isEmpty {
            parts.append(
                "Tempo \(tempo)"
            )
        }

        if let note =
                target.notes?
                    .trimmingCharacters(
                        in:
                            .whitespacesAndNewlines
                    ),
           !note.isEmpty {
            parts.append(note)
        }

        return parts.joined(separator: " · ")
    }

    private func exerciseSummary(
        _ exercise: PlannedExercise
    ) -> String {
        var parts: [String] = []

        parts.append(
            exercise.compactTargetSummary
        )

        if let load =
                exercise.compactLoadSummary {
            parts.append(load)
        }

        if !exercise.hasIndividualSetTargets,
           let rest = exercise.restSeconds {
            parts.append(
                ATHLTHLocalization.choose(
                    english: "\(rest)s rest",
                    norwegian: "\(rest)s hvile"
                )
            )
        }

        return parts.joined(separator: " · ")
    }

    private func paceText(_ secondsPerKilometer: Double) -> String {
        let totalSeconds = max(Int(secondsPerKilometer.rounded()), 0)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d /km", minutes, seconds)
    }
}


/// Shared date picker for the calendar and the plan's workout details.
struct ATHLTHScheduledPlanWorkoutMoveSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let planID: UUID
    let workoutID: UUID
    @State private var targetDate = Calendar.current.startOfDay(for: .now)
    @State private var originalDate: Date?
    @State private var expectedVersion: Int?
    @State private var failed = false

    private var plan: TrainingPlan? { session.trainingPlan(withID: planID) }
    private var bounds: ClosedRange<Date>? {
        guard let plan else { return nil }
        return ATHLTHTrainWorkoutMovePolicy.allowedDates(startDate: plan.startDate, weekCount: plan.weeks.count)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                if let bounds {
                    Text(ATHLTHLocalization.choose(english: "Choose a new day in your training plan. The workout and its start time are kept.", norwegian: "Velg en ny dag i treningsplanen. Økten og klokkeslettet beholdes."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    DatePicker(
                        ATHLTHLocalization.choose(english: "New date", norwegian: "Ny dato"),
                        selection: $targetDate,
                        in: bounds,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.compact)
                    Button {
                        guard let expectedVersion,
                              ATHLTHTrainWorkoutMovePolicy.canMove(to: targetDate, from: originalDate, within: bounds),
                              session.movePlanStudioWorkout(planID: planID, workoutID: workoutID, targetDate: targetDate,
                                  expectedVersion: expectedVersion, healthWorkouts: health.workouts,
                                  strengthHistory: strength.workoutHistory) else {
                            failed = true
                            return
                        }
                        dismiss()
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Move workout", norwegian: "Flytt økten"))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTheme.accentDeep)
                    .disabled(expectedVersion == nil || !ATHLTHTrainWorkoutMovePolicy.canMove(to: targetDate, from: originalDate, within: bounds))
                } else {
                    Text(ATHLTHLocalization.choose(english: "No available dates in this plan.", norwegian: "Ingen tilgjengelige datoer i denne planen."))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(22)
            .navigationTitle(ATHLTHLocalization.choose(english: "Move workout", norwegian: "Flytt økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
                }
            }
            .onAppear {
                guard expectedVersion == nil, let plan, let bounds else { return }
                expectedVersion = plan.version
                originalDate = ATHLTHTrainWorkoutMovePolicy.originalDate(for: workoutID, in: plan)
                targetDate = min(max(originalDate ?? bounds.lowerBound, bounds.lowerBound), bounds.upperBound)
            }
            .alert(ATHLTHLocalization.choose(english: "Could not move workout", norwegian: "Kunne ikke flytte økten"), isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(english: "Check the date and whether the workout has started or changed.", norwegian: "Kontroller datoen og om økten er påbegynt eller endret."))
            }
        }
    }
}
