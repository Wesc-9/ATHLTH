import SwiftUI

/// Responsive recent-workout feed layout. The media fills the card on
/// compact iPhones, while wide iPad windows show media and details side by side.
enum ATHLTHRecentActivityLayoutPolicy {
    static func isHorizontal(
        availableWidth: CGFloat,
        accessibilityText: Bool = false
    ) -> Bool {
        availableWidth >= 650 && !accessibilityText
    }

    /// One artwork height for every workout card (Home, history and profile),
    /// whatever the activity or photograph.
    static let feedArtworkHeight: CGFloat = 156
    static let historyArtworkHeight = feedArtworkHeight
    static let homeFeedArtworkHeight = feedArtworkHeight

    static func artworkHeight(horizontal: Bool) -> CGFloat {
        horizontal ? 158 : 132
    }

    static func artworkWidth(for width: CGFloat, horizontal: Bool) -> CGFloat {
        horizontal ? width * 0.39 : width
    }
}

