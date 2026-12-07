import Foundation
import UIKit

/// Resolve only approved bundled library images. Personal photos and remote
/// media stay on the phone; no arbitrary file paths are accepted from Watch.
@MainActor
enum ATHLTHWatchExerciseArtwork {
    static func prepare(entry: ExerciseLibraryEntry,
                        request: WatchExerciseArtworkRequest) async -> WatchExerciseArtworkReply {
        let urls = [entry.imageStartURL ?? entry.exercise.imageURL,
                    ExerciseLibraryStore.originalArtworkMiddleURL(for: entry),
                    entry.imagePeakURL]
        let root = Bundle.main.bundleURL.resolvingSymlinksInPath().path + "/"
        var seen = Set<URL>()
        var frames: [Data] = []
        for url in urls.compactMap({ $0 }) {
            guard !Task.isCancelled else { return .unavailable(request) }
            guard url.isFileURL,
                  url.resolvingSymlinksInPath().path.hasPrefix(root),
                  seen.insert(url).inserted else { continue }
            guard let prepared = await ATHLTHLocalExerciseThumbnailLoader.shared.thumbnail(
                for: url, maxPixels: request.expanded ? 320 : 96
            ) else { continue }
            // Keep all three frames within a small WatchConnectivity reply.
            // Preserve the whole image and step order, never crop the pose.
            for quality: CGFloat in [0.78, 0.60, 0.42, 0.28] {
                if let data = prepared.image.jpegData(compressionQuality: quality),
                   data.count <= WatchExerciseArtworkReply.maximumFrameBytes {
                    frames.append(data)
                    break
                }
            }
            if !request.expanded && !frames.isEmpty { break }
        }
        return .init(requestID: request.id, frames: frames)
    }
}
