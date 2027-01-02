import SwiftUI

/// Settings → Training. The page has few rows, so all of them are made before
/// it opens. A lazy list made its menus while scrolling, and that stuttered.
/// Each group reads the settings itself, so a change redraws only that group.
struct ATHLTHTrainingSettingsView: View {
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Training", "Trening"))
                        .font(.system(size: 32, design: .serif))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Text(tr("How your workouts start, and what you get along the way.",
                            "Hvordan øktene starter, og hva du får underveis."))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
                .padding(.horizontal, 3)

                ATHLTHTrainingStartCard()

                ATHLTHSettingsGroup(title: tr("Planned workouts", "Planlagte økter")) {
                    PremiumSettingsCard { ATHLTHUsualTrainingTimeRow() }
                }

                messages
                ATHLTHTrainingDuringGroup()
                strength
                alerts
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 40)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHSettingsCanvas())
        .navigationTitle(tr("Training", "Trening"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private var messages: some View {
        ATHLTHSettingsGroup(title: tr("Voice and messages", "Lyd og beskjeder")) {
            PremiumSettingsCard {
                ATHLTHMotionWorkoutDefaultRow()
                SettingsDivider()
                link("waveform", "Audio Coach",
                     tr("Voice, numbers and encouragement", "Stemme, tall og oppmuntring")) {
                    ATHLTHAudioCoachSettingsView()
                }
                SettingsDivider()
                link("location.north.line", tr("Navigation", "Navigasjon"),
                     tr("Turns, and when you leave the route", "Svinger, og når du er på feil vei")) {
                    ATHLTHRouteGuardianSettingsView()
                }
                SettingsDivider()
                link("flag.checkered", "Ghost race",
                     tr("Whether you lead, and by how much", "Om du leder, og med hvor mye")) {
                    ATHLTHGhostUpdatesSettingsView()
                }
                SettingsDivider()
                ATHLTHGuidanceDeliveryRows()
                SettingsDivider()
                link("list.number", tr("Order of messages", "Rekkefølge på beskjeder"),
                     tr("When several come at the same time", "Når flere kommer samtidig")) {
                    ATHLTHGuidancePrioritySettingsView()
                }
            }
        }
    }

    private var strength: some View {
        ATHLTHSettingsGroup(title: tr("Strength", "Styrke")) {
            PremiumSettingsCard {
                link("scalemass", tr("Bar weight", "Stangvekt"),
                     tr("Standard, and your own per exercise", "Standard, og egen vekt per øvelse")) {
                    ATHLTHStrengthBarMassSettingsView()
                }
                SettingsDivider()
                link("ipad", tr("Follow the workout on iPad", "Følg økten på iPad"),
                     tr("Only for you, on the same account", "Bare for deg, på samme konto")) {
                    ATHLTHStrengthLiveSharingSettingsView()
                }
            }
        }
    }

    private var alerts: some View {
        ATHLTHSettingsGroup(title: tr("Notifications", "Varsler")) {
            PremiumSettingsCard {
                link("bell", tr("Notifications", "Varsler"),
                     tr("Reminders, training and friends", "Påminnelser, trening og venner")) {
                    ATHLTHNotificationSettingsView()
                }
                SettingsDivider()
                link("medal", tr("Achievements", "Prestasjoner"),
                     tr("Animation, sound and vibration", "Animasjon, lyd og vibrasjon")) {
                    ATHLTHAchievementSettingsView()
                }
            }
        }
    }

    private func link<Destination: View>(
        _ icon: String, _ title: String, _ subtitle: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            ATHLTHSettingsDeferredDestination(makeContent: destination)
        } label: {
            PremiumSettingsRow(icon: icon, iconTint: ATHLTHTheme.accentDeep,
                               iconBackground: ATHLTHTheme.premiumGoldSoft,
                               title: title, subtitle: subtitle) {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText.opacity(0.72))
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Start

/// The choices behind a workout that starts without a plan, with the result
/// written out, so it is clear what they do together.
private struct ATHLTHTrainingStartCard: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.dynamicTypeSize) private var typeSize

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("When you start", "Når du starter").uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(1.8)
                    .foregroundStyle(ATHLTHTheme.champagne)
                Text(ATHLTHTrainingStartSummary.text(
                    environment: settings.defaultFreeRunEnvironment,
                    countdown: settings.quickRunStartCountdown
                ))
                .font(.system(.title3, design: .serif))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            }

            Rectangle().fill(.white.opacity(0.16)).frame(height: 0.5)

            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 14) { choices }
            } else {
                HStack(alignment: .top, spacing: 10) { choices }
            }

            if settings.quickRunStartCountdown == .five || settings.quickRunStartCountdown == .ten {
                Text(tr("Keep ATHLTH open on your phone until the countdown is done.",
                        "Ha ATHLTH åpen på telefonen til nedtellingen er ferdig."))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHTheme.accentDeep, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
    }

    @ViewBuilder
    private var choices: some View {
        choice(tr("Place", "Sted"), options: RunEnvironment.allCases,
               selection: $settings.defaultFreeRunEnvironment, title: { $0.title })
        choice(tr("Countdown", "Nedtelling"), options: ATHLTHQuickRunCountdownPreference.allCases,
               selection: $settings.quickRunStartCountdown, title: { ATHLTHTrainingStartSummary.short($0) })
        if !ATHLTHDeviceRole.isIPad {
            choice(tr("Device", "Enhet"), options: WorkoutCapturePreference.allCases,
                   selection: $settings.preferredWorkoutCapture, title: { $0.title })
        }
    }

    private func choice<Option: Identifiable & Hashable>(
        _ label: String, options: [Option], selection: Binding<Option>, title: @escaping (Option) -> String
    ) -> some View {
        Menu {
            Picker(label, selection: selection) {
                ForEach(options) { option in Text(title(option)).tag(option) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.78))
                HStack(spacing: 4) {
                    Text(title(selection.wrappedValue))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ATHLTHTheme.champagne)
                }
                .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityValue(title(selection.wrappedValue))
    }
}

