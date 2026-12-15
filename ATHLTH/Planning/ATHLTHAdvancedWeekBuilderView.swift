import SwiftUI

/// The single live UI for Advanced → Week by week. It edits the same
/// dated training-plan draft as Advanced → Day by day; no nested legacy UI.
struct ATHLTHAdvancedWeekBuilderView: View {
    @Environment(\.horizontalSizeClass) private var widthClass
    struct Day: Identifiable {
        let weekday: Int                 // Monday = 1
        let date: Date
        let isRestDay: Bool
        let workouts: [ATHLTHPlanStructuredWorkoutBlueprint]
        let suggestedTitle: String?
        let planned: Bool

        var id: Int { weekday }
        var title: String {
            if isRestDay { return ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag") }
            if let first = workouts.first { return first.title }
            if planned { return suggestedTitle ?? ATHLTHLocalization.choose(english: "Plan workout", norwegian: "Planlegg økt") }
            return ATHLTHLocalization.choose(english: "Not planned", norwegian: "Ikke planlagt")
        }
        var kind: WorkoutKind? { workouts.first?.kind }
        var totalBlocks: Int { workouts.reduce(0) { $0 + $1.blocks.count } }
    }

    @Binding var selectedWeek: Int
    @Binding var selectedDay: Int?
    @Binding var weekCount: Int
    let startDate: Date
    let days: [Day]
    let workoutsPerWeek: [Int]
    let weekSymbols: [[String]]
    let onEditWorkout: (Int, Int) -> Void
    var onSaveQuickWorkout: (Int, String, String, Int) -> Bool = { _, _, _, _ in false }
    var canUndo = false
    var canRedo = false
    var onUndo: () -> Void = {}
    var onRedo: () -> Void = {}
    var onTransferWorkout: (Int, Int, Set<Int>, Bool) -> Bool = { _, _, _, _ in false }
    var onReviewWithCoach: () -> Void = {}
    var onSaveWorkoutToLibrary: (Int, Int) -> Bool = { _, _ in false }
    let onEditBlock: (Int, Int, Int) -> Void
    let onAddExercise: (Int, Int, WorkoutPhaseKind) -> Void
    let onAddWorkout: (Int) -> Void
    let onMarkRest: (Int) -> Void
    let onQuick: (Int, String) -> Void
    let onAddGroup: (Int, [WorkoutTemplateBlock], WorkoutKind) -> Void
    let onCopyWeek: (Int, [Int], Bool) -> Void
    let onMakeRecoveryWeek: (Int) -> Void
    var dragScope = ""
    var onDropItem: (String, Int, Int?, WorkoutPhaseKind?, UUID?) -> Bool = { _, _, _, _, _ in false }
    var onDeleteWorkout: (Int, Int) -> Void = { _, _ in }
    var onDeleteBlock: (Int, Int, UUID) -> Void = { _, _, _ in }
    var onClearDay: (Int) -> Void = { _ in }
    let onSwitchToDayView: () -> Void

    @State private var pendingDeleteAction: (() -> Void)?
    @State private var showingDeleteConfirmation = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var quickEntryDay: Int?
    @State private var quickEntryWeek: Int?
    @State private var quickEntryActivity = "strength"
    @State private var quickEntryTitle = ""
    @State private var quickEntryMinutes = 45
    @State private var quickEntryError = false
    @State private var expandedWorkoutIndexes: Set<Int> = []
    private struct WorkoutTransfer: Identifiable {
        let id = UUID()
        let week: Int
        let day: Int
        let index: Int
        let title: String
        let move: Bool
    }
    @State private var transfer: WorkoutTransfer?
    @State private var transferWeek = 0
    @State private var transferTargets: Set<Int> = []
    @State private var transferError = false
    @State private var librarySaveMessage: String?
    @State private var showingMuscleVolume = false
    @State private var showingWeekReview = false
    @State private var showingStructure = false
    @State private var showingQuickActions = false
    @State private var inlineGroupKind: WorkoutBlockGroupKind?
    @State private var inlineGroupDay: Int?
    @State private var pendingRestReplacementDay: Int?
    @State private var confirmingRestReplacement = false
    @State private var showingCopy = false
    @State private var copyTargets: Set<Int> = []
    @State private var replaceTargets = false
    @State private var templateSourceWeek: Int? = nil
    @State private var pendingRecovery = false
    @State private var pendingRemoveLast = false

