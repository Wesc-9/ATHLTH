import Foundation
import UserNotifications

@MainActor
final class MessagingStore: ObservableObject {
    @Published private(set) var conversations: [DirectConversationRecord] = [] {
        didSet { inboxMemo.clear() }
    }
    @Published private(set) var recentMessages: [DirectMessageRecord] = [] {
        didSet { inboxMemo.clear() }
    }
    private let inboxMemo = ATHLTHProjectionMemo<UUID, ATHLTHInboxProjection>()

    private func inboxProjection(for owner: UUID) -> ATHLTHInboxProjection {
        inboxMemo.value(for: owner) {
            let signpost = ATHLTHPerformance.begin("InboxProjection")
            defer { ATHLTHPerformance.end("InboxProjection", id: signpost) }
            return ATHLTHInboxProjection(owner: owner, conversations: conversations, messages: recentMessages)
        }
    }
    @Published private(set) var messagesByConversation: [UUID: [DirectMessageRecord]] = [:]
    @Published private(set) var pinnedConversationIDs: Set<UUID> = []
    @Published private(set) var archivedConversationIDs: Set<UUID> = []
    @Published private(set) var isRefreshing = false
    @Published var errorMessage: String?
    @Published private(set) var preferenceSyncError: String?

    private let service: SupabaseMessagingService
    private var lastRefreshAt: Date?
    private var preferenceAccountID: UUID?
    private var preferences: [UUID: ATHLTHConversationPreference] = [:]
    private var preferenceSyncTask: Task<Void, Never>?
    private var isPreferencesSyncing = false
    private var preferenceSyncPending = false
    private var withdrawalsInFlight: Set<UUID> = []
    private var reactionsInFlight: Set<UUID> = []
    private var reconcilingSharedOnly = false
    private var accountGeneration = UUID()
    // Drafts survive closing a conversation, but never sign-out, account
    // changes or process termination. Do not persist private unsent text.
    private var textDrafts: [UUID: String] = [:]
    private struct PendingDirectSend: Equatable {
        let id: UUID
        let body: String?
        let attachment: MessageShareDraft?
        let replyTargetID: UUID?
    }
    private var pendingDirectSends: [UUID: PendingDirectSend] = [:]
    private var directSendsInFlight: Set<UUID> = []

    // Keep the newest messages visible; expand the window only on request.
    private static let messagePageSize = 300
    private static let maximumMessageWindow = 900
    @Published private(set) var messageWindowLimits: [UUID: Int] = [:]
    private var conversationRefreshInFlight: Set<UUID> = []
    // Source-scoped authoritative invitation data, independent of the inbox
    // summary limit and unrelated conversation refreshes.
    @Published private(set) var plannedInvitationMessages: [UUID: [DirectMessageRecord]] = [:]
    private var invitationReadGeneration: [UUID: UUID] = [:]
    private var invitationResponsesInFlight: Set<UUID> = []

    func refreshPlannedInvitation(_ sourceID: UUID) async throws -> [DirectMessageRecord] {
        guard let owner = currentUserID, preferenceAccountID == owner else { throw CancellationError() }
        let account = accountGeneration
        let request = UUID()
        invitationReadGeneration[sourceID] = request
        let rows = try await service.loadPlannedWorkoutInvitationMessages(sourceWorkoutID: sourceID)
        guard ownsRequest(owner, generation: account) else { throw CancellationError() }
        guard invitationReadGeneration[sourceID] == request else {
            // A later authoritative request superseded this one.
            return rows
        }
        if plannedInvitationMessages[sourceID] != rows {
            if plannedInvitationMessages.count >= 32, plannedInvitationMessages[sourceID] == nil,
               let evict = plannedInvitationMessages.keys.first {
                plannedInvitationMessages.removeValue(forKey: evict)
            }
            plannedInvitationMessages[sourceID] = rows
        }
        return rows
    }

