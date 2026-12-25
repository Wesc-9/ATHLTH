import Foundation

/// A read-only Studio projection. ATHLTH strength workouts can be completed
/// locally before Apple Health has imported the same activity. Retain those
/// recordings without double-counting linked HealthKit sessions.
enum ATHLTHStudioRecordedWorkouts {
    /// Only show a finish time when the recording actually contains one.
    /// Crossing midnight also includes the finish date to avoid ambiguity.
    static func timeRange(_ workout: WorkoutSummary) -> String {
        let start = workout.startDate.athlthText(date: .omitted, time: .shortened)
        guard workout.duration.isFinite, workout.duration > 0,
              workout.endDate > workout.startDate else { return start }

        let sameDay = Calendar.current.isDate(
            workout.startDate, inSameDayAs: workout.endDate
        )
        let finish = workout.endDate.athlthText(
            date: sameDay ? .omitted : .abbreviated, time: .shortened
        )
        return "\(start)–\(finish)"
    }

    static func merged(
        health: [WorkoutSummary],
        localStrength: [StrengthWorkoutLog],
        localEndurance: [WorkoutSummary] = []
    ) -> [WorkoutSummary] {
        var byID: [UUID: WorkoutSummary] = [:]
        func insert(_ item: WorkoutSummary) {
            if let existing = byID[item.id] {
                guard existing.activity == item.activity else { return }
                byID[item.id] = WorkoutSummary(primary: existing, fallback: item)
            } else {
                byID[item.id] = item
            }
        }
        for item in health { insert(item) }
        let matches = ATHLTHStrengthHistoryMatch.legacyMatches(
            health: Array(byID.values), logs: localStrength)
        for local in localStrength {
            guard let ended = local.endedAt, ended >= local.startedAt,
                  matches[local.id] == nil else { continue }
            let summary = WorkoutSummary(localStrengthWorkout: local)
            if local.id != summary.id, byID[local.id] != nil, byID[summary.id] == nil { continue }
            insert(summary)
        }
        for local in localEndurance where local.endDate >= local.startDate { insert(local) }
        return byID.values.sorted { $0.startDate > $1.startDate }
    }
}

/// Resolve only legacy logs without a HealthKit link. Explicit identities
/// reserve their rows before time matching, regardless of input order.
enum ATHLTHStrengthHistoryMatch {
    static func legacyMatches(health: [WorkoutSummary], logs: [StrengthWorkoutLog]) -> [UUID: UUID] {
        guard !health.isEmpty, logs.contains(where: {
            $0.isFinished && $0.healthMetrics.healthKitWorkoutUUID == nil
        }) else { return [:] }
        var reserved = Set<UUID>()
        for log in logs where log.isFinished {
            reserved.insert(log.id)
            if let id = log.healthMetrics.healthKitWorkoutUUID { reserved.insert(id) }
        }
        func bucket(_ date: Date) -> TimeInterval {
            (date.timeIntervalSinceReferenceDate / 120).rounded(.down)
        }
        var buckets: [TimeInterval: [WorkoutSummary]] = [:]
        var exact = Set<UUID>()
        for item in health where item.activity == .strength {
            if reserved.contains(item.id) { exact.insert(item.id); continue }
            guard item.duration.isFinite, item.duration > 0,
                  item.startDate.timeIntervalSinceReferenceDate.isFinite else { continue }
            buckets[bucket(item.startDate), default: []].append(item)
        }
        var result: [UUID: UUID] = [:]
        var consumed = Set<UUID>()
        for log in logs where log.isFinished && log.healthMetrics.healthKitWorkoutUUID == nil &&
            !exact.contains(log.id) && result[log.id] == nil {
            let seconds = log.recordedSessionDuration
            guard seconds > 0, log.startedAt.timeIntervalSinceReferenceDate.isFinite else { continue }
            let key = bucket(log.startedAt)
            var best: (id: UUID, delta: TimeInterval)?
            for slot in [key - 1, key, key + 1] {
                for item in buckets[slot] ?? [] where !consumed.contains(item.id) {
                    let delta = abs(item.startDate.timeIntervalSince(log.startedAt))
                    guard delta < 120, abs(item.duration - seconds) < 120 else { continue }
                    if let best, delta > best.delta ||
                        (delta == best.delta && item.id.uuidString >= best.id.uuidString) { continue }
                    best = (item.id, delta)
                }
            }
            if let best {
                result[log.id] = best.id
                consumed.insert(best.id)
            }
        }
        return result
    }
}

extension WorkoutSummary {
    @MainActor var studioActivityTitle: String {
        if isSports, let sportName, !sportName.isEmpty { return sportName }
        return HomeCompletedWorkoutPresentation.title(for: activity)
    }

    var studioDurationText: String {
        ATHLTHWorkoutSummaryEngine.durationText(ATHLTHWorkoutSummaryEngine.positive(duration))
    }


