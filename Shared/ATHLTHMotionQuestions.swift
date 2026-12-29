import Foundation

/// The questions an athlete has chosen for every workout, in ATHLTH Motion.
/// A workout can add its own in Audio Coach.
enum ATHLTHMotionQuestions {
    static let storageKey = "settings.motionQuestions.v1"
    static let maximum = 24

    private static func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private static func fixed(_ number: Int) -> UUID {
        UUID(uuid: (0xA7, 0x41, 0x4D, 0x51, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, UInt8(clamping: number)))
    }

    /// Ready-made questions. Each is an ordinary question that can be edited.
    /// The ones that do something useful without setup are on from the start.
    static var standard: [ATHLTHCoachQuestion] {
        [
            .init(id: fixed(1), moment: .workoutStart,
                  text: tr("Shall I start the music?", "Skal jeg starte musikken?"),
                  yes: .init(action: .startMusic)),
            .init(id: fixed(2), moment: .workoutStart,
                  text: tr("Do you want to hear all your exercises?", "Vil du høre alle øvelsene du skal trene?"),
                  yes: .init(action: .readAllExercises), enabled: false),
            .init(id: fixed(3), moment: .setDone,
                  text: tr("Is the set done?", "Er settet ferdig?"),
                  yes: .init(action: .completeSet)),
            .init(id: fixed(4), moment: .restStart,
                  text: tr("Did you manage all {reps}?", "Klarte du alle {reps}?"),
                  yes: .init(action: .say, message: tr("Great.", "Bra.")),
                  no: .init(action: .say, message: tr("Correct the number before the next set.",
                                                      "Rett antallet før neste sett.")),
                  enabled: false),
            .init(id: fixed(5), moment: .restStart,
                  text: tr("Was that heavy?", "Var det tungt?"),
                  yes: .init(action: .addRest), enabled: false),
            .init(id: fixed(6), moment: .restHalfway,
                  text: tr("Are you ready?", "Er du klar?"),
                  yes: .init(action: .startNext), enabled: false),
            .init(id: fixed(7), moment: .restEnd,
                  text: tr("Ready to start the next set?", "Klar til å starte neste sett?"),
                  yes: .init(action: .startNext)),
            .init(id: fixed(8), moment: .halfway,
                  text: tr("You are halfway. Do you want to hear how it is going?",
                           "Du er halvveis. Vil du høre hvordan det går?"),
                  yes: .init(action: .readStatus)),
            .init(id: fixed(9), moment: .distance,
                  text: tr("Do you want to hear how it is going?", "Vil du høre hvordan det går?"),
                  yes: .init(action: .readStatus), enabled: false, amount: 2, repeats: true),
            .init(id: fixed(10), moment: .time,
                  text: tr("Do you want another song?", "Vil du ha en annen sang?"),
                  yes: .init(action: .nextSong), enabled: false, amount: 15, repeats: true),
            .init(id: fixed(11), moment: .time,
                  text: tr("Have you had something to drink?", "Har du drukket noe?"),
                  yes: .init(action: .say, message: tr("Good.", "Bra.")),
                  no: .init(action: .say, message: tr("Take a sip now.", "Ta en slurk nå.")),
                  enabled: false, amount: 30, repeats: true)
        ]
    }

    /// Suggestions that are not in the list yet, for the add menu.
    static func suggestions(for activity: ATHLTHQuestionActivity,
                            besides existing: [ATHLTHCoachQuestion]) -> [ATHLTHCoachQuestion] {
        standard.filter { suggestion in
            suggestion.fits(activity) &&
                !existing.contains { $0.id == suggestion.id || $0.text == suggestion.text }
        }
    }

    static func decode(_ data: Data?) -> [ATHLTHCoachQuestion]? {
        data.flatMap { try? JSONDecoder().decode([ATHLTHCoachQuestion].self, from: $0) }
    }

