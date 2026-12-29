import SwiftUI

/// One shared preview for every ATHLTH workout source. The selection screen
/// reads the real, executable timeline without mutating sets, targets or rest.
struct ATHLTHWorkoutContentsPreview: View {
    let workout: PlannedSession?
    let catalogBlocks: [WorkoutTemplateBlock]?
    var maximumVisibleBlocks: Int? = 3

    init(workout: PlannedSession, maximumVisibleBlocks: Int? = 3) {
        self.workout = workout
        self.catalogBlocks = nil
        self.maximumVisibleBlocks = maximumVisibleBlocks
    }

    init(blocks: [WorkoutTemplateBlock], maximumVisibleBlocks: Int? = 3) {
        self.workout = nil
        self.catalogBlocks = blocks
        self.maximumVisibleBlocks = maximumVisibleBlocks
    }

    private var blocks: [WorkoutTemplateBlock] {
        if let catalogBlocks { return catalogBlocks }
        if let workout { return ATHLTHUnifiedWorkout.editorBlocks(from: workout) }
        return []
    }

    var body: some View {
        let resolved = blocks
        Group {
            if maximumVisibleBlocks == nil {
                completeOutline(resolved)
            } else {
                compactOutline(
                    resolved,
                    maximumVisible: maximumVisibleBlocks ?? 3
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Keep the compact list used across Library and Plan lightweight. Only
    /// the full inspection sheet expands/group-compacts the executable sets.
    private func compactOutline(
        _ blocks: [WorkoutTemplateBlock],
        maximumVisible: Int
    ) -> some View {
        let visible = Array(blocks.prefix(max(0, maximumVisible)))
        return VStack(alignment: .leading, spacing: 9) {
            sectionHeading(remaining: blocks.count)
            if visible.isEmpty {
                emptyState
            } else {
                ForEach(visible.indices, id: \.self) { index in
                    let block = visible[index]
                    HStack(alignment: .top, spacing: block.isRestOrActiveRecovery ? 7 : 9) {
                        Image(systemName: block.isRestOrActiveRecovery
                              ? "pause.fill" : block.kind.systemImage)
                            .font(.system(
                                size: block.isRestOrActiveRecovery ? 11 : 13,
                                weight: .semibold
                            ))
                            .frame(
                                width: block.isRestOrActiveRecovery ? 19 : 22,
                                height: block.isRestOrActiveRecovery ? 19 : 22
                            )
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .background(ATHLTHTheme.accentSoft, in: Circle())

                        VStack(alignment: .leading, spacing: 3) {
                            Text(block.kind == .rest
                                ? ATHLTHLocalization.choose(
                                    english: "Pause", norwegian: "Pause"
                                  )
                                : block.title)
                                .font(.system(
                                    size: block.isRestOrActiveRecovery ? 12 : 14,
                                    weight: .medium
                                ))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(compactSubtitle(block))
                                .font(.system(
                                    size: block.isRestOrActiveRecovery ? 10 : 11
                                ))
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if blocks.count > visible.count {
                    Text(ATHLTHLocalization.choose(
                        english: "+ \(blocks.count - visible.count) more steps",
                        norwegian: "+ \(blocks.count - visible.count) øktdeler"
                    ))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
        }
    }

    private func compactSubtitle(_ block: WorkoutTemplateBlock) -> String {
        if block.kind == .rest {
            // Keep pause as the main heading, followed by its purpose/time.
            return ATHLTHWorkoutSelectionOverview.Row(
                id: 0, steps: [block]
            ).subtitle
        }
        return [block.resolvedPhase.title, block.targetText]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// The full inspection uses the same summary as the review page.
    @ViewBuilder
    private func completeOutline(_ blocks: [WorkoutTemplateBlock]) -> some View {
        let sections = ATHLTHWorkoutReviewModel.sections(for: blocks)
        if sections.isEmpty {
            emptyState
        } else {
            ATHLTHWorkoutReviewOutline(sections: sections)
        }
    }

    private func sectionHeading(remaining: Int?) -> some View {
        HStack(spacing: 6) {
            Text(ATHLTHLocalization.choose(
                english: "EXERCISES & STEPS", norwegian: "ØVELSER OG ØKTDELER"
            ))
            .font(.system(size: 10, weight: .bold))
            .tracking(1.2)
            .foregroundStyle(ATHLTHTheme.mutedText)
            Spacer(minLength: 0)
            if let remaining, remaining > 0 {
                Text(ATHLTHLocalization.choose(
                    english: "\(remaining) steps",
                    norwegian: "\(remaining) øktdeler"
                ))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
    }

    private var emptyState: some View {
        Text(ATHLTHLocalization.choose(
            english: "No detailed steps are saved for this workout. You can add them in the workout builder.",
            norwegian: "Denne økten har ingen lagrede deløkter. Du kan legge dem til i øktbyggeren."
        ))
        .font(.caption)
        .foregroundStyle(ATHLTHTheme.mutedText)
    }
}


/// Artwork is only resolved in the full workout inspection, not in compact
/// scrolling Library/Plan cards. Route images share the existing cache.
struct ATHLTHWorkoutPreviewArtwork: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    let block: WorkoutTemplateBlock
    let size: CGFloat

    var body: some View {
        if let id = block.routeID {
            if let route = session.workoutRoutes.first(where: { $0.id == id || $0.sharedSourceRouteID == id }) {
                ATHLTHWorkoutRouteThumbnail(route: route, size: size)
            } else {
                fallback("map")
            }
        } else if let entry = exerciseLibrary.entryForWorkoutArtwork(block) {
            ExerciseArtwork(entry: entry, size: size).equatable()
        } else if let kind = block.groupKind, block.kind != .exercise && block.kind != .run {
            ATHLTHWorkoutFormatArtwork(kind: kind, size: size)
        } else {
            fallback(block.kind.systemImage)
        }
    }

    private func fallback(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .frame(width: size, height: size)
            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
    }
}
