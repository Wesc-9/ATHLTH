import SwiftUI

/// Small, non-interactive repeat connector, sized by its two adjacent rows.
private struct ATHLTHIntervalPairConnector: Shape {
    var annotated = false

    func path(in rect: CGRect) -> Path {
        let x = annotated ? rect.midX : rect.minX + 2
        let right = rect.maxX - 1
        let top = rect.minY + 3
        let bottom = max(top + 6, rect.maxY - 3)
        var path = Path()
        path.move(to: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: x + 3, y: top))
        path.addQuadCurve(to: CGPoint(x: x, y: top + 4),
                          control: CGPoint(x: x, y: top))
        if annotated, bottom - top > 24 {
            path.addLine(to: CGPoint(x: x, y: rect.midY - 9))
            path.move(to: CGPoint(x: x, y: rect.midY + 9))
        }
        path.addLine(to: CGPoint(x: x, y: bottom - 4))
        path.addQuadCurve(to: CGPoint(x: x + 3, y: bottom),
                          control: CGPoint(x: x, y: bottom))
        path.addLine(to: CGPoint(x: right, y: bottom))
        for y in [top, bottom] {
            path.move(to: CGPoint(x: right - 4, y: y - 3))
            path.addLine(to: CGPoint(x: right, y: y))
            path.addLine(to: CGPoint(x: right - 4, y: y + 3))
        }
        return path
    }
}

