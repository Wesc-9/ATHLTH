import CoreLocation
import Foundation
import SwiftUI
import Supabase

// Late joining is limited to the explicitly independent start mode.
enum ATHLTHLateSharedJoinPolicy {
    static func permits(independent: Bool, active: Bool, hostStarted: Bool, cancelled: Bool,
                        state: SocialWorkoutParticipantState, started: Bool, finished: Bool, failed: Bool) -> Bool {
        independent && active && hostStarted && !cancelled &&
        (state == .invited || state == .accepted) && !started && !finished && !failed
    }
}

/// One server-owned workout document shared by both participants. This is
/// planning data only: it never creates a recording or HealthKit workout.
struct TrainTogetherLiveDraft: Decodable, Identifiable, Equatable {
    let sourceWorkoutID: UUID
    let ownerID: UUID
    let partnerID: UUID
    let editMode: String
    let participationMode: String
    let workoutSnapshot: String
    let revision: Int
    // Optional until the new backend schema is deployed.
    var checkInRevision: Int? = nil
    var meetingCheckInRevision: Int { checkInRevision ?? revision }
    let ownerApprovedRevision: Int?
    let partnerApprovedRevision: Int?
    var cancelledAt: Date? = nil
    var proposedStart: Double? = nil
    var proposedStartBy: UUID? = nil
    var proposedDate: Date? { proposedStart.map { Date(timeIntervalSinceReferenceDate: $0) } }

    var id: UUID { sourceWorkoutID }
    var isCollaborative: Bool { editMode == "collaborative" }
    var isPhysical: Bool { participationMode == "physical" }
    var ownerApproved: Bool { ownerApprovedRevision == revision }
    var partnerApproved: Bool { partnerApprovedRevision == revision }
    var bothApproved: Bool { cancelledAt == nil && proposedStart == nil && ownerApproved && partnerApproved }

    var workout: PlannedSession? {
        guard let data = workoutSnapshot.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PlannedSession.self, from: data)
    }

    enum CodingKeys: String, CodingKey {
        case sourceWorkoutID = "source_workout_id"
        case ownerID = "owner_id"
        case partnerID = "partner_id"
        case editMode = "edit_mode"
        case participationMode = "participation_mode"
        case workoutSnapshot = "workout_snapshot"
        case revision
        case checkInRevision = "checkin_revision"
        case ownerApprovedRevision = "owner_approved_revision"
        case partnerApprovedRevision = "partner_approved_revision"
        case cancelledAt = "cancelled_at"
        case proposedStart = "proposed_start"
        case proposedStartBy = "proposed_start_by"
    }
}

private struct TrainTogetherCreateDraftParameters: Encodable {
    let sourceID: UUID
    let partnerID: UUID
    let editMode: String
    let participationMode: String
    let snapshot: String

    enum CodingKeys: String, CodingKey {
        case sourceID = "p_source_id"
        case partnerID = "p_partner_id"
        case editMode = "p_edit_mode"
        case participationMode = "p_participation_mode"
        case snapshot = "p_snapshot"
    }
}

private struct TrainTogetherUpdateDraftParameters: Encodable {
    let sourceID: UUID
    let expectedRevision: Int
    let snapshot: String

    enum CodingKeys: String, CodingKey {
        case sourceID = "p_source_id"
        case expectedRevision = "p_expected_revision"
        case snapshot = "p_snapshot"
    }
}

private struct TrainTogetherNegotiateStartParameters: Encodable {
    let sourceID: UUID
    let expectedRevision: Int
    let accept: Bool
    let start: Double?

    enum CodingKeys: String, CodingKey {
        case sourceID = "p_source_id"
        case expectedRevision = "p_expected_revision"
        case accept = "p_accept"
        case start = "p_start"
    }
}

private struct TrainTogetherApproveDraftParameters: Encodable {
    let sourceID: UUID
    let expectedRevision: Int

    enum CodingKeys: String, CodingKey {
        case sourceID = "p_source_id"
        case expectedRevision = "p_expected_revision"
    }
}

/// Presence describes the room, not invitation acceptance or readiness.
enum ATHLTHTrainTogetherRoomStatusPolicy {
    static func visiblePresence(_ status: String, updatedAt: Date, now: Date = Date()) -> String? {
        let age = now.timeIntervalSince(updatedAt)
        guard age.isFinite, (0...40).contains(age),
              status == "viewing" || status == "editing" else { return nil }
        return status
    }

    static func countsAsReady(accepted: Bool, approved: Bool, ready: Bool,
                              proposalsResolved: Bool) -> Bool {
        accepted && approved && ready && proposalsResolved
    }
}

/// A revision is meaningful only within its own workout room.
enum ATHLTHTrainTogetherDraftAdmission {
    static func accepts(_ incoming: TrainTogetherLiveDraft, over current: TrainTogetherLiveDraft?) -> Bool {
        guard let current, current.sourceWorkoutID == incoming.sourceWorkoutID else { return true }
        guard current.ownerID == incoming.ownerID, current.partnerID == incoming.partnerID,
              incoming.revision >= current.revision else { return false }
        if incoming.cancelledAt != nil { return true }
        if current.cancelledAt != nil { return false }
        return incoming.revision > current.revision ||
            ((!current.ownerApproved || incoming.ownerApproved) &&
             (!current.partnerApproved || incoming.partnerApproved))
    }

    static func permitsResponse(sourceID: UUID, ownerID: UUID,
                                currentSourceID: UUID?, currentOwnerID: UUID?,
                                cancelled: Bool) -> Bool {
        !cancelled && sourceID == currentSourceID && ownerID == currentOwnerID
    }
}

/// Database compare-and-swap protects concurrent edits. Realtime is a wakeup
/// signal only; every notification reloads the authorized current revision.
@MainActor
final class TrainTogetherLiveDraftStore: ObservableObject {
    @Published private(set) var draft: TrainTogetherLiveDraft?
    @Published private(set) var isLoading = false
    @Published private(set) var isWorking = false
    @Published var errorMessage: String?
    @Published private(set) var withdrawnSourceIDs: Set<UUID> = []
    // A failed or in-flight lookup is not proof that this is a legacy room.
    @Published private(set) var confirmedMissingSourceID: UUID?
    @Published private(set) var staleSourceID: UUID?

    func isWithdrawn(_ sourceID: UUID) -> Bool { withdrawnSourceIDs.contains(sourceID) }

    private let client = SupabaseEnvironment.client

    // Postgres Changes, polling and the editor can request the same row at
    // once. Coalesce those requests rather than decoding full workout JSON
    // repeatedly and publishing identical state into the entire lobby.
    private var refreshInFlight = false
    private var pendingRefreshSourceID: UUID?
    private var latestRequestedSourceID: UUID?
    private var latestRequestedOwnerID: UUID?
    private var mutationGeneration = UUID()
    private var cachedWorkoutID: UUID?
    private var cachedWorkoutRevision: Int?
    private var cachedWorkout: PlannedSession?

    /// Decode one snapshot per source/revision, not on every SwiftUI body
    /// evaluation or every access by a row in the shared workout view.
    var workout: PlannedSession? {
        guard let current = draft else { return nil }
        if cachedWorkoutID == current.sourceWorkoutID &&
           cachedWorkoutRevision == current.revision {
            return cachedWorkout
        }
        let decoded = current.workout
        cachedWorkoutID = current.sourceWorkoutID
        cachedWorkoutRevision = current.revision
        cachedWorkout = decoded
        return decoded
    }

    /// Never regress to an earlier revision (or earlier approvals of that
    /// same revision) if two network requests finish out of order.
    private func apply(_ incoming: TrainTogetherLiveDraft?) {
        if let incoming {
            guard ATHLTHTrainTogetherDraftAdmission.accepts(incoming, over: draft) else { return }
            if incoming.cancelledAt != nil {
                withdrawnSourceIDs.insert(incoming.sourceWorkoutID)
                if draft?.sourceWorkoutID == incoming.sourceWorkoutID { draft = nil }
                errorMessage = ATHLTHLocalization.choose(english: "The invitation was withdrawn.", norwegian: "Invitasjonen er trukket tilbake.")
                return
            }
            guard !isWithdrawn(incoming.sourceWorkoutID) else { return }
        }
        if draft != incoming { draft = incoming }
    }

    private func responseIsCurrent(sourceID: UUID, owner: UUID) -> Bool {
        ATHLTHTrainTogetherDraftAdmission.permitsResponse(
            sourceID: sourceID, ownerID: owner,
            currentSourceID: latestRequestedSourceID,
            currentOwnerID: client.auth.currentUser?.id,
            cancelled: Task.isCancelled
        ) && latestRequestedOwnerID == owner
    }

    private func applyMutation(_ updated: TrainTogetherLiveDraft, sourceID: UUID, owner: UUID) -> Bool {
        guard responseIsCurrent(sourceID: sourceID, owner: owner),
              updated.sourceWorkoutID == sourceID,
              updated.ownerID == owner || updated.partnerID == owner else { return false }
        // A SELECT started before this acknowledged write cannot clear or
        // overwrite the newer local result, including a nil/legacy response.
        mutationGeneration = UUID()
        apply(updated)
        return !isWithdrawn(sourceID)
    }

    static func mergingEditorRecipe(_ edited: PlannedSession, into source: PlannedSession) -> PlannedSession {
        var result = source
        result.title = edited.title
        result.kind = edited.kind
        result.durationMinutes = edited.durationMinutes
        result.targetDistanceKilometers = edited.targetDistanceKilometers
        // Individual pace lives outside the revisioned shared workout.
        result.targetPaceSecondsPerKilometer = nil
        result.routeID = edited.routeID
        result.workoutCategory = edited.workoutCategory
        result.workoutBlocks = edited.workoutBlocks
        // The venue flag is a fallback for legacy recipes. Preserve each
        // explicit environment across revisions and retain any outdoor route.
        let explicitRoutes = ATHLTHPlannedRoutePreviewPolicy.explicitRouteIDs(in: edited.resolvedWorkoutBlocks)
        if let routeID = explicitRoutes.first { result.routeID = routeID }
        if let fallback = edited.trainTogetherIndoor ?? source.trainTogetherIndoor {
            result.workoutBlocks = result.workoutBlocks?.map {
                ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock(
                    $0, environment: fallback ? .indoor : .outdoor)
            }
            result.trainTogetherIndoor = explicitRoutes.isEmpty && ATHLTHPlannedWorkoutMetrics.sharedIndoorFlag(
                for: result.resolvedWorkoutBlocks, defaultIndoor: fallback)
            if result.trainTogetherIndoor == true {
                result.routeID = nil
                result.routeAlertConfiguration = nil
            }
        } else if !explicitRoutes.isEmpty {
            result.trainTogetherIndoor = false
        }
        // The unified blocks supersede legacy recipes, never duplicate them.
        result.exercises = edited.exercises
        result.runningWorkout = edited.runningWorkout
        result.runningWorkouts = edited.runningWorkouts
        result.audioCoachConfiguration = edited.audioCoachConfiguration
        result.routeAlertConfiguration = result.trainTogetherIndoor == true
            ? nil : edited.routeAlertConfiguration
        result.ghostTargetDurationSeconds = nil
        result.ghostUpdates = nil
        result.lobbyRouteFreeGhostEnabled = nil
        return result
    }

    static func privateSnapshot(_ workout: PlannedSession) -> PlannedSession {
        var copy = workout
        copy.gearIDs = []
        copy.spotifyPlaylist = nil
        copy.spotifyAutoplayOnStart = false
        copy.spotifyIntervalTrack = nil
        copy.lobbyRouteFreeGhostEnabled = nil
        return copy
    }

    private static func encode(_ workout: PlannedSession) throws -> String {
        // Both initial invitations and all subsequent revisions use the same
        // privacy boundary. Personal targets must not reappear after editing.
        let data = try JSONEncoder().encode(invitationSnapshot(workout))
        guard let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return text
    }

    static func invitationSnapshot(_ workout: PlannedSession) -> PlannedSession {
        var copy = privateSnapshot(workout)
        // A personal target is not the shared recipe or an official result.
        copy.targetPaceSecondsPerKilometer = nil
        copy.ghostTargetDurationSeconds = nil
        copy.ghostUpdates = nil
        return copy
    }

    func create(
        workout: PlannedSession,
        partnerID: UUID,
        isCollaborative: Bool,
        isPhysical: Bool,
        paceMode: String = "none",
        paceSeconds: Double? = nil
    ) async throws {
        guard let owner = client.auth.currentUser?.id else { throw CocoaError(.userCancelled) }
        try Task.checkCancellation()
        let parameters = TrainTogetherCreateDraftParameters(
            sourceID: workout.id,
            partnerID: partnerID,
            editMode: isCollaborative ? "collaborative" : "view_only",
            participationMode: isPhysical ? "physical" : "remote",
            snapshot: try Self.encode(Self.invitationSnapshot(workout))
        )
        try await client.rpc(
            "create_social_workout_draft", params: parameters
        ).execute()
        try Task.checkCancellation()
        guard client.auth.currentUser?.id == owner else { throw CancellationError() }
        let mode = ["shared", "hidden", "open"].contains(paceMode) ? paceMode : "none"
        let options = LobbyPaceOption(sourceWorkoutID: workout.id, mode: mode)
        try await client.from("social_workout_lobby_pace_options").upsert(options, onConflict: "source_workout_id").execute()
        try Task.checkCancellation()
        guard client.auth.currentUser?.id == owner else { throw CancellationError() }
        let seconds = mode != "none" ? paceSeconds.flatMap { $0.isFinite && (60...3600).contains($0) ? $0 : nil } : nil
        let goal = LobbyPaceGoal(sourceWorkoutID: workout.id, userID: owner, choice: seconds == nil ? "none" : mode == "open" ? "personal" : mode, secondsPerKm: seconds, visibility: mode == "hidden" ? "after_finish" : "visible")
        try await client.from("social_workout_lobby_pace_goals").upsert(goal, onConflict: "source_workout_id,user_id").execute()
        try Task.checkCancellation()
        guard client.auth.currentUser?.id == owner else { throw CancellationError() }
        if mode == "shared", let seconds {
            let proposals: [ATHLTHLobbyPaceProposal] = try await client.from("social_workout_lobby_pace_proposals")
                .select().eq("source_workout_id", value: workout.id).order("revision", ascending: false).limit(1).execute().value
            try Task.checkCancellation()
            guard client.auth.currentUser?.id == owner else { throw CancellationError() }
            if proposals.isEmpty {
                let input = ATHLTHLobbyPaceProposalInput(sourceWorkoutID: workout.id, expectedRevision: 0,
                    actorID: owner, proposerID: owner, action: "propose", secondsPerKm: seconds)
                try await client.from("social_workout_lobby_pace_proposals").insert(input).execute()
            }
        }
    }

    func refresh(_ sourceID: UUID, quiet: Bool = false) async {
        guard let owner = client.auth.currentUser?.id else { return }
        if latestRequestedOwnerID != owner || latestRequestedSourceID != sourceID {
            if latestRequestedOwnerID != owner {
                withdrawnSourceIDs = []
            }
            draft = nil
            confirmedMissingSourceID = nil
            staleSourceID = nil
            errorMessage = nil
            mutationGeneration = UUID()
        }
        latestRequestedSourceID = sourceID
        latestRequestedOwnerID = owner
        if refreshInFlight {
            pendingRefreshSourceID = sourceID
            return
        }

        refreshInFlight = true
        let requestGeneration = mutationGeneration
        if !quiet && draft == nil { isLoading = true }
        defer {
            if isLoading { isLoading = false }
            refreshInFlight = false
            if let pending = pendingRefreshSourceID {
                pendingRefreshSourceID = nil
                let pendingOwner = latestRequestedOwnerID
                Task { @MainActor [weak self] in
                    guard let self, self.latestRequestedSourceID == pending,
                          self.latestRequestedOwnerID == pendingOwner,
                          self.client.auth.currentUser?.id == pendingOwner else { return }
                    await self.refresh(pending, quiet: true)
                }
            }
        }

        do {
            let rows: [TrainTogetherLiveDraft] = try await client
                .from("social_workout_draft_lobbies")
                .select()
                .eq("source_workout_id", value: sourceID)
                .limit(1)
                .execute()
                .value
            guard responseIsCurrent(sourceID: sourceID, owner: owner),
                  requestGeneration == mutationGeneration else { return }
            guard rows.first.map({ $0.sourceWorkoutID == sourceID &&
                ($0.ownerID == owner || $0.partnerID == owner) }) ?? true else { return }
            if staleSourceID != nil { staleSourceID = nil }
            confirmedMissingSourceID = rows.isEmpty && !isWithdrawn(sourceID) ? sourceID : nil
            apply(rows.first)
            guard !isWithdrawn(sourceID) else { return }
            if errorMessage != nil { errorMessage = nil }
        } catch is CancellationError {
            return
        } catch {
            guard responseIsCurrent(sourceID: sourceID, owner: owner),
                  requestGeneration == mutationGeneration else { return }
            if staleSourceID != sourceID { staleSourceID = sourceID }
            if !quiet { errorMessage = error.localizedDescription }
        }
    }

    @discardableResult
    func save(
        _ proposed: PlannedSession,
        basedOn originalRevision: Int
    ) async -> Bool {
        guard let owner = client.auth.currentUser?.id,
              let current = draft, !isWorking,
              current.ownerID == owner || current.partnerID == owner,
              proposed.id == current.sourceWorkoutID,
              current.revision == originalRevision else {
            errorMessage = ATHLTHLocalization.choose(
                english: "The workout changed. Reopen the editor to review the latest version.",
                norwegian: "Økten ble endret. Åpne redigering på nytt for å se nyeste versjon."
            )
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let updated: TrainTogetherLiveDraft = try await client.rpc(
                "update_social_workout_draft",
                params: TrainTogetherUpdateDraftParameters(
                    sourceID: current.sourceWorkoutID,
                    expectedRevision: originalRevision,
                    snapshot: try Self.encode(proposed)
                )
            ).execute().value
            guard applyMutation(updated, sourceID: current.sourceWorkoutID, owner: owner) else { return false }
            if errorMessage != nil { errorMessage = nil }
            return true
        } catch {
            guard responseIsCurrent(sourceID: current.sourceWorkoutID, owner: owner) else { return false }
            let failure = error.localizedDescription
            await refresh(current.sourceWorkoutID, quiet: true)
            if responseIsCurrent(sourceID: current.sourceWorkoutID, owner: owner) {
                errorMessage = failure
            }
            return false
        }
    }

    @discardableResult
    func negotiateStart(_ date: Date?, accept: Bool, basedOn revision: Int) async -> Bool {
        guard let owner = client.auth.currentUser?.id, let current = draft, !isWorking,
              current.ownerID == owner || current.partnerID == owner,
              current.revision == revision, current.cancelledAt == nil else {
            errorMessage = ATHLTHLocalization.choose(english: "The workout changed. Refresh before replying.", norwegian: "Økten er endret. Oppdater før du svarer.")
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let updated: TrainTogetherLiveDraft = try await client.rpc(
                "negotiate_social_workout_start",
                params: TrainTogetherNegotiateStartParameters(
                    sourceID: current.sourceWorkoutID, expectedRevision: revision,
                    accept: accept, start: date?.timeIntervalSinceReferenceDate
                )
            ).execute().value
            guard applyMutation(updated, sourceID: current.sourceWorkoutID, owner: owner) else { return false }
            errorMessage = nil
            return true
        } catch {
            guard responseIsCurrent(sourceID: current.sourceWorkoutID, owner: owner) else { return false }
            let failure = error.localizedDescription
            await refresh(current.sourceWorkoutID, quiet: true)
            if responseIsCurrent(sourceID: current.sourceWorkoutID, owner: owner) {
                errorMessage = failure
            }
            return false
        }
    }

    func approve(basedOn revision: Int? = nil) async {
        guard let owner = client.auth.currentUser?.id, let current = draft, !isWorking,
              current.ownerID == owner || current.partnerID == owner,
              current.cancelledAt == nil, current.proposedStart == nil else { return }
        guard revision == nil || revision == current.revision else {
            errorMessage = ATHLTHLocalization.choose(english: "The workout changed. Refresh before approving.", norwegian: "Økten er endret. Oppdater før du godkjenner.")
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let updated: TrainTogetherLiveDraft = try await client.rpc(
                "approve_social_workout_draft",
                params: TrainTogetherApproveDraftParameters(
                    sourceID: current.sourceWorkoutID,
                    expectedRevision: current.revision
                )
            ).execute().value
            guard applyMutation(updated, sourceID: current.sourceWorkoutID, owner: owner) else { return }
            if errorMessage != nil { errorMessage = nil }
        } catch {
            guard responseIsCurrent(sourceID: current.sourceWorkoutID, owner: owner) else { return }
            let failure = error.localizedDescription
            await refresh(current.sourceWorkoutID, quiet: true)
            if responseIsCurrent(sourceID: current.sourceWorkoutID, owner: owner) {
                errorMessage = failure
            }
        }
    }

    /// Postgres Changes is authorized by row-level security. No invitation,
    /// exercise or permission data is sent through a public channel.
    func watch(_ sourceID: UUID) async {
        if draft?.sourceWorkoutID != sourceID {
            await refresh(sourceID)
        }
        let channel = client.channel(
            "train-together-draft-\(sourceID.uuidString.lowercased())"
        )
        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "social_workout_draft_lobbies"
        )
        do { try await channel.subscribeWithError() } catch {
            await channel.unsubscribe()
            return
        }
        for await _ in changes {
            if Task.isCancelled { break }
            await refresh(sourceID, quiet: true)
        }
        await channel.unsubscribe()
    }
}

/// Shared room: the normal workout header, editor and read-only outline;
/// server revisions remain authoritative for both participants.
struct TrainTogetherLiveDraftRoomView: View {

