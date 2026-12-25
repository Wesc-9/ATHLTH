import XCTest
@testable import ATHLTH

final class OfficialWeeklyCoverRecipeTests: XCTestCase {
    func testStoredFormIsReadBackUnchanged() {
        for kind: OfficialRunningChallengeKind in [.distance, .sessions, .minutes, .streak] {
            let recipe = OfficialWeeklyCoverRecipe.standard(for: kind)
            XCTAssertEqual(OfficialWeeklyCoverRecipe(asset: recipe.asset), recipe)
        }
        XCTAssertNil(OfficialWeeklyCoverRecipe(asset: "TrainHero"))
    }

    func testSuggestionIsUsedOnlyWhereTheAppCanDrawIt() {
        let standard = OfficialWeeklyCoverRecipe.standard(for: .distance)
        let recipe = standard.applying(OfficialWeeklyCoverChoice(
            palette: " Ocean ", scene: "volcano", light: "golden hour", motif: "waves", energy: nil, variant: 9))
        XCTAssertEqual(recipe.palette, "ocean")
        XCTAssertEqual(recipe.scene, standard.scene)
        XCTAssertEqual(recipe.light, "golden_hour")
        XCTAssertEqual(recipe.motif, "waves")
        XCTAssertEqual(recipe.energy, standard.energy)
        XCTAssertEqual(recipe.variant, standard.variant)
    }
}
