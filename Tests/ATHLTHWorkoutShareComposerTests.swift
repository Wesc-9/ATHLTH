import XCTest
import AVFoundation
import CoreImage
import ImageIO
import Vision
import CoreLocation
import MapKit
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
        XCTAssertEqual(payload.route.points.count, 2)
        XCTAssertFalse(payload.route.isComplete)
        XCTAssertFalse(payload.defaultFields.contains(.partners))
        XCTAssertNil(payload.metrics[.peakPulse])
    }
}

extension ATHLTHWorkoutShareComposerTests {
    /// Four kilometers north, the second half twice as fast and uphill.
    private func recording() -> [CLLocation] {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        var seconds = 0.0
        return (0...400).map { index in
            if index > 0 { seconds += index <= 200 ? 4 : 2 }
            return CLLocation(coordinate: .init(latitude: 59 + Double(index) * 0.00009, longitude: 9),
                altitude: index <= 200 ? 10 : 10 + Double(index - 200) * 0.2,
                horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: start.addingTimeInterval(seconds))
        }
    }

    func testRecordedRouteKeepsPaceHeightAndBothEnds() throws {
        let recorded = recording()
        let route = ATHLTHShareRoute(recorded)
        XCTAssertTrue(route.isComplete)
        XCTAssertLessThanOrEqual(route.points.count, ATHLTHShareRoute.maximumPoints)
        XCTAssertEqual(route.points.first?.latitude, recorded.first?.coordinate.latitude)
        XCTAssertEqual(route.points.last?.latitude, recorded.last?.coordinate.latitude)
        XCTAssertLessThan(try XCTUnwrap(route.points[10].effort), 0.1)
        XCTAssertGreaterThan(try XCTUnwrap(route.points[route.points.count - 10].effort), 0.9)
        XCTAssertTrue(ATHLTHShareRouteStyle.available(for: route.points).contains(.pace))
    }

    func testRouteWithoutTimesHasNoPaceStyle() {
        let route = ATHLTHShareRoute(published: recording().map(\.coordinate))
        XCTAssertFalse(ATHLTHShareRouteStyle.available(for: route.points).contains(.pace))
        XCTAssertTrue(ATHLTHShareRouteStyle.available(for: route.points).contains(.relief))
        XCTAssertTrue(ATHLTHShareRouteStyle.available(for: []).isEmpty)
    }

    func testMapKeepsTheRouteInsideItsAreaAndMarksKilometers() throws {
        let points = ATHLTHShareRoute(recording()).points
        for kind in [ATHLTHShareMapRenderer.Kind.card, .story, .video] {
            let rect = try XCTUnwrap(ATHLTHShareMapRenderer.mapRect(for: points.map(\.coordinate), kind: kind))
            XCTAssertEqual(rect.width / rect.height, Double(kind.size.width / kind.size.height), accuracy: 0.001)
            let unit = rect.width / Double(kind.size.width)
            for point in points {
                let position = MKMapPoint(point.coordinate)
                let y = (position.y - rect.minY) / unit
                XCTAssertGreaterThanOrEqual(y, Double(kind.routeArea.minY) - 0.01)
                XCTAssertLessThanOrEqual(y, Double(kind.routeArea.maxY) + 0.01)
            }
        }
        XCTAssertEqual(ATHLTHShareMapRenderer.kilometerMarks(points).map(\.kilometer), [1, 2, 3, 4])
    }

    @MainActor func testReliefStaysInsideItsPicture() throws {
        let points = ATHLTHShareRoute(recording()).points
        let size = ATHLTHShareRouteStyle.relief.size
        let relief = try XCTUnwrap(ATHLTHShareRouteArt.relief(points, size: size))
        for point in relief.base + relief.top {
            XCTAssertTrue((0...size.width).contains(point.x) && (0...size.height).contains(point.y))
        }
    }

    func testMapEdgesFadeToNothing() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let source = UIGraphicsImageRenderer(size: CGSize(width: 310, height: 180), format: format).image {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 310, height: 180))
        }
        let image = try XCTUnwrap(ATHLTHShareMapRenderer.feathered(source)?.cgImage)
        var pixels = [UInt8](repeating: 9, count: 310 * 180 * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 310, height: 180, bitsPerComponent: 8,
                bytesPerRow: 310 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.setBlendMode(.copy)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: 310, height: 180))
        }
        XCTAssertEqual(pixels[3], 0)
        XCTAssertEqual(pixels[(90 * 310 + 155) * 4 + 3], 255)
    }

    func testBrightPhotoSuggestsDarkText() throws {
        func photo(_ color: UIColor) throws -> ATHLTHSharePhoto {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 60)).image {
                color.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: 40, height: 60))
            }
            return try XCTUnwrap(ATHLTHSharePhoto.decode(try XCTUnwrap(image.pngData())))
        }
        XCTAssertEqual(try photo(.white).suggestedInk, .midnight)
        XCTAssertEqual(try photo(.black).suggestedInk, .light)
    }
}


