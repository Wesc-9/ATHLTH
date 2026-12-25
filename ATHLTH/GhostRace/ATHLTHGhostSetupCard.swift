import SwiftUI

/// Warm-up, countdown, voice and device in one place. Each row shows the
/// current choice and opens the full settings.
struct ATHLTHGhostSetupCard: View {
    @Binding var warmup: ATHLTHRouteWarmupConfiguration
    @Binding var device: WorkoutCaptureDevice
    let watchConnected: Bool
    let iPhoneEnabled: Bool
    var iPhoneSubtitle = ATHLTHLocalization.choose(
        english: "Record with your iPhone GPS.", norwegian: "Registrer med GPS på iPhone.")
    @EnvironmentObject private var settings: AppSettingsStore
    @AppStorage(ATHLTHGhostCountdownController.secondsKey)
    private var countdownSeconds = ATHLTHGhostCountdownController.defaultSeconds
    @State private var editing: Row?

    private enum Row: String, CaseIterable, Identifiable {
        case device, warmup, countdown, audio
        var id: String { rawValue }

        var title: String {
            switch self {
            case .device: return ATHLTHLocalization.choose(english: "Record with", norwegian: "Registrer med")
            case .warmup: return ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming")
            case .countdown: return ATHLTHLocalization.choose(english: "Countdown", norwegian: "Nedtelling")
            case .audio: return ATHLTHLocalization.choose(english: "Audio Coach", norwegian: "Audio Coach")
            }
        }

        var icon: String {
            switch self {
            case .device: return "iphone"
            case .warmup: return "figure.walk"
            case .countdown: return "timer"
            case .audio: return "waveform"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ATHLTHGhostSectionTitle(title: ATHLTHLocalization.choose(english: "Before the start", norwegian: "Før start"))
            ATHLTHUnifiedCard {
                VStack(spacing: 0) {
                    ForEach(Row.allCases) { row in
                        Button { editing = row } label: { label(row) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("athlth-ghost-setup-" + row.rawValue)
                        if row != Row.allCases.last { Divider().padding(.leading, 52) }
                    }
                }
            }
        }
        .sheet(item: $editing) { row in
            NavigationStack {
                ScrollView {
                    editor(row).padding(18)
                }
                .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
                .navigationTitle(row.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { editing = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func label(_ row: Row) -> some View {
        HStack(spacing: 12) {
            Image(systemName: row == .device && device == .appleWatch ? "applewatch" : row.icon)
                .font(.headline)
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 40, height: 40)
                .background(ATHLTHTrainDesign.bronze.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            Text(row.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
            Spacer(minLength: 8)
            Text(value(row))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.mutedText)
                .multilineTextAlignment(.trailing)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func value(_ row: Row) -> String {
        switch row {
        case .device:
            return device == .iPhone ? "iPhone" : "Apple Watch"
        case .warmup:
            return Self.warmupText(warmup)
        case .countdown:
            if warmup.enabled { return ATHLTHLocalization.choose(english: "Not used", norwegian: "Brukes ikke") }
            let seconds = ATHLTHGhostCountdownController.choices.contains(countdownSeconds)
                ? countdownSeconds : ATHLTHGhostCountdownController.defaultSeconds
            return seconds == 0
                ? ATHLTHLocalization.choose(english: "None", norwegian: "Ingen")
                : "\(seconds) " + ATHLTHLocalization.choose(english: "sec", norwegian: "sek")
        case .audio:
            return settings.ghostRaceAudioEnabled
                ? ATHLTHLocalization.choose(english: "On", norwegian: "På")
                : ATHLTHLocalization.choose(english: "Off", norwegian: "Av")
        }
    }

    static func warmupText(_ warmup: ATHLTHRouteWarmupConfiguration) -> String {
        guard warmup.enabled else { return ATHLTHLocalization.choose(english: "None", norwegian: "Ingen") }
        return warmup.durationMinutes > 0
            ? "\(warmup.durationMinutes) min"
            : ATHLTHLocalization.choose(english: "Open", norwegian: "Fri")
    }

    @ViewBuilder
    private func editor(_ row: Row) -> some View {
        switch row {
        case .device:
            QuickStartWorkoutDeviceCard(selection: $device, watchConnected: watchConnected,
                                        iPhoneEnabled: iPhoneEnabled, iPhoneSubtitle: iPhoneSubtitle)
        case .warmup:
            ATHLTHRouteWarmupCard(configuration: $warmup, startsRace: true)
        case .countdown:
            ATHLTHGhostCountdownCard(warmupEnabled: warmup.enabled)
        case .audio:
            ATHLTHGhostAudioCoachCard()
        }
    }
}
