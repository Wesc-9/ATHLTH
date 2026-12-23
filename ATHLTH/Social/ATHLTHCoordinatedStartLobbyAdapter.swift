import SwiftUI

struct TrainTogetherCreatorLobbyView: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var appSession: AppSessionStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @StateObject private var companion = SocialWorkoutCompanionStore()
    @StateObject private var sharedDraft = TrainTogetherLiveDraftStore()

    let sessionID: UUID
    @State private var isStarting = false
    @State private var isMarkingReady = false
    @State private var selectedCaptureDevice: WorkoutCaptureDevice = .iPhone
    @State private var didLoadCaptureDevice = false
    @State private var startError: String?
    @State private var isChangingArrival = false
    @StateObject private var arrivalLocator = ATHLTHMeetingLocationRequest()
    @State private var confirmingIndependentStart = false
    @State private var confirmingCancellation = false
    @State private var reminderInFlight: Set<UUID> = []
    @State private var roomDestination: ATHLTHReadyRoomDestination?
    @State private var readyTab: ReadyTab = .overview
    @State private var lobbyWidth: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase
    @State private var lobbyOffline = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var showsLobbyRail: Bool {
        ATHLTHDeviceRole.isIPad && ATHLTHStudioWorkspaceLayout.usesDetailRail(width: lobbyWidth, accessibility: dynamicTypeSize.isAccessibilitySize)
    }

    private enum ReadyTab: String, CaseIterable {
        case overview, exercises, participants, ready
        var title: String {
            switch self {
            case .overview: ATHLTHLocalization.choose(english: "Overview", norwegian: "Oversikt")
            case .exercises: ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser")
            case .participants: ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere")
            case .ready: ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar")
            }
        }
    }

    private var canPrepare: Bool {
        session?.resolvedWorkoutPhase == .planned && !hasStarted && session?.coordinatedStartAt == nil
    }

    private var hasStarted: Bool {
        participants.contains { $0.workoutStartedAt != nil }
    }

    private var session: SocialWorkoutSessionRecord? {
        social.workoutSessions.first {
            $0.id == sessionID
        } ?? (
            social.activeWorkoutSession?.id == sessionID
                ? social.activeWorkoutSession
                : nil
        )
    }

    private var participants:
        [SocialWorkoutParticipantRecord] {
        let active = social.activeWorkoutParticipants.filter {
            $0.sessionID == sessionID
        }
        if !active.isEmpty {
            return active
        }

        return social.workoutParticipants.filter {
            $0.sessionID == sessionID
        }
    }

    private var creatorParticipant: SocialWorkoutParticipantRecord? {
        participants.first { $0.userID == social.currentUserID }
    }

    private var creatorReady: Bool {
        creatorParticipant?.isReady == true
    }

    private var invitedGuests: [SocialWorkoutParticipantRecord] {
        participants.filter {
            $0.userID != social.currentUserID &&
            $0.state != .declined
        }
    }

    private var everyoneReady: Bool {
        creatorReady &&
        !invitedGuests.isEmpty &&
        invitedGuests.allSatisfy {
            $0.state == .accepted && $0.isReady
        }
    }

    private var watchSelectable: Bool {
        ATHLTHDeviceRole.isIPad || watchConnection.isReady
    }

    @ViewBuilder private var sharedReadinessControls: some View {
        if session?.lobbyClosed == true {
            lobbyStatus
        } else if let startAt = session?.coordinatedStartAt, !hasStarted {
            countdownCard(startAt: startAt)
        } else if canPrepare {
            actionCard
        } else {
            lobbyStatus
        }
    }

    private var sharedParticipantControls: some View {
        ATHLTHLobbyParticipantManagement {
            ForEach(Array(participants.enumerated()), id: \.element.id) { index, person in
                if index > 0 { Divider() }
                participantRow(person)
            }
        }
    }

    var body: some View {
        Group {
            if session?.invitePayload?.workout.plannedGroupLobbyID != nil {
                legacyReadyLobby
            } else if let room = session, let source = room.invitePayload?.workout.id,
               let draft = sharedDraft.draft, draft.sourceWorkoutID == source,
               draft.ownerID == social.currentUserID, draft.cancelledAt == nil,
               !sharedDraft.isWithdrawn(source) {
                NavigationStack {
                    TrainTogetherLiveDraftRoomView(sourceWorkoutID: source, showsClose: true,
                        openedFromReady: true, readinessContent: AnyView(sharedReadinessControls),
                        readinessClose: { social.minimizeCoordinatedLobby() },
                        readinessCloseDisabled: isStarting || isMarkingReady || (room.coordinatedStartAt != nil && !room.lobbyClosed && !hasStarted),
                        readinessParticipantContent: AnyView(sharedParticipantControls))
                    .toolbar {
                        if canPrepare {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avlys"), role: .destructive) {
                                    confirmingCancellation = true
                                }.disabled(isStarting || isMarkingReady)
                            }
                        }
                    }
                    .interactiveDismissDisabled()
                }
            } else if let source = session?.invitePayload?.workout.id,
                      sharedDraft.isWithdrawn(source) || sharedDraft.confirmedMissingSourceID != source {
                ATHLTHReadyRoomLookupView(withdrawn: sharedDraft.isWithdrawn(source),
                    onRetry: { Task { await sharedDraft.refresh(source) } },
                    onClose: { social.minimizeCoordinatedLobby() })
                    .interactiveDismissDisabled()
            } else {
                legacyReadyLobby
            }
        }
        .sheet(item: $roomDestination) { destination in
            ATHLTHReadyRoomPresentation(sessionID: sessionID,
                sourceID: session?.invitePayload?.workout.id, draftStore: sharedDraft, destination: destination)
                .presentationDetents([.large]).presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Start now and keep the invitation open?",
                norwegian: "Starte nå og la invitasjonen være åpen?"
            ),
            isPresented: $confirmingIndependentStart,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Start now", norwegian: "Start nå"
            )) {
                startAloneAfterConfirmation()
            }
            Button(ATHLTHLocalization.choose(
                english: "Keep waiting", norwegian: "Fortsett å vente"
            ), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Other participants keep their invitations and must choose to start their own recording. This is not a synchronized countdown.",
                norwegian: "De andre beholder invitasjonen og må selv velge å starte sitt treningsopptak. Dere får ikke felles nedtelling."
            ))
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Cancel the shared start invitation?",
                norwegian: "Avlyse invitasjonen til fellesstart?"
            ),
            isPresented: $confirmingCancellation,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Cancel invitation", norwegian: "Avlys invitasjonen"
            ), role: .destructive) {
                guard canPrepare, !isStarting, !isMarkingReady else { return }
                Task { await social.cancelActiveWorkout(sessionID: sessionID) }
            }
            Button(ATHLTHLocalization.choose(
                english: "Keep invitation", norwegian: "Behold invitasjonen"
            ), role: .cancel) {}
        }
        .task(id: session?.invitePayload?.workout.id) {
            if session?.invitePayload?.workout.plannedGroupLobbyID == nil,
               let sourceID = session?.invitePayload?.workout.id {
                await sharedDraft.watch(sourceID)
            }
        }
        .safeAreaInset(edge: .top) {
            if lobbyOffline {
                Label(ATHLTHLocalization.choose(english: "Lobby update failed. Retrying…", norwegian: "Kunne ikke oppdatere lobbyen. Prøver igjen …"), systemImage: "wifi.exclamationmark")
                    .font(.caption).padding(8).frame(maxWidth: .infinity).background(.regularMaterial)
            }
        }
        .onChange(of: session?.invitePayload?.groupRecipeRevision, initial: true) { _, _ in
            guard let payload = session?.invitePayload, payload.workout.plannedGroupLobbyID == sessionID,
                  let local = appSession.standalonePlannedSessions.first(where: { $0.id == payload.workout.id }) else { return }
            let updated = payload.mergingGroupRecipe(into: local)
            if updated != local { appSession.updateStandalonePlannedSession(updated) }
        }
        .task(id: "\(sessionID)-\(scenePhase)") {
            guard scenePhase == .active else { return }
            if !didLoadCaptureDevice {
                selectedCaptureDevice = social.proposedCreatorCaptureDevice(
                    for: sessionID
                )
                didLoadCaptureDevice = true
            }
            var cycle = 0
            while !Task.isCancelled,
                  social.coordinatedLobbySessionID == sessionID {
                do {
                    try await social.refreshWorkoutLobby(sessionID: sessionID)
                    try Task.checkCancellation()
                    lobbyOffline = false
                } catch {
                    guard !Task.isCancelled else { return }
                    lobbyOffline = true
                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                    continue
                }
                guard session?.lobbyClosed != true else { return }
                if cycle.isMultiple(of: 5) {
                    await companion.refresh(sessionID: sessionID)
                }
                cycle += 1
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var legacyReadyLobby: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ATHLTHLobbyPage {
                    lobbyStatus
                    if let workout = session?.invitePayload?.workout {
                        ATHLTHLobbyScheduleCard(
                            date: workout.scheduledStart,
                            unscheduledText: ATHLTHLocalization.choose(english: "Not scheduled", norwegian: "Ikke avtalt"),
                            place: workout.meetingPoint?.name ?? ATHLTHLocalization.choose(english: "Train wherever you like", norwegian: "Tren hvor du vil"),
                            placeDetail: workout.meetingPoint?.address,
                            workoutTitle: workout.title,
                            environment: Optional(ATHLTHPlannedWorkoutMetrics.sharedLocationTitle(for: workout.resolvedWorkoutBlocks, defaultIndoor: workout.trainTogetherIndoor))
                        )
                    }
                    ATHLTHLobbyPeopleCard(markers: participants.filter { $0.state != .declined }.map { person in
                        .workout(person: person, profile: social.profile(for: person.userID),
                            state: companion.liveStates.first { $0.sessionID == sessionID && $0.userID == person.userID },
                            targetKilometers: session?.invitePayload?.workout.targetDistanceKilometers)
                    })
                    Group {
                        if showsLobbyRail {
                            Color.clear.frame(height: 1).accessibilityHidden(true)
                        } else {
                            ATHLTHLobbyTabs(tabs: ReadyTab.allCases, selection: $readyTab, title: { $0.title })
                        }
                    }
                    .id("ready-lobby-navigation")
                    if readyTab == .participants {
                        ATHLTHLobbyParticipantManagement {
                            ForEach(Array(participants.enumerated()), id: \.element.id) { index, person in
                                if index > 0 { Divider() }
                                participantRow(person)
                            }
                        }
                    }
                    if readyTab == .exercises, let workout = session?.invitePayload?.workout {
                        ATHLTHLobbyExerciseCard(workout: workout, routes: appSession.savedRoutes) {
                            EmptyView()
                        }
                    }
                    if (readyTab == .overview || readyTab == .exercises),
                       let room = session, room.invitePayload?.workout.plannedGroupLobbyID != nil {
                        ATHLTHPlannedGroupRecipeCard(room: room, participants: participants)
                    }

                    if session?.lobbyClosed == false, !hasStarted, let startAt = session?.coordinatedStartAt {
                        countdownCard(
                            startAt: startAt
                        )
                    } else if readyTab == .ready && canPrepare {
                        actionCard
                    }
                    if (readyTab == .overview || readyTab == .ready), session?.invitePayload?.resolvedParticipationMode == .physical,
                       let meeting = session?.invitePayload?.workout.meetingPoint {
                        if readyTab == .overview {
                            ATHLTHLobbyMeetingMapCard(name: meeting.name, latitude: meeting.latitude, longitude: meeting.longitude)
                        }
                        if let draft = sharedDraft.draft, draft.cancelledAt == nil,
                           draft.isPhysical, draft.workout?.meetingPoint == meeting,
                           let user = social.currentUserID, user == draft.ownerID,
                           canPrepare, ATHLTHMeetingCheckInPolicy.validPoint(meeting) {
                            ATHLTHSharedWorkoutCheckInCard(sourceID: draft.sourceWorkoutID,
                                revision: draft.meetingCheckInRevision, meeting: meeting, userID: user,
                                participants: participants.filter { $0.state != .declined }
                                    .map { ($0.userID, $0.displayNameSnapshot) })
                                .id("\(draft.sourceWorkoutID.uuidString)-\(draft.meetingCheckInRevision)")
                        }
                    }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if canPrepare, (!creatorReady || everyoneReady) {
                    ATHLTHLobbyApprovalAction(
                        title: everyoneReady ? ATHLTHLocalization.choose(english: "Ready to start", norwegian: "Klar til start") :
                            ATHLTHLocalization.choose(english: "Confirm ready", norwegian: "Bekreft at du er klar"),
                        subtitle: ATHLTHLocalization.choose(english: "Recording and start", norwegian: "Opptaksenhet og oppstart")) {
                            readyTab = .ready
                            proxy.scrollTo("ready-lobby-navigation", anchor: .top)
                        }
                }
            }
            .safeAreaInset(edge: .leading, spacing: 0) {
                if showsLobbyRail {
                    ATHLTHLobbyNavigationRail(tabs: ReadyTab.allCases, selection: $readyTab,
                        title: { $0.title }, icon: { tab in
                            switch tab {
                            case .overview: "square.grid.2x2"
                            case .exercises: "list.bullet.rectangle"
                            case .participants: "person.2"
                            case .ready: "checkmark.circle"
                            }
                        }, onNavigate: { proxy.scrollTo("ready-lobby-navigation", anchor: .top) })
                        .frame(width: 190)
                }
            }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
                if ATHLTHDeviceRole.isIPad { lobbyWidth = width }
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Train Together",
                    norwegian: "Tren sammen"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                        social.minimizeCoordinatedLobby()
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Close lobby (keep invitation)", norwegian: "Lukk lobby (behold invitasjonen)"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(ATHLTHReadyRoomDestination.allCases) { destination in
                            Button { roomDestination = destination } label: {
                                Label(destination.title, systemImage: destination.icon)
                            }
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Shared room", norwegian: "Felleslobby"), systemImage: "rectangle.grid.1x2")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Open shared room", norwegian: "Åpne felleslobby"))
                    .disabled(isStarting || session?.invitePayload?.workout.id == nil)
                }
                if canPrepare && session?.creatorID == social.currentUserID {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avlys"), role: .destructive) {
                            confirmingCancellation = true
                        }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.red)
                        .disabled(isStarting)
                    }
                }
            }
            .interactiveDismissDisabled()
        }
    }

    private var lobbyStatus: some View {
        let relevant = participants.filter { $0.state != .declined }
        let accepted = relevant.filter { $0.state == .accepted || $0.state == .creator }.count
        let ready = relevant.filter(\.isReady).count
        let phase = ATHLTHLobbyPhase.resolve(
            total: relevant.count, accepted: accepted, approved: accepted, ready: ready,
            started: session?.coordinatedStartAt != nil || hasStarted,
            training: relevant.contains(where: \.isTraining),
            completed: session?.resolvedWorkoutPhase == .completed ||
                (!relevant.isEmpty && relevant.allSatisfy { $0.workoutFinishedAt != nil }),
            cancelled: session?.resolvedWorkoutPhase == .cancelled
        )
        let target = session?.invitePayload?.workout.targetDistanceKilometers
        let markers = relevant.map { person in
            ATHLTHLobbyTrackMarker.workout(person: person, profile: social.profile(for: person.userID),
                state: companion.liveStates.first { $0.sessionID == sessionID && $0.userID == person.userID },
                targetKilometers: target)
        }
        return ATHLTHLobbyStatusCard(phase: phase, total: relevant.count, accepted: accepted,
                                     approved: accepted, ready: ready, markers: markers,
                                     finishLabel: target.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " km" })
    }

    private func participantRow(
        _ participant:
            SocialWorkoutParticipantRecord
    ) -> some View {
        HStack(spacing: 12) {
            Group {
                if let profile = social.profile(for: participant.userID) {
                    SocialAvatar(profile: profile, size: 44)
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .frame(width: 44, height: 44)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if participant.isReady {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 17, height: 17)
                        .background(ATHLTHTheme.premiumGold, in: Circle())
                        .overlay { Circle().stroke(.white, lineWidth: 2) }
                }
            }

            VStack(
                alignment: .leading,
                spacing: 3
            ) {
                Text(
                    participant
                        .displayNameSnapshot
                )
                .font(
                    .subheadline
                        .weight(.semibold)
                )

                HStack(spacing: 5) {
                    Text(
                        statusText(
                            participant
                        )
                    )

                    if let icon =
                            deviceIcon(
                                participant
                            ) {
                        Image(
                            systemName: icon
                        )
                    }
                }
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)

                if let arrival = participant.arrivalStatus, sharedDraft.draft == nil,
                   participant.workoutFinishedAt == nil {
                    Label(arrival.label, systemImage: arrival.symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                }
            }

            Spacer()

            Text(participantHeadline(participant))
            .font(
                .caption2.weight(.bold)
            )
            .foregroundStyle(
                participant.isReady || participant.isTraining
                    ? ATHLTHTrainTogetherDesign.accent
                    : ATHLTHTheme.mutedText
            )

            if participant.userID !=
                    social.currentUserID,
               participant.workoutStartedAt == nil,
               participant.state == .invited ||
                    participant.state == .accepted {
                Menu {
                    if let profile = social.profile(for: participant.userID) {
                        Button {
                            roomDestination = .chat
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Workout chat", norwegian: "Øktchat"
                                ),
                                systemImage: "bubble.left"
                            )
                        }
                    }
                    if !participant.isReady {
                        Button {
                            Task { await sendReminder(to: participant) }
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Send reminder", norwegian: "Send påminnelse"
                                ),
                                systemImage: "bell"
                            )
                        }
                        .disabled(!canRemind(participant))
                    }
                    Divider()
                    Button(
                        role: .destructive
                    ) {
                        Task {
                            await social
                                .withdrawWorkoutParticipant(
                                    participant
                                )
                        }
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english:
                                    "Remove from workout",
                                norwegian:
                                    "Fjern fra økten"
                            ),
                            systemImage:
                                "person.badge.minus"
                        )
                    }
                } label: {
                    Image(
                        systemName:
                            "ellipsis"
                    )
                    .font(
                        .system(
                            size: 15,
                            weight:
                                .semibold
                        )
                    )
                    .frame(
                        width: 28,
                        height: 28
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var actionCard: some View {
        ATHLTHTrainTogetherSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: everyoneReady
                          ? "checkmark.circle.fill" : "clock")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(everyoneReady
                            ? ATHLTHTheme.premiumGold
                            : ATHLTHTheme.premiumGold)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: everyoneReady
                                ? "Everyone ready · host can start"
                                : "Waiting for everyone to be ready",
                            norwegian: everyoneReady
                                ? "Alle klare · eier kan starte"
                                : "Venter på at alle skal bli klare"
                        ))
                        .font(.subheadline.weight(.semibold))

                        Text(ATHLTHLocalization.choose(
                            english: "Planned · not started",
                            norwegian: "Planlagt · ikke startet"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    Spacer(minLength: 0)
                }

                if session?.invitePayload?.resolvedParticipationMode == .physical,
                   sharedDraft.draft == nil {
                    arrivalControls
                }

                if !creatorReady {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(ATHLTHLocalization.choose(
                            english: "Your recording device",
                            norwegian: "Din opptaksenhet"
                        ))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        Picker(
                            ATHLTHLocalization.choose(
                                english: "Recording device",
                                norwegian: "Opptaksenhet"
                            ),
                            selection: $selectedCaptureDevice
                        ) {
                            Text("iPhone").tag(WorkoutCaptureDevice.iPhone)
                            if watchSelectable {
                                Text("Apple Watch").tag(WorkoutCaptureDevice.appleWatch)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    Button {
                        guard !isMarkingReady else { return }
                        isMarkingReady = true
                        startError = nil
                        Task {
                            let ready = await social.markCurrentUserReady(
                                sessionID: sessionID,
                                captureDevice: selectedCaptureDevice,
                                groupRecipeRevision: session?.invitePayload?.resolvedGroupRecipeRevision
                            )
                            if !ready {
                                startError = social.errorMessage ??
                                    ATHLTHLocalization.choose(
                                        english: "Could not mark you ready.",
                                        norwegian: "Kunne ikke markere deg som klar."
                                    )
                            }
                            isMarkingReady = false
                        }
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "I'm ready",
                                norwegian: "Klar"
                            ),
                            systemImage: "checkmark.circle"
                        )
                        .font(.headline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTrainTogetherDesign.accent)
                    .disabled(isMarkingReady || isStarting)
                } else {
                    HStack(spacing: 12) {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "You are ready",
                                norwegian: "Du er klar"
                            ),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)

                        Spacer(minLength: 0)

                        Button {
                            guard !isMarkingReady else { return }
                            isMarkingReady = true
                            startError = nil
                            Task {
                                let undone = await social.unmarkCurrentUserReady(
                                    sessionID: sessionID
                                )
                                if !undone {
                                    startError = social.errorMessage ??
                                        ATHLTHLocalization.choose(
                                            english: "Could not undo Ready.",
                                            norwegian: "Kunne ikke angre Klar."
                                        )
                                }
                                isMarkingReady = false
                            }
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Undo Ready",
                                    norwegian: "Angre klar"
                                ),
                                systemImage: "arrow.uturn.backward"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 37)
                            .background(
                                ATHLTHTrainTogetherDesign.accentSoft,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(
                            isMarkingReady || isStarting ||
                            session?.coordinatedStartAt != nil
                        )
                    }
                    .accessibilityElement(children: .contain)
                }

                Button {
                    guard canPrepare, everyoneReady, !isStarting, !isMarkingReady else { return }
                    isStarting = true
                    startError = nil
                    Task {
                        let started = await social.scheduleCoordinatedWorkoutStart(
                            sessionID: sessionID,
                            countdownSeconds: 3
                        )
                        if !started {
                            startError = social.errorMessage ??
                                ATHLTHLocalization.choose(
                                    english: "Could not start the group workout.",
                                    norwegian: "Kunne ikke starte fellesøkten."
                                )
                        }
                        isStarting = false
                    }
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Start together",
                            norwegian: "Start sammen"
                        ),
                        systemImage: "person.3.sequence.fill"
                    )
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTrainTogetherDesign.accent)
                .disabled(
                    isStarting || isMarkingReady ||
                    !everyoneReady || session?.acceptsGroupStart != true ||
                    session?.invitePayload?.startIndependently == true
                )

                if session?.invitePayload?.startIndependently == true {
                    Button {
                        guard creatorReady, !isStarting else { return }
                        startAloneAfterConfirmation()
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Start my workout",
                                norwegian: "Start min økt"
                            ),
                            systemImage: "figure.run"
                        )
                        .font(.headline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTrainTogetherDesign.accent)
                    .disabled(!creatorReady || isStarting || isMarkingReady)
                } else {
                    Button {
                        confirmingIndependentStart = true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Start now · keep invitation",
                                norwegian: "Start nå · behold invitasjon"
                            ),
                            systemImage: "figure.run"
                        )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.plain)
                    .disabled(isStarting || isMarkingReady || session?.invitePayload == nil)
                }

                if let startError {
                    Text(startError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Label(ATHLTHLocalization.choose(
                    english: "Completed duration, distance and exercise count are visible only to accepted participants.",
                    norwegian: "Registrert tid, distanse og antall øvelser er bare synlig for godkjente deltakere."),
                    systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)

                Text(ATHLTHLocalization.choose(
                    english: "Nothing starts while you wait. Close the lobby whenever you want and train something else normally. This invitation stays planned.",
                    norwegian: "Ingenting starter mens du venter. Du kan lukke lobbyen og trene noe annet som vanlig. Invitasjonen forblir planlagt."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)


            }
        }
    }

    private func participantHeadline(_ person: SocialWorkoutParticipantRecord) -> String {
        if person.launchFailedAt != nil {
            return ATHLTHLocalization.choose(english: "FAILED", norwegian: "FEIL")
        }
        if person.workoutFinishedAt != nil {
            return ATHLTHLocalization.choose(english: "DONE", norwegian: "FERDIG")
        }
        if person.workoutStartedAt != nil {
            return ATHLTHLocalization.choose(english: "TRAINING", norwegian: "TRENER")
        }
        if person.isReady {
            return ATHLTHLocalization.choose(english: "READY", norwegian: "KLAR")
        }
        switch person.state {
        case .creator:
            return ATHLTHLocalization.choose(english: "PREPARING", norwegian: "GJØR SEG KLAR")
        case .accepted:
            return ATHLTHLocalization.choose(english: "ACCEPTED", norwegian: "GODTATT")
        case .invited:
            return ATHLTHLocalization.choose(english: "INVITED", norwegian: "INVITERT")
        case .declined:
            return ATHLTHLocalization.choose(english: "DECLINED", norwegian: "AVSLÅTT")
        }
    }

    private var ownArrival: SocialWorkoutArrivalStatus? {
        participants.first { $0.userID == social.currentUserID }?.arrivalStatus
    }

    private var arrivalControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ATHLTHLocalization.choose(
                english: "Before meeting up", norwegian: "Før dere møtes"
            ))
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)

            HStack(spacing: 8) {
                ForEach(SocialWorkoutArrivalStatus.allCases, id: \.self) { status in
                    let selected = ownArrival == status
                    Button {
                        guard !isChangingArrival else { return }
                        isChangingArrival = true
                        Task {
                            let newStatus: SocialWorkoutArrivalStatus? =
                                selected ? nil : status
                            if newStatus == .here,
                               let meeting = session?.invitePayload?.workout.meetingPoint {
                                do {
                                    let position = try await arrivalLocator.locate()
                                    let outcome = ATHLTHMeetingCheckInPolicy.evaluate(position, meeting: meeting)
                                    guard outcome == .confirmed else {
                                        startError = ATHLTHMeetingCheckInPolicy.message(outcome)
                                        isChangingArrival = false
                                        return
                                    }
                                } catch {
                                    startError = error.localizedDescription
                                    isChangingArrival = false
                                    return
                                }
                            }
                            let didUpdate = await social.setCurrentWorkoutArrival(
                                sessionID: sessionID, status: newStatus
                            )
                            if !didUpdate {
                                startError = social.errorMessage ??
                                    ATHLTHLocalization.choose(
                                        english: "Could not update arrival status.",
                                        norwegian: "Kunne ikke oppdatere ankomststatus."
                                    )
                            }
                            isChangingArrival = false
                        }
                    } label: {
                        Label(status == .here && session?.invitePayload?.workout.meetingPoint != nil
                              ? ATHLTHLocalization.choose(english: "Check in", norwegian: "Sjekk inn")
                              : status.label, systemImage: status.symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(
                                selected
                                    ? ATHLTHTrainTogetherDesign.accent
                                    : ATHLTHTrainTogetherDesign.secondary
                            )
                            .frame(maxWidth: .infinity, minHeight: 37)
                            .background(
                                selected
                                    ? ATHLTHTrainTogetherDesign.accentSoft
                                    : ATHLTHTrainTogetherDesign.surface,
                                in: Capsule()
                            )
                            .overlay {
                                Capsule().stroke(
                                    ATHLTHTrainTogetherDesign.outline, lineWidth: 0.8
                                )
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(isChangingArrival || isStarting)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }

            Text(ATHLTHLocalization.choose(
                english: "Only a status label is shared; never your location.",
                norwegian: "Kun statusen deles – aldri posisjonen din."
            ))
            .font(.caption2)
            .foregroundStyle(ATHLTHTheme.mutedText)
        }
    }

    private func canRemind(_ person: SocialWorkoutParticipantRecord) -> Bool {
        guard canPrepare, person.state != .declined, !reminderInFlight.contains(person.id),
              person.userID != social.currentUserID,
              person.workoutStartedAt == nil, !person.isReady
        else { return false }
        let key = "athlth.trainTogether.reminder.\(sessionID).\(person.userID)"
        guard let last = UserDefaults.standard.object(forKey: key) as? Date else {
            return true
        }
        return Date().timeIntervalSince(last) >= 900
    }

    @MainActor
    private func sendReminder(to person: SocialWorkoutParticipantRecord) async {
        guard canRemind(person) else { return }
        reminderInFlight.insert(person.id)
        defer { reminderInFlight.remove(person.id) }
        do {
            let chat = try await messaging.openConversation(with: person.userID)
            let workoutTitle = session?.title ?? "ATHLTH"
            let note = ATHLTHLocalization.choose(
                english: "Reminder: \(workoutTitle) is waiting for your response or ready status in ATHLTH.",
                norwegian: "Påminnelse: \(workoutTitle) venter på svar eller klarmelding i ATHLTH."
            )
            if await messaging.send(
                to: person.userID,
                conversationID: chat,
                body: note
            ) {
                let key = "athlth.trainTogether.reminder.\(sessionID).\(person.userID)"
                UserDefaults.standard.set(Date(), forKey: key)
            } else {
                startError = messaging.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Could not send reminder.",
                        norwegian: "Kunne ikke sende påminnelse."
                    )
            }
        } catch {
            startError = error.localizedDescription
        }
    }

    private func startAloneAfterConfirmation() {
        guard canPrepare, !isMarkingReady, !isStarting, session?.invitePayload != nil else { return }
        isStarting = true
        startError = nil
        Task {
            var isReady = creatorReady
            if !isReady {
                isReady = await social.markCurrentUserReady(
                    sessionID: sessionID, captureDevice: selectedCaptureDevice,
                    groupRecipeRevision: session?.invitePayload?.resolvedGroupRecipeRevision
                )
            }
            guard isReady else {
                startError = social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Could not mark you ready.",
                        norwegian: "Kunne ikke markere deg som klar."
                    )
                isStarting = false
                return
            }
            let started = await social.enableIndependentWorkoutStart(sessionID: sessionID)
            if !started {
                startError = social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Could not start the workout.",
                        norwegian: "Kunne ikke starte økten."
                    )
            }
            isStarting = false
        }
    }

    private func countdownCard(
        startAt: Date
    ) -> some View {
        ATHLTHTrainTogetherSurface {
            TimelineView(
                .periodic(
                    from: .now,
                    by: 0.2
                )
            ) { context in
                let remaining =
                    max(
                        startAt
                            .timeIntervalSince(
                                context.date
                            ),
                        0
                    )
                let count =
                    max(
                        Int(
                            ceil(remaining)
                        ),
                        0
                    )

                VStack(spacing: 8) {
                    Text(
                        count > 0
                            ? "\(count)"
                            : ATHLTHLocalization.choose(
                                english: "GO",
                                norwegian: "KJØR"
                            )
                    )
                    .font(
                        .system(
                            size: 58,
                            weight: .black,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme.premiumGold
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Starting together",
                            norwegian:
                                "Starter sammen"
                        )
                    )
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )
                }
                .frame(
                    maxWidth: .infinity
                )
                .padding(
                    .vertical,
                    10
                )
            }
        }
    }

    private func statusText(
        _ participant:
            SocialWorkoutParticipantRecord
    ) -> String {
        if participant.launchFailedAt != nil {
            return ATHLTHLocalization.choose(
                english: "Couldn’t start",
                norwegian: "Kunne ikke starte"
            )
        }

        if participant.workoutFinishedAt != nil {
            return ATHLTHLocalization.choose(
                english: "Finished",
                norwegian: "Ferdig"
            )
        }

        if participant.workoutStartedAt != nil {
            return ATHLTHLocalization.choose(
                english: "Training",
                norwegian: "Trener"
            )
        }

        if participant.readyAt != nil {
            let device =
                participant.captureDevice ==
                    "apple_watch"
                    ? "Apple Watch"
                    : "iPhone"
            return ATHLTHLocalization.choose(
                english: "Ready · \(device)",
                norwegian: "Klar · \(device)"
            )
        }

        switch participant.state {
        case .creator:
            return ATHLTHLocalization.choose(
                english: "Preparing",
                norwegian: "Gjør seg klar"
            )
        case .invited:
            return ATHLTHLocalization.choose(
                english: "Invited",
                norwegian: "Invitert"
            )
        case .accepted:
            return ATHLTHLocalization.choose(
                english: "Accepted",
                norwegian: "Godtatt"
            )
        case .declined:
            return ATHLTHLocalization.choose(
                english: "Declined",
                norwegian: "Avslått"
            )
        }
    }

    private func statusColor(
        _ participant:
            SocialWorkoutParticipantRecord
    ) -> Color {
        if participant.launchFailedAt != nil {
            return .red
        }
        if participant.workoutStartedAt != nil {
            return ATHLTHTrainTogetherDesign.accent
        }
        if participant.readyAt != nil {
            return ATHLTHTheme.premiumGold
        }
        if participant.state == .declined {
            return .secondary
        }
        return ATHLTHTheme.premiumGold.opacity(0.68)
    }

    private func deviceIcon(
        _ participant:
            SocialWorkoutParticipantRecord
    ) -> String? {
        switch participant.captureDevice {
        case "apple_watch":
            return "applewatch"
        case "iphone":
            return "iphone"
        default:
            return nil
        }
    }
}


