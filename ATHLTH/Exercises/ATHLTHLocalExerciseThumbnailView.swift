import Foundation
import CryptoKit
import ImageIO
import SwiftUI
import UIKit

enum ATHLTHExerciseThumbnailSizing {
    static func pixels(points: CGFloat, scale: CGFloat) -> Int {
        guard points.isFinite, scale.isFinite, points > 0, scale > 0 else { return 64 }
        let requested = min(640, max(64, points * scale))
        return min(640, Int(ceil(requested / 32)) * 32)
    }
}

struct ATHLTHPreparedExerciseThumbnail: @unchecked Sendable {
    let image: UIImage
}

/// Background downsampling for bundled RepDB and personal exercise photos.
/// Do not open full-resolution files synchronously in every scrolling cell.
actor ATHLTHLocalExerciseThumbnailLoader {
    static let shared = ATHLTHLocalExerciseThumbnailLoader()
    private static let bundlePathPrefix = Bundle.main.bundleURL.path + "/"

    private let thumbnails: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 240
        cache.totalCostLimit = 24 * 1_024 * 1_024
        return cache
    }()

    // Persist only immutable bundled artwork. Personal photos remain memory-only.
    private lazy var diskDirectory: URL? = {
        guard let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        let directory = root.appendingPathComponent("ExerciseThumbnails-v1-" + version + "-2", isDirectory: true)
        if let siblings = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            for sibling in siblings where sibling.lastPathComponent.hasPrefix("ExerciseThumbnails-v1-") && sibling != directory {
                try? FileManager.default.removeItem(at: sibling)
            }
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()
    private var diskWrites = 0
    private var diskWritePending = false

    private func persistThumbnail(_ prepared: ATHLTHPreparedExerciseThumbnail, at url: URL) async {
        defer { diskWritePending = false }
        let wrote = await Task.detached(priority: .background) {
            guard let data = prepared.image.jpegData(compressionQuality: 0.92) else { return false }
            return (try? data.write(to: url, options: .atomic)) != nil
        }.value
        if wrote {
            diskWrites += 1
            if diskWrites % 16 == 1, let directory = diskDirectory {
                // Keep the writer reserved while pruning, but release the
                // loader actor so visible cells can decode during the scan.
                await Task.detached(priority: .background) {
                    Self.trimDiskCache(in: directory)
                }.value
            }
        }
    }

    private func diskURL(path: String, pixels: Int) -> URL? {
        let relative = String(path.dropFirst(Self.bundlePathPrefix.count))
        let digest = SHA256.hash(data: Data("\(relative)|\(pixels)".utf8))
        return diskDirectory?.appendingPathComponent(digest.map { String(format: "%02x", $0) }.joined() + ".jpg")
    }

    private static func trimDiskCache(in directory: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory,
                  includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        let records = files.compactMap { url -> (URL, Int, Date)? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize else { return nil }
            return (url, size, values.contentModificationDate ?? .distantPast)
        }.sorted { $0.2 < $1.2 }
        var total = records.reduce(0) { $0 + $1.1 }
        for record in records where total > 48 * 1_024 * 1_024 {
            if (try? FileManager.default.removeItem(at: record.0)) != nil { total -= record.1 }
        }
    }

    func clearCache() {
        thumbnails.removeAllObjects()
    }

    func applyResourcePolicy(_ policy: ATHLTHSystemResourcePolicy) {
        thumbnails.countLimit = policy == .normal ? 240 : 100
        thumbnails.totalCostLimit = policy.exerciseThumbnailBudget
        if policy == .critical { clearCache() }
    }

    func thumbnail(for url: URL, maxPixels: Int) -> ATHLTHPreparedExerciseThumbnail? {
        guard url.isFileURL, !Task.isCancelled else { return nil }
        let pixels = max(64, min(maxPixels, 640))
        // Bundled RepDB media is immutable for the process lifetime. Avoid
        // repeated filesystem metadata queries for every cached scrolling row.
        let path = url.path
        let bundled = path.hasPrefix(Self.bundlePathPrefix)
        let revision: TimeInterval
        if bundled {
            revision = 0
        } else {
            let metadata = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            revision = metadata?.contentModificationDate?.timeIntervalSince1970 ?? 0
        }
        let key = "\(path)|\(pixels)|\(revision)" as NSString
        if let cached = thumbnails.object(forKey: key) {
            return ATHLTHPreparedExerciseThumbnail(image: cached)
        }

        guard !Task.isCancelled else { return nil }
        let persisted = bundled ? diskURL(path: path, pixels: pixels) : nil
        let cachedFile = persisted.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        let signpost = ATHLTHPerformance.begin("ExerciseThumbnailDecode")
        defer { ATHLTHPerformance.end("ExerciseThumbnailDecode", id: signpost) }
        // Construct the non-Sendable CoreFoundation option dictionaries
        // inside each synchronous decode instead of capturing them across
        // the actor's local closure boundary.
        func decode(_ file: URL) -> CGImage? {
            let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
            guard !Task.isCancelled,
                  let source = CGImageSourceCreateWithURL(file as CFURL, sourceOptions)
            else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
                kCGImageSourceShouldCacheImmediately: true
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        // Distinguish a corrupt disk entry from a successful source fallback.
        // Otherwise a broken cache file is reopened on every memory-cache miss.
        let diskThumbnail = cachedFile.flatMap { decode($0) }
        guard !Task.isCancelled else { return nil }
        if diskThumbnail == nil, let cachedFile {
            try? FileManager.default.removeItem(at: cachedFile)
        }
        guard let thumbnail = diskThumbnail ?? decode(url) else { return nil }

        guard !Task.isCancelled else { return nil }
        // Cache the already decoded display-size bitmap; do not encode
        // PNG and decode it again in the scrolling row.
        let image = UIImage(cgImage: thumbnail)
        let cost = thumbnail.bytesPerRow * thumbnail.height
        thumbnails.setObject(image, forKey: key, cost: cost)
        // Do not encode and write on the visible-cell decode path.
        // Disk caching is best-effort and bounded to one pending write.
        if let persisted, diskThumbnail == nil, !Task.isCancelled,
           ATHLTHSystemResourcePolicy.current.allowsOptionalPreparation,
           !diskWritePending {
            diskWritePending = true
            let prepared = ATHLTHPreparedExerciseThumbnail(image: image)
            Task(priority: .background) {
                await persistThumbnail(prepared, at: persisted)
            }
        }
        return ATHLTHPreparedExerciseThumbnail(image: image)
    }
}

/// Visible rows load a small thumbnail only when SwiftUI materializes them.
/// Tasks are cancelled if a cell disappears while the athlete scrolls rapidly.
struct ATHLTHLocalExerciseThumbnailView: View {
    let url: URL
    let size: CGFloat
    let fallbackSymbol: String
    var fitsImage: Bool = false

    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: UIImage?
    @State private var loadedRequest: Request?

    private struct Request: Hashable {
        let url: URL
        let pixels: Int
    }

    var body: some View {
        let request = Request(url: url, pixels: ATHLTHExerciseThumbnailSizing.pixels(
            points: size, scale: displayScale))
        Group {
            if let thumbnail, loadedRequest == request {
                Image(uiImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: fitsImage ? .fit : .fill)
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.28))
                    .foregroundStyle(ATHLTHTheme.accent)
                    .frame(width: size, height: size)
            }
        }
        .task(id: request) {
            if loadedRequest == request, thumbnail != nil { return }
            guard let prepared = await ATHLTHLocalExerciseThumbnailLoader.shared
                .thumbnail(for: request.url, maxPixels: request.pixels),
                  !Task.isCancelled else { return }
            thumbnail = prepared.image
            loadedRequest = request
        }
    }
}