    private let ink = ATHLTHTrainDesign.ink
    private let secondary = ATHLTHTrainDesign.secondary
    private let gold = ATHLTHTrainDesign.bronze
    private let paper = ATHLTHTrainDesign.canvas
    private let divider = ATHLTHTrainDesign.rule

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var orderedDays: [Day] { days.sorted { $0.date < $1.date } }
    private var weekStart: Date {
        Calendar.current.date(byAdding: .day, value: selectedWeek * 7,
                              to: Calendar.current.startOfDay(for: startDate)) ?? startDate
    }
    private func weekStart(_ week: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: week * 7,
                              to: Calendar.current.startOfDay(for: startDate)) ?? startDate
    }
    private func weekRange(_ week: Int) -> String {
        let from = weekStart(week)
        let to = Calendar.current.date(byAdding: .day, value: 6, to: from) ?? from
        return from.formatted(.dateTime.day().month(.abbreviated)) + " – " +
            to.formatted(.dateTime.day().month(.abbreviated))
    }
    private var totalWorkouts: Int { workoutsPerWeek.reduce(0, +) }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if widthClass == .regular && !showingStructure && selectedDay != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        overview.frame(minWidth: 290, maxWidth: 440)
                        if let day = orderedDays.first(where: { $0.weekday == selectedDay }) ?? orderedDays.first {
                            detail(day).frame(minWidth: 400, maxWidth: .infinity)
                        }
                    }
                    if let selectedDay, let day = days.first(where: { $0.weekday == selectedDay }) { detail(day) }
                    else { overview }
                }
            } else if let selectedDay, let day = days.first(where: { $0.weekday == selectedDay }) {
                detail(day)
            } else if showingStructure {
                structure
            } else {
                overview
            }
        }
        .frame(maxWidth: widthClass == .regular ? .infinity : ATHLTHPlanDesign.maxContentWidth)
        // Do not crossfade whole day cards; keep a single active surface.
        .animation(nil, value: selectedDay)
        .animation(nil, value: showingStructure)
        .onChange(of: selectedWeek) { _, _ in
            inlineGroupKind = nil
            inlineGroupDay = nil
            quickEntryDay = nil
            expandedWorkoutIndexes.removeAll()
        }
        .onChange(of: selectedDay) { _, newDay in
            if quickEntryDay != newDay { quickEntryDay = nil }
            expandedWorkoutIndexes.removeAll()
            if inlineGroupDay != newDay {
                inlineGroupKind = nil
                inlineGroupDay = nil
            }
        }
        .alert(tr("Remove planned content?", "Slette planlagt innhold?"), isPresented: $showingDeleteConfirmation) {
            Button(tr("Delete", "Slett"), role: .destructive) {
                pendingDeleteAction?()
                pendingDeleteAction = nil
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) { pendingDeleteAction = nil }
        }
        .alert(tr("Workout library", "Øktbibliotek"), isPresented: Binding(
            get: { librarySaveMessage != nil }, set: { if !$0 { librarySaveMessage = nil } }
        )) {
            Button(tr("OK", "OK"), role: .cancel) { librarySaveMessage = nil }
        } message: { Text(librarySaveMessage ?? "") }
        .sheet(item: $transfer.keepingPresentedItemWhenInactive(scenePhase)) { item in
            transferSheet(item)
        }
        .sheet(isPresented: $showingCopy.keepingPresentedWhenInactive(scenePhase)) {
            copySheet
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog(
            tr("Make this a recovery week?", "Gjøre uken til restitusjonsuke?"),
            isPresented: $pendingRecovery, titleVisibility: .visible
        ) {
            Button(tr("Set all days to rest", "Sett alle dagene til hvile"), role: .destructive) {
                onMakeRecoveryWeek(selectedWeek)
            }
        } message: {
            Text(tr("Existing workouts in this week will be replaced by rest days.",
                    "Eksisterende økter i uken blir erstattet med hviledager."))
        }
        .confirmationDialog(
            tr("Shorten the plan?", "Forkorte treningsplanen?"),
            isPresented: $pendingRemoveLast, titleVisibility: .visible
        ) {
            Button(tr("Remove last week", "Fjern siste uke"), role: .destructive) {
                guard weekCount > 1 else { return }
                weekCount -= 1
                selectedWeek = min(selectedWeek, weekCount - 1)
            }
        } message: {
            Text(tr("Any edits in the last week will be excluded from the plan.",
                    "Endringer i den siste uken blir ikke med videre."))
        }
        .confirmationDialog(
            tr("Replace workouts with a rest day?", "Erstatte øktene med en hviledag?"),
            isPresented: $confirmingRestReplacement,
            titleVisibility: .visible
        ) {
            Button(tr("Replace with rest day", "Erstatt med hviledag"),
                   role: .destructive) {
                if let day = pendingRestReplacementDay {
                    onMarkRest(day)
                }
                pendingRestReplacementDay = nil
            }
        } message: {
            Text(tr("The workouts planned for this date will be removed.",
                    "Planlagte økter på denne datoen blir fjernet."))
        }
        .onChange(of: selectedWeek) { _, _ in
            selectedDay = nil
            showingQuickActions = false
        }
        .onChange(of: selectedDay) { _, _ in
            showingQuickActions = false
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("WEEK-BY-WEEK PLAN", "UKE-FOR-UKE-PLAN"))
                    .font(.caption2.weight(.bold))
                    .tracking(1.5)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Spacer()
                historyButtons
                Button(action: onSwitchToDayView) {
                    Text(tr("Switch to daily plan", "Bytt til dagsplan"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(gold)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-plan-switch-to-day")
            }
            weekSummary
            HStack {
                Button { selectedWeek = max(0, selectedWeek - 1) } label: {
                    Image(systemName: "arrow.left")
                        .frame(width: 42, height: 40)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(selectedWeek == 0)
                Spacer()
                VStack(spacing: 3) {
                    Text(tr("Week", "Uke") + " \(selectedWeek + 1) " +
                         tr("of", "av") + " \(weekCount)")
                        .font(.subheadline.weight(.semibold))
                    Text(weekRange(selectedWeek))
                        .font(.caption).foregroundStyle(secondary)
                }
                Spacer()
                Button { selectedWeek = min(weekCount - 1, selectedWeek + 1) } label: {
                    Image(systemName: "arrow.right")
                        .frame(width: 42, height: 40)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(selectedWeek >= weekCount - 1)
            }
            .buttonStyle(.plain)
            .foregroundStyle(gold)
            if widthClass == .regular && selectedDay == nil {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 10) {
                    ForEach(orderedDays) { day in
                        dayRow(day)
                    }
                }
            } else {
                ForEach(orderedDays) { day in
                    dayRow(day)
                }
            }
            weekInsights
            HStack(spacing: 9) {
                Menu {
                    ForEach(orderedDays) { day in
                        Button(day.date.formatted(.dateTime.weekday(.wide).day().month())) {
                            openQuickEntry(day.weekday)
                        }
                    }
                } label: {
                    Label(tr("Add workout", "Legg til økt"), systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(gold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                }
                action(tr("Copy week", "Kopier uke"), icon: "square.on.square") {
                    presentCopy(source: selectedWeek)
                }
            }
            .padding(.top, 2)
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Week tools", "Ukeverktøy"))
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                HStack(spacing: 7) {
                    smallTool(tr("Empty week", "Tøm uke"), "trash", role: .destructive) {
                        pendingRecovery = true
                    }
                    smallTool(tr("Use as template", "Sett som mal"), "square.stack") {
                        templateSourceWeek = selectedWeek
                    }
                    smallTool(tr("Paste template", "Bruk mal"), "doc.on.clipboard") {
                        guard let source = templateSourceWeek else { return }
                        presentCopy(source: source)
                    }
                    smallTool(tr("More weeks", "Flere uker"), "ellipsis") {
                        showingStructure = true
                    }
                }
            }
            .padding(12)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
            Button { showingStructure = true } label: {
                HStack {
                    Label(tr("Full plan structure", "Hele planstrukturen"),
                          systemImage: "calendar")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(gold)
                .padding(12)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
    }

    private var weekSummary: some View {
        let workouts = orderedDays.flatMap(\.workouts)
        let minutes = workouts.reduce(0) { $0 + max(0, $1.durationMinutes) }
        let freeDays = orderedDays.filter { $0.workouts.isEmpty }.count
        let kinds = Dictionary(grouping: workouts, by: \.kind)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("Your training week", "Din treningsuke"))
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(ink)
                Spacer()
                Text(weekRange(selectedWeek)).font(.caption).foregroundStyle(secondary)
            }
            HStack(spacing: 12) {
                summaryMetric("\(workouts.count)", tr("Workouts", "Økter"))
                summaryMetric("\(minutes)", tr("Planned min", "Planlagte min"))
                summaryMetric("\(freeDays)", tr("Free days", "Øktfrie dager"))
            }
            if !workouts.isEmpty {
                Divider()
                ForEach(kinds.keys.sorted { $0.rawValue < $1.rawValue }, id: \.self) { kind in
                    let count = kinds[kind]?.count ?? 0
                    HStack(spacing: 9) {
                        Image(systemName: kind.systemImage).foregroundStyle(gold).frame(width: 22)
                        Text(kind.title).font(.caption.weight(.medium))
                        Spacer()
                        Text("\(Int((Double(count) / Double(workouts.count) * 100).rounded())) %")
                            .font(.caption.monospacedDigit()).foregroundStyle(secondary)
                    }
                }
            }
        }
        .padding(16)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(divider, lineWidth: 0.7).allowsHitTesting(false) }
    }

    @ViewBuilder private var historyButtons: some View {
        if canUndo || canRedo {
            HStack(spacing: 0) {
                if canUndo {
                    Button(action: onUndo) { Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44) }
                        .accessibilityLabel(tr("Undo plan change", "Angre planendring"))
                }
                if canRedo {
                    Button(action: onRedo) { Image(systemName: "arrow.uturn.forward").frame(width: 44, height: 44) }
                        .accessibilityLabel(tr("Redo plan change", "Gjør om planendring"))
                }
            }.buttonStyle(.plain).foregroundStyle(gold)
        }
    }

    private var weekInsights: some View {
        VStack(alignment: .leading, spacing: 12) {
            DisclosureGroup(isExpanded: $showingMuscleVolume) {
                if showingMuscleVolume {
                    let volume = ATHLTHPlanWeekBalanceAdvisor.muscleVolume(workouts:
                        orderedDays.flatMap(\.workouts).map { $0.applying(to: nil) })
                    if volume.setsByMuscle.isEmpty {
                        Text(tr("No comparable strength sets yet.", "Ingen sammenlignbare styrkesett ennå."))
                            .font(.caption).foregroundStyle(secondary)
                    }
                    ForEach(volume.setsByMuscle.keys.sorted(), id: \.self) { muscle in
                        HStack {
                            Text(muscle.capitalized)
                            Spacer()
                            Text("\(volume.setsByMuscle[muscle, default: 0]) " + tr("sets", "sett")).monospacedDigit()
                        }.font(.subheadline)
                    }
                    if !volume.secondarySetsByMuscle.isEmpty {
                        Divider()
                        Text(tr("Secondary muscle involvement", "Indirekte muskelbelastning")).font(.caption.weight(.semibold))
                        ForEach(volume.secondarySetsByMuscle.keys.sorted(), id: \.self) { muscle in
                            HStack {
                                Text(muscle.capitalized)
                                Spacer()
                                Text("\(volume.secondarySetsByMuscle[muscle, default: 0]) " + tr("sets", "sett"))
                            }.font(.caption).foregroundStyle(secondary)
                        }
                    }
                    Text(tr("Planned comparable working sets, not measured fatigue. Muscle totals are not additive. Timed or unknown prescriptions are excluded.", "Planlagte sammenlignbare arbeidssett, ikke målt utmattelse. Muskelverdier skal ikke summeres. Tidsbaserte eller ukjente sett er utelatt."))
                        .font(.caption2).foregroundStyle(secondary)
                }
            } label: {
                Label(tr("Planned muscle volume", "Planlagt muskelbelastning"), systemImage: "figure.strengthtraining.traditional").font(.subheadline.weight(.semibold))
            }
            Divider()
            DisclosureGroup(isExpanded: $showingWeekReview) {
                if showingWeekReview {
                    let week = TrainingPlanWeek(id: UUID(), weekNumber: selectedWeek + 1, title: "", days:
                        orderedDays.enumerated().map { offset, day in
                            TrainingPlanDay(id: UUID(), dayIndex: offset + 1, title: "", sessions: day.workouts.map { $0.applying(to: nil) })
                        })
                    let report = ATHLTHPlanWeekBalanceAdvisor.inspect(week)
                    if report.findings.isEmpty {
                        Text(tr("No scheduling concerns detected by the structural checks. This is not a guarantee of optimal training.", "Ingen merknader i den strukturelle kontrollen. Det er ikke en garanti for optimal trening."))
                            .font(.caption).foregroundStyle(secondary)
                    }
                    ForEach(report.findings) { finding in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(finding.title).font(.subheadline.weight(.semibold))
                            Text(finding.detail).font(.caption).foregroundStyle(secondary)
                        }.padding(.vertical, 4)
                    }
                    Button(action: onReviewWithCoach) {
                        Label(tr("Ask Coach to fill remaining dates", "Be Coach fylle ut resterende dager"), systemImage: "sparkles")
                            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    }.buttonStyle(.plain).foregroundStyle(gold)
                    Text(tr("Your existing plan is not changed without approval.", "Eksisterende plan endres ikke uten godkjenning."))
                        .font(.caption2).foregroundStyle(secondary)
                }
            } label: {
                Label(tr("Review training week", "Vurder treningsuken"), systemImage: "chart.bar.xaxis").font(.subheadline.weight(.semibold))
            }
        }
        .padding(15)
        .foregroundStyle(ink)
        .tint(gold)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func openTransfer(day: Int, index: Int, title: String, move: Bool) {
        transferWeek = selectedWeek
        transferTargets = []
        transferError = false
        transfer = WorkoutTransfer(week: selectedWeek, day: day, index: index, title: title, move: move)
    }

    private func transferSheet(_ item: WorkoutTransfer) -> some View {
        let sourceKey = item.week * 7 + item.day
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(item.title).font(.title2.weight(.semibold))
                    Text(tr("Existing workouts on the selected dates are kept.", "Eksisterende økter på valgte datoer beholdes."))
                        .font(.caption).foregroundStyle(secondary)
                    HStack {
                        Button { transferWeek = max(0, transferWeek - 1) } label: {
                            Image(systemName: "chevron.left").frame(width: 44, height: 44)
                        }.disabled(transferWeek == 0)
                        Spacer()
                        Text(tr("Week", "Uke") + " \(transferWeek + 1) · " + weekRange(transferWeek)).font(.subheadline.weight(.semibold))
                        Spacer()
                        Button { transferWeek = min(weekCount - 1, transferWeek + 1) } label: {
                            Image(systemName: "chevron.right").frame(width: 44, height: 44)
                        }.disabled(transferWeek == weekCount - 1)
                    }.buttonStyle(.plain)
                    ForEach(0..<7, id: \.self) { offset in
                        let date = Calendar.current.date(byAdding: .day, value: offset, to: weekStart(transferWeek)) ?? weekStart(transferWeek)
                        let weekday = (Calendar.current.component(.weekday, from: date) + 5) % 7 + 1
                        let key = transferWeek * 7 + weekday
                        Button {
                            if transferTargets.contains(key) { transferTargets.remove(key) }
                            else if item.move { transferTargets = [key] }
                            else { transferTargets.insert(key) }
                        } label: {
                            HStack {
                                Text(date.formatted(.dateTime.weekday(.wide).day().month()))
                                Spacer()
                                Image(systemName: transferTargets.contains(key) ? "checkmark.circle.fill" : "circle")
                            }.padding(12).frame(minHeight: 48)
                                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain).disabled(key == sourceKey).opacity(key == sourceKey ? 0.4 : 1)
                    }
                    if !item.move && item.week < weekCount - 1 {
                        Button(tr("Repeat on the same weekday in remaining weeks", "Gjenta samme ukedag i resten av planen")) {
                            transferTargets.formUnion(((item.week + 1)..<weekCount).map { $0 * 7 + item.day })
                        }.font(.subheadline).tint(gold)
                    }
                    if transferError {
                        Text(tr("The workout could not be transferred. Refresh the plan and try again.", "Kunne ikke flytte eller kopiere økten. Oppdater planen og prøv igjen."))
                            .font(.caption).foregroundStyle(secondary)
                    }
                }.padding(16)
            }
            .background(ATHLTHPlanDesign.canvas)
            .foregroundStyle(ink)
            .navigationTitle(item.move ? tr("Move workout", "Flytt økt") : tr("Copy workout", "Kopier økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { transfer = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) {
                        guard item.week == selectedWeek else { transferError = true; return }
                        if onTransferWorkout(item.day, item.index, transferTargets, item.move) {
                            transfer = nil
                        } else { transferError = true }
                    }.disabled(transferTargets.isEmpty)
                }
            }.tint(gold)
        }
    }

    private func summaryMetric(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(ink)
            Text(title).font(.caption).foregroundStyle(secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func openQuickEntry(_ day: Int) {
        selectedDay = day
        quickEntryDay = day
        quickEntryWeek = selectedWeek
        quickEntryActivity = "strength"
        quickEntryTitle = ""
        quickEntryMinutes = 45
        quickEntryError = false
        inlineGroupKind = nil
        inlineGroupDay = nil
    }

    private func quickEntry(_ day: Day) -> some View {
        ATHLTHWorkoutDetailsCard(activityTitle: tr("Plan a workout", "Planlegg økt"),
            symbol: "calendar.badge.plus", name: $quickEntryTitle, showsTimingLabel: false) {
            HStack {
                Text(day.date.formatted(.dateTime.weekday(.wide).day().month()))
                    .font(.caption).foregroundStyle(secondary)
                Spacer()
                Button { quickEntryDay = nil } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.buttonStyle(.plain).foregroundStyle(secondary)
            }
            Picker(tr("Activity", "Treningsform"), selection: $quickEntryActivity) {

                Text(tr("Strength", "Styrke")).tag("strength")
                Text(tr("Running", "Løping")).tag("running")
                Text(tr("Walking", "Gåtur")).tag("walking")
                Text(tr("Cycling", "Sykling")).tag("cycling")
                Text("Yoga").tag("yoga")
                Text(tr("Meditation", "Meditasjon")).tag("meditation")
                Text(tr("Stretching", "Uttøying")).tag("stretching")
            }.tint(gold)
            Divider()
            Stepper(value: $quickEntryMinutes, in: 5...180, step: 5) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Estimated duration", "Estimert varighet")).font(.caption).foregroundStyle(secondary)
                    Text("\(quickEntryMinutes) min").font(.headline.monospacedDigit()).foregroundStyle(ink)
                }
            }
            if quickEntryError {
                Text(tr("Could not add this workout. Check the activity and try again.", "Kunne ikke legge til økten. Kontroller treningsformen og prøv igjen."))
                    .font(.caption).foregroundStyle(secondary)
            }
            Button {
                guard quickEntryWeek == selectedWeek, quickEntryDay == day.weekday else { return }
                if onSaveQuickWorkout(day.weekday, quickEntryActivity, quickEntryTitle, quickEntryMinutes) {
                    quickEntryDay = nil
                    quickEntryError = false
                } else { quickEntryError = true }
            } label: {
                Label(tr("Add to plan", "Legg til i planen"), systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
            }.buttonStyle(.borderedProminent).tint(ATHLTHTheme.primaryAction)
            Button {
                quickEntryDay = nil
                onAddWorkout(day.weekday)
            } label: {
                Label(tr("Choose workout or build in detail", "Velg treningsøkt eller bygg i detalj"), systemImage: "slider.horizontal.3")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.plain).foregroundStyle(gold)
        }
    }

    private func dayRow(_ day: Day) -> some View {
        HStack(spacing: 5) {
            Button {
                selectedDay = day.weekday
            } label: {
                HStack(spacing: 8) {
                    VStack(spacing: 5) {
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 11, weight: .semibold))
                        Text(day.date.formatted(.dateTime.day().month(.abbreviated)))
                            .font(.system(size: 9))
                    }
                    .foregroundStyle(secondary)
                    .frame(width: 59)
                    .frame(minHeight: 58)
                    .background(paper.opacity(0.9), in: RoundedRectangle(cornerRadius: 12))

                    Image(systemName: day.isRestDay ? "pause.fill" :
                          (day.kind?.systemImage ?? "plus.circle"))
                        .foregroundStyle(gold)
                        .font(.system(size: 17))
                        .frame(width: 29)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(day.title)
                            .font(.system(size: 13, weight: .semibold, design: .serif))
                            .foregroundStyle(ink)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        Text(day.isRestDay ? tr("Recovery", "Restitusjon") :
                             day.workouts.isEmpty ? tr("Add your workout", "Legg inn økt") :
                             "\(day.workouts.count) " + tr("workouts", "økter") +
                             " · \(day.totalBlocks) " + tr("blocks", "blokker"))
                            .font(.system(size: 10))
                            .foregroundStyle(secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 65, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    selectedDay = day.weekday
                } label: {
                    Label(tr("View day", "Vis dag"), systemImage: "calendar")
                }
                Button {
                    openQuickEntry(day.weekday)
                } label: {
                    Label(tr("Add workout", "Legg til økt"), systemImage: "plus")
                }
                Button {
                    onAddExercise(day.weekday, 0, .main)
                } label: {
                    Label(tr("Add exercise", "Legg til øvelse"), systemImage: "dumbbell")
                }
                if day.isRestDay || !day.workouts.isEmpty {
                    Button(role: .destructive) { onClearDay(day.weekday) } label: {
                        Label(tr("Clear day", "Slett planlegging for dagen"), systemImage: "trash")
                    }
                }
                Button {
                    requestRestDayChange(for: day)
                } label: {
                    Label(day.isRestDay
                          ? tr("Remove rest day", "Fjern hviledag")
                          : tr("Set rest day", "Sett som hviledag"),
                          systemImage: day.isRestDay ? "arrow.uturn.backward" : "moon.stars")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline)
                    .foregroundStyle(secondary)
                    .frame(width: 31, height: 54)
            }
            .accessibilityLabel(tr("Actions for", "Handlinger for") + " " +
                                day.date.formatted(.dateTime.weekday(.wide)))
        }
        .padding(7)
        .dropDestination(for: String.self) { items, _ in
            items.first.map { onDropItem($0, day.weekday, nil, nil, nil) } ?? false
        }
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(divider.opacity(0.36), lineWidth: 0.6)
                .allowsHitTesting(false)
        }
    }

    private func detail(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(day.date.formatted(.dateTime.weekday(.wide).day().month()))
                .font(.subheadline)
                .foregroundStyle(secondary)
            HStack(spacing: 13) {
                Image(systemName: day.isRestDay ? "moon.stars.fill"
                      : (day.kind?.systemImage ?? "calendar.badge.plus"))
                    .font(.title2)
                    .foregroundStyle(gold)
                    .frame(width: 54, height: 54)
                    .background(ATHLTHTrainDesign.paleGold,
                                in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(day.title)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ink)
                    Text(day.isRestDay
                         ? tr("Rest and recovery", "Hvile og restitusjon")
                         : "\(day.workouts.count) " + tr("workouts", "økter"))
                        .font(.footnote)
                        .foregroundStyle(secondary)
                }
                Spacer(minLength: 0)
                historyButtons
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
            if quickEntryDay == day.weekday && quickEntryWeek == selectedWeek {
                quickEntry(day)
            }
            if day.isRestDay || day.workouts.isEmpty {
                if quickEntryDay != day.weekday {
                VStack(alignment: .leading, spacing: 13) {
                    Label(day.isRestDay ? tr("Rest and recovery", "Hvile og restitusjon") :
                          tr("No workouts here yet", "Ingen treningsøkter ennå"),
                          systemImage: day.isRestDay ? "moon.stars" : "calendar.badge.plus")
                        .font(.subheadline.weight(.semibold))
                    if day.isRestDay {
                        Button {
                            onMarkRest(day.weekday)
                        } label: {
                            Label(tr("Remove rest day", "Fjern hviledag"),
                                  systemImage: "arrow.uturn.backward")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(gold)
                    }
                    HStack(spacing: 9) {
                        action(tr("Add workout", "Legg til økt"), icon: "plus") {
                            openQuickEntry(day.weekday)
                        }
                        action(tr("Add exercise", "Legg til øvelse"), icon: "dumbbell") {
                            onAddExercise(day.weekday, 0, .main)
                        }
                    }
                }
                .padding(13)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
                }
            } else {
                ForEach(day.workouts.indices, id: \.self) { workoutIndex in
                    workoutInsertionSlot(day.weekday, boundary: workoutIndex)
                    workoutDetail(day.workouts[workoutIndex], day: day.weekday,
                                  index: workoutIndex)
                }
                workoutInsertionSlot(day.weekday, boundary: day.workouts.count)
                if quickEntryDay != day.weekday {
                    action(tr("Add another workout", "Legg til en økt"), icon: "plus") {
                        openQuickEntry(day.weekday)
                    }
                }
            }
            if !day.isRestDay {
                Button {
                    requestRestDayChange(for: day)
                } label: {
                    Label(tr("Set rest day", "Sett som hviledag"), systemImage: "moon.stars")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(gold)

                DisclosureGroup(isExpanded: $showingQuickActions) {
                    quickActions(day.weekday)
                        .padding(.top, 8)
                } label: {
                    Label(tr("More activities and options", "Flere aktiviteter og valg"),
                          systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ink)
                }
                .padding(13)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                if inlineGroupDay == day.weekday, let selectedGroupKind = inlineGroupKind {
                    ATHLTHPlanInlineGroupComposer(
                        groupKind: selectedGroupKind,
                        onInsert: { blocks, kind in
                            onAddGroup(day.weekday, blocks, kind)
                            self.inlineGroupKind = nil
                            inlineGroupDay = nil
                        },
                        onCancel: {
                            inlineGroupKind = nil
                            inlineGroupDay = nil
                        }
                    )
                }
            }
            HStack(spacing: 9) {
                action(tr("Previous day", "Forrige dag"), icon: "arrow.left") {
                    moveDetail(from: day.weekday, by: -1)
                }
                action(tr("Next day", "Neste dag"), icon: "arrow.right") {
                    moveDetail(from: day.weekday, by: 1)
                }
            }
        }
    }

    private func requestRestDayChange(for day: Day) {
        if day.isRestDay || day.workouts.isEmpty {
            onMarkRest(day.weekday)
        } else {
            pendingRestReplacementDay = day.weekday
            confirmingRestReplacement = true
        }
    }

    private func moveDetail(from weekday: Int, by direction: Int) {
        guard let index = orderedDays.firstIndex(where: { $0.weekday == weekday }),
              orderedDays.indices.contains(index + direction) else {
            selectedDay = nil
            return
        }
        selectedDay = orderedDays[index + direction].weekday
    }

    private func workoutInsertionSlot(_ day: Int, boundary: Int) -> some View {
        ATHLTHPlanInsertionSlot { item in
            guard let drag = ATHLTHPlanDragPayload.decode(item, scope: dragScope), drag.block == nil else { return false }
            return onDropItem(item, day, boundary, nil, nil)
        }
        .padding(.vertical, -5)
    }

    private func workoutDetail(_ workout: ATHLTHPlanStructuredWorkoutBlueprint,
                               day: Int, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(secondary)
                    .frame(width: 28, height: 44)
                    .contentShape(Rectangle())
                    .draggable(ATHLTHPlanDragPayload.encode(scope: dragScope, key: selectedWeek * 7 + day, workout: index)) {
                        ATHLTHPlanDragPreview(title: workout.title, detail: "\(workout.blocks.count) " + tr("blocks", "blokker"), symbol: workout.kind.systemImage)
                    }
                Image(systemName: workout.kind.systemImage).foregroundStyle(gold)
                    .frame(width: 30, height: 30)
                    .background(ATHLTHTrainDesign.paleGold, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(workout.title)
                        .font(.system(size: 17, weight: .semibold, design: .serif))
                    Text("\(workout.durationMinutes) min · " + workout.kind.title)
                        .font(.caption).foregroundStyle(secondary)
                }
                Spacer()
                Menu {
                    Button { onEditWorkout(day, index) } label: {
                        Label(tr("Edit workout", "Rediger treningsøkt"), systemImage: "pencil")
                    }
                    Button { openTransfer(day: day, index: index, title: workout.title, move: true) } label: {
                        Label(tr("Move to another date", "Flytt til en annen dag"), systemImage: "calendar")
                    }
                    Button { openTransfer(day: day, index: index, title: workout.title, move: false) } label: {
                        Label(tr("Copy or repeat workout", "Kopier eller gjenta økt"), systemImage: "square.on.square")
                    }
                    Button {
                        librarySaveMessage = onSaveWorkoutToLibrary(day, index)
                            ? tr("Saved to your workout library.", "Lagret i øktbiblioteket ditt.")
                            : tr("Could not save this workout.", "Kunne ikke lagre treningsøkten.")
                    } label: {
                        Label(tr("Save to library", "Lagre i bibliotek"), systemImage: "bookmark")
                    }
                    Button(role: .destructive) {
                        pendingDeleteAction = { onDeleteWorkout(day, index) }
                        showingDeleteConfirmation = true
                    } label: {
                        Label(tr("Remove from plan", "Fjern fra planen"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(gold)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(tr("Workout actions", "Økthandlinger"))
            }
            .modifier(ATHLTHPlanDropHighlight(insertion: true) { item in
                guard let drag = ATHLTHPlanDragPayload.decode(item, scope: dragScope), drag.block == nil else { return false }
                return onDropItem(item, day, index, nil, nil)
            })
            Button {
                if expandedWorkoutIndexes.contains(index) { expandedWorkoutIndexes.remove(index) }
                else { expandedWorkoutIndexes.insert(index) }
            } label: {
                HStack {
                    Text(tr("Workout details", "Øktinnhold"))
                    Spacer()
                    Image(systemName: expandedWorkoutIndexes.contains(index) ? "chevron.up" : "chevron.down")
                }.font(.caption.weight(.semibold)).frame(minHeight: 44)
            }.buttonStyle(.plain).foregroundStyle(gold)
            if expandedWorkoutIndexes.contains(index) {
            ForEach(ATHLTHWorkoutTimelinePresentation.sections(for: workout.blocks)) { section in
                phase(section, day: day, index: index, workout: workout)
            }
            let existingPhases = Set(ATHLTHWorkoutTimelinePresentation.sections(for: workout.blocks).map(\.phase))
            ForEach([WorkoutPhaseKind.warmup, .main, .cooldown].filter { !existingPhases.contains($0) }, id: \.self) { phase in
                Label(phase.title, systemImage: phase.symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(secondary)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .padding(.horizontal, 8)
                    .background(paper, in: RoundedRectangle(cornerRadius: 9))
                    .modifier(ATHLTHPlanDropHighlight { item in
                        onDropItem(item, day, index, phase, nil)
                    })
            }
            }
        }
        .padding(13)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 17))
    }

    private func phase(_ section: ATHLTHWorkoutTimelinePresentation.Section,
                       day: Int, index: Int,
                       workout: ATHLTHPlanStructuredWorkoutBlueprint) -> some View {
        let phase = section.phase
        let blocks = section.blocks
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: phase.symbol)
                    .foregroundStyle(gold)
                Text(phase.title)
                    .font(.subheadline.weight(.semibold))
                Text("(\(section.activityCount))")
                    .font(.caption).foregroundStyle(secondary)
                Spacer()
                Button { onAddExercise(day, index, phase) } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.semibold))
                        .frame(width: 31, height: 31)
                        .background(paper, in: Circle())
                }
                .foregroundStyle(gold)
                .accessibilityLabel(tr("Add to", "Legg til i") + " " + phase.title)
            }
            .contentShape(Rectangle())
            .modifier(ATHLTHPlanDropHighlight { item in
                onDropItem(item, day, index, phase, nil)
            })
            ForEach(Array(blocks.enumerated()), id: \.element.editorDragID) { pair in
                if let groupID = pair.element.groupID,
                   let groupKind = pair.element.groupKind {
                    if !blocks.prefix(pair.offset).contains(where: {
                        $0.groupID == groupID
                    }) {
                        ATHLTHAdvancedPlanGroupSummaryRow(
                            kind: groupKind,
                            blocks: blocks.filter { $0.groupID == groupID },
                            onEditStep: { blockID in
                                if let sourceIndex = workout.blocks.firstIndex(where: {
                                    $0.editorDragID == blockID
                                }) {
                                    onEditBlock(day, index, sourceIndex)
                                } else {
                                    onEditWorkout(day, index)
                                }
                            }
                        )
                        .draggable(ATHLTHPlanDragPayload.encode(scope: dragScope, key: selectedWeek * 7 + day, workout: index, block: pair.element.editorDragID)) {
                            ATHLTHPlanDragPreview(title: pair.element.title, detail: "\(blocks.filter { $0.groupID == groupID }.count) " + tr("blocks", "blokker"), symbol: "link")
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                pendingDeleteAction = { onDeleteBlock(day, index, pair.element.editorDragID) }
                                showingDeleteConfirmation = true
                            } label: { Label(tr("Delete group", "Slett gruppe"), systemImage: "trash") }
                        }
                        .modifier(ATHLTHPlanDropHighlight(insertion: true) { item in
                            onDropItem(item, day, index, phase, pair.element.editorDragID)
                        })
                    }
                } else {
                Button {
                    // Phase rows are a grouped display of the original
                    // workout. Pass the underlying block index to the editor.
                    if let blockIndex = workout.blocks.firstIndex(where: {
                        $0.editorDragID == pair.element.editorDragID
                    }) {
                        onEditBlock(day, index, blockIndex)
                    } else {
                        onEditWorkout(day, index)
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: pair.element.kind == .rest
                              ? "pause.circle.fill" : pair.element.kind == .exercise
                              ? "dumbbell" : pair.element.kind == .run ? "figure.run" : "leaf")
                            .font(.caption).foregroundStyle(gold)
                            .frame(width: 18)
                        Text(pair.element.title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Text(pair.element.targetText ?? "")
                            .font(.caption).foregroundStyle(secondary)
                            .lineLimit(2).multilineTextAlignment(.trailing)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(secondary)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ink)
                    .padding(10)
                    .frame(minHeight: 44)
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                    .background(pair.element.kind == .rest
                                ? ATHLTHTrainDesign.paleGold.opacity(0.5) : paper.opacity(0.65),
                                in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .draggable(ATHLTHPlanDragPayload.encode(scope: dragScope, key: selectedWeek * 7 + day, workout: index, block: pair.element.editorDragID)) {
                    ATHLTHPlanDragPreview(title: pair.element.title, detail: pair.element.targetText ?? "", symbol: pair.element.kind == .exercise ? "dumbbell" : pair.element.kind == .rest ? "pause.fill" : "figure.run")
                }
                .modifier(ATHLTHPlanDropHighlight(insertion: true) { item in
                    onDropItem(item, day, index, phase, pair.element.editorDragID)
                })
                .contextMenu {
                    Button(role: .destructive) {
                        pendingDeleteAction = { onDeleteBlock(day, index, pair.element.editorDragID) }
                        showingDeleteConfirmation = true
                    } label: { Label(tr("Delete step", "Slett deløkt"), systemImage: "trash") }
                }
                .accessibilityHint(tr(
                    "Edit the duration, pace, intensity or recovery for this step.",
                    "Rediger varighet, tempo, intensitet eller pause for denne deløkten."
                ))
                }
            }
            ATHLTHPlanInsertionSlot { item in
                onDropItem(item, day, index, phase, nil)
            }
            .padding(.vertical, -3)
            action(tr("Add to", "Legg til i") + " " + phase.title, icon: "plus") {
                onAddExercise(day, index, phase)
            }
        }
    }

    private func quickActions(_ weekday: Int) -> some View {
        VStack(spacing: 7) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    quick("running", "figure.run", tr("Running", "Løping"), weekday)
                    quick("walking", "figure.walk", tr("Walking", "Gå"), weekday)
                    quick("cycling", "bicycle", tr("Cycling", "Sykling"), weekday)
                    quick("yoga", "figure.yoga", "Yoga", weekday)
                    quick("meditation", "leaf", tr("Meditation", "Meditasjon"), weekday)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Button { onAddExercise(weekday, 0, .main) } label: {
                        Label(tr("Exercise", "Øvelse"), systemImage: "dumbbell")
                    }
                    Button { onAddWorkout(weekday) } label: {
                        Label(tr("Workout", "Treningsøkt"), systemImage: "list.bullet")
                    }
                    quick("interval", "waveform.path", tr("Interval", "Intervall"), weekday)
                    quick("superset", "link", "Supersett", weekday)
                    quick("rest", "pause.fill", tr("Rest", "Pause"), weekday)
                    Button { onQuick(weekday, "stretching") } label: {
                        Label(tr("Stretching", "Uttøying"), systemImage: "figure.cooldown")
                    }
                }
                .font(.system(size: 10))
                .buttonStyle(.bordered).tint(gold)
            }
        }
    }

    private func quick(_ id: String, _ symbol: String,
                       _ text: String, _ day: Int) -> some View {
        Button {
            if id == "interval" || id == "superset" {
                inlineGroupDay = day
                inlineGroupKind = id == "interval" ? .intervals : .superset
            } else {
                onQuick(day, id)
            }
        } label: {
            Label(text, systemImage: symbol)
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 10).frame(minHeight: 32)
                .background(ATHLTHPlanDesign.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(ink)
    }

    private var structure: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Plan structure", "Planstruktur"))
                        .font(.system(size: 31, weight: .regular, design: .serif))
                        .foregroundStyle(ink)
                    Text(tr("See and edit the whole plan", "Se og rediger hele planen"))
                        .font(.caption).foregroundStyle(secondary)
                }
                Spacer()
                Menu {
                    ForEach(weekCount...52, id: \.self) { count in
                        Button("\(count) " + tr("weeks", "uker")) {
                            weekCount = count
                            selectedWeek = min(selectedWeek, count - 1)
                        }
                    }
                } label: {
                    Text("\(weekCount) " + tr("weeks", "uker"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ink)
                        .padding(10)
                        .background(ATHLTHPlanDesign.surface, in: Capsule())
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(0..<weekCount, id: \.self) { week in
                        Button {
                            selectedWeek = week
                            showingStructure = false
                        } label: {
                            VStack(spacing: 5) {
                                Text(tr("Week", "Uke") + " \(week + 1)")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(weekStart(week).formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.system(size: 9))
                            }
                            .foregroundStyle(week == selectedWeek ? .white : ink)
                            .frame(width: 66, height: 56)
                            .background(week == selectedWeek ? ATHLTHTheme.primaryAction : ATHLTHPlanDesign.surface,
                                        in: RoundedRectangle(cornerRadius: 11))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            ForEach(0..<weekCount, id: \.self) { week in
                Button {
                    selectedWeek = week
                    showingStructure = false
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(tr("Week", "Uke") + " \(week + 1)")
                                .font(.system(size: 17, weight: .semibold, design: .serif))
                            Text(weekRange(week))
                                .font(.system(size: 10)).foregroundStyle(secondary)
                            Spacer(minLength: 0)
                            Text("\(workoutsPerWeek.indices.contains(week) ? workoutsPerWeek[week] : 0) " +
                                 tr("workouts", "økter"))
                                .font(.system(size: 10)).foregroundStyle(gold)
                            Image(systemName: "chevron.right")
                                .font(.caption).foregroundStyle(gold)
                        }
                        HStack(spacing: 4) {
                            ForEach(0..<7, id: \.self) { offset in
                                let date = Calendar.current.date(byAdding: .day, value: offset,
                                                                  to: weekStart(week)) ?? weekStart(week)
                                VStack(spacing: 6) {
                                    Text(date.formatted(.dateTime.weekday(.abbreviated)))
                                        .font(.system(size: 9))
                                    Image(systemName: weekSymbols.indices.contains(week) &&
                                        weekSymbols[week].indices.contains(offset)
                                        ? weekSymbols[week][offset] : "calendar")
                                        .font(.system(size: 13))
                                        .foregroundStyle(gold)
                                }
                                .frame(maxWidth: .infinity, minHeight: 43)
                                .background(paper.opacity(0.85),
                                            in: RoundedRectangle(cornerRadius: 9))
                            }
                        }
                    }
                    .foregroundStyle(ink)
                    .padding(12)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
            Button {
                if weekCount < 52 {
                    weekCount += 1
                    selectedWeek = weekCount - 1
                    showingStructure = false
                }
            } label: {
                Label(tr("Add week", "Legg til uke"), systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(gold.gradient, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 11) {
                Text(tr("Week actions", "Ukehandlinger"))
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                HStack(spacing: 8) {
                    smallTool(tr("Copy week", "Kopier uke"), "square.on.square") {
                        presentCopy(source: selectedWeek)
                    }
                    smallTool(tr("Use template", "Bruk mal"), "doc.on.clipboard") {
                        if let source = templateSourceWeek {
                            presentCopy(source: source)
                        } else {
                            templateSourceWeek = selectedWeek
                        }
                    }
                    smallTool(tr("Remove last", "Fjern siste"), "trash", role: .destructive) {
                        if weekCount > 1 { pendingRemoveLast = true }
                    }
                    smallTool(tr("Recovery week", "Restitusjonsuke"), "leaf") {
                        pendingRecovery = true
                    }
                }
            }
        }
    }

    private func presentCopy(source: Int) {
        guard !showingCopy else { return }
        copyTargets = []
        for index in 0..<weekCount where index != source {
            copyTargets.insert(index)
        }
        replaceTargets = false
        // Remember the source; selectedWeek is restored on the copy sheet's close.
        selectedWeek = source
        showingCopy = true
    }

    private var copySheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("Copy week", "Kopier uke") + " \(selectedWeek + 1)")
                        .font(.system(size: 24, weight: .semibold, design: .serif))
                    Text(tr("Choose which weeks to receive this week's workouts. Individual changes are protected by default.",
                            "Velg ukene som skal få denne ukens økter. Egne tilpasninger beskyttes som standard."))
                        .font(.subheadline).foregroundStyle(secondary)
                    ForEach(0..<weekCount, id: \.self) { index in
                        if index != selectedWeek {
                            Toggle(isOn: Binding(
                                get: { copyTargets.contains(index) },
                                set: { value in
                                    if value { copyTargets.insert(index) }
                                    else { copyTargets.remove(index) }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(tr("Week", "Uke") + " \(index + 1)")
                                    Text(weekRange(index))
                                        .font(.caption).foregroundStyle(secondary)
                                }
                            }
                            .tint(gold)
                            .padding(10)
                            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    Toggle(tr("Replace existing individual workouts",
                              "Erstatt eksisterende individuelle økter"),
                           isOn: $replaceTargets)
                        .tint(gold)
                    Button {
                        let source = selectedWeek
                        let targets = copyTargets.sorted()
                        let replace = replaceTargets
                        showingCopy = false
                        onCopyWeek(source, targets, replace)
                    } label: {
                        Label(tr("Copy to selected weeks", "Kopier til valgte uker"),
                              systemImage: "square.on.square")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(gold.gradient, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .disabled(copyTargets.isEmpty)
                }
                .padding(15)
            }
            .background(paper.ignoresSafeArea())
            .navigationTitle(tr("Copy week", "Kopier uke"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("Done", "Ferdig")) { showingCopy = false }
                }
            }
        }
    }

    private func action(_ title: String, icon: String,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(gold)
                .frame(maxWidth: .infinity, minHeight: 43)
                .background(ATHLTHPlanDesign.surface,
                            in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
    }

    private func smallTool(_ title: String, _ symbol: String,
                           role: ButtonRole? = nil,
                           action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 15)).foregroundStyle(gold)
                Text(title)
                    .font(.system(size: 9))
                    .foregroundStyle(ink)
                    .lineLimit(2).minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, minHeight: 53)
            .background(paper.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

