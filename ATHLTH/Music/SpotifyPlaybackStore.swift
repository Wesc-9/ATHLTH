import CryptoKit
import Foundation
import Security
import UIKit
@preconcurrency import AuthenticationServices
@preconcurrency import SpotifyiOS

struct SpotifyPlaylistReference: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var uri: String
    var artworkURL: URL?
    var ownerName: String?
}

/// Autoplay belongs to a specific workout request, not to a remembered
/// playlist or to an App Remote reconnection. Kept independent of the SDK
/// so pause, finish and delayed authorization can be regression-tested.
/// An iPhone App Remote request cannot switch Spotify playback to a
/// Watch headset. Watch-owned workouts must never issue this request,
/// otherwise Spotify Connect may resume on the athlete's last speaker.
enum ATHLTHSpotifyWorkoutOutputPolicy {
    static func mayAutoplayFromIPhone(for device: WorkoutCaptureDevice) -> Bool {
        device == .iPhone
    }
}

struct SpotifyWorkoutAutoplayGate {
    private(set) var isWorkoutActive = false
    private(set) var wasManuallyPaused = false
    private(set) var currentRequestID: UUID?

    mutating func begin() -> UUID {
        let id = UUID()
        isWorkoutActive = true
        wasManuallyPaused = false
        currentRequestID = id
        return id
    }

    func isCurrent(_ requestID: UUID) -> Bool {
        isWorkoutActive && !wasManuallyPaused &&
            currentRequestID == requestID
    }

    var shouldReconnectForControls: Bool {
        isWorkoutActive && !wasManuallyPaused
    }

    mutating func pause() {
        wasManuallyPaused = true
        currentRequestID = nil
    }

    mutating func resumeControls() {
        if isWorkoutActive { wasManuallyPaused = false }
    }

    mutating func end() {
        isWorkoutActive = false
        wasManuallyPaused = false
        currentRequestID = nil
    }
}

private struct SpotifyPKCESession: Codable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date

    var isExpired: Bool {
        Date() >= expiresAt.addingTimeInterval(-60)
    }
}

private struct SpotifyTokenResponse: Decodable {
    let accessToken: String
    let tokenType: String
    let scope: String?
    let expiresIn: Int
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case scope
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
    }
}

private struct SpotifyTokenErrorResponse: Decodable {
    let error: String
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}

private struct SpotifyCurrentPlaybackResponse: Decodable {
    let isPlaying: Bool
    let item: Track?
    let device: Device?

    enum CodingKeys: String, CodingKey {
        case isPlaying = "is_playing"
        case item
        case device
    }

    struct Device: Decodable {
        let id: String?
        let name: String?
        let type: String?
        let isRestricted: Bool?
        let supportsVolume: Bool?

        enum CodingKeys: String, CodingKey {
            case id, name, type
            case isRestricted = "is_restricted"
            case supportsVolume = "supports_volume"
        }
    }

    struct Track: Decodable {
        let name: String
        let artists: [Artist]
    }

    struct Artist: Decodable {
        let name: String
    }
}

enum SpotifyConnectionState: Equatable {
    case unavailable
    case disconnected
    case connecting
    case connected
    case error(String)

    var title: String {
        switch self {
        case .unavailable:
            return ATHLTHLocalization.choose(
                english: "Needs setup",
                norwegian: "Må konfigureres"
            )
        case .disconnected:
            return ATHLTHLocalization.choose(
                english: "Not connected",
                norwegian: "Ikke tilkoblet"
            )
        case .connecting:
            return ATHLTHLocalization.choose(
                english: "Connecting…",
                norwegian: "Kobler til…"
            )
        case .connected:
            return ATHLTHLocalization.choose(
                english: "Connected",
                norwegian: "Tilkoblet"
            )
        case .error:
            return ATHLTHLocalization.choose(
                english: "Connection issue",
                norwegian: "Tilkoblingsproblem"
            )
        }
    }
}

@MainActor
final class SpotifyPlaybackStore: NSObject, ObservableObject {
    @Published private(set) var connectionState: SpotifyConnectionState = .disconnected
    @Published private(set) var playlists: [SpotifyPlaylistReference] = []
    @Published private(set) var activePlaylist: SpotifyPlaylistReference?
    @Published private(set) var isPlaying = false
    @Published private(set) var watchTrackTitle: String?
    @Published private(set) var watchArtistName: String?
    @Published private(set) var playbackDeviceName: String?
    @Published private(set) var playbackDeviceSupportsVolume = false
    private var activePlaybackIsWatch = false
    @Published private(set) var lastStartedAt: Date?
    @Published private(set) var lastErrorMessage: String?
    @Published private(set) var isRefreshingPlaylists = false

    private let keychainService = "com.wesc9.athlth.spotify"
    private let keychainAccount = "spotify-session"
    private let pkceKeychainAccount = "spotify-pkce-session"

    private var pendingPlaybackURI: String?
    private var pendingPlaybackPlaylist: SpotifyPlaylistReference?
    // Spotify started outside ATHLTH is still controllable through App Remote.
    // This flag only allows re-establishing a remote control connection; it
    // never permits restarting playback or choosing a playlist.
    private var hasRequestedOnDemandRemoteControls = false
    private var connectingForRemoteControl = false
    private var workoutAutoplayGate = SpotifyWorkoutAutoplayGate()
    private var intervalTrack: ATHLTHSpotifyIntervalTrack?
    private var intervalTrackWorkoutID: UUID?
    private var intervalTrackPlayedStepIndexes = Set<Int>()
    private var intervalTrackLatestRequestedStepIndex = -1
    private var intervalTrackGeneration = UUID()
    // Independent of interval-wide song automation. These are explicit
    // selections attached to individual execution steps, including rests.
    private var stepSongWorkoutID: UUID?
    private var stepSongsByIndex: [Int: ATHLTHSpotifyIntervalTrack] = [:]
    private var playedStepSongs = Set<Int>()
    private var stepSongGeneration = UUID()
    private var latestStepSongIndex = -1
    private var workoutRepeatStep: Int?
    // What a step without its own music returns to.
    private var sectionStepSong: ATHLTHSpotifyIntervalTrack?
    private var workoutBasePlaylist: SpotifyPlaylistReference?
    private var ownStepSongPlaying = false
    private var intervalCueObserver: NSObjectProtocol?
    private var pkceSession: SpotifyPKCESession?
    private var webAuthenticationSession: ASWebAuthenticationSession?
    private var pkceCodeVerifier: String?
    private var pkceAuthorizationState: String?
    private var pkceAuthorizationStarted = false

