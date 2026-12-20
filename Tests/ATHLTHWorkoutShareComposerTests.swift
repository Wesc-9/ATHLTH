import XCTest
import UIKit
@testable import ATHLTH

final class ATHLTHWorkoutShareComposerTests: XCTestCase {
    private func runningPayload() -> ATHLTHWorkoutSharePayload {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let end = start.addingTimeInterval(1500)
        var phone = PhoneWorkout(walking: false, start: start, end: end, lastCheckpoint: end)
        phone.runEnvironment = .treadmill
        phone.accumulatedSeconds = 1500
        phone.distanceMeters = 5000
        return ATHLTHWorkoutSharePayload(workout: SocialPublishableWorkout(phoneWorkout: phone),
            averageHeartRate: 145)
    }

    func testRecordedMetricsAndOptInPulse() {
        let payload = runningPayload()
        XCTAssertEqual(payload.metrics[.duration], "25:00")
        XCTAssertEqual(payload.metrics[.distance], "5.00 km")
        XCTAssertEqual(payload.metrics[.pace], "5:00 /km")
        XCTAssertEqual(payload.metrics[.pulse], "145 bpm")
        XCTAssertTrue(payload.defaultFields.contains(.duration))
        XCTAssertFalse(payload.defaultFields.contains(.pulse))
        XCTAssertFalse(payload.defaultFields.contains(.calories))
        XCTAssertNil(payload.metrics[.exercises])
    }

    @MainActor
    func testTransparentPNGHasExactDimensionsAndClearCorner() throws {
        let payload = runningPayload()
        let data = try XCTUnwrap(ATHLTHWorkoutShareRenderer.png(payload: payload,
            selected: payload.defaultFields, format: .sticker, ink: .light))
        let cg = try XCTUnwrap(UIImage(data: data)?.cgImage)
        XCTAssertEqual(cg.width, 1320)
        XCTAssertEqual(cg.height, 768)
        XCTAssertTrue([CGImageAlphaInfo.first, .last, .premultipliedFirst, .premultipliedLast].contains(cg.alphaInfo))
        let corner = try XCTUnwrap(cg.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)))
        var pixel = [UInt8](repeating: 255, count: 4)
        let success = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.setBlendMode(.copy)
            context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        XCTAssertTrue(success)
        XCTAssertEqual(pixel[3], 0)
    }

    func testPlacementClampsAndKeepsContentWithinSafeArea() {
        let p = ATHLTHWorkoutSharePlacement(x: -2, y: 3, scale: 2)
        XCTAssertEqual(p.normalized.x, 0)
        XCTAssertEqual(p.normalized.y, 1)
        XCTAssertEqual(p.normalized.scale, 1)
        let center = p.center(canvasHeight: 640, contentHeight: 180, story: true)
        XCTAssertGreaterThanOrEqual(center.x - 163, 12)
        XCTAssertLessThanOrEqual(center.y + 90, 586)
        let fitted = ATHLTHWorkoutSharePlacement().fitted(canvasHeight: 360, contentHeight: 384, story: false)
        XCTAssertLessThan(fitted.scale, 1)
        XCTAssertLessThanOrEqual(fitted.scale * 384, 336.001)
    }

    @MainActor
    func testSquarePNGUsesSquareDimensions() throws {
        let payload = runningPayload()
        let data = try XCTUnwrap(ATHLTHWorkoutShareRenderer.png(payload: payload,
            selected: payload.defaultFields, format: .square, ink: .light))
        let cg = try XCTUnwrap(UIImage(data: data)?.cgImage)
        XCTAssertEqual(cg.width, 1080)
        XCTAssertEqual(cg.height, 1080)
    }

    @MainActor
    func testStoryPNGUsesFullStoryDimensions() throws {
        let payload = runningPayload()
        let data = try XCTUnwrap(ATHLTHWorkoutShareRenderer.png(payload: payload,
            selected: payload.defaultFields, format: .story, ink: .light))
        let cg = try XCTUnwrap(UIImage(data: data)?.cgImage)
        XCTAssertEqual(cg.width, 1080)
        XCTAssertEqual(cg.height, 1920)
    }
}

extension ATHLTHWorkoutShareComposerTests {
    func testPublishedPostFallbackNeverIncludesPrivateHealthFields() {
        let payload = ATHLTHWorkoutSharePayload(publishedWorkoutID: UUID(), title: "Run",
            artwork: "GoalRunning", metrics: [.duration: "25:00", .pulse: "145 bpm", .calories: "250 kcal"])
        XCTAssertEqual(payload.metrics[.duration], "25:00")
        XCTAssertNil(payload.metrics[.pulse])
        XCTAssertNil(payload.metrics[.calories])
    }
}

extension ATHLTHWorkoutShareComposerTests {
    @MainActor func testShareStylesAndBackgroundPreserveExportAspectRatio() throws {
        let payload = ATHLTHWorkoutSharePayload(publishedWorkoutID: UUID(), title: "Run",
            artwork: "GoalRunning", metrics: [.duration: "25:00", .distance: "5.00 km"])
        for look in ATHLTHWorkoutShareLook.allCases {
            let bytes = try XCTUnwrap(ATHLTHWorkoutShareRenderer.png(payload: payload,
                selected: payload.defaultFields, format: .story, ink: .light,
                look: look, background: .ivory, fitPhoto: true))
            let image = try XCTUnwrap(UIImage(data: bytes)?.cgImage)
            XCTAssertEqual(image.width, 1080)
            XCTAssertEqual(image.height, 1920)
        }
    }

    func testDragUsesExportPlacementLimits() {
        let start = ATHLTHWorkoutSharePlacement(x: 0.5, y: 0.5, scale: 0.75)
        let before = start.center(canvasHeight: 640, contentHeight: 200, story: true)
        let moved = start.translated(by: CGSize(width: 20, height: -50),
            canvasHeight: 640, contentHeight: 200, story: true)
        let after = moved.center(canvasHeight: 640, contentHeight: 200, story: true)
        XCTAssertEqual(after.x - before.x, 20, accuracy: 0.001)
        XCTAssertEqual(after.y - before.y, -50, accuracy: 0.001)
    }
}
