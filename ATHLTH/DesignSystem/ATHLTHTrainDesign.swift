import SwiftUI

/// Local advanced editor palette; shared UI opts in through environment.
enum ATHLTHAdvancedWorkoutPalette {
    static var canvas: Color { ATHLTHTheme.canvasTop }
    static var paper: Color { ATHLTHTheme.card }
    static var gold: Color { ATHLTHTheme.premiumGold }
    static var paleGold: Color { ATHLTHTheme.planPaleGold }
    static var rule: Color { ATHLTHTheme.planGoldRule }
    static var accentInk: Color { ATHLTHTheme.planGoldInk }
    static var ink: Color { ATHLTHTheme.usesFlatSurfaces ? ATHLTHTheme.primaryText : Color(red: 32.0 / 255, green: 32.0 / 255, blue: 32.0 / 255) }
    static var secondary: Color { ATHLTHTheme.secondaryText }
    static var groupSurface: Color { ATHLTHTheme.cardWarm }
    static var neutralSurface: Color { ATHLTHTheme.surfaceStone }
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
    static var canvas: Color { ATHLTHTheme.canvasTop }
    static var paper: Color { ATHLTHTheme.card }
    static var ink: Color { ATHLTHTheme.usesFlatSurfaces ? ATHLTHTheme.primaryText : Color(red: 0.13, green: 0.15, blue: 0.14) }
    static var inkLift: Color { ATHLTHTheme.usesFlatSurfaces ? ATHLTHTheme.accentDeep : Color(red: 0.23, green: 0.25, blue: 0.21) }
    static var secondary: Color { ATHLTHTheme.secondaryText }
    // Compatibility name for existing text/control call sites.
    static var bronze: Color { ATHLTHTheme.planGoldInk }
    static var gold: Color { ATHLTHTheme.premiumGold }
    static var paleGold: Color { ATHLTHTheme.planPaleGold }
    static var rule: Color { ATHLTHTheme.planGoldRule }
    static let radius: CGFloat = 24
    static let readingWidth: CGFloat = 760
    static let sectionSpacing: CGFloat = 26
    // Based on Today: white paper, quiet hairline and restrained depth.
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
            .athlthPremiumSurface(selected ? .selected : (compact ? .compact : .standard),
                                  radius: radius, enabled: enabled)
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
            .athlthPremiumSurface(emphasized ? .selected : .standard, radius: ATHLTHTrainDesign.radius)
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                stackedHeader
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 8) {
                        eyebrow
                        Spacer(minLength: 2)
                        capsule
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    stackedHeader
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Training sections", norwegian: "Treningsfaner"))
    }

    private var stackedHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            eyebrow
            capsule
        }
    }

    private var eyebrow: some View {
        Text(ATHLTHLocalization.choose(english: "TRAINING", norwegian: "TRENING"))
            .font(.caption2.weight(.semibold))
            .tracking(2.4)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .lineLimit(1)
    }

    private var capsule: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 3))
            : AnyLayout(HStackLayout(spacing: 1))
        return layout {
            tab(.today, title: ATHLTHLocalization.choose(
                english: "Today", norwegian: "I dag"))
            tab(.plan, title: "Plan")
            tab(.progress, title: ATHLTHLocalization.choose(
                english: "Progress", norwegian: "Fremdrift"))
        }
        .padding(4)
        .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(active ? ATHLTHTheme.featuredText
                                        : ATHLTHTheme.secondaryText)
                .padding(.horizontal, 4)
                .padding(.vertical, 7)
                .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 44 : (section == .progress ? 82 : 62),
                       maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : (section == .progress ? 82 : 62),
                       minHeight: 44)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(ATHLTHTheme.primaryAction)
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

