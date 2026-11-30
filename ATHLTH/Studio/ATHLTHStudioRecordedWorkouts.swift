import Foundation

/// A read-only Studio projection. ATHLTH strength workouts can be completed
/// locally before Apple Health has imported the same activity. Retain those
/// recordings without double-counting linked HealthKit sessions.
enum ATHLTHStudioRecordedWorkouts {
    /// Only show a finish time when the recording actually contains one.
    /// Crossing midnight also includes the finish date to avoid ambiguity.
    static func timeRange(_ workout: WorkoutSummary) -> String {
        let start = workout.startDate.formatted(date: .omitted, time: .shortened)
        guard workout.duration.isFinite, workout.duration > 0,
              workout.endDate > workout.startDate else { return start }

        let sameDay = Calendar.current.isDate(
            workout.startDate, inSameDayAs: workout.endDate
        )
        let finish = workout.endDate.formatted(
            date: sameDay ? .omitted : .abbreviated, time: .shortened
        )
        return "\(start)–\(finish)"
    }

    static func merged(
        health: [WorkoutSummary],
        localStrength: [StrengthWorkoutLog],
        localEndurance: [WorkoutSummary] = []
    ) -> [WorkoutSummary] {
        var combined = health
        var knownIDs = Set(health.map(\.id))
        // Group existing Health strength workouts into two-minute buckets.
        // This avoids re-sorting the entire Health history every time Home
        // observes a new HealthKit or local-strength store update.
        func bucket(for date: Date) -> Int {
            Int(floor(date.timeIntervalSince1970 / 120))
        }
        var healthStrengthByBucket: [Int: [WorkoutSummary]] = [:]
        for workout in health where workout.activity == .strength {
            healthStrengthByBucket[bucket(for: workout.startDate), default: []]
                .append(workout)
        }

        func hasMatchingHealth(start: Date, duration: TimeInterval) -> Bool {
            let index = bucket(for: start)
            // Adjacent buckets preserve the previous strict +/-120 second
            // start-time and duration window, including bucket boundaries.
            for near in (index - 1)...(index + 1) {
                guard let candidates = healthStrengthByBucket[near] else {
                    continue
                }
                if candidates.contains(where: {
                    abs($0.startDate.timeIntervalSince(start)) < 120 &&
                        abs($0.duration - duration) < 120
                }) {
                    return true
                }
            }
            return false
        }

        for local in localStrength {
            guard let ended = local.endedAt,
                  ended >= local.startedAt else { continue }

            let recordedID = local.healthMetrics.healthKitWorkoutUUID ?? local.id
            if knownIDs.contains(recordedID) || knownIDs.contains(local.id) {
                continue
            }

            let localDuration = ended.timeIntervalSince(local.startedAt)
            if hasMatchingHealth(start: local.startedAt, duration: localDuration) {
                continue
            }

            knownIDs.insert(recordedID)
            knownIDs.insert(local.id)
            combined.append(WorkoutSummary(localStrengthWorkout: local))
        }
        // HealthKit links are authoritative. Only merge completed phone
        // workouts with the exact same recording identity, never by title.
        for local in localEndurance where local.endDate >= local.startDate {
            guard knownIDs.insert(local.id).inserted else { continue }
            combined.append(local)
        }
        return combined.sorted { $0.startDate > $1.startDate }
    }
}

extension WorkoutSummary {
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
        activeEnergyKilocalories = workout.measuredActiveCalories
        isIndoor = workout.runEnvironment.map { $0 == .treadmill }
    }

    init(localStrengthWorkout: StrengthWorkoutLog) {
        id = localStrengthWorkout.healthMetrics.healthKitWorkoutUUID
            ?? localStrengthWorkout.id
        activity = .strength
        startDate = localStrengthWorkout.startedAt
        endDate = localStrengthWorkout.endedAt ?? localStrengthWorkout.startedAt
        duration = max(0, endDate.timeIntervalSince(startDate))
        distanceMeters = nil
        activeEnergyKilocalories = localStrengthWorkout.healthMetrics.activeCalories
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
    }
    private let memo = ATHLTHProjectionMemo<Key, [WorkoutSummary]>()

    func recordings(account: UUID, health: [WorkoutSummary], strength: [StrengthWorkoutLog],
                    endurance: [WorkoutSummary] = []) -> [WorkoutSummary] {
        memo.value(for: Key(account: account, health: health, strength: strength, endurance: endurance)) {
            let signpost = ATHLTHPerformance.begin("RecordedWorkoutProjection")
            defer { ATHLTHPerformance.end("RecordedWorkoutProjection", id: signpost) }
            return ATHLTHStudioRecordedWorkouts.merged(health: health, localStrength: strength, localEndurance: endurance)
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
