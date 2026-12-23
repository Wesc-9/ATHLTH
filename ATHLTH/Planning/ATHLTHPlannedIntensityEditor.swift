import SwiftUI

/// Strength targets are the primary planned intensity. Heart-rate targets are
/// secondary for strength, but retain their existing functionality.
struct ATHLTHPlannedIntensityEditor: View {
    @Binding var block: WorkoutTemplateBlock
    var embedded = false
    var showsStructure = false
    var usesResistanceLevel = false
    var isBodyweight = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var zone: Binding<Int> {
        Binding(
            get: {
                if let selected = block.targetHeartRateZone,
                   (1...5).contains(selected) { return selected }
                let source = block.sourceIntensityZoneLabel?
                    .uppercased()
                    .replacingOccurrences(of: " ", with: "")
                    .replacingOccurrences(of: "-", with: "–")
                if source == "Z4–Z5" || source == "S4–S5" { return 45 }
                return 0
            },
            set: { selected in
                block.targetHeartRateZone = (1...5).contains(selected)
                    ? selected : nil
                block.sourceIntensityZoneLabel = selected == 45
                    ? "Z4–Z5" : nil
                block.targetHeartRatePercentMin = nil
                block.targetHeartRatePercentMax = nil
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if !embedded {
                Text(block.kind == .exercise
                     ? tr("YOUR TARGETS", "DINE MÅL")
                     : tr("PLANNED INTENSITY", "PLANLAGT INTENSITET"))
                    .font(.caption.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
            }

            if block.kind == .exercise {
                ATHLTHStrengthTargetsEditor(
                    block: $block, showsStructure: showsStructure,
                    usesResistanceLevel: usesResistanceLevel, isBodyweight: isBodyweight
                )
                Divider()
            }

            HStack(spacing: 10) {
                Image(systemName: "heart")
                    .foregroundStyle(block.kind == .exercise
                        ? Color.secondary : ATHLTHTrainDesign.bronze)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Heart rate zone", "Pulssone"))
                        .font(.subheadline.weight(.semibold))
                    Text(block.kind == .exercise
                        ? tr("Optional for strength", "Valgfritt for styrke")
                        : tr("Zone 1–5", "Sone 1–5"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker(tr("Heart rate zone", "Pulssone"), selection: zone) {
                    Text(tr("None", "Ingen")).tag(0)
                    ForEach(1...5, id: \.self) { value in
                        Text((ATHLTHLocalization.isNorwegian ? "S" : "Z") + "\(value)")
                            .tag(value)
                    }
                    Text(ATHLTHLocalization.isNorwegian ? "S4–S5" : "Z4–Z5")
                        .tag(45)
                }
                .pickerStyle(.menu)
                .tint(ATHLTHTrainDesign.bronze)
            }
            .frame(minHeight: 49)

            if block.kind != .exercise {
                Text(tr(
                    "Planned heart-rate target, not a live measurement.",
                    "Planlagt pulssone, ikke en målt pulsverdi."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(embedded ? 0 : (block.kind == .exercise ? 16 : 14))
        .background {
            if !embedded && block.kind == .exercise {
                RoundedRectangle(cornerRadius: 18)
                    .fill(ATHLTHPlanDesign.surface)
                    .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
                    .shadow(color: ATHLTHTheme.accentDeep.opacity(0.055), radius: 13, y: 6)
            } else if !embedded {
                RoundedRectangle(cornerRadius: 16)
                    .fill(ATHLTHPlanDesign.selectedSurface.opacity(0.55))
            }
        }
    }
}
