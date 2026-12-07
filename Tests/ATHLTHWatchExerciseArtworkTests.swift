import XCTest
@testable import ATHLTH

final class ATHLTHWatchExerciseArtworkTests: XCTestCase {
    func testArtworkCacheBoundsAndAccountIsolation() {
        var cache = WatchExerciseArtworkCache()
        let owner = UUID()
        let workout = UUID()
        let exercise = UUID()
        let frame = Data(repeating: 1, count: 12_000)
        let first = WatchExerciseArtworkCache.Key(ownerID: owner, workoutID: workout,
            libraryExerciseID: exercise, expanded: true)
        cache.insert([frame, frame, frame], for: first)
        XCTAssertEqual(cache.frames(for: first)?.count, 3)
        XCTAssertNil(cache.frames(for: .init(ownerID: UUID(), workoutID: workout,
            libraryExerciseID: exercise, expanded: true)))
        XCTAssertNil(cache.frames(for: .init(ownerID: owner, workoutID: UUID(),
            libraryExerciseID: exercise, expanded: true)))
        XCTAssertNil(cache.frames(for: .init(ownerID: owner, workoutID: workout,
            libraryExerciseID: exercise, expanded: false)))
        for _ in 0..<24 {
            cache.insert([frame, frame, frame], for: .init(ownerID: owner,
                workoutID: workout, libraryExerciseID: UUID(), expanded: true))
        }
        XCTAssertLessThanOrEqual(cache.byteCount, WatchExerciseArtworkCache.maximumBytes)
        XCTAssertNil(cache.frames(for: first))
        cache.clear()
        XCTAssertEqual(cache.byteCount, 0)
    }

    func testReplyRejectsWrongRequestAndOversizeFrames() {
        let request = WatchExerciseArtworkRequest(id: UUID(), ownerID: UUID(),
            workoutID: UUID(), exerciseIndex: 0, libraryExerciseID: UUID(), expanded: false)
        let frame = Data(repeating: 1, count: 200)
        XCTAssertTrue(WatchExerciseArtworkReply(requestID: request.id, frames: [frame]).isValid(for: request))
        XCTAssertFalse(WatchExerciseArtworkReply(requestID: UUID(), frames: [frame]).isValid(for: request))
        XCTAssertFalse(WatchExerciseArtworkReply(requestID: request.id, frames: [frame, frame]).isValid(for: request))
        XCTAssertFalse(WatchExerciseArtworkReply(requestID: request.id, frames: [Data(repeating: 1, count: 12_001)]).isValid(for: request))
        XCTAssertTrue(WatchExerciseArtworkReply.unavailable(request).isValid(for: request))
    }
}
