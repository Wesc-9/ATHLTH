import SwiftUI

// Scoped to the My Gear management flow. The profile summary intentionally
// keeps its existing presentation and does not use these modifiers.
enum ATHLTHGearGhostStyle {
    static func tint(
        for category: ProfileGearCategory
    ) -> Color {
        switch category {
        case .watch: return ATHLTHTheme.recoveryBlue
        case .shoes: return ATHLTHTheme.vitality
        case .headphones: return ATHLTHTheme.accentDeep
        case .other: return ATHLTHTheme.premiumGold
        }
    }
}

private struct ATHLTHGearGhostCardModifier: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(
                    cornerRadius: ATHLTHTheme.cornerRadius,
                    style: .continuous
                )
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.94),
                            tint.opacity(0.17),
                            Color.white.opacity(0.70)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
            .shadow(
                color: tint.opacity(0.07),
                radius: 9,
                y: 3
            )
    }
}

extension View {
    func athlthGearGhostCard(tint: Color) -> some View {
        modifier(ATHLTHGearGhostCardModifier(tint: tint))
    }
}

/// A small drawing of each kind of equipment, bundled with the app. They are
/// ATHLTH's own unbranded illustrations, not manufacturer photos: every
/// generation of a product that looks much the same shares one picture.
enum ProfileGearCatalogVisualKind: CaseIterable {
    case runningShoe, watch, ruggedWatch, roundWatch
    case inEar, stemmedInEar, openEar, overEar, other

    static func resolve(
        category: ProfileGearCategory,
        brand: String,
        model: String
    ) -> Self {
        let text = (brand + " " + model).lowercased()
        func mentions(_ words: [String]) -> Bool {
            words.contains { text.contains($0) }
        }

        switch category {
        case .shoes:
            return .runningShoe
        case .watch:
            if !text.contains("venu sq") && mentions([
                "garmin", "coros", "polar", "suunto", "forerunner",
                "fenix", "fēnix", "galaxy watch"
            ]) {
                return .roundWatch
            }
            return text.contains("ultra") ? .ruggedWatch : .watch
        case .headphones:
            if mentions(["openrun", "openswim", "openfit", "aerofit",
                         "freeclip", "linkbuds open"]) {
                return .openEar
            }
            if text.contains("max") && text.contains("airpods") ||
                mentions(["headphone", "wh-", "h100", "px8", "px7",
                          "monitor", "studio pro", "solo 4", "ace",
                          "space one", "ult wear", "momentum 4", "tune 770"]) {
                return .overEar
            }
            return mentions(["airpods", "nothing ear"]) ? .stemmedInEar : .inEar
        case .other:
            return .other
        }
    }

    /// The pictures needed for this kind.
    var imageNames: [String] {
        switch self {
        case .runningShoe: return ProfileGearShoeArtwork.layerNames
        default: return imageName.map { [$0] } ?? []
        }
    }

    /// The single drawing. Nil for shoes, which are drawn in layers, and for
    /// kinds that only have a symbol.
    var imageName: String? {
        switch self {
        case .runningShoe: return nil
        case .watch: return "GearWatchSquare"
        case .ruggedWatch: return "GearWatchRugged"
        case .roundWatch: return "GearWatchRound"
        case .inEar: return "GearEarbuds"
        case .stemmedInEar: return "GearEarbudsStem"
        case .openEar: return "GearOpenEar"
        case .overEar: return "GearHeadphones"
        case .other: return nil
        }
    }
}

/// The colours of a drawn shoe, read from the chosen or typed colour name.
enum ProfileGearShoeColor: CaseIterable {
    case black, white, gray, silver, midnight, starlight, blue, navy
    case red, green, pink, purple, beige, brown, gold, orange, yellow, clear
    case coral, burgundy, mint, turquoise, sky, lime, olive

    private var names: [String] {
        switch self {
        case .black: return ["black", "svart", "sort"]
        case .white: return ["white", "hvit"]
        case .gray: return ["gray", "grey", "grå"]
        case .silver: return ["silver", "sølv"]
        case .midnight: return ["midnight", "midnatt"]
        case .starlight: return ["starlight", "stjerneskinn"]
        case .blue: return ["blue", "blå"]
        case .navy: return ["navy", "mørkeblå"]
        case .red: return ["red", "rød"]
        case .green: return ["green", "grønn"]
        case .pink: return ["pink", "rosa"]
        case .purple: return ["purple", "lilla"]
        case .beige: return ["beige"]
        case .brown: return ["brown", "brun"]
        case .gold: return ["gold", "gull"]
        case .orange: return ["orange", "oransje"]
        case .yellow: return ["yellow", "gul"]
        case .clear: return ["transparent", "gjennomsiktig"]
        case .coral: return ["coral", "korall"]
        case .burgundy: return ["burgundy", "vinrød"]
        case .mint: return ["mint", "mintgrønn"]
        case .turquoise: return ["turquoise", "turkis"]
        case .sky: return ["sky", "himmelblå"]
        case .lime: return ["lime", "limegrønn"]
        case .olive: return ["olive", "oliven"]
        }
    }

