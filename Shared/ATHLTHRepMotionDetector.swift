import Foundation

/// Initial heuristic profiles, not validated exercise recognition. Live
/// selection uses audited catalog identifiers; unknown movements stay manual.
enum ATHLTHRepMotionProfile: String, Equatable {
    case generic, curl, lateralRaise, triceps, row

    static func forExercise(_ name: String?) -> Self? {
        guard let name else { return nil }
        let key = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "bicepscurl", "biceps curl", "bicep curl", "dumbbell curl", "dumbbell biceps curl",
             "bicepscurl med manualer", "bicepscurl med hantler", "hammercurl", "hammer curl",
             "hammer curl med manualer", "hammercurl med manualer":
            return .curl
        case "sidehev", "sidehev med manualer", "sidehev med hantler", "lateral raise", "dumbbell lateral raise":
            return .lateralRaise
        default:
            return nil
        }
    }

    /// IDs derived from the immutable athlth-native: catalog slugs.
    static func forLibraryExercise(_ id: UUID?, experimental: Bool = false) -> Self? {
        switch id?.uuidString.lowercased() {
        case "eb73c410-e1a7-98dc-36b4-594464a34407", // dumbbell-curl
             "86bcfff3-e067-186b-d563-b35c79a87e93": // hammer-curl
            return .curl
        case "e171cb0d-00a2-2eba-435e-aa2b88343d16", // lateral-raise
             "a928c504-6547-3ade-9fbb-0f170bbd8ed4": // lateral-raise-unspecified
            return .lateralRaise
        case "59a21997-20bf-a6a6-4fcd-c613fd011747", // barbell-curl
             "a9079335-37b9-3a7e-c0ec-e205322771c7", // cable-curl
             "7d133a14-cae8-4356-5c15-eb7a8fe14378", // incline-db-curl
             "09c315a2-9480-c423-3ef3-f8c3989bea76": // bayesian-curl
            return experimental ? .curl : nil
        case "2cffdc33-b93e-7c24-10ae-81d47a8ed59f", // triceps-pushdown
             "66a9b30b-af57-aceb-851e-ffa8fb07133c", // overhead-triceps-extension
             "0207a806-45ee-e75b-aaed-a864d7e475ed": // skullcrusher
            return experimental ? .triceps : nil
        case "70ef2690-1baf-af2b-97d7-ed98d540e04c", // seated-cable-row
             "c520bc7f-27c3-093b-aed1-6b8ba7e68e97", // barbell-row
             "3bf0279e-0efd-07fd-ce41-b4670036d5b5", // one-arm-dumbbell-row
             "e8f37b6a-c075-8755-62e3-9cca654c43d1", // chest-supported-row
             "508aff72-5864-f68d-6998-800fd2b5d3fe", // dumbbell-row
             "6dd5b273-2f82-ffb0-d7b1-2fb0a8f34ea3": // seal-row
            return experimental ? .row : nil
        default: return nil
        }
    }

    var minimumExcursion: Double {
        switch self {
        case .generic: return 0.60
        case .curl: return 0.65
        case .lateralRaise: return 0.55
        case .triceps: return 0.70
        case .row: return 0.48
        }
    }
    var minimumReturn: Double {
        switch self {
        case .row: return 0.40
        case .lateralRaise: return 0.45
        default: return 0.55
        }
    }
    var minimumCycleSeconds: Double {
        switch self {
        case .generic: return 0.7
        case .row: return 1.15
        default: return 0.9
        }
    }
}

/// Existing four-phase tempo prescription (eccentric, pause, concentric,
/// pause). Only unambiguous numeric targets without programmed holds are
/// eligible for automatic cadence cues: wrist rotation cannot verify holds.
enum ATHLTHRepMotionTempoTarget {
    static func seconds(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens: [String]
        if text.contains("-") {
            tokens = text.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        } else if text.count == 4 {
            tokens = text.map(String.init)
        } else { return nil }
        guard tokens.count == 4, tokens.allSatisfy({ $0.count == 1 }),
              tokens.allSatisfy({ $0.first?.isASCII == true }),
              let eccentric = Int(tokens[0]), let bottom = Int(tokens[1]),
              let concentric = Int(tokens[2]), let top = Int(tokens[3]),
              eccentric > 0, concentric > 0, bottom == 0, top == 0,
              (2...8).contains(eccentric + concentric) else { return nil }
        return Double(eccentric + concentric)
    }

