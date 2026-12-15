import CoreLocation
import SwiftUI
import UIKit
import Observation

struct DirectMessageThreadView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var challengeStore: ChallengeStore
    @EnvironmentObject private var notifications: ATHLTHNotificationStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var realtimeSocial: ATHLTHRealtimeSocialStore

    let friend: SocialProfileCard

    @State private var conversationID: UUID?
    @State private var openAttempt = UUID()
    @State private var openingSlow = false
    @State private var draftOwner: UUID?
    @State private var foregroundRefreshRequest: UUID?
    @State private var realtimeGeneration = UUID()
    @State private var realtimeConnected = false
    @State private var loadingOlderMessages = false
    @State private var visibleMessageCount = ATHLTHDirectMessageDisplayPolicy.pageSize
    @State private var threadScroll = ThreadScrollContext()
    @State private var renderMemo = ThreadRenderMemo()
    @State private var nearThreadBottom = true
    @State private var hasNewMessagesBelow = false
    @State private var pendingOwnSendScroll = false
    @State private var restoredReadingPosition = false
    @FocusState private var composerFocused: Bool
    @State private var composerDraft = ThreadComposerDraft()
    @State private var selectedShare: MessageShareDraft?
    @State private var replyTarget: DirectMessageRecord?
    @State private var showingSharePicker = false
    @State private var selectedPreviewAttachment: DirectMessageRecord?
    @State private var isSending = false
    @State private var loadError: String?
    @State private var savedFeedback: String?
    @State private var requestResponseInFlight = false
    @State private var requestResponseAccepting: Bool?
    @State private var requestResponseError: String?
    @State private var respondingToPlannedInviteID: UUID?
    @State private var respondingToWorkoutProposalID: UUID?
    @State private var workoutInvitationForProposal: DirectMessageRecord?
    @State private var plannedInviteError: String?
    @State private var respondingToChallengeID: UUID?
    @State private var respondingToProposalID: UUID?
    @State private var challengeDetailsDestination: ThreadChallengeDetailsDestination?
    @State private var showingFriendProfile = false
    @State private var pinnedWorkout: ThreadPinnedWorkout?
    @State private var cancellingChallengeID: UUID?
    @State private var cancellationError: String?
    @State private var undoSendError: String?
    @State private var sendError: String?
    @State private var reactionError: String?

    var body: some View {
        ZStack {
            ATHLTHPremiumCanvas(
                accent:
                    ATHLTHTheme
                        .premiumGold
                        .opacity(0.12)
            )

            VStack(spacing: 0) {
                threadHero
                    .frame(
                        maxWidth: .infinity
                    )
                    .zIndex(0)

                if let next = nextSharedWorkout {
                    if let competition = nextSharedCompetition,
                       competition.rules.startsAt < (next.workout.scheduledStart ?? .distantFuture) {
                        nextCompetitionBar(competition)
                    } else {
                        nextWorkoutBar(next)
                    }
                } else if let competition = nextSharedCompetition {
                    nextCompetitionBar(competition)
                }

                Group {
                    if let conversationID {
                        messagesView(
                            conversationID
                        )
                    } else if let loadError {
                        VStack(spacing: 12) {
                        ContentUnavailableView(
                            ATHLTHLocalization.choose(
                                english:
                                    "Messages unavailable",
                                norwegian:
                                    "Meldinger utilgjengelig"
                            ),
                            systemImage:
                                "exclamationmark.bubble",
                            description:
                                Text(loadError)
                        )
                        Button(ATHLTHLocalization.choose(english: "Try again", norwegian: "Prøv igjen")) { retryOpening() }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity
                        )
                    } else {
                        VStack(spacing: 12) {
                        ProgressView(
                            ATHLTHLocalization.choose(
                                english: "Opening conversation…",
                                norwegian: "Åpner samtalen…"
                            )
                        )
                        if openingSlow {
                            Text("Dette tar lengre tid enn vanlig. Sjekk nettforbindelsen eller prøv igjen.")
                                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button("Prøv igjen") { retryOpening() }.buttonStyle(.bordered)
                        }
                        }
                        .padding(.horizontal, 20)
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity
                        )
                    }
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
                .background(ATHLTHPlanDesign.canvas)
                .padding(.top, 0)
                .zIndex(2)
            }
        }
        .ignoresSafeArea(
            .container,
            edges: .top
        )
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(
            .hidden,
            for: .navigationBar
        )
        .toolbar(
            .hidden,
            for: .tabBar
        )
        .athlthHideCoachDock()
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
        .sheet(isPresented: $showingSharePicker) {
            MessageSharePicker { draft in
                selectedShare = draft
                replyTarget = nil
                showingSharePicker = false
            }
        }
        .sheet(item: $selectedPreviewAttachment) { message in
            ATHLTHReceivedTrainingPreview(
                message: message,
                sharedByUsername: message.senderID == friend.userID
                    ? friend.username : nil
            ) {
                saveAttachment(message)
            }
        }
        .sheet(item: $workoutInvitationForProposal) { invitation in
            if let original = invitation.decodeSnapshot(PlannedSession.self) {
                let revision = latestSharedWorkout(
                    for: invitation,
                    in: conversationID.map {
                        messaging.messages(in: $0)
                    } ?? []
                ) ?? original

                // Guest uses the exact same premium timeline editor as the
                // organizer. Saving sends a PROPOSAL only; it cannot silently
                // overwrite the owner's or guest's recorded workout.
                WorkoutTemplateBuilderView(
                    initialTitle: revision.title,
                    initialBlocks: revision.resolvedWorkoutBlocks,
                    initialRouteID: revision.routeID,
                    initialDurationOverrideMinutes: revision.durationMinutes,
                    draftContext: "workout-proposal-\(invitation.id.uuidString)",
                    plannedDate: revision.scheduledStart,
                    initialActivity: ATHLTHPlannedWorkoutType.from(revision),
                    initialStudioAdvanced: true,
                    collaborationWorkoutID: revision.id,
                    onAddStandalone: { changed in
                        var proposed = revision
                        proposed.title = changed.title
                        proposed.kind = changed.kind
                        proposed.durationMinutes = changed.durationMinutes
                        proposed.routeID = changed.routeID
                        proposed.workoutBlocks = changed.workoutBlocks
                        sendWorkoutChangeProposal(
                            invitation: invitation, proposed: proposed,
                            basedOn: revision
                        )
                        return true
                    },
                    saveButtonTitle: ATHLTHLocalization.choose(
                        english: "Send workout suggestion",
                        norwegian: "Send forslag til fellesøkten"
                    )
                )
            }
        }
        .alert(ATHLTHLocalization.choose(english: "Reaction", norwegian: "Reaksjon"),
               isPresented: Binding(get: { reactionError != nil }, set: { if !$0 { reactionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(reactionError ?? "") }
        .alert(
            ATHLTHLocalization.choose(english: "Undo send", norwegian: "Angre sending"),
            isPresented: Binding(get: { undoSendError != nil }, set: { if !$0 { undoSendError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(undoSendError ?? "")
        }
        .alert(
            "Saved to ATHLTH",
            isPresented: Binding(
                get: {
                    savedFeedback != nil
                },
                set: {
                    if !$0 {
                        savedFeedback = nil
                    }
                }
            )
        ) {
            Button(
                "OK",
                role: .cancel
            ) {}
        } message: {
            Text(
                savedFeedback ?? ""
            )
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Could not cancel challenge", norwegian: "Kunne ikke avlyse"
            ),
            isPresented: Binding(
                get: { cancellationError != nil },
                set: { if !$0 { cancellationError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(cancellationError ?? "")
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Could not respond to invitation",
                norwegian: "Kunne ikke svare på invitasjonen"
            ),
            isPresented: Binding(
                get: { plannedInviteError != nil },
                set: { if !$0 { plannedInviteError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(plannedInviteError ?? "")
        }
        .sheet(item: $pinnedWorkout) { item in
            NavigationStack {
                TrainTogetherLiveDraftRoomView(sourceWorkoutID: item.id, fallbackWorkout: item.workout,
                    showsClose: true,
                    invitationResponse: item.canRespond ? { respondToPlannedInvite(item.invitation, accept: true) } : nil,
                    invitationDecline: item.canRespond ? { respondToPlannedInvite(item.invitation, accept: false) } : nil)
            }.presentationDetents([.large])
        }
        .sheet(isPresented: $showingFriendProfile) {
            NavigationStack {
                FriendProfileView(userID: friend.userID)
            }
        }
        .sheet(item: $challengeDetailsDestination) { destination in
            NavigationStack {
                ChallengeDetailView(challengeID: destination.id)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(ATHLTHLocalization.choose(
                                english: "Done", norwegian: "Ferdig"
                            )) { challengeDetailsDestination = nil }
                        }
                    }
            }
        }
        .task(id: openAttempt) {
            openingSlow = false
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            guard !Task.isCancelled, conversationID == nil, loadError == nil else { return }
            openingSlow = true
        }
        .task(id: "\(friend.userID)|\(openAttempt)") {
            guard session.signedIn, !session.previewModeEnabled else { return }
            let owner = session.profile.userID
            draftOwner = owner
            composerDraft.text = messaging.textDraft(for: friend.userID, owner: owner)
            await openAndPoll(owner: owner)
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthRemoteNotificationReceived)) { event in
            guard let owner = draftOwner, let conversationID,
                  let payload = event.userInfo,
                  ATHLTHDirectMessageRefreshPolicy.matches(payload, owner: owner, conversation: conversationID) else { return }
            foregroundRefreshRequest = UUID()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, conversationID != nil { foregroundRefreshRequest = UUID() }
        }
        .task(id: "\(conversationID?.uuidString ?? "")|\(session.profile.userID)|\(scenePhase)|\(session.signedIn)") {
            let generation = UUID()
            realtimeGeneration = generation
            realtimeConnected = false
            guard scenePhase == .active, let id = conversationID, let owner = draftOwner,
                  session.signedIn, !session.previewModeEnabled, session.profile.userID == owner else { return }
            await messaging.observeThreadChanges(owner: owner, conversation: id,
                onChange: {
                    guard realtimeGeneration == generation, conversationID == id,
                          draftOwner == owner, session.profile.userID == owner else { return }
                    foregroundRefreshRequest = UUID()
                }, onStatus: { connected in
                    guard realtimeGeneration == generation, conversationID == id,
                          draftOwner == owner, session.profile.userID == owner else { return }
                    realtimeConnected = connected
                })
        }
        .task(id: foregroundRefreshRequest) {
            guard foregroundRefreshRequest != nil else { return }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard let owner = draftOwner, let conversationID, scenePhase == .active,
                  session.signedIn, !session.previewModeEnabled, session.profile.userID == owner else { return }
            await refreshVisibleThread(conversationID, owner: owner)
        }
        .onChange(of: session.profile.userID) { _, _ in
            draftOwner = nil
            composerDraft.text = ""
            selectedShare = nil
            replyTarget = nil
            conversationID = nil
            dismiss()
        }
        .onChange(of: session.signedIn) { _, signedIn in
            if !signedIn {
                draftOwner = nil
                composerDraft.text = ""
                selectedShare = nil
                replyTarget = nil
                conversationID = nil
                dismiss()
            }
        }
    }

    // Reuse server-authorized presence, never infer that an absent status
    // means someone is offline or expose a non-mutual follower's activity.
    private var friendPresence: Color? {
        guard social.followerIDs.contains(friend.userID), social.followingIDs.contains(friend.userID),
              currentConversation?.requestStatus == .accepted,
              ATHLTHNetworkAvailability.permitsNetworkAttempt else { return nil }
        if realtimeSocial.isTrainingNow(friend.userID) { return .orange }
        if realtimeSocial.isOnline(friend.userID) { return .green }
        return nil
    }

    private func sharedRoomPhase(for invitation: DirectMessageRecord) -> SocialWorkoutExecutionPhase? {
        guard invitation.attachmentKind == .workout, invitation.shareVersion == 2,
              let id = invitation.sourceObjectID else { return nil }
        return renderMemo.roomPhase(source: id, creator: invitation.senderID)
    }

    private var nextSharedWorkout: ThreadPinnedWorkout? {
        guard let conversationID, currentConversation?.requestStatus == .accepted,
              session.signedIn, !session.previewModeEnabled else { return nil }
        let messages = messaging.messages(in: conversationID)
        renderMemo.prepareRoomIndex(social.workoutSessions)
        return renderMemo.pinned(messages: messages, rooms: social.workoutSessions, owner: session.profile.userID, friend: friend.userID) {
            let grouped = Dictionary(grouping: messages, by: \.sourceObjectID)
            return messages.compactMap { invitation -> ThreadPinnedWorkout? in
                guard invitation.deletedAt == nil, invitation.attachmentKind == .workout,
                      invitation.shareVersion == 2, let id = invitation.sourceObjectID,
                      let original = invitation.decodeSnapshot(PlannedSession.self),
                      original.trainTogetherMode != nil,
                      Set([invitation.senderID, invitation.recipientID]) == Set([session.profile.userID, friend.userID])
                      else { return nil }
                let related = grouped[id] ?? []
                let response = plannedInviteResponse(for: invitation, in: related)
                let lifecycle = latestWorkoutLifecycle(for: invitation, in: related)
                let phase = sharedRoomPhase(for: invitation)
                guard lifecycle?.kind != .cancelled, response?.decision != .declined,
                      phase != .completed, phase != .cancelled else { return nil }
                let workout = latestSharedWorkout(for: invitation, in: related) ?? original
                guard let date = workout.scheduledStart, date > Date() else { return nil }
                return ThreadPinnedWorkout(id: id, workout: workout, invitation: invitation,
                    canRespond: invitation.senderID == friend.userID && response == nil)
            }.min { ($0.workout.scheduledStart ?? .distantFuture) < ($1.workout.scheduledStart ?? .distantFuture) }
        }
    }

    private var nextSharedCompetition: ATHLTHChallenge? {
        guard conversationID != nil, currentConversation?.requestStatus == .accepted,
              session.signedIn, !session.previewModeEnabled else { return nil }
        return renderMemo.nextCompetition(challenges: challengeStore.visibleChallenges,
            owner: session.profile.userID, friend: friend.userID)
    }

    private func nextCompetitionBar(_ challenge: ATHLTHChallenge) -> some View {
        Button { openChallengeDetails(challenge.id) } label: {
            pinnedActivityLabel(
                icon: "trophy",
                heading: ATHLTHLocalization.choose(english: "Next competition", norwegian: "Neste konkurranse"),
                title: challenge.title + " · " + challenge.rules.startsAt.formatted(date: .abbreviated, time: .shortened)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-thread-next-competition")
    }

    private func pinnedActivityLabel(icon: String, heading: String, title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold)).foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 36, height: 36)
                .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(heading).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(title).font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.primaryText).lineLimit(2)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTheme.mutedText)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface)
    }

    private func nextWorkoutBar(_ item: ThreadPinnedWorkout) -> some View {
        Button { pinnedWorkout = item } label: {
            pinnedActivityLabel(icon: item.workout.kind.systemImage,
                heading: ATHLTHLocalization.choose(english: "Next shared workout", norwegian: "Neste fellesøkt"),
                title: item.workout.title + " · " + (item.workout.scheduledStart?.formatted(date: .abbreviated, time: .shortened) ?? ""))
        }.buttonStyle(.plain)
        .accessibilityIdentifier("athlth-thread-next-workout")
    }

    private var threadHero: some View {
        ATHLTHConversationHero(
            title:
                friend.resolvedName,
            subtitle:
                threadStatusText,
            backgroundAsset: ATHLTHConversationArtwork.directMessageHeader,
            heroHeight: 132,
            onBack: {
                dismiss()
            },
            onProfileTap: {
                showingFriendProfile = true
            }
        ) {
            SocialAvatar(
                profile: friend,
                size: 44
            )
            .overlay {
                Circle().stroke(friendPresence ?? Color.white.opacity(0.86),
                                lineWidth: friendPresence == nil ? 1.4 : 2)
            }
        } trailing: {
            Menu {
                if let conversationID {
                    Button {
                        messaging
                            .togglePinned(
                                conversationID
                            )
                    } label: {
                        Label(
                            messaging
                                .isPinned(
                                    conversationID
                                )
                                ? ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Unpin conversation",
                                        norwegian:
                                            "Løsne samtalen"
                                    )
                                : ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Pin conversation",
                                        norwegian:
                                            "Fest samtalen"
                                    ),
                            systemImage:
                                messaging
                                    .isPinned(
                                        conversationID
                                    )
                                    ? "pin.slash"
                                    : "pin.fill"
                        )
                    }

                    Button {
                        messaging
                            .toggleArchived(
                                conversationID
                            )
                    } label: {
                        Label(
                            messaging
                                .isArchived(
                                    conversationID
                                )
                                ? ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Restore conversation",
                                        norwegian:
                                            "Gjenopprett samtalen"
                                    )
                                : ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Archive conversation",
                                        norwegian:
                                            "Arkiver samtalen"
                                    ),
                            systemImage:
                                messaging
                                    .isArchived(
                                        conversationID
                                    )
                                    ? "tray.and.arrow.up"
                                    : "archivebox"
                        )
                    }
                }

                Divider()

                Button(
                    ATHLTHLocalization.choose(
                        english: "Block",
                        norwegian: "Blokker"
                    ),
                    role: .destructive
                ) {
                    Task {
                        await social.block(
                            friend.userID
                        )
                        dismiss()
                    }
                }
            } label: {
                Image(
                    systemName:
                        "ellipsis"
                )
                .font(
                    .system(
                        size: 17,
                        weight: .bold
                    )
                )
                .foregroundStyle(
                    .white
                )
                .frame(
                    width: 42,
                    height: 42
                )
                .background(
                    .ultraThinMaterial,
                    in: Circle()
                )
                .overlay {
                    Circle()
                        .stroke(
                            Color.white
                                .opacity(0.30),
                            lineWidth: 0.8
                        )
                }
            }
        }
    }

    private var threadStatusText: String {
        if isIncomingRequest {
            return ATHLTHLocalization.choose(
                english:
                    "Message request · needs your reply",
                norwegian:
                    "Meldingsforespørsel · venter på svar"
            )
        }

        if isOutgoingRequest {
            return ATHLTHLocalization.choose(
                english:
                    "Message request sent",
                norwegian:
                    "Meldingsforespørsel sendt"
            )
        }

        if friendPresence != nil {
            return realtimeSocial.isTrainingNow(friend.userID)
                ? ATHLTHLocalization.choose(english: "Training now", norwegian: "Trener nå")
                : ATHLTHLocalization.choose(english: "Online", norwegian: "Pålogget")
        }
        return ATHLTHLocalization.choose(
            english: "ATHLTH conversation",
            norwegian: "ATHLTH-samtale"
        )
    }

    private var threadStatusIcon: String {
        if isIncomingRequest {
            return "envelope.badge.fill"
        }

        if isOutgoingRequest {
            return "paperplane.fill"
        }

        if !pendingChallengesFromFriend.isEmpty ||
            !outgoingChallengesToFriend.isEmpty {
            return "trophy.fill"
        }

        return "message.fill"
    }

    @ViewBuilder
    private func messagesView(_ conversationID: UUID) -> some View {
        let messages = messaging.messages(in: conversationID)
        let ownProfile = currentUserProfileCard
        let _ = renderMemo.prepareRoomIndex(social.workoutSessions)
        // Reuse the timeline and attachment indexes until the underlying
        // message/challenge data changes, not on every scroll or composer update.
        let fullTimeline = renderMemo.timeline(
            conversation: conversationID, owner: session.profile.userID,
            friend: friend.userID, messages: messages,
            challenges: challengeStore.visibleChallenges,
            norwegian: ATHLTHLocalization.isNorwegian
        ) {
            threadTimelineItems(messages: messages,
                lifecycleEvents: challengeLifecycleEventsWithFriend,
                challengeInvitations: challengeInvitationsWithoutMessages(messages))
        }
        let timeline = Array(fullTimeline.suffix(ATHLTHDirectMessageDisplayPolicy.visibleCount(
            requested: visibleMessageCount, available: fullTimeline.count)))
        let canLoadOlder = timeline.count < fullTimeline.count || messaging.canLoadOlderMessages(in: conversationID)

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    if canLoadOlder {
                        Button {
                            loadOlderThreadPage(conversationID, anchor: timeline.first?.id,
                                                available: fullTimeline.count, proxy: proxy)
                        } label: {
                            if loadingOlderMessages {
                                ProgressView()
                            } else {
                                Label(ATHLTHLocalization.choose(english: "Load older messages", norwegian: "Hent eldre meldinger"),
                                      systemImage: "clock.arrow.circlepath")
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                        .frame(minHeight: 44)
                        .disabled(loadingOlderMessages)
                    }
                    if fullTimeline.isEmpty {
                        ContentUnavailableView(
                            ATHLTHLocalization
                                .choose(
                                    english:
                                        "Start the conversation",
                                    norwegian:
                                        "Start samtalen"
                                ),
                            systemImage:
                                "message",
                            description: Text(
                                ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Send a message or share a workout, plan, route or challenge.",
                                        norwegian:
                                            "Send en melding eller del en økt, plan, rute eller utfordring."
                                    )
                            )
                        )
                        .padding(
                            .top,
                            80
                        )
                    }

                    ForEach(Array(timeline.enumerated()), id: \.element.id) { index, item in
                        if index == 0 || !Calendar.current.isDate(timeline[index - 1].createdAt, inSameDayAs: item.createdAt) {
                            HStack(spacing: 10) {
                                Rectangle().fill(ATHLTHTheme.border).frame(height: 1)
                                Text(item.createdAt.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Rectangle().fill(ATHLTHTheme.border).frame(height: 1)
                            }.padding(.vertical, 8)
                        }
                        switch item {
                        case .message(let message):
                            let details = renderMemo.details(for: message) {
                                let workouts = renderMemo.workoutMessages(for: message)
                                return ThreadMessageDetails(
                                    inviteResponse: plannedInviteResponse(for: message, in: workouts),
                                    agreedWorkout: latestSharedWorkout(for: message, in: workouts),
                                    lifecycleUpdate: latestWorkoutLifecycle(for: message, in: workouts),
                                    workoutChangeDecision: workoutChangeDecision(for: message, in: workouts),
                                    challengeChangeResponse: proposalResponse(for: message, in: renderMemo.challengeMessages)
                                )
                            }
                            let challengeID = message.attachmentKind == .challenge
                                ? (message.sourceObjectID ?? renderMemo.snapshot(message, as: ATHLTHChallenge.self)?.id)
                                : nil
                            MessageBubble(
                                message: message,
                                endsMessageGroup: index + 1 == timeline.count || !timeline[index + 1].continuesTextGroup(after: message),
                                roomPhase: sharedRoomPhase(for: message),
                                replyOriginal: renderMemo.original(for: message),
                                onReaction: { reaction in updateReaction(message, reaction: reaction) },
                                onJumpToReply: { id in
                                    let anchor = "message:" + id.uuidString
                                    guard let index = fullTimeline.firstIndex(where: { $0.id == anchor }) else { return }
                                    visibleMessageCount = max(visibleMessageCount, fullTimeline.count - index)
                                    Task { @MainActor in
                                        await Task.yield()
                                        guard self.conversationID == conversationID else { return }
                                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(anchor, anchor: .center) }
                                    }
                                },
                                renderMemo: renderMemo,
                                linkedChallenge: challengeID.flatMap { renderMemo.challenge(id: $0) },
                                friend: friend,
                                currentUserID:
                                    messaging
                                        .currentUserID,
                                currentUserProfile:
                                    ownProfile,
                                onSaveAttachment: {
                                    saveAttachment(message)
                                },
                                onPreviewAttachment: {
                                    selectedPreviewAttachment = message
                                },
                                inviteResponse: details.inviteResponse,
                                respondingToInvite: respondingToPlannedInviteID == message.id,
                                onRespondToInvite: { accept in
                                    respondToPlannedInvite(message, accept: accept)
                                },
                                onWithdrawInvite: { withdrawPlannedInvite(message) },
                                agreedWorkout: details.agreedWorkout,
                                lifecycleUpdate: details.lifecycleUpdate,
                                workoutChangeDecision: details.workoutChangeDecision,
                                reviewingWorkoutChange: respondingToWorkoutProposalID ==
                                    message.id,
                                onProposeWorkoutChange: {
                                    workoutInvitationForProposal = message
                                },
                                onReviewWorkoutChange: { approve in
                                    reviewWorkoutProposal(message, approve: approve)
                                },
                                respondingToChallenge: respondingToChallengeID ==
                                    message.sourceObjectID,
                                onRespondToChallenge: { challenge, accept in
                                    respondToThreadChallenge(challenge, accept: accept)
                                },
                                onOpenChallenge: { id in
                                    openChallengeDetails(id)
                                },
                                cancellingChallenge: cancellingChallengeID ==
                                    message.sourceObjectID,
                                onCancelChallenge: { challenge in
                                    cancelSharedChallenge(challenge)
                                },
                                challengeChangeResponse: details.challengeChangeResponse,
                                respondingToProposal: respondingToProposalID ==
                                    message.id,
                                onReviewProposal: { accept in
                                    reviewChallengeChange(message, accept: accept)
                                }
                            )
                            .modifier(ThreadReplySwipeModifier(
                                enabled: currentConversation?.requestStatus == .accepted &&
                                    message.attachmentKindRaw == nil && message.deletedAt == nil &&
                                    message.body?.isEmpty == false,
                                onReply: { beginReply(to: message) }
                            ))
                            .contextMenu {
                                if currentConversation?.requestStatus == .accepted && message.supportsReactions {
                                    Menu(ATHLTHLocalization.choose(english: "React", norwegian: "Reager"), systemImage: "face.smiling") {
                                        ForEach(DirectMessageReaction.allCases, id: \.self) { reaction in
                                            Button {
                                                updateReaction(message, reaction: reaction)
                                            } label: {
                                                Text(reaction.rawValue + "  " + reaction.accessibilityTitle)
                                            }
                                        }
                                        if message.reaction(for: session.profile.userID) != nil {
                                            Button(role: .destructive) { updateReaction(message, reaction: nil) } label: {
                                                Label(ATHLTHLocalization.choose(english: "Remove reaction", norwegian: "Fjern reaksjon"), systemImage: "xmark.circle")
                                            }
                                        }
                                    }
                                }
                                if message.deletedAt == nil,
                                   let body = message.body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Button {
                                        UIPasteboard.general.string = body
                                    } label: {
                                        Label(ATHLTHLocalization.choose(english: "Copy text", norwegian: "Kopier tekst"), systemImage: "doc.on.doc")
                                    }
                                    if currentConversation?.requestStatus == .accepted {
                                        Button {
                                            beginReply(to: message)
                                        } label: {
                                            Label(ATHLTHLocalization.choose(english: "Reply", norwegian: "Svar"), systemImage: "arrowshape.turn.up.left")
                                        }
                                    }
                                }
                                if message.senderID == messaging.currentUserID,
                                   message.attachmentKindRaw == nil,
                                   message.deletedAt == nil,
                                   message.readAt == nil {
                                    Button(role: .destructive) {
                                        Task {
                                            if !(await messaging.retractTextMessage(message)) {
                                                undoSendError = messaging.errorMessage ?? ATHLTHLocalization.choose(english: "The message can no longer be withdrawn.", norwegian: "Meldingen kan ikke lenger trekkes tilbake.")
                                            }
                                        }
                                    } label: {
                                        Label(ATHLTHLocalization.choose(english: "Undo send", norwegian: "Angre sending"), systemImage: "arrow.uturn.backward")
                                    }
                                }
                            }
                            .id(item.id)

                        case .challengeInvite(let challenge, let invitedAt):
                            ThreadChallengeTimelineRow(
                                challenge: challenge,
                                friend: friend,
                                currentUserID: session.profile.userID,
                                invitedAt: invitedAt,
                                responding: respondingToChallengeID == challenge.id,
                                onAccept: {
                                    respondToThreadChallenge(challenge, accept: true)
                                },
                                onDecline: {
                                    respondToThreadChallenge(challenge, accept: false)
                                },
                                onDetails: {
                                    openChallengeDetails(challenge.id)
                                },
                                cancelling: cancellingChallengeID == challenge.id,
                                onCancel: {
                                    cancelSharedChallenge(challenge)
                                }
                            )
                            .id(item.id)
                        case .challengeEvent(let event):
                            NavigationLink {
                                ChallengeDetailView(
                                    challengeID:
                                        event.challengeID
                                )
                            } label: {
                                ThreadChallengeLifecycleEventRow(
                                    event: event
                                )
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal)
                .padding(.top, 20)
                .padding(.bottom, 8)
                if let preview = messaging.composerPreviews[conversationID],
                   !messages.contains(where: { $0.id == preview.id }) {
                    HStack {
                        Spacer(minLength: 48)
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(preview.text)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 11)
                                .background(ATHLTHPlanDesign.outgoingMessage, in: RoundedRectangle(cornerRadius: 20))
                            HStack(spacing: 5) {
                                ProgressView().controlSize(.mini)
                                Text(ATHLTHLocalization.choose(english: "Sending…", norwegian: "Sender …"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .id(preview.id)
                }
                Color.clear.frame(height: 1).id("thread-bottom")
            }
            .athlthScrollPhaseProbe(.inbox)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY < 80
            } action: { _, isNearBottom in
                nearThreadBottom = isNearBottom
                if isNearBottom { hasNewMessagesBelow = false }
                if isNearBottom, restoredReadingPosition, let owner = draftOwner {
                    messaging.setThreadReadingPosition(nil, count: visibleMessageCount, in: conversationID, owner: owner)
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height > geometry.containerSize.height + 80 &&
                    geometry.visibleRect.minY < 20
            } action: { wasAtTop, isAtTop in
                threadScroll.isAtTop = isAtTop
                if restoredReadingPosition && !wasAtTop && isAtTop && canLoadOlder {
                    if threadScroll.isScrolling {
                        threadScroll.pendingOlderPage = true
                    } else {
                        loadOlderThreadPage(conversationID, anchor: timeline.first?.id,
                                            available: fullTimeline.count, proxy: proxy)
                    }
                }
                if !isAtTop { threadScroll.pendingOlderPage = false }
            }
            .onScrollPhaseChange { _, phase in
                threadScroll.isScrolling = phase != .idle
                if phase == .idle, threadScroll.pendingOlderPage {
                    threadScroll.pendingOlderPage = false
                    if threadScroll.isAtTop && restoredReadingPosition && canLoadOlder {
                        loadOlderThreadPage(conversationID, anchor: timeline.first?.id,
                                            available: fullTimeline.count, proxy: proxy)
                    }
                }
            }
            // The scroll binding is owned by a small modifier; changing the
            // topmost row no longer invalidates the entire conversation view.
            .modifier(ThreadReadingAnchorModifier { anchor in
                threadScroll.anchor = anchor
                guard restoredReadingPosition, let owner = draftOwner else { return }
                messaging.setThreadReadingPosition(nearThreadBottom ? nil : anchor,
                    count: visibleMessageCount, in: conversationID, owner: owner)
            })
            .onChange(of: messaging.composerPreviews[conversationID]?.id) { _, previewID in
                if previewID != nil {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("thread-bottom", anchor: .bottom) }
                }
            }
            .onChange(of: timeline.last?.id) { previousID, latestID in
                guard restoredReadingPosition else { return }
                if ATHLTHDirectMessagePresentationPolicy.shouldFollowDuringUpdate(
                    nearBottom: nearThreadBottom, ownSend: pendingOwnSendScroll, scrolling: threadScroll.isScrolling) {
                    pendingOwnSendScroll = false
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("thread-bottom", anchor: .bottom)
                    }
                } else {
                    if let latestID, let previousID,
                       let priorIndex = fullTimeline.firstIndex(where: { $0.id == previousID }),
                       let newIndex = fullTimeline.firstIndex(where: { $0.id == latestID }), newIndex > priorIndex {
                        hasNewMessagesBelow = fullTimeline[(priorIndex + 1)...newIndex].contains {
                            if case .message(let message) = $0 { return message.senderID != draftOwner }
                            return false
                        } || hasNewMessagesBelow
                    }
                    if let readingAnchor = threadScroll.anchor, let index = fullTimeline.firstIndex(where: { $0.id == readingAnchor }) {
                        visibleMessageCount = max(visibleMessageCount, fullTimeline.count - index)
                    }
                }
            }
            .task(id: conversationID) {
                if let owner = draftOwner,
                   let saved = messaging.threadReadingPosition(in: conversationID, owner: owner),
                   let index = fullTimeline.firstIndex(where: { $0.id == saved.anchor }) {
                    visibleMessageCount = max(saved.count, fullTimeline.count - index)
                    await Task.yield()
                    proxy.scrollTo(saved.anchor, anchor: .top)
                    threadScroll.anchor = saved.anchor
                } else {
                    await Task.yield()
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
                restoredReadingPosition = true
            }
            .overlay(alignment: .bottomTrailing) {
                if !nearThreadBottom {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("thread-bottom", anchor: .bottom)
                        }
                    } label: {
                        HStack(spacing: 7) {
                            if hasNewMessagesBelow {
                                Text(ATHLTHLocalization.choose(english: "New messages", norwegian: "Nye meldinger"))
                                    .font(.caption.weight(.semibold))
                            }
                            Image(systemName: "arrow.down").font(.headline)
                        }
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(ATHLTHPlanDesign.surface, in: Capsule())
                        .overlay { Capsule().strokeBorder(ATHLTHTheme.border, lineWidth: 1) }
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Jump to latest message", norwegian: "Gå til nyeste melding"))
                    .padding(12)
                }
            }
        }
    }

    private func loadOlderThreadPage(_ id: UUID, anchor: String?, available: Int, proxy: ScrollViewProxy) {
        guard !loadingOlderMessages else { return }
        loadingOlderMessages = true
        Task { @MainActor in
            defer { loadingOlderMessages = false }
            if visibleMessageCount >= available {
                await messaging.loadOlderMessages(in: id)
            }
            guard !Task.isCancelled, conversationID == id else { return }
            visibleMessageCount = ATHLTHDirectMessageDisplayPolicy.nextCount(after: visibleMessageCount)
            await Task.yield()
            if let anchor {
                proxy.scrollTo(anchor, anchor: .top)
                threadScroll.anchor = anchor
            }
        }
    }

    private var pendingChallengesFromFriend:
        [ATHLTHChallenge] {
        challengeStore
            .incomingInvitations(
                for:
                    session.profile
                        .userID
            )
            .filter {
                $0.creatorID ==
                    friend.userID
            }
            .sorted {
                $0.createdAt >
                    $1.createdAt
            }
    }

    private var outgoingChallengesToFriend:
        [ATHLTHChallenge] {
        challengeStore.visibleChallenges
            .filter { challenge in
                challenge.creatorID ==
                    session.profile.userID &&
                challenge.status !=
                    .completed &&
                challenge.status !=
                    .cancelled &&
                challenge.participants
                    .contains {
                        $0.userID ==
                            friend.userID &&
                        $0.state ==
                            .invited
                    }
            }
            .sorted {
                $0.createdAt >
                    $1.createdAt
            }
    }

    private var challengeLifecycleEventsWithFriend:
        [ThreadChallengeLifecycleEvent] {
        var events:
            [ThreadChallengeLifecycleEvent] = []
        let now = Date()

        for challenge in
            challengeStore.visibleChallenges {
            let isCreator =
                challenge.creatorID ==
                    session.profile.userID
            let isFriendCreator =
                challenge.creatorID ==
                    friend.userID

            guard
                isCreator ||
                isFriendCreator
            else {
                continue
            }

            let participantUserID =
                isCreator
                    ? friend.userID
                    : session.profile.userID

            guard
                let participant =
                    challenge.participants
                        .first(
                            where: {
                                $0.userID ==
                                    participantUserID
                            }
                        )
            else {
                continue
            }

            let kind:
                ThreadChallengeLifecycleKind
            let eventDate: Date

            switch participant.state {
            case .accepted:
                kind = .accepted
                eventDate =
                    participant.respondedAt ??
                    participant.invitedAt

            case .declined:
                kind = .declined
                eventDate =
                    participant.respondedAt ??
                    participant.invitedAt

            case .withdrawn:
                kind = .withdrawn
                eventDate =
                    participant.respondedAt ??
                    participant.invitedAt

            case .invited:
                guard
                    let endsAt =
                        challenge.rules.endsAt,
                    endsAt <= now
                else {
                    continue
                }

                kind = .expired
                eventDate = endsAt

            case .creator:
                continue
            }

            events.append(
                ThreadChallengeLifecycleEvent(
                    challengeID:
                        challenge.id,
                    participantID:
                        participant.id,
                    challengeTitle:
                        challenge.title,
                    kind: kind,
                    message:
                        lifecycleMessage(
                            kind: kind,
                            creatorIsCurrentUser:
                                isCreator
                        ),
                    createdAt:
                        eventDate
                )
            )
        }

        return events.sorted {
            $0.createdAt >
                $1.createdAt
        }
    }

    private func lifecycleMessage(
        kind: ThreadChallengeLifecycleKind,
        creatorIsCurrentUser: Bool
    ) -> String {
        switch kind {
        case .accepted:
            return creatorIsCurrentUser
                ? ATHLTHLocalization.choose(
                    english:
                        "\(friend.resolvedName) accepted the challenge.",
                    norwegian:
                        "\(friend.resolvedName) godtok utfordringen."
                )
                : ATHLTHLocalization.choose(
                    english:
                        "You accepted the challenge.",
                    norwegian:
                        "Du godtok utfordringen."
                )

        case .declined:
            return creatorIsCurrentUser
                ? ATHLTHLocalization.choose(
                    english:
                        "\(friend.resolvedName) declined the challenge.",
                    norwegian:
                        "\(friend.resolvedName) avslo utfordringen."
                )
                : ATHLTHLocalization.choose(
                    english:
                        "You declined the challenge.",
                    norwegian:
                        "Du avslo utfordringen."
                )

        case .withdrawn:
            return creatorIsCurrentUser
                ? ATHLTHLocalization.choose(
                    english:
                        "You withdrew the invite to \(friend.resolvedName).",
                    norwegian:
                        "Du trakk tilbake invitasjonen til \(friend.resolvedName)."
                )
                : ATHLTHLocalization.choose(
                    english:
                        "\(friend.resolvedName) withdrew the challenge invite.",
                    norwegian:
                        "\(friend.resolvedName) trakk tilbake challenge-invitasjonen."
                )

        case .expired:
            return creatorIsCurrentUser
                ? ATHLTHLocalization.choose(
                    english:
                        "The invite expired without a response from \(friend.resolvedName).",
                    norwegian:
                        "Invitasjonen utløp uten svar fra \(friend.resolvedName)."
                )
                : ATHLTHLocalization.choose(
                    english:
                        "The challenge expired before you responded.",
                    norwegian:
                        "Utfordringen utløp før du svarte."
                )
        }
    }

    private func challengeInvitationsWithoutMessages(
        _ messages: [DirectMessageRecord]
    ) -> [(challenge: ATHLTHChallenge, invitedAt: Date)] {
        let referenced = Set(messages.compactMap { message -> UUID? in
            guard message.attachmentKind == .challenge else { return nil }
            return message.sourceObjectID ??
                message.decodeSnapshot(ATHLTHChallenge.self)?.id
        })
        return challengeStore.visibleChallenges.compactMap { challenge in
            guard !referenced.contains(challenge.id),
                  challenge.creatorID == friend.userID ||
                  challenge.creatorID == session.profile.userID
            else { return nil }

            let userID = challenge.creatorID == friend.userID
                ? session.profile.userID : friend.userID
            guard let participant = challenge.participants.first(where: {
                $0.userID == userID && $0.state != .creator
            }) else { return nil }
            return (challenge: challenge, invitedAt: participant.invitedAt)
        }
    }

    private func updateReaction(_ message: DirectMessageRecord, reaction: DirectMessageReaction?) {
        guard let owner = draftOwner, owner == session.profile.userID, session.signedIn,
              currentConversation?.requestStatus == .accepted, message.supportsReactions else { return }
        let next = reaction == message.reaction(for: owner) ? nil : reaction
        Task {
            let success = await messaging.react(to: message, with: next)
            guard !Task.isCancelled, draftOwner == owner, session.profile.userID == owner else { return }
            if success { UISelectionFeedbackGenerator().selectionChanged() }
            else { reactionError = messaging.errorMessage ?? ATHLTHLocalization.choose(english: "Reaction unavailable. Try again.", norwegian: "Reaksjonen er utilgjengelig. Prøv igjen.") }
        }
    }

    private func beginReply(to message: DirectMessageRecord) {
        guard let conversationID, let owner = draftOwner, owner == session.profile.userID,
              session.signedIn, currentConversation?.requestStatus == .accepted,
              !isSending, selectedShare == nil,
              ATHLTHDirectMessagePresentationPolicy.canReply(to: message, conversation: conversationID,
                  owner: owner, friend: friend.userID) else { return }
        replyTarget = message
        UISelectionFeedbackGenerator().selectionChanged()
        composerFocused = true
    }

    private func openChallengeDetails(_ id: UUID) {
        guard challengeStore.challenge(id: id) != nil else {
            plannedInviteError = ATHLTHLocalization.choose(
                english: "This challenge is no longer available.",
                norwegian: "Denne utfordringen er ikke lenger tilgjengelig."
            )
            return
        }
        challengeDetailsDestination = ThreadChallengeDetailsDestination(id: id)
    }

    private func threadTimelineItems(
        messages: [DirectMessageRecord],
        lifecycleEvents: [ThreadChallengeLifecycleEvent],
        challengeInvitations: [(challenge: ATHLTHChallenge, invitedAt: Date)]
    ) -> [ThreadTimelineItem] {
        (
            ATHLTHDirectMessagePresentationPolicy.visibleMessages(messages).map { ThreadTimelineItem.message($0) } +
            lifecycleEvents.map { ThreadTimelineItem.challengeEvent($0) } +
            challengeInvitations.map {
                ThreadTimelineItem.challengeInvite($0.challenge, $0.invitedAt)
            }
        )
        .sorted { $0.createdAt < $1.createdAt }
    }

    private var currentConversation: DirectConversationRecord? {
        if let conversationID,
           let exact =
                messaging.conversations.first(
                    where: {
                        $0.id ==
                            conversationID
                    }
                ) {
            return exact
        }

        return messaging.conversation(
            with: friend.userID
        )
    }

    private var isIncomingRequest: Bool {
        guard let currentConversation,
              let currentUserID =
                messaging.currentUserID,
              hasSentRequestMessage
        else {
            return false
        }

        return currentConversation.requestStatus ==
                .pending &&
            currentConversation.requestedBy !=
                nil &&
            currentConversation.requestedBy !=
                currentUserID
    }

    private var isOutgoingRequest: Bool {
        guard let currentConversation,
              let currentUserID =
                messaging.currentUserID
        else {
            return false
        }

        guard currentConversation.requestStatus ==
                .pending
        else {
            return false
        }

        // Opening a non-mutual thread reserves a pending conversation
        // before anyone sends. Until the first real request exists, either
        // participant may become the requester by sending first.
        return !hasSentRequestMessage ||
            currentConversation.requestedBy ==
                currentUserID
    }

    private var hasSentRequestMessage: Bool {
        guard let conversationID else { return false }
        return !messaging.messages(in: conversationID).isEmpty
    }

    @ViewBuilder
    private var bottomBar: some View {
        if isIncomingRequest {
            incomingRequestBar
        } else if isOutgoingRequest && hasSentRequestMessage {
            outgoingRequestBar
        } else {
            composer
        }
    }

    private var incomingRequestBar: some View {
        VStack(spacing: 13) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(
                        cornerRadius: 13,
                        style: .continuous
                    )
                    .fill(
                        ATHLTHTheme
                            .premiumGoldSoft
                    )

                    Image(
                        systemName:
                            "envelope.badge.fill"
                    )
                    .font(
                        .system(
                            size: 16,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .premiumGold
                    )
                }
                .frame(
                    width: 42,
                    height: 42
                )

                VStack(
                    alignment: .leading,
                    spacing: 3
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Message request",
                            norwegian:
                                "Meldingsforespørsel"
                        )
                    )
                    .font(
                        .subheadline
                            .weight(.bold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Accept before replying or sharing training.",
                            norwegian:
                                "Godta før du svarer eller deler trening."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                }

                Spacer()
            }

            if let requestResponseError {
                HStack(spacing: 7) {
                    Image(
                        systemName:
                            "exclamationmark.circle.fill"
                    )

                    Text(
                        requestResponseError
                    )
                    .lineLimit(2)

                    Spacer()
                }
                .font(
                    .caption
                        .weight(.medium)
                )
                .foregroundStyle(
                    .red
                        .opacity(0.82)
                )
            }

            HStack(spacing: 10) {
                Button {
                    respondToIncomingRequest(
                        accept: false
                    )
                } label: {
                    HStack(spacing: 7) {
                        if requestResponseInFlight &&
                            requestResponseAccepting == false {
                            ProgressView()
                                .tint(
                                    ATHLTHTheme
                                        .primaryText
                                )
                        } else {
                            Image(
                                systemName:
                                    "xmark"
                            )
                            .font(
                                .system(
                                    size: 14,
                                    weight: .bold
                                )
                            )
                        }

                        Text(
                            ATHLTHLocalization.choose(
                                english: "Decline",
                                norwegian: "Avslå"
                            )
                        )
                        .font(
                            .subheadline
                                .weight(.semibold)
                        )
                    }
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                    .frame(height: 48)
                    .background(
                        Color.white
                            .opacity(0.76),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .stroke(
                                ATHLTHTheme
                                    .border,
                                lineWidth: 0.9
                            )
                    }
                }
                .buttonStyle(.plain)
                .disabled(
                    requestResponseInFlight
                )
                .opacity(
                    requestResponseInFlight &&
                    requestResponseAccepting == true
                        ? 0.58
                        : 1
                )

                Button {
                    respondToIncomingRequest(
                        accept: true
                    )
                } label: {
                    HStack(spacing: 7) {
                        if requestResponseInFlight &&
                            requestResponseAccepting == true {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(
                                systemName:
                                    "checkmark"
                            )
                            .font(
                                .system(
                                    size: 14,
                                    weight: .bold
                                )
                            )
                        }

                        Text(
                            ATHLTHLocalization.choose(
                                english: "Accept",
                                norwegian: "Godta"
                            )
                        )
                        .font(
                            .subheadline
                                .weight(.bold)
                        )
                    }
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                    .frame(height: 48)
                    .background(
                        LinearGradient(
                            colors: [
                                ATHLTHTheme
                                    .champagne,
                                ATHLTHTheme
                                    .premiumGold
                            ],
                            startPoint:
                                .topLeading,
                            endPoint:
                                .bottomTrailing
                        ),
                        in: Capsule()
                    )
                    .shadow(
                        color:
                            ATHLTHTheme
                                .premiumGold
                                .opacity(0.20),
                        radius: 10,
                        y: 5
                    )
                }
                .buttonStyle(.plain)
                .disabled(
                    requestResponseInFlight
                )
                .opacity(
                    requestResponseInFlight &&
                    requestResponseAccepting == false
                        ? 0.58
                        : 1
                )

                Menu {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Block",
                            norwegian: "Blokker"
                        ),
                        role: .destructive
                    ) {
                        Task { @MainActor in
                            guard
                                let conversationID,
                                !requestResponseInFlight
                            else {
                                return
                            }

                            requestResponseInFlight =
                                true
                            requestResponseError =
                                nil

                            let declined =
                                await messaging
                                    .respondToMessageRequest(
                                        conversationID,
                                        accept: false
                                    )

                            if declined {
                                await social.block(
                                    friend.userID
                                )
                                await messaging
                                    .refresh(
                                        force: true
                                    )
                                dismiss()
                            } else {
                                requestResponseError =
                                    messaging
                                        .errorMessage ??
                                    ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Could not update the request. Try again.",
                                            norwegian:
                                                "Kunne ikke oppdatere forespørselen. Prøv igjen."
                                        )
                            }

                            requestResponseInFlight =
                                false
                        }
                    }
                } label: {
                    Image(
                        systemName:
                            "ellipsis"
                    )
                    .font(
                        .system(
                            size: 17,
                            weight: .bold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )
                    .frame(
                        width: 48,
                        height: 48
                    )
                    .background(
                        Color.white
                            .opacity(0.76),
                        in: Circle()
                    )
                    .overlay {
                        Circle()
                            .stroke(
                                ATHLTHTheme
                                    .border,
                                lineWidth: 0.9
                            )
                    }
                }
                .disabled(
                    requestResponseInFlight
                )
            }
        }
        .padding(14)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
        )
        .background(
            LinearGradient(
                colors: [
                    ATHLTHTheme
                        .card,
                    ATHLTHTheme
                        .cardWarm
                        .opacity(0.90)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
            .stroke(
                Color.white
                    .opacity(0.78),
                lineWidth: 0.9
            )
        }
        .shadow(
            color:
                ATHLTHTheme
                    .accentDeep
                    .opacity(0.08),
            radius: 14,
            y: 6
        )
        .padding(
            .horizontal,
            12
        )
        .padding(
            .vertical,
            8
        )
        .background(
            ATHLTHTheme
                .canvasBottom
                .opacity(0.92)
        )
    }

    private func respondToIncomingRequest(
        accept: Bool
    ) {
        guard
            let conversationID,
            !requestResponseInFlight
        else {
            return
        }

        requestResponseInFlight = true
        requestResponseAccepting = accept
        requestResponseError = nil

        Task { @MainActor in
            let success =
                await messaging
                    .respondToMessageRequest(
                        conversationID,
                        accept: accept
                    )

            requestResponseInFlight = false
            requestResponseAccepting = nil

            guard success else {
                requestResponseError =
                    messaging.errorMessage ??
                    ATHLTHLocalization.choose(
                        english:
                            "Could not update the request. Try again.",
                        norwegian:
                            "Kunne ikke oppdatere forespørselen. Prøv igjen."
                    )
                return
            }

            if !accept {
                dismiss()
            }
        }
    }

    private var outgoingRequestBar: some View {
        HStack(spacing: 11) {
            Image(
                systemName:
                    "paperplane.fill"
            )
            .foregroundStyle(
                ATHLTHTheme
                    .premiumGold
            )
            .frame(
                width: 38,
                height: 38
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
                            "Message request sent",
                        norwegian:
                            "Meldingsforespørsel sendt"
                    )
                )
                .font(
                    .subheadline
                        .weight(.semibold)
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "More messages and training items unlock after acceptance.",
                        norwegian:
                            "Flere meldinger og treningsdeling åpnes etter godkjenning."
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
            }

            Spacer()
        }
        .padding(14)
        .background(
            ATHLTHTheme.card,
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
            .stroke(
                ATHLTHTheme.border,
                lineWidth: 0.8
            )
        }
        .padding(
            .horizontal,
            12
        )
        .padding(
            .vertical,
            8
        )
        .background(
            ATHLTHTheme
                .canvasBottom
                .opacity(0.92)
        )
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let target = replyTarget {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(ATHLTHTheme.accentDeep).frame(width: 3, height: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(target.senderID == draftOwner
                            ? ATHLTHLocalization.choose(english: "Reply to yourself", norwegian: "Svar til deg selv")
                            : ATHLTHLocalization.choose(english: "Reply to", norwegian: "Svar til") + " " + friend.resolvedName)
                            .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTheme.accentDeep)
                        Text(ATHLTHDirectMessagePresentationPolicy.replyExcerpt(target))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button { replyTarget = nil } label: {
                        Image(systemName: "xmark").font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary).frame(width: 44, height: 44)
                    }.buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Remove reply", norwegian: "Fjern svar"))
                }
                .padding(.leading, 10)
                .frame(minHeight: 48)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 14)
                .accessibilityIdentifier("athlth-direct-reply-composer")
            }
            if let selectedShare {
                HStack(spacing: 10) {
                    Image(systemName: selectedShare.kind.systemImage)
                        .foregroundStyle(ATHLTHTheme.premiumGold)
                        .frame(width: 34, height: 34)
                        .background(ATHLTHTheme.premiumGoldSoft, in: RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedShare.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text(selectedShare.kind.localizedTitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        self.selectedShare = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
            }

            if let sendError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle")
                    Text(sendError).font(.caption).lineLimit(3)
                    Spacer(minLength: 4)
                    Button { Task { await send() } } label: {
                        Text(ATHLTHLocalization.choose(english: "Retry", norwegian: "Prøv igjen"))
                            .font(.caption.weight(.semibold)).frame(minHeight: 44)
                    }.disabled(isSending)
                    Button { self.sendError = nil } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }.accessibilityLabel(ATHLTHLocalization.choose(english: "Dismiss error", norwegian: "Lukk feilmelding"))
                }.foregroundStyle(.secondary).padding(.horizontal, 14)
            }
            ThreadComposerInput(draft: composerDraft, focused: $composerFocused, friend: friend,
                permitsSend: composerPermitsSend, hasAttachment: selectedShare != nil,
                isRequest: isOutgoingRequest, sending: isSending,
                onShare: { showingSharePicker = true },
                onSend: { Task { await send() } },
                onDraftChanged: { value in
                    guard let owner = draftOwner, session.signedIn, !session.previewModeEnabled,
                          owner == session.profile.userID else { return }
                    messaging.setTextDraft(value, for: friend.userID, owner: owner)
                })
        }
        .padding(
            .top,
            9
        )
        .padding(
            .bottom,
            4
        )
        .athlthConversationComposerChrome()
    }

    private var currentUserProfileCard:
        SocialProfileCard {
        SocialProfileCard(
            userID: session.profile.userID,
            username:
                session.profile.username.isEmpty
                    ? nil
                    : session.profile.username,
            displayName:
                session.profile.displayName.isEmpty
                    ? nil
                    : session.profile.displayName,
            bio:
                session.profile.bio.isEmpty
                    ? nil
                    : session.profile.bio,
            avatarURL:
                session.profile.avatarURL?
                    .absoluteString,
            profileVisibility: "public",
            createdAt: nil,
            updatedAt: nil
        )
    }

    private var composerPermitsSend: Bool {
        guard conversationID != nil, let currentConversation else { return false }
        switch currentConversation.requestStatus {
        case .accepted: return true
        case .pending: return isOutgoingRequest && !hasSentRequestMessage
        case .declined: return false
        }
    }

    private var canSend: Bool {
        composerPermitsSend &&
        (!composerDraft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedShare != nil)
    }

    private func retryOpening() {
        guard conversationID == nil else { return }
        loadError = nil
        openingSlow = false
        openAttempt = UUID()
    }

    private func openAndPoll(owner: UUID) async {
        func ownsThread() -> Bool {
            !Task.isCancelled && session.signedIn && !session.previewModeEnabled &&
                session.profile.userID == owner && draftOwner == owner
        }
        do {
            let openedAt = ProcessInfo.processInfo.systemUptime
            if let cachedID = messaging.cachedAcceptedConversation(with: friend.userID, owner: owner) {
                conversationID = cachedID
                openingSlow = false
            }
            let id = try await messaging.openConversation(with: friend.userID)
            guard ownsThread() else { return }
            messaging.clearUnreadReminder(id)

            // Keep the thread in its loading state until the backend status
            // and messages have been refreshed. This avoids briefly showing
            // a stale "message request" composer after a pending conversation
            // has already been promoted to accepted.
            guard ownsThread() else { return }
            if messaging.conversation(with: friend.userID)?.requestStatus == .accepted,
               !messaging.messages(in: id).isEmpty {
                conversationID = id
            }
            if ATHLTHNetworkAvailability.permitsNetworkAttempt {
            await messaging.refreshConversation(id, onThreadReady: {
                guard ownsThread() else { return }
                conversationID = id
                openingSlow = false
                loadError = nil
                ATHLTHPerformance.recordDuration("DirectMessageFirstRefresh", since: openedAt)
            })
            }
            guard ownsThread() else { return }
            guard conversationID != nil else {
                loadError = messaging.errorMessage ?? "Kunne ikke laste meldingene. Prøv igjen."
                return
            }
            session.syncApprovedSharedWorkouts(from: messaging.messages(in: id))
            session.syncSharedWorkoutLifecycles(from: messaging.messages(in: id))
            if ATHLTHNetworkAvailability.permitsNetworkAttempt {
                await social.refreshChallenges(challengeStore: challengeStore)
                guard ownsThread() else { return }
                await social.markChallengeEventsRead(from: friend.userID)
            }
            guard ownsThread() else { return }
            conversationID = id
            markLocalMessageNotificationsRead(conversationID: id)

            var pollTick = 0
            var lastSafetyPoll = Date()
            while ownsThread() {
                try? await Task.sleep(
                    nanoseconds:
                        4_000_000_000
                )
                guard ownsThread() else { break }

                guard scenePhase == .active, ATHLTHNetworkAvailability.permitsNetworkAttempt else { continue }
                // Realtime invalidations still refresh; only optional safety
                // polling is postponed during a finger-driven scroll.
                if !threadScroll.isScrolling && ATHLTHDirectMessageRefreshPolicy.shouldPoll(
                    realtimeConnected: realtimeConnected,
                    elapsed: Date().timeIntervalSince(lastSafetyPoll)) {
                    lastSafetyPoll = Date()
                    await refreshVisibleThread(id, owner: owner)
                    guard ownsThread() else { return }
                }

                pollTick += 1
                if pollTick.isMultiple(of: 15) && !threadScroll.isScrolling {
                    await social
                        .refreshChallenges(
                            challengeStore:
                                challengeStore
                        )
                }
            }
        } catch {
            guard ownsThread() else { return }
            loadError = error.localizedDescription
        }
    }

    private func refreshVisibleThread(_ id: UUID, owner: UUID) async {
        func ownsThread() -> Bool {
            !Task.isCancelled && session.signedIn && !session.previewModeEnabled &&
                session.profile.userID == owner && draftOwner == owner && conversationID == id
        }
        guard ownsThread(), scenePhase == .active, ATHLTHNetworkAvailability.permitsNetworkAttempt else { return }
        let previous = messaging.messages(in: id)
        await messaging.refreshConversation(id, polling: true)
        guard ownsThread() else { return }
        let updated = messaging.messages(in: id)
        // Plain text and read receipts cannot change personal training plans.
        if ATHLTHDirectMessagePresentationPolicy.workoutEventsChanged(previous, updated) {
            session.syncApprovedSharedWorkouts(from: updated)
            session.syncSharedWorkoutLifecycles(from: updated)
        }
    }

    private func markLocalMessageNotificationsRead(conversationID: UUID) {
        for item in notifications.items
        where (item.socialEventKind == "message" ||
               item.socialEventKind == "mention" ||
               item.socialEventKind == "message_request" ||
               item.socialEventKind == "message_request_accepted") &&
              item.socialEntityID == conversationID &&
              item.isUnread {
            notifications.markRead(item.id)
        }
    }

    private func respondToThreadChallenge(
        _ challenge: ATHLTHChallenge,
        accept: Bool
    ) {
        guard respondingToChallengeID == nil,
              let current = challengeStore.challenge(id: challenge.id),
              current.creatorID == friend.userID,
              current.status != .cancelled,
              current.status != .completed,
              current.rules.endsAt.map({ $0 > Date() }) ?? true,
              let participant = challengeStore.invitationParticipant(
                  in: current, userID: session.profile.userID
              ),
              participant.state == .invited
        else { return }

        respondingToChallengeID = current.id
        challengeStore.setParticipantState(
            challengeID: current.id,
            participantID: participant.id,
            state: accept ? .accepted : .declined
        )

        guard let updated = challengeStore.challenge(id: current.id) else {
            respondingToChallengeID = nil
            return
        }

        Task {
            let synced = await social.syncChallenge(updated)
            if synced {
                await social.markChallengeInviteRead(challengeID: current.id)
            } else {
                challengeStore.setParticipantState(
                    challengeID: current.id,
                    participantID: participant.id,
                    state: .invited
                )
                plannedInviteError = social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Please try again.",
                        norwegian: "Prøv igjen."
                    )
            }
            respondingToChallengeID = nil
        }
    }

    private func cancelSharedChallenge(_ challenge: ATHLTHChallenge) {
        guard cancellingChallengeID == nil,
              challenge.creatorID == session.profile.userID,
              challenge.status != .cancelled,
              challenge.status != .completed
        else { return }

        cancellingChallengeID = challenge.id
        Task {
            defer { cancellingChallengeID = nil }
            guard await social.cancelChallenge(challengeID: challenge.id) else {
                cancellationError = social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Could not cancel the challenge.",
                        norwegian: "Kunne ikke avlyse utfordringen."
                    )
                return
            }

            var cancelled = challenge
            cancelled.status = .cancelled
            challengeStore.update(cancelled)

            if let conversationID {
                let body = ATHLTHLocalization.choose(
                    english: "The challenge \(challenge.title) has been cancelled.",
                    norwegian: "Utfordringen \(challenge.title) er avlyst."
                )
                _ = await messaging.send(
                    to: friend.userID,
                    conversationID: conversationID,
                    body: body,
                    attachment: nil
                )
                await messaging.refreshConversation(conversationID)
            }
            await social.refreshChallenges(challengeStore: challengeStore)
        }
    }

    private func send() async {
        guard let conversationID, canSend, !isSending,
              let owner = draftOwner, session.signedIn, !session.previewModeEnabled,
              session.profile.userID == owner else { return }

        sendError = nil
        guard ATHLTHNetworkAvailability.permitsNetworkAttempt else {
            sendError = ATHLTHLocalization.choose(english: "No connection. Your draft is kept.", norwegian: "Ingen nettforbindelse. Utkastet er beholdt.")
            return
        }
        isSending = true
        pendingOwnSendScroll = true
        defer { isSending = false }
        let body = composerDraft.text
        let replyID = replyTarget?.id
        let attachment =
            (
                currentConversation?
                    .requestStatus ==
                    .accepted ||
                (
                    isOutgoingRequest &&
                    !hasSentRequestMessage
                )
            )
                ? selectedShare
                : nil

        if await messaging.send(
            to: friend.userID,
            conversationID: conversationID,
            body: body,
            attachment: attachment,
            clearMatchingTextDraft: true,
            replyTargetID: replyID
        ) {
            guard session.signedIn, session.profile.userID == owner, draftOwner == owner else { return }
            // Preserve text typed during the network request.
            if composerDraft.text == body {
                composerDraft.text = ""
                messaging.setTextDraft("", for: friend.userID, owner: owner)
            }
            if selectedShare == attachment { selectedShare = nil }
            if replyTarget?.id == replyID { replyTarget = nil }
        } else if !Task.isCancelled, session.signedIn, session.profile.userID == owner, draftOwner == owner {
            pendingOwnSendScroll = false
            sendError = messaging.errorMessage ?? ATHLTHLocalization.choose(
                english: "The message could not be confirmed. Your text has been kept.",
                norwegian: "Meldingen kunne ikke bekreftes. Teksten din er beholdt.")
        }
    }

    private func proposalResponse(
        for message: DirectMessageRecord,
        in messages: [DirectMessageRecord]
    ) -> ChallengeChangeProposalResponse? {
        guard message.attachmentKind == .challenge,
              message.shareVersion == 2,
              let proposal = message.decodeSnapshot(ChallengeChangeProposal.self)
        else { return nil }

        return messages
            .filter {
                $0.attachmentKind == .challenge &&
                $0.shareVersion == 3 &&
                $0.senderID == proposal.original.creatorID &&
                $0.createdAt >= message.createdAt
            }
            .sorted { $0.createdAt > $1.createdAt }
            .compactMap {
                $0.decodeSnapshot(ChallengeChangeProposalResponse.self)
            }
            .first { $0.proposalID == proposal.id &&
                $0.challengeID == proposal.challengeID }
    }

    private func reviewChallengeChange(
        _ message: DirectMessageRecord, accept: Bool
    ) {
        guard let proposal = message.decodeSnapshot(ChallengeChangeProposal.self),
              message.shareVersion == 2,
              message.attachmentKind == .challenge,
              proposal.challengerID == friend.userID,
              proposal.original.creatorID == session.profile.userID,
              respondingToProposalID == nil,
              let conversationID
        else { return }

        respondingToProposalID = message.id
        Task {
            defer { respondingToProposalID = nil }
            if accept {
                guard let current = challengeStore.challenge(id: proposal.challengeID),
                      current.creatorID == session.profile.userID,
                      !current.rulesAreLocked,
                      current.status != .completed,
                      current.status != .cancelled,
                      current.title == proposal.original.title,
                      current.sport == proposal.original.sport,
                      current.rules == proposal.original.rules,
                      Set(current.participants.compactMap(\.userID)) ==
                          Set(proposal.original.participants.compactMap(\.userID))
                else {
                    plannedInviteError = ATHLTHLocalization.choose(
                        english: "The challenge has changed or started. Ask for a new proposal.",
                        norwegian: "Utfordringen er endret eller startet. Be om et nytt forslag."
                    )
                    return
                }

                var approved = current
                approved.title = proposal.proposed.title
                approved.sport = proposal.proposed.sport
                approved.rules = proposal.proposed.rules
                approved.visibility = .privateOnly

                // Preserve the current creator identity and participant response
                // state; proposals may change invitees, not impersonate athletes.
                let creator = current.participants.first(where: {
                    $0.userID == current.creatorID
                })
                let proposedInvitees = proposal.proposed.participants.filter {
                    $0.userID != current.creatorID
                }
                guard let creator,
                      !proposedInvitees.isEmpty,
                      proposedInvitees.allSatisfy({ $0.userID != nil }),
                      Set(proposedInvitees.compactMap(\.userID)).count ==
                          proposedInvitees.count,
                      approved.rules.endsAt.map({
                          $0 > approved.rules.startsAt
                      }) ?? true else {
                    plannedInviteError = ATHLTHLocalization.choose(
                        english: "Invalid proposal. Please revise it.",
                        norwegian: "Forslaget er ugyldig. Be om et nytt forslag."
                    )
                    return
                }

                approved.participants = [creator] + proposedInvitees.map {
                    participant in
                    current.participants.first(where: {
                        $0.userID == participant.userID
                    }) ?? participant
                }

                let incomingIDs = Set(proposedInvitees.compactMap(\.userID))
                let withdrawn = current.participants.filter {
                    $0.userID != current.creatorID &&
                    $0.userID.map { !incomingIDs.contains($0) } == true
                }
                guard withdrawn.allSatisfy({ $0.state == .invited }) else {
                    plannedInviteError = ATHLTHLocalization.choose(
                        english: "Accepted participants cannot be removed from an active agreement.",
                        norwegian: "Deltakere som har godtatt, kan ikke fjernes fra avtalen."
                    )
                    return
                }

                guard await social.syncChallenge(approved) else {
                    plannedInviteError = social.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not approve changes.",
                            norwegian: "Kunne ikke godkjenne endringene."
                        )
                    return
                }
                for participant in withdrawn {
                    guard await social.withdrawChallengeInvite(
                        participantID: participant.id
                    ) else {
                        plannedInviteError = social.errorMessage ??
                            ATHLTHLocalization.choose(
                                english: "Some invitations could not be withdrawn.",
                                norwegian: "Noen invitasjoner kunne ikke trekkes tilbake."
                            )
                        await social.refreshChallenges(challengeStore: challengeStore)
                        return
                    }
                }
                challengeStore.update(approved)
            }

            do {
                let response = ChallengeChangeProposalResponse(
                    proposalID: proposal.id,
                    challengeID: proposal.challengeID,
                    accepted: accept
                )
                let payload = try MessageShareDraft(
                    kind: .challenge,
                    title: proposal.proposed.title,
                    subtitle: accept
                        ? ATHLTHLocalization.choose(
                            english: "Approved", norwegian: "Godkjent"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Rejected", norwegian: "Avslått"
                        ),
                    snapshot: response,
                    sourceObjectID: proposal.challengeID,
                    sourceOwnerID: proposal.original.creatorID,
                    shareVersion: 3
                )
                let sent = await messaging.send(
                    to: friend.userID,
                    conversationID: conversationID,
                    body: accept
                        ? ATHLTHLocalization.choose(
                            english: "I approved the proposed changes.",
                            norwegian: "Jeg har godkjent endringene."
                        )
                        : ATHLTHLocalization.choose(
                            english: "I rejected the proposed changes.",
                            norwegian: "Jeg har avslått endringsforslaget."
                        ),
                    attachment: payload
                )
                if !sent {
                    plannedInviteError = messaging.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not deliver the decision.",
                            norwegian: "Kunne ikke sende svaret."
                        )
                } else {
                    await messaging.refreshConversation(conversationID)
                }
            } catch {
                plannedInviteError = error.localizedDescription
            }
        }
    }

    private func workoutChangeDecision(
        for message: DirectMessageRecord,
        in messages: [DirectMessageRecord]
    ) -> WorkoutChangeDecision? {
        guard message.attachmentKind == .workout,
              message.shareVersion == 4,
              let proposal = message.decodeSnapshot(WorkoutChangeProposal.self)
        else { return nil }
        return messages
            .filter {
                $0.attachmentKind == .workout &&
                $0.shareVersion == 5 &&
                $0.sourceObjectID == proposal.workoutID &&
                $0.senderID == proposal.ownerID
            }
            .sorted { $0.createdAt > $1.createdAt }
            .compactMap { $0.decodeSnapshot(WorkoutChangeDecision.self) }
            .first { $0.proposalID == proposal.id }
    }

    /// Only the original organizer may update or cancel an invitation.
    private func latestWorkoutLifecycle(
        for invitation: DirectMessageRecord,
        in messages: [DirectMessageRecord]
    ) -> WorkoutInviteLifecycleUpdate? {
        guard invitation.attachmentKind == .workout,
              invitation.shareVersion == 2,
              let sourceID = invitation.sourceObjectID else { return nil }
        if let cancelled = PlannedWorkoutWithdrawalPolicy.cancellation(
            in: messages, sourceID: sourceID, organizerID: invitation.senderID,
            recipientID: invitation.recipientID
        ) { return cancelled }
        return messages
            .filter {
                $0.deletedAt == nil &&
                $0.attachmentKind == .workout &&
                $0.shareVersion == 6 &&
                $0.sourceObjectID == sourceID &&
                $0.sourceOwnerID == invitation.senderID &&
                $0.senderID == invitation.senderID &&
                $0.recipientID == invitation.recipientID
            }
            .sorted { $0.createdAt > $1.createdAt }
            .compactMap {
                $0.decodeSnapshot(WorkoutInviteLifecycleUpdate.self)
            }
            .first {
                $0.sourceWorkoutID == sourceID &&
                $0.organizerID == invitation.senderID
            }
    }

    private func latestAgreedWorkout(
        for invitation: DirectMessageRecord,
        in messages: [DirectMessageRecord]
    ) -> PlannedSession? {
        guard invitation.shareVersion == 2,
              let id = invitation.sourceObjectID else { return nil }
        return messages
            .filter {
                $0.attachmentKind == .workout &&
                $0.shareVersion == 5 &&
                $0.sourceObjectID == id &&
                $0.senderID == invitation.senderID
            }
            .sorted { $0.createdAt > $1.createdAt }
            .compactMap { $0.decodeSnapshot(WorkoutChangeDecision.self) }
            .first { $0.approved && $0.workoutID == id }?
            .approvedWorkout
    }

    /// Organizer lifecycle revisions supersede the original invitation
    /// snapshot. This allows both people to keep proposing on the same
    /// source ID without proposals accidentally reverting newer exercises.
    private func latestSharedWorkout(
        for invitation: DirectMessageRecord,
        in messages: [DirectMessageRecord]
    ) -> PlannedSession? {
        guard invitation.attachmentKind == .workout, invitation.shareVersion == 2,
              invitation.sourceObjectID != nil else { return nil }
        let lifecycle = latestWorkoutLifecycle(
            for: invitation, in: messages
        )
        if lifecycle?.kind == .cancelled { return nil }
        // Approved proposals can arrive after an organizer's update. Choose
        // the chronologically latest authorized revision, not always the
        // version-6 message even when it is already superseded.
        let ownerMessages = messages.filter {
            $0.attachmentKind == .workout &&
            $0.sourceObjectID == invitation.sourceObjectID &&
            $0.senderID == invitation.senderID
        }
        let latestOwnerUpdate = ownerMessages
            .filter { $0.shareVersion == 6 }
            .max { $0.createdAt < $1.createdAt }
        let latestApproval = ownerMessages
            .filter {
                $0.shareVersion == 5 &&
                $0.decodeSnapshot(WorkoutChangeDecision.self)?.approved == true
            }
            .max { $0.createdAt < $1.createdAt }
        if let latestApproval,
           latestApproval.createdAt > (latestOwnerUpdate?.createdAt ?? .distantPast),
           let approved = latestApproval
                .decodeSnapshot(WorkoutChangeDecision.self)?.approvedWorkout {
            return approved
        }
        return lifecycle?.updatedWorkout ??
            latestAgreedWorkout(for: invitation, in: messages)
    }

    private func sendWorkoutChangeProposal(
        invitation: DirectMessageRecord,
        proposed: PlannedSession,
        basedOn: PlannedSession? = nil
    ) {
        guard invitation.attachmentKind == .workout,
              invitation.shareVersion == 2,
              invitation.senderID == friend.userID,
              let original = invitation.decodeSnapshot(PlannedSession.self),
              let conversationID,
              proposed.id == original.id,
              original.scheduledStart.map({ $0 > Date() }) ?? true
        else { return }

        let messages = messaging.messages(in: conversationID)
        guard latestWorkoutLifecycle(
            for: invitation, in: messages
        )?.kind != .cancelled else {
            plannedInviteError = ATHLTHLocalization.choose(
                english: "This shared workout was cancelled.",
                norwegian: "Denne fellesøkten er avlyst."
            )
            return
        }
        let agreed = latestSharedWorkout(
            for: invitation, in: messages
        ) ?? original
        if let basedOn {
            let changedSinceOpening = WorkoutChangeComparison.rows(
                WorkoutChangeProposal(
                    id: UUID(),
                    proposedBy: session.profile.userID,
                    ownerID: invitation.senderID,
                    original: basedOn,
                    proposed: agreed,
                    submittedAt: Date()
                )
            )
            guard changedSinceOpening.isEmpty else {
                plannedInviteError = ATHLTHLocalization.choose(
                    english: "The shared workout changed while you were editing. Reopen it before sending your exercises.",
                    norwegian: "Fellesøkten ble oppdatert mens du redigerte. Åpne den på nytt før du sender øvelsene."
                )
                return
            }
        }
        let proposal = WorkoutChangeProposal(
            id: UUID(),
            proposedBy: session.profile.userID,
            ownerID: invitation.senderID,
            original: agreed,
            proposed: proposed,
            submittedAt: Date()
        )
        guard WorkoutInviteExercisePolicy.canPropose(
            original: agreed, proposed: proposed
        ) else {
            plannedInviteError = ATHLTHLocalization.choose(
                english: "The organizer has not allowed adding new exercises to this workout.",
                norwegian: "Arrangøren har ikke tillatt at du legger til nye øvelser i denne økten."
            )
            return
        }
        guard proposal.hasChanges else {
            plannedInviteError = ATHLTHLocalization.choose(
                english: "Change at least one detail before sending.",
                norwegian: "Endre minst én detalj før du sender."
            )
            return
        }

        Task {
            do {
                let payload = try MessageShareDraft(
                    kind: .workout,
                    title: proposed.title,
                    subtitle: ATHLTHLocalization.choose(
                        english: "Workout changes pending approval",
                        norwegian: "Øktendringer venter på godkjenning"
                    ),
                    snapshot: proposal,
                    sourceObjectID: original.id,
                    sourceOwnerID: invitation.senderID,
                    shareVersion: 4
                )
                let sent = await messaging.send(
                    to: invitation.senderID,
                    conversationID: conversationID,
                    body: ATHLTHLocalization.choose(
                        english: "I suggest changes to our workout. See the red details.",
                        norwegian: "Jeg foreslår endringer i økten vår. Se detaljene merket rødt."
                    ),
                    attachment: payload
                )
                if !sent {
                    plannedInviteError = messaging.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not send the changes.",
                            norwegian: "Kunne ikke sende endringene."
                        )
                } else {
                    await messaging.refreshConversation(conversationID)
                }
            } catch {
                plannedInviteError = error.localizedDescription
            }
        }
    }

    private func reviewWorkoutProposal(
        _ message: DirectMessageRecord, approve: Bool
    ) {
        guard message.shareVersion == 4,
              message.attachmentKind == .workout,
              let proposal = message.decodeSnapshot(WorkoutChangeProposal.self),
              proposal.ownerID == session.profile.userID,
              proposal.proposedBy == friend.userID,
              message.senderID == friend.userID,
              respondingToWorkoutProposalID == nil,
              let conversationID
        else { return }

        respondingToWorkoutProposalID = message.id
        Task {
            defer { respondingToWorkoutProposalID = nil }
            var revision: PlannedSession?
            if approve {
                let inStandalone = session.standalonePlannedSessions.contains {
                    $0.id == proposal.workoutID
                }
                let inPlan = session.activePlan.flatMap { plan in
                    plan.weeks.flatMap(\.days).flatMap(\.sessions)
                        .first(where: { $0.id == proposal.workoutID })
                }
                guard let current = session.standalonePlannedSessions.first(
                    where: { $0.id == proposal.workoutID }
                ) ?? inPlan,
                current.id == proposal.original.id,
                current.scheduledStart.map({ $0 > Date() }) ?? true,
                WorkoutChangeComparison.rows(WorkoutChangeProposal(
                    id: proposal.id,
                    proposedBy: proposal.proposedBy,
                    ownerID: proposal.ownerID,
                    original: proposal.original,
                    proposed: current,
                    submittedAt: proposal.submittedAt
                )).isEmpty,
                proposal.proposed.id == current.id,
                WorkoutInviteExercisePolicy.canPropose(
                    original: current, proposed: proposal.proposed
                ),
                !proposal.proposed.title
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                proposal.proposed.scheduledStart.map({ $0 > Date() }) ?? true
                else {
                    plannedInviteError = ATHLTHLocalization.choose(
                        english: "The workout has changed or started. Ask for a new proposal.",
                        norwegian: "Økten er endret eller startet. Be om et nytt forslag."
                    )
                    return
                }
                var approved = proposal.proposed
                // The original creator's gear and music preferences are
                // private and must never be replaced by the recipient.
                approved.gearIDs = current.gearIDs
                approved.spotifyPlaylist = current.spotifyPlaylist
                approved.spotifyAutoplayOnStart = current.spotifyAutoplayOnStart
                // Invitee-supplied changes cannot alter organizer permissions,
                // ownership or the identity of the invited athlete.
                approved.allowInviteeExercises = current.allowInviteeExercises
                approved.invitedPartnerID = current.invitedPartnerID
                approved.trainTogetherMode = current.trainTogetherMode
                approved.sharedSourceOwnerID = current.sharedSourceOwnerID
                approved.sharedSourceSessionID = current.sharedSourceSessionID
                revision = approved

                if inStandalone {
                    session.updateStandalonePlannedSession(approved)
                } else if let planID = session.activePlan?.id {
                    session.updateSession(approved, inPlan: planID)
                }
            }

            do {
                let decision = WorkoutChangeDecision(
                    proposalID: proposal.id,
                    workoutID: proposal.workoutID,
                    approved: approve,
                    approvedWorkout: revision
                )
                let payload = try MessageShareDraft(
                    kind: .workout,
                    title: proposal.proposed.title,
                    subtitle: approve
                        ? ATHLTHLocalization.choose(
                            english: "Changes approved", norwegian: "Endringene er godkjent"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Changes declined", norwegian: "Endringene er avslått"
                        ),
                    snapshot: decision,
                    sourceObjectID: proposal.workoutID,
                    sourceOwnerID: proposal.ownerID,
                    shareVersion: 5
                )
                let sent = await messaging.send(
                    to: friend.userID,
                    conversationID: conversationID,
                    body: approve
                        ? ATHLTHLocalization.choose(
                            english: "I approved your changes to our workout.",
                            norwegian: "Jeg har godkjent endringene i økten vår."
                        )
                        : ATHLTHLocalization.choose(
                            english: "I declined the proposed changes.",
                            norwegian: "Jeg har avslått endringsforslaget."
                        ),
                    attachment: payload
                )
                if !sent {
                    plannedInviteError = messaging.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not deliver the decision.",
                            norwegian: "Kunne ikke sende svaret."
                        )
                } else {
                    await messaging.refreshConversation(conversationID)
                }
            } catch {
                plannedInviteError = error.localizedDescription
            }
        }
    }

    private func plannedInviteResponse(
        for invitation: DirectMessageRecord,
        in messages: [DirectMessageRecord]
    ) -> PlannedWorkoutInviteResponse? {
        guard invitation.attachmentKind == .workout,
              invitation.shareVersion == 2,
              let sourceID = invitation.sourceObjectID else { return nil }
        let responderID = invitation.senderID == session.profile.userID
            ? friend.userID : session.profile.userID
        return messages
            .filter {
                $0.attachmentKind == .workout &&
                $0.shareVersion == 3 &&
                $0.deletedAt == nil &&
                $0.sourceObjectID == sourceID &&
                $0.senderID == responderID && $0.recipientID == invitation.senderID &&
                $0.conversationID == invitation.conversationID
            }
            .sorted { $0.createdAt > $1.createdAt }
            .compactMap {
                $0.decodeSnapshot(PlannedWorkoutInviteResponse.self)
            }
            .first { $0.sourceWorkoutID == sourceID }
    }

    private func withdrawPlannedInvite(_ invitation: DirectMessageRecord) {
        guard invitation.senderID == session.profile.userID,
              invitation.shareVersion == 2, invitation.attachmentKind == .workout,
              respondingToPlannedInviteID == nil,
              let sourceID = invitation.sourceObjectID else { return }
        respondingToPlannedInviteID = invitation.id
        Task {
            defer { respondingToPlannedInviteID = nil }
            do {
                try await messaging.withdrawPlannedWorkout(
                    sourceID: sourceID, session: session, social: social)
            } catch {
                plannedInviteError = error.localizedDescription
            }
        }
    }

    private func respondToPlannedInvite(
        _ invitation: DirectMessageRecord,
        accept: Bool
    ) {
        guard invitation.senderID == friend.userID,
              invitation.attachmentKind == .workout,
              invitation.shareVersion == 2,
              respondingToPlannedInviteID == nil,
              let conversationID,
              let originalWorkout = invitation.decodeSnapshot(PlannedSession.self),
              let sourceID = invitation.sourceObjectID
        else { return }

        let lifecycle = latestWorkoutLifecycle(
            for: invitation, in: messaging.messages(in: conversationID)
        )
        guard lifecycle?.kind != .cancelled else {
            plannedInviteError = ATHLTHLocalization.choose(
                english: "The organizer cancelled this workout.",
                norwegian: "Arrangøren har avlyst denne økten."
            )
            return
        }
        let workout = latestSharedWorkout(
            for: invitation, in: messaging.messages(in: conversationID)
        ) ?? originalWorkout
        let currentMessages = messaging.messages(in: conversationID)
        guard plannedInviteResponse(for: invitation, in: currentMessages) == nil,
              PlannedWorkoutInvitationPresentationState.resolve(
                start: workout.scheduledStart,
                decision: nil,
                organizerCancelled: lifecycle?.kind == .cancelled
              ).canRespond else {
            plannedInviteError = ATHLTHLocalization.choose(
                english: "This invitation has ended. Ask for a new invitation.",
                norwegian: "Invitasjonen er avlyst eller allerede besvart. Be om en ny invitasjon."
            )
            return
        }
        respondingToPlannedInviteID = invitation.id
        Task {
            defer { respondingToPlannedInviteID = nil }
            do {
                let fresh = try await SupabaseMessagingService()
                    .loadPlannedWorkoutInvitationMessages(sourceWorkoutID: sourceID)
                guard PlannedWorkoutWithdrawalPolicy.cancellation(
                    in: fresh, sourceID: sourceID, organizerID: invitation.senderID,
                    recipientID: invitation.recipientID
                ) == nil, plannedInviteResponse(for: invitation, in: fresh) == nil else {
                    await messaging.refreshConversation(conversationID)
                    plannedInviteError = ATHLTHLocalization.choose(
                        english: "This invitation is no longer open.",
                        norwegian: "Invitasjonen er ikke lenger åpen.")
                    return
                }
                // Date counterproposals are server-owned, not historical chat snapshots.
                // Never accept an outdated invitation while its date is being negotiated.
                var agreedWorkout = workout
                if accept {
                    let live = TrainTogetherLiveDraftStore()
                    await live.refresh(sourceID)
                    if let error = live.errorMessage {
                        plannedInviteError = error
                        return
                    }
                    if live.draft?.proposedStart != nil {
                        plannedInviteError = "Avklar det nye datoforslaget i fellesøkten før du godtar invitasjonen."
                        return
                    }
                    if let current = live.workout {
                        agreedWorkout = current
                    }
                }
                let decision: PlannedWorkoutInviteDecision = accept
                    ? .accepted : .declined
                let response = PlannedWorkoutInviteResponse(
                    sourceWorkoutID: sourceID,
                    decision: decision
                )
                let shared = try MessageShareDraft(
                    kind: .workout,
                    title: agreedWorkout.title,
                    subtitle: accept
                        ? ATHLTHLocalization.choose(
                            english: "Invitation accepted", norwegian: "Invitasjonen er godtatt"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Invitation declined", norwegian: "Invitasjonen er avslått"
                        ),
                    snapshot: response,
                    sourceObjectID: sourceID,
                    sourceOwnerID: invitation.senderID,
                    shareVersion: 3
                )
                // The structured response carries the decision and notification metadata.
                guard await messaging.send(
                    to: friend.userID,
                    conversationID: conversationID,
                    body: nil,
                    attachment: shared
                ) else {
                    plannedInviteError = messaging.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not send a response.",
                            norwegian: "Kunne ikke sende svar."
                        )
                    return
                }

                let confirmed = try await SupabaseMessagingService()
                    .loadPlannedWorkoutInvitationMessages(sourceWorkoutID: sourceID)
                if PlannedWorkoutWithdrawalPolicy.cancellation(
                    in: confirmed, sourceID: sourceID, organizerID: invitation.senderID,
                    recipientID: invitation.recipientID
                ) != nil {
                    session.syncSharedWorkoutLifecycles(from: confirmed)
                    await messaging.refreshConversation(conversationID)
                    plannedInviteError = ATHLTHLocalization.choose(
                        english: "The invitation was withdrawn.",
                        norwegian: "Invitasjonen ble trukket tilbake.")
                    return
                }
                if accept {
                    var copy = agreedWorkout
                    copy.gearIDs = []
                    copy.spotifyPlaylist = nil
                    copy.spotifyAutoplayOnStart = false
                    copy.sharedSourceOwnerID = invitation.senderID
                    copy.sharedSourceSessionID = sourceID
                    if copy.scheduledStart != nil {
                        session.addStandalonePlannedSession(copy)
                    } else {
                        session.saveSharedWorkout(
                            copy,
                            sourceOwnerID: invitation.senderID,
                            sourceSessionID: sourceID
                        )
                    }
                }
                await messaging.refreshConversation(conversationID)
            } catch {
                plannedInviteError = error.localizedDescription
            }
        }
    }

    private func saveAttachment(_ message: DirectMessageRecord) {
        // Special response versions apply only to their attachment kind.
        // A legitimate version-2/3/4 training plan must still be saveable.
        if message.attachmentKind == .workout &&
           [2, 3, 4, 5].contains(message.shareVersion) {
            return
        }
        if message.attachmentKind == .challenge &&
           message.shareVersion == 2 {
            return
        }

        guard message.senderID != messaging.currentUserID else { return }

        switch message.attachmentKind {
        case .workout:
            if let workout = message.decodeSnapshot(PlannedSession.self) {
                session.saveSharedWorkout(
                    workout,
                    sourceOwnerID: message.sourceOwnerID,
                    sourceSessionID: message.sourceObjectID
                )
                savedFeedback = "\(workout.title) was saved to your workout library."
            }

        case .marketplace:
            // A live reference is resolved through current marketplace RLS, never saved from a stale message payload.
            selectedPreviewAttachment = message
        case .exercise:
            // Recipients review/import an exercise in the library detail
            // screen. Never auto-import as a consequence of opening the inbox.
            break

        case .trainingPlan:
            if let plan = message.decodeSnapshot(TrainingPlan.self) {
                session.saveSharedPlan(
                    plan,
                    sourceOwnerID: message.sourceOwnerID,
                    sourcePlanID: message.sourceObjectID,
                    sourceVersion: message.shareVersion
                )
                savedFeedback = "\(plan.title) was saved as your own private copy."
            }

        case .runningWorkout:
            if let workout = message.decodeSnapshot(RunningWorkoutTemplate.self) {
                _ = runningLibrary.saveShared(
                    workout,
                    sourceOwnerID: message.sourceOwnerID,
                    sourceWorkoutID: message.sourceObjectID
                )
                savedFeedback = "\(workout.title) was saved to Running Workouts."
            }

        case .route:
            if let route = message.decodeSnapshot(TrainingRoute.self) {
                session.saveSharedRoute(
                    route,
                    sourceOwnerID: message.sourceOwnerID,
                    sourceRouteID: message.sourceObjectID
                )
                savedFeedback = "\(route.title) was saved as a private route."
            }

        case .challenge:
            if let challengeID = message.sourceObjectID ??
                message.decodeSnapshot(ATHLTHChallenge.self)?.id {
                openChallengeDetails(challengeID)
            }

        case .none:
            break
        }
    }
}

