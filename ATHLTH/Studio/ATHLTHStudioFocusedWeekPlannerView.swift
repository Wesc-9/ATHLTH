import SwiftUI

/// Browsing weeks is independent of choosing a day. Only an explicit day
/// selection can replace the editor or require a draft decision.
enum ATHLTHStudioDayChangePolicy {
    struct Navigation: Equatable {
        private(set) var selectedDate: Date
        private(set) var displayedWeekDate: Date

        init(date: Date, calendar: Calendar = .current) {
            selectedDate = calendar.startOfDay(for: date)
            displayedWeekDate = selectedDate
        }

        mutating func browseWeek(_ offset: Int, calendar: Calendar = .current) {
            displayedWeekDate = ATHLTHStudioHomeWeek.shiftedWeek(
                from: displayedWeekDate, offset: offset, calendar: calendar)
        }

        mutating func selectDay(_ date: Date, calendar: Calendar = .current) {
            selectedDate = calendar.startOfDay(for: date)
            displayedWeekDate = selectedDate
        }
    }

    struct ActivityCount: Identifiable, Equatable {
        let type: ATHLTHPlannedWorkoutType
        let count: Int
        var id: ATHLTHPlannedWorkoutType { type }
    }

    static func activityCounts(for workouts: [PlannedSession]) -> [ActivityCount] {
        let grouped = Dictionary(grouping: workouts.filter { !$0.isExplicitRestDay },
                                 by: ATHLTHPlannedWorkoutType.from)
        return ATHLTHPlannedWorkoutType.defaultOrder.compactMap { type in
            guard let items = grouped[type], !items.isEmpty else { return nil }
            return ActivityCount(type: type, count: items.count)
        }
    }

    enum Decision: Equatable {
        case unchanged
        case switchImmediately
        case confirmDraft
    }

    /// A time picker changes the clock, never the selected weekday.
    static func timeOnDay(_ time: Date, day: Date, calendar: Calendar = .current) -> Date {
        let clock = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: clock.hour ?? 18,
                             minute: clock.minute ?? 0, second: 0,
                             of: day) ?? calendar.startOfDay(for: day)
    }

    static func addWorkoutTitle(for day: Date, norwegian: Bool, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: norwegian ? "nb_NO" : "en_GB")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
        let formattedDay = formatter.string(from: day)
        return norwegian ? "Legg til økt " + formattedDay : "Add workout on " + formattedDay
    }

    static func decision(
        current: Date,
        proposed: Date,
        hasStartedWorkout: Bool,
        calendar: Calendar = .current
    ) -> Decision {
        guard !calendar.isDate(current, inSameDayAs: proposed) else {
            return .unchanged
        }
        return hasStartedWorkout ? .confirmDraft : .switchImmediately
    }
}

/// Vertical cards are always measured against the height of their actual
/// container, never hard-coded to seven rows taller than the iPad window.
enum ATHLTHStudioWeekRailLayout {
    static let headerHeight: CGFloat = 54
    static let horizontalInset: CGFloat = 9
    static let verticalInset: CGFloat = 9
    static let sectionSpacing: CGFloat = 9
    static let daySpacing: CGFloat = 7

    static func useVerticalRail(width: CGFloat, height: CGFloat) -> Bool {
        width >= 680 && height >= 600
    }

    static func width(in availableWidth: CGFloat) -> CGFloat {
        min(256, max(166, availableWidth * 0.19))
    }

    static func dayHeight(for availableHeight: CGFloat) -> CGFloat {
        let remaining = availableHeight -
            2 * verticalInset - headerHeight - sectionSpacing - 6 * daySpacing
        return min(99, max(44, remaining / 7))
    }

    static func weekNumber(for date: Date, timeZone: TimeZone = .current) -> Int {
        // Always agree with Monday-first weekRange, including around New Year
        // for athletes whose device region is not set to Norway.
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        return calendar.component(.weekOfYear, from: date)
    }
}

/// Focused iPad day planning: week navigation and one reusable iPhone
/// workout builder on the same screen. No modal, parallel workout engine,
/// or implicit completion of saved Health workouts.
struct ATHLTHStudioFocusedWorkoutDraft: Identifiable {
    let context: String
    let activity: ATHLTHPlannedWorkoutType
    let title: String
    let date: Date
    let updatedAt: Date
    let advanced: Bool
    let blockCount: Int
    var id: String { context }
}

