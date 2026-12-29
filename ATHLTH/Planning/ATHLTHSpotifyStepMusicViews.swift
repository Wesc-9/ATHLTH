import SwiftUI

/// Where a chosen song or playlist applies.
enum ATHLTHSpotifyMusicScope: Hashable {
    case step(UUID), setRest(UUID), category(WorkoutPhaseKind), efforts, recoveries, everyStep
}

extension ATHLTHSpotifyStepSongAssignment {
    /// The section a step is listed under. A pause without its own section
    /// stays with the main set it interrupts.
    static func section(of block: WorkoutTemplateBlock) -> WorkoutPhaseKind {
        guard let phase = block.phase, phase != .recovery else { return .main }
        return phase
    }

    static func effortIDs(in blocks: [WorkoutTemplateBlock]) -> Set<UUID> {
        Set(ATHLTHPersonalWorkoutSpeedPolicy.workIndices(in: blocks).map { blocks[$0].editorDragID })
    }

    static func recoveryIDs(in blocks: [WorkoutTemplateBlock]) -> Set<UUID> {
        Set(blocks.filter(\.isRestOrActiveRecovery).map(\.editorDragID))
    }

    /// Music for a whole section starts with its first step and keeps playing
    /// until a later step has music of its own.
    static func applying(
        _ song: ATHLTHSpotifyIntervalTrack?,
        scope: ATHLTHSpotifyMusicScope,
        to blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        var plain = song
        plain?.startsCategory = nil
        switch scope {
        case .step(let id):
            return applying(plain, to: blocks, selectedIDs: [id])
        case .setRest(let id):
            return applying(plain, to: blocks, selectedIDs: [], setRestIDs: [id])
        case .efforts:
            return applying(plain, to: blocks, selectedIDs: effortIDs(in: blocks))
        case .recoveries:
            return applying(plain, to: blocks, selectedIDs: recoveryIDs(in: blocks))
        case .everyStep:
            return applying(plain, to: blocks, selectedIDs: Set(blocks.map(\.editorDragID)),
                            setRestIDs: Set(blocks.filter(hasSetRests).map(\.editorDragID)))
        case .category(let phase):
            var result = blocks
            for index in result.indices where section(of: result[index]) == phase
                && result[index].spotifyTrack?.startsCategory == true {
                result[index].spotifyTrack = nil
            }
            if var song, let first = result.firstIndex(where: { section(of: $0) == phase }) {
                song.startsCategory = true
                result[first].spotifyTrack = song
            }
            return result
        }
    }

    static func current(
        scope: ATHLTHSpotifyMusicScope,
        in blocks: [WorkoutTemplateBlock]
    ) -> ATHLTHSpotifyIntervalTrack? {
        switch scope {
        case .step(let id):
            return blocks.first { $0.editorDragID == id }?.spotifyTrack
        case .setRest(let id):
            return blocks.first { $0.editorDragID == id }?.spotifySetRestTrack
        case .category(let phase):
            return blocks.first {
                section(of: $0) == phase && $0.spotifyTrack?.startsCategory == true
            }?.spotifyTrack
        case .efforts, .recoveries, .everyStep:
            let ids = scope == .efforts ? effortIDs(in: blocks)
                : scope == .recoveries ? recoveryIDs(in: blocks) : Set(blocks.map(\.editorDragID))
            let songs = blocks.filter { ids.contains($0.editorDragID) }.map(\.spotifyTrack)
            guard let first = songs.first, songs.allSatisfy({ $0 == first }) else { return nil }
            return first
        }
    }
}

/// The athlete's last choices, saved with the account.
enum ATHLTHSpotifyRecentSongs {
    static let storageName = "spotifyRecentSongs"
    static let limit = 12

    static func adding(
        _ track: ATHLTHSpotifyIntervalTrack,
        to list: [ATHLTHSpotifyIntervalTrack]
    ) -> [ATHLTHSpotifyIntervalTrack] {
        var entry = track
        entry.startsCategory = nil
        entry.stepPlaybackMode = nil
        entry.smartProfile = nil
        return Array(([entry] + list.filter { $0.id != entry.id }).prefix(limit))
    }
}

struct ATHLTHSpotifyArtworkTile: View {
    let url: URL?
    var symbol = "music.note"
    var size: CGFloat = 46
    var empty = false