private struct ThreadChallengeDetailsDestination: Identifiable {
    let id: UUID
}

/// Per-conversation, non-publishing render caches. These are bounded by
/// the store's existing message window and discarded with the conversation.
/// UIKit rejects vertical/diagonal pans before recognition. SwiftUI's
/// DragGesture only checked direction at the end, after competing for scroll.
@Observable private final class ThreadComposerDraft {
    var text = ""
}

/// Only this small subtree observes keystrokes. The conversation root owns
/// the draft reference, but reads the text only in explicit send actions.
private struct ThreadComposerInput: View {
    @Bindable var draft: ThreadComposerDraft
    let focused: FocusState<Bool>.Binding
    let friend: SocialProfileCard
    let permitsSend: Bool
    let hasAttachment: Bool
    let isRequest: Bool
    let sending: Bool
    let onShare: () -> Void
    let onSend: () -> Void
    let onDraftChanged: (String) -> Void

    private var canSend: Bool {
        permitsSend && (hasAttachment || !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        let suggestions = ATHLTHMentionSupport.suggestions(in: draft.text, candidates: [friend])
        VStack(spacing: 8) {
            if !suggestions.isEmpty {
                ATHLTHMentionSuggestionList(suggestions: suggestions) { suggestion in
                    draft.text = ATHLTHMentionSupport.inserting(suggestion, into: draft.text)
                }.padding(.horizontal)
            }
            HStack(alignment: .bottom, spacing: 10) {
                if permitsSend {
                    Button(action: onShare) {
                        Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHPlanDesign.surface, in: Circle())
                            .overlay { Circle().strokeBorder(ATHLTHTheme.border, lineWidth: 0.8) }
                    }.buttonStyle(.plain).disabled(sending)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Share", norwegian: "Del"))
                }
                TextField(isRequest
                          ? ATHLTHLocalization.choose(english: "Send one request…", norwegian: "Send én forespørsel …")
                          : ATHLTHLocalization.choose(english: "Write a message…", norwegian: "Skriv en melding …"),
                          text: $draft.text, axis: .vertical)
                    .focused(focused).lineLimit(1...5).submitLabel(.send)
                    .onSubmit { if canSend && !sending { onSend() } }
                    .padding(.horizontal, 15).padding(.vertical, 11)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
                    .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(ATHLTHTheme.border, lineWidth: 0.8) }
                Button(action: onSend) {
                    Group {
                        if sending { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white) }
                    }.frame(width: 44, height: 44)
                        .background(ATHLTHPlanDesign.outgoingMessage, in: Circle())
                }.buttonStyle(.plain).disabled(!canSend || sending).opacity(canSend ? 1 : 0.45)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Send message", norwegian: "Send melding"))
            }.padding(.horizontal, 14).padding(.bottom, 9)
        }
        .onChange(of: draft.text) { _, value in onDraftChanged(value) }
    }
}

