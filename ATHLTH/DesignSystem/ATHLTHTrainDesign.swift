import SwiftUI

/// Local advanced editor palette; shared UI opts in through environment.
enum ATHLTHAdvancedWorkoutPalette {
    static var canvas: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.canvasTop : Color(red: 250.0 / 255, green: 248.0 / 255, blue: 244.0 / 255) }
    static var paper: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.card : Color.white }
    static var gold: Color { ATHLTHTheme.premiumGold }
    static var paleGold: Color { ATHLTHTheme.planPaleGold }
    static var rule: Color { ATHLTHTheme.planGoldRule }
    static var accentInk: Color { ATHLTHTheme.planGoldInk }
    static var ink: Color { ATHLTHTheme.usesFlatSurfaces ? ATHLTHTheme.primaryText : Color(red: 32.0 / 255, green: 32.0 / 255, blue: 32.0 / 255) }
    static var secondary: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.mutedText : Color(red: 105.0 / 255, green: 99.0 / 255, blue: 89.0 / 255) }
    static var groupSurface: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.cardWarm : Color(red: 252.0 / 255, green: 249.0 / 255, blue: 242.0 / 255) }
    static var neutralSurface: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.surfaceStone : Color(red: 240.0 / 255, green: 237.0 / 255, blue: 231.0 / 255) }
}

private struct ATHLTHAdvancedWorkoutColorsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var athlthAdvancedWorkoutColors: Bool {
        get { self[ATHLTHAdvancedWorkoutColorsKey.self] }
        set { self[ATHLTHAdvancedWorkoutColorsKey.self] = newValue }
    }
}


/// Train's editorial identity. Gold marks structure and selection; dark bronze
/// carries small text. These tokens are scoped to Train, not the global app.
enum ATHLTHTrainDesign {
    // Near-white cream: reserve stronger gold for controls and selection.
    static var canvas: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.canvasTop : Color(red: 252.0 / 255, green: 251.0 / 255, blue: 248.0 / 255) }
    static var paper: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.card : Color(red: 1.0, green: 0.997, blue: 0.985) }
    static var ink: Color { ATHLTHTheme.usesFlatSurfaces ? ATHLTHTheme.primaryText : Color(red: 0.13, green: 0.15, blue: 0.14) }
    static var inkLift: Color { ATHLTHTheme.usesFlatSurfaces ? ATHLTHTheme.accentDeep : Color(red: 0.23, green: 0.25, blue: 0.21) }
    static var secondary: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.mutedText : Color(red: 0.37, green: 0.38, blue: 0.35) }
    // Compatibility name for existing text/control call sites.
    static var bronze: Color { ATHLTHTheme.planGoldInk }
    static var gold: Color { ATHLTHTheme.premiumGold }
    static var paleGold: Color { ATHLTHTheme.planPaleGold }
    static var rule: Color { ATHLTHTheme.planGoldRule }
    static let radius: CGFloat = 24
    static let readingWidth: CGFloat = 760
    static let sectionSpacing: CGFloat = 26
    // Based on Today: white paper, quiet hairline and restrained depth.
    // Shared editorial header selector: Train and Insights use the same footprint.
    static let headerTabWidth: CGFloat = 62
    static let headerWideTabWidth: CGFloat = 82
    static let headerTabHeight: CGFloat = 44
    static let headerTabSpacing: CGFloat = 1
    static let headerTabPadding: CGFloat = 4
    static let cardSpacing: CGFloat = 16
    static let cardPadding: CGFloat = 15
    static let cardRadius: CGFloat = 23
    static let compactCardRadius: CGFloat = 18
    static let iconRadius: CGFloat = 11
    static let cardTitle = Font.system(.title3, design: .serif).weight(.semibold)
    static let rowTitle = Font.subheadline.weight(.semibold)
    static let compactTitle = Font.caption.weight(.semibold)
    static let cardDetail = Font.caption
    static let metricValue = Font.system(.title2, design: .serif).weight(.medium)
    static let cardEyebrow = Font.caption2.weight(.semibold)
    static let sectionHeading = Font.system(.title2, design: .serif).weight(.semibold)
    static let title = Font.system(.largeTitle, design: .serif).weight(.regular)
    static let sectionTitle = Font.system(.title2, design: .serif).weight(.medium)
    static let pageSubtitle = Font.system(.title3, design: .serif)
    static let pageTitleSize: CGFloat = 49
    static let pageTitleMaximumSize: CGFloat = 71
    static func pageTitle(size: CGFloat) -> Font {
        .system(size: min(size, pageTitleMaximumSize), weight: .regular, design: .serif)
    }
}

/// The Today cover is the typography reference for every Train tab.
struct ATHLTHTrainPageTitle: View {
    let title: String
    @ScaledMetric(relativeTo: .largeTitle) private var headingSize: CGFloat = ATHLTHTrainDesign.pageTitleSize
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Text(title)
            .font(ATHLTHTrainDesign.pageTitle(size: headingSize))
            .foregroundStyle(ATHLTHTrainDesign.ink)
            .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.8)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The quiet card surface from Today. Compact cards have no stacked shadows.
struct ATHLTHTrainEditorialCard: ViewModifier {
    var compact = false
    var selected = false
    var enabled = true

