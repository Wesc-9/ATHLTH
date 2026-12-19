import SwiftUI

/// Edits the complete interval recipe as one transaction. Only fields the
/// athlete actually modifies are propagated; changing the repetition count
/// alone must not silently erase per-effort or per-recovery overrides.
struct ATHLTHIntervalGroupAdjustmentView: View {
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Environment(\.dismiss) private var dismiss

    let groupID: UUID
    private let recipe: [WorkoutTemplateBlock]
    private let scopedRecovery: Bool?
    private let settingsOnly: Bool
    private let showsIndividualSteps: Bool
    private let availableBlockCapacity: Int
    private var roundLimit: Int {
        max(1, ATHLTHIntervalRecipeEditing.maximumRounds(
            availableBlocks: availableBlockCapacity, finalRecovery: finalRecovery
        ))
    }
    private var canSaveRecipe: Bool {
        draft.count <= availableBlockCapacity &&
            ATHLTHIntervalRecipeEditing.summary(for: groupID, in: draft) != nil
    }
    private var visibleSteps: [WorkoutTemplateBlock] {
        guard let scopedRecovery else { return draft }
        return draft.filter { $0.isRestOrActiveRecovery == scopedRecovery }
    }
    private let onDraftChange: (([WorkoutTemplateBlock]) -> Void)?
    private let onCancel: (() -> Void)?
    let onSave: ([WorkoutTemplateBlock]) -> Void

    @State private var rounds: Int
    @State private var finalRecovery: Bool
    @State private var effort: WorkoutTemplateBlock
    @State private var recovery: WorkoutTemplateBlock
    @State private var draft: [WorkoutTemplateBlock]
    @State private var selectedStep: WorkoutTemplateBlock?
    @State private var showingEffort = true
    @State private var showingRecovery = false

