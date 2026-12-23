import Foundation

/// Independent of GPS route Ghost Race: the target runner is restarted at the
/// beginning of every work repetition. Recovery/warmup/cooldown contribute
/// neither elapsed seconds nor meters and never change the comparison.
enum ATHLTHIntervalGhostPacer {

    /// A segment-aware virtual pacer. Callers provide one completed segment
    /// at a time, so the same calculation works for iPhone and Apple Watch.
    /// Work and recovery remain separate: resting never consumes work pace.
    enum SegmentKind {
        case warmup
        case work
        case passiveRecovery
        case activeRecovery
        case cooldown
    }

    enum RecoveryPolicy {
        case freeze
        case followActualDistance
        case targetPace(secondsPerKilometer: Double)
    }

    enum Scope {
        case wholeWorkout
        case mainOnly
    }

    struct VirtualProgress {
        var ghostMeters: Double = 0
        var runnerMeters: Double = 0

        var leadMeters: Double { runnerMeters - ghostMeters }
    }

    /// Persisted per-workout Ghost preferences. Stable raw values allow the
    /// same settings to travel with a planned workout to Apple Watch.
    struct WorkoutConfiguration: Codable, Hashable {
        enum Coverage: String, Codable {
            case entireWorkout
            case mainOnly
            case selectedSegments
        }

        enum PauseBehavior: String, Codable {
            case freeze
            case followActualDistance
            case customPace
        }

        struct SegmentSetting: Codable, Hashable, Identifiable {
            var id: UUID
            var enabled: Bool
            var paceSecondsPerKilometer: Double?
        }

        var isEnabled: Bool = false
        var defaultPaceSecondsPerKilometer: Double = 300
        var coverage: Coverage = .mainOnly
        var pauseBehavior: PauseBehavior = .freeze
        var recoveryPaceSecondsPerKilometer: Double? = nil
        var segments: [SegmentSetting] = []

        var isValid: Bool {
            guard defaultPaceSecondsPerKilometer.isFinite,
                  (30...3_600).contains(defaultPaceSecondsPerKilometer),
                  segments.count <= 500,
                  Set(segments.map(\.id)).count == segments.count
            else { return false }
            if pauseBehavior == .customPace {
                guard let recoveryPaceSecondsPerKilometer,
                      recoveryPaceSecondsPerKilometer.isFinite,
                      (30...3_600).contains(recoveryPaceSecondsPerKilometer)
                else { return false }
            }
            return segments.allSatisfy { segment in
                guard let pace = segment.paceSecondsPerKilometer else { return true }
                return pace.isFinite && (30...3_600).contains(pace)
            }
        }

        var scope: Scope {
            coverage == .entireWorkout ? .wholeWorkout : .mainOnly
        }

        var recoveryPolicy: RecoveryPolicy {
            switch pauseBehavior {
            case .freeze: return .freeze
            case .followActualDistance: return .followActualDistance
            case .customPace:
                return .targetPace(secondsPerKilometer:
                    recoveryPaceSecondsPerKilometer ?? defaultPaceSecondsPerKilometer)
            }
        }

        func progress(
            from previous: VirtualProgress,
            segmentID: UUID,
            kind: SegmentKind,
            elapsedSeconds: TimeInterval,
            actualMeters: Double
        ) -> VirtualProgress? {
            guard isEnabled, isValid else { return nil }
            if coverage == .selectedSegments &&
                !segments.contains(where: { $0.id == segmentID && $0.enabled }) {
                return previous
            }
            return advanceSegment(
                previous, segmentID: segmentID, kind: kind,
                scope: coverage == .selectedSegments ? .wholeWorkout : scope,
                elapsedSeconds: elapsedSeconds,
                actualMeters: actualMeters,
                defaultPaceSecondsPerKilometer: defaultPaceSecondsPerKilometer,
                recovery: recoveryPolicy,
                overrides: segments.map {
                    SegmentOverride(segmentID: $0.id, enabled: $0.enabled,
                                    paceSecondsPerKilometer: $0.paceSecondsPerKilometer)
                }
            )
        }
    }

    /// Live samples can arrive as cumulative totals, including after a pause
    /// or Watch reconnect. Convert to non-negative deltas exactly once,
    /// preventing a repeated sample from advancing Ghost twice.
    struct LiveSample: Equatable {
        var elapsedSeconds: TimeInterval
        var distanceMeters: Double
    }

