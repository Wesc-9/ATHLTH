import MapKit
import SwiftUI

struct CommunityGroupEventDetailView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups:
        CommunityGroupStore
    @EnvironmentObject private var session:
        AppSessionStore

    @StateObject private var advanced =
        CommunityGroupAdvancedStore()

    let group: CommunityGroupRecord
    let event: CommunityGroupEventRecord
    /// The day it was opened from, when the session repeats.
    var occurrence: Date? = nil

    @StateObject private var attendance = ATHLTHClubAttendanceModel()
    @State private var openedAt = Date()
    @State private var copying = false
    @State private var showingEdit = false
    @State private var confirmingEventCancellation = false
    @State private var actionMessage: String?

    private var current:
        CommunityGroupEventRecord {
        advanced.latestEvent ?? event
    }

    private var sessionStart: Date {
        guard current.repeatRule == "weekly" else { return current.startsAt }
        return occurrence ?? ATHLTHClubAttendancePolicy.defaultStart(current, now: openedAt)
    }

    private func refreshAttendance() async {
        await attendance.load(event: event.id, start: sessionStart)
        await attendance.loadResults(event: event.id, start: sessionStart)
    }

    private var canManageContent: Bool {
        groups.canManage(group) ||
        current.creatorID ==
            session.profile.userID ||
        advanced.hosts.contains {
            $0.userID ==
                session.profile.userID
        }
    }

    private var myRSVP: String? {
        advanced.eventRSVPs.first {
            $0.userID ==
                session.profile.userID
        }?.status
    }

    var body: some View {
        ATHLTHLobbyPage(maxWidth: 760) {
            ATHLTHCommunityContextRibbon(kind: .event, groupName: group.name)
            ATHLTHLobbyEventStatusCard(status: current.resolvedStatus == .cancelled ? "cancelled" :
                current.resolvedStatus == .completed ? "completed" :
                current.resolvedStatus == .live ? "live" :
                current.resolvedStatus == .draft ? "draft" : "upcoming",
                registered: advanced.eventRSVPs.filter { $0.status == "going" }.count,
                capacity: current.capacity,
                waiting: advanced.eventRSVPs.filter { $0.status == "waitlist" }.count)
            cover
            titleBlock
            organizerCard
            scheduleCard
            ATHLTHClubAttendanceCard(
                model: attendance, group: group, event: current, start: sessionStart,
                going: advanced.eventRSVPs.filter { $0.status == "going" }.map(\.userID),
                canMark: canManageContent || groups.canStartCompetition(group))
            ATHLTHClubSessionResultsCard(model: attendance, group: group, event: current, start: sessionStart)
            activityCard
            participationCard
            systemActionsCard
            CommunityGroupDiscussionSection(
                store: advanced, group: group, contentType: "event", contentID: current.id
            )
            ATHLTHLobbyMeetingMapCard(name: current.meetingName, latitude: current.meetingLatitude, longitude: current.meetingLongitude)
        }
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Group session", norwegian: "Fellesøkt"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(
                placement: .topBarTrailing
            ) {
                if canManageContent {
                    Menu {
                        if current.status != "cancelled" {
                            Button {
                                showingEdit = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(english: "Change session", norwegian: "Endre fellesøkt"),
                                    systemImage: "pencil"
                                )
                            }
                        }

                        if groups.canCreateGroupContent(group) {
                            Button {
                                copying = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(english: "Copy session", norwegian: "Kopier økten"),
                                    systemImage: "doc.on.doc"
                                )
                            }
                        }
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Manage", norwegian: "Administrer"))
                    }
                }
            }
            if canManageContent && current.resolvedStatus != .cancelled && current.resolvedStatus != .completed {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avlys"), role: .destructive) {
                        confirmingEventCancellation = true
                    }
                    .foregroundStyle(.red).font(.subheadline.weight(.semibold))
                }
            }
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Cancel the event?", norwegian: "Avlyse arrangementet?"),
                            isPresented: $confirmingEventCancellation, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Cancel event", norwegian: "Avlys arrangementet"), role: .destructive) {
                Task {
                    if await advanced.cancelEvent(event: current) {
                        actionMessage = ATHLTHLocalization.choose(english: "Event cancelled.", norwegian: "Arrangementet er avlyst.")
                    }
                }
            }
            Button(ATHLTHLocalization.choose(english: "Keep event", norwegian: "Behold arrangementet"), role: .cancel) {}
        }
        .sheet(isPresented: $showingEdit) {
            CommunityGroupEventEditView(
                group: group,
                event: current,
                existingHostIDs:
                    Set(
                        advanced.hosts.map(\.userID)
                    )
            ) {
                Task {
                    await advanced.loadEvent(
                        groupID: group.id,
                        eventID: current.id
                    )
                    await groups.loadGroupContent(
                        group.id
                    )
                }
            }
        }
        .sheet(isPresented: $copying) {
            CommunityGroupEventCreateView(group: group, copying: current)
        }
        .task(id: "\(sessionStart.timeIntervalSince1970)-\(session.profile.userID)-\(scenePhase == .active)") {
            guard session.signedIn, scenePhase == .active else { return }
            await groups.loadCoachRoles()
            await refreshAttendance()
            // Opened from Home, the members are not there yet.
            if groups.members(in: group.id).count < 2 { await groups.loadGroupContent(group.id) }
            // Others check in while the page is open.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                let end = current.occurrenceEnd(for: sessionStart)
                if ATHLTHClubAttendancePolicy.canCheckIn(start: sessionStart, end: end, now: Date()) {
                    await attendance.load(event: event.id, start: sessionStart)
                }
            }
        }
        .onChange(of: attendance.rows) { _, _ in
            Task { await attendance.loadResults(event: event.id, start: sessionStart) }
        }
        .task(id: "\(event.id)-\(session.profile.userID)-\(scenePhase == .active)") {
            guard session.signedIn, scenePhase == .active else { return }
            await advanced.loadEvent(groupID: group.id, eventID: event.id)
        }
        .refreshable {
            guard session.signedIn else { return }
            await advanced.loadEvent(groupID: group.id, eventID: event.id)
            await refreshAttendance()
        }
        .onChange(of: session.profile.userID) { _, _ in dismiss() }
        .onChange(of: session.signedIn) { _, signedIn in if !signedIn { dismiss() } }
        .alert(
            "ATHLTH",
            isPresented: Binding(
                get: {
                    actionMessage != nil ||
                    advanced.errorMessage != nil
                },
                set: {
                    if !$0 {
                        actionMessage = nil
                        advanced.errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(
                actionMessage ??
                advanced.errorMessage ??
                ""
            )
        }
    }

    @ViewBuilder
    private var cover: some View {
        if current.imageURL != nil {
            ATHLTHArtworkImage(
                reference:
                    current.imageURL,
                fallbackAssetName:
                    "CommunityHero"
            )
            .frame(maxWidth: .infinity)
            .frame(height: 220)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 28,
                    style: .continuous
                )
            )
        } else {
            coverFallback(icon: "calendar")
        }
    }

    private func coverFallback(
        icon: String
    ) -> some View {
        LinearGradient(
            colors: [
                Color.purple.opacity(0.18),
                ATHLTHTheme.cardWarm,
                ATHLTHTheme.canvasTop
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: icon)
                .font(
                    .system(
                        size: 42,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    Color.purple.opacity(0.70)
                )
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
        .clipShape(
            RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
        )
    }

    private var titleBlock: some View {
        ATHLTHPlanSurface {
            HStack(alignment: .top) {
                VStack(
                    alignment: .leading,
                    spacing: 6
                ) {
                    Text(current.title)
                        .font(
                            .system(size: 27, weight: .regular, design: .serif)
                        )

                    if !current.summary.isEmpty {
                        Text(current.summary)
                            .font(.subheadline)
                            .foregroundStyle(
                                .secondary
                            )
                    }
                }

                Spacer()

                contentStatusBadge(
                    current.resolvedStatus
                )
            }
        }
    }

    private var organizerCard: some View {
        ATHLTHPlanSurface {
            Text("Hosted by")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                organizerAvatar

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(organizerName)
                        .font(
                            .headline
                        )

                    Text(
                        current.organizerKind ==
                            .group
                            ? ATHLTHLocalization.choose(english: "Group organizer", norwegian: "Arrangør i gruppen")
                            : ATHLTHLocalization.choose(english: "Event organizer", norwegian: "Arrangør")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.top, 5)

            if !advanced.hosts.isEmpty {
                Divider()
                    .padding(.vertical, 8)

                Text("Co-hosts")
                    .font(
                        .caption.weight(.semibold)
                    )
                    .foregroundStyle(.secondary)

                ScrollView(
                    .horizontal,
                    showsIndicators: false
                ) {
                    HStack(spacing: 10) {
                        ForEach(
                            advanced.hosts
                        ) { host in
                            if let profile =
                                groups.profileCard(
                                    for: host.userID
                                ) {
                                NavigationLink {
                                    FriendProfileView(
                                        userID:
                                            host.userID
                                    )
                                } label: {
                                    VStack(spacing: 4) {
                                        CommunityContentAvatar(
                                            profile:
                                                profile,
                                            size: 38
                                        )
                                        Text(
                                            profile
                                                .usernameLabel
                                                .isEmpty
                                                ? profile
                                                    .resolvedName
                                                : profile
                                                    .usernameLabel
                                        )
                                        .font(.caption2)
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .primaryText
                                        )
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var organizerAvatar: some View {
        if current.organizerKind == .group {
            CommunityGroupIdentityAvatar(
                group: group,
                size: 48
            )
        } else if let userID =
                    current.organizerUserID ??
                    Optional(current.creatorID),
                  let profile =
                    groups.profileCard(
                        for: userID
                    ) {
            NavigationLink {
                FriendProfileView(
                    userID: userID
                )
            } label: {
                CommunityContentAvatar(
                    profile: profile,
                    size: 48
                )
            }
            .buttonStyle(.plain)
        } else {
            Image(
                systemName:
                    "person.crop.circle.fill"
            )
            .font(.system(size: 46))
            .foregroundStyle(.secondary)
        }
    }

    private var organizerName: String {
        if current.organizerKind == .group {
            return group.name
        }

        let id =
            current.organizerUserID ??
            current.creatorID

        return groups.profileCard(
            for: id
        )?.resolvedName ?? "Organizer"
    }

    private var scheduleCard: some View {
        VStack(spacing: 12) {
            ATHLTHLobbyScheduleCard(
                date: sessionStart,
                unscheduledText: ATHLTHLocalization.choose(english: "Not scheduled", norwegian: "Ikke avtalt"),
                place: current.meetingName.isEmpty ? ATHLTHLocalization.choose(english: "No meeting point", norwegian: "Ingen oppmøteplass") : current.meetingName,
                workoutTitle: current.title,
                informationTitle: ATHLTHLocalization.choose(english: "Event information", norwegian: "Arrangementsinformasjon")
            )
            if current.endsAt != nil || current.repeatRule == "weekly" {
                ATHLTHTrainTogetherSurface {
                    if let endsAt = current.endsAt {
                        infoRow(icon: "clock", title: ATHLTHLocalization.choose(english: "Ends", norwegian: "Slutt"), value: max(endsAt, current.occurrenceEnd(for: sessionStart)).formatted(date: .abbreviated, time: .shortened))
                    }
                    if current.repeatRule == "weekly" {
                        infoRow(icon: "repeat", title: ATHLTHLocalization.choose(english: "Repeats", norwegian: "Gjentas"),
                                value: current.repeatUntil.map { ATHLTHLocalization.choose(english: "Weekly until ", norwegian: "Ukentlig til ") + $0.formatted(date: .abbreviated, time: .omitted) } ?? ATHLTHLocalization.choose(english: "Weekly", norwegian: "Ukentlig"))
                    }
                }
            }
        }
    }

    private var activityCard: some View {
        ATHLTHPlanSurface {
            Text("Activity")
                .font(.headline)

            if let configuration =
                current.activityConfiguration {
                Label(
                    configuration.compactSummary,
                    systemImage:
                        activityIcon(
                            configuration
                                .activityType
                        )
                )
                .font(
                    .subheadline.weight(.semibold)
                )
                .padding(.top, 6)

                activityDetails(
                    configuration
                )
            } else {
                Text(
                    current.activityType
                        .capitalized
                )
                .font(.subheadline)
            }
        }
    }

    private var participationCard: some View {
        ATHLTHPlanSurface {
            HStack {
                VStack(
                    alignment: .leading,
                    spacing: 3
                ) {
                    Text("Attendance")
                        .font(.headline)

                    Text(
                        attendanceSummary
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }

            if current.resolvedStatus !=
                .cancelled &&
                current.resolvedStatus !=
                .completed {
                HStack(spacing: 8) {
                    rsvpButton(.going)
                    rsvpButton(.maybe)
                    rsvpButton(.notGoing)
                }
                .padding(.top, 10)
            }

            if myRSVP == "waitlist" {
                Label(
                    "You're on the waitlist",
                    systemImage: "clock.badge"
                )
                .font(
                    .caption.weight(.semibold)
                )
                .foregroundStyle(.orange)
                .padding(.top, 8)
            }

            if let deadline =
                current.rsvpDeadline {
                Text(
                    ATHLTHLocalization.choose(english: "RSVP by ", norwegian: "Svar innen ") +
                    deadline.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            }

            let going = advanced.eventRSVPs
                .filter { $0.status == "going" }

            if !going.isEmpty {
                Divider()
                    .padding(.vertical, 8)

                ScrollView(
                    .horizontal,
                    showsIndicators: false
                ) {
                    HStack(spacing: -6) {
                        ForEach(
                            going.prefix(10),
                            id: \.userID
                        ) { rsvp in
                            if let profile =
                                groups.profileCard(
                                    for: rsvp.userID
                                ) {
                                NavigationLink {
                                    FriendProfileView(
                                        userID:
                                            rsvp.userID
                                    )
                                } label: {
                                    CommunityContentAvatar(
                                        profile:
                                            profile,
                                        size: 34
                                    )
                                    .overlay {
                                        Circle()
                                            .stroke(
                                                Color.white,
                                                lineWidth: 2
                                            )
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private var attendanceSummary: String {
        let going = advanced.eventRSVPs
            .filter { $0.status == "going" }
            .count
        let waitlist = advanced.eventRSVPs
            .filter { $0.status == "waitlist" }
            .count

        if let capacity = current.capacity {
            let base =
                "\(going)/\(capacity) going"
            return waitlist > 0
                ? base +
                    " · \(waitlist) waitlisted"
                : base
        }

        return ATHLTHLocalization.choose(english: "\(going) going", norwegian: "\(going) kommer")
    }

    private var systemActionsCard: some View {
        ATHLTHPlanSurface {
            Text("Plan")
                .font(.headline)

            Button {
                Task {
                    do {
                        try await
                            CommunityGroupEventSystemActions
                                .addToCalendar(
                                    event: current,
                                    group: group
                                )
                        actionMessage =
                            ATHLTHLocalization.choose(english: "Added to Calendar.", norwegian: "Lagt til i kalenderen.")
                    } catch {
                        actionMessage =
                            error.localizedDescription
                    }
                }
            } label: {
                Label(
                    "Add to Calendar",
                    systemImage:
                        "calendar.badge.plus"
                )
            }
            .buttonStyle(.bordered)
            .padding(.top, 6)

            Menu {
                reminderButton(
                    "1 day before",
                    minutes: 1_440
                )
                reminderButton(
                    "2 hours before",
                    minutes: 120
                )
                reminderButton(
                    "30 minutes before",
                    minutes: 30
                )
            } label: {
                Label(
                    "Set Reminder",
                    systemImage: "bell.badge"
                )
            }
            .buttonStyle(.bordered)
        }
    }

    private func reminderButton(
        _ title: String,
        minutes: Int
    ) -> some View {
        Button(title) {
            Task {
                do {
                    try await
                        CommunityGroupEventSystemActions
                            .scheduleReminder(
                                event: current,
                                minutesBefore:
                                    minutes
                            )
                    actionMessage =
                        "Reminder set."
                } catch {
                    actionMessage =
                        error.localizedDescription
                }
            }
        }
    }

    private func rsvpButton(
        _ decision: ATHLTHCommunityRSVPDecision
    ) -> some View {
        let status = decision.rawValue
        let selected =
            ATHLTHCommunityRSVPDecision.resolvedStatus(myRSVP) == decision

        return Button {
            Task {
                let resolved =
                    await advanced.setEventRSVP(
                        eventID: current.id,
                        status: status
                    )

                if resolved != nil {
                    await advanced.loadEvent(
                        groupID: group.id,
                        eventID: current.id
                    )
                    await groups.loadGroupContent(
                        group.id
                    )
                }
            }
        } label: {
            Label(decision.localizedTitle, systemImage: decision.symbol)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(
            selected
                ? ATHLTHTheme.accentDeep
                : .secondary
        )
    }

    @ViewBuilder
    private func activityDetails(
        _ configuration:
            CommunityGroupActivityConfiguration
    ) -> some View {
        if let route = configuration.route {
            infoRow(
                icon: "map.fill",
                title: ATHLTHLocalization.choose(english: "Route", norwegian: "Rute"),
                value:
                    String(
                        format:
                            "%@ · %.1f km",
                        route.title,
                        route.distanceKilometers
                    )
            )
        }

        if let workout =
            configuration.runningWorkout {
            infoRow(
                icon: "figure.run.circle",
                title: ATHLTHLocalization.choose(english: "Workout", norwegian: "Økt"),
                value: workout.title
            )
        }

        if let minutes =
            configuration.strengthDurationMinutes {
            infoRow(
                icon: "clock",
                title: ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"),
                value: "\(minutes) min"
            )
        }

        if let exercises =
            configuration.strengthExercises,
           !exercises.isEmpty {
            infoRow(
                icon: "dumbbell.fill",
                title: ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"),
                value:
                    exercises
                        .map(\.name)
                        .joined(
                            separator: ", "
                        )
            )
        }
    }
}

struct CommunityGroupChallengeDetailView: View {
    @EnvironmentObject private var groups:
        CommunityGroupStore
    @EnvironmentObject private var session:
        AppSessionStore

    @StateObject private var advanced =
        CommunityGroupAdvancedStore()

    let group: CommunityGroupRecord
    let challenge: CommunityGroupChallengeRecord

    @State private var showingEdit = false
    @State private var showingManualStrengthResult = false
    @State private var actionMessage: String?

    private var current:
        CommunityGroupChallengeRecord {
        advanced.latestChallenge ?? challenge
    }

    private var canManageContent: Bool {
        groups.canManage(group) ||
        current.creatorID ==
            session.profile.userID ||
        advanced.hosts.contains {
            $0.userID ==
                session.profile.userID
        }
    }

    private var isJoined: Bool {
        advanced.participants.contains {
            $0.userID ==
                session.profile.userID &&
            $0.status == "joined"
        }
    }

    var body: some View {
        ZStack {
            ATHLTHPlanDesign.canvas.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 16) {
                    ATHLTHCommunityContextRibbon(
                        kind: .challenge,
                        groupName: group.name
                    )
                    cover
                    titleBlock
                    organizerCard
                    rulesCard
                    participationCard
                    progressCard
                    leaderboardCard
                    CommunityGroupDiscussionSection(
                        store: advanced,
                        group: group,
                        contentType: "challenge",
                        contentID: current.id
                    )
                }
                .padding()
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Challenge")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(
                placement: .topBarTrailing
            ) {
                if canManageContent {
                    Menu {
                        if ATHLTHCommunityChallengeEditingPolicy.canEdit(
                            status: current.resolvedStatus,
                            startsAt: current.startsAt
                        ) {
                            Button {
                                showingEdit = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Edit Challenge",
                                        norwegian: "Rediger utfordring"
                                    ),
                                    systemImage: "pencil"
                                )
                            }
                        }

                        Button {
                            Task {
                                let result =
                                    await advanced
                                        .duplicateChallenge(
                                            challenge:
                                                current,
                                            hostIDs:
                                                advanced
                                                    .hosts
                                                    .map(\.userID)
                                        )

                                if result != nil {
                                    actionMessage =
                                        ATHLTHLocalization.choose(english: "A draft copy was created.", norwegian: "En kopi ble lagret som utkast.")
                                }
                            }
                        } label: {
                            Label(
                                "Duplicate",
                                systemImage:
                                    "doc.on.doc"
                            )
                        }

                        if current.status !=
                            "cancelled" {
                            Button(
                                "Cancel Challenge",
                                role: .destructive
                            ) {
                                Task {
                                    if await advanced
                                        .cancelChallenge(
                                            challenge:
                                                current
                                        ) {
                                        actionMessage =
                                            "Challenge cancelled."
                                    }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                }
            }
        }
        .sheet(isPresented: $showingEdit) {
            CommunityGroupChallengeEditView(
                group: group,
                challenge: current,
                existingHostIDs:
                    Set(
                        advanced.hosts.map(\.userID)
                    )
            ) {
                Task {
                    await advanced.loadChallenge(
                        groupID: group.id,
                        challengeID:
                            current.id
                    )
                    await groups.loadGroupContent(
                        group.id
                    )
                }
            }
        }
        .sheet(
            isPresented:
                $showingManualStrengthResult
        ) {
            CommunityGroupManualStrengthResultView(
                store: advanced,
                group: group,
                challenge: current
            ) {
                Task {
                    await advanced.loadChallenge(
                        groupID: group.id,
                        challengeID:
                            current.id
                    )
                    await groups.loadGroupContent(
                        group.id
                    )
                }
            }
        }
        .task {
            await advanced.loadChallenge(
                groupID: group.id,
                challengeID: challenge.id
            )
        }
        .alert(
            "ATHLTH",
            isPresented: Binding(
                get: {
                    actionMessage != nil ||
                    advanced.errorMessage != nil
                },
                set: {
                    if !$0 {
                        actionMessage = nil
                        advanced.errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(
                actionMessage ??
                advanced.errorMessage ??
                ""
            )
        }
    }

    @ViewBuilder
    private var cover: some View {
        if current.imageURL != nil {
            ATHLTHArtworkImage(
                reference:
                    current.imageURL,
                fallbackAssetName:
                    "CommunityHero"
            )
            .frame(maxWidth: .infinity)
            .frame(height: 220)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 28,
                    style: .continuous
                )
            )
        } else {
            challengeCoverFallback
        }
    }

    private var challengeCoverFallback:
        some View {
        LinearGradient(
            colors: [
                Color.green.opacity(0.18),
                ATHLTHTheme.cardWarm,
                ATHLTHTheme.canvasTop
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: "bolt.fill")
                .font(
                    .system(
                        size: 42,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    Color.green.opacity(0.70)
                )
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
        .clipShape(
            RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
        )
    }

    private var titleBlock: some View {
        ATHLTHPlanSurface {
            HStack(alignment: .top) {
                VStack(
                    alignment: .leading,
                    spacing: 6
                ) {
                    Text(current.title)
                        .font(
                            .system(size: 27, weight: .regular, design: .serif)
                        )

                    if !current.summary.isEmpty {
                        Text(current.summary)
                            .font(.subheadline)
                            .foregroundStyle(
                                .secondary
                            )
                    }
                }

                Spacer()

                contentStatusBadge(
                    current.resolvedStatus
                )
            }
        }
    }

    private var organizerCard: some View {
        ATHLTHPlanSurface {
            Text("Hosted by")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                if current.organizerKind == .group {
                    CommunityGroupIdentityAvatar(
                        group: group,
                        size: 48
                    )
                } else {
                    let userID =
                        current.organizerUserID ??
                        current.creatorID

                    if let profile =
                        groups.profileCard(
                            for: userID
                        ) {
                        NavigationLink {
                            FriendProfileView(
                                userID: userID
                            )
                        } label: {
                            CommunityContentAvatar(
                                profile:
                                    profile,
                                size: 48
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(challengeOrganizerName)
                        .font(.headline)
                    Text(
                        current.organizerKind ==
                            .group
                            ? ATHLTHLocalization.choose(english: "Group organizer", norwegian: "Arrangør i gruppen")
                            : ATHLTHLocalization.choose(english: "Challenge organizer", norwegian: "Arrangør av utfordringen")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.top, 5)

            if !advanced.hosts.isEmpty {
                Divider()
                    .padding(.vertical, 8)

                Text(
                    ATHLTHLocalization.choose(english: "\(advanced.hosts.count) co-host\(advanced.hosts.count == 1 ? "" : "s")", norwegian: "\(advanced.hosts.count) \(advanced.hosts.count == 1 ? "medarrangør" : "medarrangører")")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var challengeOrganizerName: String {
        if current.organizerKind == .group {
            return group.name
        }

        return groups.profileCard(
            for:
                current.organizerUserID ??
                current.creatorID
        )?.resolvedName ?? "Organizer"
    }

    private var rulesCard: some View {
        ATHLTHPlanSurface {
            Text("Challenge Rules")
                .font(.headline)

            if let configuration =
                current.activityConfiguration {
                infoRow(
                    icon:
                        activityIcon(
                            configuration
                                .activityType
                        ),
                    title: ATHLTHLocalization.choose(english: "Activity", norwegian: "Aktivitet"),
                    value:
                        configuration
                            .compactSummary
                )
            }

            infoRow(
                icon: current.metric.icon,
                title: ATHLTHLocalization.choose(english: "Goal", norwegian: "Mål"),
                value: goalDescription
            )

            infoRow(
                icon: "calendar",
                title: ATHLTHLocalization.choose(english: "Window", norwegian: "Periode"),
                value:
                    current.startsAt.formatted(
                        date: .abbreviated,
                        time: .omitted
                    ) +
                    " – " +
                    current.endsAt.formatted(
                        date: .abbreviated,
                        time: .omitted
                    )
            )

            infoRow(
                icon: "arrow.triangle.2.circlepath",
                title: ATHLTHLocalization.choose(english: "Attempts", norwegian: "Forsøk"),
                value:
                    current.attemptLimit.map {
                        "\($0) maximum"
                    } ?? ATHLTHLocalization.choose(english: "Unlimited", norwegian: "Ubegrenset")
            )

            if current.routeVerificationEnabled {
                infoRow(
                    icon:
                        "checkmark.seal.fill",
                    title:
                        ATHLTHLocalization.choose(english: "Route verification", norwegian: "Rutekontroll"),
                    value:
                        "90% match · \(current.routeToleranceMeters) m tolerance"
                )
            }

            if current.startsAt <= Date() {
                Label(
                    "Core competition rules are locked after start.",
                    systemImage: "lock.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            }
        }
    }

    private var goalDescription: String {
        if current.isGoalPerMember {
            return ATHLTHClubWeeklyGoal.text(current.targetValue, metric: current.metric, perMember: true)
        }
        switch current.metric {
        case .distanceKM:
            return String(
                format:
                    "%.1f km · %@",
                current.targetValue,
                current.scoringMode.title
            )
        case .workouts:
            return String(
                format:
                    ATHLTHLocalization.choose(english: "%.0f workouts · %@", norwegian: "%.0f økter · %@"),
                current.targetValue,
                current.scoringMode.title
            )
        case .activeMinutes:
            return String(
                format:
                    "%.0f min · %@",
                current.targetValue,
                current.scoringMode.title
            )
        case .fastestTime:
            return ATHLTHLocalization.choose(english: "Fastest qualifying time", norwegian: "Raskeste gyldige tid")
        case .strengthVolume:
            return String(
                format:
                    ATHLTHLocalization.choose(english: "%.0f kg total volume · %@", norwegian: "%.0f kg totalt volum · %@"),
                current.targetValue,
                current.scoringMode.title
            )
        case .heaviestWeight:
            return String(
                format:
                    "%.1f kg · %@",
                current.targetValue,
                current.scoringMode.title
            )
        case .strengthReps:
            return String(
                format:
                    "%.0f reps · %@",
                current.targetValue,
                current.scoringMode.title
            )
        }
    }

    private var participationCard: some View {
        ATHLTHPlanSurface {
            HStack {
                VStack(
                    alignment: .leading,
                    spacing: 3
                ) {
                    Text("Participation")
                        .font(.headline)

                    Text(
                        current.challengeKind == "weekly"
                            ? ATHLTHLocalization.choose(english: "Everyone in the club takes part", norwegian: "Alle i klubben er med")
                            : current.joinRequired
                            ? ATHLTHLocalization.choose(english: "\(joinedCount) joined", norwegian: "\(joinedCount) har blitt med")
                            : ATHLTHLocalization.choose(english: "Open participation", norwegian: "Åpen for alle")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if current.isGoalPerMember {
                        Text(ATHLTHLocalization.choose(
                            english: "\(finishers.count) reached the goal",
                            norwegian: "\(finishers.count) har nådd målet"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                }

                Spacer()

                if current.joinRequired &&
                    current.resolvedStatus !=
                        .completed &&
                    current.resolvedStatus !=
                        .cancelled {
                    Button(
                        isJoined
                            ? "Leave"
                            : "Join Challenge"
                    ) {
                        Task {
                            if await advanced
                                .setChallengeParticipation(
                                    challengeID:
                                        current.id,
                                    join: !isJoined
                                ) != nil {
                                await advanced
                                    .loadChallenge(
                                        groupID:
                                            group.id,
                                        challengeID:
                                            current.id
                                    )
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(
                        ATHLTHTheme.accentDeep
                    )
                    .controlSize(.regular)
                    .fontWeight(
                        isJoined
                            ? .regular
                            : .semibold
                    )
                }
            }
        }
    }

    private var finishers: Set<UUID> { current.finishers(advanced.attempts) }

    private var joinedCount: Int {
        advanced.participants
            .filter { $0.status == "joined" }
            .count
    }

    private var progressCard: some View {
        ATHLTHPlanSurface {
            Text("My Progress")
                .font(.headline)

            if let entry = myLeaderboardEntry {
                Text(
                    formatScore(
                        entry.score
                    )
                )
                .font(
                    .system(
                        size: 30,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .padding(.top, 5)

                Text(
                    progressAttemptText(entry)
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                if let limit =
                    current.attemptLimit {
                    ProgressView(
                        value:
                            min(
                                Double(
                                    entry.attemptCount
                                ),
                                Double(limit)
                            ),
                        total:
                            Double(limit)
                    )
                    .padding(.top, 8)
                }
            } else {
                Text(
                    isJoined ||
                    !current.joinRequired
                        ? ATHLTHLocalization.choose(english: "No qualifying attempts yet.", norwegian: "Ingen gyldige forsøk ennå.")
                        : ATHLTHLocalization.choose(english: "Join the challenge to start tracking progress.", norwegian: "Bli med i utfordringen for å følge fremgangen.")
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            }

            if current.isGoalPerMember, isJoined || !current.joinRequired {
                ProgressView(value: min((myLeaderboardEntry?.score ?? 0) / max(current.targetValue, 0.1), 1))
                    .tint(ATHLTHTheme.accentDeep)
                    .padding(.top, 8)
                Text(ATHLTHLocalization.choose(
                    english: "Your goal: ", norwegian: "Målet ditt: ")
                    + ATHLTHClubWeeklyGoal.text(current.targetValue, metric: current.metric))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if supportsManualStrengthResult {
                Button {
                    showingManualStrengthResult = true
                } label: {
                    Label(
                        "Log Manual Result",
                        systemImage: "hand.tap.fill"
                    )
                }
                .buttonStyle(.bordered)
                .padding(.top, 10)
            }
        }
    }

    private var leaderboardCard: some View {
        ATHLTHPlanSurface {
            HStack {
                Text(
                    current.resolvedStatus ==
                        .completed
                        ? "Results"
                        : "Leaderboard"
                )
                .font(.headline)

                Spacer()

                Text(
                    ATHLTHLocalization.choose(english: "\(leaderboard.count) participant\(leaderboard.count == 1 ? "" : "s")", norwegian: "\(leaderboard.count) \(leaderboard.count == 1 ? "deltaker" : "deltakere")")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if leaderboard.isEmpty {
                Text(
                    "No qualifying results yet."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 10)
            } else {
                VStack(spacing: 0) {
                    ForEach(
                        leaderboard.prefix(20)
                    ) { entry in
                        HStack(spacing: 10) {
                            Text("#\(entry.rank)")
                                .font(
                                    .caption
                                        .weight(.bold)
                                )
                                .frame(width: 28)

                            if let profile =
                                groups.profileCard(
                                    for: entry.userID
                                ) {
                                NavigationLink {
                                    FriendProfileView(
                                        userID:
                                            entry
                                                .userID
                                    )
                                } label: {
                                    CommunityContentAvatar(
                                        profile:
                                            profile,
                                        size: 34
                                    )
                                }
                                .buttonStyle(.plain)
                            }

                            VStack(
                                alignment: .leading,
                                spacing: 2
                            ) {
                                Text(
                                    entry.displayName
                                )
                                .font(
                                    .subheadline
                                        .weight(.semibold)
                                )

                                Text(
                                    leaderboardAttemptText(
                                        entry
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(
                                    .secondary
                                )
                            }

                            Spacer()

                            if current.isGoalPerMember, finishers.contains(entry.userID) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(ATHLTHTheme.accentDeep)
                                    .accessibilityLabel(ATHLTHLocalization.choose(
                                        english: "Reached the goal", norwegian: "Nådde målet"))
                            }

                            Text(
                                formatScore(
                                    entry.score
                                )
                            )
                            .font(
                                .subheadline
                                    .weight(.bold)
                            )
                        }
                        .padding(.vertical, 9)

                        if entry.id !=
                            leaderboard
                                .prefix(20)
                                .last?
                                .id {
                            Divider()
                        }
                    }
                }
                .padding(.top, 8)
            }

            let unverified = advanced.attempts
                .filter {
                    $0.verificationStatus ==
                        "unverified"
                }
                .count

            if unverified > 0 {
                Label(
                    ATHLTHLocalization.choose(english: "\(unverified) attempt\(unverified == 1 ? "" : "s") did not pass route verification and are excluded.", norwegian: "\(unverified) \(unverified == 1 ? "forsøk" : "forsøk") besto ikke rutekontrollen og teller ikke med."),
                    systemImage:
                        "exclamationmark.shield"
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 10)
            }
        }
    }

    private var myLeaderboardEntry:
        CommunityGroupLeaderboardEntry? {
        leaderboard.first {
            $0.userID ==
                session.profile.userID
        }
    }

    private var leaderboard:
        [CommunityGroupLeaderboardEntry] {
        let valid = advanced.attempts.filter {
            $0.verificationStatus !=
                "unverified"
        }

        var userIDs = Set(
            valid.map(\.userID)
        )

        if current.joinRequired {
            userIDs.formUnion(
                advanced.participants
                    .filter {
                        $0.status == "joined" ||
                        $0.status == "completed"
                    }
                    .map(\.userID)
            )
        }

        let scored = userIDs.compactMap {
            userID
            -> (
                UUID,
                Double,
                Int,
                Int
            )? in

            let attempts = valid.filter {
                $0.userID == userID
            }

            guard !attempts.isEmpty else {
                return nil
            }

            let score: Double
            switch current.scoringMode {
            case .cumulative:
                score = attempts.reduce(0) {
                    $0 + $1.contribution
                }

            case .bestAttempt:
                if current
                    .prefersLowerLeaderboardScore {
                    score =
                        attempts
                            .map(\.contribution)
                            .min() ?? 0
                } else {
                    score =
                        attempts
                            .map(\.contribution)
                            .max() ?? 0
                }

            case .completeTarget:
                score = min(
                    attempts.reduce(0) {
                        $0 +
                        $1.contribution
                    },
                    current.targetValue
                )
            }

            return (
                userID,
                score,
                attempts.count,
                attempts.filter(\.isManual).count
            )
        }

        let sorted = scored.sorted {
            if current
                .prefersLowerLeaderboardScore {
                return $0.1 < $1.1
            }

            return $0.1 > $1.1
        }

        return sorted.enumerated().map {
            index,
            item in

            let profile =
                groups.profileCard(
                    for: item.0
                )

            return CommunityGroupLeaderboardEntry(
                userID: item.0,
                displayName:
                    profile?.resolvedName ??
                    "Participant",
                username:
                    profile?.username,
                avatarURL:
                    profile?.avatarURL,
                score: item.1,
                attemptCount: item.2,
                manualAttemptCount: item.3,
                rank: index + 1
            )
        }
    }

    private func formatScore(
        _ score: Double
    ) -> String {
        switch current.metric {
        case .distanceKM:
            return String(
                format: "%.1f km",
                score
            )
        case .workouts:
            return String(
                format: "%.0f",
                score
            )
        case .activeMinutes:
            return String(
                format: "%.0f min",
                score
            )
        case .fastestTime:
            let seconds =
                max(
                    Int(score.rounded()),
                    0
                )
            return String(
                format:
                    "%d:%02d",
                seconds / 60,
                seconds % 60
            )
        case .strengthVolume:
            return String(
                format: "%.0f kg",
                score
            )
        case .heaviestWeight:
            return String(
                format: "%.1f kg",
                score
            )
        case .strengthReps:
            return "\(Int(score.rounded())) reps"
        }
    }

    private var supportsManualStrengthResult: Bool {
        guard current
            .activityConfiguration?
            .activityType == "strength",
              current.resolvedStatus == .live,
              !current.joinRequired || isJoined
        else {
            return false
        }

        switch current.metric {
        case .strengthVolume,
             .heaviestWeight,
             .strengthReps:
            return true
        default:
            return false
        }
    }

    private func progressAttemptText(
        _ entry:
            CommunityGroupLeaderboardEntry
    ) -> String {
        let base =
            ATHLTHLocalization.choose(english: "\(entry.attemptCount) attempt\(entry.attemptCount == 1 ? "" : "s")", norwegian: "\(entry.attemptCount) \(entry.attemptCount == 1 ? "forsøk" : "forsøk")")

        guard entry.manualAttemptCount > 0 else {
            return base
        }

        return base +
            " · \(entry.manualAttemptCount) Manual"
    }

    private func leaderboardAttemptText(
        _ entry:
            CommunityGroupLeaderboardEntry
    ) -> String {
        progressAttemptText(entry)
    }
}

struct CommunityGroupDiscussionSection: View {
    @ObservedObject var store:
        CommunityGroupAdvancedStore
    @EnvironmentObject private var groups:
        CommunityGroupStore
    @EnvironmentObject private var session:
        AppSessionStore

    let group: CommunityGroupRecord
    let contentType: String
    let contentID: UUID

    @State private var draft = ""

    var body: some View {
        ATHLTHPlanSurface {
            Text("Discussion")
                .font(.headline)

            if store.comments.isEmpty {
                Text(
                    ATHLTHLocalization.choose(english: "No comments yet. Ask a question or share an update about this \(contentType).", norwegian: "Ingen kommentarer ennå. Still et spørsmål eller del en oppdatering.")
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
            } else {
                VStack(spacing: 12) {
                    ForEach(
                        store.comments
                    ) { comment in
                        commentRow(comment)
                    }
                }
                .padding(.top, 8)
            }

            if !mentionSuggestions.isEmpty {
                ATHLTHMentionSuggestionList(
                    suggestions: mentionSuggestions
                ) { suggestion in
                    draft =
                        ATHLTHMentionSupport.inserting(
                            suggestion,
                            into: draft
                        )
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField(
                    ATHLTHLocalization.choose(english: "Comment", norwegian: "Kommentar"),
                    text: $draft,
                    axis: .vertical
                )
                .lineLimit(1...4)
                .submitLabel(.send)
                .onSubmit {
                    submit()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    Color(
                        .secondarySystemGroupedBackground
                    ),
                    in: RoundedRectangle(
                        cornerRadius: 15
                    )
                )

                Button {
                    submit()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(
                            .system(
                                size: 14,
                                weight: .bold
                            )
                        )
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(
                            ATHLTHTheme.accentDeep,
                            in: Circle()
                        )
                }
                .disabled(
                    draft
                        .trimmingCharacters(
                            in:
                                .whitespacesAndNewlines
                        )
                        .isEmpty
                )
            }
            .padding(.top, 10)
        }
    }

    private func commentRow(
        _ comment:
            CommunityGroupContentCommentRecord
    ) -> some View {
        HStack(
            alignment: .top,
            spacing: 10
        ) {
            if let profile =
                groups.profileCard(
                    for: comment.authorID
                ) {
                NavigationLink {
                    FriendProfileView(
                        userID:
                            comment.authorID
                    )
                } label: {
                    CommunityContentAvatar(
                        profile: profile,
                        size: 32
                    )
                }
                .buttonStyle(.plain)
            }

            VStack(
                alignment: .leading,
                spacing: 3
            ) {
                Text(
                    groups.profileCard(
                        for:
                            comment.authorID
                    )?.usernameLabel
                        .nonEmpty ??
                    groups.profileCard(
                        for:
                            comment.authorID
                    )?.resolvedName ??
                    ATHLTHLocalization.choose(english: "Member", norwegian: "Medlem")
                )
                .font(
                    .caption.weight(.semibold)
                )

                Text(comment.body)
                    .font(.subheadline)

                Text(
                    comment.createdAt.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
                )
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }

            Spacer()

            if comment.authorID ==
                session.profile.userID ||
                groups.canManage(group) {
                Menu {
                    Button(
                        "Delete",
                        role: .destructive
                    ) {
                        Task {
                            _ = await store
                                .deleteComment(
                                    contentType:
                                        contentType,
                                    contentID:
                                        contentID,
                                    commentID:
                                        comment.id
                                )
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var mentionSuggestions:
        [ATHLTHMentionSuggestion] {
        ATHLTHMentionSupport.suggestions(
            in: draft,
            candidates:
                groups.mentionCandidates(
                    in: group.id
                ).filter {
                    $0.userID !=
                        session.profile.userID
                }
        )
    }

    private func submit() {
        let body = draft
        draft = ""

        Task {
            let sent =
                await store.postComment(
                    groupID: group.id,
                    contentType: contentType,
                    contentID: contentID,
                    body: body
                )

            if !sent {
                draft = body
            }
        }
    }
}

struct CommunityContentAvatar: View {
    let profile: SocialProfileCard
    let size: CGFloat

    var body: some View {
        CommunityGroupProfileAvatar(profile: profile, size: size)
    }
}

struct CommunityGroupIdentityAvatar: View {
    let group: CommunityGroupRecord
    let size: CGFloat

    var body: some View {
        Group {
            if let value = group.imageURL,
               let url = URL(string: value) {
                ATHLTHStorageImage(url: url, maxPixelSize: Int(size * 3)) {
                    phase in

                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(
            RoundedRectangle(
                cornerRadius:
                    size * 0.28,
                style: .continuous
            )
        )
    }

    private var fallback: some View {
        Image(systemName: "person.3.fill")
            .font(
                .system(
                    size: size * 0.36,
                    weight: .semibold
                )
            )
            .foregroundStyle(.indigo)
            .frame(
                width: size,
                height: size
            )
            .background(
                Color.indigo.opacity(0.10),
                in: RoundedRectangle(
                    cornerRadius:
                        size * 0.28,
                    style: .continuous
                )
            )
    }
}

@ViewBuilder
private func contentStatusBadge(
    _ status: CommunityGroupContentStatus
) -> some View {
    Text(status.title)
        .font(.caption2.weight(.bold))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            statusTint(status)
                .opacity(0.12),
            in: Capsule()
        )
        .foregroundStyle(
            statusTint(status)
        )
}

private func statusTint(
    _ status: CommunityGroupContentStatus
) -> Color {
    switch status {
    case .draft:
        return .secondary
    case .upcoming:
        return .blue
    case .live:
        return .green
    case .completed:
        return .indigo
    case .cancelled:
        return .red
    }
}

private func infoRow(
    icon: String,
    title: String,
    value: String
) -> some View {
    HStack(alignment: .top, spacing: 10) {
        Image(systemName: icon)
            .foregroundStyle(
                ATHLTHTheme.accentDeep
            )
            .frame(width: 24)

        VStack(
            alignment: .leading,
            spacing: 1
        ) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
        }

        Spacer()
    }
    .padding(.top, 8)
}

private func activityIcon(
    _ activity: String
) -> String {
    switch activity {
    case "running":
        return "figure.run"
    case "walking":
        return "figure.walk"
    case "cycling":
        return "figure.outdoor.cycle"
    case "strength":
        return "dumbbell.fill"
    default:
        return "figure.mixed.cardio"
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
