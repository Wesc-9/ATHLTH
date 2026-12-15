import Foundation
import MapKit
import PhotosUI
import SwiftUI

/// Keep ambiguous start/end names out of the top workout-style card.
enum ATHLTHRouteHeroPresentation {
    static func endpointSubtitle(start: String?, finish: String?) -> String? {
        guard let start = start?.trimmingCharacters(in: .whitespacesAndNewlines),
              let finish = finish?.trimmingCharacters(in: .whitespacesAndNewlines),
              !start.isEmpty, !finish.isEmpty,
              start.localizedCaseInsensitiveCompare(finish) != .orderedSame
        else { return nil }
        return "\(start) → \(finish)"
    }
}

/// An endpoint is the saved route coordinate, never the user's current location.
/// Legacy route names such as "Min posisjon" must not masquerade as addresses.
enum ATHLTHRouteEndpointAddressPresentation {
    static func usableStoredName(_ value: String?) -> String? {
        guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        let key = name.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "nb_NO")
        )
        let placeholders: Set<String> = [
            "min posisjon", "my location", "current location",
            "din posisjon", "your location", "kartposisjon",
            "map position", "start", "finish", "mal", "mål"
        ]
        return placeholders.contains(key) ? nil : name
    }

    static func coordinateText(_ coordinate: CLLocationCoordinate2D?) -> String? {
        guard let coordinate, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        return String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
    }

    static func name(
        resolvedAddress: String?,
        storedName: String?,
        coordinate: CLLocationCoordinate2D?
    ) -> String {
        if let resolvedAddress = usableStoredName(resolvedAddress) {
            return resolvedAddress
        }
        if let storedName = usableStoredName(storedName) {
            return storedName
        }
        return coordinateText(coordinate) ??
            ATHLTHLocalization.choose(
                english: "Address unavailable", norwegian: "Adresse ikke tilgjengelig"
            )
    }

    static func address(from placemark: CLPlacemark) -> String? {
        let street = [placemark.thoroughfare, placemark.subThoroughfare]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return RunRouteAddressPresentation.name(
            street: street,
            fallbackName: placemark.name,
            locality: placemark.locality ?? placemark.subAdministrativeArea
        )
    }
}

