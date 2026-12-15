import Foundation
import Supabase

struct CoachPlanAdaptationDayInput: Encodable {
    let weekNumber: Int
    let dayIndex: Int
    let date: String?
    let title: String
    let sessions: [CoachPlanAdaptationSessionInput]
}

struct CoachPlanAdaptationSessionInput: Encodable {
    let id: UUID
    let title: String
    let kind: String
    let durationMinutes: Int?
    let scheduledStart: String?
    let notes: String?
}

struct CoachPlanAdaptationRequest: Encodable {
    let planID: UUID
    let planVersion: Int
    let planTitle: String
    let planStartDate: String?
    let planEndDate: String?
    let today: String
    let days: [CoachPlanAdaptationDayInput]
    let goals: [AIProgramGoalInput]
    let recentTraining: [String]
    let userNotes: String
}

private struct CoachPlanAdaptationDraft: Decodable {
    let headline: String
    let rationale: String
    let changes: [CoachPlanAdaptationDraftChange]
}

private struct CoachPlanAdaptationDraftChange: Decodable {
    let kind: String
    let sessionID: UUID?
    let sourceDate: String?
    let targetDate: String?
    let title: String
    let summary: String
    let reason: String
    let replacementTitle: String?
    let durationMinutes: Int?
    let intensityNote: String?
}

