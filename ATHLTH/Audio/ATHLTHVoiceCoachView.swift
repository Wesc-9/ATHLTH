import AVFoundation
import Foundation
import SwiftUI

/// Short push-to-talk questions during a workout, never a permanently open
/// microphone. Apple turns the speech into text, and the answer comes from the
/// same private Coach as the chat, made on the phone.
@MainActor
final class ATHLTHVoiceCoachTurn: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum Phase: Equatable {
        case idle, recording, processing, speaking
        case error(String)
    }

    struct Voice {
        let language: WatchAudioCoachLanguage
        let identifier: String?
        let rate: Float
        let volume: Float
    }

    static let maximumSeconds = 20

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var question: String?
    @Published private(set) var answer: String?

    private var recorder: AVAudioRecorder?
    private let synthesizer = AVSpeechSynthesizer()
    private var recordingURL: URL?
    private var recordingVoice: Voice?
    private var recordingExpiryTask: Task<Void, Never>?
    private var turnTask: Task<Void, Never>?
    private var turnGeneration = UUID()
    private var ownsMicrophoneSession = false
    private let speechOwner = "voice-coach-reply-" + UUID().uuidString
    private var currentReply: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        finishReply(ObjectIdentifier(utterance))
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        finishReply(ObjectIdentifier(utterance))
    }

    private nonisolated func finishReply(_ id: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, let reply = self.currentReply,
                  ObjectIdentifier(reply) == id else { return }
            self.restoreAudioSession()
            self.phase = .idle
        }
    }

    var isBusy: Bool {
        switch phase {
        case .recording, .processing, .speaking: true
        case .idle, .error: false
        }
    }

    func startRecording(voice: Voice) async -> Bool {
        guard !isBusy else { return false }
        let generation = UUID()
        turnGeneration = generation
        question = nil
        answer = nil

        let microphoneAllowed = await ATHLTHVoiceTranscriber.requestMicrophone()
        guard turnGeneration == generation else { return false }
        guard microphoneAllowed else {
            phase = .error(ATHLTHLocalization.choose(
                english: "Allow the microphone in iPhone settings.",
                norwegian: "Gi mikrofontillatelse i iPhone-innstillingene."
            ))
            return false
        }
        let recognitionAllowed = await ATHLTHVoiceTranscriber.requestRecognition()
        guard turnGeneration == generation else { return false }
        guard recognitionAllowed else {
            phase = .error(ATHLTHLocalization.choose(
                english: "Allow speech recognition in iPhone settings.",
                norwegian: "Gi tilgang til talegjenkjenning i iPhone-innstillingene."
            ))
            return false
        }

        do {
            synthesizer.stopSpeaking(at: .immediate)
            let session = AVAudioSession.sharedInstance()
            try ATHLTHSpokenAudioSession.beginExternalVoice()
            ownsMicrophoneSession = true
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers])
            try session.setActive(true)
            let target = FileManager.default.temporaryDirectory
                .appendingPathComponent("athlth-voice-\(UUID().uuidString).wav")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatLinearPCM),
                AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            recordingURL = target
            let current = try AVAudioRecorder(url: target, settings: settings)
            guard current.prepareToRecord(), current.record() else {
                throw TurnFailure.microphone
            }
            recorder = current
            recordingVoice = voice
            phase = .recording
            recordingExpiryTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.maximumSeconds))
                guard !Task.isCancelled, let self,
                      self.turnGeneration == generation else { return }
                self.recordingExpiryTask = nil
                self.answerRecording()
            }
            return true
        } catch {
            clearRecording()
            restoreAudioSession()
            phase = .error(ATHLTHLocalization.choose(
                english: "Microphone recording could not start.",
                norwegian: "Kunne ikke starte mikrofonopptak."
            ))
            return false
        }
    }

    func answerRecording() {
        guard phase == .recording, let recorder, let recordingURL, let voice = recordingVoice else { return }
        let recordingSeconds = recorder.currentTime
        recorder.stop()
        restoreAudioSession()
        self.recorder = nil
        recordingExpiryTask?.cancel()
        recordingExpiryTask = nil
        guard recordingSeconds >= 0.25 else {
            removeTemporaryRecording()
            phase = .error(Self.noSpeechText)
            return
        }
        phase = .processing
        let generation = turnGeneration
        let norwegian = Self.isNorwegian(voice.language)
        turnTask = Task { [weak self] in
            do {
                let heard = try await ATHLTHModelDeadline.run(timeout: .seconds(15)) {
                    try await ATHLTHVoiceTranscriber.transcript(of: recordingURL, norwegian: norwegian)
                }
                guard let self, self.turnGeneration == generation, !Task.isCancelled else { return }
                self.removeTemporaryRecording()
                self.question = heard
                let reply = try await Self.reply(to: heard, norwegian: norwegian)
                guard self.turnGeneration == generation, !Task.isCancelled else { return }
                self.answer = reply
                self.speak(reply, voice: voice)
            } catch {
                guard let self, self.turnGeneration == generation else { return }
                self.removeTemporaryRecording()
                self.restoreAudioSession()
                self.phase = .error(Self.errorText(error))
            }
        }
    }

    private static func reply(to question: String, norwegian: Bool) async throws -> String {
        if let warning = ATHLTHVoiceCoachSafety.warning(for: question, norwegian: norwegian) { return warning }
        if let smallTalk = ATHLTHCoachSmallTalk.reply(to: question, appIsNorwegian: norwegian) { return smallTalk.text }
        return try await ATHLTHPrivateHealthInsights.coach(
            question: question, context: nil, norwegian: norwegian).answer
    }

    private func speak(_ text: String, voice: Voice) {
        do {
            try ATHLTHSpokenAudioSession.activate(duckOtherAudio: false, owner: speechOwner)
        } catch {
            // The answer remains readable while another audio owner is active.
            phase = .idle
            return
        }
        phase = .speaking
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = ATHLTHCoachPreferredSystemVoice.resolve(
            selectedIdentifier: voice.identifier,
            language: voice.language
        )
        utterance.rate = voice.rate
        utterance.volume = voice.volume
        currentReply = utterance
        synthesizer.speak(utterance)
    }

    /// Stops local capture/playback immediately and cancels pending responses.
    func stop() {
        turnGeneration = UUID()
        recordingExpiryTask?.cancel()
        recordingExpiryTask = nil
        turnTask?.cancel()
        turnTask = nil
        clearRecording()
        synthesizer.stopSpeaking(at: .immediate)
        restoreAudioSession()
        phase = .idle
    }

    static func isNorwegian(_ choice: WatchAudioCoachLanguage) -> Bool {
        switch choice {
        case .norwegian: return true
        case .english: return false
        case .system:
            let language = Locale.autoupdatingCurrent.language.languageCode?
                .identifier.lowercased() ?? "no"
            return ["nb", "nn", "no"].contains(language)
        }
    }

    private static var noSpeechText: String {
        ATHLTHLocalization.choose(
            english: "I didn't hear a clear question. Try again.",
            norwegian: "Jeg hørte ikke et tydelig spørsmål. Prøv igjen."
        )
    }

    private static func errorText(_ error: Error) -> String {
        if (error as? ATHLTHVoiceTranscriber.Failure) == .noSpeech { return noSpeechText }
        return ATHLTHLocalization.choose(
            english: "Speech recognition is not available right now. Your workout continues.",
            norwegian: "Talegjenkjenning er ikke tilgjengelig akkurat nå. Treningen fortsetter."
        )
    }

    private func restoreAudioSession() {
        if ownsMicrophoneSession {
            ownsMicrophoneSession = false
            ATHLTHSpokenAudioSession.endExternalVoice()
        }
        if currentReply != nil {
            currentReply = nil
            ATHLTHSpokenAudioSession.deactivate(owner: speechOwner)
        }
    }

    private func clearRecording() {
        recorder?.stop()
        recorder = nil
        recordingVoice = nil
        removeTemporaryRecording()
    }

    private func removeTemporaryRecording() {
        if let recordingURL {
            try? FileManager.default.removeItem(at: recordingURL)
            self.recordingURL = nil
        }
    }

    private enum TurnFailure: Error { case microphone }
}

