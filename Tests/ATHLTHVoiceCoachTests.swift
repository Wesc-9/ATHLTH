import XCTest
@testable import ATHLTH

final class ATHLTHVoiceCoachTests: XCTestCase {
    func testWarningSignsGetAFixedAnswerInBothLanguages() {
        for question in ["Jeg har brystsmerter", "Jeg får ikke puste", "Jeg holder på å besvime"] {
            let answer = ATHLTHVoiceCoachSafety.warning(for: question, norwegian: true)
            XCTAssertEqual(answer?.contains("113"), true, question)
        }
        for question in ["I have chest pain", "I can\u{2019}t breathe", "I might pass out"] {
            let answer = ATHLTHVoiceCoachSafety.warning(for: question, norwegian: false)
            XCTAssertEqual(answer?.contains("emergency number"), true, question)
        }
    }

    func testOrdinaryQuestionsGoToTheCoach() {
        for question in ["Hvor lenge bør jeg hvile mellom settene?", "Hvordan holder jeg jevn fart?",
                         "How long should I rest?"] {
            XCTAssertNil(ATHLTHVoiceCoachSafety.warning(for: question, norwegian: true), question)
        }
    }

    @MainActor
    func testSiriGivesWarningsToEveryoneAndAnswersOnlyWithAccess() async {
        let danger = await ATHLTHSpokenQuestion.answer(to: "Jeg har brystsmerter", norwegian: true, allowed: false)
        XCTAssertTrue(danger.contains("113"))
        let locked = await ATHLTHSpokenQuestion.answer(to: "Hvor lenge bør jeg hvile?", norwegian: true, allowed: false)
        XCTAssertTrue(locked.contains("logg inn"))
        let empty = await ATHLTHSpokenQuestion.answer(to: "  ", norwegian: false, allowed: true)
        XCTAssertTrue(empty.contains("did not hear"))
    }

    func testTheAppOffersNoMoreShortcutsThanAppleAllows() {
        XCTAssertLessThanOrEqual(ATHLTHAppShortcuts.appShortcuts.count, 10)
    }

    @MainActor
    func testChosenCoachLanguageDecidesTheSpokenLanguage() {
        XCTAssertTrue(ATHLTHVoiceCoachTurn.isNorwegian(.norwegian))
        XCTAssertFalse(ATHLTHVoiceCoachTurn.isNorwegian(.english))
        XCTAssertEqual(ATHLTHVoiceTranscriber.locale(norwegian: true).identifier(.bcp47), "nb-NO")
    }
}
