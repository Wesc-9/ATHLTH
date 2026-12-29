import Foundation
import Supabase

extension SupabaseSocialService {
    @MainActor
    func createPlannedGroupLobby(workout: PlannedSession, friends: [SocialProfileCard],
                                 creatorName: String, creatorUsername: String?, route: TrainingRoute?) async throws -> UUID {
        let snapshot = TrainTogetherLiveDraftStore.invitationSnapshot(workout)
        let payload = SocialWorkoutInvitePayload(workout: snapshot, route: route,
            participationMode: workout.trainTogetherMode == .physical ? .physical : .remote,
            maxParticipants: friends.count + 1, startIndependently: false)
        let parameters = PlannedGroupLobbyParameters(source: workout.id, payload: payload,
            creatorName: creatorName, creatorUsername: creatorUsername,
            friends: friends.map { .init(id: $0.userID, name: $0.resolvedName, username: $0.username) })
        return try await client.rpc("create_planned_group_workout_lobby", params: parameters).execute().value
    }

    @MainActor
    func savePlannedGroupRecipe(sessionID: UUID, revision: Int, workout: PlannedSession) async throws -> Int {
        let snapshot = TrainTogetherLiveDraftStore.invitationSnapshot(workout)
        return try await client.rpc("save_planned_group_recipe",
            params: GroupRecipeWrite(p_session: sessionID, p_revision: revision, p_workout: snapshot)).execute().value
    }

    func setPlannedGroupReady(sessionID: UUID, revision: Int, captureDevice: WorkoutCaptureDevice) async throws {
        let ok: Bool = try await client.rpc("set_planned_group_ready",
            params: GroupRecipeReady(p_session: sessionID, p_revision: revision,
                p_device: captureDevice == .appleWatch ? "apple_watch" : "iphone")).execute().value
        guard ok else { throw SocialWorkoutServiceError.workoutSessionUnavailable }
    }

    /// "Hver for seg": opens the organizer's room for either athlete, with the
    /// start gate already open. Returns the existing room when there is one.
    func startRemoteSharedWorkout(payload: SocialWorkoutInvitePayload) async throws -> UUID {
        try await client.rpc("start_remote_shared_workout",
            params: StartRemoteSharedWorkoutParams(source: payload.workout.id, payload: payload))
            .execute().value
    }

    func createWorkoutSession(
        title: String,
        workoutKind: WorkoutKind,
        creatorName: String,
        creatorUsername: String?,
        friends: [SocialProfileCard],
        invitePayload: SocialWorkoutInvitePayload? = nil
    ) async throws -> SocialWorkoutSessionRecord {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        if let payload = invitePayload, friends.count == 1, let partner = friends.first {
            let drafts: [TrainTogetherLiveDraft] = try await client.from("social_workout_draft_lobbies")
                .select().eq("source_workout_id", value: payload.workout.id).limit(1).execute().value
            if let draft = drafts.first {
                guard draft.ownerID == currentUserID, draft.partnerID == partner.userID,
                      draft.ownerApproved, draft.cancelledAt == nil, draft.proposedStart == nil,
                      draft.bothApproved || payload.startIndependently == true
                else { throw SocialServiceError.notAuthenticated }
                let params = OpenApprovedSharedLobbyParams(source: payload.workout.id, payload: payload,
                    creatorName: creatorName, creatorUsername: creatorUsername,
                    partnerID: partner.userID, partnerName: partner.resolvedName, partnerUsername: partner.username)
                let id: UUID = try await client.rpc("open_approved_shared_workout_lobby", params: params).execute().value
                return try await loadWorkoutLobby(sessionID: id).0
            }
        }

        let now = Date()
        let session = SocialWorkoutSessionRecord(
            id: UUID(),
            creatorID: currentUserID,
            title: title,
            workoutKind: workoutKind.rawValue,
            status: .active,
            startedAt: now,
            endedAt: nil,
            sourceWorkoutID: nil,
            createdAt: now,
            updatedAt: now,
            invitePayload: invitePayload,
            coordinatedStartAt: nil
        )

        try await client
            .from("social_workout_sessions")
            .insert(WorkoutSessionWrite(record: session))
            .execute()

        var participants: [WorkoutParticipantWrite] = [
            WorkoutParticipantWrite(
                id: UUID(),
                sessionID: session.id,
                userID: currentUserID,
                invitedBy: currentUserID,
                state: SocialWorkoutParticipantState.creator.rawValue,
                displayNameSnapshot: creatorName,
                usernameSnapshot: creatorUsername,
                invitedAt: now,
                respondedAt: now
            )
        ]

        participants.append(
            contentsOf: friends.map { friend in
                WorkoutParticipantWrite(
                    id: UUID(),
                    sessionID: session.id,
                    userID: friend.userID,
                    invitedBy: currentUserID,
                    state: SocialWorkoutParticipantState.invited.rawValue,
                    displayNameSnapshot: friend.resolvedName,
                    usernameSnapshot: friend.username,
                    invitedAt: now,
                    respondedAt: nil
                )
            }
        )

        try await client
            .from("social_workout_participants")
            .insert(participants)
            .execute()

        return session
    }

