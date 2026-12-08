import CoreLocation
import MapKit
import SwiftUI

@MainActor
private final class QuickStartRouteLocationProbe:
    NSObject,
    ObservableObject,
    CLLocationManagerDelegate
{
    @Published private(set)
    var location: CLLocation?

    private let manager =
        CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy =
            kCLLocationAccuracyHundredMeters
    }

    func refresh() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager
                .requestWhenInUseAuthorization()

        case .authorizedAlways,
             .authorizedWhenInUse:
            manager.requestLocation()

        default:
            break
        }
    }

    nonisolated func
        locationManagerDidChangeAuthorization(
            _ manager: CLLocationManager
        ) {
        guard manager.authorizationStatus ==
                .authorizedAlways ||
                manager.authorizationStatus ==
                .authorizedWhenInUse
        else {
            return
        }

        manager.requestLocation()
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations
            locations: [CLLocation]
    ) {
        let validLocations =
            locations.filter {
                $0.horizontalAccuracy >= 0
            }

        guard let location =
                validLocations.min(
                    by: {
                        $0.horizontalAccuracy <
                            $1.horizontalAccuracy
                    }
                )
        else {
            return
        }

        Task { @MainActor [weak self] in
            self?.location = location
        }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {}
}

struct AudioCoachDraft {
    var standardActivity: ATHLTHCoachStandardActivity? = nil
    var strengthCues: StrengthAudioCoachConfiguration? = nil
    // New workouts start with the simple coach enabled unless the athlete's
    // saved default explicitly opts out.
    var enabled = true
    var distanceTriggerEnabled = true
    var timeTriggerEnabled = false
    var distanceIntervalKilometers = 1.0
    var timeIntervalMinutes = 10
    /// Preserve precise 15-second to 120-minute Watch cadence.
    var timeIntervalSeconds = 600
    // Existing rules and motivation engine are shared with Settings and Watch.
    // Per-workout selections are snapshots, never edits to the saved preset.
    var customRules: [ATHLTHAudioCoachRule] = []
    var coachGroups: [ATHLTHAudioCoachGroup] = []
    var smartPrompts = ATHLTHAudioCoachSmartSettings()

    var announceDistance = true
    var announceElapsedTime = true
    var announceAveragePace = true
    var announceClockTime = false
    var announceHeartRate = false

    var announceRemainingRouteDistance = true
    var announceEstimatedRemainingRouteTime = true

    var announceCurrentWorkoutStep = true
    var announceRemainingStepTime = true
    var announceRemainingStepDistance = true
    var duckOtherAudio = true
    var muteOtherAudio = false
    var voiceIdentifier: String? = nil
    var speechRate: Double = 0.48
    var speechVolume: Double = 1.0
    var speechStyle: ATHLTHCoachSpeechStyle = .balanced
    var announceWorkoutStart = true
    var announcePauseResume = true
    var announceWorkoutComplete = true
    var guidanceQuietPeriodSeconds:
        TimeInterval = 10

    var language: WatchAudioCoachLanguage = .system

    init() {
        smartPrompts.motivationEnabled = true
        smartPrompts.motivationIntervalSeconds = 180
    }

    /// Explicitly resets content, but retains language, chosen voice and
    /// music volume/ducking; never silently discards a saved global profile.
    mutating func applySimpleAudioCoach() {
        enabled = true
        distanceTriggerEnabled = true
        timeTriggerEnabled = false
        distanceIntervalKilometers = 1.0
        timeIntervalMinutes = 10
        timeIntervalSeconds = 600
        customRules = []
        coachGroups = []
        announceDistance = true
        announceElapsedTime = true
        announceAveragePace = true
        announceClockTime = false
        announceHeartRate = false
        announceRemainingRouteDistance = false
        announceEstimatedRemainingRouteTime = false
        announceCurrentWorkoutStep = false
        announceRemainingStepTime = false
        announceRemainingStepDistance = false
        announceWorkoutStart = true
        announcePauseResume = true
        announceWorkoutComplete = true
        smartPrompts.motivationEnabled = true
        smartPrompts.motivationIntervalSeconds = 180
        smartPrompts.randomEncouragementEnabled = false
        smartPrompts.contextualFeedbackEnabled = false
        smartPrompts.announceCurrentHeartRateZone = false
        smartPrompts.customEncouragements = []
        smartPrompts.landmarks = []
        // Switching from a complex profile back to Standard must truly
        // remove every advanced trigger; do not keep invisible Watch rules.
        smartPrompts.maximumHeartRateBPM = nil
        smartPrompts.preferredHeartRateZone = nil
        smartPrompts.measuredZoneAnnouncementIntervalSeconds = nil
        smartPrompts.targetZoneVoiceAlertsEnabled = nil
        smartPrompts.confirmWhenBackInZone = nil
        smartPrompts.coachingMode = .automatic
        smartPrompts.strongStartDurationSeconds = nil
        smartPrompts.pushWhenBelowTargetZone = nil
        smartPrompts.pushWhenBelowTargetPace = nil
        smartPrompts.pushOnUnexpectedPaceDrop = nil
        smartPrompts.paceDropThresholdPercent = nil
        smartPrompts.adaptiveCooldownSeconds = nil
        smartPrompts.talkFrequency = nil
    }

    /// One-tap announcement template. A complete distance/time/pulse cue
    /// is one rule and can be edited as a group later.
    @discardableResult
    mutating func addKilometerMetricsBundle() -> Bool {
        guard customRules.count < 20 else { return false }
        enabled = true
        let alreadyExists = customRules.contains {
            $0.trigger == .distance && $0.validatedInterval == 1_000 &&
            $0.selectedMetrics == [.distance, .elapsedTime, .heartRate]
        }
        // The combined 1 km rule replaces the standard 1 km cue.
        // Otherwise both are scheduled and the athlete hears duplicates.
        distanceTriggerEnabled = false
        guard !alreadyExists else { return false }
        customRules.append(ATHLTHAudioCoachRule(
            trigger: .distance,
            metric: .distance,
            interval: 1_000,
            additionalMetrics: [.elapsedTime, .heartRate]
        ))
        return true
    }

    /// Preserve voice, language, music routing and per-workout session data.
    var experiencePreset: ATHLTHCoachExperiencePreset? {
        guard enabled else { return nil }
        return ATHLTHCoachExperiencePreset.allCases.first { preset in
            ATHLTHCoachContentLevel.matching(configuration()) == preset.contentLevel
                && distanceTriggerEnabled
                && !timeTriggerEnabled
                && abs(distanceIntervalKilometers - preset.distanceIntervalKilometers) < 0.001
        }
    }

    mutating func applyExperience(_ preset: ATHLTHCoachExperiencePreset) {
        enabled = true
        let values = preset.contentLevel.applying(to: configuration())
        announceDistance = values.announceDistance
        announceElapsedTime = values.announceElapsedTime
        announceAveragePace = values.announceAveragePace
        announceClockTime = values.announceClockTime
        announceHeartRate = values.announceHeartRate
        announceRemainingRouteDistance = values.announceRemainingRouteDistance
        announceEstimatedRemainingRouteTime = values.announceEstimatedRemainingRouteTime
        announceCurrentWorkoutStep = values.announceCurrentWorkoutStep
        announceRemainingStepTime = values.announceRemainingStepTime
        announceRemainingStepDistance = values.announceRemainingStepDistance
        announceWorkoutStart = values.shouldAnnounceWorkoutStart
        announcePauseResume = values.shouldAnnouncePauseResume
        announceWorkoutComplete = values.shouldAnnounceWorkoutComplete
        distanceTriggerEnabled = true
        timeTriggerEnabled = false
        distanceIntervalKilometers = preset.distanceIntervalKilometers
    }

    @MainActor
    mutating func load(from settings: AppSettingsStore, standardActivity: ATHLTHCoachStandardActivity? = nil) {
        self.standardActivity = standardActivity
        if let standardActivity {
            load(configuration: settings.activityStandard(standardActivity))
            return
        }
        strengthCues = nil
        // The user can turn off the coach in global Settings. Fresh Quick
        // sessions inherit that explicit choice, defaulting to on otherwise.
        enabled = settings.audioCoachEnabledByDefault
        distanceTriggerEnabled =
            settings.audioCoachDistanceTriggerEnabled
        timeTriggerEnabled =
            settings.audioCoachTimeTriggerEnabled
        distanceIntervalKilometers =
            settings.audioCoachDistanceIntervalKilometers
        timeIntervalMinutes =
            settings.audioCoachTimeIntervalMinutes
        timeIntervalSeconds = min(max(settings.audioCoachTimeIntervalSeconds, 15), 7_200)
        customRules = settings.audioCoachCustomRules
        coachGroups = settings.audioCoachGroups
        smartPrompts = settings.audioCoachSmartSettings
        announceDistance =
            settings.audioCoachAnnounceDistance
        announceElapsedTime =
            settings.audioCoachAnnounceElapsedTime
        announceAveragePace =
            settings.audioCoachAnnounceAveragePace
        announceClockTime =
            settings.audioCoachAnnounceClockTime
        announceHeartRate =
            settings.audioCoachAnnounceHeartRate
        announceRemainingRouteDistance =
            settings.audioCoachAnnounceRemainingRouteDistance
        announceEstimatedRemainingRouteTime =
            settings.audioCoachAnnounceEstimatedRemainingRouteTime
        announceCurrentWorkoutStep =
            settings.audioCoachAnnounceCurrentWorkoutStep
        announceRemainingStepTime =
            settings.audioCoachAnnounceRemainingStepTime
        announceRemainingStepDistance =
            settings.audioCoachAnnounceRemainingStepDistance
        duckOtherAudio =
            settings.audioCoachDuckOtherAudio
        muteOtherAudio = settings.audioCoachMuteOtherAudio
        voiceIdentifier =
            settings.audioCoachVoiceIdentifier
        speechRate =
            settings.audioCoachSpeechRate
        speechVolume =
            settings.audioCoachSpeechVolume
        speechStyle =
            settings.audioCoachSpeechStyle
        announceWorkoutStart =
            settings.audioCoachAnnounceWorkoutStart
        announcePauseResume =
            settings.audioCoachAnnouncePauseResume
        announceWorkoutComplete =
            settings.audioCoachAnnounceWorkoutComplete
        guidanceQuietPeriodSeconds =
            TimeInterval(
                settings
                    .guidanceQuietPeriodSeconds
            )
        language = settings.audioCoachLanguage
    }

    /// Load a reusable named coach profile just for this workout.
    /// Voice configuration, event wording and delivery stay in the same
    /// existing shared Audio Coach engines.
    mutating func load(profile: ATHLTHAudioCoachProfile) {
        let config = profile.configuration
        if standardActivity?.includesStrength == true || config.announceStrengthSetComplete != nil || config.announceStrengthRestCountdown != nil {
            strengthCues = .fromSharedCoach(config)
        } else {
            strengthCues = nil
        }
        enabled = true
        language = config.language
        customRules = config.customRules ?? []
        coachGroups = config.coachGroups ?? []
        smartPrompts = config.smartPrompts ?? ATHLTHAudioCoachSmartSettings()
        distanceTriggerEnabled = config.distanceIntervalMeters != nil
        distanceIntervalKilometers = (config.distanceIntervalMeters ?? 1_000) / 1_000
        timeTriggerEnabled = config.timeIntervalSeconds != nil
        timeIntervalMinutes = max(1, Int(((config.timeIntervalSeconds ?? 600) / 60).rounded()))
        timeIntervalSeconds = Int(min(max(config.timeIntervalSeconds ?? 600, 15), 7_200))
        announceDistance = config.announceDistance
        announceElapsedTime = config.announceElapsedTime
        announceAveragePace = config.announceAveragePace
        announceClockTime = config.announceClockTime
        announceHeartRate = config.announceHeartRate
        announceRemainingRouteDistance = config.announceRemainingRouteDistance
        announceEstimatedRemainingRouteTime = config.announceEstimatedRemainingRouteTime
        announceCurrentWorkoutStep = config.announceCurrentWorkoutStep
        announceRemainingStepTime = config.announceRemainingStepTime
        announceRemainingStepDistance = config.announceRemainingStepDistance
        duckOtherAudio = config.duckOtherAudio ?? true
        muteOtherAudio = config.shouldMuteOtherAudio
        guidanceQuietPeriodSeconds = config.guidanceQuietPeriodSeconds ?? 10
        voiceIdentifier = config.voiceIdentifier
        speechRate = Double(config.speechRate ?? 0.48)
        speechVolume = Double(config.speechVolume ?? 1.0)
        speechStyle = config.speechStyle ?? .balanced
        announceWorkoutStart = config.announceWorkoutStart ?? true
        announcePauseResume = config.announcePauseResume ?? true
        announceWorkoutComplete = config.announceWorkoutComplete ?? true
    }

    /// Shared by planned-workout editing, including old saved sessions.
    /// Preserve every existing setting when loading a session override.
    mutating func load(configuration config: WatchAudioCoachConfiguration) {
        load(profile: ATHLTHAudioCoachProfile(
            name: "Workout", configuration: config
        ))
        enabled = config.enabled
    }

    /// Apply just the options surfaced by the premium studio. Do not lose
    /// fuel, strength, voice lease or other settings held by older workouts.
    func applying(
        to original: WatchAudioCoachConfiguration,
        maximumHeartRateBPM: Double? = nil
    ) -> WatchAudioCoachConfiguration {
        let values = configuration(
            routeDistanceMeters: original.routeDistanceMeters,
            maximumHeartRateBPM: maximumHeartRateBPM
        )
        var saved = original
        saved.enabled = values.enabled
        saved.language = values.language
        saved.distanceIntervalMeters = values.distanceIntervalMeters
        saved.timeIntervalSeconds = values.timeIntervalSeconds
        saved.customRules = values.customRules
        saved.coachGroups = values.coachGroups
        saved.smartPrompts = values.smartPrompts
        saved.announceDistance = values.announceDistance
        saved.announceElapsedTime = values.announceElapsedTime
        saved.announceAveragePace = values.announceAveragePace
        saved.announceClockTime = values.announceClockTime
        saved.announceHeartRate = values.announceHeartRate
        saved.announceRemainingRouteDistance = values.announceRemainingRouteDistance
        saved.announceEstimatedRemainingRouteTime = values.announceEstimatedRemainingRouteTime
        saved.announceCurrentWorkoutStep = values.announceCurrentWorkoutStep
        saved.announceRemainingStepTime = values.announceRemainingStepTime
        saved.announceRemainingStepDistance = values.announceRemainingStepDistance
        saved.duckOtherAudio = values.duckOtherAudio
        saved.muteOtherAudio = values.muteOtherAudio
        saved.guidanceQuietPeriodSeconds = values.guidanceQuietPeriodSeconds
        saved.voiceIdentifier = values.voiceIdentifier
        saved.speechRate = values.speechRate
        saved.speechVolume = values.speechVolume
        saved.speechStyle = values.speechStyle
        saved.announceWorkoutStart = values.announceWorkoutStart
        saved.announcePauseResume = values.announcePauseResume
        saved.announceWorkoutComplete = values.announceWorkoutComplete
        if strengthCues != nil { saved.copyStrengthCues(from: values) }
        return saved
    }

    /// Retain authored commands when the master switch is off.
    func templateConfiguration() -> WatchAudioCoachConfiguration {
        var copy = self
        copy.enabled = true
        var value = copy.configuration()
        value.enabled = enabled
        return value
    }

    func configuration(
        routeDistanceMeters: Double? = nil,
        maximumHeartRateBPM: Double? = nil
    ) -> WatchAudioCoachConfiguration {
        var prompts = smartPrompts
        // An explicit per-workout HRmax overrides the profile estimate.
        // Otherwise use the athlete's configured maximum, never a guess.
        if prompts.maximumHeartRateBPM == nil,
           let maximumHeartRateBPM, maximumHeartRateBPM.isFinite,
           (100...240).contains(maximumHeartRateBPM) {
            prompts.maximumHeartRateBPM = maximumHeartRateBPM
        }
        // Keep standard distance/time cadence independently of custom groups.
        // For example, a new every-minute motivation rule must not disable an
        // athlete's existing every-kilometre distance/time announcement.
        // The Watch/iPhone rule schedulers already merge simultaneous events
        // and suppress duplicated metrics when a custom milestone is due.
        let standardCadenceEnabled = enabled
        var configuration = WatchAudioCoachConfiguration(
            enabled: enabled,
            language: language,
            distanceIntervalMeters:
                standardCadenceEnabled && distanceTriggerEnabled
                    ? distanceIntervalKilometers * 1_000
                    : nil,
            timeIntervalSeconds:
                standardCadenceEnabled && timeTriggerEnabled
                    ? Double(min(max(timeIntervalSeconds, 15), 7_200))
                    : nil,
            customRules: enabled && !customRules.isEmpty
                ? Array(customRules.prefix(20)) : nil,
            smartPrompts: enabled ? prompts : nil,
            announceDistance: enabled && announceDistance,
            announceElapsedTime:
                enabled && announceElapsedTime,
            announceAveragePace:
                enabled && announceAveragePace,
            announceClockTime:
                enabled && announceClockTime,
            announceHeartRate:
                enabled && announceHeartRate,
            announceRemainingRouteDistance:
                enabled && announceRemainingRouteDistance,
            announceEstimatedRemainingRouteTime:
                enabled &&
                announceEstimatedRemainingRouteTime,
            routeDistanceMeters: routeDistanceMeters,
            announceCurrentWorkoutStep:
                enabled && announceCurrentWorkoutStep,
            announceRemainingStepTime:
                enabled && announceRemainingStepTime,
            announceRemainingStepDistance:
                enabled && announceRemainingStepDistance,
            duckOtherAudio:
                duckOtherAudio,
            muteOtherAudio:
                muteOtherAudio,
            guidanceQuietPeriodSeconds:
                guidanceQuietPeriodSeconds,
            voiceIdentifier:
                voiceIdentifier,
            speechRate:
                Float(
                    min(
                        max(
                            speechRate,
                            0.35
                        ),
                        0.65
                    )
                ),
            speechVolume:
                Float(
                    min(
                        max(
                            speechVolume,
                            0.2
                        ),
                        1.0
                    )
                ),
            speechStyle: speechStyle,
            announceWorkoutStart:
                announceWorkoutStart,
            announcePauseResume:
                announcePauseResume,
            announceWorkoutComplete:
                announceWorkoutComplete
        )
        configuration.coachGroups = coachGroups
        if let strengthCues {
            configuration.copyStrengthCues(from: strengthCues.watchConfiguration)
        }
        return configuration
    }
}

enum RunQuickStartMode: String, CaseIterable, Identifiable {
    case free
    case route
    case structured

    var id: String { rawValue }

    var title: String {
        switch self {
        case .free:
            return ATHLTHLocalization.choose(
                english: "Free run", norwegian: "Fri løping"
            )
        case .route:
            return ATHLTHLocalization.choose(
                english: "Route", norwegian: "Rute"
            )
        case .structured:
            return ATHLTHLocalization.choose(
                english: "Workout", norwegian: "Treningsøkt"
            )
        }
    }

    var subtitle: String {
        switch self {
        case .free:
            return ATHLTHLocalization.choose(
                english: "Run freely without a route or target.",
                norwegian: "Løp fritt uten rute eller mål."
            )
        case .route:
            return ATHLTHLocalization.choose(
                english: "Use one of your saved routes.",
                norwegian: "Følg en av dine lagrede ruter."
            )
        case .structured:
            return ATHLTHLocalization.choose(
                english: "Choose a workout from the library.",
                norwegian: "Velg en økt fra treningsbiblioteket."
            )
        }
    }

    var icon: String {
        switch self {
        case .free: return "figure.run"
        case .route:
            return "point.topleft.down.to.point.bottomright.curvepath"
        case .structured: return "list.bullet.rectangle"
        }
    }
}

/// Basic running goals are projected to the same structured Watch/iPhone
/// timeline as the Advanced editor, not a separate workout engine.
enum ATHLTHBasicRunGoalKind: String, CaseIterable, Identifiable {
    case distance, time, pace, heartRateZone
    var id: String { rawValue }
    var title: String {
        switch self {
        case .distance: return ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")
        case .time: return ATHLTHLocalization.choose(english: "Time", norwegian: "Tid")
        case .pace: return ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo")
        case .heartRateZone: return ATHLTHLocalization.choose(english: "HR zone", norwegian: "Pulssone")
        }
    }
}

enum RunEnvironment: String, CaseIterable, Identifiable, Codable, Hashable {
    case outdoor
    case indoor
    case treadmill

    var id: String { rawValue }

    /// A persisted planned session selects its own recording environment.
    /// Treadmill never implicitly inherits an outdoor route or GPS session.
    static func forPlannedSession(_ workout: PlannedSession?) -> RunEnvironment {
        guard let workout, workout.kind == .running || workout.kind == .walking else { return .outdoor }
        if workout.resolvedWorkoutBlocks.contains(where: { $0.kind == .run && $0.isIndoor == true && $0.treadmillInclinePercent != nil }) { return .treadmill }
        if workout.workoutCategory == "treadmill" { return .treadmill }
        if workout.workoutCategory == "indoor" { return .indoor }
        // Category is authoritative. Older recipes without a category
        // distinguish a treadmill by its incline target, not by GPS-off
        // alone: plain indoor running must remain plain indoor.
        if workout.resolvedWorkoutBlocks.contains(where: {
            $0.kind == .run && $0.isIndoor == true
        }) {
            return workout.resolvedWorkoutBlocks.contains(where: {
                $0.kind == .run && $0.treadmillInclinePercent != nil
            }) ? .treadmill : .indoor
        }
        return .outdoor
    }