/// Shared deterministic adaptation policy. A missing recording is not proof
/// of a missed session. Never add an unrequested catch-up workout.
enum ATHLTHCoachAdaptationPolicy {
    /// Reduce explicit traditional working sets or whole circuit rounds.
    /// Preserve exercise identity, rest, warm-up and cooldown. Never
    /// shorten a clocked or drop-set protocol by removing a station.
    static func reducedStrength(_ workout: PlannedSession) -> PlannedSession? {
        guard workout.kind == .strength, !workout.isExplicitRestDay,
              workout.cancelledAt == nil, workout.trainTogetherMode == nil,
              workout.routeID == nil, workout.ghostTargetDurationSeconds == nil,
              workout.recoveryAdjustedAt == nil,
              let blocks = workout.workoutBlocks, !blocks.isEmpty,
              blocks.allSatisfy({
                  ($0.groupKind == nil && $0.groupID == nil) ||
                  ($0.groupID != nil && ($0.groupKind == .circuit || $0.groupKind == .superset))
              }),
              let previous = workout.durationMinutes, previous >= 10,
              let oldSeconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) else { return nil }
        var reduced = blocks
        var didReduce = false
        // All members of a group must change together, including its
        // between-round recovery. No one-round circuits are manufactured.
        let groups = Dictionary(grouping: blocks.filter { $0.groupID != nil }, by: \.groupID)
        for (id, members) in groups {
            guard let id, let rounds = members.first?.groupRounds,
                  members.allSatisfy({ $0.groupRounds == rounds && $0.groupKind == members.first?.groupKind }),
                  (1...20).contains(rounds) else { return nil }
            if rounds >= 3 {
                for i in reduced.indices where reduced[i].groupID == id {
                    reduced[i].groupRounds = rounds - 1
                }
                didReduce = true
            }
        }
        for index in reduced.indices where reduced[index].kind == .exercise && reduced[index].resolvedPhase == .main && reduced[index].groupID == nil {
            guard reduced[index].individualSetTargets?.isEmpty != false,
                  let sets = reduced[index].setCount, (1...30).contains(sets) else { return nil }
            if sets >= 3 {
                reduced[index].setCount = sets - 1
                didReduce = true
            }
        }
        guard didReduce, ATHLTHPlanDraftValidator.nativeBlockIssues(reduced).isEmpty,
              let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: reduced),
              seconds < oldSeconds, seconds >= 600 else { return nil }
        let minutes = Int(ceil(seconds / 60))
        guard minutes < previous else { return nil }
        var edited = workout
        ATHLTHUnifiedWorkout.apply(blocks: reduced, title: workout.title, routeID: nil,
            estimatedMinutes: minutes, to: &edited)
        return edited.kind == workout.kind ? edited : nil
    }

    static func shorter(_ workout: PlannedSession, minutes: Int) -> PlannedSession? {
        if workout.kind == .strength {
            guard let edited = reducedStrength(workout), edited.durationMinutes == minutes else { return nil }
            return edited
        }
        guard [.running, .walking].contains(workout.kind),
              !workout.isExplicitRestDay, workout.cancelledAt == nil,
              workout.trainTogetherMode == nil, workout.routeID == nil,
              workout.recoveryAdjustedAt == nil,
              workout.targetDistanceKilometers == nil,
              workout.targetPaceSecondsPerKilometer == nil,
              workout.ghostTargetDurationSeconds == nil,
              workout.runningWorkout == nil, workout.runningWorkouts?.isEmpty != false,
              workout.exercises.isEmpty,
              let previous = workout.durationMinutes, minutes >= 10,
              minutes < previous else { return nil }
        var edited = workout
        let blocks = workout.resolvedWorkoutBlocks
        if !blocks.isEmpty {
            let mainIndices = blocks.indices.filter { blocks[$0].resolvedPhase == .main }
            guard mainIndices.count == 1, let index = mainIndices.first,
                  ATHLTHUniversalCoachPolicy.canTransferCardio(workout),
                  blocks.allSatisfy({
                      $0.kind == .run && $0.groupID == nil && $0.groupKind == nil &&
                      $0.distanceMeters == nil && $0.targetPaceSecondsPerKilometer == nil &&
                      $0.targetPaceMaxSecondsPerKilometer == nil && $0.manuallyAdvance != true &&
                      $0.assessmentMethod == nil && $0.intervalGhostConfiguration == nil &&
                      ($0.targetEffortRPE ?? 3) <= 4 && ($0.targetHeartRateZone ?? 0) <= 2 &&
                      ($0.resolvedPhase == .main || $0.resolvedPhase == .warmup || $0.resolvedPhase == .cooldown) &&
                      $0.durationSeconds.map { $0.isFinite && $0 > 0 } == true
                  }),
                  let total = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks),
                  abs(total - Double(previous) * 60) <= 60,
                  let main = blocks[index].durationSeconds else { return nil }
            let reduction = total - Double(minutes) * 60
            guard reduction > 0, main - reduction >= 300 else { return nil }
            var adjusted = blocks
            adjusted[index].durationSeconds = main - reduction
            guard ATHLTHPlanDraftValidator.nativeBlockIssues(adjusted).isEmpty else { return nil }
            edited.workoutBlocks = adjusted
        } else {
            guard workout.targetPaceSecondsPerKilometer == nil else { return nil }
        }
        edited.durationMinutes = minutes
        return edited
    }

    static func permitsCoachMove(to date: Date, in plan: TrainingPlan, calendar: Calendar = .current) -> Bool {
        guard let start = plan.startDate,
              ATHLTHTrainingPlanSchedule.contains(date, start: start, end: plan.endDate,
                  weekCount: plan.weeks.count, calendar: calendar) else { return false }
        // Coach intake stores calendar weekdays. Older manually authored
        // plans may use a different convention; do not reinterpret them.
        guard let profile = plan.builderProfile, profile.coachPreferences != nil,
              !profile.preferredDayIndexes.isEmpty else { return true }
        let weekday = ((calendar.component(.weekday, from: date) + 5) % 7) + 1
        return profile.preferredDayIndexes.contains(weekday)
    }

    struct Day {
        let week: Int
        let date: Date
        let sessions: [PlannedSession]
    }

    static func missedRequest(_ notes: String) -> Bool {
        let input = notes.lowercased()
        return ["missed", "skipped", "gikk glipp", "ikke gjennomført", "uteblitt",
                "hoppet over", "rakk ikke", "fikk ikke trent"].contains { input.contains($0) }
    }

    static func horizon(_ notes: String) -> Int {
        let input = notes.lowercased()
        return ["next two weeks", "next 14 days", "neste to uker", "neste 14 dager", "kommende to uker"]
            .contains { input.contains($0) } ? 14 : 7
    }

    static func calendarDays(in plan: TrainingPlan, calendar: Calendar) -> [Day] {
        guard let start = plan.startDate else { return [] }
        let first = calendar.startOfDay(for: start)
        var days: [Day] = []
        for week in plan.weeks where week.weekNumber > 0 && week.weekNumber <= plan.weeks.count {
            for day in week.days where (1...7).contains(day.dayIndex) {
                let offset = (week.weekNumber - 1) * 7 + day.dayIndex - 1
                guard let date = calendar.date(byAdding: .day, value: offset, to: first),
                      ATHLTHTrainingPlanSchedule.contains(date, start: start, end: plan.endDate,
                          weekCount: plan.weeks.count, calendar: calendar) else { continue }
                days.append(Day(week: week.weekNumber, date: date, sessions: day.sessions))
            }
        }
        return days.sorted { $0.date < $1.date }
    }

    // Also protect a date occupied by a workout moved from another day.
    static func occupiedDates(in plan: TrainingPlan, calendar: Calendar) -> Set<Date> {
        Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).compactMap { workout in
            guard workout.cancelledAt == nil, let date = workout.scheduledStart else { return nil }
            return calendar.startOfDay(for: date)
        })
    }

    static func candidates(in plan: TrainingPlan, eligibleIDs: Set<UUID>,
                           notes: String, skippedIDs: Set<UUID> = [], now: Date = Date(),
                           calendar: Calendar = .current,
                           aerobicEvidence: [ATHLTHCoachMode: ATHLTHUniversalCoachPolicy.AerobicEvidence] = [:]) -> [CoachPlanChange] {
        func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
        guard plan.startDate != nil else { return [] }
        let text = notes.lowercased()
        let lighter = ["shorter", "reduce", "less", "easier", "lighter", "kortere", "reduser", "roligere", "lettere", "mindre"].contains { text.contains($0) }
        let rest = ["recovery day", "rest day", "hviledag", "sykdom", "illness"].contains { text.contains($0) }
        let move = ["move ", "reschedule", "postpone", "flytt", "utsett", "busy", "travel", "travelt", "reise"].contains { text.contains($0) }
        let missed = missedRequest(notes)
        let todayOnly = text.contains("i dag") || text.contains("today")
        let evidenceReview = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            ["review", "gjennomgå", "vurder", "oppdater"].contains { text.contains($0) }
        let today = calendar.startOfDay(for: now)
        let all = calendarDays(in: plan, calendar: calendar)
        let occupied = occupiedDates(in: plan, calendar: calendar)
        guard let end = calendar.date(byAdding: .day, value: horizon(notes), to: today) else { return [] }
        // Use effective dates even if the stored day and scheduled date differ.
        var neighbors: [Date: [PlannedSession]] = [:]
        for day in all {
            for workout in day.sessions where !workout.isExplicitRestDay &&
                workout.cancelledAt == nil && !skippedIDs.contains(workout.id) {
                let date = calendar.startOfDay(for: workout.scheduledStart ?? day.date)
                neighbors[date, default: []].append(workout)
            }
        }
        var results: [CoachPlanChange] = []
        for day in all where day.date >= today && day.date < end {
            if todayOnly && day.date != today { continue }
            for workout in day.sessions where eligibleIDs.contains(workout.id) && !skippedIDs.contains(workout.id) {
                guard !workout.isExplicitRestDay, workout.cancelledAt == nil, workout.trainTogetherMode == nil,
                      workout.scheduledStart.map({ calendar.isDate($0, inSameDayAs: day.date) }) ?? true else { continue }
                if lighter && !rest, let duration = workout.durationMinutes,
                   let reduced = reducedStrength(workout), let shortened = reduced.durationMinutes {
                    results.append(CoachPlanChange(kind: .adjustDuration, sessionID: workout.id,
                        sourceDate: day.date, title: workout.title,
                        summary: tr("Lower training volume · \(duration) → \(shortened) min", "Lavere treningsvolum · \(duration) → \(shortened) min"),
                        reason: tr("Reduce a working set or a complete round when at least three are planned. Keep exercise choices, load and between-round rest unchanged.",
                                   "Reduser ett arbeidssett eller en hel runde når minst tre er planlagt. Behold øvelser, vekt og rundepauser."),
                        durationMinutes: shortened))
                } else if lighter && !rest, let duration = workout.durationMinutes,
                   let shortened = ATHLTHUniversalCoachPolicy.shorterReviewDuration(duration),
                   shorter(workout, minutes: shortened) != nil {
                    results.append(CoachPlanChange(kind: .adjustDuration, sessionID: workout.id,
                        sourceDate: day.date, title: workout.title,
                        summary: "\(duration) → \(shortened) min",
                        reason: tr("Shortens the actual continuous workout.", "Forkorter selve den sammenhengende økten."),
                        durationMinutes: shortened))
                }
                if evidenceReview && !lighter && !rest && !move && !missed,
                   workout.kind == .running, day.date <= (calendar.date(byAdding: .day, value: 2, to: today) ?? today),
                   aerobicEvidence[.running]?.reviewBeforeExtending == true,
                   let duration = workout.durationMinutes,
                   let shortened = ATHLTHUniversalCoachPolicy.shorterReviewDuration(duration),
                   shorter(workout, minutes: shortened) != nil {
                    results.append(CoachPlanChange(kind: .adjustDuration, sessionID: workout.id,
                        sourceDate: day.date, title: workout.title,
                        summary: "\(duration) → \(shortened) min",
                        reason: tr("Your latest recorded run exceeded previous comparable exposure. Consider a shorter easy run; this is a review prompt, not a recovery diagnosis.",
                                   "Siste registrerte løpetur oversteg tidligere sammenlignbar løpsmengde. Vurder en kortere rolig økt; dette er et forslag, ikke en vurdering av medisinsk restitusjon."),
                        durationMinutes: shortened))
                }
                guard move || rest || missed else { continue }
                if rest && day.date != today { continue }
                let blocks = workout.resolvedWorkoutBlocks
                let demanding = ATHLTHUniversalCoachPolicy.isDemanding(blocks)
                let muscles = ATHLTHCoachScheduleVariety.muscleKeys(blocks)
                func crowding(at date: Date) -> Int {
                    var result = 0
                    for offset in [-1, 1] {
                        guard let date = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
                        for other in neighbors[date] ?? [] where other.id != workout.id {
                            let otherBlocks = other.resolvedWorkoutBlocks
                            result += muscles.intersection(ATHLTHCoachScheduleVariety.muscleKeys(otherBlocks)).count * 5
                            if demanding && ATHLTHUniversalCoachPolicy.isDemanding(otherBlocks) { result += 30 }
                            if workout.kind == other.kind && [.running, .strength].contains(workout.kind) { result += 5 }
                        }
                    }
                    return result
                }
                let before = crowding(at: day.date)
                let targets = all.compactMap { target -> (day: Day, score: Int)? in
                    guard target.week == day.week, target.date > day.date, target.date < end,
                          target.sessions.isEmpty, !occupied.contains(target.date),
                          permitsCoachMove(to: target.date, in: plan, calendar: calendar) else { return nil }
                    let score = crowding(at: target.date)
                    guard score <= before, !missed || move || rest || score < before else { return nil }
                    return (target, score)
                }
                if let target = targets.min(by: {
                    $0.score == $1.score ? $0.day.date < $1.day.date : $0.score < $1.score
                })?.day {
                    results.append(CoachPlanChange(kind: .moveWorkout, sessionID: workout.id,
                        sourceDate: day.date, targetDate: target.date, title: workout.title,
                        summary: tr("Move to \(target.date.formatted(date: .abbreviated, time: .omitted))",
                                    "Flytt til \(target.date.formatted(date: .abbreviated, time: .omitted))"),
                        reason: tr("Empty day in the same week, without increasing the adjacent-load score. No catch-up workout is added.",
                                   "En tom dag i samme uke, uten økning i beregnet belastning på tilstøtende dager. Ingen ekstra økt legges inn.")))
                }
            }
        }
        return Array(results.prefix(24))
    }
}

