import XCTest
import CoreLocation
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
        XCTAssertEqual(cg.height, 856)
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
    @MainActor func testEveryBackgroundPreservesExportAspectRatio() throws {
        let payload = ATHLTHWorkoutSharePayload(publishedWorkoutID: UUID(), title: "Run",
            artwork: "GoalRunning", metrics: [.duration: "25:00", .distance: "5.00 km"])
        for background in ATHLTHWorkoutShareBackground.allCases {
            let bytes = try XCTUnwrap(ATHLTHWorkoutShareRenderer.png(payload: payload,
                selected: payload.defaultFields, format: .story, ink: .light, background: background))
            let image = try XCTUnwrap(UIImage(data: bytes)?.cgImage)
            XCTAssertEqual(image.width, 1080)
            XCTAssertEqual(image.height, 1920)
        }
    }

    func testOnlyReadableInkOnPlainBackgrounds() {
        XCTAssertFalse(ATHLTHWorkoutShareInk.light.isReadable(on: .ivory))
        XCTAssertFalse(ATHLTHWorkoutShareInk.midnight.isReadable(on: .midnight))
        for ink in ATHLTHWorkoutShareInk.allCases {
            XCTAssertTrue(ink.isReadable(on: .transparent))
            XCTAssertTrue(ink.isReadable(on: .photo))
        }
    }

    func testLargestNumberComesFirst() {
        typealias Payload = ATHLTHWorkoutSharePayload
        XCTAssertEqual(Payload.ordered([.duration, .distance, .pace]), [.distance, .duration, .pace])
        XCTAssertEqual(Payload.ordered([.duration, .sets, .volume, .partners]), [.volume, .duration, .sets])
        XCTAssertTrue(Payload.ordered([]).isEmpty)
    }

    @MainActor func testBrandMaskKeepsLogoAndRemovesItsBackground() throws {
        let mask = try XCTUnwrap(ATHLTHShareBrandMask.image)
        XCTAssertEqual(mask.renderingMode, .alwaysTemplate)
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

extension ATHLTHWorkoutShareComposerTests {
    func testDirectStoryNeedsRealConfiguredPublicIDAndSupportedFormat() {
        XCTAssertNil(ATHLTHStoryPlatform.instagram.validatedID(""))
        XCTAssertNil(ATHLTHStoryPlatform.instagram.validatedID("$(ATHLTH_META_APP_ID)"))
        XCTAssertNil(ATHLTHStoryPlatform.snapchat.validatedID("$(ATHLTH_SNAP_CLIENT_ID)"))
        let unsupported = ATHLTHStoryTransfer(platform: .instagram, clientID: "123456789",
            format: .square, png: Data([0x01]))
        XCTAssertFalse(unsupported.isValid)
        XCTAssertNil(unsupported.destinationURL())
        XCTAssertTrue(unsupported.pasteboardItem.isEmpty)
    }

    func testInstagramDirectStoryAndStickerUseDifferentImageKeys() {
        let data = Data([0x01])
        let story = ATHLTHStoryTransfer(platform: .instagram, clientID: "123456789",
                                       format: .story, png: data)
        XCTAssertEqual(story.pasteboardItem["com.instagram.sharedSticker.backgroundImage"] as? Data, data)
        XCTAssertNil(story.pasteboardItem["com.instagram.sharedSticker.stickerImage"])
        let url = story.destinationURL()
        XCTAssertEqual(url?.scheme, "instagram-stories")
        XCTAssertEqual(URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "123456789")
        let sticker = ATHLTHStoryTransfer(platform: .instagram, clientID: "123456789",
                                        format: .sticker, png: data)
        XCTAssertEqual(sticker.pasteboardItem["com.instagram.sharedSticker.stickerImage"] as? Data, data)
        XCTAssertNil(sticker.pasteboardItem["com.instagram.sharedSticker.backgroundImage"])
    }

    func testFacebookStoryOpensItsOwnEditorWithTheAppID() {
        let data = Data([0x01])
        XCTAssertNil(ATHLTHStoryPlatform.facebook.validatedID("$(ATHLTH_META_APP_ID)"))
        let story = ATHLTHStoryTransfer(platform: .facebook, clientID: "123456789", format: .story, png: data)
        XCTAssertEqual(story.destinationURL()?.absoluteString, "facebook-stories://share")
        XCTAssertEqual(story.pasteboardItem["com.facebook.sharedSticker.backgroundImage"] as? Data, data)
        XCTAssertEqual(story.pasteboardItem["com.facebook.sharedSticker.appID"] as? String, "123456789")
        XCTAssertNil(story.pasteboardItem["com.facebook.sharedSticker.stickerImage"])
        let sticker = ATHLTHStoryTransfer(platform: .facebook, clientID: "123456789", format: .sticker, png: data)
        XCTAssertEqual(sticker.pasteboardItem["com.facebook.sharedSticker.stickerImage"] as? Data, data)
        XCTAssertNil(sticker.pasteboardItem["com.facebook.sharedSticker.backgroundImage"])
    }

    func testSnapStoryOpensPreviewAndStickerOpensCameraWithPasteboardScope() {
        // Exact public Staging ID used by the release/v3.3.4 iOS build.
        let id = "18fe3ff2-4d2f-4d5d-a142-ed50be8d910b"
        let data = Data([0x01])
        XCTAssertEqual(ATHLTHStoryPlatform.snapchat.validatedID(id), id)
        let story = ATHLTHStoryTransfer(platform: .snapchat, clientID: id, format: .story, png: data)
        XCTAssertEqual(story.destinationURL(changeCount: 27)?.path, "/preview/1")
        XCTAssertEqual(story.pasteboardItem["com.snapchat.creativekit.backgroundImage"] as? Data, data)
        XCTAssertEqual(story.pasteboardItem["com.snapchat.creativekit.clientID"] as? String, id)
        XCTAssertNil(story.pasteboardItem["com.snapchat.creativekit.stickerImage"])
        let queries = URLComponents(url: story.destinationURL(changeCount: 27)!, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(queries?.first(where: { $0.name == "checkcount" })?.value, "27")
        XCTAssertEqual(queries?.first(where: { $0.name == "clientId" })?.value, id)
        XCTAssertEqual(queries?.first(where: { $0.name == "appDisplayName" })?.value, "ATHLTH")
        let sticker = ATHLTHStoryTransfer(platform: .snapchat, clientID: id, format: .sticker, png: data)
        XCTAssertEqual(sticker.destinationURL()?.path, "/camera/1")
        XCTAssertNil(sticker.pasteboardItem["com.snapchat.creativekit.backgroundImage"])
        XCTAssertEqual(sticker.pasteboardItem["com.snapchat.creativekit.stickerImage"] as? Data, data)
        XCTAssertEqual(sticker.pasteboardItem["com.snapchat.creativekit.clientID"] as? String, id)
        let metadata = sticker.pasteboardItem["com.snapchat.creativekit.payloadMetadata"] as? [String: Any]
        let dimensions = metadata?["stickerMetadata"] as? [String: Any]
        XCTAssertEqual(dimensions?["widthDp"] as? Int, 200)
        XCTAssertEqual(dimensions?["heightDp"] as? Int, 120)
        let stickerQuery = URLComponents(url: sticker.destinationURL()!, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(stickerQuery?.first(where: { $0.name == "clientId" })?.value, id)
        let oversized = ATHLTHStoryTransfer(platform: .snapchat, clientID: id,
            format: .sticker, png: Data(repeating: 1, count: 1_000_001))
        XCTAssertFalse(oversized.isValid)
    }
}

extension ATHLTHWorkoutShareComposerTests {
    @MainActor
    func testDefaultPortraitExportKeepsAlphaAndDoesNotBurnInPreviewMat() throws {
        let payload = runningPayload()
        let data = try XCTUnwrap(ATHLTHWorkoutShareRenderer.png(payload: payload,
            selected: payload.defaultFields, format: .story, ink: .light))
        let cg = try XCTUnwrap(UIImage(data: data)?.cgImage)
        XCTAssertEqual(cg.width, 1080)
        XCTAssertEqual(cg.height, 1920)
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

    func testRotationIsBoundedAndFittedToCanvas() {
        let p = ATHLTHWorkoutSharePlacement(x: 1, y: 1, scale: 1, rotation: 40)
        XCTAssertEqual(p.normalized.rotation, 20)
        let fitted = p.fitted(canvasHeight: 640, contentHeight: 380, story: true)
        XCTAssertLessThan(fitted.scale, 1)
        let center = p.center(canvasHeight: 640, contentHeight: 380, story: true)
        let angle = 20.0 * Double.pi / 180
        let halfWidth = (326 * cos(angle) + 380 * sin(angle)) * Double(fitted.scale) / 2
        XCTAssertLessThanOrEqual(Double(center.x) + halfWidth, 348.01)
    }

    func testPublishedRouteIsRelativeAndContextIsOptIn() {
        let route = [CLLocationCoordinate2D(latitude: 59.0, longitude: 9.0),
                     CLLocationCoordinate2D(latitude: 59.01, longitude: 9.02)]
        let payload = ATHLTHWorkoutSharePayload(publishedWorkoutID: UUID(), title: "Run", artwork: "GoalRunning",
            metrics: [.duration: "25:00", .partners: "Friend", .peakPulse: "160 bpm"],
            publishedRoute: route)
        XCTAssertGreaterThanOrEqual(payload.routeTrace.count, 2)
        XCTAssertTrue(payload.routeTrace.allSatisfy { (0...290).contains($0.x) && (0...82).contains($0.y) })
        XCTAssertTrue(payload.fullRouteTrace.isEmpty)
        XCTAssertFalse(payload.defaultFields.contains(.partners))
        XCTAssertNil(payload.metrics[.peakPulse])
    }
}
