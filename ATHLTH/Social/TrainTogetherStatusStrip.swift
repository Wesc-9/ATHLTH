import SwiftUI
import Supabase

struct SocialWorkoutProgress: Codable, Hashable {
    let completed: Int
    let total: Int
    var fraction: Double { total > 0 ? Double(min(max(completed, 0), total)) / Double(total) : 0 }

    static func counted<ID: Hashable>(planned: [ID], completed: Set<ID>) -> Self? {
        let unique = Set(planned)
        guard !unique.isEmpty else { return nil }
        return Self(completed: unique.intersection(completed).count, total: unique.count)
    }

    static func strength(_ exercises: [SocialWorkoutLiveExerciseSnapshot]) -> Self? {
        guard !exercises.isEmpty else { return nil }
        return Self(completed: exercises.filter { !$0.sets.isEmpty && $0.sets.allSatisfy(\.completed) }.count,
                    total: exercises.count)
    }
}

/// The clear way into the workout chat with the training partner, used both in
/// the lobby and during the workout.
struct TrainTogetherChatRow: View {
    let name: String
    let profile: SocialProfileCard?
    var preview: String? = nil
    var unread = 0
    let action: () -> Void

    private var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let profile {
                    SocialAvatar(profile: profile, size: 36)
                } else {
                    Text(String(name.prefix(1)).uppercased()).font(.headline)
                        .frame(width: 36, height: 36)
                        .background(ATHLTHTrainTogetherDesign.surface, in: Circle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(english: "Chat with \(firstName)", norwegian: "Chat med \(firstName)"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    Text(preview ?? ATHLTHLocalization.choose(english: "Only the two of you see it", norwegian: "Bare dere to ser den"))
                        .font(.caption)
                        .foregroundStyle(preview == nil ? Color.secondary : ATHLTHTrainTogetherDesign.ink)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if unread > 0 {
                    Text(unread > 99 ? "99+" : String(unread))
                        .font(.caption2.bold().monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.red, in: Capsule())
                }
                Image(systemName: "bubble.left.fill").foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-train-together-chat")
    }
}

/// Unread messages in the workout chat, for recordings without a shared room.
enum SocialWorkoutChatUnread {
    private struct Row: Decodable {
        let body: String?
        let createdAt: Date
        enum CodingKeys: String, CodingKey {
            case body
            case createdAt = "created_at"
        }
    }

    @MainActor static func load(sessionID: UUID, viewer: UUID) async -> (count: Int, latest: String?)? {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == viewer else { return nil }
        let cursor = ATHLTHLobbyReadCursor.lastRead(room: sessionID, viewer: viewer, competition: false)
        guard let rows: [Row] = try? await client.from("social_workout_messages")
            .select("body,created_at")
            .eq("session_id", value: sessionID)
            .neq("sender_id", value: viewer)
            .in("kind", values: ["text", "reaction"])
            .gt("created_at", value: ISO8601DateFormatter().string(from: cursor))
            .order("created_at", ascending: false).limit(100).execute().value,
            !Task.isCancelled, client.auth.currentUser?.id == viewer else { return nil }
        // Read the cursor again: the chat may have been opened meanwhile.
        let latestCursor = ATHLTHLobbyReadCursor.lastRead(room: sessionID, viewer: viewer, competition: false)
        let unread = rows.filter { $0.createdAt > latestCursor }
        return (unread.count, unread.first?.body)
    }
}

/// One tap sends, so nobody needs the keyboard in the middle of a set or a run.
struct TrainTogetherQuickReplies: View {
    var disabled = false
    let send: (String) -> Void

    static var reactions: [String] { ["👊", "🔥", "👏", "💪"] }
    private static var phrases: [String] {
        [ATHLTHLocalization.choose(english: "Ready!", norwegian: "Klar!"),
         ATHLTHLocalization.choose(english: "Starting now", norwegian: "Starter nå"),
         ATHLTHLocalization.choose(english: "Taking a break", norwegian: "Tar en pause"),
         ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")]
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.reactions + Self.phrases, id: \.self) { option in
                    Button { send(option) } label: {
                        Text(option)
                            .font(Self.reactions.contains(option) ? .title3 : .caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                            .padding(.horizontal, 12)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(ATHLTHTrainTogetherDesign.accentSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Send \(option)", norwegian: "Send \(option)"))
                }
            }
        }
        .accessibilityIdentifier("athlth-train-together-quick-replies")
    }
}

struct TrainTogetherStatusStrip: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var mirroring: WorkoutMirroringStore
    @StateObject private var companion = SocialWorkoutCompanionStore()
    @StateObject private var reactionNotifications = WorkoutSocialReactionStore()
    @State private var reactionNotice: WorkoutSocialReaction?
    @State private var lastNoticeAt: Date?
    private enum RoomDestination: String, Identifiable {
        case overview, collaboration, chat
        var id: String { rawValue }
    }
    @State private var roomDestination: RoomDestination?
    @State private var incomingCollaboration = 0
    @State private var incomingRequest: SharedWorkoutAction?
    @State private var activeCompetition: SharedWorkoutAction?
    @State private var activeClock: SharedWorkoutAction?
    @State private var clockFetchedAt: Date?
    @State private var clockRefreshGeneration = 0
    @State private var sharedSourceID: UUID?
    @State private var chatLookupComplete = false
    @State private var sharedRoomWithdrawn = false
    @State private var unreadChat = 0
    @State private var latestChat: String?
    @State private var sendingQuickReply = false
    @State private var quickReplyStatus: String?
    @Environment(\.scenePhase) private var scenePhase

    private var sessionID: UUID? { social.recordingWorkoutSessionID }
    private var participants: [SocialWorkoutParticipantRecord] {
        guard let sessionID else { return [] }
        return social.workoutParticipants.filter {
            $0.sessionID == sessionID && ($0.state == .creator || $0.state == .accepted)
        }.sorted { lhs, rhs in
            if lhs.userID == social.currentUserID { return rhs.userID != lhs.userID }
            if rhs.userID == social.currentUserID { return false }
            return lhs.displayNameSnapshot.localizedCaseInsensitiveCompare(rhs.displayNameSnapshot) == .orderedAscending
        }
    }
    private var partner: SocialWorkoutParticipantRecord? {
        participants.first { $0.userID != social.currentUserID }
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
    private var sharedSession: SocialWorkoutSessionRecord? {
        social.workoutSessions.first { $0.id == sessionID }
    }
    private var rules: TrainTogetherRules {
        sharedSession?.invitePayload?.workout.sharedRules ?? TrainTogetherRules()
    }
    /// For workouts with parts instead of sets, where nothing is held back.
    private var partnerBehindText: String? {
        guard rules.oneAtATime, companion.errorMessage == nil, let user = social.currentUserID, let partner,
              partner.isTraining,
              let mine = companion.liveStates.first(where: { $0.userID == user && $0.sessionID == sessionID }),
              let theirs = companion.liveStates.first(where: { $0.userID == partner.userID && $0.sessionID == sessionID }),
              let part = TrainTogetherExerciseRule.partPartnerIsStillDoing(
                mine: mine.payload.progressItems ?? [], partner: theirs.payload.progressItems ?? [])
        else { return nil }
        let name = firstName(partner)
        return tr("\(name) is still doing \(part). Wait before you continue.",
                  "\(name) holder fortsatt på med \(part). Vent før du går videre.")
    }
    private func sample(_ person: SocialWorkoutParticipantRecord, at now: Date) -> SocialWorkoutLiveStateRecord? {
        guard companion.errorMessage == nil, let started = person.workoutStartedAt,
              let state = companion.liveStates.first(where: { $0.userID == person.userID && $0.sessionID == person.sessionID }),
              state.updatedAt >= started,
              !person.isTraining || ATHLTHLiveSamplePolicy.fresh(state.updatedAt, at: now) else { return nil }
        return state
    }

    private func progress(_ person: SocialWorkoutParticipantRecord, at now: Date) -> SocialWorkoutProgress? {
        guard let state = sample(person, at: now) else { return nil }
        return state.payload.progress ?? state.payload.exercises.flatMap(SocialWorkoutProgress.strength)
    }

    private func avatar(_ person: SocialWorkoutParticipantRecord, size: CGFloat) -> some View {
        Group {
            if let profile = social.profile(for: person.userID), profile.avatarURL != nil {
                SocialAvatar(profile: profile, size: size)
            } else {
                Text(person.displayNameSnapshot.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased())
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: size, height: size)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
            }
        }
        .overlay { Circle().strokeBorder(person.userID == social.currentUserID ? ATHLTHTheme.accentDeep : Color.secondary.opacity(0.5), lineWidth: 1.5) }
        .accessibilityLabel(person.displayNameSnapshot)
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private func liveSummary(_ participants: [SocialWorkoutParticipantRecord], at now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if companion.errorMessage != nil {
                Label(tr("Live data unavailable. Retrying…", "Mangler livedata. Prøver igjen …"), systemImage: "wifi.exclamationmark")
                    .font(.caption.weight(.medium))
            }
            if let total = participants.compactMap({ progress($0, at: now)?.total }).max(), total > 0 {
                GeometryReader { geometry in
                    let width = max(0, geometry.size.width - 44)
                    ZStack(alignment: .topLeading) {
                        Capsule().fill(Color.secondary.opacity(0.19))
                            .frame(width: width, height: 3).offset(x: 22, y: 20)
                        ForEach(0...min(total, 40), id: \.self) { i in
                            Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 1, height: 8)
                                .offset(x: 22 + width * CGFloat(i) / CGFloat(min(total, 40)), y: 18)
                        }
                        ForEach(Array(participants.enumerated()), id: \.element.id) { index, person in
                            if let p = progress(person, at: now) {
                                Button {
                                    if person.userID == social.currentUserID { roomDestination = .overview }
                                    else { roomDestination = .chat }
                                } label: { avatar(person, size: 34).frame(width: 44, height: 44).contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                                .offset(x: width * CGFloat(p.fraction), y: CGFloat(index) * 44)
                                .accessibilityLabel("\(person.displayNameSnapshot), \(p.completed)/\(p.total)")
                            }
                        }
                    }
                }.frame(height: CGFloat(participants.count) * 44)
                HStack {
                    Text(tr("Start", "Start"))
                    Spacer()
                    Text(tr("Finish", "Mål"))
                }.font(.caption2).foregroundStyle(.secondary)
            }
            ForEach(participants) { person in
                let state = sample(person, at: now)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    Text(person.userID == social.currentUserID ? tr("You", "Du") : person.displayNameSnapshot)
                        .font(.subheadline.weight(.medium)).lineLimit(2)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                    if person.workoutFinishedAt != nil {
                        Label(tr("Finished", "Fullført"), systemImage: "checkmark.circle")
                    } else if person.isTraining && state == nil {
                        Label(tr("Waiting for data", "Venter på måling"), systemImage: "clock.badge.exclamationmark")
                    } else if let p = progress(person, at: now) {
                        Text("\(p.completed)/\(p.total) " + tr("completed", "fullført"))
                    } else if let elapsed = state?.payload.elapsedSeconds, (0...864000).contains(elapsed) {
                        Text("\(Int(elapsed / 60)) min")
                        if let meters = state?.payload.distanceMeters, meters.isFinite, meters >= 0 {
                            Text((meters / 1000).formatted(.number.precision(.fractionLength(2))) + " km")
                        }
                    } else {
                        Text(statusText(person))
                    }
                    if person.isTraining, let pulse = state?.payload.heartRateBPM, (25...250).contains(pulse) {
                        Label("\(Int(pulse.rounded())) bpm", systemImage: "heart")
                    }
                }.font(.caption.monospacedDigit()).foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    .accessibilityElement(children: .combine)
            }
        }
    }

    var body: some View {
        if let sessionID, let partner, participants.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(participants.count > 2 ? tr("Group workout", "Gruppeøkt") : tr("Training together", "Trener sammen"), systemImage: "person.2.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTheme.accentDeep)
                    Spacer()
                    // Pair-only actions must never produce an empty sheet in
                    // an existing multi-athlete recording.
                    if participants.count == 2 {
                        Button { roomDestination = .collaboration } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "link.circle").font(.title3)
                                if incomingCollaboration > 0 {
                                    Text("\(incomingCollaboration)").font(.caption2.bold())
                                        .padding(4).background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
                                }
                            }
                        }.buttonStyle(.plain).accessibilityLabel(tr("Collaborate", "Samarbeid") + " · \(incomingCollaboration)")
                    }
                    Button { roomDestination = .overview } label: {
                        Label(tr("Overview", "Oversikt"), systemImage: "list.bullet.rectangle")
                            .font(.caption.weight(.medium))
                    }.buttonStyle(.plain)
                    if participants.count > 2 {
                        Button { roomDestination = .chat } label: {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.title3.weight(.medium))
                                .frame(width: 34, height: 34)
                                .background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
                                .overlay(alignment: .topTrailing) {
                                    if unreadChat > 0 {
                                        Text("\(unreadChat)").font(.caption2.bold()).foregroundStyle(.white)
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(Color.red, in: Capsule())
                                            .offset(x: 6, y: -6)
                                    }
                                }
                        }.buttonStyle(.plain)
                            .accessibilityLabel(tr("Open chat", "Åpne chat") + (unreadChat > 0 ? " · \(unreadChat)" : ""))
                    }
                }
                if participants.count == 2 {
                    TrainTogetherChatRow(name: partner.displayNameSnapshot,
                        profile: social.profile(for: partner.userID),
                        preview: unreadChat > 0 ? latestChat : nil, unread: unreadChat) {
                        roomDestination = .chat
                    }
                }
                if participants.count == 2 {
                    sharedAdditions(sessionID: sessionID, partner: partner)
                }
                TrainTogetherQuickReplies(disabled: sendingQuickReply || !chatLookupComplete || sharedRoomWithdrawn) { text in
                    Task { await sendQuickReply(text, sessionID: sessionID) }
                }
                if let quickReplyStatus {
                    Text(quickReplyStatus).font(.caption2).foregroundStyle(.secondary)
                }
                if let clock = activeClock, let accepted = clock.respondedAt,
                   let duration = clock.payload.duration, (5...7200).contains(duration), let fetched = clockFetchedAt {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let start = accepted.addingTimeInterval(8)
                        let end = start.addingTimeInterval(Double(duration))
                        if tick.date.timeIntervalSince(fetched) <= 25 && tick.date <= end {
                            Button { roomDestination = .collaboration } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "timer").foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                                    Text(clock.payload.title).font(.caption.weight(.medium)).lineLimit(1)
                                    Spacer()
                                    Text(Duration.seconds(max(0, Int(ceil((tick.date < start ? start : end).timeIntervalSince(tick.date))))).formatted(.time(pattern: .minuteSecond)))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                    if tick.date < start { Text(tr("Start in", "Start om")).font(.caption2) }
                                }.padding(8)
                                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                if let reactionNotice {
                    HStack(spacing: 8) {
                        Text(reactionNotice.emoji).font(.title3)
                        Text(tr("Reaction from your training partner", "Reaksjon fra treningspartneren"))
                            .font(.caption.weight(.medium))
                        Spacer()
                        Button { self.reactionNotice = nil } label: {
                            Image(systemName: "xmark").font(.caption)
                        }.buttonStyle(.plain).accessibilityLabel(tr("Dismiss", "Lukk"))
                    }
                    .padding(8).background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                }
                TimelineView(.periodic(from: .now, by: 5)) { clock in
                    liveSummary(participants, at: clock.date)
                }
            }
            .padding(16)
            .athlthTrainTogetherCard(radius: 22, subtle: true)
            .onChange(of: sessionID, initial: true) { _, _ in
                sharedSourceID = nil
                chatLookupComplete = false
                sharedRoomWithdrawn = false
                unreadChat = 0
                latestChat = nil
                quickReplyStatus = nil
                incomingCollaboration = 0
                incomingRequest = nil
                activeCompetition = nil
                activeClock = nil
                clockFetchedAt = nil
            }
            .task(id: scenePhase == .active ? sessionID : nil) {
                guard scenePhase == .active else { return }
                var collaborationCycle = 0
                while !Task.isCancelled {
                    if scenePhase == .active {
                        if collaborationCycle.isMultiple(of: 3) || companion.errorMessage != nil || participants.contains(where: { $0.workoutStartedAt == nil }) {
                            try? await social.refreshWorkoutLobby(sessionID: sessionID)
                        }
                        guard !Task.isCancelled, self.sessionID == sessionID else { return }
                        await companion.refresh(sessionID: sessionID, includeChat: false)
                        if collaborationCycle.isMultiple(of: 5) {
                            await refreshIncomingCollaboration(sessionID)
                        }
                        collaborationCycle += 1
                        if !chatLookupComplete,
                           let active = social.workoutSessions.first(where: { $0.id == sessionID }) {
                            if let source = active.invitePayload?.workout.id {
                                let draft = TrainTogetherLiveDraftStore()
                                await draft.refresh(source)
                                if draft.isWithdrawn(source) {
                                    sharedRoomWithdrawn = true
                                    chatLookupComplete = true
                                } else if draft.errorMessage == nil {
                                    if draft.draft != nil { sharedSourceID = source }
                                    chatLookupComplete = true
                                }
                            } else { chatLookupComplete = true }
                        }
                        // Roughly every ten seconds is enough for the badge.
                        if collaborationCycle % 3 == 1 { await refreshUnreadChat() }
                    }
                    do { try await Task.sleep(for: .seconds(3)) } catch { break }
                }
            }
            .task(id: sessionID) {
                guard let context = SharedWorkoutActionContext.current(social: social, sessionID: sessionID) else { return }
                await SharedWorkoutRealtime.watch(kind: "actions-strip", contextID: context.sourceID, viewerID: context.userID) {
                    if scenePhase == .active { await refreshIncomingCollaboration(sessionID) }
                }
            }
            .task(id: sessionID.uuidString + (social.currentUserID?.uuidString ?? "")) {
                reactionNotice = nil
                lastNoticeAt = nil
                guard let user = social.currentUserID else { return }
                // Poll this lightweight recipient-only view independently of
                // the interactive reaction bar's private Realtime subscription.
                await reactionNotifications.watchIncoming(contextID: sessionID, viewerID: user) { incoming in
                    guard scenePhase == .active, social.currentUserID == user,
                          social.recordingWorkoutSessionID == sessionID,
                          SharedWorkoutReactionNotificationPreference.enabled(userID: user),
                          let person = participants.first(where: { $0.userID == user }),
                          let startedAt = person.workoutStartedAt, person.workoutFinishedAt == nil,
                          lastNoticeAt.map({ Date().timeIntervalSince($0) >= 5 }) ?? true,
                          let reaction = incoming.last else { return }
                    reactionNotice = reaction
                    lastNoticeAt = Date()
                    mirroring.sendSharedReactionNotice(emoji: reaction.emoji, ownerID: user,
                                                       participantStartedAt: startedAt)
                }
            }
            .task(id: reactionNotice.map { $0.id + $0.emoji }) {
                guard reactionNotice != nil else { return }
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                reactionNotice = nil
            }
            .onChange(of: roomDestination) { _, destination in
                if destination == nil { Task { await refreshUnreadChat() } }
            }
            .task(id: quickReplyStatus) {
                guard quickReplyStatus != nil else { return }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                quickReplyStatus = nil
            }
            .sheet(item: $roomDestination) { destination in
                if let source = sharedSourceID, !sharedRoomWithdrawn, participants.count == 2 {
                    NavigationStack {
                        TrainTogetherLiveDraftRoomView(sourceWorkoutID: source,
                            initiallyShowsChat: destination == .chat,
                            initiallyShowsWorkout: destination == .overview,
                            initiallyShowsCollaboration: destination == .collaboration,
                            showsClose: true)
                    }
                    .presentationDetents([.large]).presentationDragIndicator(.visible)
                } else if !chatLookupComplete || sharedRoomWithdrawn {
                    VStack(spacing: 12) {
                        if !chatLookupComplete { ProgressView() }
                        Text(sharedRoomWithdrawn ? tr("Shared room is no longer available.", "Felleslobbyen er ikke lenger tilgjengelig.")
                             : tr("Finding shared room…", "Henter felleslobby…"))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button(tr("Close", "Lukk")) { roomDestination = nil }
                            .buttonStyle(.bordered)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .presentationDetents([.large]).presentationDragIndicator(.visible)
                } else if destination == .collaboration {
                    NavigationStack {
                        ScrollView {
                            if let context = SharedWorkoutActionContext.current(social: social, sessionID: sessionID) {
                                SharedWorkoutActionPanel(context: context).padding(16)
                            } else {
                                VStack(alignment: .leading, spacing: 12) {
                                    Label(tr("Group progress", "Gruppefremdrift"), systemImage: "person.3")
                                        .font(.headline)
                                    Text(tr("Exercise and set progress are available for the group. Agreed order and timers still require two participants.",
                                            "Øvelses- og settfremdrift er tilgjengelig for gruppen. Avtalt rekkefølge og nedtelling krever foreløpig to deltakere."))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    if let user = social.currentUserID {
                                        SharedWorkoutExerciseOverview(states: companion.liveStates.filter { $0.sessionID == sessionID }, viewerID: user)
                                    }
                                }.padding(16)
                            }
                        }
                        .background(ATHLTHTrainTogetherDesign.canvas)
                        .navigationTitle(tr("Collaborate", "Samarbeid"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(tr("Close", "Lukk")) { roomDestination = nil }
                            }
                        }
                    }.presentationDetents([.large]).presentationDragIndicator(.visible)
                } else {
                    SocialWorkoutCompanionSheet(sessionID: sessionID,
                        progressOnly: destination == .overview, chatOnly: destination == .chat)
                        .presentationDetents([.large]).presentationDragIndicator(.visible)
                }
            }
        }
    }

    /// Goes to the same conversation as the chat button above.
    @MainActor private func sendQuickReply(_ text: String, sessionID: UUID) async {
        guard !sendingQuickReply, chatLookupComplete, !sharedRoomWithdrawn,
              let user = social.currentUserID else { return }
        sendingQuickReply = true
        defer { sendingQuickReply = false }
        let sent: Bool
        if let source = sharedSourceID, participants.count == 2 {
            sent = await TrainTogetherRoomUnread.send(text, sourceID: source, viewer: user)
        } else if let me = participants.first(where: { $0.userID == user }) {
            sent = await companion.sendQuick(text, reaction: TrainTogetherQuickReplies.reactions.contains(text),
                sessionID: sessionID, senderID: user, displayName: me.displayNameSnapshot)
        } else {
            sent = false
        }
        guard self.sessionID == sessionID else { return }
        quickReplyStatus = sent ? tr("Sent: \(text)", "Sendt: \(text)") : tr("Could not send.", "Kunne ikke sende.")
    }

    @MainActor private func refreshUnreadChat() async {
        guard chatLookupComplete, !sharedRoomWithdrawn, let id = sessionID,
              let user = social.currentUserID else { return }
        let unread: (count: Int, latest: String?)?
        if let source = sharedSourceID, participants.count == 2 {
            unread = await TrainTogetherRoomUnread.load(sourceID: source, viewer: user)
        } else {
            unread = await SocialWorkoutChatUnread.load(sessionID: id, viewer: user)
        }
        guard let unread, sessionID == id, social.currentUserID == user else { return }
        if unreadChat != unread.count { unreadChat = unread.count }
        if latestChat != unread.latest { latestChat = unread.latest }
    }

    /// Requests, the competition and what can be added while two train together.
    @ViewBuilder
    private func sharedAdditions(sessionID: UUID, partner: SocialWorkoutParticipantRecord) -> some View {
        if partner.isTraining, let payload = livePayload(partner.userID) {
            Button { roomDestination = .overview } label: {
                TrainTogetherPartnerNowRow(name: firstName(partner), payload: payload)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        if let incomingRequest {
            Button { roomDestination = .collaboration } label: {
                stripRow(tr("\(partner.displayNameSnapshot) suggests: \(incomingRequest.payload.title)",
                            "\(partner.displayNameSnapshot) foreslår: \(incomingRequest.payload.title)"),
                         icon: "person.2.badge.plus", trailing: tr("Answer", "Svar"))
            }.buttonStyle(.plain)
        }
        if let activeCompetition {
            Button { roomDestination = .collaboration } label: {
                if let basis = TrainTogetherLiveScore.basis(activeCompetition.payload) {
                    TrainTogetherLiveScoreCard(action: activeCompetition, basis: basis,
                        partnerName: firstName(partner), own: livePayload(social.currentUserID),
                        partner: livePayload(partner.userID))
                } else {
                    stripRow(tr("Competition: \(activeCompetition.payload.title)",
                                "Konkurranse: \(activeCompetition.payload.title)"),
                             icon: "trophy", trailing: tr("Result", "Resultat"))
                }
            }.buttonStyle(.plain)
        }
        if let partnerBehindText {
            Label(partnerBehindText, systemImage: "hourglass")
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        }
        if let context = SharedWorkoutActionContext.current(social: social, sessionID: sessionID),
           participants.first(where: { $0.userID == social.currentUserID })?.isTraining == true {
            TrainTogetherQuickAddRow(context: context,
                allowsExercise: rules.newExercises != "organizer" || sharedSession?.creatorID == context.userID) {
                Task { await refreshIncomingCollaboration(sessionID) }
            }
            if livePayload(context.userID)?.exercises?.isEmpty == false {
                TrainTogetherDetailSharingToggle(sourceID: context.sourceID, userID: context.userID,
                                                 partnerName: firstName(partner))
            }
        }
    }

    private func firstName(_ person: SocialWorkoutParticipantRecord) -> String {
        person.displayNameSnapshot.split(separator: " ").first.map(String.init) ?? person.displayNameSnapshot
    }

    /// The latest progress from this recording, never from an earlier one.
    private func livePayload(_ userID: UUID?) -> SocialWorkoutLivePayload? {
        guard let userID, let person = participants.first(where: { $0.userID == userID }) else { return nil }
        return companion.liveStates.first {
            $0.sessionID == person.sessionID && $0.userID == userID &&
                $0.updatedAt >= (person.workoutStartedAt ?? .distantFuture)
        }?.payload
    }

    private func stripRow(_ title: String, icon: String, trailing: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            Text(title).font(.caption.weight(.medium)).multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Text(trailing).font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }

    /// Both approved this competition together with the workout, so neither
    /// has to answer again. The organizer's phone makes it, the other joins.
    @MainActor private func startAgreedCompetition(_ actions: [SharedWorkoutAction],
        context: SharedWorkoutActionContext, id: UUID) async {
        guard let session = sharedSession, let metric = rules.competitionMetric,
              let payload = TrainTogetherAgreedCompetition.payload(metric, target: rules.competitionTarget),
              participants.first(where: { $0.userID == context.userID })?.isTraining == true else { return }
        if let existing = actions.first(where: { $0.id == id }) {
            guard existing.status == "pending", existing.recipientID == context.userID,
                  existing.senderID == session.creatorID, existing.kind == "competition",
                  existing.payload.metric == payload.metric, existing.payload.target == payload.target else { return }
            try? await SharedWorkoutActionAPI.respond(context, action: existing, status: "accepted")
        } else if session.creatorID == context.userID {
            _ = try? await SharedWorkoutActionAPI.propose(context, kind: "competition", payload: payload, id: id)
        }
    }

    @MainActor private func refreshIncomingCollaboration(_ id: UUID) async {
        clockRefreshGeneration += 1
        let generation = clockRefreshGeneration
        guard let context = SharedWorkoutActionContext.current(social: social, sessionID: id) else {
            // Membership can change during the recording. Do not leave a
            // two-person timer visible when that collaboration is no longer valid.
            if social.recordingWorkoutSessionID == id {
                incomingCollaboration = 0
                incomingRequest = nil
                activeCompetition = nil
                activeClock = nil
                clockFetchedAt = nil
            }
            return
        }
        guard let actions = try? await SharedWorkoutActionAPI.load(context),
              !Task.isCancelled, generation == clockRefreshGeneration,
              social.currentUserID == context.userID, social.recordingWorkoutSessionID == id else { return }
        let agreedID = TrainTogetherAgreedCompetition.id(for: id)
        let requests = actions.filter {
            $0.recipientID == context.userID && $0.status == "pending" && $0.id != agreedID
        }
        if incomingCollaboration != requests.count { incomingCollaboration = requests.count }
        if incomingRequest != requests.first { incomingRequest = requests.first }
        let competition = actions.first { $0.kind == "competition" && $0.status == "accepted" }
        if activeCompetition != competition { activeCompetition = competition }
        await startAgreedCompetition(actions, context: context, id: agreedID)
        guard !Task.isCancelled, generation == clockRefreshGeneration,
              social.currentUserID == context.userID, social.recordingWorkoutSessionID == id else { return }
        let previous = activeClock
        let candidate = actions.first { $0.isClock && $0.status == "accepted" }
        let bothRecording = [context.userID, context.partnerID].allSatisfy { user in
            participants.contains { $0.userID == user && $0.workoutStartedAt != nil &&
                $0.workoutFinishedAt == nil && $0.launchFailedAt == nil }
        }
        let locallyClosed = candidate.map { SharedWorkoutClockExit.contains($0.id, context: context) } ?? false
        activeClock = bothRecording && !locallyClosed ? candidate : nil
        clockFetchedAt = Date()
        if let athlete = participants.first(where: { $0.userID == context.userID }),
           let startedAt = athlete.workoutStartedAt, athlete.workoutFinishedAt == nil,
           previous != nil || activeClock != nil {
            let start = activeClock?.respondedAt?.addingTimeInterval(8)
            let duration = activeClock?.payload.duration
            let end = start.flatMap { date in duration.map { date.addingTimeInterval(Double($0)) } }
            mirroring.sendSharedClockNotice(clockID: activeClock?.id, startAt: start, endAt: end,
                title: activeClock?.payload.title, ownerID: context.userID, participantStartedAt: startedAt,
                roomID: id)
        }
        if let closed = actions.first(where: { $0.isClock &&
            ["pending","accepted"].contains($0.status) && SharedWorkoutClockExit.contains($0.id, context: context) }) {
            // Retry dismissal of the exact pending or accepted request,
            // even if the athlete left while offline.
            let status = closed.status == "pending" && closed.recipientID == context.userID ? "declined" : "cancelled"
            try? await SharedWorkoutActionAPI.respond(context, action: closed, status: status)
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
            return ATHLTHLocalization.choose(
                english: "Ready",
                norwegian: "Klar"
            )
        }

        if participant.state == .accepted {
            return ATHLTHLocalization.choose(
                english: "Accepted",
                norwegian: "Godtatt"
            )
        }

        return ATHLTHLocalization.choose(
            english: "Invited",
            norwegian: "Invitert"
        )
    }

    private func statusColor(
        _ participant:
            SocialWorkoutParticipantRecord
    ) -> Color {
        if participant.launchFailedAt != nil {
            return .red
        }
        if participant.workoutFinishedAt != nil {
            return .secondary
        }
        if participant.workoutStartedAt != nil {
            return ATHLTHTheme.accent
        }
        if participant.readyAt != nil {
            return .green
        }
        return .orange
    }
}


struct SocialWorkoutLiveSetSnapshot:
    Codable,
    Hashable
{
    let number: Int
    let reps: Int?
    let weightKilograms: Double?
    let completed: Bool
    var setID: UUID? = nil
    var current: Bool? = nil
    var plannedReps: Int? = nil
    var plannedWeightKilograms: Double? = nil
    var durationSeconds: Int? = nil
    var resolved: Bool? = nil
    /// False for warm-up. Nil from older versions.
    var counts: Bool? = nil
    var sides: Int? = nil
}

struct SocialWorkoutLiveExerciseSnapshot:
    Codable,
    Hashable
{
    let name: String
    let exerciseIndex: Int
    let current: Bool
    let sets:
        [SocialWorkoutLiveSetSnapshot]
    var occurrenceID: UUID? = nil
    var localExerciseID: UUID? = nil
    var libraryExerciseID: UUID? = nil
    var groupID: UUID? = nil
    var groupStyle: String? = nil
    var syncEligible: Bool? = nil
}

struct SocialWorkoutProgressItem: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let completed: Bool
    let current: Bool
    var phase: String? = nil
}