    func loadWorkoutSessions() async throws -> [SocialWorkoutSessionRecord] {
        try await client
            .from("social_workout_sessions")
            .select()
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
    }

    func loadWorkoutParticipants() async throws -> [SocialWorkoutParticipantRecord] {
        try await client
            .from("social_workout_participants")
            .select()
            .order("invited_at", ascending: false)
            .limit(300)
            .execute()
            .value
    }

    func loadWorkoutLobby(
        sessionID: UUID
    ) async throws -> (
        SocialWorkoutSessionRecord,
        [SocialWorkoutParticipantRecord]
    ) {
        let sessions: [SocialWorkoutSessionRecord] =
            try await client
                .from("social_workout_sessions")
                .select()
                .eq("id", value: sessionID)
                .limit(1)
                .execute()
                .value

        guard let session = sessions.first else {
            throw SocialWorkoutServiceError.workoutSessionUnavailable
        }

        let participants: [SocialWorkoutParticipantRecord] =
            try await client
                .from("social_workout_participants")
                .select()
                .eq("session_id", value: sessionID)
                .order("invited_at", ascending: true)
                .execute()
                .value

        return (session, participants)
    }

    func setWorkoutReady(
        participantID: UUID,
        captureDevice: WorkoutCaptureDevice
    ) async throws {
        try await client
            .from("social_workout_participants")
            .update(
                WorkoutParticipantReadinessWrite(
                    readyAt: Date(),
                    captureDevice:
                        captureDevice == .appleWatch
                            ? "apple_watch"
                            : "iphone"
                )
            )
            .eq("id", value: participantID)
            .execute()
    }

    /// Server locks the session before clearing readiness, so undo cannot
    /// race with the host's synchronized countdown RPC.
    func unsetWorkoutReady(sessionID: UUID) async throws {
        let _: Bool = try await client
            .rpc(
                "unset_social_workout_ready",
                params: WorkoutSessionIndependentStartParams(sessionID: sessionID)
            )
            .execute()
            .value
    }

    /// Only the signed-in participant may publish their voluntary arrival.
    func setWorkoutArrival(
        participantID: UUID,
        status: SocialWorkoutArrivalStatus?
    ) async throws {
        guard let userID = currentUserID else {
            throw SocialServiceError.notAuthenticated
        }
        try await client
            .from("social_workout_participants")
            .update(WorkoutParticipantArrivalWrite(arrivalStatus: status?.rawValue))
            .eq("id", value: participantID)
            .eq("user_id", value: userID)
            .execute()
    }

    func markWorkoutParticipantStarted(
        participantID: UUID
    ) async throws {
        try await client
            .from("social_workout_participants")
            .update(
                WorkoutParticipantStartedWrite(
                    workoutStartedAt: Date()
                )
            )
            .eq("id", value: participantID)
            .execute()
    }

