import Foundation
import CryptoKit
import ImageIO
import Supabase
import SwiftUI
import UIKit

private struct ATHLTHImageAccountKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

extension EnvironmentValues {
    var athlthImageAccountID: UUID? {
        get { self[ATHLTHImageAccountKey.self] }
        set { self[ATHLTHImageAccountKey.self] = newValue }
    }
}

private struct ATHLTHSizedImageRequestID: Hashable {
    let url: URL
    let accountID: UUID?
    let maxPixelSize: Int?
}

enum ATHLTHStorageImageURL {
    // image_url remains a stable object locator. Never persist expiring tokens.
    static func privateWorkoutPath(_ url: URL) -> String? {
        guard url.scheme == "https",
              url.host == SupabaseEnvironment.projectURL.host else { return nil }
        let prefix = "/storage/v1/object/public/workout-media/"
        guard url.path.hasPrefix(prefix) else { return nil }
        let path = String(url.path.dropFirst(prefix.count))
        return path.isEmpty ? nil : path
    }

    static func resolve(_ url: URL) async throws -> URL {
        guard let path = privateWorkoutPath(url) else { return url }
        return try await SupabaseEnvironment.client.storage
            .from("workout-media")
            .createSignedURL(path: path, expiresIn: 60)
    }
}

// Only explicit exercise assets enter this bounded cache. Never persist
// signed URLs, private workout media, or unrelated profile/feed images.
enum ATHLTHOfflineExerciseArtworkPolicy {
    static func isEligible(_ url: URL) -> Bool {
        url.scheme == "https" && url.host != nil && url.user == nil && url.password == nil &&
        url.query == nil && url.fragment == nil && ATHLTHStorageImageURL.privateWorkoutPath(url) == nil
    }

    static func key(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

actor ATHLTHOfflineExerciseArtworkCache {
    static let shared = ATHLTHOfflineExerciseArtworkCache()
    private var inFlight = Set<String>()
    private let byteBudget = 80 * 1024 * 1024

    private func directory(_ owner: UUID) throws -> URL {
        let root = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
        return root.appendingPathComponent("ATHLTHOfflineExerciseArtwork", isDirectory: true)
            .appendingPathComponent(owner.uuidString, isDirectory: true)
    }

    func cachedURL(_ source: URL, owner: UUID) -> URL? {
        guard ATHLTHOfflineExerciseArtworkPolicy.isEligible(source),
              let root = try? directory(owner) else { return nil }
        let file = root.appendingPathComponent(ATHLTHOfflineExerciseArtworkPolicy.key(source) + ".png")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    func prepare(_ source: URL, owner: UUID) async {
        guard ATHLTHOfflineExerciseArtworkPolicy.isEligible(source),
              cachedURL(source, owner: owner) == nil else { return }
        let key = owner.uuidString + "|" + ATHLTHOfflineExerciseArtworkPolicy.key(source)
        guard inFlight.insert(key).inserted else { return }
        defer { inFlight.remove(key) }
        do {
            let request = URLRequest(url: source, timeoutInterval: 15)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled,
                  let response = response as? HTTPURLResponse, response.statusCode == 200,
                  let finalURL = response.url, ATHLTHOfflineExerciseArtworkPolicy.isEligible(finalURL),
                  data.count <= 5_000_000,
                  let input = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 768,
                    kCGImageSourceCreateThumbnailWithTransform: true
                  ] as CFDictionary) else { return }
            let output = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(output as CFMutableData, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(encoder, image, nil)
            guard CGImageDestinationFinalize(encoder), output.length <= 2_000_000, !Task.isCancelled else { return }
            let root = try directory(owner)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            let file = root.appendingPathComponent(ATHLTHOfflineExerciseArtworkPolicy.key(source) + ".png")
            try (output as Data).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            prune(root)
        } catch { /* Optional artwork must never block training. */ }
    }

    private func prune(_ root: URL) {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys)) else { return }
        let entries = files.compactMap { file -> (URL, Int, Date)? in
            guard file.pathExtension == "png", let values = try? file.resourceValues(forKeys: keys),
                  let size = values.fileSize else { return nil }
            return (file, size, values.contentModificationDate ?? .distantPast)
        }.sorted { $0.2 < $1.2 }
        var size = entries.reduce(0) { $0 + $1.1 }
        for entry in entries where size > byteBudget {
            if (try? FileManager.default.removeItem(at: entry.0)) != nil { size -= entry.1 }
        }
    }
}

private struct ATHLTHPreparedStorageImage:
    @unchecked Sendable {
    let image: UIImage
}

