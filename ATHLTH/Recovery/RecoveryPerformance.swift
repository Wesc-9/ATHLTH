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