private struct ThreadReplySwipeModifier: ViewModifier {
    let enabled: Bool
    let onReply: () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content.gesture(ThreadHorizontalReplyPan(onReply: onReply))
        } else {
            content
        }
    }
}

private struct ThreadHorizontalReplyPan: UIGestureRecognizerRepresentable {
    let onReply: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return ATHLTHDirectMessagePresentationPolicy.canBeginReplyPan(x: Double(velocity.x), y: Double(velocity.y))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let scrollView = otherGestureRecognizer.view as? UIScrollView else { return false }
            return otherGestureRecognizer === scrollView.panGestureRecognizer
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {}

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        // No @State or layout changes for intermediate finger movements.
        guard recognizer.state == .ended else { return }
        let translation = recognizer.translation(in: recognizer.view)
        guard ATHLTHDirectMessagePresentationPolicy.shouldCommitReplyPan(x: Double(translation.x), y: Double(translation.y)) else { return }
        onReply()
    }
}

private final class ThreadScrollContext {
    var anchor: String?
    var isScrolling = false
    var isAtTop = false
    var pendingOlderPage = false
}

private struct ThreadReadingAnchorModifier: ViewModifier {
    @State private var anchor: String?
    let onAnchor: (String?) -> Void

    func body(content: Content) -> some View {
        content
            .scrollPosition(id: $anchor, anchor: .top)
            .onChange(of: anchor) { _, value in onAnchor(value) }
    }
}

