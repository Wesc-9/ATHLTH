import SwiftUI

/// What the extras belong to: one part, or a whole interval or format.
enum ATHLTHStepExtrasTarget: Hashable {
    case step(UUID), group(UUID)
}

/// Optional additions to a part of a workout. They live on the same steps as
/// the targets, so saving, sharing and training need nothing new.
enum ATHLTHStepExtras {
    struct Line: Identifiable, Equatable {
        let id: String
        let text: String
        let symbol: String
    }

    static let noteLimit = 400

    private static func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    static func members(of target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        switch target {
        case .step(let id): return blocks.filter { $0.editorDragID == id }
        case .group(let id): return blocks.filter { $0.groupID == id }
        }
    }

    /// The steps a planned effort or a note is written to.
    static func workingSteps(of target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        let steps = members(of: target, in: blocks)
        if case .step = target { return steps }
        return steps.filter { !$0.isRestOrActiveRecovery }
    }

    /// Stage tests are the only measurements that read a series of efforts.
    static func measurements(for target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock]) -> [ATHLTHAssessmentMethod] {
        guard let first = workingSteps(of: target, in: blocks).first else { return [] }
        let available = ATHLTHAssessmentMethod.available(for: first)
        guard case .group = target else { return available }
        return first.groupKind == .intervals
            ? available.filter { $0 == .lactateStep || $0 == .conconiStep } : []
    }

    static func measurement(of target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock]) -> ATHLTHAssessmentMethod? {
        workingSteps(of: target, in: blocks).compactMap(\.assessmentMethod).first
    }

    /// A series is measured as one test over all its efforts.
    static func settingMeasurement(
        _ method: ATHLTHAssessmentMethod?, for target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        var result = blocks
        let working = Set(workingSteps(of: target, in: blocks).map(\.editorDragID))
        let indices = result.indices.filter { working.contains(result[$0].editorDragID) }
        guard let anchor = indices.first else { return blocks }
        if case .step = target {
            result[anchor].assessmentMethod = ATHLTHAssessmentMethod.normalized(method, for: result[anchor])
            if result[anchor].assessmentMethod == nil {
                result[anchor].assessmentScope = nil
            } else if result[anchor].assessmentScope == nil {
                result[anchor].assessmentScope = ATHLTHAssessmentScope()
            }
            return result
        }
        for index in indices {
            result[index].assessmentMethod = nil
            result[index].assessmentScope = nil
        }
        guard let method = ATHLTHAssessmentMethod.normalized(method, for: result[anchor]) else { return result }
        var steps: [UUID] = []
        for index in indices {
            let id = result[index].measurementStepID ?? UUID()
            result[index].measurementStepID = id
            steps.append(id)
        }
        result[anchor].assessmentMethod = method
        result[anchor].assessmentScope = ATHLTHAssessmentScope(area: .chosenSteps, selectedStepIDs: steps)
        return result
    }

    static func settingEffort(
        _ value: Int?, for target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        updating(target, in: blocks) { $0.targetEffortRPE = value.flatMap { (1...10).contains($0) ? $0 : nil } }
    }

    static func settingNote(
        _ value: String, for target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        let note = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(noteLimit))
        return updating(target, in: blocks) { $0.notes = note.isEmpty ? nil : note }
    }

    private static func updating(
        _ target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock],
        _ change: (inout WorkoutTemplateBlock) -> Void
    ) -> [WorkoutTemplateBlock] {
        let working = Set(workingSteps(of: target, in: blocks).map(\.editorDragID))
        return blocks.map { source in
            guard working.contains(source.editorDragID) else { return source }
            var block = source
            change(&block)
            return block
        }
    }

    static func effortText(_ value: Int) -> String {
        let word: String
        switch value {
        case ...2: word = tr("very easy", "veldig lett")
        case 3...4: word = tr("easy", "lett")
        case 5...6: word = tr("moderate", "moderat")
        case 7...8: word = tr("hard", "hardt")
        case 9: word = tr("very hard", "svært hardt")
        default: word = tr("everything you have", "alt du har")
        }
        return "\(value)/10 · " + word
    }

    /// What is switched on, in the order it is offered.
    static func lines(for target: ATHLTHStepExtrasTarget, in blocks: [WorkoutTemplateBlock]) -> [Line] {
        let steps = members(of: target, in: blocks)
        guard let first = workingSteps(of: target, in: blocks).first else { return [] }
        var lines: [Line] = []
        let songs = steps.compactMap(\.spotifyTrack)
        if let song = songs.first {
            let varied = songs.contains { $0.id != song.id }
            lines.append(Line(id: "music", text: varied ? tr("Several songs", "Flere sanger") : song.title,
                              symbol: "music.note"))
        }
        if let song = steps.compactMap(\.spotifySetRestTrack).first {
            lines.append(Line(id: "restMusic", text: tr("Between sets: ", "Mellom sett: ") + song.title,
                              symbol: "music.note"))
        }
        if let method = measurement(of: target, in: blocks) {
            lines.append(Line(id: "measurement", text: method.title, symbol: "chart.xyaxis.line"))
        }
        if first.kind == .run, let effort = first.targetEffortRPE, (1...10).contains(effort) {
            lines.append(Line(id: "effort", text: tr("Planned effort ", "Planlagt innsats ") + effortText(effort),
                              symbol: "gauge.with.dots.needle.50percent"))
        }
        // The run editor already writes out the note of a single run.
        var showsNote = first.kind != .run
        if case .group = target { showsNote = first.groupKind == .intervals }
        if showsNote, let note = first.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            lines.append(Line(id: "note", text: note, symbol: "note.text"))
        }
        return lines
    }
}