    static func significantlyDifferent(_ cycles: [ATHLTHRepMotionCycle], target: Double) -> Bool {
        guard cycles.count >= 3, target.isFinite, target > 0 else { return false }
        let recent = cycles.suffix(3)
        // All three complete cycles must differ in the same direction.
        let margin = max(0.6, target * 0.30)
        return recent.allSatisfy { $0.elapsed >= target + margin } ||
            recent.allSatisfy { $0.elapsed <= target - margin }
    }
}

/// Motion-specific voice frequency, independent of the regular Coach prompts.
enum ATHLTHRepMotionVoiceLevel: String, CaseIterable, Identifiable {
    case off, minimal, milestones, everyRep
    var id: String { rawValue }

    func announcesCountdown(_ remaining: Int) -> Bool {
        self != .off && (1...3).contains(remaining)
    }

    func announcesRep(_ count: Int, target: Int) -> Bool {
        guard count > 0 else { return false }
        switch self {
        case .off, .minimal: return false
        case .milestones: return count % 5 == 0 || (target > 0 && count == target)
        case .everyRep: return true
        }
    }
}

/// The detector observes wrist rotation, not muscle tension or load.
/// Outward/return are sensor phases, not guaranteed concentric/eccentric phases.
struct ATHLTHRepMotionCycle: Codable, Hashable {
    let elapsed: Double
    let outwardActive: Double
    let returnActive: Double
    let excursion: Double

    var activeSeconds: Double { outwardActive + returnActive }
}

/// Compact evidence for a single explicitly confirmed set. Never a source
/// of official repetitions, volume, HealthKit records or competition scores.
struct ATHLTHRepMotionEvidence: Codable, Hashable {
    let detectedReps: Int
    let confirmedReps: Int
    let cycles: [ATHLTHRepMotionCycle]?
    var captureWrist: Int? = nil
    var sensorInterrupted: Bool? = nil

    static func make(summary: ATHLTHRepMotionCycleSummary, detected: Int,
                     confirmed: Int, uninterrupted: Bool, captureWrist: Int? = nil) -> Self? {
        guard summary.count == detected else { return nil }
        return Self(detectedReps: detected, confirmedReps: confirmed,
                    cycles: summary.timings(confirmed: confirmed, uninterrupted: uninterrupted),
                    captureWrist: captureWrist, sensorInterrupted: uninterrupted ? nil : true)
            .validated(against: confirmed)
    }

    func validated(against reps: Int?) -> Self? {
        guard let reps, reps == confirmedReps, (0...100).contains(reps),
              (0...100).contains(detectedReps) else { return nil }
        guard let cycles else { return self }
        guard sensorInterrupted != true, reps > 0, detectedReps == reps, cycles.count == reps,
              cycles.allSatisfy({ cycle in
                  cycle.elapsed.isFinite && (0.5...10.25).contains(cycle.elapsed) &&
                  cycle.outwardActive.isFinite && cycle.outwardActive > 0 &&
                  cycle.returnActive.isFinite && cycle.returnActive > 0 &&
                  cycle.activeSeconds <= cycle.elapsed + 0.001 &&
                  cycle.excursion.isFinite && cycle.excursion > 0 && cycle.excursion <= 120
              }) else { return nil }
        return self
    }

    var correction: Int { confirmedReps - detectedReps }
    var averageSeconds: Double? {
        guard let cycles, !cycles.isEmpty else { return nil }
        return cycles.reduce(0) { $0 + $1.elapsed } / Double(cycles.count)
    }
    var activeSeconds: Double? { cycles.map { $0.reduce(0) { $0 + $1.activeSeconds } } }
    // Internal consistency heuristic, not a measured accuracy probability.
    // Never present it as a user-facing quality score.
    var internalConsistency: Double? {
        guard let cycles, cycles.count >= 3,
              let low = cycles.map(\.excursion).min(),
              let high = cycles.map(\.excursion).max(),
              low.isFinite, high.isFinite, low > 0, high > 0 else { return nil }
        return min(1, low / high)
    }