/// Shared compact interval presentation for the workout planner and library.
/// The full sequence stays in the existing recipe; these rows only summarize it.
struct ATHLTHCompactIntervalRows: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Environment(\.locale) private var locale
    @AppStorage("settings.measurement") private var measurementRaw = "metric"

    let compact: ATHLTHStudioPhaseRenderRows.CompactInterval
    let onEffort: () -> Void
    let onRecovery: () -> Void
    // Opt in only from the detailed editor; library previews stay unchanged.
    var flowAnnotation: String? = nil
    var showsPosition = true
    var showsLibraryExercises = false
    var effortTitleOverride: String? = nil
    var recoveryTitleOverride: String? = nil

    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink }
    private var paper: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.paper : ATHLTHPlanDesign.surface }
    private var workoutGold: Color { ATHLTHTheme.premiumGold }
    private var workoutGoldInk: Color { ATHLTHTheme.planGoldInk }
    private var groupGoldIcon: Color { ATHLTHTheme.planPaleGold }

    var body: some View {
        HStack(spacing: 5) {
            if compact.hasRecovery {
                ATHLTHIntervalPairConnector(annotated: flowAnnotation != nil)
                    .stroke(ink.opacity(0.65), style: StrokeStyle(
                        lineWidth: 1.25, lineCap: .round, lineJoin: .round
                    ))
                    .frame(width: flowAnnotation == nil ? 15 : 27)
                    .padding(.vertical, 24)
                    .overlay {
                        if let flowAnnotation {
                            annotationText(flowAnnotation)
                        }
                    }
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            } else if let flowAnnotation {
                annotationText(flowAnnotation)
                    .frame(width: 27)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 5) {
                intervalCompactRow(
                    title: effortTitleOverride ?? (showsLibraryExercises
                        ? (compact.effortExercise?.title ?? ATHLTHLocalization.choose(english: "Varied exercises", norwegian: "Varierte øvelser"))
                        : compact.effortTitle),
                    symbol: compact.effortExercise.map { $0.cardioChoice.symbol(walking: $0.walking) } ?? "figure.run",
                    value: compact.effort, label: "1", targets: compact.effortTargets,
                    reference: compact.effortReference, exercise: compact.effortExercise
                ) { onEffort() }
                if compact.hasRecovery {
                    intervalCompactRow(
                        title: recoveryTitleOverride ?? compact.recoveryTitle,
                        symbol: compact.recoveryExercise.map { $0.cardioChoice.symbol(walking: $0.walking) }
                            ?? (compact.recoveryTargets.activeRecoveryActivity.isSet ? "figure.walk" : "pause.fill"),
                        value: compact.recovery, label: "2", targets: compact.recoveryTargets,
                        reference: compact.recoveryReference, exercise: compact.recoveryExercise
                    ) { onRecovery() }
                }
            }
        }
    }

    private func annotationText(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(ink.opacity(0.8))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private func intervalTargetText<Value: Equatable>(
        _ target: ATHLTHStudioPhaseRenderRows.CompactInterval.Target<Value>,
        format: (Value) -> String
    ) -> String? {
        switch target {
        case .unset: return nil
        case .varied: return ATHLTHLocalization.choose(english: "Varied", norwegian: "Varierer")
        case .value(let value): return format(value)
        }
    }

    private func intervalPaceText(_ pace: Double, treadmill: Bool) -> String {
        let measurement = MeasurementPreference(rawValue: measurementRaw) ?? .metric
        if treadmill {
            let speed = ATHLTHPlannedTreadmillTargets.displaySpeed(3_600 / pace, measurement: measurement)
            return speed.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
                + " " + measurement.runningSpeedUnit
        }
        let seconds = Int(ATHLTHPlannedTreadmillTargets.displayPace(
            pace, measurement: measurement
        ).rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
            + " " + measurement.runningPaceUnit
    }

    private func intervalCompactRow(
        title: String, symbol: String, value: String, label: String,
        targets: ATHLTHStudioPhaseRenderRows.CompactInterval.RowTargets,
        reference: WorkoutTemplateBlock?, exercise: ATHLTHIntervalCardioExercise?,
        action: @escaping () -> Void
    ) -> some View {
        let zone = intervalTargetText(targets.zone) {
            ATHLTHLocalization.isNorwegian ? $0.replacingOccurrences(of: "Z", with: "S") : $0
        }
        let incline = intervalTargetText(targets.incline) {
            $0.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + " %"
        }
        let duration = flowAnnotation == nil ? value : (value.components(separatedBy: " × ").last ?? value)
        let detail = [duration, incline].compactMap { $0 }.joined(separator: " · ")
        let otherTarget = intervalTargetText(targets.pace) {
            intervalPaceText($0, treadmill: targets.treadmill)
        } ?? intervalTargetText(targets.rpe) { "RPE \($0)" }
        let legacyActivity = label == "1"
            ? (targets.treadmill
                ? ATHLTHCardioChoice.treadmill.title(walking: symbol == "figure.walk")
                : ATHLTHCardioChoice.ordinary.title(walking: symbol == "figure.walk"))
            : intervalTargetText(targets.activeRecoveryActivity) {
                if targets.treadmill { return ATHLTHCardioChoice.treadmill.title(walking: $0 == .walking) }
                return $0 == .walking
                    ? ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")
                    : ATHLTHLocalization.choose(english: "Easy jog", norwegian: "Rolig jogg")
            }

        let activity: String? = showsLibraryExercises
            ? (label == "1" ? nil : (exercise?.title ?? (targets.activeRecoveryActivity.isSet
                ? ATHLTHLocalization.choose(english: "Varied", norwegian: "Varierer") : nil)))
            : legacyActivity

        return Button(action: action) {
            HStack(spacing: 6) {
                if showsPosition {
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(workoutGoldInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .background(groupGoldIcon, in: Capsule())
                }
                if showsLibraryExercises, let reference {
                    ATHLTHIntervalLibraryArtwork(block: reference, symbol: symbol)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(workoutGoldInk)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                // On narrow screens or large Dynamic Type, the chips move
                // below the name rather than clipping or hiding a target.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        intervalRowName(title, detail: detail)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        intervalRowTargets(zone: zone, other: otherTarget, activity: activity)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        intervalRowName(title, detail: detail)
                        intervalRowTargets(zone: zone, other: otherTarget, activity: activity)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "ellipsis")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ink)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(minHeight: 52)
            .background(paper, in: RoundedRectangle(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(workoutGold.opacity(advancedColors ? 0.45 : 0.22), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-interval-compact-A" + label)
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Edit shared interval targets", norwegian: "Rediger felles intervallmål"
        ))
    }

    private func intervalRowName(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ink)
            Text(detail)
                .font(.caption)
                .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func intervalRowTargets(zone: String?, other: String?, activity: String?) -> some View {
        HStack(spacing: 4) {
            if let zone {
                Text(zone)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(workoutGoldInk)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background(groupGoldIcon, in: Capsule())
            }
            ForEach([other, activity].compactMap { $0 }, id: \.self) { value in
                Text(value)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold.opacity(0.55) : ATHLTHPlanDesign.warmSurface), in: Capsule())
            }
        }
    }

}


/// Library image uses the existing bounded reference and thumbnail caches.
private struct ATHLTHIntervalLibraryArtwork: View {
    @EnvironmentObject private var library: ExerciseLibraryStore
    let block: WorkoutTemplateBlock
    let symbol: String

    var body: some View {
        if let entry = library.entryForWorkoutArtwork(block) {
            ExerciseArtwork(entry: entry, size: 36).equatable()
        } else {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(ATHLTHTheme.planGoldInk)
                .frame(width: 36, height: 36)
        }
    }
}
