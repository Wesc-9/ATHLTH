import SwiftUI
import UIKit


/// Compact Home hero used by the 1.5.3 dashboard.
///
/// The artwork is the Home identity. Planned workouts live in the calendar
/// below; the only action here returns to a workout already in progress.
struct ATHLTHHomeDashboardHero: View {
    let imageName: String
    var activeActionTitle: String? = nil
    let onOpenActiveWorkout: () -> Void

    private var resolvedHeight: CGFloat {
        activeActionTitle == nil ? 218 : 248
    }

    @State private var startTaps = 0

    private func start() {
        startTaps += 1
        onOpenActiveWorkout()
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Image(imageName)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .scaledToFill()
                    .frame(
                        width: proxy.size.width,
                        height: proxy.size.height
                    )
                    // Keep the complete ATHLTH architecture/logo artwork
                    // visible on narrow screens. The source is designed at
                    // 16:9 for the Home hero; do not overscan or shift focus.
                    .clipped()
                    .accessibilityHidden(true)

                // The artwork is the Home identity. Only dim its lower
                // edge when the active-workout action needs readable text.
                if activeActionTitle != nil {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.32),
                            .init(color: Color.black.opacity(0.10), location: 0.62),
                            .init(color: Color.black.opacity(0.47), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }

                VStack(alignment: .leading, spacing: 0) {
                    // No promotional title or tagline over the image.
                    Spacer(minLength: 0)

                    if let activeActionTitle {
                        Button(action: start) {
                            HStack(spacing: 8) {
                                ATHLTHMarkShape()
                                    .fill(ATHLTHTheme.primaryText)
                                    .frame(width: 24, height: 24)
                                    .accessibilityHidden(true)
                                Text(activeActionTitle)
                            }
                                .font(.headline)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .foregroundStyle(ATHLTHTheme.primaryText)
                                .background { Capsule().fill(.regularMaterial).opacity(0.85) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home-open-existing-workout")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: .leading
                )

            }
        }
        .frame(height: resolvedHeight)
        .clipped()
        .sensoryFeedback(.impact(weight: .medium), trigger: startTaps)
    }
}


/// Home has a single scroll surface: the decorative header is ordinary
/// content, not a pinned overlay. No full-feed clipping or scroll mask.
struct ATHLTHHomeScrollingLayout<Hero: View, Content: View>: View {
    private let hero: Hero
    private let content: Content

    init(
        @ViewBuilder hero: () -> Hero,
        @ViewBuilder content: () -> Content
    ) {
        self.hero = hero()
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                    .overlay(alignment: .bottom) {
                        LinearGradient(
                            colors: [.clear, ATHLTHTrainDesign.canvas],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 18)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                    .accessibilityIdentifier("athlth-home-scrolling-hero")
                content
            }
            .frame(maxWidth: .infinity)
            .background { ATHLTHScrollBounceLock().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.hidden)
        #if targetEnvironment(simulator)
        .defaultScrollAnchor(ATHLTHStoreDemo.startsAtFeed ? .bottom : nil)
        #endif
        .scrollDismissesKeyboard(.interactively)
        .athlthScrollPhaseProbe(.home)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .accessibilityIdentifier("athlth-home-dashboard-scroll")
    }
}

/// Disable rubber-banding only on the enclosing scroll view, so a page stops
/// where its content ends. Not for pages with pull-to-refresh.
struct ATHLTHScrollBounceLock: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            configure()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            configure()
        }

        func configure() {
            var ancestor = superview
            while let view = ancestor {
                if let scroll = view as? UIScrollView {
                    scroll.bounces = false
                    return
                }
                ancestor = view.superview
            }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: Probe, context: Context) {
        uiView.configure()
    }
}