// Serialize expensive bitmap decoding off the main actor. Cancelled
// scrolling cells skip decoding when their queued request reaches the actor.
private actor ATHLTHStorageImageDecodeQueue {
    static let shared = ATHLTHStorageImageDecodeQueue()
    func decode(_ data: Data, maxPixelSize: Int) -> ATHLTHPreparedStorageImage? {
        guard !Task.isCancelled else { return nil }
        return ATHLTHStorageImageDecoder.decode(data, maxPixelSize: maxPixelSize)
    }
}

private enum ATHLTHStorageImageDecoder {
    static func decode(
        _ data: Data,
        maxPixelSize: Int
    ) -> ATHLTHPreparedStorageImage? {
        guard !Task.isCancelled, let source =
                CGImageSourceCreateWithData(
                    data as CFData,
                    [kCGImageSourceShouldCache: false] as CFDictionary
                )
        else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize:
                max(maxPixelSize, 64),
            kCGImageSourceShouldCacheImmediately: true
        ]

        guard let cgImage =
                CGImageSourceCreateThumbnailAtIndex(
                    source,
                    0,
                    options as CFDictionary
                )
        else {
            return nil
        }

        return ATHLTHPreparedStorageImage(
            image: UIImage(cgImage: cgImage)
        )
    }
}

@MainActor
final class ATHLTHSizedStorageImageCache {
    static let shared =
        ATHLTHSizedStorageImageCache()

    private let images =
        NSCache<NSString, UIImage>()
    private(set) var generation: UInt64 = 0

    func clear() {
        generation &+= 1
        images.removeAllObjects()
    }

    private init() {
        images.countLimit = 96
        images.totalCostLimit =
            20 * 1_024 * 1_024
    }

    func applyResourcePolicy(_ policy: ATHLTHSystemResourcePolicy) {
        images.countLimit = policy == .normal ? 96 : 24
        images.totalCostLimit = policy.storageImageBudget
        if policy == .critical { clear() }
    }

    func image(
        for key: String
    ) -> UIImage? {
        images.object(
            forKey: key as NSString
        )
    }

    func store(
        _ image: UIImage,
        for key: String
    ) {
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height }
            ?? Int(image.size.width * image.size.height * image.scale * image.scale * 4)

        images.setObject(
            image,
            forKey: key as NSString,
            cost: cost
        )
    }
}

// Use the same phase API as AsyncImage while authorizing private Storage images.
// Callers showing small artwork can opt into downsampling so a 40–100 pt avatar
// never decodes a multi-megapixel original into memory.
struct ATHLTHStorageImage<Content: View>: View {
    @Environment(\.athlthImageAccountID) private var accountID

    let url: URL?
    let maxPixelSize: Int?
    let offlineExerciseArtwork: Bool
    @ViewBuilder let content:
        (AsyncImagePhase) -> Content

    @State private var resolvedURL: URL?
    @State private var resolutionError: Error?
    @State private var resolvedRequest: ATHLTHSizedImageRequestID?

    private var requestID: ATHLTHSizedImageRequestID? {
        url.map {
            ATHLTHSizedImageRequestID(url: $0, accountID: accountID, maxPixelSize: maxPixelSize)
        }
    }
    @State private var sizedImage: UIImage?

    /// Only public pictures and the app's own files are kept in memory.
    private static func mayCache(_ url: URL) -> Bool {
        ATHLTHStorageImageURL.privateWorkoutPath(url) == nil && (!url.isFileURL ||
            url.standardizedFileURL.path.hasPrefix(Bundle.main.bundleURL.path + "/"))
    }

    private static func cacheKey(_ url: URL, account: UUID?, maxPixelSize: Int) -> String {
        [account?.uuidString ?? "anonymous", String(maxPixelSize), url.absoluteString].joined(separator: "|")
    }

    /// Already downloaded: shown in the first frame. Otherwise every row that
    /// scrolls into view is drawn twice, first empty and then with its picture.
    private var remembered: UIImage? {
        guard let url, let maxPixelSize, Self.mayCache(url) else { return nil }
        return ATHLTHSizedStorageImageCache.shared.image(
            for: Self.cacheKey(url, account: accountID, maxPixelSize: maxPixelSize))
    }

    init(
        url: URL?,
        maxPixelSize: Int? = nil,
        offlineExerciseArtwork: Bool = false,
        @ViewBuilder content:
            @escaping (AsyncImagePhase) -> Content
    ) {
        self.url = url
        self.maxPixelSize = maxPixelSize
        self.offlineExerciseArtwork = offlineExerciseArtwork
        self.content = content
    }

