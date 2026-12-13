import Foundation

struct RecoveryDerivedSnapshot: @unchecked Sendable {
    let statuses: [MuscleRecoveryStatus]
    let unmappedExerciseNames: [String]

    static let empty = RecoveryDerivedSnapshot(
        statuses: [],
        unmappedExerciseNames: []
    )
}

private struct RecoveryComputationPayload: @unchecked Sendable {
    let history: [StrengthWorkoutLog]
    let sorenessRatings: [String: RecoverySorenessLevel]
    let activityLoad: RecoveryTrainingLoadSummary
}

enum RecoveryDerivedSnapshotBuilder {
    static func build(
        history: [StrengthWorkoutLog],
        sorenessRatings: [String: RecoverySorenessLevel],
        activityLoad: RecoveryTrainingLoadSummary
    ) async -> RecoveryDerivedSnapshot {
        // Keep the caller lightweight. The history array is copy-on-write;
        // filtering the recovery window happens entirely off the main actor.
        let payload = RecoveryComputationPayload(
            history: history,
            sorenessRatings: sorenessRatings,
            activityLoad: activityLoad
        )
        let performanceID =
            ATHLTHPerformance.begin("RecoveryDerivedCompute")
        defer {
            ATHLTHPerformance.end(
                "RecoveryDerivedCompute",
                id: performanceID
            )
        }

        let worker = Task.detached(
            priority: .utility
        ) {
            guard !Task.isCancelled else { return RecoveryDerivedSnapshot.empty }
            let baselineStart =
                Date().addingTimeInterval(
                    -Double(MuscleRecoveryEngine.baselineDays) * 86_400
                )

            // Use completed-session chronology, not array order or start
            // date: a delayed Watch import can be out of order and a
            // session can finish within the baseline after starting earlier.
            let recentHistory = payload.history.filter {
                $0.isFinished && ($0.endedAt ?? $0.startedAt) >= baselineStart
            }

            guard !Task.isCancelled else { return RecoveryDerivedSnapshot.empty }
            return RecoveryDerivedSnapshot(
                statuses:
                    MuscleRecoveryEngine.statuses(
                        history: recentHistory,
                        sorenessRatings:
                            payload.sorenessRatings,
                        activityLoad:
                            payload.activityLoad
                    ),
                unmappedExerciseNames:
                    MuscleRecoveryEngine
                        .unmappedExerciseNames(
                            history:
                                recentHistory
                        )
            )
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }
}

/// Consent-gated local Coach input. It uses the same 14-day engine as Insights,
/// never promotes unrecorded groups, and never sends data to an AI provider.
@MainActor
enum ATHLTHCoachMuscleRecoveryContext {
    static func snapshot(userID: UUID, history: [StrengthWorkoutLog],
                         workouts: [WorkoutSummary], now: Date = Date()) async -> [RecoveryAIMuscleInput] {
        guard CoachHistoryPermission.isEnabled(userID: userID) else { return [] }
        let ratings = RecoverySorenessStore(accountID: userID).todayRatings
        let load = movementLoad(workouts, now: now)
        let result = await RecoveryDerivedSnapshotBuilder.build(history: history,
            sorenessRatings: ratings, activityLoad: load)
        guard !Task.isCancelled, CoachHistoryPermission.isEnabled(userID: userID) else { return [] }
        return result.statuses.map {
            RecoveryAIMuscleInput(name: $0.muscleGroup,
                recoveryPercent: ATHLTHMuscleRecoveryPresentation.percent($0),
                status: $0.statusTitle, completedSets: $0.completedSets)
        }
    }

    static func movementLoad(_ workouts: [WorkoutSummary], now: Date) -> RecoveryTrainingLoadSummary {
        let chronicStart = now.addingTimeInterval(-28 * 86400)
        let acuteStart = now.addingTimeInterval(-7 * 86400)
        let muscleStart = now.addingTimeInterval(-14 * 86400)
        var seen = Set<UUID>()
        let valid = workouts.filter {
            $0.startDate >= chronicStart && $0.endDate <= now &&
            $0.endDate >= $0.startDate && $0.duration.isFinite && $0.duration > 0 &&
            seen.insert($0.id).inserted
        }
        let chronic = valid.reduce(0.0) { $0 + $1.duration / 60 }
        let acute = valid.filter { $0.startDate >= acuteStart }.reduce(0.0) { $0 + $1.duration / 60 }
        let movement: [RecoveryMovementSession] = valid.filter { $0.endDate >= muscleStart }.compactMap { workout in
            switch workout.activity {
            case .running:
                return RecoveryMovementSession(endedAt: workout.endDate, runningMinutes: workout.duration / 60, walkingMinutes: 0)
            case .walking, .hiking:
                return RecoveryMovementSession(endedAt: workout.endDate, runningMinutes: 0, walkingMinutes: workout.duration / 60)
            default: return nil
            }
        }
        return RecoveryTrainingLoadSummary(acuteMinutes: acute,
            chronicWeeklyAverageMinutes: chronic > 0 ? chronic / 4 : nil, muscleMovementSessions: movement)
    }
}
