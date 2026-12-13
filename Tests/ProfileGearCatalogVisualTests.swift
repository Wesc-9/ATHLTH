import Foundation
import XCTest
@testable import ATHLTH

final class ProfileGearCatalogVisualTests: XCTestCase {
    func testHeadphoneShapeDependsOnModel() {
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .headphones, brand: "Apple", model: "AirPods Max"
            ), .overEar
        )
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .headphones, brand: "Samsung", model: "Galaxy Buds3 Pro"
            ), .inEar
        )
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .headphones, brand: "Shokz", model: "OpenRun Pro 2"
            ), .openEar
        )
    }

    func testCoreCategoriesAlwaysGetLightweightArtwork() {
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .watch, brand: "Garmin", model: "Forerunner"
            ), .watch
        )
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .shoes, brand: "Nike", model: "Pegasus"
            ), .runningShoe
        )
    }

    func testExclusiveGearReplacesOnlyItsOwnCategory() {
        let owner = UUID()
        func item(_ name: String, _ category: ProfileGearCategory, featured: Bool = false) -> ProfileGearItem {
            ProfileGearItem(id: UUID(), userID: owner, category: category, name: name,
                imageURL: nil, isFeatured: featured, createdAt: nil, updatedAt: nil)
        }
        let airpods = item("AirPods", .headphones, featured: true)
        let sony = item("Sony", .headphones)
        let watch = item("Apple Watch", .watch)
        let otherWatch = item("Garmin", .watch)
        let shoes = item("Shoes", .shoes)
        let otherShoes = item("Other shoes", .shoes)
        let belt = item("Belt", .other)
        let bottle = item("Bottle", .other)
        let all = [airpods, sony, watch, otherWatch, shoes, otherShoes, belt, bottle]
        let original: Set<UUID> = [airpods.id, watch.id, shoes.id, belt.id, bottle.id]
        let replaced = ATHLTHWorkoutGearSelectionPolicy.selecting(sony, in: original, items: all)
        XCTAssertEqual(replaced, Set([sony.id, watch.id, shoes.id, belt.id, bottle.id]))
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.selecting(otherWatch, in: replaced, items: all),
            Set([sony.id, otherWatch.id, shoes.id, belt.id, bottle.id]))
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.selecting(otherShoes, in: replaced, items: all),
            Set([sony.id, watch.id, otherShoes.id, belt.id, bottle.id]))
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.clearing(.headphones, in: replaced, items: all),
            Set([watch.id, shoes.id, belt.id, bottle.id]))
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.normalized(original.union([sony.id]), items: all), original)
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.normalized(original, items: []), original)
    }

}
