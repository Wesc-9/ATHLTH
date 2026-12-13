import SwiftUI

 
/// Compact run-environment choice for the Workout Details card.
/// Keeps the three existing recording environments rather than creating
/// a competing GPS/Watch workout mode.
struct ATHLTHRunEnvironmentDetailRow: View {
    @Binding var environment: RunEnvironment

    var body: some View {
        HStack(spacing: 10) {
            Label(
                ATHLTHLocalization.choose(
                    english: "Running environment", norwegian: "Løpemiljø"
                ),
                systemImage: "figure.run"
            )
            .font(.subheadline.weight(.medium))
            .foregroundStyle(ATHLTHTrainDesign.ink)

            Spacer(minLength: 8)

            Picker(
                ATHLTHLocalization.choose(
                    english: "Running environment", norwegian: "Løpemiljø"
                ),
                selection: $environment
            ) {
                ForEach(RunEnvironment.allCases) { option in
                    Label(option.title, systemImage: option.systemImage)
                        .tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(ATHLTHTrainDesign.bronze)
            .accessibilityIdentifier("athlth-run-environment-detail-picker")
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 12)
        .background(
            ATHLTHPlanDesign.canvas,
            in: RoundedRectangle(cornerRadius: 12)
        )
    }
}

struct ATHLTHBasicActivityModeTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let selected: Bool
    var asNavigationLabel = false
    let action: () -> Void

    @ViewBuilder
    var body: some View {
        if asNavigationLabel {
            tileContent
        } else {
            Button(action: action) { tileContent }
                .buttonStyle(.plain)
        }
    }

    private var tileContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: symbol)
                    .font(.title2)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "plus")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
        .background(selected ? ATHLTHPlanDesign.selectedSurface : .white,
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: selected ? 1.2 : 0.7)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