/// The sentence on the start card.
enum ATHLTHTrainingStartSummary {
    static func text(environment: RunEnvironment, countdown: ATHLTHQuickRunCountdownPreference) -> String {
        let place: String
        switch environment {
        case .outdoor: place = ATHLTHLocalization.choose(english: "outdoors", norwegian: "ute")
        case .indoor: place = ATHLTHLocalization.choose(english: "indoors", norwegian: "innendørs")
        case .treadmill: place = ATHLTHLocalization.choose(english: "on a treadmill", norwegian: "på tredemølle")
        }
        if countdown == .immediate {
            return ATHLTHLocalization.choose(
                english: "A run without a plan starts \(place), right away.",
                norwegian: "Et løp uten plan starter \(place), med en gang."
            )
        }
        return ATHLTHLocalization.choose(
            english: "A run without a plan starts \(place), after \(countdown.rawValue) seconds.",
            norwegian: "Et løp uten plan starter \(place), etter \(countdown.rawValue) sekunder."
        )
    }

    static func short(_ countdown: ATHLTHQuickRunCountdownPreference) -> String {
        countdown == .immediate
            ? ATHLTHLocalization.choose(english: "None", norwegian: "Ingen")
            : "\(countdown.rawValue) s"
    }
}

// MARK: - Usual time

/// Used for planned workouts without a time of their own, also in the calendar.
struct ATHLTHUsualTrainingTimeRow: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @State private var isChoosing = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        Button { isChoosing = true } label: {
            PremiumSettingsRow(icon: "clock", iconTint: ATHLTHTheme.accentDeep,
                               iconBackground: ATHLTHTheme.premiumGoldSoft,
                               title: tr("Usual training time", "Vanlig treningstid"),
                               subtitle: tr("For workouts without a time, also in the calendar",
                                            "For økter uten klokkeslett, også i kalenderen")) {
                Text(settings.defaultPlannedWorkoutTime, style: .time)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .fixedSize()
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isChoosing) { ATHLTHUsualTrainingTimeSheet() }
    }
}

private struct ATHLTHUsualTrainingTimeSheet: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var time = Date()

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(tr("Usual training time", "Vanlig treningstid"))
                .font(.system(.title3, design: .serif))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .padding(.top, 24)
            DatePicker(tr("Time", "Tid"), selection: $time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(height: 180)
                .clipped()
            Button {
                settings.defaultPlannedWorkoutTime = time
                dismiss()
            } label: {
                Text(tr("Save", "Lagre"))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ATHLTHTheme.accentDeep, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 14)
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
        .onAppear { time = settings.defaultPlannedWorkoutTime }
    }
}

// MARK: - Voice and vibration

/// The switches the recorder and the watch follow. The connection to the watch
/// changes often, so these two rows are redrawn on their own.
private struct ATHLTHGuidanceDeliveryRows: View {
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @State private var configuration = ATHLTHLiveWorkoutSurfaceConfiguration.standard

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(spacing: 0) {
            ATHLTHSettingsToggleRow(
                icon: "speaker.wave.2", title: tr("Spoken messages", "Talte beskjeder"),
                subtitle: tr("Navigation, targets and Ghost race", "Navigasjon, mål og Ghost race"),
                isOn: Binding(get: { configuration.audioAlertsEnabled },
                              set: { isOn in save { $0.audioAlertsEnabled = isOn } })
            )
            SettingsDivider()
            ATHLTHSettingsToggleRow(
                icon: "iphone.radiowaves.left.and.right", title: tr("Vibration", "Vibrasjon"),
                subtitle: tr("On the phone and the watch", "På telefonen og klokken"),
                isOn: Binding(get: { configuration.hapticsEnabled },
                              set: { isOn in save { $0.hapticsEnabled = isOn } })
            )
        }
        .onAppear { configuration = ATHLTHLiveWorkoutPreferencesStore.load() }
    }

    /// Other pages change the same configuration, so it is read again first.
    private func save(_ change: (inout ATHLTHLiveWorkoutSurfaceConfiguration) -> Void) {
        var next = ATHLTHLiveWorkoutPreferencesStore.load()
        change(&next)
        configuration = next
        watchConnection.sendLiveSurfaceConfiguration(next)
    }
}

