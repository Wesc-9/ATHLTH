import Foundation

enum ATHLTHQuestionActivity: String, CaseIterable, Identifiable {
    /// Running and walking share the same questions.
    case strength, running
    var id: String { rawValue }
}

/// A yes/no question the Audio Coach asks during a workout. Answered with a
/// nod or a head shake (ATHLTH Motion). No answer changes nothing.
struct ATHLTHCoachQuestion: Hashable, Identifiable {
    enum Moment: String, Codable, CaseIterable, Identifiable {
        case workoutStart, restStart, restHalfway, restEnd
        case setDone, distance, time, halfway
        var id: String { rawValue }
        var title: String {
            switch self {
            case .workoutStart: return tr("When the workout starts", "Når økten starter")
            case .setDone: return tr("When the set should be done", "Når settet bør være ferdig")
            case .restStart: return tr("When a rest starts", "Når pausen starter")
            case .restHalfway: return tr("Halfway through the rest", "Halvveis i pausen")
            case .restEnd: return tr("When the rest is over", "Når pausen er over")
            case .distance: return tr("After a distance", "Etter en distanse")
            case .time: return tr("After a time", "Etter en tid")
            case .halfway: return tr("Halfway through the workout", "Halvveis i økten")
            }
        }

        var activities: Set<ATHLTHQuestionActivity> {
            switch self {
            case .workoutStart: return [.strength, .running]
            case .setDone, .restStart, .restHalfway, .restEnd: return [.strength]
            case .distance, .time, .halfway: return [.running]
            }
        }

        /// In the order they happen in a workout.
        static func choices(for activity: ATHLTHQuestionActivity) -> [Moment] {
            let order: [Moment] = [.workoutStart, .setDone, .restStart, .restHalfway, .restEnd,
                                   .distance, .time, .halfway]
            return order.filter { $0.activities.contains(activity) }
        }

        fileprivate var isKnownToOlderVersions: Bool {
            [.workoutStart, .restStart, .restHalfway, .restEnd].contains(self)
        }
    }

    enum Action: String, Codable, CaseIterable, Identifiable {
        case nothing, startNext, addRest, readAllExercises, readNextExercise, say
        case completeSet, readStatus, startMusic, stopMusic, nextSong, quiet
        var id: String { rawValue }
        var title: String {
            switch self {
            case .nothing: return tr("Nothing", "Ingenting")
            case .completeSet: return tr("Log the set", "Registrer settet")
            case .startNext: return tr("Start the next set", "Start neste sett")
            case .addRest: return tr("30 seconds more rest", "30 sekunder mer pause")
            case .readAllExercises: return tr("Read all exercises", "Les opp alle øvelsene")
            case .readNextExercise: return tr("Read the next exercise", "Les opp neste øvelse")
            case .readStatus: return tr("Tell me how it is going", "Fortell hvordan det går")
            case .startMusic: return tr("Start the music", "Start musikken")
            case .stopMusic: return tr("Stop the music", "Stopp musikken")
            case .nextSong: return tr("Next song", "Neste sang")
            case .quiet: return tr("Be quiet for the rest of the workout", "Vær stille resten av økten")
            case .say: return tr("Say my own sentence", "Si en egen setning")
            }
        }

        var activities: Set<ATHLTHQuestionActivity> {
            switch self {
            case .completeSet, .startNext, .addRest, .readAllExercises, .readNextExercise: return [.strength]
            case .nothing, .say, .readStatus, .startMusic, .stopMusic, .nextSong, .quiet: return [.strength, .running]
            }
        }

        static func choices(for activity: ATHLTHQuestionActivity) -> [Action] {
            let order: [Action] = [.nothing, .completeSet, .startNext, .addRest, .readNextExercise,
                                   .readAllExercises, .readStatus, .startMusic, .stopMusic, .nextSong, .quiet, .say]
            return order.filter { $0.activities.contains(activity) }
        }

        fileprivate var isKnownToOlderVersions: Bool {
            [.nothing, .startNext, .addRest, .readAllExercises, .readNextExercise, .say].contains(self)
        }
    }

    struct Reaction: Codable, Hashable {
        var action: Action = .nothing
        var message: String? = nil
    }

    var id = UUID()
    var moment: Moment
    /// "{reps}" is replaced by the reps of the set just done.
    var text: String
    var yes = Reaction()
    var no = Reaction()
    var enabled = true
    /// Kilometres or minutes, for the moments that need a number.
    var amount: Double? = nil
    /// Ask again every time the amount has passed.
    var repeats: Bool? = nil

    private static func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    func spokenText(reps: Int?) -> String {
        guard let reps, reps > 0 else {
            return text.replacingOccurrences(of: " {reps}", with: " " + Self.tr("of them", "alle"))
                .replacingOccurrences(of: "{reps}", with: "")
        }
        return text.replacingOccurrences(of: "{reps}", with: String(reps))
    }

