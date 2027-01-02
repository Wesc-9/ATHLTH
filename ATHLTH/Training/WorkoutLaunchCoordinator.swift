import Foundation

struct PlannedWorkoutWatchBuilder {
    static func strengthSnapshot(
        _ workout: PlannedSession
    ) -> WatchStrengthSessionSnapshot? {
        guard workout.kind == .strength,
              !workout.exercises.isEmpty
        else {
            return nil
        }

        let queue =
            workout.exercises
                .enumerated()
                .map {
                    index,
                    planned in

                    let setTargets =
                        planned
                            .resolvedSetTargets
                    let setCount =
                        setTargets.count
                    let plans =
                        Array(
                            setTargets.enumerated()
                        )
                        .map {
                            index,
                            target in

                            WatchStrengthSetPlan(
                                setNumber:
                                    index + 1,
                                reps:
                                    planned
                                        .resolvedTargetKind ==
                                        .reps
                                        ? target.reps
                                        : nil,
                                durationSeconds:
                                    planned
                                        .resolvedTargetKind ==
                                        .time
                                        ? target
                                            .durationSeconds
                                        : nil,
                                weightKilograms:
                                    planned
                                        .resolvedLoadKind ==
                                        .weightKilograms
                                        ? target
                                            .weightKilograms
                                        : nil,
                                resistanceLevel:
                                    planned
                                        .resolvedLoadKind ==
                                        .resistanceLevel
                                        ? target
                                            .resistanceLevel
                                        : nil,
                                restSeconds:
                                    target
                                        .restSeconds,
                                targetRPE:
                                    target
                                        .targetRPE,
                                targetRIR:
                                    target
                                        .targetRIR,
                                isWarmUp:
                                    target
                                        .isWarmUp
                            )
                        }

                    return WatchStrengthExerciseSummary(
                        index: index,
                        name:
                            planned
                                .embeddedExercise
                                .name,
                        primaryMuscles:
                            planned
                                .embeddedExercise
                                .primaryMuscles,
                        setCount:
                            setCount,
                        instructions:
                            planned
                                .embeddedExercise
                                .instructions,
                        secondaryMuscles:
                            planned
                                .embeddedExercise
                                .secondaryMuscles,
                        equipment:
                            planned
                                .embeddedExercise
                                .equipment,
                        setPlans:
                            plans,
                        isUnilateral:
                            planned.isPerSide
                    )
                }

        guard let first =
                queue.first,
              let firstPlan =
                first.setPlans?.first
        else {
            return nil
        }

        return WatchStrengthSessionSnapshot(
            workoutID:
                workout.id,
            title:
                workout.title,
            exerciseIndex: 0,
            exerciseCount:
                queue.count,
            exerciseName:
                first.name,
            primaryMuscles:
                first.primaryMuscles,
            setIndex: 0,
            setCount:
                first.setCount,
            setNumber: 1,
            completedSets: 0,
            totalSets:
                queue.reduce(0) {
                    $0 + $1.setCount
                },
            draftReps:
                firstPlan.reps ?? 8,
            draftWeightKilograms:
                firstPlan
                    .weightKilograms ??
                20,
            draftRestSeconds:
                firstPlan.restSeconds ??
                90,
            draftDurationSeconds:
                firstPlan
                    .durationSeconds,
            draftResistanceLevel:
                firstPlan
                    .resistanceLevel,
            targetKindRaw:
                firstPlan
                    .durationSeconds != nil
                    ? "time"
                    : "reps",
            loadKindRaw:
                firstPlan
                    .resistanceLevel != nil
                    ? "resistanceLevel"
                    : "weightKilograms",
            isResting: false,
            restEndsAt: nil,
            currentExerciseComplete:
                false,
            hasNextExercise:
                queue.count > 1,
            allExercisesComplete:
                false,
            updatedAt: Date(),
            inputMode:
                .appleWatch,
            draftRPE:
                plannedDefaultRPE(
                    workout
                ),
            draftRIR:
                plannedDefaultRIR(
                    workout
                ),
            isWarmUp:
                firstPlan.isWarmUp,
            effortMetricRaw:
                "rpe",
            exerciseQueue:
                queue,
            startedAt: nil,
            plannedSessionID:
                workout.id,
            allowsLiveExerciseBuilding:
                false,
            isUnilateral:
                first.isUnilateral
        )
    }

    private static func plannedDefaultRPE(
        _ workout: PlannedSession
    ) -> Double? {
        workout.exercises
            .first?
            .resolvedSetTargets
            .first?
            .targetRPE ??
        workout.exercises
            .first?
            .targetRPE ??
        8
    }

    private static func plannedDefaultRIR(
        _ workout: PlannedSession
    ) -> Double? {
        workout.exercises
            .first?
            .resolvedSetTargets
            .first?
            .targetRIR ??
        workout.exercises
            .first?
            .targetRIR ??
        2
    }


    static func watchKind(
        for kind: WorkoutKind
    ) -> WatchWorkoutKind? {
        switch kind {
        case .running:
            return .running
        case .walking:
            return .walking
        case .strength:
            return .strength
        case .mobility, .recovery, .custom:
            return nil
        }
    }

    static func route(
        for workout: PlannedSession,
        routes: [TrainingRoute]
    ) -> TrainingRoute? {
        guard let routeID = workout.routeID else {
            return nil
        }

        return routes.first { $0.id == routeID }
    }

    static func audioCoachConfiguration(
        for workout: PlannedSession,
        selectedRoute: TrainingRoute?,
        defaultConfiguration: WatchAudioCoachConfiguration
    ) -> WatchAudioCoachConfiguration {
        var configuration =
            workout.audioCoachConfiguration ??
            defaultConfiguration
        // Saved workouts from older builds inherit the athlete's current
        // motivation and landmark profile without losing workout overrides.
        if configuration.smartPrompts == nil {
            configuration.smartPrompts = defaultConfiguration.smartPrompts
        }

        // A saved workout may override other Audio Coach preferences,
        // but fuel voice reminders follow the current athlete's opt-in.
        configuration.fuelReminderIntervalMinutes =
            configuration.enabled
                ? defaultConfiguration.fuelReminderIntervalMinutes : nil
        configuration.fuelReminderDurationMinutes =
            configuration.enabled
                ? defaultConfiguration.fuelReminderDurationMinutes : nil
        configuration.fuelCarbohydrateGramsPerHour =
            configuration.enabled
                ? defaultConfiguration.fuelCarbohydrateGramsPerHour : nil
        configuration.fuelFluidMLPerHour =
            configuration.enabled
                ? defaultConfiguration.fuelFluidMLPerHour : nil

        configuration.routeDistanceMeters =
            selectedRoute.map {
                $0.distanceKilometers * 1_000
            }
            ?? workout.targetDistanceKilometers.map {
                $0 * 1_000
            }

        return configuration
    }

    /// Converts the authoritative advanced workout recipe to the exact
    /// ordered Watch steps, including explicit final recovery and active jog.
    /// Legacy RunningWorkoutTemplate plans retain their existing builder.
    static func runningStepsFromEditedBlocks(
        _ blocks: [WorkoutTemplateBlock]
    ) -> [WatchRunningWorkoutStep] {
        blocks.expandedForExecution().compactMap { block in
            guard block.kind == .run || block.kind == .rest else { return nil }
            let measure = ATHLTHQuickRunTimelineAdapter.completionMeasure(for: block)
            let phase: String
            if block.isRestOrActiveRecovery || block.resolvedPhase == .recovery {
                phase = "recovery"
            } else {
                switch block.resolvedPhase {
                case .warmup: phase = "warmup"
                case .cooldown: phase = "cooldown"
                case .main: phase = "work"
                case .recovery: phase = "recovery"
                }
            }
            let pace = block.targetPaceSecondsPerKilometer
            return WatchRunningWorkoutStep(
                id: UUID(), title: block.title, measure: measure,
                // Preserve both authored targets even when the selected
                // completion criterion is time OR distance. Some terrain
                // plans prescribe a time cap and a distance benchmark.
                // The Watch engine still completes by the explicit measure.
                distanceMeters: block.distanceMeters,
                durationSeconds: block.durationSeconds,
                intensityText: block.targetText,
                targetPaceMinSecondsPerKilometer: pace,
                targetPaceMaxSecondsPerKilometer: pace.map {
                    max($0, block.targetPaceMaxSecondsPerKilometer ?? $0)
                },
                phase: phase, targetHeartRateZone: block.targetHeartRateZone,
                targetHeartRatePercentMin: block.targetHeartRatePercentMin,
                targetHeartRatePercentMax: block.targetHeartRatePercentMax,
                targetTreadmillInclinePercent:
                    block.isIndoor == true ? block.treadmillInclinePercent : nil,
                ghostFollowsRecovery: phase == "recovery" && block.kind != .rest,
                ghostSourceSegmentID: block.ghostSegmentID,
                coachBrief: phase == "work" ? block.notes : nil,
                recoveryStyle: phase == "recovery" ? (block.kind == .rest ? .passive : .activeJog) : nil,
                manuallyAdvance: block.manuallyAdvance,
                climb: ATHLTHRunningLibraryExerciseAdapter.climbTarget(block)
            )
        }
    }