struct ATHLTHVoiceCoachView: View {
    enum Source { case phoneWorkout, mirroredWatchWorkout }
    let source: Source
    init(source: Source = .phoneWorkout) { self.source = source }

    @EnvironmentObject private var recorder: IPhoneWorkoutStore
    @EnvironmentObject private var mirroring: WorkoutMirroringStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @StateObject private var coach = ATHLTHVoiceCoachTurn()
    @State private var speechStaysOnPhone = true
    @State private var previousPhoneCoachWasPlaying = false
    @State private var hasPhoneCoachLease = false
    @State private var hasWatchCoachLease = false
    @State private var warning: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                ATHLTHPlusFeatureGate(
                    feature: .audioCoach,
                    title: "ATHLTH Coach",
                    message: ATHLTHLocalization.choose(
                        english: "Asking your coach by voice is an ATHLTH+ feature.",
                        norwegian: "Å spørre coachen med stemmen er en ATHLTH+-funksjon."
                    )
                ) {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(spacing: 7) {
                            Image(systemName: coach.phase == .recording
                                ? "waveform.circle.fill" : "mic.circle.fill")
                                .font(.system(size: 54))
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                            Text("ATHLTH Coach")
                                .font(.title2.weight(.bold))
                            Text(phaseText)
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 19)

                        Text(privacyText)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .fixedSize(horizontal: false, vertical: true)

                        if let warning {
                            Label(warning, systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        if let question = coach.question {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(ATHLTHLocalization.choose(english: "You said", norwegian: "Du sa"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(question)
                            }
                            .padding(13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.white, in: RoundedRectangle(cornerRadius: 15))
                        }
                        if let answer = coach.answer {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("ATHLTH Coach")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(answer)
                            }
                            .padding(13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.white, in: RoundedRectangle(cornerRadius: 15))
                        }

                        if coach.phase == .recording {
                            Button {
                                coach.answerRecording()
                            } label: {
                                Label(ATHLTHLocalization.choose(
                                    english: "Get answer", norwegian: "Få svar"
                                ), systemImage: "arrow.up.circle.fill")
                                    .frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHTheme.accentDeep)
                        } else {
                            Button {
                                Task {
                                    guard activateCoachAudioIfPossible() else { return }
                                    let success = await coach.startRecording(voice: voice)
                                    if !success { restoreOrdinaryCoachAudio() }
                                }
                            } label: {
                                Label(ATHLTHLocalization.choose(
                                    english: "Tap to speak", norwegian: "Trykk for å snakke"
                                ), systemImage: "mic.fill")
                                    .frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHTheme.accentDeep)
                            .disabled(coach.isBusy)
                        }

                        Button(role: .destructive) {
                            coach.stop()
                            restoreOrdinaryCoachAudio()
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Stop voice coach", norwegian: "Stopp talecoach"
                            ), systemImage: "stop.circle")
                                .frame(maxWidth: .infinity, minHeight: 45)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(17)
                }
            }
            .background(ATHLTHTheme.canvasBottom.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(english: "Ask your coach", norwegian: "Spør coachen"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) {
                        stopAll()
                        dismiss()
                    }
                }
            }
            .task(id: settings.audioCoachLanguage) {
                speechStaysOnPhone = ATHLTHVoiceTranscriber.staysOnPhone(
                    norwegian: ATHLTHVoiceCoachTurn.isNorwegian(settings.audioCoachLanguage))
            }
            .onChange(of: scenePhase) { _, phase in
                // The permission questions from iOS make the app inactive for a moment.
                if phase == .background || (phase == .inactive && coach.isBusy) { stopAll() }
            }
            .onChange(of: recorder.active?.id) { _, current in
                if case .phoneWorkout = source, current == nil {
                    stopAll()
                    dismiss()
                }
            }
            .onChange(of: mirroring.hasActiveMirroredWorkout) { _, active in
                if case .mirroredWatchWorkout = source, !active {
                    stopAll()
                    dismiss()
                }
            }
            .onDisappear { stopAll() }
        }
    }

    private var phaseText: String {
        switch coach.phase {
        case .idle: return ATHLTHLocalization.choose(
            english: "Ask about training, technique or recovery.",
            norwegian: "Spør om trening, teknikk eller restitusjon.")
        case .recording: return ATHLTHLocalization.choose(
            english: "Listening · Tap Get answer when you're done.",
            norwegian: "Lytter · Trykk Få svar når du er ferdig.")
        case .processing: return ATHLTHLocalization.choose(
            english: "Finding an answer…", norwegian: "Finner et svar …")
        case .speaking: return ATHLTHLocalization.choose(
            english: "Answer spoken with your system voice.",
            norwegian: "Svaret leses med den valgte systemstemmen.")
        case .error(let issue): return issue
        }
    }

    private var privacyText: String {
        let shared = ATHLTHLocalization.choose(
            english: "Your workout continues, and no workout data, heart rate or location is used.",
            norwegian: "Treningen fortsetter, og øktdata, puls og posisjon brukes ikke."
        )
        let speech = speechStaysOnPhone
            ? ATHLTHLocalization.choose(
                english: "Speak for up to 20 seconds. Your voice is turned into text on the phone, and the answer is made there too.",
                norwegian: "Snakk i opptil 20 sekunder. Stemmen gjøres om til tekst på telefonen, og svaret lages også der."
            )
            : ATHLTHLocalization.choose(
                english: "Speak for up to 20 seconds. Apple turns your voice into text for this language, and the answer is made on the phone.",
                norwegian: "Snakk i opptil 20 sekunder. Apple gjør om stemmen til tekst for dette språket, og svaret lages på telefonen."
            )
        return speech + " " + shared
    }

    private var voice: ATHLTHVoiceCoachTurn.Voice {
        ATHLTHVoiceCoachTurn.Voice(
            language: settings.audioCoachLanguage,
            identifier: settings.audioCoachVoiceIdentifier,
            rate: Float(settings.audioCoachSpeechRate),
            volume: Float(settings.audioCoachSpeechVolume)
        )
    }

    private func activateCoachAudioIfPossible() -> Bool {
        warning = nil
        switch source {
        case .phoneWorkout:
            guard recorder.active != nil else { return false }
            if !hasPhoneCoachLease {
                previousPhoneCoachWasPlaying = !recorder.coachSpeechPaused
                if previousPhoneCoachWasPlaying {
                    recorder.setCoachSpeechPaused(true)
                }
                hasPhoneCoachLease = true
            }
        case .mirroredWatchWorkout:
            guard mirroring.hasActiveMirroredWorkout else { return false }
            if !hasWatchCoachLease {
                guard watchConnection.sendAIConversationVoiceSuppression(true) else {
                    warning = ATHLTHLocalization.choose(
                        english: "Connect Apple Watch and iPhone before starting.",
                        norwegian: "Koble til Apple Watch og iPhone før du starter."
                    )
                    return false
                }
                mirroring.setAIConversationActive(true)
                hasWatchCoachLease = true
            }
        }
        return true
    }

    private func restoreOrdinaryCoachAudio() {
        if hasPhoneCoachLease {
            if previousPhoneCoachWasPlaying {
                recorder.setCoachSpeechPaused(false)
            }
            hasPhoneCoachLease = false
            previousPhoneCoachWasPlaying = false
        }
        if hasWatchCoachLease {
            mirroring.setAIConversationActive(false)
            _ = watchConnection.sendAIConversationVoiceSuppression(false)
            hasWatchCoachLease = false
        }
    }

    private func stopAll() {
        coach.stop()
        restoreOrdinaryCoachAudio()
    }
}
