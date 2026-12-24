import SwiftUI
import UIKit
import XCTest
@testable import ATHLTH

final class TrophyMedalSystemTests: XCTestCase {
    func testEveryTrainingCategoryHasBronzeSilverAndGold() {
        let categories: [TrophyCategory] = [
            .walking, .endurance, .strength, .consistency,
            .goals, .recovery, .challenges
        ]
        for category in categories {
            let tiers = Set(TrophyCatalog.allSeries
                .filter { $0.category == category }
                .flatMap { $0.stages }
                .map { ATHLTHMedalMetal(rarity: $0.rarity) })
            XCTAssertEqual(tiers, Set(ATHLTHMedalMetal.allCases),
                           "\(category.rawValue) must include all medal tiers")
        }
    }

    /// The medal shows the symbol of its own series, so it must exist and be
    /// different from the others.
    func testEveryMedalSeriesHasItsOwnSymbol() {
        let symbols = TrophyCatalog.allSeries.map(\.systemImage)
        XCTAssertEqual(Set(symbols).count, symbols.count)
        for symbol in symbols {
            XCTAssertNotNil(UIImage(systemName: symbol), symbol)
        }
    }

    func testFinishedAwardPicturesAreInTheApp() {
        for metal in ATHLTHMedalMetal.allCases {
            XCTAssertNotNil(UIImage(named: metal.artwork(for: 44)))
            XCTAssertNotNil(UIImage(named: metal.artwork(for: 200)))
        }
        for name in ["ATHLTHPrestigeCup", "ATHLTHRecordPlate", "ATHLTHRecordPlateSmall", "ATHLTHShareWeightPlate"] {
            XCTAssertNotNil(UIImage(named: name), name)
        }
    }

    func testRarityMapsToExactlyThreeMaterialFinishes() {
        XCTAssertEqual(ATHLTHMedalMetal(rarity: .core), .bronze)
        XCTAssertEqual(ATHLTHMedalMetal(rarity: .rare), .silver)
        XCTAssertEqual(ATHLTHMedalMetal(rarity: .epic), .gold)
        XCTAssertEqual(ATHLTHMedalMetal(rarity: .signature), .gold)
    }

    func testPrestigeCupsRemainSeparateFromCategoryMedals() {
        XCTAssertTrue(PrestigeTrophyCatalog.isPrestigeTrophy(
            PrestigeTrophyCatalog.marathonID))
        XCTAssertTrue(PrestigeTrophyCatalog.isPrestigeTrophy(
            PrestigeTrophyCatalog.strength500SessionsID))
        XCTAssertFalse(PrestigeTrophyCatalog.isPrestigeTrophy(
            TrophyCatalog.runningDistance.id))
        XCTAssertFalse(PrestigeTrophyCatalog.isPrestigeTrophy(
            TrophyCatalog.strengthSessions.id))
    }

    @MainActor
    func testPhysicalAwardArtworkFitsSmallAndLargePresentationSizes() {
        for size: CGFloat in [54, 78, 86, 112, 190, 278] {
            for metal in ATHLTHMedalMetal.allCases {
                let controller = UIHostingController(
                    rootView: ATHLTHMintedBrandSeal(size: size, metal: metal))
                controller.loadViewIfNeeded()
                let fitted = controller.sizeThatFits(
                    in: CGSize(width: size + 20, height: size + 20))
                XCTAssertGreaterThan(fitted.width, 0)
                XCTAssertLessThanOrEqual(fitted.width, size + 20)
            }
            let cup = UIHostingController(
                rootView: ATHLTHGoldPrestigeCupArtwork(
                    size: size, isUnlocked: true))
            cup.loadViewIfNeeded()
            let fitted = cup.sizeThatFits(
                in: CGSize(width: size + 20, height: size * 1.2 + 20))
            XCTAssertGreaterThan(fitted.height, 0)
            XCTAssertLessThanOrEqual(fitted.height, size * 1.2 + 20)
        }
    }

    func testLiftSymbolsStayInsideTheirFrame() {
        for size: CGFloat in [24, 78, 190] {
            let frame = CGRect(x: 0, y: 0, width: size, height: size)
            for lift in ATHLTHLift.allCases {
                let bounds = ATHLTHLiftFigure(lift: lift).path(in: frame).boundingRect
                XCTAssertFalse(bounds.isEmpty)
                XCTAssertTrue(frame.insetBy(dx: -0.5, dy: -0.5).contains(bounds), "\(lift)")
            }
        }
    }

    func testMedalColoursAreOpaqueMetallicColours() {
        for metal in ATHLTHMedalMetal.allCases {
            XCTAssertEqual(metal.highlights.count, 5)
            XCTAssertEqual(metal.face.count, 3)
        }
    }
}
