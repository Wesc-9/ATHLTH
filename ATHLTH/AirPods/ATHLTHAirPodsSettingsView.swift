import AVFoundation
import SwiftUI

/// What the AirPods do for a workout: the coach's voice, answers and pulse.
struct ATHLTHAirPodsSettingsView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @ObservedObject private var preview = ATHLTHAudioCoachPreviewSpeaker.shared
    @AppStorage("athlth.airpods.recognizedAudioRoute") private var recognizedUID = ""
    @AppStorage("athlth.airpods.liveSensorPilot") private var usesPulse = false
    @AppStorage(ATHLTHCoachQuestionListener.calibrationKey) private var storedCalibration = Data()
    @AppStorage(ATHLTHCoachQuestionListener.enabledOwnerKey) private var motionOwner = ""
    @State private var route = ATHLTHAirPodsRoute.current()

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var connected: Bool { route.isRecognized(rememberedUID: recognizedUID) }
    /// Recognized only because the athlete said so, not by name.
    private var rememberedByHand: Bool { connected && !route.isRecognized(rememberedUID: "") }

    var body: some View {
        ATHLTHSettingsScreen(title: "AirPods",
            subtitle: tr("Your coach in your ears", "Coachen i ørene")) {
            device
            ATHLTHSettingsGroup(title: tr("During your workout", "Under økten")) {
                PremiumSettingsCard {
                    coachRow
                    SettingsDivider()
                    if session.signedIn && !session.previewModeEnabled {
                        motionRow
                        SettingsDivider()
                    }
                    askRow
                    SettingsDivider()
                    pulseRow
                }
                Text(tr("Pulse needs AirPods Pro 3 and access to Apple Health. It is used in workouts you start on your iPhone. Workouts on Apple Watch use the Watch.",
                        "Puls krever AirPods Pro 3 og tilgang til Apple Helse. Den brukes i økter du starter på iPhone. Økter på Apple Watch bruker klokken."))
                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText).padding(.horizontal, 16)
            }
        }
        .onAppear { route = ATHLTHAirPodsRoute.current() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)) { _ in
            route = ATHLTHAirPodsRoute.current()
        }
        .onDisappear { if preview.isPlaying { preview.stop() } }
    }

    // MARK: The device

    private var device: some View {
        PremiumSettingsCard {
            HStack(spacing: 16) {
                Image(systemName: connected ? route.symbol : "airpodspro")
                    .font(.system(size: 34))
                    .foregroundStyle(connected ? ATHLTHTheme.accentDeep : ATHLTHTheme.mutedText)
                    .frame(width: 74, height: 74)
                    .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text(connected ? (route.name ?? "AirPods") : tr("No AirPods", "Ingen AirPods"))
                        .font(.system(size: 21, design: .serif))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    HStack(spacing: 7) {
                        Circle()
                            .fill(connected ? ATHLTHTheme.vitality : ATHLTHTheme.mutedText.opacity(0.5))
                            .frame(width: 8, height: 8)
                        Text(connected ? tr("Connected", "Tilkoblet") : tr("Not connected", "Ikke tilkoblet"))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
                Spacer(minLength: 0)
                ATHLTHAudioRouteControl(compact: true)
            }
            .padding(18)
            Divider().overlay(ATHLTHTheme.divider)
            if connected { soundCheck } else { connectHelp }
            if rememberedByHand {
                Button(tr("These are not my AirPods", "Dette er ikke mine AirPods")) { recognizedUID = "" }
                    .font(.footnote)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private var soundCheck: some View {
        Button {
            if preview.isPlaying {
                preview.stop()
            } else {
                preview.speak(
                    language: settings.audioCoachLanguage, voiceIdentifier: settings.audioCoachVoiceIdentifier,
                    speechRate: settings.audioCoachSpeechRate, speechVolume: settings.audioCoachSpeechVolume,
                    duckOtherAudio: settings.audioCoachDuckOtherAudio, speechStyle: settings.audioCoachSpeechStyle,
                    muteOtherAudio: settings.audioCoachMuteOtherAudio
                )
            }
        } label: {
            Label(preview.isPlaying ? tr("Stop", "Stopp") : tr("Hear the coach", "Hør coachen"),
                  systemImage: preview.isPlaying ? "stop.fill" : "play.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-airpods-sound-check")
    }

    private var outputName: String { route.name ?? tr("another device", "en annen enhet") }

    private var connectHelp: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(route.uid == nil
                ? tr("Put them in your ears, or tap the symbol above to choose them.",
                     "Ta dem i ørene, eller trykk på symbolet over for å velge dem.")
                : tr("The sound goes to \(outputName).", "Lyden går til \(outputName)."))
                .font(.footnote)
                .foregroundStyle(ATHLTHTheme.mutedText)
            if let uid = route.uid {
                Button(tr("These are my AirPods", "Dette er mine AirPods")) { recognizedUID = uid }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
    }

    // MARK: What they are used for

    private var coachRow: some View {
        NavigationLink { ATHLTHAudioCoachSettingsView() } label: {
            PremiumSettingsRow(icon: "waveform", iconTint: ATHLTHTheme.accentDeep, title: "Audio Coach",
                subtitle: tr("Voice, volume and when it speaks", "Stemme, lydstyrke og når den snakker")) { chevron }
        }
        .buttonStyle(.plain)
    }

    private var motionRow: some View {
        NavigationLink { ATHLTHMotionSettingsView() } label: {
            PremiumSettingsRow(icon: "gyroscope", iconTint: ATHLTHTheme.accentDeep, title: "ATHLTH Motion",
                subtitle: tr("Nod for yes, shake for no", "Nikk for ja, rist for nei")) {
                HStack(spacing: 8) {
                    Text(motionStatus)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    chevron
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-airpods-motion")
    }

    private var askRow: some View {
        NavigationLink { ATHLTHAskCoachSetupView() } label: {
            PremiumSettingsRow(icon: "mic", iconTint: ATHLTHTheme.accentDeep, title: tr("Ask your coach", "Spør coachen"),
                subtitle: tr("Hold an AirPod, or tap the button in your workout",
                             "Hold inne på AirPod-en, eller trykk på knappen i økten")) { chevron }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-airpods-ask-coach")
    }

    @ViewBuilder
    private var pulseRow: some View {
        if #available(iOS 26.0, *) {
            PremiumSettingsRow(icon: "heart", iconTint: ATHLTHTheme.accentDeep,
                title: tr("Pulse from AirPods", "Puls fra AirPods"),
                subtitle: tr("Beta", "Beta")) {
                Toggle(tr("Pulse from AirPods", "Puls fra AirPods"), isOn: $usesPulse)
                    .labelsHidden()
                    .tint(ATHLTHTheme.accentDeep)
                    .accessibilityIdentifier("athlth-airpods-pulse")
            }
        } else {
            PremiumSettingsRow(icon: "heart", iconTint: ATHLTHTheme.mutedText,
                title: tr("Pulse from AirPods", "Puls fra AirPods"),
                subtitle: tr("Needs iOS 26", "Krever iOS 26")) { EmptyView() }
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").foregroundStyle(ATHLTHTheme.mutedText.opacity(0.72))
    }

    private var motionStatus: String {
        let owner = session.profile.userID
        guard motionOwner == owner.uuidString else { return tr("Off", "Av") }
        return ATHLTHCoachQuestionListener.savedCalibration(in: storedCalibration, owner: owner) == nil
            ? tr("Set up", "Sett opp") : tr("Ready", "Klar")
    }
}
