import SwiftUI
import UIKit


/// Compact Home hero used by the 1.5.3 dashboard.
///
/// The hero has only one primary job: expose today's next action. When no
/// workout is planned it shows two compact Quick Train actions. When a workout
/// exists it becomes the workout launcher. Utility shortcuts are overlaid
/// by the Home screen instead of inside this hero.
struct ATHLTHHomeDashboardHero: View {
    let imageName: String
    let workout: PlannedSession?
    let isStarting: Bool
    var activeActionTitle: String? = nil
    let onStart: () -> Void
    let onOpenPlan: () -> Void

    private var resolvedHeight: CGFloat {
        workout == nil && activeActionTitle == nil ? 218 : 248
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
                // edge when a planned-workout action needs readable text.
                if workout != nil || activeActionTitle != nil {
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
                    // Keep the functional planned-workout launcher below.
                    Spacer(minLength: 0)

                    if let activeActionTitle {
                        Button(action: onStart) {
                            Label(activeActionTitle, systemImage: "waveform.path.ecg")
                                .font(.headline)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .foregroundStyle(ATHLTHTheme.primaryText)
                                .background(.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home-open-existing-workout")
                    } else if let workout {
                        plannedWorkoutContent(
                            workout
                        )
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
    }

    private func plannedWorkoutContent(
        _ workout: PlannedSession
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 6
        ) {
            Text("NESTE ØKT")
                .font(
                    .system(
                        size: 10.5,
                        weight: .bold
                    )
                )
                .tracking(0.8)
                .foregroundStyle(
                    .white.opacity(0.88)
                )

            Text(workout.title)
                .font(
                    .system(
                        size:
                            UIDevice.current
                                .userInterfaceIdiom == .pad
                                ? 29
                                : 25,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            HStack(spacing: 13) {
                if let distance =
                        workout.targetDistanceKilometers,
                   distance > 0 {
                    heroMetric(
                        icon:
                            workout.kind.systemImage,
                        value:
                            formatDistance(
                                distance
                            )
                    )
                }

                if let pace =
                        workout
                            .targetPaceSecondsPerKilometer,
                   pace > 0 {
                    heroMetric(
                        icon: "speedometer",
                        value:
                            formatPace(pace)
                    )
                }

                if let minutes =
                        workout.durationMinutes,
                   minutes > 0 {
                    heroMetric(
                        icon: "stopwatch",
                        value:
                            formatDuration(
                                minutes
                            )
                    )
                }
            }

            HStack(spacing: 8) {
                Button(action: onStart) {
                    HStack(spacing: 7) {
                        if isStarting {
                            ProgressView()
                                .controlSize(
                                    .mini
                                )
                                .tint(
                                    ATHLTHTheme
                                        .primaryText
                                )
                        } else {
                            Image(
                                systemName:
                                    "play.fill"
                            )
                            .font(
                                .system(
                                    size: 11,
                                    weight: .bold
                                )
                            )
                        }

                        Text(
                            isStarting
                                ? "Starter…"
                                : "Start økt"
                        )
                        .font(
                            .system(
                                size: 12.5,
                                weight: .bold
                            )
                        )
                    }
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                    .padding(
                        .horizontal,
                        15
                    )
                    .frame(height: 39)
                    .background(
                        Color.white.opacity(0.97),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(isStarting)

                Button(
                    action: onOpenPlan
                ) {
                    HStack(spacing: 5) {
                        Image(
                            systemName:
                                "calendar"
                        )
                        .font(
                            .system(
                                size: 10.5,
                                weight: .semibold
                            )
                        )

                        Text("Plan")
                            .font(
                                .system(
                                    size: 11.5,
                                    weight: .semibold
                                )
                            )
                    }
                    .foregroundStyle(.white)
                    .padding(
                        .horizontal,
                        12
                    )
                    .frame(height: 37)
                    .background(
                        Color.black
                            .opacity(0.24),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .stroke(
                                Color.white
                                    .opacity(0.35),
                                lineWidth: 0.7
                            )
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 1)
        }
        .shadow(
            color: Color.black.opacity(0.22),
            radius: 8,
            y: 3
        )
    }

    private func heroMetric(
        icon: String,
        value: String
    ) -> some View {
        Label {
            Text(value)
                .font(
                    .system(
                        size: 11.5,
                        weight: .semibold
                    )
                )
        } icon: {
            Image(systemName: icon)
                .font(
                    .system(
                        size: 12,
                        weight: .semibold
                    )
                )
        }
        .foregroundStyle(.white)
    }

    private func formatDistance(
        _ kilometers: Double
    ) -> String {
        if kilometers.rounded() ==
            kilometers {
            return
                "\(Int(kilometers)) km"
        }

        return String(
            format: "%.1f km",
            locale: Locale.current,
            kilometers
        )
    }

    private func formatPace(
        _ seconds: Double
    ) -> String {
        let rounded =
            max(
                Int(seconds.rounded()),
                0
            )
        let minutes = rounded / 60
        let remaining = rounded % 60

        return String(
            format: "%d:%02d/km",
            minutes,
            remaining
        )
    }

    private func formatDuration(
        _ minutes: Int
    ) -> String {
        if minutes < 60 {
            return "\(minutes) min"
        }

        let hours = minutes / 60
        let remainder =
            minutes % 60

        if remainder == 0 {
            return "\(hours) t"
        }

        return
            "\(hours)t \(remainder)m"
    }
}


/// Home has a single scroll surface: the decorative header is ordinary
/// content, not a pinned overlay. No full-feed clipping or scroll mask.
struct ATHLTHHomeScrollingLayout<Hero: View, Content: View>: View {
    private let hero: Hero
    private let content: Content
    private let onRefresh: (@MainActor () async -> Void)?

    init(
        onRefresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder hero: () -> Hero,
        @ViewBuilder content: () -> Content
    ) {
        self.hero = hero()
        self.content = content()
        self.onRefresh = onRefresh
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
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
                if let onRefresh {
                    ATHLTHHomePullRefreshStrip(onRefresh: onRefresh)
                }
                content
            }
            .frame(maxWidth: .infinity)
            .background { ATHLTHHomeBounceControl().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .athlthScrollPhaseProbe(.home)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .accessibilityIdentifier("athlth-home-dashboard-scroll")
    }
}

/// A swipe that starts in the gap below the hero refreshes without
/// moving the hero or enabling scroll-view rubber-banding anywhere.
enum ATHLTHHomePullRefreshPolicy {
    static func shouldRefresh(translation: CGSize) -> Bool {
        let upward = -translation.height
        return upward >= 44 && upward > abs(translation.width) * 1.4
    }
}

private struct ATHLTHHomePullRefreshStrip: View {
    let onRefresh: @MainActor () async -> Void
    @GestureState private var armed = false
    @State private var isRefreshing = false

    var body: some View {
        ZStack {
            if isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Refreshing", norwegian: "Oppdaterer"
                    ))
            } else {
                VStack(spacing: 3) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9, weight: .semibold))
                    Capsule()
                        .frame(width: 30, height: 3)
                }
                .foregroundStyle(ATHLTHTrainDesign.secondary.opacity(armed ? 1 : 0.50))
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 10)
                .updating($armed) { value, state, _ in
                    state = ATHLTHHomePullRefreshPolicy.shouldRefresh(translation: value.translation)
                }
                .onEnded { value in
                    if ATHLTHHomePullRefreshPolicy.shouldRefresh(translation: value.translation) {
                        startRefresh()
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Refresh Home", norwegian: "Oppdater Hjem"
        ))
        .accessibilityValue(isRefreshing ? ATHLTHLocalization.choose(
            english: "Refreshing", norwegian: "Oppdaterer"
        ) : "")
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Swipe up to refresh", norwegian: "Dra opp for å oppdatere"
        ))
        .accessibilityAction { startRefresh() }
        .accessibilityIdentifier("athlth-home-pull-refresh")
    }

    @MainActor
    private func startRefresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task { @MainActor in
            defer { isRefreshing = false }
            await onRefresh()
        }
    }
}

/// Disable rubber-banding only on the dashboard scroll view, not on other tabs.
private struct ATHLTHHomeBounceControl: UIViewRepresentable {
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
