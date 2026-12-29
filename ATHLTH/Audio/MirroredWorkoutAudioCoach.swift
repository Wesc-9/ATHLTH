import AVFoundation

/// Avoid repeating identical spoken content when default and custom
/// audio channels happen to issue a cue at the same moment.
struct ATHLTHCoachCueRepeatPolicy {
    private var accepted: [String: Date] = [:]
    static let window: TimeInterval = 12
    mutating func reset() { accepted.removeAll() }
    /// Deciding to request TTS is not proof that anything was heard.
    /// Check repetition without consuming the cue; commit only on playback.
    func canAccept(_ text: String, at now: Date = Date()) -> Bool {
        let key = Self.normalized(text)
        guard !key.isEmpty else { return false }
        guard let lastSpoken = accepted[key] else { return true }
        return now.timeIntervalSince(lastSpoken) >= Self.window
    }
    mutating func didSpeak(_ text: String, at now: Date = Date()) {
        let key = Self.normalized(text)
        guard !key.isEmpty else { return }
        accepted = accepted.filter {
            now.timeIntervalSince($0.value) < Self.window
        }
        accepted[key] = now
    }
    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive],
                     locale: Locale(identifier: "nb_NO"))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .punctuationCharacters)
    }
}

import Foundation

@MainActor
final class MirroredWorkoutAudioCoach:
    NSObject,
    AVSpeechSynthesizerDelegate
{
    private let synthesizer =
        AVSpeechSynthesizer()
    private var activeLocalUtteranceID: ObjectIdentifier?
    private let audioOwner = "mirror-\(UUID().uuidString)"

    private var configuration:
        WatchAudioCoachConfiguration =
            .disabled
    private var guidanceGate =
        ATHLTHGuidancePriorityGate()
    private var eventLedger = ATHLTHCoachEventLedger()
    private var cueQueue = ATHLTHCoachCueQueue()
    private var heldCueTask: Task<Void, Never>?
    private var recentCueText = ATHLTHCoachCueRepeatPolicy()
    private var receivedStrengthCueIDs = Set<UUID>()
    private var localSpeechWatchdog: Task<Void, Never>?
    private var coachReplayMemory = ATHLTHCoachReplayMemory()
    var onLastSpokenCoachMessage: ((String?) -> Void)?

    var canReplayLastCoachMessage: Bool {
        configuration.enabled &&
        !finished &&
        coachReplayMemory.replayableText() != nil
    }

    func replayLastCoachMessage() {
        guard canReplayLastCoachMessage,
              let text = coachReplayMemory.replayableText()
        else { return }
        speak(text, priority: .structuredStep, rememberForReplay: false)
    }

    var onSpokenEventAttempt: ((ATHLTHCoachEvent, Date) -> Void)?
    private var workoutStartedAt: Date?
    private var pendingLocalSpokenEvent: (
        utterance: AVSpeechUtterance, event: ATHLTHCoachEvent
    )?
    private var playbackGeneration = UUID()
    private var pendingLocalReplay: (
        utterance: AVSpeechUtterance,
        rawText: String,
        spokenText: String,
        priority: ATHLTHGuidancePriority,
        remember: Bool,
        generation: UUID
    )?

    private var nextDistanceMeters:
        Double?
    private var nextTimeSeconds:
        TimeInterval?
    private var nextFuelSeconds: TimeInterval?
    private var customAudioCoachLastSlots: [UUID: Int] = [:]
    private var smartCoachState = ATHLTHAudioCoachSmartState()
    private var adaptiveCoachState = ATHLTHCoachAdaptiveMotivation()
    private var measuredZoneCandidate: Int?
    private var measuredZoneFirstSeenAt: TimeInterval?
    private var lastMeasuredZoneAnnouncementAt: TimeInterval = -.infinity
    private var lastState:
        WatchWorkoutMirrorState?
    private var lastStepIndex: Int?
    private var lastStepPhase: String?
    private var priorityCountdownUntil: Date?
    private var priorityCountdownKey: String?
    private var lastScopedCountdownRule: ATHLTHCoachBoundaryCountdownRule?
    private var lastScopedCountdownStepIndex: Int?
    private var currentRunningStepIndex: Int?
    private var lastIntervalProgressKey: String?
    private var lastIntervalWarningKey: String?
    private var announcedStart = false
    private var announcedPhoneConnection = false
    private var finished = false
    private let motionQuestions = ATHLTHRunQuestionRunner()
    private var latestSnapshot: WatchWorkoutLiveSnapshot?
    /// The athlete asked for quiet with a nod. Lasts for this workout.
    private var quietForWorkout = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isEnabled: Bool {
        configuration.enabled
    }

    func prepare(
        _ configuration:
            WatchAudioCoachConfiguration
    ) {
        suspendForWatchFallback()
        ATHLTHCompletionRecapSpeaker.shared.stop()
        let configuration = configuration.deliveryConfiguration
        self.configuration =
            configuration
        guidanceGate.reset()
        eventLedger.reset()
        cueQueue.reset()
        recentCueText.reset()
        receivedStrengthCueIDs.removeAll()
        coachReplayMemory.reset()
        onLastSpokenCoachMessage?(nil)
        lastState = nil
        lastStepIndex = nil
        lastStepPhase = nil
        priorityCountdownUntil = nil
        priorityCountdownKey = nil
        lastScopedCountdownRule = nil
        lastScopedCountdownStepIndex = nil
        lastIntervalProgressKey = nil
        lastIntervalWarningKey = nil
        announcedStart = false
        announcedPhoneConnection = false
        finished = false
        motionQuestions.stop()
        latestSnapshot = nil
        quietForWorkout = false
        workoutStartedAt = nil
        pendingLocalSpokenEvent = nil
        pendingLocalReplay = nil
        playbackGeneration = UUID()
        smartCoachState.reset()
        adaptiveCoachState.reset()
        measuredZoneCandidate = nil
        measuredZoneFirstSeenAt = nil
        lastMeasuredZoneAnnouncementAt = -.infinity
        customAudioCoachLastSlots = ATHLTHAudioCoachRuleDelivery.initialSlots(
            rules: configuration.activeCustomRules,
            distanceMeters: 0,
            elapsedSeconds: 0
        )
        nextFuelSeconds = ATHLTHFuelVoicePrompt.nextDue(
            after: 0,
            config: configuration
        )

        if let interval =
                configuration
                    .distanceIntervalMeters,
           interval > 0 {
            nextDistanceMeters =
                interval
        } else {
            nextDistanceMeters =
                nil
        }

        if let interval =
                configuration
                    .timeIntervalSeconds,
           interval > 0 {
            nextTimeSeconds =
                interval
        } else {
            nextTimeSeconds =
                nil
        }

        if !configuration.enabled {
            stop()
        }
    }

    func handle(
        _ snapshot:
            WatchWorkoutLiveSnapshot
    ) {
        guard configuration.enabled,
              !finished
        else {
            return
        }

        // Stop in-flight remote synthesis as well as queued speech. Do this
        // only on a transition, so a repeated snapshot cannot cut off the
        // pause announcement or generate a second start.
        if snapshot.state != lastState,
           snapshot.state == .paused || (snapshot.state == .running && lastState == .paused) ||
           snapshot.state == .ending || snapshot.state == .completed || snapshot.state == .failed {
            suspendForWatchFallback()
            priorityCountdownUntil = nil
            priorityCountdownKey = nil
            currentRunningStepIndex = nil
        }

        // Strength cues are authored on Watch. Never synthesize a second
        // set/rest plan from snapshots on iPhone.
        if snapshot.kind == .strength {
            workoutStartedAt = snapshot.startedAt
            lastState = snapshot.state
            if snapshot.state == .completed ||
                snapshot.state == .failed ||
                snapshot.state == .ending {
                finished = true
                cueQueue.reset()
            }
            return
        }

        let previousState = lastState
        lastState = snapshot.state
        workoutStartedAt = snapshot.startedAt
        if snapshot.state == .running,
           !announcedStart {
            announcedStart = true

            if configuration
                .shouldAnnounceWorkoutStart {
                speak(
                    phrase(
                        english:
                            "Audio Coach ready. Workout started.",
                        norwegian:
                            "Audio Coach er klar. Økten er startet."
                    ),
                    priority:
                        .structuredStep
                )
            }
        }

        if configuration
            .shouldAnnouncePauseResume {
            if previousState == .running,
               snapshot.state == .paused {
                speak(
                    phrase(
                        english:
                            "Workout paused.",
                        norwegian:
                            "Økten er satt på pause."
                    ),
                    priority:
                        .structuredStep
                )
            } else if previousState == .paused,
                      snapshot.state == .running {
                speak(
                    phrase(
                        english:
                            "Workout resumed.",
                        norwegian:
                            "Økten fortsetter."
                    ),
                    priority:
                        .structuredStep
                )
            }
        }

        let runningSteps = ATHLTHAudioCoachSportPolicy.supportsRunningSteps(
            snapshot.kind.rawValue
        )
        currentRunningStepIndex = snapshot.state == .running && runningSteps &&
            snapshot.runningAwaitingMainStart != true ? snapshot.runningStepIndex : nil
        if snapshot.state == .running,
           ATHLTHCoachSensorFreshness.isFresh(
               sampledAt: snapshot.capturedAt,
               maximumAge: ATHLTHCoachSensorFreshness.maximumSnapshotAge
           ) {
            if runningSteps {
                if let report = snapshot.runningCoachReport,
                   !(lastScopedCountdownRule?.after == .numbersOnly &&
                     lastScopedCountdownStepIndex == report.stepIndex),
                   report.event.isFresh() {
                    speak(
                        report.text(norwegian: phrase(english: "en", norwegian: "no") == "no"),
                        priority: .structuredStep, event: report.event
                    )
                }
                announceCriticalCountdownIfDue(snapshot)
                announceStepIfNeeded(snapshot)
                announceIntervalProgressIfDue(snapshot)
            }
            announceFuelIfNeeded(snapshot)
            let customDue = announceCustomAudioCoachRules(snapshot)
            announceMeasuredZoneIfNeeded(snapshot)
            announceRoutineIfNeeded(snapshot, customDue: customDue)
            announceSmartCoachIfNeeded(snapshot)
            latestSnapshot = snapshot
            if runningSteps { evaluateMotionQuestions(snapshot) }
        }

        if snapshot.state == .completed {
            finished = true
            // Updated Watch owns its own final recap after checking saved
            // HealthKit running history. Never speak a second, competing
            // finish from iPhone when the Watch supports voice ownership.
            if snapshot.supportsAudioCoachVoiceLease == true {
                cueQueue.reset()
                return
            }
            if configuration.shouldAnnounceWorkoutComplete {
                let highlights = ATHLTHWorkoutCompletionSpokenSummary.make(
                    elapsedSeconds: snapshot.confirmedActiveDuration,
                    distanceMeters: snapshot.distanceMeters,
                    averageHeartRateBPM: snapshot.averageHeartRate,
                    activity: snapshot.kind.rawValue
                )
                // Deliver the finished recap locally before releasing the audio session.
                speakFinishedWorkoutRecap(
                    phrase(
                        english: highlights.english,
                        norwegian: highlights.norwegian
                    )
                )
            }
        } else if snapshot.state == .failed {
            finished = true
        }
    }

    /// AirPods connected to the iPhone answer for a workout on the Watch too.
    private func evaluateMotionQuestions(_ snapshot: WatchWorkoutLiveSnapshot) {
        guard let owner = snapshot.accountOwnerID, let startedAt = snapshot.startedAt, !quietForWorkout else { return }
        motionQuestions.update(
            workoutID: "watch:\(owner.uuidString):\(startedAt.timeIntervalSince1970)", owner: owner,
            workoutQuestions: configuration.coachQuestions,
            progress: .init(distanceMeters: snapshot.distanceMeters, elapsedSeconds: snapshot.elapsedTime,
                            fraction: snapshot.routeProgressPercent.map { $0 / 100 } ?? snapshot.runningOverallProgress),
            host: .init(
                isQuiet: { [weak self] in
                    guard let self else { return false }
                    return !self.synthesizer.isSpeaking && self.localSpeechWatchdog == nil &&
                        (self.priorityCountdownUntil.map { Date() >= $0 } ?? true)
                },
                mayAsk: { [weak self] in
                    guard let self, let latest = self.latestSnapshot else { return false }
                    return self.configuration.enabled && !self.finished && !self.quietForWorkout &&
                        self.lastState == .running && latest.startedAt == startedAt &&
                        Date().timeIntervalSince(latest.capturedAt) < 20
                },
                say: { [weak self] english, norwegian in
                    guard let self else { return }
                    self.speak(self.phrase(english: english, norwegian: norwegian),
                               priority: .structuredStep, rememberForReplay: false)
                },
                readStatus: { [weak self] in
                    guard let self, let latest = self.latestSnapshot else { return }
                    let status = self.routinePhrase(latest, excluding: [])
                    self.speak(status.isEmpty ? self.phrase(english: "The workout is running.",
                                                            norwegian: "Økten er i gang.") : status,
                               priority: .structuredStep, rememberForReplay: false)
                },
                beQuiet: { [weak self] in
                    self?.quietForWorkout = true
                    self?.cueQueue.reset()
                }
            )
        )
    }

    /// Play a bounded, Watch-authored strength cue without starting another
    /// timer, exercise controller or HealthKit workout on iPhone.
    func handleMirroredStrengthCue(
        _ cue: ATHLTHStrengthMirroredCoachCue,
        verifiedWorkoutStart: Date
    ) {
        guard configuration.enabled, !finished, lastState != .paused,
              cue.isValid(for: verifiedWorkoutStart),
              !receivedStrengthCueIDs.contains(cue.id)
        else { return }
        if receivedStrengthCueIDs.count >= 256 {
            receivedStrengthCueIDs.removeAll()
        }
        receivedStrengthCueIDs.insert(cue.id)
        workoutStartedAt = verifiedWorkoutStart
        if cue.onlyNow == true {
            // Never held: a passed place is wrong a moment later.
            guard !synthesizer.isSpeaking, guidanceGate.allowsRoutine(isSpeaking: false),
                  priorityCountdownUntil.map({ Date() >= $0 }) ?? true else { return }
        }
        let event = ATHLTHCoachEvent(
            kind: .strengthSet,
            key: cue.id.uuidString,
            priority: cue.priority,
            createdAt: cue.sentAt,
            validFor: 7
        )
        speak(cue.text, priority: cue.priority, event: event)
    }

    /// A new acknowledged lease must not replay an old start, step or
    /// milestone when iPhone takes over speech mid-workout.
    func synchronizeOnHandoff(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) {
        lastState = snapshot.state
        workoutStartedAt = snapshot.startedAt
        announcedStart =
            snapshot.state != .preparing
        lastStepIndex = ATHLTHAudioCoachSportPolicy.supportsRunningSteps(
            snapshot.kind.rawValue
        ) ? snapshot.runningStepIndex : nil
        measuredZoneCandidate = nil
        measuredZoneFirstSeenAt = nil
        lastMeasuredZoneAnnouncementAt = snapshot.elapsedTime

        if let interval = configuration.distanceIntervalMeters,
           interval > 0 {
            nextDistanceMeters =
                (floor(snapshot.distanceMeters / interval) + 1) * interval
        }
        if let interval = configuration.timeIntervalSeconds,
           interval > 0 {
            nextTimeSeconds =
                (floor(snapshot.elapsedTime / interval) + 1) * interval
        }
        customAudioCoachLastSlots = ATHLTHAudioCoachRuleDelivery.initialSlots(
            rules: configuration.activeCustomRules,
            distanceMeters: snapshot.distanceMeters,
            elapsedSeconds: snapshot.elapsedTime
        )
        nextFuelSeconds = ATHLTHFuelVoicePrompt.nextDue(
            after: snapshot.elapsedTime,
            config: configuration
        )
    }

    /// Confirm the first actual phone audio handoff, rather than marking
    /// the start announcement as delivered without speaking. Do not replay
    /// the Watch's workout-start event or announce on each lease renewal.
    func announcePhoneConnectionIfNeeded(_ snapshot: WatchWorkoutLiveSnapshot) {
        guard configuration.enabled, configuration.shouldAnnounceWorkoutStart,
              !announcedPhoneConnection, snapshot.state == .running,
              snapshot.kind == .running || snapshot.kind == .walking,
              snapshot.elapsedTime <= 60, !finished else { return }
        announcedPhoneConnection = true
        speak(phrase(english: "Audio Coach connected on iPhone.",
                     norwegian: "Audio Coach er tilkoblet iPhone."),
              priority: .structuredStep)
    }

    /// A Watch-originated attempt is not re-announced after a subsequent
    /// speech handoff to iPhone. Only the mirror store validates the receipt
    /// against its active workout before calling this method.
    func recordWatchSpokenEvent(
        _ receipt: ATHLTHCoachDeliveryReceipt,
        verifiedWorkoutStart: Date
    ) {
        guard receipt.isValid(for: verifiedWorkoutStart),
              workoutStartedAt.map({
                  abs($0.timeIntervalSince(verifiedWorkoutStart)) <= 1
              }) ?? true
        else { return }

        // The receipt can precede the very first snapshot handled by this
        // coach. Bind it to the independently verified active session so a
        // handoff cannot replay an already-spoken step.
        workoutStartedAt = verifiedWorkoutStart
        eventLedger.noteCompanionDelivery(id: receipt.deliveryID)
    }

    /// Stop audio immediately on expired ownership without discarding
    /// workout progress or queued configuration.
    func suspendForWatchFallback() {
        // Revocation of the phone voice lease must invalidate callbacks from
        // already queued local speech, not merely stop the audio player.
        playbackGeneration = UUID()
        activeLocalUtteranceID = nil
        pendingLocalReplay = nil
        pendingLocalSpokenEvent = nil
        localSpeechWatchdog?.cancel()
        localSpeechWatchdog = nil

        synthesizer.stopSpeaking(at: .immediate)
        ATHLTHSpokenAudioSession.deactivate(owner: audioOwner)
        guidanceGate.reset()
        cueQueue.reset()
    }

    func stop() {
        activeLocalUtteranceID = nil
        localSpeechWatchdog?.cancel()
        localSpeechWatchdog = nil

        synthesizer.stopSpeaking(
            at: .immediate
        )
        ATHLTHSpokenAudioSession
            .deactivate(owner: audioOwner)
        guidanceGate.reset()
        eventLedger.reset()
        cueQueue.reset()
        recentCueText.reset()
        receivedStrengthCueIDs.removeAll()
        coachReplayMemory.reset()
        onLastSpokenCoachMessage?(nil)
        motionQuestions.stop()
        latestSnapshot = nil
        quietForWorkout = false
        configuration = .disabled
        nextDistanceMeters = nil
        nextTimeSeconds = nil
        nextFuelSeconds = nil
        customAudioCoachLastSlots = [:]
        smartCoachState.reset()
        adaptiveCoachState.reset()
        lastState = nil
        lastStepIndex = nil
        announcedStart = false
        announcedPhoneConnection = false
        finished = false
        workoutStartedAt = nil
        pendingLocalSpokenEvent = nil
        pendingLocalReplay = nil
        playbackGeneration = UUID()
    }

    /// Watch sends the exact step clock and timestamp. Subtract transport age
    /// and drop late snapshots; never voice an old number after the deadline.
    /// A mirrored snapshot carries actual countdown time, group identity and
    /// adjacent phases. Late snapshots are skipped instead of playing stale digits.
    private func announceCriticalCountdownIfDue(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) {
        guard snapshot.state == .running,
              let index = snapshot.runningStepIndex,
              let count = snapshot.runningStepCount,
              let phase = snapshot.runningStepPhase,
              let sampledRemaining = snapshot.runningStepRemainingSeconds
        else { return }

        let scoped = ATHLTHCoachBoundaryCountdown.chosenRule(
            configuration.effectiveBoundaryCountdownRules,
            currentPhase: phase,
            nextPhase: snapshot.runningNextStepPhase,
            currentGroupID: snapshot.runningStepCoachGroupID,
            nextGroupID: snapshot.runningNextStepCoachGroupID,
            stepIndex: index, stepCount: count
        )
        let nextPhase = snapshot.runningNextStepPhase
        let legacyLength: Int? = phase == "work" && nextPhase == "recovery"
            ? configuration.resolvedIntervalCountdownToRecovery
            : phase == "recovery" ? configuration.resolvedIntervalCountdownFromRecovery
            : nil
        guard let length = scoped?.resolvedSeconds ?? legacyLength else { return }

        let age = Date().timeIntervalSince(snapshot.capturedAt)
        guard age >= -0.3, age <= 1.1 else { return }
        let remaining = sampledRemaining - max(0, age)
        let identity = "mirrored:\(snapshot.startedAt?.timeIntervalSince1970 ?? 0):\(index)"
        let previous = priorityCountdownKey.flatMap { key -> Int? in
            guard key.hasPrefix(identity + ":") else { return nil }
            return Int(key.split(separator: ":").last ?? "")
        }
        guard let number = ATHLTHCoachSecondCountdown.dueNumber(
            remaining: remaining, length: length, previousNumber: previous
        ) else { return }
        let key = "\(identity):\(number)"
        guard priorityCountdownKey != key else { return }
        priorityCountdownKey = key
        if let scoped {
            lastScopedCountdownRule = scoped
            lastScopedCountdownStepIndex = index
        }
        priorityCountdownUntil = Date().addingTimeInterval(remaining)
        cueQueue.discardInstructions()
        // The countdown is an immediate, deadline-anchored replacement. Any
        // old local cue callbacks must lose their generation.
        playbackGeneration = UUID()
        activeLocalUtteranceID = nil
        pendingLocalReplay = nil
        pendingLocalSpokenEvent = nil

        synthesizer.stopSpeaking(at: .immediate)
        guidanceGate.voiceDidFinish()
        let utterance = ATHLTHCoachPreferredSystemVoice.utterance(
            String(number), selectedIdentifier: configuration.voiceIdentifier,
            language: configuration.language, rate: max(configuration.resolvedSpeechRate, 0.55),
            volume: configuration.resolvedSpeechVolume
        )
        guard activateLocalAudio() else { return }
        activeLocalUtteranceID = ObjectIdentifier(utterance)
        synthesizer.speak(utterance)
        watchLocalSpeech(utterance)
    }

    private func announceIntervalProgressIfDue(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) {
        guard snapshot.runningAwaitingMainStart != true,
              let step = snapshot.runningStepTitle,
              !step.isEmpty,
              let index = snapshot.runningStepIndex,
              let elapsed = snapshot.runningStepElapsedSeconds,
              let remaining = snapshot.runningStepRemainingSeconds,
              elapsed.isFinite, elapsed >= 0,
              remaining.isFinite, remaining >= 0 else { return }

        if let motivation = ATHLTHIntervalCoachCue.motivation(
            snapshot.runningStepMotivation, phase: snapshot.runningStepPhase,
            elapsed: elapsed, remaining: remaining,
            norwegian: phrase(english: "en", norwegian: "no") == "no",
            measuredZone: ATHLTHCoachSensorFreshness.validHeartRate(
                snapshot.heartRate, sampledAt: snapshot.coachHeartRateSampleAt
            ) ? ATHLTHHeartRateZones.measuredZone(
                heartRateBPM: snapshot.heartRate,
                maximumBPM: snapshot.coachResolvedMaximumHeartRateBPM ??
                    configuration.smartPrompts?.maximumHeartRateBPM
            ) : nil
        ) {
            speak(motivation.text, priority: .structuredStep,
                  event: ATHLTHCoachEvent(
                    kind: .runningStep, key: "motivation:\(index):\(motivation.key)",
                    priority: .structuredStep, createdAt: snapshot.capturedAt,
                    validFor: 2, runningStepIndex: index
                  ))
            return
        }

        if let warning = snapshot.runningIntervalCoachCountdownSeconds,
           snapshot.runningStepMotivation?.finalSeconds.map(Double.init) != warning,
           warning >= 5, warning.isFinite,
           remaining > 0, remaining <= warning {
            let key = "\(snapshot.startedAt?.timeIntervalSince1970 ?? 0):\(index):\(Int(warning))"
            if lastIntervalWarningKey != key {
                lastIntervalWarningKey = key
                speak(
                    phrase(
                        english: "\(Int(ceil(remaining))) seconds left in \(step)",
                        norwegian: "\(Int(ceil(remaining))) sekunder igjen av \(step)"
                    ),
                    priority: .structuredStep,
                    event: ATHLTHCoachEvent(
                        kind: .runningStep, key: "mirror-warning:\(key)",
                        priority: .structuredStep,
                        createdAt: snapshot.capturedAt, validFor: 2, runningStepIndex: index
                    )
                )
            }
            return
        }

        guard let cadence = snapshot.runningIntervalCoachCueEverySeconds,
              cadence.isFinite, cadence >= 15,
              elapsed >= cadence, remaining > 2 else { return }
        let slot = Int(floor(elapsed / cadence))
        guard slot > 0, elapsed - Double(slot) * cadence < 2 else { return }
        let key = "\(snapshot.startedAt?.timeIntervalSince1970 ?? 0):\(index):\(slot)"
        guard lastIntervalProgressKey != key else { return }
        lastIntervalProgressKey = key
        speak(
            phrase(
                english: "\(Int(ceil(remaining))) seconds remaining in \(step)",
                norwegian: "\(Int(ceil(remaining))) sekunder igjen av \(step)"
            ),
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone, key: "mirror-interval:\(key)",
                priority: .routineCoach,
                createdAt: snapshot.capturedAt, validFor: 8
            )
        )
    }

    private func announceStepIfNeeded(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) {
        guard snapshot.runningAwaitingMainStart != true,
              let index = snapshot.runningStepIndex,
              index != lastStepIndex,
              let title = snapshot.runningStepTitle,
              !title.isEmpty else { return }

        let priorPhase = lastStepPhase
        let priorStepIndex = lastStepIndex
        let scoped = priorStepIndex == lastScopedCountdownStepIndex
            ? lastScopedCountdownRule : nil
        lastStepIndex = index
        lastStepPhase = snapshot.runningStepPhase
        priorityCountdownUntil = nil
        lastScopedCountdownRule = nil
        lastScopedCountdownStepIndex = nil
        let action = scoped?.after ?? ATHLTHCoachRecoveryBoundary.afterAction(
            finishedPhase: priorPhase,
            nextPhase: snapshot.runningStepPhase,
            configuration: configuration
        )
        if action == .numbersOnly { return }
        if action == .shortAlert {
            let boundary = cueQueue.boundary(step: index, at: snapshot.capturedAt)
            Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(650)) }
                catch { return }
                guard let self, self.lastState == .running, !self.finished,
                      self.cueQueue.permits(boundary, currentStep: self.currentRunningStepIndex)
                else { return }
                let norwegian = self.phrase(english: "en", norwegian: "no") == "no"
                self.speak(
                    scoped.map {
                        ATHLTHCoachBoundaryCountdown.shortMessage(
                            for: $0, norwegian: norwegian
                        )
                    } ?? ATHLTHCoachRecoveryBoundary.shortMessage(
                        finishedPhase: priorPhase, norwegian: norwegian
                    ),
                    priority: .structuredStep,
                    event: boundary.event
                )
            }
            return
        }
        guard configuration.announceCurrentWorkoutStep || action == .nextStep else { return }

        var text =
            phrase(
                english:
                    "Current step. \(title).",
                norwegian:
                    "Nåværende steg. \(title)."
            )

        if let count =
                snapshot.runningStepCount {
            text +=
                phrase(
                    english:
                        " Step \(index + 1) of \(count).",
                    norwegian:
                        " Steg \(index + 1) av \(count)."
                )
        }

        if let extra = ATHLTHIntervalCoachCue.phrase(
            brief: snapshot.runningStepCoachBrief,
            phase: snapshot.runningStepPhase,
            zone: snapshot.runningStepTargetHeartRateZone,
            norwegian: phrase(english: "en", norwegian: "no") == "no"
        ) {
            text += " " + extra
        }

        speak(
            text,
            priority: .structuredStep,
            event: ATHLTHCoachEvent(
                kind: .runningStep,
                key: String(index),
                priority: .structuredStep,
                createdAt: snapshot.capturedAt,
                validFor: 15, runningStepIndex: index
            )
        )
    }

    private func announceFuelIfNeeded(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) {
        guard let next = nextFuelSeconds,
              snapshot.elapsedTime >= next
        else { return }

        // Elapsed-time buckets are shared with Watch. A missed slot is not
        // read late after reconnect, pause or a temporary speech handoff.
        nextFuelSeconds = ATHLTHFuelVoicePrompt.nextDue(
            after: snapshot.elapsedTime,
            config: configuration
        )
        guard ATHLTHFuelVoicePrompt.isFreshDue(
            elapsed: snapshot.elapsedTime,
            scheduled: next
        ), let message = ATHLTHFuelVoicePrompt.phrase(
            config: configuration
        ) else { return }

        speak(
            message,
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone,
                key: "fuel:\(Int(next))",
                priority: .routineCoach,
                createdAt: snapshot.capturedAt,
                validFor: 12
            )
        )
    }

    private func announceCustomAudioCoachRules(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> [ATHLTHAudioCoachDueAnnouncement] {
        // A single strength-owned HealthKit workout may execute running,
        // lifting and recovery phases. Sport-specific rules follow the
        // ORIGINAL active segment, not the immutable HK workout category.
        // All measurements still require proof from their native sensor.
        let sport = ATHLTHWatchLiveSportPolicy.activityCategory(snapshot)
        let verifiedDistance =
            ATHLTHWatchVerifiedLiveMetrics.measuredDistanceMeters(
                from: snapshot
            )
        let measuredDistanceSupported = verifiedDistance != nil
        let distance = verifiedDistance ?? 0
        var readout = ATHLTHAudioCoachSportPolicy.supportsRunningSteps(sport)
            ? (snapshot.coachReadoutContext ?? .init(routeRemainingMeters: snapshot.routeRemainingMeters))
            : (sport.lowercased() == "strength" ? snapshot.coachReadoutContext ?? .init() : .init())
        readout.appleLiveHeartRateZones = snapshot.appleLiveHeartRateZones
        readout.averageHeartRateBPM = snapshot.averageHeartRate
        readout.ghostTimeDifferenceSeconds = snapshot.ghostTimeDeltaSeconds
        readout.ghostDistanceDifferenceMeters = snapshot.ghostDistanceDeltaMeters
        return ATHLTHAudioCoachRuleDelivery.dueAnnouncements(
            rules: sport.lowercased() == "strength"
                ? ATHLTHAudioCoachSportPolicy.eligibleStrengthRules(configuration.activeCustomRules)
                : ATHLTHAudioCoachSportPolicy.eligibleRules(
                    configuration.activeCustomRules, sport: sport,
                    measuredDistanceSupported: measuredDistanceSupported
                ),
            distanceMeters: distance,
            elapsedSeconds: snapshot.elapsedTime,
            paceSecondsPerKilometer: resolvedPace(snapshot),
            heartRateBPM:
                ATHLTHWatchVerifiedLiveMetrics.measuredHeartRateBPM(
                    from: snapshot
                ),
            norwegian: phrase(english: "en", norwegian: "no") == "no",
            maximumHeartRateBPM: snapshot.coachResolvedMaximumHeartRateBPM ??
                configuration.smartPrompts?.maximumHeartRateBPM,
            context: readout,
            sport: sport,
            lastSlots: &customAudioCoachLastSlots
        )
    }

    /// Keep iPhone voice ownership in sync with the Watch's measured-zone
    /// coaching. An actual pulse and a valid athlete HRmax are mandatory.
    private func announceMeasuredZoneIfNeeded(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) {
        guard (snapshot.kind == .running || snapshot.kind == .walking),
              // Updated Watch speaks measured-zone cues locally. Never
              // duplicate the same zone on the phone mirror.
              snapshot.supportsAudioCoachVoiceLease != true,
              (configuration.smartPrompts?.announceCurrentHeartRateZone ??
                configuration.announceHeartRate),
              (snapshot.runningStepTargetHeartRateZone == nil ||
               configuration.smartPrompts?.measuredZoneAnnouncementIntervalSeconds != nil),
              ATHLTHCoachSensorFreshness.validHeartRate(
                  snapshot.heartRate,
                  sampledAt: snapshot.coachHeartRateSampleAt
              ),
              let zone = ATHLTHLiveZonePolicy.measuredZone(
                  bpm: snapshot.heartRate,
                  maximumBPM: snapshot.coachResolvedMaximumHeartRateBPM ??
                    configuration.smartPrompts?.maximumHeartRateBPM,
                  appleZones: snapshot.appleLiveHeartRateZones
              )
        else {
            measuredZoneCandidate = nil
            measuredZoneFirstSeenAt = nil
            return
        }

        if measuredZoneCandidate != zone {
            measuredZoneCandidate = zone
            measuredZoneFirstSeenAt = snapshot.elapsedTime
            return
        }
        guard snapshot.elapsedTime - (measuredZoneFirstSeenAt ?? snapshot.elapsedTime) >= 15,
              snapshot.elapsedTime - lastMeasuredZoneAnnouncementAt >=
                (configuration.smartPrompts?.resolvedMeasuredZoneInterval ?? 180)
        else { return }
        lastMeasuredZoneAnnouncementAt = snapshot.elapsedTime
        speak(
            phrase(
                english: "Current heart-rate zone: Z\(zone).",
                norwegian: "Nåværende pulssone: S\(zone)."
            ),
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone,
                key: "measured-zone-\(zone):\(Int(snapshot.elapsedTime))",
                priority: .routineCoach,
                createdAt: snapshot.capturedAt,
                validFor: 12
            )
        )
    }

    private func announceSmartCoachIfNeeded(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) {
        guard snapshot.kind == .running || snapshot.kind == .walking,
              let configuredSettings = configuration.smartPrompts
        else { return }

        // The independent periodic group is authoritative when both
        // legacy automatic motivation and an exact timer are configured.
        var resolvedSettings = configuredSettings
        if (configuration.activeCustomRules).contains(where: {
            $0.isEnabled && $0.selectedMetrics.contains(.motivation)
        }) {
            resolvedSettings.motivationEnabled = false
        }
        let settings = resolvedSettings
        let norwegian = phrase(english: "en", norwegian: "no") == "no"
        let positionCue = smartCoachState.nextLandmark(
            settings: settings,
            latitude: snapshot.currentLatitude,
            longitude: snapshot.currentLongitude,
            horizontalAccuracy: snapshot.currentHorizontalAccuracy,
            locationAge: Date().timeIntervalSince(
                snapshot.currentLocationSampledAt ?? .distantPast
            ),
            norwegian: norwegian,
            elapsedSeconds: snapshot.elapsedTime,
            routeProgressPercent: snapshot.routeProgressPercent
        )
        if let positionCue {
            speak(
                positionCue,
                priority: .routineCoach,
                event: ATHLTHCoachEvent(
                    kind: .routineMilestone,
                    key: "smart-place:\(Int(snapshot.elapsedTime))",
                    priority: .routineCoach,
                    createdAt: snapshot.capturedAt,
                    validFor: 10
                )
            )
            return
        }

        // Missing terrain evidence from an older Watch is never treated as
        // a verified flat/downhill stretch.
        let targetRange = ATHLTHHeartRateZones.range(
            for: snapshot.runningStepTargetHeartRateZone ??
                snapshot.heartRateTargetZone ??
                settings.preferredHeartRateZone ?? 0,
            maximumBPM: snapshot.coachResolvedMaximumHeartRateBPM ??
                settings.maximumHeartRateBPM
        )
        if let message = adaptiveCoachState.nextCue(
            settings: settings,
            elapsed: snapshot.elapsedTime,
            measuredPaceSecondsPerKilometer:
                ATHLTHCoachSensorFreshness.validPace(
                    resolvedPace(snapshot), sampledAt: snapshot.coachPaceSampleAt
                ) ? resolvedPace(snapshot) : nil,
            targetSlowestPaceSecondsPerKilometer:
                snapshot.runningStepTargetSlowestPaceSecondsPerKilometer ??
                snapshot.runningStepTargetPaceSecondsPerKilometer,
            measuredHeartRateBPM: ATHLTHCoachSensorFreshness.validHeartRate(
                snapshot.heartRate, sampledAt: snapshot.coachHeartRateSampleAt
            ) ? snapshot.heartRate : nil,
            targetHeartRateMinimumBPM:
                snapshot.heartRateTargetMinimumBPM ??
                targetRange.map { Double($0.lowerBound) },
            targetHeartRateMaximumBPM: snapshot.heartRateTargetMaximumBPM ??
                targetRange.map { Double($0.upperBound) },
            stepIndex: snapshot.runningStepIndex,
            stepPhase: snapshot.runningStepPhase,
            stepRemainingSeconds: snapshot.runningStepRemainingSeconds,
            reliableNotClimbing:
                snapshot.coachReliableNonClimbingTerrain == true,
            norwegian: norwegian
        ) {
            smartCoachState.noteExternalPrompt(
                elapsed: snapshot.elapsedTime, settings: settings
            )
            speak(
                message,
                priority: .routineCoach,
                event: ATHLTHCoachEvent(
                    kind: .routineMilestone,
                    key: "adaptive-motivation:\(Int(snapshot.elapsedTime))",
                    priority: .routineCoach,
                    createdAt: snapshot.capturedAt,
                    validFor: 12
                )
            )
            return
        }

        if let message = smartCoachState.nextMotivation(
            settings: settings,
            elapsed: snapshot.elapsedTime,
            paceSecondsPerKilometer: ATHLTHCoachSensorFreshness.validPace(
                resolvedPace(snapshot), sampledAt: snapshot.coachPaceSampleAt
            ) ? resolvedPace(snapshot) : nil,
            norwegian: norwegian,
            environment: ATHLTHCoachEnvironmentalContext(
                routeRemainingMeters: snapshot.routeRemainingMeters,
                routeProgressPercent: snapshot.routeProgressPercent,
                stepIndex: snapshot.runningStepIndex,
                stepPhase: snapshot.runningStepPhase,
                stepRemainingSeconds: snapshot.runningStepRemainingSeconds,
                aboveMeasuredHeartRateTarget: ATHLTHCoachSensorFreshness.validHeartRate(
                    snapshot.heartRate, sampledAt: snapshot.coachHeartRateSampleAt
                ) && ((snapshot.heartRateTargetMaximumBPM ?? targetRange.map {
                    Double($0.upperBound)
                }).map { snapshot.heartRate > $0 } ?? false)
            )
        ) {
            speak(
                message,
                priority: .routineCoach,
                event: ATHLTHCoachEvent(
                    kind: .routineMilestone,
                    key: "smart-motivation:\(Int(snapshot.elapsedTime))",
                    priority: .routineCoach,
                    createdAt: snapshot.capturedAt,
                    validFor: 12
                )
            )
        }
    }

    private func announceRoutineIfNeeded(
        _ snapshot: WatchWorkoutLiveSnapshot,
        customDue: [ATHLTHAudioCoachDueAnnouncement]
    ) {
        var due = false
        var milestoneKeys: [String] = []

        if snapshot.kind.supportsDistanceMetric,
           snapshot.distanceMeters.isFinite,
           let next = nextDistanceMeters,
           snapshot.distanceMeters >= next {
            due = true
            milestoneKeys.append("d\(Int(next.rounded()))")

            if let interval =
                    configuration
                        .distanceIntervalMeters,
               interval > 0 {
                var advanced = next
                while advanced <=
                        snapshot.distanceMeters {
                    advanced += interval
                }
                nextDistanceMeters =
                    advanced
            }
        }

        if let next =
                nextTimeSeconds,
           snapshot.elapsedTime >= next {
            due = true
            milestoneKeys.append("t\(Int(next.rounded()))")

            if let interval =
                    configuration
                        .timeIntervalSeconds,
               interval > 0 {
                var advanced = next
                while advanced <=
                        snapshot.elapsedTime {
                    advanced += interval
                }
                nextTimeSeconds =
                    advanced
            }
        }

        let covered = customDue.reduce(
            into: Set<ATHLTHAudioCoachRule.Metric>()
        ) { result, cue in
            result.formUnion(cue.metrics)
        }
        let regular = due
            ? routinePhrase(snapshot, excluding: covered) : ""
        let combined = ATHLTHCoachRoutineComposition.compose(
            regular: regular, customDue: customDue
        )
        guard !combined.isEmpty else { return }

        speak(
            combined,
            priority: .routineCoach,
            event: ATHLTHCoachEvent(
                kind: .routineMilestone,
                key: ATHLTHAudioCoachRuleDelivery.stableDeliveryKey(
                    standardMilestones: due ? milestoneKeys : [],
                    customAnnouncements: customDue
                ),
                priority: .routineCoach,
                createdAt: snapshot.capturedAt,
                validFor: 10,
                preferred: customDue.contains { $0.highPriority } ||
                    (due && configuration.hasHighPriorityReadout)
            )
        )
    }

    private func routinePhrase(
        _ snapshot: WatchWorkoutLiveSnapshot,
        excluding metrics: Set<ATHLTHAudioCoachRule.Metric>
    ) -> String {
        var english: [String] = []
        var norwegian: [String] = []

        if configuration.announceDistance,
           snapshot.kind.supportsDistanceMetric,
           snapshot.distanceMeters.isFinite, snapshot.distanceMeters > 0,
           !metrics.contains(.distance) {
            let kilometers =
                snapshot.distanceMeters /
                1_000
            english.append(
                String(
                    format:
                        "Distance %.2f kilometers",
                    kilometers
                )
            )
            norwegian.append(
                String(
                    format:
                        "Distanse %.2f kilometer",
                    kilometers
                )
            )
        }

        if configuration.announceElapsedTime,
           !metrics.contains(.elapsedTime) {
            let minutes =
                Int(
                    snapshot.elapsedTime
                        .rounded(.down)
                ) / 60
            let seconds =
                Int(
                    snapshot.elapsedTime
                        .rounded(.down)
                ) % 60

            english.append(
                seconds == 0
                    ? "\(minutes) minutes"
                    : "\(minutes) minutes \(seconds) seconds"
            )
            norwegian.append(
                seconds == 0
                    ? "\(minutes) minutter"
                    : "\(minutes) minutter \(seconds) sekunder"
            )
        }

        if configuration.announceAveragePace,
           ATHLTHAudioCoachSportPolicy.supportsRunningPace(snapshot.kind.rawValue),
           !metrics.contains(.pace),
           let pace =
                resolvedPace(snapshot) {
            let total =
                max(
                    Int(
                        pace.rounded()
                    ),
                    0
                )
            let min = total / 60
            let sec = total % 60

            english.append(
                String(
                    format:
                        "Pace %d minutes %02d seconds per kilometer",
                    min,
                    sec
                )
            )
            norwegian.append(
                String(
                    format:
                        "Tempo %d minutter %02d sekunder per kilometer",
                    min,
                    sec
                )
            )
        }

        if configuration.announceHeartRate,
           !metrics.contains(.heartRate),
           ATHLTHCoachSensorFreshness.validHeartRate(
               snapshot.heartRate,
               sampledAt: snapshot.coachHeartRateSampleAt
           ) {
            english.append(
                "Heart rate \(Int(snapshot.heartRate.rounded()))"
            )
            norwegian.append(
                "Puls \(Int(snapshot.heartRate.rounded()))"
            )
        }

        if configuration
            .announceClockTime, !metrics.contains(.clockTime) {
            let formatter =
                DateFormatter()
            formatter.timeStyle = .short
            formatter.dateStyle = .none
            let value =
                formatter.string(
                    from: Date()
                )
            english.append(
                "Time \(value)"
            )
            norwegian.append(
                "Klokken er \(value)"
            )
        }

        if configuration
            .announceRemainingRouteDistance,
           ATHLTHAudioCoachSportPolicy.supportsRunningSteps(snapshot.kind.rawValue),
           !metrics.contains(.routeRemainingDistance),
           let remaining =
                snapshot
                    .routeRemainingMeters {
            english.append(
                String(
                    format:
                        "%.1f kilometers remaining",
                    max(
                        remaining,
                        0
                    ) / 1_000
                )
            )
            norwegian.append(
                String(
                    format:
                        "%.1f kilometer igjen",
                    max(
                        remaining,
                        0
                    ) / 1_000
                )
            )
        }

        if configuration
            .announceEstimatedRemainingRouteTime,
           ATHLTHAudioCoachSportPolicy.supportsRunningSteps(snapshot.kind.rawValue),
           !metrics.contains(.estimatedRouteTime),
           let remaining =
                snapshot
                    .routeRemainingMeters,
           let pace =
                resolvedPace(snapshot),
           pace > 0 {
            let seconds =
                max(
                    remaining,
                    0
                ) / 1_000 * pace
            let minutes =
                Int(
                    (
                        seconds /
                        60
                    ).rounded()
                )

            english.append(
                "About \(minutes) minutes remaining"
            )
            norwegian.append(
                "Omtrent \(minutes) minutter igjen"
            )
        }

        if configuration
            .announceCurrentWorkoutStep,
           ATHLTHAudioCoachSportPolicy.supportsRunningSteps(snapshot.kind.rawValue),
           let title =
                snapshot
                    .runningStepTitle,
           !title.isEmpty {
            english.append(
                "Current step \(title)"
            )
            norwegian.append(
                "Nåværende steg \(title)"
            )
        }

        // Same two readouts as Watch and the phone recorder; without them the
        // switches were silent while iPhone spoke for a Watch workout.
        if ATHLTHAudioCoachSportPolicy.supportsRunningSteps(snapshot.kind.rawValue) {
            if configuration.announceRemainingStepTime,
               !metrics.contains(.stepRemainingTime),
               let remaining = snapshot.runningStepRemainingSeconds,
               remaining.isFinite, remaining > 0 {
                let seconds = Int(remaining.rounded(.up))
                let minutes = seconds / 60
                let rest = seconds % 60
                if minutes == 0 {
                    english.append("Time left in interval: \(seconds) seconds")
                    norwegian.append("Tid igjen i intervallet: \(seconds) sekunder")
                } else {
                    english.append("Time left in interval: \(minutes) minutes" +
                        (rest > 0 ? " \(rest) seconds" : ""))
                    norwegian.append("Tid igjen i intervallet: \(minutes) minutter" +
                        (rest > 0 ? " \(rest) sekunder" : ""))
                }
            }
            if configuration.announceRemainingStepDistance,
               let remaining = snapshot.runningStepRemainingMeters,
               remaining.isFinite, remaining > 0 {
                english.append("Distance left in interval: \(Int(remaining.rounded())) meters")
                norwegian.append("Distanse igjen i intervallet: \(Int(remaining.rounded())) meter")
            }
        }

        return phrase(
            english:
                english.joined(
                    separator: ". "
                ),
            norwegian:
                norwegian.joined(
                    separator: ". "
                )
        )
    }

    private func resolvedPace(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> TimeInterval? {
        ATHLTHWatchVerifiedLiveMetrics.measuredPaceSecondsPerKilometer(
            from: snapshot
        )
    }

    private func phrase(
        english: String,
        norwegian: String
    ) -> String {
        switch configuration.language {
        case .english:
            return english
        case .norwegian:
            return norwegian
        case .system:
            let code =
                Locale.autoupdatingCurrent
                    .language
                    .languageCode?
                    .identifier
                    .lowercased()

            return (
                code == "nb" ||
                code == "nn" ||
                code == "no"
            )
                ? norwegian
                : english
        }
    }

    private func speakFinishedWorkoutRecap(_ phrase: String) {
        guard configuration.enabled, !phrase.isEmpty else { return }
        suspendForWatchFallback()
        ATHLTHCompletionRecapSpeaker.shared.speak(phrase, configuration: configuration)
    }

    private func speak(
        _ text: String,
        priority:
            ATHLTHGuidancePriority,
        event: ATHLTHCoachEvent? = nil,
        rememberForReplay: Bool = true
    ) {
        if let priorityCountdownUntil, Date() < priorityCountdownUntil,
           priority < .targetCritical {
            holdRoutineCue(text, priority: priority, event: event, remember: rememberForReplay)
            return
        }
        guard !text.isEmpty,
              configuration.enabled,
              !finished,
              !quietForWorkout || priority >= .routeCritical
        else {
            return
        }
        if let event,
           !eventLedger.canDeliver(event) {
            return
        }

        let decision =
            guidanceGate
                .voiceDecision(
                    for: priority,
                    isSpeaking:
                        synthesizer.isSpeaking,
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
                cueQueue.enqueue(
                    ATHLTHCoachQueuedCue(
                        event: queuedEvent,
                        text: text
                    )
                )
            } else {
                holdRoutineCue(text, priority: priority, event: event, remember: rememberForReplay)
            }
            return
        case .interruptAndDeliver:
            playbackGeneration = UUID()
            pendingLocalReplay = nil
            pendingLocalSpokenEvent = nil

            synthesizer.stopSpeaking(
                at: .immediate
            )
        case .deliver:
            break
        }

        // Explicit Replay remains available. Routine, rules and step cues
        // cannot issue the same phrase twice within the safety window.
        if rememberForReplay && !recentCueText.canAccept(text) {
            return
        }

        // Only acknowledge a cue when the selected speech engine starts.
        let spokenText = rememberForReplay
            ? (configuration.speechStyle ?? .balanced).render(
                text,
                language: configuration.language,
                priority: priority,
                eventKind: event?.kind
            )
            : text
        let generation = playbackGeneration
        let utterance = ATHLTHCoachPreferredSystemVoice.utterance(
            spokenText, selectedIdentifier: configuration.voiceIdentifier,
            language: configuration.language, rate: configuration.resolvedSpeechRate,
            volume: configuration.resolvedSpeechVolume
        )
        guard activateLocalAudio() else { return }
        activeLocalUtteranceID = ObjectIdentifier(utterance)
        pendingLocalSpokenEvent = event.map {
            (utterance: utterance, event: $0)
        }
        pendingLocalReplay = (
            utterance, text, spokenText, priority,
            rememberForReplay, generation
        )
        synthesizer.speak(utterance)
        watchLocalSpeech(utterance)
    }

    private func activateLocalAudio() -> Bool {
        do {
            try ATHLTHSpokenAudioSession.activate(
                duckOtherAudio: configuration.shouldDuckOtherAudio,
                muteOtherAudio: configuration.shouldMuteOtherAudio, owner: audioOwner
            )
            return true
        } catch {
            activeLocalUtteranceID = nil
            pendingLocalReplay = nil
            pendingLocalSpokenEvent = nil
            guidanceGate.voiceDidFinish()
            ATHLTHSpokenAudioSession.deactivate(owner: audioOwner)
            return false
        }
    }

    private func confirmSpokenReplay(
        rawText: String,
        spokenText: String,
        priority: ATHLTHGuidancePriority,
        remember: Bool
    ) {
        guard remember else { return }
        ATHLTHMotivationPhrases.markHeard(in: rawText)
        recentCueText.didSpeak(rawText)
        guard ATHLTHCoachReplayMemory.mayRemember(priority: priority)
        else { return }
        coachReplayMemory.remember(spokenText, priority: priority)
        onLastSpokenCoachMessage?(coachReplayMemory.text)
    }

    private func markSpokenEventStarted(_ event: ATHLTHCoachEvent) {
        guard eventLedger.canDeliver(event) else { return }
        eventLedger.didDeliver(event)
        if let workoutStartedAt {
            onSpokenEventAttempt?(event, workoutStartedAt)
        }
    }

    /// The local synthesizer occasionally loses its finish callback during a
    /// Bluetooth handoff. A bounded watchdog always releases our own lease.
    private func watchLocalSpeech(_ utterance: AVSpeechUtterance) {
        localSpeechWatchdog?.cancel()
        // Release ducking promptly if AVSpeechSynthesizer drops its finish
        // callback during an AirPods/Bluetooth route change. The previous
        // 60-second minimum left music quiet long after a short cue ended.
        let seconds = max(12, min(48, Double(utterance.speechString.count) / 8 + 10))
        localSpeechWatchdog = Task { @MainActor [weak self] in
            for _ in 0..<Int(ceil(seconds)) {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard !Task.isCancelled, let self else { return }
                if !self.synthesizer.isSpeaking {
                    self.activeLocalUtteranceID = nil
                    self.pendingLocalReplay = nil
                    self.pendingLocalSpokenEvent = nil
                    self.localSpeechWatchdog = nil
                    ATHLTHSpokenAudioSession.deactivate(owner: self.audioOwner)
                    self.guidanceGate.voiceDidFinish()
                    self.deliverNextQueuedCue()
                    return
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.activeLocalUtteranceID = nil
            self.pendingLocalReplay = nil
            self.pendingLocalSpokenEvent = nil
            self.synthesizer.stopSpeaking(at: .immediate)
            self.localSpeechWatchdog = nil
            ATHLTHSpokenAudioSession.deactivate(owner: self.audioOwner)
            self.guidanceGate.voiceDidFinish()
            self.deliverNextQueuedCue()
        }
    }

    private func deliverNextQueuedCue() {
        let currentIndex = currentRunningStepIndex
        cueQueue.discardObsoleteRunningSteps(currentIndex: currentIndex)
        guard !finished, !synthesizer.isSpeaking else { return }
        var queued = cueQueue.popNext()
        if queued == nil,
           priorityCountdownUntil.map({ Date() >= $0 }) ?? true,
           guidanceGate.allowsRoutine(isSpeaking: false) ||
               cueQueue.heldRoutine.first?.event.preferred == true {
            queued = cueQueue.popNextRoutine()
        }
        guard let next = queued else { return }
        speak(
            next.text,
            priority: next.event.priority,
            event: next.event
        )
    }

    /// Replays are not worth saying late; everything else routine waits briefly.
    private func holdRoutineCue(
        _ text: String, priority: ATHLTHGuidancePriority,
        event: ATHLTHCoachEvent?, remember: Bool
    ) {
        guard priority == .routineCoach, remember, let event,
              cueQueue.holdRoutine(ATHLTHCoachQueuedCue(event: event, text: text)),
              heldCueTask == nil
        else { return }
        // The quiet period ends without a speech callback, so look again.
        heldCueTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self else { return }
                self.cueQueue.purgeExpired()
                self.deliverNextQueuedCue()
                if self.cueQueue.heldRoutine.isEmpty {
                    self.heldCueTask = nil
                    return
                }
            }
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didStart utterance: AVSpeechUtterance
    ) {
        // The AVFoundation delegate may call this off the main actor.
        // Pass only the Sendable object identity into the actor-isolated Task.
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeLocalUtteranceID == utteranceID else { return }
            if let pending = self.pendingLocalSpokenEvent,
               ObjectIdentifier(pending.utterance) == utteranceID {
                self.pendingLocalSpokenEvent = nil
                self.markSpokenEventStarted(pending.event)
            }
            if let replay = self.pendingLocalReplay,
               ObjectIdentifier(replay.utterance) == utteranceID,
               replay.generation == self.playbackGeneration {
                self.pendingLocalReplay = nil
                self.confirmSpokenReplay(
                    rawText: replay.rawText, spokenText: replay.spokenText,
                    priority: replay.priority, remember: replay.remember
                )
            }
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer:
            AVSpeechSynthesizer,
        didFinish utterance:
            AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeLocalUtteranceID == utteranceID else { return }
            // AVFoundation may omit didStart for a very short utterance.
            // Successful didFinish is still verified playback, unlike cancel.
            if let pending = self.pendingLocalSpokenEvent,
               ObjectIdentifier(pending.utterance) == utteranceID {
                self.pendingLocalSpokenEvent = nil
                self.markSpokenEventStarted(pending.event)
            }
            if let replay = self.pendingLocalReplay,
               ObjectIdentifier(replay.utterance) == utteranceID,
               replay.generation == self.playbackGeneration {
                self.pendingLocalReplay = nil
                self.confirmSpokenReplay(
                    rawText: replay.rawText, spokenText: replay.spokenText,
                    priority: replay.priority, remember: replay.remember
                )
            }
            if self.pendingLocalSpokenEvent.map({
                ObjectIdentifier($0.utterance) == utteranceID
            }) == true {
                self.pendingLocalSpokenEvent = nil
            }
            guard !self
                    .synthesizer
                    .isSpeaking
            else {
                return
            }
            self.activeLocalUtteranceID = nil

            self.guidanceGate
                .voiceDidFinish()
            // Release ducking only after the current speech has finished.
            self.localSpeechWatchdog?.cancel()
            self.localSpeechWatchdog = nil
            ATHLTHSpokenAudioSession.deactivate(owner: audioOwner)
            self.deliverNextQueuedCue()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer:
            AVSpeechSynthesizer,
        didCancel utterance:
            AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeLocalUtteranceID == utteranceID else { return }
            if self.pendingLocalReplay.map({
                ObjectIdentifier($0.utterance) == utteranceID
            }) == true {
                self.pendingLocalReplay = nil
            }
            if self.pendingLocalSpokenEvent.map({
                ObjectIdentifier($0.utterance) == utteranceID
            }) == true {
                self.pendingLocalSpokenEvent = nil
            }
            guard !self
                    .synthesizer
                    .isSpeaking
            else {
                return
            }
            self.activeLocalUtteranceID = nil

            self.guidanceGate
                .voiceDidFinish()
            // Release ducking only after the current speech has finished.
            self.localSpeechWatchdog?.cancel()
            self.localSpeechWatchdog = nil
            ATHLTHSpokenAudioSession.deactivate(owner: audioOwner)
            self.deliverNextQueuedCue()
        }
    }
}