private struct ThreadMessageDetails {
    let inviteResponse: PlannedWorkoutInviteResponse?
    let agreedWorkout: PlannedSession?
    let lifecycleUpdate: WorkoutInviteLifecycleUpdate?
    let workoutChangeDecision: WorkoutChangeDecision?
    let challengeChangeResponse: ChallengeChangeProposalResponse?
}

private struct ThreadPinnedWorkout: Identifiable {
    let id: UUID
    let workout: PlannedSession
    let invitation: DirectMessageRecord
    let canRespond: Bool
}

private final class ThreadRenderMemo {
    private var pinnedChallenges: [ATHLTHChallenge] = []
    private var competitionOwner: UUID?
    private var competitionFriend: UUID?
    private var competitionValue: ATHLTHChallenge?

    func nextCompetition(challenges: [ATHLTHChallenge], owner: UUID, friend: UUID) -> ATHLTHChallenge? {
        let now = Date()
        if competitionOwner != owner || competitionFriend != friend || pinnedChallenges != challenges ||
            (competitionValue.map { $0.rules.startsAt <= now } ?? false) {
            competitionOwner = owner
            competitionFriend = friend
            pinnedChallenges = challenges
            competitionValue = challenges.filter {
                ATHLTHDirectMessagePresentationPolicy.canPinCompetition($0, owner: owner, friend: friend, now: now)
            }.min {
                if $0.rules.startsAt == $1.rules.startsAt { return $0.id.uuidString < $1.id.uuidString }
                return $0.rules.startsAt < $1.rules.startsAt
            }
        }
        return competitionValue
    }
    private struct RoomKey: Hashable {
        let source: UUID
        let creator: UUID
    }
    private var indexedRooms: [SocialWorkoutSessionRecord] = []
    private var roomsBySource: [RoomKey: SocialWorkoutSessionRecord] = [:]