    func finishWorkoutWithResult(sessionID: UUID, workout: SocialPublishableWorkout) async throws {
        try await client.rpc("finish_social_workout_with_result",
            params: SharedWorkoutFinalResultParameters(
                p_session_id: sessionID, p_started_at: workout.startDate, p_ended_at: workout.endDate,
                p_duration_seconds: workout.duration,
                p_distance_meters: workout.distanceMeters,
                p_exercise_count: workout.strengthExerciseCount
            )).execute()
    }

    func markWorkoutParticipantFinished(
        participantID: UUID
    ) async throws {
        try await client
            .from("social_workout_participants")
            .update(
                WorkoutParticipantFinishedWrite(
                    workoutFinishedAt: Date()
                )
            )
            .eq("id", value: participantID)
            .execute()
    }

    func markWorkoutParticipantLaunchFailed(
        participantID: UUID
    ) async throws {
        try await client
            .from("social_workout_participants")
            .update(
                WorkoutParticipantLaunchFailedWrite(
                    launchFailedAt: Date()
                )
            )
            .eq("id", value: participantID)
            .execute()
    }

    func recordWorkoutSessionSource(
        sessionID: UUID,
        sourceWorkoutID: UUID
    ) async throws {
        try await client
            .from("social_workout_sessions")
            .update(
                WorkoutSessionSourceWrite(
                    sourceWorkoutID:
                        sourceWorkoutID
                )
            )
            .eq("id", value: sessionID)
            .execute()
    }

    func scheduleWorkoutStart(
        sessionID: UUID,
        countdownSeconds: Int
    ) async throws {
        try await client
            .rpc(
                "schedule_social_workout_start",
                params:
                    WorkoutSessionStartParams(
                        sessionID: sessionID,
                        countdownSeconds:
                            countdownSeconds
                    )
            )
            .execute()
    }

    func scheduleIndependentWorkoutStart(sessionID: UUID) async throws {
        try await client
            .rpc(
                "schedule_social_workout_independent_start",
                params: WorkoutSessionIndependentStartParams(sessionID: sessionID)
            )
            .execute()
    }

    func enableIndependentWorkoutStart(
        sessionID: UUID,
        invitePayload: SocialWorkoutInvitePayload
    ) async throws {
        if invitePayload.workout.plannedGroupLobbyID == sessionID {
            let updated: Bool = try await client.rpc("enable_planned_group_independent_start",
                params: GroupIndependentStart(p_session: sessionID,
                    p_revision: invitePayload.resolvedGroupRecipeRevision)).execute().value
            guard updated else { throw SocialWorkoutServiceError.workoutSessionUnavailable }
            return
        }
        try await client
            .from("social_workout_sessions")
            .update(WorkoutSessionInvitePayloadWrite(invitePayload: invitePayload))
            .eq("id", value: sessionID)
            .execute()
    }

    func respondToWorkoutInvite(
        participantID: UUID,
        state: SocialWorkoutParticipantState
    ) async throws {
        guard state == .accepted || state == .declined else {
            throw SocialWorkoutServiceError.invalidInviteTransition
        }

        try await client
            .from("social_workout_participants")
            .update(["state": state.rawValue])
            .eq("id", value: participantID)
            .execute()
    }

    func withdrawWorkoutParticipant(
        participantID: UUID
    ) async throws {
        try await client
            .from("social_workout_participants")
            .update([
                "state":
                    SocialWorkoutParticipantState
                        .declined.rawValue
            ])
            .eq("id", value: participantID)
            .execute()
    }

    func cancelWorkoutSession(_ sessionID: UUID) async throws {
        try await client
            .from("social_workout_sessions")
            .update(["status": SocialWorkoutSessionStatus.cancelled.rawValue])
            .eq("id", value: sessionID)
            .execute()
    }