    private var bronze: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }
    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink }

    init(
        groupID: UUID,
        blocks: [WorkoutTemplateBlock],
        initiallyShowRecovery: Bool = false,
        scopedRecovery: Bool? = nil,
        settingsOnly: Bool = false,
        showsIndividualSteps: Bool = true,
        availableBlockCapacity: Int? = nil,
        onDraftChange: (([WorkoutTemplateBlock]) -> Void)? = nil,
        onCancel: (() -> Void)? = nil,
        onSave: @escaping ([WorkoutTemplateBlock]) -> Void
    ) {
        self.groupID = groupID
        self.scopedRecovery = scopedRecovery
        self.settingsOnly = settingsOnly
        self.showsIndividualSteps = showsIndividualSteps
        self.onSave = onSave
        self.onDraftChange = onDraftChange
        self.onCancel = onCancel
        let members = blocks.filter { $0.groupID == groupID }
        self.recipe = members
        self.availableBlockCapacity = availableBlockCapacity ??
            max(0, ATHLTHIntervalRecipeEditing.maximumEditableBlocks - (blocks.count - members.count))
        _draft = State(initialValue: members)
        let firstEffort = members.first {
            $0.kind == .run && !$0.isActiveRecovery
        } ?? WorkoutTemplateBlock(
            sequence: 0, kind: .run, title: "Run interval",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 240, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main
        )
        let firstRecovery = members.first(where: \.isRestOrActiveRecovery)
            ?? WorkoutTemplateBlock(
                sequence: 0, kind: .rest, title: "Recovery",
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: 60, targetWeightKilograms: nil,
                loadNote: nil, notes: nil, phase: firstEffort.resolvedPhase
            )
        let summary = ATHLTHIntervalRecipeEditing.summary(for: groupID, in: blocks)
        _rounds = State(initialValue: summary?.rounds ?? 4)
        _finalRecovery = State(initialValue: summary?.hasFinalRecovery ?? false)
        _effort = State(initialValue: firstEffort)
        _recovery = State(initialValue: firstRecovery)
        _showingEffort = State(initialValue: scopedRecovery == false || (scopedRecovery == nil && !initiallyShowRecovery))
        _showingRecovery = State(initialValue: scopedRecovery == true || (scopedRecovery == nil && initiallyShowRecovery))
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var timeBasedEffort: Binding<Bool> {
        Binding(
            get: { effort.durationSeconds != nil },
            set: { timed in
                if timed {
                    effort.durationSeconds = effort.durationSeconds ?? 240
                    effort.distanceMeters = nil
                } else {
                    effort.distanceMeters = effort.distanceMeters ?? 1_000
                    effort.durationSeconds = nil
                }
            }
        )
    }

    private var indoors: Binding<Bool> {
        Binding(
            get: { effort.isIndoor == true },
            set: { indoors in
                effort.isIndoor = indoors
                if !indoors { effort.treadmillInclinePercent = nil }
            }
        )
    }

    private var treadmill: Binding<Bool> {
        Binding(
            get: { effort.treadmillInclinePercent != nil },
            set: { isTreadmill in
                effort.treadmillInclinePercent = isTreadmill
                    ? (effort.treadmillInclinePercent ?? 0) : nil
                if isTreadmill { effort.isIndoor = true }
            }
        )
    }

    private var activeRecovery: Binding<Bool> {
        Binding(
            get: { recovery.isActiveRecovery },
            set: { active in
                recovery = ATHLTHActiveRecovery.convert(recovery, active: active)
                if !active {
                    recovery.treadmillInclinePercent = nil
                    recovery.isIndoor = nil
                }
            }
        )
    }

    private var perceivedEffort: Binding<Int> {
        Binding(
            get: { effort.targetEffortRPE ?? 0 },
            set: { effort.targetEffortRPE = $0 == 0 ? nil : $0 }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ATHLTHWorkoutContentCard(
                        title: scopedRecovery.map { $0 ? tr("Edit recoveries", "Rediger pauser") : tr("Edit efforts", "Rediger drag") } ?? WorkoutBlockGroupKind.intervals.title,
                        category: tr("Workout format", "Treningsformat"),
                        summary: settingsOnly ? tr(
                            "Edit the interval structure. Effort and recovery targets have their own cards.",
                            "Rediger intervallens oppbygging. Drag og pauser har egne målkort."
                        ) : scopedRecovery == nil ? tr(
                            "Adjust the number of efforts and the recovery after the final effort.",
                            "Juster antall drag og pause etter siste drag."
                        ) : tr("Edit all steps of this type.", "Rediger alle deløkter av denne typen."),
                        metrics: ATHLTHWorkoutContentMetric.format(.intervals, members: draft), formatMembers: draft
                    ) {
                        ATHLTHWorkoutFormatArtwork(kind: .intervals, size: 88)
                    }

                    if scopedRecovery == nil {
                    card {
                        Label(tr("Interval setup", "Oppsett"),
                              systemImage: "repeat")
                            .font(.headline)
                            .foregroundStyle(ink)
                        Stepper(value: $rounds, in: 1...roundLimit) {
                            HStack {
                                Text(tr("Number of efforts", "Antall drag"))
                                Spacer()
                                Text("\(rounds)")
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                        }
                        Toggle(tr("Recovery after final effort",
                                  "Pause etter siste drag"), isOn: $finalRecovery)
                            .tint(bronze)
                            .disabled(!finalRecovery && rounds * 2 > availableBlockCapacity)
                        Text("\(rounds) " + tr("efforts", "drag") + " · " +
                             "\(rounds - (finalRecovery ? 0 : 1)) " +
                             tr("recoveries", "pauser"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ATHLTHWorkoutIntensityOverviewView(blocks: draft)
                        if !settingsOnly {
                            ATHLTHIntervalEditActions(
                                onEfforts: { showingEffort = true; showingRecovery = false },
                                onRecoveries: { showingEffort = false; showingRecovery = true }
                            )
                        }
                    }

                    }
                    if !settingsOnly && scopedRecovery != true {
                    card {
                        DisclosureGroup(isExpanded: $showingEffort) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(tr(
                                    "Changing these targets replaces the corresponding targets in every effort, including manually adjusted efforts. You can edit any effort again afterwards.",
                                    "Endringer her oppdaterer alle drag, også drag du tidligere har justert. Du kan overstyre hvert drag igjen etterpå."
                                ))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                guidance(for: effort)
                                ATHLTHIntervalActivityPicker(block: $effort, recovery: false)
                                Picker(tr("Effort goal", "Mål for drag"), selection: timeBasedEffort) {
                                    Text(tr("Time", "Tid")).tag(true)
                                    Text(tr("Distance", "Distanse")).tag(false)
                                }
                                .pickerStyle(.segmented)

                                if effort.durationSeconds != nil {
                                    ATHLTHPlannedDurationEditor(
                                        durationSeconds: $effort.durationSeconds
                                    )
                                } else {
                                    Stepper(
                                        value: Binding(
                                            get: { effort.distanceMeters ?? 1_000 },
                                            set: { effort.distanceMeters = $0 }
                                        ),
                                        in: 100...100_000, step: 100
                                    ) {
                                        Text("\(Int(effort.distanceMeters ?? 1_000)) m")
                                    }
                                }

                                 if effort.treadmillInclinePercent != nil {
                                    ATHLTHPlannedTreadmillTargetsView(block: $effort)
                                } else {
                                    ATHLTHPlannedPaceTargetView(
                                        targetPaceSecondsPerKilometer:
                                            $effort.targetPaceSecondsPerKilometer,
                                        prefersSpeed: effort.isIndoor == true,
                                        treadmillDisplay: effort.isIndoor == true,
                                        targetPaceMaxSecondsPerKilometer: $effort.targetPaceMaxSecondsPerKilometer
                                    )
                                }
                                ATHLTHPlannedIntensityEditor(block: $effort)
                                Picker(tr("Perceived effort", "Opplevd belastning"),
                                       selection: perceivedEffort) {
                                    Text(tr("No target", "Ingen")).tag(0)
                                    ForEach(1...10, id: \.self) { value in
                                        Text("RPE \(value)").tag(value)
                                    }
                                }
                                .tint(bronze)
                                TextField(
                                    tr("Shared instructions", "Felles instruksjoner"),
                                    text: Binding(
                                        get: { effort.notes ?? "" },
                                        set: { effort.notes = $0.isEmpty ? nil : $0 }
                                    ), axis: .vertical
                                )
                                .lineLimit(2...4)
                            }
                            .padding(.top, 9)
                        } label: {
                            Label(tr("All efforts", "Alle drag"),
                                  systemImage: "figure.run")
                                .font(.headline)
                                .foregroundStyle(ink)
                        }
                        .tint(bronze)
                    }

                    }
                    if !settingsOnly && scopedRecovery != false {
                    card {
                        DisclosureGroup(isExpanded: $showingRecovery) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(tr(
                                    "These changes apply to all recoveries without changing the number of efforts.",
                                    "Disse endringene gjelder alle pauser, uten å endre antall drag."
                                ))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                ATHLTHIntervalActivityPicker(block: $recovery, recovery: true)
                                if recovery.isActiveRecovery {
                                    guidance(for: recovery)
                                    ATHLTHPlannedRunStepEditor(block: $recovery, showsRecoveryActivityPicker: false)
                                } else {
                                    guidance(for: recovery)
                                    ATHLTHPlannedDurationEditor(
                                        durationSeconds: $recovery.durationSeconds
                                    )
                                }
                                TextField(
                                    tr("Recovery instructions", "Instruksjoner for pause"),
                                    text: Binding(
                                        get: { recovery.notes ?? "" },
                                        set: { recovery.notes = $0.isEmpty ? nil : $0 }
                                    ), axis: .vertical
                                )
                                .lineLimit(2...4)
                            }
                            .padding(.top, 9)
                        } label: {
                            Label(tr("All recoveries", "Alle pauser"),
                                  systemImage: "pause.circle")
                                .font(.headline)
                                .foregroundStyle(ink)
                        }
                        .tint(bronze)
                    }

                    }
                    if !settingsOnly && showsIndividualSteps {
                    card {
                        Label(scopedRecovery.map { $0 ? tr("Individual recoveries", "Pause for pause") : tr("Individual efforts", "Drag for drag") } ?? tr("Every effort and recovery", "Alle deløkter"), systemImage: "list.number")
                            .font(.headline)
                            .foregroundStyle(ink)
                        Text(tr("Tap a row to edit only that step.", "Trykk på en rad for å redigere kun den deløkten."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ATHLTHIntervalStepTable(blocks: visibleSteps) { step in
                            selectedStep = step
                        }
                    }

                    }
                    if scopedRecovery == nil {
                    Text(tr(
                        "If you only change the effort count or final recovery, previous individual targets are kept.",
                        "Endrer du bare antall drag eller siste pause, beholder du alle tidligere individuelle justeringer."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    }
                }
                .padding(17)
            }
            .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas).ignoresSafeArea())
            .navigationTitle(scopedRecovery.map { $0 ? tr("Edit recovery", "Rediger pause") : tr("Edit effort", "Rediger drag") } ?? tr("Adjust interval", "Juster intervall"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) {
                        onCancel?()
                        dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    if !canSaveRecipe {
                        Text(tr("Reduce the number of steps to fit this workout.", "Reduser antall deløkter for å få plass i økten."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if scopedRecovery == nil {
                    HStack {
                        Label("\(rounds) " + tr("efforts", "drag"), systemImage: "repeat")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink)
                        Spacer()
                        Menu {
                            ForEach(1...roundLimit, id: \.self) { count in
                                Button {
                                    rounds = count
                                } label: {
                                    if count == rounds { Label("\(count)", systemImage: "checkmark") }
                                    else { Text("\(count)") }
                                }
                            }
                        } label: {
                            Label(tr("Change", "Endre"), systemImage: "chevron.up.chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(bronze)
                                .frame(minHeight: 44)
                        }
                        .accessibilityLabel(tr("Number of efforts", "Antall drag"))
                    }
                    }
                    if !settingsOnly && showsIndividualSteps {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(Array(visibleSteps.enumerated()), id: \.element.editorDragID) { index, step in
                                Button {
                                    selectedStep = step
                                } label: {
                                    HStack(spacing: 5) {
                                        Text("\(index + 1)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(bronze)
                                        Text(step.isRestOrActiveRecovery ? tr("Recovery", "Pause") : tr("Effort", "Drag"))
                                            .font(.caption.weight(.medium))
                                        if let seconds = step.durationSeconds {
                                            Text(ATHLTHWorkoutDurationEstimator.conciseDuration(seconds))
                                                .font(.caption2)
                                        } else if let meters = step.distanceMeters {
                                            Text("\(Int(meters)) m")
                                                .font(.caption2)
                                        }
                                    }
                                    .foregroundStyle(ink)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 44)
                                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .accessibilityIdentifier("interval-picker-selected-steps")
                    }
                    HStack {
                        Text(scopedRecovery == false ? "\(rounds) " + tr("efforts", "drag") : "\(rounds - (finalRecovery ? 0 : 1)) " + tr("recoveries", "pauser"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(bronze)
                        Spacer()
                        Button {
                            onSave(ATHLTHIntervalCardioExercise.bindingMissingReferences(
                                draft, entries: exerciseLibrary.selectableExercises))
                            dismiss()
                        } label: {
                            Text(tr("Done", "Ferdig"))
                                .font(.subheadline.weight(.semibold))
                                .frame(minWidth: 90, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accentDeep)
                        .accessibilityIdentifier("interval-picker-done")
                        .disabled(!canSaveRecipe)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas))
            }
        }
        .onChange(of: draft) { _, recipe in onDraftChange?(recipe) }
        .onChange(of: rounds) { _, _ in refreshDraft() }
        .onChange(of: finalRecovery) { _, _ in refreshDraft() }
        .onChange(of: effort) { _, value in refreshDraft(work: value) }
        .onChange(of: recovery) { _, value in refreshDraft(rest: value) }
        .sheet(item: $selectedStep) { step in
            ATHLTHIntervalIndividualStepEditor(step: step, recipe: draft) { edited in
                if let index = draft.firstIndex(where: { $0.editorDragID == edited.editorDragID }) {
                    draft[index] = edited
                }
            }
        }
        .presentationDetents([.large])
    }

    private func refreshDraft(work: WorkoutTemplateBlock? = nil, rest: WorkoutTemplateBlock? = nil) {
        guard let next = ATHLTHIntervalRecipeEditing.adjusting(
            draft, groupID: groupID, rounds: rounds, finalRecovery: finalRecovery,
            sharedWork: work, sharedRecovery: rest
        ) else { return }
        draft = next
    }

    private func guidance(for block: WorkoutTemplateBlock) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(tr("How to perform", "Slik gjennomføres deløkten"), systemImage: "info.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(bronze)
            Text(ATHLTHWorkoutStepGuidance.detail(for: block, in: recipe).instructions)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func card<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 13, content: content)
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paper : ATHLTHPlanDesign.surface),
                        in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder((advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHPlanDesign.outline), lineWidth: 0.7)
            }
    }
}


/// Lightweight shared table: recovery is visually secondary, with a full
/// 44-point target. Numbering is local to the interval, not the workout.
struct ATHLTHIntervalStepTable: View {
    let blocks: [WorkoutTemplateBlock]
    let onEdit: (WorkoutTemplateBlock) -> Void

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func endGoal(_ step: WorkoutTemplateBlock) -> String {
        if let time = step.durationSeconds, time.isFinite, time > 0 {
            return ATHLTHWorkoutStepCopy.duration(time)
        }
        if let distance = step.distanceMeters, distance.isFinite, distance > 0 {
            return ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(distance)
        }
        return tr("Open", "Uten sluttmål")
    }

    var body: some View {
        LazyVStack(spacing: 5) {
            ForEach(Array(blocks.enumerated()), id: \.element.editorDragID) { index, step in
                let rest = step.isRestOrActiveRecovery
                let active = step.isActiveRecovery
                Button {
                    onEdit(step)
                } label: {
                    HStack(spacing: 9) {
                        Text("\(index + 1)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(width: 23)
                        Image(systemName: rest ? (active ? "figure.walk" : "pause.fill") : "figure.run")
                            .font(.system(size: rest ? 13 : 17))
                            .frame(width: 22)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(rest ? (active ? tr("Active recovery", "Aktiv pause") : tr("Recovery", "Pause")) :
                                (step.cardioActivity == .walking ? tr("Walking interval", "Gåintervall") : tr("Effort", "Drag")))
                                .font(rest ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            if !rest || active {
                                Text(rest ? (step.cardioActivity == .walking ? tr("Walk", "Gå") : tr("Easy jog", "Rolig jogg")) :
                                    (step.cardioActivity == .walking ? tr("Walk", "Gå") : tr("Running", "Løping")))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(endGoal(step))
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            if let zone = ATHLTHWorkoutStepTargetSummary.zoneLabel(for: step) {
                                Text(ATHLTHLocalization.isNorwegian ? zone.replacingOccurrences(of: "Z", with: "S") : zone)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                            }
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, rest ? 4 : 9)
                    .frame(minHeight: rest ? 44 : 60)
                    .background(ATHLTHPlanDesign.selectedSurface.opacity(rest ? 0.28 : 0.6),
                                in: RoundedRectangle(cornerRadius: 11))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-interval-step-table-\(index + 1)")
            }
        }
    }
}

struct ATHLTHIntervalIndividualStepEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var step: WorkoutTemplateBlock
    let recipe: [WorkoutTemplateBlock]
    let onSave: (WorkoutTemplateBlock) -> Void
    private let recovery: Bool

    init(step: WorkoutTemplateBlock, recipe: [WorkoutTemplateBlock], onSave: @escaping (WorkoutTemplateBlock) -> Void) {
        _step = State(initialValue: step)
        recovery = step.isRestOrActiveRecovery
        self.recipe = recipe
        self.onSave = onSave
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Text(tr("Changes apply only to this step.", "Endringene gjelder kun denne deløkten."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    let guidance = ATHLTHWorkoutStepGuidance.detail(for: step, in: recipe)
                    let route = step.routeID.flatMap { id in session.savedRoutes.first { $0.id == id || $0.sharedSourceRouteID == id } }
                    ATHLTHWorkoutContentCard(
                        title: route?.title ?? ATHLTHWorkoutNameSuggestion.displayStepTitle(step),
                        category: recovery ? tr("Intervals · Recovery", "Intervaller · Pause") : tr("Intervals · Effort", "Intervaller · Drag"),
                        context: guidance.context,
                        metrics: ATHLTHWorkoutContentMetric.steps(step, routeDistance: route.map { $0.distanceKilometers * 1_000 },
                            isRoute: step.routeID != nil, zone: guidance.zone, route: route), route: route, step: step
                    ) {
                        if let route {
                            ATHLTHWorkoutRouteThumbnail(route: route, size: 88)
                        } else if step.routeID == nil, let entry = exerciseLibrary.entryForWorkoutArtwork(step) {
                            ExerciseArtwork(entry: entry, size: 88).equatable()
                        } else {
                            Image(systemName: step.routeID != nil ? "map" : step.kind.systemImage)
                                .font(.title2)
                                .foregroundStyle(ATHLTHTrainDesign.bronze)
                                .frame(width: 88, height: 88)
                                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 13))
                        }
                    }
                    DisclosureGroup(tr("How to perform", "Slik gjør du øvelsen")) {
                        Text(guidance.instructions)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .tint(ATHLTHTrainDesign.bronze)
                    ATHLTHIntervalActivityPicker(block: $step, recovery: recovery)
                    if step.kind == .run {
                        ATHLTHPlannedRunStepEditor(block: $step, showsRecoveryActivityPicker: false, showsSummaryIdentity: true)
                    } else {
                        ATHLTHPlannedDurationEditor(durationSeconds: $step.durationSeconds)
                    }
                    TextField(tr("Instructions", "Instruksjoner"), text: Binding(
                        get: { step.notes ?? "" },
                        set: { step.notes = $0.isEmpty ? nil : $0 }
                    ), axis: .vertical)
                    .lineLimit(2...5)
                }
                .padding(16)
            }
            .navigationTitle(recovery ? tr("Edit recovery", "Rediger pause") : tr("Edit effort", "Rediger drag"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save", "Lagre")) {
                        onSave(step)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}


/// Matching, equal-width actions with an accessible stacked fallback.
struct ATHLTHIntervalEditActions: View {
    let onEfforts: () -> Void
    let onRecoveries: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                effortButton
                recoveryButton
            }
            VStack(spacing: 8) {
                effortButton
                recoveryButton
            }
        }
    }

    private var effortButton: some View {
        action(ATHLTHLocalization.choose(english: "Edit efforts", norwegian: "Rediger drag"), symbol: "figure.run", perform: onEfforts)
    }
    private var recoveryButton: some View {
        action(ATHLTHLocalization.choose(english: "Edit recoveries", norwegian: "Rediger pauser"), symbol: "pause.circle", perform: onRecoveries)
    }
    private func action(_ title: String, symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

 
/// Select the movement independently of interval timing and intensity.
/// Shared compact selector for interval efforts, active recoveries and
/// standalone active recovery. Two movement choices and one environment
/// modifier map directly to the four existing library identities.
struct ATHLTHIntervalActivityPicker: View {
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Binding var block: WorkoutTemplateBlock
    let recovery: Bool
    var allowsPassiveRecovery = true

    private var active: Bool { !recovery || block.isActiveRecovery }
    private var selection: ATHLTHIntervalCardioExercise {
        active ? ATHLTHIntervalCardioExercise(block: block) : .walk
    }
    private var ink: Color {
        advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink
    }
    private var accent: Color {
        advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze
    }
    private var selectedSurface: Color {
        advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func select(walking: Bool, treadmill: Bool) {
        let choice = ATHLTHIntervalCardioExercise(walking: walking, treadmill: treadmill)
        guard !active || selection != choice else { return }
        let source = recovery ? ATHLTHActiveRecovery.convert(block, active: true) : block
        block = choice.applying(to: source, entries: exerciseLibrary.selectableExercises)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(tr("Exercise", "Øvelse"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if recovery && allowsPassiveRecovery {
                    Button {
                        if active {
                            block = ATHLTHActiveRecovery.convert(block, active: false)
                        } else {
                            select(walking: true, treadmill: false)
                        }
                    } label: {
                        Label(active ? tr("Passive rest", "Passiv pause") : tr("Active recovery", "Aktiv pause"),
                              systemImage: active ? "pause.circle" : "figure.walk")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(accent)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-interval-passive-recovery")
                }
            }
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    choiceButton(title: tr("Walk", "Gå"), symbol: "figure.walk",
                                 selected: active && selection.walking) {
                        select(walking: true, treadmill: selection.treadmill)
                    }
                    choiceButton(title: tr("Running", "Løping"), symbol: "figure.run",
                                 selected: active && !selection.walking) {
                        select(walking: false, treadmill: selection.treadmill)
                    }
                }
                .padding(3)
                .background(ink.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))

                choiceButton(title: tr("Treadmill", "Tredemølle"), symbol: "figure.run.treadmill",
                             selected: active && selection.treadmill) {
                    select(walking: selection.walking, treadmill: !selection.treadmill)
                }
                .padding(3)
                .background(ink.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("athlth-interval-treadmill-toggle")
            }
            Text(active ? selection.title : tr("Rest without movement", "Pause uten bevegelse"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func choiceButton(title: String, symbol: String, selected: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption2.weight(selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected ? accent : ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 3)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 11).fill(selectedSurface)
                }
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 11)
                        .strokeBorder(accent.opacity(0.35), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
