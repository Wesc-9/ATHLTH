import ImageIO
import UIKit
import UniformTypeIdentifiers

/// The same moving route and numbers as an animated picture without a
/// background. Snapchat takes one as a sticker, on top of the athlete's own snap.
enum ATHLTHShareAnimatedSticker {
    struct File: Sendable {
        let data: Data
        let size: CGSize
    }

    struct Moment: Sendable {
        let time: Double
        let delay: Double
    }

    /// Snapchat's limit for a sticker.
    static let maximumBytes = 1_000_000
    private static let step = 0.1

    /// The finished picture comes first and is held. An app that shows only
    /// the first picture still shows the whole workout.
    static var moments: [Moment] {
        var result = [Moment(time: ATHLTHShareVideoScene.duration, delay: 1.8)]
        for time in stride(from: 0.5, through: 4.9, by: step) { result.append(Moment(time: time, delay: step)) }
        return result
    }

    /// The largest version that is small enough, or nil. Away from the main thread.
    nonisolated static func make(_ scene: ATHLTHShareVideoScene, maximumBytes: Int = ATHLTHShareAnimatedSticker.maximumBytes,
                                 widths: [Int] = [480, 400, 320, 250, 190]) throws -> File? {
        let region = scene.contentBounds
        guard region.width > 0, region.height > 0 else { return nil }
        for width in widths {
            let size = CGSize(width: width, height: max(1, Int((CGFloat(width) * region.height / region.width).rounded())))
            guard let data = try encoded(scene, region: region, size: size) else { return nil }
            if data.count <= maximumBytes { return File(data: data, size: size) }
        }
        return nil
    }

    nonisolated private static func encoded(_ scene: ATHLTHShareVideoScene, region: CGRect, size: CGSize) throws -> Data? {
        let moments = self.moments
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, moments.count, nil) else { return nil }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        for moment in moments {
            try Task.checkCancellation()
            let added = autoreleasepool { () -> Bool in
                guard let image = frame(scene, at: moment.time, region: region, size: size) else { return false }
                CGImageDestinationAddImage(destination, image, [
                    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: moment.delay,
                                                    kCGImagePropertyGIFUnclampedDelayTime: moment.delay]
                ] as CFDictionary)
                return true
            }
            guard added else { return nil }
        }
        guard CGImageDestinationFinalize(destination) else { return nil }
        return clearingEachFrame(data as Data)
    }

    nonisolated static func frame(_ scene: ATHLTHShareVideoScene, at time: Double, region: CGRect, size: CGSize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        return pixels.withUnsafeMutableBytes { bytes -> CGImage? in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let scale = size.width / region.width
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: -region.minX, y: -region.minY)
            scene.draw(in: context, at: time)
            // This format has clear or solid, and nothing between. Without this
            // the soft edges of the letters turn dark.
            for index in stride(from: 0, to: width * height * 4, by: 4) {
                let alpha = Int(bytes[index + 3])
                if alpha < 112 {
                    for channel in 0..<4 { bytes[index + channel] = 0 }
                } else if alpha < 255 {
                    for channel in 0..<3 { bytes[index + channel] = UInt8(min(255, Int(bytes[index + channel]) * 255 / alpha)) }
                    bytes[index + 3] = 255
                }
            }
            return context.makeImage()
        }
    }

    /// Each picture is removed before the next. Otherwise the numbers are
    /// written on top of each other where the background is clear.
    nonisolated static func clearingEachFrame(_ data: Data) -> Data {
        var bytes = [UInt8](data)
        guard bytes.count > 13, bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46 else { return data }
        func table(_ flags: UInt8) -> Int { flags & 0x80 == 0 ? 0 : 3 << (Int(flags & 0x07) + 1) }
        var index = 13 + table(bytes[10])
        /// Past a chain of blocks that each begin with their own length.
        func skipBlocks(from start: Int) -> Int {
            var position = start
            while position < bytes.count, bytes[position] != 0 { position += Int(bytes[position]) + 1 }
            return position + 1
        }
        while index + 1 < bytes.count {
            if bytes[index] == 0x21 {
                if bytes[index + 1] == 0xF9, index + 3 < bytes.count {
                    bytes[index + 3] = (bytes[index + 3] & 0xE3) | (2 << 2)
                }
                index = skipBlocks(from: index + 2)
            } else if bytes[index] == 0x2C, index + 9 < bytes.count {
                index = skipBlocks(from: index + 10 + table(bytes[index + 9]) + 1)
            } else {
                break
            }
        }
        return Data(bytes)
    }
}
