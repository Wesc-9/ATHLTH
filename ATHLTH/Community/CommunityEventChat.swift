import Foundation
import Supabase
import SwiftUI

struct CommunityEventChatMessageRecord:
    Codable,
    Hashable,
    Identifiable
{
    let id: UUID
    let eventID: UUID
    let authorID: UUID?
    let kind: String
    let body: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case eventID = "event_id"
        case authorID = "author_id"
        case kind
        case body
        case createdAt = "created_at"
    }
}

private struct CommunityEventChatInsert:
    Encodable
{
    let eventID: UUID
    let authorID: UUID
    let kind: String
    let body: String

    enum CodingKeys: String, CodingKey {
        case eventID = "event_id"
        case authorID = "author_id"
        case kind
        case body
    }
}

private struct CommunityEventChatStatusRow:
    Decodable
{
    let status: String
}

@MainActor
final class CommunityEventChatStore:
    ObservableObject
{
    @Published private(set)
    var messages:
        [CommunityEventChatMessageRecord] = []
    @Published private(set)
    var profiles:
        [UUID: SocialProfileCard] = [:]
    @Published private(set)
    var eventStatus: String?
    @Published private(set)
    var isLoading = false
    @Published private(set)
    var isSending = false
    @Published private(set) var canLoadOlderMessages = false
    @Published var errorMessage: String?

    private var messageLimit = 150

    let eventID: UUID

    private let client: SupabaseClient

    init(
        eventID: UUID,
        client: SupabaseClient =
            SupabaseEnvironment.client
    ) {
        self.eventID = eventID
        self.client = client
    }

    var currentUserID: UUID? {
        client.auth.currentUser?.id
    }

    func profile(
        for userID: UUID?
    ) -> SocialProfileCard? {
        guard let userID else {
            return nil
        }

        return profiles[userID]
    }

    func loadOlderMessages() async {
        guard canLoadOlderMessages else { return }
        messageLimit += 150
        await refresh()
    }

    func refresh(
        showLoading: Bool = false
    ) async {
        if showLoading {
            isLoading = true
        }

        defer {
            if showLoading {
                isLoading = false
            }
        }

        do {
            async let messagesQuery:
                [CommunityEventChatMessageRecord] =
                    client
                        .from(
                            "community_event_messages"
                        )
                        .select()
                        .eq(
                            "event_id",
                            value: eventID
                        )
                        // Read the newest page, not the oldest 150 messages.
                        // Older history remains accessible on explicit request.
                        .order(
                            "created_at",
                            ascending: false
                        )
                        .limit(messageLimit + 1)
                        .execute()
                        .value

            async let statusQuery:
                [CommunityEventChatStatusRow] =
                    client
                        .from(
                            "community_events"
                        )
                        .select("status")
                        .eq(
                            "id",
                            value: eventID
                        )
                        .limit(1)
                        .execute()
                        .value

            let page = try await messagesQuery
            let loadedMessages = Array(page.prefix(messageLimit))
            let hasOlderMessages = page.count > messageLimit
            let statuses =
                try await statusQuery

            let authorIDs =
                Array(
                    Set(
                        loadedMessages
                            .compactMap(
                                \.authorID
                            )
                    )
                )

            let loadedProfiles:
                [SocialProfileCard]

            if authorIDs.isEmpty {
                loadedProfiles = []
            } else {
                loadedProfiles =
                    try await client
                        .from(
                            "social_profile_cards"
                        )
                        .select()
                        .in(
                            "user_id",
                            values:
                                authorIDs
                                    .map(
                                        \.uuidString
                                    )
                        )
                        .execute()
                        .value
            }

            messages = Array(loadedMessages.reversed())
            canLoadOlderMessages = hasOlderMessages
            profiles =
                Dictionary(
                    uniqueKeysWithValues:
                        loadedProfiles.map {
                            (
                                $0.userID,
                                $0
                            )
                        }
                )
            eventStatus =
                statuses.first?.status
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else {
                return
            }

            errorMessage =
                error.localizedDescription
        }
    }

    func sendMessage(
        _ text: String
    ) async -> Bool {
        await send(
            text,
            kind: "message",
            maxLength: 1_500
        )
    }

    private func send(
        _ text: String,
        kind: String,
        maxLength: Int
    ) async -> Bool {
        guard let currentUserID else {
            return false
        }

        let clean =
            text.trimmingCharacters(
                in:
                    .whitespacesAndNewlines
            )

        guard !clean.isEmpty else {
            return false
        }

        isSending = true
        defer {
            isSending = false
        }

        do {
            try await client
                .from(
                    "community_event_messages"
                )
                .insert(
                    CommunityEventChatInsert(
                        eventID: eventID,
                        authorID:
                            currentUserID,
                        kind: kind,
                        body:
                            String(
                                clean.prefix(
                                    maxLength
                                )
                            )
                    )
                )
                .execute()

            await refresh()
            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }
}

struct CommunityEventChatView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session:
        AppSessionStore

    let event: CommunityEventRecord
    let embedded: Bool

    @StateObject private var chat:
        CommunityEventChatStore
    @State private var draft = ""

    init(
        event: CommunityEventRecord,
        embedded: Bool = false
    ) {
        self.event = event
        self.embedded = embedded
        _chat = StateObject(
            wrappedValue:
                CommunityEventChatStore(
                    eventID: event.id
                )
        )
    }

    private var resolvedStatus: String {
        chat.eventStatus ??
            event.status
    }

    private var canSend: Bool {
        resolvedStatus == "upcoming" ||
        resolvedStatus == "live"
    }

    var body: some View {
        Group {
            if embedded {
                chatSurface
                    .frame(
                        minHeight: 520,
                        idealHeight: 600,
                        maxHeight: 680
                    )
                    .background(
                        Color.white
                            .opacity(0.94),
                        in:
                            RoundedRectangle(
                                cornerRadius: 22,
                                style:
                                    .continuous
                            )
                    )
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: 22,
                            style:
                                .continuous
                        )
                        .stroke(
                            Color.black
                                .opacity(0.055),
                            lineWidth: 0.7
                        )
                    }
            } else {
                ZStack {
                    ATHLTHPremiumCanvas(
                        accent:
                            ATHLTHTheme.vitality
                                .opacity(0.16)
                    )
                    .ignoresSafeArea()

                    VStack(spacing: 0) {
                        ATHLTHConversationArtworkBanner()
                        chatSurface
                    }
                }
                .athlthHideCoachDock()
                .navigationTitle(
                    ATHLTHLocalization.choose(
                        english: "Event chat",
                        norwegian:
                            "Arrangementchat"
                    )
                )
                .navigationBarTitleDisplayMode(
                    .inline
                )
            }
        }
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await chat.refresh(showLoading: chat.messages.isEmpty)

            while !Task.isCancelled {
                do {
                    try await Task.sleep(
                        nanoseconds:
                            6_000_000_000
                    )
                } catch {
                    break
                }

                await chat.refresh()
            }
        }
    }

    private var chatSurface: some View {
        VStack(spacing: 0) {
            messageList

            if canSend {
                composer
            } else {
                closedComposer
            }
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(
                    spacing: 10
                ) {
                    if chat.isLoading &&
                        chat.messages.isEmpty {
                        ProgressView()
                            .padding(.top, 50)
                    } else if chat.messages
                        .isEmpty {
                        ContentUnavailableView {
                            Label(
                                ATHLTHLocalization.choose(
                                    english:
                                        "No messages yet",
                                    norwegian:
                                        "Ingen meldinger ennå"
                                ),
                                systemImage:
                                    "bubble.left"
                            )
                        } description: {
                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Use the event chat to coordinate with everyone who is attending.",
                                    norwegian:
                                        "Bruk arrangementchatten til å koordinere med alle som deltar."
                                )
                            )
                        }
                        .padding(.top, 52)
                    }

                    if chat.canLoadOlderMessages {
                        Button {
                            Task {
                                await chat.loadOlderMessages()
                            }
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Show older messages",
                                    norwegian: "Vis eldre meldinger"
                                ),
                                systemImage: "clock.arrow.circlepath"
                            )
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 42)
                        }
                        .buttonStyle(.bordered)
                        .tint(ATHLTHTheme.accentDeep)
                    }

                    ForEach(
                        chat.messages
                    ) { message in
                        EventChatMessageRow(
                            message: message,
                            profile:
                                chat.profile(
                                    for:
                                        message
                                            .authorID
                                ),
                            isOwn:
                                message.authorID ==
                                session.profile
                                    .userID
                        )
                        .id(message.id)
                    }

                    if let error =
                            chat.errorMessage,
                       !error.isEmpty {
                        Text(error)
                            .font(.caption2)
                            .foregroundStyle(
                                .secondary
                            )
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(
                .interactively
            )
            // Loading older history changes the count but not the newest
            // message ID, so it must not snap the reader back to the bottom.
            .onChange(
                of: chat.messages.last?.id
            ) { _, _ in
                guard let last =
                        chat.messages.last
                else {
                    return
                }

                withAnimation(
                    .easeOut(
                        duration: 0.20
                    )
                ) {
                    proxy.scrollTo(
                        last.id,
                        anchor: .bottom
                    )
                }
            }
        }
    }

    private var composer: some View {
        HStack(
            alignment: .bottom,
            spacing: 9
        ) {
            TextField(
                ATHLTHLocalization.choose(
                    english: "Message",
                    norwegian: "Melding"
                ),
                text: $draft,
                axis: .vertical
            )
            .lineLimit(1...5)
            .padding(
                .horizontal,
                13
            )
            .padding(
                .vertical,
                10
            )
            .background(
                ATHLTHTheme.cardWarm,
                in:
                    RoundedRectangle(
                        cornerRadius: 18,
                        style:
                            .continuous
                    )
            )

            Button {
                send()
            } label: {
                if chat.isSending {
                    ProgressView()
                        .frame(
                            width: 40,
                            height: 40
                        )
                } else {
                    Image(
                        systemName:
                            "arrow.up"
                    )
                    .font(
                        .system(
                            size: 16,
                            weight: .bold
                        )
                    )
                    .foregroundStyle(
                        .white
                    )
                    .frame(
                        width: 40,
                        height: 40
                    )
                    .background(
                        ATHLTHTheme.vitality,
                        in: Circle()
                    )
                }
            }
            .buttonStyle(.plain)
            .disabled(
                draft
                    .trimmingCharacters(
                        in:
                            .whitespacesAndNewlines
                    )
                    .isEmpty ||
                chat.isSending
            )
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(
            .bottom,
            10
        )
        .background(
            .ultraThinMaterial
        )
    }

    private var closedComposer: some View {
        Label(
            resolvedStatus == "cancelled"
                ? ATHLTHLocalization.choose(
                    english:
                        "This event is cancelled. The chat is read-only.",
                    norwegian:
                        "Arrangementet er avlyst. Chatten er skrivebeskyttet."
                )
                : ATHLTHLocalization.choose(
                    english:
                        "This event is completed. The chat is read-only.",
                    norwegian:
                        "Arrangementet er fullført. Chatten er skrivebeskyttet."
                ),
            systemImage: "lock.fill"
        )
        .font(.caption)
        .foregroundStyle(
            .secondary
        )
        .frame(
            maxWidth: .infinity
        )
        .padding(14)
        .background(
            .ultraThinMaterial
        )
    }

    private func send() {
        let message = draft
        draft = ""

        Task {
            let sent =
                await chat.sendMessage(
                    message
                )

            if !sent {
                draft = message
            }
        }
    }
}

