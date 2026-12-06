import SwiftUI

/// The workout-level environment is the only authority for running steps.
/// This preserves per-step speed, duration and existing treadmill inclines,
/// while keeping indoor/outdoor mode consistent across the entire workout.
enum ATHLTHWorkoutRunEnvironmentSync {
    static func applying(
        _ environment: RunEnvironment,
        to block: WorkoutTemplateBlock
    ) -> WorkoutTemplateBlock {
        guard block.kind == .run else { return block }
        var updated = block
        updated.isIndoor = environment != .outdoor
        updated.treadmillInclinePercent = environment == .treadmill
            ? (block.treadmillInclinePercent ?? 0) : nil
        return updated
    }
}

/// One run/walk activity editor backed by the existing WorkoutTemplateBlock.
/// Reused for planned workouts and saved structured workouts.
struct ATHLTHPlannedRunStepEditor: View {
    @Binding var block: WorkoutTemplateBlock
    var routeDistanceMeters: Double? = nil
    var requiresPlannedWalkingDuration = false
    @Environment(\.locale) private var locale

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    /// Ordinary run and walk steps are chosen separately when added.
    /// Only active recovery can switch between walking and easy jogging.
    static func allowsRecoveryActivitySelection(for block: WorkoutTemplateBlock) -> Bool {
        block.isActiveRecovery
    }

    // Both fields nil means manual completion, not a 1 km target.
    enum EndGoal: Hashable {
        case open, distance, time
    }

    static func endGoal(for block: WorkoutTemplateBlock) -> EndGoal {
        if block.durationSeconds != nil { return .time }
        if block.distanceMeters != nil { return .distance }
        return .open
    }

    static func applying(_ goal: EndGoal, to block: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        guard block.routeID == nil else { return block }
        var updated = block
        switch goal {
        case .open:
            updated.durationSeconds = nil
            updated.distanceMeters = nil
            updated.manuallyAdvance = nil
        case .distance:
            updated.distanceMeters = block.distanceMeters ?? 1_000
            updated.durationSeconds = nil
        case .time:
            updated.durationSeconds = block.durationSeconds ?? 600
            updated.distanceMeters = nil
        }
        return updated
    }

    static func requiresWalkingDuration(_ block: WorkoutTemplateBlock) -> Bool {
        guard block.kind == .run, block.cardioActivity == .walking,
              !block.isRestOrActiveRecovery else { return false }
        let time = block.durationSeconds ?? 0
        let distance = block.distanceMeters ?? 0
        return !(time.isFinite && time > 0) && !(distance.isFinite && distance > 0)
    }

    static func plannedFreeWalking(_ block: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        guard requiresWalkingDuration(block) else { return block }
        var updated = block
        updated.durationSeconds = 600
        updated.distanceMeters = nil
        updated.manuallyAdvance = nil
        return updated
    }

    private var needsWalkingTarget: Bool {
        requiresPlannedWalkingDuration && block.cardioActivity == .walking &&
            !block.isRestOrActiveRecovery
    }

    private var endGoal: Binding<EndGoal> {
        Binding(
            get: { Self.endGoal(for: block) },
            set: { goal in
                guard routeDistanceMeters == nil, !(needsWalkingTarget && goal == .open) else { return }
                block = Self.applying(goal, to: block)
            }
        )
    }

