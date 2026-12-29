import Foundation

/// Music controlled by an answer. Uses the same Spotify connection as the
/// buttons in a workout.
@MainActor
enum ATHLTHMotionMusic {
    static weak var player: SpotifyPlaybackStore?
    static weak var settings: AppSettingsStore?
    /// The playlist chosen for the workout that was started last.
    static var workoutPlaylist: SpotifyPlaylistReference?

    /// Nil when it cannot be known, for example before Spotify has answered.
    static var isPlaying: Bool? {
        guard let player, player.isConfigured, player.isConnected else { return nil }
        return player.isPlaying
    }

    /// A question about music is only asked when music can be controlled.
    static var isAvailable: Bool {
        guard let player else { return false }
        return player.isConfigured && player.isConnected
    }

    /// Asks Spotify first, so nobody is offered music that already plays.
    static func canAsk(_ question: ATHLTHCoachQuestion) async -> Bool {
        guard question.isAboutMusic else { return true }
        guard isAvailable, let player else { return false }
        await player.handleIPhoneAudioDockCommand(.requestState)
        return question.isUseful(musicIsPlaying: isPlaying)
    }

    static func perform(_ action: ATHLTHCoachQuestion.Action) {
        guard let player else { return }
        Task { @MainActor in
            switch action {
            case .startMusic:
                if let playlist = workoutPlaylist, let settings {
                    await player.startLinkedPlaylist(playlist, settings: settings, respectGlobalAutoplay: false)
                } else {
                    await player.handleIPhoneAudioDockCommand(.resume)
                }
            case .stopMusic:
                await player.handleIPhoneAudioDockCommand(.pause)
            case .nextSong:
                await player.handleIPhoneAudioDockCommand(.next)
            default:
                break
            }
        }
    }
}
