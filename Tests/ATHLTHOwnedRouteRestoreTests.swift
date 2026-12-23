import Foundation
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHOwnedRouteRestoreTests: XCTestCase {
    private func route(owner: UUID, title: String) -> TrainingRoute {
        TrainingRoute(
            id: UUID(), ownerID: owner, title: title,
            visibility: .privateOnly,
            coordinates: [
                RouteCoordinate(latitude: 59.1, longitude: 10.1, altitude: nil, sequence: 0),
                RouteCoordinate(latitude: 59.2, longitude: 10.2, altitude: nil, sequence: 1)
            ],
            distanceKilometers: 5, elevationGainMeters: nil,
            importedFilename: nil, createdAt: Date()
        )
    }

    func testAccountRoutesComeBackButNeverReplaceOrRevive() throws {
        let suite = "OwnedRoutes.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppSessionStore(defaults: defaults)
        store.signedIn = true
        let owner = store.profile.userID

        let first = route(owner: owner, title: "First")
        let foreign = route(owner: UUID(), title: "Foreign")
        store.restoreOwnedRoutes([first, foreign], ownerID: owner)
        XCTAssertEqual(store.savedRoutes.map(\.id), [first.id])

        var renamed = first
        renamed.title = "Older account copy"
        store.restoreOwnedRoutes([renamed], ownerID: owner)
        XCTAssertEqual(store.savedRoutes.map(\.title), ["First"])

        store.deleteSavedRoute(first.id)
        XCTAssertTrue(store.missingOwnedRouteIDs(among: [first.id]).isEmpty)
        store.restoreOwnedRoutes([first], ownerID: owner)
        XCTAssertTrue(store.savedRoutes.isEmpty)
    }
}
