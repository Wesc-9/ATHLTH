import SwiftUI
import XCTest
@testable import ATHLTH

final class ProfileHeroIdentityLayoutTests: XCTestCase {
    @MainActor
    func testIdentityKeepsSameHeightWithAndWithoutBioAndFocus() {
        let variants: [(String?, String?)] = [
            (nil, nil),
            ("Løping", nil),
            ("Styrke og løping", "Trener mot halvmaraton."),
            ("Løping / styrke / Hyrox",
             "Lang biografi som fyller to linjer uten at navnet skal " +
             "flytte seg eller skyve statistikken ned i headeren.")
        ]

        // The stable row centers its optional content without moving statistics.
        // Mirror the real profile container: the PT badge reads both
        // account and social state. Use a signed-out fixture (no network).
        let session = AppSessionStore()
        let social = SocialStore()
        for width in [150.0, 190.0, 240.0, 320.0] {
            for (focus, bio) in variants {
                let view = ATHLTHProfileHeroIdentityView(
                    name: "Malin Nordhus Landsverk",
                    username: "@malin",
                    trainingFocus: focus,
                    bio: bio
                )
                let host = UIHostingController(rootView: view
                    .environmentObject(session)
                    .environmentObject(social))
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(
                    in: CGSize(width: width, height: 200)
                )

                XCTAssertEqual(
                    measured.height,
                    ATHLTHProfileHeroIdentityView.reservedHeight,
                    accuracy: 1,
                    "Profile identity must have a stable vertical slot"
                )
                XCTAssertLessThanOrEqual(
                    measured.width, width + 1,
                    "Long names and bios must fit the allotted width"
                )
            }
        }
    }

    @MainActor
    func testOptionalMetadataHasNoPlaceholderContent() {
        XCTAssertNil(ATHLTHProfileHeroIdentityView.visibleMetadata(nil))
        XCTAssertNil(ATHLTHProfileHeroIdentityView.visibleMetadata(" \n\t"))
        XCTAssertEqual(ATHLTHProfileHeroIdentityView.visibleMetadata("  Focus on myself  "), "Focus on myself")
    }

    @MainActor
    func testIdentityBandMatchesAvatarAndEveryHeaderHasTheSameHeight() {
        XCTAssertEqual(ATHLTHProfileHeroIdentityView.avatarHeight, 84)
        XCTAssertGreaterThan(ATHLTHProfileHeroIdentityView.reservedHeight,
                             ATHLTHProfileHeroIdentityView.avatarHeight)
        XCTAssertEqual(ATHLTHProfileHeroIdentityView.visitedHeroHeight,
                       ATHLTHProfileHeroIdentityView.ownHeroHeight)
        XCTAssertGreaterThanOrEqual(ATHLTHProfileHeroIdentityView.toolbarNameInset, 44)
    }
}
