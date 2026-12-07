import SwiftUI

/// Small, non-interactive repeat connector, sized by its two adjacent rows.
private struct ATHLTHIntervalPairConnector: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.minX + 2
        let right = rect.maxX - 1
        let top = rect.minY + 3
        let bottom = max(top + 6, rect.maxY - 3)
        var path = Path()
        path.move(to: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: x + 3, y: top))
        path.addQuadCurve(to: CGPoint(x: x, y: top + 4),
                          control: CGPoint(x: x, y: top))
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("settings.measurement") private var measurementRaw = "metric"

    let compact: ATHLTHStudioPhaseRenderRows.CompactInterval
    let onEffort: () -> Void
    let onRecovery: () -> Void

    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink }
    private var paper: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.paper : ATHLTHPlanDesign.surface }
    private var workoutGoldInk: Color { ATHLTHTheme.planGoldInk }
    private var groupGoldIcon: Color { ATHLTHTheme.planPaleGold }

    var body: some View {
        HStack(spacing: 5) {
            if compact.hasRecovery {
                ATHLTHIntervalPairConnector()
                    .stroke(ink.opacity(0.65), style: StrokeStyle(
                        lineWidth: 1.25, lineCap: .round, lineJoin: .round
                    ))
                    .frame(width: 15)
                    .padding(.vertical, 24)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            VStack(spacing: 5) {
                intervalCompactRow(
                    title: compact.effortTitle,
                    symbol: compact.effortTitle == ATHLTHLocalization.choose(
                        english: "Walking interval", norwegian: "Gåintervall"
                    ) ? "figure.walk" : "figure.run",
                    value: compact.effort, label: "1", targets: compact.effortTargets
                ) { onEffort() }
                if compact.hasRecovery {
                    intervalCompactRow(
                        title: compact.recoveryTitle,
                        symbol: compact.recoveryTargets.activeRecoveryActivity.isSet
                            ? "figure.walk" : "pause.fill",
                        value: compact.recovery, label: "2", targets: compact.recoveryTargets
                    ) { onRecovery() }
                }
            }
        }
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
        action: @escaping () -> Void
    ) -> some View {
        let zone = intervalTargetText(targets.zone) {
            ATHLTHLocalization.isNorwegian ? $0.replacingOccurrences(of: "Z", with: "S") : $0
        }
        let incline = intervalTargetText(targets.incline) {
            $0.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + " %"
        }
        let detail = [value, incline].compactMap { $0 }.joined(separator: " · ")
        let otherTarget = intervalTargetText(targets.pace) {
            intervalPaceText($0, treadmill: targets.treadmill)
        } ?? intervalTargetText(targets.rpe) { "RPE \($0)" }
        let activity = label == "1"
            ? (symbol == "figure.walk"
                ? ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")
                : ATHLTHLocalization.choose(english: "Running", norwegian: "Løping"))
            : intervalTargetText(targets.activeRecoveryActivity) {
                $0 == .walking
                    ? ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")
                    : ATHLTHLocalization.choose(english: "Easy jog", norwegian: "Rolig jogg")
            }

        return Button(action: action) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(workoutGoldInk)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background(label == "2" ? ATHLTHTheme.surfaceStone : groupGoldIcon, in: Capsule())
                    .accessibilityHidden(true)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(workoutGoldInk)
                    .frame(width: 20)
                    .accessibilityHidden(true)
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
            .background(label == "2" ? ATHLTHTheme.cardWarm : paper, in: RoundedRectangle(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(ATHLTHTheme.neutralCardOutline, lineWidth: 0.75)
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
                .monospacedDigit()
                .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func intervalRowTargets(zone: String?, other: String?, activity: String?) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        return layout {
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
