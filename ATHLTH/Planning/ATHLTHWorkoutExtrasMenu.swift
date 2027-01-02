import SwiftUI

/// Lightweight entry points into the existing ATHLTH workout integrations.
/// Actions are presented separately from the workout-save action.
struct ATHLTHWorkoutExtrasMenu: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    let onGear: () -> Void
    let onPlanWithFriend: () -> Void
    let onSpotify: () -> Void
    var onHeartRateAndPace: (() -> Void)? = nil
    let onAudioCoach: () -> Void
    let onGhostRace: () -> Void
    let onNavigation: () -> Void
    var onTrainingPlace: (() -> Void)? = nil
    /// Compact bottom-of-Basic menu instead of a competing top-right gear.
    var showsNavigation = true
    var showsGear = true
    var showsExpandedLabel = false
    var showsPlanWithFriend = true
    var showsGhostRace = true
    var watchStartingScreen: Binding<Bool>? = nil
    var onQuickStartOptions: (() -> Void)? = nil
    var onMotion: (() -> Void)? = nil
    var usesCompactHeaderLabel = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        Menu {
            if let watchStartingScreen {
                Menu {
                    Picker(tr("Starting screen", "Startskjerm"), selection: watchStartingScreen) {
                        Text(tr("Standard", "Vanlig")).tag(false)
                        Text(tr("Competition", "Konkurranse")).tag(true)
                    }
                } label: {
                    Label(tr("Apple Watch starting screen", "Startskjerm på Apple Watch"),
                          systemImage: "applewatch")
                }
            }
            if let onQuickStartOptions {
                Button(action: onQuickStartOptions) {
                    Label(tr("Start options", "Oppstartsinnstillinger"),
                          systemImage: "slider.horizontal.3")
                }
            }
            if showsGear {
                Button(action: onGear) {
                    Label(tr("My gear", "Mitt utstyr"), systemImage: "shoeprints.fill")
                }
            }
            if let onTrainingPlace {
                Button(action: onTrainingPlace) {
                    Label(tr("Training place", "Treningssted"), systemImage: "mappin.and.ellipse")
                }
            }
            if showsPlanWithFriend {
                Button(action: onPlanWithFriend) {
                    Label(tr("Plan with a friend", "Planlegg med en venn"),
                          systemImage: "person.2")
                }
            }
            Button(action: onSpotify) {
                Label("Spotify", systemImage: "music.note")
            }
            Button(action: onAudioCoach) {
                Label("Audio Coach", systemImage: "waveform")
            }
            if let onMotion {
                Button(action: onMotion) {
                    Label("ATHLTH Motion", systemImage: "gyroscope")
                }
            }
            if showsGhostRace {
                Button(action: onGhostRace) {
                    Label("Ghost Race", systemImage: "figure.run")
                }
            }
            if showsNavigation {
                Button(action: onNavigation) {
                    Label(tr("Navigation", "Navigasjon"),
                          systemImage: "location.north.line")
                }
            }
        } label: {
            if showsExpandedLabel {
                HStack(spacing: 11) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 16, weight: .medium))
                        .frame(width: 25)
                    Text(tr("Add feature", "Legg til funksjon"))
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 5)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze))
                .padding(.horizontal, 15)
                .frame(minHeight: 50)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder((advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHPlanDesign.outline), lineWidth: 0.8)
                }
                .contentShape(RoundedRectangle(cornerRadius: 16))
            } else if usesCompactHeaderLabel {
                Image(systemName: "gearshape")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHPlanDesign.accentInk)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            } else {
                ATHLTHWorkoutHeaderSettingsLabel()
            }
        }
        .accessibilityLabel(tr("Workout options", "Øktinnstillinger"))
        .accessibilityHint(tr(
            "Opens workout integration settings",
            "Åpner innstillinger for øktintegrasjoner"
        ))
    }
}


/// Shared entry for session-scoped Audio Coach settings.
struct ATHLTHAudioCoachEntryLabel: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    let enabled: Bool

    var body: some View {
        HStack(spacing: 12) {
            Label(ATHLTHLocalization.choose(english: "Audio Coach", norwegian: "Audio Coach"),
                  systemImage: "waveform.and.mic")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            Text(enabled
                 ? ATHLTHLocalization.choose(english: "On", norwegian: "På")
                 : ATHLTHLocalization.choose(english: "Off", norwegian: "Av"))
                .font(.caption.weight(.semibold))
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHPlanDesign.accentInk))
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