/// Only a recipe boundary, never personal performance. Equal indices alone
/// are insufficient when an athlete has edited their own interval recipe.
struct SharedWorkoutCardioStageIdentity: Codable, Hashable {
    let title: String
    let phase: String?
    let measure: WatchRunningStepMeasure
    let duration: Double?
    let distance: Double?

    init(_ step: WatchRunningWorkoutStep) {
        title = step.title
        phase = step.phase
        measure = step.measure
        duration = step.durationSeconds
        distance = step.distanceMeters
    }
}

struct SharedWorkoutCardioBoundary: Codable, Hashable {
    let fromIndex: Int
    let toIndex: Int
    let stageCount: Int
    let awaitingMain: Bool
    let nextTitle: String
    let nextPhase: String?
    let nextMeasure: WatchRunningStepMeasure
    let nextDuration: Double?
    let nextDistance: Double?
    // Optional for old live snapshots. Old clients cannot be assumed to
    // agree on the completed stage merely because the next stage matches.
    var completedStage: SharedWorkoutCardioStageIdentity? = nil

    /// A local presentation/execution override, never a mutation of the
    /// prescribed workout. Leave the terminal stage and hybrid recipes alone.
    static func planForSharedWaiting(_ plan: WatchRunningWorkoutTransfer, index: Int,
                                     enabled: Bool) -> WatchRunningWorkoutTransfer {
        guard enabled, plan.steps.indices.contains(index), index + 1 < plan.steps.count,
              !plan.steps.contains(where: { $0.isLiveExerciseTransition == true || $0.isLiveExercisePause == true }),
              plan.steps[index].phase != "cooldown" else { return plan }
        var effective = plan
        if plan.steps[index].phase == "warmup" {
            effective.autoStartMainAfterWarmup = false
        } else if plan.steps[index].measure == .time {
            effective.autoAdvanceTimedSteps = false
        }
        return effective
    }

    static func ready(plan: WatchRunningWorkoutTransfer, index: Int, awaitingMain: Bool,
                      elapsedInStep: Double, distanceInStep: Double = 0) -> Self? {
        guard plan.steps.indices.contains(index), elapsedInStep.isFinite, elapsedInStep >= 0,
              distanceInStep.isFinite, distanceInStep >= 0,
              plan.steps.count <= 150 else { return nil }
        let current = plan.steps[index]
        let nextIndex = awaitingMain ? index : index + 1
        guard plan.steps.indices.contains(nextIndex) else { return nil }
        if !awaitingMain {
            guard current.phase != "cooldown", current.manuallyAdvance != true else { return nil }
            // Distance-based work stages auto-advance in the native engine.
            // Only a deliberately held warmup can expose a distance boundary.
            let held = current.phase == "warmup" ? plan.autoStartMainAfterWarmup != true
                : current.measure == .time && plan.autoAdvanceTimedSteps == false
            guard held else { return nil }
            switch current.measure {
            case .time:
                guard let target = current.durationSeconds, target.isFinite, target > 0,
                      elapsedInStep >= target else { return nil }
            case .distance:
                guard let target = current.distanceMeters, target.isFinite, target > 0,
                      distanceInStep >= target else { return nil }
            case .open: return nil
            }
        }
        let next = plan.steps[nextIndex]
        guard next.isLiveExerciseTransition != true, next.isLiveExercisePause != true,
              !next.title.isEmpty, next.title.count <= 120,
              next.durationSeconds.map({ $0.isFinite && $0 > 0 }) ?? true,
              next.distanceMeters.map({ $0.isFinite && $0 > 0 }) ?? true else { return nil }
        return .init(fromIndex: index, toIndex: nextIndex, stageCount: plan.steps.count,
                     awaitingMain: awaitingMain, nextTitle: next.title, nextPhase: next.phase,
                     nextMeasure: next.measure, nextDuration: next.durationSeconds, nextDistance: next.distanceMeters,
                     completedStage: SharedWorkoutCardioStageIdentity(plan.steps[awaitingMain && index > 0 ? index - 1 : index]))
    }
}

/// Both recording clients must explicitly authorize automatic requests.
struct SharedCardioAutomaticConsent: Codable, Equatable, Hashable {
    let sender: UUID
    let recipient: UUID

    func permits(userID: UUID, senderID: UUID, recipientID: UUID, local: UUID?, peer: UUID?) -> Bool {
        guard let local, let peer, senderID != recipientID else { return false }
        if userID == senderID { return local == sender && peer == recipient }
        if userID == recipientID { return local == recipient && peer == sender }
        return false
    }
}