/// Per athlete. Off until they choose otherwise. Does not turn the AirPods
/// setup itself off, and does not change a workout that is already running.
private struct ATHLTHMotionWorkoutDefaultRow: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var included = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ATHLTHSettingsToggleRow(
            icon: "gyroscope",
            title: "ATHLTH Motion",
            subtitle: tr("On by default in new workouts", "På som standard i nye økter"),
            isOn: Binding(get: { included }, set: { on in
                included = on
                guard session.signedIn, !session.previewModeEnabled else { return }
                ATHLTHMotionWorkoutDefault.setAccountDefault(on, owner: session.profile.userID)
            })
        )
        .onAppear {
            guard session.signedIn else { return }
            included = ATHLTHMotionWorkoutDefault.accountDefault(owner: session.profile.userID)
        }
        .disabled(!session.signedIn || session.previewModeEnabled)
        .accessibilityIdentifier("athlth-motion-default-for-new-workout")
    }
}

// MARK: - During the workout

private struct ATHLTHTrainingDuringGroup: View {
    @EnvironmentObject private var settings: AppSettingsStore

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var showsDimming: Bool { settings.dimWorkoutScreen && settings.keepWorkoutScreenAwake }

    var body: some View {
        ATHLTHSettingsGroup(title: tr("During the workout", "Under økten")) {
            PremiumSettingsCard {
                ATHLTHSettingsToggleRow(
                    icon: "pause.circle", title: tr("Pause when you stop", "Pause når du stopper"),
                    subtitle: tr("When you run or walk outdoors", "Når du løper eller går ute"),
                    isOn: $settings.autoPauseOutdoorWorkouts
                )
                SettingsDivider()
                ATHLTHSettingsToggleRow(
                    icon: "sun.max", title: tr("Keep the screen on", "Hold skjermen på"),
                    subtitle: tr("Until the workout is finished", "Til økten er ferdig"),
                    isOn: $settings.keepWorkoutScreenAwake
                )
                SettingsDivider()
                ATHLTHSettingsToggleRow(
                    icon: "moon", title: tr("Dark screen", "Mørk skjerm"),
                    subtitle: tr("Saves battery. Tap to see the workout", "Sparer strøm. Trykk for å se økten"),
                    isOn: $settings.dimWorkoutScreen
                )
                .disabled(!settings.keepWorkoutScreenAwake)
                .opacity(settings.keepWorkoutScreenAwake ? 1 : 0.45)
                if showsDimming { dimming }
            }
        }
    }

    @ViewBuilder
    private var dimming: some View {
        SettingsDivider()
        PremiumSettingsRow(icon: "timer", iconTint: ATHLTHTheme.accentDeep,
                           iconBackground: ATHLTHTheme.premiumGoldSoft,
                           title: tr("Goes dark after", "Blir mørk etter"),
                           subtitle: tr("When you do not touch it", "Når du ikke rører den")) {
            Menu {
                Picker(tr("Goes dark after", "Blir mørk etter"), selection: $settings.dimWorkoutDelaySeconds) {
                    ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) s").tag($0) }
                }
            } label: {
                ATHLTHSettingsMenuValue(text: "\(settings.dimWorkoutDelaySeconds) s")
            }
        }
        SettingsDivider()
        VStack(spacing: 6) {
            HStack {
                Text(tr("Brightness", "Lysstyrke")).font(.system(size: 16.5, weight: .medium))
                Spacer()
                Text("\(settings.dimWorkoutBrightnessPercent) %")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(ATHLTHTheme.accentDeep)
            }
            .foregroundStyle(ATHLTHTheme.primaryText)
            Slider(value: Binding(
                get: { Double(settings.dimWorkoutBrightnessPercent) },
                set: { settings.dimWorkoutBrightnessPercent = Int($0) }
            ), in: 5...50, step: 5) { Text(tr("Brightness", "Lysstyrke")) }
            .tint(ATHLTHTheme.accentDeep)
        }
        .padding(.leading, 74)
        .padding(.trailing, 16)
        .padding(.vertical, 13)
    }
}

/// A row with a switch, the same on every settings page.
struct ATHLTHSettingsToggleRow: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        PremiumSettingsRow(icon: icon, iconTint: ATHLTHTheme.accentDeep,
                           iconBackground: ATHLTHTheme.premiumGoldSoft, title: title, subtitle: subtitle) {
            Toggle(title, isOn: $isOn).labelsHidden().tint(ATHLTHTheme.accentDeep).fixedSize()
        }
    }
}

/// The chosen value in a row that opens a menu.
struct ATHLTHSettingsMenuValue: View {
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Text(text).font(.subheadline.weight(.semibold)).monospacedDigit()
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(ATHLTHTheme.accentDeep)
        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
        .contentShape(Rectangle())
    }
}
