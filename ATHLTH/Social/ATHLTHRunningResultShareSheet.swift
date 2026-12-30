import CoreLocation
import SwiftUI

/// Dedicated ATHLTH result share experience. No posting or OS share happens
/// until the athlete explicitly chooses one of the actions below.
struct ATHLTHRunningResultShareSheet: View {
    let workout: SocialPublishableWorkout
    let averageHeartRateBPM: Double?
    let elevationGainMeters: Double?
    let rawRoute: [CLLocation]
    let highlights: [ATHLTHRunningResultInsights.KilometerSplit]
    var intervalPerformance: ATHLTHCompletedRunningPerformance? = nil

    @EnvironmentObject private var social: SocialStore

    var body: some View {
        ATHLTHWorkoutShareComposer(payload: .init(
            workout: workout,
            averageHeartRate: averageHeartRateBPM,
            shareRoute: ATHLTHShareRoute(rawRoute),
            elevationGain: elevationGainMeters,
            bestKilometer: ATHLTHRunningResultInsights.bestKilometer(highlights)?.durationSeconds,
            phase: intervalPerformance.map { $0.title + " · " + String($0.workSteps.count) + " " + ATHLTHLocalization.choose(english: "efforts", norwegian: "drag") },
            partners: social.acceptedTrainingPartnerNames(for: workout.id, startedAt: workout.startDate)
        )).equatable()
    }
}