    /// Everything to ask in one workout. The workout's own question wins when
    /// two would ask for the same thing at the same moment.
    static func active(for activity: ATHLTHQuestionActivity, workout: [ATHLTHCoachQuestion]?,
                       everyWorkout: [ATHLTHCoachQuestion]) -> [ATHLTHCoachQuestion] {
        var result = (workout ?? []).filter { $0.enabled && $0.fits(activity) }
        for question in everyWorkout where question.enabled && question.fits(activity) {
            let covered = result.contains {
                $0.moment == question.moment &&
                    (($0.yes.action == question.yes.action && $0.yes.action != .nothing && $0.yes.action != .say) ||
                     $0.text == question.text)
            }
            if !covered { result.append(question) }
        }
        return result
    }
}

/// When it is fair to ask whether a set is done.
enum ATHLTHSetDonePolicy {
    static let asksAgainAfter: TimeInterval = 15
    static let attempts = 5

    /// A little more than an ordinary set takes. A set that was never started
    /// by a tap has no start time, so it gets extra time to walk over and lift.
    static func firstQuestion(reps: Int, bothSides: Bool, tempoSeconds: Double?, startedByAthlete: Bool) -> TimeInterval {
        let perRep = min(max(tempoSeconds ?? 3.5, 2), 10)
        let lifting = Double(min(max(reps, 1), 60)) * perRep * (bothSides ? 2 : 1) + 4
        return min(max(lifting, 15), 120) + (startedByAthlete ? 0 : 20)
    }
}

/// Decides when the questions of a run or walk are due. What has already
/// passed when it begins is never asked afterwards.
struct ATHLTHQuestionSchedule {
    struct Progress: Equatable {
        var distanceMeters: Double
        var elapsedSeconds: Double
        /// Share of the planned route or workout, when there is one.
        var fraction: Double?
    }

    private var asked: [UUID: Int] = [:]
    private var begun = false

    mutating func due(_ questions: [ATHLTHCoachQuestion], at progress: Progress) -> [ATHLTHCoachQuestion] {
        var result: [ATHLTHCoachQuestion] = []
        for question in questions {
            let count = Self.count(question, at: progress)
            guard let last = asked[question.id] else {
                let isStart = question.moment == .workoutStart
                asked[question.id] = count
                if isStart && !begun && count > 0 { result.append(question) }
                continue
            }
            if count > last {
                asked[question.id] = count
                if question.moment != .workoutStart { result.append(question) }
            }
        }
        begun = true
        return result
    }

    /// How many times the question should have been asked by now.
    private static func count(_ question: ATHLTHCoachQuestion, at progress: Progress) -> Int {
        func passed(_ value: Double, every size: Double) -> Int {
            guard value.isFinite, value >= 0, size > 0 else { return 0 }
            let times = Int(min(value / size, 10_000))
            return question.repeats == true ? times : min(times, 1)
        }
        switch question.moment {
        case .workoutStart:
            return progress.elapsedSeconds < 60 ? 1 : 0
        case .distance:
            return passed(progress.distanceMeters, every: question.resolvedAmount * 1_000)
        case .time:
            return passed(progress.elapsedSeconds, every: question.resolvedAmount * 60)
        case .halfway:
            return (progress.fraction ?? 0) >= 0.5 ? 1 : 0
        case .setDone, .restStart, .restHalfway, .restEnd:
            return 0
        }
    }
}

extension WatchRunningWorkoutTransfer {
    /// How much of the planned workout is done, from its lengths when all
    /// parts have the same kind, otherwise from the parts themselves.
    func finishedShare(distanceMeters: Double, elapsedSeconds: Double, stepIndex: Int) -> Double? {
        guard steps.count > 0 else { return nil }
        let lengths = steps.compactMap(\.distanceMeters).filter { $0 > 0 }
        if lengths.count == steps.count { return distanceMeters / lengths.reduce(0, +) }
        let times = steps.compactMap(\.durationSeconds).filter { $0 > 0 }
        if times.count == steps.count { return elapsedSeconds / times.reduce(0, +) }
        return steps.count > 2 ? Double(max(stepIndex, 0)) / Double(steps.count) : nil
    }
}