    private var clientID: String {
        let value =
            (Bundle.main.object(
                forInfoDictionaryKey: "ATHLTHSpotifyClientID"
            ) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard !value.isEmpty,
              !value.contains("$(")
        else {
            return ""
        }

        return value
    }

    private var redirectURI: String {
        let configured =
            (Bundle.main.object(forInfoDictionaryKey: "ATHLTHSpotifyRedirectURI") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return configured.isEmpty ? "athlth-spotify-login://callback" : configured
    }

    var isConfigured: Bool {
        guard !clientID.isEmpty,
              let url = URL(string: redirectURI),
              let scheme = url.scheme,
              !scheme.isEmpty,
              scheme == scheme.lowercased(),
              redirectURI == redirectURI.lowercased()
        else {
            return false
        }

        return true
    }

    var redirectURIForDiagnostics: String {
        redirectURI
    }

    var isConnected: Bool {
        if case .connected = connectionState { return true }
        return false
    }

    var watchPlaybackState: WatchSpotifyPlaybackState {
        WatchSpotifyPlaybackState(
            isConfigured: isConfigured,
            isConnected: isConnected,
            isPlaying: isPlaying,
            playlistName: activePlaylist?.name,
            trackTitle: watchTrackTitle,
            artistName: watchArtistName,
            updatedAt: Date()
        )
    }

    var setupMessage: String? {
        guard !clientID.isEmpty else {
            return ATHLTHLocalization.choose(
                english: "Spotify client ID is missing from this build.",
                norwegian: "Spotify-klient-ID mangler i denne versjonen."
            )
        }

        guard let url = URL(string: redirectURI),
              let scheme = url.scheme,
              !scheme.isEmpty
        else {
            return ATHLTHLocalization.choose(
                english: "Spotify redirect URI is invalid.",
                norwegian: "Spotify redirect-URI er ugyldig."
            )
        }

        guard scheme == scheme.lowercased(),
              redirectURI == redirectURI.lowercased()
        else {
            return ATHLTHLocalization.choose(
                english: "Spotify requires the iOS redirect URI to use lowercase characters.",
                norwegian: "Spotify krever at redirect-URI-en for iOS bruker små bokstaver."
            )
        }

        return nil
    }

    private lazy var spotifyConfiguration: SPTConfiguration? = {
        guard isConfigured,
              let redirectURL = URL(string: redirectURI)
        else {
            return nil
        }

        let configuration = SPTConfiguration(
            clientID: clientID,
            redirectURL: redirectURL
        )
        configuration.playURI = ""
        return configuration
    }()

    private lazy var sessionManager: SPTSessionManager? = {
        guard let spotifyConfiguration else { return nil }
        return SPTSessionManager(
            configuration: spotifyConfiguration,
            delegate: self
        )
    }()

    private lazy var appRemote: SPTAppRemote? = {
        guard let spotifyConfiguration else { return nil }
        let remote = SPTAppRemote(
            configuration: spotifyConfiguration,
            logLevel: .error
        )
        remote.delegate = self
        return remote
    }()

    override init() {
        super.init()

        // The iPhone recorder emits a cue only when its authoritative
        // running engine moves into an actual work step. No music timer.
        intervalCueObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("athlth.spotifyRunEffortBegan"),
            object: nil, queue: .main
        ) { [weak self] notification in
            guard let workoutID = notification.userInfo?["workoutID"] as? UUID,
                  let stepIndex = notification.userInfo?["stepIndex"] as? Int
            else { return }
            let duration = notification.userInfo?["targetDurationSeconds"] as? TimeInterval
            let intensityText = notification.userInfo?["intensityText"] as? String
            let effortIndex = notification.userInfo?["effortOrdinal"] as? Int ?? stepIndex
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let song = self.stepSongsByIndex[stepIndex] {
                    await self.playWorkoutStepSong(
                        song, workoutID: workoutID, stepIndex: stepIndex
                    )
                } else {
                    await self.playIntervalTrack(
                        workoutID: workoutID, stepIndex: stepIndex,
                        effortIndex: effortIndex,
                        targetDurationSeconds: duration,
                        intensityText: intensityText
                    )
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: Notification.Name("athlth.spotifyWorkoutStepBegan"),
            object: nil, queue: .main
        ) { [weak self] notification in
            guard let workoutID = notification.userInfo?["workoutID"] as? UUID,
                  let index = notification.userInfo?["stepIndex"] as? Int
            else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.playWorkoutStepSong(
                    self.stepSongsByIndex[index], workoutID: workoutID, stepIndex: index
                )
            }
        }

        guard isConfigured else {
            connectionState = .unavailable
            return
        }

        restoreSessionIfAvailable()
    }

    func connect() {
        guard isConfigured else {
            connectionState = .unavailable
            lastErrorMessage = setupMessage
            return
        }

        // Use Authorization Code + PKCE as the primary authorization path.
        // Spotify iOS SDK 5.0.1 can return unknown_error from app-switch auth
        // even when the callback itself succeeds. App Remote remains the
        // playback transport after ATHLTH has obtained a valid access token.
        connectionState = .connecting
        lastErrorMessage = nil
        sessionManager?.session = nil
        deleteStoredSession()
        pkceAuthorizationStarted = false
        beginPKCEAuthorizationIfNeeded()
    }

    func applicationDidBecomeActive() {
        // A remembered playlist does not authorize restarting music.
        // Reconnect only to control a still-active linked workout.
        guard (workoutAutoplayGate.shouldReconnectForControls ||
                   hasRequestedOnDemandRemoteControls),
              let appRemote,
              !appRemote.isConnected
        else { return }

        Task {
            guard let token = await accessTokenForRequest(),
                  (workoutAutoplayGate.shouldReconnectForControls ||
                   hasRequestedOnDemandRemoteControls),
                  !appRemote.isConnected
            else { return }
            appRemote.connectionParameters.accessToken = token
            appRemote.connect()
        }
    }

    func applicationWillResignActive() {
        guard let appRemote,
              appRemote.isConnected
        else {
            return
        }

        appRemote.disconnect()
    }

    func disconnect() {
        prepareIntervalTrack(nil, workoutID: nil)
        hasRequestedOnDemandRemoteControls = false
        connectingForRemoteControl = false
        workoutAutoplayGate.end()
        appRemote?.disconnect()
        sessionManager?.session = nil
        webAuthenticationSession?.cancel()
        webAuthenticationSession = nil
        pkceCodeVerifier = nil
        pkceAuthorizationState = nil
        pkceSession = nil
        pkceAuthorizationStarted = false
        deleteStoredSession()
        deleteStoredPKCESession()
        playlists = []
        activePlaylist = nil
        isPlaying = false
        watchTrackTitle = nil
        watchArtistName = nil
        playbackDeviceName = nil
        playbackDeviceSupportsVolume = false
        activePlaybackIsWatch = false
        pendingPlaybackURI = nil
        pendingPlaybackPlaylist = nil
        lastStartedAt = nil
        lastErrorMessage = nil
        connectionState = isConfigured ? .disconnected : .unavailable
    }

    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool {
        guard isConfigured else { return false }

        // App Remote app-switch callbacks are handled first. Spotify iOS SDK
        // 5.0.1 can return unknown_error without an access token even after a
        // successful switch. When ATHLTH already has a PKCE session, ignore
        // that broken auth payload and reconnect App Remote with the known
        // valid token instead.
        if let appRemote,
           let parameters =
                appRemote.authorizationParameters(
                    from: url
                ) {
            if let token =
                    parameters[
                        SPTAppRemoteAccessTokenKey
                    ],
               !token.isEmpty {
                appRemote
                    .connectionParameters
                    .accessToken = token
                appRemote.connect()
                return true
            }

            if let message =
                    parameters[
                        SPTAppRemoteErrorDescriptionKey
                    ] {
                if let token =
                        pkceSession?
                            .accessToken,
                   !token.isEmpty {
                    appRemote
                        .connectionParameters
                        .accessToken = token
                    lastErrorMessage = nil
                    appRemote.connect()
                } else {
                    pkceAuthorizationStarted =
                        false
                    if shouldFallbackToPKCE(
                        message
                    ) {
                        beginPKCEAuthorizationIfNeeded()
                    } else {
                        lastErrorMessage =
                            message
                        connectionState =
                            .error(message)
                    }
                }
                return true
            }
        }

        // Kept only for callbacks from older ATHLTH installations. New account
        // connections use PKCE and do not initiate SPTSessionManager auth.
        if let sessionManager,
           sessionManager.application(
                UIApplication.shared,
                open: url,
                options: [:]
           ) {
            return true
        }

        return false
    }

    func refreshPlaylists() async {
        guard isConfigured else {
            connectionState = .unavailable
            return
        }

        guard let token = await accessTokenForRequest() else {
            if pkceSession != nil { return }
            connectionState = .disconnected
            playlists = []
            return
        }

        isRefreshingPlaylists = true
        defer { isRefreshingPlaylists = false }

        do {
            let fetched = try await fetchPlaylists(accessToken: token)
            playlists = fetched
            connectionState = .connected
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
            if isAuthorizationError(error) {
                connectionState = .disconnected
            } else {
                connectionState = .error(error.localizedDescription)
            }
        }
    }

    /// One optional track, repeated from the beginning for each work step.
    /// Never writes a configuration back into the running engine.
    func prepareIntervalTrack(
        _ track: ATHLTHSpotifyIntervalTrack?, workoutID: UUID?
    ) {
        intervalTrack = track
        intervalTrackWorkoutID = track == nil ? nil : workoutID
        intervalTrackPlayedStepIndexes.removeAll()
        intervalTrackLatestRequestedStepIndex = -1
        intervalTrackGeneration = UUID()
    }

    func playIntervalTrack(
        workoutID: UUID, stepIndex: Int,
        effortIndex: Int? = nil,
        targetDurationSeconds: TimeInterval? = nil,
        intensityText: String? = nil
    ) async {
        guard intervalTrackWorkoutID == workoutID,
              let chosen = intervalTrack,
              ATHLTHSpotifyIntervalCuePolicy.shouldPlay(
                phase: "work", stepIndex: stepIndex,
                previouslyPlayed: intervalTrackPlayedStepIndexes,
                manuallyPaused: workoutAutoplayGate.wasManuallyPaused
              ),
              stepIndex >= intervalTrackLatestRequestedStepIndex
        else { return }
        intervalTrackLatestRequestedStepIndex = stepIndex
        let generation = intervalTrackGeneration
        // A profile can only choose among the athlete's saved favorites.
        // No profile, missing intensity, or invalid track keeps the explicit
        // single-song selection from the previous version unchanged.
        let matched = ATHLTHSpotifySmartMusicPolicy.select(
            from: chosen.smartProfile,
            effortIndex: effortIndex ?? stepIndex,
            targetDurationSeconds: targetDurationSeconds,
            intensityText: intensityText
        )
        // A profile with no suitable intensity should stay silent, not play
        // the first unrelated song. A separately chosen single song may still
        // be used as an explicit fallback.
        let explicitFallback = chosen.smartProfile?.favorites.contains(
            where: { $0.id == chosen.id }
        ) == true ? nil : chosen
        guard let track = matched ??
            (chosen.smartProfile == nil ? chosen : explicitFallback)
        else { return }

        // iPhone-only App Remote. Do not use Spotify Connect as fallback:
        // that could switch playback to an old speaker or another person's device.
        guard await connectAppRemoteForControls(),
              let playerAPI = appRemote?.playerAPI,
              intervalTrackWorkoutID == workoutID,
              generation == intervalTrackGeneration,
              intervalTrackLatestRequestedStepIndex == stepIndex,
              !workoutAutoplayGate.wasManuallyPaused
        else { return }

        // Mark before the asynchronous callback so one drag is never
        // restarted by duplicated GPS/timer state changes or foregrounding.
        intervalTrackPlayedStepIndexes.insert(stepIndex)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            playerAPI.play(track.uri) { [weak self] _, error in
                Task { @MainActor in
                    if let self,
                       self.intervalTrackWorkoutID == workoutID,
                       self.intervalTrackGeneration == generation {
                        if let error {
                            self.lastErrorMessage = error.localizedDescription
                        } else {
                            self.lastErrorMessage = nil
                            self.isPlaying = true
                            self.watchTrackTitle = track.title
                            self.watchArtistName = track.artist
                            self.lastStartedAt = Date()
                        }
                    }
                    continuation.resume()
                }
            }
        }
    }

