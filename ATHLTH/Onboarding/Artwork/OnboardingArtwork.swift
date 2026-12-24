import SwiftUI
import UIKit

struct OnboardingHeroPhoto: View {
    // The photo has a tall, dark ceiling: the name and the tagline stand on it
    // instead of on the bright sky, whatever the shape of the screen.
    private static let image =
        UIImage(named: "OnboardingHeroTall") ?? UIImage(named: "OnboardingHero")

    /// The photo made ready to draw, so it does not hold up the opening.
    var preparedImage: UIImage?
    /// How far down the tagline reaches on this screen, in points.
    let captionBottom: @MainActor (CGSize) -> CGFloat

    static func prepareImage() async -> UIImage? {
        await image?.byPreparingForDisplay()
    }

    /// The part of the photo that is cut away at the top. A full-height iPhone
    /// shows the whole height, so nothing is cut there.
    static func topCrop(
        for size: CGSize,
        photoHeight: CGFloat,
        captionBottom: CGFloat
    ) -> CGFloat {
        // Here the ceiling still covers the width of the tagline. On a wide
        // screen the photo sits a little higher, so the face stays between the
        // tagline and the buttons.
        let ceilingRow: CGFloat = size.width > size.height ? 0.24 : 0.20
        let overflow = max(photoHeight - size.height, 0)
        return min(max(photoHeight * ceilingRow - captionBottom, 0), overflow)
    }

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let image = preparedImage ?? Self.image,
                   image.size.width > 0,
                   image.size.height > 0 {
                    let scale = max(
                        proxy.size.width / image.size.width,
                        proxy.size.height / image.size.height
                    )
                    let photoHeight = image.size.height * scale

                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .frame(
                            width: image.size.width * scale,
                            height: photoHeight
                        )
                        .offset(
                            y: -Self.topCrop(
                                for: proxy.size,
                                photoHeight: photoHeight,
                                captionBottom: captionBottom(proxy.size)
                            )
                        )
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height,
                            alignment: .top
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