    var suggestsManualCount: Bool {
        (abs(correction) >= 2 && Double(abs(correction)) >= Double(max(1, confirmedReps)) * 0.20)
            || (internalConsistency.map { $0 < 0.45 } ?? false)
    }

    /// Descriptive timing change, not a diagnosis of fatigue. A minimum of
    /// six complete observed reps is required, with nonoverlapping windows.
    var finalRepsSlower: Bool? {
        guard let cycles, cycles.count >= 6 else { return nil }
        let first = cycles.prefix(3).reduce(0) { $0 + $1.elapsed } / 3
        let last = cycles.suffix(3).reduce(0) { $0 + $1.elapsed } / 3
        guard first > 0 else { return nil }
        return last >= first * 1.25 && last - first >= 0.3
    }
}

/// Aggregate only complete detected cycles, never retain raw sensor samples.
struct ATHLTHRepMotionCycleSummary {
    private(set) var count = 0
    private(set) var smallest = Double.infinity
    private(set) var largest = 0.0
    private(set) var cycles: [ATHLTHRepMotionCycle] = []

    // No timing for corrected counts, interrupted sensor streams or legacy
    // aggregates without complete cycle timings.
    func timings(confirmed: Int, uninterrupted: Bool) -> [ATHLTHRepMotionCycle]? {
        guard uninterrupted, confirmed > 0, count == confirmed,
              cycles.count == confirmed else { return nil }
        return cycles
    }

    mutating func record(cycle: ATHLTHRepMotionCycle) {
        guard cycles.count < 100, cycle.elapsed.isFinite, cycle.elapsed > 0,
              cycle.outwardActive.isFinite, cycle.returnActive.isFinite,
              cycle.outwardActive > 0, cycle.returnActive > 0,
              cycle.activeSeconds <= cycle.elapsed + 0.001,
              cycle.excursion.isFinite, cycle.excursion > 0 else { return }
        record(excursion: cycle.excursion)
        cycles.append(cycle)
    }


    mutating func record(excursion: Double) {
        guard excursion.isFinite, excursion > 0 else { return }
        count += 1
        smallest = min(smallest, excursion)
        largest = max(largest, excursion)
    }

    func calibration(profile: ATHLTHRepMotionProfile, confirmed: Int) -> ATHLTHRepMotionCalibration? {
        guard count >= 3, confirmed == count, smallest >= 0.35,
              largest <= 3.5, largest <= smallest * 1.8 else { return nil }
        return ATHLTHRepMotionCalibration(
            profile: profile.rawValue,
            excursion: min(profile.minimumExcursion * 1.35,
                           max(profile.minimumExcursion * 0.85, smallest * 0.70)),
            confirmedSets: 1,
            typicalSeconds: cycles.count == count ? cycles.reduce(0) { $0 + $1.elapsed } / Double(count) : nil,
            typicalExcursion: cycles.count == count ? cycles.reduce(0) { $0 + $1.excursion } / Double(count) : nil)
    }
}

struct ATHLTHRepMotionCalibration: Codable, Equatable {
    let profile: String
    let excursion: Double
    // Optional for previously stored V1 calibrations.
    var confirmedSets: Int? = nil
    var typicalSeconds: Double? = nil
    var typicalExcursion: Double? = nil

    func incorporating(_ candidate: Self, profile: ATHLTHRepMotionProfile) -> Self {
        guard self.profile == profile.rawValue, candidate.profile == self.profile else { return candidate }
        let prior = min(20, max(1, confirmedSets ?? 1))
        // Bound the influence of a single confirmed set, including outliers.
        let previous = threshold(for: profile)
        let next = candidate.threshold(for: profile)
        let bounded = min(previous * 1.10, max(previous * 0.90, next))
        return Self(profile: self.profile,
                    excursion: previous + (bounded - previous) / Double(prior + 1),
                    confirmedSets: min(20, prior + 1),
                    typicalSeconds: Self.merge(typicalSeconds, candidate.typicalSeconds, prior: prior),
                    typicalExcursion: Self.merge(typicalExcursion, candidate.typicalExcursion, prior: prior))
    }