    func body(content: Content) -> some View {
        let radius = compact ? ATHLTHTrainDesign.compactCardRadius : ATHLTHTrainDesign.cardRadius
        return content
            .background(Color.white.opacity(enabled ? 0.96 : 0.52),
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        selected ? ATHLTHTrainDesign.gold.opacity(0.72) :
                            ATHLTHTrainDesign.rule.opacity(enabled ? 0.45 : 0.21),
                        lineWidth: selected ? 1.1 : 0.7
                    )
                    .allowsHitTesting(false)
            }
            .shadow(color: ATHLTHTrainDesign.ink.opacity(compact ? 0 : 0.05),
                    radius: compact ? 0 : 10, y: compact ? 0 : 4)
    }
}

extension View {
    func athlthTrainEditorialCard(compact: Bool = false, selected: Bool = false, enabled: Bool = true) -> some View {
        modifier(ATHLTHTrainEditorialCard(compact: compact, selected: selected, enabled: enabled))
    }
}

/// A fine metallic edge, warm paper and two restrained shadows establish depth
/// without stacking material cards or obscuring the workout's content.
struct ATHLTHTrainPaper: ViewModifier {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    var emphasized = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: ATHLTHTrainDesign.radius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [(advancedColors ? ATHLTHAdvancedWorkoutPalette.paper : ATHLTHTrainDesign.paper), .white,
                                 (advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHTrainDesign.paleGold).opacity(emphasized ? 0.35 : 0.12)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    // Shadow the plain shape. On the whole card it had to be
                    // recalculated from all text and images while scrolling.
                    .shadow(color: (advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze).opacity(emphasized ? 0.10 : 0.045),
                            radius: emphasized ? 22 : 12, x: 0, y: emphasized ? 10 : 5)
                    .shadow(color: (advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink).opacity(0.025), radius: 1, x: 0, y: 1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: ATHLTHTrainDesign.radius, style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: [.white, (advancedColors ? ATHLTHAdvancedWorkoutPalette.gold : ATHLTHTrainDesign.gold).opacity(emphasized ? 0.70 : 0.24),
                                 (advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHTrainDesign.rule).opacity(0.45)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func athlthTrainPaper(emphasized: Bool = false) -> some View {
        modifier(ATHLTHTrainPaper(emphasized: emphasized))
    }
}

struct ATHLTHTrainSectionHeading: View {
    let eyebrow: String
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Rectangle().fill(ATHLTHTrainDesign.gold).frame(width: 24, height: 1)
                Text(eyebrow.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(1.8)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
            }
            Text(title)
                .font(ATHLTHTrainDesign.sectionTitle)
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail).font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One identical, non-sticky Train selector for Today, Plan and Progress.
/// The parent embeds this in each section's own scrollable masthead.
struct ATHLTHTrainHeaderRow: View {
    @Binding var selection: ATHLTHTrainSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var activeCapsule

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 8) {
                eyebrow
                Spacer(minLength: 2)
                capsule
            }
            VStack(alignment: .leading, spacing: 8) {
                eyebrow
                capsule
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Training sections", norwegian: "Treningsfaner"))
    }

    private var eyebrow: some View {
        Text(ATHLTHLocalization.choose(english: "TRAINING", norwegian: "TRENING"))
            .font(.caption2.weight(.semibold))
            .tracking(2.4)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .lineLimit(1)
    }

    private var capsule: some View {
        HStack(spacing: ATHLTHTrainDesign.headerTabSpacing) {
            tab(.today, title: ATHLTHLocalization.choose(
                english: "Today", norwegian: "I dag"))
            tab(.plan, title: "Plan")
            tab(.progress, title: ATHLTHLocalization.choose(
                english: "Progress", norwegian: "Fremdrift"))
        }
        .padding(ATHLTHTrainDesign.headerTabPadding)
        .background(
            ATHLTHTrainDesign.paper.opacity(0.97),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(ATHLTHTrainDesign.rule.opacity(0.42), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .shadow(color: ATHLTHTrainDesign.ink.opacity(0.08), radius: 9, y: 3)
    }

    private func tab(_ section: ATHLTHTrainSection, title: String) -> some View {
        let active = selection == section
        return Button {
            guard selection != section else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                selection = section
            }
        } label: {
            Text(title)
                .font(.system(.caption, design: .default,
                              weight: active ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.76)
                .foregroundStyle(active ? ATHLTHTrainDesign.ink
                                        : ATHLTHTrainDesign.secondary)
                .frame(width: section == .progress ? ATHLTHTrainDesign.headerWideTabWidth : ATHLTHTrainDesign.headerTabWidth,
                       height: ATHLTHTrainDesign.headerTabHeight)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.white)
                            .shadow(color: .black.opacity(0.075), radius: 4, y: 2)
                            .matchedGeometryEffect(id: "train-header-active",
                                                   in: activeCapsule)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("train-header-\(section)")
    }
}

struct ATHLTHTrainPrimaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(LinearGradient(
                colors: ATHLTHTheme.usesFlatSurfaces ? [ATHLTHTheme.primaryAction, ATHLTHTheme.primaryAction] : [ATHLTHTrainDesign.ink, ATHLTHTrainDesign.inkLift],
                startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 17))
            .overlay(alignment: .bottom) {
                Capsule().fill(ATHLTHTrainDesign.gold.opacity(ATHLTHTheme.usesFlatSurfaces ? 0 : 0.8))
                    .frame(width: 42, height: 2).padding(.bottom, 7)
            }
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}
