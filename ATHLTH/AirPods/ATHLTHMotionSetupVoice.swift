import AVFoundation
import Foundation

/// The coach's own voice during setup. The sound stays on from the first
/// word to the last, because AirPods drop the start of a sentence every
/// time the sound is turned off and on again.
@MainActor
final class ATHLTHMotionSetupVoice: NSObject, AVSpeechSynthesizerDelegate {
    struct Choice: Equatable {
        var voiceIdentifier: String?
        var language: WatchAudioCoachLanguage
        var rate: Double
        var volume: Double

        var isNorwegian: Bool { ATHLTHCoachPreferredSystemVoice.languageCode(language) == "nb" }
    }

    private enum State { case idle, speaking, finished, failed }

    private let synthesizer = AVSpeechSynthesizer()
    private let owner = "motion-setup-" + UUID().uuidString
    private var players: [ATHLTHMotionTone: AVAudioPlayer] = [:]
    private var utterance: AVSpeechUtterance?
    private var state = State.idle
    private var soundIsOn = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Returns true only when the whole sentence was spoken.
    func say(_ text: String, choice: Choice) async -> Bool {
        do {
            // Music is turned down until the setup is finished.
            try ATHLTHSpokenAudioSession.activate(duckOtherAudio: true, owner: owner)
        } catch {
            return false
        }
        // An instruction must be easy to hear, also with a quiet coach.
        let message = ATHLTHCoachPreferredSystemVoice.utterance(
            text, selectedIdentifier: choice.voiceIdentifier, language: choice.language,
            rate: Float(choice.rate), volume: Float(max(choice.volume, 0.8))
        )
        message.preUtteranceDelay = soundIsOn ? 0.1 : 0.6
        soundIsOn = true
        utterance = message
        state = .speaking
        synthesizer.speak(message)
        let latest = ProcessInfo.processInfo.systemUptime + 25
        while state == .speaking && ProcessInfo.processInfo.systemUptime < latest {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { break }
        }
        let spoken = state == .finished
        if !spoken { stopSpeaking() }
        return spoken
    }

    func play(_ tone: ATHLTHMotionTone) {
        guard soundIsOn, let player = players[tone] ?? (try? AVAudioPlayer(data: tone.wave())) else { return }
        players[tone] = player
        player.currentTime = 0
        player.play()
    }

    /// Gives the sound back to music and other apps.
    func finish() {
        stopSpeaking()
        for player in players.values { player.stop() }
        soundIsOn = false
        ATHLTHSpokenAudioSession.deactivate(owner: owner)
    }

    private func stopSpeaking() {
        utterance = nil
        state = .idle
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        complete(ObjectIdentifier(utterance), as: .finished)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didCancel utterance: AVSpeechUtterance) {
        complete(ObjectIdentifier(utterance), as: .failed)
    }

    private nonisolated func complete(_ id: ObjectIdentifier, as result: State) {
        Task { @MainActor [weak self] in
            guard let self, let current = self.utterance, ObjectIdentifier(current) == id else { return }
            self.utterance = nil
            self.state = result
        }
    }
}
