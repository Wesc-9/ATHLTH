import SwiftUI

/// Relative per-session muscle focus, based on recorded exercises and sets.
/// These colors do not measure fatigue, tissue damage or injury risk.
enum ATHLTHStrengthFocusTint {
    static func color(for intensity: Double) -> Color {
        let normalized = intensity.isFinite ? min(max(intensity, 0), 1) : 0
        switch normalized {
        case 0.85...:
            return Color(red: 0.80, green: 0.27, blue: 0.23)
        case 0.55..<0.85:
            return Color(red: 0.91, green: 0.47, blue: 0.20)
        default:
            return Color(red: 0.79, green: 0.60, blue: 0.32)
        }
    }
}

/// Identical premium strength artwork in the workout-complete review and
/// Home's recent-activity strip. The 2400px studio photograph is bundled:
/// no blurry 3 KB thumbnail, network fetch or duplicated card artwork.
struct ATHLTHStrengthCompletedHeroCard: View {
    static let backgroundAssetName = "StrengthQuickHero"

    let profile: StrengthMuscleProfile
    let duration: TimeInterval
    let exerciseCount: Int?
    let volumeKilograms: Double?
    let height: CGFloat
    var compact = false
    var showsCompletionLabel = true
    // The result, activity feed and detail screen use the same layered artwork.
    var showsMetrics = true
    var detailMetadata: String? = nil
    var cornerRadius: CGFloat? = nil
    // Only the compact Home activity strip uses the clearer photo treatment.
    var recentActivityStrip = false
    // Opt-in styling for strength details; Home and completion retain their look.
    var trainDetailStyle = false
    // Feed artwork uses the shared activity overlay instead of a second title.
    var feedBackgroundOnly = false

    private let ink = Color(red: 0.14, green: 0.15, blue: 0.16)
    private let secondaryInk = Color(red: 0.35, green: 0.38, blue: 0.42)
    private let warmAccent = Color(red: 0.48, green: 0.34, blue: 0.21)
    private let muscleAccent = Color(red: 0.82, green: 0.44, blue: 0.22)

    private var focus: String {
        let top = profile.topActivations
            .prefix(2)
            .map { $0.region.activityDisplayTitle }
        guard !top.isEmpty else {
            return ATHLTHLocalization.choose(
                english: "Strength training",
                norwegian: "Styrketrening"
            )
        }
        return top.joined(separator: " · ")
    }

    private var sessionRegionTints: [StrengthMuscleRegion: Color] {
        // All strength summary surfaces share the same warm, intensity-based
        // visualization. Never use the old green default on this hero.
        var tints: [StrengthMuscleRegion: Color] = [:]
        for activation in profile.activations {
            tints[activation.region] = ATHLTHStrengthFocusTint.color(
                for: profile.intensity(for: activation.region)
            )
        }
        return tints
    }

    private var compactDurationLabel: String {
        guard duration.isFinite, duration > 0 else { return "—" }
        let minutes = max(1, Int((duration / 60).rounded()))
        return minutes >= 60
            ? "\(minutes / 60)t \(minutes % 60)m"
            : "\(minutes) min"
    }

    private var durationLabel: String {
        guard duration.isFinite, duration > 0 else { return "—" }
        let seconds = max(Int(duration.rounded()), 0)
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        let remainder = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
            : String(format: "%d:%02d", minutes, remainder)
    }

    private var volumeLabel: String {
        guard let volumeKilograms, volumeKilograms.isFinite,
              volumeKilograms > 0 else { return "—" }
        return volumeKilograms >= 1000
            ? String(format: "%.1f t", volumeKilograms / 1000)
            : String(format: "%.0f kg", volumeKilograms)
    }

