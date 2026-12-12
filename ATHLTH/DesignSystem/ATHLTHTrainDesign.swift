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
            }
            .overlay {
                RoundedRectangle(cornerRadius: ATHLTHTrainDesign.radius, style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: [.white, (advancedColors ? ATHLTHAdvancedWorkoutPalette.gold : ATHLTHTrainDesign.gold).opacity(emphasized ? 0.70 : 0.24),
                                 (advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHTrainDesign.rule).opacity(0.45)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: (advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze).opacity(emphasized ? 0.10 : 0.045),
                    radius: emphasized ? 22 : 12, x: 0, y: emphasized ? 10 : 5)
            .shadow(color: (advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink).opacity(0.025), radius: 1, x: 0, y: 1)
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
        HStack(spacing: 1) {
            tab(.today, title: ATHLTHLocalization.choose(
                english: "Today", norwegian: "I dag"))
            tab(.plan, title: "Plan")
            tab(.progress, title: ATHLTHLocalization.choose(
                english: "Progress", norwegian: "Fremdrift"))
        }
        .padding(4)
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
                .frame(width: section == .progress ? 82 : 62, height: 44)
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

struct ATHLTHTrainNavigation: View {
    @Binding var selection: ATHLTHTrainSection
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var highlight

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 2) {
                    compactTab(.today, title: tr("Today", "I dag"), icon: "figure.run")
                    compactTab(.plan, title: tr("Plan", "Plan"), icon: "calendar")
                    compactTab(.progress, title: tr("Progress", "Fremgang"), icon: "chart.bar.fill")
                }
                .padding(5)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
                .overlay {
                    RoundedRectangle(cornerRadius: 24)
                        .strokeBorder(Color.white.opacity(0.75), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.08), radius: 13, y: 5)
            } else {
                HStack(spacing: 4) {
                    tab(.today, title: tr("Today", "I dag"), icon: "sun.horizon")
                    tab(.plan, title: tr("Plan", "Plan"), icon: "calendar")
                    tab(.progress, title: tr("Progress", "Fremgang"), icon: "chart.xyaxis.line")
                }
                .padding(5)
                .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 19))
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
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(height: 20)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Color.white : ATHLTHTrainDesign.ink)
            .frame(width: 59, height: 48)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(ATHLTHTrainDesign.gold)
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
            .foregroundStyle(selected ? Color.white : ATHLTHTrainDesign.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 15)
                        .fill(ATHLTHTrainDesign.ink)
                        .matchedGeometryEffect(id: "train-selection", in: highlight)
                }
            }
            .overlay(alignment: .bottom) {
                if selected {
                    Capsule().fill(ATHLTHTrainDesign.gold)
                        .frame(width: 22, height: 2).padding(.bottom, 6)
                        .accessibilityHidden(true)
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
                        .background(.white.opacity(0.7), in: Circle())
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