    var title: String {
        switch self {
        case .outdoor:
            return ATHLTHLocalization.choose(
                english: "Outdoor",
                norwegian: "Ute"
            )
        case .indoor:
            return ATHLTHLocalization.choose(
                english: "Indoor", norwegian: "Innendørs"
            )
        case .treadmill:
            return ATHLTHLocalization.choose(
                english: "Treadmill",
                norwegian: "Tredemølle"
            )
        }
    }

    var subtitle: String {
        switch self {
        case .outdoor:
            return ATHLTHLocalization.choose(
                english: "GPS route, pace and elevation",
                norwegian: "GPS-rute, tempo og høyde"
            )
        case .indoor:
            return ATHLTHLocalization.choose(
                english: "Indoor without GPS", norwegian: "Uten GPS"
            )
        case .treadmill:
            return ATHLTHLocalization.choose(
                english: "Indoor run without GPS",
                norwegian: "Innendørs løping uten GPS"
            )
        }
    }

    var systemImage: String {
        switch self {
        case .outdoor: return "figure.run"
        case .indoor: return "building.2"
        case .treadmill: return "figure.run.treadmill"
        }
    }
}

struct RunQuickStartConfiguration {
    let mode: RunQuickStartMode
    let route: TrainingRoute?
    let workout: RunningWorkoutTemplate?
    let captureDevice: WorkoutCaptureDevice
    let environment: RunEnvironment
    let treadmillInclinePercent: Double?
    let audioCoach: WatchAudioCoachConfiguration
    let routeAlerts: WatchRouteAlertConfiguration
    let ghostTargetDurationSeconds: TimeInterval?
    let ghostUpdates: WatchGhostRaceAudioConfiguration?
    let autoPauseEnabled: Bool
    let spotifyPlaylist: SpotifyPlaylistReference?
    let spotifyAutoplay: Bool
    let friends: [SocialProfileCard]
    let socialMode:
        SocialWorkoutParticipationMode
    let gearIDs: Set<UUID>
    var petIDs: Set<UUID> = []
    /// Local live layout choice, independent of the recording recipe.
    var simplePresentation: Bool? = nil
    var watchStartMode: WatchWorkoutStartMode = .immediate
    var routeWarmup: ATHLTHRouteWarmupConfiguration = .disabled
    var ghostPacingStrategy: GhostTargetPacingStrategy = .even
    var customWorkoutTitle: String? = nil
    /// Shared Plan timeline from the Advanced Quick Train composer.
    var advancedWorkout: PlannedSession? = nil
    /// User-reported actual belt speed, not an interval goal.
    var treadmillInitialSpeedKilometersPerHour: Double? = nil
    var treadmillQuickSpeedPresets: [Double] = []
    /// Presentation-only choice; the Watch remains on its own workout session.
    var watchCompetitionStart = false

    var title: String {
        if mode == .structured, let advancedWorkout {
            return advancedWorkout.title
        }
        if let customWorkoutTitle,
           !customWorkoutTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customWorkoutTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        switch mode {
        case .free:
            return "Free Run"
        case .route:
            return route?.title ?? "Route Run"
        case .structured:
            return workout?.title ?? "Running Workout"
        }
    }
}

struct WalkQuickStartConfiguration {
    let captureDevice: WorkoutCaptureDevice
    let audioCoach: WatchAudioCoachConfiguration
    let autoPauseEnabled: Bool
    let spotifyPlaylist: SpotifyPlaylistReference?
    let spotifyAutoplay: Bool
    let friends: [SocialProfileCard]
    let socialMode:
        SocialWorkoutParticipationMode
    let gearIDs: Set<UUID>
    var petIDs: Set<UUID> = []
    /// Local live layout choice, independent of the recording recipe.
    var simplePresentation: Bool? = nil
    /// A walking course is optional; free walks continue to work as before.
    var route: TrainingRoute? = nil
    /// Explicitly clearing a planned route should not silently restore it
    /// in the launch coordinator.
    var suppressPlannedRoute = false
    var advancedWorkout: PlannedSession? = nil
}

extension RunQuickStartConfiguration {
    @MainActor
    func trainTogetherInvitePayload(
        savedRoutes: [TrainingRoute]
    ) -> SocialWorkoutInvitePayload {
        let resolvedRoute: TrainingRoute? = {
            guard environment == .outdoor else { return nil }
            if let route {
                return route
            }

            guard let routeID =
                    advancedWorkout?.routeID ?? workout?.routeID
            else {
                return nil
            }

            return savedRoutes.first {
                $0.id == routeID
            }
        }()

        var snapshot = PlannedSession(
            id: UUID(),
            title: title,
            kind: .running,
            scheduledStart: nil,
            durationMinutes: nil,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: environment == .outdoor
                ? (resolvedRoute?.id ?? workout?.routeID)
                : nil,
            exercises: [],
            notes: nil
        )
        // Train Together payloads go to other athletes. If the chosen
        // built-in workout has an account-local, same-title private preset,
        // send the immutable public recipe, not that person's 14 km/h pace,
        // private notes, Audio Coach or per-step Spotify choices. The
        // athlete's local launch configuration remains completely intact.
        let isPrivateLibraryPreset: Bool = {
            guard let workout, !workout.isBuiltIn,
                  let sourceID = workout.sharedSourceWorkoutID,
                  let source = RunningWorkoutLibraryStore.builtInTemplates
                    .first(where: { $0.id == sourceID }) else { return false }
            return ATHLTHWorkoutSearch.normalized(workout.title) ==
                ATHLTHWorkoutSearch.normalized(source.title)
        }()
        let sharableRunningWorkout: RunningWorkoutTemplate? = {
            guard let workout else { return nil }
            guard isPrivateLibraryPreset,
                  let sourceID = workout.sharedSourceWorkoutID,
                  let source = RunningWorkoutLibraryStore.builtInTemplates
                    .first(where: { $0.id == sourceID })
            else { return workout }
            return ATHLTHRunningLibraryDefaults.unpersonalized(source)
        }()
        if let advancedWorkout {
            snapshot.workoutBlocks = advancedWorkout.resolvedWorkoutBlocks
            snapshot.workoutCategory = advancedWorkout.workoutCategory
            snapshot.durationMinutes = advancedWorkout.durationMinutes
            snapshot.routeID = advancedWorkout.routeID
        } else {
            snapshot.runningWorkout = sharableRunningWorkout
            snapshot.runningWorkouts = sharableRunningWorkout.map { [$0] }
        }
        snapshot.audioCoachConfiguration =
            isPrivateLibraryPreset ? nil : audioCoach
        snapshot.autoPauseEnabled =
            autoPauseEnabled
        snapshot.routeAlertConfiguration =
            routeAlerts
        snapshot.ghostTargetDurationSeconds =
            ghostTargetDurationSeconds
        snapshot.ghostUpdates =
            ghostUpdates

        return SocialWorkoutInvitePayload(
            workout: snapshot,
            route: resolvedRoute,
            routeAlerts: routeAlerts,
            participationMode:
                socialMode,
            maxParticipants:
                min(
                    max(
                        friends.count + 1,
                        2
                    ),
                    6
                )
        )
    }
}

extension WalkQuickStartConfiguration {
    var trainTogetherInvitePayload:
        SocialWorkoutInvitePayload {
        var snapshot = PlannedSession(
            id: UUID(),
            title:
                ATHLTHLocalization.choose(
                    english: "Walk",
                    norwegian: "Gåtur"
                ),
            kind: .walking,
            scheduledStart: nil,
            durationMinutes: nil,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: route?.id,
            exercises: [],
            notes: nil
        )
        if let advancedWorkout {
            snapshot = advancedWorkout
        } else if let route {
            snapshot.title = route.title
            snapshot.targetDistanceKilometers = route.distanceKilometers
        }
        snapshot.audioCoachConfiguration =
            audioCoach
        snapshot.autoPauseEnabled =
            autoPauseEnabled

        return SocialWorkoutInvitePayload(
            workout: snapshot,
            route: route,
            participationMode:
                socialMode,
            maxParticipants:
                min(
                    max(
                        friends.count + 1,
                        2
                    ),
                    6
                )
        )
    }
}

private struct QuickStartSpotifyCard: View {
    @EnvironmentObject private var spotify:
        SpotifyPlaybackStore

    var captureDevice: WorkoutCaptureDevice = .iPhone

    @Binding var playlist:
        SpotifyPlaylistReference?
    @Binding var autoplay: Bool
    let onChoose: () -> Void
    @State private var isExpanded = false

    var body: some View {
        ATHLTHCard {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    if spotify.isConnected {
                    Button(action: onChoose) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "Playlist",
                                        norwegian: "Spilleliste"
                                    )
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                                Text(
                                    playlist?.name ??
                                    ATHLTHLocalization.choose(
                                        english: "No playlist",
                                        norwegian: "Ingen spilleliste"
                                    )
                                )
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(
                                    ATHLTHTheme.primaryText
                                )
                                .lineLimit(1)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption.bold())
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Toggle(
                        ATHLTHLocalization.choose(
                            english: "Start playlist with workout",
                            norwegian: "Start spilleliste med økten"
                        ),
                        isOn: $autoplay
                    )
                    .disabled(playlist == nil || captureDevice == .appleWatch)

                    if captureDevice == .appleWatch, playlist != nil {
                        Label(ATHLTHLocalization.choose(
                            english: "For a Watch workout, start Spotify on Apple Watch and choose your headphones there. ATHLTH will not resume an iPhone Spotify Connect speaker.",
                            norwegian: "Ved økt på Apple Watch starter du Spotify på klokken og velger hodetelefonene der. ATHLTH vil ikke starte en tidligere Spotify Connect-høyttaler fra iPhone."
                        ), systemImage: "applewatch")
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                } else if spotify.isConfigured {
                    Button {
                        spotify.connect()
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Connect Spotify",
                                norwegian: "Koble til Spotify"
                            ),
                            systemImage: "link"
                        )
                    }

                    Text(
                        ATHLTHLocalization.choose(
                            english: "Connect Spotify to choose music for this workout.",
                            norwegian: "Koble til Spotify for å velge musikk til denne økten."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Spotify is not configured in this build.",
                            norwegian: "Spotify er ikke konfigurert i denne versjonen."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 36, height: 36)
                        .background(ATHLTHPlanDesign.selectedSurface,
                                    in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Spotify")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        if let playlist {
                            Text(playlist.name)
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    if spotify.isRefreshingPlaylists {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(minHeight: 48)
            }
            .tint(ATHLTHPlanDesign.accentInk)
        }
        .onChange(of: playlist?.id) { _, playlistID in
            if playlistID == nil {
                autoplay = false
            }
        }
    }
}

struct QuickTrainingHeroCard: View {
    let imageName: String
    let title: String
    let subtitle: String?
    let icon: String
    let height: CGFloat
    let eyebrow: String?
    let metadata: String?

    init(
        imageName: String,
        title: String,
        subtitle: String? = nil,
        icon: String,
        height: CGFloat = 148,
        eyebrow: String? = nil,
        metadata: String? = nil
    ) {
        self.imageName = imageName
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.height = height
        self.eyebrow = eyebrow
        self.metadata = metadata
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Image(imageName)
                .resizable()
                .scaledToFill()
                .athlthBoundedFill()
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
                .clipped()

            LinearGradient(
                stops: [
                    .init(
                        color:
                            Color.black
                                .opacity(0.12),
                        location: 0
                    ),
                    .init(
                        color:
                            Color.black
                                .opacity(0.28),
                        location: 0.50
                    ),
                    .init(
                        color:
                            Color.black
                                .opacity(0.72),
                        location: 1
                    )
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [
                    Color.black.opacity(0.34),
                    Color.clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            HStack(
                alignment: .bottom,
                spacing: 12
            ) {
                VStack(
                    alignment: .leading,
                    spacing: 6
                ) {
                    HStack(spacing: 7) {
                        Image(systemName: icon)
                            .font(
                                .system(
                                    size: 12,
                                    weight: .bold
                                )
                            )

                        Text(eyebrow ?? ATHLTHLocalization.choose(
                            english: "QUICK TRAIN", norwegian: "QUICK TRAIN"
                        ))
                        .font(
                            .system(
                                size: 9,
                                weight: .bold
                            )
                        )
                        .tracking(1.4)
                    }
                    .foregroundStyle(
                        Color.white
                            .opacity(0.86)
                    )

                    Text(title)
                        .font(
                            .system(
                                size: 25,
                                weight: .bold,
                                design: .rounded
                            )
                        )
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    if let subtitle,
                       !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.86))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let metadata, !metadata.isEmpty {
                        Text(metadata)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.96))
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(17)
        }
        .frame(
            maxWidth: .infinity
        )
        .frame(height: height)
        .background(Color.black)
        .clipShape(
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.18),
                lineWidth: 0.8
            )
        }
        .shadow(
            color:
                Color.black.opacity(0.10),
            radius: 18,
            y: 8
        )
    }
}

struct QuickStartWorkoutDeviceCard: View {
    @Binding var selection: WorkoutCaptureDevice
    let watchConnected: Bool
    let iPhoneEnabled: Bool
    let iPhoneSubtitle: String

    private var watchSelectable: Bool {
        ATHLTHDeviceRole.isIPad ||
            watchConnected
    }

    private var resolvedIPhoneSubtitle: String {
        ATHLTHDeviceRole.isIPad
            ? ATHLTHLocalization.choose(
                english:
                    "Send this workout to your signed-in iPhone.",
                norwegian:
                    "Send denne økten til iPhonen du er logget inn på."
            )
            : iPhoneSubtitle
    }

    private var watchSubtitle: String {
        if ATHLTHDeviceRole.isIPad {
            return ATHLTHLocalization.choose(
                english:
                    "Send this workout to Apple Watch through the paired iPhone. Start it later on Watch.",
                norwegian:
                    "Send økten til Apple Watch via den parede iPhonen. Start den senere på Watch."
            )
        }

        return watchConnected
            ? ATHLTHLocalization.choose(
                english:
                    "Send this workout to Apple Watch. Nothing starts until you press START on Watch.",
                norwegian:
                    "Send økten til Apple Watch. Ingenting starter før du trykker START på Watch."
            )
            : ATHLTHLocalization.choose(
                english:
                    "Finish Apple Watch setup in Settings to use this option.",
                norwegian:
                    "Fullfør Apple Watch-oppsettet i Innstillinger for å bruke dette valget."
            )
    }

    var body: some View {
        ATHLTHCard {
            ATHLTHSectionHeader(title: "Workout device")

            VStack(spacing: 10) {
                deviceRow(
                    title: "iPhone",
                    subtitle: resolvedIPhoneSubtitle,
                    icon: "iphone",
                    selected: selection == .iPhone,
                    disabled: !iPhoneEnabled
                ) {
                    selection = .iPhone
                }

                deviceRow(
                    title: "Apple Watch",
                    subtitle: watchSubtitle,
                    icon: "applewatch",
                    selected: selection == .appleWatch,
                    disabled: !watchSelectable
                ) {
                    selection = .appleWatch
                }
            }
            .padding(.top, 10)
        }
    }

    private func deviceRow(
        title: String,
        subtitle: String,
        icon: String,
        selected: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(
                        disabled
                            ? Color.secondary
                            : selected
                                ? Color.white
                                : ATHLTHTheme.accent
                    )
                    .frame(width: 40, height: 40)
                    .background(
                        disabled
                            ? Color.primary.opacity(0.04)
                            : selected
                                ? ATHLTHTheme.accent
                                : ATHLTHTheme.accentSoft,
                        in: RoundedRectangle(cornerRadius: 12)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(
                            disabled
                                ? ATHLTHTheme.mutedText
                                : ATHLTHTheme.primaryText
                        )

                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(
                    systemName:
                        selected
                            ? "checkmark.circle.fill"
                            : "circle"
                )
                .foregroundStyle(
                    selected && !disabled
                        ? ATHLTHTheme.accent
                        : Color.secondary.opacity(0.55)
                )
            }
            .padding(10)
            .background(
                selected && !disabled
                    ? ATHLTHTheme.accentSoft.opacity(0.55)
                    : Color.primary.opacity(0.02),
                in: RoundedRectangle(cornerRadius: 15)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.66 : 1)
    }
}

private struct PlannedQuickStartContextCard: View {
    let workout: PlannedSession