struct ATHLTHStudioFocusedWeekPlannerView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @ObservedObject private var catalog = WorkoutTemplateCatalogStore.shared

    let onClose: () -> Void
    @State private var navigation: ATHLTHStudioDayChangePolicy.Navigation
    private var selectedDate: Date { navigation.selectedDate }
    @State private var scheduledTime: Date
    @State private var pendingDate: Date?
    @State private var saveMessage: String?
    @State private var saveSucceeded = false
    @State private var selectedActivity: ATHLTHPlannedWorkoutType?
    @State private var activeDraftContext: String?
    @State private var resumingDraft = false
    @State private var drafts: [ATHLTHStudioFocusedWorkoutDraft] = []
    @State private var exitToOverview = false
    @State private var externalCloseRequest = 0
    @State private var pendingDraftDeletion: ATHLTHStudioFocusedWorkoutDraft?
    // Chosen before entering the same Basic/Advanced editor used on iPhone.
    // The editor still allows switching modes without losing the recipe.

    init(initialDate: Date, onClose: @escaping () -> Void) {
        self.onClose = onClose
        let start = Calendar.current.startOfDay(for: initialDate)
        _navigation = State(initialValue: .init(date: start))
        _scheduledTime = State(initialValue:
            Calendar.current.date(
                bySettingHour: 18, minute: 0, second: 0, of: start
            ) ?? start)
    }

    private func snapshot(for date: Date) -> ATHLTHStudioHomeWeek.Snapshot {
        ATHLTHStudioHomeWeek.make(
            plans: session.trainingPlans,
            standalone: session.standalonePlannedSessions,
            recorded: health.healthDataAvailable && health.hasRequestedAuthorization
                ? health.workouts : [],
            pausedPlanIDs: session.pausedTrainingPlanIDs,
            deactivatedPlanIDs: session.deactivatedTrainingPlanIDs,
            now: date
        )
    }

    private var visibleWeek: ATHLTHStudioHomeWeek.Snapshot {
        snapshot(for: navigation.displayedWeekDate)
    }

    private var editable: Bool {
        HomeWeeklyProgressCalendar.canScheduleStandalone(on: selectedDate)
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                topBar

                if selectedActivity != nil {
                    // The selected day remains in the top bar and workout details.
                    // Give the active workout all remaining workspace height.
                    editorArea
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if ATHLTHStudioWeekRailLayout.useVerticalRail(
                    width: geometry.size.width, height: geometry.size.height
                ) {
                    HStack(spacing: 0) {
                        dayRail
                            .frame(width: ATHLTHStudioWeekRailLayout.width(
                                in: geometry.size.width
                            ))
                        Rectangle()
                            .fill(ATHLTHStudioStyle.outline.opacity(0.7))
                            .frame(width: 1)
                        editorArea
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    VStack(spacing: 0) {
                        // In a short or narrow Stage Manager window, all
                        // seven days wrap into one or two rows. No horizontal
                        // swipe or clipped Sunday card is required.
                        compactDayStrip(width: geometry.size.width)
                        editorArea
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ATHLTHStudioStyle.canvas.ignoresSafeArea())
        .onAppear {
            scheduledTime = settings.defaultPlannedWorkoutStart(on: selectedDate)
            reloadDrafts()
        }
        .task { await favorites.refresh() }
        .confirmationDialog(
            ATHLTHLocalization.choose(english: "Delete draft?", norwegian: "Slette utkast?"),
            isPresented: Binding(get: { pendingDraftDeletion != nil },
                                 set: { if !$0 { pendingDraftDeletion = nil } }),
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(english: "Delete draft", norwegian: "Slett utkast"), role: .destructive) {
                if let draft = pendingDraftDeletion {
                    UserDefaults.standard.removeObject(forKey: WorkoutTemplateBuilderView.checkpointKey(
                        userID: session.profile.userID, context: draft.context))
                    reloadDrafts()
                }
                pendingDraftDeletion = nil
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {
                pendingDraftDeletion = nil
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 13) {
            Button {
                if selectedActivity != nil {
                    exitToOverview = true
                    externalCloseRequest += 1
                } else { onClose() }
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Back to overview", norwegian: "Tilbake til oversikt"
                    ),
                    systemImage: "chevron.left"
                )
            }
            .buttonStyle(.borderless)

            Rectangle()
                .fill(ATHLTHStudioStyle.outline)
                .frame(width: 1, height: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(ATHLTHLocalization.choose(
                    english: "PLAN A WORKOUT", norwegian: "PLANLEGG ØKT"
                ))
                .font(.caption2.weight(.bold))
                .tracking(1.6)
                .foregroundStyle(ATHLTHStudioStyle.gold)
                Text(selectedDate.formatted(
                    .dateTime.weekday(.wide).day().month(.wide)
                ))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHStudioStyle.ink)
            }

            // Week controls live immediately above Monday in the rail,
            // not over the selected-day text or the Inbox edge handle.
            Spacer(minLength: 5)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 66)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) {
            ATHLTHStudioStyle.outline.opacity(0.5).frame(height: 1)
        }
    }

    private var weekNavigationHeader: some View {
        HStack(spacing: 3) {
            VStack(alignment: .leading, spacing: 3) {
                Text(ATHLTHLocalization.choose(
                    english: "Week \(ATHLTHStudioWeekRailLayout.weekNumber(for: navigation.displayedWeekDate))",
                    norwegian: "Uke \(ATHLTHStudioWeekRailLayout.weekNumber(for: navigation.displayedWeekDate))"
                ))
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(ATHLTHStudioStyle.ink)
                Text(weekDateRangeLabel)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ATHLTHStudioStyle.gold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 1)
            Button { changeWeek(-1) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 34, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Previous week", norwegian: "Forrige uke"
            ))
            Button { changeWeek(1) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 34, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Next week", norwegian: "Neste uke"
            ))
        }
        .buttonStyle(.plain)
        .foregroundStyle(ATHLTHStudioStyle.gold)
        .frame(height: ATHLTHStudioWeekRailLayout.headerHeight)
        .accessibilityIdentifier("athlth-ipad-week-rail-navigation")
    }

    private var weekDateRangeLabel: String {
        let range = ATHLTHStudioHomeWeek.weekRange(containing: navigation.displayedWeekDate)
        return range.start.formatted(.dateTime.day()) + "–" +
            range.end.formatted(.dateTime.day().month(.abbreviated))
    }

    private var dayRail: some View {
        GeometryReader { proxy in
            let tileHeight = ATHLTHStudioWeekRailLayout.dayHeight(
                for: proxy.size.height
            )
            VStack(spacing: ATHLTHStudioWeekRailLayout.sectionSpacing) {
                weekNavigationHeader
                VStack(spacing: ATHLTHStudioWeekRailLayout.daySpacing) {
                    ForEach(visibleWeek.days) { day in
                        dayButton(day, compact: false, verticalHeight: tileHeight)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ATHLTHStudioWeekRailLayout.horizontalInset)
            .padding(.vertical, ATHLTHStudioWeekRailLayout.verticalInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(ATHLTHStudioStyle.canvas)
        .accessibilityIdentifier("athlth-ipad-vertical-day-rail")
    }

    private func compactDayStrip(width: CGFloat) -> some View {
        let columnCount = width >= 620 ? 7 : 4
        return VStack(spacing: 5) {
            weekNavigationHeader
                .padding(.horizontal, 12)
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(minimum: 0), spacing: 6),
                    count: columnCount
                ),
                spacing: 6
            ) {
                ForEach(visibleWeek.days) { day in
                    dayButton(day, compact: true)
                }
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 8)
        }
        .background(ATHLTHStudioStyle.canvas)
        .accessibilityIdentifier("athlth-ipad-compact-week-rail")
    }

    private func dayButton(
        _ day: ATHLTHStudioHomeWeek.Day,
        compact: Bool,
        verticalHeight: CGFloat? = nil
    ) -> some View {
        let selected = Calendar.current.isDate(
            selectedDate, inSameDayAs: day.date
        )
        let completedPlanned = day.planned.filter { entry in
            guard let planID = entry.planID else { return false }
            return session.isPlanSessionCompleted(
                planID: planID, sessionID: entry.workout.id,
                healthWorkouts: health.workouts,
                strengthHistory: strength.workoutHistory
            )
        }.count

        return Button {
            if !selected {
                requestDayChange(to: day.date)
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(day.date.formatted(.dateTime.weekday(.wide)))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    Text(day.date.formatted(.dateTime.day()))
                        .font(.headline.weight(.semibold))
                }
                .foregroundStyle(ATHLTHStudioStyle.ink)

                dayStatus(day, completedCount: max(day.recorded.count, completedPlanned))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, compact ? 6 : 12)
            .padding(.vertical, compact ? 9 : 8)
            .frame(
                maxWidth: .infinity,
                minHeight: compact ? 66 : (verticalHeight ?? 78),
                alignment: .leading
            )
            .background(
                selected ? ATHLTHStudioStyle.paper : Color.white,
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        selected ? ATHLTHStudioStyle.gold :
                            ATHLTHStudioStyle.outline.opacity(0.45),
                        lineWidth: selected ? 1.5 : 1
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dayStatus(_ day: ATHLTHStudioHomeWeek.Day, completedCount: Int) -> some View {
        let counts = ATHLTHStudioDayChangePolicy.activityCounts(for: day.planned.map(\.workout))
        return HStack(spacing: 5) {
            if !day.restDays.isEmpty {
                Text(ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag"))
            } else if counts.isEmpty && completedCount == 0 {
                Text(ATHLTHLocalization.choose(english: "Free", norwegian: "Ledig"))
            }
            if !counts.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        ForEach(counts) { item in
                            HStack(spacing: 3) {
                                Image(systemName: item.type.symbol)
                                    .foregroundStyle(ATHLTHStudioStyle.gold)
                                Text("\(item.count)").monospacedDigit()
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(item.type.title): \(item.count)")
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    HStack(spacing: 3) {
                        Image(systemName: counts[0].type.symbol)
                            .foregroundStyle(ATHLTHStudioStyle.gold)
                        Text("\(counts[0].count)").monospacedDigit()
                        if counts.count > 1 {
                            Text("+\(counts.dropFirst().reduce(0) { $0 + $1.count })")
                                .monospacedDigit()
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(counts.map { "\($0.type.title): \($0.count)" }.joined(separator: ", "))
                }
            }
            if completedCount > 0 {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(ATHLTHStudioStyle.gold)
                Text("\(completedCount)").monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private var editorArea: some View {
        if !editable {
            ContentUnavailableView(
                ATHLTHLocalization.choose(
                    english: "Past days are read-only",
                    norwegian: "Tidligere datoer kan ikke redigeres"
                ),
                systemImage: "calendar.badge.clock",
                description: Text(ATHLTHLocalization.choose(
                    english: "Choose today or a future day to schedule a workout.",
                    norwegian: "Velg i dag eller en fremtidig dato for å planlegge en økt."
                ))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                if let saveMessage {
                    Label(saveMessage, systemImage:
                        saveSucceeded ? "checkmark.circle" : "info.circle")
                        .font(.caption)
                        .foregroundStyle(saveSucceeded
                            ? ATHLTHStudioStyle.gold : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                }
                if let selectedActivity {
                    WorkoutTemplateBuilderView(
                        draftContext: activeDraftContext ?? "ipad-focused-day-\(session.profile.userID.uuidString)-\(dateKey)-\(selectedActivity.rawValue)",
                        resumeSavedScratchDraft: resumingDraft,
                        plannedDate: scheduledTime,
                        initialActivity: selectedActivity,
                        onScheduledTimeChanged: {
                            scheduledTime = ATHLTHStudioDayChangePolicy.timeOnDay($0, day: selectedDate)
                        },
                        onAddStandalone: { draft in
                            saveWorkout(draft, for: selectedDate)
                        },
                        onValidateSave: { _ in
                            validateDay()
                        },
                        saveButtonTitle: ATHLTHStudioDayChangePolicy.addWorkoutTitle(
                            for: selectedDate, norwegian: ATHLTHLocalization.isNorwegian
                        ),
                        onCloseInline: { finishEditorClose() },
                        externalCloseRequest: externalCloseRequest,
                        onKeepEditingInline: {
                            pendingDate = nil
                            exitToOverview = false
                        },
                        focusedPlannerDay: selectedDate,
                        draftDestinationDate: pendingDate
                    )
                    .environment(\.athlthStudioFullscreenEditing, true)
                    .id(activeDraftContext ?? "\(dateKey)-\(selectedActivity.rawValue)")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    activitySelection
                }
            }
        }
    }

    /// The iPad-specific choice surface shares the iPhone activity catalog
    /// and opens the existing WorkoutTemplateBuilderView. No second engine
    /// or duplicate draft persistence is introduced by this presentation.
    private var selectedDay: ATHLTHStudioHomeWeek.Day? {
        // The browsed week may not contain the editing date. Never use
        // its snapshot to validate a save or render the selected day.
        let range = ATHLTHStudioHomeWeek.weekRange(containing: navigation.displayedWeekDate)
        let source = selectedDate >= range.start && selectedDate <= range.end
            ? visibleWeek : snapshot(for: selectedDate)
        return source.days.first { Calendar.current.isDate($0.date, inSameDayAs: selectedDate) }
    }

    private var favoriteWorkouts: [PlannedSession] {
        let saved = session.savedWorkoutTemplates.filter {
            favorites.isFavorite(.workout, itemID: $0.id.uuidString)
        }
        let publicRecipes = catalog.entries.filter {
            favorites.isFavorite(.workout, itemID: $0.id.uuidString)
        }.map { $0.plannedSession(useOriginalID: true) }
        let runs = runningLibrary.allTemplates.filter {
            favorites.isFavorite(.workout, itemID: $0.id.uuidString)
        }.map { $0.plannedSession() }
        return (saved + publicRecipes + runs).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var activitySelection: some View {
        ATHLTHStudioWorkoutEntryView(
            date: selectedDate,
            plannedWorkouts: (selectedDay?.planned.map(\.workout) ?? []) +
                (selectedDay?.restDays.map(\.workout) ?? []),
            drafts: drafts,
            favoriteWorkouts: favoriteWorkouts,
            scheduledTime: $scheduledTime,
            onChoose: { type in
                activeDraftContext = "ipad-focused-day-\(session.profile.userID.uuidString)-\(dateKey)-\(type.rawValue)-\(UUID().uuidString)"
                resumingDraft = false
                selectedActivity = type
            },
            onResumeDraft: { draft in
                navigation.selectDay(draft.date)
                scheduledTime = draft.date
                activeDraftContext = draft.context
                resumingDraft = true
                selectedActivity = draft.activity
            },
            onDeleteDraft: { pendingDraftDeletion = $0 },
            onFavorite: { source in
                let previous = scheduledTime
                scheduledTime = settings.defaultPlannedWorkoutStart(on: selectedDate)
                let copy = session.independentScheduledWorkout(from: source, on: scheduledTime)
                _ = saveWorkout(copy, for: selectedDate)
                scheduledTime = previous
            },
            onRestDay: { addRestDay() }
        )
        .onAppear { reloadDrafts() }
    }

    private func reloadDrafts() {
        drafts = WorkoutTemplateBuilderView.focusedDayDrafts(userID: session.profile.userID)
    }

    private func finishEditorClose() {
        if exitToOverview {
            exitToOverview = false
            closeEditor()
            onClose()
        } else if let next = pendingDate {
            switchToDay(next)
        } else {
            closeEditor()
        }
    }

    private func closeEditor() {
        selectedActivity = nil
        activeDraftContext = nil
        resumingDraft = false
        reloadDrafts()
    }

    private func addRestDay() {
        // Never silently replace an existing workout or recorded activity.
        guard editable, let day = selectedDay,
              day.planned.isEmpty, day.restDays.isEmpty, day.recorded.isEmpty else { return }
        var rest = PlannedSession(
            id: UUID(), title: ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag"),
            kind: .recovery, scheduledStart: nil, durationMinutes: nil,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        rest.workoutCategory = "rest_day"
        _ = saveWorkout(rest, for: selectedDate)
    }

    private var dateKey: String {
        // Local calendar date, including timezone: no fixed 24h offsets.
        let components = Calendar.current.dateComponents(
            [.year, .month, .day], from: selectedDate
        )
        return "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }

    private struct PlanDay {
        let id: UUID
        let dayID: UUID
        let version: Int
        let hasRestDay: Bool
    }

    private func matchingPlanDay(for date: Date) -> PlanDay? {
        let calendar = Calendar.current
        let target = calendar.startOfDay(for: date)
        for plan in session.trainingPlans {
            guard let start = plan.startDate else { continue }
            let delta = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: start), to: target
            ).day ?? -1
            guard delta >= 0,
                  plan.weeks.indices.contains(delta / 7),
                  let day = plan.weeks[delta / 7].days.first(where: {
                      $0.dayIndex == delta % 7 + 1
                  }) else { continue }
            return PlanDay(
                id: plan.id, dayID: day.id, version: plan.version,
                hasRestDay: day.sessions.contains(where: \.isExplicitRestDay)
            )
        }
        return nil
    }

    private func validateDay() -> String? {
        if selectedDay?.restDays.isEmpty == false ||
           matchingPlanDay(for: selectedDate)?.hasRestDay == true {
            return ATHLTHLocalization.choose(
                english: "This is a rest day. Remove the rest day in Plan Studio before adding a workout.",
                norwegian: "Dette er en hviledag. Fjern hviledagen i Plan Studio før du legger til en økt."
            )
        }
        return nil
    }

    private func saveWorkout(
        _ proposed: PlannedSession,
        for date: Date
    ) -> Bool {
        guard Calendar.current.startOfDay(for: date) >=
                Calendar.current.startOfDay(for: .now),
              Calendar.current.isDate(date, inSameDayAs: selectedDate)
        else { return false }
        if validateDay() != nil { return false }

        // The shared recipe editor returns a workout without a scheduled date.
        // Use the user's chosen day/time rather than silently saving a
        // template or creating an unintended workout at the current time.
        var workout = proposed
        let calendar = Calendar.current
        let chosenTime = calendar.dateComponents(
            [.hour, .minute, .second], from: scheduledTime
        )
        let when = calendar.date(
            bySettingHour: chosenTime.hour ?? 18,
            minute: chosenTime.minute ?? 0,
            second: chosenTime.second ?? 0,
            of: date
        ) ?? date
        workout.scheduledStart = when

        let saved: Bool
        if let match = matchingPlanDay(for: date) {
            guard !match.hasRestDay else { return false }
            saved = session.savePlanStudioWorkout(
                workout, inPlan: match.id,
                dayID: match.dayID, editingWorkoutID: nil,
                expectedPlanVersion: match.version,
                healthWorkouts: health.workouts,
                strengthHistory: strength.workoutHistory
            )
        } else {
            session.addStandalonePlannedSession(workout)
            saved = session.standalonePlannedSessions.contains {
                $0.id == workout.id && $0.scheduledStart == when
            }
        }

        saveSucceeded = saved
        saveMessage = saved
            ? ATHLTHLocalization.choose(
                english: "Workout saved to the chosen date.",
                norwegian: "Økten er lagret på valgt dato."
            )
            : ATHLTHLocalization.choose(
                english: "The day was changed elsewhere. Your draft is safe; review the plan and try again.",
                norwegian: "Dagen ble endret et annet sted. Utkastet er bevart. Kontroller planen og prøv igjen."
            )
        return saved
    }

    private func changeWeek(_ offset: Int) {
        // Pure browsing: keep the editor, clock, draft and save target.
        navigation.browseWeek(offset)
    }

    /// Do not warn about an unsaved workout before one has been started.
    /// Date/time and Basic/Advanced preferences on the entry screen are
    /// not an authored workout. Only tapping a day enters this path;
    /// week arrows never request a draft confirmation.
    private func requestDayChange(to proposed: Date) {
        let nextDate = Calendar.current.startOfDay(for: proposed)
        switch ATHLTHStudioDayChangePolicy.decision(
            current: selectedDate,
            proposed: nextDate,
            hasStartedWorkout: selectedActivity != nil
        ) {
        case .unchanged:
            return
        case .switchImmediately:
            switchToDay(nextDate)
        case .confirmDraft:
            // The user entered the shared workout builder. Keep its local,
            // date-scoped draft and ask before replacing that editor.
            pendingDate = nextDate
            externalCloseRequest += 1
        }
    }

    private func switchToDay(_ date: Date) {
        navigation.selectDay(date)
        scheduledTime = settings.defaultPlannedWorkoutStart(on: selectedDate)
        pendingDate = nil
        saveMessage = nil
        saveSucceeded = false
        closeEditor()
    }
}