    func createCompletedWorkoutSession(
        workout: SocialPublishableWorkout,
        creatorName: String,
        creatorUsername: String?,
        friends: [SocialProfileCard]
    ) async throws -> SocialWorkoutSessionRecord {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        let session = SocialWorkoutSessionRecord(
            id: UUID(),
            creatorID: currentUserID,
            title: workout.title,
            workoutKind: workout.activity.rawValue,
            status: .completed,
            startedAt: workout.startDate,
            endedAt: workout.endDate,
            sourceWorkoutID: workout.id,
            createdAt: Date(),
            updatedAt: Date()
        )

        try await client
            .from("social_workout_sessions")
            .insert(WorkoutSessionWrite(record: session))
            .execute()

        var participants: [WorkoutParticipantWrite] = [
            WorkoutParticipantWrite(
                id: UUID(),
                sessionID: session.id,
                userID: currentUserID,
                invitedBy: currentUserID,
                state: SocialWorkoutParticipantState.creator.rawValue,
                displayNameSnapshot: creatorName,
                usernameSnapshot: creatorUsername,
                invitedAt: Date(),
                respondedAt: Date()
            )
        ]

        participants.append(
            contentsOf: friends.map { friend in
                WorkoutParticipantWrite(
                    id: UUID(),
                    sessionID: session.id,
                    userID: friend.userID,
                    invitedBy: currentUserID,
                    state: SocialWorkoutParticipantState.invited.rawValue,
                    displayNameSnapshot: friend.resolvedName,
                    usernameSnapshot: friend.username,
                    invitedAt: Date(),
                    respondedAt: nil
                )
            }
        )

        try await client
            .from("social_workout_participants")
            .insert(participants)
            .execute()

        return session
    }

    func addWorkoutParticipants(
        sessionID: UUID,
        friends: [SocialProfileCard],
        creatorID: UUID
    ) async throws {
        guard !friends.isEmpty else { return }

        let writes = friends.map { friend in
            WorkoutParticipantWrite(
                id: UUID(),
                sessionID: sessionID,
                userID: friend.userID,
                invitedBy: creatorID,
                state: SocialWorkoutParticipantState.invited.rawValue,
                displayNameSnapshot: friend.resolvedName,
                usernameSnapshot: friend.username,
                invitedAt: Date(),
                respondedAt: nil
            )
        }

        try await client
            .from("social_workout_participants")
            .insert(writes)
            .execute()
    }

    func workoutActivity(for workoutID: UUID) async throws -> SocialActivityRecord? {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        let rows: [SocialActivityRecord] = try await client
            .from("social_activities")
            .select()
            .eq("actor_id", value: currentUserID)
            .in("event_key", values: ["workout-\(workoutID.uuidString)", "strength-workout-\(workoutID.uuidString)"])
            .order("created_at", ascending: false)
            .execute()
            .value

        return rows.first { $0.visibility == "private" } ?? rows.first
    }

