import SwiftUI

/// The Ghost Race artwork with its title. Used on every Ghost Race page.
struct ATHLTHGhostRaceHero<Footer: View>: View {
    let title: String
    let subtitle: String
    var image = "GhostRaceHero"
    var height: CGFloat = 340
    var alignment: Alignment = .top
    /// Height of the sky drawn above the artwork when the hero runs edge to
    /// edge behind the status bar. Nil shows the rounded card.
    var bleed: CGFloat? = nil
    /// Continues above the artwork when the page is pulled down.
    var sky = ATHLTHGhostArtwork.sky
    /// Bright photos need a darker base than the Ghost Race artwork.
    var deepShade = false
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("GHOST RACE")
                .font(.caption2.weight(.semibold))
                .tracking(2.4)
                .foregroundStyle(.white.opacity(0.78))
                .accessibilityHidden(true)
            Text(title)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
            footer
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: height + (bleed ?? 0), alignment: .bottomLeading)
        .background {
            ATHLTHGhostArtwork(image: image, alignment: alignment, deepShade: deepShade)
                .padding(.top, bleed ?? 0)
        }
        .background(alignment: .bottom) {
            // Extends past the top so that pulling down never opens a gap.
            if bleed != nil {
                sky.padding(.top, -600)
            }
        }
        .clipShape(ATHLTHGhostHeroShape(isCard: bleed == nil))
        .shadow(color: .black.opacity(bleed == nil ? 0.16 : 0), radius: 18, y: 9)
    }
}

extension ATHLTHGhostRaceHero where Footer == EmptyView {
    init(title: String, subtitle: String, image: String = "GhostRaceHero",
         height: CGFloat = 340, alignment: Alignment = .top, bleed: CGFloat? = nil,
         sky: Color = ATHLTHGhostArtwork.sky, deepShade: Bool = false) {
        self.init(title: title, subtitle: subtitle, image: image, height: height,
                  alignment: alignment, bleed: bleed, sky: sky, deepShade: deepShade) { EmptyView() }
    }
}

/// The rounded card, or a full-width header that leaves the sky above it free.
private struct ATHLTHGhostHeroShape: Shape {
    let isCard: Bool

    func path(in rect: CGRect) -> Path {
        isCard
            ? RoundedRectangle(cornerRadius: ATHLTHTrainDesign.radius, style: .continuous).path(in: rect)
            : Path(CGRect(x: rect.minX, y: rect.minY - 600, width: rect.width, height: rect.height + 600))
    }
}

/// Bounded, clipped artwork with a dark base that keeps white text readable.
struct ATHLTHGhostArtwork: View {
    /// The color along the top edge of the Ghost Race artwork.
    static let sky = Color(red: 39 / 255, green: 53 / 255, blue: 81 / 255)

    let image: String
    var alignment: Alignment = .center
    var deepShade = false

    private static let base = Color(red: 0.03, green: 0.05, blue: 0.09)

    private var shade: [Gradient.Stop] {
        deepShade
            ? [.init(color: Self.base.opacity(0.10), location: 0),
               .init(color: Self.base.opacity(0.12), location: 0.38),
               .init(color: Self.base.opacity(0.58), location: 0.66),
               .init(color: Self.base.opacity(0.94), location: 1)]
            : [.init(color: Self.base.opacity(0.05), location: 0),
               .init(color: Self.base.opacity(0.18), location: 0.42),
               .init(color: Self.base.opacity(0.90), location: 1)]
    }

    var body: some View {
        GeometryReader { geometry in
            Image(image)
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: alignment)
                .clipped()
                .overlay {
                    LinearGradient(stops: shade, startPoint: .top, endPoint: .bottom)
                }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// A photo tile for one way to race.
struct ATHLTHGhostRaceTile: View {
    let title: String
    let detail: String
    let icon: String
    let image: String
    var height: CGFloat = 158

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.17), in: Circle())
                .accessibilityHidden(true)
            Spacer(minLength: 12)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.86))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(15)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .background { ATHLTHGhostArtwork(image: image, alignment: .top) }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
