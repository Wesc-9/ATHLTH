import AVFoundation
import CoreLocation
import Foundation
@preconcurrency import HealthKit
import UIKit

@MainActor
enum ATHLTHWorkoutScreenAwake {
    private static var reasons: Set<String> = []

    static func set(
        _ enabled: Bool,
        reason: String
    ) {
        if enabled {
            reasons.insert(reason)
        } else {
            reasons.remove(reason)
        }

        refresh()
    }

    static func refresh() {
        let preference = UserDefaults.standard.object(forKey: "settings.keepWorkoutScreenAwake") as? Bool ?? true
        let shouldStayAwake = preference && !reasons.isEmpty

        if UIApplication.shared
            .isIdleTimerDisabled !=
            shouldStayAwake {
            UIApplication.shared
                .isIdleTimerDisabled =
                shouldStayAwake
        }
    }
}

enum ATHLTHRelayedPhoneLaunchCancellationPolicy {
    /// A permission callback may arrive later. It must not revive a
    /// rejected relay, but nor may it cancel a different/local recording.
    static func mayCancel(
        requestID: UUID,
        pendingID: UUID?,
        hasPendingStart: Bool,
        activeRecordingID: UUID?
    ) -> Bool {
        hasPendingStart &&
            pendingID == requestID &&
            activeRecordingID != requestID
    }
}

struct PhoneWorkoutPauseInterval: Codable, Equatable {
    let startedAt: Date
    var endedAt: Date?
}

/// Manually entered treadmill belt speed. Elapsed workout time excludes pauses;
/// entries are historical observations, not treadmill control commands.
/// One source of truth for iPhone recording and HealthKit export.
/// Legacy records with no environment are outdoor; generic indoor is not
/// a treadmill unless the athlete chose that recording environment.
enum ATHLTHPhoneRunEnvironmentPolicy {
    static func isIndoor(_ environment: RunEnvironment?) -> Bool {
        environment == .indoor || environment == .treadmill
    }
}

/// Converts a plan's target pace into a user-reported belt-speed selection.
/// This never controls treadmill hardware or claims sensor measurement.
enum ATHLTHTreadmillSpeedPolicy {
    static func kilometersPerHour(forPace secondsPerKilometer: Double) -> Double? {
        guard secondsPerKilometer.isFinite, secondsPerKilometer > 0 else { return nil }
        let speed = 3_600 / secondsPerKilometer
        guard speed.isFinite, (0.1...30).contains(speed) else { return nil }
        return (speed * 10).rounded() / 10
    }
}

struct PhoneTreadmillSpeedEntry: Codable, Hashable {
    let activeElapsedSeconds: TimeInterval
    let kilometersPerHour: Double
}

struct PhoneRouteCompletionSummary: Codable, Hashable {
    var routeID: UUID
    var routeTitle: String
    var routeMatchPercent: Double
    var averageDeviationMeters: Double
    var maxDeviationMeters: Double
    var distanceMeters: Double
    var durationSeconds: TimeInterval
    var leaderboardEligible: Bool
    var personalBest: Bool
    var leaderboardRank: Int? = nil
    var leaderboardFieldSize: Int? = nil
}

private enum IPhoneWorkoutHealthError: LocalizedError {
    case operationFailed(String)
    case workoutNotCreated

    var errorDescription: String? {
        switch self {
        case .operationFailed(let operation):
            return ATHLTHLocalization.choose(english: "Apple Health could not \(operation).", norwegian: "Apple Health kunne ikke fullføre: \(operation).")
        case .workoutNotCreated:
            return ATHLTHLocalization.choose(english: "Apple Health did not return the completed workout.", norwegian: "Apple Health returnerte ikke den fullførte økten.")
        }
    }
}

struct PhoneRoutePoint: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let accuracy: Double
    let timestamp: Date
    init(_ location: CLLocation) {
        latitude = location.coordinate.latitude; longitude = location.coordinate.longitude
        altitude = location.altitude; accuracy = location.horizontalAccuracy; timestamp = location.timestamp
    }
    var location: CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), altitude: altitude, horizontalAccuracy: accuracy, verticalAccuracy: -1, timestamp: timestamp)
    }
}

struct PhoneWorkout: Codable, Identifiable {
    var id = UUID()
    var walking: Bool
    var start: Date
    var end: Date?
    var accumulatedSeconds: TimeInterval = 0
    var resumedAt: Date?
    var lastCheckpoint: Date
    // Optional keeps workouts written by older TestFlight builds decodable.
    // New recordings use this to preserve pause/resume timing in HKWorkoutBuilder.
    var pauses: [PhoneWorkoutPauseInterval]? = nil
    var autoPauseEnabled: Bool? = nil
    var runEnvironment: RunEnvironment? = nil
    /// Set only after an athlete explicitly confirms an indoor venue mid-run.
    /// Optional keeps saved workouts from prior releases compatible.
    var indoorVenue: ATHLTHIndoorRunVenue? = nil
    var indoorPromptedThisSession: Bool? = nil
    var indoorPromptPending: Bool? = nil
    var gpsDistanceBeforeIndoorSwitchMeters: Double? = nil
    var indoorSwitchActiveSeconds: TimeInterval? = nil
    var treadmillInclinePercent: Double? = nil
    var distanceMeters: Double = 0
    /// Barometer results per structured step index. Only stair and uphill
    /// steps are measured; nil for every other workout.
    var climbByStep: [Int: ATHLTHClimbTally]? = nil
    // Optional for compatibility with workouts from earlier builds.
    var treadmillSpeedKilometersPerHour: Double? = nil
    var treadmillDistanceElapsedSeconds: TimeInterval? = nil
    /// Nil for workouts recorded before this feature. Entries are kept with
    /// phoneHistory so future coaching can refer to verified manual inputs.
    var treadmillSpeedHistory: [PhoneTreadmillSpeedEntry]? = nil

    var averageLoggedTreadmillSpeedKilometersPerHour: Double? {
        guard runEnvironment == .treadmill,
              let speedHistory = treadmillSpeedHistory, !speedHistory.isEmpty else { return nil }
        let sorted = speedHistory.sorted { $0.activeElapsedSeconds < $1.activeElapsedSeconds }
        let total = max(elapsed(at: end ?? Date()), 0)
        var weightedDistance = 0.0
        var measuredSeconds = 0.0
        for (index, point) in sorted.enumerated() {
            let start = max(point.activeElapsedSeconds, 0)
            let finish = min(max(
                index + 1 < sorted.count ? sorted[index + 1].activeElapsedSeconds : total,
                start
            ), total)
            let interval = max(finish - start, 0)
            guard point.kilometersPerHour > 0, point.kilometersPerHour <= 30,
                  point.kilometersPerHour.isFinite else { continue }
            measuredSeconds += interval
            weightedDistance += interval * point.kilometersPerHour
        }
        guard measuredSeconds >= 30 else { return nil }
        return weightedDistance / measuredSeconds
    }
    var points: [PhoneRoutePoint] = []
    /// Competition evidence belongs to this original workout, not a
    /// separate GPS or HealthKit recording. Nil for older workouts.
    var competitionCapture: ATHLTHCompetitionCaptureContext? = nil
    var healthID: UUID?
    // Nil means an older record, or no export requested.
    var healthExportPending: Bool? = nil
    var healthRoutePending: Bool? = nil
    var canCheckLegacyRoute: Bool {
        healthID != nil && !points.isEmpty && healthRoutePending == nil
    }
    // Private measured workout totals, nil for unavailable or legacy data.
    var measuredActiveCalories: Double? = nil
    var measuredAverageHeartRate: Double? = nil
    var measuredMaximumHeartRate: Double? = nil
    // Explicit plan origin, optional to preserve previous history.
    var plannedPlanID: UUID? = nil
    var plannedSessionID: UUID? = nil
    // Exact iPad relay identity, never inferred from a reused plan/title.
    // Optional to preserve historical workout decoding.
    var relayRequestID: UUID? = nil
    // Optional route metadata keeps older TestFlight recordings decodable
    // while allowing iPhone route runs to use the same selected route as Watch.
    var plannedRouteID: UUID? = nil
    var plannedComparisonRouteID: UUID? = nil
    var plannedRouteTitle: String? = nil
    var plannedRouteDistanceKilometers: Double? = nil
    var plannedRouteCoordinates: [RouteCoordinate]? = nil
    var plannedRouteSource: String? = nil
    var workoutTitle: String? = nil
    /// Presentation only. Optional for recordings from older releases.
    var simplePresentation: Bool? = nil

    // Shared route-navigation state. All values are optional/defaulted so
    // workouts from older TestFlight builds continue to decode.
    var routeProgressPercent: Double? = nil
    var routeRemainingMeters: Double? = nil
    var routeDeviationMeters: Double? = nil
    var routeDistanceToStartMeters: Double? = nil
    var routeDistanceToFinishMeters: Double? = nil
    var routeNextBearingDegrees: Double? = nil
    var routeNearestPointIndex: Int? = nil
    var routeCurrentCourseDegrees: Double? = nil
    var returningToRouteStart: Bool? = nil
    var routeLegDistanceOffsetMeters: Double? = nil
    var ghostDisabledDuringWorkout: Bool? = nil
    var currentPaceSecondsPerKilometer: TimeInterval? = nil

    // The same structured running model is used by Apple Watch.
    var structuredRunningWorkout: WatchRunningWorkoutTransfer? = nil
    // Opt-in belongs only to this recording, not the saved plan.
    // nil preserves existing individually agreed manual boundaries;
    // false explicitly leaves shared boundary execution.
    var sharedCardioHoldAtBoundaries: Bool? = nil
    var sharedCardioLastExitAt: Date? = nil
    var automaticCardioConsentID: UUID? = nil
    var structuredStepIndex: Int? = nil
    var structuredStepStartElapsedTime: TimeInterval? = nil
    var structuredStepStartDistanceMeters: Double? = nil
    var structuredWorkoutComplete: Bool? = nil
    /// Paused between finishing the warm-up and deliberately starting main.
    var awaitingMainStart: Bool? = nil
    // Recorded active-time and distance at each completed structured step.
    // Partial runs retain this diagnostic data but never enter progression.
    var recordedRunningSteps: [ATHLTHRecordedRunningStep]? = nil
    /// Per-minute step evidence, including partial final slices.
    var recordedRunningMinutes: [ATHLTHRecordedRunningMinute]? = nil
    /// Solo Ghost Race only: position every few seconds, kept on this device.
    var ghostTrack: [ATHLTHGhostRaceReport.Sample]? = nil

    var audioCoachConfiguration:
        WatchAudioCoachConfiguration? = nil
    var routeAlertConfiguration:
        WatchRouteAlertConfiguration? = nil
    var ghostAudioConfiguration:
        WatchGhostRaceAudioConfiguration? = nil
    var ghostOpponentName: String? = nil
    var ghostRaceTitle: String? = nil
    var ghostDistanceDeltaMeters: Double? = nil
    var ghostTimeDeltaSeconds: TimeInterval? = nil

    // Persist the final route analysis with the workout so completion details
    // survive relaunches without recomputing the full GPS trace.
    var finalRouteMatchPercent: Double? = nil
    var finalAverageDeviationMeters: Double? = nil
    var finalMaxDeviationMeters: Double? = nil
    var finalLeaderboardEligible: Bool? = nil
    var title: String {
        workoutTitle?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty == false
            ? workoutTitle!
            : walking
                ? "iPhone Walk"
                : "iPhone Run"
    }
    /// Integrate entered belt speed over active time only, never GPS or pause time.
    mutating func advanceTreadmillDistance(at date: Date) {
        _ = integrateTreadmillDistance(at: date)
    }

    // Late ticks must not rewind the anchor or replace a more recent speed.
    private mutating func integrateTreadmillDistance(at date: Date) -> TimeInterval? {
        guard runEnvironment == .treadmill else { return nil }
        let elapsed = self.elapsed(at: date)
        guard elapsed.isFinite else { return nil }
        if let previous = treadmillDistanceElapsedSeconds, previous.isFinite {
            guard elapsed >= previous else { return nil }
            if let speed = treadmillSpeedKilometersPerHour, speed.isFinite, (0...30).contains(speed) {
                distanceMeters += speed / 3.6 * (elapsed - previous)
            }
        }
        treadmillDistanceElapsedSeconds = elapsed
        return elapsed
    }

    mutating func setTreadmillSpeed(_ speed: Double, at date: Date) {
        guard speed.isFinite, (0...30).contains(speed),
              let elapsed = integrateTreadmillDistance(at: date) else { return }
        treadmillSpeedKilometersPerHour = speed
        if treadmillSpeedHistory?.last?.kilometersPerHour != speed {
            var samples = treadmillSpeedHistory ?? []
            samples.append(PhoneTreadmillSpeedEntry(
                activeElapsedSeconds: elapsed,
                kilometersPerHour: speed
            ))
            treadmillSpeedHistory = samples
        }
    }

    func elapsed(at date: Date) -> TimeInterval {
        ATHLTHWorkoutSessionClock.elapsed(
            activeBeforeResume: accumulatedSeconds,
            resumedAt: resumedAt,
            at: date
        )
    }
}


// Keep the journal on the original PhoneWorkout. The plan marker and elapsed
// offsets are already Codable and survive a checkpoint without a new timer.
extension PhoneWorkout {
    var isOnClimbStep: Bool {
        guard let index = structuredStepIndex, let steps = structuredRunningWorkout?.steps,
              steps.indices.contains(index), structuredWorkoutComplete != true else { return false }
        return steps[index].climb != nil
    }

    var supportsSharedCardioWaiting: Bool {
        guard end == nil, structuredWorkoutComplete != true, competitionCapture == nil,
              let plan = structuredRunningWorkout, plan.steps.count > 1 else { return false }
        return !plan.steps.contains { $0.isLiveExerciseTransition == true || $0.isLiveExercisePause == true }
    }

    var effectiveSharedCardioPlan: WatchRunningWorkoutTransfer? {
        guard let plan = structuredRunningWorkout else { return nil }
        return SharedWorkoutCardioBoundary.planForSharedWaiting(plan, index: structuredStepIndex ?? 0,
            enabled: sharedCardioHoldAtBoundaries == true && supportsSharedCardioWaiting)
    }

    func sharedCardioBoundary(at now: Date = Date()) -> SharedWorkoutCardioBoundary? {
        guard end == nil, resumedAt != nil, structuredWorkoutComplete != true,
              sharedCardioHoldAtBoundaries != false,
              !hasLiveExerciseTransitions, competitionCapture == nil,
              let plan = effectiveSharedCardioPlan, let index = structuredStepIndex else { return nil }
        return SharedWorkoutCardioBoundary.ready(plan: plan, index: index,
            awaitingMain: awaitingMainStart == true,
            elapsedInStep: max(0, elapsed(at: now) - (structuredStepStartElapsedTime ?? 0)),
            distanceInStep: max(0, distanceMeters - (structuredStepStartDistanceMeters ?? 0)))
    }

    var currentLiveExerciseTransition: WatchRunningWorkoutStep? {
        guard structuredWorkoutComplete != true, awaitingMainStart != true,
              let index = structuredStepIndex, let steps = structuredRunningWorkout?.steps,
              steps.indices.contains(index), steps[index].isLiveExerciseTransition == true
        else { return nil }
        return steps[index]
    }

    var hasLiveExerciseTransitions: Bool {
        structuredRunningWorkout?.steps.contains { $0.isLiveExerciseTransition == true } == true
    }

    var canBeginLiveExerciseTransition: Bool {
        guard resumedAt != nil, end == nil, plannedPlanID == nil, plannedSessionID == nil,
              plannedRouteID == nil, plannedComparisonRouteID == nil,
              plannedRouteCoordinates?.isEmpty != false, competitionCapture == nil,
              ghostAudioConfiguration == nil, ghostRaceTitle == nil,
              structuredRunningWorkout?.sourceWorkoutID == nil,
              structuredRunningWorkout?.soloGhostRace != true,
              structuredRunningWorkout?.intervalGhostConfiguration == nil,
              runEnvironment != .treadmill || indoorVenue == .indoorRunning
        else { return false }
        let index = structuredStepIndex ?? 0
        let completed = (recordedRunningSteps ?? []).sorted { $0.index < $1.index }
        let steps = structuredRunningWorkout?.steps ?? []
        guard completed.count == index, steps.count < 149,
              ATHLTHRunningWorkoutAppendPolicy.canBeginLiveTransition(
                steps: steps, index: index,
                complete: structuredWorkoutComplete == true, awaitingStart: awaitingMainStart == true
              ) else { return false }
        return completed.enumerated().allSatisfy { $0.offset == $0.element.index }
    }

    @discardableResult
    mutating func beginLiveExerciseTransition(at date: Date) -> Bool {
        guard canBeginLiveExerciseTransition else { return false }
        var plan = structuredRunningWorkout ?? WatchRunningWorkoutTransfer(title: title, steps: [])
        let index = structuredStepIndex ?? 0
        let wasFree = plan.steps.isEmpty
        if wasFree { plan.steps.append(ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(walking: walking)) }
        let current = plan.steps[index]
        let elapsed = self.elapsed(at: date)
        let seconds = elapsed - (wasFree ? 0 : (structuredStepStartElapsedTime ?? 0))
        let meters = distanceMeters - (wasFree ? 0 : (structuredStepStartDistanceMeters ?? 0))
        guard seconds.isFinite, seconds > 0, meters.isFinite, meters >= 0 else { return false }
        let completed = (recordedRunningSteps ?? []) + [
            ATHLTHRecordedRunningStep(index: index, title: current.title, phase: current.phase,
                activeSeconds: seconds, distanceMeters: meters)
        ]
        let transitionIndices = Set(plan.steps.indices.filter { plan.steps[$0].isLiveExerciseTransition == true })
        guard ATHLTHInProgressWorkoutSummaryPolicy.confirmedRunningTotals(
            completed: completed, transitionIndices: transitionIndices.union([index + 1]),
            currentTransitionIndex: index + 1, currentTransitionSeconds: 0,
            confirmedElapsed: elapsed) != nil else { return false }

        plan.sourceWorkoutID = nil
        plan.steps.append(ATHLTHRunningWorkoutAppendPolicy.transitionStage())
        structuredRunningWorkout = plan
        structuredStepIndex = index + 1
        structuredStepStartElapsedTime = elapsed
        structuredStepStartDistanceMeters = distanceMeters
        structuredWorkoutComplete = false
        awaitingMainStart = false
        recordedRunningSteps = completed
        lastCheckpoint = date
        return true
    }

    @discardableResult
    mutating func queueFreeExerciseAfterLiveTransition() -> Bool {
        guard resumedAt != nil, currentLiveExerciseTransition != nil,
              let index = structuredStepIndex, var plan = structuredRunningWorkout,
              index == plan.steps.count - 1, plan.steps.count < 150 else { return false }
        plan.steps.append(ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(walking: walking))
        structuredRunningWorkout = plan
        return true
    }
}

/** Read-only result projection for iPhone run and walk history. It reads
 * PhoneWorkout's recorded steps without creating a second history or a
 * separate HealthKit workout. Distances from manual treadmill speeds remain
 * explicitly estimated, never reclassified as sensor measurements.
 */
struct ATHLTHPhoneWorkoutResultBreakdown {
    struct Segment: Identifiable {
        let index: Int
        let title: String
        let phase: String?
        let activeSeconds: TimeInterval
        let distanceMeters: Double
        let isUserReported: Bool
        let climb: ATHLTHClimbTarget?
        let ascentMeters: Double?
        let uphillMeters: Double?
        var id: Int { index }
        var climbLine: String {
            guard let climb else { return title }
            let result = ATHLTHClimbMath.resultText(
                target: climb, ascentMeters: ascentMeters, uphillMeters: uphillMeters)
            return "\(title): \(result)"
        }
    }

    let workoutID: UUID
    let activeSeconds: TimeInterval
    let wallClockSeconds: TimeInterval
    let pausedSeconds: TimeInterval
    let distanceMeters: Double
    let isEstimatedTreadmillDistance: Bool
    let segments: [Segment]

    init(workout: PhoneWorkout) {
        workoutID = workout.id
        let endedAt = workout.end ?? workout.lastCheckpoint
        let elapsed = workout.elapsed(at: endedAt)
        activeSeconds = elapsed.isFinite ? max(elapsed, 0) : 0
        let wall = endedAt.timeIntervalSince(workout.start)
        wallClockSeconds = wall.isFinite ? max(wall, 0) : 0
        pausedSeconds = max(wallClockSeconds - activeSeconds, 0)
        let meters = workout.distanceMeters
        distanceMeters = meters.isFinite ? max(meters, 0) : 0
        isEstimatedTreadmillDistance = workout.runEnvironment == .treadmill

        var phases: [Int: ATHLTHRecordedRunningStep] = [:]
        for step in workout.recordedRunningSteps ?? [] {
            guard step.index >= 0,
                  step.activeSeconds.isFinite, step.activeSeconds >= 0,
                  step.distanceMeters.isFinite, step.distanceMeters >= 0
            else { continue }
            if let previous = phases[step.index],
               previous.activeSeconds >= step.activeSeconds { continue }
            phases[step.index] = step
        }
        segments = phases.keys.sorted().compactMap { index in
            guard let step = phases[index] else { return nil }
            return Segment(
                index: index,
                title: step.title,
                phase: step.phase,
                activeSeconds: step.activeSeconds,
                distanceMeters: step.distanceMeters,
                isUserReported: step.isUserReported ||
                    workout.runEnvironment == .treadmill,
                climb: step.climb,
                ascentMeters: step.ascentMeters,
                uphillMeters: step.uphillMeters
            )
        }
    }
}



/** A HealthKit retry is permitted only for a durable completed workout on
 * the currently loaded account. Never trust an old view's workout object
 * after account switch, deletion or a recovered checkpoint.
 */
enum ATHLTHPhoneHealthExportPolicy {
    static func shouldRetry(_ workout: PhoneWorkout, canWriteRoute: Bool) -> Bool {
        workout.healthExportPending == true ||
            (workout.healthRoutePending == true && canWriteRoute && !workout.points.isEmpty)
    }

    static func routePendingAfterLink(wasPending: Bool, canWriteRoute: Bool) -> Bool {
        wasPending || canWriteRoute
    }

    static func canExport(
        _ workout: PhoneWorkout,
        ownerID: UUID,
        loadedAccountID: UUID?,
        accountDeleted: Bool,
        history: [PhoneWorkout]
    ) -> Bool {
        guard loadedAccountID == ownerID,
              !accountDeleted,
              let end = workout.end,
              end >= workout.start,
              end.timeIntervalSince1970.isFinite,
              workout.start.timeIntervalSince1970.isFinite
        else { return false }
        return history.contains { saved in
            saved.id == workout.id &&
            saved.start == workout.start &&
            saved.end == workout.end
        }
    }

    static func canLinkHealthKitWorkout(
        _ healthKitID: UUID,
        to workoutID: UUID,
        history: [PhoneWorkout]
    ) -> Bool {
        guard let current = history.first(where: {
            $0.id == workoutID && $0.end != nil
        }) else { return false }

        // A previously linked HealthKit UUID is immutable. Repeated callbacks
        // can confirm the same ID but cannot silently replace it.
        if let original = current.healthID, original != healthKitID {
            return false
        }
        return !history.contains {
            $0.id != workoutID && $0.healthID == healthKitID
        }
    }
}


/// Verified against previously saved ATHLTH iPhone workouts only.
/// The coach must not describe these as lifetime Apple Health records.
enum ATHLTHPhoneRunningRecordEvidence {
    static func announcement(
        current: PhoneWorkout,
        history: [PhoneWorkout]
    ) -> (english: String, norwegian: String)? {
        guard !current.walking,
              current.end != nil,
              current.distanceMeters.isFinite,
              current.distanceMeters >= 1_000 else { return nil }

        let previous = history.filter {
            !$0.walking &&
            $0.end != nil &&
            $0.end! <= current.start &&
            $0.runEnvironment == current.runEnvironment &&
            $0.distanceMeters.isFinite &&
            $0.distanceMeters >= 1_000 &&
            $0.elapsed(at: $0.end!).isFinite &&
            $0.elapsed(at: $0.end!) > 0
        }
        // A first recorded activity is not evidence of beating a record.
        guard !previous.isEmpty else { return nil }

        let currentSeconds = current.elapsed(at: current.end!)
        guard currentSeconds.isFinite, currentSeconds > 0 else { return nil }

        var english: [String] = []
        var norwegian: [String] = []
        let achievements = ATHLTHVerifiedRunningRecordComparison.achievements(
            current: ATHLTHVerifiedRunningEvidence(
                distanceMeters: current.distanceMeters,
                activeSeconds: currentSeconds
            ),
            previous: previous.map {
                ATHLTHVerifiedRunningEvidence(
                    distanceMeters: $0.distanceMeters,
                    activeSeconds: $0.elapsed(at: $0.end!)
                )
            }
        )
        if achievements.contains(.longestDistance) {
            english.append("longest recorded run")
            norwegian.append("lengste registrerte løpetur")
        }
        if achievements.contains(.fastestAveragePace) {
            english.append("fastest average pace on an iPhone run")
            norwegian.append("beste gjennomsnittstempo på en iPhone-løpetur")
        }

        if current.finalLeaderboardEligible == true,
           let routeID = current.plannedComparisonRouteID ?? current.plannedRouteID {
            let sameRoute = previous.filter {
                $0.finalLeaderboardEligible == true &&
                ($0.plannedComparisonRouteID ?? $0.plannedRouteID) == routeID
            }
            if let previousBest = sameRoute.map({
                $0.elapsed(at: $0.end!)
            }).min(), currentSeconds < previousBest - 1 {
                english.append("new personal best on this verified route")
                norwegian.append("ny personlig bestetid på denne bekreftede ruten")
            }
        }

        guard !english.isEmpty else { return nil }
        return (
            english: "New ATHLTH iPhone record: " +
                english.joined(separator: ", ") + ".",
            norwegian: "Ny ATHLTH-rekord fra iPhone: " +
                norwegian.joined(separator: ", ") + "."
        )
    }
}

