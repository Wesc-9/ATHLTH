import AVFoundation
import Combine
@preconcurrency import CoreMotion
import SwiftUI

/// A bounded, deterministic prototype, not a clinical or gait classifier.
/// Pitch excursions are relative to the initial pose; wrap at +/- pi.
struct ATHLTHHeadMotionLabAccumulator {
    private(set) var count = 0
    private(set) var squaredAcceleration = 0.0
    private(set) var squaredRotation = 0.0
    private(set) var candidateNods = 0
    private var baseline: Double?
    private var excursionAt: Double?
    private var lastNodAt = -Double.infinity
    private var lastTimestamp = -Double.infinity

    mutating func ingest(timestamp: Double, pitch: Double, accelerationMagnitude: Double, rotationMagnitude: Double) {
        guard timestamp.isFinite, timestamp > lastTimestamp, pitch.isFinite,
              accelerationMagnitude.isFinite, rotationMagnitude.isFinite,
              (0...20).contains(accelerationMagnitude), (0...50).contains(rotationMagnitude) else { return }
        if timestamp - lastTimestamp > 0.5 {
            baseline = nil
            excursionAt = nil
        }
        lastTimestamp = timestamp
        count += 1
        squaredAcceleration += accelerationMagnitude * accelerationMagnitude
        squaredRotation += rotationMagnitude * rotationMagnitude
        if baseline == nil { baseline = pitch }
        guard let baseline else { return }
        let delta = abs(atan2(sin(pitch - baseline), cos(pitch - baseline)))
        if let excursionAt {
            let elapsed = timestamp - excursionAt
            if elapsed > 1.2 {
                self.excursionAt = nil
                self.baseline = pitch
            } else if delta < 0.12 {
                if elapsed >= 0.15, timestamp - lastNodAt >= 1.5 {
                    candidateNods += 1
                    lastNodAt = timestamp
                }
                self.excursionAt = nil
            }
        } else if delta > 0.32 {
            excursionAt = timestamp
        }
    }

    var accelerationRMS: Double? { count > 0 ? sqrt(squaredAcceleration / Double(count)) : nil }
    var rotationRMS: Double? { count > 0 ? sqrt(squaredRotation / Double(count)) : nil }
}

