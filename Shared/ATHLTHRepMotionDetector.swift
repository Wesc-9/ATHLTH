import Foundation

/// Initial heuristic profiles, not validated exercise recognition. Match
/// exact localized names only; unknown or unsupported movements use manual
/// input rather than inventing a count.
enum ATHLTHRepMotionProfile: String, Equatable {
    case generic, curl, lateralRaise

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

    var minimumExcursion: Double {
        switch self {
        case .generic: return 0.60
        case .curl: return 0.65
        case .lateralRaise: return 0.55
        }
    }
    var minimumReturn: Double { self == .lateralRaise ? 0.45 : 0.55 }
    var minimumCycleSeconds: Double { self == .generic ? 0.7 : 0.9 }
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

/// Aggregate only complete detected cycles, never retain raw sensor samples.
struct ATHLTHRepMotionCycleSummary {
    private(set) var count = 0
    private(set) var smallest = Double.infinity
    private(set) var largest = 0.0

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
                           max(profile.minimumExcursion * 0.85, smallest * 0.70)))
    }
}

struct ATHLTHRepMotionCalibration: Codable, Equatable {
    let profile: String
    let excursion: Double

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

    init(profile: ATHLTHRepMotionProfile = .generic, calibration: ATHLTHRepMotionCalibration? = nil) {
        self.profile = profile
        self.calibration = calibration
    }

    mutating func reset() { self = Self(profile: profile, calibration: calibration) }

    private mutating func resetCycle() {
        axis = nil; direction = 0; outward = 0; inward = 0
        cycleStart = nil; returning = false
    }

    @discardableResult
    mutating func ingest(timestamp: Double, x: Double, y: Double, z: Double) -> Int {
        guard timestamp.isFinite, x.isFinite, y.isFinite, z.isFinite else {
            resetCycle(); lastTimestamp = nil; return count
        }
        let previous = lastTimestamp
        lastTimestamp = timestamp
        guard let previous else { return count }
        let dt = timestamp - previous
        guard dt > 0, dt <= 0.25 else { resetCycle(); return count }
        let rates = [x, y, z]
        guard rates.allSatisfy({ abs($0) <= 12 }) else { resetCycle(); return count }
        if let cycleStart, timestamp - cycleStart > 10 { resetCycle() }
        if axis == nil {
            guard let dominant = rates.indices.max(by: { abs(rates[$0]) < abs(rates[$1]) }),
                  abs(rates[dominant]) >= 0.45 else { return count }
            axis = dominant
            direction = rates[dominant] > 0 ? 1 : -1
            cycleStart = timestamp
        }
        guard let axis, let cycleStart else { return count }
        let signed = rates[axis] * direction
        if !returning {
            if signed > 0.15 { outward += signed * dt }
            else if signed < -0.25 {
                guard outward >= (calibration?.threshold(for: profile) ?? profile.minimumExcursion) else { resetCycle(); return count }
                returning = true
                inward = -signed * dt
            }
        } else {
            if signed < -0.15 { inward += -signed * dt }
            else if signed > 0.35 { resetCycle(); return count }
            if inward >= max(profile.minimumReturn, outward * 0.8) {
                if timestamp - cycleStart >= profile.minimumCycleSeconds && count < 100 {
                    count += 1
                    summary.record(excursion: outward)
                }
                resetCycle()
            }
        }
        return count
    }
}


/// A count is tied to exactly one started effort, not merely an exercise name.
/// Shared by the Watch UI and the final command guard.
struct ATHLTHRepMotionSetKey: Equatable {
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

    var motionRepProfile: ATHLTHRepMotionProfile? {
        guard motionRepSetSupported else { return nil }
        return ATHLTHRepMotionProfile.forExercise(exerciseName)
    }

    var motionRepSetKey: ATHLTHRepMotionSetKey? {
        guard motionRepSetSupported, let setEffortStartedAt else { return nil }
        return ATHLTHRepMotionSetKey(workoutID: workoutID, exerciseIndex: exerciseIndex,
                                    setIndex: setIndex, effortStartedAt: setEffortStartedAt)
    }
}

enum ATHLTHRepMotionCountPolicy {
    static func increment(_ count: Int) -> Int { min(99, max(0, count)) + 1 }
    static func decrement(_ count: Int) -> Int { max(0, min(100, count) - 1) }
    static func canConfirm(_ count: Int, expected: ATHLTHRepMotionSetKey,
                           current: ATHLTHRepMotionSetKey?) -> Bool {
        (0...100).contains(count) && expected == current
    }
}