    /// Reset exactly once when a new iPhone-owned structured recording starts.
    /// Navigation/re-rendering must not restart a song for the same step.
    func prepareWorkoutStepSongs(workoutID: UUID) {
        guard stepSongWorkoutID != workoutID else { return }
        stepSongWorkoutID = workoutID
        playedStepSongs.removeAll()
        stepSongsByIndex.removeAll()
        stepSongGeneration = UUID()
        latestStepSongIndex = -1
        workoutRepeatStep = nil
        sectionStepSong = nil
        ownStepSongPlaying = false
    }

    /// Only map when the saved recipe and running engine have the same
    /// one-to-one step sequence. Never play a song against a wrong segment.
    func configureRunningStepSongs(
        _ blocks: [WorkoutTemplateBlock],
        actualRunningStepCount: Int,
        workoutID: UUID
    ) {
        prepareWorkoutStepSongs(workoutID: workoutID)
        guard blocks.count == actualRunningStepCount else { return }
        stepSongsByIndex = Dictionary(uniqueKeysWithValues: blocks.enumerated()
            .compactMap { index, block in
                block.spotifyTrack.map { (index, $0) }
            })
    }

    func configuredRunningStepSong(at index: Int) -> ATHLTHSpotifyIntervalTrack? {
        stepSongsByIndex[index]
    }

