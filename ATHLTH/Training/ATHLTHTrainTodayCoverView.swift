import SwiftUI

/// The approved, sunlit ATHLTH Today cover: theme-adjusted architecture, quiet
/// serif typography and a compact section selector. Pure presentation; never owns
/// workout state, timers or Apple Watch recording.
struct ATHLTHTrainTodayCoverView: View {
    let day: Date
    @Binding var selection: ATHLTHTrainSection

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.defaultTheme.rawValue

    private var ink: Color { ATHLTHTrainDesign.ink }

    private var coverHeight: CGFloat {
        let fullHeight = (dynamicTypeSize.isAccessibilitySize ? 465.0 : 378.0)
            + ATHLTHCoverSafeArea.statusBarTop
        // Compact phone layouts show more of Today's cards without scaling text.
        // Keep the original room for larger text sizes and regular-width iPad.
        return horizontalSizeClass == .compact && dynamicTypeSize <= .large
            ? fullHeight * 0.8 : fullHeight
    }

    var body: some View {
        // Observe theme changes but resolve through the account-aware palette.
        let _ = appearanceTheme
        let isMidnight = ATHLTHTheme.isMidnight
        let highlight = isMidnight
            ? Color(red: 0.94, green: 0.97, blue: 1.0)
            : Color(red: 0.99, green: 0.975, blue: 0.95)
        let lowerWash = isMidnight
            ? Color(red: 0.72, green: 0.82, blue: 0.94)
            : Color(red: 0.94, green: 0.89, blue: 0.82)

        GeometryReader { geometry in
            let safeTop = max(geometry.safeAreaInsets.top,
                              ATHLTHCoverSafeArea.statusBarTop)
            ZStack(alignment: .topLeading) {
                Image("GoalRecovery")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    // Cool the existing photo, not its layout or the text above it.
                    .saturation(isMidnight ? 0.84 : 1.0)
                    .colorMultiply(isMidnight ? Color(red: 0.88, green: 0.95, blue: 1.0) : .white)
                    .accessibilityHidden(true)

                // Readable type, but with the architecture and athlete left
                // clearly visible. No fake statistics are part of this image.
                LinearGradient(
                    stops: [
                        .init(color: highlight.opacity(0.95), location: 0),
                        .init(color: highlight.opacity(0.72), location: 0.36),
                        .init(color: .clear, location: 0.82)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                LinearGradient(
                    colors: [.clear, lowerWash.opacity(0.18)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 0) {
                    ATHLTHTrainHeaderRow(selection: $selection)

                    ATHLTHTrainPageTitle(title: ATHLTHLocalization.choose(english: "Today", norwegian: "I dag"))
                        .padding(.top, 22)

                    Text(ATHLTHLocalization.choose(
                        english: "Stronger habits\nin a more beautiful everyday.",
                        norwegian: "Sterkere vaner\ni en vakrere hverdag."
                    ))
                    .font(ATHLTHTrainDesign.pageSubtitle)
                    .foregroundStyle(ink.opacity(0.73))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 9)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 24 + safeTop)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .topLeading)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            // The first pixel is artwork, not a rounded white corner.
            // Only the lower corners are rounded beneath the overlapping card.
            .clipShape(UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: 0, bottomLeading: 25,
                                   bottomTrailing: 25, topTrailing: 0),
                style: .continuous
            ))
        }
        .frame(height: coverHeight)
        .accessibilityElement(children: .contain)
        .accessibilityValue(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
    }

}