    private static func merge(_ old: Double?, _ new: Double?, prior: Int) -> Double? {
        guard let new, new.isFinite, new > 0 else { return old }
        guard let old, old.isFinite, old > 0 else { return new }
        let bounded = min(old * 1.2, max(old * 0.8, new))
        return old + (bounded - old) / Double(prior + 1)
    }

    func threshold(for profile: ATHLTHRepMotionProfile) -> Double {
        guard self.profile == profile.rawValue, excursion.isFinite else {
            return profile.minimumExcursion
        }
        return min(profile.minimumExcursion * 1.35, max(profile.minimumExcursion * 0.85, excursion))
    }
}

enum ATHLTHRepMotionPreparation {
    static func duration(_ preference: Int) -> Int {
        [3, 5, 10].contains(preference) ? preference : 3
    }

    static func remaining(deadline: TimeInterval, now: TimeInterval) -> Int {
        guard deadline.isFinite, now.isFinite else { return 0 }
        return Int(ceil(min(10, max(0, deadline - now))))
    }
}

/// Supplemental motion only inhibits an idle review. It cannot create
/// repetitions. Head data is aged on the receiving device's monotonic clock,
/// so no cross-device clock alignment or connectivity is assumed.
enum ATHLTHRepMotionContext {
    static func isMoving(acceleration: Double, rotation: Double) -> Bool {
        (acceleration.isFinite && acceleration >= 0.18) ||
        (rotation.isFinite && rotation >= 0.35)
    }

    static func freshHeadMovement(movingAt: Double?, receivedAt: Double) -> Bool {
        guard let movingAt, movingAt.isFinite, receivedAt.isFinite else { return false }
        return (0...0.5).contains(receivedAt - movingAt)
    }
}

/// Conservative experimental wrist-rotation cycle detector. This is NOT
/// exercise recognition or a trained model. Reject incomplete cycles,
/// gaps, noise and very fast reversals. Only proposes a draft count.
struct ATHLTHRepMotionDetector {
    let profile: ATHLTHRepMotionProfile
    let calibration: ATHLTHRepMotionCalibration?
    private(set) var summary = ATHLTHRepMotionCycleSummary()
    private(set) var count = 0
    private var lastTimestamp: Double?
    private var axis: Int?
    private var direction: Double = 0
    private var outward = 0.0
    private var inward = 0.0
    private var cycleStart: Double?
    private var returning = false
    private var outwardActive = 0.0
    private var returnActive = 0.0
    private var quietSince: Double?
    private(set) var suggestsReview = false
    private(set) var uninterrupted = true
    private var reviewQuietSeconds: Double {
        ATHLTHRepMotionFlowPolicy.reviewQuietSeconds(typicalRepSeconds: calibration?.typicalSeconds)
    }

    /// Preserve completed reps across a review/continue transition but do
    /// not bridge a partial rep or claim uninterrupted timing.
    mutating func interrupt() {
        resetCycle()
        lastTimestamp = nil
        quietSince = nil
        suggestsReview = false
        uninterrupted = false
    }

    init(profile: ATHLTHRepMotionProfile = .generic, calibration: ATHLTHRepMotionCalibration? = nil) {
        self.profile = profile
        self.calibration = calibration
    }

    // Count only. No inferred cycles, tempo or calibration after a recovery.
    mutating func restoreCount(_ value: Int) {
        reset()
        count = min(100, max(0, value))
        interrupt()
    }

    mutating func reset() { self = Self(profile: profile, calibration: calibration) }

    private mutating func resetCycle() {
        axis = nil; direction = 0; outward = 0; inward = 0
        cycleStart = nil; returning = false
        outwardActive = 0; returnActive = 0
    }