    var body: some View {
        ATHLTHCard {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: 35, height: 35)
                    .background(
                        ATHLTHTheme.accentSoft,
                        in: RoundedRectangle(cornerRadius: 11)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHLocalization.choose(
                        english: "FROM YOUR TRAINING PLAN",
                        norwegian: "FRA TRENINGSPLANEN"
                    ))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    Text(workout.title)
                        .font(.subheadline.weight(.semibold))
                    if let minutes = workout.durationMinutes,
                       minutes > 0 {
                        Label("\(minutes) min", systemImage: "clock")
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    Text(ATHLTHLocalization.choose(
                        english: "iPhone workouts link to this plan after they are saved in Apple Health.",
                        norwegian: "iPhone-økter knyttes til planen når de er lagret i Apple Health."
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Compact execution preview for the workout actually selected for a
/// Quick Run (or a planned workout launched directly from the calendar).
/// It does not infer targets or use a different workout as a fallback.
private struct ATHLTHRunQuickStartPlanPreview: View {
    let workout: RunningWorkoutTemplate?
    let plannedSession: PlannedSession?
    var compactBasic = false
    @EnvironmentObject private var session: AppSessionStore

    private var compactRecipe: [WorkoutTemplateBlock] {
        if let plannedSession {
            return ATHLTHUnifiedWorkout.editorBlocks(from: plannedSession)
        }
        if let workout {
            return ATHLTHQuickRunTimelineAdapter.editorBlocks(from: workout)
        }
        return []
    }

    private var compactOverview: some View {
        let recipe = compactRecipe
        let title = plannedSession?.title ?? workout?.title ?? ""
        let maximum = ATHLTHHeartRateZones.resolvedMaximumBPM(
            configured: session.onboardingProfile?.maximumHeartRateBPM, dateOfBirth: nil)
        let stages = ATHLTHSimpleWorkoutOutline.stages(for: recipe.expandedForExecution(), workoutTitle: title, maximumBPM: maximum, includePace: true)
        let duration = ATHLTHWorkoutDurationEstimator.previewSeconds(for: recipe,
            defaultActivity: plannedSession?.kind == .walking ? .walking : .running)
        return ATHLTHPlanSurface(density: .compact) {
            Text(tr("YOUR SESSION", "DETTE SKAL DU GJØRE"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 11) {
                Label("\(stages.flatMap(\.items).count) " + tr("parts", "deler"), systemImage: "list.number")
                if let duration, duration > 0 {
                    Label("~" + ATHLTHWorkoutDurationEstimator.conciseDuration(duration), systemImage: "clock")
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

            ForEach(stages) { stage in
                VStack(alignment: .leading, spacing: 9) {
                    Text(stage.phase.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    ForEach(stage.items) { item in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: item.symbol)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                if !item.detail.isEmpty {
                                    Text(item.detail)
                                        .font(.caption)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.vertical, 5)
            }
        }
        .accessibilityIdentifier("athlth-quick-basic-workout-overview")
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        if compactBasic {
            compactOverview
        } else if let workout {
            ATHLTHPlanSurface(density: .compact) {
                header(title: workout.title)
                HStack(spacing: 11) {
                    Label("\(workout.blocks.count) " + tr("phases", "deler"),
                          systemImage: "list.number")
                    if let seconds = workout.estimatedDurationSeconds {
                        Label("~\(Int((seconds / 60).rounded(.up))) min",
                              systemImage: "clock")
                    }
                    if let distance = workout.estimatedDistanceMeters {
                        Label(String(format: "~%.1f km", distance / 1_000),
                              systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                ForEach(Array(workout.blocks.prefix(5))) { block in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: block.kind == .work ? "figure.run" : "clock")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 19)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(block.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Text(blockDescription(block))
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 5)
                }
                if workout.blocks.count > 5 {
                    Text(tr("Additional phases follow during the run.",
                            "Flere deler følger under økten."))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        } else if let plannedSession {
            ATHLTHPlanSurface(density: .compact) {
                header(title: plannedSession.title)
                HStack(spacing: 12) {
                    Label("\(plannedSession.durationMinutes ?? 0) min",
                          systemImage: "clock")
                    Text(tr("From your training plan", "Fra treningsplanen"))
                }
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                let phases = (plannedSession.workoutBlocks ?? [])
                    .filter { $0.kind != .note }
                ForEach(Array(phases.prefix(5))) { block in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: block.kind.systemImage)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(block.title)
                                .font(.caption.weight(.semibold))
                            if let target = block.targetText {
                                Text(target)
                                    .font(.caption2)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 5)
                }
                if phases.count > 5 {
                    Text(tr("More exercises in the full session.",
                            "Flere øvelser i den fullstendige økten."))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        }
    }

    private func header(title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("YOUR SESSION", "DETTE SKAL DU GJØRE"))
                .font(.system(size: 10, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            Text(title)
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
        }
    }

    private func blockDescription(_ block: RunningWorkoutBlock) -> String {
        let step = block.work
        let length: String
        switch step.measure {
        case .distance:
            length = "\(Int(step.distanceMeters ?? 0)) m"
        case .time:
            length = "\(Int((step.durationSeconds ?? 0) / 60)) min"
        case .open:
            length = tr("Open", "Åpent")
        }
        var details = [block.repetitions > 1
                       ? "\(block.repetitions) × \(length)" : length]
        if let pace = step.intensity.paceMinSecondsPerKilometer, pace > 0 {
            details.append(String(format: "%.1f km/t", 3_600 / pace))
        }
        if let zone = step.intensity.heartRateZone {
            details.append(tr("HR zone", "Pulssone") + " \(zone)")
        }
        if let recovery = block.recovery {
            let pause = recovery.durationSeconds ?? 0
            details.append("\(Int(pause)) s " + tr("rest", "pause"))
        }
        return details.joined(separator: " · ")
    }
}

/// Opens the existing Quick Train motor with a selected route and the
/// beginner-friendly one-tap iPhone start. Never transfers a route to Watch.
struct ATHLTHRouteQuickTrainSheet: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var workoutMirroring: WorkoutMirroringStore

    let route: TrainingRoute

    var body: some View {
        RunQuickStartSheet(
            trainingDeviceProvider: watchConnection.isReady ? .appleWatch : .none,
            watchConnected: watchConnection.isReady,
            initialRoute: route,
            forceBasicSetup: true
        ) { configuration in
            await startExistingQuickRun(configuration)
        }
    }

    @MainActor
    private func startExistingQuickRun(
        _ configuration: RunQuickStartConfiguration
    ) async -> String? {
        // Solo route launches must not depend on the social backend.
        let needsLobby = !configuration.friends.isEmpty
        if needsLobby {
            guard await social.beginWorkoutWithFriends(
                title: configuration.title,
                kind: .running,
                friends: configuration.friends,
                creatorName: session.profile.displayName,
                creatorUsername: session.profile.username,
                invitePayload: configuration.trainTogetherInvitePayload(
                    savedRoutes: session.savedRoutes
                ),
                creatorCaptureDevice: configuration.captureDevice
            ) else {
                return social.errorMessage ?? ATHLTHLocalization.choose(
                    english: "Could not invite friends.",
                    norwegian: "Kunne ikke invitere venner."
                )
            }
        }

        do {
            try await WorkoutLaunchCoordinator.startRunQuick(
                configuration: configuration,
                session: session,
                settings: settings,
                gear: gear,
                phoneWorkout: phoneWorkout,
                watchConnection: watchConnection,
                spotify: spotify,
                ghostRace: ghostRace,
                workoutMirroring: workoutMirroring
            )
            if needsLobby { _ = await social.confirmCurrentJoinedWorkoutStarted() }
            return nil
        } catch {
            if needsLobby { await social.markCurrentJoinedWorkoutLaunchFailed() }
            return error.localizedDescription
        }
    }
}

/// Routes selected under Walking must always use walking capture and HealthKit kind.
struct ATHLTHWalkingRouteQuickTrainSheet: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var workoutMirroring: WorkoutMirroringStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore

    let route: TrainingRoute

    var body: some View {
        WalkQuickStartSheet(
            trainingDeviceProvider: watchConnection.isReady ? .appleWatch : .none,
            watchConnected: watchConnection.isReady,
            initialRoute: route,
            forceBasicSetup: true
        ) { configuration in
            let needsLobby = !configuration.friends.isEmpty
            if needsLobby {
                guard await social.beginWorkoutWithFriends(
                    title: route.title,
                    kind: .walking,
                    friends: configuration.friends,
                    creatorName: session.profile.displayName,
                    creatorUsername: session.profile.username,
                    invitePayload: configuration.trainTogetherInvitePayload,
                    creatorCaptureDevice: configuration.captureDevice
                ) else {
                    return social.errorMessage ?? ATHLTHLocalization.choose(
                        english: "Could not invite friends.",
                        norwegian: "Kunne ikke invitere venner."
                    )
                }
            }
            do {
                try await WorkoutLaunchCoordinator.startWalkQuick(
                    configuration: configuration,
                    settings: settings,
                    gear: gear,
                    phoneWorkout: phoneWorkout,
                    watchConnection: watchConnection,
                    spotify: spotify,
                    workoutMirroring: workoutMirroring
                )
                if needsLobby { _ = await social.confirmCurrentJoinedWorkoutStarted() }
                return nil
            } catch {
                if needsLobby { await social.markCurrentJoinedWorkoutLaunchFailed() }
                return error.localizedDescription
            }
        }
    }
}

struct RunQuickStartSheet: View {
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var liveSharing: ATHLTHCrossDeviceWorkoutStore
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var pets: ATHLTHPetStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore

    let trainingDeviceProvider: TrainingDeviceProvider
    let watchConnected: Bool
    let plannedSession: PlannedSession?
    /// Route-card entry always uses Basic, regardless of the last-used mode
    /// in ordinary Quick Train. This never rewrites the user's preference.
    let forceBasicSetup: Bool
    let onStart: (RunQuickStartConfiguration) async -> String?
    @State private var launchInProgress = false
    @State private var launchFailure: String?
    @State private var shareThisWorkoutOnIPad = false

    @State private var mode: RunQuickStartMode
    @State private var routeWarmup = ATHLTHRouteWarmupConfiguration.disabled
    @State private var selectedRoute: TrainingRoute?
    @State private var selectedWorkout: RunningWorkoutTemplate?
    @State private var advancedWorkout: PlannedSession?
    @State private var basicGoalSelected = false
    @State private var basicGhostSelected = false
    @State private var basicGoals: Set<ATHLTHBasicRunGoalKind> = [.distance]
    @State private var basicGoalDistanceKilometers = 5
    @State private var basicGoalTimeMinutes = 30
    @State private var basicGoalPaceSecondsPerKilometer = 360
    @State private var basicGoalHeartRateZone = 2
    @State private var basicGoalWorkoutID = UUID()
    @State private var basicGhostTargetMinutes = 40
    @State private var selectedFriendIDs: Set<UUID> = []
    @State private var socialMode:
        SocialWorkoutParticipationMode =
            .physical
    @State private var selectedGearIDs: Set<UUID> = []
    @State private var selectedPetIDs: Set<UUID> = []
    @State private var captureDevice: WorkoutCaptureDevice
    @State private var watchStartMode: WatchWorkoutStartMode = .immediate
    @State private var environment: RunEnvironment = .outdoor
    // Last choice is remembered, but can be overridden before every launch.
    @AppStorage("athlth.watch.preferredQuickRunCompetition")
    private var watchCompetitionStart = false
    @State private var quickWorkoutName = ""
    @State private var quickDisplayDate = Date()
    @State private var pendingStartDate: Date?
    @State private var pendingStartDevice: WorkoutCaptureDevice?
    @State private var delayedStartTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var routeLocationProbe =
        QuickStartRouteLocationProbe()

    init(
        trainingDeviceProvider: TrainingDeviceProvider,
        watchConnected: Bool,
        initialRoute: TrainingRoute? = nil,
        initialWorkout:
            RunningWorkoutTemplate? = nil,
        plannedSession: PlannedSession? = nil,
        forceBasicSetup: Bool = false,
        onStart: @escaping (RunQuickStartConfiguration) async -> String?
    ) {
        self.trainingDeviceProvider = trainingDeviceProvider
        self.watchConnected = watchConnected
        self.plannedSession = plannedSession
        self.forceBasicSetup = forceBasicSetup
        self.onStart = onStart

        // Planned indoor and treadmill workouts must never inherit GPS
        // even when launched from an existing route or interval card.
        let plannedEnvironment = plannedSession == nil
            ? (initialWorkout?.launchRunEnvironment ?? .outdoor)
            : RunEnvironment.forPlannedSession(plannedSession)
        let initialMode: RunQuickStartMode =
            initialWorkout != nil ? .structured :
            (initialRoute != nil && plannedEnvironment == .outdoor ? .route : .free)

        _environment = State(initialValue: plannedEnvironment)
        _mode = State(initialValue: initialMode)
        _selectedRoute = State(
            initialValue: plannedEnvironment == .outdoor ? initialRoute : nil
        )
        _selectedWorkout = State(
            initialValue: initialWorkout
        )
        // A quick workout started from iPhone must never silently
        // jump to Apple Watch. Start with iPhone selected and let the user
        // explicitly choose Apple Watch for this workout.
        _captureDevice = State(
            initialValue: .iPhone
        )
    }

    @State private var showingRoutes = false
    @State private var showingRunningLibrary = false
    @State private var showingRunningExercises = false
    @State private var cardioExerciseDraft: ATHLTHQuickCardioDraft?
    @State private var pendingCardioExerciseDraft: ATHLTHQuickCardioDraft?
    @State private var selectedExerciseSource = false
    @State private var builtOwnWorkout = false
    @State private var showingAllRunTypes = false
    @State private var routeBuilderPhase: WorkoutPhaseKind?
    @State private var openEditorAfterLibrary = false
    @State private var showingDetailedWorkoutBuilder = false

    @State private var audioCoachDraft = AudioCoachDraft()
    @State private var routeGuardianDraft =
        RouteGuardianDraft()
    @State private var ghostDraft =
        GhostQuickStartDraft()
    @State private var didLoadAudioCoachDefaults = false
    @State private var didLoadGuidanceDefaults = false
    @State private var didResolveSetupMode = false
    @State private var isAdvancedSetup = false
    @State private var showingDirectRunOptions = false
    @State private var openRunBuilderWithCoach = false
    @State private var directRunLaunchCompleted = false
    @State private var directRunLaunchSnapshot: PlannedSession?
    @State private var directRunSimplePresentation = false
    @State private var autoPausePreference:
        WorkoutAutoPausePreference = .appDefault
    @State private var selectedSpotifyPlaylist:
        SpotifyPlaylistReference?
    @State private var spotifyAutoplay = false
    @State private var showingSpotifyPicker = false
    @StateObject private var registeredIPad = ATHLTHRegisteredIPadAvailability()

    // The legacy setup remains only for Basic and plan-linked launches
    // until their authoritative plan admission can be migrated separately.
    private var usesDirectRunStudio: Bool {
        ATHLTHScratchComposerPresentationPolicy.usesDirectQuickRunStudio(
            resolved: didResolveSetupMode, advanced: true,
            forceBasic: forceBasicSetup, planLinked: plannedSession != nil,
            customRouteWarmup: routeWarmup.enabled, childEditorPresented: showingDetailedWorkoutBuilder
        )
    }

    var body: some View {
        ZStack {
            if !didResolveSetupMode {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ATHLTHPlanDesign.canvas)
            } else if usesDirectRunStudio {
                AnyView(directRunStudio)
            } else {
                AnyView(legacyRunSetup)
            }
        }
        .sheet(isPresented: $showingDirectRunOptions) {
            NavigationStack {
                directRunOptions
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                                showingDirectRunOptions = false
                            }
                        }
                    }
            }
        }
        .interactiveDismissDisabled(launchInProgress)
        .task { await loadRunSetup() }
        .onDisappear {
            cancelPendingQuickRun()
            guard captureDevice == .iPhone,
                  phoneWorkout.active != nil,
                  !phoneWorkout.isUserMinimized else { return }
            Task { @MainActor in
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(120))
                phoneWorkout.presentWorkout()
            }
        }
        .onChange(of: scenePhase) { _, _ in firePendingQuickRun() }
    }

    private var legacyRunSetup: some View {
        NavigationStack {
            ScrollView {
                if ATHLTHScratchComposerPresentationPolicy.showsQuickSetupBehindComposer(
                    composerIsPresented: showingDetailedWorkoutBuilder
                ) {
                    VStack(spacing: isAdvancedSetup ? 16 : 12) {
                    ATHLTHQuickDailyFormAdvice()
                    if isAdvancedSetup {
                        // Preserve the detailed editable card in Advanced.
                        advancedWorkoutDetailsCard
                    } else {
                        ATHLTHQuickStartSimpleDetailsCard(
                            activity: .running,
                            summary: simpleRunSummary,
                            environment: $environment,
                            plannedContext: plannedSession
                        )
                    }
                    if !isAdvancedSetup && plannedSession == nil && mode == .free {
                        simpleRunFavorites
                    }
                    quickStartTypePicker
                    if plannedSession == nil {
                        ATHLTHQuickCardioChoice(walking: false) { treadmill in
                            var block: WorkoutTemplateBlock
                            if treadmill {
                                // Use the existing illustrated record, including
                                // its library ID and favorite/history identity.
                                guard let entry = exerciseLibrary.allExercises.first(where: {
                                    $0.source != .custom && ATHLTHRunningLibraryExerciseAdapter.isBasicTreadmillRunTitle($0.name)
                                }) else {
                                    showingRunningExercises = true
                                    return
                                }
                                block = ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: .main)
                            } else {
                                block = ATHLTHRunningExercisePreset.freeCardio(walking: false, treadmill: false)
                                block.isIndoor = environment != .outdoor
                            }
                            cardioExerciseDraft = ATHLTHQuickCardioDraft(block: block)
                        }
                    }
                    if !isAdvancedSetup && plannedSession == nil {
                        simpleRunGoalActions
                    }
                    if mode == .free && plannedSession == nil {
                        buildOwnRunButton
                        ATHLTHQuickStartBuildButton(title: ATHLTHLocalization.choose(english: "Build with ATHLTH Coach", norwegian: "Bygg med ATHLTH Coach")) {
                            openRunBuilderWithCoach = true
                            routeBuilderPhase = nil
                            showingDetailedWorkoutBuilder = true
                        }
                        .accessibilityIdentifier("athlth-quick-run-coach")
                    }

                    if let plannedSession {
                        if isAdvancedSetup {
                            PlannedQuickStartContextCard(workout: plannedSession)
                        }
                        ATHLTHRunQuickStartPlanPreview(
                            workout: nil, plannedSession: plannedSession,
                            compactBasic: !isAdvancedSetup
                        )
                    }

                    if basicGoalSelected {
                        basicGoalSetupCard
                    } else {
                        if mode == .route || mode == .structured {
                            if isAdvancedSetup {
                                selectionCard
                            } else {
                                basicSelectedContent
                            }
                        }
                        if basicGhostSelected {
                            basicGhostSetupCard
                        }
                    }

                    // Basic and Advanced route runs use the same
                    // configurable warm-up/step engine as planned running.
                    if mode == .route, selectedRoute != nil {
                        ATHLTHRouteWarmupCard(configuration: $routeWarmup)
                        if plannedSession == nil {
                            routeBuildActions
                        }
                    }

                    if !isAdvancedSetup {
                        runSetupToolsRow
                    }

                    }
                    .padding()
                }
            }
            // Use the exact canvas from Training Plan, not the legacy
            // Quick Train gradient.
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .safeAreaInset(
                edge: .bottom,
                spacing: 0
            ) {
                runStickyStartBar
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Start Run",
                    norwegian: "Start løpeøkt"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement:
                        .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel",
                            norwegian: "Avbryt"
                        )
                    ) {
                        dismiss()
                    }
                }

                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    if !forceBasicSetup {
                        HStack(spacing: 2) {
                            NavigationLink {
                                runAdvancedSettings
                            } label: {
                                ATHLTHWorkoutHeaderSettingsLabel()
                            }
                            .accessibilityLabel(ATHLTHLocalization.choose(
                                english: "Workout settings", norwegian: "Øktinnstillinger"
                            ))
                            .accessibilityIdentifier("athlth-quick-run-settings")
                            if plannedSession == nil { runSetupModeButton }
                        }
                    }
                }
            }
            .sheet(isPresented: $showingRoutes) {
                NavigationStack {
                    SavedRoutesView(
                        selectionTitle: "Choose Route"
                    ) { route in
                        let changedType = mode != .route
                        selectedRoute = route
                        if changedType {
                            selectedWorkout = nil
                            advancedWorkout = nil
                            basicGoalSelected = false
                            basicGhostSelected = false
                            selectedExerciseSource = false
                            builtOwnWorkout = false
                            routeWarmup = .disabled
                        }
                        mode = .route
                        showingAllRunTypes = false
                        showingRoutes = false
                    }
                }
            }
            .sheet(isPresented: $showingRunningLibrary, onDismiss: {
                // One selected 4x4/30-30 etc. opens the exact studio used
                // by Plan -> Planlegg ny økt. Do not create a parallel
                // interval editor or accidentally stack two modal sheets.
                if openEditorAfterLibrary {
                    openEditorAfterLibrary = false
                    showingDetailedWorkoutBuilder = true
                }
            }) {
                NavigationStack {
                    RunningWorkoutLibraryView(
                        selectionTitle: "Choose Workout"
                    ) { workout in
                        advancedWorkout = nil
                        selectedExerciseSource = false
                        builtOwnWorkout = false
                        selectedRoute = nil
                        selectedWorkout = workout
                        if let importedEnvironment = workout.launchRunEnvironment {
                            environment = importedEnvironment
                            if importedEnvironment != .outdoor { selectedRoute = nil }
                        }
                        basicGoalSelected = false
                        basicGhostSelected = false
                        mode = .structured
                        showingAllRunTypes = false
                        openEditorAfterLibrary = isAdvancedSetup
                        showingRunningLibrary = false
                    }
                }
            }
            .sheet(item: $cardioExerciseDraft) { draft in
                ATHLTHQuickCardioExerciseSheet(block: draft.block) { block in
                    selectRunningExercise([block])
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingRunningExercises, onDismiss: {
                if let pendingCardioExerciseDraft {
                    cardioExerciseDraft = pendingCardioExerciseDraft
                    self.pendingCardioExerciseDraft = nil
                }
            }) {
                NavigationStack {
                    ATHLTHRunningExercisePickerView(
                        userID: session.profile.userID, phase: .main
                    ) { blocks in
                        if !isAdvancedSetup, blocks.count == 1, let block = blocks.first,
                           block.kind == .run, block.groupID == nil,
                           (block.treadmillInclinePercent != nil || block.durationSeconds == nil && block.distanceMeters == nil) {
                            pendingCardioExerciseDraft = ATHLTHQuickCardioDraft(block: block)
                        } else {
                            selectRunningExercise(blocks)
                        }
                        showingRunningExercises = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                                showingRunningExercises = false
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showingDetailedWorkoutBuilder, onDismiss: {
                routeBuilderPhase = nil
                openRunBuilderWithCoach = false
            }) {
                // Exactly the same advanced studio and ordered timeline as
                // Plan -> From Scratch -> Running, not the legacy interval
                // composer and not a second workout execution engine.
                WorkoutTemplateBuilderView(
                    initialTitle: routeBuilderPhase != nil
                        ? (selectedRoute?.title ?? quickWorkoutName)
                        : basicGoalSelected ? basicGoalWorkout.title
                        : advancedWorkout?.title ?? selectedWorkout?.title ?? quickWorkoutName,
                    initialBlocks: runBuilderInitialBlocks,
                    initialRouteID: routeBuilderPhase != nil ? selectedRoute?.id :
                        (basicGoalSelected ? nil : advancedWorkout?.routeID ?? selectedWorkout?.routeID),
                    initialQuickAdd: openRunBuilderWithCoach ? "coach" : nil,
                    initialPhase: routeBuilderPhase == .warmup ? .main : nil,
                    draftContext: "quick-run-advanced",
                    initialActivity: .running,
                    initialStudioAdvanced: true,
                    onAddStandalone: { workout in
                        if let issue = ATHLTHQuickRunTimelineAdapter.validationError(
                            for: workout
                        ) {
                            launchFailure = issue
                            return false
                        }
                        if mode == .free || mode == .route || builtOwnWorkout {
                            builtOwnWorkout = true
                            selectedExerciseSource = false
                        }
                        advancedWorkout = workout
                        basicGoalSelected = false
                        basicGhostSelected = false
                        selectedRoute = nil
                        selectedWorkout = nil
                        routeWarmup = .disabled
                        showingAllRunTypes = false
                        quickWorkoutName = workout.title
                        environment = ATHLTHQuickRunTimelineAdapter.environment(
                            for: workout
                        )
                        launchFailure = nil
                        mode = .structured
                        return true
                    },
                    onValidateSave: {
                        ATHLTHQuickRunTimelineAdapter.validationError(for: $0)
                    },
                    saveButtonTitle: ATHLTHLocalization.choose(
                        english: "Use in Quick Train",
                        norwegian: "Bruk i Quick Train"
                    ),
                    initialRunEnvironment: environment,
                    opensWorkoutBuilder: !openRunBuilderWithCoach
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingSpotifyPicker) {
                SpotifyPlaylistPickerView(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Run Playlist",
                            norwegian: "Spilleliste for løping"
                        ),
                    selection:
                        $selectedSpotifyPlaylist
                )
                .onDisappear {
                    spotifyAutoplay =
                        selectedSpotifyPlaylist != nil
                }
            }
            .onChange(
                of: selectedRoute?.id
            ) { _, _ in
                routeLocationProbe.refresh()
                ghostDraft.load(
                    route: guidanceRoute,
                    settings: settings
                )
                if basicGhostSelected, guidanceRoute != nil {
                    ghostDraft.enabled = true
                    ghostDraft.setTargetTimeText(
                        GhostTargetTimeFormatter.string(
                            TimeInterval(basicGhostTargetMinutes * 60)
                        ),
                        distanceKilometers: guidanceRoute?.distanceKilometers
                    )
                }
            }
            .onChange(
                of: selectedWorkout?.id
            ) { _, _ in
                ghostDraft.load(
                    route: guidanceRoute,
                    settings: settings
                )
            }
            .onChange(of: mode) { _, selected in
                if selected != .structured {
                    basicGoalSelected = false
                    selectedExerciseSource = false
                    builtOwnWorkout = false
                }
                if selected != .route { basicGhostSelected = false }
            }
            .onChange(of: basicGhostTargetMinutes) { _, minutes in
                guard basicGhostSelected else { return }
                ghostDraft.setTargetTimeText(
                    GhostTargetTimeFormatter.string(
                        TimeInterval(minutes * 60)
                    ),
                    distanceKilometers: guidanceRoute?.distanceKilometers
                )
            }
            .onChange(of: environment) { _, newValue in
                if newValue != .outdoor {
                    basicGhostSelected = false
                }
                if newValue != .outdoor,
                   mode == .route {
                    mode = .free
                    selectedRoute = nil
                }

                if newValue != .outdoor {
                    routeGuardianDraft.enabled = false
                    ghostDraft.enabled = false
                    autoPausePreference = .off
                }
            }
        }
    }

    @MainActor
    private func loadRunSetup() async {
        guard !didResolveSetupMode else { return }
        if let invited = social.takePreparedQuickTrainFriends() {
            selectedFriendIDs = invited
        }

        if !didResolveSetupMode {
            isAdvancedSetup = false
            // Only a new free run uses the preferred environment.
            // Routes, templates and planned/competition sessions retain their own configuration.
            if plannedSession == nil && mode == .free && selectedRoute == nil &&
                selectedWorkout == nil && advancedWorkout == nil {
                environment = settings.defaultFreeRunEnvironment == .treadmill ? .indoor : settings.defaultFreeRunEnvironment
            }

        }

        if !didLoadAudioCoachDefaults {
            audioCoachDraft.load(from: settings, standardActivity: .running)
            // Plan/individual workout choices supersede global defaults.
            // Never write these session-scoped overrides back to Settings.
            if let savedCoach = selectedWorkout?.launchAudioCoachConfiguration ??
                plannedSession?.audioCoachConfiguration {
                audioCoachDraft.load(configuration: savedCoach)
            }
            didLoadAudioCoachDefaults = true
        }

        // Quick workouts are session-local. Re-read the
        // Settings default every time this sheet is presented so a
        // playlist chosen for the previous workout is never carried
        // into a new one unless it is explicitly the global default.
        selectedSpotifyPlaylist =
            selectedWorkout?.launchSpotifyPlaylist ??
            settings.spotifyDefaultPlaylist
        spotifyAutoplay =
            selectedWorkout?.launchSpotifyAutoplayOnStart ??
            (settings.spotifyAutoplayLinkedPlaylists &&
             selectedSpotifyPlaylist != nil)

        if !didLoadGuidanceDefaults {
            routeGuardianDraft.load(
                from: settings
            )
            ghostDraft.load(
                route: guidanceRoute,
                settings: settings
            )
            didLoadGuidanceDefaults = true
        }

        // Seed all synchronous settings before the shared editor mounts.
        if selectedGearIDs.isEmpty {
            selectedGearIDs = gear.initialGearSelection(for: .running)
        }
        didResolveSetupMode = true

        if spotify.isConnected && spotify.playlists.isEmpty {
            await spotify.refreshPlaylists()
        }
        await registeredIPad.refresh(for: session.profile.userID)

        if social.trainingPartners.isEmpty {
            await social.refresh()
        }

        if gear.items.isEmpty {
            await gear.refresh()
        }

        if selectedGearIDs.isEmpty {
            selectedGearIDs =
                gear.initialGearSelection(
                    for: .running
                )
        }

        routeLocationProbe.refresh()
    }

    private var directRunInitialBlocks: [WorkoutTemplateBlock] {
        if let route = selectedRoute, mode == .route {
            return [ATHLTHQuickRunTimelineAdapter.routeBlock(
                routeID: route.id, title: route.title,
                distanceMeters: route.distanceKilometers * 1_000, phase: .main)]
        }
        return runBuilderInitialBlocks
    }

    private var directRunInitialExtras: ATHLTHWorkoutPlannerExtras {
        ATHLTHWorkoutPlannerExtras(
            gearIDs: advancedWorkout?.gearIDs ?? (selectedGearIDs.isEmpty ? nil : Array(selectedGearIDs)),
            spotifyPlaylist: advancedWorkout?.spotifyPlaylist ?? selectedSpotifyPlaylist,
            spotifyAutoplayOnStart: advancedWorkout?.spotifyAutoplayOnStart ?? spotifyAutoplay,
            spotifyIntervalTrack: advancedWorkout?.spotifyIntervalTrack,
            audioCoachConfiguration: advancedWorkout?.audioCoachConfiguration ?? audioCoachConfiguration,
            routeAlertConfiguration: advancedWorkout?.routeAlertConfiguration ?? routeGuardianDraft.configuration,
            ghostTargetDurationSeconds: advancedWorkout?.ghostTargetDurationSeconds ??
                (ghostDraft.enabled ? ghostDraft.targetDuration : nil),
            ghostUpdates: advancedWorkout?.ghostUpdates,
            intervalGhostConfiguration: advancedWorkout?.resolvedWorkoutBlocks.compactMap(\.intervalGhostConfiguration).first
        )
    }

    private var directRunStudio: some View {
        WorkoutTemplateBuilderView(
            initialTitle: advancedWorkout?.title ?? selectedWorkout?.title ?? selectedRoute?.title ?? quickWorkoutName,
            initialBlocks: directRunInitialBlocks,
            initialRouteID: advancedWorkout?.routeID ?? selectedWorkout?.routeID ?? selectedRoute?.id,
            initialExtras: directRunInitialExtras,
            draftContext: "quick-run-advanced",
            initialActivity: .running,
            onValidateSave: { ATHLTHQuickRunTimelineAdapter.validationError(for: $0) },
            initialRunEnvironment: environment,
            quickStartFooter: { canStart, advanced, snapshot in
                AnyView(runStartBar(canStartOverride: canStart, prepare: {
                    guard let workout = snapshot() else { return false }
                    return prepareDirectRun(workout, advanced: advanced)
                }, simpleOverride: !advanced))
            },
            quickStartCompleted: $directRunLaunchCompleted,
            quickStartBusy: launchInProgress || pendingStartDate != nil,
            onQuickStartOptions: { showingDirectRunOptions = true }
        )
    }

    private var directRunOptions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                WorkoutFriendPicker(selectedFriendIDs: $selectedFriendIDs)
                if !selectedFriendIDs.isEmpty {
                    WorkoutSocialModePicker(mode: $socialMode)
                }
                ATHLTHQuickWorkoutPetPicker(selectedPetIDs: $selectedPetIDs)
                if ATHLTHDeviceRole.isIPhone && registeredIPad.hasRegisteredIPad {
                    Toggle(ATHLTHLocalization.choose(
                        english: "Show workout on iPad", norwegian: "Vis økten på iPad"
                    ), isOn: $shareThisWorkoutOnIPad)
                }
            }
            .padding()
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Start options", norwegian: "Oppstartsinnstillinger"
        ))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Freeze the validated editor snapshot at the explicit start or delay
    /// action. Never record from a stale preview or save a library copy.
    private func prepareDirectRun(_ workout: PlannedSession, advanced: Bool) -> Bool {
        guard !launchInProgress else { return false }
        if let issue = ATHLTHQuickRunTimelineAdapter.validationError(for: workout) {
            launchFailure = issue
            return false
        }
        directRunSimplePresentation = !advanced
        // Do not persist a recipe's complexity as a global UI preference.
        // Do not replace the editor's source title, route or recipe.
        // A failed launch must still reopen the same account-scoped draft.
        directRunLaunchSnapshot = workout
        launchFailure = nil
        return true
    }

    /// Advanced reuses the Basic workout-details hierarchy, but keeps
    /// its full mode and coaching tools below the compact identity card.
    private var runSetupToolsRow: some View {
        ATHLTHQuickStartToolsRow(
            activity: .running,
            advanced: isAdvancedSetup,
            showOnIPad: $shareThisWorkoutOnIPad,
            // Installation detection must be verified before
            // offering a remote live-sharing control.
            iPadAvailable: ATHLTHDeviceRole.isIPhone && registeredIPad.hasRegisteredIPad,
            activeTools: simpleActiveRunTools,
            detail: { tool in runStartToolDetail(tool) }
        )
    }

    private var runAdvancedSettings: some View {
        ScrollView {
            VStack(spacing: 16) {
                if watchConnected || ATHLTHDeviceRole.isIPad {
                    watchStartingScreenCard
                }
                runSetupToolsRow
            }
            .padding()
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Workout settings", norwegian: "Øktinnstillinger"
        ))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var watchStartingScreenCard: some View {
        ATHLTHPlanSurface(density: .compact) {
            VStack(alignment: .leading, spacing: 8) {
                Label(ATHLTHLocalization.choose(
                    english: "Apple Watch starting screen",
                    norwegian: "Startskjerm på Apple Watch"
                ), systemImage: "applewatch")
                .font(.subheadline.weight(.semibold))
                Picker(
                    ATHLTHLocalization.choose(
                        english: "Starting screen", norwegian: "Startskjerm"
                    ),
                    selection: $watchCompetitionStart
                ) {
                    Text(ATHLTHLocalization.choose(
                        english: "Standard", norwegian: "Vanlig"
                    )).tag(false)
                    Text(ATHLTHLocalization.choose(
                        english: "Competition", norwegian: "Konkurranse"
                    )).tag(true)
                }
                .pickerStyle(.segmented)
                Text(ATHLTHLocalization.choose(
                    english: "Only changes the first Watch page. Swipe up or down for the others.",
                    norwegian: "Endrer kun første Watch-side. Sveip opp eller ned for de andre."
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var advancedWorkoutDetailsCard: some View {
        ATHLTHWorkoutDetailsCard(
            activityTitle: ATHLTHLocalization.choose(
                english: "Running", norwegian: "Løping"
            ),
            symbol: "figure.run",
            name: $quickWorkoutName
        ) {
            ATHLTHQuickCardioEnvironmentRow(environment: $environment)
        }
    }

    private var runSetupModeButton: some View {
        Button {
            if mode == .route, selectedRoute != nil { routeBuilderPhase = .main }
            showingDetailedWorkoutBuilder = true
        } label: {
            Label(ATHLTHLocalization.choose(english: "Workout builder", norwegian: "Øktbygger"),
                  systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityIdentifier("athlth-quick-run-builder")
        .disabled(plannedSession != nil)
    }

    private var chosenRunType: ATHLTHQuickStartType {
        switch mode {
        case .free: return .free
        case .route: return .route
        case .structured: return selectedExerciseSource ? .exercises : .workout
        }
    }

    private var hasSelectedRunContent: Bool {
        switch mode {
        case .free: return false
        case .route: return selectedRoute != nil
        case .structured: return advancedWorkout != nil || selectedWorkout != nil || basicGoalSelected
        }
    }

    @ViewBuilder
    private var quickStartTypePicker: some View {
        if isAdvancedSetup && hasSelectedRunContent && !showingAllRunTypes {
            HStack(spacing: 12) {
                Image(systemName: builtOwnWorkout ? "slider.horizontal.3" : chosenRunType.symbol)
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 40, height: 40)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
                Text(builtOwnWorkout
                    ? ATHLTHLocalization.choose(english: "Custom run", norwegian: "Egen løpeøkt")
                    : chosenRunType.title(for: .running))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 4)
                Button {
                    showingAllRunTypes = true
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Change type", norwegian: "Bytt type"), systemImage: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-quick-run-change-type")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .athlthTrainPaper()
        } else {
            ATHLTHQuickStartTypeSelector(
                activity: .running,
                advanced: isAdvancedSetup,
                selection: Binding(get: { chosenRunType }, set: { _ in }),
                routeAllowed: environment == .outdoor
            ) { type in
                switch type {
                case .free:
                    mode = .free
                    selectedRoute = nil
                    selectedWorkout = nil
                    advancedWorkout = nil
                    if environment == .treadmill { environment = .indoor }
                    selectedExerciseSource = false
                    builtOwnWorkout = false
                    basicGoalSelected = false
                    basicGhostSelected = false
                    routeWarmup = .disabled
                    showingAllRunTypes = false
                case .route:
                    // Keep the current recipe until a route is actually chosen.
                    showingRoutes = true
                case .workout:
                    showingRunningLibrary = true
                case .exercises:
                    showingRunningExercises = true
                case .competition:
                    break
                }
            }
            if hasSelectedRunContent && showingAllRunTypes {
                Button(ATHLTHLocalization.choose(english: "Keep current type", norwegian: "Behold valgt type")) {
                    showingAllRunTypes = false
                }
                .font(.caption.weight(.semibold))
                .tint(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var simpleRunFavorites: some View {
        let records = favorites.favorites.filter { $0.userID == session.profile.userID }
        let routes = environment == .outdoor ? records.filter { $0.itemType == .route }.compactMap { item in
            session.savedRoutes.first { $0.id.uuidString.lowercased() == item.itemID.lowercased() }
        } : []
        let workouts = records.filter { $0.itemType == .workout }.compactMap { item in
            runningLibrary.allTemplates.first { $0.id.uuidString.lowercased() == item.itemID.lowercased() }
        }
        if !routes.isEmpty || !workouts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(ATHLTHLocalization.choose(english: "Your favorites", norwegian: "Dine favoritter"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(routes.prefix(3))) { route in
                    ATHLTHSimpleFavoriteAction(title: route.title, symbol: "map") {
                        selectedRoute = route
                        selectedWorkout = nil
                        advancedWorkout = nil
                        basicGoalSelected = false
                        basicGhostSelected = false
                        selectedExerciseSource = false
                        builtOwnWorkout = false
                        routeWarmup = .disabled
                        mode = .route
                        showingAllRunTypes = false
                    }
                }
                ForEach(Array(workouts.prefix(3))) { workout in
                    ATHLTHSimpleFavoriteAction(title: workout.title, symbol: "list.bullet.clipboard") {
                        advancedWorkout = nil
                        selectedRoute = nil
                        selectedWorkout = workout
                        selectedExerciseSource = false
                        builtOwnWorkout = false
                        basicGoalSelected = false
                        basicGhostSelected = false
                        if let importedEnvironment = workout.launchRunEnvironment {
                            environment = importedEnvironment
                        }
                        mode = .structured
                        showingAllRunTypes = false
                    }
                }
            }
        }
    }

    private var simpleRunSummary: String {
        if let plannedSession { return plannedSession.title }
        if basicGoalSelected {
            return ATHLTHLocalization.choose(
                english: "Run with a goal", norwegian: "Løping med mål")
        }
        if basicGhostSelected, let selectedRoute {
            return "Ghost Race · " + selectedRoute.title
        }
        if mode == .route, let selectedRoute { return selectedRoute.title }
        if mode == .structured,
           let title = advancedWorkout?.title ?? selectedWorkout?.title {
            return title
        }
        return ATHLTHLocalization.choose(
            english: "Run at your own pace", norwegian: "Løp i ditt eget tempo")
    }

    private var simpleRunGoalActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            // A goal recipe must never silently overwrite a selected workout.
            if mode == .free && !basicGoalSelected {
                ATHLTHQuickStartBuildButton(title: ATHLTHLocalization.choose(
                    english: "Set a goal", norwegian: "Sett et mål")) {
                    basicGoalSelected = true
                    mode = .structured
                }
            }
            if mode == .route && selectedRoute != nil && environment == .outdoor {
                Toggle("Ghost Race", isOn: $basicGhostSelected)
                    .tint(ATHLTHPlanDesign.accentInk)
                    .padding(12)
                    .frame(minHeight: 44)
                    .athlthTrainPaper()
            }
        }
    }

    private var buildOwnRunButton: some View {
        Button {
            routeBuilderPhase = nil
            showingDetailedWorkoutBuilder = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle")
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Build your own workout", norwegian: "Bygg egen økt"))
                        .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(english: "Combine routes, exercises and workout phases.", norwegian: "Kombiner ruter, løpeøvelser og deløkter."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(12)
            .frame(minHeight: 54)
            .athlthTrainPaper()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-quick-run-build-own")
    }

    private var routeBuildActions: some View {
        Menu {
            Button {
                routeBuilderPhase = .warmup
                showingDetailedWorkoutBuilder = true
            } label: {
                Label(ATHLTHLocalization.choose(english: "Use route as warm-up", norwegian: "Bruk ruten som oppvarming"), systemImage: "figure.run")
            }
            Button {
                routeBuilderPhase = .main
                showingDetailedWorkoutBuilder = true
            } label: {
                Label(ATHLTHLocalization.choose(english: "Use route as main section", norwegian: "Bruk ruten som hoveddel"), systemImage: "map")
            }
            Button {
                routeBuilderPhase = .cooldown
                showingDetailedWorkoutBuilder = true
            } label: {
                Label(ATHLTHLocalization.choose(english: "Use route as cool-down", norwegian: "Bruk ruten som nedjogging"), systemImage: "figure.walk")
            }
        } label: {
            Label(ATHLTHLocalization.choose(english: "Build on this route", norwegian: "Bygg videre på ruten"), systemImage: "plus.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .padding(.horizontal, 12)
                .athlthTrainPaper()
        }
        .accessibilityIdentifier("athlth-quick-run-build-on-route")
    }

    private var runBuilderInitialBlocks: [WorkoutTemplateBlock] {
        if let phase = routeBuilderPhase, let selectedRoute {
            return [ATHLTHQuickRunTimelineAdapter.routeBlock(
                routeID: selectedRoute.id, title: selectedRoute.title,
                distanceMeters: selectedRoute.distanceKilometers * 1_000,
                phase: phase)]
        }
        if basicGoalSelected { return basicGoalWorkout.resolvedWorkoutBlocks }
        return advancedWorkout?.resolvedWorkoutBlocks ?? selectedWorkout.map {
            ATHLTHQuickRunTimelineAdapter.editorBlocks(from: $0)
        } ?? []
    }

    private func selectRunningExercise(_ blocks: [WorkoutTemplateBlock]) {
        let workout = ATHLTHQuickRunTimelineAdapter.exerciseWorkout(
            from: blocks, environment: environment
        )
        if let issue = ATHLTHQuickRunTimelineAdapter.validationError(for: workout) {
            launchFailure = issue
            return
        }
        selectedExerciseSource = true
        builtOwnWorkout = false
        showingAllRunTypes = false
        basicGoalSelected = false
        basicGhostSelected = false
        selectedRoute = nil
        selectedWorkout = nil
        advancedWorkout = workout
        environment = ATHLTHQuickRunTimelineAdapter.environment(for: workout)
        quickWorkoutName = workout.title
        launchFailure = nil
        mode = .structured
    }

    private func chooseStructuredContent() {
        if builtOwnWorkout { showingDetailedWorkoutBuilder = true }
        else if selectedExerciseSource { showingRunningExercises = true }
        else { showingRunningLibrary = true }
    }

    private var simpleActiveRunTools: Set<ATHLTHQuickStartTool> {
        var tools: Set<ATHLTHQuickStartTool> = []
        if audioCoachDraft.enabled || (selectedRoute != nil && routeGuardianDraft.enabled) { tools.insert(.guidance) }
        if selectedSpotifyPlaylist != nil { tools.insert(.spotify) }
        if !selectedGearIDs.isEmpty { tools.insert(.equipment) }
        if !selectedPetIDs.isEmpty { tools.insert(.companion) }
        if !selectedFriendIDs.isEmpty { tools.insert(.partner) }
        return tools
    }

    @ViewBuilder
    private func runStartToolDetail(_ tool: ATHLTHQuickStartTool) -> some View {
        switch tool {
        case .spotify:
            QuickStartSpotifyCard(
                captureDevice: captureDevice,
                playlist: $selectedSpotifyPlaylist,
                autoplay: $spotifyAutoplay
            ) { showingSpotifyPicker = true }
        case .guidance:
            if isAdvancedSetup {
                quickRunGuidanceCard
            } else {
                Toggle(
                    "Audio Coach",
                    isOn: $audioCoachDraft.enabled
                )
                .tint(ATHLTHPlanDesign.accentInk)
                .disabled(!session.canAccess(.audioCoach))
                if audioCoachDraft.enabled {
                    NavigationLink {
                        PerWorkoutAudioCoachView(
                            draft: $audioCoachDraft,
                            showRouteOptions: selectedRoute != nil,
                            showStructuredOptions: (mode == .structured && (basicGoalSelected || selectedWorkout != nil || advancedWorkout != nil)) || plannedSession != nil,
                            triggerAvailability: selectedWorkout.map {
                                ATHLTHCoachTriggerAvailability.running(
                                    steps: watchRunningWorkoutTransfer(from: $0).steps,
                                    hasRoute: guidanceRoute != nil,
                                    isOutdoor: environment == .outdoor)
                            } ?? .basicCoach(activity: .running, hasRoute: guidanceRoute != nil,
                                structured: (mode == .structured && (basicGoalSelected || advancedWorkout != nil)) || plannedSession != nil),
                            simpleMode: true
                        )
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Choose what to hear", norwegian: "Velg hva du vil høre"), systemImage: "waveform")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!session.canAccess(.audioCoach))
                }
                if mode == .route && selectedRoute != nil {
                    Toggle(
                        ATHLTHLocalization.choose(
                            english: "Route guidance",
                            norwegian: "Ruteveiledning"
                        ),
                        isOn: $routeGuardianDraft.enabled
                    )
                    .tint(ATHLTHPlanDesign.accentInk)
                }
            }
        case .equipment:
            WorkoutGearSelectionCard(
                selectedGearIDs: $selectedGearIDs, activity: .running
            )
        case .companion:
            ATHLTHQuickWorkoutPetPicker(selectedPetIDs: $selectedPetIDs)
        case .partner:
            WorkoutFriendPicker(selectedFriendIDs: $selectedFriendIDs)
            if !selectedFriendIDs.isEmpty {
                WorkoutSocialModePicker(mode: $socialMode)
            }
        case .iPad:
            EmptyView()
        }
    }

    @ViewBuilder
    private var basicSelectedContent: some View {
        if mode == .structured && (advancedWorkout != nil || selectedWorkout != nil) {
            ATHLTHPlanSurface(density: .compact) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ATHLTHLocalization.choose(
                            english: "Selected workout", norwegian: "Valgt økt"))
                            .font(.headline)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        if let summary = selectedWorkout?.summary, !summary.isEmpty {
                            Text(summary)
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                    Button(ATHLTHLocalization.choose(english: "Change", norwegian: "Endre")) {
                        chooseStructuredContent()
                    }
                    .buttonStyle(.bordered)
                    .tint(ATHLTHTrainDesign.bronze)
                }
                Button {
                    if selectedExerciseSource, let blocks = advancedWorkout?.resolvedWorkoutBlocks,
                       blocks.count == 1, let block = blocks.first, block.kind == .run, block.groupID == nil {
                        cardioExerciseDraft = ATHLTHQuickCardioDraft(block: block)
                    } else {
                        showingDetailedWorkoutBuilder = true
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Customize every phase", norwegian: "Tilpass økten"), systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                ATHLTHRunQuickStartPlanPreview(workout: selectedWorkout, plannedSession: advancedWorkout, compactBasic: true)
            }
        } else if mode == .route, environment == .outdoor, let selectedRoute {
            VStack(alignment: .leading, spacing: 10) {
                if selectedRoute.coordinates.count >= 2 {
                    RouteMapSnapshotThumbnail(route: selectedRoute, height: 152)
                        .accessibilityIdentifier("athlth-quick-basic-route-map")
                }
                basicSelectedRowContent
            }
            .padding(12)
            .athlthTrainPaper()
        } else {
            basicSelectedRow
        }
    }

    private var basicSelectedRow: some View {
        basicSelectedRowContent
            .padding(12)
            .athlthTrainPaper()
    }

    private var basicSelectedRowContent: some View {
        HStack(spacing: 10) {
            Image(systemName: mode == .route ? "map" : "list.bullet.rectangle")
                .foregroundStyle(ATHLTHTrainDesign.bronze)
            VStack(alignment: .leading, spacing: 3) {
                Text(mode == .route
                    ? selectedRoute?.title ?? ATHLTHLocalization.choose(
                        english: "Choose route", norwegian: "Velg rute"
                      )
                    : advancedWorkout?.title ??
                      selectedWorkout?.title ?? ATHLTHLocalization.choose(
                        english: "Choose workout", norwegian: "Velg treningsøkt"
                      ))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .lineLimit(mode == .route ? 2 : 1)
                if mode == .route, let selectedRoute {
                    Text(String(format: "%.1f km", selectedRoute.distanceKilometers))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Button(ATHLTHLocalization.choose(
                english: "Change", norwegian: "Endre"
            )) {
                if mode == .route { showingRoutes = true }
                else { chooseStructuredContent() }
            }
            .buttonStyle(.bordered)
            .tint(ATHLTHTrainDesign.bronze)
        }
    }

    @ViewBuilder
    private var selectionCard: some View {
        switch mode {
        case .free:
            ATHLTHPlanSurface(density: .compact) {
                HStack(spacing: 12) {
                    Image(systemName: "location.fill")
                        .foregroundStyle(ATHLTHTheme.accent)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            environment == .treadmill
                                ? ATHLTHLocalization.choose(
                                    english: "Indoor treadmill run",
                                    norwegian: "Innendørs tredemølleøkt"
                                )
                                : "No destination. No target."
                        )
                        .font(.subheadline.weight(.semibold))
                        Text(
                            environment == .treadmill
                                ? ATHLTHLocalization.choose(
                                    english:
                                        "ATHLTH records time and the incline you selected. GPS and route tracking stay off indoors.",
                                    norwegian:
                                        "ATHLTH registrerer tid og valgt stigning. GPS og rutesporing er av innendørs."
                                )
                                : "ATHLTH records your run, GPS route, time, distance and available heart-rate data."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
            }

        case .route:
            ATHLTHPlanSurface(density: .compact) {
                VStack(
                    alignment: .leading,
                    spacing: 12
                ) {
                    if let selectedRoute,
                       selectedRoute
                        .coordinates
                        .count >= 2 {
                        ZStack(
                            alignment: .topLeading
                        ) {
                            RouteMapSnapshotThumbnail(
                                route: selectedRoute,
                                height: 112
                            )

                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Selected route",
                                    norwegian: "Valgt rute"
                                ),
                                systemImage:
                                    "point.3.connected.trianglepath.dotted"
                            )
                            .font(
                                .caption2
                                    .weight(.bold)
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .accentDeep
                            )
                            .padding(
                                .horizontal,
                                9
                            )
                            .padding(
                                .vertical,
                                6
                            )
                            .background(
                                .ultraThinMaterial,
                                in: Capsule()
                            )
                            .padding(9)
                        }
                    }

                    HStack(
                        alignment: .center,
                        spacing: 12
                    ) {
                        VStack(
                            alignment: .leading,
                            spacing: 5
                        ) {
                            HStack(
                                spacing: 7
                            ) {
                                Image(
                                    systemName:
                                        "figure.run"
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .vitality
                                )

                                Text(
                                    selectedRoute?
                                        .title ??
                                    ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Choose a saved route",
                                            norwegian:
                                                "Velg en lagret rute"
                                        )
                                )
                                .font(.headline)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .primaryText
                                )
                                .lineLimit(2)

                                if let selectedRoute {
                                    Image(
                                        systemName:
                                            selectedRouteVisibilityIcon(
                                                selectedRoute
                                                    .visibility
                                            )
                                    )
                                    .font(
                                        .caption2
                                            .weight(
                                                .bold
                                            )
                                    )
                                    .foregroundStyle(
                                        selectedRouteVisibilityTint(
                                            selectedRoute
                                                .visibility
                                        )
                                    )
                                }
                            }

                            if let selectedRoute {
                                HStack(
                                    spacing: 8
                                ) {
                                    Text(
                                        String(
                                            format:
                                                "%.1f km",
                                            selectedRoute
                                                .distanceKilometers
                                        )
                                    )

                                    if let start =
                                            selectedRoute
                                                .startName,
                                       !start.isEmpty,
                                       let end =
                                            selectedRoute
                                                .endName,
                                       !end.isEmpty {
                                        Text("·")
                                        Text(
                                            "\(start) → \(end)"
                                        )
                                        .lineLimit(1)
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                            } else {
                                Text(
                                    session
                                        .savedRoutes
                                        .isEmpty
                                        ? ATHLTHLocalization
                                            .choose(
                                                english:
                                                    "You do not have any saved routes yet.",
                                                norwegian:
                                                    "Du har ingen lagrede ruter ennå."
                                            )
                                        : ATHLTHLocalization
                                            .format(
                                                english:
                                                    "%d routes available",
                                                norwegian:
                                                    "%d ruter tilgjengelig",
                                                session
                                                    .savedRoutes
                                                    .count
                                            )
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                            }
                        }

                        Spacer(
                            minLength: 8
                        )

                        Button {
                            showingRoutes = true
                        } label: {
                            Text(
                                selectedRoute == nil
                                    ? ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Choose",
                                            norwegian:
                                                "Velg"
                                        )
                                    : ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Change",
                                            norwegian:
                                                "Endre"
                                        )
                            )
                        }
                        .buttonStyle(
                            .borderedProminent
                        )
                        .controlSize(.small)
                        .tint(
                            ATHLTHTheme
                                .accentDeep
                        )
                    }

                    if let distance =
                            distanceToSelectedRouteStart,
                       distance > 250 {
                        Divider()

                        HStack(
                            alignment: .top,
                            spacing: 10
                        ) {
                            Image(
                                systemName:
                                    "location.circle.fill"
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .premiumGold
                            )

                            VStack(
                                alignment: .leading,
                                spacing: 4
                            ) {
                                Text(
                                    routeStartDistanceText(
                                        distance
                                    )
                                )
                                .font(
                                    .subheadline
                                        .weight(
                                            .semibold
                                        )
                                )

                                Text(
                                    ATHLTHLocalization.choose(
                                        english:
                                            "You can start anyway, but ATHLTH will mark route progress when you reach the course.",
                                        norwegian:
                                            "Du kan starte uansett, men ATHLTH registrerer rutefremdrift når du når løypen."
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )

                                Button {
                                    openDirectionsToRouteStart()
                                } label: {
                                    Label(
                                        ATHLTHLocalization.choose(
                                            english:
                                                "Directions to start",
                                            norwegian:
                                                "Veibeskrivelse til start"
                                        ),
                                        systemImage:
                                            "arrow.triangle.turn.up.right.diamond.fill"
                                    )
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .padding(.top, 3)
                            }

                            Spacer(
                                minLength: 0
                            )
                        }
                    }

                    if session
                        .savedRoutes
                        .isEmpty {
                        NavigationLink {
                            RunRouteBuilderView()
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Create Route",
                                    norwegian:
                                        "Opprett rute"
                                ),
                                systemImage:
                                    "plus"
                            )
                        }
                    }
                }
            }
            .athlthLightweightCardChrome()

        case .structured:
            ATHLTHPlanSurface(density: .compact) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            advancedWorkout?.title ??
                                selectedWorkout?.title ??
                                "Choose a running workout"
                        )
                        .font(.headline)

                        Text(
                            advancedWorkout.map {
                                ATHLTHLocalization.choose(
                                    english: "\($0.resolvedWorkoutBlocks.count) planned phases",
                                    norwegian: "\($0.resolvedWorkoutBlocks.count) planlagte øktdeler"
                                )
                            } ??
                            selectedWorkout?.summary ??
                                "\(runningLibrary.allTemplates.count) structured workouts available"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                    }

                    Spacer()

                    Button {
                        chooseStructuredContent()
                    } label: {
                        Text(
                            selectedWorkout == nil && advancedWorkout == nil
                                ? "Choose"
                                : "Change"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(ATHLTHTheme.accent)
                }

                Button {
                    showingDetailedWorkoutBuilder = true
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: selectedWorkout == nil && advancedWorkout == nil
                                ? "Build detailed session" : "Customize every phase",
                            norwegian: selectedWorkout == nil && advancedWorkout == nil
                                ? "Bygg detaljert økt" : "Tilpass hver enkelt del"
                        ),
                        systemImage: "slider.horizontal.3"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.top, 9)

                if let advancedWorkout {
                    ATHLTHRunQuickStartPlanPreview(
                        workout: nil, plannedSession: advancedWorkout
                    )
                } else if let workout = selectedWorkout {
                    ATHLTHRunQuickStartPlanPreview(
                        workout: workout, plannedSession: nil
                    )
                    Label(
                        ATHLTHLocalization.counted(
                                workout.blocks.count,
                                englishSingular: "block",
                                englishPlural: "blocks",
                                norwegianSingular: "blokk",
                                norwegianPlural: "blokker"
                            ) +
                        workout.estimatedDistanceMeters.map {
                            String(
                                format: " · %.1f km",
                                $0 / 1_000
                            )
                        }.orEmpty,
                        systemImage: workout.type.systemImage
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 9)
                }
            }
        }
    }

    private var runStickyStartBar: some View {
        runStartBar()
    }

    private func runStartBar(
        canStartOverride: Bool? = nil,
        prepare: (() -> Bool)? = nil,
        simpleOverride: Bool? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if let launchFailure {
                ATHLTHQuickWatchLaunchNotice(message: launchFailure) {
                    self.launchFailure = nil
                }
                .padding(.horizontal, 12)
            }
            if launchInProgress {
                ProgressView(ATHLTHLocalization.choose(
                    english: "Starting workout…", norwegian: "Starter treningsøkten…"
                ))
                .font(.caption)
                .padding(.horizontal, 12)
            }
            if forceBasicSetup {
                Button {
                    cancelPendingQuickRun()
                    captureDevice = .iPhone
                    watchStartMode = .immediate
                    submitQuickRun(captureDevice: .iPhone)
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Start now", norwegian: "Start nå"
                        ),
                        systemImage: "play.fill"
                    )
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(
                        ATHLTHTrainDesign.bronze.gradient,
                        in: RoundedRectangle(cornerRadius: 15)
                    )
                }
                .buttonStyle(.plain)
                .disabled(
                    launchInProgress ||
                    !canSubmitQuickRun(captureDevice: .iPhone)
                )
                .padding(.horizontal, 14)
            } else {
            ATHLTHQuickRunStartFooter(
                watchAvailable: watchConnected || ATHLTHDeviceRole.isIPad,
                canStart: canStartOverride ?? canSubmitQuickRun(captureDevice: .iPhone),
                starting: launchInProgress,
                scheduledDate: pendingStartDate,
                defaultCountdownSeconds: settings.quickRunStartCountdown.rawValue,
                onIPhonePreferred: {
                    guard (prepare?() ?? true) else { return }
                    startWithPreferredCountdown(device: .iPhone)
                },
                onWatchPreferred: {
                    guard (prepare?() ?? true) else { return }
                    startWithPreferredCountdown(device: .appleWatch)
                },
                onIPhoneNow: {
                    guard (prepare?() ?? true) else { return }
                    cancelPendingQuickRun()
                    captureDevice = .iPhone
                    watchStartMode = .immediate
                    submitQuickRun(captureDevice: .iPhone)
                },
                onWatchNow: {
                    guard (prepare?() ?? true) else { return }
                    cancelPendingQuickRun()
                    captureDevice = .appleWatch
                    watchStartMode = .immediate
                    submitQuickRun(captureDevice: .appleWatch)
                },
                onWatchCountDown: {
                    guard (prepare?() ?? true) else { return }
                    cancelPendingQuickRun()
                    captureDevice = .appleWatch
                    watchStartMode = .afterThirtySeconds
                    submitQuickRun(captureDevice: .appleWatch)
                },
                onWatchManual: {
                    guard (prepare?() ?? true) else { return }
                    cancelPendingQuickRun()
                    captureDevice = .appleWatch
                    watchStartMode = .onWatch
                    submitQuickRun(captureDevice: .appleWatch)
                },
                onDelay: { device, seconds in
                    guard (prepare?() ?? true) else { return }
                    scheduleQuickRun(device: device, after: seconds)
                },
                onCancelDelay: cancelPendingQuickRun,
                simpleMode: simpleOverride ?? !isAdvancedSetup
            )
            }
        }
    }

    private func startWithPreferredCountdown(device: WorkoutCaptureDevice) {
        guard canSubmitQuickRun(captureDevice: device), !launchInProgress else { return }
        cancelPendingQuickRun()
        captureDevice = device
        watchStartMode = .immediate
        // Native Watch countdown works independently of the phone.
        let seconds = settings.quickRunStartCountdown.rawValue
        if device == .appleWatch && seconds == 30 {
            watchStartMode = .afterThirtySeconds
            submitQuickRun(captureDevice: device)
        } else if seconds > 0 {
            scheduleQuickRun(device: device, after: seconds)
        } else {
            submitQuickRun(captureDevice: device)
        }
    }

    private func cancelPendingQuickRun() {
        delayedStartTask?.cancel()
        delayedStartTask = nil
        pendingStartDate = nil
        pendingStartDevice = nil
    }

    private func scheduleQuickRun(
        device: WorkoutCaptureDevice, after seconds: Int
    ) {
        guard seconds > 0, canSubmitQuickRun(captureDevice: device) else {
            return
        }
        cancelPendingQuickRun()
        pendingStartDevice = device
        pendingStartDate = Date().addingTimeInterval(TimeInterval(seconds))
        delayedStartTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, scenePhase == .active else { return }
            firePendingQuickRun()
        }
    }

    private func firePendingQuickRun() {
        guard !launchInProgress, let date = pendingStartDate,
              date <= Date(), let device = pendingStartDevice,
              scenePhase == .active else { return }
        cancelPendingQuickRun()
        captureDevice = device
        watchStartMode = .immediate
        quickDisplayDate = Date()
        submitQuickRun(captureDevice: device)
    }

    private var basicGoalWorkout: PlannedSession {
        ATHLTHBasicRunGoalRecipe.make(
            id: basicGoalWorkoutID,
            title: quickWorkoutName,
            kind: basicGoals.contains(.distance) ? .distance
                : (basicGoals.contains(.time) ? .time
                    : (basicGoals.contains(.pace) ? .pace : .heartRateZone)),
            distanceKilometers: basicGoalDistanceKilometers,
            timeMinutes: basicGoalTimeMinutes,
            paceSecondsPerKilometer: basicGoalPaceSecondsPerKilometer,
            heartRateZone: basicGoalHeartRateZone,
            environment: environment,
            selectedGoals: basicGoals
        )
    }

    private var basicGoalSetupCard: some View {
        ATHLTHPlanSurface(density: .compact) {
            VStack(alignment: .leading, spacing: 12) {
                Label(ATHLTHLocalization.choose(
                    english: "Your running goal", norwegian: "Ditt løpemål"
                ), systemImage: "target")
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(ATHLTHLocalization.choose(
                    english: "Combine goals", norwegian: "Kombiner mål"
                ))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ], spacing: 8) {
                    ForEach(ATHLTHBasicRunGoalKind.allCases) { kind in
                        let selected = basicGoals.contains(kind)
                        Button {
                            if selected {
                                // Always retain at least one goal.
                                if basicGoals.count > 1 { basicGoals.remove(kind) }
                            } else {
                                basicGoals.insert(kind)
                            }
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: selected
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                                Text(kind.title)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 46)
                            .background(selected
                                ? ATHLTHTrainDesign.paleGold.opacity(0.65)
                                : Color.white,
                                in: RoundedRectangle(cornerRadius: 13))
                            .overlay {
                                RoundedRectangle(cornerRadius: 13)
                                    .strokeBorder(
                                        ATHLTHTrainDesign.bronze.opacity(
                                            selected ? 0.55 : 0.16),
                                        lineWidth: selected ? 1.2 : 0.8)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
                if basicGoals.contains(.distance) {
                    Stepper(
                        "\(basicGoalDistanceKilometers) km",
                        value: $basicGoalDistanceKilometers, in: 1...42
                    )
                }
                if basicGoals.contains(.time) {
                    Stepper(
                        "\(basicGoalTimeMinutes) min",
                        value: $basicGoalTimeMinutes, in: 5...240, step: 5
                    )
                }
                if basicGoals.contains(.pace) {
                    Stepper(
                        String(format: "%d:%02d min/km",
                               basicGoalPaceSecondsPerKilometer / 60,
                               basicGoalPaceSecondsPerKilometer % 60),
                        value: $basicGoalPaceSecondsPerKilometer,
                        in: 180...900, step: 5
                    )
                }
                if basicGoals.contains(.heartRateZone) {
                    Stepper(
                        ATHLTHLocalization.choose(
                            english: "Heart rate zone", norwegian: "Pulssone"
                        ) + " \(basicGoalHeartRateZone)",
                        value: $basicGoalHeartRateZone, in: 1...5
                    )
                }
                if basicGoals.contains(.distance) && basicGoals.contains(.time) &&
                    basicGoals.contains(.pace) &&
                    abs(basicGoalDistanceKilometers * basicGoalPaceSecondsPerKilometer -
                        basicGoalTimeMinutes * 60) > 60 {
                    Label(ATHLTHLocalization.choose(
                        english: "Your distance, time and pace do not match. Adjust a target to make them consistent.",
                        norwegian: "Distanse, tid og tempo stemmer ikke overens. Juster et mål slik at de passer sammen."),
                        systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if basicGoals.contains(.distance) && basicGoals.contains(.time) {
                    Text(ATHLTHLocalization.choose(
                        english: "Distance completes the run phase; time is a target to aim for.",
                        norwegian: "Distanse avslutter løpedelen. Tiden er målet du prøver å nå."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                } else if !basicGoals.contains(.distance) && !basicGoals.contains(.time) {
                    Text(ATHLTHLocalization.choose(
                        english: "Open run: finish when ready. Audio Coach helps maintain your targets.",
                        norwegian: "Åpen økt: avslutt når du ønsker. Audio Coach hjelper deg å holde målene."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                if isAdvancedSetup {
                    Button {
                        showingDetailedWorkoutBuilder = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Edit in workout builder",
                            norwegian: "Rediger i øktbyggeren"
                        ), systemImage: "slider.horizontal.3")
                    }
                    .font(.subheadline.weight(.medium))
                    .tint(ATHLTHTrainDesign.bronze)
                }
            }
        }
    }

    private var basicGhostSetupCard: some View {
        ATHLTHPlanSurface(density: .compact) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Ghost Race", systemImage: "figure.run.circle")
                    .font(.headline)
                if selectedRoute == nil {
                    Button {
                        showingRoutes = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Choose a route",
                            norwegian: "Velg rute"
                        ), systemImage: "map")
                    }
                } else {
                    Stepper(
                        ATHLTHLocalization.choose(
                            english: "Target finish", norwegian: "Måltid"
                        ) + ": \(basicGhostTargetMinutes) min",
                        value: $basicGhostTargetMinutes, in: 5...360, step: 5
                    )
                    Text(ATHLTHLocalization.choose(
                        english: "The Ghost starts on the saved outdoor course. Change the target in Advanced for finer pacing.",
                        norwegian: "Ghost starter på valgt utendørsrute. I Avansert kan du justere tempoet mer detaljert."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        }
    }

    private func canSubmitQuickRun(
        captureDevice:
            WorkoutCaptureDevice
    ) -> Bool {
        if captureDevice == .appleWatch,
           !watchConnected,
           !ATHLTHDeviceRole.isIPad {
            return false
        }

        if usesDirectRunStudio { return directRunLaunchSnapshot != nil }
        switch mode {
        case .free:
            return true
        case .route:
            return selectedRoute != nil
        case .structured:
            return basicGoalSelected ||
                advancedWorkout != nil || selectedWorkout != nil
        }
    }

    private func submitQuickRun(
        captureDevice:
            WorkoutCaptureDevice
    ) {
        guard !launchInProgress else { return }
        guard canSubmitQuickRun(
            captureDevice:
                captureDevice
        ) else {
            return
        }

        let friends = social.resolvedQuickTrainPartners(selectedFriendIDs)

        var routeAlerts =
            routeGuardianDraft
                .configuration
        if environment != .outdoor || (!isAdvancedSetup && guidanceRoute == nil) {
            routeAlerts.enabled = false
        }

        launchFailure = nil
        // The environment chosen in Workout Details is authoritative.
        // A previously selected structured workout must not override it.
        let direct = usesDirectRunStudio ? directRunLaunchSnapshot : nil
        let mode: RunQuickStartMode = direct != nil ? .structured : self.mode
        let runEnvironment = direct.map { ATHLTHQuickRunTimelineAdapter.environment(for: $0) } ?? environment
        let launchAdvancedWorkout: PlannedSession? =
            direct ?? (basicGoalSelected ? basicGoalWorkout : advancedWorkout)
        // A direct Studio launch owns its session settings. Parent defaults
        // remain a fallback only for settings without an explicit override.
        if let direct {
            routeAlerts = direct.routeAlertConfiguration ?? routeAlerts
            if runEnvironment != .outdoor || direct.routeID == nil { routeAlerts.enabled = false }
        }
        let basicGhostTarget: TimeInterval? = basicGhostSelected &&
            mode == .route && guidanceRoute != nil && environment == .outdoor
            ? TimeInterval(basicGhostTargetMinutes * 60) : nil
        var configuration = RunQuickStartConfiguration(
                mode: mode,
                route:
                    mode == .route
                        ? selectedRoute
                        : nil,
                workout:
                    mode == .structured && direct == nil
                        ? selectedWorkout
                        : nil,
                captureDevice:
                    captureDevice,
                environment: runEnvironment,
                treadmillInclinePercent:
                    runEnvironment == .treadmill
                        ? launchAdvancedWorkout?.resolvedWorkoutBlocks
                            .first(where: { $0.kind == .run })?
                            .treadmillInclinePercent ?? 0
                        : nil,
                audioCoach: session.canAccess(.audioCoach)
                    ? (direct?.audioCoachConfiguration ??
                        (audioCoachDraft.enabled ? audioCoachConfiguration : .disabled))
                    : .disabled,
                routeAlerts:
                    routeAlerts,
                ghostTargetDurationSeconds:
                    direct != nil ? direct?.ghostTargetDurationSeconds : basicGhostTarget ?? (
                        isAdvancedSetup && ghostDraft.enabled &&
                        guidanceRoute != nil ? ghostDraft.targetDuration : nil
                    ),
                ghostUpdates:
                    direct != nil ? direct?.ghostUpdates : basicGhostTarget != nil
                        ? settings.ghostRaceAudioConfiguration
                        : (isAdvancedSetup && guidanceRoute != nil &&
                           ghostDraft.enabled && ghostDraft.targetDuration != nil
                            ? ghostDraft.resolvedUpdates(
                                fallback: settings.ghostRaceAudioConfiguration
                              ) : nil),
                autoPauseEnabled:
                    runEnvironment == .outdoor &&
                    settings.autoPauseOutdoorWorkouts,
                spotifyPlaylist:
                    direct != nil ? (direct?.spotifyAutoplayOnStart == true ? direct?.spotifyPlaylist : nil) :
                    (isAdvancedSetup ||
                     selectedWorkout?.launchSpotifyAutoplayOnStart == true ||
                     (captureDevice == .iPhone && spotify.isConnected)) &&
                    spotifyAutoplay
                        ? selectedSpotifyPlaylist
                        : nil,
                spotifyAutoplay:
                    direct != nil ? (direct?.spotifyAutoplayOnStart == true && direct?.spotifyPlaylist != nil) :
                    (isAdvancedSetup ||
                     selectedWorkout?.launchSpotifyAutoplayOnStart == true ||
                     (captureDevice == .iPhone && spotify.isConnected)) &&
                    spotifyAutoplay &&
                    selectedSpotifyPlaylist != nil,
                friends: friends,
                socialMode:
                    socialMode,
                gearIDs: direct?.gearIDs.map { Set($0) } ?? selectedGearIDs,
                watchStartMode: watchStartMode,
                customWorkoutTitle: mode == .structured &&
                    advancedWorkout != nil ? nil : quickWorkoutName
            )
        configuration.petIDs = selectedPetIDs
        configuration.simplePresentation = direct != nil ? directRunSimplePresentation : !isAdvancedSetup
        configuration.advancedWorkout = mode == .structured
            ? launchAdvancedWorkout.map {
                ATHLTHQuickRunTimelineAdapter.withEnvironment(
                    $0, environment: runEnvironment
                )
            } : nil
        configuration.routeWarmup = mode == .route ? routeWarmup : .disabled
        configuration.ghostPacingStrategy = ghostDraft.pacingStrategy
        configuration.treadmillInitialSpeedKilometersPerHour =
            runEnvironment == .treadmill ? launchAdvancedWorkout?.resolvedWorkoutBlocks.first(where: { $0.kind == .run })?.targetPaceSecondsPerKilometer.flatMap { ATHLTHTreadmillSpeedPolicy.kilometersPerHour(forPace: $0) } : nil
        configuration.watchCompetitionStart = watchCompetitionStart
        let savedSpeeds = (UserDefaults.standard.string(
            forKey: "athlth.treadmill.presetSpeeds"
        ) ?? "6,8,10,12,14,16").split(separator: ",")
            .compactMap { Double($0) }
            .filter { $0.isFinite && (0.1...30).contains($0) }
        let presetCount = min(max(
            UserDefaults.standard.object(
                forKey: "athlth.treadmill.presetCount"
            ) as? Int ?? 4, 2), 6)
        configuration.treadmillQuickSpeedPresets =
            Array((savedSpeeds.count >= 6
                ? savedSpeeds : [6,8,10,12,14,16]).prefix(presetCount))
        liveSharing.prepareOneWorkoutSharing(shareThisWorkoutOnIPad)
        launchInProgress = true
        Task { @MainActor in
            let failure = await onStart(configuration)
            launchInProgress = false
            if let failure {
                liveSharing.prepareOneWorkoutSharing(false)
                launchFailure = failure
            } else {
                if direct != nil { directRunLaunchCompleted = true }
                if plannedSession == nil && mode == .free && !forceBasicSetup && !isAdvancedSetup {
                    settings.defaultFreeRunEnvironment = runEnvironment
                }
                dismiss()
            }
        }
    }

    private var quickRunGuidanceCard:
        some View {
        ATHLTHPlanSurface(density: .compact) {
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                NavigationLink {
                    RunGuidanceSetupView(
                        audioCoach:
                            $audioCoachDraft,
                        routeGuardian:
                            $routeGuardianDraft,
                        ghost:
                            $ghostDraft,
                        route:
                            guidanceRoute,
                        structuredWorkout:
                            mode == .structured
                                ? selectedWorkout
                                : nil
                    )
                } label: {
                    HStack(spacing: 12) {
                        Image(
                            systemName:
                                "waveform.and.mic"
                        )
                        .font(
                            .system(
                                size: 18,
                                weight: .semibold
                            )
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .premiumGold
                        )
                        .frame(
                            width: 44,
                            height: 44
                        )
                        .background(
                            ATHLTHTheme
                                .premiumGoldSoft,
                            in: RoundedRectangle(
                                cornerRadius: 13,
                                style: .continuous
                            )
                        )

                        VStack(
                            alignment: .leading,
                            spacing: 3
                        ) {
                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Coach & guidance",
                                    norwegian:
                                        "Coach og veiledning"
                                )
                            )
                            .font(.headline)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .primaryText
                            )

                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Audio Coach, Ghost and route tools for this run",
                                    norwegian:
                                        "Audio Coach, Ghost og ruteverktøy for denne økten"
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                            .multilineTextAlignment(
                                .leading
                            )
                        }

                        Spacer()

                        Image(
                            systemName:
                                "chevron.right"
                        )
                        .font(.caption.bold())
                        .foregroundStyle(
                            .secondary
                        )
                    }
                    .contentShape(
                        Rectangle()
                    )
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    runGuidanceFeaturePill(
                        title:
                            "Audio Coach",
                        icon:
                            "waveform.and.person.filled",
                        active:
                            audioCoachDraft.enabled,
                        unavailable: false
                    ) {
                        activateAdvancedGuidanceIfNeeded()

                        withAnimation(
                            .easeInOut(
                                duration: 0.16
                            )
                        ) {
                            audioCoachDraft.enabled
                                .toggle()
                        }
                    }

                    runGuidanceFeaturePill(
                        title: "Ghost",
                        icon:
                            "figure.run.circle.fill",
                        active:
                            ghostDraft.enabled &&
                            guidanceRoute != nil,
                        unavailable:
                            guidanceRoute == nil
                    ) {
                        guard guidanceRoute != nil
                        else {
                            return
                        }

                        activateAdvancedGuidanceIfNeeded()

                        withAnimation(
                            .easeInOut(
                                duration: 0.16
                            )
                        ) {
                            ghostDraft.enabled
                                .toggle()
                        }
                    }

                    runGuidanceFeaturePill(
                        title:
                            ATHLTHLocalization.choose(
                                english:
                                    "Route",
                                norwegian:
                                    "Rute"
                            ),
                        icon:
                            "location.fill",
                        active:
                            routeGuardianDraft
                                .enabled &&
                            guidanceRoute != nil,
                        unavailable:
                            guidanceRoute == nil
                    ) {
                        guard guidanceRoute != nil
                        else {
                            return
                        }

                        activateAdvancedGuidanceIfNeeded()

                        withAnimation(
                            .easeInOut(
                                duration: 0.16
                            )
                        ) {
                            routeGuardianDraft
                                .enabled
                                .toggle()
                        }
                    }
                }

            }
        }
    }

    private func runGuidanceFeaturePill(
        title: String,
        icon: String,
        active: Bool,
        unavailable: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(
                    systemName: icon
                )
                .font(
                    .system(
                        size: 10,
                        weight: .semibold
                    )
                )

                Text(title)
                    .font(
                        .system(
                            size: 10,
                            weight: .semibold
                        )
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(
                        0.72
                    )

                Spacer(
                    minLength: 1
                )

                Image(
                    systemName:
                        active
                            ? "checkmark.circle.fill"
                            : "circle"
                )
                .font(
                    .system(
                        size: 9,
                        weight: .semibold
                    )
                )
            }
            .foregroundStyle(
                unavailable
                    ? ATHLTHTheme
                        .mutedText
                        .opacity(0.52)
                    : (
                        active
                            ? ATHLTHTheme
                                .vitality
                            : ATHLTHTheme
                                .primaryText
                    )
            )
            .padding(
                .horizontal,
                9
            )
            .frame(
                maxWidth: .infinity
            )
            .frame(height: 36)
            .background(
                (
                    active
                        ? ATHLTHTheme
                            .vitalitySoft
                        : Color.primary
                            .opacity(0.04)
                ),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .stroke(
                        active
                            ? ATHLTHTheme
                                .vitality
                                .opacity(0.13)
                            : Color.primary
                                .opacity(0.025),
                        lineWidth: 0.7
                    )
            }
        }
        .buttonStyle(.plain)
        .disabled(unavailable)
        .opacity(
            unavailable
                ? 0.62
                : 1
        )
        .accessibilityValue(
            unavailable
                ? ATHLTHLocalization.choose(
                    english:
                        "Unavailable without a route",
                    norwegian:
                        "Krever en rute"
                )
                : (
                    active
                        ? ATHLTHLocalization.choose(
                            english: "On",
                            norwegian: "På"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Off",
                            norwegian: "Av"
                        )
                )
        )
    }

    private func activateAdvancedGuidanceIfNeeded() {
        guard !isAdvancedSetup
        else {
            return
        }

        isAdvancedSetup = true
        settings.recordAdvancedSetup(
            true,
            for: .running
        )
    }

    private func selectedRouteVisibilityIcon(
        _ visibility: ProfileVisibility
    ) -> String {
        switch visibility {
        case .privateOnly:
            return "lock.fill"
        case .friends:
            return "person.2.fill"
        case .publicProfile:
            return "globe.europe.africa.fill"
        }
    }

    private func selectedRouteVisibilityTint(
        _ visibility: ProfileVisibility
    ) -> Color {
        switch visibility {
        case .privateOnly:
            return ATHLTHTheme.accentDeep
        case .friends:
            return ATHLTHTheme.recoveryBlue
        case .publicProfile:
            return ATHLTHTheme.vitality
        }
    }

    private var guidanceRoute:
        TrainingRoute?
    {
        guard environment == .outdoor else {
            return nil
        }

        if mode == .route {
            return selectedRoute
        }

        guard mode == .structured,
              let routeID =
                advancedWorkout?.routeID ?? selectedWorkout?.routeID
        else {
            return nil
        }

        return session.savedRoutes.first {
            $0.id == routeID
        }
    }

    private var audioCoachConfiguration:
        WatchAudioCoachConfiguration {
        guard session.canAccess(.audioCoach)
        else {
            return .disabled
        }

        let routeDistanceMeters =
            guidanceRoute.map {
                $0.distanceKilometers *
                    1_000
            }

        return audioCoachDraft.configuration(
            routeDistanceMeters: routeDistanceMeters,
            maximumHeartRateBPM:
                session.onboardingProfile?.maximumHeartRateBPM.map(Double.init)
        )
    }

    private var distanceToSelectedRouteStart:
        CLLocationDistance?
    {
        guard let route = selectedRoute,
              let first =
                route.coordinates
                    .min(
                        by: {
                            $0.sequence <
                                $1.sequence
                        }
                    ),
              let location =
                routeLocationProbe.location
        else {
            return nil
        }

        let start =
            CLLocation(
                latitude: first.latitude,
                longitude: first.longitude
            )

        return location.distance(from: start)
    }

    private func routeStartDistanceText(
        _ meters: CLLocationDistance
    ) -> String {
        if meters >= 1_000 {
            return String(
                format:
                    "%.1f km from route start",
                meters / 1_000
            )
        }

        return "\(Int(meters.rounded())) m from route start"
    }

    private func openDirectionsToRouteStart() {
        guard let route = selectedRoute,
              let first =
                route.coordinates
                    .min(
                        by: {
                            $0.sequence <
                                $1.sequence
                        }
                    )
        else {
            return
        }

        let item =
            MKMapItem(
                placemark:
                    MKPlacemark(
                        coordinate:
                            CLLocationCoordinate2D(
                                latitude:
                                    first.latitude,
                                longitude:
                                    first.longitude
                            )
                    )
            )
        item.name =
            route.title + " · Start"

        item.openInMaps(
            launchOptions: [
                MKLaunchOptionsDirectionsModeKey:
                    MKLaunchOptionsDirectionsModeWalking
            ]
        )
    }

}

struct WalkQuickStartSheet: View {
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var liveSharing: ATHLTHCrossDeviceWorkoutStore
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var pets: ATHLTHPetStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore

    let trainingDeviceProvider: TrainingDeviceProvider
    let watchConnected: Bool
    var plannedSession: PlannedSession? = nil
    /// Explicit route from the Train route picker (may not be saved locally).
    var initialRoute: TrainingRoute? = nil
    /// Route picker begins with Basic, without changing the saved preference.
    var forceBasicSetup: Bool = false
    let onStart: (WalkQuickStartConfiguration) async -> String?
    @State private var shareThisWorkoutOnIPad = false
    @State private var launchInProgress = false
    @State private var launchFailure: String?

    @State private var selectedFriendIDs: Set<UUID> = []
    @State private var socialMode:
        SocialWorkoutParticipationMode =
            .physical
    @State private var selectedGearIDs: Set<UUID> = []
    @State private var selectedPetIDs: Set<UUID> = []
    @State private var audioCoachDraft = AudioCoachDraft()
    @State private var didLoadAudioCoachDefaults = false
    @State private var isAdvancedSetup = false
    @State private var showingWalkDetails = false
    @State private var showingWalkingRoutes = false
    @State private var selectedWalkingRoute: TrainingRoute?
    @State private var walkingRouteChoiceTouched = false
    @State private var showingAllWalkTypes = false
    @State private var showingWalkBuilder = false
    @State private var openWalkBuilderWithCoach = false
    @State private var customWalk: PlannedSession?
    @State private var walkEnvironment: RunEnvironment = .outdoor
    @State private var walkExerciseDraft: ATHLTHQuickCardioDraft?
    @State private var showingWalkingExercises = false
    @State private var pendingWalkExerciseDraft: ATHLTHQuickCardioDraft?
    @State private var walkRoutePhase: WorkoutPhaseKind?
    @State private var walkDraftID = UUID()
    @State private var autoPausePreference:
        WorkoutAutoPausePreference = .appDefault
    @State private var selectedSpotifyPlaylist:
        SpotifyPlaylistReference?
    @State private var spotifyAutoplay = false
    @State private var showingSpotifyPicker = false
    @StateObject private var registeredIPad = ATHLTHRegisteredIPadAvailability()

    init(
        trainingDeviceProvider: TrainingDeviceProvider,
        watchConnected: Bool,
        plannedSession: PlannedSession? = nil,
        initialRoute: TrainingRoute? = nil,
        forceBasicSetup: Bool = false,
        onStart: @escaping (WalkQuickStartConfiguration) async -> String?
    ) {
        self.trainingDeviceProvider = trainingDeviceProvider
        self.watchConnected = watchConnected
        self.plannedSession = plannedSession
        self.initialRoute = initialRoute
        self.forceBasicSetup = forceBasicSetup
        self.onStart = onStart
        // Preserve the route in the very first rendered frame, before .task
        // loads optional preferences or starts asynchronous catalog work.
        _selectedWalkingRoute = State(initialValue: initialRoute)
        _walkEnvironment = State(initialValue: RunEnvironment.forPlannedSession(plannedSession))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: isAdvancedSetup ? 16 : 12) {
                    ATHLTHQuickDailyFormAdvice()
                    if isAdvancedSetup {
                        ATHLTHWorkoutDetailsCard(
                            activityTitle: ATHLTHLocalization.choose(
                                english: "Walking", norwegian: "Gåing"
                            ),
                            symbol: "figure.walk"
                        ) {
                            ATHLTHQuickCardioEnvironmentRow(environment: $walkEnvironment, walking: true)
                        }
                    } else {
                        ATHLTHQuickStartSimpleDetailsCard(
                            activity: .walking,
                            summary: plannedSession?.title ?? customWalk?.title ?? selectedWalkingRoute?.title ??
                                ATHLTHLocalization.choose(
                                    english: "Ready for a free walk",
                                    norwegian: "Klar for fri gåing"
                                ),
                            environment: $walkEnvironment,
                            plannedContext: plannedSession
                        )
                    }

                    if !isAdvancedSetup && plannedSession == nil && selectedWalkingRoute == nil && customWalk == nil {
                        simpleWalkFavorites
                    }
                    walkTypeSelector
                    if plannedSession == nil {
                        ATHLTHQuickCardioChoice(walking: true) { treadmill in
                            var block: WorkoutTemplateBlock
                            if treadmill {
                                guard let entry = exerciseLibrary.selectableExercises.first(where: {
                                    $0.source != .custom && ["athlth-native-treadmill-walking", "treadmill-walking"].contains($0.sourceIdentifier ?? "")
                                }) else {
                                    showingWalkingExercises = true
                                    return
                                }
                                block = ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: .main)
                            } else {
                                block = ATHLTHRunningExercisePreset.freeCardio(walking: true, treadmill: false)
                                block.isIndoor = walkEnvironment != .outdoor
                            }
                            walkExerciseDraft = ATHLTHQuickCardioDraft(block: block)
                        }
                    }
                    if plannedSession == nil, selectedWalkingRoute == nil, customWalk == nil {
                        ATHLTHQuickStartBuildButton(title: ATHLTHLocalization.choose(english: "Build your own workout", norwegian: "Bygg egen økt")) {
                            showingWalkBuilder = true
                        }
                        ATHLTHQuickStartBuildButton(title: ATHLTHLocalization.choose(english: "Build with ATHLTH Coach", norwegian: "Bygg med ATHLTH Coach")) {
                            openWalkBuilderWithCoach = true
                            showingWalkBuilder = true
                        }
                        .accessibilityIdentifier("athlth-quick-walk-coach")
                    }
                    if let customWalk {
                        ATHLTHRunQuickStartPlanPreview(workout: nil, plannedSession: customWalk, compactBasic: !isAdvancedSetup)
                        ATHLTHQuickStartBuildButton(title: ATHLTHLocalization.choose(english: "Edit workout", norwegian: "Rediger økt")) {
                            if !isAdvancedSetup, customWalk.resolvedWorkoutBlocks.count == 1,
                               let block = customWalk.resolvedWorkoutBlocks.first, block.kind == .run, block.groupID == nil {
                                walkExerciseDraft = ATHLTHQuickCardioDraft(block: block)
                            } else { showingWalkBuilder = true }
                        }
                    }

                    if let route = selectedWalkingRoute {
                        walkSelectedRouteCard(route)
                    }

                    if selectedWalkingRoute != nil, customWalk == nil, plannedSession == nil {
                        Menu {
                            ForEach([WorkoutPhaseKind.warmup, .main, .cooldown], id: \.self) { phase in
                                Button {
                                    walkRoutePhase = phase
                                    showingWalkBuilder = true
                                } label: {
                                    Text(phase == .warmup
                                        ? ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming")
                                        : phase == .main
                                        ? ATHLTHLocalization.choose(english: "Main section", norwegian: "Hoveddel")
                                        : ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Avslutning"))
                                }
                            }
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Build on this route", norwegian: "Bygg videre på ruten"), systemImage: "plus.circle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 12)
                                .athlthTrainPaper()
                        }
                    }

                    if let plannedSession {
                        if isAdvancedSetup {
                            PlannedQuickStartContextCard(workout: plannedSession)
                        }
                        ATHLTHRunQuickStartPlanPreview(
                            workout: nil, plannedSession: plannedSession,
                            compactBasic: !isAdvancedSetup
                        )
                    }

                    if !isAdvancedSetup {
                        walkSetupToolsRow
                    }
                }
                .padding()
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 9) {
                    if let launchFailure {
                        ATHLTHQuickWatchLaunchNotice(message: launchFailure) {
                            self.launchFailure = nil
                        }
                        .padding(.horizontal, 15)
                    }
                    if launchInProgress {
                        ProgressView(ATHLTHLocalization.choose(
                            english: "Starting workout…",
                            norwegian: "Starter treningsøkten…"
                        ))
                        .font(.caption)
                        .padding(.horizontal, 18)
                    }
                    if isAdvancedSetup {
                    ATHLTHQuickStartDeviceLaunchBar(
                    watchAvailable: watchConnected || ATHLTHDeviceRole.isIPad,
                    onIPhone: { startWalk(using: .iPhone) },
                    onAppleWatch: { startWalk(using: .appleWatch) },
                    preferAppleWatch: watchConnected && !ATHLTHDeviceRole.isIPad,
                    supportingText: ATHLTHDeviceRole.isIPad
                        ? ATHLTHLocalization.choose(
                            english: "Sent via your signed-in iPhone.",
                            norwegian: "Sendes via innlogget iPhone."
                        )
                        : nil
                )
                    .allowsHitTesting(!launchInProgress)
                    .opacity(launchInProgress ? 0.65 : 1)
                    } else {
                        ATHLTHSimpleDeviceStartBar(
                            watchAvailable: watchConnected || ATHLTHDeviceRole.isIPad,
                            starting: launchInProgress,
                            preferWatch: watchConnected && !ATHLTHDeviceRole.isIPad,
                            supportingText: ATHLTHDeviceRole.isIPad
                                ? ATHLTHLocalization.choose(
                                    english: "Sent via your signed-in iPhone.",
                                    norwegian: "Sendes via innlogget iPhone.")
                                : nil,
                            onStart: { device in startWalk(using: device) }
                        )
                    }
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "Start Walk", norwegian: "Start gåtur"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    HStack(spacing: 2) {
                        NavigationLink {
                            walkAdvancedSettings
                        } label: {
                            ATHLTHWorkoutHeaderSettingsLabel()
                        }
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Workout settings", norwegian: "Øktinnstillinger"))
                        .accessibilityIdentifier("athlth-quick-walk-settings")
                        if plannedSession == nil {
                            Button {
                                if selectedWalkingRoute != nil { walkRoutePhase = .main }
                                showingWalkBuilder = true
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Workout builder", norwegian: "Øktbygger"),
                                      systemImage: "slider.horizontal.3")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .accessibilityIdentifier("athlth-quick-walk-builder")
                        }
                    }
                }
            }
            .onChange(of: walkEnvironment) { _, environment in
                if environment != .outdoor { selectedWalkingRoute = nil; walkingRouteChoiceTouched = true }
                if let customWalk, RunEnvironment.forPlannedSession(customWalk) != environment {
                    var updated = customWalk
                    updated.workoutBlocks = customWalk.resolvedWorkoutBlocks.map { original in
                        var block = original
                        if block.kind == .run {
                            block.isIndoor = environment != .outdoor
                            if environment != .treadmill { block.treadmillInclinePercent = nil }
                        }
                        if environment != .outdoor { block.routeID = nil }
                        return block
                    }
                    if environment != .outdoor { updated.routeID = nil }
                    self.customWalk = updated
                }
            }
            .sheet(item: $walkExerciseDraft) { draft in
                ATHLTHQuickCardioExerciseSheet(block: draft.block) { block in
                    selectWalkingExercise(block)
                }.presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingWalkingExercises, onDismiss: {
                if let pendingWalkExerciseDraft {
                    walkExerciseDraft = pendingWalkExerciseDraft
                    self.pendingWalkExerciseDraft = nil
                }
            }) {
                NavigationStack {
                    ATHLTHRunningExercisePickerView(userID: session.profile.userID, phase: .main, walkingOnly: true, onSelect: { blocks in
                        if blocks.count == 1, let block = blocks.first, block.kind == .run, block.cardioActivity == .walking {
                            pendingWalkExerciseDraft = ATHLTHQuickCardioDraft(block: block)
                        } else {
                            let workout = makeWalkingRecipe(blocks)
                            if validQuickWalk(workout) { selectWalkingWorkout(workout) }
                        }
                        showingWalkingExercises = false
                    })
                    .navigationTitle("Gåøvelser")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { showingWalkingExercises = false } } }
                }
            }
            .sheet(isPresented: $showingWalkingRoutes) {
                NavigationStack {
                    SavedRoutesView(
                        selectionTitle: ATHLTHLocalization.choose(
                            english: "Choose walking route", norwegian: "Velg gårute"
                        )
                    ) { route in
                        walkEnvironment = .outdoor
                        selectedWalkingRoute = route
                        customWalk = nil
                        showingAllWalkTypes = false
                        walkingRouteChoiceTouched = true
                        showingWalkingRoutes = false
                    }
                }
            }
            .sheet(isPresented: $showingWalkBuilder, onDismiss: {
                walkRoutePhase = nil
                openWalkBuilderWithCoach = false
            }) {
                WorkoutTemplateBuilderView(
                    initialTitle: customWalk?.title ?? selectedWalkingRoute?.title ?? "",
                    initialBlocks: walkBuilderBlocks,
                    initialRouteID: customWalk?.routeID ?? selectedWalkingRoute?.id,
                    initialQuickAdd: openWalkBuilderWithCoach ? "coach" : nil,
                    initialPhase: walkRoutePhase == .warmup ? .main : nil,
                    draftContext: "quick-walk-\(walkDraftID.uuidString)",
                    initialActivity: .walking,
                    initialStudioAdvanced: isAdvancedSetup,
                    onAddStandalone: { workout in
                        guard validQuickWalk(workout) else { return false }
                        selectWalkingWorkout(workout)
                        return true
                    },
                    onValidateSave: { workout in
                        validQuickWalk(workout) ? nil : ATHLTHLocalization.choose(
                            english: "Use outdoor walking phases and rests in a walking workout.",
                            norwegian: "Bruk utendørs gådeler og pauser i en gåøkt.")
                    },
                    saveButtonTitle: ATHLTHLocalization.choose(english: "Use in Quick Train", norwegian: "Bruk i Quick Train"),
                    opensWorkoutBuilder: !openWalkBuilderWithCoach
                )
                .presentationDetents([.large])
            }
            .sheet(isPresented: $showingSpotifyPicker) {
                SpotifyPlaylistPickerView(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Walk Playlist",
                            norwegian: "Spilleliste for gåtur"
                        ),
                    selection:
                        $selectedSpotifyPlaylist
                )
                .onDisappear {
                    spotifyAutoplay =
                        selectedSpotifyPlaylist != nil
                }
            }
            .task {
                if let invited = social.takePreparedQuickTrainFriends() {
                    selectedFriendIDs = invited
                }
                if !didLoadAudioCoachDefaults {
                    isAdvancedSetup = false
                }
                // Scheduled walking workouts retain their planned course
                // when launched from the calendar or a training plan.
                if !walkingRouteChoiceTouched, selectedWalkingRoute == nil {
                    selectedWalkingRoute = initialRoute ?? plannedSession?.routeID.flatMap { routeID in
                        session.savedRoutes.first { $0.id == routeID }
                    }
                }

                if !didLoadAudioCoachDefaults {
                    audioCoachDraft.load(from: settings, standardActivity: .walking)
                    // Plan/individual workout choices supersede global defaults.
                    // Never write these session-scoped overrides back to Settings.
                    if let savedCoach = plannedSession?.audioCoachConfiguration {
                        audioCoachDraft.load(configuration: savedCoach)
                    }
                    didLoadAudioCoachDefaults = true
                }

                // Use only the explicit Settings default for a
                // fresh quick walk; never inherit the previous workout's
                // temporary playlist selection.
                selectedSpotifyPlaylist =
                    settings.spotifyDefaultPlaylist
                spotifyAutoplay =
                    settings.spotifyAutoplayLinkedPlaylists &&
                    selectedSpotifyPlaylist != nil

                if spotify.isConnected &&
                    spotify.playlists.isEmpty {
                    await spotify.refreshPlaylists()
                }

                await registeredIPad.refresh(for: session.profile.userID)

                if social.trainingPartners.isEmpty {
                    await social.refresh()
                }

                if gear.items.isEmpty {
                    await gear.refresh()
                }
            }
        }
    }

