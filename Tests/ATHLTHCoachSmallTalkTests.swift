import XCTest
@testable import ATHLTH

final class ATHLTHCoachSmallTalkTests: XCTestCase {
    func testGreetingIsAnsweredWithAnOfferToHelp() throws {
        for greeting in ["Hei", "hei!", "Hallo", "God morgen", "Hei coach", "Hei på deg 👋"] {
            let reply = try XCTUnwrap(ATHLTHCoachSmallTalk.reply(to: greeting, appIsNorwegian: false), greeting)
            XCTAssertTrue(reply.text.hasPrefix("Hei! Er det noe jeg kan hjelpe deg med?"), greeting)
            XCTAssertEqual(reply.questions.count, 2)
        }
        let english = try XCTUnwrap(ATHLTHCoachSmallTalk.reply(to: "Hello!", appIsNorwegian: true))
        XCTAssertTrue(english.text.hasPrefix("Hi! Is there anything I can help you with?"))
    }

    func testSharedGreetingFollowsTheAppLanguage() throws {
        XCTAssertTrue(try XCTUnwrap(ATHLTHCoachSmallTalk.reply(to: "Hey", appIsNorwegian: true)).text.hasPrefix("Hei!"))
        XCTAssertTrue(try XCTUnwrap(ATHLTHCoachSmallTalk.reply(to: "Hey", appIsNorwegian: false)).text.hasPrefix("Hi!"))
    }

    func testThanksHowAreYouAndAbilities() {
        XCTAssertEqual(ATHLTHCoachSmallTalk.reply(to: "Tusen takk!", appIsNorwegian: true)?.text,
                       "Bare hyggelig! Er det noe mer jeg kan hjelpe deg med?")
        XCTAssertEqual(ATHLTHCoachSmallTalk.reply(to: "Hei, hvordan går det?", appIsNorwegian: true)?.text,
                       "Takk som spør! Jeg er klar til å hjelpe. Hva har du lyst til å gjøre i dag?")
        XCTAssertEqual(ATHLTHCoachSmallTalk.reply(to: "Hva kan du hjelpe meg med?", appIsNorwegian: true)?.questions.count, 2)
        XCTAssertNotNil(ATHLTHCoachSmallTalk.reply(to: "What's up?", appIsNorwegian: false))
    }

    func testRealQuestionsContinueToTheCoach() {
        for question in ["Hei, hva bør jeg trene i dag?", "Hvordan blir jeg sterkere?", "Hei jeg har vondt i kneet",
                         "Takk, men kan økten være kortere?", "Heisen", "Ja", "Nei", "30 minutter", "", "👋"] {
            XCTAssertNil(ATHLTHCoachSmallTalk.reply(to: question, appIsNorwegian: true), question)
        }
    }

    func testSuggestionsOpenTheRealWorkoutAndPlanBuilders() throws {
        for (greeting, norwegian) in [("Hei", true), ("Hello", false)] {
            let questions = try XCTUnwrap(ATHLTHCoachSmallTalk.reply(to: greeting, appIsNorwegian: norwegian)).questions
            XCTAssertTrue(ATHLTHCoachChatWorkoutIntake.isRequest(questions[0]))
            XCTAssertTrue(ATHLTHCoachChatPlanIntake.isCreationRequest(questions[1]))
        }
    }

    @MainActor func testGreetingHasNoExplainMoreButton() throws {
        let reply = try XCTUnwrap(ATHLTHCoachSmallTalk.reply(to: "Hei", appIsNorwegian: true))
        let answer = RecoveryCoachMessage(role: .assistant, text: reply.text, followUpQuestions: reply.questions)
        XCTAssertEqual(ATHLTHCoachFollowUpAction.suggestions(for: answer, question: "Hei", previousIntake: nil),
                       reply.questions.map { .question($0) })
        let thanks = RecoveryCoachMessage(role: .assistant, text: "Bare hyggelig!")
        XCTAssertTrue(ATHLTHCoachFollowUpAction.suggestions(for: thanks, question: "Takk", previousIntake: nil).isEmpty)
    }

    func testAnswerWithOnlyAQuestionIsRejected() {
        XCTAssertTrue(ATHLTHCoachAnswerQuality.isOnlyQuestions(
            "Hei. Hvordan kan du strukturere treningen din for å oppnå mål, basert på generell forskning?"))
        XCTAssertTrue(ATHLTHCoachAnswerQuality.isOnlyQuestions("What is your goal? How often do you train?"))
        XCTAssertFalse(ATHLTHCoachAnswerQuality.isOnlyQuestions("Tren styrke to ganger i uken. Vil du ha en plan?"))
        XCTAssertFalse(ATHLTHCoachAnswerQuality.isOnlyQuestions("Hvile er viktig."))
    }

    func testOnlyAGeneralAnswerIsReadAgain() throws {
        let question = RecoveryCoachMessage(role: .user, text: "Hvordan blir jeg sterkere?")
        let general = RecoveryCoachMessage(role: .assistant, text: "Tren styrke jevnlig.", isGeneralAnswer: true)
        let personal = RecoveryCoachMessage(role: .assistant, text: "Du sov 6 timer.")
        XCTAssertEqual(RecoveryCoachMessage.answerToContinue(in: [question, general]), "Tren styrke jevnlig.")
        XCTAssertNil(RecoveryCoachMessage.answerToContinue(in: [question, personal]), "Personal data is never sent on")
        XCTAssertNil(RecoveryCoachMessage.answerToContinue(in: [general, personal]))
        XCTAssertNil(RecoveryCoachMessage.answerToContinue(in: []))
        let decoded = try JSONDecoder().decode(RecoveryCoachMessage.self, from: JSONEncoder().encode(general))
        XCTAssertEqual(decoded.isGeneralAnswer, true)
    }
}