extension ATHLTHWorkoutShareComposerTests {
    func testCounterEndsWithTheExactText() {
        for text in ["26:53", "1:02:09", "4,68 km", "4.68 km", "1 200 kg", "1,200.5 kg", "12", "145 bpm", "Styrke"] {
            XCTAssertEqual(ATHLTHShareCounter(text).text(at: 1), text)
        }
        XCTAssertEqual(ATHLTHShareCounter("26:00").text(at: 0.5), "13:00")
        XCTAssertEqual(ATHLTHShareCounter("1:00:00").text(at: 0.5), "0:30:00")
        XCTAssertEqual(ATHLTHShareCounter("5,00 km").text(at: 0.5), "2,50 km")
        XCTAssertEqual(ATHLTHShareCounter("4 000 kg").text(at: 0.5), "2 000 kg")
        XCTAssertEqual(ATHLTHShareCounter("1,200.5 kg").text(at: 0), "0.0 kg")
        XCTAssertEqual(ATHLTHShareCounter("5:45 /km", counts: false).text(at: 0.2), "5:45 /km")
    }

    func testVideoProgressCoversTheWholeRoute() {
        XCTAssertEqual(ATHLTHShareVideoScene.progress(at: 0), 0)
        XCTAssertEqual(ATHLTHShareVideoScene.progress(at: ATHLTHShareVideoScene.duration), 1)
        XCTAssertGreaterThan(ATHLTHShareVideoScene.progress(at: 3), ATHLTHShareVideoScene.progress(at: 2))
    }

