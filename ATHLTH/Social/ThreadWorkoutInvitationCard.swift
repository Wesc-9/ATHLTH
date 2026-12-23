import SwiftUI

/// Resolve only bundled artwork from the local catalog. Never load a sender-supplied URL.
struct ATHLTHInvitePreviewLine: View {
    let workout: PlannedSession

    var body: some View {
        HStack(spacing: 10) {
            if let first = workout.exercises.first {
                ATHLTHInviteThumbnail(exercise: first, symbol: workout.kind.systemImage)
                Text(first.embeddedExercise.displayName).lineLimit(2)
                if workout.exercises.count > 1 {
                    Text("+\(workout.exercises.count - 1)").monospacedDigit()
                }
            } else {
                Label(workout.kind.title, systemImage: workout.kind.systemImage)
            }
        }.font(.subheadline).accessibilityElement(children: .combine)
    }
}

private struct ATHLTHInviteThumbnail: View {
    @EnvironmentObject private var library: ExerciseLibraryStore
    let exercise: PlannedExercise
    let symbol: String

    var body: some View {
        if let id = exercise.exerciseID ?? exercise.embeddedExercise.libraryExerciseID,
           let entry = library.cachedInvitationArtwork(for: id), entry.imageStartURL?.isFileURL == true,
           entry.imageStartURL?.path.hasPrefix(Bundle.main.bundleURL.path + "/") == true {
            ExerciseArtwork(entry: entry, size: 48).equatable()
        } else {
            Image(systemName: symbol).frame(width: 48, height: 48)
                .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

/// A small, inexpensive timeline preview. Workout details are only built when
/// the user opens the sheet; no maps, workout blocks or exercise rows in chat.
struct ThreadWorkoutInvitationCard: View {
    let workout: PlannedSession
    let response: PlannedWorkoutInviteResponse?
    let lifecycleUpdate: WorkoutInviteLifecycleUpdate?
    var roomPhase: SocialWorkoutExecutionPhase? = nil
    let isMine: Bool
    let isResponding: Bool
    let friend: SocialProfileCard
    let organizerName: String
    let inviteeName: String
    let onAccept: () -> Void
    let onDecline: () -> Void
    let onWithdraw: () -> Void
    let onProposeChanges: () -> Void

    @State private var showingDetails = false
    @State private var confirmingWithdrawal = false

    private var state: PlannedWorkoutInvitationPresentationState {
        PlannedWorkoutInvitationPresentationState.resolve(
            start: workout.scheduledStart,
            decision: response?.decision,
            organizerCancelled: lifecycleUpdate?.kind == .cancelled,
            snapshotCancelled: workout.cancelledAt != nil,
            roomPhase: roomPhase
        )
    }

    private var statusLabel: String {
        switch state {
        case .pending:
            if workout.allowInviteeExercises == true {
                return isMine
                    ? ATHLTHLocalization.choose(
                        english: "Shared draft · awaiting friend",
                        norwegian: "Invitasjon · venter på svar")
                    : ATHLTHLocalization.choose(
                        english: "Build this workout together",
                        norwegian: "Bygg denne økten sammen")
            }
            return isMine
                ? ATHLTHLocalization.choose(english: "Awaiting reply", norwegian: "Venter på svar")
                : ATHLTHLocalization.choose(english: "Invitation received", norwegian: "Venter på ditt svar")
        case .accepted:
            if roomPhase == .completed { return ATHLTHLocalization.choose(english: "Workout completed", norwegian: "Økten er fullført") }
            if roomPhase == .active { return ATHLTHLocalization.choose(english: "Workout in progress", norwegian: "Trening pågår") }
            return ATHLTHLocalization.choose(english: "Invitation accepted", norwegian: "Invitasjonen er godtatt")
        case .declined:
            return ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått")
        case .cancelled:
            return ATHLTHLocalization.choose(english: "Cancelled", norwegian: "Avlyst")
        }
    }

    private var statusColor: Color {
        switch state {
        case .cancelled, .declined: return .red
        case .accepted: return ATHLTHTheme.accentDeep
        case .pending: return ATHLTHTheme.mutedText
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                showingDetails = true
            } label: {
                HStack(alignment: .center, spacing: 11) {
                    Image(systemName: workout.kind.systemImage)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(width: 44, height: 44)
                        .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(workout.title)
                            .font(.system(size: 17, weight: .semibold, design: .serif))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(statusLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(statusColor)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if state == .cancelled || state == .declined {
                // Deliberately just a title, red state and a quiet date for history.
                if let start = workout.scheduledStart {
                    Text(start.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
            } else {
                Divider().overlay(ATHLTHTheme.border)
                VStack(alignment: .leading, spacing: 6) {
                    Label(workout.trainTogetherMode == .sameWorkout
                          ? ATHLTHLocalization.choose(english: "Same time, different locations", norwegian: "Samme tid, hvert vårt sted")
                          : ATHLTHLocalization.choose(english: "Train in person", norwegian: "Trener fysisk sammen"), systemImage: "person.2")
                    if let minutes = workout.durationMinutes {
                        Label("\(minutes) min", systemImage: "clock")
                    }
                    if workout.scheduledStart == nil {
                        Label(ATHLTHLocalization.choose(english: "Time not agreed", norwegian: "Tidspunkt ikke avtalt"), systemImage: "calendar")
                    }
                    if let start = workout.scheduledStart {
                        Label(
                            start.formatted(date: .abbreviated, time: .shortened),
                            systemImage: "calendar"
                        )
                        .lineLimit(1)
                    }
                    if workout.trainTogetherMode != .sameWorkout,
                       let point = workout.meetingPoint {
                        Label(point.name, systemImage: "mappin")
                            .lineLimit(1)
                    }
                }
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.primaryText)

                if isMine && state == .pending {
                    Button(role: .destructive) {
                        confirmingWithdrawal = true
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Withdraw invitation", norwegian: "Trekk tilbake invitasjon"), systemImage: "xmark.circle")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .disabled(isResponding)
                }

                if state == .accepted {
                    Button { showingDetails = true } label: {
                        Label(roomPhase == .completed
                              ? ATHLTHLocalization.choose(english: "View summary", norwegian: "Se sammendrag")
                              : ATHLTHLocalization.choose(english: "Open training room", norwegian: "Åpne treningsrom"),
                              systemImage: roomPhase == .completed ? "chart.bar" : "arrow.right.circle")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent).tint(ATHLTHTheme.accentDeep)
                }

                if state.canRespond && !isMine {
                    HStack {
                        Button(ATHLTHLocalization.choose(english: "View workout", norwegian: "Se økt")) {
                            showingDetails = true
                        }.buttonStyle(.bordered)
                        Menu {
                            Button(workout.allowInviteeExercises == true
                                   ? ATHLTHLocalization.choose(english: "Join planning", norwegian: "Bli med og planlegg")
                                   : ATHLTHLocalization.choose(english: "Accept", norwegian: "Godta"), action: onAccept)
                            Button(ATHLTHLocalization.choose(english: "Decline", norwegian: "Avslå"),
                                   role: .destructive, action: onDecline)
                        } label: {
                            Text(ATHLTHLocalization.choose(english: "Reply", norwegian: "Svar"))
                        }.buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                    .tint(ATHLTHTheme.accentDeep)
                    .disabled(isResponding)
                }
            }
        }
        .padding(state == .cancelled || state == .declined ? 12 : 14)
        .frame(maxWidth: 320, alignment: .leading)
        .athlthTrainTogetherCard(radius: 18)
        .confirmationDialog(
            ATHLTHLocalization.choose(english: "Withdraw invitation?", norwegian: "Trekke tilbake invitasjonen?"),
            isPresented: $confirmingWithdrawal, titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(english: "Withdraw invitation", norwegian: "Trekk tilbake invitasjon"), role: .destructive, action: onWithdraw)
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        }
        .sheet(isPresented: $showingDetails) {
            if workout.trainTogetherMode != nil && state != .cancelled && state != .declined {
                NavigationStack {
                    TrainTogetherLiveDraftRoomView(sourceWorkoutID: workout.sharedSourceSessionID ?? workout.id,
                        fallbackWorkout: workout, showsClose: true,
                        invitationResponse: !isMine && state == .pending ? { onAccept() } : nil,
                        invitationDecline: !isMine && state == .pending ? { onDecline(); showingDetails = false } : nil)
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            } else {
                ThreadWorkoutInvitationDetailsView(
                    workout: workout, state: state, organizerName: organizerName,
                    inviteeName: inviteeName, isMine: isMine, isResponding: isResponding,
                    onAccept: onAccept, onDecline: onDecline, onProposeChanges: onProposeChanges
                )
            }
        }
    }
}

/// Full premium invitation, kept out of the conversation cell's view tree.
private struct ThreadWorkoutInvitationDetailsView: View {
    @Environment(\.dismiss) private var dismiss
    let workout: PlannedSession
    let state: PlannedWorkoutInvitationPresentationState
    let organizerName: String
    let inviteeName: String
    let isMine: Bool
    let isResponding: Bool
    let onAccept: () -> Void
    let onDecline: () -> Void
    let onProposeChanges: () -> Void

    @State private var showsExercises = false
    @State private var showsStructure = false
    @StateObject private var sharedDraft = TrainTogetherLiveDraftStore()

    private var statusLabel: String {
        switch state {
        case .pending: return ATHLTHLocalization.choose(english: "Awaiting reply", norwegian: "Venter på svar")
        case .accepted: return workout.allowInviteeExercises == true
            ? ATHLTHLocalization.choose(
                english: "Building workout together", norwegian: "Bygger økt sammen")
            : ATHLTHLocalization.choose(english: "Accepted", norwegian: "Godtatt")
        case .declined: return ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått")
        case .cancelled: return ATHLTHLocalization.choose(english: "Cancelled", norwegian: "Avlyst")
        }
    }

    private var statusColor: Color {
        state == .cancelled || state == .declined ? .red : ATHLTHTheme.accentDeep
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(ATHLTHLocalization.choose(
                                english: "TRAINING INVITATION", norwegian: "TRENINGSINVITASJON"
                            ))
                            .font(.caption2.weight(.bold))
                            .tracking(1.6)
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            Spacer()
                            Image(systemName: workout.kind.systemImage)
                                .font(.title3)
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                                .frame(width: 48, height: 48)
                                .background(ATHLTHTheme.accentSoft,
                                            in: RoundedRectangle(cornerRadius: 16))
                        }
                        Text(workout.title)
                            .font(.system(size: 30, weight: .semibold, design: .serif))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                        Text(workout.kind.title + " · " + (
                            workout.trainTogetherMode == .sameWorkout
                            ? ATHLTHLocalization.choose(english: "Same time, different locations", norwegian: "Samme tid, hvert vårt sted")
                            : ATHLTHLocalization.choose(english: "Train in person", norwegian: "Trene fysisk sammen")
                        ))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        Text(statusLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(statusColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(statusColor.opacity(0.09), in: Capsule())
                    }
                    .padding(21)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        LinearGradient(
                            colors: [Color.white, ATHLTHTheme.champagneSoft.opacity(0.65)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 24)
                    )

                    detailSection(ATHLTHLocalization.choose(
                        english: "When and where", norwegian: "Tid og sted"
                    )) {
                        if let start = sharedDraft.workout?.scheduledStart ?? workout.scheduledStart {
                            detailRow(
                                icon: "calendar",
                                label: ATHLTHLocalization.choose(english: "Start", norwegian: "Start"),
                                value: start.formatted(date: .complete, time: .shortened)
                            )
                        }
                        if let proposed = sharedDraft.draft?.proposedDate {
                            detailRow(icon: "calendar.badge.clock",
                                      label: ATHLTHLocalization.choose(english: "New suggested date", norwegian: "Nytt datoforslag"),
                                      value: proposed.formatted(date: .complete, time: .shortened))
                        }
                        if let minutes = workout.durationMinutes {
                            detailRow(
                                icon: "clock",
                                label: ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"),
                                value: "\(minutes) min"
                            )
                        }
                        if workout.trainTogetherMode != .sameWorkout {
                            if let point = workout.meetingPoint {
                                detailRow(icon: "mappin.and.ellipse", label: point.name, value: point.address)
                                if let url = URL(string:
                                    "https://maps.apple.com/?ll=\(point.latitude),\(point.longitude)") {
                                    Link(destination: url) {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "Directions in Maps", norwegian: "Åpne i Kart"
                                            ),
                                            systemImage: "arrow.up.right"
                                        )
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(ATHLTHTheme.accentDeep)
                                    }
                                }
                            } else {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Meeting point not specified",
                                        norwegian: "Møtested er ikke oppgitt"
                                    ), systemImage: "mappin.slash"
                                )
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                        }
                    }

                    detailSection(ATHLTHLocalization.choose(
                        english: "Participants", norwegian: "Deltakere"
                    )) {
                        detailRow(
                            icon: "person.crop.circle",
                            label: ATHLTHLocalization.choose(english: "Organizer", norwegian: "Arrangør"),
                            value: organizerName
                        )
                        detailRow(
                            icon: "person.crop.circle",
                            label: ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert"),
                            value: inviteeName
                        )
                    }

                    detailSection(ATHLTHLocalization.choose(
                        english: "Workout", norwegian: "Økten"
                    )) {
                        HStack(spacing: 12) {
                            Label("\(workout.exercises.count) " +
                                ATHLTHLocalization.choose(english: "exercises", norwegian: "øvelser"),
                                  systemImage: "dumbbell")
                            if let km = workout.targetDistanceKilometers {
                                Label(String(format: "%.1f km", km), systemImage: "figure.run")
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.primaryText)

                        if !workout.exercises.isEmpty {
                            DisclosureGroup(
                                ATHLTHLocalization.choose(
                                    english: "See all exercises", norwegian: "Vis øvelser"
                                ),
                                isExpanded: $showsExercises
                            ) {
                                LazyVStack(alignment: .leading, spacing: 10) {
                                    ForEach(workout.exercises) { exercise in
                                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                                            Text(exercise.embeddedExercise.displayName)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            Text("\(exercise.sets) " +
                                                ATHLTHLocalization.choose(
                                                    english: "sets", norwegian: "sett"
                                                ))
                                                .foregroundStyle(ATHLTHTheme.mutedText)
                                        }
                                        .font(.subheadline)
                                    }
                                }
                                .padding(.top, 10)
                            }
                            .tint(ATHLTHTheme.accentDeep)
                        }

                        if !workout.resolvedWorkoutBlocks.isEmpty {
                            DisclosureGroup(
                                ATHLTHLocalization.choose(
                                    english: "Workout structure", norwegian: "Øktstruktur"
                                ),
                                isExpanded: $showsStructure
                            ) {
                                LazyVStack(alignment: .leading, spacing: 8) {
                                    ForEach(workout.resolvedWorkoutBlocks) { block in
                                        Text(block.title)
                                            .font(.subheadline)
                                    }
                                }
                                .padding(.top, 10)
                            }
                            .tint(ATHLTHTheme.accentDeep)
                        }
                    }

                    if sharedDraft.draft != nil && state != .cancelled && state != .declined {
                        detailSection(ATHLTHLocalization.choose(
                            english: "Shared planning lobby",
                            norwegian: "Felles planleggingslobby"
                        )) {
                            NavigationLink {
                                TrainTogetherLiveDraftRoomView(
                                    sourceWorkoutID: workout.id,
                                    fallbackWorkout: workout
                                )
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Open live workout",
                                        norwegian: "Åpne fellesøkt · avtal dato"
                                    ),
                                    systemImage: "person.2.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHTrainTogetherDesign.accent)

                            Text(sharedDraft.draft?.isCollaborative == true
                                ? ATHLTHLocalization.choose(
                                    english: "Both can add exercises and approve the final workout.",
                                    norwegian: "Begge kan legge til øvelser og godkjenne sluttresultatet."
                                )
                                : ATHLTHLocalization.choose(
                                    english: "The organizer edits; you can view and approve.",
                                    norwegian: "Arrangøren redigerer; du kan se og godkjenne."
                                ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }

                    if let notes = workout.notes, !notes.isEmpty {
                        detailSection(ATHLTHLocalization.choose(
                            english: "Notes", norwegian: "Notater"
                        )) {
                            Text(notes)
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHTheme.primaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    if state.canRespond && !isMine {
                        HStack(spacing: 10) {
                            Button(action: onDecline) {
                                Text(ATHLTHLocalization.choose(
                                    english: "Decline", norwegian: "Avslå"
                                ))
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button(action: onAccept) {
                                Text(ATHLTHLocalization.choose(
                                    english: workout.allowInviteeExercises == true
                                        ? "Join planning" : "Accept",
                                    norwegian: workout.allowInviteeExercises == true
                                        ? "Bli med og planlegg" : "Godta"
                                ))
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHTheme.accentDeep)
                            .disabled(sharedDraft.draft?.proposedStart != nil)
                        }
                        .disabled(isResponding)
                    }

                    if !isMine && sharedDraft.draft == nil &&
                       (state == .pending || state == .accepted) {
                        Button(action: onProposeChanges) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: workout.allowInviteeExercises == true
                                        ? "Add exercises or suggest changes"
                                        : "Suggest workout changes",
                                    norwegian: workout.allowInviteeExercises == true
                                        ? "Legg til øvelser eller foreslå endringer"
                                        : "Foreslå endringer i økten"
                                ),
                                systemImage: "square.and.pencil"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(ATHLTHTheme.accentDeep)
                        .disabled(isResponding)
                    }
                }
                .padding(17)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
            .task(id: workout.id) {
                await sharedDraft.refresh(workout.id)
            }
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Invitation", norwegian: "Invitasjon"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func detailSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(title)
                .font(.headline)
                .foregroundStyle(ATHLTHTheme.primaryText)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 21))
    }

    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            Spacer(minLength: 0)
        }
    }
}


// The calendar lobby deliberately reads status from invitation messages.
// The planned workout belongs to its creator, regardless of the response.
struct PlannedWorkoutLobbyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore

    let workout: PlannedSession
    // Home retains ownership of the real iPhone/Watch workout engines.
    var onStartWorkout: ((PlannedSession, WorkoutCaptureDevice) -> Void)? = nil
    var calendarOverview = false
    var onResumeWorkout: (() -> Void)? = nil
    @State private var showingFullLobby = false
    @State private var exercisesExpanded = false
    private var compactCalendar: Bool { calendarOverview && !showingFullLobby }
    private var calendarCancelled: Bool {
        workout.cancelledAt != nil || session.standalonePlannedSessions.first(where: { $0.id == workout.id })?.cancelledAt != nil || hasCancelledInvitation || sharedDraft.isWithdrawn(sourceWorkoutID) || lobbySession?.resolvedWorkoutPhase == .cancelled
    }
    private var calendarCompleted: Bool { session.recordedTimes(for: workout.id)?.endedAt != nil || lobbySession?.resolvedWorkoutPhase == .completed }

    @State private var messages: [DirectMessageRecord] = []
    @State private var isRefreshing = false
    @State private var hasLoaded = false
    @State private var loadError: String?
    @State private var openingReadyLobby = false
    @State private var confirmingSolo = false
    @State private var soloDevice: WorkoutCaptureDevice = .iPhone
    @State private var convertingSolo = false
    @State private var launchError: String?
    @State private var lifecycleError: String?
    @State private var isPublishingLifecycle = false
    @State private var showingWorkoutEditor = false
    @State private var confirmingCancelWorkout = false
    @State private var chatPartner: SocialProfileCard?
    @State private var reminderInFlight: Set<UUID> = []
    @StateObject private var sharedDraft = TrainTogetherLiveDraftStore()
    @State private var paceGate: ATHLTHLobbyPaceGate = .unavailable
    @StateObject private var lobbyCompanion = SocialWorkoutCompanionStore()

    private let service = SupabaseMessagingService()

    private struct InvitedAthlete: Identifiable {
        let id: UUID
        let decision: PlannedWorkoutInviteDecision?
    }

    private var sourceWorkoutID: UUID {
        workout.sharedSourceSessionID ?? workout.id
    }

    private var organizerID: UUID {
        workout.sharedSourceOwnerID ?? session.profile.userID
    }

    private var invitedAthletes: [InvitedAthlete] {
        // Build response lookup once. Previously we filtered, sorted and
        // decoded ALL invitation messages for EACH athlete on every SwiftUI
        // update. Lobby history can have up to 200 message rows.
        let relevant = messages.filter {
            $0.sourceObjectID == sourceWorkoutID &&
                $0.deletedAt == nil
        }
        var decisions: [UUID: PlannedWorkoutInviteDecision] = [:]
        for response in relevant
            .filter({ $0.shareVersion == 3 &&
                $0.recipientID == organizerID })
            .sorted(by: { $0.createdAt > $1.createdAt }) {
            guard decisions[response.senderID] == nil,
                  let detail = response.decodeSnapshot(
                    PlannedWorkoutInviteResponse.self
                  ),
                  detail.sourceWorkoutID == sourceWorkoutID else {
                continue
            }
            decisions[response.senderID] = detail.decision
        }

        let invitations = relevant
            .filter { $0.shareVersion == 2 &&
                $0.senderID == organizerID }
            .sorted { $0.createdAt > $1.createdAt }
        var seen = Set<UUID>()
        return invitations.compactMap { invitation in
            guard seen.insert(invitation.recipientID).inserted else {
                return nil
            }
            return InvitedAthlete(
                id: invitation.recipientID,
                decision: decisions[invitation.recipientID]
            )
        }
    }

    private var acceptedCount: Int {
        invitedAthletes.filter { $0.decision == .accepted }.count
    }

    private var canLaunchWorkout: Bool {
        // Planning covers all WorkoutKind cases; the recording callback
        // remains responsible for rejecting unsupported capture devices.
        onStartWorkout != nil && !calendarCancelled && !calendarCompleted
    }

    private var canStartSolo: Bool {
        isOrganizer && canLaunchWorkout && persistedWorkout?.permitsTrainTogetherSolo == true &&
        lobbySession == nil && social.coordinatedLobbySessionID == nil &&
        social.currentJoinedWorkoutSessionID == nil && !convertingSolo
    }

    private var canEnterReadyLobby: Bool {
        // Existing invitations (before the live-draft migration) keep their
        // old behavior. New invitations require both approvals of one revision.
        hasLoaded && loadError == nil &&
            !calendarCancelled && !calendarCompleted &&
            (sharedDraft.draft?.bothApproved ?? true)
    }

    private var canOpenCoordinatedLobby: Bool {
        canEnterReadyLobby && (sharedDraft.draft == nil || paceGate.permitsCoordinatedStart)
    }

    @MainActor private func refreshPaceGate() async {
        guard sharedDraft.draft != nil else { return }
        let result = try? await ATHLTHLobbyPaceGate.load(sourceWorkoutID)
        guard !Task.isCancelled else { return }
        paceGate = result ?? .unavailable
    }

    private var hasCancelledInvitation: Bool {
        let recipient = isOrganizer ? workout.invitedPartnerID : session.profile.userID
        guard let recipient else { return false }
        return PlannedWorkoutWithdrawalPolicy.cancellation(
            in: messages, sourceID: sourceWorkoutID, organizerID: organizerID,
            recipientID: recipient
        ) != nil
    }

    private var isOrganizer: Bool {
        organizerID == session.profile.userID
    }

    private var inviteeForReadyLobby: SocialProfileCard? {
        guard isOrganizer,
              let invitedPartnerID = workout.invitedPartnerID else {
            return nil
        }
        return social.trainingPartners.first {
            $0.userID == invitedPartnerID
        }
    }

    private var persistedWorkout: PlannedSession? {
        session.standalonePlannedSessions.first {
            $0.id == workout.id && !$0.isExplicitRestDay && $0.cancelledAt == nil
        }
    }

    // Never reopen another workout's minimized lobby from this card.
    private var matchingReadyLobbyID: UUID? {
        guard let activeID = social.coordinatedLobbySessionID,
              social.workoutSessions.contains(where: {
                  $0.id == activeID &&
                  $0.invitePayload?.workout.id == sourceWorkoutID
              }) else {
            return nil
        }
        return activeID
    }

    private var displayedWorkout: PlannedSession { sharedDraft.workout ?? persistedWorkout ?? workout }

    private var meetingMapURL: URL? {
        guard let point = displayedWorkout.meetingPoint,
              (-90...90).contains(point.latitude), (-180...180).contains(point.longitude) else { return nil }
        return URL(string: "https://maps.apple.com/?ll=\(point.latitude),\(point.longitude)")
    }

    private var lobbySession: SocialWorkoutSessionRecord? {
        if let active = social.activeWorkoutSession,
           active.invitePayload?.workout.id == sourceWorkoutID { return active }
        return social.workoutSessions.first {
            $0.invitePayload?.workout.id == sourceWorkoutID && $0.resolvedWorkoutPhase != .cancelled
        }
    }

    private var lobbyParticipants: [SocialWorkoutParticipantRecord] {
        guard let id = lobbySession?.id else { return [] }
        let active = social.activeWorkoutParticipants.filter { $0.sessionID == id }
        return active.isEmpty ? social.workoutParticipants.filter { $0.sessionID == id } : active
    }

    private var lobbyRoutes: [TrainingRoute] {
        var routes = session.savedRoutes
        if let route = lobbySession?.invitePayload?.route,
           !routes.contains(where: { $0.id == route.id }) { routes.append(route) }
        return routes
    }

    private func lobbyName(_ id: UUID) -> String {
        if id == session.profile.userID {
            return ATHLTHLocalization.choose(english: "You", norwegian: "Du")
        }
        return social.profile(for: id)?.resolvedName ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Deltaker")
    }

    private func calendarProfile(_ id: UUID) -> SocialProfileCard? {
        if id == session.profile.userID {
            let own = session.profile
            return SocialProfileCard(userID: own.userID, username: own.username, displayName: own.displayName,
                bio: nil, avatarURL: own.avatarURL?.absoluteString, profileVisibility: nil, createdAt: nil, updatedAt: nil)
        }
        return social.profile(for: id)
    }

    private var lobbyMarkers: [ATHLTHLobbyTrackMarker] {
        let people = lobbyParticipants.filter { $0.state != .declined }
        if !people.isEmpty {
            return people.map { person in
                 .workout(person: person, profile: calendarProfile(person.userID),
                         state: lobbyCompanion.liveStates.first { $0.sessionID == person.sessionID && $0.userID == person.userID },
                         targetKilometers: displayedWorkout.targetDistanceKilometers)
            }
        }
        var markers: [ATHLTHLobbyTrackMarker] = [
             .init(id: organizerID, name: lobbyName(organizerID), profile: calendarProfile(organizerID),
                  accepted: true, fraction: 0, status: ATHLTHLocalization.choose(english: "Organizer", norwegian: "Arrangør"))
        ]
        for invite in invitedAthletes where invite.decision != .declined {
            markers.append(.init(id: invite.id, name: lobbyName(invite.id), profile: calendarProfile(invite.id),
                                 accepted: invite.decision == .accepted, fraction: 0,
                                 status: invitationStatus(invite.decision).text))
        }
        // Show the known invited athlete even while the invitation history
        // loads or is temporarily unavailable; do not assert acceptance.
        let knownPartner = workout.sharedSourceOwnerID == nil ? workout.invitedPartnerID : session.profile.userID
        if let knownPartner, !markers.contains(where: { $0.id == knownPartner }),
           !invitedAthletes.contains(where: { $0.id == knownPartner && $0.decision == .declined }) {
            markers.append(.init(id: knownPartner, name: lobbyName(knownPartner), profile: calendarProfile(knownPartner), accepted: false, fraction: 0, status: ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert")))
        }
        return markers
    }

    private var lobbyStatus: some View {
        let markers = lobbyMarkers
        let accepted = markers.filter(\.accepted).count
        let ready = lobbyParticipants.filter { $0.state != .declined && $0.isReady }.count
        let approved = sharedDraft.draft.map { ($0.ownerApproved ? 1 : 0) + ($0.partnerApproved ? 1 : 0) } ?? accepted
        let phase = ATHLTHLobbyPhase.resolve(total: markers.count, accepted: accepted, approved: approved,
            ready: ready, started: lobbySession?.coordinatedStartAt != nil,
            training: lobbyParticipants.contains(where: \.isTraining),
            completed: calendarCompleted,
            cancelled: calendarCancelled)
        return ATHLTHLobbyStatusCard(phase: phase, total: markers.count, accepted: accepted,
            approved: approved, ready: ready, markers: markers,
            finishLabel: displayedWorkout.targetDistanceKilometers.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " km" })
    }

    @State private var showingApprovalRoom = false

    private var needsSharedApproval: Bool {
        guard let draft = sharedDraft.draft, !hasCancelledInvitation, !sharedDraft.isWithdrawn(sourceWorkoutID),
              lobbySession?.coordinatedStartAt == nil, lobbySession?.resolvedWorkoutPhase != .completed,
              draft.ownerID == session.profile.userID || draft.partnerID == session.profile.userID else { return false }
        let mineApproved = isOrganizer ? draft.ownerApproved : draft.partnerApproved
        return !mineApproved || (draft.proposedStart != nil && draft.proposedStartBy != session.profile.userID) ||
            (draft.bothApproved && !paceGate.permitsCoordinatedStart)
    }

    var body: some View {
        if workout.plannedGroupLobbyID != nil {
            PlannedGroupWorkoutLobbyView(workout: workout, onStartWorkout: onStartWorkout)
        } else if workout.trainTogetherMode != nil {
            TrainTogetherLiveDraftRoomView(sourceWorkoutID: sourceWorkoutID,
                fallbackWorkout: workout, onStartSolo: onStartWorkout,
                onResumeWorkout: onResumeWorkout, showsClose: true)
        } else {
            legacyBody
        }
    }

    private var legacyBody: some View {
        ATHLTHLobbyPage(maxWidth: 720) {
            if let loadError {
                Label(loadError, systemImage: "wifi.exclamationmark").font(.caption).foregroundStyle(.secondary)
            }
            if !compactCalendar && hasLoaded && loadError == nil { lobbyStatus }
            ATHLTHLobbyScheduleCard(
                date: displayedWorkout.scheduledStart,
                unscheduledText: ATHLTHLocalization.choose(english: "Not scheduled", norwegian: "Ikke avtalt"),
                place: displayedWorkout.trainTogetherMode == .physical ?
                    (displayedWorkout.meetingPoint?.name ?? ATHLTHLocalization.choose(english: "Meeting point not set", norwegian: "Møtested ikke valgt")) :
                    ATHLTHLocalization.choose(english: "Train wherever you like", norwegian: "Tren hvor du vil"),
                placeDetail: displayedWorkout.trainTogetherMode == .physical ? displayedWorkout.meetingPoint?.address : nil,
                workoutTitle: displayedWorkout.title,
                environment: displayedWorkout.trainTogetherIndoor.map { $0 ? ATHLTHLocalization.choose(english: "Indoors", norwegian: "Innendørs") : ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Utendørs") },
                mapURL: displayedWorkout.trainTogetherMode == .physical ? meetingMapURL : nil,
                meetingInstructions: displayedWorkout.trainTogetherMode == .physical ? displayedWorkout.meetingPoint?.instructions : nil
            )
            if compactCalendar && (hasLoaded && loadError == nil || calendarCancelled || calendarCompleted) { lobbyStatus }
            if hasLoaded || compactCalendar { ATHLTHLobbyPeopleCard(markers: lobbyMarkers) }
            if compactCalendar {
                ATHLTHTrainTogetherSurface {
                    DisclosureGroup(isExpanded: $exercisesExpanded) {
                        ATHLTHLobbyExerciseCard(workout: displayedWorkout, routes: lobbyRoutes) { EmptyView() }
                    } label: {
                        Label("Øvelser og deløkter", systemImage: "list.bullet.rectangle").font(.headline)
                    }.tint(ATHLTHTrainTogetherDesign.accent)
                }
            } else {
            if sharedDraft.draft != nil { sharedPlanningCard }
            ATHLTHLobbyExerciseCard(workout: displayedWorkout, routes: lobbyRoutes, collapsible: true) {
                if let minutes = displayedWorkout.durationMinutes {
                    Label("\(minutes) min", systemImage: "clock").font(.caption).foregroundStyle(.secondary)
                }
            }
            ATHLTHLobbyParticipantManagement { participantsCard }
            if calendarCancelled || calendarCompleted {
                Label(calendarCancelled ? ATHLTHLocalization.choose(english: "Cancelled", norwegian: "Avlyst") : ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført"), systemImage: calendarCancelled ? "xmark.circle" : "checkmark.circle")
            } else {
                startOptionsCard
                if isOrganizer { organizerActions }
            }
            Text(displayedWorkout.permitsTrainTogetherSolo
                 ? ATHLTHLocalization.choose(english: "You can keep the workout and train alone if your partner cannot join.", norwegian: "Du kan beholde økten og trene alene hvis den andre ikke deltar.")
                 : ATHLTHLocalization.choose(english: "This workout is planned for shared participation only.", norwegian: "Denne økten er planlagt for felles gjennomføring."))
            .font(.caption).foregroundStyle(ATHLTHTheme.mutedText).padding(.horizontal, 5)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if compactCalendar {
                VStack(spacing: 8) {
                    if needsSharedApproval && !calendarCancelled && !calendarCompleted {
                        ATHLTHLobbyApprovalAction(title: ATHLTHLocalization.choose(english: "To approve", norwegian: "Til godkjenning")) { showingApprovalRoom = true }
                    }
                    if openingReadyLobby { ProgressView().controlSize(.small) }
                    if let launchError { Text(launchError).font(.caption).foregroundStyle(.red) }
                    HStack(spacing: 10) {
                        Button { showingFullLobby = true } label: {
                            Label("Åpne lobby", systemImage: "person.2").frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                        if calendarCompleted {
                            ATHLTHCalendarRecordedResult(workout: workout, confirmedComplete: true)
                        } else if !calendarCancelled, let onResumeWorkout {
                            Button(action: onResumeWorkout) {
                                Label("Fortsett økt", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.borderedProminent)
                        } else if !calendarCancelled && !calendarCompleted && onStartWorkout != nil {
                            Menu {
                                if matchingReadyLobbyID != nil {
                                    Button("Fortsett til klar-lobby", systemImage: "person.2") { social.presentCoordinatedLobby() }
                                } else if isOrganizer, let friend = inviteeForReadyLobby {
                                    Button("Felles oppstart", systemImage: "person.2") { Task { await openReadyLobby(with: friend) } }
                                        .disabled(!canOpenCoordinatedLobby || social.coordinatedLobbySessionID != nil)
                                } else {
                                    Button("Start på iPhone", systemImage: "iphone") { startIndependently(using: .iPhone) }
                                        .disabled(!canOpenCoordinatedLobby || persistedWorkout == nil || social.coordinatedLobbySessionID != nil)
                                    Button("Start på Watch", systemImage: "applewatch") { startIndependently(using: .appleWatch) }
                                        .disabled(!canOpenCoordinatedLobby || persistedWorkout == nil || !watchConnection.isVerifiedForLiveLaunch || social.coordinatedLobbySessionID != nil)
                                }
                                if canStartSolo {
                                    Button("Start alene på iPhone", systemImage: "iphone") { chooseSolo(.iPhone) }
                                    Button("Start alene på Watch", systemImage: "applewatch") { chooseSolo(.appleWatch) }
                                        .disabled(!watchConnection.isVerifiedForLiveLaunch)
                                }
                                if needsSharedApproval { Button("Til godkjenning", systemImage: "checkmark.shield") { showingApprovalRoom = true } }
                            } label: {
                                Label(matchingReadyLobbyID != nil ? ATHLTHLocalization.choose(english: "Continue to lobby", norwegian: "Fortsett til lobby") : ATHLTHLocalization.choose(english: "Start workout", norwegian: "Start økt"), systemImage: "play.fill")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.borderedProminent)
                            .disabled(!canLaunchWorkout || !hasLoaded || loadError != nil || openingReadyLobby)
                        }
                    }.padding(.horizontal, 16)
                }.padding(.vertical, 10).background(ATHLTHTrainTogetherDesign.canvas)
            } else if needsSharedApproval && !calendarCancelled && !calendarCompleted {
                ATHLTHLobbyApprovalAction(title: ATHLTHLocalization.choose(english: "To approve", norwegian: "Til godkjenning")) {
                    showingApprovalRoom = true
                }
            }
        }
        .confirmationDialog("Trene alene?", isPresented: $confirmingSolo, titleVisibility: .visible) {
            Button("Start alene") { Task { await convertAndLaunchSolo() } }
            Button("Behold fellesøkten", role: .cancel) {}
        } message: {
            Text("Den andre får beskjed om at fellesøkten avlyses. Du beholder økten i kalenderen.")
        }
        .navigationDestination(isPresented: $showingApprovalRoom) {
            TrainTogetherLiveDraftRoomView(
                sourceWorkoutID: sourceWorkoutID,
                fallbackWorkout: sharedDraft.draft?.workout ?? workout,
                initiallyShowsApprovals: true,
                onOpenReady: isOrganizer && canLaunchWorkout ? {
                    if matchingReadyLobbyID != nil { social.presentCoordinatedLobby() }
                    else if let friend = inviteeForReadyLobby { Task { await openReadyLobby(with: friend) } }
                } : nil
            )
        }
        .navigationTitle(ATHLTHLocalization.choose(english: "Shared workout", norwegian: "Fellesøkt"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if calendarOverview {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingFullLobby.toggle() } label: {
                        Label(showingFullLobby ? ATHLTHLocalization.choose(english: "Workout overview", norwegian: "Øktoversikt") : ATHLTHLocalization.choose(english: "Train together", norwegian: "Tren sammen"), systemImage: showingFullLobby ? "calendar" : "person.2")
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Ferdig") { dismiss() } }
            }
            if !compactCalendar && isOrganizer && !calendarCancelled && !calendarCompleted && !lobbyParticipants.contains(where: { $0.workoutStartedAt != nil }) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avlys"), role: .destructive) {
                        confirmingCancelWorkout = true
                    }
                    .foregroundStyle(.red).font(.subheadline.weight(.semibold)).disabled(isPublishingLifecycle)
                }
            }
        }
        .refreshable { await refresh(); await sharedDraft.refresh(sourceWorkoutID, quiet: true) }
        .task(id: scenePhase == .active ? lobbySession?.id : nil) {
            guard scenePhase == .active else { return }
            guard let id = lobbySession?.id else { return }
            while !Task.isCancelled {
                guard lobbySession?.resolvedWorkoutPhase != .completed,
                      lobbySession?.resolvedWorkoutPhase != .cancelled else { break }
                if scenePhase == .active {
                    try? await social.refreshWorkoutLobby(sessionID: id, promoteToActive: false)
                    await lobbyCompanion.refresh(sessionID: id)
                }
                do { try await Task.sleep(for: .seconds(5)) } catch { break }
            }
        }
        .tint(ATHLTHTrainTogetherDesign.accent)
        .sheet(item: $chatPartner) { profile in
            NavigationStack {
                DirectMessageThreadView(friend: profile)
            }
        }
        .sheet(isPresented: $showingWorkoutEditor) {
            SessionEditorView(
                standaloneDate: workout.scheduledStart ?? Date(),
                initialSourceWorkout: persistedWorkout ?? workout,
                preserveSourceID: true,
                onPreparedWorkout: { revised in
                    Task { await publishLifecycle(.updated, revision: revised) }
                }
            )
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Cancel this planned group workout?",
                norwegian: "Avlyse den planlagte fellesøkten?"
            ),
            isPresented: $confirmingCancelWorkout,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Cancel workout for everyone",
                norwegian: "Avlys for alle"
            ), role: .destructive) {
                Task { await publishLifecycle(.cancelled, revision: nil) }
            }
            Button(ATHLTHLocalization.choose(
                english: "Keep workout", norwegian: "Behold økten"
            ), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Participants will be notified and their ATHLTH calendar copies removed.",
                norwegian: "Deltakerne varsles, og ATHLTH-økten fjernes fra kalenderen deres."
            ))
        }
        .task(id: sourceWorkoutID) {
            await sharedDraft.refresh(sourceWorkoutID)
            await refreshPaceGate()
            await refresh()
            // Resolve only mutual partner profiles. Full Community refresh
            // fan-outs across feed, inbox, challenges and workout sessions.
            if (organizerID != session.profile.userID &&
                social.profile(for: organizerID) == nil) ||
                invitedAthletes.contains(where: {
                    $0.id != session.profile.userID &&
                    social.profile(for: $0.id) == nil
                }) {
                await social.refreshHomeFriends()
            }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(40))
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                if scenePhase == .active {
                    await refresh()
                    await sharedDraft.refresh(sourceWorkoutID, quiet: true)
                    await refreshPaceGate()
                }
            }
        }
        .task(id: sourceWorkoutID) {
            await sharedDraft.watch(sourceWorkoutID)
        }
        .onChange(of: messaging.plannedInvitationMessages[sourceWorkoutID]) { _, latest in
            guard let latest else { return }
            if messages != latest { messages = latest }
            hasLoaded = true
            loadError = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await refresh()
                    await sharedDraft.refresh(sourceWorkoutID, quiet: true)
                    await refreshPaceGate()
                }
            }
        }
    }

