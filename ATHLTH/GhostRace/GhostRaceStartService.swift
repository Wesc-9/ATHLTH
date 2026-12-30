import CoreLocation
import Foundation

/// A route-free Ghost uses the normal structured run transfer and shared
/// virtual pacer. No fabricated map, route ID, or second workout clock.
struct ATHLTHSoloGhostTemplate: Identifiable, Codable, Hashable {
    let id: UUID
    let name: String
    let paceSeconds: Double
    let distanceMeters: Double?
    let durationSeconds: Double?
    var pacePlan: ATHLTHGhostPacePlan? = nil
    var warmup: ATHLTHRouteWarmupConfiguration? = nil

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: paceSeconds,
                distanceMeters: distanceMeters, durationSeconds: durationSeconds) != nil
    }
}

enum ATHLTHSoloGhostTemplateStore {
    private static let name = "soloGhostTemplates"

    static func load(userID: UUID) -> [ATHLTHSoloGhostTemplate] {
        (AccountLocalStorage.read([ATHLTHSoloGhostTemplate].self, name: name, userID: userID) ?? [])
            .filter(\.isValid)
    }

    static func save(_ template: ATHLTHSoloGhostTemplate, userID: UUID) {
        guard template.isValid else { return }
        var values = load(userID: userID)
        values.removeAll {
            $0.id == template.id || ($0.paceSeconds == template.paceSeconds &&
                $0.distanceMeters == template.distanceMeters && $0.durationSeconds == template.durationSeconds &&
                $0.pacePlan == template.pacePlan &&
                $0.warmup == template.warmup && $0.name == template.name)
        }
        values.insert(template, at: 0)
        AccountLocalStorage.write(Array(values.prefix(50)), name: name, userID: userID)
    }

    static func remove(_ id: UUID, userID: UUID) {
        AccountLocalStorage.write(load(userID: userID).filter { $0.id != id }, name: name, userID: userID)
    }
}

/// References an existing library route; does not duplicate its GPS track.
struct ATHLTHRouteGhostTemplate: Identifiable, Codable, Hashable {
    let id: UUID
    let name: String
    let routeID: UUID
    let reversed: Bool
    let durationSeconds: Double
    let strategy: GhostTargetPacingStrategy

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            durationSeconds.isFinite && (60...86_400).contains(durationSeconds)
    }

    func resolve(in routes: [TrainingRoute]) -> TrainingRoute? {
        guard isValid, let route = routes.first(where: { $0.id == routeID }),
              GhostTargetRouteEligibility.isUsable(route) else { return nil }
        return reversed ? ATHLTHExploreRoutePolicy.reversedForWorkout(route) : route
    }

    static func matchingLibraryRoute(_ selected: TrainingRoute, in routes: [TrainingRoute])
        -> (id: UUID, reversed: Bool)? {
        func matches(_ a: TrainingRoute, _ b: TrainingRoute) -> Bool {
            let lhs = a.coordinates.sorted { $0.sequence < $1.sequence }
            let rhs = b.coordinates.sorted { $0.sequence < $1.sequence }
            return lhs.count == rhs.count && zip(lhs, rhs).allSatisfy {
                $0.0.latitude == $0.1.latitude && $0.0.longitude == $0.1.longitude
            }
        }
        for route in routes where route.id == selected.id {
            if matches(route, selected) { return (route.id, false) }
            if matches(ATHLTHExploreRoutePolicy.reversedForWorkout(route), selected) {
                return (route.id, true)
            }
        }
        return nil
    }
}

enum ATHLTHRouteGhostTemplateStore {
    private static let name = "routeGhostTemplates"
    static func load(userID: UUID) -> [ATHLTHRouteGhostTemplate] {
        (AccountLocalStorage.read([ATHLTHRouteGhostTemplate].self, name: name, userID: userID) ?? [])
            .filter(\.isValid)
    }
    static func save(_ template: ATHLTHRouteGhostTemplate, userID: UUID) {
        guard template.isValid else { return }
        var items = load(userID: userID)
        items.removeAll { $0.id == template.id || ($0.routeID == template.routeID &&
            $0.reversed == template.reversed && $0.name == template.name) }
        items.insert(template, at: 0)
        AccountLocalStorage.write(Array(items.prefix(50)), name: name, userID: userID)
    }
    static func remove(_ id: UUID, userID: UUID) {
        AccountLocalStorage.write(load(userID: userID).filter { $0.id != id }, name: name, userID: userID)
    }
}

