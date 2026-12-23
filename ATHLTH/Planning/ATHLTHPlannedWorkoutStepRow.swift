import SwiftUI

/// A workout step with a separate reorder grip and a clean full-swipe delete.
/// There is no persistent red delete tray or always-visible delete control.
/// A normal tap edits; the more menu remains accessible. Swiping never reorders.
struct ATHLTHPlannedWorkoutStepRow: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Environment(\.locale) private var locale
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @AppStorage("settings.measurement") private var measurementRaw = "metric"
    let block: WorkoutTemplateBlock
    let position: Int
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onMoveBy: (Int) -> Void
    let onMoveToPhase: (WorkoutPhaseKind) -> Void
    let onReorderMove: (CGPoint) -> Void
    let onReorderEnd: () -> Void
    // A compact set/recovery is edited through its owning exercise, not
    // dragged or deleted as an independent persisted workout block.
    var allowsStructuralEditing = true
    var titleOverride: String? = nil
    var targetSummaryOverride: String? = nil
    var onDuplicate: (() -> Void)? = nil
    var stepAccessibilityID: String? = nil
    var showsExerciseArtwork = true
    var setsExpanded = false
    var onToggleSets: (() -> Void)? = nil
    var onQuickEdit: (() -> Void)? = nil
    var onReplace: (() -> Void)? = nil
    var onInfo: (() -> Void)? = nil
    var onReorderCancel: (() -> Void)? = nil
    // Visual only: position is still used for ordering by the host.
    var showsPosition = true
    var usesHostReorderGesture = false
    var onHostGripFrame: ((CGRect) -> Void)? = nil
    @GestureState private var reorderGestureActive = false


    /// Require a deliberate leftward gesture across most of the row,
    /// rather than exposing a red destructive button on a small swipe.
    static func shouldDeleteSwipe(
        horizontal: CGFloat,
        vertical: CGFloat,
        rowWidth: CGFloat
    ) -> Bool {
        guard horizontal < 0, abs(horizontal) > abs(vertical) * 1.35 else {
            return false
        }
        let threshold = max(150, min(270, rowWidth * 0.62))
        return abs(horizontal) >= threshold
    }
    private var isPause: Bool { block.isRestOrActiveRecovery }
    // Recovery is visually secondary, but keeps a 44-point hit target.
    private var rowHeight: CGFloat { isPause ? 44 : ATHLTHWorkoutCompactRowMetrics.height }
    private var isActivePause: Bool { block.isActiveRecovery }
    private var displayedStepTitle: String {
        if let titleOverride { return titleOverride }
        if isActivePause {
            return ATHLTHLocalization.choose(
                english: "Active recovery", norwegian: "Aktiv pause"
            )
        }
        if isPause {
            return ATHLTHLocalization.choose(
                english: "Rest", norwegian: "Pause"
            )
        }
        return ATHLTHWorkoutNameSuggestion.displayStepTitle(
            ATHLTHZonedLocalization.normalizeLegacyAllOutStep(block)
        )
    }

    private var durationSummary: String {
        if let targetSummaryOverride { return targetSummaryOverride }
        if block.kind == .exercise, (block.durationSeconds ?? 0) <= 0,
           let repetitions = block.repetitions {
            let repetitionsText = "\(repetitions) reps"
            if let weight = block.targetWeightKilograms {
                return repetitionsText + " · " + weight.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + " kg"
            }
            return repetitionsText
        }
        if let seconds = block.durationSeconds, seconds > 0 {
            let value = Int(seconds.rounded())
            let minutes = value / 60
            let remainder = value % 60
            if minutes == 0 {
                return "\(remainder) " + ATHLTHLocalization.choose(
                    english: "sec", norwegian: "sek"
                )
            }
            if remainder == 0 { return "\(minutes) min" }
            return "\(minutes):" + String(format: "%02d", remainder)
        }
        if let meters = block.distanceMeters, meters > 0 {
            if meters >= 1_000 {
                return (meters / 1_000).formatted(
                    .number.precision(.fractionLength(0...2)).locale(locale)
                ) + " km"
            }
            return "\(Int(meters.rounded())) m"
        }
        if block.kind == .run && !isPause {
            return ATHLTHLocalization.choose(english: "Open", norwegian: "Uten sluttmål")
        }
        if block.kind == .run || block.kind == .rest {
            // Open-ended tests and return-to-start recoveries deliberately
            // lack a time/distance target; they require an explicit Next.
            return ATHLTHLocalization.choose(
                english: "Manual", norwegian: "Manuell"
            )
        }
        return "–"
    }

    private var inclineSummary: String? {
        guard let incline = block.treadmillInclinePercent,
              incline.isFinite, incline >= 0 else { return nil }
        return incline.formatted(
            .number.precision(.fractionLength(0...1)).locale(locale)
        ) + " %"
    }

    private var paceSummary: String? {
        guard block.kind == .run,
              let secondsPerKm = block.targetPaceSecondsPerKilometer,
              secondsPerKm.isFinite, secondsPerKm > 0 else { return nil }
        let measurement = MeasurementPreference(rawValue: measurementRaw) ?? .metric
        let displayPace = ATHLTHPlannedTreadmillTargets.displayPace(
            secondsPerKm, measurement: measurement
        )
        let rounded = Int(displayPace.rounded())
        let paceText = String(format: "%d:%02d", rounded / 60, rounded % 60)
        if block.treadmillInclinePercent != nil {
            let speed = ATHLTHPlannedTreadmillTargets.displaySpeed(
                ATHLTHPlannedTreadmillTargets.speed(forPace: secondsPerKm),
                measurement: measurement
            )
            if let slow = block.targetPaceMaxSecondsPerKilometer,
               slow.isFinite, slow > secondsPerKm {
                let lowerSpeed = ATHLTHPlannedTreadmillTargets.displaySpeed(
                    ATHLTHPlannedTreadmillTargets.speed(forPace: slow),
                    measurement: measurement
                )
                return lowerSpeed.formatted(.number.precision(.fractionLength(1)).locale(locale))
                    + "–" + speed.formatted(.number.precision(.fractionLength(1)).locale(locale))
                    + " " + measurement.runningSpeedUnit
            }
            return speed.formatted(
                .number.precision(.fractionLength(1)).locale(locale)
            ) + " " + measurement.runningSpeedUnit +
                " · " + paceText + " " + measurement.runningPaceUnit
        }
        if let slow = block.targetPaceMaxSecondsPerKilometer, slow.isFinite, slow > secondsPerKm {
            let end = Int(ATHLTHPlannedTreadmillTargets.displayPace(slow, measurement: measurement).rounded())
            return paceText + "–" + String(format: "%d:%02d", end / 60, end % 60) + " " + measurement.runningPaceUnit
        }
        return paceText + " " + measurement.runningPaceUnit
    }

    private var zoneSummary: String {
        if let label = ATHLTHWorkoutStepTargetSummary.zoneLabel(for: block) {
            return ATHLTHLocalization.isNorwegian
                ? label.replacingOccurrences(of: "Z", with: "S")
                : label
        }
        return isActivePause
            ? ATHLTHLocalization.choose(english: "Active", norwegian: "Aktiv")
            : isPause ? ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause")
                : "–"
    }

    // A local, long-press-driven gesture avoids iOS system drag-and-drop's
    // green plus badge and keeps the whole card attached to the finger.
    private var reorderGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.28)
            .sequenced(before: DragGesture(
                minimumDistance: 0,
                coordinateSpace: .named("athlthWorkoutStudio")
            ))
            .updating($reorderGestureActive) { gesture, active, _ in
                if case .second(true, _) = gesture { active = true }
            }
            .onChanged { gesture in
                if case .second(true, let drag?) = gesture {
                    onReorderMove(drag.location)
                }
            }
            .onEnded { gesture in
                if case .second(true, let drag?) = gesture {
                    onReorderMove(drag.location)
                    onReorderEnd()
                } else {
                    onReorderCancel?()
                }
            }
    }

    private var stepSymbol: String {
        if isActivePause { return "figure.walk" }
        if isPause { return "pause.fill" }
        if block.kind == .run && block.treadmillInclinePercent != nil {
            return "figure.run.treadmill"
        }
        return block.cardioActivity == .walking ? "figure.walk" : block.kind.systemImage
    }

    @ViewBuilder
    private var stepArtwork: some View {
        if showsExerciseArtwork && !isPause {
            ATHLTHWorkoutMovementArtwork(entry: exerciseLibrary.entryForWorkoutArtwork(block),
                symbol: stepSymbol, size: ATHLTHWorkoutCompactRowMetrics.artworkSize)
        } else {
            Image(systemName: stepSymbol)
                .font(.system(size: isPause ? 13 : 17))
                .foregroundStyle(isPause ? .secondary : (advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                .frame(width: 23)
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if allowsStructuralEditing {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink).opacity(0.31))
                .frame(width: 21, height: rowHeight)
                .contentShape(Rectangle())
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named("athlthWorkoutStudio"))
                } action: { _, frame in
                    onHostGripFrame?(frame)
                }
                .gesture(reorderGesture, including: usesHostReorderGesture ? .none : .all)
                .onChange(of: reorderGestureActive) { wasActive, isActive in
                    // GestureState resets even when SwiftUI cancels the drag
                    // without invoking onEnded (scroll, interruption, etc.).
                    if wasActive && !isActive { onReorderCancel?() }
                }
                .onDisappear { onReorderCancel?() }
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Drag to reorder step", norwegian: "Dra for å flytte deløkten"
                ))
                .accessibilityAction(named: Text(ATHLTHLocalization.choose(
                    english: "Move up", norwegian: "Flytt opp"
                ))) {
                    if canMoveUp { onMoveBy(-1) }
                }
                .accessibilityAction(named: Text(ATHLTHLocalization.choose(
                    english: "Move down", norwegian: "Flytt ned"
                ))) {
                    if canMoveDown { onMoveBy(1) }
                }
            } else {
                Color.clear.frame(width: 21, height: rowHeight)
                    .accessibilityHidden(true)
            }

            HStack(spacing: 0) {
                    if let onQuickEdit {
                        HStack(spacing: 8) {
                            Button(action: onEdit) {
                                HStack(spacing: 8) {
                                    if showsPosition {
                                        Text("\(position)").font(.caption.weight(.semibold))
                                            .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze)
                                            .frame(width: 21)
                                    }
                                    stepArtwork
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if block.kind == .run {
                                VStack(alignment: .leading, spacing: 3) {
                                    Button(action: onEdit) {
                                        Text(displayedStepTitle).font(.subheadline.weight(.semibold))
                                            .foregroundStyle(ATHLTHPlanDesign.ink)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                        .accessibilityIdentifier(stepAccessibilityID ?? "athlth-workout-step-\(block.editorDragID.uuidString)")
                                    Button(action: onQuickEdit) {
                                        Text(([durationSummary] + [paceSummary, inclineSummary].compactMap { $0 } +
                                            (zoneSummary == "–" ? [] : [zoneSummary]) +
                                            (block.manuallyAdvance == true ? [ATHLTHLocalization.choose(english: "Manual", norwegian: "Manuell")] : []))
                                            .joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Quick adjust: ", norwegian: "Hurtigjustering: ") + durationSummary)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Button(action: onEdit) {
                                    Text(displayedStepTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink)
                                        .lineLimit(1).minimumScaleFactor(0.85)
                                        .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .accessibilityIdentifier(stepAccessibilityID ?? "athlth-workout-step-\(block.editorDragID.uuidString)")
                                Button(action: onQuickEdit) {
                                    HStack(spacing: 8) {
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(durationSummary).font(.caption.weight(.medium))
                                                .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink)
                                            if let paceSummary {
                                                Text([paceSummary, inclineSummary].compactMap { $0 }.joined(separator: " · "))
                                                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                                            } else if let inclineSummary {
                                                Text(inclineSummary).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                                            }
                                        }.lineLimit(1).minimumScaleFactor(0.8)
                                        if zoneSummary != "–" {
                                            Text(zoneSummary).font(.caption.weight(.semibold))
                                                .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze)
                                                .frame(minWidth: 26)
                                        }
                                    }.frame(minHeight: 44).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Quick adjust: ", norwegian: "Hurtigjustering: ") + durationSummary)
                            }
                        }.padding(.leading, 9).padding(.trailing, 4)
                            .frame(maxWidth: .infinity, minHeight: rowHeight)
                    } else {
                    Button(action: onEdit) {
                        HStack(spacing: 8) {
                            if showsPosition {
                                Text("\(position)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(
                                        isPause ? .secondary : (advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze)
                                    )
                                    .frame(width: 21)
                            }
                            stepArtwork
                            if block.kind == .run && !isPause {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(displayedStepTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(ATHLTHPlanDesign.ink)
                                    Text(([durationSummary] + [paceSummary, inclineSummary].compactMap { $0 } +
                                        (zoneSummary == "–" ? [] : [zoneSummary]) +
                                        (block.manuallyAdvance == true ? [ATHLTHLocalization.choose(english: "Manual", norwegian: "Manuell")] : []))
                                        .joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                            Text(displayedStepTitle)
                                .font(isPause
                                      ? .caption.weight(.medium)
                                      : .subheadline.weight(.semibold))
                                .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 0)
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(durationSummary)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                                if let paceSummary {
                                    Text(
                                        [paceSummary, inclineSummary]
                                            .compactMap { $0 }.joined(separator: " · ")
                                    )
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                } else if let inclineSummary {
                                    Text(inclineSummary)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            if zoneSummary != "–" {
                                Text(zoneSummary)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze))
                                    .frame(minWidth: 26)
                            }
                            }
                        }
                        .padding(.leading, 9)
                        .padding(.trailing, 4)
                        .frame(maxWidth: .infinity, minHeight: rowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(stepAccessibilityID ?? "athlth-workout-step-\(block.editorDragID.uuidString)")
                    .accessibilityHint(ATHLTHLocalization.choose(
                        english: allowsStructuralEditing ? "Edit step details or use options to delete." : "Edit step details.",
                        norwegian: allowsStructuralEditing ? "Rediger deløkten, eller bruk menyen for å slette." : "Rediger deløkten."
                    ))

                    }

                    if let onToggleSets {
                        Button(action: onToggleSets) {
                            Image(systemName: setsExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink)
                                .frame(width: 30, height: rowHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: setsExpanded ? "Hide sets" : "Show sets",
                            norwegian: setsExpanded ? "Skjul sett" : "Vis sett"
                        ))
                    }

                    Menu {
                        Button(action: onEdit) {
                            Label(ATHLTHLocalization.choose(
                                english: "Edit step", norwegian: "Rediger deløkt"
                            ), systemImage: "pencil")
                        }
                        if let onQuickEdit { Button(action: onQuickEdit) { Label("Hurtigjustering", systemImage: "slider.horizontal.3") } }
                        if let onReplace { Button(action: onReplace) { Label("Bytt øvelse", systemImage: "arrow.left.arrow.right") } }
                        if let onInfo { Button(action: onInfo) { Label("Om øvelsen", systemImage: "info.circle") } }
                        if let exerciseID = block.exerciseID, !isPause {
                            LibraryFavoriteButton(kind: .exercise, itemID: exerciseID.uuidString, title: displayedStepTitle, subtitle: "", icon: stepSymbol)
                        }
                        if allowsStructuralEditing {
                        if canMoveUp {
                            Button { onMoveBy(-1) } label: {
                                Label(ATHLTHLocalization.choose(english: "Move up", norwegian: "Flytt opp"), systemImage: "arrow.up")
                            }
                        }
                        if canMoveDown {
                            Button { onMoveBy(1) } label: {
                                Label(ATHLTHLocalization.choose(english: "Move down", norwegian: "Flytt ned"), systemImage: "arrow.down")
                            }
                        }
                        if let onDuplicate {
                            Button(action: onDuplicate) {
                                Label(ATHLTHLocalization.choose(english: "Duplicate step", norwegian: "Kopier deløkt"), systemImage: "plus.square.on.square")
                            }
                        }
                        Menu {
                            ForEach(WorkoutPhaseKind.allCases.filter { $0 != .recovery }) { phase in
                                Button {
                                    onMoveToPhase(phase)
                                } label: {
                                    Label(phase.title, systemImage: phase.symbol)
                                }
                            }
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Move to workout section",
                                norwegian: "Flytt til øktdel"
                            ), systemImage: "arrow.up.arrow.down")
                        }
                        Divider()
                        Button(role: .destructive, action: onDelete) {
                            Label(ATHLTHLocalization.choose(
                                english: "Delete step", norwegian: "Slett deløkt"
                            ), systemImage: "trash")
                        }
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Step options", norwegian: "Alternativer for deløkt"
                        ), systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                        .frame(width: 44, height: rowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .background(
                    isPause ? (advancedColors ? ATHLTHAdvancedWorkoutPalette.neutralSurface : ATHLTHPlanDesign.warmSurface).opacity(0.56)
                        : (advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas),
                    in: RoundedRectangle(cornerRadius: isPause ? 11 : 15)
                )
                .contentShape(Rectangle())
                // Deletion remains in the options menu; vertical scrolling
                // must not compete with a row-wide pan recognizer.
            }
            .frame(maxWidth: .infinity, minHeight: rowHeight)
            .clipped()
        }
    }


// Shared single-image movement identity for the workout editor, competition
// setup, review and result cards. No exercise details or history loaded here.
struct ATHLTHWorkoutMovementArtwork: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    let entry: ExerciseLibraryEntry?
    let symbol: String
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let entry, entry.imageStartURL != nil || entry.exercise.imageURL != nil ||
                entry.sourceIdentifier?.hasPrefix("athlth-core-") == true {
                ExerciseArtwork(entry: entry, size: size).equatable()
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHPlanDesign.accentInk)
                    .frame(width: size, height: size)
                    .background(advancedColors ? ATHLTHAdvancedWorkoutPalette.neutralSurface : ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Compact read-only counterpart of the editable workout step. Result
/// controls are supplied by the host; this component never changes scoring.
struct ATHLTHWorkoutMovementHeader: View {
    let title: String
    var detail: String = ""
    var entry: ExerciseLibraryEntry? = nil
    let symbol: String
    var status: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ATHLTHWorkoutMovementArtwork(entry: entry, symbol: symbol, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !detail.isEmpty {
                    Text(detail).font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let status, !status.isEmpty {
                Text(status).font(.caption2.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 52)
    }
}

extension View {
    func athlthWorkoutMovementSurface() -> some View {
        background(ATHLTHPlanDesign.canvas, in: RoundedRectangle(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.65), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
    }
}

/// Shared baseline dimensions for overview and detailed movement rows.
enum ATHLTHWorkoutCompactRowMetrics {
    static let height: CGFloat = 58
    static let artworkSize: CGFloat = 40
}