struct ATHLTHHeadphoneMotionLabView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("athlth.airpods.recognizedAudioRoute") private var recognizedUID = ""
    @State private var runID: UUID?
    @State private var progress = 0
    @State private var status = ""
    @State private var activity = ""
    @State private var summary: ATHLTHHeadMotionLabAccumulator?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var eligible: Bool {
        session.signedIn && !session.previewModeEnabled && session.currentRole.canAccessControlCenter
    }

    var body: some View {
        ATHLTHSettingsScreen(title: tr("Headphone sensor lab", "Sensorlab for hodetelefoner"),
            subtitle: tr("Experimental · local only", "Eksperimentelt · kun lokalt")) {
            ATHLTHSettingsGroup(title: tr("20-second test", "20-sekunders test")) {
                PremiumSettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(tr("Wear compatible AirPods. Stay in a safe place, keep your head neutral initially, and try a small deliberate nod. Activity and motion availability are checked separately.", "Bruk kompatible AirPods. Stå på et trygt sted, hold hodet nøytralt først og prøv et lite, bevisst nikk. Aktivitets- og bevegelsestilgang sjekkes separat."))
                            .font(.footnote).foregroundStyle(ATHLTHTheme.mutedText)
                        if runID != nil {
                            ProgressView(value: Double(progress), total: 20)
                            Button(tr("Stop test", "Stopp test"), role: .cancel) { cancel() }
                        } else {
                            Button(tr("Start local test", "Start lokal test")) {
                                summary = nil
                                activity = ""
                                progress = 0
                                status = ""
                                runID = UUID()
                            }
                            .disabled(!eligible || scenePhase != .active ||
                                !ATHLTHAirPodsRoute.current().isRecognized(rememberedUID: recognizedUID) ||
                                ATHLTHWorkoutRecordingArbiter.hasPendingLaunch)
                        }
                        if !status.isEmpty { Text(status).font(.footnote) }
                        if !activity.isEmpty {
                            Label(activity, systemImage: "figure.walk")
                                .font(.subheadline)
                        }
                    }.padding(14)
                }
            }
            if let summary {
                ATHLTHSettingsGroup(title: tr("Motion observations", "Bevegelsesobservasjoner")) {
                    PremiumSettingsCard {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(tr("Unique samples", "Unike målinger") + ": " + String(summary.count))
                            if let value = summary.accelerationRMS {
                                Text(tr("Acceleration RMS", "Akselerasjon RMS") + ": " + String(format: "%.3f g", value))
                            }
                            if let value = summary.rotationRMS {
                                Text(tr("Rotation RMS", "Rotasjon RMS") + ": " + String(format: "%.3f rad/s", value))
                            }
                            Text(tr("Possible nods", "Mulige nikk") + ": " + String(summary.candidateNods))
                            Text(tr("These are descriptive head-motion signals and possible gestures, not step cadence, running form, fatigue, or validated AI predictions. No gesture changes a workout.", "Dette er beskrivende hodebevegelser og mulige gester, ikke stegfrekvens, løpeteknikk, utmattelse eller validerte AI-prediksjoner. Ingen gest endrer en økt."))
                                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                        }.font(.subheadline.monospacedDigit()).padding(14)
                    }
                }
            }
        }
        .task(id: runID) {
            guard let id = runID else { return }
            await run(id)
        }
        .onDisappear { cancel() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { cancel() } }
        .onChange(of: eligible) { _, allowed in if !allowed { cancel() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in cancel() }
    }

    private func cancel() {
        if runID != nil {
            runID = nil
            status = tr("Test stopped", "Test stoppet")
        }
    }

    @MainActor
    private func run(_ id: UUID) async {
        let motion = CMHeadphoneMotionManager()
        let classifier = CMHeadphoneActivityManager()
        let route = ATHLTHAirPodsRoute.current()
        guard eligible, scenePhase == .active, route.isRecognized(rememberedUID: recognizedUID) else {
            cancel()
            return
        }
        let motionAllowed = motion.isDeviceMotionAvailable &&
            CMHeadphoneMotionManager.authorizationStatus() != .denied &&
            CMHeadphoneMotionManager.authorizationStatus() != .restricted
        let activityAllowed = classifier.isActivityAvailable && classifier.isStatusAvailable &&
            CMHeadphoneActivityManager.authorizationStatus() != .denied &&
            CMHeadphoneActivityManager.authorizationStatus() != .restricted
        defer {
            motion.stopDeviceMotionUpdates()
            classifier.stopActivityUpdates()
        }
        guard motionAllowed || activityAllowed else {
            status = tr("Sensors unavailable or permission denied", "Sensorer utilgjengelige eller tillatelse avslått")
            runID = nil
            return
        }
        if motionAllowed { motion.startDeviceMotionUpdates() }
        if activityAllowed {
            classifier.startActivityUpdates(to: .main) { sample, _ in
                guard let sample else { return }
                let category: Int
                if sample.confidence == .low { category = 0 }
                else if sample.running { category = 1 }
                else if sample.walking { category = 2 }
                else if sample.stationary { category = 3 }
                else if sample.cycling { category = 4 }
                else { category = 0 }
                Task { @MainActor in
                    guard runID == id else { return }
                    switch category {
                    case 1: activity = tr("Apple activity: running", "Apple-aktivitet: løping")
                    case 2: activity = tr("Apple activity: walking", "Apple-aktivitet: gange")
                    case 3: activity = tr("Apple activity: stationary", "Apple-aktivitet: stillstand")
                    case 4: activity = tr("Apple activity: cycling", "Apple-aktivitet: sykling")
                    default: activity = tr("Apple activity: uncertain", "Apple-aktivitet: usikker")
                    }
                }
            }
        } else {
            activity = tr("Activity classification unavailable", "Aktivitetsklassifisering utilgjengelig")
        }
        status = tr("Collecting local observations", "Samler lokale observasjoner")
        var accumulator = ATHLTHHeadMotionLabAccumulator()
        for tick in 0..<200 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            guard !Task.isCancelled, runID == id, eligible, scenePhase == .active,
                  route == ATHLTHAirPodsRoute.current() else { cancel(); return }
            if motionAllowed, let sample = motion.deviceMotion {
                let a = sample.userAcceleration
                let r = sample.rotationRate
                accumulator.ingest(timestamp: sample.timestamp, pitch: sample.attitude.pitch,
                    accelerationMagnitude: sqrt(a.x*a.x + a.y*a.y + a.z*a.z),
                    rotationMagnitude: sqrt(r.x*r.x + r.y*r.y + r.z*r.z))
            }
            if tick % 10 == 9 { progress = (tick + 1) / 10 }
        }
        guard runID == id else { return }
        summary = accumulator.count > 0 ? accumulator : nil
        status = accumulator.count > 0
            ? tr("Local test complete", "Lokal test fullført")
            : tr("No motion samples received", "Ingen bevegelsesmålinger mottatt")
        runID = nil
    }
}