    private var liveRefreshSessionID: UUID? {
        guard scenePhase == .active,
              [.overview, .participants].contains(selectedTab),
              matchingSession?.resolvedWorkoutPhase == .active else { return nil }
        return matchingSession?.id
    }
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingLobbyCancellation = false
    @State private var cancellingLobby = false
    @State private var soloDevice: WorkoutCaptureDevice = .iPhone
    @State private var confirmingSolo = false
    @State private var confirmingEarlySharedStart = false
    @State private var earlySharedStartRevision: Int?
    @State private var showingRepeatWorkout = false
    @State private var repeatStart = Date().addingTimeInterval(86400)
    @State private var repeatWeeks = 1
    @State private var repeatDrafts: [PlannedSession] = []
    @State private var repeatSentCount = 0
    @State private var repeatSending = false
    @State private var repeatError: String?
    @State private var convertingToSolo = false
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @StateObject private var live = TrainTogetherLiveDraftStore()
    @StateObject private var lobbyCompanion = SocialWorkoutCompanionStore()
    @State private var editor: EditorSelection?
    @State private var selectedTab: RoomTab = .overview
    @State private var lobbyWidth: CGFloat = 0
    @State private var showingCheckIn: Bool?
    @State private var showingApprovalWorkout = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var showsLobbyRail: Bool {
        ATHLTHDeviceRole.isIPad && ATHLTHStudioWorkspaceLayout.usesDetailRail(width: lobbyWidth, accessibility: dynamicTypeSize.isAccessibilitySize)
    }
    @State private var presence: [RoomPresence] = []
    @State private var history: [RoomRevision] = []
    @State private var unreadRoomMessages = 0
    @State private var latestUnreadRoomText: String?
    @State private var reviewedRecipe: ATHLTHLobbyRecipeReview?
    @State private var currentRecipeReview: ATHLTHLobbyRecipeReview?
    @State private var reviewedAccount: UUID?
    @State private var finalResults: [RoomFinalResult] = []
    @State private var finalResultsSessionID: UUID?
    @State private var roomDataError: String?
    @State private var invitationStatusError: String?
    @State private var respondingToRoomInvitation = false
    @State private var refreshingRoomData = false
    @State private var roomRefreshQueued = false
    @Environment(\.dynamicTypeSize) private var recapTypeSize
    @State private var showLiveRoute = false
    @State private var showLiveDetails = false
    @State private var refreshingPace = false
    @State private var guestLobbyInvite: SocialWorkoutInviteDisplay?
    @State private var joiningGuestLobby = false
    @State private var openingReady = false
    @State private var meetingEdit: MeetingEdit?
    @State private var dateProposalRevision: Int?
    @State private var dateProposal = Date().addingTimeInterval(3600)
    @State private var paceGoals: [LobbyPaceGoal] = []
    @State private var paceProposal: ATHLTHLobbyPaceProposal?
    @State private var paceGate: ATHLTHLobbyPaceGate = .unavailable
    @State private var paceEditorRevision = 0
    @State private var paceLoaded = false
    @State private var paceSaving = false
    @State private var acceptingAll = false
    @State private var paceError: String?
    @State private var choosingStartDevice = false
    @State private var startingOwnRecording = false
    @State private var editingPace = false
    @State private var personalPaceSeconds = 330
    @State private var paceEditorChoice = "personal"

    @State private var paceMode = "none"

    let sourceWorkoutID: UUID
    var fallbackWorkout: PlannedSession? = nil
    var initiallyShowsChat = false
    var initiallyShowsApprovals = false
    var initiallyShowsWorkout = false
    var initiallyShowsCollaboration = false
    var initiallyShowsParticipants = false
    var initiallyShowsRecap = false
    var onOpenReady: (() -> Void)? = nil
    var onStartSolo: ((PlannedSession, WorkoutCaptureDevice) -> Void)? = nil
    var onResumeWorkout: (() -> Void)? = nil
    var showsClose = false
    var invitationResponse: (() -> Void)? = nil
    var invitationDecline: (() -> Void)? = nil
    var openedFromReady = false
    // The parent retains the authoritative launch controller and its tasks.
    // Type erasure prevents a recursive ready-room view type.
    var readinessContent: AnyView? = nil
    var readinessClose: (() -> Void)? = nil
    var readinessCloseDisabled = false
    var readinessParticipantContent: AnyView? = nil

    private struct MeetingEdit: Identifiable {
        let workout: PlannedSession
        let revision: Int
        var id: Int { revision }
    }
    private enum RoomTab: String, CaseIterable { case overview, approvals, participants, collaboration, chat, history, recap, settings }
    private struct EditorSelection: Identifiable {
        let workout: PlannedSession
        let revision: Int
        let partnerName: String
        var opensCoach = false
        var id: String { "\(revision)-\(opensCoach)" }
    }

    private var ink: Color { ATHLTHTrainTogetherDesign.ink }
    private var accent: Color { ATHLTHTrainTogetherDesign.accent }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
    private var isOwner: Bool { live.draft?.ownerID == session.profile.userID }
    private func otherID(_ draft: TrainTogetherLiveDraft) -> UUID {
        isOwner ? draft.partnerID : draft.ownerID
    }
    private func name(_ id: UUID) -> String {
        if id == session.profile.userID {
            let value = session.profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? tr("You", "Deg") : value
        }
        return social.profile(for: id)?.resolvedName
            ?? social.resolvedQuickTrainPartners([id]).first?.resolvedName
            ?? tr("Name unavailable", "Navn ikke tilgjengelig")
    }
    private var canEdit: Bool {
        guard !isRoomCancelled, !openedFromReady, session.signedIn, SupabaseEnvironment.client.auth.currentUser?.id == session.profile.userID,
              let draft = live.draft, draft.cancelledAt == nil,
              !live.isWithdrawn(sourceWorkoutID),
              draft.ownerID == session.profile.userID || draft.partnerID == session.profile.userID else { return false }
        // The start room has a frozen copy of the approved recipe. Do not
        // edit the draft behind it, even before its countdown is scheduled.
        guard matchingSession == nil else { return false }
        return isOwner || draft.isCollaborative
    }

    private var latestMatchingSession: SocialWorkoutSessionRecord? {
        social.workoutSessions.filter {
            $0.invitePayload?.workout.id == sourceWorkoutID &&
                $0.creatorID == live.draft?.ownerID
        }.max { $0.createdAt < $1.createdAt }
    }

    private var matchingSession: SocialWorkoutSessionRecord? {
        guard let room = latestMatchingSession, room.resolvedWorkoutPhase != .cancelled else { return nil }
        return room
    }

    private var cancelledLocalWorkout: PlannedSession? {
        let candidates = session.standalonePlannedSessions + (fallbackWorkout.map { [$0] } ?? [])
        return candidates.first {
            $0.cancelledAt != nil && ($0.id == sourceWorkoutID || $0.sharedSourceSessionID == sourceWorkoutID)
        }
    }

    private var isRoomCancelled: Bool {
        if live.isWithdrawn(sourceWorkoutID) || live.draft?.cancelledAt != nil ||
            live.workout?.cancelledAt != nil || cancelledLocalWorkout != nil ||
            latestMatchingSession?.resolvedWorkoutPhase == .cancelled { return true }
        if let draft = live.draft {
            return PlannedWorkoutWithdrawalPolicy.cancellation(
                in: messaging.plannedInvitationMessages[sourceWorkoutID] ?? [],
                sourceID: sourceWorkoutID, organizerID: draft.ownerID,
                recipientID: draft.partnerID) != nil
        }
        return false
    }
    private var hasEnteredWorkoutExecution: Bool {
        guard let room = matchingSession else { return false }
        let started = (social.activeWorkoutParticipants + social.workoutParticipants).contains {
            $0.sessionID == room.id && $0.workoutStartedAt != nil
        }
        return room.hasEnteredWorkoutExecution(participantStarted: started)
    }

    private var matchingInvite: SocialWorkoutInviteDisplay? {
        social.workoutInvites.first {
            $0.session.id == matchingSession?.id && $0.participant.userID == session.profile.userID
        }
    }
    private func tabTitle(_ tab: RoomTab) -> String {
        switch tab {
        case .overview: return tr("Overview", "Oversikt")
        case .approvals: return tr("Approval", "Godkjenning")
        case .settings: return tr("Settings", "Innstillinger")
        case .participants: return tr("Participants", "Deltakere")
        case .collaboration: return tr("Collaborate", "Samarbeid")
        case .chat: return tr("Chat", "Chat")
        case .history: return tr("History", "Historikk")
        case .recap: return tr("Results", "Resultater")
        }
    }
    private func tabIcon(_ tab: RoomTab) -> String {
        switch tab {
        case .overview: return "square.grid.2x2"
        case .approvals: return "checkmark.seal"
        case .settings: return "slider.horizontal.3"
        case .participants: return "person.2"
        case .collaboration: return "link"
        case .chat: return "bubble.left.and.bubble.right"
        case .history: return "clock.arrow.circlepath"
        case .recap: return "chart.bar"
        }
    }