    /// Shoe colours in the order they are offered: neutral, warm, cool.
    static let palette: [Self] = [
        .white, .starlight, .silver, .gray, .midnight, .black, .beige, .brown,
        .yellow, .gold, .orange, .coral, .red, .burgundy, .pink, .purple,
        .lime, .green, .olive, .mint, .turquoise, .sky, .blue, .navy
    ]

    /// How the colour is stored, whatever language the app is in.
    var storedName: String { (names.first ?? "").capitalized }
    var title: String { Self.localizedName(storedName) }

    /// The colour of one named part: a known name, or an exact colour the
    /// athlete has picked. Nil when the name says nothing about colour.
    static func tint(named name: String) -> Color? {
        if let custom = customComponents(name) {
            return Color(red: custom.0, green: custom.1, blue: custom.2)
        }
        return mentioned(in: name).first?.tint
    }

    static func isCustom(_ name: String) -> Bool { customComponents(name) != nil }

    /// An exact colour is stored as "#RRGGBB".
    static func customName(for color: Color) -> String? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        func part(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(red), part(green), part(blue))
    }

    /// Whether a mark on top of the colour should be dark.
    static func isLight(named name: String) -> Bool {
        guard let rgb = customComponents(name) ?? mentioned(in: name).first?.components else { return false }
        return 0.299 * rgb.0 + 0.587 * rgb.1 + 0.114 * rgb.2 > 0.62
    }

    private static func customComponents(_ name: String) -> (Double, Double, Double)? {
        let digits = name.dropFirst()
        guard name.hasPrefix("#"), digits.count == 6, digits.allSatisfy(\.isHexDigit),
              let value = UInt32(digits, radix: 16) else { return nil }
        return (Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    /// The first colour mentioned is the shoe's own, so "Black/White" is a
    /// black shoe. Navy, the drawing's own colour, stands in for an unknown
    /// name.
    static func resolve(_ value: String) -> Self {
        mentioned(in: value).first ?? .navy
    }

    /// The second colour of a two-coloured shoe: the sole.
    static func secondary(_ value: String) -> Self? {
        let found = mentioned(in: value)
        return found.dropFirst().first { $0 != found.first }
    }

    /// Stored colour names are English or typed; show them in the app's
    /// language. Unknown text is left as the athlete wrote it.
    static func localizedName(_ value: String) -> String {
        var parts = value.components(separatedBy: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        // Shoes are read from the top and down: upper, middle, sole.
        if parts.count == 3 { parts.swapAt(1, 2) }
        return parts.filter { !$0.isEmpty }.map { name -> String in
            if isCustom(name) { return ATHLTHLocalization.choose(english: "Custom color", norwegian: "Egen farge") }
            guard let color = allCases.first(where: { $0.names.contains(name.lowercased()) }),
                  let english = color.names.first, let norwegian = color.names.dropFirst().first
            else { return name }
            return ATHLTHLocalization.choose(english: english, norwegian: norwegian).capitalized
        }.joined(separator: " / ")
    }

    private static func mentioned(in value: String) -> [Self] {
        let words = value.lowercased().split { !$0.isLetter }
        var found: [Self] = []
        for word in words {
            var best: (color: Self, start: Int, length: Int)?
            for color in allCases {
                for name in color.names {
                    guard let range = word.range(of: name) else { continue }
                    let start = word.distance(from: word.startIndex, to: range.lowerBound)
                    if best == nil || start < best!.start ||
                        (start == best!.start && name.count > best!.length) {
                        best = (color, start, name.count)
                    }
                }
            }
            if let best { found.append(best.color) }
        }
        return found
    }

    private var components: (Double, Double, Double) {
        switch self {
        case .black: return (0.23, 0.24, 0.26)
        case .white: return (0.97, 0.975, 0.985)
        case .gray: return (0.60, 0.62, 0.65)
        case .silver: return (0.81, 0.83, 0.86)
        case .midnight: return (0.16, 0.20, 0.29)
        case .starlight: return (0.95, 0.91, 0.84)
        case .blue: return (0.20, 0.47, 0.86)
        case .navy: return (0.25, 0.34, 0.53)
        case .red: return (0.84, 0.18, 0.19)
        case .green: return (0.20, 0.57, 0.38)
        case .pink: return (0.96, 0.52, 0.68)
        case .purple: return (0.52, 0.37, 0.76)
        case .beige: return (0.85, 0.76, 0.62)
        case .brown: return (0.52, 0.36, 0.25)
        case .gold: return (0.85, 0.70, 0.40)
        case .orange: return (0.97, 0.49, 0.16)
        case .yellow: return (0.98, 0.83, 0.22)
        case .clear: return (0.86, 0.89, 0.92)
        case .coral: return (0.98, 0.45, 0.36)
        case .burgundy: return (0.45, 0.13, 0.25)
        case .mint: return (0.66, 0.90, 0.82)
        case .turquoise: return (0.13, 0.68, 0.70)
        case .sky: return (0.50, 0.76, 0.95)
        case .lime: return (0.80, 0.93, 0.20)
        case .olive: return (0.44, 0.47, 0.27)
        }
    }

    var tint: Color {
        Color(red: components.0, green: components.1, blue: components.2)
    }
}

/// The colours of a shoe's parts. They share the item's one colour field as
/// "upper/sole/middle", so shoes saved with one or two colours read as before.
/// An empty place is a part without its own colour: "White//Orange".
struct ProfileGearShoeColors: Equatable {
    enum Part: String, CaseIterable, Identifiable {
        case upper, middle, sole

        var id: String { rawValue }
        var title: String {
            switch self {
            case .upper: return ATHLTHLocalization.choose(english: "Upper", norwegian: "Overdel")
            case .middle: return ATHLTHLocalization.choose(english: "Middle", norwegian: "Mellomdel")
            case .sole: return ATHLTHLocalization.choose(english: "Sole", norwegian: "Såle")
            }
        }
    }

    private(set) var upper: String
    private(set) var middle: String?
    private(set) var sole: String?

    init(_ value: String) {
        let parts = value.components(separatedBy: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        func part(_ index: Int) -> String? {
            parts.indices.contains(index) && !parts[index].isEmpty ? parts[index] : nil
        }
        upper = parts.first ?? ""
        // Typed text such as "svart med rødt" names both colours at once.
        sole = parts.count > 1 ? part(1) : ProfileGearShoeColor.secondary(value)?.storedName
        middle = part(2)
    }

    var value: String {
        guard sole != nil || middle != nil else { return upper }
        return ([upper, sole ?? ""] + (middle.map { [$0] } ?? [])).joined(separator: "/")
    }

    func name(of part: Part) -> String? {
        switch part {
        case .upper: return upper.isEmpty ? nil : upper
        case .middle: return middle
        case .sole: return sole
        }
    }

    mutating func set(_ name: String?, for part: Part) {
        switch part {
        case .upper: upper = name ?? ""
        case .middle: middle = name
        case .sole: sole = name
        }
        // The drawing is navy until a colour is chosen. Keep what is shown.
        if upper.isEmpty, sole != nil || middle != nil {
            upper = ProfileGearShoeColor.navy.storedName
        }
    }

    /// The part's own colour, or nil when it follows the part next to it.
    func ownTint(of part: Part) -> Color? {
        name(of: part).flatMap { ProfileGearShoeColor.tint(named: $0) }
    }

    /// The colour the part has in the drawing.
    func shownTint(of part: Part) -> Color {
        switch part {
        case .upper: return ownTint(of: .upper) ?? ProfileGearShoeColor.navy.tint
        case .middle: return ownTint(of: .middle) ?? shownTint(of: .sole)
        // The drawn sole is white rubber tinted like the rest of the shoe.
        case .sole: return ownTint(of: .sole) ?? shownTint(of: .upper)
        }
    }
}

/// The running shoe in up to three colours: a shaded grey drawing tinted with
/// the upper's colour, the sole and the strip above it in their own colours
/// when they have one, and a few highlights on top.
struct ProfileGearShoeArtwork: View {
    static let layerNames = ["GearShoeBody", "GearShoeShine", "GearShoeAccent", "GearShoeBand"]

    let colors: ProfileGearShoeColors
    @State private var preparedKey: String?

    var body: some View {
        let picture = ProfileGearShoePicture(colors)
        // Reading the key redraws the shoe once its finished picture is ready.
        let _ = preparedKey
        Group {
            if let image = ProfileGearShoePictures.ready(picture) {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                ProfileGearShoeLayers(colors: colors)
            }
        }
        .task(id: picture) {
            guard ProfileGearShoePictures.ready(picture) == nil else { return }
            // Dragging in the colour picker passes many colours; wait for one.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled,
                  await ProfileGearShoePictures.shared.prepare(picture) != nil,
                  !Task.isCancelled else { return }
            preparedKey = picture.key
        }
    }
}

/// The shoe drawn live, layer by layer, until its finished picture is ready.
struct ProfileGearShoeLayers: View {
    let colors: ProfileGearShoeColors

    var body: some View {
        let names = ProfileGearShoeArtwork.layerNames
        ZStack {
            layer(names[0]).colorMultiply(colors.shownTint(of: .upper))
            if let sole = colors.ownTint(of: .sole) {
                layer(names[2]).colorMultiply(sole)
            }
            if let middle = colors.ownTint(of: .middle) {
                layer(names[3]).colorMultiply(middle)
            }
            layer(names[1])
        }
    }

    private func layer(_ name: String) -> some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
    }
}

/// The drawing for a product, or the category symbol when there is none.
struct ProfileGearArtwork: View {
    let category: ProfileGearCategory
    var brand: String = ""
    var model: String = ""
    /// Only the shoe drawing changes with the colour.
    var color: String = ""
    var symbolSize: CGFloat = 18

    var body: some View {
        if category == .shoes {
            ProfileGearShoeArtwork(colors: ProfileGearShoeColors(color))
                .accessibilityHidden(true)
        } else if let imageName = ProfileGearCatalogVisualKind.resolve(
            category: category, brand: brand, model: model
        ).imageName {
            Image(imageName)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .accessibilityHidden(true)
        } else {
            ProfileGearCategoryIcon(category: category, size: symbolSize)
        }
    }
}

struct ProfileGearCatalogThumbnail: View {
    let category: ProfileGearCategory
    let brand: String
    let model: String
    var color: String = ""
    var size: CGFloat = 36

    var body: some View {
        ProfileGearArtwork(
            category: category,
            brand: brand,
            model: model,
            color: color,
            symbolSize: size * 0.45
        )
        .padding(size * 0.06)
        .frame(width: size, height: size)
        .background(
            LinearGradient(
                colors: [Color.white, ATHLTHGearStage.pearl],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(Color.black.opacity(0.05), lineWidth: 0.6)
        }
        .accessibilityHidden(true)
    }
}

/// The colours behind the gear drawings.
enum ATHLTHGearStage {
    static let pearl = Color(red: 0.925, green: 0.937, blue: 0.957)
    static let spotlight = Color(red: 0.36, green: 0.43, blue: 0.56)
    static let midnight = Color(red: 0.055, green: 0.082, blue: 0.140)
    static let gold = Color(red: 0.847, green: 0.722, blue: 0.467)
}

/// The drawing for a saved item. A real uploaded photo still takes precedence
/// wherever this is used.
struct ProfileGearProductMark: View {
    let item: ProfileGearItem
    var brand: String? = nil
    var model: String? = nil
    var color: String? = nil
    var size: CGFloat = 24

    var body: some View {
        ProfileGearArtwork(
            category: item.category,
            brand: brand ?? "",
            model: model ?? item.name,
            color: color ?? "",
            symbolSize: size
        )
        .frame(width: size * 2, height: size * 2)
        .accessibilityHidden(true)
    }
}

struct RunningShoeIcon: View {
    var color: Color = ATHLTHTheme.accentDeep

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height

            ZStack {
                Path { path in
                    path.move(
                        to: CGPoint(
                            x: w * 0.10,
                            y: h * 0.64
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.35,
                            y: h * 0.39
                        ),
                        control1: CGPoint(
                            x: w * 0.16,
                            y: h * 0.61
                        ),
                        control2: CGPoint(
                            x: w * 0.23,
                            y: h * 0.43
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.57,
                            y: h * 0.53
                        ),
                        control1: CGPoint(
                            x: w * 0.43,
                            y: h * 0.37
                        ),
                        control2: CGPoint(
                            x: w * 0.46,
                            y: h * 0.50
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.91,
                            y: h * 0.66
                        ),
                        control1: CGPoint(
                            x: w * 0.68,
                            y: h * 0.57
                        ),
                        control2: CGPoint(
                            x: w * 0.82,
                            y: h * 0.58
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.87,
                            y: h * 0.79
                        ),
                        control1: CGPoint(
                            x: w * 0.96,
                            y: h * 0.70
                        ),
                        control2: CGPoint(
                            x: w * 0.94,
                            y: h * 0.77
                        )
                    )
                    path.addLine(
                        to: CGPoint(
                            x: w * 0.18,
                            y: h * 0.79
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.10,
                            y: h * 0.64
                        ),
                        control1: CGPoint(
                            x: w * 0.11,
                            y: h * 0.78
                        ),
                        control2: CGPoint(
                            x: w * 0.07,
                            y: h * 0.72
                        )
                    )
                    path.closeSubpath()
                }
                .fill(color)

                Path { path in
                    path.move(
                        to: CGPoint(
                            x: w * 0.27,
                            y: h * 0.58
                        )
                    )
                    path.addLine(
                        to: CGPoint(
                            x: w * 0.52,
                            y: h * 0.61
                        )
                    )
                    path.move(
                        to: CGPoint(
                            x: w * 0.34,
                            y: h * 0.51
                        )
                    )
                    path.addLine(
                        to: CGPoint(
                            x: w * 0.55,
                            y: h * 0.55
                        )
                    )
                    path.move(
                        to: CGPoint(
                            x: w * 0.18,
                            y: h * 0.73
                        )
                    )
                    path.addLine(
                        to: CGPoint(
                            x: w * 0.87,
                            y: h * 0.73
                        )
                    )
                }
                .stroke(
                    Color.white.opacity(0.75),
                    style: StrokeStyle(
                        lineWidth: max(1.2, w * 0.045),
                        lineCap: .round
                    )
                )
            }
        }
        .aspectRatio(1.35, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct ProfileGearCategoryIcon: View {
    let category: ProfileGearCategory
    var size: CGFloat = 22
    var color: Color = ATHLTHTheme.accentDeep

    var body: some View {
        Group {
            if category == .shoes {
                RunningShoeIcon(color: color)
                    .frame(
                        width: size * 1.18,
                        height: size
                    )
            } else {
                Image(systemName: category.systemImage)
                    .font(
                        .system(
                            size: size,
                            weight: .medium
                        )
                    )
                    .foregroundStyle(color)
            }
        }
        .frame(width: size * 1.35, height: size * 1.35)
    }
}

/// The product picture, or its category symbol when there is none.
struct ProfileGearThumbnail: View {
    let item: ProfileGearItem
    var color: String? = nil

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [ATHLTHGearStage.pearl.opacity(0.35), ATHLTHGearStage.pearl],
                                     startPoint: .top, endPoint: .bottom))
            if let imageURL = item.imageURL, let url = URL(string: imageURL) {
                ATHLTHStorageImage(url: url, maxPixelSize: 160) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit().padding(3)
                    default:
                        drawing
                    }
                }
            } else {
                drawing
            }
        }
    }

    private var drawing: some View {
        ProfileGearArtwork(category: item.category, model: item.name, color: color ?? "")
            .padding(1)
    }
}