    /// Changes only the activity type and automatic title of an own post.
    func changeOwnRunToWalk(activityID: UUID) async throws -> SocialActivityRecord {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }
        let current: SocialActivityRecord = try await client
            .from("social_activities")
            .select()
            .eq("id", value: activityID)
            .eq("actor_id", value: currentUserID)
            .single()
            .execute()
            .value
        var metadata = current.metadata ?? [:]
        // Keep the notation the post already uses ("Running" or "running").
        metadata["kind"] = WorkoutActivity(rawValue: metadata["kind"] ?? "") != nil
            ? WorkoutActivity.walking.rawValue : "walking"
        let safe = WorkoutFeedSafety.sanitizedMetadata(metadata)
        return try await client
            .from("social_activities")
            .update(WorkoutActivityKindUpdate(
                title: ATHLTHFeedWorkoutNaming.title(current.title, metadata: safe), metadata: safe))
            .eq("id", value: activityID)
            .eq("actor_id", value: currentUserID)
            .select()
            .single()
            .execute()
            .value
    }

    /// Older posts lack "is_indoor", so friends see an outdoor picture for a
    /// treadmill run. Adds only that field, and only to the athlete's own posts.
    func markOwnTreadmillPosts(treadmillRuns: Set<UUID>) async throws -> [SocialActivityRecord] {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }
        let posts: [SocialActivityRecord] = try await client
            .from("social_activities")
            .select()
            .eq("actor_id", value: currentUserID)
            .eq("kind", value: "workout")
            .order("created_at", ascending: false)
            .limit(300)
            .execute()
            .value
        var updated: [SocialActivityRecord] = []
        for post in posts where ATHLTHActivityCorrectionStore.needsTreadmill(
            post, owner: currentUserID, treadmillRuns: treadmillRuns) {
            try Task.checkCancellation()
            var metadata = post.metadata ?? [:]
            metadata["is_indoor"] = "true"
            let saved: SocialActivityRecord = try await client
                .from("social_activities")
                .update(WorkoutActivityMetadataUpdate(metadata: metadata))
                .eq("id", value: post.id)
                .eq("actor_id", value: currentUserID)
                .select()
                .single()
                .execute()
                .value
            updated.append(saved)
        }
        return updated
    }

    func publishWorkoutActivity(
        eventKey: String,
        title: String,
        subtitle: String?,
        metadata: [String: String],
        visibility: ProfileVisibility,
        workoutSessionID: UUID?
    ) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        var safeMetadata = WorkoutFeedSafety.sanitizedMetadata(metadata)

        // Older strength posts used a separate key. Update that existing
        // record too, so switching a workout to Private cannot leave a public duplicate.
        let activityKeys = eventKey.hasPrefix("workout-")
            ? [eventKey, "strength-" + eventKey] : [eventKey]
        let existing: [SocialActivityRecord] = try await client
            .from("social_activities")
            .select()
            .eq("actor_id", value: currentUserID)
            .in("event_key", values: activityKeys)
            .execute()
            .value

        // Saving a post again, for example on a device without the GPS
        // recording, must not remove the map it already has.
        if safeMetadata["route_preview"] == nil,
           let route = existing.compactMap({ $0.metadata?["route_preview"] }).first {
            safeMetadata["route_preview"] = route
        }

        if !existing.isEmpty {
            try await client
                .from("social_activities")
                .update(
                    WorkoutActivityUpdate(
                        title: title,
                        subtitle: subtitle,
                        metadata: safeMetadata,
                        visibility: visibility.rawValue,
                        workoutSessionID: workoutSessionID
                    )
                )
                .eq("actor_id", value: currentUserID)
                .in("event_key", values: activityKeys)
                .execute()
        } else {
            try await client
                .from("social_activities")
                .insert(
                    WorkoutActivityInsert(
                        actorID: currentUserID,
                        kind: "workout",
                        title: title,
                        subtitle: subtitle,
                        metadata: safeMetadata,
                        visibility: visibility.rawValue,
                        eventKey: eventKey,
                        workoutSessionID: workoutSessionID
                    )
                )
                .execute()
        }
    }
}

enum SocialWorkoutServiceError: LocalizedError {
    case invalidInviteTransition
    case workoutSessionUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidInviteTransition:
            return ATHLTHLocalization.choose(english: "That workout invite action is not available.", norwegian: "Du kan ikke gjøre dette med invitasjonen.")
        case .workoutSessionUnavailable:
            return ATHLTHLocalization.choose(english: "That Train Together session is no longer available.", norwegian: "Fellestreningen er ikke lenger tilgjengelig.")
        }
    }
}

private struct WorkoutSessionWrite: Encodable {
    let id: UUID
    let creatorID: UUID
    let title: String
    let workoutKind: String
    let status: String
    let startedAt: Date
    let endedAt: Date?
    let sourceWorkoutID: UUID?
    let createdAt: Date
    let updatedAt: Date?
    let invitePayload: SocialWorkoutInvitePayload?
    let coordinatedStartAt: Date?