@MainActor
final class CoachPlanAdaptationService {
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    func generate(
        request: CoachPlanAdaptationRequest,
        plan: TrainingPlan? = nil,
        eligibleIDs: Set<UUID> = [],
        skippedIDs: Set<UUID> = [],
        aerobicEvidence: [ATHLTHCoachMode: ATHLTHUniversalCoachPolicy.AerobicEvidence] = [:]
    ) async throws -> CoachPlanChangeProposal {
        let candidates: [CoachPlanChange]
        if let plan, plan.id == request.planID, plan.version == request.planVersion {
            candidates = ATHLTHCoachAdaptationPolicy.candidates(in: plan, eligibleIDs: eligibleIDs, notes: request.userNotes, skippedIDs: skippedIDs, aerobicEvidence: aerobicEvidence)
        } else { candidates = [] }
        try Task.checkCancellation()
        // Only generic review requests may use local tie-breaking among
        // equivalent same-day proposals. Explicit targeted edits, date
        // changes and deterministic eligibility stay authoritative.
        var selected = candidates.first
        if let first = selected,
           ["", "review plan", "review my plan", "gjennomgå planen", "vurder planen"].contains(
                request.userNotes.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
            let peers = Array(candidates.filter {
                $0.sourceDate == first.sourceDate && $0.kind == first.kind
            }.prefix(6))
            let labels = peers.map { $0.title + " | " + $0.summary + " | " + $0.reason }
            if let ranking = try await ATHLTHIntelligenceEngine.localPlanningOrder(options: labels,
                context: "Rank only these already validated review proposals for the same day and change type. Favor conservative changes. Do not invent or edit a proposal."),
               let index = ranking.first, peers.indices.contains(index) {
                selected = peers[index]
            }
        }
        try Task.checkCancellation()
        return CoachPlanChangeProposal(
            planID: request.planID, planVersion: request.planVersion,
            headline: ATHLTHLocalization.choose(english: "Local plan review", norwegian: "Lokal plangjennomgang"),
            rationale: ATHLTHLocalization.choose(
                english: "Completed and past workouts remain unchanged. Review the actual change before accepting.",
                norwegian: "Gjennomførte og tidligere økter beholdes. Kontroller den faktiske endringen før du godkjenner."),
            changes: selected.map { [$0] } ?? [])
    }