// MARK: - ATHLTH Motion (local, experimental)

enum ATHLTHMotionAnswer: String, Codable, Equatable {
    case yes, no
}

struct ATHLTHMotionGesture: Equatable {
    let answer: ATHLTHMotionAnswer
    let peak: Double
}

/// Each window has a neutral reference, a deliberate single-axis excursion
/// and a return to neutral. No answer is inferred from missing data.
struct ATHLTHMotionResponseWindow {
    var pitchThreshold = 0.32
    var yawThreshold = 0.32
    private var reference: (pitch: Double, yaw: Double)?
    private var startedAt: Double?
    private var lastTimestamp = -Double.infinity
    private var neutralSamples = 0
    private var excursion: (answer: ATHLTHMotionAnswer, time: Double, peak: Double)?
    private(set) var rejected = false
    private(set) var answer: ATHLTHMotionGesture?

    var isArmed: Bool {
        guard let startedAt else { return false }
        return !rejected && answer == nil && neutralSamples >= 5 &&
            lastTimestamp - startedAt >= 0.7
    }

    init(pitchThreshold: Double = 0.32, yawThreshold: Double = 0.32) {
        self.pitchThreshold = pitchThreshold
        self.yawThreshold = yawThreshold
    }

    static func angle(_ value: Double) -> Double {
        atan2(sin(value), cos(value))
    }

