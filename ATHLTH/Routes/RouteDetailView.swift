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
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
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
    var marketplaceRatingAction: (() -> Void)? = nil
    var onMarketplaceDownload: (() -> Void)? = nil
    var marketplaceAccessCheck: (@MainActor () async -> Bool)? = nil
    var marketplaceExtraActions: AnyView? = nil

    @State private var coverSelection: PhotosPickerItem?
    @State private var savingRouteCopy = false
    @State private var coverError: String?
    @State private var coverBusy = false
    @State private var terrainValues: [Double]?
    @State private var resultsRequested = false
    @State private var routeSettingsExpanded = false
    @State private var routePublicationStatus: ATHLTHRoutePublicationStatus?
    @State private var routeMessageDraft: MessageShareDraft?
    @State private var checkingRoutePublication = false

    private struct ElevationKey: Equatable {
        let coordinates: [RouteCoordinate]
        let gain: Double?
        let published: PublicTrailRecord?
    }
    @State private var elevationMemo = ATHLTHProjectionMemo<ElevationKey, ATHLTHRouteMiniElevationPolicy.Summary>()
    @State private var orderedMemo = ATHLTHProjectionMemo<[RouteCoordinate], [RouteCoordinate]>()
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

        return session.libraryRoutes.first {
            $0.sharedSourceRouteID == currentRoute.id
        }
    }

    private var allRouteAttempts: [RouteAttemptRecord] {
        isPublicTrail ? publicTrailAttempts.attempts : attempts.attempts
    }

    private struct ResultsKey: Equatable {
        let attempts: [RouteAttemptRecord]
        let user: UUID
        let direction: ATHLTHRouteAttemptDirection
    }

    private struct Results {
        let rankings: [RouteAttemptRecord]
        let history: [RouteAttemptRecord]
        let best: RouteAttemptRecord?
        let latest: RouteAttemptRecord?
        let gainSeconds: Double?
        let times: [Double]
    }

    @State private var resultsMemo = ATHLTHProjectionMemo<ResultsKey, Results>()

    private var results: Results {
        let key = ResultsKey(attempts: allRouteAttempts, user: session.profile.userID, direction: selectedAttemptDirection)
        return resultsMemo.value(for: key) {
            let history = ATHLTHRouteAttemptDirectionPolicy.personalHistory(key.attempts, userID: key.user)
            let progress = ATHLTHRouteAttemptDirectionPolicy.personalProgress(
                history, direction: key.direction, userID: key.user
            )
            return Results(
                rankings: ATHLTHRouteAttemptDirectionPolicy.bestByAthlete(key.attempts, direction: key.direction),
                history: history, best: progress.best, latest: progress.latest,
                gainSeconds: progress.gainSeconds, times: progress.times
            )
        }
    }

    private var ghostOpponentCard: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 6) {
                ATHLTHGhostSectionTitle(title: ATHLTHLocalization.choose(english: "Choose your ghost", norwegian: "Velg ghost"))
                    .padding(.bottom, 6)
                NavigationLink {
                    TargetGhostSetupView(route: directedRoute)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "timer")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(ATHLTHGhostPalette.gold)
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.12), in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(english: "Set your own target", norwegian: "Sett ditt eget mål"))
                                .font(.headline)
                            Text(ATHLTHLocalization.choose(english: "Choose a finish time or pace", norwegian: "Velg sluttid eller fart"))
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(.white)
                    .padding(14)
                    .background(LinearGradient(colors: [ATHLTHGhostPalette.nightLift, ATHLTHGhostPalette.night],
                                               startPoint: .topTrailing, endPoint: .bottomLeading),
                                in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                let opponents = ATHLTHRouteAttemptDirectionPolicy.eligible(
                    results.history, direction: selectedAttemptDirection
                ).filter { $0.activityType == "running" }
                ghostGroupTitle(ATHLTHLocalization.choose(english: "Your own runs", norwegian: "Dine egne løp"))
                ForEach(opponents) { attempt in
                    Button {
                        Task { await startGhostRace(attempt: attempt) }
                    } label: {
                        ghostRunRow(attempt)
                    }
                    .buttonStyle(.plain)
                    .disabled(startingGhostAttemptID != nil || phoneWorkout.active != nil)
                }
                if opponents.isEmpty {
                    Text(ATHLTHLocalization.choose(english: "Run this course with GPS once, and you can race yourself.",
                                                   norwegian: "Løp denne løypa med GPS én gang, så kan du løpe mot deg selv."))
                        .font(.subheadline).foregroundStyle(ATHLTHTheme.mutedText)
                }
                if leaderboardAvailable {
                    let eligible = results.rankings.filter {
                        $0.userID != session.profile.userID &&
                        $0.activityType == "running" && $0.leaderboardEligible &&
                        $0.durationSeconds.isFinite && (60...86_400).contains($0.durationSeconds)
                    }
                    let friends = eligible.filter { social.isMutualFollow($0.userID) }
                    let others = eligible.filter { !social.isMutualFollow($0.userID) }
                    if !friends.isEmpty {
                        ghostGroupTitle(ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner"))
                        ForEach(Array(friends.prefix(10))) { attempt in
                            ghostTimeOpponent(attempt)
                        }
                    }
                    if let record = others.first {
                        ghostGroupTitle(ATHLTHLocalization.choose(english: "Leaderboard", norwegian: "Resultatliste"))
                        ghostTimeOpponent(record, record: true)
                        ForEach(Array(others.dropFirst().prefix(9))) { attempt in
                            ghostTimeOpponent(attempt)
                        }
                    }
                    if !eligible.isEmpty {
                        Text(ATHLTHLocalization.choose(
                            english: "The ghost gets their visible finish time. No GPS track or health data is shared.",
                            norwegian: "Ghosten får den synlige sluttiden. Ingen GPS-spor eller helsedata deles."))
                            .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                            .padding(.top, 4)
                    }
                }
            }
        }
    }

    private func ghostGroupTitle(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHTheme.mutedText)
            .padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }

    private func ghostRunRow(_ attempt: RouteAttemptRecord) -> some View {
        HStack(spacing: 12) {
            Text(attempt.startedAt.formatted(date: .abbreviated, time: .omitted))
            Spacer(minLength: 8)
            if startingGhostAttemptID == attempt.id {
                ProgressView()
            } else {
                Text(clock(attempt.durationSeconds)).font(.headline).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText).accessibilityHidden(true)
            }
        }
        .font(.subheadline)
        .foregroundStyle(ATHLTHTheme.primaryText)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func ghostTimeOpponent(_ attempt: RouteAttemptRecord, record: Bool = false) -> some View {
        NavigationLink {
            TargetGhostSetupView(
                route: directedRoute,
                challengeTitle: ATHLTHLocalization.choose(english: "Target time · ", norwegian: "Måltid · ") + attempt.athleteName,
                suggestedDurationSeconds: attempt.durationSeconds
            )
        } label: {
            HStack(spacing: 12) {
                routeAttemptAvatar(attempt)
                VStack(alignment: .leading, spacing: 2) {
                    Text(attempt.athleteName).font(.subheadline.weight(.semibold))
                    if record {
                        Text(ATHLTHLocalization.choose(english: "Fastest visible time", norwegian: "Raskeste synlige tid"))
                            .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
                Spacer(minLength: 8)
                Text(clock(attempt.durationSeconds)).font(.headline).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText).accessibilityHidden(true)
            }
            .foregroundStyle(ATHLTHTheme.primaryText)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            // Keep each lazy section type-erased independently to limit SwiftUI metadata depth on iPad.
            LazyVStack(spacing: 16) {
                AnyView(routeOverview)
                if currentRoute.followsWorkoutOnly && onSelect == nil {
                    AnyView(ATHLTHSaveTrainedRouteCard(route: currentRoute))
                }
                if isOwner && !isPublicTrail && currentRoute.visibility != .privateOnly && currentRoute.sharedSourceRouteID == nil {
                    AnyView(routePublicationCard)
                }
                if ghostCompetitionSetup && onSelect == nil {
                    AnyView(ghostOpponentCard)
                }
                AnyView(routeInformation)
                AnyView(personalResults.onAppear { resultsRequested = true })
                AnyView(leaderboardCard.onAppear { resultsRequested = true })
                if onSelect == nil && isOwner && !currentRoute.followsWorkoutOnly {
                    AnyView(routeSettings)
                }
            }
            .padding()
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
        // The start button stays put while the page scrolls under it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            primaryAction
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .background(.ultraThinMaterial)
        }
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Route details", norwegian: "Rutedetaljer"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if marketplaceRatingAction != nil || marketplaceExtraActions != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let marketplaceRatingAction {
                            Button(ATHLTHLocalization.choose(english: "Rate", norwegian: "Gi vurdering"),
                                   systemImage: "star", action: marketplaceRatingAction)
                        }
                        if let marketplaceExtraActions { marketplaceExtraActions }
                        Button(action: handleOfflineMap) {
                            Label(offlineActionTitle, systemImage: "arrow.down.to.line")
                        }
                        .disabled(routeWriteBusy)
                        removeOfflineAction
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: handleOfflineMap) {
                    if downloaded.downloadingRouteID != nil {
                        ProgressView()
                    } else {
                        Image(systemName: downloaded.has(currentRoute)
                              ? "checkmark.circle.fill" : "arrow.down.to.line")
                    }
                }
                .disabled(routeWriteBusy)
                .accessibilityLabel(offlineActionTitle)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Save the route and map preview for use without coverage.",
                    norwegian: "Lagrer GPS-sporet og kartvisningen for bruk uten dekning."
                ))
                .contextMenu { removeOfflineAction }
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

                        if routePublicationStatus == .approved &&
                           ATHLTHPersonalSharePolicy.route(currentRoute, ownerID: session.profile.userID) &&
                           !isPublicTrail && currentRoute.visibility != .privateOnly {
                            Button(tr("Share in messages", "Del i meldinger"), systemImage: "paperplane") {
                                prepareRouteMessage()
                            }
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
            // Last, so it sits furthest to the right.
            if onSelect == nil {
                ToolbarItem(placement: .topBarTrailing) { favoriteButton }
            }
        }
    }

    var body: some View {
        routePrimaryContent
        .tint(ATHLTHTheme.accentDeep)
        .task(id: currentRoute.id) {
            downloaded.load(userID: session.profile.userID)
            if showingOfflineMap { refreshOfflinePreview() }
            let coordinates = orderedPoints.map(\.coordinate)
            routeHasTurnaround =
                ATHLTHRouteDirectionGeometry.turnaroundIndex(coordinates) != nil
            routeLocation.start()
            await prepareRouteData()
        }
        .task(id: resultsKey) {
            guard resultsKey != nil else { return }
            await loadAttempts()
        }
        .task(id: currentRoute.id) {
            terrainValues = ATHLTHRouteTerrainElevation.cached(currentRoute)
        }
        .onDisappear {
            routeLocation.stop()
            RouteMapSnapshotCache.setScrolling(false, owner: snapshotScrollID)
        }
        .onChange(of: session.profile.userID) { _, userID in
            downloaded.load(userID: userID)
            cachedOfflinePreview = nil
            if showingOfflineMap { refreshOfflinePreview() }
        }
        .refreshable {
            await prepareRouteData()
            if resultsKey != nil { await loadAttempts(forceHealthSync: true) }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(english: "Delete \(currentRoute.title)?", norwegian: "Slette \(currentRoute.title)?"),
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
            TextField(ATHLTHLocalization.choose(english: "Route name", norwegian: "Navn på ruten"), text: $draftTitle)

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
        .sheet(item: $routeMessageDraft) { draft in
            ATHLTHShareSheet(draft: draft)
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
                .navigationTitle(tr("Similar routes", "Lignende ruter"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(
                        placement: .topBarTrailing
                    ) {
                        Button(tr("Done", "Ferdig")) {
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
            if ATHLTHNetworkAvailability.permitsNetworkAttempt {
                SavedRouteFullscreenMap(route: directedRoute)
            } else {
                NavigationStack {
                    VStack(spacing: 12) {
                        RouteMapSnapshotThumbnail(route: directedRoute, height: 320, allowsLiveSnapshot: false)
                        Label(tr("Saved route · no internet required", "Lagret rute · uten internett"), systemImage: "wifi.slash")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .padding()
                    .navigationTitle(currentRoute.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Done", "Ferdig")) { showingInteractiveMap = false }
                        }
                    }
                }
            }
        }
        .athlthStudioEditor(item: $routeToStart, useFullScreen: studioFullscreenEditing) { route in
            ATHLTHRouteQuickTrainSheet(route: route)
        }
        .sheet(isPresented: $showingAllPersonalAttempts) {
            NavigationStack {
                List {
                        ForEach(results.history) { attempt in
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
                    .navigationTitle(tr("Leaderboard", "Ledertavle"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Done", "Ferdig")) {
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

    private var orderedPoints: [RouteCoordinate] {
        let item = currentRoute
        return orderedMemo.value(for: item.coordinates) { ATHLTHRouteDetailsPolicy.ordered(item) }
    }

    private var routeStartCoordinate: CLLocationCoordinate2D? {
        (selectedAttemptDirection == .reverse ? orderedPoints.last : orderedPoints.first)?.coordinate
    }

    private var routeEndCoordinate: CLLocationCoordinate2D? {
        (selectedAttemptDirection == .reverse ? orderedPoints.first : orderedPoints.last)?.coordinate
    }

    private var routeStartDisplayName: String {
        ATHLTHRouteEndpointAddressPresentation.name(
            resolvedAddress: selectedAttemptDirection == .reverse
                ? resolvedOriginalFinishAddress : resolvedOriginalStartAddress,
            storedName: selectedAttemptDirection == .reverse ? currentRoute.endName : currentRoute.startName,
            coordinate: routeStartCoordinate
        )
    }

    private var routeFinishDisplayName: String {
        ATHLTHRouteEndpointAddressPresentation.name(
            resolvedAddress: selectedAttemptDirection == .reverse
                ? resolvedOriginalStartAddress : resolvedOriginalFinishAddress,
            storedName: selectedAttemptDirection == .reverse ? currentRoute.startName : currentRoute.endName,
            coordinate: routeEndCoordinate
        )
    }

    /// Resolve missing names only when directions come on screen.
    @MainActor
    private func resolveEndpointAddresses() async {
        let item = currentRoute
        let needsStart = ATHLTHRouteEndpointAddressPresentation.usableStoredName(item.startName) == nil
        let needsFinish = ATHLTHRouteEndpointAddressPresentation.usableStoredName(item.endName) == nil
        guard needsStart || needsFinish else { return }
        let points = orderedPoints
        guard let start = points.first?.coordinate,
              let finish = points.last?.coordinate,
              CLLocationCoordinate2DIsValid(start),
              CLLocationCoordinate2DIsValid(finish) else { return }

        if needsStart && resolvedOriginalStartAddress == nil {
            let address = await reverseGeocodeRoutePoint(start)
            guard !Task.isCancelled, item.id == currentRoute.id else { return }
            resolvedOriginalStartAddress = address
        }
        guard needsFinish, resolvedOriginalFinishAddress == nil else { return }
        let startLocation = CLLocation(latitude: start.latitude, longitude: start.longitude)
        let finishLocation = CLLocation(latitude: finish.latitude, longitude: finish.longitude)
        if startLocation.distance(from: finishLocation) < 35, let address = resolvedOriginalStartAddress {
            resolvedOriginalFinishAddress = address
        } else {
            let address = await reverseGeocodeRoutePoint(finish)
            guard !Task.isCancelled, item.id == currentRoute.id else { return }
            resolvedOriginalFinishAddress = address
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
        let item = currentRoute
        let key = ElevationKey(coordinates: item.coordinates, gain: item.elevationGainMeters, published: publicTrailMetadata)
        return elevationMemo.value(for: key) {
            ATHLTHRouteMiniElevationPolicy.summary(for: item, published: key.published)
        }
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
        let shape = RouteCardPresentation.documentedShape(publicTrailMetadata?.routeShape)
            ?? ATHLTHRouteDetailsPolicy.shape(currentRoute)
        return shape.label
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
                routePublicationStatus = await discovery.publishAndCheck(updated)
            }
        }
    }

    private func openDirectionsToStart() {
        guard let start = routeStartCoordinate,
              CLLocationCoordinate2DIsValid(start) else { return }
        let destination = MKMapItem(placemark: MKPlacemark(coordinate: start))
        destination.name = routeStartDisplayName
        let farAway = (distanceToStartKilometers ?? 0) > 3
        _ = destination.openInMaps(
            launchOptions: [
                MKLaunchOptionsDirectionsModeKey: farAway
                    ? MKLaunchOptionsDirectionsModeDriving
                    : MKLaunchOptionsDirectionsModeWalking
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

    private var routeWriteBusy: Bool {
        savingRouteCopy || downloaded.downloadingRouteID != nil
    }

    private var offlineActionTitle: String {
        guard downloaded.has(currentRoute) else { return tr("Download route", "Last ned rute") }
        return showingOfflineMap ? tr("Show regular map", "Vis vanlig kart") : tr("Show offline map", "Vis offlinekart")
    }

    private func handleOfflineMap() {
        if downloaded.has(currentRoute) {
            if !showingOfflineMap && cachedOfflinePreview == nil { refreshOfflinePreview() }
            showingOfflineMap.toggle()
        } else {
            Task { await downloadRouteToDevice() }
        }
    }

    @ViewBuilder private var removeOfflineAction: some View {
        if downloaded.has(currentRoute) {
            Button(role: .destructive) {
                downloaded.remove(currentRoute)
                cachedOfflinePreview = nil
                showingOfflineMap = false
            } label: {
                Label(tr("Remove download", "Fjern nedlasting"), systemImage: "trash")
            }
        }
    }

    @MainActor private func downloadRouteToDevice() async {
        guard !routeWriteBusy else { return }
        let owner = session.profile.userID
        let candidate = currentRoute
        guard await downloaded.download(candidate, for: owner, beforeCommit: marketplaceAccessCheck),
              owner == session.profile.userID, candidate.id == currentRoute.id, !Task.isCancelled else { return }
        // For remote routes, a private saved copy also makes the GPS track
        // available from My Routes after relaunching without internet.
        if !isOwner && savedCopy == nil {
            session.saveSharedRoute(
                candidate,
                sourceOwnerID: candidate.ownerID,
                sourceRouteID: candidate.id
            )
        }
        refreshOfflinePreview()
        showingOfflineMap = true
        onMarketplaceDownload?()
    }

    @ViewBuilder
    private var mapPreview: some View {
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

    private var directions: some View {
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

            let start = routeStartDisplayName
            let finish = routeFinishDisplayName
            if start.localizedCaseInsensitiveCompare(finish) == .orderedSame {
                Text(start).font(.subheadline)
            } else {
                HStack(spacing: 10) {
                    routePointLabel(tr("Start", "Start"), name: start)
                    Image(systemName: "arrow.right").foregroundStyle(ATHLTHTheme.premiumGold)
                    routePointLabel(tr("Finish", "Mål"), name: finish)
                }
            }
        }
        .task(id: currentRoute.id) { await resolveEndpointAddresses() }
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

    private var elevationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(
                ATHLTHLocalization.choose(
                    english: "Elevation profile", norwegian: "Høydeprofil"
                ),
                systemImage: "mountain.2"
            )
            .font(.headline)

            let profile = resolvedProfileSamples
            let samples = selectedAttemptDirection == .reverse ? Array(profile.reversed()) : profile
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

            if let gain = RouteCardPresentation.climb(resolvedElevationGain) {
                metric(title: tr("Climb", "Stigning"), value: gain, icon: "arrow.up.right")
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

    private var surfaceSection: some View {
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
                if isOwner && !isPublicTrail && !currentRoute.followsWorkoutOnly &&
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

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func prepareRouteMessage() {
        guard routePublicationStatus == .approved, !isPublicTrail,
              currentRoute.visibility != .privateOnly,
              ATHLTHPersonalSharePolicy.route(currentRoute, ownerID: session.profile.userID) else { return }
        do {
            routeMessageDraft = try MessageShareDraft(
                kind: .marketplace, title: currentRoute.title,
                subtitle: String(format: "%.1f km", currentRoute.distanceKilometers),
                snapshot: ATHLTHMarketplaceMessageReference(sourceType: "community_route", itemID: currentRoute.id),
                sourceObjectID: currentRoute.id, sourceOwnerID: currentRoute.ownerID,
                requiresMutualFollow: currentRoute.visibility == .friends
            )
        } catch { watchError = error.localizedDescription }
    }

    private var routePublicationCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 8) {
                Label(tr("Sharing status", "Delingsstatus"), systemImage: "globe")
                    .font(.subheadline.weight(.semibold))
                if checkingRoutePublication {
                    ProgressView().controlSize(.small)
                } else if let routePublicationStatus {
                    Text(routePublicationStatus.title).font(.subheadline.weight(.medium))
                    if routePublicationStatus == .pending {
                        Text(tr("Your route is saved. Other athletes can see it after moderation approves this version.",
                                "Ruten er lagret. Andre kan se den når denne versjonen er godkjent."))
                            .font(.caption).foregroundStyle(.secondary)
                    } else if routePublicationStatus == .unavailable || routePublicationStatus == .notUploaded {
                        Text(tr("Your route is saved locally. Check your connection and retry publication.",
                                "Ruten er lagret lokalt. Sjekk forbindelsen og prøv publisering på nytt."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        Task {
                            await checkRoutePublication(retryUpload: routePublicationStatus == .notUploaded || routePublicationStatus == .unavailable)
                        }
                    } label: {
                        Text(routePublicationStatus == .notUploaded || routePublicationStatus == .unavailable
                             ? tr("Retry publication", "Prøv publisering på nytt")
                             : tr("Check status", "Sjekk status"))
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                } else {
                    Button(tr("Check sharing status", "Sjekk delingsstatus")) {
                        Task { await checkRoutePublication(retryUpload: false) }
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @MainActor
    private func checkRoutePublication(retryUpload: Bool) async {
        guard isOwner, !isPublicTrail, currentRoute.sharedSourceRouteID == nil,
              !checkingRoutePublication else { return }
        let candidate = currentRoute
        checkingRoutePublication = true
        defer { checkingRoutePublication = false }
        let result: ATHLTHRoutePublicationStatus
        if retryUpload {
            result = await discovery.publishAndCheck(candidate)
        } else {
            result = await discovery.publicationStatus(for: candidate)
        }
        guard !Task.isCancelled, isOwner, currentRoute.id == candidate.id,
              currentRoute.visibility == candidate.visibility else { return }
        routePublicationStatus = result
    }

    private var routeOverview: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    if isPublicTrail {
                        Label(tr("Public trail", "Offentlig tursti"), systemImage: "map")
                    } else {
                        visibilityBadge(currentRoute.visibility)
                    }
                    if publicTrailMetadata?.athlthVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .accessibilityLabel(tr("Verified", "Bekreftet"))
                    }
                    Spacer(minLength: 4)
                    if downloaded.has(currentRoute) {
                        Label(tr("Saved offline", "Lagret offline"), systemImage: "arrow.down.circle")
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)

                Text(currentRoute.title)
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let place = RouteCardPresentation.endpoints(
                    start: selectedAttemptDirection == .reverse ? currentRoute.endName : currentRoute.startName,
                    finish: selectedAttemptDirection == .reverse ? currentRoute.startName : currentRoute.endName,
                    title: currentRoute.title
                ) {
                    Text(place).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                mapPreview
                ATHLTHRouteMetricRibbon(
                    kilometers: currentRoute.distanceKilometers,
                    estimatedWalk: resolvedWalkEstimate.map(compactDuration) ?? "–",
                    estimatedRun: resolvedRunEstimate.map(compactDuration) ?? "–"
                )
                HStack(spacing: 12) {
                    if let distance = distanceToStartKilometers {
                        Button(action: openDirectionsToStart) {
                            HStack(spacing: 4) {
                                Label(String(format: "%.1f km", distance) + tr(" to start", " til start"),
                                      systemImage: "location.fill")
                                Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 34)
                            .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(tr("Starts directions to the start in Maps.",
                                              "Starter veibeskrivelse til start i Kart."))
                        .accessibilityIdentifier("route-distance-to-start")
                    }
                    Spacer(minLength: 0)
                    if onSelect == nil { directionMenu }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
    }

    private var primaryAction: some View {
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
                english: "Opens workout setup with this route.",
                norwegian: "Åpner øktoversikten med denne ruten."
            )
            : ATHLTHLocalization.choose(
                english: "Adds this route to the workout you are editing.",
                norwegian: "Legger denne ruten til i økten du redigerer."
            ))
    }

    private var resolvedElevationGain: Double? {
        let summary = resolvedTerrainSummary ?? measuredRouteElevation
        return selectedAttemptDirection == .reverse ? summary.descentMeters : summary.ascentMeters
    }

    private var resolvedDescent: Double? {
        let summary = resolvedTerrainSummary ?? measuredRouteElevation
        return selectedAttemptDirection == .reverse ? summary.ascentMeters : summary.descentMeters
    }

    private var routeInformation: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("About the route", "Om ruten"))
                    .font(.system(.title3, design: .serif).weight(.semibold))
                HStack {
                    Label(routeTypeTitle, systemImage: "arrow.triangle.branch")
                    Spacer(minLength: 4)
                    if let difficulty = publicTrailMetadata?.difficulty, !difficulty.isEmpty {
                        Label(difficulty, systemImage: "chart.bar")
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                if let description = publicTrailMetadata?.osmDescription, !description.isEmpty {
                    Text(description).font(.subheadline).foregroundStyle(.secondary)
                }
                Divider()
                directions
                Divider()
                elevationSection
                Divider()
                surfaceSection
                if isPublicTrail {
                    trailDetails
                    if onSelect == nil { similarRoutesButton }
                }
            }
        }
    }

    @ViewBuilder
    private var trailDetails: some View {
        if let metadata = publicTrailMetadata {
            let hasProfile = resolvedProfileSamples.count >= 2
            let rows: [(String, String?, String)] = [
                (tr("Highest", "Høyest"), hasProfile ? nil : metadata.maxElevationMeters.map { String(format: "%.0f m", $0) }, "arrow.up"),
                (tr("Lowest", "Lavest"), hasProfile ? nil : metadata.minElevationMeters.map { String(format: "%.0f m", $0) }, "arrow.down"),
                (tr("Reference", "Referanse"), metadata.reference, "number"),
                (tr("Marking", "Merking"), metadata.symbol, "signpost.right"),
                (tr("Maintained by", "Vedlikeholdes av"), metadata.operatorName, "building.2"),
                (tr("Network", "Rutenett"), metadata.network.map(networkLabel), "point.3.connected.trianglepath.dotted"),
                (tr("Descent", "Fall"), resolvedDescent.map { String(format: "%.0f m", $0) }, "arrow.down.right"),
                (tr("Average grade", "Snittstigning"), metadata.averageGradePercent.map { String(format: "%.1f %%", $0) }, "angle"),
                (tr("Max grade", "Maks stigning"), metadata.maxGradePercent.map { String(format: "%.1f %%", $0) }, "arrow.up.right")
            ]
            let valid = rows.filter { !($0.1 ?? "").isEmpty }
            if !valid.isEmpty {
                DisclosureGroup(tr("More details", "Flere detaljer")) {
                    ForEach(valid.indices, id: \.self) { index in
                        let row = valid[index]
                        trailSourceRow(title: row.0, value: row.1 ?? "", icon: row.2)
                            .padding(.vertical, 5)
                    }
                }
                .font(.subheadline.weight(.medium))
            }
            if metadata.source == "kartverket_turrutebasen" {
                Link("© Kartverket", destination: URL(string: "https://www.kartverket.no")!)
                    .font(.caption)
            } else {
                Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    .font(.caption)
            }
        }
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
                .foregroundStyle(ATHLTHTheme.accentDeep)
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

    private var routeSettings: some View {
        DisclosureGroup(isExpanded: $routeSettingsExpanded) {
            if routeSettingsExpanded {
                VStack(alignment: .leading, spacing: 16) {
                    privacyControls
                    if !isPublicTrail && currentRoute.sharedSourceRouteID == nil {
                        Divider()
                        routeCoverEditor
                    }
                }
                .padding(.vertical, 12)
            }
        } label: {
            Label(tr("Route settings", "Ruteinnstillinger"), systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 12)
    }

    private var privacyControls: some View {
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
            if results.history.contains(where: { ($0.direction ?? .unknown) == .unknown }) {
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

    private var personalResults: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(tr("My performance", "Min prestasjon"))
                        .font(.system(.title3, design: .serif).weight(.semibold))
                    Spacer(minLength: 4)
                    if isSyncingAttempts {
                        ProgressView().controlSize(.small)
                    }
                }
                let progress = results
                let historyCount = progress.history.count
                if let latest = progress.latest, let best = progress.best {
                    if best.id == latest.id {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(tr("Personal best", "Personlig rekord"), systemImage: "medal.fill")
                                    .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTheme.accentDeep)
                                Text(clock(best.durationSeconds)).font(.title.weight(.semibold)).monospacedDigit()
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(tr("Last verified", "Sist godkjent"))
                                Text(latest.startedAt.formatted(date: .abbreviated, time: .omitted))
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        resultTimes(best: best, latest: latest)
                    }
                    if let change = progress.gainSeconds {
                        comparisonLabel(change)
                    }
                    if progress.times.count >= 3 {
                        timeTrend(progress.times)
                    }
                    if onSelect == nil && !ghostCompetitionSetup {
                        ghostMenu(best: best, latest: latest)
                    }
                } else if !isSyncingAttempts {
                    Text(historyCount == 0
                         ? tr("Complete this route with GPS to see your times here.",
                              "Fullfør ruten med GPS for å se tidene dine her.")
                         : tr("No verified time in this direction yet.", "Ingen godkjent tid i denne retningen ennå."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if historyCount > 0 {
                    Divider()
                    Button { showingAllPersonalAttempts = true } label: {
                        HStack {
                            Text(tr("All attempts", "Se alle forsøk"))
                            Spacer()
                            Text(historyCount.formatted()).monospacedDigit()
                            Image(systemName: "chevron.forward").font(.caption.weight(.bold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func resultTimes(best: RouteAttemptRecord, latest: RouteAttemptRecord) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Label(tr("Personal best", "Personlig rekord"), systemImage: "medal.fill")
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                Text(clock(best.durationSeconds)).font(.title2.weight(.semibold)).monospacedDigit()
                Text(best.startedAt.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                Label(tr("Last verified", "Sist godkjent"), systemImage: "stopwatch")
                Text(clock(latest.durationSeconds)).font(.title2.weight(.semibold)).monospacedDigit()
                Text(latest.startedAt.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption.weight(.medium))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func comparisonLabel(_ change: Double) -> some View {
        let delta = change.rounded()
        let suffix = delta > 0 ? tr(" faster than last time", " raskere enn sist")
                               : tr(" slower than last time", " saktere enn sist")
        return Text(delta == 0 ? tr("Same time as before", "Samme tid som sist") : clock(abs(delta)) + suffix)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
    }

    private func timeTrend(_ times: [Double]) -> some View {
        let fastest = times.min() ?? 0
        let span = (times.max() ?? fastest) - fastest
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("Last \(times.count) attempts · faster times higher", "Siste \(times.count) forsøk · raskeste tid øverst"))
                .font(.caption).foregroundStyle(.secondary)
            GeometryReader { proxy in
                Path { path in
                    for (i, time) in times.enumerated() {
                        let x = CGFloat(i) / CGFloat(max(times.count - 1, 1))
                        let y = span > 0 ? CGFloat((time - fastest) / span) : 0.5
                        let point = CGPoint(x: x * proxy.size.width, y: 4 + y * (proxy.size.height - 8))
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                }
                .stroke(ATHLTHTheme.accentDeep, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 54)
            .padding(10)
            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Times from oldest to newest", "Tider fra eldst til nyest"))
            .accessibilityValue(times.map(clock).joined(separator: ", "))
        }
    }

    private var leaderboardCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 12) {
                let rankings = results.rankings
                let topThree = Array(rankings.prefix(3))
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "Leaderboard", norwegian: "Ledertavle"
                        ))
                        .font(.system(.title3, design: .serif).weight(.semibold))

                        Text(
                            leaderboardSubtitle
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if leaderboardAvailable && rankings.count > 3 {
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
                            tr("Rankings are disabled for this trail.", "Rangering er slått av for denne ruten.")
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else if topThree.isEmpty {
                    Text(
                        tr("GPS-verified direction and at least 85% route match are required.",
                           "Bekreftet GPS-retning og minst 85 % rutesamsvar kreves for å få en plassering.")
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
                                rank: index + 1, emphasize: attempt.userID == session.profile.userID
                            )

                            if index < topThree.count - 1 {
                                Divider()
                            }
                        }
                    }

                    if let index = rankings.firstIndex(where: { $0.userID == session.profile.userID }), index >= 3 {
                        Divider()
                        leaderboardRow(rankings[index], rank: index + 1, emphasize: true)
                    }
                }
                if onSelect == nil {
                    let challengeRoute = savedCopy ?? currentRoute
                    NavigationLink {
                        ChallengeCreationView(preselectedRouteID: challengeRoute.id)
                    } label: {
                        Label(tr("Challenge a friend", "Utfordre en venn"), systemImage: "trophy")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                }
            }
        }
    }

    @MainActor private func saveRouteCopy() async {
        guard !routeWriteBusy, savedCopy == nil else { return }
        let owner = session.profile.userID
        let candidate = currentRoute
        savingRouteCopy = true
        defer { savingRouteCopy = false }
        if let marketplaceAccessCheck, !(await marketplaceAccessCheck()) { return }
        guard !Task.isCancelled, owner == session.profile.userID,
              candidate.id == currentRoute.id, savedCopy == nil else { return }
        session.saveSharedRoute(candidate, sourceOwnerID: candidate.ownerID, sourceRouteID: candidate.id)
        onMarketplaceDownload?()
    }

    /// The ids a star for this route can be stored under: the route itself,
    /// and the original it was copied from.
    private var favoriteRouteIDs: [UUID] {
        [currentRoute.id, currentRoute.sharedSourceRouteID].compactMap { $0 }
    }

    private var isFavoriteRoute: Bool {
        favoriteRouteIDs.contains { favorites.isFavorite(.route, itemID: $0.uuidString) }
    }

    private var favoriteButton: some View {
        Button {
            toggleRouteFavorite()
        } label: {
            Image(systemName: isFavoriteRoute ? "star.fill" : "star")
                .foregroundStyle(isFavoriteRoute ? Color.yellow : ATHLTHTheme.accentDeep)
        }
        .disabled(routeWriteBusy)
        .accessibilityLabel(isFavoriteRoute
            ? tr("Remove from favourites", "Fjern fra favoritter")
            : tr("Add to favourites", "Legg til i favoritter"))
        .accessibilityIdentifier("route-favorite")
    }

    /// Starring someone else's route also keeps a copy under My Routes, so it
    /// is there without the original. Removing the star removes that copy,
    /// unless it was downloaded for use offline.
    private func toggleRouteFavorite() {
        if isFavoriteRoute {
            for id in favoriteRouteIDs where favorites.isFavorite(.route, itemID: id.uuidString) {
                favorites.toggle(.route, itemID: id.uuidString, title: currentRoute.title, icon: "map")
            }
            if !isOwner, let savedCopy, !downloaded.has(currentRoute) {
                session.deleteSavedRoute(savedCopy.id)
            }
        } else {
            let id = isOwner ? currentRoute.id : (currentRoute.sharedSourceRouteID ?? currentRoute.id)
            favorites.toggle(.route, itemID: id.uuidString, title: currentRoute.title, icon: "map")
            if isOwner {
                session.saveWorkoutRoute(currentRoute.id)
            } else if savedCopy == nil {
                Task { await saveRouteCopy() }
            }
        }
    }

    private var similarRoutesButton: some View {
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
                        english: "Similar routes",
                        norwegian: "Lignende ruter"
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

    private func ghostMenu(best: RouteAttemptRecord, latest: RouteAttemptRecord) -> some View {
        Menu {
            Button {
                Task { await startGhostRace(attempt: best) }
            } label: {
                Label(tr("Personal best", "Personlig rekord"), systemImage: "medal")
            }
            if latest.id != best.id {
                Button {
                    Task { await startGhostRace(attempt: latest) }
                } label: {
                    Label(tr("Last verified time", "Siste godkjente tid"), systemImage: "stopwatch")
                }
            }
            Button { showingTargetGhost = true } label: {
                Label(tr("Target time", "Velg sluttid"), systemImage: "timer")
            }
            .disabled(settings.trainingDeviceProvider != .appleWatch || !watchConnection.isReady)
        } label: {
            Label(tr("Race a time", "Konkurrer mot en tid"), systemImage: "flag.checkered")
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .disabled(startingGhostAttemptID != nil || phoneWorkout.active != nil)
    }

    private var fullLeaderboard: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if results.rankings.isEmpty {
                    ContentUnavailableView(
                        tr("No leaderboard yet", "Ingen plasseringer ennå"),
                        systemImage: "trophy",
                        description: Text(
                            tr("At least 85% route match is required.", "Minst 85 % rutesamsvar kreves.")
                        )
                    )
                    .padding(.top, 60)
                } else {
                    ForEach(
                        Array(results.rankings.enumerated()),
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
                    ? tr("You", "Du")
                        : attempt.athleteName
                )
                .font(.subheadline.weight(.semibold))

                Text(
                    String(
                        format: tr("%.0f%% match · %.2f km", "%.0f %% samsvar · %.2f km"),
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
            Image(systemName: attempt.activityType == "walking" ? "figure.walk" : "figure.run")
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

                Text(String(format: tr("%.0f%% GPS match", "%.0f %% GPS-samsvar"), attempt.routeMatchPercent))
                    .font(.caption).foregroundStyle(.secondary)
                if let deviation = attempt.averageDeviationMeters, deviation.isFinite {
                    Text(String(format: tr("%.0f m average deviation", "%.0f m i snittavvik"), deviation))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !attempt.leaderboardEligible || (attempt.direction ?? .unknown) == .unknown {
                    Text(tr("Not ranked", "Ikke rangert")).font(.caption2).foregroundStyle(.secondary)
                }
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
                    .font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.8)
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
        if isPublicTrail { return tr("Best time per athlete", "Beste tid per utøver") }
        switch currentRoute.visibility {
        case .privateOnly: return tr("Only visible to you", "Bare synlig for deg")
        case .friends: return tr("You and your friends", "Du og vennene dine")
        case .publicProfile: return tr("ATHLTH community", "ATHLTH-fellesskapet")
        }
    }

    private var resultsKey: String? {
        guard resultsRequested || ghostCompetitionSetup else { return nil }
        return currentRoute.id.uuidString + session.profile.userID.uuidString
    }

    private func prepareRouteData() async {
        if ATHLTHRouteDetailsPolicy.cleanedSurfaces(currentRoute.surfacePercentages ?? [:]).isEmpty {
            kartverketSurface = ATHLTHRouteDetailsPolicy.kartverketSurface(
                for: currentRoute, candidates: publicTrailDiscovery.trails)
        }
        guard ATHLTHNetworkAvailability.permitsNetworkAttempt else { return }
        if isPublicTrail {
            publicTrailMetadata =
                await publicTrailDiscovery.trail(
                    id: publicTrailID
                )
        } else if isOwner && currentRoute.sharedSourceRouteID == nil {
            // Reading details must not rewrite an approved publication or
            // republish stale local visibility. Uploads remain explicit.
            await checkRoutePublication(retryUpload: false)
        }
    }

    private func loadAttempts(forceHealthSync: Bool = false) async {
        if isPublicTrail {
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
        guard seconds.isFinite, seconds > 0, seconds < Double(Int.max) else { return "–" }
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
            return tr("Local", "Lokalt")
        case "rwn":
            return tr("Regional", "Regionalt")
        case "nwn":
            return tr("National", "Nasjonalt")
        case "iwn":
            return tr("International", "Internasjonalt")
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
                routePublicationStatus = await discovery.publishAndCheck(updated)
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
                routePublicationStatus = await discovery.publishAndCheck(updated)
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
                ATHLTHLocalization.choose(english: "Finish the active iPhone workout before starting Ghost Race.", norwegian: "Avslutt den aktive økten på iPhone før du starter Ghost Race.")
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
            return ATHLTHLocalization.choose(english: "Only me", norwegian: "Bare meg")
        case .friends:
            return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        case .publicProfile:
            return ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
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
        guard duration.isFinite, duration < Double(Int.max), duration >= 0 else { return "–" }
        let seconds = Int(duration.rounded())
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

}