    func prepareRoomIndex(_ rooms: [SocialWorkoutSessionRecord]) {
        guard indexedRooms != rooms else { return }
        indexedRooms = rooms
        roomsBySource.removeAll(keepingCapacity: true)
        for room in rooms {
            guard let source = room.invitePayload?.workout.id else { continue }
            let key = RoomKey(source: source, creator: room.creatorID)
            if let prior = roomsBySource[key], prior.createdAt >= room.createdAt { continue }
            roomsBySource[key] = room
        }
    }

    func roomPhase(source: UUID, creator: UUID) -> SocialWorkoutExecutionPhase? {
        return roomsBySource[RoomKey(source: source, creator: creator)]?.resolvedWorkoutPhase
    }

    private var pinnedMessages: [DirectMessageRecord] = []
    private var pinnedRooms: [SocialWorkoutSessionRecord] = []
    private var pinnedOwner: UUID?
    private var pinnedFriend: UUID?
    private var pinnedValue: ThreadPinnedWorkout?

    func pinned(messages: [DirectMessageRecord], rooms: [SocialWorkoutSessionRecord], owner: UUID, friend: UUID,
                build: () -> ThreadPinnedWorkout?) -> ThreadPinnedWorkout? {
        if pinnedOwner != owner || pinnedFriend != friend || pinnedMessages != messages || pinnedRooms != rooms ||
            (pinnedValue?.workout.scheduledStart.map { $0 <= Date() } ?? false) {
            pinnedMessages = messages
            pinnedRooms = rooms
            pinnedOwner = owner
            pinnedFriend = friend
            pinnedValue = build()
        }
        return pinnedValue
    }