    static func runningTransfer(
        from workout: PlannedSession,
        routeAlerts: WatchRouteAlertConfiguration,
        autoPauseEnabled: Bool? = nil
    ) -> WatchRunningWorkoutTransfer {
        let editedBlocks = workout.resolvedWorkoutBlocks
        let recipeGhost = editedBlocks.compactMap(\.intervalGhostConfiguration)
            .first.flatMap { $0.isEnabled && $0.isValid ? $0 : nil }
        let intervalGhost: ATHLTHIntervalGhostPacer.WorkoutConfiguration? = {
            guard workout.kind == .running, workout.lobbyRouteFreeGhostEnabled == true,
                  let pace = workout.targetPaceSecondsPerKilometer,
                  pace.isFinite, (60...3600).contains(pace),
                  RunEnvironment.forPlannedSession(workout) != .treadmill else { return recipeGhost }
            var configuration = ATHLTHIntervalGhostPacer.WorkoutConfiguration()
            configuration.isEnabled = true
            configuration.defaultPaceSecondsPerKilometer = pace
            configuration.coverage = .entireWorkout
            return configuration
        }()
        if (workout.kind == .running || workout.kind == .walking),
           !editedBlocks.isEmpty,
           editedBlocks.contains(where: { $0.kind == .run }),
           editedBlocks.allSatisfy({
               $0.kind == .run || $0.kind == .rest
           }) {
            let steps = runningStepsFromEditedBlocks(editedBlocks)
            return WatchRunningWorkoutTransfer(
                title: workout.title,
                steps: steps,
                sourceWorkoutID: workout.id,
                routeAlerts: workout.routeAlertConfiguration ?? routeAlerts,
                targetAlerts: workout.targetAlertConfiguration,
                treadmillInclinePercent: editedBlocks.first(where: {
                    $0.kind == .run && !$0.isActiveRecovery &&
                    $0.isIndoor == true &&
                    $0.treadmillInclinePercent != nil
                })?.treadmillInclinePercent,
                autoPauseEnabled: autoPauseEnabled ?? workout.autoPauseEnabled,
                autoAdvanceTimedSteps: workout.resolvedRunningWorkouts.allSatisfy { $0.autoAdvanceTimedSteps != false },
                autoStartMainAfterWarmup:
                    workout.resolvedRunningWorkouts.first?.autoStartMainAfterWarmup,
                intervalCoachCueEverySeconds:
                    workout.resolvedRunningWorkouts.first?.intervalCoachCueEverySeconds,
                intervalCoachCountdownSeconds:
                    workout.resolvedRunningWorkouts.first?.intervalCoachCountdownSeconds,
                intervalGhostConfiguration: intervalGhost
            )
        }

        let structured = workout.resolvedRunningWorkouts

        if !structured.isEmpty {
            return WatchRunningWorkoutTransfer(
                title: workout.title,
                steps: structured.flatMap {
                    runningSteps(from: $0)
                },
                sourceWorkoutID: workout.id,
                routeAlerts:
                    workout.routeAlertConfiguration ??
                    routeAlerts,
                targetAlerts:
                    workout.targetAlertConfiguration,
                autoPauseEnabled:
                    autoPauseEnabled ??
                    workout.autoPauseEnabled,
                autoAdvanceTimedSteps:
                    structured.allSatisfy { $0.autoAdvanceTimedSteps != false },
                autoStartMainAfterWarmup: structured.first?.autoStartMainAfterWarmup,
                intervalCoachCueEverySeconds: structured.first?.intervalCoachCueEverySeconds,
                intervalCoachCountdownSeconds: structured.first?.intervalCoachCountdownSeconds,
                intervalGhostConfiguration: intervalGhost
            )
        }

        let fallback: WatchRunningWorkoutStep

        if let distance =
                workout.targetDistanceKilometers,
           distance > 0 {
            fallback = WatchRunningWorkoutStep(
                id: UUID(),
                title: workout.title,
                measure: .distance,
                distanceMeters: distance * 1_000,
                durationSeconds: nil,
                intensityText: plannedPaceText(workout),
                targetPaceMinSecondsPerKilometer:
                    workout.targetPaceSecondsPerKilometer,
                targetPaceMaxSecondsPerKilometer:
                    workout.targetPaceSecondsPerKilometer
            )
        } else if let minutes = workout.durationMinutes,
                  minutes > 0 {
            fallback = WatchRunningWorkoutStep(
                id: UUID(),
                title: workout.title,
                measure: .time,
                distanceMeters: nil,
                durationSeconds:
                    TimeInterval(minutes * 60),
                intensityText: plannedPaceText(workout),
                targetPaceMinSecondsPerKilometer:
                    workout.targetPaceSecondsPerKilometer,
                targetPaceMaxSecondsPerKilometer:
                    workout.targetPaceSecondsPerKilometer
            )
        } else {
            fallback = WatchRunningWorkoutStep(
                id: UUID(),
                title: workout.title,
                measure: .open,
                distanceMeters: nil,
                durationSeconds: nil,
                intensityText: plannedPaceText(workout),
                targetPaceMinSecondsPerKilometer:
                    workout.targetPaceSecondsPerKilometer,
                targetPaceMaxSecondsPerKilometer:
                    workout.targetPaceSecondsPerKilometer
            )
        }

        return WatchRunningWorkoutTransfer(
            title: workout.title,
            steps: [fallback],
            sourceWorkoutID: workout.id,
            routeAlerts:
                workout.routeAlertConfiguration ??
                routeAlerts,
            targetAlerts:
                workout.targetAlertConfiguration,
            autoPauseEnabled:
                autoPauseEnabled ??
                workout.autoPauseEnabled,
            intervalGhostConfiguration: intervalGhost
        )
    }

    static func runningTransfer(
        from workout: RunningWorkoutTemplate,
        routeAlerts: WatchRouteAlertConfiguration,
        autoPauseEnabled: Bool? = nil
    ) -> WatchRunningWorkoutTransfer {
        WatchRunningWorkoutTransfer(
            title: workout.title,
            steps: runningSteps(from: workout),
            // Personal pace/incline copies retain the competition source
            // identity. This is essential for verified work-interval scoring
            // with the shared template ID in the accepted invitation.
            sourceWorkoutID: workout.sharedSourceWorkoutID ?? workout.id,
            routeAlerts: routeAlerts,
            autoPauseEnabled: autoPauseEnabled,
            autoAdvanceTimedSteps: workout.autoAdvanceTimedSteps,
            autoStartMainAfterWarmup: workout.autoStartMainAfterWarmup,
            intervalCoachCueEverySeconds: workout.intervalCoachCueEverySeconds,
            intervalCoachCountdownSeconds: workout.intervalCoachCountdownSeconds
        )
    }