struct SocialWorkoutLivePayload:
    Codable,
    Hashable
{
    var currentTitle: String?
    var progress: SocialWorkoutProgress? = nil
    var progressItems: [SocialWorkoutProgressItem]? = nil
    var exerciseIndex: Int?
    var exerciseCount: Int?
    var currentSetNumber: Int?
    var currentSetCount: Int?
    var isResting: Bool?
    var distanceMeters: Double?
    var elapsedSeconds: Double?
    var paceSecondsPerKilometer:
        Double?
    var exercises:
        [SocialWorkoutLiveExerciseSnapshot]?
    var heartRateBPM: Double? = nil
    var readyCardioBoundary: SharedWorkoutCardioBoundary? = nil
    var automaticCardioConsentID: UUID? = nil
}

struct SocialWorkoutLiveStateRecord:
    Codable,
    Hashable,
    Identifiable
{
    var id: String {
        sessionID.uuidString +
            ":" +
            userID.uuidString
    }

    let sessionID: UUID
    let userID: UUID
    let displayNameSnapshot: String
    let workoutKind: String
    let payload:
        SocialWorkoutLivePayload
    let updatedAt: Date

    enum CodingKeys:
        String,
        CodingKey
    {
        case sessionID = "session_id"
        case userID = "user_id"
        case displayNameSnapshot =
            "display_name_snapshot"
        case workoutKind =
            "workout_kind"
        case payload
        case updatedAt =
            "updated_at"
    }
}

struct SocialWorkoutMessageRecord:
    Codable,
    Hashable,
    Identifiable
{
    let id: UUID
    let sessionID: UUID
    let senderID: UUID
    let senderDisplayName: String
    let kind: String
    let body: String?
    let createdAt: Date

    enum CodingKeys:
        String,
        CodingKey
    {
        case id
        case sessionID = "session_id"
        case senderID = "sender_id"
        case senderDisplayName =
            "sender_display_name"
        case kind
        case body
        case createdAt =
            "created_at"
    }
}

private struct SocialWorkoutLiveStateWrite:
    Encodable
{
    let sessionID: UUID
    let userID: UUID
    let displayNameSnapshot: String
    let workoutKind: String
    let payload:
        SocialWorkoutLivePayload
    let updatedAt: Date

    enum CodingKeys:
        String,
        CodingKey
    {
        case sessionID = "session_id"
        case userID = "user_id"
        case displayNameSnapshot =
            "display_name_snapshot"
        case workoutKind =
            "workout_kind"
        case payload
        case updatedAt =
            "updated_at"
    }
}

private struct SocialWorkoutMessageWrite:
    Encodable
{
    let id: UUID
    let sessionID: UUID
    let senderID: UUID
    let senderDisplayName: String
    let kind: String
    let body: String?
    let createdAt: Date

    enum CodingKeys:
        String,
        CodingKey
    {
        case id
        case sessionID = "session_id"
        case senderID = "sender_id"
        case senderDisplayName =
            "sender_display_name"
        case kind
        case body
        case createdAt =
            "created_at"
    }
}

@MainActor
final class SocialWorkoutCompanionStore:
    ObservableObject
{
    @Published private(set) var liveStates:
        [SocialWorkoutLiveStateRecord] = []
    @Published private(set) var messages:
        [SocialWorkoutMessageRecord] = []
    @Published private(set) var isRefreshing =
        false
    @Published var errorMessage: String?

    private let client =
        SupabaseEnvironment.client

    func refresh(
        sessionID: UUID, includeChat: Bool = true
    ) async {
        guard !isRefreshing else {
            return
        }

        let owner = client.auth.currentUser?.id
        isRefreshing = true
        defer {
            isRefreshing = false
        }

        do {
            async let states:
                [SocialWorkoutLiveStateRecord] =
                client
                    .from(
                        "social_workout_live_states"
                    )
                    .select()
                    .eq(
                        "session_id",
                        value:
                            sessionID
                    )
                    .order(
                        "updated_at",
                        ascending: false
                    )
                    .limit(12)
                    .execute()
                    .value

            async let chat: [SocialWorkoutMessageRecord]? = includeChat ? loadChat(sessionID: sessionID) : nil

            let loaded = try await (states, chat)
            guard !Task.isCancelled, client.auth.currentUser?.id == owner else { return }
            if liveStates != loaded.0 { liveStates = loaded.0 }
            if let chat = loaded.1, messages != chat { messages = chat }
            if errorMessage != nil { errorMessage = nil }
        } catch {
            guard !Task.isCancelled, client.auth.currentUser?.id == owner else { return }
            if errorMessage != error.localizedDescription { errorMessage = error.localizedDescription }
        }
    }

    private func loadChat(sessionID: UUID) async throws -> [SocialWorkoutMessageRecord] {
        // Newest first from the server, so a long chat never hides new messages.
        let newest: [SocialWorkoutMessageRecord] = try await client
            .from("social_workout_messages")
            .select()
            .eq("session_id", value: sessionID)
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
        return Array(newest.reversed())
    }

    static func exerciseSnapshots(_ workout: StrengthWorkoutLog, currentExerciseIndex: Int,
                                  currentSetIndex: Int, details: Bool) -> [SocialWorkoutLiveExerciseSnapshot] {
        workout
                .exercises
                .enumerated()
                .map {
                    index,
                    exercise in

                    SocialWorkoutLiveExerciseSnapshot(
                        name:
                            exercise
                                .exercise
                                .name,
                        exerciseIndex:
                            index,
                        current:
                            index ==
                            currentExerciseIndex,
                        sets:
                            exercise
                                .sets
                                .enumerated().map {
                                    setIndex, set in
                                    SocialWorkoutLiveSetSnapshot(
                                        number:
                                            set.setNumber,
                                        reps:
                                            details ? set.completedReps : nil,
                                        weightKilograms:
                                            details ? set.completedWeightKilograms : nil,
                                        completed: set.isCompleted,
                                        setID: set.id,
                                        current: index == currentExerciseIndex && setIndex == currentSetIndex && !set.isCompleted,
                                        plannedReps: details ? set.plannedReps : nil,
                                        plannedWeightKilograms: details ? set.plannedWeightKilograms : nil,
                                        durationSeconds: details ? set.completedDurationSeconds : nil,
                                        resolved: set.isResolved,
                                        counts: set.countsTowardTrainingLoad &&
                                            exercise.isEmbeddedRunningInterval != true,
                                        sides: set.perSide == true ? 2 : 1
                                    )
                                },
                        occurrenceID: exercise.sharedOccurrenceID,
                        localExerciseID: exercise.id,
                        libraryExerciseID: exercise.exercise.libraryExerciseID,
                        groupID: exercise.groupID,
                        groupStyle: exercise.groupStyle?.rawValue,
                        syncEligible: exercise.isEmbeddedRunningInterval != true &&
                            !exercise.sets.isEmpty &&
                            exercise.sets.allSatisfy { $0.resolvedTargetKind == .reps || $0.resolvedTargetKind == .time }
                    )
                }
    }

    func publishStrength(
        sessionID: UUID,
        userID: UUID,
        displayName: String,
        workout: StrengthWorkoutLog,
        currentExerciseIndex: Int,
        currentSetIndex: Int,
        isResting: Bool,
        heartRateBPM: Double? = nil
    ) async {
        guard client.auth.currentUser?.id == userID else { return }
        async let detailConsent = SharedWorkoutDetailConsentStore.canShare(sessionID: sessionID, userID: userID)
        async let pulseConsent = SharedWorkoutDetailConsentStore.canSharePulse(sessionID: sessionID, userID: userID)
        let (allowed, pulseAllowed) = await (detailConsent, pulseConsent)
        guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
        let exercises = Self.exerciseSnapshots(workout, currentExerciseIndex: currentExerciseIndex,
                                               currentSetIndex: currentSetIndex, details: allowed)

        let currentExercise =
            workout.exercises.indices
                .contains(
                    currentExerciseIndex
                )
                ? workout.exercises[
                    currentExerciseIndex
                ]
                : nil
        let currentSet =
            currentExercise?
                .sets
                .indices
                .contains(
                    currentSetIndex
                ) == true
                ? currentExercise?
                    .sets[
                        currentSetIndex
                    ]
                : nil

        await upsert(
            sessionID:
                sessionID,
            userID:
                userID,
            displayName:
                displayName,
            workoutKind:
                WorkoutKind
                    .strength
                    .rawValue,
            payload:
                SocialWorkoutLivePayload(
                    currentTitle:
                        currentExercise?
                            .exercise
                            .name,
                    progress: SocialWorkoutProgress.strength(exercises),
                    exerciseIndex:
                        currentExerciseIndex,
                    exerciseCount:
                        workout
                            .exercises
                            .count,
                    currentSetNumber:
                        currentSet?
                            .setNumber,
                    currentSetCount:
                        currentExercise?
                            .sets
                            .count,
                    isResting:
                        isResting,
                    distanceMeters:
                        nil,
                    elapsedSeconds:
                        max(
                            (workout.endedAt ?? Date())
                                .timeIntervalSince(
                                    workout
                                        .startedAt
                                ),
                            0
                        ),
                    paceSecondsPerKilometer:
                        nil,
                    exercises:
                        exercises,
                    heartRateBPM: pulseAllowed ? Self.validPulse(heartRateBPM) : nil
                )
        )
    }

    private static func validPulse(_ value: Double?) -> Double? {
        guard let value, value.isFinite, (25...250).contains(value) else { return nil }
        return value
    }

    func publishCardio(
        sessionID: UUID,
        userID: UUID,
        displayName: String,
        walking: Bool,
        title: String?,
        distanceMeters: Double,
        elapsedSeconds:
            TimeInterval,
        paceSecondsPerKilometer:
            TimeInterval?,
        progress: SocialWorkoutProgress? = nil,
        progressItems: [SocialWorkoutProgressItem]? = nil,
        heartRateBPM: Double? = nil,
        readyCardioBoundary: SharedWorkoutCardioBoundary? = nil,
        automaticCardioConsentID: UUID? = nil
    ) async {
        guard client.auth.currentUser?.id == userID else { return }
        let pulseAllowed = await SharedWorkoutDetailConsentStore.canSharePulse(sessionID: sessionID, userID: userID)
        guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
        await upsert(
            sessionID:
                sessionID,
            userID:
                userID,
            displayName:
                displayName,
            workoutKind:
                walking
                    ? WorkoutKind
                        .walking
                        .rawValue
                    : WorkoutKind
                        .running
                        .rawValue,
            payload:
                SocialWorkoutLivePayload(
                    currentTitle:
                        title ??
                        (
                            walking
                                ? WorkoutKind
                                    .walking
                                    .title
                                : WorkoutKind
                                    .running
                                    .title
                        ),
                    progress: progress,
                    progressItems: progressItems,
                    exerciseIndex:
                        nil,
                    exerciseCount:
                        nil,
                    currentSetNumber:
                        nil,
                    currentSetCount:
                        nil,
                    isResting: nil,
                    distanceMeters:
                        distanceMeters,
                    elapsedSeconds:
                        elapsedSeconds,
                    paceSecondsPerKilometer:
                        paceSecondsPerKilometer,
                    exercises: nil,
                    heartRateBPM: pulseAllowed ? Self.validPulse(heartRateBPM) : nil,
                    readyCardioBoundary: readyCardioBoundary,
                    automaticCardioConsentID: automaticCardioConsentID
                )
        )
    }

    func publishProgress(sessionID: UUID, userID: UUID, displayName: String,
                         kind: String, title: String?, progress: SocialWorkoutProgress?,
                         elapsed: TimeInterval, distance: Double? = nil,
                         exercises: [SocialWorkoutLiveExerciseSnapshot]? = nil,
                         progressItems: [SocialWorkoutProgressItem]? = nil,
                         heartRateBPM: Double? = nil) async {
        guard client.auth.currentUser?.id == userID else { return }
        let pulseAllowed = await SharedWorkoutDetailConsentStore.canSharePulse(sessionID: sessionID, userID: userID)
        guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
        await upsert(sessionID: sessionID, userID: userID, displayName: displayName,
                     workoutKind: kind, payload: SocialWorkoutLivePayload(
                        currentTitle: title, progress: progress, progressItems: progressItems,
                        exerciseIndex: nil, exerciseCount: progress?.total,
                        currentSetNumber: nil, currentSetCount: nil, isResting: nil,
                        distanceMeters: distance, elapsedSeconds: elapsed, paceSecondsPerKilometer: nil,
                        exercises: exercises, heartRateBPM: pulseAllowed ? Self.validPulse(heartRateBPM) : nil))
    }

    func sendText(
        _ text: String,
        sessionID: UUID,
        senderID: UUID,
        displayName: String
    ) async {
        let clean =
            text.trimmingCharacters(
                in:
                    .whitespacesAndNewlines
            )

        guard !clean.isEmpty else {
            return
        }

        await send(
            kind: "text",
            body:
                String(
                    clean.prefix(800)
                ),
            sessionID:
                sessionID,
            senderID:
                senderID,
            displayName:
                displayName
        )
    }

    func sendReaction(
        _ reaction: String,
        sessionID: UUID,
        senderID: UUID,
        displayName: String
    ) async {
        await send(
            kind: "reaction",
            body:
                String(
                    reaction.prefix(20)
                ),
            sessionID:
                sessionID,
            senderID:
                senderID,
            displayName:
                displayName
        )
    }

    /// Reports the result to the caller without touching `errorMessage`, which
    /// would hide the partner's live progress.
    func sendQuick(_ text: String, reaction: Bool, sessionID: UUID, senderID: UUID, displayName: String) async -> Bool {
        do {
            try await client.from("social_workout_messages")
                .insert(SocialWorkoutMessageWrite(id: UUID(), sessionID: sessionID, senderID: senderID,
                    senderDisplayName: displayName, kind: reaction ? "reaction" : "text",
                    body: text, createdAt: Date()))
                .execute()
            return true
        } catch {
            return false
        }
    }

    func requestLocation(
        sessionID: UUID,
        senderID: UUID,
        displayName: String
    ) async {
        await send(
            kind:
                "location_request",
            body:
                ATHLTHLocalization.choose(
                    english:
                        "Requests your location for this workout.",
                    norwegian:
                        "Ber om posisjonen din for denne økten."
                ),
            sessionID:
                sessionID,
            senderID:
                senderID,
            displayName:
                displayName
        )
    }

    private func send(
        kind: String,
        body: String?,
        sessionID: UUID,
        senderID: UUID,
        displayName: String
    ) async {
        do {
            let write =
                SocialWorkoutMessageWrite(
                    id: UUID(),
                    sessionID:
                        sessionID,
                    senderID:
                        senderID,
                    senderDisplayName:
                        displayName,
                    kind: kind,
                    body: body,
                    createdAt:
                        Date()
                )

            try await client
                .from(
                    "social_workout_messages"
                )
                .insert(write)
                .execute()

            await refresh(
                sessionID:
                    sessionID
            )
        } catch {
            errorMessage =
                error.localizedDescription
        }
    }

    private func upsert(
        sessionID: UUID,
        userID: UUID,
        displayName: String,
        workoutKind: String,
        payload:
            SocialWorkoutLivePayload
    ) async {
        do {
            let write =
                SocialWorkoutLiveStateWrite(
                    sessionID:
                        sessionID,
                    userID:
                        userID,
                    displayNameSnapshot:
                        displayName,
                    workoutKind:
                        workoutKind,
                    payload:
                        payload,
                    updatedAt:
                        Date()
                )

            try await client
                .from(
                    "social_workout_live_states"
                )
                .upsert(
                    write,
                    onConflict:
                        "session_id,user_id"
                )
                .execute()
        } catch {
            // Live social state is additive to workout recording.
            // A sync failure must never interrupt the workout itself.
        }
    }
}

/// The workout chat opened from a notification.
struct ATHLTHWorkoutChatDestination: View {
    @EnvironmentObject private var social: SocialStore
    let sessionID: UUID

    var body: some View {
        SocialWorkoutCompanionSheet(sessionID: sessionID, chatOnly: true, embedded: true)
            .task(id: sessionID) {
                // Needed to send under your own name; never takes over the active workout.
                try? await social.refreshWorkoutLobby(sessionID: sessionID, promoteToActive: false)
            }
    }
}

