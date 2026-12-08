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
    @State private var showingStepSongs = false
    @State private var showingPlaylistPicker = false
    @State private var showingIntervalTrackPicker = false
    @State private var showingSmartMusicSetup = false
    @State private var intervalOptionsExpanded = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showingPlaylistPicker = true
                    } label: {
                        HStack {
                            Label(tr("Playlist", "Spilleliste"), systemImage: "music.note.list")
                            Spacer()
                            Text(playlist?.name ?? tr("Choose", "Velg"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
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
                    .disabled(playlist == nil)
                    .tint(ATHLTHTrainDesign.bronze)
                }

                if let workoutSteps {
                    Section {
                        Button {
                            showingStepSongs = true
                        } label: {
                            HStack {
                                Label(tr("Music for workout steps", "Musikk per deløkt"), systemImage: "music.note")
                                Spacer()
                                let count = workoutSteps.wrappedValue.filter { $0.spotifyTrack != nil }.count + workoutSteps.wrappedValue.filter { ATHLTHSpotifyStepSongAssignment.hasSetRests($0) && $0.spotifySetRestTrack != nil }.count
                                Text(count == 0 ? tr("Choose", "Velg") : "\(count)")
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(workoutSteps.wrappedValue.isEmpty)
                    } footer: {
                        Text(tr("Choose a song or playlist and the steps that should start it.", "Velg sang eller spilleliste og hvilke deløkter som skal starte musikken."))
                    }
                }

                // Keep existing automatic effort music and smart profiles separate.
                // Explicit step songs take priority at playback.
                if supportsIntervals {
                Section {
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

                Section {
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
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Spotify")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
            .sheet(isPresented: $showingStepSongs) {
                if let workoutSteps {
                    ATHLTHSpotifyStepSongsView(blocks: workoutSteps)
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
}


/// Batch assignment writes directly to the same canonical blocks as the
/// individual step editor; selecting a song alone never changes the workout.
struct ATHLTHSpotifyStepSongsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var blocks: [WorkoutTemplateBlock]
    @State private var selectedIDs: Set<UUID> = []
    @State private var selectedSetRestIDs: Set<UUID> = []
    @State private var track: ATHLTHSpotifyIntervalTrack?
    @State private var playbackMode: ATHLTHSpotifyStepPlaybackMode = .continueInOrder
    @State private var playlistStart: ATHLTHSpotifyPlaylistStart = .beginning
    @State private var playlist: SpotifyPlaylistReference?
    @State private var showingPlaylistPicker = false
    @State private var showingSongPicker = false
    @State private var confirmRemoval = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func ids(in phase: WorkoutPhaseKind) -> Set<UUID> {
        Set(blocks.filter { selectionPhase($0) == phase }.map(\.editorDragID))
    }

    private func selectionPhase(_ block: WorkoutTemplateBlock) -> WorkoutPhaseKind {
        block.isRestOrActiveRecovery ? .recovery : block.resolvedPhase
    }

    private func toggle(_ ids: Set<UUID>) {
        if ids.isSubset(of: selectedIDs) { selectedIDs.subtract(ids) }
        else { selectedIDs.formUnion(ids) }
    }

    private var validSelection: Set<UUID> {
        selectedIDs.intersection(Set(blocks.map(\.editorDragID)))
    }
    private var setRestIDs: Set<UUID> {
        Set(blocks.filter(ATHLTHSpotifyStepSongAssignment.hasSetRests).map(\.editorDragID))
    }
    private var validSetRestSelection: Set<UUID> {
        selectedSetRestIDs.intersection(setRestIDs)
    }
    private var selectedCount: Int { validSelection.count + validSetRestSelection.count }
    private var allSelected: Bool {
        !blocks.isEmpty && validSelection.count == blocks.count && validSetRestSelection == setRestIDs
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showingSongPicker = true
                    } label: {
                        HStack {
                            Image(systemName: "music.note")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track?.isStepPlaylist == false ? (track?.title ?? tr("Choose a song", "Velg en sang")) : tr("Choose a song", "Velg en sang")).foregroundStyle(.primary)
                                if let track, !track.isStepPlaylist { Text(track.artist).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                    Button {
                        showingPlaylistPicker = true
                    } label: {
                        HStack {
                            Image(systemName: "music.note.list")
                            Text(track?.isStepPlaylist == true ? (track?.title ?? tr("Choose playlist", "Velg spilleliste")) : tr("Choose playlist", "Velg spilleliste"))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                    if track?.isStepPlaylist == true {
                        Picker(tr("Start playlist", "Start spillelisten"), selection: $playlistStart) {
                            ForEach(ATHLTHSpotifyPlaylistStart.allCases) { start in
                                Text(start.title).tag(start)
                            }
                        }
                    }
                    Picker(tr("Playback", "Avspilling"), selection: $playbackMode) {
                        ForEach(ATHLTHSpotifyStepPlaybackMode.allCases) { mode in
                            Text(track?.isStepPlaylist == true && mode == .repeatSong ? tr("Repeat playlist", "Gjenta spillelisten") : mode.title).tag(mode)
                        }
                    }
                } header: {
                    Text(tr("Music source", "Musikkvalg"))
                } footer: {
                    Text(tr("Repeat ends at the next step. A fixed start with shuffle starts from the beginning before Spotify shuffles the rest.", "Gjentakelse avsluttes ved neste deløkt. Ved fast start med tilfeldig avspilling starter spillelisten fra begynnelsen før Spotify blander resten."))
                }
                Section {
                    Button {
                        if allSelected { selectedIDs.removeAll(); selectedSetRestIDs.removeAll() }
                        else { selectedIDs = Set(blocks.map(\.editorDragID)); selectedSetRestIDs = setRestIDs }
                    } label: {
                        Label(tr("Select all steps", "Velg alle deløkter"),
                              systemImage: allSelected ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.plain)
                    ForEach(WorkoutPhaseKind.allCases) { phase in
                        let phaseIDs = ids(in: phase)
                        if !phaseIDs.isEmpty {
                            Button {
                                toggle(phaseIDs)
                            } label: {
                                HStack {
                                    Image(systemName: phaseIDs.isSubset(of: selectedIDs) ? "checkmark.circle.fill" : "circle")
                                    Text(phase.title).fontWeight(.semibold)
                                    Spacer()
                                    Text("\(phaseIDs.intersection(selectedIDs).count)/\(phaseIDs.count)").font(.caption).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.plain)
                            ForEach(Array(blocks.enumerated()).filter { selectionPhase($0.element) == phase }, id: \.element.editorDragID) { row in
                                let block = row.element
                                Button {
                                    toggle([block.editorDragID])
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: selectedIDs.contains(block.editorDragID) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(selectedIDs.contains(block.editorDragID) ? ATHLTHTrainDesign.bronze : Color.secondary)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("\(row.offset + 1). " + ATHLTHWorkoutNameSuggestion.displayStepTitle(block))
                                                .foregroundStyle(.primary)
                                                .strikethrough(false)
                                            if block.isRestOrActiveRecovery {
                                                Text((block.isActiveRecovery ? tr("Active recovery", "Aktiv pause") : tr("Rest", "Pause")) + (block.durationSeconds.map { " · " + ATHLTHWorkoutDurationEstimator.conciseDuration($0) } ?? ""))
                                                    .font(.caption).foregroundStyle(.secondary)
                                            }
                                            if let song = block.spotifyTrack {
                                                Label(song.title + " · " + song.playbackModeTitle, systemImage: "music.note")
                                                    .font(.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }.padding(.leading, 12)
                                }.buttonStyle(.plain)
                                .accessibilityAddTraits(selectedIDs.contains(block.editorDragID) ? .isSelected : [])
                            }
                        }
                    }
                    if !setRestIDs.isEmpty {
                        Button {
                            if setRestIDs.isSubset(of: selectedSetRestIDs) { selectedSetRestIDs.removeAll() }
                            else { selectedSetRestIDs.formUnion(setRestIDs) }
                        } label: {
                            Label(tr("Rest between sets", "Pauser mellom sett"), systemImage: setRestIDs.isSubset(of: selectedSetRestIDs) ? "checkmark.circle.fill" : "circle")
                                .fontWeight(.semibold)
                        }.buttonStyle(.plain)
                        ForEach(blocks.filter(ATHLTHSpotifyStepSongAssignment.hasSetRests), id: \.editorDragID) { block in
                            Button {
                                if selectedSetRestIDs.contains(block.editorDragID) { selectedSetRestIDs.remove(block.editorDragID) }
                                else { selectedSetRestIDs.insert(block.editorDragID) }
                            } label: {
                                HStack {
                                    Image(systemName: selectedSetRestIDs.contains(block.editorDragID) ? "checkmark.circle.fill" : "circle")
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(block.title).strikethrough(false)
                                        Text("\((block.setCount ?? 1) - 1) × " + ATHLTHWorkoutDurationEstimator.conciseDuration(block.restBetweenSetsSeconds ?? 0))
                                            .font(.caption).foregroundStyle(.secondary)
                                        if let song = block.spotifySetRestTrack {
                                            Text(song.title + " · " + song.playbackModeTitle).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                }.padding(.leading, 12)
                            }.buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text(tr("Choose workout steps", "Velg deløkter"))
                } footer: {
                    Text(tr("Music is requested at the start of each selected step. Other steps keep their own music.", "Musikken forsøkes startet ved hver valgte deløkt. Andre deløkter beholder sin egen musikk."))
                }
                Section {
                    Button {
                        confirmRemoval = true
                    } label: {
                        Label(tr("Remove song from selected steps", "Fjern musikk fra valgte deløkter"), systemImage: "minus.circle")
                    }
                    .disabled(!blocks.contains { (validSelection.contains($0.editorDragID) && $0.spotifyTrack != nil) || (validSetRestSelection.contains($0.editorDragID) && $0.spotifySetRestTrack != nil) })
                }
            }
            .navigationTitle(tr("Music for workout steps", "Musikk per deløkt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard var track else { return }
                    track.stepPlaybackMode = playbackMode
                    if track.isStepPlaylist { track.playlistStart = playlistStart }
                    blocks = ATHLTHSpotifyStepSongAssignment.applying(track, to: blocks, selectedIDs: validSelection, setRestIDs: validSetRestSelection)
                    dismiss()
                } label: {
                    Text(tr("Apply to selected steps", "Legg til i valgte deløkter") + " (\(selectedCount))")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
                .disabled(track == nil || selectedCount == 0)
                .padding(16)
                .background(.regularMaterial)
            }
            .sheet(isPresented: $showingSongPicker) {
                ATHLTHSpotifyIntervalTrackPicker(selection: $track, forWorkoutStep: true, showsPlaybackMode: false, allowsPlaylist: false)
            }
            .sheet(isPresented: $showingPlaylistPicker) {
                SpotifyPlaylistPickerView(title: tr("Choose playlist", "Velg spilleliste"), selection: $playlist)
            }
            .onChange(of: playlist) { _, value in
                if let value { track = .playlist(value, start: playlistStart, mode: playbackMode) }
                else if track?.isStepPlaylist == true { track = nil }
            }
            .onChange(of: track) { _, value in
                if value?.isStepPlaylist == false { playlist = nil }
            }
            .confirmationDialog(tr("Remove songs from selected steps?", "Fjerne musikk fra valgte deløkter?"), isPresented: $confirmRemoval, titleVisibility: .visible) {
                Button(tr("Remove", "Fjern"), role: .destructive) {
                    blocks = ATHLTHSpotifyStepSongAssignment.applying(nil, to: blocks, selectedIDs: validSelection, setRestIDs: validSetRestSelection)
                    selectedIDs.removeAll()
                    selectedSetRestIDs.removeAll()
                }
            }
        }
    }
}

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