    private static func runningSteps(
        from template: RunningWorkoutTemplate
    ) -> [WatchRunningWorkoutStep] {
        template.blocks.flatMap { (block: RunningWorkoutBlock) -> [WatchRunningWorkoutStep] in
            // A manual Start main section replaces an old post-warm-up
            // preparation pause; the athlete chooses the exact wait time.
            if template.autoStartMainAfterWarmup != true,
               block.kind == .recovery,
               (block.title == "Pause før hoveddel" ||
                block.title == "Recovery after warm-up") { return [] }
            let count = max(block.repetitions, 1)
            var steps: [WatchRunningWorkoutStep] = []

            for position in 1...count {
                let resolved = block.resolvedWork(at: position)
                let override = block.override(for: position)
                let title = count > 1
                    ? "\(block.title) \(position)/\(count)" : block.title
                let working = block.kind == .work
                // Notes are spoken as guidance, not substituted for the
                // interval's actual title on the Watch and iPhone.
                let guidance = [template.coachBrief, block.notes, override?.notes]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: ". ")
                steps.append(runningStep(
                    title: title, target: resolved,
                    phase: block.kind.rawValue,
                    ghostPace: working
                        ? (override?.ghostPaceSecondsPerKilometer ??
                           template.intervalGhostPaceSecondsPerKilometer)
                        : nil,
                    coachBrief: working && !guidance.isEmpty ? guidance : nil,
                    intervalMotivation: working ? block.intervalMotivation : nil,
                    coachGroupID: working ? block.id : nil,
                    spokenReport: working ? block.spokenReport : nil
                ))

                if let recovery = block.resolvedRecovery(after: position) {
                    // An explicitly enabled recovery Ghost implies moving recovery
                    // unless the athlete deliberately chose standing rest.
                    // Without this, legacy time-only rests become passive and
                    // silently discard the user's follow-recovery preference.
                    let followRecovery = template.intervalGhostFollowRecovery == true &&
                        (template.intervalGhostPaceSecondsPerKilometer.map {
                            $0.isFinite && $0 > 0
                        } ?? false)
                    let style = block.recoveryStyle ??
                        ((followRecovery || recovery.measure == .distance ||
                          recovery.intensity.paceMinSecondsPerKilometer != nil)
                         ? .activeJog : .passive)
                    steps.append(runningStep(
                        title: style == .activeJog
                            ? ATHLTHLocalization.choose(english: "Easy jog \(position)", norwegian: "Joggepause \(position)")
                            : ATHLTHLocalization.choose(english: "Standing rest \(position)", norwegian: "Stillestående pause \(position)"),
                        target: recovery,
                        phase: RunningBlockKind.recovery.rawValue,
                        ghostPace: style == .activeJog && followRecovery
                            ? template.intervalGhostPaceSecondsPerKilometer : nil,
                        ghostFollowsRecovery: style == .activeJog && followRecovery,
                        slowdownPercent: template.intervalGhostRecoverySlowdownPercent,
                        recoveryStyle: style,
                        coachGroupID: block.id,
                        spokenReport: block.spokenReport
                    ))
                }
            }
            return steps
        }
    }

    private static func runningStep(
        title: String,
        target: RunningStepTarget,
        phase: String,
        ghostPace: Double? = nil,
        ghostFollowsRecovery: Bool? = nil,
        slowdownPercent: Int? = nil,
        coachBrief: String? = nil,
        intervalMotivation: ATHLTHIntervalMotivationSettings? = nil,
        recoveryStyle: ATHLTHRunningRecoveryStyle? = nil,
        coachGroupID: UUID? = nil,
        spokenReport: ATHLTHIntervalSpokenReport? = nil
    ) -> WatchRunningWorkoutStep {
        let passive = recoveryStyle == .passive
        let measure: WatchRunningStepMeasure
        switch target.measure {
        case .distance: measure = .distance
        case .time: measure = .time
        case .open: measure = .open
        }
        return WatchRunningWorkoutStep(
            id: UUID(),
            title: title,
            measure: measure,
            distanceMeters: target.distanceMeters,
            durationSeconds: target.durationSeconds,
            intensityText: runningIntensityText(target.intensity),
            targetPaceMinSecondsPerKilometer: passive ? nil : target.intensity.paceMinSecondsPerKilometer,
            targetPaceMaxSecondsPerKilometer: passive ? nil : target.intensity.paceMaxSecondsPerKilometer,
            phase: phase,
            // Preserve a zone deliberately prescribed for recovery even when
            // the movement style is passive (only pace/incline are suppressed).
            targetHeartRateZone: target.intensity.heartRateZone,
            targetTreadmillInclinePercent: passive ? nil : target.treadmillInclinePercent,
            ghostPaceSecondsPerKilometer: ghostPace,
            ghostFollowsRecovery: ghostFollowsRecovery,
            ghostRecoverySlowdownPercent: slowdownPercent,
            coachBrief: coachBrief,
            intervalMotivation: intervalMotivation,
            recoveryStyle: recoveryStyle,
            coachGroupID: coachGroupID,
            spokenReport: spokenReport
        )
    }

    private static func runningIntensityText(
        _ intensity: RunningIntensityTarget
    ) -> String? {
        switch intensity.kind {
        case .none:
            return nil
        case .easy:
            return ATHLTHLocalization.choose(english: "Easy effort", norwegian: "Rolig innsats")
        case .pace:
            if let minimum =
                    intensity
                        .paceMinSecondsPerKilometer,
               let maximum =
                    intensity
                        .paceMaxSecondsPerKilometer {
                return
                    "\(paceText(minimum))–\(paceText(maximum)) /km"
            }

            if let pace =
                    intensity
                        .paceMinSecondsPerKilometer ??
                    intensity
                        .paceMaxSecondsPerKilometer {
                return "\(paceText(pace)) /km"
            }

            return ATHLTHLocalization.choose(english: "Pace target", norwegian: "Tempomål")
        case .heartRateZone:
            if let zone = intensity.heartRateZone {
                return ATHLTHLocalization.choose(english: "Heart-rate zone \(zone)", norwegian: "Pulssone \(zone)")
            }
            return ATHLTHLocalization.choose(english: "Heart-rate target", norwegian: "Pulsmål")
        case .rpe:
            if let rpe = intensity.rpe {
                return String(
                    format: "RPE %.1f",
                    rpe
                )
            }
            return ATHLTHLocalization.choose(english: "RPE target", norwegian: "RPE-mål")
        }
    }

    private static func plannedPaceText(
        _ workout: PlannedSession
    ) -> String? {
        guard let pace =
                workout
                    .targetPaceSecondsPerKilometer,
              pace > 0
        else {
            return nil
        }

        return "\(paceText(pace)) /km"
    }

    private static func paceText(
        _ secondsPerKilometer: Double
    ) -> String {
        let total = max(
            Int(secondsPerKilometer.rounded()),
            0
        )

        return String(
            format: "%d:%02d",
            total / 60,
            total % 60
        )
    }
}

@MainActor
enum WorkoutLaunchCoordinator {
    static func resolvedSpotifyPlaylist(
        workout: PlannedSession,
        session: AppSessionStore
    ) -> SpotifyPlaylistReference? {
        if let workoutAutoplay =
                workout.spotifyAutoplayOnStart {
            guard workoutAutoplay else {
                return nil
            }

            return workout.spotifyPlaylist
        }

        // Legacy plans stored Spotify at program level. Keep that behavior
        // only when the workout has no explicit Spotify override.
        guard
            let plan =
                session.trainingPlan(
                    containingSessionID:
                        workout.id
                ),
            plan.spotifyAutoplayOnWorkoutStart
        else {
            return nil
        }

        return plan.spotifyPlaylist
    }

    static func startLinkedSpotifyIfNeeded(
        workout: PlannedSession,
        session: AppSessionStore,
        settings: AppSettingsStore,
        spotify: SpotifyPlaybackStore,
        captureDevice: WorkoutCaptureDevice = .iPhone
    ) {
        // «Shall I start the music?» plays the workout's own list.
        ATHLTHMotionMusic.workoutPlaylist = workout.spotifyPlaylist ??
            session.trainingPlan(containingSessionID: workout.id)?.spotifyPlaylist
        // Spotify App Remote runs in the iPhone app; it cannot choose the
        // Watch's Bluetooth audio target. Launching here can resume a remote
        // Spotify Connect speaker instead of the athlete's headphones.
        guard ATHLTHSpotifyWorkoutOutputPolicy.mayAutoplayFromIPhone(for: captureDevice) else { return }
        let hasWorkoutOverride =
            workout.spotifyAutoplayOnStart != nil

        guard
            (
                hasWorkoutOverride ||
                settings.spotifyAutoplayLinkedPlaylists
            ),
            let playlist =
                resolvedSpotifyPlaylist(
                    workout: workout,
                    session: session
                )
        else {
            return
        }

        Task { @MainActor in
            await spotify.startLinkedPlaylist(
                playlist,
                settings: settings,
                respectGlobalAutoplay:
                    !hasWorkoutOverride
            )
        }
    }

    private static func startQuickSpotifyIfNeeded(
        playlist: SpotifyPlaylistReference?,
        autoplay: Bool,
        settings: AppSettingsStore,
        spotify: SpotifyPlaybackStore,
        captureDevice: WorkoutCaptureDevice = .iPhone
    ) {
        ATHLTHMotionMusic.workoutPlaylist = playlist
        // Never start iPhone Spotify App Remote for a Watch-owned workout.
        // Music on Watch is controlled locally in the installed Spotify app.
        guard ATHLTHSpotifyWorkoutOutputPolicy.mayAutoplayFromIPhone(for: captureDevice),
              autoplay,
              let playlist
        else {
            return
        }

        Task { @MainActor in
            await spotify.startLinkedPlaylist(
                playlist,
                settings: settings,
                respectGlobalAutoplay: false
            )
        }
    }


    /// Resolve the exact original plan, never quietly substituting a free run
    /// when a previously scheduled workout has disappeared or changed sport.
    private static func approvedEndurancePlan(
        planID: UUID?,
        workoutID: UUID?,
        standaloneSessionID: UUID? = nil,
        session: AppSessionStore?,
        expectedKind: WorkoutKind,
        device: WorkoutCaptureDevice
    ) throws -> PlannedSession? {
        guard ATHLTHPlannedLaunchIdentityPolicy.hasCompleteLink(
            planID: planID, sessionID: workoutID
        ) else {
            throw ATHLTHWorkoutCaptureAdmission.Rejection
                .requiresDedicatedActivityCapture
        }
        if let standaloneSessionID {
            guard planID == nil, workoutID == nil, let session,
                  let workout = session.standalonePlannedSessions.first(where: { $0.id == standaloneSessionID }),
                  workout.cancelledAt == nil, !workout.isExplicitRestDay,
                  session.recordedTimes(for: workout.id)?.endedAt == nil else {
                throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture
            }
            try ATHLTHWorkoutCaptureAdmission.requireSupportedEnduranceCapture(
                for: workout, expectedKind: expectedKind, device: device
            )
            return workout
        }
        guard let planID, let workoutID else { return nil }
        guard let session,
              let plan = session.trainingPlan(withID: planID),
              let workout = plan.weeks.flatMap(\.days).flatMap(\.sessions)
                  .first(where: { $0.id == workoutID }) else {
            throw ATHLTHWorkoutCaptureAdmission.Rejection
                .requiresDedicatedActivityCapture
        }
        try ATHLTHWorkoutCaptureAdmission.requireSupportedEnduranceCapture(
            for: workout, expectedKind: expectedKind, device: device
        )
        return workout
    }

