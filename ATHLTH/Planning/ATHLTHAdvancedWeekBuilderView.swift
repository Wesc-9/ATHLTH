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
            if planned { return suggestedTitle ?? ATHLTHLocalization.choose(english: "Training day", norwegian: "Treningsdag") }
            return ATHLTHLocalization.choose(english: "Free", norwegian: "Fri")
        }
        var kind: WorkoutKind? { workouts.first?.kind }
        /// A day the athlete has chosen for training, with or without content.
        var isTrainingDay: Bool { !isRestDay && (planned || !workouts.isEmpty) }
    }

    @Binding var selectedWeek: Int
    @Binding var weekCount: Int
    let startDate: Date
    let days: [Day]
    let workoutsPerWeek: [Int]
    let weekSymbols: [[String]]
    let onEditWorkout: (Int, Int) -> Void
    var canUndo = false
    var canRedo = false
    var onUndo: () -> Void = {}
    var onRedo: () -> Void = {}
    var onTransferWorkout: (Int, Int, Set<Int>, Bool) -> Bool = { _, _, _, _ in false }
    var onReviewWithCoach: () -> Void = {}
    /// Leaves for the summary before every week has been visited.
    var onFinish: (() -> Void)? = nil
    var onSaveWorkoutToLibrary: (Int, Int) -> Bool = { _, _ in false }
    let onAddExercise: (Int, Int, WorkoutPhaseKind) -> Void
    let onAddWorkout: (Int) -> Void
    let onMarkRest: (Int) -> Void
    let onCopyWeek: (Int, [Int], Bool) -> Void
    let onMakeRecoveryWeek: (Int) -> Void
    var dragScope = ""
    var onDropItem: (String, Int, Int?, WorkoutPhaseKind?, UUID?) -> Bool = { _, _, _, _, _ in false }
    var onDeleteWorkout: (Int, Int) -> Void = { _, _ in }
    var onClearDay: (Int) -> Void = { _ in }

    @State private var pendingDeleteAction: (() -> Void)?
    @State private var showingDeleteConfirmation = false

    @Environment(\.scenePhase) private var scenePhase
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
    @State private var showingWeekInsights = false
    @State private var showingStructure = false
    @State private var openAdvice: String?
    @State private var dismissedAdvice: Set<String> = []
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

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if showingStructure { structure } else { overview }
        }
        .frame(maxWidth: widthClass == .regular ? .infinity : ATHLTHPlanDesign.maxContentWidth)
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
                weekMenu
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
            if widthClass == .regular {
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
            if showingWeekInsights {
                weekInsights
            } else if let weekAdvice {
                adviceRow(weekAdvice)
            }
        }
    }

    private var weekMenu: some View {
        Menu {
            Button { presentCopy(source: selectedWeek) } label: {
                Label(tr("Copy week", "Kopier uke"), systemImage: "square.on.square")
            }
            Button { templateSourceWeek = selectedWeek } label: {
                Label(tr("Set as template", "Sett som mal"), systemImage: "square.stack")
            }
            if let source = templateSourceWeek {
                Button { presentCopy(source: source) } label: {
                    Label(tr("Apply template", "Bruk mal"), systemImage: "doc.on.clipboard")
                }
            }
            Button { showingStructure = true } label: {
                Label(tr("All weeks", "Alle uker"), systemImage: "calendar")
            }
            Button { showingWeekInsights.toggle() } label: {
                Label(tr("Weekly insights", "Ukeinnsikt"), systemImage: "chart.bar.xaxis")
            }
            Button(action: onReviewWithCoach) {
                Label(tr("Ask Coach", "Be Coach hjelpe"), systemImage: "sparkles")
            }
            if let onFinish {
                Button(action: onFinish) {
                    Label(tr("Go to summary", "Gå til sammendrag"), systemImage: "list.bullet.rectangle")
                }
            }
            Button(role: .destructive) { pendingRecovery = true } label: {
                Label(tr("Recovery week", "Restitusjonsuke"), systemImage: "moon.stars")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(gold)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(tr("Week actions", "Ukehandlinger"))
    }

    private var weekSummary: some View {
        let workouts = orderedDays.flatMap(\.workouts)
        let minutes = workouts.reduce(0) { $0 + max(0, $1.durationMinutes) }
        let trainingDays = orderedDays.filter(\.isTrainingDay)
        let filled = trainingDays.filter { !$0.workouts.isEmpty }.count
        let missing = filled < trainingDays.count
        return VStack(alignment: .leading, spacing: 14) {
            Text(tr("Your training week", "Din treningsuke"))
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(ink)
            HStack(spacing: 12) {
                // Until every training day has content, show what is left to fill.
                summaryMetric(missing ? "\(filled) " + tr("of", "av") + " \(trainingDays.count)" : "\(workouts.count)",
                              missing ? tr("Days filled", "Dager fylt ut") : tr("Workouts", "Økter"))
                summaryMetric("\(minutes)", tr("Planned min", "Planlagte min"))
                summaryMetric("\(orderedDays.count - trainingDays.count)", tr("Free days", "Fridager"))
            }
            ATHLTHPlanBars(bars: weekBars)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: PlannedCount(week: selectedWeek, workouts: workouts.count)) { old, new in
            // A small tap when a workout is added, not when the week changes.
            old.week == new.week && new.workouts > old.workouts
        }
        .padding(12)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(divider, lineWidth: 0.7).allowsHitTesting(false) }
    }

    private struct PlannedCount: Equatable {
        let week: Int
        let workouts: Int
    }

    private var weekBars: [ATHLTHPlanBars.Bar] {
        orderedDays.map { day in
            let minutes = day.workouts.reduce(0) { $0 + max(0, $1.durationMinutes) }
            let state: ATHLTHPlanBars.Bar.State = day.isRestDay ? .rest
                : !day.workouts.isEmpty ? .filled : day.isTrainingDay ? .toFill : .free
            return ATHLTHPlanBars.Bar(
                id: day.weekday,
                label: day.date.formatted(.dateTime.weekday(.narrow)),
                spoken: day.date.formatted(.dateTime.weekday(.wide)) + ", " +
                    (state == .filled ? ATHLTHPlanFormat.duration(minutes) : day.title),
                minutes: minutes, state: state)
        }
    }

    /// One thing worth a look in this week, or nothing at all. Running and
    /// strength on the same day is ordinary, so it is only in the full review.
    private var weekAdvice: ATHLTHPlanWeekBalanceAdvisor.Finding? {
        let week = TrainingPlanWeek(id: UUID(), weekNumber: selectedWeek + 1, title: "", days:
            orderedDays.enumerated().map { offset, day in
                TrainingPlanDay(id: UUID(), dayIndex: offset + 1, title: "", sessions: day.workouts.map { workout in
                    PlannedSession(
                        id: UUID(), title: workout.title, kind: workout.kind, scheduledStart: nil,
                        durationMinutes: workout.durationMinutes, targetDistanceKilometers: nil,
                        targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
                })
            })
        return ATHLTHPlanWeekBalanceAdvisor.mostUseful(in: ATHLTHPlanWeekBalanceAdvisor.inspect(week).findings
            .filter { !dismissedAdvice.contains(adviceKey($0)) })
    }

    private func adviceKey(_ finding: ATHLTHPlanWeekBalanceAdvisor.Finding) -> String {
        "\(selectedWeek)-\(finding.id)"
    }

    private func adviceRow(_ finding: ATHLTHPlanWeekBalanceAdvisor.Finding) -> some View {
        let isOpen = openAdvice == adviceKey(finding)
        return HStack(alignment: .top, spacing: 0) {
            Button {
                openAdvice = isOpen ? nil : adviceKey(finding)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lightbulb").font(.subheadline).foregroundStyle(gold).frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(finding.title).font(.subheadline.weight(.medium)).foregroundStyle(ink)
                        if isOpen {
                            Text(finding.detail).font(.caption).foregroundStyle(secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityHint(isOpen ? "" : tr("Shows why", "Viser hvorfor"))
            Button { dismissedAdvice.insert(adviceKey(finding)) } label: {
                Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(tr("Hide advice", "Skjul rådet"))
        }
        .buttonStyle(.plain)
        .padding(.leading, 12)
        .background(ATHLTHTrainDesign.paleGold.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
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

    @ViewBuilder
    private func workoutShape(_ workout: ATHLTHPlanStructuredWorkoutBlueprint) -> some View {
        if let segments = ATHLTHPlanWorkoutShape.segments(for: workout.blocks, kind: workout.kind) {
            ATHLTHPlanWorkoutShapeView(segments: segments).padding(.top, 2)
        }
    }

    private func dayRow(_ day: Day) -> some View {
        HStack(alignment: .top, spacing: 9) {
            VStack(spacing: 4) {
                Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption.weight(.semibold))
                Text(day.date.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.caption2)
            }
            .foregroundStyle(secondary)
            .frame(width: 56)
            .frame(minHeight: 48)
            .background(paper, in: RoundedRectangle(cornerRadius: 10))
            VStack(spacing: 4) {
                if day.workouts.isEmpty {
                    HStack(spacing: 2) {
                        // The whole row offers the same choices as the dots.
                        Menu { addActions(day, index: nil) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: day.isRestDay ? "moon.stars" : "plus.circle")
                                    .foregroundStyle(day.isTrainingDay ? gold : secondary).frame(width: 24)
                                Text(day.title)
                                    .font(.subheadline.weight(day.isTrainingDay ? .semibold : .regular))
                                    .foregroundStyle(day.isTrainingDay ? ink : secondary)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)) + ", " + day.title)
                        .accessibilityHint(tr("Choose what to add", "Velg hva du vil legge til"))
                        dayMenu(day, index: nil)
                    }
                } else {
                    ForEach(day.workouts.indices, id: \.self) { index in
                        let workout = day.workouts[index]
                        HStack(spacing: 3) {
                            Button { onEditWorkout(day.weekday, index) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: ATHLTHUnifiedActivityProfile(blocks: workout.blocks, fallbackKind: workout.kind).displaySymbol)
                                        .foregroundStyle(gold).frame(width: 24)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(workout.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(ink)
                                            .lineLimit(2)
                                        Text(ATHLTHPlanWorkoutRowMetrics.text(for: workout))
                                            .font(.caption2)
                                            .foregroundStyle(secondary)
                                        workoutShape(workout)
                                    }
                                    .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .draggable(ATHLTHPlanDragPayload.encode(scope: dragScope, key: selectedWeek * 7 + day.weekday, workout: index))
                            dayMenu(day, index: index)
                        }
                        .modifier(ATHLTHPlanDropHighlight(insertion: true) { item in
                            guard let drag = ATHLTHPlanDragPayload.decode(item, scope: dragScope), drag.block == nil else { return false }
                            return onDropItem(item, day.weekday, index, nil, nil)
                        })
                    }
                }
            }
        }
        .padding(7)
        .dropDestination(for: String.self) { items, _ in
            items.first.map { onDropItem($0, day.weekday, nil, nil, nil) } ?? false
        }
        .background(ATHLTHPlanDesign.surface.opacity(day.isTrainingDay ? 1 : 0.55),
                    in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(divider.opacity(0.36), lineWidth: 0.6)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func addActions(_ day: Day, index: Int?) -> some View {
        Button { onAddExercise(day.weekday, index ?? 0, .main) } label: {
            Label(tr("Add exercise", "Legg til øvelse"), systemImage: "dumbbell")
        }
        Button { onAddWorkout(day.weekday) } label: {
            Label(tr("Add workout", "Legg til treningsøkt"), systemImage: "plus")
        }
        if day.workouts.isEmpty {
            Button { onEditWorkout(day.weekday, 0) } label: {
                Label(tr("Build it yourself", "Bygg økten selv"), systemImage: "square.and.pencil")
            }
        }
        Button { requestRestDayChange(for: day) } label: {
            Label(day.isRestDay ? tr("Remove rest day", "Fjern hviledag") : tr("Set rest day", "Sett som hviledag"),
                  systemImage: day.isRestDay ? "arrow.uturn.backward" : "moon.stars")
        }
    }

    private func dayMenu(_ day: Day, index: Int?) -> some View {
        Menu {
            addActions(day, index: index)
            if let index, day.workouts.indices.contains(index) {
                let workout = day.workouts[index]
                Button { openTransfer(day: day.weekday, index: index, title: workout.title, move: true) } label: {
                    Label(tr("Move workout", "Flytt økt"), systemImage: "calendar")
                }
                Button { openTransfer(day: day.weekday, index: index, title: workout.title, move: false) } label: {
                    Label(tr("Copy workout", "Kopier økt"), systemImage: "square.on.square")
                }
                Button {
                    librarySaveMessage = onSaveWorkoutToLibrary(day.weekday, index)
                        ? tr("Saved to your workout library.", "Lagret i øktbiblioteket ditt.")
                        : tr("Could not save this workout.", "Kunne ikke lagre treningsøkten.")
                } label: {
                    Label(tr("Save to library", "Lagre i bibliotek"), systemImage: "bookmark")
                }
                Button(role: .destructive) {
                    pendingDeleteAction = { onDeleteWorkout(day.weekday, index) }
                    showingDeleteConfirmation = true
                } label: {
                    Label(tr("Remove workout", "Fjern økt"), systemImage: "trash")
                }
            }
            if day.isRestDay || !day.workouts.isEmpty {
                Button(role: .destructive) { onClearDay(day.weekday) } label: {
                    Label(tr("Clear day", "Tøm dagen"), systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Actions for", "Handlinger for") + " " + day.date.formatted(.dateTime.weekday(.wide)) +
                            (index.flatMap { day.workouts.indices.contains($0) ? " · " + day.workouts[$0].title : nil } ?? ""))
    }

    private func requestRestDayChange(for day: Day) {
        if day.isRestDay || day.workouts.isEmpty {
            onMarkRest(day.weekday)
        } else {
            pendingRestReplacementDay = day.weekday
            confirmingRestReplacement = true
        }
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
                                    .font(.system(size: 10)).minimumScaleFactor(0.8)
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
                                        .font(.system(size: 10)).minimumScaleFactor(0.8)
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

    private func smallTool(_ title: String, _ symbol: String,
                           role: ButtonRole? = nil,
                           action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 15)).foregroundStyle(gold)
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(ink)
                    .lineLimit(2).minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, minHeight: 53)
            .background(paper.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