    mutating func ingest(timestamp: Double, pitch: Double, yaw: Double,
                         acceleration: Double) -> ATHLTHMotionGesture? {
        guard !rejected, answer == nil, timestamp.isFinite, pitch.isFinite,
              yaw.isFinite, acceleration.isFinite, acceleration >= 0,
              timestamp > lastTimestamp else { return nil }
        if lastTimestamp.isFinite && timestamp - lastTimestamp > 0.5 {
            rejected = true
            return nil
        }
        lastTimestamp = timestamp
        guard let reference, let startedAt else {
            guard acceleration <= 0.45 else { rejected = true; return nil }
            self.reference = (pitch, yaw)
            self.startedAt = timestamp
            neutralSamples = 1
            return nil
        }
        let p = abs(Self.angle(pitch - reference.pitch))
        let y = abs(Self.angle(yaw - reference.yaw))
        guard timestamp - startedAt <= 6, acceleration <= 0.45 else {
            rejected = true
            return nil
        }
        if timestamp - startedAt < 0.7 {
            guard p < 0.12, y < 0.12 else {
                rejected = true
                return nil
            }
            neutralSamples += 1
            return nil
        }
        guard neutralSamples >= 5 else { rejected = true; return nil }
        if let current = excursion {
            let primary = current.answer == .yes ? p : y
            let other = current.answer == .yes ? y : p
            let threshold = current.answer == .yes ? pitchThreshold : yawThreshold
            let otherThreshold = current.answer == .yes ? yawThreshold : pitchThreshold
            let elapsed = timestamp - current.time
            guard elapsed <= 1.5, other < otherThreshold * 0.8 else {
                rejected = true
                return nil
            }
            let peak = max(primary, current.peak)
            if primary < threshold * 0.38 && other < otherThreshold * 0.38 {
                guard elapsed >= 0.15 else { rejected = true; return nil }
                let detected = ATHLTHMotionGesture(answer: current.answer, peak: peak)
                answer = detected
                return detected
            }
            excursion = (current.answer, current.time, peak)
        } else if p >= pitchThreshold || y >= yawThreshold {
            if p >= pitchThreshold && y < yawThreshold * 0.65 {
                excursion = (.yes, timestamp, p)
            } else if y >= yawThreshold && p < pitchThreshold * 0.65 {
                excursion = (.no, timestamp, y)
            } else {
                rejected = true
            }
        }
        return nil
    }
}

struct ATHLTHMotionCalibration: Codable, Equatable {
    var owner: String
    var routeUID: String
    var nodPeak: Double? = nil
    var shakePeak: Double? = nil

    var ready: Bool {
        guard let nodPeak, let shakePeak else { return false }
        return (0.25...1.3).contains(nodPeak) && (0.25...1.3).contains(shakePeak)
    }

    func responseWindow() -> ATHLTHMotionResponseWindow {
        ATHLTHMotionResponseWindow(
            pitchThreshold: min(0.55, max(0.20, (nodPeak ?? 0.5) * 0.65)),
            yawThreshold: min(0.55, max(0.20, (shakePeak ?? 0.5) * 0.65))
        )
    }
}

/// Only opens the response window after confirmed speech completion.
/// An interruption or failed audio handoff never arms gesture recognition.
@MainActor
private final class ATHLTHMotionPromptSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum State: Equatable { case idle, speaking, finished, failed }
    @Published private(set) var state: State = .idle
    private let synth = AVSpeechSynthesizer()
    private let owner = "motion-lab-" + UUID().uuidString
    private var utterance: AVSpeechUtterance?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, norwegian: Bool) {
        stop()
        do {
            try ATHLTHSpokenAudioSession.activate(duckOtherAudio: false, owner: owner)
        } catch {
            state = .failed
            return
        }
        let message = AVSpeechUtterance(string: text)
        message.voice = AVSpeechSynthesisVoice(language: norwegian ? "nb-NO" : "en-US")
        utterance = message
        state = .speaking
        synth.speak(message)
    }

    func stop() {
        utterance = nil
        synth.stopSpeaking(at: .immediate)
        ATHLTHSpokenAudioSession.deactivate(owner: owner)
        state = .idle
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        complete(ObjectIdentifier(utterance), succeeded: true)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didCancel utterance: AVSpeechUtterance) {
        complete(ObjectIdentifier(utterance), succeeded: false)
    }

    private nonisolated func complete(_ id: ObjectIdentifier, succeeded: Bool) {
        Task { @MainActor [weak self] in
            guard let self, let utterance = self.utterance,
                  ObjectIdentifier(utterance) == id else { return }
            self.utterance = nil
            ATHLTHSpokenAudioSession.deactivate(owner: self.owner)
            self.state = succeeded ? .finished : .failed
        }
    }
}

