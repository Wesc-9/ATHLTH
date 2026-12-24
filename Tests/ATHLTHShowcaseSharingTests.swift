import XCTest
@testable import ATHLTH

final class ATHLTHShowcaseSharingTests: XCTestCase {
    private func stats(oneK: Double? = nil, marathon: Double? = nil, workouts: Int? = nil) throws -> SocialPerformanceStats {
        var json: [String: Any] = ["user_id": UUID().uuidString]
        json["fastest_1k_seconds"] = oneK
        json["fastest_marathon_seconds"] = marathon
        json["total_workout_count"] = workouts
        return try JSONDecoder().decode(SocialPerformanceStats.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testFriendsMissOnlyWhatIsNotShared() {
        let items: [ATHLTHShowcaseItem] = [.record(.fastest1K), .record(.longestStrengthWorkout), .award("consistency.workout-momentum")]
        var privacy = SocialPrivacySettings.fallback(userID: UUID())
        privacy.profileVisibility = "public"
        XCTAssertEqual(ATHLTHShowcaseSharing.missing(for: items, privacy: privacy), [.trophies, .running, .strength])

        ATHLTHShowcaseSharing.running.turnOn(in: &privacy)
        XCTAssertEqual(privacy.runningPRsVisibility, "friends")
        XCTAssertEqual(ATHLTHShowcaseSharing.missing(for: items, privacy: privacy), [.trophies, .strength])

        privacy.profileVisibility = "private"
        XCTAssertTrue(ATHLTHShowcaseSharing.missing(for: items, privacy: privacy).isEmpty)
        XCTAssertTrue(ATHLTHShowcaseSharing.missing(for: items, privacy: nil).isEmpty)
    }

    func testEveryRecordKindHasItsOwnSharingChoice() {
        XCTAssertEqual(ATHLTHShowcaseSharing.required(for: .record(.strengthHeaviestSet)), .strength)
        XCTAssertEqual(ATHLTHShowcaseSharing.required(for: .record(.strengthLifetimeVolume)), .strength)
        XCTAssertEqual(ATHLTHShowcaseSharing.required(for: .record(.mostActiveCalories)), .performance)
        XCTAssertEqual(ATHLTHShowcaseSharing.required(for: .record(.fastest5K)), .running)
    }

    func testFriendsSeeOnlyFilledPlacesWithTheOwnersMetal() throws {
        let gold = ATHLTHLocalization.inLanguage(norwegian: true) { TrophyRarity.epic.title }
        let medal = SocialTrophyShowcaseItem(
            trophyID: "endurance.running-distance", title: "Kilometersamleren", stageLabel: "Distansemotor",
            rarity: gold, category: "Løping", systemImage: "figure.run", unlockedAt: .now)
        let showcase = ATHLTHVisitedShowcase(
            selection: ["record:fastest1K", "record:longestRun", "award:endurance.running-distance", "award:missing"],
            records: ["fastest1K": "4:06", "longestRun": "—"], trophies: [medal])
        XCTAssertEqual(showcase.items, [.record(.fastest1K), .award("endurance.running-distance")])
        let shown = try XCTUnwrap(showcase.awards.first)
        XCTAssertTrue(shown.isUnlocked)
        XCTAssertEqual(shown.category, .endurance)
        XCTAssertEqual(shown.displayRarity, .epic)
        XCTAssertTrue(ATHLTHVisitedShowcase(selection: ["showcase:empty"], records: [:], trophies: [medal]).items.isEmpty)
    }

    func testComparisonNeedsBothSidesAndKnowsWhoIsBest() throws {
        let own = try stats(oneK: 246, marathon: 13_510, workouts: 293)
        let friend = try stats(oneK: 260, marathon: nil, workouts: 400)
        let rows = ATHLTHComparisonRow.rows(own: own, friend: friend, running: true, totals: true)
        XCTAssertEqual(rows.map(\.id), ["1k", "workouts"])
        XCTAssertEqual(rows.map(\.best), [.own, .friend])
        XCTAssertTrue(ATHLTHComparisonRow.rows(own: own, friend: friend, running: false, totals: false).isEmpty)
        XCTAssertEqual(ATHLTHComparisonRow.time(246), "4:06")
        XCTAssertEqual(ATHLTHComparisonRow.time(13_510), "3:45:10")
    }
}