    init(record: SocialWorkoutSessionRecord) {
        id = record.id
        creatorID = record.creatorID
        title = record.title
        workoutKind = record.workoutKind
        status = record.status.rawValue
        startedAt = record.startedAt
        endedAt = record.endedAt
        sourceWorkoutID = record.sourceWorkoutID
        createdAt = record.createdAt
        updatedAt = record.updatedAt
        invitePayload = record.invitePayload
        coordinatedStartAt = record.coordinatedStartAt
    }

    enum CodingKeys: String, CodingKey {
        case id
        case creatorID = "creator_id"
        case title
        case workoutKind = "workout_kind"
        case status
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case sourceWorkoutID = "source_workout_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case invitePayload = "invite_payload"
        case coordinatedStartAt = "coordinated_start_at"
    }
}

private struct WorkoutParticipantWrite: Encodable {
    let id: UUID
    let sessionID: UUID
    let userID: UUID
    let invitedBy: UUID
    let state: String
    let displayNameSnapshot: String
    let usernameSnapshot: String?
    let invitedAt: Date
    let respondedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case sessionID = "session_id"
        case userID = "user_id"
        case invitedBy = "invited_by"
        case state
        case displayNameSnapshot = "display_name_snapshot"
        case usernameSnapshot = "username_snapshot"
        case invitedAt = "invited_at"
        case respondedAt = "responded_at"
    }
}

private struct WorkoutParticipantReadinessWrite: Encodable {
    let readyAt: Date
    let captureDevice: String

    enum CodingKeys: String, CodingKey {
        case readyAt = "ready_at"
        case captureDevice = "capture_device"
    }
}

private struct WorkoutParticipantStartedWrite: Encodable {
    let workoutStartedAt: Date

    enum CodingKeys: String, CodingKey {
        case workoutStartedAt = "workout_started_at"
    }
}

private struct WorkoutParticipantFinishedWrite: Encodable {
    let workoutFinishedAt: Date

    enum CodingKeys: String, CodingKey {
        case workoutFinishedAt = "workout_finished_at"
    }
}

private struct WorkoutParticipantLaunchFailedWrite: Encodable {
    let launchFailedAt: Date

    enum CodingKeys: String, CodingKey {
        case launchFailedAt = "launch_failed_at"
    }
}

private struct WorkoutSessionInvitePayloadWrite: Encodable {
    let invitePayload: SocialWorkoutInvitePayload

    enum CodingKeys: String, CodingKey {
        case invitePayload = "invite_payload"
    }
}

private struct WorkoutSessionSourceWrite: Encodable {
    let sourceWorkoutID: UUID

    enum CodingKeys: String, CodingKey {
        case sourceWorkoutID = "source_workout_id"
    }
}

private struct WorkoutSessionStartParams: Encodable {
    let sessionID: UUID
    let countdownSeconds: Int

    enum CodingKeys: String, CodingKey {
        case sessionID = "p_session_id"
        case countdownSeconds =
            "p_countdown_seconds"
    }
}

private struct WorkoutSessionIndependentStartParams: Encodable {
    let sessionID: UUID

    enum CodingKeys: String, CodingKey {
        case sessionID = "p_session_id"
    }
}

private struct WorkoutActivityUpdate: Encodable {
    let title: String
    let subtitle: String?
    let metadata: [String: String]
    let visibility: String
    let workoutSessionID: UUID?

    enum CodingKeys: String, CodingKey {
        case title
        case subtitle
        case metadata
        case visibility
        case workoutSessionID = "workout_session_id"
    }
}

private struct WorkoutActivityKindUpdate: Encodable {
    let title: String
    let metadata: [String: String]
}

private struct WorkoutActivityMetadataUpdate: Encodable {
    let metadata: [String: String]
}

private struct WorkoutActivityInsert: Encodable {
    let actorID: UUID
    let kind: String
    let title: String
    let subtitle: String?
    let metadata: [String: String]
    let visibility: String
    let eventKey: String
    let workoutSessionID: UUID?