    static func startRunQuick(
        configuration: RunQuickStartConfiguration,
        session: AppSessionStore,
        settings: AppSettingsStore,
        gear: ProfileGearStore,
        phoneWorkout: IPhoneWorkoutStore,
        watchConnection: AppleWatchConnectionStore,
        spotify: SpotifyPlaybackStore,
        ghostRace: GhostRaceStore? = nil,
        workoutMirroring:
            WorkoutMirroringStore? = nil,
        plannedPlanID: UUID? = nil,
        plannedSessionID: UUID? = nil,
        standaloneSessionID: UUID? = nil,
        relayRequestID: UUID? = nil,
        verifiedSharedWorkout: PlannedSession? = nil
    ) async throws {
        let savedRunningWorkout = try approvedEndurancePlan(
            planID: plannedPlanID,
            workoutID: plannedSessionID,
            standaloneSessionID: standaloneSessionID,
            session: session,
            expectedKind: .running,
            device: configuration.captureDevice
        )
        if let verifiedSharedWorkout {
            guard let savedRunningWorkout, savedRunningWorkout.id == verifiedSharedWorkout.id,
                  relayRequestID != nil else { throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture }
            try ATHLTHWorkoutCaptureAdmission.requireSupportedEnduranceCapture(
                for: verifiedSharedWorkout, expectedKind: .running, device: configuration.captureDevice)
        }
        let plannedRunningWorkout = verifiedSharedWorkout ?? savedRunningWorkout
        let launchID = try ATHLTHWorkoutRecordingArbiter.reserveLaunch()
        defer { ATHLTHWorkoutRecordingArbiter.releaseLaunch(launchID) }

        // Do not hand a second run to Watch while a local run is active or
        // recovered. The existing workout remains the source of truth.
        try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
            phoneWorkout.activeSessionState
        )
        guard ATHLTHWorkoutRecordingArbiter.mayStartRunning(admissionID: launchID) else {
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }
        ATHLTHMotionWorkoutDefault.activate(
            owner: session.profile.userID,
            includeMotion: (plannedRunningWorkout ?? configuration.advancedWorkout)?.includeMotion
        )
        watchConnection.updateWatchMotion(ownerID: session.profile.userID)

        // Validate the shared timeline before handing a workout to iPad,
        // HealthKit, Apple Watch or the iPhone recording store.
        let sourceAdvanced = ATHLTHPlannedEnduranceRecipePolicy.canonicalSource(
            planned: plannedRunningWorkout,
            quickAdvanced: configuration.advancedWorkout
        )
        if let advanced = sourceAdvanced,
           let issue = ATHLTHQuickRunTimelineAdapter.validationError(for: advanced) {
            throw NSError(
                domain: "ATHLTH.QuickRunTimeline", code: 1,
                userInfo: [NSLocalizedDescriptionKey: issue]
            )
        }
        if ATHLTHDeviceRole.isIPad {
            var envelope =
                WorkoutDeviceRelayEnvelope(
                    kind: .run,
                    target:
                        WorkoutDeviceRelayTarget(
                            captureDevice:
                                configuration
                                    .captureDevice
                        ),
                    workoutPayload:
                        configuration
                            .trainTogetherInvitePayload(
                                savedRoutes:
                                    session.workoutRoutes
                            ),
                    watchAudioCoach:
                        settings.applyingFuelVoice(
                            to: configuration.audioCoach,
                            userID: session.profile.userID
                        ),
                    ghostTargetDurationSeconds:
                        configuration
                            .ghostTargetDurationSeconds,
                    ghostUpdates:
                        configuration
                            .ghostUpdates,
                    runEnvironment:
                        configuration.environment,
                    treadmillInclinePercent:
                        configuration
                            .treadmillInclinePercent,
                    spotifyPlaylist:
                        configuration
                            .spotifyPlaylist,
                    spotifyAutoplay:
                        configuration
                            .spotifyAutoplay,
                    gearIDs:
                        Array(
                            configuration.gearIDs
                        )
                )
            envelope.simplePresentation = configuration.simplePresentation ??
                !settings.resolvedAdvancedSetup(for: .running)
            envelope.plannedPlanID = plannedPlanID
            envelope.plannedSessionID = plannedSessionID
            envelope.standaloneSessionID = standaloneSessionID
            if standaloneSessionID != nil { envelope.version = 2 }

            try await WorkoutDeviceRelayStore
                .shared
                .enqueue(envelope)
            return
        }

