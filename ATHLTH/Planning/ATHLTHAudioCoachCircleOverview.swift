import SwiftUI

/// The premium, athlete-owned Audio Coach workspace. Coach groups are named
/// by their creator, never inferred from workout phases. They are presentation
/// containers for the existing Watch/iPhone triggers, not a second cue engine.
struct ATHLTHAudioCoachCircleOverview: View {
     @Binding var draft: AudioCoachDraft
    @Binding var selectedProfileName: String?
    let showStructuredOptions: Bool
    let showRouteOptions: Bool
    let onEditRule: (UUID) -> Void
    let onEditOption: (ATHLTHAudioCoachOption) -> Void
    let onShowProfiles: () -> Void
    let onCreateTemplate: () -> Void
    let onSaveTemplate: () -> Void
    let onSwitchTemplate: (Int) -> Void
    let previousTemplateName: String?
    let nextTemplateName: String?
    let onResetStandard: () -> Void
    let isDirty: Bool
    let onAddCommand: (UUID) -> Void
    let onEditGroupTrigger: (UUID) -> Void
    let onMoveCommand: (String, UUID?) -> Bool
    let onAddGroup: () -> Void
    let onAddGeneralCommand: () -> Void

    @State private var expandedGroups: Set<UUID> = []
    @State private var showingGroupNameEditor = false
    @State private var editingGroupID: UUID?
    @State private var groupNameInput = ""
    @State private var showingLegacyOptions = true
    @State private var confirmingStandaloneDeletion = false

    private struct PreviewKey: Equatable {
        let rules: [ATHLTHAudioCoachRule]
        let norwegian: Bool
        let cadence: ATHLTHAudioCoachGroupPreview.Cadence
    }
    @State private var previewMemo = ATHLTHProjectionMemo<PreviewKey, [String: String]>()

    private var previewNorwegian: Bool {
        switch draft.language {
        case .norwegian: return true
        case .english: return false
        case .system:
            return ["no", "nb", "nn"].contains(
                Locale.current.language.languageCode?.identifier.lowercased() ?? ""
            )
        }
    }

    private var previewCadence: ATHLTHAudioCoachGroupPreview.Cadence {
        .init(
            distanceMeters: draft.distanceTriggerEnabled ? draft.distanceIntervalKilometers * 1_000 : nil,
            timeSeconds: draft.timeTriggerEnabled ? draft.timeIntervalSeconds : nil,
            countdownSeconds: draft.smartPrompts.intervalCountdownToRecoverySeconds ?? 10
        )
    }

    private func sampleKey(_ rule: ATHLTHAudioCoachRule, _ metric: ATHLTHAudioCoachRule.Metric) -> String {
        rule.id.uuidString + ":" + metric.rawValue
    }