    enum CodingKeys: String, CodingKey {
        case actorID = "actor_id"
        case kind
        case title
        case subtitle
        case metadata
        case visibility
        case eventKey = "event_key"
        case workoutSessionID = "workout_session_id"
    }
}

// Always encode the key, including null when the athlete clears the status.
private struct WorkoutParticipantArrivalWrite: Encodable {
    let arrivalStatus: String?

    enum CodingKeys: String, CodingKey {
        case arrivalStatus = "arrival_status"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let arrivalStatus {
            try container.encode(arrivalStatus, forKey: .arrivalStatus)
        } else {
            try container.encodeNil(forKey: .arrivalStatus)
        }
    }
}


private struct StartRemoteSharedWorkoutParams: Encodable {
    let source: UUID
    let payload: SocialWorkoutInvitePayload
    enum CodingKeys: String, CodingKey {
        case source = "p_source", payload = "p_payload"
    }
}

private struct OpenApprovedSharedLobbyParams: Encodable {
    let source: UUID
    let payload: SocialWorkoutInvitePayload
    let creatorName: String
    let creatorUsername: String?
    let partnerID: UUID
    let partnerName: String
    let partnerUsername: String?
    enum CodingKeys: String, CodingKey {
        case source = "p_source", payload = "p_payload", creatorName = "p_creator_name"
        case creatorUsername = "p_creator_username", partnerID = "p_partner_id"
        case partnerName = "p_partner_name", partnerUsername = "p_partner_username"
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(source, forKey: .source)
        try c.encode(payload, forKey: .payload)
        try c.encode(creatorName, forKey: .creatorName)
        try c.encode(creatorUsername, forKey: .creatorUsername)
        try c.encode(partnerID, forKey: .partnerID)
        try c.encode(partnerName, forKey: .partnerName)
        try c.encode(partnerUsername, forKey: .partnerUsername)
    }
}


private struct SharedWorkoutFinalResultParameters: Encodable {
    let p_session_id: UUID
    let p_started_at: Date
    let p_ended_at: Date
    let p_duration_seconds: Double
    let p_distance_meters: Double?
    let p_exercise_count: Int?

    enum CodingKeys: String, CodingKey {
        case p_session_id, p_started_at, p_ended_at, p_duration_seconds, p_distance_meters, p_exercise_count
    }

    // PostgREST must receive explicit nulls for optional RPC parameters.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_session_id, forKey: .p_session_id)
        try c.encode(p_started_at, forKey: .p_started_at)
        try c.encode(p_ended_at, forKey: .p_ended_at)
        try c.encode(p_duration_seconds, forKey: .p_duration_seconds)
        try c.encode(p_distance_meters, forKey: .p_distance_meters)
        try c.encode(p_exercise_count, forKey: .p_exercise_count)
    }
}

private struct PlannedGroupLobbyParameters: Encodable {
    struct Friend: Encodable {
        let id: UUID
        let name: String
        let username: String?
    }
    let source: UUID
    let payload: SocialWorkoutInvitePayload
    let creatorName: String
    let creatorUsername: String?
    let friends: [Friend]
    enum CodingKeys: String, CodingKey {
        case source = "p_source", payload = "p_payload", creatorName = "p_creator_name"
        case creatorUsername = "p_creator_username", friends = "p_friends"
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(source, forKey: .source)
        try c.encode(payload, forKey: .payload)
        try c.encode(creatorName, forKey: .creatorName)
        try c.encode(creatorUsername, forKey: .creatorUsername)
        try c.encode(friends, forKey: .friends)
    }
}

private struct GroupRecipeWrite: Encodable {
    let p_session: UUID
    let p_revision: Int
    let p_workout: PlannedSession
}
private struct GroupRecipeReady: Encodable {
    let p_session: UUID
    let p_revision: Int
    let p_device: String
}

private struct GroupIndependentStart: Encodable {
    let p_session: UUID
    let p_revision: Int
}
