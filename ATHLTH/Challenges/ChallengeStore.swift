import CoreLocation
import Foundation

@MainActor
final class ChallengeStore: ObservableObject {
    @Published private(set) var challenges: [ATHLTHChallenge] = [] {
        didSet {
            orderedMemo.clear()
            challengeIndex.clear()
            invitationMemo.clear()
            trainingMemo.clear()
        }
    }
    private let orderedMemo = ATHLTHProjectionMemo<Bool, [ATHLTHChallenge]>()
    private let challengeIndex = ATHLTHProjectionMemo<Bool, [UUID: ATHLTHChallenge]>()
    private let invitationMemo = ATHLTHBoundedProjectionMemo<UUID, [ATHLTHChallenge]>(capacity: 4)
    private let trainingMemo = ATHLTHBoundedProjectionMemo<UUID, [ATHLTHChallenge]>(capacity: 4)

    private(set) var accountID: UUID?
    /// Set when the account's challenges have been loaded from the server. The
    /// copy on the phone can miss what was made on another device.
    private(set) var remoteOwner: UUID?
    private var accountGeneration = UUID()
    private let storageDirectory: URL?

    init(storageDirectory: URL? = ChallengeStore.defaultStorageDirectory) {
        self.storageDirectory = storageDirectory
    }

    func switchAccount(_ owner: UUID?) {
        guard accountID != owner else { return }
        accountID = owner
        remoteOwner = nil
        accountGeneration = UUID()
        // The legacy shared cache has no reliable owner. Never display or
        // upload it under a new session; leave it intact for recovery.
        challenges = loadChallenges()
        refreshStatuses()
    }

    var visibleChallenges: [ATHLTHChallenge] {
        orderedMemo.value(for: true) {
            challenges.sorted { challengeSortDate($0) < challengeSortDate($1) }
        }
    }

