import XCTest
@testable import ATHLTH

final class ProfilePresentationRegressionTests: XCTestCase {
    func testProfileLinkAcceptsOnlyExactInternalProfileRoute() throws {
        let id = UUID()
        let link = ATHLTHProfileLink(id: id)
        XCTAssertEqual(ATHLTHProfileLink.parse(link.url), link)
        XCTAssertNil(ATHLTHProfileLink.parse(try XCTUnwrap(URL(string: "https://profile/\(id)"))))
        XCTAssertNil(ATHLTHProfileLink.parse(try XCTUnwrap(URL(string: "athlth://profile/\(id)?private=true"))))
        XCTAssertNil(ATHLTHProfileLink.parse(try XCTUnwrap(URL(string: "athlth://auth/confirm"))))
    }

    func testWebProfileLinkIsShortAndOnlyOpensOurOwnAddress() throws {
        let id = try XCTUnwrap(UUID(uuidString: "3F2A9C1E-7B4D-4E58-9A61-2C8D5F7E0B13"))
        let link = ATHLTHProfileLink(id: id)
        XCTAssertEqual(link.webURL.absoluteString, "https://athlth.com/p/?PyqcHntNTliaYSyNX34LEw")
        for _ in 0..<50 {
            let other = ATHLTHProfileLink(id: UUID())
            XCTAssertEqual(ATHLTHProfileLink.parse(other.webURL), other)
            XCTAssertEqual(ATHLTHProfileLink.parse(other.appURL), other)
        }
        for text in ["https://athlth.com.evil.com/p/?PyqcHntNTliaYSyNX34LEw", "http://athlth.com/p/?PyqcHntNTliaYSyNX34LEw",
                     "https://athlth.com/x/?PyqcHntNTliaYSyNX34LEw", "https://athlth.com/p/?short", "https://athlth.com/p/"] {
            XCTAssertNil(ATHLTHProfileLink.parse(try XCTUnwrap(URL(string: text))), text)
        }
    }

    func testProfileLayoutDeduplicatesAndRestoresMissingSections() {
        var layout = ATHLTHProfileLayout(order: [.gear, .gear, .records], hidden: [.records])
        XCTAssertEqual(layout.visible.first, .gear)
        XCTAssertEqual(Set(layout.sections), Set(ATHLTHProfileLayout.defaultOrder))
        XCTAssertEqual(layout.sections.count, ATHLTHProfileLayout.defaultOrder.count)
        XCTAssertFalse(layout.visible.contains(.records))
        layout.hidden.remove(.records)
        XCTAssertEqual(Array(layout.visible.prefix(2)), [.gear, .records])
    }

    func testNewProfileDefaultGroupsAchievementsAndTrainingWithoutLosingVisibility() {
        let layout = ATHLTHProfileLayout()
        XCTAssertEqual(Array(layout.presentationSections.prefix(5)), [.trophies, .gear, .competitions, .trainingProfile, .workouts])
        XCTAssertFalse(layout.presentationSections.contains(.records))
        XCTAssertFalse(layout.presentationSections.contains(.clubs))
        var hidden = layout
        hidden.hidden = [.trophies, .trainingProfile]
        XCTAssertTrue(hidden.presentationSections.contains(.records))
        XCTAssertTrue(hidden.presentationSections.contains(.mostTrained))
        XCTAssertFalse(hidden.presentationSections.contains(.clubs))
        XCTAssertFalse(hidden.presentationSections.contains(.trophies))
        XCTAssertFalse(hidden.presentationSections.contains(.trainingProfile))
        let previousDefault = ATHLTHProfileLayout(order: ATHLTHProfileSection.allCases)
        XCTAssertEqual(previousDefault.presentationSections, layout.presentationSections)
    }

    func testSharedProjectionLimitsCategoriesToExplicitAllowlist() {
        let shared = ATHLTHSharedProfileProjection(allowed: ["mostTrained"], durations: ["running": 120], counts: ["running": 4, "secretRoute": 100], selection: [], records: [:])
        XCTAssertTrue(shared.permits(.mostTrained))
        XCTAssertFalse(shared.permits(.trainingProfile))
        XCTAssertEqual(shared.topRows.map(\.id), ["running"])
    }

    func testPreviewNeverWidensSectionScopeOrPrivateProfile() {
        var settings = SocialPrivacySettings.fallback(userID: UUID())
        settings.profileVisibility = "friends"
        XCTAssertFalse(ATHLTHProfileAudience.publicViewer.permits("public", enabled: true, settings: settings))
        XCTAssertTrue(ATHLTHProfileAudience.friend.permits("public", enabled: true, settings: settings))
        XCTAssertFalse(ATHLTHProfileAudience.friend.permits("private", enabled: true, settings: settings))
        XCTAssertFalse(ATHLTHProfileAudience.friend.permits("public", enabled: false, settings: settings))
        settings.profileVisibility = "private"
        XCTAssertFalse(ATHLTHProfileAudience.friend.permits("public", enabled: true, settings: settings))
        XCTAssertFalse(ATHLTHProfileAudience.publicViewer.permits("public", enabled: true, settings: nil))
    }

    func testEveryVisitorCardCanBeControlledFromTheProfileOrder() {
        let offered = Set(ATHLTHProfileLayout().sections.compactMap(\.shared))
        XCTAssertEqual(offered, Set(ATHLTHProfileSharedSection.allCases))
        XCTAssertNil(ATHLTHProfileSection.records.shared)
    }

    func testLegacyGoalTrophyPostIsPrivate() {
        let record = SocialActivityRecord(id: UUID(), actorID: UUID(), kind: "trophy",
            title: "Goal title", subtitle: nil, metadata: ["trophy_id": "goal.journey.test"],
            visibility: "public", eventKey: nil, workoutSessionID: nil, createdAt: .now)
        XCTAssertTrue(record.isPrivateGoalContent)
    }

    func testWeeklyActivityIgnoresOutOfRangeAndFutureDates() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 12)))
        let earlier = try XCTUnwrap(calendar.date(byAdding: .day, value: -7, to: now))
        let future = try XCTUnwrap(calendar.date(byAdding: .hour, value: 2, to: now))
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        let week = ATHLTHProfileActivityDay.week(dates: [earlier, future, yesterday, now, now], now: now, calendar: calendar)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.map(\.count), [0, 0, 0, 0, 0, 1, 2])
    }
}