    private var sharedPlanningCard: some View {
        ATHLTHTrainTogetherSurface {
            VStack(alignment: .leading, spacing: 10) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Shared workout",
                        norwegian: "Fellesøkten"
                    ),
                    systemImage: "person.2.fill"
                )
                .font(.headline)

                NavigationLink {
                    TrainTogetherLiveDraftRoomView(
                        sourceWorkoutID: sourceWorkoutID,
                        fallbackWorkout: sharedDraft.draft?.workout ?? workout,
                        onOpenReady: isOrganizer && canLaunchWorkout ? {
                            if matchingReadyLobbyID != nil {
                                social.presentCoordinatedLobby()
                            } else if let friend = inviteeForReadyLobby {
                                Task { await openReadyLobby(with: friend) }
                            }
                        } : nil
                    )
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Open workout",
                            norwegian: "Se økten"
                        ),
                        systemImage: "square.and.pencil"
                    )
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTrainTogetherDesign.accent)

                if sharedDraft.draft?.bothApproved == true, let detail = paceGate.detail {
                    Label(detail, systemImage: "clock")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(canOpenCoordinatedLobby
                    ? ATHLTHLocalization.choose(
                        english: "Approved by both. Ready lobby is available.",
                        norwegian: "Godkjent av begge. Klar-lobbyen er tilgjengelig."
                    )
                    : ATHLTHLocalization.choose(
                        english: "Both must approve the latest workout before Ready.",
                        norwegian: "Begge må godkjenne siste versjon før dere kan trykke Klar."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
        }
    }

    /// A planned invitation is not an active recording. The shared
    /// ready lobby is created only when the organizer explicitly opens it.
    /// This reuses the app's server-authorized ready and 3-2-1 workflow.
    private var organizerActions: some View {
        ATHLTHTrainTogetherSurface {
            HStack(spacing: 9) {
                Button {
                    showingWorkoutEditor = true
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Edit group workout", norwegian: "Endre fellesøkt"
                        ),
                        systemImage: "square.and.pencil"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHTrainTogetherDesign.accent)
                .disabled(isPublishingLifecycle)


            }

            if isPublishingLifecycle {
                ProgressView(ATHLTHLocalization.choose(
                    english: "Notifying participants…",
                    norwegian: "Varsler deltakerne…"
                ))
                .font(.caption)
            }
            if let lifecycleError {
                Label(lifecycleError, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    @MainActor
    private func publishLifecycle(
        _ kind: WorkoutInviteLifecycleUpdate.Kind,
        revision: PlannedSession?
    ) async {
        guard isOrganizer, !isPublishingLifecycle,
              let current = persistedWorkout else { return }
        if let lobbyID = matchingReadyLobbyID,
           social.workoutParticipants.contains(where: {
               $0.sessionID == lobbyID && $0.workoutStartedAt != nil
           }) {
            lifecycleError = ATHLTHLocalization.choose(
                english: "The shared workout has already started.",
                norwegian: "Fellesøkten er allerede startet."
            )
            return
        }
        if kind == .updated {
            guard let revision,
                  revision.id == sourceWorkoutID,
                  revision.scheduledStart != nil else {
                lifecycleError = ATHLTHLocalization.choose(
                    english: "A valid scheduled workout is required.",
                    norwegian: "Økten må ha en gyldig planlagt starttid."
                )
                return
            }
        }
        isPublishingLifecycle = true
        defer { isPublishingLifecycle = false }
        lifecycleError = nil
        if kind == .cancelled {
            do {
                try await messaging.withdrawPlannedWorkout(
                    sourceID: sourceWorkoutID, session: session, social: social)
                dismiss()
            } catch { lifecycleError = error.localizedDescription }
            return
        }
        let change = WorkoutInviteLifecycleUpdate(
            sourceWorkoutID: sourceWorkoutID,
            organizerID: organizerID,
            kind: kind,
            updatedWorkout: kind == .updated ? revision : nil,
            occurredAt: Date()
        )
        do {
            let attachment = try MessageShareDraft(
                kind: .workout,
                title: current.title,
                subtitle: kind == .cancelled
                    ? ATHLTHLocalization.choose(
                        english: "Workout cancelled", norwegian: "Økt avlyst"
                    )
                    : ATHLTHLocalization.choose(
                        english: "Workout updated", norwegian: "Økt oppdatert"
                    ),
                snapshot: change,
                sourceObjectID: sourceWorkoutID,
                sourceOwnerID: organizerID,
                shareVersion: 6
            )
            for invited in invitedAthletes {
                let conversationID = try await messaging.openConversation(
                    with: invited.id
                )
                let text = kind == .cancelled
                    ? ATHLTHLocalization.choose(
                        english: "Our planned workout has been cancelled.",
                        norwegian: "Den planlagte fellesøkten er avlyst."
                    )
                    : ATHLTHLocalization.choose(
                        english: "Our planned workout was updated. Check the new details in ATHLTH.",
                        norwegian: "Fellesøkten er oppdatert. Se de nye detaljene i ATHLTH."
                    )
                guard await messaging.send(
                    to: invited.id,
                    conversationID: conversationID,
                    body: text,
                    attachment: attachment
                ) else {
                    lifecycleError = messaging.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not notify everyone. Try again.",
                            norwegian: "Kunne ikke varsle alle. Prøv igjen."
                        )
                    return
                }
            }
            // An old ready lobby must never outlive changed meeting details.
            if let lobbyID = matchingReadyLobbyID {
                await social.cancelActiveWorkout(sessionID: lobbyID)
            }

            if kind == .cancelled {
                session.removeStandalonePlannedSession(current.id)
            } else if let revision {
                session.updateStandalonePlannedSession(revision)
            }
            showingWorkoutEditor = false
            dismiss()
        } catch {
            lifecycleError = error.localizedDescription
        }
    }

    private var startOptionsCard: some View {
        ATHLTHTrainTogetherSurface {
            VStack(alignment: .leading, spacing: 13) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Ready to train?",
                        norwegian: "Klar for økten?"
                    ),
                    systemImage: "person.2.circle"
                )
                .font(.headline)
                .foregroundStyle(ATHLTHTheme.primaryText)

                if isOrganizer && inviteeForReadyLobby != nil {
                    if let friend = inviteeForReadyLobby {
                        Button {
                            if matchingReadyLobbyID != nil {
                                social.presentCoordinatedLobby()
                            } else {
                                Task { await openReadyLobby(with: friend) }
                            }
                        } label: {
                            Label(
                                matchingReadyLobbyID != nil
                                    ? ATHLTHLocalization.choose(
                                        english: "Return to ready lobby",
                                        norwegian: "Tilbake til klar-lobby"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Open ready lobby",
                                        norwegian: ATHLTHLocalization.choose(english: "Open ready lobby", norwegian: "Åpne klar-lobby")
                                    ),
                                systemImage: "person.2.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTrainTogetherDesign.accent)
                        .disabled(
                            openingReadyLobby || !canLaunchWorkout ||
                            !canEnterReadyLobby ||
                            (social.coordinatedLobbySessionID != nil &&
                             matchingReadyLobbyID == nil)
                        )
                    } else {
                        Text(ATHLTHLocalization.choose(
                            english: "Your selected friend must be a mutual follow to join a live lobby.",
                            norwegian: "Vennen må følge deg gjensidig for å delta i en felles startlobby."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }

                    Text(ATHLTHLocalization.choose(
                        english: "A start invitation opens a shared lobby. Each person chooses a device, taps Ready and can wait for the synchronized 3-2-1 start. The organizer can also start independently.",
                        norwegian: "Vennen får en startinvitasjon til en felles lobby. Begge velger enhet og trykker Klar, og kan vente på felles 3–2–1-start. Arrangøren kan også starte alene."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }

                if canLaunchWorkout &&
                    !(isOrganizer && inviteeForReadyLobby != nil) {
                    HStack(spacing: 9) {
                        Button {
                            startIndependently(using: .iPhone)
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Start on iPhone",
                                    norwegian: "Start på iPhone"
                                ),
                                systemImage: "iphone"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .tint(ATHLTHTrainTogetherDesign.accent)
                        .disabled(
                            openingReadyLobby || !canOpenCoordinatedLobby ||
                            persistedWorkout == nil ||
                            social.coordinatedLobbySessionID != nil
                        )

                        Button {
                            startIndependently(using: .appleWatch)
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Start on Watch",
                                    norwegian: "Start på Watch"
                                ),
                                systemImage: "applewatch"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .tint(ATHLTHTrainTogetherDesign.accent)
                        .disabled(
                            openingReadyLobby || !canOpenCoordinatedLobby ||
                            persistedWorkout == nil ||
                            !watchConnection.isVerifiedForLiveLaunch ||
                            social.coordinatedLobbySessionID != nil
                        )
                    }
                }

                if canStartSolo {
                    Menu {
                        Button("iPhone", systemImage: "iphone") { chooseSolo(.iPhone) }
                        Button("Apple Watch", systemImage: "applewatch") { chooseSolo(.appleWatch) }
                            .disabled(!watchConnection.isVerifiedForLiveLaunch)
                    } label: {
                        Label("Start alene", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }.buttonStyle(.bordered).tint(ATHLTHTrainTogetherDesign.accent)
                }
                if convertingSolo { ProgressView().controlSize(.small) }
                if openingReadyLobby {
                    ProgressView(ATHLTHLocalization.choose(
                        english: "Opening lobby…",
                        norwegian: "Åpner lobby…"
                    ))
                }
                if let launchError {
                    Label(launchError, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func chooseSolo(_ device: WorkoutCaptureDevice) {
        soloDevice = device
        confirmingSolo = true
    }

    @MainActor private func convertAndLaunchSolo() async {
        guard canStartSolo else { return }
        let owner = session.profile.userID
        convertingSolo = true
        defer { convertingSolo = false }
        do {
            try await messaging.withdrawPlannedWorkout(sourceID: sourceWorkoutID, session: session, social: social, keepAsSolo: true)
            guard session.profile.userID == owner,
                  let local = session.standalonePlannedSessions.first(where: {
                      $0.id == sourceWorkoutID && $0.trainTogetherMode == nil && $0.cancelledAt == nil
                  }) else { return }
            onStartWorkout?(local, soloDevice)
        } catch { launchError = error.localizedDescription }
    }

    private func startIndependently(using device: WorkoutCaptureDevice) {
        guard let persistedWorkout, canLaunchWorkout,
              canOpenCoordinatedLobby, !openingReadyLobby,
              social.coordinatedLobbySessionID == nil else {
            return
        }
        Task { @MainActor in
            let local = await LobbyPaceGoal.localLaunchWorkout(persistedWorkout, userID: session.profile.userID, routes: session.savedRoutes)
            guard !Task.isCancelled else { return }
            onStartWorkout?(local, device)
        }
    }

    @MainActor
    private func openReadyLobby(with friend: SocialProfileCard) async {
        await sharedDraft.refresh(sourceWorkoutID)
        await refreshPaceGate()
        guard !openingReadyLobby, canLaunchWorkout, canOpenCoordinatedLobby,
              social.coordinatedLobbySessionID == nil,
              let persistedWorkout,
              persistedWorkout.invitedPartnerID == friend.userID else {
            return
        }
        openingReadyLobby = true
        launchError = nil

        // Launch exactly the mutually approved revision. Gear and music
        // remain private to the creator and never go to the partner.
        var approvedWorkout = sharedDraft.draft?.workout ?? persistedWorkout
        approvedWorkout.gearIDs = persistedWorkout.gearIDs
        approvedWorkout.spotifyPlaylist = persistedWorkout.spotifyPlaylist
        approvedWorkout.spotifyAutoplayOnStart =
            persistedWorkout.spotifyAutoplayOnStart
        // The shared snapshot excludes interval music too. Do not reinsert it
        // into the server-approved payload used by the coordinated start gate.
        approvedWorkout.spotifyIntervalTrack = nil

        // Invitation scheduling must not start a recorder. Starting the
        // ready lobby creates a distinct real-time participation session.
        let approved = await social.beginWorkoutWithFriends(
            title: approvedWorkout.title,
            kind: approvedWorkout.kind,
            friends: [friend],
            creatorName: session.profile.displayName,
            creatorUsername: session.profile.username,
            invitePayload: SocialWorkoutInvitePayload(
                workout: approvedWorkout,
                participationMode: approvedWorkout.trainTogetherMode == .sameWorkout
                    ? .remote : .physical,
                maxParticipants: 2,
                startIndependently: false
            ),
            creatorCaptureDevice: .iPhone
        )

        openingReadyLobby = false
        guard approved else {
            if let reason = social.errorMessage {
                launchError = reason
            }
            return
        }
        guard session.standalonePlannedSessions.contains(where: {
            $0.id == persistedWorkout.id
        }) else {
            await social.markCurrentJoinedWorkoutLaunchFailed()
            launchError = ATHLTHLocalization.choose(
                english: "This planned workout is no longer available.",
                norwegian: "Denne planlagte økten finnes ikke lenger."
            )
            return
        }

        let recordingDevice: WorkoutCaptureDevice
        if let joinedID = social.currentJoinedWorkoutSessionID {
            recordingDevice = social.proposedCreatorCaptureDevice(for: joinedID)
        } else {
            recordingDevice = .iPhone
        }
        let localLaunch = await LobbyPaceGoal.localLaunchWorkout(approvedWorkout, userID: session.profile.userID, routes: session.savedRoutes)
        guard !Task.isCancelled else { return }
        onStartWorkout?(localLaunch, recordingDevice)
    }

    private var participantsCard: some View {
        ATHLTHTrainTogetherSurface {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ATHLTHLocalization.choose(
                            english: "Participants",
                            norwegian: "Deltakere"
                        ))
                        .font(.headline)
                        Text(ATHLTHLocalization.choose(
                            english: "\(acceptedCount) of \(invitedAthletes.count) accepted",
                            norwegian: "\(acceptedCount) av \(invitedAthletes.count) godtatt"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    Spacer()
                    Button {
                        Task { await refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 38, height: 38)
                            .background(Color.white.opacity(0.7), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isRefreshing)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Refresh invitation status",
                        norwegian: "Oppdater invitasjonsstatus"
                    ))
                }

                Divider()
                athleteRow(
                    userID: organizerID,
                    status: ATHLTHLocalization.choose(
                        english: "Organizer", norwegian: "Arrangør"
                    ),
                    icon: "star.circle.fill",
                    tint: ATHLTHTrainTogetherDesign.accent
                )

                ForEach(invitedAthletes) { athlete in
                    Divider()
                    let status = invitationStatus(athlete.decision)
                    athleteRow(
                        userID: athlete.id,
                        status: status.text,
                        icon: status.icon,
                        tint: status.color
                    )
                }

                if isRefreshing && !hasLoaded {
                    HStack(spacing: 9) {
                        ProgressView().controlSize(.small)
                        Text(ATHLTHLocalization.choose(
                            english: "Loading invitation status…",
                            norwegian: "Henter invitasjonsstatus…"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                } else if hasLoaded && invitedAthletes.isEmpty {
                    Text(ATHLTHLocalization.choose(
                        english: "No sent invitations were found for this workout yet.",
                        norwegian: "Ingen sendte invitasjoner er funnet for denne økten ennå."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }

                if let loadError {
                    Label(loadError, systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func athleteRow(
        userID: UUID,
        status: String,
        icon: String,
        tint: Color
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 34))
                .foregroundStyle(ATHLTHTrainTogetherDesign.accent.opacity(0.75))
                .frame(width: 42, height: 42)
                .background(Color.white.opacity(0.6), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(userID == session.profile.userID
                    ? ATHLTHLocalization.choose(english: "You", norwegian: "Du")
                    : social.profile(for: userID)?.resolvedName ??
                        ATHLTHLocalization.choose(
                            english: "Athlete", norwegian: "Deltaker"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Label(status, systemImage: icon)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(tint)
            }
            Spacer(minLength: 0)

            if userID != session.profile.userID,
               let profile = social.profile(for: userID) {
                Button {
                    chatPartner = profile
                } label: {
                    Image(systemName: "bubble.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .background(
                            ATHLTHTrainTogetherDesign.accentSoft,
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Message participant",
                    norwegian: "Send melding til deltaker"
                ))

                if isOrganizer,
                   invitedAthletes.first(where: { $0.id == userID })?.decision == nil {
                    Button {
                        Task { await remindParticipant(userID) }
                    } label: {
                        Image(systemName: "bell")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .disabled(!canRemind(userID))
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Send invitation reminder",
                        norwegian: "Send invitasjonspåminnelse"
                    ))
                }
            }
        }
    }

    private func canRemind(_ recipientID: UUID) -> Bool {
        guard isOrganizer, !reminderInFlight.contains(recipientID) else {
            return false
        }
        let key = "athlth.plannedInvite.reminder.\(sourceWorkoutID).\(recipientID)"
        guard let last = UserDefaults.standard.object(forKey: key) as? Date else {
            return true
        }
        return Date().timeIntervalSince(last) >= 900
    }

    @MainActor
    private func remindParticipant(_ recipientID: UUID) async {
        guard canRemind(recipientID) else { return }
        reminderInFlight.insert(recipientID)
        defer { reminderInFlight.remove(recipientID) }
        do {
            let id = try await messaging.openConversation(with: recipientID)
            let text = ATHLTHLocalization.choose(
                english: "Reminder: please reply to the invitation for \(workout.title) in ATHLTH.",
                norwegian: "Påminnelse: Svar gjerne på invitasjonen til \(workout.title) i ATHLTH."
            )
            if await messaging.send(
                to: recipientID, conversationID: id, body: text
            ) {
                let key = "athlth.plannedInvite.reminder.\(sourceWorkoutID).\(recipientID)"
                UserDefaults.standard.set(Date(), forKey: key)
            } else {
                lifecycleError = messaging.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Could not send reminder.",
                        norwegian: "Kunne ikke sende påminnelse."
                    )
            }
        } catch {
            lifecycleError = error.localizedDescription
        }
    }

    private func invitationStatus(
        _ decision: PlannedWorkoutInviteDecision?
    ) -> (text: String, icon: String, color: Color) {
        switch decision {
        case .accepted:
            return (ATHLTHLocalization.choose(
                english: "Accepted", norwegian: "Godtatt"),
                "checkmark.circle.fill", ATHLTHTheme.premiumGold)
        case .declined:
            return (ATHLTHLocalization.choose(
                english: "Declined", norwegian: "Avslått"),
                "xmark.circle.fill", .red)
        case .none:
            return (ATHLTHLocalization.choose(
                english: "Invited · awaiting reply",
                norwegian: "Invitert · venter på svar"),
                "clock", ATHLTHTrainTogetherDesign.accent)
        }
    }

    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            hasLoaded = true
        }
        do {
            let latest = try await messaging.refreshPlannedInvitation(sourceWorkoutID)
            guard !Task.isCancelled else { return }
            // Do not invalidate the lobby when the status has not changed.
            if messages != latest { messages = latest }
            session.syncSharedWorkoutLifecycles(from: latest)
            if loadError != nil { loadError = nil }
        } catch {
            loadError = ATHLTHLocalization.choose(
                english: "Unable to refresh status. Try again.",
                norwegian: "Kunne ikke oppdatere status. Prøv igjen."
            )
        }
    }
}


/// Fixed planned recipe using the existing multi-participant session.
struct PlannedGroupWorkoutLobbyView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var session: AppSessionStore
    let workout: PlannedSession
    var onStartWorkout: ((PlannedSession, WorkoutCaptureDevice) -> Void)? = nil
    @State private var error: String?
    @State private var working = false
    @State private var loaded = false
    @State private var guestInvite: SocialWorkoutInviteDisplay?
    private var roomID: UUID { workout.plannedGroupLobbyID ?? workout.id }
    private var room: SocialWorkoutSessionRecord? {
        social.workoutSessions.first(where: { $0.id == roomID })
    }
    private var people: [SocialWorkoutParticipantRecord] {
        social.workoutParticipants.filter { $0.sessionID == roomID }
    }
    private var mine: SocialWorkoutParticipantRecord? {
        people.first { $0.userID == social.currentUserID }
    }
    private var recipe: PlannedSession { room?.invitePayload?.workout ?? workout }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ATHLTHLobbyScheduleCard(date: recipe.scheduledStart,
                    unscheduledText: ATHLTHLocalization.choose(english: "Not agreed yet", norwegian: "Ikke avtalt"),
                    place: recipe.meetingPoint?.name ?? (recipe.trainTogetherMode == .physical ? ATHLTHLocalization.choose(english: "Meeting point not chosen", norwegian: "Møtested ikke valgt") : ATHLTHLocalization.choose(english: "Train anywhere", norwegian: "Tren hvor du vil")),
                    placeDetail: recipe.meetingPoint?.address, workoutTitle: recipe.title,
                    environment: recipe.trainTogetherIndoor.map { $0 ? ATHLTHLocalization.choose(english: "Indoors", norwegian: "Innendørs") : ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Utendørs") })
                ATHLTHLobbyExerciseCard(workout: recipe, routes: session.savedRoutes) { EmptyView() }
                ATHLTHTrainTogetherSurface {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Deltakere").font(.headline)
                        ForEach(people) { person in
                            HStack {
                                Text(person.displayNameSnapshot)
                                Spacer()
                                Text(person.state == .creator ? ATHLTHLocalization.choose(english: "Organizer", norwegian: "Arrangør") :
                                    person.state == .accepted ? (person.isReady ? ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar") : ATHLTHLocalization.choose(english: "Accepted", norwegian: "Godtatt")) :
                                    person.state == .declined ? ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått") : ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
                if !loaded { ProgressView() }
                if room?.status == .active, let mine {
                    if mine.state == .invited, let room {
                        Button {
                            Task { await respondToGroupInvite(room: room, participant: mine, accept: true) }
                        } label: {
                            Label("Godta invitasjon", systemImage: "checkmark.circle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.borderedProminent).disabled(working)
                        Button("Avslå", role: .destructive) {
                            Task { await respondToGroupInvite(room: room, participant: mine, accept: false) }
                        }.disabled(working)
                    } else if mine.state == .creator {
                        Button {
                            guard !working else { return }
                            working = true
                            Task { @MainActor in
                                defer { working = false }
                                if await social.enterPlannedGroupReadyLobby(sessionID: roomID) {
                                    let device = social.proposedCreatorCaptureDevice(for: roomID)
                                    if let onStartWorkout { onStartWorkout(workout, device) }
                                    else { social.requestSharedRoomLaunch(workoutID: workout.id, sessionID: roomID, device: device) }
                                } else if let message = social.errorMessage { error = message }
                            }
                        } label: {
                            Label("Åpne klar-lobby", systemImage: "person.3").frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.borderedProminent).disabled(working)
                    } else if mine.state == .accepted, let room {
                        Button {
                            guestInvite = .init(session: room, participant: mine, creator: social.profile(for: room.creatorID))
                        } label: {
                            Label("Åpne klar-lobby", systemImage: "person.3").frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.borderedProminent)
                    }
                }
            }.padding(16)
        }
        .navigationTitle("Fellesøkt")
        .sheet(item: $guestInvite) { WorkoutInviteLaunchSheet(invite: $0) }
        .refreshable { await refresh() }
        .task(id: scenePhase == .active ? roomID : nil) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await refresh()
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
            }
        }
    }
    @MainActor private func respondToGroupInvite(room: SocialWorkoutSessionRecord,
                                                 participant: SocialWorkoutParticipantRecord, accept: Bool) async {
        guard !working, participant.userID == session.profile.userID,
              participant.state == .invited, room.id == roomID else { return }
        working = true
        defer { working = false }
        error = nil
        let invite = SocialWorkoutInviteDisplay(session: room, participant: participant,
                                                creator: social.profile(for: room.creatorID))
        let success: Bool
        if accept { success = await social.acceptWorkoutInvite(invite) }
        else { success = await social.declineWorkoutInvite(invite) }
        if success { await refresh() }
        else { error = social.errorMessage ?? ATHLTHLocalization.choose(english: "Couldn't respond to the invitation.", norwegian: "Kunne ikke svare på invitasjonen.") }
    }

    private func refresh() async {
        do {
            try await social.refreshWorkoutLobby(sessionID: roomID, promoteToActive: false)
            error = nil
            loaded = true
        } catch { if !Task.isCancelled { self.error = error.localizedDescription; loaded = true } }
    }
}
