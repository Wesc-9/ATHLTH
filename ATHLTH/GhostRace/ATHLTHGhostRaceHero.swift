import SwiftUI

/// The Ghost Race artwork with its title. Used on every Ghost Race page.
struct ATHLTHGhostRaceHero<Footer: View>: View {
    let title: String
    let subtitle: String
    var image = "GhostRaceHero"
    var height: CGFloat = 340
    var alignment: Alignment = .top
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
        .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
        .background {
            ATHLTHGhostArtwork(image: image, alignment: alignment)
        }
        .clipShape(RoundedRectangle(cornerRadius: ATHLTHTrainDesign.radius, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 18, y: 9)
    }
}

extension ATHLTHGhostRaceHero where Footer == EmptyView {
    init(title: String, subtitle: String, image: String = "GhostRaceHero",
         height: CGFloat = 340, alignment: Alignment = .top) {
        self.init(title: title, subtitle: subtitle, image: image, height: height,
                  alignment: alignment) { EmptyView() }
    }
}

/// Bounded, clipped artwork with a dark base that keeps white text readable.
struct ATHLTHGhostArtwork: View {
    let image: String
    var alignment: Alignment = .center

    var body: some View {
        GeometryReader { geometry in
            Image(image)
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: alignment)
                .clipped()
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: Color(red: 0.03, green: 0.05, blue: 0.09).opacity(0.05), location: 0),
                            .init(color: Color(red: 0.03, green: 0.05, blue: 0.09).opacity(0.18), location: 0.42),
                            .init(color: Color(red: 0.03, green: 0.05, blue: 0.09).opacity(0.90), location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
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