    static func advanceLiveSample(
        configuration: WorkoutConfiguration,
        progress: VirtualProgress,
        previous: LiveSample,
        current: LiveSample,
        segmentID: UUID,
        kind: SegmentKind
    ) -> VirtualProgress? {
        guard previous.elapsedSeconds.isFinite,
              current.elapsedSeconds.isFinite,
              previous.distanceMeters.isFinite,
              current.distanceMeters.isFinite,
              previous.elapsedSeconds >= 0,
              previous.distanceMeters >= 0,
              current.elapsedSeconds >= previous.elapsedSeconds,
              current.distanceMeters >= previous.distanceMeters
        else { return nil }
        return configuration.progress(
            from: progress,
            segmentID: segmentID,
            kind: kind,
            elapsedSeconds: current.elapsedSeconds - previous.elapsedSeconds,
            actualMeters: current.distanceMeters - previous.distanceMeters
        )
    }

    /// Stable segment identifiers allow a workout editor to target a single
    /// interval without changing other work or recovery segments.
    struct SegmentOverride {
        let segmentID: UUID
        let enabled: Bool
        let paceSecondsPerKilometer: Double?
    }

    /// Per-segment overrides take precedence over the global Ghost pace.
    /// A disabled segment is excluded from both virtual timelines.
    static func advanceSegment(
        _ progress: VirtualProgress,
        segmentID: UUID,
        kind: SegmentKind,
        scope: Scope,
        elapsedSeconds: TimeInterval,
        actualMeters: Double,
        defaultPaceSecondsPerKilometer: Double,
        recovery: RecoveryPolicy,
        overrides: [SegmentOverride]
    ) -> VirtualProgress? {
        let override = overrides.first { $0.segmentID == segmentID }
        if override?.enabled == false { return progress }
        return advance(
            progress,
            kind: kind,
            scope: scope,
            elapsedSeconds: elapsedSeconds,
            actualMeters: actualMeters,
            workPaceSecondsPerKilometer:
                override?.paceSecondsPerKilometer ?? defaultPaceSecondsPerKilometer,
            recovery: recovery
        )
    }

    /// Returns nil rather than propagating NaN, negative elapsed time, or
    /// invalid pace into the live Ghost comparison.
    static func advance(
        _ progress: VirtualProgress,
        kind: SegmentKind,
        scope: Scope,
        elapsedSeconds: TimeInterval,
        actualMeters: Double,
        workPaceSecondsPerKilometer: Double,
        recovery: RecoveryPolicy
    ) -> VirtualProgress? {
        guard elapsedSeconds.isFinite, elapsedSeconds >= 0,
              actualMeters.isFinite, actualMeters >= 0,
              progress.ghostMeters.isFinite, progress.runnerMeters.isFinite,
              workPaceSecondsPerKilometer.isFinite,
              workPaceSecondsPerKilometer > 0
        else { return nil }

        let included: Bool
        switch scope {
        case .wholeWorkout: included = true
        case .mainOnly:
            included = kind == .work || kind == .activeRecovery ||
                kind == .passiveRecovery
        }
        guard included else { return progress }

        var next = progress
        switch kind {
        case .work, .warmup, .cooldown:
            next.ghostMeters += elapsedSeconds / workPaceSecondsPerKilometer * 1_000
            next.runnerMeters += actualMeters
        case .passiveRecovery:
            // Pause is excluded from both virtual timelines.
            break
        case .activeRecovery:
            switch recovery {
            case .freeze:
                break
            case .followActualDistance:
                next.ghostMeters += actualMeters
                next.runnerMeters += actualMeters
            case .targetPace(let secondsPerKilometer):
                guard secondsPerKilometer.isFinite,
                      secondsPerKilometer > 0 else { return nil }
                next.ghostMeters += elapsedSeconds / secondsPerKilometer * 1_000
                next.runnerMeters += actualMeters
            }
        }
        return next
    }

    static func leadMeters(
        step: WatchRunningWorkoutStep,
        elapsedSeconds: TimeInterval,
        distanceMeters: Double
    ) -> Double? {
        guard step.phase == "work",
              let secondsPerKilometer = step.ghostPaceSecondsPerKilometer,
              secondsPerKilometer.isFinite, secondsPerKilometer > 0,
              elapsedSeconds.isFinite, elapsedSeconds >= 0,
              distanceMeters.isFinite, distanceMeters >= 0
        else { return nil }
        let expectedMeters = elapsedSeconds / secondsPerKilometer * 1_000
        return distanceMeters - expectedMeters
    }

