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

    static func distanceAssessment(kilometers: Double, history: [Exposure],
                                   context: RecoveryAIContext, indoor: Bool?,
                                   plannedToday: Int, norwegian: Bool, now: Date = Date()) -> String {
        func tr(_ en: String, _ no: String) -> String { norwegian ? no : en }
        let format = NumberFormatter()
        format.locale = Locale(identifier: norwegian ? "nb_NO" : "en_US")
        format.maximumFractionDigits = 1
        func km(_ value: Double) -> String { format.string(from: NSNumber(value: value)) ?? String(value) }
        var seen = Set<UUID>()
        let recent = history.filter {
            $0.valid && $0.end <= now && $0.start >= now.addingTimeInterval(-28 * 86_400) &&
            (indoor == nil || $0.indoor == indoor) && seen.insert($0.id).inserted
        }
        var paragraphs = [tr("Here's how a \(km(kilometers)) km run compares with your available records.",
                             "Slik ser en løpetur på \(km(kilometers)) km ut sammenlignet med registreringene dine.")]
        if let longest = recent.compactMap(\.validDistance).max() {
            paragraphs.append(tr("Last 28 days: \(recent.count) recorded runs; longest recorded distance \(km(longest / 1000)) km.",
                                 "Siste 28 dager: \(recent.count) registrerte løpeturer. Lengste registrerte distanse: \(km(longest / 1000)) km.") +
                (kilometers * 1000 > longest
                 ? tr(" This would exceed your recorded longest run. I would consider a shorter easy session first.", " Dette er lengre enn den lengste registrerte turen. Jeg ville vurdert en kortere rolig økt først.")
                 : tr(" The distance is within your recorded range, but that does not establish readiness today.", " Distansen er innenfor det du har registrert, men det betyr ikke at du nødvendigvis er klar i dag.")))
        } else {
            paragraphs.append(tr("I have no usable recent distance records for this setting. I cannot establish that this distance is familiar.",
                                 "Jeg har ingen brukbare nyere distanseregistreringer for dette treningsstedet. Jeg kan ikke fastslå om distansen er kjent for deg."))
        }
        let environments = indoor.map { [$0] } ?? [false, true]
        for setting in environments {
            if let baseline = environmentBaseline(history: recent, indoor: setting, now: now),
               let pace = baseline.medianObservedPace {
                let label = setting ? tr("Indoor", "Innendørs") : tr("Outdoor", "Utendørs")
                paragraphs.append(label + ": " + tr("about \(Int((pace * kilometers / 60).rounded())) min at your median recorded pace (\(baseline.recordedRuns) runs). This is an estimate, not a pace target.",
                    "ca. \(Int((pace * kilometers / 60).rounded())) min ved medianfarten du har registrert (\(baseline.recordedRuns) turer). Dette er et estimat, ikke et fartsmål."))
            }
        }
        let lowerBody = ["leg", "bein", "ben", "lår", "quadr", "hamstring", "calf", "calves", "legg", "glut", "sete", "hofte", "hip", "adductor"]
        let relevant = context.muscles.filter { item in
            lowerBody.contains { item.name.lowercased().contains($0) } &&
            (0...100).contains(item.recoveryPercent) && item.completedSets > 0
        }.sorted { $0.recoveryPercent < $1.recoveryPercent }
        if !relevant.isEmpty {
            let details = relevant.prefix(3).map { "\($0.name): \($0.recoveryPercent) %" }.joined(separator: " · ")
            paragraphs.append(tr("Muscle recovery estimates: ", "Estimert muskelrestitusjon: ") + details +
                tr(". Running primarily loads the legs, calves and hips. These values describe the app’s model, not a direct measurement of muscle fatigue.",
                   ". Løping belaster særlig bein, legger og hofter. Verdiene er appens estimater, ikke direkte måling av muskeltretthet."))
        } else {
            paragraphs.append(tr("No relevant recent lower-body strength-load estimate is available. Running also loads muscles, and missing strength data does not establish recovery.",
                                 "Jeg har ingen relevant nyere styrkebelastning for beina å vise. Løping belaster også musklene, og manglende styrkedata betyr ikke at du er restituert."))
        }
        let iso = ISO8601DateFormatter()
        if let stamp = context.evidence?.sleepEndedAt.flatMap({ iso.date(from: $0) }),
           ATHLTHCoachHealthEvidence.valid(stamp, now: now, maxAgeHours: 36),
           let sleep = context.sleepSeconds, sleep.isFinite, (0...86400).contains(sleep) {
            paragraphs.append(tr("Recent recorded sleep: \(Int(sleep / 3600)) h \(Int(sleep / 60) % 60) min.",
                                 "Sist registrerte søvn: \(Int(sleep / 3600)) t \(Int(sleep / 60) % 60) min."))
        }
        if let stamp = context.evidence?.hrvSampledAt.flatMap({ iso.date(from: $0) }),
           ATHLTHCoachHealthEvidence.valid(stamp, now: now, maxAgeHours: 36),
           let hrv = context.hrvMilliseconds, let baseline = context.baselineHRVMilliseconds,
           hrv.isFinite, baseline.isFinite, hrv > 0, baseline > 0, hrv < 1000, baseline < 1000 {
            paragraphs.append(tr("Recent HRV: \(Int(hrv.rounded())) ms; personal baseline \(Int(baseline.rounded())) ms. Individual readings vary and do not determine readiness alone.",
                "Nyere HRV: \(Int(hrv.rounded())) ms, mot ditt normalnivå på \(Int(baseline.rounded())) ms. Enkeltmålinger varierer og avgjør ikke alene om du er klar."))
        }
        if let stamp = context.evidence?.restingPulseSampledAt.flatMap({ iso.date(from: $0) }),
           ATHLTHCoachHealthEvidence.valid(stamp, now: now, maxAgeHours: 36),
           let pulse = context.restingHeartRate, let baseline = context.baselineRestingHeartRate,
           pulse.isFinite, baseline.isFinite, (20...250).contains(pulse), (20...250).contains(baseline) {
            paragraphs.append(tr("Recent resting pulse: \(Int(pulse.rounded())) bpm; personal baseline \(Int(baseline.rounded())) bpm.",
                "Nyere hvilepuls: \(Int(pulse.rounded())) slag/min, mot ditt normalnivå på \(Int(baseline.rounded()))."))
        }
        if let baseline = context.chronicWeeklyAverageMinutes, baseline.isFinite, (1...10080).contains(baseline),
           context.acuteTrainingMinutes.isFinite, (0...10080).contains(context.acuteTrainingMinutes) {
            paragraphs.append(tr("Recorded training volume: \(Int(context.acuteTrainingMinutes.rounded())) min compared with a weekly reference of \(Int(baseline.rounded())) min. Minutes describe exposure, not physiological load.",
                "Registrert treningsmengde: \(Int(context.acuteTrainingMinutes.rounded())) min, mot en ukesreferanse på \(Int(baseline.rounded())) min. Minutter beskriver treningsmengde, ikke fysiologisk belastning."))
        }
        if let soreness = context.checkIn.overallSoreness, soreness >= 4 {
            paragraphs.append(tr("You reported substantial soreness. Consider easy movement or rest instead of demanding running.", "Du har rapportert betydelig stølhet. Vurder rolig aktivitet eller hvile fremfor krevende løping."))
        }
        if plannedToday > 0 {
            paragraphs.append(tr("You have \(plannedToday) other planned sessions today. Consider the combined load before adding a run.", "Du har \(plannedToday) andre planlagte økter i dag. Vurder samlet belastning før du legger til en løpetur."))
        }
        paragraphs.append(tr("A controlled conversational pace is a reasonable option if you feel well. Stop for concerning symptoms; I cannot confirm medical readiness or predict exactly how your muscles will respond.",
                             "Rolig pratetempo er et mulig utgangspunkt dersom du føler deg i form. Stopp ved bekymringsfulle symptomer. Jeg kan ikke fastslå medisinsk treningsklarhet eller forutsi nøyaktig hvordan musklene reagerer."))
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
