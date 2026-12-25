import XCTest
@testable import ATHLTH

final class StrengthPlateLoadingTests: XCTestCase {
    private func load(
        _ total: Double, bar: Double = 20,
        plates: Set<Double> = StrengthPlateLoading.standardPlates
    ) -> StrengthPlateLoading.Load? {
        StrengthPlateLoading.load(totalKilograms: total, barKilograms: bar, available: plates)
    }

    func testEachSideAddsUpToTheWeight() throws {
        let result = try XCTUnwrap(load(82.5))
        XCTAssertEqual(result.stacks.map(\.kilograms), [25, 5, 1.25])
        XCTAssertEqual(result.stacks.map(\.count), [1, 1, 1])
        XCTAssertEqual(result.totalKilograms, 82.5)
        XCTAssertTrue(result.isExact)
    }

    func testEveryNormalStepIsExact() throws {
        for step in 0...120 {
            let total = 20 + Double(step) * 2.5
            let result = try XCTUnwrap(load(total))
            XCTAssertTrue(result.isExact, "\(total)")
            let perSide = result.stacks.reduce(0) { $0 + $1.kilograms * Double($1.count) }
            XCTAssertEqual(20 + perSide * 2, total, accuracy: 0.0001)
        }
    }

    func testMissingPlatesFindACombinationTheHeaviestFirstWouldMiss() throws {
        // 30 kg a side: 20 first leaves 10 that cannot be made, 15 + 15 works.
        let result = try XCTUnwrap(load(80, plates: [20, 15]))
        XCTAssertEqual(result.stacks, [.init(kilograms: 15, count: 2)])
        XCTAssertTrue(result.isExact)
    }

    func testClosestWeightNeverPassesTheTarget() throws {
        let result = try XCTUnwrap(load(83, plates: [20, 10, 5]))
        XCTAssertEqual(result.totalKilograms, 80)
        XCTAssertEqual(result.missingKilograms, 3, accuracy: 0.0001)
        XCTAssertFalse(result.isExact)
    }

    func testBarOnlyLighterThanBarAndNoPlates() throws {
        XCTAssertTrue(try XCTUnwrap(load(20)).isBarOnly)
        XCTAssertNil(load(15))
        XCTAssertNil(load(.nan))
        let none = try XCTUnwrap(load(60, plates: []))
        XCTAssertTrue(none.isBarOnly)
        XCTAssertFalse(none.isExact)
        XCTAssertEqual(none.totalKilograms, 20)
    }

    func testRepeatedPlatesAreCounted() {
        XCTAssertEqual(StrengthPlateLoading.perSideText([
            .init(kilograms: 25, count: 2), .init(kilograms: 10, count: 1)
        ]), "2 × 25 + 10")
    }

    @MainActor
    func testChosenPlatesFollowTheAccount() {
        let first = UUID(), second = UUID()
        StrengthBarWeightPreferences.setAvailablePlates([20, 10], userID: first)
        XCTAssertEqual(StrengthBarWeightPreferences.availablePlates(userID: first), [20, 10])
        XCTAssertEqual(
            StrengthBarWeightPreferences.availablePlates(userID: second),
            StrengthPlateLoading.standardPlates
        )
        XCTAssertTrue(ATHLTHAccountPreferenceKeys.account.contains("strengthAvailablePlatesV1"))
    }

    @MainActor
    func testCalculatedLoadOnlyChangesTheSetItWasOpenedFor() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        store.appendExercise(Exercise(
            id: UUID(), origin: .publicCatalog, ownerID: nil,
            name: "Back squat", instructions: [],
            primaryMuscles: ["Quadriceps"], secondaryMuscles: [],
            equipment: ["Barbell"], imageURL: nil, isVisibleOutsideOwnerLibrary: true
        ), sets: 2, reps: 8, restSeconds: 0)
        let item = try XCTUnwrap(store.currentExercise)
        let first = try XCTUnwrap(store.currentSet)
        XCTAssertTrue(store.useCalculatedLoad(
            exerciseID: item.id, setID: first.id, totalKilograms: 82.5, barKilograms: 15
        ))
        XCTAssertEqual(store.draftWeightKilograms, 82.5)
        XCTAssertEqual(store.currentExercise?.barWeightKilograms, 15)
        store.completeCurrentDraftSet()
        let weight = store.draftWeightKilograms
        XCTAssertFalse(store.useCalculatedLoad(
            exerciseID: item.id, setID: first.id, totalKilograms: 100, barKilograms: 20
        ))
        XCTAssertEqual(store.draftWeightKilograms, weight)
    }
}