    private var conversation: UUID?
    private var owner: UUID?
    private var friend: UUID?
    private var messages: [DirectMessageRecord] = []
    private var messagesByID: [UUID: DirectMessageRecord] = [:]
    private var challenges: [ATHLTHChallenge] = []
    private var norwegian: Bool?
    private var validUntil = Date.distantPast
    private var cachedTimeline: [ThreadTimelineItem] = []
    private var workouts: [DirectMessageRecord] = []
    private var workoutsBySource: [UUID: [DirectMessageRecord]] = [:]
    private(set) var challengeMessages: [DirectMessageRecord] = []
    private var challengesByID: [UUID: ATHLTHChallenge] = [:]
    private var rowDetails: [UUID: ThreadMessageDetails] = [:]
    private enum Decoded {
        case missing
        case value(Any)
    }
    private struct DecodedEntry {
        let payload: String?
        var values: [ObjectIdentifier: Decoded] = [:]
    }
    private var decoded: [UUID: DecodedEntry] = [:]

    func timeline(conversation: UUID, owner: UUID, friend: UUID,
                  messages: [DirectMessageRecord], challenges: [ATHLTHChallenge],
                  norwegian: Bool, build: () -> [ThreadTimelineItem]) -> [ThreadTimelineItem] {
        let now = Date()
        let contextChanged = self.conversation != conversation || self.owner != owner || self.friend != friend
        let messageChanged = contextChanged || self.messages != messages
        let challengeChanged = contextChanged || self.challenges != challenges
        if messageChanged {
            let attachmentsChanged = contextChanged || ATHLTHDirectMessagePresentationPolicy.cardEventsChanged(self.messages, messages)
            self.conversation = conversation
            self.owner = owner
            self.friend = friend
            self.messages = messages
            messagesByID = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { _, newest in newest })
            if attachmentsChanged {
                workouts = messages.filter { $0.attachmentKind == .workout }
                workoutsBySource.removeAll(keepingCapacity: true)
                for workout in workouts {
                    if let source = workout.sourceObjectID {
                        workoutsBySource[source, default: []].append(workout)
                    }
                }
                challengeMessages = messages.filter { $0.attachmentKind == .challenge }
                rowDetails.removeAll(keepingCapacity: true)
            }
            // Cache lifetime is bounded to the current account and loaded window.
            if contextChanged {
                decoded.removeAll(keepingCapacity: true)
            } else {
                decoded = decoded.filter { id, entry in
                    guard let current = messagesByID[id], current.deletedAt == nil else { return false }
                    return current.attachmentPayload == entry.payload
                }
            }
        }
        if challengeChanged {
            self.challenges = challenges
            challengesByID = Dictionary(challenges.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        if messageChanged || challengeChanged || self.norwegian != norwegian || now >= validUntil {
            self.norwegian = norwegian
            cachedTimeline = build()
            // Preserve time-dependent expiry without recalculating during every frame.
            validUntil = challenges.compactMap { $0.rules.endsAt }
                .filter { $0 > now }.min() ?? .distantFuture
        }
        return cachedTimeline
    }

    func original(for reply: DirectMessageRecord) -> DirectMessageRecord? {
        guard let target = reply.replyTargetID else { return nil }
        return ATHLTHDirectMessagePresentationPolicy.resolvedReply(reply, original: messagesByID[target])
    }

    func challenge(id: UUID) -> ATHLTHChallenge? { challengesByID[id] }

    func workoutMessages(for message: DirectMessageRecord) -> [DirectMessageRecord] {
        guard message.attachmentKind == .workout else { return [] }
        if message.shareVersion == 2, let source = message.sourceObjectID {
            return workoutsBySource[source] ?? []
        }
        // A proposal is authorized against its decoded workout ID, not
        // necessarily the optional metadata ID on the message.
        return workouts
    }

    func details(for message: DirectMessageRecord, build: () -> ThreadMessageDetails) -> ThreadMessageDetails {
        if let value = rowDetails[message.id] { return value }
        guard message.attachmentKind != nil else {
            return ThreadMessageDetails(inviteResponse: nil, agreedWorkout: nil,
                lifecycleUpdate: nil, workoutChangeDecision: nil, challengeChangeResponse: nil)
        }
        let value = build()
        rowDetails[message.id] = value
        return value
    }

    func snapshot<T: Decodable>(_ message: DirectMessageRecord, as type: T.Type) -> T? {
        guard message.attachmentPayload != nil else { return nil }
        let key = ObjectIdentifier(type)
        if decoded[message.id]?.payload != message.attachmentPayload {
            decoded[message.id] = DecodedEntry(payload: message.attachmentPayload)
        }
        if let cached = decoded[message.id]?.values[key] {
            switch cached {
            case .missing: return nil
            case .value(let value): return value as? T
            }
        }
        let value = message.decodeSnapshot(type)
        if let value {
            decoded[message.id]?.values[key] = .value(value)
        } else {
            decoded[message.id]?.values[key] = .missing
        }
        return value
    }
}

private enum ThreadTimelineItem: Identifiable {
    case message(DirectMessageRecord)
    case challengeInvite(ATHLTHChallenge, Date)
    case challengeEvent(
        ThreadChallengeLifecycleEvent
    )

