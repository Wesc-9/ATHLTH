import XCTest
@testable import ATHLTH

final class ATHLTHProfileHighlightsTests: XCTestCase {
    func testCompetitionWinPercentageMatchesFinishedContests() {
        let summary = ATHLTHProfileHighlights.CompetitionSnapshot(
            wins: 12, draws: 2, losses: 4, uniqueOpponents: 7
        )
        XCTAssertEqual(summary.finished, 18)
        XCTAssertEqual(summary.winPercent, 66.66666666666667, accuracy: 0.0001)
        XCTAssertEqual(summary.uniqueOpponents, 7)
    }

    func testNoCompletedContestsDoesNotInventWinRateOrRank() {
        let summary = ATHLTHProfileHighlights.CompetitionSnapshot(
            wins: 0, draws: 0, losses: 0, uniqueOpponents: 0
        )
        XCTAssertEqual(summary.winPercent, 0)
        XCTAssertEqual(summary.finished, 0)
    }

    func testMissingRecordedWorkoutsNeverCreatesTopThree() {
        let items = ATHLTHProfileHighlights.mostTrained(
            strength: [], running: [], phone: []
        )
        XCTAssertTrue(items.isEmpty)
    }

    func testMostTrainedFiltersIncludeOnlyAtomicActivities() {
        XCTAssertEqual(
            ATHLTHProfileHighlights.ActivityKind.allCases,
            [.all, .exercise, .interval, .route]
        )
    }
}

final class ATHLTHDigitalTrainingProfileTests: XCTestCase {
    func testRelativeIndexUsesPersonalBaselineAndRejectsMissingEvidence() {
        XCTAssertEqual(ATHLTHDigitalTrainingProfile.relativeIndex(current: 20, baseline: 20), 50)
        XCTAssertEqual(ATHLTHDigitalTrainingProfile.relativeIndex(current: 30, baseline: 20), 75)
        XCTAssertEqual(ATHLTHDigitalTrainingProfile.relativeIndex(current: 100, baseline: 20), 100)
        XCTAssertNil(ATHLTHDigitalTrainingProfile.relativeIndex(current: 20, baseline: 0))
        XCTAssertNil(ATHLTHDigitalTrainingProfile.relativeIndex(current: .infinity, baseline: 20))
    }

    func testEmptyHistoryDoesNotInventAbilityOrRecovery() {
        let snapshot = ATHLTHDigitalTrainingProfile.build(workouts: [], strength: [], recoveryScore: nil)
        // Five axes that apply to any training, none of them running only.
        XCTAssertEqual(snapshot.metrics.map(\.axis), [.continuity, .volume, .progress, .variety, .recovery])
        XCTAssertTrue(snapshot.metrics.allSatisfy { $0.score == nil })
        let recoveryOnly = ATHLTHDigitalTrainingProfile.build(workouts: [], strength: [], recoveryScore: 84)
        XCTAssertEqual(recoveryOnly.metrics.first(where: { $0.axis == .recovery })?.score, 84)
    }

    @MainActor func testOwnCardNeverShowsRouteAddresses() {
        func item(_ title: String, _ kind: ATHLTHProfileHighlights.ActivityKind, _ count: Int) -> ATHLTHProfileHighlights.TrainedItem {
            .init(id: title, title: title, kind: kind, count: count, lastCompleted: Date())
        }
        let rows = ATHLTHProfileTopRow.own([
            item("Testgata 1 → Testveien 2", .route, 9), item("Eget navn", .interval, 5),
            item("Intervaller A", .interval, 4), item("Intervaller B", .interval, 3), item("Intervaller C", .interval, 2),
            item("Intervaller D", .interval, 2), item("Intervaller E", .interval, 1)])
        XCTAssertEqual(rows.map(\.title), ["Eget navn", "Intervaller A", "Intervaller B", "Intervaller C", "Intervaller D"])
        XCTAssertEqual(rows.map(\.count), [5, 4, 3, 2, 2])
    }

    @MainActor func testExerciseNamesFollowTheAppLanguage() {
        let name = ATHLTHProfileTopRow.exerciseName("Rowing Machine")
        XCTAssertEqual(name, ATHLTHLocalization.isNorwegian ? "Romaskin" : "Rowing Machine")
        XCTAssertEqual(ATHLTHProfileTopRow.exerciseName("Min helt egne øvelse 7"), "Min helt egne øvelse 7")
    }
}
