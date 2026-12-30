import CoreLocation
import MapKit
import SwiftUI

struct TrainTogetherPostDetailView:
    View
{
    @Environment(\.dismiss)
    private var dismiss

    @EnvironmentObject private var marketplace:
        TrainTogetherMarketplaceStore
    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var social:
        SocialStore

    let postID: UUID

    @State private var showingRequest =
        false
    @State private var showingLaunch =
        false
    @State private var confirmingCancel =
        false
    @State private var showingReport =
        false
    @State private var confirmingBlock =
        false
    @State private var stopRepeatingFailed = false

    private var post:
        TrainTogetherPost? {
        marketplace.posts.first {
            $0.id == postID
        }
    }

    private var currentRequest:
        TrainTogetherRequest? {
        guard let post else {
            return nil
        }

        return marketplace.request(
            for: post.id,
            userID:
                session.profile.userID
        )
    }

    private var workoutInvite:
        SocialWorkoutInviteDisplay? {
        guard
            let sessionID =
                post?
                    .socialWorkoutSessionID
        else {
            return nil
        }

        return social
            .workoutInvites
            .first {
                $0.session.id ==
                    sessionID
            }
    }

    var body: some View {
        Group {
            if let post {
                ScrollView {
                    VStack(spacing: 16) {
                        ATHLTHCommunityContextRibbon(
                            kind: .trainTogether,
                            groupName: post.creatorDisplayName
                        )
                        detailHero(post)
                        TrainTogetherParticipationSection(post: post) {
                            showingRequest = true
                        }
                        workoutCard(post)

                        if post.creatorID ==
                            session.profile.userID {
                            creatorControls(post)
                        } else {
                            guestControls(post)
                        }

                        if shouldShowMeetup,
                           let meetup =
                            marketplace
                                .meetups[
                                    post.id
                                ] {
                            meetupCard(meetup)
                        }

                        if post.creatorID == session.profile.userID ||
                            currentRequest?.state == .accepted {
                            TrainTogetherCircleView(
                                post: post,
                                isHost: post.creatorID ==
                                    session.profile.userID
                            )
                        }
                    }
                    .padding(16)
                    .padding(.bottom, 28)
                    .frame(maxWidth: ATHLTHPlanDesign.maxContentWidth)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(
                        english:
                            "Workout unavailable",
                        norwegian:
                            "Økten er ikke tilgjengelig"
                    ),
                    systemImage:
                        "calendar.badge.exclamationmark"
                )
            }
        }
        .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
        .navigationTitle(
            ATHLTHLocalization.choose(
                english: "Train Together", norwegian: "Tren sammen"
            )
        )
        .navigationBarTitleDisplayMode(
            .inline
        )
        .toolbar {
            if let post,
               post.creatorID !=
                session.profile.userID {
                ToolbarItem(
                    placement:
                        .topBarTrailing
                ) {
                    Menu {
                        Button {
                            showingReport = true
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Report",
                                    norwegian: "Rapporter"
                                ),
                                systemImage:
                                    "exclamationmark.bubble"
                            )
                        }

                        Button(
                            role: .destructive
                        ) {
                            confirmingBlock =
                                true
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Block athlete",
                                    norwegian: "Blokker utøver"
                                ),
                                systemImage:
                                    "hand.raised.fill"
                            )
                        }
                    } label: {
                        Image(
                            systemName:
                                "ellipsis.circle"
                        )
                    }
                }
            }
        }
        .task(id: postID) {
            await marketplace.refresh()

            if shouldShowMeetup {
                await marketplace
                    .loadMeetup(
                        postID: postID
                    )
            }

            await social.refresh()
        }
        .sheet(
            isPresented:
                $showingRequest
        ) {
            if let post {
                TrainTogetherJoinRequestSheet(
                    post: post
                )
                .environmentObject(
                    marketplace
                )
            }
        }
        .sheet(
            isPresented:
                $showingLaunch
        ) {
            if let workoutInvite {
                WorkoutInviteLaunchSheet(
                    invite:
                        workoutInvite
                )
            }
        }
        .sheet(
            isPresented:
                $showingReport
        ) {
            if let post {
                TrainTogetherReportSheet(
                    userID:
                        post.creatorID
                )
            }
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Couldn't stop the weekly repeat. The workout was not cancelled.",
                norwegian: "Kunne ikke stoppe gjentakelsen. Økten ble ikke avlyst."
            ),
            isPresented: $stopRepeatingFailed
        ) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english:
                    "Cancel this Train Together workout?",
                norwegian:
                    "Avlyse denne Train Together-økten?"
            ),
            isPresented:
                $confirmingCancel,
            titleVisibility:
                .visible
        ) {
            if post?.repeatWeekly == true {
                Button(
                    ATHLTHLocalization.choose(
                        english: "Cancel only this week",
                        norwegian: "Avlys bare denne uken"
                    ),
                    role: .destructive
                ) {
                    cancelPost(stoppingSeries: false)
                }
                Button(
                    ATHLTHLocalization.choose(
                        english: "Cancel and stop repeating",
                        norwegian: "Avlys og stopp gjentakelsen"
                    ),
                    role: .destructive
                ) {
                    cancelPost(stoppingSeries: true)
                }
            } else {
                Button(
                    ATHLTHLocalization.choose(
                        english:
                            "Cancel workout",
                        norwegian:
                            "Avlys økt"
                    ),
                    role: .destructive
                ) {
                    cancelPost(stoppingSeries: false)
                }
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english:
                    "Block this athlete?",
                norwegian:
                    "Blokkere denne utøveren?"
            ),
            isPresented:
                $confirmingBlock,
            titleVisibility:
                .visible
        ) {
            Button(
                ATHLTHLocalization.choose(
                    english: "Block",
                    norwegian: "Blokker"
                ),
                role: .destructive
            ) {
                if let post {
                    Task {
                        if await social
                            .block(
                                post.creatorID
                            ) {
                            await marketplace
                                .refresh()
                            dismiss()
                        }
                    }
                }
            }
        } message: {
            Text(
                ATHLTHLocalization.choose(
                    english:
                        "Their open Train Together workouts will no longer appear for you.",
                    norwegian:
                        "Åpne Train Together-økter fra brukeren vil ikke lenger vises for deg."
                )
            )
        }
    }

    private func cancelPost(stoppingSeries: Bool) {
        Task {
            if stoppingSeries {
                // Stop first, so a failure never leaves a series nobody can reach.
                guard await TrainTogetherSocialHubStore().stopRepeating(postID: postID) else {
                    stopRepeatingFailed = true
                    return
                }
            }
            _ = await marketplace.cancel(postID: postID)
            await social.refresh()
        }
    }

    private func detailHero(
        _ post: TrainTogetherPost
    ) -> some View {
        ATHLTHTrainTogetherSurface {
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                HStack(spacing: 12) {
                    NavigationLink {
                        FriendProfileView(
                            userID:
                                post.creatorID
                        )
                    } label: {
                        SocialAvatar(
                            profile:
                                post.creatorCard,
                            size: 54
                        )
                    }
                    .buttonStyle(.plain)

                    VStack(
                        alignment: .leading,
                        spacing: 3
                    ) {
                        Text(
                            post.creatorDisplayName
                        )
                        .font(
                            .headline
                        )

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "is looking for someone to train with",
                                norwegian:
                                    "ønsker noen å trene med"
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                    }

                    Spacer()
                }

                TrainTogetherTypeTag(type: post.activityType)

                Text(post.title)
                    .font(
                        .title2
                            .weight(.bold)
                    )

                HStack(spacing: 8) {
                    detailChip(
                        post.scheduledStart
                            .formatted(
                                date:
                                    .abbreviated,
                                time:
                                    .shortened
                            ),
                        icon:
                            "calendar"
                    )

                    detailChip(
                        post.broadArea,
                        icon:
                            "mappin.and.ellipse"
                    )
                }

                HStack(spacing: 8) {
                    detailChip(
                        levelTitle(
                            post.level
                        ),
                        icon:
                            "gauge.with.dots.needle.50percent"
                    )

                    detailChip(
                        ATHLTHLocalization.format(
                            english:
                                "%d spot(s) left",
                            norwegian:
                                "%d plass(er) ledig",
                            post.spotsLeft
                        ),
                        icon:
                            "person.2"
                    )
                }

                HStack(spacing: 8) {
                    detailChip(
                        post
                            .resolvedParticipationMode
                            .title,
                        icon:
                            post
                                .resolvedParticipationMode
                                .systemImage
                    )

                    detailChip(
                        post
                            .resolvedJoinPolicy
                            .title,
                        icon:
                            post
                                .resolvedJoinPolicy ==
                                .open
                                ? "door.left.hand.open"
                                : "hand.raised.fill"
                    )
                }
            }
        }
    }

    private func workoutCard(
        _ post: TrainTogetherPost
    ) -> some View {
        ATHLTHTrainTogetherSurface {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "The workout",
                        norwegian:
                            "Økten"
                    ),
                    systemImage:
                        post.activityType
                            .symbol
                )
                .font(
                    .headline
                )

                if let workout =
                        post.workoutPayload?
                            .workout {
                    Text(workout.title)
                        .font(
                            .title3
                                .weight(.bold)
                        )

                    HStack(spacing: 12) {
                        if let duration =
                                workout
                                    .durationMinutes {
                            Label(
                                "\(duration) min",
                                systemImage:
                                    "clock"
                            )
                        }

                        if let distance =
                                workout
                                    .targetDistanceKilometers {
                            Label(
                                String(
                                    format:
                                        "%.1f km",
                                    distance
                                ),
                                systemImage:
                                    "point.topleft.down.to.point.bottomright.curvepath"
                            )
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )

                    if workout.kind ==
                        .strength,
                       !workout
                        .exercises
                        .isEmpty {
                        Text(
                            ATHLTHLocalization.format(
                                english:
                                    "%d exercises",
                                norwegian:
                                    "%d øvelser",
                                workout
                                    .exercises
                                    .count
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                    }
                } else {
                    Text(
                        post.activityType.title
                    )
                    .font(
                        .title3
                            .weight(.bold)
                    )
                }

                if let note =
                        post.note,
                   !note.isEmpty {
                    Divider()
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                }
            }
        }
    }

    private func creatorControls(
        _ post: TrainTogetherPost
    ) -> some View {
        VStack(spacing: 14) {
            ATHLTHTrainTogetherSurface {
                VStack(
                    alignment: .leading,
                    spacing: 12
                ) {
                    HStack {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Requests",
                                norwegian:
                                    "Forespørsler"
                            )
                        )
                        .font(
                            .headline
                        )

                        Spacer()

                        Text(
                            "\(pendingRequests.count)"
                        )
                        .font(
                            .caption
                                .weight(.bold)
                        )
                        .foregroundStyle(
                            pendingRequests
                                .isEmpty
                                ? .secondary
                                : ATHLTHTheme
                                    .vitality
                        )
                    }

                    if pendingRequests.isEmpty {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "New join requests will appear here.",
                                norwegian:
                                    "Nye forespørsler om å bli med vises her."
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                    } else {
                        ForEach(
                            pendingRequests
                        ) { request in
                            requestRow(
                                request,
                                post: post
                            )
                        }
                    }
                }
            }

            if let sessionID =
                    post
                        .socialWorkoutSessionID {
                NavigationLink {
                    TrainTogetherCreatorLobbyView(
                        sessionID:
                            sessionID
                    )
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Open workout lobby",
                            norwegian:
                                "Åpne øktlobby"
                        ),
                        systemImage:
                            "person.3.sequence.fill"
                    )
                    .font(.headline)
                    .frame(
                        maxWidth:
                            .infinity
                    )
                }
                .buttonStyle(
                    .borderedProminent
                )
                .controlSize(.large)
                .tint(
                    ATHLTHTheme
                        .vitality
                )
            }

            Button(
                role: .destructive
            ) {
                confirmingCancel =
                    true
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "Cancel listing",
                        norwegian:
                            "Avlys oppføring"
                    ),
                    systemImage:
                        "trash"
                )
                .frame(
                    maxWidth:
                        .infinity
                )
            }
            .buttonStyle(.bordered)
        }
    }

    private func guestControls(
        _ post: TrainTogetherPost
    ) -> some View {
        ATHLTHTrainTogetherSurface {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                switch currentRequest?
                    .state {
                case .accepted:
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "You are joining this workout",
                            norwegian:
                                "Du skal være med på denne økten"
                        ),
                        systemImage:
                            "checkmark.circle.fill"
                    )
                    .font(
                        .headline
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .vitality
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "The exact meetup can now be shown. Your own workout copy, device choice and ready status stay personal.",
                            norwegian:
                                "Nøyaktig møtested kan nå vises. Din egen øktkopi, enhetsvalg og ready-status er fortsatt personlig."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )

                    if workoutInvite != nil {
                        Button {
                            showingLaunch =
                                true
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Open Train Together",
                                    norwegian:
                                        "Åpne Train Together"
                                ),
                                systemImage:
                                    "play.circle.fill"
                            )
                            .font(
                                .headline
                            )
                            .frame(
                                maxWidth:
                                    .infinity
                            )
                        }
                        .buttonStyle(
                            .borderedProminent
                        )
                        .tint(
                            ATHLTHTheme
                                .vitality
                        )
                    }

                case .pending:
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Request sent",
                            norwegian:
                                "Forespørsel sendt"
                        ),
                        systemImage:
                            "clock.fill"
                    )
                    .font(
                        .headline
                    )

                    Button(
                        ATHLTHLocalization.choose(
                            english:
                                "Withdraw request",
                            norwegian:
                                "Trekk forespørsel"
                        ),
                        role:
                            .destructive
                    ) {
                        if let request =
                                currentRequest {
                            Task {
                                _ = await marketplace
                                    .withdraw(
                                        requestID:
                                            request.id
                                    )
                            }
                        }
                    }

                case .declined,
                     .withdrawn:
                    Text(
                        post.resolvedJoinPolicy ==
                            .open
                            ? ATHLTHLocalization.choose(
                                english:
                                    "You can join again while the workout still has an open spot.",
                                norwegian:
                                    "Du kan bli med igjen så lenge økten fortsatt har en ledig plass."
                            )
                            : ATHLTHLocalization.choose(
                                english:
                                    "You can send a new request if the workout is still open.",
                                norwegian:
                                    "Du kan sende en ny forespørsel hvis økten fortsatt er åpen."
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )

                    joinControl(post)

                case .none:
                    joinControl(post)
                }
            }
        }
    }

    @ViewBuilder
    private func joinControl(
        _ post: TrainTogetherPost
    ) -> some View {
        if post.resolvedJoinPolicy ==
            .open {
            Button {
                Task {
                    _ = await marketplace
                        .joinOpen(
                            postID:
                                post.id
                        )
                    await social.refresh()
                }
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "Join now",
                        norwegian:
                            "Bli med nå"
                    ),
                    systemImage:
                        "door.left.hand.open"
                )
                .font(.headline)
                .frame(
                    maxWidth:
                        .infinity
                )
            }
            .buttonStyle(
                .borderedProminent
            )
            .controlSize(.large)
            .tint(
                ATHLTHTheme
                    .vitality
            )
            .disabled(
                post.spotsLeft == 0 ||
                post.status != .open ||
                marketplace.isWorking
            )
        } else {
            askButton(post)
        }
    }

    private func askButton(
        _ post: TrainTogetherPost
    ) -> some View {
        Button {
            showingRequest = true
        } label: {
            Label(
                ATHLTHLocalization.choose(
                    english:
                        "Ask to join",
                    norwegian:
                        "Spør om å bli med"
                ),
                systemImage:
                    "hand.raised.fill"
            )
            .font(
                .headline
            )
            .frame(
                maxWidth:
                    .infinity
            )
        }
        .buttonStyle(
            .borderedProminent
        )
        .controlSize(.large)
        .tint(
            ATHLTHTheme
                .vitality
        )
        .disabled(
            post.spotsLeft == 0 ||
            post.status != .open
        )
    }

    private func requestRow(
        _ request:
            TrainTogetherRequest,
        post: TrainTogetherPost
    ) -> some View {
        HStack(spacing: 11) {
            NavigationLink {
                FriendProfileView(
                    userID:
                        request
                            .requesterID
                )
            } label: {
                SocialAvatar(
                    profile:
                        request
                            .requesterCard,
                    size: 44
                )
            }
            .buttonStyle(.plain)

            VStack(
                alignment: .leading,
                spacing: 3
            ) {
                Text(
                    request
                        .requesterDisplayName
                )
                .font(
                    .subheadline
                        .weight(.semibold)
                )

                if let message =
                        request.message,
                   !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                        .lineLimit(2)
                }
            }

            Spacer()

            HStack(spacing: 7) {
                Button {
                    Task {
                        if await marketplace
                            .respond(
                                requestID:
                                    request.id,
                                accept:
                                    false
                            ) {
                            await social
                                .refresh()
                        }
                    }
                } label: {
                    Image(
                        systemName:
                            "xmark"
                    )
                    .frame(
                        width: 32,
                        height: 32
                    )
                }
                .buttonStyle(
                    .bordered
                )
                .tint(.secondary)

                Button {
                    Task {
                        if await marketplace
                            .respond(
                                requestID:
                                    request.id,
                                accept:
                                    true
                            ) {
                            await social
                                .refresh()
                            await marketplace
                                .loadMeetup(
                                    postID:
                                        post.id
                                )
                        }
                    }
                } label: {
                    Image(
                        systemName:
                            "checkmark"
                    )
                    .frame(
                        width: 32,
                        height: 32
                    )
                }
                .buttonStyle(
                    .borderedProminent
                )
                .tint(
                    ATHLTHTheme
                        .vitality
                )
            }
        }
    }

    private func meetupCard(
        _ meetup:
            TrainTogetherMeetup
    ) -> some View {
        ATHLTHTrainTogetherSurface {
            VStack(
                alignment: .leading,
                spacing: 8
            ) {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "Meetup",
                        norwegian:
                            "Møtested"
                    ),
                    systemImage:
                        "mappin.circle.fill"
                )
                .font(
                    .headline
                )

                if let name =
                        meetup.meetingName,
                   !name.isEmpty {
                    Text(name)
                        .font(
                            .subheadline
                                .weight(.semibold)
                        )
                }

                if let address =
                        meetup.meetingAddress,
                   !address.isEmpty {
                    Label(
                        address,
                        systemImage:
                            "map.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )
                }

                if let details =
                        meetup.meetingDetails,
                   !details.isEmpty {
                    Text(details)
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                }

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Only accepted participants can see this information.",
                        norwegian:
                            "Bare godkjente deltakere kan se denne informasjonen."
                    )
                )
                .font(.caption2)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
            }
        }
    }

    private func detailChip(
        _ text: String,
        icon: String
    ) -> some View {
        Label(
            text,
            systemImage: icon
        )
        .font(
            .caption
                .weight(.semibold)
        )
        .foregroundStyle(
            ATHLTHTheme
                .mutedText
        )
        .padding(
            .horizontal,
            10
        )
        .frame(height: 30)
        .background(
            Color.primary
                .opacity(0.04),
            in: Capsule()
        )
        .lineLimit(1)
    }

    private var pendingRequests:
        [TrainTogetherRequest] {
        marketplace
            .incomingRequests(
                for: postID
            )
            .filter {
                $0.state ==
                    .pending
            }
    }

    private var shouldShowMeetup:
        Bool {
        guard let post else {
            return false
        }

        return
            post.creatorID ==
                session.profile.userID ||
            currentRequest?
                .state ==
                .accepted
    }
}

