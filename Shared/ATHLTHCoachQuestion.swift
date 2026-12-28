import Foundation

/// A yes/no question the Audio Coach asks during a workout. Answered with a
/// nod or a head shake (ATHLTH Motion). No answer changes nothing.
struct ATHLTHCoachQuestion: Codable, Hashable, Identifiable {
    enum Moment: String, Codable, CaseIterable, Identifiable {
        case workoutStart, restStart, restHalfway, restEnd
        var id: String { rawValue }
        var title: String {
            switch self {
            case .workoutStart: return tr("When the workout starts", "Når økten starter")
            case .restStart: return tr("When a rest starts", "Når pausen starter")
            case .restHalfway: return tr("Halfway through the rest", "Halvveis i pausen")
            case .restEnd: return tr("When the rest is over", "Når pausen er over")
            }
        }
    }

    enum Action: String, Codable, CaseIterable, Identifiable {
        case nothing, startNext, addRest, readAllExercises, readNextExercise, say
        var id: String { rawValue }
        var title: String {
            switch self {
            case .nothing: return tr("Nothing", "Ingenting")
            case .startNext: return tr("Start the next set", "Start neste sett")
            case .addRest: return tr("30 seconds more rest", "30 sekunder mer pause")
            case .readAllExercises: return tr("Read all exercises", "Les opp alle øvelsene")
            case .readNextExercise: return tr("Read the next exercise", "Les opp neste øvelse")
            case .say: return tr("Say my own sentence", "Si en egen setning")
            }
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

    /// Ready-made questions. Each is an ordinary question the athlete can edit.
    static var suggestions: [ATHLTHCoachQuestion] {
        [
            .init(moment: .workoutStart,
                  text: tr("Do you want to hear all your exercises?", "Vil du høre alle øvelsene du skal trene?"),
                  yes: .init(action: .readAllExercises)),
            .init(moment: .restStart,
                  text: tr("Did you manage all {reps}?", "Klarte du alle {reps}?"),
                  yes: .init(action: .say, message: tr("Great, saved.", "Bra, registrert.")),
                  no: .init(action: .say, message: tr("Correct the number before the next set.",
                                                      "Rett antallet før neste sett."))),
            .init(moment: .restStart,
                  text: tr("Was that heavy?", "Var det tungt?"),
                  yes: .init(action: .addRest)),
            .init(moment: .restHalfway,
                  text: tr("Are you ready?", "Er du klar?"),
                  yes: .init(action: .startNext)),
            .init(moment: .restEnd,
                  text: tr("Ready to start the next set?", "Klar til å starte neste sett?"),
                  yes: .init(action: .startNext))
        ]
    }
}
