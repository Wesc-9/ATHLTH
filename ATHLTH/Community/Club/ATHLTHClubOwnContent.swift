import Foundation
import Supabase

/// A plan, workout, exercise or route that the athlete made, on its way to a club.
struct ATHLTHClubOwnItem: Identifiable {
    enum Source {
        case plan(TrainingPlan)
        case workout(PlannedSession)
        case exercise(ExerciseLibraryEntry)
        case route(TrainingRoute)
    }

    /// The id in Mine. Sharing the same item again updates the copy in the club.
    let sourceID: UUID
    let source: Source

    var id: String { kind.rawValue + sourceID.uuidString }

    var kind: LibraryFavoriteKind {
        switch source {
        case .plan: .plan
        case .workout: .workout
        case .exercise: .exercise
        case .route: .route
        }
    }

    var title: String {
        switch source {
        case .plan(let plan): plan.title
        case .workout(let workout): workout.title
        case .exercise(let entry): entry.canonicalName
        case .route(let route): route.title
        }
    }

    var symbol: String {
        if case .workout(let workout) = source { return workout.kind.systemImage }
        return kind.systemImage
    }

    var detail: String {
        switch source {
        case .plan(let plan):
            return "\(plan.weeks.count) " + (plan.weeks.count == 1
                ? ATHLTHLocalization.choose(english: "week", norwegian: "uke")
                : ATHLTHLocalization.choose(english: "weeks", norwegian: "uker"))
        case .workout(let workout):
            guard let minutes = workout.durationMinutes, minutes > 0 else { return workout.kind.title }
            return workout.kind.title + " · \(minutes) min"
        case .exercise(let entry):
            return entry.exercise.activityCategory?.title
                ?? ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse")
        case .route(let route):
            return route.distanceKilometers.formatted(.number.precision(.fractionLength(1))) + " km"
        }
    }
}

enum ATHLTHClubOwnContent {
    enum Problem: LocalizedError {
        case routeTooShort
        var errorDescription: String? {
            ATHLTHLocalization.choose(
                english: "This route is too short to hide its start and end safely.",
                norwegian: "Ruten er for kort til å skjule start og slutt på en trygg måte.")
        }
    }

    // MARK: What can be shared. Only what the athlete made.

    static func plans(_ plans: [TrainingPlan], owner: UUID) -> [ATHLTHClubOwnItem] {
        sorted(ATHLTHPersonalSharePolicy.savedPlans(plans, ownerID: owner)
            .filter { !ATHLTHClubPlanSeparation.isHiddenFromPersonalLibrary($0) }
            .map { ATHLTHClubOwnItem(sourceID: $0.id, source: .plan($0)) })
    }

    static func workouts(saved: [PlannedSession], running: [RunningWorkoutTemplate]) -> [ATHLTHClubOwnItem] {
        let runs = running.filter(ATHLTHPersonalSharePolicy.runningWorkout)
            .map { ATHLTHClubOwnItem(sourceID: $0.id, source: .workout($0.plannedSession())) }
        return sorted(runs + ATHLTHPersonalSharePolicy.savedWorkouts(saved)
            .map { ATHLTHClubOwnItem(sourceID: $0.id, source: .workout($0)) })
    }

    static func exercises(_ entries: [ExerciseLibraryEntry], owner: UUID) -> [ATHLTHClubOwnItem] {
        sorted(entries.filter { ATHLTHPersonalExerciseSharing.isEligible($0, ownerID: owner) }
            .map { ATHLTHClubOwnItem(sourceID: $0.id, source: .exercise($0)) })
    }

    static func routes(_ routes: [TrainingRoute], owner: UUID) -> [ATHLTHClubOwnItem] {
        sorted(ATHLTHPersonalSharePolicy.savedRoutes(routes, ownerID: owner)
            .map { ATHLTHClubOwnItem(sourceID: $0.id, source: .route($0)) })
    }

