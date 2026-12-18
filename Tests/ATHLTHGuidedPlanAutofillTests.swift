import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHGuidedPlanAutofillTests: XCTestCase {
    private func runningSession(_ title: String = "Rolig løp") -> AIProgramDraftSession {
        AIProgramDraftSession(
            title: title,
            kind: WorkoutKind.running.rawValue,
            durationMinutes: 30,
            targetDistanceKilometers: 5,
            targetPaceSecondsPerKilometer: nil,
            notes: nil,
            exercises: [],
            blocks: nil
        )
    }

    private func aiDraft(weeks: Int) -> AIProgramDraft {
        AIProgramDraft(
            title: "AI proposal",
            summary: "Review before using",
            weeks: (1...weeks).map { week in
                AIProgramDraftWeek(
                    weekNumber: week,
                    title: "Week \(week)",
                    days: (1...7).map { weekday in
                        AIProgramDraftDay(
                            dayIndex: weekday,
                            title: "Day \(weekday)",
                            sessions: weekday == 1 ? [runningSession()] : []
                        )
                    }
                )
            }
        )
    }

    func testCompletedRunReviewUsesEarlierSameEnvironmentEvidence() throws {
        let now = Date(timeIntervalSince1970: 2_050_000_000)
        typealias Sample = ATHLTHCoachRunningIntelligence.Exposure
        func run(daysAgo: Int, duration: Double = 1800, distance: Double? = 4000, indoor: Bool? = false) -> Sample {
            let end = now.addingTimeInterval(-Double(daysAgo) * 86_400)
            return Sample(id: UUID(), start: end.addingTimeInterval(-duration), end: end,
                          duration: duration, distanceMeters: distance, indoor: indoor)
        }
        let current = run(daysAgo: 2, duration: 2400, distance: 5000)
        let prior = run(daysAgo: 8)
        let review = try XCTUnwrap(ATHLTHCoachRunningIntelligence.review(current: current,
            history: [prior, prior, current, run(daysAgo: 1), run(daysAgo: 40),
                      run(daysAgo: 4, indoor: true), run(daysAgo: 6, indoor: nil)], now: now))
        XCTAssertEqual(review.previousRuns, 1)
        XCTAssertEqual(review.previousLongestMinutes, 30)
        XCTAssertTrue(review.longerThanPrevious)
        XCTAssertTrue(review.fartherThanPrevious)
        let unknown = run(daysAgo: 2, distance: nil, indoor: nil)
        let noComparison = try XCTUnwrap(ATHLTHCoachRunningIntelligence.review(current: unknown, history: [prior], now: now))
        XCTAssertEqual(noComparison.previousRuns, 0)
        XCTAssertNil(noComparison.distanceMeters)
        XCTAssertFalse(noComparison.fartherThanPrevious)
    }

    func testEasyRunProgressionRequiresTwoLinkedComparableRunsAndPreservesPhases() throws {
        let now = Date(timeIntervalSince1970: 2_050_000_000)
        func session() -> PlannedSession {
            var workout = PlannedSession(id: UUID(), title: "Easy", kind: .running, scheduledStart: nil,
                durationMinutes: 30, targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                routeID: nil, exercises: [], notes: nil)
            let phases: [WorkoutPhaseKind] = [.warmup, .main, .cooldown]
            workout.workoutBlocks = phases.enumerated().map { index, phase in
                var block = WorkoutTemplateBlock(sequence: index + 1, kind: .run, title: "Run", exerciseSlug: nil,
                    distanceMeters: nil, repetitions: nil, durationSeconds: [300.0, 1200, 300][index],
                    targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: phase)
                block.isIndoor = false
                block.cardioActivity = .running
                block.targetEffortRPE = 3
                return block
            }
            return workout
        }
        let target = session()
        func sample(_ days: Int, seconds: Double = 1800, indoor: Bool = false) -> ATHLTHCoachRunningIntelligence.ProgressionEvidence {
            let end = now.addingTimeInterval(-Double(days) * 86400)
            return .init(prescribed: session(), recorded: .init(id: UUID(),
                start: end.addingTimeInterval(-seconds), end: end, duration: seconds, distanceMeters: nil, indoor: indoor))
        }
        let first = sample(3), second = sample(7)
        XCTAssertNil(ATHLTHCoachRunningIntelligence.durationProgression(target, evidence: [first, first], now: now))
        XCTAssertNil(ATHLTHCoachRunningIntelligence.durationProgression(target, evidence: [first, sample(7, indoor: true)], now: now))
        XCTAssertNil(ATHLTHCoachRunningIntelligence.durationProgression(target, evidence: [first, sample(7, seconds: 900)], now: now))
        let result = try XCTUnwrap(ATHLTHCoachRunningIntelligence.durationProgression(target, evidence: [first, second], now: now))
        XCTAssertEqual(result.beforeSeconds, 1800)
        XCTAssertEqual(result.afterSeconds, 1860)
        XCTAssertEqual(result.workout.workoutBlocks?[0], target.workoutBlocks?[0])
        XCTAssertEqual(result.workout.workoutBlocks?[2], target.workoutBlocks?[2])
        XCTAssertEqual(result.workout.workoutBlocks?[1].targetEffortRPE, 3)
        XCTAssertEqual(result.workout.durationMinutes, 31)
        XCTAssertEqual(result.workout.id, target.id)
    }

    func testOutdoorAllocationBalancesPrefixesAndPreservesFixedRecipes() {
        for percent in [0, 25, 50, 75, 100] {
            var outdoor = 0
            for count in 1...20 {
                if ATHLTHUniversalCoachPolicy.wantsOutdoor(nextCount: count, outdoorCount: outdoor, percent: percent) {
                    outdoor += 1
                }
                XCTAssertEqual(outdoor, (count * percent + 50) / 100)
            }
        }
        var run = PlannedSession(id: UUID(), title: "Run", kind: .running, scheduledStart: nil,
            durationMinutes: 30, targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil)
        var block = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Easy run", exerciseSlug: nil,
            distanceMeters: nil, repetitions: nil, durationSeconds: 1800, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main)
        run.workoutBlocks = [block]
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.canTransferCardio(run))
        block.treadmillInclinePercent = 3
        run.workoutBlocks = [block]
        XCTAssertFalse(ATHLTHUniversalCoachPolicy.canTransferCardio(run))
        block.treadmillInclinePercent = nil
        run.workoutBlocks = [block]
        run.routeID = UUID()
        XCTAssertFalse(ATHLTHUniversalCoachPolicy.canTransferCardio(run))
    }

    func testRunningBaselineSeparatesEnvironmentAndRejectsMissingOrDuplicateEvidence() throws {
        let now = Date(timeIntervalSince1970: 2_050_000_000)
        typealias Sample = ATHLTHCoachRunningIntelligence.Exposure
        func run(_ days: Int, _ seconds: Double, _ distance: Double?, _ indoor: Bool?) -> Sample {
            let end = now.addingTimeInterval(-Double(days) * 86_400)
            return Sample(id: UUID(), start: end.addingTimeInterval(-seconds), end: end,
                duration: seconds, distanceMeters: distance, indoor: indoor)
        }
        let first = run(3, 1800, 5000, false)
        let second = run(7, 2400, 6000, false)
        let history = [first, first, second, run(1, 3600, 8000, true),
            run(2, 1200, nil, nil), run(40, 7200, 10000, false), run(-1, 1200, 3000, false)]
        let baseline = try XCTUnwrap(ATHLTHCoachRunningIntelligence.environmentBaseline(history: history, indoor: false, now: now))
        XCTAssertEqual(baseline.recordedRuns, 2)
        XCTAssertEqual(baseline.medianMinutes, 35)
        XCTAssertEqual(baseline.medianDistanceMeters, 5500)
        XCTAssertEqual(baseline.medianObservedPace, 380)
        XCTAssertNil(ATHLTHCoachRunningIntelligence.environmentBaseline(history: history, indoor: true, now: now))
        let missing = try XCTUnwrap(ATHLTHCoachRunningIntelligence.environmentBaseline(
            history: [first, run(5, 1200, nil, false)], indoor: false, now: now))
        XCTAssertNil(missing.medianDistanceMeters)
        XCTAssertNil(missing.medianObservedPace)
    }

    func testCoachFillsOnlyMissingSessionsAndRespectsWeeklyTarget() {
        XCTAssertEqual(ATHLTHGuidedPlanAutofill.remainingTrainingKeys(target: 3, existing: 1, orderedEmptyKeys: [3, 5, 6]), [3, 5])
        XCTAssertEqual(ATHLTHGuidedPlanAutofill.remainingTrainingKeys(target: 3, existing: 3, orderedEmptyKeys: [2, 4]), [])
        XCTAssertEqual(ATHLTHGuidedPlanAutofill.remainingTrainingKeys(target: 3, existing: 4, orderedEmptyKeys: [2, 4]), [])
        XCTAssertEqual(ATHLTHGuidedPlanAutofill.rebuildTrainingKeys(weeks: 2, preferredDays: [1, 3, 5], eligibleKeys: Set(2...14)), [3, 5, 8, 10, 12])
    }

    func testRestOnlyProposalIsValidOnlyForExplicitRestFill() throws {
        let draft = ATHLTHGuidedPlanAutofill.restOnlyDraft(weeks: 2)
        XCTAssertTrue(ATHLTHPlanDraftValidator.issues(in: draft, expectedWeeks: 2, requireFullWeeks: true).contains("no_sessions"))
        XCTAssertTrue(ATHLTHPlanDraftValidator.issues(in: draft, expectedWeeks: 2, requireFullWeeks: true, allowRestOnly: true).isEmpty)
        let proposal = try ATHLTHGuidedPlanAutofill.propose(draft, existing: [:], protectedWeekdays: [], weekCount: 2, defaultSessionMinutes: 30)
        XCTAssertEqual(proposal.restDays, 14)
        XCTAssertEqual(proposal.addedWorkouts, 0)
    }

    func testCoachAvoidsRepeatingYesterdayAndRespectsPlanStart() {
        let history = [(position: 0, sessions: ["Full body: Squat, Bench press"])]
        let repeated = ATHLTHCoachScheduleVariety.penalty(title: "Full body", exerciseNames: ["Squat"], at: 1, history: history)
        let alternative = ATHLTHCoachScheduleVariety.penalty(title: "Pull", exerciseNames: ["Cable row"], at: 1, history: history)
        XCTAssertGreaterThan(repeated, alternative)
        XCTAssertGreaterThan(
            ATHLTHCoachScheduleVariety.musclePenalty(["quadriceps"], at: 1, history: [0: ["quadriceps"]]),
            ATHLTHCoachScheduleVariety.musclePenalty(["chest"], at: 1, history: [0: ["quadriceps"]]))
        XCTAssertGreaterThan(
            ATHLTHCoachScheduleVariety.goalBonus("Sterkere knebøy", title: "Legs", exerciseNames: ["Goblet Squat"]),
            ATHLTHCoachScheduleVariety.goalBonus("Sterkere knebøy", title: "Pull", exerciseNames: ["Cable row"]))
        XCTAssertEqual(ATHLTHCoachScheduleVariety.position(key: 4, startWeekday: 4), 0)
        XCTAssertEqual(ATHLTHCoachScheduleVariety.position(key: 1, startWeekday: 4), 4)
        XCTAssertTrue(ATHLTHCoachSessionFocus.chest.matches(.chest))
        XCTAssertFalse(ATHLTHCoachSessionFocus.chest.matches(.legs))
        XCTAssertTrue(ATHLTHCoachSessionFocus.speed.matches(.intervalRun))
        XCTAssertFalse(ATHLTHCoachSessionFocus.speed.matches(.easyRun))
    }

    func testCoachDistributionCountsExistingSessionsAndRoundsPlanSlots() {
        let weights = ATHLTHCoachActivityMix.strengthRunning.weights(primaryPercent: 70)
        let targets = ATHLTHCoachActivityQuota.targets(weights: weights, total: 10)
        XCTAssertEqual(targets[.strength], 7)
        XCTAssertEqual(targets[.running], 3)
        XCTAssertEqual(ATHLTHCoachActivityQuota.next(weights: weights, targets: targets, counts: [.strength: 7, .running: 1], previous: .strength), .running)
        let short = ATHLTHCoachActivityQuota.targets(weights: weights, total: 3)
        XCTAssertEqual(short[.strength], 2)
        XCTAssertEqual(short[.running], 1)
        XCTAssertEqual(ATHLTHCoachActivityMix.strength.weights(primaryPercent: 70), [.strength: 100])
        let remaining = ATHLTHCoachActivityQuota.remainingTargets(weights: weights, existing: [.strength: 7, .running: 1], slots: 2)
        XCTAssertEqual(remaining[.running], 2)
        var counts: [WorkoutKind: Int] = [:]
        var sequence: [WorkoutKind] = []
        for _ in 0..<10 {
            guard let next = ATHLTHCoachActivityQuota.nextSpread(targets: targets, counts: counts, previous: sequence.last) else { return XCTFail("Missing slot") }
            counts[next, default: 0] += 1
            sequence.append(next)
        }
        XCTAssertEqual(counts, targets)
        XCTAssertTrue(sequence.prefix(3).contains(.running))
    }

    func testMultipleTrainingModesShareExactlyOneHundredPercent() {
        let initial: [ATHLTHCoachMode: Int] = [.strength: 50, .running: 30, .cycling: 20]
        let changed = ATHLTHCoachModeAllocation.setting(.strength, percent: 70, in: initial)
        XCTAssertEqual(changed[.strength], 70)
        XCTAssertEqual(changed.values.reduce(0, +), 100)
        XCTAssertTrue(changed.values.allSatisfy { $0 > 0 })
        let more = ATHLTHCoachModeAllocation.toggle(.mobility, in: changed)
        XCTAssertEqual(more.count, 4)
        XCTAssertEqual(more.values.reduce(0, +), 100)
        let targets = ATHLTHCoachModeAllocation.targets(weights: initial, total: 10)
        XCTAssertEqual(targets, [.strength: 5, .running: 3, .cycling: 2])
        let remaining = ATHLTHCoachModeAllocation.remaining(weights: initial, existing: [.strength: 5, .running: 2], slots: 3)
        XCTAssertEqual(remaining[.running], 1)
        XCTAssertEqual(remaining[.cycling], 2)
    }

    func testUniversalCoachGoalSpecificPrescriptionsAndRecoveryPolicy() {
        let policy = ATHLTHUniversalCoachPolicy.self
        let beginner = policy.strengthPrescription(intent: .maximalStrength, hasRecordedExperience: false, compound: true, minutes: 45)
        let strength = policy.strengthPrescription(intent: .maximalStrength, hasRecordedExperience: true, compound: true, minutes: 45)
        let hypertrophy = policy.strengthPrescription(intent: .hypertrophy, hasRecordedExperience: true, compound: false, minutes: 45)
        XCTAssertGreaterThan(strength.restSeconds, hypertrophy.restSeconds)
        XCTAssertLessThan(strength.reps, beginner.reps)
        XCTAssertEqual(beginner.sets, 2)
        XCTAssertEqual(policy.intent(goal: "muskelvekst"), .hypertrophy)
        XCTAssertGreaterThan(policy.aerobicDurationPenalty(minutes: 60, recentLongest: 20),
                             policy.aerobicDurationPenalty(minutes: 30, recentLongest: 20))
        XCTAssertGreaterThan(policy.nearbyDemandPenalty(demanding: true, at: 2, history: [1]), 0)
        XCTAssertEqual(policy.nearbyDemandPenalty(demanding: false, at: 2, history: [1]), 0)
        XCTAssertNil(policy.shorterReviewDuration(10))
    }

    func testCoachPeriodizationAndNativeTargetValidation() {
        let policy = ATHLTHUniversalCoachPolicy.self
        XCTAssertEqual(policy.phase(week: 0, totalWeeks: 12), .foundation)
        XCTAssertEqual(policy.phase(week: 3, totalWeeks: 12), .lighter)
        XCTAssertEqual(policy.phase(week: 7, totalWeeks: 12), .lighter)
        XCTAssertEqual(policy.phase(week: 4, totalWeeks: 12), .build)
        XCTAssertEqual(policy.phase(week: 0, totalWeeks: 1), .build)
        var block = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: "Squat",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: 20, loadNote: nil, notes: nil, phase: .main)
        block.setCount = 3
        XCTAssertTrue(ATHLTHPlanDraftValidator.nativeBlockIssues([block]).isEmpty)
        let reduced = policy.reducedStrengthBlocks([block])
        XCTAssertEqual(reduced.first?.setCount, 2)
        XCTAssertEqual(reduced.first?.targetWeightKilograms, 20)
        block.targetWeightKilograms = .infinity
        XCTAssertTrue(ATHLTHPlanDraftValidator.nativeBlockIssues([block]).contains("invalid_native_target"))
    }

    func testAutomaticFrequencyUsesEvidenceOrReportedRoutineWithinRecoveryLimits() {
        let policy = ATHLTHUniversalCoachPolicy.self
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 0, recentAerobicSessions: 0), 2)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 8, recentAerobicSessions: 0), 3)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 12, recentAerobicSessions: 0), 4)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 20, recentAerobicSessions: 0), 5)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 1, recentStrengthDays: 20, recentAerobicSessions: 20), 1)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 20, recentAerobicSessions: 0, experience: "beginner"), 3)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 20, recentAerobicSessions: 0, sessionMinutes: 100), 3)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 20, recentAerobicSessions: 0, reportedWeeklySessions: 2), 2)
        // A confirmed current routine can include workouts outside the app.
        // It sets scheduling frequency, not evidence of exercise capacity.
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 0, recentAerobicSessions: 0, reportedWeeklySessions: 5), 5)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 0, recentAerobicSessions: 0, reportedWeeklySessions: 7), 5)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 0, recentAerobicSessions: 0, experience: "beginner", reportedWeeklySessions: 5), 3)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 0, recentAerobicSessions: 0, sessionMinutes: 100, reportedWeeklySessions: 5), 3)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 0, recentAerobicSessions: 0, reportedWeeklySessions: 5, extraRecovery: true), 3)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 3, recentStrengthDays: 0, recentAerobicSessions: 0, reportedWeeklySessions: 5), 3)
        XCTAssertEqual(policy.automaticWeeklyFrequency(available: 7, recentStrengthDays: 20, recentAerobicSessions: 0, extraRecovery: true), 3)
        let spaced = policy.spacedWeekdays(Array(1...7), count: 3).sorted()
        XCTAssertEqual(spaced.count, 3)
        XCTAssertGreaterThanOrEqual(spaced[1] - spaced[0], 2)
        XCTAssertGreaterThanOrEqual(spaced[2] - spaced[1], 2)
        XCTAssertGreaterThanOrEqual(spaced[0] + 7 - spaced[2], 2)
        XCTAssertEqual(policy.spacedWeekdays([2, 4], count: 3), Set([2, 4]))
    }

    func testCoachNativeCircuitUsesRoundsInsteadOfMultiplyingSets() {
        let stations = (1...3).map { i -> WorkoutTemplateBlock in
            var block = WorkoutTemplateBlock(sequence: i, kind: .exercise, title: "Station \(i)",
                exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
                targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
            block.setCount = 3
            return block
        }
        let grouped = ATHLTHUniversalCoachPolicy.groupedStrength(stations, method: .circuit, rounds: 2, restSeconds: 75)
        XCTAssertEqual(grouped.count, 6)
        XCTAssertEqual(grouped.first?.resolvedPhase, .warmup)
        XCTAssertEqual(grouped.last?.resolvedPhase, .cooldown)
        XCTAssertEqual(Set(grouped.compactMap(\.groupID)).count, 1)
        XCTAssertTrue(grouped.filter { $0.groupID != nil }.allSatisfy { $0.groupRounds == 2 && $0.setCount == nil })
        // Six ten-rep stations (55 seconds each), 75 seconds between
        // rounds, five minutes warm-up and three minutes cooldown.
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: grouped), 885)
        let lighter = ATHLTHUniversalCoachPolicy.reducedStrengthBlocks(grouped)
        XCTAssertEqual(lighter.expandedForExecution().filter { $0.kind == .exercise }.count, 6)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: lighter), 885)
        XCTAssertEqual(grouped.expandedForExecution().filter { $0.kind == .exercise }.count, 6)
        XCTAssertEqual(grouped.expandedForExecution().filter { $0.kind == .rest }.count, 1)
        XCTAssertEqual(ATHLTHCoachMode.classify(blocks: grouped, kind: .strength), .circuit)
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.groupedStrength(Array(stations.prefix(2)), method: .circuit, rounds: 2, restSeconds: 75).isEmpty)
        XCTAssertGreaterThan(ATHLTHUniversalCoachPolicy.methodPenalty(.circuit, intent: .maximalStrength, minutes: 30),
                             ATHLTHUniversalCoachPolicy.methodPenalty(.circuit, intent: .general, minutes: 30))
    }

    func testCoachTimedGroupsUseNativeClocksAndRespectDuration() throws {
        let stations = (1...3).map { i in
            WorkoutTemplateBlock(sequence: i, kind: .exercise, title: "Station \(i)",
                exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
                targetWeightKilograms: 20, loadNote: nil, notes: nil, phase: .main)
        }
        let policy = ATHLTHUniversalCoachPolicy.self
        let emom = policy.timedStrength(stations, method: .emom, hasRecordedExperience: true, minutes: 20)
        let amrap = policy.timedStrength(stations, method: .amrap, hasRecordedExperience: true, minutes: 20)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: emom), 1020)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: amrap), 840)
        XCTAssertTrue(ATHLTHPlanDraftValidator.timedGroupIssues(emom).isEmpty)
        XCTAssertTrue(ATHLTHPlanDraftValidator.timedGroupIssues(amrap).isEmpty)
        XCTAssertTrue(emom.filter { $0.kind == .exercise }.allSatisfy {
            $0.setCount == nil && $0.targetWeightKilograms == nil && $0.groupRounds == 3
        })
        XCTAssertTrue(policy.timedStrength(stations, method: .emom, hasRecordedExperience: false, minutes: 20).isEmpty)
        XCTAssertTrue(policy.timedStrength(stations, method: .emom, hasRecordedExperience: true, minutes: 15).isEmpty)
        var broken = emom
        broken[1].groupClockSeconds = nil
        XCTAssertTrue(ATHLTHPlanDraftValidator.timedGroupIssues(broken).contains("invalid_timed_group_clock"))
        let decoded = try JSONDecoder().decode([WorkoutTemplateBlock].self, from: JSONEncoder().encode(amrap))
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: decoded), 840)
        XCTAssertGreaterThan(policy.methodPreferenceBonus(.emom, goal: "EMOM"), policy.methodPreferenceBonus(.amrap, goal: "EMOM"))
    }

    func testCoachDropSetRequiresVerifiedLoadAndPreservesStageSemantics() {
        let source = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: "Cable curl",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        let policy = ATHLTHUniversalCoachPolicy.self
        XCTAssertTrue(policy.dropSet(source, verifiedLoad: nil).isEmpty)
        XCTAssertTrue(policy.dropSet(source, verifiedLoad: .infinity).isEmpty)
        XCTAssertTrue(policy.dropSetEvidence(history: []).isEmpty)
        let stages = policy.dropSet(source, verifiedLoad: 20)
        XCTAssertEqual(stages.count, 2)
        XCTAssertEqual(stages.compactMap(\.targetWeightKilograms), [16, 12])
        XCTAssertEqual(Set(stages.compactMap(\.groupID)).count, 1)
        XCTAssertTrue(stages.allSatisfy { $0.groupKind == .dropSet && $0.groupRounds == 1 && $0.setCount == nil })
        XCTAssertEqual(stages.expandedForExecution().filter { $0.kind == .exercise }.count, 2)
        XCTAssertEqual(stages.expandedForExecution().filter { $0.kind == .rest }.count, 0)
    }

    func testRecentLongRunDoesNotImmediatelyBecomeNewPlanningBaseline() throws {
        let now = Date(timeIntervalSince1970: 2_050_000_000)
        typealias Sample = ATHLTHCoachRunningIntelligence.Exposure
        func run(hoursAgo: Double, minutes: Int) -> Sample {
            let end = now.addingTimeInterval(-hoursAgo * 3600)
            return Sample(id: UUID(), start: end.addingTimeInterval(-Double(minutes * 60)), end: end,
                duration: Double(minutes * 60), distanceMeters: Double(minutes * 100), indoor: false)
        }
        let latest = run(hoursAgo: 12, minutes: 60)
        let earlier = [run(hoursAgo: 96, minutes: 30), run(hoursAgo: 160, minutes: 35)]
        let review = try XCTUnwrap(ATHLTHCoachRunningIntelligence.recentExposureReview(history: earlier + [latest], now: now))
        XCTAssertTrue(review.longerThanPrevious)
        XCTAssertEqual(review.previousLongestMinutes, 35)
        var evidence = ATHLTHUniversalCoachPolicy.AerobicEvidence()
        for minutes in [30, 30, 35, 60] { evidence.record(minutes: minutes, distanceMeters: nil) }
        evidence.recentExposureReview = review
        XCTAssertTrue(evidence.hasRegularExposure)
        XCTAssertEqual(evidence.planningLongestMinutes, 35)
        let blocks = ATHLTHUniversalCoachPolicy.runningRecipe(requested: 60, evidence: evidence, speedFocus: true)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks), 2100)
        XCTAssertTrue(blocks.allSatisfy { ($0.targetEffortRPE ?? 0) <= 3 })
        XCTAssertNil(ATHLTHCoachRunningIntelligence.recentExposureReview(history: earlier + [latest], now: now.addingTimeInterval(72 * 3600)))
        XCTAssertNil(ATHLTHCoachRunningIntelligence.recentExposureReview(history: [earlier[0], latest], now: now))
    }

    func testCoachAerobicRecipesRespectEvidenceAndActualClock() {
        let policy = ATHLTHUniversalCoachPolicy.self
        var evidence = ATHLTHUniversalCoachPolicy.AerobicEvidence()
        for _ in 0..<4 { evidence.record(minutes: 30, distanceMeters: 4500) }
        XCTAssertTrue(evidence.hasRegularExposure)
        XCTAssertEqual(policy.aerobicBudget(requested: 60, evidence: evidence), 30)
        XCTAssertEqual(policy.aerobicBudget(requested: 60, evidence: evidence, week: 3), 24)
        XCTAssertEqual(policy.aerobicBudget(requested: 60, evidence: nil), 15)
        let novice = policy.runningRecipe(requested: 45, evidence: nil, speedFocus: true)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: novice), 900)
        XCTAssertEqual(ATHLTHCoachMode.classify(blocks: novice, kind: .running), .running)
        XCTAssertTrue(novice.allSatisfy { ($0.targetEffortRPE ?? 0) <= 3 })
        let trained = policy.runningRecipe(requested: 45, evidence: evidence, speedFocus: true)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: trained), 1800)
        XCTAssertTrue(trained.contains { $0.targetEffortRPE == 6 })
        XCTAssertTrue(policy.bikeHIIT(requested: 30, evidence: evidence, equipmentConfirmed: false).isEmpty)
        XCTAssertTrue(policy.bikeHIIT(requested: 30, evidence: nil, equipmentConfirmed: true).isEmpty)
        let hiit = policy.bikeHIIT(requested: 30, evidence: evidence, equipmentConfirmed: true)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: hiit), 1350)
        XCTAssertEqual(ATHLTHCoachMode.classify(blocks: hiit, kind: .custom), .hiit)
        XCTAssertTrue(policy.isDemanding(hiit))
    }

    func testUniversalCoachReviewSignalsDoNotInferMissingData() {
        let policy = ATHLTHUniversalCoachPolicy.self
        XCTAssertEqual(policy.trainingReviewSignal(volumeChangePercent: nil, highIntensityFraction: nil, hasRecoveryMeasurement: false), .insufficientEvidence)
        XCTAssertEqual(policy.trainingReviewSignal(volumeChangePercent: .infinity, highIntensityFraction: 1.5, hasRecoveryMeasurement: false), .insufficientEvidence)
        XCTAssertEqual(policy.trainingReviewSignal(volumeChangePercent: 60, highIntensityFraction: 0.3, hasRecoveryMeasurement: false), .increasedVolume)
        XCTAssertEqual(policy.trainingReviewSignal(volumeChangePercent: nil, highIntensityFraction: 0.3, hasRecoveryMeasurement: false), .concentratedIntensity)
        XCTAssertEqual(policy.trainingReviewSignal(volumeChangePercent: 0, highIntensityFraction: nil, hasRecoveryMeasurement: false), .reviewTrend)
        XCTAssertTrue(policy.datedStrengthEvidence(history: [], anchor: Date()).sessions.isEmpty)
    }

    func testFourWeekAutofillProducesFourWeeksAndLeavesOtherDaysAsRest() throws {
        let proposal = try ATHLTHGuidedPlanAutofill.propose(
            aiDraft(weeks: 4),
            existing: [:],
            protectedWeekdays: [],
            weekCount: 4,
            defaultSessionMinutes: 30
        )
        XCTAssertEqual(proposal.filledDays, 28)
        XCTAssertEqual(proposal.addedWorkouts, 4)
        XCTAssertEqual(proposal.restDays, 24)
        XCTAssertTrue(proposal.edits[1]?.detailedWorkout?.isValid == true)
        XCTAssertTrue(proposal.edits[8]?.detailedWorkout?.isValid == true)
        XCTAssertTrue(proposal.edits[22]?.detailedWorkout?.isValid == true)
        XCTAssertEqual(proposal.edits[28]?.isRestDay, true)
    }

    func testExistingSessionsAndRestDaysAreNeverOverwritten() throws {
        var custom = ATHLTHPlanWeekDayEdit()
        custom.title = "My own run"
        var rest = ATHLTHPlanWeekDayEdit()
        rest.isRestDay = true
        let initial = [1: custom, 2: rest]

        let proposal = try ATHLTHGuidedPlanAutofill.propose(
            aiDraft(weeks: 2),
            existing: initial,
            protectedWeekdays: [],
            weekCount: 2,
            defaultSessionMinutes: 30
        )
        XCTAssertEqual(proposal.edits[1], custom)
        XCTAssertEqual(proposal.edits[2], rest)
        XCTAssertEqual(proposal.addedWorkouts, 1)
        XCTAssertEqual(proposal.filledDays, 12)
        XCTAssertTrue(proposal.edits[8]?.detailedWorkout?.isValid == true)
    }

    func testExistingWeeklyBlueprintProtectsEveryCorrespondingWeekday() throws {
        let proposal = try ATHLTHGuidedPlanAutofill.propose(
            aiDraft(weeks: 2),
            existing: [:],
            protectedWeekdays: [1],
            weekCount: 2,
            defaultSessionMinutes: 30
        )
        XCTAssertNil(proposal.edits[1])
        XCTAssertNil(proposal.edits[8])
        XCTAssertEqual(proposal.addedWorkouts, 0)
        XCTAssertEqual(proposal.filledDays, 12)
    }

    func testIncompleteCoachResponseDoesNotPartiallyModifyPlan() {
        XCTAssertThrowsError(try ATHLTHGuidedPlanAutofill.propose(
            aiDraft(weeks: 1),
            existing: [:],
            protectedWeekdays: [],
            weekCount: 4,
            defaultSessionMinutes: 30
        ))
    }

    func testCopyAnyCompletedWeekOnlyIntoUnplannedDates() {
        var source = ATHLTHPlanWeekDayEdit()
        source.title = "Week two workout"
        var explicitRest = ATHLTHPlanWeekDayEdit()
        explicitRest.isRestDay = true
        var existing = ATHLTHPlanWeekDayEdit()
        existing.title = "Original week three workout"

        let initial = [8: source, 9: explicitRest, 15: existing]
        let copied = ATHLTHGuidedPlanAutofill.copy(
            from: 1,
            into: initial,
            numberOfWeeks: 2,
            totalWeeks: 4
        )
        XCTAssertEqual(copied[15], existing)
        XCTAssertEqual(copied[16], explicitRest)
        XCTAssertEqual(copied[22], source)
        XCTAssertEqual(copied[23], explicitRest)
        XCTAssertEqual(copied[8], source)
    }
}
