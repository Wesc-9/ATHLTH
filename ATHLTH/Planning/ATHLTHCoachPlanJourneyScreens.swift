import SwiftUI

/// Presentation-only components for the Coach-created training plan journey.
/// The real data, AI request, validation, draft editor and commit stay in
/// AIProgramBuilderView / AIProgramService; none of these screens fabricate a plan.
struct ATHLTHCoachPlanWelcomeScreen: View {
    var singleWorkout = false
    let onContinue: () -> Void
    private let ink = ATHLTHTrainDesign.ink
    private let muted = ATHLTHTrainDesign.secondary
    private let bronze = ATHLTHTrainDesign.bronze

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { bounds in
                    Image("PlanGoalHero")
                        .resizable()
                        .scaledToFill()
                        .frame(width: bounds.size.width, height: bounds.size.height)
                        .clipped()
                        .accessibilityHidden(true)
                }
                LinearGradient(
                    colors: [.clear, ATHLTHTrainDesign.canvas.opacity(0.15),
                             ATHLTHTrainDesign.canvas],
                    startPoint: .center, endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 9) {
                    Text(tr("MADE FOR YOU", "LAGET FOR DEG"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2.5).foregroundStyle(muted)
                    Text(singleWorkout ? tr("A workout built\nfor you", "En økt laget\nfor deg") : tr("A plan built\nfor you", "En plan bygget\nfor deg"))
                        .font(.system(size: 37, weight: .regular, design: .serif))
                        .tracking(-0.6)
                        .foregroundStyle(ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(tr(
                        singleWorkout ? "Tell ATHLTH Coach about your goals, time and equipment. Review a workout tailored to your choices." : "Tell us about your training, everyday life and preferences. ATHLTH Coach creates a plan you can inspect and change before saving.",
                        singleWorkout ? "Fortell ATHLTH Coach om mål, tid og utstyr. Gjennomgå en økt tilpasset valgene dine." : "Fortell om dine mål, din hverdag og dine preferanser. ATHLTH Coach lager en plan du kan gjennomgå og endre før lagring."
                    ))
                    .font(.system(size: 12.5))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
            .frame(height: 360)
            .clipped()
            .background(ATHLTHTrainDesign.canvas)

            benefit("person.crop.circle", tr("Personal and realistic", "Personlig og realistisk"),
                    tr(singleWorkout ? "Built around your goals, experience and time" : "Built around your goals, experience and availability",
                       singleWorkout ? "Basert på dine mål, erfaring og tilgjengelig tid" : "Basert på dine mål, erfaring og tilgjengelige dager"))
            benefit("chart.line.uptrend.xyaxis", tr("Balanced progression", "Balanse og progresjon"),
                    tr("An appropriate mix of training and recovery",
                       "En god balanse mellom trening og restitusjon"))
            benefit("slider.horizontal.3", tr(singleWorkout ? "Your workout, your choices" : "Your plan, your choices", "Enkel å justere"),
                    tr("Edit individual workouts or ask ATHLTH Coach to regenerate",
                       "Rediger økter selv eller be ATHLTH Coach om et nytt forslag"))

            bronzeButton(tr("Get started", "Kom i gang"), systemImage: "arrow.right",
                         action: onContinue)
        }
    }

    private func benefit(_ symbol: String, _ title: String, _ subtitle: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(bronze)
                .frame(width: 40, height: 40)
                .background(ATHLTHTrainDesign.paleGold.opacity(0.7), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ink)
                Text(subtitle).font(.system(size: 10.5))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 15))
    }
}

