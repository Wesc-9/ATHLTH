import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// Native iOS audio-route control used while a workout is active.
///
/// AVRoutePickerView is intentionally used instead of a custom Bluetooth
/// selector. It lets iOS own AirPods/AirPlay routing and keeps ATHLTH aligned
/// with the route the user actually selected.
struct ATHLTHAudioRouteControl: View {
    var compact: Bool = false

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    Color.white.opacity(
                        compact ? 0.88 : 0.92
                    )
                )
                .overlay {
                    Circle()
                        .stroke(
                            Color.black.opacity(0.05),
                            lineWidth: 0.8
                        )
                }

            ATHLTHSystemAudioRoutePicker()
                .frame(
                    width: compact ? 26 : 28,
                    height: compact ? 26 : 28
                )
        }
        .frame(
            width: compact ? 39 : 43,
            height: compact ? 39 : 43
        )
        .contentShape(Circle())
        .accessibilityElement(
            children: .combine
        )
        .accessibilityLabel(
            ATHLTHLocalization.choose(
                english: "Audio output",
                norwegian: "Lydutgang"
            )
        )
        .accessibilityHint(
            ATHLTHLocalization.choose(
                english:
                    "Choose where ATHLTH Audio Coach is played.",
                norwegian:
                    "Velg hvor ATHLTH Audio Coach skal spilles."
            )
        )
    }
}

private struct ATHLTHSystemAudioRoutePicker:
    UIViewRepresentable
{
    func makeUIView(
        context: Context
    ) -> AVRoutePickerView {
        let picker =
            AVRoutePickerView(
                frame: .zero
            )
        picker.prioritizesVideoDevices =
            false
        picker.tintColor =
            UIColor.label
        picker.activeTintColor =
            UIColor(
                ATHLTHTheme.accentDeep
            )
        return picker
    }

    func updateUIView(
        _ picker: AVRoutePickerView,
        context: Context
    ) {
        picker.tintColor =
            UIColor.label
        picker.activeTintColor =
            UIColor(
                ATHLTHTheme.accentDeep
            )
    }
}

/// Ignore AVAudioSession route changes caused by our own category/mix
/// restoration. React only when hardware or the selected route changed;
/// otherwise .notifyOthersOnDeactivation can trigger a restore loop.
enum ATHLTHCoachMusicRouteRestorePolicy {
    static func shouldRetryAfterRouteChange(
        _ reason: AVAudioSession.RouteChangeReason?
    ) -> Bool {
        switch reason {
        case .newDeviceAvailable, .oldDeviceUnavailable,
             .routeConfigurationChange, .override:
            return true
        default:
            return false
        }
    }
}

@MainActor
enum ATHLTHSpokenAudioSession {
    // Several independent speakers can coexist: a Watch mirror, local phone
    // workout, strength coach and Azure fallback. One speaker must never
    // unduck another speaker's active cue. Owners identify an active voice,
    // not a workout; only release your own lease.
    private struct AudioChoice {
        let duck: Bool
        let mute: Bool
    }
    private static var owners: [String: AudioChoice] = [:]
    private static var revision = 0
    private static var delayedRestoreTask: Task<Void, Never>?
    private static var ownerExpiryTasks: [String: Task<Void, Never>] = [:]
    private static var ownerGenerations: [String: UUID] = [:]
    private static var routeObserver: NSObjectProtocol?
    private static var interruptionObserver: NSObjectProtocol?