struct SocialWorkoutCompanionSheet:
    View
{
    @EnvironmentObject private var social:
        SocialStore
    @Environment(\.dismiss)
    private var dismiss

    @StateObject private var companion =
        SocialWorkoutCompanionStore()
    @State private var messageText = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    let sessionID: UUID
    var progressOnly = false
    var chatOnly = false
    /// Set when the sheet is pushed inside an existing navigation stack.
    var embedded = false

    private var ownParticipant:
        SocialWorkoutParticipantRecord? {
        guard let currentUserID =
                social.currentUserID
        else {
            return nil
        }

        return social
            .workoutParticipants
            .first {
                $0.sessionID ==
                    sessionID &&
                $0.userID ==
                    currentUserID
            }
    }

    var body: some View {
        Group {
            if embedded {
                content
            } else {
                NavigationStack { content }
            }
        }
        .onChange(of: companion.messages.last?.createdAt, initial: true) { _, date in
            guard !progressOnly, let user = social.currentUserID else { return }
            ATHLTHLobbyReadCursor.markRead(room: sessionID, viewer: user, competition: false, through: date)
        }
        .task(id: scenePhase == .active ? sessionID : nil) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                if scenePhase == .active {
                    await companion.refresh(sessionID: sessionID, includeChat: !progressOnly)
                }
                do { try await Task.sleep(for: .seconds(3)) } catch { break }
            }
        }
    }

    private var content: some View {
            GeometryReader { geometry in
                let wide = geometry.size.width >= 760 && !dynamicTypeSize.isAccessibilitySize
                ScrollView {
                    Group {
                        if wide && !chatOnly && !progressOnly {
                            HStack(alignment: .top, spacing: 16) {
                                liveProgressSection(wide: false)
                                    .frame(maxWidth: .infinity, alignment: .top)
                                chatSection
                                    .frame(maxWidth: .infinity, alignment: .top)
                            }
                        } else {
                            VStack(spacing: 16) {
                                if !chatOnly { liveProgressSection(wide: wide) }
                                if !progressOnly { chatSection }
                            }
                        }
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
            }
            .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english:
                        "Training together",
                    norwegian:
                        "Trener sammen"
                )
            )
            .navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    if !embedded {
                        Button(
                            ATHLTHLocalization.choose(
                                english: "Done",
                                norwegian: "Ferdig"
                            )
                        ) {
                            dismiss()
                        }
                    }
                }
            }
    }

    private func liveProgressSection(wide: Bool) -> some View {
        ATHLTHTrainTogetherSurface {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "LIVE PROGRESS",
                        norwegian:
                            "LIVE FREMDRIFT"
                    ),
                    systemImage:
                        "waveform.path.ecg"
                )
                .font(
                    .caption.weight(.bold)
                )
                .tracking(0.9)
                .foregroundStyle(
                    ATHLTHTheme
                        .vitality
                )

                if companion
                    .liveStates
                    .isEmpty {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Partner progress appears here as each workout starts.",
                            norwegian:
                                "Fremdriften til partnerne vises her når øktene starter."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )
                } else {
                    let ordered = companion.liveStates.sorted { lhs, rhs in
                        if lhs.userID == social.currentUserID { return rhs.userID != lhs.userID }
                        if rhs.userID == social.currentUserID { return false }
                        return lhs.displayNameSnapshot.localizedCaseInsensitiveCompare(rhs.displayNameSnapshot) == .orderedAscending
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: wide ? 2 : 1), spacing: 12) {
                        ForEach(ordered.filter { $0.sessionID == sessionID }) { state in
                            liveStateCard(state)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                    if let user = social.currentUserID {
                        SharedWorkoutExerciseOverview(states: ordered.filter { $0.sessionID == sessionID }, viewerID: user)
                    }
                }
            }
        }
    }

    private func liveStateCard(
        _ state:
            SocialWorkoutLiveStateRecord
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 9
        ) {
            HStack {
                Text(
                    state
                        .displayNameSnapshot
                )
                .font(
                    .subheadline
                        .weight(.bold)
                )

                Spacer()

                Text(
                    state.updatedAt,
                    style: .relative
                )
                .font(.caption2)
                .foregroundStyle(
                    .secondary
                )
            }

            if let p = state.payload.progress ?? state.payload.exercises.flatMap(SocialWorkoutProgress.strength) {
                ProgressView(value: p.fraction).tint(ATHLTHTheme.accentDeep)
                Text("\(p.completed)/\(p.total) " + ATHLTHLocalization.choose(english: "completed", norwegian: "fullført"))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let items = state.payload.progressItems, !items.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(items) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.completed ? "checkmark.circle.fill" : item.current ? "play.circle.fill" : "circle")
                                .foregroundStyle(item.completed || item.current ? ATHLTHTheme.accentDeep : Color.secondary)
                            Text(item.title).font(.caption.weight(item.current ? .semibold : .regular))
                            Spacer()
                            if item.current && !item.completed {
                                Text(ATHLTHLocalization.choose(english: "Current", norwegian: "Pågår")).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if state.payload.exercises != nil || state.workoutKind ==
                WorkoutKind
                    .strength
                    .rawValue {
                strengthStateContent(
                    state
                )
            } else {
                cardioStateContent(
                    state
                )
            }
        }
        .padding(12)
        .background(
            Color.primary
                .opacity(0.035),
            in:
                RoundedRectangle(
                    cornerRadius: 16,
                    style: .continuous
                )
        )
    }

    @ViewBuilder
    private func strengthStateContent(
        _ state:
            SocialWorkoutLiveStateRecord
    ) -> some View {
        if let title =
                state.payload
                    .currentTitle {
            Text(title)
                .font(
                    .headline
                )

            HStack(spacing: 8) {
                if let index =
                        state.payload
                            .exerciseIndex,
                   let count =
                        state.payload
                            .exerciseCount {
                    Text(
                        ATHLTHLocalization.format(
                            english:
                                "Exercise %d/%d",
                            norwegian:
                                "Øvelse %d/%d",
                            index + 1,
                            count
                        )
                    )
                }

                if let set =
                        state.payload
                            .currentSetNumber,
                   let total =
                        state.payload
                            .currentSetCount {
                    Text(
                        ATHLTHLocalization.format(
                            english:
                                "Set %d/%d",
                            norwegian:
                                "Sett %d/%d",
                            set,
                            total
                        )
                    )
                }

                if state.payload
                    .isResting ==
                    true {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Resting",
                            norwegian: "Hviler"
                        ),
                        systemImage:
                            "timer"
                    )
                }
            }
            .font(.caption)
            .foregroundStyle(
                .secondary
            )
        }

        if let exercises =
                state.payload
                    .exercises,
           !exercises.isEmpty {
            DisclosureGroup(
                ATHLTHLocalization.choose(
                    english:
                        "All exercises & sets",
                    norwegian:
                        "Alle øvelser og sett"
                )
            ) {
                VStack(
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(
                        Array(
                            exercises
                                .enumerated()
                        ),
                        id:
                            \.offset
                    ) {
                        _,
                        exercise in
                        VStack(
                            alignment:
                                .leading,
                            spacing: 4
                        ) {
                            Text(
                                exercise.name
                            )
                            .font(
                                .caption
                                    .weight(
                                        exercise
                                            .current
                                            ? .bold
                                            : .semibold
                                    )
                            )
                            .foregroundStyle(
                                exercise.current
                                    ? ATHLTHTheme
                                        .vitality
                                    : ATHLTHTheme
                                        .primaryText
                            )

                            Text(
                                setSummary(
                                    exercise
                                        .sets
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(
                                .secondary
                            )
                        }
                    }
                }
                .padding(.top, 8)
            }
            .font(
                .caption
                    .weight(.semibold)
            )
        }
    }

    private func cardioStateContent(
        _ state:
            SocialWorkoutLiveStateRecord
    ) -> some View {
        HStack(spacing: 16) {
            compactMetric(
                title:
                    ATHLTHLocalization.choose(
                        english:
                            "DISTANCE",
                        norwegian:
                            "DISTANSE"
                    ),
                value:
                    state.payload
                        .distanceMeters
                        .map {
                            String(
                                format:
                                    "%.2f km",
                                $0 /
                                    1_000
                            )
                        } ??
                    "—"
            )

            compactMetric(
                title:
                    ATHLTHLocalization.choose(
                        english: "TIME",
                        norwegian: "TID"
                    ),
                value:
                    durationText(
                        state.payload
                            .elapsedSeconds
                    )
            )

            compactMetric(
                title:
                    ATHLTHLocalization.choose(
                        english: "PACE",
                        norwegian: "TEMPO"
                    ),
                value:
                    paceText(
                        state.payload
                            .paceSecondsPerKilometer
                    )
            )
        }
    }

    private func compactMetric(
        title: String,
        value: String
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 2
        ) {
            Text(title)
                .font(
                    .system(
                        size: 10,
                        weight: .bold
                    )
                ).minimumScaleFactor(0.8)
                .tracking(0.6)
                .foregroundStyle(
                    .secondary
                )

            Text(value)
                .font(
                    .caption
                        .weight(.bold)
                        .monospacedDigit()
                )
        }
        .frame(
            maxWidth:
                .infinity,
            alignment: .leading
        )
    }

    private var chatSection:
        some View {
        ATHLTHTrainTogetherSurface {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                HStack {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Workout chat",
                            norwegian: "Øktchat"
                        ),
                        systemImage:
                            "bubble.left.and.bubble.right.fill"
                    )
                    .font(
                        .headline
                    )

                    Spacer()

                    Button {
                        requestLocation()
                    } label: {
                        Image(
                            systemName:
                                "location.circle.fill"
                        )
                        .frame(
                            width: 34,
                            height: 34
                        )
                    }
                    .accessibilityLabel(
                        ATHLTHLocalization.choose(
                            english:
                                "Request location",
                            norwegian:
                                "Be om posisjon"
                        )
                    )
                }

                if companion.messages.isEmpty {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Chat, quick reactions and location requests stay inside this workout.",
                            norwegian:
                                "Chat, hurtigreaksjoner og posisjonsforespørsler hører kun til denne økten."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )
                } else {
                    VStack(spacing: 8) {
                        ForEach(
                            companion.messages
                                .suffix(30)
                        ) { message in
                            messageRow(
                                message
                            )
                        }
                    }
                }

                TrainTogetherQuickReplies(disabled: ownParticipant == nil) { option in
                    if TrainTogetherQuickReplies.reactions.contains(option) {
                        sendReaction(option)
                    } else {
                        sendPhrase(option)
                    }
                }

                HStack(spacing: 8) {
                    TextField(
                        ATHLTHLocalization.choose(
                            english:
                                "Message…",
                            norwegian:
                                "Melding…"
                        ),
                        text:
                            $messageText
                    )
                    .textFieldStyle(
                        .roundedBorder
                    )

                    Button {
                        sendMessage()
                    } label: {
                        Image(
                            systemName:
                                "arrow.up.circle.fill"
                        )
                        .font(.title2)
                    }
                    .disabled(
                        messageText
                            .trimmingCharacters(
                                in:
                                    .whitespacesAndNewlines
                            )
                            .isEmpty
                    )
                }
            }
        }
    }

    private func messageRow(
        _ message:
            SocialWorkoutMessageRecord
    ) -> some View {
        HStack(
            alignment: .top,
            spacing: 8
        ) {
            Image(
                systemName:
                    message.kind ==
                        "location_request"
                        ? "location.fill"
                        : message.kind ==
                            "reaction"
                            ? "sparkles"
                            : "bubble.left.fill"
            )
            .font(.caption)
            .foregroundStyle(
                message.kind ==
                    "location_request"
                    ? ATHLTHTheme
                        .premiumGold
                    : ATHLTHTheme
                        .vitality
            )
            .frame(
                width: 22
            )

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                HStack {
                    Text(
                        message
                            .senderDisplayName
                    )
                    .font(
                        .caption
                            .weight(
                                .semibold
                            )
                    )

                    Spacer()

                    Text(
                        message.createdAt,
                        style: .time
                    )
                    .font(.caption2)
                    .foregroundStyle(
                        .secondary
                    )
                }

                if let body =
                        message.body {
                    Text(body)
                        .font(.caption)
                }
            }
        }
        .padding(
            .vertical,
            3
        )
    }

    private func sendMessage() {
        guard
            let userID =
                social.currentUserID,
            let participant =
                ownParticipant
        else {
            return
        }

        let text =
            messageText
        messageText = ""

        Task {
            await companion.sendText(
                text,
                sessionID:
                    sessionID,
                senderID:
                    userID,
                displayName:
                    participant
                        .displayNameSnapshot
            )
        }
    }

    /// Sends a ready-made phrase without touching what is being typed.
    private func sendPhrase(_ text: String) {
        guard let userID = social.currentUserID, let participant = ownParticipant else { return }
        Task {
            await companion.sendText(text, sessionID: sessionID, senderID: userID,
                                     displayName: participant.displayNameSnapshot)
        }
    }

    private func sendReaction(
        _ reaction: String
    ) {
        guard
            let userID =
                social.currentUserID,
            let participant =
                ownParticipant
        else {
            return
        }

        Task {
            await companion.sendReaction(
                reaction,
                sessionID:
                    sessionID,
                senderID:
                    userID,
                displayName:
                    participant
                        .displayNameSnapshot
            )
        }
    }

    private func requestLocation() {
        guard
            let userID =
                social.currentUserID,
            let participant =
                ownParticipant
        else {
            return
        }

        Task {
            await companion
                .requestLocation(
                    sessionID:
                        sessionID,
                    senderID:
                        userID,
                    displayName:
                        participant
                            .displayNameSnapshot
                )
        }
    }

    private func setSummary(
        _ sets:
            [SocialWorkoutLiveSetSnapshot]
    ) -> String {
        let completed =
            sets.filter {
                $0.completed
            }

        guard !completed.isEmpty
        else {
            return ATHLTHLocalization.choose(
                english:
                    "No completed sets yet",
                norwegian:
                    "Ingen fullførte sett ennå"
            )
        }

        return completed
            .map { set in
                var components:
                    [String] = []

                if let reps =
                        set.reps {
                    components.append(
                        "\(reps) reps"
                    )
                }

                if let weight =
                        set
                            .weightKilograms {
                    components.append(
                        String(
                            format:
                                "%.1f kg",
                            weight
                        )
                    )
                }

                return components
                    .isEmpty
                    ? ATHLTHLocalization.choose(
                        english:
                            "Completed",
                        norwegian:
                            "Fullført"
                    )
                    : components
                        .joined(
                            separator:
                                " × "
                        )
            }
            .joined(
                separator: " · "
            )
    }

    private func durationText(
        _ seconds: Double?
    ) -> String {
        guard let seconds else {
            return "—"
        }

        let value =
            max(
                Int(
                    seconds
                        .rounded()
                ),
                0
            )
        let minutes =
            value / 60
        let remainder =
            value % 60

        return String(
            format:
                "%d:%02d",
            minutes,
            remainder
        )
    }

    private func paceText(
        _ seconds: Double?
    ) -> String {
        guard
            let seconds,
            seconds.isFinite,
            seconds > 0
        else {
            return "—"
        }

        let value =
            Int(
                seconds
                    .rounded()
            )

        return String(
            format:
                "%d:%02d/km",
            value / 60,
            value % 60
        )
    }
}


/// A foreground iPhone relay for the active shared recording only. Reuses
/// authoritative social state; does not download chat or send private pace.
@MainActor
enum ATHLTHSharedWatchProgressRelay {
    static func snapshot(sessionID: UUID, ownerID: UUID, social: SocialStore) async -> WatchSharedWorkoutProgress? {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == ownerID,
              social.recordingWorkoutSessionID == sessionID else { return nil }
        do {
            try await social.refreshWorkoutLobby(sessionID: sessionID, promoteToActive: false)
            let rows: [SocialWorkoutLiveStateRecord] = try await client.from("social_workout_live_states")
                .select().eq("session_id", value: sessionID).limit(12).execute().value
            guard !Task.isCancelled, client.auth.currentUser?.id == ownerID,
                  social.recordingWorkoutSessionID == sessionID,
                  let session = social.workoutSessions.first(where: { $0.id == sessionID }) else { return nil }
            let participants = social.workoutParticipants.filter {
                $0.sessionID == sessionID && ($0.state == .creator || $0.state == .accepted)
            }
            guard let start = participants.first(where: { $0.userID == ownerID })?.workoutStartedAt,
                  participants.count > 1 else { return nil }
            let target = session.invitePayload?.workout.targetDistanceKilometers
                ?? session.invitePayload?.route?.distanceKilometers
            let people = participants.sorted {
                if $0.userID == ownerID { return $1.userID != ownerID }
                if $1.userID == ownerID { return false }
                return $0.userID.uuidString < $1.userID.uuidString
            }.prefix(8).map { person -> WatchSharedWorkoutProgress.Person in
                let state = rows.first { $0.userID == person.userID }
                let payload = state?.payload
                let progress = payload?.progress ?? payload?.exercises.flatMap(SocialWorkoutProgress.strength)
                let fraction: Double?
                if person.workoutFinishedAt != nil {
                    // Ending early is not necessarily reaching the goal.
                    fraction = progress?.fraction ?? distanceFraction(payload?.distanceMeters, target)
                } else if person.workoutStartedAt == nil {
                    fraction = 0
                } else {
                    fraction = distanceFraction(payload?.distanceMeters, target) ?? progress?.fraction
                }
                return .init(id: person.userID,
                    name: person.userID == ownerID ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : String(person.displayNameSnapshot.prefix(40)),
                    fraction: fraction,
                    exercise: payload?.progressItems?.first(where: { $0.current })?.title ?? payload?.exercises?.first(where: { $0.current })?.name ?? payload?.currentTitle,
                    completed: progress?.completed, total: progress?.total,
                    finished: person.workoutFinishedAt != nil, started: person.workoutStartedAt != nil,
                    updatedAt: state?.updatedAt)
            }
            return .init(ownerID: ownerID, sessionID: sessionID, ownStartedAt: start, updatedAt: Date(), people: Array(people))
        } catch { return nil }
    }

    private static func distanceFraction(_ meters: Double?, _ kilometers: Double?) -> Double? {
        guard let meters, let kilometers, meters.isFinite, kilometers.isFinite,
              kilometers > 0, meters >= 0 else { return nil }
        return min(1, meters / (kilometers * 1000))
    }
}


// The same preference follows the planned source into its recording room.
// No device-local default can grant permission on another device.
struct SharedWorkoutDetailConsent: Codable, Equatable {
    let sourceID: UUID
    let userID: UUID
    var shareDetails: Bool
    var sharePulse: Bool? = nil
    enum CodingKeys: String, CodingKey {
        case sourceID = "source_id", userID = "user_id", shareDetails = "share_details", sharePulse = "share_pulse"
    }
}

@MainActor
enum SharedWorkoutDetailConsentStore {
    private struct SourceParameters: Encodable { let p_session_id: UUID }

    static func canSharePulse(sessionID: UUID, userID: UUID) async -> Bool {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == userID else { return false }
        do {
            let allowed: Bool = try await client.rpc("shared_workout_pulse_allowed",
                params: SourceParameters(p_session_id: sessionID)).execute().value
            return !Task.isCancelled && client.auth.currentUser?.id == userID && allowed
        } catch { return false }
    }

    static func canShare(sessionID: UUID, userID: UUID) async -> Bool {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == userID else { return false }
        do {
            let allowed: Bool = try await client.rpc("shared_workout_details_allowed",
                params: SourceParameters(p_session_id: sessionID)).execute().value
            return !Task.isCancelled && client.auth.currentUser?.id == userID && allowed
        } catch { return false }
    }
}

enum SharedWorkoutReactionNotificationPreference {
    static func key(_ userID: UUID) -> String { "sharedReactionNotifications." + userID.uuidString.lowercased() }
    static func enabled(userID: UUID) -> Bool { UserDefaults.standard.bool(forKey: key(userID)) }
    static func set(_ enabled: Bool, userID: UUID) { UserDefaults.standard.set(enabled, forKey: key(userID)) }
}