struct RouteDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.athlthStudioFullscreenEditing) private var studioFullscreenEditing
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var publicTrailDiscovery:
        PublicTrailDiscoveryStore

    @StateObject private var attempts = RouteAttemptStore()
    @StateObject private var publicTrailAttempts =
        PublicTrailAttemptStore()
    @StateObject private var discovery = RouteDiscoveryStore()
    @StateObject private var downloaded = ATHLTHDownloadedRouteStore()
    @StateObject private var routeLocation = HomeLocationStore()

    let route: TrainingRoute
    var ghostCompetitionSetup = false
    var onSelect: ((TrainingRoute) -> Void)? = nil

    @State private var coverSelection: PhotosPickerItem?
    @State private var coverError: String?
    @State private var coverBusy = false
    @State private var terrainValues: [Double]?
    @State private var terrainLoading = false
    @State private var terrainFailed = false
    @State private var showingDeleteConfirmation = false
    @State private var showingFullLeaderboard = false
    @State private var showingAllPersonalAttempts = false
    @State private var showingOfflineMap = false
    @State private var showingInteractiveMap = false
    @State private var routeDetailScrolling = false
    @State private var snapshotScrollID = UUID()
    @State private var cachedOfflinePreview: UIImage?
    @State private var routeHasTurnaround = false
    @State private var editingTitle = false
    @State private var draftTitle = ""
    @State private var watchMessage: String?
    @State private var watchError: String?
    @State private var startingGhostAttemptID: UUID?
    @State private var showingTargetGhost = false
    @State private var publicTrailMetadata: PublicTrailRecord?
    @State private var similarTrails: [PublicTrailRecord] = []
    @State private var loadingSimilarTrails = false
    @State private var showingSimilarTrails = false
    @State private var routeToStart: TrainingRoute?
    @State private var selectedAttemptDirection: ATHLTHRouteAttemptDirection = .forward
    @State private var showingMetadataEditor = false
    @State private var showingRouteSharingOptions = false
    @State private var pendingRouteVisibility: ProfileVisibility?
    @State private var pendingHideSharedStart = false
    @State private var pendingHideSharedEnd = false
    @State private var draftSurfaces: [String: Int] = [:]
    @State private var kartverketSurface: String?
    @State private var resolvedOriginalStartAddress: String?
    @State private var resolvedOriginalFinishAddress: String?

    private var currentRoute: TrainingRoute {
        session.savedRoutes.first {
            $0.id == route.id
        } ?? route
    }

    private var isOwner: Bool {
        currentRoute.ownerID == session.profile.userID
    }

    private var isPublicTrail: Bool {
        currentRoute.routeSource == "openstreetmap" ||
        currentRoute.routeSource == "kartverket_turrutebasen" ||
        currentRoute.ownerID ==
            PublicTrailRecord.publicSourceOwnerID ||
        currentRoute.sharedSourceOwnerID ==
            PublicTrailRecord.publicSourceOwnerID
    }

    private var publicTrailID: UUID {
        currentRoute.sharedSourceRouteID ??
            currentRoute.id
    }

    private var attemptCount: Int {
        isPublicTrail
            ? publicTrailAttempts.attempts.count
            : attempts.attempts.count
    }

    private var isSyncingAttempts: Bool {
        isPublicTrail
            ? publicTrailAttempts.isSyncingHealth
            : attempts.isSyncingHealth
    }

    private var attemptErrorMessage: String? {
        isPublicTrail
            ? publicTrailAttempts.errorMessage
            : attempts.errorMessage
    }

    private var leaderboardAvailable: Bool {
        !isPublicTrail ||
            publicTrailAttempts.leaderboardEnabled
    }

    private var savedCopy: TrainingRoute? {
        if isOwner {
            return currentRoute
        }

        return session.savedRoutes.first {
            $0.sharedSourceRouteID == currentRoute.id
        }
    }

    private var allRouteAttempts: [RouteAttemptRecord] {
        isPublicTrail ? publicTrailAttempts.attempts : attempts.attempts
    }

    private var leaderboard: [RouteAttemptRecord] {
        ATHLTHRouteAttemptDirectionPolicy.bestByAthlete(
            allRouteAttempts,
            direction: selectedAttemptDirection
        )
    }

    private var topThree: [RouteAttemptRecord] {
        Array(leaderboard.prefix(3))
    }

    private var allOwnAttempts: [RouteAttemptRecord] {
        ATHLTHRouteAttemptDirectionPolicy.personalHistory(
            allRouteAttempts, userID: session.profile.userID
        )
    }

    /// Visible attempts include legacy runs even if the direction is unknown;
    /// those runs still cannot qualify for the GPS-verified leaderboard.
    private var ownAttempts: [RouteAttemptRecord] {
        ATHLTHRouteAttemptDirectionPolicy.visiblePersonalHistory(
            allRouteAttempts,
            direction: selectedAttemptDirection,
            userID: session.profile.userID
        )
    }

    private var historicalAttemptsWithoutDirection: [RouteAttemptRecord] {
        allOwnAttempts.filter {
            ($0.direction ?? .unknown) == .unknown
        }
    }

    private var personalProgress:
        (best: RouteAttemptRecord?, latest: RouteAttemptRecord?, gainSeconds: Double?) {
        ATHLTHRouteAttemptDirectionPolicy.personalProgress(
            allRouteAttempts,
            direction: selectedAttemptDirection,
            userID: session.profile.userID
        )
    }

    private var ownBest: RouteAttemptRecord? { personalProgress.best }

    private var ownLatest: RouteAttemptRecord? { personalProgress.latest }

    private var ownRank: Int? {
        guard let index = leaderboard.firstIndex(
            where: { $0.userID == session.profile.userID }
        ) else { return nil }
        return index + 1
    }

    private var ghostOpponentCard: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Velg motstander").font(.headline)
                NavigationLink {
                    TargetGhostSetupView(route: directedRoute)
                } label: {
                    Label("Digital motstander · sluttid eller tempo", systemImage: "timer")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                ForEach(ownAttempts.filter { $0.leaderboardEligible && $0.activityType == "running" }) { attempt in
                    Button {
                        Task { await startGhostRace(attempt: attempt) }
                    } label: {
                        HStack {
                            Label(attempt.startedAt.formatted(date: .abbreviated, time: .omitted), systemImage: "person.crop.circle")
                            Spacer()
                            Text(clock(attempt.durationSeconds)).monospacedDigit()
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(startingGhostAttemptID != nil || phoneWorkout.active != nil)
                }
                if ownAttempts.filter({ $0.leaderboardEligible && $0.activityType == "running" }).isEmpty {
                    Text("Ingen kvalifiserte egne ruteforsøk tilgjengelig ennå.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if leaderboardAvailable {
                    let eligible = leaderboard.filter {
                        $0.userID != session.profile.userID &&
                        $0.activityType == "running" && $0.leaderboardEligible &&
                        $0.durationSeconds.isFinite && (60...86_400).contains($0.durationSeconds)
                    }
                    let friends = eligible.filter { social.isMutualFollow($0.userID) }
                    Divider()
                    Text("Synlige ruterekorder").font(.subheadline.weight(.semibold))
                    Text("Bruk en synlig sluttid som digital fartsholder. Ingen GPS-spor eller private helsedata deles.")
                        .font(.caption).foregroundStyle(.secondary)
                    if !friends.isEmpty {
                        Text("Venner").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(Array(friends.prefix(10))) { attempt in
                            ghostTimeOpponent(attempt)
                        }
                    }
                    Text("Resultatliste").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    let others = eligible.filter { !social.isMutualFollow($0.userID) }
                    if let record = others.first {
                        ghostTimeOpponent(record, record: true)
                        ForEach(Array(others.dropFirst().prefix(9))) { attempt in
                            ghostTimeOpponent(attempt)
                        }
                    } else if friends.isEmpty {
                        Text("Ingen synlige, kvalifiserte rutetider ennå.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func ghostTimeOpponent(_ attempt: RouteAttemptRecord, record: Bool = false) -> some View {
        NavigationLink {
            TargetGhostSetupView(
                route: directedRoute,
                challengeTitle: "Måltid · " + attempt.athleteName,
                suggestedDurationSeconds: attempt.durationSeconds
            )
        } label: {
            HStack {
                routeAttemptAvatar(attempt)
                VStack(alignment: .leading, spacing: 3) {
                    Text(attempt.athleteName)
                    if record {
                        Text("Raskeste øvrige synlige tid").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(clock(attempt.durationSeconds)).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption)
            }
        }.buttonStyle(.plain)
    }

    private var routeCoverEditor: some View {
        HStack(spacing: 12) {
            ATHLTHRoutePreviewCover(route: currentRoute)
            VStack(alignment: .leading, spacing: 5) {
                Text(ATHLTHLocalization.choose(english: "Route cover", norwegian: "Rutebilde"))
                    .font(.headline)
                Text(ATHLTHLocalization.choose(
                    english: "Photos sync across devices, are checked for safety and follow the route’s visibility.",
                    norwegian: "Bilder synkroniseres, sikkerhetskontrolleres og følger rutens synlighet."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                HStack(spacing: 14) {
                    PhotosPicker(selection: $coverSelection, matching: .images) {
                        Label(ATHLTHLocalization.choose(english: "Choose photo", norwegian: "Velg bilde"), systemImage: "photo")
                    }
                    Button {
                        let account = session.profile.userID
                        let routeID = currentRoute.id
                        coverBusy = true
                        Task {
                            defer { coverBusy = false }
                            do {
                                try await ATHLTHRoutePreviewCoverStore.remove(accountID: account, routeID: routeID)
                                coverError = nil
                            } catch { coverError = error.localizedDescription }
                        }
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Use map", norwegian: "Bruk kart"))
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .disabled(coverBusy)
                if coverBusy { ProgressView().controlSize(.small) }
                if !coverBusy, let legacy = ATHLTHRoutePreviewCoverStore.legacyData(
                    accountID: session.profile.userID, routeID: currentRoute.id
                ) {
                    Button(ATHLTHLocalization.choose(english: "Sync existing photo", norwegian: "Synkroniser eksisterende bilde")) {
                        let account = session.profile.userID
                        let routeID = currentRoute.id
                        coverBusy = true
                        Task {
                            defer { coverBusy = false }
                            do {
                                try await ATHLTHRoutePreviewCoverStore.save(legacy, accountID: account, routeID: routeID)
                                coverError = nil
                            } catch { coverError = error.localizedDescription }
                        }
                    }
                    .font(.caption.weight(.semibold))
                }
                if let coverError {
                    Text(coverError).font(.caption2).foregroundStyle(.red)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 17))
        .task(id: coverSelection) {
            guard let selection = coverSelection, !coverBusy else { return }
            coverBusy = true
            defer { coverBusy = false }
            let account = session.profile.userID
            let routeID = currentRoute.id
            do {
                guard let data = try await selection.loadTransferable(type: Data.self),
                      !Task.isCancelled, session.profile.userID == account,
                      currentRoute.id == routeID, isOwner else { return }
                try await ATHLTHRoutePreviewCoverStore.save(data, accountID: account, routeID: routeID)
                coverError = nil
                coverSelection = nil
            } catch {
                if !Task.isCancelled { coverError = error.localizedDescription }
            }
        }
    }

    private var routePrimaryContent: some View {
        ScrollView {
            // Build 147: UUID-matched crash symbolication identified this
            // LazyVStack's generic metadata instantiation (line 350).
            // Erase each stable, single-card type independently so the
            // aggregate does not recursively encode every card's view tree.
            // Keep lazy mounting, card order and visibility conditions intact.
            LazyVStack(spacing: 16) {
                AnyView(overviewCard)
                if onSelect == nil && isOwner && !isPublicTrail && currentRoute.sharedSourceRouteID == nil {
                    AnyView(routeCoverEditor)
                }
                if ghostCompetitionSetup && onSelect == nil {
                    AnyView(ghostOpponentCard)
                }
                AnyView(mapCard)
                AnyView(startDirectionsCard)
                AnyView(elevationCard)
                AnyView(routeSurfacesCard)

                if isPublicTrail {
                    AnyView(trailIntelligenceCard)
                }

                if onSelect == nil && isOwner {
                    AnyView(privacyCard)
                }

                AnyView(performanceCard)
                AnyView(leaderboardCard)
                AnyView(attemptsCard)
                if onSelect == nil { AnyView(actionsCard) }
            }
            .padding()
            .padding(.bottom, 80)
            .frame(maxWidth: studioFullscreenEditing ? .infinity : 760)
            .frame(maxWidth: .infinity)
        }
        .onScrollPhaseChange { _, phase in
            routeDetailScrolling = phase.isScrolling
            RouteMapSnapshotCache.setScrolling(
                phase.isScrolling, owner: snapshotScrollID
            )
        }
        .background(
            LinearGradient(
                colors: [
                    ATHLTHTheme.canvasTop,
                    ATHLTHTheme.canvasBottom
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Route details", norwegian: "Rutedetaljer"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if downloaded.has(currentRoute) {
                        showingOfflineMap.toggle()
                    } else {
                        Task { await downloadRouteToDevice() }
                    }
                } label: {
                    if downloaded.downloadingRouteID != nil {
                        ProgressView()
                    } else {
                        Image(systemName: downloaded.has(currentRoute)
                              ? "checkmark.circle.fill" : "arrow.down.to.line")
                    }
                }
                .disabled(downloaded.downloadingRouteID != nil)
                .accessibilityLabel(downloaded.has(currentRoute)
                    ? ATHLTHLocalization.choose(
                        english: showingOfflineMap ? "Show normal map" : "Show offline map",
                        norwegian: showingOfflineMap ? "Vis vanlig kart" : "Vis offlinekart"
                    )
                    : ATHLTHLocalization.choose(
                        english: "Download route", norwegian: "Last ned rute"
                    ))
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Save the route and map preview for use without coverage.",
                    norwegian: "Lagrer GPS-sporet og kartvisningen for bruk uten dekning."
                ))
                .contextMenu {
                    if downloaded.has(currentRoute) {
                        Button(role: .destructive) {
                            downloaded.remove(currentRoute)
                            cachedOfflinePreview = nil
                            showingOfflineMap = false
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Remove offline download",
                                norwegian: "Fjern nedlastingen"
                            ), systemImage: "trash")
                        }
                    }
                }
            }
            if onSelect == nil && isOwner {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            draftTitle = currentRoute.title
                            editingTitle = true
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Rename route", norwegian: "Endre rutenavn"
                                ),
                                systemImage: "pencil"
                            )
                        }

                        if currentRoute.sharedSourceRouteID == nil && !isPublicTrail {
                        Button {
                            beginMetadataEdit()
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Edit surface",
                                    norwegian: "Rediger underlag"
                                ),
                                systemImage: "tag"
                            )
                        }
                        }

                        NavigationLink {
                            ChallengeCreationView(
                                preselectedRouteID: currentRoute.id
                            )
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Create challenge", norwegian: "Opprett utfordring"
                                ),
                                systemImage: "trophy.fill"
                            )
                        }

                        Divider()

                        Button(role: .destructive) {
                            showingDeleteConfirmation = true
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Delete route", norwegian: "Slett rute"
                                ),
                                systemImage: "trash"
                            )
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }

    var body: some View {
        routePrimaryContent
        .tint(ATHLTHTheme.accentDeep)
        .task(id: currentRoute.id) {
            downloaded.load(userID: session.profile.userID)
            refreshOfflinePreview()
            let coordinates = currentRoute.coordinates.sorted {
                $0.sequence < $1.sequence
            }.map(\.coordinate)
            routeHasTurnaround =
                ATHLTHRouteDirectionGeometry.turnaroundIndex(coordinates) != nil
            routeLocation.start()
            await prepareRouteData()
        }
        .task(id: currentRoute.id) {
            await resolveEndpointAddresses()
        }
        .task(id: currentRoute.id) {
            terrainValues = ATHLTHRouteTerrainElevation.cached(currentRoute)
            if currentRoute.visibility == .publicProfile,
               currentRoute.hideSharedStartNearHome != true,
               currentRoute.hideSharedEndNearHome != true {
                await loadTerrainElevation()
            }
        }
        .onDisappear {
            routeLocation.stop()
            RouteMapSnapshotCache.setScrolling(false, owner: snapshotScrollID)
        }
        .onChange(of: session.profile.userID) { _, userID in
            downloaded.load(userID: userID)
            refreshOfflinePreview()
        }
        .refreshable {
            await prepareRouteData(forceHealthSync: true)
        }
        .confirmationDialog(
            "Delete \(currentRoute.title)?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Route", role: .destructive) {
                Task {
                    await deleteRoute()
                }
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "The saved route will be removed. Planned workouts keep their workout data, but the deleted route will no longer be attached."
            )
        }
        .alert(
            "Rename Route",
            isPresented: $editingTitle
        ) {
            TextField("Route name", text: $draftTitle)

            Button("Save") {
                updateTitle()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose the name shown in Routes and challenges.")
        }
        .sheet(isPresented: $showingRouteSharingOptions) {
            routeSharingOptionsSheet
        }
        .sheet(isPresented: $showingMetadataEditor) {
            NavigationStack {
                ScrollView {
                    ATHLTHRouteMetadataForm(
                        surfacePercentages: $draftSurfaces,
                        sourceSurface: kartverketSurface
                    )
                }
                .navigationTitle(ATHLTHLocalization.choose(
                    english: "Route details", norwegian: "Rutedetaljer"
                ))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Cancel", norwegian: "Avbryt"
                        )) { showingMetadataEditor = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Save", norwegian: "Lagre"
                        )) { saveRouteMetadata() }
                    }
                }
            }
        }
        .sheet(
            isPresented:
                $showingTargetGhost
        ) {
            NavigationStack {
                TargetGhostSetupView(
                    route: currentRoute
                )
            }
        }
        .sheet(
            isPresented:
                $showingSimilarTrails
        ) {
            NavigationStack {
                List(similarTrails) { trail in
                    NavigationLink {
                        RouteDetailView(
                            route: trail.trainingRoute
                        )
                    } label: {
                        HStack(spacing: 12) {
                            Image(
                                systemName: "map.fill"
                            )
                            .foregroundStyle(
                                ATHLTHTheme.vitality
                            )
                            .frame(width: 34, height: 34)
                            .background(
                                ATHLTHTheme.vitalitySoft,
                                in: RoundedRectangle(
                                    cornerRadius: 10,
                                    style: .continuous
                                )
                            )

                            VStack(
                                alignment: .leading,
                                spacing: 3
                            ) {
                                Text(trail.name)
                                    .font(
                                        .subheadline
                                            .weight(.semibold)
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme.primaryText
                                    )

                                Text(
                                    similarTrailSubtitle(
                                        trail
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme.mutedText
                                )
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .navigationTitle("Similar Routes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(
                        placement: .topBarTrailing
                    ) {
                        Button("Done") {
                            showingSimilarTrails = false
                        }
                    }
                }
            }
            .presentationDetents([
                .medium,
                .large
            ])
        }
        .fullScreenCover(isPresented: $showingInteractiveMap) {
            SavedRouteFullscreenMap(route: directedRoute)
        }
        .athlthStudioEditor(item: $routeToStart, useFullScreen: studioFullscreenEditing) { route in
            ATHLTHRouteQuickTrainSheet(route: route)
        }
        .sheet(isPresented: $showingAllPersonalAttempts) {
            NavigationStack {
                List {
                    ForEach(
                        allRouteAttempts
                            .filter { $0.userID == session.profile.userID }
                            .sorted { $0.startedAt > $1.startedAt }
                    ) { attempt in
                        VStack(alignment: .leading, spacing: 4) {
                            attemptRow(attempt)
                            Text((attempt.direction ?? .unknown).title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationTitle(ATHLTHLocalization.choose(
                    english: "My attempts", norwegian: "Mine forsøk"
                ))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Done", norwegian: "Ferdig"
                        )) { showingAllPersonalAttempts = false }
                    }
                }
            }
        }
        .sheet(isPresented: $showingFullLeaderboard) {
            NavigationStack {
                fullLeaderboard
                    .navigationTitle("Leaderboard")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                showingFullLeaderboard = false
                            }
                        }
                    }
            }
        }
        .alert(
            "ATHLTH",
            isPresented: Binding(
                get: {
                    watchMessage != nil ||
                    watchError != nil ||
                    attemptErrorMessage != nil ||
                    discovery.errorMessage != nil ||
                    downloaded.errorMessage != nil
                },
                set: { visible in
                    if !visible {
                        watchMessage = nil
                        watchError = nil
                        attempts.errorMessage = nil
                        publicTrailAttempts.errorMessage = nil
                        discovery.errorMessage = nil
                        downloaded.errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(
                watchError ??
                attemptErrorMessage ??
                discovery.errorMessage ??
                downloaded.errorMessage ??
                watchMessage ??
                ""
            )
        }
    }

    private var directedRoute: TrainingRoute {
        selectedAttemptDirection == .reverse
            ? ATHLTHExploreRoutePolicy.reversedForWorkout(currentRoute)
            : currentRoute
    }

    private var routeStartCoordinate: CLLocationCoordinate2D? {
        ATHLTHRouteDetailsPolicy.ordered(directedRoute).first?.coordinate
    }

    private var routeEndCoordinate: CLLocationCoordinate2D? {
        ATHLTHRouteDetailsPolicy.ordered(directedRoute).last?.coordinate
    }

    private var routeStartDisplayName: String {
        ATHLTHRouteEndpointAddressPresentation.name(
            resolvedAddress: selectedAttemptDirection == .reverse
                ? resolvedOriginalFinishAddress : resolvedOriginalStartAddress,
            storedName: directedRoute.startName,
            coordinate: routeStartCoordinate
        )
    }

    private var routeFinishDisplayName: String {
        ATHLTHRouteEndpointAddressPresentation.name(
            resolvedAddress: selectedAttemptDirection == .reverse
                ? resolvedOriginalStartAddress : resolvedOriginalFinishAddress,
            storedName: directedRoute.endName,
            coordinate: routeEndCoordinate
        )
    }

    /// Reverse-geocode the route's saved endpoints, not live GPS position.
    /// Two lookups run once when the detail view opens; reverse direction only
    /// swaps their labels without issuing additional requests.
    @MainActor
    private func resolveEndpointAddresses() async {
        resolvedOriginalStartAddress = nil
        resolvedOriginalFinishAddress = nil

        let points = ATHLTHRouteDetailsPolicy.ordered(currentRoute)
        guard let start = points.first?.coordinate,
              let finish = points.last?.coordinate,
              CLLocationCoordinate2DIsValid(start),
              CLLocationCoordinate2DIsValid(finish) else { return }

        let startAddress = await reverseGeocodeRoutePoint(start)
        guard !Task.isCancelled else { return }
        resolvedOriginalStartAddress = startAddress

        let startLocation = CLLocation(latitude: start.latitude, longitude: start.longitude)
        let finishLocation = CLLocation(latitude: finish.latitude, longitude: finish.longitude)
        if startLocation.distance(from: finishLocation) < 35 {
            resolvedOriginalFinishAddress = startAddress
        } else {
            let finishAddress = await reverseGeocodeRoutePoint(finish)
            guard !Task.isCancelled else { return }
            resolvedOriginalFinishAddress = finishAddress
        }
    }

    @MainActor
    private func reverseGeocodeRoutePoint(_ coordinate: CLLocationCoordinate2D) async -> String? {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemark = try? await geocoder.reverseGeocodeLocation(
            location, preferredLocale: Locale(identifier: "nb_NO")
        ).first else { return nil }
        return ATHLTHRouteEndpointAddressPresentation.address(from: placemark)
    }

    private var distanceToStartKilometers: Double? {
        guard let location = routeLocation.location,
              let start = routeStartCoordinate,
              CLLocationCoordinate2DIsValid(start) else { return nil }
        return location.distance(from: CLLocation(
            latitude: start.latitude, longitude: start.longitude
        )) / 1_000
    }

    private var measuredRouteElevation: ATHLTHRouteMiniElevationPolicy.Summary {
        ATHLTHRouteMiniElevationPolicy.summary(for: currentRoute, published: publicTrailMetadata)
    }

    private var resolvedTerrainSummary: ATHLTHRouteMiniElevationPolicy.Summary? {
        guard measuredRouteElevation.ascentMeters == nil, let terrainValues else { return nil }
        return ATHLTHRouteMiniElevationPolicy.terrainSummary(terrainValues)
    }

    private var resolvedProfileSamples: [Double] {
        if let terrain = resolvedTerrainSummary { return terrain.profile }
        return measuredRouteElevation.profile
    }

    private func loadTerrainElevation() async {
        guard !terrainLoading, measuredRouteElevation.ascentMeters == nil else { return }
        let route = currentRoute
        let account = session.profile.userID
        terrainLoading = true
        terrainFailed = false
        defer { terrainLoading = false }
        let result = await ATHLTHRouteTerrainElevation.load(route)
        guard !Task.isCancelled, currentRoute.id == route.id,
              session.profile.userID == account else { return }
        terrainValues = result
        terrainFailed = result == nil
    }

    private var resolvedWalkEstimate: TimeInterval? {
        if let seconds = publicTrailMetadata?.estimatedWalkSeconds,
           seconds > 0 { return seconds }
        if let seconds = currentRoute.expectedTravelTimeSeconds,
           seconds > 0,
           currentRoute.routeSource?.contains("apple_maps_walking") == true {
            return seconds
        }
        return ATHLTHRouteDetailsPolicy.estimateSeconds(
            distanceKilometers: currentRoute.distanceKilometers,
            running: false
        )
    }

    private var resolvedRunEstimate: TimeInterval? {
        if let seconds = publicTrailMetadata?.estimatedRunSeconds,
           seconds > 0 { return seconds }
        return ATHLTHRouteDetailsPolicy.estimateSeconds(
            distanceKilometers: currentRoute.distanceKilometers,
            running: true
        )
    }

    private var routeTypeTitle: String {
        if let shape = publicTrailMetadata?.routeShape?.lowercased() {
            switch shape {
            case "loop", "circuit": return ATHLTHRouteDetailsPolicy.Shape.loop.label
            case "out-and-back", "out_and_back", "return":
                return ATHLTHRouteDetailsPolicy.Shape.outAndBack.label
            case "point-to-point", "point_to_point", "linear":
                return ATHLTHRouteDetailsPolicy.Shape.pointToPoint.label
            default: break
            }
        }
        return ATHLTHRouteDetailsPolicy.shape(currentRoute).label
    }

    private func beginMetadataEdit() {
        guard isOwner, !isPublicTrail,
              currentRoute.sharedSourceRouteID == nil else { return }
        draftSurfaces = currentRoute.surfacePercentages ?? [:]
        if ATHLTHRouteDetailsPolicy.cleanedSurfaces(draftSurfaces).isEmpty {
            let raw = ATHLTHRouteDetailsPolicy.kartverketSurfaceRaw(
                for: currentRoute, candidates: publicTrailDiscovery.trails)
            draftSurfaces = ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages(raw)
            kartverketSurface = draftSurfaces.isEmpty ? ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel(raw) : nil
        }
        showingMetadataEditor = true
    }

    private func saveRouteMetadata() {
        guard isOwner, !isPublicTrail,
              currentRoute.sharedSourceRouteID == nil else { return }
        session.updateSavedRouteMetadata(
            currentRoute.id,
            tags: currentRoute.tags ?? [],
            surfacePercentages: draftSurfaces
        )
        showingMetadataEditor = false
        if let updated = session.savedRoutes.first(where: { $0.id == currentRoute.id }) {
            Task {
                await discovery.publish(updated)
            }
        }
    }

    private func openDirectionsToStart() {
        guard let start = routeStartCoordinate,
              CLLocationCoordinate2DIsValid(start) else { return }
        let destination = MKMapItem(placemark: MKPlacemark(coordinate: start))
        destination.name = routeStartDisplayName
        _ = destination.openInMaps(
            launchOptions: [
                MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking
            ]
        )
    }

    private var offlineRouteSnapshot: UIImage? {
        // The downloaded bitmap is read once, not decoded every time a
        // location or performance metric causes SwiftUI to recompute cards.
        selectedAttemptDirection == .forward ? cachedOfflinePreview : nil
    }

    private func refreshOfflinePreview() {
        guard downloaded.has(currentRoute) else {
            cachedOfflinePreview = nil
            return
        }
        let id = downloaded.downloadedIDs.contains(currentRoute.id)
            ? currentRoute.id : (currentRoute.sharedSourceRouteID ?? currentRoute.id)
        cachedOfflinePreview = ATHLTHDownloadedRouteStore.snapshot(
            routeID: id, userID: session.profile.userID
        )
    }

    private func downloadRouteToDevice() async {
        guard await downloaded.download(
            currentRoute,
            for: session.profile.userID
        ) else { return }
        // For remote routes, a private saved copy also makes the GPS track
        // available from My Routes after relaunching without internet.
        if !isOwner && savedCopy == nil {
            session.saveSharedRoute(
                currentRoute,
                sourceOwnerID: currentRoute.ownerID,
                sourceRouteID: currentRoute.id
            )
        }
        refreshOfflinePreview()
        showingOfflineMap = true
    }

    /// Map is secondary to the workout-style route overview. Keep its
    /// preview static inside the scroll view; the full map remains interactive.
    private var mapCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "map")
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    Text(ATHLTHLocalization.choose(
                        english: "Route map", norwegian: "Rutekart"
                    ))
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    Spacer(minLength: 4)
                    if downloaded.has(currentRoute) {
                        Label(ATHLTHLocalization.choose(
                            english: "Saved offline", norwegian: "Lagret offline"
                        ), systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                }

                if currentRoute.coordinates.count >= 2 {
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if showingOfflineMap && downloaded.has(currentRoute) {
                                if let image = offlineRouteSnapshot {
                                    GeometryReader { bounds in
                                        Image(uiImage: image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: bounds.size.width, height: bounds.size.height)
                                            .clipped()
                                    }
                                } else {
                                    RouteMapSnapshotThumbnail(
                                        route: directedRoute,
                                        height: 300,
                                        allowsLiveSnapshot: false
                                    )
                                }
                            } else {
                                RouteMapSnapshotThumbnail(
                                    route: directedRoute,
                                    height: 300,
                                    allowsLiveSnapshot: !routeDetailScrolling
                                )
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: studioFullscreenEditing ? 420 : 300)
                        .clipped()
                        .contentShape(Rectangle())
                        .onTapGesture { showingInteractiveMap = true }
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Open interactive route map",
                            norwegian: "Åpne interaktivt rutekart"
                        ))

                        Button {
                            showingInteractiveMap = true
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Open map", norwegian: "Åpne kart"
                            ), systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 10)
                            .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(12)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 17))

                    if routeHasTurnaround {
                        HStack(spacing: 14) {
                            Label(ATHLTHLocalization.choose(
                                english: "Outbound", norwegian: "Ut"
                            ), systemImage: "arrow.up.right")
                            .foregroundStyle(ATHLTHTheme.premiumGold)

                            Label(ATHLTHLocalization.choose(
                                english: "Return", norwegian: "Retur"
                            ), systemImage: "arrow.down.left")
                            .foregroundStyle(ATHLTHTheme.accentDeep)

                            Spacer(minLength: 3)
                            Text(ATHLTHLocalization.choose(
                                english: "Follow the arrows",
                                norwegian: "Følg pilene"
                            ))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 3)
                    }
                } else {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(
                            english: "No route geometry", norwegian: "Mangler rutetrasé"
                        ),
                        systemImage: "map",
                        description: Text(ATHLTHLocalization.choose(
                            english: "A route map is unavailable for this item.",
                            norwegian: "Kartet er ikke tilgjengelig for denne ruten."
                        ))
                    )
                    .frame(minHeight: 180)
                }
            }
        }
    }

    /// Compact directions without repeating the full route metrics above.
    private var startDirectionsCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Start and finish", norwegian: "Start og mål"
                        ),
                        systemImage: "mappin.and.ellipse"
                    )
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.primaryText)

                    Spacer(minLength: 6)

                    Button(action: openDirectionsToStart) {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Directions", norwegian: "Veibeskrivelse"
                            ),
                            systemImage: "arrow.up.right"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                    .buttonStyle(.plain)
                    .disabled(routeStartCoordinate.map(
                        CLLocationCoordinate2DIsValid
                    ) != true)
                    .accessibilityHint(ATHLTHLocalization.choose(
                        english: "Open directions in Apple Maps",
                        norwegian: "Åpner veibeskrivelse i Apple Kart"
                    ))
                }

                HStack(alignment: .center, spacing: 10) {
                    routePointLabel(
                        ATHLTHLocalization.choose(
                            english: "Start", norwegian: "Start"
                        ),
                        name: routeStartDisplayName
                    )
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.premiumGold)
                    routePointLabel(
                        ATHLTHLocalization.choose(
                            english: "Finish", norwegian: "Mål"
                        ),
                        name: routeFinishDisplayName
                    )
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(
                    ATHLTHPlanDesign.selectedSurface,
                    in: RoundedRectangle(cornerRadius: 14)
                )
            }
        }
    }

    private func routePointLabel(_ label: String, name: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var elevationCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Elevation profile", norwegian: "Høydeprofil"
                    ),
                    systemImage: "mountain.2"
                )
                .font(.headline)

                let samples = resolvedProfileSamples
                if samples.count >= 2 {
                    elevationProfileView(samples)
                    HStack(spacing: 10) {
                        if let minimum = samples.min() {
                            metric(
                                title: ATHLTHLocalization.choose(
                                    english: "Lowest", norwegian: "Lavest"
                                ),
                                value: "\(Int(minimum.rounded())) m",
                                icon: "arrow.down"
                            )
                        }
                        if let maximum = samples.max() {
                            metric(
                                title: ATHLTHLocalization.choose(
                                    english: "Highest", norwegian: "Høyest"
                                ),
                                value: "\(Int(maximum.rounded())) m",
                                icon: "arrow.up"
                            )
                        }
                    }
                    if let ascent = resolvedElevationGain {
                        Text(ATHLTHLocalization.choose(
                            english: "Total ascent: \(Int(ascent.rounded())) m",
                            norwegian: "Samlet stigning: \(Int(ascent.rounded())) m"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                } else {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "No measured elevation profile is available for this route.",
                            norwegian: "Ingen målt høydeprofil er tilgjengelig for denne ruten."
                        ),
                        systemImage: "info.circle"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }

                if resolvedTerrainSummary != nil {
                    Text(ATHLTHLocalization.choose(
                        english: "Estimated terrain heights · Kartverket",
                        norwegian: "Estimerte terrenghøyder · Kartverket"
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                } else if measuredRouteElevation.ascentMeters == nil {
                    if terrainLoading {
                        ProgressView(ATHLTHLocalization.choose(english: "Loading elevation…", norwegian: "Henter høydedata…"))
                            .font(.caption)
                    } else {
                        Button {
                            Task { await loadTerrainElevation() }
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Get terrain elevation", norwegian: "Hent terrenghøyder"), systemImage: "mountain.2")
                        }
                        .font(.caption.weight(.semibold))
                        Text(ATHLTHLocalization.choose(
                            english: "Route coordinates are sent to Kartverket to estimate terrain heights.",
                            norwegian: "Rutens koordinater sendes til Kartverket for å estimere terrenghøyder."
                        ))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        if terrainFailed {
                            Text(ATHLTHLocalization.choose(
                                english: "Elevation data unavailable for this route.",
                                norwegian: "Høydedata er ikke tilgjengelige for denne ruten."
                            ))
                            .font(.caption2)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    }
                }
            }
        }
    }

    private var routeSurfacesCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Surface",
                            norwegian: "Underlag"
                        ),
                        systemImage: "road.lanes"
                    )
                    .font(.headline)
                    Spacer(minLength: 4)
                    if isOwner && !isPublicTrail &&
                       currentRoute.sharedSourceRouteID == nil {
                        Button {
                            beginMetadataEdit()
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Edit", norwegian: "Rediger"
                                ),
                                systemImage: "pencil"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                }

                let manual = ATHLTHRouteDetailsPolicy.cleanedSurfaces(currentRoute.surfacePercentages ?? [:])
                let raw = publicTrailMetadata?.source == "kartverket_turrutebasen"
                    ? publicTrailMetadata?.surfaceSummary
                    : ATHLTHRouteDetailsPolicy.kartverketSurfaceRaw(for: currentRoute, candidates: publicTrailDiscovery.trails)
                let surfaces = manual.isEmpty ? ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages(raw) : manual
                let unknown = ATHLTHRouteDetailsPolicy.unclassifiedPercent(surfaces)
                if !surfaces.isEmpty {
                    GeometryReader { geometry in
                        HStack(spacing: 0) {
                            ForEach(ATHLTHRouteSurface.allCases) { surface in
                                let percent = surfaces[surface.rawValue] ?? 0
                                if percent > 0 {
                                    Rectangle()
                                        .fill(surfaceTint(surface))
                                        .frame(
                                            width: max(0, geometry.size.width *
                                                CGFloat(percent) / 100)
                                        )
                                }
                            }
                            if unknown > 0 {
                                Rectangle()
                                    .fill(Color.gray.opacity(0.32))
                                    .frame(width: geometry.size.width *
                                        CGFloat(unknown) / 100)
                            }
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 12)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 112), spacing: 9)],
                        alignment: .leading,
                        spacing: 9
                    ) {
                        ForEach(ATHLTHRouteSurface.allCases) { surface in
                            if let percent = surfaces[surface.rawValue], percent > 0 {
                                Label("\(surface.title) \(percent) %",
                                      systemImage: "circle.fill")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(surfaceTint(surface))
                            }
                        }
                        if unknown > 0 {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Unknown \(unknown) %",
                                    norwegian: "Ukjent \(unknown) %"
                                ),
                                systemImage: "circle.fill"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    if manual.isEmpty {
                        Text(ATHLTHLocalization.choose(english: "Surface estimate · Kartverket", norwegian: "Underlagsestimat · Kartverket"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if let summary = kartverketSurface ?? (
                    publicTrailMetadata?.source == "kartverket_turrutebasen"
                        ? ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel(publicTrailMetadata?.surfaceSummary)
                        : publicTrailMetadata?.surfaceSummary
                ), !summary.isEmpty {
                    Text(kartverketSurface != nil || publicTrailMetadata?.source == "kartverket_turrutebasen"
                         ? summary + " · Kartverket" : summary)
                        .font(.subheadline.weight(.medium))
                    Text(ATHLTHLocalization.choose(
                        english: "Source describes the surface but not its percentage.",
                        norwegian: "Kilden angir underlag, men ikke prosentfordeling."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                } else {
                    Text(ATHLTHLocalization.choose(
                        english: "Surface unknown",
                        norwegian: "Underlag ukjent"
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }


            }
        }
    }

    private func surfaceTint(_ surface: ATHLTHRouteSurface) -> Color {
        switch surface {
        case .asphalt: ATHLTHTheme.accentDeep
        case .gravel: ATHLTHTheme.premiumGold
        case .trail: ATHLTHTheme.accent
        case .dirt: .brown
        case .track: .orange
        case .other: .gray
        }
    }

    /// First card mirrors ATHLTH's compact workout overview: important
    /// exercise/run information first, then the route map, then deeper data.
    /// The route's workout starts through the shared Basic Quick Train motor.
    private var overviewCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 8) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "ROUTE", norwegian: "RUTE"
                        ),
                        systemImage: "figure.run"
                    )
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(ATHLTHTheme.accentDeep)

                    Spacer(minLength: 6)

                    if isPublicTrail {
                        Label(ATHLTHLocalization.choose(
                            english: "Public trail", norwegian: "Offentlig tursti"
                        ), systemImage: "map.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    } else {
                        visibilityBadge(currentRoute.visibility)
                    }

                    if publicTrailMetadata?.athlthVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(ATHLTHTheme.premiumGold)
                            .accessibilityLabel("ATHLTH verified")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(currentRoute.title)
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    if let endpoints = ATHLTHRouteHeroPresentation.endpointSubtitle(
                        start: routeStartDisplayName, finish: routeFinishDisplayName
                    ) {
                        Text(endpoints)
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .lineLimit(2)
                    } else if let description = publicTrailMetadata?.osmDescription,
                              !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .lineLimit(2)
                    }
                }

                HStack(alignment: .top, spacing: 5) {
                    routeHeroStat(
                        ATHLTHLocalization.choose(
                            english: "Distance", norwegian: "Distanse"
                        ),
                        value: String(
                            format: "%.1f km", currentRoute.distanceKilometers
                        ),
                        icon: "point.topleft.down.to.point.bottomright.curvepath",
                        prominent: true
                    )
                    Rectangle()
                        .fill(ATHLTHTheme.divider)
                        .frame(width: 1, height: 64)
                    routeHeroStat(
                        ATHLTHLocalization.choose(
                            english: "Running", norwegian: "Løping"
                        ),
                        value: resolvedRunEstimate.map(compactDuration) ?? "—",
                        icon: "figure.run"
                    )
                    Rectangle()
                        .fill(ATHLTHTheme.divider)
                        .frame(width: 1, height: 64)
                    routeHeroStat(
                        ATHLTHLocalization.choose(
                            english: "Walking", norwegian: "Gange"
                        ),
                        value: resolvedWalkEstimate.map(compactDuration) ?? "—",
                        icon: "figure.walk"
                    )
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity)
                .background(
                    ATHLTHPlanDesign.selectedSurface,
                    in: RoundedRectangle(cornerRadius: 17)
                )
                .accessibilityElement(children: .contain)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { routeQuickFacts }
                    VStack(alignment: .leading, spacing: 9) {
                        routeQuickFacts
                    }
                }

                if !trailCharacteristics.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(trailCharacteristics, id: \.self) { trait in
                                Text(trait)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(ATHLTHTheme.accentDeep)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 27)
                                    .background(
                                        ATHLTHPlanDesign.selectedSurface,
                                        in: Capsule()
                                    )
                            }
                        }
                    }
                }

                Button {
                    if let onSelect {
                        onSelect(currentRoute)
                    } else {
                        routeToStart = directedRoute
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: onSelect == nil ? "play.fill" : "plus")
                        Text(onSelect == nil
                             ? ATHLTHLocalization.choose(english: "Start workout", norwegian: "Start økt")
                             : ATHLTHLocalization.choose(english: "Add to workout", norwegian: "Legg til i økten"))
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 17)
                    .frame(maxWidth: .infinity, minHeight: 49)
                    .background(
                        ATHLTHTrainDesign.bronze.gradient,
                        in: RoundedRectangle(cornerRadius: 14)
                    )
                }
                .buttonStyle(.plain)
                .disabled(onSelect == nil && phoneWorkout.active != nil)
                .opacity(onSelect == nil && phoneWorkout.active != nil ? 0.5 : 1)
                .accessibilityIdentifier(onSelect == nil ? "route-start-workout" : "route-add-to-workout")
                .accessibilityHint(onSelect == nil
                    ? ATHLTHLocalization.choose(
                        english: "Opens Basic Quick Train with this route selected.",
                        norwegian: "Åpner enkel Quick Train med denne ruten valgt."
                    )
                    : ATHLTHLocalization.choose(
                        english: "Adds this route to the workout you are editing.",
                        norwegian: "Legger denne ruten til i økten du redigerer."
                    ))

                Text(ATHLTHLocalization.choose(
                    english: "Walking and running times are estimates based on distance.",
                    norwegian: "Tidene for gange og løping er estimater basert på distanse."
                ))
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
    }

    private func routeHeroStat(
        _ label: String,
        value: String,
        icon: String,
        prominent: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(label, systemImage: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(value)
                .font(.system(
                    size: prominent ? 23 : 18,
                    weight: .bold,
                    design: .rounded
                ))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var routeQuickFacts: some View {
        Label(routeTypeTitle, systemImage: "arrow.triangle.branch")
        if let ascent = resolvedElevationGain {
            Label(
                "\(Int(ascent.rounded())) m " +
                    ATHLTHLocalization.choose(
                        english: "ascent", norwegian: "stigning"
                    ),
                systemImage: "mountain.2"
            )
        }
        if let distance = distanceToStartKilometers {
            Label(
                String(format: "%.1f km", distance) + " " +
                    ATHLTHLocalization.choose(
                        english: "to start", norwegian: "til start"
                    ),
                systemImage: "location"
            )
        }
    }

    private var resolvedElevationGain: Double? {
        measuredRouteElevation.ascentMeters ?? resolvedTerrainSummary?.ascentMeters
    }

    private var trailCharacteristics: [String] {
        guard let metadata = publicTrailMetadata else {
            return []
        }

        var values: [String] = []

        if let shape = metadata.routeShape,
           !shape.isEmpty {
            values.append(shape)
        }

        if let surface = metadata.surfaceSummary,
           !surface.isEmpty {
            values.append(surface)
        }

        if let difficulty = metadata.difficulty,
           !difficulty.isEmpty {
            values.append(difficulty)
        }

        if !metadata.routeKind.isEmpty {
            values.append(
                metadata.routeKind
                    .replacingOccurrences(
                        of: "_",
                        with: " "
                    )
                    .capitalized
            )
        }

        if let network = metadata.network,
           !network.isEmpty {
            values.append(
                networkLabel(network)
            )
        }

        return values.reduce(into: [String]()) {
            partialResult,
            value in
            if !partialResult.contains(value) {
                partialResult.append(value)
            }
        }
    }

    private var trailIntelligenceCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 15) {
                ATHLTHSectionHeader(
                    title: "Trail intelligence",
                    actionTitle:
                        publicTrailMetadata?.athlthVerified == true
                            ? "VERIFIED"
                            : "OPEN DATA"
                )

                if let metadata = publicTrailMetadata {
                    LazyVGrid(
                        columns: [
                            GridItem(
                                .adaptive(
                                    minimum: 135
                                ),
                                spacing: 10
                            )
                        ],
                        spacing: 10
                    ) {
                        trailInfoTile(
                            title: "Route type",
                            value:
                                metadata.routeShape ??
                                "Unknown",
                            icon:
                                "point.topleft.down.to.point.bottomright.curvepath"
                        )

                        trailInfoTile(
                            title: "Run estimate",
                            value:
                                metadata
                                    .estimatedRunSeconds
                                    .map(compactDuration) ??
                                "—",
                            icon: "figure.run"
                        )

                        trailInfoTile(
                            title: "Walk estimate",
                            value:
                                metadata
                                    .estimatedWalkSeconds
                                    .map(compactDuration) ??
                                "—",
                            icon: "figure.walk"
                        )

                        if let surface =
                            metadata.surfaceSummary,
                           !surface.isEmpty {
                            trailInfoTile(
                                title: "Surface",
                                value: surface,
                                icon: "leaf.fill"
                            )
                        }

                        if let difficulty =
                            metadata.difficulty,
                           !difficulty.isEmpty {
                            trailInfoTile(
                                title: "Difficulty",
                                value: difficulty,
                                icon: "chart.bar.fill"
                            )
                        }

                        if let high =
                            metadata.maxElevationMeters {
                            trailInfoTile(
                                title: "High point",
                                value:
                                    "\(Int(high.rounded())) m",
                                icon: "mountain.2"
                            )
                        }

                        if let descent =
                            metadata.elevationLossMeters {
                            trailInfoTile(
                                title: "Descent",
                                value:
                                    "\(Int(descent.rounded())) m",
                                icon: "arrow.down.right"
                            )
                        }

                        if let low =
                            metadata.minElevationMeters {
                            trailInfoTile(
                                title: "Low point",
                                value:
                                    "\(Int(low.rounded())) m",
                                icon: "arrow.down.to.line"
                            )
                        }

                        if let averageGrade =
                            metadata.averageGradePercent {
                            trailInfoTile(
                                title: "Avg. grade",
                                value:
                                    String(
                                        format: "%.1f%%",
                                        averageGrade
                                    ),
                                icon: "angle"
                            )
                        }

                        if let grade =
                            metadata.maxGradePercent {
                            trailInfoTile(
                                title: "Max grade",
                                value:
                                    String(
                                        format: "%.0f%%",
                                        grade
                                    ),
                                icon:
                                    "arrow.up.right"
                            )
                        }

                        trailInfoTile(
                            title: "ATHLTH attempts",
                            value: "\(attemptCount)",
                            icon:
                                "arrow.trianglehead.2.clockwise.rotate.90"
                        )

                        trailInfoTile(
                            title: "Leaderboard",
                            value: "\(leaderboard.count)",
                            icon: "trophy.fill"
                        )
                    }

                    if metadata.reference != nil ||
                        metadata.operatorName != nil ||
                        metadata.symbol != nil {
                        Divider()

                        VStack(
                            alignment: .leading,
                            spacing: 8
                        ) {
                            if let reference =
                                metadata.reference,
                               !reference.isEmpty {
                                trailSourceRow(
                                    title: "Route",
                                    value: reference,
                                    icon: "number"
                                )
                            }

                            if let symbol =
                                metadata.symbol,
                               !symbol.isEmpty {
                                trailSourceRow(
                                    title: "Marking",
                                    value: symbol,
                                    icon: "signpost.right.fill"
                                )
                            }

                            if let operatorName =
                                metadata.operatorName,
                               !operatorName.isEmpty {
                                trailSourceRow(
                                    title: "Maintained by",
                                    value: operatorName,
                                    icon: "building.2.fill"
                                )
                            }
                        }
                    }

                    if metadata.source ==
                        "kartverket_turrutebasen" {
                        Link(
                            "Route geometry and trail metadata: © Kartverket",
                            destination: URL(
                                string:
                                    "https://www.kartverket.no"
                            )!
                        )
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    } else {
                        Text(
                            "Route geometry and trail metadata: OpenStreetMap contributors."
                        )
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                } else {
                    HStack(spacing: 9) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Loading trail details…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func trailInfoTile(
        title: String,
        value: String,
        icon: String
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.vitality)
                .frame(width: 32, height: 32)
                .background(
                    ATHLTHTheme.vitalitySoft,
                    in: RoundedRectangle(
                        cornerRadius: 10,
                        style: .continuous
                    )
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(title)
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }

            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            ATHLTHTheme.surfaceSage.opacity(0.62),
            in: RoundedRectangle(
                cornerRadius: 14,
                style: .continuous
            )
        )
    }

    private func elevationProfileView(
        _ samples: [Double]
    ) -> some View {
        let minimum =
            samples.min() ?? 0
        let maximum =
            samples.max() ?? minimum
        let range =
            max(maximum - minimum, 1)

        return GeometryReader { geometry in
            Path { path in
                for index in samples.indices {
                    let progress =
                        samples.count == 1
                            ? 0
                            : Double(index) /
                                Double(
                                    samples.count - 1
                                )
                    let x =
                        geometry.size.width *
                        progress
                    let normalized =
                        (samples[index] - minimum) /
                        range
                    let y =
                        geometry.size.height *
                        (1 - normalized)

                    if index == samples.startIndex {
                        path.move(
                            to: CGPoint(
                                x: x,
                                y: y
                            )
                        )
                    } else {
                        path.addLine(
                            to: CGPoint(
                                x: x,
                                y: y
                            )
                        )
                    }
                }
            }
            .stroke(
                ATHLTHTheme.vitality,
                style: StrokeStyle(
                    lineWidth: 3,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
        .frame(height: 88)
        .padding(12)
        .background(
            ATHLTHTheme.surfaceSage.opacity(0.58),
            in: RoundedRectangle(
                cornerRadius: 16,
                style: .continuous
            )
        )
        .overlay(alignment: .topLeading) {
            Text(
                "\(Int(maximum.rounded())) m"
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle(
                ATHLTHTheme.mutedText
            )
            .padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            Text(
                "\(Int(minimum.rounded())) m"
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle(
                ATHLTHTheme.mutedText
            )
            .padding(8)
        }
    }

    private func trailSourceRow(
        title: String,
        value: String,
        icon: String
    ) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .foregroundStyle(ATHLTHTheme.vitality)
                .frame(width: 22)

            Text(title)
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)

            Spacer()

            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .multilineTextAlignment(.trailing)
        }
    }

    private var privacyCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(ATHLTHLocalization.choose(
                    english: "Route visibility", norwegian: "Hvem kan se ruten?"
                ))
                    .font(.headline)

                Text(ATHLTHLocalization.choose(
                    english: "Choose who can discover this route and see its leaderboard.",
                    norwegian: "Velg hvem som kan finne ruten og se resultater på ledertavlen."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                Picker(
                    ATHLTHLocalization.choose(
                        english: "Visibility", norwegian: "Synlighet"
                    ),
                    selection: Binding(
                        get: { currentRoute.visibility },
                        set: { updateVisibility($0) }
                    )
                ) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Only me", norwegian: "Bare meg"
                        ),
                        systemImage: "lock.fill"
                    )
                    .tag(ProfileVisibility.privateOnly)

                    Label(
                        ATHLTHLocalization.choose(
                            english: "Friends", norwegian: "Venner"
                        ),
                        systemImage: "person.2.fill"
                    )
                    .tag(ProfileVisibility.friends)

                    Label(
                        ATHLTHLocalization.choose(
                            english: "Public", norwegian: "Offentlig"
                        ),
                        systemImage: "globe.europe.africa.fill"
                    )
                    .tag(ProfileVisibility.publicProfile)
                }
                .pickerStyle(.segmented)

                if currentRoute.visibility != .privateOnly {
                    Divider()
                    routeHomePrivacyToggles(
                        start: Binding(
                            get: { currentRoute.hideSharedStartNearHome == true },
                            set: { updateHomePrivacy(start: $0) }
                        ),
                        end: Binding(
                            get: { currentRoute.hideSharedEndNearHome == true },
                            set: { updateHomePrivacy(end: $0) }
                        )
                    )
                }
            }
        }
    }

    private var routeSharingOptionsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    routeHomePrivacyToggles(
                        start: $pendingHideSharedStart,
                        end: $pendingHideSharedEnd
                    )
                } header: {
                    Text(ATHLTHLocalization.choose(
                        english: "Before sharing", norwegian: "Før du deler"
                    ))
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Share route", norwegian: "Del rute"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) {
                        showingRouteSharingOptions = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Share", norwegian: "Del"
                    )) {
                        commitRouteSharing()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func routeHomePrivacyToggles(
        start: Binding<Bool>,
        end: Binding<Bool>
    ) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Toggle(ATHLTHLocalization.choose(
                english: "Start is at home · hide 250 m",
                norwegian: "Start ved hjemmet · skjul 250 m"
            ), isOn: start)
            Toggle(ATHLTHLocalization.choose(
                english: "Finish is at home · hide 250 m",
                norwegian: "Slutt ved hjemmet · skjul 250 m"
            ), isOn: end)
            Text(ATHLTHLocalization.choose(
                english: "Only mark endpoints at your home. ATHLTH removes those 250 m zones from the shared map, while keeping your complete route private. Check the title for your address.",
                norwegian: "Marker bare endepunkter ved hjemmet. ATHLTH fjerner de valgte 250 m-sonene fra delt kart, mens hele ruten beholdes privat. Sjekk rutenavnet for adressen din."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var directionMenu: some View {
        let reversed = selectedAttemptDirection == .reverse
        let title = ATHLTHLocalization.choose(english: "Route direction", norwegian: "Ruteretning")
        return Menu {
            Picker(title, selection: $selectedAttemptDirection) {
                Text(ATHLTHLocalization.choose(english: "Original", norwegian: "Normal"))
                    .tag(ATHLTHRouteAttemptDirection.forward)
                Text(ATHLTHLocalization.choose(english: "Reverse", norwegian: "Motsatt"))
                    .tag(ATHLTHRouteAttemptDirection.reverse)
            }
            Text(ATHLTHLocalization.choose(
                english: "Direction applies to the workout and GPS-verified rankings.",
                norwegian: "Retningen gjelder økten og GPS-bekreftede resultater."
            ))
            if !historicalAttemptsWithoutDirection.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Older attempts without a verified direction are excluded.",
                    norwegian: "Eldre forsøk uten bekreftet retning teller ikke på ledertavlen."
                ))
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.left.arrow.right")
                if reversed {
                    Text(ATHLTHLocalization.choose(english: "Reverse", norwegian: "Motsatt"))
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(reversed ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.secondaryInk)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(reversed
            ? ATHLTHLocalization.choose(english: "Reverse", norwegian: "Motsatt")
            : ATHLTHLocalization.choose(english: "Original", norwegian: "Normal"))
    }

    private var performanceCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(english: "Your performance", norwegian: "Din prestasjon"))
                            .font(.headline)

                        Text(
                            ATHLTHLocalization.choose(
                                english: "GPS route adherence from your latest recorded attempt.",
                                norwegian: "GPS-rutesamsvar fra ditt siste registrerte forsøk."
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()
                    directionMenu
                    if isSyncingAttempts {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if ownAttempts.first?.id == ownLatest?.id,
                   let progress = personalProgress.gainSeconds {
                    HStack(spacing: 8) {
                        Image(systemName: progress >= 0 ? "arrow.up.right" : "arrow.down.right")
                        Text(progress >= 0
                            ? ATHLTHLocalization.choose(
                                english: "Faster than last time: \(clock(progress))",
                                norwegian: "Raskere enn sist: \(clock(progress))"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Slower than last time: \(clock(-progress))",
                                norwegian: "Saktere enn sist: \(clock(-progress))"
                            ))
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(progress >= 0
                        ? ATHLTHTheme.vitality : ATHLTHTheme.mutedText)
                }

                if let latest = ownAttempts.first {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible()),
                            GridItem(.flexible())
                        ],
                        spacing: 10
                    ) {
                        metric(
                            title: "Route followed",
                            value: String(
                                format: "%.0f%%",
                                latest.routeMatchPercent
                            ),
                            icon: "checkmark.circle.fill",
                            tint: routeMatchTint(
                                latest.routeMatchPercent
                            )
                        )

                        metric(
                            title: "Deviation",
                            value: String(
                                format: "%.0f%%",
                                latest.deviationPercent
                            ),
                            icon: "arrow.triangle.branch",
                            tint: latest.deviationPercent <= 15
                                ? ATHLTHTheme.vitality
                                : .orange
                        )

                        metric(
                            title: "Avg off route",
                            value: latest.averageDeviationMeters.map {
                                "\(Int($0.rounded())) m"
                            } ?? "—",
                            icon: "ruler"
                        )

                        metric(
                            title: "Time",
                            value: clock(latest.durationSeconds),
                            icon: "stopwatch.fill"
                        )
                    }

                    if onSelect == nil {
                        Button {
                            showingTargetGhost = true
                        } label: {
                            Label("Race Target Time", systemImage: "timer.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(
                            settings.trainingDeviceProvider != .appleWatch ||
                            !watchConnection.isReady
                        )
                    }

                if let best = ownBest {
                        HStack {
                            Label(
                                "Best: \(clock(best.durationSeconds))",
                                systemImage: "medal.fill"
                            )

                            Spacer()

                            if let ownRank {
                                Text("#\(ownRank)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(ATHLTHTheme.accent)
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.top, 2)
                    }

                    if (latest.direction ?? .unknown) == .unknown {
                        Label(ATHLTHLocalization.choose(
                            english: "Attempt saved, but GPS direction is unverified. It does not count toward the leaderboard.",
                            norwegian: "Forsøket er registrert, men GPS-retningen er ikke bekreftet. Det teller ikke på ledertavlen."
                        ), systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    if latest.routeMatchPercent < 85 {
                        Label(ATHLTHLocalization.choose(
                            english: "At least 85% route match is required for the leaderboard.",
                            norwegian: "Minst 85 % rutesamsvar kreves for ledertavlen."
                        ), systemImage: "info.circle")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 12) {
                        Image(systemName: "location.magnifyingglass")
                            .font(.title3)
                            .foregroundStyle(ATHLTHTheme.accent)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(english: "No matched attempt yet", norwegian: "Ingen registrerte forsøk ennå"))
                                .font(.subheadline.weight(.semibold))

                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Run or walk this route with GPS. ATHLTH will compare the recorded path with the saved route.",
                                    norwegian: "Løp eller gå ruten med GPS. ATHLTH sammenligner sporet med den lagrede ruten."
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var leaderboardCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "Leaderboard", norwegian: "Ledertabell"
                        ))
                            .font(.headline)

                        Text(
                            leaderboardSubtitle
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if leaderboard.count > 3 {
                        Button(ATHLTHLocalization.choose(
                            english: "View all", norwegian: "Se alle"
                        )) {
                            showingFullLeaderboard = true
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(ATHLTHTheme.accent)
                    }
                }

                if !leaderboardAvailable {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "trophy")
                            .foregroundStyle(
                                ATHLTHTheme.mutedText
                            )

                        Text(
                            "Leaderboard is not enabled for this public trail."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else if topThree.isEmpty {
                    Text(
                        isPublicTrail
                            ? "No qualifying public trail attempts yet. Complete at least 85% of the trail to set the first time."
                            : ATHLTHLocalization.choose(
                                english: "No qualifying route attempts yet. At least 85% route match and a GPS-verified direction are required.",
                                norwegian: "Ingen kvalifiserte forsøk på ledertavlen ennå. Minst 85 % rutesamsvar og bekreftet GPS-retning kreves."
                            )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(
                            Array(topThree.enumerated()),
                            id: \.element.id
                        ) { index, attempt in
                            leaderboardRow(
                                attempt,
                                rank: index + 1
                            )

                            if index < topThree.count - 1 {
                                Divider()
                            }
                        }
                    }

                    if let ownRank,
                       ownRank > 3,
                       let ownBest {
                        Divider()

                        leaderboardRow(
                            ownBest,
                            rank: ownRank,
                            emphasize: true
                        )
                    }
                }
            }
        }
    }

    private var attemptsCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: "Your attempts", norwegian: "Mine forsøk"
                    ))
                    .font(.headline)
                    Spacer()
                    Text("\(allOwnAttempts.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ATHLTHTheme.accent)
                    Button {
                        showingAllPersonalAttempts = true
                    } label: {
                        Text(ATHLTHLocalization.choose(
                            english: "View all", norwegian: "Se alle"
                        ))
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .disabled(allRouteAttempts.allSatisfy {
                        $0.userID != session.profile.userID
                    })
                }

                if ownAttempts.isEmpty {
                    Text(
                        allOwnAttempts.isEmpty
                            ? ATHLTHLocalization.choose(
                                english: "No recorded attempts yet.",
                                norwegian: "Ingen registrerte forsøk ennå."
                            )
                            : ATHLTHLocalization.choose(
                                english: "No attempts in this direction. See all for your other attempts.",
                                norwegian: "Ingen forsøk i denne retningen. Se alle viser forsøk i andre retninger."
                            )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(ownAttempts.prefix(5).enumerated()),
                            id: \.element.id) { index, attempt in
                        VStack(alignment: .leading, spacing: 4) {
                            attemptRow(attempt)
                            if (attempt.direction ?? .unknown) == .unknown {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Direction unverified · not ranked",
                                        norwegian: "Retning ubekreftet · ikke på ledertavlen"
                                    ),
                                    systemImage: "info.circle"
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            } else if !attempt.leaderboardEligible {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Below 85% route match · not ranked",
                                        norwegian: "Under 85 % rutesamsvar · ikke på ledertavlen"
                                    ),
                                    systemImage: "info.circle"
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                        }
                        if index < min(ownAttempts.count, 5) - 1 { Divider() }
                    }
                }
            }
        }
    }

    private var actionsCard: some View {
        ATHLTHCard {
            VStack(spacing: 10) {
                if !isOwner {
                    Button {
                        if let savedCopy {
                            session.deleteSavedRoute(
                                savedCopy.id
                            )
                            watchMessage = ATHLTHLocalization.choose(
                                english: "Route removed from My Routes.",
                                norwegian: "Ruten er fjernet fra Mine ruter."
                            )
                        } else {
                            session.saveSharedRoute(
                                currentRoute,
                                sourceOwnerID:
                                    currentRoute.ownerID,
                                sourceRouteID:
                                    currentRoute.id
                            )
                            watchMessage = ATHLTHLocalization.choose(
                                english: "Route saved to My Routes.",
                                norwegian: "Ruten er lagret under Mine ruter."
                            )
                        }
                    } label: {
                        Label(
                            savedCopy == nil
                                ? ATHLTHLocalization.choose(
                                    english: "Save route", norwegian: "Lagre rute"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Saved · Remove",
                                    norwegian: "Lagret · Fjern"
                                ),
                            systemImage:
                                savedCopy == nil
                                    ? "bookmark"
                                    : "bookmark.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTheme.accentDeep)
                    .controlSize(.large)
                }

                if isPublicTrail {
                    Button {
                        Task {
                            await loadSimilarTrails()
                        }
                    } label: {
                        if loadingSimilarTrails {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Show 10 similar routes",
                                    norwegian: "Vis 10 lignende ruter"
                                ),
                                systemImage:
                                    "square.stack.3d.up.fill"
                            )
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(loadingSimilarTrails)
                }

                if let best = ownBest {
                    Button {
                        Task {
                            await startGhostRace(
                                attempt: best
                            )
                        }
                    } label: {
                        if startingGhostAttemptID == best.id {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Race your best",
                                    norwegian: "Konkurrer mot din beste"
                                ),
                                systemImage: "medal.fill"
                            )
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTheme.accentDeep)
                    .controlSize(.large)
                    .disabled(
                        startingGhostAttemptID != nil ||
                        phoneWorkout.active != nil
                    )
                }

                if let latest = ownLatest,
                   latest.id != ownBest?.id {
                    Button {
                        Task {
                            await startGhostRace(
                                attempt: latest
                            )
                        }
                    } label: {
                        if startingGhostAttemptID == latest.id {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Race last attempt",
                                    norwegian: "Konkurrer mot siste forsøk"
                                ),
                                systemImage: "clock.arrow.circlepath"
                            )
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(
                        startingGhostAttemptID != nil ||
                        phoneWorkout.active != nil
                    )
                }

                if let challengeRoute = isOwner
                    ? Optional(currentRoute)
                    : savedCopy {
                    NavigationLink {
                        ChallengeCreationView(
                            preselectedRouteID:
                                challengeRoute.id
                        )
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Challenge friends",
                                norwegian: "Utfordre venner"
                            ),
                            systemImage: "trophy.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
        }
    }

    private var fullLeaderboard: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if leaderboard.isEmpty {
                    ContentUnavailableView(
                        "No leaderboard yet",
                        systemImage: "trophy",
                        description: Text(
                            "Qualifying attempts need at least 85% route match."
                        )
                    )
                    .padding(.top, 60)
                } else {
                    ForEach(
                        Array(leaderboard.enumerated()),
                        id: \.element.id
                    ) { index, attempt in
                        leaderboardRow(
                            attempt,
                            rank: index + 1
                        )
                        .padding(.horizontal)

                        Divider()
                            .padding(.leading, 70)
                    }
                }
            }
            .padding(.vertical)
        }
        .background(ATHLTHTheme.canvasTop)
    }

    private func leaderboardRow(
        _ attempt: RouteAttemptRecord,
        rank: Int,
        emphasize: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(
                    rank <= 3
                        ? ATHLTHTheme.accent
                        : ATHLTHTheme.mutedText
                )
                .frame(width: 28)

            routeAttemptAvatar(attempt)

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    attempt.userID == session.profile.userID
                        ? "You"
                        : attempt.athleteName
                )
                .font(.subheadline.weight(.semibold))

                Text(
                    String(
                        format: "%.0f%% route · %.2f km",
                        attempt.routeMatchPercent,
                        attempt.distanceMeters / 1_000
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(clock(attempt.durationSeconds))
                    .font(.subheadline.monospacedDigit().weight(.bold))

                Text(pace(attempt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, emphasize ? 10 : 0)
        .background(
            emphasize
                ? ATHLTHTheme.accentSoft.opacity(0.45)
                : Color.clear,
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    private func attemptRow(
        _ attempt: RouteAttemptRecord
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.run")
                .foregroundStyle(
                    routeMatchTint(
                        attempt.routeMatchPercent
                    )
                )
                .frame(width: 34, height: 34)
                .background(
                    routeMatchTint(
                        attempt.routeMatchPercent
                    )
                    .opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 10)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(
                    attempt.startedAt.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
                )
                .font(.subheadline.weight(.semibold))

                Text(
                    String(
                        format: "%.0f%% followed · %.0f%% deviation",
                        attempt.routeMatchPercent,
                        attempt.deviationPercent
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Text(clock(attempt.durationSeconds))
                .font(.caption.monospacedDigit().weight(.semibold))
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func routeAttemptAvatar(
        _ attempt: RouteAttemptRecord
    ) -> some View {
        if let avatar = attempt.avatarURL,
           let url = URL(string: avatar) {
            ATHLTHStorageImage(url: url) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    avatarFallback
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(Circle())
        } else {
            avatarFallback
                .frame(width: 38, height: 38)
        }
    }

    private var avatarFallback: some View {
        Circle()
            .fill(ATHLTHTheme.accentSoft)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.accent)
            }
    }

    private func metric(
        title: String,
        value: String,
        icon: String,
        tint: Color = ATHLTHTheme.accent
    ) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(
                    tint.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 10)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(title)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            Color.primary.opacity(0.025),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    private func visibilityBadge(
        _ visibility: ProfileVisibility
    ) -> some View {
        Label(
            visibilityLabel(visibility),
            systemImage: visibilityIcon(visibility)
        )
        .font(.caption2.weight(.semibold))
        .foregroundStyle(ATHLTHTheme.accentDeep)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            ATHLTHTheme.accentSoft,
            in: Capsule()
        )
    }

    private var leaderboardSubtitle: String {
        if isPublicTrail {
            return "Fastest qualifying times on this public trail."
        }

        switch currentRoute.visibility {
        case .privateOnly:
            return "Only your qualifying attempts are visible."
        case .friends:
            return "Best qualifying times from you and friends."
        case .publicProfile:
            return "Best qualifying times from the ATHLTH community."
        }
    }

    private func prepareRouteData(
        forceHealthSync: Bool = false
    ) async {
        if ATHLTHRouteDetailsPolicy.cleanedSurfaces(currentRoute.surfacePercentages ?? [:]).isEmpty {
            kartverketSurface = ATHLTHRouteDetailsPolicy.kartverketSurface(
                for: currentRoute, candidates: publicTrailDiscovery.trails)
        }
        if isPublicTrail {
            publicTrailMetadata =
                await publicTrailDiscovery.trail(
                    id: publicTrailID
                )

            if forceHealthSync ||
                health.hasRequestedAuthorization {
                await publicTrailAttempts
                    .syncHealthAttempts(
                        for: currentRoute,
                        trailID: publicTrailID,
                        userID: session.profile.userID,
                        health: health
                    )
            } else {
                await publicTrailAttempts.refresh(
                    trailID: publicTrailID
                )
            }

            return
        }

        if isOwner {
            await discovery.publish(currentRoute)
        }

        if forceHealthSync ||
            health.hasRequestedAuthorization {
            await attempts.syncHealthAttempts(
                for: currentRoute,
                userID: session.profile.userID,
                health: health
            )
        } else {
            await attempts.refresh(
                routeID: currentRoute.id
            )
        }
    }

    @MainActor
    private func loadSimilarTrails() async {
        loadingSimilarTrails = true
        defer {
            loadingSimilarTrails = false
        }

        similarTrails =
            await publicTrailDiscovery.similar(
                to: publicTrailID,
                limit: 10
            )

        showingSimilarTrails = true
    }

    private func similarTrailSubtitle(
        _ trail: PublicTrailRecord
    ) -> String {
        var parts = [
            String(
                format: "%.1f km",
                trail.distanceKilometers
            )
        ]

        if let shape = trail.routeShape,
           !shape.isEmpty {
            parts.append(shape)
        }

        if let difficulty = trail.difficulty,
           !difficulty.isEmpty {
            parts.append(difficulty)
        }

        if let network = trail.network,
           !network.isEmpty {
            parts.append(networkLabel(network))
        }

        return parts.joined(separator: " · ")
    }

    private func compactDuration(
        _ seconds: TimeInterval
    ) -> String {
        let totalMinutes =
            max(
                Int(
                    (seconds / 60)
                        .rounded()
                ),
                1
            )

        if totalMinutes < 60 {
            return "\(totalMinutes) min"
        }

        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        return minutes == 0
            ? "\(hours) h"
            : "\(hours) h \(minutes) min"
    }

    private func networkLabel(
        _ network: String
    ) -> String {
        switch network.lowercased() {
        case "lwn":
            return "Local network"
        case "rwn":
            return "Regional network"
        case "nwn":
            return "National network"
        case "iwn":
            return "International network"
        default:
            return network.uppercased()
        }
    }

    private func updateVisibility(_ visibility: ProfileVisibility) {
        guard isOwner, visibility != currentRoute.visibility else { return }

        if visibility != .privateOnly {
            // Do not publish an existing private route before the athlete
            // confirms which end(s) are near home.
            pendingRouteVisibility = visibility
            pendingHideSharedStart = currentRoute.hideSharedStartNearHome == true
            pendingHideSharedEnd = currentRoute.hideSharedEndNearHome == true
            showingRouteSharingOptions = true
            return
        }

        session.updateSavedRoute(currentRoute.id, visibility: .privateOnly)
        publishRoutePrivacyChange()
    }

    private func commitRouteSharing() {
        guard isOwner, let visibility = pendingRouteVisibility else { return }
        var candidate = currentRoute
        candidate.visibility = visibility
        candidate.hideSharedStartNearHome = pendingHideSharedStart
        candidate.hideSharedEndNearHome = pendingHideSharedEnd
        guard ATHLTHRouteHomePrivacyPolicy.sharedVersion(of: candidate) != nil else {
            watchError = ATHLTHRouteHomePrivacyError.insufficientSafeRoute.localizedDescription
            return
        }
        session.updateSavedRoute(
            currentRoute.id,
            visibility: visibility,
            hideSharedStartNearHome: pendingHideSharedStart,
            hideSharedEndNearHome: pendingHideSharedEnd
        )
        showingRouteSharingOptions = false
        pendingRouteVisibility = nil
        publishRoutePrivacyChange()
    }

    private func updateHomePrivacy(start: Bool? = nil, end: Bool? = nil) {
        guard isOwner, currentRoute.visibility != .privateOnly else { return }
        var candidate = currentRoute
        if let start { candidate.hideSharedStartNearHome = start }
        if let end { candidate.hideSharedEndNearHome = end }
        guard ATHLTHRouteHomePrivacyPolicy.sharedVersion(of: candidate) != nil else {
            watchError = ATHLTHRouteHomePrivacyError.insufficientSafeRoute.localizedDescription
            return
        }
        session.updateSavedRoute(
            currentRoute.id,
            hideSharedStartNearHome: start,
            hideSharedEndNearHome: end
        )
        publishRoutePrivacyChange()
    }

    private func publishRoutePrivacyChange() {
        if let updated = session.savedRoutes.first(
            where: { $0.id == currentRoute.id }
        ) {
            Task {
                await discovery.publish(updated)
                await attempts.refresh(routeID: updated.id)
            }
        }
    }

    private func updateTitle() {
        let clean = draftTitle.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !clean.isEmpty else {
            return
        }

        session.updateSavedRoute(
            currentRoute.id,
            title: clean
        )

        if let updated = session.savedRoutes.first(
            where: { $0.id == currentRoute.id }
        ) {
            Task {
                await discovery.publish(updated)
            }
        }
    }

    private func deleteRoute() async {
        guard isOwner else {
            return
        }

        await discovery.remove(routeID: currentRoute.id)

        guard discovery.errorMessage == nil else {
            return
        }

        if currentRoute.sharedSourceRouteID == nil && !isPublicTrail {
            try? await ATHLTHRoutePreviewCoverStore.remove(accountID: session.profile.userID, routeID: currentRoute.id)
        }
        session.deleteSavedRoute(currentRoute.id)
        dismiss()
    }

    @MainActor
    private func startGhostRace(
        attempt: RouteAttemptRecord
    ) async {
        let captureDevice:
            WorkoutCaptureDevice =
                settings.trainingDeviceProvider ==
                    .appleWatch &&
                watchConnection.isReady
                    ? .appleWatch
                    : .iPhone

        if captureDevice == .iPhone,
           phoneWorkout.active != nil {
            watchError =
                "Finish the active iPhone workout before starting Ghost Race."
            return
        }

        startingGhostAttemptID = attempt.id
        defer {
            startingGhostAttemptID = nil
        }

        do {
            try await GhostRaceStartService.start(
                attempt: attempt,
                route: directedRoute,
                health: health,
                ownerID: session.profile.userID,
                ghostRace: ghostRace,
                watchConnection: watchConnection,
                phoneWorkout: phoneWorkout,
                captureDevice:
                    captureDevice,
                settings: settings
            )
        } catch {
            watchError = error.localizedDescription
        }
    }

    private func routeMatchTint(
        _ match: Double
    ) -> Color {
        if match >= 90 {
            return ATHLTHTheme.vitality
        }

        if match >= 75 {
            return .orange
        }

        return .red
    }

    private func visibilityLabel(
        _ visibility: ProfileVisibility
    ) -> String {
        switch visibility {
        case .privateOnly:
            return "Only me"
        case .friends:
            return "Friends"
        case .publicProfile:
            return "Public"
        }
    }

    private func visibilityIcon(
        _ visibility: ProfileVisibility
    ) -> String {
        switch visibility {
        case .privateOnly:
            return "lock.fill"
        case .friends:
            return "person.2.fill"
        case .publicProfile:
            return "globe.europe.africa.fill"
        }
    }

    private func clock(
        _ duration: TimeInterval
    ) -> String {
        let seconds = max(Int(duration.rounded()), 0)
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        let remainder = seconds % 60

        if hours > 0 {
            return String(
                format: "%d:%02d:%02d",
                hours,
                minutes,
                remainder
            )
        }

        return String(
            format: "%d:%02d",
            minutes,
            remainder
        )
    }

    private func pace(
        _ attempt: RouteAttemptRecord
    ) -> String {
        guard attempt.distanceMeters > 0 else {
            return "— /km"
        }

        let secondsPerKilometer =
            attempt.durationSeconds /
            (attempt.distanceMeters / 1_000)
        let minutes = Int(secondsPerKilometer) / 60
        let seconds = Int(secondsPerKilometer) % 60

        return String(
            format: "%d:%02d /km",
            minutes,
            seconds
        )
    }

    private func region(
        for route: TrainingRoute
    ) -> MKCoordinateRegion {
        let coordinates = route.coordinates.map(\.coordinate)

        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(
                    latitude: 63.43,
                    longitude: 10.40
                ),
                span: MKCoordinateSpan(
                    latitudeDelta: 0.08,
                    longitudeDelta: 0.08
                )
            )
        }

        let lats = coordinates.map(\.latitude)
        let longs = coordinates.map(\.longitude)
        let minLat = lats.min() ?? first.latitude
        let maxLat = lats.max() ?? first.latitude
        let minLong = longs.min() ?? first.longitude
        let maxLong = longs.max() ?? first.longitude

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLong + maxLong) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: max(
                    (maxLat - minLat) * 1.35,
                    0.01
                ),
                longitudeDelta: max(
                    (maxLong - minLong) * 1.35,
                    0.01
                )
            )
        )
    }
}
