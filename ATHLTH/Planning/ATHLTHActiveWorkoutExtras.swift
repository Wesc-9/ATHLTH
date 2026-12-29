import SwiftUI

/// An add-on that will run in this workout. The overview lists exactly
/// these above the Coach actions; whatever is not listed stays off.
enum ATHLTHWorkoutExtraKind: String, Identifiable {
    case audioCoach, spotify, ghostRace, navigation
    var id: String { rawValue }

    var title: String {
        switch self {
        case .audioCoach: return "Audio Coach"
        case .spotify: return "Spotify"
        case .ghostRace: return "Ghost Race"
        case .navigation: return ATHLTHLocalization.choose(english: "Navigation", norwegian: "Navigasjon")
        }
    }

    var symbol: String {
        switch self {
        case .audioCoach: return "waveform"
        case .spotify: return "music.note"
        case .ghostRace: return "figure.run"
        case .navigation: return "location.north.line"
        }
    }
}

struct ATHLTHActiveWorkoutExtra: Identifiable, Equatable {
    let kind: ATHLTHWorkoutExtraKind
    var detail: String? = nil
    var id: String { kind.id }
}

enum ATHLTHActiveWorkoutExtraPolicy {
    /// A choice made for this workout wins. Otherwise an add-on that follows
    /// Settings is listed, and marked as coming from there.
    static func isActive(chosen: Bool, enabled: Bool, followsSettings: Bool, settingsEnabled: Bool) -> Bool {
        chosen ? enabled : followsSettings && settingsEnabled
    }

    /// An empty workout has no card until something is on.
    static func showsCard(workoutIsEmpty: Bool, hasActive: Bool) -> Bool {
        hasActive || !workoutIsEmpty
    }
}

struct ATHLTHActiveWorkoutExtrasCard: View {
    let extras: [ATHLTHActiveWorkoutExtra]
    let workoutIsEmpty: Bool
    /// Nil when this account cannot use ATHLTH Motion.
    let motionOwner: UUID?
    let onOpen: (ATHLTHWorkoutExtraKind) -> Void
    let onRemove: (ATHLTHWorkoutExtraKind) -> Void
    let onOpenMotion: () -> Void
    @AppStorage("athlth.motion.enabledOwner.v1") private var motionEnabledOwner = ""

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var motionActive: Bool {
        motionOwner.map { $0.uuidString == motionEnabledOwner } ?? false
    }

    var body: some View {
        if ATHLTHActiveWorkoutExtraPolicy.showsCard(
            workoutIsEmpty: workoutIsEmpty, hasActive: !extras.isEmpty || motionActive) {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(tr("Active add-ons", "Aktive tillegg"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            if extras.isEmpty && !motionActive {
                Text(tr("None. Add them from the settings icon.", "Ingen. Legg til fra innstillingsikonet."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            ForEach(extras) { extra in
                row(title: extra.kind.title, detail: extra.detail, symbol: extra.kind.symbol,
                    identifier: extra.kind.rawValue,
                    open: { onOpen(extra.kind) }, remove: { onRemove(extra.kind) })
            }
            if motionActive {
                row(title: "ATHLTH Motion", detail: nil, symbol: "gyroscope", identifier: "motion",
                    open: onOpenMotion, remove: { motionEnabledOwner = "" })
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 20)
        .accessibilityIdentifier("athlth-active-workout-extras")
    }

    private func row(title: String, detail: String?, symbol: String, identifier: String,
                     open: @escaping () -> Void, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 5) {
            Button(action: open) {
                HStack(spacing: 11) {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        if let detail {
                            Text(detail)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-active-extra-" + identifier)
            .accessibilityHint(tr("Open settings for this workout", "Åpne innstillinger for denne økten"))
            Button(action: remove) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 18))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(minWidth: 35, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Turn off", "Slå av") + " " + title)
        }
        .padding(.horizontal, 9)
        .background(ATHLTHPlanDesign.selectedSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 17))
    }
}

/// Gear stays below the workout. A quick start fills in the default shoes
/// here, so nothing is registered that the athlete cannot see.
struct ATHLTHOverviewGearCard: View {
    @EnvironmentObject private var gear: ProfileGearStore
    @Binding var selectedGearIDs: Set<UUID>
    let activity: WorkoutActivity
    let fillsInDefault: Bool

    var body: some View {
        WorkoutGearSelectionCard(selectedGearIDs: $selectedGearIDs, activity: activity)
            .onChange(of: gear.initialGearSelection(for: activity), initial: true) { _, initial in
                guard fillsInDefault, selectedGearIDs.isEmpty, !initial.isEmpty else { return }
                selectedGearIDs = initial
            }
    }
}