struct SharedWorkoutDetailConsentCard: View {
    let sourceID: UUID
    let userID: UUID
    @State private var enabled = false
    @State private var pulseEnabled = false
    @State private var reactionNotificationsEnabled = false
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?
    private var client: SupabaseClient { SupabaseEnvironment.client }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 8) {
            Label(tr("Sharing in this workout", "Deling i fellesøkten"), systemImage: "lock.shield")
                .font(.headline)
            Toggle(isOn: Binding(get: { enabled }, set: { value in
                Task { await save(details: value, pulse: nil) }
            })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Share my training details", "Del mine treningsdetaljer")).font(.subheadline.weight(.medium))
                    Text(tr("Weights, repetitions and set results. Exercise and set progress is shared regardless.",
                            "Vekt, repetisjoner og settresultater. Fremdrift per øvelse og sett deles uansett."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.tint(ATHLTHTrainTogetherDesign.accent).disabled(!loaded || saving)
            Toggle(isOn: Binding(get: { pulseEnabled }, set: { value in
                Task { await save(details: nil, pulse: value) }
            })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Share my live heart rate", "Del min livepuls")).font(.subheadline.weight(.medium))
                    Text(tr("Only current sensor readings with accepted workout participants. Off by default.",
                            "Kun ferske sensormålinger med godkjente deltakere. Av som standard."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.tint(ATHLTHTrainTogetherDesign.accent).disabled(!loaded || saving)
            Toggle(isOn: Binding(get: { reactionNotificationsEnabled }, set: { value in
                guard client.auth.currentUser?.id == userID else { return }
                SharedWorkoutReactionNotificationPreference.set(value, userID: userID)
                reactionNotificationsEnabled = value
            })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Reaction notifications", "Reaksjonsvarsler")).font(.subheadline.weight(.medium))
                    Text(tr("Show a brief emoji while training, with a discreet haptic on a connected Watch. Applies on this device.",
                            "Vis en kort emoji under trening, med diskret vibrasjon på tilkoblet klokke. Gjelder denne enheten."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.tint(ATHLTHTrainTogetherDesign.accent)
            if !loaded && error == nil { ProgressView().controlSize(.small) }
            if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
        }
        .task(id: sourceID.uuidString + userID.uuidString) {
            reactionNotificationsEnabled = SharedWorkoutReactionNotificationPreference.enabled(userID: userID)
            await load()
        }
    }

    @MainActor private func load() async {
        guard client.auth.currentUser?.id == userID else { return }
        do {
            let rows: [SharedWorkoutDetailConsent] = try await client.from("shared_workout_detail_consents")
                .select().eq("source_id", value: sourceID).eq("user_id", value: userID).limit(1).execute().value
            guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
            enabled = rows.first?.shareDetails ?? false
            pulseEnabled = rows.first?.sharePulse ?? false
            loaded = true
            error = nil
        } catch { self.error = tr("Sharing settings are unavailable.", "Delingsinnstillinger er ikke tilgjengelige.") }
    }

    private struct PreferenceWrite: Encodable {
        let p_source_id: UUID
        let p_details: Bool?
        let p_pulse: Bool?
        enum CodingKeys: String, CodingKey { case p_source_id, p_details, p_pulse }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(p_source_id, forKey: .p_source_id)
            try c.encode(p_details, forKey: .p_details)
            try c.encode(p_pulse, forKey: .p_pulse)
        }
    }

    @MainActor private func save(details: Bool?, pulse: Bool?) async {
        guard loaded, !saving, client.auth.currentUser?.id == userID else { return }
        saving = true
        defer { saving = false }
        do {
            try await client.rpc("set_shared_workout_detail_preferences",
                params: PreferenceWrite(p_source_id: sourceID, p_details: details, p_pulse: pulse)).execute()
            guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
            await load()
        } catch { self.error = tr("Could not change sharing. Try again.", "Kunne ikke endre deling. Prøv igjen.") }
    }
}

// Match across participants by recipe occurrence, not name or reordered index.
// Unknown/locally added occurrences are intentionally displayed separately.
struct SharedWorkoutExerciseOverview: View {
    let states: [SocialWorkoutLiveStateRecord]
    let viewerID: UUID
    var finished = false
    @StateObject private var reactions = WorkoutSocialReactionStore()
    @State private var selectedAthleteID: UUID?
    private var contextID: UUID? { states.first?.sessionID }
    private var roomStates: [SocialWorkoutLiveStateRecord] {
        states.filter { $0.sessionID == contextID }
    }
    private var visibleStates: [SocialWorkoutLiveStateRecord] {
        guard let selectedAthleteID, roomStates.contains(where: { $0.userID == selectedAthleteID }) else { return roomStates }
        return roomStates.filter { $0.userID == selectedAthleteID }
    }
    private var athleteOptions: [SocialWorkoutLiveStateRecord] {
        roomStates.sorted { lhs, rhs in
            if lhs.userID == viewerID { return rhs.userID != viewerID }
            if rhs.userID == viewerID { return false }
            return lhs.displayNameSnapshot.localizedCaseInsensitiveCompare(rhs.displayNameSnapshot) == .orderedAscending
        }
    }
    private struct Entry: Identifiable {
        let state: SocialWorkoutLiveStateRecord
        let exercise: SocialWorkoutLiveExerciseSnapshot
        var id: UUID { state.userID }
    }
    private struct Row: Identifiable {
        let id: String
        let name: String
        var entries: [Entry]
    }
    private var rows: [Row] {
        var result: [Row] = []
        for state in visibleStates.sorted(by: { ($0.userID == viewerID ? 0 : 1, $0.userID.uuidString) < ($1.userID == viewerID ? 0 : 1, $1.userID.uuidString) }) {
            for exercise in state.payload.exercises ?? [] {
                let key = exercise.occurrenceID?.uuidString ?? state.userID.uuidString + ":" +
                    (exercise.localExerciseID?.uuidString ?? String(exercise.exerciseIndex))
                if let index = result.firstIndex(where: { $0.id == key }) {
                    if !result[index].entries.contains(where: { $0.id == state.userID }) {
                        result[index].entries.append(Entry(state: state, exercise: exercise))
                    }
                } else {
                    result.append(Row(id: key, name: exercise.name, entries: [Entry(state: state, exercise: exercise)]))
                }
            }
        }
        return result
    }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    var body: some View {
        let stageStates = visibleStates.filter {
            ($0.payload.exercises ?? []).isEmpty && !($0.payload.progressItems ?? []).isEmpty
        }
        if !rows.isEmpty || !stageStates.isEmpty {
            ATHLTHTrainTogetherSurface(spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Label(tr("Exercise progress", "Øktoversikt sammen"), systemImage: "list.bullet.rectangle")
                        .font(.headline)
                    Spacer(minLength: 4)
                    if athleteOptions.count > 1 {
                        Menu {
                            Button { selectedAthleteID = nil } label: {
                                if selectedAthleteID == nil {
                                    Label(tr("All", "Alle"), systemImage: "checkmark")
                                } else { Text(tr("All", "Alle")) }
                            }
                            ForEach(athleteOptions) { athlete in
                                Button { selectedAthleteID = athlete.userID } label: {
                                    let name = athlete.userID == viewerID ? tr("You", "Deg") : athlete.displayNameSnapshot
                                    if selectedAthleteID == athlete.userID { Label(name, systemImage: "checkmark") }
                                    else { Text(name) }
                                }
                            }
                        } label: {
                            Label(tr("Athletes", "Deltakere"), systemImage: "line.3.horizontal.decrease")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        }
                    }
                }
                if let athlete = athleteOptions.first(where: { $0.userID == selectedAthleteID }) {
                    Text(athlete.userID == viewerID ? tr("Showing your progress", "Viser din fremdrift") : athlete.displayNameSnapshot)
                        .font(.caption).foregroundStyle(.secondary)
                }
                // Interval indices are local to each timeline. Never match
                // two stages by index when athletes may edit their own plans.
                ForEach(stageStates) { state in
                    let stale = !finished && Date().timeIntervalSince(state.updatedAt) > 20
                    let items = state.payload.progressItems ?? []
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text(state.userID == viewerID ? tr("You", "Deg") : state.displayNameSnapshot)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if stale {
                                Label(tr("Last known", "Sist kjent"), systemImage: "clock")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            let work = items.filter { $0.phase != "recovery" && $0.phase != "rest" }
                            Text("\(work.filter(\.completed).count)/\(work.count)")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if let current = items.first(where: { $0.current }), !stale {
                            Label(current.title, systemImage: "play.circle.fill")
                                .font(.caption.weight(.medium)).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        }
                        ForEach(items) { item in
                            HStack(spacing: 8) {
                                let pause = item.phase == "recovery" || item.phase == "rest"
                                Image(systemName: item.completed ? "checkmark.circle.fill" :
                                      item.current && !stale ? (pause ? "pause.circle.fill" : "play.circle.fill") : "circle")
                                    .foregroundStyle(item.completed || (item.current && !stale) ?
                                        ATHLTHTrainTogetherDesign.accent : Color.secondary)
                                Text(item.title).font(.caption)
                                Spacer()
                                Text(item.completed ? tr("Completed", "Fullført") :
                                     item.current && !stale ? (pause ? tr("Recovery", "Pause") : tr("Current", "Pågår")) : tr("Not completed", "Ikke fullført"))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(12)
                    .background(ATHLTHTrainTogetherDesign.accentSoft.opacity(0.4),
                                in: RoundedRectangle(cornerRadius: 12))
                }
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 9) {
                        Text(row.name).font(.subheadline.weight(.semibold))
                        ForEach(row.entries) { entry in
                            let state = entry.state, exercise = entry.exercise
                            let stale = !finished && Date().timeIntervalSince(state.updatedAt) > 20
                            DisclosureGroup {
                                ForEach(exercise.sets, id: \.number) { set in
                                    HStack(spacing: 8) {
                                        let skipped = set.resolved == true && !set.completed
                                        Image(systemName: set.completed ? "checkmark.circle.fill" : skipped ? "minus.circle" :
                                              set.current == true && !stale ? "play.circle.fill" : "circle")
                                            .foregroundStyle(set.completed || (set.current == true && !stale && !skipped) ?
                                                ATHLTHTrainTogetherDesign.accent : .secondary)
                                        Text(tr("Set", "Sett") + " \(set.number)")
                                        Spacer()
                                        // Never present a planned load as an actual result.
                                        if set.completed {
                                            if let weight = set.weightKilograms {
                                                Text(weight.formatted(.number.precision(.fractionLength(0...2))) + " kg")
                                            }
                                            if let reps = set.reps { Text("\(reps) reps") }
                                            if let duration = set.durationSeconds { Text("\(duration) s") }
                                        } else if !skipped {
                                            if set.plannedWeightKilograms != nil || set.plannedReps != nil {
                                                Text(tr("Plan", "Plan")).foregroundStyle(.secondary)
                                            }
                                            if let weight = set.plannedWeightKilograms {
                                                Text(weight.formatted(.number.precision(.fractionLength(0...2))) + " kg")
                                            }
                                            if let reps = set.plannedReps { Text("\(reps) reps") }
                                        }
                                        if skipped {
                                            Text(tr("Skipped", "Hoppet over")).foregroundStyle(.secondary)
                                        } else if set.current == true && !set.completed && !stale {
                                            Text(tr("Current", "Pågår")).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                                        }
                                    }.font(.caption.monospacedDigit())
                                    if set.completed, let setID = set.setID {
                                        WorkoutSocialReactionBar(store: reactions, scope: "shared", contextID: state.sessionID,
                                            targetKind: "set", targetID: setID, targetUserID: state.userID, viewerID: viewerID)
                                    }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(state.userID == viewerID ? tr("You", "Deg") : state.displayNameSnapshot)
                                        Spacer()
                                        if stale { Text(tr("Last known", "Sist kjent")) }
                                        else if exercise.current {
                                            Text(state.payload.isResting == true ? tr("Resting", "Hviler") : tr("Current", "Pågår"))
                                                .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                                        }
                                        Text("\(exercise.sets.filter(\.completed).count)/\(exercise.sets.count)")
                                            .monospacedDigit()
                                    }.font(.caption)
                                    HStack(spacing: 3) {
                                        ForEach(exercise.sets.prefix(24), id: \.number) { set in
                                            Capsule().fill(set.completed ? ATHLTHTrainTogetherDesign.accent :
                                                set.resolved == true ? Color.secondary.opacity(0.36) :
                                                set.current == true && !stale ? ATHLTHTrainTogetherDesign.accent.opacity(0.45) :
                                                Color.secondary.opacity(0.16))
                                                .frame(height: 6)
                                        }
                                    }
                                }
                            }.tint(ATHLTHTrainTogetherDesign.accent)
                            if !exercise.sets.isEmpty, exercise.sets.allSatisfy(\.completed), let exerciseID = exercise.localExerciseID {
                                WorkoutSocialReactionBar(store: reactions, scope: "shared", contextID: state.sessionID,
                                    targetKind: "exercise", targetID: exerciseID, targetUserID: state.userID, viewerID: viewerID)
                            }
                        }
                    }
                    if row.id != rows.last?.id { Divider() }
                }
            }
            .task(id: contextID?.uuidString.appending(viewerID.uuidString)) {
                if let contextID { await reactions.watch(scope: "shared", contextID: contextID, viewerID: viewerID) }
            }
            .onChange(of: contextID) { _, _ in selectedAthleteID = nil }
            .onChange(of: viewerID) { _, _ in selectedAthleteID = nil }
        }
    }
}


struct SharedWorkoutActionContext: Equatable {
    let sourceID: UUID
    let sessionID: UUID?
    let userID: UUID
    let partnerID: UUID
    let partnerName: String

    @MainActor static func current(social: SocialStore, sessionID: UUID) -> Self? {
        guard let user = social.currentUserID,
              let room = social.workoutSessions.first(where: { $0.id == sessionID }),
              room.status == .active else { return nil }
        let members = social.workoutParticipants.filter {
            $0.sessionID == sessionID && ($0.state == .creator || $0.state == .accepted)
        }
        guard members.count == 2, members.contains(where: { $0.userID == user }),
              let partner = members.first(where: { $0.userID != user }) else { return nil }
        return Self(sourceID: room.invitePayload?.workout.id ?? sessionID, sessionID: sessionID,
                    userID: user, partnerID: partner.userID, partnerName: partner.displayNameSnapshot)
    }
}

// Account- and room-scoped local exit, independent of sheet lifetime.
@MainActor
enum SharedWorkoutClockExit {
    private static func key(_ context: SharedWorkoutActionContext) -> String {
        "sharedWorkoutClockExit." + context.userID.uuidString.lowercased()
    }
    static func contains(_ id: UUID, context: SharedWorkoutActionContext) -> Bool {
        guard let room = context.sessionID else { return false }
        return UserDefaults.standard.string(forKey: key(context)) == room.uuidString + ":" + id.uuidString
    }
    static func record(_ id: UUID, context: SharedWorkoutActionContext) {
        guard let room = context.sessionID else { return }
        record(id, roomID: room, userID: context.userID)
    }
    static func record(_ id: UUID, roomID: UUID, userID: UUID) {
        let key = "sharedWorkoutClockExit." + userID.uuidString.lowercased()
        UserDefaults.standard.set(roomID.uuidString + ":" + id.uuidString, forKey: key)
    }
}

struct SharedWorkoutActionPayload: Codable, Equatable {
    var title: String
    var order: [UUID]? = nil
    var exerciseID: UUID? = nil
    var sets: Int? = nil
    var reps: Int? = nil
    var targetKind: StrengthExerciseTargetKind? = nil
    var duration: Int? = nil
    var rest: Int? = nil
    var warmUpSets: Int? = nil
    var openEnded: Bool? = nil
    var metric: String? = nil
    var target: Double? = nil
    var competitionOccurrenceID: UUID? = nil
    var competitionCardioBasis: String? = nil
    var cardioBoundary: SharedWorkoutCardioBoundary? = nil
    var automaticCardioConsent: SharedCardioAutomaticConsent? = nil
    /// Every working set of the workout counts, not one linked exercise.
    var wholeWorkout: Bool? = nil
    /// What a shared target adds up: "volume" or "reps".
    var teamBasis: String? = nil
}

struct SharedWorkoutAction: Codable, Equatable, Identifiable {
    let id: UUID
    let sourceID: UUID
    let sessionID: UUID?
    let senderID: UUID
    let recipientID: UUID
    let kind: String
    let payload: SharedWorkoutActionPayload
    let status: String
    var respondedAt: Date? = nil
    enum CodingKeys: String, CodingKey {
        case id, kind, payload, status
        case sourceID = "source_id", sessionID = "session_id", senderID = "sender_id", recipientID = "recipient_id"
        case respondedAt = "responded_at"
    }
    var isOrder: Bool { kind == "sync" || kind == "station" }
    var isClock: Bool { kind == "clock" }

    // Include the eight-second agreed start and a grace period for the last
    // in-flight boundary check. A new request still needs partner consent.
    func clockCanBeReplaced(at now: Date) -> Bool {
        guard isClock, status == "accepted", let accepted = respondedAt,
              let duration = payload.duration, (5...7200).contains(duration) else { return false }
        return now.timeIntervalSince(accepted) >= Double(duration + 11)
    }
}

/// An unavailable network read is not consent to end a shared order.
enum SharedWorkoutOrderRefreshPolicy {
    enum Decision: Equatable {
        case retain
        case clear
        case apply(SharedWorkoutAction)
    }

    static func decision(actions: [SharedWorkoutAction]?, phoneRecording: Bool) -> Decision {
        guard phoneRecording else { return .clear }
        guard let actions else { return .retain }
        guard let action = actions.first(where: { $0.isOrder && $0.status == "accepted" }),
              let order = action.payload.order, !order.isEmpty,
              Set(order).count == order.count else { return .clear }
        return .apply(action)
    }
}

@MainActor
enum SharedWorkoutActionAPI {
    private static var client: SupabaseClient { SupabaseEnvironment.client }

    static func load(_ context: SharedWorkoutActionContext) async throws -> [SharedWorkoutAction] {
        guard client.auth.currentUser?.id == context.userID else { throw CancellationError() }
        let rows: [SharedWorkoutAction] = try await client.from("shared_workout_actions")
            .select().eq("source_id", value: context.sourceID)
            .order("created_at", ascending: false).limit(100).execute().value
        guard !Task.isCancelled, client.auth.currentUser?.id == context.userID else { throw CancellationError() }
        return rows.filter { action in
            (action.sessionID == context.sessionID || (action.sessionID == nil && action.kind == "competition")) &&
            (action.senderID == context.userID && action.recipientID == context.partnerID ||
             action.recipientID == context.userID && action.senderID == context.partnerID)
        }
    }

    static func propose(_ context: SharedWorkoutActionContext, kind: String, payload: SharedWorkoutActionPayload,
                        id: UUID = UUID()) async throws -> SharedWorkoutAction {
        guard client.auth.currentUser?.id == context.userID else { throw CancellationError() }
        let action = SharedWorkoutAction(id: id, sourceID: context.sourceID, sessionID: context.sessionID,
            senderID: context.userID, recipientID: context.partnerID, kind: kind, payload: payload, status: "pending")
        do {
            try await client.from("shared_workout_actions").insert(action).execute()
        } catch {
            // Network retries keep the same request identity.
            let existing = try await load(context)
            guard existing.contains(where: { $0.id == id && $0.senderID == context.userID &&
                $0.kind == kind && $0.payload == payload }) else { throw error }
        }
        guard !Task.isCancelled, client.auth.currentUser?.id == context.userID else { throw CancellationError() }
        return action
    }

    static func respond(_ context: SharedWorkoutActionContext, action: SharedWorkoutAction, status: String) async throws {
        guard client.auth.currentUser?.id == context.userID, action.sourceID == context.sourceID,
              action.sessionID == context.sessionID || (action.sessionID == nil && action.kind == "competition"),
              (action.senderID == context.userID && action.recipientID == context.partnerID ||
               action.recipientID == context.userID && action.senderID == context.partnerID) else { throw CancellationError() }
        try await client.from("shared_workout_actions").update(["status": status])
            .eq("id", value: action.id).eq("status", value: action.status).execute()
        let latest = try await load(context)
        guard latest.contains(where: { $0.id == action.id && $0.status == status }) else {
            throw NSError(domain: "ATHLTH.SharedWorkout", code: 409,
                userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "The request changed. Refresh and try again.", norwegian: "Forespørselen er endret. Oppdater og prøv igjen.")])
        }
    }
}

// Content-free, private invalidation follows the direct-message transport.
// Raw DELETE events bypass Postgres Changes RLS, so never publish these tables.
@MainActor
enum SharedWorkoutRealtime {
    static func watch(kind: String, contextID: UUID, viewerID: UUID,
                      onChange: @escaping @MainActor () async -> Void) async {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == viewerID, !Task.isCancelled else { return }
        let topic = "athlth-shared:\(viewerID.uuidString.lowercased()):\(kind):\(contextID.uuidString.lowercased())"
        let channel = await client.channel(topic) { $0.isPrivate = true }
        let changes = await channel.broadcastStream(event: "refresh")
        do {
            try await channel.subscribeWithError()
            if !Task.isCancelled, client.auth.currentUser?.id == viewerID { await onChange() }
            for await _ in changes {
                guard !Task.isCancelled, client.auth.currentUser?.id == viewerID else { break }
                await onChange()
            }
        } catch {
            // Polling remains authoritative when private Realtime is unavailable.
        }
        await channel.unsubscribe()
    }
}

// All mutations of the recorder still go through StrengthWorkoutStore.
struct SharedWorkoutActionPanel: View {
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase
    let context: SharedWorkoutActionContext
    var plannedCardio = false
    var resultsOnly = false
    var competitionsOnly = false
    @State private var actions: [SharedWorkoutAction] = []
    @StateObject private var companion = SocialWorkoutCompanionStore()
    @State private var working = false
    @State private var error: String?
    @State private var loaded = false
    @State private var actionRefreshGeneration = 0
    @State private var showingExercisePicker = false
    @State private var pickedExercise: ExerciseLibraryEntry?
    @State private var exerciseSets = 3
    @State private var exerciseReps = 10
    @State private var showingCompetition = false
    @State private var competitionTitle = ""
    @State private var competitionMetric = "reps"
    @State private var competitionTarget = 10.0
    @State private var competitionOccurrenceID: UUID?
    @State private var useCardioTotals = false
    @State private var clockTitle = ""
    @State private var clockSeconds = 60
    @State private var showingClockEditor = false
    @State private var replacingClockID: UUID?
    @State private var locallyStoppedClocks: Set<UUID> = []
    @State private var lastActionFetchAt: Date?

    private var bothRecording: Bool {
        guard let room = context.sessionID else { return false }
        return [context.userID, context.partnerID].allSatisfy { user in
            social.workoutParticipants.contains { $0.sessionID == room && $0.userID == user &&
                $0.workoutStartedAt != nil && $0.workoutFinishedAt == nil && $0.launchFailedAt == nil }
        }
    }

    private var currentClock: SharedWorkoutAction? {
        actions.first { $0.isClock && ["pending","accepted"].contains($0.status) }
    }

    private var ownCardioWorkout: PhoneWorkout? {
        guard let room = context.sessionID, social.recordingWorkoutSessionID == room,
              phoneWorkout.recordingAccountID == context.userID,
              let workout = phoneWorkout.active, workout.supportsSharedCardioWaiting else { return nil }
        return workout
    }

    private var commonCardioBoundary: SharedWorkoutCardioBoundary? {
        guard let room = context.sessionID, social.recordingWorkoutSessionID == room,
              bothRecording else { return nil }
        let fresh = companion.liveStates.filter {
            $0.sessionID == room && Date().timeIntervalSince($0.updatedAt) <= 12
        }
        guard let own = fresh.first(where: { $0.userID == context.userID })?.payload.readyCardioBoundary,
              let peer = fresh.first(where: { $0.userID == context.partnerID })?.payload.readyCardioBoundary,
              own.completedStage != nil, own == peer else { return nil }
        return own
    }

    private var isCardio: Bool {
        if plannedCardio { return true }
        guard let id = context.sessionID,
              let room = social.workoutSessions.first(where: { $0.id == id }) else { return false }
        return [WorkoutKind.running.rawValue, WorkoutKind.walking.rawValue].contains(room.workoutKind)
    }
    private var cardioBasis: String? {
        guard isCardio, useCardioTotals else { return nil }
        switch competitionMetric {
        case "distance", "cooperative": return "distance"
        case "precision": return "duration"
        default: return nil
        }
    }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var ownWorkout: StrengthWorkoutLog? {
        guard let id = context.sessionID, social.recordingWorkoutSessionID == id else { return nil }
        return strength.activeWorkout
    }
    private var competitionExercises: [StrengthExerciseLog] {
        guard let ownWorkout, let partner = companion.liveStates.first(where: {
            $0.sessionID == context.sessionID && $0.userID == context.partnerID
        }), Date().timeIntervalSince(partner.updatedAt) <= 20 else { return [] }
        let occurrences = Set((partner.payload.exercises ?? []).compactMap(\.occurrenceID))
        return ownWorkout.exercises.filter {
            $0.groupID == nil && $0.isEmbeddedRunningInterval != true &&
            $0.sharedOccurrenceID.map { occurrences.contains($0) } == true
        }
    }
    private var loserPicks: Bool {
        social.workoutSessions.first { $0.id == context.sessionID }?
            .invitePayload?.workout.sharedRules.loserPicks == true
    }
    private var maySuggestExercise: Bool {
        guard let room = social.workoutSessions.first(where: { $0.id == context.sessionID }) else { return true }
        return room.creatorID == context.userID || room.invitePayload?.workout.sharedRules.newExercises != "organizer"
    }
    private var orderAction: SharedWorkoutAction? { actions.first { $0.isOrder && ["pending","accepted"].contains($0.status) } }
    private var commonOrder: [UUID] {
        guard let workout = ownWorkout, workout.captureDevice == .iPhone else { return [] }
        let partner = companion.liveStates.first { $0.userID == context.partnerID && $0.sessionID == context.sessionID }
        guard let partner, Date().timeIntervalSince(partner.updatedAt) <= 20 else { return [] }
        let remote = partner.payload.exercises ?? []
        let remaining = remote.filter { exercise in
            exercise.sets.contains { !($0.resolved ?? $0.completed) }
        }
        var order: [UUID] = []
        for exercise in workout.exercises {
            guard !exercise.isCompleted, let occurrence = exercise.sharedOccurrenceID,
                  !order.contains(occurrence), exercise.isEmbeddedRunningInterval != true,
                  let match = remaining.first(where: { $0.occurrenceID == occurrence }) else { continue }
            if let groupID = exercise.groupID {
                let group = workout.exercises.filter { $0.groupID == groupID }
                let ids = group.compactMap(\.sharedOccurrenceID)
                let peerGroup = remote.filter { $0.groupID == groupID }.sorted { $0.exerciseIndex < $1.exerciseIndex }
                // Do not negotiate half a group or mismatch station order.
                // Both complete recipes must still have unresolved slots.
                guard ids.count == group.count, ids == peerGroup.compactMap(\.occurrenceID),
                      group.allSatisfy({ !$0.isCompleted }),
                      peerGroup.allSatisfy({ $0.syncEligible == true && $0.groupStyle == exercise.groupStyle?.rawValue &&
                          $0.sets.contains { !($0.resolved ?? $0.completed) } }),
                      StrengthWorkoutStore.validSharedExecutionOrder(ids, exercises: workout.exercises)
                else { continue }
                order.append(contentsOf: ids)
            } else if match.groupID == nil,
                      StrengthWorkoutStore.validSharedExecutionOrder([occurrence], exercises: workout.exercises) {
                order.append(occurrence)
            }
        }
        return StrengthWorkoutStore.validSharedExecutionOrder(order, exercises: workout.exercises) ? order : []
    }
    private var commonStations: [UUID] {
        commonOrder.filter { id in
            ownWorkout?.exercises.contains { $0.sharedOccurrenceID == id && $0.groupID == nil } == true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if context.sessionID != nil && !resultsOnly && !competitionsOnly {
                SharedWorkoutDetailConsentCard(sourceID: context.sourceID, userID: context.userID)
                SharedWorkoutExerciseOverview(states: companion.liveStates.filter { $0.sessionID == context.sessionID },
                                              viewerID: context.userID)
            }
            if ownWorkout != nil && !resultsOnly && !competitionsOnly {
                ATHLTHTrainTogetherSurface {
                    Label(tr("Training mode", "Gjennomføring"), systemImage: "link").font(.headline)
                    if let action = orderAction {
                        actionRow(action)
                        if action.status == "accepted" && strength.isFollowingSharedOrder {
                            if action.kind == "station", let occurrence = action.payload.order?.first {
                                let own = ownWorkout?.exercises.first { $0.sharedOccurrenceID == occurrence }
                                let partner = companion.liveStates.first { $0.userID == context.partnerID }
                                if let own, let partner, Date().timeIntervalSince(partner.updatedAt) <= 20,
                                   let remote = partner.payload.exercises?.first(where: { $0.occurrenceID == occurrence }) {
                                    let ownDone = own.sets.filter(\.isCompleted).count
                                    let partnerDone = remote.sets.filter(\.completed).count
                                    let myTurn = ownDone < partnerDone || (ownDone == partnerDone && action.senderID == context.userID)
                                    if !own.isCompleted && remote.sets.contains(where: { !$0.completed }) {
                                        Label(myTurn ? tr("Your turn", "Din tur") : tr("Partner’s turn", "Partnerens tur"),
                                              systemImage: "arrow.left.arrow.right")
                                            .font(.subheadline.weight(.medium)).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                                        Text(tr("Suggested turn based on completed sets. Your own recording remains in control.",
                                                "Anbefalt tur basert på fullførte sett. Du styrer fortsatt eget treningsopptak."))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            if let next = strength.nextSharedExercise {
                                Text(tr("Next shared exercise: ", "Neste fellesøvelse: ") + next.exercise.displayName)
                                    .font(.subheadline)
                                Button(tr("Go to shared exercise", "Gå til fellesøvelse")) {
                                    if !strength.selectExerciseForNow(next.id) {
                                        error = tr("Finish the current set before switching.", "Fullfør gjeldende sett før du bytter.")
                                    }
                                }.buttonStyle(.bordered)
                            } else {
                                Text(tr("Your shared exercises are done. End synchronization to continue freely.", "Dine fellesøvelser er ferdige. Avslutt synkronisering for å fortsette fritt."))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Label(tr("Free training", "Fri gjennomføring"), systemImage: "shuffle").font(.subheadline.weight(.medium))
                        Text(tr("Keep your own weights, reps and rest. Both must accept a shared order.",
                                "Behold egne vekter, repetisjoner og pauser. Begge må godta felles rekkefølge."))
                            .font(.caption).foregroundStyle(.secondary)
                        Button {
                            let order = commonOrder
                            Task { await propose("sync", .init(title: tr("Follow workout together", "Følg økten sammen"), order: order)) }
                        } label: {
                            Label(tr("Follow workout together", "Følg økten sammen"), systemImage: "link")
                                .frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                            .disabled(!loaded || working || commonOrder.isEmpty)
                        Menu {
                            ForEach(commonStations, id: \.self) { id in
                                if let exercise = ownWorkout?.exercises.first(where: { $0.sharedOccurrenceID == id }) {
                                    Button(exercise.exercise.displayName) {
                                        Task { await propose("station", .init(title: exercise.exercise.displayName, order: [id])) }
                                    }
                                }
                            }
                        } label: { Label(tr("Do one exercise together", "Ta én øvelse sammen"), systemImage: "arrow.left.arrow.right") }
                            .disabled(!loaded || working || commonStations.isEmpty)
                        Text(tr("Complete groups stay intact. Each athlete keeps their own round, pause and timer.",
                                "Hele treningsgrupper beholdes samlet. Hver deltaker beholder egen rundetid, pause og klokke."))
                            .font(.caption).foregroundStyle(.secondary)
                        if commonOrder.isEmpty {
                            Text(tr("Shared order requires fresh partner progress and matching unfinished exercises or complete groups on iPhone.",
                                    "Felles rekkefølge krever fersk partnerfremdrift og felles uferdige øvelser eller hele treningsgrupper på iPhone."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                ATHLTHTrainTogetherSurface {
                    Label(tr("Exercise suggestions", "Øvelsesforslag"), systemImage: "plus.circle").font(.headline)
                    if maySuggestExercise {
                        Button { showingExercisePicker = true } label: {
                            Label(tr("Suggest an exercise", "Foreslå øvelse"), systemImage: "person.2.badge.plus")
                        }.buttonStyle(.bordered).disabled(!loaded || working)
                    } else {
                        Text(tr("You agreed that only the organiser suggests new exercises. You can still add to your own workout.",
                                "Dere har avtalt at bare arrangøren foreslår nye øvelser. Du kan fortsatt legge til i din egen økt."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(actions.filter { $0.kind == "exercise" && ["pending","accepted"].contains($0.status) }) { action in
                        actionRow(action)
                        if action.status == "accepted" || action.senderID == context.userID {
                            if ownWorkout?.exercises.contains(where: { $0.sharedOccurrenceID == action.id }) != true {
                                Button(tr("Add to my workout", "Legg til i min økt")) { applyExercise(action) }
                                    .buttonStyle(.bordered).disabled(working)
                            }
                        }
                    }
                }
            }
            if context.sessionID != nil && !resultsOnly && !competitionsOnly {
                ATHLTHTrainTogetherSurface {
                    Label(tr("Shared interval clock", "Felles intervallklokke"), systemImage: "timer").font(.headline)
                    Text(tr("Agree on a countdown for a round, interval or rest. Your recording and its own timers stay independent.",
                            "Avtal en felles nedtelling for en runde, et intervall eller en pause. Treningsopptaket og egne klokker fortsetter uavhengig."))
                        .font(.caption).foregroundStyle(.secondary)
                    if let workout = ownCardioWorkout {
                        Toggle(isOn: Binding(get: {
                            phoneWorkout.active?.id == workout.id &&
                                phoneWorkout.active?.sharedCardioHoldAtBoundaries == true
                        }, set: { enabled in
                            guard social.currentUserID == context.userID,
                                  social.recordingWorkoutSessionID == context.sessionID else { return }
                            if !enabled, let clock = currentClock, clock.payload.cardioBoundary != nil {
                                SharedWorkoutClockExit.record(clock.id, context: context)
                                locallyStoppedClocks.insert(clock.id)
                                Task {
                                    if clock.status == "accepted" || clock.senderID == context.userID {
                                        try? await SharedWorkoutActionAPI.respond(context, action: clock, status: "cancelled")
                                    } else {
                                        try? await SharedWorkoutActionAPI.respond(context, action: clock, status: "declined")
                                    }
                                    await refresh()
                                }
                            }
                            if !phoneWorkout.setSharedCardioWaiting(enabled, workoutID: workout.id, userID: context.userID) {
                                error = tr("The workout changed. Try again.", "Økten er endret. Prøv igjen.")
                            }
                        })) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(tr("Wait at interval boundaries", "Vent ved intervallgrensene"))
                                    .font(.subheadline.weight(.medium))
                                Text(tr("Hold completed timed stages and warm-up for an agreed next start. Both must choose this if their plans advance automatically. Turn off to restore your own plan.",
                                        "Vent etter tidsstyrte drag og oppvarming til dere avtaler neste start. Begge må velge dette hvis øktene går videre automatisk. Slå av for å gå tilbake til egen plan."))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.tint(ATHLTHTrainTogetherDesign.accent).disabled(working)
                        if workout.sharedCardioHoldAtBoundaries == true {
                            Toggle(isOn: Binding(get: {
                                phoneWorkout.active?.id == workout.id && phoneWorkout.active?.automaticCardioConsentID != nil
                            }, set: { enabled in
                                guard social.currentUserID == context.userID,
                                      social.recordingWorkoutSessionID == context.sessionID else { return }
                                guard phoneWorkout.setAutomaticSharedCardio(enabled, workoutID: workout.id, userID: context.userID) else {
                                    error = tr("The workout changed. Try again.", "Økten er endret. Prøv igjen.")
                                    return
                                }
                                if !enabled, let clock = currentClock, clock.payload.automaticCardioConsent != nil {
                                    SharedWorkoutClockExit.record(clock.id, context: context)
                                    locallyStoppedClocks.insert(clock.id)
                                    Task {
                                        let status = clock.status == "pending" && clock.recipientID == context.userID ? "declined" : "cancelled"
                                        try? await SharedWorkoutActionAPI.respond(context, action: clock, status: status)
                                        await refresh()
                                    }
                                }
                            })) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tr("Automatic shared intervals", "Automatiske fellesintervaller"))
                                        .font(.subheadline.weight(.medium))
                                    Text(tr("Both must enable this on iPhone. Matching completed stages then start together without a new tap. Turn off at any time.",
                                            "Begge må aktivere dette på iPhone. Neste drag starter deretter sammen når begge er ferdige med samme del. Kan slås av når som helst."))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }.tint(ATHLTHTrainTogetherDesign.accent).disabled(working)
                            if workout.automaticCardioConsentID != nil {
                                let peerReady = companion.liveStates.contains {
                                    $0.sessionID == context.sessionID && $0.userID == context.partnerID &&
                                    (-3...10).contains(Date().timeIntervalSince($0.updatedAt)) &&
                                    $0.payload.automaticCardioConsentID != nil
                                }
                                Label(peerReady ? tr("Both have enabled automatic starts", "Begge har aktivert automatisk start") :
                                        tr("Waiting for partner or connection", "Venter på partner eller forbindelse"),
                                      systemImage: peerReady ? "checkmark.circle" : "clock")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let action = currentClock {
                        if action.status == "accepted", let accepted = action.respondedAt,
                           let seconds = action.payload.duration, (5...7200).contains(seconds),
                           !locallyStoppedClocks.contains(action.id),
                           !SharedWorkoutClockExit.contains(action.id, context: context),
                           bothRecording, let fetched = lastActionFetchAt {
                            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                                let start = accepted.addingTimeInterval(8)
                                let remaining = max(0, Int(ceil(start.addingTimeInterval(Double(seconds)).timeIntervalSince(timeline.date))))
                                let waiting = max(0, Int(ceil(start.timeIntervalSince(timeline.date))))
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(action.payload.title).font(.subheadline.weight(.semibold))
                                    if timeline.date.timeIntervalSince(fetched) <= 30 {
                                        Text(waiting > 0 ? tr("Starts in", "Starter om") :
                                             remaining > 0 ? tr("Remaining", "Gjenstår") : tr("Clock complete", "Nedtelling ferdig"))
                                            .font(.caption).foregroundStyle(.secondary)
                                        Text(Duration.seconds(waiting > 0 ? waiting : remaining).formatted(.time(pattern: .minuteSecond)))
                                            .font(.system(size: 38, weight: .semibold, design: .rounded))
                                            .monospacedDigit().foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                                        ProgressView(value: min(1, max(0, 1 - Double(remaining) / Double(seconds))))
                                            .tint(ATHLTHTrainTogetherDesign.accent)
                                        if action.clockCanBeReplaced(at: timeline.date) && bothRecording {
                                            if let boundary = commonCardioBoundary {
                                                Button {
                                                    Task { await propose("clock", .init(
                                                        title: tr("Start together", "Start sammen") + ": " + boundary.nextTitle,
                                                        duration: 5, cardioBoundary: boundary), replacing: action.id) }
                                                } label: {
                                                    Label(tr("Start next interval together", "Start neste intervall sammen"), systemImage: "play.circle")
                                                }.buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                                                    .disabled(working)
                                            }
                                            Button {
                                                replacingClockID = action.id
                                                clockTitle = isCardio ? tr("Interval", "Intervall") : tr("Round", "Runde")
                                                clockSeconds = [15,30,45,60,90,120,180,240,300,600,900,1200,1800,3600].contains(seconds) ? seconds : 60
                                                showingClockEditor = true
                                            } label: {
                                                Label(tr("New countdown", "Ny nedtelling"), systemImage: "timer")
                                            }.buttonStyle(.bordered).disabled(working)
                                        }
                                    } else {
                                        Label(tr("Clock connection interrupted", "Klokkeforbindelsen er brutt"), systemImage: "wifi.slash")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        actionRow(action)
                    } else {
                        if let boundary = commonCardioBoundary {
                            Button {
                                Task { await propose("clock", .init(
                                    title: tr("Start together", "Start sammen") + ": " + boundary.nextTitle,
                                    duration: 5, cardioBoundary: boundary)) }
                            } label: {
                                Label(tr("Start next interval together", "Start neste intervall sammen"), systemImage: "play.circle")
                                    .frame(maxWidth: .infinity, minHeight: 38)
                            }.buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                                .disabled(!loaded || working)
                            Text(tr("Both have finished the same manually controlled stage. Accept to start the next stage on the same countdown. If your stage or connection changes, continue manually.",
                                    "Begge er ferdige med samme manuelt styrte del. Godta for å starte neste del på samme nedtelling. Hvis økten eller forbindelsen endres, fortsetter du manuelt."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Button {
                            replacingClockID = nil
                            clockTitle = isCardio ? tr("Interval", "Intervall") : tr("Round", "Runde")
                            clockSeconds = 60
                            showingClockEditor = true
                        } label: {
                            Label(tr("Suggest shared countdown", "Foreslå felles nedtelling"), systemImage: "timer")
                                .frame(maxWidth: .infinity, minHeight: 36)
                        }.buttonStyle(.bordered).tint(ATHLTHTrainTogetherDesign.accent)
                            .disabled(!loaded || working || !bothRecording)
                        if !bothRecording {
                            Text(tr("Both participants must be recording.", "Begge deltakerne må ha startet treningsopptaket."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            ATHLTHTrainTogetherSurface {
                Label(tr("Mini competitions", "Minikonkurranser"), systemImage: "trophy").font(.headline)
                Text(tr("Optional friendly challenges, separate from workout recording.", "Frivillige vennskapelige utfordringer, uten et ekstra treningsopptak."))
                    .font(.caption).foregroundStyle(.secondary)
                if !resultsOnly {
                    Button {
                        competitionOccurrenceID = nil
                        useCardioTotals = false
                        showingCompetition = true
                    } label: {
                        Label(tr("Suggest competition", "Foreslå konkurranse"), systemImage: "plus")
                    }.buttonStyle(.bordered).disabled(!loaded || working)
                }
                ForEach(actions.filter { $0.kind == "competition" && ["pending","accepted"].contains($0.status) }) { action in
                    if !resultsOnly || action.status == "accepted" {
                        actionRow(action)
                        if action.status == "accepted" {
                            SharedWorkoutMiniScoreCard(action: action, userID: context.userID,
                                mayReport: ownWorkout != nil || context.sessionID != nil,
                                recordedSuggestion: recordedScore(action),
                                recordingSessionID: context.sessionID,
                                loserPicks: loserPicks,
                                onPick: ownWorkout != nil ? { showingExercisePicker = true } : nil)
                        }
                    }
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
            if !loaded && error == nil { ProgressView() }
        }
        .task(id: scenePhase == .active ? context.sourceID.uuidString + (context.sessionID?.uuidString ?? "") + context.userID.uuidString : nil) {
            guard scenePhase == .active else { return }
            var cycle = 0
            while !Task.isCancelled {
                if scenePhase == .active {
                    if cycle.isMultiple(of: 5) { await refreshActions() }
                    if !resultsOnly, let id = context.sessionID { await companion.refresh(sessionID: id, includeChat: false) }
                    cycle += 1
                }
                do { try await Task.sleep(for: .seconds(4)) } catch { break }
            }
        }
        .task(id: context.sourceID.uuidString + (context.sessionID?.uuidString ?? "") + context.userID.uuidString) {
            await SharedWorkoutRealtime.watch(kind: "actions-panel", contextID: context.sourceID, viewerID: context.userID) {
                if scenePhase == .active { await refreshActions() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
        }
        .sheet(isPresented: $showingClockEditor) {
            NavigationStack {
                Form {
                    TextField(tr("Name", "Navn"), text: $clockTitle)
                    Picker(tr("Duration", "Varighet"), selection: $clockSeconds) {
                        ForEach([15,30,45,60,90,120,180,240,300,600,900,1200,1800,3600], id: \.self) { seconds in
                            Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))).tag(seconds)
                        }
                    }
                    Text(tr("The clock starts eight seconds after your partner accepts. It does not start or stop any workout.",
                            "Klokken starter åtte sekunder etter at partneren godtar. Den starter eller stopper ingen treningsopptak."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .navigationTitle(tr("Shared clock", "Felles klokke"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancel", "Avbryt")) { showingClockEditor = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Send", "Send")) {
                            Task {
                                if await propose("clock", .init(title: clockTitle, duration: clockSeconds), replacing: replacingClockID) != nil {
                                    showingClockEditor = false
                                }
                            }
                        }.disabled(working || clockTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                    clockTitle.count > 120)
                    }
                }
            }.presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showingExercisePicker) {
            NavigationStack {
                ExerciseLibraryView(selectionTitle: tr("Suggest exercise", "Foreslå øvelse")) { entry in
                    pickedExercise = entry
                    showingExercisePicker = false
                }
            }
        }
        .sheet(item: $pickedExercise) { entry in
            FreestyleExercisePrescriptionView(entry: entry, sharedContext: context, initialShare: true,
                onSharedAdded: { pickedExercise = nil; Task { await refresh() } }) { sets, reps, kind, duration, load, weight, resistance, rest, warm, open in
                strength.appendExercise(entry.exercise, sets: sets, reps: reps, targetKind: kind,
                    targetDurationSeconds: duration, loadKind: load, targetWeightKilograms: weight,
                    targetResistanceLevel: resistance, restSeconds: rest, warmUpSets: warm, openEndedTime: open)
                pickedExercise = nil
            }
        }
        .sheet(isPresented: $showingCompetition) {
            NavigationStack {
                Form {
                    TextField(tr("Exercise or challenge", "Øvelse eller utfordring"), text: $competitionTitle)
                    if !competitionExercises.isEmpty && SharedWorkoutRecordedScore.supports(competitionMetric) {
                        Picker(tr("Result source", "Resultatkilde"), selection: $competitionOccurrenceID) {
                            Text(tr("Manual entry", "Manuell registrering")).tag(nil as UUID?)
                            ForEach(competitionExercises) { exercise in
                                if let id = exercise.sharedOccurrenceID {
                                    Text(exercise.exercise.displayName).tag(Optional(id))
                                }
                            }
                        }
                        .onChange(of: competitionOccurrenceID) { _, id in
                            if let item = competitionExercises.first(where: { $0.sharedOccurrenceID == id }),
                               id != nil { competitionTitle = item.exercise.displayName }
                        }
                        if competitionOccurrenceID != nil {
                            Text(tr("Uses all completed working sets in this exercise, including sets completed before the challenge. Warm-up and skipped sets do not count.",
                                    "Bruker alle fullførte arbeidssett i øvelsen, også sett fra før konkurransen. Oppvarmingssett og hoppede sett teller ikke."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Picker(tr("Score", "Resultat"), selection: $competitionMetric) {
                        Text(tr("Most repetitions", "Flest repetisjoner")).tag("reps")
                        Text(tr("Longest hold (s)", "Lengst hold (sek)")).tag("time")
                        Text(tr("Heaviest lift (kg)", "Tyngste løft (kg)")).tag("weight")
                        Text(tr("Volume (kg)", "Volum (kg)")).tag("volume")
                        Text(tr("Distance (m)", "Distanse (m)")).tag("distance")
                        Text(tr("Closest to target", "Nærmest målet")).tag("precision")
                        Text(tr("Shared target", "Felles mål")).tag("cooperative")
                    }
                    .onChange(of: competitionMetric) { _, metric in
                        if !SharedWorkoutRecordedScore.supports(metric) { competitionOccurrenceID = nil }
                        if !["distance","precision","cooperative"].contains(metric) { useCardioTotals = false }
                    }
                    if isCardio && ["distance","precision","cooperative"].contains(competitionMetric) {
                        Toggle(tr("Use whole recorded workout", "Bruk hele registrerte økten"), isOn: $useCardioTotals)
                        if let basis = cardioBasis {
                            Text(basis == "duration"
                                 ? tr("Closest to the target in seconds, using total recorded active time.", "Nærmest målet i sekunder, basert på total registrert aktiv tid.")
                                 : tr("Uses the total recorded distance in metres, including the part before the challenge.", "Bruker hele registrerte distansen i meter, også delen før konkurransen."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if ["precision","cooperative"].contains(competitionMetric) {
                        TextField(cardioBasis == "duration" ? tr("Target (s)", "Mål (sek)") :
                            cardioBasis == "distance" ? tr("Target (m)", "Mål (m)") : tr("Target", "Mål"),
                            value: $competitionTarget, format: .number).keyboardType(.decimalPad)
                    }
                    Text(tr("Both participants agree before competing. Use recorded or manually confirmed results; do not interrupt a normal set.",
                            "Begge godkjenner før konkurransen. Bruk registrerte eller manuelt bekreftede resultater; ikke avbryt et vanlig sett."))
                        .font(.caption)
                }
                .navigationTitle(tr("Mini competition", "Minikonkurranse"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "Avbryt")) { showingCompetition = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Send", "Send")) {
                            let title = competitionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            Task {
                                let result = await propose("competition", .init(title: title, metric: competitionMetric,
                                    target: ["precision","cooperative"].contains(competitionMetric) ? competitionTarget : nil,
                                    competitionOccurrenceID: competitionOccurrenceID,
                                    competitionCardioBasis: cardioBasis))
                                if result != nil { showingCompetition = false; competitionTitle = "" }
                            }
                        }.disabled(working || competitionTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                            (competitionOccurrenceID != nil && !competitionExercises.contains { $0.sharedOccurrenceID == competitionOccurrenceID }))
                    }
                }
            }
        }
    }

    private func recordedScore(_ action: SharedWorkoutAction) -> Double? {
        if action.payload.wholeWorkout == true, let metric = action.payload.teamBasis ?? action.payload.metric {
            let sets = (ownWorkout?.exercises ?? [])
                .filter { $0.isEmbeddedRunningInterval != true }.flatMap(\.sets)
            guard !sets.isEmpty, sets.allSatisfy(\.isResolved) else { return nil }
            return SharedWorkoutRecordedScore.result(metric: metric, sets: sets)
        }
        guard let occurrence = action.payload.competitionOccurrenceID, let metric = action.payload.metric,
              let exercise = ownWorkout?.exercises.first(where: { $0.sharedOccurrenceID == occurrence }),
              !exercise.sets.isEmpty, exercise.sets.allSatisfy(\.isResolved) else { return nil }
        return SharedWorkoutRecordedScore.result(metric: metric, sets: exercise.sets)
    }

    private func actionRow(_ action: SharedWorkoutAction) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(action.payload.title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(action.status == "accepted" ? tr("Accepted", "Godkjent") : tr("Pending", "Venter"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if action.payload.automaticCardioConsent != nil {
                Label(tr("Automatic interval start", "Automatisk intervallstart"), systemImage: "link")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let boundary = action.payload.cardioBoundary, action.isClock {
                Label(tr("Starts next stage: ", "Starter neste del: ") + boundary.nextTitle, systemImage: "play.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if action.kind == "competition", action.payload.competitionOccurrenceID != nil {
                Text(tr("Scoring: all recorded working sets in the linked exercise, including earlier sets.",
                        "Poengberegning: alle registrerte arbeidssett i den tilknyttede øvelsen, også tidligere sett."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if action.payload.wholeWorkout == true {
                Text(tr("Counts all working sets in the workout. Confirm your result after your last set.",
                        "Teller alle arbeidssett i økten. Bekreft resultatet ditt etter siste sett."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let basis = action.payload.competitionCardioBasis {
                Text(basis == "duration"
                     ? tr("Result: total recorded active time (seconds).", "Resultat: total registrert aktiv tid (sekunder).")
                     : tr("Result: total recorded distance (metres).", "Resultat: total registrert distanse (meter)."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !resultsOnly && action.status == "pending" && action.recipientID == context.userID {
                HStack {
                    Button(tr("Accept", "Godta")) { Task { await respond(action, status: "accepted") } }
                        .buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                    Button(tr("Decline", "Avslå")) { Task { await respond(action, status: "declined") } }.buttonStyle(.bordered)
                }.disabled(working)
            } else if !resultsOnly && (action.status == "pending" || action.isOrder || action.isClock) {
                Button(action.status == "accepted" ?
                       (action.isClock ? tr("Close shared clock", "Avslutt felles klokke") :
                        tr("Return to free training", "Gå tilbake til fri gjennomføring"))
                       : tr("Withdraw request", "Trekk forespørsel"), role: .cancel) {
                    Task { await respond(action, status: "cancelled") }
                }.buttonStyle(.bordered).disabled(working)
            }
        }
    }

    @MainActor private func refresh() async {
        await refreshActions()
        if let id = context.sessionID { await companion.refresh(sessionID: id, includeChat: false) }
    }

    @MainActor private func refreshActions() async {
        actionRefreshGeneration += 1
        let generation = actionRefreshGeneration
        do {
            let rows = try await SharedWorkoutActionAPI.load(context)
            guard !Task.isCancelled, generation == actionRefreshGeneration,
                  social.currentUserID == context.userID else { return }
            if actions != rows { actions = rows }
            lastActionFetchAt = Date()
            if !loaded { loaded = true }
        } catch is CancellationError { } catch {
            guard !Task.isCancelled, generation == actionRefreshGeneration,
                  social.currentUserID == context.userID else { return }
            self.error = tr("Collaboration is temporarily unavailable.", "Samarbeid er midlertidig utilgjengelig.")
        }
    }

    @discardableResult @MainActor private func propose(_ kind: String, _ payload: SharedWorkoutActionPayload,
                                                       replacing previousClockID: UUID? = nil) async -> SharedWorkoutAction? {
        guard !working else { return nil }
        working = true
        defer { working = false }
        do {
            if let previousClockID {
                guard kind == "clock", bothRecording, let room = context.sessionID else { return nil }
                let latest = try await SharedWorkoutActionAPI.load(context)
                guard let previous = latest.first(where: { $0.id == previousClockID && $0.sessionID == room }),
                      previous.clockCanBeReplaced(at: Date()),
                      !latest.contains(where: { $0.id != previousClockID && $0.isClock && ["accepted","pending"].contains($0.status) }) else {
                    await refresh()
                    error = tr("The clock changed. Review the current request.", "Klokken er endret. Se den gjeldende forespørselen.")
                    return nil
                }
                try await SharedWorkoutActionAPI.respond(context, action: previous, status: "cancelled")
            }
            if let boundary = payload.cardioBoundary, let id = context.sessionID {
                await companion.refresh(sessionID: id, includeChat: false)
                guard commonCardioBoundary == boundary else {
                    await refresh()
                    error = tr("The interval boundary changed.", "Intervallgrensen er endret.")
                    return nil
                }
            }
            guard !Task.isCancelled, social.currentUserID == context.userID else { return nil }
            let action = try await SharedWorkoutActionAPI.propose(context, kind: kind, payload: payload)
            error = nil
            await refresh()
            return action
        } catch { self.error = error.localizedDescription; return nil }
    }

    @MainActor private func respond(_ action: SharedWorkoutAction, status: String) async {
        guard !working, social.currentUserID == context.userID else { return }
        working = true
        defer { working = false }
        if action.isClock && status == "accepted", let boundary = action.payload.cardioBoundary {
            if let consent = action.payload.automaticCardioConsent {
                guard let local = ownCardioWorkout?.automaticCardioConsentID,
                      consent.recipient == local, action.recipientID == context.userID else {
                    error = tr("Enable automatic intervals or ask for a manual start.", "Aktiver automatiske fellesintervaller eller be om manuell start.")
                    return
                }
            }
            if let id = context.sessionID { await companion.refresh(sessionID: id, includeChat: false) }
            guard !Task.isCancelled, social.currentUserID == context.userID,
                  commonCardioBoundary == boundary else {
                error = tr("The interval boundary changed. Ask again when both are ready.",
                           "Intervallet er endret. Send en ny forespørsel når begge er klare.")
                return
            }
        }
        if action.isOrder && status == "accepted" {
            guard let order = action.payload.order, let workout = ownWorkout,
                  StrengthWorkoutStore.validSharedExecutionOrder(order, exercises: workout.exercises),
                  Set(order).isSubset(of: Set(action.kind == "station" ? commonStations : commonOrder)) else {
                error = tr("The shared exercises have changed. Ask for a new order.", "Fellesøvelsene er endret. Be om ny rekkefølge.")
                return
            }
        }
        if action.isClock && status == "cancelled" {
            locallyStoppedClocks.insert(action.id)
            SharedWorkoutClockExit.record(action.id, context: context)
        }
        if action.isOrder && status == "cancelled", let workout = ownWorkout {
            strength.leaveSharedExecutionOrder(actionID: action.id, workoutID: workout.id)
        }
        do {
            try await SharedWorkoutActionAPI.respond(context, action: action, status: status)
            guard !Task.isCancelled, social.currentUserID == context.userID,
                  context.sessionID == nil || social.recordingWorkoutSessionID == context.sessionID else {
                await refresh()
                return
            }
            if action.isOrder && status == "accepted", let order = action.payload.order, let workout = ownWorkout {
                strength.applySharedExecutionOrder(order, workoutID: workout.id)
            }
            if action.isOrder && status == "cancelled" { strength.clearSharedExecutionOrder() }
            if action.kind == "exercise" && status == "accepted" { applyExercise(action) }
            error = nil
            await refresh()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func applyExercise(_ action: SharedWorkoutAction) {
        guard let workout = ownWorkout, workout.id == strength.activeWorkout?.id,
              let id = action.payload.exerciseID, let entry = exerciseLibrary.entry(withID: id),
              !strength.isManuallyPaused else {
            error = tr("Exercise unavailable or workout paused. You can retry.", "Øvelsen er utilgjengelig eller økten er pauset. Du kan prøve igjen.")
            return
        }
        strength.appendExercise(entry.exercise, sets: min(max(action.payload.sets ?? 3,1),50),
            reps: action.payload.reps, targetKind: action.payload.targetKind,
            targetDurationSeconds: action.payload.duration, restSeconds: action.payload.rest,
            warmUpSets: action.payload.warmUpSets ?? 0, openEndedTime: action.payload.openEnded ?? false,
            queuedWatchRequestID: action.id, sharedOccurrenceID: action.id)
        if strength.activeWorkout?.exercises.contains(where: { $0.sharedOccurrenceID == action.id }) != true {
            error = tr("Could not add the exercise. Try again.", "Kunne ikke legge til øvelsen. Prøv igjen.")
        }
    }
}


// Derive suggestions from the athlete's own journal, not a partner's
// shared payload. Confirming the score is an explicit act of sharing.
enum SharedWorkoutRecordedScore {
    static func cardioResult(basis: String, duration: Double, distance: Double?) -> Double? {
        guard duration.isFinite, duration > 0, duration <= 86400 else { return nil }
        if basis == "duration" { return duration }
        guard basis == "distance", let distance, distance.isFinite,
              (0...1_000_000).contains(distance) else { return nil }
        return distance
    }
    static func supports(_ metric: String) -> Bool {
        ["reps", "time", "weight", "volume"].contains(metric)
    }
    static func result(metric: String, sets: [StrengthSetLog]) -> Double? {
        let completed = sets.filter(\.countsTowardTrainingLoad)
        guard !completed.isEmpty else { return nil }
        let weights = completed.filter { $0.resolvedLoadKind == .weightKilograms && $0.recordsWeight != false }
        let value: Double?
        switch metric {
        case "reps":
            let reps = completed.compactMap(\.resolvedCompletedReps)
            value = reps.isEmpty ? nil : Double(reps.reduce(0, +))
        case "time":
            value = completed.filter { $0.resolvedTargetKind == .time }
                .compactMap(\.resolvedCompletedDurationSeconds).max().map(Double.init)
        case "weight":
            value = weights.flatMap { set -> [Double] in
                if let segments = set.effortSegments, !segments.isEmpty {
                    return segments.compactMap(\.weightKilograms)
                }
                return set.completedWeightKilograms.map { [$0] } ?? []
            }.filter { $0.isFinite && $0 > 0 }.max()
        case "volume":
            let total = weights.reduce(0) { $0 + $1.volumeKilograms }
            value = total > 0 ? total : nil
        default: value = nil
        }
        guard let value, value.isFinite, (0...1_000_000).contains(value) else { return nil }
        return value
    }
}

struct SharedWorkoutMiniScore: Codable, Equatable, Identifiable {
    let actionID: UUID
    let userID: UUID
    let value: Double
    var id: UUID { userID }
    enum CodingKeys: String, CodingKey { case actionID = "action_id", userID = "user_id", value }
}

struct SharedWorkoutMiniScoreCard: View {
    let action: SharedWorkoutAction
    let userID: UUID
    let mayReport: Bool
    var recordedSuggestion: Double? = nil
    var recordingSessionID: UUID? = nil
    var loserPicks = false
    var onPick: (() -> Void)? = nil
    @State private var cardioSuggestion: Double?
    @State private var rows: [SharedWorkoutMiniScore] = []
    @State private var raw = ""
    @State private var saving = false
    @State private var error: String?
    private var client: SupabaseClient { SupabaseEnvironment.client }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var own: SharedWorkoutMiniScore? { rows.first { $0.userID == userID } }
    private var other: SharedWorkoutMiniScore? { rows.first { $0.userID != userID } }
    private var value: Double? {
        let number = Double(raw.replacingOccurrences(of: ",", with: "."))
        guard let number, number.isFinite, (0...1_000_000).contains(number),
              action.payload.metric != "reps" || number.rounded() == number else { return nil }
        return number
    }
    /// True when I lost, false when I won, nil for a draw or a shared target.
    private var lost: Bool? {
        guard let own, let other, action.payload.metric != "cooperative" else { return nil }
        let target = action.payload.target ?? 0
        let precise = action.payload.metric == "precision"
        let mine = precise ? -abs(own.value - target) : own.value
        let theirs = precise ? -abs(other.value - target) : other.value
        return mine == theirs ? nil : mine < theirs
    }
    private var outcome: String? {
        guard let own, let other else { return nil }
        let metric = action.payload.metric
        if metric == "cooperative", let target = action.payload.target {
            return own.value + other.value >= target ? tr("Shared target reached!", "Felles mål nådd!") : tr("Shared target not reached", "Felles mål ikke nådd")
        }
        let lhs = metric == "precision" ? -abs(own.value - (action.payload.target ?? 0)) : own.value
        let rhs = metric == "precision" ? -abs(other.value - (action.payload.target ?? 0)) : other.value
        return lhs == rhs ? tr("Draw", "Uavgjort") : lhs > rhs ? tr("You won", "Du vant") : tr("Partner won", "Partneren vant")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Manually confirmed results", "Manuelt bekreftede resultater")).font(.caption).foregroundStyle(.secondary)
            if let own, let other, let outcome {
                HStack {
                    VStack { Text(tr("You", "Deg")).font(.caption); Text(own.value.formatted()).font(.title3.bold()) }
                    Spacer()
                    VStack { Text(tr("Partner", "Partner")).font(.caption); Text(other.value.formatted()).font(.title3.bold()) }
                }
                Label(outcome, systemImage: "trophy.fill").foregroundStyle(ATHLTHTrainTogetherDesign.accent).font(.subheadline.weight(.semibold))
                if loserPicks, let lost {
                    if lost, let onPick {
                        Text(tr("You agreed that the loser picks. Your partner accepts it before it is added for both.",
                                "Dere avtalte at taperen velger. Den andre godtar før øvelsen legges til hos begge."))
                            .font(.caption).foregroundStyle(.secondary)
                        Button(action: onPick) {
                            Label(tr("Pick the next exercise", "Velg neste øvelse"), systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 38)
                        }.buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                    } else if !lost {
                        Text(tr("Your partner picks the next exercise.", "Den andre velger neste øvelse."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else if let own {
                Text(tr("Your result: ", "Ditt resultat: ") + own.value.formatted()).font(.subheadline)
                Text(tr("Waiting for the other result.", "Venter på den andres resultat.")).font(.caption).foregroundStyle(.secondary)
            } else if mayReport {
                if let recordedSuggestion = cardioSuggestion ?? recordedSuggestion {
                    Button {
                        raw = String(recordedSuggestion)
                    } label: {
                        Label((action.payload.competitionCardioBasis != nil
                               ? tr("Use recorded result", "Bruk registrert resultat")
                               : tr("Use recorded sets", "Bruk registrerte sett")) + " · " +
                            recordedSuggestion.formatted(.number.precision(.fractionLength(0...2))),
                            systemImage: "checklist")
                    }.buttonStyle(.bordered).tint(ATHLTHTrainTogetherDesign.accent)
                    .disabled(saving)
                } else if action.payload.competitionCardioBasis != nil {
                    Text(tr("The recorded result becomes available after your workout ends. You can also confirm a result manually.",
                            "Registrert resultat blir tilgjengelig når din økt er avsluttet. Du kan også bekrefte et resultat manuelt."))
                        .font(.caption).foregroundStyle(.secondary)
                } else if action.payload.competitionOccurrenceID != nil {
                    Text(tr("A suggested score appears when the linked exercise is completed. You can also confirm a result manually.",
                            "Et beregnet resultat vises når den tilknyttede øvelsen er ferdig. Du kan også bekrefte et resultat manuelt."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    TextField(tr("Your result", "Ditt resultat"), text: $raw).keyboardType(.decimalPad)
                    Button(tr("Submit", "Registrer")) { Task { await submit() } }.buttonStyle(.bordered)
                        .disabled(value == nil || saving)
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
        }
        .task(id: action.id.uuidString + (recordingSessionID?.uuidString ?? "") + userID.uuidString) {
            rows = []
            cardioSuggestion = nil
            while !Task.isCancelled {
                await refresh()
                await loadCardioSuggestion()
                do { try await Task.sleep(for: .seconds(6)) } catch { break }
            }
        }
    }

    private struct RecordedTotals: Decodable {
        let durationSeconds: Double
        let distanceMeters: Double?
        enum CodingKeys: String, CodingKey {
            case durationSeconds = "duration_seconds", distanceMeters = "distance_meters"
        }
    }
    @MainActor private func loadCardioSuggestion() async {
        guard own == nil, cardioSuggestion == nil,
              let basis = action.payload.competitionCardioBasis,
              let id = recordingSessionID,
              action.sessionID == nil || action.sessionID == id,
              client.auth.currentUser?.id == userID else { return }
        do {
            let values: [RecordedTotals] = try await client.from("social_workout_final_results")
                .select("duration_seconds,distance_meters").eq("session_id", value: id)
                .eq("user_id", value: userID).limit(1).execute().value
            guard !Task.isCancelled, client.auth.currentUser?.id == userID, let totals = values.first else { return }
            cardioSuggestion = SharedWorkoutRecordedScore.cardioResult(basis: basis,
                duration: totals.durationSeconds, distance: totals.distanceMeters)
        } catch { }
    }
    @MainActor private func refresh() async {
        guard client.auth.currentUser?.id == userID else { return }
        do {
            let result: [SharedWorkoutMiniScore] = try await client.from("shared_workout_mini_scores")
                .select().eq("action_id", value: action.id).execute().value
            if !Task.isCancelled, client.auth.currentUser?.id == userID { rows = result }
        } catch { }
    }
    @MainActor private func submit() async {
        guard let value, mayReport, !saving, client.auth.currentUser?.id == userID else { return }
        saving = true
        defer { saving = false }
        do {
            try await client.from("shared_workout_mini_scores")
                .insert(SharedWorkoutMiniScore(actionID: action.id, userID: userID, value: value)).execute()
            await refresh()
        } catch {
            await refresh()
            if own == nil { self.error = error.localizedDescription }
        }
    }
}


// A single reaction model for shared sets/exercises and approved Arena
// results. Reactions never vote, change a result or contribute points.
struct WorkoutSocialReaction: Codable, Equatable, Identifiable {
    let scope: String
    let contextID: UUID
    let targetKind: String
    let targetID: UUID
    let targetUserID: UUID?
    let actorID: UUID
    let emoji: String
    var id: String { scope + contextID.uuidString + targetKind + targetID.uuidString + actorID.uuidString }
    enum CodingKeys: String, CodingKey {
        case scope, emoji
        case contextID = "context_id", targetKind = "target_kind", targetID = "target_id"
        case targetUserID = "target_user_id", actorID = "actor_id"
    }
}

@MainActor
final class WorkoutSocialReactionStore: ObservableObject {
    static let emojis = ["👍","🔥","💪","👏","😮","🏆"]
    @Published private(set) var rows: [WorkoutSocialReaction] = []
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var error: String?
    private var activeKey: String?
    private var refreshGeneration = 0
    private var client: SupabaseClient { SupabaseEnvironment.client }

    // Baseline the first successful read. Old reactions are not replayed
    // on opening a workout or after re-enabling notifications.
    func watchIncoming(contextID: UUID, viewerID: UUID,
                       onIncoming: @escaping @MainActor ([WorkoutSocialReaction]) -> Void) async {
        var previous: [String: String]?
        while !Task.isCancelled, client.auth.currentUser?.id == viewerID {
            if SharedWorkoutReactionNotificationPreference.enabled(userID: viewerID) {
                do {
                    let result: [WorkoutSocialReaction] = try await client.from("workout_social_reactions")
                        .select().eq("scope", value: "shared").eq("context_id", value: contextID)
                        .eq("target_user_id", value: viewerID).limit(1000).execute().value
                    guard !Task.isCancelled, client.auth.currentUser?.id == viewerID else { return }
                    let incoming = result.filter { $0.actorID != viewerID && Self.emojis.contains($0.emoji) }
                    let current = Dictionary(incoming.map { ($0.id, $0.emoji) }, uniquingKeysWith: { _, new in new })
                    if let previous {
                        let changed = incoming.filter { previous[$0.id] != $0.emoji }
                        if !changed.isEmpty { onIncoming(changed) }
                    }
                    previous = current
                } catch { previous = nil }
            } else { previous = nil }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
        }
    }

    func watch(scope: String, contextID: UUID, viewerID: UUID) async {
        let key = scope + contextID.uuidString + viewerID.uuidString
        if activeKey != key { rows = []; error = nil; activeKey = key }
        let listener = Task { @MainActor [weak self] in
            await SharedWorkoutRealtime.watch(kind: "reactions-" + scope, contextID: contextID, viewerID: viewerID) {
                await self?.refresh(scope: scope, contextID: contextID, viewerID: viewerID)
            }
        }
        defer { listener.cancel() }
        while !Task.isCancelled && client.auth.currentUser?.id == viewerID && activeKey == key {
            await refresh(scope: scope, contextID: contextID, viewerID: viewerID)
            do { try await Task.sleep(for: .seconds(20)) } catch { break }
        }
    }

    func refresh(scope: String, contextID: UUID, viewerID: UUID) async {
        let key = scope + contextID.uuidString + viewerID.uuidString
        guard client.auth.currentUser?.id == viewerID, activeKey == key else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        do {
            let result: [WorkoutSocialReaction] = try await client.from("workout_social_reactions")
                .select().eq("scope", value: scope).eq("context_id", value: contextID)
                .limit(1000).execute().value
            guard !Task.isCancelled, client.auth.currentUser?.id == viewerID, activeKey == key,
                  generation == refreshGeneration else { return }
            if rows != result { rows = result }
        } catch { }
    }

    func toggle(scope: String, contextID: UUID, targetKind: String, targetID: UUID,
                targetUserID: UUID?, viewerID: UUID, emoji: String) async {
        let contextKey = scope + contextID.uuidString + viewerID.uuidString
        let key = targetKind + targetID.uuidString
        guard client.auth.currentUser?.id == viewerID, activeKey == contextKey,
              Self.emojis.contains(emoji), viewerID != targetUserID,
              busy.insert(key).inserted else { return }
        defer { busy.remove(key) }
        do {
            let own = rows.first { $0.scope == scope && $0.contextID == contextID &&
                $0.targetKind == targetKind && $0.targetID == targetID && $0.actorID == viewerID }
            if own?.emoji == emoji {
                try await client.from("workout_social_reactions").delete()
                    .eq("scope", value: scope).eq("context_id", value: contextID)
                    .eq("target_kind", value: targetKind).eq("target_id", value: targetID)
                    .eq("actor_id", value: viewerID).execute()
            } else {
                let reaction = WorkoutSocialReaction(scope: scope, contextID: contextID,
                    targetKind: targetKind, targetID: targetID, targetUserID: targetUserID,
                    actorID: viewerID, emoji: emoji)
                try await client.from("workout_social_reactions")
                    .upsert(reaction, onConflict: "scope,context_id,target_kind,target_id,actor_id").execute()
            }
            error = nil
            await refresh(scope: scope, contextID: contextID, viewerID: viewerID)
        } catch {
            guard client.auth.currentUser?.id == viewerID, activeKey == contextKey else { return }
            self.error = ATHLTHLocalization.choose(english: "Could not send reaction.", norwegian: "Kunne ikke sende reaksjon.")
        }
    }
}

struct WorkoutSocialReactionBar: View {
    @ObservedObject var store: WorkoutSocialReactionStore
    let scope: String
    let contextID: UUID
    let targetKind: String
    let targetID: UUID
    let targetUserID: UUID?
    let viewerID: UUID
    private var matching: [WorkoutSocialReaction] {
        store.rows.filter { $0.scope == scope && $0.contextID == contextID &&
            $0.targetKind == targetKind && $0.targetID == targetID }
    }
    var body: some View {
        HStack(spacing: 5) {
            ForEach(WorkoutSocialReactionStore.emojis.filter { emoji in matching.contains { $0.emoji == emoji } }, id: \.self) { emoji in
                Text(emoji + " \(matching.filter { $0.emoji == emoji }.count)")
                    .font(.caption2)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(ATHLTHTrainTogetherDesign.accentSoft.opacity(0.65), in: Capsule())
            }
            if targetUserID != viewerID {
                Menu {
                    ForEach(WorkoutSocialReactionStore.emojis, id: \.self) { emoji in
                        Button(emoji + (matching.contains { $0.actorID == viewerID && $0.emoji == emoji } ? " ✓" : "")) {
                            Task { await store.toggle(scope: scope, contextID: contextID, targetKind: targetKind,
                                targetID: targetID, targetUserID: targetUserID, viewerID: viewerID, emoji: emoji) }
                        }
                    }
                } label: {
                    Image(systemName: "face.smiling.inverse").font(.subheadline)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .frame(minWidth: 35, minHeight: 32)
                }
                .accessibilityLabel(ATHLTHLocalization.choose(english: "React", norwegian: "Reager"))
                .disabled(store.busy.contains(targetKind + targetID.uuidString))
            }
            if let error = store.error {
                Text(error).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