    private var needsApprovalAction: Bool {
        guard !isRoomCancelled, let draft = live.draft, draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID),
              matchingSession?.resolvedWorkoutPhase != .completed,
              draft.ownerID == session.profile.userID || draft.partnerID == session.profile.userID else { return false }
        let mineApproved = isOwner ? draft.ownerApproved : draft.partnerApproved
        if hasEnteredWorkoutExecution { return canJoinStartedWorkout && !mineApproved }
        return !mineApproved || (draft.proposedStart != nil && draft.proposedStartBy != session.profile.userID) ||
            (paceLoaded && !paceGate.permitsCoordinatedStart && (paceProposal?.needsResponse(from: session.profile.userID) == true || paceMode == "hidden"))
    }

    /// The other athlete has the editor open, so the shown version may change.
    private var otherIsEditing: Bool {
        guard let draft = live.draft, !hasEnteredWorkoutExecution,
              let record = presence.first(where: { $0.userID == otherID(draft) }) else { return false }
        return ATHLTHTrainTogetherRoomStatusPolicy.visiblePresence(record.status, updatedAt: record.updatedAt) == "editing"
    }

    /// Only my approval of the shown workout is missing: no date or pace
    /// question is open, so the lobby page can approve without a detour.
    private var canApproveInPlace: Bool {
        guard needsApprovalAction, !hasEnteredWorkoutExecution, let draft = live.draft,
              draft.proposedStart == nil, paceLoaded, paceGate.permitsCoordinatedStart,
              isOwner || partnerAccepted(draft) else { return false }
        return !(isOwner ? draft.ownerApproved : draft.partnerApproved) && invitationStatusError == nil
    }

    private var canJoinStartedWorkout: Bool {
        guard !openedFromReady, !isOwner, let draft = live.draft, let room = matchingSession,
              let invite = matchingInvite, draft.partnerID == session.profile.userID,
              partnerAccepted(draft), !live.isWithdrawn(sourceWorkoutID),
              social.recordingWorkoutSessionID == nil, social.currentJoinedWorkoutSessionID == nil else { return false }
        let hostStarted = (social.workoutParticipants + social.activeWorkoutParticipants).contains {
            $0.sessionID == room.id && $0.userID == draft.ownerID && $0.isTraining
        }
        return ATHLTHLateSharedJoinPolicy.permits(
            independent: room.invitePayload?.startIndependently == true,
            active: room.status == .active && room.resolvedWorkoutPhase != .completed,
            hostStarted: hostStarted, cancelled: draft.cancelledAt != nil,
            state: invite.participant.state, started: invite.participant.workoutStartedAt != nil,
            finished: invite.participant.workoutFinishedAt != nil, failed: invite.participant.launchFailedAt != nil)
    }

    private func ownLocalWorkout(_ draft: TrainTogetherLiveDraft) -> PlannedSession? {
        session.standalonePlannedSessions.first {
            draft.ownerID == session.profile.userID
                ? $0.id == sourceWorkoutID
                : $0.sharedSourceSessionID == sourceWorkoutID && $0.sharedSourceOwnerID == draft.ownerID
        }
    }

    private func sharedParticipant(in room: SocialWorkoutSessionRecord, _ userID: UUID) -> SocialWorkoutParticipantRecord? {
        (social.activeWorkoutParticipants + social.workoutParticipants).first {
            $0.sessionID == room.id && $0.userID == userID
        }
    }

    /// "Hver for seg": either athlete can start their own recording first, and
    /// the other one the same day, also after the first has finished.
    private func canStartOwnRecording(_ draft: TrainTogetherLiveDraft) -> Bool {
        let me = session.profile.userID
        // iPad does not record itself; it sends the start to the paired iPhone.
        if ATHLTHDeviceRole.isIPad {
            guard let kind = live.workout?.kind, [.running, .walking, .strength].contains(kind) else { return false }
        }
        guard !openedFromReady, !draft.isPhysical, !isRoomCancelled,
              draft.cancelledAt == nil, draft.ownerID == me || draft.partnerID == me,
              draft.bothApproved, draft.proposedStart == nil, paceLoaded, paceGate.permitsCoordinatedStart,
              partnerAccepted(draft), !live.isWithdrawn(sourceWorkoutID),
              social.recordingWorkoutSessionID == nil, social.currentJoinedWorkoutSessionID == nil,
              social.coordinatedLobbySessionID == nil,
              let local = ownLocalWorkout(draft), local.cancelledAt == nil,
              session.recordedTimes(for: local.id) == nil else { return false }
        guard let room = matchingSession else {
            // Without the organizer's room the invited athlete needs the route on this phone.
            return draft.ownerID == me || live.workout?.routeID == nil || lobbyRoute(live.workout?.routeID) != nil
        }
        let mine = sharedParticipant(in: room, me)
        if mine?.state == .declined || mine?.workoutStartedAt != nil || mine?.launchFailedAt != nil { return false }
        if room.resolvedWorkoutPhase == .completed {
            return mine != nil && (room.endedAt.map { $0 > Date().addingTimeInterval(-12 * 3600) } ?? false)
        }
        return room.invitePayload?.startIndependently == true && room.coordinatedStartAt != nil
    }

    private func ownStartHint(_ draft: TrainTogetherLiveDraft) -> String {
        let other = name(otherID(draft))
        if let room = matchingSession, let participant = sharedParticipant(in: room, otherID(draft)) {
            if participant.workoutFinishedAt != nil {
                return tr("\(other) has finished. You can compare afterwards.", "\(other) er ferdig. Dere kan sammenligne etterpå.")
            }
            if participant.workoutStartedAt != nil {
                return tr("\(other) is training now.", "\(other) trener nå.")
            }
        }
        return tr("\(other) can join whenever it suits them.", "\(other) kan bli med når det passer.")
    }

    @MainActor private func startOwnRecording(device: WorkoutCaptureDevice) async {
        guard !startingOwnRecording, !openingReady, !convertingToSolo, !cancellingLobby else { return }
        if device == .appleWatch && !ATHLTHDeviceRole.isIPad && !watchConnection.isVerifiedForLiveLaunch {
            roomDataError = tr("Apple Watch is not ready.", "Apple Watch er ikke klar.")
            return
        }
        startingOwnRecording = true
        defer { startingOwnRecording = false }
        let owner = session.profile.userID
        await live.refresh(sourceWorkoutID)
        await refreshPace()
        guard session.profile.userID == owner, let draft = live.draft, canStartOwnRecording(draft),
              var approved = live.workout, let local = ownLocalWorkout(draft) else {
            roomDataError = tr("The workout changed. Review it before starting.", "Økten er endret. Se over den før du starter.")
            return
        }
        if ATHLTHDeviceRole.isIPad {
            await sendOwnStartToPhone(local, kind: approved.kind, device: device)
            return
        }
        if draft.ownerID == owner {
            approved.gearIDs = local.gearIDs
            approved.spotifyPlaylist = local.spotifyPlaylist
            approved.spotifyAutoplayOnStart = local.spotifyAutoplayOnStart
        }
        approved.spotifyIntervalTrack = nil
        let payload = SocialWorkoutInvitePayload(workout: approved, route: lobbyRoute(approved.routeID),
            participationMode: .remote, maxParticipants: 2, startIndependently: true)
        guard let roomID = await social.startMySharedRecording(payload: payload, device: device) else {
            roomDataError = social.errorMessage ?? tr("Could not start the workout.", "Kunne ikke starte økten.")
            return
        }
        social.requestSharedRoomLaunch(workoutID: local.id, sessionID: roomID, device: device)
        dismiss()
    }

    /// Only a reference is sent. The iPhone reads the approved workout again
    /// and opens the shared room before it records.
    @MainActor private func sendOwnStartToPhone(_ local: PlannedSession, kind: WorkoutKind,
                                                 device: WorkoutCaptureDevice) async {
        let relayKind: WorkoutDeviceRelayKind = kind == .strength ? .strength : (kind == .walking ? .walk : .run)
        var envelope = WorkoutDeviceRelayEnvelope(
            kind: relayKind, target: WorkoutDeviceRelayTarget(captureDevice: device),
            workoutPayload: SocialWorkoutInvitePayload(workout: TrainTogetherLiveDraftStore.invitationSnapshot(local)),
            watchAudioCoach: nil, ghostTargetDurationSeconds: nil, ghostUpdates: nil,
            spotifyPlaylist: nil, spotifyAutoplay: false, gearIDs: [])
        envelope.version = 3
        envelope.standaloneSessionID = local.id
        envelope.sharedLobbySourceID = sourceWorkoutID
        do {
            try await WorkoutDeviceRelayStore.shared.enqueue(envelope)
            // The relay command for a shared start expires after one minute.
            roomDataError = tr("Sent to your iPhone. Open ATHLTH there within a minute.",
                               "Sendt til iPhonen din. Åpne ATHLTH der innen ett minutt.")
        } catch {
            roomDataError = error.localizedDescription
        }
    }

    private var canTrainSolo: Bool {
        !isRoomCancelled && !openedFromReady && isOwner && live.draft?.cancelledAt == nil && !live.isWithdrawn(sourceWorkoutID) &&
        live.errorMessage == nil && matchingSession == nil && social.coordinatedLobbySessionID == nil &&
        social.currentJoinedWorkoutSessionID == nil && social.recordingWorkoutSessionID == nil &&
        session.recordedTimes(for: sourceWorkoutID) == nil &&
        session.standalonePlannedSessions.contains {
            $0.id == sourceWorkoutID && $0.cancelledAt == nil && $0.trainTogetherMode != nil
        }
    }

    private func invitationDecision(_ draft: TrainTogetherLiveDraft) -> PlannedWorkoutInviteDecision? {
        PlannedWorkoutWithdrawalPolicy.latestDecision(
            in: messaging.plannedInvitationMessages[sourceWorkoutID] ?? [],
            sourceID: sourceWorkoutID, organizerID: draft.ownerID, recipientID: draft.partnerID)
    }

    private func partnerAccepted(_ draft: TrainTogetherLiveDraft) -> Bool {
        if let decision = invitationDecision(draft) { return decision == .accepted }
        return ATHLTHLobbyAcceptancePolicy.accepted(decision: nil, approved: draft.partnerApproved)
    }

    private func pendingRoomInvitation(_ draft: TrainTogetherLiveDraft) -> DirectMessageRecord? {
        guard !isOwner, draft.partnerID == session.profile.userID,
              !partnerAccepted(draft), invitationDecision(draft) == nil,
              draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID),
              let rows = messaging.plannedInvitationMessages[sourceWorkoutID],
              PlannedWorkoutWithdrawalPolicy.cancellation(in: rows, sourceID: sourceWorkoutID,
                  organizerID: draft.ownerID, recipientID: draft.partnerID) == nil,
              PlannedWorkoutInvitationPresentationState.resolve(start: live.workout?.scheduledStart,
                  decision: nil, organizerCancelled: false).canRespond else { return nil }
        return PlannedWorkoutWithdrawalPolicy.invitations(in: rows, sourceID: sourceWorkoutID,
            organizerID: draft.ownerID).first { $0.recipientID == draft.partnerID }
    }

    @MainActor private func refreshInvitationStatus() async {
        guard session.signedIn, scenePhase == .active else { return }
        let owner = session.profile.userID
        do {
            let rows = try await messaging.refreshPlannedInvitation(sourceWorkoutID)
            guard !Task.isCancelled, session.profile.userID == owner else { return }
            invitationStatusError = nil
            session.syncSharedWorkoutLifecycles(from: rows)
        } catch is CancellationError {
            return
        } catch {
            guard session.profile.userID == owner else { return }
            invitationStatusError = tr("Could not refresh invitation status. Try again.", "Kunne ikke oppdatere invitasjonsstatus. Prøv igjen.")
        }
    }

    @MainActor private func respondToRoomInvitation(_ invitation: DirectMessageRecord, accept: Bool) async {
        guard !respondingToRoomInvitation else { return }
        respondingToRoomInvitation = true
        invitationStatusError = nil
        defer { respondingToRoomInvitation = false }
        do {
            try await messaging.respondToPlannedInvitation(invitation, accept: accept, session: session)
            await live.refresh(sourceWorkoutID, quiet: true)
        } catch is CancellationError {
            return
        } catch { invitationStatusError = error.localizedDescription }
    }

    private var inlineOrganizerLobbyID: UUID? {
        guard !openedFromReady, social.inlineLobbySourceID == sourceWorkoutID,
              !social.isCoordinatedLobbyMinimized, social.coordinatedLobbyShownInRoom else { return nil }
        return social.coordinatedLobbySessionID
    }

    /// My lobby exists and is waiting; leaving and reopening it is safe.
    private var isWaitingInOwnLobby: Bool {
        social.coordinatedLobbySessionID != nil && social.coordinatedLobbySessionID == matchingSession?.id
    }

    /// One screen: the ready controls replace the planning page in place.
    var body: some View {
        if let lobbyID = inlineOrganizerLobbyID {
            TrainTogetherCreatorLobbyView(sessionID: lobbyID, hostRoomSourceID: sourceWorkoutID)
        } else if !openedFromReady, let invite = guestLobbyInvite {
            WorkoutInviteLaunchSheet(invite: invite, onCloseInRoom: { guestLobbyInvite = nil })
        } else {
            roomScreen
        }
    }

    private var roomScreen: some View {
        ScrollViewReader { proxy in
        ATHLTHLobbyPage(maxWidth: selectedTab == .overview && showsLobbyRail ? 1120 : 720, sectionSpacing: 16) {
                if isRoomCancelled {
                    cancelledRoom
                } else if let draft = live.draft, let workout = live.workout {
                    Color.clear.frame(height: 1).id("shared-lobby-navigation").accessibilityHidden(true)
                    if selectedTab != .overview {
                        Button {
                            selectedTab = .overview
                            proxy.scrollTo("shared-lobby-navigation", anchor: .top)
                        } label: {
                            Label(tr("Back to lobby", "Tilbake til lobby"), systemImage: "chevron.left")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(accent)
                                .frame(minHeight: 44)
                        }.buttonStyle(.plain)
                    }
                    if selectedTab == .overview {
                        togetherHero(workout)
                        let layout = showsLobbyRail
                            ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                        layout {
                            if showsLobbyRail {
                                togetherWorkout(workout, draft: draft)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                togetherContext(workout, draft: draft)
                                    .frame(width: min(360, max(270, lobbyWidth * 0.34)), alignment: .leading)
                            } else {
                                togetherContext(workout, draft: draft)
                                togetherWorkout(workout, draft: draft)
                            }
                        }
                    } else if selectedTab == .approvals {
                        let count = approvalSummary(draft, workout: workout)
                        VStack(alignment: .leading, spacing: 14) {
                            Text(tr("Agree on the workout", "Bli enige om økten"))
                                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                                .foregroundStyle(ink)
                            Text(tr("Review the same workout before you start.", "Gjennomgå samme økt før dere starter."))
                                .font(.subheadline).foregroundStyle(.secondary)
                            ProgressView(value: Double(count.resolved), total: Double(max(1, count.total)))
                                .tint(accent)
                            Text("\(count.resolved)/\(count.total) " + tr("items resolved", "avklaringer"))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            scheduleCard(workout, draft: draft)
                            if (workout.kind == .running || workout.kind == .walking) && paceMode != "none" {
                                paceControls(workout, draft: draft)
                            }
                            if paceMode == "shared", workout.kind == .running { sharedPaceApproval }
                            if let proposal = paceProposal, canAcceptTogether(draft, proposal: proposal) {
                                Button {
                                    Task { await acceptDisplayedProposals(draft, proposal: proposal) }
                                } label: {
                                    Label(tr("Accept all displayed proposals", "Godta alle viste forslag"),
                                          systemImage: "checkmark.circle.fill")
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                }
                                .buttonStyle(.borderedProminent).tint(accent)
                                .disabled(acceptingAll || live.isWorking || paceSaving)
                            }
                            DisclosureGroup(isExpanded: $showingApprovalWorkout) {
                                workoutContent(workout, draft: draft, showsActions: false)
                                    .padding(.top, 6)
                            } label: {
                                Label(tr("Workout content", "Treningsinnhold"), systemImage: "list.bullet.rectangle")
                                    .font(.headline).foregroundStyle(ink)
                                    .frame(minHeight: 44)
                            }.tint(accent)
                            revisionNotice(draft)
                            rulesCard(workout, draft: draft)
                            approvalCard(draft)
                        }
                    } else if selectedTab == .settings {
                        if isOwner || partnerAccepted(draft) {
                            SharedWorkoutDetailConsentCard(sourceID: sourceWorkoutID, userID: session.profile.userID)
                        }
                        if matchingSession?.resolvedWorkoutPhase != .completed {
                            Label(tr("Only recorded duration, distance and exercise count are shared with accepted participants in the recap. Heart rate and routes are not included in the result.",
                                     "Kun registrert tid, distanse og antall øvelser deles med godkjente deltakere i sammendraget. Puls og GPS-spor inngår ikke i sluttresultatet."),
                                  systemImage: "lock.shield")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else if selectedTab == .participants {
                        if !hasEnteredWorkoutExecution {
                            ATHLTHLobbyPeopleCard(markers: peopleMarkers(draft))
                        }
                        if let readinessParticipantContent, !live.isWithdrawn(sourceWorkoutID) {
                            readinessParticipantContent
                        }
                        if let active = matchingSession, hasEnteredWorkoutExecution {
                            liveOverview(draft, active: active)
                        } else {
                            approvalCard(draft)
                        }
                    } else if selectedTab == .collaboration {
                        if partnerAccepted(draft), draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID) {
                            let active = matchingSession
                            let recordingID = hasEnteredWorkoutExecution ? active?.id : nil
                            SharedWorkoutActionPanel(context: .init(sourceID: sourceWorkoutID, sessionID: recordingID,
                                userID: session.profile.userID, partnerID: otherID(draft), partnerName: name(otherID(draft))),
                                plannedCardio: workout.kind == .running || workout.kind == .walking,
                                resultsOnly: active?.resolvedWorkoutPhase == .completed)
                                .id(recordingID?.uuidString ?? sourceWorkoutID.uuidString)
                                .athlthStablePresentationBoundary()
                        } else {
                            ATHLTHTrainTogetherSurface {
                                Label(tr("Collaboration is available after the invitation is accepted.", "Samarbeid blir tilgjengelig når invitasjonen er godtatt."), systemImage: "lock")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    } else if selectedTab == .history {
                        historyCard
                    } else if selectedTab == .recap {
                        togetherHero(workout)
                        lobbyStatus(draft)
                        togetherParticipants(draft)
                        recapCard(draft)
                        recapDetails(draft)
                        if let active = matchingSession, hasEnteredWorkoutExecution,
                           partnerAccepted(draft), draft.cancelledAt == nil {
                            SharedWorkoutActionPanel(context: .init(sourceID: sourceWorkoutID, sessionID: active.id,
                                userID: session.profile.userID, partnerID: otherID(draft), partnerName: name(otherID(draft))),
                                plannedCardio: workout.kind == .running || workout.kind == .walking,
                                resultsOnly: true)
                                .athlthStablePresentationBoundary()
                        }
                    } else {
                        TrainTogetherRoomChat(
                            sourceID: sourceWorkoutID, userID: session.profile.userID,
                            partnerName: name(otherID(draft)), canSend: !live.isWithdrawn(sourceWorkoutID),
                            onRead: { unreadRoomMessages = 0 })
                    }
                } else if live.isLoading {
                    ProgressView(tr("Loading shared workout…", "Henter fellesøkten…"))
                        .frame(maxWidth: .infinity, minHeight: 100)
                } else {
                    ATHLTHTrainTogetherSurface {
                        Label(live.isWithdrawn(sourceWorkoutID)
                              ? tr("Invitation withdrawn", "Invitasjonen er trukket tilbake")
                              : tr("Shared workout is unavailable", "Fellesøkten er ikke tilgjengelig"),
                              systemImage: "info.circle")
                            .font(.subheadline.weight(.medium))
                    }
                }
                if live.staleSourceID == sourceWorkoutID {
                    VStack(alignment: .leading) {
                        Label(tr("Unable to refresh. The workout may have changed.",
                                 "Kunne ikke oppdatere. Økten kan ha blitt endret."),
                              systemImage: "arrow.triangle.2.circlepath")
                        Button(tr("Retry", "Prøv igjen")) {
                            Task { await live.refresh(sourceWorkoutID) }
                        }
                        .frame(minHeight: 44)
                    }
                    .font(.subheadline)
                }
                if let invitationStatusError {
                    VStack(alignment: .leading) {
                        Label(invitationStatusError, systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.red)
                        Button(tr("Refresh invitation", "Oppdater invitasjon")) {
                            Task { await refreshInvitationStatus() }
                        }.frame(minHeight: 44)
                    }
                }
                if let roomDataError {
                    Text(roomDataError).font(.caption).foregroundStyle(.secondary)
                }
                if let error = live.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.red)
                }
        }
        .onChange(of: selectedTab) { _, _ in
            proxy.scrollTo("shared-lobby-navigation", anchor: .top)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isRoomCancelled, let draft = live.draft, live.workout != nil {
                if selectedTab == .overview {
                    togetherPrimaryAction(draft)
                } else if readinessContent != nil {
                    ATHLTHLobbyApprovalAction(title: tr("Recording and start", "Opptak og oppstart")) {
                        selectedTab = .overview
                        proxy.scrollTo("shared-lobby-navigation", anchor: .top)
                    }
                } else if needsApprovalAction && selectedTab != .approvals {
                    ATHLTHLobbyApprovalAction(title: tr("To approve", "Til godkjenning")) {
                        selectedTab = .approvals
                        proxy.scrollTo("shared-lobby-navigation", anchor: .top)
                    }
                }
            }
        }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            if ATHLTHDeviceRole.isIPad { lobbyWidth = width }
        }
        .navigationTitle(isRoomCancelled || selectedTab == .overview ? "ATHLTH Together" : tabTitle(selectedTab))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(showsClose)
        .refreshable {
            await refreshInvitationStatus()
            await live.refresh(sourceWorkoutID)
            await refreshRoomData()
            await refreshPace()
        }
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if let readinessClose { readinessClose() }
                        else if !isRoomCancelled, !openedFromReady, let workout = live.workout, !live.isWithdrawn(sourceWorkoutID),
                                matchingSession?.resolvedWorkoutPhase != .completed {
                            social.minimizePlannedLobby(sourceID: sourceWorkoutID, title: workout.title)
                            dismiss()
                        } else { dismiss() }
                    } label: {
                        Image(systemName: openedFromReady ? "xmark" : "chevron.down")
                            .font(.subheadline.weight(.semibold))
                    }
                    .accessibilityLabel(tr("Close lobby", "Lukk lobby"))
                    .disabled(readinessCloseDisabled || cancellingLobby || convertingToSolo || (openingReady && !isWaitingInOwnLobby))
                }
            }
            if !isRoomCancelled {
                ToolbarItem(placement: .topBarTrailing) {
                    togetherMenu
                }
            }
        }
        .confirmationDialog(tr("Start your workout now?", "Starte økten din nå?"), isPresented: $choosingStartDevice, titleVisibility: .visible) {
            Button(tr("Start on iPhone", "Start på iPhone")) {
                Task { await startOwnRecording(device: .iPhone) }
            }
            if ATHLTHDeviceRole.isIPad || watchConnection.isVerifiedForLiveLaunch {
                Button(tr("Start on Apple Watch", "Start på Apple Watch")) {
                    Task { await startOwnRecording(device: .appleWatch) }
                }
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHDeviceRole.isIPad
                 ? tr("iPad sends the workout to your iPhone, which records it.", "iPaden sender økten til iPhonen din, som tar opp.")
                 : tr("Recording starts right away. Your partner starts their own when it suits them.",
                      "Opptaket starter med en gang. Den andre starter sitt eget når det passer."))
        }
        .confirmationDialog(tr("Cancel the shared workout?", "Avlyse fellesøkten?"), isPresented: $confirmingLobbyCancellation, titleVisibility: .visible) {
            Button(tr("Cancel for everyone", "Avlys for alle"), role: .destructive) {
                Task {
                    guard isOwner, !cancellingLobby else { return }
                    cancellingLobby = true
                    defer { cancellingLobby = false }
                    do {
                        try await messaging.withdrawPlannedWorkout(sourceID: sourceWorkoutID, session: session, social: social)
                        dismiss()
                    } catch { roomDataError = error.localizedDescription }
                }
            }
            Button(tr("Keep workout", "Behold økten"), role: .cancel) {}
        }
        .confirmationDialog(tr("Start now and keep the invitation?", "Starte nå og beholde invitasjonen?"),
            isPresented: $confirmingEarlySharedStart, titleVisibility: .visible) {
            Button(tr("Open start", "Gå til start")) {
                if let revision = earlySharedStartRevision {
                    Task { await openOwnerReady(allowPendingPartner: true, confirmedRevision: revision) }
                }
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(tr("You approve the displayed workout. Your partner can accept, approve and join while you train. A pending date or pace proposal must first be resolved.",
                    "Du godkjenner økten som vises. Den andre kan godta, godkjenne og bli med mens du trener. Et uavklart dato- eller tempoforslag må først avklares."))
        }
        .confirmationDialog(tr("Train on your own?", "Trene alene?"), isPresented: $confirmingSolo, titleVisibility: .visible) {
            Button(tr("Start alone", "Start alene")) {
                Task { await convertAndLaunchSolo() }
            }
            Button(tr("Keep shared workout", "Behold fellesøkten"), role: .cancel) {}
        } message: {
            Text(tr("Your partner will be notified. Your workout and calendar entry will be kept.", "Den andre får beskjed om at fellesøkten avlyses. Du beholder økten og kalenderoppføringen."))
        }
        .sheet(item: $editor) { selection in
            sharedEditor(selection)
        }
        .sheet(isPresented: $showingRepeatWorkout) {
            if let draft = live.draft, let workout = live.workout {
                repeatWorkoutSheet(workout, draft: draft)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .task(id: sourceWorkoutID) {
            showingCheckIn = nil
            social.clearMinimizedPlannedLobby(sourceID: sourceWorkoutID)
            if initiallyShowsChat { selectedTab = .chat }
            else if initiallyShowsApprovals { selectedTab = .approvals }
            else if initiallyShowsWorkout { selectedTab = .overview }
            else if initiallyShowsCollaboration { selectedTab = .collaboration }
            else if initiallyShowsParticipants { selectedTab = .participants }
            else if initiallyShowsRecap { selectedTab = .recap }
            await live.watch(sourceWorkoutID)
        }
        .task(id: scenePhase == .active ? sourceWorkoutID : nil) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await refreshInvitationStatus()
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
            }
        }
        .task(id: scenePhase == .active && session.signedIn ? live.draft?.id : nil) {
            guard scenePhase == .active, session.signedIn, let draftID = live.draft?.id else { return }
            let owner = session.profile.userID
            while !Task.isCancelled, session.profile.userID == owner, live.draft?.id == draftID {
                if ATHLTHNetworkAvailability.permitsNetworkAttempt {
                    if matchingSession?.resolvedWorkoutPhase != .completed {
                        await updateRoomPresence(editor == nil ? "viewing" : "editing")
                    }
                    guard !Task.isCancelled, scenePhase == .active, session.profile.userID == owner else { return }
                    if !hasCompleteRecap || !paceLoaded || roomDataError != nil {
                        await refreshRoomData()
                        if !Task.isCancelled && (!hasEnteredWorkoutExecution || selectedTab == .recap) {
                            await refreshPace()
                        }
                    }
                }
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
            }
        }
        .task(id: selectedTab) {
            if selectedTab == .history || selectedTab == .recap || selectedTab == .overview || selectedTab == .approvals { await refreshRoomData() }
            if selectedTab == .approvals || selectedTab == .recap { await refreshPace() }
        }
        .task(id: liveRefreshSessionID) {
            guard let id = liveRefreshSessionID else { return }
            while !Task.isCancelled {
                if scenePhase == .active, [.overview, .participants].contains(selectedTab),
                   matchingSession?.resolvedWorkoutPhase == .active {
                    await lobbyCompanion.refresh(sessionID: id, includeChat: false)
                }
                do { try await Task.sleep(for: .seconds(5)) } catch { break }
            }
        }
        .onChange(of: editor?.id) { _, value in
            Task { await updateRoomPresence(value == nil ? "viewing" : "editing") }
        }
        .onDisappear {
            Task { await updateRoomPresence("away") }
        }
        .sheet(item: $meetingEdit) { selection in
            ATHLTHCompetitionMeetingPointPicker(settings: .constant(.init()),
                initialSharedPoint: selection.workout.meetingPoint, onSaveSharedPoint: { point in
                guard isOwner && canEdit else { return tr("Editing is unavailable.", "Redigering er ikke tilgjengelig.") }
                var revised = selection.workout
                revised.meetingPoint = point
                return await live.save(revised, basedOn: selection.revision)
                    ? nil : (live.errorMessage ?? tr("Could not save meeting point.", "Kunne ikke lagre møtested."))
            })
        }
        .task(id: sourceWorkoutID) {
            await social.refresh()
        }
        .task(id: scenePhase == .active && session.signedIn ? sourceWorkoutID : nil) {
            guard scenePhase == .active, session.signedIn else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                if ATHLTHNetworkAvailability.permitsNetworkAttempt {
                    await live.refresh(sourceWorkoutID, quiet: true)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await live.refresh(sourceWorkoutID, quiet: true)
                    if hasCompleteRecap && paceLoaded && roomDataError == nil { await refreshRoomData() }
                }
            } else {
                Task { await updateRoomPresence("away") }
            }
        }
        .onChange(of: matchingSession?.resolvedWorkoutPhase) { _, phase in
            if phase == .completed && selectedTab == .overview {
                Task { await refreshRoomData() }
            }
        }
        .onChange(of: live.draft, initial: true) { _, draft in
            guard let draft, let workout = live.workout, !isRoomCancelled else { return }
            let viewer = session.profile.userID
            if reviewedAccount != viewer {
                reviewedRecipe = ATHLTHLobbyReviewCache.load(ATHLTHLobbyRecipeReview.self,
                    room: sourceWorkoutID, viewer: viewer, competition: false)
                reviewedAccount = viewer
            }
            guard let current = ATHLTHLobbyRecipeReview.make(revision: draft.revision,
                blocks: ATHLTHUnifiedWorkout.editorBlocks(from: workout)) else { return }
            currentRecipeReview = current
            let approved = draft.ownerID == viewer ? draft.ownerApproved : draft.partnerApproved
            if reviewedRecipe == nil || approved {
                reviewedRecipe = current
                ATHLTHLobbyReviewCache.save(current, room: sourceWorkoutID, viewer: viewer, competition: false)
            }
        }
        .onChange(of: session.profile.userID) { _, _ in dismiss() }
        .onChange(of: session.signedIn) { _, signedIn in if !signedIn { dismiss() } }
        .onChange(of: live.draft?.revision) { _, _ in
            guard !isRoomCancelled, session.signedIn, SupabaseEnvironment.client.auth.currentUser?.id == session.profile.userID,
                  let draft = live.draft,
                  draft.ownerID == session.profile.userID || draft.partnerID == session.profile.userID,
                  let updated = live.workout,
                  let local = session.standalonePlannedSessions.first(where: {
                      isOwner ? ($0.id == updated.id && $0.trainTogetherMode != nil) : $0.sharedSourceSessionID == sourceWorkoutID &&
                          $0.sharedSourceOwnerID == live.draft?.ownerID
                  })
            else { return }
            if isOwner {
                var copy = updated
                copy.gearIDs = local.gearIDs
                copy.spotifyPlaylist = local.spotifyPlaylist
                copy.spotifyAutoplayOnStart = local.spotifyAutoplayOnStart
                copy.spotifyIntervalTrack = local.spotifyIntervalTrack
                copy.targetPaceSecondsPerKilometer = local.targetPaceSecondsPerKilometer
                copy.ghostTargetDurationSeconds = local.ghostTargetDurationSeconds
                copy.ghostUpdates = local.ghostUpdates
                session.updateStandalonePlannedSession(copy)
            } else if local.scheduledStart != updated.scheduledStart {
                var copy = local
                copy.scheduledStart = updated.scheduledStart
                session.updateStandalonePlannedSession(copy)
            }
        }
    }

    @MainActor private func convertAndLaunchSolo() async {
        guard canTrainSolo, !convertingToSolo, !cancellingLobby, !openingReady else { return }
        if soloDevice == .appleWatch && !watchConnection.isVerifiedForLiveLaunch {
            roomDataError = tr("Apple Watch is not ready.", "Apple Watch er ikke klar.")
            return
        }
        let owner = session.profile.userID
        convertingToSolo = true
        defer { convertingToSolo = false }
        do {
            try await messaging.withdrawPlannedWorkout(sourceID: sourceWorkoutID, session: session, social: social, keepAsSolo: true)
            guard session.profile.userID == owner,
                  session.standalonePlannedSessions.contains(where: {
                      $0.id == sourceWorkoutID && $0.trainTogetherMode == nil && $0.cancelledAt == nil
                  }) else { return }
            if let onStartSolo,
               let local = session.standalonePlannedSessions.first(where: { $0.id == sourceWorkoutID }) {
                onStartSolo(local, soloDevice)
            } else {
                dismiss()
                social.requestSoloRoomLaunch(workoutID: sourceWorkoutID, device: soloDevice)
            }
        } catch { roomDataError = error.localizedDescription }
    }

    private func togetherHero(_ workout: PlannedSession) -> some View {
        let blocks = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
        let activity: WorkoutCardioActivity = workout.kind == .walking ? .walking : .running
        let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks, defaultActivity: activity)
        let duration = seconds.map { "~" + ATHLTHWorkoutDurationEstimator.conciseDuration($0) }
            ?? workout.durationMinutes.map { "\($0) min" } ?? "–"
        let distance = ATHLTHPlannedWorkoutMetrics.previewDistance(for: blocks, defaultActivity: activity, allowPartial: false)
        let distanceText = distance.map {
            ($0.usesEstimatedDistance || $0.usesAssumedPace ? "~" : "") +
                $0.kilometers.formatted(.number.precision(.fractionLength(0...1))) + " km"
        } ?? workout.targetDistanceKilometers.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " km" }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("SHARED WORKOUT", "FELLESØKT") + " · " + workout.kind.title.uppercased())
                    .font(.caption2.weight(.semibold)).tracking(1.1)
                Spacer(minLength: 8)
                Image(systemName: workout.kind.systemImage).font(.title2.weight(.medium))
            }.foregroundStyle(ATHLTHTheme.onDarkAccent)
            Text(workout.title)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Label(workout.scheduledStart?.formatted(date: .abbreviated, time: .shortened)
                  ?? tr("Time not agreed", "Tidspunkt ikke avtalt"), systemImage: "calendar")
                .font(.subheadline).foregroundStyle(.white.opacity(0.83))
            ATHLTHLobbyScheduleHint(date: workout.scheduledStart,
                terminalLabel: isRoomCancelled ? tr("Cancelled", "Avlyst") :
                    matchingSession?.resolvedWorkoutPhase == .completed ? tr("Completed", "Fullført") : nil,
                started: hasEnteredWorkoutExecution)
            Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
            let metricsLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            metricsLayout {
                togetherMetric(duration, title: tr("Duration", "Varighet"))
                togetherMetric("\(ATHLTHPlannedWorkoutMetrics.authoredMovementCount(for: blocks))",
                               title: tr("Exercises", "Øvelser"))
                if let distanceText { togetherMetric(distanceText, title: tr("Distance", "Distanse")) }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background { ATHLTHLobbyHeroBackground() }
        .accessibilityIdentifier("athlth-together-hero")
    }

    private func togetherMetric(_ value: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.78))
        }.frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Terminal, read-only presentation; never offer approval or start
    /// from a withdrawn draft or cancelled calendar/room record.
    private var cancelledRoom: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let workout = live.workout ?? cancelledLocalWorkout {
                togetherHero(workout)
            }
            ATHLTHLobbyStatusCard(phase: .cancelled, total: 0, accepted: 0,
                                 approved: 0, ready: 0, compactSharedStyle: true)
            if let draft = live.draft, !live.isWithdrawn(sourceWorkoutID) {
                togetherParticipants(draft, showAvatars: true, cancelled: true)
            }
        }
    }

    private func togetherContext(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if matchingSession?.resolvedWorkoutPhase == .completed {
                lobbyStatus(draft)
                togetherParticipants(draft)
                recapCard(draft)
                recapDetails(draft)
            } else if let active = matchingSession, hasEnteredWorkoutExecution {
                lobbyStatus(draft)
                liveOverview(draft, active: active)
                SharedWorkoutExerciseOverview(states: lobbyCompanion.liveStates.filter { $0.sessionID == active.id },
                                              viewerID: session.profile.userID)
            } else {
                lobbyStatus(draft)
                togetherParticipants(draft, showAvatars: false)
                if draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID), isOwner || partnerAccepted(draft),
                   workout.kind != .running, workout.kind != .walking {
                    TrainTogetherDetailSharingToggle(sourceID: sourceWorkoutID, userID: session.profile.userID,
                                                     partnerName: name(otherID(draft)))
                }
            }
            if draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID) {
                TrainTogetherChatRow(name: name(otherID(draft)), profile: social.profile(for: otherID(draft)),
                    preview: unreadRoomMessages > 0 ? latestUnreadRoomText : nil, unread: unreadRoomMessages) {
                    selectedTab = .chat
                }
            }
            Divider()
            togetherMeeting(workout, draft: draft)
            togetherShortcuts
            if let readinessContent, draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID) {
                readinessContent
            }
            if draft.isPhysical, draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID),
               matchingSession?.resolvedWorkoutPhase != .completed,
               let meeting = workout.meetingPoint, ATHLTHMeetingCheckInPolicy.validPoint(meeting),
               session.signedIn, isOwner || partnerAccepted(draft) {
                let showNow = openedFromReady || ATHLTHSharedLobbyPresentationPolicy.checkInIsRelevant(
                    scheduledStart: workout.scheduledStart, now: Date(), approved: draft.bothApproved)
                DisclosureGroup(isExpanded: Binding(get: { showingCheckIn ?? showNow },
                    set: { showingCheckIn = $0 })) {
                    if showingCheckIn ?? showNow {
                    ATHLTHSharedWorkoutCheckInCard(sourceID: sourceWorkoutID, revision: draft.meetingCheckInRevision,
                        meeting: meeting, userID: session.profile.userID,
                        participants: [draft.ownerID, draft.partnerID].map { ($0, name($0)) },
                        canCheckIn: !(social.workoutParticipants + social.activeWorkoutParticipants).contains {
                            $0.sessionID == matchingSession?.id && $0.userID == session.profile.userID &&
                            ($0.workoutStartedAt != nil || $0.workoutFinishedAt != nil)
                        })
                        .id("\(sourceWorkoutID.uuidString)-\(draft.meetingCheckInRevision)-\(session.profile.userID.uuidString)")
                    }
                } label: {
                    Label(tr("Check-in", "Innsjekking"), systemImage: "location.circle")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }.tint(accent)
            }
        }
    }

    private func togetherParticipants(_ draft: TrainTogetherLiveDraft, showAvatars: Bool = true, cancelled: Bool = false) -> some View {
        let people = peopleMarkers(draft)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return layout {
            ForEach(people) { marker in
                Button { selectedTab = .participants } label: {
                    VStack(spacing: 6) {
                        if showAvatars {
                            Group {
                                if let profile = marker.profile { SocialAvatar(profile: profile, size: 40) }
                                else {
                                    Text(String(marker.name.prefix(1)).uppercased()).font(.headline)
                                        .frame(width: 40, height: 40)
                                        .background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
                                }
                            }
                            .overlay {
                                Circle().strokeBorder(cancelled ? Color.red.opacity(0.65) : marker.accepted ? accent : ATHLTHTrainTogetherDesign.outline, lineWidth: 1.5)
                            }
                        }
                        Text(marker.name).font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink).multilineTextAlignment(.center)
                        Text(marker.id == draft.ownerID ? tr("Organizer", "Arrangør") :
                             marker.accepted ? tr("Participant", "Deltaker") : tr("Invited", "Invitert"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(cancelled ? tr("Cancelled", "Avlyst") : marker.status ?? "–")
                            .font(.caption).foregroundStyle(cancelled ? Color.red : accent)
                            .multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(.plain).disabled(cancelled)
            }
        }
    }

    private func togetherMeeting(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: draft.isPhysical ? "mappin.and.ellipse" : "network")
                    .font(.title3.weight(.medium)).foregroundStyle(accent).frame(width: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text(draft.isPhysical ? tr("Meeting point", "Møtested") : tr("Training location", "Treningssted"))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(draft.isPhysical ? workout.meetingPoint?.name ?? tr("Not agreed", "Ikke avtalt")
                         : tr("Train wherever you like", "Tren hvor du vil"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                    if draft.isPhysical, let address = workout.meetingPoint?.address, address != workout.meetingPoint?.name {
                        Text(address).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(ATHLTHPlannedWorkoutMetrics.sharedLocationTitle(
                        for: workout.resolvedWorkoutBlocks, defaultIndoor: workout.trainTogetherIndoor))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if draft.isPhysical, let url = meetingMapURL(workout) {
                    Link(destination: url) {
                        Image(systemName: "map").font(.title3).foregroundStyle(accent)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                    }.accessibilityLabel(tr("Directions in Maps", "Veibeskrivelse i Kart"))
                }
            }
            if draft.isPhysical, let instructions = workout.meetingPoint?.instructions, !instructions.isEmpty {
                Text(instructions).font(.caption).foregroundStyle(.secondary)
            }
            if draft.isPhysical && isOwner && canEdit {
                Button {
                    meetingEdit = MeetingEdit(workout: workout, revision: draft.revision)
                } label: {
                    Label(workout.meetingPoint == nil ? tr("Choose meeting point", "Velg møtested") : tr("Change meeting point", "Endre møtested"), systemImage: "square.and.pencil")
                        .font(.caption.weight(.semibold)).foregroundStyle(accent).frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
            if draft.proposedStart != nil || paceMode != "none" {
                Button { selectedTab = .approvals } label: {
                    Label(tr("Time and pace", "Tidspunkt og tempo"), systemImage: "calendar.badge.clock")
                        .font(.subheadline.weight(.medium)).foregroundStyle(accent).frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
        }
    }

    private var togetherShortcuts: some View {
        HStack(spacing: 8) {
            ForEach([RoomTab.participants, .settings], id: \.self) { tab in
                Button { selectedTab = tab } label: {
                    ATHLTHLobbyShortcutLabel(title: tabTitle(tab), symbol: tabIcon(tab),
                        detail: tab == .participants ? ATHLTHLocalization.choose(english: "\(live.draft.map { 1 + (partnerAccepted($0) ? 1 : 0) } ?? 0) of 2", norwegian: "\(live.draft.map { 1 + (partnerAccepted($0) ? 1 : 0) } ?? 0) av 2") : nil,
                        unread: tab == .chat ? unreadRoomMessages : 0)
                }.buttonStyle(.plain)
            }
        }
    }

    /// Compare authored steps, not their transient editor IDs or measured samples.
    private func recipeChanges(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> (indices: Set<Int>, removed: Int) {
        guard let currentRecipeReview, currentRecipeReview.revision == draft.revision,
              reviewedAccount == session.profile.userID else { return ([], 0) }
        return currentRecipeReview.changes(from: reviewedRecipe)
    }

    private func togetherWorkout(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("Workout", "Treningsøkt")).font(.title3.weight(.semibold)).foregroundStyle(ink)
                Spacer(minLength: 6)
                if canEdit {
                    Button {
                        editor = EditorSelection(workout: workout, revision: draft.revision, partnerName: name(otherID(draft)))
                    } label: {
                        Label(tr("Edit", "Endre"), systemImage: "square.and.pencil")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(accent).frame(minHeight: 44)
                    }.buttonStyle(.plain).disabled(live.isWorking)
                    .accessibilityIdentifier("athlth-shared-room-edit")
                }
            }
            if canEdit { presenceStrip(draft) }
            revisionNotice(draft)
            let changes = recipeChanges(workout, draft: draft)
            ATHLTHLobbyExerciseCard(workout: workout, routes: lobbyPreviewRoutes, flatPresentation: true,
                changedStepIndices: changes.indices, removedStepCount: changes.removed) {
                if canEdit {
                    Button {
                        editor = EditorSelection(workout: workout, revision: draft.revision, partnerName: name(otherID(draft)), opensCoach: true)
                    } label: {
                        Label(tr("Plan together with Coach", "Planlegg sammen med Coach"), systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.plain).disabled(live.isWorking)
                    .accessibilityIdentifier("athlth-shared-room-coach")
                }
            }
            rulesCard(workout, draft: draft)
        }.id("shared-lobby-workout")
    }

    private func rulesCard(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> some View {
        TrainTogetherRulesCard(rules: workout.sharedRules,
            canChange: canEdit && !hasEnteredWorkoutExecution,
            disabled: live.isWorking || otherIsEditing) { rules in
            var revised = workout
            revised.sharedRules = rules
            let snapshot = revised
            Task { await live.save(snapshot, basedOn: draft.revision) }
        }
    }

    @ViewBuilder private func togetherPrimaryAction(_ draft: TrainTogetherLiveDraft) -> some View {
        if !isRoomCancelled && draft.cancelledAt == nil && !live.isWithdrawn(sourceWorkoutID) {
            VStack(spacing: 6) {
                let startsOwn = canStartOwnRecording(draft)
                if matchingSession?.resolvedWorkoutPhase == .completed && !startsOwn {
                    togetherAction(tr("See summary", "Se sammendrag"), icon: "chart.bar") { selectedTab = .recap }
                } else if let onResumeWorkout {
                    togetherAction(tr("Resume workout", "Fortsett økt"), icon: "play.fill", action: onResumeWorkout)
                } else if let invitation = pendingRoomInvitation(draft) {
                    togetherAction(respondingToRoomInvitation ? tr("Confirming…", "Bekrefter…") : tr("Accept invitation", "Godta invitasjon"), icon: "checkmark.circle") {
                        Task { await respondToRoomInvitation(invitation, accept: true) }
                    }.disabled(respondingToRoomInvitation || invitationStatusError != nil)
                    Button(tr("Decline", "Avslå"), role: .destructive) {
                        Task { await respondToRoomInvitation(invitation, accept: false) }
                    }.font(.caption.weight(.medium)).frame(minHeight: 44)
                        .disabled(respondingToRoomInvitation || invitationStatusError != nil)
                } else if !isOwner && !partnerAccepted(draft) && messaging.plannedInvitationMessages[sourceWorkoutID] == nil && invitationStatusError == nil {
                    ProgressView(tr("Checking invitation…", "Kontrollerer invitasjon…")).padding(8)
                } else if readinessContent != nil {
                    // The ready adapter already owns device selection and start.
                    EmptyView()
                } else if otherIsEditing {
                    Label(tr("\(name(otherID(draft))) is making changes. Wait a moment.",
                             "\(name(otherID(draft))) gjør endringer. Vent litt."), systemImage: "pencil.circle")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(accent).frame(minHeight: 50)
                } else if canApproveInPlace {
                    togetherAction(tr("Approve this workout", "Godkjenn denne økten"), icon: "checkmark.seal") {
                        Task { await live.approve(basedOn: draft.revision) }
                    }
                    .disabled(live.isWorking)
                    .accessibilityIdentifier("athlth-train-together-approve-here")
                    Button(tr("See approval details", "Se detaljer for godkjenning")) { selectedTab = .approvals }
                        .font(.caption.weight(.semibold)).foregroundStyle(accent).frame(minHeight: 40)
                } else if needsApprovalAction && (isOwner || partnerAccepted(draft)) {
                    togetherAction(tr("Review and approve", "Til godkjenning"), icon: "checkmark.seal") { selectedTab = .approvals }
                } else if startsOwn {
                    togetherAction(startingOwnRecording ? tr("Starting…", "Starter…") : tr("Start my workout", "Start min økt"), icon: "figure.run") {
                        choosingStartDevice = true
                    }
                    .disabled(startingOwnRecording || openingReady || convertingToSolo || cancellingLobby || live.isWorking)
                    .accessibilityIdentifier("athlth-train-together-start-own")
                    Text(ownStartHint(draft))
                        .font(.caption).foregroundStyle(.secondary)
                    if matchingSession == nil && isOwner {
                        Button(tr("Start together with a countdown", "Start samtidig med nedtelling")) {
                            if let onOpenReady { onOpenReady() }
                            else { Task { await openOwnerReady() } }
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(accent).frame(minHeight: 40)
                        .disabled(startingOwnRecording || openingReady || convertingToSolo || cancellingLobby || live.isWorking)
                    } else if matchingSession?.resolvedWorkoutPhase == .completed {
                        Button(tr("See summary", "Se sammendrag")) { selectedTab = .recap }
                            .font(.caption.weight(.semibold)).foregroundStyle(accent).frame(minHeight: 40)
                    }
                } else if canJoinStartedWorkout && draft.partnerApproved {
                    togetherAction(tr("Join ongoing workout", "Bli med på pågående økt"), icon: "play.circle") {
                        Task { await openGuestLobby() }
                    }.disabled(joiningGuestLobby)
                } else if !openedFromReady && !hasEnteredWorkoutExecution && draft.bothApproved &&
                            draft.proposedStart == nil && paceGate.permitsCoordinatedStart && partnerAccepted(draft) {
                    if isOwner {
                        togetherAction(tr("Go to start", "Gå til oppstart"), icon: "play.circle") {
                            if let onOpenReady { onOpenReady() }
                            else { Task { await openOwnerReady() } }
                        }.disabled((openingReady && !isWaitingInOwnLobby) || convertingToSolo || cancellingLobby || live.isWorking)
                    } else if matchingInvite != nil {
                        togetherAction(tr("Join workout", "Bli med på økten"), icon: "person.2.fill") {
                            Task { await openGuestLobby() }
                        }.disabled(joiningGuestLobby)
                        if !draft.isPhysical, let room = matchingSession,
                           room.invitePayload?.startIndependently != true {
                            Text(tr("\(name(otherID(draft))) is waiting to start at the same time as you.",
                                    "\(name(otherID(draft))) venter på å starte samtidig med deg."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if isWaitingForPartnerApproval(draft) {
                    Label(tr("Waiting for \(name(otherID(draft))) to approve.", "Venter på at \(name(otherID(draft))) godkjenner."), systemImage: "clock")
                        .font(.subheadline).foregroundStyle(.secondary).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(ATHLTHTrainTogetherDesign.canvas)
        }
    }

    private func isWaitingForPartnerApproval(_ draft: TrainTogetherLiveDraft) -> Bool {
        let mine = isOwner ? draft.ownerApproved : draft.partnerApproved
        return mine && !draft.bothApproved && draft.proposedStart == nil && !hasEnteredWorkoutExecution &&
            matchingSession?.resolvedWorkoutPhase != .completed && partnerAccepted(draft)
    }

    private func togetherAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(accent, in: RoundedRectangle(cornerRadius: 15))
        }.buttonStyle(.plain)
    }

    private var menuTabs: [RoomTab] {
        guard let draft = live.draft else { return [] }
        var tabs: [RoomTab] = []
        if !draft.bothApproved || needsApprovalAction { tabs.append(.approvals) }
        if partnerAccepted(draft) { tabs.append(.collaboration) }
        if !history.isEmpty { tabs.append(.history) }
        if hasEnteredWorkoutExecution || matchingSession?.resolvedWorkoutPhase == .completed { tabs.append(.recap) }
        return tabs
    }

    private var togetherMenu: some View {
        Menu {
            // Participants, settings and chat are on the lobby page itself, and
            // pull-to-refresh replaces a refresh item.
            ForEach(menuTabs, id: \.self) { tab in
                Button(tabTitle(tab), systemImage: tabIcon(tab)) { selectedTab = tab }
            }
            Divider()
            if canTrainSolo {
                if let draft = live.draft, !draft.bothApproved, draft.proposedStart == nil,
                   paceLoaded, paceGate.permitsCoordinatedStart {
                    Button(tr("Start now · keep invitation", "Start nå · behold invitasjon"), systemImage: "person.2.fill") {
                        earlySharedStartRevision = draft.revision
                        confirmingEarlySharedStart = true
                    }.disabled(openingReady || convertingToSolo || cancellingLobby || live.isWorking)
                }
                Menu(tr("Convert to solo workout", "Gjør om til aleneøkt"), systemImage: "figure.run") {
                    Button("iPhone", systemImage: "iphone") { soloDevice = .iPhone; confirmingSolo = true }
                    Button("Apple Watch", systemImage: "applewatch") { soloDevice = .appleWatch; confirmingSolo = true }
                        .disabled(!watchConnection.isVerifiedForLiveLaunch)
                }.disabled(convertingToSolo || cancellingLobby || openingReady)
            }
            if !openedFromReady, isOwner, live.draft != nil, !hasEnteredWorkoutExecution {
                Button(role: .destructive) { confirmingLobbyCancellation = true } label: {
                    Label(tr("Cancel shared workout", "Avlys fellesøkt"), systemImage: "xmark.circle")
                }.disabled(cancellingLobby)
            }
        } label: {
            Image(systemName: "ellipsis").font(.headline)
        }.accessibilityLabel(tr("More lobby options", "Flere lobbyvalg"))
    }

    private func schedule(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> some View {
        ATHLTHLobbyScheduleCard(
            date: workout.scheduledStart,
            unscheduledText: tr("Not scheduled", "Ikke avtalt"),
            place: draft.isPhysical ? (workout.meetingPoint?.name ?? tr("Meeting point not set", "Møtested ikke valgt")) : tr("Train wherever you like", "Tren hvor du vil"),
            placeDetail: draft.isPhysical && workout.meetingPoint?.address != workout.meetingPoint?.name ? workout.meetingPoint?.address : nil,
            placeIcon: draft.isPhysical ? "mappin.and.ellipse" : "network",
            pendingDate: draft.proposedDate,
            environment: ATHLTHPlannedWorkoutMetrics.sharedLocationTitle(
                for: workout.resolvedWorkoutBlocks, defaultIndoor: workout.trainTogetherIndoor),
            goals: paceMode == "none" ? [] : paceLines(workout, draft: draft),
            informationTitle: nil,
            mapURL: draft.isPhysical ? meetingMapURL(workout) : nil,
            meetingInstructions: draft.isPhysical ? workout.meetingPoint?.instructions : nil,
            compactSharedStyle: true
        )
    }

    private func paceLines(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> [ATHLTHLobbyGoalLine] {
        guard workout.kind == .running || workout.kind == .walking else { return [] }
        return [draft.ownerID, draft.partnerID].filter { id in paceMode != "hidden" || id == session.profile.userID || paceGoals.contains { $0.userID == id } }.map { id in
            let goal = paceGoals.first { $0.userID == id }
            let value: String
            if let goal {
                value = ATHLTHLobbyGoalLine.pace(goal.secondsPerKm)
            } else if id == session.profile.userID && id == draft.ownerID && !paceLoaded {
                value = "–"
            } else {
                // A missing remote row can mean private, not-yet-revealed, or no goal.
                value = "–"
            }
            return ATHLTHLobbyGoalLine(id: id, name: name(id), value: value)
        }
    }

    private var sharedPaceApproval: some View {
        ATHLTHLobbyPaceApprovalSection(
            proposal: paceProposal,
            userID: session.profile.userID,
            proposerName: paceProposal.map { name($0.proposerID) },
            canEdit: paceLoaded && !paceSaving && !hasEnteredWorkoutExecution &&
                matchingSession?.resolvedWorkoutPhase != .completed &&
                !(matchingSession?.resolvedWorkoutPhase == .cancelled),
            onRespond: { action in
                guard let proposal = paceProposal else { return }
                Task { await submitPaceProposal(action: action, seconds: proposal.secondsPerKm, expectedRevision: proposal.revision) }
            },
            onPropose: {
                let value = paceProposal?.secondsPerKm ?? paceGoals.first { $0.userID == session.profile.userID }?.secondsPerKm ?? 330
                personalPaceSeconds = Int(min(3600, max(60, value)))
                paceEditorChoice = "shared"
                paceEditorRevision = paceProposal?.revision ?? 0
                editingPace = true
            }
        )
    }

    @discardableResult @MainActor
    private func submitPaceProposal(action: String, seconds: Double, expectedRevision: Int) async -> Bool {
        guard paceMode == "shared", paceLoaded, !paceSaving, live.draft != nil,
              !hasEnteredWorkoutExecution,
              matchingSession?.resolvedWorkoutPhase != .completed else { return false }
        paceSaving = true
        defer { paceSaving = false }
        do {
            let userID = session.profile.userID
            let input = ATHLTHLobbyPaceProposalInput(sourceWorkoutID: sourceWorkoutID,
                expectedRevision: expectedRevision, actorID: userID,
                proposerID: action == "propose" ? userID : (paceProposal?.proposerID ?? userID),
                action: action, secondsPerKm: seconds)
            try await SupabaseEnvironment.client.from("social_workout_lobby_pace_proposals").insert(input).execute()
            await refreshPace()
            return paceLoaded
        } catch {
            await refreshPace()
            paceError = tr("The pace proposal could not be saved. Check the latest proposal and try again.", "Tempoforslaget kunne ikke lagres. Sjekk siste forslag og prøv igjen.")
            return false
        }
    }

    private func paceControls(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> some View {
        return ATHLTHTrainTogetherSurface(spacing: 8) {
            if paceMode == "hidden" {
                Label(tr("Personal pace is private", "Måltempo er skjult for den andre"), systemImage: "lock")
                    .font(.caption).foregroundStyle(.secondary)
                if paceLoaded && !paceGoals.contains(where: { $0.userID == session.profile.userID }) {
                    Text(tr("Choose your own target or no target pace to respond.", "Velg eget måltempo eller uten måltempo for å svare."))
                        .font(.subheadline.weight(.medium))
                }
            }
            if !hasEnteredWorkoutExecution && matchingSession?.resolvedWorkoutPhase != .completed {
                Menu {
                    Button(tr("Choose my own pace", "Sett eget måltempo")) {
                        let own = paceGoals.first { $0.userID == session.profile.userID }?.secondsPerKm
                        personalPaceSeconds = Int(min(3600, max(60, own ?? 330)))
                        paceEditorChoice = paceMode == "hidden" ? "hidden" : "personal"
                        editingPace = true
                    }
                    Button(tr("No target pace", "Uten måltempo")) {
                        Task { await savePace(choice: "none", seconds: nil) }
                    }
                } label: {
                    Label(tr("My target pace", "Mitt måltempo"), systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(!paceLoaded || paceSaving)
                .buttonStyle(.bordered).tint(accent)
            }
            if let own = paceGoals.first(where: { $0.userID == session.profile.userID }),
               let pace = own.secondsPerKm, workout.kind == .running {
                Menu {
                    if paceMode != "hidden" {
                        Button(tr("Visible", "Synlig")) {
                            Task { await savePace(choice: own.choice, seconds: pace, visibility: "visible") }
                        }
                    }
                    Button(tr("Show after workout", "Vis etter økten")) {
                        Task { await savePace(choice: own.choice, seconds: pace, visibility: "after_finish") }
                    }
                    Button(tr("Only me", "Kun meg")) {
                        Task { await savePace(choice: own.choice == "shared" ? "personal" : own.choice, seconds: pace, visibility: "private") }
                    }
                } label: {
                    HStack {
                        Label(tr("Visibility", "Synlighet"), systemImage: "eye")
                        Spacer()
                        Text(own.visibility == "private" ? tr("Only me", "Kun meg") : own.visibility == "after_finish" ? tr("After workout", "Etter økten") : tr("Visible", "Synlig"))
                        Image(systemName: "chevron.down").font(.caption)
                    }.font(.subheadline)
                }
                .disabled(paceSaving || hasEnteredWorkoutExecution)
                if workout.trainTogetherIndoor != true {
                    let route = lobbyRoute(workout.routeID)
                    Toggle(isOn: Binding(
                        get: { own.ghostEnabled },
                        set: { enabled in
                            Task { await savePace(choice: own.choice, seconds: pace, ghostEnabled: enabled) }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Ghost race").font(.subheadline.weight(.semibold))
                            Text(ATHLTHLobbyGoalLine.pace(pace) + (route == nil
                                ? tr(" · Virtual runner", " · Virtuell løper")
                                : tr(" · Route", " · Rute")))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(paceSaving || hasEnteredWorkoutExecution)
                } else {
                    Text(tr("Ghost is available for outdoor runs.", "Ghost er tilgjengelig for utendørsløping."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let paceError { Text(paceError).font(.caption).foregroundStyle(.secondary) }
        }
        .sheet(isPresented: $editingPace) {
            NavigationStack {
                Form {
                    Stepper(ATHLTHLobbyGoalLine.pace(Double(personalPaceSeconds)), value: $personalPaceSeconds, in: 60...3600, step: 5)
                }
                .navigationTitle(paceEditorChoice == "shared" ? tr("Shared target pace", "Felles måltempo") : tr("My target pace", "Mitt måltempo"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancel", "Avbryt")) { editingPace = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Save", "Lagre")) {
                            Task {
                                let saved: Bool
                                if paceEditorChoice == "shared" {
                                    saved = await submitPaceProposal(action: "propose", seconds: Double(personalPaceSeconds), expectedRevision: paceEditorRevision)
                                } else {
                                    saved = await savePace(choice: paceEditorChoice, seconds: Double(personalPaceSeconds))
                                }
                                if saved { editingPace = false }
                            }
                        }.disabled(paceSaving)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    @MainActor private func refreshPace() async {
        let owner = session.profile.userID
        guard !refreshingPace, session.signedIn,
              SupabaseEnvironment.client.auth.currentUser?.id == owner else { return }
        refreshingPace = true
        defer { refreshingPace = false }
        let trace = ATHLTHPerformance.begin("LobbyPaceRefresh")
        defer { ATHLTHPerformance.end("LobbyPaceRefresh", id: trace) }
        do {
            let client = SupabaseEnvironment.client
            // Independent reads can run in parallel; keep the authoritative
            // server gate as the final check after loading the visible goals.
            async let optionsQuery: [LobbyPaceOption] = client.from("social_workout_lobby_pace_options")
                .select().eq("source_workout_id", value: sourceWorkoutID).execute().value
            async let goalsQuery: [LobbyPaceGoal] = client.from("social_workout_lobby_pace_goals")
                .select().eq("source_workout_id", value: sourceWorkoutID).execute().value
            let (options, rows) = try await (optionsQuery, goalsQuery)
            let mode = options.first?.mode ?? "none"
            let proposals: [ATHLTHLobbyPaceProposal]
            if mode == "shared" {
                proposals = try await SupabaseEnvironment.client.from("social_workout_lobby_pace_proposals")
                    .select().eq("source_workout_id", value: sourceWorkoutID)
                    .order("revision", ascending: false).limit(1).execute().value
            } else { proposals = [] }
            let gate = try await ATHLTHLobbyPaceGate.load(sourceWorkoutID)
            guard !Task.isCancelled, session.signedIn, session.profile.userID == owner,
                  SupabaseEnvironment.client.auth.currentUser?.id == owner else { return }
            // Preserve server freshness and permissions, but avoid publishing
            // unchanged goal rows and status values at the polling cadence.
            let orderedGoals = rows.sorted { $0.userID.uuidString < $1.userID.uuidString }
            if paceGoals != orderedGoals { paceGoals = orderedGoals }
            if paceGate != gate { paceGate = gate }
            if paceProposal != proposals.first { paceProposal = proposals.first }
            if paceMode != mode { paceMode = mode }
            if !paceLoaded { paceLoaded = true }
            if paceError != nil { paceError = nil }
        } catch {
            guard !Task.isCancelled, session.signedIn, session.profile.userID == owner,
                  SupabaseEnvironment.client.auth.currentUser?.id == owner else { return }
            // Do not retain another athlete's previously visible pace if
            // their visibility has changed and refresh cannot be verified.
            paceGoals = []
            paceProposal = nil
            paceLoaded = false
            paceGate = .unavailable
            paceError = tr("Pace goals unavailable. Pull to refresh.", "Måltempo er ikke tilgjengelig. Dra ned for å oppdatere.")
        }
    }

    @discardableResult @MainActor private func savePace(choice: String, seconds: Double?, ghostEnabled: Bool? = nil, visibility: String? = nil) async -> Bool {
        guard paceLoaded, !paceSaving, live.draft != nil,
              !hasEnteredWorkoutExecution,
              matchingSession?.resolvedWorkoutPhase != .completed else { return false }
        paceSaving = true
        defer { paceSaving = false }
        do {
            let previous = paceGoals.first { $0.userID == session.profile.userID }
            let row = LobbyPaceGoal(sourceWorkoutID: sourceWorkoutID, userID: session.profile.userID, choice: paceMode == "hidden" && choice != "none" ? "hidden" : choice, secondsPerKm: seconds,
                                    ghostEnabled: seconds != nil && (ghostEnabled ?? previous?.ghostEnabled ?? false),
                                    visibility: visibility ?? previous?.visibility ?? (paceMode == "hidden" ? "after_finish" : "visible"))
            try await SupabaseEnvironment.client.from("social_workout_lobby_pace_goals")
                .upsert(row, onConflict: "source_workout_id,user_id").execute()
            await refreshPace()
            return paceLoaded
        } catch {
            paceError = tr("Could not save your target pace.", "Kunne ikke lagre måltempoet ditt.")
            return false
        }
    }

    private func lobbyStatus(_ draft: TrainTogetherLiveDraft) -> some View {
        let records = social.activeWorkoutParticipants + social.workoutParticipants
        let current = matchingSession
        let people = [draft.ownerID, draft.partnerID].compactMap { id in
            current.flatMap { match in records.first { $0.sessionID == match.id && $0.userID == id } }
        }
        let approvals = (draft.ownerApproved ? 1 : 0) + (draft.partnerApproved ? 1 : 0)
        let accepted = current == nil ? 1 + (partnerAccepted(draft) ? 1 : 0)
            : people.filter { $0.state == .accepted || $0.state == .creator }.count
        let proposalsResolved = draft.proposedStart == nil && paceGate.permitsCoordinatedStart
        let ready = people.filter { person in
            ATHLTHTrainTogetherRoomStatusPolicy.countsAsReady(
                accepted: person.state == .accepted || person.state == .creator,
                approved: person.userID == draft.ownerID ? draft.ownerApproved : draft.partnerApproved,
                ready: person.isReady, proposalsResolved: proposalsResolved)
        }.count
        let effectiveApprovals = proposalsResolved ? approvals : min(approvals, 1)
        let phase = ATHLTHLobbyPhase.resolve(
            total: 2, accepted: accepted, approved: effectiveApprovals,
            ready: ready, started: hasEnteredWorkoutExecution,
            training: people.contains(where: \.isTraining),
            completed: current?.resolvedWorkoutPhase == .completed || (people.count == 2 && people.allSatisfy { $0.workoutFinishedAt != nil }),
            cancelled: isRoomCancelled
        )
        let target = live.workout?.targetDistanceKilometers
        let markers = [draft.ownerID, draft.partnerID].map { id -> ATHLTHLobbyTrackMarker in
            if let person = people.first(where: { $0.userID == id }) {
                let state = lobbyCompanion.errorMessage == nil ? lobbyCompanion.liveStates.first { $0.sessionID == current?.id && $0.userID == id } : nil
                return .workout(person: person, profile: social.profile(for: id), state: state, targetKilometers: target)
            }
            return .init(id: id, name: name(id), profile: social.profile(for: id),
                         accepted: id == draft.ownerID || partnerAccepted(draft), fraction: 0)
        }
        let annotated = markers.map { marker in
            var item = marker
            item.approvedForStart = marker.id == draft.ownerID ? draft.ownerApproved : draft.partnerApproved
            item.readyForStart = proposalsResolved && item.approvedForStart == true && (people.first { $0.userID == marker.id }?.isReady ?? false)
            return item
        }
        return ATHLTHLobbyStatusCard(phase: phase, total: 2, accepted: accepted, approved: effectiveApprovals, ready: ready,
                                     detail: phase == .waitingApproval ? paceGate.detail : nil,
                                     markers: annotated, finishLabel: target.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " km" }, compactSharedStyle: true,
                                     viewerID: session.profile.userID)
    }

    private func peopleMarkers(_ draft: TrainTogetherLiveDraft) -> [ATHLTHLobbyTrackMarker] {
        let records = social.activeWorkoutParticipants + social.workoutParticipants
        return [draft.ownerID, draft.partnerID].map { id in
            if let activeID = matchingSession?.id,
               let person = records.first(where: { $0.sessionID == activeID && $0.userID == id }) {
                return .workout(person: person, profile: social.profile(for: id), state: lobbyCompanion.liveStates.first { $0.sessionID == activeID && $0.userID == id }, targetKilometers: live.workout?.targetDistanceKilometers)
            }
            let approved = id == draft.ownerID ? draft.ownerApproved : draft.partnerApproved
            let accepted = id == draft.ownerID || partnerAccepted(draft)
            return .init(id: id, name: name(id), profile: social.profile(for: id),
                         accepted: accepted, fraction: 0,
                         status: approved && accepted ? tr("Approved", "Godkjent") :
                            accepted ? tr("Awaiting approval", "Venter på godkjenning") : tr("Awaiting acceptance", "Venter på aksept"))
        }
    }

    private var lobbyPreviewRoutes: [TrainingRoute] {
        var routes = session.workoutRoutes
        if let shared = matchingSession?.invitePayload?.route,
           !routes.contains(where: { $0.id == shared.id }) {
            routes.append(shared)
        }
        return routes
    }

    private func lobbyRoute(_ id: UUID?) -> TrainingRoute? {
        guard let id else { return nil }
        return lobbyPreviewRoutes.first { $0.id == id || $0.sharedSourceRouteID == id }
    }

    private func presenceStrip(_ draft: TrainTogetherLiveDraft) -> some View {
        let record = presence.first { $0.userID == otherID(draft) }
        let status = record.flatMap {
            ATHLTHTrainTogetherRoomStatusPolicy.visiblePresence($0.status, updatedAt: $0.updatedAt)
        }
        return HStack(spacing: 8) {
            Image(systemName: status == "editing" ? "pencil.circle.fill" : status == "viewing" ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                .foregroundStyle(accent)
            Text(name(otherID(draft))).font(.caption.weight(.semibold))
            Spacer()
            Text(status == "editing" ? tr("Editing workout", "Redigerer økten")
                 : status == "viewing" ? tr("In the room", "I rommet")
                 : tr("Not active in room", "Ikke aktiv i rommet"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(11)
        .athlthTrainTogetherCard(radius: 12, subtle: true)
    }

    private var historyCard: some View {
        ATHLTHTrainTogetherSurface {
            Label(tr("Change history", "Endringshistorikk"), systemImage: "clock.arrow.circlepath").font(.headline)
            if history.isEmpty {
                Text(tr("No recorded edits yet.", "Ingen registrerte endringer ennå."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(history) { change in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(name(change.actorID)).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("v\(change.revision)").font(.caption.monospacedDigit()).foregroundStyle(accent)
                    }
                    Text(change.changedFields.map(fieldTitle).joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(change.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Divider()
            }
        }
    }

    private func fieldTitle(_ field: String) -> String {
        switch field {
        case "title": return tr("Name", "Øktnavn")
        case "workoutBlocks", "exercises", "runningWorkout", "runningWorkouts": return tr("Workout contents", "Øktinnhold")
        case "durationMinutes": return tr("Duration", "Varighet")
        case "targetDistanceKilometers": return tr("Distance", "Distanse")
        case "targetPaceSecondsPerKilometer": return tr("Pace", "Tempo")
        case "scheduledStart": return tr("Start time", "Starttid")
        case "meetingPoint": return tr("Meeting point", "Møtested")
        case "audioCoachConfiguration": return "Audio Coach"
        case "routeID", "routeAlertConfiguration": return tr("Route", "Rute")
        default: return tr("Workout settings", "Øktinnstillinger")
        }
    }

    private func meetingMapURL(_ workout: PlannedSession) -> URL? {
        guard let point = workout.meetingPoint else { return nil }
        let latitude = point.latitude
        let longitude = point.longitude
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        return URL(string: "https://maps.apple.com/?ll=\(latitude),\(longitude)")
    }

    private func liveRows(_ draft: TrainTogetherLiveDraft, active: SocialWorkoutSessionRecord) -> some View {
        let people = social.activeWorkoutParticipants + social.workoutParticipants
        return ForEach([draft.ownerID, draft.partnerID], id: \.self) { id in
            let person = people.first { $0.sessionID == active.id && $0.userID == id }
            let state = lobbyCompanion.liveStates.first { $0.sessionID == active.id && $0.userID == id }
            let validSample = lobbyCompanion.errorMessage == nil && state.map { sample in
                person?.workoutStartedAt.map { sample.updatedAt >= $0 } ?? false
            } == true ? state : nil
            ATHLTHLobbyLiveAthleteRow(name: name(id), participant: person, sample: validSample)
        }
    }

    private func liveOverview(_ draft: TrainTogetherLiveDraft, active: SocialWorkoutSessionRecord) -> some View {
        let completed = active.resolvedWorkoutPhase == .completed
        return ATHLTHTrainTogetherSurface(spacing: 12) {
            HStack {
                Label(completed ? tr("Workout completed", "Økten er fullført") : tr("Live progress", "Direkte fremdrift"),
                      systemImage: completed ? "checkmark.circle.fill" : "waveform.path.ecg")
                    .font(.headline).foregroundStyle(accent)
                Spacer()
            }
            if !completed, lobbyCompanion.errorMessage != nil {
                Label(tr("Live data unavailable. Retrying…", "Mangler livedata. Prøver igjen …"), systemImage: "wifi.exclamationmark")
                    .font(.subheadline)
                Button(tr("Retry now", "Prøv igjen nå")) {
                    Task { await lobbyCompanion.refresh(sessionID: active.id, includeChat: false) }
                }.buttonStyle(.bordered).controlSize(.large)
            }
            if let workout = live.workout, workout.trainTogetherIndoor != true,
               let routeID = workout.routeID {
                DisclosureGroup(tr("Route map", "Rutekart"), isExpanded: $showLiveRoute) {
                    if showLiveRoute {
                        if let route = lobbyRoute(routeID) {
                            RouteMapSnapshotThumbnail(route: route, height: 160)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        } else {
                            Text(tr("Route unavailable", "Ruten er ikke tilgjengelig")).font(.caption)
                        }
                    }
                }.tint(accent)
            }
            if selectedTab == .participants {
                liveRows(draft, active: active)
            } else {
                DisclosureGroup(tr("Participant details", "Deltakerdetaljer"), isExpanded: $showLiveDetails) {
                    if showLiveDetails { liveRows(draft, active: active) }
                }.tint(accent)
            }

            if completed {
                Button { selectedTab = .recap } label: {
                    Label(tr("View recap", "Se treningssammendrag"), systemImage: "chart.bar")
                        .frame(maxWidth: .infinity, minHeight: 52)
                }.buttonStyle(.borderedProminent).tint(accent)
            } else if selectedTab == .participants && canJoinStartedWorkout {
                Button { selectedTab = .overview } label: {
                    Label(tr("View start options", "Se startvalg"), systemImage: "person.2.fill")
                        .frame(maxWidth: .infinity, minHeight: 52)
                }.buttonStyle(.bordered).tint(accent)
            } else if partnerAccepted(draft), draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID) {
                Button { selectedTab = .overview } label: {
                    Label(tr("Exercises and reactions", "Øvelser og reaksjoner"), systemImage: "hand.thumbsup")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.bordered).tint(accent)
            }
        }
    }

    private func recapCard(_ draft: TrainTogetherLiveDraft) -> some View {
        let active = matchingSession
        let people = social.activeWorkoutParticipants + social.workoutParticipants
        let isRun = live.workout?.kind == .running
        return ATHLTHTrainTogetherSurface(spacing: 12) {
            Label(tr("Shared workout recap", "Felles treningssammendrag"), systemImage: "chart.bar").font(.headline)
            if active?.resolvedWorkoutPhase == .completed && !hasCompleteRecap {
                Text(tr("Waiting for final recordings. Last reported data is marked separately.",
                        "Venter på sluttresultater. Sist rapporterte målinger er merket separat."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if hasCompleteRecap,
               let mine = finalResults.first(where: { $0.userID == session.profile.userID }),
               let other = finalResults.first(where: { $0.userID != session.profile.userID }) {
                finalComparison(mine, other)
            }
            ForEach([draft.ownerID, draft.partnerID], id: \.self) { id in
                let participant = people.first { $0.sessionID == active?.id && $0.userID == id }
                let state = lobbyCompanion.liveStates.first { $0.sessionID == active?.id && $0.userID == id }
                let sample = lobbyCompanion.errorMessage == nil && state.map { sample in
                    participant?.workoutStartedAt.map { sample.updatedAt >= $0 } ?? false
                } == true ? state?.payload : nil
                // Read only rows returned under the server's visibility policy;
                // never reconstruct a missing target from a shared recipe.
                let target = paceLoaded ? paceGoals.first { $0.userID == id }?.secondsPerKm : nil
                let final = participant?.workoutFinishedAt != nil && finalResultsSessionID == active?.id
                    ? finalResults.first { $0.userID == id } : nil
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(name(id)).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(participant?.workoutFinishedAt != nil ? tr("Ended", "Avsluttet")
                             : participant?.workoutStartedAt != nil ? tr("Training", "Trener")
                             : tr("Not recorded", "Ikke registrert"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let start = participant?.workoutStartedAt, let end = participant?.workoutFinishedAt, end >= start {
                        Text("\(Int(end.timeIntervalSince(start) / 60)) min · " + start.formatted(date: .omitted, time: .shortened) + "–" + end.formatted(date: .omitted, time: .shortened))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(accent)
                    }
                    if let final, !hasCompleteRecap || recapTypeSize.isAccessibilitySize {
                        Label(tr("Final recorded result", "Registrert sluttresultat"), systemImage: "checkmark.circle")
                            .font(.caption.weight(.semibold)).foregroundStyle(accent)
                        Label(Duration.seconds(final.durationSeconds).formatted(.time(pattern: .hourMinuteSecond)), systemImage: "clock")
                            .font(.subheadline.monospacedDigit())
                        if let distance = final.distanceMeters {
                            Label((distance / 1000).formatted(.number.precision(.fractionLength(0...2))) + " km", systemImage: "location")
                                .font(.subheadline.monospacedDigit())
                        }
                        if let count = final.exerciseCount {
                            Label("\(count) " + tr("exercises", "øvelser"), systemImage: "dumbbell")
                                .font(.subheadline)
                        }
                    }
                    if final == nil, let progress = sample?.progress ?? sample?.exercises.flatMap(SocialWorkoutProgress.strength), progress.total > 0 {
                        Text(tr("Last reported exercises: ", "Sist rapporterte øvelser: ") + "\(min(max(0, progress.completed), progress.total))/\(progress.total)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if final == nil, let sample {
                        Text(tr("Last reported progress", "Sist rapporterte fremdrift"))
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        if let distance = sample.distanceMeters, distance.isFinite, distance >= 0 {
                            Label((distance / 1000).formatted(.number.precision(.fractionLength(0...2))) + " km", systemImage: "location")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if let seconds = sample.elapsedSeconds, seconds.isFinite, seconds >= 0, seconds <= 86400 {
                            Label("\(Int(seconds / 60)) min", systemImage: "clock")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    if isRun {
                        ATHLTHLobbyPaceComparisonRow(
                            target: target,
                            reported: ATHLTHLobbyPaceComparisonRow.reportedAverage(
                                distanceMeters: final?.distanceMeters ?? (final == nil ? sample?.distanceMeters : nil),
                                elapsedSeconds: final?.durationSeconds ?? sample?.elapsedSeconds),
                            reportedLabel: final != nil ? tr("Recorded average", "Registrert snitt") : tr("Last reported average", "Sist rapporterte snitt")
                        )
                    }
                }
                if id != draft.partnerID { Divider() }
            }
            if let active, active.resolvedWorkoutPhase == .completed,
               let me = people.first(where: { $0.sessionID == active.id && $0.userID == session.profile.userID }),
               let start = me.workoutStartedAt, let end = me.workoutFinishedAt, end > start {
                if let workout = live.workout, workout.kind == .running || workout.kind == .walking {
                    if finalResultsSessionID == active.id,
                       let meters = finalResults.first(where: { $0.userID == me.userID })?.distanceMeters,
                       let goal = ATHLTHSharedRecapPolicy.distanceProgress(meters: meters, kilometers: workout.targetDistanceKilometers) {
                        Label(tr("Your distance goal", "Ditt distansemål") + " · " + goal.formatted(.percent.precision(.fractionLength(0))),
                              systemImage: goal >= 1 ? "checkmark.seal.fill" : "target").font(.subheadline.bold())
                        ProgressView(value: min(1, goal)).tint(accent)
                    }
                    ATHLTHPrivateCardioComparison(owner: me.userID, source: draft.sourceWorkoutID, start: start,
                                                  end: end, walking: workout.kind == .walking).id(active.id)
                } else {
                    ATHLTHPrivateSharedRecords(owner: me.userID, source: draft.sourceWorkoutID, start: start, end: end)
                        .id(active.id)
                }
            }
            if active?.resolvedWorkoutPhase == .completed, isOwner,
               let workout = live.workout, workout.trainTogetherMode != nil,
               social.trainingPartners.contains(where: { $0.userID == draft.partnerID }) {
                Divider()
                Button {
                    if repeatDrafts.isEmpty {
                        let earliest = Date().addingTimeInterval(3600)
                        let next = Calendar.current.date(byAdding: .weekOfYear, value: 1,
                            to: workout.scheduledStart ?? Date()) ?? earliest
                        repeatStart = max(next, earliest)
                        repeatWeeks = 1
                        repeatError = nil
                        repeatSentCount = 0
                    }
                    showingRepeatWorkout = true
                } label: {
                    Label(tr("Train together again", "Tren sammen igjen"), systemImage: "repeat")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent).tint(accent)
            }
        }
    }

    /// Both athletes' sets, with the weights each of them has chosen to show.
    @ViewBuilder private func recapDetails(_ draft: TrainTogetherLiveDraft) -> some View {
        if let active = matchingSession, active.resolvedWorkoutPhase == .completed, draft.cancelledAt == nil,
           let me = (social.activeWorkoutParticipants + social.workoutParticipants).first(where: {
               $0.sessionID == active.id && $0.userID == session.profile.userID }),
           let start = me.workoutStartedAt {
            let end = me.workoutFinishedAt ?? .distantFuture
            let source = draft.sourceWorkoutID
            TrainTogetherSummarySharing(sessionID: active.id, sourceID: source, userID: me.userID,
                partnerName: name(otherID(draft)),
                matches: { log in
                    guard log.plannedSessionID == source, let finished = log.endedAt else { return false }
                    return log.startedAt <= end && finished >= start
                })
                .id(active.id)
        }
    }

    private func recapDistance(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, meters >= 0 else { return "—" }
        return (meters / 1000).formatted(.number.precision(.fractionLength(2))) + " km"
    }

    private func finalComparison(_ mine: RoomFinalResult, _ other: RoomFinalResult) -> some View {
        let ownTime = Duration.seconds(mine.durationSeconds).formatted(.time(pattern: .hourMinuteSecond))
        let partnerTime = Duration.seconds(other.durationSeconds).formatted(.time(pattern: .hourMinuteSecond))
        return VStack(alignment: .leading, spacing: 12) {
            if !recapTypeSize.isAccessibilitySize {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        Text(tr("Results", "Resultat"))
                        Text(tr("You", "Du"))
                        Text(name(other.userID))
                    }.font(.subheadline.bold())
                    GridRow {
                        Text(tr("Time", "Tid"))
                        Text(ownTime)
                        Text(partnerTime)
                    }.accessibilityElement(children: .combine)
                    if mine.distanceMeters != nil || other.distanceMeters != nil {
                        GridRow {
                            Text(tr("Distance", "Distanse"))
                            Text(recapDistance(mine.distanceMeters))
                            Text(recapDistance(other.distanceMeters))
                        }.accessibilityElement(children: .combine)
                    }
                    if mine.exerciseCount != nil || other.exerciseCount != nil {
                        GridRow {
                            Text(tr("Exercises", "Øvelser"))
                            Text(mine.exerciseCount.map { String($0) } ?? "—")
                            Text(other.exerciseCount.map { String($0) } ?? "—")
                        }.accessibilityElement(children: .combine)
                    }
                }.font(.caption.monospacedDigit())
            }
            DisclosureGroup(tr("Differences", "Forskjeller")) {
                    if let a = mine.distanceMeters, let b = other.distanceMeters,
                       a.isFinite, b.isFinite, a >= 0, b >= 0 {
                        Label(abs(a - b).formatted(.number.precision(.fractionLength(0))) + " m", systemImage: "arrow.left.and.right")
                    }
                    if (0...864000).contains(mine.durationSeconds), (0...864000).contains(other.durationSeconds) {
                        Label(Duration.seconds(abs(mine.durationSeconds - other.durationSeconds)).formatted(.time(pattern: .hourMinuteSecond)),
                              systemImage: "clock")
                    }
                    if let a = mine.exerciseCount, let b = other.exerciseCount, a >= 0, b >= 0 {
                        Label(String(abs(a - b)) + tr(" exercises", " øvelser"), systemImage: "dumbbell")
                    }
            }.font(.subheadline.monospacedDigit()).tint(accent)
            ATHLTHShareButton(payload: {
                .card(owner: session.profile.userID, kind: tr("Trained together", "Trent sammen"), icon: "stopwatch",
                      value: ownTime, title: tr("My workout time", "Min treningstid"),
                      text: tr("My workout time", "Min treningstid") + " · " + ownTime + " · ATHLTH")
            }) {
                Label(tr("Share my time", "Del min tid"), systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered)
        }
    }

    private func repeatWorkoutSheet(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ATHLTHTrainTogetherSurface {
                        Text(workout.title).font(.title2.weight(.semibold))
                        Label(name(draft.partnerID), systemImage: "person.2.fill")
                            .font(.subheadline).foregroundStyle(accent)
                        Text(tr("Reuse the shared recipe, route and meeting point. Each occurrence is a new invitation and requires its own acceptance.",
                                "Gjenbruk øktinnhold, rute og møtested. Hver økt får en egen invitasjon som må godtas."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ATHLTHTrainTogetherSurface {
                        DatePicker(tr("First workout", "Første økt"), selection: $repeatStart,
                                   in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .disabled(!repeatDrafts.isEmpty || repeatSending)
                        Picker(tr("Repeat weekly", "Gjenta ukentlig"), selection: $repeatWeeks) {
                            Text(tr("One workout", "Én økt")).tag(1)
                            Text(tr("2 weeks", "2 uker")).tag(2)
                            Text(tr("4 weeks", "4 uker")).tag(4)
                            Text(tr("8 weeks", "8 uker")).tag(8)
                        }.disabled(!repeatDrafts.isEmpty || repeatSending)
                        ForEach(repeatDrafts.isEmpty ? Self.repeatDates(start: repeatStart, count: repeatWeeks) : repeatDrafts.compactMap(\.scheduledStart), id: \.self) { date in
                            Label(date.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                                .font(.subheadline)
                        }
                        Text(tr("Pace negotiations and check-ins start fresh each time.", "Tempoforslag, godkjenninger og innsjekking starter på nytt for hver økt."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !repeatDrafts.isEmpty {
                        Text("\(repeatSentCount)/\(repeatDrafts.count) " + tr("invitations sent", "invitasjoner sendt"))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(accent)
                    }
                    if let repeatError { Text(repeatError).font(.caption).foregroundStyle(.red) }
                    Button {
                        Task { await sendRepeatWorkouts(workout, draft: draft) }
                    } label: {
                        HStack {
                            if repeatSending { ProgressView().tint(.white) }
                            Text(repeatDrafts.isEmpty ? tr("Create and send invitations", "Opprett og send invitasjoner")
                                 : tr("Continue sending", "Fortsett å sende"))
                        }.frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.borderedProminent).tint(accent)
                    .disabled(repeatSending || (repeatDrafts.isEmpty && repeatStart <= Date()))
                }.padding(16)
            }
            .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Train together again", "Tren sammen igjen"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { showingRepeatWorkout = false }
                        .disabled(repeatSending)
                }
            }
        }.interactiveDismissDisabled(repeatSending)
    }

    static func repeatDates(start: Date, count: Int, calendar: Calendar = .current) -> [Date] {
        (0..<min(max(count, 1), 8)).compactMap {
            calendar.date(byAdding: .weekOfYear, value: $0, to: start)
        }
    }

    @MainActor private func sendRepeatWorkouts(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) async {
        let owner = session.profile.userID
        guard !repeatSending, session.signedIn, owner == draft.ownerID,
              matchingSession?.resolvedWorkoutPhase == .completed,
              SupabaseEnvironment.client.auth.currentUser?.id == owner,
              social.trainingPartners.contains(where: { $0.userID == draft.partnerID }),
              workout.trainTogetherMode != nil else { return }
        if repeatDrafts.isEmpty {
            guard repeatStart > Date() else { return }
            repeatDrafts = Self.repeatDates(start: repeatStart, count: repeatWeeks).map { date in
                var copy = session.independentScheduledWorkout(from: workout, on: date)
                copy.trainTogetherMode = workout.trainTogetherMode
                copy.invitedPartnerID = draft.partnerID
                copy.allowInviteeExercises = workout.allowInviteeExercises
                copy.sharedRules = workout.sharedRules
                copy.meetingPoint = workout.meetingPoint
                return copy
            }
            repeatSentCount = 0
        }
        repeatSending = true
        repeatError = nil
        defer { repeatSending = false }
        do {
            let conversation = try await messaging.openConversation(with: draft.partnerID)
            while repeatSentCount < repeatDrafts.count {
                try Task.checkCancellation()
                guard session.signedIn, session.profile.userID == owner,
                      SupabaseEnvironment.client.auth.currentUser?.id == owner else { throw CancellationError() }
                let copy = repeatDrafts[repeatSentCount]
                // Keep a stable source ID across a retry. The draft RPC is idempotent.
                let creator = TrainTogetherLiveDraftStore()
                try await creator.create(workout: copy, partnerID: draft.partnerID,
                    isCollaborative: draft.isCollaborative, isPhysical: draft.isPhysical)
                let attachment = try MessageShareDraft(kind: .workout, title: copy.title,
                    subtitle: tr("Invitation to train", "Invitasjon til økt"),
                    snapshot: TrainTogetherLiveDraftStore.invitationSnapshot(copy),
                    sourceObjectID: copy.id, sourceOwnerID: owner, shareVersion: 2,
                    requiresMutualFollow: true)
                // A previous send may have succeeded even if the view lost
                // its response. Reconcile the exact source before retrying.
                await messaging.refreshConversation(conversation)
                let alreadySent = messaging.messages(in: conversation).contains {
                    $0.senderID == owner && $0.recipientID == draft.partnerID &&
                    $0.sourceObjectID == copy.id && $0.shareVersion == 2 && $0.deletedAt == nil
                }
                if !alreadySent {
                    guard await messaging.send(to: draft.partnerID, conversationID: conversation,
                        body: tr("Workout invitation: ", "Treningsinvitasjon: ") + copy.title,
                        attachment: attachment) else {
                        repeatError = messaging.errorMessage ?? tr("Could not send the invitation. Retry to continue.", "Kunne ikke sende invitasjonen. Prøv igjen for å fortsette.")
                        return
                    }
                }
                guard session.signedIn, session.profile.userID == owner else { throw CancellationError() }
                session.addStandalonePlannedSession(copy)
                repeatSentCount += 1
            }
            repeatDrafts = []
            repeatSentCount = 0
            showingRepeatWorkout = false
        } catch is CancellationError {
            return
        } catch { repeatError = error.localizedDescription }
    }

    private struct RoomFinalResult: Decodable, Equatable {
        let userID: UUID
        let durationSeconds: Double
        let distanceMeters: Double?
        let exerciseCount: Int?
        enum CodingKeys: String, CodingKey {
            case userID = "user_id"
            case durationSeconds = "duration_seconds"
            case distanceMeters = "distance_meters"
            case exerciseCount = "exercise_count"
        }
    }

    private struct RoomPresence: Decodable, Equatable {
        let userID: UUID
        let status: String
        let updatedAt: Date
        enum CodingKeys: String, CodingKey { case status; case userID = "user_id"; case updatedAt = "updated_at" }
    }
    private struct RoomRevision: Decodable, Identifiable, Equatable {
        let revision: Int
        let actorID: UUID
        let changedFields: [String]
        let createdAt: Date
        var id: Int { revision }
        enum CodingKeys: String, CodingKey {
            case revision; case actorID = "actor_id"; case changedFields = "changed_fields"; case createdAt = "created_at"
        }
    }
    private struct PresenceParameters: Encodable {
        let p_source: UUID
        let p_status: String
    }

    @MainActor private func updateRoomPresence(_ status: String) async {
        guard live.draft != nil, !live.isWithdrawn(sourceWorkoutID) else { return }
        do {
            try await SupabaseEnvironment.client.rpc("set_workout_room_presence",
                params: PresenceParameters(p_source: sourceWorkoutID, p_status: status)).execute()
        } catch { if !Task.isCancelled { roomDataError = tr("Room status unavailable.", "Romstatus er ikke tilgjengelig.") } }
    }

    private var hasCompleteRecap: Bool {
        guard session.signedIn, let room = matchingSession, room.resolvedWorkoutPhase == .completed,
              let draft = live.draft, [draft.ownerID, draft.partnerID].contains(session.profile.userID),
              finalResultsSessionID == room.id, finalResults.count == 2,
              Set(finalResults.map(\.userID)) == Set([draft.ownerID, draft.partnerID]) else { return false }
        let people = social.activeWorkoutParticipants + social.workoutParticipants
        return [draft.ownerID, draft.partnerID].allSatisfy { id in
            people.contains { $0.sessionID == room.id && $0.userID == id && $0.workoutFinishedAt != nil }
        }
    }

    @MainActor private func refreshRoomData() async {
        let owner = session.profile.userID
        guard session.signedIn,
              SupabaseEnvironment.client.auth.currentUser?.id == owner else { return }
        if refreshingRoomData {
            roomRefreshQueued = true
            return
        }
        refreshingRoomData = true
        defer {
            refreshingRoomData = false
            if roomRefreshQueued {
                roomRefreshQueued = false
                if session.signedIn && session.profile.userID == owner && scenePhase == .active {
                    Task { await refreshRoomData() }
                }
            }
        }
        let trace = ATHLTHPerformance.begin("LobbyRoomRefresh")
        defer { ATHLTHPerformance.end("LobbyRoomRefresh", id: trace) }
        do {
            let client = SupabaseEnvironment.client
            let updatedPresence: [RoomPresence]?
            if selectedTab == .overview || selectedTab == .approvals {
                updatedPresence = try await client.from("social_workout_room_presence").select()
                    .eq("source_workout_id", value: sourceWorkoutID).execute().value
            } else {
                updatedPresence = nil
            }
            let updatedHistory: [RoomRevision]?
            if selectedTab == .history || ((selectedTab == .overview || selectedTab == .approvals) &&
                (live.draft?.revision ?? 1) > 1 && history.first?.revision != live.draft?.revision) {
                updatedHistory = try? await client.from("social_workout_room_history").select()
                    .eq("source_workout_id", value: sourceWorkoutID).order("revision", ascending: false).limit(100).execute().value
            } else {
                updatedHistory = nil
            }
            guard !Task.isCancelled, session.signedIn, session.profile.userID == owner,
                  client.auth.currentUser?.id == owner else { return }
            // Freshness timestamps remain part of the equality check.
            if let updatedPresence {
                let orderedPresence = updatedPresence.sorted { $0.userID.uuidString < $1.userID.uuidString }
                if presence != orderedPresence { presence = orderedPresence }
            }
            if let updatedHistory, history != updatedHistory { history = updatedHistory }
            if [.overview, .recap].contains(selectedTab), matchingSession?.resolvedWorkoutPhase == .completed,
               let sessionID = matchingSession?.id {
                // A failed read is not an authoritative empty result.
                // Keep the previous recap for the same session and show
                // the existing retry/error state instead.
                let results: [RoomFinalResult] = try await client.from("social_workout_final_results")
                    .select("user_id,duration_seconds,distance_meters,exercise_count")
                    .eq("session_id", value: sessionID).execute().value
                guard !Task.isCancelled, session.signedIn, session.profile.userID == owner,
                      client.auth.currentUser?.id == owner, matchingSession?.id == sessionID else { return }
                let orderedResults = results.filter { result in
                    (0...864000).contains(result.durationSeconds) &&
                    (result.distanceMeters.map { $0.isFinite && $0 >= 0 } ?? true) &&
                    (result.exerciseCount.map { $0 >= 0 } ?? true)
                }.sorted { $0.userID.uuidString < $1.userID.uuidString }
                if finalResults != orderedResults { finalResults = orderedResults }
                if finalResultsSessionID != sessionID { finalResultsSessionID = sessionID }
            }
            if selectedTab != .chat, !isRoomCancelled,
               let unread = await TrainTogetherRoomUnread.load(sourceID: sourceWorkoutID, viewer: owner),
               session.profile.userID == owner, selectedTab != .chat {
                unreadRoomMessages = unread.count
                latestUnreadRoomText = unread.latest
            }
            if roomDataError != nil { roomDataError = nil }
            if let sessionID = matchingSession?.id {
                try await social.refreshWorkoutLobby(sessionID: sessionID, promoteToActive: false)
                if [.overview, .recap].contains(selectedTab) && matchingSession?.resolvedWorkoutPhase == .completed && !hasCompleteRecap {
                    await lobbyCompanion.refresh(sessionID: sessionID, includeChat: false)
                }
            } else {
                try await social.refreshWorkoutLobbyDiscovery()
            }
        } catch {
            guard !Task.isCancelled, session.signedIn, session.profile.userID == owner,
                  SupabaseEnvironment.client.auth.currentUser?.id == owner else { return }
            roomDataError = tr("Could not update room information.", "Kunne ikke oppdatere rominformasjonen.")
        }
    }

    private func infoPill(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(accent)
            .frame(maxWidth: .infinity, minHeight: 35)
            .background(ATHLTHTrainTogetherDesign.accentSoft, in: Capsule())
    }

    @ViewBuilder private func revisionNotice(_ draft: TrainTogetherLiveDraft) -> some View {
        let approved = draft.ownerID == session.profile.userID ? draft.ownerApproved : draft.partnerApproved
        let approvedRevision = (draft.ownerID == session.profile.userID ? draft.ownerApprovedRevision : draft.partnerApprovedRevision) ?? 1
        let changes = history.filter { $0.revision > approvedRevision && $0.revision <= draft.revision }
        if !approved && !changes.isEmpty {
            let fields = Array(Set(changes.flatMap(\.changedFields).map(fieldTitle))).sorted()
            Label(tr("Updated: ", "Endret: ") + fields.joined(separator: " · "), systemImage: "asterisk")
                .font(.caption).foregroundStyle(.secondary)
            if changes.contains(where: { $0.changedFields.contains("workoutBlocks") }),
               currentRecipeReview?.changes(from: reviewedRecipe).indices.isEmpty != false {
                Text(tr("Previous exercise version unavailable. Review the updated recipe.",
                        "Tidligere øvelsesversjon er ikke tilgjengelig. Se over oppdatert øktinnhold."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func workoutContent(_ workout: PlannedSession, draft: TrainTogetherLiveDraft, showsActions: Bool = true) -> some View {
        let changes = recipeChanges(workout, draft: draft)
        return ATHLTHLobbyExerciseCard(workout: workout, routes: lobbyPreviewRoutes, revision: draft.revision,
            changedStepIndices: changes.indices, removedStepCount: changes.removed) {
            if canEdit && showsActions {
                Button {
                    editor = EditorSelection(workout: workout, revision: draft.revision,
                                             partnerName: name(otherID(draft)))
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.pencil")
                            .font(.title3.weight(.medium))
                            .frame(width: 38, height: 38)
                            .background(ATHLTHTrainTogetherDesign.surface, in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(draft.bothApproved ? tr("Revise approved workout", "Endre godkjent økt")
                                 : tr("Add or edit exercises", "Legg til eller endre øvelser"))
                                .font(.subheadline.weight(.semibold))
                            Text(tr("Exercises, order and workout details", "Øvelser, rekkefølge og øktdetaljer"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(accent)
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)
                .disabled(live.isWorking)
                .accessibilityIdentifier("athlth-shared-room-edit")
                Button {
                    editor = EditorSelection(workout: workout, revision: draft.revision,
                                             partnerName: name(otherID(draft)), opensCoach: true)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.title3.weight(.medium))
                            .frame(width: 38, height: 38)
                            .background(ATHLTHTrainTogetherDesign.surface, in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Plan together with Coach", "Planlegg sammen med Coach"))
                                .font(.subheadline.weight(.semibold))
                            Text(tr("Common level, equipment and time", "Felles nivå, utstyr og tid"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(accent)
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 13))
                }.buttonStyle(.plain).disabled(live.isWorking)
                    .accessibilityIdentifier("athlth-shared-room-coach")
            }
        }
    }

    private func scheduleCard(_ workout: PlannedSession, draft: TrainTogetherLiveDraft) -> some View {
        let mayNegotiate = matchingSession == nil && draft.cancelledAt == nil &&
            (draft.ownerID == session.profile.userID || draft.partnerID == session.profile.userID)
        return ATHLTHTrainTogetherSurface {
            Label("Dato og klokkeslett", systemImage: "calendar").font(.headline)
            if let start = workout.scheduledStart {
                Text(start.formatted(date: .complete, time: .shortened))
                    .font(.subheadline.weight(.semibold))
            } else {
                Text("Tidspunkt ikke avtalt").font(.subheadline)
            }
            if let proposed = draft.proposedDate, let proposer = draft.proposedStartBy {
                Divider()
                Label("Nytt datoforslag", systemImage: "calendar.badge.clock")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                Text(proposed.formatted(date: .complete, time: .shortened))
                    .font(.headline)
                Text(proposer == session.profile.userID
                    ? ATHLTHLocalization.choose(english: "Waiting for a reply from ", norwegian: "Venter på svar fra ") + name(otherID(draft))
                    : name(proposer) + ATHLTHLocalization.choose(english: " suggests a new time.", norwegian: " foreslår et nytt tidspunkt."))
                    .font(.caption).foregroundStyle(.secondary)
                if mayNegotiate && proposer != session.profile.userID {
                    Button {
                        Task { _ = await live.negotiateStart(nil, accept: true, basedOn: draft.revision) }
                    } label: {
                        Label("Godta ny dato", systemImage: "checkmark.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent).tint(accent)
                    .disabled(live.isWorking || proposed <= Date())
                }
            }
            if mayNegotiate {
                if let revision = dateProposalRevision {
                    DatePicker("Ny dato", selection: $dateProposal, in: Date()...,
                               displayedComponents: [.date, .hourAndMinute])
                    HStack {
                        Button("Avbryt") { dateProposalRevision = nil }
                            .buttonStyle(.bordered)
                        Spacer()
                        Button("Send forslag") {
                            Task {
                                if await live.negotiateStart(dateProposal, accept: false, basedOn: revision) {
                                    dateProposalRevision = nil
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent).tint(accent)
                        .disabled(live.isWorking || dateProposal <= Date() || revision != draft.revision)
                    }
                    if revision != draft.revision {
                        Text("Økten er endret. Lukk og åpne datovalget på nytt.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        dateProposal = max(draft.proposedDate ?? workout.scheduledStart ?? Date(),
                                           Date().addingTimeInterval(3600))
                        dateProposalRevision = draft.revision
                    } label: {
                        Label(draft.proposedDate == nil ? ATHLTHLocalization.choose(english: "Suggest a new date", norwegian: "Foreslå ny dato") : ATHLTHLocalization.choose(english: "Suggest another date", norwegian: "Foreslå en annen dato"),
                              systemImage: "calendar.badge.plus")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered).tint(accent)
                    .disabled(live.isWorking)
                }
            }
        }
    }

    private func canAcceptTogether(_ draft: TrainTogetherLiveDraft, proposal: ATHLTHLobbyPaceProposal) -> Bool {
        let me = session.profile.userID
        guard draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID),
              me == draft.ownerID || me == draft.partnerID,
              !hasEnteredWorkoutExecution,
              matchingSession?.resolvedWorkoutPhase != .completed,
              paceMode == "shared", paceLoaded, proposal.needsResponse(from: me) else { return false }
        if draft.proposedStart != nil {
            return matchingSession == nil && draft.proposedStartBy != me &&
                draft.proposedDate.map { $0 > Date() } == true
        }
        return !(isOwner ? draft.ownerApproved : draft.partnerApproved)
    }

    /// Existing revision-checked RPCs remain authoritative. A partial failure
    /// must not claim that every proposal was accepted. A date edit creates
    /// a new workout revision and must be reviewed independently.
    @MainActor private func acceptDisplayedProposals(_ displayed: TrainTogetherLiveDraft,
                                                       proposal: ATHLTHLobbyPaceProposal) async {
        guard !acceptingAll, !live.isWorking, !paceSaving,
              live.draft?.revision == displayed.revision,
              paceProposal?.revision == proposal.revision,
              canAcceptTogether(displayed, proposal: proposal) else { return }
        acceptingAll = true
        defer { acceptingAll = false }
        let acceptedPace = await submitPaceProposal(action: "accept", seconds: proposal.secondsPerKm,
                                                     expectedRevision: proposal.revision)
        guard acceptedPace else { return }
        guard !Task.isCancelled, live.draft?.revision == displayed.revision else {
            roomDataError = tr("Pace accepted. Review the updated workout.", "Tempoet er godtatt. Sjekk den oppdaterte økten.")
            return
        }
        if displayed.proposedStart != nil {
            if await live.negotiateStart(nil, accept: true, basedOn: displayed.revision) {
                roomDataError = tr("Pace and date accepted. Review the new workout revision.",
                                   "Tempo og dato er godtatt. Se over den nye øktversjonen.")
            } else {
                roomDataError = tr("Pace accepted, but the date was not saved.", "Tempoet er godtatt, men datoen ble ikke lagret.")
            }
        } else {
            await live.approve(basedOn: displayed.revision)
            if let updated = live.draft,
               updated.revision == displayed.revision,
               isOwner ? updated.ownerApproved : updated.partnerApproved {
                roomDataError = nil
            } else {
                roomDataError = tr("Pace accepted. Check workout approval.", "Tempoet er godtatt. Kontroller godkjenningen av økten.")
            }
        }
    }

    private func approvalSummary(_ draft: TrainTogetherLiveDraft, workout: PlannedSession) -> ATHLTHLobbyApprovalSummary {
        ATHLTHLobbyApprovalSummary(
            workoutApproved: draft.bothApproved,
            dateResolved: draft.proposedStart == nil,
            needsPaceResponse: workout.kind == .running && (paceMode == "shared" || paceMode == "hidden"),
            paceResolved: paceLoaded && paceGate.permitsCoordinatedStart
        )
    }

    private func approvalCard(_ draft: TrainTogetherLiveDraft) -> some View {
        let mineApproved = isOwner ? draft.ownerApproved : draft.partnerApproved
        return ATHLTHTrainTogetherSurface {
            HStack {
                Text(tr("Approve workout", "Godkjenn økten")).font(.headline)
                Spacer()
                Text("\((draft.ownerApproved ? 1 : 0) + (draft.partnerApproved ? 1 : 0))/2")
                    .font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(accent)
            }
            approvalRow(draft.ownerID, approved: draft.ownerApproved)
            Divider()
            approvalRow(draft.partnerID, approved: draft.partnerApproved)
            if draft.proposedStart != nil {
                Label(tr("Resolve the proposed date before approving the workout.", "Avklar datoforslaget før dere godkjenner økten."), systemImage: "calendar.badge.clock")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if draft.bothApproved && !paceGate.permitsCoordinatedStart {
                Label(paceGate.detail ?? tr("Checking pace choices…", "Kontrollerer tempovalg…"),
                      systemImage: "clock")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if draft.bothApproved && hasEnteredWorkoutExecution {
                Label(tr("Both have approved the workout.", "Begge har godkjent økten."), systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(accent)
                if canJoinStartedWorkout {
                    Button { Task { await openGuestLobby() } } label: {
                        Label(tr("Join ongoing workout", "Bli med på pågående økt"), systemImage: "play.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent).tint(accent).disabled(joiningGuestLobby)
                }
            } else if draft.bothApproved {
                Label(tr("Both have approved. Ready lobby can be opened.",
                         "Begge har godkjent. Klar-lobbyen kan åpnes."),
                      systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(accent)
                if openedFromReady {
                    Text(tr("Return to start when you are ready.", "Gå tilbake til oppstart når du er klar."))
                        .font(.caption).foregroundStyle(.secondary)
                } else if isOwner {
                    Button {
                        if let onOpenReady { onOpenReady() }
                        else { Task { await openOwnerReady() } }
                    } label: {
                        Label(tr("Open Ready lobby", "Åpne Klar-lobby"), systemImage: "person.2.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent).tint(accent)
                    .disabled(live.isWorking || (openingReady && !isWaitingInOwnLobby) || matchingSession?.coordinatedStartAt != nil || matchingSession?.resolvedWorkoutPhase == .completed)
                } else if !isOwner, matchingInvite != nil {
                    Button { Task { await openGuestLobby() } } label: {
                        Label(tr("Join Ready lobby", "Gå til Klar-lobby"), systemImage: "person.2.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent).tint(accent)
                } else {
                    Text(tr("Waiting for the host to open Ready.", "Venter på at arrangøren åpner Klar."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Button { Task { await live.approve(basedOn: draft.revision) } } label: {
                    Label(mineApproved ? tr("Waiting for ", "Venter på ") + name(otherID(draft))
                          : tr("Approve this workout", "Godkjenn denne økten"),
                          systemImage: mineApproved ? "clock" : "checkmark.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(mineApproved ? accent : .white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(mineApproved ? ATHLTHTrainTogetherDesign.accentSoft : accent,
                                    in: RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)
                .disabled(mineApproved || live.isWorking || otherIsEditing || (!isOwner && (!partnerAccepted(draft) || invitationStatusError != nil)))
            }
            Text(tr("Editing resets both approvals.", "Endringer nullstiller begge godkjenningene."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @MainActor private func openGuestLobby() async {
        guard !openedFromReady, !joiningGuestLobby, !isOwner, let draft = live.draft,
              draft.cancelledAt == nil, !live.isWithdrawn(sourceWorkoutID),
              session.profile.userID == draft.partnerID,
              partnerAccepted(draft), let invite = matchingInvite,
              invite.participant.state != .declined,
              invite.participant.workoutStartedAt == nil, invite.participant.workoutFinishedAt == nil,
              invite.participant.launchFailedAt == nil, matchingSession?.status == .active,
              social.recordingWorkoutSessionID == nil, social.currentJoinedWorkoutSessionID == nil else { return }
        if !draft.partnerApproved {
            selectedTab = .approvals
            roomDataError = tr("Approve the exact workout before joining.", "Godkjenn den avtalte økten før du blir med.")
            return
        }
        joiningGuestLobby = true
        defer { joiningGuestLobby = false }
        let user = session.profile.userID
        if invite.participant.state == .invited {
            guard await social.acceptWorkoutInvite(invite) else {
                roomDataError = social.errorMessage ?? tr("Could not join the workout.", "Kunne ikke bli med på økten.")
                return
            }
        }
        guard !Task.isCancelled, session.signedIn, session.profile.userID == user,
              live.draft?.revision == draft.revision, live.draft?.partnerApproved == true,
              !live.isWithdrawn(sourceWorkoutID), social.recordingWorkoutSessionID == nil,
              social.currentJoinedWorkoutSessionID == nil,
              let accepted = social.workoutInvites.first(where: {
                  $0.id == invite.id && $0.participant.state == .accepted &&
                  $0.session.status == .active && $0.participant.workoutStartedAt == nil &&
                  $0.participant.workoutFinishedAt == nil && $0.participant.launchFailedAt == nil
              }) else {
            roomDataError = tr("The start room is unavailable. Refresh and try again.", "Oppstarten er ikke tilgjengelig. Oppdater og prøv igjen.")
            return
        }
        guestLobbyInvite = accepted
    }

    @MainActor private func openOwnerReady(allowPendingPartner: Bool = false, confirmedRevision: Int? = nil) async {
        guard !openedFromReady, isOwner else { return }
        if let current = social.coordinatedLobbySessionID {
            if current == matchingSession?.id { social.hostLobbyInRoom(sourceWorkoutID) }
            else { roomDataError = tr("Another workout lobby is active.", "En annen øktlobby er aktiv.") }
            return
        }
        guard !openingReady, !convertingToSolo, !cancellingLobby else { return }
        openingReady = true
        defer { openingReady = false }
        await live.refresh(sourceWorkoutID)
        await refreshPace()
        guard paceGate.permitsCoordinatedStart else {
            roomDataError = paceGate.detail
            return
        }
        if allowPendingPartner {
            guard let current = live.draft, current.revision == confirmedRevision else {
                roomDataError = tr("The workout changed. Review it before starting.", "Økten er endret. Se over den før du starter.")
                return
            }
            if !current.ownerApproved { await live.approve(basedOn: current.revision) }
            guard live.draft?.revision == confirmedRevision else {
                roomDataError = tr("The workout changed. Review it before starting.", "Økten er endret. Se over den før du starter.")
                return
            }
        }
        guard let draft = live.draft, draft.ownerApproved,
              (draft.bothApproved || allowPendingPartner), draft.cancelledAt == nil,
              draft.proposedStart == nil, live.errorMessage == nil, isOwner,
              var approved = live.workout,
              let local = session.standalonePlannedSessions.first(where: {
                  $0.id == sourceWorkoutID && $0.cancelledAt == nil && !$0.isExplicitRestDay
              }), session.recordedTimes(for: sourceWorkoutID)?.endedAt == nil,
              let friend = social.trainingPartners.first(where: { $0.userID == draft.partnerID }),
              social.coordinatedLobbySessionID == nil else {
            roomDataError = tr("The approved workout or training partner is unavailable.", "Godkjent økt eller treningspartner er ikke tilgjengelig.")
            return
        }
        approved.gearIDs = local.gearIDs
        approved.spotifyPlaylist = local.spotifyPlaylist
        approved.spotifyAutoplayOnStart = local.spotifyAutoplayOnStart
        approved.spotifyIntervalTrack = nil
        social.hostLobbyInRoom(sourceWorkoutID)
        let started = await social.beginWorkoutWithFriends(
            title: approved.title, kind: approved.kind, friends: [friend],
            creatorName: session.profile.displayName, creatorUsername: session.profile.username,
            invitePayload: SocialWorkoutInvitePayload(workout: approved,
                route: lobbyRoute(approved.routeID),
                participationMode: draft.isPhysical ? .physical : .remote,
                maxParticipants: 2, startIndependently: allowPendingPartner),
            creatorCaptureDevice: .iPhone
        )
        guard started, let joinedID = social.currentJoinedWorkoutSessionID else {
            social.leaveRoomLobby(sourceWorkoutID)
            if let error = social.errorMessage { roomDataError = error }
            return
        }
        social.requestSharedRoomLaunch(workoutID: sourceWorkoutID, sessionID: joinedID,
                                       device: social.proposedCreatorCaptureDevice(for: joinedID))
        dismiss()
    }

    private func approvalRow(_ id: UUID, approved: Bool) -> some View {
        HStack(spacing: 10) {
            if let profile = social.profile(for: id) {
                SocialAvatar(profile: profile, size: 36)
            } else {
                Text(String(name(id).prefix(1)).uppercased())
                    .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                    .frame(width: 36, height: 36)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(name(id)).font(.subheadline.weight(.medium)).foregroundStyle(ink)
                Text(approved ? tr("Approved", "Godkjent") : tr("Pending", "Ikke godkjent"))
                    .font(.caption).foregroundStyle(approved ? accent : .secondary)
            }
            Spacer(minLength: 4)
            Image(systemName: approved ? "checkmark.circle.fill" : "circle.dotted")
                .foregroundStyle(approved ? accent : .secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func sharedEditor(_ selection: EditorSelection) -> some View {
        let source = selection.workout
        return WorkoutTemplateBuilderView(
            initialTitle: source.title,
            initialBlocks: ATHLTHUnifiedWorkout.editorBlocks(from: source).map { block in
                guard let indoor = source.trainTogetherIndoor else { return block }
                return ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock(
                    block, environment: indoor ? .indoor : .outdoor)
            },
            initialRouteID: source.trainTogetherIndoor == true ? nil : source.routeID,
            initialQuickAdd: selection.opensCoach ? "coach" : nil,
            initialDurationOverrideMinutes: source.durationMinutes,
            initialExtras: ATHLTHWorkoutPlannerExtras(
                gearIDs: source.gearIDs,
                spotifyPlaylist: source.spotifyPlaylist,
                spotifyAutoplayOnStart: source.spotifyAutoplayOnStart,
                spotifyIntervalTrack: source.spotifyIntervalTrack,
                audioCoachConfiguration: source.audioCoachConfiguration,
                routeAlertConfiguration: source.routeAlertConfiguration,
                ghostTargetDurationSeconds: source.ghostTargetDurationSeconds,
                ghostUpdates: source.ghostUpdates,
                intervalGhostConfiguration: source.resolvedWorkoutBlocks.first?.intervalGhostConfiguration
            ),
            draftContext: "train-together-\(source.id.uuidString)-revision-\(selection.revision)",
            plannedDate: source.scheduledStart,
            initialActivity: nil,
            collaborationPartnerName: selection.partnerName,
            collaborationPartnerID: live.draft.map { otherID($0) },
            collaborationPartnerProfile: live.draft.flatMap { draft in
                let id = otherID(draft)
                return social.isMarketplaceCreatorBlocked(id) ? nil : (social.profile(for: id) ?? social.resolvedQuickTrainPartners([id]).first)
            },
            collaborationWorkoutID: source.id,
            collaborationInviteSent: true,
            saveButtonTitle: tr("Save shared workout", "Lagre fellesøkt"),
            usesDirectTrainTogetherSetup: source.trainTogetherIndoor != nil,
            onSaveSharedRevision: { edited in
                guard canEdit else { return tr("Editing is no longer available.", "Redigering er ikke lenger tilgjengelig.") }
                let revision = TrainTogetherLiveDraftStore.mergingEditorRecipe(edited, into: source)
                let saved = await live.save(revision, basedOn: selection.revision)
                return saved ? nil : (live.errorMessage ?? tr("Could not save the workout.", "Kunne ikke lagre økten."))
            },
            initialRunEnvironment: source.trainTogetherIndoor.map { $0 ? .indoor : .outdoor }
        )
    }
}

/// Separate chat per source workout. No ordinary direct messages or other
/// rooms are queried. RLS enforces membership, blocking and cancellation.
private struct TrainTogetherRoomMessage: Identifiable, Codable, Equatable {
    let id: UUID
    let sourceWorkoutID: UUID
    let senderID: UUID
    let body: String
    let createdAt: Date
    enum CodingKeys: String, CodingKey {
        case id, body
        case sourceWorkoutID = "source_workout_id"
        case senderID = "sender_id"
        case createdAt = "created_at"
    }
}

/// Unread texts from the partner in the workout chat, for the chat rows.
/// After a shared workout: the way from the finish screen to the comparison.
struct ATHLTHSharedWorkoutComparisonCard: View {
    @EnvironmentObject private var social: SocialStore
    let workoutID: UUID
    let startedAt: Date
    @State private var sourceID: UUID?
    @State private var showing = false

    private var room: SocialWorkoutSessionRecord? {
        social.sharedWorkoutSession(forRecorded: workoutID, startedAt: startedAt)
    }

    private var partnerName: String? {
        guard let room else { return nil }
        return social.workoutParticipants.first {
            $0.sessionID == room.id && $0.userID != social.currentUserID &&
            $0.state != .declined
        }?.displayNameSnapshot
    }

    var body: some View {
        // Loading needs a view on screen, and a workout alone needs no space.
        if room != nil { content }
    }

    private var content: some View {
        VStack(spacing: 10) {
            if let sourceID, let partnerName {
                Button { showing = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.bar.fill").font(.title3)
                            .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ATHLTHLocalization.choose(english: "Compare with \(partnerName)",
                                                           norwegian: "Sammenlign med \(partnerName)"))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                            Text(ATHLTHLocalization.choose(english: "Both results side by side.",
                                                           norwegian: "Begge resultatene side om side."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 16))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-review-compare-shared")
                .sheet(isPresented: $showing) {
                    NavigationStack {
                        TrainTogetherLiveDraftRoomView(sourceWorkoutID: sourceID,
                            initiallyShowsRecap: true, showsClose: true)
                    }
                }
                if let room, let user = social.currentUserID {
                    TrainTogetherSummarySharing(sessionID: room.id, sourceID: sourceID, userID: user,
                        partnerName: partnerName,
                        matches: { $0.id == workoutID || $0.healthMetrics.healthKitWorkoutUUID == workoutID },
                        showsComparison: false)
                }
            }
        }
        .task(id: room?.id) {
            sourceID = nil
            // Only two-person shared rooms have a comparison to open.
            guard let source = room?.invitePayload?.workout.id else { return }
            let draft = TrainTogetherLiveDraftStore()
            await draft.refresh(source)
            guard !Task.isCancelled, draft.draft != nil, !draft.isWithdrawn(source) else { return }
            sourceID = source
        }
    }
}

enum TrainTogetherRoomUnread {
    @MainActor static func load(sourceID: UUID, viewer: UUID) async -> (count: Int, latest: String?)? {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == viewer else { return nil }
        let cursor = ATHLTHLobbyReadCursor.lastRead(room: sourceID, viewer: viewer, competition: false)
        guard let rows: [TrainTogetherRoomMessage] = try? await client.from("social_workout_room_messages")
            .select("id,source_workout_id,sender_id,body,created_at")
            .eq("source_workout_id", value: sourceID)
            .neq("sender_id", value: viewer)
            .gt("created_at", value: ISO8601DateFormatter().string(from: cursor))
            .order("created_at", ascending: false).limit(100).execute().value,
            !Task.isCancelled, client.auth.currentUser?.id == viewer else { return nil }
        // Read the cursor again: the chat may have been opened meanwhile.
        let latestCursor = ATHLTHLobbyReadCursor.lastRead(room: sourceID, viewer: viewer, competition: false)
        let unread = rows.filter { $0.createdAt > latestCursor }
        return (unread.count, unread.first?.body)
    }

    @MainActor static func send(_ body: String, sourceID: UUID, viewer: UUID) async -> Bool {
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == viewer else { return false }
        do {
            try await client.from("social_workout_room_messages")
                .insert(TrainTogetherRoomMessageInsert(id: UUID(), sourceWorkoutID: sourceID,
                                                       senderID: viewer, body: body))
                .execute()
            return true
        } catch {
            return false
        }
    }
}

private struct TrainTogetherRoomMessageInsert: Encodable {
    let id: UUID
    let sourceWorkoutID: UUID
    let senderID: UUID
    let body: String
    enum CodingKeys: String, CodingKey {
        case id, body
        case sourceWorkoutID = "source_workout_id"
        case senderID = "sender_id"
    }
}

struct TrainTogetherRoomChat: View {
    @Environment(\.scenePhase) private var scenePhase
    let sourceID: UUID
    let userID: UUID
    let partnerName: String
    let canSend: Bool
    var onRead: (() -> Void)? = nil
    @State private var messages: [TrainTogetherRoomMessage] = []
    @State private var input = ""
    @State private var sending = false
    @State private var loading = false
    @State private var pendingRefresh = false
    @State private var error: String?
    @State private var limit = 50
    private let client = SupabaseEnvironment.client
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ATHLTHTrainTogetherSurface {
            HStack {
                Label(tr("Workout chat", "Øktchat"), systemImage: "bubble.left.and.bubble.right")
                    .font(.headline)
                Spacer()
                Label(tr("Private", "Privat"), systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(tr("Only you and your training partner can see this chat.",
                    "Bare du og treningspartneren din kan se denne chatten."))
                .font(.caption).foregroundStyle(.secondary)
            if messages.count >= limit {
                Button(tr("Load earlier messages", "Last inn tidligere meldinger")) {
                    limit += 50
                    Task { await refresh() }
                }
                .font(.caption.weight(.semibold))
            }
            if messages.isEmpty {
                Text(tr("No messages yet. Discuss the workout here.", "Ingen meldinger ennå. Avtal økten her."))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            }
            if !messages.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(messages) { message in
                                let mine = message.senderID == userID
                                HStack {
                                    if mine { Spacer(minLength: 36) }
                                    VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                                        Text(mine ? tr("You", "Du") : partnerName)
                                            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                        Text(message.body)
                                            .font(.subheadline)
                                            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                                            .padding(11)
                                            .background(mine ? ATHLTHTrainTogetherDesign.accentSoft : ATHLTHTrainTogetherDesign.surface,
                                                        in: RoundedRectangle(cornerRadius: 13))
                                        Text(message.createdAt.formatted(date: .omitted, time: .shortened))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    if !mine { Spacer(minLength: 36) }
                                }
                            }
                        }
                        Color.clear.frame(height: 1).id("room-chat-bottom")
                    }
                    .frame(maxHeight: 320)
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: messages.last?.id) { _, _ in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("room-chat-bottom", anchor: .bottom)
                        }
                    }
                }
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            if canSend {
                TrainTogetherQuickReplies(disabled: sending) { text in
                    Task { await sendNow(text) }
                }
                Menu {
                    Button(tr("I'm on my way", "Jeg er på vei")) { input = tr("I'm on my way.", "Jeg er på vei.") }
                    ForEach([5, 10, 15, 20], id: \.self) { minutes in
                        Button(tr("\(minutes) min late", "\(minutes) min forsinket")) {
                            input = tr("I'll be about \(minutes) minutes late.", "Jeg blir ca. \(minutes) minutter forsinket.")
                        }
                    }
                    Button(tr("I'm at the meeting point", "Jeg er på møtestedet")) {
                        input = tr("I'm at the meeting point.", "Jeg er på møtestedet.")
                    }
                } label: {
                    Label(tr("On the way or late", "På vei eller forsinket"), systemImage: "bolt.bubble")
                        .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                }.disabled(sending)
            }
            HStack(alignment: .bottom, spacing: 9) {
                TextField(tr("Write a message…", "Skriv en melding…"), text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(10)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                    .disabled(!canSend || sending)
                Button { Task { await send() } } label: {
                    Image(systemName: "arrow.up")
                        .font(.headline.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(ATHLTHTrainTogetherDesign.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend || sending || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || input.count > 2000)
                .accessibilityLabel(tr("Send message", "Send melding"))
            }
        }
        .accessibilityIdentifier("athlth-shared-room-chat")
        .task(id: scenePhase == .active ? sourceID : nil) {
            guard scenePhase == .active, client.auth.currentUser?.id == userID else { return }
            await refresh()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                guard client.auth.currentUser?.id == userID else { return }
                if ATHLTHNetworkAvailability.permitsNetworkAttempt { await refresh() }
            }
        }
        .task(id: scenePhase == .active ? sourceID : nil) {
            guard scenePhase == .active, client.auth.currentUser?.id == userID else { return }
            let channel = client.channel("train-together-chat-\(sourceID.uuidString.lowercased())")
            let changes = channel.postgresChange(AnyAction.self,
                schema: "public", table: "social_workout_room_messages")
            do { try await channel.subscribeWithError() } catch {
                await channel.unsubscribe()
                return
            }
            // Close the initial fetch/subscription gap without relying on the next poll.
            await refresh()
            for await _ in changes {
                guard !Task.isCancelled, client.auth.currentUser?.id == userID else { break }
                if scenePhase == .active { await refresh() }
            }
            await channel.unsubscribe()
        }
    }

    @MainActor private func refresh() async {
        guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
        if loading { pendingRefresh = true; return }
        loading = true
        defer {
            loading = false
            if pendingRefresh {
                pendingRefresh = false
                if !Task.isCancelled, client.auth.currentUser?.id == userID {
                    Task { await refresh() }
                }
            }
        }
        do {
            let rows: [TrainTogetherRoomMessage] = try await client
                .from("social_workout_room_messages").select()
                .eq("source_workout_id", value: sourceID)
                .order("created_at", ascending: false)
                .limit(limit).execute().value
            guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
            let updated = Array(rows.reversed())
            if messages != updated { messages = updated }
            if scenePhase == .active {
                ATHLTHLobbyReadCursor.markRead(room: sourceID, viewer: userID, competition: false,
                    through: updated.filter { $0.senderID != userID }.map(\.createdAt).max())
                onRead?()
            }
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }

    /// A tapped quick reply leaves whatever is being typed untouched.
    @MainActor private func sendNow(_ text: String) async {
        guard canSend, !sending else { return }
        sending = true
        error = nil
        defer { sending = false }
        if await TrainTogetherRoomUnread.send(text, sourceID: sourceID, viewer: userID) {
            await refresh()
        } else {
            error = tr("Could not send.", "Kunne ikke sende.")
        }
    }

    @MainActor private func send() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, !sending, !text.isEmpty, text.count <= 2000,
              client.auth.currentUser?.id == userID else { return }
        sending = true
        error = nil
        defer { sending = false }
        do {
            try await client.from("social_workout_room_messages")
                .insert(TrainTogetherRoomMessageInsert(id: UUID(), sourceWorkoutID: sourceID,
                                                       senderID: userID, body: text))
                .execute()
            guard !Task.isCancelled, client.auth.currentUser?.id == userID else { return }
            input = ""
            await refresh()
        } catch { self.error = error.localizedDescription }
    }
}


struct LobbyPaceGoal: Codable, Equatable {
        let sourceWorkoutID: UUID
        let userID: UUID
        let choice: String
        let secondsPerKm: Double?
        var ghostEnabled: Bool = false
        var visibility: String = "visible"
        enum CodingKeys: String, CodingKey {
            case sourceWorkoutID = "source_workout_id"
            case userID = "user_id"
            case choice
            case secondsPerKm = "seconds_per_km"
            case ghostEnabled = "ghost_enabled"
            case visibility
        }
        func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(sourceWorkoutID, forKey: .sourceWorkoutID)
            try values.encode(userID, forKey: .userID)
            try values.encode(choice, forKey: .choice)
            try values.encode(secondsPerKm, forKey: .secondsPerKm)
            try values.encode(ghostEnabled, forKey: .ghostEnabled)
            try values.encode(visibility, forKey: .visibility)
        }
    }
struct LobbyPaceOption: Codable {
    let sourceWorkoutID: UUID
    let mode: String
    enum CodingKeys: String, CodingKey {
        case sourceWorkoutID = "source_workout_id"
        case mode
    }
}


extension LobbyPaceGoal {
    /// Apply the authenticated athlete's own goal only to a local launch copy.
    /// Never publish this copy as a shared recipe or invitation attachment.
    @MainActor static func localLaunchWorkout(_ workout: PlannedSession, userID: UUID, routes: [TrainingRoute]) async -> PlannedSession {
        guard workout.kind == .running, workout.trainTogetherMode != nil || workout.sharedSourceSessionID != nil else { return workout }
        let source = workout.sharedSourceSessionID ?? workout.id
        let client = SupabaseEnvironment.client
        guard client.auth.currentUser?.id == userID else { return workout }
        do {
            let rows: [LobbyPaceGoal] = try await client.from("social_workout_lobby_pace_goals")
                .select().eq("source_workout_id", value: source).eq("user_id", value: userID).execute().value
            guard !Task.isCancelled, client.auth.currentUser?.id == userID, let goal = rows.first else { return workout }
            return applyingLocalGoal(goal, to: workout, routes: routes)
        } catch {
            return workout
        }
    }

    static func applyingLocalGoal(_ goal: LobbyPaceGoal, to workout: PlannedSession, routes: [TrainingRoute]) -> PlannedSession {
        var copy = workout
        copy.targetPaceSecondsPerKilometer = goal.secondsPerKm
        copy.ghostTargetDurationSeconds = nil
        copy.lobbyRouteFreeGhostEnabled = nil
        guard goal.ghostEnabled, let pace = goal.secondsPerKm, pace.isFinite,
              (60...3600).contains(pace), workout.kind == .running,
              RunEnvironment.forPlannedSession(workout) != .treadmill else { return copy }
        if let routeID = workout.routeID {
            if let route = routes.first(where: { $0.id == routeID || $0.sharedSourceRouteID == routeID }) {
                copy.ghostTargetDurationSeconds = ATHLTHGhostPaceTimeConversion.targetDuration(
                    paceText: ATHLTHLobbyGoalLine.pace(pace), distanceKilometers: route.distanceKilometers)
            }
        } else {
            copy.lobbyRouteFreeGhostEnabled = true
        }
        return copy
    }

}


extension ATHLTHLobbyPaceGate {
    private struct Parameters: Encodable {
        let p_source_id: UUID
    }

    @MainActor static func load(_ sourceWorkoutID: UUID) async throws -> Self {
        try await SupabaseEnvironment.client.rpc("social_workout_pace_gate",
            params: Parameters(p_source_id: sourceWorkoutID)).execute().value
    }
}


// Presence is optional and independent of readiness or workout recording.
// The device coordinate never leaves Core Location / this process.
enum ATHLTHMeetingCheckInPolicy {
    static let radius: CLLocationDistance = 150
    static let maximumAccuracy: CLLocationAccuracy = 65
    static let maximumAge: TimeInterval = 30

    enum Outcome: Equatable {
        case confirmed, outside, inaccurate
    }

    static func validPoint(_ point: PlannedWorkoutMeetingPoint) -> Bool {
        CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(
            latitude: point.latitude, longitude: point.longitude))
    }

    static func evaluate(_ location: CLLocation, meeting: PlannedWorkoutMeetingPoint,
                         now: Date = Date()) -> Outcome {
        let age = now.timeIntervalSince(location.timestamp)
        guard validPoint(meeting), CLLocationCoordinate2DIsValid(location.coordinate),
              location.horizontalAccuracy.isFinite,
              location.horizontalAccuracy >= 0, location.horizontalAccuracy <= maximumAccuracy,
              age >= -5, age <= maximumAge else { return .inaccurate }
        let distance = location.distance(from: CLLocation(latitude: meeting.latitude, longitude: meeting.longitude))
        guard distance.isFinite else { return .inaccurate }
        if distance + location.horizontalAccuracy <= radius { return .confirmed }
        if distance - location.horizontalAccuracy > radius { return .outside }
        return .inaccurate
    }

    static func message(_ outcome: Outcome) -> String {
        switch outcome {
        case .confirmed:
            return ATHLTHLocalization.choose(english: "Checked in", norwegian: "Sjekket inn")
        case .outside:
            return ATHLTHLocalization.choose(english: "You are not close enough to the meeting point.",
                norwegian: "Du er ikke nær nok det avtalte møtestedet.")
        case .inaccurate:
            return ATHLTHLocalization.choose(english: "Your location is too old or inaccurate. Enable precise location and try again.",
                norwegian: "Posisjonen er for gammel eller unøyaktig. Tillat nøyaktig posisjon og prøv igjen.")
        }
    }
}

@MainActor
final class ATHLTHMeetingLocationRequest: NSObject, ObservableObject, CLLocationManagerDelegate, @unchecked Sendable {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var timeout: Task<Void, Never>?
    private var requested = false

    enum Failure: LocalizedError {
        case denied, unavailable
        var errorDescription: String? {
            switch self {
            case .denied: return ATHLTHLocalization.choose(
                english: "Allow location while using ATHLTH in Settings to check in.",
                norwegian: "Tillat posisjon ved bruk av ATHLTH i Innstillinger for å sjekke inn.")
            case .unavailable: return ATHLTHLocalization.choose(
                english: "Could not get a fresh position. Please try again.",
                norwegian: "Kunne ikke hente en fersk posisjon. Prøv igjen.")
            }
        }
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func locate() async throws -> CLLocation {
        guard continuation == nil else { throw Failure.unavailable }
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { pending in
            continuation = pending
            requested = false
            timeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(45)) } catch { return }
                self?.finish(.failure(Failure.unavailable))
            }
            advance()
        }
    }

    func cancel() { finish(.failure(CancellationError())) }

    private func advance() {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            guard !requested else { return }
            requested = true
            manager.requestLocation()
        default:
            finish(.failure(Failure.denied))
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        guard let pending = continuation else { return }
        continuation = nil
        requested = false
        timeout?.cancel()
        timeout = nil
        manager.stopUpdatingLocation()
        pending.resume(with: result)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.advance() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let newest = locations.max { $0.timestamp < $1.timestamp }
        Task { @MainActor [weak self] in
            guard let newest else { self?.finish(.failure(Failure.unavailable)); return }
            self?.finish(.success(newest))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in self?.finish(.failure(Failure.unavailable)) }
    }
}

private struct ATHLTHSharedWorkoutCheckInRow: Decodable {
    let userID: UUID
    enum CodingKeys: String, CodingKey { case userID = "user_id" }
}

private struct ATHLTHSharedWorkoutCheckInWrite: Encodable {
    let sourceWorkoutID: UUID
    let userID: UUID
    let revision: Int
    enum CodingKeys: String, CodingKey {
        case sourceWorkoutID = "source_workout_id"
        case userID = "user_id"
        case revision
    }
}

struct ATHLTHSharedWorkoutCheckInCard: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var locator = ATHLTHMeetingLocationRequest()
    @State private var checkedIn: Set<UUID> = []
    @State private var loaded = false
    @State private var working = false
    @State private var message: String?
    @State private var action: Task<Void, Never>?

    let sourceID: UUID
    let revision: Int
    let meeting: PlannedWorkoutMeetingPoint
    let userID: UUID
    let participants: [(UUID, String)]
    var canCheckIn = true

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var authenticated: Bool {
        SupabaseEnvironment.client.auth.currentUser?.id == userID
    }

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 10) {
            HStack {
                Label(tr("Check-in", "Innsjekking"), systemImage: "location.circle")
                    .font(.headline).foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                Spacer()
                if loaded {
                    Text("\(checkedIn.count)/\(participants.count)")
                        .font(.caption.monospacedDigit()).foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                }
            }
            Text(tr("Check in when you arrive at the agreed meeting point.",
                    "Sjekk inn når du er på det avtalte møtestedet."))
                .font(.caption).foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            if loaded {
                ForEach(participants.map { $0.0 }, id: \.self) { id in
                    HStack {
                        Text(participants.first { $0.0 == id }?.1 ?? "").font(.subheadline)
                        Spacer()
                        Label(checkedIn.contains(id) ? tr("Checked in", "Sjekket inn") : tr("Not checked in", "Ikke sjekket inn"),
                              systemImage: checkedIn.contains(id) ? "checkmark.circle.fill" : "circle")
                            .font(.caption)
                            .foregroundStyle(checkedIn.contains(id) ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.secondary)
                    }
                }
            }
            Button {
                guard !working, !checkedIn.contains(userID) else { return }
                action = Task { await checkIn() }
            } label: {
                HStack {
                    if working { ProgressView().tint(.white) }
                    Label(working ? tr("Checking position…", "Kontrollerer posisjon…") :
                          checkedIn.contains(userID) ? tr("Checked in", "Sjekket inn") : tr("Check in", "Sjekk inn"),
                          systemImage: checkedIn.contains(userID) ? "checkmark.circle.fill" : "location.fill")
                }.frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
            .disabled(working || checkedIn.contains(userID) || !authenticated || !loaded || !canCheckIn)
            if let message {
                Text(message).font(.caption).foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
            Text(tr("GPS is checked once. Only your check-in status is shared.",
                    "GPS kontrolleres én gang. Kun innsjekkingsstatusen deles."))
                .font(.caption2).foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
        }
        .task {
            while !Task.isCancelled {
                if scenePhase == .active { await refresh() }
                do { try await Task.sleep(for: .seconds(10)) } catch { break }
            }
        }
        .onDisappear { action?.cancel(); locator.cancel() }
    }

    @MainActor private func refresh() async {
        guard authenticated else { checkedIn = []; loaded = false; return }
        do {
            let rows: [ATHLTHSharedWorkoutCheckInRow] = try await SupabaseEnvironment.client
                .from("social_workout_room_checkins").select("user_id")
                .eq("source_workout_id", value: sourceID).eq("revision", value: revision).execute().value
            guard !Task.isCancelled, authenticated else { return }
            checkedIn = Set(rows.map(\.userID))
            loaded = true
        } catch {
            guard !Task.isCancelled, authenticated else { return }
            if !loaded { message = tr("Check-in is temporarily unavailable.", "Innsjekking er midlertidig utilgjengelig.") }
        }
    }

    @MainActor private func checkIn() async {
        guard authenticated, canCheckIn, !working, loaded, !checkedIn.contains(userID) else { return }
        working = true
        message = nil
        defer { working = false }
        do {
            let position = try await locator.locate()
            try Task.checkCancellation()
            guard authenticated else { return }
            let outcome = ATHLTHMeetingCheckInPolicy.evaluate(position, meeting: meeting)
            guard outcome == .confirmed else { message = ATHLTHMeetingCheckInPolicy.message(outcome); return }
            try await SupabaseEnvironment.client.from("social_workout_room_checkins")
                .insert(ATHLTHSharedWorkoutCheckInWrite(sourceWorkoutID: sourceID, userID: userID, revision: revision))
                .execute()
            guard !Task.isCancelled, authenticated else { return }
            checkedIn.insert(userID)
            await refresh()
        } catch is CancellationError {
            return
        } catch {
            await refresh()
            guard !Task.isCancelled, authenticated, !checkedIn.contains(userID) else { return }
            message = (error as? ATHLTHMeetingLocationRequest.Failure)?.localizedDescription
                ?? tr("Could not check in. Verify the invitation and try again.",
                      "Kunne ikke sjekke inn. Kontroller invitasjonen og prøv igjen.")
        }
    }
}


enum ATHLTHReadyRoomDestination: String, Identifiable, CaseIterable {
    case overview, workout, participants, collaboration, chat
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: ATHLTHLocalization.choose(english: "Overview", norwegian: "Oversikt")
        case .workout: ATHLTHLocalization.choose(english: "Workout", norwegian: "Økten")
        case .participants: ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere")
        case .collaboration: ATHLTHLocalization.choose(english: "Collaborate", norwegian: "Samarbeid")
        case .chat: ATHLTHLocalization.choose(english: "Chat", norwegian: "Chat")
        }
    }
    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .workout: "list.bullet.rectangle"
        case .participants: "person.2"
        case .collaboration: "link"
        case .chat: "bubble.left.and.bubble.right"
        }
    }
}

/// The same private room is used from host and guest readiness surfaces.
/// Do not instantiate a second ready controller while browsing the room.
struct ATHLTHReadyRoomPresentation: View {
    @Environment(\.dismiss) private var dismiss
    let sessionID: UUID
    let sourceID: UUID?
    @ObservedObject var draftStore: TrainTogetherLiveDraftStore
    var destination: ATHLTHReadyRoomDestination = .chat
    @State private var lookupComplete = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        Group {
            if let sourceID, draftStore.draft?.sourceWorkoutID == sourceID,
               !draftStore.isWithdrawn(sourceID) {
                NavigationStack {
                    TrainTogetherLiveDraftRoomView(sourceWorkoutID: sourceID,
                        initiallyShowsChat: destination == .chat,
                        initiallyShowsWorkout: destination == .workout,
                        initiallyShowsCollaboration: destination == .collaboration,
                        initiallyShowsParticipants: destination == .participants,
                        showsClose: true, openedFromReady: true)
                }
            } else if lookupComplete && draftStore.errorMessage == nil &&
                        (sourceID == nil || draftStore.confirmedMissingSourceID == sourceID) &&
                        !(sourceID.map { draftStore.isWithdrawn($0) } ?? false) {
                SocialWorkoutCompanionSheet(sessionID: sessionID,
                    progressOnly: destination != .chat, chatOnly: destination == .chat)
            } else {
                VStack(spacing: 14) {
                    if !lookupComplete { ProgressView() }
                    Text(lookupComplete ? tr("The shared room is unavailable.", "Felleslobbyen er ikke tilgjengelig.")
                         : tr("Finding shared room…", "Henter felleslobby…"))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button(tr("Close", "Lukk")) { dismiss() }.buttonStyle(.bordered)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: sourceID) {
            lookupComplete = false
            if let sourceID { await draftStore.refresh(sourceID, quiet: true) }
            guard !Task.isCancelled else { return }
            lookupComplete = true
        }
    }
}


/// Shared loading/error presentation for the two launch controllers.
struct ATHLTHReadyRoomLookupView: View {
    let withdrawn: Bool
    let onRetry: () -> Void
    let onClose: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            if withdrawn {
                Image(systemName: "exclamationmark.circle").font(.largeTitle)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
            Text(withdrawn
                 ? ATHLTHLocalization.choose(english: "Invitation withdrawn", norwegian: "Invitasjonen er trukket tilbake")
                 : ATHLTHLocalization.choose(english: "Finding shared room", norwegian: "Henter felleslobby"))
                .font(.headline)
            if !withdrawn {
                Text(ATHLTHLocalization.choose(english: "Workout start is unavailable until the room is confirmed.",
                    norwegian: "Oppstart er ikke tilgjengelig før felleslobbyen er bekreftet."))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(ATHLTHLocalization.choose(english: "Retry", norwegian: "Prøv igjen"), action: onRetry)
                    .buttonStyle(.bordered)
            }
            Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"), action: onClose)
                .buttonStyle(.bordered)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
    }
}

// Personal bests are resolved locally only for the signed-in athlete.
enum ATHLTHSharedRecapPolicy {
    static func distanceProgress(meters: Double, kilometers: Double?) -> Double? {
        guard let kilometers, kilometers.isFinite, kilometers > 0,
              meters.isFinite, meters >= 0 else { return nil }
        let ratio = (meters / 1000) / kilometers
        guard ratio.isFinite else { return nil }
        // Don't round an unfinished goal up to 100%.
        return ratio < 1 ? min(ratio, 0.99) : ratio
    }

    static func comparableDistance(_ previous: Double, current: Double) -> Bool {
        previous.isFinite && current.isFinite && current >= 100 && previous >= 100 &&
            abs(previous - current) <= current * 0.05
    }
}

private struct ATHLTHPrivateCardioComparison: View {
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var session: AppSessionStore
    let owner: UUID
    let source: UUID
    let start: Date
    let end: Date
    let walking: Bool
    @State private var comparison: String?

    var body: some View {
        VStack(alignment: .leading) {
            if let comparison, session.signedIn, session.profile.userID == owner, phone.recordingAccountID == owner {
                Label(comparison, systemImage: "clock.arrow.circlepath").font(.subheadline)
            }
        }
        .task(id: phone.historyRevision) {
            comparison = nil
            guard session.signedIn, session.profile.userID == owner, phone.recordingAccountID == owner else { return }
            let matches = phone.history.filter { item in
                guard item.plannedSessionID == source, item.walking == walking, let finish = item.end else { return false }
                return item.start < end && finish > start && finish > item.start
            }
            guard matches.count == 1, let current = matches.first, let finish = current.end,
                  let environment = current.runEnvironment, current.indoorSwitchActiveSeconds == nil,
                  let pace = ATHLTHLobbyPaceComparisonRow.reportedAverage(
                    distanceMeters: current.distanceMeters, elapsedSeconds: current.elapsed(at: finish)) else { return }
            var previous: (date: Date, pace: Double)?
            for item in phone.history {
                guard let last = item.end, last < current.start, last > item.start,
                      item.walking == walking, item.runEnvironment == environment,
                      item.indoorSwitchActiveSeconds == nil, item.plannedRouteID == current.plannedRouteID,
                      last > (previous?.date ?? .distantPast),
                      ATHLTHSharedRecapPolicy.comparableDistance(item.distanceMeters, current: current.distanceMeters),
                      let oldPace = ATHLTHLobbyPaceComparisonRow.reportedAverage(
                        distanceMeters: item.distanceMeters, elapsedSeconds: item.elapsed(at: last)) else { continue }
                previous = (last, oldPace)
            }
            if let previous {
                let today = ATHLTHLobbyGoalLine.pace(pace)
                let prior = ATHLTHLobbyGoalLine.pace(previous.pace)
                let date = previous.date.formatted(date: .abbreviated, time: .omitted)
                comparison = ATHLTHLocalization.choose(
                    english: "Your pace \(today) · Similar distance on \(date): \(prior)",
                    norwegian: "Ditt tempo \(today) · Lignende distanse \(date): \(prior)")
            }
        }
    }
}

private struct ATHLTHPrivateSharedRecords: View {
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var session: AppSessionStore
    let owner: UUID
    let source: UUID
    let start: Date
    let end: Date
    @State private var records: [StrengthWorkoutPersonalRecord] = []
    @State private var comparison: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let comparison, session.signedIn, session.profile.userID == owner, strength.recordingAccountID == owner {
                Label(comparison, systemImage: "dumbbell").font(.subheadline)
            }
            if !records.isEmpty, session.signedIn, session.profile.userID == owner, strength.recordingAccountID == owner {
                Label(ATHLTHLocalization.choose(english: "Personal bests · only you", norwegian: "Personlige rekorder · bare du"),
                      systemImage: "rosette").font(.subheadline.bold())
                ForEach(records) { item in
                    Text(item.exerciseName + " · " + item.value).font(.subheadline)
                }
            }
        }
        .task(id: strength.workoutHistoryRevision) {
            records = []
            comparison = nil
            guard session.signedIn, session.profile.userID == owner, strength.recordingAccountID == owner else { return }
            let matches = strength.workoutHistory.filter { log in
                guard log.plannedSessionID == source, let finished = log.endedAt else { return false }
                return log.startedAt <= end && finished >= start
            }
            guard matches.count == 1, let log = matches.first else { return }
            records = strength.workoutPersonalRecords(for: log)
            let ids = log.exercises.compactMap { $0.exercise.libraryExerciseID }
            guard !ids.isEmpty, ids.count == log.exercises.count, log.totalCompletedSets > 0 else { return }
            let prior = strength.workoutHistory.lazy.filter { past in
                guard let finish = past.endedAt, finish < log.startedAt, finish > past.startedAt,
                      past.exercises.count == ids.count else { return false }
                return past.exercises.compactMap { $0.exercise.libraryExerciseID } == ids && past.totalCompletedSets > 0
            }.max { $0.startedAt < $1.startedAt }
            if let prior {
                comparison = ATHLTHLocalization.choose(
                    english: "Completed sets: \(log.totalCompletedSets) · Last time with the same exercises: \(prior.totalCompletedSets)",
                    norwegian: "Fullførte sett: \(log.totalCompletedSets) · Sist med samme øvelser: \(prior.totalCompletedSets)")
            }
        }
    }
}
