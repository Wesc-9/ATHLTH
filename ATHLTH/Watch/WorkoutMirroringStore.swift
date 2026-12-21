import AVFoundation
import Combine
import Foundation
@preconcurrency import HealthKit

@MainActor
enum ATHLTHWatchWorkoutRuntime {
    static var isMirroredWorkoutActive = false
    static var lastMirrorDetectedAt: Date?
}

/// Calendar resume requires the original planned ID and authenticated owner.
/// Older snapshots lacking either field must use the generic live-workout UI.
enum ATHLTHWatchCalendarResumePolicy {
    static func matches(owner: UUID, workoutID: UUID, snapshotOwner: UUID?, snapshotWorkoutID: UUID?, active: Bool) -> Bool {
        active && snapshotOwner == owner && snapshotWorkoutID == workoutID
    }
}

@MainActor
final class WorkoutMirroringStore: NSObject, ObservableObject {
    @Published private(set) var snapshot: WatchWorkoutLiveSnapshot?
    @Published private(set) var connectionText =
        ATHLTHLocalization.choose(
            english: "Waiting for Apple Watch",
            norwegian: "Venter på Apple Watch"
        )
    @Published private(set) var errorMessage: String?
    @Published var isPresentationRequested = false
    @Published private(set) var isUserMinimized = false
    @Published private(set) var liveViewIsVisible = false
    @Published private(set) var presentationGeneration = 0
    @Published private(set) var lastCoachMessage: String?
    @Published private(set) var ghostDisableRequestGeneration = 0
    private var lastSentSharedClockNotice: WatchSharedClockNotice?
    @Published private(set) var backgroundFinishWorkoutID: UUID?
    @Published private(set) var backgroundFinishErrorWorkoutID: UUID?
    private var backgroundFinishTask: Task<Void, Never>?

    /// A remote finish belongs to the store, not to the temporary live view.
    /// Retain the recording lock until the actual Watch completion arrives.
    func beginBackgroundFinish(
        workoutID: UUID,
        stillPending: @escaping @MainActor () -> Bool,
        send: @escaping @MainActor () -> Void
    ) {
        guard backgroundFinishWorkoutID != workoutID, stillPending() else { return }
        backgroundFinishTask?.cancel()
        backgroundFinishWorkoutID = workoutID
        backgroundFinishErrorWorkoutID = nil
        send()
        backgroundFinishTask = Task { @MainActor [weak self] in
            for delay in [3, 7, 10, 15, 10] {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard let self, self.backgroundFinishWorkoutID == workoutID else { return }
                guard stillPending() else {
                    self.backgroundFinishWorkoutID = nil
                    self.backgroundFinishTask = nil
                    return
                }
                send()
            }
            guard let self, self.backgroundFinishWorkoutID == workoutID else { return }
            self.backgroundFinishWorkoutID = nil
            if stillPending() { self.backgroundFinishErrorWorkoutID = workoutID }
            self.backgroundFinishTask = nil
        }
    }

    /// Navigation is immediate, completion remains independently reconciled
    /// by the original recording owner and the app-level result pipeline.
    func requestBackgroundMirroredFinish(
        appSession: AppSessionStore,
        watchConnection: AppleWatchConnectionStore
    ) -> Bool {
        guard appSession.signedIn, let original = snapshot,
              original.accountOwnerID == appSession.profile.userID,
              let startedAt = original.startedAt,
              original.state == .running || original.state == .paused else { return false }
        let owner = appSession.profile.userID
        guard let id = original.universalWorkoutID else {
            // Legacy mirror with no durable identity: only the existing
            // start-scoped mirror transport is safe.
            guard sendCommand(.end) else { return false }
            minimizeWorkout()
            return true
        }
        let matches: @MainActor () -> Bool = { [weak self] in
            guard let self, appSession.signedIn, appSession.profile.userID == owner else { return false }
            guard let current = self.snapshot else { return true }
            return current.accountOwnerID == owner &&
                current.universalWorkoutID == id && current.startedAt == startedAt &&
                self.hasActiveMirroredWorkout
        }
        beginBackgroundFinish(workoutID: id, stillPending: matches) { [weak self] in
            guard matches(), let self else { return }
            if self.snapshot?.state == .running || self.snapshot?.state == .paused {
                _ = self.sendCommand(.end)
            }
            // The Watch validates this stable identity even if the mirror
            // temporarily disconnects. Never send an unscoped fallback.
            if self.snapshot?.state != .ending {
                watchConnection.sendWorkoutCommand(.end, workoutID: id)
            }
        }
        minimizeWorkout()
        return true
    }

    func setAIConversationActive(_ active: Bool) {
        guard aiConversationActive != active else { return }
        aiConversationActive = active
        if active {
            // AI voice owns the phone audio route. Revoke its regular
            // mirrored-coach lease so Watch regains ordinary prompts.
            resetVoiceLease()
            iPhoneAudioCoach.suspendForWatchFallback()
        } else if iPhoneAudioCoachAttached, let snapshot {
            // Align milestones to current progress; old cues must not replay.
            iPhoneAudioCoach.synchronizeOnHandoff(snapshot)
        }
    }

    var mirroredIPhoneCoachAvailable: Bool {
        iPhoneAudioCoachAttached &&
        iPhoneAudioCoach.isEnabled &&
        (snapshot?.kind == .running || snapshot?.kind == .walking ||
         snapshot?.kind == .strength)
    }

    var isIPhoneCoachVoiceOwner: Bool {
        // A mirrored UI may stay visible during pause, finish or AI dialog;
        // none of these grants an unrestricted new speech lease.
        guard !aiConversationActive,
              mirroredIPhoneCoachAvailable,
              mayUseIPhoneAudioOutput,
              snapshot?.watchOwnedAudioCoach != true,
              let state = snapshot?.state,
              state == .running || state == .paused
        else { return false }
        return snapshot?.supportsAudioCoachVoiceLease != true ||
            hasAcknowledgedVoiceLease
    }

    var canReplayMirroredCoachMessage: Bool {
        isIPhoneCoachVoiceOwner &&
        iPhoneAudioCoach.canReplayLastCoachMessage
    }