/// The gear tile on the profile.
struct ProfileGearTile: View {
    let item: ProfileGearItem
    var color: String? = nil

    var body: some View {
        VStack(spacing: 7) {
            ProfileGearThumbnail(item: item, color: color)
                .frame(maxWidth: .infinity)
                .frame(height: 62)

            VStack(spacing: 2) {
                Text(item.category.shortTitle.uppercased())
                    .font(.system(size: 8.5, weight: .semibold))
                    .tracking(0.9)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(item.name)
                    .font(.system(size: 12, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.85)
            }
        }
        .padding(6)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity)
        .background {
            // Shadow the plain shape, not the pictures and names on it.
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white)
                .shadow(color: ATHLTHGearStage.midnight.opacity(0.07), radius: 8, y: 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [ATHLTHGearStage.gold.opacity(0.45), Color.black.opacity(0.06)],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name), \(item.category.shortTitle)")
    }
}

/// The gear card from the profile, for one workout. Each place shows what
/// this workout uses and stays empty until something is chosen.
struct WorkoutGearSelectionCard: View {
    @EnvironmentObject private var gear: ProfileGearStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var selectedGearIDs: Set<UUID>
    let activity: WorkoutActivity

    private var gearSlots: [ATHLTHWorkoutGearSlot] {
        ATHLTHWorkoutGearSlot.slots(
            activity: activity, active: gear.activeItems(for: activity),
            all: gear.items, selected: selectedGearIDs)
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func normalizeSelection() {
        let normalized = ATHLTHWorkoutGearSelectionPolicy.normalized(selectedGearIDs, items: gear.items)
        if normalized != selectedGearIDs { selectedGearIDs = normalized }
    }

    private func toggle(_ item: ProfileGearItem) {
        // One pair of shoes, one watch and one headset at a time: a new
        // choice replaces the earlier one in the same category.
        let updated = selectedGearIDs.contains(item.id)
            ? selectedGearIDs.subtracting([item.id])
            : ATHLTHWorkoutGearSelectionPolicy.selecting(item, in: selectedGearIDs, items: gear.items)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { selectedGearIDs = updated }
    }

    var body: some View {
        let slots = gearSlots
        VStack(alignment: .leading, spacing: 11) {
            ATHLTHProfileCardHeader(title: tr("Workout gear", "Utstyr for økten"), icon: "shoeprints.fill") {
                NavigationLink {
                    ProfileGearManagerView()
                } label: {
                    ATHLTHProfileCardAction(title: tr("Edit", "Rediger"))
                }
                .buttonStyle(.plain)
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { ForEach(slots) { slotControl($0) } }
            } else if slots.count > 3 {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                    ForEach(slots) { slotControl($0) }
                }
            } else {
                HStack(spacing: 8) { ForEach(slots) { slotControl($0) } }
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
        .task {
            if gear.items.isEmpty && !gear.isLoading { await gear.refresh() }
            normalizeSelection()
        }
        .onChange(of: gear.items) { _, _ in normalizeSelection() }
        .onChange(of: selectedGearIDs) { _, _ in normalizeSelection() }
    }

    @ViewBuilder
    private func slotControl(_ slot: ATHLTHWorkoutGearSlot) -> some View {
        Group {
            if slot.items.isEmpty {
                NavigationLink { ProfileGearManagerView() } label: { slotLabel(slot) }
            } else if slot.items.count == 1, let item = slot.items.first {
                Button { toggle(item) } label: { slotLabel(slot) }
            } else {
                Menu {
                    ForEach(slot.items) { item in
                        Button { toggle(item) } label: {
                            if selectedGearIDs.contains(item.id) {
                                Label(item.name, systemImage: "checkmark")
                            } else {
                                Text(item.name)
                            }
                        }
                    }
                    if !slot.chosen.isEmpty {
                        Divider()
                        Button(tr("None for this workout", "Ingen i denne økten")) {
                            selectedGearIDs.subtract(slot.chosen.map(\.id))
                        }
                    }
                } label: { slotLabel(slot) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slot.category.shortTitle)
        .accessibilityValue(slot.chosen.isEmpty
            ? tr("Nothing chosen", "Ikke valgt")
            : slot.chosen.map(\.name).joined(separator: ", "))
        .accessibilityIdentifier("athlth-gear-slot-" + slot.category.rawValue)
    }

    @ViewBuilder
    private func slotLabel(_ slot: ATHLTHWorkoutGearSlot) -> some View {
        if let item = slot.chosen.first {
            ProfileGearTile(item: item, color: gear.details(for: item)?.colorName)
                .contentShape(Rectangle())
        } else {
            ATHLTHGearEmptyTile(category: slot.category)
        }
    }
}

struct ProfileGearDetailView: View {
    @EnvironmentObject private var gear: ProfileGearStore

    let item: ProfileGearItem

    @State private var showingEdit = false

    private var currentItem: ProfileGearItem {
        gear.items.first(where: { $0.id == item.id }) ?? item
    }

    private var detail: ProfileGearDetailRecord? {
        gear.details(for: currentItem)
    }

    private var stats: ProfileGearUsageStats {
        gear.usageStats(for: currentItem)
    }

    private var history: [WorkoutGearUsageRecord] {
        gear.usage(for: currentItem)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                hero
                usageCard

                if currentItem.category == .shoes,
                   !history.isEmpty {
                    shoeInsightsCard
                }

                detailsCard
                historyCard
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(
            ATHLTHPremiumCanvas(
                accent:
                    currentItem.category == .shoes
                        ? ATHLTHTheme.vitality.opacity(0.30)
                        : ATHLTHTheme.premiumGold.opacity(0.25)
            )
        )
        .navigationTitle(currentItem.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(ATHLTHLocalization.choose(english: "Edit", norwegian: "Rediger")) {
                    showingEdit = true
                }
            }
        }
        .sheet(isPresented: $showingEdit) {
            NavigationStack {
                ProfileGearEditorView(
                    category: currentItem.category,
                    existing: currentItem
                )
            }
            .environmentObject(gear)
        }
        .task {
            await gear.refresh()
        }
    }

    private var hero: some View {
        ATHLTHUnifiedCard {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(
                        cornerRadius: 20,
                        style: .continuous
                    )
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.82),
                                ATHLTHGearGhostStyle.tint(
                                    for: currentItem.category
                                ).opacity(0.13)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                    if let value = currentItem.imageURL,
                       let url = URL(string: value) {
                        ATHLTHStorageImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .padding(8)
                            default:
                                ProfileGearProductMark(
                                    item: currentItem,
                                    brand: detail?.brand,
                                    model: detail?.model,
                                    color: detail?.colorName,
                                    size: 36
                                )
                            }
                        }
                    } else {
                        ProfileGearProductMark(
                            item: currentItem,
                            brand: detail?.brand,
                            model: detail?.model,
                            color: detail?.colorName,
                            size: 36
                        )
                    }
                }
                .frame(width: 88, height: 88)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(currentItem.name)
                            .font(.title3.weight(.bold))

                        if detail?.status == .retired {
                            statusBadge(
                                ATHLTHLocalization.choose(english: "RETIRED", norwegian: "UTE AV BRUK"),
                                tint: .secondary
                            )
                        } else if detail?.isDefaultForRunning == true {
                            statusBadge(
                                ATHLTHLocalization.choose(english: "DEFAULT", norwegian: "STANDARD"),
                                tint: ATHLTHTheme.accentDeep
                            )
                        }
                    }