    // Same canvas and settings navigation as running; preserve the
    // walking-specific choices and the existing walking launch path.
    private var walkSetupToolsRow: some View {
        ATHLTHQuickStartToolsRow(
            activity: .walking,
            advanced: isAdvancedSetup,
            showOnIPad: $shareThisWorkoutOnIPad,
            iPadAvailable: ATHLTHDeviceRole.isIPhone && registeredIPad.hasRegisteredIPad,
            activeTools: simpleActiveWalkTools,
            detail: { tool in walkStartToolDetail(tool) }
        )
    }

    private var walkAdvancedSettings: some View {
        ScrollView {
            VStack(spacing: 16) {
                walkSetupToolsRow
            }
            .padding()
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Workout settings", norwegian: "Øktinnstillinger"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func walkSelectedRouteCard(_ route: TrainingRoute) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if route.coordinates.count >= 2 {
                RouteMapSnapshotThumbnail(route: route, height: 152)
                    .accessibilityIdentifier("athlth-quick-basic-route-map")
            }
            HStack(spacing: 10) {
                Image(systemName: "map")
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                VStack(alignment: .leading, spacing: 3) {
                    Text(route.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .lineLimit(2)
                    Text(String(format: "%.1f km", route.distanceKilometers))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button(ATHLTHLocalization.choose(english: "Change", norwegian: "Endre")) {
                    showingWalkingRoutes = true
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHTrainDesign.bronze)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Change route", norwegian: "Endre rute"))
            }
        }
        .padding(12)
        .athlthTrainPaper()
    }

    private var walkBuilderBlocks: [WorkoutTemplateBlock] {
        if let customWalk { return customWalk.resolvedWorkoutBlocks }
        if let selectedWalkingRoute, let walkRoutePhase {
            var block = ATHLTHQuickRunTimelineAdapter.routeBlock(
                routeID: selectedWalkingRoute.id, title: selectedWalkingRoute.title,
                distanceMeters: selectedWalkingRoute.distanceKilometers * 1_000,
                phase: walkRoutePhase)
            block.cardioActivity = .walking
            return [block]
        }
        return []
    }

    private func makeWalkingRecipe(_ blocks: [WorkoutTemplateBlock]) -> PlannedSession {
        var workout = PlannedSession(id: UUID(), title: blocks.first?.title ?? "Gåing", kind: .walking,
            scheduledStart: nil, durationMinutes: ATHLTHWorkoutDurationEstimator.minutes(for: blocks),
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
        workout.workoutBlocks = blocks
        return workout
    }

    private func selectWalkingExercise(_ original: WorkoutTemplateBlock) {
        var block = original
        if block.treadmillInclinePercent == nil { block.isIndoor = walkEnvironment != .outdoor }
        let workout = makeWalkingRecipe([block])
        if validQuickWalk(workout) { selectWalkingWorkout(workout) }
    }

    private func selectWalkingWorkout(_ workout: PlannedSession) {
        walkEnvironment = RunEnvironment.forPlannedSession(workout)
        customWalk = workout
        selectedWalkingRoute = nil
        walkingRouteChoiceTouched = true
        showingAllWalkTypes = false
    }

    private var hasStructuredWalk: Bool { plannedSession != nil || customWalk != nil }
    private var hasWalkRoute: Bool {
        selectedWalkingRoute != nil || customWalk?.routeID != nil ||
            (!walkingRouteChoiceTouched && plannedSession?.routeID != nil)
    }

    private func validQuickWalk(_ workout: PlannedSession) -> Bool {
        let blocks = ATHLTHUniversalWorkoutExecutionRecipe(workout: workout).blocks
        let walks = blocks.filter { $0.kind == .run }
        return workout.kind == .walking && !walks.isEmpty &&
            blocks.allSatisfy { $0.kind == .run || $0.kind == .rest } &&
            walks.allSatisfy { $0.cardioActivity == .walking } &&
            Set(walks.map { $0.isIndoor == true }).count == 1 &&
            blocks.expandedForExecution().count <= 1000
    }

    @ViewBuilder
    private var walkTypeSelector: some View {
        if isAdvancedSetup && (selectedWalkingRoute != nil || customWalk != nil) && !showingAllWalkTypes {
            ATHLTHQuickStartChosenTypeRow(
                title: customWalk != nil
                    ? ATHLTHLocalization.choose(english: "Custom walk", norwegian: "Egen gåøkt")
                    : ATHLTHQuickStartType.route.title(for: .walking),
                symbol: customWalk != nil ? "slider.horizontal.3" : ATHLTHQuickStartType.route.symbol
            ) { showingAllWalkTypes = true }
        } else {
            ATHLTHQuickStartTypeSelector(
                activity: .walking, advanced: isAdvancedSetup,
                selection: Binding(get: {
                    if selectedWalkingRoute != nil { return .route }
                    if customWalk != nil { return .workout }
                    return .free
                }, set: { _ in }),
                routeAllowed: walkEnvironment == .outdoor
            ) { chosen in
                switch chosen {
                case .free:
                    selectedWalkingRoute = nil
                    customWalk = nil
                    if walkEnvironment == .treadmill { walkEnvironment = .indoor }
                    walkingRouteChoiceTouched = true
                    showingAllWalkTypes = false
                case .route: showingWalkingRoutes = true
                case .exercises: showingWalkingExercises = true
                case .competition, .workout: break
                }
            }
            if isAdvancedSetup && (selectedWalkingRoute != nil || customWalk != nil) {
                Button(ATHLTHLocalization.choose(english: "Keep current type", norwegian: "Behold valgt type")) {
                    showingAllWalkTypes = false
                }
                .font(.caption.weight(.semibold))
                .tint(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var simpleWalkFavorites: some View {
        let records = favorites.favorites.filter { $0.userID == session.profile.userID }
        let routes = records.filter { $0.itemType == .route }.compactMap { item in
            session.savedRoutes.first { $0.id.uuidString.lowercased() == item.itemID.lowercased() }
        }
        if !routes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(ATHLTHLocalization.choose(english: "Your favorites", norwegian: "Dine favoritter"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(routes.prefix(3))) { route in
                    ATHLTHSimpleFavoriteAction(title: route.title, symbol: "map") {
                        selectedWalkingRoute = route
                        customWalk = nil
                        showingAllWalkTypes = false
                        walkingRouteChoiceTouched = true
                    }
                }
            }
        }
    }

    private var simpleActiveWalkTools: Set<ATHLTHQuickStartTool> {
        var tools: Set<ATHLTHQuickStartTool> = []
        if audioCoachDraft.enabled { tools.insert(.guidance) }
        if selectedSpotifyPlaylist != nil { tools.insert(.spotify) }
        if !selectedGearIDs.isEmpty { tools.insert(.equipment) }
        if !selectedPetIDs.isEmpty { tools.insert(.companion) }
        if !selectedFriendIDs.isEmpty { tools.insert(.partner) }
        return tools
    }

    @ViewBuilder
    private func walkStartToolDetail(_ tool: ATHLTHQuickStartTool) -> some View {
        switch tool {
        case .spotify:
            QuickStartSpotifyCard(
                playlist: $selectedSpotifyPlaylist,
                autoplay: $spotifyAutoplay
            ) { showingSpotifyPicker = true }
        case .guidance:
            if isAdvancedSetup {
                NavigationLink {
                    PerWorkoutAudioCoachView(
                        draft: $audioCoachDraft,
                        showRouteOptions: hasWalkRoute,
                        showStructuredOptions: hasStructuredWalk
                    )
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Audio Coach settings",
                            norwegian: "Innstillinger for Audio Coach"
                        ),
                        systemImage: "waveform"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46,
                           alignment: .leading)
                }
            } else {
                Toggle("Audio Coach", isOn: $audioCoachDraft.enabled)
                    .tint(ATHLTHPlanDesign.accentInk)
                    .disabled(!session.canAccess(.audioCoach))
                if audioCoachDraft.enabled {
                    NavigationLink {
                        PerWorkoutAudioCoachView(
                            draft: $audioCoachDraft,
                            showRouteOptions: hasWalkRoute,
                            showStructuredOptions: hasStructuredWalk,
                            triggerAvailability: .basicCoach(activity: .walking, hasRoute: hasWalkRoute, structured: hasStructuredWalk),
                            simpleMode: true
                        )
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Choose what to hear", norwegian: "Velg hva du vil høre"), systemImage: "waveform")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!session.canAccess(.audioCoach))
                }
            }
        case .equipment:
            WorkoutGearSelectionCard(
                selectedGearIDs: $selectedGearIDs, activity: .walking
            )
        case .companion:
            ATHLTHQuickWorkoutPetPicker(selectedPetIDs: $selectedPetIDs)
        case .partner:
            WorkoutFriendPicker(selectedFriendIDs: $selectedFriendIDs)
            if !selectedFriendIDs.isEmpty {
                WorkoutSocialModePicker(mode: $socialMode)
            }
        case .iPad:
            EmptyView()
        }
    }

    private func startWalk(using device: WorkoutCaptureDevice) {
        guard !launchInProgress else { return }
        guard device == .iPhone ||
            watchConnected || ATHLTHDeviceRole.isIPad else { return }
        let friends = social.resolvedQuickTrainPartners(selectedFriendIDs)

        launchFailure = nil
        var configuration = WalkQuickStartConfiguration(
                captureDevice: device,
                audioCoach:
                    session.canAccess(.audioCoach) && audioCoachDraft.enabled
                        ? audioCoachDraft.configuration()
                        : .disabled,
                autoPauseEnabled:
                    walkEnvironment == .outdoor && settings.autoPauseOutdoorWorkouts,
                spotifyPlaylist:
                    (isAdvancedSetup || (device == .iPhone && spotify.isConnected)) &&
                    spotifyAutoplay
                        ? selectedSpotifyPlaylist
                        : nil,
                spotifyAutoplay:
                    (isAdvancedSetup || (device == .iPhone && spotify.isConnected)) &&
                    spotifyAutoplay &&
                    selectedSpotifyPlaylist != nil,
                friends:
                    friends,
                socialMode:
                    socialMode,
                gearIDs: selectedGearIDs
            )
        configuration.petIDs = selectedPetIDs
        configuration.simplePresentation = !isAdvancedSetup
        if let customWalk { configuration.advancedWorkout = customWalk }
        else if walkEnvironment != .outdoor && plannedSession == nil {
            var block = ATHLTHRunningExercisePreset.freeCardio(walking: true, treadmill: false)
            block.isIndoor = true
            configuration.advancedWorkout = makeWalkingRecipe([block])
        }
        configuration.route = walkEnvironment == .outdoor ? (selectedWalkingRoute ?? customWalk?.routeID.flatMap { id in
            session.savedRoutes.first { $0.id == id }
        }) : nil
        configuration.suppressPlannedRoute =
            walkingRouteChoiceTouched && configuration.route == nil && customWalk == nil
        liveSharing.prepareOneWorkoutSharing(shareThisWorkoutOnIPad)
        launchInProgress = true
        Task { @MainActor in
            let failure = await onStart(configuration)
            launchInProgress = false
            if let failure {
                liveSharing.prepareOneWorkoutSharing(false)
                launchFailure = failure
            } else {
                dismiss()
            }
        }
    }
}

// A recoverable Watch error stays with the quick-start card and draft.
private struct ATHLTHQuickWatchLaunchNotice: View {
    let message: String
    let onDismiss: () -> Void

    private var compactMessage: String {
        let normalized = message.lowercased()
        if normalized.contains("locked") || normalized.contains("unlock")
            || normalized.contains("låst") || normalized.contains("lås opp") {
            return ATHLTHLocalization.choose(
                english: "Unlock Apple Watch and try again.",
                norwegian: "Lås opp Apple Watch og prøv igjen."
            )
        }
        return message
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.circle")
                .accessibilityHidden(true)
            Text(compactMessage)
                .lineLimit(1)
                .minimumScaleFactor(0.83)
                .accessibilityLabel(message)
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Dismiss message", norwegian: "Lukk meldingen"
            ))
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(ATHLTHTrainDesign.bronze)
        .frame(height: 27)
    }
}

struct StrengthQuickStartSheet: View {
    @EnvironmentObject private var liveSharing: ATHLTHCrossDeviceWorkoutStore
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore

    let onChoose: (PlannedSession) -> Void
    @State private var draftID = UUID()
    @State private var shareThisWorkoutOnIPad = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]
    private let modes: [WorkoutBlockGroupKind] = [
        .superset, .circuit, .emom, .amrap, .dropSet
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ATHLTHQuickDailyFormAdvice()
                    ATHLTHBasicActivityHero(
                        title: ATHLTHLocalization.choose(
                            english: "Free strength training",
                            norwegian: "Fri styrketrening"
                        ),
                        subtitle: ATHLTHLocalization.choose(
                            english: "Start without a plan. Add exercises and sets as you go.",
                            norwegian: "Start uten plan. Legg til øvelser og sett underveis."
                        ),
                        symbol: "dumbbell",
                        isSelected: false,
                        actionTitle: ATHLTHLocalization.choose(
                            english: "Start free strength",
                            norwegian: "Start fri styrketrening"
                        )
                    ) {
                        beginWorkout(emptySession)
                    }

                    ATHLTHLiveWorkoutPrestartToggle(isOn: $shareThisWorkoutOnIPad)

                    NavigationLink {
                        WorkoutTemplateBuilderView(
                            initialTitle: "",
                            initialQuickAdd: "coach",
                            draftContext: "quick-strength-coach-\(draftID.uuidString)",
                            initialActivity: .strength,
                            initialStudioAdvanced: true,
                            onAddStandalone: { workout in beginWorkout(workout); return true },
                            saveButtonTitle: ATHLTHLocalization.choose(english: "Continue to start", norwegian: "Gå videre til start")
                        )
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Build with ATHLTH Coach", norwegian: "Bygg med ATHLTH Coach"), systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-quick-strength-coach")

                    Text(ATHLTHLocalization.choose(
                        english: "Make it yours",
                        norwegian: "Gjør økten til din"
                    ))
                    .font(.system(size: 17, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHTrainDesign.ink)

                    LazyVGrid(columns: columns, spacing: 10) {
                        NavigationLink {
                            StrengthQuickBuilderView { workout in
                                beginWorkout(workout)
                            }
                        } label: {
                            ATHLTHBasicActivityModeTile(
                                title: ATHLTHLocalization.choose(
                                    english: "Training workout",
                                    norwegian: "Treningsøkt"
                                ),
                                subtitle: ATHLTHLocalization.choose(
                                    english: "Choose exercises and sets",
                                    norwegian: "Velg øvelser og sett"
                                ),
                                symbol: "list.bullet.clipboard",
                                selected: false,
                                asNavigationLabel: true
                            ) {}
                        }
                        .buttonStyle(.plain)

                        ForEach(modes, id: \.self) { kind in
                            NavigationLink {
                                strengthModeBuilder(kind)
                            } label: {
                                ATHLTHBasicActivityModeTile(
                                    title: kind.title,
                                    subtitle: modeSubtitle(kind),
                                    symbol: kind.symbol,
                                    selected: false,
                                asNavigationLabel: true
                                ) {}
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    NavigationLink {
                        strengthAdvancedBuilder
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Workout builder",
                            norwegian: "Øktbygger"
                        ), systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-strength-advanced-builder")
                }
                .padding(16)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Strength", norwegian: "Styrke"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) { dismiss() }
                }
            }
        }
    }

    private func modeSubtitle(_ mode: WorkoutBlockGroupKind) -> String {
        switch mode {
        case .superset: return ATHLTHLocalization.choose(
            english: "Exercises back to back", norwegian: "Øvelser etter hverandre"
        )
        case .circuit: return ATHLTHLocalization.choose(
            english: "Stations and rounds", norwegian: "Stasjoner og runder"
        )
        case .emom: return ATHLTHLocalization.choose(
            english: "Every minute", norwegian: "Hvert minutt"
        )
        case .amrap: return ATHLTHLocalization.choose(
            english: "As many rounds as possible", norwegian: "Flest mulig runder"
        )
        case .dropSet: return ATHLTHLocalization.choose(
            english: "Reduce the load", norwegian: "Reduser vekten"
        )
        case .intervals: return ATHLTHLocalization.choose(
            english: "Intervals", norwegian: "Intervaller"
        )
        }
    }

    private func strengthModeBuilder(_ kind: WorkoutBlockGroupKind) -> some View {
        WorkoutTemplateBuilderView(
            initialTitle: kind.title,
            initialQuickAdd: kind.rawValue,
            draftContext: "quick-strength-\(draftID.uuidString)-\(kind.rawValue)",
            initialActivity: .strength,
            initialStudioAdvanced: true,
            onAddStandalone: { workout in
                beginWorkout(workout)
                return true
            },
            saveButtonTitle: ATHLTHLocalization.choose(
                english: "Continue to start", norwegian: "Gå videre til start"
            )
        )
    }

    private var strengthAdvancedBuilder: some View {
        WorkoutTemplateBuilderView(
            initialTitle: ATHLTHLocalization.choose(
                english: "Strength workout", norwegian: "Styrkeøkt"
            ),
            draftContext: "quick-strength-advanced-\(draftID.uuidString)",
            initialActivity: .strength,
            initialStudioAdvanced: true,
            onAddStandalone: { workout in
                beginWorkout(workout)
                return true
            },
            saveButtonTitle: ATHLTHLocalization.choose(
                english: "Continue to start", norwegian: "Gå videre til start"
            ),
            opensWorkoutBuilder: true
        )
    }

    private func beginWorkout(_ workout: PlannedSession) {
        liveSharing.prepareOneWorkoutSharing(shareThisWorkoutOnIPad)
        social.prepareQuickTrainFriendsForLaunch()
        onChoose(workout)
        dismiss()
    }

    private var emptySession: PlannedSession {
        PlannedSession(
            id: UUID(),
            title: ATHLTHLocalization.choose(
                english: "Free strength training", norwegian: "Fri styrketrening"
            ),
            kind: .strength, scheduledStart: nil,
            durationMinutes: nil,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [],
            notes: "Open strength session · exercises can be added during training",
            runningWorkout: nil
        )
    }
}

struct StrengthQuickBuilderView: View {
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let onStart: (PlannedSession) -> Void