    private static func sorted(_ items: [ATHLTHClubOwnItem]) -> [ATHLTHClubOwnItem] {
        items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: What the club gets

    /// The recipe only: no time, place, route, gear, music or coach of the athlete.
    static func portable(_ workout: PlannedSession, library: [ExerciseLibraryEntry]) -> PlannedSession {
        var copy = ATHLTHShareDraftFactory.safeWorkout(workout, library: library)
        copy.sharedSourceSessionID = nil
        copy.sharedSourceOwnerID = nil
        copy.spotifyIntervalTrack = nil
        copy.runningWorkout?.routeID = nil
        copy.runningWorkouts = copy.runningWorkouts?.map { run in
            var changed = run
            changed.routeID = nil
            return changed
        }
        copy.workoutBlocks = copy.workoutBlocks?.map { block in
            var changed = block
            changed.routeID = nil
            changed.spotifyTrack = nil
            changed.spotifySetRestTrack = nil
            return changed
        }
        return copy
    }

    /// Follows both choices for hiding where a route starts and ends.
    static func portable(_ route: TrainingRoute, hidesEnds: Bool) throws -> TrainingRoute {
        var shared = route
        shared.visibility = .friends
        guard var copy = ATHLTHRouteHomePrivacyPolicy.sharedVersion(of: shared) else { throw Problem.routeTooShort }
        if hidesEnds {
            let trimmed = ATHLTHRouteEndTrimming.trimmed(copy)
            guard trimmed.coordinates != copy.coordinates else { throw Problem.routeTooShort }
            copy = trimmed
        }
        copy.visibility = .privateOnly
        copy.importedFilename = nil
        copy.hideSharedStartNearHome = nil
        copy.hideSharedEndNearHome = nil
        copy.workoutOnly = nil
        return copy
    }

    /// Choosing the club is the permission, so a private exercise can be given
    /// to it without being opened for anyone else.
    static func portable(_ entry: ExerciseLibraryEntry, owner: UUID, username: String?) throws -> ATHLTHSharedExerciseAttachment {
        var exercise = entry.exercise
        exercise.visibility = .friends
        exercise.isVisibleOutsideOwnerLibrary = true
        guard let shareable = ATHLTHExerciseReferenceResolver.shareableSnapshot(exercise, allowDirectFriendShare: true),
              let snapshot = ATHLTHExerciseReferenceResolver.safeImportedSnapshot(
                shareable, fallbackTitle: entry.canonicalName) else {
            throw ATHLTHDirectShareError.privateExercise
        }
        return ATHLTHSharedExerciseAttachment(
            name: String(entry.canonicalName.prefix(140)), sourceID: entry.id, sourceIdentifier: nil,
            snapshot: snapshot, originalCreatorID: owner, originalCreatorUsername: username,
            originalExerciseID: entry.id)
    }

    static func payload(_ item: ATHLTHClubOwnItem, library: [ExerciseLibraryEntry], owner: UUID,
                        username: String?, hidesRouteEnds: Bool) throws -> String {
        switch item.source {
        case .plan(let plan):
            return try ATHLTHShareDraftFactory.plan(plan, library: library, ownerID: owner, savedPlans: [plan]).payload
        case .workout(let workout):
            return try encoded(portable(workout, library: library))
        case .exercise(let entry):
            return try encoded(portable(entry, owner: owner, username: username))
        case .route(let route):
            return try encoded(portable(route, hidesEnds: hidesRouteEnds))
        }
    }

    private static func encoded(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    // MARK: Server

    private struct Params: Encodable {
        let p_club: UUID
        let p_kind: String
        let p_source: UUID
        let p_title: String
        let p_payload: String
    }

    static func share(_ item: ATHLTHClubOwnItem, payload: String, club: UUID) async throws {
        try await SupabaseEnvironment.client.rpc("community_group_share_own_content_v1", params: Params(
            p_club: club, p_kind: item.kind.rawValue, p_source: item.sourceID,
            p_title: String(item.title.prefix(160)), p_payload: payload)).execute()
    }
}

/// A coach role in the club that is valid now.
struct ATHLTHClubCoachRole: Decodable, Equatable {
    let group_id: UUID
    let starts_at: Date
    let ends_at: Date?

    func isActive(at now: Date) -> Bool {
        starts_at <= now && (ends_at.map { $0 > now } ?? true)
    }
}