struct ATHLTHTrainNavigation: View {
    @Binding var selection: ATHLTHTrainSection
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var highlight
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let compactLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 3))
            : AnyLayout(HStackLayout(spacing: 2))
        let regularLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 3))
            : AnyLayout(HStackLayout(spacing: 4))
        Group {
            if compact {
                compactLayout {
                    compactTab(.today, title: tr("Today", "I dag"), icon: "figure.run")
                    compactTab(.plan, title: tr("Plan", "Plan"), icon: "calendar")
                    compactTab(.progress, title: tr("Progress", "Fremgang"), icon: "chart.bar.fill")
                }
                .padding(5)
                .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 20))
            } else {
                regularLayout {
                    tab(.today, title: tr("Today", "I dag"), icon: "sun.horizon")
                    tab(.plan, title: tr("Plan", "Plan"), icon: "calendar")
                    tab(.progress, title: tr("Progress", "Fremgang"), icon: "chart.xyaxis.line")
                }
                .padding(5)
                .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 19))
                .overlay {
                    RoundedRectangle(cornerRadius: 19)
                        .strokeBorder(ATHLTHTrainDesign.rule.opacity(0.65), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.86),
                   value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Train sections", "Treningsfaner"))
    }

    private func compactTab(_ section: ATHLTHTrainSection, title: String, icon: String) -> some View {
        let selected = selection == section
        return Button { selection = section } label: {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(HStackLayout(spacing: 8))
                : AnyLayout(VStackLayout(spacing: 4))
            layout {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(selected ? ATHLTHTheme.featuredText : ATHLTHTheme.primaryText)
            .padding(.vertical, 6)
            .frame(minWidth: 59, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 72, minHeight: 48)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(ATHLTHTheme.primaryAction)
                        .matchedGeometryEffect(id: "train-compact-selection", in: highlight)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func tab(_ section: ATHLTHTrainSection, title: String, icon: String) -> some View {
        let selected = selection == section
        return Button { selection = section } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) {
                    Image(systemName: icon).accessibilityHidden(true)
                    Text(title).fixedSize()
                }
                VStack(spacing: 5) {
                    Image(systemName: icon).accessibilityHidden(true)
                    Text(title).fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.subheadline.weight(selected ? .semibold : .medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(selected ? ATHLTHTheme.featuredText : ATHLTHTheme.secondaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 15)
                        .fill(ATHLTHTheme.primaryAction)
                        .matchedGeometryEffect(id: "train-selection", in: highlight)
                }
            }

            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

struct ATHLTHTrainMasthead: View {
    let title: String
    let subtitle: String
    let onLibrary: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack(alignment: .center) {
                HStack(spacing: 12) {
                    Text("ATHLTH").font(.caption.weight(.semibold)).tracking(4)
                    Rectangle().fill(ATHLTHTrainDesign.gold).frame(width: 1, height: 15)
                    Text("TRAIN").font(.caption2.weight(.medium)).tracking(2)
                }
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                Spacer(minLength: 0)
                Button(action: onLibrary) {
                    Image(systemName: "square.grid.2x2")
                        .font(.body.weight(.medium))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .frame(width: 48, height: 48)
                        .background(ATHLTHTheme.card, in: Circle())
                        .overlay(Circle().strokeBorder(ATHLTHTrainDesign.rule, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Training library", norwegian: "Treningsbibliotek"))
            }
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(ATHLTHTrainDesign.title)
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

struct ATHLTHTrainPrimaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(ATHLTHTheme.featuredText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 17))
            .contentShape(RoundedRectangle(cornerRadius: 17))
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// A chronological spine rather than a grid of unrelated phase cards.
struct ATHLTHTrainPhaseRow: View {
    let number: Int
    let title: String
    let detail: String
    var isLast = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 5) {
                Text(String(format: "%02d", number))
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 30, height: 30)
                    .overlay(Circle().strokeBorder(ATHLTHTrainDesign.gold.opacity(0.7), lineWidth: 0.8))
                if !isLast {
                    Rectangle().fill(ATHLTHTrainDesign.rule).frame(width: 1, height: 24)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                Text(detail).font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct ATHLTHTrainActivityTile: View {
    let title: String
    let symbol: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                Image(systemName: symbol)
                    .font(.title2.weight(.light))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .accessibilityHidden(true)
            }
            Text(title).font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(LinearGradient(
                colors: [ATHLTHTrainDesign.gold, ATHLTHTrainDesign.paleGold.opacity(0.25)],
                startPoint: .leading, endPoint: .trailing)).frame(height: 1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
        .athlthTrainPaper()
        .opacity(isEnabled ? 1 : 0.45)
    }
}

struct ATHLTHTrainMetricTile: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Rectangle().fill(ATHLTHTrainDesign.gold.opacity(0.65)).frame(width: 1)
            VStack(alignment: .leading, spacing: 11) {
                Image(systemName: symbol).font(.body.weight(.light))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .accessibilityHidden(true)
                Text(value).font(.system(.title2, design: .serif))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                Text(title).font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}


/// Live values are the visual focal point, not decorative dashboard cards.
/// The view has no timer or store dependency; the recorder supplies values.
struct ATHLTHLiveReadout: View {
    enum Emphasis { case primary, supporting, compact }
    let title: String
    let value: String
    var unit: String? = nil
    var icon: String? = nil
    var emphasis: Emphasis = .supporting
    @ScaledMetric(relativeTo: .largeTitle) private var primarySize: CGFloat = 64
    @ScaledMetric(relativeTo: .title) private var supportingSize: CGFloat = 32
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var valueFont: Font {
        switch emphasis {
        case .primary: .system(size: primarySize, weight: .semibold)
        case .supporting: .system(size: supportingSize, weight: .semibold)
        case .compact: .headline
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: emphasis == .primary ? 8 : 5) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon).accessibilityHidden(true)
                }
                Text(title).fixedSize(horizontal: false, vertical: true)
            }
            .font(emphasis == .primary ? .subheadline.weight(.medium) : .caption.weight(.medium))
            .foregroundStyle(ATHLTHTheme.secondaryText)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 5) {
                    number
                    unitLabel
                }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 3) {
                    number
                    unitLabel
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text([value, unit].compactMap { $0 }.joined(separator: " ")))
    }

    private var number: some View {
        Text(value)
            .font(valueFont)
            .monospacedDigit()
            .foregroundStyle(ATHLTHTheme.primaryText)
            .lineLimit(1)
            .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.75 : 0.65)
    }

    @ViewBuilder private var unitLabel: some View {
        if let unit {
            Text(unit)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHTheme.secondaryText)
        }
    }
}
