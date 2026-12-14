import AVFoundation
import Combine
import Foundation

@MainActor
final class StrengthAudioCoachSpeaker:
    NSObject,
    ObservableObject,
    AVSpeechSynthesizerDelegate
{
    private let synthesizer =
        AVSpeechSynthesizer()
    private let azureSpeech = ATHLTHAzureWorkoutSpeech()
    private let audioOwner = "strength-\(UUID().uuidString)"
    private var cueQueue = ATHLTHCoachCueQueue()
    private var localSpeechWatchdog: Task<Void, Never>?
    private var activeLocalUtterance: AVSpeechUtterance?
    private var eventLedger = ATHLTHCoachEventLedger()
    private var customStrengthWorkoutID: UUID?
    private var customStrengthSlots: [UUID: Int] = [:]
    // A queued or remote cue is not delivered until playback actually starts.
    // Invalidate stale asynchronous callbacks after mute, countdown or stop.
    private var playbackGeneration = UUID()
    private var pendingLocalSpokenEvent: (
        utterance: AVSpeechUtterance,
        event: ATHLTHCoachEvent,
        text: String,
        shouldRemember: Bool,
        generation: UUID
    )?
    private var latestConfiguration: StrengthAudioCoachConfiguration?
    private var replayMemory = ATHLTHCoachReplayMemory()
    private var priorityCountdownUntil: Date? = nil

    @Published private(set) var speechPaused = false
    @Published private(set) var lastCoachMessage: String?

    var canReplayLastMessage: Bool {
        latestConfiguration?.enabled == true &&
        !speechPaused &&
        replayMemory.replayableText() != nil
    }

    /// Mutes strength speech only. Recording, rest timers and Watch haptics
    /// run independently and are never touched by this temporary setting.
    func setSpeechPaused(_ paused: Bool) {
        // The athlete may mute before the first announcement has supplied
        // a configuration. The choice belongs to this workout.
        guard speechPaused != paused else { return }
        speechPaused = paused
        if paused { suspendPlayback() }
    }

    /// A workout pause must not clear mute or previously delivered triggers.
    func suspendPlayback() {
        playbackGeneration = UUID()
        pendingLocalSpokenEvent = nil
        activeLocalUtterance = nil
        localSpeechWatchdog?.cancel()
        localSpeechWatchdog = nil
        cueQueue.reset()
        priorityCountdownUntil = nil
        azureSpeech.stop()
        synthesizer.stopSpeaking(at: .immediate)
        deactivateAudioSession()
    }

    func replayLastMessage() {
        guard canReplayLastMessage,
              let text = replayMemory.replayableText(),
              let configuration = latestConfiguration
        else { return }
        speak(
            english: text,
            norwegian: text,
            configuration: configuration,
            rememberForReplay: false
        )
    }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(
        english: String,
        norwegian: String,
        configuration:
            StrengthAudioCoachConfiguration,
        cueKind: ATHLTHCoachEventKind = .strengthSet,
        event: ATHLTHCoachEvent? = nil,
        rememberForReplay: Bool = true
    ) {
        guard configuration.enabled else {
            return
        }

        let text: String
        switch configuration.language {
        case .norwegian:
            text = norwegian
        case .english:
            text = english
        case .system:
            let languageCode =
                Locale.autoupdatingCurrent
                    .language
                    .languageCode?
                    .identifier
                    .lowercased()
            text =
                languageCode == "nb" ||
                languageCode == "nn" ||
                languageCode == "no"
                    ? norwegian
                    : english
        }

        guard !text.isEmpty else {
            return
        }

        latestConfiguration = configuration
        guard !speechPaused else { return }
        // Routine coaching cannot delay a live, deadline-anchored countdown.
        if let until = priorityCountdownUntil, Date() < until { return }

        let resolvedEvent = event ?? ATHLTHCoachEvent(
            kind: cueKind,
            key: UUID().uuidString,
            priority: .structuredStep,
            validFor: cueKind == .strengthRest ? 8 : 20
        )
        guard eventLedger.canDeliver(resolvedEvent) else {
            return
        }

        if synthesizer.isSpeaking || azureSpeech.isBusy {
            cueQueue.enqueue(
                ATHLTHCoachQueuedCue(
                    event: resolvedEvent,
                    text: text
                )
            )
            return
        }

        let spokenText = rememberForReplay
            ? (configuration.speechStyle ?? .balanced).render(
                text,
                language: configuration.language,
                priority: .structuredStep,
                eventKind: resolvedEvent.kind
            )
            : text
        let utterance =
            AVSpeechUtterance(
                string: spokenText
            )

        // Use the highest-quality installed voice for this language unless
        // the athlete selected a specific speaker.
        utterance.voice = ATHLTHCoachPreferredSystemVoice.resolve(
            selectedIdentifier: configuration.voiceIdentifier,
            language: configuration.language
        )

        utterance.rate =
            Float(
                min(
                    max(
                        configuration
                            .speechRate,
                        0.35
                    ),
                    0.65
                )
            )
        utterance.volume =
            Float(
                min(
                    max(
                        configuration
                            .speechVolume,
                        0.2
                    ),
                    1
                )
            )

        let generation = playbackGeneration
        let mayStart: () -> Bool = { [weak self] in
            guard let self else { return false }
            return self.playbackGeneration == generation &&
                !self.speechPaused &&
                self.latestConfiguration?.enabled == true &&
                self.eventLedger.canDeliver(resolvedEvent)
        }
        let routedToAzure = azureSpeech.begin(
            spokenText,
            voiceIdentifier: configuration.voiceIdentifier,
            duckMusic: configuration.duckOtherAudio,
            shouldStart: mayStart,
            onFallback: { [weak self] in
                guard let self, mayStart() else { return }
                self.activateLocalAudio(duck: configuration.duckOtherAudio)
                self.pendingLocalSpokenEvent = (
                    utterance: utterance,
                    event: resolvedEvent,
                    text: spokenText,
                    shouldRemember: rememberForReplay,
                    generation: generation
                )
            self.playLocal(utterance)
            },
            onStarted: { [weak self] in
                self?.markSpokenEventStarted(
                    resolvedEvent,
                    text: spokenText,
                    shouldRemember: rememberForReplay,
                    generation: generation
                )
            },
            onFinished: { [weak self] in
                guard let self,
                      self.playbackGeneration == generation,
                      !self.speechPaused else { return }
                self.deliverNextQueuedCue()
            }
        )
        if !routedToAzure, mayStart() {
            activateLocalAudio(duck: configuration.duckOtherAudio)
            pendingLocalSpokenEvent = (
                utterance: utterance,
                event: resolvedEvent,
                text: spokenText,
                shouldRemember: rememberForReplay,
                generation: generation
            )
        playLocal(utterance)
        }
    }

    func evaluateCustomStrengthEvents(
        workoutID: UUID,
        rules: [ATHLTHAudioCoachRule],
        context: ATHLTHCoachReadoutContext,
        elapsed: TimeInterval,
        heartRate: Double?,
        maximumHeartRate: Double?,
        configuration: StrengthAudioCoachConfiguration
    ) {
        guard configuration.enabled, !speechPaused, !rules.isEmpty else { return }
        if customStrengthWorkoutID != workoutID {
            customStrengthWorkoutID = workoutID
            customStrengthSlots = [:]
        }
        let norwegian: Bool
        switch configuration.language {
        case .norwegian: norwegian = true
        case .english: norwegian = false
        case .system:
            norwegian = ["nb", "nn", "no"].contains(
                Locale.autoupdatingCurrent.language.languageCode?.identifier.lowercased() ?? ""
            )
        }
        let due = ATHLTHAudioCoachRuleDelivery.dueAnnouncements(
            rules: rules, distanceMeters: 0, elapsedSeconds: elapsed,
            paceSecondsPerKilometer: nil, heartRateBPM: heartRate,
            norwegian: norwegian, maximumHeartRateBPM: maximumHeartRate,
            context: context, sport: "strength", lastSlots: &customStrengthSlots
        )
        guard !due.isEmpty else { return }
        let text = due.map(\.text).joined(separator: " ")
        let key = ATHLTHAudioCoachRuleDelivery.stableDeliveryKey(
            standardMilestones: [], customAnnouncements: due
        )
        speak(english: text, norwegian: text, configuration: configuration,
              cueKind: .strengthSet, event: ATHLTHCoachEvent(
                kind: .strengthSet, key: key, priority: .routineCoach, validFor: 8
              ))
    }

    private func markSpokenEventStarted(
        _ event: ATHLTHCoachEvent,
        text: String,
        shouldRemember: Bool,
        generation: UUID
    ) {
        guard generation == playbackGeneration,
              !speechPaused,
              latestConfiguration?.enabled == true,
              eventLedger.canDeliver(event)
        else { return }
        eventLedger.didDeliver(event)
        if shouldRemember {
            replayMemory.remember(text, priority: .structuredStep)
            lastCoachMessage = replayMemory.text
        }
    }

    /// Critical local numbers bypass Azure/network latency and do not enter the
    /// generic coaching queue. On a delayed tick only the current number is said.
    func speakCountdownSecond(
        _ number: Int,
        deadline: Date,
        configuration: StrengthAudioCoachConfiguration
    ) {
        guard configuration.enabled, !speechPaused,
              (1...30).contains(number), Date() < deadline else { return }
        priorityCountdownUntil = deadline
        latestConfiguration = configuration
        // Critical local countdown supersedes any queued Azure result.
        playbackGeneration = UUID()
        pendingLocalSpokenEvent = nil
        cueQueue.reset()
        azureSpeech.stop()
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: String(number))
        utterance.voice = ATHLTHCoachPreferredSystemVoice.resolve(
            selectedIdentifier: configuration.voiceIdentifier,
            language: configuration.language
        )
        utterance.rate = Float(min(max(configuration.speechRate, 0.55), 0.65))
        utterance.volume = Float(min(max(configuration.speechVolume, 0.2), 1))
        activateLocalAudio(duck: configuration.duckOtherAudio)
        playLocal(utterance)
    }

    private func deliverNextQueuedCue() {
        guard !synthesizer.isSpeaking,
              !azureSpeech.isBusy,
              let configuration = latestConfiguration,
              configuration.enabled,
              let next = cueQueue.popNext()
        else { return }

        speak(
            english: next.text,
            norwegian: next.text,
            configuration: configuration,
            cueKind: next.event.kind,
            event: next.event
        )
    }

    func stop() {
        suspendPlayback()
        eventLedger.reset()
        customStrengthWorkoutID = nil
        customStrengthSlots = [:]
        replayMemory.reset()
        lastCoachMessage = nil
        speechPaused = false
        latestConfiguration = nil
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didStart utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self,
                  let pending = self.pendingLocalSpokenEvent,
                  ObjectIdentifier(pending.utterance) == utteranceID
            else { return }
            self.pendingLocalSpokenEvent = nil
            self.markSpokenEventStarted(
                pending.event,
                text: pending.text,
                shouldRemember: pending.shouldRemember,
                generation: pending.generation
            )
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let active = self.activeLocalUtterance,
                  ObjectIdentifier(active) == utteranceID else { return }
            self.activeLocalUtterance = nil
            // A very short utterance can finish before its didStart Task
            // executes. Finishing successfully is also playback evidence.
            if let pending = self.pendingLocalSpokenEvent,
               ObjectIdentifier(pending.utterance) == utteranceID {
                self.pendingLocalSpokenEvent = nil
                self.markSpokenEventStarted(
                    pending.event,
                    text: pending.text,
                    shouldRemember: pending.shouldRemember,
                    generation: pending.generation
                )
            }
            guard !self.synthesizer.isSpeaking,
                  !self.azureSpeech.isBusy
            else { return }
            self.localSpeechWatchdog?.cancel()
            self.localSpeechWatchdog = nil
            self.deactivateAudioSession()
            self.deliverNextQueuedCue()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let active = self.activeLocalUtterance,
                  ObjectIdentifier(active) == utteranceID else { return }
            self.activeLocalUtterance = nil
            // Never acknowledge a cue that was cancelled before playback.
            if self.pendingLocalSpokenEvent.map({
                ObjectIdentifier($0.utterance) == utteranceID
            }) == true {
                self.pendingLocalSpokenEvent = nil
            }
            guard !self.synthesizer.isSpeaking,
                  !self.azureSpeech.isBusy
            else { return }
            self.localSpeechWatchdog?.cancel()
            self.localSpeechWatchdog = nil
            self.deactivateAudioSession()
            self.deliverNextQueuedCue()
        }
    }

    // A cancellation for the previous countdown can arrive after the next
    // number starts. Only the current utterance owns the watchdog and lease.
    private func playLocal(_ utterance: AVSpeechUtterance) {
        activeLocalUtterance = utterance
        synthesizer.speak(utterance)
        watchLocalSpeech(utterance)
    }

    /// Reclaim the music ducking lease when iOS omits the TTS delegate
    /// callback after a route change or interruption.
    private func watchLocalSpeech(_ utterance: AVSpeechUtterance) {
        localSpeechWatchdog?.cancel()
        // A missed synthesizer callback should not keep Spotify / Music
        // ducked for a full minute after a short strength announcement.
        // Allow enough time for longer localized descriptions.
        let seconds = min(120, max(18, Double(utterance.speechString.count) / 2.5 + 16))
        localSpeechWatchdog = Task { @MainActor [weak self] in
            for _ in 0..<Int(ceil(seconds / 2)) {
                do { try await Task.sleep(for: .seconds(2)) }
                catch { return }
                guard !Task.isCancelled, let self else { return }
                if !self.synthesizer.isSpeaking && !self.azureSpeech.isBusy {
                    self.activeLocalUtterance = nil
                    self.pendingLocalSpokenEvent = nil
                    self.localSpeechWatchdog = nil
                    self.deactivateAudioSession()
                    self.deliverNextQueuedCue()
                    return
                }
            }
            guard !Task.isCancelled, let self,
                  !self.azureSpeech.isBusy else { return }
            self.activeLocalUtterance = nil
            self.pendingLocalSpokenEvent = nil
            self.synthesizer.stopSpeaking(at: .immediate)
            self.localSpeechWatchdog = nil
            self.deactivateAudioSession()
            self.deliverNextQueuedCue()
        }
    }

    private func activateLocalAudio(duck: Bool) {
        try? ATHLTHSpokenAudioSession.activate(duckOtherAudio: duck, owner: audioOwner)
    }

    private func deactivateAudioSession() {
        ATHLTHSpokenAudioSession
            .deactivate(owner: audioOwner)
    }
}
