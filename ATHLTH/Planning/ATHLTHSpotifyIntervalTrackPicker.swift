import SwiftUI

/// Opened only when the athlete explicitly asks for interval music.
/// Spotify remains an optional accessory, never part of the workout flow.
struct ATHLTHSpotifyIntervalTrackPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @Binding var selection: ATHLTHSpotifyIntervalTrack?
    var forWorkoutStep = false
    var showsPlaybackMode = true
    var allowsPlaylist = true
    @State private var playlist: SpotifyPlaylistReference?
    @State private var playlistStart: ATHLTHSpotifyPlaylistStart = .beginning
    @State private var showingPlaylistPicker = false
    @State private var playbackMode: ATHLTHSpotifyStepPlaybackMode = .continueInOrder

    @State private var searchText = ""
    @State private var pastedLink = ""
    @State private var results: [ATHLTHSpotifyIntervalTrack] = []
    @State private var busy = false
    @State private var message: String?

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            Form {
                if forWorkoutStep && allowsPlaylist {
                    Section {
                        Button {
                            showingPlaylistPicker = true
                        } label: {
                            HStack {
                                Label(tr("Playlist", "Spilleliste"), systemImage: "music.note.list")
                                Spacer()
                                Text(playlist?.name ?? tr("Choose", "Velg")).foregroundStyle(.secondary)
                            }
                        }
                        if let playlist {
                            Picker(tr("Start playlist", "Start spillelisten"), selection: $playlistStart) {
                                ForEach(ATHLTHSpotifyPlaylistStart.allCases) { start in
                                    Text(start.title).tag(start)
                                }
                            }
                            Picker(tr("Playlist playback", "Avspilling av spilleliste"), selection: $playbackMode) {
                                ForEach(ATHLTHSpotifyStepPlaybackMode.allCases) { mode in
                                    Text(mode == .repeatSong ? tr("Repeat playlist", "Gjenta spillelisten") : mode.title).tag(mode)
                                }
                            }
                            Button(tr("Use playlist", "Bruk spillelisten")) {
                                selection = .playlist(playlist, start: playlistStart, mode: playbackMode)
                                dismiss()
                            }
                        }
                    }
                }
                if forWorkoutStep && showsPlaybackMode {
                    Section {
                        Picker(tr("Playback", "Avspilling"), selection: $playbackMode) {
                            ForEach(ATHLTHSpotifyStepPlaybackMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        if selection != nil && selection?.isStepPlaylist != true {
                            Button(tr("Save playback setting", "Lagre avspillingsvalg")) {
                                if let track = selection { selection = configured(track) }
                                dismiss()
                            }
                        }
                    }
                }
                Section {
                    HStack(spacing: 9) {
                        TextField(
                            tr("Song or artist", "Sang eller artist"),
                            text: $searchText
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit {
                            guard searchText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else { return }
                            Task { await search() }
                        }

                        Button {
                            Task { await search() }
                        } label: {
                            if busy {
                                ProgressView()
                            } else {
                                Image(systemName: "magnifyingglass")
                            }
                        }
                        .disabled(busy || searchText.trimmingCharacters(
                            in: .whitespacesAndNewlines
                        ).count < 2)
                        .accessibilityLabel(tr("Find songs", "Finn sanger"))
                    }

                    ForEach(results) { track in
                        Button {
                            selection = configured(track)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "music.note")
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                                    .frame(width: 25)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(track.title)
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Text(track.artist)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                Text(track.durationLabel)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(tr("Choose a song", "Velg sang"))
                } footer: {
                    Text(forWorkoutStep
                         ? tr("The song is requested when the selected workout step starts. The workout never waits for Spotify.", "Sangen forsøkes startet når den valgte deløkten starter. Treningsøkten venter aldri på Spotify.")
                         : tr("A selected song is requested from the beginning for every work interval. The workout never waits for Spotify.", "Den valgte sangen forsøkes startet fra begynnelsen ved hvert arbeidsdrag. Treningsøkten venter aldri på Spotify."))
                }

                Section {
                    TextField(
                        tr("Spotify track link", "Spotify-lenke til sangen"),
                        text: $pastedLink
                    )
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    Button(tr("Use this song", "Bruk denne sangen")) {
                        Task { await importLink() }
                    }
                    .disabled(
                        busy || ATHLTHSpotifyIntervalCuePolicy
                            .validSpotifyTrackID(pastedLink) == nil
                    )
                } header: {
                    Text(tr("Or paste a link", "Eller lim inn lenke"))
                }

                if let message {
                    Section {
                        Label(message, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onAppear {
                playbackMode = selection?.stepPlaybackMode ?? .continueInOrder
                playlist = selection?.stepPlaylist
                playlistStart = selection?.playlistStart ?? .beginning
            }
            .sheet(isPresented: $showingPlaylistPicker) {
                SpotifyPlaylistPickerView(title: tr("Choose playlist", "Velg spilleliste"), selection: $playlist)
            }
            .navigationTitle(forWorkoutStep && allowsPlaylist ? tr("Choose music", "Velg musikk") : tr("Choose song", "Velg sang"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
        }
    }

    private func configured(_ source: ATHLTHSpotifyIntervalTrack) -> ATHLTHSpotifyIntervalTrack {
        var track = source
        if forWorkoutStep && showsPlaybackMode { track.stepPlaybackMode = playbackMode }
        return track
    }

    @MainActor
    private func search() async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            results = try await spotify.searchIntervalTracks(searchText)
            if results.isEmpty {
                message = tr("No songs found.", "Fant ingen sanger.")
            }
        } catch {
            results = []
            message = tr(
                "Spotify search is unavailable. You can also paste a song link.",
                "Spotify-søk er utilgjengelig. Du kan også lime inn en sanglenke."
            )
        }
    }

    @MainActor
    private func importLink() async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            selection = configured(try await spotify.resolveIntervalTrackLink(pastedLink))
            dismiss()
        } catch {
            message = tr(
                "Could not read this Spotify track. Check your Spotify connection.",
                "Kunne ikke hente sangen. Kontroller Spotify-tilkoblingen."
            )
        }
    }
}
