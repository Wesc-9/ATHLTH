import SwiftUI

/// Both units edit the same seconds-per-kilometre model field. Preferences
/// are presentation-only, shared between outdoor and treadmill planning.
struct ATHLTHPlannedPaceTargetView: View {
    @Binding var targetPaceSecondsPerKilometer: Double?
    @AppStorage("athlth.running.paceUnitPreference.v1") private var preferredUnit = "auto"
    @AppStorage("settings.measurement") private var measurementRaw = "metric"
    @Environment(\.locale) private var locale
    @State private var wantsTreadmillTarget: Bool?
    @State private var treadmillTargetText: String?
    let prefersSpeed: Bool
    let defaultPace: Double
    let treadmillDisplay: Bool
    private var targetPaceMaxSecondsPerKilometer: Binding<Double?>?

    init(
        targetPaceSecondsPerKilometer: Binding<Double?>,
        prefersSpeed: Bool = false,
        defaultPace: Double = 330,
        treadmillDisplay: Bool = false,
        targetPaceMaxSecondsPerKilometer: Binding<Double?>? = nil
    ) {
        _targetPaceSecondsPerKilometer = targetPaceSecondsPerKilometer
        self.prefersSpeed = prefersSpeed
        self.defaultPace = defaultPace
        self.treadmillDisplay = treadmillDisplay
        self.targetPaceMaxSecondsPerKilometer = targetPaceMaxSecondsPerKilometer
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var measurement: MeasurementPreference {
        MeasurementPreference(rawValue: measurementRaw) ?? .metric
    }
    private var isPaceMode: Bool {
        !treadmillDisplay && !showingSpeed.wrappedValue
    }

    private var showingSpeed: Binding<Bool> {
        Binding(
            get: {
                preferredUnit == "auto" ? prefersSpeed : preferredUnit == "speed"
            },
            set: { preferredUnit = $0 ? "speed" : "pace" }
        )
    }

    private var isEnabled: Binding<Bool> {
        Binding(
            get: { targetPaceSecondsPerKilometer != nil },
            set: { enabled in
                targetPaceSecondsPerKilometer = enabled
                    ? (targetPaceSecondsPerKilometer ?? defaultPace) : nil
                if !enabled { targetPaceMaxSecondsPerKilometer?.wrappedValue = nil }
            }
        )
    }

    private var speed: Binding<Double> {
        Binding(
            get: {
                ATHLTHPlannedTreadmillTargets.displaySpeed(
                    ATHLTHPlannedTreadmillTargets.speed(
                        forPace: targetPaceSecondsPerKilometer ?? defaultPace
                    ), measurement: measurement
                )
            },
            set: { value in
                guard value.isFinite else { return }
                targetPaceSecondsPerKilometer =
                    ATHLTHPlannedTreadmillTargets.pace(forSpeed:
                        ATHLTHPlannedTreadmillTargets.canonicalSpeed(
                            value, measurement: measurement
                        )
                    )
            }
        )
    }

    private var pace: Binding<Double> {
        Binding(
            get: {
                ATHLTHPlannedTreadmillTargets.displayPace(
                    targetPaceSecondsPerKilometer ?? defaultPace,
                    measurement: measurement
                )
            },
            set: { value in
                guard value.isFinite else { return }
                let canonical = ATHLTHPlannedTreadmillTargets.canonicalPace(
                    value, measurement: measurement
                )
                targetPaceSecondsPerKilometer = min(max(canonical, 144), 3_600)
            }
        )
    }

    private var paceMinutes: Binding<Int> {
        Binding(
            get: { Int(pace.wrappedValue.rounded()) / 60 },
            set: { value in
                let seconds = Int(pace.wrappedValue.rounded()) % 60
                pace.wrappedValue = Double(min(max(value, 0), 95) * 60 + seconds)
            }
        )
    }

    private var paceSeconds: Binding<Int> {
        Binding(
            get: { Int(pace.wrappedValue.rounded()) % 60 },
            set: { value in
                let minutes = Int(pace.wrappedValue.rounded()) / 60
                pace.wrappedValue = Double(minutes * 60 + min(max(value, 0), 59))
            }
        )
    }

    private var treadmillTargetEnabled: Bool {
        wantsTreadmillTarget ?? (targetPaceSecondsPerKilometer != nil)
    }

    private var treadmillTargetValue: Binding<String> {
        Binding(
            get: {
                if let treadmillTargetText { return treadmillTargetText }
                guard let pace = targetPaceSecondsPerKilometer, pace.isFinite, pace > 0 else { return "" }
                return ATHLTHPlannedTreadmillTargets.displaySpeed(3600 / pace, measurement: measurement)
                    .formatted(.number.precision(.fractionLength(0...1)).locale(locale))
            },
            set: { text in
                treadmillTargetText = text
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let number = Double(trimmed.replacingOccurrences(of: ",", with: "."))
                if let number, number.isFinite {
                    let kmh = ATHLTHPlannedTreadmillTargets.canonicalSpeed(number, measurement: measurement)
                    if (1...25).contains(kmh) {
                        targetPaceSecondsPerKilometer = 3600 / kmh
                        targetPaceMaxSecondsPerKilometer?.wrappedValue = nil
                        return
                    }
                }
                targetPaceSecondsPerKilometer = nil
                targetPaceMaxSecondsPerKilometer?.wrappedValue = nil
            }
        )
    }

    private var treadmillTargetEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(tr("Speed target", "Måltempo"), selection: Binding(
                get: { treadmillTargetEnabled },
                set: { enabled in
                    wantsTreadmillTarget = enabled
                    if !enabled {
                        treadmillTargetText = ""
                        targetPaceSecondsPerKilometer = nil
                        targetPaceMaxSecondsPerKilometer?.wrappedValue = nil
                    }
                }
            )) {
                Text(tr("No target", "Uten mål")).tag(false)
                Text(tr("Follow target", "Følg måltempo")).tag(true)
            }
            .pickerStyle(.segmented)
            if treadmillTargetEnabled {
                HStack {
                    Text(tr("Speed", "Hastighet"))
                    Spacer()
                    TextField(" ", text: treadmillTargetValue)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(minWidth: 60, idealWidth: 80)
                    Text(measurement.runningSpeedUnit).foregroundStyle(.secondary)
                }
                if targetPaceSecondsPerKilometer == nil {
                    Text(tr("Enter a speed to set a target. Empty means no target.", "Skriv inn ønsket fart. Tomt felt betyr uten mål."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    var body: some View {
        if treadmillDisplay {
            treadmillTargetEditor
        } else {
            ordinaryPaceEditor
        }
    }

    private var ordinaryPaceEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(
                treadmillDisplay ? tr("Treadmill speed", "Møllehastighet")
                    : tr("Target pace / speed", "Måltempo / hastighet"),
                isOn: isEnabled
            )
                .tint(ATHLTHTrainDesign.bronze)

            if targetPaceSecondsPerKilometer != nil {
                if !treadmillDisplay {
                    Picker(tr("Pace unit", "Enhet for tempo"), selection: showingSpeed) {
                        Text(measurement.runningPaceUnit).tag(false)
                        Text(measurement.runningSpeedUnit).tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                if !isPaceMode {
                    HStack(spacing: 10) {
                        Text(treadmillDisplay
                            ? tr("Treadmill speed", "Møllehastighet")
                            : tr("Speed", "Hastighet"))
                            .font(.subheadline)
                        Spacer(minLength: 4)
                        TextField(
                            tr("Speed", "Hastighet"), value: speed,
                            format: .number.precision(.fractionLength(1))
                        )
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .frame(width: 76)
                        .accessibilityLabel(tr("Speed", "Hastighet") + " " + measurement.runningSpeedUnit)
                        Text(measurement.runningSpeedUnit)
                            .font(.caption)
                        Stepper("", value: speed,
                                in: ATHLTHPlannedTreadmillTargets.displaySpeed(1, measurement: measurement)...ATHLTHPlannedTreadmillTargets.displaySpeed(25, measurement: measurement), step: 0.1)
                            .labelsHidden()
                            .fixedSize()
                    }
                } else {
                    HStack(spacing: 6) {
                        Text(tr("Pace", "Tempo"))
                            .font(.subheadline)
                        Spacer(minLength: 4)
                        TextField(
                            "min", value: paceMinutes,
                            format: .number.grouping(.never)
                        )
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .frame(width: 30)
                        .accessibilityLabel(tr("Pace minutes", "Tempominutter"))
                        Text(":")
                        TextField(
                            "sek", value: paceSeconds,
                            format: .number.grouping(.never)
                        )
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .frame(width: 28)
                        .accessibilityLabel(tr("Pace seconds", "Temposekunder"))
                        Text(measurement.runningPaceUnit)
                            .font(.caption)
                        Stepper("", value: pace,
                                in: 144...(measurement == .metric ? 3_600 : 5_793), step: 5)
                            .labelsHidden()
                            .fixedSize()
                    }
                }

                if let upper = targetPaceMaxSecondsPerKilometer,
                   let lower = targetPaceSecondsPerKilometer,
                   lower.isFinite, (144...3_600).contains(lower) {
                    Toggle(tr("Pace range", "Tempointervall"), isOn: Binding(
                        get: { upper.wrappedValue != nil },
                        set: { enabled in
                            upper.wrappedValue = enabled ? min(3_600, lower + 20) : nil
                        }
                    ))
                    .tint(ATHLTHTrainDesign.bronze)
                    if let bound = upper.wrappedValue, bound.isFinite {
                        let slow = min(3_600, max(lower, bound))
                        let display = Int(ATHLTHPlannedTreadmillTargets.displayPace(slow, measurement: measurement).rounded())
                        let displaySpeed = ATHLTHPlannedTreadmillTargets.displaySpeed(
                            ATHLTHPlannedTreadmillTargets.speed(forPace: slow), measurement: measurement)
                        Stepper(value: Binding(
                            get: { slow },
                            set: { upper.wrappedValue = min(max($0, lower), 3_600) }
                        ), in: lower...3_600, step: 5) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tr("Slowest pace", "Laveste fart"))
                                    .font(.subheadline)
                                Text(isPaceMode
                                     ? String(format: "%d:%02d", display / 60, display % 60) + " " + measurement.runningPaceUnit
                                     : displaySpeed.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " " + measurement.runningSpeedUnit)
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                            }
                        }
                    }
                }

                if !treadmillDisplay, let savedPace = targetPaceSecondsPerKilometer, savedPace > 0 {
                    let displaySpeed = ATHLTHPlannedTreadmillTargets.displaySpeed(
                        ATHLTHPlannedTreadmillTargets.speed(forPace: savedPace),
                        measurement: measurement
                    )
                    let displayPace = ATHLTHPlannedTreadmillTargets.displayPace(
                        savedPace, measurement: measurement
                    )
                    let total = Int(displayPace.rounded())
                    let formattedPace = String(
                        format: "%d:%02d", total / 60, total % 60
                    )
                    Text(tr("Equivalent to", "Tilsvarer") + ": " +
                        displaySpeed.formatted(
                            .number.precision(.fractionLength(1)).locale(locale)
                        ) + " " + measurement.runningSpeedUnit + " = " +
                        formattedPace + " " + measurement.runningPaceUnit
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: targetPaceSecondsPerKilometer) { _, value in
            if let value, let upper = targetPaceMaxSecondsPerKilometer,
               let previous = upper.wrappedValue, previous < value {
                upper.wrappedValue = value
            } else if value == nil {
                targetPaceMaxSecondsPerKilometer?.wrappedValue = nil
            }
        }
    }
}
