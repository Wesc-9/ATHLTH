import SwiftUI

/// One Quick Run start bar. Device and start options are choices only.
/// Nothing starts, and no countdown begins, before Start workout is tapped.
struct ATHLTHQuickRunStartFooter: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    let watchAvailable: Bool
    let canStart: Bool
    let starting: Bool
    let scheduledDate: Date?
    let defaultCountdownSeconds: Int
    let preferredDevice: WorkoutCapturePreference
    let onIPhonePreferred: () -> Void
    let onWatchPreferred: () -> Void
    let onIPhoneNow: () -> Void
    let onWatchNow: () -> Void
    let onWatchCountDown: () -> Void
    let onWatchManual: () -> Void
    let onDelay: (WorkoutCaptureDevice, Int) -> Void
    let onCancelDelay: () -> Void

    /// How the workout starts once Start workout is tapped.
    private enum StartOption: Hashable {
        /// The countdown from Settings, or at once.
        case preferred, now, watchCountdown, onWatch
        case delay(Int)
    }

    @State private var startOption: StartOption = .preferred
    @State private var customMinutes = 2
    @State private var showingCustomDelay = false
    /// Chosen for this workout only. Otherwise the choice in Settings applies.
    @State private var chosenDevice: WorkoutCaptureDevice?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            startControls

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
            }
        }
        .padding(14)
        .background {
            // Reach the bottom edge, so the list never shows below the bar.
            Group {
                if advancedColors { ATHLTHAdvancedWorkoutPalette.canvas } else { Rectangle().fill(.regularMaterial) }
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            (advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHTrainDesign.rule).opacity(0.7).frame(height: 0.7)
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
                            english: "Use", norwegian: "Bruk"
                        )) {
                            showingCustomDelay = false
                            startOption = .delay(customMinutes * 60)
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var simpleDevice: WorkoutCaptureDevice {
        chosenDevice ?? (preferredDevice == .appleWatch && watchAvailable ? .appleWatch : .iPhone)
    }

    private var simpleDeviceAvailable: Bool {
        simpleDevice == .iPhone || watchAvailable
    }

    private var usesWatch: Bool { simpleDevice == .appleWatch }

    /// Choices that only exist on the Watch never follow over to iPhone.
    private var activeOption: StartOption {
        if !usesWatch && (startOption == .watchCountdown || startOption == .onWatch) { return .preferred }
        return startOption == .preferred && defaultCountdownSeconds <= 0 ? .now : startOption
    }

    private func duration(_ seconds: Int) -> String { seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min" }

    private func title(_ option: StartOption) -> String {
        switch option {
        case .preferred:
            return ATHLTHLocalization.choose(english: "Countdown ", norwegian: "Nedtelling ") + duration(defaultCountdownSeconds)
        case .now: return ATHLTHLocalization.choose(english: "Start at once", norwegian: "Start med en gang")
        case .watchCountdown:
            return ATHLTHLocalization.choose(english: "30-second countdown", norwegian: "30 sekunder nedtelling")
        case .onWatch: return ATHLTHLocalization.choose(english: "Start on Watch", norwegian: "Start på klokken")
        case .delay(let seconds):
            return ATHLTHLocalization.choose(english: "Start in ", norwegian: "Start om ") + duration(seconds)
        }
    }

    private func optionButton(_ option: StartOption, icon: String) -> some View {
        Button { startOption = option } label: {
            Label(title(option), systemImage: activeOption == option ? "checkmark" : icon)
        }
    }

    private var customDelay: Int? {
        if case .delay(let seconds) = activeOption, ![30, 60, 300, 600].contains(seconds) { return seconds }
        return nil
    }

    /// The only place that starts a workout from this bar.
    private func start() {
        switch activeOption {
        case .preferred: usesWatch ? onWatchPreferred() : onIPhonePreferred()
        case .now: usesWatch ? onWatchNow() : onIPhoneNow()
        case .watchCountdown: onWatchCountDown()
        case .onWatch: onWatchManual()
        case .delay(let seconds): onDelay(simpleDevice, seconds)
        }
    }

    private var startControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Menu {
                    Button { chosenDevice = .iPhone } label: {
                        Label("iPhone", systemImage: simpleDevice == .iPhone ? "checkmark" : "iphone")
                    }
                    if watchAvailable {
                        Button { chosenDevice = .appleWatch } label: {
                            Label("Apple Watch", systemImage: simpleDevice == .appleWatch ? "checkmark" : "applewatch")
                        }
                    }
                } label: {
                    Label(simpleDevice == .appleWatch ? "Apple Watch" : "iPhone",
                          systemImage: simpleDevice == .appleWatch ? "applewatch" : "iphone")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .disabled(starting)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Choose recording device", norwegian: "Velg enhet for registrering"))
                Spacer(minLength: 4)
                Menu {
                    if defaultCountdownSeconds > 0 { optionButton(.preferred, icon: "timer") }
                    optionButton(.now, icon: "play")
                    if usesWatch {
                        optionButton(.watchCountdown, icon: "timer")
                        optionButton(.onWatch, icon: "applewatch")
                    }
                    ForEach([30, 60, 300, 600], id: \.self) { seconds in
                        optionButton(.delay(seconds), icon: "clock")
                    }
                    if let customDelay { optionButton(.delay(customDelay), icon: "clock") }
                    Button {
                        customMinutes = customDelay.map { max($0 / 60, 1) } ?? 2
                        showingCustomDelay = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Choose delay", norwegian: "Velg utsatt start"), systemImage: "slider.horizontal.3")
                    }
                } label: {
                    Label(title(activeOption), systemImage: "clock")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Start options", norwegian: "Startvalg"))
                .accessibilityValue(title(activeOption))
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Does not start the workout", norwegian: "Starter ikke økten"))
                .disabled(starting || scheduledDate != nil)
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

            Button(action: start) {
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
            if activeOption == .preferred && scheduledDate == nil {
                Text(ATHLTHLocalization.choose(
                    english: "Starts after \(defaultCountdownSeconds) seconds",
                    norwegian: "Starter etter \(defaultCountdownSeconds) sekunder"))
                    .font(.caption)
                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHTrainDesign.secondary))
            }
        }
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