/// Shared by the organizer and accepted group members. The editor captures
/// the displayed revision; a stale save is rejected by the server.
struct ATHLTHPlannedGroupRecipeCard: View {
    @EnvironmentObject private var social: SocialStore
    let room: SocialWorkoutSessionRecord
    let participants: [SocialWorkoutParticipantRecord]
    @State private var editing: Selection?
    private struct Selection: Identifiable {
        let workout: PlannedSession
        let revision: Int
        var id: String { "\(workout.id)-\(revision)" }
    }
    private var everyoneUnready: Bool {
        !participants.isEmpty && !participants.contains { $0.state != .declined && ($0.isReady || $0.workoutStartedAt != nil) }
    }
    private var mayEdit: Bool {
        room.invitePayload?.workout.allowInviteeExercises == true &&
        room.acceptsGroupStart && everyoneUnready &&
        participants.contains { $0.userID == social.currentUserID && ($0.state == .creator || $0.state == .accepted) }
    }
    var body: some View {
        if let payload = room.invitePayload {
            VStack(alignment: .leading, spacing: 10) {
                Label(payload.workout.allowInviteeExercises == true ? ATHLTHLocalization.choose(english: "Build the workout together", norwegian: "Bygg økten sammen") : ATHLTHLocalization.choose(english: "Locked workout", norwegian: "Låst treningsøkt"),
                      systemImage: payload.workout.allowInviteeExercises == true ? "person.3" : "lock")
                    .font(.headline)
                Text(ATHLTHLocalization.choose(english: "Version \(payload.resolvedGroupRecipeRevision + 1)", norwegian: "Versjon \(payload.resolvedGroupRecipeRevision + 1)"))
                    .font(.caption).foregroundStyle(.secondary)
                if payload.workout.allowInviteeExercises == true {
                    Text(everyoneUnready
                        ? ATHLTHLocalization.choose(english: "Approved participants can change exercises, format and workout content. Time, place and route are fixed.", norwegian: "Godkjente deltakere kan endre øvelser, format og treningsinnhold. Tid, sted og rute er faste.")
                        : ATHLTHLocalization.choose(english: "Everyone must undo Ready before the workout can be changed.", norwegian: "Alle må angre Klar før økten kan endres."))
                        .font(.caption).foregroundStyle(.secondary)
                    Button {
                        editing = Selection(workout: payload.workout, revision: payload.resolvedGroupRecipeRevision)
                    } label: {
                        Label("Rediger fellesøkt", systemImage: "slider.horizontal.3")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent)
                     .tint(ATHLTHTrainTogetherDesign.accent).disabled(!mayEdit)
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
             .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
             .sheet(item: $editing) { selection in
                 editor(selection)
             }
        }
    }
    private func editor(_ selection: Selection) -> some View {
        let source = selection.workout
        return WorkoutTemplateBuilderView(
            initialTitle: source.title,
            initialBlocks: ATHLTHUnifiedWorkout.editorBlocks(from: source),
            initialRouteID: source.routeID,
            initialDurationOverrideMinutes: source.durationMinutes,
            initialExtras: ATHLTHWorkoutPlannerExtras(
                audioCoachConfiguration: source.audioCoachConfiguration,
                routeAlertConfiguration: source.routeAlertConfiguration),
            draftContext: "planned-group-\(source.id)-revision-\(selection.revision)",
            plannedDate: source.scheduledStart,
            initialActivity: nil,
            collaborationWorkoutID: source.id,
            collaborationInviteSent: true,
            saveButtonTitle: ATHLTHLocalization.choose(english: "Save shared workout", norwegian: "Lagre fellesøkt"),
            usesDirectTrainTogetherSetup: source.trainTogetherIndoor != nil,
            onSaveSharedRevision: { edited in
                guard edited.routeID == source.routeID else { return ATHLTHLocalization.choose(english: "The route is locked in this group workout.", norwegian: "Ruten er låst i denne gruppeøkten.") }
                let recipe = TrainTogetherLiveDraftStore.mergingEditorRecipe(edited, into: source)
                return await social.savePlannedGroupRecipe(sessionID: source.id, revision: selection.revision, workout: recipe)
            },
            initialRunEnvironment: source.trainTogetherIndoor.map { $0 ? .indoor : .outdoor }
        )
    }
}