    @discardableResult
    mutating func ingest(timestamp: Double, x: Double, y: Double, z: Double, supplementalMotion: Bool = false) -> Int {
        guard timestamp.isFinite, x.isFinite, y.isFinite, z.isFinite else {
            interrupt(); return count
        }
        let previous = lastTimestamp
        lastTimestamp = timestamp
        guard let previous else { return count }
        let dt = timestamp - previous
        guard dt > 0, dt <= 0.25 else { interrupt(); return count }
        let rates = [x, y, z]
        guard rates.allSatisfy({ abs($0) <= 12 }) else { interrupt(); return count }
        if let cycleStart, timestamp - cycleStart > 10 {
            // A substantial incomplete excursion cannot be timed as a
            // completed repetition. Start a fresh idle observation window.
            if outward >= (calibration?.threshold(for: profile) ?? profile.minimumExcursion) || returning {
                uninterrupted = false
                quietSince = nil
                suggestsReview = false
            }
            resetCycle()
        }
        let substantialPartialCycle = returning ||
            outward >= (calibration?.threshold(for: profile) ?? profile.minimumExcursion)
        if count > 0 && !substantialPartialCycle && !supplementalMotion &&
            rates.allSatisfy({ abs($0) <= 0.15 }) {
            if quietSince == nil { quietSince = timestamp }
            if let quietSince, timestamp - quietSince >= reviewQuietSeconds {
                suggestsReview = true
            }
        } else {
            quietSince = nil
            suggestsReview = false
        }
        if axis == nil {
            guard let dominant = rates.indices.max(by: { abs(rates[$0]) < abs(rates[$1]) }),
                  abs(rates[dominant]) >= 0.45 else { return count }
            axis = dominant
            direction = rates[dominant] > 0 ? 1 : -1
            cycleStart = previous
        }
        guard let axis, let cycleStart else { return count }
        let signed = rates[axis] * direction
        if !returning {
            if signed > 0.15 { outward += signed * dt; outwardActive += dt }
            else if signed < -0.25 {
                guard outward >= (calibration?.threshold(for: profile) ?? profile.minimumExcursion) else { resetCycle(); return count }
                returning = true
                inward = -signed * dt
                returnActive = dt
            }
        } else {
            if signed < -0.15 { inward += -signed * dt; returnActive += dt }
            else if signed > 0.35 {
                // Reversing again before a full return is an incomplete repetition.
                // Keep confirmed counts, but exclude this set from tempo learning.
                uninterrupted = false
                resetCycle()
                return count
            }
            if inward >= max(profile.minimumReturn, outward * 0.8) {
                if timestamp - cycleStart >= profile.minimumCycleSeconds && count < 100 {
                    count += 1
                    summary.record(cycle: ATHLTHRepMotionCycle(
                        elapsed: timestamp - cycleStart, outwardActive: outwardActive,
                        returnActive: returnActive, excursion: outward))
                }
                resetCycle()
            }
        }
        return count
    }
}


/// A count is tied to exactly one started effort, not merely an exercise name.
/// Shared by the Watch UI and the final command guard.
struct ATHLTHRepMotionSetKey: Equatable, Codable {
    let workoutID: UUID
    let exerciseIndex: Int
    let setIndex: Int
    let effortStartedAt: Date
}

extension WatchStrengthSessionSnapshot {
    var motionRepSetSupported: Bool {
        hasExercisePrescription && exerciseName != nil &&
        targetKindRaw == "reps" && inputMode != .iPhone &&
        isEmbeddedRunningInterval != true && !isResting && !currentExerciseComplete
    }

    var motionRepProfile: ATHLTHRepMotionProfile? { motionRepProfile(allowExperimental: false) }

    func motionRepProfile(allowExperimental: Bool) -> ATHLTHRepMotionProfile? {
        guard motionRepSetSupported else { return nil }
        return ATHLTHRepMotionProfile.forLibraryExercise(
            exerciseQueue?.first(where: { $0.index == exerciseIndex })?.libraryExerciseID,
            experimental: allowExperimental)
    }

