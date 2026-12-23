import SwiftUI

/// One Quick Run start bar. A tap launches now; holding either button
/// opens the existing immediate, countdown and delayed-start choices.
struct ATHLTHQuickRunStartFooter: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    let watchAvailable: Bool
    let canStart: Bool
    let starting: Bool
    let scheduledDate: Date?
    let defaultCountdownSeconds: Int
    let onIPhonePreferred: () -> Void
    let onWatchPreferred: () -> Void
    let onIPhoneNow: () -> Void
    let onWatchNow: () -> Void
    let onWatchCountDown: () -> Void
    let onWatchManual: () -> Void
    let onDelay: (WorkoutCaptureDevice, Int) -> Void
    let onCancelDelay: () -> Void
    var simpleMode = false

    private var watchSelection = ATHLTHWatchLaunchSelection()
    @State private var showingWatchChoice = false
    @State private var customDevice: WorkoutCaptureDevice = .iPhone
    @State private var customMinutes = 2
    @State private var showingCustomDelay = false
    @State private var simpleDevice: WorkoutCaptureDevice = .iPhone

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if simpleMode {
                simpleStartControls
            } else {
            Text(ATHLTHLocalization.choose(
                english: "START WORKOUT WITH", norwegian: "START ØKT MED"
            ))
            .font(.system(size: 10, weight: .bold))
            .tracking(1.8)
            .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHTrainDesign.secondary))

            HStack(spacing: 10) {
                deviceButton(.iPhone, label: "iPhone", icon: "iphone")
                deviceButton(.appleWatch, label: ATHLTHLocalization.choose(english: "Watch", norwegian: "Klokke"), icon: "applewatch")
            }
            }

            if let scheduledDate {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                    Text(ATHLTHLocalization.choose(
                        english: "Starts at ", norwegian: "Starter kl. "
                    ) + scheduledDate.formatted(date: .omitted, time: .shortened))
                    Spacer()
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    ), action: onCancelDelay)
                }
                .font(.caption)
                .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze))
            } else if !simpleMode {
                Text(defaultCountdownSeconds > 0
                    ? ATHLTHLocalization.choose(
                        english: "Starts after \(defaultCountdownSeconds) seconds · hold for other start options.",
                        norwegian: "Starter etter \(defaultCountdownSeconds) sekunder · hold inne for andre startvalg.")
                    : ATHLTHLocalization.choose(
                        english: "Tap to start now · hold a button for more start options.",
                        norwegian: "Trykk for å starte nå · hold inne for startvalg."))
                .font(.caption2)
                .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHTrainDesign.secondary))
            }
        }
        .padding(14)
        .background {
            if advancedColors { ATHLTHAdvancedWorkoutPalette.canvas } else { Rectangle().fill(.regularMaterial) }
        }
        .overlay(alignment: .top) {
            (advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHTrainDesign.rule).opacity(0.7).frame(height: 0.7)
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Choose watch", norwegian: "Velg klokke"),
                            isPresented: $showingWatchChoice, titleVisibility: .visible) {
            ATHLTHWatchLaunchChoices(
                appleAvailable: watchAvailable && canStart && !starting,
                garminAvailable: false,
                garminConnected: watchSelection.garminDataConnected,
                onAppleWatch: onWatchPreferred, onGarmin: nil
            )
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Only watches ready for live recording can start a workout.",
                norwegian: "Kun klokker som er klare for live-registrering kan starte en økt."
            ))
        }
        .sheet(isPresented: $showingCustomDelay) {
            NavigationStack {
                Form {
                    Stepper(value: $customMinutes, in: 1...120) {
                        Text(ATHLTHLocalization.format(
                            english: "Start in %d minutes",
                            norwegian: "Start om %d minutter",
                            customMinutes
                        ))
                    }
                    Text(ATHLTHLocalization.choose(
                        english: "The iPhone app must be active to launch a delayed Quick Train workout. Reopen it if it is suspended.",
                        norwegian: "iPhone-appen må være aktiv for å starte en utsatt hurtigøkt. Åpne appen igjen hvis den er satt på pause."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .navigationTitle(ATHLTHLocalization.choose(
                    english: "Delayed start", norwegian: "Utsatt start"
                ))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Cancel", norwegian: "Avbryt"
                        )) { showingCustomDelay = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Set start", norwegian: "Velg start"
                        )) {
                            showingCustomDelay = false
                            onDelay(customDevice, customMinutes * 60)
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var resolvedSimpleDevice: WorkoutCaptureDevice { simpleDevice }

    private var simpleDeviceAvailable: Bool {
        simpleDevice == .iPhone || watchAvailable
    }

    private var simpleStartControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Menu {
                    Button { simpleDevice = .iPhone } label: {
                        Label("iPhone", systemImage: simpleDevice == .iPhone ? "checkmark" : "iphone")
                    }
                    if watchAvailable {
                        Button { simpleDevice = .appleWatch } label: {
                            Label("Apple Watch", systemImage: simpleDevice == .appleWatch ? "checkmark" : "applewatch")
                        }
                    }
                } label: {
                    Label(resolvedSimpleDevice == .appleWatch ? "Apple Watch" : "iPhone",
                          systemImage: resolvedSimpleDevice == .appleWatch ? "applewatch" : "iphone")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .disabled(starting)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Choose recording device", norwegian: "Velg enhet for registrering"))
                Spacer(minLength: 4)
                Menu {
                    Button {
                        if resolvedSimpleDevice == .appleWatch { onWatchNow() }
                        else { onIPhoneNow() }
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Start now", norwegian: "Start nå"),
                              systemImage: "play.fill")
                    }
                    if resolvedSimpleDevice == .appleWatch {
                        Button(action: onWatchCountDown) {
                            Label(ATHLTHLocalization.choose(
                                english: "30-second countdown", norwegian: "30 sekunder nedtelling"),
                                  systemImage: "timer")
                        }
                        Button(action: onWatchManual) {
                            Label(ATHLTHLocalization.choose(
                                english: "Start on Watch", norwegian: "Start på klokken"),
                                  systemImage: "applewatch")
                        }
                    }
                    ForEach([30, 60, 300, 600], id: \.self) { seconds in
                        Button {
                            onDelay(resolvedSimpleDevice, seconds)
                        } label: {
                            Text(ATHLTHLocalization.choose(
                                english: "Start in ", norwegian: "Start om ") +
                                (seconds == 30 ? "30 s" : "\(seconds / 60) min"))
                        }
                    }
                    Button {
                        customDevice = resolvedSimpleDevice
                        customMinutes = 2
                        showingCustomDelay = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Choose delay", norwegian: "Velg utsatt start"), systemImage: "clock")
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Start options", norwegian: "Startvalg"), systemImage: "ellipsis.circle")
                        .font(.subheadline)
                        .frame(minHeight: 44)
                }
                .disabled(!canStart || starting || !simpleDeviceAvailable)
            }
            .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze))

            if !canStart && !starting {
                Label(ATHLTHLocalization.choose(
                    english: "Choose the missing workout content before starting.",
                    norwegian: "Velg manglende øktinnhold før du starter."), systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHTrainDesign.secondary))
            }
            if !simpleDeviceAvailable {
                Label(ATHLTHLocalization.choose(
                    english: "Apple Watch unavailable. Choose iPhone or reconnect your watch.",
                    norwegian: "Apple Watch er ikke tilgjengelig. Velg iPhone eller koble til klokken igjen."),
                      systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                if resolvedSimpleDevice == .appleWatch { onWatchPreferred() }
                else { onIPhonePreferred() }
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Start workout", norwegian: "Start trening"), systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink), in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .disabled(!canStart || starting || scheduledDate != nil || !simpleDeviceAvailable)
            .opacity(canStart && !starting && scheduledDate == nil && simpleDeviceAvailable ? 1 : 0.45)
            .accessibilityIdentifier("athlth-simple-run-start")
            if defaultCountdownSeconds > 0 && scheduledDate == nil {
                Text(ATHLTHLocalization.choose(
                    english: "Starts after \(defaultCountdownSeconds) seconds",
                    norwegian: "Starter etter \(defaultCountdownSeconds) sekunder"))
                    .font(.caption)
                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHTrainDesign.secondary))
            }
        }
    }

    private func deviceButton(
        _ device: WorkoutCaptureDevice,
        label: String, icon: String
    ) -> some View {
        let enabled = canStart && !starting &&
            (device == .iPhone || watchAvailable || watchSelection.garminDataConnected)
        return Button {
            if device == .iPhone { onIPhonePreferred() }
            else if watchSelection.resolve(apple: watchAvailable, garmin: false) == .appleWatch { onWatchPreferred() }
            else { showingWatchChoice = true }
        } label: {
            Label(label, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : Color.white)
                .frame(maxWidth: .infinity, minHeight: 49)
                .background(
                    (advancedColors ? ATHLTHAdvancedWorkoutPalette.gold : ATHLTHTrainDesign.bronze).gradient,
                    in: RoundedRectangle(cornerRadius: 15)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .contextMenu {
            if device == .iPhone {
                Button(action: onIPhoneNow) {
                    Label(ATHLTHLocalization.choose(english: "Start now", norwegian: "Start nå"),
                          systemImage: "play.fill")
                }
            } else {
                ATHLTHWatchLaunchChoices(
                    appleAvailable: watchAvailable && canStart && !starting,
                    garminAvailable: false, garminConnected: watchSelection.garminDataConnected,
                    onAppleWatch: onWatchNow, onGarmin: nil
                )
            }
            if device == .appleWatch && watchAvailable {
                Button(action: onWatchCountDown) {
                    Label(ATHLTHLocalization.choose(
                        english: "Countdown · 30 seconds",
                        norwegian: "Nedtelling · 30 sekunder"
                    ), systemImage: "timer")
                }
                Button(action: onWatchManual) {
                    Label(ATHLTHLocalization.choose(
                        english: "Start on Watch", norwegian: "Start på klokken"
                    ), systemImage: "applewatch")
                }
            }
            if device == .iPhone || watchAvailable {
            Menu {
                ForEach([30, 60, 300, 600], id: \.self) { seconds in
                    Button(seconds == 30
                        ? ATHLTHLocalization.choose(
                            english: "30 seconds", norwegian: "30 sekunder"
                          ) : "\(seconds / 60) min"
                    ) {
                        onDelay(device, seconds)
                    }
                }
                Button {
                    customDevice = device
                    customMinutes = 2
                    showingCustomDelay = true
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Choose duration…", norwegian: "Velg tid …"
                    ), systemImage: "clock")
                }
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Start later", norwegian: "Start om X tid"
                ), systemImage: "clock")
            }
            }
        }
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Tap to start now, or hold to schedule.",
            norwegian: "Trykk for å starte nå, eller hold for å velge tidspunkt."
        ))
    }
}


