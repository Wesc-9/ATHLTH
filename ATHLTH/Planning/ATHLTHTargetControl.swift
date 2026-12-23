import SwiftUI

/// One editable workout target: a name, a prominent value and two round
/// buttons that repeat while held. `compact` places the name above the value
/// so two controls fit beside each other.
struct ATHLTHTargetControl: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: String
    let value: String
    var compact = false
    var accessibilityPrefix: String? = nil
    let canDecrease: Bool
    let canIncrease: Bool
    let onDecrease: () -> Void
    let onIncrease: () -> Void

    private var spokenTitle: String {
        [accessibilityPrefix, title].compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 0) {
                    decreaseButton
                    VStack(spacing: 1) {
                        titleText.font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        valueText.font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    increaseButton
                }
            } else if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    titleText.font(.body)
                    controls
                }
            } else {
                HStack(spacing: 8) {
                    titleText.font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    controls.frame(width: 194)
                }
            }
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .frame(minHeight: 52)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenTitle)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if canIncrease { onIncrease() }
            case .decrement: if canDecrease { onDecrease() }
            @unknown default: break
            }
        }
    }

    private var titleText: some View {
        Text(title)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(0.8)
    }

    private var valueText: some View {
        Text(value)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            decreaseButton
            valueText
                .font(.system(.title3, design: .serif).weight(.semibold))
                .frame(maxWidth: .infinity)
            increaseButton
        }
    }

    private var decreaseButton: some View {
        roundButton("minus", enabled: canDecrease, action: onDecrease)
    }

    private var increaseButton: some View {
        roundButton("plus", enabled: canIncrease, action: onIncrease)
    }

    private func roundButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 36, height: 36)
                .background(ATHLTHPlanDesign.surface, in: Circle())
                .overlay(Circle().strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8))
                .opacity(enabled ? 1 : 0.35)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
    }
}
