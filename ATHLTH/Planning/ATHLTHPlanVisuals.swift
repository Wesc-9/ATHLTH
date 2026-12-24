import SwiftUI

/// Small graphics for the training plan. They show what is planned and never
/// a measured result.
enum ATHLTHPlanFormat {
    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remaining = minutes % 60
        if hours == 0 { return "\(remaining) min" }
        let unit = ATHLTHLocalization.choose(english: "h", norwegian: "t")
        return remaining == 0 ? "\(hours) \(unit)" : "\(hours) \(unit) \(remaining) min"
    }
}

// MARK: Bars

/// One narrow bar per day or week. The height is the planned time.
struct ATHLTHPlanBars: View {
    struct Bar: Identifiable, Equatable {
        enum State: Equatable {
            case filled, toFill, rest, free
        }
        let id: Int
        /// Empty when there is no room for every label.
        let label: String
        let spoken: String
        let minutes: Int
        let state: State
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let bars: [Bar]
    var height: CGFloat = 46
    /// A single short workout should not look like a full week.
    var smallestScale = 60
    var color: Color = ATHLTHTrainDesign.bronze
    var labelColor: Color = ATHLTHTrainDesign.secondary

    private var scale: Int { max(smallestScale, bars.map(\.minutes).max() ?? 0, 1) }