    var id: String {
        switch self {
        case .message(let message):
            return "message:" + message.id.uuidString
        case .challengeInvite(let challenge, _):
            return "challenge-invite:" + challenge.id.uuidString
        case .challengeEvent(let event):
            return "challenge-event:" +
                event.id
        }
    }

    func continuesTextGroup(after message: DirectMessageRecord) -> Bool {
        guard case .message(let next) = self else { return false }
        return ATHLTHDirectMessagePresentationPolicy.groups(message, next)
    }

    var createdAt: Date {
        switch self {
        case .message(let message):
            return message.createdAt
        case .challengeInvite(_, let date):
            return date
        case .challengeEvent(let event):
            return event.createdAt
        }
    }
}

private enum ThreadChallengeLifecycleKind: String {
    case accepted
    case declined
    case withdrawn
    case expired

    var systemImage: String {
        switch self {
        case .accepted:
            return "checkmark.circle.fill"
        case .declined:
            return "xmark.circle.fill"
        case .withdrawn:
            return "arrow.uturn.backward.circle.fill"
        case .expired:
            return "clock.badge.xmark"
        }
    }
}

private struct ThreadChallengeLifecycleEvent: Identifiable {
    var id: String {
        challengeID.uuidString +
        ":" +
        participantID.uuidString +
        ":" +
        kind.rawValue
    }

    let challengeID: UUID
    let participantID: UUID
    let challengeTitle: String
    let kind: ThreadChallengeLifecycleKind
    let message: String
    let createdAt: Date
}

private struct ThreadChallengeLifecycleEventRow: View {
    let event: ThreadChallengeLifecycleEvent

    var body: some View {
        HStack(spacing: 10) {
            Image(
                systemName:
                    event.kind
                        .systemImage
            )
            .font(
                .system(
                    size: 13,
                    weight: .semibold
                )
            )
            .foregroundStyle(
                ATHLTHTheme
                    .premiumGold
            )
            .frame(
                width: 30,
                height: 30
            )
            .background(
                ATHLTHTheme
                    .accentSoft,
                in: Circle()
            )

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(event.message)
                    .font(
                        .caption
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )

                Text(
                    event.challengeTitle +
                    " · " +
                    event.createdAt.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
                )
                .font(.caption2)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
                .lineLimit(1)
            }

            Spacer()

            Image(
                systemName:
                    "chevron.right"
            )
            .font(
                .caption
                    .weight(.semibold)
            )
            .foregroundStyle(
                ATHLTHTheme
                    .mutedText
            )
        }
        .padding(
            .horizontal,
            12
        )
        .padding(
            .vertical,
            10
        )
        .background(
            Color.white
                .opacity(0.64),
            in: RoundedRectangle(
                cornerRadius: 16,
                style: .continuous
            )
        )
    }
}

/// Inline invitation used by both backend challenges and chat attachments.
private struct ThreadChallengeInvitationBubble: View {
    let challenge: ATHLTHChallenge?
    let fallbackTitle: String
    let fallbackSubtitle: String?
    let currentUserID: UUID?
    let friendUserID: UUID
    let isMine: Bool
    let responding: Bool
    let onDetails: () -> Void
    let onAccept: () -> Void
    let onDecline: () -> Void
    let cancelling: Bool
    let onCancel: () -> Void
    @State private var confirmCancellation = false

    private var invitee: ChallengeParticipant? {
        guard let challenge, let currentUserID else { return nil }
        let inviteeID = challenge.creatorID == currentUserID
            ? friendUserID : currentUserID
        return challenge.participants.first(where: { $0.userID == inviteeID })
    }

    private var expired: Bool {
        if let date = challenge?.rules.endsAt { return date <= Date() }
        return false
    }

    private var mayRespond: Bool {
        guard let challenge, let currentUserID else { return false }
        return challenge.creatorID != currentUserID &&
            !isMine && invitee?.state == .invited &&
            !expired && challenge.status != .cancelled &&
            challenge.status != .completed
    }

