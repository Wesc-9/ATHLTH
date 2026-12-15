import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCoachReadToolsTests: XCTestCase {
    func testStrictFiltersAndMissingMeasurements() throws {
        let query = try XCTUnwrap(ATHLTHCoachReadQuery.parse("Finn alle løpeøktene mine over 5 km med snittpuls under 150"))
        let now = Date()
        let valid = ATHLTHCoachReadRecord(id: UUID(), activity: .running, date: now, seconds: 1800, meters: 6000, pulse: 145)
        let missing = ATHLTHCoachReadRecord(id: UUID(), activity: .running, date: now, seconds: 1800, meters: 6000, pulse: nil)
        let boundary = ATHLTHCoachReadRecord(id: UUID(), activity: .running, date: now, seconds: 1800, meters: 5000, pulse: 149)
        XCTAssertEqual(ATHLTHCoachReadExecutor.matches(query, records: [valid, valid, missing, boundary], now: now), [valid])
        XCTAssertNil(ATHLTHCoachReadQuery.parse("Finn alle løpeøktene med snittpuls over 170"))
        let duration = try XCTUnwrap(ATHLTHCoachReadQuery.parse("Finn alle løpeøkter under 45 minutter"))
        XCTAssertEqual(duration.maximumMinutes, 45)
        XCTAssertEqual(ATHLTHCoachReadExecutor.matches(duration, records: [valid, missing], now: now).count, 2)
    }

    func testReportUsesActualPeriod() throws {
        let query = try XCTUnwrap(ATHLTHCoachReadQuery.parse("Månedsrapport"))
        XCTAssertEqual(query.kind, .report)
        XCTAssertEqual(query.days, 30)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .privateHistorySearch), .rules)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .privateHistorySearch, localAvailable: true), .rules)
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .privateHistorySearch))
    }
    func testExplicitWindowAndDurationBounds() throws {
        let query = try XCTUnwrap(ATHLTHCoachReadQuery.parse("Finn alle løpeøkter siste 3 uker over 20 minutter under 45 minutter"))
        XCTAssertEqual(query.days, 21)
        XCTAssertEqual(query.minimumMinutes, 20)
        XCTAssertEqual(query.maximumMinutes, 45)
        let now = Date()
        let exact = ATHLTHCoachReadRecord(id: UUID(), activity: .running, date: now, seconds: 2700, meters: nil, pulse: nil)
        let valid = ATHLTHCoachReadRecord(id: UUID(), activity: .running, date: now, seconds: 1800, meters: nil, pulse: nil)
        XCTAssertEqual(ATHLTHCoachReadExecutor.matches(query, records: [exact, valid], now: now), [valid])
        XCTAssertNil(ATHLTHCoachReadQuery.parse("Finn alle løpeøkter siste 100 uker"))
        XCTAssertNil(ATHLTHCoachReadQuery.parse("Finn alle løpeøkter i fjor"))
        XCTAssertNil(ATHLTHCoachReadQuery.parse("Finn alle løpeøkter og styrkeøkter"))
        XCTAssertNil(ATHLTHCoachReadQuery.parse("Finn alle løpeøkter over 45 minutter under 20 minutter"))
    }

    func testUnsupportedBooleanFiltersAreRejected() {
        XCTAssertNil(ATHLTHCoachReadQuery.parse("Finn alle løpeøkter over 5 km eller under 30 minutter"))
        XCTAssertNil(ATHLTHCoachReadQuery.parse("Finn alle økter som ikke er styrke"))
    }

}
