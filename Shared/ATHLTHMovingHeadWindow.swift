import Foundation

/// Recognizes a nod or a shake while running or walking. Every step moves the
/// head a little, so the readings are smoothed over about one step, and the
/// answer is compared with how the head was carried just before. Nothing here
/// may do anything that cannot be undone: it only answers small questions.
struct ATHLTHMovingHeadWindow {
    let pitchThreshold: Double
    let yawThreshold: Double

    private struct Reading { let time, pitch, yaw: Double }
    private static let smoothing = 0.34
    private static let settling = 0.9

    private var recent: [Reading] = []
    private var settledFrom: Double?
    private var rest: (pitch: Double, yaw: Double)?
    private var movement: (answer: ATHLTHMotionAnswer, from: Double)?
    private var latest = -Double.infinity
    private(set) var answer: ATHLTHMotionAnswer?

    init(pitchThreshold: Double = 0.24, yawThreshold: Double = 0.28) {
        self.pitchThreshold = pitchThreshold
        self.yawThreshold = yawThreshold
    }

    var isReady: Bool { rest != nil && answer == nil }

    mutating func ingest(timestamp: Double, pitch: Double, yaw: Double) -> ATHLTHMotionAnswer? {
        guard answer == nil, timestamp.isFinite, pitch.isFinite, yaw.isFinite, timestamp > latest else { return nil }
        if timestamp - latest > 0.5 { startOver() }
        latest = timestamp
        // Angles are kept close to each other, so a turn past half a circle
        // never looks like a jump.
        let near = recent.last
        recent.append(Reading(
            time: timestamp,
            pitch: near.map { $0.pitch + ATHLTHMotionResponseWindow.angle(pitch - $0.pitch) } ?? pitch,
            yaw: near.map { $0.yaw + ATHLTHMotionResponseWindow.angle(yaw - $0.yaw) } ?? yaw))
        recent.removeAll { timestamp - $0.time > Self.settling + 0.3 }
        guard let head = average(since: timestamp - Self.smoothing) else { return nil }

        guard let rest else {
            settle(at: timestamp)
            return nil
        }
        let nod = abs(head.pitch - rest.pitch)
        let shake = abs(head.yaw - rest.yaw)
        if let movement {
            let lasted = timestamp - movement.from
            let size = movement.answer == .yes ? nod : shake
            let limit = movement.answer == .yes ? pitchThreshold : yawThreshold
            // Turning a corner or looking around is not an answer.
            guard lasted <= 1.6 else {
                startOver()
                return nil
            }
            if size < limit * 0.5 {
                guard lasted >= 0.12 else {
                    startOver()
                    return nil
                }
                answer = movement.answer
                return answer
            }
        } else if nod >= pitchThreshold || shake >= yawThreshold {
            if nod >= pitchThreshold && shake < yawThreshold * 0.75 {
                movement = (.yes, timestamp)
            } else if shake >= yawThreshold && nod < pitchThreshold * 0.75 {
                movement = (.no, timestamp)
            } else {
                startOver()
            }
        } else if let calm = average(since: timestamp - Self.settling) {
            // The head is slowly carried differently as the run goes on.
            self.rest = (rest.pitch + (calm.pitch - rest.pitch) * 0.05,
                         rest.yaw + (calm.yaw - rest.yaw) * 0.05)
        }
        return nil
    }

    private mutating func settle(at time: Double) {
        guard let from = settledFrom else {
            settledFrom = time
            return
        }
        guard time - from >= Self.settling, let calm = average(since: time - Self.settling),
              let now = average(since: time - Self.smoothing) else { return }
        // The running rhythm is even; a head that is on its way somewhere is not.
        guard abs(now.pitch - calm.pitch) < pitchThreshold * 0.35,
              abs(now.yaw - calm.yaw) < yawThreshold * 0.35 else { return }
        rest = calm
    }

    private mutating func startOver() {
        recent = []
        settledFrom = nil
        rest = nil
        movement = nil
    }

    private func average(since start: Double) -> (pitch: Double, yaw: Double)? {
        let part = recent.filter { $0.time >= start }
        guard part.count >= 3 else { return nil }
        let count = Double(part.count)
        return (part.reduce(0) { $0 + $1.pitch } / count, part.reduce(0) { $0 + $1.yaw } / count)
    }
}

extension ATHLTHMotionCalibration {
    /// Smoothing makes every movement look smaller, so the limits are lower
    /// than when standing still, but never as low as an ordinary step.
    func movingWindow() -> ATHLTHMovingHeadWindow {
        ATHLTHMovingHeadWindow(
            pitchThreshold: min(0.38, max(0.17, (nodPeak ?? 0.45) * 0.48)),
            yawThreshold: min(0.42, max(0.20, (shakePeak ?? 0.5) * 0.48))
        )
    }
}
