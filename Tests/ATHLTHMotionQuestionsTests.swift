import XCTest
@testable import ATHLTH

final class ATHLTHMotionQuestionsTests: XCTestCase {
    private func roundTrip(_ question: ATHLTHCoachQuestion) throws -> ATHLTHCoachQuestion {
        try JSONDecoder().decode(ATHLTHCoachQuestion.self, from: JSONEncoder().encode(question))
    }

    func testEveryStandardQuestionSurvivesStorageAndFitsSomewhere() throws {
        let standard = ATHLTHMotionQuestions.standard
        XCTAssertEqual(Set(standard.map(\.id)).count, standard.count)
        for question in standard {
            XCTAssertEqual(try roundTrip(question), question)
            XCTAssertTrue(ATHLTHQuestionActivity.allCases.contains(where: question.fits), question.text)
        }
    }

    /// The four moments and six answers the released versions can read.
    private struct ReleasedQuestion: Decodable {
        enum Moment: String, Decodable { case workoutStart, restStart, restHalfway, restEnd }
        enum Action: String, Decodable { case nothing, startNext, addRest, readAllExercises, readNextExercise, say }
        struct Reaction: Decodable { var action: Action; var message: String? }
        var id: UUID
        var moment: Moment
        var text: String
        var yes: Reaction
        var no: Reaction
        var enabled: Bool
    }

    func testReleasedVersionsCanStillReadEveryQuestion() throws {
        for question in ATHLTHMotionQuestions.standard {
            var question = question
            question.enabled = true
            let old = try JSONDecoder().decode(ReleasedQuestion.self, from: JSONEncoder().encode(question))
            XCTAssertEqual(old.id, question.id)
            // A new question is turned off there instead of doing something else.
            if [.setDone, .distance, .time, .halfway].contains(question.moment) || question.yes.action == .startMusic {
                XCTAssertFalse(old.enabled)
            }
        }
    }

    func testAQuestionFromANewerVersionIsNeverAsked() throws {
        let json = """
        {"id":"7B1D3E0C-0000-4000-8000-000000000001","moment":"workoutStart","text":"Later?","yes":{"action":"nothing"},
         "no":{"action":"nothing"},"enabled":false,"current":{"moment":"atTheMoon","yes":"fly","no":"nothing","enabled":true}}
        """
        XCTAssertFalse(try JSONDecoder().decode(ATHLTHCoachQuestion.self, from: Data(json.utf8)).enabled)
    }

    func testAQuestionSavedByAReleasedVersionIsUnchanged() throws {
        let json = """
        {"id":"7B1D3E0C-0000-4000-8000-000000000002","moment":"restEnd","text":"Ready?",
         "yes":{"action":"startNext"},"no":{"action":"say","message":"Fine."},"enabled":true}
        """
        let question = try JSONDecoder().decode(ATHLTHCoachQuestion.self, from: Data(json.utf8))
        XCTAssertEqual(question.moment, .restEnd)
        XCTAssertEqual(question.yes.action, .startNext)
        XCTAssertEqual(question.no.message, "Fine.")
        XCTAssertTrue(question.enabled)
    }

    func testStrengthAndRunningGetTheirOwnQuestions() {
        let strength = ATHLTHMotionQuestions.active(for: .strength, workout: nil, everyWorkout: ATHLTHMotionQuestions.standard)
        XCTAssertEqual(strength.map(\.moment), [.workoutStart, .setDone, .restEnd])
        XCTAssertEqual(strength[1].yes.action, .completeSet)
        let running = ATHLTHMotionQuestions.active(for: .running, workout: nil, everyWorkout: ATHLTHMotionQuestions.standard)
        XCTAssertEqual(running.map(\.moment), [.workoutStart, .halfway])
        // Reading the exercises makes no sense on a run.
        let exercises = ATHLTHCoachQuestion(moment: .workoutStart, text: "?", yes: .init(action: .readAllExercises))
        XCTAssertTrue(exercises.fits(.strength))
        XCTAssertFalse(exercises.fits(.running))
    }

    func testTheSameQuestionIsNotAskedTwice() {
        let own = ATHLTHCoachQuestion(moment: .restEnd, text: "Go?", yes: .init(action: .startNext))
        let all = ATHLTHMotionQuestions.active(for: .strength, workout: [own], everyWorkout: ATHLTHMotionQuestions.standard)
        XCTAssertEqual(all.filter { $0.moment == .restEnd }.map(\.id), [own.id])
    }

    func testMusicIsOnlyOfferedWhenItChangesSomething() {
        let start = ATHLTHCoachQuestion(moment: .workoutStart, text: "?", yes: .init(action: .startMusic))
        XCTAssertTrue(start.isUseful(musicIsPlaying: false))
        XCTAssertFalse(start.isUseful(musicIsPlaying: true))
        let next = ATHLTHCoachQuestion(moment: .time, text: "?", yes: .init(action: .nextSong))
        XCTAssertFalse(next.isUseful(musicIsPlaying: false))
        XCTAssertTrue(next.isUseful(musicIsPlaying: true))
    }

