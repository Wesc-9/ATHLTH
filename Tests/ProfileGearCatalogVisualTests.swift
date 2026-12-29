import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import ATHLTH

final class ProfileGearCatalogVisualTests: XCTestCase {
    func testHeadphoneShapeDependsOnModel() {
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .headphones, brand: "Apple", model: "AirPods Max"
            ), .overEar
        )
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .headphones, brand: "Samsung", model: "Galaxy Buds3 Pro"
            ), .inEar
        )
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .headphones, brand: "Shokz", model: "OpenRun Pro 2"
            ), .openEar
        )
    }

    func testCoreCategoriesAlwaysGetLightweightArtwork() {
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .watch, brand: "Garmin", model: "Forerunner"
            ), .roundWatch
        )
        XCTAssertEqual(
            ProfileGearCatalogVisualKind.resolve(
                category: .shoes, brand: "Nike", model: "Pegasus"
            ), .runningShoe
        )
    }

    func testEveryGenerationOfAWatchSharesOneDrawing() {
        func kind(_ model: String) -> ProfileGearCatalogVisualKind {
            .resolve(category: .watch, brand: "Apple", model: model)
        }
        XCTAssertEqual(kind("Apple Watch Series 1"), .watch)
        XCTAssertEqual(kind("Apple Watch Series 12"), .watch)
        XCTAssertEqual(kind("Apple Watch SE 3"), .watch)
        XCTAssertEqual(kind("Apple Watch Ultra 4"), .ruggedWatch)
    }

    func testTheDrawnShoeFollowsTheChosenColor() {
        XCTAssertEqual(ProfileGearShoeColor.resolve("Red"), .red)
        XCTAssertEqual(ProfileGearShoeColor.resolve("Mørkeblå"), .navy)
        XCTAssertEqual(ProfileGearShoeColor.resolve("lyseblå"), .blue)
        XCTAssertEqual(ProfileGearShoeColor.resolve("Gull"), .gold)
        XCTAssertEqual(ProfileGearShoeColor.resolve("Black/White"), .black)
        XCTAssertEqual(ProfileGearShoeColor.resolve("svart med rødt"), .black)
        XCTAssertEqual(ProfileGearShoeColor.resolve(""), .navy)
        XCTAssertEqual(ProfileGearShoeColor.resolve("Volt"), .navy)
        XCTAssertEqual(ProfileGearShoeColor.secondary("Black/White"), .white)
        XCTAssertEqual(ProfileGearShoeColor.secondary("svart med rødt"), .red)
        XCTAssertNil(ProfileGearShoeColor.secondary("White"))
    }

    func testAShoeHasUpToThreeColors() {
        let two = ProfileGearShoeColors("Black/White")
        XCTAssertEqual(two.upper, "Black")
        XCTAssertEqual(two.sole, "White")
        XCTAssertNil(two.middle, "Shoes saved with two colours look as before")

        var shoe = ProfileGearShoeColors("White")
        shoe.set("Orange", for: .middle)
        XCTAssertEqual(shoe.value, "White//Orange")
        XCTAssertNil(ProfileGearShoeColors(shoe.value).sole)
        XCTAssertEqual(ProfileGearShoeColors(shoe.value).middle, "Orange")
        shoe.set("#F2643D", for: .sole)
        XCTAssertEqual(shoe.value, "White/#F2643D/Orange")
        XCTAssertEqual(ProfileGearShoeColors(shoe.value), shoe)
        shoe.set(nil, for: .middle)
        shoe.set(nil, for: .sole)
        XCTAssertEqual(shoe.value, "White")

        var empty = ProfileGearShoeColors("")
        XCTAssertNil(empty.name(of: .upper))
        empty.set("White", for: .sole)
        XCTAssertEqual(empty.value, "Navy/White", "The upper keeps the colour it was drawn in")

        XCTAssertEqual(ProfileGearShoeColor.localizedName("svart med rødt"), "svart med rødt")
        XCTAssertEqual(ProfileGearShoeColor.localizedName("Beige/Volt/Solar"), "Beige / Solar / Volt", "Top to bottom")

        let longest = Array(repeating: "Transparent", count: 3).joined(separator: "/")
        XCTAssertLessThanOrEqual(longest.count, 60, "The server accepts 60 characters")
    }

    @MainActor
    func testTheFinishedShoePictureLooksLikeTheLayers() throws {
        for value in ["", "White", "Red/White", "Black/#F2643D/Mint"] {
            let colors = ProfileGearShoeColors(value)
            let picture = try XCTUnwrap(ProfileGearShoePicture(colors).composed()?.cgImage)
            let renderer = ImageRenderer(content: ProfileGearShoeLayers(colors: colors)
                .frame(width: CGFloat(picture.width), height: CGFloat(picture.height)))
            renderer.scale = 1
            let live = try pixels(XCTUnwrap(renderer.cgImage), picture.width, picture.height)
            let finished = try pixels(picture, picture.width, picture.height)
            let difference = zip(live, finished).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            XCTAssertLessThan(Double(difference) / Double(live.count), 2, value)
            XCTAssertGreaterThan(finished.reduce(0) { $0 + Int($1) }, 0, value)
        }
    }

    private func pixels(_ image: CGImage, _ width: Int, _ height: Int) throws -> [UInt8] {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: data, count: width * height * 4))
    }

    func testOwnShoePicturesAreStoredAndOldOnesRemoved() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProfileGearShoePictures(folder: folder, version: "1")
        let red = ProfileGearShoePicture(ProfileGearShoeColors("Red"))
        let twoTone = ProfileGearShoePicture(ProfileGearShoeColors("Red/White"))
        XCTAssertNotEqual(red.key, twoTone.key)

        await store.keep([red, twoTone])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 2)
        XCTAssertNotNil(ProfileGearShoePictures.ready(red))
        await store.keep([twoTone])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["1-\(twoTone.key).png"])
    }

    func testExactColorsAndThePalette() {
        XCTAssertEqual(ProfileGearShoeColor.customName(for: Color(red: 1, green: 0.5, blue: 0)), "#FF8000")
        XCTAssertTrue(ProfileGearShoeColor.isCustom("#F2643D"))
        XCTAssertFalse(ProfileGearShoeColor.isCustom("#12"))
        XCTAssertFalse(ProfileGearShoeColor.isCustom("Red"))
        XCTAssertNil(ProfileGearShoeColor.tint(named: "Volt"))
        XCTAssertEqual(Set(ProfileGearShoeColor.palette).count, ProfileGearShoeColor.palette.count)
        for color in ProfileGearShoeColor.palette {
            XCTAssertEqual(ProfileGearShoeColor.resolve(color.storedName), color, color.storedName)
            XCTAssertEqual(ProfileGearShoeColor.resolve(color.title), color, color.title)
        }
    }

    func testEveryDrawingIsInTheApp() {
        for kind in ProfileGearCatalogVisualKind.allCases {
            for name in kind.imageNames {
                XCTAssertNotNil(UIImage(named: name, in: Bundle(for: ProfileGearStore.self), with: nil), name)
            }
        }
    }

    func testWorkoutGearHasOneSlotPerCategoryInAFixedOrder() {
        func item(_ name: String, _ category: ProfileGearCategory) -> ProfileGearItem {
            ProfileGearItem(id: UUID(), userID: UUID(), category: category, name: name,
                imageURL: nil, isFeatured: false, createdAt: nil, updatedAt: nil)
        }
        let airpods = item("AirPods", .headphones), sony = item("Sony", .headphones)
        let shoes = item("Shoes", .shoes), retired = item("Old shoes", .shoes)
        let active = [airpods, sony, shoes]
        let all = active + [retired]

        let slots = ATHLTHWorkoutGearSlot.slots(
            activity: .running, active: active, all: all, selected: [sony.id])
        XCTAssertEqual(slots.map(\.category), [.shoes, .headphones, .watch])
        XCTAssertEqual(slots[0].items, [shoes])
        XCTAssertTrue(slots[0].chosen.isEmpty, "Nothing is shown before it is chosen")
        XCTAssertEqual(slots[1].items, [airpods, sony])
        XCTAssertEqual(slots[1].chosen, [sony])
        XCTAssertTrue(slots[2].items.isEmpty)

        // A retired product is only offered where it is already in use.
        let earlier = ATHLTHWorkoutGearSlot.slots(
            activity: .running, active: active, all: all, selected: [retired.id])
        XCTAssertEqual(earlier[0].chosen, [retired])

        // Strength workouts can use shoes too; swimming has no place for them.
        let strength = ATHLTHWorkoutGearSlot.slots(
            activity: .strength, active: active, all: all, selected: [])
        XCTAssertEqual(strength.map(\.category), [.shoes, .headphones, .watch])
        let swimming = ATHLTHWorkoutGearSlot.slots(
            activity: .swimming, active: [airpods], all: [airpods], selected: [])
        XCTAssertEqual(swimming.map(\.category), [.headphones, .watch])
    }

    func testNewWorkoutsStartWithStandardGearOnly() {
        func item(_ category: ProfileGearCategory, standard: Bool? = nil) -> ProfileGearItem {
            var value = ProfileGearItem(id: UUID(), userID: UUID(), category: category, name: "Gear",
                imageURL: nil, isFeatured: true, createdAt: nil, updatedAt: nil)
            value.isStandard = standard
            return value
        }
        let airpods = item(.headphones, standard: true), watch = item(.watch), shoe = item(.shoes)
        let items = [airpods, watch, shoe]
        func standard(_ activity: WorkoutActivity) -> Set<UUID> {
            ATHLTHWorkoutGearSelectionPolicy.standard(
                items: items, activity: activity, runningShoeID: shoe.id, isActive: { _ in true })
        }
        XCTAssertEqual(standard(.running), [airpods.id, shoe.id])
        XCTAssertEqual(standard(.strength), [airpods.id, shoe.id], "The standard shoe follows every workout")
        XCTAssertEqual(standard(.walking), [airpods.id, shoe.id])
        XCTAssertEqual(standard(.swimming), [airpods.id], "No shoes in the water")
    }

    func testExclusiveGearReplacesOnlyItsOwnCategory() {
        let owner = UUID()
        func item(_ name: String, _ category: ProfileGearCategory, featured: Bool = false) -> ProfileGearItem {
            ProfileGearItem(id: UUID(), userID: owner, category: category, name: name,
                imageURL: nil, isFeatured: featured, createdAt: nil, updatedAt: nil)
        }
        let airpods = item("AirPods", .headphones, featured: true)
        let sony = item("Sony", .headphones)
        let watch = item("Apple Watch", .watch)
        let otherWatch = item("Garmin", .watch)
        let shoes = item("Shoes", .shoes)
        let otherShoes = item("Other shoes", .shoes)
        let belt = item("Belt", .other)
        let bottle = item("Bottle", .other)
        let all = [airpods, sony, watch, otherWatch, shoes, otherShoes, belt, bottle]
        let original: Set<UUID> = [airpods.id, watch.id, shoes.id, belt.id, bottle.id]
        let replaced = ATHLTHWorkoutGearSelectionPolicy.selecting(sony, in: original, items: all)
        XCTAssertEqual(replaced, Set([sony.id, watch.id, shoes.id, belt.id, bottle.id]))
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.selecting(otherWatch, in: replaced, items: all),
            Set([sony.id, otherWatch.id, shoes.id, belt.id, bottle.id]))
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.selecting(otherShoes, in: replaced, items: all),
            Set([sony.id, watch.id, otherShoes.id, belt.id, bottle.id]))
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.normalized(original.union([sony.id]), items: all), original)
        XCTAssertEqual(ATHLTHWorkoutGearSelectionPolicy.normalized(original, items: []), original)
    }
}