enum ATHLTHSoloGhostPacePolicy {
    struct Preset {
        let title: String
        let meters: Double
    }
    static var presets: [Preset] { [
        .init(title: "1 km", meters: 1_000), .init(title: "2 km", meters: 2_000),
        .init(title: "5 km", meters: 5_000), .init(title: "10 km", meters: 10_000),
        .init(title: ATHLTHLocalization.choose(english: "Half marathon", norwegian: "Halvmaraton"), meters: 21_097.5),
        .init(title: ATHLTHLocalization.choose(english: "Marathon", norwegian: "Maraton"), meters: 42_195)
    ] }

    static func transfer(paceSeconds: Double, distanceMeters: Double?,
                         durationSeconds: Double?,
                         pacePlan: ATHLTHGhostPacePlan? = nil,
                         warmup: ATHLTHRouteWarmupConfiguration = .disabled) -> WatchRunningWorkoutTransfer? {
        guard paceSeconds.isFinite, (120...1_800).contains(paceSeconds),
              distanceMeters == nil || durationSeconds == nil else { return nil }
        if let distanceMeters, !distanceMeters.isFinite || !(200...100_000).contains(distanceMeters) { return nil }
        if let durationSeconds, !durationSeconds.isFinite || !(60...86_400).contains(durationSeconds) { return nil }
        var step = WatchRunningWorkoutStep(
            id: UUID(), title: "Ghost Race",
            measure: distanceMeters != nil ? .distance : durationSeconds != nil ? .time : .open,
            distanceMeters: distanceMeters, durationSeconds: durationSeconds,
            intensityText: nil, phase: "work", ghostPaceSecondsPerKilometer: paceSeconds)
        // An open run has no finish to distribute the effort towards.
        if let pacePlan, pacePlan.shape != .even, distanceMeters != nil || durationSeconds != nil {
            step.ghostPacePlan = pacePlan
        }
        var configuration = ATHLTHIntervalGhostPacer.WorkoutConfiguration()
        configuration.isEnabled = true
        configuration.defaultPaceSecondsPerKilometer = paceSeconds
        configuration.coverage = .entireWorkout
        let warmupStep = warmup.runningTransfer(title: "Ghost Race", routeAlerts: nil, autoPauseEnabled: nil)?.steps.first
        var transfer = WatchRunningWorkoutTransfer(title: "Ghost Race", steps: [warmupStep, step].compactMap { $0 })
        if warmupStep != nil { transfer.autoStartMainAfterWarmup = warmup.startsMainAutomatically }
        transfer.intervalGhostConfiguration = configuration
        transfer.soloGhostRace = true
        transfer.autoAdvanceTimedSteps = true
        return transfer
    }
}

