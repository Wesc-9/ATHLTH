import Foundation

/// A transparent, read-only scheduling review. It intentionally does not
/// infer recovery, injury risk, heart-rate zones or exercise intensity when
/// the plan doesn't contain enough data. It never mutates the plan.
enum ATHLTHPlanWeekBalanceAdvisor {
    /// Count explicit planned working sets/rounds by primary muscle tag.
    /// One exercise may target multiple muscles; totals are not additive.
    /// Timed AMRAP/EMOM, dropsets and unknown prescriptions are excluded
    /// rather than inventing a conventional set equivalent.
    struct MuscleVolume {
        var setsByMuscle: [String: Int] = [:]
        // Secondary tags are recorded separately, never added as full
        // direct sets or interpreted as measured muscle fatigue.
        var secondarySetsByMuscle: [String: Int] = [:]
        var unclassifiedExercises = 0
        var nonComparableExercises = 0
    }

    static func muscleVolume(workouts: [PlannedSession]) -> MuscleVolume {
        var report = MuscleVolume()
        for workout in workouts where !workout.isExplicitRestDay && workout.cancelledAt == nil {
            for block in workout.resolvedWorkoutBlocks where block.kind == .exercise && block.resolvedPhase == .main {
                guard block.groupKind == nil || block.groupKind == .circuit || block.groupKind == .superset,
                      (block.repetitions ?? 0) > 0 else {
                    report.nonComparableExercises += 1
                    continue
                }
                let sets: Int
                if block.groupID != nil {
                    sets = max(1, min(20, block.groupRounds ?? 1))
                } else if let targets = block.individualSetTargets, !targets.isEmpty {
                    // Explicit per-set prescriptions may include warm-ups.
                    // Avoid treating those as working sets if not comparable.
                    report.nonComparableExercises += 1
                    continue
                } else {
                    sets = max(1, min(20, block.setCount ?? 1))
                }
                let muscles = Set((block.exerciseSnapshot?.primaryMuscles ?? [])
                    .map(ATHLTHExerciseReferenceResolver.key).filter { !$0.isEmpty })
                if muscles.isEmpty {
                    report.unclassifiedExercises += 1
                }
                for muscle in muscles { report.setsByMuscle[muscle, default: 0] += sets }
                let secondary = Set((block.exerciseSnapshot?.secondaryMuscles ?? [])
                    .map(ATHLTHExerciseReferenceResolver.key).filter { !$0.isEmpty }).subtracting(muscles)
                for muscle in secondary { report.secondarySetsByMuscle[muscle, default: 0] += sets }
            }
        }
        return report
    }

    struct Finding: Identifiable, Equatable {
        enum Kind: String {
            case mixedDay
            case consecutiveRuns
            case consecutiveStrength
            case crowdedWeek
            case longDay
        }

        let kind: Kind
        let dayIndex: Int
        let title: String
        let detail: String

        var id: String { "\(kind.rawValue)-\(dayIndex)" }
    }

    struct Report {
        let weekNumber: Int
        let runningCount: Int
        let strengthCount: Int
        let otherCount: Int
        let scheduledDays: Int
        let knownDurationMinutes: Int
        let sessionsWithoutDuration: Int
        let findings: [Finding]

        var sessionCount: Int {
            runningCount + strengthCount + otherCount
        }

        /// Display as a complete total only when all sessions have a duration.
        var completePlannedMinutes: Int? {
            sessionsWithoutDuration == 0 ? knownDurationMinutes : nil
        }
    }

    /// The one finding to mention without being asked. A combined day is
    /// normal in ATHLTH and is left to the full review.
    static func mostUseful(in findings: [Finding]) -> Finding? {
        for kind in [Finding.Kind.longDay, .consecutiveRuns, .consecutiveStrength, .crowdedWeek] {
            if let finding = findings.first(where: { $0.kind == kind }) { return finding }
        }
        return nil
    }

