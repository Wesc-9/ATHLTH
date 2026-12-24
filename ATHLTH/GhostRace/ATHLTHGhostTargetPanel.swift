import SwiftUI

/// The night colors from the live duel, so setting the target already looks
/// like the race.
enum ATHLTHGhostPalette {
    static let night = Color(red: 0.05, green: 0.08, blue: 0.13)
    static let nightLift = Color(red: 0.11, green: 0.16, blue: 0.25)
    static let ice = Color(red: 0.56, green: 0.80, blue: 1.0)
    static let gold = Color(red: 0.96, green: 0.80, blue: 0.52)
}

struct ATHLTHGhostMetric: Identifiable {
    let title: String
    let value: String
    var id: String { title }
}

/// What the ghost will run. The most important choice on the page.
struct ATHLTHGhostTargetPanel<Content: View>: View {
    let title: String
    let metrics: [ATHLTHGhostMetric]
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(ATHLTHTrainDesign.cardTitle)
                .accessibilityAddTraits(.isHeader)
            content
            if !metrics.isEmpty {
                Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout {
                    ForEach(metrics) { metric in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(metric.title)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                            Text(metric.value)
                                .font(.headline)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: ATHLTHTrainDesign.radius, style: .continuous)
                .fill(LinearGradient(colors: [ATHLTHGhostPalette.nightLift, ATHLTHGhostPalette.night],
                                     startPoint: .topTrailing, endPoint: .bottomLeading))
        }
        .overlay {
            RoundedRectangle(cornerRadius: ATHLTHTrainDesign.radius, style: .continuous)
                .strokeBorder(ATHLTHGhostPalette.ice.opacity(0.18), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .tint(ATHLTHGhostPalette.gold)
        .environment(\.colorScheme, .dark)
    }
}

/// A large editable time with one step slower and one step faster.
struct ATHLTHGhostDial: View {
    @Binding var text: String
    let placeholder: String
    let unit: String
    let accessibilityTitle: String
    let slower: () -> Void
    let faster: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 48

    var body: some View {
        HStack(spacing: 10) {
            step(icon: "tortoise.fill", label: ATHLTHLocalization.choose(english: "Slower", norwegian: "Roligere"), action: slower)
            VStack(spacing: 0) {
                TextField(accessibilityTitle, text: $text,
                          prompt: Text(placeholder).foregroundStyle(.white.opacity(0.35)))
                    .keyboardType(.numbersAndPunctuation)
                    .submitLabel(.done)
                    .font(.system(size: min(size, 64), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                Text(unit)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .accessibilityHidden(true)
            }
            step(icon: "hare.fill", label: ATHLTHLocalization.choose(english: "Faster", norwegian: "Raskere"), action: faster)
        }
    }

    private func step(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(.white.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// One selectable value, on the dark panel or on a light card.
struct ATHLTHGhostChip: View {
    let title: String
    var detail: String? = nil
    let selected: Bool
    var onNight = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .monospacedDigit()
                        .opacity(0.8)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(foreground)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: detail == nil ? 44 : 54)
            .background(fill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var foreground: Color {
        if onNight { return selected ? ATHLTHGhostPalette.night : .white }
        return selected ? ATHLTHTheme.card : ATHLTHTheme.primaryText
    }

    private var fill: Color {
        if onNight { return selected ? ATHLTHGhostPalette.gold : .white.opacity(0.10) }
        return selected ? ATHLTHTrainDesign.ink : ATHLTHTheme.surfaceStone
    }
}