        try await watchConnection.requireNoActiveWatchWorkout(
            forNativeWatchLaunch: relayRequestID == nil && configuration.captureDevice == .appleWatch,
            retryTransientFailure: configuration.captureDevice == .appleWatch
        )
        try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
            phoneWorkout.activeSessionState
        )
        guard ATHLTHWorkoutRecordingArbiter.mayStartRunning(admissionID: launchID) else {
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }

        let selectedRoute: TrainingRoute? = {
            // A saved structured route cannot re-enable GPS/route Ghost
            // after the athlete selects an indoor environment.
            guard configuration.environment == .outdoor else { return nil }
            if let route = configuration.route {
                return route
            }

            guard let routeID =
                    ATHLTHPlannedEnduranceRecipePolicy.canonicalRouteID(
                        planned: plannedRunningWorkout,
                        quickAdvanced: configuration.advancedWorkout,
                        quickWorkoutRouteID: configuration.workout?.routeID
                    )
            else {
                return nil
            }

            return session.workoutRoutes.first {
                $0.id == routeID
            }
        }()

        let resolvedAudioCoach = settings.applyingFuelVoice(
            to: configuration.audioCoach,
            userID: session.profile.userID
        )
        let resolvedGhostUpdates =
            GhostRaceStartService
                .coexistingGhostAudio(
                    configuration
                        .ghostUpdates,
                    audioCoach:
                        resolvedAudioCoach
                )

        if let targetDuration =
                configuration
                    .ghostTargetDurationSeconds {
            guard let selectedRoute,
                  let ghostRace
            else {
                throw NSError(
                    domain: "ATHLTH.RunLaunch",
                    code: 3,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            ATHLTHLocalization.choose(english: "Choose a route before starting a Ghost run.", norwegian: "Velg en rute før du starter et Ghost-løp.")
                    ]
                )
            }

            try ghostRace.prepareTarget(
                route: selectedRoute,
                targetDurationSeconds: targetDuration,
                strategy: configuration.ghostPacingStrategy
            )
        } else {
            ghostRace?.cancel()
            watchConnection.clearGhostRace()
        }

        // A simple planned run may have a distance or duration target
        // without a library template. Carry that target into the existing
        // iPhone/Watch running transfer rather than launching an untargeted
        // Free Run. The plan/session IDs come from an explicit plan launch.
        let structuredWorkout =
            plannedRunningWorkout.map {
                PlannedWorkoutWatchBuilder.runningTransfer(
                    from: $0,
                    routeAlerts: configuration.routeAlerts,
                    autoPauseEnabled: configuration.autoPauseEnabled
                )
            } ?? configuration.advancedWorkout.flatMap {
                ATHLTHQuickRunTimelineAdapter.transfer(
                    from: $0,
                    title: configuration.title,
                    routeAlerts: configuration.routeAlerts,
                    autoPauseEnabled: configuration.autoPauseEnabled
                )
            } ?? configuration.workout.map {
                PlannedWorkoutWatchBuilder
                    .runningTransfer(
                        from: $0,
                        routeAlerts:
                            configuration
                                .routeAlerts,
                        autoPauseEnabled:
                            configuration
                                .autoPauseEnabled
                    )
            } ?? (
                configuration.mode == .route
                    ? configuration.routeWarmup.runningTransfer(
                        title: configuration.title,
                        routeAlerts: configuration.routeAlerts,
                        autoPauseEnabled: configuration.autoPauseEnabled
                    )
                    : nil
            )

        if configuration.captureDevice == .iPhone {
            workoutMirroring?
                .clearIPhoneAudioCoach()
            gear.prepareNextWorkoutGear(
                configuration.gearIDs
            )
            ATHLTHPetStore.shared.prepareNextWorkoutPets(configuration.petIDs)
        if let catalog = ATHLTHPetStore.shared.makeWatchCatalog() {
            watchConnection.sendPetCatalog(catalog)
        }
            phoneWorkout.start(
                walking: false,
                route: selectedRoute,
                title: plannedRunningWorkout?.title ?? configuration.title,
                environment:
                    configuration.environment,
                treadmillInclinePercent:
                    configuration
                        .treadmillInclinePercent,
                treadmillSpeedKilometersPerHour:
                    configuration.treadmillInitialSpeedKilometersPerHour,
                audioCoach:
                    resolvedAudioCoach,
                structuredWorkout:
                    structuredWorkout,
                routeAlerts:
                    configuration
                        .routeAlerts,
                ghostUpdates:
                    resolvedGhostUpdates,
                autoPauseEnabled:
                    configuration
                        .autoPauseEnabled,
                plannedPlanID: plannedPlanID,
                plannedSessionID: standaloneSessionID ?? plannedSessionID,
                relayRequestID: relayRequestID,
                admissionID: launchID,
                simplePresentation: configuration.simplePresentation ??
                    !settings.resolvedAdvancedSetup(for: .running)
            )
            if let relayRequestID {
                guard let recording = phoneWorkout.active,
                      recording.relayRequestID == relayRequestID,
                      recording.end == nil else {
                    // GPS authorization may still be pending. A deferred
                    // future start is not a confirmed recording now.
                    phoneWorkout.cancelPendingRelayedLaunch(
                        requestID: relayRequestID
                    )
                    throw NSError(
                        domain: "ATHLTH.DeviceRelay", code: 409,
                        userInfo: [NSLocalizedDescriptionKey:
                            ATHLTHLocalization.choose(english: "Remote iPhone run has not started recording yet.", norwegian: "Løpeturen har ikke startet på iPhone ennå.")]
                    )
                }
            }

            guard phoneWorkout.active != nil || phoneWorkout.hasPendingLaunch else {
                throw NSError(domain: "ATHLTH.PhoneLaunch", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: phoneWorkout.message ?? ATHLTHLocalization.choose(
                        english: "The iPhone could not start recording.", norwegian: "iPhone kunne ikke starte registreringen.")
                ])
            }

            // Only a deliberately chosen track, and only for iPhone-owned
            // workouts. Apple Watch retains independent Spotify playback.
            let effortSong = configuration.advancedWorkout?.spotifyIntervalTrack
                ?? plannedRunningWorkout?.spotifyIntervalTrack
                ?? configuration.workout?.launchSpotifyIntervalTrack
            spotify.prepareIntervalTrack(
                effortSong,
                workoutID: phoneWorkout.active?.id
            )
            if let recording = phoneWorkout.active {
                // Exact per-drag and recovery songs for a private Running
                // Library preset. No song choice mutates the source recipe.
                var originalSteps: [WorkoutTemplateBlock]
                if let plannedRunningWorkout {
                    originalSteps = plannedRunningWorkout.resolvedWorkoutBlocks
                } else if let quick = configuration.advancedWorkout {
                    // Match the exact expanded timeline used by
                    // ATHLTHQuickRunTimelineAdapter.transfer.
                    originalSteps = ATHLTHUniversalWorkoutExecutionRecipe(workout: quick).blocks.expandedForExecution()
                } else {
                    originalSteps = configuration.workout?.recipePreviewBlocks ?? []
                }
                if let songs = configuration.workout?.launchStepSongs {
                    for (index, song) in songs
                        where originalSteps.indices.contains(index) {
                        originalSteps[index].spotifyTrack = song
                    }
                }
                let liveSteps = recording.structuredRunningWorkout?.steps ?? []
                // Only attach songs if every source part maps to one actual
                // HealthKit interval/recovery step in the same order.
                let aligned = !liveSteps.isEmpty &&
                    originalSteps.count == liveSteps.count &&
                    zip(originalSteps, liveSteps).allSatisfy { source, live in
                        source.durationSeconds == live.durationSeconds
                    }
                spotify.configureRunningStepSongs(
                    aligned ? originalSteps : [],
                    actualRunningStepCount: liveSteps.count,
                    workoutID: recording.id
                )
            }
            let initialEffortWorkout = phoneWorkout.active.flatMap { recording
                -> PhoneWorkout? in
                guard let first = recording.structuredRunningWorkout?.steps.first,
                      spotify.configuredRunningStepSong(at: 0) != nil ||
                      (effortSong != nil &&
                       ATHLTHSpotifyIntervalCuePolicy.isEffort(first.phase))
                else { return nil }
                return recording
            }

            // Do not declare Watch-facing phone recording active while
            // GPS consent is still pending. AppRoot observes actual starts.
            if phoneWorkout.active != nil {
                watchConnection.updateLocalWorkoutActivity(
                    isActive: true,
                    title: plannedRunningWorkout?.title ?? configuration.title
                )
            }

            if let recording = initialEffortWorkout {
                // A workout starting directly with a work interval must not
                // race playlist autoplay: the selected song is requested last.
                Task { @MainActor in
                    if configuration.spotifyAutoplay,
                       let playlist = configuration.spotifyPlaylist {
                        await spotify.startLinkedPlaylist(
                            playlist, settings: settings,
                            respectGlobalAutoplay: false
                        )
                    }
                    if let selected = spotify.configuredRunningStepSong(at: 0) {
                        await spotify.playWorkoutStepSong(
                            selected, workoutID: recording.id, stepIndex: 0
                        )
                    } else {
                        await spotify.playIntervalTrack(
                            workoutID: recording.id, stepIndex: 0,
                            effortIndex: 0,
                            targetDurationSeconds: recording.structuredRunningWorkout?
                                .steps.first?.durationSeconds,
                            intensityText: recording.structuredRunningWorkout?
                                .steps.first?.intensityText
                        )
                    }
                }
            } else {
                startQuickSpotifyIfNeeded(
                    playlist: configuration.spotifyPlaylist,
                    autoplay: configuration.spotifyAutoplay,
                    settings: settings,
                    spotify: spotify
                )
            }
            return
        }

        guard watchConnection.isReady else {
            throw NSError(
                domain: "ATHLTH.RunLaunch",
                code: 2,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        ATHLTHLocalization.choose(english: "Apple Watch is not ready to receive this run.", norwegian: "Apple Watch er ikke klar til å ta imot løpeturen.")
                ]
            )
        }

        // Keep route geometry on the existing file-transfer path. The Watch
        // keeps the prepared workout card disabled until a referenced route
        // has actually arrived, so START can never launch with missing route
        // data.
        if let selectedRoute {
            try watchConnection.sendRoute(
                selectedRoute
            )
        }

        let preparedGhostRace:
            WatchGhostRaceTransfer? = {
            guard let ghostRace,
                  configuration
                    .ghostTargetDurationSeconds != nil
            else {
                return nil
            }

            return GhostRaceStartService
                .preparedTransfer(
                    ghostRace: ghostRace,
                    audio:
                        resolvedGhostUpdates ??
                        .disabled
                )
        }()

        var watchRunningWorkout =
            structuredWorkout ??
            WatchRunningWorkoutTransfer(
                title: configuration.title,
                steps: [],
                routeAlerts:
                    configuration
                        .routeAlerts,
                autoPauseEnabled:
                    configuration
                        .autoPauseEnabled
            )

        // Use the athlete's entered HRmax where available. Otherwise the
        // same adult age-based fallback as Plan's zone editor applies.
        // This is a target reference, never a measured live pulse.
        let resolvedMaximumBPM = ATHLTHHeartRateZones.resolvedMaximumBPM(
            configured: session.onboardingProfile?.maximumHeartRateBPM,
            dateOfBirth: session.onboardingProfile?.dateOfBirth
        )
        watchRunningWorkout.heartRateZoneMaximumBPM = resolvedMaximumBPM

        if configuration.environment == .treadmill {
            watchRunningWorkout.initialBeltSpeedKilometersPerHour =
                configuration.treadmillInitialSpeedKilometersPerHour
            watchRunningWorkout.quickBeltSpeedsKilometersPerHour =
                configuration.treadmillQuickSpeedPresets
        }

        watchRunningWorkout
            .treadmillInclinePercent =
                configuration.environment ==
                    .treadmill
                    ? min(
                        max(
                            configuration
                                .treadmillInclinePercent ??
                            0,
                            0
                        ),
                        20
                    )
                    : nil

        // Preserve explicit output choices. Ordinary runs may use the
        // iPhone's connected headphones, but only with an acknowledged
        // voice lease. Ghost retains its single Watch-owned voice.
        var watchAudioCoach = resolvedAudioCoach
        watchAudioCoach.outputPreference = preparedGhostRace != nil
            ? .appleWatch : (resolvedAudioCoach.outputPreference ?? .automatic)
        watchAudioCoach.preferIPhoneAudioWhenReachable =
            watchAudioCoach.outputPreference != .appleWatch
        watchAudioCoach.useAcknowledgedVoiceLease = true
        if watchAudioCoach.enabled && watchAudioCoach.shouldPreferIPhoneAudioWhenReachable {
            workoutMirroring?.prepareIPhoneAudioCoach(watchAudioCoach)
        } else {
            workoutMirroring?.clearIPhoneAudioCoach()
        }

        let preparedSummary: String = {
            if let advanced = configuration.advancedWorkout {
                return advanced.durationMinutes.map { "\($0) min" } ??
                    ATHLTHLocalization.choose(
                        english: "Structured run", norwegian: "Strukturert løpeøkt"
                    )
            }
            if let workout =
                    configuration.workout {
                return workout.summary
            }
            if let planned = plannedRunningWorkout,
               let minutes = planned.durationMinutes,
               minutes > 0 {
                return "\(minutes) min"
            }
            if let planned = plannedRunningWorkout,
               let distance = planned.targetDistanceKilometers,
               distance > 0 {
                return String(format: "%.1f km", distance)
            }

            if let selectedRoute {
                return String(
                    format: "%.1f km",
                    selectedRoute
                        .distanceKilometers
                )
            }

            return ATHLTHLocalization.choose(
                english:
                    configuration.environment ==
                        .treadmill
                        ? "Treadmill · ready to start"
                        : "Outdoor · ready to start",
                norwegian:
                    configuration.environment ==
                        .treadmill
                        ? "Tredemølle · klar til start"
                        : "Utendørs · klar til start"
            )
        }()

        // Gear belongs to the next Watch workout. HealthKit, elapsed
        // time and distance recording remain completely idle here.
        gear.prepareNextWorkoutGear(
            configuration.gearIDs
        )
        ATHLTHPetStore.shared.prepareNextWorkoutPets(configuration.petIDs)
        if let catalog = ATHLTHPetStore.shared.makeWatchCatalog() {
            watchConnection.sendPetCatalog(catalog)
        }

        if configuration.watchCompetitionStart {
            var display = ATHLTHLiveWorkoutPreferencesStore.load()
            display.preferredRunPageRaw = "competition"
            watchConnection.sendLiveSurfaceConfiguration(display)
        } else {
            var display = ATHLTHLiveWorkoutPreferencesStore.load()
            display.preferredRunPageRaw = "metrics"
            watchConnection.sendLiveSurfaceConfiguration(display)
        }

        var preparedWatchWorkout = WatchPreparedWorkoutTransfer(
                id: UUID(),
                title: plannedRunningWorkout?.title ?? configuration.title,
                summary: preparedSummary,
                kind: .running,
                routeID:
                    selectedRoute?.id,
                runningWorkout:
                    watchRunningWorkout,
                audioCoach:
                    watchAudioCoach,
                ghostRace:
                    preparedGhostRace,
                indoor:
                    configuration.environment != .outdoor,
                // A relayed command represents a request to START now,
                // never a manual Watch card that can be left unstarted.
                startMode: relayRequestID == nil
                    ? configuration.watchStartMode : .immediate,
                updatedAt: Date()
            )
        preparedWatchWorkout.simplePresentation = configuration.simplePresentation ??
            !settings.resolvedAdvancedSetup(for: .running)
        preparedWatchWorkout.plannedPlanID = plannedPlanID
        preparedWatchWorkout.plannedSessionID = standaloneSessionID ?? plannedSessionID
        watchConnection.sendPreparedWorkout(preparedWatchWorkout)

        // For automatic start, launch the Watch workout via HealthKit.
        // The prepared payload carries the start mode and full route/coach
        // context; the Watch applies it before starting its session.
        // Manual mode retains the existing ready-to-start Watch card.
        if configuration.watchStartMode != .onWatch ||
           relayRequestID != nil {
            do {
                try await watchConnection.startWorkoutOnWatch(
                    .running,
                    indoor: configuration.environment != .outdoor,
                    relayRequestID: relayRequestID
                )
            } catch {
                workoutMirroring?.clearIPhoneAudioCoach()
                throw error
            }
        }

        // The HealthKit Watch request suspends this task. Do not continue
        // launch side effects if another local recording won in the meantime.
        try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
            phoneWorkout.activeSessionState
        )
        guard ATHLTHWorkoutRecordingArbiter.mayStartRunning(admissionID: launchID) else {
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }

        // Watch Spotify remains local to the Watch. Never start playback on
        // a previously selected Spotify Connect speaker from iPhone.
        startQuickSpotifyIfNeeded(
            playlist: configuration.spotifyPlaylist,
            autoplay: configuration.spotifyAutoplay,
            settings: settings,
            spotify: spotify,
            captureDevice: .appleWatch
        )
    }

    static func startWalkQuick(
        configuration: WalkQuickStartConfiguration,
        settings: AppSettingsStore,
        gear: ProfileGearStore,
        phoneWorkout: IPhoneWorkoutStore,
        watchConnection: AppleWatchConnectionStore,
        spotify: SpotifyPlaybackStore,
        workoutMirroring:
            WorkoutMirroringStore? = nil,
        plannedPlanID: UUID? = nil,
        plannedSessionID: UUID? = nil,
        session: AppSessionStore? = nil,
        standaloneSessionID: UUID? = nil,
        relayRequestID: UUID? = nil,
        verifiedSharedWorkout: PlannedSession? = nil
    ) async throws {
        let savedWalkingWorkout = try approvedEndurancePlan(
            planID: plannedPlanID,
            workoutID: plannedSessionID,
            standaloneSessionID: standaloneSessionID,
            session: session,
            expectedKind: .walking,
            device: configuration.captureDevice
        )
        if let verifiedSharedWorkout {
            guard let savedWalkingWorkout, savedWalkingWorkout.id == verifiedSharedWorkout.id,
                  relayRequestID != nil else { throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture }
        }
        let plannedWalkingWorkout = verifiedSharedWorkout ?? savedWalkingWorkout
        let walkingRecipe = plannedWalkingWorkout ?? configuration.advancedWorkout
        let walkEnvironment = RunEnvironment.forPlannedSession(walkingRecipe)
        if let walkingRecipe {
            try ATHLTHWorkoutCaptureAdmission.requireSupportedEnduranceCapture(
                for: walkingRecipe, expectedKind: .walking, device: configuration.captureDevice)
        }
        let launchID = try ATHLTHWorkoutRecordingArbiter.reserveLaunch()
        defer { ATHLTHWorkoutRecordingArbiter.releaseLaunch(launchID) }

        try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
            phoneWorkout.activeSessionState
        )
        guard ATHLTHWorkoutRecordingArbiter.mayStartRunning(admissionID: launchID) else {
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }
        if let owner = session?.profile.userID {
            ATHLTHMotionWorkoutDefault.activate(
                owner: owner,
                includeMotion: (plannedWalkingWorkout ?? configuration.advancedWorkout)?.includeMotion
            )
            watchConnection.updateWatchMotion(ownerID: owner)
        }
        if ATHLTHDeviceRole.isIPad {
            var envelope =
                WorkoutDeviceRelayEnvelope(
                    kind: .walk,
                    target:
                        WorkoutDeviceRelayTarget(
                            captureDevice:
                                configuration
                                    .captureDevice
                        ),
                    workoutPayload:
                        configuration
                            .trainTogetherInvitePayload,
                    watchAudioCoach:
                        settings.applyingFuelVoice(
                            to: configuration.audioCoach
                        ),
                    ghostTargetDurationSeconds:
                        nil,
                    ghostUpdates: nil,
                    spotifyPlaylist:
                        configuration
                            .spotifyPlaylist,
                    spotifyAutoplay:
                        configuration
                            .spotifyAutoplay,
                    gearIDs:
                        Array(
                            configuration.gearIDs
                        )
                )
            envelope.simplePresentation = configuration.simplePresentation ??
                !settings.resolvedAdvancedSetup(for: .walking)
            envelope.plannedPlanID = plannedPlanID
            envelope.plannedSessionID = plannedSessionID
            envelope.standaloneSessionID = standaloneSessionID
            if standaloneSessionID != nil { envelope.version = 2 }

            try await WorkoutDeviceRelayStore
                .shared
                .enqueue(envelope)
            return
        }

        try await watchConnection.requireNoActiveWatchWorkout(
            forNativeWatchLaunch: relayRequestID == nil && configuration.captureDevice == .appleWatch,
            retryTransientFailure: configuration.captureDevice == .appleWatch
        )
        try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
            phoneWorkout.activeSessionState
        )
        guard ATHLTHWorkoutRecordingArbiter.mayStartRunning(admissionID: launchID) else {
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }

        // A planned walk can carry its route independently of Quick Train.
        // A manually picked route always takes precedence over the plan.
        let selectedWalkingRoute: TrainingRoute? = walkEnvironment != .outdoor || configuration.suppressPlannedRoute
            ? nil
            : (configuration.route ?? walkingRecipe.flatMap { workout in
                session?.workoutRoutes.first { $0.id == workout.routeID }
            })
        let walkingRouteAlerts = configuration.routeAlerts ?? settings.routeAlertConfiguration
        var walkingAudioCoach = settings.applyingFuelVoice(
            to: configuration.audioCoach
        )
        walkingAudioCoach.routeDistanceMeters =
            selectedWalkingRoute.map { $0.distanceKilometers * 1_000 }

        if configuration.captureDevice == .iPhone {
            workoutMirroring?
                .clearIPhoneAudioCoach()
            gear.prepareNextWorkoutGear(
                configuration.gearIDs
            )
            ATHLTHPetStore.shared.prepareNextWorkoutPets(configuration.petIDs)
        if let catalog = ATHLTHPetStore.shared.makeWatchCatalog() {
            watchConnection.sendPetCatalog(catalog)
        }
            phoneWorkout.start(
                walking: true,
                route: selectedWalkingRoute,
                title: walkingRecipe?.title ?? selectedWalkingRoute?.title ??
                    ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur"),
                environment: walkEnvironment,
                treadmillInclinePercent: walkingRecipe?.resolvedWorkoutBlocks.first(where: { $0.kind == .run })?.treadmillInclinePercent,
                treadmillSpeedKilometersPerHour: walkEnvironment == .treadmill ? walkingRecipe?.resolvedWorkoutBlocks.first(where: { $0.kind == .run })?.targetPaceSecondsPerKilometer.flatMap { ATHLTHTreadmillSpeedPolicy.kilometersPerHour(forPace: $0) } : nil,
                audioCoach: walkingAudioCoach,
                structuredWorkout: walkingRecipe.map {
                    PlannedWorkoutWatchBuilder.runningTransfer(
                        from: $0,
                        routeAlerts: walkingRouteAlerts,
                        autoPauseEnabled: configuration.autoPauseEnabled
                    )
                },
                routeAlerts:
                    walkingRouteAlerts,
                autoPauseEnabled:
                    configuration.autoPauseEnabled,
                plannedPlanID: plannedPlanID,
                plannedSessionID: standaloneSessionID ?? plannedSessionID,
                relayRequestID: relayRequestID,
                admissionID: launchID,
                simplePresentation: configuration.simplePresentation ??
                    !settings.resolvedAdvancedSetup(for: .walking)
            )
            if let relayRequestID {
                guard let recording = phoneWorkout.active,
                      recording.relayRequestID == relayRequestID,
                      recording.end == nil else {
                    phoneWorkout.cancelPendingRelayedLaunch(
                        requestID: relayRequestID
                    )
                    throw NSError(
                        domain: "ATHLTH.DeviceRelay", code: 409,
                        userInfo: [NSLocalizedDescriptionKey:
                            ATHLTHLocalization.choose(english: "Remote iPhone walk has not started recording yet.", norwegian: "Gåturen har ikke startet på iPhone ennå.")]
                    )
                }
            }
            guard phoneWorkout.active != nil || phoneWorkout.hasPendingLaunch else {
                throw NSError(domain: "ATHLTH.PhoneLaunch", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: phoneWorkout.message ?? ATHLTHLocalization.choose(
                        english: "The iPhone could not start recording.", norwegian: "iPhone kunne ikke starte registreringen.")
                ])
            }

            if phoneWorkout.active != nil {
                watchConnection.updateLocalWorkoutActivity(
                    isActive: true,
                    title: ATHLTHLocalization.choose(
                        english: "Walk", norwegian: "Gåtur"
                    )
                )
            }
            startQuickSpotifyIfNeeded(
                playlist:
                    configuration.spotifyPlaylist,
                autoplay:
                    configuration.spotifyAutoplay,
                settings: settings,
                spotify: spotify
            )
            return
        }

        guard watchConnection.isReady else {
            throw NSError(
                domain: "ATHLTH.WalkLaunch",
                code: 2,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        ATHLTHLocalization.choose(english: "Apple Watch is not ready to start this walk.", norwegian: "Apple Watch er ikke klar til å starte gåturen.")
                ]
            )
        }

        var watchWorkout = walkingRecipe.map {
            PlannedWorkoutWatchBuilder.runningTransfer(
                from: $0,
                routeAlerts: walkingRouteAlerts,
                autoPauseEnabled: configuration.autoPauseEnabled
            )
        } ?? WatchRunningWorkoutTransfer(
            title: selectedWalkingRoute?.title ?? "",
            steps: [],
            routeAlerts: walkingRouteAlerts,
            autoPauseEnabled: configuration.autoPauseEnabled
        )
        if walkingRecipe != nil, plannedWalkingWorkout == nil, selectedWalkingRoute == nil,
           ATHLTHQuickRunTimelineAdapter.isFreeStep(watchWorkout.steps) {
            watchWorkout.steps[0].phase = "free"
            watchWorkout.sourceWorkoutID = nil
        }
        watchWorkout.heartRateZoneMaximumBPM =
            ATHLTHHeartRateZones.resolvedMaximumBPM(
                configured: session?.onboardingProfile?.maximumHeartRateBPM,
                dateOfBirth: session?.onboardingProfile?.dateOfBirth
            )

        if let selectedWalkingRoute {
            // The Watch must receive route geometry before selecting its ID.
            // Otherwise its navigation screen may refer to a missing route.
            try watchConnection.sendRoute(selectedWalkingRoute)
        }
        watchConnection
            .sendWorkoutRouteSelection(selectedWalkingRoute?.id)

        var watchAudioCoach = walkingAudioCoach

        // Capture remains Watch-owned; voice may use iPhone headphones
        // after a session-bound acknowledgement, never reachability alone.
        watchAudioCoach.outputPreference = walkingAudioCoach.outputPreference ?? .automatic
        watchAudioCoach.preferIPhoneAudioWhenReachable =
            watchAudioCoach.outputPreference != .appleWatch
        watchAudioCoach.useAcknowledgedVoiceLease = true
        if watchAudioCoach.enabled && watchAudioCoach.shouldPreferIPhoneAudioWhenReachable {
            workoutMirroring?.prepareIPhoneAudioCoach(watchAudioCoach)
        } else {
            workoutMirroring?.clearIPhoneAudioCoach()
        }

        watchConnection
            .sendAudioCoachConfiguration(
                watchAudioCoach
            )
        watchConnection
            .sendRunningWorkout(
                watchWorkout
            )

        // Walking used to skip the prepared HealthKit handshake, dropping
        // its planned calendar identity on Watch. Use the same single-session
        // handoff as running, without creating a second activity.
        var preparedWalking = WatchPreparedWorkoutTransfer(
            id: UUID(),
            title: walkingRecipe?.title ?? selectedWalkingRoute?.title ??
                ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur"),
            // PlannedSession has a title, but no summary property.
            // Reuse the original card title without inventing another recipe.
            summary: walkingRecipe?.title ?? selectedWalkingRoute?.title ??
                ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur"),
            kind: .walking,
            routeID: selectedWalkingRoute?.id,
            runningWorkout: watchWorkout,
            audioCoach: watchAudioCoach,
            indoor: walkEnvironment != .outdoor,
            startMode: .immediate,
            updatedAt: Date()
        )
        preparedWalking.simplePresentation = configuration.simplePresentation ??
            !settings.resolvedAdvancedSetup(for: .walking)
        preparedWalking.plannedPlanID = plannedPlanID
        preparedWalking.plannedSessionID = standaloneSessionID ?? plannedSessionID
        watchConnection.sendPreparedWorkout(preparedWalking)

        do {
            try await watchConnection
                .startWorkoutOnWatch(
                    .walking, relayRequestID: relayRequestID
                )
        } catch {
            workoutMirroring?
                .clearIPhoneAudioCoach()
            throw error
        }

        // The HealthKit Watch request suspends this task. Do not continue
        // launch side effects if another local recording won in the meantime.
        try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
            phoneWorkout.activeSessionState
        )
        guard ATHLTHWorkoutRecordingArbiter.mayStartRunning(admissionID: launchID) else {
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }

        gear.prepareNextWorkoutGear(
            configuration.gearIDs
        )
        ATHLTHPetStore.shared.prepareNextWorkoutPets(configuration.petIDs)
        if let catalog = ATHLTHPetStore.shared.makeWatchCatalog() {
            watchConnection.sendPetCatalog(catalog)
        }
        startQuickSpotifyIfNeeded(
            playlist: configuration.spotifyPlaylist,
            autoplay: configuration.spotifyAutoplay,
            settings: settings,
            spotify: spotify,
            captureDevice: .appleWatch
        )

        watchConnection
            .sendAudioCoachConfiguration(
                watchAudioCoach
            )
        watchConnection
            .sendRunningWorkout(
                watchWorkout
            )
    }

    static func startStrength(
        workout: PlannedSession,
        captureDevice: WorkoutCaptureDevice,
        trackingMode: StrengthTrackingMode,
        selectedFriends: [SocialProfileCard],
        participationMode:
            SocialWorkoutParticipationMode =
                .physical,
        audioCoach: WatchAudioCoachConfiguration,
        advancedConfiguration:
            StrengthAdvancedConfiguration,
        session: AppSessionStore,
        settings: AppSettingsStore,
        social: SocialStore,
        strengthWorkout: StrengthWorkoutStore,
        watchConnection: AppleWatchConnectionStore,
        spotify: SpotifyPlaybackStore,
        relayRequestID: UUID? = nil,
        joinedLobbySessionID: UUID? = nil
    ) async throws -> Bool {
        // The universal planner now recognizes more activities than this
        // strength capture owner implements. Reject unsupported recipes
        // *before* HealthKit, iPad relay or social invitations; no fake
        // strength workout may stand in for cycling/yoga/meditation.
        try ATHLTHWorkoutCaptureAdmission.requireSupportedStrengthCapture(
            for: workout
        )
        let launchID = try ATHLTHWorkoutRecordingArbiter.reserveLaunch()
        defer { ATHLTHWorkoutRecordingArbiter.releaseLaunch(launchID) }

        // Validate EVERY mixed start—including iPad relay—before
        // invitations, HealthKit or any authoritative recording side effect.
        let hybridParts: [PlannedSession]?
        if ATHLTHHybridWorkoutLaunchPlan.isCandidate(workout) {
            guard let approved = ATHLTHHybridWorkoutLaunchPlan.parts(
                for: workout,
                allowOutdoorGPS: captureDevice == .appleWatch
            ) else {
                throw NSError(
                    domain: "ATHLTH.HybridLaunch", code: 2,
                    userInfo: [NSLocalizedDescriptionKey:
                        ATHLTHLocalization.choose(english: "This mixed session requires timed treadmill and strength, or Watch-owned outdoor running with a measured distance/time goal.", norwegian: "Den blandede økten krever tredemølle på tid og styrke, eller løping ute med klokke og et mål for distanse eller tid.")]
                )
            }
            hybridParts = approved
        } else {
            hybridParts = nil
        }

        // Fail before launching HealthKit on Watch. A start command must
        // never replace an active/recovered strength checkpoint.
        try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
            strengthWorkout.activeSessionState
        )
        guard ATHLTHWorkoutRecordingArbiter.mayStartStrength(admissionID: launchID) else {
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }
        try await watchConnection.requireNoActiveWatchWorkout(
            forNativeWatchLaunch: relayRequestID == nil && captureDevice == .appleWatch,
            retryTransientFailure: captureDevice == .appleWatch
        )
        try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
            strengthWorkout.activeSessionState
        )
        guard ATHLTHWorkoutRecordingArbiter.mayStartStrength(admissionID: launchID) else {
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }
        ATHLTHMotionWorkoutDefault.activate(owner: session.profile.userID, includeMotion: workout.includeMotion)
        watchConnection.updateWatchMotion(ownerID: session.profile.userID)

        // Carry the same resolved strength events into the phone-owned
        // recording path. Watch-owned workouts keep their existing transfer.
        // The coach chosen for this launch also drives iPhone speech, so a
        // saved strength setup can never silence or replace it.
        var advancedConfiguration = advancedConfiguration
        advancedConfiguration.audioCoach = .fromSharedCoach(audioCoach)

        // Basic tracking can still opt into voice guidance. Keep the
        // selected coach in all workout and invitation payloads without
        // enabling advanced tracking metrics or Spotify by accident.
        let includeCoachConfiguration =
            trackingMode == .advanced ||
            advancedConfiguration.audioCoach.enabled

        var inviteAdvancedConfiguration =
            advancedConfiguration
        inviteAdvancedConfiguration.spotifyPlaylist = nil
        inviteAdvancedConfiguration.spotifyAutoplay = false

        if let joinedLobbySessionID {
            guard selectedFriends.isEmpty, relayRequestID != nil,
                  social.currentJoinedWorkoutSessionID == joinedLobbySessionID else {
                throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture
            }
        } else if selectedFriends.isEmpty {
            // An unstarted social invitation must never claim this solo workout.
            social.prepareForAnotherWorkout()
        } else {
            guard await social.beginWorkoutWithFriends(
                title: workout.title,
                kind: .strength,
                friends: selectedFriends,
                creatorName:
                    session.profile.displayName,
                creatorUsername:
                    session.profile.username,
                invitePayload:
                    SocialWorkoutInvitePayload(
                        workout: workout,
                        strengthTrackingMode:
                            trackingMode,
                        strengthAdvancedConfiguration:
                            includeCoachConfiguration
                                ? inviteAdvancedConfiguration
                                : nil,
                        participationMode:
                            participationMode,
                        maxParticipants:
                            min(
                                max(
                                    selectedFriends
                                        .count + 1,
                                    2
                                ),
                                6
                            )
                    ),
                creatorCaptureDevice: captureDevice
            ) else {
                return false
            }
        }

        // The invitation awaited a network response: repeat the
        // cross-activity admission check before any remote/Watch launch.
        do {
            try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
                strengthWorkout.activeSessionState
            )
            guard ATHLTHWorkoutRecordingArbiter.mayStartStrength(admissionID: launchID) else {
                throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
            }
        } catch {
            await social.markCurrentJoinedWorkoutLaunchFailed()
            throw error
        }

        if ATHLTHDeviceRole.isIPad {
            let relayPayload =
                SocialWorkoutInvitePayload(
                    workout: workout,
                    strengthTrackingMode:
                        trackingMode,
                    strengthAdvancedConfiguration:
                        includeCoachConfiguration
                            ? advancedConfiguration
                            : nil
                )

            let envelope =
                WorkoutDeviceRelayEnvelope(
                    kind: .strength,
                    target:
                        WorkoutDeviceRelayTarget(
                            captureDevice:
                                captureDevice
                        ),
                    workoutPayload:
                        relayPayload,
                    watchAudioCoach:
                        audioCoach,
                    ghostTargetDurationSeconds:
                        nil,
                    ghostUpdates: nil,
                    spotifyPlaylist:
                        trackingMode == .advanced
                            ? advancedConfiguration
                                .spotifyPlaylist
                            : resolvedSpotifyPlaylist(
                                workout: workout,
                                session: session
                            ),
                    spotifyAutoplay:
                        trackingMode == .advanced
                            ? advancedConfiguration
                                .spotifyAutoplay
                            : (
                                resolvedSpotifyPlaylist(
                                    workout: workout,
                                    session: session
                                ) != nil
                            ),
                    gearIDs:
                        workout.gearIDs ?? []
                )

            do {
                try await WorkoutDeviceRelayStore.shared.enqueue(envelope)
            } catch {
                await social.markCurrentJoinedWorkoutLaunchFailed()
                throw error
            }

            // A relayed workout must not open a second local strength session
            // on iPad. The iPhone becomes the authoritative workout device.
            return false
        }

        let watchSessionID: UUID?

        if captureDevice == .appleWatch {
            do {
                // Deliver coach settings before HealthKit launches the Watch
                // app so the first spoken cue cannot race the configuration.
                watchConnection
                    .sendAudioCoachConfiguration(
                        audioCoach
                    )

                let outdoorHybrid = hybridParts != nil &&
                    ATHLTHHybridWorkoutLaunchPlan.isOutdoorTimedHybrid(workout)
                try await watchConnection.startWorkoutOnWatch(
                    .strength,
                    indoor: !outdoorHybrid,
                    outdoorHybrid: outdoorHybrid,
                    relayRequestID: relayRequestID
                )
                watchSessionID = UUID()
            } catch {
                await social
                    .markCurrentJoinedWorkoutLaunchFailed()
                throw error
            }
        } else {
            watchSessionID = nil
        }

        // The Watch launch above suspends this task. Recheck the actual
        // checkpoint after resuming: another start or restore may have won.
        // Do not overwrite it or report a successful strength launch.
        do {
            try ATHLTHWorkoutSessionFoundation.requireNoActiveRecording(
                strengthWorkout.activeSessionState
            )
            guard ATHLTHWorkoutRecordingArbiter.mayStartStrength(admissionID: launchID) else {
                throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
            }
        } catch {
            await social.markCurrentJoinedWorkoutLaunchFailed()
            throw error
        }

        if let hybridParts {
            guard strengthWorkout.startPlannedHybrid(
                session: workout,
                validatedParts: hybridParts,
                watchSessionID: watchSessionID,
                trackingMode: trackingMode,
                captureDevice: captureDevice,
                advancedConfiguration:
                    includeCoachConfiguration ? advancedConfiguration : nil,
                relayRequestID: relayRequestID,
                admissionID: launchID
            ) else {
                await social.markCurrentJoinedWorkoutLaunchFailed()
                throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
            }
        } else {
            strengthWorkout.start(
                session: workout,
                watchSessionID: watchSessionID,
                trackingMode: trackingMode,
                captureDevice: captureDevice,
                advancedConfiguration:
                    includeCoachConfiguration ? advancedConfiguration : nil,
                relayRequestID: relayRequestID,
                admissionID: launchID
            )
        }

        // The store can reject a launch during account restoration. Never
        // announce an active workout or send a Watch snapshot in that case.
        guard let started = strengthWorkout.activeWorkout,
              started.plannedSessionID == workout.id,
              started.endedAt == nil,
              started.captureDevice == captureDevice,
              started.relayRequestID == relayRequestID else {
            await social.markCurrentJoinedWorkoutLaunchFailed()
            throw ATHLTHWorkoutSessionLaunchError.alreadyRecording
        }

        // Only record scheduled progress after the authoritative store
        // confirms an actual new strength session was accepted.
        session.beginTrainingStatus(for: workout)

        if captureDevice == .iPhone {
            watchConnection
                .updateLocalWorkoutActivity(
                    isActive: true,
                    title: workout.title
                )
        }

        if captureDevice == .appleWatch {
            // The iPhone strength log is authoritative for exercise/set state.
            // Push it immediately instead of waiting for a SwiftUI observer so
            // Watch launch and iPhone view construction cannot race each other.
            if let snapshot =
                    strengthWorkout.watchSnapshot {
                watchConnection
                    .sendStrengthSnapshot(
                        snapshot
                    )
            }

            // Launch can briefly change reachability; re-send the small coach
            // payload after local strength state exists.
            watchConnection
                .sendAudioCoachConfiguration(
                    audioCoach
                )
        }

        if captureDevice == .iPhone && trackingMode == .advanced {
            if advancedConfiguration
                .spotifyAutoplay,
               let playlist =
                    advancedConfiguration
                        .spotifyPlaylist {
                Task { @MainActor in
                    await spotify.startLinkedPlaylist(
                        playlist,
                        settings: settings,
                        respectGlobalAutoplay: false
                    )
                }
            }
        } else if captureDevice == .iPhone {
            startLinkedSpotifyIfNeeded(
                workout: workout,
                session: session,
                settings: settings,
                spotify: spotify
            )
        }

        _ = await social
            .confirmCurrentJoinedWorkoutStarted()

        return true
    }
}
