import SwiftUI

/// Isolated, data-only display for a catalog recipe. Parent-level filter,
/// preview and selection changes no longer compile into the tile body.
/// The source recipe remains immutable; personal workout creation happens
/// only when the user selects a workout.
struct ATHLTHWorkoutCatalogTile: View, Equatable {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.champagne.rawValue
    let entry: WorkoutTemplateCatalogEntry
    /// Incremented on published catalog refresh to invalidate row content.
    let catalogRevision: Int
    let compact: Bool
    let includePreview: Bool
    let history: ATHLTHLibraryWorkoutHistory.Summary?
    var blockCountOverride: Int? = nil

    private var blockCount: Int { blockCountOverride ?? entry.blocks.count }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        // Avoid deep comparison of hundreds of workout blocks on every
        // unrelated state update. The catalog store owns contentRevision.
        lhs.entry.id == rhs.entry.id &&
            lhs.catalogRevision == rhs.catalogRevision &&
            lhs.compact == rhs.compact &&
            lhs.includePreview == rhs.includePreview &&
            lhs.history == rhs.history &&
            lhs.blockCountOverride == rhs.blockCountOverride &&
            lhs.entry.title == rhs.entry.title &&
            lhs.entry.summary == rhs.entry.summary &&
            lhs.entry.category == rhs.entry.category &&
            lhs.entry.estimatedDurationMinutes == rhs.entry.estimatedDurationMinutes
    }

    var body: some View {
        let _ = appearanceTheme
        if compact {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: entry.systemImage)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 44, height: 44)
                .background(ATHLTHTheme.accentSoft,
                            in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)

            Text(ATHLTHLibraryName.workoutCard(entry.title, grid: true))
                .font(.subheadline.weight(.semibold))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityLabel(entry.title)

            Text(entry.categoryTitle)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)

            Spacer(minLength: 0)
            let metadataLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                : AnyLayout(HStackLayout(spacing: 9))
            metadataLayout {
                if let minutes = entry.estimatedDurationMinutes, minutes > 0 {
                    Label("~\(minutes) min", systemImage: "clock")
                }
                if blockCount > 0 {
                    Label(ATHLTHLocalization.choose(
                        english: "\(blockCount) parts",
                        norwegian: "\(blockCount) deler"
                    ), systemImage: "square.stack")
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .athlthPremiumSurface(.compact, radius: 20)
        } else {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: entry.systemImage)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 50, height: 50)
                .background(
                    ATHLTHPlanDesign.accentInk.opacity(0.10),
                    in: RoundedRectangle(
                        cornerRadius: 16,
                        style: .continuous
                    )
                )

            VStack(alignment: .leading, spacing: 5) {
                Text(entry.categoryTitle.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(1.4)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)

                Text(ATHLTHLibraryName.workoutCard(entry.title, grid: false))
                    .font(.headline)
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                    .accessibilityLabel(entry.title)
                    .multilineTextAlignment(.leading)

                Text(entry.summary)
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)

                let metadataLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                    : AnyLayout(HStackLayout(spacing: 9))
                metadataLayout {
                    if blockCount > 0 {
                        Label(ATHLTHLocalization.choose(
                            english: "\(blockCount) parts", norwegian: "\(blockCount) deler"
                        ), systemImage: "list.number")
                    }

                    if let minutes =
                        entry.estimatedDurationMinutes {
                        Label(
                            "~\(minutes) min",
                            systemImage: "clock"
                        )
                    }
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
                .padding(.top, 2)

                if includePreview {
                    ATHLTHWorkoutContentsPreview(blocks: entry.blocks)
                        .padding(.top, 7)
                }

                if let last = history {
                    ATHLTHLastWorkoutHistoryLabel(summary: last)
                        .padding(.top, 4)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .athlthPremiumSurface(.standard)
        }
    }
}