private struct EventChatMessageRow:
    View
{
    let message:
        CommunityEventChatMessageRecord
    let profile: SocialProfileCard?
    let isOwn: Bool

    var body: some View {
        switch message.kind {
        case "system":
            systemMessage

        case "status":
            statusMessage

        default:
            chatMessage
        }
    }

    private var systemMessage: some View {
        HStack {
            Spacer()

            Label(
                systemMessageText(
                    message.body
                ),
                systemImage:
                    systemMessageIcon(
                        message.body
                    )
            )
            .font(
                .caption.weight(
                    .semibold
                )
            )
            .foregroundStyle(
                .secondary
            )
            .padding(
                .horizontal,
                12
            )
            .padding(
                .vertical,
                7
            )
            .background(
                ATHLTHTheme.cardWarm,
                in: Capsule()
            )

            Spacer()
        }
        .padding(.vertical, 3)
    }

    private var statusMessage: some View {
        VStack(
            alignment: .leading,
            spacing: 7
        ) {
            HStack(spacing: 7) {
                Image(
                    systemName:
                        "megaphone.fill"
                )
                .foregroundStyle(
                    ATHLTHTheme.vitality
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Status from organizer",
                        norwegian:
                            "Status fra arrangør"
                    )
                )
                .font(
                    .caption.weight(
                        .bold
                    )
                )

                Spacer()

                Text(
                    message.createdAt
                        .formatted(
                            date: .omitted,
                            time: .shortened
                        )
                )
                .font(.caption2)
                .foregroundStyle(
                    .secondary
                )
            }

            Text(message.body)
                .font(
                    .subheadline
                        .weight(.semibold)
                )
        }
        .padding(13)
        .background(
            ATHLTHTheme
                .surfaceSage,
            in:
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
            .stroke(
                ATHLTHTheme.vitality
                    .opacity(0.18),
                lineWidth: 1
            )
        }
    }

    private var chatMessage: some View {
        HStack(
            alignment: .bottom,
            spacing: 8
        ) {
            if isOwn {
                Spacer(minLength: 48)
            } else {
                EventChatAvatar(
                    profile: profile,
                    size: 28
                )
            }

            VStack(
                alignment:
                    isOwn
                        ? .trailing
                        : .leading,
                spacing: 3
            ) {
                if !isOwn {
                    Text(
                        profile?
                            .resolvedName ??
                        ATHLTHLocalization
                            .choose(
                                english:
                                    "ATHLTH athlete",
                                norwegian:
                                    "ATHLTH-utøver"
                            )
                    )
                    .font(.caption2)
                    .foregroundStyle(
                        .secondary
                    )
                }

                Text(message.body)
                    .font(.subheadline)
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )
                    .padding(
                        .horizontal,
                        12
                    )
                    .padding(
                        .vertical,
                        9
                    )
                    .background(
                        isOwn
                            ? ATHLTHTheme
                                .vitalitySoft
                            : ATHLTHTheme
                                .cardWarm,
                        in:
                            RoundedRectangle(
                                cornerRadius: 17,
                                style:
                                    .continuous
                            )
                    )

                Text(
                    message.createdAt
                        .formatted(
                            date: .omitted,
                            time: .shortened
                        )
                )
                .font(.caption2)
                .foregroundStyle(
                    .secondary
                )
            }

            if !isOwn {
                Spacer(minLength: 48)
            }
        }
    }

    private func systemMessageText(
        _ code: String
    ) -> String {
        switch code {
        case "event_started":
            return ATHLTHLocalization.choose(
                english:
                    "The event has started",
                norwegian:
                    "Arrangementet er startet"
            )
        case "event_completed":
            return ATHLTHLocalization.choose(
                english:
                    "The event is completed",
                norwegian:
                    "Arrangementet er fullført"
            )
        case "event_cancelled":
            return ATHLTHLocalization.choose(
                english:
                    "The event was cancelled",
                norwegian:
                    "Arrangementet ble avlyst"
            )
        default:
            return code
        }
    }

    private func systemMessageIcon(
        _ code: String
    ) -> String {
        switch code {
        case "event_started":
            return "play.fill"
        case "event_completed":
            return "checkmark.seal.fill"
        case "event_cancelled":
            return "xmark.circle.fill"
        default:
            return "info.circle.fill"
        }
    }
}

private struct EventChatAvatar:
    View
{
    let profile: SocialProfileCard?
    let size: CGFloat

    var body: some View {
        Group {
            if let rawURL =
                    profile?.avatarURL,
               let url =
                    URL(string: rawURL) {
                ATHLTHStorageImage(
                    url: url
                ) { phase in
                    switch phase {
                    case .success(
                        let image
                    ):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(
            width: size,
            height: size
        )
        .clipShape(Circle())
    }

    private var placeholder: some View {
        Circle()
            .fill(
                ATHLTHTheme.accentSoft
            )
            .overlay {
                Image(
                    systemName:
                        "person.fill"
                )
                .font(
                    .system(
                        size:
                            size * 0.38
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme.accent
                )
            }
    }
}

