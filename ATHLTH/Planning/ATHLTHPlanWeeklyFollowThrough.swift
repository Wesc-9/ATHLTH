import Foundation

/// Read-only status of scheduled plan workouts. An unresolved day in the past
/// needs review, but must never be labelled as a failed workout automatically.
/// Uses the same explicit completion/skip authority as the plan editor.
@MainActor
enum ATHLTHPlanWeeklyFollowThrough {
    struct Week: Identifiable {
        let id: UUID
        let number: Int
        let completed: Int
        let skipped: Int
        let upcoming: Int
        let needsReview: Int
        let unknownDate: Int
        let pastDated: Int
        let pastConfirmed: Int
        let pastCompleted: Int
        let isFullyElapsed: Bool
        let firstReviewDayID: UUID?
        let firstSkippedDayID: UUID?

        var pastSkipped: Int { pastConfirmed - pastCompleted }
        var pastUnreviewed: Int { pastDated - pastConfirmed }

        var pastCompletionPercent: Int? {
            guard pastDated > 0 else { return nil }
            return Int((Double(pastCompleted) / Double(pastDated) * 100).rounded())
        }

        var preferredReviewDayID: UUID? { firstReviewDayID ?? firstSkippedDayID }

        var planned: Int {
            completed + skipped + upcoming + needsReview + unknownDate
        }
    }

    enum ReviewSuggestion: Equatable {
        case reviewUnresolved(Int)
        case reviewSkipped(Int)
    }

    struct Report {
        let weeks: [Week]

        var completed: Int { weeks.reduce(0) { $0 + $1.completed } }
        var skipped: Int { weeks.reduce(0) { $0 + $1.skipped } }
        var upcoming: Int { weeks.reduce(0) { $0 + $1.upcoming } }
        var needsReview: Int { weeks.reduce(0) { $0 + $1.needsReview } }
        var unknownDate: Int { weeks.reduce(0) { $0 + $1.unknownDate } }
        var pastDated: Int { weeks.reduce(0) { $0 + $1.pastDated } }
        var pastConfirmed: Int { weeks.reduce(0) { $0 + $1.pastConfirmed } }
        var pastCompleted: Int { weeks.reduce(0) { $0 + $1.pastCompleted } }
        var pastSkipped: Int { weeks.reduce(0) { $0 + $1.pastSkipped } }
        var pastUnreviewed: Int { weeks.reduce(0) { $0 + $1.pastUnreviewed } }

        /// Nil means there are no past scheduled workouts to evaluate.
        var completionPercent: Int? {
            guard pastDated > 0 else { return nil }
            return Int((Double(pastCompleted) / Double(pastDated) * 100).rounded())
        }

        var accountedPercent: Int? {
            guard pastDated > 0 else { return nil }
            return Int((Double(pastConfirmed) / Double(pastDated) * 100).rounded())
        }
        var total: Int { weeks.reduce(0) { $0 + $1.planned } }

        /// Read-only guidance; never edits, reschedules or assumes an outcome.
        var reviewSuggestion: ReviewSuggestion? {
            if pastUnreviewed >= 2 { return .reviewUnresolved(pastUnreviewed) }
            if pastSkipped >= 2 { return .reviewSkipped(pastSkipped) }
            return nil
        }

        /// Compare only complete historical weeks. Current/partial weeks and
        /// undated sessions are excluded to avoid misleading trends.
        var completedWeekTrend: (previous: Week, latest: Week, delta: Int)? {
            let eligible = weeks.filter {
                $0.isFullyElapsed && $0.pastDated > 0 && $0.upcoming == 0 && $0.unknownDate == 0
                && $0.pastDated == $0.planned
            }
            guard eligible.count >= 2,
                  let latest = eligible.last,
                  let previous = eligible.dropLast().last,
                  let latestPercent = latest.pastCompletionPercent,
                  let previousPercent = previous.pastCompletionPercent else {
                return nil
            }
            return (previous, latest, latestPercent - previousPercent)
        }

        /// Lead with weeks needing review, then the nearest upcoming weeks.
        /// Older fully settled weeks remain accessible when expanded.
        var relevantWeeks: [Week] {
            let nonempty = weeks.filter { $0.planned > 0 }
            let review = nonempty.filter { $0.needsReview > 0 }
            let skipped = nonempty.filter {
                $0.needsReview == 0 && $0.pastSkipped > 0
            }
            let upcoming = nonempty.filter {
                $0.needsReview == 0 && $0.pastSkipped == 0 && $0.upcoming > 0
            }
            let others = nonempty.filter {
                $0.needsReview == 0 && $0.pastSkipped == 0 && $0.upcoming == 0
            }
            return review + skipped + upcoming + others
        }
    }