struct TrainTogetherReportSheet:
    View
{
    @Environment(\.dismiss)
    private var dismiss

    @EnvironmentObject private var social:
        SocialStore

    let userID: UUID

    @State private var reason =
        "unsafe"
    @State private var details = ""
    @State private var sending =
        false

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    ATHLTHLocalization.choose(
                        english: "Reason",
                        norwegian: "Årsak"
                    )
                ) {
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Reason",
                            norwegian: "Årsak"
                        ),
                        selection: $reason
                    ) {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Unsafe behaviour",
                                norwegian:
                                    "Utrygg oppførsel"
                            )
                        )
                        .tag("unsafe")

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Harassment",
                                norwegian:
                                    "Trakassering"
                            )
                        )
                        .tag("harassment")

                        Text("Spam")
                            .tag("spam")

                        Text(
                            ATHLTHLocalization.choose(
                                english: "Other",
                                norwegian: "Annet"
                            )
                        )
                        .tag("other")
                    }

                    TextField(
                        ATHLTHLocalization.choose(
                            english:
                                "Details (optional)",
                            norwegian:
                                "Detaljer (valgfritt)"
                        ),
                        text: $details,
                        axis: .vertical
                    )
                    .lineLimit(3...6)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english:
                        "Report athlete",
                    norwegian:
                        "Rapporter utøver"
                )
            )
            .navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                ToolbarItem(
                    placement:
                        .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel",
                            norwegian: "Avbryt"
                        )
                    ) {
                        dismiss()
                    }
                }

                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Send",
                            norwegian: "Send"
                        )
                    ) {
                        sending = true

                        Task {
                            if await social.report(
                                userID,
                                reason: reason,
                                details:
                                    details
                                        .trimmingCharacters(
                                            in:
                                                .whitespacesAndNewlines
                                        )
                                        .isEmpty
                                        ? nil
                                        : details
                            ) {
                                dismiss()
                            }

                            sending = false
                        }
                    }
                    .disabled(sending)
                }
            }
        }
    }
}

struct TrainTogetherJoinRequestSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore

    let post: TrainTogetherPost
    @State private var message = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    ATHLTHTrainTogetherSurface {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "person.badge.plus")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                                .frame(width: 49, height: 49)
                                .background(
                                    ATHLTHTrainTogetherDesign.accentSoft,
                                    in: RoundedRectangle(cornerRadius: 15)
                                )
                            VStack(alignment: .leading, spacing: 6) {
                                Text(post.title)
                                    .font(.system(size: 25, weight: .semibold, design: .serif))
                                    .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(post.broadArea + " · " + post.scheduledStart.formatted(
                                    date: .abbreviated, time: .shortened
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    ATHLTHTrainTogetherSurface {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Message the organizer (optional)",
                                norwegian: "Melding til arrangøren (valgfritt)"
                            ),
                            systemImage: "bubble.left"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)

                        TextField(
                            ATHLTHLocalization.choose(
                                english: "Hi! Can I join?",
                                norwegian: "Hei! Kan jeg bli med?"
                            ),
                            text: $message,
                            axis: .vertical
                        )
                        .lineLimit(3...6)
                        .padding(13)
                        .background(
                            ATHLTHTrainTogetherDesign.accentSoft.opacity(0.35),
                            in: RoundedRectangle(cornerRadius: 15)
                        )
                    }

                    Label(
                        ATHLTHLocalization.choose(
                            english: "Exact meeting details and the shared lobby are available only after the organizer approves you.",
                            norwegian: "Nøyaktig møtested og felles lobby blir først tilgjengelig når arrangøren har godkjent deg."
                        ),
                        systemImage: "lock.shield"
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 7)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Ask to join", norwegian: "Spør om å bli med"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task {
                        if await marketplace.requestToJoin(
                            postID: post.id, message: message
                        ) {
                            dismiss()
                        }
                    }
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Send request", norwegian: "Send forespørsel"
                        ),
                        systemImage: "paperplane.fill"
                    )
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTrainTogetherDesign.accent)
                .disabled(marketplace.isWorking)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.regularMaterial)
            }
        }
    }
}