    @State private var title = "Strength Workout"
    @State private var exercises: [PlannedExercise] = []
    @State private var showingExerciseLibrary = false
    @State private var exerciseBeingEdited: PlannedExercise?
    @State private var pendingTreadmillSetup: PlannedExercise?

    var body: some View {
        Form {
            Section("Workout") {
                TextField("Workout name", text: $title)

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Add the exercises you want to complete. Once training starts, ATHLTH keeps you focused on one exercise at a time.",
                        norwegian:
                            "Legg inn øvelsene du skal gjennomføre. Når økten starter holder ATHLTH fokuset på én øvelse om gangen."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("Exercises") {
                if exercises.isEmpty {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Add at least one exercise before continuing, or go back and choose Train without a plan.",
                            norwegian:
                                "Legg til minst én øvelse før du fortsetter, eller gå tilbake og velg Tren uten plan."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                ForEach(Array(exercises.enumerated()), id: \.element.id) {
                    index,
                    exercise in

                    Button {
                        exerciseBeingEdited = exercise
                    } label: {
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.bold())
                                .foregroundStyle(ATHLTHTheme.accent)
                                .frame(width: 28, height: 28)
                                .background(
                                    ATHLTHTheme.accentSoft,
                                    in: Circle()
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(exercise.embeddedExercise.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)

                                if exercise.isWarmUpExercise {
                                    Label(
                                        ATHLTHLocalization.choose(
                                            english: "WARM-UP",
                                            norwegian: "OPPVARMING"
                                        ),
                                        systemImage: "flame.fill"
                                    )
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(ATHLTHTheme.premiumGold)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(ATHLTHTheme.premiumGoldSoft, in: Capsule())
                                }

                                Text(exerciseSummary(exercise))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            if let position = exercises.firstIndex(where: { $0.id == exercise.id }) {
                                exercises[position].setEntireExerciseWarmUp(
                                    !exercises[position].isWarmUpExercise
                                )
                            }
                        } label: {
                            Label(
                                exercise.isWarmUpExercise
                                    ? ATHLTHLocalization.choose(
                                        english: "Mark as working sets",
                                        norwegian: "Marker som arbeidssett"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Mark as warm-up",
                                        norwegian: "Marker som oppvarming"
                                    ),
                                systemImage: exercise.isWarmUpExercise ? "dumbbell.fill" : "flame.fill"
                            )
                        }
                    }
                }
                .onDelete { offsets in
                    exercises.remove(atOffsets: offsets)
                }
                .onMove { offsets, destination in
                    exercises.move(
                        fromOffsets: offsets,
                        toOffset: destination
                    )
                }

                Button {
                    showingExerciseLibrary = true
                } label: {
                    Label(
                        "Add Exercise",
                        systemImage: "plus.circle.fill"
                    )
                }
            }

            Section {
                Button {
                    onStart(builtSession)
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Continue to Start",
                            norwegian:
                                "Fortsett til Start"
                        ),
                        systemImage: "play.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .disabled(
                    title.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty ||
                    exercises.isEmpty
                )
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Build Workout")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingExerciseLibrary) {
            NavigationStack {
                ExerciseLibraryView(
                    selectionTitle: ATHLTHLocalization.choose(
                        english: "Add to Workout",
                        norwegian: "Legg til i økten"
                    ),
                    selectedExerciseCounts: Dictionary(
                        exercises.compactMap(\.exerciseID).map { ($0, 1) },
                        uniquingKeysWith: +
                    )
                ) { entry in
                    addExercise(entry.exercise)
                }
            }
        }
        .sheet(item: $pendingTreadmillSetup) { exercise in
            PlannedExerciseEditorView(
                exercise: exercise,
                advancedMode: false
            ) { updated in
                exercises.append(updated)
                pendingTreadmillSetup = nil
            }
        }
        .sheet(item: $exerciseBeingEdited) { exercise in
            PlannedExerciseEditorView(
                exercise: exercise,
                advancedMode: false
            ) { updated in
                if let index = exercises.firstIndex(
                    where: { $0.id == updated.id }
                ) {
                    exercises[index] = updated
                }
                exerciseBeingEdited = nil
            }
        }
        .task {
            await exerciseLibrary.refresh()
        }
    }

    private var builtSession: PlannedSession {
        PlannedSession(
            id: UUID(),
            title:
                title.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ),
            kind: .strength,
            scheduledStart: nil,
            durationMinutes: nil,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: exercises,
            notes: "Built immediately before training",
            runningWorkout: nil
        )
    }