    /// Recovery does not advance the virtual target at work pace. With
    /// follow enabled Ghost matches actual recovery progress, not a target
    /// distance. Threshold prevents misclassifying brief pace sensor spikes.
    static func followsRecovery(
        step: WatchRunningWorkoutStep,
        observedPaceSecondsPerKilometer: Double?
    ) -> Bool {
        guard step.phase == "recovery",
              step.ghostFollowsRecovery == true,
              let workPace = step.ghostPaceSecondsPerKilometer,
              workPace.isFinite, workPace > 0,
              let observedPaceSecondsPerKilometer,
              observedPaceSecondsPerKilometer.isFinite,
              observedPaceSecondsPerKilometer > 0 else { return false }
        let slowdown = Double(
            min(max(step.ghostRecoverySlowdownPercent ?? 25, 10), 60)
        ) / 100
        return observedPaceSecondsPerKilometer >= workPace / (1 - slowdown)
    }

}


/// Shared constant-pace comparison; seconds are an equivalent time gap at
/// the ghost's speed, not a prediction of future finish time.
enum ATHLTHSoloGhostComparison {
    enum Outcome: String, Codable, Hashable { case ahead, behind, tied, incomplete }
    struct SampledStats: Codable, Hashable {
        let largestLeadMeters: Double
        let largestDeficitMeters: Double
        let observedLeadChanges: Int
    }
    struct Result: Codable, Hashable {
        let leadMeters: Double
        let timeGapSeconds: Double
        let outcome: Outcome
        var sampledStats: SampledStats? = nil
        var report: ATHLTHGhostRaceReport? = nil
    }

    /// The existing measured minute checkpoints are intentionally used
    /// rather than inventing second-by-second race history. Missing or
    /// inconsistent samples make these optional statistics unavailable.
    static func sampledStats(samples: [ATHLTHRecordedRunningMinute], pace: Double,
                             finishElapsed: Double,
                             timeline: ATHLTHSoloGhostTimeline? = nil,
                             stepIndex: Int = 0) -> SampledStats? {
        guard finishElapsed.isFinite, finishElapsed > 0 else { return nil }
        let phase = samples.filter {
            $0.stepIndex == stepIndex && $0.stepElapsedAtEndSeconds <= finishElapsed + 0.5
        }.sorted { $0.stepElapsedAtEndSeconds < $1.stepElapsedAtEndSeconds }
        guard phase.count >= 2 else { return nil }
        var elapsed = 0.0, distance = 0.0, best = 0.0, worst = 0.0
        var sign = 0, changes = 0
        for sample in phase {
            let end = sample.stepElapsedAtEndSeconds
            let duration = sample.activeSeconds
            let meters = sample.recordedDistanceMeters
            guard end.isFinite, duration.isFinite, meters.isFinite,
                  duration > 0, meters >= 0, end > elapsed,
                  abs(end - elapsed - duration) <= 2 else { return nil }
            distance += meters
            elapsed = end
            guard let gap = timeline.map({ $0.lead(elapsed: elapsed, meters: distance) })
                    ?? lead(elapsed: elapsed, meters: distance, pace: pace) else { return nil }
            best = max(best, gap)
            worst = max(worst, -gap)
            let direction = gap >= 8 ? 1 : gap <= -8 ? -1 : 0
            if direction != 0 {
                if sign != 0 && sign != direction { changes += 1 }
                sign = direction
            }
        }
        return SampledStats(largestLeadMeters: best, largestDeficitMeters: worst, observedLeadChanges: changes)
    }