    var body: some View {
        Group {
            if let url {
                ATHLTHStorageImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(empty ? Color.clear : ATHLTHTheme.accentDeep)
            .overlay {
                if empty {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(ATHLTHPlanDesign.secondaryInk.opacity(0.45),
                                      style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.38, weight: .medium))
                    .foregroundStyle(empty ? ATHLTHPlanDesign.secondaryInk : Color.white)
            }
    }
}

struct ATHLTHSpotifyChip: View {
    let title: String
    let selected: Bool
    var fills = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: 36)
                .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
                .background(selected ? ATHLTHTheme.accentDeep : ATHLTHPlanDesign.surface, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(ATHLTHPlanDesign.secondaryInk.opacity(selected ? 0 : 0.28), lineWidth: 0.8)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Every section and step with its music, chosen where it is shown.
struct ATHLTHSpotifyStepMusicList: View {
    @Binding var blocks: [WorkoutTemplateBlock]
    /// The workout playlist starts by itself, so silent steps still have music.
    var playlistStarts: Bool
    @State private var request: Request?

    private struct Request: Identifiable {
        let id = UUID()
        let scopes: [ATHLTHSpotifyMusicScope]
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var sections: [WorkoutPhaseKind] {
        blocks.reduce(into: []) { found, block in
            let phase = ATHLTHSpotifyStepSongAssignment.section(of: block)
            if !found.contains(phase) { found.append(phase) }
        }
    }

    private var effortCount: Int {
        ATHLTHSpotifyStepSongAssignment.effortIDs(in: blocks).count
    }

    private var wideScopes: [ATHLTHSpotifyMusicScope] {
        (effortCount > 1 ? [.efforts] : []) + (blocks.count > 1 ? [.everyStep] : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(sections) { phase in
                sectionHeader(phase)
                ForEach(Array(blocks.enumerated()).filter {
                    ATHLTHSpotifyStepSongAssignment.section(of: $0.element) == phase
                }, id: \.element.editorDragID) { row in
                    stepRow(row.element, index: row.offset)
                    if ATHLTHSpotifyStepSongAssignment.hasSetRests(row.element) {
                        setRestRow(row.element)
                    }
                }
            }
            if !wideScopes.isEmpty {
                Button {
                    request = Request(scopes: wideScopes)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(effortCount > 1
                             ? tr("Same music on every effort", "Samme sang på alle drag")
                             : tr("Same music on every step", "Samme sang på alle deløkter"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .padding(14)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .athlthPlanCard(radius: 16)
                .padding(.top, 8)
            }
        }
        .sheet(item: $request) { request in
            ATHLTHSpotifyMusicChooser(blocks: $blocks, scopes: request.scopes)
        }
    }

    private func sectionHeader(_ phase: WorkoutPhaseKind) -> some View {
        let music = ATHLTHSpotifyStepSongAssignment.current(scope: .category(phase), in: blocks)
        return HStack(spacing: 10) {
            Text(phase.title)
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            ATHLTHSpotifyChip(
                title: music?.title ?? tr("+ Whole section", "+ Hele kategorien"),
                selected: music != nil
            ) {
                request = Request(scopes: [.category(phase)] + wideScopes)
            }
        }
        .padding(.top, 10)
    }

    private func subtitle(for block: WorkoutTemplateBlock, index: Int) -> String {
        if let song = block.spotifyTrack {
            let kind = song.startsCategory == true ? tr("Starts the section", "Starter kategorien")
                : song.isStepPlaylist ? tr("Own playlist", "Egen spilleliste") : tr("Own song", "Egen sang")
            return "\(kind) · \(song.playbackModeTitle)"
        }
        // Follow the steps before this one the way playback will.
        var ownSong = false
        var shared: ATHLTHSpotifyIntervalTrack?
        for earlier in blocks.prefix(index) {
            if let song = earlier.spotifyTrack {
                if song.startsCategory == true { shared = song }
                ownSong = song.startsCategory != true
            } else if shared != nil || playlistStarts {
                ownSong = false
            }
        }
        if ownSong, let shared {
            return shared.isStepPlaylist ? tr("Back to the section playlist", "Tilbake til kategoriens spilleliste")
                : tr("Back to the section song", "Tilbake til kategoriens sang")
        }
        if ownSong && playlistStarts {
            return tr("Back to the workout playlist", "Tilbake til spillelisten")
        }
        if blocks.prefix(index).contains(where: { $0.spotifyTrack != nil }) {
            return tr("Keeps playing", "Spiller videre")
        }
        return playlistStarts ? tr("From the workout playlist", "Fra spillelisten for økten")
            : tr("Add music", "Legg til musikk")
    }

    private func stepRow(_ block: WorkoutTemplateBlock, index: Int) -> some View {
        let phase = ATHLTHSpotifyStepSongAssignment.section(of: block)
        return musicRow(
            title: ATHLTHWorkoutNameSuggestion.displayStepTitle(block),
            subtitle: subtitle(for: block, index: index),
            song: block.spotifyTrack,
            scopes: [.step(block.editorDragID), .category(phase)] + wideScopes,
            remove: .step(block.editorDragID)
        )
    }

    private func setRestRow(_ block: WorkoutTemplateBlock) -> some View {
        musicRow(
            title: tr("Rest between sets", "Pause mellom sett"),
            subtitle: block.spotifySetRestTrack.map { "\($0.title) · \($0.playbackModeTitle)" }
                ?? tr("Add music", "Legg til musikk"),
            song: block.spotifySetRestTrack,
            scopes: [.setRest(block.editorDragID)] + wideScopes,
            remove: .setRest(block.editorDragID)
        )
        .padding(.leading, 22)
    }

    private func musicRow(
        title: String,
        subtitle: String,
        song: ATHLTHSpotifyIntervalTrack?,
        scopes: [ATHLTHSpotifyMusicScope],
        remove: ATHLTHSpotifyMusicScope
    ) -> some View {
        HStack(spacing: 4) {
            Button {
                request = Request(scopes: scopes)
            } label: {
                HStack(spacing: 12) {
                    ATHLTHSpotifyArtworkTile(
                        url: song?.stepPlaylist?.artworkURL ?? song?.artworkURL,
                        symbol: song == nil ? "plus" : "music.note",
                        empty: song == nil
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(2)
                        if let song {
                            Text([song.title, song.artist].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .lineLimit(1)
                        }
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if song != nil {
                Menu {
                    Button(tr("Change music", "Bytt musikk")) { request = Request(scopes: scopes) }
                    Button(tr("Remove music", "Fjern musikk"), role: .destructive) {
                        blocks = ATHLTHSpotifyStepSongAssignment.applying(nil, scope: remove, to: blocks)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(tr("Music options", "Valg for musikk"))
            }
        }
        .padding(10)
        .athlthPlanCard(radius: 16)
    }
}

/// Search, playlists and recent choices, with the target picked in the same view.
struct ATHLTHSpotifyMusicChooser: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var session: AppSessionStore
    @Binding var blocks: [WorkoutTemplateBlock]
    let scopes: [ATHLTHSpotifyMusicScope]

    private enum Tab: Hashable { case songs, playlists, recent }

    @State private var scope: ATHLTHSpotifyMusicScope
    @State private var tab: Tab = .songs
    @State private var selection: ATHLTHSpotifyIntervalTrack?
    @State private var mode: ATHLTHSpotifyStepPlaybackMode = .continueInOrder
    @State private var playlistStart: ATHLTHSpotifyPlaylistStart = .beginning
    @State private var searchText = ""
    @State private var pastedLink = ""
    @State private var results: [ATHLTHSpotifyIntervalTrack] = []
    @State private var recent: [ATHLTHSpotifyIntervalTrack] = []
    @State private var busy = false
    @State private var message: String?

    init(blocks: Binding<[WorkoutTemplateBlock]>, scopes: [ATHLTHSpotifyMusicScope]) {
        _blocks = blocks
        self.scopes = scopes
        _scope = State(initialValue: scopes.first ?? .everyStep)
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isCategory: Bool {
        if case .category = scope { return true }
        return false
    }

    /// Repeat ends at the next step, so it cannot carry a whole section.
    private var modes: [ATHLTHSpotifyStepPlaybackMode] {
        isCategory ? [.continueInOrder, .shuffle] : ATHLTHSpotifyStepPlaybackMode.allCases
    }

    private func title(of scope: ATHLTHSpotifyMusicScope) -> String {
        switch scope {
        case .step(let id):
            return blocks.first { $0.editorDragID == id }
                .map { ATHLTHWorkoutNameSuggestion.displayStepTitle($0) } ?? tr("This step", "Denne deløkten")
        case .setRest:
            return tr("Rest between sets", "Pause mellom sett")
        case .category(let phase):
            switch phase {
            case .warmup: return tr("Whole warm-up", "Hele oppvarmingen")
            case .main: return tr("Whole main set", "Hele hoveddelen")
            case .recovery: return tr("All recovery", "Alle pauser")
            case .cooldown: return tr("Whole cool-down", "Hele nedtrappingen")
            }
        case .efforts:
            return tr("All efforts", "Alle drag")
        case .recoveries:
            return tr("All recoveries", "Alle pauser")
        case .everyStep:
            return tr("All steps", "Alle deløkter")
        }
    }

    private func modeTitle(_ value: ATHLTHSpotifyStepPlaybackMode) -> String {
        switch value {
        case .continueInOrder: return tr("Play on", "Spill videre")
        case .repeatSong: return tr("Repeat", "Gjenta")
        case .shuffle: return tr("Shuffle", "Tilfeldig")
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Apply to", "Bruk på"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(scopes, id: \.self) { value in
                                ATHLTHSpotifyChip(title: title(of: value), selected: scope == value) {
                                    scope = value
                                }
                            }
                        }
                    }
                    Picker(tr("Source", "Kilde"), selection: $tab) {
                        Text(tr("Songs", "Sanger")).tag(Tab.songs)
                        Text(tr("Playlists", "Spillelister")).tag(Tab.playlists)
                        Text(tr("Recent", "Nylig brukt")).tag(Tab.recent)
                    }
                    .pickerStyle(.segmented)

                    switch tab {
                    case .songs: songs
                    case .playlists: playlists
                    case .recent: recents
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Choose music", "Velg musikk"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) { applyBar }
            .onAppear {
                recent = AccountLocalStorage.read(
                    [ATHLTHSpotifyIntervalTrack].self,
                    name: ATHLTHSpotifyRecentSongs.storageName,
                    userID: session.profile.userID
                ) ?? []
                loadCurrent()
            }
            .onChange(of: scope) { _, _ in
                if selection == nil { loadCurrent() }
                if !modes.contains(mode) { mode = .continueInOrder }
            }
            .task(id: query) {
                // Search while typing, without one request for every letter.
                do { try await Task.sleep(for: .milliseconds(450)) }
                catch { return }
                await search()
            }
        }
    }

    private var songs: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                TextField(tr("Song or artist", "Sang eller artist"), text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { Task { await search() } }
                if busy {
                    ProgressView()
                } else if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Clear search", "Tøm søket"))
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .athlthPlanCard(radius: 14)

            if let message {
                Label(message, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                if !spotify.isConnected {
                    Button(tr("Connect Spotify", "Koble til Spotify")) { spotify.connect() }
                        .font(.subheadline.weight(.semibold))
                }
            }
            ForEach(results) { track in resultRow(track) }

            DisclosureGroup(tr("Or paste a link", "Eller lim inn lenke")) {
                TextField(tr("Spotify track link", "Spotify-lenke til sangen"), text: $pastedLink)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .athlthPlanCard(radius: 12)
                Button(tr("Use this song", "Bruk denne sangen")) {
                    Task { await importLink() }
                }
                .disabled(busy || ATHLTHSpotifyIntervalCuePolicy.validSpotifyTrackID(pastedLink) == nil)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .font(.subheadline)
            .padding(.top, 6)
        }
    }

    @ViewBuilder private var playlists: some View {
        if !spotify.isConnected {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Connect Spotify to see your playlists.",
                        "Koble til Spotify for å se spillelistene dine."))
                    .font(.subheadline)
                Button(tr("Connect Spotify", "Koble til Spotify")) { spotify.connect() }
                    .font(.subheadline.weight(.semibold))
            }
        } else if spotify.playlists.isEmpty {
            Group {
                if spotify.isRefreshingPlaylists {
                    ProgressView(tr("Loading playlists…", "Laster spillelister…"))
                } else {
                    Text(tr("No playlists found.", "Fant ingen spillelister."))
                        .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 90)
            .task { await spotify.refreshPlaylists() }
        } else {
            LazyVStack(spacing: 8) {
                ForEach(spotify.playlists) { playlist in
                    resultRow(.playlist(playlist, start: playlistStart, mode: mode))
                }
            }
        }
    }

    @ViewBuilder private var recents: some View {
        if recent.isEmpty {
            Text(tr("Music you choose shows up here.", "Musikken du velger dukker opp her."))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 90)
        } else {
            ForEach(recent) { track in resultRow(track) }
        }
    }

    private func resultRow(_ track: ATHLTHSpotifyIntervalTrack) -> some View {
        let selected = selection?.id == track.id
        let detail = track.isStepPlaylist
            ? [tr("Playlist", "Spilleliste"), track.artist]
            : [track.artist, track.durationMilliseconds > 0 ? track.durationLabel : ""]
        return Button {
            selection = track
        } label: {
            HStack(spacing: 12) {
                ATHLTHSpotifyArtworkTile(
                    url: track.stepPlaylist?.artworkURL ?? track.artworkURL,
                    symbol: track.isStepPlaylist ? "music.note.list" : "music.note"
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                    Text(detail.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .lineLimit(1)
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
        .athlthPlanCard(radius: 16)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var applyBar: some View {
        VStack(spacing: 8) {
            if selection?.isStepPlaylist == true {
                HStack(spacing: 8) {
                    ForEach(ATHLTHSpotifyPlaylistStart.allCases) { value in
                        ATHLTHSpotifyChip(title: value.title, selected: playlistStart == value, fills: true) {
                            playlistStart = value
                        }
                    }
                }
            }
            if selection != nil {
                HStack(spacing: 8) {
                    ForEach(modes) { value in
                        ATHLTHSpotifyChip(title: modeTitle(value), selected: mode == value, fills: true) {
                            mode = value
                        }
                    }
                }
            }
            Button {
                apply()
            } label: {
                Text(selection == nil ? tr("Pick a song or playlist", "Velg en sang eller spilleliste")
                     : tr("Apply to ", "Bruk på ") + title(of: scope))
                    .font(.headline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.accentDeep)
            .disabled(selection == nil)
            if ATHLTHSpotifyStepSongAssignment.applying(nil, scope: scope, to: blocks) != blocks {
                Button(tr("Remove music", "Fjern musikk"), role: .destructive) {
                    blocks = ATHLTHSpotifyStepSongAssignment.applying(nil, scope: scope, to: blocks)
                    dismiss()
                }
                .font(.subheadline)
            }
        }
        .padding(16)
        .background(.regularMaterial)
    }

    private func loadCurrent() {
        let current = ATHLTHSpotifyStepSongAssignment.current(scope: scope, in: blocks)
        selection = current
        mode = current?.stepPlaybackMode ?? .continueInOrder
        playlistStart = current?.playlistStart ?? .beginning
        if !modes.contains(mode) { mode = .continueInOrder }
    }

    private func apply() {
        guard var track = selection else { return }
        track.stepPlaybackMode = mode
        if track.isStepPlaylist { track.playlistStart = playlistStart }
        blocks = ATHLTHSpotifyStepSongAssignment.applying(track, scope: scope, to: blocks)
        AccountLocalStorage.write(
            ATHLTHSpotifyRecentSongs.adding(track, to: recent),
            name: ATHLTHSpotifyRecentSongs.storageName,
            userID: session.profile.userID
        )
        dismiss()
    }

    @MainActor
    private func search() async {
        let asked = query
        guard asked.count >= 2 else {
            results = []
            message = nil
            return
        }
        busy = true
        defer { if asked == query { busy = false } }
        do {
            let found = try await spotify.searchIntervalTracks(asked)
            guard asked == query else { return }
            results = found
            message = found.isEmpty ? tr("No songs found.", "Fant ingen sanger.") : nil
        } catch {
            guard !Task.isCancelled, asked == query else { return }
            results = []
            message = tr("Spotify search is unavailable. You can also paste a song link.",
                         "Spotify-søk er utilgjengelig. Du kan også lime inn en sanglenke.")
        }
    }

    @MainActor
    private func importLink() async {
        busy = true
        defer { busy = false }
        do {
            let track = try await spotify.resolveIntervalTrackLink(pastedLink)
            selection = track
            results = [track]
            pastedLink = ""
            message = nil
        } catch {
            message = tr("Could not read this Spotify track. Check your Spotify connection.",
                         "Kunne ikke hente sangen. Kontroller Spotify-tilkoblingen.")
        }
    }
}

/// The same music screen for a saved run before it starts, where step choices
/// are kept by position in the athlete's own options.
struct ATHLTHRunningSpotifyOptionsSheet: View {
    @Binding var options: ATHLTHWorkoutPersonalOptions
    // Preview steps get new identities every time they are built, so one
    // snapshot is kept while the sheet is open.
    @State private var blocks: [WorkoutTemplateBlock]

    init(options: Binding<ATHLTHWorkoutPersonalOptions>, steps: [WorkoutTemplateBlock]) {
        _options = options
        _blocks = State(initialValue: options.wrappedValue.applyingStepSongs(to: steps))
    }

    var body: some View {
        ATHLTHWorkoutSpotifyOptionsSheet(
            playlist: $options.spotifyPlaylist,
            autoplay: $options.spotifyAutoplayOnStart,
            intervalTrack: $options.spotifyIntervalTrack,
            supportsIntervals: true,
            workoutSteps: $blocks
        )
        .onChange(of: blocks) { _, updated in
            options.stepSongs = Dictionary(uniqueKeysWithValues: updated.enumerated().compactMap { index, block in
                block.spotifyTrack.map { (index, $0) }
            })
        }
    }
}