    private var sampleMessages: [String: String] {
        let key = PreviewKey(rules: draft.customRules, norwegian: previewNorwegian, cadence: previewCadence)
        return previewMemo.value(for: key) {
            var result: [String: String] = [:]
            for rule in key.rules {
                for metric in rule.selectedMetrics {
                    var copy = rule
                    copy.metric = metric
                    copy.additionalMetrics = nil
                    result[sampleKey(rule, metric)] = ATHLTHAudioCoachGroupPreview.text(
                        group: ATHLTHAudioCoachGroup(name: metric.title, ruleIDs: [copy.id]),
                        rules: [copy], norwegian: key.norwegian, cadence: key.cadence
                    )
                }
            }
            for option in ATHLTHAudioCoachOption.allCases {
                result["option:" + option.rawValue] = ATHLTHAudioCoachGroupPreview.text(
                    group: ATHLTHAudioCoachGroup(name: option.title, optionIDs: [option.rawValue]),
                    rules: [], norwegian: key.norwegian, cadence: key.cadence
                )
            }
            return result
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var gold: Color { ATHLTHPlanDesign.accentInk }
    private var highlightGold: Color { ATHLTHTheme.premiumGold }
    private var ink: Color { ATHLTHPlanDesign.ink }
    private var dim: Color { ATHLTHPlanDesign.secondaryInk }

    private var activeTitle: String {
        guard let selectedProfileName, !selectedProfileName.isEmpty else {
            return draft.standardActivity.map { "Standard · " + $0.title } ?? tr("Standard", "Standard")
        }
        return selectedProfileName
    }

    private var activeMessageCount: Int {
        let muted = Set(draft.coachGroups.filter { !$0.isEnabled }.flatMap(\.ruleIDs))
        return draft.customRules.filter { $0.isEnabled && !muted.contains($0.id) }.count +
        ATHLTHAudioCoachOption.allCases.filter {
            $0 != .customAnnouncements &&
            $0.isActive(in: draft) &&
            $0.isVisible(route: showRouteOptions, structured: showStructuredOptions)
        }.count
    }

    // Standalone commands are not coach groups and must not inflate this count.
    private var visibleGroupCount: Int {
        draft.coachGroups.count
    }

    private var ungroupedRules: [ATHLTHAudioCoachRule] {
        let assigned = Set(draft.coachGroups.flatMap(\.ruleIDs))
        return draft.customRules.filter { !assigned.contains($0.id) }
    }

    private var legacyOptions: [ATHLTHAudioCoachOption] {
        let assigned = Set(draft.coachGroups.flatMap(\.optionIDs))
        // Include every enabled built-in option, including the individual
        // spoken values used by Standard (distance, elapsed time, pace, etc.).
        return ATHLTHAudioCoachOption.allCases.filter {
            $0 != .customAnnouncements &&
            !assigned.contains($0.rawValue) &&
            $0.isVisible(route: showRouteOptions, structured: showStructuredOptions) &&
            $0.isActive(in: draft)
        }
    }

    var body: some View {
        let rulesByID = Dictionary(draft.customRules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let standalone = ungroupedRules
        let options = legacyOptions
        let samples = sampleMessages
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("AUDIO COACH")
                        .font(.caption.weight(.bold))
                        .tracking(2)
                        .foregroundStyle(gold)
                    Text(tr("Your personal voice guidance", "Din personlige stemmeveiledning"))
                        .font(.caption)
                        .foregroundStyle(dim)
                }
                Spacer(minLength: 0)
                Button(action: onShowProfiles) {
                    Image(systemName: "square.3.layers.3d")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .background(ATHLTHTheme.planPaleGold, in: Circle())
                }
                .accessibilityLabel(tr("Coach templates", "Coach-maler"))
                .accessibilityIdentifier("athlth-coach-templates-icon")
                Button(action: onCreateTemplate) {
                    Image(systemName: "plus")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .background(ATHLTHTheme.planPaleGold, in: Circle())
                }
                .accessibilityLabel(tr("New empty template", "Lag ny tom mal"))
                .accessibilityIdentifier("athlth-coach-new-template-icon")
            }

            HStack(spacing: 8) {
                templateNeighbor(previousTemplateName, step: -1)
                Spacer(minLength: 0)
                ZStack {
                    Circle()
                        .stroke(highlightGold.opacity(0.18), lineWidth: 13)
                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [highlightGold.opacity(0.3), highlightGold, highlightGold.opacity(0.7), highlightGold],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round)
                        )
                    Circle()
                        .stroke(ATHLTHTheme.planGoldRule, lineWidth: 0.8)
                        .padding(12)
                    VStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.title2)
                            .foregroundStyle(gold)
                        Text(tr("ACTIVE TEMPLATE", "AKTIV MAL"))
                            .font(.caption2.weight(.bold))
                            .tracking(1.4)
                            .foregroundStyle(dim)
                        Text(activeTitle)
                            .font(.system(size: 24, weight: .medium, design: .serif))
                            .foregroundStyle(ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.72)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                        Text(visibleGroupCount == 1
                             ? tr("1 group", "1 gruppe")
                             : tr("\(visibleGroupCount) groups", "\(visibleGroupCount) grupper"))
                            .font(.caption)
                            .foregroundStyle(dim)
                    }
                }
                .frame(width: 210, height: 210)
                .accessibilityIdentifier("athlth-coach-template-circle")
                .overlay(alignment: .topTrailing) {
                    if isDirty {
                        Circle()
                            .fill(highlightGold)
                            .frame(width: 9, height: 9)
                            .padding(17)
                            .accessibilityLabel(tr("Unsaved changes", "Ulagrede endringer"))
                    }
                }
                Spacer(minLength: 0)
                templateNeighbor(nextTemplateName, step: 1)
            }
            .foregroundStyle(gold)

            HStack {
                Text(tr("COACH GROUPS", "COACH-GRUPPER"))
                    .font(.caption.weight(.bold))
                    .tracking(1.9)
                    .foregroundStyle(gold)
                Spacer()
                Text(tr("\(activeMessageCount) active", "\(activeMessageCount) aktive"))
                    .font(.caption)
                    .foregroundStyle(dim)
            }

            if draft.coachGroups.isEmpty && options.isEmpty && standalone.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text(tr("Make your Coach your own", "Lag din personlige coach"))
                        .font(.headline)
                        .foregroundStyle(ink)
                    Text(tr("Choose a trigger and select what Coach will say together.",
                            "Velg en trigger og hva coachen skal si samlet."))
                        .font(.subheadline)
                        .foregroundStyle(dim)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 20))
            }

            LazyVStack(spacing: 9) {
                if !options.isEmpty || !standalone.isEmpty {
                    builtInCoachGroupCard(options: options, rules: standalone, samples: samples)
                }
                ForEach(draft.coachGroups) { group in
                    coachGroupCard(group, rulesByID: rulesByID, samples: samples)
                }
            }

            HStack(spacing: 10) {
                Button(action: onAddGroup) {
                    Label(tr("Add group", "Legg til gruppe"),
                          systemImage: "plus.circle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.plain)
                .foregroundStyle(ATHLTHTheme.onPremiumAccent)
                .background(highlightGold, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier("athlth-coach-add-group")

                Button(action: onAddGeneralCommand) {
                    Label(tr("Add command", "Legg til kommando"),
                          systemImage: "waveform.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.plain)
                .foregroundStyle(ink)
                .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier("athlth-coach-add-general-command")
            }

            if selectedProfileName == nil {
                Button(action: onResetStandard) {
                    Label(tr("Restore original Standard", "Tilbakestill til opprinnelig Standard"),
                          systemImage: "arrow.counterclockwise")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(dim)
            }
        }
        .alert(
            tr("Rename coach group", "Endre navn på coach-gruppe"),
            isPresented: $showingGroupNameEditor
        ) {
            TextField(tr("Group name", "Gruppenavn"), text: $groupNameInput)
            Button(tr("Save", "Lagre")) {
                saveGroupName()
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(tr("Choose a name that makes sense to you.",
                    "Du bestemmer selv hva gruppen skal hete."))
        }
        .confirmationDialog(
            tr("Delete standalone commands?", "Slette enkeltkommandoer?"),
            isPresented: $confirmingStandaloneDeletion,
            titleVisibility: .visible
        ) {
            Button(tr("Delete all commands", "Slett alle kommandoer"), role: .destructive) {
                let options = legacyOptions
                ATHLTHAudioCoachCommandMoves.removeStandaloneCommands(options: options, draft: &draft)
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(tr("All independent commands shown here will be removed from this draft. Named groups and other templates are not deleted.",
                    "Alle enkeltkommandoene som vises her fjernes fra dette utkastet. Navngitte grupper og andre maler slettes ikke."))
        }
        .accessibilityIdentifier("athlth-audio-coach-circle-overview")
    }

    /// The standard template has enabled commands but no stored named
    /// groups. Keep all of them visible under COACH-GRUPPER, editable in place.
    /// A small circular preview keeps the next and previous saved templates
    /// visible beside the active ring without occupying the full screen.
    private func templateNeighbor(_ name: String?, step: Int) -> some View {
        Button { onSwitchTemplate(step) } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(ATHLTHPlanDesign.selectedSurface)
                    Circle()
                        .stroke(highlightGold.opacity(name == nil ? 0.15 : 0.55), lineWidth: 1.5)
                    Image(systemName: name == nil
                          ? (step < 0 ? "chevron.left" : "chevron.right")
                          : "waveform")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(gold.opacity(name == nil ? 0.45 : 1))
                    Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(gold)
                        .offset(x: step < 0 ? -19 : 19)
                }
                .frame(width: 46, height: 46)
                Text(name ?? " ")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(dim)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.center)
                    .frame(width: 52, height: 26, alignment: .top)
            }
            .frame(width: 52, height: 80)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(name == nil)
        .accessibilityLabel(
            name == nil
                ? tr("No adjacent template", "Ingen mal ved siden av")
                : (step < 0
                    ? tr("Previous template: ", "Forrige mal: ")
                    : tr("Next template: ", "Neste mal: ")) + (name ?? "")
        )
    }

    private func builtInCoachGroupCard(options: [ATHLTHAudioCoachOption], rules: [ATHLTHAudioCoachRule], samples: [String: String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    showingLegacyOptions.toggle()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .foregroundStyle(gold)
                            .frame(width: 34, height: 34)
                            .background(ATHLTHTheme.planPaleGold, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Standalone commands", "Enkeltkommandoer"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ink)
                            Text(tr("\(options.count + rules.count) commands",
                                    "\(options.count + rules.count) kommandoer"))
                                .font(.caption)
                                .foregroundStyle(dim)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: showingLegacyOptions ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(dim)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Menu {
                    Button(tr("Delete all standalone commands", "Slett alle enkeltkommandoer"),
                           systemImage: "trash", role: .destructive) {
                        confirmingStandaloneDeletion = true
                    }
                    .accessibilityIdentifier("athlth-coach-delete-standalone")
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline)
                        .foregroundStyle(dim)
                        .frame(width: 36, height: 44)
                }
                .accessibilityLabel(tr("Standalone command options", "Valg for enkeltkommandoer"))
            }
            if showingLegacyOptions {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(options) { option in
                        optionRow(option, sample: samples["option:" + option.rawValue])
                    }
                    ForEach(rules) { rule in
                        ForEach(rule.selectedMetrics) { metric in
                            commandRow(rule, metric: metric, symbol: "waveform", sample: samples[sampleKey(rule, metric)])
                        }
                    }
                }
                .padding(.top, 10)
            }
        }
        .tint(gold)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(ATHLTHTheme.planGoldRule, lineWidth: 0.8)
        }
        .accessibilityIdentifier("athlth-coach-standard-group")
    }

    private func coachGroupCard(_ group: ATHLTHAudioCoachGroup, rulesByID: [UUID: ATHLTHAudioCoachRule], samples: [String: String]) -> some View {
        let rules = group.ruleIDs.compactMap { rulesByID[$0] }
        let options = group.optionIDs.compactMap(ATHLTHAudioCoachOption.init(rawValue:))
        let spokenValues = rules.reduce(0) { $0 + $1.selectedMetrics.count }
        let expanded = expandedGroups.contains(group.id)
        let displayTrigger = group.trigger ?? rules.first?.trigger
        let displayInterval = group.interval ?? rules.first?.interval
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    // Expanding a group must not animate the entire scroll hierarchy.
                    if expanded { expandedGroups.remove(group.id) }
                    else { expandedGroups.insert(group.id) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .foregroundStyle(group.isEnabled ? gold : dim)
                            .frame(width: 34, height: 34)
                            .background(
                                group.isEnabled
                                    ? ATHLTHPlanDesign.selectedSurface
                                    : Color.gray.opacity(0.12),
                                in: Circle()
                            )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(group.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(group.isEnabled ? ink : dim)
                            Text((displayTrigger?.summary(interval: displayInterval ?? 1) ??
                                  tr("No trigger", "Ingen trigger")) + " · " +
                                 tr("\(spokenValues + options.count) commands",
                                    "\(spokenValues + options.count) kommandoer") +
                                 (group.isEnabled ? "" : tr(" · Paused", " · Av")))

                            .font(.caption)
                            .foregroundStyle(dim)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(dim)
                    }
                    .frame(minHeight: 57)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if !rules.isEmpty || !options.isEmpty {
                    previewButton(title: group.name, identifier: "athlth-coach-preview-group") {
                        previewGroup(group)
                    }
                }
                Menu {
                    Button(
                        group.isEnabled
                            ? tr("Deactivate group", "Deaktiver gruppe")
                            : tr("Activate group", "Aktiver gruppe"),
                        systemImage: group.isEnabled ? "pause.circle" : "play.circle"
                    ) {
                        setGroupEnabled(group.id, to: !group.isEnabled)
                    }
                    .accessibilityIdentifier("athlth-coach-group-toggle")
                    Divider()
                    Button(tr("Edit group trigger", "Endre gruppens trigger"),
                           systemImage: "clock.arrow.circlepath") {
                        onEditGroupTrigger(group.id)
                    }
                    Button(tr("Rename", "Endre navn"), systemImage: "pencil") {
                        editingGroupID = group.id
                        groupNameInput = group.name
                        showingGroupNameEditor = true
                    }
                    Button(tr("Duplicate", "Dupliser"), systemImage: "square.on.square") {
                        duplicateGroup(group)
                    }
                    Button(tr("Move up", "Flytt opp"), systemImage: "arrow.up") {
                        moveGroup(group.id, by: -1)
                    }
                    Button(tr("Move down", "Flytt ned"), systemImage: "arrow.down") {
                        moveGroup(group.id, by: 1)
                    }
                    Button(tr("Delete group and commands", "Slett gruppe og kommandoer"), systemImage: "trash", role: .destructive) {
                        removeGroup(group)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline)
                        .foregroundStyle(dim)
                        .frame(width: 36, height: 44)
                }
                .accessibilityLabel(tr("Group options", "Gruppevalg"))
            }

            if expanded {
                Divider().overlay(ATHLTHTheme.planGoldRule)
                Text(tr("Example messages · values vary during training", "Eksempelmeldinger · verdiene varierer under økten"))
                    .font(.caption2)
                    .foregroundStyle(dim)
                    .padding(.top, 8)
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(rules) { rule in
                        ForEach(rule.selectedMetrics) { metric in
                            commandRow(rule, metric: metric,
                                       symbol: rule.beforeEndSeconds == nil ? "waveform" : "flag",
                                       sample: samples[sampleKey(rule, metric)])
                        }
                    }
                    ForEach(options) { option in
                        optionRow(option, sample: samples["option:" + option.rawValue])
                    }

                    Button { onAddCommand(group.id) } label: {
                        Label(tr("Add command", "Legg til kommando"),
                              systemImage: "plus.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ink)
                    .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 13))
                    .disabled(draft.customRules.count >= 20 &&
                              group.optionIDs.count >= ATHLTHAudioCoachOption.allCases.count)
                    .accessibilityIdentifier("athlth-coach-add-command")
                }
                .padding(.top, 11)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            group.isEnabled ? Color.white : Color.gray.opacity(0.10),
            in: RoundedRectangle(cornerRadius: 20)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(
                    group.isEnabled ? ATHLTHPlanDesign.warmDivider : Color.gray.opacity(0.23),
                    lineWidth: 1
                )
        }
        // Keep the entire card visibly grey, including expanded commands.
        // The overflow menu remains fully interactive for reactivation.
        .opacity(group.isEnabled ? 1 : 0.74)
        .dropDestination(for: String.self) { items, _ in
            guard let item = items.first else { return false }
            return onMoveCommand(item, group.id)
        }
    }

    private func previewButton(
        title: String, identifier: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: "speaker.wave.2")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(gold)
                .frame(width: 34, height: 34)
                .background(ATHLTHTheme.planPaleGold, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Listen to example", "Prøvelytt på eksempel") + ": " + title)
        .accessibilityHint(tr("Uses simulated values", "Bruker eksempelverdier"))
        .accessibilityIdentifier(identifier)
    }

    private func commandRow(
        _ rule: ATHLTHAudioCoachRule, metric: ATHLTHAudioCoachRule.Metric, symbol: String, sample: String?
    ) -> some View {
        HStack(spacing: 4) {
            Button { onEditRule(rule.id) } label: {
                rowLabel(metric.title, symbol: symbol,
                         detail: sample.map { "“" + $0 + "”" } ?? tr("Depends on workout data", "Avhenger av øktdata"))
            }
            .buttonStyle(.plain)
            .draggable("metric:\(rule.id.uuidString):\(metric.rawValue)")
            previewButton(title: metric.title, identifier: "athlth-coach-preview-command-" + metric.rawValue) {
                var copy = rule
                copy.metric = metric
                copy.additionalMetrics = nil
                previewGroup(ATHLTHAudioCoachGroup(name: metric.title, ruleIDs: [copy.id]),
                             rules: [copy])
            }
        }
    }

    private func optionRow(_ option: ATHLTHAudioCoachOption, sample: String?) -> some View {
        HStack(spacing: 4) {
            Button { onEditOption(option) } label: {
                rowLabel(option.title, symbol: option.symbol, detail: sample.map { "“" + $0 + "”" } ?? option.detail(in: draft))
            }
            .buttonStyle(.plain)
            previewButton(title: option.title, identifier: "athlth-coach-preview-option-" + option.rawValue) {
                previewGroup(ATHLTHAudioCoachGroup(name: option.title, optionIDs: [option.rawValue]))
            }
        }
    }

    private func rowLabel(_ title: String, symbol: String, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(gold)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ink)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(dim)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(dim)
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
    }

    /// Keep the group's named commands and cadence intact while muting them.
    /// The shared audio configuration filters rules from disabled groups.
    @MainActor
    private func previewGroup(_ group: ATHLTHAudioCoachGroup, rules: [ATHLTHAudioCoachRule]? = nil) {
        let norwegian: Bool
        switch draft.language {
        case .norwegian: norwegian = true
        case .english: norwegian = false
        case .system:
            norwegian = ["no", "nb", "nn"].contains(
                Locale.current.language.languageCode?.identifier.lowercased() ?? ""
            )
        }
        let text = ATHLTHAudioCoachGroupPreview.text(
            group: group, rules: rules ?? draft.customRules, norwegian: norwegian, cadence: previewCadence
        )
        ATHLTHAudioCoachPreviewSpeaker.shared.speak(
            language: draft.language,
            voiceIdentifier: draft.voiceIdentifier,
            speechRate: draft.speechRate,
            speechVolume: draft.speechVolume,
            duckOtherAudio: draft.duckOtherAudio,
            speechStyle: draft.speechStyle,
            sampleText: text
        )
    }

    private func setGroupEnabled(_ id: UUID, to enabled: Bool) {
        guard let index = draft.coachGroups.firstIndex(where: { $0.id == id }) else {
            return
        }
        guard draft.coachGroups[index].isEnabled != enabled else { return }
        // Never mutate underlying options, phrases, countdowns or intervals.
        // The effective voice configuration suppresses disabled-group cues.
        draft.coachGroups[index].enabled = enabled
    }

    private func saveGroupName() {
        let name = String(groupNameInput.trimmingCharacters(
            in: .whitespacesAndNewlines).prefix(60))
        guard !name.isEmpty else { return }
        guard let editingGroupID,
              let index = draft.coachGroups.firstIndex(where: { $0.id == editingGroupID })
        else { return }
        draft.coachGroups[index].name = name
        groupNameInput = ""
        self.editingGroupID = nil
    }

    private func removeGroup(_ group: ATHLTHAudioCoachGroup) {
        // A rule cannot remain without its group trigger when its group is removed.
        let ids = Set(group.ruleIDs)
        draft.customRules.removeAll { ids.contains($0.id) }
        for rawValue in group.optionIDs {
            if let option = ATHLTHAudioCoachOption(rawValue: rawValue) {
                option.setActive(false, in: &draft)
            }
        }
        draft.coachGroups.removeAll { $0.id == group.id }
        expandedGroups.remove(group.id)
    }

    private func duplicateGroup(_ group: ATHLTHAudioCoachGroup) {
        var copy = ATHLTHAudioCoachGroup(
            name: tr("\(group.name) copy", "\(group.name) kopi"))
        for id in group.ruleIDs where draft.customRules.count < 20 {
            guard var rule = draft.customRules.first(where: { $0.id == id }) else {
                continue
            }
            rule.id = UUID()
            draft.customRules.append(rule)
            copy.ruleIDs.append(rule.id)
        }
        // Built-in options have a single owner. Do not silently attach
        // them to two groups when duplicating an ordinary container.
        copy.trigger = group.trigger
        copy.interval = group.interval
        copy.enabled = group.enabled
        draft.coachGroups.append(copy)
        expandedGroups.insert(copy.id)
    }

    private func moveGroup(_ id: UUID, by delta: Int) {
        guard let index = draft.coachGroups.firstIndex(where: { $0.id == id }),
              draft.coachGroups.indices.contains(index + delta) else { return }
        draft.coachGroups.swapAt(index, index + delta)
    }
}
