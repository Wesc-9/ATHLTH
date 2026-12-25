import XCTest
@testable import ATHLTH

final class ATHLTHRecordFactTests: XCTestCase {
    func testLongestStrengthWorkoutSaysWhenWhatItBeatAndWhatItTakes() {
        ATHLTHLocalization.inLanguage(norwegian: true) {
            let facts = ATHLTHRecordFact.facts(
                date: "Satt 24. mai 2023", improvement: "26 min lengre enn forrige rekord",
                toBeat: "1 t 27 min", lowerIsBetter: false, target: "Neste mål: 1 t 30 min")
            XCTAssertEqual(facts.map(\.label), ["Satt", "Mot forrige rekord", "For ny rekord", "Neste mål"])
            XCTAssertEqual(facts.map(\.value), ["24. mai 2023", "26 min lengre", "Over 1 t 27 min", "1 t 30 min"])
        }
    }

    func testFiguresAreLargeAndUnitsSmall() {
        func figures(_ value: String) -> [String] {
            ATHLTHRecordInscription.parts(value).filter(\.isFigure).map(\.text)
        }
        XCTAssertEqual(ATHLTHRecordInscription.parts("1 t 27 min").map(\.text), ["1", "t", "27", "min"])
        XCTAssertEqual(figures("1 t 27 min"), ["1", "27"])
        XCTAssertEqual(figures("1h 27m"), ["1", "27"])
        XCTAssertEqual(figures("102,5 kg × 5"), ["102,5", "5"])
        XCTAssertEqual(figures("22:31"), ["22:31"])
        XCTAssertTrue(ATHLTHRecordInscription.parts("—").allSatisfy { !$0.isFigure })
    }

    func testFastestTimesMustGoUnderAndMissingFactsAreLeftOut() {
        ATHLTHLocalization.inLanguage(norwegian: true) {
            XCTAssertTrue(ProfileFeaturedRecordKind.fastest5K.lowerIsBetter)
            XCTAssertFalse(ProfileFeaturedRecordKind.longestStrengthWorkout.lowerIsBetter)
            XCTAssertFalse(ProfileFeaturedRecordKind.strengthBenchPress.lowerIsBetter)
            let facts = ATHLTHRecordFact.facts(
                date: nil, improvement: nil, toBeat: "22:31", lowerIsBetter: true, target: "Neste mål: under 22:00")
            XCTAssertEqual(facts.map(\.value), ["Under 22:31", "Under 22:00"])
            XCTAssertTrue(ATHLTHRecordFact.facts(
                date: nil, improvement: nil, toBeat: "—", lowerIsBetter: true, target: nil).isEmpty)
        }
    }
}
