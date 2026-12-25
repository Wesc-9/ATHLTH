import SwiftUI

/// The voice choices most athletes want before a race. The same saved
/// settings apply to routes, digital pacers and earlier workouts.
struct ATHLTHGhostAudioCoachCard: View {
    @EnvironmentObject private var settings: AppSettingsStore

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    /// Zero means no regular update.
    private var distance: Binding<Double> {
        Binding(
            get: { settings.ghostRaceAudioUseDistance ? settings.ghostRaceAudioDistanceIntervalKilometers : 0 },
            set: { value in
                settings.ghostRaceAudioUseDistance = value > 0
                if value > 0 { settings.ghostRaceAudioDistanceIntervalKilometers = value }
            }
        )
    }

    private var distanceChoices: [Double] {
        let standard: [Double] = [0.25, 0.5, 1, 2, 5]
        let current = settings.ghostRaceAudioDistanceIntervalKilometers
        return standard.contains(current) || !settings.ghostRaceAudioUseDistance
            ? standard : (standard + [current]).sorted()
    }

    private func distanceTitle(_ kilometers: Double) -> String {
        kilometers < 1
            ? tr("Every ", "Hver ") + "\(Int((kilometers * 1_000).rounded())) m"
            : tr("Every ", "Hver ") + kilometers.formatted(.number.precision(.fractionLength(0...1))) + " km"
    }

    var body: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $settings.ghostRaceAudioEnabled.animation(.easeInOut(duration: 0.2))) {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .font(.headline)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(width: 40, height: 40)
                            .background(ATHLTHTrainDesign.bronze.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Audio Coach", "Audio Coach")).font(.headline)
                            Text(settings.ghostRaceAudioEnabled
                                 ? tr("Tells you how far ahead or behind you are.", "Sier hvor langt foran eller bak du ligger.")
                                 : tr("Off. The gap is still shown on screen.", "Av. Avstanden vises fortsatt på skjermen."))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if settings.ghostRaceAudioEnabled {
                    Divider()
                    LabeledContent(tr("Status", "Status")) {
                        Picker(tr("Status", "Status"), selection: distance) {
                            Text(tr("No distance updates", "Ikke etter distanse")).tag(0.0)
                            ForEach(distanceChoices, id: \.self) { value in
                                Text(distanceTitle(value)).tag(value)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }
                    Toggle(tr("When the lead changes", "Når ledelsen skifter"), isOn: $settings.ghostRaceAnnounceOvertakes)
                    Toggle(tr("Final stretch", "Siste del av løpet"), isOn: $settings.ghostRaceFinalPhaseEnabled)
                    NavigationLink {
                        ATHLTHGhostUpdatesSettingsView()
                    } label: {
                        HStack {
                            Text(tr("More voice settings", "Flere lydvalg"))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.subheadline)
            .foregroundStyle(ATHLTHTheme.primaryText)
            .tint(ATHLTHTrainDesign.bronze)
        }
        .accessibilityIdentifier("athlth-ghost-audio-coach")
    }
}
