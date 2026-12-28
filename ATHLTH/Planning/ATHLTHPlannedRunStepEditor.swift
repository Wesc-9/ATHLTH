import SwiftUI

/// Explicit shared-workout environment conversion, used when a whole workout
/// must record in one environment. Ordinary editor steps retain their own choice.
enum ATHLTHWorkoutRunEnvironmentSync {
    static func applying(
        _ environment: RunEnvironment,
        to block: WorkoutTemplateBlock
    ) -> WorkoutTemplateBlock {
        guard block.kind == .run else { return block }
        if block.routeID != nil { return ATHLTHPlannedRunStepEditor.applyingIndoor(false, to: block) }
        if ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) { return ATHLTHPlannedRunStepEditor.applyingIndoor(true, to: block) }
        if ATHLTHRunningLibraryExerciseAdapter.isHill(block) { return ATHLTHPlannedRunStepEditor.applyingIndoor(false, to: block) }
        var updated = block
        updated.isIndoor = environment != .outdoor
        updated.treadmillInclinePercent = environment == .treadmill
            ? (block.treadmillInclinePercent ?? 0) : nil
        if updated.isIndoor == true { updated.routeID = nil }
        return updated
    }
}

/// One run/walk activity editor backed by the existing WorkoutTemplateBlock.
/// Reused for planned workouts and saved structured workouts.
struct ATHLTHPlannedRunStepEditor: View {
    @Binding var block: WorkoutTemplateBlock
    var routeDistanceMeters: Double? = nil
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var onEnvironmentChange: ((Bool) -> Void)? = nil
    var showsRecoveryActivityPicker = true
    var environmentLocked = false

    private var isRouteStep: Bool { block.routeID != nil || routeDistanceMeters != nil }
    private var fixedRouteDistance: Double? { routeDistanceMeters ?? block.distanceMeters }
    // The wide iPad inspector supplies its artwork and guidance here so the
    // editable title and environment control appear only once.
    var headerArtwork: AnyView? = nil
    var headerGuidance: AnyView? = nil
    var showsSummaryIdentity = false
    /// The summary card above already edits name, environment and unit.
    var identityInHeader = false
    /// The summary card above owns the environment; no second control here.
    var environmentInHeader = false
    @AppStorage(ATHLTHStepDistanceUnit.storageKey) private var storedDistanceUnit = ""

    private var distanceUnit: ATHLTHStepDistanceUnit { .resolved(storedDistanceUnit) }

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

    private var endGoal: Binding<EndGoal> {
        Binding(
            get: { Self.endGoal(for: block) },
            set: { goal in
                guard !isRouteStep else { return }
                block = Self.applying(goal, to: block)
            }
        )
    }