    func respondToPlannedInvitation(_ invitation: DirectMessageRecord, accept: Bool,
                                    session: AppSessionStore) async throws {
        func failure(_ en: String, _ no: String) -> NSError {
            NSError(domain: "ATHLTH.PlannedInvitation", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: en, norwegian: no)])
        }
        guard let owner = currentUserID, session.profile.userID == owner, session.signedIn,
              preferenceAccountID == owner, invitation.recipientID == owner,
              invitation.attachmentKind == .workout, invitation.shareVersion == 2,
              let sourceID = invitation.sourceObjectID,
              invitation.sourceOwnerID == invitation.senderID,
              let original = invitation.decodeSnapshot(PlannedSession.self) else {
            throw failure(ATHLTHLocalization.choose(english: "Invitation unavailable.", norwegian: "Invitasjonen er utilgjengelig."), "Invitasjonen er utilgjengelig.")
        }
        guard invitationResponsesInFlight.insert(sourceID).inserted else { throw CancellationError() }
        let account = accountGeneration
        defer { if accountGeneration == account { invitationResponsesInFlight.remove(sourceID) } }
        let organizer = invitation.senderID
        func checkAccount() throws {
            guard ownsRequest(owner, generation: account), session.signedIn,
                  session.profile.userID == owner else { throw CancellationError() }
        }
        let wanted: PlannedWorkoutInviteDecision = accept ? .accepted : .declined
        var rows = try await refreshPlannedInvitation(sourceID)
        try checkAccount()
        guard PlannedWorkoutWithdrawalPolicy.invitations(in: rows, sourceID: sourceID, organizerID: organizer)
            .contains(where: { $0.recipientID == owner && $0.conversationID == invitation.conversationID }),
            PlannedWorkoutWithdrawalPolicy.cancellation(in: rows, sourceID: sourceID,
                organizerID: organizer, recipientID: owner) == nil else {
            throw failure(ATHLTHLocalization.choose(english: "Invitation withdrawn or unavailable.", norwegian: "Invitasjonen er trukket tilbake eller utilgjengelig."), "Invitasjonen er trukket tilbake eller utilgjengelig.")
        }
        let previous = PlannedWorkoutWithdrawalPolicy.latestDecision(in: rows, sourceID: sourceID,
            organizerID: organizer, recipientID: owner)
        if let previous, previous != wanted {
            throw failure(ATHLTHLocalization.choose(english: "This invitation has already been answered.", norwegian: "Invitasjonen er allerede besvart."), "Invitasjonen er allerede besvart.")
        }
        var agreed = original
        if accept {
            let live = TrainTogetherLiveDraftStore()
            await live.refresh(sourceID)
            try checkAccount()
            if let error = live.errorMessage { throw failure(error, error) }
            guard !live.isWithdrawn(sourceID), live.draft?.cancelledAt == nil else {
                throw failure("Invitation withdrawn.", "Invitasjonen er trukket tilbake.")
            }
            if previous == nil && live.draft?.proposedStart != nil {
                throw failure("Resolve the proposed date first.", "Avklar det nye datoforslaget før du godtar invitasjonen.")
            }
            if let workout = live.workout { agreed = workout }
        }
        if previous == nil {
            guard PlannedWorkoutInvitationPresentationState.resolve(start: agreed.scheduledStart,
                decision: nil, organizerCancelled: false).canRespond else {
                throw failure("This invitation has ended.", "Invitasjonen har utløpt.")
            }
            let response = PlannedWorkoutInviteResponse(sourceWorkoutID: sourceID, decision: wanted)
            let draft = try MessageShareDraft(kind: .workout, title: agreed.title,
                subtitle: accept
                    ? ATHLTHLocalization.choose(english: "Invitation accepted", norwegian: "Invitasjonen er godtatt")
                    : ATHLTHLocalization.choose(english: "Invitation declined", norwegian: "Invitasjonen er avslått"),
                snapshot: response, sourceObjectID: sourceID, sourceOwnerID: organizer, shareVersion: 3)
            let sent = await send(to: organizer, conversationID: invitation.conversationID, body: nil, attachment: draft)
            try checkAccount()
            // Verify even if the transport lost its acknowledgement. Never
            // present a successful acceptance until the server confirms it.
            rows = try await refreshPlannedInvitation(sourceID)
            try checkAccount()
            guard PlannedWorkoutWithdrawalPolicy.latestDecision(in: rows, sourceID: sourceID,
                organizerID: organizer, recipientID: owner) == wanted else {
                throw failure(sent ? ATHLTHLocalization.choose(english: "Could not verify the response.", norwegian: "Kunne ikke bekrefte svaret.") : ATHLTHLocalization.choose(english: "Could not send the response.", norwegian: "Kunne ikke sende svaret."),
                              sent ? "Kunne ikke bekrefte svaret." : "Kunne ikke sende svaret.")
            }
        }
        guard PlannedWorkoutWithdrawalPolicy.cancellation(in: rows, sourceID: sourceID,
            organizerID: organizer, recipientID: owner) == nil else {
            session.syncSharedWorkoutLifecycles(from: rows)
            throw failure("Invitation withdrawn.", "Invitasjonen er trukket tilbake.")
        }
        if accept {
            // Repeated confirmation must preserve the guest's own settings.
            let existing = (session.standalonePlannedSessions + session.savedWorkoutTemplates).contains {
                $0.sharedSourceSessionID == sourceID && $0.sharedSourceOwnerID == organizer
            }
            if !existing {
                var copy = agreed
                copy.gearIDs = []
                copy.spotifyPlaylist = nil
                copy.spotifyAutoplayOnStart = false
                copy.spotifyIntervalTrack = nil
                copy.sharedSourceOwnerID = organizer
                copy.sharedSourceSessionID = sourceID
                if copy.scheduledStart != nil { session.addStandalonePlannedSession(copy) }
                else { session.saveSharedWorkout(copy, sourceOwnerID: organizer, sourceSessionID: sourceID) }
            }
        }
        session.syncSharedWorkoutLifecycles(from: rows)
        await refreshConversation(invitation.conversationID)
    }

    // Personal reminder only; do not rewrite server read receipts.
    @Published private(set) var manuallyUnreadConversationIDs: Set<UUID> = []

    func markConversationUnreadForLater(_ id: UUID) {
        guard let owner = currentUserID, preferenceAccountID == owner,
              conversations.contains(where: { $0.id == id && $0.requestStatus == .accepted })
        else { return }
        manuallyUnreadConversationIDs.insert(id)
    }

    func clearUnreadReminder(_ id: UUID) {
        guard let owner = currentUserID, preferenceAccountID == owner else { return }
        manuallyUnreadConversationIDs.remove(id)
    }

    struct ComposerPreview: Equatable {
        let id: UUID
        let text: String
    }
    @Published private(set) var composerPreviews: [UUID: ComposerPreview] = [:]

    func observeThreadChanges(owner: UUID, conversation: UUID,
                              onChange: @escaping @MainActor @Sendable () -> Void,
                              onStatus: @escaping @MainActor @Sendable (Bool) -> Void) async {
        guard preferenceAccountID == owner, currentUserID == owner else { return }
        await service.observeThreadChanges(owner: owner, conversation: conversation,
                                           onChange: onChange, onStatus: onStatus)
    }

    func canLoadOlderMessages(in conversationID: UUID) -> Bool {
        let limit = messageWindowLimits[conversationID] ?? Self.messagePageSize
        return limit < Self.maximumMessageWindow &&
            (messagesByConversation[conversationID]?.count ?? 0) >= limit
    }

    func loadOlderMessages(in conversationID: UUID) async {
        guard canLoadOlderMessages(in: conversationID) else { return }
        let current = messageWindowLimits[conversationID] ?? Self.messagePageSize
        await refreshConversation(conversationID,
            requestedLimit: min(Self.maximumMessageWindow, current + Self.messagePageSize))
    }

    func textDraft(for recipient: UUID, owner: UUID) -> String {
        guard preferenceAccountID == owner else { return "" }
        return textDrafts[recipient] ?? ""
    }

    func setTextDraft(_ text: String, for recipient: UUID, owner: UUID) {
        guard preferenceAccountID == owner else { return }
        if text.isEmpty {
            textDrafts.removeValue(forKey: recipient)
        } else {
            textDrafts[recipient] = text
        }
    }

    private func ownsRequest(_ owner: UUID, generation: UUID) -> Bool {
        !Task.isCancelled && accountGeneration == generation &&
            preferenceAccountID == owner && currentUserID == owner
    }

    init(service: SupabaseMessagingService = SupabaseMessagingService()) {
        self.service = service
    }

    var currentUserID: UUID? {
        service.currentUserID
    }

    var unreadCount: Int {
        guard let owner = currentUserID, preferenceAccountID == owner else { return 0 }
        return inboxProjection(for: owner).unreadCount
    }

    var incomingMessageRequests: [DirectConversationRecord] {
        guard let owner = currentUserID, preferenceAccountID == owner else { return [] }
        return inboxProjection(for: owner).incoming
    }

    var outgoingMessageRequests: [DirectConversationRecord] {
        guard let owner = currentUserID, preferenceAccountID == owner else { return [] }
        return inboxProjection(for: owner).outgoing
    }

    var messageRequestCount: Int {
        guard let owner = currentUserID, preferenceAccountID == owner else { return 0 }
        return inboxProjection(for: owner).requestCount
    }

    func unreadCount(for conversationID: UUID) -> Int {
        guard let owner = currentUserID, preferenceAccountID == owner else { return 0 }
        return inboxProjection(for: owner).unreadByConversation[conversationID] ?? 0
    }

    func conversation(with userID: UUID) -> DirectConversationRecord? {
        guard let currentUserID else { return nil }
        return conversations.first {
            $0.otherUserID(for: currentUserID) == userID
        }
    }

    func lastMessage(for conversationID: UUID) -> DirectMessageRecord? {
        guard let owner = currentUserID, preferenceAccountID == owner else { return nil }
        return inboxProjection(for: owner).latestByConversation[conversationID]
    }

    func switchAccount(_ userID: UUID?) {
        guard preferenceAccountID != userID else { return }
        preferenceSyncTask?.cancel()
        preferenceSyncTask = nil
        preferenceAccountID = userID
        accountGeneration = UUID()
        textDrafts.removeAll()
        reactionsInFlight.removeAll()
        pendingDirectSends.removeAll()
        directSendsInFlight.removeAll()
        messageWindowLimits.removeAll()
        manuallyUnreadConversationIDs.removeAll()
        plannedInvitationMessages.removeAll()
        invitationReadGeneration.removeAll()
        invitationResponsesInFlight.removeAll()
        composerPreviews.removeAll()
        conversationRefreshInFlight.removeAll()
        isRefreshing = false
        isPreferencesSyncing = false
        preferenceSyncPending = false
        errorMessage = nil
        lastRefreshAt = nil
        preferenceSyncError = nil
        conversations = []
        recentMessages = []
        messagesByConversation = [:]
        pinnedConversationIDs = []
        archivedConversationIDs = []
        preferences = [:]
        guard let userID else { return }

        let defaults = UserDefaults.standard
        let key = preferenceStorageKey(userID)
        if let data = defaults.data(forKey: key),
           let cached = try? JSONDecoder().decode(
               [ATHLTHConversationPreference].self, from: data
           ) {
            preferences = Dictionary(
                cached.map { ($0.conversationID, $0) },
                uniquingKeysWith: { current, _ in current }
            )
        } else {
            // Device-only lists from earlier versions are converted into
            // low-priority snapshots. Server changes win over these imports.
            let initial = Date(timeIntervalSince1970: 1)
            let pinKey = "athlth.messaging.pinned.\(userID.uuidString.lowercased())"
            let archiveKey = "athlth.messaging.archived.\(userID.uuidString.lowercased())"
            let pinned = Set((defaults.stringArray(forKey: pinKey) ?? [])
                .compactMap(UUID.init(uuidString:)))
            let archived = Set((defaults.stringArray(forKey: archiveKey) ?? [])
                .compactMap(UUID.init(uuidString:)))
            for id in pinned.union(archived) {
                preferences[id] = ATHLTHConversationPreference(
                    conversationID: id,
                    pinnedAt: pinned.contains(id) ? initial : nil,
                    unpinnedAt: nil,
                    archivedAt: archived.contains(id) ? initial : nil,
                    unarchivedAt: nil
                )
            }
        }
        applyPreferences()
        schedulePreferenceSync()
    }

    func loadPinnedConversations() {
        // The signed-in AppSession identity owns account switching. A
        // still-restoring or stale Supabase session must never replace it
        // with another account's local conversation preferences.
        schedulePreferenceSync()
    }

    private func applyPreferences() {
        let pinned = Set(preferences.values.filter(\.isPinned).map(\.conversationID))
        let archived = Set(preferences.values.filter(\.isArchived).map(\.conversationID))
        if pinnedConversationIDs != pinned { pinnedConversationIDs = pinned }
        if archivedConversationIDs != archived { archivedConversationIDs = archived }
    }

    private func preferenceStorageKey(_ userID: UUID) -> String {
        "athlth.messaging.preferences.\(userID.uuidString.lowercased())"
    }

    private func savePreferences() {
        guard let userID = preferenceAccountID,
              let data = try? JSONEncoder().encode(
                Array(preferences.values)
              ) else { return }
        UserDefaults.standard.set(data, forKey: preferenceStorageKey(userID))
        schedulePreferenceSync()
    }

    private func schedulePreferenceSync() {
        guard preferenceAccountID != nil else { return }
        if isPreferencesSyncing {
            preferenceSyncPending = true
            return
        }
        preferenceSyncTask?.cancel()
        preferenceSyncTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(450)) }
            catch { return }
            await self?.refreshPreferences()
        }
    }

    func refreshPreferences() async {
        guard let userID = preferenceAccountID, currentUserID == userID else { return }
        guard !isPreferencesSyncing else {
            preferenceSyncPending = true
            return
        }
        let generation = accountGeneration
        isPreferencesSyncing = true
        preferenceSyncPending = false
        defer {
            if accountGeneration == generation {
                isPreferencesSyncing = false
                if preferenceSyncPending {
                    preferenceSyncPending = false
                    schedulePreferenceSync()
                }
            }
        }
        do {
            let merged = try await ATHLTHConversationPreferenceSyncService
                .reconcile(userID: userID, local: preferences)
            guard ownsRequest(userID, generation: generation) else {
                return
            }
            // Never lose a pin/archive edit made while the request ran.
            let reconciled = ATHLTHConversationPreferenceSyncService.merged(
                local: preferences, remote: merged
            )
            // An unchanged successful poll needs no projection rebuild,
            // JSON encoding or disk write. Local edits persist separately.
            if preferences != reconciled {
                preferences = reconciled
                applyPreferences()
                if let data = try? JSONEncoder().encode(Array(preferences.values)) {
                    UserDefaults.standard.set(data, forKey: preferenceStorageKey(userID))
                }
            }
            if preferenceSyncError != nil { preferenceSyncError = nil }
        } catch is CancellationError {
            return
        } catch {
            guard ownsRequest(userID, generation: generation) else { return }
            preferenceSyncError = ATHLTHLocalization.choose(
                english: "Conversation preferences are saved locally until sync succeeds.",
                norwegian: "Samtalevalg er lagret lokalt til synkronisering lykkes."
            )
        }
    }

    func isPinned(_ conversationID: UUID) -> Bool {
        pinnedConversationIDs.contains(conversationID)
    }

    func togglePinned(_ conversationID: UUID) {
        guard preferenceAccountID != nil else { return }
        var value = preferences[conversationID] ??
            ATHLTHConversationPreference(
                conversationID: conversationID,
                pinnedAt: nil, unpinnedAt: nil,
                archivedAt: nil, unarchivedAt: nil
            )
        if value.isPinned {
            value.unpinnedAt = Date()
        } else {
            value.pinnedAt = Date()
        }
        preferences[conversationID] = value
        applyPreferences()
        persistPinnedConversations()
        savePreferences()
    }

    func isArchived(
        _ conversationID: UUID
    ) -> Bool {
        archivedConversationIDs
            .contains(
                conversationID
            )
    }

    func toggleArchived(_ conversationID: UUID) {
        guard preferenceAccountID != nil else { return }
        var value = preferences[conversationID] ??
            ATHLTHConversationPreference(
                conversationID: conversationID,
                pinnedAt: nil, unpinnedAt: nil,
                archivedAt: nil, unarchivedAt: nil
            )
        if value.isArchived {
            value.unarchivedAt = Date()
        } else {
            value.archivedAt = Date()
        }
        preferences[conversationID] = value
        applyPreferences()
        persistArchivedConversations()
        savePreferences()
    }

    private var pinnedStorageKey: String? {
        guard let currentUserID else { return nil }
        return "athlth.messaging.pinned.\(currentUserID.uuidString.lowercased())"
    }

    private var archiveStorageKey:
        String? {
        guard let currentUserID else {
            return nil
        }

        return
            "athlth.messaging.archived." +
            currentUserID.uuidString
                .lowercased()
    }

    private func persistPinnedConversations() {
        guard let key = pinnedStorageKey else { return }

        UserDefaults.standard.set(
            pinnedConversationIDs
                .map(\.uuidString)
                .sorted(),
            forKey: key
        )
    }

    private func persistArchivedConversations() {
        guard let key =
                archiveStorageKey
        else {
            return
        }

        UserDefaults.standard.set(
            archivedConversationIDs
                .map(\.uuidString)
                .sorted(),
            forKey: key
        )
    }

    func refresh(
        force: Bool = false
    ) async {
        guard let owner = currentUserID, preferenceAccountID == owner,
              !isRefreshing
        else {
            return
        }

        if !force,
           let lastRefreshAt,
           Date().timeIntervalSince(lastRefreshAt) < 60 {
            return
        }

        let generation = accountGeneration
        isRefreshing = true
        errorMessage = nil
        defer { if accountGeneration == generation { isRefreshing = false } }

        do {
            async let conversationsTask = service.loadConversations()
            async let messagesTask = service.loadInboxMessages()

            let refreshedConversations =
                try await conversationsTask
            let refreshedMessages =
                try await messagesTask
            guard ownsRequest(owner, generation: generation) else { return }

            if conversations !=
                refreshedConversations {
                conversations =
                    refreshedConversations
            }
            if recentMessages !=
                refreshedMessages {
                recentMessages =
                    refreshedMessages
            }
            lastRefreshAt = Date()
            await syncApplicationIconBadge()
            guard ownsRequest(owner, generation: generation) else { return }
            await refreshPreferences()
        } catch is CancellationError {
            return
        } catch {
            guard ownsRequest(owner, generation: generation) else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func syncApplicationIconBadge()
        async {
        // The root tab owns the app-icon badge so Messages cannot overwrite
        // notification/import counts (or revive stale hidden inbox rows).
    }

    func openConversation(with userID: UUID) async throws -> UUID {
        guard let owner = currentUserID, preferenceAccountID == owner else { throw CancellationError() }
        let generation = accountGeneration
        if let existing = conversation(with: userID),
           existing.requestStatus == .accepted {
            return existing.id
        }

        // Pending conversations are intentionally re-checked by the backend.
        // If the two athletes have become mutual followers since the request
        // was created, the conversation can be promoted to accepted without
        // forcing a second request.
        let conversationID =
            try await service
                .getOrCreateConversation(
                    with: userID
                )

        guard ownsRequest(owner, generation: generation) else { throw CancellationError() }
        // Hydrate the exact conversation first. The global inbox and its
        // preference sync must not delay opening a single conversation.
        if let conversation =
                try await service
                    .loadConversation(
                        id: conversationID
                    ) {
            guard ownsRequest(owner, generation: generation) else { throw CancellationError() }
            upsertConversation(
                conversation
            )
        }

        guard ownsRequest(owner, generation: generation) else { throw CancellationError() }
        return conversationID
    }

    private func upsertConversation(
        _ conversation:
            DirectConversationRecord
    ) {
        if let index =
                conversations
                    .firstIndex(
                        where: {
                            $0.id ==
                                conversation.id
                        }
                    ) {
            conversations[index] =
                conversation
        } else {
            conversations.append(
                conversation
            )
        }

        conversations.sort {
            ($0.lastMessageAt ??
                $0.createdAt) >
            ($1.lastMessageAt ??
                $1.createdAt)
        }
    }

    func respondToMessageRequest(
        _ conversationID: UUID,
        accept: Bool
    ) async -> Bool {
        guard let owner = currentUserID, preferenceAccountID == owner else { return false }
        let generation = accountGeneration
        errorMessage = nil

        do {
            try await service.respondToMessageRequest(
                conversationID: conversationID,
                accept: accept
            )
            guard ownsRequest(owner, generation: generation) else { return false }

            if accept {
                // Hydrate the thread immediately so the request bar can turn
                // into the normal composer without waiting for the inbox
                // refresh throttle.
                await refreshConversation(
                    conversationID
                )
            } else {
                // A declined request leaves the thread, but its delivered push
                // should disappear from Notification Center immediately.
                await clearDeliveredNotifications(
                    for:
                        conversationID
                )
                guard ownsRequest(owner, generation: generation) else { return false }
                await refresh(
                    force: true
                )
            }

            return ownsRequest(owner, generation: generation)
        } catch {
            guard ownsRequest(owner, generation: generation) else { return false }
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    func refreshConversation(_ conversationID: UUID, requestedLimit: Int? = nil, polling: Bool = false, onThreadReady: (() -> Void)? = nil) async {
        guard let owner = currentUserID, preferenceAccountID == owner else { return }
        let generation = accountGeneration
        // A polling refresh may already be running when the user opens
        // the thread or asks for older messages. Do not drop that request.
        while conversationRefreshInFlight.contains(conversationID) {
            guard !polling, requestedLimit != nil || onThreadReady != nil else { return }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            guard ownsRequest(owner, generation: generation) else { return }
        }
        guard ownsRequest(owner, generation: generation),
              conversationRefreshInFlight.insert(conversationID).inserted else { return }
        defer {
            if accountGeneration == generation { conversationRefreshInFlight.remove(conversationID) }
        }
        let limit = max(requestedLimit ?? Self.messagePageSize, messageWindowLimits[conversationID] ?? Self.messagePageSize)
        do {
            let messages = try await service.loadMessages(conversationID: conversationID, limit: limit)
            guard ownsRequest(owner, generation: generation) else { return }

            let previous = messagesByConversation[conversationID]
            let changed = previous != messages
            var markedUnread = false
            if let currentUserID {
                let unread = messages.filter {
                    $0.recipientID == currentUserID && $0.readAt == nil && $0.deletedAt == nil
                }.map(\.id)

                if !unread.isEmpty {
                    markedUnread = true
                    // Commit actual read state before publishing the text. A
                    // concurrent successful retraction must not appear here.
                    try await service.markConversationRead(conversationID, messageIDs: unread)
                    let confirmed = try await service.loadMessages(conversationID: conversationID, limit: limit)
                    guard ownsRequest(owner, generation: generation) else { return }
                    let loadedIDs = Set(messages.map(\.id))
                    let visible = confirmed.filter {
                        loadedIDs.contains($0.id) || $0.senderID == currentUserID
                    }
                    if messagesByConversation[conversationID] != visible {
                        messagesByConversation[conversationID] = visible
                    }
                    markConversationReadLocally(conversationID: conversationID,
                                                currentUserID: currentUserID, markedAt: Date(), messageIDs: Set(unread))
                } else if changed {
                    messagesByConversation[conversationID] = messages
                }

                if messageWindowLimits[conversationID] != limit {
                    messageWindowLimits[conversationID] = limit
                }
                if !polling || changed || markedUnread {
                    await clearDeliveredNotifications(for: conversationID)
                }
            }

            // The message window is ready before global inbox and preference sync.
            guard ownsRequest(owner, generation: generation) else { return }
            onThreadReady?()
            if changed || markedUnread {
                await refresh(force: true)
            }
            guard ownsRequest(owner, generation: generation) else { return }

            // Full inbox refreshes must not make a just-created pending
            // request disappear locally before its first message is sent.
            if let conversation =
                    try await service
                        .loadConversation(
                            id: conversationID
                        ) {
                guard ownsRequest(owner, generation: generation) else { return }
                if conversations.first(where: { $0.id == conversationID }) != conversation {
                    upsertConversation(conversation)
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard ownsRequest(owner, generation: generation) else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func markConversationReadLocally(
        conversationID: UUID,
        currentUserID: UUID,
        markedAt: Date,
        messageIDs: Set<UUID>
    ) {
        func marked(
            _ message:
                DirectMessageRecord
        ) -> DirectMessageRecord {
            guard message.conversationID ==
                    conversationID,
                  message.recipientID ==
                    currentUserID,
                  message.readAt == nil,
                  messageIDs.contains(message.id)
            else {
                return message
            }

            return DirectMessageRecord(
                id: message.id,
                conversationID:
                    message.conversationID,
                senderID:
                    message.senderID,
                recipientID:
                    message.recipientID,
                body: message.body,
                attachmentKindRaw:
                    message.attachmentKindRaw,
                attachmentTitle:
                    message.attachmentTitle,
                attachmentSubtitle:
                    message.attachmentSubtitle,
                attachmentPayload:
                    message.attachmentPayload,
                shareVersion:
                    message.shareVersion,
                sourceObjectID:
                    message.sourceObjectID,
                sourceOwnerID:
                    message.sourceOwnerID,
                createdAt:
                    message.createdAt,
                readAt: markedAt,
                deletedAt:
                    message.deletedAt,
                reactions: message.reactions
            )
        }

        if let thread =
                messagesByConversation[
                    conversationID
                ] {
            messagesByConversation[
                conversationID
            ] = thread.map(marked)
        }

        recentMessages =
            recentMessages.map(marked)
    }

    private func clearDeliveredNotifications(
        for conversationID: UUID
    ) async {
        let center =
            UNUserNotificationCenter
                .current()

        let identifiers:
            [String] =
            await withCheckedContinuation {
                continuation in
                center.getDeliveredNotifications {
                    notifications in

                    // UNNotification is not Sendable. Resolve the identifiers
                    // inside NotificationCenter's callback and only pass the
                    // value-type String array across the continuation.
                    let matchingIdentifiers =
                        notifications.compactMap {
                            notification -> String?
                            in
                            let userInfo =
                                notification.request
                                    .content
                                    .userInfo

                            guard
                                userInfo[
                                    "athlth_entity_type"
                                ] as? String ==
                                    "direct_conversation",
                                let rawID =
                                    userInfo[
                                        "athlth_entity_id"
                                    ] as? String,
                                UUID(
                                    uuidString:
                                        rawID
                                ) ==
                                    conversationID
                            else {
                                return nil
                            }

                            return notification
                                .request
                                .identifier
                        }

                    continuation.resume(
                        returning:
                            matchingIdentifiers
                    )
                }
            }

        guard !identifiers.isEmpty
        else {
            return
        }

        center
            .removeDeliveredNotifications(
                withIdentifiers:
                    identifiers
            )
    }

    func react(to message: DirectMessageRecord, with reaction: DirectMessageReaction?) async -> Bool {
        guard let owner = currentUserID, preferenceAccountID == owner,
              ATHLTHNetworkAvailability.permitsNetworkAttempt,
              conversations.contains(where: { $0.id == message.conversationID &&
                  $0.requestStatus == .accepted && $0.otherUserID(for: owner) != nil }),
              let current = messages(in: message.conversationID).first(where: { $0.id == message.id }),
              current.supportsReactions,
              reactionsInFlight.insert(message.id).inserted else { return false }
        let generation = accountGeneration
        defer { if generation == accountGeneration { reactionsInFlight.remove(message.id) } }
        errorMessage = nil
        do {
            let rows = try await service.setReaction(messageID: message.id, reaction: reaction)
            guard ownsRequest(owner, generation: generation) else { return false }
            if var thread = messagesByConversation[message.conversationID],
               let index = thread.firstIndex(where: { $0.id == message.id }), thread[index].deletedAt == nil {
                thread[index].reactions = rows
                if messagesByConversation[message.conversationID] != thread {
                    messagesByConversation[message.conversationID] = thread
                }
            }
            // Realtime reconciliation uses the existing thread subscription.
            return true
        } catch {
            guard ownsRequest(owner, generation: generation) else { return false }
            errorMessage = ATHLTHLocalization.choose(english: "Could not update reaction. Try again.", norwegian: "Kunne ikke oppdatere reaksjonen. Prøv igjen.")
            return false
        }
    }

    func retractTextMessage(_ message: DirectMessageRecord) async -> Bool {
        guard let owner = currentUserID, preferenceAccountID == owner, message.senderID == owner,
              message.attachmentKindRaw == nil, message.readAt == nil,
              message.deletedAt == nil, !withdrawalsInFlight.contains(message.id) else { return false }
        let generation = accountGeneration
        withdrawalsInFlight.insert(message.id)
        defer { withdrawalsInFlight.remove(message.id) }
        do {
            let removed = try await service.retractUnreadMessage(message.id)
            guard ownsRequest(owner, generation: generation) else { return false }
            if removed {
                recentMessages.removeAll { $0.id == message.id }
                messagesByConversation[message.conversationID]?.removeAll { $0.id == message.id }
            }
            await refreshConversation(message.conversationID)
            guard ownsRequest(owner, generation: generation) else { return false }
            if !removed {
                errorMessage = ATHLTHLocalization.choose(
                    english: "The message can no longer be withdrawn.",
                    norwegian: "Meldingen kan ikke lenger trekkes tilbake.")
            }
            return removed
        } catch {
            guard ownsRequest(owner, generation: generation) else { return false }
            errorMessage = ATHLTHLocalization.choose(english: "Could not withdraw the message.", norwegian: "Kunne ikke trekke tilbake meldingen.")
            return false
        }
    }

    func cachedAcceptedConversation(with recipient: UUID, owner: UUID) -> UUID? {
        guard currentUserID == owner, preferenceAccountID == owner,
              let conversation = conversation(with: recipient),
              conversation.requestStatus == .accepted,
              ATHLTHDirectMessagePresentationPolicy.canOpenCachedConversation(conversation, owner: owner, friend: recipient,
                  hasMessages: !(messagesByConversation[conversation.id] ?? []).isEmpty) else { return nil }
        return conversation.id
    }

    func messages(in conversationID: UUID) -> [DirectMessageRecord] {
        messagesByConversation[conversationID] ?? []
    }

    func send(
        to recipientID: UUID,
        conversationID: UUID,
        body: String?,
        attachment: MessageShareDraft? = nil,
        clearMatchingTextDraft: Bool = false,
        replyTargetID: UUID? = nil
    ) async -> Bool {
        guard let owner = currentUserID, preferenceAccountID == owner else { return false }
        let generation = accountGeneration
        errorMessage = nil

        let cleanBody = body?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard cleanBody?.isEmpty == false || attachment != nil else { return false }
        if let replyTargetID {
            guard attachment == nil, cleanBody?.isEmpty == false,
                  conversations.contains(where: { $0.id == conversationID && $0.requestStatus == .accepted }),
                  let original = messages(in: conversationID).first(where: { $0.id == replyTargetID }),
                  ATHLTHDirectMessagePresentationPolicy.canReply(to: original, conversation: conversationID, owner: owner, friend: recipientID) else {
                errorMessage = ATHLTHLocalization.choose(english: "Original message is unavailable. Remove the reply to send as a new message.", norwegian: "Originalmeldingen er ikke tilgjengelig. Fjern svaret for å sende som ny melding.")
                return false
            }
        }

        // Only interactive composer retries reuse the ID. Independent
        // invitation and share actions keep their own identities.
        guard !clearMatchingTextDraft || directSendsInFlight.insert(conversationID).inserted else { return false }
        defer {
            if clearMatchingTextDraft, accountGeneration == generation {
                directSendsInFlight.remove(conversationID)
            }
        }
        let prior = pendingDirectSends[conversationID]
        let pending = clearMatchingTextDraft && prior?.body == cleanBody && prior?.attachment == attachment && prior?.replyTargetID == replyTargetID
            ? (prior ?? PendingDirectSend(id: UUID(), body: cleanBody, attachment: attachment, replyTargetID: replyTargetID))
            : PendingDirectSend(id: UUID(), body: cleanBody, attachment: attachment, replyTargetID: replyTargetID)
        if clearMatchingTextDraft {
            pendingDirectSends[conversationID] = pending
            if attachment == nil, let cleanBody, !cleanBody.isEmpty {
                composerPreviews[conversationID] = ComposerPreview(id: pending.id, text: cleanBody)
            }
        }
        defer {
            if accountGeneration == generation,
               composerPreviews[conversationID]?.id == pending.id {
                composerPreviews.removeValue(forKey: conversationID)
            }
        }

        do {
            try await service.sendMessage(
                conversationID: conversationID,
                to: recipientID,
                body: cleanBody,
                attachment: attachment,
                messageID: pending.id,
                replyTargetID: pending.replyTargetID
            )
            // Once the server confirms the insert, a cancelled view refresh
            // must not turn it into an apparent failed send and leave a duplicate draft.
            guard accountGeneration == generation, preferenceAccountID == owner,
                  currentUserID == owner else { return false }
            if clearMatchingTextDraft {
                if pendingDirectSends[conversationID] == pending {
                    pendingDirectSends.removeValue(forKey: conversationID)
                }
                if let body, textDrafts[recipientID] == body {
                    textDrafts.removeValue(forKey: recipientID)
                }
            }
            if !Task.isCancelled { await refreshConversation(conversationID) }
            return accountGeneration == generation && preferenceAccountID == owner && currentUserID == owner
        } catch {
            guard ownsRequest(owner, generation: generation) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Reconcile explicitly shared-only sessions on foreground/message refresh.
    /// Do not poll every calendar entry or cancel when fresh server state is unavailable.
    func reconcileSharedOnlyWorkouts(session: AppSessionStore, social: SocialStore) async {
        guard !reconcilingSharedOnly, let owner = currentUserID, owner == session.profile.userID,
              session.signedIn, social.coordinatedLobbySessionID == nil else { return }
        reconcilingSharedOnly = true
        defer { reconcilingSharedOnly = false }
        let now = Date()
        let candidates = session.standalonePlannedSessions.filter { workout in
            guard PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout(workout),
                  workout.trainTogetherAllowsSolo == false,
                  session.recordedTimes(for: workout.id) == nil,
                  let partner = workout.invitedPartnerID else { return false }
            let declined = PlannedWorkoutWithdrawalPolicy.latestDecision(in: recentMessages,
                sourceID: workout.id, organizerID: owner, recipientID: partner) == .declined
            return declined || (workout.scheduledStart.map { $0 <= now } ?? false)
        }.prefix(12)
        for candidate in candidates {
            guard !Task.isCancelled, currentUserID == owner, session.profile.userID == owner else { return }
            // Existing terminal withdrawal sends the notification and protects recorded starts.
            // Leave the entry unchanged on an offline/conflicting refresh; retry later.
            try? await withdrawPlannedWorkout(sourceID: candidate.id, session: session,
                social: social, automaticallyIfUnconfirmed: true)
        }
    }

    /// Shared by Messages, Calendar, Train and the planned lobby.
    /// Never remove the organizer's entry until all invitations are notified.
    func withdrawPlannedWorkout(
        sourceID: UUID, session: AppSessionStore, social: SocialStore,
        keepAsSolo: Bool = false, automaticallyIfUnconfirmed: Bool = false
    ) async throws {
        func failure(_ english: String, _ norwegian: String) -> NSError {
            NSError(domain: "ATHLTH.WorkoutWithdrawal", code: 1,
                userInfo: [NSLocalizedDescriptionKey:
                    ATHLTHLocalization.choose(english: english, norwegian: norwegian)])
        }
        guard let organizerID = currentUserID,
              organizerID == session.profile.userID,
              session.recordedTimes(for: sourceID) == nil else {
            throw failure("This workout cannot be withdrawn.", "Denne økten kan ikke trekkes tilbake.")
        }
        let soloWorkout: PlannedSession?
        if keepAsSolo {
            guard let planned = session.standalonePlannedSessions.first(where: {
                $0.id == sourceID && $0.cancelledAt == nil && !$0.isExplicitRestDay
            }), PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout(planned),
               social.coordinatedLobbySessionID == nil,
               social.currentJoinedWorkoutSessionID == nil else {
                throw failure("Independent training is unavailable.", "Alenetrening er ikke tilgjengelig.")
            }
            soloWorkout = planned.detachedTrainTogetherWorkout()
        } else {
            soloWorkout = nil
        }
        guard withdrawalsInFlight.insert(sourceID).inserted else {
            throw failure("Withdrawal is already in progress.", "Tilbaketrekking pågår allerede.")
        }
        defer { withdrawalsInFlight.remove(sourceID) }
        let messages = try await service.loadPlannedWorkoutInvitationMessages(sourceWorkoutID: sourceID)
        guard currentUserID == organizerID, session.profile.userID == organizerID else {
            throw failure("Account changed.", "Kontoen er endret.")
        }
        let invitations = PlannedWorkoutWithdrawalPolicy.invitations(
            in: messages, sourceID: sourceID, organizerID: organizerID
        )
        guard !invitations.isEmpty else {
            throw failure(ATHLTHLocalization.choose(english: "No sent invitation was found.", norwegian: "Fant ingen sendt invitasjon."), "Fant ingen sendt invitasjon.")
        }
        await social.refresh()
        let matchingLobbies = social.workoutSessions.filter {
            $0.creatorID == organizerID && $0.status == .active &&
            $0.invitePayload?.workout.id == sourceID
        }
        let lobbyIDs = Set(matchingLobbies.map(\.id))
        guard session.recordedTimes(for: sourceID) == nil,
              !social.workoutParticipants.contains(where: {
                  lobbyIDs.contains($0.sessionID) && $0.workoutStartedAt != nil
              }) else {
            throw failure("The shared workout has already started.", "Fellesøkten er allerede startet.")
        }
        if automaticallyIfUnconfirmed {
            guard matchingLobbies.isEmpty, currentUserID == organizerID,
                  session.profile.userID == organizerID,
                  let local = session.standalonePlannedSessions.first(where: { $0.id == sourceID }),
                  local.trainTogetherAllowsSolo == false, let partner = local.invitedPartnerID,
                  invitations.contains(where: { $0.recipientID == partner }) else { return }
            let live = TrainTogetherLiveDraftStore()
            await live.refresh(sourceID)
            guard !Task.isCancelled, currentUserID == organizerID, session.profile.userID == organizerID,
                  live.errorMessage == nil, let draft = live.draft, draft.cancelledAt == nil,
                  draft.ownerID == organizerID, draft.partnerID == partner,
                  let current = live.workout, current.trainTogetherAllowsSolo == false else { return }
            let fresh = try await service.loadPlannedWorkoutInvitationMessages(sourceWorkoutID: sourceID)
            guard currentUserID == organizerID, session.profile.userID == organizerID,
                  session.recordedTimes(for: sourceID) == nil,
                  social.coordinatedLobbySessionID == nil,
                  PlannedWorkoutWithdrawalPolicy.shouldCancelUnconfirmed(current,
                      decision: PlannedWorkoutWithdrawalPolicy.latestDecision(in: fresh, sourceID: sourceID,
                          organizerID: organizerID, recipientID: partner),
                      partnerApproved: draft.partnerApproved, pendingDate: draft.proposedStart != nil) else { return }
        }
        // The database cancels the lobby and draft atomically with the message.

        let change = WorkoutInviteLifecycleUpdate(
            sourceWorkoutID: sourceID, organizerID: organizerID,
            kind: .cancelled, updatedWorkout: nil, occurredAt: Date()
        )
        for invitation in invitations {
            guard currentUserID == organizerID, session.profile.userID == organizerID else {
                throw failure("Account changed.", "Kontoen er endret.")
            }
            if PlannedWorkoutWithdrawalPolicy.cancellation(
                in: messages, sourceID: sourceID, organizerID: organizerID,
                recipientID: invitation.recipientID
            ) != nil { continue }
            let attachment = try MessageShareDraft(
                kind: .workout, title: invitation.attachmentTitle ?? "ATHLTH",
                subtitle: ATHLTHLocalization.choose(
                    english: "Invitation withdrawn", norwegian: "Invitasjon trukket tilbake"),
                snapshot: change, sourceObjectID: sourceID,
                sourceOwnerID: organizerID, shareVersion: 6
            )
            try await service.sendMessage(
                conversationID: invitation.conversationID, to: invitation.recipientID,
                body: ATHLTHLocalization.choose(
                    english: "The planned shared workout has been cancelled.",
                    norwegian: "Den planlagte fellesøkten er avlyst."),
                attachment: attachment
            )
            await refreshConversation(invitation.conversationID)
        }
        guard currentUserID == organizerID, session.profile.userID == organizerID else { return }
        if let soloWorkout {
            guard currentUserID == organizerID, session.profile.userID == organizerID,
                  session.recordedTimes(for: sourceID) == nil else {
                throw failure("The workout can no longer be changed.", "Økten kan ikke lenger endres.")
            }
            // All withdrawal writes succeeded. Do not depend on a further
            // network read to retain the independent calendar occurrence.
            session.updateStandalonePlannedSession(soloWorkout)
            return
        }
        let latest = try await service.loadPlannedWorkoutInvitationMessages(sourceWorkoutID: sourceID)
        session.syncSharedWorkoutLifecycles(from: latest)
    }

    func reset() {
        manuallyUnreadConversationIDs.removeAll()
        plannedInvitationMessages.removeAll()
        invitationReadGeneration.removeAll()
        invitationResponsesInFlight.removeAll()
        composerPreviews.removeAll()
        conversations = []
        recentMessages = []
        messagesByConversation = [:]
        pinnedConversationIDs = []
        archivedConversationIDs = []
        errorMessage = nil
    }
}


enum MessagingStoreError: LocalizedError {
    case requestDeclined

    var errorDescription: String? {
        switch self {
        case .requestDeclined:
            return ATHLTHLocalization.choose(english: "This message request was declined.", norwegian: "Meldingsforespørselen ble avslått.")
        }
    }
}

/// A pure projection of the existing recent-message window. No new reads,
/// changes to unread semantics, or persistent copies of private messages.
struct ATHLTHInboxProjection {
    let unreadByConversation: [UUID: Int]
    let latestByConversation: [UUID: DirectMessageRecord]
    let incoming: [DirectConversationRecord]
    let outgoing: [DirectConversationRecord]
    let unreadCount: Int
    let requestCount: Int

    init(owner: UUID, conversations: [DirectConversationRecord], messages: [DirectMessageRecord]) {
        var unread: [UUID: Int] = [:]
        var latest: [UUID: DirectMessageRecord] = [:]
        for message in messages where message.deletedAt == nil {
            if message.recipientID == owner && message.readAt == nil {
                unread[message.conversationID, default: 0] += 1
            }
            if latest[message.conversationID].map({ $0.createdAt < message.createdAt }) ?? true {
                latest[message.conversationID] = message
            }
        }
        let pending = conversations.filter { $0.requestStatus == .pending }.sorted {
            ($0.lastMessageAt ?? $0.createdAt) > ($1.lastMessageAt ?? $1.createdAt)
        }
        let incoming = pending.filter { $0.requestedBy != nil && $0.requestedBy != owner }
        self.incoming = incoming
        outgoing = pending.filter { $0.requestedBy == owner }
        unreadByConversation = unread
        latestByConversation = latest
        requestCount = incoming.filter { latest[$0.id] != nil }.count
        let accepted = Set(conversations.filter { $0.requestStatus == .accepted }.map(\.id))
        unreadCount = accepted.reduce(0) { $0 + (unread[$1] ?? 0) }
    }
}

/// Keep the rendered window separate from invitation/read-state reconciliation.
enum ATHLTHDirectMessageDisplayPolicy {
    static let pageSize = 25
    static func visibleCount(requested: Int, available: Int) -> Int {
        min(max(0, available), max(pageSize, requested))
    }
    static func nextCount(after current: Int) -> Int {
        max(pageSize, current) + pageSize
    }
    static func shouldFollowLatest(wasNearBottom: Bool, ownSend: Bool) -> Bool {
        wasNearBottom || ownSend
    }
}

/// Retain payloads only for calendar reconciliation, not generic previews.
enum ATHLTHInboxPayloadPolicy {
    static func requiresPayload(_ row: DirectMessageRecord) -> Bool {
        guard row.deletedAt == nil, row.attachmentKind == .workout else { return false }
        return row.shareVersion == 2 || row.shareVersion == 5 || row.shareVersion == 6
    }
}