    var body: some View {
        Group {
            if resolvedRequest == requestID, let sizedImage {
                content(.success(Image(uiImage: sizedImage)))
            } else if let remembered {
                content(.success(Image(uiImage: remembered)))
            } else if let maxPixelSize {
                sizedContent(
                    maxPixelSize:
                        maxPixelSize
                )
            } else if resolvedRequest == requestID, let resolutionError {
                content(
                    .failure(
                        resolutionError
                    )
                )
            } else {
                AsyncImage(
                    url:
                        resolvedRequest == requestID ? resolvedURL : nil,
                    content: content
                )
                .id(requestID)
            }
        }
        .task(id: requestID) {
            await loadImage()
        }
    }

    @ViewBuilder
    private func sizedContent(
        maxPixelSize: Int
    ) -> some View {
        if resolvedRequest == requestID, let resolutionError {
            content(
                .failure(
                    resolutionError
                )
            )
        } else if resolvedRequest == requestID,
                  let sizedImage {
            content(
                .success(
                    Image(
                        uiImage:
                            sizedImage
                    )
                )
            )
        } else {
            content(.empty)
        }
    }

    @MainActor
    private func loadImage()
        async {
        let requested = requestID
        // Private and mutable local media must be resolved again on remount.
        // Do not retain an expired signed URL or skip its authorization check.
        if let url, !url.isFileURL,
           ATHLTHStorageImageURL.privateWorkoutPath(url) == nil,
           resolvedRequest == requested, resolutionError == nil,
           (sizedImage != nil || resolvedURL != nil) { return }
        resolvedURL = nil
        resolutionError = nil
        resolvedRequest = nil
        sizedImage = nil

        guard let url, let requested else { return }

        // Public thumbnails can be served immediately from memory, without
        // resolving a URL or starting a download. Private media remains uncached.
        let isPrivate = ATHLTHStorageImageURL.privateWorkoutPath(url) != nil
        // Only immutable, app-bundled files may share decoded thumbnails.
        let canCache = Self.mayCache(url)
        let cacheGeneration = ATHLTHSizedStorageImageCache.shared.generation
        let cacheKey: String? = maxPixelSize.map {
            Self.cacheKey(url, account: accountID, maxPixelSize: $0)
        }
        if canCache,
           let cacheKey,
           let cached = ATHLTHSizedStorageImageCache.shared.image(for: cacheKey) {
            resolvedRequest = requested
            sizedImage = cached
            return
        }

        do {
            if offlineExerciseArtwork, let owner = accountID,
               let local = await ATHLTHOfflineExerciseArtworkCache.shared.cachedURL(url, owner: owner) {
                let data = try? await Task.detached(priority: .utility) {
                    try Data(contentsOf: local, options: .mappedIfSafe)
                }.value
                if let data, let prepared = await ATHLTHStorageImageDecodeQueue.shared.decode(data, maxPixelSize: maxPixelSize ?? 768) {
                    guard !Task.isCancelled, requestID == requested else { return }
                    resolvedRequest = requested
                    sizedImage = prepared.image
                    if canCache, let cacheKey, ATHLTHSizedStorageImageCache.shared.generation == cacheGeneration {
                        ATHLTHSizedStorageImageCache.shared.store(prepared.image, for: cacheKey)
                    }
                    return
                }
            }
            if !url.isFileURL && !ATHLTHNetworkAvailability.permitsNetworkAttempt {
                throw URLError(.notConnectedToInternet)
            }
            let resolved =
                try await ATHLTHStorageImageURL
                    .resolve(url)

            guard !Task.isCancelled, requestID == requested else { return }

            guard let maxPixelSize else {
                resolvedRequest = requested
                resolvedURL =
                    resolved
                return
            }

            let data: Data
            if resolved.isFileURL {
                data = try await Task.detached(priority: .utility) {
                    try Data(contentsOf: resolved, options: .mappedIfSafe)
                }.value
            } else {
                var request =
                    URLRequest(
                        url: resolved
                    )
                if isPrivate {
                    request.cachePolicy =
                        .reloadIgnoringLocalCacheData
                }

                let response =
                    try await URLSession
                        .shared
                        .data(
                            for: request
                        )
                if let http = response.1 as? HTTPURLResponse,
                   !(200...299).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                data = response.0
            }

            guard !Task.isCancelled, requestID == requested else { return }
            let prepared = await ATHLTHStorageImageDecodeQueue.shared.decode(
                data, maxPixelSize: maxPixelSize
            )

            guard !Task.isCancelled, requestID == requested else { return }
            guard let prepared else { throw URLError(.cannotDecodeContentData) }

            if canCache, let cacheKey,
               ATHLTHSizedStorageImageCache.shared.generation == cacheGeneration {
                ATHLTHSizedStorageImageCache.shared.store(
                    prepared.image,
                    for: cacheKey
                )
            }

            resolvedRequest = requested
            sizedImage = prepared.image
        } catch {
            guard !Task.isCancelled, requestID == requested else { return }
            resolvedRequest = requested
            resolutionError = error
        }
    }
}