    private func addExercise(_ exercise: Exercise) {
        let draft = StrengthTreadmillWarmUpDefaults.plannedExercise(
            for: exercise
        )
        if StrengthTreadmillWarmUpDefaults.isTreadmill(exercise.snapshot.name) ||
            StrengthTreadmillWarmUpDefaults.isTreadmill(exercise.snapshot.displayName) {
            pendingTreadmillSetup = draft
        } else {
            exercises.append(draft)
        }
    }

    private func exerciseSummary(
        _ exercise: PlannedExercise
    ) -> String {
        var parts = [
            exercise.compactTargetSummary
        ]

        if let load =
                exercise.compactLoadSummary {
            parts.append(load)
        }

        if let rpe = exercise.targetRPE {
            parts.append(
                String(format: "RPE %.1f", rpe)
            )
        }

        if let rest = exercise.restSeconds {
            parts.append("\(rest)s rest")
        }

        return parts.joined(separator: " · ")
    }
}

/// A compatibility entry point for Quick Train and Run Tools.
struct AudioCoachSetupCard: View {
    @Binding var draft: AudioCoachDraft
    let showRouteOptions: Bool
    let showStructuredOptions: Bool
    var triggerAvailability: ATHLTHCoachTriggerAvailability? = nil
    var simpleMode = false