    /// A deliberately transparent first step toward load-aware planning.
    /// These are planning estimates, never measured exertion or recovery.
    /// A mixed workout's whole duration must not be assigned to its primary
    /// sport. This projection reads the canonical recipe once. Native groups
    /// remain atomic and include their own recovery; standalone pauses are
    /// separate. Unknown targets remain unknown, not zero workload.
    struct ActivityVolume {
        var secondsByCategory: [String: Double] = [:]
        var unestimatedPortions = 0
        var estimatedSeconds: Double { secondsByCategory.values.reduce(0, +) }
    }

    static func activityVolume(workouts: [PlannedSession]) -> ActivityVolume {
        var result = ActivityVolume()
        var seen = Set<UUID>()
        for workout in workouts where !workout.isExplicitRestDay && workout.cancelledAt == nil {
            guard seen.insert(workout.id).inserted else { continue }
            let blocks = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
            if blocks.isEmpty {
                if let minutes = workout.durationMinutes, (1...240).contains(minutes) {
                    result.secondsByCategory[ATHLTHUnifiedActivityProfile.category(for: workout), default: 0] += Double(minutes) * 60
                } else { result.unestimatedPortions += 1 }
                continue
            }
            var cursor = 0
            while cursor < blocks.count {
                let first = blocks[cursor]
                var end = cursor + 1
                if let id = first.groupID {
                    while end < blocks.count && blocks[end].groupID == id { end += 1 }
                }
                let portion = Array(blocks[cursor..<end])
                cursor = end
                let category: String
                let seconds: Double?
                if first.groupKind?.isStrengthGroup == true {
                    category = first.groupKind == .circuit ? "circuit" : "strength"
                    seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: portion)
                } else if first.isRestOrActiveRecovery && first.groupID == nil {
                    category = "recovery"
                    seconds = first.durationSeconds
                } else if first.kind == .note &&
                            ATHLTHWorkoutSportMode.forBlock(first) == .instructions {
                    guard first.durationSeconds != nil else { continue }
                    category = "instructions"
                    seconds = first.durationSeconds
                } else {
                    category = first.kind == .run && first.cardioActivity == nil && workout.kind == .walking
                        ? "walking" : ATHLTHWorkoutSportMode.forBlock(first).category
                    seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: portion,
                        defaultActivity: workout.kind == .walking ? .walking : .running)
                }
                if let seconds, seconds.isFinite, (0...14_400).contains(seconds) {
                    result.secondsByCategory[category, default: 0] += seconds
                } else {
                    result.unestimatedPortions += 1
                }
            }
        }
        return result
    }

    /// Recorded exposure in the actual calendar week, including exercise
    /// outside the plan. This is not a physiological load or readiness score.
    struct SessionEffort: Codable, Equatable {
        let value: Int
        let ratedAt: Date
    }

    /// Session-RPE is self-reported internal load, not a sensor reading.
    /// The rating concerns the entire completed workout, never a planned
    /// target or an individual set. Store it locally by account + recording ID.
    private static func sessionEffortKey(userID: UUID) -> String {
        "athlth.coach.sessionEffort." + userID.uuidString
    }

    static func sessionEfforts(userID: UUID, defaults: UserDefaults = .standard) -> [UUID: SessionEffort] {
        guard let data = defaults.data(forKey: sessionEffortKey(userID: userID)),
              let values = try? JSONDecoder().decode([UUID: SessionEffort].self, from: data)
        else { return [:] }
        return values.filter { (0...10).contains($0.value.value) }
    }

    @discardableResult
    static func saveSessionEffort(_ value: Int?, for workout: WorkoutSummary, userID: UUID,
                                  now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        var values = sessionEfforts(userID: userID, defaults: defaults)
        if let value {
            let age = now.timeIntervalSince(workout.endDate)
            guard (0...10).contains(value), age >= 0, age <= 24 * 3600,
                  workout.duration.isFinite, workout.duration > 0 else { return false }
            values[workout.id] = SessionEffort(value: value, ratedAt: now)
        } else {
            values.removeValue(forKey: workout.id)
        }
        guard let data = try? JSONEncoder().encode(values) else { return false }
        defaults.set(data, forKey: sessionEffortKey(userID: userID))
        return true
    }

    struct RecordedWeek {
        var secondsByActivity: [WorkoutActivity: Double] = [:]
        var recordedCount = 0
        var recordedDays = 0
        var linkedPlanCount = 0
        var recordingIDs: Set<UUID> = []
        var ratedCount = 0
        var sessionRPELoad: Double = 0
        var ratedSeconds: Double = 0
        var seconds: Double { secondsByActivity.values.reduce(0, +) }
    }

    static func recordedWeek(workouts: [WorkoutSummary], linkedIDs: Set<UUID>,
                             start: Date, endExclusive: Date, now: Date = Date(),
                             calendar: Calendar = .current,
                             ratings: [UUID: SessionEffort] = [:]) -> RecordedWeek {
        var report = RecordedWeek()
        var seen = Set<UUID>()
        var days = Set<Date>()
        guard start < endExclusive else { return report }
        for workout in workouts {
            guard workout.startDate >= start, workout.startDate < endExclusive,
                  workout.endDate >= workout.startDate, workout.endDate <= now,
                  workout.duration.isFinite, (1...86400).contains(workout.duration),
                  seen.insert(workout.id).inserted else { continue }
            report.recordedCount += 1
            report.recordingIDs.insert(workout.id)
            if let rating = ratings[workout.id], (0...10).contains(rating.value),
               rating.ratedAt >= workout.endDate, rating.ratedAt <= now,
               rating.ratedAt.timeIntervalSince(workout.endDate) <= 24 * 3600 {
                report.ratedCount += 1
                report.ratedSeconds += workout.duration
                report.sessionRPELoad += workout.duration / 60 * Double(rating.value)
            }
            if linkedIDs.contains(workout.id) { report.linkedPlanCount += 1 }
            report.secondsByActivity[workout.activity, default: 0] += workout.duration
            days.insert(calendar.startOfDay(for: workout.startDate))
        }
        report.recordedDays = days.count
        return report
    }

    /// The current week's actual training is based on recordings, including
    /// unplanned sessions, not on manually marked completion or plan targets.
    static func recordedWeek(plan: TrainingPlan, weekIndex: Int, store: AppSessionStore,
                             healthWorkouts: [WorkoutSummary], now: Date = Date(),
                             calendar: Calendar = .current,
                             ratings: [UUID: SessionEffort] = [:]) -> RecordedWeek? {
        guard plan.weeks.indices.contains(weekIndex), let start = plan.startDate,
              let weekStart = calendar.date(byAdding: .day, value: weekIndex * 7, to: calendar.startOfDay(for: start)),
              let fullEnd = calendar.date(byAdding: .day, value: 7, to: weekStart)
        else { return nil }
        let end = plan.endDate.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
            .map { min($0, fullEnd) } ?? fullEnd
        let linked = Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).compactMap {
            store.linkedHealthWorkoutID(planID: plan.id, sessionID: $0.id)
        })
        return recordedWeek(workouts: healthWorkouts, linkedIDs: linked, start: weekStart,
                            endExclusive: end, now: now, calendar: calendar, ratings: ratings)
    }

    struct PlannedLoadSummary {
        let estimatedMinutes: Int
        let runningMinutes: Int
        let strengthMinutes: Int
        let walkingMinutes: Int
        let unspecifiedMinutes: Int
        let longerDays: Int
        let consecutiveLongDayPairs: Int
    }

    static func plannedLoadSummary(
        plan: TrainingPlan, longSessionThresholdMinutes: Int = 60
    ) -> PlannedLoadSummary {
        var total = 0
        var running = 0
        var strength = 0
        var walking = 0
        var unspecified = 0
        var longerDays = 0
        var consecutivePairs = 0
        var previousLong = false
        var previousDayOrdinal: Int?
        let threshold = max(1, longSessionThresholdMinutes)
        for (weekIndex, week) in plan.weeks.enumerated() {
            for day in week.days.sorted(by: { $0.dayIndex < $1.dayIndex }) {
                let minutes = day.sessions.reduce(0) { sum, workout in
                    sum + max(0, workout.durationMinutes ?? 0)
                }
                total += minutes
                for workout in day.sessions {
                    let duration = max(0, workout.durationMinutes ?? 0)
                    switch String(describing: workout.kind).lowercased() {
                    case "running": running += duration
                    case "strength": strength += duration
                    case "walking": walking += duration
                    default: unspecified += duration
                    }
                }
                let isLong = minutes >= threshold
                if isLong { longerDays += 1 }
                let ordinal = weekIndex * 7 + day.dayIndex
                if previousLong && isLong && previousDayOrdinal == ordinal - 1 {
                    consecutivePairs += 1
                }
                previousLong = isLong
                previousDayOrdinal = ordinal
            }
        }
        return PlannedLoadSummary(
            estimatedMinutes: total, runningMinutes: running,
            strengthMinutes: strength, walkingMinutes: walking,
            unspecifiedMinutes: unspecified, longerDays: longerDays,
            consecutiveLongDayPairs: consecutivePairs
        )
    }

    struct WeekLoadSummary: Identifiable {
        let id: UUID
        let weekNumber: Int
        let plannedMinutes: Int
        let activeDays: Int
        let longDays: Int
        let adjacentLongDayPairs: Int
    }

    /// Per-week planning volume. Explicitly not a physiological load estimate.
    static func weeklyLoadSummaries(
        plan: TrainingPlan, longDayThresholdMinutes: Int = 60
    ) -> [WeekLoadSummary] {
        let threshold = max(1, longDayThresholdMinutes)
        return plan.weeks.enumerated().map { index, week in
            let days = week.days.sorted { $0.dayIndex < $1.dayIndex }
            let durations = days.map { day in
                day.sessions.reduce(0) { total, workout in
                    total + max(0, workout.durationMinutes ?? 0)
                }
            }
            let longDays = durations.map { $0 >= threshold }
            let adjacent = zip(days, days.dropFirst()).filter { pair in
                pair.1.dayIndex == pair.0.dayIndex + 1
                    && pair.0.sessions.reduce(0) { $0 + max(0, $1.durationMinutes ?? 0) } >= threshold
                    && pair.1.sessions.reduce(0) { $0 + max(0, $1.durationMinutes ?? 0) } >= threshold
            }.count
            return WeekLoadSummary(
                id: week.id, weekNumber: index + 1,
                plannedMinutes: durations.reduce(0, +),
                activeDays: days.filter {
                    $0.sessions.contains { !$0.isExplicitRestDay }
                }.count,
                longDays: longDays.filter { $0 }.count,
                adjacentLongDayPairs: adjacent
            )
        }
    }

    struct WeekVolumeChange {
        let previousWeekNumber: Int
        let currentWeekNumber: Int
        let previousMinutes: Int
        let currentMinutes: Int
        let changePercent: Int?
    }

    /// A simple comparison of entered minutes, not a safe-load threshold.
    /// Nil change is used when the previous week has no entered duration.
    static func weeklyVolumeChanges(plan: TrainingPlan) -> [WeekVolumeChange] {
        let weeks = weeklyLoadSummaries(plan: plan)
        guard weeks.count > 1 else { return [] }
        return zip(weeks, weeks.dropFirst()).map { pair in
            let previous = pair.0
            let current = pair.1
            let percent: Int? = previous.plannedMinutes > 0
                ? Int((Double(current.plannedMinutes - previous.plannedMinutes)
                    / Double(previous.plannedMinutes) * 100).rounded())
                : nil
            return WeekVolumeChange(
                previousWeekNumber: previous.weekNumber,
                currentWeekNumber: current.weekNumber,
                previousMinutes: previous.plannedMinutes,
                currentMinutes: current.plannedMinutes,
                changePercent: percent
            )
        }
    }

    /// Explicitly assigned intensity, never inferred from activity type.
    enum PlannedEffort: Int {
        case easy = 1
        case moderate = 2
        case hard = 3
    }

    struct EffortDistribution {
        let easyMinutes: Int
        let moderateMinutes: Int
        let hardMinutes: Int
        let unknownMinutes: Int
        let adjacentHardDayPairs: Int
    }

    /// Summarizes entered intensity without interpreting it as recovery data.
    static func effortDistribution(
        plan: TrainingPlan, effortBySessionID: [UUID: PlannedEffort]
    ) -> EffortDistribution {
        var easy = 0
        var moderate = 0
        var hard = 0
        var unknown = 0
        var pairs = 0
        var previousHard = false
        var previousDayOrdinal: Int?
        for (weekIndex, week) in plan.weeks.enumerated() {
            for day in week.days.sorted(by: { $0.dayIndex < $1.dayIndex }) {
                var dayIsHard = false
                for session in day.sessions where !session.isExplicitRestDay {
                    let minutes = max(0, session.durationMinutes ?? 0)
                    switch effortBySessionID[session.id] {
                    case .easy?: easy += minutes
                    case .moderate?: moderate += minutes
                    case .hard?:
                        hard += minutes
                        dayIsHard = true
                    case nil: unknown += minutes
                    }
                }
                let ordinal = weekIndex * 7 + day.dayIndex
                if previousHard && dayIsHard && previousDayOrdinal == ordinal - 1 {
                    pairs += 1
                }
                previousHard = dayIsHard
                previousDayOrdinal = ordinal
            }
        }
        return EffortDistribution(
            easyMinutes: easy, moderateMinutes: moderate,
            hardMinutes: hard, unknownMinutes: unknown,
            adjacentHardDayPairs: pairs
        )
    }

    /// Local, plan-scoped intensity preferences. This does not change the
    /// training plan model or imply that an effort level was measured.
    private static func effortStorageKey(planID: UUID) -> String {
        "athlth.plan-studio.effort.v1.\(planID.uuidString)"
    }

    static func savedEfforts(
        plan: TrainingPlan, defaults: UserDefaults = .standard
    ) -> [UUID: PlannedEffort] {
        let stored = defaults.dictionary(forKey: effortStorageKey(planID: plan.id)) as? [String: Int] ?? [:]
        let validIDs = Set(plan.weeks.flatMap { $0.days.flatMap { $0.sessions.map(\.id) } })
        var result: [UUID: PlannedEffort] = [:]
        for (key, value) in stored {
            guard let id = UUID(uuidString: key), validIDs.contains(id),
                  let effort = PlannedEffort(rawValue: value) else { continue }
            result[id] = effort
        }
        return result
    }

    static func saveEfforts(
        _ efforts: [UUID: PlannedEffort], plan: TrainingPlan,
        defaults: UserDefaults = .standard
    ) {
        let validIDs = Set(plan.weeks.flatMap { $0.days.flatMap { $0.sessions.map(\.id) } })
        let values = Dictionary(uniqueKeysWithValues: efforts.compactMap { id, effort in
            validIDs.contains(id) ? (id.uuidString, effort.rawValue) : nil
        })
        defaults.set(values, forKey: effortStorageKey(planID: plan.id))
    }

    struct WeeklyEffortSummary: Identifiable {
        let id: UUID
        let weekNumber: Int
        let easyMinutes: Int
        let moderateMinutes: Int
        let hardMinutes: Int
        let unknownMinutes: Int
        let hardDays: Int
    }

    /// Week-by-week intensity breakdown for the plan editor and review.
    static func weeklyEffortSummaries(
        plan: TrainingPlan, effortBySessionID: [UUID: PlannedEffort]
    ) -> [WeeklyEffortSummary] {
        plan.weeks.enumerated().map { index, week in
            var easy = 0
            var moderate = 0
            var hard = 0
            var unknown = 0
            var hardDays = 0
            for day in week.days {
                var dayHasHard = false
                for workout in day.sessions where !workout.isExplicitRestDay {
                    let minutes = max(0, workout.durationMinutes ?? 0)
                    switch effortBySessionID[workout.id] {
                    case .easy?: easy += minutes
                    case .moderate?: moderate += minutes
                    case .hard?:
                        hard += minutes
                        dayHasHard = true
                    case nil: unknown += minutes
                    }
                }
                if dayHasHard { hardDays += 1 }
            }
            return WeeklyEffortSummary(
                id: week.id, weekNumber: index + 1,
                easyMinutes: easy, moderateMinutes: moderate,
                hardMinutes: hard, unknownMinutes: unknown, hardDays: hardDays
            )
        }
    }

    struct NextWorkout {
        let weekID: UUID
        let dayID: UUID
        let sessionID: UUID
        let title: String
        let date: Date
        let durationMinutes: Int?
    }

    /// Find the next unresolved scheduled workout without guessing completion.
    static func nextWorkout(
        plan: TrainingPlan, store: AppSessionStore,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog],
        referenceDate: Date = Date(), calendar: Calendar = .current
    ) -> NextWorkout? {
        guard let start = plan.startDate else { return nil }
        let today = calendar.startOfDay(for: referenceDate)
        var candidates: [NextWorkout] = []
        for (weekOffset, week) in plan.weeks.enumerated() {
            for day in week.days {
                guard (1...7).contains(day.dayIndex),
                      let date = calendar.date(
                          byAdding: .day, value: weekOffset * 7 + day.dayIndex - 1,
                          to: calendar.startOfDay(for: start)
                      ), date >= today else { continue }
                for workout in day.sessions where !workout.isExplicitRestDay {
                    guard !store.isPlanSessionSkipped(planID: plan.id, sessionID: workout.id),
                          !store.isPlanSessionCompleted(
                              planID: plan.id, sessionID: workout.id,
                              healthWorkouts: healthWorkouts,
                              strengthHistory: strengthHistory
                          ) else { continue }
                    candidates.append(NextWorkout(
                        weekID: week.id, dayID: day.id, sessionID: workout.id,
                        title: workout.title, date: date,
                        durationMinutes: workout.durationMinutes
                    ))
                }
            }
        }
        return candidates.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.sessionID.uuidString < $1.sessionID.uuidString
        }.first
    }

    /// Conservative, non-mutating candidate for a future workout.
    /// The destination must be empty and later in the same week; explicitly
    /// timed, completed or skipped sessions are never offered for relocation.
    struct MovePreview {
        let weekID: UUID
        let sessionID: UUID
        let sourceDayID: UUID
        let destinationDayID: UUID
        let sourceDayIndex: Int
        let destinationDayIndex: Int
    }

    /// Refuse to reschedule an inconsistent week instead of guessing which
    /// duplicate or missing calendar day a move should target.
    private static func hasValidCalendarDays(_ plan: TrainingPlan) -> Bool {
        let weekIDs = plan.weeks.map(\.id)
        let dayIDs = plan.weeks.flatMap { $0.days.map(\.id) }
        guard Set(weekIDs).count == weekIDs.count,
              Set(dayIDs).count == dayIDs.count else { return false }
        return plan.weeks.allSatisfy { week in
            week.days.count == 7
                && Set(week.days.map(\.dayIndex)) == Set(1...7)
        }
    }

    static func previewNextSafeMove(
        plan: TrainingPlan,
        store: AppSessionStore,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> MovePreview? {
        guard let start = plan.startDate.map({ calendar.startOfDay(for: $0) }) else {
            return nil
        }
        let today = calendar.startOfDay(for: referenceDate)
        let allIDs = plan.weeks.flatMap { $0.days.flatMap { $0.sessions.map(\.id) } }
        guard Set(allIDs).count == allIDs.count,
              hasValidCalendarDays(plan) else { return nil }
        for (offset, week) in plan.weeks.enumerated() {
            let days = week.days.sorted { $0.dayIndex < $1.dayIndex }
            for (index, day) in days.enumerated() {
                guard (1...7).contains(day.dayIndex),
                      let sourceDate = calendar.date(
                          byAdding: .day,
                          value: offset * 7 + day.dayIndex - 1,
                          to: start
                      ),
                      sourceDate >= today,
                      day.sessions.count == 1,
                      let workout = day.sessions.first,
                      workout.scheduledStart == nil,
                      !store.isPlanSessionSkipped(planID: plan.id, sessionID: workout.id),
                      !store.isPlanSessionCompleted(
                          planID: plan.id,
                          sessionID: workout.id,
                          healthWorkouts: healthWorkouts,
                          strengthHistory: strengthHistory
                      ) else { continue }
                // Prefer a free day with no planned workouts on either
                // adjacent day. This is a spacing heuristic, not recovery advice.
                let eligible = days.dropFirst(index + 1).filter { target in
                    guard (1...7).contains(target.dayIndex),
                          target.sessions.isEmpty,
                          let targetDate = calendar.date(
                              byAdding: .day,
                              value: offset * 7 + target.dayIndex - 1,
                              to: start
                          ) else { return false }
                    return targetDate > sourceDate
                }
                // Count the actual adjacent calendar days, including the
                // preceding and following week. Moving the source workout
                // removes its contribution to neighboring-day counts.
                func adjacentWorkouts(_ dayIndex: Int) -> Int {
                    let absoluteDay = offset * 7 + dayIndex - 1
                    return [absoluteDay - 1, absoluteDay + 1].reduce(0) {
                        count, neighbor in
                        guard neighbor >= 0 else { return count }
                        let weekIndex = neighbor / 7
                        let neighborDayIndex = neighbor % 7 + 1
                        guard plan.weeks.indices.contains(weekIndex),
                              let neighborDay = plan.weeks[weekIndex].days.first(where: {
                                  $0.dayIndex == neighborDayIndex
                              }) else { return count }
                        // Finished or skipped workouts should not create
                        // artificial pressure around future sessions.
                        return count + neighborDay.sessions.filter { neighbor in
                            neighbor.id != workout.id
                                && !store.isPlanSessionSkipped(
                                    planID: plan.id, sessionID: neighbor.id
                                )
                                && !store.isPlanSessionCompleted(
                                    planID: plan.id, sessionID: neighbor.id,
                                    healthWorkouts: healthWorkouts,
                                    strengthHistory: strengthHistory
                                )
                        }.count
                    }
                }
                // A move must improve the schedule, not merely occupy a
                // different free day. Never suggest equal or worse spacing.
                let sourcePressure = adjacentWorkouts(day.dayIndex)
                // Do not move a session next to a completed or skipped
                // workout simply because that workout no longer contributes
                // to future scheduling pressure. Occupied neighboring days
                // still matter for the user's calendar and recovery context.
                func hasOccupiedNeighbor(_ dayIndex: Int) -> Bool {
                    let absoluteDay = offset * 7 + dayIndex - 1
                    return [absoluteDay - 1, absoluteDay + 1].contains { neighbor in
                        guard neighbor >= 0 else { return false }
                        let weekIndex = neighbor / 7
                        let neighborDayIndex = neighbor % 7 + 1
                        guard plan.weeks.indices.contains(weekIndex) else {
                            return false
                        }
                        return plan.weeks[weekIndex].days.contains {
                            $0.dayIndex == neighborDayIndex
                                && !$0.sessions.isEmpty
                        }
                    }
                }
                let ranked = eligible.filter {
                    adjacentWorkouts($0.dayIndex) < sourcePressure
                        && !hasOccupiedNeighbor($0.dayIndex)
                }.sorted { lhs, rhs in
                    let left = adjacentWorkouts(lhs.dayIndex)
                    let right = adjacentWorkouts(rhs.dayIndex)
                    return left == right
                        ? lhs.dayIndex < rhs.dayIndex
                        : left < right
                }
                if let target = ranked.first {
                    return MovePreview(
                        weekID: week.id,
                        sessionID: workout.id,
                        sourceDayID: day.id,
                        destinationDayID: target.id,
                        sourceDayIndex: day.dayIndex,
                        destinationDayIndex: target.dayIndex
                    )
                }
            }
        }
        return nil
    }

    /// Revalidate a previously shown preview against the current plan.
    /// Never apply a stale proposal or silently change another session.
    static func validateMovePreview(
        _ preview: MovePreview,
        plan: TrainingPlan,
        store: AppSessionStore,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        let allIDs = plan.weeks.flatMap { $0.days.flatMap { $0.sessions.map(\.id) } }
        guard Set(allIDs).count == allIDs.count,
              hasValidCalendarDays(plan),
              let start = plan.startDate.map({ calendar.startOfDay(for: $0) }),
              let weekOffset = plan.weeks.firstIndex(where: { $0.id == preview.weekID }),
              let source = plan.weeks[weekOffset].days.first(where: {
                  $0.id == preview.sourceDayID && $0.dayIndex == preview.sourceDayIndex
              }),
              let destination = plan.weeks[weekOffset].days.first(where: {
                  $0.id == preview.destinationDayID && $0.dayIndex == preview.destinationDayIndex
              }),
              (1...7).contains(source.dayIndex),
              (1...7).contains(destination.dayIndex),
              source.dayIndex < destination.dayIndex,
              source.sessions.count == 1,
              source.sessions[0].id == preview.sessionID,
              source.sessions[0].scheduledStart == nil,
              destination.sessions.isEmpty,
              !store.isPlanSessionSkipped(planID: plan.id, sessionID: preview.sessionID),
              !store.isPlanSessionCompleted(
                  planID: plan.id,
                  sessionID: preview.sessionID,
                  healthWorkouts: healthWorkouts,
                  strengthHistory: strengthHistory
              ),
              let sourceDate = calendar.date(
                  byAdding: .day,
                  value: weekOffset * 7 + source.dayIndex - 1,
                  to: start
              ),
              sourceDate >= calendar.startOfDay(for: referenceDate),
              let destinationDate = calendar.date(
                  byAdding: .day,
                  value: weekOffset * 7 + destination.dayIndex - 1,
                  to: start
              ),
              destinationDate > sourceDate else {
            return false
        }
        // A preview is valid only while it remains an actual improvement.
        // Recalculate from current data rather than accepting a once-valid
        // proposal whose surrounding schedule has since changed.
        let currentSuggestion = previewNextSafeMove(
            plan: plan, store: store, healthWorkouts: healthWorkouts,
            strengthHistory: strengthHistory, referenceDate: referenceDate,
            calendar: calendar
        )
        return currentSuggestion?.weekID == preview.weekID
            && currentSuggestion?.sessionID == preview.sessionID
            && currentSuggestion?.sourceDayID == preview.sourceDayID
            && currentSuggestion?.destinationDayID == preview.destinationDayID
    }

    /// Apply only after explicit user approval, revalidating saved state.
    static func applyApprovedMove(
        _ preview: MovePreview,
        expectedVersion: Int,
        store: AppSessionStore,
        planID: UUID,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard let latest = store.trainingPlan(withID: planID),
              latest.version == expectedVersion,
              validateMovePreview(
                  preview, plan: latest, store: store,
                  healthWorkouts: healthWorkouts,
                  strengthHistory: strengthHistory,
                  referenceDate: referenceDate, calendar: calendar
              ),
              let start = latest.startDate.map({ calendar.startOfDay(for: $0) }),
              let weekOffset = latest.weeks.firstIndex(where: { $0.id == preview.weekID }),
              let targetDate = calendar.date(
                  byAdding: .day,
                  value: weekOffset * 7 + preview.destinationDayIndex - 1,
                  to: start
              ) else { return false }
        return store.movePlanStudioWorkout(
            planID: planID,
            workoutID: preview.sessionID,
            targetDate: targetDate,
            expectedVersion: expectedVersion,
            healthWorkouts: healthWorkouts,
            strengthHistory: strengthHistory
        )
    }

    /// Resolve a workout date consistently in reporting and presentation.
    /// An explicit scheduled date always overrides its original plan day.
    static func effectiveDate(
        scheduledStart: Date?,
        planStart: Date?,
        weekIndex: Int,
        dayIndex: Int,
        calendar: Calendar = .current
    ) -> Date? {
        if let scheduledStart { return scheduledStart }
        guard let planStart, weekIndex >= 0, (1...7).contains(dayIndex),
              weekIndex <= (Int.max - 6) / 7 else { return nil }
        return calendar.date(
            byAdding: .day,
            value: weekIndex * 7 + dayIndex - 1,
            to: calendar.startOfDay(for: planStart)
        )
    }

    static func inspect(
        plan: TrainingPlan,
        store: AppSessionStore,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Report {
        let today = calendar.startOfDay(for: referenceDate)
        let start = plan.startDate.map {
            calendar.startOfDay(for: $0)
        }
        var seen = Set<UUID>()
        var result: [Week] = []

        for (weekOffset, week) in plan.weeks.enumerated() {
            var completed = 0
            var skipped = 0
            var upcoming = 0
            var needsReview = 0
            var unknownDate = 0
            var pastDated = 0
            var pastConfirmed = 0
            var pastCompleted = 0
            var firstReviewDayID: UUID?
            var firstSkippedDayID: UUID?

            for day in week.days.sorted(by: { $0.dayIndex < $1.dayIndex }) {
                for workout in day.sessions {
                    guard !workout.isExplicitRestDay, workout.cancelledAt == nil,
                          seen.insert(workout.id).inserted else { continue }

                    let scheduled = effectiveDate(
                        scheduledStart: workout.scheduledStart,
                        planStart: start,
                        weekIndex: weekOffset,
                        dayIndex: day.dayIndex,
                        calendar: calendar
                    )
                    if let start, let scheduled, !ATHLTHTrainingPlanSchedule.contains(scheduled,
                        start: start, end: plan.endDate, weekCount: plan.weeks.count, calendar: calendar) {
                        continue
                    }
                    let isPast = scheduled.map { calendar.startOfDay(for: $0) < today } ?? false
                    if isPast { pastDated += 1 }
                    if store.isPlanSessionSkipped(
                        planID: plan.id, sessionID: workout.id
                    ) {
                        skipped += 1
                        if isPast {
                            pastConfirmed += 1
                            if firstSkippedDayID == nil { firstSkippedDayID = day.id }
                        }
                    } else if store.isPlanSessionCompleted(
                        planID: plan.id,
                        sessionID: workout.id,
                        healthWorkouts: healthWorkouts,
                        strengthHistory: strengthHistory
                    ) {
                        completed += 1
                        if isPast {
                            pastConfirmed += 1
                            pastCompleted += 1
                        }
                    } else if let scheduled {
                        if calendar.startOfDay(for: scheduled) < today {
                            needsReview += 1
                            if firstReviewDayID == nil {
                                firstReviewDayID = day.id
                            }
                        } else {
                            // Today's workouts can still be done today.
                            upcoming += 1
                        }
                    } else {
                        // An undated template is not overdue or a missed workout.
                        unknownDate += 1
                    }
                }
            }

            result.append(Week(
                id: week.id,
                number: week.weekNumber,
                completed: completed,
                skipped: skipped,
                upcoming: upcoming,
                needsReview: needsReview,
                unknownDate: unknownDate,
                pastDated: pastDated,
                pastConfirmed: pastConfirmed,
                pastCompleted: pastCompleted,
                isFullyElapsed: start.flatMap {
                    calendar.date(byAdding: .day, value: (weekOffset + 1) * 7, to: $0)
                }.map { $0 <= today } ?? false,
                firstReviewDayID: firstReviewDayID,
                firstSkippedDayID: firstSkippedDayID
            ))
        }
        return Report(weeks: result)
    }
}
