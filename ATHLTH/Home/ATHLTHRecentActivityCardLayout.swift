import SwiftUI

/// Responsive recent-workout feed layout. The media fills the card on
/// compact iPhones, while wide iPad windows show media and details side by side.
enum ATHLTHRecentActivityLayoutPolicy {
    /// One artwork height for every workout card (Home, history and profile),
    /// whatever the activity or photograph.
    static let feedArtworkHeight: CGFloat = 156
    static let historyArtworkHeight = feedArtworkHeight
    static let homeFeedArtworkHeight = feedArtworkHeight

    static func artworkHeight(horizontal: Bool) -> CGFloat {
        horizontal ? 158 : 132
    }
}