    private var status: (text: String, icon: String) {
        guard let challenge else {
            return (ATHLTHLocalization.choose(
                english: "No longer available",
                norwegian: "Ikke lenger tilgjengelig"
            ), "exclamationmark.circle")
        }
        if challenge.status == .cancelled {
            return (ATHLTHLocalization.choose(
                english: "CANCELLED", norwegian: "AVLYST"
            ), "xmark.octagon.fill")
        }
        switch invitee?.state {
        case .accepted:
            return (ATHLTHLocalization.choose(
                english: "Accepted", norwegian: "Godtatt"
            ), "checkmark.circle.fill")
        case .declined:
            return (ATHLTHLocalization.choose(
                english: "Declined", norwegian: "Avslått"
            ), "xmark.circle.fill")
        case .withdrawn:
            return (ATHLTHLocalization.choose(
                english: "Withdrawn", norwegian: "Trukket tilbake"
            ), "arrow.uturn.backward")
        case .invited:
            if expired || challenge.status == .completed {
                return (ATHLTHLocalization.choose(
                    english: "Expired", norwegian: "Utløpt"
                ), "clock.badge.xmark")
            }
            return isMine
                ? (ATHLTHLocalization.choose(
                    english: "Waiting for a reply",
                    norwegian: "Venter på svar"
                ), "clock")
                : (ATHLTHLocalization.choose(
                    english: "Awaiting your response",
                    norwegian: "Venter på ditt svar"
                ), "clock")
        case .creator, .none:
            return (ATHLTHLocalization.choose(
                english: "Shared challenge",
                norwegian: "Delt utfordring"
            ), "bolt.fill")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onDetails) {
                HStack(alignment: .top, spacing: 10) {
                    if let challenge {
                        ChallengeCoverArtworkView(
                            sport: challenge.sport,
                            artworkName: challenge.rules.coverArtworkName,
                            remoteURL: challenge.rules.coverImageURL
                        )
                        .frame(width: 58, height: 62)
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                        .overlay {
                            RoundedRectangle(cornerRadius: 11)
                                .stroke(Color.white.opacity(0.84), lineWidth: 0.8)
                        }
                        .accessibilityHidden(true)
                    } else {
                    Image(systemName: challenge?.sport.systemImage ?? "bolt.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.70),
                            in: RoundedRectangle(cornerRadius: 13))
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(ATHLTHLocalization.choose(
                            english: "ATHLTH · CHALLENGE",
                            norwegian: "ATHLTH · UTFORDRING"
                        ))
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.4)
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        Text(challenge?.title ?? fallbackTitle)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .multilineTextAlignment(.leading)
                        Text(challenge.map {
                            $0.sport.title + " · " + $0.rules.scoring.title
                        } ?? fallbackSubtitle ?? "")
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(challenge == nil)

            Label(status.text, systemImage: status.icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(challenge?.status == .cancelled ? Color.red :
                    invitee?.state == .declined ? Color.red :
                    ATHLTHTheme.accentDeep)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.59), in: Capsule())

            if let endsAt = challenge?.rules.endsAt {
                Label(
                    endsAt.formatted(date: .abbreviated, time: .shortened),
                    systemImage: "calendar"
                )
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }

            if isMine,
               challenge?.status != .cancelled,
               challenge?.status != .completed {
                Button(role: .destructive) {
                    confirmCancellation = true
                } label: {
                    HStack {
                        if cancelling { ProgressView().controlSize(.mini) }
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Cancel challenge", norwegian: "Avlys utfordring"
                            ),
                            systemImage: "xmark.circle"
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(cancelling)
            }

            if mayRespond {
                HStack(spacing: 8) {
                    Button(action: onDecline) {
                        Text(ATHLTHLocalization.choose(
                            english: "Decline", norwegian: "Avslå"
                        ))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    Button(action: onAccept) {
                        HStack(spacing: 5) {
                            if responding {
                                ProgressView().controlSize(.mini)
                            }
                            Text(ATHLTHLocalization.choose(
                                english: "Accept", norwegian: "Godta"
                            ))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTheme.accentDeep)
                }
                .disabled(responding)
            }

            Button(action: onDetails) {
                HStack(spacing: 6) {
                    Text(ATHLTHLocalization.choose(
                        english: "View details", norwegian: "Se detaljer"
                    ))
                    Image(systemName: "arrow.up.right")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(ATHLTHTheme.premiumGold)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .disabled(challenge == nil)
        }
        .padding(15)
        .frame(maxWidth: 310, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(LinearGradient(
                    colors: [
                        Color.white.opacity(0.97),
                        ATHLTHTheme.surfaceStone.opacity(0.88),
                        ATHLTHTheme.cardWarm.opacity(0.68)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .stroke(LinearGradient(
                    colors: [
                        Color.white.opacity(0.99),
                        ATHLTHTheme.accent.opacity(0.22),
                        Color.white.opacity(0.70)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ), lineWidth: 1)
        }
        .shadow(color: ATHLTHTheme.accentDeep.opacity(0.08),
                radius: 14, x: 0, y: 6)
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Cancel this challenge for everyone?",
                norwegian: "Avlyse utfordringen for alle?"
            ),
            isPresented: $confirmCancellation,
            titleVisibility: .visible
        ) {
            Button(
                ATHLTHLocalization.choose(
                    english: "Cancel challenge", norwegian: "Avlys utfordring"
                ),
                role: .destructive,
                action: onCancel
            )
            Button(ATHLTHLocalization.choose(
                english: "Keep challenge", norwegian: "Behold utfordringen"
            ), role: .cancel) {}
        }
    }
}

private struct ThreadChallengeTimelineRow: View {
    let challenge: ATHLTHChallenge
    let friend: SocialProfileCard
    let currentUserID: UUID?
    let invitedAt: Date
    let responding: Bool
    let onAccept: () -> Void
    let onDecline: () -> Void
    let onDetails: () -> Void
    let cancelling: Bool
    let onCancel: () -> Void

    private var isMine: Bool { challenge.creatorID == currentUserID }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if !isMine {
                SocialAvatar(profile: friend, size: 32)
            } else {
                Spacer(minLength: 48)
            }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 6) {
                ThreadChallengeInvitationBubble(
                    challenge: challenge,
                    fallbackTitle: challenge.title,
                    fallbackSubtitle: nil,
                    currentUserID: currentUserID,
                    friendUserID: friend.userID,
                    isMine: isMine,
                    responding: responding,
                    onDetails: onDetails,
                    onAccept: onAccept,
                    onDecline: onDecline,
                    cancelling: cancelling,
                    onCancel: onCancel
                )
                Text(invitedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if !isMine { Spacer(minLength: 48) }
        }
    }
}

private struct MessageBubble: View {
    let message: DirectMessageRecord
    let endsMessageGroup: Bool
    let roomPhase: SocialWorkoutExecutionPhase?
    let replyOriginal: DirectMessageRecord?
    let onReaction: (DirectMessageReaction?) -> Void
    let onJumpToReply: (UUID) -> Void
    let renderMemo: ThreadRenderMemo
    let linkedChallenge: ATHLTHChallenge?
    let friend: SocialProfileCard
    let currentUserID: UUID?
    let currentUserProfile: SocialProfileCard
    let onSaveAttachment: () -> Void
    let onPreviewAttachment: () -> Void
    let inviteResponse: PlannedWorkoutInviteResponse?
    let respondingToInvite: Bool
    let onRespondToInvite: (Bool) -> Void
    let onWithdrawInvite: () -> Void
    let agreedWorkout: PlannedSession?
    let lifecycleUpdate: WorkoutInviteLifecycleUpdate?
    let workoutChangeDecision: WorkoutChangeDecision?
    let reviewingWorkoutChange: Bool
    let onProposeWorkoutChange: () -> Void
    let onReviewWorkoutChange: (Bool) -> Void
    let respondingToChallenge: Bool
    let onRespondToChallenge: (ATHLTHChallenge, Bool) -> Void
    let onOpenChallenge: (UUID) -> Void
    let cancellingChallenge: Bool
    let onCancelChallenge: (ATHLTHChallenge) -> Void
    let challengeChangeResponse: ChallengeChangeProposalResponse?
    let respondingToProposal: Bool
    let onReviewProposal: (Bool) -> Void

    private var isPlannedInvitation: Bool {
        message.attachmentKind == .workout && message.shareVersion == 2
    }

    private var isStructuredWorkoutStatus: Bool {
        guard message.attachmentKind == .workout else { return false }
        switch message.shareVersion {
        case 5: return renderMemo.snapshot(message, as: WorkoutChangeDecision.self) != nil
        case 6: return renderMemo.snapshot(message, as: WorkoutInviteLifecycleUpdate.self) != nil
        default: return false
        }
    }

    private var isPlannedInviteResponse: Bool {
        message.attachmentKind == .workout && message.shareVersion == 3
    }

    private var isMine: Bool {
        message.senderID == currentUserID
    }

    private var provenanceText: String {
        if let sourceOwnerID = message.sourceOwnerID {
            if sourceOwnerID == currentUserID {
                return ATHLTHLocalization.choose(
                    english: "Created by you", norwegian: "Opprettet av deg"
                )
            }
            if sourceOwnerID == friend.userID {
                return ATHLTHLocalization.choose(
                    english: "Created by \(friend.resolvedName)",
                    norwegian: "Opprettet av \(friend.resolvedName)"
                )
            }
            return ATHLTHLocalization.choose(
                english: "Original creator preserved",
                norwegian: "Opprinnelig oppretter er bevart"
            )
        }

        return isMine
            ? ATHLTHLocalization.choose(
                english: "Shared by you", norwegian: "Delt av deg"
            )
            : ATHLTHLocalization.choose(
                english: "Shared by \(friend.resolvedName)",
                norwegian: "Delt av \(friend.resolvedName)"
            )
    }

    private enum ChallengeStatusKind {
        case waitingOutgoing
        case waitingIncoming
        case accepted
        case declined
        case withdrawn
        case expired
        case cancelled
    }

    private var challengeStatusKind:
        ChallengeStatusKind? {
        guard
            message.attachmentKind ==
                .challenge,
            message.sourceObjectID != nil,
            let challenge = linkedChallenge
        else {
            return nil
        }

        if challenge.status == .cancelled {
            return .cancelled
        }

        let participantUserID =
            challenge.creatorID ==
                currentUserID
                ? friend.userID
                : currentUserID

        guard
            let participant =
                challenge.participants
                    .first(
                        where: {
                            $0.userID ==
                                participantUserID
                        }
                    )
        else {
            return nil
        }

        switch participant.state {
        case .creator:
            return nil

        case .invited:
            if let endsAt =
                    challenge.rules.endsAt,
               endsAt <= Date() {
                return .expired
            }

            return challenge.creatorID ==
                currentUserID
                ? .waitingOutgoing
                : .waitingIncoming

        case .accepted:
            return .accepted

        case .declined:
            return .declined

        case .withdrawn:
            return .withdrawn
        }
    }

    private var challengeStatusText: String? {
        guard let challengeStatusKind else {
            return nil
        }

        switch challengeStatusKind {
        case .waitingOutgoing:
            return ATHLTHLocalization.choose(
                english: "Sent",
                norwegian: "Sendt"
            )

        case .waitingIncoming:
            return ATHLTHLocalization.choose(
                english: "Waiting for response",
                norwegian: "Venter på svar"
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

        case .withdrawn:
            return ATHLTHLocalization.choose(
                english: "Withdrawn",
                norwegian: "Trukket tilbake"
            )

        case .expired:
            return ATHLTHLocalization.choose(
                english: "Expired",
                norwegian: "Utløpt"
            )

        case .cancelled:
            return ATHLTHLocalization.choose(
                english: "Cancelled",
                norwegian: "Avlyst"
            )
        }
    }

    private var challengeStatusSystemImage: String {
        switch challengeStatusKind {
        case .accepted:
            return "checkmark.circle.fill"
        case .declined:
            return "xmark.circle.fill"
        case .withdrawn:
            return "arrow.uturn.backward.circle.fill"
        case .expired:
            return "clock.badge.xmark"
        case .cancelled:
            return "nosign"
        case .waitingOutgoing,
             .waitingIncoming:
            return "clock.fill"
        case .none:
            return "bolt.fill"
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if !isMine {
                if endsMessageGroup { senderAvatar(friend) }
                else { Color.clear.frame(width: 32, height: 1).accessibilityHidden(true) }
            } else {
                Spacer(minLength: 48)
            }

            VStack(alignment: isMine ? .trailing : .leading, spacing: 6) {
                if message.attachmentKind == .challenge &&
                   message.shareVersion == 2,
                   let proposal = renderMemo.snapshot(message, as: ChallengeChangeProposal.self) {
                    ChallengeProposalCard(
                        proposal: proposal,
                        response: challengeChangeResponse,
                        currentUserID: currentUserID,
                        sending: respondingToProposal,
                        onApprove: { onReviewProposal(true) },
                        onReject: { onReviewProposal(false) }
                    )
                } else if message.attachmentKind == .challenge &&
                          message.shareVersion == 3,
                          let response = renderMemo.snapshot(message, as: ChallengeChangeProposalResponse.self) {
                    ChallengeProposalResponseCard(response: response)
                } else if message.attachmentKind == .challenge {
                    let challengeID = message.sourceObjectID ??
                        renderMemo.snapshot(message, as: ATHLTHChallenge.self)?.id
                    ThreadChallengeInvitationBubble(
                        challenge: linkedChallenge,
                        fallbackTitle: message.attachmentTitle ??
                            ATHLTHLocalization.choose(
                                english: "Challenge", norwegian: "Utfordring"
                            ),
                        fallbackSubtitle: message.attachmentSubtitle,
                        currentUserID: currentUserID,
                        friendUserID: friend.userID,
                        isMine: isMine,
                        responding: respondingToChallenge,
                        onDetails: {
                            if let challengeID { onOpenChallenge(challengeID) }
                        },
                        onAccept: {
                            if let linkedChallenge {
                                onRespondToChallenge(linkedChallenge, true)
                            }
                        },
                        onDecline: {
                            if let linkedChallenge {
                                onRespondToChallenge(linkedChallenge, false)
                            }
                        },
                        cancelling: cancellingChallenge,
                        onCancel: {
                            if let linkedChallenge {
                                onCancelChallenge(linkedChallenge)
                            }
                        }
                    )
                } else if message.attachmentKind == .workout &&
                          message.shareVersion == 4,
                          let proposal = renderMemo.snapshot(message, as: WorkoutChangeProposal.self) {
                    ThreadWorkoutChangeProposalCard(
                        proposal: proposal,
                        decision: workoutChangeDecision,
                        currentUserID: currentUserID,
                        isWorking: reviewingWorkoutChange,
                        onApprove: { onReviewWorkoutChange(true) },
                        onDecline: { onReviewWorkoutChange(false) }
                    )
                } else if message.attachmentKind == .workout &&
                          message.shareVersion == 5,
                          let decision = renderMemo.snapshot(message, as: WorkoutChangeDecision.self) {
                    Label(
                        decision.approved
                            ? ATHLTHLocalization.choose(
                                english: "Workout changes approved",
                                norwegian: "Endringene i økten er godkjent"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Workout changes declined",
                                norwegian: "Endringene i økten er avslått"
                            ),
                        systemImage: decision.approved
                            ? "checkmark.circle.fill" : "xmark.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .padding(14)
                    .background(ATHLTHTheme.cardWarm,
                                in: RoundedRectangle(cornerRadius: 16))
                } else if message.attachmentKind == .workout &&
                           message.shareVersion == 6,
                           let lifecycle = renderMemo.snapshot(message, as: WorkoutInviteLifecycleUpdate.self) {
                    Label(
                        lifecycle.kind == .cancelled
                            ? ATHLTHLocalization.choose(
                                english: "Group workout cancelled",
                                norwegian: "Fellesøkten er avlyst"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Group workout updated",
                                norwegian: "Fellesøkten er oppdatert"
                            ),
                        systemImage: lifecycle.kind == .cancelled
                            ? "xmark.circle.fill" : "calendar.badge.clock"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .padding(14)
                    .athlthTrainTogetherCard(radius: 15)
                } else if isPlannedInvitation,
                          let workout = renderMemo.snapshot(message, as: PlannedSession.self) {
                    ThreadWorkoutInvitationCard(
                        workout: agreedWorkout ?? lifecycleUpdate?.updatedWorkout ?? workout,
                        response: inviteResponse,
                        lifecycleUpdate: lifecycleUpdate,
                        roomPhase: roomPhase,
                        isMine: isMine,
                        isResponding: respondingToInvite,
                        friend: friend,
                        organizerName: isMine
                            ? currentUserProfile.resolvedName : friend.resolvedName,
                        inviteeName: isMine
                            ? friend.resolvedName : currentUserProfile.resolvedName,
                        onAccept: { onRespondToInvite(true) },
                        onDecline: { onRespondToInvite(false) },
                        onWithdraw: onWithdrawInvite,
                        onProposeChanges: onProposeWorkoutChange
                    )
                } else if let attachmentKind = message.attachmentKind {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            Image(systemName: attachmentKind.systemImage)
                                .foregroundStyle(ATHLTHTheme.premiumGold)
                            Text(isPlannedInvitation
                                 ? ATHLTHLocalization.choose(
                                     english: "WORKOUT INVITATION",
                                     norwegian: "TRENINGSINVITASJON"
                                   )
                                 : isPlannedInviteResponse
                                     ? ATHLTHLocalization.choose(
                                         english: "INVITATION RESPONSE",
                                         norwegian: "SVAR PÅ INVITASJON"
                                       )
                                     : attachmentKind.title.uppercased())
                                .font(.caption2.weight(.semibold))
                                .tracking(1)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        }

                        Text(message.attachmentTitle ?? attachmentKind.title)
                            .font(.headline)

                        if let subtitle = message.attachmentSubtitle,
                           !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if let challengeStatusText {
                            Label(
                                challengeStatusText,
                                systemImage:
                                    challengeStatusSystemImage
                            )
                            .font(
                                .caption2
                                    .weight(.semibold)
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .accentDeep
                            )
                            .padding(
                                .horizontal,
                                8
                            )
                            .padding(
                                .vertical,
                                5
                            )
                            .background(
                                ATHLTHTheme
                                    .accentSoft,
                                in: Capsule()
                            )
                        }

                        if isPlannedInvitation {
                            if let meeting = renderMemo.snapshot(message, as: PlannedSession.self)?.meetingPoint {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(meeting.name, systemImage: "mappin.circle.fill")
                                        .font(.caption.weight(.semibold))
                                    Text(meeting.address)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if let url = URL(string: "https://maps.apple.com/?ll=\(meeting.latitude),\(meeting.longitude)") {
                                        Link(
                                            ATHLTHLocalization.choose(
                                                english: "Open in Maps",
                                                norwegian: "Åpne i Kart"
                                            ),
                                            destination: url
                                        )
                                        .font(.caption.weight(.semibold))
                                    }
                                }
                            }

                            if let inviteResponse {
                                Label(
                                    inviteResponse.decision == .accepted
                                        ? ATHLTHLocalization.choose(
                                            english: "Accepted", norwegian: "Godtatt"
                                        )
                                        : ATHLTHLocalization.choose(
                                            english: "Declined", norwegian: "Avslått"
                                        ),
                                    systemImage: inviteResponse.decision == .accepted
                                        ? "checkmark.circle.fill" : "xmark.circle.fill"
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                            } else if isMine {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Waiting for a reply",
                                        norwegian: "Venter på svar"
                                    ),
                                    systemImage: "clock"
                                )
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            } else {
                                HStack(spacing: 9) {
                                    Button(ATHLTHLocalization.choose(
                                        english: "Decline", norwegian: "Avslå"
                                    )) {
                                        onRespondToInvite(false)
                                    }
                                    .buttonStyle(.bordered)
                                    Button(ATHLTHLocalization.choose(
                                        english: "Accept", norwegian: "Godta"
                                    )) {
                                        onRespondToInvite(true)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(ATHLTHTheme.premiumGold)
                                }
                                .disabled(respondingToInvite)
                            }
                        }

                        Text(provenanceText)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)

                        if !isMine && !isPlannedInvitation && !isPlannedInviteResponse {
                            HStack(spacing: 8) {
                                if attachmentKind == .challenge {
                                    Button {
                                        onSaveAttachment()
                                    } label: {
                                        Label("View details", systemImage: "bolt.fill")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.bordered)
                                } else {
                                    Button {
                                        onPreviewAttachment()
                                    } label: {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "View content",
                                                norwegian: "Se innhold"
                                            ),
                                            systemImage: "eye"
                                        )
                                        .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.bordered)
                                    if attachmentKind != .exercise && attachmentKind != .marketplace {
                                        Button {
                                            onSaveAttachment()
                                        } label: {
                                            Label(
                                                ATHLTHLocalization.choose(
                                                    english: "Save copy",
                                                    norwegian: "Lagre kopi"
                                                ),
                                                systemImage: "square.and.arrow.down"
                                            )
                                            .font(.caption.weight(.semibold))
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                            }
                            .tint(ATHLTHTheme.premiumGold)
                        }
                    }
                    .padding(13)
                    .frame(maxWidth: 300, alignment: .leading)
                    .background(
                        ATHLTHPlanDesign.surface,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(ATHLTHTheme.border, lineWidth: 1)
                    }
                }

                // Invitation metadata already lives in the compact card.
                // Keep the message body for push previews, but never duplicate
                // a long invitation as a second chat bubble (also for history).
                if let body = message.body,
                   !body.isEmpty && !isPlannedInvitation && !isPlannedInviteResponse && !isStructuredWorkoutStatus {
                    VStack(alignment: .leading, spacing: 8) {
                        if message.replyTargetID != nil {
                            let label = replyOriginal.map {
                                $0.senderID == currentUserID
                                    ? ATHLTHLocalization.choose(english: "You", norwegian: "Deg")
                                    : friend.resolvedName
                            } ?? ATHLTHLocalization.choose(english: "Original message", norwegian: "Originalmelding")
                            Button {
                                if let original = replyOriginal { onJumpToReply(original.id) }
                            } label: {
                                HStack(spacing: 8) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(isMine ? Color.white.opacity(0.7) : ATHLTHTheme.accentDeep)
                                        .frame(width: 3, height: 32)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(label).font(.caption.weight(.semibold))
                                        Text(replyOriginal.map(ATHLTHDirectMessagePresentationPolicy.replyExcerpt)
                                             ?? ATHLTHLocalization.choose(english: "Not available in loaded history", norwegian: "Ikke tilgjengelig i innlastet historikk"))
                                            .font(.caption).lineLimit(2)
                                    }
                                    if replyOriginal != nil { Image(systemName: "arrowshape.turn.up.left").font(.caption) }
                                }
                                .padding(8)
                                .background(isMine ? Color.white.opacity(0.12) : ATHLTHTheme.accentSoft,
                                            in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain).disabled(replyOriginal == nil)
                        }
                        Text(body).font(.body)
                    }
                        .foregroundStyle(
                            isMine
                                ? Color.white
                                : ATHLTHTheme
                                    .primaryText
                        )
                        .lineSpacing(2)
                        .padding(
                            .horizontal,
                            15
                        )
                        .padding(
                            .vertical,
                            11
                        )
                        .background(
                            isMine ? ATHLTHPlanDesign.outgoingMessage : ATHLTHPlanDesign.surface,
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                        )
                        .overlay {
                            if !isMine {
                                RoundedRectangle(
                                    cornerRadius: 20,
                                    style: .continuous
                                )
                                .stroke(
                                    Color.white
                                        .opacity(0.92),
                                    lineWidth: 0.8
                                )
                            }
                        }

                }

                if message.supportsReactions, let reactions = message.reactions, !reactions.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(DirectMessageReaction.allCases, id: \.self) { reaction in
                            let matching = reactions.filter { $0.emoji == reaction.rawValue }
                            if !matching.isEmpty {
                                let mine = matching.contains { $0.userID == currentUserID }
                                Button { onReaction(reaction) } label: {
                                    HStack(spacing: 3) {
                                        Text(reaction.rawValue).font(.subheadline)
                                        if matching.count > 1 {
                                            Text("\(matching.count)").font(.caption2.weight(.medium))
                                        }
                                    }
                                    .padding(.horizontal, 8).frame(minHeight: 30)
                                    .background(ATHLTHPlanDesign.surface, in: Capsule())
                                    .overlay { Capsule().strokeBorder(mine ? ATHLTHTheme.accentDeep : ATHLTHTheme.border, lineWidth: mine ? 1.4 : 0.8) }
                                }.buttonStyle(.plain)
                                    .accessibilityLabel(reaction.accessibilityTitle + ", \(matching.count)")
                                    .accessibilityAddTraits(mine ? .isSelected : [])
                            }
                        }
                    }
                    .accessibilityIdentifier("athlth-direct-message-reactions")
                }

                if endsMessageGroup {
                HStack(spacing: 4) {
                    Text(message.createdAt.formatted(date: .omitted, time: .shortened))
                    if isMine {
                        if message.readAt != nil {
                            Label(ATHLTHLocalization.choose(english: "Read", norwegian: "Lest"), systemImage: "checkmark.circle.fill")
                        } else {
                            Label(ATHLTHLocalization.choose(english: "Sent", norwegian: "Sendt"), systemImage: "checkmark")
                        }
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                }
            }

            if !isMine {
                Spacer(minLength: 48)
            }
        }
    }

    private func senderAvatar(
        _ profile: SocialProfileCard
    ) -> some View {
        NavigationLink {
            FriendProfileView(
                userID: profile.userID
            )
        } label: {
            SocialAvatar(
                profile: profile,
                size: 32
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "Open sender profile"
        )
    }
}