    static func inspect(_ week: TrainingPlanWeek) -> Report {
        let ordered = week.days.sorted { $0.dayIndex < $1.dayIndex }
        let allSessions = ordered.flatMap(\.sessions)
        let runs = allSessions.filter { $0.kind == .running }
        let strength = allSessions.filter { $0.kind == .strength }
        let knownMinutes = allSessions.compactMap { workout -> Int? in
            guard let value = workout.durationMinutes, value > 0 else {
                return nil
            }
            return value
        }

        let runDays = Set(ordered.filter { $0.sessions.contains(where: { $0.kind == .running }) }.map(\.dayIndex))
        let strengthDays = Set(ordered.filter { $0.sessions.contains(where: { $0.kind == .strength }) }.map(\.dayIndex))
        let activeDays = Set(ordered.filter { day in
            day.sessions.contains { $0.kind == .running || $0.kind == .strength }
        }.map(\.dayIndex))

        var findings: [Finding] = []

        for day in ordered where (1...7).contains(day.dayIndex) {
            let runCount = day.sessions.filter { $0.kind == .running }.count
            let strengthCount = day.sessions.filter { $0.kind == .strength }.count

            if runCount > 0 && strengthCount > 0 {
                findings.append(Finding(
                    kind: .mixedDay,
                    dayIndex: day.dayIndex,
                    title: ATHLTHLocalization.choose(
                        english: "Running and strength on the same day",
                        norwegian: "Løping og styrke på samme dag"
                    ),
                    detail: ATHLTHLocalization.choose(
                        english: "Consider whether you have enough time and whether the order fits your goal. This combination is not necessarily a problem.",
                        norwegian: "Vurder om du har nok tid, og om rekkefølgen passer målet. Kombinasjonen er ikke nødvendigvis et problem."
                    )
                ))
            }

            // Only present exact time totals when *all* sessions on this day
            // have a valid planned duration; never fill missing minutes.
            if !day.sessions.isEmpty,
               day.sessions.allSatisfy({ ($0.durationMinutes ?? 0) > 0 }) {
                let total = day.sessions.compactMap(\.durationMinutes).reduce(0, +)
                if total >= 150 {
                    findings.append(Finding(
                        kind: .longDay,
                        dayIndex: day.dayIndex,
                        title: ATHLTHLocalization.choose(
                            english: "A long training day",
                            norwegian: "En lang treningsdag"
                        ),
                        detail: ATHLTHLocalization.choose(
                            english: "\(total) minutes are scheduled. Check your time budget and the sessions' purpose.",
                            norwegian: "\(total) minutter er planlagt. Kontroller tidsbudsjettet og formålet med øktene."
                        )
                    ))
                }
            }
        }

        // Check only runs that can actually be identified as running;
        // do not classify mobility, walking or custom sessions as hard work.
        for (set, kind, minimum) in [
            (runDays, Finding.Kind.consecutiveRuns, 3),
            (strengthDays, Finding.Kind.consecutiveStrength, 3),
            (activeDays, Finding.Kind.crowdedWeek, 5)
        ] {
            var streak = 0
            var reported = false
            for index in 1...7 {
                if set.contains(index) {
                    streak += 1
                    if streak >= minimum && !reported {
                        let title: String
                        let detail: String
                        switch kind {
                        case .consecutiveRuns:
                            title = ATHLTHLocalization.choose(
                                english: "Running on consecutive days",
                                norwegian: "Løping flere dager på rad"
                            )
                            detail = ATHLTHLocalization.choose(
                                english: "Check that the run sessions have different purposes. Intensity cannot be determined from a running label alone.",
                                norwegian: "Kontroller at løpeøktene har ulike formål. Intensitet kan ikke avgjøres av at en økt er merket løping."
                            )
                        case .consecutiveStrength:
                            title = ATHLTHLocalization.choose(
                                english: "Strength on consecutive days",
                                norwegian: "Styrke flere dager på rad"
                            )
                            detail = ATHLTHLocalization.choose(
                                english: "Review which muscles are trained on these days. Different muscle groups can be intentional.",
                                norwegian: "Se over hvilke muskelgrupper som trenes. Ulike muskelgrupper kan være helt tilsiktet."
                            )
                        case .crowdedWeek:
                            title = ATHLTHLocalization.choose(
                                english: "Several training days in a row",
                                norwegian: "Mange treningsdager på rad"
                            )
                            detail = ATHLTHLocalization.choose(
                                english: "Check whether this run of training days matches your available time and preferences.",
                                norwegian: "Vurder om treningsdagene samsvarer med tid og ønsker."
                            )
                        default:
                            continue
                        }
                        findings.append(Finding(
                            kind: kind,
                            dayIndex: index,
                            title: title,
                            detail: detail
                        ))
                        reported = true
                    }
                } else {
                    streak = 0
                    reported = false
                }
            }
        }

        return Report(
            weekNumber: week.weekNumber,
            runningCount: runs.count,
            strengthCount: strength.count,
            otherCount: allSessions.count - runs.count - strength.count,
            scheduledDays: ordered.filter { !$0.sessions.isEmpty }.count,
            knownDurationMinutes: knownMinutes.reduce(0, +),
            sessionsWithoutDuration: allSessions.count - knownMinutes.count,
            findings: findings.sorted {
                $0.dayIndex == $1.dayIndex
                    ? $0.kind.rawValue < $1.kind.rawValue
                    : $0.dayIndex < $1.dayIndex
            }
        )
    }
}