    func replayMirroredCoachMessage() {
        guard canReplayMirroredCoachMessage else { return }
        iPhoneAudioCoach.replayLastCoachMessage()
    }

    private let healthStore = HKHealthStore()
    private var waitingForFirstSample = false
    private var mirroredSession: HKWorkoutSession?
    private let iPhoneAudioCoach =
        MirroredWorkoutAudioCoach()
    private var aiConversationActive = false
    private var phoneAudioPreference: ATHLTHAudioCoachOutputPreference = .automatic

    private var mayUseIPhoneAudioOutput: Bool {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let external = outputs.contains {
            switch $0.portType {
            case .headphones, .bluetoothA2DP, .bluetoothHFP,
                 .bluetoothLE, .airPlay, .carAudio, .usbAudio:
                return true
            default:
                return false
            }
        }
        return ATHLTHCoachPhoneOutputPolicy.permitsPhone(
            preference: phoneAudioPreference,
            externalOutputAvailable: external
        )
    }

    private var iPhoneAudioCoachPreparedAt:
        Date?
    private var iPhoneAudioCoachAttached =
        false
    private var voiceLeaseGenerationID = UUID()
    private var latestVoiceLeaseRequestID: UUID?
    private var lastVoiceLeaseOfferAt: Date?
    private var voiceLeaseAcknowledgedUntil: Date?
    private var voiceLeaseExpiryTask: Task<Void, Never>?

    private var hasAcknowledgedVoiceLease: Bool {
        guard let voiceLeaseAcknowledgedUntil else {
            return false
        }
        return Date() < voiceLeaseAcknowledgedUntil
    }

    private func resetVoiceLease() {
        voiceLeaseExpiryTask?.cancel()
        voiceLeaseExpiryTask = nil
        voiceLeaseGenerationID = UUID()
        latestVoiceLeaseRequestID = nil
        lastVoiceLeaseOfferAt = nil
        voiceLeaseAcknowledgedUntil = nil
        if !aiConversationActive {
            iPhoneAudioCoach.suspendForWatchFallback()
        }
    }

    private func offerVoiceLeaseIfNeeded(
        for snapshot: WatchWorkoutLiveSnapshot
    ) {
        guard !aiConversationActive,
              iPhoneAudioCoachAttached,
              iPhoneAudioCoach.isEnabled,
              mayUseIPhoneAudioOutput,
              snapshot.watchOwnedAudioCoach != true,
              snapshot.supportsAudioCoachVoiceLease == true,
              snapshot.kind == .running ||
                snapshot.kind == .walking ||
                snapshot.kind == .strength,
              snapshot.state == .running ||
                snapshot.state == .paused ||
                snapshot.state == .preparing,
              let startedAt = snapshot.startedAt,
              let session = mirroredSession
        else {
            return
        }

        let now = Date()
        guard abs(now.timeIntervalSince(snapshot.capturedAt)) <= 4,
              lastVoiceLeaseOfferAt.map({
                  now.timeIntervalSince($0) >= 2
              }) ?? true
        else {
            return
        }

        let requestID = UUID()
        let offer = ATHLTHAudioCoachLeaseOffer(
            generationID: voiceLeaseGenerationID,
            requestID: requestID,
            workoutStartedAt: startedAt,
            issuedAt: now
        )
        guard let payload = try? JSONEncoder().encode(offer) else {
            return
        }

        latestVoiceLeaseRequestID = requestID
        lastVoiceLeaseOfferAt = now
        let originalGeneration = voiceLeaseGenerationID
        Task { @MainActor [weak self] in
            guard let self,
                  self.mirroredSession === session,
                  self.voiceLeaseGenerationID == originalGeneration,
                  self.iPhoneAudioCoachAttached,
                  !self.aiConversationActive else { return }
            try? await session.sendToRemoteWorkoutSession(
                data: payload
            )
        }
    }

    private func receiveVoiceLeaseAcknowledgement(
        _ acknowledgement: ATHLTHAudioCoachLeaseAcknowledgement,
        latestSnapshot: WatchWorkoutLiveSnapshot? = nil
    ) {
        guard !aiConversationActive,
              iPhoneAudioCoachAttached,
              iPhoneAudioCoach.isEnabled,
              mayUseIPhoneAudioOutput,
              mirroredSession != nil,
              acknowledgement.generationID ==
                voiceLeaseGenerationID,
              acknowledgement.requestID ==
                latestVoiceLeaseRequestID,
              let current = latestSnapshot ?? snapshot,
              current.supportsAudioCoachVoiceLease == true,
              current.watchOwnedAudioCoach != true,
              current.state == .running ||
                current.state == .paused ||
                current.state == .preparing,
              let startedAt = current.startedAt,
              abs(startedAt.timeIntervalSince(
                  acknowledgement.workoutStartedAt
              )) <= 1,
              abs(Date().timeIntervalSince(
                  acknowledgement.acknowledgedAt
              )) <= 4
        else {
            return
        }

        let now = Date()
        let remaining = ATHLTHAudioCoachVoiceLease.phoneRemainingTime(
            acknowledgedAt: acknowledgement.acknowledgedAt, now: now
        )
        guard remaining > 0 else { return }
        let wasActive = hasAcknowledgedVoiceLease
        voiceLeaseAcknowledgedUntil = now.addingTimeInterval(remaining)
        voiceLeaseExpiryTask?.cancel()
        let generationID = voiceLeaseGenerationID
        voiceLeaseExpiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled,
                  let self,
                  self.voiceLeaseGenerationID == generationID,
                  !self.hasAcknowledgedVoiceLease
            else { return }
            self.voiceLeaseAcknowledgedUntil = nil
            if !self.aiConversationActive {
                self.iPhoneAudioCoach.suspendForWatchFallback()
            }
        }

