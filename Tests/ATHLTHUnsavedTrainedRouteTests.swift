import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHUnsavedTrainedRouteTests: XCTestCase {
    private func route(owner: UUID) -> TrainingRoute {
        TrainingRoute(
            id: UUID(), ownerID: owner, title: "Coach route", visibility: .privateOnly,
            coordinates: (0...3).map {
                RouteCoordinate(latitude: 59 + Double($0) * 0.001, longitude: 9, altitude: nil, sequence: $0)
            },
            distanceKilometers: 5, elevationGainMeters: nil, importedFilename: nil, createdAt: Date())
    }

    func testRouteIsOfferedOnlyForItsOwnWorkoutAndAccount() throws {
        let suite = "athlth.tests.unsavedTrainedRoute"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let owner = UUID(), launched = Date(timeIntervalSince1970: 1_780_000_000)
        let trained = route(owner: owner)
        func offered(after seconds: TimeInterval, saved: Set<UUID> = [], account: UUID? = nil) -> UUID? {
            ATHLTHUnsavedTrainedRoute.route(workoutStartedAt: launched.addingTimeInterval(seconds),
                savedRouteIDs: saved, owner: account ?? owner, defaults: defaults)?.id
        }

        ATHLTHUnsavedTrainedRoute.remember(trained, savedRouteIDs: [], owner: owner, now: launched, defaults: defaults)
        XCTAssertEqual(offered(after: 5), trained.id)
        XCTAssertNil(offered(after: -3600), "An earlier workout did not use this route")
        XCTAssertNil(offered(after: 86_400))
        XCTAssertNil(offered(after: 5, saved: [trained.id]))
        XCTAssertNil(offered(after: 5, account: UUID()))

        ATHLTHUnsavedTrainedRoute.remember(nil, savedRouteIDs: [], owner: owner, now: launched, defaults: defaults)
        XCTAssertNil(offered(after: 5), "The next workout replaces the question")
        ATHLTHUnsavedTrainedRoute.remember(trained, savedRouteIDs: [trained.id], owner: owner, now: launched, defaults: defaults)
        XCTAssertNil(offered(after: 5), "A saved route needs no question")
    }
}