                    if let subtitle = itemSubtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if currentItem.isFeatured {
                        Label(
                            ATHLTHLocalization.choose(english: "Shown on profile", norwegian: "Vises på profilen"),
                            systemImage: "star.fill"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accent)
                    }
                }

                Spacer()
            }
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    @ViewBuilder
    private var usageCard: some View {
        ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        currentItem.category == .shoes
                            ? ATHLTHLocalization.choose(english: "Shoe Usage", norwegian: "Bruk av skoen")
                            : ATHLTHLocalization.choose(english: "Usage", norwegian: "Bruk")
                    )
                    .font(.title3.weight(.bold))

                    Text(
                        currentItem.category == .shoes
                            ? ATHLTHLocalization.choose(english: "Automatically calculated from linked workouts.", norwegian: "Regnes ut automatisk fra tilknyttede økter.")
                            : ATHLTHLocalization.choose(english: "Workouts where this gear was selected.", norwegian: "Økter der utstyret var valgt.")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                ProfileGearCategoryIcon(
                    category: currentItem.category,
                    size: 20
                )
            }

            HStack(spacing: 8) {
                usageMetric(
                    title: ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter"),
                    value: "\(stats.workoutCount)"
                )

                usageMetric(
                    title: ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                    value: compactDuration(
                        stats.totalDuration
                    )
                )

                if currentItem.category == .shoes {
                    usageMetric(
                        title: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                        value: String(
                            format: "%.0f km",
                            stats.totalDistanceMeters / 1_000
                        )
                    )
                }
            }
            .padding(.top, 12)

            if currentItem.category == .shoes,
               let target = detail?.replacementTargetKM,
               target > 0 {
                let usedKM = stats.totalDistanceMeters / 1_000
                let progress = min(max(usedKM / target, 0), 1)

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(ATHLTHLocalization.choose(english: "Replacement target", norwegian: "Grense for bytte"))
                            .font(.caption.weight(.semibold))

                        Spacer()

                        Text(
                            String(
                                format: "%.0f / %.0f km",
                                usedKM,
                                target
                            )
                        )
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    ProgressView(value: progress)
                        .tint(
                            progress >= 0.90
                                ? .orange
                                : ATHLTHTheme.accent
                        )

                    if progress >= 0.80 {
                        Label(
                            replacementMessage(progress),
                            systemImage:
                                progress >= 1
                                    ? "exclamationmark.circle.fill"
                                    : "shoeprints.fill"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            progress >= 1
                                ? Color.orange
                                : ATHLTHTheme.accentDeep
                        )
                    } else {
                        Text(replacementMessage(progress))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 14)
            }

            if let lastUsed = stats.lastUsedAt {
                HStack {
                    Label(
                        ATHLTHLocalization.choose(english: "Last used", norwegian: "Sist brukt"),
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Text(
                        lastUsed.formatted(
                            date: .abbreviated,
                            time: .omitted
                        )
                    )
                    .font(.caption.weight(.semibold))
                }
                .padding(.top, 12)
            }
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    private var shoeInsightsCard: some View {
        let distances = history.compactMap(\.distanceMeters)
        let longest = distances.max() ?? 0
        let average =
            distances.isEmpty
                ? 0
                : distances.reduce(0, +) /
                    Double(distances.count)
        let threshold = Calendar.current.date(
            byAdding: .day,
            value: -30,
            to: Date()
        ) ?? .distantPast
        let last30 = history
            .filter { $0.startedAt >= threshold }
            .compactMap(\.distanceMeters)
            .reduce(0, +)

        return ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Shoe Insights", norwegian: "Sko-innsikt"))
                        .font(.title3.weight(.bold))
                    Text(
                        ATHLTHLocalization.choose(english: "Based only on workouts linked to this pair.", norwegian: "Basert kun på økter som er koblet til dette paret.")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                RunningShoeIcon(
                    color: ATHLTHTheme.accentDeep
                )
                .frame(width: 34, height: 26)
            }

            HStack(spacing: 8) {
                usageMetric(
                    title: ATHLTHLocalization.choose(english: "Longest", norwegian: "Lengste"),
                    value: String(
                        format: "%.1f km",
                        longest / 1_000
                    )
                )

                usageMetric(
                    title: ATHLTHLocalization.choose(english: "Avg workout", norwegian: "Snitt per økt"),
                    value: String(
                        format: "%.1f km",
                        average / 1_000
                    )
                )

                usageMetric(
                    title: ATHLTHLocalization.choose(english: "Last 30d", norwegian: "Siste 30 d"),
                    value: String(
                        format: "%.0f km",
                        last30 / 1_000
                    )
                )
            }
            .padding(.top, 12)
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    private var detailsCard: some View {
        ATHLTHUnifiedCard {
            Text(ATHLTHLocalization.choose(english: "Details", norwegian: "Detaljer"))
                .font(.title3.weight(.bold))

            VStack(spacing: 10) {
                if let brand = detail?.brand {
                    detailRow(ATHLTHLocalization.choose(english: "Brand", norwegian: "Merke"), brand)
                }

                if let model = detail?.model {
                    detailRow(ATHLTHLocalization.choose(english: "Model", norwegian: "Modell"), model)
                }

                if let color = detail?.colorName {
                    detailRow(ATHLTHLocalization.choose(english: "Color", norwegian: "Farge"), ProfileGearShoeColor.localizedName(color))
                }

                if currentItem.category == .shoes {
                    if let size = detail?.sizeLabel {
                        detailRow(ATHLTHLocalization.choose(english: "Size", norwegian: "Størrelse"), size)
                    }

                    if let use = detail?.shoeUseType {
                        detailRow(ATHLTHLocalization.choose(english: "Rotation", norwegian: "Rotasjon"), use.title)
                    }

                    if let purchased = detail?.purchasedDate {
                        detailRow(
                            ATHLTHLocalization.choose(english: "Purchased", norwegian: "Kjøpt"),
                            purchased.formatted(
                                date: .abbreviated,
                                time: .omitted
                            )
                        )
                    }

                    if let first =
                        detail?.firstUsedDate ??
                        stats.firstUsedAt {
                        detailRow(
                            ATHLTHLocalization.choose(english: "First used", norwegian: "Først brukt"),
                            first.formatted(
                                date: .abbreviated,
                                time: .omitted
                            )
                        )
                    }
                } else if let type = detail?.gearTypeLabel {
                    detailRow(ATHLTHLocalization.choose(english: "Type", norwegian: "Type"), type)
                }

                detailRow(
                    ATHLTHLocalization.choose(english: "Status", norwegian: "Status"),
                    detail?.status.title ?? ATHLTHLocalization.choose(english: "Active", norwegian: "Aktiv")
                )

                if let notes = detail?.notes,
                   !notes.isEmpty {
                    Divider()
                    Text(notes)
                        .font(.subheadline)
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )
                }

                if detail == nil {
                    Text(
                        ATHLTHLocalization.choose(english: "Edit this item to add brand, color and more details.", norwegian: "Rediger for å legge til merke, farge og flere detaljer.")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading
                    )
                }
            }
            .padding(.top, 10)
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    private var historyCard: some View {
        ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Workout History", norwegian: "Økthistorikk"))
                        .font(.title3.weight(.bold))
                    Text(
                        ATHLTHLocalization.choose(english: "Usage is linked to the actual completed workout.", norwegian: "Bruk knyttes til den faktiske fullførte økten.")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Text("\(history.count)")
                    .font(.headline.monospacedDigit())
            }

            if history.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(ATHLTHTheme.accent)

                    Text(
                        ATHLTHLocalization.choose(english: "No workouts are linked to this gear yet.", norwegian: "Ingen økter er koblet til dette utstyret ennå.")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()
                }
                .padding(.top, 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(history.prefix(20)) { record in
                        HStack(spacing: 11) {
                            Image(
                                systemName: workoutIcon(
                                    record.activityType
                                )
                            )
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.accent)
                            .frame(width: 34, height: 34)
                            .background(
                                ATHLTHTheme.accentSoft,
                                in: RoundedRectangle(
                                    cornerRadius: 10
                                )
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.workoutTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)

                                Text(
                                    record.startedAt.formatted(
                                        date: .abbreviated,
                                        time: .shortened
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                if currentItem.category == .shoes,
                                   let meters = record.distanceMeters,
                                   meters > 0 {
                                    Text(
                                        String(
                                            format: "%.2f km",
                                            meters / 1_000
                                        )
                                    )
                                    .font(.caption.weight(.semibold))
                                }

                                Text(
                                    compactDuration(
                                        record.durationSeconds
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 10)

                        if record.id != history.prefix(20).last?.id {
                            Divider()
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    private var itemSubtitle: String? {
        var parts: [String] = []

        if let brand = detail?.brand {
            parts.append(brand)
        }

        if let model = detail?.model {
            parts.append(model)
        }

        if currentItem.category == .shoes,
           let use = detail?.shoeUseType {
            parts.append(use.title)
        }

        if currentItem.category == .other,
           let type = detail?.gearTypeLabel {
            parts.append(type)
        }

        return parts.isEmpty
            ? currentItem.category.title
            : parts.joined(separator: " · ")
    }

    private func statusBadge(
        _ title: String,
        tint: Color
    ) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                tint.opacity(0.10),
                in: Capsule()
            )
    }

    private func usageMetric(
        title: String,
        value: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )

            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.91),
                    ATHLTHGearGhostStyle.tint(
                        for: currentItem.category
                    ).opacity(0.075)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 13,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 13,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.86),
                lineWidth: 0.8
            )
        }
    }

    private func detailRow(
        _ title: String,
        _ value: String
    ) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private func replacementMessage(
        _ progress: Double
    ) -> String {
        if progress >= 1 {
            return ATHLTHLocalization.choose(english: "You have reached your own replacement target.", norwegian: "Du har nådd din egen grense for bytte.")
        }

        if progress >= 0.90 {
            return ATHLTHLocalization.choose(english: "Approaching your replacement target.", norwegian: "Du nærmer deg grensen for bytte.")
        }

        if progress >= 0.80 {
            return ATHLTHLocalization.choose(english: "Keep an eye on wear as you approach your target.", norwegian: "Følg med på slitasjen når du nærmer deg grensen.")
        }

        return ATHLTHLocalization.choose(english: "Your target is personal — replace shoes based on condition and comfort.", norwegian: "Grensen er din egen. Bytt sko ut fra slitasje og komfort.")
    }

    private func workoutIcon(
        _ activity: String
    ) -> String {
        switch activity.lowercased() {
        case "running": return "figure.run"
        case "walking": return "figure.walk"
        case "strength": return "dumbbell.fill"
        case "cycling": return "figure.outdoor.cycle"
        default: return "figure.mixed.cardio"
        }
    }

    private func compactDuration(
        _ seconds: TimeInterval
    ) -> String {
        let minutes = max(Int((seconds / 60).rounded()), 0)

        if minutes >= 60 {
            let hours = minutes / 60
            let remainder = minutes % 60
            let hour = ATHLTHLocalization.choose(english: "h", norwegian: "t")
            return remainder == 0
                ? "\(hours)\(hour)"
                : "\(hours)\(hour) \(remainder)m"
        }

        return "\(minutes)m"
    }
}