    func testRunQuestionsAreAskedOnceEachTime() {
        var schedule = ATHLTHQuestionSchedule()
        let start = ATHLTHCoachQuestion(moment: .workoutStart, text: "start")
        let every2 = ATHLTHCoachQuestion(moment: .distance, text: "2 km", amount: 2, repeats: true)
        let once = ATHLTHCoachQuestion(moment: .time, text: "10 min", amount: 10)
        let half = ATHLTHCoachQuestion(moment: .halfway, text: "half")
        let all = [start, every2, once, half]
        func due(_ meters: Double, _ seconds: Double, _ share: Double) -> [String] {
            schedule.due(all, at: .init(distanceMeters: meters, elapsedSeconds: seconds, fraction: share)).map(\.text)
        }
        XCTAssertEqual(due(0, 2, 0), ["start"])
        XCTAssertEqual(due(1_900, 580, 0.3), [])
        XCTAssertEqual(due(2_010, 605, 0.34), ["2 km", "10 min"])
        XCTAssertEqual(due(2_020, 610, 0.35), [])
        XCTAssertEqual(due(4_050, 1_250, 0.7), ["2 km", "half"])
        XCTAssertEqual(due(4_060, 1_900, 0.7), [])
    }

    func testAWorkoutOpenedLateDoesNotAskAboutThePast() {
        var schedule = ATHLTHQuestionSchedule()
        let all = [ATHLTHCoachQuestion(moment: .workoutStart, text: "start"),
                   ATHLTHCoachQuestion(moment: .distance, text: "km", amount: 1, repeats: true),
                   ATHLTHCoachQuestion(moment: .halfway, text: "half")]
        XCTAssertTrue(schedule.due(all, at: .init(distanceMeters: 5_500, elapsedSeconds: 1_800, fraction: 0.6)).isEmpty)
        XCTAssertEqual(schedule.due(all, at: .init(distanceMeters: 6_010, elapsedSeconds: 1_960, fraction: 0.65))
            .map(\.text), ["km"])
    }

    func testTheSetGetsTimeToBeDone() {
        let eight = ATHLTHSetDonePolicy.firstQuestion(reps: 8, bothSides: false, tempoSeconds: nil, startedByAthlete: true)
        XCTAssertEqual(eight, 32, accuracy: 0.01)
        XCTAssertGreaterThan(ATHLTHSetDonePolicy.firstQuestion(reps: 8, bothSides: true, tempoSeconds: nil, startedByAthlete: true), eight)
        XCTAssertEqual(ATHLTHSetDonePolicy.firstQuestion(reps: 8, bothSides: false, tempoSeconds: nil, startedByAthlete: false), eight + 20, accuracy: 0.01)
        XCTAssertEqual(ATHLTHSetDonePolicy.firstQuestion(reps: 1, bothSides: false, tempoSeconds: nil, startedByAthlete: true), 15, accuracy: 0.01)
    }

    // MARK: Nodding while running

    private func answer(pitch: (Double) -> Double, yaw: (Double) -> Double) -> ATHLTHMotionAnswer? {
        var window = ATHLTHMotionCalibration(owner: "me", routeUID: "route", nodPeak: 0.45, shakePeak: 0.5).movingWindow()
        for tick in 0..<160 {
            let time = Double(tick) * 0.05
            // 170 steps a minute, with the head following every step.
            let step = 0.06 * sin(2 * .pi * 170 / 60 * time)
            let sway = 0.05 * sin(.pi * 170 / 60 * time)
            if let answer = window.ingest(timestamp: time, pitch: step + pitch(time), yaw: sway + yaw(time)) { return answer }
        }
        return nil
    }

    private func pulse(_ time: Double, from start: Double, lasting length: Double) -> Double {
        (start..<(start + length)).contains(time) ? sin(.pi * (time - start) / length) : 0
    }

    func testRunningAloneIsNeverAnAnswer() {
        XCTAssertNil(answer(pitch: { _ in 0 }, yaw: { _ in 0 }))
    }

    func testNodAndShakeAreRecognizedWhileRunning() {
        XCTAssertEqual(answer(pitch: { -0.5 * self.pulse($0, from: 2, lasting: 0.7) }, yaw: { _ in 0 }), .yes)
        XCTAssertEqual(answer(pitch: { _ in 0 }, yaw: { 0.5 * self.pulse($0, from: 2, lasting: 0.8) }), .no)
    }

    func testTurningACornerIsNotAnAnswer() {
        XCTAssertNil(answer(pitch: { _ in 0 }, yaw: { $0 < 2 ? 0 : min(1.5, ($0 - 2) * 0.9) }))
    }

    func testTheHalfwayPointFollowsThePlan() {
        func step(_ meters: Double?, _ seconds: Double?) -> WatchRunningWorkoutStep {
            WatchRunningWorkoutStep(id: UUID(), title: "", measure: meters != nil ? .distance : .time,
                                    distanceMeters: meters, durationSeconds: seconds, intensityText: nil)
        }
        let distance = WatchRunningWorkoutTransfer(title: "", steps: [step(1_000, nil), step(3_000, nil)])
        XCTAssertEqual(distance.finishedShare(distanceMeters: 2_000, elapsedSeconds: 1, stepIndex: 1) ?? 0, 0.5, accuracy: 0.001)
        let time = WatchRunningWorkoutTransfer(title: "", steps: [step(nil, 600), step(nil, 600)])
        XCTAssertEqual(time.finishedShare(distanceMeters: 0, elapsedSeconds: 900, stepIndex: 1) ?? 0, 0.75, accuracy: 0.001)
        XCTAssertNil(WatchRunningWorkoutTransfer(title: "", steps: [step(nil, nil)])
            .finishedShare(distanceMeters: 500, elapsedSeconds: 500, stepIndex: 0))
    }
}