    var body: some View {
        GeometryReader { geometry in
            let cardHeight = geometry.size.height
            let cardWidth = geometry.size.width
            let small = compact || cardHeight < 250
            let tight = cardHeight < 170
            let displaysMetrics = showsMetrics && !tight && !feedBackgroundOnly
            let footerHeight: CGFloat = displaysMetrics ? (small ? 46 : 75) : 0

            ZStack(alignment: .topLeading) {
                // Reuse the original user-supplied barbell photograph on every
                // strength-completion surface (never the treadmill photo).
                // The anatomical figures are drawn as separate native vectors.
                Image(Self.backgroundAssetName)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: cardWidth, height: cardHeight)
                    .clipped()
                    // A quieter treatment only for Home's recent-activity strip.
                    // Keep the original photo, crop and geometry unchanged.
                    // Compact recent cards favor muscle readability over busy
                    // photographic detail; the original asset is unchanged.
                    .saturation(feedBackgroundOnly ? 1 : (recentActivityStrip ? 0.58 : (trainDetailStyle ? 0.95 : 0.75)))
                    .contrast(feedBackgroundOnly ? 1 : (trainDetailStyle ? 0.97 : (recentActivityStrip ? 0.83 : 0.88)))

                if feedBackgroundOnly {
                    Color.clear
                } else if trainDetailStyle {
                    // Preserve the clean studio image and darken only enough
                    // for the white title and gold caption to be readable.
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.31), location: 0),
                            .init(color: .clear, location: 0.36),
                            .init(color: .clear, location: 0.55),
                            .init(color: .black.opacity(0.58), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else {
                    // The existing completion/Home artwork is unchanged.
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(recentActivityStrip ? 0.30 : 0.64), location: 0),
                            .init(color: Color.white.opacity(recentActivityStrip ? 0.22 : 0.36), location: 0.42),
                            .init(color: Color(red: 0.98, green: 0.97, blue: 0.95)
                                .opacity(recentActivityStrip ? 0.52 : 0.79), location: 1)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    LinearGradient(
                        colors: [
                            .clear,
                            .white.opacity(0.10),
                            .white.opacity(recentActivityStrip ? 0.55 : 0.91)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: footerHeight + 28)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }

                if recentActivityStrip && !feedBackgroundOnly {
                    // Lighten the underlying gym details behind the black
                    // title without changing the title's size or position.
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.43),
                            Color.white.opacity(0.19),
                            .clear
                        ],
                        center: .bottomLeading,
                        startRadius: 0,
                        endRadius: max(cardWidth * 0.62, 120)
                    )
                    .allowsHitTesting(false)

