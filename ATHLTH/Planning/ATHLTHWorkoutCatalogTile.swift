import SwiftUI

/// Isolated, data-only display for a catalog recipe. Parent-level filter,
/// preview and selection changes no longer compile into the tile body.
/// The source recipe remains immutable; personal workout creation happens
/// only when the user selects a workout.
struct ATHLTHWorkoutCatalogTile: View, Equatable {
    let entry: WorkoutTemplateCatalogEntry
    /// Incremented on published catalog refresh to invalidate row content.
    let catalogRevision: Int
    let compact: Bool
    let includePreview: Bool
    let history: ATHLTHLibraryWorkoutHistory.Summary?
    var blockCountOverride: Int? = nil
    var artworkSceneOverride: ATHLTHPlanWorkoutArtwork.TrainingScene? = nil
    var subtitleOverride: String? = nil
    var distanceLabelOverride: String? = nil

    private var distanceLabel: String? {
        distanceLabelOverride ?? ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(category: entry.category, blocks: entry.blocks)
    }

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
            lhs.artworkSceneOverride == rhs.artworkSceneOverride &&
            lhs.subtitleOverride == rhs.subtitleOverride &&
            lhs.distanceLabelOverride == rhs.distanceLabelOverride &&
            lhs.entry.difficulty == rhs.entry.difficulty &&
            lhs.entry.title == rhs.entry.title &&
            lhs.entry.summary == rhs.entry.summary &&
            lhs.entry.category == rhs.entry.category &&
            lhs.entry.estimatedDurationMinutes == rhs.entry.estimatedDurationMinutes
    }

    private var artworkScene: ATHLTHPlanWorkoutArtwork.TrainingScene {
        artworkSceneOverride ?? ATHLTHPlanWorkoutArtwork.scene(for: entry)
    }

    private var categoryLabel: String {
        subtitleOverride ?? entry.localizedCategoryTitle
    }

    @ViewBuilder private var timeAndDistance: some View {
        if let minutes = entry.estimatedDurationMinutes, minutes > 0 {
            Label("~\(minutes) min", systemImage: "clock")
                .fixedSize(horizontal: true, vertical: false)
        }
        if let distanceLabel {
            Label(distanceLabel, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse") + ": " + distanceLabel)
        }
    }

    private var listPartsLabel: some View {
        Label(ATHLTHLocalization.choose(english: "\(blockCount) parts", norwegian: "\(blockCount) deler"), systemImage: "list.number")
            .fixedSize(horizontal: true, vertical: false)
    }

    private var gridPartsLabel: some View {
        Label(ATHLTHLocalization.choose(english: "\(blockCount) parts", norwegian: "\(blockCount) deler"), systemImage: "square.stack")
    }

    var body: some View {
        if compact {
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHWorkoutLibraryArtwork(scene: artworkScene, symbol: entry.systemImage, grid: true)

            Text(ATHLTHLibraryName.workoutCard(entry.title, grid: true))
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityLabel(entry.title)

            Text(categoryLabel)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)

            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) {
                    timeAndDistance
                    if blockCount > 0 { gridPartsLabel }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) { timeAndDistance }
                    if blockCount > 0 { gridPartsLabel }
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 198, alignment: .topLeading)
        .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
        }
        } else {
        HStack(alignment: .center, spacing: 13) {
            ATHLTHWorkoutLibraryArtwork(scene: artworkScene, symbol: entry.systemImage, grid: false)

            VStack(alignment: .leading, spacing: 5) {
                Text(categoryLabel.uppercased())
                    .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
                    .tracking(1.4)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)

                Text(ATHLTHLibraryName.conciseWorkoutName(entry.title))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(3)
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
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) {
                        if blockCount > 0 { listPartsLabel }
                        timeAndDistance
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        if blockCount > 0 { listPartsLabel }
                        HStack(spacing: 9) { timeAndDistance }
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

            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.trailing, 23)
        .athlthExerciseLibraryRowChrome(isWorkoutPicker: false)
        }
    }
}