    /// Use the recorded race phase rather than the enclosing workout,
    /// which can include additional running after a completed goal.
    static func result(elapsed: Double, meters: Double, pace: Double,
                       targetMeters: Double?, targetSeconds: Double?,
                       samples: [ATHLTHRecordedRunningMinute] = [],
                       plan: ATHLTHGhostPacePlan? = nil,
                       stepIndex: Int = 0,
                       track: [ATHLTHGhostRaceReport.Sample] = []) -> Result? {
        guard let timeline = ATHLTHSoloGhostTimeline(averagePace: pace, targetMeters: targetMeters,
                                                     targetSeconds: targetSeconds, plan: plan),
              let lead = timeline.lead(elapsed: elapsed, meters: meters),
              let gap = timeline.timeGap(elapsed: elapsed, meters: meters),
              targetMeters == nil || targetSeconds == nil else { return nil }
        if let targetMeters, !targetMeters.isFinite || targetMeters <= 0 { return nil }
        if let targetSeconds, !targetSeconds.isFinite || targetSeconds <= 0 { return nil }
        let incomplete = targetMeters.map { meters < $0 } ?? targetSeconds.map { elapsed < $0 } ?? false
        // For a distance race compare against ghost's target finish time,
        // not the distance overshoot recorded on the last GPS sample.
        let finishGap: Double
        if !incomplete, let targetMeters {
            finishGap = targetMeters * pace / 1_000 - elapsed
        } else {
            finishGap = gap
        }
        guard finishGap.isFinite else { return nil }
        let outcome: Outcome = incomplete ? .incomplete
            : abs(finishGap) < 0.5 ? .tied : finishGap > 0 ? .ahead : .behind
        var answer = Result(leadMeters: lead, timeGapSeconds: finishGap, outcome: outcome,
                            sampledStats: sampledStats(samples: samples, pace: pace, finishElapsed: elapsed,
                                                       timeline: timeline, stepIndex: stepIndex))
        var covered = 0.0
        let minutes = samples.filter { $0.stepIndex == stepIndex && $0.recordedDistanceMeters.isFinite && $0.recordedDistanceMeters >= 0 }
            .sorted { $0.stepElapsedAtEndSeconds < $1.stepElapsedAtEndSeconds }
            .map { minute -> ATHLTHGhostRaceReport.Sample in
                covered += minute.recordedDistanceMeters
                return .init(elapsed: minute.stepElapsedAtEndSeconds, meters: covered)
            }
        let compared = targetMeters.map { min($0, meters) } ?? meters
        answer.report = ATHLTHGhostRaceReport.build(
            // Minutes fill any hole in the finer recording, for example
            // after the app was restarted during the race.
            samples: (minutes + track).sorted { $0.elapsed < $1.elapsed },
            elapsed: elapsed, meters: compared, targetMeters: targetMeters,
            outcome: outcome, leadMeters: compared - min(timeline.meters(atElapsed: elapsed), targetMeters ?? .greatestFiniteMagnitude),
            ghostSeconds: timeline.elapsed(atMeters: compared), usesMinuteSamples: track.count <= minutes.count,
            ghostElapsed: { timeline.elapsed(atMeters: $0) })
        answer.report?.setup = .init(paceSeconds: pace, targetMeters: targetMeters, targetSeconds: targetSeconds, plan: plan)
        return answer
    }

    static func coachPhrase(leadMeters: Double, pace: Double, norwegian: Bool) -> String? {
        guard let gap = timeGap(leadMeters: leadMeters, pace: pace) else { return nil }
        return coachPhrase(gapSeconds: gap, norwegian: norwegian)
    }

    static func coachPhrase(gapSeconds gap: Double, norwegian: Bool) -> String? {
        guard gap.isFinite, abs(gap) <= 86_400 else { return nil }
        let seconds = Int(abs(gap).rounded())
        if seconds < 1 { return norwegian ? "Du holder samme fart som ghosten." : "You are level with the ghost." }
        if norwegian {
            return gap > 0 ? "Du ligger \(seconds) sekunder foran ghosten." : "Du ligger \(seconds) sekunder bak ghosten."
        }
        return gap > 0 ? "You are \(seconds) seconds ahead of the ghost." : "You are \(seconds) seconds behind the ghost."
    }

    /// Said at the finish line, before any advice about continuing.
    static func finishPhrase(_ result: Result, norwegian: Bool) -> String? {
        let seconds = Int(abs(result.timeGapSeconds).rounded())
        let unit = norwegian ? (seconds == 1 ? "sekund" : "sekunder") : (seconds == 1 ? "second" : "seconds")
        switch result.outcome {
        case .ahead: return norwegian ? "I mål! Du slo ghosten med \(seconds) \(unit)." : "Finished! You beat the ghost by \(seconds) \(unit)."
        case .behind: return norwegian ? "I mål! Ghosten vant med \(seconds) \(unit)." : "Finished! The ghost won by \(seconds) \(unit)."
        case .tied: return norwegian ? "I mål! Du og ghosten kom likt." : "Finished! You and the ghost tied."
        case .incomplete: return nil
        }
    }

    static func timeGap(leadMeters: Double, pace: Double) -> Double? {
        guard leadMeters.isFinite, pace.isFinite, (120...1_800).contains(pace) else { return nil }
        let gap = leadMeters * pace / 1_000
        return gap.isFinite ? gap : nil
    }

    static func lead(elapsed: Double, meters: Double, pace: Double) -> Double? {
        guard elapsed.isFinite, meters.isFinite, elapsed >= 0, meters >= 0,
              pace.isFinite, (120...1_800).contains(pace) else { return nil }
        let result = meters - elapsed * 1_000 / pace
        return result.isFinite ? result : nil
    }
}