@MainActor
final class IPhoneWorkoutStore:
    NSObject,
    ObservableObject,
    CLLocationManagerDelegate,
    AVSpeechSynthesizerDelegate
{
    @Published private(set) var active: PhoneWorkout? {
        didSet { syncClimbSensor() }
    }
    private let climbSensor = ATHLTHClimbSensor()
    private var climbAccumulator = ATHLTHClimbAccumulator()
    private var climbWorkoutID: UUID?

    /// The barometer runs only while a workout with a stair or uphill step is
    /// actually recording, so other runs never ask for motion access.
    private func syncClimbSensor() {
        guard let workout = active, workout.resumedAt != nil, workout.end == nil,
              workout.structuredRunningWorkout?.steps.contains(where: { $0.climb != nil }) == true
        else {
            climbSensor.stop()
            return
        }
        guard !climbSensor.isRunning || climbWorkoutID != workout.id else { return }
        climbSensor.stop()
        climbWorkoutID = workout.id
        climbAccumulator.rebase()
        climbSensor.start { [weak self] altitude in self?.observeClimb(altitude) }
    }

    private func observeClimb(_ altitude: Double) {
        guard var workout = active, workout.resumedAt != nil else { return }
        let gain = climbAccumulator.observe(altitude: altitude,
                                            distanceMeters: workout.distanceMeters)
        guard gain.ascentMeters > 0, workout.structuredWorkoutComplete != true,
              workout.awaitingMainStart != true,
              let index = workout.structuredStepIndex,
              let steps = workout.structuredRunningWorkout?.steps,
              steps.indices.contains(index), steps[index].climb != nil else { return }
        var tallies = workout.climbByStep ?? [:]
        tallies[index, default: ATHLTHClimbTally()].add(gain)
        workout.climbByStep = tallies
        active = workout
    }

    /// Projection of the existing persisted workout; not a second live store.
    var activeSessionState: ATHLTHWorkoutSessionState? {
        active.map { ATHLTHWorkoutSessionFoundation.running($0) }
    }

    /// A permission prompt is an in-flight launch until explicitly resolved.
    var hasPendingLaunch: Bool { pendingWalking != nil }
    // Expose ownership only for exact remote-launch reconciliation.
    var recordingAccountID: UUID? { accountID }
    func isHistoryLoaded(for owner: UUID) -> Bool { accountID == owner && !historyReadFailed }
    // Only completed-history mutations invalidate calendar/feed projections.
    // Live GPS, heart rate and timers must not change this revision.
    private(set) var historyRevision: UInt64 = 0
    @Published private(set) var history: [PhoneWorkout] = [] {
        didSet { historyRevision &+= 1 }
    }
    @Published private(set) var treadmillInclineOverrides:
        [UUID: Double] = [:]
    @Published var showingWorkout = false
    @Published private(set) var liveViewIsVisible = false
    @Published private(set) var isUserMinimized = false
    @Published private(set) var message: String?
    @Published private(set) var saving = false
    @Published private(set) var automaticPauseActive = false
    /// A question, not an automatic classification. A manual choice is always available.
    @Published private(set) var indoorSuggestionAvailable = false
    private var indoorFirstReliableFix: Date?
    private var indoorLastReliableFix: Date?
    private var indoorAcceptedFixCount = 0
    /// Temporary voice mute: does not stop recording or critical haptics.
    @Published private(set) var coachSpeechPaused = false
    @Published private(set) var lastCoachMessage: String?
    private var coachReplayMemory = ATHLTHCoachReplayMemory()
    private var phoneAdaptiveCoach = ATHLTHCoachAdaptiveMotivation()
    private var phoneAdaptiveWorkoutID: UUID?
    private var phoneAdaptiveLastSample: Date?

    var canReplayLastCoachMessage: Bool {
        active?.audioCoachConfiguration?.enabled == true &&
        !coachSpeechPaused &&
        coachReplayMemory.replayableText() != nil
    }
    @Published private(set) var completionStartedWorkout: PhoneWorkout?
    @Published private(set) var reviewReadyWorkout: PhoneWorkout?
    // Ephemeral, account-reset timing correlation; never written to disk.
    private(set) var reviewReadyFinishTiming: (id: UUID, started: TimeInterval)?
    @Published private(set) var lastCompletedWorkout: PhoneWorkout?
    @Published private(set) var recoveredWorkoutLastCheckpoint:
        Date?
    @Published private(set)
    var lastRouteCompletion: PhoneRouteCompletionSummary?

    private let staleRecoveryInterval:
        TimeInterval = 12 * 60 * 60

    var hasRecoveredActiveWorkout: Bool {
        active != nil &&
        recoveredWorkoutLastCheckpoint != nil
    }

    /// Live Ghost needs an immediately authorized outdoor recorder before
    /// both athletes agree to a synchronized start. A deferred permission
    /// dialog would otherwise cause one runner to start late.
    var canStartSynchronizedOutdoorWorkout: Bool {
        guard accountID != nil, !saving else { return false }
        return manager.authorizationStatus == .authorizedAlways ||
            manager.authorizationStatus == .authorizedWhenInUse
    }

    func requestLiveGhostLocationPermissionIfNeeded() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    var recoveredActiveWorkoutNeedsReview: Bool {
        guard active != nil,
              let recoveredWorkoutLastCheckpoint
        else {
            return false
        }

        return Date()
            .timeIntervalSince(
                recoveredWorkoutLastCheckpoint
            ) >= staleRecoveryInterval
    }

    var recoveredActiveWorkoutReferenceDate: Date? {
        recoveredWorkoutLastCheckpoint
    }
    private var accountID: UUID?
    private var historyReadFailed = false
    private var pendingWalking: Bool?
    private var pendingSimplePresentation: Bool?
    /// Not persisted: exact token admitted before possible GPS prompt.
    private var pendingLaunchAdmissionID: UUID?
    private var pendingPlannedPlanID: UUID?
    private var pendingPlannedSessionID: UUID?
    private var pendingRelayRequestID: UUID?
    private var pendingRunEnvironment: RunEnvironment = .outdoor
    private var pendingTreadmillInclinePercent: Double?
    private var pendingTreadmillSpeedKilometersPerHour: Double?
    private var pendingRoute: TrainingRoute?
    private var pendingWorkoutTitle: String?
    private var pendingAudioCoach:
        WatchAudioCoachConfiguration?
    private var pendingStructuredWorkout:
        WatchRunningWorkoutTransfer?
    private var pendingRouteAlerts:
        WatchRouteAlertConfiguration?
    private var pendingGhostAudio:
        WatchGhostRaceAudioConfiguration?
    private var pendingAutoPauseEnabled: Bool = false

    private var lastLocation: CLLocation?
    private var coachPaceSampleAt: Date?
    private let coachCadenceSensor = ATHLTHCoachCadenceSensor()
    private var lastGoalEncouragementAt: Date?
    private let passedPlaceProvider = ATHLTHPassedPlaceProvider()
    private var passedPlaceTracker = ATHLTHPassedPlaceTracker()
    private var passedPlaceWorkoutID: UUID?
    private var autoPauseDetector =
        OutdoorAutoPauseDetector()
    private var plannedRouteLocations: [CLLocation] = []
    private var plannedRouteCumulativeMeters: [Double] = []
    private var plannedRouteGeometryMeters: Double = 0

    private let speechSynthesizer =
        AVSpeechSynthesizer()
    private let audioOwner = "phone-workout-\(UUID().uuidString)"
    private var localSpeechWatchdog: Task<Void, Never>?
    private var guidancePriorityGate =
        ATHLTHGuidancePriorityGate()
    private var coachEventLedger = ATHLTHCoachEventLedger()
    private var pendingLocalCoachEvent: (
        utterance: AVSpeechUtterance, event: ATHLTHCoachEvent
    )?
    // The "last spoken" action must reflect actual audio, not a queued
    // queued AVSpeech utterance that never played.
    private var coachPlaybackGeneration = UUID()
    private var pendingLocalCoachReplay: (
        utterance: AVSpeechUtterance,
        text: String,
        priority: ATHLTHGuidancePriority,
        remember: Bool,
        generation: UUID
    )?
    private let motionQuestions = ATHLTHRunQuestionRunner()
    private var coachCueQueue = ATHLTHCoachCueQueue()
    private var heldCoachCueTask: Task<Void, Never>?
    private var criticalCountdownEndsAt: Date?
    private var criticalCountdownKey: String?
    private var nextDistanceAnnouncementMeters: Double?
    private var nextTimeAnnouncementSeconds: TimeInterval?
    private var customAudioCoachLastSlots: [UUID: Int] = [:]
    private var audioCoachRollingKilometer = ATHLTHAudioCoachRollingKilometer()
    private var nextFuelAnnouncementSeconds: TimeInterval?
    private var offRouteStartedAt: Date?
    private var lastOffRouteAlertAt: Date?
    private var lastSpokenRouteTurnIndex: Int?
    private var routeWasOff = false
    /// Only announce departure after accurate GPS has first acquired the
    /// planned course; an offset or wrong initial route must not shout 180 m.
    private var routeAlertArmed = false
    private var routeOnTrackSamples = 0
    private var soloGhostCueTracker = ATHLTHSoloGhostCueTracker()
    private var nextGhostDistanceAnnouncementMeters: Double?
    private var nextGhostTimeAnnouncementSeconds: TimeInterval?
    private var lastGhostAnnouncedLeadMeters: Double?
    private var lastGhostLeadAlertAt: Date?
    private var lastGhostLeadSign = 0
    private var ghostFinalPhaseAnnounced = false
    private var ghostOpponentName: String?
    private var lastLiveGhostConnectionText: String?
    private var lastActiveCheckpointWriteAt: Date?
    private var livePresentationRetryTask: Task<Void, Never>?
    private let activeCheckpointInterval: TimeInterval = 5
    private var treadmillTickTask: Task<Void, Never>?
    private var structuredTickTask: Task<Void, Never>?
    private let manager = CLLocationManager()
    private let healthStore = HKHealthStore()
    // Type erased because the native iPhone workout builder requires iOS 26.
    private var nativeSensorCapture: AnyObject?

    @available(iOS 26.0, *)
    private var nativeCapture: ATHLTHPhoneLiveSensorCapture? {
        nativeSensorCapture as? ATHLTHPhoneLiveSensorCapture
    }

    func freshWorkoutHeartRate(at now: Date = Date()) -> Double? {
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive, active != nil { return (152 + 5 * sin(now.timeIntervalSinceReferenceDate / 9)).rounded() }
        #endif
        guard #available(iOS 26.0, *), let active, active.resumedAt != nil,
              let capture = nativeCapture, capture.workoutID == active.id else { return nil }
        return capture.freshHeartRate(at: now)
    }

    private func stopNativeCapture() {
        if #available(iOS 26.0, *) { nativeCapture?.discard() }
        nativeSensorCapture = nil
    }

    private func startNativeCapture(for workout: PhoneWorkout) {
        guard #available(iOS 26.0, *),
              UserDefaults.standard.bool(forKey: "athlth.airpods.liveSensorPilot"),
              UserDefaults.standard.object(forKey: "settings.appleHealthIntegrationEnabled") as? Bool ?? true,
              HKHealthStore.isHealthDataAvailable(),
              healthStore.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return }
        stopNativeCapture()
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = workout.walking ? .walking : .running
        configuration.locationType = ATHLTHPhoneRunEnvironmentPolicy.isIndoor(workout.runEnvironment) ? .indoor : .outdoor
        let capture = ATHLTHPhoneLiveSensorCapture(workoutID: workout.id, startedAt: workout.start)
        nativeSensorCapture = capture
        capture.start(store: healthStore, configuration: configuration)
    }

    private func setNativeCapturePaused(_ paused: Bool) {
        if #available(iOS 26.0, *) { nativeCapture?.setPaused(paused) }
    }

    override init() {
        super.init()
        ATHLTHWorkoutRecordingArbiter.phone = self
        manager.delegate = self
        speechSynthesizer.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
    }

    func switchAccount(_ userID: UUID?) {
        guard accountID != userID || historyReadFailed else { return }
        pause()
        stopNativeCapture()
        stopWorkoutTicks()
        manager.stopUpdatingLocation()
        resetIndoorProbe()
        accountID = userID
        pendingWalking = nil
        pendingSimplePresentation = nil
        pendingPlannedPlanID = nil
        pendingPlannedSessionID = nil
        pendingRelayRequestID = nil
        pendingRunEnvironment = .outdoor
        pendingTreadmillInclinePercent = nil
        pendingTreadmillSpeedKilometersPerHour = nil
        pendingRoute = nil
        pendingWorkoutTitle = nil
        pendingAudioCoach = nil
        pendingStructuredWorkout = nil
        pendingRouteAlerts = nil
        pendingGhostAudio = nil
        pendingAutoPauseEnabled = false
        automaticPauseActive = false
        autoPauseDetector.reset(enabled: false)
        resetRouteRuntime()
        lastRouteCompletion = nil
        completionStartedWorkout = nil
        reviewReadyWorkout = nil
        reviewReadyFinishTiming = nil
        lastCompletedWorkout = nil
        active = userID.flatMap { AccountLocalStorage.read(PhoneWorkout.self, name: "phoneActive", userID: $0) }
        let interrupted = active?.resumedAt != nil
        if var workout = active, interrupted {
            workout.advanceTreadmillDistance(at: workout.lastCheckpoint)
            workout.accumulatedSeconds = workout.elapsed(at: workout.lastCheckpoint)
            workout.resumedAt = nil

            if var pauses = workout.pauses,
               pauses.isEmpty || pauses.last?.endedAt != nil {
                pauses.append(
                    PhoneWorkoutPauseInterval(
                        startedAt: workout.lastCheckpoint,
                        endedAt: nil
                    )
                )
                workout.pauses = pauses
            }

            active = workout
        }
        historyReadFailed = false
        do {
            history = try userID.map { try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", $0) } ?? []
        } catch {
            history = []
            historyReadFailed = true
        }
        if let userID, !historyReadFailed,
           !UserDefaults.standard.bool(forKey: AccountLocalStorage.key("deleted", userID: userID)),
           let completed = PhoneWorkoutCompletionJournal.read(userID: userID),
           (try? WorkoutHistoryDatabase.wasPhoneWorkoutDeleted(completed.id, owner: userID)) == false,
           !history.contains(where: { $0.id == completed.id }) {
            history.insert(completed, at: 0)
            history.sort { $0.start > $1.start }
            persistHistory()
        }
        if let userID,
           !UserDefaults.standard.bool(
             forKey: AccountLocalStorage.key("deleted", userID: userID)
           ) {
            ATHLTHRunningPerformanceHistory.backfillPhoneHistory(
                history, userID: userID
            )
        }
        treadmillInclineOverrides =
            userID.flatMap {
                AccountLocalStorage.read(
                    [UUID: Double].self,
                    name: "treadmillInclineOverrides",
                    userID: $0
                )
            } ?? [:]
        if let active,
           !ATHLTHWorkoutSessionFoundation.mayRecoverCheckpoint(
                hasEnded: active.end != nil,
                alreadyCommitted: history.contains { $0.id == active.id }
           ) {
            self.active = nil
            persistActiveCheckpoint(force: true)
        }

        // Commit the paused state before showing recovery. A second termination
        // must not leave other readers seeing the old running checkpoint.
        if interrupted, active != nil { persistActiveCheckpoint(force: true) }
        recoveredWorkoutLastCheckpoint =
            active?.lastCheckpoint
        indoorSuggestionAvailable = active?.indoorPromptPending == true

        if let active {
            restoreRouteGeometry(
                from: active
            )
            ATHLTHCompletionRecapSpeaker.shared.stop()
        resetCoachThresholds(
                configuration:
                    active
                        .audioCoachConfiguration
            )
            resetRouteAlertRuntime()
            resetGhostRuntime(
                configuration:
                    active
                        .ghostAudioConfiguration
            )
            ghostOpponentName =
                active.ghostOpponentName
            guidancePriorityGate.reset()
            coachEventLedger.reset()
            coachCueQueue.reset()
        }

        lastRouteCompletion =
            history.first.flatMap {
                workout in

                guard let routeID =
                        workout.plannedRouteID,
                      let routeTitle =
                        workout.plannedRouteTitle,
                      let match =
                        workout
                            .finalRouteMatchPercent,
                      let average =
                        workout
                            .finalAverageDeviationMeters,
                      let maximum =
                        workout
                            .finalMaxDeviationMeters
                else {
                    return nil
                }

                return PhoneRouteCompletionSummary(
                    routeID: routeID,
                    routeTitle: routeTitle,
                    routeMatchPercent: match,
                    averageDeviationMeters:
                        average,
                    maxDeviationMeters:
                        maximum,
                    distanceMeters:
                        workout.distanceMeters,
                    durationSeconds:
                        workout
                            .accumulatedSeconds,
                    leaderboardEligible:
                        workout
                            .finalLeaderboardEligible ??
                        false,
                    personalBest: false
                )
            }

        showingWorkout = false
        isUserMinimized = active != nil
        if let active {
            message =
                recoveredActiveWorkoutNeedsReview
                    ? ATHLTHLocalization.choose(
                        english:
                            "An unfinished \(active.walking ? "walk" : "run") was recovered. Review it before starting another workout.",
                        norwegian:
                            "En uferdig \(active.walking ? "gåtur" : "løpeøkt") ble gjenopprettet. Se gjennom den før du starter en ny økt."
                    )
                    : ATHLTHLocalization.choose(
                        english:
                            "Recovered workout paused at the last saved checkpoint. Resume when you are ready.",
                        norwegian:
                            "En uferdig økt ble gjenopprettet og satt på pause. Fortsett når du er klar."
                    )
        } else {
            message = nil
        }
        if historyReadFailed { message = ATHLTHLocalization.choose(english: "Could not read your workout history. Your original data is intact.", norwegian: "Kunne ikke lese treningshistorikken. Originaldataene er bevart.") }
        lastActiveCheckpointWriteAt = nil
    }

    func start(
        walking: Bool,
        route: TrainingRoute? = nil,
        title: String? = nil,
        environment: RunEnvironment = .outdoor,
        treadmillInclinePercent: Double? = nil,
        treadmillSpeedKilometersPerHour: Double? = nil,
        audioCoach:
            WatchAudioCoachConfiguration? = nil,
        structuredWorkout:
            WatchRunningWorkoutTransfer? = nil,
        routeAlerts:
            WatchRouteAlertConfiguration? = nil,
        ghostUpdates:
            WatchGhostRaceAudioConfiguration? = nil,
        autoPauseEnabled: Bool = false,
        plannedPlanID: UUID? = nil,
        plannedSessionID: UUID? = nil,
        relayRequestID: UUID? = nil,
        admissionID: UUID? = nil,
        simplePresentation: Bool? = nil
    ) {
        guard accountID != nil, !saving, pendingWalking == nil,
              ATHLTHWorkoutRecordingArbiter.mayStartRunning(
                  admissionID: admissionID
              ) else { return }

        // If a workout is already active, treat this as a request to return
        // to its live screen. For a brand-new workout, defer presentation
        // until after the workout exists and the launch sheet has had time
        // to dismiss. Presenting a full-screen cover while SwiftUI is still
        // dismissing the quick-start sheet can otherwise be dropped.
        if active != nil {
            isUserMinimized = false
            showingWorkout = true
            return
        }

        pendingWalking = walking
        pendingSimplePresentation = simplePresentation
        pendingLaunchAdmissionID = admissionID
        pendingPlannedPlanID = plannedPlanID
        pendingPlannedSessionID = plannedSessionID
        pendingRelayRequestID = relayRequestID
        pendingRunEnvironment = environment
        pendingTreadmillInclinePercent =
            environment == .treadmill
                ? min(
                    max(treadmillInclinePercent ?? 0, 0),
                    20
                )
                : nil
        pendingTreadmillSpeedKilometersPerHour =
            environment == .treadmill &&
            (treadmillSpeedKilometersPerHour ?? 0) > 0
                ? treadmillSpeedKilometersPerHour : nil
        pendingRoute =
            environment == .outdoor
                ? route
                : nil
        pendingWorkoutTitle = title
        pendingAudioCoach = audioCoach
        pendingStructuredWorkout = structuredWorkout
        pendingRouteAlerts = routeAlerts
        pendingGhostAudio = ghostUpdates
        pendingAutoPauseEnabled =
            autoPauseEnabled

        if environment != .outdoor {
            // Indoor running and treadmill do not require location permission.
            beginIfAuthorized()
        } else if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            beginIfAuthorized()
        }
    }

    /// A remote command may be rejected while outdoor GPS permission is
    /// still pending. Cancel only that exact deferred request; otherwise a
    /// later system authorization callback could unexpectedly start a
    /// workout after the server has already marked the command failed.
    /// Ordinary local launches and other relay IDs are untouched.
    func cancelPendingRelayedLaunch(requestID: UUID) {
        guard ATHLTHRelayedPhoneLaunchCancellationPolicy.mayCancel(
            requestID: requestID,
            pendingID: pendingRelayRequestID,
            hasPendingStart: pendingWalking != nil,
            activeRecordingID: active?.relayRequestID
        ) else { return }
        clearPendingLaunchConfiguration()
    }

    private func clearPendingLaunchConfiguration() {
        pendingWalking = nil
        pendingSimplePresentation = nil
        pendingLaunchAdmissionID = nil
        pendingPlannedPlanID = nil
        pendingPlannedSessionID = nil
        pendingRelayRequestID = nil
        pendingRoute = nil
        pendingWorkoutTitle = nil
        pendingAudioCoach = nil
        pendingStructuredWorkout = nil
        pendingRouteAlerts = nil
        pendingGhostAudio = nil
        pendingAutoPauseEnabled = false
        pendingTreadmillInclinePercent = nil
        pendingTreadmillSpeedKilometersPerHour = nil
        pendingRunEnvironment = .outdoor
    }

    private func beginIfAuthorized() {
        // The already-admitted GPS launch may finish after its synchronous
        // coordinator released the token. pendingWalking still occupies
        // the sole global slot until it completes or is explicitly canceled.
        let admissionID = ATHLTHWorkoutRecordingArbiter.hasPendingLaunch
            ? pendingLaunchAdmissionID : nil
        guard active == nil, !saving,
              ATHLTHWorkoutRecordingArbiter.mayStartRunning(
                  admissionID: admissionID
              ) else {
            clearPendingLaunchConfiguration()
            return
        }
        guard let walking = pendingWalking else { return }
        let environment = pendingRunEnvironment

        if environment == .outdoor,
           manager.authorizationStatus != .authorizedAlways,
           manager.authorizationStatus != .authorizedWhenInUse {
            message = ATHLTHLocalization.choose(english: "Allow location access in iPhone Settings to record an outdoor workout.", norwegian: "Gi tilgang til posisjon i Innstillinger på iPhone for å registrere en utendørsøkt.")
            // A permanent denial must not block all future sports.
            if manager.authorizationStatus == .denied ||
                manager.authorizationStatus == .restricted {
                clearPendingLaunchConfiguration()
            }
            return
        }

        let treadmillInclinePercent =
            pendingTreadmillInclinePercent
        let initialTreadmillSpeed = pendingTreadmillSpeedKilometersPerHour
        let route =
            environment == .outdoor
                ? pendingRoute
                : nil
        let workoutTitle = pendingWorkoutTitle
        let simplePresentation = pendingSimplePresentation
        let plannedPlanID = pendingPlannedPlanID
        let plannedSessionID = pendingPlannedSessionID
        let relayRequestID = pendingRelayRequestID
        let audioCoach = pendingAudioCoach
        let structuredWorkout =
            pendingStructuredWorkout
        let routeAlerts =
            pendingRouteAlerts ?? .standard
        let ghostUpdates =
            pendingGhostAudio
        let autoPauseEnabled =
            environment == .outdoor &&
            pendingAutoPauseEnabled

        clearPendingLaunchConfiguration()

        cachePlannedRouteGeometry(route)
        resetCoachThresholds(
            configuration: audioCoach
        )
        resetRouteAlertRuntime()
        resetGhostRuntime(
            configuration:
                ghostUpdates
        )
        guidancePriorityGate.reset()
        coachEventLedger.reset()
        coachCueQueue.reset()
        coachSpeechPaused = false
        coachReplayMemory.reset()
        lastCoachMessage = nil

        let now = Date()
        recoveredWorkoutLastCheckpoint = nil
        active = PhoneWorkout(
            walking: walking,
            start: now,
            resumedAt: now,
            lastCheckpoint: now,
            pauses: [],
            autoPauseEnabled:
                autoPauseEnabled,
            runEnvironment:
                environment,
            treadmillInclinePercent:
                treadmillInclinePercent,
            plannedPlanID: plannedPlanID,
            plannedSessionID: plannedSessionID,
            relayRequestID: relayRequestID,
            plannedRouteID: route?.id,
            plannedComparisonRouteID:
                route?.sharedSourceRouteID ??
                route?.id,
            plannedRouteTitle: route?.title,
            plannedRouteDistanceKilometers:
                route?.distanceKilometers,
            plannedRouteCoordinates:
                route?.coordinates,
            plannedRouteSource:
                route?.routeSource,
            workoutTitle: workoutTitle,
            simplePresentation: simplePresentation,
            structuredRunningWorkout:
                structuredWorkout,
            structuredStepIndex: 0,
            structuredStepStartElapsedTime: 0,
            structuredStepStartDistanceMeters: 0,
            structuredWorkoutComplete:
                structuredWorkout?.steps.isEmpty ?? true,
            audioCoachConfiguration:
                audioCoach?.deliveryConfiguration,
            routeAlertConfiguration:
                routeAlerts,
            ghostAudioConfiguration:
                ghostUpdates
        )

        if environment == .treadmill, var started = active {
            // Planned speed applies at the start of a structured session.
            let firstTarget = started.structuredRunningWorkout?.steps.first
                .flatMap { $0.targetPaceMinSecondsPerKilometer }
            let speed = firstTarget.flatMap {
                ATHLTHTreadmillSpeedPolicy.kilometersPerHour(forPace: $0)
            } ?? initialTreadmillSpeed
            if let speed {
                started.setTreadmillSpeed(speed, at: now)
                active = started
            }
        }

        if let active { startNativeCapture(for: active) }
        requestLiveWorkoutPresentationAfterLaunch()

        lastLocation = nil
        resetIndoorProbe()
        coachPaceSampleAt = nil
        automaticPauseActive = false
        autoPauseDetector.reset(
            enabled: autoPauseEnabled
        )

        if environment == .outdoor {
            message = ATHLTHLocalization.choose(english: "Waiting for a reliable GPS signal. Keep your iPhone with you.", norwegian: "Venter på et stabilt GPS-signal. Ha iPhonen med deg.")
            manager.distanceFilter =
                autoPauseEnabled ? 1 : 5
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
        } else {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            manager.distanceFilter = 5
            message = ATHLTHLocalization.format(
                english: "Treadmill run · %.1f%% incline",
                norwegian: "Tredemølle · %.1f%% stigning",
                treadmillInclinePercent ?? 0
            )
        }
        startTreadmillTicksIfNeeded()
        startStructuredTicksIfNeeded()
        persistActiveCheckpoint(force: true)
        syncLiveActivity()

        if audioCoach?.enabled == true,
           audioCoach?.shouldAnnounceWorkoutStart == true {
            speak(
                localizedCoachPhrase(
                    english: "Audio Coach ready. Workout started.",
                    norwegian: "Audio Coach er klar. Økten er startet.",
                    configuration: audioCoach
                ),
                configuration: audioCoach,
                priority: .routineCoach
            )
        }

        if environment == .treadmill, audioCoach?.enabled == true,
           let prior = lastTreadmillSpeedReference {
            let speed = prior.speed
            speak(
                localizedCoachPhrase(
                    english: String(format:
                        "Your previous manually logged treadmill average was %.1f kilometers per hour. Use it only as a reference and adjust to today's effort.", speed),
                    norwegian: String(format:
                        "Forrige registrerte møllegjennomsnitt var %.1f kilometer i timen. Bruk det som referanse og tilpass etter dagsformen.", speed),
                    configuration: audioCoach
                ),
                configuration: audioCoach,
                priority: .routineCoach
            )
        }

        announceStructuredStepIfNeeded(
            prefix: "Starting"
        )
    }

    private func requestLiveWorkoutPresentationAfterLaunch() {
        livePresentationRetryTask?.cancel()
        isUserMinimized = false

        // The live workout is rendered as a root overlay rather than a second
        // modal presentation. It can therefore become visible immediately
        // even while the quick-start sheet is finishing its dismissal.
        showingWorkout = true
        guard let workoutID = active?.id else { return }
        livePresentationRetryTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(750))
                guard !Task.isCancelled, let self,
                      self.active?.id == workoutID,
                      !self.isUserMinimized,
                      !self.liveViewIsVisible
                else { return }
                guard UIApplication.shared.applicationState == .active else { return }
                // Refresh the root overlay if launch coincided with another
                // sheet or the previous Watch live screen being dismissed.
                self.showingWorkout = false
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(70))
                guard !Task.isCancelled,
                      self.active?.id == workoutID,
                      !self.isUserMinimized else { return }
                self.showingWorkout = true
            }
        }
    }

    func restoreLivePresentationIfNeeded() {
        guard active != nil, !isUserMinimized, !liveViewIsVisible else { return }
        requestLiveWorkoutPresentationAfterLaunch()
    }

    func presentWorkout() {
        guard active != nil else { return }
        requestLiveWorkoutPresentationAfterLaunch()
    }

    func minimizeWorkout() {
        livePresentationRetryTask?.cancel()
        isUserMinimized = true
        showingWorkout = false
    }

    @discardableResult
    func discardActiveWorkout() -> Bool {
        guard !saving, let current = active, let owner = accountID else { return false }
        do {
            try PhoneWorkoutCompletionJournal.removeIfMatching(workoutID: current.id, userID: owner)
        } catch {
            message = ATHLTHLocalization.choose(
                english: "Could not discard the workout. It is still open. Try again.",
                norwegian: "Kunne ikke forkaste økten. Den er fortsatt åpen. Prøv igjen."
            )
            return false
        }
        pause()
        stopNativeCapture()
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.distanceFilter = 5
        stopWorkoutTicks()
        active = nil
        recoveredWorkoutLastCheckpoint = nil
        showingWorkout = false
        liveViewIsVisible = false
        isUserMinimized = false
        livePresentationRetryTask?.cancel()
        automaticPauseActive = false
        autoPauseDetector.reset(enabled: false)
        resetRouteRuntime()
        message = ATHLTHLocalization.choose(
            english: "Unfinished workout discarded.",
            norwegian: "Uferdig økt forkastet."
        )
        persistActiveCheckpoint(force: true)
        return true
    }

    /// Live overrides affect only the current iPhone workout.
    /// Start at the next milestone, not a threshold already passed.
    func updateAudioCoachDuringWorkout(
        _ configuration: WatchAudioCoachConfiguration
    ) {
        guard var workout = active else { return }

        let wasEnabled =
            workout.audioCoachConfiguration?.enabled == true
        let now = Date()
        if !configuration.enabled || !configuration.activeCustomRules.contains(where: { $0.trigger.isCadenceCondition }) {
            coachCadenceSensor.stop()
        }
        workout.audioCoachConfiguration = configuration.deliveryConfiguration
        workout.lastCheckpoint = now
        active = workout

        if !configuration.enabled {
            coachSpeechPaused = false
        }
        if configuration.enabled {
            nextDistanceAnnouncementMeters =
                configuration.distanceIntervalMeters.flatMap { interval in
                    guard interval > 0 else { return nil }
                    return (floor(workout.distanceMeters / interval) + 1) * interval
                }
            nextTimeAnnouncementSeconds =
                configuration.timeIntervalSeconds.flatMap { interval in
                    guard interval > 0 else { return nil }
                    return (floor(workout.elapsed(at: now) / interval) + 1) * interval
                }
            nextFuelAnnouncementSeconds = ATHLTHFuelVoicePrompt.nextDue(
                after: workout.elapsed(at: now),
                config: configuration
            )
            customAudioCoachLastSlots = ATHLTHAudioCoachRuleDelivery.initialSlots(
                rules: configuration.activeCustomRules,
                distanceMeters: workout.distanceMeters,
                elapsedSeconds: workout.elapsed(at: now)
            )
        } else {
            resetCoachThresholds(configuration: nil)
            deactivateCoachAudioSession()
            guidancePriorityGate.reset()
            coachCueQueue.reset()
        }

        persistActiveCheckpoint(force: true)
        syncLiveActivity()

        if configuration.enabled && !wasEnabled {
            speak(
                localizedCoachPhrase(
                    english: "Audio Coach is on.",
                    norwegian: "Audio Coach er på.",
                    configuration: configuration
                ),
                configuration: configuration,
                priority: .structuredStep
            )
        }
    }

    /// Silences spoken coaching during this workout only, without changing
    /// the persisted workout configuration, cadence, route or haptic alerts.
    func setCoachSpeechPaused(_ paused: Bool) {
        guard active?.audioCoachConfiguration?.enabled == true else {
            coachSpeechPaused = false
            return
        }
        guard coachSpeechPaused != paused else { return }
        coachSpeechPaused = paused
        if paused { coachCadenceSensor.stop() }
        coachCueQueue.reset()
        guidancePriorityGate.reset()
        if paused {
            deactivateCoachAudioSession()
        }
    }

    /// One-off status, read from the active recorder. No threshold reset.
    func announceCoachStatusNow() {
        guard !coachSpeechPaused,
              let workout = active,
              let configuration = workout.audioCoachConfiguration,
              configuration.enabled
        else { return }

        let norwegian =
            localizedCoachPhrase(
                english: "en",
                norwegian: "no",
                configuration: configuration
            ) == "no"
        let elapsed = workout.elapsed(at: Date())
        var parts: [String] = []

        if configuration.announceDistance || configuration.announceAveragePace {
            parts.append(
                String(
                    format: norwegian ? "Distanse %.2f kilometer" : "Distance %.2f kilometers",
                    workout.distanceMeters / 1_000
                )
            )
        }
        if configuration.announceElapsedTime || parts.isEmpty {
            parts.append(
                (norwegian ? "Tid " : "Time ") +
                durationPhrase(elapsed, norwegian: norwegian)
            )
        }
        if configuration.announceAveragePace,
           workout.distanceMeters >= 100,
           elapsed > 0 {
            let pace = elapsed / (workout.distanceMeters / 1_000)
            parts.append(
                (norwegian ? "Gjennomsnittstempo " : "Average pace ") +
                pacePhrase(pace, norwegian: norwegian)
            )
        }
        if configuration.announceRemainingRouteDistance,
           let remaining = workout.routeRemainingMeters,
           remaining.isFinite,
           remaining >= 0 {
            parts.append(
                String(
                    format: norwegian ? "%.1f kilometer igjen" : "%.1f kilometers remaining",
                    remaining / 1_000
                )
            )
        }
        guard !parts.isEmpty else { return }
        speak(
            parts.joined(separator: ". "),
            configuration: configuration,
            priority: .structuredStep,
            event: ATHLTHCoachEvent(
                kind: .manualStatus,
                key: UUID().uuidString,
                priority: .structuredStep,
                validFor: 8
            )
        )
    }

    /// Explicit replay uses this workout's current voice settings but
    /// never re-records the replay or moves automatic cue thresholds.
    func replayLastCoachMessage() {
        guard canReplayLastCoachMessage,
              let phrase = coachReplayMemory.replayableText(),
              let configuration = active?.audioCoachConfiguration
        else { return }

        speak(
            phrase,
            configuration: configuration,
            priority: .structuredStep,
            rememberForReplay: false
        )
    }

    func setTreadmillInclinePercent(
        _ percent: Double
    ) {
        guard var workout = active,
              workout.runEnvironment ==
                .treadmill
        else {
            return
        }

        let value =
            min(
                max(percent, 0),
                20
            )

        workout.treadmillInclinePercent =
            value
        workout.lastCheckpoint = Date()
        active = workout

        message =
            ATHLTHLocalization.format(
                english:
                    "Treadmill · %.1f%% incline",
                norwegian:
                    "Tredemølle · %.1f%% stigning",
                value
            )

        persistActiveCheckpoint(
            force: true
        )
        syncLiveActivity()
    }

    func treadmillInclinePercent(
        for workoutID: UUID
    ) -> Double? {
        if let local =
                history.first(
                    where: {
                        $0.id == workoutID ||
                        $0.healthID == workoutID
                    }
                ),
           local.runEnvironment == .treadmill {
            return local.treadmillInclinePercent ??
                treadmillInclineOverrides[
                    workoutID
                ]
        }

        return treadmillInclineOverrides[
            workoutID
        ]
    }

    /// Post-workout correction of the athlete's *entered* belt speeds.
    /// Rebuild the local estimated distance from active-time segments;
    /// historical HealthKit records are not silently rewritten.
    func correctCompletedTreadmillSpeeds(
        _ corrected: [PhoneTreadmillSpeedEntry],
        workoutID: UUID
    ) {
        guard let index = history.firstIndex(where: {
            $0.id == workoutID || $0.healthID == workoutID
        }), history[index].runEnvironment == .treadmill,
          history[index].end != nil else { return }

        let duration = history[index].elapsed(
            at: history[index].end ?? Date()
        )
        guard duration.isFinite, duration > 0 else { return }
        let ordered = corrected
            .filter {
                $0.activeElapsedSeconds.isFinite &&
                $0.kilometersPerHour.isFinite &&
                (0...30).contains($0.kilometersPerHour)
            }
            .map {
                PhoneTreadmillSpeedEntry(
                    activeElapsedSeconds: min(max(0, $0.activeElapsedSeconds), duration),
                    kilometersPerHour: ($0.kilometersPerHour * 10).rounded() / 10
                )
            }
            .sorted { $0.activeElapsedSeconds < $1.activeElapsedSeconds }
        guard !ordered.isEmpty else { return }

        var estimatedMeters = 0.0
        for (i, point) in ordered.enumerated() {
            let end = i + 1 < ordered.count
                ? ordered[i + 1].activeElapsedSeconds : duration
            estimatedMeters += point.kilometersPerHour / 3.6 *
                max(0, end - point.activeElapsedSeconds)
        }
        history[index].treadmillSpeedHistory = ordered
        history[index].treadmillSpeedKilometersPerHour =
            ordered.last?.kilometersPerHour
        history[index].distanceMeters = estimatedMeters
        history[index].treadmillDistanceElapsedSeconds = duration
        if lastCompletedWorkout?.id == history[index].id {
            lastCompletedWorkout = history[index]
        }
        persistHistory()
    }

    func setCompletedTreadmillInclinePercent(
        _ percent: Double,
        workoutID: UUID
    ) {
        let value =
            min(
                max(
                    (percent * 2).rounded() / 2,
                    0
                ),
                20
            )

        treadmillInclineOverrides[
            workoutID
        ] = value

        if let index =
                history.firstIndex(
                    where: {
                        $0.id == workoutID ||
                        $0.healthID == workoutID
                    }
                ) {
            history[index]
                .runEnvironment =
                .treadmill
            history[index]
                .treadmillInclinePercent =
                value

            treadmillInclineOverrides[
                history[index].id
            ] = value

            if let healthID =
                    history[index]
                        .healthID {
                treadmillInclineOverrides[
                    healthID
                ] = value
            }

            if lastCompletedWorkout?
                .id ==
                history[index].id {
                lastCompletedWorkout =
                    history[index]
            }

            persistHistory()
        }

        persistTreadmillInclineOverrides()

        message =
            ATHLTHLocalization.format(
                english:
                    "Treadmill incline updated to %.1f%%.",
                norwegian:
                    "Stigning på tredemølle oppdatert til %.1f%%.",
                value
            )
    }

    func liveViewDidAppear() {
        liveViewIsVisible = true
        isUserMinimized = false
        livePresentationRetryTask?.cancel()
    }

    func liveViewDidDisappear() {
        liveViewIsVisible = false
    }

    func pause() {
        pauseRecording(announce: true)
    }

    private func endCoachPlaybackPeriod() {
        coachCueQueue.reset()
        criticalCountdownEndsAt = nil
        criticalCountdownKey = nil
        guidancePriorityGate.reset()
        deactivateCoachAudioSession()
    }

    private func pauseRecording(announce: Bool) {
        coachCadenceSensor.stop()
        guard var workout = active else {
            return
        }

        let now = Date()

        if automaticPauseActive {
            // Turning an automatic pause into a manual pause must prevent the
            // motion detector from resuming the workout behind the user's back.
            automaticPauseActive = false
            autoPauseDetector.reset(
                enabled: false
            )
            active = workout
            manager.stopUpdatingLocation()
            lastLocation = nil
        coachPaceSampleAt = nil
            message = ATHLTHLocalization.choose(
                english: "Workout paused.",
                norwegian: "Økten er satt på pause."
            )
            persistActiveCheckpoint(
                force: true
            )
            syncLiveActivity()
            return
        }

        guard workout.resumedAt != nil,
              let state = activeSessionState,
              ATHLTHUniversalWorkoutLifecycle.permits(
                  .pause,
                  state: ATHLTHUniversalActiveCapture.recorded(
                      state, source: .phoneRunWalk
                  ),
                  expectedWorkoutID: workout.id
              ) else { return }

        workout.advanceTreadmillDistance(at: now)
        workout.accumulatedSeconds =
            workout.elapsed(at: now)
        workout.resumedAt = nil
        stopWorkoutTicks()
        workout.lastCheckpoint = now

        if var pauses = workout.pauses,
           pauses.isEmpty ||
            pauses.last?.endedAt != nil {
            pauses.append(
                PhoneWorkoutPauseInterval(
                    startedAt: now,
                    endedAt: nil
                )
            )
            workout.pauses = pauses
        }

        active = workout
        endCoachPlaybackPeriod()
        setNativeCapturePaused(true)
        autoPauseDetector.reset(
            enabled: false
        )
        manager.stopUpdatingLocation()
        lastLocation = nil
        coachPaceSampleAt = nil
        persistActiveCheckpoint(force: true)
        syncLiveActivity()

        if announce, workout
            .audioCoachConfiguration?
            .enabled == true,
           workout
            .audioCoachConfiguration?
            .shouldAnnouncePauseResume == true {
            speak(
                localizedCoachPhrase(
                    english: "Workout paused.",
                    norwegian: "Økten er satt på pause.",
                    configuration:
                        workout
                            .audioCoachConfiguration
                ),
                configuration:
                    workout
                        .audioCoachConfiguration,
                priority:
                    .structuredStep
            )
        }
    }

    func resume() {
        guard var workout = active,
              workout.resumedAt == nil,
              !saving,
              let state = activeSessionState,
              ATHLTHUniversalWorkoutLifecycle.permits(
                  .resume,
                  state: ATHLTHUniversalActiveCapture.recorded(
                      state, source: .phoneRunWalk
                  ),
                  expectedWorkoutID: workout.id
              )
        else { return }

        let environment =
            workout.runEnvironment ?? .outdoor

        if environment == .outdoor,
           manager.authorizationStatus != .authorizedAlways,
           manager.authorizationStatus != .authorizedWhenInUse {
            message =
                ATHLTHLocalization.choose(english: "Allow location access in iPhone Settings before resuming.", norwegian: "Gi tilgang til posisjon i Innstillinger på iPhone før du fortsetter.")
            return
        }

        let now = Date()

        if var pauses = workout.pauses,
           let lastIndex = pauses.indices.last,
           pauses[lastIndex].endedAt == nil {
            pauses[lastIndex].endedAt = now
            workout.pauses = pauses
        }

        workout.resumedAt = now
        workout.treadmillDistanceElapsedSeconds = workout.elapsed(at: now)
        workout.lastCheckpoint = now
        recoveredWorkoutLastCheckpoint = nil
        active = workout
        endCoachPlaybackPeriod()
        setNativeCapturePaused(false)
        automaticPauseActive = false
        autoPauseDetector.reset(
            enabled:
                workout.autoPauseEnabled ??
                false
        )
        manager.distanceFilter =
            (workout.autoPauseEnabled ?? false)
                ? 1
                : 5
        lastLocation = nil
        coachPaceSampleAt = nil

        if environment == .outdoor {
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
            message = nil
        } else {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            message = ATHLTHLocalization.format(
                english: "Treadmill run · %.1f%% incline",
                norwegian: "Tredemølle · %.1f%% stigning",
                workout.treadmillInclinePercent ?? 0
            )
        }
        startTreadmillTicksIfNeeded()
        startStructuredTicksIfNeeded()
        persistActiveCheckpoint(force: true)
        syncLiveActivity()

        if workout
            .audioCoachConfiguration?
            .enabled == true,
           workout
            .audioCoachConfiguration?
            .shouldAnnouncePauseResume == true {
            speak(
                localizedCoachPhrase(
                    english: "Workout resumed.",
                    norwegian: "Økten fortsetter.",
                    configuration:
                        workout
                            .audioCoachConfiguration
                ),
                configuration:
                    workout
                        .audioCoachConfiguration,
                priority:
                    .structuredStep
            )
        }
    }

    private func applyAutomaticPause(
        workout: inout PhoneWorkout,
        at date: Date
    ) {
        coachCadenceSensor.stop()
        guard workout.resumedAt != nil,
              ATHLTHUniversalWorkoutLifecycle.permits(
                  .pause,
                  state: ATHLTHUniversalActiveCapture.recorded(
                      ATHLTHWorkoutSessionFoundation.running(workout, at: date),
                      source: .phoneRunWalk
                  ),
                  expectedWorkoutID: workout.id
              ) else { return }

        workout.accumulatedSeconds =
            workout.elapsed(at: date)
        workout.resumedAt = nil
        workout.lastCheckpoint = date

        if var pauses = workout.pauses,
           pauses.isEmpty ||
            pauses.last?.endedAt != nil {
            pauses.append(
                PhoneWorkoutPauseInterval(
                    startedAt: date,
                    endedAt: nil
                )
            )
            workout.pauses = pauses
        }

        automaticPauseActive = true
        endCoachPlaybackPeriod()
        setNativeCapturePaused(true)
        lastLocation = nil
        coachPaceSampleAt = nil
        message = ATHLTHLocalization.choose(
            english: "Auto-pause · waiting for movement",
            norwegian: "Auto-pause · venter på bevegelse"
        )
    }

    private func applyAutomaticResume(
        workout: inout PhoneWorkout,
        at date: Date
    ) {
        guard automaticPauseActive, workout.resumedAt == nil,
              ATHLTHUniversalWorkoutLifecycle.permits(
                  .resume,
                  state: ATHLTHUniversalActiveCapture.recorded(
                      ATHLTHWorkoutSessionFoundation.running(workout, at: date),
                      source: .phoneRunWalk
                  ),
                  expectedWorkoutID: workout.id
              ) else { return }

        if var pauses = workout.pauses,
           let lastIndex = pauses.indices.last,
           pauses[lastIndex].endedAt == nil {
            pauses[lastIndex].endedAt = date
            workout.pauses = pauses
        }

        workout.resumedAt = date
        workout.lastCheckpoint = date
        automaticPauseActive = false
        endCoachPlaybackPeriod()
        setNativeCapturePaused(false)
        lastLocation = nil
        coachPaceSampleAt = nil
        message = nil
    }

    func finish(onLocalCommit: (() -> Void)? = nil) async {
        if historyReadFailed, let accountID {
            do {
                history = try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", accountID)
                historyReadFailed = false
            } catch {
                message = ATHLTHLocalization.choose(english: "Could not read your history. The workout is still open.", norwegian: "Kunne ikke lese historikken. Økten er fortsatt åpen.")
                return
            }
        }
        let finishTime = ProcessInfo.processInfo.systemUptime
        guard !saving, let current = active,
              let state = activeSessionState,
              ATHLTHUniversalWorkoutLifecycle.permits(
                  .finish,
                  state: ATHLTHUniversalActiveCapture.recorded(
                      state, source: .phoneRunWalk
                  ),
                  expectedWorkoutID: current.id
              ) else { return }
        let performanceID = ATHLTHPerformance.begin("PhoneWorkoutFinish")
        defer { ATHLTHPerformance.end("PhoneWorkoutFinish", id: performanceID) }
        // Finalization freezes the clock without announcing a temporary pause.
        // An already paused session may still have a pending spoken message.
        if current.resumedAt == nil { endCoachPlaybackPeriod() }
        pauseRecording(announce: false)

        guard var workout = active,
              let userID = accountID
        else {
            return
        }

        // A checkpoint recovered after a crash marks when recording was
        // last saved, NOT when the athlete chose to finish. The workout
        // remains paused on recovery, so this timestamp does not count
        // app downtime as active training time.
        let finishDate = Date()
        workout.end = ATHLTHWorkoutSessionFoundation.completionTimestamp(
            startedAt: workout.start,
            finishedAt: finishDate
        )
        if #available(iOS 26.0, *), let capture = nativeCapture, capture.workoutID == workout.id {
            let metrics = capture.summary()
            workout.measuredActiveCalories = metrics.activeCalories
            workout.measuredAverageHeartRate = metrics.averageHeartRate
            workout.measuredMaximumHeartRate = metrics.maxHeartRate
        }
        let minuteSampleEnd = workout.end ?? Date()
        recordRunningMinuteIfDue(&workout, force: true, at: minuteSampleEnd)
        // Keep the final in-progress phase in the durable result as a
        // partial step. A fully completed structured workout already records
        // its last phase at the transition.
        if let plan = workout.structuredRunningWorkout,
           workout.structuredWorkoutComplete != true,
           let index = workout.structuredStepIndex,
           plan.steps.indices.contains(index),
           !(workout.recordedRunningSteps ?? []).contains(where: { $0.index == index }) {
            let step = plan.steps[index]
            let endElapsed = workout.elapsed(at: workout.end ?? Date())
            let seconds = max(0, endElapsed -
                (workout.structuredStepStartElapsedTime ?? 0))
            let meters = max(0, workout.distanceMeters -
                (workout.structuredStepStartDistanceMeters ?? 0))
            if seconds > 0 {
                workout.recordedRunningSteps = (workout.recordedRunningSteps ?? []) + [
                    ATHLTHRecordedRunningStep(
                        index: index, title: step.title, phase: step.phase,
                        activeSeconds: seconds, distanceMeters: meters,
                        isUserReported: workout.runEnvironment == .treadmill,
                        targetPaceSecondsPerKilometer:
                            step.targetPaceMinSecondsPerKilometer,
                        targetDurationSeconds: step.durationSeconds,
                        targetHeartRateZone: step.targetHeartRateZone,
                        targetTreadmillInclinePercent:
                            step.targetTreadmillInclinePercent,
                        climb: step.climb,
                        ascentMeters: workout.climbByStep?[index]?.ascentMeters,
                        uphillMeters: workout.climbByStep?[index]?.uphillMeters
                    )
                ]
            }
        }

        let completion =
            routeCompletionSummary(
                for: workout
            )

        if let completion {
            workout.finalRouteMatchPercent =
                completion.routeMatchPercent
            workout.finalAverageDeviationMeters =
                completion.averageDeviationMeters
            workout.finalMaxDeviationMeters =
                completion.maxDeviationMeters
            workout.finalLeaderboardEligible =
                completion.leaderboardEligible
            lastRouteCompletion = completion
        }

        guard !UserDefaults.standard.bool(forKey: AccountLocalStorage.key("deleted", userID: userID)) else { return }
        if HKHealthStore.isHealthDataAvailable(),
           healthStore.authorizationStatus(for: .workoutType()) == .sharingAuthorized {
            workout.healthExportPending = true
            if !workout.points.isEmpty && healthStore.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized {
                workout.healthRoutePending = true
            }
        }
        var completedHistory = history.filter { $0.id != workout.id }
        completedHistory.insert(workout, at: 0)
        do {
            // Durable completion first; retain active state on any encoding/write failure.
            try PhoneWorkoutCompletionJournal.save(workout, userID: userID)
            try WorkoutHistoryDatabase.save(completedHistory, "phoneHistory", userID, changed: workout)
        } catch {
            message = ATHLTHLocalization.choose(
                english: "Could not save the workout on this device. It remains paused; try finishing again.",
                norwegian: "Kunne ikke lagre økten på enheten. Den er fortsatt pauset; prøv å avslutte igjen."
            )
            return
        }

        // Deliver the completion recap while the finished workout is still
        // the active coach context. Previously active became nil before
        // speak(), so its voice policy silently rejected the announcement.
        if let coach = workout.audioCoachConfiguration, coach.enabled, !coachSpeechPaused {
            let records = ATHLTHPhoneRunningRecordEvidence.announcement(
                current: workout, history: history
            )
            var recordAnnouncement: String?
            if let records {
                var context = ATHLTHCoachReadoutContext()
                context.verifiedPersonalRecordEnglish = records.english
                context.verifiedPersonalRecordNorwegian = records.norwegian
                context.overallPaceSecondsPerKilometer = ATHLTHRunningPace.average(
                    elapsedSeconds: workout.elapsed(at: workout.end ?? Date()),
                    distanceMeters: workout.distanceMeters
                )
                var completedSlots: [UUID: Int] = [:]
                recordAnnouncement = ATHLTHAudioCoachRuleDelivery.dueAnnouncements(
                    rules: coach.activeCustomRules.filter {
                        $0.trigger == .personalRecordConfirmed
                    },
                    distanceMeters: workout.distanceMeters,
                    elapsedSeconds: workout.elapsed(at: workout.end ?? Date()),
                    paceSecondsPerKilometer: nil,
                    heartRateBPM: nil,
                    norwegian: localizedCoachPhrase(
                        english: "en", norwegian: "no", configuration: coach
                    ) == "no",
                    context: context, lastSlots: &completedSlots
                ).map(\.text).joined(separator: ". ")
            }
            let hasPRCommand = recordAnnouncement?.isEmpty == false
            if coach.shouldAnnounceWorkoutComplete || hasPRCommand {
                let highlights = ATHLTHWorkoutCompletionSpokenSummary.make(
                    elapsedSeconds: workout.elapsed(at: workout.end ?? Date()),
                    distanceMeters: workout.distanceMeters,
                    verifiedRecordEnglish: hasPRCommand ? nil : records?.english,
                    verifiedRecordNorwegian: hasPRCommand ? nil : records?.norwegian
                )
                let summary = coach.shouldAnnounceWorkoutComplete
                    ? localizedCoachPhrase(
                        english: highlights.english, norwegian: highlights.norwegian,
                        configuration: coach
                    ) : ""
                let phrase = [summary, recordAnnouncement].compactMap { text -> String? in
                    guard let text, !text.isEmpty else { return nil }
                    return text
                }.joined(separator: ". ")
                deactivateCoachAudioSession()
                // Spoken only after the completed workout was saved.
                speakFinishedWorkoutRecap(phrase, configuration: coach)
            } else {
                deactivateCoachAudioSession()
            }
        } else {
            deactivateCoachAudioSession()
        }

        syncLiveActivity(workout: workout, state: .completed)
        stopWorkoutTicks()
        if #available(iOS 26.0, *), let capture = nativeCapture, capture.workoutID == workout.id {
            capture.requestStop(at: workout.end ?? finishDate)
        }
        history = completedHistory
        active = nil
        recoveredWorkoutLastCheckpoint = nil
        showingWorkout = false
        liveViewIsVisible = false
        isUserMinimized = false
        livePresentationRetryTask?.cancel()
        automaticPauseActive = false
        autoPauseDetector.reset(enabled: false)
        resetIndoorProbe()
        manager.distanceFilter = 5
        resetRouteRuntime()
        persistActiveCheckpoint(force: true)
        // completedHistory was already encoded and written before clearing active.
        ATHLTHTrainingDataChangeSignal.post(userID: userID)

        // Publish a stable pre-save completion checkpoint. The app captures
        // Goals/Challenge/Gear state here, before HealthKit can change the
        // workout identity or downstream progress.
        completionStartedWorkout = workout
        reviewReadyFinishTiming = (workout.id, finishTime)
        onLocalCommit?()

        await saveToHealth(
            workout,
            userID: userID
        )
        guard accountID == userID else { return }

        // Emit completion only after the Health save attempt has settled so
        // downstream Goals, Challenges and the review all see the final
        // HealthKit workout identity when one is available.
        let finalWorkout = history.first(where: { $0.id == workout.id }) ?? workout
        ATHLTHRunningPerformanceHistory.savePhone(finalWorkout, userID: userID)
        ATHLTHPerformance.recordDuration("PhoneWorkoutFinish", since: finishTime)
        reviewReadyFinishTiming = (finalWorkout.id, finishTime)
        reviewReadyWorkout = finalWorkout
        lastCompletedWorkout = finalWorkout
    }

    func pendingHealthExports(owner: UUID) -> Int? {
        guard accountID == owner, !historyReadFailed else { return nil }
        return history.reduce(into: 0) { count, workout in
            if workout.healthExportPending == true || workout.healthRoutePending == true { count += 1 }
        }
    }

    func retryPendingExports(owner: UUID) async {
        guard accountID == owner, !historyReadFailed, active == nil, !saving,
              HKHealthStore.isHealthDataAvailable(),
              healthStore.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return }
        let canWriteRoute = healthStore.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized
        let pending = history.filter { ATHLTHPhoneHealthExportPolicy.shouldRetry($0, canWriteRoute: canWriteRoute) }
            .sorted { $0.start < $1.start }
        for workout in pending {
            guard !Task.isCancelled, accountID == owner, !saving, active == nil else { return }
            await retryHealthSave(workout)
        }
    }

    private func routeExists(for workout: HKWorkout) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: HKSeriesType.workoutRoute(),
                predicate: HKQuery.predicateForObjects(from: workout), limit: 1, sortDescriptors: nil) {
                _, samples, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: samples?.isEmpty == false) }
            }
            healthStore.execute(query)
        }
    }

    func retryHealthSave(_ workout: PhoneWorkout) async {
        guard let accountID, !saving,
              !UserDefaults.standard.bool(
                  forKey: AccountLocalStorage.key("deleted", userID: accountID)
              ),
              // Use the saved record, not the potentially stale SwiftUI
              // snapshot supplied by the Retry button.
              let saved = history.first(where: { $0.id == workout.id }),
              ATHLTHPhoneHealthExportPolicy.canExport(
                  workout, ownerID: accountID, loadedAccountID: accountID,
                  accountDeleted: false, history: history
              )
        else { return }
        var request = saved
        if request.canCheckLegacyRoute { request.healthRoutePending = true }
        await saveToHealth(request, userID: accountID)
    }

    private func saveToHealth(_ workout: PhoneWorkout, userID: UUID) async {
        defer {
            if #available(iOS 26.0, *), nativeCapture?.workoutID == workout.id {
                stopNativeCapture()
            }
        }
        // Reject late completion callbacks that belong to a deleted or
        // switched account before starting any HealthKit side effects.
        guard ATHLTHPhoneHealthExportPolicy.canExport(
            workout, ownerID: userID, loadedAccountID: accountID,
            accountDeleted: UserDefaults.standard.bool(
                forKey: AccountLocalStorage.key("deleted", userID: userID)
            ),
            history: history
        ) else { return }

        saving = true
        defer { saving = false }

        guard HKHealthStore.isHealthDataAvailable(),
              let end = workout.end,
              healthStore.authorizationStatus(for: .workoutType()) == .sharingAuthorized
        else {
            message = ATHLTHLocalization.choose(english: "Workout saved in ATHLTH. Enable Apple Health workout access to copy it to your history.", norwegian: "Økten er lagret i ATHLTH. Gi tilgang til treningsøkter i Apple Health for å kopiere den dit.")
            return
        }

        do {
            // Idempotent retry: a successful Health save may precede an
            // interrupted local update. Reuse the already-created workout
            // instead of creating a duplicate.
            let predicate: NSPredicate
            if let linked = workout.healthID {
                predicate = HKQuery.predicateForObject(with: linked)
            } else {
                predicate = HKQuery.predicateForObjects(
                    withMetadataKey: HKMetadataKeyExternalUUID,
                    allowedValues: [workout.id.uuidString]
                )
            }
            let existing: HKWorkout? = try await withCheckedThrowingContinuation {
                continuation in
                healthStore.execute(
                    HKSampleQuery(
                        sampleType: .workoutType(),
                        predicate: predicate,
                        limit: 1,
                        sortDescriptors: nil
                    ) { _, samples, error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume(
                                returning: samples?.first as? HKWorkout
                            )
                        }
                    }
                )
            }

            guard ATHLTHPhoneHealthExportPolicy.canExport(
                workout, ownerID: userID, loadedAccountID: accountID,
                accountDeleted: UserDefaults.standard.bool(
                    forKey: AccountLocalStorage.key("deleted", userID: userID)
                ),
                history: history
            ) else { return }

            let saved: HKWorkout
            let distanceWritten: Bool

            var routeCopyFailed = false
            if let existing {
                saved = existing
                distanceWritten = true
            } else {
                // A linked local workout may have been deleted from Health
                // by the athlete or be temporarily unavailable to queries.
                // Never silently create a second HealthKit recording with
                // a new UUID or overwrite the existing binding.
                guard history.first(where: {
                    $0.id == workout.id
                })?.healthID == nil else {
                    message = ATHLTHLocalization.choose(english: "This workout is already linked to Apple Health. No duplicate was created.", norwegian: "Økten er allerede koblet til Apple Health.")
                    return
                }
                let result = try await buildHealthWorkout(
                    workout,
                    end: end
                )
                saved = result.workout
                distanceWritten = result.distanceWritten

            }

            // Commit the immutable workout ID before the potentially slow GPS
            // export. Keep the route marked pending until its own durable
            // write succeeds, including if the process is interrupted here.
            let wantsRoute = !workout.points.isEmpty &&
                (workout.healthRoutePending == true || workout.healthID == nil)
            let mayWriteRoute = wantsRoute &&
                healthStore.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized
            guard ATHLTHPhoneHealthExportPolicy.canExport(
                workout, ownerID: userID, loadedAccountID: accountID,
                accountDeleted: UserDefaults.standard.bool(
                    forKey: AccountLocalStorage.key("deleted", userID: userID)
                ),
                history: history
            ) else { return }
            // A HealthKit UUID is immutable once linked and cannot be
            // attributed to another local phone workout.
            guard ATHLTHPhoneHealthExportPolicy.canLinkHealthKitWorkout(
                saved.uuid, to: workout.id, history: history
            ) else {
                message = ATHLTHLocalization.choose(english: "Apple Health recording identity conflicts with saved workout history.", norwegian: "Økten i Apple Health er koblet til en annen registrering i historikken.")
                return
            }

            guard let index = history.firstIndex(where: { $0.id == workout.id }) else { return }
            var linkedHistory = history
            linkedHistory[index].healthID = saved.uuid
            linkedHistory[index].healthExportPending = false
            if wantsRoute {
                linkedHistory[index].healthRoutePending =
                    ATHLTHPhoneHealthExportPolicy.routePendingAfterLink(
                        wasPending: workout.healthRoutePending == true,
                        canWriteRoute: mayWriteRoute
                    )
            }
            do {
                try WorkoutHistoryDatabase.save(linkedHistory, "phoneHistory", userID, changed: linkedHistory[index])
                history = linkedHistory
                if PhoneWorkoutCompletionJournal.read(userID: userID)?.id == workout.id {
                    try PhoneWorkoutCompletionJournal.save(linkedHistory[index], userID: userID)
                }
            } catch {
                message = ATHLTHLocalization.choose(
                    english: "Saved to Apple Health. ATHLTH could not finish saving the local link. Retry the sync.",
                    norwegian: "Lagret i Apple Health. ATHLTH kunne ikke fullføre lokal lagring av koblingen. Prøv å synkronisere igjen."
                )
                return
            }

            // Publish only a durably linked identity. The same ID is used by
            // reviews, sharing and downstream completion observers.
            if completionStartedWorkout?.id == workout.id,
               let linked = history.first(where: { $0.id == workout.id }) {
                reviewReadyWorkout = linked
            }
            ATHLTHTrainingDataChangeSignal.post(userID: userID)
            await Task.yield()

            if mayWriteRoute {
                do {
                    var alreadyCopied = false
                    if existing != nil { alreadyCopied = try await routeExists(for: saved) }
                    if !alreadyCopied {
                        guard accountID == userID, history.contains(where: { $0.id == workout.id && $0.healthID == saved.uuid }),
                              !Task.isCancelled else { return }
                        let route = HKWorkoutRouteBuilder(healthStore: healthStore, device: .local())
                        try await route.insertRouteData(workout.points.map(\.location))
                        guard accountID == userID, history.contains(where: { $0.id == workout.id && $0.healthID == saved.uuid }),
                              !Task.isCancelled else { return }
                        _ = try await route.finishRoute(with: saved, metadata: nil)
                    }
                    // Merge into the latest history, not the pre-review copy:
                    // the athlete may have edited the completed workout.
                    guard ATHLTHPhoneHealthExportPolicy.canExport(
                        workout, ownerID: userID, loadedAccountID: accountID,
                        accountDeleted: UserDefaults.standard.bool(
                            forKey: AccountLocalStorage.key("deleted", userID: userID)
                        ), history: history
                    ), let latestIndex = history.firstIndex(where: {
                        $0.id == workout.id && $0.healthID == saved.uuid
                    }), !Task.isCancelled else { return }
                    var updated = history
                    updated[latestIndex].healthRoutePending = false
                    try WorkoutHistoryDatabase.save(updated, "phoneHistory", userID, changed: updated[latestIndex])
                    history = updated
                    if PhoneWorkoutCompletionJournal.read(userID: userID)?.id == workout.id {
                        try PhoneWorkoutCompletionJournal.save(updated[latestIndex], userID: userID)
                    }
                    ATHLTHTrainingDataChangeSignal.post(userID: userID)
                } catch {
                    routeCopyFailed = true
                    // Pending status remains durable. A retry checks for an
                    // existing HealthKit route before attempting another write.
                }
            } else if wantsRoute && workout.healthRoutePending == true {
                routeCopyFailed = true
            }

            guard accountID == userID, !Task.isCancelled else { return }
            if workout.healthID == nil {
                await syncRouteAttemptIfNeeded(
                    workout: workout, healthWorkoutID: saved.uuid, userID: userID
                )
            }

            guard accountID == userID else { return }
            if routeCopyFailed {
                message = ATHLTHLocalization.choose(
                    english: "Workout saved to Apple Health. The GPS route is available in ATHLTH.",
                    norwegian: "Økten er lagret i Apple Health. GPS-ruten finnes i ATHLTH."
                )
            } else {
                if workout.distanceMeters > 0,
                   !distanceWritten {
                    message =
                        ATHLTHLocalization.choose(english: "Workout saved to ATHLTH and Apple Health. Allow ATHLTH to write walking/running distance in Health settings to include distance there.", norwegian: "Økten er lagret i ATHLTH og Apple Health. Gi ATHLTH skrivetilgang til gang- og løpsdistanse i Helse for å ta med distansen.")
                } else {
                    message =
                        ATHLTHLocalization.choose(english: "Workout saved to ATHLTH and Apple Health.", norwegian: "Økten er lagret i ATHLTH og Apple Health.")
                }
            }

            if workout.healthID == nil { await HealthKitManager.shared.refreshAll() }
        } catch {
            if accountID == userID {
                message =
                    ATHLTHLocalization.choose(english: "Saved in ATHLTH. Apple Health copy failed: \(error.localizedDescription). You can retry below.", norwegian: "Lagret i ATHLTH. Kopiering til Apple Health mislyktes. \(error.localizedDescription) Prøv igjen nedenfor.")
            }
        }
    }

    private func buildHealthWorkout(
        _ workout: PhoneWorkout,
        end: Date
    ) async throws -> (
        workout: HKWorkout,
        distanceWritten: Bool
    ) {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType =
            workout.walking ? .walking : .running
        // Legacy recordings may have no environment field; those were
        // outdoor GPS workouts, never interpret nil as indoor.
        let isIndoor = ATHLTHPhoneRunEnvironmentPolicy.isIndoor(workout.runEnvironment)
        configuration.locationType =
            isIndoor ? .indoor : .outdoor

        // Use the already collecting native builder, never a second live
        // workout. If collection could not start, discard it before legacy export.
        let builder: HKWorkoutBuilder
        let alreadyCollecting: Bool
        if #available(iOS 26.0, *), let capture = nativeCapture,
           capture.workoutID == workout.id,
           let liveBuilder = await capture.stopForExport(at: end) {
            builder = liveBuilder
            alreadyCollecting = true
        } else {
            builder = HKWorkoutBuilder(
                healthStore: healthStore,
                configuration: configuration,
                device: .local()
            )
            alreadyCollecting = false
        }

        do {
            if !alreadyCollecting {
                try await beginCollection(builder, at: workout.start)
            }

            try await addMetadata(
                [
                    HKMetadataKeyExternalUUID:
                        workout.id.uuidString,
                    HKMetadataKeySyncIdentifier:
                        "athlth-phone-" + workout.id.uuidString,
                    HKMetadataKeySyncVersion: 1,
                    HKMetadataKeyIndoorWorkout: isIndoor,
                    "ATHLTHDistanceSource": isIndoor
                        ? (workout.runEnvironment == .treadmill &&
                           workout.indoorVenue != .indoorRunning &&
                           workout.treadmillSpeedKilometersPerHour != nil
                            ? "entered_belt_speed" : "unavailable")
                        : "gps",
                    "ATHLTHIndoorVenue": workout.indoorVenue?.rawValue ?? "not_specified",
                    "ATHLTHIndoorSwitchActiveSeconds":
                        workout.indoorSwitchActiveSeconds ?? 0,
                    "ATHLTHGPSDistanceBeforeIndoorSwitchMeters":
                        workout.gpsDistanceBeforeIndoorSwitchMeters ?? 0
                ],
                to: builder
            )

            let events = workoutEvents(
                for: workout,
                end: end
            )
            if !events.isEmpty {
                try await addWorkoutEvents(
                    events,
                    to: builder
                )
            }

            var distanceWritten = false

            if workout.distanceMeters > 0,
               let distanceType =
                    HKObjectType.quantityType(
                        forIdentifier:
                            .distanceWalkingRunning
                    ),
               healthStore.authorizationStatus(
                    for: distanceType
               ) == .sharingAuthorized {
                let distanceSample = HKQuantitySample(
                    type: distanceType,
                    quantity: HKQuantity(
                        unit: .meter(),
                        doubleValue:
                            workout.distanceMeters
                    ),
                    start: workout.start,
                    end: end
                )

                try await addSamples(
                    [distanceSample],
                    to: builder
                )
                distanceWritten = true
            }

            try await endCollection(
                builder,
                at: end
            )

            let saved =
                try await finishWorkout(builder)
            if #available(iOS 26.0, *), alreadyCollecting {
                nativeCapture?.markExported()
            }

            return (
                workout: saved,
                distanceWritten: distanceWritten
            )
        } catch {
            builder.discardWorkout()
            throw error
        }
    }

    private func workoutEvents(
        for workout: PhoneWorkout,
        end: Date
    ) -> [HKWorkoutEvent] {
        let pauseIntervals:
            [PhoneWorkoutPauseInterval]

        if let recorded = workout.pauses {
            pauseIntervals = recorded
        } else {
            // Compatibility for workouts recorded by older TestFlight
            // builds. Those builds stored active duration but not the actual
            // pause timestamps. Preserve the correct Health workout duration
            // by representing the missing inactive time as one synthetic
            // pause immediately before the end.
            let wallClockDuration =
                max(
                    0,
                    end.timeIntervalSince(
                        workout.start
                    )
                )
            let inactiveDuration =
                max(
                    0,
                    wallClockDuration -
                        workout.accumulatedSeconds
                )

            guard inactiveDuration > 0.5 else {
                return []
            }

            pauseIntervals = [
                PhoneWorkoutPauseInterval(
                    startedAt:
                        max(
                            workout.start,
                            end.addingTimeInterval(
                                -inactiveDuration
                            )
                        ),
                    endedAt: end
                )
            ]
        }

        return pauseIntervals.flatMap {
            interval -> [HKWorkoutEvent] in

            let pauseStart =
                min(
                    max(
                        interval.startedAt,
                        workout.start
                    ),
                    end
                )
            let resumeDate =
                min(
                    max(
                        interval.endedAt ?? end,
                        pauseStart
                    ),
                    end
                )

            guard resumeDate > pauseStart else {
                return []
            }

            return [
                HKWorkoutEvent(
                    type: .pause,
                    dateInterval: DateInterval(
                        start: pauseStart,
                        duration: 0
                    ),
                    metadata: nil
                ),
                HKWorkoutEvent(
                    type: .resume,
                    dateInterval: DateInterval(
                        start: resumeDate,
                        duration: 0
                    ),
                    metadata: nil
                )
            ]
        }
    }

    private func beginCollection(
        _ builder: HKWorkoutBuilder,
        at date: Date
    ) async throws {
        try await withCheckedThrowingContinuation {
            (continuation:
                CheckedContinuation<Void, Error>) in
            builder.beginCollection(
                withStart: date
            ) { success, error in
                if let error {
                    continuation.resume(
                        throwing: error
                    )
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing:
                            IPhoneWorkoutHealthError
                                .operationFailed(
                                    "start the workout"
                                )
                    )
                }
            }
        }
    }

    private func addMetadata(
        _ metadata: [String: Any],
        to builder: HKWorkoutBuilder
    ) async throws {
        try await withCheckedThrowingContinuation {
            (continuation:
                CheckedContinuation<Void, Error>) in
            builder.addMetadata(
                metadata
            ) { success, error in
                if let error {
                    continuation.resume(
                        throwing: error
                    )
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing:
                            IPhoneWorkoutHealthError
                                .operationFailed(
                                    "attach workout metadata"
                                )
                    )
                }
            }
        }
    }

    private func addWorkoutEvents(
        _ events: [HKWorkoutEvent],
        to builder: HKWorkoutBuilder
    ) async throws {
        try await withCheckedThrowingContinuation {
            (continuation:
                CheckedContinuation<Void, Error>) in
            builder.addWorkoutEvents(
                events
            ) { success, error in
                if let error {
                    continuation.resume(
                        throwing: error
                    )
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing:
                            IPhoneWorkoutHealthError
                                .operationFailed(
                                    "save pause and resume events"
                                )
                    )
                }
            }
        }
    }

    private func addSamples(
        _ samples: [HKSample],
        to builder: HKWorkoutBuilder
    ) async throws {
        try await withCheckedThrowingContinuation {
            (continuation:
                CheckedContinuation<Void, Error>) in
            builder.add(
                samples
            ) { success, error in
                if let error {
                    continuation.resume(
                        throwing: error
                    )
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing:
                            IPhoneWorkoutHealthError
                                .operationFailed(
                                    "attach workout samples"
                                )
                    )
                }
            }
        }
    }

    private func endCollection(
        _ builder: HKWorkoutBuilder,
        at date: Date
    ) async throws {
        try await withCheckedThrowingContinuation {
            (continuation:
                CheckedContinuation<Void, Error>) in
            builder.endCollection(
                withEnd: date
            ) { success, error in
                if let error {
                    continuation.resume(
                        throwing: error
                    )
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing:
                            IPhoneWorkoutHealthError
                                .operationFailed(
                                    "end the workout"
                                )
                    )
                }
            }
        }
    }

    private func finishWorkout(
        _ builder: HKWorkoutBuilder
    ) async throws -> HKWorkout {
        try await withCheckedThrowingContinuation {
            (continuation:
                CheckedContinuation<HKWorkout, Error>) in
            builder.finishWorkout {
                workout,
                error in

                if let error {
                    continuation.resume(
                        throwing: error
                    )
                } else if let workout {
                    continuation.resume(
                        returning: workout
                    )
                } else {
                    continuation.resume(
                        throwing:
                            IPhoneWorkoutHealthError
                                .workoutNotCreated
                    )
                }
            }
        }
    }

    /// Local, user-specific reference. Never interpreted as live belt speed.
    var lastTreadmillSpeedReference: (speed: Double, date: Date)? {
        history
            .filter { $0.runEnvironment == .treadmill && $0.end != nil }
            .sorted { $0.start > $1.start }
            .compactMap { workout -> (speed: Double, date: Date)? in
                guard let speed = workout.averageLoggedTreadmillSpeedKilometersPerHour,
                      speed >= 3, speed <= 25 else { return nil }
                return (speed, workout.end ?? workout.start)
            }
            .first
    }

    /// Record user-reported treadmill pace for history/next coaching session
    /// without advancing distance or modifying the current belt-speed estimate.
    func recordTreadmillHistoricalSpeedKilometersPerHour(_ speed: Double) {
        guard var workout = active,
              workout.runEnvironment == .treadmill,
              speed.isFinite, (0...30).contains(speed) else { return }
        var points = workout.treadmillSpeedHistory ?? []
        let elapsed = workout.elapsed(at: Date())
        if points.last?.kilometersPerHour != speed ||
           (points.last?.activeElapsedSeconds ?? -1) < elapsed - 60 {
            points.append(PhoneTreadmillSpeedEntry(
                activeElapsedSeconds: elapsed,
                kilometersPerHour: speed
            ))
            workout.treadmillSpeedHistory = points
            active = workout
            checkpoint(force: true)
        }
    }

    func setTreadmillSpeedKilometersPerHour(_ speed: Double) {
        guard var workout = active, workout.runEnvironment == .treadmill,
              workout.indoorVenue != .indoorRunning,
              speed.isFinite, (0...30).contains(speed) else { return }
        workout.setTreadmillSpeed(speed, at: Date())
        active = workout
        checkpoint()
    }

    private func stopWorkoutTicks() {
        treadmillTickTask?.cancel()
        treadmillTickTask = nil
        structuredTickTask?.cancel()
        structuredTickTask = nil
    }

    private func startStructuredTicksIfNeeded() {
        guard active?.resumedAt != nil else { return }
        guard active?.structuredRunningWorkout?.steps.isEmpty == false,
              structuredTickTask == nil else { return }
        structuredTickTask = Task { @MainActor [weak self] in
            var lastMinuteCheckpointKey: String?
            var lastCoachTickSecond = -1
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, let self,
                      let current = self.active,
                      current.structuredRunningWorkout != nil else { return }
                guard current.resumedAt != nil,
                      current.structuredWorkoutComplete != true,
                      current.awaitingMainStart != true,
                      let step = self.currentStructuredStep else { continue }
                let now = Date()
                self.announceTimedRecoveryCountdownIfDue(current, at: now)
                // Use the same clock sample for countdown and interval evaluation.
                let elapsed = current.elapsed(at: now)
                let elapsedInStep = max(elapsed -
                    (current.structuredStepStartElapsedTime ?? 0), 0)
                let minute = Int(elapsedInStep / 60)
                let minuteKey = "\(step.id):\(minute)"
                let coachSecond = Int(elapsed)
                if coachSecond != lastCoachTickSecond {
                    lastCoachTickSecond = coachSecond
                    self.announceStructuredIntervalCues(current, elapsed: elapsed)
                    if let config = current.audioCoachConfiguration {
                        self.evaluatePhoneAdaptiveCoach(current, configuration: config)
                    }
                }
                if minute > 0 && minuteKey != lastMinuteCheckpointKey {
                    lastMinuteCheckpointKey = minuteKey
                    self.checkpoint(force: true)
                }
                if step.phase == "cooldown" ||
                   (step.phase == "warmup" &&
                    current.effectiveSharedCardioPlan?.autoStartMainAfterWarmup != true) {
                    continue
                }
                // Use authoritative active time, not a second timer.
                if step.measure == .time,
                   (step.phase == "warmup"
                      ? current.effectiveSharedCardioPlan?.autoStartMainAfterWarmup == true
                      : (current.effectiveSharedCardioPlan?.autoAdvanceTimedSteps ?? true)),
                   let duration = step.durationSeconds,
                   elapsed - (current.structuredStepStartElapsedTime ?? 0) >= duration {
                    self.checkpoint(force: true)
                }
            }
        }
    }

    private func startTreadmillTicksIfNeeded() {
        guard active?.resumedAt != nil, active?.runEnvironment == .treadmill, treadmillTickTask == nil else { return }
        treadmillTickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self,
                      self.active?.runEnvironment == .treadmill else { return }
                if self.active?.resumedAt != nil { self.checkpoint(force: false) }
            }
        }
    }

    func checkpoint(force: Bool = true) {
        guard var workout = active else { return }

        // Lifecycle refreshes must not make an old recovered session look
        // newly recorded. Keep the durable suspension point until resume.
        if let recoveredWorkoutLastCheckpoint, workout.resumedAt == nil {
            workout.lastCheckpoint = recoveredWorkoutLastCheckpoint
            active = workout
            persistActiveCheckpoint(force: force)
            syncLiveActivity()
            return
        }

        let now = Date()
        workout.advanceTreadmillDistance(at: now)
        workout.lastCheckpoint = now

        if workout.resumedAt != nil {
            recordRunningMinuteIfDue(&workout, at: now)
            evaluateStructuredWorkout(
                &workout
            )
            evaluateCoachAnnouncements(
                workout
            )
        }

        active = workout
        evaluateIndoorSuggestion(now: now)
        persistActiveCheckpoint(force: force)
        syncLiveActivity()
    }

    @discardableResult
    func beginLiveExerciseTransition(workoutID: UUID, expectedStepIndex: Int) -> Bool {
        guard var workout = active, workout.id == workoutID, !saving,
              (workout.structuredStepIndex ?? 0) == expectedStepIndex,
              !automaticPauseActive, recoveredWorkoutLastCheckpoint == nil,
              workout.beginLiveExerciseTransition(at: Date())
        else { return false }
        workout.indoorPromptPending = false
        active = workout
        resetIndoorProbe()
        // Transition rest counts. Reset motion evidence rather than letting
        // the inactivity detector pause the original recording behind the UI.
        autoPauseDetector.reset(enabled: workout.autoPauseEnabled == true)
        phoneAdaptiveCoach.reset()
        persistActiveCheckpoint(force: true)
        startStructuredTicksIfNeeded()
        syncLiveActivity()
        return true
    }

    func startNextLiveExercise(workoutID: UUID, transitionID: UUID) {
        guard var workout = active, workout.id == workoutID, !saving,
              workout.resumedAt != nil,
              workout.currentLiveExerciseTransition?.id == transitionID
        else { return }
        if nextStructuredStep == nil {
            guard workout.queueFreeExerciseAfterLiveTransition() else { return }
            active = workout
        }
        advanceStructuredStepManually()
    }

    /// Queue the selected intervals on the SAME recording. While running
    /// freely, the current open "Fri løping" portion continues to accumulate
    /// its original time and distance until the athlete explicitly taps Next.
    /// Never infer/insert a new ten-minute warm-up or reset the recording.
    @discardableResult
    func appendRunningIntervalsDuringWorkout(
        _ template: RunningWorkoutTemplate,
        expectedWorkoutID: UUID,
        startNow: Bool
    ) -> Bool {
        // Queuing intervals is safe during a deliberate pause, too.
        // Only manual Next after resuming may start the new interval.
        guard var workout = active, workout.id == expectedWorkoutID,
              !workout.walking, !saving else { return false }

        var addition = watchRunningWorkoutTransfer(from: template)
        // The user may already have warmed up during free running.
        // Keep the selected interval program but do not add a second warm-up.
        let intervalSteps =
            ATHLTHRunningWorkoutAppendPolicy.stepsAfterExistingFreeRun(
                addition.steps
            )
        guard !intervalSteps.isEmpty,
              ATHLTHRunningWorkoutAppendPolicy.canAppend(
                hasInProgressStructuredSteps: false,
                startNow: true,
                steps: intervalSteps
              ) else { return false }
        addition.steps = intervalSteps

        if var existing = workout.structuredRunningWorkout,
           workout.structuredWorkoutComplete != true {
            // Even when another structured phase is active, never replace it
            // on selection. Queue the next part after all existing phases.
            if workout.hasLiveExerciseTransitions {
                guard workout.resumedAt != nil,
                      existing.steps.count + addition.steps.count <= 150 else { return false }
            }
            existing.steps.append(contentsOf: addition.steps)
            existing.sourceWorkoutID = nil
            workout.structuredRunningWorkout = existing
        } else {
            let isAlreadyStructured = workout.structuredRunningWorkout != nil
            if isAlreadyStructured {
                // A completed plan may continue with a fresh, open segment;
                // its recorded phases remain in the immutable evidence list.
                let previousSteps = workout.structuredRunningWorkout?.steps ?? []
                addition.steps = previousSteps + addition.steps
                workout.structuredStepIndex = previousSteps.count
                workout.structuredStepStartElapsedTime = workout.elapsed(at: Date())
                workout.structuredStepStartDistanceMeters = workout.distanceMeters
            } else {
                // Synthetic open stage represents the actual running already
                // completed, from its original first second and first meter.
                // This is not an additional warm-up exercise.
                addition.steps.insert(
                    ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(),
                    at: 0
                )
                // A manually attached program is not a fully completed
                // unmodified copy of the original library template.
                addition.sourceWorkoutID = nil
                workout.structuredStepIndex = 0
                workout.structuredStepStartElapsedTime = 0
                workout.structuredStepStartDistanceMeters = 0
            }
            workout.structuredRunningWorkout = addition
        }

        // Manual advancement from the freely running portion is mandatory:
        // merely picking a workout must not start the first interval.
        workout.awaitingMainStart = false
        workout.structuredWorkoutComplete = false
        active = workout
        persistActiveCheckpoint(force: true)
        startStructuredTicksIfNeeded()
        syncLiveActivity()
        return true
    }

    /// An athlete-approved edit to the current timed stage only. Stale UI
    /// requests cannot change the next stage or a different recording.
    @discardableResult
    func adjustCurrentTimedStep(workoutID: UUID, stepID: UUID, seconds: Int) -> Bool {
        guard var workout = active, workout.id == workoutID,
              !saving, workout.resumedAt != nil,
              workout.awaitingMainStart != true, workout.structuredWorkoutComplete != true,
              var plan = workout.structuredRunningWorkout,
              let index = workout.structuredStepIndex, plan.steps.indices.contains(index),
              plan.steps[index].id == stepID, plan.steps[index].measure == .time,
              let duration = plan.steps[index].durationSeconds else { return false }
        let now = Date()
        let elapsed = max(0, workout.elapsed(at: now) - (workout.structuredStepStartElapsedTime ?? 0))
        guard let revised = ATHLTHLiveStepDurationAdjustment.adjustedDuration(
            original: duration, elapsed: elapsed, delta: seconds,
            phase: plan.steps[index].phase,
            countdownProtected: criticalCountdownEndsAt.map { now < $0 } ?? false
        ) else { return false }
        plan.steps[index].durationSeconds = revised
        workout.structuredRunningWorkout = plan
        active = workout
        phoneAdaptiveCoach.reset()
        persistActiveCheckpoint(force: true)
        syncLiveActivity()
        return true
    }

    @discardableResult
    func setSharedCardioWaiting(_ enabled: Bool, workoutID: UUID, userID: UUID) -> Bool {
        guard var workout = active, workout.id == workoutID, recordingAccountID == userID,
              !saving, !enabled || workout.supportsSharedCardioWaiting else { return false }
        workout.sharedCardioHoldAtBoundaries = enabled
        if !enabled {
            workout.sharedCardioLastExitAt = Date()
            workout.automaticCardioConsentID = nil
        }
        active = workout
        // Never resume, pause, or skip a stage from this setting. The native
        // evaluator handles the next eligible tick using the effective plan.
        persistActiveCheckpoint(force: true)
        syncLiveActivity()
        return true
    }

    @discardableResult
    func setAutomaticSharedCardio(_ enabled: Bool, workoutID: UUID, userID: UUID) -> Bool {
        guard var workout = active, workout.id == workoutID, recordingAccountID == userID,
              !saving, !enabled || (workout.supportsSharedCardioWaiting &&
                workout.sharedCardioHoldAtBoundaries == true) else { return false }
        if enabled {
            if workout.automaticCardioConsentID == nil { workout.automaticCardioConsentID = UUID() }
        } else {
            workout.automaticCardioConsentID = nil
        }
        active = workout
        persistActiveCheckpoint(force: true)
        return true
    }

    /// No remote command may skip an unfinished step or resume a paused
    /// recorder. Use the existing journal transition only at a valid boundary.
    @discardableResult
    func advanceSharedCardioBoundary(workoutID: UUID, boundary: SharedWorkoutCardioBoundary,
                                    startsAt: Date, now: Date = Date()) -> Bool {
        guard !saving, !automaticPauseActive, recoveredWorkoutLastCheckpoint == nil,
              (0...2).contains(now.timeIntervalSince(startsAt)),
              let workout = active, workout.id == workoutID,
              workout.sharedCardioBoundary(at: now) == boundary else { return false }
        advanceStructuredStepManually()
        return active?.sharedCardioBoundary(at: now) != boundary
    }

    func advanceStructuredStepManually() {
        guard var workout = active,
              workout.resumedAt != nil,
              workout.structuredWorkoutComplete != true,
              currentStructuredStep != nil,
              (workout.awaitingMainStart == true || nextStructuredStep != nil) else { return }
        if workout.awaitingMainStart == true {
            // Waiting time/distance is not credited to the first interval.
            workout.structuredStepStartElapsedTime = workout.elapsed(at: Date())
            workout.structuredStepStartDistanceMeters = workout.distanceMeters
            workout.awaitingMainStart = false
            if workout.structuredRunningWorkout?.deferRouteUntilMain == true,
               workout.structuredStepIndex == 1 {
                // Warm-up distance is part of the overall recording, not the route.
                workout.routeLegDistanceOffsetMeters = workout.distanceMeters
            }
            active = workout
            persistActiveCheckpoint(force: true)
            syncLiveActivity()
            if let index = workout.structuredStepIndex,
               let steps = workout.structuredRunningWorkout?.steps,
               steps.indices.contains(index) {
                NotificationCenter.default.post(
                    name: Notification.Name("athlth.spotifyWorkoutStepBegan"),
                    object: nil,
                    userInfo: ["workoutID": workout.id, "stepIndex": index]
                )
            }
            if let index = workout.structuredStepIndex,
               let steps = workout.structuredRunningWorkout?.steps,
               steps.indices.contains(index),
               ATHLTHSpotifyIntervalCuePolicy.isEffort(steps[index].phase) {
                NotificationCenter.default.post(
                    name: Notification.Name("athlth.spotifyRunEffortBegan"),
                    object: nil,
                    userInfo: [
                        "workoutID": workout.id,
                        "stepIndex": index,
                        "effortOrdinal": steps.prefix(index).filter {
                            ATHLTHSpotifyIntervalCuePolicy.isEffort($0.phase)
                        }.count,
                        "targetDurationSeconds": steps[index].durationSeconds ?? 0,
                        "intensityText": steps[index].intensityText ?? ""
                    ]
                )
            }
            announceStructuredStepIfNeeded(prefix: "Starting")
            return
        }
        // This action is an explicit user request to proceed. Automatic
        // transition rules still apply only to timer-driven progression.
        evaluateStructuredWorkout(&workout, forceManualAdvance: true)
        active = workout
        persistActiveCheckpoint(force: true)
        syncLiveActivity()
    }

    struct SoloGhostLiveState {
        let meters: Double
        let leadMeters: Double
        let gapSeconds: Double
        let ghostPace: Double
        let averagePace: Double
        let elapsed: Double
        let targetMeters: Double?
        let ghostFinishSeconds: Double?

        var title: String { "Ghost" }
    }

    /// Live position against a digital pacer, from the workout's own clock.
    func soloGhostLiveState(at date: Date = Date()) -> SoloGhostLiveState? {
        active.flatMap { soloGhostLiveState(for: $0, at: date) }
    }

    /// The first card in any Ghost Race. Nil until the race itself begins.
    func ghostDuelState(for workout: PhoneWorkout, reference: GhostRaceReference?, at date: Date) -> ATHLTHGhostDuelState? {
        if workout.structuredRunningWorkout?.soloGhostRace == true {
            guard let solo = soloGhostLiveState(for: workout, at: date) else { return nil }
            return ATHLTHGhostDuelState(
                opponent: "Ghost", elapsed: solo.elapsed, meters: solo.meters, gapSeconds: solo.gapSeconds,
                leadMeters: solo.leadMeters, targetMeters: solo.targetMeters,
                ghostFinishSeconds: solo.ghostFinishSeconds, finished: workout.structuredWorkoutComplete == true)
        }
        guard workout.ghostRaceTitle != nil else { return nil }
        var elapsed = workout.elapsed(at: date)
        if workout.structuredRunningWorkout?.deferRouteUntilMain == true {
            guard (workout.structuredStepIndex ?? 0) > 0, workout.awaitingMainStart != true else { return nil }
            elapsed = max(0, elapsed - (workout.structuredStepStartElapsedTime ?? 0))
        }
        let total = reference.map(\.routeDistanceMeters)
        let onRoute = total.flatMap { total in workout.routeProgressPercent.map { total * min(max($0, 0), 100) / 100 } }
        let meters = onRoute ?? max(0, workout.distanceMeters - (workout.routeLegDistanceOffsetMeters ?? 0))
        return ATHLTHGhostDuelState(
            opponent: workout.ghostOpponentName ?? "Ghost", elapsed: elapsed, meters: meters,
            gapSeconds: workout.resumedAt == nil ? nil : workout.ghostTimeDeltaSeconds,
            leadMeters: workout.resumedAt == nil ? nil : workout.ghostDistanceDeltaMeters,
            targetMeters: total, ghostFinishSeconds: reference?.durationSeconds)
    }

    private func soloGhostLiveState(for workout: PhoneWorkout, at date: Date = Date()) -> SoloGhostLiveState? {
        guard let plan = workout.structuredRunningWorkout, let raceIndex = plan.soloGhostStepIndex,
              let timeline = ATHLTHSoloGhostTimeline(step: plan.steps[raceIndex]) else { return nil }
        let elapsed: Double
        let meters: Double
        if let recorded = workout.recordedRunningSteps?.first(where: { $0.index == raceIndex }) {
            elapsed = recorded.activeSeconds
            meters = recorded.distanceMeters
        } else {
            // During the warm-up the ghost has not started yet.
            guard workout.awaitingMainStart != true, workout.structuredWorkoutComplete != true,
                  (workout.structuredStepIndex ?? 0) == raceIndex else { return nil }
            elapsed = max(0, workout.elapsed(at: date) - (workout.structuredStepStartElapsedTime ?? 0))
            meters = max(0, workout.distanceMeters - (workout.structuredStepStartDistanceMeters ?? 0))
        }
        guard let lead = timeline.lead(elapsed: elapsed, meters: meters),
              let gap = timeline.timeGap(elapsed: elapsed, meters: meters) else { return nil }
        return .init(meters: meters, leadMeters: lead, gapSeconds: gap,
                     ghostPace: timeline.pace(atElapsed: elapsed), averagePace: timeline.averagePace,
                     elapsed: elapsed, targetMeters: plan.steps[raceIndex].distanceMeters,
                     ghostFinishSeconds: plan.steps[raceIndex].distanceMeters.map { timeline.elapsed(atMeters: $0) })
    }

    /// Uses the original iPhone workout clock and recorded steps, so Ghost
    /// stays continuous without creating another recording or timer.
    func intervalGhostLiveLeadMeters(at date: Date = Date()) -> Double? {
        if active?.structuredRunningWorkout?.soloGhostRace == true {
            return soloGhostLiveState(at: date)?.leadMeters
        }
        guard let workout = active,
              let plan = workout.structuredRunningWorkout,
              let configuration = plan.intervalGhostConfiguration,
              configuration.isEnabled, configuration.isValid
        else { return nil }
        var progress = ATHLTHIntervalGhostPacer.VirtualProgress()
        for recorded in (workout.recordedRunningSteps ?? []).sorted(by: { $0.index < $1.index }) {
            guard plan.steps.indices.contains(recorded.index) else { continue }
            let step = plan.steps[recorded.index]
            guard let next = configuration.progress(
                from: progress, segmentID: step.ghostSourceSegmentID ?? step.id,
                kind: intervalGhostKind(for: step),
                elapsedSeconds: recorded.activeSeconds,
                actualMeters: recorded.distanceMeters
            ) else { return nil }
            progress = next
        }
        if workout.awaitingMainStart != true,
           workout.structuredWorkoutComplete != true,
           let index = workout.structuredStepIndex,
           plan.steps.indices.contains(index) {
            let step = plan.steps[index]
            guard let next = configuration.progress(
                from: progress, segmentID: step.ghostSourceSegmentID ?? step.id,
                kind: intervalGhostKind(for: step),
                elapsedSeconds: max(0, workout.elapsed(at: date) -
                    (workout.structuredStepStartElapsedTime ?? 0)),
                actualMeters: max(0, workout.distanceMeters -
                    (workout.structuredStepStartDistanceMeters ?? 0))
            ) else { return nil }
            progress = next
        }
        return progress.leadMeters
    }

    private func intervalGhostKind(
        for step: WatchRunningWorkoutStep
    ) -> ATHLTHIntervalGhostPacer.SegmentKind {
        switch step.phase {
        case "warmup": return .warmup
        case "cooldown": return .cooldown
        case "recovery":
            return step.ghostFollowsRecovery == true
                ? .activeRecovery : .passiveRecovery
        default: return .work
        }
    }

    var currentStructuredStep:
        WatchRunningWorkoutStep?
    {
        guard let workout = active,
              let plan =
                workout.structuredRunningWorkout,
              plan.steps.indices.contains(
                workout.structuredStepIndex ?? 0
              )
        else {
            return nil
        }

        return plan.steps[
            workout.structuredStepIndex ?? 0
        ]
    }

    var nextStructuredStep:
        WatchRunningWorkoutStep?
    {
        guard let workout = active,
              let plan =
                workout.structuredRunningWorkout
        else {
            return nil
        }

        let next =
            (workout.structuredStepIndex ?? 0) + 1

        return plan.steps.indices.contains(next)
            ? plan.steps[next]
            : nil
    }

    func applyGhostComparison(
        _ comparison: GhostRaceComparison?,
        title: String?,
        configuration:
            WatchGhostRaceAudioConfiguration?
    ) {
        guard var workout = active,
              !workout.walking
        else {
            return
        }

        guard workout.ghostDisabledDuringWorkout != true else { return }
        ghostOpponentName =
            workout.ghostOpponentName ??
            ghostOpponentName

        if let configuration {
            workout.ghostAudioConfiguration =
                configuration
        }

        guard let comparison else {
            workout.ghostRaceTitle = nil
            workout.ghostDistanceDeltaMeters = nil
            workout.ghostTimeDeltaSeconds = nil
            active = workout
            return
        }

        workout.ghostRaceTitle =
            ghostOpponentName ??
            title ??
            "Ghost"
        workout.ghostDistanceDeltaMeters =
            comparison.signedDistanceMeters
        workout.ghostTimeDeltaSeconds =
            comparison.signedTimeSeconds

        evaluateGhostUpdates(
            workout: workout,
            distanceDelta:
                comparison.signedDistanceMeters,
            timeDelta:
                comparison.signedTimeSeconds
        )

        active = workout
        persistActiveCheckpoint()
        syncLiveActivity()
    }

    func applyLiveGhostUpdate(
        title: String,
        distanceDelta: Double,
        timeDelta: TimeInterval?,
        configuration:
            WatchGhostRaceAudioConfiguration?
    ) {
        guard var workout = active,
              !workout.walking,
              workout.ghostDisabledDuringWorkout != true
        else {
            return
        }

        ghostOpponentName =
            title.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty
                ? nil
                : title
        workout.ghostOpponentName =
            ghostOpponentName

        workout.ghostRaceTitle = title
        workout.ghostDistanceDeltaMeters =
            distanceDelta
        workout.ghostTimeDeltaSeconds =
            timeDelta
        if let configuration {
            workout.ghostAudioConfiguration =
                configuration
        }

        evaluateGhostUpdates(
            workout: workout,
            distanceDelta: distanceDelta,
            timeDelta: timeDelta
        )

        active = workout
        persistActiveCheckpoint()
        syncLiveActivity()
    }

    func configureGhostOpponentName(
        _ name: String?
    ) {
        let trimmed =
            name?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        ghostOpponentName =
            trimmed?.isEmpty == false
                ? trimmed
                : nil

        if var workout = active,
           workout.ghostDisabledDuringWorkout != true {
            workout.ghostOpponentName =
                ghostOpponentName
            if ghostOpponentName != nil {
                workout.ghostRaceTitle =
                    ghostOpponentName
            }
            active = workout
            persistActiveCheckpoint(
                force: true
            )
        }
    }

    /// Leave the duellist and HealthKit session intact, but discard an
    /// expired GPS advantage. This is a display/audio reset only.
    func clearLiveGhostGap() {
        guard var workout = active,
              !workout.walking,
              workout.ghostRaceTitle != nil,
              workout.ghostDistanceDeltaMeters != nil ||
                workout.ghostTimeDeltaSeconds != nil
        else { return }

        workout.ghostDistanceDeltaMeters = nil
        workout.ghostTimeDeltaSeconds = nil
        active = workout
        persistActiveCheckpoint()
        syncLiveActivity()
    }

    func applyLiveGhostConnectionState(
        opponentName: String,
        state: String,
        configuration:
            WatchGhostRaceAudioConfiguration
    ) {
        let normalized =
            state.uppercased()
        if normalized != "LIVE" {
            clearLiveGhostGap()
        }

        guard configuration.enabled,
              configuration
                .shouldAnnounceLiveConnectionChanges,
              active != nil
        else {
            lastLiveGhostConnectionText =
                normalized
            return
        }

        let previous =
            lastLiveGhostConnectionText
        lastLiveGhostConnectionText =
            normalized

        guard let previous,
              previous != normalized
        else {
            return
        }

        let name =
            opponentName.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        let resolvedName =
            name.isEmpty
                ? ATHLTHLocalization.choose(
                    english: "your opponent",
                    norwegian: "motstanderen"
                )
                : name

        if normalized == "LIVE",
           previous != "LIVE" {
            deliverPhoneGuidanceAlert(
                english:
                    "\(resolvedName) is live again.",
                norwegian:
                    "\(resolvedName) er live igjen.",
                delivery:
                    configuration
                        .resolvedImportantLeadChangeDelivery,
                haptic: .success,
                priority: .ghostImportant,
                coachConfiguration:
                    active?
                        .audioCoachConfiguration
            )
        } else if previous == "LIVE",
                  normalized != "LIVE" {
            deliverPhoneGuidanceAlert(
                english:
                    "Live connection to \(resolvedName) is interrupted.",
                norwegian:
                    "Live-tilkoblingen til \(resolvedName) er avbrutt.",
                delivery:
                    configuration
                        .resolvedImportantLeadChangeDelivery,
                haptic: .warning,
                priority: .ghostImportant,
                coachConfiguration:
                    active?
                        .audioCoachConfiguration
            )
        }
    }

    private func cachePlannedRouteGeometry(
        _ route: TrainingRoute?
    ) {
        guard let route,
              route.coordinates.count >= 2
        else {
            plannedRouteLocations = []
            plannedRouteCumulativeMeters = []
            plannedRouteGeometryMeters = 0
            return
        }

        let locations =
            route.coordinates
                .sorted {
                    $0.sequence < $1.sequence
                }
                .map {
                    CLLocation(
                        latitude: $0.latitude,
                        longitude: $0.longitude
                    )
                }

        let geometry =
            ATHLTHRouteGuidanceEngine
                .cumulativeGeometry(
                    locations: locations
                )

        plannedRouteLocations = locations
        plannedRouteCumulativeMeters =
            geometry.cumulativeMeters
        plannedRouteGeometryMeters =
            geometry.totalMeters
    }

    private func restoreRouteGeometry(
        from workout: PhoneWorkout
    ) {
        guard plannedRouteLocations.isEmpty,
              let coordinates =
                workout.plannedRouteCoordinates,
              coordinates.count >= 2
        else {
            return
        }

        let locations =
            coordinates
                .sorted {
                    $0.sequence < $1.sequence
                }
                .map {
                    CLLocation(
                        latitude: $0.latitude,
                        longitude: $0.longitude
                    )
                }
        let geometry =
            ATHLTHRouteGuidanceEngine
                .cumulativeGeometry(
                    locations: locations
                )

        plannedRouteLocations = locations
        plannedRouteCumulativeMeters =
            geometry.cumulativeMeters
        plannedRouteGeometryMeters =
            geometry.totalMeters
    }

    private func resetRouteRuntime() {
        audioCoachRollingKilometer.reset()
        motionQuestions.stop()
        plannedRouteLocations = []
        plannedRouteCumulativeMeters = []
        plannedRouteGeometryMeters = 0
        nextDistanceAnnouncementMeters = nil
        nextTimeAnnouncementSeconds = nil
        nextFuelAnnouncementSeconds = nil
        resetRouteAlertRuntime()
        resetGhostRuntime(
            configuration: nil
        )
        guidancePriorityGate.reset()
        coachEventLedger.reset()
        coachCueQueue.reset()
        coachSpeechPaused = false
        coachReplayMemory.reset()
        lastCoachMessage = nil
        speechSynthesizer.stopSpeaking(
            at: .immediate
        )
    }

    private func resetCoachThresholds(
        configuration:
            WatchAudioCoachConfiguration?
    ) {
        coachCadenceSensor.stop()
        lastGoalEncouragementAt = nil
        soloGhostCueTracker = .init()
        phoneAdaptiveCoach.reset()
        phoneAdaptiveWorkoutID = nil
        phoneAdaptiveLastSample = nil
        customAudioCoachLastSlots = ATHLTHAudioCoachRuleDelivery.initialSlots(
            rules: configuration?.activeCustomRules ?? [],
            distanceMeters: active?.distanceMeters ?? 0,
            elapsedSeconds: active?.elapsed(at: Date()) ?? 0
        )
        guard let configuration,
              configuration.enabled
        else {
            nextDistanceAnnouncementMeters = nil
            nextTimeAnnouncementSeconds = nil
            nextFuelAnnouncementSeconds = nil
            return
        }

        nextFuelAnnouncementSeconds = ATHLTHFuelVoicePrompt.nextDue(
            after: 0,
            config: configuration
        )

        if let interval =
                configuration.distanceIntervalMeters,
           interval > 0 {
            nextDistanceAnnouncementMeters =
                interval
        } else {
            nextDistanceAnnouncementMeters = nil
        }

        if let interval =
                configuration.timeIntervalSeconds,
           interval > 0 {
            nextTimeAnnouncementSeconds =
                interval
        } else {
            nextTimeAnnouncementSeconds = nil
        }
    }

    private func resetRouteAlertRuntime() {
        offRouteStartedAt = nil
        lastOffRouteAlertAt = nil
        lastSpokenRouteTurnIndex = nil
        routeWasOff = false
        routeAlertArmed = false
        routeOnTrackSamples = 0
    }

    private func resetGhostRuntime(
        configuration:
            WatchGhostRaceAudioConfiguration?
    ) {
        lastGhostAnnouncedLeadMeters = nil
        lastGhostLeadAlertAt = nil
        lastGhostLeadSign = 0
        ghostFinalPhaseAnnounced = false
        ghostOpponentName = nil
        lastLiveGhostConnectionText = nil

        if let interval =
                configuration?
                    .distanceIntervalMeters,
           interval > 0 {
            nextGhostDistanceAnnouncementMeters =
                interval
        } else {
            nextGhostDistanceAnnouncementMeters =
                nil
        }

        if let interval =
                configuration?
                    .timeIntervalSeconds,
           interval > 0 {
            nextGhostTimeAnnouncementSeconds =
                interval
        } else {
            nextGhostTimeAnnouncementSeconds =
                nil
        }
    }


    private func updatePace(
        workout: inout PhoneWorkout,
        location: CLLocation
    ) {
        guard workout.runEnvironment == .outdoor,
              let rawPace = ATHLTHRunningPace.outdoorGPS(
                  speedMetersPerSecond: location.speed,
                  isOutdoor: true
              ),
              ATHLTHCoachSensorFreshness.isFresh(
                  sampledAt: location.timestamp,
                  maximumAge:
                    ATHLTHCoachSensorFreshness.maximumPaceAge
              )
        else {
            return
        }

        coachPaceSampleAt = location.timestamp

        if let existing =
            workout
                .currentPaceSecondsPerKilometer {
            workout
                .currentPaceSecondsPerKilometer =
                    existing * 0.72 +
                    rawPace * 0.28
        } else {
            workout
                .currentPaceSecondsPerKilometer =
                    rawPace
        }
    }

    var liveRouteNavigationCue: ATHLTHRouteNavigationCue.Instruction? {
        guard let workout = active,
              let index = workout.routeNearestPointIndex,
              let coords = workout.plannedRouteCoordinates,
              let point = workout.points.last,
              let deviation = workout.routeDeviationMeters else { return nil }
        let sorted = coords.sorted { $0.sequence < $1.sequence }
        let route = sorted.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        if workout.routeAlertConfiguration?.enabled == true &&
            deviation > (workout.routeAlertConfiguration?.deviationMeters ?? 80) {
            return ATHLTHRouteNavigationCue.recovery(
                user: CLLocationCoordinate2D(
                    latitude: point.latitude, longitude: point.longitude
                ),
                courseDegrees: workout.routeCurrentCourseDegrees,
                route: route,
                nearestIndex: index,
                deviationMeters: deviation
            )
        }
        return ATHLTHRouteNavigationCue.nextTurn(route: route, nearestIndex: index)
    }

    var canRunBackToStart: Bool {
        guard let workout = active,
              !workout.walking,
              workout.runEnvironment != .treadmill,
              workout.returningToRouteStart != true,
              (workout.routeRemainingMeters ?? .infinity) <= 125,
              (workout.routeProgressPercent ?? 0) >= 85,
              (workout.routeDistanceToFinishMeters ?? .infinity) <= 100,
              let coordinates = workout.plannedRouteCoordinates,
              coordinates.count >= 2
        else { return false }
        let sorted = coordinates.sorted { $0.sequence < $1.sequence }
        guard let first = sorted.first, let last = sorted.last else {
            return false
        }
        return CLLocation(latitude: first.latitude, longitude: first.longitude)
            .distance(from: CLLocation(latitude: last.latitude,
                                       longitude: last.longitude)) > 60
    }

    func startReturnToRouteStart() {
        guard canRunBackToStart, var workout = active,
              let coordinates = workout.plannedRouteCoordinates else { return }
        workout.plannedRouteCoordinates = coordinates
            .sorted { $0.sequence < $1.sequence }
            .reversed()
            .enumerated()
            .map { index, point in
                RouteCoordinate(latitude: point.latitude,
                                longitude: point.longitude,
                                altitude: point.altitude,
                                sequence: index)
            }
        workout.plannedRouteTitle = ATHLTHLocalization.choose(
            english: "Return to start", norwegian: "Tilbake til start"
        )
        workout.plannedComparisonRouteID = nil
        workout.returningToRouteStart = true
        workout.routeLegDistanceOffsetMeters = workout.distanceMeters
        workout.routeProgressPercent = 0
        workout.routeRemainingMeters =
            (workout.plannedRouteDistanceKilometers ?? 0) * 1000
        workout.routeDeviationMeters = nil
        workout.routeNearestPointIndex = nil
        // Keep active elapsed time, completed distance and HealthKit recording.
        active = workout
        plannedRouteLocations = []
        plannedRouteCumulativeMeters = []
        plannedRouteGeometryMeters = 0
        restoreRouteGeometry(from: workout)
        resetRouteAlertRuntime()
        persistActiveCheckpoint(force: true)
        syncLiveActivity()
    }

    func disableGhostDuringWorkout() {
        guard var workout = active,
              workout.ghostRaceTitle != nil else { return }
        workout.ghostDisabledDuringWorkout = true
        workout.ghostRaceTitle = nil
        workout.ghostOpponentName = nil
        workout.ghostDistanceDeltaMeters = nil
        workout.ghostTimeDeltaSeconds = nil
        workout.ghostAudioConfiguration = nil
        active = workout
        ghostOpponentName = nil
        resetGhostRuntime(configuration: nil)
        persistActiveCheckpoint(force: true)
        syncLiveActivity()
    }

    private func updateRouteGuidance(
        workout: inout PhoneWorkout,
        location: CLLocation
    ) {
        // GPS/HealthKit recording continues through warm-up, but the chosen
        // route and its navigation cues must not begin until the main phase.
        if workout.structuredRunningWorkout?.deferRouteUntilMain == true,
           (workout.structuredStepIndex ?? 0) == 0 ||
           workout.awaitingMainStart == true {
            return
        }
        restoreRouteGeometry(
            from: workout
        )

        guard let guidance =
                ATHLTHRouteGuidanceEngine.state(
                    location: location,
                    routeLocations:
                        plannedRouteLocations,
                    cumulativeMeters:
                        plannedRouteCumulativeMeters,
                    geometryTotalMeters:
                        plannedRouteGeometryMeters,
                    advertisedDistanceMeters:
                        workout
                            .plannedRouteDistanceKilometers
                            .map { $0 * 1_000 },
                    workoutDistanceMeters: max(
                        0, workout.distanceMeters -
                            (workout.routeLegDistanceOffsetMeters ?? 0)
                    ),
                    previousRouteMeters: workout.routeProgressPercent.map {
                        $0 / 100 * plannedRouteGeometryMeters
                    }
                )
        else {
            return
        }

        workout.routeProgressPercent =
            guidance.progressPercent
        workout.routeRemainingMeters =
            guidance.remainingMeters
        workout.routeDeviationMeters =
            guidance.deviationMeters
        workout.routeDistanceToStartMeters =
            guidance.distanceToStartMeters
        workout.routeDistanceToFinishMeters =
            guidance.distanceToFinishMeters
        workout.routeNearestPointIndex = guidance.nearestRoutePointIndex
        workout.routeCurrentCourseDegrees =
            location.course >= 0 && location.course < 360
                ? location.course : nil
        workout.routeNextBearingDegrees =
            nextBearing(
                from: location,
                nearestIndex:
                    guidance
                        .nearestRoutePointIndex
            )

        let coordinates = plannedRouteLocations.map(\.coordinate)
        let recoveryCue = ATHLTHRouteNavigationCue.recovery(
            user: location.coordinate,
            courseDegrees: location.course >= 0 && location.course < 360
                ? location.course : nil,
            route: coordinates,
            nearestIndex: guidance.nearestRoutePointIndex,
            deviationMeters: guidance.deviationMeters
        )
        evaluateRouteAlert(
            workout: workout,
            deviationMeters: guidance.deviationMeters,
            horizontalAccuracy: location.horizontalAccuracy,
            locationAge: abs(location.timestamp.timeIntervalSinceNow),
            recoveryCue: recoveryCue
        )
        evaluateUpcomingTurn(
            workout: workout,
            location: location,
            route: coordinates,
            index: guidance.nearestRoutePointIndex,
            deviationMeters: guidance.deviationMeters,
            progressMeters: guidance.traveledAlongRouteMeters
        )
    }

    private func nextBearing(
        from location: CLLocation,
        nearestIndex: Int
    ) -> Double? {
        guard !plannedRouteLocations.isEmpty else {
            return nil
        }

        let nextIndex =
            min(
                nearestIndex + 1,
                plannedRouteLocations.count - 1
            )
        let next =
            plannedRouteLocations[nextIndex]

        guard nextIndex != nearestIndex else {
            return nil
        }

        let latitude1 =
            location.coordinate.latitude *
            .pi / 180
        let latitude2 =
            next.coordinate.latitude *
            .pi / 180
        let longitudeDelta =
            (
                next.coordinate.longitude -
                location.coordinate.longitude
            ) * .pi / 180

        let y =
            sin(longitudeDelta) *
            cos(latitude2)
        let x =
            cos(latitude1) *
                sin(latitude2) -
            sin(latitude1) *
                cos(latitude2) *
                cos(longitudeDelta)
        let degrees =
            atan2(y, x) *
            180 / .pi

        return (
            degrees + 360
        ).truncatingRemainder(
            dividingBy: 360
        )
    }

    private func evaluateGhostUpdates(
        workout: PhoneWorkout,
        distanceDelta: Double,
        timeDelta: TimeInterval?
    ) {
        guard let configuration =
                workout.ghostAudioConfiguration,
              configuration.enabled,
              workout.resumedAt != nil
        else {
            return
        }

        // A fixed Ghost follows a course, not the total distance the runner
        // happened to record after shortcuts or detours. Live Ghost without
        // a selected course continues to use measured workout kilometres.
        let courseDistance = workout.plannedRouteDistanceKilometers
            .flatMap { kilometers -> Double? in
                guard let latest = workout.points.last else { return nil }
                return ATHLTHGhostCourseProgressPolicy.trustedCourseMeters(
                    routeLengthMeters: kilometers * 1_000,
                    routeProgressPercent: workout.routeProgressPercent,
                    horizontalAccuracy: latest.accuracy,
                    positionAgeSeconds: abs(latest.timestamp.timeIntervalSinceNow),
                    deviationMeters: workout.routeDeviationMeters,
                    alertThresholdMeters:
                        workout.routeAlertConfiguration?.deviationMeters ?? 80
                )
            }
        if workout.plannedRouteDistanceKilometers != nil &&
           courseDistance == nil {
            // Never read stale pace/lead messages from an unverified course
            // position after GPS loss. Recording and music continue normally.
            return
        }
        let ghostCourseMeters = courseDistance ?? workout.distanceMeters
        var periodic = false

        if let interval =
                configuration.distanceIntervalMeters,
           interval > 0,
           let next =
                nextGhostDistanceAnnouncementMeters,
           ghostCourseMeters >= next {
            periodic = true
            var updatedNext = next
            repeat {
                updatedNext += interval
            } while ghostCourseMeters >= updatedNext
            nextGhostDistanceAnnouncementMeters = updatedNext
        }

        let elapsed =
            workout.elapsed(at: Date())

        if let interval =
                configuration.timeIntervalSeconds,
           interval > 0,
           let next =
                nextGhostTimeAnnouncementSeconds,
           elapsed >= next {
            periodic = true
            var updatedNext = next
            repeat {
                updatedNext += interval
            } while elapsed >= updatedNext
            nextGhostTimeAnnouncementSeconds =
                updatedNext
        }

        var finalPhaseRemainingMeters:
            Double?

        if configuration.shouldAnnounceFinalPhase,
           !ghostFinalPhaseAnnounced,
           let totalDistance = workout.plannedRouteDistanceKilometers
               .map({ max($0 * 1_000, 0) }),
           let courseDistance,
           totalDistance > 0 {
            let remaining = max(totalDistance - courseDistance, 0)

            if remaining > 0 &&
                remaining <=
                    configuration
                        .resolvedFinalPhaseStartMeters {
                ghostFinalPhaseAnnounced =
                    true
                finalPhaseRemainingMeters = remaining
            }
        }

        if periodic ||
            finalPhaseRemainingMeters != nil {
            deliverGhostUpdate(
                distanceDelta: distanceDelta,
                timeDelta: timeDelta,
                delivery:
                    configuration
                        .resolvedPeriodicDelivery,
                priority:
                    .ghostPeriodic,
                workout: workout,
                finalPhaseRemainingMeters:
                    finalPhaseRemainingMeters
            )
            lastGhostAnnouncedLeadMeters =
                distanceDelta
            // Periodic kilometre/time status must not consume the cooldown
            // for a real overtake or meaningful race event.
            lastGhostLeadSign =
                ghostLeadSign(
                    distanceDelta
                )
            return
        }

        guard (
            configuration
                .announceLeadChanges ||
            configuration
                .shouldAnnounceOvertakes
        ),
              elapsed >= 20
        else {
            return
        }

        let currentSign =
            ghostLeadSign(distanceDelta)
        let signChanged =
            currentSign != 0 &&
            lastGhostLeadSign != 0 &&
            currentSign != lastGhostLeadSign &&
            abs(distanceDelta) >=
                configuration
                    .resolvedLeadFlipThresholdMeters
        let change =
            lastGhostAnnouncedLeadMeters.map {
                abs(distanceDelta - $0)
            } ?? 0
        let movedEnough =
            configuration
                .announceLeadChanges &&
            change >=
                max(
                    configuration
                        .leadChangeThresholdMeters,
                    10
                )
        let overtakeDue =
            configuration
                .shouldAnnounceOvertakes &&
            signChanged
        let important =
            overtakeDue ||
            (
                configuration
                    .announceLeadChanges &&
                change >=
                    configuration
                        .resolvedImportantLeadChangeMeters
            )
        let requiredCooldown =
            important
                ? configuration
                    .resolvedImportantLeadChangeCooldownSeconds
                : configuration
                    .resolvedLeadChangeCooldownSeconds
        let cooldownSatisfied =
            lastGhostLeadAlertAt.map {
                Date().timeIntervalSince($0) >=
                    requiredCooldown
            } ?? true

        guard cooldownSatisfied &&
                (overtakeDue || movedEnough)
        else {
            if lastGhostAnnouncedLeadMeters ==
                nil {
                lastGhostAnnouncedLeadMeters =
                    distanceDelta
                lastGhostLeadSign =
                    currentSign
            }
            return
        }

        deliverGhostUpdate(
            distanceDelta: distanceDelta,
            timeDelta: timeDelta,
            delivery:
                important
                    ? configuration
                        .resolvedImportantLeadChangeDelivery
                    : configuration
                        .resolvedLeadChangeDelivery,
            priority:
                important
                    ? .ghostImportant
                    : .ghostPeriodic,
            workout: workout,
            finalPhaseRemainingMeters:
                nil
        )

        lastGhostAnnouncedLeadMeters =
            distanceDelta
        lastGhostLeadAlertAt = Date()
        lastGhostLeadSign = currentSign
    }

    private func deliverGhostUpdate(
        distanceDelta: Double,
        timeDelta: TimeInterval?,
        delivery: WatchAlertDelivery,
        priority: ATHLTHGuidancePriority,
        workout: PhoneWorkout,
        finalPhaseRemainingMeters:
            Double?
    ) {
        let meters =
            abs(distanceDelta)
        let configuration =
            workout
                .ghostAudioConfiguration ??
            .standard
        let mode =
            configuration
                .resolvedStatusDetailMode
        let includeDistance =
            mode != .time ||
            timeDelta == nil
        let includeTime =
            mode != .distance &&
            timeDelta != nil
        let opponent =
            ghostOpponentName?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
        let hasPerson =
            opponent?.isEmpty == false

        var englishParts: [String] = []
        var norwegianParts: [String] = []

        if let finalPhaseRemainingMeters {
            englishParts.append(
                "Final " +
                ghostGapDistancePhrase(
                    finalPhaseRemainingMeters,
                    norwegian: false
                ) +
                "."
            )
            norwegianParts.append(
                "Siste " +
                ghostGapDistancePhrase(
                    finalPhaseRemainingMeters,
                    norwegian: true
                ) +
                "."
            )
        }

        if meters < 8 {
            if let opponent,
               hasPerson {
                englishParts.append(
                    "You and \(opponent) are neck and neck."
                )
                norwegianParts.append(
                    "Du og \(opponent) ligger helt jevnt."
                )
            } else {
                englishParts.append(
                    "Ghost Race. Neck and neck."
                )
                norwegianParts.append(
                    "Ghost Race. Helt jevnt."
                )
            }
        } else if distanceDelta > 0 {
            if let opponent,
               hasPerson {
                if includeDistance {
                    englishParts.append(
                        "You are " +
                        ghostGapDistancePhrase(
                            meters,
                            norwegian: false
                        ) +
                        " ahead of \(opponent)."
                    )
                    norwegianParts.append(
                        "Du er " +
                        ghostGapDistancePhrase(
                            meters,
                            norwegian: true
                        ) +
                        " foran \(opponent)."
                    )
                }

                if includeTime,
                   let timeDelta {
                    if includeDistance {
                        englishParts.append(
                            "About " +
                            ghostGapTimePhrase(
                                abs(timeDelta),
                                norwegian: false
                            ) +
                            " ahead."
                        )
                        norwegianParts.append(
                            "Omtrent " +
                            ghostGapTimePhrase(
                                abs(timeDelta),
                                norwegian: true
                            ) +
                            " foran."
                        )
                    } else {
                        englishParts.append(
                            "You are about " +
                            ghostGapTimePhrase(
                                abs(timeDelta),
                                norwegian: false
                            ) +
                            " ahead of \(opponent)."
                        )
                        norwegianParts.append(
                            "Du er omtrent " +
                            ghostGapTimePhrase(
                                abs(timeDelta),
                                norwegian: true
                            ) +
                            " foran \(opponent)."
                        )
                    }
                }
            } else {
                if includeDistance {
                    englishParts.append(
                        "Ghost Race. You are " +
                        ghostGapDistancePhrase(
                            meters,
                            norwegian: false
                        ) +
                        " ahead."
                    )
                    norwegianParts.append(
                        "Ghost Race. Du er " +
                        ghostGapDistancePhrase(
                            meters,
                            norwegian: true
                        ) +
                        " foran."
                    )
                }

                if includeTime,
                   let timeDelta {
                    englishParts.append(
                        (includeDistance
                            ? "About "
                            : "Ghost Race. You are about ") +
                        ghostGapTimePhrase(
                            abs(timeDelta),
                            norwegian: false
                        ) +
                        " ahead."
                    )
                    norwegianParts.append(
                        (includeDistance
                            ? "Omtrent "
                            : "Ghost Race. Du er omtrent ") +
                        ghostGapTimePhrase(
                            abs(timeDelta),
                            norwegian: true
                        ) +
                        " foran."
                    )
                }
            }
        } else {
            if let opponent,
               hasPerson {
                if includeDistance {
                    englishParts.append(
                        "\(opponent) is " +
                        ghostGapDistancePhrase(
                            meters,
                            norwegian: false
                        ) +
                        " ahead."
                    )
                    norwegianParts.append(
                        "\(opponent) er " +
                        ghostGapDistancePhrase(
                            meters,
                            norwegian: true
                        ) +
                        " foran."
                    )
                }

                if includeTime,
                   let timeDelta {
                    if includeDistance {
                        englishParts.append(
                            "You are about " +
                            ghostGapTimePhrase(
                                abs(timeDelta),
                                norwegian: false
                            ) +
                            " behind."
                        )
                        norwegianParts.append(
                            "Du er omtrent " +
                            ghostGapTimePhrase(
                                abs(timeDelta),
                                norwegian: true
                            ) +
                            " bak."
                        )
                    } else {
                        englishParts.append(
                            "\(opponent) is about " +
                            ghostGapTimePhrase(
                                abs(timeDelta),
                                norwegian: false
                            ) +
                            " ahead."
                        )
                        norwegianParts.append(
                            "\(opponent) er omtrent " +
                            ghostGapTimePhrase(
                                abs(timeDelta),
                                norwegian: true
                            ) +
                            " foran."
                        )
                    }
                }
            } else {
                if includeDistance {
                    englishParts.append(
                        "Ghost Race. Your ghost is " +
                        ghostGapDistancePhrase(
                            meters,
                            norwegian: false
                        ) +
                        " ahead."
                    )
                    norwegianParts.append(
                        "Ghost Race. Ghosten er " +
                        ghostGapDistancePhrase(
                            meters,
                            norwegian: true
                        ) +
                        " foran."
                    )
                }

                if includeTime,
                   let timeDelta {
                    englishParts.append(
                        (includeDistance
                            ? "You are about "
                            : "Ghost Race. You are about ") +
                        ghostGapTimePhrase(
                            abs(timeDelta),
                            norwegian: false
                        ) +
                        " behind."
                    )
                    norwegianParts.append(
                        (includeDistance
                            ? "Du er omtrent "
                            : "Ghost Race. Du er omtrent ") +
                        ghostGapTimePhrase(
                            abs(timeDelta),
                            norwegian: true
                        ) +
                        " bak."
                    )
                }
            }
        }

        deliverPhoneGuidanceAlert(
            english:
                englishParts.joined(
                    separator: " "
                ),
            norwegian:
                norwegianParts.joined(
                    separator: " "
                ),
            delivery: delivery,
            haptic:
                distanceDelta >= 0
                    ? .success
                    : .warning,
            priority: priority,
            coachConfiguration:
                workout.audioCoachConfiguration
        )
    }

    private func ghostGapDistancePhrase(
        _ meters: Double,
        norwegian: Bool
    ) -> String {
        let value =
            max(meters, 0)

        if value >= 1_000 {
            return String(
                format: "%.1f km",
                value / 1_000
            )
        }

        let rounded =
            Int(value.rounded())
        return norwegian
            ? "\(rounded) meter"
            : "\(rounded) meters"
    }

    private func ghostGapTimePhrase(
        _ seconds: TimeInterval,
        norwegian: Bool
    ) -> String {
        let total =
            max(
                Int(seconds.rounded()),
                0
            )

        if total < 90 {
            return norwegian
                ? "\(total) sekunder"
                : "\(total) seconds"
        }

        let minutes =
            total / 60
        let remainder =
            total % 60

        if remainder == 0 {
            return norwegian
                ? "\(minutes) minutter"
                : "\(minutes) minutes"
        }

        return norwegian
            ? "\(minutes) minutter \(remainder) sekunder"
            : "\(minutes) minutes \(remainder) seconds"
    }

    private func ghostLeadSign(
        _ distanceDelta: Double
    ) -> Int {
        if abs(distanceDelta) < 8 {
            return 0
        }

        return distanceDelta > 0 ? 1 : -1
    }

    private func evaluateUpcomingTurn(
        workout: PhoneWorkout,
        location: CLLocation,
        route: [CLLocationCoordinate2D],
        index: Int,
        deviationMeters: Double,
        progressMeters: Double
    ) {
        guard let configuration = workout.routeAlertConfiguration,
              configuration.enabled,
              workout.audioCoachConfiguration?.enabled == true,
              location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= 25,
              abs(location.timestamp.timeIntervalSinceNow) <= 10,
              deviationMeters <= configuration.deviationMeters,
              let cue = ATHLTHRouteNavigationCue.nextTurn(
                  route: route, nearestIndex: index,
                  cumulativeMeters: plannedRouteCumulativeMeters,
                  progressMeters: progressMeters
              ),
              let turnIndex = cue.pointIndex,
              (25...85).contains(cue.distanceMeters),
              turnIndex > (lastSpokenRouteTurnIndex ?? -1) else { return }
        lastSpokenRouteTurnIndex = turnIndex
        let meters = Int(cue.distanceMeters.rounded())
        let isRight = cue.direction == .right
        deliverRouteAlert(
            configuration: configuration,
            english: "In \(meters) meters, the route bends \(isRight ? "right" : "left").",
            norwegian: "Om \(meters) meter svinger ruten mot \(isRight ? "høyre" : "venstre").",
            haptic: .success
        )
    }

    private func evaluateRouteAlert(
        workout: PhoneWorkout,
        deviationMeters: Double,
        horizontalAccuracy: Double,
        locationAge: TimeInterval,
        recoveryCue: ATHLTHRouteNavigationCue.Instruction?
    ) {
        guard let configuration = workout.routeAlertConfiguration,
              configuration.enabled,
              deviationMeters.isFinite, deviationMeters >= 0,
              horizontalAccuracy.isFinite,
              (0...25).contains(horizontalAccuracy),
              (0...10).contains(locationAge)
        else {
            // Do not keep an off-route timer running through bad GPS.
            offRouteStartedAt = nil
            routeOnTrackSamples = 0
            return
        }

        let now = Date()
        let isOffRoute =
            max(deviationMeters - horizontalAccuracy, 0) >
            configuration.deviationMeters

        if !isOffRoute {
            routeOnTrackSamples += 1
            if routeOnTrackSamples >= 2 { routeAlertArmed = true }
        } else {
            routeOnTrackSamples = 0
            // A course must be acquired with trusted GPS before warning
            // that a user deviated from it. This avoids spurious alerts
            // at start and during bad map-matching.
            guard routeAlertArmed else {
                offRouteStartedAt = nil
                return
            }
        }

        guard isOffRoute else {
            offRouteStartedAt = nil
            lastOffRouteAlertAt = nil

            if routeWasOff {
                routeWasOff = false

                if configuration
                    .announceBackOnRoute {
                    deliverRouteAlert(
                        configuration:
                            configuration,
                        english:
                            "Back on route.",
                        norwegian:
                            "Tilbake på ruten.",
                        haptic: .success
                    )
                }
            }

            return
        }

        if offRouteStartedAt == nil {
            offRouteStartedAt = now
        }

        guard now.timeIntervalSince(
            offRouteStartedAt ?? now
        ) >= configuration.graceSeconds
        else {
            return
        }

        if let lastOffRouteAlertAt,
           now.timeIntervalSince(
                lastOffRouteAlertAt
           ) < configuration.repeatSeconds {
            return
        }

        routeWasOff = true
        lastOffRouteAlertAt = now

        deliverRouteAlert(
            configuration: configuration,
            english: "You are \(Int(deviationMeters.rounded())) meters off route. " +
                (recoveryCue?.text(norwegian: false) ?? "Head toward the marked route."),
            norwegian: "Du er \(Int(deviationMeters.rounded())) meter utenfor ruten. " +
                (recoveryCue?.text(norwegian: true) ?? "Gå mot den markerte ruten."),
            haptic: .warning
        )
    }

    private func deliverRouteAlert(
        configuration:
            WatchRouteAlertConfiguration,
        english: String,
        norwegian: String,
        haptic:
            UINotificationFeedbackGenerator
                .FeedbackType
    ) {
        deliverPhoneGuidanceAlert(
            english: english,
            norwegian: norwegian,
            delivery:
                configuration.delivery,
            haptic: haptic,
            priority:
                .routeCritical,
            coachConfiguration:
                active?
                    .audioCoachConfiguration
        )
    }

    private func deliverPhoneGuidanceAlert(
        english: String,
        norwegian: String,
        delivery: WatchAlertDelivery,
        haptic:
            UINotificationFeedbackGenerator
                .FeedbackType,
        priority:
            ATHLTHGuidancePriority,
        coachConfiguration:
            WatchAudioCoachConfiguration?
    ) {
        let deliveryPreferences =
            ATHLTHLiveWorkoutPreferencesStore
                .load()

        let channels = ATHLTHCoachAlertChannels.resolve(
            delivery: delivery,
            voiceEnabled: deliveryPreferences.audioAlertsEnabled,
            hapticsEnabled: deliveryPreferences.hapticsEnabled,
            hapticPermittedByPriority:
                guidancePriorityGate.allowsHaptic(for: priority)
        )
        if channels.haptic {
            UINotificationFeedbackGenerator()
                .notificationOccurred(haptic)
        }

        if channels.voice {
            let phrase =
                localizedCoachPhrase(
                    english: english,
                    norwegian: norwegian,
                    configuration:
                        coachConfiguration
                )

            speak(
                phrase,
                configuration:
                    coachConfiguration,
                priority: priority
            )
        }
    }

    private func localizedCoachPhrase(
        english: String,
        norwegian: String,
        configuration:
            WatchAudioCoachConfiguration?
    ) -> String {
        switch configuration?.language {
        case .norwegian:
            return norwegian
        case .english:
            return english
        case .system, .none:
            let code =
                Locale.current.language
                    .languageCode?
                    .identifier
                    .lowercased()
            return code == "nb" ||
                code == "nn" ||
                code == "no"
                ? norwegian
                : english
        }
    }

    private func recordRunningMinuteIfDue(
        _ workout: inout PhoneWorkout,
        force: Bool = false,
        at now: Date = Date()
    ) {
        guard workout.structuredWorkoutComplete != true,
              workout.awaitingMainStart != true,
              let plan = workout.structuredRunningWorkout,
              let index = workout.structuredStepIndex,
              plan.steps.indices.contains(index) else { return }

        if plan.soloGhostStepIndex == index {
            var track = workout.ghostTrack ?? []
            ATHLTHGhostRaceReport.Sample.append(
                elapsed: workout.elapsed(at: now) - (workout.structuredStepStartElapsedTime ?? 0),
                meters: workout.distanceMeters - (workout.structuredStepStartDistanceMeters ?? 0),
                to: &track, force: force)
            workout.ghostTrack = track
        }

        let existing = (workout.recordedRunningMinutes ?? [])
            .filter { $0.stepIndex == index }
        let lastEnd = existing.last?.stepElapsedAtEndSeconds ?? 0
        let elapsedInStep = max(workout.elapsed(at: now) -
            (workout.structuredStepStartElapsedTime ?? 0), 0)
        let seconds = max(elapsedInStep - lastEnd, 0)
        guard (force && seconds >= 2) || (!force && seconds >= 60) else {
            return
        }
        let sampledDistance = existing.reduce(0.0) {
            $0 + $1.recordedDistanceMeters
        }
        let delta = max(0,
            workout.distanceMeters -
            (workout.structuredStepStartDistanceMeters ?? 0) -
            sampledDistance)
        let step = plan.steps[index]
        var timeline = workout.recordedRunningMinutes ?? []
        timeline.append(ATHLTHRecordedRunningMinute(
            stepIndex: index,
            stepElapsedAtEndSeconds: elapsedInStep,
            activeSeconds: seconds,
            recordedDistanceMeters: delta,
            watchHeartRateBPM: nil,
            targetPaceSecondsPerKilometer:
                step.targetPaceMinSecondsPerKilometer,
            targetTreadmillInclinePercent:
                step.targetTreadmillInclinePercent,
            manuallyEnteredTreadmillInclinePercent:
                workout.runEnvironment == .treadmill
                    ? workout.treadmillInclinePercent : nil
        ))
        workout.recordedRunningMinutes = timeline
    }

    /// Timing comes from the running step's active elapsed time. Counts are
    /// local, higher-priority and never queued through the network TTS path.
    private func announceTimedRecoveryCountdownIfDue(
        _ workout: PhoneWorkout, at now: Date
    ) {
        guard workout.audioCoachConfiguration?.enabled == true,
              workout.resumedAt != nil, !coachSpeechPaused,
              let configuration = workout.audioCoachConfiguration,
              let steps = workout.structuredRunningWorkout?.steps,
              let index = workout.structuredStepIndex,
              steps.indices.contains(index),
              steps[index].measure == .time,
              let duration = steps[index].durationSeconds, duration > 0 else { return }

        let scoped = ATHLTHCoachBoundaryCountdown.forRunningStep(
            steps, at: index, configuration: configuration
        )
        let phase = steps[index].phase
        let next = steps.indices.contains(index + 1) ? steps[index + 1].phase : nil
        let legacyLength: Int? = phase == "work" && next == "recovery"
            ? configuration.resolvedIntervalCountdownToRecovery
            : phase == "recovery" ? configuration.resolvedIntervalCountdownFromRecovery : nil
        guard let length = scoped?.resolvedSeconds ?? legacyLength else { return }

        let elapsed = workout.elapsed(at: now) -
            (workout.structuredStepStartElapsedTime ?? 0)
        let remaining = duration - elapsed
        let identity = "run:\(workout.id):\(index)"
        let previous = criticalCountdownKey.flatMap { key -> Int? in
            guard key.hasPrefix(identity + ":") else { return nil }
            return Int(key.split(separator: ":").last ?? "")
        }
        guard let number = ATHLTHCoachSecondCountdown.dueNumber(
            remaining: remaining, length: length, previousNumber: previous
        ) else { return }
        speakCriticalCountdownNumber(
            number, identity: identity,
            deadline: now.addingTimeInterval(remaining),
            configuration: configuration
        )
    }

    private func speakCriticalCountdownNumber(
        _ number: Int, identity: String, deadline: Date,
        configuration: WatchAudioCoachConfiguration
    ) {
        guard (1...30).contains(number), deadline > Date() else { return }
        if guidancePriorityGate.activeVoicePriority == .routeCritical { return }
        let key = "\(identity):\(number)"
        guard criticalCountdownKey != key else { return }
        criticalCountdownKey = key
        criticalCountdownEndsAt = deadline
        coachCueQueue.discardInstructions()
        // A second-accurate countdown supersedes any previous local cue;
        // stale callbacks must not create a
        // false spoken receipt or consume the next interval's voice gate.
        coachPlaybackGeneration = UUID()
        pendingLocalCoachReplay = nil
        pendingLocalCoachEvent = nil
        speechSynthesizer.stopSpeaking(at: .immediate)
        guidancePriorityGate.voiceDidFinish()
        let utterance = AVSpeechUtterance(string: String(number))
        utterance.voice = ATHLTHCoachPreferredSystemVoice.resolve(
            selectedIdentifier: configuration.voiceIdentifier,
            language: configuration.language
        )
        utterance.rate = max(configuration.resolvedSpeechRate, 0.55)
        utterance.volume = configuration.resolvedSpeechVolume
        guard activatePhoneCoachSpeech(configuration) else { return }
        speechSynthesizer.speak(utterance)
        watchLocalCoachSpeech(utterance)
    }

    private func evaluateStructuredWorkout(
        _ workout: inout PhoneWorkout,
        forceManualAdvance: Bool = false,
        at now: Date = Date()
    ) {
        guard workout.structuredWorkoutComplete != true,
              workout.awaitingMainStart != true,
              let plan =
                workout.effectiveSharedCardioPlan,
              plan.steps.indices.contains(
                workout.structuredStepIndex ?? 0
              )
        else {
            return
        }

        let step =
            plan.steps[
                workout.structuredStepIndex ?? 0
            ]

        if !forceManualAdvance,
           (step.phase == "cooldown" ||
            (step.phase == "warmup" && plan.autoStartMainAfterWarmup != true) ||
            (step.measure == .time && plan.autoAdvanceTimedSteps == false &&
             step.phase != "warmup")) {
            return
        }
        guard forceManualAdvance || ATHLTHRunningStepEngine
            .isCompleted(
                step: step,
                elapsedTime:
                    workout.elapsed(at: now),
                distanceMeters:
                    workout.distanceMeters,
                stepStartElapsedTime:
                    workout
                        .structuredStepStartElapsedTime ??
                    0,
                stepStartDistanceMeters:
                    workout
                        .structuredStepStartDistanceMeters ??
                    0
            )
        else {
            return
        }

        let finishedIndex = workout.structuredStepIndex ?? 0
        guard let stageDecision = ATHLTHWorkoutStagePolicy.afterStage(
            at: finishedIndex, totalStages: plan.steps.count
        ) else { return }
        if case .advance = stageDecision {
            // The original iPhone recorder keeps its identity while the
            // shared lifecycle authorizes entering the next prescribed stage.
            guard ATHLTHUniversalWorkoutLifecycle.nextPhase(
                for: .advance, workoutID: workout.id,
                expectedWorkoutID: workout.id, source: .phoneRunWalk,
                recordingOwner: .iPhone, phase: .work,
                stageIndex: finishedIndex, stageCount: plan.steps.count
            ) != nil else { return }
        }
        // Credit scheduled time boundaries exactly, not the timer's
        // scheduling latency; the following phase receives the overshoot.
        let endElapsed: TimeInterval = {
            if !forceManualAdvance, step.measure == .time,
               let target = step.durationSeconds, target > 0 {
                return (workout.structuredStepStartElapsedTime ?? 0) + target
            }
            return workout.elapsed(at: now)
        }()
        recordRunningMinuteIfDue(&workout, force: true, at: now)
        let activeSeconds = max(0, endElapsed -
            (workout.structuredStepStartElapsedTime ?? 0))
        let segmentMeters = workout.distanceMeters -
            (workout.structuredStepStartDistanceMeters ?? 0)
        if segmentMeters >= 0 {
            var recorded = workout.recordedRunningSteps ?? []
            // Each transition is recorded at most once; an interrupted
            // or retried session must not duplicate a result.
            if !recorded.contains(where: { $0.index == finishedIndex }) {
                recorded.append(ATHLTHRecordedRunningStep(
                    index: finishedIndex,
                    title: step.title,
                    phase: step.phase,
                    activeSeconds: activeSeconds,
                    distanceMeters: segmentMeters,
                    isUserReported: workout.runEnvironment == .treadmill,
                    targetPaceSecondsPerKilometer:
                        step.targetPaceMinSecondsPerKilometer,
                    targetDurationSeconds: step.durationSeconds,
                    targetHeartRateZone: step.targetHeartRateZone,
                    targetTreadmillInclinePercent:
                        step.targetTreadmillInclinePercent,
                    climb: step.climb,
                    ascentMeters: workout.climbByStep?[finishedIndex]?.ascentMeters,
                    uphillMeters: workout.climbByStep?[finishedIndex]?.uphillMeters
                ))
                workout.recordedRunningSteps = recorded
            }
        }

        let onlyNumbersAtBoundary = step.measure == .time &&
            ATHLTHCoachBoundaryCountdown.forRunningStep(
                plan.steps, at: finishedIndex,
                configuration: workout.audioCoachConfiguration ?? .disabled
            )?.after == .numbersOnly
        if workout.audioCoachConfiguration?.enabled == true,
           !onlyNumbersAtBoundary,
           let report = ATHLTHRunningCoachReport.make(
               steps: plan.steps, finishedIndex: finishedIndex,
               recorded: workout.recordedRunningSteps ?? [], now: now
           ) {
            let norwegian = localizedCoachPhrase(
                english: "en", norwegian: "no",
                configuration: workout.audioCoachConfiguration
            ) == "no"
            speak(report.text(norwegian: norwegian), configuration: workout.audioCoachConfiguration,
                  priority: .structuredStep, event: report.event)
        }

        guard case .advance(let nextIndex) = stageDecision else {
            // Finishing the last interval ends the prescription, never the
            // enclosing run. This is not a second recorded workout.
            workout.structuredWorkoutComplete = true
            UINotificationFeedbackGenerator()
                .notificationOccurred(.success)
            if plan.soloGhostStepIndex == finishedIndex, let pace = step.ghostPaceSecondsPerKilometer,
               let finished = workout.recordedRunningSteps?.first(where: { $0.index == finishedIndex }),
               let result = ATHLTHSoloGhostComparison.result(
                   elapsed: finished.activeSeconds, meters: finished.distanceMeters, pace: pace,
                   targetMeters: step.distanceMeters, targetSeconds: step.durationSeconds, plan: step.ghostPacePlan) {
                let norwegian = localizedCoachPhrase(
                    english: "en", norwegian: "no", configuration: workout.audioCoachConfiguration) == "no"
                if workout.audioCoachConfiguration?.enabled == true,
                   workout.audioCoachConfiguration?.ghostUpdatesEnabled != false,
                   let phrase = ATHLTHSoloGhostComparison.finishPhrase(result, norwegian: norwegian) {
                    speak(phrase, configuration: workout.audioCoachConfiguration, priority: .structuredStep)
                }
                return
            }
            let scoped = step.measure == .time
                ? ATHLTHCoachBoundaryCountdown.forRunningStep(
                    plan.steps, at: finishedIndex,
                    configuration: workout.audioCoachConfiguration ?? .disabled
                  ) : nil
            if workout.audioCoachConfiguration?.enabled == true,
               scoped?.after != .numbersOnly {
                let norwegian = localizedCoachPhrase(
                    english: "en", norwegian: "no",
                    configuration: workout.audioCoachConfiguration ?? .disabled
                ) == "no"
                let text = scoped?.after == .shortAlert
                    ? ATHLTHCoachBoundaryCountdown.shortMessage(
                        for: scoped!, norwegian: norwegian
                      )
                    : localizedCoachPhrase(
                        english: "Structured workout complete. Continue easy or finish when ready.",
                        norwegian: "Den planlagte økten er fullført. Fortsett rolig eller avslutt når du er klar.",
                        configuration: workout.audioCoachConfiguration ?? .disabled
                      )
                speak(text, configuration: workout.audioCoachConfiguration,
                      priority: .structuredStep)
            }
            return
        }

        workout.structuredStepIndex =
            nextIndex
        // For route warm-up, the runner's manual tap IS the start-main
        // action. Keep the old two-step confirmation for library workouts.
        // Explicit Next means start the next phase immediately. Never force
        // a second "Start main" tap after the runner skipped warm-up.
        workout.awaitingMainStart = step.phase == "warmup" &&
            plan.autoStartMainAfterWarmup != true &&
            !forceManualAdvance
        if step.phase == "warmup",
           plan.deferRouteUntilMain == true {
            workout.routeLegDistanceOffsetMeters = workout.distanceMeters
        }
        workout.structuredStepStartElapsedTime = endElapsed
        workout.structuredStepStartDistanceMeters =
            workout.distanceMeters
        if workout.runEnvironment == .treadmill,
           let targetPace = plan.steps[nextIndex].targetPaceMinSecondsPerKilometer,
           let speed = ATHLTHTreadmillSpeedPolicy.kilometersPerHour(
               forPace: targetPace
           ) {
            // At an interval boundary the new prescribed belt speed becomes
            // active. Manual changes remain effective until another boundary.
            workout.setTreadmillSpeed(speed, at: now)
        }

        UINotificationFeedbackGenerator()
            .notificationOccurred(.success)

        if workout.awaitingMainStart == true {
            if workout.audioCoachConfiguration?.enabled == true {
                speak(
                    localizedCoachPhrase(
                        english: "Warm-up complete. Start the main section when ready.",
                        norwegian: "Oppvarming avsluttet. Start hoveddelen når du er klar.",
                        configuration: workout.audioCoachConfiguration ?? .disabled
                    ),
                    configuration: workout.audioCoachConfiguration,
                    priority: .structuredStep
                )
            }
            return
        }
        // The running engine owns all boundaries, including active recovery.
        // Spotify is strictly best effort and never controls the workout clock.
        NotificationCenter.default.post(
            name: Notification.Name("athlth.spotifyWorkoutStepBegan"),
            object: nil,
            userInfo: ["workoutID": workout.id, "stepIndex": nextIndex]
        )
        if ATHLTHSpotifyIntervalCuePolicy.isEffort(plan.steps[nextIndex].phase) {
            NotificationCenter.default.post(
                name: Notification.Name("athlth.spotifyRunEffortBegan"),
                object: nil,
                userInfo: [
                    "workoutID": workout.id,
                    "stepIndex": nextIndex,
                    "effortOrdinal": plan.steps.prefix(nextIndex).filter {
                        ATHLTHSpotifyIntervalCuePolicy.isEffort($0.phase)
                    }.count,
                    "targetDurationSeconds":
                        plan.steps[nextIndex].durationSeconds ?? 0,
                    "intensityText":
                        plan.steps[nextIndex].intensityText ?? ""
                ]
            )
        }
        let scoped = step.measure == .time
            ? ATHLTHCoachBoundaryCountdown.forRunningStep(
                plan.steps, at: finishedIndex,
                configuration: workout.audioCoachConfiguration ?? .disabled
              ) : nil
        let recoveryAction = scoped?.after ?? ATHLTHCoachRecoveryBoundary.afterAction(
            finishedPhase: step.phase,
            nextPhase: plan.steps[nextIndex].phase,
            configuration: workout.audioCoachConfiguration ?? .disabled
        )
        if recoveryAction == .numbersOnly { return }
        if recoveryAction == .shortAlert {
            // Let number "1" finish before the short phase announcement.
            let sessionID = workout.id
            let audioConfiguration = workout.audioCoachConfiguration
            let boundary = coachCueQueue.boundary(step: nextIndex)
            Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(650)) }
                catch { return }
                guard let self, self.active?.id == sessionID,
                      self.coachCueQueue.permits(boundary, currentStep: self.currentCoachRunningStepIndex)
                else { return }
                let norwegian = self.localizedCoachPhrase(
                    english: "en", norwegian: "no",
                    configuration: audioConfiguration
                ) == "no"
                self.speak(
                    scoped.map {
                        ATHLTHCoachBoundaryCountdown.shortMessage(
                            for: $0, norwegian: norwegian
                        )
                    } ?? ATHLTHCoachRecoveryBoundary.shortMessage(
                        finishedPhase: step.phase, norwegian: norwegian
                    ),
                    configuration: audioConfiguration,
                    priority: .structuredStep, event: boundary.event
                )
            }
            return
        }
        if workout
            .audioCoachConfiguration?
            .announceCurrentWorkoutStep == true ||
            recoveryAction == .nextStep {
            let next = plan.steps[nextIndex]
            let norwegian = localizedCoachPhrase(
                english: "en",
                norwegian: "no",
                configuration: workout.audioCoachConfiguration ?? .disabled
            ) == "no"
            speak(
                ATHLTHIntervalCoachCue.appendToStepAnnouncement(
                    ATHLTHCoachStructuredStepSpeech.phrase(
                        for: next,
                        position: .next,
                        norwegian: norwegian
                    ),
                    step: next,
                    norwegian: norwegian
                ),
                configuration:
                    workout.audioCoachConfiguration,
                priority: .structuredStep,
                event: ATHLTHCoachEvent(
                    kind: .runningStep,
                    key: "\(nextIndex)-next",
                    priority: .structuredStep,
                    validFor: 15, runningStepIndex: nextIndex
                )
            )
        }
    }

    private func announceStructuredStepIfNeeded(
        prefix: String
    ) {
        guard let workout = active,
              workout
                .audioCoachConfiguration?
                .enabled == true,
              workout
                .audioCoachConfiguration?
                .announceCurrentWorkoutStep == true,
              let plan =
                workout.structuredRunningWorkout,
              plan.steps.indices.contains(
                workout.structuredStepIndex ?? 0
              )
        else {
            return
        }

        let position: ATHLTHCoachStructuredStepSpeech.Position
        switch prefix {
        case "Starting": position = .starting
        case "Next": position = .next
        default: position = .current
        }
        let norwegian = localizedCoachPhrase(
            english: "en",
            norwegian: "no",
            configuration: workout.audioCoachConfiguration ?? .disabled
        ) == "no"
        speak(
            ATHLTHIntervalCoachCue.appendToStepAnnouncement(
                ATHLTHCoachStructuredStepSpeech.phrase(
                    for: plan.steps[workout.structuredStepIndex ?? 0],
                    position: position,
                    norwegian: norwegian
                ),
                step: plan.steps[workout.structuredStepIndex ?? 0],
                norwegian: norwegian
            ),
            configuration:
                workout.audioCoachConfiguration,
            priority: .structuredStep,
            event: ATHLTHCoachEvent(
                kind: .runningStep,
                key: "\(workout.structuredStepIndex ?? 0)-\(prefix)",
                priority: .structuredStep,
                validFor: 15, runningStepIndex: workout.structuredStepIndex ?? 0
            )
        )
    }

    private func announceFuelIfDue(
        _ workout: PhoneWorkout,
        configuration: WatchAudioCoachConfiguration
    ) {
        guard !coachSpeechPaused,
              workout.resumedAt != nil,
              let next = nextFuelAnnouncementSeconds
        else { return }

        let elapsed = workout.elapsed(at: Date())
        guard elapsed >= next else { return }
        nextFuelAnnouncementSeconds = ATHLTHFuelVoicePrompt.nextDue(
            after: elapsed,
            config: configuration
        )

        // No stale voice prompts after pause, backgrounding or reconnect.
        guard ATHLTHFuelVoicePrompt.isFreshDue(
            elapsed: elapsed,
            scheduled: next
        ),
        let phrase = ATHLTHFuelVoicePrompt.phrase(
            config: configuration
        ) else { return }

        speak(
            phrase,
            configuration: configuration,
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone,
                key: "fuel:\(Int(next))",
                priority: .routineCoach,
                validFor: 12
            )
        )
    }

    /// Workout-relative voice cues for the current scheduled interval. The
    /// one-second structured tick drives this; there is no independent clock.
    private func announceStructuredIntervalCues(
        _ workout: PhoneWorkout,
        elapsed: TimeInterval
    ) {
        guard let audio = workout.audioCoachConfiguration,
              audio.enabled,
              workout.awaitingMainStart != true,
              workout.structuredWorkoutComplete != true,
              let plan = workout.structuredRunningWorkout,
              let index = workout.structuredStepIndex,
              plan.steps.indices.contains(index) else { return }

        let step = plan.steps[index]
        guard step.measure == .time,
              let length = step.durationSeconds,
              length > 0 else { return }
        let passed = max(0, elapsed -
            (workout.structuredStepStartElapsedTime ?? 0))
        let remaining = max(0, length - passed)
        let norwegian = localizedCoachPhrase(
            english: "en", norwegian: "no", configuration: audio
        ) == "no"

        if let motivation = ATHLTHIntervalCoachCue.motivation(
            step.intervalMotivation, phase: step.phase,
            elapsed: passed, remaining: remaining, norwegian: norwegian
        ) {
            speak(motivation.text, configuration: audio, priority: .structuredStep,
                  event: ATHLTHCoachEvent(
                    kind: .runningStep, key: "motivation:\(index):\(motivation.key)",
                    priority: .structuredStep, validFor: 2, runningStepIndex: index
                  ))
            return
        }

        if let warning = plan.intervalCoachCountdownSeconds,
           step.intervalMotivation?.finalSeconds.map(Double.init) != warning,
           warning >= 5, warning < length,
           remaining > 0, remaining <= warning,
           remaining > warning - 1.5 {
            speak(
                norwegian
                    ? "\(Int(ceil(remaining))) sekunder igjen av \(step.title)"
                    : "\(Int(ceil(remaining))) seconds left in \(step.title)",
                configuration: audio,
                priority: .structuredStep,
                event: ATHLTHCoachEvent(
                    kind: .runningStep,
                    key: "phone-interval-warning:\(workout.id):\(index)",
                    priority: .structuredStep,
                    validFor: 2, runningStepIndex: index
                )
            )
            return
        }

        guard let cadence = plan.intervalCoachCueEverySeconds,
              cadence.isFinite, cadence >= 15,
              passed >= cadence, remaining > 2 else { return }
        let slot = Int(floor(passed / cadence))
        guard slot > 0,
              passed - Double(slot) * cadence < 1.5 else { return }
        speak(
            norwegian
                ? "\(Int(ceil(remaining))) sekunder igjen av \(step.title)"
                : "\(Int(ceil(remaining))) seconds left in \(step.title)",
            configuration: audio,
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone,
                key: "phone-interval-progress:\(workout.id):\(index):\(slot)",
                priority: .routineCoach,
                validFor: 8
            )
        )
    }

    /// Yes and no questions answered with the head. See ATHLTH Motion.
    private func evaluateMotionQuestions(
        _ workout: PhoneWorkout, configuration: WatchAudioCoachConfiguration
    ) {
        guard let owner = accountID, !coachSpeechPaused, workout.resumedAt != nil,
              workout.structuredWorkoutComplete != true else { return }
        let elapsed = workout.elapsed(at: Date())
        let share = workout.routeProgressPercent.map { $0 / 100 } ??
            workout.structuredRunningWorkout?.finishedShare(
                distanceMeters: workout.distanceMeters, elapsedSeconds: elapsed,
                stepIndex: workout.structuredStepIndex ?? 0)
        let id = workout.id
        motionQuestions.update(
            workoutID: id.uuidString, owner: owner, workoutQuestions: configuration.coachQuestions,
            progress: .init(distanceMeters: workout.distanceMeters, elapsedSeconds: elapsed, fraction: share),
            host: .init(
                isQuiet: { [weak self] in
                    guard let self else { return false }
                    return !self.speechSynthesizer.isSpeaking && self.localSpeechWatchdog == nil &&
                        (self.criticalCountdownEndsAt.map { Date() >= $0 } ?? true)
                },
                mayAsk: { [weak self] in
                    guard let self, let current = self.active, current.id == id else { return false }
                    return current.resumedAt != nil && !self.coachSpeechPaused &&
                        current.audioCoachConfiguration?.enabled == true
                },
                say: { [weak self] english, norwegian in
                    guard let self, let settings = self.active?.audioCoachConfiguration else { return }
                    self.speak(self.localizedCoachPhrase(english: english, norwegian: norwegian,
                                                         configuration: settings),
                               configuration: settings, priority: .structuredStep, rememberForReplay: false)
                },
                readStatus: { [weak self] in self?.announceCoachStatusNow() },
                beQuiet: { [weak self] in self?.setCoachSpeechPaused(true) }
            )
        )
    }

    private func evaluateCoachAnnouncements(
        _ workout: PhoneWorkout
    ) {
        guard let configuration =
                workout.audioCoachConfiguration,
              configuration.enabled
        else {
            return
        }
        // After the other messages of this moment.
        defer { evaluateMotionQuestions(workout, configuration: configuration) }

        if workout.structuredRunningWorkout?.soloGhostRace == true,
           configuration.ghostUpdatesEnabled != false,
           workout.structuredWorkoutComplete != true,
           workout.awaitingMainStart != true,
           workout.resumedAt != nil,
           let raceIndex = workout.structuredRunningWorkout?.soloGhostStepIndex,
           (workout.structuredStepIndex ?? 0) == raceIndex,
           let step = workout.structuredRunningWorkout?.steps[raceIndex],
           let pace = step.ghostPaceSecondsPerKilometer,
           let cue = soloGhostCueTracker.evaluate(
               stepID: step.id,
               elapsed: max(0, workout.elapsed(at: Date()) - (workout.structuredStepStartElapsedTime ?? 0)),
               meters: max(0, workout.distanceMeters - (workout.structuredStepStartDistanceMeters ?? 0)),
               pace: pace, targetMeters: step.distanceMeters, targetSeconds: step.durationSeconds,
               norwegian: localizedCoachPhrase(english: "en", norwegian: "no", configuration: configuration) == "no",
               plan: step.ghostPacePlan,
               announcesLeadChanges: configuration.ghostAnnouncesLeadChanges != false,
               announcesFinalStretch: configuration.ghostAnnouncesFinalStretch != false,
               announcesStart: raceIndex > 0) {
            if let tookLead = cue.tookLead {
                UINotificationFeedbackGenerator().notificationOccurred(tookLead ? .success : .warning)
            }
            speak(cue.text, configuration: configuration, priority: .routineCoach,
                  event: ATHLTHCoachEvent(kind: .ghostUpdate, key: cue.key, priority: .routineCoach, validFor: 10))
        } else if workout.resumedAt == nil {
            soloGhostCueTracker.invalidatePending()
        }

        announceFuelIfDue(workout, configuration: configuration)
        evaluatePhoneAdaptiveCoach(workout, configuration: configuration)
        let customDue = evaluateCustomAudioCoachRules(workout, configuration: configuration)
        let customMetrics = Set(customDue.flatMap(\.metrics))

        var shouldAnnounce = false
        var milestoneKeys: [String] = []

        if let interval =
                configuration.distanceIntervalMeters,
           interval > 0,
           let next =
                nextDistanceAnnouncementMeters,
           workout.distanceMeters >= next {
            milestoneKeys.append("d\(Int(next.rounded()))")
            repeat {
                nextDistanceAnnouncementMeters =
                    (
                        nextDistanceAnnouncementMeters ??
                        next
                    ) + interval
            } while workout.distanceMeters >=
                (
                    nextDistanceAnnouncementMeters ??
                    .greatestFiniteMagnitude
                )
            shouldAnnounce = true
        }

        let elapsed =
            workout.elapsed(at: Date())

        if let interval =
                configuration.timeIntervalSeconds,
           interval > 0,
           let next =
                nextTimeAnnouncementSeconds,
           elapsed >= next {
            milestoneKeys.append("t\(Int(next.rounded()))")
            repeat {
                nextTimeAnnouncementSeconds =
                    (
                        nextTimeAnnouncementSeconds ??
                        next
                    ) + interval
            } while elapsed >=
                (
                    nextTimeAnnouncementSeconds ??
                    .greatestFiniteMagnitude
                )
            shouldAnnounce = true
        }

        guard shouldAnnounce || !customDue.isEmpty else { return }

        let activeStep: WatchRunningWorkoutStep? = {
            guard workout.structuredWorkoutComplete != true,
                  let plan = workout.structuredRunningWorkout,
                  plan.steps.indices.contains(workout.structuredStepIndex ?? 0)
            else { return nil }
            return plan.steps[workout.structuredStepIndex ?? 0]
        }()
        let standardAllowed = shouldAnnounce && ATHLTHCoachRoutineContextPolicy.shouldSpeakMilestone(
            step: activeStep,
            elapsedInStep: workout.elapsed(at: Date()) -
                (workout.structuredStepStartElapsedTime ?? 0),
            distanceInStepMeters: workout.distanceMeters -
                (workout.structuredStepStartDistanceMeters ?? 0)
        )

        var parts = customDue.map(\.text)
        let norwegian =
            localizedCoachPhrase(
                english: "en",
                norwegian: "no",
                configuration: configuration
            ) == "no"

        if standardAllowed,
           configuration.ghostUpdatesEnabled != false,
           let ghost = soloGhostLiveState(),
           let phrase = ATHLTHSoloGhostComparison.coachPhrase(
               gapSeconds: ghost.gapSeconds, norwegian: norwegian) {
            parts.append(phrase)
        }

        if standardAllowed, configuration.announceDistance, !customMetrics.contains(.distance) {
            parts.append(
                String(
                    format:
                        norwegian ? "%.1f kilometer" : "%.1f kilometers",
                    workout.distanceMeters /
                        1_000
                )
            )
        }

        if standardAllowed, configuration.announceElapsedTime, !customMetrics.contains(.elapsedTime) {
            parts.append(
                durationPhrase(elapsed, norwegian: norwegian)
            )
        }

        if standardAllowed, configuration.announceAveragePace,
           !customMetrics.contains(.averagePace),
           workout.distanceMeters >= 100 {
            let pace =
                elapsed /
                (
                    workout.distanceMeters /
                    1_000
                )
            parts.append(
                (norwegian ? "Gjennomsnittstempo " : "Average pace ") +
                    pacePhrase(pace, norwegian: norwegian)
            )
        }

        if standardAllowed, configuration.announceRemainingRouteDistance,
           !customMetrics.contains(.routeRemainingDistance),
           let remaining =
                workout.routeRemainingMeters {
            parts.append(
                remaining < 1_000
                    ? (norwegian
                        ? "\(Int(remaining.rounded())) meter igjen"
                        : "\(Int(remaining.rounded())) meters remaining")
                    : String(
                        format:
                            norwegian
                                ? "%.1f kilometer igjen"
                                : "%.1f kilometers remaining",
                        remaining / 1_000
                    )
            )
        }

        if standardAllowed, configuration.announceEstimatedRemainingRouteTime,
           !customMetrics.contains(.estimatedRouteTime),
           let remaining =
                workout.routeRemainingMeters,
           ATHLTHCoachSensorFreshness.validPace(
               workout.currentPaceSecondsPerKilometer,
               sampledAt: coachPaceSampleAt
           ),
           let pace =
                workout
                    .currentPaceSecondsPerKilometer {
            parts.append(
                (norwegian
                    ? "Omtrent \(durationPhrase((remaining / 1_000) * pace, norwegian: true)) igjen"
                    : "About \(durationPhrase((remaining / 1_000) * pace)) remaining")
            )
        }

        if standardAllowed, configuration.announceClockTime, !customMetrics.contains(.clockTime) {
            parts.append(
                Date().formatted(
                    date: .omitted,
                    time: .shortened
                )
            )
        }

        if standardAllowed, let activeStep,
           let remaining = ATHLTHCoachStructuredStepSpeech.remainingSummary(
                for: activeStep,
                elapsedInStep: elapsed -
                    (workout.structuredStepStartElapsedTime ?? 0),
                distanceInStepMeters: workout.distanceMeters -
                    (workout.structuredStepStartDistanceMeters ?? 0),
                announceTime: configuration.announceRemainingStepTime && !customMetrics.contains(.stepRemainingTime),
                announceDistance: configuration.announceRemainingStepDistance,
                norwegian: norwegian
           ) {
            parts.append(remaining)
        }

        guard !parts.isEmpty else {
            return
        }

        if standardAllowed, let feedback = ATHLTHCoachGoalEncouragement.phrase(
            style: configuration.speechStyle ?? .balanced,
            step: activeStep,
            paceSecondsPerKilometer: workout.currentPaceSecondsPerKilometer,
            paceSampleAt: coachPaceSampleAt,
            elapsedInStep: elapsed -
                (workout.structuredStepStartElapsedTime ?? 0),
            lastSpokenAt: lastGoalEncouragementAt,
            norwegian: norwegian
        ) {
            parts.append(feedback)
            lastGoalEncouragementAt = Date()
        }

        speak(
            parts.joined(
                separator: ". "
            ),
            configuration: configuration,
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone,
                key: ATHLTHAudioCoachRuleDelivery.stableDeliveryKey(
                    standardMilestones: milestoneKeys, customAnnouncements: customDue
                ),
                priority: .routineCoach,
                validFor: 10,
                preferred: customDue.contains { $0.highPriority } ||
                    (!milestoneKeys.isEmpty && configuration.hasHighPriorityReadout)
            )
        )
    }

    /// Said now or not at all: the next GPS fix tries again only while the
    /// place is still beside the athlete, so it is never read out late.
    private func announcePassedPlace(_ workout: PhoneWorkout) {
        guard let configuration = workout.audioCoachConfiguration, configuration.enabled,
              configuration.smartPrompts?.announcePassedPlaces == true,
              !coachSpeechPaused, workout.resumedAt != nil,
              let location = lastLocation else { return }
        if passedPlaceWorkoutID != workout.id {
            passedPlaceWorkoutID = workout.id
            passedPlaceTracker = ATHLTHPassedPlaceTracker()
            passedPlaceProvider.reset()
        }
        let norwegian = localizedCoachPhrase(
            english: "en", norwegian: "no", configuration: configuration
        ) == "no"
        passedPlaceProvider.refresh(around: location, norwegian: norwegian)

        let preferred = configuration.smartPrompts?.passedPlacesHighPriority == true
        guard !speechSynthesizer.isSpeaking, pendingLocalCoachReplay == nil,
              criticalCountdownEndsAt.map({ Date() >= $0 }) ?? true,
              preferred || (coachCueQueue.heldRoutine.isEmpty &&
                            guidancePriorityGate.allowsRoutine(isSpeaking: false) &&
                            !readoutIsImminent(workout, configuration: configuration))
        else { return }
        guard let found = passedPlaceTracker.candidate(
            among: passedPlaceProvider.places,
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
            courseDegrees: location.course, speedMetersPerSecond: location.speed,
            accuracyMeters: location.horizontalAccuracy,
            amount: configuration.smartPrompts?.resolvedPassedPlacesAmount ?? .all
        ) else { return }
        speak(
            found.side.phrase(name: found.place.name, norwegian: norwegian,
                              farSight: found.place.isFarSight),
            configuration: configuration, priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone, key: "passed-place:\(found.place.id)",
                priority: .routineCoach, validFor: 5, preferred: preferred
            ),
            rememberForReplay: false
        )
        if speechSynthesizer.isSpeaking { passedPlaceTracker.markMentioned(found.place) }
    }

    /// Leaves room for a distance or time readout that is just about due.
    private func readoutIsImminent(
        _ workout: PhoneWorkout, configuration: WatchAudioCoachConfiguration
    ) -> Bool {
        if configuration.distanceIntervalMeters != nil,
           let next = nextDistanceAnnouncementMeters, next - workout.distanceMeters < 25 {
            return true
        }
        if configuration.timeIntervalSeconds != nil,
           let next = nextTimeAnnouncementSeconds, next - workout.elapsed(at: Date()) < 7 {
            return true
        }
        return false
    }

    private func evaluatePhoneAdaptiveCoach(
        _ workout: PhoneWorkout, configuration: WatchAudioCoachConfiguration
    ) {
        guard configuration.enabled, !coachSpeechPaused, workout.resumedAt != nil,
              !workout.walking, workout.structuredWorkoutComplete != true,
              workout.awaitingMainStart != true,
              let settings = configuration.smartPrompts else { return }
        let now = Date()
        if phoneAdaptiveWorkoutID != workout.id ||
            phoneAdaptiveLastSample.map({ now.timeIntervalSince($0) > 8 }) == true {
            phoneAdaptiveCoach.reset()
            phoneAdaptiveWorkoutID = workout.id
        }
        if let last = phoneAdaptiveLastSample, now.timeIntervalSince(last) < 0.85,
           phoneAdaptiveWorkoutID == workout.id { return }
        phoneAdaptiveLastSample = now
        let index = workout.structuredStepIndex
        let step = index.flatMap { index in
            workout.structuredRunningWorkout?.steps.indices.contains(index) == true
                ? workout.structuredRunningWorkout?.steps[index] : nil
        }
        let elapsed = workout.elapsed(at: now)
        let remaining = step?.durationSeconds.map {
            max(0, $0 - max(0, elapsed - (workout.structuredStepStartElapsedTime ?? 0)))
        }
        // GPS pace only; entered treadmill values are not sensor measurements.
        let pace = workout.runEnvironment == .outdoor &&
            ATHLTHCoachSensorFreshness.validPace(
                workout.currentPaceSecondsPerKilometer, sampledAt: coachPaceSampleAt
            ) ? workout.currentPaceSecondsPerKilometer : nil
        let norwegian = localizedCoachPhrase(english: "en", norwegian: "no", configuration: configuration) == "no"
        if let phrase = phoneAdaptiveCoach.nextCue(
            settings: settings, elapsed: elapsed, measuredPaceSecondsPerKilometer: pace,
            targetSlowestPaceSecondsPerKilometer: step?.targetPaceMaxSecondsPerKilometer ??
                step?.targetPaceMinSecondsPerKilometer,
            measuredHeartRateBPM: freshWorkoutHeartRate(at: now), targetHeartRateMinimumBPM: nil,
            stepIndex: index, stepPhase: step?.phase, stepRemainingSeconds: remaining,
            reliableNotClimbing: false, norwegian: norwegian
        ) {
            speak(phrase, configuration: configuration, priority: .routineCoach,
                  event: ATHLTHCoachEvent(kind: .routineMilestone,
                    key: "phone-adaptive:\(Int(elapsed))", priority: .routineCoach,
                    validFor: 8, runningStepIndex: index))
        }
    }

    private func evaluateCustomAudioCoachRules(
        _ workout: PhoneWorkout,
        configuration: WatchAudioCoachConfiguration
    ) -> [ATHLTHAudioCoachDueAnnouncement] {
        let elapsed = workout.elapsed(at: Date())
        let freshPace = ATHLTHCoachSensorFreshness.validPace(
            workout.currentPaceSecondsPerKilometer,
            sampledAt: coachPaceSampleAt
        ) ? workout.currentPaceSecondsPerKilometer : nil
        let norwegian = localizedCoachPhrase(
            english: "en",
            norwegian: "no",
            configuration: configuration
        ) == "no"
        let rules = configuration.activeCustomRules
        let sport = workout.walking ? "walking" : "running"
        coachCadenceSensor.setEnabled(configuration.enabled && workout.resumedAt != nil && !coachSpeechPaused && rules.contains { rule in
            rule.trigger.isCadenceCondition && (rule.activityFilter ?? .all).matches(sport: sport, context: .init(isEffort: workout.structuredRunningWorkout != nil))
        })
        var context = ATHLTHCoachReadoutContext.make(
            plan: ATHLTHCoachReadoutContext.needsSegmentData(rules) ? workout.structuredRunningWorkout : nil,
            index: currentCoachRunningStepIndex,
            elapsed: elapsed - (workout.structuredStepStartElapsedTime ?? 0),
            distance: workout.distanceMeters - (workout.structuredStepStartDistanceMeters ?? 0),
            recorded: workout.recordedRunningSteps ?? [],
            routeRemainingMeters: workout.routeRemainingMeters
        )
        if rules.contains(where: { $0.selectedMetrics.contains(.averageHeartRate) }),
           #available(iOS 26.0, *), let capture = nativeCapture, capture.workoutID == workout.id {
            context.averageHeartRateBPM = capture.summary().averageHeartRate
        }
        coachCadenceSensor.apply(to: &context)
        context.ghostTimeDifferenceSeconds = workout.ghostTimeDeltaSeconds
        context.ghostDistanceDifferenceMeters = workout.ghostDistanceDeltaMeters
        context.overallPaceSecondsPerKilometer =
            workout.runEnvironment == .outdoor && workout.distanceMeters >= 1_000
            ? ATHLTHRunningPace.average(
                elapsedSeconds: elapsed, distanceMeters: workout.distanceMeters
            ) : nil
        // Phone outdoor routes use GPS-measured distance. An entered treadmill
        // speed is an estimate and MUST NOT be represented as measured pace.
        if workout.runEnvironment == .outdoor && workout.resumedAt != nil {
            audioCoachRollingKilometer.record(
                distanceMeters: workout.distanceMeters, activeSeconds: elapsed
            )
            context.lastKilometerPaceSecondsPerKilometer =
                audioCoachRollingKilometer.paceSecondsPerKilometer
        }
        if let plan = workout.structuredRunningWorkout,
           let stepIndex = workout.structuredStepIndex,
           plan.steps.indices.contains(stepIndex) {
            context.plannedHeartRateZone = plan.steps[stepIndex].targetHeartRateZone
            context.targetPaceSecondsPerKilometer =
                plan.steps[stepIndex].targetPaceMinSecondsPerKilometer ??
                plan.steps[stepIndex].targetPaceMaxSecondsPerKilometer
            context.targetSlowestPaceSecondsPerKilometer =
                plan.steps[stepIndex].targetPaceMaxSecondsPerKilometer ??
                plan.steps[stepIndex].targetPaceMinSecondsPerKilometer
        }
        return ATHLTHAudioCoachRuleDelivery.dueAnnouncements(
            rules: rules,
            distanceMeters: workout.distanceMeters,
            elapsedSeconds: elapsed,
            paceSecondsPerKilometer: freshPace,
            heartRateBPM: freshWorkoutHeartRate(),
            norwegian: norwegian,
            maximumHeartRateBPM: configuration.smartPrompts?.maximumHeartRateBPM,
            context: context,
            sport: sport,
            lastSlots: &customAudioCoachLastSlots
        )
    }

    /// Completion uses a bounded, offline Apple voice, separate from live cues.
    private func speakFinishedWorkoutRecap(
        _ phrase: String,
        configuration: WatchAudioCoachConfiguration
    ) {
        ATHLTHCompletionRecapSpeaker.shared.speak(phrase, configuration: configuration)
    }

    private func speak(
        _ phrase: String,
        configuration:
            WatchAudioCoachConfiguration?,
        priority:
            ATHLTHGuidancePriority =
                .routineCoach,
        event: ATHLTHCoachEvent? = nil,
        rememberForReplay: Bool = true
    ) {
        if let criticalCountdownEndsAt, Date() < criticalCountdownEndsAt,
           priority < .targetCritical {
            holdRoutineCoachCue(phrase, priority: priority, event: event, remember: rememberForReplay)
            return
        }
        guard !phrase.isEmpty,
              ATHLTHCoachVoicePausePolicy.allowsSpeech(
                  coachEnabled:
                      active?.audioCoachConfiguration?.enabled == true,
                  speechPaused: coachSpeechPaused,
                  priority: priority
              )
        else {
            return
        }
        if let event,
           !coachEventLedger.canDeliver(event) {
            return
        }

        let configuration =
            configuration ??
            .disabled
        let decision =
            guidancePriorityGate
                .voiceDecision(
                    for: priority,
                    isSpeaking:
                        speechSynthesizer.isSpeaking,
                    quietPeriodSeconds:
                        configuration
                            .resolvedGuidanceQuietPeriodSeconds,
                    preferred: event?.preferred ?? false
                )

        switch decision {
        case .drop:
            if priority >= .ghostImportant {
                let queuedEvent = event ??
                    ATHLTHCoachEventFallback.event(for: priority)
                coachCueQueue.enqueue(
                    ATHLTHCoachQueuedCue(
                        event: queuedEvent,
                        text: phrase
                    )
                )
            } else {
                holdRoutineCoachCue(phrase, priority: priority, event: event, remember: rememberForReplay)
            }
            return
        case .interruptAndDeliver:
            coachPlaybackGeneration = UUID()
            pendingLocalCoachReplay = nil
            pendingLocalCoachEvent = nil
            speechSynthesizer
                .stopSpeaking(
                    at: .immediate
                )
        case .deliver:
            break
        }

        // Speech requests are not deliveries. Only the actual
        // playback start acknowledges the event in the local ledger.
        let spokenPhrase = rememberForReplay
            ? (configuration.speechStyle ?? .balanced).render(
                phrase,
                language: configuration.language,
                priority: priority,
                eventKind: event?.kind
            )
            : phrase
        let utterance =
            AVSpeechUtterance(
                string: spokenPhrase
            )
        let generation = coachPlaybackGeneration

        utterance.voice = ATHLTHCoachPreferredSystemVoice.resolve(
            selectedIdentifier: configuration.voiceIdentifier,
            language: configuration.language
        )

        utterance.rate =
            configuration
                .resolvedSpeechRate
        utterance.volume =
            configuration
                .resolvedSpeechVolume

        guard activatePhoneCoachSpeech(configuration) else { return }
        pendingLocalCoachEvent = event.map {
            (utterance: utterance, event: $0)
        }
        pendingLocalCoachReplay = (
            utterance, spokenPhrase, priority,
            rememberForReplay, generation
        )
        speechSynthesizer.speak(utterance)
        watchLocalCoachSpeech(utterance)
    }

    private func confirmLocalCoachReplay(
        _ spokenText: String,
        priority: ATHLTHGuidancePriority,
        remember: Bool
    ) {
        if remember { ATHLTHMotivationPhrases.markHeard(in: spokenText) }
        guard remember,
              ATHLTHCoachReplayMemory.mayRemember(priority: priority)
        else { return }
        coachReplayMemory.remember(spokenText, priority: priority)
        lastCoachMessage = coachReplayMemory.text
    }

    private func markLocalCoachEventStarted(_ event: ATHLTHCoachEvent) {
        guard coachEventLedger.canDeliver(event) else { return }
        coachEventLedger.didDeliver(event)
    }

    private var currentCoachRunningStepIndex: Int? {
        guard let workout = active, workout.resumedAt != nil,
              workout.structuredWorkoutComplete != true,
              workout.awaitingMainStart != true else { return nil }
        return workout.structuredStepIndex ?? 0
    }

    private func deliverNextQueuedCoachCue() {
        coachCueQueue.discardObsoleteRunningSteps(currentIndex: currentCoachRunningStepIndex)
        guard !speechSynthesizer.isSpeaking else { return }
        var queued = coachCueQueue.popNext()
        if queued == nil,
           criticalCountdownEndsAt.map({ Date() >= $0 }) ?? true,
           guidancePriorityGate.allowsRoutine(isSpeaking: false) ||
               coachCueQueue.heldRoutine.first?.event.preferred == true {
            queued = coachCueQueue.popNextRoutine()
        }
        guard let next = queued else { return }
        speak(
            next.text,
            configuration: active?.audioCoachConfiguration,
            priority: next.event.priority,
            event: next.event
        )
    }

    /// Replays are not worth saying late; everything else routine waits briefly.
    private func holdRoutineCoachCue(
        _ text: String, priority: ATHLTHGuidancePriority,
        event: ATHLTHCoachEvent?, remember: Bool
    ) {
        guard priority == .routineCoach, remember, !coachSpeechPaused, let event,
              coachCueQueue.holdRoutine(ATHLTHCoachQueuedCue(event: event, text: text)),
              heldCoachCueTask == nil
        else { return }
        // The quiet period ends without a speech callback, so look again.
        heldCoachCueTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self else { return }
                self.coachCueQueue.purgeExpired()
                self.deliverNextQueuedCoachCue()
                if self.coachCueQueue.heldRoutine.isEmpty {
                    self.heldCoachCueTask = nil
                    return
                }
            }
        }
    }

    private func activatePhoneCoachSpeech(_ configuration: WatchAudioCoachConfiguration) -> Bool {
        do {
            try ATHLTHSpokenAudioSession.activate(
                duckOtherAudio: configuration.shouldDuckOtherAudio,
                muteOtherAudio: configuration.shouldMuteOtherAudio,
                owner: audioOwner
            )
            return true
        } catch {
            guidancePriorityGate.voiceDidFinish()
            return false
        }
    }

    /// Some AirPods/Spotify handoffs lose AVSpeechSynthesizer's completion.
    /// Poll the synthesizer and release ducking promptly when it falls idle.
    private func watchLocalCoachSpeech(_ utterance: AVSpeechUtterance) {
        localSpeechWatchdog?.cancel()
        let maximumSeconds = max(
            10, min(45, Double(utterance.speechString.count) / 8 + 10)
        )
        localSpeechWatchdog = Task { @MainActor [weak self] in
            for _ in 0..<Int(ceil(maximumSeconds)) {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard let self, !Task.isCancelled else { return }
                if !self.speechSynthesizer.isSpeaking {
                    self.localSpeechWatchdog = nil
                    ATHLTHSpokenAudioSession.deactivate(owner: self.audioOwner)
                    self.guidancePriorityGate.voiceDidFinish()
                    self.deliverNextQueuedCoachCue()
                    return
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.speechSynthesizer.stopSpeaking(at: .immediate)
            self.localSpeechWatchdog = nil
            ATHLTHSpokenAudioSession.deactivate(owner: self.audioOwner)
            self.guidancePriorityGate.voiceDidFinish()
            self.deliverNextQueuedCoachCue()
        }
    }

    private func deactivateCoachAudioSession() {
        ATHLTHCompletionRecapSpeaker.shared.stop()
        coachPlaybackGeneration = UUID()
        pendingLocalCoachReplay = nil
        pendingLocalCoachEvent = nil
        localSpeechWatchdog?.cancel()
        localSpeechWatchdog = nil
        speechSynthesizer.stopSpeaking(
            at: .immediate
        )

        ATHLTHSpokenAudioSession
            .deactivate(owner: audioOwner)
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didStart utterance: AVSpeechUtterance
    ) {
        // Only send a Sendable identifier from the nonisolated AVFoundation
        // callback to the main actor; AVSpeechUtterance is not Sendable.
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let pending = self.pendingLocalCoachEvent,
               ObjectIdentifier(pending.utterance) == utteranceID {
                self.pendingLocalCoachEvent = nil
                self.markLocalCoachEventStarted(pending.event)
            }
            if let replay = self.pendingLocalCoachReplay,
               ObjectIdentifier(replay.utterance) == utteranceID,
               replay.generation == self.coachPlaybackGeneration {
                self.pendingLocalCoachReplay = nil
                self.confirmLocalCoachReplay(
                    replay.text, priority: replay.priority,
                    remember: replay.remember
                )
            }
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let pending = self.pendingLocalCoachEvent,
               ObjectIdentifier(pending.utterance) == utteranceID {
                self.pendingLocalCoachEvent = nil
                self.markLocalCoachEventStarted(pending.event)
            }
            if let replay = self.pendingLocalCoachReplay,
               ObjectIdentifier(replay.utterance) == utteranceID,
               replay.generation == self.coachPlaybackGeneration {
                self.pendingLocalCoachReplay = nil
                self.confirmLocalCoachReplay(
                    replay.text, priority: replay.priority,
                    remember: replay.remember
                )
            }
            if self.pendingLocalCoachEvent.map({
                ObjectIdentifier($0.utterance) == utteranceID
            }) == true {
                self.pendingLocalCoachEvent = nil
            }
            guard !self.speechSynthesizer.isSpeaking else {
                // Do not release the audio session while a newer cue is playing.
                return
            }

            self.guidancePriorityGate.voiceDidFinish()
            self.localSpeechWatchdog?.cancel()
            self.localSpeechWatchdog = nil

            ATHLTHSpokenAudioSession
                .deactivate(owner: audioOwner)
            self.deliverNextQueuedCoachCue()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.pendingLocalCoachReplay.map({
                ObjectIdentifier($0.utterance) == utteranceID
            }) == true {
                self.pendingLocalCoachReplay = nil
            }
            if self.pendingLocalCoachEvent.map({
                ObjectIdentifier($0.utterance) == utteranceID
            }) == true {
                self.pendingLocalCoachEvent = nil
            }
            guard !self.speechSynthesizer.isSpeaking else {
                // Do not release the audio session while a newer cue is playing.
                return
            }

            self.guidancePriorityGate.voiceDidFinish()
            self.localSpeechWatchdog?.cancel()
            self.localSpeechWatchdog = nil

            ATHLTHSpokenAudioSession
                .deactivate(owner: audioOwner)
            self.deliverNextQueuedCoachCue()
        }
    }

    private func durationPhrase(
        _ seconds: TimeInterval,
        norwegian: Bool = false
    ) -> String {
        let totalMinutes =
            max(Int((seconds / 60).rounded()), 0)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            if norwegian {
                return minutes > 0
                    ? "\(hours) timer \(minutes) minutter"
                    : "\(hours) timer"
            }
            return minutes > 0
                ? "\(hours) hours \(minutes) minutes"
                : "\(hours) hours"
        }

        return norwegian
            ? "\(minutes) minutter"
            : "\(minutes) minutes"
    }

    private func pacePhrase(
        _ seconds: TimeInterval,
        norwegian: Bool = false
    ) -> String {
        let total = max(Int(seconds.rounded()), 0)
        return String(
            format: norwegian
                ? "%d minutter %02d sekunder per kilometer"
                : "%d minutes %02d seconds per kilometer",
            total / 60,
            total % 60
        )
    }

    private func syncRouteAttemptIfNeeded(
        workout: PhoneWorkout,
        healthWorkoutID: UUID,
        userID: UUID
    ) async {
        guard let routeID =
                workout
                    .plannedComparisonRouteID ??
                workout.plannedRouteID,
              let coordinates =
                workout.plannedRouteCoordinates,
              coordinates.count >= 2
        else {
            return
        }

        let actual =
            workout.points
                .filter {
                    $0.accuracy >= 0 &&
                    $0.accuracy <= 65
                }
                .map(\.location)
        let reference =
            coordinates
                .sorted {
                    $0.sequence < $1.sequence
                }
                .map {
                    CLLocation(
                        latitude: $0.latitude,
                        longitude: $0.longitude
                    )
                }

        guard let match =
                ATHLTHRouteCompletionAnalyzer
                    .analyze(
                        actualLocations: actual,
                        referenceLocations:
                            reference
                    )
        else {
            return
        }

        let routeMeters =
            max(
                (
                    workout
                        .plannedRouteDistanceKilometers ??
                    0
                ) * 1_000,
                1
            )
        let ratio =
            workout.distanceMeters /
            routeMeters

        guard match.routeMatchPercent >= 60,
              match.startDistanceMeters <= 450,
              match.endDistanceMeters <= 450,
              ratio >= 0.55,
              ratio <= 1.55
        else {
            return
        }

        let analysis =
            RoutePerformanceAnalysis(
                workoutID: healthWorkoutID,
                activity:
                    workout.walking
                        ? .walking
                        : .running,
                startedAt: workout.start,
                durationSeconds:
                    workout.accumulatedSeconds,
                distanceMeters:
                    workout.distanceMeters,
                routeMatchPercent:
                    match.routeMatchPercent,
                averageDeviationMeters:
                    match
                        .averageDeviationMeters,
                maxDeviationMeters:
                    match.maxDeviationMeters,
                startDistanceMeters:
                    match.startDistanceMeters,
                endDistanceMeters:
                    match.endDistanceMeters
            )

        do {
            let attempts:
                [RouteAttemptRecord]

            if workout.plannedRouteSource ==
                "openstreetmap" {
                let service =
                    SupabasePublicTrailAttemptService()
                try await service.upsert(
                    trailID: routeID,
                    userID: userID,
                    analysis: analysis
                )
                attempts =
                    try await service.load(
                        trailID: routeID
                    )
            } else {
                let service =
                    SupabaseRouteAttemptService()
                try await service.upsert(
                    routeID: routeID,
                    userID: userID,
                    analysis: analysis
                )
                attempts =
                    try await service.load(
                        routeID: routeID
                    )
            }

            updateLeaderboardRank(
                attempts: attempts,
                userID: userID,
                currentWorkoutID:
                    healthWorkoutID
            )
        } catch {
            // The workout and Health save are authoritative. Leaderboard
            // upload retries naturally when route details sync Health later.
        }
    }

    private func updateLeaderboardRank(
        attempts: [RouteAttemptRecord],
        userID: UUID,
        currentWorkoutID: UUID
    ) {
        let eligible =
            attempts
                .filter(\.leaderboardEligible)

        var bestByUser:
            [UUID: RouteAttemptRecord] = [:]

        for attempt in eligible {
            if let current =
                bestByUser[attempt.userID] {
                if attempt.durationSeconds <
                    current.durationSeconds {
                    bestByUser[
                        attempt.userID
                    ] = attempt
                }
            } else {
                bestByUser[
                    attempt.userID
                ] = attempt
            }
        }

        let ordered =
            bestByUser.values.sorted {
                if abs(
                    $0.durationSeconds -
                    $1.durationSeconds
                ) > 0.1 {
                    return $0.durationSeconds <
                        $1.durationSeconds
                }

                return $0.routeMatchPercent >
                    $1.routeMatchPercent
            }

        guard let rank =
                ordered.firstIndex(
                    where: {
                        $0.userID == userID
                    }
                )
        else {
            return
        }

        if var completion =
            lastRouteCompletion {
            completion.leaderboardRank =
                rank + 1
            completion.leaderboardFieldSize =
                ordered.count

            let userBest =
                attempts
                    .filter {
                        $0.userID == userID &&
                        $0.leaderboardEligible
                    }
                    .min {
                        $0.durationSeconds <
                            $1.durationSeconds
                    }

            completion.personalBest =
                userBest?.workoutID ==
                currentWorkoutID

            lastRouteCompletion =
                completion
        }
    }

    private func routeCompletionSummary(
        for workout: PhoneWorkout
    ) -> PhoneRouteCompletionSummary? {
        guard let routeID =
                workout.plannedRouteID,
              let routeTitle =
                workout.plannedRouteTitle,
              let coordinates =
                workout.plannedRouteCoordinates,
              coordinates.count >= 2
        else {
            return nil
        }

        let actual =
            workout.points
                .filter {
                    $0.accuracy >= 0 &&
                    $0.accuracy <= 65
                }
                .map(\.location)
        let reference =
            coordinates
                .sorted {
                    $0.sequence < $1.sequence
                }
                .map {
                    CLLocation(
                        latitude: $0.latitude,
                        longitude: $0.longitude
                    )
                }

        guard let analysis =
                ATHLTHRouteCompletionAnalyzer
                    .analyze(
                        actualLocations: actual,
                        referenceLocations:
                            reference
                    )
        else {
            return nil
        }

        let duration =
            workout.accumulatedSeconds
        let previousBest =
            history
                .filter {
                    $0.plannedRouteID ==
                        routeID &&
                    $0.finalLeaderboardEligible ==
                        true
                }
                .map(\.accumulatedSeconds)
                .filter { $0 > 0 }
                .min()

        let personalBest =
            analysis.leaderboardEligible &&
            (
                previousBest == nil ||
                duration <
                    (previousBest ??
                        .greatestFiniteMagnitude)
            )

        return PhoneRouteCompletionSummary(
            routeID: routeID,
            routeTitle: routeTitle,
            routeMatchPercent:
                analysis.routeMatchPercent,
            averageDeviationMeters:
                analysis
                    .averageDeviationMeters,
            maxDeviationMeters:
                analysis.maxDeviationMeters,
            distanceMeters:
                workout.distanceMeters,
            durationSeconds: duration,
            leaderboardEligible:
                analysis.leaderboardEligible,
            personalBest: personalBest
        )
    }

    func currentLiveSnapshot()
        -> WatchWorkoutLiveSnapshot?
    {
        guard let workout = active else {
            return nil
        }

        let latest =
            workout.points.last
        let soloGhost = workout.resumedAt == nil ? nil : soloGhostLiveState(for: workout)

        return WatchWorkoutLiveSnapshot(
            kind:
                workout.walking
                    ? .walking
                    : .running,
            state:
                workout.resumedAt == nil
                    ? .paused
                    : .running,
            startedAt: workout.start,
            capturedAt: Date(),
            elapsedTime:
                workout.elapsed(at: Date()),
            heartRate: freshWorkoutHeartRate() ?? 0,
            activeCalories: 0,
            distanceMeters:
                workout.distanceMeters,
            averageHeartRate: nil,
            maxHeartRate: nil,
            routePointCount:
                workout.points.count,
            currentLatitude:
                latest?.latitude,
            currentLongitude:
                latest?.longitude,
            routeProgressPercent:
                workout.routeProgressPercent,
            routeComparisonID:
                workout
                    .plannedComparisonRouteID ??
                workout.plannedRouteID,
            routeTitle:
                workout.plannedRouteTitle,
            routeDistanceMeters:
                workout
                    .plannedRouteDistanceKilometers
                    .map { $0 * 1_000 },
            workoutDisplayTitle:
                workout.title,
            currentPaceSecondsPerKilometer:
                workout
                    .currentPaceSecondsPerKilometer,
            routeRemainingMeters:
                workout.routeRemainingMeters,
            routeDeviationMeters:
                workout.routeDeviationMeters,
            routeDeviationThresholdMeters:
                workout
                    .routeAlertConfiguration?
                    .deviationMeters,
            ghostRaceTitle:
                workout.ghostRaceTitle ?? soloGhost?.title,
            ghostDistanceDeltaMeters:
                workout.ghostDistanceDeltaMeters ?? soloGhost?.leadMeters,
            ghostTimeDeltaSeconds:
                workout.ghostTimeDeltaSeconds ?? soloGhost?.gapSeconds,
            liveSurfaceConfiguration:
                ATHLTHLiveWorkoutPreferencesStore
                    .load(),
            liveSurfaceContext:
                ATHLTHLiveWorkoutContextStore
                    .load()
        )
    }

    private func syncLiveActivity() {
        guard let workout = active else {
            return
        }

        syncLiveActivity(
            workout: workout,
            state:
                workout.resumedAt == nil
                    ? .paused
                    : .running
        )
    }

    private func syncLiveActivity(
        workout: PhoneWorkout,
        state: WatchWorkoutMirrorState
    ) {
        let latest =
            workout.points.last
        let currentStep:
            WatchRunningWorkoutStep? = {
            guard let plan =
                    workout
                        .structuredRunningWorkout,
                  plan.steps.indices.contains(
                    workout.structuredStepIndex ?? 0
                  )
            else {
                return nil
            }

            return plan.steps[
                workout.structuredStepIndex ?? 0
            ]
        }()
        let runningStepReadout = currentStep.map {
            ATHLTHRunIntervalReadout.resolve(
                step: $0,
                elapsedSeconds: max(
                    workout.elapsed(at: Date()) -
                        (workout.structuredStepStartElapsedTime ?? 0), 0
                ),
                distanceMeters: max(
                    workout.distanceMeters -
                        (workout.structuredStepStartDistanceMeters ?? 0), 0
                )
            )
        }
        let runningStepProgress =
            currentStep.flatMap { step -> Double? in
                guard step.measure != .open else { return nil }
                if workout.awaitingMainStart == true { return 0.0 }
                return ATHLTHRunningStepEngine
                    .progress(
                        step: step,
                        elapsedTime:
                            workout.elapsed(
                                at: Date()
                            ),
                        distanceMeters:
                            workout.distanceMeters,
                        stepStartElapsedTime:
                            workout
                                .structuredStepStartElapsedTime ??
                            0,
                        stepStartDistanceMeters:
                            workout
                                .structuredStepStartDistanceMeters ??
                            0
                    )
            }
        let nextStepTitle: String? = {
            guard let plan =
                    workout
                        .structuredRunningWorkout
            else {
                return nil
            }

            let next =
                (workout.structuredStepIndex ?? 0) + 1
            return plan.steps.indices.contains(
                next
            )
                ? plan.steps[next].title
                : nil
        }()

        let intervalPosition = workout.structuredRunningWorkout.flatMap {
            ATHLTHRunningIntervalPosition.resolve(
                steps: $0.steps,
                currentIndex: workout.structuredStepIndex ?? 0
            )
        }
        // A paused run must not show an advantage that keeps changing.
        let soloGhost = state == .running ? soloGhostLiveState(for: workout) : nil
        let snapshot =
            WatchWorkoutLiveSnapshot(
                kind:
                    workout.walking
                        ? .walking
                        : .running,
                state: state,
                startedAt:
                    workout.start,
                capturedAt: Date(),
                elapsedTime:
                    workout.elapsed(at: Date()),
                heartRate: freshWorkoutHeartRate() ?? 0,
                activeCalories: 0,
                distanceMeters:
                    workout.distanceMeters,
                averageHeartRate: nil,
                maxHeartRate: nil,
                routePointCount:
                    workout.points.count,
                currentLatitude:
                    latest?.latitude,
                currentLongitude:
                    latest?.longitude,
                routeProgressPercent:
                    workout.routeProgressPercent,
                routeComparisonID:
                    workout
                        .plannedComparisonRouteID ??
                    workout.plannedRouteID,
                routeTitle:
                    workout.plannedRouteTitle,
                routeDistanceMeters:
                    workout
                        .plannedRouteDistanceKilometers
                        .map { $0 * 1_000 },
                workoutDisplayTitle:
                    workout.title,
                currentPaceSecondsPerKilometer:
                    workout
                        .currentPaceSecondsPerKilometer,
                routeRemainingMeters:
                    workout.routeRemainingMeters,
                routeDeviationMeters:
                    workout.routeDeviationMeters,
                routeDeviationThresholdMeters:
                    workout
                        .routeAlertConfiguration?
                        .deviationMeters,
                runningStepTitle:
                    currentStep?.title,
                runningStepIndex:
                    currentStep == nil
                        ? nil
                        : workout
                            .structuredStepIndex,
                runningStepCount:
                    workout
                        .structuredRunningWorkout?
                        .steps.count,
                runningIntervalOrdinal: intervalPosition?.ordinal,
                runningIntervalTotal: intervalPosition?.total,
                runningInRecovery: intervalPosition?.isRecovery,
                runningStepProgress:
                    runningStepProgress,
                runningOverallProgress:
                    runningStepProgress.flatMap { progress in
                        workout.structuredRunningWorkout.map {
                            ATHLTHRunningStepEngine.overallProgress(
                                steps: $0.steps,
                                index: workout.structuredStepIndex ?? 0,
                                currentStepProgress: progress
                            )
                        }
                    },
                runningStepTargetTreadmillInclinePercent:
                    currentStep?.targetTreadmillInclinePercent,
                runningStepTargetPaceSecondsPerKilometer:
                    currentStep?.targetPaceMinSecondsPerKilometer,
                runningManualAdvanceRequired:
                    currentStep.map { step in
                        workout.awaitingMainStart == true ||
                        (step.phase == "warmup" &&
                         workout.effectiveSharedCardioPlan?.autoStartMainAfterWarmup != true) ||
                        step.phase == "cooldown" ||
                        step.measure == .open || step.manuallyAdvance == true ||
                        (step.measure == .time && workout.effectiveSharedCardioPlan?.autoAdvanceTimedSteps == false)
                    },
                runningAwaitingMainStart: workout.awaitingMainStart == true,
                runningNextStepTitle:
                    nextStepTitle,
                runningStepRemainingSeconds:
                    runningStepReadout?.unit == .seconds
                        ? runningStepReadout?.remaining : nil,
                runningStepRemainingMeters:
                    runningStepReadout?.unit == .meters
                        ? runningStepReadout?.remaining : nil,
                runningStepCoachBrief: currentStep?.coachBrief,
                runningStepPhase: currentStep?.phase,
                runningStepTargetHeartRateZone: currentStep?.targetHeartRateZone,
                ghostRaceTitle:
                    workout.ghostRaceTitle ?? soloGhost?.title,
                ghostDistanceDeltaMeters:
                    workout.ghostDistanceDeltaMeters ?? soloGhost?.leadMeters,
                ghostTimeDeltaSeconds:
                    workout.ghostTimeDeltaSeconds ?? soloGhost?.gapSeconds,
                liveSurfaceConfiguration:
                    ATHLTHLiveWorkoutPreferencesStore
                        .load(),
                liveSurfaceContext:
                    ATHLTHLiveWorkoutContextStore
                        .load()
            )

        ATHLTHSurfaceCoordinator
            .syncLiveActivity(
                with: snapshot
            )
    }

    private func persistActiveCheckpoint(
        force: Bool = false
    ) {
        guard let accountID,
              !UserDefaults.standard.bool(
                forKey: AccountLocalStorage.key(
                    "deleted",
                    userID: accountID
                )
              )
        else {
            return
        }

        let now = Date()

        if !force,
           let lastActiveCheckpointWriteAt,
           now.timeIntervalSince(lastActiveCheckpointWriteAt) <
                activeCheckpointInterval {
            return
        }

        if let active {
            AccountLocalStorage.write(
                active,
                name: "phoneActive",
                userID: accountID
            )
        } else {
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key(
                    "phoneActive",
                    userID: accountID
                )
            )
        }

        lastActiveCheckpointWriteAt = now
    }

    func removeWorkoutFromHistory(
        matching workoutIDs: Set<UUID>
    ) {
        guard !workoutIDs.isEmpty, let owner = accountID, !historyReadFailed else { return }
        let receipt = PhoneWorkoutCompletionJournal.read(userID: owner)
        let oldIDs = Set(history.map(\.id))
        do {
            let remaining = try WorkoutHistoryDatabase.deletePhoneWorkouts(
                matching: workoutIDs, receipt: receipt, owner: owner
            )
            // Only publish the in-memory removal after SQLite committed both
            // the deletion and its tombstone. A late receipt cannot undo it.
            history = remaining
            if let receipt, workoutIDs.contains(receipt.id) || receipt.healthID.map(workoutIDs.contains) == true {
                PhoneWorkoutCompletionJournal.remove(userID: owner)
            }
            if !oldIDs.subtracting(remaining.map(\.id)).isEmpty {
                ATHLTHSharedProfileService.noteLocalDeletion(owner: owner)
            }
            ATHLTHTrainingDataChangeSignal.post(userID: owner)
        } catch {
            message = ATHLTHLocalization.choose(
                english: "Could not delete the workout. Your history is unchanged.",
                norwegian: "Kunne ikke slette økten. Treningshistorikken er uendret."
            )
        }
    }

    private func persistTreadmillInclineOverrides() {
        guard let accountID else {
            return
        }

        AccountLocalStorage.write(
            treadmillInclineOverrides,
            name: "treadmillInclineOverrides",
            userID: accountID
        )
        ATHLTHTrainingDataChangeSignal.post(
            userID: accountID
        )
    }

    private func persistHistory() {
        guard !historyReadFailed, let accountID,
              !UserDefaults.standard.bool(
                forKey: AccountLocalStorage.key(
                    "deleted",
                    userID: accountID
                )
              )
        else {
            return
        }

        do {
            try WorkoutHistoryDatabase.save(history, "phoneHistory", accountID)
        } catch {
            message = ATHLTHLocalization.choose(english: "Could not save changes to your workout history.", norwegian: "Kunne ikke lagre endringene i treningshistorikken.")
            return
        }
        ATHLTHTrainingDataChangeSignal.post(userID: accountID)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.active?.runEnvironment == .outdoor,
               (self.manager.authorizationStatus == .denied ||
                self.manager.authorizationStatus == .restricted) {
                self.pause()
            }
            self.beginIfAuthorized()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.accept(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.active?.runEnvironment == .outdoor else { return }
            self.message = ATHLTHLocalization.choose(english: "GPS is unavailable. Time continues; distance will resume when the signal returns.", norwegian: "GPS er utilgjengelig. Tiden går videre, og distansen måles igjen når signalet er tilbake.")
            self.lastLocation = nil
            self.coachPaceSampleAt = nil
        }
    }

    private func resetIndoorProbe() {
        indoorSuggestionAvailable = false
        indoorFirstReliableFix = nil
        indoorLastReliableFix = nil
        indoorAcceptedFixCount = 0
    }

    /// The recorded GPS path is cumulative: a runner circling a small track
    /// must not be mistaken for someone standing still.
    private func evaluateIndoorSuggestion(now: Date = Date()) {
        guard var workout = active, !workout.hasLiveExerciseTransitions else { return }
        guard ATHLTHIndoorRunDetection.shouldOffer(
            elapsedWallSeconds: now.timeIntervalSince(workout.start),
            acceptedDistanceMeters: workout.distanceMeters,
            firstReliableFix: indoorFirstReliableFix,
            lastReliableFix: indoorLastReliableFix,
            acceptedFixCount: indoorAcceptedFixCount,
            now: now,
            isOutdoor: workout.runEnvironment == .outdoor,
            manualPause: workout.resumedAt == nil && !automaticPauseActive,
            hasPlannedRouteOrGhost: workout.plannedRouteID != nil ||
                workout.ghostRaceTitle != nil,
            alreadyPrompted: workout.indoorPromptedThisSession == true
        ) else { return }
        workout.indoorPromptedThisSession = true
        workout.indoorPromptPending = true
        active = workout
        indoorSuggestionAvailable = true
        persistActiveCheckpoint(force: true)
    }

    func dismissIndoorSuggestion() {
        indoorSuggestionAvailable = false
        guard var workout = active else { return }
        workout.indoorPromptedThisSession = true
        workout.indoorPromptPending = false
        active = workout
        persistActiveCheckpoint(force: true)
    }

    /// Only the athlete may switch the capture mode. Retain the ongoing
    /// workout identity, active time, structured steps and existing evidence.
    /// Never treat noisy GPS distance as indoor movement. A treadmill belt
    /// speed must be entered explicitly to estimate future distance.
    @discardableResult
    func switchRunningEnvironmentToIndoor(_ venue: ATHLTHIndoorRunVenue) -> Bool {
        guard var workout = active, !saving, !workout.hasLiveExerciseTransitions else { return false }
        let now = Date()
        if workout.runEnvironment == .treadmill {
            guard workout.indoorVenue != venue else { return true }
            workout.advanceTreadmillDistance(at: now)
            workout.indoorVenue = venue
            workout.treadmillSpeedKilometersPerHour = nil
            workout.treadmillDistanceElapsedSeconds = workout.elapsed(at: now)
            workout.treadmillInclinePercent = venue == .treadmill ? 0 : nil
            active = workout
            persistActiveCheckpoint(force: true)
            syncLiveActivity()
            return true
        }
        guard workout.runEnvironment == .outdoor else { return false }
        let originalDistance = max(0, workout.distanceMeters)
        workout.gpsDistanceBeforeIndoorSwitchMeters = originalDistance
        workout.indoorSwitchActiveSeconds = workout.elapsed(at: now)
        workout.indoorVenue = venue
        workout.indoorPromptedThisSession = true
        workout.indoorPromptPending = false
        workout.runEnvironment = .treadmill
        workout.autoPauseEnabled = false
        workout.treadmillInclinePercent = venue == .treadmill ? 0 : nil
        workout.treadmillSpeedKilometersPerHour = nil
        workout.treadmillDistanceElapsedSeconds = workout.elapsed(at: now)
        workout.distanceMeters = 0
        workout.structuredStepStartDistanceMeters = 0
        workout.currentPaceSecondsPerKilometer = nil
        workout.finalLeaderboardEligible = false
        workout.plannedRouteID = nil
        workout.plannedComparisonRouteID = nil
        workout.plannedRouteTitle = nil
        workout.plannedRouteDistanceKilometers = nil
        workout.plannedRouteCoordinates = nil
        workout.plannedRouteSource = nil
        workout.ghostDisabledDuringWorkout = true
        workout.ghostAudioConfiguration = nil
        // A user choosing indoors during auto-pause should not remain
        // incorrectly paused because the GPS device is stationary.
        if automaticPauseActive {
            if var pauses = workout.pauses,
               let last = pauses.indices.last,
               pauses[last].endedAt == nil {
                pauses[last].endedAt = now
                workout.pauses = pauses
            }
            workout.resumedAt = now
            workout.lastCheckpoint = now
        }
        active = workout
        automaticPauseActive = false
        autoPauseDetector.reset(enabled: false)
        resetIndoorProbe()
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.distanceFilter = 5
        lastLocation = nil
        coachPaceSampleAt = nil
        resetRouteRuntime()
        resetGhostRuntime(configuration: nil)
        startTreadmillTicksIfNeeded()
        startStructuredTicksIfNeeded()
        persistActiveCheckpoint(force: true)
        syncLiveActivity()
        message = ATHLTHLocalization.choose(
            english: "Indoor mode active. GPS tracking stopped; workout time and intervals continue.",
            norwegian: "Innendørsmodus er aktiv. GPS-sporing stoppet; økttid og intervaller fortsetter."
        )
        return true
    }

    /// Attach an already started universal phone workout to an accepted
    /// group competition. Older recordings or pre-signal starts cannot win.
    /// The same recorded UUID is the sole workout evidence identity.
    @discardableResult
    func attachCompetition(
        tournamentID: UUID,
        startSignalAt: Date,
        raceRules: ATHLTHCompetitionRaceRules
    ) -> Bool {
        guard var workout = active,
              workout.runEnvironment == .outdoor,
              workout.start >= startSignalAt,
              !workout.hasLiveExerciseTransitions,
              raceRules.isValid, raceRules.isOperational,
              !saving,
              workout.competitionCapture == nil ||
              workout.competitionCapture?.tournamentID == tournamentID
        else { return false }
        if workout.competitionCapture == nil {
            workout.competitionCapture = ATHLTHCompetitionCaptureContext(
                tournamentID: tournamentID,
                startSignalAt: startSignalAt,
                raceRules: raceRules
            )
        }
        active = workout
        persistActiveCheckpoint(force: true)
        return true
    }

    private func accept(
        _ locations: [CLLocation]
    ) {
        // Delayed CLLocation callbacks must not invent treadmill distance.
        guard var workout = active,
              workout.runEnvironment == .outdoor
        else { return }

        var accepted = false
        var stateChanged = false

        guard workout.resumedAt != nil || automaticPauseActive else { return }
        let now = Date()
        for location in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard ATHLTHOutdoorFixPolicy.accepts(location,
                      since: workout.resumedAt ?? workout.pauses?.last?.startedAt ?? workout.start,
                      now: now, previous: lastLocation, accuracyLimit: 30, gap: 30),
                  indoorLastReliableFix.map({ location.timestamp > $0 }) ?? true
            else { continue }

            // Reliable GPS fixes must be counted even while GPS auto-pause
            // is active; otherwise a stationary treadmill session would
            // never meet the 15-minute eligibility window.
            if indoorFirstReliableFix == nil {
                indoorFirstReliableFix = location.timestamp
            }
            indoorLastReliableFix = location.timestamp
            indoorAcceptedFixCount += 1

            // Slow progress up stairs or a slope is not standing still.
            if workout.autoPauseEnabled == true, workout.currentLiveExerciseTransition == nil,
               !workout.isOnClimbStep {
                if let action =
                        autoPauseDetector.evaluate(
                            location,
                            walking:
                                workout.walking
                        ) {
                    switch action {
                    case .pause:
                        applyAutomaticPause(
                            workout: &workout,
                            at:
                                location.timestamp
                        )
                        stateChanged = true
                        continue

                    case .resume:
                        applyAutomaticResume(
                            workout: &workout,
                            at:
                                location.timestamp
                        )
                        stateChanged = true
                        continue
                    }
                }
            }

            guard let resumedAt =
                    workout.resumedAt,
                  location.timestamp >= resumedAt
            else {
                continue
            }

            if let previous = lastLocation {
                let seconds =
                    location.timestamp
                        .timeIntervalSince(
                            previous.timestamp
                        )

                guard seconds > 0 else {
                    continue
                }

                let distance =
                    location.distance(
                        from: previous
                    )

                // Ignore long signal gaps and implausible jumps rather than
                // inventing distance.
                if seconds <= 30,
                   distance / seconds <= 12 {
                    workout.distanceMeters +=
                        distance
                }
            }

            lastLocation = location
            workout.points.append(
                PhoneRoutePoint(location)
            )
            if var competition = workout.competitionCapture,
               competition.raceRules.discipline == .laps,
               competition.raceRules.lapVerification == .gps,
               let startLat = competition.raceRules.lapCourseLatitude,
               let startLon = competition.raceRules.lapCourseLongitude {
                competition.lapState = ATHLTHCompetitionGPSLapCounter.update(
                    competition.lapState,
                    fix: ATHLTHCompetitionGPSFix(
                        latitude: location.coordinate.latitude,
                        longitude: location.coordinate.longitude,
                        accuracyMeters: location.horizontalAccuracy,
                        timestamp: location.timestamp,
                        courseDegrees: location.course >= 0
                            ? location.course : nil
                    ),
                    startLatitude: startLat,
                    startLongitude: startLon,
                    startSignalAt: competition.startSignalAt,
                    limit: competition.raceRules.lapCount
                )
                workout.competitionCapture = competition
            }
            workout.lastCheckpoint = Date()
            updatePace(
                workout: &workout,
                location: location
            )
            updateRouteGuidance(
                workout: &workout,
                location: location
            )
            accepted = true

            if !automaticPauseActive {
                message = nil
            }
        }

        guard accepted || stateChanged else {
            return
        }

        if accepted {
            evaluateStructuredWorkout(
                &workout
            )
            evaluateCoachAnnouncements(
                workout
            )
        }

        active = workout
        // After the readouts, so a place never goes ahead of them.
        if accepted { announcePassedPlace(workout) }
        // Keep GPS for motion detection, but suspend interval polling while paused.
        if stateChanged {
            if workout.resumedAt == nil { stopWorkoutTicks() }
            else { startStructuredTicksIfNeeded() }
        }
        persistActiveCheckpoint(
            force: stateChanged
        )
        syncLiveActivity()
    }

}

