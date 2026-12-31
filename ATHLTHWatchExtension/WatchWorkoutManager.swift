@preconcurrency import AVFoundation
@preconcurrency import CoreLocation
import Foundation
@preconcurrency import HealthKit
@preconcurrency import WatchConnectivity
@preconcurrency import WatchKit

enum WatchWorkoutState: Equatable {
    case idle
    case preparing
    case running
    case paused
    case ending
    case completed
    case failed(String)
}

@MainActor
final class WatchWorkoutManager: NSObject, ObservableObject {
    @MainActor static let shared = WatchWorkoutManager()

    @Published private(set) var state: WatchWorkoutState = .idle {
        didSet { syncClimbSensor() }
    }
    /// Barometer results per structured step index (stair and uphill steps).
    @Published private(set) var climbByStep: [Int: ATHLTHClimbTally] = [:]
    private let climbSensor = ATHLTHClimbSensor()
    private var climbAccumulator = ATHLTHClimbAccumulator()
    @Published private(set) var sharedReactionNotice: WatchSharedReactionNotice?
    @Published private(set) var sharedClockNotice: WatchSharedClockNotice?
    private var lastSharedClockNotice: WatchSharedClockNotice?
    private var lastLocallyExitedSharedClock: WatchSharedClockExitRequest?

    func leaveSharedClock(_ clock: WatchSharedClockNotice) {
        guard let clockID = clock.clockID, let roomID = clock.roomID,
              sharedClockNotice?.clockID == clockID,
              clock.matches(owner: workoutOwnerID, workout: universalWorkoutID, start: startedAt, now: clock.sentAt),
              clock.visible(at: Date()) else { return }
        let request = WatchSharedClockExitRequest(ownerID: clock.ownerID, workoutID: clock.workoutID,
            roomID: roomID, clockID: clockID, sentAt: Date())
        lastLocallyExitedSharedClock = request
        sharedClockNotice = nil
        relaySharedClockExit(request)
    }

    private func relaySharedClockExit(_ original: WatchSharedClockExitRequest) {
        guard let session = workoutSession, original.ownerID == workoutOwnerID,
              original.workoutID == universalWorkoutID, state == .running || state == .paused else { return }
        let request = WatchSharedClockExitRequest(ownerID: original.ownerID, workoutID: original.workoutID,
            roomID: original.roomID, clockID: original.clockID, sentAt: Date())
        guard let data = try? JSONEncoder().encode(request) else { return }
        Task { @MainActor [weak self] in
            guard self?.workoutSession === session else { return }
            try? await session.sendToRemoteWorkoutSession(data: data)
        }
    }

    private var lastSharedReactionNoticeID: UUID?
    private var lastSharedReactionNoticeAt: Date?

    func dismissSharedReactionNotice(_ id: UUID) {
        if sharedReactionNotice?.id == id { sharedReactionNotice = nil }
    }
    @Published private(set) var kind: WatchWorkoutKind = .running
    @Published private(set) var companionWorkoutActivity:
        WatchWorkoutActivityState?
    private var lastReportedWorkoutActivity:
        WatchWorkoutActivityState?
    private var lastDiscardedWorkoutID: UUID?
    @Published private(set) var elapsedTime: TimeInterval = 0
    @Published private(set) var heartRate: Double = 0
    @Published private(set) var activeCalories: Double = 0
    @Published private(set) var distanceMeters: Double = 0
    @Published private(set) var currentPaceSecondsPerKilometer:
        TimeInterval?
    @Published private(set) var lastKilometerPaceSecondsPerKilometer: TimeInterval?
    private var audioCoachRollingKilometer = ATHLTHAudioCoachRollingKilometer()
    @Published private(set) var routeProgressPercent: Double?
    @Published private(set) var routeRemainingMeters: Double?
    @Published private(set) var routeDeviationMeters: Double?
    @Published private(set) var routeDistanceToStartMeters: Double?
    @Published private(set) var routeNavigationLatitude: Double?
    @Published private(set) var routeNavigationLongitude: Double?
    @Published private(set) var routeNavigationCourseDegrees: Double?
    @Published private(set) var routeNavigationNearestPointIndex: Int?
    @Published private(set) var routeNavigationRevision = 0
    /// Both hardware buttons were pressed: a screenshot, or a wish to pause.
    @Published private(set) var systemPausePromptVisible = false
    @Published private(set) var returningToRouteStart = false
    private var routeLegDistanceOffsetMeters: Double = 0
    @Published private(set) var routeAlertConfiguration:
        WatchRouteAlertConfiguration = .silent
    /// Read-only HRmax used by all active Watch pulse-zone screens.
    /// The planned transfer or explicit coach value takes precedence; no
    /// arbitrary default BPM is fabricated on the watch.
    @Published private(set) var appleLiveHeartRateZones: [ATHLTHRecordedHeartRateZone]?
    private var shouldUseAppleLiveZones: Bool {
        ATHLTHLiveZonePolicy.prefersApple(
            hasStructuredWorkout: structuredRunningWorkout != nil || strengthSession != nil,
            hasTarget: targetAlertConfiguration?.heartRateEnabled == true,
            coachEnabled: audioCoachConfiguration.enabled &&
                (audioCoachConfiguration.smartPrompts?.preferredHeartRateZone != nil ||
                 audioCoachConfiguration.activeCustomRules.contains { $0.trigger.requiresAuthoredZoneScale })
        )
    }

    var effectiveAppleLiveHeartRateZones: [ATHLTHRecordedHeartRateZone]? {
        shouldUseAppleLiveZones ? appleLiveHeartRateZones : nil
    }

    /// Apple measures time in zones even for an existing ATHLTH prescription.
    /// Apply the app's own thresholds before the first sample; never modify
    /// the athlete's system-wide preferred zones.
    private func configureAuthoredHealthKitZones(on builder: HKLiveWorkoutBuilder) async {
        guard #available(watchOS 27.0, *), !shouldUseAppleLiveZones,
              let boundaries = ATHLTHLiveZonePolicy.authoredBoundaries(
                  maximumBPM: structuredRunningWorkout?.heartRateZoneMaximumBPM ??
                      audioCoachConfiguration.smartPrompts?.maximumHeartRateBPM),
              let type = HKObjectType.quantityType(forIdentifier: .heartRate) else { return }
        let unit = HKUnit.count().unitDivided(by: .minute())
        do {
            let configuration = try HKWorkoutZoneConfiguration(quantityType: type,
                zoneBoundaries: boundaries.map { HKQuantity(unit: unit, doubleValue: $0) })
            try await builder.setCustomZoneConfiguration(configuration, for: type)
        } catch {
            // HealthKit may not support custom zones on this device.
            // The original workout targets and recording remain available.
        }
    }

    private func captureAppleLiveHeartRateZones(from builder: HKLiveWorkoutBuilder) {
        guard #available(watchOS 27.0, *), appleLiveHeartRateZones == nil,
              shouldUseAppleLiveZones,
              let type = HKObjectType.quantityType(forIdentifier: .heartRate),
              let group = builder.zoneGroup(for: type) else { return }
        let unit = HKUnit.count().unitDivided(by: .minute())
        let boundaries = group.configuration.zones.map { zone in
            ATHLTHRecordedHeartRateZone(index: zone.index,
                minimumBPM: zone.minimum?.doubleValue(for: unit),
                maximumBPM: zone.maximum?.doubleValue(for: unit),
                durationSeconds: 0)
        }
        appleLiveHeartRateZones = ATHLTHRecordedHeartRateZones.validated(boundaries)
    }

    var liveZoneMaximumHeartRateBPM: Double? {
        let value = audioCoachConfiguration.smartPrompts?.maximumHeartRateBPM ??
            structuredRunningWorkout?.heartRateZoneMaximumBPM
        guard let value, value.isFinite, (100...240).contains(value)
        else { return nil }
        return value
    }

    @Published private(set) var targetAlertConfiguration:
        WatchWorkoutTargetAlertConfiguration?
    @Published private(set) var liveTargetStatus: String?
    @Published private(set) var ghostRaceTitle: String?
    @Published private(set) var ghostDistanceDeltaMeters: Double?
    @Published private(set) var ghostTimeDeltaSeconds: TimeInterval?
    @Published private(set) var ghostComparisonUpdatedAt: Date?
    @Published private(set) var ghostMapUserLatitude: Double?
    @Published private(set) var ghostMapUserLongitude: Double?
    @Published private(set) var ghostMapLatitude: Double?
    @Published private(set) var ghostMapLongitude: Double?
    @Published private(set) var ghostMapRevision = 0
    @Published private(set) var ghostMapUpdatedAt: Date?
    @Published private(set) var lapCount = 0
    @Published private(set) var currentLapElapsedTime: TimeInterval = 0
    @Published private(set) var currentLapDistanceMeters: Double = 0
    @Published private(set) var lapSummaries: [WatchWorkoutLapSummary] = []
    @Published private(set) var automaticPauseActive = false
    @Published private(set) var automaticPauseEnabled = false
    @Published private(set) var indoorSuggestionAvailable = false
    @Published private(set) var switchedIndoorVenue: ATHLTHIndoorRunVenue?
    private var indoorPromptedInThisWorkout = false
    private var indoorFirstFix: Date?
    private var indoorLastFix: Date?
    private var indoorFixCount = 0
    private var indoorProbeDistanceMeters = 0.0
    private var indoorPreviousReliableLocation: CLLocation?
    @Published private(set) var automaticPauseCount = 0
    @Published private(set) var averageHeartRate: Double?
    @Published private(set) var maxHeartRate: Double?
    @Published private(set) var routePoints: [WatchRoutePoint] = []
    @Published private(set) var plannedRoute: WatchRouteTransfer?
    @Published private(set) var audioCoachConfiguration:
        WatchAudioCoachConfiguration = .disabled
    @Published private(set) var structuredRunningWorkout:
        WatchRunningWorkoutTransfer? {
        didSet { syncClimbSensor() }
    }
    @Published private(set) var treadmillInclinePercent:
        Double?
    @Published private(set) var treadmillTargetPaceSecondsPerKilometer:
        Double?
    @Published private(set) var beltSpeedKilometersPerHour: Double?
    @Published private(set) var quickBeltSpeedsKilometersPerHour =
        [6.0, 8.0, 10.0, 12.0]
    private var beltSpeedTimeline: [WatchBeltSpeedPoint] = []
    @Published private(set) var structuredStepIndex = 0
    @Published private(set) var awaitingMainStart = false
    @Published private(set) var strengthSession:
        WatchStrengthSessionSnapshot?
    @Published private(set) var strengthActionPending = false
    private struct StrengthPickerPendingAppends: Codable {
        let ownerID: UUID
        let workoutID: UUID
        var requestIDs: [UUID: UUID]
    }
    private let strengthPickerPendingKey = "athlth.liveStrengthPicker.pending.v1"
    private var strengthPickerPendingAppends: StrengthPickerPendingAppends?
    // Optimistic weight edits stay authoritative briefly while the iPhone
    // acknowledges the newest value. Without this, delayed snapshots undo
    // consecutive taps and the Digital Crown appears to bounce.
    private var pendingStrengthWeight: (
        workoutID: UUID, exercise: Int, set: Int, value: Double, changedAt: Date
    )?
    private var pendingStrengthReps: (
        workoutID: UUID, exercise: Int, set: Int, name: String?, value: Int, changedAt: Date
    )?
    @Published private(set) var liveSurfaceConfiguration:
        ATHLTHLiveWorkoutSurfaceConfiguration =
            ATHLTHLiveWorkoutPreferencesStore.load()
    @Published private(set) var liveSurfaceContext:
        ATHLTHLiveWorkoutContext = .empty
    @Published private(set) var completedResult: WatchWorkoutResult?
    private var completedHealthKitWorkout: HKWorkout?
    private var effortSaveInProgress = false
    @Published private(set) var errorMessage: String?

    private let healthStore = HKHealthStore()
    private let locationManager = CLLocationManager()

    private var workoutSession: HKWorkoutSession?
    /// One admission for local, prepared and system-initiated starts.
    @Published private(set) var pendingWorkoutStartAdmissionID: UUID?
    @Published private(set) var stalePhoneActivity: WatchWorkoutActivityState?

    func confirmPhoneWorkoutEnded() {
        defer { stalePhoneActivity = nil }
        guard let old = stalePhoneActivity, old == companionWorkoutActivity,
              old.needsOfflineConfirmation(at: Date()) else { return }
        companionWorkoutActivity = nil
        errorMessage = nil
    }

    private func offlineAdmission() -> Bool {
        guard let cached = companionWorkoutActivity, cached.isActive else { return true }
        if cached.needsOfflineConfirmation(at: Date()) { stalePhoneActivity = cached }
        errorMessage = ATHLTHLocalization.choose(english: "Check the workout on iPhone.",
                                                  norwegian: "Kontroller økten på iPhone.")
        return false
    }
    private var workoutBuilder: HKLiveWorkoutBuilder?
    private var collectingHybridTreadmillDistance = false
    private var hybridDistanceAnchor: ATHLTHHybridWatchDistanceAnchor?
    private var routeBuilder: HKWorkoutRouteBuilder?
    private var workoutLocation: CLLocation?
    private var coachElevation = ATHLTHCoachElevationTracker()
    private var workoutLocationMetadataAttached = false
    private var timer: Timer?
    private var startedAt: Date?
    private var universalWorkoutID: UUID?
    /// The original ATHLTH identity of the *current* HealthKit recording.
    /// Read-only: prepared-card confirmation must never infer it from state.
    var activeWorkoutIdentity: UUID? { universalWorkoutID }

    /// Require the same signed-in recording and a matching real start time;
    /// a cached social session must not appear on the next workout.
    func matchesSharedProgress(_ snapshot: WatchSharedWorkoutProgress) -> Bool {
        guard (state == .running || state == .paused),
              workoutOwnerID == snapshot.ownerID,
              let startedAt,
              abs(startedAt.timeIntervalSince(snapshot.ownStartedAt)) <= 90 else { return false }
        return true
    }
    // Set only by a named planned card, never guessed from a workout title.
    private var plannedCalendarSessionID: UUID?
    @Published private(set) var simplePresentation: Bool? = nil
    /// Immutable within one HealthKit workout, even if iPhone changes user.
    private var workoutOwnerID: UUID?
    private var finishing = false
    private var retrySave: (builder: ObjectIdentifier, end: Date, collected: Bool)?
    @Published private(set) var saveNeedsRetry = false
    private var retriedCollection = false
    /// The real end, when the workout was ended on iPhone some time ago.
    private var lateFinishDate: Date?
    private var lastPhoneCheckAt: Date?
    private var mirroringActive = false
    private var mirrorConnectionTask: Task<Void, Never>?
    private var mirrorConnectionGeneration = UUID()
    private var mirrorWarning: String?
    private var iPhoneVoiceLease = ATHLTHAudioCoachVoiceLease()
    private var lastMirrorSnapshotSentAt: Date?
    private var routineMirrorSendGeneration: UUID?
    private var nativeRunningSpeedSampleAt: Date?
    private var lastCoachMirrorInvitationSentAt: Date?
    private var appliedRunningAppendCommands = Set<UUID>()
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var pendingLocalCoachEvent: (
        utterance: AVSpeechUtterance, event: ATHLTHCoachEvent
    )?
    private var pendingWatchCoachReplay: (
        utterance: AVSpeechUtterance,
        text: String,
        priority: ATHLTHGuidancePriority,
        remember: Bool,
        generation: UUID
    )?
    private var coachAudioSessionIsActive = false
    private var audioCoachRestorationTask: Task<Void, Never>?
    private var audioCoachSpeechWatchdog: Task<Void, Never>?
    private var audioCoachActivationTask:
        Task<Void, Never>?
    /// A cancelled older route-activation must never deactivate a newer cue.
    private var audioCoachActivationGeneration = UUID()
    private var audioCoachReadyAnnouncedForWorkout = false
    private var coachQuestionTask: Task<Void, Never>?
    private var coachQuestionMoment: String?
    private var askedCoachQuestions: Set<String> = []
    private var runQuestionSchedule = ATHLTHQuestionSchedule()
    private var runQuestionWorkout: Date?
    private var waitingRunQuestions: [ATHLTHCoachQuestion] = []
    private var runQuestionTask: Task<Void, Never>?
    private var setDoneKey: String?
    private var setDoneAttempts = 0
    private var setDoneAskAt = Date.distantFuture
    private var setDoneTask: Task<Void, Never>?
    /// The counting screen has its own review, so nothing else asks then.
    var countingScreenIsOpen = false
    private var strengthRestCoachTask:
        Task<Void, Never>?
    private var countdownPriorityEndsAt: Date?
    private var countdownNumberKey: String?
    private var motionCueGeneration: UUID?
    private var motionHeadQuestion: (id: UUID, generation: UUID, utterance: AVSpeechUtterance?, finished: Bool)?
    private var lastTimedSetCountdownFollowupKey: String?
    private var lastTimedGroupCountdownFollowupKey: String?
    /// Watch rest haptics are independent from speech and work with Coach off.
    private var strengthRestHapticTask: Task<Void, Never>?
    private var strengthRestHapticScheduleKey: String?
    private var strengthRestHapticDeliveredKey: String?
    private var strengthAutoContinueTask: Task<Void, Never>?
    private var strengthAutoContinueKey: String?
    private var strengthAutoContinueStoppedKey: String?
    /// Set while a coach question waits for a head answer.
    private var coachQuestionHold: UUID?
    private var strengthStatusCoachTask:
        Task<Void, Never>?
    /// Independent of Audio Coach: time-goal haptics still work when speech
    /// is disabled. A set identity guarantees at most one alert per target.
    private var strengthTimedGoalHapticTask: Task<Void, Never>?
    private var strengthSideChangeHapticTask: Task<Void, Never>?
    private var strengthTimedGoalHapticScheduleKey: String?
    private var strengthTimedGoalHapticDeliveredKey: String?
    private var guidancePriorityGate =
        ATHLTHGuidancePriorityGate()
    private var coachEventLedger = ATHLTHCoachEventLedger()
    private var coachCueQueue = ATHLTHCoachCueQueue()
    private var heldCoachCueTask: Task<Void, Never>?
    /// Temporary voice mute; HealthKit capture and safety haptics continue.
    @Published private(set) var coachSpeechPaused = false
    private var aiConversationVoiceSuppressed = false
    private var coachSpeechWasPausedBeforeAI = false
    private var aiConversationVoiceTimeoutTask: Task<Void, Never>?
    @Published private(set) var lastCoachMessage: String?
    private var coachReplayMemory = ATHLTHCoachReplayMemory()
    private var smartCoachState = ATHLTHAudioCoachSmartState()
    private var adaptiveCoachState = ATHLTHCoachAdaptiveMotivation()

    var canReplayLastCoachMessage: Bool {
        audioCoachConfiguration.enabled &&
        !coachSpeechPaused &&
        isActive &&
        coachReplayMemory.replayableText() != nil
    }
    private let passedPlaceProvider = ATHLTHPassedPlaceProvider()
    private var passedPlaceTracker = ATHLTHPassedPlaceTracker()
    private var passedPlaceWorkoutStart: Date?
    private var nextDistanceAnnouncementMeters: Double?
    private var nextTimeAnnouncementSeconds: TimeInterval?
    private var customAudioCoachLastSlots: [UUID: Int] = [:]
    private var nextFuelAnnouncementSeconds: TimeInterval?
    private var structuredStepStartElapsedTime: TimeInterval = 0
    private var structuredStepStartDistanceMeters: Double = 0
    private var structuredWorkoutComplete = false
    private var latestRunningCoachReport: ATHLTHRunningCoachReport?
    private var recordedStructuredRunSteps: [ATHLTHRecordedRunningStep] = []
    private var recordedStructuredRunMinutes: [ATHLTHRecordedRunningMinute] = []
    /// Solo Ghost Race position every few seconds. Minutes cover a restart.
    private var soloGhostTrack: [ATHLTHGhostRaceReport.Sample] = []
    private var lastIntervalProgressCueKey: String?
    private var lastIntervalWarningCueKey: String?
    // One haptic per EMOM boundary, scoped to the group's start.
    private var lastEMOMHapticGroupStart: Date?
    private var lastEMOMHapticSlot = -1
    private var plannedRouteLocations: [CLLocation] = []
    private var plannedRouteCumulativeMeters: [Double] = []
    private var plannedRouteGeometryMeters: Double = 0
    private var ghostRaceConfiguration:
        WatchGhostRaceTransfer?

    /// Fixed Replay/Target Ghost has route geometry on the Watch. Cloud-based
    /// Live Ghost uses a separate telemetry stream and must not show a
    /// fabricated second map marker at an unavailable location.
    var hasFixedGhostRace: Bool {
        guard let ghostRaceConfiguration else { return false }
        return ghostRaceConfiguration.points.count >= 2 &&
            ghostRaceConfiguration.routeDistanceMeters > 0
    }
    private var nextGhostDistanceAnnouncementMeters: Double?
    private var nextGhostTimeAnnouncementSeconds: TimeInterval?
    private var lastGhostAnnouncedLeadMeters: Double?
    private var lastGhostLeadAlertAt: Date?
    private var lastGhostLeadSign = 0
    private var soloGhostCueTracker = ATHLTHSoloGhostCueTracker()
    private var ghostOvertakeTracker = ATHLTHGhostLeadTracker()
    private var ghostFinalPhaseAnnounced = false
    private var lastLiveGhostConnectionText: String?
    private var lastGhostMapPublishedAt: Date?
    private var ghostLastTrustedCourseMeters: Double?
    private var ghostLastTrustedCourseElapsed: TimeInterval?
    private var ghostOffRoute = false
    /// The Ghost clock begins at the route's main section, not at the
    /// HealthKit recording start when a route warm-up is enabled.
    private var ghostMainStartElapsedTime: TimeInterval? = nil
    private var ghostReentryReliableSamples = 0
    private var ghostLastAnnouncedGapPercent: Double?
    private var ghostLastGapAlertAt: Date?
    private var lastRouteNavigationMapPublishedAt: Date?
    private var lastSpokenRouteTurnIndex: Int?
    private var offRouteStartedAt: Date?
    private var systemPauseGate = ATHLTHSystemPauseGate()
    private var systemPausePromptTask: Task<Void, Never>?
    private var lastOffRouteAlertAt: Date?
    private var routeWasOff = false
    private var routeAlertArmed = false
    private var routeOnTrackSamples = 0
    private var targetViolationStartedAt: Date?
    private var lastTargetAlertAt: Date?
    private var targetWasOutside = false
    private var targetZoneSettledAt: Date?
    private var lastPositiveZoneID: Int?
    private var lastPositiveZoneAnnouncementAt: Date?
    private var measuredCoachZoneCandidate: Int?
    private var measuredCoachZoneStartedAt: Date?
    private var measuredCoachLastZoneAnnouncementAt: Date?
    private var lastLapElapsedTime: TimeInterval = 0
    private var lastLapDistanceMeters: Double = 0

    // GPS is a display/result fallback only. HealthKit remains the primary
    // distance source whenever it is delivering fresh workout statistics.
    private var gpsFallbackDistanceMeters: Double = 0
    private var lastAcceptedOutdoorLocation: CLLocation?
    private var outdoorResumeDate: Date?
    private var healthKitDistanceMeters: Double = 0
    private var healthKitDistanceLastUpdatedAt: Date?
    private var coachHeartRateSampleAt: Date?
    private var coachPaceSampleAt: Date?
    private let coachCadenceSensor = ATHLTHCoachCadenceSensor()
    private var lastGoalEncouragementAt: Date?

    /// The same sensor freshness gate used by live target alerts and coach.
    /// A disconnected/stale pulse must not be rendered as a live zone.
    var hasFreshHeartRate: Bool {
        ATHLTHCoachSensorFreshness.validHeartRate(
            heartRate,
            sampledAt: coachHeartRateSampleAt
        )
    }
    private var autoPauseDetector =
        OutdoorAutoPauseDetector()
    private var manualPauseActive = false

    private var capturedRouteLocations: [CLLocation] = []
    private var lastRenderedRouteLocation: CLLocation?
    private let recoveryDefaultsKey =
        "athlth.watch.activeWorkoutRecovery.v1"
    @Published private(set) var recoveryInProgress = false
    var hasWorkoutCheckpoint: Bool {
        UserDefaults.standard.object(forKey: recoveryDefaultsKey) != nil
    }

    /// Only HealthKit can confirm that a saved recording is still active.
    /// Use the delegate's recovery path, never start a replacement workout.
    func resumeCheckpointIfNeeded() async {
        guard ATHLTHWatchStartPreflightAdmissionPolicy.shouldProbeCheckpoint(
            idle: state == .idle, canPrepare: canAcceptPreparedWorkout(),
            hasCheckpoint: hasWorkoutCheckpoint
        ) else { return }
        await recoverActiveWorkout()
    }
    var prioritizesCheckpointRecovery: Bool {
        ATHLTHWatchStartPreflightAdmissionPolicy.prioritizesRecovery(
            idle: state == .idle, hasCheckpoint: hasWorkoutCheckpoint,
            recovering: recoveryInProgress, canPrepare: canAcceptPreparedWorkout()
        )
    }

    func reportPreparedLaunchUnavailable() {
        guard canAcceptPreparedWorkout() else { return }
        errorMessage = ATHLTHLocalization.choose(
            english: "The prepared workout is not ready. Check the workout on iPhone and try again.",
            norwegian: "Den klargjorte økten er ikke klar. Kontroller økten på iPhone og prøv igjen."
        )
    }

    @Published private(set) var activeSportCategory: ATHLTHSportCategory?
    private var workoutInitiatedLocallyOnWatch = false
    private let pendingRelayIdentityKey = "athlth.watch.pendingRemoteLaunch.v1"
    private let relayCompletionOutboxKey = "athlth.watch.remoteCompletionOutbox.v1"
    private var lastLiveRelayCompletionReplayAt: Date = .distantPast
    private var activeRelayRequestID: UUID?

    /// Persist the identity before replying to the iPhone. The Watch can
    /// then bind it to the next matching HealthKit start after a cold launch.
    /// This merely stages an ID and never creates a recording.
    func stageRemoteLaunchIdentity(_ identity: WatchRemoteLaunchIdentity) -> Bool {
        guard identity.isFresh(),
              identity.sportCategory == nil || identity.sportOwnerID == WatchRouteStore.shared.companionAccountID,
              state == .idle,
              workoutSession == nil,
              !recoveryInProgress,
              let data = try? JSONEncoder().encode(identity)
        else { return false }

        if let queued = pendingRemoteLaunchIdentity(),
           queued.isFresh(),
           queued.requestID != identity.requestID,
           queued.sportCategory == nil || identity.sportCategory == nil {
            return false
        }
        UserDefaults.standard.set(data, forKey: pendingRelayIdentityKey)
        return true
    }

    private func pendingRemoteLaunchIdentity() -> WatchRemoteLaunchIdentity? {
        guard let data = UserDefaults.standard.data(forKey: pendingRelayIdentityKey),
              let identity = try? JSONDecoder().decode(
                WatchRemoteLaunchIdentity.self, from: data
              ), identity.isFresh()
        else { return nil }
        return identity
    }
    private var strengthCommandJournal:
        [WatchStrengthCommand] = []

    /// Existing rest state and journal only; no additional timer, network or
    /// audio route. Read-only suggestions also work after offline confirmation.
    private var offeredLiveRestReviews = Set<ATHLTHLiveStrengthReview>()
    private var offeredLiveRestWorkoutID: UUID?
    private var liveRestQuestion: (offer: ATHLTHLiveStrengthReview.RestOffer, prompt: UUID)?

    var liveStrengthRestOffer: ATHLTHLiveStrengthReview.RestOffer? {
        guard audioCoachConfiguration.enabled, !coachSpeechPaused,
              let snapshot = strengthSession, let review = liveStrengthCoachReview else { return nil }
        return ATHLTHLiveStrengthReview.RestOffer(snapshot: snapshot, kind: review)
    }

    func liveRestOfferIsCurrent(_ offer: ATHLTHLiveStrengthReview.RestOffer) -> Bool {
        guard state == .running, audioCoachConfiguration.enabled,
              audioCoachConfiguration.shouldOfferStrengthLiveSuggestions, !coachSpeechPaused,
              !strengthActionPending, let snapshot = strengthSession,
              motionHeadOwnerID != nil, shouldSpeakLocally(priority: .routineCoach) else { return false }
        return offer.permitsResponse(snapshot: snapshot, kind: liveStrengthCoachReview, at: Date())
    }

    /// Share the existing speech-completion token with Motion. Respect the
    /// voice owner; do not seize the AirPods or duplicate iPhone speech.
    func speakLiveRestOffer(_ offer: ATHLTHLiveStrengthReview.RestOffer,
                            headAnswers: Bool, doubleTap: Bool) -> UUID? {
        guard liveRestOfferIsCurrent(offer), offer.permitsStart(at: Date()),
              shouldSpeakLocally(priority: .routineCoach),
              motionHeadQuestion == nil, !speechSynthesizer.isSpeaking,
              audioCoachActivationTask == nil else { return nil }
        if offeredLiveRestWorkoutID != offer.review.workoutID {
            offeredLiveRestWorkoutID = offer.review.workoutID
            offeredLiveRestReviews.removeAll()
        }
        guard !offeredLiveRestReviews.contains(where: {
            $0.workoutID == offer.review.workoutID && $0.exerciseIndex == offer.review.exerciseIndex &&
            $0.setIndex == offer.review.setIndex
        }) else { return nil }

        let english = headAnswers ? "Add 30 seconds of rest? Nod for yes, shake for no." :
            doubleTap ? "Add 30 seconds of rest? Double tap to accept." :
            "Consider 30 more seconds of rest."
        let norwegian = headAnswers ? "Vil du ha 30 sekunder ekstra pause? Nikk for ja, rist for nei." :
            doubleTap ? "Vil du ha 30 sekunder ekstra pause? Dobbelttrykk for ja." :
            "Vurder 30 sekunder ekstra pause."
        let before = audioCoachActivationGeneration
        speak(coachPhrase(english: english, norwegian: norwegian), priority: .routineCoach,
              rememberForReplay: false, deadline: Date().addingTimeInterval(2))
        guard before != audioCoachActivationGeneration else { return nil }
        offeredLiveRestReviews.insert(offer.review)
        let id = UUID()
        motionCueGeneration = audioCoachActivationGeneration
        motionHeadQuestion = (id, audioCoachActivationGeneration, nil, false)
        liveRestQuestion = (offer, id)
        return id
    }

    func cancelLiveRestOffer(_ prompt: UUID) {
        guard liveRestQuestion?.prompt == prompt else { return }
        liveRestQuestion = nil
        cancelMotionHeadQuestion(prompt)
    }

    /// Consume the exact offer before issuing the existing durable add-rest
    /// command. Both a head response and a hand shortcut use this entry point.
    func acceptLiveRestOffer(_ offer: ATHLTHLiveStrengthReview.RestOffer, prompt: UUID) {
        guard let pending = liveRestQuestion, pending.prompt == prompt, pending.offer == offer,
              liveRestOfferIsCurrent(offer), motionHeadQuestionFinished(prompt) else { return }
        cancelLiveRestOffer(prompt)
        addStrengthRest(seconds: ATHLTHLiveStrengthReview.RestOffer.addedSeconds)
    }

    var liveStrengthCoachReview: ATHLTHLiveStrengthReview.Kind? {
        guard audioCoachConfiguration.shouldOfferStrengthLiveSuggestions, state == .running,
              let snapshot = strengthSession, ATHLTHLiveStrengthReview.eligible(snapshot),
              let deadline = snapshot.restEndsAt, deadline > Date() else { return nil }
        if let review = snapshot.liveCoachReview, review.matches(snapshot) { return review.kind }
        return ATHLTHLiveStrengthReview.fromConfirmedCommands(snapshot, journal: strengthCommandJournal)?.kind
    }

    private override init() {
        super.init()
        locationManager.delegate = self
        speechSynthesizer.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 3
        locationManager.activityType = .fitness
    }

    /// Only the original recorder's fresh, reliable course position can
    /// propose a rejoin point. This never changes the planned course.
    func walkingRecoveryDirectionsRequest() -> WatchWalkingDirectionsRequest? {
        guard let route = plannedRoute,
              let location = lastAcceptedOutdoorLocation,
              let index = routeNavigationNearestPointIndex,
              plannedRouteLocations.indices.contains(index),
              isActive, usesOutdoorGPS,
              state == .running || state == .paused,
              let deviation = routeDeviationMeters, deviation.isFinite,
              (0...25).contains(location.horizontalAccuracy),
              ATHLTHCoachSensorFreshness.isFresh(sampledAt: location.timestamp, maximumAge: 10),
              max(0, deviation - location.horizontalAccuracy) > routeAlertConfiguration.deviationMeters
        else { return nil }
        let request = WatchWalkingDirectionsRequest(destination: plannedRouteLocations[index].coordinate,
            isRecovery: true, workoutRouteID: route.id)
        return request.isValid ? request : nil
    }

    func isWalkingRecoveryRequestRelevant(_ request: WatchWalkingDirectionsRequest) -> Bool {
        guard let current = walkingRecoveryDirectionsRequest(),
              current.workoutRouteID == request.workoutRouteID else { return false }
        let a = CLLocation(latitude: current.destination.latitude, longitude: current.destination.longitude)
        let b = CLLocation(latitude: request.destination.latitude, longitude: request.destination.longitude)
        return a.distance(from: b) <= 75
    }

    var routeNavigationCoordinate: CLLocationCoordinate2D? {
        guard let routeNavigationLatitude, let routeNavigationLongitude else { return nil }
        let point = CLLocationCoordinate2D(latitude: routeNavigationLatitude, longitude: routeNavigationLongitude)
        return CLLocationCoordinate2DIsValid(point) ? point : nil
    }

    /// The ghost's place on the route. Never an old position.
    var ghostMapCoordinate: CLLocationCoordinate2D? {
        guard ghostRaceTitle != nil, let ghostMapLatitude, let ghostMapLongitude, let updated = ghostMapUpdatedAt,
              state != .running || abs(updated.timeIntervalSinceNow) <= 25 else { return nil }
        return CLLocationCoordinate2D(latitude: ghostMapLatitude, longitude: ghostMapLongitude)
    }

    var plannedRouteCoordinates: [CLLocationCoordinate2D] { plannedRouteLocations.map(\.coordinate) }

    var routeNavigationWindow: ATHLTHRouteWindow {
        ATHLTHRouteWindow.make(route: plannedRouteCoordinates, cumulativeMeters: plannedRouteCumulativeMeters,
                               nearestIndex: routeNavigationNearestPointIndex ?? 0)
    }

    /// The route waits until the warm-up is over.
    var isWaitingForRouteStart: Bool {
        structuredRunningWorkout?.deferRouteUntilMain == true && (structuredStepIndex == 0 || awaitingMainStart)
    }

    var isOffPlannedRoute: Bool {
        guard let deviation = routeDeviationMeters, deviation.isFinite else { return false }
        return deviation > routeAlertConfiguration.deviationMeters
    }

    var isRouteNavigationStale: Bool {
        guard state == .running, !automaticPauseActive, let updated = lastRouteNavigationMapPublishedAt else { return false }
        return Date().timeIntervalSince(updated) > 20
    }

    var routeNavigationCue: ATHLTHRouteNavigationCue.Instruction? {
        guard let index = routeNavigationNearestPointIndex,
              let latitude = routeNavigationLatitude,
              let longitude = routeNavigationLongitude,
              let deviation = routeDeviationMeters,
              plannedRouteLocations.count >= 2 else { return nil }
        let route = plannedRouteLocations.map(\.coordinate)
        // The way back is shown also when spoken route alerts are off.
        if isOffPlannedRoute {
            return ATHLTHRouteNavigationCue.recovery(
                user: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                courseDegrees: routeNavigationCourseDegrees,
                route: route,
                nearestIndex: index,
                deviationMeters: deviation
            )
        }
        return ATHLTHRouteNavigationCue.nextTurn(
            route: route, nearestIndex: index,
            cumulativeMeters: plannedRouteCumulativeMeters,
            progressMeters: routeProgressPercent.map { $0 / 100 * plannedRouteGeometryMeters }
        )
    }

    /// A second, visible finish action is shown only near the real route
    /// endpoint, with reliable GPS and meaningful course progression.
    /// Never treat simply being near the starting location as completion.
    var isNearVerifiedRouteFinish: Bool {
        guard isActive, usesOutdoorGPS,
              (state == .running || state == .paused),
              let route = plannedRoute,
              let finish = route.points.max(by: { $0.sequence < $1.sequence }),
              let current = lastAcceptedOutdoorLocation
        else { return false }
        let finishLocation = CLLocation(
            latitude: finish.latitude, longitude: finish.longitude
        )
        return ATHLTHWatchFinishAccessPolicy.shouldShowRouteFinish(
            routeProgressPercent: routeProgressPercent,
            routeRemainingMeters: routeRemainingMeters,
            recordedRouteMeters: max(
                distanceMeters - routeLegDistanceOffsetMeters, 0
            ),
            expectedRouteMeters: max(route.distanceKilometers * 1_000, 0),
            metersFromFinish: current.distance(from: finishLocation),
            gpsHorizontalAccuracy: current.horizontalAccuracy,
            gpsAgeSeconds: Date().timeIntervalSince(current.timestamp),
            workoutElapsedSeconds: elapsedTime,
            inWarmup: structuredRunningWorkout?.deferRouteUntilMain == true &&
                structuredStepIndex == 0,
            awaitingMainStart: awaitingMainStart
        )
    }

    var canRunBackToStart: Bool {
        guard isActive, !returningToRouteStart,
              let route = plannedRoute, route.points.count >= 2,
              let remaining = routeRemainingMeters, remaining <= 125,
              let progress = routeProgressPercent, progress >= 85,
              let latitude = routeNavigationLatitude,
              let longitude = routeNavigationLongitude else { return false }
        // Geometry is already sorted and prepared when the route changes.
        // Do not sort thousands of route points for each live view/snapshot.
        guard let startPoint = plannedRouteLocations.first,
              let finishPoint = plannedRouteLocations.last else { return false }
        let current = CLLocation(latitude: latitude, longitude: longitude)
        return startPoint.distance(from: finishPoint) > 60 &&
            current.distance(from: finishPoint) <= 100
    }

    func startReturnToRouteStart() {
        guard canRunBackToStart, let original = plannedRoute else { return }
        let reversed = original.points
            .sorted { $0.sequence < $1.sequence }
            .reversed()
            .enumerated()
            .map { offset, point in
                WatchRoutePoint(latitude: point.latitude, longitude: point.longitude,
                                altitude: point.altitude, sequence: offset)
            }
        let trip = WatchRouteTransfer(
            id: UUID(),
            comparisonRouteID: nil,
            title: ATHLTHLocalization.choose(
                english: "Return to start", norwegian: "Tilbake til start"
            ),
            distanceKilometers: original.distanceKilometers,
            elevationGainMeters: nil,
            points: reversed,
            updatedAt: Date()
        )
        // Keep the HealthKit workout running. Only navigation changes;
        // ghost progress on the original A–B course is no longer comparable.
        disableGhostDuringWorkout()
        routeLegDistanceOffsetMeters = distanceMeters
        returningToRouteStart = true
        configurePlannedRoute(trip)
        lastSpokenRouteTurnIndex = nil
        deliverWorkoutAlert(
            english: "Returning to start. Follow the route in reverse.",
            norwegian: "Vi løper tilbake til start. Følg ruten motsatt vei.",
            delivery: routeAlertConfiguration.delivery,
            haptic: .success,
            priority: .routeCritical
        )
    }

    func disableGhostDuringWorkout() {
        guard ghostRaceConfiguration != nil else { return }
        configureGhostRace(nil)
        guard let workoutSession, let startedAt,
              let payload = try? JSONEncoder().encode(
                ATHLTHGhostDisableDuringWorkout(
                    workoutStartedAt: startedAt,
                    requestedAt: Date()
                )
              ) else { return }
        Task { @MainActor in
            try? await workoutSession.sendToRemoteWorkoutSession(data: payload)
        }
    }

    func configureCalendarSessionID(_ workoutID: UUID?) {
        guard !isActive else { return }
        plannedCalendarSessionID = workoutID
    }

    func configurePlannedRoute(
        _ route: WatchRouteTransfer?
    ) {
        cachePlannedRouteGeometry(route)
        lastSpokenRouteTurnIndex = nil

        publish {
            self.plannedRoute = route
            self.routeProgressPercent =
                route == nil ? nil : 0
            self.routeRemainingMeters =
                route.map {
                    max(
                        $0.distanceKilometers * 1_000,
                        0
                    )
                }
            self.routeDeviationMeters = nil
            self.routeDistanceToStartMeters = nil
        }

        persistWorkoutRecoveryState()
    }

    func configureAudioCoach(
        _ configuration: WatchAudioCoachConfiguration
    ) {
        let wasEnabled =
            audioCoachConfiguration.enabled

        var effective = configuration.deliveryConfiguration
        // Keep the athlete's output choice even if delivery normalization
        // strips transport-only fields from older serialized settings.
        effective.outputPreference = configuration.outputPreference
        if workoutInitiatedLocallyOnWatch,
           effective.outputPreference == nil,
           (kind == .running || kind == .walking || kind == .strength) {
            effective.outputPreference = .automatic
        }
        // Durable and immediate WatchConnectivity copies can arrive after
        // start. Identical configuration must not reset trigger deadlines.
        if isActive, effective == audioCoachConfiguration { return }
        if (!effective.shouldOfferStrengthLiveSuggestions || !effective.enabled),
           let question = liveRestQuestion {
            cancelLiveRestOffer(question.prompt)
        }
        publish {
            self.audioCoachConfiguration = effective
        }
        resetAudioCoachThresholds()
        persistWorkoutRecoveryState()
        if !effective.enabled ||
            !effective.shouldPreferIPhoneAudioWhenReachable ||
            !effective.shouldUseAcknowledgedVoiceLease {
            iPhoneVoiceLease.reset()
        }

        if !configuration.enabled {
            audioCoachReadyAnnouncedForWorkout = false
            strengthRestCoachTask?.cancel()
            strengthRestCoachTask = nil
            strengthStatusCoachTask?.cancel()
            strengthStatusCoachTask = nil
            audioCoachActivationTask?.cancel()
            audioCoachActivationTask = nil
            speechSynthesizer.stopSpeaking(at: .immediate)
            coachCueQueue.reset()
            coachSpeechPaused = false
            deactivateAudioCoachAudioSession()
            return
        }

        if !wasEnabled {
            audioCoachReadyAnnouncedForWorkout = false
        }

        if isActive {
            announceAudioCoachReadyIfNeeded()

            if currentStructuredRunningStep != nil {
                announceCurrentStructuredStep(
                    prefix: "Current"
                )
            }

            if let strengthSession {
                scheduleStrengthRestCoach(
                    strengthSession
                )
                scheduleStrengthStatusCoach()
            }
        }
    }

    func updateAudioCoachDuringWorkout(
        _ configuration: WatchAudioCoachConfiguration
    ) {
        let wasEnabled = audioCoachConfiguration.enabled
        let priorStatusInterval = wasEnabled
            ? audioCoachConfiguration.strengthStatusIntervalSeconds
            : nil

        var effective = configuration.deliveryConfiguration
        // Keep the athlete's output choice even if delivery normalization
        // strips transport-only fields from older serialized settings.
        effective.outputPreference = configuration.outputPreference
        if workoutInitiatedLocallyOnWatch,
           effective.outputPreference == nil,
           (kind == .running || kind == .walking || kind == .strength) {
            effective.outputPreference = .automatic
        }
        if (!effective.shouldOfferStrengthLiveSuggestions || !effective.enabled),
           let question = liveRestQuestion {
            cancelLiveRestOffer(question.prompt)
        }
        publish {
            self.audioCoachConfiguration = effective
        }

        resetAudioCoachThresholds()
        persistWorkoutRecoveryState()
        if !effective.enabled ||
            !effective.shouldPreferIPhoneAudioWhenReachable ||
            !effective.shouldUseAcknowledgedVoiceLease {
            iPhoneVoiceLease.reset()
        }

        if !configuration.enabled {
            audioCoachReadyAnnouncedForWorkout = false
            strengthRestCoachTask?.cancel()
            strengthRestCoachTask = nil
            strengthStatusCoachTask?.cancel()
            strengthStatusCoachTask = nil
            speechSynthesizer.stopSpeaking(at: .immediate)
            coachCueQueue.reset()
            coachSpeechPaused = false
            deactivateAudioCoachAudioSession()
        } else {
            if !wasEnabled {
                audioCoachReadyAnnouncedForWorkout = false
            }
            if kind == .strength {
                let updatedInterval = configuration.strengthStatusIntervalSeconds
                if !wasEnabled || priorStatusInterval != updatedInterval {
                    strengthStatusCoachTask?.cancel()
                    strengthStatusCoachTask = nil
                    scheduleStrengthStatusCoach()
                }
            }
            announceAudioCoachReadyIfNeeded()
        }
    }

    func configureRunningWorkout(
        _ workout: WatchRunningWorkoutTransfer
    ) {
        ghostMainStartElapsedTime = nil
        publish {
            self.structuredRunningWorkout =
                workout.steps.isEmpty ? nil : workout
            self.treadmillInclinePercent =
                workout.treadmillInclinePercent
            self.treadmillTargetPaceSecondsPerKilometer = nil
            let speed = ATHLTHBeltSpeedPolicy.speed(
                forPace: workout.steps.first?.targetPaceMinSecondsPerKilometer
            ) ?? workout.initialBeltSpeedKilometersPerHour
            self.beltSpeedKilometersPerHour =
                workout.treadmillInclinePercent != nil ? speed : nil
            self.beltSpeedTimeline = speed.map {
                [WatchBeltSpeedPoint(
                    activeElapsedSeconds: elapsedTime,
                    kilometersPerHour: $0
                )]
            } ?? []
            let presets = workout.quickBeltSpeedsKilometersPerHour?.filter {
                $0.isFinite && (0.1...30).contains($0)
            } ?? []
            self.quickBeltSpeedsKilometersPerHour = presets.isEmpty
                ? [6, 8, 10, 12] : presets
            self.structuredStepIndex = 0
            self.awaitingMainStart = false

            if let routeAlerts = workout.routeAlerts {
                self.routeAlertConfiguration =
                    routeAlerts
            }

            self.targetAlertConfiguration =
                workout.targetAlerts
            self.automaticPauseEnabled =
                workout.autoPauseEnabled ?? false
            self.liveTargetStatus = nil
        }

        // A recovery step belongs to the same HealthKit recording.
        // Optional auto-pause only applies to unstructured run/walk sessions.
        autoPauseDetector.reset(
            enabled: ATHLTHWorkoutHealthKitContinuityPolicy.mayAutoPause(
                kind: .running,
                hasStructuredIntervals: !workout.steps.isEmpty
            ) && (workout.autoPauseEnabled ?? false)
        )
        if !isActive { manualPauseActive = false }
        if !workout.steps.isEmpty && automaticPauseActive && !manualPauseActive {
            automaticPauseActive = false
            workoutSession?.resume()
        }
        structuredStepStartElapsedTime = elapsedTime
        structuredStepStartDistanceMeters = distanceMeters
        structuredWorkoutComplete = false
        recordedStructuredRunSteps = []
        climbByStep = [:]
        recordedStructuredRunMinutes = []
        soloGhostTrack = []
        lastIntervalProgressCueKey = nil
        lastIntervalWarningCueKey = nil
        offRouteStartedAt = nil
        lastOffRouteAlertAt = nil
        routeWasOff = false
        routeAlertArmed = false
        routeOnTrackSamples = 0
        targetViolationStartedAt = nil
        lastTargetAlertAt = nil
        targetWasOutside = false
        persistWorkoutRecoveryState()

        if isActive,
           !workout.steps.isEmpty {
            announceCurrentStructuredStep(prefix: "Starting")
        }
    }

    /// Use the same HKWorkoutSession for a running interval added from the
    /// iPhone. Existing route, pulse, distance, completed steps and elapsed
    /// time are preserved. No second workout is started on Apple Watch.
    /// Queue intervals on the SAME live Watch HealthKit recording.
    /// When the runner is currently free, an OPEN phase preserves every
    /// original minute and meter until an explicit Next/Start interval tap.
    private var canBeginLiveExerciseTransition: Bool {
        guard state == .running,
              ATHLTHRunningWorkoutAppendPolicy.supportsLiveAppend(kind),
              plannedCalendarSessionID == nil, plannedRoute == nil,
              ghostRaceConfiguration == nil, ghostRaceTitle == nil,
              liveSurfaceContext.challenge == nil, liveSurfaceContext.liveGhost == nil,
              structuredRunningWorkout?.sourceWorkoutID == nil,
              structuredRunningWorkout?.soloGhostRace != true,
              structuredRunningWorkout?.intervalGhostConfiguration == nil
        else { return false }
        return ATHLTHRunningWorkoutAppendPolicy.canBeginLiveTransition(
            steps: structuredRunningWorkout?.steps ?? [], index: structuredStepIndex,
            complete: structuredWorkoutComplete, awaitingStart: awaitingMainStart)
    }

    /// Freeze the completed free stage using recorder evidence. The original
    /// HKWorkoutSession keeps running and the open recovery stage counts time.
    private func beginLiveExerciseTransition(expectedIndex: Int?) {
        guard canBeginLiveExerciseTransition, expectedIndex == structuredStepIndex,
              elapsedTime.isFinite, elapsedTime >= 0,
              distanceMeters.isFinite, distanceMeters >= 0 else { return }
        var plan = structuredRunningWorkout ?? WatchRunningWorkoutTransfer(
            title: kind.title, steps: [])
        if plan.steps.isEmpty {
            plan.steps = [ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(walking: kind == .walking)]
            structuredStepStartElapsedTime = 0
            structuredStepStartDistanceMeters = 0
        }
        guard plan.steps.indices.contains(structuredStepIndex),
              !recordedStructuredRunSteps.contains(where: { $0.index == structuredStepIndex })
        else { return }
        let current = plan.steps[structuredStepIndex]
        let seconds = max(0, elapsedTime - structuredStepStartElapsedTime)
        let meters = max(0, distanceMeters - structuredStepStartDistanceMeters)
        recordedStructuredRunSteps.append(ATHLTHRecordedRunningStep(
            index: structuredStepIndex, title: current.title, phase: current.phase,
            activeSeconds: seconds, distanceMeters: meters
        ))
        plan.steps.append(ATHLTHRunningWorkoutAppendPolicy.transitionStage())
        let recoveryIndex = plan.steps.count - 1
        plan.sourceWorkoutID = nil
        structuredStepStartElapsedTime = elapsedTime
        structuredStepStartDistanceMeters = distanceMeters
        autoPauseDetector.reset(enabled: false)
        automaticPauseActive = false
        targetViolationStartedAt = nil
        lastTargetAlertAt = nil
        targetWasOutside = false
        publish {
            self.structuredRunningWorkout = plan
            self.structuredStepIndex = recoveryIndex
            self.awaitingMainStart = false
            self.liveTargetStatus = nil
        }
        persistWorkoutRecoveryState()
        Task { @MainActor [weak self] in await self?.sendLiveSnapshot(force: true) }
    }

    /// Identity of the active native picker; never permit a sheet opened in
    /// one workout to change a later workout or an already advanced stage.
    struct NativeEnduranceAddContext: Identifiable, Equatable {
        let startedAt: Date
        let workoutID: UUID?
        let stepIndex: Int
        let kind: WatchWorkoutKind

        var id: Date { startedAt }
    }

    private var canEditNativeEnduranceParts: Bool {
        state == .running &&
        ATHLTHRunningWorkoutAppendPolicy.supportsLiveAppend(kind) &&
        plannedCalendarSessionID == nil && plannedRoute == nil &&
        ghostRaceConfiguration == nil && ghostRaceTitle == nil &&
        liveSurfaceContext.challenge == nil && liveSurfaceContext.liveGhost == nil &&
        structuredRunningWorkout?.sourceWorkoutID == nil &&
        structuredRunningWorkout?.soloGhostRace != true &&
        structuredRunningWorkout?.intervalGhostConfiguration == nil
    }

    var nativeEnduranceAddContext: NativeEnduranceAddContext? {
        guard canEditNativeEnduranceParts, let startedAt else { return nil }
        let inOpenTransition = currentStructuredRunningStep?.isLiveExerciseTransition == true &&
            nextStructuredRunningStep == nil && !structuredWorkoutComplete && !awaitingMainStart
        guard canBeginLiveExerciseTransition || inOpenTransition else { return nil }
        return NativeEnduranceAddContext(startedAt: startedAt, workoutID: activeWorkoutIdentity,
                                         stepIndex: structuredStepIndex, kind: kind)
    }

    var canStartNativeQueuedEndurancePart: Bool {
        guard canEditNativeEnduranceParts, !structuredWorkoutComplete, !awaitingMainStart,
              let step = currentStructuredRunningStep, nextStructuredRunningStep != nil
        else { return false }
        return step.measure == .open &&
            (step.phase == "free" || step.isLiveExerciseTransition == true)
    }

    func startNativeQueuedEndurancePart() {
        guard canStartNativeQueuedEndurancePart else { return }
        advanceStructuredRunningWorkoutManually()
    }

    /// Only append steps to the existing recorder. In particular, a recipe
    /// does not replace the workout's route, equipment, coach or ownership.
    func queueNativeEndurancePart(_ addition: WatchRunningWorkoutTransfer,
                                  for context: NativeEnduranceAddContext) -> Bool {
        guard context == nativeEnduranceAddContext else { return false }
        let steps = ATHLTHRunningWorkoutAppendPolicy.stepsAfterExistingFreeRun(addition.steps)
        let priorCount = structuredRunningWorkout?.steps.count ?? 0
        let freeStepCount = currentStructuredRunningStep == nil ? 1 : 0
        guard priorCount + freeStepCount + steps.count <= 150 else { return false }
        appendRunningPart(WatchRunningWorkoutTransfer(title: addition.title, steps: steps),
                          startNow: false, commandID: nil,
                          requestedWorkoutStart: context.startedAt)
        return (structuredRunningWorkout?.steps.count ?? 0) > priorCount
    }

    private func appendRunningPart(
        _ addition: WatchRunningWorkoutTransfer,
        startNow: Bool,
        commandID: UUID?,
        requestedWorkoutStart: Date?
    ) {
        guard ATHLTHRunningWorkoutAppendPolicy.supportsLiveAppend(kind),
              state == .running,
              let startedAt,
              let requestedWorkoutStart,
              abs(requestedWorkoutStart.timeIntervalSince(startedAt)) < 5 else {
            return
        }

        if let commandID, appliedRunningAppendCommands.contains(commandID) {
            return
        }

        let hasActivePart =
            currentStructuredRunningStep != nil && !structuredWorkoutComplete
        guard currentStructuredRunningStep?.isLiveExercisePause != true else { return }
        let startNow = currentStructuredRunningStep?.isLiveExerciseTransition == true ? false : startNow
        var upcoming = addition
        // Reserve the transition marker for recorder-created stages.
        guard upcoming.steps.allSatisfy({ $0.isLiveExerciseTransition != true && $0.isLiveExercisePause != true }) else { return }
        if currentStructuredRunningStep?.isLiveExerciseTransition == true,
           upcoming.steps.count == 1, upcoming.steps.first?.phase == "free",
           nextStructuredRunningStep != nil { return }
        if !hasActivePart && !startNow {
            upcoming.steps =
                ATHLTHRunningWorkoutAppendPolicy.stepsAfterExistingFreeRun(
                    upcoming.steps
                )
        }
        guard ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: hasActivePart,
            startNow: startNow,
            steps: upcoming.steps
        ) else { return }

        let priorSteps = structuredRunningWorkout?.steps ?? []
        if priorSteps.contains(where: { $0.isLiveExerciseTransition == true }),
           priorSteps.count + upcoming.steps.count > 150 { return }
        if !hasActivePart && !startNow {
            // A previously completed interval program remains in recorded
            // evidence. Add a new free portion instead of restarting it.
            let freeStep =
                ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(walking: kind == .walking)
            let queuedSteps = priorSteps + [freeStep] + upcoming.steps
            // Keep the original sport/route/coach settings, even when the
            // quick-start payload originally contained zero steps.
            upcoming = structuredRunningWorkout ?? upcoming
            upcoming.steps = queuedSteps
            upcoming.sourceWorkoutID = nil
            if priorSteps.isEmpty {
                // The full free portion begins with this HealthKit recording.
                structuredStepStartElapsedTime = 0
                structuredStepStartDistanceMeters = 0
            } else {
                // This free portion starts after an older structured program.
                structuredStepStartElapsedTime = elapsedTime
                structuredStepStartDistanceMeters = distanceMeters
            }
            publish {
                self.structuredRunningWorkout = upcoming
                self.structuredStepIndex = priorSteps.count
                self.awaitingMainStart = false
            }
        } else if var existing = structuredRunningWorkout {
            existing.steps.append(contentsOf: upcoming.steps)
            existing.sourceWorkoutID = nil
            publish { self.structuredRunningWorkout = existing }
        } else {
            publish { self.structuredRunningWorkout = upcoming }
            structuredStepStartElapsedTime = elapsedTime
            structuredStepStartDistanceMeters = distanceMeters
            publish { self.structuredStepIndex = 0 }
        }

        structuredWorkoutComplete = false
        targetViolationStartedAt = nil
        lastTargetAlertAt = nil
        targetWasOutside = false

        if let commandID {
            if appliedRunningAppendCommands.count > 100 {
                appliedRunningAppendCommands.removeAll()
            }
            appliedRunningAppendCommands.insert(commandID)
        }
        persistWorkoutRecoveryState()
        if !hasActivePart && startNow {
            announceCurrentStructuredStep(prefix: "Starting")
        }
        Task { @MainActor [weak self] in
            await self?.sendLiveSnapshot(force: true)
        }
    }

    /// Timestamped athlete-entered belt speed; never claimed as sensor pace.
    func setBeltSpeedKilometersPerHour(_ speed: Double) {
        guard kind == .running,
              treadmillInclinePercent != nil,
              speed.isFinite, (0.1...30).contains(speed) else { return }
        let rounded = (speed * 10).rounded() / 10
        guard beltSpeedKilometersPerHour != rounded else { return }
        publish {
            self.beltSpeedKilometersPerHour = rounded
            self.beltSpeedTimeline.append(WatchBeltSpeedPoint(
                activeElapsedSeconds: max(0, elapsedTime),
                kilometersPerHour: rounded
            ))
        }
        persistWorkoutRecoveryState()
        Task { @MainActor [weak self] in
            await self?.sendLiveSnapshot(force: true)
        }
    }

    func setTreadmillTargetPaceSecondsPerKilometer(_ seconds: Double) {
        guard kind == .running,
              seconds.isFinite, (120...1200).contains(seconds) else { return }
        publish {
            self.treadmillTargetPaceSecondsPerKilometer =
                (seconds / 5).rounded() * 5
        }
        persistWorkoutRecoveryState()
        Task { @MainActor [weak self] in
            await self?.sendLiveSnapshot(force: true)
        }
    }

    func setTreadmillInclinePercent(
        _ percent: Double
    ) {
        guard treadmillInclinePercent != nil else {
            return
        }

        let value =
            min(
                max(
                    (percent * 2).rounded() / 2,
                    0
                ),
                20
            )

        publish {
            self.treadmillInclinePercent =
                value

            if var workout =
                    self.structuredRunningWorkout {
                workout.treadmillInclinePercent =
                    value
                self.structuredRunningWorkout =
                    workout
            }
        }

        persistWorkoutRecoveryState()

        Task { @MainActor [weak self] in
            await self?.sendLiveSnapshot(
                force: true
            )
        }
    }

    func configureGhostRace(
        _ ghost: WatchGhostRaceTransfer?
    ) {
        ghostRaceConfiguration = ghost
        resetGhostAnnouncementThresholds(
            audio: ghost?.audio
        )

        publish {
            self.ghostRaceTitle =
                ghost?.opponentName ??
                ghost?.title
            self.ghostDistanceDeltaMeters = nil
            self.ghostTimeDeltaSeconds = nil
            self.ghostMapUserLatitude = nil
            self.ghostMapUserLongitude = nil
            self.ghostMapLatitude = nil
            self.ghostMapLongitude = nil
            self.ghostMapRevision = 0
            self.ghostMapUpdatedAt = nil
            self.ghostComparisonUpdatedAt = nil
        }

        persistWorkoutRecoveryState()
    }

    private func resetGhostAnnouncementThresholds(
        audio:
            WatchGhostRaceAudioConfiguration?
    ) {
        lastGhostAnnouncedLeadMeters = nil
        lastGhostLeadAlertAt = nil
        lastGhostLeadSign = 0
        ghostOvertakeTracker.reset()
        ghostFinalPhaseAnnounced = false
        lastLiveGhostConnectionText = nil
        lastGhostMapPublishedAt = nil
        ghostLastTrustedCourseMeters = nil
        ghostLastTrustedCourseElapsed = nil
        ghostOffRoute = false
        ghostMainStartElapsedTime = nil
        ghostReentryReliableSamples = 0
        ghostLastAnnouncedGapPercent = nil
        ghostLastGapAlertAt = nil
        lastRouteNavigationMapPublishedAt = nil

        if let interval =
                audio?.distanceIntervalMeters,
           interval > 0 {
            nextGhostDistanceAnnouncementMeters =
                (
                    floor(
                        max(distanceMeters, 0) /
                        interval
                    ) + 1
                ) * interval
        } else {
            nextGhostDistanceAnnouncementMeters =
                nil
        }

        if let interval =
                audio?.timeIntervalSeconds,
           interval > 0 {
            nextGhostTimeAnnouncementSeconds =
                (
                    floor(
                        max(elapsedTime, 0) /
                        interval
                    ) + 1
                ) * interval
        } else {
            nextGhostTimeAnnouncementSeconds =
                nil
        }
    }

    private func ghostAudioConfiguration(
        from context:
            ATHLTHLiveGhostAudioContext?
    ) -> WatchGhostRaceAudioConfiguration? {
        guard let context else {
            return nil
        }

        let periodic =
            WatchAlertDelivery(
                rawValue:
                    context
                        .periodicDeliveryRawValue
            ) ?? .voice
        let lead =
            WatchAlertDelivery(
                rawValue:
                    context
                        .leadChangeDeliveryRawValue
            ) ?? .haptic
        let important =
            WatchAlertDelivery(
                rawValue:
                    context
                        .importantLeadChangeDeliveryRawValue
            ) ?? .both

        return WatchGhostRaceAudioConfiguration(
            enabled: context.enabled,
            distanceIntervalMeters:
                context
                    .distanceIntervalMeters,
            timeIntervalSeconds:
                context
                    .timeIntervalSeconds,
            announceLeadChanges:
                context
                    .announceLeadChanges,
            leadChangeThresholdMeters:
                context
                    .leadChangeThresholdMeters,
            delivery: periodic,
            periodicDelivery: periodic,
            leadChangeDelivery: lead,
            importantLeadChangeDelivery:
                important,
            importantLeadChangeMeters:
                context
                    .importantLeadChangeMeters,
            statusDetailMode:
                context
                    .statusDetailModeRawValue
                    .flatMap(
                        GhostRaceStatusDetailMode
                            .init(rawValue:)
                    ),
            announceOvertakes:
                context
                    .announceOvertakes,
            finalPhaseEnabled:
                context
                    .finalPhaseEnabled,
            finalPhaseStartMeters:
                context
                    .finalPhaseStartMeters,
            liveConnectionAlerts:
                context
                    .liveConnectionAlerts
        )
    }

    // Location type is configured on the actual HealthKit session; .running
    // alone is not proof of an outdoor workout (e.g. treadmill sessions).
    var usesOutdoorGPS: Bool {
        switchedIndoorVenue == nil &&
            workoutSession?.workoutConfiguration.locationType == .outdoor
    }

    /// Live progress strictly relative to the current outdoor hybrid set.
    /// Never use total recorded workout distance as per-phase progress.
    var hybridDistanceProgressMeters: Double? {
        guard let anchor = hybridDistanceAnchor,
              let snapshot = strengthSession,
              anchor.matches(snapshot),
              ATHLTHHybridOutdoorRoutePolicy.mayCaptureStrengthRoute(
                  isOutdoor: usesOutdoorGPS,
                  isEmbeddedRunningInterval:
                      snapshot.isEmbeddedRunningInterval == true,
                  isResting: snapshot.isResting,
                  isExerciseComplete: snapshot.currentExerciseComplete,
                  isWorkoutRunning: state == .running,
                  isAutomaticallyPaused: automaticPauseActive
              )
        else { return nil }
        return anchor.measuredProgress(totalMeters: distanceMeters)
    }

    var hybridFreeRunningElapsedSeconds: Int? {
        guard let snapshot = strengthSession,
              let anchor = hybridDistanceAnchor, anchor.isFreePart == true,
              anchor.matches(snapshot) else { return nil }
        return anchor.activeDurationSeconds(workoutActiveSeconds: elapsedTime)
    }

    var averagePaceSecondsPerKilometer: TimeInterval? {
        ATHLTHRunningPace.average(
            elapsedSeconds: elapsedTime,
            distanceMeters: distanceMeters
        )
    }

    var currentStructuredStepElapsedTime: TimeInterval {
        if awaitingMainStart { return 0 }
        return max(
            elapsedTime -
            structuredStepStartElapsedTime,
            0
        )
    }

    var currentStructuredStepDistanceMeters: Double {
        if awaitingMainStart { return 0 }
        return max(
            distanceMeters -
            structuredStepStartDistanceMeters,
            0
        )
    }

    var nextStructuredRunningStep: WatchRunningWorkoutStep? {
        guard let workout = structuredRunningWorkout else {
            return nil
        }

        let index = structuredStepIndex + 1
        return workout.steps.indices.contains(index)
            ? workout.steps[index]
            : nil
    }

    var audioCoachConfigured: Bool {
        let configuration = audioCoachConfiguration

        return configuration.enabled ||
            configuration.distanceIntervalMeters != nil ||
            configuration.timeIntervalSeconds != nil ||
            configuration.announceDistance ||
            configuration.announceElapsedTime ||
            configuration.announceAveragePace ||
            configuration.announceClockTime ||
            configuration.announceHeartRate ||
            configuration.announceRemainingRouteDistance ||
            configuration.announceEstimatedRemainingRouteTime ||
            configuration.announceCurrentWorkoutStep ||
            configuration.announceRemainingStepTime ||
            configuration.announceRemainingStepDistance
    }

    func setAudioCoachEnabled(_ enabled: Bool) {
        guard audioCoachConfigured else {
            return
        }

        coachSpeechPaused = false
        coachCueQueue.reset()
        publish {
            self.audioCoachConfiguration.enabled = enabled
        }

        resetAudioCoachThresholds()

        persistWorkoutRecoveryState()

        if enabled {
            audioCoachReadyAnnouncedForWorkout = false
            announceAudioCoachReadyIfNeeded()

            if currentStructuredRunningStep != nil {
                announceCurrentStructuredStep(
                    prefix: "Current"
                )
            }
        } else {
            audioCoachReadyAnnouncedForWorkout = false
            audioCoachActivationTask?.cancel()
            audioCoachActivationTask = nil
            speechSynthesizer.stopSpeaking(at: .immediate)
            deactivateAudioCoachAudioSession()
        }
    }

    /// Keep Watch workout capture and haptics active while iPhone AI speaks.
    /// A local timeout restores voice if the phone disconnects unexpectedly.
    func setAIConversationVoiceSuppressed(_ suppress: Bool) {
        if suppress {
            guard isActive, !aiConversationVoiceSuppressed else { return }
            aiConversationVoiceSuppressed = true
            coachSpeechWasPausedBeforeAI = coachSpeechPaused
            setCoachSpeechPaused(true)
            aiConversationVoiceTimeoutTask?.cancel()
            aiConversationVoiceTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(310))
                guard !Task.isCancelled else { return }
                self?.setAIConversationVoiceSuppressed(false)
            }
            return
        }

        guard aiConversationVoiceSuppressed else { return }
        aiConversationVoiceSuppressed = false
        aiConversationVoiceTimeoutTask?.cancel()
        aiConversationVoiceTimeoutTask = nil
        if !coachSpeechWasPausedBeforeAI, isActive {
            setCoachSpeechPaused(false)
        }
        coachSpeechWasPausedBeforeAI = false
    }

    /// Silences only the voice, not recording or haptic alerts.
    func setCoachSpeechPaused(_ paused: Bool) {
        if aiConversationVoiceSuppressed && !paused { return }
        guard audioCoachConfiguration.enabled, isActive else {
            coachSpeechPaused = false
            return
        }
        guard coachSpeechPaused != paused else { return }
        coachSpeechPaused = paused
        if paused { coachCadenceSensor.stop() }
        coachCueQueue.reset()
        guidancePriorityGate.reset()
        if paused {
            pendingWatchCoachReplay = nil
            pendingLocalCoachEvent = nil
            audioCoachActivationGeneration = UUID()
            audioCoachActivationTask?.cancel()
            audioCoachActivationTask = nil
            speechSynthesizer.stopSpeaking(at: .immediate)
            deactivateAudioCoachAudioSession()
        }
    }

    /// A direct Watch tap should be spoken on the Watch, even when the
    /// paired iPhone normally owns automatic commentary.
    /// Run the actual configured coach voice pipeline while idle, never
    /// start a recording, change coach preferences or overwrite replay text.
    func runIdleAudioCoachDiagnostic() -> Bool {
        guard state == .idle, !isActive, audioCoachConfiguration.enabled,
              !coachSpeechPaused, !speechSynthesizer.isSpeaking,
              audioCoachActivationTask == nil else { return false }
        let event = ATHLTHCoachEvent(kind: .manualStatus, key: "diagnostic:" + UUID().uuidString,
                                     priority: .routineCoach, validFor: 12)
        speak(coachPhrase(english: "ATHLTH. Audio Coach test.", norwegian: "ATHLTH. Test av Audio Coach."),
              priority: .routineCoach, event: event, forceLocal: true,
              rememberForReplay: false, deadline: event.expiresAt)
        return audioCoachActivationTask != nil
    }

    func announceCoachStatusNow() {
        guard audioCoachConfiguration.enabled,
              !coachSpeechPaused,
              isActive
        else { return }

        let summary: String
        if kind == .strength, let strengthSession {
            let english = ATHLTHStrengthCoachStatusMessage.make(
                completedSets: strengthSession.completedSets,
                totalSets: strengthSession.totalSets,
                exerciseName: strengthSession.exerciseName,
                restEndsAt: strengthSession.restEndsAt,
                norwegian: false
            )
            let norwegian = ATHLTHStrengthCoachStatusMessage.make(
                completedSets: strengthSession.completedSets,
                totalSets: strengthSession.totalSets,
                exerciseName: strengthSession.exerciseName,
                restEndsAt: strengthSession.restEndsAt,
                norwegian: true
            )
            summary = coachPhrase(
                english: english,
                norwegian: norwegian
            )
        } else {
            summary = metricsAnnouncement
        }
        let spoken = summary.isEmpty
            ? coachPhrase(
                english: "Workout is active.",
                norwegian: "Treningen er aktiv."
            )
            : summary
        speak(
            spoken,
            priority: .structuredStep,
            event: ATHLTHCoachEvent(
                kind: .manualStatus,
                key: UUID().uuidString,
                priority: .structuredStep,
                validFor: 8
            ),
            forceLocal: true
        )
    }

    /// Replay only the recent message spoken by this Watch. iPhone-owned
    /// commentary is deliberately not claimed as Watch audio history.
    func replayLastCoachMessage() {
        guard canReplayLastCoachMessage,
              let phrase = coachReplayMemory.replayableText()
        else { return }

        speak(
            phrase,
            priority: .structuredStep,
            forceLocal: true,
            rememberForReplay: false
        )
    }

    func markLap() {
        guard kind == .running || kind == .walking,
              state == .running
        else {
            return
        }

        let lapNumber = lapCount + 1
        let lapElapsed =
            max(
                elapsedTime -
                    lastLapElapsedTime,
                0
            )
        let lapDistance =
            max(
                distanceMeters -
                    lastLapDistanceMeters,
                0
            )
        let averagePace:
            TimeInterval? =
            lapDistance >= 25 &&
            lapElapsed > 0
                ? lapElapsed /
                    (lapDistance / 1_000)
                : nil
        let now = Date()

        lapSummaries.append(
            WatchWorkoutLapSummary(
                number: lapNumber,
                endedAt: now,
                elapsedTime: lapElapsed,
                distanceMeters: lapDistance,
                averagePaceSecondsPerKilometer:
                    averagePace
            )
        )

        lapCount = lapNumber
        lastLapElapsedTime = elapsedTime
        lastLapDistanceMeters = distanceMeters
        currentLapElapsedTime = 0
        currentLapDistanceMeters = 0

        if let builder = workoutBuilder {
            let lapStart =
                min(
                    lapSummaries
                        .dropLast()
                        .last?
                        .endedAt ??
                    startedAt ??
                    now,
                    now
                )
            let event =
                HKWorkoutEvent(
                    type: .lap,
                    dateInterval:
                        DateInterval(
                            start: lapStart,
                            end: now
                        ),
                    metadata: [
                        "ATHLTHLapNumber":
                            lapNumber
                    ]
                )

            Task {
                do {
                    try await builder
                        .addWorkoutEvents(
                            [event]
                        )
                } catch {
                    await MainActor.run {
                        self.errorMessage =
                            ATHLTHLocalization.choose(english: "Lap was recorded in ATHLTH, but Apple Health couldn't attach the lap event: \(error.localizedDescription)", norwegian: "Runden er registrert i ATHLTH, men kunne ikke lagres i Apple Health: \(error.localizedDescription)")
                    }
                }
            }
        }

        persistWorkoutRecoveryState()
        WKInterfaceDevice.current().play(.click)
    }

    func configureStrengthSession(
        _ snapshot: WatchStrengthSessionSnapshot
    ) {
        let previous = strengthSession
        let activeID = kind == .strength && (isActive || state == .ending)
            ? (universalWorkoutID ?? previous?.workoutID) : nil
        guard ATHLTHStrengthWatchSnapshotAcceptance.matchesActiveWorkout(
            incomingID: snapshot.workoutID, activeWorkoutID: activeID
        ) else { return }

        guard ATHLTHStrengthWatchSnapshotAcceptance.shouldApply(
            incoming: snapshot, after: previous
        ) else { return }

        var accepted = snapshot
        // A delayed intermediate phone echo must not undo consecutive Crown ticks.
        if let pending = pendingStrengthReps {
            if pending.workoutID == snapshot.workoutID, pending.exercise == snapshot.exerciseIndex,
               pending.set == snapshot.setIndex, pending.name == snapshot.exerciseName,
               !snapshot.currentExerciseComplete, !snapshot.allExercisesComplete,
               pending.value != snapshot.draftReps, Date().timeIntervalSince(pending.changedAt) < 2 {
                accepted.draftReps = pending.value
            } else {
                pendingStrengthReps = nil
            }
        }
        if let pending = pendingStrengthWeight {
            if pending.workoutID != snapshot.workoutID || pending.exercise != snapshot.exerciseIndex ||
                pending.set != snapshot.setIndex || snapshot.currentExerciseComplete {
                pendingStrengthWeight = nil
            } else if abs(snapshot.draftWeightKilograms - pending.value) < 0.001 {
                pendingStrengthWeight = nil
            } else if Date().timeIntervalSince(pending.changedAt) < 2.0 {
                // Do not replace a just-edited 60 kg with an older 57.5 kg
                // while connectivity delivers the intermediate snapshot.
                accepted.draftWeightKilograms = pending.value
            } else {
                pendingStrengthWeight = nil
            }
        }
        publish {
            self.strengthSession = accepted
            self.strengthActionPending = false
        }

        scheduleStrengthRestHaptic(accepted)
        handleStrengthCoachTransition(
            from: previous,
            to: accepted
        )
        refreshStrengthTimedGoalHaptic()
        synchronizeHybridTreadmillSensors()
        persistWorkoutRecoveryState()
        if kind == .strength && mirroringActive {
            // Reflect iPhone-initiated exercise and rest changes immediately
            // on the lock screen rather than waiting for the next HR tick.
            Task { await sendLiveSnapshot(force: true) }
        }
    }

    /// A one-sided set counts both sides and the change on one clock.
    private func strengthTimerSeconds(_ snapshot: WatchStrengthSessionSnapshot) -> Int {
        let target = min(max(snapshot.draftDurationSeconds ?? 60, 15), 7_200)
        return snapshot.isUnilateral == true
            ? ATHLTHOneSidedExercise.timerSeconds(perSide: target) : target
    }

    private func strengthSecondsHeld(
        _ timer: WatchTimedStrengthCountdown, perSide: Bool, at date: Date
    ) -> Int {
        let held = Int(min(max(timer.elapsed(at: date).rounded(), 0), 14_405))
        guard perSide else { return min(held, 7_200) }
        return ATHLTHOneSidedExercise.recordedSecondsPerSide(
            elapsed: held,
            perSide: ATHLTHOneSidedExercise.perSideSeconds(timerSeconds: timer.targetSeconds)
        )
    }

    private func cancelStrengthSideChangeHaptics() {
        strengthSideChangeHapticTask?.cancel()
        strengthSideChangeHapticTask = nil
    }

    /// Tap when side 1 ends and again when side 2 starts.
    private func scheduleStrengthSideChangeHaptics(deadline: Date, timerSeconds: Int) {
        cancelStrengthSideChangeHaptics()
        let perSide = ATHLTHOneSidedExercise.perSideSeconds(timerSeconds: timerSeconds)
        let sideTwo = deadline.addingTimeInterval(-TimeInterval(perSide))
        let change = sideTwo.addingTimeInterval(
            -TimeInterval(ATHLTHOneSidedExercise.switchSeconds))
        strengthSideChangeHapticTask = Task { @MainActor in
            let taps: [(Date, WKHapticType)] = [(change, .notification), (sideTwo, .start)]
            for (moment, haptic) in taps {
                let delay = moment.timeIntervalSinceNow
                guard delay > 0 else { continue }
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                WKInterfaceDevice.current().play(haptic)
            }
        }
    }

    /// Schedule one Watch haptic at the *absolute* target deadline, not
    /// from the SwiftUI display refresh. This survives scrolling and does not
    /// require the user to look at the watch face.
    private func refreshStrengthTimedGoalHaptic() {
        guard let snapshot = strengthSession,
              snapshot.targetKindRaw == "time",
              !snapshot.isResting,
              !snapshot.currentExerciseComplete,
              let timer = snapshot.timedSetCountdown else {
            strengthTimedGoalHapticTask?.cancel()
            strengthTimedGoalHapticTask = nil
            strengthTimedGoalHapticScheduleKey = nil
            cancelStrengthSideChangeHaptics()
            // Reset when the active set is cleared or the workout advances.
            strengthTimedGoalHapticDeliveredKey = nil
            return
        }

        let setKey = "\(snapshot.workoutID.uuidString):\(snapshot.exerciseIndex):\(snapshot.setIndex)"
        guard strengthTimedGoalHapticDeliveredKey != setKey else { return }
        guard timer.isRunning, let resumedAt = timer.resumedAt else {
            strengthTimedGoalHapticTask?.cancel()
            strengthTimedGoalHapticTask = nil
            strengthTimedGoalHapticScheduleKey = nil
            cancelStrengthSideChangeHaptics()
            return
        }

        let deadline = resumedAt.addingTimeInterval(timer.secondsAtPause)
        let scheduleKey = "\(setKey):\(deadline.timeIntervalSince1970)"
        guard strengthTimedGoalHapticScheduleKey != scheduleKey else { return }
        strengthTimedGoalHapticTask?.cancel()
        strengthTimedGoalHapticScheduleKey = scheduleKey
        if snapshot.isUnilateral == true {
            scheduleStrengthSideChangeHaptics(
                deadline: deadline, timerSeconds: timer.targetSeconds)
        } else {
            cancelStrengthSideChangeHaptics()
        }
        strengthTimedGoalHapticTask = Task { @MainActor [weak self] in
            let delay = max(deadline.timeIntervalSinceNow, 0)
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard !Task.isCancelled, let self,
                  let current = self.strengthSession,
                  current.workoutID == snapshot.workoutID,
                  current.exerciseIndex == snapshot.exerciseIndex,
                  current.setIndex == snapshot.setIndex,
                  current.targetKindRaw == "time",
                  !current.isResting,
                  !current.currentExerciseComplete,
                  let currentTimer = current.timedSetCountdown,
                  currentTimer.isRunning else { return }
            if currentTimer.remaining(at: Date()) > 0.05 {
                self.strengthTimedGoalHapticScheduleKey = nil
                self.refreshStrengthTimedGoalHaptic()
                return
            }
            guard self.strengthTimedGoalHapticDeliveredKey != setKey else { return }
            self.strengthTimedGoalHapticDeliveredKey = setKey
            self.strengthTimedGoalHapticScheduleKey = nil
            WKInterfaceDevice.current().play(.notification)
        }
    }

    private func handleStrengthCoachTransition(
        from previous:
            WatchStrengthSessionSnapshot?,
        to current:
            WatchStrengthSessionSnapshot
    ) {
        guard audioCoachConfiguration.enabled
        else {
            strengthRestCoachTask?.cancel()
            strengthStatusCoachTask?.cancel()
            strengthStatusCoachTask = nil
            return
        }

        if let previous,
           current.completedSets > previous.completedSets {
            var english: [String] = []
            var norwegian: [String] = []
            if audioCoachConfiguration.shouldAnnounceStrengthSetComplete {
                let setNumber = previous.setNumber ??
                    current.setNumber ?? current.completedSets
                let weight = previous.draftWeightKilograms
                let reps = previous.draftReps
                let formattedWeight = weight.rounded() == weight
                    ? String(Int(weight)) : String(format: "%.1f", weight)
                english.append("Set \(setNumber) complete. \(reps) reps at \(formattedWeight) kilograms.")
                norwegian.append("Sett \(setNumber) fullført. \(reps) repetisjoner på \(formattedWeight) kilo.")
            }
            if let message = ATHLTHStrengthCoachStatusMessage.setMilestoneMotivation(
                completedSets: current.completedSets,
                everySets: audioCoachConfiguration.resolvedStrengthMotivationEverySets,
                personalMessage: audioCoachConfiguration.strengthPersonalMotivationPhrase,
                norwegian: false
            ) {
                english.append(message)
            }
            if let message = ATHLTHStrengthCoachStatusMessage.setMilestoneMotivation(
                completedSets: current.completedSets,
                everySets: audioCoachConfiguration.resolvedStrengthMotivationEverySets,
                personalMessage: audioCoachConfiguration.strengthPersonalMotivationPhrase,
                norwegian: true
            ) {
                norwegian.append(message)
            }
            if !english.isEmpty {
                speak(coachPhrase(
                    english: english.joined(separator: " "),
                    norwegian: norwegian.joined(separator: " ")
                ))
            }
        }

        if let previous,
           current.exerciseIndex != previous.exerciseIndex {
            var english: [String] = []
            var norwegian: [String] = []
            if audioCoachConfiguration.shouldAnnounceStrengthExerciseComplete,
               previous.currentExerciseComplete,
               let name = previous.exerciseName {
                english.append("Exercise completed. \(name).")
                norwegian.append("Øvelse fullført. \(name).")
            }
            if audioCoachConfiguration.shouldAnnounceStrengthNextExercise,
               current.exerciseName != nil {
                let phrase = strengthNextExerciseCoachPhrase(current)
                english.append(phrase.english)
                norwegian.append(phrase.norwegian)
            }
            if !english.isEmpty {
                speak(coachPhrase(
                    english: english.joined(separator: " "),
                    norwegian: norwegian.joined(separator: " ")
                ))
            }
        }

        if previous?.restEndsAt !=
            current.restEndsAt {
            scheduleStrengthRestCoach(
                current
            )
        }

        scheduleStrengthStatusCoach()
    }

    private func strengthNextExerciseCoachPhrase(
        _ snapshot:
            WatchStrengthSessionSnapshot
    ) -> (
        english: String,
        norwegian: String
    ) {
        let name =
            snapshot.exerciseName ??
            snapshot.title

        var english = [
            "Next exercise. \(name)."
        ]
        var norwegian = [
            "Neste øvelse. \(name)."
        ]

        if audioCoachConfiguration
            .shouldAnnounceStrengthExerciseProgress,
           snapshot.exerciseCount > 0 {
            english.append(
                "Exercise \(snapshot.exerciseIndex + 1) of \(snapshot.exerciseCount)."
            )
            norwegian.append(
                "Øvelse \(snapshot.exerciseIndex + 1) av \(snapshot.exerciseCount)."
            )
        }

        if snapshot.setCount > 0 {
            english.append(
                "\(snapshot.setCount) sets."
            )
            norwegian.append(
                "\(snapshot.setCount) sett."
            )
        }

        let target =
            strengthSnapshotTargetPhrase(
                snapshot
            )

        if !target.english.isEmpty {
            english.append(
                "First target. \(target.english)"
            )
            norwegian.append(
                "Første mål. \(target.norwegian)"
            )
        }

        if snapshot.draftRestSeconds > 0 {
            english.append(
                "\(snapshot.draftRestSeconds) seconds rest."
            )
            norwegian.append(
                "\(snapshot.draftRestSeconds) sekunder hvile."
            )
        }

        return (
            english.joined(
                separator: " "
            ),
            norwegian.joined(
                separator: " "
            )
        )
    }

    private func strengthNextSetCoachPhrase(
        _ snapshot:
            WatchStrengthSessionSnapshot
    ) -> (
        english: String,
        norwegian: String
    )? {
        guard
            audioCoachConfiguration
                .shouldAnnounceStrengthNextSetDetails,
            !snapshot
                .currentExerciseComplete,
            snapshot.setCount > 0
        else {
            return nil
        }

        let number =
            snapshot.setNumber ??
            min(
                snapshot.setIndex + 1,
                snapshot.setCount
            )
        let target =
            strengthSnapshotTargetPhrase(
                snapshot
            )

        let isLast = snapshot.setCount > 1 && number >= snapshot.setCount
        var english =
            "\(isLast ? "Last set" : "Next set"). Set \(number) of \(snapshot.setCount)."
        var norwegian =
            "\(isLast ? "Siste sett" : "Neste sett"). Sett \(number) av \(snapshot.setCount)."

        if !target.english.isEmpty {
            english +=
                " \(target.english)"
            norwegian +=
                " \(target.norwegian)"
        }

        return (
            english,
            norwegian
        )
    }

    private func upcomingStrengthExerciseCoachPhrase(
        _ snapshot:
            WatchStrengthSessionSnapshot
    ) -> (
        english: String,
        norwegian: String
    )? {
        guard
            snapshot.currentExerciseComplete,
            snapshot.hasNextExercise,
            let queue =
                snapshot.exerciseQueue,
            !queue.isEmpty
        else {
            return nil
        }

        // A spoken cue only needs the first pending index, not two
        // filtered and fully sorted copies of the exercise queue.
        let later = queue.lazy
            .filter {
                $0.index > snapshot.exerciseIndex &&
                $0.isCompleted != true
            }
            .min { $0.index < $1.index }
        let earlier = queue.lazy
            .filter {
                $0.index < snapshot.exerciseIndex &&
                $0.isCompleted != true
            }
            .min { $0.index < $1.index }

        guard let next =
                later ?? earlier
        else {
            return nil
        }

        var english =
            "Next exercise. \(next.name)."
        var norwegian =
            "Neste øvelse. \(next.name)."
        if let count = next.setPlans?.count, count > 0 {
            english += " \(count) sets."
            norwegian += " \(count) sett."
        }

        let pendingIndex =
            next.firstPendingSetIndex ??
            0

        if let plans =
                next.setPlans,
           plans.indices.contains(
                pendingIndex
           ) {
            let target =
                strengthSetPlanTargetPhrase(
                    plans[pendingIndex]
                )

            if !target.english.isEmpty {
                english +=
                    " \(target.english)"
                norwegian +=
                    " \(target.norwegian)"
            }
        }

        return (
            english,
            norwegian
        )
    }

    private func strengthSetPlanTargetPhrase(
        _ plan:
            WatchStrengthSetPlan
    ) -> (
        english: String,
        norwegian: String
    ) {
        var english = ""
        var norwegian = ""

        if let reps =
                plan.reps,
           reps > 0 {
            english =
                "\(reps) reps"
            norwegian =
                "\(reps) repetisjoner"
        } else if let seconds =
                    plan.durationSeconds,
                  seconds > 0 {
            let duration =
                strengthCoachDurationPhrase(
                    seconds
                )
            english =
                duration.english
            norwegian =
                duration.norwegian
        }

        if let level =
                plan.resistanceLevel,
           level > 0 {
            english +=
                english.isEmpty
                    ? "Resistance level \(level)"
                    : " at resistance level \(level)"
            norwegian +=
                norwegian.isEmpty
                    ? "Motstand \(level)"
                    : " på motstand \(level)"
        } else if let weight =
                    plan.weightKilograms,
                  weight > 0 {
            let formatted =
                weight.rounded() ==
                    weight
                    ? String(Int(weight))
                    : String(
                        format: "%.1f",
                        weight
                    )

            english +=
                english.isEmpty
                    ? "\(formatted) kilograms"
                    : " at \(formatted) kilograms"
            norwegian +=
                norwegian.isEmpty
                    ? "\(formatted) kilo"
                    : " på \(formatted) kilo"
        }

        if !english.isEmpty {
            english += "."
            norwegian += "."
        }

        return (
            english,
            norwegian
        )
    }

    private func strengthSnapshotTargetPhrase(
        _ snapshot:
            WatchStrengthSessionSnapshot
    ) -> (
        english: String,
        norwegian: String
    ) {
        var english = ""
        var norwegian = ""

        if snapshot.targetKindRaw ==
            "time",
           let seconds =
                snapshot
                    .draftDurationSeconds,
           seconds > 0 {
            let duration =
                strengthCoachDurationPhrase(
                    seconds
                )
            english =
                duration.english
            norwegian =
                duration.norwegian
        } else if snapshot.draftReps > 0 {
            english =
                "\(snapshot.draftReps) reps" +
                (snapshot.isUnilateral == true ? " per side" : "")
            norwegian =
                "\(snapshot.draftReps) repetisjoner" +
                (snapshot.isUnilateral == true ? " per side" : "")
        }

        if snapshot.loadKindRaw ==
            "resistanceLevel",
           let level =
                snapshot
                    .draftResistanceLevel,
           level > 0 {
            english +=
                english.isEmpty
                    ? "Resistance level \(level)"
                    : " at resistance level \(level)"
            norwegian +=
                norwegian.isEmpty
                    ? "Motstand \(level)"
                    : " på motstand \(level)"
        } else if snapshot
            .draftWeightKilograms > 0 {
            let weight =
                snapshot
                    .draftWeightKilograms
            let formatted =
                weight.rounded() ==
                    weight
                    ? String(Int(weight))
                    : String(
                        format: "%.1f",
                        weight
                    )

            english +=
                english.isEmpty
                    ? "\(formatted) kilograms"
                    : " at \(formatted) kilograms"
            norwegian +=
                norwegian.isEmpty
                    ? "\(formatted) kilo"
                    : " på \(formatted) kilo"
        }

        // These values are athlete-reported settings, not measured Watch
        // speed or a second running workout. Tell the user the source.
        if let speed = snapshot.manualTreadmillSpeedKilometersPerHour,
           speed.isFinite, speed > 0 {
            let speedText = String(format: "%.1f", speed)
            english += english.isEmpty ? "" : ". "
            norwegian += norwegian.isEmpty ? "" : ". "
            english += "Manually set speed \(speedText) kilometers per hour"
            norwegian += "Manuelt innstilt fart \(speedText) kilometer i timen"
            if let incline = snapshot.manualTreadmillInclinePercent,
               incline.isFinite, (0...20).contains(incline) {
                let inclineText = String(format: "%.1f", incline)
                english += ", incline \(inclineText) percent"
                norwegian += ", stigning \(inclineText) prosent"
            }
        }

        if !english.isEmpty {
            english += "."
            norwegian += "."
        }

        return (
            english,
            norwegian
        )
    }

    private func strengthCoachDurationPhrase(
        _ seconds: Int
    ) -> (
        english: String,
        norwegian: String
    ) {
        let bounded =
            max(seconds, 0)
        let minutes =
            bounded / 60
        let remainder =
            bounded % 60

        if minutes > 0,
           remainder > 0 {
            return (
                "\(minutes) minutes and \(remainder) seconds",
                "\(minutes) minutter og \(remainder) sekunder"
            )
        }

        if minutes > 0 {
            return (
                "\(minutes) minutes",
                "\(minutes) minutter"
            )
        }

        return (
            "\(remainder) seconds",
            "\(remainder) sekunder"
        )
    }

    /// Set by the absolute end date, independent of Audio Coach settings,
    /// speech lease, UI page or iPhone foreground state.
    private func scheduleStrengthRestHaptic(
        _ snapshot: WatchStrengthSessionSnapshot
    ) {
        scheduleStrengthAutoContinue(snapshot)
        guard snapshot.isResting,
              let end = snapshot.restEndsAt,
              audioCoachConfiguration.shouldUseStrengthHaptics
        else {
            strengthRestHapticTask?.cancel()
            strengthRestHapticTask = nil
            strengthRestHapticScheduleKey = nil
            return
        }

        let key = "\(snapshot.workoutID.uuidString):\(end.timeIntervalSince1970)"
        guard strengthRestHapticDeliveredKey != key else { return }
        guard strengthRestHapticScheduleKey != key else { return }
        strengthRestHapticTask?.cancel()
        strengthRestHapticScheduleKey = key
        strengthRestHapticTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let seconds = end.timeIntervalSinceNow
            // Never buzz for a stale checkpoint restored minutes afterwards.
            guard seconds > 0 else { return }
            do { try await Task.sleep(for: .seconds(seconds)) }
            catch { return }
            guard !Task.isCancelled,
                  self.strengthSession?.workoutID == snapshot.workoutID,
                  self.strengthSession?.isResting == true,
                  self.strengthSession?.restEndsAt == end,
                  self.audioCoachConfiguration.shouldUseStrengthHaptics,
                  self.strengthRestHapticDeliveredKey != key
            else { return }
            self.strengthRestHapticDeliveredKey = key
            self.strengthRestHapticScheduleKey = nil
            WKInterfaceDevice.current().play(.notification)
        }
    }

    /// A pause chosen as automatic starts the next set from the wrist.
    private func scheduleStrengthAutoContinue(
        _ snapshot: WatchStrengthSessionSnapshot
    ) {
        guard snapshot.isResting, snapshot.restContinuesAutomatically == true,
              snapshot.inputMode != .iPhone, let end = snapshot.restEndsAt else {
            strengthAutoContinueTask?.cancel()
            strengthAutoContinueTask = nil
            strengthAutoContinueKey = nil
            return
        }
        let key = "\(snapshot.workoutID.uuidString):\(end.timeIntervalSince1970)"
        guard strengthAutoContinueKey != key else { return }
        strengthAutoContinueTask?.cancel()
        strengthAutoContinueKey = key
        strengthAutoContinueTask = Task { @MainActor [weak self] in
            // Lets the rest cue and any coach question come first.
            let delay = end.timeIntervalSinceNow + 1.5
            if delay > 0 {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            }
            // Never move on for a rest that ended while the app was asleep.
            guard Date().timeIntervalSince(end) <= 12 else { return }
            while let manager = self, manager.coachQuestionHold != nil {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            guard !Task.isCancelled, let self,
                  self.state == .running,
                  self.strengthAutoContinueStoppedKey != key,
                  let current = self.strengthSession,
                  current.workoutID == snapshot.workoutID,
                  current.isResting, current.restEndsAt == end,
                  current.restContinuesAutomatically == true
            else { return }
            self.startNextStrengthSetAfterRest()
        }
    }

    private func scheduleStrengthRestCoach(
        _ snapshot:
            WatchStrengthSessionSnapshot
    ) {
        strengthRestCoachTask?.cancel()
        strengthRestCoachTask = nil

        guard audioCoachConfiguration.enabled,
              snapshot.isResting,
              let restEndsAt =
                snapshot.restEndsAt
        else {
            return
        }

        let nextGroup: Bool = {
            guard snapshot.currentExerciseComplete,
                  let queue = snapshot.exerciseQueue,
                  let current = queue.first(where: { $0.index == snapshot.exerciseIndex }),
                  let next = queue.filter({ $0.index > snapshot.exerciseIndex }).min(
                    by: { $0.index < $1.index }
                  ),
                  let groupID = next.strengthGroupID else { return false }
            return groupID != current.strengthGroupID
        }()
        let scopedRest = ATHLTHCoachBoundaryCountdown.forStrengthAfterRest(
            audioCoachConfiguration.effectiveBoundaryCountdownRules,
            nextExercise: snapshot.currentExerciseComplete,
            nextGroup: nextGroup
        )
        let countdownSeconds =
            audioCoachConfiguration
                .resolvedStrengthRestCountdownSeconds
        let remaining =
            max(
                Int(
                    restEndsAt
                        .timeIntervalSinceNow
                        .rounded()
                ),
                0
            )

        // The next set or exercise is said once, as the rest starts.
        var saidNext = false
        let beforeRestAction = audioCoachConfiguration.resolvedStrengthCountdownToRest == nil
            ? nil : (audioCoachConfiguration.strengthAfterCountdownToRest ?? .shortAlert)
        if beforeRestAction == nil
            ? audioCoachConfiguration.shouldAnnounceStrengthRestStarted
            : beforeRestAction != .numbersOnly {
            var spoken = beforeRestAction == .shortAlert
                ? ("Rest started.", "Pausen starter.")
                : ("Rest started. \(remaining) seconds.",
                   "Pausen starter. \(remaining) sekunder.")
            if beforeRestAction != .shortAlert {
                var next: (english: String, norwegian: String)?
                if snapshot.currentExerciseComplete {
                    if audioCoachConfiguration.shouldAnnounceStrengthNextExercise {
                        next = upcomingStrengthExerciseCoachPhrase(snapshot)
                    }
                } else if let set = strengthNextSetCoachPhrase(snapshot) {
                    let name = snapshot.exerciseName ?? snapshot.title
                    next = ("\(name). \(set.english)", "\(name). \(set.norwegian)")
                }
                if let next {
                    spoken = (spoken.0 + " " + next.english, spoken.1 + " " + next.norwegian)
                    saidNext = true
                }
            }
            speak(coachPhrase(english: spoken.0, norwegian: spoken.1))
        }
        let announcedNext = saidNext
        askStrengthCoachQuestions(.restStart, restEndsAt: restEndsAt)

        strengthRestCoachTask =
            Task { @MainActor [weak self] in
                guard let self else {
                    return
                }

                if let length = scopedRest?.resolvedSeconds ??
                    self.audioCoachConfiguration.resolvedStrengthCountdownFromRest {
                    var previousNumber: Int?
                    while !Task.isCancelled {
                        guard self.strengthSession?.workoutID == snapshot.workoutID,
                              self.strengthSession?.restEndsAt == restEndsAt else { return }
                        let remaining = restEndsAt.timeIntervalSinceNow
                        if remaining <= 0 { break }
                        if let number = ATHLTHCoachSecondCountdown.dueNumber(
                            remaining: remaining, length: length,
                            previousNumber: previousNumber
                        ) {
                            previousNumber = number
                            self.speakCriticalCountdown(
                                number, deadline: restEndsAt,
                                identity: "strength-rest:\(snapshot.workoutID):\(restEndsAt.timeIntervalSince1970)",
                                captureOnWatch: true
                            )
                        }
                        do { try await Task.sleep(for: .milliseconds(120)) }
                        catch { return }
                    }
                } else {
                    let countdownDelay = restEndsAt.timeIntervalSinceNow -
                        TimeInterval(countdownSeconds)
                    if countdownDelay > 0 {
                        do { try await Task.sleep(for: .seconds(countdownDelay)) }
                        catch { return }
                    }
                    guard !Task.isCancelled, self.strengthSession?.restEndsAt == restEndsAt else {
                        return
                    }
                    if self.audioCoachConfiguration.shouldUseStrengthHaptics {
                        WKInterfaceDevice.current().play(.click)
                    }
                    // A rest shorter than the warning gets no spoken warning.
                    if countdownDelay > 0 && self.audioCoachConfiguration.shouldAnnounceStrengthRestCountdown {
                        self.speak(self.coachPhrase(
                            english: "\(countdownSeconds) seconds left.",
                            norwegian: "\(countdownSeconds) sekunder igjen."
                        ))
                    }
                }

                let finalDelay =
                    restEndsAt
                        .timeIntervalSinceNow

                if finalDelay > 0 {
                    try? await Task.sleep(
                        for:
                            .seconds(
                                finalDelay
                            )
                    )
                }

                guard !Task.isCancelled,
                      self.strengthSession?
                        .restEndsAt ==
                        restEndsAt
                else {
                    return
                }

                // Rest completion haptic is independently scheduled above.
                var englishParts:
                    [String] = []
                var norwegianParts:
                    [String] = []

                let after = scopedRest?.after ?? (
                    self.audioCoachConfiguration.resolvedStrengthCountdownFromRest == nil
                        ? nil : (self.audioCoachConfiguration.strengthAfterCountdownFromRest ?? .nextStep)
                )
                if after == nil
                    ? self.audioCoachConfiguration.shouldAnnounceStrengthRestComplete
                    : after != .numbersOnly {
                    englishParts.append(
                        after == .shortAlert ? "Rest complete." :
                            snapshot.currentExerciseComplete && !announcedNext
                                ? "Rest complete. Ready for the next exercise."
                                : "Rest complete."
                    )
                    norwegianParts.append(
                        after == .shortAlert ? "Pausen er ferdig." :
                            snapshot.currentExerciseComplete && !announcedNext
                                ? "Pausen er ferdig. Klar for neste øvelse."
                                : "Pausen er ferdig."
                    )
                }

                if announcedNext && after != .numbersOnly && after != .shortAlert {
                    let finished = self.strengthSession?.currentExerciseComplete == true
                    englishParts.append(finished ? "Start the next exercise." : "Start the next set.")
                    norwegianParts.append(finished ? "Start neste øvelse." : "Start neste sett.")
                } else if after == nil || after == .nextStep {
                if let currentSnapshot =
                        self.strengthSession {
                    if currentSnapshot
                        .currentExerciseComplete {
                        if self
                            .audioCoachConfiguration
                            .shouldAnnounceStrengthNextExercise,
                           let nextExercise =
                                self
                                    .upcomingStrengthExerciseCoachPhrase(
                                        currentSnapshot
                                    ) {
                            englishParts.append(
                                nextExercise
                                    .english
                            )
                            norwegianParts.append(
                                nextExercise
                                    .norwegian
                            )
                        }
                    } else if let nextSet =
                                self.strengthNextSetCoachPhrase(
                                    currentSnapshot
                                ) {
                        englishParts.append(
                            nextSet.english
                        )
                        norwegianParts.append(
                            nextSet.norwegian
                        )
                    }
                }

                }

                if !englishParts.isEmpty {
                    self.speak(
                        self.coachPhrase(
                            english:
                                englishParts
                                    .joined(
                                        separator:
                                            " "
                                    ),
                            norwegian:
                                norwegianParts
                                    .joined(
                                        separator:
                                            " "
                                    )
                        )
                    )
                }
                self.askStrengthCoachQuestions(.restEnd)
            }
    }

    private func scheduleStrengthStatusCoach() {
        guard strengthStatusCoachTask == nil,
              audioCoachConfiguration.enabled,
              let interval =
                audioCoachConfiguration
                    .strengthStatusIntervalSeconds,
              interval > 0
        else {
            return
        }

        strengthStatusCoachTask =
            Task { @MainActor [weak self] in
                guard let self else {
                    return
                }

                while !Task.isCancelled {
                    try? await Task.sleep(
                        for:
                            .seconds(
                                max(
                                    interval,
                                    300
                                )
                            )
                    )

                    guard !Task.isCancelled,
                          self.kind == .strength,
                          self.audioCoachConfiguration.enabled,
                          self.audioCoachConfiguration.strengthStatusIntervalSeconds == interval,
                          let snapshot =
                            self.strengthSession
                    else {
                        return
                    }

                    let exercise =
                        snapshot.exerciseName ??
                        snapshot.title

                    var english =
                        "\(snapshot.completedSets) of \(snapshot.totalSets) sets complete. Current exercise: \(exercise)."
                    var norwegian =
                        "\(snapshot.completedSets) av \(snapshot.totalSets) sett fullført. Nåværende øvelse: \(exercise)."

                    if self.audioCoachConfiguration
                        .shouldAnnounceStrengthExerciseProgress,
                       snapshot.exerciseCount >
                        0 {
                        english +=
                            " Exercise \(snapshot.exerciseIndex + 1) of \(snapshot.exerciseCount)."
                        norwegian +=
                            " Øvelse \(snapshot.exerciseIndex + 1) av \(snapshot.exerciseCount)."
                    }

                    self.speak(
                        self.coachPhrase(
                            english: english,
                            norwegian:
                                norwegian
                        )
                    )
                }
            }
    }

    func configureLiveSurface(
        _ configuration: ATHLTHLiveWorkoutSurfaceConfiguration
    ) {
        ATHLTHLiveWorkoutPreferencesStore.save(configuration)

        publish {
            self.liveSurfaceConfiguration = configuration
        }
    }

    func configureLiveSurfaceContext(
        _ context: ATHLTHLiveWorkoutContext
    ) {
        let previousLiveGhostTitle =
            liveSurfaceContext
                .liveGhost?
                .title
        let previousConnection =
            liveSurfaceContext
                .liveGhost?
                .connectionText

        publish {
            self.liveSurfaceContext = context
        }

        // A fixed Replay/Target Ghost owns its own comparison stream.
        guard ghostRaceConfiguration == nil
        else {
            return
        }

        guard let liveGhost =
                    context.liveGhost
        else {
            resetGhostAnnouncementThresholds(
                audio: nil
            )
            publish {
                self.ghostRaceTitle = nil
                self.ghostDistanceDeltaMeters =
                    nil
                self.ghostTimeDeltaSeconds =
                    nil
            }
            return
        }

        if previousLiveGhostTitle !=
            liveGhost.title {
            resetGhostAnnouncementThresholds(
                audio:
                    ghostAudioConfiguration(
                        from: liveGhost.audio
                    )
            )
        }

        let liveSignal = ATHLTHLiveGhostWatchSignal.resolve(
            context: liveGhost,
            isPaused: state == .paused || automaticPauseActive
        )
        publish {
            self.ghostRaceTitle =
                liveGhost.title
            // Keep the opponent's name while delayed, but never carry a
            // previous lead into the next audio cue or active Watch metric.
            self.ghostDistanceDeltaMeters =
                liveSignal.mayAnnouncePassing
                    ? liveGhost.distanceDeltaMeters : nil
            self.ghostTimeDeltaSeconds =
                liveSignal.mayAnnouncePassing
                    ? liveGhost.estimatedTimeDeltaSeconds : nil
        }

        let liveAudio =
            ghostAudioConfiguration(
                from: liveGhost.audio
            )
        if state == .running && !automaticPauseActive {
            announceLiveGhostConnectionChangeIfNeeded(
                previous: previousConnection,
            current:
                liveGhost.connectionText,
            opponentName:
                liveGhost.opponentName ??
                liveGhost.title,
                configuration: liveAudio
            )
        }

        guard isActive,
              state == .running,
              !automaticPauseActive,
              kind == .running,
              liveSignal.mayAnnouncePassing,
              let distanceDelta =
                    liveGhost
                        .distanceDeltaMeters
        else {
            return
        }

        evaluateGhostRaceCoach(
            configuration:
                liveAudio,
            userDistance:
                distanceMeters,
            distanceDelta:
                distanceDelta,
            timeDelta:
                liveGhost
                    .estimatedTimeDeltaSeconds
        )
    }

    /// A single strength HealthKit session keeps recording throughout hybrid
    /// phases. Enable extra *sample collection*, not a second workout, only
    /// during treadmill phases. Data are measured only when HealthKit actually
    /// supplies walking/running distance; a belt-speed target is never a sample.
    private func synchronizeHybridTreadmillSensors() {
        guard kind == .strength,
              let source = workoutBuilder?.dataSource,
              let distanceType = HKObjectType.quantityType(
                  forIdentifier: .distanceWalkingRunning
              ) else { return }
        let shouldCollect =
            strengthSession?.isEmbeddedRunningInterval == true &&
            strengthSession?.isResting == false &&
            strengthSession?.currentExerciseComplete == false
        guard shouldCollect != collectingHybridTreadmillDistance else { return }
        // Do not bridge GPS or pace across a strength set or between runs.
        // The total measured distance remains cumulative in HealthKit.
        lastAcceptedOutdoorLocation = nil
        outdoorResumeDate = nil
        lastRenderedRouteLocation = nil
        if !shouldCollect {
            hybridDistanceAnchor = nil
        }
        if shouldCollect {
            source.enableCollection(for: distanceType, predicate: nil)
        } else {
            source.disableCollection(for: distanceType)
        }
        collectingHybridTreadmillDistance = shouldCollect
    }

    func changeLiveSetCount(_ original: WatchStrengthSessionSnapshot, to count: Int) {
        guard state == .running || state == .paused, !strengthActionPending,
              let live = strengthSession, live.workoutID == original.workoutID,
              live.exerciseIndex == original.exerciseIndex, live.setIndex == original.setIndex,
              let edit = WatchLiveSetCountEdit(original, to: count),
              var revised = edit.applying(to: live) else { return }
        revised.updatedAt = Date()
        let command = WatchStrengthCommand(id: UUID(), workoutID: live.workoutID, kind: .updateDraft,
            reps: live.draftReps, weightKilograms: live.draftWeightKilograms, restSeconds: live.draftRestSeconds,
            durationSeconds: live.draftDurationSeconds, resistanceLevel: live.draftResistanceLevel,
            addRestSeconds: nil, sentAt: revised.updatedAt, rpe: live.draftRPE, rir: live.draftRIR,
            isWarmUp: live.isWarmUp, exerciseIndex: live.exerciseIndex, setIndex: live.setIndex,
            setCountEdit: edit)
        guard sendStrengthCommand(command) else { return }
        strengthSession = revised
        persistWorkoutRecoveryState()
    }

    func updateStrengthDraft(
        reps: Int? = nil,
        durationSeconds: Int? = nil,
        weightKilograms: Double? = nil,
        resistanceLevel: Int? = nil,
        restSeconds: Int? = nil,
        rpe: Double? = nil,
        rir: Double? = nil,
        isWarmUp: Bool? = nil
    ) {
        guard var snapshot = strengthSession else {
            requestStrengthSnapshot()
            return
        }

        if let reps {
            snapshot.draftReps = max(reps, 0)
            pendingStrengthReps = (snapshot.workoutID, snapshot.exerciseIndex, snapshot.setIndex,
                                   snapshot.exerciseName, snapshot.draftReps, Date())
        }
        if let durationSeconds {
            let next = min(max(durationSeconds, 0), 7_200)
            if snapshot.draftDurationSeconds != next {
                snapshot.timedSetCountdown = nil
            }
            snapshot.draftDurationSeconds = next
        }
        if let weightKilograms, weightKilograms.isFinite {
            let total = min(max(weightKilograms, 0), 999)
            snapshot.draftWeightKilograms = total
            pendingStrengthWeight = (
                workoutID: snapshot.workoutID, exercise: snapshot.exerciseIndex, set: snapshot.setIndex,
                value: total,
                changedAt: Date()
            )
        }
        if let resistanceLevel {
            snapshot.draftResistanceLevel =
                min(max(resistanceLevel, 1), 10)
        }
        if let restSeconds {
            snapshot.draftRestSeconds =
                min(max(restSeconds, 0), 600)
        }
        if let rpe, rpe.isFinite {
            snapshot.draftRPE =
                min(max(rpe, 1), 10)
        }
        if let rir, rir.isFinite {
            snapshot.draftRIR =
                min(max(rir, 0), 10)
        }
        if let isWarmUp {
            snapshot.isWarmUp =
                isWarmUp
        }
        snapshot.updatedAt = Date()

        publish {
            self.strengthSession = snapshot
        }

        sendStrengthCommand(
            WatchStrengthCommand(
                id: UUID(),
                workoutID: snapshot.workoutID,
                kind: .updateDraft,
                reps: snapshot.draftReps,
                weightKilograms:
                    snapshot.draftWeightKilograms,
                restSeconds:
                    snapshot.draftRestSeconds,
                durationSeconds:
                    snapshot.draftDurationSeconds,
                resistanceLevel:
                    snapshot.draftResistanceLevel,
                addRestSeconds: nil,
                sentAt: Date(),
                rpe: snapshot.draftRPE,
                rir: snapshot.draftRIR,
                isWarmUp:
                    snapshot.isWarmUp,
                exerciseIndex:
                    snapshot.exerciseIndex,
                setIndex:
                    snapshot.setIndex
            )
        )
    }

    /// Timed strength work uses a date anchor, not display tick counts.
    /// These operations are journaled like other set-scoped Watch actions.
    func startOrResumeTimedStrengthSet(allowIPhoneOnly: Bool = false) {
        guard var snapshot = strengthSession,
              (allowIPhoneOnly || snapshot.inputMode != .iPhone),
              snapshot.targetKindRaw == "time",
              !snapshot.isResting,
              !snapshot.currentExerciseComplete
        else { return }

        // Distance phases have a GPS goal and count-up effort clock,
        // never a 60-second default countdown.
        if snapshot.embeddedRunningTargetDistanceMeters != nil {
            startStrengthSet()
            return
        }

        let now = Date()
        if var timer = snapshot.timedSetCountdown {
            guard !timer.isRunning, timer.remaining(at: now) > 0 else {
                return
            }
            timer.resumedAt = now
            snapshot.timedSetCountdown = timer
        } else {
            let seconds = strengthTimerSeconds(snapshot)
            snapshot.timedSetCountdown = WatchTimedStrengthCountdown(
                targetSeconds: seconds,
                secondsAtPause: TimeInterval(seconds),
                resumedAt: now
            )
        }

        guard sendTimedStrengthCommand(.startTimedSet, snapshot: snapshot, at: now)
        else { return }
        snapshot.updatedAt = now
        publish { self.strengthSession = snapshot }
        refreshStrengthTimedGoalHaptic()
        persistWorkoutRecoveryState()
    }

    func pauseTimedStrengthSet(allowIPhoneOnly: Bool = false) {
        guard var snapshot = strengthSession,
              (allowIPhoneOnly || snapshot.inputMode != .iPhone),
              var timer = snapshot.timedSetCountdown,
              timer.isRunning else { return }
        let now = Date()
        timer.secondsAtPause = timer.remaining(at: now)
        timer.resumedAt = nil
        snapshot.timedSetCountdown = timer

        guard sendTimedStrengthCommand(.pauseTimedSet, snapshot: snapshot, at: now)
        else { return }
        snapshot.updatedAt = now
        publish { self.strengthSession = snapshot }
        refreshStrengthTimedGoalHaptic()
        persistWorkoutRecoveryState()
    }

    private func sendTimedStrengthCommand(
        _ kind: WatchStrengthCommandKind,
        snapshot: WatchStrengthSessionSnapshot,
        at date: Date
    ) -> Bool {
        sendStrengthCommand(
            WatchStrengthCommand(
                id: UUID(),
                workoutID: snapshot.workoutID,
                kind: kind,
                reps: nil,
                weightKilograms: nil,
                restSeconds: nil,
                addRestSeconds: nil,
                sentAt: date,
                exerciseIndex: snapshot.exerciseIndex,
                setIndex: snapshot.setIndex
            )
        )
    }

    /// Explicit start for the first newly appended repetition exercise.
    /// Optimistic display works without iPhone reachability; the journal
    /// replays the same scoped command when devices reconnect.
    func startStrengthSet() {
        guard !strengthActionPending,
              var snapshot = strengthSession,
              !snapshot.isResting,
              !snapshot.currentExerciseComplete,
              (snapshot.targetKindRaw != "time" ||
               snapshot.isOpenEndedTimedSet == true),
              snapshot.setEffortStartedAt == nil,
              snapshot.setCount > 0
        else { return }
        let now = Date()
        let freeRun = snapshot.isEmbeddedRunningInterval == true && snapshot.embeddedRunningPhaseKind == "free"
        var freeAnchor: ATHLTHHybridWatchDistanceAnchor?
        if freeRun {
            guard state == .running, !usesOutdoorGPS,
                  let anchor = ATHLTHHybridWatchDistanceAnchor.make(
                    snapshot: snapshot, measuredTotalMeters: distanceMeters,
                    activeElapsedSeconds: elapsedTime), anchor.isFreePart == true
            else { return }
            freeAnchor = anchor
        }
        guard sendStrengthCommand(
            WatchStrengthCommand(
                id: UUID(),
                workoutID: snapshot.workoutID,
                kind: .startSetEffort,
                reps: nil,
                weightKilograms: nil,
                restSeconds: nil,
                addRestSeconds: nil,
                sentAt: now,
                exerciseIndex: snapshot.exerciseIndex,
                setIndex: snapshot.setIndex
            )
        ) else { return }
        if let freeAnchor { hybridDistanceAnchor = freeAnchor }
        snapshot.setEffortStartedAt = now
        snapshot.updatedAt = now
        publish { self.strengthSession = snapshot }
        persistWorkoutRecoveryState()
    }

    func completeStrengthSet() {
        _ = completeStrengthSet(confirmedMotionReps: nil, expectedMotionSet: nil)
    }

    func completeMotionStrengthSet(reps: Int, expected: ATHLTHRepMotionSetKey,
                                   evidence: ATHLTHRepMotionEvidence? = nil) -> Bool {
        completeStrengthSet(confirmedMotionReps: reps, expectedMotionSet: expected, motionEvidence: evidence)
    }

    private func completeStrengthSet(confirmedMotionReps: Int?, expectedMotionSet: ATHLTHRepMotionSetKey?,
                                     motionEvidence: ATHLTHRepMotionEvidence? = nil) -> Bool {
        guard !strengthActionPending, var snapshot = strengthSession else { return false }
        if let reps = confirmedMotionReps {
            guard state == .running, let expectedMotionSet,
                  ATHLTHRepMotionCountPolicy.canConfirm(reps, expected: expectedMotionSet,
                    current: snapshot.motionRepSetKey) else { return false }
            // Put the confirmed count directly into the existing durable complete
            // command. No independent draft message can race the completion.
            snapshot.draftReps = reps
        }

        if snapshot.requiresCompanionExecutionOrder == true && !strengthCompanionReachable {
            errorMessage = ATHLTHLocalization.choose(
                english: "Reconnect to iPhone to continue the custom workout order.",
                norwegian: "Koble til iPhone for å fortsette med den tilpassede øvelsesrekkefølgen."
            )
            return false
        }
        let completedAt = Date()
        guard ATHLTHStrengthModeClockPolicy.permitsCompletion(
            modeRaw: snapshot.strengthModeRaw,
            startedAt: snapshot.strengthModeStartedAt,
            clockSeconds: snapshot.strengthModeClockSeconds,
            roundIndex: snapshot.setIndex,
            stationIndex: max(0, (snapshot.strengthModeStationIndex ?? 1) - 1),
            stationCount: max(1, snapshot.strengthModeStationCount ?? 1),
            at: completedAt
        ) else {
            // Keep the pending set available for an explicit skip; do not
            // optimistically claim it was performed outside the clock window.
            return false
        }
        let freeRun = snapshot.isEmbeddedRunningInterval == true && snapshot.embeddedRunningPhaseKind == "free"
        var freeDuration: Int?
        var freeDistance: Double?
        if freeRun {
            guard state == .running || state == .paused,
                  let anchor = hybridDistanceAnchor, anchor.isFreePart == true,
                  anchor.matches(snapshot), let duration = anchor.activeDurationSeconds(workoutActiveSeconds: elapsedTime),
                  duration > 0 else { return false }
            freeDuration = duration
            freeDistance = anchor.measuredProgress(totalMeters: distanceMeters).flatMap { $0 > 0 ? $0 : nil }
        }
        let perSide = snapshot.isUnilateral == true
        let countedSides = perSide ? 2 : 1
        let actualDuration = freeRun ? freeDuration : snapshot.embeddedRunningTargetDistanceMeters != nil
            ? hybridDistanceAnchor?.activeDurationSeconds(
                workoutActiveSeconds: elapsedTime
              )
            : snapshot.isOpenEndedTimedSet == true
            ? snapshot.setEffortStartedAt.map {
                Int(min(max(completedAt.timeIntervalSince($0).rounded(), 0), 7_200))
                    / countedSides
            }
            : snapshot.targetKindRaw == "time"
                ? snapshot.timedSetCountdown.map {
                    strengthSecondsHeld($0, perSide: perSide, at: completedAt)
                } ?? snapshot.draftDurationSeconds
                : snapshot.draftDurationSeconds
        let sent =
            sendStrengthCommand(
                WatchStrengthCommand(
                    id: UUID(),
                    workoutID:
                        snapshot.workoutID,
                    kind: .completeSet,
                    reps:
                        snapshot.draftReps,
                    weightKilograms:
                        snapshot
                            .draftWeightKilograms,
                    restSeconds:
                        snapshot
                            .draftRestSeconds,
                    durationSeconds: actualDuration,
                    resistanceLevel:
                        snapshot
                            .draftResistanceLevel,
                    distanceMeters: freeDistance,
                    addRestSeconds: nil,
                    sentAt: completedAt,
                    rpe:
                        snapshot.draftRPE,
                    rir:
                        snapshot.draftRIR,
                    isWarmUp:
                        snapshot.isWarmUp,
                    exerciseIndex:
                        snapshot.exerciseIndex,
                    setIndex:
                        snapshot.setIndex,
                    motionEvidence: confirmedMotionReps.flatMap { motionEvidence?.validated(against: $0) },
                    coachExerciseLibraryID: snapshot.exerciseQueue?.first(where: { $0.index == snapshot.exerciseIndex })?.libraryExerciseID,
                    coachConfirmedPlan: snapshot.exerciseQueue?.first(where: { $0.index == snapshot.exerciseIndex })?.setPlans?.first(where: { $0.setNumber == snapshot.setIndex + 1 }),
                    coachConfirmedLoadBasis: snapshot.currentCoachLoadBasisRaw
                )
            )

        if sent && snapshot.requiresCompanionExecutionOrder == true {
            publish { self.strengthActionPending = true }
            requestStrengthSnapshot()
            return true
        }
        if sent {
            // Watch is the local source of truth for interaction. Advance
            // immediately even when iPhone is reachable; the returned iPhone
            // snapshot can only confirm/equal this state and cannot roll it
            // backwards.
            applyOptimisticStrengthCompletion(
                snapshot
            )
            // An offline confirmed Motion set will not receive an immediate
            // companion snapshot. Reuse the established Coach transition
            // rather than creating a second rest or voice engine.
            if confirmedMotionReps != nil, !strengthCompanionReachable,
               let current = strengthSession {
                handleStrengthCoachTransition(from: snapshot, to: current)
            }
        }
        return sent
    }

    /// Omit only the current pending set. The durable command is replayed on
    /// iPhone with exercise/set indices; it is never counted as performance.
    func skipStrengthSet() {
        guard !strengthActionPending,
              let snapshot = strengthSession,
              !snapshot.isResting,
              !snapshot.currentExerciseComplete,
              snapshot.setCount > 0
        else { return }

        if snapshot.requiresCompanionExecutionOrder == true && !strengthCompanionReachable {
            errorMessage = ATHLTHLocalization.choose(
                english: "Reconnect to iPhone to continue the custom workout order.",
                norwegian: "Koble til iPhone for å fortsette med den tilpassede øvelsesrekkefølgen."
            )
            return
        }
        let sent = sendStrengthCommand(
            WatchStrengthCommand(
                id: UUID(),
                workoutID: snapshot.workoutID,
                kind: .skipSet,
                reps: nil,
                weightKilograms: nil,
                restSeconds: nil,
                addRestSeconds: nil,
                sentAt: Date(),
                exerciseIndex: snapshot.exerciseIndex,
                setIndex: snapshot.setIndex
            )
        )
        guard sent else { return }
        if snapshot.requiresCompanionExecutionOrder == true {
            publish { self.strengthActionPending = true }
            requestStrengthSnapshot()
            return
        }

        var updated = snapshot
        updated.timedSetCountdown = nil
        updated.restEndsAt = nil
        updated.isResting = false
        // Keep planned total stable and mark the omission separately.
        updated.skippedSets = (snapshot.skippedSets ?? 0) + 1
        updated.setCount = max(0, snapshot.setCount - 1)

        if var queue = updated.exerciseQueue,
           let exercisePosition = queue.firstIndex(where: {
               $0.index == snapshot.exerciseIndex
           }) {
            var exercise = queue[exercisePosition]
            if var plans = exercise.setPlans,
               plans.indices.contains(snapshot.setIndex) {
                plans.remove(at: snapshot.setIndex)
                exercise.setPlans = plans
            }
            let skippedLastPending =
                exercise.firstPendingSetIndex == snapshot.setIndex &&
                snapshot.setIndex == snapshot.setCount - 1
            exercise.setCount = max(exercise.setCount - 1, 0)
            exercise.skippedSets = (exercise.skippedSets ?? 0) + 1
            exercise.isCompleted = skippedLastPending || exercise.setCount == 0
            exercise.firstPendingSetIndex = exercise.isCompleted == true
                ? nil
                : min(snapshot.setIndex, max(exercise.setCount - 1, 0))
            queue[exercisePosition] = exercise
            updated.exerciseQueue = queue
            updated.currentExerciseComplete = exercise.isCompleted == true
        }

        updated.setIndex = updated.setCount > 0
            ? min(snapshot.setIndex, updated.setCount - 1) : 0
        updated.setNumber = updated.currentExerciseComplete
            ? nil : updated.setIndex + 1
        updated.allExercisesComplete =
            updated.completedSets + (updated.skippedSets ?? 0) >= updated.totalSets
        updated.updatedAt = Date()
        if !updated.currentExerciseComplete {
            applyStrengthPlanDefaults(
                to: &updated,
                exerciseIndex: updated.exerciseIndex,
                setIndex: updated.setIndex
            )
        }
        publish { self.strengthSession = updated }
        persistWorkoutRecoveryState()
    }

    /// Start the selected timed set from the Watch, even when its values
    /// are controlled on iPhone. This must be one durable command: a separate
    /// skip-rest followed by start-timer may be reordered during reconnection.
    func startNextStrengthSetAfterRest() {
        guard let snapshot = strengthSession else { return }
        guard snapshot.isResting,
              !snapshot.currentExerciseComplete,
              snapshot.targetKindRaw == "time" else {
            skipStrengthRest()
            return
        }

        let now = Date()
        let seconds = strengthTimerSeconds(snapshot)
        let sent = sendStrengthCommand(
            WatchStrengthCommand(
                id: UUID(),
                workoutID: snapshot.workoutID,
                kind: .skipRestAndStartTimedSet,
                reps: nil,
                weightKilograms: nil,
                restSeconds: nil,
                addRestSeconds: nil,
                sentAt: now,
                exerciseIndex: snapshot.exerciseIndex,
                setIndex: snapshot.setIndex
            )
        )
        guard sent else { return }

        var updated = snapshot
        updated.isResting = false
        updated.restEndsAt = nil
        updated.timedSetCountdown = WatchTimedStrengthCountdown(
            targetSeconds: seconds,
            secondsAtPause: TimeInterval(seconds),
            resumedAt: now
        )
        updated.updatedAt = now
        publish { self.strengthSession = updated }
        scheduleStrengthRestHaptic(updated)
        refreshStrengthTimedGoalHaptic()
        persistWorkoutRecoveryState()
    }

    func skipStrengthRest() {
        guard let snapshot = strengthSession else {
            return
        }

        // Advance in one durable command when the final set is done.
        // Sending skipRest + nextExercise separately can cause the second
        // action to be missed while the companion processes the first.
        if snapshot.currentExerciseComplete &&
            snapshot.hasNextExercise {
            moveToNextStrengthExercise()
            return
        }

        let sent =
            sendStrengthCommand(
                WatchStrengthCommand(
                    id: UUID(),
                    workoutID: snapshot.workoutID,
                    kind: .skipRest,
                    reps: nil,
                    weightKilograms: nil,
                    restSeconds: nil,
                    addRestSeconds: nil,
                    sentAt: Date(),
                    exerciseIndex: snapshot.exerciseIndex,
                    setIndex: snapshot.setIndex
                )
            )

        if sent {
            publish {
                var updated = snapshot
                updated.isResting = false
                updated.restEndsAt = nil
                updated.updatedAt = Date()
                self.strengthSession = updated
            }
            if let updated = strengthSession {
                scheduleStrengthRestHaptic(updated)
            }
            persistWorkoutRecoveryState()
        }
    }

    func addStrengthRest(seconds: Int = 30) {
        guard let snapshot = strengthSession else {
            return
        }

        let addedSeconds =
            max(seconds, 0)
        let sent =
            sendStrengthCommand(
                WatchStrengthCommand(
                    id: UUID(),
                    workoutID: snapshot.workoutID,
                    kind: .addRest,
                    reps: nil,
                    weightKilograms: nil,
                    restSeconds: nil,
                    addRestSeconds:
                        addedSeconds,
                    sentAt: Date(),
                    exerciseIndex: snapshot.exerciseIndex,
                    setIndex: snapshot.setIndex
                )
            )

        if sent {
            publish {
                var updated = snapshot
                let base =
                    max(
                        updated.restEndsAt ??
                            Date(),
                        Date()
                    )
                updated.isResting =
                    addedSeconds > 0
                updated.restEndsAt =
                    addedSeconds > 0
                        ? base
                            .addingTimeInterval(
                                TimeInterval(
                                    addedSeconds
                                )
                            )
                        : nil
                updated.updatedAt = Date()
                self.strengthSession = updated
            }
            if let updated = strengthSession {
                scheduleStrengthRestHaptic(updated)
            }
            persistWorkoutRecoveryState()
        }
    }

    func moveToNextStrengthExercise() {
        guard !strengthActionPending,
              let snapshot =
                strengthSession
        else {
            return
        }

        if snapshot.requiresCompanionExecutionOrder == true && !strengthCompanionReachable {
            errorMessage = ATHLTHLocalization.choose(
                english: "Reconnect to iPhone to continue the custom workout order.",
                norwegian: "Koble til iPhone for å fortsette med den tilpassede øvelsesrekkefølgen."
            )
            return
        }
        let sent =
            sendStrengthCommand(
                WatchStrengthCommand(
                    id: UUID(),
                    workoutID:
                        snapshot.workoutID,
                    kind: .nextExercise,
                    reps: nil,
                    weightKilograms: nil,
                    restSeconds: nil,
                    addRestSeconds: nil,
                    sentAt: Date(),
                    exerciseIndex:
                        snapshot.exerciseIndex,
                    setIndex:
                        snapshot.setIndex
                )
            )

        if sent && snapshot.requiresCompanionExecutionOrder == true {
            publish { self.strengthActionPending = true }
            requestStrengthSnapshot()
            return
        }
        if sent {
            applyOptimisticNextStrengthExercise(
                snapshot
            )
            if !strengthCompanionReachable,
               UserDefaults.standard.bool(forKey: WatchMotionPreferences.enabledKey),
               UserDefaults.standard.bool(forKey: WatchMotionPreferences.handsFreeKey),
               let current = strengthSession, current.exerciseIndex != snapshot.exerciseIndex {
                handleStrengthCoachTransition(from: snapshot, to: current)
            }
        }
    }

    var offersStrengthExercisePicker: Bool {
        guard kind == .strength, state == .running,
              let owner = workoutOwnerID, owner == WatchRouteStore.shared.companionAccountID,
              let snapshot = strengthSession, snapshot.supportsLiveExercisePicker == true,
              let startedAt, let companionStart = snapshot.startedAt,
              abs(startedAt.timeIntervalSince(companionStart)) <= 90
        else { return false }
        return universalWorkoutID == nil || universalWorkoutID == snapshot.workoutID
    }

    func requestStrengthExercisePicker(
        filter: WatchStrengthExerciseFilter, offset: Int, exerciseID: UUID? = nil
    ) async -> WatchStrengthExercisePickerReply? {
        guard offersStrengthExercisePicker, strengthCompanionReachable,
              let ownerID = workoutOwnerID, let watchStartedAt = startedAt,
              let workoutID = strengthSession?.workoutID
        else { return nil }

        if strengthPickerPendingAppends?.workoutID != workoutID ||
           strengthPickerPendingAppends?.ownerID != ownerID {
            let scoped = UserDefaults.standard.data(forKey: strengthPickerPendingKey).flatMap {
                try? JSONDecoder().decode(StrengthPickerPendingAppends.self, from: $0)
            }
            strengthPickerPendingAppends = scoped.flatMap {
                $0.workoutID == workoutID && $0.ownerID == ownerID && $0.requestIDs.count <= 150 ? $0 : nil
            } ?? .init(ownerID: ownerID, workoutID: workoutID, requestIDs: [:])
        }
        let requestID: UUID
        if let exerciseID, var pending = strengthPickerPendingAppends {
            if let existing = pending.requestIDs[exerciseID] {
                requestID = existing
            } else {
                guard pending.requestIDs.count < 150 else { return nil }
                requestID = UUID()
                pending.requestIDs[exerciseID] = requestID
                persistStrengthPickerPendingAppends(pending)
            }
        } else {
            requestID = UUID()
        }
        let request = WatchStrengthExercisePickerRequest(id: requestID, ownerID: ownerID,
            workoutID: workoutID, watchStartedAt: watchStartedAt, sentAt: Date(),
            filter: filter, offset: offset, exerciseID: exerciseID)
        guard let data = try? JSONEncoder().encode(request) else { return nil }

        let reply: WatchStrengthExercisePickerReply? = await withCheckedContinuation { continuation in
            // No background queue. If a reply is lost, repeating the same
            // selection during this workout reuses the same idempotency key.
            WCSession.default.sendMessage([
                WatchTransferMetadataKey.kind: WatchStrengthExercisePickerRequest.transportKind,
                WatchTransferMetadataKey.payload: data
            ], replyHandler: { payload in
                guard let data = payload[WatchTransferMetadataKey.payload] as? Data, data.count <= 16_384,
                      let response = try? JSONDecoder().decode(WatchStrengthExercisePickerReply.self, from: data),
                      response.requestID == requestID,
                      response.options.count <= WatchStrengthExercisePickerReply.maxOptions
                else { continuation.resume(returning: nil); return }
                continuation.resume(returning: response)
            }, errorHandler: { _ in continuation.resume(returning: nil) })
        }

        guard workoutOwnerID == ownerID, ownerID == WatchRouteStore.shared.companionAccountID,
              strengthSession?.workoutID == workoutID, startedAt == watchStartedAt else { return nil }
        if let exerciseID, reply?.status == .queued, var pending = strengthPickerPendingAppends {
            pending.requestIDs.removeValue(forKey: exerciseID)
            persistStrengthPickerPendingAppends(pending)
        }
        return reply
    }

    private func persistStrengthPickerPendingAppends(_ pending: StrengthPickerPendingAppends) {
        strengthPickerPendingAppends = pending
        if pending.requestIDs.isEmpty {
            UserDefaults.standard.removeObject(forKey: strengthPickerPendingKey)
        } else if let data = try? JSONEncoder().encode(pending) {
            UserDefaults.standard.set(data, forKey: strengthPickerPendingKey)
        }
    }

    private var strengthCompanionReachable:
        Bool {
        WCSession.isSupported() &&
        WCSession.default.activationState ==
            .activated &&
        WCSession.default.isReachable
    }

    private func applyOptimisticStrengthCompletion(
        _ snapshot:
            WatchStrengthSessionSnapshot
    ) {
        var updated = snapshot
        updated.completedSets =
            min(
                snapshot.completedSets + 1,
                snapshot.totalSets
            )

        updated.timedSetCountdown = nil
        updated.setEffortStartedAt = nil

        let nextSetIndex =
            snapshot.setIndex + 1

        if nextSetIndex <
            snapshot.setCount {
            updated.setIndex =
                nextSetIndex
            updated.setNumber =
                nextSetIndex + 1
            updated.currentExerciseComplete =
                false
            updated.allExercisesComplete =
                false
            applyStrengthPlanDefaults(
                to: &updated,
                exerciseIndex:
                    snapshot.exerciseIndex,
                setIndex:
                    nextSetIndex
            )
        } else {
            updated.currentExerciseComplete =
                true
            updated.setNumber =
                snapshot.setCount
            updated.allExercisesComplete =
                updated.completedSets >=
                    updated.totalSets
        }

        if snapshot.draftRestSeconds > 0 &&
            !updated.allExercisesComplete {
            updated.isResting = true
            updated.restEndsAt =
                Date()
                    .addingTimeInterval(
                        TimeInterval(
                            snapshot
                                .draftRestSeconds
                        )
                    )
        } else {
            updated.isResting = false
            updated.restEndsAt = nil
        }

        updated.updatedAt = Date()

        publish {
            self.strengthSession = updated
            self.strengthActionPending =
                false
        }
        // The local Watch rest begins immediately, even offline. Do not
        // wait for the iPhone round trip to schedule the completion haptic.
        scheduleStrengthRestHaptic(updated)
        persistWorkoutRecoveryState()
    }

    private func applyOptimisticNextStrengthExercise(
        _ snapshot:
            WatchStrengthSessionSnapshot
    ) {
        guard let queue = snapshot.exerciseQueue else { return }
        let later = queue.first {
            $0.index > snapshot.exerciseIndex && $0.isCompleted != true
        }
        let earlier = queue.first {
            $0.index < snapshot.exerciseIndex && $0.isCompleted != true
        }
        guard let next = later ?? earlier
        else {
            publish {
                self.strengthActionPending =
                    false
            }
            return
        }

        var updated = snapshot
        updated.setEffortStartedAt = nil
        updated.timedSetCountdown = nil
        updated.exerciseIndex =
            next.index
        updated.exerciseName =
            next.name
        updated.isEmbeddedRunningInterval = next.isEmbeddedRunningInterval
        updated.isUnilateral = next.isUnilateral
        updated.primaryMuscles =
            next.primaryMuscles
        updated.setIndex = next.firstPendingSetIndex ?? 0
        updated.setCount = next.setCount
        updated.setNumber = next.setCount > 0
            ? updated.setIndex + 1 : nil
        updated.currentExerciseComplete =
            next.setCount == 0
        updated.hasNextExercise =
            queue.contains { $0.index != next.index && $0.isCompleted != true }
        updated.allExercisesComplete =
            false
        applyStrengthPlanDefaults(
            to: &updated,
            exerciseIndex:
                next.index,
            setIndex: updated.setIndex
        )
        updated.isResting = false
        updated.restEndsAt = nil
        updated.updatedAt = Date()

        publish {
            self.strengthSession = updated
            self.strengthActionPending =
                false
        }
        persistWorkoutRecoveryState()
    }

    func requestStrengthSnapshot() {
        sendStrengthCommand(
            WatchStrengthCommand(
                id: UUID(),
                workoutID: strengthSession?.workoutID,
                kind: .requestSnapshot,
                reps: nil,
                weightKilograms: nil,
                restSeconds: nil,
                addRestSeconds: nil,
                sentAt: Date(),
                initiatedOnWatch:
                    workoutInitiatedLocallyOnWatch,
                bootstrapSnapshot:
                    workoutInitiatedLocallyOnWatch
                        ? strengthSession
                        : nil
            )
        )
    }

    @discardableResult
    private func sendStrengthCommand(
        _ rawCommand: WatchStrengthCommand
    ) -> Bool {
        var command = rawCommand
        // Pin ownership to the workout's original account, not whoever
        // happens to be signed in on iPhone when an offline packet arrives.
        command.accountOwnerID = workoutOwnerID
        if command.kind == .requestSnapshot,
           command.bootstrapSnapshot == nil,
           workoutInitiatedLocallyOnWatch {
            command.bootstrapSnapshot =
                strengthSession
        }

        guard let data =
                try? JSONEncoder()
                    .encode(command)
        else {
            return false
        }

        ATHLTHWatchStrengthCommandJournal.append(command, to: &strengthCommandJournal)

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind
                    .strengthCommand
                    .rawValue,
            WatchTransferMetadataKey.payload:
                data,
            WatchTransferMetadataKey.sentAt:
                command.sentAt
                    .timeIntervalSince1970
        ]

        if WCSession.isSupported(),
           WCSession.default.activationState ==
                .activated {
            // Always queue a durable copy. sendMessage remains the low-latency
            // fast path, while transferUserInfo guarantees replay after hours
            // away from iPhone or the internet.
            WCSession.default.transferUserInfo(
                payload
            )

            if WCSession.default.isReachable {
                WCSession.default.sendMessage(
                    payload,
                    replyHandler: nil,
                    errorHandler: nil
                )
            }
        }

        // No companion session is required for local Watch logging. The full
        // journal is also embedded in WatchWorkoutResult at finish.
        persistWorkoutRecoveryState()
        return true
    }

    private func ensureStandaloneStrengthSession(
        title: String =
            ATHLTHLocalization.choose(
                english: "Freestyle Strength",
                norwegian: "Fri styrke"
            )
    ) {
        guard strengthSession == nil else {
            return
        }

        let workoutID = UUID()
        let setPlans =
            (1...3).map {
                WatchStrengthSetPlan(
                    setNumber: $0,
                    reps: 8,
                    weightKilograms: 20,
                    restSeconds: 90,
                    isWarmUp: nil
                )
            }

        let exercise =
            WatchStrengthExerciseSummary(
                index: 0,
                name:
                    ATHLTHLocalization.choose(
                        english: "Strength",
                        norwegian: "Styrke"
                    ),
                primaryMuscles: [],
                setCount: setPlans.count,
                instructions: [],
                secondaryMuscles: [],
                equipment: [],
                setPlans: setPlans
            )

        let snapshot =
            WatchStrengthSessionSnapshot(
                workoutID: workoutID,
                title: title,
                exerciseIndex: 0,
                exerciseCount: 1,
                exerciseName:
                    exercise.name,
                primaryMuscles: [],
                setIndex: 0,
                setCount:
                    exercise.setCount,
                setNumber: 1,
                completedSets: 0,
                totalSets:
                    exercise.setCount,
                draftReps: 8,
                draftWeightKilograms: 20,
                draftRestSeconds: 90,
                draftDurationSeconds: nil,
                draftResistanceLevel: nil,
                targetKindRaw: "reps",
                loadKindRaw:
                    "weightKilograms",
                isResting: false,
                restEndsAt: nil,
                currentExerciseComplete:
                    false,
                hasNextExercise: false,
                allExercisesComplete: false,
                updatedAt: Date(),
                inputMode: .appleWatch,
                draftRPE: 8,
                draftRIR: 2,
                isWarmUp: false,
                effortMetricRaw: "rpe",
                exerciseQueue: [exercise],
                startedAt: Date(),
                plannedSessionID: nil,
                allowsLiveExerciseBuilding:
                    true
            )

        strengthCommandJournal = []
        publish {
            self.strengthSession =
                snapshot
            self.strengthActionPending =
                false
        }
        persistWorkoutRecoveryState()
    }

    private func markStandaloneStrengthStarted() {
        guard var snapshot =
                strengthSession
        else {
            return
        }

        let now = Date()
        snapshot.startedAt = now
        snapshot.updatedAt = now
        snapshot.inputMode =
            .appleWatch
        snapshot.isResting = false
        snapshot.restEndsAt = nil
        snapshot.timedSetCountdown = nil
        snapshot.completedSets = 0
        snapshot.allExercisesComplete =
            false
        snapshot.currentExerciseComplete =
            false
        snapshot.exerciseIndex = 0
        snapshot.setIndex = 0
        snapshot.setNumber =
            snapshot.setCount > 0
                ? 1
                : nil

        if let first =
                snapshot.exerciseQueue?
                    .sorted(by: {
                        $0.index < $1.index
                    })
                    .first {
            snapshot.exerciseName =
                first.name
            snapshot.primaryMuscles =
                first.primaryMuscles
            snapshot.setCount =
                first.setCount
            snapshot.hasNextExercise =
                (snapshot.exerciseQueue?.count ??
                    0) > 1
            applyStrengthPlanDefaults(
                to: &snapshot,
                exerciseIndex:
                    first.index,
                setIndex: 0
            )
        }

        strengthCommandJournal = []
        publish {
            self.strengthSession =
                snapshot
            self.strengthActionPending =
                false
        }
        persistWorkoutRecoveryState()
    }

    private func applyStrengthPlanDefaults(
        to snapshot:
            inout WatchStrengthSessionSnapshot,
        exerciseIndex: Int,
        setIndex: Int
    ) {
        guard let exercise =
                snapshot.exerciseQueue?
                    .first(
                        where: {
                            $0.index ==
                                exerciseIndex
                        }
                    ),
              let plans =
                exercise.setPlans,
              plans.indices.contains(setIndex)
        else {
            return
        }

        let plan = plans[setIndex]
        snapshot.isOpenEndedTimedSet = plan.openEndedTime == true
        snapshot.setEffortStartedAt = nil
        if plan.openEndedTime == true {
            snapshot.targetKindRaw = "time"
        }
        snapshot.isEmbeddedRunningInterval = exercise.isEmbeddedRunningInterval
        snapshot.isUnilateral = exercise.isUnilateral
        snapshot.embeddedRunningPhaseTitle = plan.hybridPhaseTitle
        snapshot.embeddedRunningPhaseKind = plan.hybridPhaseKind
        snapshot.embeddedRunningTargetHeartRateZone = plan.hybridTargetHeartRateZone
        snapshot.embeddedRunningTargetPaceSecondsPerKilometer =
            plan.hybridTargetPaceSecondsPerKilometer

        if let reps = plan.reps {
            snapshot.draftReps =
                max(reps, 0)
            snapshot
                .targetKindRaw =
                "reps"
        }

        if let duration =
                plan.durationSeconds {
            snapshot.draftDurationSeconds =
                max(duration, 0)
            snapshot
                .targetKindRaw =
                "time"
        } else {
            snapshot.draftDurationSeconds =
                nil
        }

        if let weight =
                plan.weightKilograms {
            snapshot.draftWeightKilograms =
                max(weight, 0)
            snapshot.loadKindRaw =
                "weightKilograms"
        }

        if let resistance =
                plan.resistanceLevel {
            snapshot.draftResistanceLevel =
                min(max(resistance, 1), 10)
            snapshot.loadKindRaw =
                "resistanceLevel"
        } else {
            snapshot.draftResistanceLevel =
                nil
        }

        if let rest =
                plan.restSeconds {
            snapshot.draftRestSeconds =
                min(max(rest, 0), 600)
        }

        if let targetRPE =
                plan.targetRPE {
            snapshot.draftRPE =
                min(
                    max(targetRPE, 1),
                    10
                )
        }

        if let targetRIR =
                plan.targetRIR {
            snapshot.draftRIR =
                min(
                    max(targetRIR, 0),
                    5
                )
        }

        snapshot.isWarmUp =
            plan.isWarmUp
    }

    var isGhostRace: Bool {
        kind == .running && (structuredRunningWorkout?.soloGhostRace == true || ghostRaceTitle != nil)
    }

    /// The first page in any Ghost Race. Nil until the race itself begins.
    var ghostDuel: ATHLTHGhostDuelState? {
        guard kind == .running else { return nil }
        if let plan = structuredRunningWorkout, let raceIndex = plan.soloGhostStepIndex {
            guard let solo = soloGhostLiveState else { return nil }
            let step = plan.steps[raceIndex]
            let timeline = ATHLTHSoloGhostTimeline(step: step)
            return ATHLTHGhostDuelState(
                opponent: "Ghost", elapsed: solo.elapsed, meters: solo.meters, gapSeconds: solo.gapSeconds,
                leadMeters: solo.leadMeters, targetMeters: step.distanceMeters,
                ghostFinishSeconds: step.distanceMeters.flatMap { timeline?.elapsed(atMeters: $0) },
                finished: structuredWorkoutComplete)
        }
        guard ghostRaceTitle != nil else { return nil }
        var elapsed = elapsedTime
        if structuredRunningWorkout?.deferRouteUntilMain == true {
            guard structuredStepIndex > 0, !awaitingMainStart else { return nil }
            elapsed = max(0, elapsedTime - (ghostMainStartElapsedTime ?? structuredStepStartElapsedTime))
        }
        // An old GPS position is not evidence of a lead.
        let fresh = state == .running && !automaticPauseActive &&
            (ghostComparisonUpdatedAt.map { (-5...25).contains(Date().timeIntervalSince($0)) } ?? false)
        return ATHLTHGhostDuelState(
            opponent: ghostRaceConfiguration?.opponentName ?? "Ghost", elapsed: elapsed,
            meters: max(0, distanceMeters - routeLegDistanceOffsetMeters),
            gapSeconds: fresh ? ghostTimeDeltaSeconds : nil, leadMeters: fresh ? ghostDistanceDeltaMeters : nil,
            targetMeters: ghostRaceConfiguration?.routeDistanceMeters,
            ghostFinishSeconds: ghostRaceConfiguration?.referenceDuration)
    }

    /// Live position against a digital pacer, from the recorded race step.
    var soloGhostLiveState: (leadMeters: Double, gapSeconds: Double, elapsed: Double, meters: Double)? {
        guard let workout = structuredRunningWorkout, let raceIndex = workout.soloGhostStepIndex,
              let timeline = ATHLTHSoloGhostTimeline(step: workout.steps[raceIndex]) else { return nil }
        let elapsed: Double
        let meters: Double
        if let recorded = recordedStructuredRunSteps.first(where: { $0.index == raceIndex }) {
            elapsed = recorded.activeSeconds
            meters = recorded.distanceMeters
        } else {
            // During the warm-up the ghost has not started yet.
            guard !awaitingMainStart, !structuredWorkoutComplete,
                  structuredStepIndex == raceIndex else { return nil }
            elapsed = max(0, currentStructuredStepElapsedTime)
            meters = max(0, currentStructuredStepDistanceMeters)
        }
        guard let lead = timeline.lead(elapsed: elapsed, meters: meters),
              let gap = timeline.timeGap(elapsed: elapsed, meters: meters) else { return nil }
        return (lead, gap, elapsed, meters)
    }

    /// Rebuild Ghost from recorded steps and the current active step. This
    /// keeps the comparison continuous across intervals without a second
    /// timer or accumulating the same HealthKit sample twice.
    var intervalGhostLiveLeadMeters: Double? {
        if structuredRunningWorkout?.soloGhostRace == true { return soloGhostLiveState?.leadMeters }
        guard let workout = structuredRunningWorkout,
              let configuration = workout.intervalGhostConfiguration,
              configuration.isEnabled, configuration.isValid,
              workout.steps.indices.contains(structuredStepIndex)
        else { return nil }
        var progress = ATHLTHIntervalGhostPacer.VirtualProgress()
        for recorded in recordedStructuredRunSteps.sorted(by: { $0.index < $1.index }) {
            guard workout.steps.indices.contains(recorded.index) else { continue }
            let step = workout.steps[recorded.index]
            guard let next = configuration.progress(
                from: progress, segmentID: step.ghostSourceSegmentID ?? step.id,
                kind: intervalGhostKind(for: step),
                elapsedSeconds: recorded.activeSeconds,
                actualMeters: recorded.distanceMeters
            ) else { return nil }
            progress = next
        }
        if !awaitingMainStart && !structuredWorkoutComplete {
            let step = workout.steps[structuredStepIndex]
            guard let next = configuration.progress(
                from: progress, segmentID: step.ghostSourceSegmentID ?? step.id,
                kind: intervalGhostKind(for: step),
                elapsedSeconds: currentStructuredStepElapsedTime,
                actualMeters: currentStructuredStepDistanceMeters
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

    var currentStructuredRunningStep: WatchRunningWorkoutStep? {
        guard let structuredRunningWorkout,
              structuredRunningWorkout.steps.indices.contains(
                structuredStepIndex
              )
        else {
            return nil
        }

        return structuredRunningWorkout.steps[structuredStepIndex]
    }

    var isWorkoutPresented: Bool {
        switch state {
        case .idle, .failed:
            return false
        case .preparing, .running, .paused, .ending, .completed:
            return true
        }
    }

    var isActive: Bool {
        state == .running || state == .paused
    }

    func configureCompanionWorkoutActivity(
        _ activity: WatchWorkoutActivityState
    ) {
        guard activity.updatedAt >=
                companionWorkoutActivity?
                    .updatedAt ??
                .distantPast
        else {
            return
        }

        companionWorkoutActivity =
            activity
    }

    /// Snapshot only when the user asks. No model call or recording mutation.
    func coachReflectionSnapshot() -> ATHLTHCoachReflection? {
        if state == .completed, let result = completedResult {
            let summary = ATHLTHWorkoutSummaryEngine(
                duration: result.duration, distanceMeters: result.distanceMeters,
                activity: result.isSports == true ? "sports" : result.kind.rawValue,
                completedSets: result.strengthSnapshot?.completedSets
            )
            return ATHLTHCoachReflection(
                activity: result.isSports == true ? "sports" : result.kind.rawValue,
                completed: true, elapsedSeconds: summary.durationSeconds,
                distanceMeters: summary.distanceMeters,
                paceSecondsPerKilometer: summary.paceSecondsPerKilometer,
                heartRateBPM: result.averageHeartRate, completedSets: summary.completedSets,
                planned: result.plannedCalendarSessionID != nil || result.structuredWorkoutSourceID != nil
            )
        }
        guard state == .running || state == .paused else { return nil }
        let measuredPace = state == .running && ATHLTHCoachSensorFreshness.validPace(
            currentPaceSecondsPerKilometer, sampledAt: coachPaceSampleAt
        ) ? currentPaceSecondsPerKilometer : nil
        return ATHLTHCoachReflection(
            activity: kind.rawValue, completed: false, elapsedSeconds: elapsedTime,
            distanceMeters: kind.supportsDistanceMetric ? distanceMeters : nil,
            paceSecondsPerKilometer: measuredPace,
            heartRateBPM: hasFreshHeartRate ? heartRate : nil,
            completedSets: strengthSession?.completedSets,
            planned: structuredRunningWorkout != nil || plannedCalendarSessionID != nil
        )
    }

    func requestAIConversationOnIPhone() {
        guard isActive else { return }
        guard WCSession.isSupported(),
              WCSession.default.activationState == .activated,
              WCSession.default.isReachable
        else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Open ATHLTH on iPhone to request an AI Coach conversation.",
                norwegian: "Åpne ATHLTH på iPhone for å be om en AI-samtale."
            )
            return
        }
        // No durable transferUserInfo. Stale requests never launch consent.
        WCSession.default.sendMessage([
            WatchTransferMetadataKey.kind:
                WatchTransferKind.aiCoachConversationRequest.rawValue,
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ], replyHandler: nil, errorHandler: nil)
    }

    private func localWorkoutStartAllowed()
        async -> Bool {
        let owner = WatchRouteStore.shared.companionAccountID
        guard ATHLTHWatchStartPreflightAdmissionPolicy.hasLinkedAccount(owner) else {
            errorMessage = WatchWorkoutError.accountSetupRequired.localizedDescription
            return false
        }
        stalePhoneActivity = nil
        let lastKnown = companionWorkoutActivity

        guard WCSession.isSupported() else {
            return offlineAdmission()
        }

        let session =
            WCSession.default

        guard
            session.activationState ==
                .activated,
            session.isReachable
        else {
            // Preserve standalone/offline Watch workouts. When the iPhone is
            // disconnected, use the last durable activity state we have.
            return offlineAdmission()
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind
                    .workoutStartGuard
                    .rawValue,
            WatchTransferMetadataKey.sentAt:
                Date()
                    .timeIntervalSince1970
        ]

        let allowed: Bool? = await withCheckedContinuation {
            (continuation: CheckedContinuation<Bool?, Never>) in
            let completion = WatchStartGuardContinuation(continuation)

            session.sendMessage(
                payload,
                replyHandler: completion.makeReplyHandler(),
                errorHandler: completion.makeErrorHandler()
            )

            // If the iPhone stops replying, standalone Watch recording
            // must still be possible without indefinitely hanging START.
            Task {
                try? await Task.sleep(for: .seconds(3))
                completion.complete(nil)
            }
        }

        // Do not start under a different account if setup changed during
        // the asynchronous guard. Reachability itself is not required.
        guard ATHLTHWatchStartPreflightAdmissionPolicy.sameLinkedAccount(
            owner, current: WatchRouteStore.shared.companionAccountID
        ) else {
            errorMessage = WatchWorkoutError.accountSetupRequired.localizedDescription
            return false
        }
        // Also check after the wait, as an iPhone session could have
        // become active while the connectivity request was pending.
        if allowed == true, companionWorkoutActivity == lastKnown {
            companionWorkoutActivity = nil
        }
        if allowed == nil { return offlineAdmission() }
        guard allowed != false,
              companionWorkoutActivity?.isActive != true
        else {
            errorMessage =
                ATHLTHLocalization.choose(
                    english:
                        "A workout is already running on iPhone. Finish it before starting another workout.",
                    norwegian:
                        "En økt kjører allerede på iPhone. Avslutt den før du starter en ny økt."
                )
            return false
        }

        return true
    }

    // Query actual HealthKit state before starting another workout.
    func currentWorkoutActivityForProbe() -> WatchWorkoutActivityState {
        let recording: Bool
        switch state {
        case .preparing, .running, .paused, .ending:
            recording = true
        case .idle, .completed, .failed:
            recording = false
        }
        let healthKitActive =
            workoutSession?.state == .running ||
            workoutSession?.state == .paused
        let active = recording || healthKitActive || recoveryInProgress
        return WatchWorkoutActivityState(
            isActive: active,
            title: active ? kind.title : nil,
            updatedAt: Date(),
            // Only an actually running/paused HealthKit session proves
            // the remote start, not an allocated but unstarted session.
            relayRequestID: healthKitActive ? activeRelayRequestID : nil,
            discardedWorkoutID: active ? nil : lastDiscardedWorkoutID
        )
    }

    /// Only the minimal terminal proof is journaled. Full workout results
    /// stay in the existing WatchConnectivity result path and HealthKit.
    private func relayCompletionOutbox() -> [WatchRemoteLaunchCompletionReceipt] {
        guard let data = UserDefaults.standard.data(
            forKey: relayCompletionOutboxKey
        ), let records = try? JSONDecoder().decode(
            [WatchRemoteLaunchCompletionReceipt].self, from: data
        ) else { return [] }
        return records.filter {
            $0.endedAt >= Date().addingTimeInterval(-30 * 86_400)
        }
    }

    private func deliverRelayCompletionProof(
        _ proof: WatchRemoteLaunchCompletionReceipt,
        durable: Bool = true
    ) {
        guard WCSession.isSupported(),
              WCSession.default.activationState == .activated,
              let data = try? JSONEncoder().encode(proof)
        else { return }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind.workoutRemoteLaunchCompletion.rawValue,
            WatchTransferMetadataKey.payload: data,
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ]
        let session = WCSession.default
        if durable {
            session.transferUserInfo(payload)
        }
        if session.isReachable {
            session.sendMessage(
                payload, replyHandler: nil, errorHandler: nil
            )
        }
    }

    private func rememberRelayCompletionProof(
        for result: WatchWorkoutResult
    ) {
        guard let proof = WatchRemoteLaunchCompletionReceipt(
            result: result
        ) else { return }
        var records = relayCompletionOutbox()
        guard !records.contains(proof) else { return }
        records.append(proof)
        records = Array(records.suffix(64))
        if let data = try? JSONEncoder().encode(records) {
            // Persist before any WatchConnectivity side effect so Watch
            // process termination cannot erase a completed HealthKit proof.
            UserDefaults.standard.set(
                data, forKey: relayCompletionOutboxKey
            )
        }
        deliverRelayCompletionProof(proof)
    }

    /// Called after WatchConnectivity activation, including cold relaunch.
    /// Replays receipt IDs only; iPhone de-duplicates by exact request and
    /// HealthKit UUID, so repeated delivery never imports a workout twice.
    func replayRelayCompletionProofs(durable: Bool = true) {
        if !durable {
            // Reachability can bounce repeatedly while iPhone wakes.
            // Resend directly without adding another durable queue entry.
            let now = Date()
            guard now.timeIntervalSince(lastLiveRelayCompletionReplayAt) >= 60
            else { return }
            lastLiveRelayCompletionReplayAt = now
        }
        for proof in relayCompletionOutbox() {
            deliverRelayCompletionProof(proof, durable: durable)
        }
    }

    func syncWorkoutActivityStateToPhone() {
        reportWorkoutActivityStateToPhone(
            state,
            force: true
        )
    }

    private func reportWorkoutActivityStateToPhone(
        _ workoutState: WatchWorkoutState,
        force: Bool = false
    ) {
        let active: Bool
        switch workoutState {
        case .preparing,
             .running,
             .paused,
             .ending:
            active = true
        case .idle,
             .completed,
             .failed:
            active = false
        }

        let activity =
            WatchWorkoutActivityState(
                isActive: active,
                title:
                    active
                        ? kind.title
                        : nil,
                updatedAt: Date(),
                relayRequestID: (
                    workoutSession?.state == .running ||
                    workoutSession?.state == .paused
                ) ? activeRelayRequestID : nil,
                discardedWorkoutID: active ? nil : lastDiscardedWorkoutID
            )

        if !force,
           let previous =
                lastReportedWorkoutActivity,
           previous.isActive ==
                activity.isActive,
           previous.title == activity.title,
           previous.relayRequestID == activity.relayRequestID,
           previous.discardedWorkoutID == activity.discardedWorkoutID {
            return
        }

        guard
            WCSession.isSupported(),
            let data =
                try? JSONEncoder().encode(
                    activity
                )
        else {
            return
        }

        let session =
            WCSession.default

        guard session.activationState ==
                .activated
        else {
            return
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind
                    .workoutActivityState
                    .rawValue,
            WatchTransferMetadataKey.payload:
                data,
            WatchTransferMetadataKey.sentAt:
                activity.updatedAt
                    .timeIntervalSince1970
        ]

        session.transferUserInfo(payload)
        // Mark as reported only after the durable delivery has been queued.
        lastReportedWorkoutActivity = activity

        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    func recoverActiveWorkout() async {
        guard workoutSession == nil,
              !recoveryInProgress
        else {
            return
        }

        recoveryInProgress = true
        // A recovered session gets its original start source from the saved
        // snapshot. Do not overwrite that source in defer after recovery.
        workoutInitiatedLocallyOnWatch = false
        defer {
            recoveryInProgress = false
        }

        do {
            guard let recovered =
                    try await healthStore
                        .recoverActiveWorkoutSession()
            else {
                clearPersistedWorkoutState()
                reportWorkoutActivityStateToPhone(.idle, force: true)
                return
            }

            let configuration =
                recovered.workoutConfiguration
            let recoveredKind =
                kind(
                    for:
                        configuration
                            .activityType
                )
            let builder =
                recovered
                    .associatedWorkoutBuilder()

            recovered.delegate = self
            builder.delegate = self
            builder.dataSource =
                HKLiveWorkoutDataSource(
                    healthStore: healthStore,
                    workoutConfiguration:
                        configuration
                )

            // Request the actual Watch heart-rate stream for every sport,
            // including free walking and recovered HealthKit recordings.
            if let heartType = HKObjectType.quantityType(forIdentifier: .heartRate) {
                builder.dataSource?.enableCollection(for: heartType, predicate: nil)
            }

            if configuration.activityType == .play,
               let type = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) {
                builder.dataSource?.enableCollection(for: type, predicate: nil)
            }
            workoutSession = recovered
            workoutBuilder = builder
            collectingHybridTreadmillDistance = false
            finishing = false
            kind = recoveredKind
            activeSportCategory = configuration.activityType == .play ? .other : nil
            universalWorkoutID = nil
            // A missing or unrelated checkpoint must not inherit the
            // previous recorder's account or relay identity. Recovery
            // may continue even when account setup is no longer available.
            workoutOwnerID = nil
            activeRelayRequestID = nil
            plannedCalendarSessionID = nil
            startedAt =
                recovered.startDate ??
                builder.startDate ??
                Date()

            restorePersistedWorkoutState(
                expectedKind: recoveredKind
            )
            appleLiveHeartRateZones = nil
            captureAppleLiveHeartRateZones(from: builder)
            synchronizeHybridTreadmillSensors()

            if usesOutdoorGPS,
               let seriesBuilder =
                    builder.seriesBuilder(
                        for:
                            HKSeriesType
                                .workoutRoute()
                    ) as? HKWorkoutRouteBuilder {
                routeBuilder = seriesBuilder
                locationManager
                    .requestWhenInUseAuthorization()
                locationManager
                    .allowsBackgroundLocationUpdates =
                    true
                locationManager
                    .startUpdatingLocation()
            } else {
                routeBuilder = nil
                locationManager.stopUpdatingLocation()
                locationManager.allowsBackgroundLocationUpdates = false
            }

            updateFinalStatistics(
                from: builder
            )
            elapsedTime =
                builder.elapsedTime

            switch recovered.state {
            case .running:
                publishState(.running)
            case .paused:
                publishState(.paused)
            case .stopped, .ended:
                publishState(.ending)
            default:
                publishState(.preparing)
            }

            if recovered.state == .running ||
                recovered.state == .paused {
                startTimer()
            }

            persistWorkoutRecoveryState()

            // A crash during finalization can restore an already-ended
            // HealthKit session. Resume its save sequence rather than leave
            // an indefinitely "ending" workout or lose its recorded data.
            if recovered.state == .ended {
                finishWorkout(at: recovered.endDate ?? Date())
            } else if recovered.state == .stopped {
                // .stopped is not .ended; end the recovered session so the
                // normal delegate can save the workout builder once.
                recovered.end()
            }

            if recovered.state == .running ||
                recovered.state == .paused {
                // Recovery must not wait for the companion to wake up.
                scheduleMirrorConnection(recovered)
                WatchHomeAssistantBridge.shared
                    .workoutStarted(
                        kind: kind,
                        startedAt: startedAt
                    )
            }
        } catch {
            fail(message: ATHLTHLocalization.choose(
                english: "ATHLTH couldn't recover the active workout: \(error.localizedDescription)",
                norwegian: "ATHLTH kunne ikke gjenoppta økten. \(error.localizedDescription)"
            ))
        }
    }

    /// A prepared card must not rewrite the old source's route, interval
    /// plan or owner during HealthKit recovery or after a failed save.
    func canAcceptPreparedWorkout() -> Bool {
        ATHLTHWatchStartPreflightAdmissionPolicy.canReserve(
            pendingID: pendingWorkoutStartAdmissionID
        ) && ATHLTHWatchWorkoutStartAdmissionPolicy.canPrepare(
            active: isActive, preparing: state == .preparing,
            ending: state == .ending, finishing: finishing,
            recovering: recoveryInProgress,
            hasExistingSession: workoutSession != nil
        )
    }

    @discardableResult
    func startPreparedWorkout(
        kind: WatchWorkoutKind,
        route: WatchRouteTransfer? = nil,
        indoor: Bool? = nil,
        initiatedByIPhone: Bool = false,
        simplePresentation: Bool? = nil
    ) async -> UUID? {
        guard ATHLTHWatchStartPreflightAdmissionPolicy.canReserve(
            pendingID: pendingWorkoutStartAdmissionID
        ), ATHLTHWatchWorkoutStartAdmissionPolicy.canPrepare(
            active: isActive,
            preparing: state == .preparing,
            ending: state == .ending,
            finishing: finishing,
            recovering: recoveryInProgress,
            hasExistingSession: workoutSession != nil
        ) else { return nil }

        let admissionID = UUID()
        pendingWorkoutStartAdmissionID = admissionID
        defer {
            if pendingWorkoutStartAdmissionID == admissionID {
                pendingWorkoutStartAdmissionID = nil
            }
        }

        guard await localWorkoutStartAllowed()
        else {
            return nil
        }

        // A new start may have claimed the session while we awaited
        // iPhone connectivity. Do not reset another live workout.
        guard pendingWorkoutStartAdmissionID == admissionID,
              ATHLTHWatchWorkoutStartAdmissionPolicy.canPrepare(
            active: isActive,
            preparing: state == .preparing,
            ending: state == .ending,
            finishing: finishing,
            recovering: recoveryInProgress,
            hasExistingSession: workoutSession != nil
        ) else { return nil }


        self.simplePresentation = simplePresentation
        workoutInitiatedLocallyOnWatch =
            ATHLTHWatchPreparedLaunchOriginPolicy.startedLocallyOnWatch(
                initiatedByIPhone: initiatedByIPhone
            )

        if kind == .strength {
            ensureStandaloneStrengthSession()
            markStandaloneStrengthStarted()
        }

        let configuration =
            HKWorkoutConfiguration()
        configuration.activityType =
            activityType(for: kind)
        configuration.locationType =
            indoor.map {
                $0 ? .indoor : .outdoor
            } ??
            (
                kind.usesOutdoorLocation
                    ? .outdoor
                    : .indoor
            )

        return await start(
            configuration: configuration,
            kind: kind,
            route: route
        )
    }

    private func persistWorkoutRecoveryState() {
        guard state != .idle,
              state != .completed
        else {
            return
        }

        let snapshot =
            WatchPersistedWorkoutState(
                kind: kind,
                sportCategory: activeSportCategory,
                universalWorkoutID: universalWorkoutID,
                startedAt: startedAt,
                accountOwnerID: workoutOwnerID,
                initiatedLocallyOnWatch: workoutInitiatedLocallyOnWatch,
                relayRequestID: activeRelayRequestID,
                plannedCalendarSessionID: plannedCalendarSessionID,
                simplePresentation: simplePresentation,
                plannedRoute: plannedRoute,
                audioCoach:
                    audioCoachConfiguration,
                structuredRunningWorkout:
                    structuredRunningWorkout,
                structuredStepIndex:
                    structuredStepIndex,
                structuredStepStartElapsedTime:
                    structuredStepStartElapsedTime,
                structuredStepStartDistanceMeters:
                    structuredStepStartDistanceMeters,
                awaitingMainStart: awaitingMainStart,
                recordedRunningSteps: recordedStructuredRunSteps,
                structuredWorkoutComplete: structuredWorkoutComplete,
                ghostRace:
                    ghostRaceConfiguration,
                lapSummaries:
                    lapSummaries,
                lapCount: lapCount,
                lastLapElapsedTime:
                    lastLapElapsedTime,
                lastLapDistanceMeters:
                    lastLapDistanceMeters,
                automaticPauseCount:
                    automaticPauseCount,
                automaticPauseEnabled:
                    automaticPauseEnabled,
                indoorVenue: switchedIndoorVenue,
                returningToRouteStart: returningToRouteStart,
                routeLegDistanceOffsetMeters: routeLegDistanceOffsetMeters,
                strengthSession:
                    strengthSession,
                strengthCommands:
                    strengthCommandJournal,
                hybridDistanceAnchor:
                    hybridDistanceAnchor,
                climbByStep: climbByStep.isEmpty ? nil : climbByStep
            )

        guard let data =
                try? JSONEncoder()
                    .encode(snapshot)
        else {
            return
        }

        UserDefaults.standard.set(
            data,
            forKey: recoveryDefaultsKey
        )
    }

    private func restorePersistedWorkoutState(
        expectedKind: WatchWorkoutKind
    ) {
        guard let data =
                UserDefaults.standard.data(
                    forKey:
                        recoveryDefaultsKey
                ),
              let snapshot =
                try? JSONDecoder().decode(
                    WatchPersistedWorkoutState.self,
                    from: data
                ),
              ATHLTHWatchRecoveredIdentityPolicy.matchesOriginalSession(
                  expectedKind: expectedKind,
                  savedKind: snapshot.kind,
                  healthKitStartedAt: startedAt,
                  savedStartedAt: snapshot.startedAt
              )
        else {
            // The HKWorkout is real, but this snapshot belongs to another
            // recording. Never attach its account, relay, goals or stages.
            return
        }

        startedAt =
            startedAt ??
            snapshot.startedAt
        // Only restore an original ID when the recovered HK session has
        // the same start. Older checkpoints stay explicitly unidentified.
        if let savedStart = snapshot.startedAt,
           let originalStart = startedAt,
           abs(savedStart.timeIntervalSince(originalStart)) <= 5 {
            if expectedKind == .strength {
                universalWorkoutID = snapshot.universalWorkoutID ==
                    snapshot.strengthSession?.workoutID
                    ? snapshot.universalWorkoutID : nil
            } else {
                universalWorkoutID = snapshot.universalWorkoutID
            }
        } else {
            universalWorkoutID = nil
        }
        workoutOwnerID = snapshot.accountOwnerID
        if expectedKind == .other, workoutSession?.workoutConfiguration.activityType == .play {
            activeSportCategory = snapshot.sportCategory ?? .other
        }
        workoutInitiatedLocallyOnWatch =
            snapshot.initiatedLocallyOnWatch ?? false
        activeRelayRequestID = snapshot.relayRequestID
        plannedCalendarSessionID = snapshot.plannedCalendarSessionID
        simplePresentation = snapshot.simplePresentation
        switchedIndoorVenue = snapshot.indoorVenue
        if let venue = snapshot.indoorVenue {
            indoorPromptedInThisWorkout = true
            indoorSuggestionAvailable = false
            automaticPauseEnabled = false
            treadmillInclinePercent = venue == .treadmill ? 0 : nil
        }
        ghostRaceConfiguration =
            snapshot.ghostRace
        returningToRouteStart = snapshot.returningToRouteStart ?? false
        routeLegDistanceOffsetMeters = max(
            0, snapshot.routeLegDistanceOffsetMeters ?? 0
        )
        strengthCommandJournal =
            snapshot.strengthCommands ?? []
        hybridDistanceAnchor = snapshot.hybridDistanceAnchor
        structuredStepStartElapsedTime =
            snapshot
                .structuredStepStartElapsedTime
        structuredStepStartDistanceMeters =
            snapshot
                .structuredStepStartDistanceMeters
        awaitingMainStart = snapshot.awaitingMainStart ?? false
        climbByStep = snapshot.climbByStep ?? [:]
        let restoredPlanSteps = snapshot.structuredRunningWorkout?.steps ?? []
        recordedStructuredRunSteps = []
        for recorded in snapshot.recordedRunningSteps ?? [] {
            guard restoredPlanSteps.indices.contains(recorded.index),
                  recorded.activeSeconds.isFinite, recorded.activeSeconds >= 0,
                  recorded.distanceMeters.isFinite, recorded.distanceMeters >= 0,
                  !recordedStructuredRunSteps.contains(where: { $0.index == recorded.index })
            else { continue }
            recordedStructuredRunSteps.append(recorded)
        }
        structuredWorkoutComplete = snapshot.structuredWorkoutComplete == true &&
            !restoredPlanSteps.isEmpty &&
            recordedStructuredRunSteps.count == restoredPlanSteps.count
        lastLapElapsedTime =
            snapshot.lastLapElapsedTime
        lastLapDistanceMeters =
            snapshot.lastLapDistanceMeters

        cachePlannedRouteGeometry(
            snapshot.plannedRoute
        )

        publish {
            self.plannedRoute =
                snapshot.plannedRoute
            self.audioCoachConfiguration =
                snapshot.audioCoach
            self.structuredRunningWorkout =
                snapshot
                    .structuredRunningWorkout
            self.structuredStepIndex =
                snapshot.structuredStepIndex
            self.lapSummaries =
                snapshot.lapSummaries
            self.lapCount =
                snapshot.lapCount
            self.automaticPauseCount =
                snapshot
                    .automaticPauseCount
            self.automaticPauseEnabled =
                snapshot
                    .automaticPauseEnabled ??
                false
            self.strengthSession =
                snapshot.strengthSession
            self.ghostRaceTitle =
                snapshot.ghostRace?.title
        }

        autoPauseDetector.reset(
            enabled:
                snapshot
                    .automaticPauseEnabled ??
                false,
            paused:
                automaticPauseActive
        )
        resetAudioCoachThresholds()
        resetGhostAnnouncementThresholds(
            audio:
                snapshot.ghostRace?.audio
        )
    }

    private static let draftKey = "athlth.watch.motion.activeDraft.v1"
    private struct StoredMotionDraft: Codable {
        let owner: UUID
        let value: ATHLTHMotionDraft
    }

    func storeMotionDraft(_ draft: ATHLTHMotionDraft?) {
        guard let draft else {
            UserDefaults.standard.removeObject(forKey: Self.draftKey)
            return
        }
        guard let owner = motionHeadOwnerID, draft.matches(strengthSession?.motionRepSetKey),
              let data = try? JSONEncoder().encode(StoredMotionDraft(owner: owner, value: draft))
        else { return }
        UserDefaults.standard.set(data, forKey: Self.draftKey)
    }

    func recoveredMotionDraft() -> ATHLTHMotionDraft? {
        guard let data = UserDefaults.standard.data(forKey: Self.draftKey),
              let saved = try? JSONDecoder().decode(StoredMotionDraft.self, from: data),
              saved.owner == motionHeadOwnerID, saved.value.matches(strengthSession?.motionRepSetKey)
        else { return nil }
        return saved.value
    }

    private func clearPersistedWorkoutState() {
        storeMotionDraft(nil)
        UserDefaults.standard.removeObject(
            forKey: recoveryDefaultsKey
        )
    }

    /// Clear only an unstarted Watch card's stale route, intervals,
    /// strength, Coach and treadmill settings. Never mutate an active HK owner.
    @discardableResult
    func prepareForIncomingWatchWorkout() -> Bool {
        guard canAcceptPreparedWorkout() else { return false }
        prepareForLocalWorkoutStart()
        strengthRestCoachTask?.cancel()
        strengthRestCoachTask = nil
        strengthStatusCoachTask?.cancel()
        strengthStatusCoachTask = nil
        pendingStrengthWeight = nil
        pendingStrengthReps = nil
        strengthCommandJournal = []
        publish {
            self.strengthSession = nil
            self.strengthActionPending = false
            self.beltSpeedKilometersPerHour = nil
            self.beltSpeedTimeline = []
            self.quickBeltSpeedsKilometersPerHour = [6, 8, 10, 12]
            self.automaticPauseEnabled = false
        }
        return true
    }

    func start(
        kind: WatchWorkoutKind,
        route: WatchRouteTransfer? = nil,
        isSports: Bool = false,
        sportCategory: ATHLTHSportCategory? = nil
    ) async {
        guard ATHLTHWatchStartPreflightAdmissionPolicy.canReserve(
            pendingID: pendingWorkoutStartAdmissionID
        ), ATHLTHWatchWorkoutStartAdmissionPolicy.canPrepare(
            active: isActive,
            preparing: state == .preparing,
            ending: state == .ending,
            finishing: finishing,
            recovering: recoveryInProgress,
            hasExistingSession: workoutSession != nil
        ) else { return }

        let admissionID = UUID()
        pendingWorkoutStartAdmissionID = admissionID
        defer {
            if pendingWorkoutStartAdmissionID == admissionID {
                pendingWorkoutStartAdmissionID = nil
            }
        }

        guard await localWorkoutStartAllowed()
        else {
            return
        }

        // A new start may have claimed the session while we awaited
        // iPhone connectivity. Do not reset another live workout.
        guard pendingWorkoutStartAdmissionID == admissionID,
              ATHLTHWatchWorkoutStartAdmissionPolicy.canPrepare(
            active: isActive,
            preparing: state == .preparing,
            ending: state == .ending,
            finishing: finishing,
            recovering: recoveryInProgress,
            hasExistingSession: workoutSession != nil
        ) else { return }


        workoutInitiatedLocallyOnWatch = true
        activeRelayRequestID = nil
        UserDefaults.standard.removeObject(forKey: pendingRelayIdentityKey)
        prepareForLocalWorkoutStart()

        if kind == .strength {
            ensureStandaloneStrengthSession()
            markStandaloneStrengthStarted()
        }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = isSports && kind == .other ? .play : activityType(for: kind)
        configuration.locationType = kind.usesOutdoorLocation ? .outdoor : .indoor

        await start(
            configuration: configuration,
            kind: kind,
            route: route,
            selectedSportCategory: sportCategory
        )
    }

    private func prepareForLocalWorkoutStart() {
        simplePresentation = nil
        plannedCalendarSessionID = nil
        ghostRaceConfiguration = nil
        returningToRouteStart = false
        routeLegDistanceOffsetMeters = 0
        cachePlannedRouteGeometry(nil)

        publish {
            self.audioCoachConfiguration = .disabled
            self.structuredRunningWorkout = nil
            self.treadmillInclinePercent = nil
            self.treadmillTargetPaceSecondsPerKilometer = nil
            self.structuredStepIndex = 0
            self.plannedRoute = nil
            self.routeProgressPercent = nil
            self.routeRemainingMeters = nil
            self.routeDeviationMeters = nil
            self.routeDistanceToStartMeters = nil
            self.routeNavigationLatitude = nil
            self.routeNavigationLongitude = nil
            self.routeNavigationCourseDegrees = nil
            self.routeNavigationNearestPointIndex = nil
            self.routeNavigationRevision = 0
            self.routeAlertConfiguration = .silent
            self.targetAlertConfiguration = nil
            self.liveTargetStatus = nil
            self.ghostRaceTitle = nil
            self.ghostDistanceDeltaMeters = nil
            self.ghostTimeDeltaSeconds = nil
            self.ghostMapUserLatitude = nil
            self.ghostMapUserLongitude = nil
            self.ghostMapLatitude = nil
            self.ghostMapLongitude = nil
            self.ghostMapRevision = 0
            self.ghostMapUpdatedAt = nil
            self.ghostComparisonUpdatedAt = nil
        }

        resetAudioCoachThresholds()
        resetGhostAnnouncementThresholds(
            audio: nil
        )
    }

    func start(configuration: HKWorkoutConfiguration) async {
        // A recovered or pre-existing recorder must not lose its source flag.
        guard ATHLTHWatchStartPreflightAdmissionPolicy.canReserve(
            pendingID: pendingWorkoutStartAdmissionID
        ), ATHLTHWatchWorkoutStartAdmissionPolicy.canPrepare(
            active: isActive, preparing: state == .preparing,
            ending: state == .ending, finishing: finishing,
            recovering: recoveryInProgress,
            hasExistingSession: workoutSession != nil
        ) else { return }
        let admissionID = UUID()
        pendingWorkoutStartAdmissionID = admissionID
        defer {
            if pendingWorkoutStartAdmissionID == admissionID {
                pendingWorkoutStartAdmissionID = nil
            }
        }

        workoutInitiatedLocallyOnWatch = false
        simplePresentation = nil
        let resolvedKind = kind(for: configuration.activityType)
        await start(
            configuration: configuration,
            kind: resolvedKind,
            route: nil
        )
    }

    /// Route Watch controls through the same pure lifecycle policy as the
    /// iPhone engines. HealthKit and the Watch remain the sole capture owner.
    /// Restored legacy HealthKit sessions without an ATHLTH UUID keep their
    /// pre-existing local controls rather than becoming impossible to end.
    private func allowsSharedWorkoutTransition(
        _ command: ATHLTHWorkoutLifecycleCommand,
        stageIndex: Int? = nil,
        stageCount: Int? = nil
    ) -> Bool {
        guard let originalID = universalWorkoutID else { return true }
        let phase: ATHLTHWorkoutLifecyclePhase
        switch state {
        case .running: phase = .work
        case .paused: phase = .paused
        default: return false
        }
        return ATHLTHWorkoutLifecyclePolicy.nextPhase(
            for: command,
            workoutID: originalID,
            expectedWorkoutID: originalID,
            source: .watchRecorder,
            recordingOwner: .appleWatch,
            phase: phase,
            requestingOwner: .appleWatch,
            stageIndex: stageIndex,
            stageCount: stageCount
        ) != nil
    }

    func pause() {
        guard state == .running,
              allowsSharedWorkoutTransition(.pause) else { return }
        // A paused HealthKit recording must also freeze the current hybrid
        // treadmill interval. Journal the exact Watch event for offline replay.
        if strengthSession?.isEmbeddedRunningInterval == true,
           strengthSession?.timedSetCountdown?.isRunning == true {
            pauseTimedStrengthSet(allowIPhoneOnly: true)
        }
        coachCadenceSensor.stop()
        manualPauseActive = true
        automaticPauseActive = false
        autoPauseDetector.reset(
            enabled: false
        )
        workoutSession?.pause()
    }

    func resume() {
        guard state == .paused,
              allowsSharedWorkoutTransition(.resume) else { return }
        // Resume the existing countdown, never start a new set or HKWorkout.
        if strengthSession?.isEmbeddedRunningInterval == true,
           let countdown = strengthSession?.timedSetCountdown,
           !countdown.isRunning,
           countdown.remaining() > 0 {
            startOrResumeTimedStrengthSet(allowIPhoneOnly: true)
        }
        manualPauseActive = false
        autoPauseDetector.reset(
            enabled: automaticPauseEnabled
        )
        workoutSession?.resume()
    }

    /// Only independent Watch recordings can be discarded locally. A linked
    /// strength journal or remote/social launch requires a coordinated cancel.
    var canDiscardIndependentWorkout: Bool {
        isActive && !finishing && !saveNeedsRetry && !recoveryInProgress &&
        workoutInitiatedLocallyOnWatch && kind != .strength && strengthSession == nil &&
        activeRelayRequestID == nil && plannedCalendarSessionID == nil &&
        ghostRaceConfiguration == nil && liveSurfaceContext.challenge == nil &&
        liveSurfaceContext.liveGhost == nil && liveSurfaceContext.liveShare == nil &&
        universalWorkoutID != nil && workoutBuilder != nil && workoutSession != nil
    }

    /// Short solo recordings may be discarded by the phone as well, but
    /// only the original Watch HealthKit owner can authorize the operation.
    private var discardableRecordingID: UUID? {
        if kind != .strength { return universalWorkoutID }
        guard let strengthSession, let companionStart = strengthSession.startedAt,
              let startedAt, abs(companionStart.timeIntervalSince(startedAt)) <= 15,
              universalWorkoutID == nil || universalWorkoutID == strengthSession.workoutID
        else { return nil }
        return strengthSession.workoutID
    }

    var canDiscardShortWorkout: Bool {
        guard let elapsed = workoutBuilder?.elapsedTime else { return false }
        return isActive && !finishing && !saveNeedsRetry && !recoveryInProgress &&
        (state == .running || state == .paused) &&
        elapsed.isFinite && elapsed >= 0 && elapsed < 300 &&
        activeRelayRequestID == nil && plannedCalendarSessionID == nil &&
        ghostRaceConfiguration == nil && liveSurfaceContext.challenge == nil &&
        liveSurfaceContext.liveGhost == nil && liveSurfaceContext.liveShare == nil &&
        discardableRecordingID != nil && workoutBuilder != nil && workoutSession != nil
    }

    func discardShortWorkout(requestedID: UUID) {
        guard canDiscardShortWorkout, requestedID == discardableRecordingID else { return }
        discardCurrentRecording(id: requestedID)
    }

    /// Thrown away on iPhone, where the athlete was asked first.
    func discardFromPhone(requestedID: UUID) {
        guard isActive, !finishing, !saveNeedsRetry, !recoveryInProgress,
              requestedID == universalWorkoutID || requestedID == discardableRecordingID else { return }
        discardCurrentRecording(id: requestedID)
    }

    /// The Watch was woken in a strength workout. If it is already finished on
    /// iPhone, the answer is to end it here too.
    func checkStrengthWithPhone(now: Date = Date()) {
        guard kind == .strength, isActive, !finishing else { return }
        if let last = lastPhoneCheckAt, now.timeIntervalSince(last) < 60 { return }
        lastPhoneCheckAt = now
        requestStrengthSnapshot()
    }

    func discardFromWatchFinish() {
        if canDiscardShortWorkout, let id = discardableRecordingID {
            discardShortWorkout(requestedID: id)
        } else if canDiscardIndependentWorkout {
            discardIndependentWorkout()
        }
    }

    func discardIndependentWorkout() {
        guard canDiscardIndependentWorkout, let id = universalWorkoutID else { return }
        discardCurrentRecording(id: id)
    }

    private func discardCurrentRecording(id: UUID) {
        guard
              let session = workoutSession, let builder = workoutBuilder,
              session.state == .running || session.state == .paused else { return }
        // Detach the original capture first: queued HealthKit callbacks must
        // not enter the normal finishWorkout/finishRoute persistence path.
        workoutSession = nil
        workoutBuilder = nil
        stopTimer()
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        session.end()
        builder.discardWorkout()
        lastDiscardedWorkoutID = id
        self.state = .idle
        reset()
    }

    func end(endedOnPhoneAt requested: Date? = nil) {
        if kind == .strength, isActive, !finishing, lateFinishDate == nil {
            lateFinishDate = ATHLTHWatchLateFinishPolicy.trimmedEnd(
                requested: requested, startedAt: startedAt, now: Date())
        }
        // Ignore repeated end taps while HealthKit is finishing the same
        // workout. Finishing and route persistence remain owned by the
        // existing session delegate and live workout builder.
        guard !finishing, let session = workoutSession else { return }
        // A retry may arrive after the UI has entered .ending but before
        // HealthKit has delivered its terminal delegate callback. Consult the
        // original session, not just the presentation state. Never start a
        // second builder save while the first one is in flight.
        if state == .ending {
            switch session.state {
            case .ended:
                finishWorkout(at: session.endDate ?? Date())
            case .stopped, .running, .paused:
                session.end()
            default:
                break
            }
            return
        }
        guard isActive else { return }
        // Preserve existing pre-start cancellation; running/paused sessions
        // must pass the shared lifecycle rule before the original HK end.
        if state == .running || state == .paused {
            guard allowsSharedWorkoutTransition(.finish) else { return }
        }
        // The final stage is captured from the original builder during
        // finalization, after the final measured statistics are refreshed.
        publishState(.ending)
        session.end()
    }

    func reset() {
        let hkState = workoutSession?.state
        let healthKitUnfinished = state != .completed &&
            (hkState == .running || hkState == .paused ||
             hkState == .stopped || hkState == .ended)
        guard ATHLTHWatchWorkoutResetPolicy.mayClear(
            active: isActive, preparing: state == .preparing,
            ending: state == .ending, finishing: finishing,
            recovering: recoveryInProgress,
            healthKitSessionInProgress: healthKitUnfinished
        ) else { return }
        pendingStrengthReps = nil
        pendingStrengthWeight = nil
        pendingWatchCoachReplay = nil
        pendingLocalCoachEvent = nil
        audioCoachActivationGeneration = UUID()
        activeRelayRequestID = nil
        UserDefaults.standard.removeObject(forKey: pendingRelayIdentityKey)
        setAIConversationVoiceSuppressed(false)
        stopTimer()
        workoutSession = nil
        workoutBuilder = nil
        collectingHybridTreadmillDistance = false
        routeBuilder = nil
        workoutLocation = nil
        coachElevation.reset()
        workoutLocationMetadataAttached = false
        startedAt = nil
        universalWorkoutID = nil
        plannedCalendarSessionID = nil
        simplePresentation = nil
        workoutOwnerID = nil
        resetIndoorProbeForNewWorkout()
        finishing = false
        lateFinishDate = nil
        mirroringActive = false
        cancelMirrorConnection()
        lastMirrorSnapshotSentAt = nil
        lastCoachMirrorInvitationSentAt = nil
        iPhoneVoiceLease.reset()
        nextDistanceAnnouncementMeters = nil
        nextTimeAnnouncementSeconds = nil
        structuredStepStartElapsedTime = 0
        structuredStepStartDistanceMeters = 0
        structuredWorkoutComplete = false
        recordedStructuredRunSteps = []
        climbByStep = [:]
        recordedStructuredRunMinutes = []
        soloGhostTrack = []
        plannedRouteLocations = []
        plannedRouteCumulativeMeters = []
        plannedRouteGeometryMeters = 0
        ghostRaceConfiguration = nil
        nextGhostDistanceAnnouncementMeters = nil
        nextGhostTimeAnnouncementSeconds = nil
        lastGhostAnnouncedLeadMeters = nil
        lastGhostLeadAlertAt = nil
        lastGhostLeadSign = 0
        ghostOvertakeTracker.reset()
        ghostFinalPhaseAnnounced = false
        lastLiveGhostConnectionText = nil
        offRouteStartedAt = nil
        lastOffRouteAlertAt = nil
        routeWasOff = false
        routeAlertArmed = false
        routeOnTrackSamples = 0
        targetViolationStartedAt = nil
        lastTargetAlertAt = nil
        targetWasOutside = false
        lastLapElapsedTime = 0
        lastLapDistanceMeters = 0
        lapSummaries = []
        automaticPauseActive = false
        automaticPauseEnabled = false
        automaticPauseCount = 0
        manualPauseActive = false
        autoPauseDetector.reset(enabled: false)
        capturedRouteLocations = []
        lastRenderedRouteLocation = nil
        gpsFallbackDistanceMeters = 0
        lastAcceptedOutdoorLocation = nil
        outdoorResumeDate = nil
        healthKitDistanceMeters = 0
        healthKitDistanceLastUpdatedAt = nil
        coachHeartRateSampleAt = nil
        coachPaceSampleAt = nil
        nativeRunningSpeedSampleAt = nil
        appleLiveHeartRateZones = nil
        audioCoachRollingKilometer.reset()
        speechSynthesizer.stopSpeaking(at: .immediate)
        deactivateAudioCoachAudioSession()
        audioCoachReadyAnnouncedForWorkout = false
        strengthCommandJournal = []
        guidancePriorityGate.reset()
        coachEventLedger.reset()
        coachCueQueue.reset()
        coachSpeechPaused = false
        coachReplayMemory.reset()
        lastCoachMessage = nil
        publish {
            self.state = .idle
            self.elapsedTime = 0
            self.heartRate = 0
            self.activeCalories = 0
            self.distanceMeters = 0
            self.currentPaceSecondsPerKilometer = nil
            self.lastKilometerPaceSecondsPerKilometer = nil
            self.routeProgressPercent = nil
            self.routeRemainingMeters = nil
            self.routeDeviationMeters = nil
            self.routeDistanceToStartMeters = nil
            self.routeAlertConfiguration = .silent
            self.targetAlertConfiguration = nil
            self.liveTargetStatus = nil
            self.ghostRaceTitle = nil
            self.ghostDistanceDeltaMeters = nil
            self.ghostTimeDeltaSeconds = nil
            self.ghostComparisonUpdatedAt = nil
            self.lapCount = 0
            self.currentLapElapsedTime = 0
            self.currentLapDistanceMeters = 0
            self.lapSummaries = []
            self.automaticPauseActive = false
            self.automaticPauseEnabled = false
            self.automaticPauseCount = 0
            self.averageHeartRate = nil
            self.maxHeartRate = nil
            self.routePoints = []
            self.plannedRoute = nil
            self.audioCoachConfiguration = .disabled
            self.structuredRunningWorkout = nil
            self.treadmillInclinePercent = nil
            self.treadmillTargetPaceSecondsPerKilometer = nil
            self.structuredStepIndex = 0
            self.strengthSession = nil
            self.strengthActionPending = false
            self.liveSurfaceContext = .empty
            self.completedResult = nil
            self.completedHealthKitWorkout = nil
            self.errorMessage = nil
        }

        strengthRestCoachTask?.cancel()
        strengthRestCoachTask = nil
        strengthStatusCoachTask?.cancel()
        strengthStatusCoachTask = nil

        clearPersistedWorkoutState()
        reportWorkoutActivityStateToPhone(.idle, force: true)
    }

    private func start(
        configuration: HKWorkoutConfiguration,
        kind: WatchWorkoutKind,
        route: WatchRouteTransfer?,
        selectedSportCategory: ATHLTHSportCategory? = nil
    ) async -> UUID? {
        guard let admittedStartID = pendingWorkoutStartAdmissionID,
              ATHLTHWatchWorkoutStartAdmissionPolicy.canPrepare(
            active: isActive, preparing: state == .preparing,
            ending: state == .ending, finishing: finishing,
            recovering: recoveryInProgress,
            hasExistingSession: workoutSession != nil
        ) else { return nil }

        // All new starts, including remote HealthKit launches, require
        // initial ATHLTH account pairing. No live phone connection required.
        guard let linkedOwner = WatchRouteStore.shared.companionAccountID else {
            errorMessage = WatchWorkoutError.accountSetupRequired.localizedDescription
            return nil
        }
        lastDiscardedWorkoutID = nil
        let staged = workoutInitiatedLocallyOnWatch ? nil : pendingRemoteLaunchIdentity()
        if let staged, staged.kind == kind, staged.sportCategory == nil {
            activeRelayRequestID = staged.requestID
        } else {
            activeRelayRequestID = nil
        }
        activeSportCategory = configuration.activityType == .play
            ? (selectedSportCategory ?? staged?.selectedSport(owner: linkedOwner, isSports: true) ?? .other)
            : nil

        workoutOwnerID = linkedOwner
        // Locally started Watch runs can invite a phone to own only the
        // voice output; the Watch retains the sole HealthKit recording.
        if workoutInitiatedLocallyOnWatch,
           (kind == .running || kind == .walking || kind == .strength),
           audioCoachConfiguration.enabled,
           audioCoachConfiguration.outputPreference == nil {
            audioCoachConfiguration.outputPreference = .automatic
        }
        lastCoachMirrorInvitationSentAt = nil
        audioCoachRollingKilometer.reset()
        let resolvedRoute = route ?? plannedRoute
        returningToRouteStart = false
        routeLegDistanceOffsetMeters = 0
        cachePlannedRouteGeometry(resolvedRoute)

        publish {
            // Keep any launch payload already delivered by iPhone. The old
            // implementation cleared Audio Coach / structured running data
            // here, creating a race with WatchConnectivity during launch.
            self.structuredStepIndex = 0
            self.strengthSession =
                kind == .strength
                    ? self.strengthSession
                    : nil
            self.state = .preparing // The shared live host owns the launch progress view.
            self.kind = kind
            self.plannedRoute = resolvedRoute
            self.completedResult = nil
            self.errorMessage = nil
            self.elapsedTime = 0
            self.heartRate = 0
            self.activeCalories = 0
            self.distanceMeters = 0
            self.currentPaceSecondsPerKilometer = nil
            self.lastKilometerPaceSecondsPerKilometer = nil
            self.routeProgressPercent =
                resolvedRoute == nil ? nil : 0
            self.routeRemainingMeters =
                resolvedRoute.map {
                    max(
                        $0.distanceKilometers * 1_000,
                        0
                    )
                }
            self.routeDeviationMeters = nil
            self.routeDistanceToStartMeters = nil
            self.routeNavigationLatitude = nil
            self.routeNavigationLongitude = nil
            self.routeNavigationCourseDegrees = nil
            self.routeNavigationNearestPointIndex = nil
            self.routeNavigationRevision = 0
            self.liveTargetStatus = nil
            self.lapCount = 0
            self.currentLapElapsedTime = 0
            self.currentLapDistanceMeters = 0
            self.averageHeartRate = nil
            self.maxHeartRate = nil
            self.routePoints = []
        }
        workoutLocation = nil
        coachElevation.reset()
        workoutLocationMetadataAttached = false
        structuredStepStartElapsedTime = 0
        structuredStepStartDistanceMeters = 0
        structuredWorkoutComplete = false
        recordedStructuredRunSteps = []
        climbByStep = [:]
        recordedStructuredRunMinutes = []
        soloGhostTrack = []
        lastLapElapsedTime = 0
        lastLapDistanceMeters = 0
        lapSummaries = []
        automaticPauseActive = false
        automaticPauseCount = 0
        manualPauseActive = false
        resetIndoorProbeForNewWorkout()
        automaticPauseEnabled =
            ATHLTHWorkoutHealthKitContinuityPolicy.supportsAutomaticPause(kind) &&
            automaticPauseEnabled
        autoPauseDetector.reset(
            enabled: automaticPauseEnabled &&
                ATHLTHWorkoutHealthKitContinuityPolicy.mayAutoPause(
                    kind: kind,
                    hasStructuredIntervals: structuredRunningWorkout != nil
                )
        )
        capturedRouteLocations = []
        lastRenderedRouteLocation = nil
        gpsFallbackDistanceMeters = 0
        lastAcceptedOutdoorLocation = nil
        outdoorResumeDate = nil
        healthKitDistanceMeters = 0
        healthKitDistanceLastUpdatedAt = nil
        coachHeartRateSampleAt = nil
        coachPaceSampleAt = nil
        nativeRunningSpeedSampleAt = nil
        appleLiveHeartRateZones = nil
        offRouteStartedAt = nil
        lastOffRouteAlertAt = nil
        routeWasOff = false
        routeAlertArmed = false
        routeOnTrackSamples = 0
        targetViolationStartedAt = nil
        lastTargetAlertAt = nil
        targetWasOutside = false
        audioCoachReadyAnnouncedForWorkout = false
        guidancePriorityGate.reset()
        coachEventLedger.reset()
        coachCueQueue.reset()
        setAIConversationVoiceSuppressed(false)
        coachSpeechPaused = false
        coachReplayMemory.reset()
        lastCoachMessage = nil
        resetAudioCoachThresholds()

        var originalStartSessionIdentity: ObjectIdentifier?
        let launchMeasurementStart = ProcessInfo.processInfo.systemUptime
        do {
            try await requestAuthorization()
            NSLog("ATHLTH Watch start: HealthKit authorization %.2fs", ProcessInfo.processInfo.systemUptime - launchMeasurementStart)

            // HealthKit permission is asynchronous. Recovery or another
            // authorized start may have attached while the prompt was open.
            // Never allocate a second HKWorkoutSession after losing this slot.
            guard pendingWorkoutStartAdmissionID == admittedStartID,
                  state == .preparing, workoutSession == nil,
                  !recoveryInProgress, !finishing else { return nil }
            guard ATHLTHWatchStartPreflightAdmissionPolicy.sameLinkedAccount(
                linkedOwner, current: WatchRouteStore.shared.companionAccountID
            ) else { throw WatchWorkoutError.accountSetupRequired }

            let session = try HKWorkoutSession(
                healthStore: healthStore,
                configuration: configuration
            )
            let builder = session.associatedWorkoutBuilder()

            session.delegate = self
            builder.delegate = self
            builder.dataSource = HKLiveWorkoutDataSource(
                healthStore: healthStore,
                workoutConfiguration: configuration
            )

            await configureAuthoredHealthKitZones(on: builder)
            NSLog("ATHLTH Watch start: configuration ready %.2fs", ProcessInfo.processInfo.systemUptime - launchMeasurementStart)
            guard pendingWorkoutStartAdmissionID == admittedStartID,
                  state == .preparing, workoutSession == nil,
                  !recoveryInProgress, !finishing else { return nil }
            guard ATHLTHWatchStartPreflightAdmissionPolicy.sameLinkedAccount(
                linkedOwner, current: WatchRouteStore.shared.companionAccountID
            ) else { throw WatchWorkoutError.accountSetupRequired }

            // Collect only measured walking/running distance for open sports, without adding a second recorder.
            // Request the actual Watch heart-rate stream for every sport,
            // including free walking and recovered HealthKit recordings.
            if let heartType = HKObjectType.quantityType(forIdentifier: .heartRate) {
                builder.dataSource?.enableCollection(for: heartType, predicate: nil)
            }

            if configuration.activityType == .play,
               let type = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) {
                builder.dataSource?.enableCollection(for: type, predicate: nil)
            }

            if configuration.locationType == .outdoor,
               let seriesBuilder = builder.seriesBuilder(
                    for: HKSeriesType.workoutRoute()
               ) as? HKWorkoutRouteBuilder {
                routeBuilder = seriesBuilder
            } else {
                routeBuilder = nil
            }

            workoutSession = session
            originalStartSessionIdentity = ObjectIdentifier(session)
            workoutBuilder = builder
            // One ATHLTH identity, never a second recorder. Strength uses
            // its existing immutable strength-workout journal identity.
            universalWorkoutID = kind == .strength
                ? strengthSession?.workoutID : UUID()
            let startedWorkoutID = universalWorkoutID
            collectingHybridTreadmillDistance = false
            synchronizeHybridTreadmillSensors()
        finishing = false
        retriedCollection = false
        lateFinishDate = nil
        lastPhoneCheckAt = nil

            let startDate = Date()
            startedAt = startDate
            persistWorkoutRecoveryState()
            // The immutable relay ID is now in the workout's recovery
            // checkpoint. A later reconnect must not restage this token.
            UserDefaults.standard.removeObject(forKey: pendingRelayIdentityKey)

            // Start the HealthKit session and collection before enabling
            // mirroring. Mirroring a session that is not yet active can
            // fail or leave the Watch launch in a bad lifecycle state.
            session.startActivity(with: startDate)

            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, Error>) in

                builder.beginCollection(withStart: startDate) { success, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if success {
                        continuation.resume(returning: ())
                    } else {
                        continuation.resume(
                            throwing: WatchWorkoutError.collectionCouldNotStart
                        )
                    }
                }
            }

            guard workoutSession === session else { return nil }
            captureAppleLiveHeartRateZones(from: builder)
            refreshCollectedHeartRate(from: builder)

            // HealthKit has accepted collection. Do not wait for iPhone
            // mirroring before enabling local GPS, timers and live controls.
            guard workoutSession === session,
                  state != .ending, state != .completed,
                  !finishing else { return nil }

            if configuration.locationType != .outdoor {
                locationManager.stopUpdatingLocation()
                locationManager.allowsBackgroundLocationUpdates = false
            } else {
                locationManager.requestWhenInUseAuthorization()
            }

            if configuration.locationType == .outdoor {
                locationManager.allowsBackgroundLocationUpdates = true
                locationManager.startUpdatingLocation()
            } else if kind == .strength,
                      locationManager.authorizationStatus == .authorizedWhenInUse ||
                      locationManager.authorizationStatus == .authorizedAlways {
                locationManager.requestLocation()
            }

            // A system pause may arrive during collection startup.
            // Preserve it instead of overwriting a valid pause.
            if state != .paused { publishState(.running) }
            WatchHomeAssistantBridge.shared
                .workoutStarted(
                    kind: kind,
                    startedAt: startedAt
                )
            startTimer()
            NSLog("ATHLTH Watch start: local recording ready %.2fs", ProcessInfo.processInfo.systemUptime - launchMeasurementStart)

            if kind == .strength {
                requestStrengthSnapshot()
            }

            announceAudioCoachReadyIfNeeded()
            announceCurrentStructuredStep(prefix: "Starting")
            if kind == .running || kind == .walking {
                Task { await ATHLTHWatchActionButtonBridge.donateNextActionIfActive() }
            }
            // The companion handshake may suspend for many seconds while
            // iPhone wakes. Keep the Watch recording independently of it.
            scheduleMirrorConnection(session)

            // Return only the identity opened by THIS invocation. A different
            // active workout cannot acknowledge a competing prepared card.
            return workoutSession === session ? startedWorkoutID : nil
        } catch {
            // A late error from an old start must not mark a newer or
            // restored HealthKit session as failed.
            if let originalStartSessionIdentity {
                guard ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                    activeSession: workoutSession.map { ObjectIdentifier($0) },
                    incomingSession: originalStartSessionIdentity
                ) else { return nil }
            } else {
                guard workoutSession == nil, state == .preparing else {
                    return nil
                }
            }
            fail(error)
            return nil
        }
    }

    private func cancelMirrorConnection() {
        mirrorConnectionGeneration = UUID()
        mirrorConnectionTask?.cancel()
        mirrorConnectionTask = nil
        clearMirrorWarning()
    }

    private func clearMirrorWarning() {
        if let mirrorWarning, errorMessage == mirrorWarning { errorMessage = nil }
        mirrorWarning = nil
    }

    private func showMirrorWarning() {
        guard errorMessage == nil else { return }
        let message = coachPhrase(
            english: "Waiting for iPhone. Recording continues on Apple Watch.",
            norwegian: "Venter på iPhone. Økten registreres fortsatt på Apple Watch."
        )
        mirrorWarning = message
        errorMessage = message
    }

    private func canConnectMirror(_ session: HKWorkoutSession) -> Bool {
        workoutSession === session && !finishing && completedResult == nil &&
            (state == .running || state == .paused)
    }

    // One connection loop per recording. Never start another workout or
    // builder to repair a lost companion link.
    private func scheduleMirrorConnection(_ session: HKWorkoutSession, delayed: Bool = false) {
        guard canConnectMirror(session), !mirroringActive, mirrorConnectionTask == nil else { return }
        let generation = UUID()
        mirrorConnectionGeneration = generation
        mirrorConnectionTask = Task { @MainActor [weak self] in
            var attempt = delayed ? 0 : -1
            while !Task.isCancelled {
                if attempt >= 0 {
                    let delay = ATHLTHWorkoutMirrorContinuity.retryDelayMilliseconds(
                        attempt: attempt, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
                    do { try await Task.sleep(for: .milliseconds(delay)) }
                    catch { return }
                }
                guard let self, self.mirrorConnectionGeneration == generation else { return }
                guard self.canConnectMirror(session), !self.mirroringActive else {
                    self.mirrorConnectionTask = nil
                    return
                }
                do {
                    try await session.startMirroringToCompanionDevice()
                } catch {
                    guard self.mirrorConnectionGeneration == generation else { return }
                    guard self.canConnectMirror(session) else {
                        self.mirrorConnectionTask = nil
                        return
                    }
                    if attempt >= 0 { self.showMirrorWarning() }
                    attempt += 1
                    continue
                }
                guard self.mirrorConnectionGeneration == generation else { return }
                self.mirrorConnectionTask = nil
                guard self.canConnectMirror(session) else { return }
                self.mirroringActive = true
                self.clearMirrorWarning()
                self.lastCoachMirrorInvitationSentAt = nil
                await self.sendLiveSnapshot(force: true)
                return
            }
        }
    }

    // Use one permission definition for normal and hardware-button starts.
    private func workoutAuthorizationTypes() -> (share: Set<HKSampleType>, read: Set<HKObjectType>) {
        // ATHLTH writes the workout/route; native sensor quantities are read.
        let shareTypes: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute()
        ]

        var readTypes: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute()
        ]

        for identifier in [
            HKQuantityTypeIdentifier.heartRate,
            .activeEnergyBurned,
            .distanceWalkingRunning,
            .distanceCycling,
            .runningSpeed,
            .runningPower,
            .runningStrideLength,
            .runningVerticalOscillation,
            .runningGroundContactTime
        ] {
            if let type = HKObjectType.quantityType(forIdentifier: identifier) {
                readTypes.insert(type)
            }
        }

        return (shareTypes, readTypes)
    }

    /// The hardware intent must not block waiting for an authorization sheet
    /// that cannot appear until the intent returns. Direct the user through the
    /// normal Watch start flow first when new permission requests are needed.
    func actionButtonAuthorizationReady() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable(),
              healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        else { return false }
        let types = workoutAuthorizationTypes()
        return await withCheckedContinuation { continuation in
            healthStore.getRequestStatusForAuthorization(
                toShare: types.share, read: types.read
            ) { status, error in
                continuation.resume(returning: error == nil && status == .unnecessary)
            }
        }
    }

    private func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw WatchWorkoutError.healthDataUnavailable
        }
        let types = workoutAuthorizationTypes()
        try await healthStore.requestAuthorization(
            toShare: types.share,
            read: types.read
        )

        if healthStore.authorizationStatus(
            for: HKObjectType.workoutType()
        ) == .sharingDenied {
            throw WatchWorkoutError
                .workoutAuthorizationDenied
        }
    }

    /// Optional subjective effort: associate a rating with the exact saved
    /// HealthKit workout, never with a strength set or a new workout. No
    /// permission prompt occurs until the user explicitly chooses a rating.
    func saveCompletedWorkoutEffort(_ score: Int, resultID: UUID) async throws -> Int {
        let unavailable = NSError(domain: "ATHLTH.WorkoutEffort", code: 1,
            userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(
                english: "The rating could not be saved to Apple Health.",
                norwegian: "Vurderingen kunne ikke lagres i Apple Health."
            )])
        guard (1...10).contains(score), !effortSaveInProgress,
              state == .completed, completedResult?.id == resultID,
              let workout = completedHealthKitWorkout,
              completedResult?.healthKitWorkoutUUID == workout.uuid,
              let type = HKObjectType.quantityType(forIdentifier: .workoutEffortScore)
        else { throw unavailable }

        effortSaveInProgress = true
        defer { effortSaveInProgress = false }

        try await healthStore.requestAuthorization(toShare: [type], read: [type])
        guard healthStore.authorizationStatus(for: type) == .sharingAuthorized,
              state == .completed, completedResult?.id == resultID else { throw unavailable }

        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate:
                HKQuery.predicateForWorkoutEffortSamplesRelated(workout: workout, activity: nil))],
            sortDescriptors: []
        )
        let existing = try await descriptor.result(for: healthStore)
        // Do not replace an existing user rating or silently delete Apple data.
        if let existingScore = existing.last?.quantity.doubleValue(for: .appleEffortScore()),
           existingScore.isFinite, (1...10).contains(existingScore) {
            return Int(existingScore.rounded())
        }

        guard state == .completed, completedResult?.id == resultID else { throw unavailable }
        let sample = HKQuantitySample(type: type,
            quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: Double(score)),
            start: workout.startDate, end: workout.endDate)
        guard try await healthStore.relateWorkoutEffortSample(sample, with: workout, activity: nil) else {
            throw unavailable
        }
        return score
    }

    /// Watch-owned clock for embedded treadmill phases. The phone can be
    /// locked or out of range: durable Watch commands replay each completion
    /// into the original strength workout without creating another recording.
    private func advanceEmbeddedHybridIntervalIfNeeded(at date: Date) {
        if let snapshot = strengthSession,
           snapshot.embeddedRunningTargetDistanceMeters != nil {
            guard kind == .strength,
                  ATHLTHHybridOutdoorRoutePolicy.mayCaptureStrengthRoute(
                      isOutdoor: usesOutdoorGPS,
                      isEmbeddedRunningInterval:
                          snapshot.isEmbeddedRunningInterval == true,
                      isResting: snapshot.isResting,
                      isExerciseComplete: snapshot.currentExerciseComplete,
                      isWorkoutRunning: state == .running,
                      isAutomaticallyPaused: automaticPauseActive
                  ),
                  snapshot.inputMode != .iPhone,
                  snapshot.setIndex >= 0, snapshot.setIndex < snapshot.setCount,
                  let watchStartedAt = startedAt,
                  let plannedStartedAt = snapshot.startedAt,
                  abs(watchStartedAt.timeIntervalSince(plannedStartedAt)) <= 180
            else { return }

            if hybridDistanceAnchor?.matches(snapshot) != true {
                // New set identity: capture the current measured
                // cumulative distance BEFORE moving, not from another set.
                hybridDistanceAnchor =
                    ATHLTHHybridWatchDistanceAnchor.make(
                        snapshot: snapshot,
                        measuredTotalMeters: distanceMeters,
                        activeElapsedSeconds: elapsedTime
                    )
                persistWorkoutRecoveryState()
            }
            guard let anchor = hybridDistanceAnchor,
                  anchor.matches(snapshot) else { return }
            if snapshot.setEffortStartedAt == nil {
                startStrengthSet()
                return
            }
            guard anchor.hasReached(totalMeters: distanceMeters) else { return }
            // The existing durable command records completion in the SAME
            // strength workout, without creating a running HKWorkout.
            completeStrengthSet()
            return
        }
        guard ATHLTHHybridWatchIntervalPolicy.shouldAutoAdvance(
            strengthSession,
            workoutState: mirrorState(for: state),
            at: date
        ),
        let before = strengthSession,
        let watchStartedAt = startedAt,
        let plannedStartedAt = before.startedAt,
        abs(watchStartedAt.timeIntervalSince(plannedStartedAt)) <= 180
        else { return }

        completeStrengthSet()
        guard let after = strengthSession,
              after.workoutID == before.workoutID,
              after.exerciseIndex == before.exerciseIndex,
              after.setIndex > before.setIndex,
              after.isEmbeddedRunningInterval == true,
              after.targetKindRaw == "time",
              !after.isResting,
              !after.currentExerciseComplete
        else { return }
        startOrResumeTimedStrengthSet()
    }

    private func resetIndoorProbeForNewWorkout() {
        indoorSuggestionAvailable = false
        switchedIndoorVenue = nil
        indoorPromptedInThisWorkout = false
        indoorFirstFix = nil
        indoorLastFix = nil
        indoorFixCount = 0
        indoorProbeDistanceMeters = 0
        indoorPreviousReliableLocation = nil
    }

    private func collectIndoorProbe(_ location: CLLocation) {
        guard switchedIndoorVenue == nil, location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= 30,
              abs(location.timestamp.timeIntervalSinceNow) < 15 else { return }
        if indoorFirstFix == nil { indoorFirstFix = location.timestamp }
        indoorLastFix = location.timestamp
        indoorFixCount += 1
        if let previous = indoorPreviousReliableLocation {
            let seconds = location.timestamp.timeIntervalSince(previous.timestamp)
            if seconds > 0, seconds <= 30 {
                let metres = location.distance(from: previous)
                if metres.isFinite, metres >= 0, metres / seconds <= 12 {
                    indoorProbeDistanceMeters += metres
                }
            }
        }
        indoorPreviousReliableLocation = location
    }

    private func evaluateIndoorSuggestion(now: Date) {
        guard kind == .running, let startedAt else { return }
        guard ATHLTHIndoorRunDetection.shouldOffer(
            elapsedWallSeconds: now.timeIntervalSince(startedAt),
            acceptedDistanceMeters: indoorProbeDistanceMeters,
            firstReliableFix: indoorFirstFix,
            lastReliableFix: indoorLastFix,
            acceptedFixCount: indoorFixCount,
            now: now,
            isOutdoor: usesOutdoorGPS,
            manualPause: manualPauseActive,
            hasPlannedRouteOrGhost: plannedRoute != nil ||
                ghostRaceConfiguration != nil,
            alreadyPrompted: indoorPromptedInThisWorkout
        ) else { return }
        indoorPromptedInThisWorkout = true
        indoorSuggestionAvailable = true
        WKInterfaceDevice.current().play(.notification)
    }

    func dismissIndoorSuggestion() {
        indoorSuggestionAvailable = false
        indoorPromptedInThisWorkout = true
    }

    /// Start a new *activity* with indoor sensors inside the existing HealthKit
    /// workout. Do not create a second session, reset intervals, or fake speed.
    @discardableResult
    func switchToIndoorRunning(_ venue: ATHLTHIndoorRunVenue) -> Bool {
        guard kind == .running,
              let session = workoutSession,
              state == .running || automaticPauseActive,
              !manualPauseActive else { return false }
        if switchedIndoorVenue != nil {
            switchedIndoorVenue = venue
            indoorSuggestionAvailable = false
            return true
        }
        let indoor = HKWorkoutConfiguration()
        indoor.activityType = .running
        indoor.locationType = .indoor
        if automaticPauseActive {
            automaticPauseActive = false
            session.resume()
        }
        session.beginNewActivity(
            configuration: indoor,
            date: Date(),
            metadata: ["ATHLTHIndoorVenue": venue.rawValue,
                       "ATHLTHDetectedFromStationaryGPS": true]
        )
        switchedIndoorVenue = venue
        indoorSuggestionAvailable = false
        indoorPromptedInThisWorkout = true
        automaticPauseEnabled = false
        autoPauseDetector.reset(enabled: false)
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        lastAcceptedOutdoorLocation = nil
        outdoorResumeDate = nil
        lastRenderedRouteLocation = nil
        treadmillInclinePercent = venue == .treadmill ? 0 : nil
        treadmillTargetPaceSecondsPerKilometer = nil
        routeProgressPercent = nil
        routeRemainingMeters = nil
        routeDeviationMeters = nil
        routeNavigationLatitude = nil
        routeNavigationLongitude = nil
        routeNavigationCourseDegrees = nil
        disableGhostDuringWorkout()
        configurePlannedRoute(nil)
        returningToRouteStart = false
        persistWorkoutRecoveryState()
        return true
    }

    /// Watch haptics are alerts only. Clock ticks never mark sets complete.
    private func announceStrengthEMOMMinuteIfDue(now: Date) {
        guard kind == .strength, state == .running,
              let snapshot = strengthSession,
              snapshot.strengthModeRaw == "emom",
              let started = snapshot.strengthModeStartedAt,
              let seconds = snapshot.strengthModeClockSeconds,
              seconds.isFinite, seconds > 0 else { return }
        if lastEMOMHapticGroupStart != started {
            lastEMOMHapticGroupStart = started
            lastEMOMHapticSlot = -1
        }
        let elapsed = now.timeIntervalSince(started)
        guard elapsed >= seconds else { return }
        let slot = Int(floor(elapsed / seconds))
        let delay = elapsed - Double(slot) * seconds
        guard slot > lastEMOMHapticSlot, delay >= 0, delay <= 2.5
        else { return }
        lastEMOMHapticSlot = slot
        WKInterfaceDevice.current().play(.notification)
    }

    /// Timed strength sets only. No countdown is fabricated for repetition
    /// sets, open exercises, or a Watch merely mirroring iPhone-owned input.
    private func evaluateCriticalCountToStrengthRest() {
        guard kind == .strength, state == .running,
              let snapshot = strengthSession,
              snapshot.inputMode != .iPhone,
              !snapshot.isResting, !snapshot.currentExerciseComplete,
              let countdown = snapshot.timedSetCountdown,
              countdown.isRunning else { return }
        let scoped = ATHLTHCoachBoundaryCountdown.forStrengthTimedSet(
            audioCoachConfiguration.effectiveBoundaryCountdownRules,
            exerciseIndex: snapshot.exerciseIndex,
            exerciseCount: snapshot.exerciseCount,
            setIndex: snapshot.setIndex,
            setCount: snapshot.setCount
        )
        guard let length = scoped?.resolvedSeconds ??
                audioCoachConfiguration.resolvedStrengthCountdownToRest else { return }
        let now = Date()
        let remaining = countdown.remaining(at: now)
        let identity = "strength-work:\(snapshot.workoutID):\(snapshot.exerciseIndex):\(snapshot.setIndex)"
        let previous = countdownNumberKey.flatMap { key -> Int? in
            guard key.hasPrefix(identity + ":") else { return nil }
            return Int(key.split(separator: ":").last ?? "")
        }
        if remaining <= 0,
           let scoped, scoped.after != .numbersOnly,
           countdownNumberKey?.hasPrefix(identity + ":") == true,
           lastTimedSetCountdownFollowupKey != identity {
            lastTimedSetCountdownFollowupKey = identity
            let detail = scoped.after == .shortAlert
                ? coachPhrase(english: "Time target reached.", norwegian: "Tidsmålet er nådd.")
                : coachPhrase(
                    english: "Time target reached. Confirm your set when ready.",
                    norwegian: "Tidsmålet er nådd. Registrer settet når du er klar."
                )
            speak(detail, priority: .structuredStep)
            return
        }
        guard let number = ATHLTHCoachSecondCountdown.dueNumber(
            remaining: remaining, length: length, previousNumber: previous
        ) else { return }
        speakCriticalCountdown(
            number, deadline: now.addingTimeInterval(remaining),
            identity: identity, captureOnWatch: true
        )
    }

    /// Running and walking recoveries use the existing structured-step clock.
    /// The next phase must be known; distance/open stages never invent an ETA.
    /// Only anchored, time-limited group modes support an exact end.
    /// EMOM has a fixed slot length and total round/station count; AMRAP has
    /// a single overall clock. Untimed supersets and circuits do not qualify.
    private func evaluateCriticalStrengthGroupCountdown() {
        guard kind == .strength, state == .running,
              let snapshot = strengthSession,
              let rule = ATHLTHCoachBoundaryCountdown.forStrengthTimedGroup(
                  audioCoachConfiguration.effectiveBoundaryCountdownRules
              ),
              let started = snapshot.strengthModeStartedAt,
              let unitSeconds = snapshot.strengthModeClockSeconds,
              unitSeconds.isFinite, unitSeconds > 0
        else { return }

        let duration: TimeInterval
        switch snapshot.strengthModeRaw {
        case "amrap":
            duration = unitSeconds
        case "emom":
            guard let rounds = snapshot.strengthModeTotalRounds,
                  let stations = snapshot.strengthModeStationCount,
                  rounds > 0, stations > 0 else { return }
            duration = Double(rounds * stations) * unitSeconds
        default:
            return
        }
        let deadline = started.addingTimeInterval(duration)
        let identity = "strength-group:\(snapshot.workoutID):\(started.timeIntervalSince1970)"
        let previous = countdownNumberKey.flatMap { key -> Int? in
            guard key.hasPrefix(identity + ":") else { return nil }
            return Int(key.split(separator: ":").last ?? "")
        }
        if deadline <= Date(),
           rule.after != .numbersOnly,
           countdownNumberKey?.hasPrefix(identity + ":") == true,
           lastTimedGroupCountdownFollowupKey != identity {
            lastTimedGroupCountdownFollowupKey = identity
            let detail = rule.after == .shortAlert
                ? coachPhrase(english: "Group time is up.", norwegian: "Gruppens tid er ute.")
                : coachPhrase(
                    english: "Group time is up. Continue when ready.",
                    norwegian: "Gruppens tid er ute. Fortsett når du er klar."
                )
            speak(detail, priority: .structuredStep)
            return
        }
        guard let number = ATHLTHCoachSecondCountdown.dueNumber(
            remaining: deadline.timeIntervalSinceNow,
            length: rule.seconds, previousNumber: previous
        ) else { return }
        speakCriticalCountdown(
            number, deadline: deadline, identity: identity,
            captureOnWatch: true
        )
    }

    private func evaluateCriticalRunningRecoveryCountdown() {
        guard (kind == .running || kind == .walking),
              state == .running, !awaitingMainStart,
              !structuredWorkoutComplete,
              let steps = structuredRunningWorkout?.steps,
              steps.indices.contains(structuredStepIndex)
        else { return }
        let current = steps[structuredStepIndex]
        guard current.measure == .time,
              let duration = current.durationSeconds, duration > 0 else { return }

        let scoped = ATHLTHCoachBoundaryCountdown.forRunningStep(
            steps, at: structuredStepIndex, configuration: audioCoachConfiguration
        )
        let next = steps.indices.contains(structuredStepIndex + 1)
            ? steps[structuredStepIndex + 1] : nil
        let legacyLength: Int? =
            current.phase == "work" && next?.phase == "recovery"
                ? audioCoachConfiguration.resolvedIntervalCountdownToRecovery
                : current.phase == "recovery"
                    ? audioCoachConfiguration.resolvedIntervalCountdownFromRecovery
                    : nil
        guard let length = scoped?.resolvedSeconds ?? legacyLength else { return }

        let remaining = duration - currentStructuredStepElapsedTime
        let identity = "running:\(startedAt?.timeIntervalSince1970 ?? 0):\(structuredStepIndex)"
        let previous = countdownNumberKey.flatMap { key -> Int? in
            guard key.hasPrefix(identity + ":") else { return nil }
            return Int(key.split(separator: ":").last ?? "")
        }
        guard let number = ATHLTHCoachSecondCountdown.dueNumber(
            remaining: remaining, length: length, previousNumber: previous
        ) else { return }
        speakCriticalCountdown(
            number, deadline: Date().addingTimeInterval(remaining),
            identity: identity, captureOnWatch: false
        )
    }

    private var needsLivePrecisionForPowerPolicy: Bool {
        structuredRunningWorkout != nil ||
        strengthSession != nil ||
        plannedRoute != nil ||
        returningToRouteStart ||
        ghostRaceTitle != nil ||
        liveSurfaceContext.liveGhost != nil ||
        liveSurfaceContext.challenge != nil ||
        liveSurfaceContext.liveShare != nil ||
        targetAlertConfiguration != nil ||
        automaticPauseEnabled ||
        audioCoachConfiguration.enabled
    }

    private func updateLocationPowerPolicy() {
        guard usesOutdoorGPS else { return }
        let filter = ATHLTHWatchPerformancePolicy.locationDistanceFilter(
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            isFreeWalk: kind == .walking,
            needsLivePrecision: needsLivePrecisionForPowerPolicy
        )
        if locationManager.distanceFilter != filter {
            locationManager.distanceFilter = filter
        }
    }

    /// The barometer runs only while a workout with a stair or uphill step is
    /// actually recording, so other runs never ask for motion access.
    private func syncClimbSensor() {
        guard state == .running,
              structuredRunningWorkout?.steps.contains(where: { $0.climb != nil }) == true
        else {
            climbSensor.stop()
            return
        }
        guard !climbSensor.isRunning else { return }
        climbAccumulator.rebase()
        climbSensor.start { [weak self] altitude in self?.observeClimb(altitude) }
    }

    private func observeClimb(_ altitude: Double) {
        guard state == .running else { return }
        let gain = climbAccumulator.observe(altitude: altitude, distanceMeters: distanceMeters)
        guard gain.ascentMeters > 0, !structuredWorkoutComplete, !awaitingMainStart,
              let steps = structuredRunningWorkout?.steps,
              steps.indices.contains(structuredStepIndex),
              steps[structuredStepIndex].climb != nil else { return }
        climbByStep[structuredStepIndex, default: ATHLTHClimbTally()].add(gain)
    }

    private func startTimer() {
        stopTimer()

        timer = Timer.scheduledTimer(
            withTimeInterval: 1,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      let builder = self.workoutBuilder
                else {
                    return
                }

                let elapsed = builder.elapsedTime
                let lapElapsed = max(elapsed - self.lastLapElapsedTime, 0)
                let lapDistance = max(self.distanceMeters - self.lastLapDistanceMeters, 0)
                if self.elapsedTime != elapsed { self.elapsedTime = elapsed }
                if self.currentLapElapsedTime != lapElapsed {
                    self.currentLapElapsedTime = lapElapsed
                }
                if self.currentLapDistanceMeters != lapDistance {
                    self.currentLapDistanceMeters = lapDistance
                }
                // Keep the clock alive for resume and rest deadlines. A paused
                // recorder has no new effort, nutrition or pace cues to evaluate.
                guard self.state == .running else { return }
                self.updateLocationPowerPolicy()

                // Preserve the one-second deadline clock, but do not run
                // unrelated strength, running or coach work for every sport.
                let now = Date()
                // A missed delegate delivery must not hide an already
                // collected sensor sample. Never invent its timestamp.
                if self.state == .running,
                   !ATHLTHCoachSensorFreshness.validHeartRate(
                       self.heartRate, sampledAt: self.coachHeartRateSampleAt, now: now
                   ), Int(elapsed) % 5 == 0 {
                    self.refreshCollectedHeartRate(from: builder)
                }
                if self.kind == .running {
                    self.evaluateIndoorSuggestion(now: now)
                }
                if self.kind == .strength {
                    self.evaluateCriticalCountToStrengthRest()
                    self.evaluateCriticalStrengthGroupCountdown()
                    self.announceStrengthEMOMMinuteIfDue(now: now)
                    self.askWhenSetIsDone(now: now)
                    self.advanceEmbeddedHybridIntervalIfNeeded(at: now)
                }
                if self.kind == .running || self.kind == .walking {
                    self.evaluateCriticalRunningRecoveryCountdown()
                    self.recordRunningMinuteIfDue()
                    self.evaluateStructuredRunningWorkout()
                }
                // Target and coach functions retain their own gating and
                // time-based triggers, including during hybrid workouts.
                self.evaluateWorkoutTargetAlerts()
                self.evaluateMeasuredHeartRateZoneCoach()
                self.evaluateFuelAudioCoach()
                self.evaluateAudioCoach()
                await self.sendLiveSnapshot()
            }
        }
    }

    private func resetAudioCoachThresholds() {
        soloGhostCueTracker = .init()
        latestRunningCoachReport = nil
        lastGoalEncouragementAt = nil
        measuredCoachZoneCandidate = nil
        measuredCoachZoneStartedAt = nil
        measuredCoachLastZoneAnnouncementAt = nil
        smartCoachState.reset()
        adaptiveCoachState.reset()
        let configuration = audioCoachConfiguration
        customAudioCoachLastSlots = ATHLTHAudioCoachRuleDelivery.initialSlots(
            rules: configuration.activeCustomRules,
            distanceMeters: distanceMeters,
            elapsedSeconds: elapsedTime
        )
        nextFuelAnnouncementSeconds = ATHLTHFuelVoicePrompt.nextDue(
            after: elapsedTime,
            config: configuration
        )

        if configuration.enabled,
           let interval = configuration.distanceIntervalMeters,
           interval > 0 {
            let completedIntervals =
                floor(distanceMeters / interval)
            nextDistanceAnnouncementMeters =
                (completedIntervals + 1) * interval
        } else {
            nextDistanceAnnouncementMeters = nil
        }

        if configuration.enabled,
           let interval = configuration.timeIntervalSeconds,
           interval > 0 {
            let completedIntervals =
                floor(elapsedTime / interval)
            nextTimeAnnouncementSeconds =
                (completedIntervals + 1) * interval
        } else {
            nextTimeAnnouncementSeconds = nil
        }
    }

    private func announceAudioCoachReadyIfNeeded() {
        guard state == .running,
              audioCoachConfiguration.enabled,
              !audioCoachReadyAnnouncedForWorkout
        else {
            return
        }

        audioCoachReadyAnnouncedForWorkout = true

        guard audioCoachConfiguration
            .shouldAnnounceWorkoutStart
        else {
            return
        }

        WKInterfaceDevice.current().play(.click)

        var english = "Audio Coach ready. Workout started."
        var norwegian = "Audio Coach er klar. Økten er startet."
        if let strength = strengthSession, strength.completedSets == 0,
           let name = strength.exerciseName {
            english += " First exercise: \(name). \(strength.setCount) sets."
            norwegian += " Første øvelse: \(name). \(strength.setCount) sett."
        }

        if let strength = strengthSession, strength.completedSets == 0 {
            askStrengthCoachQuestions(.workoutStart)
        }

        speak(
            coachPhrase(english: english, norwegian: norwegian),
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .workoutStart,
                key: "ready",
                priority: .routineCoach,
                validFor: 15
            )
        )
    }

    private func evaluateFuelAudioCoach() {
        guard state == .running,
              audioCoachConfiguration.enabled,
              !coachSpeechPaused,
              let next = nextFuelAnnouncementSeconds,
              elapsedTime >= next
        else { return }

        let config = audioCoachConfiguration
        // Advance based on elapsed workout time, never wall clock time.
        // If a watch/phone reconnect misses a slot, skip stale prompts.
        nextFuelAnnouncementSeconds = ATHLTHFuelVoicePrompt.nextDue(
            after: elapsedTime,
            config: config
        )

        // Never catch up an overdue cue after a long pause or reconnect.
        guard ATHLTHFuelVoicePrompt.isFreshDue(
            elapsed: elapsedTime,
            scheduled: next
        ),
        let phrase = ATHLTHFuelVoicePrompt.phrase(config: config)
        else { return }

        speak(
            phrase,
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone,
                key: "fuel:\(Int(next))",
                priority: .routineCoach,
                validFor: 12
            )
        )
    }

    /// Read only crossed rule milestones; the routine scheduler merges
    /// these with basic distance/time updates before speaking.
    private var coachReadoutContext: ATHLTHCoachReadoutContext {
        if kind == .strength, let strengthSession {
            var context = ATHLTHCoachReadoutContext.make(strength: strengthSession)
            context.averageHeartRateBPM = averageHeartRate
            return context
        }
        let rules = audioCoachConfiguration.activeCustomRules
        var context = ATHLTHCoachReadoutContext.make(
            plan: ATHLTHCoachReadoutContext.needsSegmentData(rules) ? structuredRunningWorkout : nil,
            index: currentCoachRunningStepIndex,
            elapsed: currentStructuredStepElapsedTime,
            distance: currentStructuredStepDistanceMeters,
            recorded: recordedStructuredRunSteps,
            routeRemainingMeters: routeRemainingMeters
        )
        context.averageHeartRateBPM = averageHeartRate
        coachCadenceSensor.apply(to: &context)
        if let updated = ghostComparisonUpdatedAt,
           Date().timeIntervalSince(updated) >= 0,
           Date().timeIntervalSince(updated) <= 15 {
            context.ghostTimeDifferenceSeconds = ghostTimeDeltaSeconds
            context.ghostDistanceDifferenceMeters = ghostDistanceDeltaMeters
        }
        if kind == .running || kind == .walking {
            // Only the active exercise's prescribed zone may trigger a
            // target-zone alert. No inferred zone when not configured.
            context.plannedHeartRateZone =
                currentStructuredRunningStep?.targetHeartRateZone ??
                targetAlertConfiguration?.heartRateZone
            if usesOutdoorGPS, coachElevation.hasReliableGain {
                context.elevationGainMeters = coachElevation.gainMeters
                context.isUphill = coachElevation.uphill
            }
            // Measured values, never a programmed treadmill speed.
            context.overallPaceSecondsPerKilometer =
                distanceMeters >= 1_000 ? averagePaceSecondsPerKilometer : nil
            context.lastKilometerPaceSecondsPerKilometer =
                lastKilometerPaceSecondsPerKilometer
            context.targetPaceSecondsPerKilometer =
                currentStructuredRunningStep?.targetPaceMinSecondsPerKilometer ??
                currentStructuredRunningStep?.targetPaceMaxSecondsPerKilometer ??
                treadmillTargetPaceSecondsPerKilometer
            context.targetSlowestPaceSecondsPerKilometer =
                currentStructuredRunningStep?.targetPaceMaxSecondsPerKilometer ??
                currentStructuredRunningStep?.targetPaceMinSecondsPerKilometer ??
                treadmillTargetPaceSecondsPerKilometer
        }
        return context
    }

    /// The same rule policy runs on Watch and the iPhone voice mirror.
    /// Watch supplies original HealthKit measurements; unsupported sports
    /// never inherit running pace, route, lap or strength-set readouts.
    private func evaluateCustomAudioCoachRules() -> [ATHLTHAudioCoachDueAnnouncement] {
        guard !coachSpeechPaused else { return [] }
        let sport = kind.rawValue
        let rules = kind == .strength
            ? ATHLTHAudioCoachSportPolicy.eligibleStrengthRules(
                audioCoachConfiguration.activeCustomRules
            )
            : ATHLTHAudioCoachSportPolicy.eligibleRules(
                audioCoachConfiguration.activeCustomRules,
                sport: sport,
                measuredDistanceSupported: kind.supportsDistanceMetric &&
                    distanceMeters.isFinite && distanceMeters > 0
            )
        guard !rules.isEmpty else { return [] }
        let running = ATHLTHAudioCoachSportPolicy.supportsRunningPace(sport)
        let eligibleDistance = kind.supportsDistanceMetric &&
            distanceMeters.isFinite ? max(0, distanceMeters) : 0
        var readout = running || kind == .strength ? coachReadoutContext : .init()
        readout.appleLiveHeartRateZones = effectiveAppleLiveHeartRateZones
        return ATHLTHAudioCoachRuleDelivery.dueAnnouncements(
            rules: rules,
            distanceMeters: eligibleDistance,
            elapsedSeconds: elapsedTime,
            paceSecondsPerKilometer:
                running && ATHLTHCoachSensorFreshness.validPace(
                    currentPaceSecondsPerKilometer, sampledAt: coachPaceSampleAt
                ) ? currentPaceSecondsPerKilometer : nil,
            heartRateBPM: hasFreshHeartRate ? heartRate : nil,
            norwegian: coachPhrase(english: "en", norwegian: "no") == "no",
            maximumHeartRateBPM: audioCoachConfiguration.smartPrompts?
                .maximumHeartRateBPM ?? structuredRunningWorkout?.heartRateZoneMaximumBPM,
            context: readout,
            sport: sport,
            lastSlots: &customAudioCoachLastSlots
        )
    }

    private func evaluateSmartAudioCoach() {
        guard !coachSpeechPaused,
              kind == .running || kind == .walking,
              let configuredSettings = audioCoachConfiguration.smartPrompts
        else { return }
        // Exact scheduled motivation groups own their cadence. Do not also
        // emit the legacy approximate motivation timer for the same workout.
        var resolvedSettings = configuredSettings
        if (audioCoachConfiguration.activeCustomRules).contains(where: {
            $0.isEnabled && $0.selectedMetrics.contains(.motivation)
        }) {
            resolvedSettings.motivationEnabled = false
        }
        let settings = resolvedSettings
        let norwegian = coachPhrase(english: "en", norwegian: "no") == "no"
        if usesOutdoorGPS, let location = lastAcceptedOutdoorLocation {
            smartCoachState.observeTerrain(location: location)
        }
        if usesOutdoorGPS, let location = lastAcceptedOutdoorLocation,
           let message = smartCoachState.nextLandmark(
               settings: settings,
               latitude: location.coordinate.latitude,
               longitude: location.coordinate.longitude,
               horizontalAccuracy: location.horizontalAccuracy,
               locationAge: Date().timeIntervalSince(location.timestamp),
               norwegian: norwegian,
               elapsedSeconds: elapsedTime,
               routeProgressPercent: routeProgressPercent
           ) {
            speak(
                message,
                priority: .routineCoach,
                event: ATHLTHCoachEvent(
                    kind: .routineMilestone,
                    key: "smart-place:\(Int(elapsedTime))",
                    priority: .routineCoach,
                    validFor: 12
                )
            )
            return
        }

        // Sensor-validated, cooldown-limited interventions must never
        // claim a hill is flat without reliable altitude evidence.
        let target = ATHLTHHeartRateZoneCoachTarget.configuration(
            configured: targetAlertConfiguration,
            stepZone: (awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRateZone) ??
                settings.preferredHeartRateZone,
            maximumBPM: structuredRunningWorkout?.heartRateZoneMaximumBPM ??
                settings.maximumHeartRateBPM,
            stepPercentMin: awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRatePercentMin,
            stepPercentMax: awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRatePercentMax,
            suppressHeartRateForUnzonedStep:
                structuredRunningWorkout != nil &&
                currentStructuredRunningStep?.targetHeartRateZone == nil &&
                (currentStructuredRunningStep?.targetHeartRatePercentMin == nil ||
                 currentStructuredRunningStep?.targetHeartRatePercentMax == nil)
        )
        let adaptiveReadout = currentStructuredRunningStep.map {
            ATHLTHRunIntervalReadout.resolve(
                step: $0, elapsedSeconds: currentStructuredStepElapsedTime,
                distanceMeters: currentStructuredStepDistanceMeters
            )
        }
        if let message = adaptiveCoachState.nextCue(
            settings: settings,
            elapsed: elapsedTime,
            measuredPaceSecondsPerKilometer:
                ATHLTHCoachSensorFreshness.validPace(
                    currentPaceSecondsPerKilometer, sampledAt: coachPaceSampleAt
                ) ? currentPaceSecondsPerKilometer : nil,
            targetSlowestPaceSecondsPerKilometer:
                currentStructuredRunningStep?.targetPaceMaxSecondsPerKilometer ??
                currentStructuredRunningStep?.targetPaceMinSecondsPerKilometer,
            measuredHeartRateBPM: hasFreshHeartRate ? heartRate : nil,
            targetHeartRateMinimumBPM: target?.heartRateEnabled == true
                ? target?.heartRateMinimumBPM : nil,
            targetHeartRateMaximumBPM: target?.heartRateEnabled == true
                ? target?.heartRateMaximumBPM : nil,
            stepIndex: currentStructuredRunningStep == nil ? nil : structuredStepIndex,
            stepPhase: awaitingMainStart ? "warmup" : currentStructuredRunningStep?.phase,
            stepRemainingSeconds: adaptiveReadout?.unit == .seconds ? adaptiveReadout?.remaining : nil,
            reliableNotClimbing: usesOutdoorGPS &&
                smartCoachState.isReliablyNotClimbing,
            norwegian: norwegian
        ) {
            smartCoachState.noteExternalPrompt(elapsed: elapsedTime, settings: settings)
            speak(
                message,
                priority: .routineCoach,
                event: ATHLTHCoachEvent(
                    kind: .routineMilestone,
                    key: "adaptive-motivation:\(Int(elapsedTime))",
                    priority: .routineCoach,
                    validFor: 12
                )
            )
            return
        }

        if let message = smartCoachState.nextMotivation(
            settings: settings,
            elapsed: elapsedTime,
            paceSecondsPerKilometer: ATHLTHCoachSensorFreshness.validPace(
                currentPaceSecondsPerKilometer, sampledAt: coachPaceSampleAt
            ) ? currentPaceSecondsPerKilometer : nil,
            norwegian: norwegian,
            environment: ATHLTHCoachEnvironmentalContext(
                routeRemainingMeters: usesOutdoorGPS
                    ? routeRemainingMeters : nil,
                routeProgressPercent: usesOutdoorGPS
                    ? routeProgressPercent : nil,
                terrain: usesOutdoorGPS && smartCoachState.hasReliableTerrainEvidence
                    ? smartCoachState.inferredTerrain : nil,
                stepIndex: currentStructuredRunningStep == nil ? nil : structuredStepIndex,
                stepPhase: awaitingMainStart ? "warmup" : currentStructuredRunningStep?.phase,
                stepRemainingSeconds: adaptiveReadout?.unit == .seconds ? adaptiveReadout?.remaining : nil,
                aboveMeasuredHeartRateTarget: hasFreshHeartRate &&
                    target?.heartRateEnabled == true &&
                    (target?.heartRateMaximumBPM.map { heartRate > $0 } ?? false)
            )
        ) {
            speak(
                message,
                priority: .routineCoach,
                event: ATHLTHCoachEvent(
                    kind: .routineMilestone,
                    key: "smart-motivation:\(Int(elapsedTime))",
                    priority: .routineCoach,
                    validFor: 12
                )
            )
        }
    }

    private func evaluateAudioCoach() {
        let cadenceAllowed = state == .running && !automaticPauseActive && !coachSpeechPaused &&
            audioCoachConfiguration.enabled && (kind == .running || kind == .walking) &&
            audioCoachConfiguration.activeCustomRules.contains { rule in
                rule.trigger.isCadenceCondition && (rule.activityFilter ?? .all).matches(
                    sport: kind.rawValue, context: .init(isEffort: structuredRunningWorkout != nil))
            }
        coachCadenceSensor.setEnabled(cadenceAllowed)
        guard state == .running,
              audioCoachConfiguration.enabled
        else {
            return
        }
        // After the other messages of this moment.
        defer { evaluateRunQuestions() }

        if structuredRunningWorkout?.soloGhostRace == true,
           audioCoachConfiguration.ghostUpdatesEnabled != false,
           !structuredWorkoutComplete, !awaitingMainStart,
           let step = currentStructuredRunningStep,
           let pace = step.ghostPaceSecondsPerKilometer,
           let cue = soloGhostCueTracker.evaluate(
               stepID: step.id, elapsed: currentStructuredStepElapsedTime,
               meters: currentStructuredStepDistanceMeters,
               pace: pace, targetMeters: step.distanceMeters, targetSeconds: step.durationSeconds,
               norwegian: coachPhrase(english: "en", norwegian: "no") == "no",
               plan: step.ghostPacePlan,
               announcesLeadChanges: audioCoachConfiguration.ghostAnnouncesLeadChanges != false,
               announcesFinalStretch: audioCoachConfiguration.ghostAnnouncesFinalStretch != false,
               announcesStart: structuredStepIndex > 0) {
            if let tookLead = cue.tookLead {
                WKInterfaceDevice.current().play(tookLead ? .directionUp : .directionDown)
            }
            speak(cue.text, priority: .routineCoach,
                  event: ATHLTHCoachEvent(kind: .ghostUpdate, key: cue.key, priority: .routineCoach, validFor: 10))
        }

        let customDue = evaluateCustomAudioCoachRules()
        let coveredMetrics = customDue.reduce(
            into: Set<ATHLTHAudioCoachRule.Metric>()
        ) { result, item in
            result.formUnion(item.metrics)
        }

        var shouldAnnounce = false
        var milestoneKeys: [String] = []

        if kind.supportsDistanceMetric,
           distanceMeters.isFinite,
           let interval = audioCoachConfiguration.distanceIntervalMeters,
           interval > 0,
           let nextDistance = nextDistanceAnnouncementMeters,
           distanceMeters >= nextDistance {
            milestoneKeys.append("d\(Int(nextDistance.rounded()))")
            repeat {
                nextDistanceAnnouncementMeters =
                    (nextDistanceAnnouncementMeters ?? nextDistance) +
                    interval
            } while distanceMeters >=
                (nextDistanceAnnouncementMeters ?? .greatestFiniteMagnitude)

            shouldAnnounce = true
        }

        if let interval =
                audioCoachConfiguration.timeIntervalSeconds,
           interval > 0,
           let nextTime = nextTimeAnnouncementSeconds,
           elapsedTime >= nextTime {
            milestoneKeys.append("t\(Int(nextTime.rounded()))")
            repeat {
                nextTimeAnnouncementSeconds =
                    (nextTimeAnnouncementSeconds ?? nextTime) +
                    interval
            } while elapsedTime >=
                (nextTimeAnnouncementSeconds ?? .greatestFiniteMagnitude)

            shouldAnnounce = true
        }

        let maySpeakRoutine = shouldAnnounce && kind != .strength &&
            ATHLTHCoachRoutineContextPolicy.shouldSpeakMilestone(
                step: currentStructuredRunningStep,
                elapsedInStep: currentStructuredStepElapsedTime,
                distanceInStepMeters: currentStructuredStepDistanceMeters
            )
        var standard = ""
        if maySpeakRoutine {
            standard = metricsAnnouncement(excluding: coveredMetrics)
            if audioCoachConfiguration.ghostUpdatesEnabled != false,
               !structuredWorkoutComplete,
               let ghost = soloGhostLiveState,
               let phrase = ATHLTHSoloGhostComparison.coachPhrase(
                   gapSeconds: ghost.gapSeconds, norwegian: coachPhrase(english: "en", norwegian: "no") == "no") {
                standard += standard.isEmpty ? phrase : ". " + phrase
            }
            if let feedback = ATHLTHCoachGoalEncouragement.phrase(
                style: audioCoachConfiguration.speechStyle ?? .balanced,
                step: currentStructuredRunningStep,
                paceSecondsPerKilometer: currentPaceSecondsPerKilometer,
                paceSampleAt: coachPaceSampleAt,
                elapsedInStep: currentStructuredStepElapsedTime,
                lastSpokenAt: lastGoalEncouragementAt,
                norwegian: coachPhrase(english: "en", norwegian: "no") == "no"
            ) {
                standard += standard.isEmpty ? feedback : ". " + feedback
                lastGoalEncouragementAt = Date()
            }
        }
        let combined = ATHLTHCoachRoutineComposition.compose(
            regular: standard, customDue: customDue
        )
        if !combined.isEmpty {
            WKInterfaceDevice.current().play(.click)
            speak(
                combined,
                priority: .routineCoach,
                event: ATHLTHCoachEvent(
                    kind: .routineMilestone,
                    key: ATHLTHAudioCoachRuleDelivery.stableDeliveryKey(
                        standardMilestones: maySpeakRoutine ? milestoneKeys : [],
                        customAnnouncements: customDue
                    ),
                    priority: .routineCoach,
                    validFor: 10,
                    preferred: customDue.contains { $0.highPriority } ||
                        (maySpeakRoutine && !milestoneKeys.isEmpty &&
                         audioCoachConfiguration.hasHighPriorityReadout)
                )
            )
        }
        evaluateSmartAudioCoach()
    }

    /// Sample once per 60 seconds of active step time, plus any residual
    /// seconds when the user advances. Do not substitute target speed for
    /// measured Watch distance or mark manually set incline as measured.
    /// Sample actual Watch distance and time for ordinary treadmill sessions,
    /// including those without a structured interval workout.
    private func recordRunningMinuteIfDue(force: Bool = false) {
        guard state == .running || (force && state == .ending && finishing),
              kind == .running || kind == .walking,
              !awaitingMainStart else { return }

        let step = currentStructuredRunningStep
        let index = step == nil ? -1 : structuredStepIndex
        if !structuredWorkoutComplete, structuredRunningWorkout?.soloGhostStepIndex == index {
            ATHLTHGhostRaceReport.Sample.append(
                elapsed: currentStructuredStepElapsedTime, meters: currentStructuredStepDistanceMeters,
                to: &soloGhostTrack, force: force)
        }
        let history = recordedStructuredRunMinutes.filter { $0.stepIndex == index }
        let previousEnd = history.last?.stepElapsedAtEndSeconds ?? 0
        let currentEnd = step == nil ? elapsedTime : currentStructuredStepElapsedTime
        let seconds = max(currentEnd - previousEnd, 0)
        guard (force && seconds >= 2) || (!force && seconds >= 60)
        else { return }
        let previouslyMeasured = history.reduce(0.0) { $0 + $1.recordedDistanceMeters }
        let measuredDistance = step == nil ? distanceMeters : currentStructuredStepDistanceMeters
        let newMeters = max(measuredDistance - previouslyMeasured, 0)
        recordedStructuredRunMinutes.append(ATHLTHRecordedRunningMinute(
            stepIndex: index,
            stepElapsedAtEndSeconds: currentEnd,
            activeSeconds: seconds,
            recordedDistanceMeters: newMeters,
            watchHeartRateBPM: hasFreshHeartRate ? heartRate : nil,
            targetPaceSecondsPerKilometer: step?.targetPaceMinSecondsPerKilometer,
            targetTreadmillInclinePercent: step?.targetTreadmillInclinePercent,
            manuallyEnteredTreadmillInclinePercent: treadmillInclinePercent
        ))
    }

    private func evaluateStructuredRunningWorkout() {
        guard state == .running,
              !awaitingMainStart,
              (kind == .running || kind == .walking),
              !structuredWorkoutComplete,
              let step = currentStructuredRunningStep
        else {
            return
        }

        announceIntervalProgressIfDue(for: step)

        // Warm-up and cool-down are minimum suggested times, never auto-advance.
        // The runner explicitly chooses when the actual main set begins or ends.
        if step.phase == "cooldown" ||
           (step.phase == "warmup" &&
            structuredRunningWorkout?.autoStartMainAfterWarmup != true) { return }
        if step.measure == .time,
           step.phase != "warmup",
           structuredRunningWorkout?.autoAdvanceTimedSteps == false {
            return
        }
        guard ATHLTHRunningStepEngine
            .isCompleted(
                step: step,
                elapsedTime: elapsedTime,
                distanceMeters: distanceMeters,
                stepStartElapsedTime:
                    structuredStepStartElapsedTime,
                stepStartDistanceMeters:
                    structuredStepStartDistanceMeters
            )
        else {
            return
        }

        advanceStructuredRunningWorkout()
    }

    private func announceIntervalProgressIfDue(for step: WatchRunningWorkoutStep) {
        guard audioCoachConfiguration.enabled,
              !coachSpeechPaused,
              let configuration = structuredRunningWorkout,
              step.measure == .time,
              let total = step.durationSeconds,
              total > 0 else { return }

        let elapsed = currentStructuredStepElapsedTime
        let remaining = max(total - elapsed, 0)
        let norwegian = coachPhrase(english: "en", norwegian: "no") == "no"

        if let motivation = ATHLTHIntervalCoachCue.motivation(
            step.intervalMotivation, phase: step.phase,
            elapsed: elapsed, remaining: remaining, norwegian: norwegian,
            measuredZone: hasFreshHeartRate ? ATHLTHHeartRateZones.measuredZone(
                heartRateBPM: heartRate,
                maximumBPM: audioCoachConfiguration.smartPrompts?.maximumHeartRateBPM ??
                    structuredRunningWorkout?.heartRateZoneMaximumBPM
            ) : nil
        ) {
            speak(motivation.text, priority: .structuredStep,
                  event: ATHLTHCoachEvent(
                    kind: .runningStep, key: "motivation:\(structuredStepIndex):\(motivation.key)",
                    priority: .structuredStep, validFor: 2, runningStepIndex: structuredStepIndex
                  ))
            return
        }

        if let lead = configuration.intervalCoachCountdownSeconds,
           step.intervalMotivation?.finalSeconds.map(Double.init) != lead,
           lead >= 5, lead < total,
           remaining > 0, remaining <= lead,
           remaining > lead - 2.5 {
            let key = "\(structuredStepIndex):\(Int(lead))"
            if lastIntervalWarningCueKey != key {
                lastIntervalWarningCueKey = key
                speak(
                    norwegian ? "\(Int(remaining.rounded())) sekunder igjen av \(step.title)"
                              : "\(Int(remaining.rounded())) seconds left in \(step.title)",
                    priority: .structuredStep,
                    event: ATHLTHCoachEvent(
                        kind: .runningStep, key: "warning:\(key)",
                        priority: .structuredStep, validFor: 2, runningStepIndex: structuredStepIndex
                    )
                )
            }
            return
        }

        guard let interval = configuration.intervalCoachCueEverySeconds,
              interval >= 15, interval.isFinite,
              elapsed >= interval else { return }
        let slot = Int(floor(elapsed / interval))
        let dueTime = Double(slot) * interval
        guard slot > 0, elapsed - dueTime < 2.5, remaining > 2 else { return }
        let key = "\(structuredStepIndex):\(slot)"
        guard lastIntervalProgressCueKey != key else { return }
        lastIntervalProgressCueKey = key
        speak(
            norwegian ? "\(Int(remaining.rounded())) sekunder igjen av \(step.title)"
                      : "\(Int(remaining.rounded())) seconds remaining in \(step.title)",
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone, key: "interval:\(key)",
                priority: .routineCoach, validFor: 8
            )
        )
    }

    /// One action for the runner, but two deliberate steps at the warm-up boundary.
    func advanceStructuredRunningWorkoutManually() {
        guard state == .running,
              currentStructuredRunningStep != nil,
              !structuredWorkoutComplete,
              (awaitingMainStart || nextStructuredRunningStep != nil) else { return }
        if awaitingMainStart {
            startStructuredMainAfterWarmup()
            return
        }
        guard let current = currentStructuredRunningStep,
              current.phase == "warmup" ||
              current.phase == "cooldown" ||
              current.measure == .open || current.manuallyAdvance == true ||
              structuredRunningWorkout?.autoAdvanceTimedSteps == false else {
            // Prevent a double tap on Start main from skipping effort one.
            return
        }
        advanceStructuredRunningWorkout(manually: true)
    }

    private func startStructuredMainAfterWarmup() {
        guard state == .running, awaitingMainStart,
              currentStructuredRunningStep != nil else { return }
        // Discard distance/time while waiting; it never becomes a work interval.
        structuredStepStartElapsedTime = elapsedTime
        structuredStepStartDistanceMeters = distanceMeters
        lastIntervalProgressCueKey = nil
        lastIntervalWarningCueKey = nil
        if structuredRunningWorkout?.deferRouteUntilMain == true,
           structuredStepIndex == 1 {
            routeLegDistanceOffsetMeters = distanceMeters
            ghostMainStartElapsedTime = elapsedTime
        }
        publish { self.awaitingMainStart = false }
        persistWorkoutRecoveryState()
        WKInterfaceDevice.current().play(.start)
        announceCurrentStructuredStep(prefix: "Starting")
    }

    private func advanceStructuredRunningWorkout(manually: Bool = false) {
        guard state == .running,
              let workout = structuredRunningWorkout,
              let stageDecision = ATHLTHWorkoutStagePolicy.afterStage(
                  at: structuredStepIndex, totalStages: workout.steps.count
              ) else { return }

        // The last prescribed step completes the recipe but deliberately
        // does NOT finish the original HealthKit workout.
        if case .advance = stageDecision {
            guard state == .running,
                  allowsSharedWorkoutTransition(
                      .advance, stageIndex: structuredStepIndex,
                      stageCount: workout.steps.count
                  ) else { return }
        }

        let finishedIndex = structuredStepIndex
        let finishedStep = workout.steps.indices.contains(finishedIndex)
            ? workout.steps[finishedIndex] : nil
        // Book the precise scheduled end for automatic timed steps.
        let endElapsed: TimeInterval = {
            if !manually, finishedStep?.measure == .time,
               let seconds = finishedStep?.durationSeconds, seconds > 0 {
                return structuredStepStartElapsedTime + seconds
            }
            return elapsedTime
        }()
        recordRunningMinuteIfDue(force: true)
        let seconds = max(0, endElapsed - structuredStepStartElapsedTime)
        let meters = distanceMeters - structuredStepStartDistanceMeters
        if seconds >= 0, meters >= 0,
           workout.steps.indices.contains(finishedIndex),
           !recordedStructuredRunSteps.contains(where: { $0.index == finishedIndex }) {
            let finishedStep = workout.steps[finishedIndex]
            recordedStructuredRunSteps.append(ATHLTHRecordedRunningStep(
                index: finishedIndex,
                title: finishedStep.title,
                phase: finishedStep.phase,
                activeSeconds: seconds,
                distanceMeters: meters,
                isUserReported: false,
                targetPaceSecondsPerKilometer:
                    finishedStep.targetPaceMinSecondsPerKilometer,
                targetDurationSeconds: finishedStep.durationSeconds,
                targetHeartRateZone: finishedStep.targetHeartRateZone,
                targetTreadmillInclinePercent:
                    finishedStep.targetTreadmillInclinePercent,
                climb: finishedStep.climb,
                ascentMeters: climbByStep[finishedIndex]?.ascentMeters,
                uphillMeters: climbByStep[finishedIndex]?.uphillMeters
            ))
        }

        let onlyNumbersAtBoundary = finishedStep?.measure == .time &&
            ATHLTHCoachBoundaryCountdown.forRunningStep(
                workout.steps, at: finishedIndex,
                configuration: audioCoachConfiguration
            )?.after == .numbersOnly
        if audioCoachConfiguration.enabled, !onlyNumbersAtBoundary,
           let report = ATHLTHRunningCoachReport.make(
               steps: workout.steps, finishedIndex: finishedIndex,
               recorded: recordedStructuredRunSteps
           ) {
            latestRunningCoachReport = report
            let norwegian = coachPhrase(english: "en", norwegian: "no") == "no"
            speak(report.text(norwegian: norwegian), priority: .structuredStep, event: report.event)
        }

        guard case .advance(let nextIndex) = stageDecision else {
            structuredWorkoutComplete = true
            persistWorkoutRecoveryState()
            WKInterfaceDevice.current().play(.success)
            if workout.soloGhostStepIndex == finishedIndex, let finishedStep,
               let pace = finishedStep.ghostPaceSecondsPerKilometer,
               let finished = recordedStructuredRunSteps.first(where: { $0.index == finishedIndex }),
               let result = ATHLTHSoloGhostComparison.result(
                   elapsed: finished.activeSeconds, meters: finished.distanceMeters, pace: pace,
                   targetMeters: finishedStep.distanceMeters, targetSeconds: finishedStep.durationSeconds,
                   plan: finishedStep.ghostPacePlan) {
                if audioCoachConfiguration.enabled, audioCoachConfiguration.ghostUpdatesEnabled != false,
                   let phrase = ATHLTHSoloGhostComparison.finishPhrase(
                       result, norwegian: coachPhrase(english: "en", norwegian: "no") == "no") {
                    speak(phrase, priority: .structuredStep)
                }
                return
            }
            let scoped = ATHLTHCoachBoundaryCountdown.forRunningStep(
                workout.steps, at: finishedIndex, configuration: audioCoachConfiguration
            )
            if audioCoachConfiguration.enabled,
               scoped?.after != .numbersOnly,
               (scoped != nil || audioCoachConfiguration.announceCurrentWorkoutStep) {
                let norwegian = coachPhrase(english: "en", norwegian: "no") == "no"
                let message = scoped?.after == .shortAlert
                    ? ATHLTHCoachBoundaryCountdown.shortMessage(
                        for: scoped!, norwegian: norwegian
                      )
                    : coachPhrase(
                        english: "Structured workout complete. Continue easy or finish your workout when ready.",
                        norwegian: "Den strukturerte økten er fullført. Fortsett rolig eller avslutt økten når du er klar."
                      )
                speak(message, priority: .structuredStep)
            }
            return
        }

        structuredStepStartElapsedTime = endElapsed
        structuredStepStartDistanceMeters = distanceMeters

        targetViolationStartedAt = nil
        lastTargetAlertAt = nil
        targetWasOutside = false

        let mustStartMainManually = finishedStep?.phase == "warmup" &&
            workout.autoStartMainAfterWarmup != true &&
            !(manually && (workout.deferRouteUntilMain == true || workout.soloGhostRace == true))
        if finishedStep?.phase == "warmup",
           workout.deferRouteUntilMain == true {
            routeLegDistanceOffsetMeters = distanceMeters
            if !mustStartMainManually {
                ghostMainStartElapsedTime = elapsedTime
            }
        }
        publish {
            self.structuredStepIndex = nextIndex
            self.awaitingMainStart = mustStartMainManually
            self.liveTargetStatus = nil
        }
        if treadmillInclinePercent != nil,
           let speed = ATHLTHBeltSpeedPolicy.speed(
               forPace: workout.steps[nextIndex].targetPaceMinSecondsPerKilometer
           ) {
            setBeltSpeedKilometersPerHour(speed)
        }

        persistWorkoutRecoveryState()
        WKInterfaceDevice.current().play(.notification)
        if mustStartMainManually {
            if audioCoachConfiguration.enabled {
                speak(
                    coachPhrase(
                        english: "Warm-up finished. Start the main section when ready.",
                        norwegian: "Oppvarming avsluttet. Start hoveddelen når du er klar."
                    ), priority: .structuredStep
                )
            }
        } else {
            let scoped = ATHLTHCoachBoundaryCountdown.forRunningStep(
                workout.steps, at: finishedIndex, configuration: audioCoachConfiguration
            )
            let action = scoped?.after ?? ATHLTHCoachRecoveryBoundary.afterAction(
                finishedPhase: finishedStep?.phase,
                nextPhase: workout.steps[nextIndex].phase,
                configuration: audioCoachConfiguration
            )
            if action == nil {
                announceCurrentStructuredStep(prefix: "Next")
            } else if action != .numbersOnly {
                let boundary = coachCueQueue.boundary(step: nextIndex)
                Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .milliseconds(650)) }
                    catch { return }
                    guard let self, self.coachCueQueue.permits(
                        boundary, currentStep: self.currentCoachRunningStepIndex
                    ) else { return }
                    if action == .nextStep {
                        self.announceCurrentStructuredStep(prefix: "Next")
                    } else {
                        let norwegian = self.coachPhrase(
                            english: "en", norwegian: "no"
                        ) == "no"
                        self.speak(
                            scoped.map {
                                ATHLTHCoachBoundaryCountdown.shortMessage(
                                    for: $0, norwegian: norwegian
                                )
                            } ?? ATHLTHCoachRecoveryBoundary.shortMessage(
                                finishedPhase: finishedStep?.phase,
                                norwegian: norwegian
                            ),
                            priority: .structuredStep, event: boundary.event
                        )
                    }
                }
            }
        }
    }

    private func announceCurrentStructuredStep(
        prefix: String
    ) {
        guard audioCoachConfiguration.enabled,
              audioCoachConfiguration.announceCurrentWorkoutStep,
              let step = currentStructuredRunningStep
        else {
            return
        }

        let position: ATHLTHCoachStructuredStepSpeech.Position
        switch prefix {
        case "Starting": position = .starting
        case "Next": position = .next
        default: position = .current
        }

        let norwegian = coachPhrase(
            english: "en", norwegian: "no"
        ) == "no"
        speak(
            ATHLTHIntervalCoachCue.appendToStepAnnouncement(
                ATHLTHCoachStructuredStepSpeech.phrase(
                    for: step,
                    position: position,
                    norwegian: norwegian
                ),
                step: step,
                norwegian: norwegian
            ),
            priority: .structuredStep,
            event: ATHLTHCoachEvent(
                kind: .runningStep,
                // Shared with the mirrored iPhone cue key for this step.
                key: String(structuredStepIndex),
                priority: .structuredStep,
                validFor: 15, runningStepIndex: structuredStepIndex
            )
        )
    }


    private var metricsAnnouncement: String {
        metricsAnnouncement(excluding: [])
    }

    private func metricsAnnouncement(
        excluding metrics: Set<ATHLTHAudioCoachRule.Metric>
    ) -> String {
        var parts: [String] = []
        let configuration = audioCoachConfiguration

        if configuration.announceDistance,
           kind.supportsDistanceMetric,
           !metrics.contains(.distance),
           distanceMeters.isFinite, distanceMeters > 0 {
            parts.append(
                coachPhrase(
                    english: "Distance",
                    norwegian: "Distanse"
                ) + " " +
                spokenDistance(distanceMeters)
            )
        }

        if configuration.announceElapsedTime,
           !metrics.contains(.elapsedTime) {
            parts.append(
                coachPhrase(
                    english: "Elapsed time",
                    norwegian: "Tid"
                ) + " " +
                spokenDuration(elapsedTime)
            )
        }

        let averageSecondsPerKilometer:
            TimeInterval? = {
            guard distanceMeters >= 100,
                  elapsedTime > 0
            else {
                return nil
            }

            return elapsedTime /
                (distanceMeters / 1_000)
        }()

        if configuration.announceAveragePace,
           ATHLTHAudioCoachSportPolicy.supportsRunningPace(kind.rawValue),
           !metrics.contains(.pace),
           let averageSecondsPerKilometer {
            parts.append(
                coachPhrase(
                    english: "Average pace",
                    norwegian: "Gjennomsnittstempo"
                ) + " " +
                spokenPace(averageSecondsPerKilometer)
            )
        }

        if configuration.announceHeartRate,
           !metrics.contains(.heartRate),
           ATHLTHCoachSensorFreshness.validHeartRate(
               heartRate,
               sampledAt: coachHeartRateSampleAt
           ) {
            parts.append(
                coachPhrase(
                    english: "Heart rate",
                    norwegian: "Puls"
                ) + " " +
                "\(Int(heartRate.rounded())) " +
                coachPhrase(
                    english: "beats per minute",
                    norwegian: "slag per minutt"
                )
            )
        }

        if configuration.announceClockTime, !metrics.contains(.clockTime) {
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            formatter.dateStyle = .none
            parts.append(
                coachPhrase(
                    english: "Time",
                    norwegian: "Klokken"
                ) + " " +
                formatter.string(from: Date())
            )
        }

        if let totalRouteMeters =
                configuration.routeDistanceMeters,
           totalRouteMeters > 0 {
            let remainingMeters =
                routeRemainingMeters ??
                max(
                    totalRouteMeters - distanceMeters,
                    0
                )

            if configuration
                .announceRemainingRouteDistance, !metrics.contains(.routeRemainingDistance) {
                parts.append(
                    coachPhrase(
                        english: "Remaining distance",
                        norwegian: "Gjenstående distanse"
                    ) + " " +
                    spokenDistance(remainingMeters)
                )
            }

            if configuration
                .announceEstimatedRemainingRouteTime, !metrics.contains(.estimatedRouteTime),
               let averageSecondsPerKilometer,
               remainingMeters > 0 {
                let estimatedRemaining =
                    averageSecondsPerKilometer *
                    (remainingMeters / 1_000)

                parts.append(
                    coachPhrase(
                        english: "Estimated time remaining",
                        norwegian: "Estimert tid igjen"
                    ) + " " +
                    spokenDuration(estimatedRemaining)
                )
            }
        }

        if let step = currentStructuredRunningStep,
           let remaining = ATHLTHCoachStructuredStepSpeech.remainingSummary(
                for: step,
                elapsedInStep: currentStructuredStepElapsedTime,
                distanceInStepMeters: currentStructuredStepDistanceMeters,
                announceTime: configuration.announceRemainingStepTime,
                announceDistance: configuration.announceRemainingStepDistance,
                norwegian: coachPhrase(english: "en", norwegian: "no") == "no"
           ) {
            parts.append(remaining)
        }

        return parts.joined(separator: ". ")
    }

    private func cachePlannedRouteGeometry(
        _ route: WatchRouteTransfer?
    ) {
        guard let route,
              route.points.count >= 2
        else {
            plannedRouteLocations = []
            plannedRouteCumulativeMeters = []
            plannedRouteGeometryMeters = 0
            return
        }

        let locations =
            route.points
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

    /// Current tempo for the last FULL, measured kilometre.
    private func recordRollingKilometerPace() {
        guard (kind == .running || kind == .walking),
              state == .running else { return }
        audioCoachRollingKilometer.record(
            distanceMeters: distanceMeters, activeSeconds: elapsedTime
        )
        let pace = audioCoachRollingKilometer.paceSecondsPerKilometer
        if lastKilometerPaceSecondsPerKilometer != pace {
            lastKilometerPaceSecondsPerKilometer = pace
        }
    }

    private func updateOutdoorMetrics(
        using location: CLLocation
    ) {
        guard (kind == .running || kind == .walking ||
                  (kind == .strength &&
                   ATHLTHHybridOutdoorRoutePolicy.mayCaptureStrengthRoute(
                       isOutdoor: usesOutdoorGPS,
                       isEmbeddedRunningInterval:
                           strengthSession?.isEmbeddedRunningInterval == true,
                       isResting: strengthSession?.isResting == true,
                       isExerciseComplete:
                           strengthSession?.currentExerciseComplete == true,
                       isWorkoutRunning: state == .running,
                       isAutomaticallyPaused: automaticPauseActive
                   ))),
              usesOutdoorGPS,
              ATHLTHCoachSensorFreshness.isFresh(
                  sampledAt: location.timestamp,
                  maximumAge: ATHLTHCoachSensorFreshness.maximumPaceAge
              )
        else {
            return
        }

        // Keep recording GPS route points even while native pace is fresh.
        let nativeSpeedFresh = kind == .running &&
            ATHLTHCoachSensorFreshness.isFresh(
                sampledAt: nativeRunningSpeedSampleAt,
                maximumAge: ATHLTHCoachSensorFreshness.maximumPaceAge
            )
        if !nativeSpeedFresh, let rawPace = ATHLTHRunningPace.outdoorGPS(
            speedMetersPerSecond: location.speed,
            isOutdoor: usesOutdoorGPS
        ) {
            let smoothed: TimeInterval
            if let existing = currentPaceSecondsPerKilometer {
                smoothed = existing * 0.72 + rawPace * 0.28
            } else {
                smoothed = rawPace
            }
            coachPaceSampleAt = location.timestamp
            publish {
                self.currentPaceSecondsPerKilometer = smoothed
            }
        }

        updateRouteNavigation(
            using: location
        )
    }

    private func updateRouteNavigation(
        using location: CLLocation
    ) {
        if structuredRunningWorkout?.deferRouteUntilMain == true,
           structuredStepIndex == 0 || awaitingMainStart {
            // Show the runner on the map, but do not follow the route yet.
            publishRouteNavigationPositionIfNeeded(location: location, nearestPointIndex: 0)
            return
        }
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
                        plannedRoute.map {
                            max(
                                $0.distanceKilometers *
                                    1_000,
                                0
                            )
                        },
                    workoutDistanceMeters: max(
                        distanceMeters - routeLegDistanceOffsetMeters, 0
                    ),
                    previousRouteMeters: routeProgressPercent.map {
                        $0 / 100 * plannedRouteGeometryMeters
                    },
                    courseAnchorMeters: ghostRaceConfiguration != nil
                        ? (ghostLastTrustedCourseMeters ?? 0) : nil,
                    secondsSinceCourseAnchor: ghostRaceConfiguration != nil
                        ? max(elapsedTime - (ghostLastTrustedCourseElapsed ?? 0), 0)
                        : nil
                )
        else {
            return
        }

        publish {
            self.routeProgressPercent =
                guidance.progressPercent
            self.routeRemainingMeters =
                guidance.remainingMeters
            self.routeDeviationMeters =
                guidance.deviationMeters
            self.routeDistanceToStartMeters =
                guidance.distanceToStartMeters
        }

        publishRouteNavigationPositionIfNeeded(
            location:
                location,
            nearestPointIndex:
                guidance
                    .nearestRoutePointIndex
        )

        updateGhostRace(
            traveledAlongRoute:
                guidance.traveledAlongRouteMeters,
            deviationMeters:
                guidance.deviationMeters,
            userLocation:
                location
        )

        evaluateRouteAlert(
            deviationMeters: guidance.deviationMeters,
            horizontalAccuracy: location.horizontalAccuracy,
            locationAge: abs(location.timestamp.timeIntervalSinceNow)
        )
        evaluateUpcomingRouteTurn(
            location: location,
            nearestIndex: guidance.nearestRoutePointIndex,
            deviationMeters: guidance.deviationMeters,
            progressMeters: guidance.traveledAlongRouteMeters
        )
    }

    private func publishRouteNavigationPositionIfNeeded(
        location: CLLocation,
        nearestPointIndex: Int
    ) {
        guard plannedRoute != nil
        else {
            return
        }

        let now = Date()
        if let lastRouteNavigationMapPublishedAt,
           now.timeIntervalSince(
                lastRouteNavigationMapPublishedAt
           ) < 0.85 {
            return
        }

        lastRouteNavigationMapPublishedAt = now

        let resolvedCourse =
            location.course >= 0 &&
            location.course <= 360
                ? location.course
                : nil

        publish {
            self.routeNavigationLatitude =
                location.coordinate.latitude
            self.routeNavigationLongitude =
                location.coordinate.longitude
            self.routeNavigationCourseDegrees =
                resolvedCourse
            self.routeNavigationNearestPointIndex =
                nearestPointIndex
            self.routeNavigationRevision &+= 1
        }
    }

    private func updateGhostRace(
        traveledAlongRoute: Double,
        deviationMeters: Double,
        userLocation: CLLocation
    ) {
        // Even a GPS update arriving after a phase change must not let the
        // opponent consume warm-up time or speak before the route starts.
        if structuredRunningWorkout?.deferRouteUntilMain == true {
            guard structuredStepIndex > 0, !awaitingMainStart else { return }
            if ghostMainStartElapsedTime == nil {
                ghostMainStartElapsedTime = max(
                    0, elapsedTime - currentStructuredStepElapsedTime
                )
            }
        }
        guard let ghost = ghostRaceConfiguration,
              ghost.points.count >= 2,
              ghost.routeDistanceMeters > 0 else { return }

        let points = ghost.points
        let targetTime = max(
            elapsedTime - (ghostMainStartElapsedTime ?? 0), 0
        )
        // Crucial: Ghost runs on its own fixed course clock. Its location
        // keeps moving even while the athlete is off the planned route.
        guard let ghostAtTime = ATHLTHGhostTimeline.interpolate(
            at: targetTime,
            count: points.count,
            position: { points[$0].elapsedTime },
            value: { points[$0].cumulativeMeters }
        ), ghostAtTime.isFinite else { return }

        if userLocation.horizontalAccuracy >= 0 &&
            userLocation.horizontalAccuracy <= 65 {
            publishGhostMapPositionIfNeeded(
                userLocation: userLocation,
                ghostDistanceMeters: ghostAtTime,
                routeDistanceMeters: ghost.routeDistanceMeters
            )
        }

        let reliable = ATHLTHGhostCourseProgressPolicy.isReliableOnRoute(
            horizontalAccuracy: userLocation.horizontalAccuracy,
            deviationMeters: deviationMeters,
            alertThresholdMeters: routeAlertConfiguration.deviationMeters
        )

        if !reliable {
            ghostOffRoute = true
            ghostReentryReliableSamples = 0
            ghostOvertakeTracker.invalidatePending()
            publish {
                self.ghostDistanceDeltaMeters = nil
                self.ghostTimeDeltaSeconds = nil
                self.ghostComparisonUpdatedAt = nil
            }
            return
        }

        // Two good fixes are required before comparing again after an
        // excursion. No status is announced on the first GPS snap-back.
        if ghostOffRoute {
            ghostReentryReliableSamples += 1
            if ghostReentryReliableSamples < 2 {
                ghostOvertakeTracker.invalidatePending()
                return
            }
            ghostOffRoute = false
            ghostReentryReliableSamples = 0
        }

        let userDistance = min(max(traveledAlongRoute, 0),
                               ghost.routeDistanceMeters)
        guard ATHLTHGhostCourseProgressPolicy.plausibleCourseAdvance(
            previousMeters: ghostLastTrustedCourseMeters,
            previousElapsed: ghostLastTrustedCourseElapsed,
            candidateMeters: userDistance,
            elapsed: elapsedTime
        ) else {
            ghostOvertakeTracker.invalidatePending()
            publish {
                self.ghostDistanceDeltaMeters = nil
                self.ghostTimeDeltaSeconds = nil
                self.ghostComparisonUpdatedAt = nil
            }
            return
        }

        let ghostAtDistance = ATHLTHGhostTimeline.interpolate(
            at: userDistance,
            count: points.count,
            position: { points[$0].cumulativeMeters },
            value: { points[$0].elapsedTime }
        )
        guard let ghostAtDistance, ghostAtDistance.isFinite else { return }
        ghostLastTrustedCourseMeters = max(
            ghostLastTrustedCourseMeters ?? 0, userDistance
        )
        ghostLastTrustedCourseElapsed = elapsedTime

        // Off-course extra kilometres cost elapsed time. They never advance
        // own course progress or drag the Ghost icon toward the runner.
        let distanceDelta = userDistance - ghostAtTime
        let timeDelta = ghostAtDistance - targetTime
        publish {
            self.ghostDistanceDeltaMeters = distanceDelta
            self.ghostTimeDeltaSeconds = timeDelta
            self.ghostComparisonUpdatedAt = Date()
        }

        evaluateGhostRaceCoach(
            configuration: ghost.audio,
            userDistance: userDistance,
            distanceDelta: distanceDelta,
            timeDelta: timeDelta
        )

        if let gap = ATHLTHGhostCourseProgressPolicy.ghostLeadPercent(
            runnerCourseMeters: userDistance,
            ghostCourseMeters: ghostAtTime,
            routeLengthMeters: ghost.routeDistanceMeters
        ), ATHLTHGhostCourseProgressPolicy.shouldAnnouncePercentGap(
            ghostLeadPercent: gap,
            lastAnnouncedPercent: ghostLastAnnouncedGapPercent,
            secondsSinceLast: ghostLastGapAlertAt.map {
                Date().timeIntervalSince($0)
            }
        ), let audio = ghost.audio, audio.enabled {
            ghostLastAnnouncedGapPercent = gap
            ghostLastGapAlertAt = Date()
            let percent = Int(abs(gap).rounded())
            deliverWorkoutAlert(
                english: gap > 0
                    ? "On the planned route, Ghost is about \(percent) percent ahead."
                    : "On the planned route, you are about \(percent) percent ahead.",
                norwegian: gap > 0
                    ? "På den planlagte ruten ligger Ghost omtrent \(percent) prosent foran."
                    : "På den planlagte ruten ligger du omtrent \(percent) prosent foran.",
                delivery: audio.resolvedImportantLeadChangeDelivery,
                haptic: .notification,
                priority: .ghostImportant
            )
        }
    }

    private func publishGhostMapPositionIfNeeded(
        userLocation: CLLocation,
        ghostDistanceMeters: Double,
        routeDistanceMeters: Double
    ) {
        let now = Date()
        // A HealthKit sample may be re-delivered after GPS stops. Never
        // stamp that old coordinate with "now" and present it as live.
        guard state == .running,
              !automaticPauseActive,
              userLocation.horizontalAccuracy.isFinite,
              (0...30).contains(userLocation.horizontalAccuracy),
              abs(now.timeIntervalSince(userLocation.timestamp)) <= 12,
              plannedRouteLocations.count >= 2,
              plannedRouteCumulativeMeters.count ==
                plannedRouteLocations.count,
              plannedRouteGeometryMeters > 0,
              routeDistanceMeters > 0
        else {
            return
        }
        if let lastGhostMapPublishedAt,
           now.timeIntervalSince(
                lastGhostMapPublishedAt
           ) < 0.85 {
            return
        }

        let progress =
            min(
                max(
                    ghostDistanceMeters /
                    routeDistanceMeters,
                    0
                ),
                1
            )
        let targetGeometryMeters =
            plannedRouteGeometryMeters *
            progress

        guard let ghostLocation =
                interpolatedPlannedRouteLocation(
                    atGeometryMeters:
                        targetGeometryMeters
                )
        else {
            return
        }

        lastGhostMapPublishedAt = now

        publish {
            self.ghostMapUserLatitude =
                userLocation.coordinate.latitude
            self.ghostMapUserLongitude =
                userLocation.coordinate.longitude
            self.ghostMapLatitude =
                ghostLocation.coordinate.latitude
            self.ghostMapLongitude =
                ghostLocation.coordinate.longitude
            self.ghostMapUpdatedAt = now
            self.ghostMapRevision &+= 1
        }
    }

    private func interpolatedPlannedRouteLocation(
        atGeometryMeters target:
            Double
    ) -> CLLocation? {
        guard plannedRouteLocations.count >= 2,
              plannedRouteCumulativeMeters.count ==
                plannedRouteLocations.count
        else {
            return nil
        }

        let clamped =
            min(
                max(
                    target,
                    0
                ),
                plannedRouteGeometryMeters
            )

        guard let upperIndex =
                plannedRouteCumulativeMeters
                    .firstIndex(
                        where: {
                            $0 >= clamped
                        }
                    )
        else {
            return plannedRouteLocations.last
        }

        if upperIndex == 0 {
            return plannedRouteLocations[0]
        }

        let lowerIndex =
            upperIndex - 1
        let lowerDistance =
            plannedRouteCumulativeMeters[
                lowerIndex
            ]
        let upperDistance =
            plannedRouteCumulativeMeters[
                upperIndex
            ]
        let span =
            max(
                upperDistance -
                lowerDistance,
                0.001
            )
        let fraction =
            min(
                max(
                    (
                        clamped -
                        lowerDistance
                    ) / span,
                    0
                ),
                1
            )

        let lower =
            plannedRouteLocations[
                lowerIndex
            ].coordinate
        let upper =
            plannedRouteLocations[
                upperIndex
            ].coordinate

        return CLLocation(
            latitude:
                lower.latitude +
                (
                    upper.latitude -
                    lower.latitude
                ) *
                fraction,
            longitude:
                lower.longitude +
                (
                    upper.longitude -
                    lower.longitude
                ) *
                fraction
        )
    }

    private var ghostRouteElapsedSeconds: TimeInterval {
        max(elapsedTime - (ghostMainStartElapsedTime ?? 0), 0)
    }

    private func evaluateGhostRaceCoach(
        configuration:
            WatchGhostRaceAudioConfiguration?,
        userDistance: Double,
        distanceDelta: Double,
        timeDelta: TimeInterval?
    ) {
        guard state == .running,
              let configuration,
              configuration.enabled
        else {
            return
        }

        _ = ghostOvertakeTracker.observe(
            signedGapMeters: distanceDelta,
            elapsedSeconds: ghostRouteElapsedSeconds
        )
        // Keep the last communicated leader until a stable reversal is
        // eligible for delivery. A cooldown must defer, not lose, the event.
        if lastGhostLeadSign == 0 {
            lastGhostLeadSign = ghostOvertakeTracker.confirmedSign
        }

        var periodicAnnouncement = false

        if let interval =
                configuration.distanceIntervalMeters,
           interval > 0,
           let next =
                nextGhostDistanceAnnouncementMeters,
           userDistance >= next {
            periodicAnnouncement = true

            var updatedNext = next
            repeat {
                updatedNext += interval
            } while userDistance >= updatedNext

            nextGhostDistanceAnnouncementMeters =
                updatedNext
        }

        if let interval =
                configuration.timeIntervalSeconds,
           interval > 0,
           let next =
                nextGhostTimeAnnouncementSeconds,
           ghostRouteElapsedSeconds >= next {
            periodicAnnouncement = true

            var updatedNext = next
            repeat {
                updatedNext += interval
            } while ghostRouteElapsedSeconds >= updatedNext

            nextGhostTimeAnnouncementSeconds =
                updatedNext
        }

        var finalPhaseRemainingMeters:
            Double?

        if configuration
                .shouldAnnounceFinalPhase,
           !ghostFinalPhaseAnnounced {
            let totalDistance =
                ghostRaceConfiguration?
                    .routeDistanceMeters ??
                plannedRoute.map {
                    max(
                        $0.distanceKilometers *
                            1_000,
                        0
                    )
                }

            if let totalDistance,
               totalDistance > 0 {
                let remaining =
                    max(
                        totalDistance -
                            userDistance,
                        0
                    )

                if remaining > 0 &&
                    remaining <=
                        configuration
                            .resolvedFinalPhaseStartMeters {
                    ghostFinalPhaseAnnounced =
                        true
                    finalPhaseRemainingMeters =
                        remaining
                }
            }
        }

        if periodicAnnouncement ||
            finalPhaseRemainingMeters != nil {
            announceGhostRaceLead(
                distanceDelta:
                    distanceDelta,
                timeDelta:
                    timeDelta,
                delivery:
                    configuration
                        .resolvedPeriodicDelivery,
                priority:
                    .ghostPeriodic,
                configuration:
                    configuration,
                finalPhaseRemainingMeters:
                    finalPhaseRemainingMeters
            )
            lastGhostAnnouncedLeadMeters =
                distanceDelta
            // Periodic kilometre/time status must not consume the cooldown
            // for a real overtake or meaningful race event.
            if ghostOvertakeTracker.confirmedSign == ghostLeadSign(distanceDelta) {
                lastGhostLeadSign = ghostOvertakeTracker.confirmedSign
            }
            return
        }

        guard (
            configuration
                .announceLeadChanges ||
            configuration
                .shouldAnnounceOvertakes
        ),
              elapsedTime >= 20
        else {
            return
        }

        let currentSign =
            ghostLeadSign(
                distanceDelta
            )
        let signChanged =
            ghostOvertakeTracker.confirmedSign == currentSign &&
            currentSign != 0 &&
            lastGhostLeadSign != 0 &&
            currentSign !=
                lastGhostLeadSign &&
            abs(distanceDelta) >=
                configuration
                    .resolvedLeadFlipThresholdMeters

        let previousLead =
            lastGhostAnnouncedLeadMeters
        let absoluteLeadChange =
            previousLead.map {
                abs(
                    distanceDelta - $0
                )
            } ?? 0
        let movedEnough =
            configuration
                .announceLeadChanges &&
            absoluteLeadChange >=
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
                absoluteLeadChange >=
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
            if lastGhostAnnouncedLeadMeters == nil {
                lastGhostAnnouncedLeadMeters =
                    distanceDelta
            }
            return
        }

        announceGhostRaceLead(
            distanceDelta:
                distanceDelta,
            timeDelta:
                timeDelta,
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
            configuration:
                configuration,
            finalPhaseRemainingMeters:
                nil
        )

        lastGhostAnnouncedLeadMeters =
            distanceDelta
        lastGhostLeadAlertAt = Date()
        if ghostOvertakeTracker.confirmedSign == currentSign {
            lastGhostLeadSign = currentSign
        }
    }

    private func announceGhostRaceLead(
        distanceDelta: Double,
        timeDelta: TimeInterval?,
        delivery: WatchAlertDelivery,
        priority: ATHLTHGuidancePriority,
        configuration:
            WatchGhostRaceAudioConfiguration,
        finalPhaseRemainingMeters:
            Double?
    ) {
        let meters =
            abs(distanceDelta)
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
            currentGhostOpponentName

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

        // Explain the target instead of merely reading the gap. Only
        // a fixed Replay/Target Ghost has a meaningful target finish clock.
        // Live competitors can change pace and must not receive this cue.
        if let finalPhaseRemainingMeters,
           distanceDelta < -8,
           let fixedGhost = ghostRaceConfiguration,
           let targetPace = ATHLTHGhostFinishPaceCoach.requiredSecondsPerKilometre(
                remainingMeters: finalPhaseRemainingMeters,
                elapsedSeconds: ghostRouteElapsedSeconds,
                ghostFinishSeconds: fixedGhost.referenceDuration
           ) {
            let formatted = ATHLTHGhostFinishPaceCoach.minuteSecondText(targetPace)
            englishParts.append(
                "To catch the Ghost, aim for about \(formatted) per kilometre."
            )
            norwegianParts.append(
                "For å ta igjen Ghosten, sikt mot omtrent \(formatted) per kilometer."
            )
        }

        if meters < 8 {
            if let opponent {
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
            if let opponent {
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
            if let opponent {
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

        deliverWorkoutAlert(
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
                    : .notification,
            priority: priority
        )
    }

    private var currentGhostOpponentName:
        String? {
        let fixed =
            ghostRaceConfiguration?
                .opponentName?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        if let fixed,
           !fixed.isEmpty {
            return fixed
        }

        let live =
            liveSurfaceContext
                .liveGhost?
                .opponentName?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        if let live,
           !live.isEmpty {
            return live
        }

        return nil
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

    private func announceLiveGhostConnectionChangeIfNeeded(
        previous: String?,
        current: String?,
        opponentName: String,
        configuration:
            WatchGhostRaceAudioConfiguration?
    ) {
        let normalizedCurrent =
            current?.uppercased()
        let normalizedPrevious =
            previous?.uppercased()

        lastLiveGhostConnectionText =
            normalizedCurrent

        guard isActive,
              kind == .running,
              let configuration,
              configuration.enabled,
              configuration
                .shouldAnnounceLiveConnectionChanges,
              let normalizedPrevious,
              let normalizedCurrent,
              normalizedPrevious !=
                normalizedCurrent
        else {
            return
        }

        let trimmedName =
            opponentName.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        let name =
            trimmedName.isEmpty
                ? ATHLTHLocalization.choose(
                    english: "your opponent",
                    norwegian: "motstanderen"
                )
                : trimmedName

        if normalizedCurrent == "LIVE",
           normalizedPrevious != "LIVE" {
            deliverWorkoutAlert(
                english:
                    "\(name) is live again.",
                norwegian:
                    "\(name) er live igjen.",
                delivery:
                    configuration
                        .resolvedImportantLeadChangeDelivery,
                haptic: .success,
                priority: .ghostImportant
            )
        } else if normalizedPrevious == "LIVE",
                  normalizedCurrent != "LIVE" {
            deliverWorkoutAlert(
                english:
                    "Live connection to \(name) is interrupted.",
                norwegian:
                    "Live-tilkoblingen til \(name) er avbrutt.",
                delivery:
                    configuration
                        .resolvedImportantLeadChangeDelivery,
                haptic: .notification,
                priority: .ghostImportant
            )
        }
    }

    private func ghostLeadSign(
        _ distanceDelta: Double
    ) -> Int {
        if abs(distanceDelta) < 8 {
            return 0
        }

        return distanceDelta > 0 ? 1 : -1
    }

    private func evaluateUpcomingRouteTurn(
        location: CLLocation,
        nearestIndex: Int,
        deviationMeters: Double,
        progressMeters: Double
    ) {
        guard isActive, state == .running,
              routeAlertConfiguration.enabled,
              routeAlertConfiguration.shouldAnnounceUpcomingTurns,
              location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= 25,
              abs(location.timestamp.timeIntervalSinceNow) <= 10,
              deviationMeters <= routeAlertConfiguration.deviationMeters,
              let cue = ATHLTHRouteNavigationCue.nextTurn(
                  route: plannedRouteLocations.map(\.coordinate),
                  nearestIndex: nearestIndex,
                   cumulativeMeters: plannedRouteCumulativeMeters,
                   progressMeters: progressMeters
              ),
              let turnIndex = cue.pointIndex,
              routeAlertConfiguration.shouldAnnounceTurn(
                  distanceMeters: cue.distanceMeters
              ),
              turnIndex > (lastSpokenRouteTurnIndex ?? -1)
        else { return }
        lastSpokenRouteTurnIndex = turnIndex

        let distance = spokenDistance(cue.distanceMeters)
        let isRight = cue.direction == .right
        deliverWorkoutAlert(
            english: "In \(distance), the route bends \(isRight ? "right" : "left").",
            norwegian: "Om \(distance) svinger ruten mot \(isRight ? "høyre" : "venstre").",
            delivery: routeAlertConfiguration.delivery,
            haptic: .notification,
            priority: .routeCritical
        )
    }

    private func evaluateRouteAlert(
        deviationMeters: Double,
        horizontalAccuracy: Double,
        locationAge: TimeInterval
    ) {
        let configuration = routeAlertConfiguration
        guard configuration.enabled,
              deviationMeters.isFinite, deviationMeters >= 0,
              horizontalAccuracy.isFinite,
              (0...25).contains(horizontalAccuracy),
              (0...10).contains(locationAge)
        else {
            offRouteStartedAt = nil
            routeOnTrackSamples = 0
            return
        }

        let now = Date()
        // Interpret deviation conservatively while the GPS position
        // has its own horizontal uncertainty.
        let isOffRoute = max(deviationMeters - horizontalAccuracy, 0) >
            configuration.deviationMeters

        if !isOffRoute {
            routeOnTrackSamples += 1
            if routeOnTrackSamples >= 2 { routeAlertArmed = true }
        } else {
            routeOnTrackSamples = 0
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
                    deliverWorkoutAlert(
                        english: "Back on route",
                        norwegian: "Tilbake på ruten",
                        delivery:
                            configuration.delivery,
                        haptic: .success,
                        priority:
                            .routeCritical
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

        let recovery = routeNavigationCue
        let englishRecovery = recovery?.text(norwegian: false) ??
            "Move toward the highlighted route."
        let norwegianRecovery = recovery?.text(norwegian: true) ??
            "Gå mot den markerte ruten."
        deliverWorkoutAlert(
            english: "Off route by \(spokenDistance(deviationMeters)). " + englishRecovery,
            norwegian: "Du er \(spokenDistance(deviationMeters)) utenfor ruten. " +
                norwegianRecovery,
            delivery:
                configuration.delivery,
            haptic: .directionDown,
            priority:
                .routeCritical
        )
    }

    /// Speak the actually MEASURED zone during a free run, never the
    /// prescribed zone. Explicit planned-zone alerts take priority and
    /// already provide stronger in/out-of-range guidance.
    private func evaluateMeasuredHeartRateZoneCoach() {
        guard state == .running,
              kind == .running || kind == .walking,
              audioCoachConfiguration.enabled,
              (audioCoachConfiguration.smartPrompts?.announceCurrentHeartRateZone ??
                  audioCoachConfiguration.announceHeartRate),
              !coachSpeechPaused,
              hasFreshHeartRate
        else {
            measuredCoachZoneCandidate = nil
            measuredCoachZoneStartedAt = nil
            return
        }
        // A deliberately chosen Coach maximum takes precedence for the
        // measured-zone announcement. Structured target-zone boundaries
        // continue to use their own configured training-plan maximum.
        let resolvedMaximumBPM =
            audioCoachConfiguration.smartPrompts?.maximumHeartRateBPM ??
            structuredRunningWorkout?.heartRateZoneMaximumBPM
        let target = ATHLTHHeartRateZoneCoachTarget.configuration(
            configured: targetAlertConfiguration,
            stepZone: (awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRateZone) ??
                audioCoachConfiguration.smartPrompts?.preferredHeartRateZone,
            maximumBPM: structuredRunningWorkout?.heartRateZoneMaximumBPM ??
                resolvedMaximumBPM,
            stepPercentMin: awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRatePercentMin,
            stepPercentMax: awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRatePercentMax,
            suppressHeartRateForUnzonedStep:
                structuredRunningWorkout != nil &&
                currentStructuredRunningStep?.targetHeartRateZone == nil &&
                (currentStructuredRunningStep?.targetHeartRatePercentMin == nil ||
                 currentStructuredRunningStep?.targetHeartRatePercentMax == nil)
        )
        let explicitPeriodicZone = audioCoachConfiguration.smartPrompts?
            .measuredZoneAnnouncementIntervalSeconds != nil
        guard (target?.heartRateEnabled != true || explicitPeriodicZone),
              let zone = ATHLTHLiveZonePolicy.measuredZone(
                  bpm: heartRate, maximumBPM: resolvedMaximumBPM,
                  appleZones: effectiveAppleLiveHeartRateZones
              )
        else {
            measuredCoachZoneCandidate = nil
            measuredCoachZoneStartedAt = nil
            return
        }

        let now = Date()
        if measuredCoachZoneCandidate != zone {
            measuredCoachZoneCandidate = zone
            measuredCoachZoneStartedAt = now
            return
        }
        guard now.timeIntervalSince(measuredCoachZoneStartedAt ?? now) >= 15,
              measuredCoachLastZoneAnnouncementAt.map({
                  now.timeIntervalSince($0) >=
                      (audioCoachConfiguration.smartPrompts?
                        .resolvedMeasuredZoneInterval ?? 180)
              }) ?? true
        else { return }

        measuredCoachLastZoneAnnouncementAt = now
        speak(
            coachPhrase(
                english: "Current heart-rate zone: Z\(zone).",
                norwegian: "Nåværende pulssone: S\(zone)."
            ),
            priority: .targetCritical,
            forceLocal: true,
            rememberForReplay: false
        )
    }

    private func evaluateWorkoutTargetAlerts() {
        let configuration = ATHLTHHeartRateZoneCoachTarget.configuration(
            configured: targetAlertConfiguration,
            stepZone: (awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRateZone) ??
                audioCoachConfiguration.smartPrompts?.preferredHeartRateZone,
            maximumBPM: structuredRunningWorkout?.heartRateZoneMaximumBPM ??
                audioCoachConfiguration.smartPrompts?.maximumHeartRateBPM,
            stepPercentMin: awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRatePercentMin,
            stepPercentMax: awaitingMainStart ? nil :
                currentStructuredRunningStep?.targetHeartRatePercentMax,
            suppressHeartRateForUnzonedStep:
                structuredRunningWorkout != nil &&
                currentStructuredRunningStep?.targetHeartRateZone == nil &&
                (currentStructuredRunningStep?.targetHeartRatePercentMin == nil ||
                 currentStructuredRunningStep?.targetHeartRatePercentMax == nil)
        )
        guard state == .running,
              !awaitingMainStart,
              kind == .running || kind == .walking,
              let configuration
        else {
            publish {
                self.liveTargetStatus = nil
            }
            targetViolationStartedAt = nil
            targetWasOutside = false
            targetZoneSettledAt = nil
            lastPositiveZoneID = nil
            return
        }

        var violation:
            (
                english: String,
                norwegian: String
            )?
        var hasEvaluableTarget = false
        var hasHeartRateViolation = false

        let missingHeartRateSample =
            configuration.heartRateEnabled &&
            configuration.heartRateMinimumBPM != nil &&
            configuration.heartRateMaximumBPM != nil &&
            !ATHLTHCoachSensorFreshness.validHeartRate(
                heartRate,
                sampledAt: coachHeartRateSampleAt
            )
        let stepPaceTarget = currentStructuredRunningStep
        let missingPaceSample =
            configuration.paceAlertsEnabled &&
            (stepPaceTarget?.targetPaceMinSecondsPerKilometer != nil ||
             stepPaceTarget?.targetPaceMaxSecondsPerKilometer != nil) &&
            !ATHLTHCoachSensorFreshness.validPace(
                currentPaceSecondsPerKilometer,
                sampledAt: coachPaceSampleAt
            )

        if configuration.heartRateEnabled,
           ATHLTHCoachSensorFreshness.validHeartRate(
               heartRate,
               sampledAt: coachHeartRateSampleAt
           ),
           let minimum =
                configuration
                    .heartRateMinimumBPM,
           let maximum =
                configuration
                    .heartRateMaximumBPM {
            hasEvaluableTarget = true

            if heartRate < minimum {
                hasHeartRateViolation = true
                violation = ATHLTHHeartRateZoneCoachTarget.alertPhrase(
                    zone: configuration.heartRateZone,
                    below: true
                )
            } else if heartRate > maximum {
                hasHeartRateViolation = true
                violation = ATHLTHHeartRateZoneCoachTarget.alertPhrase(
                    zone: configuration.heartRateZone,
                    below: false
                )
            }
        }

        if violation == nil,
           configuration.paceAlertsEnabled,
           ATHLTHCoachSensorFreshness.validPace(
               currentPaceSecondsPerKilometer,
               sampledAt: coachPaceSampleAt
           ),
           let pace =
                currentPaceSecondsPerKilometer,
           let step =
                currentStructuredRunningStep {
            let first =
                step
                    .targetPaceMinSecondsPerKilometer
            let second =
                step
                    .targetPaceMaxSecondsPerKilometer

            if first != nil || second != nil {
                hasEvaluableTarget = true

                let low =
                    min(
                        first ?? second ?? pace,
                        second ?? first ?? pace
                    ) -
                    configuration
                        .paceToleranceSecondsPerKilometer
                let high =
                    max(
                        first ?? second ?? pace,
                        second ?? first ?? pace
                    ) +
                    configuration
                        .paceToleranceSecondsPerKilometer

                if pace < low {
                    violation = (
                        english:
                            "Pace faster than target",
                        norwegian:
                            "Tempoet er raskere enn målet"
                    )
                } else if pace > high {
                    violation = (
                        english:
                            "Pace slower than target",
                        norwegian:
                            "Tempoet er saktere enn målet"
                    )
                }
            }
        }

        // HR-zone confirmation has its OWN status even when pace is
        // outside its target. A slow interval cannot prevent the athlete
        // from hearing that their measured pulse is back in the right zone.
        let heartRateOnTarget: Bool = {
            guard configuration.heartRateEnabled,
                  ATHLTHCoachSensorFreshness.validHeartRate(
                      heartRate, sampledAt: coachHeartRateSampleAt
                  ),
                  let lower = configuration.heartRateMinimumBPM,
                  let upper = configuration.heartRateMaximumBPM
            else { return false }
            return heartRate >= lower && heartRate <= upper
        }()
        if heartRateOnTarget,
           let zone = configuration.heartRateZone,
           (1...5).contains(zone) {
            let now = Date()
            if lastPositiveZoneID != zone || targetZoneSettledAt == nil {
                targetZoneSettledAt = now
                lastPositiveZoneID = zone
                // A new planned interval needs its own positive confirmation.
                lastPositiveZoneAnnouncementAt = nil
            }
            if now.timeIntervalSince(targetZoneSettledAt ?? now) >= 12,
               (lastPositiveZoneAnnouncementAt.map {
                    now.timeIntervalSince($0) >= 300
                } ?? true),
               audioCoachConfiguration.enabled,
               audioCoachConfiguration.smartPrompts?.confirmWhenBackInZone != false,
               !coachSpeechPaused,
               !targetWasOutside {
                let confirmation =
                    ATHLTHHeartRateZoneCoachTarget.onTargetPhrase(zone: zone)
                lastPositiveZoneAnnouncementAt = now
                deliverWorkoutAlert(
                    english: confirmation.english,
                    norwegian: confirmation.norwegian,
                    delivery: audioCoachConfiguration.smartPrompts?
                        .targetZoneVoiceAlertsEnabled == false
                            ? .haptic : ATHLTHHeartRateZoneCoachTarget.spokenDelivery(
                                configuration.delivery, coachEnabled: true
                            ),
                    haptic: .success,
                    priority: .targetCritical
                )
            }
        } else {
            targetZoneSettledAt = nil
            lastPositiveZoneID = nil
        }

        guard hasEvaluableTarget else {
            publish {
                self.liveTargetStatus = nil
            }
            targetViolationStartedAt = nil
            targetWasOutside = false
            targetZoneSettledAt = nil
            lastPositiveZoneID = nil
            return
        }

        // A different sensor being on target does not prove a stale
        // HR/pace signal has recovered. Avoid a false "back in target".
        if violation == nil,
           missingHeartRateSample || missingPaceSample {
            publish { self.liveTargetStatus = nil }
            targetViolationStartedAt = nil
            targetWasOutside = false
            targetZoneSettledAt = nil
            lastPositiveZoneID = nil
            return
        }

        guard let violation else {
            publish {
                self.liveTargetStatus = configuration.heartRateEnabled
                    ? ATHLTHLocalization.choose(english: "Zone Z\(configuration.heartRateZone ?? 0) · on target", norwegian: "Sone S\(configuration.heartRateZone ?? 0) · på mål")
                    : ATHLTHLocalization.choose(english: "On target", norwegian: "På mål")
            }
            targetViolationStartedAt = nil

            if targetWasOutside {
                targetWasOutside = false
                // Recovery already acknowledges the target. Avoid another
                // positive announcement immediately after it.
                lastPositiveZoneAnnouncementAt = Date()

                if configuration.announceBackInTarget &&
                   audioCoachConfiguration.smartPrompts?.confirmWhenBackInZone != false {
                    let recovery = ATHLTHHeartRateZoneCoachTarget
                        .backInTargetPhrase(
                            zone: configuration.heartRateEnabled
                                ? configuration.heartRateZone : nil
                        )
                    deliverWorkoutAlert(
                        english: recovery.english,
                        norwegian: recovery.norwegian,
                        delivery: ATHLTHHeartRateZoneCoachTarget.spokenDelivery(
                            configuration.delivery,
                            coachEnabled: audioCoachConfiguration.enabled &&
                                configuration.heartRateEnabled &&
                                (audioCoachConfiguration.smartPrompts?
                                    .targetZoneVoiceAlertsEnabled != false)
                        ),
                        haptic: .success,
                        priority: .targetCritical
                    )
                }
            }
            return
        }

        // An off-target sample breaks the in-zone confirmation streak.
        targetZoneSettledAt = nil
        publish {
            self.liveTargetStatus =
                violation.english
        }

        let now = Date()

        if targetViolationStartedAt == nil {
            targetViolationStartedAt = now
        }

        // Only HR-zone speech uses these athlete-selected tolerances.
        // Pace-target warnings retain their existing independent thresholds.
        let stableOffTargetSeconds = hasHeartRateViolation
            ? (audioCoachConfiguration.smartPrompts?.resolvedTargetZoneGrace ??
               configuration.graceSeconds)
            : configuration.graceSeconds
        let repeatAfterSeconds = hasHeartRateViolation
            ? (audioCoachConfiguration.smartPrompts?.resolvedTargetZoneRepeat ??
               configuration.repeatSeconds)
            : configuration.repeatSeconds
        guard now.timeIntervalSince(
            targetViolationStartedAt ?? now
        ) >= stableOffTargetSeconds
        else {
            return
        }

        if let lastTargetAlertAt,
           now.timeIntervalSince(
                lastTargetAlertAt
           ) < repeatAfterSeconds {
            return
        }

        targetWasOutside = true
        lastTargetAlertAt = now

        deliverWorkoutAlert(
            english: violation.english,
            norwegian: violation.norwegian,
            delivery: audioCoachConfiguration.smartPrompts?
                .targetZoneVoiceAlertsEnabled == false && configuration.heartRateEnabled
                    ? .haptic : ATHLTHHeartRateZoneCoachTarget.spokenDelivery(
                        configuration.delivery,
                        coachEnabled: audioCoachConfiguration.enabled &&
                            configuration.heartRateEnabled
                    ),
            haptic: .notification,
            priority: .targetCritical
        )
    }

    private func deliverWorkoutAlert(
        english: String,
        norwegian: String,
        delivery: WatchAlertDelivery,
        haptic: WKHapticType,
        priority: ATHLTHGuidancePriority
    ) {
        let channels = ATHLTHCoachAlertChannels.resolve(
            delivery: delivery,
            voiceEnabled: liveSurfaceConfiguration.audioAlertsEnabled,
            hapticsEnabled: liveSurfaceConfiguration.hapticsEnabled,
            hapticPermittedByPriority:
                guidancePriorityGate.allowsHaptic(for: priority)
        )
        if channels.haptic {
            WKInterfaceDevice.current().play(haptic)
        }

        if channels.voice {
            speak(
                coachPhrase(
                    english: english,
                    norwegian: norwegian
                ),
                priority: priority
            )
        }
    }

    private func spokenDistance(
        _ meters: Double
    ) -> String {
        if meters >= 1_000 {
            return String(
                format: "%.1f %@",
                meters / 1_000,
                coachPhrase(
                    english: "kilometers",
                    norwegian: "kilometer"
                )
            )
        }

        return "\(Int(meters.rounded())) " +
            coachPhrase(
                english: "meters",
                norwegian: "meter"
            )
    }


    private func spokenDuration(
        _ duration: TimeInterval
    ) -> String {
        let totalSeconds = max(
            Int(duration.rounded()),
            0
        )
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60

        var parts: [String] = []

        if hours > 0 {
            parts.append(
                "\(hours) " +
                coachPhrase(
                    english: hours == 1 ? "hour" : "hours",
                    norwegian: hours == 1 ? "time" : "timer"
                )
            )
        }

        if minutes > 0 {
            parts.append(
                "\(minutes) " +
                coachPhrase(
                    english:
                        minutes == 1
                            ? "minute"
                            : "minutes",
                    norwegian:
                        minutes == 1
                            ? "minutt"
                            : "minutter"
                )
            )
        }

        if hours == 0,
           seconds > 0 {
            parts.append(
                "\(seconds) " +
                coachPhrase(
                    english:
                        seconds == 1
                            ? "second"
                            : "seconds",
                    norwegian:
                        seconds == 1
                            ? "sekund"
                            : "sekunder"
                )
            )
        }

        return parts.isEmpty
            ? "0 " +
                coachPhrase(
                    english: "seconds",
                    norwegian: "sekunder"
                )
            : parts.joined(separator: " ")
    }

    private func spokenPace(
        _ secondsPerKilometer: TimeInterval
    ) -> String {
        let totalSeconds = max(
            Int(secondsPerKilometer.rounded()),
            0
        )
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60

        let value: String

        if seconds == 0 {
            value =
                "\(minutes) " +
                coachPhrase(
                    english: "minutes",
                    norwegian: "minutter"
                )
        } else {
            value =
                "\(minutes) " +
                coachPhrase(
                    english: "minutes",
                    norwegian: "minutter"
                ) +
                " \(seconds) " +
                coachPhrase(
                    english: "seconds",
                    norwegian: "sekunder"
                )
        }

        return value + " " +
            coachPhrase(
                english: "per kilometer",
                norwegian: "per kilometer"
            )
    }

    private func coachPhrase(
        english: String,
        norwegian: String
    ) -> String {
        switch audioCoachConfiguration.language {
        case .norwegian:
            return norwegian
        case .system:
            let languageCode =
                Locale.autoupdatingCurrent.language.languageCode?
                    .identifier
            return languageCode == "nb" ||
                languageCode == "nn" ||
                languageCode == "no"
                ? norwegian
                : english
        case .english:
            return english
        }
    }


    /// Cancel routine announcements and replace stale numbers rather than
    /// queuing them. Always prefer the local synthesized voice for one-second
    /// deadlines; remote services cannot promise this cadence.
    /// Reuse the normal voice, route and priority pipeline. The number is
    /// disposable: a delayed Bluetooth activation must never play it later.
    func speakMotionCountdown(_ number: Int, identity: UUID, deadline: Date) {
        guard state == .running, audioCoachConfiguration.enabled, !coachSpeechPaused else { return }
        let before = audioCoachActivationGeneration
        speakCriticalCountdown(number, deadline: deadline, identity: "motion:" + identity.uuidString,
                               captureOnWatch: true)
        if before != audioCoachActivationGeneration { motionCueGeneration = audioCoachActivationGeneration }
    }

    func speakMotionReps(_ count: Int) {
        guard state == .running, audioCoachConfiguration.enabled, !coachSpeechPaused,
              !speechSynthesizer.isSpeaking, audioCoachActivationTask == nil else { return }
        let before = audioCoachActivationGeneration
        speak(coachPhrase(english: "\(count) reps", norwegian: "\(count) repetisjoner"),
              priority: .routineCoach, forceLocal: true, rememberForReplay: false,
              deadline: Date().addingTimeInterval(1.5))
        if before != audioCoachActivationGeneration { motionCueGeneration = audioCoachActivationGeneration }
    }

    func speakMotionReview(_ count: Int) {
        guard state == .running, audioCoachConfiguration.enabled, !coachSpeechPaused,
              !speechSynthesizer.isSpeaking, audioCoachActivationTask == nil else { return }
        let before = audioCoachActivationGeneration
        speak(coachPhrase(english: "\(count) reps. Confirm set.",
                          norwegian: "\(count) repetisjoner. Bekreft sett."),
              priority: .routineCoach, forceLocal: true, rememberForReplay: false,
              deadline: Date().addingTimeInterval(1.5))
        if before != audioCoachActivationGeneration { motionCueGeneration = audioCoachActivationGeneration }
    }

    var motionHeadOwnerID: UUID? {
        guard let owner = workoutOwnerID, owner == WatchRouteStore.shared.companionAccountID else { return nil }
        return owner
    }

    func speakMotionHeadQuestion(_ count: Int, mayResume: Bool) -> UUID? {
        guard state == .running, audioCoachConfiguration.enabled, !coachSpeechPaused,
              !speechSynthesizer.isSpeaking, audioCoachActivationTask == nil else { return nil }
        let before = audioCoachActivationGeneration
        speak(coachPhrase(
            english: mayResume ? "\(count) reps. Nod if correct, shake to continue." : "\(count) reps. Nod if correct.",
            norwegian: mayResume ? "\(count) repetisjoner. Nikk hvis riktig, rist for å fortsette." : "\(count) repetisjoner. Nikk hvis riktig."),
            priority: .routineCoach, forceLocal: true, rememberForReplay: false,
            deadline: Date().addingTimeInterval(2))
        guard before != audioCoachActivationGeneration else { return nil }
        let id = UUID()
        motionCueGeneration = audioCoachActivationGeneration
        motionHeadQuestion = (id, audioCoachActivationGeneration, nil, false)
        return id
    }

    func speakCoachQuestion(_ text: String) -> UUID? {
        guard state == .running, audioCoachConfiguration.enabled, !coachSpeechPaused,
              !speechSynthesizer.isSpeaking, audioCoachActivationTask == nil else { return nil }
        let before = audioCoachActivationGeneration
        speak(text, priority: .routineCoach, forceLocal: true, rememberForReplay: false,
              deadline: Date().addingTimeInterval(2))
        guard before != audioCoachActivationGeneration else { return nil }
        let id = UUID()
        motionCueGeneration = audioCoachActivationGeneration
        motionHeadQuestion = (id, audioCoachActivationGeneration, nil, false)
        return id
    }

    /// Questions answered with AirPods on the Watch. Needs the Watch's own
    /// head-gesture switch and calibration.
    private func askStrengthCoachQuestions(_ moment: ATHLTHCoachQuestion.Moment, restEndsAt: Date? = nil) {
        // Waking the screen schedules the same rest again. That must not cut
        // off a question that is waiting for an answer.
        let momentKey = "\(strengthSession?.workoutID.uuidString ?? ""):\(moment.rawValue):\(strengthSession?.completedSets ?? 0):\(restEndsAt?.timeIntervalSince1970 ?? 0)"
        guard momentKey != coachQuestionMoment else { return }
        coachQuestionMoment = momentKey
        coachQuestionTask?.cancel()
        coachQuestionTask = nil
        guard audioCoachConfiguration.enabled, WatchHeadGestureSampler.isOn(owner: motionHeadOwnerID),
              let snapshot = strengthSession else { return }
        let all = motionQuestions(for: .strength)
        let moments: [ATHLTHCoachQuestion.Moment] = moment == .restStart ? [.restStart, .restHalfway] : [moment]
        guard all.contains(where: { moments.contains($0.moment) }) else { return }
        let halfway = restEndsAt.map { Date().addingTimeInterval($0.timeIntervalSinceNow / 2) }
        let hold = UUID()
        coachQuestionHold = hold
        coachQuestionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.coachQuestionHold == hold { self.coachQuestionHold = nil } }
            @MainActor func valid() -> Bool {
                guard !Task.isCancelled, !self.coachSpeechPaused,
                      let current = self.strengthSession,
                      current.workoutID == snapshot.workoutID,
                      current.completedSets == snapshot.completedSets,
                      current.exerciseIndex == snapshot.exerciseIndex else { return false }
                return restEndsAt == nil || current.restEndsAt == restEndsAt
            }
            for stage in moments {
                if stage == .restHalfway, all.contains(where: { $0.moment == .restHalfway }) {
                    let delay = halfway?.timeIntervalSinceNow ?? 0
                    if delay > 0 {
                        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                    }
                }
                for question in all where question.moment == stage {
                    let key = "\(snapshot.workoutID):\(question.id):\(snapshot.completedSets):\(snapshot.exerciseIndex)"
                    guard !self.askedCoachQuestions.contains(key), valid(), await self.canAskAboutMusic(question),
                          let owner = self.motionHeadOwnerID,
                          let route = WatchHeadGestureSampler.routeUID,
                          let calibration = WatchHeadGestureSampler.calibration(owner: owner, route: route)
                    else { continue }
                    let text = question.spokenText(reps: snapshot.draftReps)
                    // Wait for the current announcement to finish first.
                    var prompt: UUID?
                    for _ in 0..<200 where prompt == nil && valid() {
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                        prompt = self.speakCoachQuestion(text)
                    }
                    guard let prompt else { continue }
                    self.askedCoachQuestions.insert(key)
                    for _ in 0..<120 where valid() && !self.motionHeadQuestionFinished(prompt) {
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    }
                    let gesture = await WatchHeadGestureSampler.listen(window: calibration.responseWindow()) {
                        valid() && self.motionHeadQuestionFinished(prompt)
                    }
                    self.cancelMotionHeadQuestion(prompt)
                    guard let gesture, valid() else { continue }
                    WKInterfaceDevice.current().play(.success)
                    // "No" to "ready?" keeps the pause until the athlete taps.
                    if gesture.answer == .no, question.yes.action == .startNext,
                       let end = self.strengthSession?.restEndsAt {
                        self.strengthAutoContinueStoppedKey =
                            "\(snapshot.workoutID.uuidString):\(end.timeIntervalSince1970)"
                    }
                    self.react(to: gesture.answer == .yes ? question.yes : question.no)
                    if !valid() { return }
                }
            }
        }
    }

    private func react(to reaction: ATHLTHCoachQuestion.Reaction) {
        switch reaction.action {
        case .say:
            if let message = reaction.message, !message.isEmpty { speak(message) }
            return
        case .readStatus:
            announceCoachStatusNow()
            return
        case .startMusic:
            WatchRouteStore.shared.sendSpotifyCommand(.resume)
            return
        case .stopMusic:
            WatchRouteStore.shared.sendSpotifyCommand(.pause)
            return
        case .nextSong:
            WatchRouteStore.shared.sendSpotifyCommand(.next)
            return
        case .quiet:
            speak(coachPhrase(english: "Okay, I will be quiet.", norwegian: "Greit, da er jeg stille."),
                  priority: .structuredStep, forceLocal: true, rememberForReplay: false)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(4))
                self?.setCoachSpeechPaused(true)
            }
            return
        case .nothing, .completeSet, .startNext, .addRest, .readAllExercises, .readNextExercise:
            break
        }
        guard let snapshot = strengthSession else {
            // A short word on a run, so the athlete knows the answer was heard.
            speak(coachPhrase(english: "Okay.", norwegian: "Greit."), priority: .structuredStep,
                  forceLocal: true, rememberForReplay: false)
            return
        }
        switch reaction.action {
        case .nothing, .say, .readStatus, .startMusic, .stopMusic, .nextSong, .quiet:
            break
        case .completeSet:
            if !snapshot.isResting && !snapshot.currentExerciseComplete { completeStrengthSet() }
        case .addRest:
            if snapshot.isResting { addStrengthRest(seconds: 30) }
        case .readAllExercises:
            let names = (snapshot.exerciseQueue ?? []).sorted { $0.index < $1.index }.map(\.name)
            guard !names.isEmpty else { return }
            let list = names.joined(separator: ", ")
            speak(coachPhrase(english: "Your exercises: \(list).", norwegian: "Øvelsene dine: \(list)."))
        case .readNextExercise:
            if let phrase = upcomingStrengthExerciseCoachPhrase(snapshot) ?? strengthNextSetCoachPhrase(snapshot) {
                speak(coachPhrase(english: phrase.english, norwegian: phrase.norwegian))
            }
        case .startNext:
            if snapshot.currentExerciseComplete {
                moveToNextStrengthExercise()
            } else if snapshot.isResting {
                startNextStrengthSetAfterRest()
            } else if snapshot.targetKindRaw == "time" {
                startOrResumeTimedStrengthSet()
            } else {
                startStrengthSet()
            }
        }
    }

    /// The questions of this workout and the ones asked in every workout.
    private func motionQuestions(for activity: ATHLTHQuestionActivity) -> [ATHLTHCoachQuestion] {
        ATHLTHMotionQuestions.active(
            for: activity, workout: audioCoachConfiguration.coachQuestions,
            everyWorkout: WatchHeadGestureSampler.everyWorkoutQuestions(owner: motionHeadOwnerID) ?? [])
    }

    /// Music is controlled through the phone, and only when Spotify is there.
    private func canAskAboutMusic(_ question: ATHLTHCoachQuestion) async -> Bool {
        guard question.isAboutMusic else { return true }
        // The phone answers in a moment. Without it, nothing is offered.
        WatchRouteStore.shared.requestSpotifyPlaybackState()
        do { try await Task.sleep(for: .seconds(2)) } catch { return false }
        let spotify = WatchRouteStore.shared.spotifyPlaybackState
        return spotify.isConfigured && spotify.isConnected && question.isUseful(musicIsPlaying: spotify.isPlaying)
    }

    /// Asks one question and waits for a nod or a shake. Nil without an answer.
    private func askWithHead(_ question: ATHLTHCoachQuestion, text: String, moving: Bool,
                             valid: @MainActor () -> Bool) async -> ATHLTHMotionAnswer? {
        guard let owner = motionHeadOwnerID, let route = WatchHeadGestureSampler.routeUID,
              let calibration = WatchHeadGestureSampler.calibration(owner: owner, route: route),
              await canAskAboutMusic(question) else { return nil }
        var prompt: UUID?
        for _ in 0..<200 where prompt == nil && valid() {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return nil }
            prompt = speakCoachQuestion(text)
        }
        guard let prompt else { return nil }
        defer { cancelMotionHeadQuestion(prompt) }
        for _ in 0..<120 where valid() && !motionHeadQuestionFinished(prompt) {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return nil }
        }
        let answer: ATHLTHMotionAnswer?
        if moving {
            answer = await WatchHeadGestureSampler.listenWhileMoving(window: calibration.movingWindow()) {
                valid() && self.motionHeadQuestionFinished(prompt)
            }
        } else {
            answer = await WatchHeadGestureSampler.listen(window: calibration.responseWindow()) {
                valid() && self.motionHeadQuestionFinished(prompt)
            }?.answer
        }
        guard let answer, valid() else { return nil }
        WKInterfaceDevice.current().play(.success)
        return answer
    }

    /// Questions during a run or walk, one at a time.
    private func evaluateRunQuestions() {
        guard kind == .running || kind == .walking, state == .running, !coachSpeechPaused, !automaticPauseActive,
              let started = startedAt, WatchHeadGestureSampler.isOn(owner: motionHeadOwnerID),
              WatchHeadGestureSampler.routeUID != nil else { return }
        if runQuestionWorkout != started {
            runQuestionTask?.cancel()
            runQuestionTask = nil
            runQuestionWorkout = started
            runQuestionSchedule = ATHLTHQuestionSchedule()
            waitingRunQuestions = []
        }
        let share = usesOutdoorGPS && routeProgressPercent != nil
            ? routeProgressPercent.map { $0 / 100 }
            : structuredRunningWorkout?.finishedShare(
                distanceMeters: distanceMeters, elapsedSeconds: elapsedTime, stepIndex: structuredStepIndex)
        waitingRunQuestions.append(contentsOf: runQuestionSchedule.due(
            motionQuestions(for: .running),
            at: .init(distanceMeters: distanceMeters, elapsedSeconds: elapsedTime, fraction: share)))
        guard runQuestionTask == nil, !waitingRunQuestions.isEmpty else { return }
        runQuestionTask = Task { @MainActor [weak self] in
            while let self, self.runQuestionWorkout == started, !Task.isCancelled,
                  !self.waitingRunQuestions.isEmpty {
                let question = self.waitingRunQuestions.removeFirst()
                let answer = await self.askWithHead(question, text: question.spokenText(reps: nil), moving: true) {
                    !Task.isCancelled && self.state == .running && self.runQuestionWorkout == started &&
                        !self.coachSpeechPaused
                }
                if let answer { self.react(to: answer == .yes ? question.yes : question.no) }
            }
            guard let self, self.runQuestionWorkout == started, !Task.isCancelled else { return }
            self.runQuestionTask = nil
        }
    }

    /// Asks whether the set is done, so a nod can log it. Checked once a
    /// second together with the other deadlines of the workout.
    private func askWhenSetIsDone(now: Date) {
        guard let set = strengthSession, set.targetKindRaw == "reps", set.inputMode != .iPhone,
              set.isEmbeddedRunningInterval != true, !set.isResting, !set.currentExerciseComplete,
              set.setCount > 0, !strengthActionPending, !countingScreenIsOpen, !coachSpeechPaused,
              WatchHeadGestureSampler.isOn(owner: motionHeadOwnerID), WatchHeadGestureSampler.routeUID != nil
        else {
            // Not cancelled here: saving the set also ends up here.
            setDoneKey = nil
            return
        }
        let key = "\(set.workoutID):\(set.exerciseIndex):\(set.setIndex):\(set.setEffortStartedAt?.timeIntervalSince1970 ?? 0)"
        if key != setDoneKey {
            setDoneTask?.cancel()
            setDoneTask = nil
            setDoneKey = key
            setDoneAttempts = 0
            setDoneAskAt = (set.setEffortStartedAt ?? now).addingTimeInterval(ATHLTHSetDonePolicy.firstQuestion(
                reps: set.draftReps, bothSides: set.isUnilateral == true,
                tempoSeconds: ATHLTHRepMotionTempoTarget.seconds(set.motionRepPlanTempo),
                startedByAthlete: set.setEffortStartedAt != nil))
        }
        guard now >= setDoneAskAt, setDoneTask == nil, setDoneAttempts < ATHLTHSetDonePolicy.attempts,
              coachQuestionHold == nil, motionHeadQuestion == nil,
              let question = motionQuestions(for: .strength).first(where: { $0.moment == .setDone }) else { return }
        setDoneAttempts += 1
        setDoneTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let answer = await self.askWithHead(question, text: question.spokenText(reps: set.draftReps), moving: false) {
                !Task.isCancelled && self.state == .running && self.setDoneKey == key &&
                    !self.countingScreenIsOpen && !self.coachSpeechPaused
            }
            guard !Task.isCancelled, self.setDoneKey == key else { return }
            self.setDoneTask = nil
            self.setDoneAskAt = Date().addingTimeInterval(ATHLTHSetDonePolicy.asksAgainAfter)
            guard let answer else { return }
            let reaction = answer == .yes ? question.yes : question.no
            if reaction.action == .nothing {
                self.speak(self.coachPhrase(english: "Okay.", norwegian: "Greit."), priority: .structuredStep,
                           forceLocal: true, rememberForReplay: false)
            } else {
                self.react(to: reaction)
            }
        }
    }

    func motionHeadQuestionFinished(_ id: UUID) -> Bool {
        guard let question = motionHeadQuestion, question.id == id,
              question.generation == audioCoachActivationGeneration,
              state == .running, audioCoachConfiguration.enabled, !coachSpeechPaused,
              !speechSynthesizer.isSpeaking, audioCoachActivationTask == nil else { return false }
        return question.finished
    }

    func cancelMotionHeadQuestion(_ id: UUID? = nil) {
        guard let question = motionHeadQuestion, id == nil || question.id == id else { return }
        motionHeadQuestion = nil
        cancelMotionSpeech()
    }

    func speakMotionTempoDeviation() {
        guard state == .running, audioCoachConfiguration.enabled, !coachSpeechPaused,
              !speechSynthesizer.isSpeaking, audioCoachActivationTask == nil else { return }
        let before = audioCoachActivationGeneration
        speak(coachPhrase(english: "Check your tempo", norwegian: "Sjekk repetisjonstempoet"),
              priority: .routineCoach, forceLocal: true, rememberForReplay: false,
              deadline: Date().addingTimeInterval(1.5))
        if before != audioCoachActivationGeneration { motionCueGeneration = audioCoachActivationGeneration }
    }

    func cancelMotionSpeech() {
        if countdownNumberKey?.hasPrefix("motion:") == true {
            countdownNumberKey = nil
            countdownPriorityEndsAt = nil
        }
        guard let generation = motionCueGeneration else { return }
        motionCueGeneration = nil
        guard generation == audioCoachActivationGeneration else { return }
        // Do not touch a different cue that superseded Motion.
        guard audioCoachActivationTask != nil || pendingWatchCoachReplay?.generation == generation else { return }
        audioCoachActivationGeneration = UUID()
        audioCoachActivationTask?.cancel()
        audioCoachActivationTask = nil
        audioCoachSpeechWatchdog?.cancel()
        audioCoachSpeechWatchdog = nil
        pendingWatchCoachReplay = nil
        pendingLocalCoachEvent = nil
        speechSynthesizer.stopSpeaking(at: .immediate)
        guidancePriorityGate.voiceDidFinish()
        deactivateAudioCoachAudioSession()
    }

    /// Account-scoped, exercise-specific storage; no calibration for an
    /// unowned workout. Use the stable library ID when available.
    func motionCalibrationKey(for snapshot: WatchStrengthSessionSnapshot, profile: ATHLTHRepMotionProfile) -> String? {
        guard let owner = workoutOwnerID,
              owner == WatchRouteStore.shared.companionAccountID,
              let identity = snapshot.exerciseQueue?.first(where: { $0.index == snapshot.exerciseIndex })?.libraryExerciseID,
              ATHLTHRepMotionProfile.forLibraryExercise(identity, experimental: true) == profile else { return nil }
        let wrist = WKInterfaceDevice.current().wristLocation.rawValue
        return "athlth.watch.motion.calibration.v2.\(owner.uuidString).\(profile.rawValue).\(identity.uuidString).\(wrist)"
    }

    private func speakCriticalCountdown(
        _ number: Int,
        deadline: Date,
        identity: String,
        captureOnWatch: Bool
    ) {
        guard (1...30).contains(number), Date() < deadline,
              audioCoachConfiguration.enabled,
              !coachSpeechPaused,
              captureOnWatch || shouldSpeakLocally(priority: .structuredStep)
        else { return }
        // Route safety instructions always outrank exercise timing.
        if guidancePriorityGate.activeVoicePriority == .routeCritical { return }
        countdownPriorityEndsAt = deadline
        let key = "\(identity):\(number)"
        guard countdownNumberKey != key else { return }
        countdownNumberKey = key
        coachCueQueue.discardInstructions()
        audioCoachSpeechWatchdog?.cancel()
        audioCoachSpeechWatchdog = nil
        audioCoachActivationTask?.cancel()
        audioCoachActivationTask = nil
        audioCoachActivationGeneration = UUID()
        pendingWatchCoachReplay = nil
        pendingLocalCoachEvent = nil
        speechSynthesizer.stopSpeaking(at: .immediate)
        guidancePriorityGate.voiceDidFinish()
        // The activation task rechecks its generation before it can speak.
        speak(
            String(number), priority: .targetCritical,
            forceLocal: true, rememberForReplay: false,
            deadline: deadline
        )
    }

    private func speak(
        _ text: String,
        priority:
            ATHLTHGuidancePriority =
                .routineCoach,
        event: ATHLTHCoachEvent? = nil,
        forceLocal: Bool = false,
        rememberForReplay: Bool = true,
        deadline: Date? = nil
    ) {
        if let countdownPriorityEndsAt, Date() < countdownPriorityEndsAt,
           priority < .targetCritical {
            if deadline == nil {
                holdRoutineCoachCue(text, priority: priority, event: event, remember: rememberForReplay)
            }
            return
        }
        guard ATHLTHCoachCountdownSpeechDeadline.permitsPlayback(
                  deadline: deadline
              ),
              !text.isEmpty,
              ATHLTHCoachVoicePausePolicy.allowsSpeech(
                  coachEnabled: audioCoachConfiguration.enabled,
                  speechPaused: coachSpeechPaused,
                  priority: priority
              )
        else { return }
        if let event,
           !coachEventLedger.canDeliver(event) {
            return
        }

        guard forceLocal || shouldSpeakLocally(priority: priority) else {
            // Running/walking cues are reconstructed from mirror snapshots.
            // The Watch creates strength set/rest/exercise phrases itself;
            // forward them over the same HealthKit mirror used for voice leases.
            if kind == .strength,
               mirroringActive,
               let startedAt,
               let session = workoutSession,
               (priority == .routineCoach || priority == .structuredStep) {
                let cue = ATHLTHStrengthMirroredCoachCue(
                    id: UUID(), workoutStartedAt: startedAt,
                    sentAt: Date(), text: text, priority: priority
                )
                if cue.isValid(for: startedAt),
                   let payload = try? JSONEncoder().encode(cue) {
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.workoutSession === session,
                              self.isActive else { return }
                        guard self.iPhoneVoiceLease.isActive() else {
                            self.speak(
                                text, priority: priority, event: event,
                                forceLocal: true,
                                rememberForReplay: rememberForReplay,
                                deadline: deadline
                            )
                            return
                        }
                        do {
                            try await session.sendToRemoteWorkoutSession(data: payload)
                            // The phone says it, so this Watch must not pick it again.
                            if rememberForReplay { ATHLTHMotivationPhrases.markHeard(in: text) }
                        } catch {
                            // The original Watch retains fail-safe voice on a
                            // failed mirrored send, never a second workout.
                            guard self.workoutSession === session,
                                  self.isActive else { return }
                            self.speak(
                                text, priority: priority, event: event,
                                forceLocal: true,
                                rememberForReplay: rememberForReplay,
                                deadline: deadline
                            )
                        }
                    }
                } else {
                    // Unexpectedly long/invalid cue: do not discard coaching.
                    speak(
                        text, priority: priority, event: event,
                        forceLocal: true,
                        rememberForReplay: rememberForReplay,
                        deadline: deadline
                    )
                }
            }
            return
        }

        let audioIsBusy =
            speechSynthesizer.isSpeaking ||
            audioCoachActivationTask != nil

        let decision =
            guidancePriorityGate
                .voiceDecision(
                    for: priority,
                    isSpeaking: audioIsBusy,
                    quietPeriodSeconds:
                        audioCoachConfiguration
                            .resolvedGuidanceQuietPeriodSeconds,
                    preferred: event?.preferred ?? false
                )

        switch decision {
        case .drop:
            // The fallback queue carries neither the deadline nor the
            // local-only delivery flag. Do not replay a timed cue later.
            if deadline == nil, priority >= .ghostImportant {
                let queuedEvent = event ??
                    ATHLTHCoachEventFallback.event(for: priority)
                coachCueQueue.enqueue(
                    ATHLTHCoachQueuedCue(
                        event: queuedEvent,
                        text: text
                    )
                )
            } else if deadline == nil {
                holdRoutineCoachCue(text, priority: priority, event: event, remember: rememberForReplay)
            }
            return

        case .interruptAndDeliver:
            audioCoachSpeechWatchdog?.cancel()
            audioCoachSpeechWatchdog = nil
            audioCoachActivationTask?
                .cancel()
            audioCoachActivationTask = nil
            speechSynthesizer.stopSpeaking(
                at: .immediate
            )

        case .deliver:
            break
        }

        let spokenText = rememberForReplay
            ? (audioCoachConfiguration.speechStyle ?? .balanced).render(
                text,
                language: audioCoachConfiguration.language,
                priority: priority,
                eventKind: event?.kind
            )
            : text
        let utterance = ATHLTHCoachPreferredSystemVoice.utterance(
            spokenText, selectedIdentifier: audioCoachConfiguration.voiceIdentifier,
            language: audioCoachConfiguration.language, rate: audioCoachConfiguration.resolvedSpeechRate,
            volume: audioCoachConfiguration.resolvedSpeechVolume
        )

        let activationGeneration = UUID()
        audioCoachActivationGeneration = activationGeneration
        audioCoachActivationTask =
            Task { @MainActor [weak self] in
                guard let self else {
                    return
                }

                let activated =
                    await self
                        .activateAudioCoachAudioSession()

                guard !Task.isCancelled,
                      self.audioCoachActivationGeneration == activationGeneration
                else {
                    // Newer speech may already be activating or playing.
                    // Never release its ducking lease from a stale task.
                    if self.audioCoachActivationGeneration == activationGeneration {
                        self.audioCoachActivationTask = nil
                        self.guidancePriorityGate.voiceDidFinish()
                        if activated { self.deactivateAudioCoachAudioSession() }
                    } else if activated, self.audioCoachActivationTask == nil,
                              self.pendingWatchCoachReplay == nil, !self.speechSynthesizer.isSpeaking {
                        // A cancelled Bluetooth activation can complete after
                        // pause. Release ducking only if no replacement owns it.
                        self.deactivateAudioCoachAudioSession()
                    }
                    return
                }

                self.audioCoachActivationTask = nil

                guard activated
                else {
                    self.guidancePriorityGate
                        .voiceDidFinish()
                    return
                }

                // An audio-route activation may outlast a short interval.
                // Drop expired commentary rather than speak stale guidance.
                if let event,
                   (!event.isFresh() || (event.runningStepIndex != nil &&
                       event.runningStepIndex != self.currentCoachRunningStepIndex)) {
                    self.guidancePriorityGate.voiceDidFinish()
                    self.deactivateAudioCoachAudioSession()
                    return
                }

                // A one-second countdown cannot survive a slow audio route
                // activation, even when it has no normal event expiry.
                guard ATHLTHCoachCountdownSpeechDeadline.permitsPlayback(
                    deadline: deadline
                ) else {
                    self.guidancePriorityGate.voiceDidFinish()
                    self.deactivateAudioCoachAudioSession()
                    return
                }

                // The mirror owner may have changed while the audio route
                // was activating. Re-check ownership and any phone receipt
                // before beginning the utterance or marking it delivered.
                guard ATHLTHCoachVoicePausePolicy.allowsSpeech(
                          coachEnabled: self.audioCoachConfiguration.enabled,
                          speechPaused: self.coachSpeechPaused,
                          priority: priority
                      ),
                      (forceLocal || self.shouldSpeakLocally(priority: priority)),
                      event.map({ self.coachEventLedger.canDeliver($0) }) ?? true
                else {
                    self.guidancePriorityGate.voiceDidFinish()
                    self.deactivateAudioCoachAudioSession()
                    return
                }

                self.pendingLocalCoachEvent = event.map {
                    (utterance: utterance, event: $0)
                }
                self.pendingWatchCoachReplay = (
                    utterance, spokenText, priority,
                    rememberForReplay, activationGeneration
                )
                if self.motionHeadQuestion?.generation == activationGeneration {
                    self.motionHeadQuestion?.utterance = utterance
                }
                self.speechSynthesizer.speak(utterance)
                self.watchCoachSpeechCompletion(utterance)
            }
    }

    private func confirmWatchCoachReplay(
        _ text: String,
        priority: ATHLTHGuidancePriority,
        remember: Bool
    ) {
        if remember { ATHLTHMotivationPhrases.markHeard(in: text) }
        guard remember,
              ATHLTHCoachReplayMemory.mayRemember(priority: priority)
        else { return }
        coachReplayMemory.remember(text, priority: priority)
        lastCoachMessage = coachReplayMemory.text
    }

    private func shouldSpeakLocally(
        priority: ATHLTHGuidancePriority
    ) -> Bool {
        // Ghost owns all its voices on Watch; never split routine coach
        // commentary to the phone while route/lead alerts use the Watch.
        if ghostRaceConfiguration != nil { return true }

        // Preserve legacy reachability routing with an older paired iPhone;
        // upgraded peers use a short, explicitly acknowledged mirror lease.
        let phoneOwnsRoutineSpeech: Bool
        if audioCoachConfiguration.shouldUseAcknowledgedVoiceLease {
            phoneOwnsRoutineSpeech =
                mirroringActive && iPhoneVoiceLease.isActive()
        } else {
            phoneOwnsRoutineSpeech =
                WCSession.isSupported() &&
                WCSession.default.activationState == .activated &&
                WCSession.default.isReachable
        }
        return ATHLTHAudioCoachVoiceRouting.shouldSpeakOnWatch(
            configuration: audioCoachConfiguration,
            workoutKind: kind,
            priority: priority,
            iPhoneVoiceLeaseActive: phoneOwnsRoutineSpeech
        )
    }

    private func reportWatchSpokenEventAttempt(
        _ event: ATHLTHCoachEvent
    ) {
        guard mirroringActive,
              let startedAt,
              let workoutSession
        else { return }
        let receipt = ATHLTHCoachDeliveryReceipt(
            workoutStartedAt: startedAt,
            eventKind: event.kind,
            eventKey: event.key,
            sentAt: Date()
        )
        guard receipt.isValid(for: startedAt),
              let payload = try? JSONEncoder().encode(receipt)
        else { return }

        Task { @MainActor in
            try? await workoutSession.sendToRemoteWorkoutSession(
                data: payload
            )
        }
    }

    private var currentCoachRunningStepIndex: Int? {
        guard state == .running, !structuredWorkoutComplete, !awaitingMainStart else { return nil }
        return structuredStepIndex
    }

    private func deliverNextQueuedCoachCue() {
        coachCueQueue.discardObsoleteRunningSteps(currentIndex: currentCoachRunningStepIndex)
        guard isActive,
              !speechSynthesizer.isSpeaking,
              audioCoachActivationTask == nil
        else { return }
        var queued = coachCueQueue.popNext()
        if queued == nil,
           countdownPriorityEndsAt.map({ Date() >= $0 }) ?? true,
           guidancePriorityGate.allowsRoutine(isSpeaking: false) ||
               coachCueQueue.heldRoutine.first?.event.preferred == true {
            queued = coachCueQueue.popNextRoutine()
        }
        guard let next = queued else { return }

        // speak() rechecks the iPhone voice lease and existing priority gate.
        speak(
            next.text,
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

    /// watchOS can miss AVSpeechSynthesizer's completion callback during a
    /// Bluetooth music route handoff. Don't leave a short cue's ducking lease
    /// active until another workout event happens to close it.
    private func watchCoachSpeechCompletion(_ utterance: AVSpeechUtterance) {
        audioCoachSpeechWatchdog?.cancel()
        let duration = max(
            20,
            min(90, Double(utterance.speechString.count) / 5 + 15)
        )
        audioCoachSpeechWatchdog = Task { @MainActor [weak self] in
            for _ in 0..<Int(ceil(duration)) {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard !Task.isCancelled, let self else { return }
                if !self.speechSynthesizer.isSpeaking {
                    self.audioCoachSpeechWatchdog = nil
                    guard self.audioCoachActivationTask == nil else { return }
                    self.guidancePriorityGate.voiceDidFinish()
                    self.deactivateAudioCoachAudioSession()
                    self.deliverNextQueuedCoachCue()
                    return
                }
            }
            guard !Task.isCancelled, let self,
                  self.audioCoachActivationTask == nil else { return }
            self.speechSynthesizer.stopSpeaking(at: .immediate)
            self.audioCoachSpeechWatchdog = nil
            self.guidancePriorityGate.voiceDidFinish()
            self.deactivateAudioCoachAudioSession()
            self.deliverNextQueuedCoachCue()
        }
    }

    private func activateAudioCoachAudioSession()
        async -> Bool {
        audioCoachRestorationTask?.cancel()
        audioCoachRestorationTask = nil
        let session =
            AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions =
            audioCoachConfiguration.shouldMuteOtherAudio
                ? []
                : audioCoachConfiguration.shouldDuckOtherAudio
                    ? [.duckOthers]
                    : [.mixWithOthers]

        do {
            // First preserve normal coach/music mixing. On watchOS the
            // asynchronous activation API is important because the system may
            // need to resolve or authorize the Watch audio route before TTS
            // starts.
            try session.setCategory(
                .playback,
                // Do not use spokenAudio: it can pause Spotify after TTS
                // completes even while playback sounded normal during speech.
                mode: .default,
                options: options
            )

            if try await session.activate(
                options: []
            ) {
                coachAudioSessionIsActive =
                    true
                errorMessage = nil
                return true
            }
        } catch {
            // Fall through to the Watch-specific route policy below.
        }

        guard !Task.isCancelled else { return false }
        do {
            // The alternate Watch route must preserve the SAME mixing
            // options. Previously the fallback discarded .duckOthers, so
            // some spoken cues lowered music and others did not.
            // WatchOS may select the built-in speaker or request another route.
            try session.setCategory(
                .playback,
                mode: .default,
                policy: .longFormAudio,
                options: options
            )

            if try await session.activate(
                options: []
            ) {
                coachAudioSessionIsActive =
                    true
                errorMessage = nil
                return true
            }

            errorMessage =
                ATHLTHLocalization.choose(
                    english:
                        "Audio Coach could not open an Apple Watch audio route.",
                    norwegian:
                        "Audio Coach kunne ikke åpne en lydutgang på Apple Watch."
                )
            return false
        } catch {
            // Audio Coach must never interrupt or terminate an active workout.
            // Keep the workout alive and surface only a lightweight diagnostic.
            // A rejected activation can leave a previously active route behind.
            deactivateAudioCoachAudioSession()
            errorMessage =
                ATHLTHLocalization.choose(english: "Audio Coach: \(error.localizedDescription)", norwegian: "Audio Coach: \(error.localizedDescription)")
            return false
        }
    }

    private func deactivateAudioCoachAudioSession() {
        audioCoachSpeechWatchdog?.cancel()
        audioCoachSpeechWatchdog = nil
        guard coachAudioSessionIsActive else { return }
        audioCoachRestorationTask?.cancel()
        audioCoachRestorationTask = nil
        // Remove ducking before requesting session deactivation. watchOS may
        // refuse deactivation during AirPods handoff but can still accept a
        // non-ducking category, restoring the athlete's music immediately.
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .default, options: [.mixWithOthers]
        )
        do {
            try AVAudioSession.sharedInstance().setActive(
                false, options: .notifyOthersOnDeactivation)
            coachAudioSessionIsActive = false
        } catch {
            // watchOS can temporarily refuse deactivation during AirPods /
            // music route handoff. Keep the active flag until deactivation
            // actually succeeds so the music never remains ducked silently.
            // The next speech activation cancels the retry.
            audioCoachRestorationTask = Task { @MainActor [weak self] in
                guard let self else { return }
                for delay in [2, 4, 8, 16] {
                    guard self.coachAudioSessionIsActive, !Task.isCancelled else { return }
                    do { try await Task.sleep(for: .seconds(delay)) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    // Never deactivate the session of a newer cue.
                    if self.speechSynthesizer.isSpeaking ||
                       self.audioCoachActivationTask != nil { return }
                    do {
                        // Re-apply a non-ducking category on every retry:
                        // route handoffs can reject category *and* deactivation.
                        try AVAudioSession.sharedInstance().setCategory(
                            .playback, mode: .default, options: [.mixWithOthers]
                        )
                        try AVAudioSession.sharedInstance().setActive(
                            false, options: .notifyOthersOnDeactivation)
                        self.coachAudioSessionIsActive = false
                        self.audioCoachRestorationTask = nil
                        return
                    } catch { continue }
                }
            }
        }
    }

    private func stopTimer() {
        coachCadenceSensor.stop()
        publish {
            self.timer?.invalidate()
            self.timer = nil
        }
    }

    private func finishWorkout(at sessionEnd: Date) {
        let endDate = lateFinishDate ?? sessionEnd
        guard !finishing, !saveNeedsRetry, let builder = workoutBuilder else { return }
        finishing = true
        stopTimer()
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false

        updateFinalStatistics(from: builder)
        let confirmedElapsed = lateFinishDate.map { builder.elapsedTime(at: $0) } ?? builder.elapsedTime
        if confirmedElapsed.isFinite, confirmedElapsed >= 0 {
            elapsedTime = confirmedElapsed
        }
        recordRunningMinuteIfDue(force: true)
        if !structuredWorkoutComplete, !awaitingMainStart,
           let plan = structuredRunningWorkout, let step = currentStructuredRunningStep {
            let partial = ATHLTHRecordedRunningStep(
                index: structuredStepIndex, title: step.title, phase: step.phase,
                activeSeconds: currentStructuredStepElapsedTime,
                distanceMeters: currentStructuredStepDistanceMeters,
                targetPaceSecondsPerKilometer: step.targetPaceMinSecondsPerKilometer,
                targetDurationSeconds: step.durationSeconds,
                targetHeartRateZone: step.targetHeartRateZone,
                targetTreadmillInclinePercent: step.targetTreadmillInclinePercent,
                climb: step.climb,
                ascentMeters: climbByStep[structuredStepIndex]?.ascentMeters,
                uphillMeters: climbByStep[structuredStepIndex]?.uphillMeters
            )
            recordedStructuredRunSteps = ATHLTHWatchFinalRunningEvidence.appendingPartial(
                partial, to: recordedStructuredRunSteps, expectedCount: plan.steps.count)
        }
        persistWorkoutRecoveryState()

        endOriginalCollection(builder, endDate: endDate)
    }

    private func endOriginalCollection(_ builder: HKLiveWorkoutBuilder, endDate: Date) {
        let originalBuilderID = ObjectIdentifier(builder)
        builder.endCollection(
            withEnd: endDate
        ) { [weak self] success, error in
            Task { @MainActor [weak self] in
                guard let self,
                      ATHLTHWatchFinishContinuationPolicy.mayContinue(
                          originalBuilderID: originalBuilderID,
                          activeBuilderID: self.workoutBuilder.map(ObjectIdentifier.init),
                          finishing: self.finishing
                      ) else { return }

                guard success, error == nil else {
                    if !self.retriedCollection {
                        self.retriedCollection = true
                        do { try await Task.sleep(for: .seconds(1)) } catch { return }
                        guard self.workoutBuilder === builder, self.finishing else { return }
                        // Saving comes first: use the ordinary end if Health
                        // does not take the earlier one.
                        var retryEnd = endDate
                        if self.lateFinishDate != nil {
                            self.lateFinishDate = nil
                            retryEnd = self.workoutSession?.endDate ?? Date()
                            self.elapsedTime = builder.elapsedTime
                        }
                        self.endOriginalCollection(builder, endDate: retryEnd)
                    } else {
                        self.recordSaveFailure(error ?? WatchWorkoutError.collectionCouldNotEnd,
                                               builder: builder, end: endDate, collected: false)
                    }
                    return
                }
                await self.saveOriginalBuilder(builder, endDate: endDate)
            }
        }
    }

    private func saveOriginalBuilder(_ builder: HKLiveWorkoutBuilder, endDate: Date) async {
        guard workoutBuilder === builder, finishing else { return }
        do {
            guard let saved = try await builder.finishWorkout() else {
                throw WatchWorkoutError.workoutCouldNotSave
            }
            guard workoutBuilder === builder, finishing else { return }
            if lateFinishDate != nil {
                await measureOnly(from: saved.startDate, to: endDate)
                guard workoutBuilder === builder, finishing else { return }
            }
            finishRouteIfNeeded(workout: saved, endDate: endDate, originalBuilderID: ObjectIdentifier(builder))
        } catch {
            recordSaveFailure(error, builder: builder, end: endDate, collected: true)
        }
    }

    /// Energy and heart rate from the workout itself, not from the hours the
    /// Watch was left running. What cannot be read is left out.
    private func measureOnly(from start: Date, to end: Date) async {
        let period = HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate, .strictEndDate])
        let energy = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.activeEnergyBurned), predicate: period), options: .cumulativeSum)
        let heart = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: period), options: [.discreteAverage, .discreteMax])
        let burned = try? await energy.result(for: healthStore)
        let pulse = try? await heart.result(for: healthStore)
        let beats = HKUnit.count().unitDivided(by: .minute())
        activeCalories = burned?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
        averageHeartRate = pulse?.averageQuantity()?.doubleValue(for: beats)
        maxHeartRate = pulse?.maximumQuantity()?.doubleValue(for: beats)
    }

    private func recordSaveFailure(_ error: Error, builder: HKLiveWorkoutBuilder, end: Date, collected: Bool) {
        guard workoutBuilder === builder, finishing else { return }
        retrySave = (ObjectIdentifier(builder), end, collected)
        finishing = false
        saveNeedsRetry = true
        fail(error)
    }

    func retryOriginalSave() {
        guard !finishing, saveNeedsRetry, let retry = retrySave, let builder = workoutBuilder,
              ObjectIdentifier(builder) == retry.builder, completedResult == nil else { return }
        finishing = true
        saveNeedsRetry = false
        retrySave = nil
        errorMessage = nil
        publishState(.ending)
        if retry.collected {
            Task { await self.saveOriginalBuilder(builder, endDate: retry.end) }
        } else {
            endOriginalCollection(builder, endDate: retry.end)
        }
    }

    private func finishRouteIfNeeded(
        workout: HKWorkout,
        endDate: Date,
        originalBuilderID: ObjectIdentifier
    ) {
        guard ATHLTHWatchFinishContinuationPolicy.mayContinue(
            originalBuilderID: originalBuilderID,
            activeBuilderID: workoutBuilder.map(ObjectIdentifier.init),
            finishing: finishing
        ) else { return }
        guard let routeBuilder, !routePoints.isEmpty else {
            complete(workout: workout, endDate: endDate)
            return
        }

        routeBuilder.finishRoute(
            with: workout,
            metadata: nil
        ) { [weak self] _, error in
            Task { @MainActor [weak self] in
                guard let self,
                      ATHLTHWatchFinishContinuationPolicy.mayContinue(
                          originalBuilderID: originalBuilderID,
                          activeBuilderID: self.workoutBuilder.map(ObjectIdentifier.init),
                          finishing: self.finishing
                      ) else { return }

                if let error {
                    self.errorMessage =
                        ATHLTHLocalization.choose(english: "Workout saved, but the GPS route could not be attached: \(error.localizedDescription)", norwegian: "Økten er lagret, men GPS-ruten kunne ikke legges ved: \(error.localizedDescription)")
                }

                self.complete(
                    workout: workout,
                    endDate: endDate
                )
            }
        }
    }

    private func complete(
        workout: HKWorkout,
        endDate: Date
    ) {
        // A delayed route/collection callback must never deliver a second
        // completion receipt or finalize a newly started Watch workout.
        guard ATHLTHWatchResultPublicationPolicy.mayPublish(
            finishing: finishing,
            ending: state == .ending,
            hasPublishedResult: completedResult != nil,
            originalStartedAt: startedAt,
            healthKitStartedAt: workout.startDate,
            endedAt: endDate
        ) else { return }
        recordRunningMinuteIfDue(force: true)
        let start =
            startedAt ?? workout.startDate
        let routeCompletion =
            routeCompletionAnalysis()

        var result = WatchWorkoutResult(
            id: UUID(),
            kind: kind,
            healthKitWorkoutUUID: workout.uuid,
            startedAt: start,
            endedAt: endDate,
            duration:
                lateFinishDate == nil ? max(
                    workout.duration,
                    elapsedTime
                ) : elapsedTime,
            activeCalories: activeCalories,
            distanceMeters: distanceMeters,
            averageHeartRate:
                averageHeartRate,
            maxHeartRate: maxHeartRate,
            routePointCount:
                max(
                    capturedRouteLocations.count,
                    routePoints.count
                ),
            lapSummaries:
                lapSummaries,
            automaticPauseCount:
                automaticPauseCount,
            routeMatchPercent:
                routeCompletion?
                    .routeMatchPercent,
            routeAverageDeviationMeters:
                routeCompletion?
                    .averageDeviationMeters,
            routeMaxDeviationMeters:
                routeCompletion?
                    .maxDeviationMeters,
            routeLeaderboardEligible:
                routeCompletion?
                    .leaderboardEligible,
            routeComparisonID:
                plannedRoute?
                    .comparisonRouteID ??
                plannedRoute?.id,
            routeTitle:
                plannedRoute?.title
        )

        result.accountOwnerID = workoutOwnerID
        if #available(watchOS 27.0, *),
           let group = workout.zoneGroupsByType?[HKQuantityType(.heartRate)] {
            let unit = HKUnit.count().unitDivided(by: .minute())
            let zones = group.zoneDurations.map { item in
                ATHLTHRecordedHeartRateZone(index: item.zone.index,
                    minimumBPM: item.zone.minimum?.doubleValue(for: unit),
                    maximumBPM: item.zone.maximum?.doubleValue(for: unit),
                    durationSeconds: item.duration)
            }
            let valid = ATHLTHRecordedHeartRateZones.validated(zones)
            // Never call an Apple preferred-zone breakdown an ATHLTH one.
            // App-defined configurations above have six buckets: below Z1 + Z1...Z5.
            if case .app = group.configuration.source {
                if valid?.count == 6 {
                    result.nativeHeartRateZones = valid
                    result.nativeHeartRateZonesUseATHLTHScale = true
                }
            } else {
                result.nativeHeartRateZones = valid
                result.nativeHeartRateZonesUseATHLTHScale = false
            }
        }
        result.isSports = workout.workoutActivityType == .play ? true : nil
        result.sportCategory = result.isSports == true ? activeSportCategory : nil
        if workout.workoutActivityType == .running {
            // Read only Apple's actual statistics from this saved workout.
            // Unsupported or unavailable measurements stay absent.
            func nativeAverage(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) -> Double? {
                guard let type = HKObjectType.quantityType(forIdentifier: identifier) else { return nil }
                return ATHLTHWorkoutSummaryEngine.positive(
                    workout.statistics(for: type)?.averageQuantity()?.doubleValue(for: unit)
                )
            }
            let metrics = ATHLTHNativeRunningMetrics(
                powerWatts: nativeAverage(.runningPower, unit: .watt()),
                strideMeters: nativeAverage(.runningStrideLength, unit: .meter()),
                verticalCentimeters: nativeAverage(.runningVerticalOscillation, unit: .meter()).map { $0 * 100 },
                groundContactMilliseconds: nativeAverage(.runningGroundContactTime, unit: .second()).map { $0 * 1_000 }
            )
            if metrics.hasMeasurements { result.nativeRunningMetrics = metrics }
        }
        if result.isSports == true,
           let type = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning),
           let measured = workout.statistics(for: type)?.sumQuantity()?.doubleValue(for: .meter()),
           measured.isFinite, measured > 0 {
            result.distanceMeters = measured
        }
        result.universalWorkoutID = universalWorkoutID
        // Do not publish an identity on a prepared/failed activity. This
        // result exists only after HealthKit finishWorkout() succeeded.
        result.relayRequestID = activeRelayRequestID
        result.plannedCalendarSessionID = plannedCalendarSessionID
        result.petSegments = WatchRouteStore.shared.completedPetSegments()
        if kind == .running || kind == .walking {
            result.recordedRunningMinutes = recordedStructuredRunMinutes
        }

        if let plan = structuredRunningWorkout, let raceIndex = plan.soloGhostStepIndex,
           let pace = plan.steps[raceIndex].ghostPaceSecondsPerKilometer,
           // Ending during the warm-up is not a race.
           recordedStructuredRunSteps.contains(where: { $0.index == raceIndex }) ||
            (structuredStepIndex == raceIndex && !awaitingMainStart) {
            let step = plan.steps[raceIndex]
            let phase = recordedStructuredRunSteps.first(where: { $0.index == raceIndex })
            result.soloGhostResult = ATHLTHSoloGhostComparison.result(
                elapsed: phase?.activeSeconds ?? max(0, elapsedTime - structuredStepStartElapsedTime),
                meters: phase?.distanceMeters ?? max(0, distanceMeters - structuredStepStartDistanceMeters),
                pace: pace, targetMeters: step.distanceMeters, targetSeconds: step.durationSeconds,
                samples: recordedStructuredRunMinutes, plan: step.ghostPacePlan, stepIndex: raceIndex,
                track: soloGhostTrack)
        }

        if let structured = structuredRunningWorkout {
            let full = ATHLTHWatchFinalRunningEvidence.isComplete(
                declaredComplete: structuredWorkoutComplete,
                recorded: recordedStructuredRunSteps, expectedCount: structured.steps.count)
            result.structuredWorkoutExpectedStepCount = structured.steps.count
            result.structuredWorkoutFullyCompleted = full
            // Preserve the old source-ID contract: only a fully finished
            // prescription may link to completed performance history.
            result.structuredWorkoutSourceID = full ? structured.sourceWorkoutID : nil
            result.structuredWorkoutTitle = structured.title
            result.recordedRunningSteps = recordedStructuredRunSteps
        }

        if kind == .strength {
            result.strengthSnapshot =
                strengthSession
            result.strengthCommands =
                strengthCommandJournal
        }

        // Queue the full result before the smaller relay proof or any
        // optional completion side effects. Both still refer to the same
        // original HealthKit workout and captured owner.
        sendToPhone(result)
        rememberRelayCompletionProof(for: result)
        WatchRouteStore.shared.clearCompletedPetSelection()

        completedHealthKitWorkout = workout
        // HealthKit has saved the workout and the optional route callback
        // has finished. Release the finalization lock BEFORE exposing Done.
        // Reset must still reject genuinely active or unfinished workouts.
        finishing = false
        retrySave = nil
        saveNeedsRetry = false
        publish {
            self.completedResult = result
            self.elapsedTime =
                result.duration
            self.state = .completed
            self.automaticPauseActive =
                false
        }
        reportWorkoutActivityStateToPhone(.completed)
        // The metrics recap must be immediate and offline. A potentially
        // slow HealthKit history query must never delay basic completion
        // narration after the recording session ends.
        if audioCoachConfiguration.enabled, !coachSpeechPaused {
            let savedResult = result
            if audioCoachConfiguration.shouldAnnounceWorkoutComplete {
                let recap = ATHLTHWorkoutCompletionSpokenSummary.make(
                    elapsedSeconds: savedResult.duration,
                    distanceMeters: savedResult.distanceMeters,
                    averageHeartRateBPM: savedResult.averageHeartRate,
                    activity: savedResult.kind.rawValue
                )
                var english = recap.english
                var norwegian = recap.norwegian
                if savedResult.kind == .strength, let sets = strengthSession?.completedSets, sets > 0 {
                    english += " \(sets) \(sets == 1 ? "set" : "sets")."
                    norwegian += " \(sets) sett."
                }
                guidancePriorityGate.reset()
                speak(
                    coachPhrase(
                        english: english,
                        norwegian: norwegian
                    ),
                    priority: .structuredStep,
                    forceLocal: true,
                    rememberForReplay: false
                )
            }

            // A separate, truthful PB addendum is spoken only after reading
            // complete, older Apple Health workout evidence. Wait until the
            // metrics narration finishes rather than talking over it.
            if savedResult.kind == .running &&
               (audioCoachConfiguration.shouldAnnounceWorkoutComplete ||
                audioCoachConfiguration.activeCustomRules.contains {
                    $0.trigger == .personalRecordConfirmed
                }) {
                let deadline = Date().addingTimeInterval(15)
                Task { @MainActor [weak self] in
                    guard let self,
                          let records = await self.verifiedWatchRunningRecords(
                              for: savedResult
                          )
                    else { return }
                    var lastSlots: [UUID: Int] = [:]
                    var context = ATHLTHCoachReadoutContext()
                    context.verifiedPersonalRecordEnglish = records.english
                    context.verifiedPersonalRecordNorwegian = records.norwegian
                    context.overallPaceSecondsPerKilometer = ATHLTHRunningPace.average(
                        elapsedSeconds: savedResult.duration,
                        distanceMeters: savedResult.distanceMeters
                    )
                    let preferred = ATHLTHAudioCoachRuleDelivery.dueAnnouncements(
                        rules: self.audioCoachConfiguration.activeCustomRules.filter {
                            $0.trigger == .personalRecordConfirmed
                        },
                        distanceMeters: savedResult.distanceMeters,
                        elapsedSeconds: savedResult.duration,
                        paceSecondsPerKilometer: nil,
                        heartRateBPM: nil,
                        norwegian: self.coachPhrase(english: "en", norwegian: "no") == "no",
                        context: context, sport: self.kind.rawValue,
                        lastSlots: &lastSlots
                    ).map(\.text).joined(separator: ". ")
                    while !Task.isCancelled && Date() < deadline {
                        guard self.state == .completed, !self.coachSpeechPaused,
                              self.completedResult?.id == savedResult.id,
                              self.audioCoachConfiguration.enabled else { return }
                        if !self.speechSynthesizer.isSpeaking &&
                            self.audioCoachActivationTask == nil {
                            self.speak(
                                preferred.isEmpty
                                    ? self.coachPhrase(
                                        english: records.english,
                                        norwegian: records.norwegian
                                      )
                                    : preferred,
                                priority: .structuredStep,
                                forceLocal: true,
                                rememberForReplay: false,
                                deadline: deadline
                            )
                            return
                        }
                        do { try await Task.sleep(for: .milliseconds(500)) }
                        catch { return }
                    }
                }
            }
        }

        WatchHomeAssistantBridge.shared
            .workoutStopped()
        clearPersistedWorkoutState()

        // The saved result was already queued for durable phone delivery.
        // Final mirror cleanup must never hold the summary open or touch a
        // replacement workout if Done is tapped during the asynchronous send.
        let completedSession = workoutSession
        let completedResultID = result.id
        let shouldStopMirroring = mirroringActive
        Task { @MainActor [weak self] in
            guard let self, let completedSession else { return }

            if self.workoutSession === completedSession,
               self.completedResult?.id == completedResultID,
               self.state == .completed {
                await self.sendLiveSnapshot(stateOverride: .completed, force: true)
            }

            if shouldStopMirroring {
                try? await completedSession.stopMirroringToCompanionDevice()
                if self.workoutSession === completedSession {
                    self.mirroringActive = false
                }
            }
        }
    }

    /// Only a successful Apple Health history query can verify a new
    /// Watch running record. The just-saved session is excluded by date.
    private func verifiedWatchRunningRecords(
        for completed: WatchWorkoutResult
    ) async -> (english: String, norwegian: String)? {
        guard completed.kind == .running,
              completed.distanceMeters >= 1_000,
              completed.duration > 0 else { return nil }

        let predicate = HKQuery.predicateForSamples(
            withStart: nil,
            end: completed.startedAt,
            options: .strictEndDate
        )
        let previous: [ATHLTHVerifiedRunningEvidence]? =
            await withCheckedContinuation { continuation in
                let query = HKSampleQuery(
                    sampleType: HKObjectType.workoutType(),
                    predicate: predicate,
                    limit: HKObjectQueryNoLimit,
                    sortDescriptors: nil
                ) { _, samples, error in
                    guard error == nil, let workouts = samples as? [HKWorkout]
                    else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let evidence = workouts.compactMap {
                        item -> ATHLTHVerifiedRunningEvidence? in
                        guard item.workoutActivityType == .running,
                              let distance = item.totalDistance?.doubleValue(
                                  for: .meter()
                              ), distance.isFinite,
                              item.duration.isFinite
                        else { return nil }
                        return ATHLTHVerifiedRunningEvidence(
                            distanceMeters: distance,
                            activeSeconds: item.duration
                        )
                    }
                    continuation.resume(returning: evidence)
                }
                healthStore.execute(query)
            }
        guard let previous else { return nil }
        let records = ATHLTHVerifiedRunningRecordComparison.achievements(
            current: ATHLTHVerifiedRunningEvidence(
                distanceMeters: completed.distanceMeters,
                activeSeconds: completed.duration
            ),
            previous: previous
        )
        return ATHLTHVerifiedRunningRecordComparison.phrase(
            achievements: records,
            sourceEnglish: "your Apple Health running history",
            sourceNorwegian: "din Apple Health-løpehistorikk"
        )
    }

    private func routeCompletionAnalysis()
        -> ATHLTHRouteCompletionAnalysis?
    {
        guard let route = plannedRoute,
              route.points.count >= 2
        else {
            return nil
        }

        let actual: [CLLocation]

        if capturedRouteLocations.count >= 2 {
            actual = capturedRouteLocations
        } else {
            guard routePoints.count >= 2 else {
                return nil
            }

            actual =
                routePoints
                    .sorted {
                        $0.sequence < $1.sequence
                    }
                    .map {
                        CLLocation(
                            latitude:
                                $0.latitude,
                            longitude:
                                $0.longitude
                        )
                    }
        }
        let reference =
            route.points
                .sorted {
                    $0.sequence < $1.sequence
                }
                .map {
                    CLLocation(
                        latitude: $0.latitude,
                        longitude: $0.longitude
                    )
                }

        return ATHLTHRouteCompletionAnalyzer
            .analyze(
                actualLocations: actual,
                referenceLocations:
                    reference
            )
    }

    private let completedResultOutboxKey = "athlth.watch.completedResultOutbox.v1"

    private func pendingCompletedResults() -> [WatchWorkoutResult] {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: completedResultOutboxKey) else { return [] }
        let decoded = ATHLTHWatchCompletedResultOutbox.recover(data)
        if decoded.incomplete {
            // Preserve the unmodified queue on device before any enqueue/ack.
            let recoveryKey = completedResultOutboxKey + ".recovery"
            if defaults.data(forKey: recoveryKey) != data {
                defaults.set(data, forKey: recoveryKey)
            }
        }
        return decoded.results
    }

    private func persistCompletedResults(_ results: [WatchWorkoutResult]) {
        guard let data = try? JSONEncoder().encode(results) else { return }
        UserDefaults.standard.set(data, forKey: completedResultOutboxKey)
    }

    private func sendToPhone(_ result: WatchWorkoutResult) {
        // If account setup has not completed, a HealthKit recording must
        // never be silently assigned to a subsequently linked ATHLTH user.
        guard result.accountOwnerID != nil else { return }
        let existing = pendingCompletedResults()
        let updated = ATHLTHWatchCompletedResultOutbox.enqueue(result, into: existing)
        persistCompletedResults(updated)
        // The durable outbox is committed before presenting completion.
        // Encoding and transport replay need not block the local summary.
        Task { @MainActor [weak self] in
            self?.replayCompletedResults()
        }
    }

    /// WCSession can be inactive or lack a companion installation entirely.
    /// Keep the result on disk until the transport confirms delivery.
    func replayCompletedResults() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isCompanionAppInstalled else { return }
        let queuedIDs = Set(session.outstandingUserInfoTransfers.compactMap { transfer -> UUID? in
            guard transfer.userInfo[WatchTransferMetadataKey.kind] as? String == WatchTransferKind.workoutResult.rawValue,
                  let data = transfer.userInfo[WatchTransferMetadataKey.payload] as? Data else { return nil }
            return (try? JSONDecoder().decode(WatchWorkoutResult.self, from: data))?.id
        })
        let eligible = ATHLTHWatchCompletedResultOutbox.eligible(
            pendingCompletedResults(),
            linkedOwner: WatchRouteStore.shared.companionAccountID,
            queuedIDs: queuedIDs
        )
        for result in eligible {
            guard let data = try? JSONEncoder().encode(result) else { continue }
            let payload: [String: Any] = [
                WatchTransferMetadataKey.kind: WatchTransferKind.workoutResult.rawValue,
                WatchTransferMetadataKey.payload: data,
                WatchTransferMetadataKey.sentAt: Date().timeIntervalSince1970
            ]
            session.transferUserInfo(payload)
            if session.isReachable {
                session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
            }
        }
    }

    func completedResultTransferDidFinish(id: UUID, succeeded: Bool) {
        guard succeeded else { return } // retained for the next activation/reconnect
        persistCompletedResults(ATHLTHWatchCompletedResultOutbox.acknowledge(
            id, in: pendingCompletedResults()
        ))
    }

    private func sendLiveSnapshot(
        stateOverride: WatchWorkoutMirrorState? = nil,
        force: Bool = false
    ) async {
        guard mirroringActive, let workoutSession else { return }
        let generation = mirrorConnectionGeneration

        let now = Date()

        let mirrorInterval = ATHLTHWatchPerformancePolicy.mirrorInterval(
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            needsLivePrecision: needsLivePrecisionForPowerPolicy
        )
        let urgent = force || stateOverride != nil
        guard ATHLTHWorkoutMirrorContinuity.maySendSnapshot(
            urgent: urgent,
            routineInFlight: routineMirrorSendGeneration == generation,
            lastSentAt: lastMirrorSnapshotSentAt, now: now, interval: mirrorInterval
        ) else { return }
        if !urgent { routineMirrorSendGeneration = generation }
        defer {
            if !urgent, routineMirrorSendGeneration == generation {
                routineMirrorSendGeneration = nil
            }
        }

        let currentRunningStep =
            structuredWorkoutComplete ? nil : currentStructuredRunningStep
        let runningStepReadout = currentRunningStep.map {
            ATHLTHRunIntervalReadout.resolve(
                step: $0,
                elapsedSeconds: currentStructuredStepElapsedTime,
                distanceMeters: currentStructuredStepDistanceMeters
            )
        }
        let runningStepProgress =
            currentRunningStep.flatMap { step -> Double? in
                guard step.measure != .open else { return nil }
                if awaitingMainStart { return 0.0 }
                return ATHLTHRunningStepEngine.progress(
                    step: step,
                    elapsedTime: elapsedTime,
                    distanceMeters: distanceMeters,
                    stepStartElapsedTime:
                        structuredStepStartElapsedTime,
                    stepStartDistanceMeters:
                        structuredStepStartDistanceMeters
                )
            }

        let effectiveHeartRateTarget = ATHLTHHeartRateZoneCoachTarget.configuration(
            configured: targetAlertConfiguration,
            stepZone: awaitingMainStart ? nil :
                currentRunningStep?.targetHeartRateZone,
            maximumBPM: structuredRunningWorkout?.heartRateZoneMaximumBPM ??
                audioCoachConfiguration.smartPrompts?.maximumHeartRateBPM,
            stepPercentMin: awaitingMainStart ? nil :
                currentRunningStep?.targetHeartRatePercentMin,
            stepPercentMax: awaitingMainStart ? nil :
                currentRunningStep?.targetHeartRatePercentMax,
            suppressHeartRateForUnzonedStep:
                structuredRunningWorkout != nil &&
                currentRunningStep?.targetHeartRateZone == nil &&
                (currentRunningStep?.targetHeartRatePercentMin == nil ||
                 currentRunningStep?.targetHeartRatePercentMax == nil)
        )
        let intervalPosition = structuredRunningWorkout.flatMap {
            ATHLTHRunningIntervalPosition.resolve(
                steps: $0.steps, currentIndex: structuredStepIndex
            )
        }
        // iPhone's lock screen and iPad show the same gap as the Watch.
        let soloGhost = state == .running ? soloGhostLiveState : nil
        var snapshot = WatchWorkoutLiveSnapshot(
            kind: kind,
            state: stateOverride ?? mirrorState(for: state),
            startedAt: startedAt,
            capturedAt: now,
            elapsedTime: elapsedTime,
            // A new transport timestamp is not a new pulse measurement.
            // Keep the existing display grace period; coach freshness
            // continues to use its stricter sensor timestamp.
            heartRate: ATHLTHWorkoutMirrorContinuity.displayHeartRate(
                heartRate, sampledAt: coachHeartRateSampleAt, now: now),
            activeCalories: activeCalories,
            distanceMeters: distanceMeters,
            averageHeartRate: averageHeartRate,
            maxHeartRate: maxHeartRate,
            routePointCount: routePoints.count,
            // A buffered route point is not necessarily the most recent
            // GPS fix. Coordinates, accuracy and timestamp must be from
            // the SAME accepted sample or Ghost can claim false progress.
            currentLatitude:
                lastAcceptedOutdoorLocation?.coordinate.latitude,
            currentLongitude:
                lastAcceptedOutdoorLocation?.coordinate.longitude,
            currentHorizontalAccuracy:
                lastAcceptedOutdoorLocation?.horizontalAccuracy,
            currentLocationSampledAt:
                lastAcceptedOutdoorLocation?.timestamp,
            routeProgressPercent:
                routeProgressPercent,
            routeComparisonID:
                plannedRoute?
                    .comparisonRouteID ??
                plannedRoute?.id,
            routeTitle:
                plannedRoute?.title,
            routeDistanceMeters:
                plannedRoute.map {
                    max(
                        $0.distanceKilometers *
                            1_000,
                        0
                    )
                },
            workoutDisplayTitle:
                (kind == .strength ? strengthSession?.title : nil) ??
                structuredRunningWorkout?.title ??
                plannedRoute?.title ??
                kind.title,
            currentPaceSecondsPerKilometer:
                currentPaceSecondsPerKilometer,
            treadmillInclinePercent:
                treadmillInclinePercent,
            routeRemainingMeters:
                routeRemainingMeters,
            routeDeviationMeters:
                routeDeviationMeters,
            routeDeviationThresholdMeters:
                routeAlertConfiguration.deviationMeters,
            routeCueEnglish: routeNavigationCue?.text(norwegian: false),
            routeCueNorwegian: routeNavigationCue?.text(norwegian: true),
            routeCueSymbol: routeNavigationCue?.symbol,
            routeCueDistanceMeters: routeNavigationCue?.distanceMeters,
            routeCueOffRoute: routeNavigationCue?.offRoute,
            routeCanReturnToStart: canRunBackToStart,
            runningStepTitle:
                currentRunningStep?.title,
            runningStepIndex:
                currentRunningStep == nil
                    ? nil
                    : structuredStepIndex,
            runningStepCount:
                structuredRunningWorkout?
                    .steps.count,
            runningIntervalOrdinal: intervalPosition?.ordinal,
            runningIntervalTotal: intervalPosition?.total,
            runningInRecovery: intervalPosition?.isRecovery,
            runningStepProgress:
                runningStepProgress,
            runningNextStepTitle:
                nextStructuredRunningStep?.title,
            runningNextStepPhase: nextStructuredRunningStep?.phase,
            runningStepCoachGroupID: currentRunningStep?.coachGroupID,
            runningNextStepCoachGroupID: nextStructuredRunningStep?.coachGroupID,
            runningStepRemainingSeconds:
                runningStepReadout?.unit == .seconds
                    ? runningStepReadout?.remaining : nil,
            runningStepRemainingMeters:
                runningStepReadout?.unit == .meters
                    ? runningStepReadout?.remaining : nil,
            runningStepCoachBrief: currentRunningStep?.coachBrief,
            runningStepMotivation: currentRunningStep?.intervalMotivation,
            runningCoachReport: latestRunningCoachReport,
            coachReadoutContext: ATHLTHCoachReadoutContext.needsSegmentData(audioCoachConfiguration.activeCustomRules)
                ? coachReadoutContext : nil,
            runningStepPhase: currentRunningStep?.phase,
            runningStepTargetHeartRateZone: currentRunningStep?.targetHeartRateZone,
            heartRateTargetZone:
                effectiveHeartRateTarget?.heartRateZone,
            heartRateTargetMinimumBPM:
                effectiveHeartRateTarget?.heartRateMinimumBPM,
            heartRateTargetMaximumBPM:
                effectiveHeartRateTarget?.heartRateMaximumBPM,
            heartRateTargetStatus:
                liveTargetStatus,
            ghostRaceTitle:
                ghostRaceTitle ?? soloGhost.map { _ in "Ghost" },
            ghostDistanceDeltaMeters:
                ghostDistanceDeltaMeters ?? soloGhost?.leadMeters,
            ghostTimeDeltaSeconds:
                ghostTimeDeltaSeconds ?? soloGhost?.gapSeconds,
            workoutAutoPaused: automaticPauseActive,
            strengthExerciseName:
                strengthSession?.exerciseName,
            strengthExerciseIndex: strengthSession?.exerciseIndex,
            strengthExerciseCount: strengthSession?.exerciseCount,
            strengthSetIndex:
                strengthSession.map { $0.setIndex + 1 },
            strengthSetCount:
                strengthSession?.setCount,
            strengthReps:
                strengthSession?.draftReps,
            strengthWeightKilograms:
                strengthSession?.draftWeightKilograms,
            strengthRestEndsAt:
                strengthSession?.restEndsAt,
            strengthNextExerciseName:
                strengthSession.flatMap { snapshot in
                    guard let pending = snapshot.exerciseQueue?.filter({
                        $0.index != snapshot.exerciseIndex &&
                        $0.isCompleted != true
                    }) else { return nil }
                    return (pending.first(where: {
                        $0.index > snapshot.exerciseIndex
                    }) ?? pending.first)?.name
                },
            strengthTimedSetTargetSeconds:
                strengthSession?.draftDurationSeconds,
            strengthTimedSetSecondsAtSnapshot:
                strengthSession?.timedSetCountdown?.remaining(at: now),
            strengthTimedSetResumedAt:
                strengthSession?.timedSetCountdown?.isRunning == true
                    ? now : nil,
            liveSurfaceConfiguration:
                liveSurfaceConfiguration,
            liveSurfaceContext:
                liveSurfaceContext,
            supportsAudioCoachVoiceLease: true,
            coachHeartRateSampleAt: coachHeartRateSampleAt,
            coachPaceSampleAt: coachPaceSampleAt
        )

        // Propagate the stable strength log identity with every live Watch
        // snapshot. Completion is not allowed to identify a workout solely
        // by its sport or by a nearby finish/start timestamp.
        snapshot.canDiscardShortWorkout = canDiscardShortWorkout
        snapshot.strengthWorkoutID =
            kind == .strength ? strengthSession?.workoutID : nil
        snapshot.sportCategory = activeSportCategory
        if let activeSportCategory { snapshot.workoutDisplayTitle = activeSportCategory.title }
        snapshot.universalWorkoutID = universalWorkoutID
        snapshot.accountOwnerID = workoutOwnerID
        snapshot.appleLiveHeartRateZones = effectiveAppleLiveHeartRateZones
        // Publish only the actual session's original calendar identity.
        snapshot.plannedCalendarSessionID = plannedCalendarSessionID
        // A hybrid is recorded under the original strength HealthKit
        // session, but the current RUNNING phase needs endurance controls.
        // Only the original Watch strength cursor determines this mode.
        snapshot.strengthRecoveryActive =
            kind == .strength ? strengthSession?.isResting : nil
        snapshot.strengthHybridRunningActive =
            kind == .strength &&
            strengthSession?.isEmbeddedRunningInterval == true &&
            strengthSession?.isResting == false &&
            strengthSession?.currentExerciseComplete == false

        if let progress = runningStepProgress, let structure = structuredRunningWorkout {
            snapshot.runningOverallProgress = ATHLTHRunningStepEngine.overallProgress(
                steps: structure.steps, index: structuredStepIndex,
                currentStepProgress: awaitingMainStart ? 0 : progress
            )
        }
        snapshot.coachResolvedMaximumHeartRateBPM =
            audioCoachConfiguration.smartPrompts?.maximumHeartRateBPM ??
            structuredRunningWorkout?.heartRateZoneMaximumBPM
        snapshot.coachReliableNonClimbingTerrain =
            usesOutdoorGPS && smartCoachState.isReliablyNotClimbing
        snapshot.watchOwnedAudioCoach =
            ghostRaceConfiguration != nil ||
            !audioCoachConfiguration.enabled ||
            (kind == .strength && audioCoachConfiguration.outputPreference == nil) ||
            !audioCoachConfiguration.shouldPreferIPhoneAudioWhenReachable
        snapshot.treadmillTargetPaceSecondsPerKilometer =
            treadmillTargetPaceSecondsPerKilometer
        snapshot.manualBeltSpeedKilometersPerHour =
            beltSpeedKilometersPerHour
        snapshot.manualBeltSpeedTimeline = beltSpeedTimeline
        snapshot.runningStepTargetTreadmillInclinePercent =
            currentRunningStep?.targetTreadmillInclinePercent
        snapshot.runningStepTargetPaceSecondsPerKilometer =
            currentRunningStep?.targetPaceMinSecondsPerKilometer
        snapshot.runningStepTargetSlowestPaceSecondsPerKilometer =
            currentRunningStep?.targetPaceMaxSecondsPerKilometer ??
            currentRunningStep?.targetPaceMinSecondsPerKilometer
        snapshot.runningAwaitingMainStart = awaitingMainStart
        snapshot.runningRouteWarmup =
            structuredRunningWorkout?.deferRouteUntilMain == true &&
            currentRunningStep?.phase == "warmup"
        if let step = currentRunningStep {
            snapshot.runningManualAdvanceRequired =
                awaitingMainStart ||
                (step.phase == "warmup" &&
                 structuredRunningWorkout?.autoStartMainAfterWarmup != true) ||
                step.phase == "cooldown" ||
                step.measure == .open || step.manuallyAdvance == true ||
                structuredRunningWorkout?.autoAdvanceTimedSteps == false
            snapshot.runningStepElapsedSeconds =
                awaitingMainStart ? 0 : currentStructuredStepElapsedTime
        }
        snapshot.runningIntervalCoachCueEverySeconds =
            structuredRunningWorkout?.intervalCoachCueEverySeconds
        snapshot.runningIntervalCoachCountdownSeconds =
            structuredRunningWorkout?.intervalCoachCountdownSeconds
        snapshot.runningStageSummaries = structuredRunningWorkout?.steps
            .enumerated().map { index, step in
                ATHLTHWatchRunningStageSummary(
                    index: index,
                    title: step.title,
                    phase: step.phase,
                    durationSeconds: step.durationSeconds,
                    distanceMeters: step.distanceMeters
                )
            }
        snapshot.recordedLiveRunningSteps = structuredRunningWorkout == nil ? nil : recordedStructuredRunSteps
        snapshot.supportsLiveExerciseTransition = canBeginLiveExerciseTransition
        snapshot.supportsHybridFreeTreadmill = kind == .strength && !usesOutdoorGPS
        snapshot.liveExerciseTransitionActive = currentRunningStep?.isLiveExerciseTransition == true
        // Old development clients must not create counted manual pauses.
        snapshot.supportsLiveExercisePause = false
        snapshot.liveExercisePauseActive = currentRunningStep?.isLiveExercisePause == true
        snapshot.liveExercisePauseIndices = structuredRunningWorkout?.steps.enumerated().compactMap {
            $0.element.isLiveExercisePause == true ? $0.offset : nil
        }
        snapshot.liveRunningStepDistanceMeters = currentRunningStep == nil ? nil : currentStructuredStepDistanceMeters
        snapshot.liveRunningStepIDs = structuredRunningWorkout?.steps.map(\.id)
        snapshot.liveExerciseTransitionIndices = structuredRunningWorkout?.steps.enumerated().compactMap {
            $0.element.isLiveExerciseTransition == true ? $0.offset : nil
        }
        snapshot.socialCompletedRunningStepIndices = structuredRunningWorkout == nil ? nil : recordedStructuredRunSteps.map(\.index)
        snapshot.socialCompletedStrengthExerciseCount = strengthSession?.exerciseQueue.map {
            $0.filter { $0.isCompleted == true && ($0.skippedSets ?? 0) == 0 }.count
        }
        snapshot.socialStrengthExerciseQueue = strengthSession?.exerciseQueue
        snapshot.watchAudioCoachEnabled = audioCoachConfiguration.enabled

        guard let data = try? JSONEncoder().encode(snapshot) else { return }

        do {
            try await workoutSession.sendToRemoteWorkoutSession(data: data)
            guard workoutSession === self.workoutSession, generation == mirrorConnectionGeneration else { return }
            clearMirrorWarning()
            // Concurrent forced snapshots may finish sending in a
            // different order. Never move the throttle clock backwards.
            lastMirrorSnapshotSentAt = max(lastMirrorSnapshotSentAt ?? now, now)

            // The phone may become available after Watch start or reconnection.
            // Re-advertise without interrupting the original workout session.
            if workoutSession === self.workoutSession,
               isActive,
               (kind == .running || kind == .walking || kind == .strength),
               audioCoachConfiguration.enabled,
               audioCoachConfiguration.shouldPreferIPhoneAudioWhenReachable,
               audioCoachConfiguration.shouldUseAcknowledgedVoiceLease,
               (lastCoachMirrorInvitationSentAt.map {
                   now.timeIntervalSince($0) >= 10
               } ?? true) {
                let invitation = ATHLTHAudioCoachMirrorInvitation(
                    workoutStartedAt: startedAt ?? now,
                    sentAt: Date(),
                    configuration: audioCoachConfiguration
                )
                if let invitationData = try? JSONEncoder().encode(invitation) {
                    do {
                        try await workoutSession.sendToRemoteWorkoutSession(
                            data: invitationData
                        )
                        if workoutSession === self.workoutSession, generation == mirrorConnectionGeneration {
                            lastCoachMirrorInvitationSentAt = Date()
                        }
                    } catch {
                        // No acknowledgement means the Watch keeps speaking.
                    }
                }
            }
        } catch {
            guard canConnectMirror(workoutSession), generation == mirrorConnectionGeneration else { return }
            // A single failed send is not a disconnect. The next successful
            // sample clears the warning without replacing a recording error.
            showMirrorWarning()
        }
    }

    private func mirrorState(
        for state: WatchWorkoutState
    ) -> WatchWorkoutMirrorState {
        switch state {
        case .idle, .preparing:
            return .preparing
        case .running:
            return .running
        case .paused:
            return .paused
        case .ending:
            return .ending
        case .completed:
            return .completed
        case .failed:
            return .failed
        }
    }

    private func refreshCollectedHeartRate(from builder: HKLiveWorkoutBuilder) {
        guard let heartType = HKObjectType.quantityType(forIdentifier: .heartRate),
              let statistics = builder.statistics(for: heartType),
              let quantity = statistics.mostRecentQuantity(),
              let sampledAt = statistics.mostRecentQuantityDateInterval()?.end else { return }
        let unit = HKUnit.count().unitDivided(by: .minute())
        let latest = quantity.doubleValue(for: unit)
        guard latest.isFinite, (30...240).contains(latest),
              sampledAt.timeIntervalSinceNow <= 2,
              startedAt.map({ sampledAt >= $0 }) ?? false,
              coachHeartRateSampleAt.map({ sampledAt >= $0 }) ?? true else { return }
        coachHeartRateSampleAt = sampledAt
        captureAppleLiveHeartRateZones(from: builder)
        let average = ATHLTHWorkoutSummaryEngine.positive(
            statistics.averageQuantity()?.doubleValue(for: unit))
        let maximum = ATHLTHWorkoutSummaryEngine.positive(
            statistics.maximumQuantity()?.doubleValue(for: unit))
        publish {
            if self.heartRate != latest { self.heartRate = latest }
            if let average, self.averageHeartRate != average { self.averageHeartRate = average }
            if let maximum, self.maxHeartRate != maximum { self.maxHeartRate = maximum }
        }
    }

    private func updateStatistics(
        _ types: Set<HKSampleType>,
        builder: HKLiveWorkoutBuilder
    ) {
        let heartType = HKObjectType.quantityType(forIdentifier: .heartRate)
        let energyType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)
        let distanceIdentifier: HKQuantityTypeIdentifier? = {
            switch kind {
            case .running, .walking:
                return .distanceWalkingRunning
            case .cycling:
                return .distanceCycling
            case .strength where collectingHybridTreadmillDistance:
                return .distanceWalkingRunning
            case .strength, .hiit, .functional, .rowing, .stairClimbing, .yoga, .other:
                return nil
            }
        }()
        let distanceType = distanceIdentifier.flatMap {
            HKObjectType.quantityType(forIdentifier: $0)
        }

        if let heartType, types.contains(heartType) {
            refreshCollectedHeartRate(from: builder)
        }

        if kind == .running, usesOutdoorGPS, state == .running,
           !automaticPauseActive,
           let speedType = HKObjectType.quantityType(forIdentifier: .runningSpeed),
           types.contains(speedType),
           let statistics = builder.statistics(for: speedType),
           let quantity = statistics.mostRecentQuantity(),
           let sampledAt = statistics.mostRecentQuantityDateInterval()?.end,
           ATHLTHCoachSensorFreshness.isFresh(
               sampledAt: sampledAt,
               maximumAge: ATHLTHCoachSensorFreshness.maximumPaceAge
           ),
           nativeRunningSpeedSampleAt.map({ sampledAt > $0 }) ?? true,
           let pace = ATHLTHRunningPace.outdoorGPS(
               speedMetersPerSecond: quantity.doubleValue(
                   for: HKUnit.meter().unitDivided(by: .second())
               ),
               isOutdoor: true
           ) {
            nativeRunningSpeedSampleAt = sampledAt
            coachPaceSampleAt = sampledAt
            if currentPaceSecondsPerKilometer != pace {
                currentPaceSecondsPerKilometer = pace
            }
        }

        if let energyType, types.contains(energyType),
           let statistics = builder.statistics(for: energyType),
           let quantity = statistics.sumQuantity() {
            let calories = quantity.doubleValue(for: .kilocalorie())
            if activeCalories != calories { activeCalories = calories }
        }

        if let distanceType, types.contains(distanceType),
           let statistics = builder.statistics(for: distanceType),
           let quantity = statistics.sumQuantity() {
            let healthDistance =
                quantity.doubleValue(for: .meter())

            healthKitDistanceMeters = max(healthDistance, 0)
            healthKitDistanceLastUpdatedAt = Date()

            if distanceMeters != healthKitDistanceMeters {
                distanceMeters = healthKitDistanceMeters
            }
            recordRollingKilometerPace()
        }
    }

    private func updateStatistics(
        identifiers: Set<String>,
        builder: HKLiveWorkoutBuilder
    ) {
        let types = Set(
            identifiers.compactMap {
                identifier -> HKSampleType? in

                if identifier ==
                    HKQuantityTypeIdentifier
                        .heartRate.rawValue {
                    return HKObjectType
                        .quantityType(
                            forIdentifier:
                                .heartRate
                        )
                }

                if identifier ==
                    HKQuantityTypeIdentifier
                        .activeEnergyBurned.rawValue {
                    return HKObjectType
                        .quantityType(
                            forIdentifier:
                                .activeEnergyBurned
                        )
                }

                if identifier ==
                    HKQuantityTypeIdentifier
                        .distanceWalkingRunning.rawValue {
                    return HKObjectType
                        .quantityType(
                            forIdentifier:
                                .distanceWalkingRunning
                        )
                }

                if identifier ==
                    HKQuantityTypeIdentifier
                        .distanceCycling.rawValue {
                    return HKObjectType
                        .quantityType(
                            forIdentifier:
                                .distanceCycling
                        )
                }

                if identifier == HKQuantityTypeIdentifier.runningSpeed.rawValue {
                    return HKObjectType.quantityType(forIdentifier: .runningSpeed)
                }
                return nil
            }
        )

        updateStatistics(
            types,
            builder: builder
        )
    }

    private func updateFinalStatistics(from builder: HKLiveWorkoutBuilder) {
        var types = Set<HKSampleType>()

        for identifier in [
            HKQuantityTypeIdentifier.heartRate,
            .activeEnergyBurned,
            .distanceWalkingRunning,
            .distanceCycling
        ] {
            if let type = HKObjectType.quantityType(forIdentifier: identifier) {
                types.insert(type)
            }
        }

        updateStatistics(types, builder: builder)
    }

    private func activityType(
        for kind: WatchWorkoutKind
    ) -> HKWorkoutActivityType {
        switch kind {
        case .running: return .running
        case .walking: return .walking
        case .strength: return .traditionalStrengthTraining
        case .hiit: return .highIntensityIntervalTraining
        case .functional: return .functionalStrengthTraining
        case .cycling: return .cycling
        case .rowing: return .rowing
        case .stairClimbing: return .stairClimbing
        case .yoga: return .yoga
        case .other: return .other
        }
    }

    private func kind(
        for activityType: HKWorkoutActivityType
    ) -> WatchWorkoutKind {
        switch activityType {
        case .running:
            return .running
        case .walking:
            return .walking
        case .traditionalStrengthTraining, .crossTraining:
            return .strength
        case .functionalStrengthTraining:
            return .functional
        case .highIntensityIntervalTraining:
            return .hiit
        case .cycling:
            return .cycling
        case .rowing:
            return .rowing
        case .stairClimbing:
            return .stairClimbing
        case .yoga:
            return .yoga
        default:
            return .other
        }
    }

    private func triggerAutomaticPause() {
        guard ATHLTHWorkoutHealthKitContinuityPolicy.mayAutoPause(
                  kind: kind,
                  hasStructuredIntervals: structuredRunningWorkout != nil
              ),
              automaticPauseEnabled,
              !manualPauseActive,
              !automaticPauseActive,
              state == .running,
              allowsSharedWorkoutTransition(.pause)
        else {
            return
        }

        coachCadenceSensor.stop()
        automaticPauseActive = true
        automaticPauseCount += 1
        workoutSession?.pause()
        persistWorkoutRecoveryState()
        WKInterfaceDevice.current().play(.click)
    }

    private func triggerAutomaticResume() {
        guard ATHLTHWorkoutHealthKitContinuityPolicy.supportsAutomaticPause(kind),
              automaticPauseEnabled,
              !manualPauseActive,
              automaticPauseActive
        else {
            return
        }

        // An auto-pause callback may precede the HealthKit state update.
        // Check the shared rule when paused; retain the queued HK resume
        // if the delegate has not yet published its .paused state.
        if state == .paused {
            guard allowsSharedWorkoutTransition(.resume) else { return }
        }
        automaticPauseActive = false
        autoPauseDetector.reset(
            enabled: automaticPauseEnabled
        )
        workoutSession?.resume()
        persistWorkoutRecoveryState()
        WKInterfaceDevice.current().play(.click)
    }

    private func showSystemPausePrompt() {
        systemPausePromptVisible = true
        WKInterfaceDevice.current().play(.click)
        systemPausePromptTask?.cancel()
        systemPausePromptTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ATHLTHSystemPauseGate.window))
            guard !Task.isCancelled else { return }
            self?.hideSystemPausePrompt()
        }
    }

    private func hideSystemPausePrompt() {
        systemPausePromptTask?.cancel()
        systemPausePromptTask = nil
        systemPausePromptVisible = false
        systemPauseGate.reset()
    }

    func confirmSystemPauseRequest() {
        hideSystemPausePrompt()
        if state == .running {
            pause()
        } else if state == .paused {
            resume()
        }
    }

    private func handleSystemWorkoutEvent(
        _ type: HKWorkoutEventType
    ) {
        switch type {
        case .pauseOrResumeRequest:
            // The same buttons take a screenshot, so one press only asks.
            guard state == .running || state == .paused else { return }
            switch systemPauseGate.request(at: Date()) {
            case .ask: showSystemPausePrompt()
            case .confirm: confirmSystemPauseRequest()
            case .ignore: break
            }

        case .motionPaused:
            triggerAutomaticPause()

        case .motionResumed:
            triggerAutomaticResume()

        default:
            break
        }
    }

    private func sendCurrentMirrorStateIfActive() {
        guard let session = workoutSession else { return }
        Task { @MainActor [weak self] in
            guard let self, self.canConnectMirror(session) else { return }
            await self.sendLiveSnapshot(force: true)
        }
    }

    private func handleWorkoutSessionState(
        _ state: HKWorkoutSessionState,
        date: Date
    ) {
        // A saved result is terminal. Late HealthKit callbacks cannot
        // turn its summary back into a live recording.
        guard self.state != .completed, completedResult == nil else { return }
        let previousState = self.state

        switch state {
        case .running:
            if previousState == .paused || outdoorResumeDate == nil {
                outdoorResumeDate = date
                lastAcceptedOutdoorLocation = nil
            }
            // Also honor system-initiated resume (Siri, workout UI, or
            // recovery). Explicit resume() already updated the clock, so
            // this only fills gaps without duplicating journal commands.
            if previousState == .paused,
               strengthSession?.isEmbeddedRunningInterval == true,
               let countdown = strengthSession?.timedSetCountdown,
               !countdown.isRunning, countdown.remaining(at: date) > 0 {
                startOrResumeTimedStrengthSet(allowIPhoneOnly: true)
            }
            publishState(.running)
            persistWorkoutRecoveryState()

            if kind == .strength {
                requestStrengthSnapshot()
            }

            if previousState == .paused,
               audioCoachConfiguration.enabled,
               audioCoachConfiguration
                .shouldAnnouncePauseResume {
                speak(
                    coachPhrase(
                        english: "Workout resumed.",
                        norwegian: "Økten fortsetter."
                    ),
                    priority:
                        .structuredStep
                )
            }

            sendCurrentMirrorStateIfActive()

        case .paused:
            // Strength set recovery/rest never pauses the HealthKit workout.
            // If watchOS or a stale system event unexpectedly pauses the
            // full strength session, resume recording unless the athlete
            // explicitly chose "Pause whole workout".
            if ATHLTHWorkoutHealthKitContinuityPolicy.shouldResumeUnexpectedPause(
                kind: kind,
                userPausedWholeWorkout: manualPauseActive,
                finishing: finishing
            ) {
                workoutSession?.resume()
                return
            }

            // Cover intentional pauses originating outside our own button.
            if previousState == .running,
               strengthSession?.isEmbeddedRunningInterval == true,
               strengthSession?.timedSetCountdown?.isRunning == true {
                pauseTimedStrengthSet(allowIPhoneOnly: true)
            }
            lastAcceptedOutdoorLocation = nil
            publishState(.paused)
            persistWorkoutRecoveryState()

            if previousState == .running,
               audioCoachConfiguration.enabled,
               audioCoachConfiguration
                .shouldAnnouncePauseResume {
                speak(
                    coachPhrase(
                        english: "Workout paused.",
                        norwegian:
                            "Økten er satt på pause."
                    ),
                    priority:
                        .structuredStep
                )
            }

            sendCurrentMirrorStateIfActive()

        case .stopped:
            // A system-initiated stop (including watchOS recovery) can be
            // delivered before .ended. Complete the original HK session
            // instead of leaving it stopped forever.
            guard !finishing, self.state != .completed,
                  let session = workoutSession else { return }
            publishState(.ending)
            persistWorkoutRecoveryState()
            if session.state == .stopped { session.end() }

        case .ended:
            guard !finishing, self.state != .completed else { return }
            publishState(.ending)
            persistWorkoutRecoveryState()

            Task { @MainActor [weak self] in
                await self?.sendLiveSnapshot(
                    stateOverride: .ending,
                    force: true
                )
            }

            finishWorkout(at: date)

        default:
            break
        }
    }

    /// Keep the original recovery journal on a real HealthKit collection
    /// or finish failure, but clear preflight-only phantom checkpoints.
    private func reconcileCheckpointAfterFailure() {
        let hkState = workoutSession?.state
        let hkStartedOrEnded =
            hkState == .running || hkState == .paused ||
            hkState == .stopped || hkState == .ended
        if ATHLTHWatchWorkoutFailureRecoveryPolicy.shouldRetainCheckpoint(
            hasBuilder: workoutBuilder != nil,
            hasOriginalStart: startedAt != nil,
            healthKitStartedOrEnded: hkStartedOrEnded
        ) {
            persistWorkoutRecoveryState()
        } else {
            clearPersistedWorkoutState()
        }
    }

    private func fail(
        message: String
    ) {
        stopTimer()
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        cancelMirrorConnection()
        errorMessage = message
        publishState(.failed(message))
        WatchHomeAssistantBridge.shared
            .workoutStopped()
        reconcileCheckpointAfterFailure()

        Task { @MainActor [weak self] in
            await self?.sendLiveSnapshot(
                stateOverride: .failed,
                force: true
            )
        }
    }

    private func fail(_ error: Error) {
        stopTimer()
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        cancelMirrorConnection()
        errorMessage = error.localizedDescription
        publishState(.failed(error.localizedDescription))
        WatchHomeAssistantBridge.shared
            .workoutStopped()
        reconcileCheckpointAfterFailure()

        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.sendLiveSnapshot(
                stateOverride: .failed,
                force: true
            )
        }
    }

    private func endCoachPlaybackPeriod() {
        coachCueQueue.reset()
        countdownPriorityEndsAt = nil
        countdownNumberKey = nil
        guidancePriorityGate.reset()
        pendingWatchCoachReplay = nil
        pendingLocalCoachEvent = nil
        audioCoachActivationGeneration = UUID()
        audioCoachActivationTask?.cancel()
        audioCoachActivationTask = nil
        speechSynthesizer.stopSpeaking(at: .immediate)
        deactivateAudioCoachAudioSession()
    }

    private func publishState(_ newState: WatchWorkoutState) {
        if newState != .running && newState != .paused && newState != .preparing {
            cancelMirrorConnection()
        }
        if state != newState {
            switch newState {
            case .paused, .ending, .completed, .failed:
                endCoachPlaybackPeriod()
            case .running where state == .paused:
                endCoachPlaybackPeriod()
            default:
                break
            }
        }
        publish {
            self.state = newState
        }
        reportWorkoutActivityStateToPhone(
            newState
        )
    }

    private func publish(
        _ changes: () -> Void
    ) {
        changes()
    }
}

extension WatchWorkoutManager:
    AVSpeechSynthesizerDelegate {

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didStart utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let pending = self.pendingLocalCoachEvent,
               pending.utterance === utterance {
                self.pendingLocalCoachEvent = nil
                if self.coachEventLedger.canDeliver(pending.event) {
                    self.coachEventLedger.didDeliver(pending.event)
                    self.reportWatchSpokenEventAttempt(pending.event)
                }
            }
            if let replay = self.pendingWatchCoachReplay,
               replay.utterance === utterance,
               replay.generation == self.audioCoachActivationGeneration {
                self.pendingWatchCoachReplay = nil
                self.confirmWatchCoachReplay(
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
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.motionHeadQuestion?.utterance === utterance,
               self.motionHeadQuestion?.generation == self.audioCoachActivationGeneration {
                self.motionHeadQuestion?.finished = true
            }
            if let pending = self.pendingLocalCoachEvent,
               pending.utterance === utterance {
                self.pendingLocalCoachEvent = nil
                if self.coachEventLedger.canDeliver(pending.event) {
                    self.coachEventLedger.didDeliver(pending.event)
                    self.reportWatchSpokenEventAttempt(pending.event)
                }
            }
            if let replay = self.pendingWatchCoachReplay,
               replay.utterance === utterance,
               replay.generation == self.audioCoachActivationGeneration {
                self.pendingWatchCoachReplay = nil
                self.confirmWatchCoachReplay(
                    replay.text, priority: replay.priority,
                    remember: replay.remember
                )
            }
            if self.pendingLocalCoachEvent?.utterance === utterance {
                self.pendingLocalCoachEvent = nil
            }
            guard !self.speechSynthesizer.isSpeaking,
                  self.audioCoachActivationTask == nil
            else {
                return
            }

            self.audioCoachSpeechWatchdog?.cancel()
            self.audioCoachSpeechWatchdog = nil
            self.guidancePriorityGate
                .voiceDidFinish()
            self.deactivateAudioCoachAudioSession()
            self.deliverNextQueuedCoachCue()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.motionHeadQuestion?.utterance === utterance { self.motionHeadQuestion = nil }
            if self.pendingWatchCoachReplay?.utterance === utterance {
                self.pendingWatchCoachReplay = nil
            }
            if self.pendingLocalCoachEvent?.utterance === utterance {
                self.pendingLocalCoachEvent = nil
            }
            guard !self.speechSynthesizer.isSpeaking,
                  self.audioCoachActivationTask == nil
            else {
                return
            }

            self.audioCoachSpeechWatchdog?.cancel()
            self.audioCoachSpeechWatchdog = nil
            self.guidancePriorityGate
                .voiceDidFinish()
            self.deactivateAudioCoachAudioSession()
            self.deliverNextQueuedCoachCue()
        }
    }
}

extension WatchWorkoutManager:
    HKWorkoutSessionDelegate {

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        let rawState = toState.rawValue
        let callbackIdentity = ObjectIdentifier(workoutSession)

        Task { @MainActor [weak self] in
            guard let self,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: self.workoutSession.map {
                          ObjectIdentifier($0)
                      },
                      incomingSession: callbackIdentity
                  ),
                  let state =
                    HKWorkoutSessionState(
                        rawValue: rawState
                    )
            else {
                return
            }

            self.handleWorkoutSessionState(
                state,
                date: date
            )
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didGenerate event: HKWorkoutEvent
    ) {
        let rawType =
            event.type.rawValue
        let callbackIdentity = ObjectIdentifier(workoutSession)

        Task { @MainActor [weak self] in
            guard let self,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: self.workoutSession.map {
                          ObjectIdentifier($0)
                      },
                      incomingSession: callbackIdentity
                  ),
                  let type =
                    HKWorkoutEventType(
                        rawValue: rawType
                    )
            else {
                return
            }

            self.handleSystemWorkoutEvent(
                type
            )
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didFailWithError error: Error
    ) {
        let message = error.localizedDescription
        let callbackIdentity = ObjectIdentifier(workoutSession)

        Task { @MainActor [weak self] in
            guard let self,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: self.workoutSession.map {
                          ObjectIdentifier($0)
                      },
                      incomingSession: callbackIdentity
                  ), self.state != .completed,
                  self.completedResult == nil else { return }
            self.fail(message: message)
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didDisconnectFromRemoteDeviceWithError error: Error?
    ) {
        let callbackIdentity = ObjectIdentifier(workoutSession)
        Task { @MainActor [weak self] in
            guard let self, let session = self.workoutSession,
                  ObjectIdentifier(session) == callbackIdentity,
                  self.canConnectMirror(session), self.mirroringActive else { return }
            self.mirroringActive = false
            self.iPhoneVoiceLease.reset()
            self.lastCoachMirrorInvitationSentAt = nil
            self.scheduleMirrorConnection(session, delayed: true)
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didReceiveDataFromRemoteWorkoutSession
            data: [Data]
    ) {
        let callbackIdentity = ObjectIdentifier(workoutSession)
        Task { @MainActor [weak self] in
            guard let self,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: self.workoutSession.map {
                          ObjectIdentifier($0)
                      },
                      incomingSession: callbackIdentity
                  ) else { return }

            for payload in data {
                if let clock = try? JSONDecoder().decode(WatchSharedClockNotice.self, from: payload) {
                    if (self.state == .running || self.state == .paused),
                       clock.matches(owner: self.workoutOwnerID, workout: self.universalWorkoutID, start: self.startedAt),
                       self.lastSharedClockNotice.map({ $0.workoutID != clock.workoutID || $0.sentAt < clock.sentAt }) ?? true {
                        self.lastSharedClockNotice = clock
                        if let exited = self.lastLocallyExitedSharedClock,
                           clock.roomID == exited.roomID, clock.clockID == exited.clockID,
                           clock.ownerID == exited.ownerID, clock.workoutID == exited.workoutID {
                            self.sharedClockNotice = nil
                            if clock.visible(at: Date()) { self.relaySharedClockExit(exited) }
                        } else {
                            self.sharedClockNotice = clock.clockID == nil ? nil : clock
                        }
                    }
                    continue
                }
                if let notice = try? JSONDecoder().decode(WatchSharedReactionNotice.self, from: payload) {
                    if (self.state == .running || self.state == .paused),
                       notice.matches(owner: self.workoutOwnerID, workout: self.universalWorkoutID, start: self.startedAt),
                       self.lastSharedReactionNoticeID != notice.id,
                       self.lastSharedReactionNoticeAt.map({ Date().timeIntervalSince($0) >= 4 }) ?? true {
                        self.lastSharedReactionNoticeID = notice.id
                        self.lastSharedReactionNoticeAt = Date()
                        self.sharedReactionNotice = notice
                        WKInterfaceDevice.current().play(.click)
                    }
                    continue
                }
                if let receipt = try? JSONDecoder().decode(
                    ATHLTHCoachDeliveryReceipt.self,
                    from: payload
                ) {
                    if receipt.isValid(for: self.startedAt) {
                        self.coachEventLedger.noteCompanionDelivery(
                            id: receipt.deliveryID
                        )
                    }
                    continue
                }

                if let offer = try? JSONDecoder().decode(
                    ATHLTHAudioCoachLeaseOffer.self,
                    from: payload
                ) {
                    let eligible =
                        self.mirroringActive &&
                        !self.speechSynthesizer.isSpeaking &&
                        self.audioCoachActivationTask == nil &&
                        self.audioCoachConfiguration.enabled &&
                        self.audioCoachConfiguration
                            .shouldPreferIPhoneAudioWhenReachable &&
                        self.audioCoachConfiguration
                            .shouldUseAcknowledgedVoiceLease &&
                        (self.kind == .running ||
                         self.kind == .walking ||
                         (self.kind == .strength &&
                          self.audioCoachConfiguration.outputPreference != nil)) &&
                        self.isActive

                    if let acknowledgement =
                        self.iPhoneVoiceLease.grant(
                            offer: offer,
                            workoutStartedAt: self.startedAt,
                            eligible: eligible
                        ),
                       let session = self.workoutSession,
                       let response = try? JSONEncoder()
                           .encode(acknowledgement) {
                        Task { @MainActor in
                            try? await session.sendToRemoteWorkoutSession(
                                data: response
                            )
                        }
                    }
                    continue
                }

                guard
                    let command =
                        try? JSONDecoder().decode(
                            WatchWorkoutMirrorCommand.self,
                            from: payload
                        )
                else {
                    continue
                }

                // The command's transport belongs to a specific HK session,
                // but queued commands may still outlive its original workout.
                // Match BOTH the original UUID and startedAt before any
                // mutating action, including pause/end and treadmill changes.
                guard ATHLTHWatchMirrorCommandAdmission.permits(
                    command,
                    currentStartedAt: self.startedAt,
                    currentWorkoutID: self.universalWorkoutID
                ) else { continue }

                switch command.command {
                case .returnToStart:
                    // This can arrive delayed after a reconnect. It must
                    // never redirect a later workout or an older session.
                    if let requested = command.workoutStartedAt,
                       let startedAt = self.startedAt,
                       abs(requested.timeIntervalSince(startedAt)) < 5 {
                        self.startReturnToRouteStart()
                    }
                case .end:
                    self.end()
                case .discard:
                    if let id = command.universalWorkoutID {
                        self.discardFromPhone(requestedID: id)
                    }
                case .discardShort:
                    if let id = command.universalWorkoutID {
                        self.discardShortWorkout(requestedID: id)
                    }
                case .pause:
                    self.pause()
                case .resume:
                    self.resume()
                case .setTreadmillIncline:
                    if let value = command.treadmillInclinePercent {
                        self.setTreadmillInclinePercent(value)
                    }
                case .setTreadmillBeltSpeed:
                    if let value = command.manualBeltSpeedKilometersPerHour,
                       let requested = command.workoutStartedAt,
                       let activeStart = self.startedAt,
                       abs(requested.timeIntervalSince(activeStart)) < 5 {
                        self.setBeltSpeedKilometersPerHour(value)
                    }
                case .setTreadmillTargetPace:
                    if let value = command.treadmillTargetPaceSecondsPerKilometer,
                       let requested = command.workoutStartedAt,
                       let activeStart = self.startedAt,
                       abs(requested.timeIntervalSince(activeStart)) < 5 {
                        self.setTreadmillTargetPaceSecondsPerKilometer(value)
                    }
                case .advanceRunningStep:
                    if let requestedStart = command.workoutStartedAt,
                       let activeStart = self.startedAt,
                       abs(requestedStart.timeIntervalSince(activeStart)) < 5,
                       let expected = command.expectedRunningStepIndex,
                       expected == self.structuredStepIndex,
                       self.currentStructuredRunningStep != nil {
                        if command.startMainAfterWarmup == true {
                            if self.awaitingMainStart {
                                self.advanceStructuredRunningWorkoutManually()
                            }
                        } else if !self.awaitingMainStart {
                            self.advanceStructuredRunningWorkoutManually()
                        }
                    }
                case .appendRunningWorkout:
                    if command.beginLiveExercisePause == true {
                        // Compatibility: an earlier client used this command
                        // for its top pause button. Pause the actual recording.
                        if command.expectedRunningStepIndex == self.structuredStepIndex {
                            self.pause()
                        }
                    } else if command.beginLiveExerciseTransition == true {
                        self.beginLiveExerciseTransition(expectedIndex: command.expectedRunningStepIndex)
                    } else if let part = command.runningWorkoutToAppend {
                        self.appendRunningPart(
                            part,
                            startNow: command.runningWorkoutStartImmediately ?? false,
                            commandID: command.commandID,
                            requestedWorkoutStart: command.workoutStartedAt
                        )
                    }
                }
            }
        }
    }
}

extension WatchWorkoutManager:
    HKLiveWorkoutBuilderDelegate {

    nonisolated func workoutBuilderDidCollectEvent(
        _ workoutBuilder: HKLiveWorkoutBuilder
    ) {}

    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf
            collectedTypes: Set<HKSampleType>
    ) {
        let identifiers =
            Set(
                collectedTypes.map(
                    \.identifier
                )
            )
        let callbackIdentity = ObjectIdentifier(workoutBuilder)

        Task { @MainActor [weak self] in
            guard let self,
                  let builder = self.workoutBuilder,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: ObjectIdentifier(builder),
                      incomingSession: callbackIdentity
                  )
            else {
                return
            }

            let previousPulseSample = self.coachHeartRateSampleAt
            self.updateStatistics(
                identifiers: identifiers,
                builder: builder
            )
            // A new actual pulse sample is eligible for the next throttled
            // mirror send immediately, rather than waiting for a timer tick.
            if self.state == .running, self.coachHeartRateSampleAt != previousPulseSample {
                await self.sendLiveSnapshot()
            }
        }
    }
}

extension WatchWorkoutManager:
    CLLocationManagerDelegate {

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations
            locations: [CLLocation]
    ) {
        let samples =
            locations
                .filter {
                    $0.horizontalAccuracy >= 0 &&
                    $0.horizontalAccuracy <= 50
                }
                .map(WatchLocationSample.init)

        guard !samples.isEmpty else {
            return
        }

        Task { @MainActor [weak self] in
            self?.handleLocationSamples(
                samples
            )
        }
    }

    nonisolated func
        locationManagerDidChangeAuthorization(
            _ manager: CLLocationManager
        ) {
        let authorized =
            manager.authorizationStatus
                == .authorizedWhenInUse ||
            manager.authorizationStatus
                == .authorizedAlways

        guard authorized else {
            return
        }

        Task { @MainActor [weak self] in
            guard let self,
                  self.state == .running
            else {
                return
            }

            if self.usesOutdoorGPS {
                self.locationManager
                    .allowsBackgroundLocationUpdates =
                    true
                // The initial call can happen while the permission sheet is
                // unresolved. Starting again here makes outdoor tracking
                // deterministic after authorization changes.
                self.locationManager.startUpdatingLocation()
            } else if self.kind == .strength {
                self.locationManager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        let message =
            ATHLTHLocalization.choose(english: "Location: \(error.localizedDescription)", norwegian: "Posisjon: \(error.localizedDescription)")

        Task { @MainActor [weak self] in
            self?.errorMessage = message
        }
    }
}

private extension WatchWorkoutManager {
    func handleLocationSamples(
        _ samples: [WatchLocationSample]
    ) {
        // The map keeps following a paused runner. Nothing is recorded.
        if manualPauseActive, state == .paused, !finishing, plannedRoute != nil,
           let location = samples.last?.makeLocation(), location.horizontalAccuracy <= 30,
           abs(location.timestamp.timeIntervalSinceNow) <= 10 {
            publishRouteNavigationPositionIfNeeded(
                location: location, nearestPointIndex: routeNavigationNearestPointIndex ?? 0)
            return
        }
        guard let startedAt, !finishing, !manualPauseActive,
              state == .running || (state == .paused && automaticPauseActive) else { return }
        let now = Date()
        let filtered = samples.map { $0.makeLocation() }.filter {
            ATHLTHOutdoorFixPolicy.accepts($0, since: max(startedAt, outdoorResumeDate ?? startedAt),
                now: now, previous: nil, accuracyLimit: 50, gap: 20)
        }

        guard !filtered.isEmpty else {
            return
        }

        if kind == .strength {
            if let bestLocation =
                filtered.min(
                    by: {
                        $0.horizontalAccuracy <
                        $1.horizontalAccuracy
                    }
                ) {
                workoutLocation = bestLocation
                attachWorkoutLocationMetadataIfPossible()
            }
            // A regular strength workout never records a GPS route.
            // During outdoor hybrid, route samples only belong to the
            // currently active run; no second HealthKit workout is created.
            guard ATHLTHHybridOutdoorRoutePolicy.mayCaptureStrengthRoute(
                isOutdoor: usesOutdoorGPS,
                isEmbeddedRunningInterval:
                    strengthSession?.isEmbeddedRunningInterval == true,
                isResting: strengthSession?.isResting == true,
                isExerciseComplete:
                    strengthSession?.currentExerciseComplete == true,
                isWorkoutRunning: state == .running,
                isAutomaticallyPaused: automaticPauseActive
            ) else { return }
        }

        // Treadmill sessions must not consume GPS points, pace or auto-pause.
        guard usesOutdoorGPS else { return }

        var orderedLocations: [CLLocation] = []
        let detectPauses = automaticPauseEnabled &&
            ATHLTHWorkoutHealthKitContinuityPolicy.mayAutoPause(
                kind: kind, hasStructuredIntervals: structuredRunningWorkout != nil)
        for location in filtered.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard ATHLTHOutdoorFixPolicy.accepts(location, since: startedAt, now: now,
                previous: orderedLocations.last ?? lastAcceptedOutdoorLocation,
                accuracyLimit: 50, gap: 20, checkRunningSpeed: kind == .running || kind == .walking || kind == .strength)
            else { continue }
            if kind == .running { collectIndoorProbe(location) }
            if detectPauses, let action = autoPauseDetector.evaluate(location, walking: kind == .walking) {
                switch action {
                case .pause: triggerAutomaticPause()
                case .resume: triggerAutomaticResume()
                }
                // A queued batch must never bridge a pause or include samples
                // from before HealthKit has confirmed the resume.
                break
            }
            guard state == .running, !automaticPauseActive else { continue }
            recordFallbackDistance(using: location)
            orderedLocations.append(location)
        }
        guard let latest = orderedLocations.last else { return }

        capturedRouteLocations
            .append(
                contentsOf:
                    orderedLocations
            )
        compactCapturedRouteIfNeeded()

        routeBuilder?.insertRouteData(
            orderedLocations
        ) { [weak self] success, error in
            guard !success,
                  let error
            else {
                return
            }

            let message =
                ATHLTHLocalization.choose(english: "GPS route update failed: \(error.localizedDescription)", norwegian: "GPS-ruten kunne ikke oppdateres: \(error.localizedDescription)")

            Task { @MainActor [weak self] in
                self?.errorMessage = message
            }
        }

        updateOutdoorMetrics(using: latest)
        announcePassedPlace(at: latest)

        for location in orderedLocations {
            appendRenderedRoutePointIfNeeded(
                location
            )
        }
    }

    /// Said now or not at all, so a place is never read out after it is passed.
    /// The Watch finds the place; whichever device owns the voice says it.
    func announcePassedPlace(at location: CLLocation) {
        guard audioCoachConfiguration.enabled, !coachSpeechPaused, state == .running,
              audioCoachConfiguration.smartPrompts?.announcePassedPlaces == true,
              let startedAt else { return }
        if passedPlaceWorkoutStart != startedAt {
            passedPlaceWorkoutStart = startedAt
            passedPlaceTracker = ATHLTHPassedPlaceTracker()
            passedPlaceProvider.reset()
        }
        let norwegian: Bool
        switch audioCoachConfiguration.language {
        case .norwegian: norwegian = true
        case .english: norwegian = false
        case .system:
            norwegian = ["no", "nb", "nn"].contains(
                Locale.autoupdatingCurrent.language.languageCode?.identifier.lowercased() ?? ""
            )
        }
        passedPlaceProvider.refresh(around: location, norwegian: norwegian)

        let preferred = audioCoachConfiguration.smartPrompts?.passedPlacesHighPriority == true
        guard !speechSynthesizer.isSpeaking, audioCoachActivationTask == nil,
              countdownPriorityEndsAt.map({ Date() >= $0 }) ?? true,
              preferred || (coachCueQueue.heldRoutine.isEmpty &&
                            guidancePriorityGate.allowsRoutine(isSpeaking: false) &&
                            !readoutIsImminent)
        else { return }
        guard let found = passedPlaceTracker.candidate(
            among: passedPlaceProvider.places,
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
            courseDegrees: location.course, speedMetersPerSecond: location.speed,
            accuracyMeters: location.horizontalAccuracy,
            amount: audioCoachConfiguration.smartPrompts?.resolvedPassedPlacesAmount ?? .all
        ) else { return }
        let text = found.side.phrase(
            name: found.place.name, norwegian: norwegian, farSight: found.place.isFarSight
        )

        if shouldSpeakLocally(priority: .routineCoach) {
            speak(
                text, priority: .routineCoach,
                event: ATHLTHCoachEvent(
                    kind: .routineMilestone, key: "passed-place:\(found.place.id)",
                    priority: .routineCoach, validFor: 5, preferred: preferred
                ),
                rememberForReplay: false
            )
            if speechSynthesizer.isSpeaking || audioCoachActivationTask != nil {
                passedPlaceTracker.markMentioned(found.place)
            }
        } else if mirroringActive, let session = workoutSession {
            let cue = ATHLTHStrengthMirroredCoachCue(
                id: UUID(), workoutStartedAt: startedAt, sentAt: Date(),
                text: text, priority: .routineCoach, onlyNow: true
            )
            guard cue.isValid(for: startedAt),
                  let payload = try? JSONEncoder().encode(cue) else { return }
            passedPlaceTracker.markMentioned(found.place)
            Task { try? await session.sendToRemoteWorkoutSession(data: payload) }
        }
    }

    /// Leaves room for a distance or time readout that is just about due.
    private var readoutIsImminent: Bool {
        if audioCoachConfiguration.distanceIntervalMeters != nil,
           let next = nextDistanceAnnouncementMeters, next - distanceMeters < 25 {
            return true
        }
        if audioCoachConfiguration.timeIntervalSeconds != nil,
           let next = nextTimeAnnouncementSeconds, next - elapsedTime < 7 {
            return true
        }
        return false
    }

    func compactCapturedRouteIfNeeded() {
        guard capturedRouteLocations.count >
                6_000
        else {
            return
        }

        let count = capturedRouteLocations.count
        capturedRouteLocations = capturedRouteLocations.enumerated().compactMap { index, location in
            ATHLTHWorkoutMirrorContinuity.retainsRouteCacheIndex(index, count: count)
                ? location : nil
        }
    }

    func appendRenderedRoutePointIfNeeded(
        _ location: CLLocation
    ) {
        if let previous =
                lastRenderedRouteLocation {
            let distance =
                location.distance(
                    from: previous
                )
            let interval =
                location.timestamp
                    .timeIntervalSince(
                        previous.timestamp
                    )

            guard distance >= 10 ||
                    interval >= 7
            else {
                return
            }
        }

        lastRenderedRouteLocation =
            location

        routePoints.append(
            WatchRoutePoint(
                latitude:
                    location.coordinate
                        .latitude,
                longitude:
                    location.coordinate
                        .longitude,
                altitude:
                    location.altitude,
                sequence:
                    routePoints.count
            )
        )

        guard routePoints.count > 240
        else {
            return
        }

        let count = routePoints.count
        routePoints =
            routePoints
                .enumerated()
                .compactMap { index, point in
                    ATHLTHWorkoutMirrorContinuity.retainsRouteCacheIndex(index, count: count)
                        ? point : nil
                }
                .enumerated()
                .map {
                    index,
                    point in

                    WatchRoutePoint(
                        latitude:
                            point.latitude,
                        longitude:
                            point.longitude,
                        altitude:
                            point.altitude,
                        sequence: index
                    )
                }
    }

    func recordFallbackDistance(
        using location: CLLocation
    ) {
        guard state == .running,
              usesOutdoorGPS,
              (kind == .running || kind == .walking ||
                (kind == .strength &&
                 ATHLTHHybridOutdoorRoutePolicy.mayCaptureStrengthRoute(
                     isOutdoor: usesOutdoorGPS,
                     isEmbeddedRunningInterval:
                         strengthSession?.isEmbeddedRunningInterval == true,
                     isResting: strengthSession?.isResting == true,
                     isExerciseComplete:
                         strengthSession?.currentExerciseComplete == true,
                     isWorkoutRunning: state == .running,
                     isAutomaticallyPaused: automaticPauseActive
                 )))
        else {
            return
        }

        if !automaticPauseActive {
            coachElevation.observe(location)
        }
        defer {
            lastAcceptedOutdoorLocation = location
        }

        guard let previous = lastAcceptedOutdoorLocation else {
            return
        }

        let interval =
            location.timestamp.timeIntervalSince(
                previous.timestamp
            )

        guard interval > 0,
              interval <= 20
        else {
            return
        }

        let delta = location.distance(from: previous)
        let maximumReasonableDelta =
            max(45, interval * 12)

        guard delta.isFinite,
              delta >= 0,
              delta <= maximumReasonableDelta
        else {
            return
        }

        gpsFallbackDistanceMeters += delta

        let healthDistanceIsFresh =
            healthKitDistanceLastUpdatedAt.map {
                Date().timeIntervalSince($0) < 8
            } ?? false

        guard !healthDistanceIsFresh else {
            return
        }

        publish {
            self.distanceMeters = max(
                self.healthKitDistanceMeters,
                self.gpsFallbackDistanceMeters
            )
        }
        recordRollingKilometerPace()
    }

    func attachWorkoutLocationMetadataIfPossible() {
        guard kind == .strength,
              !workoutLocationMetadataAttached,
              let location = workoutLocation,
              let builder = workoutBuilder
        else {
            return
        }

        workoutLocationMetadataAttached = true

        builder.addMetadata([
            ATHLTHWorkoutMetadataKey
                .locationLatitude:
                    location.coordinate.latitude,
            ATHLTHWorkoutMetadataKey
                .locationLongitude:
                    location.coordinate.longitude,
            ATHLTHWorkoutMetadataKey
                .locationHorizontalAccuracy:
                    location.horizontalAccuracy
        ]) { [weak self] success, error in
            guard !success,
                  let error
            else {
                return
            }

            let message =
                ATHLTHLocalization.choose(english: "Workout location could not be saved: \(error.localizedDescription)", norwegian: "Stedet for økten kunne ikke lagres: \(error.localizedDescription)")

            Task { @MainActor [weak self] in
                guard let self else {
                    return
                }

                self.workoutLocationMetadataAttached =
                    false
                self.errorMessage = message
            }
        }
    }
}

enum WatchWorkoutError: LocalizedError {
    case accountSetupRequired
    case healthDataUnavailable
    case workoutAuthorizationDenied
    case collectionCouldNotStart
    case collectionCouldNotEnd
    case workoutCouldNotSave

    var errorDescription: String? {
        switch self {
        case .accountSetupRequired:
            return ATHLTHLocalization.choose(
                english: "Open ATHLTH on your paired iPhone to finish account setup. Then you can train without your iPhone nearby.",
                norwegian: "Åpne ATHLTH på den sammenkoblede iPhonen for å fullføre kontooppsettet. Deretter kan du trene uten iPhone i nærheten.")
        case .healthDataUnavailable:
            return ATHLTHLocalization.choose(english: "HealthKit isn't available on this Apple Watch.", norwegian: "Apple Health er ikke tilgjengelig på denne klokken.")
        case .workoutAuthorizationDenied:
            return ATHLTHLocalization.choose(english: "Allow ATHLTH to save workouts in Health on Apple Watch, then try again.", norwegian: "La ATHLTH lagre økter i Helse på Apple Watch, og prøv igjen.")
        case .collectionCouldNotStart:
            return ATHLTHLocalization.choose(english: "ATHLTH couldn't start workout data collection.", norwegian: "ATHLTH kunne ikke starte registreringen av økten.")
        case .collectionCouldNotEnd:
            return ATHLTHLocalization.choose(english: "ATHLTH couldn't finish workout data collection.", norwegian: "ATHLTH kunne ikke avslutte registreringen av økten.")
        case .workoutCouldNotSave:
            return ATHLTHLocalization.choose(english: "ATHLTH couldn't save the workout to Apple Health.", norwegian: "ATHLTH kunne ikke lagre økten i Apple Health.")
        }
    }
}
