import SwiftUI

/// Tells a conversation when the keyboard, or a low window, leaves too little
/// height for everything around the messages.
///
/// The header, the insight row and the four starter buttons of Coach take
/// about 340 points. With less than that the message field ends up behind the
/// keyboard, as on an iPad mini lying down.
struct ATHLTHConversationRoomReader: ViewModifier {
    @Binding var isShortOfRoom: Bool
    @ScaledMetric private var roomyHeight: CGFloat = 380

    init(isShortOfRoom: Binding<Bool>) {
        _isShortOfRoom = isShortOfRoom
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { [roomyHeight = roomyHeight] geometry in
                // A panel that is sliding in can report no height at first.
                geometry.size.height > 0 && geometry.size.height < roomyHeight
            } action: { isShort in
                isShortOfRoom = isShort
            }
    }
}