#if targetEnvironment(simulator)
extension IPhoneWorkoutStore {
    /// App Store video only: an invented run in real time. The finished clip
    /// is played ten times as fast. No GPS, sensor, sound or storage is used.
    func startStoreDemo(route: [CLLocation], ghost: Bool) {
        guard ATHLTHStoreDemo.isActive, route.count > 60, active == nil else { return }
        let pace = ATHLTHStoreDemoRoute.secondsPerKilometer
        let first = route.count * 2 / 5
        var workout = PhoneWorkout(walking: false, start: Date(), lastCheckpoint: Date())
        workout.runEnvironment = .outdoor
        workout.autoPauseEnabled = false
        workout.workoutTitle = ghost
            ? ATHLTHLocalization.choose(english: "Bygdøy loop", norwegian: "Bygdøy rundt")
            : ATHLTHLocalization.choose(english: "Evening run", norwegian: "Kveldstur")
        if ghost {
            workout.ghostRaceTitle = "Ghost Race · Andreas"
            workout.ghostOpponentName = "Andreas"
        }
        Self.moveStoreDemo(&workout, along: route, from: first, to: Double(first), ghost: ghost)
        active = workout
        Task { @MainActor [weak self] in
            // The first seconds stand still while the map loads.
            try? await Task.sleep(for: .seconds(14))
            var position = Double(first)
            while position < Double(route.count - 2) {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, var current = self.active else { return }
                position += 0.2 * 1_000 / pace / 10
                Self.moveStoreDemo(&current, along: route, from: first, to: position, ghost: ghost)
                self.active = current
            }
        }
    }

