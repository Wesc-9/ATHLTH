import XCTest
@testable import ATHLTH

final class ATHLTHProfileGearPlacesTests: XCTestCase {
    private func item(_ category: ProfileGearCategory, featured: Bool = true) -> ProfileGearItem {
        .init(id: UUID(), userID: UUID(), category: category, name: category.rawValue, imageURL: nil,
              isFeatured: featured, createdAt: nil, updatedAt: nil)
    }

    func testTilesKeepTheirPlaceWhateverWasAddedLast() {
        let ordered = ATHLTHProfileGearVisibilityPolicy.ordered([item(.watch), item(.shoes), item(.headphones)])
        XCTAssertEqual(ordered.map(\.category), [.shoes, .headphones, .watch])
    }

    func testEmptyPlacesFillTheRowOnly() {
        XCTAssertEqual(ATHLTHProfileGearVisibilityPolicy.emptyPlaces(beside: [], limit: 3), [.shoes, .headphones, .watch])
        XCTAssertEqual(ATHLTHProfileGearVisibilityPolicy.emptyPlaces(beside: [item(.shoes)], limit: 3), [.headphones, .watch])
        XCTAssertEqual(ATHLTHProfileGearVisibilityPolicy.emptyPlaces(beside: [item(.shoes), item(.other)], limit: 3), [.headphones])
        XCTAssertEqual(ATHLTHProfileGearVisibilityPolicy.emptyPlaces(beside: [item(.shoes), item(.watch), item(.headphones)], limit: 3), [])
    }
}
