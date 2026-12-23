import Foundation

/// Minimal training schedule and goals the athlete permits Coach to inspect
/// for a single question. Never includes private training addresses, user
/// notes, medical information, friend's IDs or invitation details.
enum ATHLTHCoachTrainingContext {
    struct UpcomingSession: Codable, Equatable {
        let title: String
        let activity: String
        let date: String
        let durationMinutes: Int?
    }

    struct Commitment: Equatable {
        let id: UUID
        let title: String
        let activity: String
        let start: Date
        let durationMinutes: Int?
    }

    struct Snapshot: Codable, Equatable {
        let planTitle: String?
        let planVersion: Int?
        let upcoming: [UpcomingSession]
        let goalTitles: [String]
    }

    static func snapshot(
        activePlan: TrainingPlan?,
        goals: [ATHLTHGoal],
        now: Date = Date(),
        standalone: [PlannedSession] = [],
        commitments: [Commitment] = []
    ) -> Snapshot {
        let calendar = Calendar.current
        let iso = ISO8601DateFormatter()
        var dated: [(Date, PlannedSession)] = []
        if let plan = activePlan, let startDate = plan.startDate {
            let start = calendar.startOfDay(for: startDate)
            dated = plan.weeks.flatMap { week in
                week.days.flatMap { day -> [(Date, PlannedSession)] in
                    guard let date = calendar.date(
                        byAdding: .day,
                        value: max(week.weekNumber - 1, 0) * 7 +
                            max(day.dayIndex - 1, 0),
                        to: start
                    ) else { return [] }
                    return day.sessions.compactMap { session in
                        let scheduled = session.scheduledStart ?? date
                        guard scheduled >= calendar.startOfDay(for: now),
                              session.cancelledAt == nil, !session.isExplicitRestDay else { return nil }
                        return (scheduled, session)
                    }
                }
            }
        }
        dated += standalone.compactMap { session in
            guard session.cancelledAt == nil, !session.isExplicitRestDay,
                  let date = session.scheduledStart,
                  date >= calendar.startOfDay(for: now) else { return nil }
            return (date, session)
        }
        var seen = Set<UUID>()
        let planned = dated.map { date, session in
            Commitment(id: session.id, title: session.title, activity: session.kind.rawValue,
                       start: date, durationMinutes: session.durationMinutes)
        }
        let upcoming = (planned + commitments.filter { $0.start >= calendar.startOfDay(for: now) })
            .sorted { $0.start < $1.start }
            .filter { seen.insert($0.id).inserted }
            .prefix(12)
            .map { item in
                UpcomingSession(title: String(item.title.prefix(100)), activity: item.activity,
                    date: iso.string(from: item.start), durationMinutes: item.durationMinutes)
            }
        return Snapshot(
            planTitle: activePlan.map { String($0.title.prefix(100)) },
            planVersion: activePlan?.version,
            upcoming: upcoming,
            goalTitles: goals.prefix(6).map { String($0.title.prefix(100)) }
        )
    }
}


extension ATHLTHUniversalCoachPolicy {
    /// Conservative product defaults, not validated physiological cutoffs.
    enum DailyTrainingLevel: String, Codable, Equatable {
        case recovery, easy, normal, progression
    }

    /// Protect nearby scheduled work or a dated event goal; never infer
    /// race dates from titles or automatically edit the plan.
    static func protectsUpcomingTraining(_ snapshot: ATHLTHCoachTrainingContext.Snapshot,
                                         eventDeadlines: [Date], on date: Date,
                                         calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: date)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: start),
              let after = calendar.date(byAdding: .day, value: 2, to: start) else { return false }
        let iso = ISO8601DateFormatter()
        let nextSession = snapshot.upcoming.contains { item in
            guard let scheduled = iso.date(from: item.date) else { return false }
            return scheduled >= tomorrow && scheduled < after &&
                !["recovery", "rest", "mobility", "meditation", "walking"].contains(item.activity)
        }
        return nextSession || eventDeadlines.contains { $0 >= start && $0 < after }
    }

    static func dailyTrainingLevel(readiness: HomeDailyRecommendationPolicy.Readiness,
                                   sessions28: Int, daysSinceRelevantSession: Int?,
                                   recentRelevantLoad: Bool, recoveryWarning: Bool,
                                   otherTrainingToday: Bool, supportsProgression: Bool,
                                   protectsUpcoming: Bool = false) -> DailyTrainingLevel {
        if readiness == .recover { return .recovery }
        if recoveryWarning || readiness == .takeItEasy || otherTrainingToday { return .easy }
        guard sessions28 >= 4, let gap = daysSinceRelevantSession, (0...14).contains(gap),
              readiness == .balanced || readiness == .ready else { return .easy }
        if recentRelevantLoad || protectsUpcoming { return .easy }
        if readiness == .ready && sessions28 >= 8 && supportsProgression && (2...5).contains(gap) {
            return .progression
        }
        return .normal
    }

    static func dailyReadiness(context: RecoveryAIContext?, now: Date = Date()) -> HomeDailyRecommendationPolicy.Readiness {
        let iso = ISO8601DateFormatter()
        let fresh = [context?.evidence?.sleepEndedAt, context?.evidence?.hrvSampledAt,
                     context?.evidence?.restingPulseSampledAt].contains { stamp in
            ATHLTHCoachHealthEvidence.valid(stamp.flatMap { iso.date(from: $0) }, now: now, maxAgeHours: 36)
        }
        let warning = (context?.checkIn.overallSoreness ?? 0) >= 4 ||
            (context?.checkIn.stress ?? 0) >= 4 ||
            context?.checkIn.energy.map { (1...2).contains($0) } == true
        guard fresh, let score = context?.recoveryScore, (0...100).contains(score) else {
            return warning ? .takeItEasy : .unavailable
        }
        if score < 50 { return .recover }
        if warning || score < 65 { return .takeItEasy }
        return score >= 80 ? .ready : .balanced
    }

    static func dailyLoadWarning(_ context: RecoveryAIContext?) -> Bool {
        guard let context, let baseline = context.chronicWeeklyAverageMinutes,
              baseline.isFinite, baseline > 0, context.acuteTrainingMinutes.isFinite,
              context.acuteTrainingMinutes >= 0 else { return false }
        return context.acuteTrainingMinutes / baseline >= 1.5
    }

    static func strengthPrescriptionForDailyLevel(_ original: StrengthPrescription,
                                                   level: DailyTrainingLevel?) -> StrengthPrescription {
        switch level {
        case .recovery, .easy:
            return .init(sets: min(2, original.sets), reps: original.reps,
                         rpe: min(6, original.rpe), restSeconds: original.restSeconds)
        case .normal:
            return .init(sets: original.sets, reps: original.reps,
                         rpe: min(7, original.rpe), restSeconds: original.restSeconds)
        case .progression, nil: return original
        }
    }
}