    var body: some View {
        ATHLTHAudioCoachSessionStudio(
            draft: $draft,
            showRouteOptions: showRouteOptions,
            showStructuredOptions: showStructuredOptions,
            triggerAvailability: triggerAvailability,
            simpleMode: simpleMode
        )
    }
}

func watchRunningWorkoutTransfer(
    from workout: RunningWorkoutTemplate
) -> WatchRunningWorkoutTransfer {
    var steps: [WatchRunningWorkoutStep] = []

    for block in workout.blocks {
        let repetitions = max(block.repetitions, 1)

        for repetition in 0..<repetitions {
            steps.append(
                watchRunningStep(
                    title: block.title,
                    target: block.work
                )
            )

            if repetition < repetitions - 1,
               let recovery = block.recovery {
                steps.append(
                    watchRunningStep(
                        title: "Recovery",
                        target: recovery
                    )
                )
            }
        }
    }

    return WatchRunningWorkoutTransfer(
        title: workout.title,
        steps: steps
    )
}

private func watchRunningStep(
    title: String,
    target: RunningStepTarget
) -> WatchRunningWorkoutStep {
    let measure: WatchRunningStepMeasure

    switch target.measure {
    case .distance:
        measure = .distance
    case .time:
        measure = .time
    case .open:
        measure = .open
    }

    return WatchRunningWorkoutStep(
        id: UUID(),
        title: title,
        measure: measure,
        distanceMeters: target.distanceMeters,
        durationSeconds: target.durationSeconds,
        intensityText: watchIntensityText(
            target.intensity
        ),
        targetPaceMinSecondsPerKilometer:
            target.intensity
                .paceMinSecondsPerKilometer,
        targetPaceMaxSecondsPerKilometer:
            target.intensity
                .paceMaxSecondsPerKilometer
    )
}

private func watchIntensityText(
    _ intensity: RunningIntensityTarget
) -> String? {
    switch intensity.kind {
    case .none:
        return nil
    case .easy:
        return "Easy effort"
    case .heartRateZone:
        return intensity.heartRateZone.map {
            "Heart-rate zone \($0)"
        }
    case .rpe:
        return intensity.rpe.map {
            String(format: "RPE %.1f", $0)
        }
    case .pace:
        let low = intensity.paceMinSecondsPerKilometer
        let high = intensity.paceMaxSecondsPerKilometer

        if let low, let high {
            return "\(paceText(low))–\(paceText(high)) /km"
        }

        return (low ?? high).map {
            "\(paceText($0)) /km"
        }
    }
}

private func paceText(
    _ seconds: TimeInterval
) -> String {
    let total = max(Int(seconds.rounded()), 0)
    return String(
        format: "%d:%02d",
        total / 60,
        total % 60
    )
}

private extension Optional where Wrapped == String {
    var orEmpty: String {
        self ?? ""
    }
}


