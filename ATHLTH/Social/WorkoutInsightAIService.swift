import CryptoKit
import Foundation
import Supabase

private struct WorkoutAIInsightRequest: Encodable {
    let context: WorkoutAIInsightContext
}

private struct WorkoutAIInsightCacheEntry: Codable {
    let signature: String
    let insight: WorkoutAIInsight
}

final class WorkoutInsightAIService {
    private let client: SupabaseClient
    private let defaults: UserDefaults

    init(
        client: SupabaseClient =
            SupabaseEnvironment.client,
        defaults: UserDefaults = .standard
    ) {
        self.client = client
        self.defaults = defaults
    }

    func generate(
        workoutID: UUID,
        context: WorkoutAIInsightContext
    ) async throws -> WorkoutAIInsight {
        let owner = client.auth.currentUser?.id
        let norwegian = ATHLTHLocalization.isNorwegian
        let signature = "private-v2:" + (norwegian ? "nb:" : "en:") + Self.signature(for: context)
        let userScope = owner?.uuidString ?? "signed-out"
        let key =
            "athlth.workoutInsight.\(userScope).\(workoutID.uuidString)"

        if owner != nil, let data = defaults.data(
            forKey: key
        ),
        let cached =
            try? JSONDecoder().decode(
                WorkoutAIInsightCacheEntry.self,
                from: data
            ),
        cached.signature == signature {
            return cached.insight
        }

        let response = try await ATHLTHPrivateHealthInsights.workout(
            context, norwegian: norwegian)
        try Task.checkCancellation()
        guard client.auth.currentUser?.id == owner else { throw CancellationError() }

        let entry =
            WorkoutAIInsightCacheEntry(
                signature: signature,
                insight: response
            )

        if owner != nil, let data =
            try? JSONEncoder().encode(entry) {
            defaults.set(
                data,
                forKey: key
            )
        }

        return response
    }

    private static func signature(
        for context: WorkoutAIInsightContext
    ) -> String {
        var parts: [String] = [
            context.activity,
            rounded(context.durationSeconds),
            rounded(context.distanceMeters),
            rounded(
                context.averageHeartRateBPM
            ),
            rounded(
                context.maxHeartRateBPM
            ),
            rounded(
                context.elevationGainMeters
            ),
            "\(context.routePointCount)"
        ]

        for segment in context.segments {
            parts.append(segment.label)
            parts.append(
                rounded(
                    segment.distanceMeters
                )
            )
            parts.append(
                rounded(
                    segment.elevationGainMeters
                )
            )
            parts.append(
                rounded(
                    segment.averageHeartRateBPM
                )
            )
            parts.append(
                rounded(
                    segment.paceSecondsPerKilometer
                )
            )
        }

        parts.append(
            context.strengthTotalSets
                .map(String.init) ??
                "-"
        )
        parts.append(
            context.strengthTotalReps
                .map(String.init) ??
                "-"
        )
        parts.append(
            rounded(
                context
                    .strengthTotalVolumeKilograms
            )
        )

        for muscle in
            context.strengthMuscleFocus ??
            [] {
            parts.append(muscle)
        }

        for exercise in
            context.strengthExercises ??
            [] {
            parts.append(exercise.name)
            parts.append(
                String(
                    exercise.completedSets
                )
            )
            parts.append(
                exercise.totalReps
                    .map(String.init) ??
                    "-"
            )
            parts.append(
                rounded(
                    exercise
                        .volumeKilograms
                )
            )
            parts.append(
                exercise.primaryMuscles
                    .joined(
                        separator: ","
                    )
            )
            parts.append(
                exercise.secondaryMuscles
                    .joined(
                        separator: ","
                    )
            )
        }

        let data = Data(parts.joined(separator: "|").utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func rounded(
        _ value: Double?
    ) -> String {
        guard let value else {
            return "-"
        }

        return String(
            format: "%.2f",
            value
        )
    }
}