    /// iOS may decline deactivation while AirPods / Spotify change routes.
    /// Keep a retry trigger registered for as long as a voice is ever used.
    private static func installRestorationObserversIfNeeded() {
        if routeObserver == nil {
            routeObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: AVAudioSession.sharedInstance(),
                queue: .main
            ) { event in
                let reason = (event.userInfo?[
                    AVAudioSessionRouteChangeReasonKey
                ] as? UInt).flatMap {
                    AVAudioSession.RouteChangeReason(rawValue: $0)
                }
                guard ATHLTHCoachMusicRouteRestorePolicy
                    .shouldRetryAfterRouteChange(reason)
                else { return }
                Task { @MainActor in
                    // Don't reconfigure active speech when AirPods switch
                    // routes; iOS owns the device change. After the last
                    // voice is gone we retry returning music ownership.
                    guard owners.isEmpty else { return }
                    restoreIfIdle(generation: revision)
                }
            }
        }
        if interruptionObserver == nil {
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: AVAudioSession.sharedInstance(),
                queue: .main
            ) { event in
                // Do not race Apple's interruption start. Retry after it ends.
                guard let raw = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      AVAudioSession.InterruptionType(rawValue: raw) == .ended
                else { return }
                Task { @MainActor in
                    guard owners.isEmpty else { return }
                    restoreIfIdle(generation: revision)
                }
            }
        }
    }

    static func activate(
        duckOtherAudio: Bool,
        muteOtherAudio: Bool = false,
        owner: String = "legacy"
    ) throws {
        installRestorationObserversIfNeeded()
        let session = AVAudioSession.sharedInstance()
        delayedRestoreTask?.cancel()
        delayedRestoreTask = nil

        let previous = owners[owner]
        owners[owner] = AudioChoice(
            duck: duckOtherAudio,
            mute: muteOtherAudio
        )

        do {
            try configure(session)
            revision += 1
            ownerExpiryTasks[owner]?.cancel()
            let generation = UUID()
            ownerGenerations[owner] = generation
            // A system speech delegate can occasionally fail to return
            // after a route change. A short cue cannot own ducking forever.
            ownerExpiryTasks[owner] = Task { @MainActor in
                try? await Task.sleep(for: .seconds(120))
                guard !Task.isCancelled,
                      ownerGenerations[owner] == generation
                else { return }
                deactivate(owner: owner)
            }
        } catch {
            if let previous {
                owners[owner] = previous
            } else {
                owners.removeValue(forKey: owner)
            }
            if owners.isEmpty {
                try? session.setActive(
                    false,
                    options: .notifyOthersOnDeactivation
                )
            }
            throw error
        }
    }

    private static func configure(_ session: AVAudioSession) throws {
        // "Pause other audio" is a deliberate alternative to ducking.
        // Removing mixWithOthers lets iOS interrupt music while Coach speaks.
        // On release, notifyOthersOnDeactivation invites music to resume.
        let hasMute = owners.values.contains { $0.mute }
        var options: AVAudioSession.CategoryOptions =
            hasMute ? [] : [.mixWithOthers]
        if !hasMute && owners.values.contains(where: { $0.duck }) {
            options.insert(.duckOthers)
        }

        // Spoken-audio mode can classify Spotify as interruptible spoken
        // content and pause it *after* the coach finishes. Always use the
        // ordinary playback mode with mix/duck options instead. We never
        // issue play/pause commands to a music app to restore speech.
        try session.setCategory(
            .playback, mode: .default, options: options
        )
        try session.setActive(true)
    }

    static func deactivate(owner: String = "legacy") {
        guard owners.removeValue(forKey: owner) != nil else { return }
        ownerExpiryTasks.removeValue(forKey: owner)?.cancel()
        ownerGenerations.removeValue(forKey: owner)
        revision += 1

        if !owners.isEmpty {
            // When a ducking voice ends while a non-ducking voice still
            // speaks, reconfigure without .duckOthers. iOS may reject this
            // during a Bluetooth handoff, so retry without interrupting the
            // remaining speaker.
            reconfigureRemainingOwners(generation: revision)
            return
        }

        restoreIfIdle(generation: revision)
    }

    private static func reconfigureRemainingOwners(generation: Int) {
        delayedRestoreTask?.cancel()
        delayedRestoreTask = nil
        do {
            try configure(AVAudioSession.sharedInstance())
        } catch {
            delayedRestoreTask = Task { @MainActor in
                // Retry while active, but only for the matching voice
                // generation; never override a newer coach lease.
                for _ in 0..<18 {
                    do { try await Task.sleep(for: .seconds(2)) }
                    catch { return }
                    guard !Task.isCancelled,
                          !owners.isEmpty,
                          revision == generation else { return }
                    do {
                        try configure(AVAudioSession.sharedInstance())
                        delayedRestoreTask = nil
                        return
                    } catch { continue }
                }
                delayedRestoreTask = nil
            }
        }
    }

    /// Clear the ducking category before notifying music owners.
    /// Retrying only setActive(false) can leave audio ducking stuck after
    /// Bluetooth / AirPods route changes.
    private static func restoreMusicAudio(
        _ session: AVAudioSession
    ) throws {
        try session.setCategory(
            .playback,
            mode: .default,
            options: [.mixWithOthers]
        )
        try session.setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
    }

    private static func restoreIfIdle(generation: Int) {
        guard owners.isEmpty, generation == revision else { return }
        delayedRestoreTask?.cancel()
        delayedRestoreTask = nil

        let session = AVAudioSession.sharedInstance()
        // Restore category and activation together. If either fails,
        // retry both operations, without racing a new speaker.
        do {
            try restoreMusicAudio(session)
            // A single notifyOthersOnDeactivation is the correct handoff.
            // Repeated deactivation after success can interrupt playback again.
            delayedRestoreTask = nil
        } catch {
            // Keep retrying deactivation after route transitions. No retry
            // can remove a new cue's mixing/duck policy: it re-checks revision.

            // Retry notifyOthersOnDeactivation without interrupting a new cue.
            delayedRestoreTask = Task { @MainActor in
                let delays: [Duration] = [
                    .milliseconds(150),
                    .milliseconds(300),
                    .milliseconds(500),
                    .seconds(1), .seconds(2), .seconds(3),
                    .seconds(5), .seconds(5), .seconds(5),
                    .seconds(8)
                ]
                for delay in delays {
                    do {
                        try await Task.sleep(for: delay)
                    } catch { return }
                    guard !Task.isCancelled,
                          owners.isEmpty,
                          revision == generation else { return }

                    do {
                        try restoreMusicAudio(session)
                        delayedRestoreTask = nil
                        return
                    } catch {
                        continue
                    }
                }
                // Bluetooth can stay in a failed handoff for longer than
                // this initial retry window. Continue at low frequency until
                // iOS accepts notifyOthersOnDeactivation or a new voice starts.
                while !Task.isCancelled,
                      owners.isEmpty,
                      revision == generation {
                    do { try await Task.sleep(for: .seconds(15)) }
                    catch { return }
                    guard !Task.isCancelled,
                          owners.isEmpty,
                          revision == generation else { return }
                    do {
                        try restoreMusicAudio(session)
                        delayedRestoreTask = nil
                        return
                    } catch { continue }
                }
                delayedRestoreTask = nil
            }
        }
    }
}