    static func applyingIndoor(_ indoor: Bool, to block: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        var updated = block
        if block.kind == .run, block.routeID != nil {
            updated.isIndoor = false
            updated.treadmillInclinePercent = nil
            updated.durationSeconds = nil
            return updated
        }
        // Uphill exercises stay outdoors, whatever the rest of the workout does.
        let indoor = (indoor || ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block)) &&
            !ATHLTHRunningLibraryExerciseAdapter.isHill(block)
        updated.isIndoor = indoor
        if indoor {
            updated.routeID = nil
            if ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) {
                updated.treadmillInclinePercent = ATHLTHRunningLibraryExerciseAdapter.supportsIncline(block) ? max(0.5, block.treadmillInclinePercent ?? 0.5) : 0
            }
        } else { updated.treadmillInclinePercent = nil }
        return updated
    }

    static func inheritingIndoor(_ indoor: Bool, to block: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        if block.kind == .run && ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) { return applyingIndoor(true, to: block) }
        guard block.kind == .run, block.isIndoor == nil else { return block }
        return applyingIndoor(indoor, to: block)
    }

    @ViewBuilder private var environmentMenu: some View {
        if isRouteStep || ATHLTHRunningLibraryExerciseAdapter.isHill(block) || (environmentLocked && !ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block)) {
            Label(tr("Outdoor", "Ute"), systemImage: "tree")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
        } else if ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) {
            Image(systemName: "house").font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel(tr("Indoor treadmill", "Tredemølle innendørs"))
        } else {
        Menu {
            ForEach([false, true], id: \.self) { indoor in
                Button {
                    block = Self.applyingIndoor(indoor, to: block)
                    onEnvironmentChange?(indoor)
                } label: {
                    Label(indoor ? tr("Indoor", "Inne") : tr("Outdoor", "Ute"), systemImage: (block.isIndoor == true) == indoor ? "checkmark" : indoor ? "house" : "tree")
                }
            }
        } label: {
            Label(block.isIndoor == true ? tr("Indoor", "Inne") : tr("Outdoor", "Ute"), systemImage: block.isIndoor == true ? "house" : "tree")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
        }.buttonStyle(.plain)
        .accessibilityLabel(tr("Environment", "Miljø"))
        .accessibilityIdentifier("athlth-run-step-environment")
        }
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
                if !identityInHeader {
                HStack(alignment: .center, spacing: 8) {
                if let headerArtwork { headerArtwork }
                if showsSummaryIdentity {
                    Image(systemName: "pencil")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .accessibilityHidden(true)
                }
                TextField(
                    tr("Step name", "Navn på deløkt"),
                    text: $block.title,
                    axis: .vertical
                )
                .font((showsSummaryIdentity ? Font.subheadline : (headerArtwork == nil ? Font.title2 : Font.title3)).weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1...4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(tr("Edit step name", "Rediger navn på deløkt"))
                .accessibilityIdentifier("athlth-run-step-name")
                if !environmentInHeader { environmentMenu }
                }
                }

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

            if let headerGuidance {
                Divider()
                headerGuidance
            }

            if !isRouteStep && showsRecoveryActivityPicker && Self.allowsRecoveryActivitySelection(for: block) {
                ATHLTHIntervalActivityPicker(block: $block, recovery: true,
                                            allowsPassiveRecovery: false,
                                            showsEnvironment: !environmentInHeader)
            }

            VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 9) {
                Text(tr("PLANNED TARGETS", "PLANLAGTE MÅL"))
                    .font(.caption.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .accessibilityAddTraits(.isHeader)
                Label(isRouteStep ? tr("Full route", "Hele ruten") : tr("Step goal", "Delmål"), systemImage: "flag.checkered")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if isRouteStep {
                    HStack(spacing: 12) {
                        Text(tr("Distance", "Distanse"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(Self.readOnlyRouteDistance(fixedRouteDistance ?? 0))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(tr("Route distance", "Rutedistanse") +
                                ": " + Self.readOnlyRouteDistance(fixedRouteDistance ?? 0))
                    }
                    .frame(minHeight: 44)
                } else {
                    Picker(tr("End goal", "Sluttmål"), selection: endGoal) {
                        Text(tr("Free", "Fri")).tag(EndGoal.open)
                        Text(tr("Time", "Tid")).tag(EndGoal.time)
                        Text(tr("Distance", "Distanse")).tag(EndGoal.distance)
                    }
                    .pickerStyle(.segmented)
                    .tint(ATHLTHTrainDesign.bronze)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("athlth-run-step-end-goal")

                    switch Self.endGoal(for: block) {
                    case .open:
                        Text(tr(
                            "Continue until you choose Next or finish the workout.",
                            "Fortsett så lenge du vil. Velg Neste eller avslutt økten selv."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    case .time:
                        ATHLTHPlannedDurationEditor(durationSeconds: $block.durationSeconds)
                    case .distance:
                        Stepper(
                            value: Binding(
                                get: { block.distanceMeters ?? 1_000 },
                                set: { block.distanceMeters = $0 }
                            ),
                            in: 1...100_000, step: distanceUnit.stepMeters
                        ) {
                            HStack {
                                TextField(tr("Distance", "Distanse"), value: Binding(
                                    get: { (block.distanceMeters ?? 1_000) / distanceUnit.metersPerUnit },
                                    set: { value in
                                        guard value.isFinite else { return }
                                        block.distanceMeters = min(max(value * distanceUnit.metersPerUnit, 1), 100_000)
                                    }
                                ), format: .number.precision(.fractionLength(0...3)).locale(locale))
                                .keyboardType(.decimalPad)
                                .font(.headline.monospacedDigit())
                                .accessibilityLabel(tr("Distance", "Distanse") + ", " + distanceUnit.title)
                                ATHLTHStepDistanceUnitMenu { unit in
                                    HStack(spacing: 3) {
                                        Text(unit.symbol)
                                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                                    }
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                                    .frame(minWidth: 44, minHeight: 44)
                                }
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
            }

            Divider()

            ATHLTHPlannedCardioTargetEditor(block: $block)
            if Self.endGoal(for: block) != .open || isRouteStep {
                Divider()
                ATHLTHStepAdvancePicker(block: $block)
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

 
/// Whether a timed or measured step moves on by itself. Shared by run, walk,
/// pauses and other timed steps.
struct ATHLTHStepAdvancePicker: View {
    @Binding var block: WorkoutTemplateBlock
    /// Pauses in strength and mixed workouts wait for a tap unless the
    /// athlete turns automatic on.
    var defaultsToManual = false

    private var advancesAutomatically: Bool {
        if let manual = block.manuallyAdvance { return !manual }
        guard defaultsToManual else { return true }
        return StrengthAdvancedConfiguration.savedDefaults().restCues.autoContinue ?? false
    }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var advanceDetail: String {
        if !advancesAutomatically {
            return tr("You choose when to continue.", "Du bestemmer når du vil gå videre.")
        }
        if block.routeID != nil {
            return tr("Continues when the route distance is reached.", "Går videre når rutens distansemål er nådd.")
        }
        if ATHLTHPlannedRunStepEditor.endGoal(for: block) == .time {
            return tr("Continues when the planned time is up.", "Går videre når planlagt tid er ute.")
        }
        return tr("Continues when the distance goal is reached.", "Går videre når distansemålet er nådd.")
    }

    private func advanceOption(manual: Bool, title: String) -> some View {
        let selected = advancesAutomatically != manual
        return Button {
            // False records that automatic was chosen, not merely left alone.
            block.manuallyAdvance = manual ? true : (defaultsToManual ? false : nil)
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .medium))
                    .fixedSize(horizontal: false, vertical: true)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(selected ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                selected ? ATHLTHTrainDesign.bronze.opacity(0.12) : Color.clear,
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(ATHLTHTrainDesign.bronze.opacity(0.55), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(manual ? "athlth-run-step-advance-manual" : "athlth-run-step-advance-automatic")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Next step", "Neste deløkt"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 4))
                : AnyLayout(HStackLayout(spacing: 4))
            layout {
                advanceOption(manual: false, title: tr("Automatic", "Automatisk"))
                advanceOption(manual: true, title: tr("Manual", "Manuell"))
            }
            .padding(3)
            .background(ATHLTHPlanDesign.outline.opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 15))
            Text(advanceDetail)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One intensity target for a run or an active recovery. Duration/distance
/// and incline remain independent of the selected intensity target.
struct ATHLTHPlannedCardioTargetEditor: View {
    @Binding var block: WorkoutTemplateBlock
    private enum Target: Hashable { case none, pace, zone }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
    private var target: Binding<Target> {
        Binding(get: {
            if block.targetPaceSecondsPerKilometer != nil { return .pace }
            if block.targetHeartRateZone != nil || block.sourceIntensityZoneLabel != nil ||
                block.targetHeartRatePercentMin != nil || block.targetHeartRatePercentMax != nil { return .zone }
            return .none
        }, set: { selected in
            var updated = block
            updated.targetEffortRPE = nil
            if selected != .pace {
                updated.targetPaceSecondsPerKilometer = nil
                updated.targetPaceMaxSecondsPerKilometer = nil
            } else {
                updated.targetPaceSecondsPerKilometer = updated.targetPaceSecondsPerKilometer ??
                    (updated.cardioActivity == .walking ? 720 : 360)
            }
            if selected != .zone {
                updated.targetHeartRateZone = nil
                updated.targetHeartRatePercentMin = nil
                updated.targetHeartRatePercentMax = nil
                updated.sourceIntensityZoneLabel = nil
            } else if updated.targetHeartRateZone == nil && updated.sourceIntensityZoneLabel == nil {
                updated.targetHeartRateZone = 2
            }
            block = updated
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(tr("Intensity target", "Intensitetsmål"))
                .font(.subheadline.weight(.semibold))
            Picker(tr("Intensity target", "Intensitetsmål"), selection: target) {
                Text(tr("None", "Ingen")).tag(Target.none)
                Text(tr("Pace / speed", "Måltempo")).tag(Target.pace)
                Text(tr("Heart rate zone", "Pulssone")).tag(Target.zone)
            }
            .pickerStyle(.segmented)
            switch target.wrappedValue {
            case .none: EmptyView()
            case .pace:
                ATHLTHPlannedPaceTargetView(
                    targetPaceSecondsPerKilometer: $block.targetPaceSecondsPerKilometer,
                    prefersSpeed: block.isIndoor == true || block.cardioActivity == .walking,
                    defaultPace: block.cardioActivity == .walking ? 720 : 360,
                    treadmillDisplay: false,
                    targetPaceMaxSecondsPerKilometer: $block.targetPaceMaxSecondsPerKilometer
                )
            case .zone:
                ATHLTHPlannedIntensityEditor(block: $block, embedded: true)
            }
            if ATHLTHRunningLibraryExerciseAdapter.supportsIncline(block) {
                Stepper(value: Binding(
                    get: { block.treadmillInclinePercent ?? 0.5 },
                    set: { block.treadmillInclinePercent = min(max($0, 0.5), 20) }
                ), in: 0.5...20, step: 0.5) {
                    LabeledContent(tr("Incline", "Stigning"),
                        value: (block.treadmillInclinePercent ?? 0.5).formatted(.number.precision(.fractionLength(1))) + " %")
                }
            }
            if ATHLTHRunningLibraryExerciseAdapter.isStairs(block) {
                Stepper(value: Binding(
                    get: { ATHLTHRunningLibraryExerciseAdapter.stairSteps(block) ?? 0 },
                    set: { ATHLTHRunningLibraryExerciseAdapter.settingStairSteps($0, on: &block) }
                ), in: 0...5_000, step: 10) {
                    LabeledContent(tr("Stair steps", "Trappetrinn"),
                        value: ATHLTHRunningLibraryExerciseAdapter.stairText(block) ?? tr("Not set", "Ikke satt"))
                }
            }
            if ATHLTHRunningLibraryExerciseAdapter.isHill(block) {
                Stepper(value: Binding(
                    get: { block.targetGradientPercent ?? 5 },
                    set: { block.targetGradientPercent = min(max($0, 1), 30) }
                ), in: 1...30, step: 1) {
                    LabeledContent(tr("Incline", "Stigning"),
                        value: (block.targetGradientPercent ?? 5).formatted(.number.precision(.fractionLength(0...1))) + " %")
                }
            }
        }
    }
}