struct ATHLTHCoachPlanGeneratingScreen: View {
    var singleWorkout = false
    private let bronze = ATHLTHTrainDesign.bronze
    private let muted = ATHLTHTrainDesign.secondary

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 24)
            Text(singleWorkout ? tr("ATHLTH Coach is finding\nyour workout", "ATHLTH Coach finner\ntreningsøkten din") : tr("ATHLTH Coach is building\nyour plan", "ATHLTH Coach lager\ntreningsplanen din"))
                .font(.system(size: 32, weight: .regular, design: .serif))
                .multilineTextAlignment(.center)
            Text(tr(
                singleWorkout ? "Review the workout before anything is saved." : "Review the plan before anything is saved.",
                singleWorkout ? "Du godkjenner økten før noe lagres." : "Du godkjenner planen før noe lagres."
            ))
                .font(.system(size: 12.5))
                .foregroundStyle(muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 19)

            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: ATHLTHTheme.isMidnight
                            ? [ATHLTHTheme.champagne, ATHLTHTheme.accent.opacity(0.75), .clear]
                            : [Color(red: 0.99, green: 0.92, blue: 0.72),
                               Color(red: 0.79, green: 0.57, blue: 0.29), .clear],
                        center: .center, startRadius: 7, endRadius: 115))
                    .frame(width: 230, height: 230)
                Circle()
                    .strokeBorder(bronze.opacity(0.25), lineWidth: 1)
                    .frame(width: 165, height: 165)
                // Use the canonical ATHLTH identity instead of a generic AI
                // sparkle. Shared mark artwork is also used by onboarding,
                // headers and the Apple Watch, with a lighter stroke here.
                ATHLTHMarkShape()
                    .fill(Color.white.opacity(0.97))
                    .frame(width: 91, height: 67)
                    .accessibilityLabel("ATHLTH")
                    .accessibilityAddTraits(.isImage)
                ProgressView()
                    .tint(bronze)
                    .offset(y: 112)
                    .accessibilityLabel(tr("Generating training plan", "Genererer treningsplan"))
            }
            .frame(height: 248)

            VStack(alignment: .leading, spacing: 14) {
                status("target", singleWorkout ? tr("Goals and available time", "Mål og tilgjengelig tid") : tr("Goals and available days", "Mål og treningsdager"))
                status("dumbbell", singleWorkout ? tr("Exercises and structure", "Øvelser og oppsett") : tr("Workouts and progression", "Økter og progresjon"))
                status("leaf", tr("Recovery", "Restitusjon"))
            }
            .padding(15)
            .background(.white.opacity(0.94), in: RoundedRectangle(cornerRadius: 19))
            .accessibilityLabel(tr("ATHLTH Coach is preparing the draft", "ATHLTH Coach utarbeider planforslaget"))
            Spacer(minLength: 10)
        }
        .frame(maxWidth: .infinity)
    }

    private func status(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: symbol).foregroundStyle(bronze)
                .frame(width: 24)
            Text(title).font(.system(size: 12))
            Spacer()
            // These are the topics Coach considers, not fabricated live
            // milestones. The real indeterminate ProgressView is above.
            Image(systemName: "checkmark")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(bronze.opacity(0.42))
                .accessibilityHidden(true)
        }
    }
}

/// A read-only projection of the ACTUAL validated AI draft.
struct ATHLTHCoachPlanDraftScreen: View {
    let draft: AIProgramDraft
    let startDate: Date
    @Binding var selectedWeek: Int
    var goalAdvice: [String] = []
    var onReviewChoices: (() -> Void)? = nil
    let onEditWorkout: (Int, Int, Int) -> Void

