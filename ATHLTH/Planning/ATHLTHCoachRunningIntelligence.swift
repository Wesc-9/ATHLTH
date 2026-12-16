import Foundation

/// A bounded, read-only summary of completed running performances.
/// Only transmitted to ATHLTH Coach when the athlete confirms the
/// current question's health/training-history sharing.
enum ATHLTHCoachRunningIntelligence {
    /// Recorded exposure only. Similar environment does not establish
    /// equivalent terrain, effort, weather, route or fitness.
    /// Recognize one explicit distance, not a range, pace or medical question.
    static func proposedDistance(_ question: String) -> Double? {
        let q = question.lowercased()
        guard ["løp", "spring", "jogg", "running", "run "].contains(where: { q.contains($0) }),
              !["skad", "smerte", "vondt", "syk", "feber", "svimmel", "gravid", "injur", "pain", "illness", "dizzy", "pregnan", "history", "historikk", "statistikk", "rapport", "report", "snittpuls", "average heart rate"].contains(where: { q.contains($0) }),
              q.range(of: #"\d\s*[-–—]\s*\d"#, options: .regularExpression) == nil,
              let regex = try? NSRegularExpression(pattern: #"(?<![/\d:])\b(\d+(?:[.,]\d+)?)\s*km\b(?!/)"#) else { return nil }
        let matches = regex.matches(in: q, range: NSRange(q.startIndex..., in: q))
        guard matches.count == 1, let range = Range(matches[0].range(at: 1), in: q),
              let distance = Double(q[range].replacingOccurrences(of: ",", with: ".")),
              distance.isFinite, (0.5...50).contains(distance) else { return nil }
        return distance
    }

    /// Shared daily recommendation and endurance guardrails, not a clinical
    /// prediction. Keep detailed muscle and vital-sign values out of chat.
    struct DistanceRecommendation: Equatable {
        let walking: Bool
        let minutes: Int
        let keepDistance: Bool
        let reason: String
        var purpose: ATHLTHUniversalCoachPolicy.EndurancePreference = .easy
    }

    /// Conservative product decision, not a biological cutoff. A short gap
    /// does not erase established running exposure. Distinguish a normal
    /// return from a harder session; neither is justified by readiness alone.
    static func recommendedPurpose(experienced: Bool, completed: Int, daysSinceRun: Int?,
                                   readiness: HomeDailyRecommendationPolicy.Readiness,
                                   recentRun: Bool, budget: Int, familiarDistance: Bool,
                                   recoveryUncertain: Bool) -> ATHLTHUniversalCoachPolicy.EndurancePreference {
        guard experienced, let daysSinceRun, (0...14).contains(daysSinceRun),
              readiness == .ready || readiness == .balanced,
              !recentRun, !recoveryUncertain, familiarDistance else { return .easy }
        // Allow moderate endurance after a short break. Harder controlled
        // work needs stronger evidence and a more recent running rhythm.
        if readiness == .ready && completed >= 8 && (3...5).contains(daysSinceRun) && budget >= 25 {
            return .intervals
        }
        return budget >= 20 ? .steady : .easy
    }

    static func distanceRecommendation(kilometers: Double?, workouts: [WorkoutSummary],
                                       context: RecoveryAIContext?, indoor: Bool?,
                                       plannedToday: Int, requestedMinutes: Int = 30,
                                       norwegian: Bool, now: Date = Date()) -> DistanceRecommendation {
        func tr(_ en: String, _ no: String) -> String { norwegian ? no : en }
        let recent = WorkoutSummary.completedHistory(workouts, from: now.addingTimeInterval(-72 * 3600),
            through: now, minimumDuration: 5 * 60)
        let daily = HomeDailyRecommendationPolicy.TrainingHistory.from(workouts: workouts, now: now)
        let lowerBody = ["leg", "bein", "ben", "lår", "quadr", "hamstring", "calf", "calves", "legg", "glut", "sete", "hofte", "hip", "adductor"]
        let lowRecovery = context?.muscles.contains { item in
            lowerBody.contains { item.name.lowercased().contains($0) } &&
            (0...100).contains(item.recoveryPercent) &&
            item.recoveryPercent < MuscleRecoveryStatus.readyPercent
        } == true
        let sore = (context?.checkIn.overallSoreness ?? 0) >= 4
        let ratio = context.flatMap { value -> Double? in
            guard let baseline = value.chronicWeeklyAverageMinutes, baseline.isFinite, baseline > 0,
                  value.acuteTrainingMinutes.isFinite, value.acuteTrainingMinutes >= 0 else { return nil }
            return value.acuteTrainingMinutes / baseline
        }
        let recentRun = recent.contains { $0.activity == .running }
        let comparison = ATHLTHUniversalCoachPolicy.aerobicEvidence(workouts: workouts.filter {
            $0.activity != .running || indoor == nil || $0.isIndoor == indoor
        }, now: now)[.running]
        let unusualRun = comparison?.reviewBeforeExtending == true
        // Match the existing daily readiness categories, and require fresh
        // underlying observations rather than a cached score by itself.
        let iso = ISO8601DateFormatter()
        let hasFreshSource = [context?.evidence?.sleepEndedAt,
                              context?.evidence?.hrvSampledAt,
                              context?.evidence?.restingPulseSampledAt].contains { stamp in
            ATHLTHCoachHealthEvidence.valid(stamp.flatMap { iso.date(from: $0) }, now: now, maxAgeHours: 36)
        }
        let readiness: HomeDailyRecommendationPolicy.Readiness = {
            guard hasFreshSource, let score = context?.recoveryScore, (0...100).contains(score) else { return .unavailable }
            switch score {
            case 80...100: return .ready
            case 65..<80: return .balanced
            case 50..<65: return .takeItEasy
            default: return .recover
            }
        }()
        let recoveryWarning = readiness == .takeItEasy || readiness == .recover
        let cautious = lowRecovery || sore || unusualRun || recoveryWarning
        let dailyAdvice = HomeDailyRecommendationPolicy.recommendation(
            readiness: readiness == .recover ? .recover : cautious ? .takeItEasy : readiness,
            hasWorkoutToday: plannedToday > 0, trainingLoadRatio: ratio,
            trainingHistory: daily
        )
        let loadWarning = (ratio ?? 0) >= 1.5
        if cautious || loadWarning || daily.hasCompletedWorkoutToday || plannedToday > 0 {
            let reason = lowRecovery || sore
                ? tr("Recent muscle load and recovery suggest keeping today's effort light.", "Samlet muskelbelastning og restitusjon taler for en lett økt i dag.")
                : recoveryWarning
                ? tr("Your recent recovery indicators suggest keeping the effort light.", "De nyeste restitusjonsindikatorene taler for en lett økt.")
                : unusualRun || loadWarning
                ? tr("Your recent recorded training is above familiar exposure.", "Den nylige registrerte treningsbelastningen er høyere enn det du er vant til.")
                : tr("Leave room for recovery around today's other training.", "Ta hensyn til den andre treningen din i dag.")
            let minutes = dailyAdvice.suggestedWorkout.kind == .walking
                ? (dailyAdvice.suggestedWorkout.durationMinutes ?? 20) : 20
            return .init(walking: true, minutes: min(requestedMinutes, minutes), keepDistance: false, reason: reason)
        }
        let budget = ATHLTHUniversalCoachPolicy.aerobicBudget(requested: requestedMinutes, evidence: comparison)
        let familiar = comparison?.hasRegularExposure == true
        let keep = kilometers.map { ($0 * 1000) <= (comparison?.longestDistanceMeters ?? 0) } == true && familiar
        let lastRun = workouts.filter {
            $0.activity == .running && $0.endDate <= now &&
            $0.startDate <= $0.endDate && $0.duration.isFinite && $0.duration >= 60 &&
            (indoor == nil || $0.isIndoor == indoor)
        }.map(\.endDate).max()
        let daysSinceRun = lastRun.map { Int(now.timeIntervalSince($0) / 86400) }
        let purpose = recommendedPurpose(experienced: familiar, completed: comparison?.completed ?? 0,
            daysSinceRun: daysSinceRun, readiness: readiness, recentRun: recentRun,
            budget: budget, familiarDistance: kilometers == nil || keep,
            recoveryUncertain: context == nil)
        let resolved = ATHLTHUniversalCoachPolicy.endurancePurpose(purpose, evidence: comparison)
        let reason: String
        switch resolved {
        case .intervals:
            reason = tr("Your established running history and recent recovery indicators support considering controlled faster efforts. Keep the efforts submaximal and adjust to how you feel.",
                "Du har et etablert løpsgrunnlag, og de nyere restitusjonsindikatorene taler for at du kan vurdere kontrollerte fartsdrag. Hold igjen fra maks innsats og tilpass etter dagsformen.")
        case .steady:
            reason = tr("Your previous running still counts after a short break. A steady endurance session can be appropriate; you do not have to start over or make up missed training.",
                "Løpsgrunnlaget ditt teller fortsatt etter en kort pause. En jevn utholdenhetsøkt kan passe; du trenger ikke begynne på nytt eller ta igjen tapt trening.")
        default:
            reason = !familiar
                ? tr("Recorded running experience is limited, so build gradually.", "Løpsgrunnlaget er begrenset, så bygg gradvis opp.")
                : recentRun
                ? tr("You have run in the last three days. Consider keeping this session easy.", "Du har løpt de siste tre dagene. Vurder å holde denne økten lett.")
                : tr("Your recorded running gives a starting point, but the available information does not justify increasing the effort today.", "Du har et registrert løpsgrunnlag, men informasjonen vi har gir ikke grunnlag for å øke intensiteten i dag.")
        }
        // Intervals are a separate time-based alternative. Do not silently
        // change a distance target into a different distance prescription.
        return .init(walking: false, minutes: budget, keepDistance: keep && resolved != .intervals,
                     reason: reason, purpose: resolved)
    }

    static func distanceAssessment(kilometers: Double, history: [Exposure],
                                   context: RecoveryAIContext, indoor: Bool?,
                                   plannedToday: Int, workouts: [WorkoutSummary] = [],
                                   norwegian: Bool, now: Date = Date()) -> String {
        func tr(_ en: String, _ no: String) -> String { norwegian ? no : en }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: norwegian ? "nb_NO" : "en_US")
        formatter.maximumFractionDigits = 1
        func km(_ value: Double) -> String { formatter.string(from: NSNumber(value: value)) ?? String(value) }
        let advice = distanceRecommendation(kilometers: kilometers, workouts: workouts, context: context,
            indoor: indoor, plannedToday: plannedToday, norwegian: norwegian, now: now)
        var seen = Set<UUID>()
        let recent = history.filter {
            $0.valid && $0.end <= now && $0.start >= now.addingTimeInterval(-28 * 86400) &&
            (indoor == nil || $0.indoor == indoor) && seen.insert($0.id).inserted
        }
        let latest = WorkoutSummary.completedHistory(workouts, from: now.addingTimeInterval(-72 * 3600),
            through: now, minimumDuration: 5 * 60)
        var paragraphs: [String] = []
        if advice.walking {
            paragraphs.append(tr("For today, I would consider an easy walk of around \(advice.minutes) minutes rather than a full \(km(kilometers)) km run. " ,
                                 "I dag ville jeg vurdert en rolig gåtur på rundt \(advice.minutes) minutter fremfor en full løpetur på \(km(kilometers)) km. ") + advice.reason)
        } else if let longest = recent.compactMap(\.validDistance).max(), longest >= kilometers * 1000 {
            paragraphs.append(tr("\(km(kilometers)) km is within your recorded distance range. ", "\(km(kilometers)) km er innenfor det du har løpt tidligere. ") + advice.reason)
        } else {
            paragraphs.append(tr("I would not assume \(km(kilometers)) km is an appropriate distance today. ", "Jeg ville ikke tatt for gitt at \(km(kilometers)) km passer i dag. ") + advice.reason)
        }
        if !latest.isEmpty {
            let count = latest.count
            let minutes = Int((latest.reduce(0.0) { $0 + $1.duration } / 60).rounded())
            paragraphs.append(tr("Over the last three days you have \(count) recorded sessions, totaling about \(minutes) min.",
                                 "De siste tre dagene har du \(count) registrerte økter, til sammen omtrent \(minutes) min."))
        } else {
            paragraphs.append(tr("No completed workouts are recorded in the last three days; the history may be incomplete.",
                                 "Ingen økter er registrert de siste tre dagene; historikken kan være ufullstendig."))
        }
        if let longest = recent.compactMap(\.validDistance).max() {
            paragraphs.append(tr("Your longest recorded run in the last 28 days is \(km(longest / 1000)) km.",
                                 "Lengste registrerte løpetur de siste 28 dagene er \(km(longest / 1000)) km."))
        }
        if !advice.walking {
            let estimates = (indoor.map { [$0] } ?? [false, true]).compactMap { setting -> String? in
                guard let baseline = environmentBaseline(history: recent, indoor: setting, now: now),
                      let pace = baseline.medianObservedPace else { return nil }
                return (setting ? tr("indoors", "inne") : tr("outdoors", "ute")) + ": " +
                    tr("about \(Int((pace * kilometers / 60).rounded())) min", "ca. \(Int((pace * kilometers / 60).rounded())) min")
            }
            if !estimates.isEmpty {
                paragraphs.append(tr("Estimated at recorded pace: ", "Estimert ved registrert tempo: ") + estimates.joined(separator: " · ") + ".")
            }
        }
        paragraphs.append(tr("Adjust to how you feel. This is a training recommendation, not a medical readiness assessment.",
                             "Tilpass etter hvordan du føler deg. Dette er et treningsråd, ikke en medisinsk vurdering av treningsklarhet."))
        return paragraphs.joined(separator: "\n\n")
    }

    struct Exposure: Equatable {
        let id: UUID
        let start: Date
        let end: Date
        let duration: Double
        let distanceMeters: Double?
        let indoor: Bool?

        init(id: UUID, start: Date, end: Date, duration: Double, distanceMeters: Double?, indoor: Bool?) {
            self.id = id
            self.start = start
            self.end = end
            self.duration = duration
            self.distanceMeters = distanceMeters
            self.indoor = indoor
        }

        init(_ summary: WorkoutSummary) {
            self.init(id: summary.id, start: summary.startDate, end: summary.endDate,
                duration: summary.duration, distanceMeters: summary.distanceMeters, indoor: summary.isIndoor)
        }

        var valid: Bool {
            start.timeIntervalSinceReferenceDate.isFinite &&
                end.timeIntervalSinceReferenceDate.isFinite &&
                start <= end && duration.isFinite && (60...86_400).contains(duration)
        }
        var validDistance: Double? {
            guard let distanceMeters, distanceMeters.isFinite, distanceMeters > 0 else { return nil }
            return distanceMeters
        }
    }

    struct ExposureReview: Equatable {
        let previousRuns: Int
        let durationMinutes: Int
        let previousLongestMinutes: Int?
        let distanceMeters: Double?
        let previousLongestDistanceMeters: Double?
        let longerThanPrevious: Bool
        let fartherThanPrevious: Bool
    }

    static func review(current: Exposure, history: [Exposure], now: Date = Date()) -> ExposureReview? {
        guard current.valid, current.end <= now else { return nil }
        let cutoff = current.start.addingTimeInterval(-28 * 86_400)
        var seen = Set<UUID>()
        let prior = history.filter {
            $0.id != current.id && $0.valid && $0.end <= current.start &&
            $0.start >= cutoff && current.indoor != nil && $0.indoor == current.indoor &&
            seen.insert($0.id).inserted
        }
        let longest = prior.map(\.duration).max()
        let farthest = prior.compactMap(\.validDistance).max()
        return ExposureReview(previousRuns: prior.count,
            durationMinutes: Int((current.duration / 60).rounded()),
            previousLongestMinutes: longest.map { Int(($0 / 60).rounded()) },
            distanceMeters: current.validDistance,
            previousLongestDistanceMeters: farthest,
            longerThanPrevious: longest.map { current.duration > $0 } ?? false,
            fartherThanPrevious: farthest.flatMap { previous in current.validDistance.map { $0 > previous } } ?? false)
    }

    /// Same comparison as the completed-run detail. A recent single-session
    /// high prompts review, not a diagnosis or a validated recovery interval.
    static func recentExposureReview(history: [Exposure], now: Date = Date()) -> ExposureReview? {
        guard let latest = history.filter({ $0.valid && $0.end <= now }).max(by: { $0.end < $1.end }),
              latest.end >= now.addingTimeInterval(-48 * 3600),
              let result = review(current: latest, history: history, now: now),
              result.previousRuns >= 2 else { return nil }
        return result
    }

    /// A review of recent exposure, not a prediction of fitness or injury.
    /// Keep indoor/outdoor separate and require two independent recordings.
    /// Missing distance is never treated as zero. Pace is an observed
    /// aggregate only, not a prescribed pace or equivalent effort.
    struct EnvironmentBaseline: Equatable {
        let indoor: Bool
        let recordedRuns: Int
        let medianMinutes: Double
        let medianDistanceMeters: Double?
        let medianObservedPace: Double?
        let latestRun: Date
    }

    static func environmentBaseline(history: [Exposure], indoor: Bool,
                                    now: Date = Date()) -> EnvironmentBaseline? {
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        var seen = Set<UUID>()
        let recent = history.filter {
            $0.valid && $0.start >= cutoff && $0.end <= now &&
            $0.indoor == indoor && seen.insert($0.id).inserted
        }.sorted { $0.end > $1.end }
        guard recent.count >= 2, let latest = recent.first else { return nil }
        func median(_ values: [Double]) -> Double? {
            let sorted = values.sorted()
            guard sorted.count >= 2 else { return nil }
            let middle = sorted.count / 2
            return sorted.count.isMultiple(of: 2)
                ? sorted[middle - 1] / 2 + sorted[middle] / 2 : sorted[middle]
        }
        guard let minutes = median(recent.map { $0.duration / 60 }) else { return nil }
        let distances = recent.compactMap(\.validDistance)
        let paces = recent.compactMap { run -> Double? in
            guard let distance = run.validDistance else { return nil }
            let pace = run.duration / (distance / 1000)
            return pace.isFinite && (120...1800).contains(pace) ? pace : nil
        }
        return EnvironmentBaseline(indoor: indoor, recordedRuns: recent.count,
            medianMinutes: minutes, medianDistanceMeters: median(distances),
            medianObservedPace: median(paces), latestRun: latest.end)
    }

    /// A descriptive estimate for one ordinary steady cardio step. Do not
    /// project a whole-workout average onto interval efforts, recoveries,
    /// routes, hills or explicit intensity prescriptions.
    struct SteadyPreview: Equatable {
        let paceSecondsPerKilometer: Double
        let durationSeconds: Double
        let distanceMeters: Double
        let comparableSessions: Int
    }

    static func steadyPreview(
        for block: WorkoutTemplateBlock, history: [Exposure],
        now: Date = Date()
    ) -> SteadyPreview? {
        guard block.kind == .run, !block.isRestOrActiveRecovery,
              block.resolvedPhase == .main, block.groupID == nil,
              block.executionGroupID == nil, block.routeID == nil,
              block.targetPaceSecondsPerKilometer == nil,
              block.targetPaceMaxSecondsPerKilometer == nil,
              block.targetHeartRateZone == nil, block.sourceIntensityZoneLabel == nil,
              block.targetHeartRatePercentMin == nil, block.targetHeartRatePercentMax == nil,
              block.targetVMAPercent == nil, block.targetEffortRPE == nil,
              (block.treadmillInclinePercent ?? 0) == 0,
              block.targetGradientPercent == nil, block.targetElevationGainMeters == nil,
              block.targetTerrainType == nil,
              let indoor = block.isIndoor,
              (block.durationSeconds == nil) != (block.distanceMeters == nil)
        else { return nil }

        // History is prefiltered by the caller to the same gait; require
        // three independent, recent sessions with usable distance and pace.
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        var seen = Set<UUID>()
        let walking = block.cardioActivity == .walking
        let paceBounds: ClosedRange<Double> = walking ? 360...1_800 : 120...1_200
        let recent = history.filter { run in
            guard run.valid, run.start >= cutoff, run.end <= now,
                  run.indoor == indoor, run.duration >= 600,
                  let meters = run.validDistance, meters >= 500,
                  paceBounds.contains(run.duration * 1_000 / meters)
            else { return false }
            return seen.insert(run.id).inserted
        }.sorted { $0.end > $1.end }
        let sample = Array(recent.prefix(8))
        guard sample.count >= 3,
              let baseline = environmentBaseline(history: sample, indoor: indoor, now: now),
              let pace = baseline.medianObservedPace, paceBounds.contains(pace)
        else { return nil }
        let seconds = block.durationSeconds ?? ((block.distanceMeters ?? 0) / 1_000 * pace)
        let meters = block.distanceMeters ?? (seconds / pace * 1_000)
        guard seconds.isFinite, (1...14_400).contains(seconds),
              meters.isFinite, meters > 0 else { return nil }
        return SteadyPreview(paceSecondsPerKilometer: pace, durationSeconds: seconds,
                             distanceMeters: meters, comparableSessions: sample.count)
    }

    struct ProgressionEvidence {
        let prescribed: PlannedSession
        let recorded: Exposure
    }

    struct Progression {
        let workout: PlannedSession
        let beforeSeconds: Double
        let afterSeconds: Double
        let sourceIDs: [UUID]
    }

    /// Only explicit, easy, continuous, time-targeted recipes qualify.
    /// Completion confirms exposure, not effort or readiness; the athlete
    /// must confirm the recent runs felt comfortable before accepting.
    /// Never raise pace, distance and duration together.
    static func durationProgression(_ target: PlannedSession, evidence: [ProgressionEvidence],
                                    now: Date = Date()) -> Progression? {
        guard target.kind == .running, target.cancelledAt == nil, !target.isExplicitRestDay,
              target.trainTogetherMode == nil, target.recoveryAdjustedAt == nil,
              target.ghostTargetDurationSeconds == nil, target.targetDistanceKilometers == nil,
              target.targetPaceSecondsPerKilometer == nil,
              target.exercises.isEmpty, target.runningWorkout == nil,
              target.runningWorkouts?.isEmpty != false,
              ATHLTHUniversalCoachPolicy.canTransferCardio(target),
              var blocks = target.workoutBlocks, !blocks.isEmpty,
              blocks.allSatisfy({
                  $0.kind == .run && $0.groupID == nil && $0.groupKind == nil &&
                  $0.distanceMeters == nil && $0.targetPaceSecondsPerKilometer == nil &&
                  $0.targetPaceMaxSecondsPerKilometer == nil && $0.manuallyAdvance != true &&
                  $0.durationSeconds.map { $0.isFinite && $0 > 0 } == true &&
                  $0.targetEffortRPE.map { (1...4).contains($0) } == true &&
                  ($0.targetHeartRateZone ?? 0) <= 2
              }),
              let indoor = blocks.first?.isIndoor,
              blocks.allSatisfy({ $0.isIndoor == indoor }) else { return nil }
        let mains = blocks.indices.filter { blocks[$0].resolvedPhase == .main }
        guard mains.count == 1, let index = mains.first,
              blocks[index].cardioActivity != .walking,
              blocks.allSatisfy({ $0.resolvedPhase == .warmup || $0.resolvedPhase == .main || $0.resolvedPhase == .cooldown }),
              let main = blocks[index].durationSeconds, (600...3600).contains(main),
              let total = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) else { return nil }
        let cutoff = now.addingTimeInterval(-28 * 86400)
        var seenRecorded = Set<UUID>()
        var seenSessions = Set<UUID>()
        let comparable = evidence.filter {
            $0.prescribed.id != target.id && $0.prescribed.kind == .running &&
            $0.prescribed.workoutBlocks == blocks &&
            $0.recorded.valid && $0.recorded.indoor == indoor &&
            $0.recorded.start >= cutoff && $0.recorded.end <= now
        }.sorted { $0.recorded.end > $1.recorded.end }.filter {
            seenRecorded.insert($0.recorded.id).inserted && seenSessions.insert($0.prescribed.id).inserted
        }
        let latest = Array(comparable.prefix(2))
        guard latest.count == 2,
              !Calendar.current.isDate(latest[0].recorded.end, inSameDayAs: latest[1].recorded.end),
              latest.allSatisfy({ abs($0.recorded.duration - total) <= total * 0.1 }) else { return nil }
        // Conservative product heuristic for a reviewable small change,
        // not a validated workload or injury-risk threshold.
        let increment = min(120, floor(main * 0.05 / 30) * 30)
        guard increment >= 30 else { return nil }
        blocks[index].durationSeconds = main + increment
        guard ATHLTHPlanDraftValidator.nativeBlockIssues(blocks).isEmpty,
              let newTotal = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) else { return nil }
        var edited = target
        edited.workoutBlocks = blocks
        edited.durationMinutes = Int(ceil(newTotal / 60))
        return Progression(workout: edited, beforeSeconds: total, afterSeconds: newTotal,
                           sourceIDs: latest.map { $0.recorded.id })
    }

    struct RecentRun: Encodable, Equatable {
        let title: String
        let daysAgo: Int
        let durationMinutes: Int
        let averageWorkPaceSecondsPerKilometer: Int?
        let wasUserReported: Bool
    }

    struct Snapshot: Encodable, Equatable {
        let windowDays: Int
        let completedRuns: Int
        let runsLastSevenDays: Int
        let recentRuns: [RecentRun]
    }

    /// Avoid trapping on Double-to-Int conversion for malformed or tiny
    /// speed values. Use the same descriptive pace bounds as the environment
    /// baseline; unsupported measurements stay unknown.
    static func observedPaceSecondsPerKilometer(speed: Double?) -> Int? {
        guard let speed, speed.isFinite, speed > 0 else { return nil }
        let pace = 3_600 / speed
        guard pace.isFinite, (120...1800).contains(pace) else { return nil }
        return Int(pace.rounded())
    }

    static func snapshot(
        from performances: [ATHLTHCompletedRunningPerformance],
        now: Date = Date(),
        windowDays: Int = 56
    ) -> Snapshot {
        let days = min(max(windowDays, 1), 56)
        let start = now.addingTimeInterval(-Double(days) * 86_400)
        var seen = Set<UUID>()
        let recent = performances.filter {
            $0.completedAt <= now && $0.completedAt >= start &&
                seen.insert($0.id).inserted
        }.sorted { $0.completedAt > $1.completedAt }

        let entries: [RecentRun] = recent.prefix(8).map { record in
            let seconds = record.steps.reduce(0) {
                $0 + max(0, $1.activeSeconds.isFinite ? $1.activeSeconds : 0)
            }
            let pace = observedPaceSecondsPerKilometer(speed: record.averageWorkSpeed)
            return RecentRun(
                title: String(record.title.prefix(90)),
                daysAgo: max(0, Int(now.timeIntervalSince(record.completedAt) / 86_400)),
                // A finite per-step value can still overflow when summed.
                // The bounded recording contract is at most 24 hours.
                durationMinutes: seconds.isFinite && (0...86_400).contains(seconds)
                    ? Int((seconds / 60).rounded()) : 0,
                averageWorkPaceSecondsPerKilometer: pace,
                wasUserReported: record.userReported
            )
        }
        return Snapshot(
            windowDays: days,
            completedRuns: recent.count,
            runsLastSevenDays: recent.filter {
                $0.completedAt >= now.addingTimeInterval(-7 * 86_400)
            }.count,
            recentRuns: entries
        )
    }
}
