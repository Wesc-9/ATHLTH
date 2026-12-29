import AVFoundation
import SwiftUI

/// Answer Audio Coach with the head: turn it on, set it up once, try it.
struct ATHLTHMotionSettingsView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @AppStorage("athlth.airpods.recognizedAudioRoute") private var recognizedUID = ""
    @AppStorage(ATHLTHCoachQuestionListener.calibrationKey) private var storedCalibration = Data()
    @AppStorage(ATHLTHCoachQuestionListener.enabledOwnerKey) private var enabledOwner = ""
    @State private var route = ATHLTHAirPodsRoute.current()
    @State private var opened: Opened?
    @State private var confirmsRemoval = false

    private enum Opened: String, Identifiable {
        case full, question
        var id: String { rawValue }
        var kind: ATHLTHMotionSetup.Kind { self == .full ? .full : .question }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var available: Bool { session.signedIn && !session.previewModeEnabled }
    private var isOn: Bool { available && enabledOwner == session.profile.userID.uuidString }
    private var connected: Bool { route.isRecognized(rememberedUID: recognizedUID) }
    private var isSetUp: Bool {
        ATHLTHCoachQuestionListener.savedCalibration(in: storedCalibration, owner: session.profile.userID) != nil
    }
    private var workoutIsActive: Bool {
        phoneWorkout.active != nil || watchConnection.hasActiveWatchWorkout ||
            ATHLTHWorkoutRecordingArbiter.hasPendingLaunch
    }

    private var onBinding: Binding<Bool> {
        Binding(get: { isOn }, set: { on in
            guard available else { return }
            enabledOwner = on ? session.profile.userID.uuidString : ""
        })
    }

    var body: some View {
        ATHLTHSettingsScreen(title: "ATHLTH Motion",
            subtitle: tr("Answer Audio Coach with your head", "Svar Audio Coach med hodet")) {
            PremiumSettingsCard {
                PremiumSettingsRow(icon: "gyroscope", iconTint: ATHLTHTheme.accentDeep,
                    iconBackground: ATHLTHTheme.premiumGoldSoft, title: "ATHLTH Motion",
                    subtitle: isOn ? tr("On", "På") : tr("Off · Audio Coach asks no questions",
                                                          "Av · Audio Coach stiller ingen spørsmål")) {
                    Toggle("ATHLTH Motion", isOn: onBinding)
                        .labelsHidden()
                        .tint(ATHLTHTheme.accentDeep)
                        .disabled(!available)
                        .accessibilityIdentifier("athlth-motion-enabled")
                }
            }
            if isOn {
                setupCard
                answers
            }
            ATHLTHSettingsGroup(title: "Apple Watch") {
                PremiumSettingsCard {
                    PremiumSettingsRow(icon: "applewatch", iconTint: ATHLTHTheme.accentDeep,
                        title: tr("Count repetitions", "Telle repetisjoner"),
                        subtitle: tr("Turned on on the Watch: More → ATHLTH Motion",
                                     "Slås på i klokken: Mer → ATHLTH Motion")) { EmptyView() }
                }
            }
            if isSetUp {
                Button(tr("Delete the setup", "Slett oppsettet"), role: .destructive) { confirmsRemoval = true }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            Text(tr("Only how much you nod and shake is saved, on your iPhone and Apple Watch. The movements themselves are never saved or sent anywhere.",
                    "Bare hvor mye du nikker og rister lagres, på iPhone og Apple Watch. Selve bevegelsene lagres aldri og sendes ingen steder."))
                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText).padding(.horizontal, 16)
        }
        .onAppear { route = ATHLTHAirPodsRoute.current() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)) { _ in
            route = ATHLTHAirPodsRoute.current()
        }
        .fullScreenCover(item: $opened) { ATHLTHMotionSetupView(kind: $0.kind) }
        .confirmationDialog(tr("Delete the setup?", "Slette oppsettet?"), isPresented: $confirmsRemoval,
                            titleVisibility: .visible) {
            Button(tr("Delete", "Slett"), role: .destructive) {
                storedCalibration = Data()
                watchConnection.updateWatchHeadCalibration(nil, ownerID: session.profile.userID)
            }
        } message: {
            Text(tr("Audio Coach cannot ask questions until you set it up again.",
                    "Audio Coach kan ikke stille spørsmål før du setter det opp igjen."))
        }
    }

    // MARK: Setup

    private var setupCard: some View {
        PremiumSettingsCard {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: connected ? route.symbol : "airpodspro")
                        .font(.system(size: 26))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(width: 56, height: 56)
                        .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(statusTitle)
                            .font(.system(size: 20, design: .serif))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                        Text(statusDetail)
                            .font(.footnote)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    Spacer(minLength: 0)
                    if !connected { ATHLTHAudioRouteControl(compact: true) }
                }
                VStack(spacing: 4) {
                    Button(isSetUp ? tr("Try a question", "Prøv et spørsmål") : tr("Set up", "Sett opp")) {
                        opened = isSetUp ? .question : .full
                    }
                    .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
                    .accessibilityIdentifier("athlth-motion-open-setup")
                    if isSetUp {
                        Button(tr("Set up again", "Sett opp på nytt")) { opened = .full }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .disabled(!connected || workoutIsActive)
            }
            .padding(18)
        }
    }

    private var statusTitle: String {
        if isSetUp { return tr("Ready to use", "Klar til bruk") }
        return tr("Not set up yet", "Ikke satt opp ennå")
    }

    private var statusDetail: String {
        if workoutIsActive { return tr("Finish your workout first.", "Fullfør økten først.") }
        if !connected {
            return tr("Put in your AirPods, or choose them here.", "Ta på deg AirPods, eller velg dem her.")
        }
        return isSetUp
            ? (route.name ?? "AirPods")
            : tr("The coach guides you. About half a minute.", "Coachen veileder deg. Omtrent et halvt minutt.")
    }

    // MARK: How to answer

    private var answers: some View {
        ATHLTHSettingsGroup(title: tr("How to answer", "Slik svarer du")) {
            HStack(spacing: 12) {
                answer("arrow.up.and.down", tr("Yes", "Ja"), tr("Nod once", "Nikk én gang"))
                answer("arrow.left.and.right", tr("No", "Nei"), tr("Shake once", "Rist én gang"))
            }
            Text(tr("You choose the questions in Audio Coach when you make a strength workout.",
                    "Spørsmålene velger du i Audio Coach når du lager en styrkeøkt."))
                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText).padding(.horizontal, 16)
        }
    }

    private func answer(_ symbol: String, _ title: String, _ detail: String) -> some View {
        PremiumSettingsCard {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(height: 32)
                Text(title)
                    .font(.system(size: 20, design: .serif))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            .padding(.vertical, 18)
        }
        .accessibilityElement(children: .combine)
    }
}