    func challenge(id: UUID) -> ATHLTHChallenge? {
        challengeIndex.value(for: true) {
            Dictionary(challenges.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }[id]
    }

    func invitationParticipant(
        in challenge: ATHLTHChallenge,
        userID: UUID
    ) -> ChallengeParticipant? {
        challenge.participants.first {
            $0.userID == userID &&
            $0.state == .invited
        }
    }

    func incomingInvitations(
        for userID: UUID
    ) -> [ATHLTHChallenge] {
        invitationMemo.value(for: userID) {
            visibleChallenges.filter {
                invitationParticipant(in: $0, userID: userID) != nil &&
                $0.status != .completed && $0.status != .cancelled
            }
        }
    }

    func trainingChallenges(
        for userID: UUID
    ) -> [ATHLTHChallenge] {
        trainingMemo.value(for: userID) {
            visibleChallenges.filter { challenge in
                guard challenge.status == .active || challenge.status == .upcoming else { return false }
                return challenge.participants.contains {
                    $0.userID == userID && ($0.state == .creator || $0.state == .accepted)
                }
            }
        }
    }

    func replaceWithRemoteChallenges(
        _ remote: [ATHLTHChallenge], owner: UUID
    ) {
        guard accountID == owner else { return }
        remoteOwner = owner
        let normalized =
            remote.reduce(
                into:
                    [UUID: ATHLTHChallenge]()
            ) {
                partial,
                challenge in
                partial[challenge.id] =
                    challenge
            }

        // Incoming rows can arrive in an arbitrary database order. Stable
        // ordering and equality avoid publishing a whole new Challenges
        // screen or re-encoding local storage when nothing has changed.
        let updated = normalized.values.sorted {
            $0.id.uuidString < $1.id.uuidString
        }
        let existing = challenges.sorted {
            $0.id.uuidString < $1.id.uuidString
        }
        guard updated != existing else {
            refreshStatuses()
            return
        }
        challenges = updated
        refreshStatuses(persistIfChanged: false)
        persist()
    }

    func mergeRemoteChallenges(_ remote: [ATHLTHChallenge], owner: UUID) {
        guard accountID == owner else { return }
        // Batch merges into one @Published assignment. The previous loop
        // triggered a separate full Challenge screen redraw for every update.
        var updated = challenges
        // Legacy local data may contain duplicate IDs. Build the index
        // defensively; Dictionary(uniqueKeysWithValues:) would trap.
        var indices: [UUID: Int] = [:]
        for (offset, item) in updated.enumerated() {
            indices[item.id] = offset
        }
        var changed = false
        for remoteChallenge in remote {
            if let index = indices[remoteChallenge.id] {
                if updated[index] != remoteChallenge {
                    updated[index] = remoteChallenge
                    changed = true
                }
            } else {
                indices[remoteChallenge.id] = updated.count
                updated.append(remoteChallenge)
                changed = true
            }
        }

        if changed {
            challenges = updated
            refreshStatuses(persistIfChanged: false)
            persist()
        }
    }

    func add(_ challenge: ATHLTHChallenge) {
        guard accountID == challenge.creatorID else { return }
        challenges.append(challenge)
        refreshStatuses()
        persist()
    }

    func remove(_ challengeID: UUID) {
        challenges.removeAll {
            $0.id == challengeID
        }
        persist()
    }

    func update(_ challenge: ATHLTHChallenge) {
        guard let index = challenges.firstIndex(where: { $0.id == challenge.id }) else {
            return
        }

        guard !challenges[index].rulesAreLocked || challenge.rules == challenges[index].rules else {
            return
        }

        challenges[index] = challenge
        refreshStatuses()
        persist()
    }

    func cancel(_ challengeID: UUID) {
        guard let index = challenges.firstIndex(where: { $0.id == challengeID }) else {
            return
        }

        challenges[index].status = .cancelled
        persist()
    }

    func removeParticipant(
        challengeID: UUID,
        participantID: UUID
    ) {
        guard
            let challengeIndex =
                challenges.firstIndex(
                    where: {
                        $0.id == challengeID
                    }
                )
        else {
            return
        }

        challenges[challengeIndex]
            .participants
            .removeAll {
                $0.id == participantID
            }

        refreshStatuses()
        persist()
    }

    func setParticipantState(
        challengeID: UUID,
        participantID: UUID,
        state: ChallengeParticipantState
    ) {
        guard let challengeIndex = challenges.firstIndex(where: { $0.id == challengeID }),
              let participantIndex = challenges[challengeIndex].participants.firstIndex(
                where: { $0.id == participantID }
              )
        else {
            return
        }

        challenges[challengeIndex].participants[participantIndex].state = state
        challenges[challengeIndex].participants[participantIndex].respondedAt = Date()
        refreshStatuses()
        persist()
    }

    func checkIn(
        challengeID: UUID,
        participantID: UUID,
        currentLocation: CLLocation? = nil
    ) {
        guard let index = challenges.firstIndex(where: { $0.id == challengeID }),
              let meetup = challenges[index].rules.meetup
        else {
            return
        }

        let meetupLocation = CLLocation(
            latitude: meetup.latitude,
            longitude: meetup.longitude
        )
        let distance = currentLocation.map { $0.distance(from: meetupLocation) }
        let verified = distance.map { $0 <= meetup.checkInRadiusMeters } ?? false

        challenges[index].checkIns.removeAll {
            $0.participantID == participantID
        }
        challenges[index].checkIns.append(
            ChallengeMeetupCheckIn(
                participantID: participantID,
                distanceFromMeetupMeters: distance,
                verifiedNearMeetup: verified
            )
        )
        persist()
    }

    func submitManualStrengthAttempt(
        challengeID: UUID,
        participantID: UUID,
        participantName: String,
        weightKilograms: Double?,
        reps: Int?,
        volumeKilograms: Double?,
        note: String?
    ) throws {
        guard let index = challenges.firstIndex(where: { $0.id == challengeID }) else {
            throw ChallengeStoreError.challengeNotFound
        }

        var challenge = challenges[index]

        guard challenge.sport == .strength else {
            throw ChallengeStoreError.invalidAttempt
        }

        guard challenge.rules.verificationPolicy.allowsManual else {
            throw ChallengeStoreError.manualNotAllowed
        }

        guard challenge.canCountWorkout(
            startedAt: Date(),
            participantID: participantID
        ) else {
            throw ChallengeStoreError.outsideChallengeWindow
        }

        guard let owner = accountID,
              challenge.participants.contains(where: { $0.id == participantID && $0.userID == owner }),
              canRecordAttempt(in: challenge, participantID: participantID),
              weightKilograms.map({ $0.isFinite && $0 >= 0 }) ?? true,
              volumeKilograms.map({ $0.isFinite && $0 >= 0 }) ?? true,
              reps.map({ $0 > 0 }) ?? true else { throw ChallengeStoreError.invalidAttempt }
        let evaluation = try manualStrengthScore(
            rules: challenge.rules,
            weightKilograms: weightKilograms,
            reps: reps,
            volumeKilograms: volumeKilograms
        )

        guard evaluation.score.isFinite else { throw ChallengeStoreError.invalidAttempt }
        let attempt = ChallengeAttempt(
            id: UUID(),
            challengeID: challenge.id,
            participantID: participantID,
            userID: challenge.participants.first(where: { $0.id == participantID })?.userID,
            participantName: participantName,
            submittedAt: Date(),
            startedAt: nil,
            endedAt: nil,
            verification: .manual,
            sourceWorkoutID: nil,
            durationSeconds: nil,
            distanceMeters: nil,
            weightKilograms: weightKilograms,
            reps: reps,
            volumeKilograms: volumeKilograms,
            routeMatchPercent: nil,
            score: evaluation.score,
            detail: evaluation.detail,
            manualNote: note?.trimmingCharacters(in: .whitespacesAndNewlines),
            isEligible: true,
            ineligibilityReason: nil
        )

        challenge.attempts.append(attempt)
        challenges[index] = challenge
        refreshStatuses()
        persist()
    }

    func ingestStrengthWorkout(
        _ workout: StrengthWorkoutLog,
        userID: UUID,
        displayName: String
    ) {
        guard accountID == userID, workout.isFinished else { return }

        let candidateIDs = challenges
            .filter {
                $0.sport == .strength &&
                $0.rules.verificationPolicy.allowsVerified
            }
            .map(\.id)

        for challengeID in candidateIDs {
            guard let challengeIndex = challenges.firstIndex(where: { $0.id == challengeID }),
                  let participant = participant(
                    in: challenges[challengeIndex],
                    userID: userID
                  )
            else {
                continue
            }

            let challenge = challenges[challengeIndex]
            guard challenge.canCountWorkout(
                startedAt: workout.startedAt,
                participantID: participant.id
            ) else { continue }
            guard canRecordAttempt(in: challenge, participantID: participant.id),
                  let evaluation = strengthScore(
                workout: workout,
                rules: challenge.rules
            ), evaluation.score.isFinite else {
                continue
            }

            let eventKey = "strength-\(workout.id.uuidString)-challenge-\(challenge.id.uuidString)"
            guard !challenge.attempts.contains(where: {
                $0.manualNote == eventKey
            }) else {
                continue
            }

            let attempt = ChallengeAttempt(
                id: UUID(),
                challengeID: challenge.id,
                participantID: participant.id,
                userID: userID,
                participantName: displayName,
                submittedAt: workout.endedAt ?? Date(),
                startedAt: workout.startedAt,
                endedAt: workout.endedAt,
                verification: .athlth,
                sourceWorkoutID: workout.id,
                durationSeconds: workout.endedAt?.timeIntervalSince(workout.startedAt),
                distanceMeters: nil,
                weightKilograms: evaluation.weight,
                reps: evaluation.reps,
                volumeKilograms: evaluation.volume,
                routeMatchPercent: nil,
                score: evaluation.score,
                detail: evaluation.detail,
                manualNote: eventKey,
                isEligible: evaluation.isEligible,
                ineligibilityReason: evaluation.reason
            )

            challenges[challengeIndex].attempts.append(attempt)
        }

        refreshStatuses()
        persist()
    }

    func ingestWatchWorkout(
        _ result: WatchWorkoutResult,
        health: HealthKitManager,
        userID: UUID,
        displayName: String,
        maximumHeartRateBPM: Int?
    ) async {
        guard accountID == userID else { return }
        let generation = accountGeneration
        let candidateIDs = challenges
            .filter { challenge in
                guard challenge.rules.verificationPolicy.allowsVerified,
                      challenge.scoringStartDate != nil
                else {
                    return false
                }

                switch challenge.sport {
                case .running:
                    return result.kind == .running
                case .walking:
                    return result.kind == .walking
                case .heartRate:
                    return result.healthKitWorkoutUUID != nil
                case .strength:
                    return false
                }
            }
            .map(\.id)

        for challengeID in candidateIDs {
            guard accountGeneration == generation, !Task.isCancelled else { return }
            guard let challengeIndex =
                    challenges.firstIndex(
                        where: { $0.id == challengeID }
                    ),
                  let participant = participant(
                      in: challenges[challengeIndex],
                      userID: userID
                  )
            else {
                continue
            }

            let challenge = challenges[challengeIndex]
            guard challenge.canCountWorkout(
                startedAt: result.startedAt,
                participantID: participant.id
            ) else { continue }

            guard canRecordAttempt(
                in: challenge,
                participantID: participant.id
            ) else {
                continue
            }

            let sourceID =
                result.healthKitWorkoutUUID ?? result.id
            let sourceKey = sourceID.uuidString

            guard !challenge.attempts.contains(
                where: {
                    $0.sourceWorkoutID == sourceID ||
                    $0.manualNote == "watch-\(sourceKey)"
                }
            ) else {
                continue
            }

            switch challenge.sport {
            case .running, .walking:
                let evidence =
                    await health.challengeRunningEvidence(
                        for: result,
                        rules: challenge.rules
                    )

                guard challenge.canCountWorkout(
                    startedAt: evidence.startedAt,
                    participantID: participant.id
                ) else { continue }

                let attempt = ChallengeAttempt(
                    id: UUID(),
                    challengeID: challenge.id,
                    participantID: participant.id,
                    userID: userID,
                    participantName: displayName,
                    submittedAt: result.endedAt,
                    startedAt: evidence.startedAt,
                    endedAt: evidence.endedAt,
                    verification: .appleHealth,
                    sourceWorkoutID: sourceID,
                    durationSeconds:
                        evidence.durationSeconds,
                    distanceMeters:
                        evidence.distanceMeters,
                    weightKilograms: nil,
                    reps: nil,
                    volumeKilograms: nil,
                    routeMatchPercent:
                        evidence.routeMatchPercent,
                    score: evidence.score,
                    detail: evidence.detail,
                    manualNote: "watch-\(sourceKey)",
                    isEligible: evidence.isEligible,
                    ineligibilityReason:
                        evidence.ineligibilityReason
                )

                guard accountGeneration == generation, !Task.isCancelled else { return }
                appendQueriedAttempt(attempt, expectedRules: challenge.rules)

            case .heartRate:
                guard let maximumHeartRateBPM,
                      let workoutID =
                        result.healthKitWorkoutUUID,
                      let evidence =
                        await health
                            .challengeHeartRateEvidence(
                                workoutID: workoutID,
                                rules: challenge.rules,
                                maximumHeartRateBPM:
                                    maximumHeartRateBPM
                            )
                else {
                    continue
                }

                guard challenge.canCountWorkout(
                    startedAt: evidence.startedAt,
                    participantID: participant.id
                ) else { continue }

                let attempt = ChallengeAttempt(
                    id: UUID(),
                    challengeID: challenge.id,
                    participantID: participant.id,
                    userID: userID,
                    participantName: displayName,
                    submittedAt: result.endedAt,
                    startedAt: evidence.startedAt,
                    endedAt: evidence.endedAt,
                    verification: .appleHealth,
                    sourceWorkoutID: workoutID,
                    durationSeconds:
                        evidence.zoneTimeSeconds,
                    distanceMeters: nil,
                    weightKilograms: nil,
                    reps: nil,
                    volumeKilograms: nil,
                    routeMatchPercent: nil,
                    score: evidence.score,
                    detail: evidence.detail,
                    manualNote: "watch-\(sourceKey)",
                    isEligible: evidence.isEligible,
                    ineligibilityReason:
                        evidence.ineligibilityReason
                )

                guard accountGeneration == generation, !Task.isCancelled else { return }
                appendQueriedAttempt(attempt, expectedRules: challenge.rules)

            case .strength:
                break
            }
        }

        refreshStatuses()
        persist()
    }

    func syncHeartRateHealthWorkouts(
        health: HealthKitManager,
        userID: UUID,
        displayName: String,
        maximumHeartRateBPM: Int
    ) async {
        guard accountID == userID else { return }
        let generation = accountGeneration
        let challengeIDs = challenges
            .filter {
                $0.sport == .heartRate &&
                $0.rules.verificationPolicy.allowsVerified &&
                $0.status != .cancelled
            }
            .map(\.id)

        guard !challengeIDs.isEmpty else {
            return
        }

        var didChange = false

        for challengeID in challengeIDs {
            guard accountGeneration == generation, !Task.isCancelled else { return }
            guard let challengeIndex =
                    challenges.firstIndex(
                        where: { $0.id == challengeID }
                    ),
                  let participant = participant(
                      in: challenges[challengeIndex],
                      userID: userID
                  )
            else {
                continue
            }

            let challenge = challenges[challengeIndex]

            for workout in health.workouts {
                guard challenge.canCountWorkout(
                    startedAt: workout.startDate,
                    participantID: participant.id
                ) else {
                    continue
                }

                guard accountGeneration == generation, !Task.isCancelled else { return }
                guard let current = self.challenge(id: challengeID),
                      current.rules == challenge.rules,
                      !current.attempts.contains(where: { $0.sourceWorkoutID == workout.id }),
                      canRecordAttempt(in: current, participantID: participant.id)
                else { continue }

                guard let evidence =
                    await health.challengeHeartRateEvidence(
                        workoutID: workout.id,
                        rules: challenge.rules,
                        maximumHeartRateBPM:
                            maximumHeartRateBPM
                    )
                else {
                    continue
                }

                guard challenge.canCountWorkout(
                    startedAt: evidence.startedAt,
                    participantID: participant.id
                ) else { continue }

                let attempt = ChallengeAttempt(
                    id: UUID(),
                    challengeID: challenge.id,
                    participantID: participant.id,
                    userID: userID,
                    participantName: displayName,
                    submittedAt: workout.endDate,
                    startedAt: evidence.startedAt,
                    endedAt: evidence.endedAt,
                    verification: .appleHealth,
                    sourceWorkoutID: workout.id,
                    durationSeconds:
                        evidence.zoneTimeSeconds,
                    distanceMeters: nil,
                    weightKilograms: nil,
                    reps: nil,
                    volumeKilograms: nil,
                    routeMatchPercent: nil,
                    score: evidence.score,
                    detail: evidence.detail,
                    manualNote: "health-\(workout.id.uuidString)",
                    isEligible: evidence.isEligible,
                    ineligibilityReason:
                        evidence.ineligibilityReason
                )

                guard accountGeneration == generation, !Task.isCancelled else { return }
                didChange = appendQueriedAttempt(attempt, expectedRules: challenge.rules) || didChange

                if challenge.rules.allowMultipleAttempts ==
                    false {
                    break
                }
            }
        }

        if didChange {
            refreshStatuses()
            persist()
        }
    }

    func leaderboard(for challengeID: UUID) -> [ChallengeLeaderboardEntry] {
        guard let challenge = challenge(id: challengeID),
              challenge.scoringStartDate != nil,
              challenge.status != .cancelled,
              !challenge.expiredWithoutOpponent() else {
            return []
        }

        let participants = challenge.participants.filter {
            $0.state == .creator || $0.state == .accepted
        }

        var scored: [(participant: ChallengeParticipant, attempt: ChallengeAttempt?, score: Double?, count: Int)] = []

        // Partition once; avoid rescanning every attempt for each athlete.
        // Preserve attempt order and all existing eligibility/tie rules.
        let eligibleIDs = Set(participants.map(\.id))
        let attemptsByParticipant = Dictionary(grouping: challenge.attempts.filter {
            eligibleIDs.contains($0.participantID) && challenge.countsAttempt($0)
        }, by: { $0.participantID })
        for participant in participants {
            let attempts = attemptsByParticipant[participant.id] ?? []

            if challenge.rules.scoring == .mostDistance {
                let totalScore = attempts.reduce(0) {
                    $0 + ($1.distanceMeters ?? 0)
                }

                let representative = attempts.max {
                    ($0.distanceMeters ?? 0) < ($1.distanceMeters ?? 0)
                }

                scored.append(
                    (
                        participant,
                        representative,
                        attempts.isEmpty ? nil : totalScore,
                        attempts.count
                    )
                )
            } else if
                challenge.rules.scoring ==
                    .heartRateZoneTime &&
                (
                    challenge.rules
                        .heartRateAggregation ??
                    .totalChallenge
                ) == .totalChallenge
            {
                let totalScore = attempts.reduce(0) {
                    $0 + $1.score
                }

                let representative = attempts.max {
                    $0.score < $1.score
                }

                scored.append(
                    (
                        participant,
                        representative,
                        attempts.isEmpty ? nil : totalScore,
                        attempts.count
                    )
                )
            } else {
                let selectedAttempt: ChallengeAttempt?

                switch challenge.rules.attemptPolicy ?? .best {
                case .best:
                    selectedAttempt =
                        attempts.sorted { lhs, rhs in
                            if challenge.rules.scoring
                                .prefersLowerScore {
                                return lhs.score < rhs.score
                            }
                            return lhs.score > rhs.score
                        }
                        .first

                case .first:
                    selectedAttempt =
                        attempts.min {
                            $0.submittedAt < $1.submittedAt
                        }

                case .latest:
                    selectedAttempt =
                        attempts.max {
                            $0.submittedAt < $1.submittedAt
                        }
                }

                scored.append(
                    (
                        participant,
                        selectedAttempt,
                        selectedAttempt?.score,
                        attempts.count
                    )
                )
            }
        }

        let ranked = scored
            .filter { $0.score != nil }
            .sorted { lhs, rhs in
                guard let left = lhs.score, let right = rhs.score else {
                    return lhs.score != nil
                }

                if challenge.rules.scoring.prefersLowerScore {
                    return left < right
                }
                return left > right
            }

        var ranksByParticipant: [UUID: Int] = [:]
        for (index, item) in ranked.enumerated() {
            ranksByParticipant[item.participant.id] = index + 1
        }

        return scored
            .map {
                ChallengeLeaderboardEntry(
                    participant: $0.participant,
                    bestAttempt: $0.attempt,
                    score: $0.score,
                    attemptCount: $0.count,
                    rank: ranksByParticipant[$0.participant.id]
                )
            }
            .sorted {
                switch ($0.rank, $1.rank) {
                case let (.some(left), .some(right)):
                    return left < right
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                case (.none, .none):
                    return $0.participant.displayName < $1.participant.displayName
                }
            }
    }

    func refreshStatuses(
        now: Date = Date(), persistIfChanged: Bool = true
    ) {
        var changed = false
        // Mutating @Published updated[index] in a loop emits one UI
        // invalidation per challenge. Recalculate off the published
        // collection and publish once only if a status actually changes.
        var updated = challenges

        for index in updated.indices {
            // Check this before the completed guard: older clients may have
            // persisted a false completed result before an invite was accepted.
            if updated[index].expiredWithoutOpponent(at: now) {
                if updated[index].status != .cancelled {
                    updated[index].status = .cancelled
                    changed = true
                }
                continue
            }

            if updated[index].status == .cancelled ||
                updated[index].status == .completed ||
                updated[index].status == .draft {
                continue
            }

            if let endsAt = updated[index].rules.endsAt,
               now >= endsAt {
                updated[index].status = .completed
                changed = true
                continue
            }

            if let scoringStart = updated[index].scoringStartDate,
               now >= scoringStart {
                if updated[index].rules.lockRulesAtStart &&
                    updated[index].rulesLockedAt == nil {
                    updated[index].rulesLockedAt = scoringStart
                    changed = true
                }

                if updated[index].status != .active {
                    updated[index].status = .active
                    changed = true
                }
            } else {
                let nextStatus: ATHLTHChallengeStatus =
                    updated[index].scoringStartDate != nil ? .upcoming : .invited

                if updated[index].status != nextStatus {
                    updated[index].status = nextStatus
                    changed = true
                }
            }
        }

        if changed {
            challenges = updated
            if persistIfChanged { persist() }
        }
    }

    /// Health queries suspend the main actor. Re-resolve identity, rules,
    /// eligibility and duplicate evidence against the latest server snapshot.
    @discardableResult
    func appendQueriedAttempt(_ attempt: ChallengeAttempt, expectedRules: ATHLTHChallengeRules) -> Bool {
        guard let owner = accountID, attempt.userID == owner,
              attempt.score.isFinite, attempt.verification != .manual,
              let index = challenges.firstIndex(where: { $0.id == attempt.challengeID }) else { return false }
        let current = challenges[index]
        guard current.rules == expectedRules, current.rules.verificationPolicy.allowsVerified,
              current.participants.contains(where: { $0.id == attempt.participantID && $0.userID == owner }),
              current.showsAttempt(attempt),
              !current.attempts.contains(where: { $0.id == attempt.id || (attempt.sourceWorkoutID != nil && $0.sourceWorkoutID == attempt.sourceWorkoutID) }),
              canRecordAttempt(in: current, participantID: attempt.participantID) else { return false }
        challenges[index].attempts.append(attempt)
        persist()
        return true
    }

    private func canRecordAttempt(
        in challenge: ATHLTHChallenge,
        participantID: UUID
    ) -> Bool {
        let eligibleAttempts =
            challenge.attempts.filter {
                $0.participantID == participantID &&
                challenge.countsAttempt($0)
            }

        if !challenge.rules.allowMultipleAttempts {
            return eligibleAttempts.isEmpty
        }

        guard let maximum =
                challenge.rules.maximumAttempts,
              maximum > 0
        else {
            return true
        }

        return eligibleAttempts.count < maximum
    }

    private func participant(
        in challenge: ATHLTHChallenge,
        userID: UUID
    ) -> ChallengeParticipant? {
        challenge.participants.first {
            $0.userID == userID &&
            ($0.state == .creator || $0.state == .accepted)
        }
    }

    private func manualStrengthScore(
        rules: ATHLTHChallengeRules,
        weightKilograms: Double?,
        reps: Int?,
        volumeKilograms: Double?
    ) throws -> (score: Double, detail: String) {
        switch rules.scoring {
        case .heaviestWeight:
            guard let weightKilograms, weightKilograms > 0 else {
                throw ChallengeStoreError.missingRequiredValue
            }
            return (
                weightKilograms,
                "\(Self.kg(weightKilograms)) kg · Manual"
            )

        case .mostReps:
            guard let reps, reps > 0 else {
                throw ChallengeStoreError.missingRequiredValue
            }

            if let required = rules.fixedWeightKilograms {
                guard let weightKilograms,
                      abs(weightKilograms - required) <= 0.1
                else {
                    throw ChallengeStoreError.weightRequirementNotMet
                }

                return (
                    Double(reps),
                    "\(reps) reps @ \(Self.kg(weightKilograms)) kg · Manual"
                )
            }

            return (Double(reps), "\(reps) reps · Manual")

        case .exerciseVolume, .workoutVolume:
            let resolvedVolume: Double

            if let volumeKilograms, volumeKilograms > 0 {
                resolvedVolume = volumeKilograms
            } else if let weightKilograms, let reps,
                      weightKilograms > 0, reps > 0 {
                resolvedVolume = weightKilograms * Double(reps)
            } else {
                throw ChallengeStoreError.missingRequiredValue
            }

            return (
                resolvedVolume,
                "\(Self.kg(resolvedVolume)) kg volume · Manual"
            )

        case .fastestDistance, .farthestInTime, .mostDistance, .fastestRoute,
                .heartRateZoneTime:
            throw ChallengeStoreError.invalidAttempt
        }
    }

    private func strengthScore(
        workout: StrengthWorkoutLog,
        rules: ATHLTHChallengeRules
    ) -> (
        score: Double,
        weight: Double?,
        reps: Int?,
        volume: Double?,
        detail: String,
        isEligible: Bool,
        reason: String?
    )? {
        let normalizedExercise = rules.exerciseName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let exercises = workout.exercises.filter { exercise in
            guard let normalizedExercise, !normalizedExercise.isEmpty else {
                return true
            }

            return exercise.exercise.name
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() == normalizedExercise
        }

        switch rules.scoring {
        case .heaviestWeight:
            let sets = exercises.flatMap(\.sets).filter(\.isCompleted)
            guard let best = sets
                .compactMap({ set -> (Double, Int?)? in
                    guard let weight = set.completedWeightKilograms,
                          weight > 0
                    else {
                        return nil
                    }
                    return (weight, set.completedReps)
                })
                .max(by: { $0.0 < $1.0 })
            else {
                return nil
            }

            return (
                best.0,
                best.0,
                best.1,
                nil,
                "\(Self.kg(best.0)) kg\(best.1.map { " × \($0)" } ?? "")",
                true,
                nil
            )

        case .mostReps:
            let requiredWeight = rules.fixedWeightKilograms
            let qualifying = exercises.flatMap(\.sets).compactMap { set -> (Int, Double?)? in
                guard set.isCompleted,
                      let reps = set.completedReps,
                      reps > 0
                else {
                    return nil
                }

                if let requiredWeight {
                    guard let weight = set.completedWeightKilograms,
                          abs(weight - requiredWeight) <= 0.1
                    else {
                        return nil
                    }
                    return (reps, weight)
                }

                return (reps, set.completedWeightKilograms)
            }

            guard let best = qualifying.max(by: { $0.0 < $1.0 }) else {
                return (
                    0,
                    nil,
                    nil,
                    nil,
                    ATHLTHLocalization.choose(english: "No qualifying set", norwegian: "Ingen gyldige sett"),
                    false,
                    requiredWeight.map {
                        ATHLTHLocalization.choose(english: "No completed set at \(Self.kg($0)) kg.", norwegian: "Ingen fullførte sett på \(Self.kg($0)) kg.")
                    } ?? ATHLTHLocalization.choose(english: "No completed set with reps was found.", norwegian: "Fant ingen fullførte sett med repetisjoner.")
                )
            }

            return (
                Double(best.0),
                best.1,
                best.0,
                nil,
                "\(best.0) reps\(best.1.map { " @ \(Self.kg($0)) kg" } ?? "")",
                true,
                nil
            )

        case .exerciseVolume:
            let volume = exercises
                .flatMap(\.sets)
                .reduce(0.0) { partial, set in
                    guard set.isCompleted,
                          let weight = set.completedWeightKilograms,
                          let reps = set.completedReps
                    else {
                        return partial
                    }

                    return partial + weight * Double(reps)
                }

            guard volume > 0 else { return nil }

            return (
                volume,
                nil,
                nil,
                volume,
                ATHLTHLocalization.choose(english: "\(Self.kg(volume)) kg exercise volume", norwegian: "\(Self.kg(volume)) kg volum i øvelsen"),
                true,
                nil
            )

        case .workoutVolume:
            guard workout.totalVolumeKilograms > 0 else { return nil }

            return (
                workout.totalVolumeKilograms,
                nil,
                nil,
                workout.totalVolumeKilograms,
                ATHLTHLocalization.choose(english: "\(Self.kg(workout.totalVolumeKilograms)) kg workout volume", norwegian: "\(Self.kg(workout.totalVolumeKilograms)) kg volum i økten"),
                true,
                nil
            )

        case .fastestDistance, .farthestInTime, .mostDistance, .fastestRoute,
                .heartRateZoneTime:
            return nil
        }
    }

    private func challengeSortDate(_ challenge: ATHLTHChallenge) -> Date {
        if challenge.status == .active {
            return .distantPast
        }

        return challenge.rules.startsAt
    }

    private static func kg(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        if abs(value - value.rounded()) < 0.05, let rounded = Int(exactly: value.rounded()) {
            return String(rounded)
        }

        return String(format: "%.1f", value)
    }

    private func persist() {
        guard let url = storageURL,
              let data = try? JSONEncoder().encode(challenges)
        else {
            return
        }

        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
        } catch {
            return
        }
    }

