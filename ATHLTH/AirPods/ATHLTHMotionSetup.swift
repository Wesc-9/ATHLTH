import Foundation
import Observation

/// What the setup screen shows. One guide at a time writes to it.
@MainActor
@Observable
final class ATHLTHMotionSetup {
    enum Kind: Equatable { case full, question }
    enum Step: Equatable { case ready, hello, nod, shake, question, done, stopped(Problem) }
    /// What the athlete should do right now.
    enum Moment: Equatable { case listen, holdStill, move }
    enum Problem: Error, Equatable {
        case noAirPods, noPermission, noSensor, noSound, noMovement, interrupted
    }

    struct Request {
        var kind: Kind
        var owner: UUID
        var routeUID: String
        var saved: ATHLTHMotionCalibration?
        var voice: ATHLTHMotionSetupVoice.Choice
    }

    var step = Step.ready
    var moment = Moment.listen
    var counted = 0
    /// How far the head is turned from rest, in radians.
    var pitch = 0.0
    var yaw = 0.0
    var answer: ATHLTHMotionAnswer?

    var isRunning: Bool {
        switch step {
        case .hello, .nod, .shake, .question: return true
        case .ready, .done, .stopped: return false
        }
    }

    func stop(_ problem: Problem) {
        guard isRunning else { return }
        step = .stopped(problem)
    }

    /// `check` tells why the setup can no longer go on, or nil when it can.
    func run(_ request: Request,
             check: @escaping @MainActor () -> Problem?,
             save: @escaping @MainActor (ATHLTHMotionCalibration) -> Void) async {
        answer = nil
        counted = 0
        pitch = 0
        yaw = 0
        moment = .listen
        step = request.kind == .full ? .hello : .question
        let guide = ATHLTHMotionSetupGuide(screen: self, request: request, check: check, save: save)
        do {
            try await guide.lead()
            guide.finish()
            step = .done
        } catch {
            guide.finish()
            // A cancelled task means the athlete closed or restarted it.
            guard !Task.isCancelled, let problem = error as? Problem else { return }
            stop(problem)
        }
    }
}