/// Simple start for activities without delayed-start options. Choosing a
/// device is UI state only; existing launch callbacks remain authoritative.
struct ATHLTHSimpleDeviceStartBar: View {
    let watchAvailable: Bool
    let starting: Bool
    var supportingText: String? = nil
    let onStart: (WorkoutCaptureDevice) -> Void

    @State private var device: WorkoutCaptureDevice

    init(watchAvailable: Bool, starting: Bool, preferWatch: Bool = false,
         supportingText: String? = nil,
         onStart: @escaping (WorkoutCaptureDevice) -> Void) {
        self.watchAvailable = watchAvailable
        self.starting = starting
        self.supportingText = supportingText
        self.onStart = onStart
        _device = State(initialValue: preferWatch && watchAvailable ? .appleWatch : .iPhone)
    }

    private var deviceAvailable: Bool { device == .iPhone || watchAvailable }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                Button { device = .iPhone } label: {
                    Label("iPhone", systemImage: device == .iPhone ? "checkmark" : "iphone")
                }
                if watchAvailable {
                    Button { device = .appleWatch } label: {
                        Label("Apple Watch", systemImage: device == .appleWatch ? "checkmark" : "applewatch")
                    }
                }
            } label: {
                Label(device == .appleWatch ? "Apple Watch" : "iPhone",
                      systemImage: device == .appleWatch ? "applewatch" : "iphone")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(minHeight: 44)
            }
            .disabled(starting)
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Choose recording device", norwegian: "Velg enhet for registrering"))

            if !deviceAvailable {
                Label(ATHLTHLocalization.choose(
                    english: "Apple Watch unavailable. Choose iPhone or reconnect your watch.",
                    norwegian: "Apple Watch er ikke tilgjengelig. Velg iPhone eller koble til klokken igjen."),
                      systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.ink)
            }

            Button {
                guard deviceAvailable && !starting else { return }
                onStart(device)
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Start workout", norwegian: "Start trening"), systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHTrainDesign.ink, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .disabled(starting || !deviceAvailable)
            .opacity(starting || !deviceAvailable ? 0.45 : 1)
            .accessibilityIdentifier("athlth-simple-device-start")

            if let supportingText {
                Text(supportingText)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
        .padding(14)
        .background(.regularMaterial)
    }
}