    private func loadChallenges() -> [ATHLTHChallenge] {
        guard let url = storageURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(
                [ATHLTHChallenge].self,
                from: data
              )
        else {
            return []
        }

        return decoded
    }

    private var storageURL: URL? {
        guard let accountID else { return nil }
        return Self.storageURL(for: accountID, directory: storageDirectory)
    }

    nonisolated static var defaultStorageDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ATHLTH", isDirectory: true)
    }

    nonisolated private static func storageURL(for owner: UUID, directory: URL?) -> URL? {
        directory?.appendingPathComponent("challenges-v2-\(owner.uuidString.lowercased()).json", isDirectory: false)
    }

    nonisolated static func removeAccountCache(_ owner: UUID, directory: URL? = ChallengeStore.defaultStorageDirectory) {
        guard let url = storageURL(for: owner, directory: directory) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

enum ChallengeStoreError: LocalizedError {
    case challengeNotFound
    case invalidAttempt
    case manualNotAllowed
    case outsideChallengeWindow
    case missingRequiredValue
    case weightRequirementNotMet

    var errorDescription: String? {
        switch self {
        case .challengeNotFound:
            return ATHLTHLocalization.choose(english: "Challenge not found.", norwegian: "Fant ikke utfordringen.")
        case .invalidAttempt:
            return ATHLTHLocalization.choose(english: "This attempt does not match the challenge rules.", norwegian: "Forsøket følger ikke reglene for utfordringen.")
        case .manualNotAllowed:
            return ATHLTHLocalization.choose(english: "Manual attempts are not allowed in this challenge.", norwegian: "Manuelle forsøk er ikke tillatt i denne utfordringen.")
        case .outsideChallengeWindow:
            return ATHLTHLocalization.choose(english: "This attempt is outside the challenge time window.", norwegian: "Forsøket er utenfor tidsrommet for utfordringen.")
        case .missingRequiredValue:
            return ATHLTHLocalization.choose(english: "Enter the required result before submitting.", norwegian: "Legg inn resultatet før du sender.")
        case .weightRequirementNotMet:
            return ATHLTHLocalization.choose(english: "The entered weight does not match the required challenge weight.", norwegian: "Vekten du la inn, er ikke den samme som utfordringen krever.")
        }
    }
}
