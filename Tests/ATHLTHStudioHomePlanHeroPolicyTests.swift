import XCTest
@testable import ATHLTH

final class ATHLTHStudioHomePlanHeroPolicyTests: XCTestCase {
    func testNoPlanDoesNotClaimAnActivePlan() {
        XCTAssertEqual(
            ATHLTHStudioHomePlanHeroPolicy.statusLabel(for: nil, norwegian: true),
            "INGEN AKTIV TRENINGSPLAN"
        )
        XCTAssertEqual(
            ATHLTHStudioHomePlanHeroPolicy.statusLabel(for: nil, norwegian: false),
            "NO ACTIVE TRAINING PLAN"
        )
    }

    func testUpcomingPlanIsNotPresentedAsActive() {
        XCTAssertEqual(
            ATHLTHStudioHomePlanHeroPolicy.statusLabel(
                for: .upcoming, norwegian: true
            ),
            "KOMMENDE TRENINGSPLAN"
        )
        XCTAssertEqual(
            ATHLTHStudioHomePlanHeroPolicy.statusLabel(
                for: .upcoming, norwegian: false
            ),
            "UPCOMING TRAINING PLAN"
        )
    }

    func testOnlyGenuineActivePlanReceivesActiveHeading() {
        XCTAssertEqual(
            ATHLTHStudioHomePlanHeroPolicy.statusLabel(
                for: .active, norwegian: true
            ),
            "AKTIV TRENINGSPLAN"
        )
    }

    func testCompletedAndUnscheduledHaveTheirOwnHeadings() {
        XCTAssertEqual(
            ATHLTHStudioHomePlanHeroPolicy.statusLabel(
                for: .completed, norwegian: true
            ),
            "FULLFØRT TRENINGSPLAN"
        )
        XCTAssertEqual(
            ATHLTHStudioHomePlanHeroPolicy.statusLabel(
                for: .unscheduled, norwegian: false
            ),
            "UNSCHEDULED TRAINING PLAN"
        )
    }

    func testThreeHomeColumnsFitAvailableWidth() {
        XCTAssertNil(ATHLTHStudioHomeRowPolicy.widths(availableWidth: 700, accessibility: false))
        XCTAssertNil(ATHLTHStudioHomeRowPolicy.widths(availableWidth: 1200, accessibility: true))
        for width: CGFloat in [850, 900, 1100, 1500] {
            guard let row = ATHLTHStudioHomeRowPolicy.widths(availableWidth: width, accessibility: false) else {
                XCTFail("Missing row"); continue
            }
            XCTAssertEqual(row.workout + row.calendar + row.readiness + 36, width - 44, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(row.workout, 300)
        }
    }

}