final class ProfileGearOfflineSnapshotTests: XCTestCase {
    func testPendingUsageSurvivesRelaunchAndDoesNotDuplicateMileage() throws {
        let owner = UUID(), gear = UUID(), first = UUID(), second = UUID()
        defer { ProfileGearOfflineSnapshot.remove(owner) }
        let now = Date()
        func write(_ workout: UUID) -> WorkoutGearUsageWrite {
            WorkoutGearUsageWrite(userID: owner, workoutID: workout, gearID: gear,
                workoutTitle: "Offline run", activityType: "running", source: "test",
                startedAt: now, endedAt: now, durationSeconds: 1200, distanceMeters: 5000, updatedAt: now)
        }
        var snapshot = ProfileGearOfflineSnapshot()
        snapshot.pending[first] = .init(revision: UUID(), writes: [write(first)], localIDs: [gear: UUID()])
        snapshot.pending[second] = .init(revision: UUID(), writes: [write(second)], localIDs: [gear: UUID()])
        snapshot.checkpointedWorkouts = [first, second]
        try snapshot.save(owner)
        let restored = try ProfileGearOfflineSnapshot.load(owner)
        XCTAssertEqual(restored.pending.count, 2)
        XCTAssertEqual(restored.checkpointedWorkouts, [first, second])
        let projected = restored.projectedUsage()
        XCTAssertEqual(Set(projected.map(\.id)).count, 2)
        XCTAssertEqual(projected.compactMap(\.distanceMeters).reduce(0, +), 10_000)
        var acknowledged = restored
        acknowledged.usage = projected
        acknowledged.pending.removeValue(forKey: first)
        XCTAssertEqual(acknowledged.projectedUsage().count, 2)
        // A pending clear replaces rather than duplicates the server copy.
        acknowledged.pending[first] = .init(revision: UUID(), writes: [])
        XCTAssertEqual(acknowledged.projectedUsage().map(\.workoutID), [second])
    }

    func testOfflineSnapshotRejectsForeignAccountRows() throws {
        let owner = UUID(), other = UUID(), workout = UUID()
        defer { ProfileGearOfflineSnapshot.remove(owner) }
        let now = Date()
        var snapshot = ProfileGearOfflineSnapshot()
        snapshot.pending[workout] = .init(revision: UUID(), writes: [
            WorkoutGearUsageWrite(userID: other, workoutID: workout, gearID: UUID(),
                workoutTitle: "Foreign", activityType: "running", source: "test",
                startedAt: now, endedAt: now, durationSeconds: 120, distanceMeters: nil, updatedAt: now)
        ])
        try snapshot.save(owner)
        XCTAssertThrowsError(try ProfileGearOfflineSnapshot.load(owner))
    }
}
