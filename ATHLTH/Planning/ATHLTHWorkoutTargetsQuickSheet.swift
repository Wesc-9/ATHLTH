import SwiftUI

/// Both modes edit the original executable workout blocks. Basic presents one
/// shared work target and one recovery target; Advanced opens every real step.
struct ATHLTHWorkoutTargetsQuickSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var blocks: [WorkoutTemplateBlock]
    var advanced = false
    /// The selected Basic exercise, if opened from its own card. Global
    /// workout settings keep nil and edit the entire running prescription.
    var includedBlockIDs: Set<UUID>? = nil
    /// A selected exercise opens directly here; global target editing is unchanged.
    var exerciseTitle: String? = nil
    var routeLockedBlockIDs: Set<UUID> = []
    var embedded = false
    @Environment(\.locale) private var locale

    private var isExerciseEditor: Bool { exerciseTitle != nil }

    private let bronze = ATHLTHTrainDesign.bronze
    private let ink = ATHLTHPlanDesign.ink

    private var treadmillSelected: Bool {
        blocks.contains {
            (includedBlockIDs == nil || includedBlockIDs?.contains($0.editorDragID) == true) &&
            $0.kind == .run && (ATHLTHRunningLibraryExerciseAdapter.isTreadmill($0) ||
                ($0.isIndoor == true && $0.treadmillInclinePercent != nil))
        }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func isTarget(_ block: WorkoutTemplateBlock, recovery: Bool) -> Bool {
        if let includedBlockIDs,
           !includedBlockIDs.contains(block.editorDragID) { return false }
        if recovery { return block.isRestOrActiveRecovery }
        return block.kind == .run && !block.isRestOrActiveRecovery
    }

    private func matchingBlocks(recovery: Bool) -> [WorkoutTemplateBlock] {
        blocks.filter { isTarget($0, recovery: recovery) }
    }

    private func paceEnabled(recovery: Bool) -> Binding<Bool> {
        Binding(
            get: {
                matchingBlocks(recovery: recovery).contains {
                    $0.targetPaceSecondsPerKilometer != nil
                }
            },
            set: { enabled in
                let previous = matchingBlocks(recovery: recovery)
                    .compactMap(\.targetPaceSecondsPerKilometer).first ?? 360
                for index in blocks.indices where
                    isTarget(blocks[index], recovery: recovery) {
                    blocks[index].targetPaceSecondsPerKilometer =
                        enabled ? previous : nil
                }
            }
        )
    }

    private func paceValue(recovery: Bool) -> Binding<Int> {
        Binding(
            get: {
                Int((matchingBlocks(recovery: recovery)
                    .compactMap(\.targetPaceSecondsPerKilometer)
                    .first ?? 360).rounded())
            },
            set: { seconds in
                guard (120...960).contains(seconds) else { return }
                for index in blocks.indices where
                    isTarget(blocks[index], recovery: recovery) {
                    blocks[index].targetPaceSecondsPerKilometer = Double(seconds)
                }
            }
        )
    }

    private func speedValue(recovery: Bool) -> Binding<Double> {
        Binding(
            get: {
                let seconds = paceValue(recovery: recovery).wrappedValue
                return 3_600.0 / Double(max(120, seconds))
            },
            set: { speed in
                guard speed.isFinite, (3...25).contains(speed) else { return }
                for index in blocks.indices where
                    isTarget(blocks[index], recovery: recovery) {
                    blocks[index].targetPaceSecondsPerKilometer = 3_600.0 / speed
                }
            }
        )
    }

    private func zoneValue(recovery: Bool) -> Binding<Int> {
        Binding(
            get: {
                guard let range = ATHLTHPlannedWorkoutMetrics
                    .plannedHeartRateZoneRange(
                        for: matchingBlocks(recovery: recovery)
                    ) else { return 0 }
                return range == (4...5) ? 45 : range.lowerBound
            },
            set: { zone in
                for index in blocks.indices where
                    isTarget(blocks[index], recovery: recovery) {
                    blocks[index].targetHeartRateZone =
                        (1...5).contains(zone) ? zone : nil
                    blocks[index].sourceIntensityZoneLabel =
                        zone == 45 ? "Z4–Z5" : nil
                    blocks[index].targetHeartRatePercentMin = nil
                    blocks[index].targetHeartRatePercentMax = nil
                }
            }
        )
    }

    private func zoneText(recovery: Bool) -> String {
        guard let range = ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(
            for: matchingBlocks(recovery: recovery)
        ) else { return tr("No HR target", "Ingen pulsmål") }
        let prefix = ATHLTHLocalization.isNorwegian ? "S" : "Z"
        return range.lowerBound == range.upperBound
            ? "\(prefix)\(range.lowerBound)"
            : "\(prefix)\(range.lowerBound)–\(prefix)\(range.upperBound)"
    }

    private enum BasicEndGoal: Hashable {
        case time, distance, open, mixed
    }

    private func goalBlocks(recovery: Bool) -> [WorkoutTemplateBlock] {
        matchingBlocks(recovery: recovery).filter { $0.kind == .run }
    }

    private func selectedGoal(recovery: Bool) -> BasicEndGoal {
        let goals = Set(goalBlocks(recovery: recovery).map {
            ATHLTHPlannedRunStepEditor.endGoal(for: $0)
        })
        guard goals.count == 1, let goal = goals.first else { return .mixed }
        switch goal {
        case .time: return .time
        case .distance: return .distance
        case .open: return .open
        }
    }

    private func endGoalBinding(recovery: Bool) -> Binding<BasicEndGoal> {
        Binding(get: { selectedGoal(recovery: recovery) }, set: { goal in
            let target: ATHLTHPlannedRunStepEditor.EndGoal
            switch goal {
            case .time: target = .time
            case .distance: target = .distance
            case .open: target = .open
            case .mixed: return
            }
            blocks = ATHLTHBasicExerciseEndGoalPolicy.applying(target, to: blocks,
                selectedIDs: Set(goalBlocks(recovery: recovery).map(\.editorDragID)),
                routeLockedIDs: routeLockedBlockIDs)
        })
    }

    private func goalValue(recovery: Bool, time: Bool) -> Binding<Double> {
        Binding(get: {
            let values = goalBlocks(recovery: recovery)
            return time ? (values.first?.durationSeconds ?? 600) / 60
                        : (values.first?.distanceMeters ?? 1_000) / 1_000
        }, set: { value in
            guard value.isFinite else { return }
            let ids = Set(goalBlocks(recovery: recovery).map(\.editorDragID))
            blocks = ATHLTHBasicExerciseEndGoalPolicy.settingValue(value, time: time,
                in: blocks, selectedIDs: ids, routeLockedIDs: routeLockedBlockIDs)
        })
    }

    @ViewBuilder private func endGoalControls(recovery: Bool) -> some View {
        let targets = goalBlocks(recovery: recovery)
        if !targets.isEmpty {
            let locked = targets.contains {
                $0.routeID != nil || routeLockedBlockIDs.contains($0.editorDragID)
            }
            if locked {
                Label(tr("Distance follows the selected route", "Distansen følger valgt rute"),
                      systemImage: "map")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                if targets.count == 1, let distance = targets.first?.distanceMeters {
                    Text(ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(distance))
                        .font(.headline.monospacedDigit())
                }
            } else {
                Label(tr("End goal", "Sluttmål"), systemImage: "flag.checkered")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ink)
                Picker(tr("End goal", "Sluttmål"), selection: endGoalBinding(recovery: recovery)) {
                    Text(tr("Time", "Tid")).tag(BasicEndGoal.time)
                    Text(tr("Distance", "Distanse")).tag(BasicEndGoal.distance)
                    Text(tr("None", "Uten mål")).tag(BasicEndGoal.open)
                    if selectedGoal(recovery: recovery) == .mixed {
                        Text(tr("Different", "Ulike mål")).tag(BasicEndGoal.mixed)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("athlth-basic-exercise-end-goal")
                switch selectedGoal(recovery: recovery) {
                case .time, .distance:
                    let time = selectedGoal(recovery: recovery) == .time
                    let values = targets.compactMap { time ? $0.durationSeconds : $0.distanceMeters }
                    let mixed = Set(values).count > 1
                    HStack(spacing: 10) {
                        Text(time ? tr("Duration", "Varighet") : tr("Distance", "Distanse"))
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        TextField(time ? tr("Minutes", "Minutter") : tr("Kilometres", "Kilometer"),
                                  value: goalValue(recovery: recovery, time: time),
                                  format: .number.precision(.fractionLength(0...3)).locale(locale))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.headline.monospacedDigit())
                            .frame(minWidth: 60, maxWidth: 100, minHeight: 44)
                            .padding(.horizontal, 8)
                            .background(ATHLTHPlanDesign.selectedSurface,
                                        in: RoundedRectangle(cornerRadius: 10))
                        Text(time ? "min" : "km")
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    if mixed {
                        Text(tr("Different values are kept until you enter a common value.",
                                "Ulike verdier beholdes til du angir en felles verdi."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                case .open:
                    Text(tr("Continue until you choose Next or finish.",
                            "Fortsett til du selv velger Neste eller avslutter."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                case .mixed:
                    Text(tr("Individual goals are preserved. Choose a common goal to change them.",
                            "Individuelle mål beholdes. Velg et felles mål for å endre dem."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            Divider().overlay(ATHLTHPlanDesign.outline)
        }
    }

    private var basicEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                if let exerciseTitle {
                    Text(exerciseTitle)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ink)
                    if matchingBlocks(recovery: false).count > 1 ||
                        !matchingBlocks(recovery: true).isEmpty {
                        Text(tr("Shared targets for efforts and recoveries. Edit each step in Advanced.",
                                "Felles mål for drag og pauser. Tilpass hver deløkt i Avansert."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("One target for the whole exercise",
                            "Ett mål for hele øvelsen"))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ink)
                    Text(tr(
                        "Apply the same pace and heart-rate target to all efforts or all recoveries. Individual steps remain available in Advanced.",
                        "Sett felles tempo og puls for alle drag eller alle pauser. Hver deløkt kan tilpasses i Avansert."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .padding(.bottom, 4)
                }

                if !matchingBlocks(recovery: false).isEmpty {
                    targetCard(recovery: false)
                }
                if !matchingBlocks(recovery: true).isEmpty {
                    targetCard(recovery: true)
                }
                Label(
                    tr("Planned targets only — not measured heart rate.",
                       "Kun planlagte mål – ikke målt puls."),
                    systemImage: "info.circle"
                )
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(17)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
        .accessibilityIdentifier("athlth-basic-shared-running-targets")
    }

    private func inclineValue(recovery: Bool) -> Binding<Double> {
        Binding(get: {
            matchingBlocks(recovery: recovery).first(where: { ATHLTHRunningLibraryExerciseAdapter.isTreadmill($0) })?.treadmillInclinePercent ?? 0
        }, set: { value in
            for index in blocks.indices where isTarget(blocks[index], recovery: recovery) && ATHLTHRunningLibraryExerciseAdapter.isTreadmill(blocks[index]) {
                blocks[index].isIndoor = true
                blocks[index].treadmillInclinePercent = value
            }
        })
    }

    private var embeddedTargets: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !matchingBlocks(recovery: false).isEmpty { targetCard(recovery: false) }
            if !matchingBlocks(recovery: true).isEmpty { targetCard(recovery: true) }
        }
    }

    private func targetCard(recovery: Bool) -> some View {
        let target = matchingBlocks(recovery: recovery)
        let pace = paceValue(recovery: recovery)
        return VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 11) {
                Image(systemName: recovery ? "pause.fill" :
                    (target.allSatisfy { $0.cardioActivity == .walking } ? "figure.walk" : "figure.run"))
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(bronze)
                    .frame(width: 44, height: 44)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 3) {
                    Text(recovery ? tr("Recoveries", "Pauser")
                                  : isExerciseEditor && target.count == 1 &&
                                      matchingBlocks(recovery: true).isEmpty
                                    ? tr("Goals", "Mål")
                                    : tr("Work intervals", "Arbeidsdrag"))
                        .font(.headline)
                        .foregroundStyle(ink)
                    Text(isExerciseEditor && target.count == 1 &&
                         !recovery && matchingBlocks(recovery: true).isEmpty
                         ? zoneText(recovery: recovery)
                         : "\(target.count) " +
                           (recovery ? tr("recovery steps", "pauser")
                                     : tr("work steps", "drag")) +
                           " · " + zoneText(recovery: recovery))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer()
            }

            if isExerciseEditor {
                endGoalControls(recovery: recovery)
            }

            HStack(spacing: 8) {
                Image(systemName: "heart")
                    .foregroundStyle(bronze)
                Text(tr("Heart-rate zone", "Pulssone"))
                    .font(.subheadline.weight(.medium))
                Spacer()
                Picker(tr("Zone", "Sone"), selection: zoneValue(recovery: recovery)) {
                    Text(tr("No target", "Uten mål")).tag(0)
                    ForEach(1...5, id: \.self) { zone in
                        Text((ATHLTHLocalization.isNorwegian ? "S" : "Z") +
                             "\(zone)").tag(zone)
                    }
                    Text(tr("Z4–Z5", "S4–S5")).tag(45)
                }
                .pickerStyle(.menu)
                .tint(bronze)
            }

            Divider().overlay(ATHLTHPlanDesign.outline)

            Toggle(isOn: paceEnabled(recovery: recovery)) {
                Label(tr("Target pace", "Måltempo"), systemImage: "speedometer")
                    .font(.subheadline.weight(.medium))
            }
            .tint(bronze)

            if paceEnabled(recovery: recovery).wrappedValue {
                VStack(alignment: .leading, spacing: 7) {
                    if treadmillSelected {
                        Stepper(value: speedValue(recovery: recovery),
                                in: 3...25, step: 0.1) {
                            Text(speedValue(recovery: recovery).wrappedValue
                                .formatted(.number.precision(.fractionLength(1))) +
                                (ATHLTHLocalization.isNorwegian ? " km/t" : " km/h"))
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(ink)
                        }
                        Text(String(format: "%d:%02d min/km",
                                    pace.wrappedValue / 60,
                                    pace.wrappedValue % 60))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    } else {
                        Stepper(value: pace, in: 120...960, step: 1) {
                            Text(String(format: "%d:%02d min/km",
                                        pace.wrappedValue / 60,
                                        pace.wrappedValue % 60))
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(ink)
                        }
                        Text((3_600.0 / Double(max(120, pace.wrappedValue)))
                            .formatted(.number.precision(.fractionLength(1))) +
                            (ATHLTHLocalization.isNorwegian ? " km/t" : " km/h"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            }
            if target.contains(where: { ATHLTHRunningLibraryExerciseAdapter.isTreadmill($0) }) {
                Divider()
                Stepper(value: inclineValue(recovery: recovery), in: 0...20, step: 0.5) {
                    HStack {
                        Label(tr("Incline", "Stigning"), systemImage: "mountain.2")
                        Spacer()
                        Text(inclineValue(recovery: recovery).wrappedValue.formatted(.number.precision(.fractionLength(0...1))) + " %")
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface,
                    in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
        }
    }

    private var advancedEditor: some View {
        List {
            Section {
                ForEach(blocks.indices, id: \.self) { index in
                    NavigationLink {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                ATHLTHPlannedIntensityEditor(block: $blocks[index])
                                if blocks[index].kind == .run ||
                                   blocks[index].isRestOrActiveRecovery {
                                    ATHLTHPlannedRunStepEditor(block: $blocks[index])
                                }
                            }
                            .padding(16)
                        }
                        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                        .navigationTitle(
                            ATHLTHWorkoutNameSuggestion.displayStepTitle(blocks[index])
                        )
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: blocks[index].isRestOrActiveRecovery
                                  ? "pause.fill" : blocks[index].kind.systemImage)
                                .foregroundStyle(bronze)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ATHLTHWorkoutNameSuggestion.displayStepTitle(
                                    blocks[index]
                                ))
                                .font(.subheadline.weight(.semibold))
                                if let seconds = blocks[index].durationSeconds {
                                    Text("\(Int(seconds / 60)) min · " +
                                         (blocks[index].isRestOrActiveRecovery
                                          ? tr("Recovery", "Pause")
                                          : tr("Effort", "Drag")))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            } header: {
                Text(tr("Edit every workout step", "Rediger hver deløkt"))
            } footer: {
                Text(tr(
                    "Targets are planned, not live heart-rate measurements.",
                    "Målene er planlagte, ikke målt puls."
                ))
            }
        }
    }

    var body: some View {
        if embedded { embeddedTargets } else {
        NavigationStack {
            Group {
                if blocks.isEmpty {
                    ContentUnavailableView(
                        tr("Add a step first", "Legg til en deløkt først"),
                        systemImage: "heart.text.square",
                        description: Text(tr(
                            "Choose an exercise before setting pace or heart rate.",
                            "Velg en øvelse før du setter tempo eller pulsmål."
                        ))
                    )
                } else if advanced {
                    advancedEditor
                } else if matchingBlocks(recovery: false).isEmpty &&
                          matchingBlocks(recovery: true).isEmpty {
                    ContentUnavailableView(
                        tr("No running targets", "Ingen løpemål"),
                        systemImage: "figure.run",
                        description: Text(tr(
                            "Running pace targets are available for running segments.",
                            "Måltempo kan settes for løpedeløkter."
                        ))
                    )
                } else {
                    basicEditor
                }
            }
            .navigationTitle(isExerciseEditor
                ? tr("Exercise details", "Øvelsesdetaljer")
                : tr("Heart rate and pace", "Puls og tempo"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
        }
        }
    }
}


/// Pure scoped mutation: retain IDs, phases, interval structure and unrelated
/// exercise targets. Never overwrite a selected route's measured distance.
enum ATHLTHBasicExerciseEndGoalPolicy {
    static func applying(_ goal: ATHLTHPlannedRunStepEditor.EndGoal,
                         to blocks: [WorkoutTemplateBlock], selectedIDs: Set<UUID>,
                         routeLockedIDs: Set<UUID> = []) -> [WorkoutTemplateBlock] {
        blocks.map { block in
            guard block.kind == .run, selectedIDs.contains(block.editorDragID),
                  block.routeID == nil, !routeLockedIDs.contains(block.editorDragID)
            else { return block }
            return ATHLTHPlannedRunStepEditor.applying(goal, to: block)
        }
    }

    static func settingValue(_ value: Double, time: Bool,
                             in blocks: [WorkoutTemplateBlock], selectedIDs: Set<UUID>,
                             routeLockedIDs: Set<UUID> = []) -> [WorkoutTemplateBlock] {
        guard value.isFinite, value > 0 else { return blocks }
        return blocks.map { block in
            guard block.kind == .run, selectedIDs.contains(block.editorDragID),
                  block.routeID == nil, !routeLockedIDs.contains(block.editorDragID)
            else { return block }
            var updated = ATHLTHPlannedRunStepEditor.applying(time ? .time : .distance, to: block)
            if time {
                updated.durationSeconds = min(max((value * 60).rounded(), 1), 86_399)
            } else {
                updated.distanceMeters = min(max((value * 1_000).rounded(), 1), 100_000)
            }
            return updated
        }
    }
}