    /// A question belongs to an activity when both its moment and what it
    /// does exist there.
    func fits(_ activity: ATHLTHQuestionActivity) -> Bool {
        moment.activities.contains(activity) &&
            yes.action.activities.contains(activity) && no.action.activities.contains(activity)
    }

    var isAboutMusic: Bool {
        let music: Set<Action> = [.startMusic, .stopMusic, .nextSong]
        return music.contains(yes.action) || music.contains(no.action)
    }

    /// No point in offering to start music that already plays, or to skip a
    /// song when nothing does. Unknown means ask.
    func isUseful(musicIsPlaying: Bool?) -> Bool {
        guard let musicIsPlaying else { return true }
        let actions = [yes.action, no.action]
        if actions.contains(.startMusic) { return !musicIsPlaying }
        if actions.contains(.stopMusic) || actions.contains(.nextSong) { return musicIsPlaying }
        return true
    }

    /// «Hver 2. km» / «Etter 20 minutter».
    var whenText: String {
        let number = resolvedAmount.formatted(.number.precision(.fractionLength(0...1)))
        switch moment {
        case .distance:
            return repeats == true ? Self.tr("Every \(number) km", "Hver \(number). km".replacingOccurrences(of: "Hver 1. km", with: "Hver km"))
                                   : Self.tr("After \(number) km", "Etter \(number) km")
        case .time:
            return repeats == true ? Self.tr("Every \(number) min", "Hvert \(number). minutt")
                                   : Self.tr("After \(number) min", "Etter \(number) minutter")
        default:
            return moment.title
        }
    }

    var resolvedAmount: Double {
        let standard = moment == .time ? 15.0 : 1.0
        guard let amount, amount.isFinite, amount > 0 else { return standard }
        return min(amount, moment == .time ? 600 : 100)
    }
}

// MARK: - Storage

extension ATHLTHCoachQuestion: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, moment, text, yes, no, enabled, amount, repeats, current
    }

    /// The question as this version knows it. Older versions of the app read
    /// the ordinary fields, where the same question is turned off, instead of
    /// failing to read the whole workout.
    private struct Current: Codable {
        var moment: String
        var yes: String
        var no: String
        var enabled: Bool
    }

    private struct StoredReaction: Codable {
        var action: String?
        var message: String?
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let current = try values.decodeIfPresent(Current.self, forKey: .current)
        let storedYes = try values.decodeIfPresent(StoredReaction.self, forKey: .yes)
        let storedNo = try values.decodeIfPresent(StoredReaction.self, forKey: .no)
        let momentName = try current?.moment ?? values.decode(String.self, forKey: .moment)
        let yesName = current?.yes ?? storedYes?.action ?? Action.nothing.rawValue
        let noName = current?.no ?? storedNo?.action ?? Action.nothing.rawValue
        let moment = Moment(rawValue: momentName)
        let yes = Action(rawValue: yesName)
        let no = Action(rawValue: noName)
        // Something from a newer version is kept, but never asked.
        let understood = moment != nil && yes != nil && no != nil
        let enabled = try current?.enabled ?? values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.init(
            id: try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            moment: moment ?? .workoutStart,
            text: try values.decode(String.self, forKey: .text),
            yes: Reaction(action: yes ?? .nothing, message: storedYes?.message),
            no: Reaction(action: no ?? .nothing, message: storedNo?.message),
            enabled: understood && enabled,
            amount: try values.decodeIfPresent(Double.self, forKey: .amount),
            repeats: try values.decodeIfPresent(Bool.self, forKey: .repeats)
        )
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        let older = moment.isKnownToOlderVersions && yes.action.isKnownToOlderVersions
            && no.action.isKnownToOlderVersions
        func readable(_ reaction: Reaction) -> Reaction {
            Reaction(action: reaction.action.isKnownToOlderVersions ? reaction.action : .nothing,
                     message: reaction.message)
        }
        try values.encode(id, forKey: .id)
        try values.encode(moment.isKnownToOlderVersions ? moment : .workoutStart, forKey: .moment)
        try values.encode(text, forKey: .text)
        try values.encode(readable(yes), forKey: .yes)
        try values.encode(readable(no), forKey: .no)
        try values.encode(older && enabled, forKey: .enabled)
        try values.encodeIfPresent(amount, forKey: .amount)
        try values.encodeIfPresent(repeats, forKey: .repeats)
        if !older {
            try values.encode(Current(moment: moment.rawValue, yes: yes.action.rawValue,
                                      no: no.action.rawValue, enabled: enabled), forKey: .current)
        }
    }
}