struct TrainTogetherPostCreateView:
    View
{
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss)
    private var dismiss

    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var marketplace:
        TrainTogetherMarketplaceStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore

    @StateObject private var hub = TrainTogetherSocialHubStore()
    @State private var format: TrainTogetherFormat = .partner
    @State private var visibility: TrainTogetherVisibility = .friends
    @State private var audienceGroupID: UUID?
    @State private var repeatWeekly = false
    @State private var paceGroups: [TrainTogetherPaceGroup] = []
    @State private var selectedInviteeIDs: Set<UUID> = []
    @State private var startIndependently = false
    @State private var isPublishing = false
    @State private var publishWarning: String?
    @State private var publishedSuccessfully = false
    @State private var selectedSourceID:
        UUID?
    /// The universal builder prepares the recipe; this sheet owns invitations.
    @State private var preparedWorkout: PlannedSession?
    /// The type picked at the start; shown to others wherever the workout is.
    @State private var chosenType: ATHLTHPlannedWorkoutType = .custom
    private struct SharedEditorSelection: Identifiable {
        let id = UUID()
        let activity: ATHLTHPlannedWorkoutType
        let source: PlannedSession?
        /// Changing the workout that is already prepared on this page.
        var isEdit = false
    }
    @State private var sharedWorkoutEditor: SharedEditorSelection?
    @State private var queuedSharedWorkoutEditor: SharedEditorSelection?
    @State private var showingPlannedWorkoutPicker = false
    @State private var sharedEditorDate = Date()
    @State private var sharedEditorDraftID = UUID()
    @State private var title = ""
    @State private var kind:
        WorkoutKind = .running
    @State private var scheduledStart =
        Date()
            .addingTimeInterval(
                24 * 60 * 60
            )
    @State private var durationMinutes =
        60
    @State private var distanceText = ""
    @State private var level = "all"
    @State private var broadArea = ""
    @State private var note = ""
    @State private var participationMode:
        SocialWorkoutParticipationMode =
            .physical

    private let onPublished: (() -> Void)?
    /// Someone picked from the ready list; invited right after publishing.
    private let invitee: TrainTogetherInvitee?

    init(
        initialParticipationMode: SocialWorkoutParticipationMode = .physical,
        repeating post: TrainTogetherPost? = nil,
        initialWorkout: PlannedSession? = nil,
        invitee: TrainTogetherInvitee? = nil,
        onPublished: (() -> Void)? = nil
    ) {
        self.onPublished = onPublished
        self.invitee = invitee
        _participationMode = State(
            initialValue: post?.resolvedParticipationMode ??
                initialParticipationMode
        )
        if let post {
            // Prefill public workout parameters, never copy a private
            // meeting location or another participant's personal data.
            _title = State(initialValue: post.title)
            _kind = State(
                initialValue: WorkoutKind(rawValue: post.workoutKind) ?? .running
            )
            _durationMinutes = State(initialValue: post.durationMinutes ?? 60)
            _distanceText = State(
                initialValue: post.distanceKilometers.map {
                    String(format: "%.1f", $0)
                } ?? ""
            )
            _level = State(initialValue: post.level)
            _maxGuests = State(initialValue: post.maxGuests)
            // Older workouts had no format; larger ones count as groups.
            _format = State(initialValue: post.resolvedFormat == .partner && post.maxGuests > 2
                ? .group : post.resolvedFormat)
            _visibility = State(initialValue: post.visibility
                .flatMap(TrainTogetherVisibility.init(rawValue:)) ?? .friends)
            _audienceGroupID = State(initialValue: post.audienceGroupID)
            _paceGroups = State(initialValue: post.paceGroupItems)
            if post.resolvedParticipationMode == .physical {
                _broadArea = State(initialValue: post.broadArea)
            }
        } else if let initialWorkout {
            // Prefill the existing invitation composer from the unsaved
            // workout draft. Never publish it until the user taps Publish.
            _preparedWorkout = State(initialValue: initialWorkout)
            _chosenType = State(initialValue: .from(initialWorkout))
            _title = State(initialValue: initialWorkout.title)
            _kind = State(initialValue: initialWorkout.kind)
            _durationMinutes = State(initialValue: initialWorkout.durationMinutes ?? 0)
            _distanceText = State(initialValue:
                initialWorkout.targetDistanceKilometers.map {
                    String(format: "%g", $0)
                } ?? ""
            )
            _plannedExercises = State(initialValue: initialWorkout.exercises)
            if let planned = initialWorkout.scheduledStart,
               planned > Date().addingTimeInterval(10 * 60) {
                _scheduledStart = State(initialValue: planned)
            }
        }
    }
    @State private var joinPolicy:
        TrainTogetherJoinPolicy =
            .request
    @State private var maxGuests = 1
    @State private var meetingName = ""
    @State private var meetingAddress = ""
    @State private var meetingLatitude:
        Double?
    @State private var meetingLongitude:
        Double?
    @State private var meetingDetails = ""
    @State private var plannedExercises:
        [PlannedExercise] = []
    @State private var showingMeetingSearch =
        false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if preparedWorkout == nil {
                    // Community entry point: no workout exists yet.
                    sourcePage
                } else {
                    ATHLTHSessionDetailsCard(
                        name: $title, scheduledTime: $scheduledStart, type: chosenType,
                        footnote: ATHLTHLocalization.choose(
                            english: "Others see the type, name and time in Train Together.",
                            norwegian: "Andre ser type, navn og tid i Tren sammen."))
                    if let preparedWorkout {
                        preparedWorkoutSummary(preparedWorkout)
                    }
                    socialWorkoutCard
                    TrainTogetherAudienceCard(
                        hub: hub,
                        format: $format,
                        visibility: $visibility,
                        audienceGroupID: $audienceGroupID,
                        repeatWeekly: $repeatWeekly,
                        paceGroups: $paceGroups
                    )
                    participantCard
                    if participationMode == .physical {
                        meetupCard
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 40)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(
            .interactively
        )
        .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if preparedWorkout != nil { publishFooter }
        }
        .navigationTitle(
            ATHLTHLocalization.choose(
                english:
                    "Create Train Together",
                norwegian:
                    "Opprett fellesøkt"
            )
        )
        .navigationBarTitleDisplayMode(
            .inline
        )
        .toolbarBackground(
            .hidden,
            for: .navigationBar
        )
        .toolbar {
            ToolbarItem(
                placement:
                    .cancellationAction
            ) {
                Button(
                    ATHLTHLocalization.choose(
                        english:
                            "Cancel",
                        norwegian:
                            "Avbryt"
                    )
                ) {
                    dismiss()
                }
            }
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Workout published",
                norwegian: "Økten er publisert"
            ),
            isPresented: Binding(
                get: { publishWarning != nil },
                set: { if !$0 { publishWarning = nil } }
            )
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Done", norwegian: "Ferdig"
            )) {
                dismiss()
            }
        } message: {
            Text(publishWarning ?? "")
        }
        .onAppear { normalizeGuestCapacity() }
        .task { await hub.refresh() }
        .onChange(of: format) { _, value in applyFormat(value) }
        .onChange(of: selectedInviteeIDs) { _, _ in normalizeGuestCapacity() }
        .onChange(of: maxGuests) { _, _ in normalizeGuestCapacity() }
        .fullScreenCover(item: $sharedWorkoutEditor.keepingPresentedItemWhenInactive(scenePhase)) { selection in
            sharedWorkoutBuilder(selection)
                .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showingPlannedWorkoutPicker.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            // Present the same full-screen builder as solo planning only
            // after the type/library picker has completely dismissed.
            guard let selection = queuedSharedWorkoutEditor,
                  ATHLTHScratchComposerPresentationPolicy
                    .opensQueuedEditorAfterPickerDismiss(
                        queued: true, pickerIsPresented: showingPlannedWorkoutPicker
                    ) else { return }
            queuedSharedWorkoutEditor = nil
            sharedWorkoutEditor = selection
        }) {
            ATHLTHPlannedWorkoutTypePickerView(
                purpose: .useExisting,
                onCreateNew: nil,
                onSelect: { workout, _ in
                    queueSharedWorkoutEditor(
                        activity: ATHLTHPlannedWorkoutType.from(workout),
                        source: workout
                    )
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(
            isPresented:
                $showingMeetingSearch.keepingPresentedWhenInactive(scenePhase)
        ) {
            NavigationStack {
                TrainTogetherMapPlacePickerView {
                    place in
                    applyMeetingPlace(
                        place
                    )
                    showingMeetingSearch =
                        false
                }
            }
        }
    }

    /// Show the current draft. Changes to invitation settings must not
    /// replace exercises, intervals, route or coaching data.
    private func preparedWorkoutSummary(_ workout: PlannedSession) -> some View {
        ATHLTHSetupSection(title: ATHLTHLocalization.choose(english: "The workout", norwegian: "Økten")) {
            HStack(spacing: 12) {
                Image(systemName: chosenType.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(ATHLTHSetupStyle.champagne)
                    .frame(width: 46, height: 46)
                    .background(ATHLTHSetupStyle.midnightFill,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(chosenType.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    let facts = workoutFacts(workout)
                    if !facts.isEmpty {
                        Text(facts)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                Spacer(minLength: 4)
                Button(ATHLTHLocalization.choose(english: "Edit", norwegian: "Endre")) {
                    sharedEditorDate = scheduledStart
                    sharedWorkoutEditor = SharedEditorSelection(
                        activity: chosenType, source: workout, isEdit: true)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(minWidth: 44, minHeight: 44)
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-shared-workout-edit")
            }
        }
    }

    private func workoutFacts(_ workout: PlannedSession) -> String {
        var parts: [String] = []
        if let duration = workout.durationMinutes, duration > 0 { parts.append("\(duration) min") }
        let stepCount = workout.resolvedWorkoutBlocks.count
        if stepCount > 0 {
            parts.append(stepCount == 1
                ? ATHLTHLocalization.choose(english: "1 step", norwegian: "1 deløkt")
                : ATHLTHLocalization.format(english: "%d steps", norwegian: "%d deløkter", stepCount))
        }
        return parts.joined(separator: " · ")
    }

    /// First choice: what kind of workout, or one that already exists.
    private var sourcePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(ATHLTHLocalization.choose(english: "TRAIN TOGETHER", norwegian: "TREN SAMMEN"))
                    .font(.caption.weight(.semibold))
                    .tracking(1.6)
                    .foregroundStyle(ATHLTHSetupStyle.champagne)
                Text(ATHLTHLocalization.choose(english: "What will you train?", norwegian: "Hva skal dere trene?"))
                    .font(.system(.title, design: .serif).weight(.medium))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(ATHLTHLocalization.choose(
                    english: "Choose a type and build the workout. Time and participants come next.",
                    norwegian: "Velg type og bygg økten. Tid og deltakere kommer etterpå."))
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHSetupStyle.midnightFill,
                        in: RoundedRectangle(cornerRadius: 26, style: .continuous))

            ATHLTHSetupSection(title: ATHLTHLocalization.choose(
                english: "Build a new workout", norwegian: "Bygg en ny økt")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                    ForEach(ATHLTHPlannedWorkoutType.defaultOrder) { type in
                        typeTile(type)
                    }
                }
            }

            Button { openSharedWorkoutPicker() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(ATHLTHSetupStyle.champagne)
                        .frame(width: 46, height: 46)
                        .background(ATHLTHSetupStyle.midnightFill,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(english: "Use a workout you have", norwegian: "Bruk en økt du har"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(ATHLTHLocalization.choose(
                            english: "Choose from the library and adapt it.",
                            norwegian: "Velg fra biblioteket og tilpass den."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .accessibilityHidden(true)
                }
                .padding(16)
                .background { ATHLTHSetupStyle.cardBackground(radius: 24) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-shared-workout-library")
        }
    }

    private func typeTile(_ type: ATHLTHPlannedWorkoutType) -> some View {
        Button {
            sharedEditorDate = scheduledStart
            sharedWorkoutEditor = SharedEditorSelection(activity: type, source: nil)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: type.symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(type.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ATHLTHPlanDesign.accent.opacity(0.24), lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-shared-type-\(type.rawValue)")
    }

    private var publishFooter: some View {
        VStack(spacing: 6) {
            if let hint = publishHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .multilineTextAlignment(.center)
            }
            Button { publish() } label: {
                Text(ATHLTHLocalization.choose(english: "Publish", norwegian: "Publiser"))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHSetupStyle.midnightFill,
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .opacity(publishDisabled ? 0.45 : 1)
            }
            .buttonStyle(.plain)
            .disabled(publishDisabled)
            .accessibilityIdentifier("athlth-shared-workout-publish")
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea(edges: .bottom))
    }

    private var publishDisabled: Bool {
        !canPublish || marketplace.isWorking || isPublishing || publishedSuccessfully
    }

    /// The first thing that is still missing, in the order of the page.
    private var publishHint: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ATHLTHLocalization.choose(english: "Give the workout a name.", norwegian: "Gi økten et navn.")
        }
        if scheduledStart <= Date().addingTimeInterval(10 * 60) {
            return ATHLTHLocalization.choose(english: "Choose a time at least 10 minutes from now.",
                                             norwegian: "Velg et tidspunkt minst 10 minutter frem i tid.")
        }
        if participationMode != .remote,
           broadArea.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
            return ATHLTHLocalization.choose(english: "Choose a meeting point.", norwegian: "Velg et møtested.")
        }
        return nil
    }

    private func openSharedWorkoutPicker() {
        queuedSharedWorkoutEditor = nil
        showingPlannedWorkoutPicker = true
    }

    private func queueSharedWorkoutEditor(
        activity: ATHLTHPlannedWorkoutType,
        source: PlannedSession?
    ) {
        // Import workout content, not the source's calendar placement.
        sharedEditorDate = scheduledStart
        queuedSharedWorkoutEditor = SharedEditorSelection(activity: activity, source: source)
        showingPlannedWorkoutPicker = false
    }

    private func sharedWorkoutBuilder(_ selection: SharedEditorSelection) -> some View {
        let source = selection.source
        let extras = ATHLTHWorkoutPlannerExtras(
            gearIDs: source?.gearIDs,
            spotifyPlaylist: source?.spotifyPlaylist,
            spotifyAutoplayOnStart: source?.spotifyAutoplayOnStart,
            spotifyIntervalTrack: source?.spotifyIntervalTrack,
            audioCoachConfiguration: source?.audioCoachConfiguration,
            routeAlertConfiguration: source?.routeAlertConfiguration,
            ghostTargetDurationSeconds: source?.ghostTargetDurationSeconds,
            ghostUpdates: source?.ghostUpdates,
            intervalGhostConfiguration: source?.resolvedWorkoutBlocks.compactMap(\.intervalGhostConfiguration).first
        )
        return WorkoutTemplateBuilderView(
            initialTitle: source?.title ?? "",
            initialBlocks: source.map { ATHLTHUnifiedWorkout.editorBlocks(from: $0) } ?? [],
            initialRouteID: source?.routeID,
            initialDurationOverrideMinutes: source?.durationMinutes,
            initialExtras: extras,
            draftContext: "train-together-create.\(session.profile.userID.uuidString).\(sharedEditorDraftID.uuidString).\(source?.id.uuidString ?? selection.activity.rawValue)",
            resumeSavedScratchDraft: true,
            sourceTemplateID: source?.id,
            plannedDate: sharedEditorDate,
            initialActivity: selection.activity,
            onScheduledTimeChanged: { sharedEditorDate = $0 },
            onAddStandalone: { edited in
                // This callback only prepares an invitation. Never insert
                // a standalone calendar workout or publish automatically.
                var prepared = edited
                prepared.scheduledStart = sharedEditorDate
                if let source {
                    prepared.notes = source.notes
                    prepared.workoutTemplateID = source.workoutTemplateID
                    prepared.targetAlertConfiguration = source.targetAlertConfiguration
                    prepared.autoPauseEnabled = source.autoPauseEnabled
                    prepared.reminderMinutesBefore = source.reminderMinutesBefore
                    prepared.targetDistanceKilometers = edited.targetDistanceKilometers ?? source.targetDistanceKilometers
                    prepared.targetPaceSecondsPerKilometer = edited.targetPaceSecondsPerKilometer ?? source.targetPaceSecondsPerKilometer
                }
                if !selection.isEdit { selectedSourceID = source?.id }
                chosenType = selection.activity
                applyPreparedWorkout(prepared)
                return true
            },
            saveButtonTitle: ATHLTHLocalization.choose(
                english: "Save and continue", norwegian: "Lagre og fortsett"
            )
        )
    }

    private func normalizeGuestCapacity() {
        let upper = format == .event ? 199 : 15
        maxGuests = min(upper, max(1, max(maxGuests, selectedInviteeIDs.count)))
    }

    private func applyFormat(_ value: TrainTogetherFormat) {
        switch value {
        case .partner: maxGuests = max(1, min(2, selectedInviteeIDs.count))
        case .group: maxGuests = max(5, selectedInviteeIDs.count)
        case .event:
            maxGuests = 40
            joinPolicy = .open
        }
        normalizeGuestCapacity()
    }

    private var capacityRange: ClosedRange<Int> {
        let lower = max(format.guestRange.lowerBound, selectedInviteeIDs.count)
        return lower...max(lower, format.guestRange.upperBound)
    }

    private var socialWorkoutCard: some View {
        ATHLTHSetupSection(title: ATHLTHLocalization.choose(english: "How you train", norwegian: "Gjennomføring")) {
            HStack(spacing: 8) {
                ATHLTHSetupTile(title: ATHLTHLocalization.choose(english: "In person", norwegian: "Fysisk sammen"),
                                subtitle: ATHLTHLocalization.choose(english: "You meet at the same place.", norwegian: "Dere møtes på samme sted."),
                                icon: "person.2.fill", selected: participationMode == .physical) {
                    participationMode = .physical
                }
                ATHLTHSetupTile(title: ATHLTHLocalization.choose(english: "Separately", norwegian: "Hver for dere"),
                                subtitle: ATHLTHLocalization.choose(english: "Same workout, different places.", norwegian: "Samme økt, hvert deres sted."),
                                icon: "network", selected: participationMode == .remote) {
                    participationMode = .remote
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(ATHLTHLocalization.choose(english: "Start", norwegian: "Start"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .padding(.top, 2)
            HStack(spacing: 8) {
                ATHLTHSetupTile(title: ATHLTHLocalization.choose(english: "Together", norwegian: "Samtidig"),
                                subtitle: ATHLTHLocalization.choose(english: "You start a shared countdown.", norwegian: "Du starter felles nedtelling."),
                                icon: "timer", selected: !startIndependently) {
                    startIndependently = false
                }
                ATHLTHSetupTile(title: ATHLTHLocalization.choose(english: "Individually", norwegian: "Individuelt"),
                                subtitle: ATHLTHLocalization.choose(english: "Everyone starts when ready.", norwegian: "Alle starter når de er klare."),
                                icon: "figure.run", selected: startIndependently) {
                    startIndependently = true
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var participantCard: some View {
        ATHLTHSetupSection(title: ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere")) {
            HStack(spacing: 8) {
                ForEach(TrainTogetherJoinPolicy.allCases) { policy in
                    ATHLTHSetupTile(title: policy.title, subtitle: policy.subtitle,
                                    icon: policy == .open ? "person.3.fill" : "person.badge.plus",
                                    selected: joinPolicy == policy) {
                        joinPolicy = policy
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            createDivider
            HStack(spacing: 10) {
                Label(ATHLTHLocalization.choose(english: "Available spots", norwegian: "Ledige plasser"),
                      systemImage: "person.2.fill")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(maxGuests)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Stepper(
                    ATHLTHLocalization.choose(english: "Available spots", norwegian: "Ledige plasser"),
                    value: $maxGuests,
                    in: capacityRange,
                    step: format == .event ? 5 : 1
                )
                .labelsHidden()
                .fixedSize()
                .tint(ATHLTHTrainTogetherDesign.accent)
            }
            .frame(minHeight: 44)
            createDivider
            if let invitee {
                Label(ATHLTHLocalization.format(english: "%@ gets an invitation",
                                                norwegian: "%@ får en invitasjon", invitee.name),
                      systemImage: "paperplane.fill")
                    .font(.subheadline.weight(.semibold))
            }
            WorkoutFriendPicker(
                selectedFriendIDs: $selectedInviteeIDs,
                maximumPartners: maxGuests,
                invitationTitle: ATHLTHLocalization.choose(
                    english: "Invite participants", norwegian: "Inviter deltakere"
                )
            )
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
    }

    private var meetupCard:
        some View {
        ATHLTHSetupSection(title: ATHLTHLocalization.choose(english: "Meeting point", norwegian: "Møtested")) {
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                Text(ATHLTHLocalization.choose(
                    english: "Exact meetup details are shown only to accepted participants.",
                    norwegian: "Nøyaktig møtested vises bare til godkjente deltakere."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Button {
                    showingMeetingSearch =
                        true
                } label: {
                    HStack(spacing: 12) {
                        createIcon(
                            "map.fill"
                        )

                        VStack(
                            alignment: .leading,
                            spacing: 3
                        ) {
                            Text(
                                meetingName
                                    .isEmpty
                                    ? ATHLTHLocalization.choose(
                                        english:
                                            "Choose meeting point",
                                        norwegian:
                                            "Velg møtepunkt"
                                    )
                                    : meetingName
                            )
                            .font(
                                .subheadline
                                    .weight(
                                        .semibold
                                    )
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .primaryText
                            )
                            .lineLimit(1)

                            Text(
                                meetingAddress
                                    .isEmpty
                                    ? ATHLTHLocalization.choose(
                                        english:
                                            "Search addresses and places in Apple Maps",
                                        norwegian:
                                            "Søk etter adresse eller sted i Apple Maps"
                                    )
                                    : meetingAddress
                            )
                            .font(.caption)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                            .lineLimit(2)
                        }

                        Spacer()

                        Image(
                            systemName:
                                "chevron.right"
                        )
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                    }
                }
                .buttonStyle(.plain)

                if !meetingName.isEmpty ||
                    !meetingAddress.isEmpty {
                    Button(
                        role: .destructive
                    ) {
                        clearMeetingPlace()
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english:
                                    "Clear meeting point",
                                norwegian:
                                    "Fjern møtepunkt"
                            ),
                            systemImage:
                                "xmark.circle"
                        )
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                }

                createDivider

                VStack(
                    alignment: .leading,
                    spacing: 8
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Extra directions",
                            norwegian:
                                "Ekstra beskrivelse"
                        )
                    )
                    .font(
                        .caption
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )

                    TextField(
                        ATHLTHLocalization.choose(
                            english:
                                "Entrance, landmark or other useful detail",
                            norwegian:
                                "Inngang, landemerke eller annen nyttig info"
                        ),
                        text:
                            $meetingDetails,
                        axis: .vertical
                    )
                    .lineLimit(2...4)
                    .padding(12)
                    .background(
                        ATHLTHTheme
                            .surfaceSage,
                        in:
                            RoundedRectangle(
                                cornerRadius: 14,
                                style:
                                    .continuous
                            )
                    )
                }
            }
        }
    }

    private func createIcon(
        _ systemImage: String
    ) -> some View {
        Image(
            systemName:
                systemImage
        )
        .font(
            .system(
                size: 14,
                weight: .semibold
            )
        )
        .foregroundStyle(
            ATHLTHTheme
                .accentDeep
        )
        .frame(
            width: 32,
            height: 32
        )
        .background(
            ATHLTHTheme
                .accentSoft,
            in:
                RoundedRectangle(
                    cornerRadius: 10,
                    style: .continuous
                )
        )
    }

    private var createDivider:
        some View {
        Rectangle()
            .fill(
                ATHLTHTheme
                    .divider
            )
            .frame(height: 1)
            .padding(
                .leading,
                44
            )
    }

    private var distanceKilometers:
        Double? {
        let clean =
            distanceText
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )
                .replacingOccurrences(
                    of: ",",
                    with: "."
                )

        guard !clean.isEmpty
        else {
            return nil
        }

        return Double(clean)
    }

    private var distanceIsValid:
        Bool {
        let clean =
            distanceText
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )

        return
            clean.isEmpty ||
            (
                distanceKilometers ??
                0
            ) > 0
    }

    private var canPublish:
        Bool {
        let cleanTitle =
            title
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )
        let cleanArea =
            broadArea
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )

        return
            preparedWorkout != nil &&
            selectedInviteeIDs.count <= maxGuests &&
            maxGuests >= 1 && maxGuests <= (format == .event ? 199 : 15) &&
            (visibility != .club || audienceGroupID != nil) &&
            !cleanTitle.isEmpty &&
            (
                participationMode ==
                    .remote ||
                cleanArea.count >= 2
            ) &&
            scheduledStart >
                Date()
                    .addingTimeInterval(
                        10 * 60
                    ) &&
            (durationMinutes == 0 || durationMinutes >= 10) &&
            distanceIsValid
    }

    private func applyPreparedWorkout(_ workout: PlannedSession) {
        preparedWorkout = workout
        title = workout.title
        kind = normalizedKind(workout.kind)
        if let when = workout.scheduledStart {
            scheduledStart = when
        }
        durationMinutes = workout.durationMinutes ?? 0
        distanceText = workout.targetDistanceKilometers.map {
            String(format: "%g", $0)
        } ?? ""
        plannedExercises = workout.exercises
        note = workout.notes ?? ""
        if let point = workout.meetingPoint {
            meetingName = point.name
            meetingAddress = point.address
            meetingLatitude = point.latitude
            meetingLongitude = point.longitude
            broadArea = point.name
        }
    }

    private func applyMeetingPlace(
        _ place:
            TrainTogetherMapPlace
    ) {
        meetingName =
            place.name
        meetingAddress =
            place.address
        meetingLatitude =
            place.latitude
        meetingLongitude =
            place.longitude

        if !place.broadArea.isEmpty {
            broadArea =
                place.broadArea
        } else {
            broadArea =
                place.name
        }
    }

    private func clearMeetingPlace() {
        meetingName = ""
        meetingAddress = ""
        meetingLatitude = nil
        meetingLongitude = nil
        broadArea = ""
    }

    private var publishedPaceGroups: [TrainTogetherPaceGroup]? {
        guard format == .event, !paceGroups.isEmpty else { return nil }
        return paceGroups.map { group in
            let label = group.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let pace = group.pace.trimmingCharacters(in: .whitespacesAndNewlines)
            return TrainTogetherPaceGroup(
                id: group.id,
                label: String((label.isEmpty ? group.id : label).prefix(30)),
                pace: String(pace.prefix(20))
            )
        }
    }

    private func publish() {
        // Revalidate immediately before creating a post; UI state may have
        // changed while another presentation was active.
        guard canPublish, !marketplace.isWorking,
              !isPublishing, !publishedSuccessfully else { return }
        let postID = UUID()
        let cleanTitle =
            title.trimmingCharacters(
                in:
                    .whitespacesAndNewlines
            )
        let cleanArea =
            participationMode ==
                .remote
                ? ATHLTHLocalization.choose(
                    english: "Online",
                    norwegian: "På avstand"
                )
                : broadArea
                    .trimmingCharacters(
                        in:
                            .whitespacesAndNewlines
                    )
        let resolvedDistance =
            kind == .running ||
            kind == .walking
                ? distanceKilometers
                : nil

        // Never reconstitute a simplified workout here; preserve the full
        // premium planner structure, pace, route, blocks and alerts.
        guard var workout = preparedWorkout else { return }

        workout.title = cleanTitle
        workout.kind = kind
        workout.scheduledStart =
            scheduledStart
        workout.durationMinutes =
            durationMinutes > 0 ? durationMinutes : nil
        workout.targetDistanceKilometers =
            resolvedDistance

        if kind == .strength {
            workout.exercises =
                plannedExercises
        }

        let route =
            workout.routeID.flatMap {
                routeID in
                session.workoutRoutes
                    .first {
                        $0.id ==
                            routeID
                    }
            }

        var payload =
            SocialWorkoutInvitePayload(
                workout: workout,
                route: route,
                routeAlerts:
                    workout
                        .routeAlertConfiguration,
                participationMode:
                    participationMode,
                maxParticipants:
                    min(
                        max(
                            maxGuests + 1,
                            2
                        ),
                        16
                    )
            )

        payload.startIndependently = startIndependently
        payload.activityType = chosenType.rawValue

        let post =
            TrainTogetherPostWrite(
                id: postID,
                creatorID:
                    session
                        .profile
                        .userID,
                creatorDisplayName:
                    session
                        .profile
                        .displayName,
                creatorUsername:
                    session
                        .profile
                        .username
                        .isEmpty
                        ? nil
                        : session
                            .profile
                            .username,
                creatorAvatarURL:
                    session
                        .profile
                        .avatarURL?
                        .absoluteString,
                title: cleanTitle,
                workoutKind:
                    kind.rawValue,
                scheduledStart:
                    scheduledStart,
                durationMinutes:
                    durationMinutes > 0 ? durationMinutes : nil,
                distanceKilometers:
                    resolvedDistance,
                level: level,
                broadArea: cleanArea,
                note:
                    note
                        .trimmingCharacters(
                            in:
                                .whitespacesAndNewlines
                        )
                        .isEmpty
                        ? nil
                        : String(
                            note.prefix(
                                1200
                            )
                        ),
                maxGuests:
                    maxGuests,
                acceptedGuests: 0,
                status: "open",
                participationMode:
                    participationMode
                        .rawValue,
                joinPolicy:
                    joinPolicy
                        .rawValue,
                workoutPayload:
                    payload,
                sourcePlannedSessionID:
                    selectedSourceID,
                visibility: visibility.rawValue,
                audienceGroupID: visibility == .club ? audienceGroupID : nil,
                format: format.rawValue,
                paceGroups: publishedPaceGroups,
                repeatWeekly: repeatWeekly
            )

        let cleanMeeting =
            meetingName
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )
        let cleanAddress =
            meetingAddress
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )
        let cleanDetails =
            meetingDetails
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )

        let meetup =
            participationMode ==
                .physical
                ? TrainTogetherMeetupWrite(
                    postID: postID,
                    creatorID:
                        session
                            .profile
                            .userID,
                    meetingName:
                        cleanMeeting.isEmpty
                            ? nil
                            : String(
                                cleanMeeting
                                    .prefix(160)
                            ),
                    meetingAddress:
                        cleanAddress.isEmpty
                            ? nil
                            : String(
                                cleanAddress
                                    .prefix(400)
                            ),
                    meetingLatitude:
                        meetingLatitude,
                    meetingLongitude:
                        meetingLongitude,
                    meetingDetails:
                        cleanDetails.isEmpty
                            ? nil
                            : String(
                                cleanDetails
                                    .prefix(600)
                            )
                )
                : nil

        guard !isPublishing, !publishedSuccessfully else { return }
        var recipients = social.resolvedQuickTrainPartners(selectedInviteeIDs).map(\.userID)
        if let invitee, !recipients.contains(invitee.id) {
            recipients.append(invitee.id)
        }
        isPublishing = true
        Task { @MainActor in
            let published = await marketplace.publish(post: post, meetup: meetup)
            guard published else {
                isPublishing = false
                return
            }
            publishedSuccessfully = true
            onPublished?()

            var failedInvitations = 0
            for recipientID in recipients {
                // An invitation the athlete can accept or decline. Fall back to
                // a message where the server does not allow one.
                if await hub.sendInvite(postID: postID, recipientID: recipientID, message: nil) {
                    continue
                }
                do {
                    let conversationID = try await messaging.openConversation(with: recipientID)
                    let invitation = ATHLTHLocalization.choose(
                        english: "Train Together invitation: \(cleanTitle), \(scheduledStart.formatted(date: .abbreviated, time: .shortened)). Find this session in Community → Train Together and request to join.",
                        norwegian: "Invitasjon til Tren sammen: \(cleanTitle), \(scheduledStart.formatted(date: .abbreviated, time: .shortened)). Finn økten i Fellesskap → Tren sammen og be om å bli med."
                    )
                    if !(await messaging.send(
                        to: recipientID,
                        conversationID: conversationID,
                        body: invitation
                    )) {
                        failedInvitations += 1
                    }
                } catch {
                    failedInvitations += 1
                }
            }
            isPublishing = false
            if failedInvitations == 0 {
                dismiss()
            } else {
                publishWarning = ATHLTHLocalization.format(
                    english: "The workout was published, but %d invitations could not be sent. Send the remaining invitations through Messages.",
                    norwegian: "Økten er publisert, men %d invitasjoner kunne ikke sendes. Send de resterende invitasjonene via Meldinger.",
                    failedInvitations
                )
            }
        }
    }
}

struct TrainTogetherMapPlace:
    Identifiable,
    Hashable
{
    let id: String
    let name: String
    let address: String
    let broadArea: String
    let latitude: Double
    let longitude: Double
}

struct TrainTogetherMapPlacePickerView:
    View
{
    @Environment(\.dismiss)
    private var dismiss

    let onSelect:
        (TrainTogetherMapPlace) -> Void

    @State private var query = ""
    @State private var results:
        [TrainTogetherMapPlace] = []
    @State private var isSearching =
        false
    @State private var isResolvingMapTap =
        false
    @State private var searchError:
        String?
    @State private var selectedPlace:
        TrainTogetherMapPlace?
    @State private var cameraPosition:
        MapCameraPosition = .automatic

    var body: some View {
        VStack(spacing: 0) {
            mapSection

            if query
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )
                .count >= 2 {
                searchResultsSection
            } else {
                pickerHint
            }
        }
        .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
        .navigationTitle(
            ATHLTHLocalization.choose(
                english:
                    "Meeting point",
                norwegian:
                    "Møtepunkt"
            )
        )
        .navigationBarTitleDisplayMode(
            .inline
        )
        .searchable(
            text: $query,
            placement:
                .navigationBarDrawer(
                    displayMode:
                        .always
                ),
            prompt:
                ATHLTHLocalization.choose(
                    english:
                        "Address or place",
                    norwegian:
                        "Adresse eller sted"
                )
        )
        .task(id: query) {
            await searchMaps()
        }
        .safeAreaInset(edge: .bottom) {
            confirmBar
        }
    }

    private var mapSection:
        some View {
        MapReader { proxy in
            Map(
                position:
                    $cameraPosition,
                interactionModes: [
                    .pan,
                    .zoom,
                    .rotate,
                    .pitch
                ]
            ) {
                if let selectedPlace {
                    Marker(
                        selectedPlace.name,
                        coordinate:
                            CLLocationCoordinate2D(
                                latitude:
                                    selectedPlace
                                        .latitude,
                                longitude:
                                    selectedPlace
                                        .longitude
                            )
                    )
                    .tint(
                        ATHLTHTheme
                            .accentDeep
                    )
                }
            }
            .mapStyle(
                .standard(
                    elevation: .realistic
                )
            )
            .frame(minHeight: 300)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 8) {
                    Image(
                        systemName:
                            "hand.tap.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme
                            .accentDeep
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Tap anywhere on the map, or search above",
                            norwegian:
                                "Trykk hvor som helst i kartet, eller søk over"
                        )
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )
                }
                .padding(.horizontal, 11)
                .frame(height: 36)
                .background(
                    .ultraThinMaterial,
                    in: Capsule()
                )
                .padding(12)
            }
            .overlay {
                if isResolvingMapTap {
                    ProgressView()
                        .padding(14)
                        .background(
                            .ultraThinMaterial,
                            in: Circle()
                        )
                }
            }
            .simultaneousGesture(
                SpatialTapGesture()
                    .onEnded { value in
                        guard let coordinate =
                            proxy.convert(
                                value.location,
                                from: .local
                            )
                        else {
                            return
                        }

                        Task {
                            await chooseCoordinate(
                                coordinate
                            )
                        }
                    }
            )
        }
    }

    @ViewBuilder
    private var searchResultsSection:
        some View {
        if isSearching &&
            results.isEmpty {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .frame(height: 100)
        } else if let searchError,
                  results.isEmpty {
            ContentUnavailableView(
                ATHLTHLocalization.choose(
                    english:
                        "Could not search Maps",
                    norwegian:
                        "Kunne ikke søke i Maps"
                ),
                systemImage:
                    "exclamationmark.triangle",
                description:
                    Text(searchError)
            )
            .frame(maxHeight: 180)
        } else if results.isEmpty {
            ContentUnavailableView(
                ATHLTHLocalization.choose(
                    english:
                        "No places found",
                    norwegian:
                        "Ingen steder funnet"
                ),
                systemImage:
                    "magnifyingglass"
            )
            .frame(maxHeight: 160)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(results) {
                        place in
                        Button {
                            chooseSearchResult(
                                place
                            )
                        } label: {
                            HStack(
                                spacing: 12
                            ) {
                                Image(
                                    systemName:
                                        selectedPlace?.id ==
                                        place.id
                                            ? "mappin.circle.fill"
                                            : "mappin.and.ellipse"
                                )
                                .font(
                                    .system(
                                        size: 17,
                                        weight:
                                            .semibold
                                    )
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .vitality
                                )
                                .frame(
                                    width: 38,
                                    height: 38
                                )
                                .background(
                                    ATHLTHTheme
                                        .vitalitySoft,
                                    in:
                                        RoundedRectangle(
                                            cornerRadius:
                                                12,
                                            style:
                                                .continuous
                                        )
                                )

                                VStack(
                                    alignment:
                                        .leading,
                                    spacing: 3
                                ) {
                                    Text(
                                        place.name
                                    )
                                    .font(
                                        .subheadline
                                            .weight(
                                                .semibold
                                            )
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .primaryText
                                    )
                                    .lineLimit(1)

                                    Text(
                                        place.address
                                    )
                                    .font(.caption)
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .mutedText
                                    )
                                    .lineLimit(2)
                                }

                                Spacer()

                                Image(
                                    systemName:
                                        "chevron.right"
                                )
                                .font(.caption2.bold())
                                .foregroundStyle(
                                    .tertiary
                                )
                            }
                            .padding(14)
                            .athlthTrainTogetherCard(radius: 17, subtle: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .frame(maxHeight: 250)
        }
    }

    private var pickerHint:
        some View {
        VStack(spacing: 7) {
            Image(
                systemName:
                    "magnifyingglass.circle.fill"
            )
            .font(.system(size: 24))
            .foregroundStyle(
                ATHLTHTheme.accentDeep
            )

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "Search for an address, gym or place",
                    norwegian:
                        "Søk etter adresse, treningssenter eller sted"
                )
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(
                ATHLTHTheme.primaryText
            )

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "You can also zoom in and tap the exact point where you want to meet.",
                    norwegian:
                        "Du kan også zoome inn og trykke på det nøyaktige punktet der dere skal møtes."
                )
            )
            .font(.caption)
            .foregroundStyle(
                ATHLTHTheme.mutedText
            )
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity)
        .frame(height: 118)
    }

    private var confirmBar:
        some View {
        VStack(spacing: 8) {
            if let selectedPlace {
                HStack(spacing: 10) {
                    Image(
                        systemName:
                            "mappin.circle.fill"
                    )
                    .foregroundStyle(
                        ATHLTHTheme.vitality
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 1
                    ) {
                        Text(
                            selectedPlace.name
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            ATHLTHTheme.primaryText
                        )
                        .lineLimit(1)

                        Text(
                            selectedPlace.address
                        )
                        .font(.caption2)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                        .lineLimit(1)
                    }

                    Spacer()
                }
            }

            Button {
                guard let selectedPlace
                else {
                    return
                }

                onSelect(selectedPlace)
                dismiss()
            } label: {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Use this meeting point",
                        norwegian:
                            "Bruk dette møtepunktet"
                    )
                )
                .font(
                    .subheadline
                        .weight(.bold)
                )
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    ATHLTHTheme
                        .accentDeep,
                    in:
                        RoundedRectangle(
                            cornerRadius: 15,
                            style:
                                .continuous
                        )
                )
            }
            .buttonStyle(.plain)
            .disabled(selectedPlace == nil)
            .opacity(
                selectedPlace == nil
                    ? 0.40
                    : 1
            )
        }
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 6)
        .background(
            .ultraThinMaterial
        )
    }

    private func chooseSearchResult(
        _ place:
            TrainTogetherMapPlace
    ) {
        selectedPlace = place
        cameraPosition =
            .region(
                MKCoordinateRegion(
                    center:
                        CLLocationCoordinate2D(
                            latitude:
                                place.latitude,
                            longitude:
                                place.longitude
                        ),
                    span:
                        MKCoordinateSpan(
                            latitudeDelta:
                                0.008,
                            longitudeDelta:
                                0.008
                        )
                )
            )
    }

    @MainActor
    private func chooseCoordinate(
        _ coordinate:
            CLLocationCoordinate2D
    ) async {
        isResolvingMapTap = true
        searchError = nil

        let location =
            CLLocation(
                latitude:
                    coordinate.latitude,
                longitude:
                    coordinate.longitude
            )

        do {
            let placemarks =
                try await CLGeocoder()
                    .reverseGeocodeLocation(
                        location
                    )
            let placemark =
                placemarks.first
            let place =
                mapPlace(
                    coordinate:
                        coordinate,
                    placemark:
                        placemark
                )

            selectedPlace = place
            cameraPosition =
                .region(
                    MKCoordinateRegion(
                        center: coordinate,
                        span:
                            MKCoordinateSpan(
                                latitudeDelta:
                                    0.006,
                                longitudeDelta:
                                    0.006
                            )
                    )
                )
        } catch {
            selectedPlace =
                TrainTogetherMapPlace(
                    id:
                        "\(coordinate.latitude)|\(coordinate.longitude)",
                    name:
                        ATHLTHLocalization.choose(
                            english:
                                "Selected meeting point",
                            norwegian:
                                "Valgt møtepunkt"
                        ),
                    address:
                        String(
                            format:
                                "%.5f, %.5f",
                            coordinate.latitude,
                            coordinate.longitude
                        ),
                    broadArea: "",
                    latitude:
                        coordinate.latitude,
                    longitude:
                        coordinate.longitude
                )
        }

        isResolvingMapTap = false
    }

    @MainActor
    private func searchMaps() async {
        let clean =
            query
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )

        guard clean.count >= 2
        else {
            results = []
            isSearching = false
            searchError = nil
            return
        }

        do {
            try await Task.sleep(
                for:
                    .milliseconds(280)
            )
        } catch {
            return
        }

        guard !Task.isCancelled
        else {
            return
        }

        isSearching = true
        searchError = nil

        let request =
            MKLocalSearch.Request()
        request.naturalLanguageQuery =
            clean
        request.resultTypes = [
            .address,
            .pointOfInterest
        ]

        do {
            let response =
                try await MKLocalSearch(
                    request: request
                )
                .start()

            guard !Task.isCancelled
            else {
                return
            }

            results =
                response.mapItems
                    .prefix(20)
                    .map(
                        mapPlace
                    )
            isSearching = false
        } catch {
            guard !Task.isCancelled
            else {
                return
            }

            results = []
            isSearching = false
            searchError =
                error.localizedDescription
        }
    }

    private func mapPlace(
        _ item: MKMapItem
    ) -> TrainTogetherMapPlace {
        let placemark =
            item.placemark

        return mapPlace(
            coordinate:
                placemark.coordinate,
            placemark:
                placemark,
            fallbackName:
                item.name
        )
    }

    private func mapPlace(
        coordinate:
            CLLocationCoordinate2D,
        placemark:
            CLPlacemark?,
        fallbackName:
            String? = nil
    ) -> TrainTogetherMapPlace {
        let street =
            [
                placemark?
                    .subThoroughfare,
                placemark?
                    .thoroughfare
            ]
            .compactMap { $0 }
            .filter {
                !$0.isEmpty
            }
            .joined(separator: " ")
        let city =
            [
                placemark?.postalCode,
                placemark?.locality
            ]
            .compactMap { $0 }
            .filter {
                !$0.isEmpty
            }
            .joined(separator: " ")
        let address =
            [
                street,
                city,
                placemark?
                    .administrativeArea,
                placemark?.country
            ]
            .compactMap { $0 }
            .filter {
                !$0.isEmpty
            }
            .joined(separator: ", ")
        let fallbackAddress =
            String(
                format:
                    "%.5f, %.5f",
                coordinate.latitude,
                coordinate.longitude
            )
        let resolvedAddress =
            address.isEmpty
                ? fallbackAddress
                : address
        let name =
            fallbackName ??
            placemark?.name ??
            (
                street.isEmpty
                    ? ATHLTHLocalization.choose(
                        english:
                            "Selected meeting point",
                        norwegian:
                            "Valgt møtepunkt"
                    )
                    : street
            )
        let broadArea =
            placemark?.locality ??
            placemark?.subAdministrativeArea ??
            placemark?.administrativeArea ??
            ""

        return TrainTogetherMapPlace(
            id:
                "\(coordinate.latitude)|\(coordinate.longitude)|\(name)",
            name: name,
            address:
                resolvedAddress,
            broadArea:
                broadArea,
            latitude:
                coordinate.latitude,
            longitude:
                coordinate.longitude
        )
    }
}

