import AppIntents
import Foundation

/// Ask the coach by voice without touching the phone: hold an AirPod for
/// Siri, say the phrase, ask, and hear the answer. Siri listens and speaks,
/// so the workout goes on and the phone can stay locked.
struct ATHLTHAskCoachIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask your coach"
    static let description = IntentDescription(
        "Ask about training, technique or recovery and hear the answer."
    )
    /// Nothing personal is read: the answer never uses workouts or health data.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static let openAppWhenRun = false

    @Parameter(title: "Question", requestValueDialog: "What are you wondering?")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await ATHLTHSpokenQuestion.answer(to: question, norwegian: ATHLTHLocalization.isNorwegian)
        return .result(dialog: IntentDialog(stringLiteral: answer))
    }
}

/// The same answers as «Spør coachen» in a workout.
@MainActor
enum ATHLTHSpokenQuestion {
    /// Kept up to date by the app, because Siri can ask while it is closed.
    static let accessKey = "athlth.askCoach.allowed.v1"

    static func answer(to question: String, norwegian: Bool,
                       allowed: Bool = UserDefaults.standard.bool(forKey: ATHLTHSpokenQuestion.accessKey)) async -> String {
        // Advice about danger is for everyone, and never waits.
        if let warning = ATHLTHVoiceCoachSafety.warning(for: question, norwegian: norwegian) { return warning }
        guard allowed else {
            return norwegian
                ? "Åpne ATHLTH og logg inn først. Å spørre coachen er en del av ATHLTH pluss."
                : "Open ATHLTH and sign in first. Asking the coach is part of ATHLTH plus."
        }
        let words = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !words.isEmpty else {
            return norwegian ? "Jeg hørte ikke spørsmålet. Prøv igjen." : "I did not hear the question. Try again."
        }
        do {
            // Siri gives up after half a minute.
            return try await ATHLTHModelDeadline.run(timeout: .seconds(20)) {
                try await ATHLTHVoiceCoachTurn.reply(to: words, norwegian: norwegian)
            }
        } catch {
            return norwegian ? "Jeg fant ikke et svar akkurat nå. Prøv igjen."
                             : "I could not find an answer right now. Try again."
        }
    }
}
