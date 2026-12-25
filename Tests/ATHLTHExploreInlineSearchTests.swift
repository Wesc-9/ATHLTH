import XCTest
@testable import ATHLTH

final class ATHLTHExploreInlineSearchTests: XCTestCase {
    private func route(_ title: String) -> TrainingRoute {
        TrainingRoute(
            id: UUID(), ownerID: UUID(), title: title, visibility: .privateOnly, coordinates: [],
            distanceKilometers: 5, elevationGainMeters: nil, importedFilename: nil, createdAt: Date())
    }

    func testTitlesThatStartWithTheTextComeFirst() {
        let routes = [route("Rundt Bø"), route("Bø til Gvarv"), route("Lifjell")]
        XCTAssertEqual(ExploreMapSearchPolicy.matches(routes, query: " bø ").map(\.title), ["Bø til Gvarv", "Rundt Bø"])
    }

    func testEmptyTextShowsNoListAndTheListIsShort() {
        let routes = (0..<20).map { route("Rute \($0)") }
        XCTAssertTrue(ExploreMapSearchPolicy.matches(routes, query: "  ").isEmpty)
        XCTAssertEqual(ExploreMapSearchPolicy.matches(routes, query: "rute").count, 6)
    }

    @MainActor
    func testTooShortTextIsNeverSentToPlaceSearch() {
        let search = ExploreMapPlaceSearch()
        search.search(" b ", near: nil)
        guard case .idle = search.phase else { return XCTFail("Nothing may be sent") }
    }
}