    static func makeRequest(
        plan: TrainingPlan,
        goals: [ATHLTHGoal],
        recentTraining: [String],
        userNotes: String
    ) -> CoachPlanAdaptationRequest {
        let calendar = Calendar.current
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"

        let days = plan.weeks.flatMap { week in
            week.days.map { day in
                let date: Date?
                if let start = plan.startDate {
                    let offset =
                        max(week.weekNumber - 1, 0) * 7 +
                        max(day.dayIndex - 1, 0)
                    date = calendar.date(
                        byAdding: .day,
                        value: offset,
                        to: calendar.startOfDay(for: start)
                    )
                } else {
                    date = nil
                }

                return CoachPlanAdaptationDayInput(
                    weekNumber: week.weekNumber,
                    dayIndex: day.dayIndex,
                    date: date.map { dayFormatter.string(from: $0) },
                    title: day.title,
                    sessions: day.sessions.map { session in
                        CoachPlanAdaptationSessionInput(
                            id: session.id,
                            title: session.title,
                            kind: session.kind.rawValue,
                            durationMinutes: session.durationMinutes,
                            scheduledStart: session.scheduledStart.map {
                                ISO8601DateFormatter().string(from: $0)
                            },
                            notes: session.notes
                        )
                    }
                )
            }
        }

        return CoachPlanAdaptationRequest(
            planID: plan.id,
            planVersion: plan.version,
            planTitle: plan.title,
            planStartDate: plan.startDate.map {
                dayFormatter.string(from: $0)
            },
            planEndDate: plan.endDate.map {
                dayFormatter.string(from: $0)
            },
            today: dayFormatter.string(from: Date()),
            days: days,
            goals: goals.prefix(8).map(AIProgramGoalInput.init),
            recentTraining: Array(recentTraining.prefix(20)),
            userNotes: String(userNotes.prefix(1200))
        )
    }
}

enum CoachPlanAdaptationError: LocalizedError {
    case noActivePlan
    case noChanges

    var errorDescription: String? {
        switch self {
        case .noActivePlan:
            return "You need an active training plan before Coach can adapt it."
        case .noChanges:
            return "Coach did not find a useful plan change right now."
        }
    }
}