/// Completion speech has a separate, short-lived owner. Workout teardown
/// and late delegate callbacks from live cues cannot suspend its audio lease.
@MainActor
final class ATHLTHCompletionRecapSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = ATHLTHCompletionRecapSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private let owner = "completion-recap"
    private var current: AVSpeechUtterance?
    private var timeout: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private override init() {
        super.init()
        synthesizer.delegate = self
        let center = NotificationCenter.default
        for name in [UIApplication.didEnterBackgroundNotification,
                     UIApplication.willEnterForegroundNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
            })
        }
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            MainActor.assumeIsolated { self?.stop() }
        })
    }

    func speak(_ phrase: String, configuration: WatchAudioCoachConfiguration) {
        stop()
        guard !phrase.isEmpty, UIApplication.shared.applicationState == .active else { return }
        let utterance = AVSpeechUtterance(string: phrase)
        utterance.voice = ATHLTHCoachPreferredSystemVoice.resolve(
            selectedIdentifier: configuration.voiceIdentifier, language: configuration.language
        )
        utterance.rate = configuration.resolvedSpeechRate
        utterance.volume = configuration.resolvedSpeechVolume
        do {
            try ATHLTHSpokenAudioSession.activate(
                duckOtherAudio: configuration.shouldDuckOtherAudio,
                muteOtherAudio: configuration.shouldMuteOtherAudio, owner: owner
            )
        } catch {
            // Never queue speech on an inactive audio session.
            return
        }
        current = utterance
        synthesizer.speak(utterance)
        let id = ObjectIdentifier(utterance)
        timeout = Task { @MainActor [weak self] in
            // A stalled start or a missing finish callback cannot retain audio.
            for tick in 0..<45 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, self.current.map(ObjectIdentifier.init) == id else { return }
                if UIApplication.shared.applicationState != .active ||
                    self.synthesizer.isPaused ||
                    (tick >= 2 && !self.synthesizer.isSpeaking) {
                    self.stop()
                    return
                }
            }
            self?.stop()
        }
    }

    func stop() {
        timeout?.cancel()
        timeout = nil
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
        ATHLTHSpokenAudioSession.deactivate(owner: owner)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance))
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance))
    }

    private nonisolated func finish(_ id: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, self.current.map(ObjectIdentifier.init) == id else { return }
            self.stop()
        }
    }
}