    var motionRepPlanTempo: String? {
        guard let plans = exerciseQueue?.first(where: { $0.index == exerciseIndex })?.setPlans,
              plans.indices.contains(setIndex) else { return nil }
        return plans[setIndex].plannedTempo
    }

    var motionRepSetKey: ATHLTHRepMotionSetKey? {
        guard motionRepSetSupported, let setEffortStartedAt else { return nil }
        return ATHLTHRepMotionSetKey(workoutID: workoutID, exerciseIndex: exerciseIndex,
                                    setIndex: setIndex, effortStartedAt: setEffortStartedAt)
    }
}

/// Only an explicit athlete action can start an effort or confirm a set.
/// Idle and target events may request review, but never complete the set.
enum ATHLTHRepMotionFlowPolicy {
    static let gestureReviewDelay: TimeInterval = 0.8
    static let sensorSilenceLimit: TimeInterval = 3

    static func reviewQuietSeconds(typicalRepSeconds: Double?) -> Double {
        guard let typicalRepSeconds, typicalRepSeconds.isFinite, typicalRepSeconds > 0 else { return 8 }
        return min(15, max(8, typicalRepSeconds * 2))
    }

    static func mayOpenCounting(supported: Bool, hasProfile: Bool,
                                automatic: Bool, handsFree: Bool) -> Bool {
        supported && (handsFree || (automatic && hasProfile))
    }

    static func manualTargetReview(count: Int, target: Int, alreadySuggested: Bool,
                                   handsFree: Bool, autoReview: Bool) -> Bool {
        handsFree && autoReview && !alreadySuggested &&
            (1...100).contains(target) && count == target
    }

    static func gestureCanConfirm(reviewOpenedAt: TimeInterval?, now: TimeInterval) -> Bool {
        guard let reviewOpenedAt, reviewOpenedAt.isFinite, now.isFinite else { return false }
        return now - reviewOpenedAt >= gestureReviewDelay
    }

    static func sensorIsSilent(lastSampleAt: TimeInterval?, startedAt: TimeInterval,
                               now: TimeInterval) -> Bool {
        let anchor = lastSampleAt ?? startedAt
        guard anchor.isFinite, now.isFinite, startedAt.isFinite,
              anchor >= startedAt, anchor <= now else { return true }
        return now - anchor >= sensorSilenceLimit
    }
}

/// Scoped to one recoverable effort. A restarted effort, another set or a different account's
/// workout must never inherit the previous count.
struct ATHLTHMotionDraft: Codable {
    let key: ATHLTHRepMotionSetKey
    let reps: Int
    let detected: Int?
    let interrupted: Bool

    func matches(_ current: ATHLTHRepMotionSetKey?) -> Bool {
        current == key && (0...100).contains(reps)
    }
}

enum ATHLTHRepMotionCountPolicy {
    static func increment(_ count: Int) -> Int { min(99, max(0, count)) + 1 }
    static func decrement(_ count: Int) -> Int { max(0, min(100, count) - 1) }
    static func canConfirm(_ count: Int, expected: ATHLTHRepMotionSetKey,
                           current: ATHLTHRepMotionSetKey?) -> Bool {
        (1...100).contains(count) && expected == current
    }
}


// Shared headphone response classifier.
enum ATHLTHMotionAnswer: String, Codable, Equatable {
    case yes, no
}

struct ATHLTHMotionGesture: Equatable {
    let answer: ATHLTHMotionAnswer
    let peak: Double
}

/// Each window has a neutral reference, a deliberate single-axis excursion
/// and a return to neutral. No answer is inferred from missing data.
struct ATHLTHMotionResponseWindow {
    var pitchThreshold = 0.32
    var yawThreshold = 0.32
    private var reference: (pitch: Double, yaw: Double)?
    private var startedAt: Double?
    private var lastTimestamp = -Double.infinity
    private var neutralSamples = 0
    private var excursion: (answer: ATHLTHMotionAnswer, time: Double, peak: Double)?
    private(set) var rejected = false
    private(set) var answer: ATHLTHMotionGesture?