/// The extras icon in the top left corner of a workout part, and its sheet.
struct ATHLTHStepExtrasAccess: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @Binding var blocks: [WorkoutTemplateBlock]
    let target: ATHLTHStepExtrasTarget
    var offersMeasurements = true
    @State private var showing = false

    func body(content: Content) -> some View {
        let active = ATHLTHStepExtras.lines(for: target, in: blocks).count
        content
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showing = true
                    } label: {
                        Image(systemName: active > 0 ? "plus.circle.fill" : "plus.circle")
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Extras", norwegian: "Ekstra"))
                    .accessibilityValue(active > 0 ? "\(active)" : "")
                    .accessibilityIdentifier("athlth-step-extras")
                }
            }
            .sheet(isPresented: $showing.keepingPresentedWhenInactive(scenePhase)) {
                ATHLTHStepExtrasSheet(blocks: $blocks, target: target, offersMeasurements: offersMeasurements)
            }
    }
}

/// The active extras in the card itself, so nothing is hidden behind the icon.
struct ATHLTHStepExtrasSummary: View {
    let blocks: [WorkoutTemplateBlock]
    let target: ATHLTHStepExtrasTarget

    var body: some View {
        let lines = ATHLTHStepExtras.lines(for: target, in: blocks)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(lines) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Image(systemName: line.symbol)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(width: 20)
                            .accessibilityHidden(true)
                        Text(line.text)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(3)
                    }
                    .font(.subheadline)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthPlanCard(radius: 16)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("athlth-step-extras-summary")
        }
    }
}

struct ATHLTHStepExtrasSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Binding var blocks: [WorkoutTemplateBlock]
    let target: ATHLTHStepExtrasTarget
    var offersMeasurements = true

    private struct MusicRequest: Identifiable {
        let id = UUID()
        let scopes: [ATHLTHSpotifyMusicScope]
    }

    private struct MusicRow: Identifiable {
        let title: String
        let scope: ATHLTHSpotifyMusicScope
        var id: ATHLTHSpotifyMusicScope { scope }
    }

    @State private var musicRequest: MusicRequest?
    @State private var note = ""
    @State private var noteIsLoaded = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var first: WorkoutTemplateBlock? {
        ATHLTHStepExtras.workingSteps(of: target, in: blocks).first
    }

    private var isGroup: Bool {
        if case .group = target { return true }
        return false
    }

    /// Music chosen for an interval never reaches the rest of the workout.
    private var musicBlocks: Binding<[WorkoutTemplateBlock]> {
        guard case .group(let id) = target else { return $blocks }
        return Binding(
            get: { blocks.filter { $0.groupID == id } },
            set: { edited in
                let changed = Dictionary(edited.map { ($0.editorDragID, $0) }, uniquingKeysWith: { first, _ in first })
                blocks = blocks.map { changed[$0.editorDragID] ?? $0 }
            }
        )
    }

    private var musicRows: [MusicRow] {
        guard let first else { return [] }
        if isGroup {
            guard first.groupKind == .intervals else {
                return [MusicRow(title: tr("The whole format", "Hele formatet"), scope: .everyStep)]
            }
            guard first.resolvedPhase == .main else {
                return [MusicRow(title: tr("The whole interval", "Hele intervallen"), scope: .everyStep)]
            }
            return [MusicRow(title: tr("All efforts", "Alle drag"), scope: .efforts),
                    MusicRow(title: tr("All recoveries", "Alle pauser"), scope: .recoveries)]
        }
        var rows = [MusicRow(title: first.isRestOrActiveRecovery ? tr("In this pause", "I denne pausen")
                                : tr("In this part", "I denne delen"), scope: .step(first.editorDragID))]
        if ATHLTHSpotifyStepSongAssignment.hasSetRests(first) {
            rows.append(MusicRow(title: tr("Between sets", "Mellom sett"), scope: .setRest(first.editorDragID)))
        }
        return rows
    }

    private func choices(for scope: ATHLTHSpotifyMusicScope) -> [ATHLTHSpotifyMusicScope] {
        switch scope {
        case .step:
            guard blocks.count > 1, let first else { return [scope] }
            return [scope, .category(ATHLTHSpotifyStepSongAssignment.section(of: first)), .everyStep]
        case .efforts: return [.efforts, .recoveries, .everyStep]
        case .recoveries: return [.recoveries, .efforts, .everyStep]
        case .setRest, .category, .everyStep: return [scope]
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    musicCard
                    measurementCard
                    effortCard
                    noteCard
                }
                .padding(18)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Extras", "Ekstra"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) {
                        saveNote()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $musicRequest.keepingPresentedItemWhenInactive(scenePhase)) { request in
            ATHLTHSpotifyMusicChooser(blocks: musicBlocks, scopes: request.scopes)
        }
        .onAppear {
            guard !noteIsLoaded else { return }
            note = first?.notes ?? ""
            noteIsLoaded = true
        }
        .task(id: note) {
            // The workout behind the sheet is updated when typing pauses.
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            saveNote()
        }
        .onDisappear { saveNote() }
    }

    private func saveNote() {
        guard noteIsLoaded, let first,
              note.trimmingCharacters(in: .whitespacesAndNewlines)
                != (first.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        blocks = ATHLTHStepExtras.settingNote(note, for: target, in: blocks)
    }

    private func card<Content: View>(
        _ title: String, symbol: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 18)
    }

    private var musicCard: some View {
        card(tr("Music", "Musikk"), symbol: "music.note") {
            ForEach(musicRows) { row in
                let song = ATHLTHSpotifyStepSongAssignment.current(scope: row.scope, in: musicBlocks.wrappedValue)
                HStack(spacing: 10) {
                    Button {
                        musicRequest = MusicRequest(scopes: choices(for: row.scope))
                    } label: {
                        HStack(spacing: 11) {
                            ATHLTHSpotifyArtworkTile(url: song?.artworkURL, size: 40, empty: song == nil)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                Text(song?.title ?? tr("Choose a song or playlist", "Velg sang eller spilleliste"))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if song == nil {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if song != nil {
                        Button {
                            musicBlocks.wrappedValue = ATHLTHSpotifyStepSongAssignment.applying(
                                nil, scope: row.scope, to: musicBlocks.wrappedValue)
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("Remove music", "Fjern musikk") + ": " + row.title)
                    }
                }
            }
        }
    }

    @ViewBuilder private var measurementCard: some View {
        let available = ATHLTHStepExtras.measurements(for: target, in: blocks)
        if offersMeasurements && !available.isEmpty {
            card(tr("Extra measurements", "Ekstramålinger"), symbol: "chart.xyaxis.line") {
                ATHLTHAssessmentMethodPicker(
                    selection: Binding(
                        get: { ATHLTHStepExtras.measurement(of: target, in: blocks) },
                        set: { blocks = ATHLTHStepExtras.settingMeasurement($0, for: target, in: blocks) }
                    ),
                    available: available, showsChoicesDirectly: true
                )
                if case .step(let id) = target,
                   let index = blocks.firstIndex(where: { $0.editorDragID == id }),
                   blocks[index].assessmentMethod != nil {
                    ATHLTHAssessmentScopeEditor(blocks: $blocks, anchorIndex: index)
                } else if isGroup, ATHLTHStepExtras.measurement(of: target, in: blocks) != nil {
                    Text(tr("Each effort is one stage of the test.", "Hvert drag er ett trinn i testen."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        }
    }

    @ViewBuilder private var effortCard: some View {
        if let first, first.kind == .run, !first.isRestOrActiveRecovery {
            card(tr("Planned effort", "Planlagt innsats"), symbol: "gauge.with.dots.needle.50percent") {
                Picker(tr("Planned effort", "Planlagt innsats"), selection: Binding(
                    get: { first.targetEffortRPE ?? 0 },
                    set: { blocks = ATHLTHStepExtras.settingEffort($0 == 0 ? nil : $0, for: target, in: blocks) }
                )) {
                    Text(tr("None", "Ingen")).tag(0)
                    ForEach(1...10, id: \.self) { value in
                        Text(ATHLTHStepExtras.effortText(value)).tag(value)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(ATHLTHTrainDesign.bronze)
                .accessibilityIdentifier("athlth-step-extras-effort")
                Text(isGroup
                    ? tr("How hard every effort should feel.", "Hvor hardt hvert drag skal kjennes.")
                    : tr("How hard this part should feel. A help when pace and heart rate do not fit.",
                         "Hvor hardt delen skal kjennes. En hjelp når tempo og puls ikke passer."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var noteCard: some View {
        if let first, !isGroup || first.groupKind == .intervals {
            card(tr("Note", "Notat"), symbol: "note.text") {
                TextField(isGroup
                    ? tr("Shown with every effort", "Vises på hvert drag")
                    : tr("A reminder for this part", "En huskelapp til denne delen"),
                    text: $note, axis: .vertical)
                    .font(.subheadline)
                    .lineLimit(2...6)
                    .padding(12)
                    .background(ATHLTHPlanDesign.selectedSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("athlth-step-extras-note")
            }
        }
    }
}
