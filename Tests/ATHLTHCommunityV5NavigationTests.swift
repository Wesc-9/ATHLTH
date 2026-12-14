import XCTest
import UIKit
@testable import ATHLTH

/// Clubs is a standalone sidebar destination, not a Community tab.
final class ATHLTHCommunityV5NavigationTests: XCTestCase {
    func testDelayedStartsStayVisibleWithoutDisplacingUpcomingWorkouts() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let rows = CommunityOverviewPolicy.partitionPlanned([60, -300, 0, -10, 120, 180, 999], now: now) {
            $0 == 999 ? nil : now.addingTimeInterval(Double($0))
        }
        XCTAssertEqual(rows.delayed, [-10, -300])
        XCTAssertEqual(rows.upcoming, [0, 60, 120, 180])
    }

    func testFriendsShareRankAndGapUsesNearestBetterResult() {
        XCTAssertEqual(CommunityOverviewPolicy.friendRank(score: 8, others: [8, 9, 3]), 2)
        XCTAssertEqual(CommunityOverviewPolicy.nextGap(score: 8, others: [12, 9, 8, 3], lowerWins: false), 1)
        XCTAssertEqual(CommunityOverviewPolicy.nextGap(score: 8, others: [7, 5, 9], lowerWins: true), 1)
        XCTAssertNil(CommunityOverviewPolicy.nextGap(score: 8, others: [8, 3], lowerWins: false))
    }

    func testCommunityWeekUsesLocalDaysAcrossDaylightSavingTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Oslo"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 29)))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
        let counts = CommunityOverviewPolicy.dailyCounts(
            [start.addingTimeInterval(-1), start, tomorrow.addingTimeInterval(-1), tomorrow,
             tomorrow.addingTimeInterval(1)], start: start, now: tomorrow, calendar: calendar
        )
        XCTAssertEqual(counts, [2, 1, 0, 0, 0, 0, 0])
    }

    func testOverviewKeepsLatestSharedWorkoutAndDistinctPosts() {
        let session = UUID()
        let items: [(time: Double, id: UUID?)] = [
            (8, nil), (6, session), (4, nil), (9, session), (7, nil), (5, session)
        ]
        let recent = CommunityOverviewPolicy.recent(
            items, date: { Date(timeIntervalSince1970: $0.time) }, session: { $0.id }
        )
        XCTAssertEqual(recent.map { $0.time }, [9, 8, 7])
    }

    func testCommunityHasOnlyOverview() {
        XCTAssertEqual(ATHLTHCommunityMainTab.allCases,
                       [.overview])
        XCTAssertEqual(
            Set(ATHLTHCommunityMainTab.allCases.map(\.id)).count, 1)
    }

    func testCommunityTabLabelsAreNotBlank() {
        for tab in ATHLTHCommunityMainTab.allCases {
            XCTAssertFalse(tab.title.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty)
        }
    }

    func testCommunityInterestFiltersAreDistinctAndAvailableToEachScreen() {
        XCTAssertEqual(CommunityInterest.allCases.count, 6)
        XCTAssertEqual(Set(CommunityInterest.allCases.map(\.id)).count, 6)
        XCTAssertTrue(CommunityInterest.allCases.allSatisfy {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
    }

    func testClubCategoriesUseRealPublicMetadata() {
        let club = CommunityGroupRecord(
            id: UUID(), creatorID: UUID(),
            name: "Trondheim Løpeklubb",
            summary: "Felles løpeturer og intervaller",
            locationName: "Trondheim",
            visibility: "public", imageURL: nil,
            headerImageURL: nil, featuredChallengeID: nil,
            joinMode: "open", membersCanCreateContent: true,
            createdAt: Date(), updatedAt: Date()
        )
        XCTAssertTrue(CommunityInterest.all.matchesClub(club))
        XCTAssertTrue(CommunityInterest.running.matchesClub(club))
        XCTAssertFalse(CommunityInterest.strength.matchesClub(club))
    }

    func testCommunityExploreArtworkIsAvailable() {
        for name in ["ATHLTHTrackTeam", "ATHLTHTrackRace", "CommunityClubsHero", "GoalAdventure"] {
            XCTAssertNotNil(UIImage(named: name), "Missing Community artwork \(name)")
        }
    }

    func testCommunityOverviewHeroAsset() throws {
        let mapping: [ATHLTHCommunityMainTab: String] = [
            .overview: "CommunityHero"
        ]
        XCTAssertEqual(mapping.count, ATHLTHCommunityMainTab.allCases.count)
        for tab in ATHLTHCommunityMainTab.allCases {
            let name = try XCTUnwrap(mapping[tab])
            XCTAssertEqual(tab.heroAssetName, name)
            XCTAssertNotNil(
                UIImage(named: name),
                "Community hero image missing from the asset catalog: \(name)"
            )
        }
    }

    func testStandaloneClubHubFiltersLocationVisibilityAndMembership() {
        func club(_ name: String, place: String, visibility: String = "public") -> CommunityGroupRecord {
            CommunityGroupRecord(id: UUID(), creatorID: UUID(), name: name,
                summary: "Løping", locationName: place, visibility: visibility,
                imageURL: nil, headerImageURL: nil, featuredChallengeID: nil,
                joinMode: "open", membersCanCreateContent: true,
                createdAt: Date(), updatedAt: Date())
        }
        let local = club("Trondheim Løpeklubb", place: "Trondheim")
        let privateClub = club("Privat", place: "Trondheim", visibility: "private")
        let distant = club("Oslo", place: "Oslo")
        let joined = club("Medlem", place: "Trondheim")
        XCTAssertEqual(ATHLTHClubHubPolicy.discovery(
            [local, privateClub, distant, joined, local], excluded: [joined.id],
            query: "lop", place: "trondheim", interest: .running).map(\.id), [local.id])
    }

    func testClubHubDiscoveryRankingUsesInterestAndKnownDistance() {
        func club(_ name: String, summary: String) -> CommunityGroupRecord {
            CommunityGroupRecord(id: UUID(), creatorID: UUID(), name: name,
                summary: summary, locationName: "Oslo", visibility: "public",
                imageURL: nil, headerImageURL: nil, featuredChallengeID: nil,
                joinMode: "open", membersCanCreateContent: true,
                createdAt: Date(), updatedAt: Date())
        }
        let run = club("Z", summary: "Løping")
        let gym = club("A", summary: "Styrke")
        XCTAssertEqual(ATHLTHClubHubPolicy.ranked([gym, run], preferred: .running,
            friendCreators: [], distances: [:]).map(\.id), [run.id, gym.id])
        XCTAssertEqual(ATHLTHClubHubPolicy.ranked([gym, run], preferred: .running,
            friendCreators: [], distances: [gym.id: 2, run.id: 8]).map(\.id), [gym.id, run.id])
    }

    func testClubHubManagementRequiresCurrentAccountsRole() {
        let account = UUID()
        let club = CommunityGroupRecord(id: UUID(), creatorID: UUID(), name: "Club",
            summary: "", locationName: "", visibility: "public", imageURL: nil,
            headerImageURL: nil, featuredChallengeID: nil, joinMode: "open",
            membersCanCreateContent: true, createdAt: Date(), updatedAt: Date())
        let otherAdmin = CommunityGroupMemberRecord(groupID: club.id, userID: UUID(), role: "admin", joinedAt: Date())
        let ownAdmin = CommunityGroupMemberRecord(groupID: club.id, userID: account, role: "admin", joinedAt: Date())
        XCTAssertFalse(ATHLTHClubHubPolicy.manages(club, memberships: [otherAdmin], account: account))
        XCTAssertTrue(ATHLTHClubHubPolicy.manages(club, memberships: [ownAdmin], account: account))
        XCTAssertTrue(ATHLTHClubHubPolicy.manages(club, memberships: [], account: club.creatorID))
    }

    func testClubDiscoveryNormalizesNorwegianNames() {
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "loPE", in: ["Løpeklubb", "Trondheim"]))
        XCTAssertFalse(ATHLTHCommunityDiscoveryPolicy.matches(
            "styrke", in: ["Oslo Run Club"]))
    }
}