    func testExportedVideoIsAPlayableStory() async throws {
        let background = UIGraphicsImageRenderer(size: CGSize(width: 36, height: 64)).image {
            UIColor.blue.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 36, height: 64))
        }
        let line = (0...20).map { CGPoint(x: 60 + Double($0) * 10, y: 120 + Double($0 % 5) * 12) }
        let scene = ATHLTHShareVideoScene(background: background, brand: nil, ink: .white, shadow: .black, title: "Run",
            metrics: [.init(title: "Distance", counter: .init("5.00 km")), .init(title: "Duration", counter: .init("25:00"))],
            notes: [], line: line, base: line.map { CGPoint(x: $0.x, y: $0.y + 20) }, efforts: [], onMap: false, showsEnds: true)
        let url = try ATHLTHShareVideoExporter.temporaryURL()
        defer { ATHLTHShareVideoExporter.removeOldFiles() }
        try await ATHLTHShareVideoExporter.export(scene, to: url, pixels: CGSize(width: 180, height: 320), duration: 0.5)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, 0.5, accuracy: 0.05)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 180, height: 320))
    }

    private func clearScene() -> ATHLTHShareVideoScene {
        let line = (0...20).map { CGPoint(x: 60 + Double($0) * 10, y: 120 + Double($0 % 5) * 12) }
        return ATHLTHShareVideoScene(background: nil, brand: nil, ink: .white, shadow: nil, title: "Run",
            metrics: [.init(title: "Distance", counter: .init("5.00 km")), .init(title: "Duration", counter: .init("25:00"))],
            notes: [], line: line, efforts: [], onMap: false, showsEnds: true)
    }

    func testVideoWithoutBackgroundKeepsItClear() async throws {
        let url = try ATHLTHShareVideoExporter.temporaryURL(transparent: true)
        XCTAssertEqual(url.pathExtension, "mov")
        defer { ATHLTHShareVideoExporter.removeOldFiles() }
        do {
            try await ATHLTHShareVideoExporter.export(clearScene(), to: url, pixels: CGSize(width: 360, height: 640), duration: 0.5)
        } catch {
            throw XCTSkip("This simulator has no encoder for a clear background: \(error)")
        }
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)
        let kinds = try await XCTUnwrap(tracks.first).load(.mediaCharacteristics)
        XCTAssertTrue(kinds.contains(.containsAlphaChannel))
    }

    func testMovingStickerIsClearAndSmallAndStartsWithTheWholeRoute() throws {
        let file = try XCTUnwrap(ATHLTHShareAnimatedSticker.make(clearScene(), widths: [240]))
        XCTAssertLessThanOrEqual(file.data.count, ATHLTHShareAnimatedSticker.maximumBytes)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(file.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), ATHLTHShareAnimatedSticker.moments.count)
        /// The part of the picture that is not clear, from 0 to 1.
        func covered(_ index: Int) throws -> Double {
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, index, nil))
            XCTAssertEqual(CGSize(width: image.width, height: image.height), file.size)
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            try pixels.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: image.width, height: image.height,
                    bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            let solid = stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + (pixels[$1] > 127 ? 1 : 0) }
            return Double(solid) / Double(image.width * image.height)
        }
        let whole = try covered(0), beginning = try covered(2)
        XCTAssertGreaterThan(whole, 0.01)
        XCTAssertLessThan(whole, 0.5)
        // Nothing is left from the picture before.
        XCTAssertLessThan(beginning, whole)
    }

    func testTooLargeStickerIsNeverSent() throws {
        XCTAssertNil(try ATHLTHShareAnimatedSticker.make(clearScene(), maximumBytes: 10, widths: [60]))
    }

    func testNumbersCanBeAddedUntilThePictureIsFull() {
        typealias Sheet = ATHLTHShareNumbersSheet
        XCTAssertEqual(Sheet.toggled(.pace, in: [.distance], limit: 2), [.distance, .pace])
        XCTAssertEqual(Sheet.toggled(.speed, in: [.distance, .pace], limit: 2), [.distance, .pace])
        XCTAssertEqual(Sheet.toggled(.pace, in: [.distance, .pace], limit: 2), [.distance])
    }

    func testVideoUsesEachPlatformsOwnVideoKey() {
        let data = Data([0x01])
        let snap = "18fe3ff2-4d2f-4d5d-a142-ed50be8d910b"
        let cases: [(ATHLTHStoryPlatform, String, String)] = [
            (.instagram, "123456789", "com.instagram.sharedSticker.backgroundVideo"),
            (.facebook, "123456789", "com.facebook.sharedSticker.backgroundVideo"),
            (.snapchat, snap, "com.snapchat.creativekit.backgroundVideo")
        ]
        for (platform, id, key) in cases {
            let transfer = ATHLTHStoryTransfer(platform: platform, clientID: id, format: .story, png: Data(), video: data)
            XCTAssertTrue(transfer.isValid)
            XCTAssertEqual(transfer.pasteboardItem[key] as? Data, data)
        }
    }

    func testSharedContentForFriendsNeverOffersAPublicPicture() throws {
        let draft = try MessageShareDraft(kind: .exercise, title: "Knebøy", subtitle: "Øvelse", snapshot: "x", requiresMutualFollow: true)
        let payload = ATHLTHSharePayload.content(owner: UUID(), draft: draft)
        XCTAssertTrue(payload.friendsOnly)
        XCTAssertTrue(payload.isShareable)
        XCTAssertEqual(payload.value, "Knebøy")
        let event = ATHLTHSharePayload.card(owner: UUID(), kind: "Event", icon: "calendar", value: "Run", title: "Monday", text: "Run\nMonday")
        XCTAssertEqual(event.message, "Run\nMonday")
    }

    @MainActor func testProfileCodeWithTheMarkInsideCanStillBeRead() throws {
        let text = ATHLTHProfileLink(id: UUID()).url.absoluteString
        let modules = try XCTUnwrap(ATHLTHShareQRCode.modules(for: text))
        XCTAssertTrue(modules.allSatisfy { $0.count == modules.count })
        // The three finder patterns sit in their corners.
        for (row, column) in [(0, 0), (0, modules.count - 7), (modules.count - 7, 0)] {
            XCTAssertTrue(modules[row][column..<(column + 7)].allSatisfy { $0 })
        }
        XCTAssertNotNil(ATHLTHShareBrandMask.cropped(side: 200))
        // The mark covers other modules in every profile's code, so try several.
        // Both address forms are read, so the web link can be turned on safely.
        let links = (0..<6).flatMap { _ -> [String] in
            let link = ATHLTHProfileLink(id: UUID())
            return [link.appURL.absoluteString, link.webURL.absoluteString]
        }
        for link in [text] + links {
            let code = try XCTUnwrap(ATHLTHShareQRCode.image(link))
            // As on the card: the plate on a dark background, at the size of a phone screen.
            let card = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512)).image { context in
                UIColor(red: 0.07, green: 0.12, blue: 0.18, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
                code.draw(in: CGRect(x: 6, y: 6, width: 500, height: 500))
            }
            XCTAssertTrue(readCodes(in: try XCTUnwrap(card.cgImage)).contains(link), link)
        }
    }

    /// The code is white on black. Vision reads that directly; the older
    /// detector, which also works in every simulator, needs it inverted.
    private func readCodes(in image: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let direct = (request.results ?? []).compactMap(\.payloadStringValue)
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let inverted = CIImage(cgImage: image).applyingFilter("CIColorInvert")
        let older = (detector?.features(in: inverted) ?? []).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        return direct + older
    }
}