    // Only identical recordings can supply missing measurements. A time-only
    // match suppresses duplicates but is never used to transfer health data.
    fileprivate init(primary: Self, fallback: Self) {
        id = primary.id
        activity = primary.activity
        startDate = primary.startDate
        endDate = primary.endDate
        duration = ATHLTHWorkoutSummaryEngine.positive(primary.duration) ?? fallback.duration
        isSports = primary.isSports
        sportName = primary.sportName
        isIndoor = primary.isIndoor ?? fallback.isIndoor
        distanceMeters = ATHLTHWorkoutSummaryEngine.positive(primary.distanceMeters)
            ?? ATHLTHWorkoutSummaryEngine.positive(fallback.distanceMeters)
        activeEnergyKilocalories = ATHLTHWorkoutSummaryEngine.positive(primary.activeEnergyKilocalories)
            ?? ATHLTHWorkoutSummaryEngine.positive(fallback.activeEnergyKilocalories)
        averageHeartRate = ATHLTHWorkoutSummaryEngine.positive(primary.averageHeartRate)
            ?? ATHLTHWorkoutSummaryEngine.positive(fallback.averageHeartRate)
        maximumHeartRate = ATHLTHWorkoutSummaryEngine.positive(primary.maximumHeartRate)
            ?? ATHLTHWorkoutSummaryEngine.positive(fallback.maximumHeartRate)
    }

    /// The underlying workout is kept in ATHLTH's account-scoped local store.
    /// Do not invent Health metrics that the user never recorded.
    init?(localPhoneWorkout workout: PhoneWorkout) {
        guard let end = workout.end, end >= workout.start else { return nil }
        let elapsed = workout.elapsed(at: end)
        guard elapsed.isFinite, elapsed >= 0 else { return nil }
        id = workout.healthID ?? workout.id
        activity = workout.walking ? .walking : .running
        startDate = workout.start
        endDate = end
        duration = elapsed
        distanceMeters = workout.distanceMeters.isFinite && workout.distanceMeters > 0 ? workout.distanceMeters : nil
        activeEnergyKilocalories = ATHLTHWorkoutSummaryEngine.positive(workout.measuredActiveCalories)
        averageHeartRate = ATHLTHWorkoutSummaryEngine.positive(workout.measuredAverageHeartRate)
        maximumHeartRate = ATHLTHWorkoutSummaryEngine.positive(workout.measuredMaximumHeartRate)
        isIndoor = workout.runEnvironment.map { $0 == .treadmill || $0 == .indoor }
    }

    init(localStrengthWorkout: StrengthWorkoutLog) {
        id = localStrengthWorkout.healthMetrics.healthKitWorkoutUUID
            ?? localStrengthWorkout.id
        activity = .strength
        startDate = localStrengthWorkout.startedAt
        endDate = localStrengthWorkout.endedAt ?? localStrengthWorkout.startedAt
        duration = localStrengthWorkout.recordedSessionDuration
        distanceMeters = nil
        activeEnergyKilocalories = ATHLTHWorkoutSummaryEngine.positive(localStrengthWorkout.healthMetrics.activeCalories)
        averageHeartRate = ATHLTHWorkoutSummaryEngine.positive(localStrengthWorkout.healthMetrics.averageHeartRate)
        maximumHeartRate = ATHLTHWorkoutSummaryEngine.positive(localStrengthWorkout.healthMetrics.maxHeartRate)
        isIndoor = nil
    }
}


/// Home and Studio can retain this owner-local projection while rendering.
/// The result is recomputed on real changes, never on unrelated timer ticks.
final class ATHLTHRecordedWorkoutProjection {
    private struct Key: Equatable {
        let account: UUID
        let health: [WorkoutSummary]
        let strength: [StrengthWorkoutLog]
        let endurance: [WorkoutSummary]
        let walks: Set<UUID>
    }
    private let memo = ATHLTHProjectionMemo<Key, [WorkoutSummary]>()

    func recordings(account: UUID, health: [WorkoutSummary], strength: [StrengthWorkoutLog],
                    endurance: [WorkoutSummary] = []) -> [WorkoutSummary] {
        // Runs the athlete has confirmed were walks. Originals stay unchanged.
        let walks = ATHLTHActivityCorrectionStore.walks(for: account)
        return memo.value(for: Key(account: account, health: health, strength: strength, endurance: endurance, walks: walks)) {
            let signpost = ATHLTHPerformance.begin("RecordedWorkoutProjection")
            defer { ATHLTHPerformance.end("RecordedWorkoutProjection", id: signpost) }
            return ATHLTHActivityCorrectionStore.apply(walks, to: ATHLTHStudioRecordedWorkouts.merged(
                health: health, localStrength: strength, localEndurance: endurance))
        }
    }
}


extension ATHLTHRecordedWorkoutProjection {
    /// One account-scoped input policy for all Studio read-only analytics.
    /// No new recording is created and no HealthKit authorization is inferred.
    @MainActor
    func recordings(session: AppSessionStore, health: HealthKitManager,
                    strength: StrengthWorkoutStore, phone: IPhoneWorkoutStore) -> [WorkoutSummary] {
        guard session.signedIn else { return [] }
        let account = session.profile.userID
        return recordings(account: account,
            health: health.healthDataAvailable && health.hasRequestedAuthorization ? health.workouts : [],
            strength: strength.recordingAccountID == account ? strength.workoutHistory : [],
            endurance: phone.recordingAccountID == account
                ? phone.history.compactMap { WorkoutSummary(localPhoneWorkout: $0) } : [])
    }
}
