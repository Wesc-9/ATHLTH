import Foundation

/// Asks the athlete about a run recorded at walking pace. Nothing changes
/// before the athlete answers, and Apple Health's original is never edited.
enum ATHLTHWalkingPaceQuestion {
    /// Slower than 10:30 per kilometer is normally walking.
    static let slowestRunningPace: Double = 630

    static func isWalkingPace(duration: Double?, distanceMeters: Double?) -> Bool {
        guard let duration, let distanceMeters,
              duration.isFinite, distanceMeters.isFinite,
              duration > 0, distanceMeters >= 400 else { return false }
        let pace = duration / (distanceMeters / 1_000)
        return pace >= slowestRunningPace && pace <= 3_600
    }
}

/// The athlete's own answers, kept per account on this device.
enum ATHLTHActivityCorrectionStore {
    private static func key(_ name: String, _ account: UUID) -> String {
        "athlth.activityCorrection.\(name).v1.\(account.uuidString)"
    }

    private static func load(_ name: String, _ account: UUID, _ defaults: UserDefaults) -> Set<UUID> {
        Set((defaults.stringArray(forKey: key(name, account)) ?? []).compactMap(UUID.init(uuidString:)))
    }

    private static func insert(_ ids: Set<UUID>, _ name: String, _ account: UUID, _ defaults: UserDefaults) {
        let all = load(name, account, defaults).union(ids)
        defaults.set(all.map(\.uuidString).sorted(), forKey: key(name, account))
    }

    /// Workouts recorded as runs that the athlete confirmed were walks.
    static func walks(for account: UUID, defaults: UserDefaults = .standard) -> Set<UUID> {
        load("walk", account, defaults)
    }

    static func markWalk(_ ids: Set<UUID>, for account: UUID, defaults: UserDefaults = .standard) {
        insert(ids, "walk", account, defaults)
    }

    /// Posts the athlete confirmed were runs, so the question is asked once.
    static func isConfirmedRun(_ postID: UUID, for account: UUID, defaults: UserDefaults = .standard) -> Bool {
        load("run", account, defaults).contains(postID)
    }

    static func confirmRun(_ postID: UUID, for account: UUID, defaults: UserDefaults = .standard) {
        insert([postID], "run", account, defaults)
    }

    /// Treadmill runs whose older posts already have been completed.
    static func treadmillPostsChecked(for account: UUID, defaults: UserDefaults = .standard) -> Set<UUID> {
        load("treadmillPosts", account, defaults)
    }

    static func markTreadmillPostsChecked(_ ids: Set<UUID>, for account: UUID, defaults: UserDefaults = .standard) {
        insert(ids, "treadmillPosts", account, defaults)
    }

    /// An own run post that does not say where the run took place, while the
    /// athlete's own history says treadmill. An existing answer is never changed.
    static func needsTreadmill(_ activity: SocialActivityRecord, owner: UUID, treadmillRuns: Set<UUID>) -> Bool {
        activity.actorID == owner && activity.kind == "workout" &&
            activity.metadata?["kind"]?.lowercased() == "running" &&
            activity.metadata?["is_indoor"] == nil &&
            !workoutIDs(in: activity).isDisjoint(with: treadmillRuns)
    }

    /// Workout identities carried by one of the athlete's own posts.
    static func workoutIDs(in activity: SocialActivityRecord) -> Set<UUID> {
        var ids = Set<UUID>()
        if let raw = activity.metadata?["workout_id"], let id = UUID(uuidString: raw) { ids.insert(id) }
        if let key = activity.eventKey?.lowercased(), key.hasPrefix("workout-"),
           let id = UUID(uuidString: String(key.dropFirst("workout-".count))) { ids.insert(id) }
        return ids
    }

    static func apply(_ walks: Set<UUID>, to workouts: [WorkoutSummary]) -> [WorkoutSummary] {
        guard !walks.isEmpty else { return workouts }
        return workouts.map {
            $0.activity == .running && walks.contains($0.id) ? WorkoutSummary($0, activity: .walking) : $0
        }
    }
}

extension WorkoutSummary {
    init(_ source: Self, activity: WorkoutActivity) {
        id = source.id
        self.activity = activity
        startDate = source.startDate
        endDate = source.endDate
        duration = source.duration
        distanceMeters = source.distanceMeters
        activeEnergyKilocalories = source.activeEnergyKilocalories
        isIndoor = source.isIndoor
        isSports = source.isSports
        sportName = source.sportName
        averageHeartRate = source.averageHeartRate
        maximumHeartRate = source.maximumHeartRate
    }
}
