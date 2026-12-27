import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHSpotifyIntervalCuePolicyTests: XCTestCase {
    private let exampleID = "2TpxZ7JUBn3uw46aR7qd6V"

    func testSpotifyTrackLinkParsesWithoutQueryString() {
        XCTAssertEqual(
            ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID(
                "https://open.spotify.com/track/\(exampleID)?si=abc123"
            ),
            exampleID
        )
        XCTAssertEqual(
            ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID(
                "spotify:track:\(exampleID)"
            ),
            exampleID
        )
    }

    func testOnlyRealSpotifyTrackLinksAccepted() {
        XCTAssertNil(ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID(
            "https://open.spotify.com/playlist/\(exampleID)"
        ))
        XCTAssertNil(ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID(
            "https://notspotify.example.com/track/\(exampleID)"
        ))
        XCTAssertNil(ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID(
            "spotify:track:../../music"
        ))
    }

    func testSongOnlyStartsForActualRunningWorkSteps() {
        for phase in ["work", "interval"] {
            XCTAssertTrue(ATHLTHSpotifyIntervalCuePolicy.shouldPlay(
                phase: phase, stepIndex: 3, previouslyPlayed: [], manuallyPaused: false
            ))
        }
        for phase in ["warmup", "recovery", "cooldown", "free", nil] {
            XCTAssertFalse(ATHLTHSpotifyIntervalCuePolicy.shouldPlay(
                phase: phase, stepIndex: 3, previouslyPlayed: [], manuallyPaused: false
            ))
        }
    }

    func testDuplicateTransitionsNeverRestartTrack() {
        XCTAssertFalse(ATHLTHSpotifyIntervalCuePolicy.shouldPlay(
            phase: "work", stepIndex: 2, previouslyPlayed: [2], manuallyPaused: false
        ))
    }

    func testManualPauseSuppressesAutomaticTrackChange() {
        XCTAssertFalse(ATHLTHSpotifyIntervalCuePolicy.shouldPlay(
            phase: "work", stepIndex: 4, previouslyPlayed: [], manuallyPaused: true
        ))
    }

    func testBatchAssignsOnlySelectedStepsIncludingWarmupAndCooldown() {
        var warmup = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        warmup.phase = .warmup
        warmup.editorDragID = UUID()
        var main = warmup
        main.phase = .main
        main.editorDragID = UUID()
        var cooldown = warmup
        cooldown.phase = .cooldown
        cooldown.editorDragID = UUID()
        let track = ATHLTHSpotifyIntervalTrack(id: exampleID, title: "Song", artist: "Artist", durationMilliseconds: 240_000)
        let updated = ATHLTHSpotifyStepSongAssignment.applying(track, to: [warmup, main, cooldown], selectedIDs: [warmup.editorDragID, cooldown.editorDragID])
        XCTAssertEqual(updated.map(\.spotifyTrack), [track, nil, track])
        XCTAssertEqual(updated[1], main)
        let removed = ATHLTHSpotifyStepSongAssignment.applying(nil, to: updated, selectedIDs: [warmup.editorDragID])
        XCTAssertNil(removed[0].spotifyTrack)
        XCTAssertEqual(removed[2].spotifyTrack, track)
        XCTAssertEqual(removed.map(\.editorDragID), updated.map(\.editorDragID))
    }

    func testGeneratedSetRestsReceiveTheirOwnSongWithoutChangingExerciseSong() {
        var exercise = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        exercise.kind = .exercise
        exercise.setCount = 3
        exercise.restBetweenSetsSeconds = 90
        let track = ATHLTHSpotifyIntervalTrack(id: exampleID, title: "Rest song", artist: "Artist", durationMilliseconds: 240_000)
        let assigned = ATHLTHSpotifyStepSongAssignment.applying(track, to: [exercise], selectedIDs: [], setRestIDs: [exercise.editorDragID])
        XCTAssertNil(assigned[0].spotifyTrack)
        let expanded = assigned.expandedForExecution()
        XCTAssertEqual(expanded.count, 5)
        XCTAssertEqual(expanded.filter { $0.kind == .rest }.map(\.spotifyTrack), [track, track])
        XCTAssertTrue(expanded.filter { $0.kind == .exercise }.allSatisfy { $0.spotifyTrack == nil })
    }

    func testSectionMusicStartsOnFirstStepAndKeepsOtherOwnSongs() {
        var warmup = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        warmup.phase = .warmup
        warmup.editorDragID = UUID()
        var first = warmup
        first.phase = .main
        first.editorDragID = UUID()
        var second = first
        second.editorDragID = UUID()
        let own = ATHLTHSpotifyIntervalTrack(id: exampleID, title: "Own", artist: "Artist", durationMilliseconds: 240_000)
        let section = ATHLTHSpotifyIntervalTrack(id: exampleID, title: "Section", artist: "Artist", durationMilliseconds: 200_000)

        let withOwn = ATHLTHSpotifyStepSongAssignment.applying(own, scope: .step(second.editorDragID), to: [warmup, first, second])
        let updated = ATHLTHSpotifyStepSongAssignment.applying(section, scope: .category(.main), to: withOwn)
        XCTAssertNil(updated[0].spotifyTrack)
        XCTAssertEqual(updated[1].spotifyTrack?.startsCategory, true)
        XCTAssertEqual(updated[2].spotifyTrack, own)
        XCTAssertEqual(ATHLTHSpotifyStepSongAssignment.current(scope: .category(.main), in: updated)?.title, "Section")

        let removed = ATHLTHSpotifyStepSongAssignment.applying(nil, scope: .category(.main), to: updated)
        XCTAssertNil(removed[1].spotifyTrack)
        XCTAssertEqual(removed[2].spotifyTrack, own)

        // Choosing the section's music for one step makes it that step's own.
        let single = ATHLTHSpotifyStepSongAssignment.applying(updated[1].spotifyTrack, scope: .step(first.editorDragID), to: removed)
        XCTAssertNil(single[1].spotifyTrack?.startsCategory)
    }

    func testSharedMusicReturnsOnlyAfterAStepsOwnSong() {
        let playlist = SpotifyPlaylistReference(id: exampleID, name: "Run", uri: "spotify:playlist:\(exampleID)")
        XCTAssertNil(ATHLTHSpotifyResumePolicy.fallback(ownSongPlaying: false, section: nil, playlist: playlist, automaticEffortMusic: false))
        XCTAssertNil(ATHLTHSpotifyResumePolicy.fallback(ownSongPlaying: true, section: nil, playlist: playlist, automaticEffortMusic: true))
        XCTAssertNil(ATHLTHSpotifyResumePolicy.fallback(ownSongPlaying: true, section: nil, playlist: nil, automaticEffortMusic: false))

        let back = ATHLTHSpotifyResumePolicy.fallback(ownSongPlaying: true, section: nil, playlist: playlist, automaticEffortMusic: false)
        XCTAssertEqual(back?.stepPlaylist, playlist)
        XCTAssertEqual(back?.playlistStart, .random)

        let section = ATHLTHSpotifyIntervalTrack(id: exampleID, title: "Section", artist: "", durationMilliseconds: 0)
        XCTAssertEqual(ATHLTHSpotifyResumePolicy.fallback(ownSongPlaying: true, section: section, playlist: playlist, automaticEffortMusic: false), section)
    }

    func testRecentSongsKeepNewestFirstWithoutDuplicates() {
        var list: [ATHLTHSpotifyIntervalTrack] = []
        for index in 0..<15 {
            list = ATHLTHSpotifyRecentSongs.adding(
                ATHLTHSpotifyIntervalTrack(id: "\(index)", title: "Song", artist: "", durationMilliseconds: 0), to: list
            )
        }
        list = ATHLTHSpotifyRecentSongs.adding(list[3], to: list)
        XCTAssertEqual(list.count, ATHLTHSpotifyRecentSongs.limit)
        XCTAssertEqual(list.first?.id, "11")
        XCTAssertEqual(Set(list.map(\.id)).count, list.count)
    }

    func testStepPlaybackModeRoundTripsAndLegacyDefaultsRemainOptional() throws {
        var track = ATHLTHSpotifyIntervalTrack(id: exampleID, title: "Song", artist: "Artist", durationMilliseconds: 240_000)
        XCTAssertNil(track.stepPlaybackMode)
        for mode in ATHLTHSpotifyStepPlaybackMode.allCases {
            track.stepPlaybackMode = mode
            XCTAssertEqual(try JSONDecoder().decode(ATHLTHSpotifyIntervalTrack.self, from: JSONEncoder().encode(track)).stepPlaybackMode, mode)
        }
    }

    func testPlaylistStepSelectionPreservesSourceAndStartMode() throws {
        let playlist = SpotifyPlaylistReference(id: exampleID, name: "Training", uri: "spotify:playlist:\(exampleID)", artworkURL: nil, ownerName: nil)
        let selection = ATHLTHSpotifyIntervalTrack.playlist(playlist, start: .beginning, mode: .shuffle)
        XCTAssertTrue(selection.hasValidStepSource)
        XCTAssertEqual(selection.playbackURI, playlist.uri)
        XCTAssertEqual(selection.playlistStart, .beginning)
        XCTAssertEqual(try JSONDecoder().decode(ATHLTHSpotifyIntervalTrack.self, from: JSONEncoder().encode(selection)), selection)
        let random = ATHLTHSpotifyIntervalTrack.playlist(playlist, start: .random, mode: .repeatSong)
        XCTAssertEqual(random.playlistStart, .random)
        XCTAssertEqual(random.stepPlaybackMode, .repeatSong)
    }

    func testSongSelectionRoundTripsAndDurationIsReadable() throws {
        let track = ATHLTHSpotifyIntervalTrack(
            id: exampleID, title: "My favorite", artist: "Artist",
            durationMilliseconds: 240_000
        )
        XCTAssertEqual(track.durationLabel, "4:00")
        XCTAssertEqual(track.uri, "spotify:track:\(exampleID)")
        let restored = try JSONDecoder().decode(
            ATHLTHSpotifyIntervalTrack.self,
            from: JSONEncoder().encode(track)
        )
        XCTAssertEqual(restored, track)
    }
}