    private struct ExerciseSelection: Identifiable {
        let id = UUID()
        let block: WorkoutTemplateBlock
    }
    @State private var selectedExercise: ExerciseSelection?
    @State private var showingAdvice = false
    private var ink: Color { ATHLTHPlanDesign.ink }
    private var muted: Color { ATHLTHPlanDesign.secondaryInk }
    private var bronze: Color { ATHLTHPlanDesign.accentInk }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var chosenWeek: AIProgramDraftWeek? {
        draft.weeks.first(where: { $0.weekNumber == selectedWeek }) ?? draft.weeks.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            planHeader
            if !goalAdvice.isEmpty || onReviewChoices != nil { coachAdvice }
            weekNavigation
            if let week = chosenWeek {
                weekOverview(week)
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(week.days.sorted(by: {
                        ATHLTHTrainingPlanSchedule.relativeDayIndex(forCalendarWeekday: $0.dayIndex, planStart: startDate) <
                        ATHLTHTrainingPlanSchedule.relativeDayIndex(forCalendarWeekday: $1.dayIndex, planStart: startDate)
                    }), id: \.dayIndex) { day in
                        dayCard(day, week: week.weekNumber)
                    }
                }
            }
            Text(tr("Review the plan before approving. No workouts are scheduled until you confirm.",
                    "Gjennomgå planen før du godkjenner. Ingen økter planlegges før du bekrefter."))
                .font(.footnote).foregroundStyle(muted)
        }
        .sheet(item: $selectedExercise) { selection in
            ATHLTHLinkedExerciseDetailView(block: selection.block)
        }
    }

    private var planHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(tr("ATHLTH COACH · PLAN", "ATHLTH COACH · PLAN"), systemImage: "sparkles")
                .font(.caption.weight(.semibold)).tracking(1.8).foregroundStyle(bronze)
            Text(draft.title)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(ink).accessibilityAddTraits(.isHeader)
            if !draft.summary.isEmpty {
                Text(draft.summary).font(.subheadline).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 0) {
                metric(tr("Weeks", "Uker"), "\(draft.weeks.count)")
                Divider().frame(height: 34)
                metric(tr("Workouts", "Økter"), "\(draft.sessionCount)")
                Divider().frame(height: 34)
                metric(tr("Start", "Start"), startDate.formatted(.dateTime.day().month(.abbreviated)))
            }
            .padding(.vertical, 12)
        }
        .padding(18)
        .athlthPlanCard()
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
                .foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.65)
            Text(label).font(.caption).foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    private var coachAdvice: some View {
        VStack(alignment: .leading, spacing: 12) {
            DisclosureGroup(isExpanded: $showingAdvice) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(goalAdvice.enumerated()), id: \.offset) { item in
                        Text(item.element).font(.subheadline).foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(.top, 8)
            } label: {
                Label(tr("Coach's strategy", "Coachs strategi"), systemImage: "sparkles")
                    .font(.headline).foregroundStyle(ink)
            }.tint(bronze)
            if let onReviewChoices {
                Button(action: onReviewChoices) {
                    HStack {
                        Label(tr("Adjust time, days and goals", "Tilpass tid, dager og mål"), systemImage: "slider.horizontal.3")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(bronze)
                    .frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
        }.padding(16).athlthPlanCard()
    }

    private var weekNavigation: some View {
        HStack {
            Text(tr("Your training weeks", "Dine treningsuker"))
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(ink).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { selectedWeek = max(1, selectedWeek - 1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }.disabled(selectedWeek <= 1)
                .accessibilityLabel(tr("Previous week", "Forrige uke"))
            Text("\(selectedWeek) / \(draft.weeks.count)")
                .font(.subheadline.monospacedDigit()).foregroundStyle(ink)
            Button { selectedWeek = min(draft.weeks.count, selectedWeek + 1) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }.disabled(selectedWeek >= draft.weeks.count)
                .accessibilityLabel(tr("Next week", "Neste uke"))
        }.buttonStyle(.plain).foregroundStyle(bronze)
    }

    private func weekOverview(_ week: AIProgramDraftWeek) -> some View {
        let sessions = week.days.flatMap(\.sessions)
        let workouts = sessions.compactMap(\.authoredWorkout)
        let volume = ATHLTHPlanWeekBalanceAdvisor.muscleVolume(workouts: workouts)
        let minutes = sessions.compactMap(\.durationMinutes)
        let weekStart = Calendar.current.date(byAdding: .day, value: (week.weekNumber - 1) * 7, to: startDate) ?? startDate
        let weekEnd = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(tr("Your training week", "Din treningsuke"))
                    .font(.system(.title3, design: .serif).weight(.semibold)).foregroundStyle(ink)
                Spacer()
                Text(weekStart.formatted(.dateTime.day().month(.abbreviated)) + " – " + weekEnd.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.caption).foregroundStyle(muted)
            }
            HStack(spacing: 0) {
                metric(tr("Workouts", "Økter"), "\(sessions.count)")
                metric(tr("Minutes", "Minutter"), minutes.count == sessions.count ? "\(minutes.reduce(0, +))" : "–")
                metric(tr("Rest days", "Hviledager"), "\(week.days.filter { $0.sessions.isEmpty }.count)")
            }
            if !volume.setsByMuscle.isEmpty || !volume.secondarySetsByMuscle.isEmpty {
                Divider()
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Spacer()
                            Text(tr("Direct", "Direkte")).frame(width: 60, alignment: .trailing)
                            Text(tr("Indirect", "Indirekte")).frame(width: 65, alignment: .trailing)
                        }.font(.caption).foregroundStyle(muted)
                        ForEach(Set(volume.setsByMuscle.keys).union(volume.secondarySetsByMuscle.keys).sorted(), id: \.self) { muscle in
                            HStack {
                                Text(muscle.capitalized)
                                Spacer()
                                Text("\(volume.setsByMuscle[muscle, default: 0])")
                                    .monospacedDigit().frame(width: 60, alignment: .trailing)
                                Text("\(volume.secondarySetsByMuscle[muscle, default: 0])")
                                    .monospacedDigit().frame(width: 65, alignment: .trailing)
                            }.font(.caption).foregroundStyle(ink)
                        }
                        Text(tr("Indirect sets are not equivalent to direct sets. Timed or unknown targets are excluded.",
                                "Indirekte sett er ikke likestilt med direkte sett. Tidsstyrte eller ukjente mål er utelatt."))
                            .font(.caption2).foregroundStyle(muted)
                        if volume.unclassifiedExercises + volume.nonComparableExercises > 0 {
                            Text(tr("Some exercise targets are not included.", "Noen øvelsesmål er ikke medregnet."))
                                .font(.caption2).foregroundStyle(muted)
                        }
                    }.padding(.top, 8)
                } label: {
                    Label(tr("Planned muscle volume", "Planlagt muskelvolum"), systemImage: "chart.bar.xaxis")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                }.tint(bronze)
            }
        }.padding(18).athlthPlanCard()
    }

    private func dayCard(_ day: AIProgramDraftDay, week: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(day.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                    if let date = ATHLTHTrainingPlanSchedule.date(forCalendarWeekday: day.dayIndex, weekNumber: week, planStart: startDate) {
                        Text(date.formatted(.dateTime.day().month(.abbreviated))).font(.caption).foregroundStyle(muted)
                    }
                }
                Spacer()
                if day.sessions.isEmpty {
                    Label(tr("Rest day", "Hviledag"), systemImage: "moon")
                        .font(.caption.weight(.medium)).foregroundStyle(muted)
                }
            }
            ForEach(day.sessions.indices, id: \.self) { index in
                let workout = day.sessions[index]
                Divider()
                Button {
                    onEditWorkout(week, day.dayIndex, index)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: WorkoutKind(rawValue: workout.kind)?.systemImage ?? "figure.run")
                            .font(.headline).foregroundStyle(bronze)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(workout.title).font(.headline).foregroundStyle(ink)
                            Text([
                                workout.authoredWorkout.flatMap {
                                    ATHLTHWorkoutDurationEstimator.previewSeconds(for: $0.resolvedWorkoutBlocks,
                                        defaultActivity: $0.kind == .walking ? .walking : .running)
                                }.map { "\(Int(ceil($0 / 60))) min" } ?? workout.durationMinutes.map { "\($0) min" },
                                workout.visibleExerciseCount == 0 ? nil : "\(workout.visibleExerciseCount) " + tr("exercises", "øvelser")
                            ].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(muted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(bronze)
                    }.frame(minHeight: 52).contentShape(Rectangle())
                }.buttonStyle(.plain)
                .accessibilityHint(tr("Open and edit workout", "Åpne og rediger økten"))
                if let authored = workout.authoredWorkout {
                    workoutContents(authored.resolvedWorkoutBlocks)
                    ATHLTHCoachWorkoutRationale(blocks: authored.resolvedWorkoutBlocks,
                        kind: authored.kind, reason: workout.coachReason)
                        .padding(.horizontal, 5)
                }
            }
        }.padding(14).athlthPlanCard(radius: 16, warm: !day.sessions.isEmpty)
    }

    private func workoutContents(_ blocks: [WorkoutTemplateBlock]) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                    if let rounds = block.groupRounds, let group = block.groupID,
                       index == 0 || blocks[index - 1].groupID != group {
                        Text((block.groupKind?.title ?? tr("Group", "Gruppe")) + " · " +
                             "\(rounds) " + tr("rounds", "runder"))
                            .font(.caption.weight(.semibold)).foregroundStyle(bronze)
                    }
                    if block.kind == .exercise {
                        Button {
                            selectedExercise = ExerciseSelection(block: block)
                        } label: {
                            contentRow(block, opensDetails: true)
                        }
                        .buttonStyle(.plain)
                    } else if !(block.isRestOrActiveRecovery &&
                        (block.groupKind == .circuit || block.groupKind == .superset) &&
                        (block.groupRounds ?? 1) == 1 &&
                        (index + 1 == blocks.count || blocks[index + 1].groupID != block.groupID)) {
                        contentRow(block, opensDetails: false)
                    }
                }
            }
            .padding(.top, 8)
        } label: {
            Label(tr("View workout and exercises", "Se økten og øvelsene"), systemImage: "list.bullet.rectangle")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(bronze)
        }
        .tint(bronze)
        .padding(.horizontal, 5)
        .padding(.vertical, 7)
    }

    private func contentRow(_ block: WorkoutTemplateBlock, opensDetails: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: block.isRestOrActiveRecovery ? "pause.circle" : block.kind.systemImage)
                .foregroundStyle(bronze).frame(width: 23)
            VStack(alignment: .leading, spacing: 3) {
                Text(block.isRestOrActiveRecovery && (block.groupKind == .circuit || block.groupKind == .superset)
                     ? tr("Rest between rounds", "Pause mellom rundene") : block.title)
                    .font(.subheadline.weight(.medium)).foregroundStyle(ink)
                Text([
                    block.setCount.map { "\($0) " + tr("sets", "sett") },
                    block.repetitions.map { "\($0) reps" + block.perSideSuffix },
                    block.durationSeconds.map { ATHLTHWorkoutDurationEstimator.conciseDuration($0) }
                ].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(muted)
            }
            Spacer(minLength: 0)
            if opensDetails {
                Image(systemName: "info.circle").foregroundStyle(bronze)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// Only shown after the existing session store accepts the generated plan.
struct ATHLTHCoachPlanReadyScreen: View {
    let plan: TrainingPlan
    let onOpenPlan: () -> Void

    private let bronze = ATHLTHTrainDesign.bronze
    private let muted = ATHLTHTrainDesign.secondary
    private let ink = ATHLTHTrainDesign.ink

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(spacing: 17) {
            Spacer(minLength: 27)
            ZStack {
                Circle().fill(RadialGradient(
                    colors: ATHLTHTheme.isMidnight
                        ? [ATHLTHTheme.champagne, ATHLTHTheme.accent, .clear]
                        : [Color(red: 1.0, green: 0.94, blue: 0.78),
                           Color(red: 0.75, green: 0.53, blue: 0.27), .clear],
                    center: .center, startRadius: 0, endRadius: 94))
                    .frame(width: 192, height: 192)
                Image(systemName: "checkmark")
                    .font(.system(size: 37, weight: .medium))
                    .foregroundStyle(.white)
            }
            Text(tr("Your plan is ready!", "Planen din er klar!"))
                .font(.system(size: 30, weight: .regular, design: .serif))
                .foregroundStyle(ink)
            Text(tr("The plan has been saved. You can open it and make changes at any time.",
                    "Treningsplanen er lagret. Du kan åpne den og gjøre endringer når du ønsker."))
                .font(.system(size: 12.5))
                .multilineTextAlignment(.center)
                .foregroundStyle(muted)
            VStack(alignment: .leading, spacing: 14) {
                fact("target", tr("Plan", "Plan"), plan.title)
                fact("calendar", tr("Duration", "Varighet"),
                     "\(plan.weeks.count) " + tr("weeks", "uker"))
                fact("dumbbell", tr("Workouts", "Treningsøkter"),
                     "\(plan.weeks.reduce(0) { $0 + $1.days.reduce(0) { $0 + $1.sessions.count } })")
                if let start = plan.startDate {
                    fact("calendar.badge.clock", tr("Start", "Start"),
                         start.formatted(date: .abbreviated, time: .omitted))
                }
            }
            .padding(15)
            .background(.white, in: RoundedRectangle(cornerRadius: 19))
            Spacer(minLength: 16)
            bronzeButton(tr("Open your plan", "Se hele planen"),
                         systemImage: "arrow.right", action: onOpenPlan)
        }
        .frame(maxWidth: .infinity)
    }

    private func fact(_ symbol: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(bronze)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 10)).foregroundStyle(muted)
                Text(value).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ink)
            }
            Spacer()
        }
    }
}