/// Independent ghost cues reuse the recording clock and existing voice
/// delivery gate. Stable lead changes require multiple distinct samples.
struct ATHLTHSoloGhostCueTracker {
    struct Cue {
        let key: String
        let text: String
        /// Set for a lead change: true when the runner took the lead.
        var tookLead: Bool? = nil
    }
    private var stepID: UUID?
    private var tracker = ATHLTHGhostLeadTracker()
    private var lastCueElapsed: Double?
    private var lastElapsed: Double?
    private var lastMeters: Double?
    private var pendingLead: Int?
    private var serial = 0
    private var finalAnnounced = false
    private var shiftAnnounced = false
    private var startAnnounced = false

    mutating func evaluate(stepID: UUID, elapsed: Double, meters: Double,
                           pace: Double, targetMeters: Double?, targetSeconds: Double?,
                           norwegian: Bool, plan: ATHLTHGhostPacePlan? = nil,
                           announcesLeadChanges: Bool = true,
                           announcesFinalStretch: Bool = true,
                           announcesStart: Bool = false) -> Cue? {
        if self.stepID != stepID || elapsed < (lastElapsed ?? 0) || meters < (lastMeters ?? 0) {
            self = .init()
            self.stepID = stepID
        }
        guard let timeline = ATHLTHSoloGhostTimeline(averagePace: pace, targetMeters: targetMeters,
                                                     targetSeconds: targetSeconds, plan: plan),
              let gap = timeline.lead(elapsed: elapsed, meters: meters),
              elapsed > (lastElapsed ?? -1) else { return nil }
        lastElapsed = elapsed
        lastMeters = meters
        if announcesStart && !startAnnounced {
            startAnnounced = true
            if elapsed <= 10 {
                lastCueElapsed = elapsed
                return Cue(key: stepID.uuidString + "-start",
                           text: norwegian ? "Løpet er i gang. Ghosten har startet." : "The race is on. The ghost has started.")
            }
        }
        if tracker.observe(signedGapMeters: gap, elapsedSeconds: elapsed) {
            pendingLead = tracker.confirmedSign
        }
        if let pendingLead, pendingLead != tracker.confirmedSign { self.pendingLead = nil }
        let remainingMeters = targetMeters.map { $0 - meters }
        let remainingSeconds = targetSeconds.map { $0 - elapsed }
        let finalMeters = remainingMeters.map { $0 > 0 && $0 <= min(1_000, (targetMeters ?? 0) * 0.2) } ?? false
        let finalTime = remainingSeconds.map { $0 > 0 && $0 <= min(60, (targetSeconds ?? 0) * 0.2) } ?? false
        if announcesFinalStretch && !finalAnnounced && (finalMeters || finalTime) {
            finalAnnounced = true
            lastCueElapsed = elapsed
            let text = finalMeters
                ? (norwegian ? "Siste del av distansen." : "Final stretch of the distance.")
                : (norwegian ? "Siste del av tiden." : "Final stretch of the timed race.")
            return Cue(key: stepID.uuidString + "-finish", text: text)
        }
        if !shiftAnnounced, let shift = timeline.shiftElapsed, elapsed >= shift {
            shiftAnnounced = true
            // Joining late (for example after a restart) is not a gear change.
            if elapsed - shift <= 20 {
                lastCueElapsed = elapsed
                let faster = timeline.shape == .negativeSplit
                return Cue(key: stepID.uuidString + "-shift", text: faster
                    ? (norwegian ? "Ghosten øker farten nå." : "The ghost is speeding up now.")
                    : (norwegian ? "Ghosten roer ned nå." : "The ghost is easing off now."))
            }
        }
        guard announcesLeadChanges, let pending = pendingLead, elapsed >= 10,
              elapsed - (lastCueElapsed ?? -60) >= 20,
              (pending > 0 && gap >= 8) || (pending < 0 && gap <= -8) else { return nil }
        pendingLead = nil
        serial += 1
        lastCueElapsed = elapsed
        return Cue(key: stepID.uuidString + "-lead-" + String(serial),
                   text: pending > 0
                    ? (norwegian ? "Du har tatt ledelsen." : "You have taken the lead.")
                    : (norwegian ? "Ghosten har tatt ledelsen." : "The ghost has taken the lead."),
                   tookLead: pending > 0)
    }

    mutating func invalidatePending() {
        tracker.invalidatePending()
        pendingLead = nil
    }
}
