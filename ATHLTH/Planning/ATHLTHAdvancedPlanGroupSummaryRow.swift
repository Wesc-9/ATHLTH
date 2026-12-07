import SwiftUI

/// A compact group row shown in the actual plan-day card. It is a projection
/// of real workout blocks, not a second copy of the workout or a draft editor.
struct ATHLTHAdvancedPlanGroupSummaryRow: View {
    let kind: WorkoutBlockGroupKind
    let blocks: [WorkoutTemplateBlock]
    let onEditStep: (UUID) -> Void

    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.champagne.rawValue

    private var gold: Color { ATHLTHTrainDesign.bronze }
    private var ink: Color { ATHLTHTrainDesign.ink }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var subtitle: String {
        if kind.isStrengthGroup {
            let exercises = blocks.filter { $0.kind == .exercise }.count
            let rounds = blocks.first?.groupRounds ?? 1
            let base = "\(exercises) " + tr("exercises", "øvelser")
            if kind == .amrap, let seconds = blocks.first?.groupClockSeconds {
                return base + " · \(Int(seconds / 60)) min"
            }
            if kind == .emom, let seconds = blocks.first?.groupClockSeconds {
                return base + " · \(Int(seconds)) " + tr("sec/station", "sek/stasjon")
            }
            if kind == .dropSet { return base }
            return base + " · \(rounds) " + tr("rounds", "runder")
        }
        let steps = blocks.expandedForExecution()
        let efforts = steps.filter { $0.kind == .run && !$0.isActiveRecovery }.count
        let pauses = steps.filter { $0.isRestOrActiveRecovery }.count
        return "\(efforts) " + tr("efforts", "drag") +
            " · \(pauses) " + tr("recoveries", "pauser")
    }

    var body: some View {
        let _ = appearanceTheme
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(gold)
                        .frame(width: 34, height: 34)
                        .background(ATHLTHTrainDesign.paleGold.opacity(0.62),
                                    in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(kind.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(gold)
                }
                .frame(minHeight: 47)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(kind.title + ", " + subtitle)
            .accessibilityValue(expanded ? tr("Expanded", "Utvidet") : tr("Collapsed", "Lukket"))
            .accessibilityHint(tr(
                "Show or hide individual workout steps.",
                "Vis eller skjul de enkelte deløktene."
            ))

            if expanded {
                ForEach(blocks, id: \.editorDragID) { block in
                    Button {
                        onEditStep(block.editorDragID)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: block.isRestOrActiveRecovery
                                  ? "pause.fill" : block.kind.systemImage)
                                .foregroundStyle(gold)
                                .frame(width: 22)
                            let layout = dynamicTypeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                            layout {
                                Text(block.isActiveRecovery ? tr("Active recovery", "Aktiv pause") :
                                     block.isRestOrActiveRecovery ? tr("Recovery", "Pause") : block.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if let target = block.targetText, !target.isEmpty {
                                    Text(target)
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(ATHLTHTheme.secondaryText)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(minHeight: 44)
                        .background(block.isRestOrActiveRecovery ? ATHLTHTheme.surfaceStone : ATHLTHTheme.card,
                                    in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .athlthPremiumSurface(.compact, radius: 16)
    }
}
