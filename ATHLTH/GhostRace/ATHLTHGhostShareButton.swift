import SwiftUI

/// Shares a finished result as an image or as a message to a friend.
struct ATHLTHGhostShareButton: View {
    let result: ATHLTHSoloGhostComparison.Result
    var compact = false
    @EnvironmentObject private var session: AppSessionStore
    @State private var payload: ATHLTHAwardSharePayload?

    var body: some View {
        if session.signedIn, result.outcome != .incomplete {
            Button {
                payload = .ghostRace(owner: session.profile.userID, result: result)
            } label: {
                if compact {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                } else {
                    Label(ATHLTHLocalization.choose(english: "Share result", norwegian: "Del resultatet"),
                          systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 13))
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(ATHLTHTheme.primaryText)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Share result", norwegian: "Del resultatet"))
            .sheet(item: $payload) { payload in
                NavigationStack { ATHLTHAwardShareView(payload: payload) }
            }
        }
    }
}