        if !wasActive {
            iPhoneAudioCoach.synchronizeOnHandoff(current)
            iPhoneAudioCoach.announcePhoneConnectionIfNeeded(current)
        }
    }

    private func sendSpokenEventReceipt(
        event: ATHLTHCoachEvent,
        startedAt: Date
    ) {
        guard iPhoneAudioCoachAttached,
              hasAcknowledgedVoiceLease,
              let session = mirroredSession,
              let currentStart = snapshot?.startedAt,
              abs(currentStart.timeIntervalSince(startedAt)) <= 1
        else { return }

        let receipt = ATHLTHCoachDeliveryReceipt(
            workoutStartedAt: startedAt,
            eventKind: event.kind,
            eventKey: event.key,
            sentAt: Date()
        )
        guard receipt.isValid(for: currentStart),
              let data = try? JSONEncoder().encode(receipt)
        else { return }

        Task { @MainActor [weak self] in
            guard let self,
                  self.mirroredSession === session,
                  self.iPhoneAudioCoachAttached,
                  self.hasAcknowledgedVoiceLease,
                  self.snapshot?.startedAt.map({
                      abs($0.timeIntervalSince(currentStart)) < 2
                  }) == true else { return }
            try? await session.sendToRemoteWorkoutSession(data: data)
        }
    }

    override init() {
        super.init()
        ATHLTHWorkoutRecordingArbiter.mirror = self

        iPhoneAudioCoach.onLastSpokenCoachMessage = { [weak self] message in
            self?.lastCoachMessage = message
        }
        iPhoneAudioCoach.onSpokenEventAttempt = { [weak self] event, startedAt in
            self?.sendSpokenEventReceipt(
                event: event,
                startedAt: startedAt
            )
        }

        guard ATHLTHDeviceRole
            .supportsDirectAppleWatch
        else {
            return
        }

        healthStore.workoutSessionMirroringStartHandler = { [weak self] session in
            Task { @MainActor [weak self] in
                self?.attach(session)
            }
        }
    }

    func prepareIPhoneAudioCoach(
        _ configuration:
            WatchAudioCoachConfiguration
    ) {
        guard configuration.enabled else {
            clearIPhoneAudioCoach()
            return
        }

        resetVoiceLease()
        phoneAudioPreference = configuration.outputPreference ??
            (configuration.shouldPreferIPhoneAudioWhenReachable
                ? .iPhone : .automatic)
        iPhoneAudioCoach.prepare(
            configuration
        )
        iPhoneAudioCoachPreparedAt =
            Date()
        iPhoneAudioCoachAttached =
            false
    }

    func clearIPhoneAudioCoach() {
        aiConversationActive = false
        resetVoiceLease()
        iPhoneAudioCoach.stop()
        phoneAudioPreference = .automatic
        iPhoneAudioCoachPreparedAt = nil
        iPhoneAudioCoachAttached = false
    }

    var hasActiveMirroredWorkout: Bool {
        guard let state = snapshot?.state else { return false }
        return state == .preparing ||
            state == .running ||
            state == .paused ||
            state == .ending
    }

    func canOpenLiveWorkout(owner: UUID) -> Bool {
        guard let snapshot, snapshot.accountOwnerID == owner else { return false }
        return snapshot.state == .running || snapshot.state == .paused
    }

    func matchesCalendarWorkout(_ workoutID: UUID, owner: UUID) -> Bool {
        ATHLTHWatchCalendarResumePolicy.matches(owner: owner, workoutID: workoutID,
            snapshotOwner: snapshot?.accountOwnerID, snapshotWorkoutID: snapshot?.plannedCalendarSessionID,
            active: snapshot?.state == .running || snapshot?.state == .paused)
    }

    /// Async commands and their errors must belong to the original mirror.
    private func dispatchMirroredCommand(
        _ data: Data,
        using originalSession: HKWorkoutSession
    ) {
        Task { @MainActor [weak self] in
            guard let self,
                  self.mirroredSession === originalSession else { return }
            do {
                try await originalSession.sendToRemoteWorkoutSession(data: data)
            } catch {
                guard self.mirroredSession === originalSession else { return }
                self.publish { self.errorMessage = error.localizedDescription }
            }
        }
    }

    func sendSharedClockNotice(clockID: UUID?, startAt: Date?, endAt: Date?,
                               title: String?, ownerID: UUID, participantStartedAt: Date, roomID: UUID) {
        guard let mirroredSession, let snapshot, snapshot.accountOwnerID == ownerID,
              let startedAt = snapshot.startedAt, let workoutID = snapshot.universalWorkoutID,
              abs(startedAt.timeIntervalSince(participantStartedAt)) <= 90,
              Date().timeIntervalSince(snapshot.capturedAt) <= 20,
              snapshot.state == .running || snapshot.state == .paused else { return }
        let notice = WatchSharedClockNotice(ownerID: ownerID, workoutID: workoutID,
            startedAt: startedAt, sentAt: Date(), clockID: clockID, startAt: startAt,
            endAt: endAt, title: title, roomID: roomID)
        guard let data = try? JSONEncoder().encode(notice) else { return }
        lastSentSharedClockNotice = notice
        Task { @MainActor [weak self] in
            guard let self, self.mirroredSession === mirroredSession else { return }
            try? await mirroredSession.sendToRemoteWorkoutSession(data: data)
        }
    }

    // Best effort only. Never enqueue a reaction or present a connection error
    // for this optional UI effect.
    func sendSharedReactionNotice(emoji: String, ownerID: UUID, participantStartedAt: Date) {
        guard let mirroredSession, let snapshot, snapshot.accountOwnerID == ownerID,
              let startedAt = snapshot.startedAt, let workoutID = snapshot.universalWorkoutID,
              abs(startedAt.timeIntervalSince(participantStartedAt)) <= 90,
              Date().timeIntervalSince(snapshot.capturedAt) <= 20,
              snapshot.state == .running || snapshot.state == .paused else { return }
        let notice = WatchSharedReactionNotice(id: UUID(), ownerID: ownerID, workoutID: workoutID,
                                              startedAt: startedAt, sentAt: Date(), emoji: emoji)
        guard let data = try? JSONEncoder().encode(notice) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.mirroredSession === mirroredSession else { return }
            try? await mirroredSession.sendToRemoteWorkoutSession(data: data)
        }
    }

    @discardableResult
    func sendCommand(
        _ command: WatchWorkoutCommand
    ) -> Bool {
        guard let mirroredSession,
              let snapshot,
              let startedAt = snapshot.startedAt,
              startedAt.timeIntervalSince1970.isFinite,
              snapshot.state == .running || snapshot.state == .paused
        else {
            publish {
                self.errorMessage =
                    ATHLTHLocalization.choose(
                        english:
                            "The mirrored Apple Watch workout is reconnecting.",
                        norwegian:
                            "Den speilede Apple Watch-økten kobler til på nytt."
                    )
            }
            return false
        }

        guard let data = try? JSONEncoder().encode(
            WatchWorkoutMirrorCommand(
                command: command,
                workoutStartedAt: startedAt,
                universalWorkoutID: snapshot.universalWorkoutID
            )
        ) else {
            return false
        }

        dispatchMirroredCommand(data, using: mirroredSession)

        return true
    }

    /// Continue the SAME HealthKit workout on the reversed A–B route.
    /// An explicit workout start token prevents stale mirror commands
    /// redirecting a newer session after Watch reconnect.
    @discardableResult
    func requestRunBackToStart() -> Bool {
        guard let mirroredSession,
              let snapshot,
              snapshot.routeCanReturnToStart == true,
              let startedAt = snapshot.startedAt,
              hasActiveMirroredWorkout else {
            publish {
                self.errorMessage = ATHLTHLocalization.choose(
                    english: "Return guidance is available near the end of the planned route.",
                    norwegian: "Returveiledning er tilgjengelig når du nærmer deg slutten av ruten."
                )
            }
            return false
        }

        guard let data = try? JSONEncoder().encode(
            WatchWorkoutMirrorCommand(
                command: .returnToStart,
                workoutStartedAt: startedAt,
                universalWorkoutID: snapshot.universalWorkoutID
            )
        ) else { return false }

        dispatchMirroredCommand(data, using: mirroredSession)
        return true
    }

    /// Advance only the currently shown running phase in the same Watch workout.
    /// A reconnect or double tap cannot turn one request into two skipped phases.
    @discardableResult
    func advanceRunningStep(expectedIndex: Int, startedAt: Date?, startMain: Bool = false) -> Bool {
        guard let mirroredSession,
              let startedAt,
              hasActiveMirroredWorkout,
              snapshot?.state == .running,
              snapshot?.runningStepIndex == expectedIndex,
              snapshot?.runningManualAdvanceRequired == true
        else { return false }

        guard let data = try? JSONEncoder().encode(
            WatchWorkoutMirrorCommand(
                command: .advanceRunningStep,
                workoutStartedAt: startedAt,
                expectedRunningStepIndex: expectedIndex,
                startMainAfterWarmup: startMain,
                universalWorkoutID: snapshot?.universalWorkoutID
            )
        ) else { return false }

        dispatchMirroredCommand(data, using: mirroredSession)
        return true
    }

    @discardableResult
    func sendTreadmillInclinePercent(
        _ percent: Double
    ) -> Bool {
        guard let mirroredSession,
              let snapshot, let startedAt = snapshot.startedAt,
              snapshot.kind == .running,
              snapshot.state == .running || snapshot.state == .paused,
              percent.isFinite else {
            publish {
                self.errorMessage =
                    ATHLTHLocalization.choose(
                        english: "The Watch workout is unavailable for this change.",
                        norwegian: "Watch-økten er ikke tilgjengelig for denne endringen."
                    )
            }
            return false
        }

        let value =
            min(
                max(
                    (percent * 2).rounded() / 2,
                    0
                ),
                20
            )

        guard let data = try? JSONEncoder().encode(
            WatchWorkoutMirrorCommand(
                command: .setTreadmillIncline,
                treadmillInclinePercent: value,
                workoutStartedAt: startedAt,
                universalWorkoutID: snapshot.universalWorkoutID
            )
        ) else {
            return false
        }

        dispatchMirroredCommand(data, using: mirroredSession)

        return true
    }

    @discardableResult
    func sendTreadmillTargetPaceSecondsPerKilometer(_ seconds: Double) -> Bool {
        guard let mirroredSession, let startedAt = snapshot?.startedAt,
              snapshot?.kind == .running,
              seconds.isFinite, (120...1200).contains(seconds),
              let data = try? JSONEncoder().encode(WatchWorkoutMirrorCommand(
                  command: .setTreadmillTargetPace,
                  treadmillTargetPaceSecondsPerKilometer: seconds,
                  workoutStartedAt: startedAt,
                  universalWorkoutID: snapshot?.universalWorkoutID
              )) else { return false }
        dispatchMirroredCommand(data, using: mirroredSession)
        return true
    }

    /// Send a genuine athlete-entered belt-speed choice to the Watch.
    /// The workout start token prevents stale commands changing a new session.
    @discardableResult
    func sendTreadmillBeltSpeedKilometersPerHour(_ speed: Double) -> Bool {
        guard let mirroredSession, let startedAt = snapshot?.startedAt,
              snapshot?.kind == .running,
              snapshot?.treadmillInclinePercent != nil,
              speed.isFinite, (0.1...30).contains(speed),
              let data = try? JSONEncoder().encode(WatchWorkoutMirrorCommand(
                  command: .setTreadmillBeltSpeed,
                  manualBeltSpeedKilometersPerHour: speed,
                  workoutStartedAt: startedAt,
                  universalWorkoutID: snapshot?.universalWorkoutID
              )) else { return false }
        dispatchMirroredCommand(data, using: mirroredSession)
        return true
    }

    /// Append interval steps without creating another HealthKit session.
    /// The Watch validates the startedAt token and performs the append.
    /// This returns only whether the command could be sent, not an ACK.
    @discardableResult
    func appendRunningWorkout(
        _ template: RunningWorkoutTemplate,
        startNow: Bool
    ) -> Bool {
        guard snapshot?.kind == .running else { return false }
        return appendEndurancePart(watchRunningWorkoutTransfer(from: template), startNow: startNow)
    }

    @discardableResult
    func appendWalkingPart(durationSeconds: Double?, distanceMeters: Double?) -> Bool {
        guard snapshot?.kind == .walking,
              let transfer = ATHLTHRunningWorkoutAppendPolicy.walkingPart(
                durationSeconds: durationSeconds, distanceMeters: distanceMeters
              ) else { return false }
        return appendEndurancePart(transfer, startNow: false)
    }

    @discardableResult
    func beginLiveExerciseTransition() -> Bool {
        guard let mirroredSession, let snapshot, let startedAt = snapshot.startedAt,
              hasActiveMirroredWorkout, snapshot.state == .running,
              snapshot.supportsLiveExerciseTransition == true,
              let data = try? JSONEncoder().encode(WatchWorkoutMirrorCommand(
                command: .appendRunningWorkout, workoutStartedAt: startedAt,
                beginLiveExerciseTransition: true,
                expectedRunningStepIndex: snapshot.runningStepIndex ?? 0,
                universalWorkoutID: snapshot.universalWorkoutID
              )) else { return false }
        dispatchMirroredCommand(data, using: mirroredSession)
        return true
    }

    @discardableResult
    func queueFreeExerciseAfterTransition() -> Bool {
        guard let snapshot, snapshot.liveExerciseTransitionActive == true,
              snapshot.runningNextStepTitle == nil else { return false }
        let step = ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(walking: snapshot.kind == .walking)
        return appendEndurancePart(WatchRunningWorkoutTransfer(title: step.title, steps: [step]), startNow: false)
    }

    private func appendEndurancePart(_ transfer: WatchRunningWorkoutTransfer, startNow: Bool) -> Bool {
        guard hasActiveMirroredWorkout,
              let snapshot,
              ATHLTHRunningWorkoutAppendPolicy.supportsLiveAppend(snapshot.kind),
              snapshot.state == .running,
              let startedAt = snapshot.startedAt,
              let mirroredSession else { return false }

        // A transition remains open until the athlete explicitly starts next.
        let startNow = snapshot.liveExerciseTransitionActive == true ? false : startNow
        // An active structured step must be queued, never replaced.
        guard ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: snapshot.runningStepTitle != nil,
            startNow: startNow,
            steps: transfer.steps
        ) else { return false }

        let command = WatchWorkoutMirrorCommand(
            command: .appendRunningWorkout,
            workoutStartedAt: startedAt,
            runningWorkoutToAppend: transfer,
            runningWorkoutStartImmediately: startNow,
            commandID: UUID(),
            universalWorkoutID: snapshot.universalWorkoutID
        )
        guard let data = try? JSONEncoder().encode(command) else {
            return false
        }

        dispatchMirroredCommand(data, using: mirroredSession)
        return true
    }

    func liveViewDidAppear() {
        liveViewIsVisible = true
    }

    func liveViewDidDisappear() {
        liveViewIsVisible = false
    }

    func presentWorkout() {
        guard snapshot != nil else {
            return
        }

        isUserMinimized = false
        presentationGeneration &+= 1
        isPresentationRequested = true
    }

    func minimizeWorkout() {
        guard hasActiveMirroredWorkout else {
            return
        }

        isUserMinimized = true
        isPresentationRequested = false
        liveViewIsVisible = false
    }

    func dismissSummary() {
        guard !hasActiveMirroredWorkout else { return }

        ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive = false
        clearIPhoneAudioCoach()

        publish {
            self.isPresentationRequested = false
            self.isUserMinimized = false
            self.liveViewIsVisible = false
            self.snapshot = nil
            self.errorMessage = nil
            self.connectionText =
                ATHLTHLocalization.choose(
                    english: "Waiting for Apple Watch",
                    norwegian: "Venter på Apple Watch"
                )
        }
    }

    private func attach(_ session: HKWorkoutSession) {
        // A reconnected Watch session can reuse its own last measured data.
        // A different workout must never inherit cached heart rate, calories
        // or distance from the previous session while awaiting live samples.
        let incomingKind = workoutKind(
            for: session.workoutConfiguration.activityType
        )
        let sameHealthKitSession = mirroredSession === session
        let previousCapturedAt = snapshot?.capturedAt
        let mayAttachPreparedCoach =
            ATHLTHMirroredAudioCoachSessionPolicy.mayAttachPreparedCoach(
                preparedAt: iPhoneAudioCoachPreparedAt,
                previousCapturedAt: previousCapturedAt,
                isSameHealthKitSession: sameHealthKitSession,
                now: Date()
            )
        let carry = ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: snapshot,
            newKind: incomingKind,
            newStartedAt: session.startDate,
            sameHealthKitSession: sameHealthKitSession
        )
        let previous = carry ? snapshot : nil
        if !sameHealthKitSession {
            // Revoke the previous original workout's temporary voice lease
            // BEFORE attaching the replacement. A fast second run cannot
            // inherit a 4.5-second lease or pending acknowledgement.
            resetVoiceLease()
        }

        session.delegate = self
        mirroredSession = session
        ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive = true
        ATHLTHWatchWorkoutRuntime.lastMirrorDetectedAt = Date()

        let attachedState = ATHLTHWorkoutMirrorStatePolicy.state(for: session.state)
        let initialSnapshot: WatchWorkoutLiveSnapshot
        if let previous {
            // Keep the exact recording ID, interval, owner and measurement timestamp.
            initialSnapshot = ATHLTHWorkoutMirrorContinuity.applyingState(
                attachedState, startedAt: session.startDate, to: previous
            ) ?? previous
        } else {
            waitingForFirstSample = true
            initialSnapshot = WatchWorkoutLiveSnapshot(
                kind: incomingKind, state: attachedState, startedAt: session.startDate,
                capturedAt: Date(), elapsedTime: 0, heartRate: 0, activeCalories: 0,
                distanceMeters: 0, averageHeartRate: nil, maxHeartRate: nil, routePointCount: 0
            )
        }

        if mayAttachPreparedCoach {
            iPhoneAudioCoachAttached = true
            offerVoiceLeaseIfNeeded(for: initialSnapshot)
        } else {
            // No authenticated preparation for THIS Watch recording:
            // Watch owns speech and old iPhone Coach settings are discarded.
            clearIPhoneAudioCoach()
        }

        publish {
            self.snapshot = initialSnapshot
            // Reattaching the same live recording must not close an
            // existing cover or override the athlete's minimize decision.
            if !carry {
                self.liveViewIsVisible = false
                self.isUserMinimized = false
            }
            self.connectionText =
                ATHLTHLocalization.choose(
                    english: "Live from Apple Watch",
                    norwegian: "Direkte fra Apple Watch"
                )
            self.errorMessage = nil
            if !carry { self.presentationGeneration &+= 1 }
            self.isPresentationRequested = !self.isUserMinimized
        }
    }

    private func handle(_ incoming: [Data]) {
        var snapshots: [WatchWorkoutLiveSnapshot] = []
        var invitations: [ATHLTHAudioCoachMirrorInvitation] = []
        var strengthCues: [ATHLTHStrengthMirroredCoachCue] = []
        var receipts: [ATHLTHCoachDeliveryReceipt] = []
        var acknowledgements: [ATHLTHAudioCoachLeaseAcknowledgement] = []
        var ghostDisableRequests: [ATHLTHGhostDisableDuringWorkout] = []
        var sharedClockExits: [WatchSharedClockExitRequest] = []

        // Decode the whole batch before acting on receipts or lease acks.
        // HealthKit can deliver these alongside the first snapshot for a
        // workout, while the cached snapshot still describes another state.
        for data in incoming {
            if let request = try? JSONDecoder().decode(WatchSharedClockExitRequest.self, from: data) {
                sharedClockExits.append(request)
                continue
            }
            if let cue = try? JSONDecoder().decode(
                ATHLTHStrengthMirroredCoachCue.self, from: data
            ) {
                strengthCues.append(cue)
                continue
            }
            if let invitation = try? JSONDecoder().decode(
                ATHLTHAudioCoachMirrorInvitation.self, from: data
            ) {
                invitations.append(invitation)
                continue
            }
            if let command = try? JSONDecoder().decode(
                ATHLTHGhostDisableDuringWorkout.self, from: data
            ) {
                ghostDisableRequests.append(command)
                continue
            }
            if let receipt = try? JSONDecoder().decode(
                ATHLTHCoachDeliveryReceipt.self,
                from: data
            ) {
                receipts.append(receipt)
                continue
            }

            if let acknowledgement = try? JSONDecoder().decode(
                ATHLTHAudioCoachLeaseAcknowledgement.self,
                from: data
            ) {
                acknowledgements.append(acknowledgement)
                continue
            }

            if let decoded = try? JSONDecoder().decode(
                WatchWorkoutLiveSnapshot.self,
                from: data
            ) {
                snapshots.append(decoded)
            }
        }

        let latestSnapshot = ATHLTHWorkoutMirrorContinuity.latestSnapshot(
            in: snapshots, current: snapshot, waitingForFirstSample: waitingForFirstSample
        )
        if latestSnapshot != nil { waitingForFirstSample = false }
        // Receipts may arrive independently. Reject batches containing only
        // stale/foreign snapshots before they affect voice ownership.
        guard snapshots.isEmpty || latestSnapshot != nil else { return }

        let currentStart = latestSnapshot?.startedAt ?? snapshot?.startedAt
        if let issued = lastSentSharedClockNotice, let current = latestSnapshot ?? snapshot,
           current.state == .running || current.state == .paused,
           let request = sharedClockExits.last(where: {
               $0.matches(issued, owner: current.accountOwnerID, workout: current.universalWorkoutID, start: currentStart)
           }) {
            // Record the exact room/action before any phone interval boundary
            // can advance. The existing live strip retries server cancellation.
            SharedWorkoutClockExit.record(request.clockID, roomID: request.roomID, userID: request.ownerID)
        }

        // A workout started directly on Watch has no iPhone-prepared coach.
        // Accept its settings only from the same active HealthKit mirror,
        // after validating the session, live ownership and message freshness.
        if !iPhoneAudioCoachAttached,
           let current = latestSnapshot ?? snapshot,
           mirroredSession != nil,
           current.supportsAudioCoachVoiceLease == true,
           current.watchOwnedAudioCoach == false,
           current.state == .running || current.state == .paused ||
               current.state == .preparing,
           let invitation = invitations.last(where: {
               $0.isValid(for: current.startedAt)
           }) {
            resetVoiceLease()
            phoneAudioPreference = invitation.configuration.outputPreference ??
                .automatic
            iPhoneAudioCoach.prepare(invitation.configuration)
            iPhoneAudioCoachPreparedAt = Date()
            iPhoneAudioCoachAttached = true
        }

        // Never keep an old claim after the headphones/selected phone route
        // disappear. Watch will reclaim its local voice when the lease expires.
        if iPhoneAudioCoachAttached, !mayUseIPhoneAudioOutput,
           hasAcknowledgedVoiceLease {
            resetVoiceLease()
        }

        if ghostDisableRequests.contains(where: {
            $0.isValid(workoutStart: currentStart)
        }) {
            publish { self.ghostDisableRequestGeneration &+= 1 }
        }

        // Record Watch speech before handling the snapshot: otherwise the
        // iPhone could speak the same structured step while taking ownership.
        if iPhoneAudioCoachAttached {
            for receipt in receipts {
                if let verifiedStart =
                    ATHLTHCoachReceiptAcceptance.verifiedWorkoutStart(
                        for: receipt,
                        latestSnapshot: latestSnapshot,
                        previousSnapshot: snapshot
                    ) {
                    iPhoneAudioCoach.recordWatchSpokenEvent(
                        receipt,
                        verifiedWorkoutStart: verifiedStart
                    )
                }
            }
        }

        for acknowledgement in acknowledgements {
            receiveVoiceLeaseAcknowledgement(
                acknowledgement,
                latestSnapshot: latestSnapshot
            )
        }

        // Acknowledgement and Watch cues may arrive in the same batch.
        // Never play a cue from an earlier workout or without a live lease.
        if let current = latestSnapshot ?? snapshot,
           current.kind == .strength,
           current.watchOwnedAudioCoach == false,
           current.supportsAudioCoachVoiceLease == true,
           current.state == .running || current.state == .paused,
           let startedAt = current.startedAt,
           iPhoneAudioCoachAttached,
           hasAcknowledgedVoiceLease,
           mayUseIPhoneAudioOutput,
           !aiConversationActive {
            for cue in strengthCues where cue.isValid(for: startedAt) {
                iPhoneAudioCoach.handleMirroredStrengthCue(
                    cue, verifiedWorkoutStart: startedAt
                )
            }
        }

        guard let latestSnapshot else {
            if let current = snapshot {
                offerVoiceLeaseIfNeeded(for: current)
            }
            return
        }

        if iPhoneAudioCoachAttached {
            if latestSnapshot.watchOwnedAudioCoach == true {
                // A new Watch-owned workout (including Ghost) revokes the
                // iPhone voice lease immediately. No dual AirPods speeches.
                resetVoiceLease()
            } else if aiConversationActive {
                // Already muted when AI conversation began. Never deactivate
                // the audio session again while AI uses the microphone.
            } else if latestSnapshot.supportsAudioCoachVoiceLease != true {
                // Preserve the pre-lease phone speech path while the
                // paired Watch app is still on an older build.
                iPhoneAudioCoach.handle(latestSnapshot)
            } else {
                if hasAcknowledgedVoiceLease {
                    iPhoneAudioCoach.handle(latestSnapshot)
                } else {
                    iPhoneAudioCoach.suspendForWatchFallback()
                }
                offerVoiceLeaseIfNeeded(for: latestSnapshot)
            }
        }

        publish {
            self.snapshot = latestSnapshot
            self.connectionText =
                latestSnapshot.state == .completed
                    ? ATHLTHLocalization.choose(
                        english:
                            "Workout completed",
                        norwegian:
                            "Økt fullført"
                    )
                    : latestSnapshot.state == .failed
                        ? ATHLTHLocalization.choose(
                            english:
                                "Workout connection ended",
                            norwegian:
                                "Økttilkoblingen ble avsluttet"
                        )
                        : ATHLTHLocalization.choose(
                            english:
                                "Live from Apple Watch",
                            norwegian:
                                "Direkte fra Apple Watch"
                        )
            if latestSnapshot.state == .completed ||
                latestSnapshot.state == .failed {
                // The Watch is authoritative for workout state. Once it says
                // the workout has ended, stop presenting the frozen live UI
                // immediately. Keep the completed snapshot in memory long
                // enough for the result/review pipeline to reconcile it.
                self.isPresentationRequested = false
                self.liveViewIsVisible = false
            } else if !self.isUserMinimized {
                self.isPresentationRequested = true
            }
        }

        if latestSnapshot.state == .ending ||
            latestSnapshot.state == .completed ||
            latestSnapshot.state == .failed {
            // ActivityKit must be notified by the session owner even when
            // AppRootView is suspended and its onChange observer is absent.
            ATHLTHSurfaceCoordinator.syncLiveActivity(with: latestSnapshot)
        }

        if latestSnapshot.state == .completed ||
            latestSnapshot.state == .failed {
            mirroredSession = nil
            ATHLTHWatchWorkoutRuntime
                .isMirroredWorkoutActive =
                false
            ATHLTHWatchWorkoutRuntime
                .lastMirrorDetectedAt =
                Date()
        }
    }

    /// An explicit inactive Watch response also ends a stale live mirror.
    /// Ignore inactive messages from before this workout started.
    func reconcileInactiveWatchActivity(_ activity: WatchWorkoutActivityState) {
        guard var current = snapshot, hasActiveMirroredWorkout else { return }
        let discarded = ATHLTHWorkoutMirrorContinuity.acceptsDiscardedWatchActivity(snapshot: current, activity: activity)
        guard discarded || (activity.discardedWorkoutID == nil &&
              ATHLTHWorkoutMirrorContinuity.acceptsInactiveWatchActivity(snapshot: current, activity: activity)) else { return }
        // Activity state proves the Watch is no longer recording, not that
        // the final HealthKit workout was persisted. Do not turn a pending
        // mirror into a completed workout or accidentally finish the
        // corresponding iPhone strength log before its Watch result.
        current.state = discarded ? .failed : ATHLTHWorkoutMirrorContinuity.stateAfterInactiveWatchActivity(current)
        current.capturedAt = max(current.capturedAt, activity.updatedAt)
        snapshot = current
        connectionText = discarded
            ? ATHLTHLocalization.choose(english: "Workout discarded", norwegian: "Økten er forkastet")
            : ATHLTHLocalization.choose(english: "Finishing Apple Watch workout", norwegian: "Avslutter Apple Watch-økt")
        // Ending also dismisses the exact matching Live Activity so that
        // the lock screen never shows a workout timer still running.
        ATHLTHSurfaceCoordinator.syncLiveActivity(with: current)
        mirroredSession = nil
        isPresentationRequested = false
        liveViewIsVisible = false
        ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive = false
        ATHLTHWatchWorkoutRuntime.lastMirrorDetectedAt = Date()
        clearIPhoneAudioCoach()
    }

    func reconcileCompletedWatchWorkout(
        _ result: WatchWorkoutResult
    ) {
        guard var snapshot,
              ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
                snapshot: snapshot, kind: result.kind,
                startedAt: result.startedAt, endedAt: result.endedAt,
                strengthWorkoutID: result.strengthSnapshot?.workoutID,
                universalWorkoutID: result.universalWorkoutID
              )
        else {
            return
        }

        snapshot.state = .completed
        snapshot.capturedAt = Date()
        snapshot.elapsedTime = ATHLTHWorkoutMirrorContinuity.completionMetric(
            result.duration, fallback: snapshot.elapsedTime
        )
        snapshot.heartRate = ATHLTHWorkoutMirrorContinuity.completionHeartRate(
            result.averageHeartRate, fallback: snapshot.heartRate
        ) ?? 0
        snapshot.activeCalories = max(
            ATHLTHWorkoutMirrorContinuity.completionMetric(result.activeCalories),
            ATHLTHWorkoutMirrorContinuity.completionMetric(snapshot.activeCalories)
        )
        snapshot.distanceMeters = max(
            ATHLTHWorkoutMirrorContinuity.completionMetric(result.distanceMeters),
            ATHLTHWorkoutMirrorContinuity.completionMetric(snapshot.distanceMeters)
        )
        snapshot.averageHeartRate = ATHLTHWorkoutMirrorContinuity.completionHeartRate(
            result.averageHeartRate, fallback: snapshot.averageHeartRate
        )
        snapshot.maxHeartRate = ATHLTHWorkoutMirrorContinuity.completionHeartRate(
            result.maxHeartRate, fallback: snapshot.maxHeartRate
        )
        snapshot.routePointCount = max(0, max(result.routePointCount, snapshot.routePointCount))

        if iPhoneAudioCoachAttached {
            if !aiConversationActive &&
               snapshot.watchOwnedAudioCoach != true &&
               (snapshot.supportsAudioCoachVoiceLease != true ||
                hasAcknowledgedVoiceLease) {
                iPhoneAudioCoach.handle(snapshot)
            }
            resetVoiceLease()
            iPhoneAudioCoachAttached =
                false
            iPhoneAudioCoachPreparedAt =
                nil
        }

        self.snapshot = snapshot
        ATHLTHSurfaceCoordinator.syncLiveActivity(with: snapshot)
        mirroredSession = nil
        connectionText =
            ATHLTHLocalization.choose(
                english:
                    "Workout completed",
                norwegian:
                    "Økt fullført"
            )
        isPresentationRequested = false
        liveViewIsVisible = false
        ATHLTHWatchWorkoutRuntime
            .isMirroredWorkoutActive = false
        ATHLTHWatchWorkoutRuntime
            .lastMirrorDetectedAt = Date()
    }

    private func workoutKind(
        for activityType: HKWorkoutActivityType
    ) -> WatchWorkoutKind {
        switch activityType {
        case .running:
            return .running
        case .walking:
            return .walking
        case .traditionalStrengthTraining:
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


    private func publish(_ changes: () -> Void) {
        changes()
    }
}

extension WorkoutMirroringStore: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        let rawState = toState.rawValue
        let startedAt = workoutSession.startDate
        let sessionID = ObjectIdentifier(workoutSession)

        Task { @MainActor [weak self] in
            guard let self,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: self.mirroredSession.map(ObjectIdentifier.init),
                      incomingSession: sessionID
                  ),
                  let sessionState = HKWorkoutSessionState(rawValue: rawState)
            else {
                return
            }

            let newState = ATHLTHWorkoutMirrorStatePolicy.state(for: sessionState)

            guard self.mirroredSession?.state == sessionState,
                  let current = self.snapshot,
                  let snapshot = ATHLTHWorkoutMirrorContinuity.applyingState(
                    newState, startedAt: startedAt, to: current
                  ) else { return }

            self.snapshot = snapshot
            if newState == .ending ||
                newState == .completed || newState == .failed {
                ATHLTHSurfaceCoordinator.syncLiveActivity(with: snapshot)
            }

            if self.iPhoneAudioCoachAttached {
                if !self.aiConversationActive &&
                   snapshot.watchOwnedAudioCoach != true &&
                   (snapshot.supportsAudioCoachVoiceLease != true ||
                    self.hasAcknowledgedVoiceLease) {
                    self.iPhoneAudioCoach.handle(snapshot)
                }
                self.offerVoiceLeaseIfNeeded(for: snapshot)
            }

            self.connectionText =
                newState == .ending
                    ? ATHLTHLocalization.choose(
                        english: "Saving Apple Watch workout",
                        norwegian: "Lagrer Apple Watch-økten"
                    )
                    : newState == .completed
                        ? ATHLTHLocalization.choose(
                            english: "Workout completed",
                            norwegian: "Økt fullført"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Live from Apple Watch",
                            norwegian: "Direkte fra Apple Watch"
                        )
            if newState == .completed ||
                newState == .failed {
                self.isPresentationRequested = false
                self.liveViewIsVisible = false
            } else if !self.isUserMinimized {
                self.isPresentationRequested = true
            }

            if newState == .completed {
                self.mirroredSession = nil
                ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive = false
            }
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didFailWithError error: Error
    ) {
        let message = error.localizedDescription
        let sessionID = ObjectIdentifier(workoutSession)

        Task { @MainActor [weak self] in
            guard let self,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: self.mirroredSession.map(ObjectIdentifier.init),
                      incomingSession: sessionID
                  )
            else { return }

            self.errorMessage = message

            if var snapshot = self.snapshot {
                snapshot.state = .failed
                self.snapshot = snapshot
            }

            self.connectionText =
                ATHLTHLocalization.choose(
                    english: "Mirroring error",
                    norwegian: "Feil ved speiling"
                )
            if !self.isUserMinimized {
                self.isPresentationRequested = true
            }
            self.clearIPhoneAudioCoach()
            ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive = false
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didReceiveDataFromRemoteWorkoutSession data: [Data]
    ) {
        let sessionID = ObjectIdentifier(workoutSession)
        Task { @MainActor [weak self] in
            guard let self,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: self.mirroredSession.map(ObjectIdentifier.init),
                      incomingSession: sessionID
                  )
            else { return }
            self.handle(data)
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didDisconnectFromRemoteDeviceWithError error: Error?
    ) {
        let message = error?.localizedDescription
        let sessionID = ObjectIdentifier(workoutSession)

        Task { @MainActor [weak self] in
            guard let self,
                  ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                      activeSession: self.mirroredSession.map(ObjectIdentifier.init),
                      incomingSession: sessionID
                  )
            else { return }

            self.mirroredSession = nil
            self.clearIPhoneAudioCoach()
            ATHLTHWatchWorkoutRuntime
                .lastMirrorDetectedAt =
                Date()
            self.connectionText =
                ATHLTHLocalization.choose(
                    english: "Reconnecting to Apple Watch",
                    norwegian: "Kobler til Apple Watch på nytt"
                )

            if let message {
                self.errorMessage = message
            }
        }
    }
}