struct ATHLTHMotionPilotView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("athlth.airpods.recognizedAudioRoute") private var recognizedUID = ""
    @AppStorage("athlth.motion.calibration.v1") private var storedCalibration = Data()
    @AppStorage("athlth.motion.enabledOwner.v1") private var enabledOwner = ""
    @StateObject private var speaker = ATHLTHMotionPromptSpeaker()
    @State private var route = ATHLTHAirPodsRoute.current()
    @State private var runID: UUID?
    @State private var mode: Mode = .nod
    @State private var status = ""
    @State private var answer: ATHLTHMotionAnswer?
    @State private var remaining = 0

    private enum Mode: Equatable { case nod, shake, question }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var calibration: ATHLTHMotionCalibration? {
        guard let value = try? JSONDecoder().decode(ATHLTHMotionCalibration.self, from: storedCalibration),
              value.owner == session.profile.userID.uuidString,
              value.routeUID == route.uid else { return nil }
        return value
    }

    private var canEnableMotion: Bool {
        session.signedIn && !session.previewModeEnabled && session.currentRole.canAccessControlCenter
    }

    private var motionEnabled: Bool {
        canEnableMotion && enabledOwner == session.profile.userID.uuidString
    }

    private var motionEnabledBinding: Binding<Bool> {
        Binding(get: { motionEnabled }, set: { enabled in
            guard canEnableMotion else { return }
            if enabled {
                enabledOwner = session.profile.userID.uuidString
                status = ""
            } else {
                enabledOwner = ""
                cancel()
                answer = nil
                status = ""
            }
        })
    }

    private var eligible: Bool {
        motionEnabled &&
        scenePhase == .active && phoneWorkout.active == nil && !watchConnection.hasActiveWatchWorkout &&
        !ATHLTHWorkoutRecordingArbiter.hasPendingLaunch &&
        route.isRecognized(rememberedUID: recognizedUID)
    }

    var body: some View {
        ATHLTHSettingsScreen(title: "ATHLTH Motion",
            subtitle: tr("Experimental · local only", "Eksperimentelt · kun lokalt")) {
            PremiumSettingsCard {
                PremiumSettingsRow(
                    icon: "gyroscope",
                    iconTint: ATHLTHTheme.accentDeep,
                    iconBackground: ATHLTHTheme.premiumGoldSoft,
                    title: "ATHLTH Motion",
                    subtitle: motionEnabled
                        ? tr("Enabled · sensors only during tests", "På · sensorer kun under tester")
                        : tr("Disabled · calibration retained", "Av · kalibrering beholdes")
                ) {
                    Toggle("ATHLTH Motion", isOn: motionEnabledBinding)
                        .labelsHidden()
                        .tint(ATHLTHTheme.accentDeep)
                        .disabled(!canEnableMotion)
                        .accessibilityLabel("ATHLTH Motion")
                        .accessibilityIdentifier("athlth-motion-enabled")
                }
            }
            ATHLTHSettingsGroup(title: tr("Strength training · Apple Watch", "Styrketrening · Apple Watch")) {
                PremiumSettingsCard {
                    PremiumSettingsRow(
                        icon: "applewatch",
                        iconTint: ATHLTHTheme.accentDeep,
                        title: tr("Repetition counting", "Repetisjonstelling"),
                        subtitle: tr("On your Watch: More → ATHLTH Motion. Enable manual double tap or automatic wrist estimates there. The Watch switch is independent of AirPods.", "På klokken: Mer → ATHLTH Motion. Aktiver manuell dobbeltrykktelling eller automatiske håndleddsestimater der. Watch-bryteren er uavhengig av AirPods.")
                    ) { EmptyView() }
                }
            }
            ATHLTHSettingsGroup(title: tr("Personal calibration", "Personlig kalibrering")) {
                PremiumSettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(tr("Sit or stand still somewhere safe. Keep your head neutral until prompted, then make one comfortable nod or turn and return to neutral.", "Sitt eller stå stille på et trygt sted. Hold hodet nøytralt til du får beskjed, gjør ett rolig nikk eller en sidebevegelse og gå tilbake til nøytral stilling."))
                            .font(.footnote).foregroundStyle(ATHLTHTheme.mutedText)
                        calibrationButton(.nod, title: tr("Calibrate nod · Yes", "Kalibrer nikk · Ja"), ready: calibration?.nodPeak != nil)
                        calibrationButton(.shake, title: tr("Calibrate head shake · No", "Kalibrer hoderisting · Nei"), ready: calibration?.shakePeak != nil)
                        Button(tr("Reset calibration", "Nullstill kalibrering"), role: .destructive) {
                            storedCalibration = Data()
                            answer = nil
                            status = ""
                        }
                        .disabled(runID != nil || calibration == nil)
                    }.padding(14)
                }
            }
            ATHLTHSettingsGroup(title: tr("Audio Coach response test", "Svar til Audio Coach")) {
                PremiumSettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(tr("Coach asks a local test question. Nod for yes or shake your head for no only during the six-second response window. No workout is changed.", "Coach stiller et lokalt testspørsmål. Nikk for ja eller rist på hodet for nei kun i svarvinduet på seks sekunder. Ingen økt endres."))
                            .font(.footnote).foregroundStyle(ATHLTHTheme.mutedText)
                        Button(tr("Test spoken question", "Test talt spørsmål")) { start(.question) }
                            .disabled(!eligible || runID != nil || calibration?.ready != true)
                        if let answer {
                            Label(answer == .yes ? tr("Yes recognized", "Ja registrert") : tr("No recognized", "Nei registrert"),
                                  systemImage: answer == .yes ? "checkmark.circle" : "minus.circle")
                                .font(.headline)
                        }
                        if runID != nil {
                            if remaining > 0 {
                                ProgressView(value: Double(remaining), total: 6)
                            }
                            Button(tr("Cancel test", "Avbryt test"), role: .cancel) { cancel() }
                        }
                        if !status.isEmpty { Text(status).font(.footnote) }
                        if !eligible && runID == nil {
                            Text(motionEnabled
                                 ? tr("Requires recognized AirPods, admin access and no active workout.", "Krever gjenkjente AirPods, administratortilgang og ingen aktiv økt.")
                                 : tr("Turn on ATHLTH Motion above to use calibration and response tests.", "Slå på ATHLTH Motion øverst for å bruke kalibrering og svartester."))
                                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    }.padding(14)
                }
            }
            Text(tr("Only calibration thresholds are stored on this device, tied to your account and audio route. No raw sensor readings are retained or uploaded. This is not validated gait or fatigue analysis.", "Kun kalibreringsterskler lagres på enheten, knyttet til kontoen og lydutgangen. Ingen rå sensormålinger lagres eller lastes opp. Dette er ikke validert løps- eller utmattelsesanalyse."))
                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
        }
        .task(id: runID) {
            guard let id = runID else { return }
            await run(id)
        }
        .onDisappear { cancel() }
        .onChange(of: eligible) { _, value in if !value { cancel() } }
        .onChange(of: motionEnabled) { _, enabled in
            if !enabled { cancel(); answer = nil; status = "" }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            let next = ATHLTHAirPodsRoute.current()
            if next != route { cancel(); route = next; answer = nil }
        }
        .onAppear { route = ATHLTHAirPodsRoute.current() }
        .onChange(of: session.profile.userID) { _, _ in cancel(); answer = nil; status = "" }
    }

    private func calibrationButton(_ value: Mode, title: String, ready: Bool) -> some View {
        Button { start(value) } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: ready ? "checkmark.circle.fill" : "circle")
            }
        }
        .disabled(!eligible || runID != nil)
    }

    private func start(_ value: Mode) {
        guard eligible, runID == nil else { return }
        mode = value
        answer = nil
        status = ""
        remaining = 0
        runID = UUID()
    }

    private func cancel() {
        guard runID != nil else { return }
        runID = nil
        speaker.stop()
        remaining = 0
        status = tr("Test stopped", "Test stoppet")
    }

    @MainActor private func run(_ id: UUID) async {
        let selectedMode = mode
        let initialRoute = route
        let owner = session.profile.userID.uuidString
        let motion = CMHeadphoneMotionManager()
        func valid() -> Bool {
            !Task.isCancelled && runID == id && eligible &&
            session.profile.userID.uuidString == owner && ATHLTHAirPodsRoute.current() == initialRoute
        }
        defer {
            motion.stopDeviceMotionUpdates()
            if runID == id {
                speaker.stop()
                remaining = 0
                runID = nil
            }
        }
        guard valid(), motion.isDeviceMotionAvailable,
              CMHeadphoneMotionManager.authorizationStatus() != .denied,
              CMHeadphoneMotionManager.authorizationStatus() != .restricted else {
            status = tr("Motion unavailable or permission denied", "Bevegelsessensor utilgjengelig eller tillatelse avslått")
            return
        }
        if selectedMode == .question {
            guard calibration?.ready == true else { return }
            status = tr("Coach is speaking", "Coach snakker")
            speaker.speak(tr("Can you hear me? Wait one second, then nod for yes or shake your head for no.", "Hører du meg? Vent ett sekund, og nikk for ja eller rist på hodet for nei."), norwegian: ATHLTHLocalization.isNorwegian)
            for _ in 0..<150 {
                if speaker.state != .speaking { break }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard valid() else { return }
            }
            guard speaker.state == .finished else {
                status = tr("Speech did not finish; no response recorded", "Talen ble ikke fullført; ingen respons registrert")
                return
            }
        }
        motion.startDeviceMotionUpdates()
        var detector = selectedMode == .question
            ? (calibration?.responseWindow() ?? ATHLTHMotionResponseWindow())
            : ATHLTHMotionResponseWindow(pitchThreshold: 0.25, yawThreshold: 0.25)
        status = tr("Hold your head still", "Hold hodet i ro")
        var displayedReady = false
        let deadline = ProcessInfo.processInfo.systemUptime + 6
        while ProcessInfo.processInfo.systemUptime < deadline {
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard valid() else { return }
            let left = max(0, Int(ceil(deadline - ProcessInfo.processInfo.systemUptime)))
            if remaining != left { remaining = left }
            guard let sample = motion.deviceMotion else { continue }
            let acceleration = sample.userAcceleration
            if let result = detector.ingest(timestamp: sample.timestamp, pitch: sample.attitude.pitch,
                yaw: sample.attitude.yaw, acceleration: sqrt(acceleration.x*acceleration.x + acceleration.y*acceleration.y + acceleration.z*acceleration.z)) {
                if selectedMode == .question {
                    answer = result.answer
                    status = tr("Local response registered", "Lokalt svar registrert")
                } else {
                    let expected: ATHLTHMotionAnswer = selectedMode == .nod ? .yes : .no
                    guard result.answer == expected, (0.25...1.3).contains(result.peak),
                          let uid = initialRoute.uid else {
                        status = tr("Gesture did not match; try again", "Gesten samsvarte ikke; prøv igjen")
                        return
                    }
                    var value = calibration ?? ATHLTHMotionCalibration(owner: owner, routeUID: uid)
                    if expected == .yes { value.nodPeak = result.peak }
                    else { value.shakePeak = result.peak }
                    if let encoded = try? JSONEncoder().encode(value) {
                        storedCalibration = encoded
                        status = tr("Calibration saved locally", "Kalibrering lagret lokalt")
                    }
                }
                return
            }
            if detector.rejected { break }
            if detector.isArmed && !displayedReady {
                displayedReady = true
                status = selectedMode == .nod ? tr("Nod now", "Nikk nå")
                    : selectedMode == .shake ? tr("Shake your head now", "Rist på hodet nå")
                    : tr("Answer now · yes or no", "Svar nå · ja eller nei")
            }
        }
        status = tr("No reliable gesture; try again while still", "Ingen sikker gest registrert; prøv igjen i ro")
    }
}