    var isArmed: Bool {
        guard let startedAt else { return false }
        return !rejected && answer == nil && neutralSamples >= 5 &&
            lastTimestamp - startedAt >= 0.7
    }

    init(pitchThreshold: Double = 0.32, yawThreshold: Double = 0.32) {
        self.pitchThreshold = pitchThreshold
        self.yawThreshold = yawThreshold
    }

    static func angle(_ value: Double) -> Double {
        atan2(sin(value), cos(value))
    }

    mutating func ingest(timestamp: Double, pitch: Double, yaw: Double,
                         acceleration: Double) -> ATHLTHMotionGesture? {
        guard !rejected, answer == nil, timestamp.isFinite, pitch.isFinite,
              yaw.isFinite, acceleration.isFinite, acceleration >= 0,
              timestamp > lastTimestamp else { return nil }
        if lastTimestamp.isFinite && timestamp - lastTimestamp > 0.5 {
            rejected = true
            return nil
        }
        lastTimestamp = timestamp
        guard let reference, let startedAt else {
            guard acceleration <= 0.45 else { rejected = true; return nil }
            self.reference = (pitch, yaw)
            self.startedAt = timestamp
            neutralSamples = 1
            return nil
        }
        let p = abs(Self.angle(pitch - reference.pitch))
        let y = abs(Self.angle(yaw - reference.yaw))
        guard timestamp - startedAt <= 6, acceleration <= 0.45 else {
            rejected = true
            return nil
        }
        if timestamp - startedAt < 0.7 {
            guard p < 0.12, y < 0.12 else {
                rejected = true
                return nil
            }
            neutralSamples += 1
            return nil
        }
        guard neutralSamples >= 5 else { rejected = true; return nil }
        if let current = excursion {
            let primary = current.answer == .yes ? p : y
            let other = current.answer == .yes ? y : p
            let threshold = current.answer == .yes ? pitchThreshold : yawThreshold
            let otherThreshold = current.answer == .yes ? yawThreshold : pitchThreshold
            let elapsed = timestamp - current.time
            guard elapsed <= 1.5, other < otherThreshold * 0.8 else {
                rejected = true
                return nil
            }
            let peak = max(primary, current.peak)
            if primary < threshold * 0.38 && other < otherThreshold * 0.38 {
                guard elapsed >= 0.15 else { rejected = true; return nil }
                let detected = ATHLTHMotionGesture(answer: current.answer, peak: peak)
                answer = detected
                return detected
            }
            excursion = (current.answer, current.time, peak)
        } else if p >= pitchThreshold || y >= yawThreshold {
            if p >= pitchThreshold && y < yawThreshold * 0.65 {
                excursion = (.yes, timestamp, p)
            } else if y >= yawThreshold && p < pitchThreshold * 0.65 {
                excursion = (.no, timestamp, y)
            } else {
                rejected = true
            }
        }
        return nil
    }
}

struct ATHLTHMotionCalibration: Codable, Equatable {
    var owner: String
    var routeUID: String
    var nodPeak: Double? = nil
    var shakePeak: Double? = nil

    var ready: Bool {
        guard let nodPeak, let shakePeak else { return false }
        return (0.25...1.3).contains(nodPeak) && (0.25...1.3).contains(shakePeak)
    }

    func responseWindow() -> ATHLTHMotionResponseWindow {
        ATHLTHMotionResponseWindow(
            pitchThreshold: min(0.55, max(0.20, (nodPeak ?? 0.5) * 0.65)),
            yawThreshold: min(0.55, max(0.20, (shakePeak ?? 0.5) * 0.65))
        )
    }
}


enum ATHLTHHeadReviewPolicy {
    enum Action: Equatable { case acknowledge, resume, ignore }
    static func action(answer: ATHLTHMotionAnswer, sameSet: Bool, sameCount: Bool,
                       promptFinished: Bool, calibrated: Bool, mayResume: Bool) -> Action {
        guard sameSet, sameCount, promptFinished, calibrated else { return .ignore }
        return answer == .yes ? .acknowledge : (mayResume ? .resume : .ignore)
    }
}
