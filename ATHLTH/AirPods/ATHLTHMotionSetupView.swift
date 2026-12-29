import AVFoundation
import SwiftUI
import UIKit

/// The coach explains everything through the AirPods, and the picture shows
/// the same, so the phone can be put down during the setup.
struct ATHLTHMotionSetupView: View {
    private struct Run: Equatable {
        let id = UUID()
        let kind: ATHLTHMotionSetup.Kind
    }

    let kind: ATHLTHMotionSetup.Kind
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @AppStorage("athlth.airpods.recognizedAudioRoute") private var recognizedUID = ""
    @AppStorage(ATHLTHCoachQuestionListener.calibrationKey) private var storedCalibration = Data()
    @State private var setup = ATHLTHMotionSetup()
    @State private var route = ATHLTHAirPodsRoute.current()
    @State private var run: Run?
    @State private var volumeIsLow = false
    @State private var savedNow = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var connected: Bool { route.isRecognized(rememberedUID: recognizedUID) }

    var body: some View {
        content
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .task(id: run) {
                guard let run else { return }
                await start(run.kind)
            }
            .task { await followVolume() }
            .onAppear {
                route = ATHLTHAirPodsRoute.current()
                // Trying a question needs no introduction.
                if kind == .question && connected { run = Run(kind: .question) }
            }
            .onDisappear {
                run = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .background, setup.isRunning else { return }
                run = nil
                setup.stop(.interrupted)
            }
            .onChange(of: setup.isRunning) { _, running in
                // The screen must not lock while the athlete only uses the head.
                UIApplication.shared.isIdleTimerDisabled = running
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .receive(on: RunLoop.main)) { _ in
                route = ATHLTHAirPodsRoute.current()
            }
            .accessibilityIdentifier("athlth-motion-setup")
    }

    // MARK: Layout

    private var content: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(spacing: 26) {
                    ATHLTHMotionDial(track: track, symbol: symbol, pitch: setup.pitch,
                                     yaw: setup.yaw, isActive: setup.moment == .move && setup.isRunning)
                    VStack(spacing: 10) {
                        Text(title)
                            .font(.system(.title, design: .serif))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(message)
                            .font(.body)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .multilineTextAlignment(.center)
                    .accessibilityElement(children: .combine)
                    if setup.step == .nod || setup.step == .shake { repetitions }
                    if showsOutput { output }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            buttons
        }
    }

    private var topBar: some View {
        HStack(spacing: 16) {
            Button(tr("Close", "Lukk"), systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(width: 44, height: 44)
                .background(ATHLTHPlanDesign.surface, in: Circle())
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(index < progress ? ATHLTHTheme.primaryAction : ATHLTHTheme.accentSoft)
                        .frame(height: 4)
                }
            }
            .opacity(progress > 0 && kind == .full ? 1 : 0)
            .accessibilityElement()
            .accessibilityLabel(tr("Step \(progress) of 4", "Steg \(progress) av 4"))
            .accessibilityHidden(progress == 0 || kind == .question)
            Color.clear.frame(width: 44, height: 1)
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
    }

