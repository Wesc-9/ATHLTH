import SwiftUI
import UIKit

struct OnboardingHeroPhoto: View {
    private static let image = UIImage(named: "OnboardingHero")
    // The same photo with a taller, darker ceiling: on a full-height iPhone the
    // name and the tagline stand on the ceiling instead of on the bright sky.
    private static let tallImage = UIImage(named: "OnboardingHeroTall")

    static func usesTallArtwork(for size: CGSize) -> Bool {
        size.width > 0 && size.height / size.width > 1.9
    }

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let image = Self.usesTallArtwork(for: proxy.size)
                    ? (Self.tallImage ?? Self.image)
                    : Self.image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .scaledToFill()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height
                        )
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.17, green: 0.14, blue: 0.12),
                            Color(red: 0.05, green: 0.05, blue: 0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay {
                        Image(systemName: "figure.strengthtraining.traditional")
                            .font(.system(size: 72, weight: .thin))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }
            }
            .frame(
                width: proxy.size.width,
                height: proxy.size.height
            )
        }
        .accessibilityHidden(true)
    }
}
