import SwiftUI

struct SpotifyPlaylistPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var spotify: SpotifyPlaybackStore

    @Binding var selection: SpotifyPlaylistReference?
    let title: String
    @State private var filterText = ""

    init(
        title: String = ATHLTHLocalization.choose(english: "Choose Playlist", norwegian: "Velg spilleliste"),
        selection: Binding<SpotifyPlaylistReference?>
    ) {
        self.title = title
        _selection = selection
    }

    var body: some View {
        NavigationStack {
            Group {
                if !spotify.isConfigured {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(english: "Spotify Setup Required", norwegian: "Spotify må settes opp"),
                        systemImage: "music.note",
                        description: Text(
                            spotify.setupMessage
                                ?? ATHLTHLocalization.choose(english: "Spotify is not configured for this build.", norwegian: "Spotify er ikke satt opp i denne versjonen.")
                        )
                    )
                } else if !spotify.isConnected {
                    VStack(spacing: 18) {
                        ContentUnavailableView(
                            ATHLTHLocalization.choose(english: "Connect Spotify", norwegian: "Koble til Spotify"),
                            systemImage: "music.note",
                            description: Text(ATHLTHLocalization.choose(
                                english: "Connect Spotify to choose one of your playlists for this workout or program.",
                                norwegian: "Koble til Spotify for å velge en av spillelistene dine til økten eller programmet."
                            ))
                        )

                        Button(ATHLTHLocalization.choose(english: "Connect Spotify", norwegian: "Koble til Spotify")) {
                            spotify.connect()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else if spotify.isRefreshingPlaylists &&
                            spotify.playlists.isEmpty {
                    ProgressView(ATHLTHLocalization.choose(english: "Loading playlists…", norwegian: "Laster spillelister…"))
                } else {
                    playlistCards
                }
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if spotify.isConnected {
                        Button {
                            Task {
                                await spotify.refreshPlaylists()
                            }
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Refresh playlists",
                                    norwegian: "Oppdater spillelister"
                                ),
                                systemImage: "arrow.clockwise"
                            )
                        }
                        .disabled(spotify.isRefreshingPlaylists)
                    }
                }
            }
            .task {
                if spotify.isConnected && spotify.playlists.isEmpty {
                    await spotify.refreshPlaylists()
                }
            }
        }
    }

    private var visiblePlaylists: [SpotifyPlaylistReference] {
        let wanted = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return spotify.playlists }
        return spotify.playlists.filter { $0.name.localizedStandardContains(wanted) }
    }

    private var playlistCards: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    TextField(ATHLTHLocalization.choose(english: "Search your playlists",
                                                        norwegian: "Søk i spillelistene dine"),
                              text: $filterText)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .athlthPlanCard(radius: 14)

                card(
                    title: ATHLTHLocalization.choose(english: "Don't link a playlist",
                                                     norwegian: "Ikke koble spilleliste"),
                    subtitle: ATHLTHLocalization.choose(english: "Spotify stays off for this choice",
                                                        norwegian: "Spotify forblir av for dette valget"),
                    artworkURL: nil, symbol: "speaker.slash", empty: true,
                    selected: selection == nil
                ) {
                    selection = nil
                }

                ForEach(visiblePlaylists) { playlist in
                    card(
                        title: playlist.name,
                        subtitle: playlist.ownerName ?? "",
                        artworkURL: playlist.artworkURL, symbol: "music.note.list", empty: false,
                        selected: selection?.id == playlist.id
                    ) {
                        selection = playlist
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await spotify.refreshPlaylists()
        }
    }

    private func card(
        title: String, subtitle: String, artworkURL: URL?, symbol: String,
        empty: Bool, selected: Bool, choose: @escaping () -> Void
    ) -> some View {
        Button {
            choose()
            dismiss()
        } label: {
            HStack(spacing: 14) {
                ATHLTHSpotifyArtworkTile(url: artworkURL, symbol: symbol, size: 60, empty: empty)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 6)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .athlthPlanCard(radius: 18)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