                    if !profile.activations.isEmpty {
                        // Subtle ivory separation behind the existing
                        // front/back muscle figures; no atlas modifications.
                        RadialGradient(
                            colors: [
                                Color.white.opacity(0.42),
                                Color.white.opacity(0.16),
                                .clear
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: 125
                        )
                        .frame(
                            width: min(cardWidth * 0.48, 245),
                            height: cardHeight * 0.90
                        )
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity,
                            alignment: .bottomTrailing
                        )
                        .padding(.trailing, 8)
                        .allowsHitTesting(false)
                    }
                }

                if !profile.activations.isEmpty {
                    // In strength details, keep both atlas orientations on the
                    // right, above the metric tiles. Other uses of this shared
                    // artwork retain their original full-height muscle map.
                    StrengthMuscleMapView(
                        profile: profile,
                        compact: true,
                        style: .activation,
                        presentation: .home,
                        activationTint: muscleAccent,
                        regionTints: sessionRegionTints,
                        warmIvoryBase: true
                    )
                    .frame(
                        width: min(cardWidth * (recentActivityStrip && tight ? 0.72 : (tight ? 0.52 : 0.43)), tight ? 175 : 245),
                        height: min(cardHeight * (recentActivityStrip && tight ? 0.95 : (trainDetailStyle ? 0.76 : 0.81)), 255)
                    )
                    // The slightly narrower silhouettes leave a clear space for
                    // the title, focus label and two information tiles.
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, tight ? 6 : 13)
                    .padding(.bottom, displaysMetrics ? footerHeight + 5 : 11)
                    .allowsHitTesting(false)
                }

                if !feedBackgroundOnly {
                VStack(alignment: .leading, spacing: 0) {
                    if let detailMetadata {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(
                                ATHLTHLocalization.choose(english: "STRENGTH", norwegian: "STYRKE"),
                                systemImage: "dumbbell.fill"
                            )
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.2)
                            Text(detailMetadata)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(trainDetailStyle ? Color.white.opacity(0.94) : secondaryInk)
                    } else if showsCompletionLabel {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "WORKOUT COMPLETE",
                                norwegian: "ØKT FULLFØRT"
                            ),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.system(size: small ? 8 : 10, weight: .bold))
                        .tracking(small ? 0.9 : 1.5)
                        .foregroundStyle(warmAccent)
                    }

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: small ? 1 : 4) {
                        Text(ATHLTHLocalization.choose(
                            english: "Strength", norwegian: "Styrke"
                        ))
                        .font(.system(size: recentActivityStrip && tight ? 16 : (tight ? 20 : (small ? 25 : 35)), weight: .bold,
                                      design: .rounded))
                        .tracking(-0.5)
                        .foregroundStyle(trainDetailStyle ? Color.white : ink)

                        if !(recentActivityStrip && tight) {
                            Text(focus)
                                .font(.system(size: tight ? 10 : (small ? 12 : 17),
                                              weight: .medium))
                                .foregroundStyle(trainDetailStyle ? ATHLTHTrainDesign.gold : secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.77)
                        }
                    }
                    .frame(maxWidth: cardWidth * (tight ? 0.52 : (small ? 0.50 : 0.49)),
                           alignment: .leading)
                    .padding(.bottom, trainDetailStyle ? 12 : (tight ? 2 : (small ? 9 : 16)))

                    if trainDetailStyle {
                        // Only genuine recorded values are displayed in the image.
                        HStack(spacing: 7) {
                            if duration.isFinite, duration > 0 {
                                detailMetric(
                                    "clock",
                                    compactDurationLabel,
                                    ATHLTHLocalization.choose(
                                        english: "Duration",
                                        norwegian: "Varighet"
                                    )
                                )
                            }
                            if let exerciseCount, exerciseCount > 0 {
                                detailMetric(
                                    "dumbbell.fill",
                                    String(exerciseCount),
                                    ATHLTHLocalization.choose(
                                        english: "Exercises",
                                        norwegian: "Øvelser"
                                    )
                                )
                            }
                        }
                    }

                    if displaysMetrics {
                    HStack(spacing: 0) {
                        metric("stopwatch", durationLabel,
                               ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                               small: small)
                        metricDivider
                        metric("dumbbell.fill", exerciseCount.map(String.init) ?? "—",
                               ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"),
                               small: small)
                        metricDivider
                        metric("scalemass.fill", volumeLabel,
                               ATHLTHLocalization.choose(english: "Volume", norwegian: "Volum"),
                               small: small)
                    }
                    .frame(height: footerHeight)
                    }
                }
                .padding(.horizontal, small ? 13 : 20)
                .padding(.top, small ? 12 : 19)
                .padding(.bottom, small ? 6 : 10)
                }
            }
            .frame(width: cardWidth, height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius ?? (compact ? 20 : 28),
                                        style: .continuous))
            .overlay {
                // Embedded feed artwork is clipped and bordered by its
                // outer card; never draw a second outline inside it.
                if cornerRadius != 0 {
                    RoundedRectangle(cornerRadius: cornerRadius ?? (compact ? 20 : 28),
                                     style: .continuous)
                        .strokeBorder(Color.black.opacity(0.07), lineWidth: 0.8)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")), " +
            "\(focus), \(durationLabel), \(exerciseCount.map(String.init) ?? "—") " +
            "\(ATHLTHLocalization.choose(english: "exercises", norwegian: "øvelser")), " +
            "\(volumeLabel)"
        )
    }

    // Same warm-paper/metallic-edge language as the other Train cards.
    // Kept compact so both metrics fit inside the photo without covering
    // the anatomical figures or changing the workout-complete design.
    private func detailMetric(
        _ icon: String,
        _ value: String,
        _ label: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .accessibilityHidden(true)

                Text(value)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(ATHLTHTrainDesign.secondary)
                .lineLimit(1)
        }
        .frame(width: 74, alignment: .leading)
        .padding(.horizontal, 8)
        .frame(height: 55)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(ATHLTHTrainDesign.paper.opacity(0.95))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.95),
                            ATHLTHTrainDesign.gold.opacity(0.52),
                            ATHLTHTrainDesign.rule.opacity(0.50)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        }
        .shadow(color: ATHLTHTrainDesign.bronze.opacity(0.12), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(warmAccent.opacity(0.22))
            .frame(width: 0.8, height: 30)
    }

    private func metric(
        _ icon: String,
        _ value: String,
        _ label: String,
        small: Bool
    ) -> some View {
        VStack(spacing: small ? 1 : 5) {
            HStack(spacing: small ? 3 : 7) {
                Image(systemName: icon)
                    .font(.system(size: small ? 9 : 13, weight: .semibold))
                    .foregroundStyle(warmAccent)
                Text(value)
                    .font(.system(size: small ? 12 : 17, weight: .bold,
                                  design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(label)
                .font(.system(size: small ? 9 : 11))
                .foregroundStyle(secondaryInk)
        }
        .frame(maxWidth: .infinity)
    }
}
