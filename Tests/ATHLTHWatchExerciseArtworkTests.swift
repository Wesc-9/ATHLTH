import XCTest
@testable import ATHLTH

final class ATHLTHWatchExerciseArtworkTests: XCTestCase {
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