    static func barHeight(minutes: Int, scale: Int, height: CGFloat) -> CGFloat {
        guard minutes > 0, scale > 0 else { return 0 }
        return max(5, height * CGFloat(min(minutes, scale)) / CGFloat(scale))
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: bars.count > 14 ? 2 : 6) {
            ForEach(bars) { bar in
                VStack(spacing: 5) {
                    marker(bar)
                        .frame(maxWidth: 24)
                        .frame(height: height, alignment: .bottom)
                    if bars.contains(where: { !$0.label.isEmpty }) {
                        Text(bar.label.isEmpty ? " " : bar.label)
                            .font(.caption2)
                            .foregroundStyle(labelColor)
                            .fixedSize()
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(bar.spoken)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: bars)
    }

    @ViewBuilder
    private func marker(_ bar: Bar) -> some View {
        switch bar.state {
        case .filled:
            RoundedRectangle(cornerRadius: bars.count > 14 ? 2 : 5)
                .fill(color)
                .frame(height: Self.barHeight(minutes: bar.minutes, scale: scale, height: height))
        case .toFill:
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(color.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(height: 16)
        case .rest:
            Image(systemName: "moon.fill")
                .font(.caption2)
                .foregroundStyle(color.opacity(0.45))
        case .free:
            Capsule()
                .fill(color.opacity(0.18))
                .frame(height: 3)
        }
    }
}

/// How the planned time develops from week to week.
struct ATHLTHPlanWeeksTrend: View {
    let minutes: [Int]
    var color: Color = ATHLTHTrainDesign.bronze
    var textColor: Color = ATHLTHPlanDesign.secondaryInk
    var height: CGFloat = 52

    static func isUseful(_ minutes: [Int]) -> Bool {
        minutes.count > 1 && minutes.contains { $0 > 0 }
    }

    /// At most about eight labels, always with the first and the last week.
    static func showsLabel(week index: Int, of count: Int) -> Bool {
        guard count > 12 else { return true }
        let step = Int((Double(count) / 6).rounded(.up))
        return index == 0 || index == count - 1 || (index + 1).isMultiple(of: step) && count - 1 - index >= step / 2 + 1
    }

    static func caption(_ minutes: [Int]) -> String {
        guard let most = minutes.max(), most > 0, let week = minutes.firstIndex(of: most) else { return "" }
        if minutes.allSatisfy({ $0 == most }) {
            return ATHLTHLocalization.choose(
                english: "The same training time every week · \(ATHLTHPlanFormat.duration(most))",
                norwegian: "Lik treningstid hver uke · \(ATHLTHPlanFormat.duration(most))")
        }
        return ATHLTHLocalization.choose(
            english: "Most training in week \(week + 1) · \(ATHLTHPlanFormat.duration(most))",
            norwegian: "Mest trening i uke \(week + 1) · \(ATHLTHPlanFormat.duration(most))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ATHLTHPlanBars(
                bars: minutes.enumerated().map { index, value in
                    ATHLTHPlanBars.Bar(
                        id: index,
                        label: Self.showsLabel(week: index, of: minutes.count) ? "\(index + 1)" : "",
                        spoken: ATHLTHLocalization.choose(english: "Week", norwegian: "Uke") +
                            " \(index + 1), " + ATHLTHPlanFormat.duration(value),
                        minutes: value,
                        state: value > 0 ? .filled : .free)
                },
                height: height, color: color, labelColor: textColor)
            Text(Self.caption(minutes))
                .font(.caption)
                .foregroundStyle(textColor)
        }
    }
}

// MARK: The shape of a workout

/// The order, length and kind of every step in a cardio workout. The height
/// follows the target the step has. Without a target it follows the kind of
/// step: rest, warm-up, steady or interval.
enum ATHLTHPlanWorkoutShape {
    struct Segment: Equatable {
        var seconds: Double
        let effort: Double
    }

    /// Nil when a step has no known length, so nothing is made up.
    static func segments(for blocks: [WorkoutTemplateBlock], kind: WorkoutKind) -> [Segment]? {
        guard !blocks.isEmpty, !blocks.exceedsExecutionLimit else { return nil }
        let steps = blocks.expandedForExecution()
        // Sets and repetitions are already described by the number of exercises.
        guard steps.contains(where: { $0.kind == .run && !$0.isRestOrActiveRecovery }),
              !steps.contains(where: { $0.executionGroupKind?.usesGroupClock == true }) else { return nil }
        let activity: WorkoutCardioActivity = kind == .walking ? .walking : .running
        var result: [Segment] = []
        for (index, step) in steps.enumerated() {
            // Written guidance takes no time.
            if step.kind == .note && step.durationSeconds == nil { continue }
            guard let length = seconds(of: step, activity: activity) else { return nil }
            guard length > 0 else { continue }
            let besidePause = isPause(steps, index - 1) || isPause(steps, index + 1)
            let level = effort(of: step, besidePause: besidePause)
            // Hard efforts in a row stay separate, so that each one can be seen.
            if let last = result.indices.last, result[last].effort == level, level < 0.8 {
                result[last].seconds += length
            } else {
                result.append(Segment(seconds: length, effort: level))
            }
        }
        return (1...120).contains(result.count) ? result : nil
    }

    private static func isPause(_ steps: [WorkoutTemplateBlock], _ index: Int) -> Bool {
        steps.indices.contains(index) &&
            (steps[index].isRestOrActiveRecovery || steps[index].resolvedPhase == .recovery)
    }

    private static func seconds(of step: WorkoutTemplateBlock, activity: WorkoutCardioActivity) -> Double? {
        if let time = step.durationSeconds {
            return time.isFinite && time >= 0 ? time : nil
        }
        guard step.kind == .run || step.kind == .exercise else { return nil }
        return ATHLTHWorkoutDurationEstimator.previewSeconds(forExpandedSteps: [step], defaultActivity: activity)
    }

    static func effort(of step: WorkoutTemplateBlock, besidePause: Bool) -> Double {
        if step.kind == .rest { return 0.14 }
        if step.isActiveRecovery || step.resolvedPhase == .recovery { return 0.26 }
        if let rpe = step.targetEffortRPE, (1...10).contains(rpe) { return 0.2 + 0.08 * Double(rpe) }
        if let zone = step.targetHeartRateZone, (1...5).contains(zone) {
            return [0.32, 0.45, 0.62, 0.84, 1][zone - 1]
        }
        let percents = [step.targetHeartRatePercentMin, step.targetHeartRatePercentMax].compactMap { $0 }
            .filter { (30...100).contains($0) }
        if !percents.isEmpty {
            switch percents.reduce(0, +) / Double(percents.count) {
            case ..<60: return 0.32
            case ..<70: return 0.45
            case ..<80: return 0.62
            case ..<90: return 0.84
            default: return 1
            }
        }
        switch step.resolvedPhase {
        case .warmup, .cooldown: return 0.34
        default: break
        }
        let group = step.executionGroupKind ?? step.groupKind
        return step.kind == .run && (group == .intervals || besidePause) ? 0.84 : 0.5
    }
}

struct ATHLTHPlanWorkoutShapeView: View {
    let segments: [ATHLTHPlanWorkoutShape.Segment]
    var color: Color = ATHLTHTrainDesign.bronze

    var body: some View {
        let tint = color
        Canvas { context, size in
            let total = segments.reduce(0) { $0 + $1.seconds }
            guard total > 0 else { return }
            var x: CGFloat = 0
            for segment in segments {
                let width = size.width * CGFloat(segment.seconds / total)
                let height = max(2, size.height * CGFloat(segment.effort))
                let gap: CGFloat = width > 3 ? 1 : 0
                let bar = CGRect(x: x, y: size.height - height, width: max(0.8, width - gap), height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: min(1.5, bar.width / 2)),
                             with: .color(tint.opacity(0.25 + 0.65 * segment.effort)))
                x += width
            }
        }
        .frame(maxWidth: 210)
        .frame(height: 15)
        // The line above already says the same in words.
        .accessibilityHidden(true)
    }
}

// MARK: The plan is ready

/// The cover the athlete meets when a new plan has been saved.
struct ATHLTHPlanReadyCard: View {
    struct First: Equatable {
        let title: String
        let date: Date
    }