    /// Best effort: the recording/step engine never awaits Spotify. A song
    /// belongs to one exact step, so even recovery and timed strength segments
    /// may select different tracks. Never force Spotify Connect output.
    func playWorkoutStepSong(
        _ track: ATHLTHSpotifyIntervalTrack?,
        workoutID: UUID,
        stepIndex: Int
    ) async {
        guard stepSongWorkoutID == workoutID, stepIndex >= latestStepSongIndex else { return }
        latestStepSongIndex = stepIndex
        if let repeatIndex = workoutRepeatStep, repeatIndex != stepIndex {
            workoutRepeatStep = nil
            appRemote?.playerAPI?.setRepeatMode(.off, callback: nil)
        }
        let chosen = track
        guard let track = chosen ?? ATHLTHSpotifyResumePolicy.fallback(
                ownSongPlaying: ownStepSongPlaying,
                section: sectionStepSong,
                playlist: workoutBasePlaylist,
                automaticEffortMusic: intervalTrackWorkoutID == workoutID && intervalTrack != nil
              ),
              track.hasValidStepSource,
              stepIndex >= 0,
              !playedStepSongs.contains(stepIndex),
              !workoutAutoplayGate.wasManuallyPaused
        else { return }

        let generation = stepSongGeneration
        guard await connectAppRemoteForControls(),
              stepSongWorkoutID == workoutID,
              stepSongGeneration == generation,
              latestStepSongIndex == stepIndex,
              !playedStepSongs.contains(stepIndex),
              !workoutAutoplayGate.wasManuallyPaused,
              let player = appRemote?.playerAPI
        else { return }

        let mode = track.stepPlaybackMode ?? .continueInOrder
        // Shuffle must be set BEFORE starting a playlist, otherwise Spotify
        // may choose a different initial song using its previous setting.
        if track.isStepPlaylist {
            let randomStart = track.playlistStart == .random
            let applied: Bool = await withCheckedContinuation { continuation in
                player.setShuffle(randomStart) { _, error in
                    continuation.resume(returning: error == nil)
                }
            }
            guard applied, stepSongWorkoutID == workoutID, stepSongGeneration == generation,
                  latestStepSongIndex == stepIndex, !playedStepSongs.contains(stepIndex),
                  !workoutAutoplayGate.wasManuallyPaused else { return }
        }
        playedStepSongs.insert(stepIndex)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            player.play(track.playbackURI) { [weak self] _, error in
                Task { @MainActor in
                    if let self, self.stepSongWorkoutID == workoutID,
                       self.stepSongGeneration == generation,
                       self.latestStepSongIndex == stepIndex {
                        if let error {
                            self.lastErrorMessage = error.localizedDescription
                        } else {
                            self.lastErrorMessage = nil
                            self.isPlaying = true
                            self.watchTrackTitle = track.title
                            self.watchArtistName = track.artist
                            self.lastStartedAt = Date()
                            if chosen?.startsCategory == true { self.sectionStepSong = chosen }
                            self.ownStepSongPlaying = chosen != nil && chosen?.startsCategory != true
                            player.setShuffle(mode == .shuffle, callback: nil)
                            if mode == .repeatSong {
                                player.setRepeatMode(track.isStepPlaylist ? .context : .track, callback: nil)
                            } else {
                                player.setRepeatMode(.off, callback: nil)
                            }
                            self.workoutRepeatStep = mode == .repeatSong ? stepIndex : nil
                        }
                    }
                    continuation.resume()
                }
            }
        }
    }

    /// Search is explicitly opened from the Spotify sheet; no background
    /// suggestions, automatic prompts, or extra OAuth permissions.
    func searchIntervalTracks(_ query: String) async throws -> [ATHLTHSpotifyIntervalTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        guard let token = await accessTokenForRequest() else {
            throw SpotifyPlaybackError.authorizationExpired
        }
        var components = URLComponents(string: "https://api.spotify.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "type", value: "track"),
            // Spotify rejects search requests above 10 since February 2026.
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let url = components?.url else {
            throw SpotifyPlaybackError.invalidResponse
        }
        let page: SpotifyIntervalTrackSearchResponse = try await requestSpotifyJSON(
            url: url, token: token
        )
        return page.tracks.items.map { $0.asIntervalTrack }
    }

    func resolveIntervalTrackLink(_ link: String) async throws -> ATHLTHSpotifyIntervalTrack {
        guard let id = ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID(link) else {
            throw SpotifyPlaybackError.invalidResponse
        }
        if let token = await accessTokenForRequest(),
           let url = URL(string: "https://api.spotify.com/v1/tracks/\(id)") {
            // Spotify may restrict track metadata in Development Mode.
            // An explicitly pasted Spotify URI remains valid for App Remote
            // even when the optional title lookup is unavailable.
            if let track: SpotifyIntervalTrackSearchResponse.Track =
                try? await requestSpotifyJSON(url: url, token: token) {
                return track.asIntervalTrack
            }
        }
        return ATHLTHSpotifyIntervalTrack(
            id: id,
            title: ATHLTHLocalization.choose(
                english: "Selected Spotify song", norwegian: "Valgt Spotify-sang"
            ),
            artist: "",
            durationMilliseconds: 0
        )
    }

    private func requestSpotifyJSON<T: Decodable>(
        url: URL, token: String
    ) async throws -> T {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await spotifyData(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SpotifyPlaybackError.invalidResponse
        }
        if http.statusCode == 401 { throw SpotifyPlaybackError.authorizationExpired }
        guard (200..<300).contains(http.statusCode) else {
            throw SpotifyPlaybackError.httpStatus(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func startLinkedPlaylist(
        _ playlist: SpotifyPlaylistReference,
        settings: AppSettingsStore,
        respectGlobalAutoplay: Bool = true
    ) async {
        guard isConfigured,
              (
                !respectGlobalAutoplay ||
                settings.spotifyAutoplayLinkedPlaylists
              )
        else {
            return
        }

        workoutBasePlaylist = playlist
        ownStepSongPlaying = false
        let requestID = workoutAutoplayGate.begin()
        activePlaylist = nil
        lastStartedAt = nil
        lastErrorMessage = nil
        pendingPlaybackURI = playlist.uri
        pendingPlaybackPlaylist = playlist

        guard let appRemote else {
            workoutAutoplayGate.end()
            pendingPlaybackURI = nil
            pendingPlaybackPlaylist = nil
            lastErrorMessage =
                ATHLTHLocalization.choose(english: "Spotify playback control is unavailable in this build.", norwegian: "Spotify-kontroll er ikke tilgjengelig i denne versjonen.")
            return
        }

        guard let token = await accessTokenForRequest() else {
            // An old token request must never change the state of a newer
            // workout or undo a manual pause.
            if workoutAutoplayGate.isCurrent(requestID) {
                workoutAutoplayGate.end()
                connectionState = .disconnected
                lastErrorMessage =
                    "Reconnect Spotify before starting linked playback."
                pendingPlaybackURI = nil
                pendingPlaybackPlaylist = nil
            }
            return
        }
        guard workoutAutoplayGate.isCurrent(requestID) else { return }

        appRemote.connectionParameters
            .accessToken = token

        if appRemote.isConnected {
            await playThroughConnectedRemote(
                playlist,
                appRemote: appRemote,
                requestID: requestID
            )
            return
        }

        // Spotify's authorizeAndPlayURI already requests playback.
        // Never issue playerAPI.play again when the callback reconnects,
        // or a manual pause can be undone by a delayed second play.
        pendingPlaybackURI = nil
        pendingPlaybackPlaylist = nil
        let installed = await appRemote.authorizeAndPlayURI(playlist.uri)
        guard workoutAutoplayGate.isCurrent(requestID) else { return }

        if installed {
            activePlaylist = playlist
            lastStartedAt = Date()
            // Remote playback state is learned from Spotify, not invented.
        } else {
            workoutAutoplayGate.end()
            lastErrorMessage =
                ATHLTHLocalization.choose(english: "Spotify is not installed on this iPhone.", norwegian: "Spotify er ikke installert på denne iPhonen.")
        }
    }

    func pause() {
        // Cancel every outstanding token or app-switch autoplay continuation.
        workoutAutoplayGate.pause()
        pendingPlaybackURI = nil
        pendingPlaybackPlaylist = nil

        appRemote?.playerAPI?.pause { [weak self] _, error in
            Task { @MainActor in
                if let error {
                    self?.lastErrorMessage = error.localizedDescription
                } else {
                    self?.isPlaying = false
                }
            }
        }
    }

    func finishWorkoutStepSongs(workoutID: UUID) {
        guard stepSongWorkoutID == workoutID else { return }
        endLinkedWorkoutPlaybackSession()
    }

    func endLinkedWorkoutPlaybackSession() {
        if workoutRepeatStep != nil { appRemote?.playerAPI?.setRepeatMode(.off, callback: nil) }
        workoutRepeatStep = nil
        sectionStepSong = nil
        workoutBasePlaylist = nil
        ownStepSongPlaying = false
        stepSongWorkoutID = nil
        stepSongGeneration = UUID()
        latestStepSongIndex = -1
        stepSongsByIndex.removeAll()
        playedStepSongs.removeAll()
        prepareIntervalTrack(nil, workoutID: nil)
        // End the request and stop automatic reconnects. Leave the music
        // untouched: the athlete may want it to continue after training.
        workoutAutoplayGate.end()
        pendingPlaybackURI = nil
        pendingPlaybackPlaylist = nil
    }

    func resume() {
        workoutAutoplayGate.resumeControls()
        appRemote?.playerAPI?.resume { [weak self] _, error in
            Task { @MainActor in
                if let error {
                    self?.lastErrorMessage = error.localizedDescription
                } else {
                    self?.isPlaying = true
                }
            }
        }
    }

    func skipToNext() {
        appRemote?.playerAPI?.skip(toNext: { [weak self] _, error in
            Task { @MainActor in
                if let error {
                    self?.lastErrorMessage = error.localizedDescription
                }
            }
        })
    }

    /// iPhone controls prefer Spotify App Remote, which talks to the actual
    /// Spotify app already playing on this iPhone. The Web API is only a
    /// fallback, as its player endpoints can reject otherwise valid sessions.
    /// Neither transport starts a playlist or resumes audio on reconnection.
    func handleIPhoneAudioDockCommand(_ kind: WatchSpotifyCommandKind) async {
        guard isConfigured, isConnected else {
            lastErrorMessage = ATHLTHLocalization.choose(
                english: "Connect Spotify in Settings to control music.",
                norwegian: "Koble til Spotify i Innstillinger for å styre musikken."
            )
            return
        }

        // Read the active Spotify Connect device before choosing a transport.
        // App Remote controls the local iPhone player, and must not take over
        // a workout streaming directly from Apple Watch.
        if let token = await accessTokenForRequest() {
            try? await refreshWatchPlaybackState(accessToken: token)
        }
        if activePlaybackIsWatch {
            await handleWatchRemoteCommand(kind)
            return
        }

        if await connectAppRemoteForControls(),
           let playerAPI = appRemote?.playerAPI {
            switch kind {
            case .requestState:
                await refreshAppRemotePlayerState(playerAPI)
            case .pause, .resume, .next:
                let errorText: String? = await withCheckedContinuation { continuation in
                    switch kind {
                    case .pause:
                        playerAPI.pause { _, error in
                            continuation.resume(returning: error?.localizedDescription)
                        }
                    case .resume:
                        playerAPI.resume { _, error in
                            continuation.resume(returning: error?.localizedDescription)
                        }
                    case .next:
                        playerAPI.skip(toNext: { _, error in
                            continuation.resume(returning: error?.localizedDescription)
                        })
                    case .requestState:
                        continuation.resume(returning: nil)
                    }
                }
                if let errorText {
                    lastErrorMessage = ATHLTHLocalization.choose(
                        english: "Spotify control failed: \(errorText)",
                        norwegian: "Kunne ikke styre Spotify: \(errorText)"
                    )
                    return
                }
                lastErrorMessage = nil
                if kind == .pause { isPlaying = false }
                if kind == .resume { isPlaying = true }
                await refreshAppRemotePlayerState(playerAPI)
            }
            return
        }

        // The Spotify app is unavailable to App Remote. Use the authorized
        // Web API for an active Spotify Connect device as a fallback.
        await handleWatchRemoteCommand(kind)
        if let error = lastErrorMessage, error.contains("HTTP 403") {
            lastErrorMessage = ATHLTHLocalization.choose(
                english: "Spotify denied playback control (403). Check Premium, device and app access.",
                norwegian: "Spotify avviste styring (403). Sjekk Premium, enhet og apptilgang."
            )
        }
    }

    /// Bounded on-demand connection. Never opens a playlist or silently
    /// resumes music the athlete paused in Spotify.
    private func connectAppRemoteForControls() async -> Bool {
        guard let appRemote else { return false }
        if appRemote.isConnected { return true }
        guard let token = await accessTokenForRequest() else { return false }
        hasRequestedOnDemandRemoteControls = true
        if !connectingForRemoteControl {
            connectingForRemoteControl = true
            appRemote.connectionParameters.accessToken = token
            appRemote.connect()
        }
        // The delegate is asynchronous and can be delayed during app switching.
        for _ in 0..<12 {
            if appRemote.isConnected {
                connectingForRemoteControl = false
                return true
            }
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { return false }
        }
        connectingForRemoteControl = false
        return appRemote.isConnected
    }

    private func refreshAppRemotePlayerState(
        _ playerAPI: SPTAppRemotePlayerAPI
    ) async {
        let result: (Bool, String?, String?, String?) =
            await withCheckedContinuation { continuation in
                playerAPI.getPlayerState { playerState, error in
                    guard let state = playerState as? SPTAppRemotePlayerState else {
                        continuation.resume(returning:
                            (false, nil, nil, error?.localizedDescription))
                        return
                    }
                    continuation.resume(returning: (
                        !state.isPaused,
                        state.track.name,
                        state.track.artist.name,
                        nil
                    ))
                }
            }
        if let error = result.3 {
            lastErrorMessage = ATHLTHLocalization.choose(
                english: "Could not read Spotify playback: \(error)",
                norwegian: "Kunne ikke lese Spotify-avspilling: \(error)"
            )
        } else {
            isPlaying = result.0
            watchTrackTitle = result.1
            watchArtistName = result.2
            lastErrorMessage = nil
        }
    }

    func handleWatchRemoteCommand(
        _ kind: WatchSpotifyCommandKind
    ) async {
        guard isConfigured,
              let token = await accessTokenForRequest()
        else {
            connectionState = isConfigured
                ? .disconnected
                : .unavailable
            return
        }

        do {
            switch kind {
            case .requestState:
                try await refreshWatchPlaybackState(
                    accessToken: token
                )

            case .pause:
                try await performWatchPlaybackControl(
                    path: "pause",
                    method: "PUT",
                    accessToken: token
                )
                isPlaying = false

            case .resume:
                try await performWatchPlaybackControl(
                    path: "play",
                    method: "PUT",
                    accessToken: token
                )
                isPlaying = true

            case .next:
                try await performWatchPlaybackControl(
                    path: "next",
                    method: "POST",
                    accessToken: token
                )
                try? await Task.sleep(
                    for: .milliseconds(250)
                )
                try await refreshWatchPlaybackState(
                    accessToken: token
                )
            }

            lastErrorMessage = nil
            connectionState = .connected
        } catch {
            lastErrorMessage = error.localizedDescription
            if isAuthorizationError(error) {
                connectionState = .disconnected
            }
        }
    }

    private func performWatchPlaybackControl(
        path: String,
        method: String,
        accessToken: String
    ) async throws {
        guard let url = URL(
            string:
                "https://api.spotify.com/v1/me/player/\(path)"
        ) else {
            throw SpotifyPlaybackError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(
            "Bearer \(accessToken)",
            forHTTPHeaderField: "Authorization"
        )

        let (_, response) =
            try await URLSession.shared.data(
                for: request
            )

        guard let http =
                response as? HTTPURLResponse
        else {
            throw SpotifyPlaybackError.invalidResponse
        }

        if http.statusCode == 401 {
            throw SpotifyPlaybackError.authorizationExpired
        }

        guard (200..<300).contains(
            http.statusCode
        ) else {
            throw SpotifyPlaybackError.httpStatus(
                http.statusCode
            )
        }
    }

    /// Read the athlete's active Spotify Connect playback without
    /// controlling or starting music. Unlike App Remote, this can also
    /// report a Watch's active online Spotify playback on the same account.
    /// Offline Watch music and playback hidden by Spotify remain unknown.
    func refreshPlaybackForLiveSpectator() async {
        guard isConfigured,
              let token = await accessTokenForRequest()
        else { return }
        do {
            try await refreshWatchPlaybackState(accessToken: token)
        } catch {
            // A failed read must never stop the recording or music.
            // The caller retains the last known playback state.
        }
    }

    private func refreshWatchPlaybackState(
        accessToken: String
    ) async throws {
        guard let url = URL(
            string:
                "https://api.spotify.com/v1/me/player"
        ) else {
            throw SpotifyPlaybackError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.setValue(
            "Bearer \(accessToken)",
            forHTTPHeaderField: "Authorization"
        )

        let (data, response) =
            try await URLSession.shared.data(
                for: request
            )

        guard let http =
                response as? HTTPURLResponse
        else {
            throw SpotifyPlaybackError.invalidResponse
        }

        if http.statusCode == 204 {
            isPlaying = false
            watchTrackTitle = nil
            watchArtistName = nil
            playbackDeviceName = nil
            playbackDeviceSupportsVolume = false
            activePlaybackIsWatch = false
            return
        }

        if http.statusCode == 401 {
            throw SpotifyPlaybackError.authorizationExpired
        }

        guard (200..<300).contains(
            http.statusCode
        ) else {
            throw SpotifyPlaybackError.httpStatus(
                http.statusCode
            )
        }

        let playback = try JSONDecoder().decode(
            SpotifyCurrentPlaybackResponse.self,
            from: data
        )

        isPlaying = playback.isPlaying
        playbackDeviceName = playback.device?.name
        playbackDeviceSupportsVolume = playback.device?.supportsVolume == true
        activePlaybackIsWatch = playback.device?.name?.localizedCaseInsensitiveContains("watch") == true
        watchTrackTitle =
            playback.item?.name
        watchArtistName =
            playback.item?
                .artists
                .first?
                .name
    }

    private func playThroughConnectedRemote(
        _ playlist: SpotifyPlaylistReference,
        appRemote: SPTAppRemote,
        requestID: UUID
    ) async {
        guard workoutAutoplayGate.isCurrent(requestID) else { return }
        await withCheckedContinuation {
            (continuation: CheckedContinuation<Void, Never>) in
            guard let playerAPI = appRemote.playerAPI else {
                continuation.resume()
                return
            }

            playerAPI.play(playlist.uri) { [weak self] _, error in
                Task { @MainActor in
                    guard let self,
                          self.workoutAutoplayGate.isCurrent(requestID)
                    else {
                        continuation.resume()
                        return
                    }
                    if let error {
                        self.lastErrorMessage = error.localizedDescription
                    } else {
                        self.activePlaylist = playlist
                        self.isPlaying = true
                        self.lastStartedAt = Date()
                    }
                    self.pendingPlaybackURI = nil
                    self.pendingPlaybackPlaylist = nil
                    continuation.resume()
                }
            }
        }
    }

    private func accessTokenForRequest() async -> String? {
        if var pkceSession {
            if pkceSession.isExpired {
                guard let refreshToken = pkceSession.refreshToken else {
                    self.pkceSession = nil
                    deleteStoredPKCESession()
                    connectionState = .disconnected
                    return nil
                }

                do {
                    let refreshed = try await refreshPKCESession(
                        refreshToken: refreshToken
                    )
                    pkceSession.accessToken = refreshed.accessToken
                    pkceSession.refreshToken =
                        refreshed.refreshToken ?? refreshToken
                    pkceSession.expiresAt = Date().addingTimeInterval(
                        TimeInterval(refreshed.expiresIn)
                    )
                    applyPKCESession(pkceSession, connectRemote: false)
                } catch {
                    guard isAuthorizationError(error) else {
                        lastErrorMessage = error.localizedDescription
                        connectionState = .error(error.localizedDescription)
                        return nil
                    }
                    self.pkceSession = nil
                    deleteStoredPKCESession()
                    connectionState = .disconnected
                    lastErrorMessage =
                        "Spotify authorization expired. Reconnect Spotify."
                    return nil
                }
            }

            return self.pkceSession?.accessToken
        }

        guard let sessionManager,
              let session = sessionManager.session
        else {
            return nil
        }

        if session.isExpired {
            sessionManager.renewSession()
            return nil
        }

        return session.accessToken
    }

    private func beginPKCEAuthorizationIfNeeded() {
        guard isConfigured,
              !pkceAuthorizationStarted,
              webAuthenticationSession == nil
        else {
            return
        }

        pkceAuthorizationStarted = true
        connectionState = .connecting
        lastErrorMessage =
            ATHLTHLocalization.choose(english: "Opening secure Spotify sign-in…", norwegian: "Åpner sikker innlogging til Spotify…")

        let verifier = Self.makeCodeVerifier()
        let state = UUID().uuidString
        pkceCodeVerifier = verifier
        pkceAuthorizationState = state

        guard let challenge = Self.codeChallenge(for: verifier),
              let callbackScheme =
                URL(string: redirectURI)?
                    .scheme
        else {
            pkceAuthorizationStarted = false
            connectionState =
                .error(
                    ATHLTHLocalization.choose(english: "Could not prepare Spotify login.", norwegian: "Kunne ikke klargjøre innloggingen til Spotify.")
                )
            lastErrorMessage =
                ATHLTHLocalization.choose(english: "Could not prepare Spotify login.", norwegian: "Kunne ikke klargjøre innloggingen til Spotify.")
            return
        }

        var components = URLComponents(
            string: "https://accounts.spotify.com/authorize"
        )
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(
                name: "scope",
                value: [
                    "app-remote-control",
                    "playlist-read-private",
                    "playlist-read-collaborative",
                    "user-read-playback-state",
                    "user-modify-playback-state"
                ].joined(separator: " ")
            ),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state)
        ]

        guard let authorizationURL =
                components?.url
        else {
            pkceAuthorizationStarted = false
            connectionState =
                .error(
                    ATHLTHLocalization.choose(english: "Could not prepare Spotify login.", norwegian: "Kunne ikke klargjøre innloggingen til Spotify.")
                )
            lastErrorMessage =
                ATHLTHLocalization.choose(english: "Could not prepare Spotify login.", norwegian: "Kunne ikke klargjøre innloggingen til Spotify.")
            return
        }

        let authSession = ASWebAuthenticationSession(
            url: authorizationURL,
            callbackURLScheme: callbackScheme
        ) { [weak self] callbackURL, error in
            Task { @MainActor in
                await self?.completePKCEAuthorization(
                    callbackURL: callbackURL,
                    error: error,
                    verifier: verifier,
                    expectedState: state
                )
            }
        }

        authSession.presentationContextProvider = self
        authSession.prefersEphemeralWebBrowserSession = false
        webAuthenticationSession = authSession

        if !authSession.start() {
            webAuthenticationSession = nil
            pkceAuthorizationStarted = false
            connectionState =
                .error(
                    ATHLTHLocalization.choose(english: "Could not open Spotify login.", norwegian: "Kunne ikke åpne innloggingen til Spotify.")
                )
            lastErrorMessage =
                ATHLTHLocalization.choose(english: "Could not open Spotify login.", norwegian: "Kunne ikke åpne innloggingen til Spotify.")
        }
    }

    private func completePKCEAuthorization(
        callbackURL: URL?,
        error: Error?,
        verifier: String,
        expectedState: String
    ) async {
        defer {
            webAuthenticationSession = nil
            pkceCodeVerifier = nil
            pkceAuthorizationState = nil
            pkceAuthorizationStarted = false
        }

        if let error {
            let nsError = error as NSError
            if nsError.domain == ASWebAuthenticationSessionError.errorDomain,
               nsError.code ==
                ASWebAuthenticationSessionError.canceledLogin.rawValue {
                connectionState = .disconnected
                lastErrorMessage = nil
            } else {
                connectionState = .error(error.localizedDescription)
                lastErrorMessage = error.localizedDescription
            }
            return
        }

        guard let callbackURL else {
            connectionState =
                .error(
                    ATHLTHLocalization.choose(english: "Spotify did not return to ATHLTH.", norwegian: "Spotify gikk ikke tilbake til ATHLTH.")
                )
            lastErrorMessage =
                ATHLTHLocalization.choose(english: "Spotify did not return a callback URL to ATHLTH.", norwegian: "Spotify sendte ikke innloggingen tilbake til ATHLTH.")
            return
        }

        guard callbackMatchesConfiguredRedirect(
            callbackURL
        ) else {
            connectionState =
                .error(
                    ATHLTHLocalization.choose(english: "Spotify returned an unexpected callback.", norwegian: "Spotify sendte et uventet svar.")
                )
            lastErrorMessage =
                ATHLTHLocalization.choose(english: "Spotify returned an unexpected callback location. Expected \(redirectURI), received \(callbackLocationForDiagnostics(callbackURL)).", norwegian: "Spotify svarte fra en uventet adresse. Forventet \(redirectURI), fikk \(callbackLocationForDiagnostics(callbackURL)).")
            return
        }

        guard let components = URLComponents(
            url: callbackURL,
            resolvingAgainstBaseURL: false
        ) else {
            connectionState =
                .error(
                    ATHLTHLocalization.choose(english: "Spotify callback could not be read.", norwegian: "Svaret fra Spotify kunne ikke leses.")
                )
            lastErrorMessage =
                ATHLTHLocalization.choose(english: "Spotify returned a callback URL that ATHLTH could not parse.", norwegian: "Spotify sendte et svar ATHLTH ikke kunne lese.")
            return
        }

        let values = Dictionary(
            uniqueKeysWithValues:
                (components.queryItems ?? []).map {
                    ($0.name, $0.value ?? "")
                }
        )

        if let spotifyError = values["error"], !spotifyError.isEmpty {
            let message =
                values["error_description"]?.isEmpty == false
                ? values["error_description"]!
                : spotifyError
            connectionState = .error(message)
            lastErrorMessage = message
            return
        }

        guard values["state"] == expectedState,
              let code = values["code"],
              !code.isEmpty
        else {
            connectionState = .error(ATHLTHLocalization.choose(english: "Spotify login could not be verified.", norwegian: "Innloggingen til Spotify kunne ikke bekreftes."))
            lastErrorMessage = ATHLTHLocalization.choose(english: "Spotify login could not be verified.", norwegian: "Innloggingen til Spotify kunne ikke bekreftes.")
            return
        }

        do {
            let token = try await exchangeAuthorizationCode(
                code,
                verifier: verifier
            )
            let session = SpotifyPKCESession(
                accessToken: token.accessToken,
                refreshToken: token.refreshToken,
                expiresAt: Date().addingTimeInterval(
                    TimeInterval(token.expiresIn)
                )
            )
            // Account authorization is complete here. App Remote is connected
            // lazily only when ATHLTH actually needs playback control.
            applyPKCESession(
                session,
                connectRemote: false
            )
            await refreshPlaylists()
        } catch {
            connectionState = .error(error.localizedDescription)
            lastErrorMessage = error.localizedDescription
        }
    }

    private func callbackMatchesConfiguredRedirect(
        _ callbackURL: URL
    ) -> Bool {
        guard let expected =
                URLComponents(
                    string: redirectURI
                ),
              let received =
                URLComponents(
                    url: callbackURL,
                    resolvingAgainstBaseURL:
                        false
                )
        else {
            return false
        }

        let expectedScheme =
            expected.scheme?
                .lowercased()
        let receivedScheme =
            received.scheme?
                .lowercased()

        // Some iOS/browser callback paths can be represented either as a
        // custom-scheme host ("scheme://callback") or as a path
        // ("scheme:/callback"). Treat those as the same logical callback
        // location while still requiring our exact scheme. OAuth state + PKCE
        // below remain the security checks for the authorization response.
        return expectedScheme == receivedScheme &&
            Self.normalizedCallbackLocation(
                expected
            ) ==
            Self.normalizedCallbackLocation(
                received
            )
    }

    private static func normalizedCallbackLocation(
        _ components: URLComponents
    ) -> String {
        let host =
            components.host?
                .trimmingCharacters(
                    in: CharacterSet(
                        charactersIn: "/"
                    )
                )
                .lowercased() ?? ""

        let path =
            components.path
                .trimmingCharacters(
                    in: CharacterSet(
                        charactersIn: "/"
                    )
                )
                .lowercased()

        return [host, path]
            .filter {
                !$0.isEmpty
            }
            .joined(separator: "/")
    }

    private func callbackLocationForDiagnostics(
        _ callbackURL: URL
    ) -> String {
        guard let components =
                URLComponents(
                    url: callbackURL,
                    resolvingAgainstBaseURL:
                        false
                )
        else {
            return "<unreadable>"
        }

        let scheme =
            components.scheme ?? "<no-scheme>"
        let host =
            components.host ?? "<no-host>"

        return "\(scheme)://\(host)\(components.path)"
    }

    private func exchangeAuthorizationCode(
        _ code: String,
        verifier: String
    ) async throws -> SpotifyTokenResponse {
        try await requestSpotifyToken([
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "code_verifier", value: verifier)
        ])
    }

    private func refreshPKCESession(
        refreshToken: String
    ) async throws -> SpotifyTokenResponse {
        try await requestSpotifyToken([
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: refreshToken),
            URLQueryItem(name: "client_id", value: clientID)
        ])
    }

    private func spotifyData(for request: URLRequest) async throws -> (Data, URLResponse) {
        // Only retry safe reads and explicit refresh-token 503 responses.
        let isRead = request.httpMethod == nil || request.httpMethod == "GET"
        let isRefresh = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }?.hasPrefix("grant_type=refresh_token&") == true
        for attempt in 0...2 {
            let result = try await URLSession.shared.data(for: request)
            if (isRead || isRefresh), (result.1 as? HTTPURLResponse)?.statusCode == 503, attempt < 2 {
                try await Task.sleep(nanoseconds: UInt64(attempt + 1) * 1_000_000_000)
                continue
            }
            return result
        }
        throw SpotifyPlaybackError.httpStatus(503)
    }

    private func requestSpotifyToken(
        _ fields: [URLQueryItem]
    ) async throws -> SpotifyTokenResponse {
        guard let url = URL(
            string: "https://accounts.spotify.com/api/token"
        ) else {
            throw SpotifyPlaybackError.invalidResponse
        }

        var form = URLComponents()
        form.queryItems = fields

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )
        request.httpBody =
            form.percentEncodedQuery?.data(using: .utf8)

        let (data, response) =
            try await spotifyData(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw SpotifyPlaybackError.invalidResponse
        }

        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode >= 500 || http.statusCode == 429 {
                throw SpotifyPlaybackError.httpStatus(http.statusCode)
            }
            if let apiError =
                try? JSONDecoder().decode(
                    SpotifyTokenErrorResponse.self,
                    from: data
                ) {
                if apiError.error == "invalid_grant" {
                    throw SpotifyPlaybackError.authorizationExpired
                }
                let message =
                    apiError.errorDescription ?? apiError.error
                throw SpotifyPlaybackError.authorizationMessage(message)
            }
            throw SpotifyPlaybackError.httpStatus(http.statusCode)
        }

        return try JSONDecoder().decode(
            SpotifyTokenResponse.self,
            from: data
        )
    }

    private func shouldFallbackToPKCE(_ message: String) -> Bool {
        let normalized = message.lowercased()
        return normalized.contains("unknown_error")
            || normalized.contains("unknown error")
            || normalized.contains("no access token")
    }

    private func shouldFallbackToPKCE(_ error: Error) -> Bool {
        let nsError = error as NSError
        let details = [
            error.localizedDescription,
            nsError.domain,
            String(describing: nsError.userInfo)
        ].joined(separator: " ")
        return shouldFallbackToPKCE(details)
    }

    private static func makeCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(
            kSecRandomDefault,
            bytes.count,
            &bytes
        )
        return Data(bytes).base64URLEncodedString()
    }

    private static func codeChallenge(
        for verifier: String
    ) -> String? {
        guard let data = verifier.data(using: .utf8) else {
            return nil
        }
        return Data(SHA256.hash(data: data))
            .base64URLEncodedString()
    }

    private func fetchPlaylists(
        accessToken: String
    ) async throws -> [SpotifyPlaylistReference] {
        var all: [SpotifyPlaylistReference] = []
        var offset = 0

        while true {
            var components = URLComponents(
                string: "https://api.spotify.com/v1/me/playlists"
            )
            components?.queryItems = [
                URLQueryItem(name: "limit", value: "50"),
                URLQueryItem(name: "offset", value: String(offset))
            ]

            guard let url = components?.url else {
                throw SpotifyPlaybackError.invalidResponse
            }

            var request = URLRequest(url: url)
            request.setValue(
                "Bearer \(accessToken)",
                forHTTPHeaderField: "Authorization"
            )

            let (data, response) =
                try await spotifyData(for: request)

            guard let http = response as? HTTPURLResponse else {
                throw SpotifyPlaybackError.invalidResponse
            }

            if http.statusCode == 401 {
                throw SpotifyPlaybackError.authorizationExpired
            }

            guard (200..<300).contains(http.statusCode) else {
                throw SpotifyPlaybackError.httpStatus(http.statusCode)
            }

            let page =
                try JSONDecoder().decode(
                    SpotifyPlaylistPage.self,
                    from: data
                )

            all.append(
                contentsOf:
                    page.items.map {
                        SpotifyPlaylistReference(
                            id: $0.id,
                            name: $0.name,
                            uri: $0.uri,
                            artworkURL:
                                $0.images.first.flatMap {
                                    URL(string: $0.url)
                                },
                            ownerName: $0.owner?.displayName
                        )
                    }
            )

            if page.next == nil || page.items.isEmpty {
                break
            }

            offset += page.items.count
        }

        return all
    }

    private func restoreSessionIfAvailable() {
        if let storedPKCE = readStoredPKCESession() {
            pkceSession = storedPKCE
            appRemote?.connectionParameters.accessToken =
                storedPKCE.accessToken

            if storedPKCE.isExpired {
                connectionState = .connecting
                Task {
                    if await accessTokenForRequest() != nil {
                        connectionState = .connected
                        await refreshPlaylists()
                    }
                }
            } else {
                connectionState = .connected
                Task { await refreshPlaylists() }
            }
            return
        }

        // Older ATHLTH builds stored SPTSession credentials from the SDK
        // authorization flow. Do not renew those after Spotify's OAuth
        // migration; reconnect once using PKCE instead.
        if readStoredSession() != nil {
            deleteStoredSession()
        }

        connectionState = .disconnected
    }

    private func storeSession(_ session: SPTSession) {
        guard let data =
                try? NSKeyedArchiver.archivedData(
                    withRootObject: session,
                    requiringSecureCoding: true
                )
        else {
            return
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String:
                kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemUpdate(
            query as CFDictionary,
            attributes as CFDictionary
        )

        if status == errSecItemNotFound {
            var item = query
            attributes.forEach { item[$0.key] = $0.value }
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    private func readStoredSession() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        guard SecItemCopyMatching(
            query as CFDictionary,
            &item
        ) == errSecSuccess else {
            return nil
        }

        return item as? Data
    }

    private func deleteStoredSession() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func storePKCESession(_ session: SpotifyPKCESession) {
        guard let data = try? JSONEncoder().encode(session) else {
            return
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: pkceKeychainAccount
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String:
                kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemUpdate(
            query as CFDictionary,
            attributes as CFDictionary
        )

        if status == errSecItemNotFound {
            var item = query
            attributes.forEach { item[$0.key] = $0.value }
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    private func readStoredPKCESession() -> SpotifyPKCESession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: pkceKeychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        guard SecItemCopyMatching(
            query as CFDictionary,
            &item
        ) == errSecSuccess,
              let data = item as? Data
        else {
            return nil
        }

        return try? JSONDecoder().decode(
            SpotifyPKCESession.self,
            from: data
        )
    }

    private func deleteStoredPKCESession() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: pkceKeychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func applyPKCESession(
        _ session: SpotifyPKCESession,
        connectRemote: Bool
    ) {
        pkceSession = session
        storePKCESession(session)
        sessionManager?.session = nil
        deleteStoredSession()
        appRemote?.connectionParameters.accessToken = session.accessToken
        connectionState = .connected
        lastErrorMessage = nil

        if connectRemote {
            appRemote?.connect()
        }
    }

    private func applySession(_ session: SPTSession) {
        sessionManager?.session = session
        storeSession(session)
        appRemote?.connectionParameters.accessToken = session.accessToken
        connectionState = .connected
        lastErrorMessage = nil

        Task {
            await refreshPlaylists()
        }
    }

    private func isAuthorizationError(_ error: Error) -> Bool {
        guard let spotifyError =
                error as? SpotifyPlaybackError
        else {
            return false
        }

        if case .authorizationExpired = spotifyError {
            return true
        }

        return false
    }
}

extension SpotifyPlaybackStore: SPTSessionManagerDelegate {
    nonisolated func sessionManager(
        manager: SPTSessionManager,
        didInitiate session: SPTSession
    ) {
        Task { @MainActor in
            self.applySession(session)
            self.appRemote?.connect()
        }
    }

    nonisolated func sessionManager(
        manager: SPTSessionManager,
        didFailWith error: Error
    ) {
        Task { @MainActor in
            self.sessionManager?.session = nil
            self.deleteStoredSession()
            self.pkceAuthorizationStarted = false
            self.lastErrorMessage =
                ATHLTHLocalization.choose(english: "Spotify sign-in needs to be refreshed securely.", norwegian: "Du må logge inn på Spotify på nytt.")
            self.beginPKCEAuthorizationIfNeeded()
        }
    }

    nonisolated func sessionManager(
        manager: SPTSessionManager,
        didRenew session: SPTSession
    ) {
        Task { @MainActor in
            self.applySession(session)
        }
    }
}

extension SpotifyPlaybackStore: SPTAppRemoteDelegate {
    nonisolated func appRemoteDidEstablishConnection(
        _ appRemote: SPTAppRemote
    ) {
        Task { @MainActor in
            self.connectionState = .connected
            self.lastErrorMessage = nil
            // Transport reconnection is NEVER permission to start music.
            // Explicit workout starts issue one request in
            // startLinkedPlaylist, not a second request from this callback.
        }
    }

    nonisolated func appRemote(
        _ appRemote: SPTAppRemote,
        didFailConnectionAttemptWithError error: Error?
    ) {
        Task { @MainActor in
            if let error {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    nonisolated func appRemote(
        _ appRemote: SPTAppRemote,
        didDisconnectWithError error: Error?
    ) {
        Task { @MainActor in
            if let error {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }
}

private struct SpotifyIntervalTrackSearchResponse: Decodable {
    struct Track: Decodable {
        struct Artist: Decodable { let name: String }

        let id: String
        let name: String
        let durationMilliseconds: Int
        let artists: [Artist]
        struct Album: Decodable {
            struct Cover: Decodable { let url: String }
            let images: [Cover]?
        }
        let album: Album?

        enum CodingKeys: String, CodingKey {
            case id, name, artists, album
            case durationMilliseconds = "duration_ms"
        }

        var asIntervalTrack: ATHLTHSpotifyIntervalTrack {
            ATHLTHSpotifyIntervalTrack(
                id: id, title: name,
                artist: artists.map(\.name).joined(separator: ", "),
                durationMilliseconds: durationMilliseconds,
                artworkURL: coverURL
            )
        }

        /// Spotify lists covers largest first; the middle one suits a row.
        private var coverURL: URL? {
            let images = album?.images ?? []
            return (images.dropFirst().first ?? images.first).flatMap { URL(string: $0.url) }
        }
    }
    struct Tracks: Decodable { let items: [Track] }
    let tracks: Tracks
}

private struct SpotifyPlaylistPage: Decodable {
    struct Item: Decodable {
        struct Image: Decodable {
            let url: String
        }

        struct Owner: Decodable {
            let displayName: String?

            enum CodingKeys: String, CodingKey {
                case displayName = "display_name"
            }
        }

        let id: String
        let name: String
        let uri: String
        let images: [Image]
        let owner: Owner?
    }

    let items: [Item]
    let next: String?
}

extension SpotifyPlaybackStore:
    ASWebAuthenticationPresentationContextProviding
{
    nonisolated func presentationAnchor(
        for session: ASWebAuthenticationSession
    ) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }

            if let keyWindow = scenes
                .flatMap(\.windows)
                .first(where: \.isKeyWindow) {
                return keyWindow
            }

            if let window = scenes.first?.windows.first {
                return window
            }

            return ASPresentationAnchor()
        }
    }
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private enum SpotifyPlaybackError: LocalizedError {
    case invalidResponse
    case authorizationExpired
    case authorizationMessage(String)
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return ATHLTHLocalization.choose(english: "Spotify returned an invalid response.", norwegian: "Spotify sendte et ugyldig svar.")
        case .authorizationExpired:
            return "Spotify authorization has expired. Reconnect Spotify."
        case .authorizationMessage(let message):
            return message
        case .httpStatus(let status):
            if status == 503 {
                return ATHLTHLocalization.choose(english: "Spotify is temporarily unavailable. Try again shortly.", norwegian: "Spotify er midlertidig utilgjengelig. Prøv igjen om litt.")
            }
            return ATHLTHLocalization.choose(english: "Spotify request failed (HTTP \(status)).", norwegian: "Spotify-forespørselen mislyktes (HTTP \(status)).")
        }
    }
}
