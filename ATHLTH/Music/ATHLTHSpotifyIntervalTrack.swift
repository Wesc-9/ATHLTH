import Foundation

enum ATHLTHSpotifyStepPlaybackMode: String, Codable, Hashable, CaseIterable, Identifiable {
    case continueInOrder, repeatSong, shuffle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .continueInOrder: return ATHLTHLocalization.choose(english: "Continue in order", norwegian: "Spill videre i rekkefølge")
        case .repeatSong: return ATHLTHLocalization.choose(english: "Repeat during step", norwegian: "Gjenta sangen i deløkten")
        case .shuffle: return ATHLTHLocalization.choose(english: "Continue shuffled", norwegian: "Spill videre tilfeldig")
        }
    }
}

enum ATHLTHSpotifyPlaylistStart: String, Codable, Hashable, CaseIterable, Identifiable {
    case beginning, random
    var id: String { rawValue }
    var title: String {
        switch self {
        case .beginning: return ATHLTHLocalization.choose(english: "From beginning", norwegian: "Fra begynnelsen")
        case .random: return ATHLTHLocalization.choose(english: "Random start", norwegian: "Tilfeldig start")
        }
    }
}

/// An optional, athlete-chosen Spotify track for timed running efforts.
/// A workout with no selection behaves exactly as it did before.
struct ATHLTHSpotifyIntervalTrack: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var artist: String
    var durationMilliseconds: Int
    /// Absent in all existing workouts; never enables automation by default.
    var smartProfile: ATHLTHSpotifyMusicProfile? = nil
    /// Optional for backward compatibility with saved songs.
    var stepPlaybackMode: ATHLTHSpotifyStepPlaybackMode? = nil
    var stepPlaylist: SpotifyPlaylistReference? = nil
    var playlistStart: ATHLTHSpotifyPlaylistStart? = nil
    var artworkURL: URL? = nil
    /// Chosen for a whole section; stored on the section's first step.
    var startsCategory: Bool? = nil

    var playbackURI: String { stepPlaylist?.uri ?? uri }
    var isStepPlaylist: Bool { stepPlaylist != nil }
    var hasValidStepSource: Bool {
        if let playlist = stepPlaylist {
            return playlist.id == id && playlist.uri == "spotify:playlist:\(id)" && ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID("spotify:track:\(id)") != nil
        }
        return ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID(uri) != nil
    }
    var playbackModeTitle: String {
        let mode = stepPlaybackMode ?? .continueInOrder
        return isStepPlaylist && mode == .repeatSong ? ATHLTHLocalization.choose(english: "Repeat playlist", norwegian: "Gjenta spillelisten") : mode.title
    }
    static func playlist(_ source: SpotifyPlaylistReference, start: ATHLTHSpotifyPlaylistStart = .beginning, mode: ATHLTHSpotifyStepPlaybackMode = .continueInOrder) -> Self {
        var selection = Self(id: source.id, title: source.name, artist: source.ownerName ?? "", durationMilliseconds: 0)
        selection.stepPlaylist = source
        selection.playlistStart = start
        selection.stepPlaybackMode = mode
        return selection
    }

    var uri: String { "spotify:track:\(id)" }
    var durationLabel: String {
        guard durationMilliseconds > 0 else { return "—" }
        let seconds = max(0, durationMilliseconds / 1_000)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Presentation and routing only. Audio Coach / the running engine own all
/// clocks, cue timing, and recording. The music choice can never block them.
enum ATHLTHSpotifyIntervalCuePolicy {
    static func isEffort(_ phase: String?) -> Bool {
        phase == "work" || phase == "interval"
    }

    static func validSpotifyTrackID(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let identifier: String
        if value.hasPrefix("spotify:track:") {
            identifier = String(value.dropFirst("spotify:track:".count))
        } else if let components = URLComponents(string: value),
                  components.scheme == "https",
                  components.host == "open.spotify.com",
                  let path = components.path.split(separator: "/").last,
                  components.path.split(separator: "/").contains("track") {
            identifier = String(path)
        } else {
            return nil
        }
        let characters = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        guard identifier.count == 22,
              identifier.unicodeScalars.allSatisfy({ characters.contains($0) })
        else { return nil }
        return identifier
    }

    static func shouldPlay(
        phase: String?,
        stepIndex: Int,
        previouslyPlayed: Set<Int>,
        manuallyPaused: Bool
    ) -> Bool {
        !manuallyPaused && stepIndex >= 0 && isEffort(phase)
            && !previouslyPlayed.contains(stepIndex)
    }
}

/// What returns after one step's own music, at the next step without any.
enum ATHLTHSpotifyResumePolicy {
    static func fallback(
        ownSongPlaying: Bool,
        section: ATHLTHSpotifyIntervalTrack?,
        playlist: SpotifyPlaylistReference?,
        automaticEffortMusic: Bool
    ) -> ATHLTHSpotifyIntervalTrack? {
        guard ownSongPlaying, !automaticEffortMusic else { return nil }
        guard var back = section else {
            return playlist.map { .playlist($0, start: .random) }
        }
        // A random start avoids hearing the same opening song after every step.
        if back.isStepPlaylist { back.playlistStart = .random }
        return back
    }
}