    let title: String
    let start: Date?
    let end: Date?
    let workouts: Int
    let weekMinutes: [Int]
    let first: First?

    init(plan: TrainingPlan) {
        title = plan.title
        start = plan.startDate
        end = plan.endDate ?? plan.startDate.flatMap {
            Calendar.current.date(byAdding: .day, value: max(1, plan.weeks.count) * 7 - 1, to: $0)
        }
        let weeks = plan.weeks.sorted { $0.weekNumber < $1.weekNumber }
        workouts = weeks.reduce(0) { $0 + $1.days.reduce(0) { $0 + $1.sessions.count } }
        weekMinutes = weeks.map { Self.minutes(in: $0) }
        first = plan.startDate.flatMap { Self.firstWorkout(in: weeks, start: $0) }
    }

    static func minutes(in week: TrainingPlanWeek) -> Int {
        week.days.flatMap(\.sessions).reduce(0) { $0 + max(0, $1.durationMinutes ?? 0) }
    }

    /// The first workout from today, on the date it has in the plan.
    static func firstWorkout(in weeks: [TrainingPlanWeek], start: Date, now: Date = Date(),
                             calendar: Calendar = .current) -> First? {
        let today = calendar.startOfDay(for: now)
        let begin = calendar.startOfDay(for: start)
        for week in weeks {
            for day in week.days.sorted(by: { $0.dayIndex < $1.dayIndex }) {
                guard let session = day.sessions.first,
                      let date = calendar.date(byAdding: .day, value: (week.weekNumber - 1) * 7 + day.dayIndex - 1, to: begin),
                      date >= today else { continue }
                return First(title: session.title, date: date)
            }
        }
        return nil
    }

    private var period: String? {
        guard let start, let end else { return nil }
        return start.formatted(.dateTime.day().month(.abbreviated)) + " – " +
            end.formatted(.dateTime.day().month(.abbreviated).year())
    }

    private var numbers: String {
        let weeks = weekMinutes.count
        let total = weekMinutes.reduce(0, +)
        var parts = [
            "\(weeks) " + (weeks == 1 ? ATHLTHLocalization.choose(english: "week", norwegian: "uke")
                                      : ATHLTHLocalization.choose(english: "weeks", norwegian: "uker")),
            "\(workouts) " + (workouts == 1 ? ATHLTHLocalization.choose(english: "workout", norwegian: "økt")
                                            : ATHLTHLocalization.choose(english: "workouts", norwegian: "økter"))
        ]
        if total > 0 { parts.append(ATHLTHPlanFormat.duration(total)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ATHLTHMarkShape()
                .fill(.white)
                .frame(width: 34, height: 34 / ATHLTHMarkShape.aspectRatio)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(ATHLTHLocalization.choose(english: "Your plan is ready", norwegian: "Planen er klar"))
                    .font(.system(.largeTitle, design: .serif))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.92))
                if let period {
                    Text(period).font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
                Text(numbers).font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }
            if ATHLTHPlanWeeksTrend.isUseful(weekMinutes) {
                ATHLTHPlanWeeksTrend(minutes: weekMinutes, color: .white, textColor: .white.opacity(0.75), height: 44)
            }
            if let first {
                Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(ATHLTHLocalization.choose(english: "First workout", norwegian: "Første økt"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                    Text(first.title)
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(.white)
                    Text(first.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.92))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 24))
        .accessibilityIdentifier("athlth-plan-ready")
    }
}