    private var repetitions: some View {
        HStack(spacing: 12) {
            ForEach(0..<ATHLTHMotionSetupRound.repetitions, id: \.self) { index in
                Image(systemName: index < setup.counted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(index < setup.counted ? ATHLTHTheme.vitality : ATHLTHTheme.mutedText.opacity(0.5))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(tr("\(setup.counted) of \(ATHLTHMotionSetupRound.repetitions) done",
                               "\(setup.counted) av \(ATHLTHMotionSetupRound.repetitions) er gjort"))
    }

    /// The answer to «I hear nothing», right where the question comes up.
    private var output: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(connected ? (route.name ?? "AirPods") : tr("AirPods are not selected", "AirPods er ikke valgt"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(outputHelp)
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Spacer(minLength: 0)
            ATHLTHAudioRouteControl(compact: true)
        }
        .padding(16)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: ATHLTHPlanDesign.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: ATHLTHPlanDesign.cardRadius)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
        }
    }

    private var buttons: some View {
        VStack(spacing: 6) {
            switch setup.step {
            case .ready:
                Button(tr("Start", "Start")) { run = Run(kind: kind) }
                    .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
                    .disabled(!connected)
                    .accessibilityIdentifier("athlth-motion-setup-start")
            case .done:
                Button(tr("Done", "Ferdig")) { dismiss() }
                    .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
                secondary(tr("Try the question again", "Prøv spørsmålet igjen")) { run = Run(kind: .question) }
            case .stopped(let problem):
                if problem == .noPermission {
                    Button(tr("Open Settings", "Åpne Innstillinger")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
                } else {
                    Button(tr("Try again", "Prøv igjen")) { run = Run(kind: retryKind) }
                        .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
                        .disabled(!connected)
                }
                secondary(tr("Close", "Lukk")) { dismiss() }
            case .hello, .nod, .shake, .question:
                EmptyView()
            }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .frame(maxWidth: .infinity, minHeight: 46)
    }

    // MARK: Words and pictures for each step

    private var progress: Int {
        switch setup.step {
        case .hello: return 1
        case .nod: return 2
        case .shake: return 3
        case .question, .done: return 4
        case .ready, .stopped: return 0
        }
    }

    private var track: ATHLTHMotionDial.Track? {
        switch setup.step {
        case .nod: return .vertical
        case .shake: return .horizontal
        case .question: return .both
        case .ready, .hello, .done, .stopped: return nil
        }
    }

    private var symbol: String {
        switch setup.step {
        case .done: return "checkmark"
        case .stopped: return "exclamationmark.triangle"
        case .hello: return "waveform"
        case .ready, .nod, .shake, .question: return route.symbol
        }
    }

    private var title: String {
        let still = setup.moment == .holdStill
        let move = setup.moment == .move
        switch setup.step {
        case .ready:
            return tr("Answer with your head", "Svar med hodet")
        case .hello:
            return tr("Can you hear the coach?", "Hører du coachen?")
        case .nod:
            if move { return tr("Nod now", "Nikk nå") }
            return still ? tr("Hold still", "Hold hodet i ro") : tr("Nod for yes", "Nikk for ja")
        case .shake:
            if move { return tr("Shake now", "Rist nå") }
            return still ? tr("Hold still", "Hold hodet i ro") : tr("Shake for no", "Rist for nei")
        case .question:
            return move ? tr("Answer now", "Svar nå") : tr("A real question", "Et ekte spørsmål")
        case .done:
            guard let answer = setup.answer else {
                return kind == .full ? tr("Setup is saved", "Oppsettet er lagret")
                                     : tr("I missed your answer", "Fikk ikke med svaret")
            }
            return answer == .yes ? tr("You answered yes", "Du svarte ja") : tr("You answered no", "Du svarte nei")
        case .stopped(let problem):
            return problemText(problem).title
        }
    }

    private var message: String {
        switch setup.step {
        case .ready:
            return tr("Put in your AirPods and sit or stand still. The coach tells you what to do. It takes about half a minute.",
                      "Ta på deg AirPods, og sitt eller stå i ro. Coachen sier hva du skal gjøre. Det tar omtrent et halvt minutt.")
        case .hello:
            return tr("The rest is explained in your ears.", "Resten blir forklart i ørene dine.")
        case .nod:
            return tr("One calm nod, and back to the middle.", "Ett rolig nikk, og tilbake til midten.")
        case .shake:
            return tr("One calm shake, and back to the middle.", "Én rolig risting, og tilbake til midten.")
        case .question:
            return tr("Nod for yes, or shake your head for no.", "Nikk for ja, eller rist på hodet for nei.")
        case .done:
            return setup.answer == nil
                ? tr("Hold still until the coach has finished, and then answer.",
                     "Hold hodet i ro til coachen er ferdig med å snakke, og svar så.")
                : tr("This is how you answer Audio Coach during strength workouts.",
                     "Slik svarer du Audio Coach i styrkeøkter.")
        case .stopped(let problem):
            return problemText(problem).message
        }
    }

    private func problemText(_ problem: ATHLTHMotionSetup.Problem) -> (title: String, message: String) {
        switch problem {
        case .noAirPods:
            return (tr("Lost your AirPods", "Mistet AirPods"),
                    tr("Put them back in and select them below.", "Ta dem på igjen, og velg dem nedenfor."))
        case .noPermission:
            return (tr("ATHLTH cannot read movement", "ATHLTH får ikke lese bevegelse"),
                    tr("Turn on Motion & Fitness for ATHLTH in Settings.",
                       "Slå på Bevegelse og kondisjon for ATHLTH i Innstillinger."))
        case .noSensor:
            return (tr("No movement from your AirPods", "Får ingen bevegelse fra AirPods"),
                    tr("Check that both are in your ears. Some older models cannot measure movement.",
                       "Sjekk at begge sitter i ørene. Noen eldre modeller kan ikke måle bevegelse."))
        case .noSound:
            return (tr("Could not play sound", "Fikk ikke spilt av lyd"),
                    tr("End calls and recordings, and try again.", "Avslutt samtaler og opptak, og prøv igjen."))
        case .noMovement:
            return (tr("Did not catch the movement", "Fikk ikke med bevegelsen"),
                    tr("Hold still until you hear the sound. Then move once, and back to the middle.",
                       "Hold hodet i ro til du hører lyden. Gjør så bevegelsen én gang, og tilbake til midten."))
        case .interrupted:
            return (tr("The setup stopped", "Oppsettet stoppet"),
                    tr("It cannot run in the background or during a workout.",
                       "Det kan ikke kjøre i bakgrunnen eller under en økt."))
        }
    }

    private var showsOutput: Bool {
        switch setup.step {
        case .ready, .hello, .stopped: return true
        case .nod, .shake, .question, .done: return false
        }
    }

    private var outputHelp: String {
        if !connected { return tr("Tap the symbol to choose them.", "Trykk på symbolet for å velge dem.") }
        if volumeIsLow { return tr("The volume is low. Turn it up a little.", "Volumet er lavt. Skru det opp litt.") }
        return setup.step == .hello
            ? tr("Hear nothing? Turn up the volume.", "Hører du ingenting? Skru opp volumet.")
            : tr("The sound is played here.", "Lyden spilles av her.")
    }

    // MARK: Running

    /// The movements are not learned again when only the question failed.
    private var retryKind: ATHLTHMotionSetup.Kind { savedNow ? .question : kind }

    @MainActor
    private func start(_ kind: ATHLTHMotionSetup.Kind) async {
        guard let uid = route.uid, connected else { return }
        let owner = session.profile.userID
        let request = ATHLTHMotionSetup.Request(
            kind: kind, owner: owner, routeUID: uid,
            saved: ATHLTHCoachQuestionListener.savedCalibration(in: storedCalibration, owner: owner),
            voice: ATHLTHMotionSetupVoice.Choice(
                voiceIdentifier: settings.audioCoachVoiceIdentifier, language: settings.audioCoachLanguage,
                rate: settings.audioCoachSpeechRate, volume: settings.audioCoachSpeechVolume)
        )
        await setup.run(request) {
            if ATHLTHAirPodsRoute.current().uid != uid { return .noAirPods }
            guard session.profile.userID == owner, phoneWorkout.active == nil,
                  !watchConnection.hasActiveWatchWorkout,
                  !ATHLTHWorkoutRecordingArbiter.hasPendingLaunch else { return .interrupted }
            return nil
        } save: { calibration in
            guard let data = try? JSONEncoder().encode(calibration) else { return }
            storedCalibration = data
            savedNow = true
            watchConnection.updateWatchHeadCalibration(calibration, ownerID: owner)
        }
    }

    private func followVolume() async {
        while !Task.isCancelled {
            let low = AVAudioSession.sharedInstance().outputVolume < 0.2
            if low != volumeIsLow { volumeIsLow = low }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
    }
}