@MainActor
enum GhostRaceStartService {
    /// All personal Ghost variants enter the existing running recorder only
    /// after the same device/ownership checks. Preparing a challenger must
    /// never replace a Ghost that belongs to an already active recording.
    private static func validateSoloLaunch(
        phoneWorkout: IPhoneWorkoutStore?,
        watchConnection: AppleWatchConnectionStore,
        captureDevice: WorkoutCaptureDevice
    ) async throws {
        func failure(_ english: String, _ norwegian: String) -> NSError {
            NSError(domain: "ATHLTH.GhostRace", code: 25,
                    userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: english, norwegian: norwegian)])
        }
        func checkAvailable() throws {
            guard phoneWorkout?.active == nil, phoneWorkout?.hasPendingLaunch != true,
                  !watchConnection.hasActiveIPhoneWorkout, !watchConnection.workoutLaunchInProgress else {
                throw failure("Finish the active workout first.", "Avslutt økten som pågår først.")
            }
        }
        try checkAvailable()
        if captureDevice == .iPhone {
            guard let phoneWorkout else {
                throw failure("iPhone recorder is unavailable.", "iPhone-registrering er ikke tilgjengelig.")
            }
            guard phoneWorkout.canStartSynchronizedOutdoorWorkout else {
                phoneWorkout.requestLiveGhostLocationPermissionIfNeeded()
                throw failure("Allow location access and try again.", "Gi ATHLTH stedstilgang og prøv igjen.")
            }
        } else if !watchConnection.isReady {
            throw failure("Apple Watch is not ready.", "Apple Watch er ikke klar til å starte.")
        }
        try await watchConnection.requireNoActiveWatchWorkout()
        try Task.checkCancellation()
        try checkAvailable()
    }

    /// The Ghost Race voice choices apply to digital pacers too. If only the
    /// ghost voice is on, ordinary Audio Coach readouts stay silent.
    static func soloAudio(settings: AppSettingsStore, distanceMeters: Double?) -> WatchAudioCoachConfiguration {
        let coachEnabled = settings.audioCoachIsStandard(.running)
        let ghost = settings.ghostRaceAudioConfiguration
        var audio = settings.audioCoachConfiguration(enabled: coachEnabled || ghost.enabled,
                                                     routeDistanceMeters: distanceMeters)
        audio.ghostUpdatesEnabled = ghost.enabled
        audio.ghostAnnouncesLeadChanges = settings.ghostRaceAnnounceOvertakes
        audio.ghostAnnouncesFinalStretch = settings.ghostRaceFinalPhaseEnabled
        guard ghost.enabled else { return audio }
        guard !coachEnabled else {
            audio.distanceIntervalMeters = ghost.distanceIntervalMeters ?? audio.distanceIntervalMeters
            audio.timeIntervalSeconds = ghost.timeIntervalSeconds ?? audio.timeIntervalSeconds
            return audio
        }
        audio.distanceIntervalMeters = ghost.distanceIntervalMeters
        audio.timeIntervalSeconds = ghost.timeIntervalSeconds
        audio.customRules = nil
        audio.smartPrompts = nil
        audio.boundaryCountdownRules = nil
        audio.fuelReminderIntervalMinutes = nil
        audio.announceDistance = false
        audio.announceElapsedTime = false
        audio.announceAveragePace = false
        audio.announceClockTime = false
        audio.announceHeartRate = false
        audio.announceRemainingRouteDistance = false
        audio.announceEstimatedRemainingRouteTime = false
        audio.announceCurrentWorkoutStep = false
        audio.announceRemainingStepTime = false
        audio.announceRemainingStepDistance = false
        // Only the ghost was chosen, so Audio Coach must not introduce itself.
        audio.announceWorkoutStart = false
        audio.announcePauseResume = false
        audio.announceWorkoutComplete = false
        return audio
    }

    static func startSoloPace(
        paceSeconds: Double, distanceMeters: Double?, durationSeconds: Double?,
        pacePlan: ATHLTHGhostPacePlan? = nil,
        warmup: ATHLTHRouteWarmupConfiguration = .disabled,
        ghostRace: GhostRaceStore, realtime: ATHLTHRealtimeSocialStore,
        watchConnection: AppleWatchConnectionStore, phoneWorkout: IPhoneWorkoutStore,
        captureDevice: WorkoutCaptureDevice, settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil,
        validateBeforeStart: (@MainActor () async throws -> Void)? = nil
    ) async throws {
        func failure(_ message: String) -> NSError {
            NSError(domain: "ATHLTH.SoloGhost", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard var transfer = ATHLTHSoloGhostPacePolicy.transfer(
            paceSeconds: paceSeconds, distanceMeters: distanceMeters, durationSeconds: durationSeconds,
            pacePlan: pacePlan, warmup: warmup
        ) else { throw failure(ATHLTHLocalization.choose(english: "Choose a valid target pace and distance.", norwegian: "Velg en gyldig målfart og distanse.")) }
        try await validateSoloLaunch(phoneWorkout: phoneWorkout, watchConnection: watchConnection,
                                     captureDevice: captureDevice)
        if let validateBeforeStart {
            try await validateBeforeStart()
            try Task.checkCancellation()
        }
        guard phoneWorkout.active == nil, !phoneWorkout.hasPendingLaunch,
              !watchConnection.hasActiveIPhoneWorkout,
              !watchConnection.workoutLaunchInProgress else {
            throw failure(ATHLTHLocalization.choose(english: "Another workout is active or about to start.", norwegian: "En annen treningsøkt er aktiv eller i ferd med å starte."))
        }
        // Reserve the original phone recorder before any side effects.
        // Watch keeps its established launch path; no new recording owner.
        let admissionID = captureDevice == .iPhone ? try ATHLTHWorkoutRecordingArbiter.reserveLaunch() : nil
        defer { if let admissionID { ATHLTHWorkoutRecordingArbiter.releaseLaunch(admissionID) } }
        transfer.heartRateZoneMaximumBPM = maximumHeartRateBPM
        var audio = soloAudio(settings: settings, distanceMeters: distanceMeters)
        if captureDevice == .appleWatch {
            audio.preferIPhoneAudioWhenReachable = false
            audio.useAcknowledgedVoiceLease = false
        }
        // Reset only stale route Ghost state; the workout owns all pace progress.
        realtime.selectLiveGhost(nil)
        ghostRace.cancel()
        watchConnection.sendWorkoutRouteSelection(nil)
        watchConnection.clearGhostRace()
        if captureDevice == .iPhone {
            phoneWorkout.start(walking: false, title: transfer.title,
                               audioCoach: audio, structuredWorkout: transfer, admissionID: admissionID)
            guard phoneWorkout.active != nil else {
                throw failure(ATHLTHLocalization.choose(english: "Ghost Race couldn't start. Check location access and any active workout.", norwegian: "Ghost Race kunne ikke starte. Kontroller stedstilgang og aktiv økt."))
            }
        } else {
            watchConnection.sendAudioCoachConfiguration(audio)
            watchConnection.sendRunningWorkout(transfer)
            try await watchConnection.startWorkoutOnWatch(.running)
            watchConnection.sendWorkoutRouteSelection(nil)
            watchConnection.clearGhostRace()
            watchConnection.sendAudioCoachConfiguration(audio)
            watchConnection.sendRunningWorkout(transfer)
        }
    }

    static func start(
        workoutID: UUID,
        title: String,
        activity: WorkoutActivity,
        startedAt: Date,
        duration: TimeInterval,
        distanceMeters: Double?,
        route: [CLLocation],
        ownerID: UUID,
        ghostRace: GhostRaceStore,
        watchConnection: AppleWatchConnectionStore,
        phoneWorkout: IPhoneWorkoutStore? = nil,
        captureDevice: WorkoutCaptureDevice = .appleWatch,
        settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil,
        warmup: ATHLTHRouteWarmupConfiguration = .disabled
    ) async throws {
        try await validateSoloLaunch(phoneWorkout: phoneWorkout, watchConnection: watchConnection,
                                     captureDevice: captureDevice)
        try ghostRace.prepare(
            workoutID: workoutID,
            title: title,
            activity: activity,
            startedAt: startedAt,
            duration: duration,
            distanceMeters: distanceMeters,
            route: route
        )

        try await launchPrepared(
            title: title,
            ownerID: ownerID,
            ghostRace: ghostRace,
            watchConnection: watchConnection,
            phoneWorkout: phoneWorkout,
            captureDevice: captureDevice,
            settings: settings,
            maximumHeartRateBPM: maximumHeartRateBPM,
            warmup: warmup
        )
    }

    static func start(
        reference: GhostRaceReference,
        ownerID: UUID,
        comparisonRouteID: UUID? = nil,
        opponentName: String? = nil,
        ghostRace: GhostRaceStore,
        watchConnection: AppleWatchConnectionStore,
        phoneWorkout: IPhoneWorkoutStore? = nil,
        captureDevice: WorkoutCaptureDevice = .appleWatch,
        settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil,
        warmup: ATHLTHRouteWarmupConfiguration = .disabled
    ) async throws {
        try await validateSoloLaunch(phoneWorkout: phoneWorkout, watchConnection: watchConnection,
                                     captureDevice: captureDevice)
        try ghostRace.prepare(
            reference: reference
        )

        try await launchPrepared(
            title: reference.title,
            ownerID: ownerID,
            comparisonRouteID:
                comparisonRouteID,
            opponentName:
                opponentName,
            ghostRace: ghostRace,
            watchConnection: watchConnection,
            phoneWorkout: phoneWorkout,
            captureDevice: captureDevice,
            settings: settings,
            maximumHeartRateBPM: maximumHeartRateBPM,
            warmup: warmup
        )
    }

    static func startTarget(
        route: TrainingRoute,
        targetDurationSeconds: TimeInterval,
        strategy: GhostTargetPacingStrategy = .even,
        ownerID: UUID,
        ghostRace: GhostRaceStore,
        watchConnection: AppleWatchConnectionStore,
        phoneWorkout: IPhoneWorkoutStore? = nil,
        captureDevice: WorkoutCaptureDevice = .appleWatch,
        settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil,
        warmup: ATHLTHRouteWarmupConfiguration = .disabled
    ) async throws {
        try await validateSoloLaunch(phoneWorkout: phoneWorkout, watchConnection: watchConnection,
                                     captureDevice: captureDevice)
        try ghostRace.prepareTarget(
            route: route,
            targetDurationSeconds: targetDurationSeconds,
            strategy: strategy
        )

        try await launchPrepared(
            title:
                "Target · \(route.title)",
            ownerID: ownerID,
            ghostRace: ghostRace,
            watchConnection:
                watchConnection,
            phoneWorkout: phoneWorkout,
            captureDevice: captureDevice,
            settings: settings,
            maximumHeartRateBPM: maximumHeartRateBPM,
            warmup: warmup
        )
    }

    static func start(
        workout: WorkoutSummary,
        detail: WorkoutDetail,
        ownerID: UUID,
        ghostRace: GhostRaceStore,
        watchConnection: AppleWatchConnectionStore,
        phoneWorkout: IPhoneWorkoutStore? = nil,
        captureDevice: WorkoutCaptureDevice = .appleWatch,
        settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil,
        warmup: ATHLTHRouteWarmupConfiguration = .disabled
    ) async throws {
        try await start(
            workoutID: workout.id,
            title: workout.activity.rawValue,
            activity: workout.activity,
            startedAt: workout.startDate,
            duration: workout.duration,
            distanceMeters:
                workout.distanceMeters,
            route: detail.route,
            ownerID: ownerID,
            ghostRace: ghostRace,
            watchConnection: watchConnection,
            phoneWorkout: phoneWorkout,
            captureDevice: captureDevice,
            settings: settings,
            maximumHeartRateBPM: maximumHeartRateBPM,
            warmup: warmup
        )
    }

    static func start(
        workout: SocialPublishableWorkout,
        detail: WorkoutDetail,
        ownerID: UUID,
        ghostRace: GhostRaceStore,
        watchConnection: AppleWatchConnectionStore,
        phoneWorkout: IPhoneWorkoutStore? = nil,
        captureDevice: WorkoutCaptureDevice = .appleWatch,
        settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil,
        warmup: ATHLTHRouteWarmupConfiguration = .disabled
    ) async throws {
        try await start(
            workoutID: workout.id,
            title: workout.title,
            activity: workout.activity,
            startedAt: workout.startDate,
            duration: workout.duration,
            distanceMeters:
                workout.distanceMeters,
            route: detail.route,
            ownerID: ownerID,
            ghostRace: ghostRace,
            watchConnection: watchConnection,
            phoneWorkout: phoneWorkout,
            captureDevice: captureDevice,
            settings: settings,
            maximumHeartRateBPM: maximumHeartRateBPM,
            warmup: warmup
        )
    }

    static func start(
        attempt: RouteAttemptRecord,
        route: TrainingRoute,
        health: HealthKitManager,
        ownerID: UUID,
        ghostRace: GhostRaceStore,
        watchConnection: AppleWatchConnectionStore,
        phoneWorkout: IPhoneWorkoutStore? = nil,
        captureDevice: WorkoutCaptureDevice = .appleWatch,
        settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil
    ) async throws {
        let detail =
            await health.workoutDetail(
                for: attempt.workoutID
            )

        try await start(
            workoutID:
                attempt.workoutID,
            title:
                route.title,
            activity: .running,
            startedAt:
                attempt.startedAt,
            duration:
                attempt.durationSeconds,
            distanceMeters:
                attempt.distanceMeters,
            route:
                detail.route,
            ownerID: ownerID,
            ghostRace: ghostRace,
            watchConnection: watchConnection,
            phoneWorkout: phoneWorkout,
            captureDevice: captureDevice,
            settings: settings,
            maximumHeartRateBPM: maximumHeartRateBPM
        )
    }

    static func startLive(
        title: String,
        route: TrainingRoute? = nil,
        ghostRace: GhostRaceStore,
        watchConnection: AppleWatchConnectionStore,
        phoneWorkout: IPhoneWorkoutStore? = nil,
        captureDevice: WorkoutCaptureDevice = .appleWatch,
        settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil
    ) async throws {
        // Live Ghost compares a fresh cloud opponent instead of a fixed
        // timing profile. When both athletes share a stable route key, load
        // that route on Watch so progress can be compared along the course.
        ghostRace.cancel()
        watchConnection.clearGhostRace()

        do {
            if captureDevice == .iPhone {
                guard let phoneWorkout else {
                    throw NSError(
                        domain: "ATHLTH.GhostRace",
                        code: 20,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                "iPhone workout recorder is unavailable."
                        ]
                    )
                }

                guard phoneWorkout.active == nil else {
                    throw NSError(
                        domain: "ATHLTH.GhostRace",
                        code: 21,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                ATHLTHLocalization.choose(english: "Finish the active iPhone workout before starting Ghost Race.", norwegian: "Avslutt den aktive økten på iPhone før du starter Ghost Race.")
                        ]
                    )
                }

                guard phoneWorkout.canStartSynchronizedOutdoorWorkout else {
                    throw NSError(
                        domain: "ATHLTH.GhostRace",
                        code: 22,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                ATHLTHLocalization.choose(
                                    english: "Allow iPhone location access and sign in before starting a synchronized race.",
                                    norwegian: "Tillat stedstilgang på iPhone og logg inn før du starter en synkronisert duell."
                                )
                        ]
                    )
                }

                var coach =
                    settings.audioCoachConfiguration(
                        enabled:
                            settings.audioCoachIsStandard(.running),
                        routeDistanceMeters:
                            route.map {
                                max(
                                    $0.distanceKilometers *
                                        1_000,
                                    0
                                )
                            }
                    )

                let ghostAudio =
                    coexistingGhostAudio(
                        settings
                            .ghostRaceAudioConfiguration,
                        audioCoach: coach
                    )

                phoneWorkout.start(
                    walking: false,
                    route: route,
                    title:
                        "Live Ghost · \(title)",
                    audioCoach: coach,
                    routeAlerts:
                        settings
                            .routeAlertConfiguration,
                    ghostUpdates:
                        ghostAudio
                )
                // start() may reject recording without throwing (for
                // example when a previous workout is still saving). A
                // synchronized duel must not claim a successful local
                // launch until the recorder actually exists.
                guard phoneWorkout.active != nil else {
                    throw NSError(
                        domain: "ATHLTH.GhostRace",
                        code: 23,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                ATHLTHLocalization.choose(
                                    english: "The iPhone workout could not begin. Check location permission and try again before the countdown.",
                                    norwegian: "iPhone-økten kunne ikke starte. Kontroller stedstilgang og prøv igjen før nedtellingen."
                                )
                        ]
                    )
                }
                return
            }

            if let route {
                try watchConnection.sendRoute(
                    route
                )
                watchConnection
                    .sendWorkoutRouteSelection(
                        route.id
                    )
            } else {
                watchConnection
                    .sendWorkoutRouteSelection(
                        nil
                    )
            }

            var liveCoach = settings.audioCoachConfiguration(
                enabled: settings.audioCoachIsStandard(.running),
                routeDistanceMeters: route.map {
                    max($0.distanceKilometers * 1_000, 0)
                }
            )
            // Watch-owned Ghost voices must not be split between speakers.
            liveCoach.preferIPhoneAudioWhenReachable = false
            liveCoach.useAcknowledgedVoiceLease = false

            var runningTransfer =
                WatchRunningWorkoutTransfer(
                    title:
                        "Live Ghost · \(title)",
                    steps: [],
                    routeAlerts:
                        settings
                            .routeAlertConfiguration
                )

            runningTransfer.heartRateZoneMaximumBPM = maximumHeartRateBPM

            // Send ATHLTH guidance before HealthKit starts the Watch session.
            // This removes the launch race where the first kilometre could
            // begin with the Watch still holding an older/disabled coach config.
            watchConnection
                .sendAudioCoachConfiguration(
                    liveCoach
                )
            watchConnection
                .sendRunningWorkout(
                    runningTransfer
                )

            try await watchConnection
                .startWorkoutOnWatch(
                    .running
                )

            // Re-send after launch as a durable fallback while WCSession
            // reachability is settling.
            watchConnection
                .sendAudioCoachConfiguration(
                    liveCoach
                )
            watchConnection
                .sendRunningWorkout(
                    runningTransfer
                )
        } catch {
            watchConnection
                .sendWorkoutRouteSelection(nil)
            throw error
        }
    }

    static func coexistingGhostAudio(
        _ ghostAudio:
            WatchGhostRaceAudioConfiguration?,
        audioCoach:
            WatchAudioCoachConfiguration
    ) -> WatchGhostRaceAudioConfiguration? {
        guard var ghostAudio
        else {
            return nil
        }

        let coachHasPeriodicCue =
            audioCoach.enabled &&
            (
                (audioCoach
                    .distanceIntervalMeters ??
                    0) > 0 ||
                (audioCoach
                    .timeIntervalSeconds ??
                    0) > 0
            )

        if coachHasPeriodicCue,
           ghostAudio.enabled,
           ghostAudio
            .resolvedPeriodicDelivery
            .usesVoice {
            // If both fire on the same kilometre the higher-priority Ghost
            // cue wins and the user's ordinary Audio Coach metric cue gets
            // dropped by the guidance priority gate. Keep Ghost's periodic
            // awareness as a haptic, while lead changes and important race
            // events keep their configured voice/haptic delivery.
            ghostAudio.periodicDelivery =
                .haptic
        }

        return ghostAudio
    }

    static func preparedTransfer(
        ghostRace: GhostRaceStore,
        audio:
            WatchGhostRaceAudioConfiguration
    ) -> WatchGhostRaceTransfer? {
        guard let reference =
                ghostRace.reference
        else {
            return nil
        }

        let pointStep =
            max(
                reference.points.count /
                    320,
                1
            )
        var points =
            reference.points
                .enumerated()
                .compactMap {
                    index,
                    point
                    -> WatchGhostRaceTimingPoint? in

                    guard index % pointStep == 0 ||
                            index ==
                            reference.points.count - 1
                    else {
                        return nil
                    }

                    return WatchGhostRaceTimingPoint(
                        elapsedTime:
                            point.elapsedTime,
                        cumulativeMeters:
                            point.cumulativeMeters
                    )
                }

        if let final =
                reference.points.last,
           points.last?.cumulativeMeters !=
                final.cumulativeMeters {
            points.append(
                WatchGhostRaceTimingPoint(
                    elapsedTime:
                        final.elapsedTime,
                    cumulativeMeters:
                        final.cumulativeMeters
                )
            )
        }

        return WatchGhostRaceTransfer(
            title: reference.title,
            referenceDuration:
                reference.durationSeconds,
            routeDistanceMeters:
                reference.routeDistanceMeters,
            points: points,
            audio: audio
        )
    }

    private static func launchPrepared(
        title: String,
        ownerID: UUID,
        comparisonRouteID: UUID? = nil,
        opponentName: String? = nil,
        ghostRace: GhostRaceStore,
        watchConnection: AppleWatchConnectionStore,
        phoneWorkout: IPhoneWorkoutStore?,
        captureDevice: WorkoutCaptureDevice,
        settings: AppSettingsStore,
        maximumHeartRateBPM: Double? = nil,
        warmup: ATHLTHRouteWarmupConfiguration = .disabled
    ) async throws {
        guard let raceRoute =
                ghostRace.temporaryRoute(
                    ownerID: ownerID,
                    comparisonRouteID:
                        comparisonRouteID
                ),
              let reference =
                ghostRace.reference
        else {
            ghostRace.cancel()
            throw GhostRacePreparationError
                .missingRoute
        }

        do {
            var standardAudioCoach =
                settings.audioCoachConfiguration(
                    enabled:
                        settings.audioCoachIsStandard(.running),
                    routeDistanceMeters:
                        raceRoute
                            .distanceKilometers *
                            1_000
                )
            if captureDevice == .appleWatch {
                standardAudioCoach.preferIPhoneAudioWhenReachable = false
                standardAudioCoach.useAcknowledgedVoiceLease = false
            }
            let ghostAudio =
                coexistingGhostAudio(
                    settings
                        .ghostRaceAudioConfiguration,
                    audioCoach:
                        standardAudioCoach
                )

            if captureDevice == .iPhone {
                guard let phoneWorkout else {
                    throw NSError(
                        domain: "ATHLTH.GhostRace",
                        code: 22,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                "iPhone workout recorder is unavailable."
                        ]
                    )
                }

                guard phoneWorkout.active == nil, !phoneWorkout.hasPendingLaunch,
                      !watchConnection.hasActiveIPhoneWorkout, !watchConnection.workoutLaunchInProgress else {
                    throw NSError(
                        domain: "ATHLTH.GhostRace",
                        code: 23,
                        userInfo: [NSLocalizedDescriptionKey:
                            ATHLTHLocalization.choose(english: "Finish the active workout first.", norwegian: "Avslutt økten som pågår først.")]
                    )
                }
                let admissionID = try ATHLTHWorkoutRecordingArbiter.reserveLaunch()
                defer { ATHLTHWorkoutRecordingArbiter.releaseLaunch(admissionID) }

                phoneWorkout.start(
                    walking: false,
                    route: raceRoute,
                    title:
                        "Ghost Race · \(title)",
                    audioCoach:
                        standardAudioCoach,
                    structuredWorkout:
                        warmup.runningTransfer(
                            title: "Ghost Race · \(title)",
                            routeAlerts: settings.routeAlertConfiguration,
                            autoPauseEnabled: nil),
                    routeAlerts:
                        settings
                            .routeAlertConfiguration,
                    ghostUpdates:
                        ghostAudio,
                    admissionID: admissionID
                )
                guard phoneWorkout.active != nil else {
                    throw NSError(
                        domain: "ATHLTH.GhostRace",
                        code: 24,
                        userInfo: [NSLocalizedDescriptionKey:
                            ATHLTHLocalization.choose(
                                english: "Ghost Race could not start recording on iPhone. Check location access and try again.",
                                norwegian: "Ghost Race fikk ikke startet registreringen på iPhone. Kontroller stedstilgang og prøv igjen."
                            )]
                    )
                }
                phoneWorkout
                    .configureGhostOpponentName(
                        opponentName
                    )
                return
            }

            try watchConnection.sendRoute(
                raceRoute
            )
            watchConnection
                .sendWorkoutRouteSelection(
                    raceRoute.id
                )

            let watchPointStep =
                max(
                    reference.points.count /
                        320,
                    1
                )

            var watchPoints =
                reference.points
                    .enumerated()
                    .compactMap {
                        index,
                        point
                        -> WatchGhostRaceTimingPoint? in

                        guard index %
                                    watchPointStep ==
                                    0 ||
                                index ==
                                    reference
                                        .points
                                        .count -
                                    1
                        else {
                            return nil
                        }

                        return WatchGhostRaceTimingPoint(
                            elapsedTime:
                                point.elapsedTime,
                            cumulativeMeters:
                                point
                                    .cumulativeMeters
                        )
                    }

            if let final =
                    reference.points.last,
               watchPoints.last?
                .cumulativeMeters !=
                    final.cumulativeMeters {
                watchPoints.append(
                    WatchGhostRaceTimingPoint(
                        elapsedTime:
                            final.elapsedTime,
                        cumulativeMeters:
                            final.cumulativeMeters
                    )
                )
            }

            let ghostTransfer = WatchGhostRaceTransfer(
                    title: reference.title,
                    referenceDuration:
                        reference
                            .durationSeconds,
                    routeDistanceMeters:
                        reference
                            .routeDistanceMeters,
                    points: watchPoints,
                    audio:
                        ghostAudio,
                    opponentName:
                        opponentName
                )
            watchConnection.sendGhostRace(ghostTransfer)

            var runningTransfer = warmup.runningTransfer(
                title: "Ghost Race · \(title)",
                routeAlerts: settings.routeAlertConfiguration,
                autoPauseEnabled: nil
            ) ??
                WatchRunningWorkoutTransfer(
                    title: "Ghost Race · \(title)",
                    steps: [],
                    routeAlerts: settings.routeAlertConfiguration
                )
            runningTransfer.heartRateZoneMaximumBPM = maximumHeartRateBPM

            // Audio Coach owns the user's requested periodic metric cadence.
            // Ghost keeps haptic periodic status plus important lead-change
            // alerts so the two systems do not talk over one another.
            watchConnection
                .sendAudioCoachConfiguration(
                    standardAudioCoach
                )
            watchConnection
                .sendRunningWorkout(
                    runningTransfer
                )

            try await watchConnection
                .startWorkoutOnWatch(
                    .running
                )

            // A HealthKit remote launch can start before queued WCSession data
            // reaches Watch. Refresh the fixed Ghost after startup as well,
            // otherwise the workout may run with no opponent.
            watchConnection.sendWorkoutRouteSelection(raceRoute.id)
            watchConnection.sendGhostRace(ghostTransfer)
            watchConnection
                .sendAudioCoachConfiguration(
                    standardAudioCoach
                )
            watchConnection
                .sendRunningWorkout(
                    runningTransfer
                )
        } catch {
            ghostRace.cancel()
            watchConnection
                .sendWorkoutRouteSelection(nil)
            watchConnection
                .clearGhostRace()
            throw error
        }
    }
}
