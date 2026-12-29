import SwiftUI
import UIKit

/// One colour combination of the shoe drawing.
struct ProfileGearShoePicture: Hashable, Sendable {
    struct Tint: Hashable, Sendable {
        var red: UInt8, green: UInt8, blue: UInt8

        init(_ color: Color) {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            func byte(_ value: CGFloat) -> UInt8 { UInt8((min(1, max(0, value)) * 255).rounded()) }
            self.red = byte(red)
            self.green = byte(green)
            self.blue = byte(blue)
        }

        var hex: String { String(format: "%02X%02X%02X", red, green, blue) }
    }

    let upper: Tint
    let sole: Tint?
    let middle: Tint?

    init(_ colors: ProfileGearShoeColors) {
        upper = Tint(colors.shownTint(of: .upper))
        sole = colors.ownTint(of: .sole).map { Tint($0) }
        middle = colors.ownTint(of: .middle).map { Tint($0) }
    }

    var key: String { [upper.hex, sole?.hex ?? "x", middle?.hex ?? "x"].joined(separator: "-") }

    /// The layers in one finished picture, looking just like the live drawing.
    func composed() -> UIImage? {
        let names = ProfileGearShoeArtwork.layerNames
        var layers: [(name: String, tint: Tint?)] = [(names[0], upper)]
        if let sole { layers.append((names[2], sole)) }
        if let middle { layers.append((names[3], middle)) }
        layers.append((names[1], nil))

        guard let first = UIImage(named: names[0])?.cgImage else { return nil }
        let width = first.width, height = first.height
        guard let result = Self.canvas(width, height), let target = Self.bytes(result) else { return nil }
        for layer in layers {
            guard let image = UIImage(named: layer.name)?.cgImage,
                  let canvas = Self.canvas(width, height), let source = Self.bytes(canvas) else { return nil }
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let tint = [Int(layer.tint?.red ?? 255), Int(layer.tint?.green ?? 255), Int(layer.tint?.blue ?? 255), 255]
            for pixel in stride(from: 0, to: width * height * 4, by: 4) {
                let alpha = Int(source[pixel + 3])
                guard alpha > 0 else { continue }
                for channel in 0..<4 {
                    let over = (Int(source[pixel + channel]) * tint[channel] + 127) / 255
                    let under = (Int(target[pixel + channel]) * (255 - alpha) + 127) / 255
                    target[pixel + channel] = UInt8(min(255, over + under))
                }
            }
        }
        return result.makeImage().map { UIImage(cgImage: $0) }
    }

    private static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                         bytesPerRow: width * 4, space: space,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func bytes(_ context: CGContext) -> UnsafeMutablePointer<UInt8>? {
        context.data?.assumingMemoryBound(to: UInt8.self)
    }
}

/// Finished shoe pictures. The athlete's own shoes are stored on the device
/// and read before they are shown; a new one is only made when a colour
/// changes. Other people's shoes are kept in memory.
actor ProfileGearShoePictures {
    static let shared = ProfileGearShoePictures()

    // NSCache is safe to use from any thread.
    private nonisolated(unsafe) static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    nonisolated static func ready(_ picture: ProfileGearShoePicture) -> UIImage? {
        memory.object(forKey: picture.key as NSString)
    }

    private let folder: URL
    /// A new app version may have a new drawing, so it makes its own pictures.
    private let version: String

    init(folder: URL = URL.cachesDirectory.appending(path: "GearShoes", directoryHint: .isDirectory),
         version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") {
        self.folder = folder
        self.version = version
    }

    private func file(_ picture: ProfileGearShoePicture) -> URL {
        folder.appending(path: "\(version)-\(picture.key).png", directoryHint: .notDirectory)
    }

    /// Makes the picture available in memory.
    @discardableResult
    func prepare(_ picture: ProfileGearShoePicture) -> UIImage? {
        if let image = Self.ready(picture) { return image }
        let stored = UIImage(contentsOfFile: file(picture).path)?.preparingForDisplay()
        guard let image = stored ?? picture.composed() else { return nil }
        Self.memory.setObject(image, forKey: picture.key as NSString)
        return image
    }

    /// Stores these pictures on the device and removes the ones no longer used.
    func keep(_ pictures: Set<ProfileGearShoePicture>) {
        guard !pictures.isEmpty else { return }
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        var wanted: Set<String> = []
        for picture in pictures {
            let url = file(picture)
            wanted.insert(url.lastPathComponent)
            guard let image = prepare(picture), !files.fileExists(atPath: url.path) else { continue }
            try? image.pngData()?.write(to: url, options: .atomic)
        }
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where !wanted.contains(name) {
            try? files.removeItem(at: folder.appending(path: name, directoryHint: .notDirectory))
        }
    }
}
