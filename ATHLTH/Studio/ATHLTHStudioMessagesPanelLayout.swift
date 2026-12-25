import CoreGraphics

/// Where the iPad messages sit, given the width the open page has for itself.
/// The menu is never part of that width, so both can be open together.
struct ATHLTHStudioMessagesPanelLayout: Equatable, Sendable {
    static let preferredWidth: CGFloat = 420
    static let minimumWidth: CGFloat = 340
    /// An iPhone-wide page is the narrowest that still reads well beside them.
    static let minimumPageWidth: CGFloat = 372
    /// Enough of the page stays in view to tap it and close the messages.
    static let visiblePageStrip: CGFloat = 56

    let width: CGFloat
    /// False when the messages lie over the page instead of making room.
    let isBesidePage: Bool

    init(pageWidth: CGFloat) {
        let room = pageWidth - Self.minimumPageWidth
        if room >= Self.minimumWidth {
            width = min(Self.preferredWidth, room)
            isBesidePage = true
        } else if pageWidth - Self.visiblePageStrip >= Self.minimumWidth {
            width = min(Self.preferredWidth, pageWidth - Self.visiblePageStrip)
            isBesidePage = false
        } else {
            width = max(0, pageWidth)
            isBesidePage = false
        }
    }
}