private func bronzeButton(_ title: String, systemImage: String,
                          action: @escaping () -> Void) -> some View {
    Button(action: action) {
        HStack {
            Spacer(minLength: 0)
            Text(title).font(.system(size: 13.5, weight: .semibold))
            Spacer(minLength: 8)
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(
            ATHLTHTrainDesign.bronze,
            in: RoundedRectangle(cornerRadius: 17))
    }
    .buttonStyle(.plain)
}

struct ATHLTHCoachPlanActionDock: View {
    let onRegenerate: () -> Void
    let onApprove: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Button(action: onRegenerate) {
                Label(ATHLTHLocalization.choose(english: "Regenerate", norwegian: "Generer på nytt"), systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
                    .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 1) }
            }.buttonStyle(.plain)
            Button(action: onApprove) {
                Label(ATHLTHLocalization.choose(english: "This plan works for me", norwegian: "Denne planen passer"), systemImage: "arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 15))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(ATHLTHPlanDesign.canvas)
        .overlay(alignment: .top) { Divider() }
    }
}

struct ATHLTHCoachPlanExitDecision: View {
    let singleWorkout: Bool
    let onKeepEditing: () -> Void
    let onDiscard: () -> Void

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.32).ignoresSafeArea().accessibilityHidden(true)
                .onTapGesture {}
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "doc.text")
                        .font(.title2).foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 52, height: 52)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                    Text(singleWorkout ? tr("Leave your workout?", "Forlate økten?") : tr("Leave your plan?", "Forlate treningsplanen?"))
                        .font(.system(.title, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink).accessibilityAddTraits(.isHeader)
                    Text(tr("Your current choices and unsaved draft will be discarded if you close.", "Valgene dine og det ulagrede utkastet forkastes hvis du lukker."))
                        .font(.subheadline).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Button(action: onKeepEditing) {
                        Text(tr("Continue editing", "Fortsett redigering")).font(.headline)
                            .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50)
                            .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                    Button(role: .destructive, action: onDiscard) {
                        Text(tr("Discard and close", "Forkast og lukk")).font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.red).frame(maxWidth: .infinity, minHeight: 48)
                    }.buttonStyle(.plain)
                }.padding(22)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: 400, maxHeight: 430)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 26))
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .padding(24)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("athlth-coach-exit-decision")
        }
    }
}