private func normalizedKind(
    _ kind: WorkoutKind
) -> WorkoutKind {
    switch kind {
    case .running:
        return .running
    case .walking:
        return .walking
    case .strength:
        return .strength
    case .mobility,
         .recovery,
         .custom:
        return .custom
    }
}

private func levelTitle(
    _ raw: String
) -> String {
    switch raw {
    case "beginner":
        return ATHLTHLocalization.choose(
            english: "Beginner",
            norwegian: "Nybegynner"
        )
    case "intermediate":
        return ATHLTHLocalization.choose(
            english: "Intermediate",
            norwegian: "Middels"
        )
    case "advanced":
        return ATHLTHLocalization.choose(
            english: "Advanced",
            norwegian: "Avansert"
        )
    default:
        return ATHLTHLocalization.choose(
            english: "All levels",
            norwegian: "Alle nivåer"
        )
    }
}

private func requestStateTitle(
    _ state:
        TrainTogetherRequestState
) -> String {
    switch state {
    case .pending:
        return ATHLTHLocalization.choose(
            english: "Request sent",
            norwegian: "Forespørsel sendt"
        )
    case .accepted:
        return ATHLTHLocalization.choose(
            english: "Accepted",
            norwegian: "Godkjent"
        )
    case .declined:
        return ATHLTHLocalization.choose(
            english: "Declined",
            norwegian: "Avslått"
        )
    case .withdrawn:
        return ATHLTHLocalization.choose(
            english: "Withdrawn",
            norwegian: "Trukket"
        )
    }
}

private func requestStateIcon(
    _ state:
        TrainTogetherRequestState
) -> String {
    switch state {
    case .pending:
        return "clock"
    case .accepted:
        return "checkmark.circle.fill"
    case .declined:
        return "xmark.circle"
    case .withdrawn:
        return "arrow.uturn.backward.circle"
    }
}
