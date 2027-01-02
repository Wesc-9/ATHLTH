import AVFoundation
import Foundation
import UIKit

/// Asks the questions of a run or walk through the voice that already speaks
/// in it. One question at a time, and never on top of another message.
@MainActor
final class ATHLTHRunQuestionRunner {
    struct Host {
        /// Nothing is being said, and no countdown is near.
        let isQuiet: @MainActor () -> Bool
        /// The workout is running and the coach may speak.
        let mayAsk: @MainActor () -> Bool
        let say: @MainActor (_ english: String, _ norwegian: String) -> Void
        let readStatus: @MainActor () -> Void
        let beQuiet: @MainActor () -> Void
    }

    private var workoutID: String?
    private var questions: [ATHLTHCoachQuestion] = []
    private var schedule = ATHLTHQuestionSchedule()
    private var waiting: [ATHLTHCoachQuestion] = []
    private var task: Task<Void, Never>?
    /// Tells a finished round from the one that has replaced it.
    private var round = UUID()

    /// Called whenever the workout has moved on a little.
    func update(workoutID: String, owner: UUID, workoutQuestions: [ATHLTHCoachQuestion]?,
                progress: ATHLTHQuestionSchedule.Progress, host: Host) {
        guard ATHLTHCoachQuestionListener.isEnabled(owner: owner),
              ATHLTHMotionWorkoutDefault.asks(owner: owner) else { return stop() }
        if self.workoutID != workoutID {
            stop()
            self.workoutID = workoutID
            questions = ATHLTHMotionQuestions.active(
                for: .running, workout: workoutQuestions,
                everyWorkout: ATHLTHCoachQuestionListener.everyWorkoutQuestions)
        }
        guard !questions.isEmpty else { return }
        waiting.append(contentsOf: schedule.due(questions, at: progress))
        guard task == nil, !waiting.isEmpty else { return }
        let current = UUID()
        round = current
        task = Task { @MainActor [weak self] in
            await self?.askWaiting(owner: owner, host: host)
            guard let self, self.round == current else { return }
            self.task = nil
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        round = UUID()
        workoutID = nil
        questions = []
        waiting = []
        schedule = ATHLTHQuestionSchedule()
    }

    private func askWaiting(owner: UUID, host: Host) async {
        while !Task.isCancelled, !waiting.isEmpty {
            let question = waiting.removeFirst()
            await ask(question, owner: owner, host: host)
        }
    }

    private func ask(_ question: ATHLTHCoachQuestion, owner: UUID, host: Host) async {
        guard await ATHLTHMotionMusic.canAsk(question), await waitForQuiet(host, atMost: 30),
              let calibration = ATHLTHCoachQuestionListener.calibration(owner: owner) else { return }
        let text = question.spokenText(reps: nil)
        host.say(text, text)
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        guard await waitForQuiet(host, atMost: 15),
              let answer = await ATHLTHCoachQuestionListener.listenWhileMoving(
                  window: calibration.movingWindow(), valid: { host.mayAsk() && host.isQuiet() })
        else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        await react(answer == .yes ? question.yes : question.no, host: host)
    }

    private func react(_ reaction: ATHLTHCoachQuestion.Reaction, host: Host) async {
        switch reaction.action {
        case .say:
            if let message = reaction.message, !message.isEmpty { host.say(message, message) }
        case .readStatus:
            host.readStatus()
        case .startMusic, .stopMusic, .nextSong:
            ATHLTHMotionMusic.perform(reaction.action)
        case .quiet:
            host.say("Okay, I will be quiet.", "Greit, da er jeg stille.")
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            _ = await waitForQuiet(host, atMost: 10)
            host.beQuiet()
        case .nothing, .completeSet, .startNext, .addRest, .readAllExercises, .readNextExercise:
            // A short word, so the athlete knows the answer was heard.
            host.say("Okay.", "Greit.")
        }
    }

    private func waitForQuiet(_ host: Host, atMost seconds: Int) async -> Bool {
        for _ in 0..<(seconds * 5) {
            guard !Task.isCancelled, host.mayAsk() else { return false }
            if host.isQuiet() { return true }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
        }
        return false
    }
}