    private static func moveStoreDemo(_ workout: inout PhoneWorkout, along route: [CLLocation], from first: Int,
                                      to position: Double, ghost: Bool) {
        let pace = ATHLTHStoreDemoRoute.secondsPerKilometer
        let now = Date(), index = min(Int(position), route.count - 1), metres = position * 10
        workout.points = route.prefix(index + 1).map {
            PhoneRoutePoint(CLLocation(coordinate: $0.coordinate, altitude: $0.altitude, horizontalAccuracy: 5,
                                       verticalAccuracy: 4, timestamp: now))
        }
        workout.distanceMeters = metres
        workout.accumulatedSeconds = metres * pace / 1_000
        workout.resumedAt = now
        workout.start = now.addingTimeInterval(-workout.accumulatedSeconds)
        workout.currentPaceSecondsPerKilometer = pace - 9 + 6 * sin(position / 5)
        guard ghost else { return }
        // Behind at first, then past the friend.
        let gained = (position - Double(first)) * 0.55 + (ATHLTHStoreScene.leadsGhost ? 2 : -4)
        workout.ghostTimeDeltaSeconds = gained
        workout.ghostDistanceDeltaMeters = gained * 1_000 / pace
        workout.routeProgressPercent = min(position / Double(route.count - 1) * 100, 100)
    }
}
#endif
