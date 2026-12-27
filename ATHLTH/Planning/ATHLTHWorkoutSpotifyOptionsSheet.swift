import SwiftUI

/// Spotify for this workout, using the existing authenticated playlist picker.
/// A selection remains in the workout draft until explicitly saved.
struct ATHLTHWorkoutSpotifyOptionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var playlist: SpotifyPlaylistReference?
    @Binding var autoplay: Bool?
    @Binding var intervalTrack: ATHLTHSpotifyIntervalTrack?
    let supportsIntervals: Bool
    var workoutSteps: Binding<[WorkoutTemplateBlock]>? = nil
    @State private var showingPlaylistPicker = false
    @State private var showingIntervalTrackPicker = false
    @State private var showingSmartMusicSetup = false
    @State private var intervalOptionsExpanded = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    playlistCard

                    if let workoutSteps, !workoutSteps.wrappedValue.isEmpty {
                        ATHLTHSpotifyStepMusicList(
                            blocks: workoutSteps,
                            playlistStarts: playlist != nil && autoplay == true
                        )
                    }

                    // Keep existing automatic effort music and smart profiles separate.
                    // Explicit step songs take priority at playback.
                    if supportsIntervals {
                        automaticMusic
                            .padding(14)
                            .athlthPlanCard(radius: 16)
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text(tr(
                            "Your playlist is saved with this workout. On iPhone it can play when the workout starts.",
                            "Spillelisten lagres sammen med økten. På iPhone kan den starte når økten starter."
                        ))
                        Label(tr(
                            "Apple Watch: Start Spotify directly on your Watch, using headphones paired with the Watch. ATHLTH won't autoplay on a previously used Spotify Connect speaker.",
                            "Apple Watch: Start Spotify direkte på klokken, med hodetelefoner koblet til klokken. ATHLTH starter ikke musikk på en tidligere brukt Spotify Connect-høyttaler."
                        ), systemImage: "applewatch")
                    }
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.horizontal, 4)
                    .padding(.top, 10)
                }
                .padding(16)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Music in this workout", "Musikk i økten"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
            .sheet(isPresented: $showingPlaylistPicker) {
                SpotifyPlaylistPickerView(
                    title: tr("Workout playlist", "Spilleliste for økten"),
                    selection: $playlist
                )
            }
            .sheet(isPresented: $showingIntervalTrackPicker) {
                ATHLTHSpotifyIntervalTrackPicker(selection: $intervalTrack)
            }
            .sheet(isPresented: $showingSmartMusicSetup) {
                ATHLTHSpotifySmartMusicSheet(selection: $intervalTrack)
            }
            .onChange(of: playlist?.id) { oldID, newID in
                if newID == nil && oldID != nil { autoplay = false }
                if newID != nil && autoplay == nil { autoplay = true }
            }
        }
    }

    private var playlistCard: some View {
        HStack(spacing: 12) {
            Button {
                showingPlaylistPicker = true
            } label: {
                HStack(spacing: 12) {
                    ATHLTHSpotifyArtworkTile(url: playlist?.artworkURL, symbol: "music.note.list",
                                             size: 56, empty: playlist == nil)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(playlist?.name ?? tr("Choose playlist", "Velg spilleliste"))
                            .font(.headline)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(2)
                        Text(autoplay == true && playlist != nil
                             ? tr("Whole workout · starts automatically", "Hele økten · starter automatisk")
                             : tr("Playlist for the whole workout", "Spilleliste for hele økten"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle(
                tr("Start music with workout", "Start musikk med økten"),
                isOn: Binding(
                    get: { autoplay == true },
                    set: { autoplay = $0 }
                )
            )
            .labelsHidden()
            .disabled(playlist == nil)
            .tint(ATHLTHTrainDesign.bronze)
        }
        .padding(12)
        .athlthPlanCard(radius: 18)
    }

    private var automaticMusic: some View {
        DisclosureGroup(
            isExpanded: $intervalOptionsExpanded
        ) {
            Button {
                showingIntervalTrackPicker = true
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "music.note")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(intervalTrack?.title ?? tr(
                            "Choose a song", "Velg en sang"
                        ))
                            .foregroundStyle(.primary)
                        if let intervalTrack,
                           !intervalTrack.artist.isEmpty ||
                           intervalTrack.durationMilliseconds > 0 {
                            Text([
                                intervalTrack.artist,
                                intervalTrack.durationMilliseconds > 0
                                    ? intervalTrack.durationLabel : ""
                            ].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                showingSmartMusicSetup = true
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "slider.horizontal.3")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Smart music setup", "Smart musikkoppsett"))
                            .foregroundStyle(.primary)
                        if let name = intervalTrack?.smartProfile?.name {
                            Text(name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            if intervalTrack != nil {
                Button(tr("Remove interval music", "Fjern intervallmusikk")) {
                    intervalTrack = nil
                }
                .font(.subheadline)
            }
            Text(tr(
                "Repeat one song or choose from your saved favorites by duration and intensity. iPhone playback is best-effort; Apple Watch is unchanged.",
                "Automatisk musikk på drag brukes når deløkten ikke har en egen sang. Avspilling på iPhone kan bli forsinket. Apple Watch er uendret."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        } label: {
            HStack {
                Label(
                    tr("Automatic interval music", "Automatisk musikk på drag"),
                    systemImage: "waveform"
                )
                Spacer()
                if !intervalOptionsExpanded {
                    Text(intervalTrack == nil
                         ? tr("Off", "Av")
                         : tr("Selected", "Valgt"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}


/// Writes go straight to the same canonical blocks as the step editor.
enum ATHLTHSpotifyStepSongAssignment {
    static func hasSetRests(_ block: WorkoutTemplateBlock) -> Bool {
        block.kind == .exercise && block.groupID == nil && (block.setCount ?? 1) > 1 && (block.restBetweenSetsSeconds ?? 0) > 0
    }

    static func applying(_ song: ATHLTHSpotifyIntervalTrack?, to blocks: [WorkoutTemplateBlock], selectedIDs: Set<UUID>, setRestIDs: Set<UUID> = []) -> [WorkoutTemplateBlock] {
        blocks.map { source in
            var block = source
            if selectedIDs.contains(source.editorDragID) { block.spotifyTrack = song }
            if setRestIDs.contains(source.editorDragID) && hasSetRests(source) { block.spotifySetRestTrack = song }
            return block
        }
    }
}