 // Shared compact, accessible pet picker for both Quick Run and Quick Walk.
 // Avoid the floating single-choice menu: athletes may bring more than one pet.
 private struct ATHLTHQuickWorkoutPetPicker: View {
     @EnvironmentObject private var pets: ATHLTHPetStore
     @Binding var selectedPetIDs: Set<UUID>
     @State private var expanded = false

     var body: some View {
         if !pets.visiblePets.isEmpty {
             ATHLTHPlanSurface(ghost: false, density: .compact) {
                 DisclosureGroup(isExpanded: $expanded) {
                     VStack(alignment: .leading, spacing: 10) {
                         ForEach(pets.visiblePets) { pet in
                             Button {
                                 if selectedPetIDs.contains(pet.id) {
                                     selectedPetIDs.remove(pet.id)
                                 } else {
                                     selectedPetIDs.insert(pet.id)
                                 }
                             } label: {
                                 HStack(spacing: 11) {
                                     ATHLTHPetAvatar(pet: pet, size: 38)
                                     VStack(alignment: .leading, spacing: 2) {
                                         Text(pet.name)
                                             .font(.subheadline.weight(.semibold))
                                             .foregroundStyle(ATHLTHPlanDesign.ink)
                                         Text(pet.breed ?? pet.speciesName)
                                             .font(.caption)
                                             .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                     }
                                     Spacer()
                                     Image(systemName: selectedPetIDs.contains(pet.id)
                                         ? "checkmark.circle.fill" : "circle")
                                         .font(.title3)
                                         .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                 }
                                 .frame(minHeight: 48)
                                 .contentShape(Rectangle())
                             }
                             .buttonStyle(.plain)
                             .accessibilityAddTraits(
                                 selectedPetIDs.contains(pet.id) ? .isSelected : []
                             )
                         }
                         Text(ATHLTHLocalization.choose(
                             english: "You can select several companions for this workout.",
                             norwegian: "Du kan velge flere turkamerater til denne økten."
                         ))
                         .font(.caption)
                         .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                     }
                     .padding(.top, 12)
                 } label: {
                     HStack(spacing: 11) {
                         Image(systemName: "pawprint.fill")
                             .font(.system(size: 17, weight: .medium))
                             .foregroundStyle(ATHLTHPlanDesign.accentInk)
                             .frame(width: 36, height: 36)
                             .background(ATHLTHPlanDesign.selectedSurface,
                                         in: RoundedRectangle(cornerRadius: 11))
                         VStack(alignment: .leading, spacing: 3) {
                             Text(ATHLTHLocalization.choose(
                                 english: "Training companions", norwegian: "Turkamerat"
                             ))
                             .font(.subheadline.weight(.semibold))
                             .foregroundStyle(ATHLTHPlanDesign.ink)
                             Text(pets.visiblePets.filter {
                                 selectedPetIDs.contains($0.id)
                             }.map(\.name).joined(separator: ", ").isEmpty
                                 ? ATHLTHLocalization.choose(
                                     english: "Optional · choose a pet",
                                     norwegian: "Valgfritt · velg turkamerat")
                                 : pets.visiblePets.filter {
                                     selectedPetIDs.contains($0.id)
                                 }.map(\.name).joined(separator: ", "))
                                 .font(.caption)
                                 .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                         }
                     }
                     .frame(minHeight: 48)
                 }
                 .tint(ATHLTHPlanDesign.accentInk)
             }
         }
     }
 }

extension ATHLTHCoachTriggerAvailability {
    static func basicCoach(activity: ATHLTHCoachActivityFilter, hasRoute: Bool, structured: Bool) -> Self {
        var result = session(hasRoute: hasRoute, structured: structured)
        result.workoutActivity = activity
        result.supportsDistance = activity != .strength
        return result
    }
}


/// Selecting a favorite only fills the current draft. It never launches
/// recording or imports another athlete's invitation.
private struct ATHLTHSimpleFavoriteAction: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .frame(minHeight: 48)
            .athlthTrainPaper()
        }
        .buttonStyle(.plain)
    }
}