    static func readOnlyRouteDistance(_ meters: Double) -> String {
        guard meters.isFinite, meters > 0 else { return "–" }
        if meters >= 1_000 {
            return (meters / 1_000).formatted(
                .number.precision(.fractionLength(0...2))
            ) + " km"
        }
        return meters.formatted(
            .number.precision(.fractionLength(0))
        ) + " m"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            // Same step editor and WorkoutTemplateBlock as the simple plan
            // engine. One readable editable title, not the old duplicated
            // heading followed by an ellipsized second title field.
            VStack(alignment: .leading, spacing: 9) {
                TextField(
                    tr("Step name", "Navn på deløkt"),
                    text: $block.title,
                    axis: .vertical
                )
                .font(.title2.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1...4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("athlth-run-step-name")

                if let notes = block.notes?.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ), !notes.isEmpty {
                    Text(notes)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("athlth-run-step-description")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if Self.allowsRecoveryActivitySelection(for: block) {
                Picker(tr("Recovery activity", "Aktivitet i pausen"), selection: Binding(
                    get: { block.cardioActivity == .walking },
                    set: { block.cardioActivity = $0 ? .walking : .running }
                )) {
                    Text(tr("Easy jog", "Rolig jogg")).tag(false)
                    Text(tr("Walk", "Gå")).tag(true)
                }
                .pickerStyle(.menu)
                .tint(ATHLTHTrainDesign.bronze)
                .frame(minHeight: 44)
            }

            VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 9) {
                Text(tr("PLANNED TARGETS", "PLANLAGTE MÅL"))
                    .font(.caption.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .accessibilityAddTraits(.isHeader)
                Label(tr("End goal", "Sluttmål"), systemImage: "flag.checkered")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if let routeDistanceMeters {
                    HStack(spacing: 12) {
                        Text(tr("Distance", "Distanse"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(Self.readOnlyRouteDistance(routeDistanceMeters))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(tr("Route distance", "Rutedistanse") +
                                ": " + Self.readOnlyRouteDistance(routeDistanceMeters))
                    }
                    .frame(minHeight: 44)
                } else {
                    Picker(tr("End goal", "Sluttmål"), selection: endGoal) {
                        if !needsWalkingTarget || Self.endGoal(for: block) == .open {
                            Text(needsWalkingTarget ? tr("Choose duration", "Velg varighet") : tr("Open", "Uten sluttmål")).tag(EndGoal.open)
                        }
                        Text(tr("Distance", "Distanse")).tag(EndGoal.distance)
                        Text(tr("Time", "Tid")).tag(EndGoal.time)
                    }
                    .pickerStyle(.menu)
                    .tint(ATHLTHTrainDesign.bronze)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityIdentifier("athlth-run-step-end-goal")

                    switch Self.endGoal(for: block) {
                    case .open:
                        Text(tr(
                            needsWalkingTarget ? "Choose a duration or distance before saving." : "Continue until you choose Next or finish the workout.",
                            needsWalkingTarget ? "Velg varighet eller distanse før du lagrer." : "Fortsett så lenge du vil. Velg Neste eller avslutt økten selv."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    case .time:
                        ATHLTHPlannedDurationEditor(durationSeconds: $block.durationSeconds, minutesOnly: needsWalkingTarget && block.groupID == nil)
                    case .distance:
                        Stepper(
                            value: Binding(
                                get: { block.distanceMeters ?? 1_000 },
                                set: { block.distanceMeters = $0 }
                            ),
                            in: 1...100_000, step: 100
                        ) {
                            HStack {
                                TextField(tr("Distance", "Distanse"), value: Binding(
                                    get: { (block.distanceMeters ?? 1_000) / 1_000 },
                                    set: { value in
                                        guard value.isFinite else { return }
                                        block.distanceMeters = min(max(value * 1_000, 1), 100_000)
                                    }
                                ), format: .number.precision(.fractionLength(0...3)).locale(locale))
                                .keyboardType(.decimalPad)
                                .font(.headline.monospacedDigit())
                                .accessibilityLabel(tr("Distance in kilometres", "Distanse i kilometer"))
                                Text("km").foregroundStyle(.secondary)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
            }

            Divider()

            // Indoor/outdoor/treadmill is selected once for the whole
            // workout in Workout Details. This step edits only its own pace
            // and, when the workout is on a treadmill, the incline.
            VStack(alignment: .leading, spacing: 11) {
                if block.treadmillInclinePercent != nil {
                    ATHLTHPlannedTreadmillTargetsView(block: $block)
                } else {
                    ATHLTHPlannedPaceTargetView(
                        targetPaceSecondsPerKilometer: $block.targetPaceSecondsPerKilometer,
                        prefersSpeed: block.isIndoor == true || block.cardioActivity == .walking,
                        defaultPace: block.cardioActivity == .walking ? 720 : 330,
                        treadmillDisplay: false,
                        targetPaceMaxSecondsPerKilometer: $block.targetPaceMaxSecondsPerKilometer
                    )
                }
            }
            Divider()
            ATHLTHPlannedIntensityEditor(block: $block, embedded: true)
            if Self.endGoal(for: block) != .open || routeDistanceMeters != nil {
                Divider()
                Picker(tr("Next step", "Neste deløkt"), selection: Binding(
                    get: { block.manuallyAdvance == true },
                    set: { block.manuallyAdvance = $0 ? true : nil }
                )) {
                    Text(tr("Automatic", "Automatisk")).tag(false)
                    Text(tr("Manual", "Manuell")).tag(true)
                }
                .pickerStyle(.menu)
                .tint(ATHLTHTrainDesign.bronze)
                .frame(minHeight: 44)
            }
            }
            .padding(14)
            .background(ATHLTHPlanDesign.selectedSurface.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
            }
        }
    }
}
