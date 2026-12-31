import XCTest
@testable import ATHLTH

final class ATHLTHClubPresentationTests: XCTestCase {
    func testInitialsComeFromTheNameAndThenTheUsername() {
        XCTAssertEqual(ATHLTHInitials.letters(name: "Stian Johansen"), "SJ")
        XCTAssertEqual(ATHLTHInitials.letters(name: "Per Olav Hansen"), "PH")
        XCTAssertEqual(ATHLTHInitials.letters(name: "  øystein   åsen "), "ØÅ")
        XCTAssertEqual(ATHLTHInitials.letters(name: "Kari"), "K")
        XCTAssertEqual(ATHLTHInitials.letters(name: "🏃 Kari Moe"), "KM")
        XCTAssertEqual(ATHLTHInitials.letters(name: "  ", username: "@stian_johansen"), "SJ")
        XCTAssertEqual(ATHLTHInitials.letters(name: nil, username: "kari"), "K")
        XCTAssertEqual(ATHLTHInitials.letters(name: nil), "?")
    }

    func testEveryoneWithoutAPictureHasTheBlueOfTheStartButton() {
        XCTAssertEqual(ATHLTHInitials.tones, [0x2C4054, 0x293B4E])
    }

    func testWhiteLettersCanBeReadOnEveryColour() {
        for tone in ATHLTHInitials.tones {
            let channels = [16, 8, 0].map { shift -> Double in
                let value = Double((tone >> UInt32(shift)) & 255) / 255
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let light = 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
            XCTAssertGreaterThanOrEqual(1.05 / (light + 0.05), 4.5, String(tone, radix: 16))
        }
    }

    func testANewSessionStartsOnAQuarterAtLeastAnHourAhead() {
        let calendar = Calendar.current
        for minutes in 0..<60 {
            let now = Date(timeIntervalSince1970: 1_798_729_200 + Double(minutes) * 60 + 7)
            let start = ATHLTHClubSessionPolicy.suggestedStart(now: now)
            XCTAssertGreaterThanOrEqual(start.timeIntervalSince(now), 3_600)
            XCTAssertLessThan(start.timeIntervalSince(now), 3_600 + 900)
            XCTAssertEqual(calendar.component(.minute, from: start) % 15, 0)
            XCTAssertEqual(calendar.component(.second, from: start), 0)
        }
    }

    func testMoreChoicesSayWhatIsChosen() throws {
        var options = CommunityGroupEventAdvancedOptions()
        XCTAssertNil(ATHLTHClubSessionPolicy.moreSummary(options, cohosts: 0))
        options.repeatWeekly = true
        options.organizerKind = .group
        let summary = try XCTUnwrap(ATHLTHClubSessionPolicy.moreSummary(options, cohosts: 2))
        XCTAssertEqual(summary.components(separatedBy: " · ").count, 3)
        XCTAssertTrue(summary.contains("2"))
    }

    func testAPictureIsChangedOnlyWhenItDiffersFromTheSavedOne() {
        let saved = ATHLTHStandardArtwork.mountain.reference
        XCTAssertFalse(ATHLTHClubCoverChoice.isChanged(imageData: nil, artwork: nil, saved: nil))
        XCTAssertFalse(ATHLTHClubCoverChoice.isChanged(imageData: nil, artwork: .mountain, saved: saved))
        XCTAssertTrue(ATHLTHClubCoverChoice.isChanged(imageData: nil, artwork: .running, saved: saved))
        XCTAssertTrue(ATHLTHClubCoverChoice.isChanged(imageData: nil, artwork: .running, saved: nil))
        XCTAssertTrue(ATHLTHClubCoverChoice.isChanged(imageData: Data([1]), artwork: nil, saved: saved))
    }

    func testLikesAndRepliesAreCountedPerPost() {
        let club = UUID(), one = UUID(), two = UUID(), kari = UUID(), ola = UUID()
        let start = Date(timeIntervalSince1970: 1_798_550_400)
        func reaction(_ post: UUID, _ user: UUID, _ kind: String = "like") -> CommunityGroupAnnouncementReactionRecord {
            .init(announcementID: post, groupID: club, userID: user, reaction: kind, createdAt: start)
        }
        let likers = CommunityGroupPostIndex.likers([
            reaction(one, kari), reaction(one, ola), reaction(two, ola), reaction(two, kari, "other")
        ])
        XCTAssertEqual(likers[one], [kari, ola])
        XCTAssertEqual(likers[two], [ola])

        func comment(_ post: UUID, _ minutes: Double, _ kind: String = "announcement") -> CommunityGroupContentCommentRecord {
            .init(id: UUID(), groupID: club, contentType: kind, contentID: post, authorID: kari, body: "\(minutes)",
                  createdAt: start.addingTimeInterval(minutes * 60), updatedAt: start)
        }
        let comments = CommunityGroupPostIndex.comments([comment(one, 5), comment(one, 1), comment(two, 2), comment(two, 3, "event")])
        XCTAssertEqual(comments[one]?.map(\.body), ["1.0", "5.0"])
        XCTAssertEqual(comments[two]?.count, 1)
    }

    @MainActor
    func testPicturesAreUnpackedInTheSizeTheyAreShown() {
        let photo = CGSize(width: 1_774, height: 887)
        XCTAssertEqual(ATHLTHBundledPictureCache.size(of: photo, longestSide: 240), CGSize(width: 240, height: 120))
        XCTAssertEqual(ATHLTHBundledPictureCache.size(of: photo, longestSide: 4_000), photo, "Never made larger")
        XCTAssertEqual(ATHLTHBundledPictureCache.size(of: .zero, longestSide: 240), .zero)
        XCTAssertEqual(ATHLTHBundledPictureCache.pixels(180), 180)
        XCTAssertGreaterThanOrEqual(ATHLTHBundledPictureCache.pixels(900), 1_300)
    }
}
