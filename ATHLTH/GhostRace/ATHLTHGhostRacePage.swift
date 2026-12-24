import SwiftUI

/// The photo at the top of a Ghost Race page. Each way to race keeps the
/// picture from the card that opened it.
enum ATHLTHGhostHeaderArt {
    case duel, route, distance, freeRun

    var image: String {
        switch self {
        case .duel: return "GhostRaceHero"
        case .route: return "ProfileHero"
        case .distance: return "GhostHeaderDistance"
        case .freeRun: return "GhostHeaderFreeRun"
        }
    }

    var alignment: Alignment { self == .route ? .topTrailing : .top }

    /// Matches the top edge, so pulling the page down never shows a seam.
    var sky: Color {
        switch self {
        case .duel: return ATHLTHGhostArtwork.sky
        case .route: return Color(red: 28 / 255, green: 99 / 255, blue: 153 / 255)
        case .distance: return Color(red: 127 / 255, green: 116 / 255, blue: 111 / 255)
        case .freeRun: return Color(red: 82 / 255, green: 85 / 255, blue: 96 / 255)
        }
    }

    /// The runners start at the very top of this artwork and need free sky
    /// for the status bar. The other photos already contain it.
    var needsSky: Bool { self == .duel }
}

/// Every Ghost Race page: a full-width photo behind the status bar, the
/// choices below it and an optional bar with the next step.
struct ATHLTHGhostRacePage<Content: View, Action: View>: View {
    let title: String
    let subtitle: String
    var art: ATHLTHGhostHeaderArt = .duel
    /// The first page shows the whole artwork.
    var showsWholeArtwork = false
    @ViewBuilder var content: Content
    @ViewBuilder var action: Action
    @State private var headerVisible = true

    var body: some View {
        GeometryReader { proxy in
            // Wide iPad layouts keep the card; there the runners would be cropped.
            let fullWidth = proxy.size.width < 600
            let overPhoto = fullWidth && headerVisible
            ScrollView {
                VStack(spacing: 0) {
                    header(width: proxy.size.width, topInset: proxy.safeAreaInsets.top, fullWidth: fullWidth)
                    content
                        .padding(18)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea(edges: fullWidth ? .top : [])
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y < 230 } action: { _, visible in
                headerVisible = visible
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { action }
            .navigationTitle(headerVisible ? "" : title)
            .toolbarBackground(overPhoto ? .hidden : .automatic, for: .navigationBar)
            .toolbarColorScheme(overPhoto ? .dark : nil, for: .navigationBar)
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func header(width: CGFloat, topInset: CGFloat, fullWidth: Bool) -> some View {
        let sky = art.needsSky ? max(0, topInset - 54) : 0
        let height: CGFloat = showsWholeArtwork ? min(width * 0.96, 420) : min(width * 0.84, 380) - sky
        return ATHLTHGhostRaceHero(
            title: title, subtitle: subtitle, image: art.image,
            height: fullWidth ? height : (showsWholeArtwork ? 380 : 300),
            alignment: art.alignment, bleed: fullWidth ? sky : nil,
            sky: art.sky, deepShade: !art.needsSky)
            .padding(.horizontal, fullWidth ? 0 : 18)
            .padding(.top, fullWidth ? 0 : 18)
            .frame(maxWidth: fullWidth ? .infinity : 760)
    }
}

extension ATHLTHGhostRacePage where Action == EmptyView {
    init(title: String, subtitle: String, art: ATHLTHGhostHeaderArt = .duel,
         showsWholeArtwork: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, art: art, showsWholeArtwork: showsWholeArtwork,
                  content: content) { EmptyView() }
    }
}

struct ATHLTHGhostSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(ATHLTHTrainDesign.cardTitle)
            .foregroundStyle(ATHLTHTheme.primaryText)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Stays at the bottom, so the chosen race and the next step are always in view.
struct ATHLTHGhostActionBar: View {
    let summary: String
    let detail: String
    let title: String
    var busy = false
    var enabled = true
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: action) {
                ZStack {
                    Text(title).opacity(busy ? 0 : 1)
                    if busy { ProgressView().tint(ATHLTHTheme.card) }
                }
                .font(.headline)
                .foregroundStyle(ATHLTHTheme.card)
                .padding(.horizontal, 24)
                .frame(minHeight: 50)
                .background(ATHLTHTrainDesign.ink, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!enabled || busy)
            .opacity(enabled ? 1 : 0.4)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}
