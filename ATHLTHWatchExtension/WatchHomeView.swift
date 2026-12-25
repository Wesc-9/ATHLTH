import SwiftUI

private enum WatchShortcutDestination: Hashable {
    case routes, ghostRace, favoriteWorkouts, favoriteRoutes, sent, planned, recommendation, dailyForm, connection, walking, running, other, motion
}

/// Turn the Digital Crown to move between them.
private enum WatchHomePage: String, Hashable {
    case today, start, workouts

    static var first: WatchHomePage {
        #if DEBUG
        // Lets a simulator screenshot open a given page.
        if let name = UserDefaults.standard.string(forKey: "athlth.debug.watchHomePage"),
           let page = WatchHomePage(rawValue: name) { return page }
        #endif
        return .today
    }
}

struct WatchHomeView: View {
    @EnvironmentObject private var routeStore: WatchRouteStore
    @EnvironmentObject private var workoutManager: WatchWorkoutManager
    @State private var shortcutPath: [WatchShortcutDestination] = []
    @State private var homePage = WatchHomePage.first
    @State private var launchError: String?
    @State private var selectedSharedLobby: WatchSharedLobbyReference?

    /// "Today 18:00". The year only takes up space on a small screen.
    private func when(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return tr("Today", "I dag") + " " + time }
        if Calendar.current.isDateInTomorrow(date) { return tr("Tomorrow", "I morgen") + " " + time }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var dashboard: WatchHomeDashboardTransfer? {
        guard let value = routeStore.homeDashboard,
              value.ownerID == routeStore.companionAccountID else { return nil }
        return value
    }

    private var recommendation: WatchHomeDashboardTransfer? {
        guard let dashboard, dashboard.isCurrent(for: routeStore.companionAccountID) else { return nil }
        return dashboard
    }

    private var dailyForm: WatchDailyFormTransfer? {
        guard let form = dashboard?.dailyForm, form.isCurrent() else { return nil }
        return form
    }

    private var upcoming: [WatchTodayWorkoutTransfer] {
        let start = Calendar.current.startOfDay(for: Date())
        var seen = Set<UUID>()
        return routeStore.todayWorkouts.filter {
            ($0.scheduledStart ?? Date()) >= start &&
            routeStore.canLaunchTodayWorkout($0.workoutID) &&
            seen.insert($0.workoutID).inserted
        }.sorted { ($0.scheduledStart ?? start) < ($1.scheduledStart ?? start) }
    }

    private var sharedLobbies: [WatchSharedLobbyReference] {
        var seen = Set<UUID>()
        return (dashboard?.sharedLobbies ?? []).filter {
            seen.insert($0.sourceWorkoutID).inserted
        }.sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
    }

    private var sent: [WatchPreparedWorkoutTransfer] {
        WatchHomeSentQueue.visible(routeStore.sentWorkouts, owner: routeStore.companionAccountID)
            .filter { $0.plannedSessionID.map { routeStore.canLaunchTodayWorkout($0) } ?? true }
    }

    var body: some View {
        NavigationStack(path: $shortcutPath) {
            Group {
                if workoutManager.saveNeedsRetry {
                    ScrollView {
                        VStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(WatchNightTheme.warning)
                            Text(tr("Workout not saved", "Økten er ikke lagret")).font(.headline)
                            if let message = workoutManager.errorMessage { Text(message).font(.caption2) }
                            Button(tr("Retry save", "Prøv å lagre igjen")) { workoutManager.retryOriginalSave() }
                                .buttonStyle(WatchPrimaryButtonStyle())
                        }
                        .multilineTextAlignment(.center)
                    }
                } else if workoutManager.prioritizesCheckpointRecovery {
                    ProgressView(tr("Resuming workout…", "Gjenopptar økt …"))
                        .foregroundStyle(WatchNightTheme.ink)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    homePages
                }
            }
            .background {
                // The home pages bring their own full-screen backgrounds.
                // A colour here would cover them.
                if !showsHomePages { WatchNightTheme.canvas.ignoresSafeArea() }
            }
            .foregroundStyle(WatchNightTheme.ink)
            .navigationDestination(for: WatchShortcutDestination.self) { target in
                switch target {
                case .routes: WatchRoutesListView()
                case .ghostRace: WatchGhostRaceShortcutView()
                case .other: WatchWorkoutStartView(route: nil, otherActivitiesOnly: true)
                case .favoriteWorkouts: favoriteWorkoutsPage
                case .favoriteRoutes: favoriteRoutesPage
                case .sent: sentPage
                case .planned: plannedPage
                case .recommendation: recommendationPage
                case .dailyForm: dailyFormPage
                case .connection: connectionPage
                case .walking: activityPage(.walking)
                case .running: activityPage(.running)
                case .motion: WatchMotionSettingsView()
                }
            }
        }
        .modifier(ATHLTHWatchNavigationHandler { target in
            // Keep the active workout visible; a shortcut must not interrupt it.
            guard !workoutManager.isWorkoutPresented,
                  !workoutManager.prioritizesCheckpointRecovery else { return }
            switch target {
            case "today": shortcutPath = [.planned]
            case "dailyForm": shortcutPath = [.dailyForm]
            case "sent": shortcutPath = [.sent]
            case "ghost": shortcutPath = [.ghostRace]
            case "favorites": shortcutPath = [.favoriteWorkouts]
            default: break
            }
        })
        .onAppear {
            // Do not tie HealthKit recovery to the home view's lifetime:
            // presenting the live cover can make Home disappear.
            Task { @MainActor in
                await workoutManager.resumeCheckpointIfNeeded()
                if !workoutManager.isWorkoutPresented,
                   !workoutManager.recoveryInProgress {
                    routeStore.requestTodayWorkoutSnapshot()
                }
            }
        }
        .onOpenURL { url in
            guard url.scheme == "athlth-watch", !workoutManager.isWorkoutPresented,
                  !workoutManager.recoveryInProgress,
                  !workoutManager.prioritizesCheckpointRecovery else { return }
            switch url.host {
            case "home": shortcutPath.removeAll(); homePage = .today; routeStore.requestTodayWorkoutSnapshot()
            case "today": shortcutPath = [.planned]
            case "daily-form": shortcutPath = [.dailyForm]; routeStore.requestTodayWorkoutSnapshot()
            case "sent": shortcutPath = [.sent]
            case "quick-run": quickStart(.running)
            case "quick-strength": quickStart(.strength)
            case "quick-walk": quickStart(.walking)
            case "routes": shortcutPath = [.routes]
            case "ghost-race": shortcutPath = [.ghostRace]
            default: break
            }
        }
        .onChange(of: workoutManager.saveNeedsRetry) { _, needed in
            if needed { selectedSharedLobby = nil; shortcutPath.removeAll(); launchError = nil }
        }
        .overlay {
            if workoutManager.pendingWorkoutStartAdmissionID != nil && !workoutManager.isWorkoutPresented {
                ProgressView(tr("Checking workout…", "Sjekker økt …"))
                    .font(.caption).padding(12).watchSurface(radius: 14)
            }
        }
        .alert(tr("Workout", "Trening"), isPresented: Binding(
            get: { launchError != nil },
            set: { if !$0 { launchError = nil } }
        )) {
            if workoutManager.stalePhoneActivity != nil {
                Button(tr("iPhone workout ended", "Økten på iPhone er avsluttet")) {
                    workoutManager.confirmPhoneWorkoutEnded()
                }
            }
            Button("OK", role: .cancel) {}
        } message: { Text(launchError ?? "") }
        .onChange(of: workoutManager.stalePhoneActivity) { _, stale in
            if stale != nil {
                launchError = tr("Last known iPhone workout is still active. Confirm only if it ended, then start again.",
                                 "Siste status viser aktiv økt på iPhone. Bekreft bare hvis den er avsluttet, og start på nytt.")
            }
        }
        .onChange(of: routeStore.companionAccountID) { _, _ in
            selectedSharedLobby = nil
            shortcutPath.removeAll()
            launchError = nil
        }
        .sheet(item: $selectedSharedLobby) { reference in
            WatchMinimalSharedLobby(reference: reference)
                .environmentObject(routeStore)
        }
        .onChange(of: workoutManager.state) { _, state in
            if state == .running || state == .paused { selectedSharedLobby = nil }
            if state == .completed || state == .idle { shortcutPath.removeAll(); homePage = .today }
        }
        .fullScreenCover(isPresented: Binding(
            get: { workoutManager.isWorkoutPresented },
            set: { presented in
                if !presented, workoutManager.state == .completed { workoutManager.reset() }
            }
        )) {
            // The workout keeps its own light pages and high-contrast colours.
            WatchActiveWorkoutView()
                .environmentObject(workoutManager)
                .environmentObject(routeStore)
                .environment(\.watchNight, false)
                .environment(\.colorScheme, .light)
                .tint(WatchTheme.actionTint)
        }
        .environment(\.watchNight, true)
        .environment(\.colorScheme, .dark)
        .tint(WatchNightTheme.action)
    }

    private var showsHomePages: Bool {
        !workoutManager.saveNeedsRetry && !workoutManager.prioritizesCheckpointRecovery
    }

    private var homePages: some View {
        TabView(selection: $homePage) {
            todayPage.tag(WatchHomePage.today)
            startPage.tag(WatchHomePage.start)
            workoutsPage.tag(WatchHomePage.workouts)
        }
        .tabViewStyle(.verticalPage)
        .navigationTitle(homeTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if homePage == .today {
                ToolbarItem(placement: .topBarLeading) { formButton }
            }
        }
    }

    private var homeTitle: String {
        switch homePage {
        case .today: ""
        case .start: tr("Start", "Start økt")
        case .workouts: tr("Workouts", "Øktene dine")
        }
    }

    private var formButton: some View {
        Button { shortcutPath.append(.dailyForm) } label: {
            ZStack {
                Circle().stroke(WatchNightTheme.track, lineWidth: 3)
                if let score = dailyForm?.validScore {
                    Circle().trim(from: 0, to: CGFloat(score) / 100)
                        .stroke(formTint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(dailyForm?.validScore.map(String.init) ?? "–")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.white)
                    .privacySensitive()
            }
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Daily form", "Dagens form"))
        .accessibilityValue(dailyForm?.validScore.map { String($0) + " / 100" } ?? tr("Unavailable", "Ikke tilgjengelig"))
    }

    // MARK: First page

    private var firstPage: ATHLTHWatchHomeFirstPage {
        .choose(planned: upcoming, shared: sharedLobbies, sent: sent,
                recommended: recommendation?.recommendation)
    }

    private var todayPage: some View {
        let content = firstPage
        // Larger text sizes scroll instead of being cut off.
        return ViewThatFits(in: .vertical) {
            todayDetails(content)
            ScrollView { todayDetails(content) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .scenePadding(.horizontal)
        #if DEBUG
        // Trial on the picture branch only: the same photo placed inside the page.
        .background {
            if UserDefaults.standard.bool(forKey: "athlth.debug.watchBackdropInside") {
                WatchHomeBackdrop(kind: content.kind)
            }
        }
        #endif
        .containerBackground(for: .tabView) { WatchHomeBackdrop(kind: content.kind) }
    }

    private func todayDetails(_ content: ATHLTHWatchHomeFirstPage) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(todayEyebrow(content))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WatchNightTheme.accent)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(todayTitle(content))
                .font(.title2.weight(.semibold))
                .lineLimit(2).minimumScaleFactor(0.65)
            if let notice = homeNotice {
                Button { shortcutPath.append(.connection) } label: {
                    Label(notice, systemImage: "exclamationmark.circle")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(WatchNightTheme.warning)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if let detail = todayDetail(content) {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Button { open(content) } label: {
                if case .shared = content {
                    Text(tr("Open", "Åpne"))
                } else {
                    Label(tr("Start", "Start"), systemImage: "play.fill")
                }
            }
            .buttonStyle(WatchPrimaryButtonStyle())
            .padding(.top, 7)
            .accessibilityHint(todayTitle(content))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { WatchHomeTextShade() }
    }

    /// Being away from the phone is normal, so only real problems are shown.
    private var homeNotice: String? {
        if workoutManager.errorMessage != nil { return tr("See status", "Se status") }
        if routeStore.companionAccountID == nil { return tr("Open ATHLTH on iPhone", "Åpne ATHLTH på iPhone") }
        return nil
    }

    private func todayEyebrow(_ content: ATHLTHWatchHomeFirstPage) -> String {
        switch content {
        case .planned(let workout): workout.scheduledStart.map(when) ?? tr("Planned", "Planlagt")
        case .shared(let reference): reference.scheduledStart.map(when) ?? tr("Shared workout", "Fellesøkt")
        case .sent: tr("Sent from iPhone", "Sendt fra iPhone")
        case .recommended: tr("Recommended today", "Anbefalt i dag")
        case .freeRun: tr("Nothing planned", "Ingen planlagt økt")
        }
    }

    private func todayTitle(_ content: ATHLTHWatchHomeFirstPage) -> String {
        content.title ?? tr("Free run", "Fri løpetur")
    }

    private func todayDetail(_ content: ATHLTHWatchHomeFirstPage) -> String? {
        switch content {
        case .planned(let workout):
            var parts: [String] = []
            if let minutes = workout.durationMinutes, minutes > 0 { parts.append("\(minutes) min") }
            if let kilometers = workout.distanceKilometers, kilometers > 0 {
                parts.append(kilometers.formatted(.number.precision(.fractionLength(0...1))) + " km")
            }
            return parts.isEmpty ? workout.kind.title : parts.joined(separator: ", ")
        case .shared(let reference):
            return reference.scheduledStart == nil ? nil : tr("Shared workout", "Fellesøkt")
        case .sent(let recipe), .recommended(let recipe):
            return recipe.summary.isEmpty ? recipe.kind.title : recipe.summary
        case .freeRun:
            return nil
        }
    }

    private func open(_ content: ATHLTHWatchHomeFirstPage) {
        let ready = routeStore.automaticStartCountdownSeconds == nil && workoutManager.canAcceptPreparedWorkout()
        switch content {
        case .planned(let workout):
            if ready, let recipe = ATHLTHWatchTodayLaunchAdapter.prepared(from: workout) { launch(recipe) }
            else { shortcutPath.append(.planned) }
        case .shared(let reference): selectedSharedLobby = reference
        case .sent(let recipe): if ready { launch(recipe) } else { shortcutPath.append(.sent) }
        case .recommended(let recipe): if ready { launch(recipe) } else { shortcutPath.append(.recommendation) }
        case .freeRun: quickStart(.running)
        }
    }

    // MARK: Start a workout

    private var startPage: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                startTile(tr("Run", "Løping"), "figure.run") { shortcutPath.append(.running) }
                startTile(tr("Strength", "Styrke"), "dumbbell.fill") { quickStart(.strength) }
            }
            HStack(spacing: 6) {
                startTile(tr("Walk", "Gå"), "figure.walk") { shortcutPath.append(.walking) }
                startTile(tr("Other", "Andre"), "square.grid.2x2") { shortcutPath.append(.other) }
                    .accessibilityLabel(tr("Other workouts", "Andre økter"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scenePadding(.horizontal)
        .containerBackground(WatchNightTheme.canvas, for: .tabView)
    }

    private func startTile(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: icon).font(.system(size: 25, weight: .medium))
                    .frame(height: 28)
                Spacer(minLength: 0)
                Text(title).font(.body.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 13).padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(WatchNightTheme.tile, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Your workouts

    private var workoutsPage: some View {
        ScrollView {
            VStack(spacing: 6) {
                workoutsRow(.planned, icon: "calendar", title: tr("Planned", "Planlagt"),
                            count: upcoming.count + sharedLobbies.count)
                workoutsRow(.favoriteWorkouts, icon: "star", title: tr("Favorites", "Favoritter"))
                workoutsRow(.sent, icon: "applewatch", title: tr("Sent here", "Sendt hit"), count: sent.count)
                workoutsRow(.favoriteRoutes, icon: "map", title: tr("Routes", "Ruter"))
                workoutsRow(.recommendation, icon: "bolt", title: tr("Recommended", "Anbefalt"))
                workoutsRow(.motion, icon: "gyroscope", title: "ATHLTH Motion")
                workoutsRow(.connection, icon: routeStore.companionLinked ? "iphone" : "iphone.slash",
                            title: tr("Connection", "Tilkobling"))
                    .accessibilityValue(routeStore.companionLinked
                        ? tr("Connected", "Tilkoblet") : tr("Offline", "Frakoblet"))
            }
            .scenePadding(.horizontal)
            .padding(.bottom, 8)
        }
        .containerBackground(WatchNightTheme.canvas, for: .tabView)
    }

    private func workoutsRow(_ destination: WatchShortcutDestination, icon: String, title: String,
                             count: Int = 0) -> some View {
        Button { shortcutPath.append(destination) } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.body)
                    .foregroundStyle(WatchNightTheme.accent).frame(width: 24)
                Text(title).font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if count > 0 {
                    Text(String(count)).font(.body).monospacedDigit()
                        .foregroundStyle(WatchNightTheme.secondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .watchSurface(radius: 23)
            .contentShape(Capsule())
        }.buttonStyle(.plain)
    }

    private func quickStart(_ kind: WatchWorkoutKind) {
        Task { await workoutManager.start(kind: kind) }
    }

    private func launch(_ recipe: WatchPreparedWorkoutTransfer) {
        if let source = recipe.sharedLobbySourceID {
            selectedSharedLobby = .init(sourceWorkoutID: source, title: recipe.title, scheduledStart: nil)
            return
        }
        Task {
            if await routeStore.launchPreparedWorkout(recipe, manager: workoutManager) {
                shortcutPath.removeAll()
            } else {
                if workoutManager.stalePhoneActivity == nil {
                    launchError = workoutManager.errorMessage ?? tr("Check the route and active workout.", "Kontroller ruten og eventuell aktiv økt.")
                }
            }
        }
    }

    private func recipeRow(_ recipe: WatchPreparedWorkoutTransfer) -> some View {
        let ready = (recipe.sharedLobbySourceID != nil || recipe.routeID == nil || recipe.routeID.flatMap { routeStore.route(with: $0) } != nil)
            && routeStore.automaticStartCountdownSeconds == nil && workoutManager.canAcceptPreparedWorkout()
        return VStack(spacing: 3) {
        Button { launch(recipe) } label: {
            HStack(spacing: 8) {
                Image(systemName: recipe.kind.systemImage).foregroundStyle(WatchNightTheme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(recipe.title).font(.headline).lineLimit(2)
                    Text(recipe.sharedLobbySourceID == nil ? recipe.summary : tr("Shared workout", "Fellesøkt"))
                        .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                }
                Spacer(minLength: 2)
                Image(systemName: ready ? "play.circle.fill" : "arrow.triangle.2.circlepath")
            }.padding(9).watchSurface(radius: 12)
        }.buttonStyle(.plain).disabled(!ready).opacity(ready ? 1 : 0.6)
            if recipe.sharedLobbySourceID == nil && ATHLTHWorkoutKitExportPolicy.canExport(recipe) {
                WatchWorkoutKitExportButton(recipe: recipe, canOpen: {
                    routeStore.companionAccountID != nil &&
                    (recipe.ownerID == nil || recipe.ownerID == routeStore.companionAccountID) &&
                    routeStore.automaticStartCountdownSeconds == nil &&
                    workoutManager.canAcceptPreparedWorkout() &&
                    workoutManager.companionWorkoutActivity?.isActive != true
                })
            }
        }
    }

    private func page<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        ScrollView { VStack(spacing: 7) { content() }.padding(6) }
            .background(WatchNightTheme.canvas.ignoresSafeArea())
            .foregroundStyle(WatchNightTheme.ink).navigationTitle(title)
    }

    private func empty(_ message: String) -> some View {
        Text(message).font(.caption).multilineTextAlignment(.center).padding(12)
            .frame(maxWidth: .infinity).watchSurface()
    }

    private var plannedPage: some View {
        page(tr("Upcoming", "Planlagte økter")) {
            let shared = sharedLobbies
            if upcoming.isEmpty && shared.isEmpty { empty(tr("No upcoming Watch-ready workouts.", "Ingen kommende økter klare for Watch.")) }
            ForEach(shared) { reference in
                Button { selectedSharedLobby = reference } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(reference.title, systemImage: "person.2").font(.headline).lineLimit(2)
                        if let date = reference.scheduledStart {
                            Text(when(date)).font(.caption2)
                        }
                        Text(tr("Shared workout", "Fellesøkt")).font(.caption2)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(9).watchSurface(radius: 12)
                }.buttonStyle(.plain)
            }
            ForEach(upcoming, id: \.workoutID) { workout in
                if let recipe = ATHLTHWatchTodayLaunchAdapter.prepared(from: workout) {
                    if let date = workout.scheduledStart {
                        Text(when(date)).font(.caption2)
                    }
                    recipeRow(recipe)
                }
            }
        }
    }

    private var sentPage: some View {
        page(tr("Sent to Watch", "Sendt til klokken")) {
            if !sent.isEmpty {
                ForEach(sent, id: \.id) { workout in recipeRow(workout) }
                if let countdown = routeStore.automaticStartCountdownSeconds { Text("\(countdown)s").font(.headline) }
            } else {
                empty(tr("Send a workout from ATHLTH on your iPhone.", "Send en treningsøkt fra ATHLTH på iPhone."))
            }
        }
    }

    private var favoriteWorkoutsPage: some View {
        page(tr("Favorite workouts", "Favorittøkter")) {
            let favorites = dashboard?.favorites ?? []
            if favorites.isEmpty { empty(tr("No favorite workouts synced.", "Ingen synkroniserte favorittøkter.")) }
            ForEach(favorites) { favorite in
                if let recipe = favorite.recipe { recipeRow(recipe) }
                else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(favorite.title).font(.headline)
                        Text(tr("Open on iPhone", "Åpne på iPhone")).font(.caption2)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(9).watchSurface()
                }
            }
        }
    }

    private var favoriteRoutesPage: some View {
        page(tr("Favorite routes", "Favorittruter")) {
            let ids = Set(dashboard?.favoriteRouteIDs ?? [])
            let routes = routeStore.routes.filter { ids.contains($0.id) }
            if routes.isEmpty { empty(tr("No favorite routes synced.", "Ingen synkroniserte favorittruter.")) }
            ForEach(routes) { route in
                NavigationLink { WatchRouteDetailView(route: route) } label: {
                    Label(route.title, systemImage: "map").font(.subheadline).padding(8).watchSurface()
                }.buttonStyle(.plain)
            }
            link(.routes, tr("All routes", "Alle ruter"), "map")
        }
    }

    private var recommendationPage: some View {
        page(tr("Recommended", "Anbefalt økt")) {
            if let recipe = recommendation?.recommendation { recipeRow(recipe) }
            else if let title = recommendation?.recommendationTitle {
                empty(title + "\n" + (recommendation?.recommendationDetail ?? ""))
            } else { empty(tr("No current recommendation.", "Ingen aktuell anbefaling.")) }
        }
    }

    private func link(_ destination: WatchShortcutDestination, _ title: String, _ icon: String) -> some View {
        Button { shortcutPath.append(destination) } label: {
            HStack { Label(title, systemImage: icon); Spacer(); Image(systemName: "chevron.right").font(.caption2) }
                .font(.caption.weight(.semibold)).padding(9).watchSurface()
        }.buttonStyle(.plain)
    }

    private var formTint: Color {
        switch dailyForm?.state {
        case "recover": return WatchNightTheme.danger
        case "takeItEasy": return WatchNightTheme.warning
        default: return .white
        }
    }

    private func formStateTitle(_ state: String) -> String {
        switch state {
        case "ready": return tr("Ready", "God form")
        case "balanced": return tr("Balanced", "Balansert")
        case "takeItEasy": return tr("Take it easier", "Ta det roligere")
        case "recover": return tr("Prioritize recovery", "Prioriter restitusjon")
        default: return tr("Building baseline", "Bygger grunnlag")
        }
    }

    private func formMetric(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(WatchNightTheme.accent).frame(width: 18)
            Text(title).font(.caption)
            Spacer(minLength: 2)
            Text(value).font(.caption.weight(.semibold)).monospacedDigit()
        }.padding(8).watchSurface(radius: 11)
    }

    private func formNumber(_ value: Double?, suffix: String) -> String {
        guard let value, value.isFinite, value > 0, value < Double(Int.max) else { return "–" }
        return "\(Int(value.rounded())) \(suffix)"
    }

    private func sleepText(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0, seconds < 48 * 3600 else { return "–" }
        let minutes = Int(seconds / 60)
        let hourUnit = ATHLTHLocalization.choose(english: "h", norwegian: "t")
        return "\(minutes / 60)\(hourUnit) \(minutes % 60)m"
    }

    private var dailyFormPage: some View {
        page(tr("Daily form", "Dagens form")) {
            if let form = dailyForm {
                VStack(spacing: 5) {
                    ZStack {
                        Circle().stroke(WatchNightTheme.track, lineWidth: 5)
                        if let score = form.validScore {
                            Circle().trim(from: 0, to: CGFloat(score) / 100)
                                .stroke(formTint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        VStack(spacing: 0) {
                            Text(form.validScore.map(String.init) ?? "–")
                                .font(.system(size: 32, weight: .semibold, design: .rounded))
                            Text("/100").font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                        }
                    }.frame(width: 74, height: 74)
                    Text(formStateTitle(form.state)).font(.headline).multilineTextAlignment(.center)
                    if let advice = form.advice { Text(advice).font(.caption2).multilineTextAlignment(.center) }
                }.frame(maxWidth: .infinity).padding(10).watchSurface(radius: 15)
                formMetric(tr("Recovery", "Restitusjon"), form.measuredScore.map { "\($0)/100" } ?? "–", "heart.fill")
                formMetric(tr("Sleep", "Søvn"), sleepText(form.sleepSeconds), "moon.zzz.fill")
                formMetric("HRV", formNumber(form.hrvMilliseconds, suffix: "ms"), "waveform.path.ecg")
                formMetric(tr("Resting HR", "Hvilepuls"), formNumber(form.restingHeartRate, suffix: "bpm"), "heart")
                formMetric(tr("Training load", "Belastning"), form.trainingLoadRatio.flatMap { $0.isFinite && $0 > 0 ? String(format: "%.2f×", $0) : nil } ?? "–", "chart.bar.fill")
                if form.validScore == nil {
                    empty(tr("Not enough current data for a score.", "Ikke nok aktuelle data til en score."))
                }
                if let explanation = form.explanation { empty(explanation) }
                Text(tr("Updated", "Oppdatert") + " " + form.updatedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
            } else {
                empty(tr("Today's form is not available yet. Open ATHLTH on iPhone to sync.", "Dagens form er ikke tilgjengelig ennå. Åpne ATHLTH på iPhone for å synkronisere."))
            }
            Button { routeStore.requestTodayWorkoutSnapshot() } label: {
                Label(tr("Refresh", "Oppdater"), systemImage: "arrow.clockwise")
            }.font(.caption)
        }
    }

    private func activityPage(_ kind: WatchWorkoutKind) -> some View {
        page(kind == .walking ? tr("Walk", "Gå") : tr("Run", "Løping")) {
            Button { quickStart(kind) } label: {
                Label(tr("Start workout", "Start økt"), systemImage: "play.fill")
            }.buttonStyle(WatchPrimaryButtonStyle())
            WatchPetSelectionButton()
            link(.favoriteRoutes, tr("Favorite routes", "Favorittruter"), "star")
            link(.routes, tr("All routes", "Alle ruter"), "map")
            if kind == .running { link(.ghostRace, "Ghost Race", "figure.run") }
            if let message = workoutManager.errorMessage { empty(message) }
        }
    }

    private var connectionPage: some View {
        page(tr("Connection", "Tilkobling")) {
            if routeStore.companionAccountID == nil {
                empty(tr("Open ATHLTH on your paired iPhone to finish account setup and sync. Once linked, you can train without your iPhone nearby.", "Åpne ATHLTH på den sammenkoblede iPhonen for å fullføre kontooppsett og synkronisering. Når kontoen er tilkoblet, kan du trene uten telefonen i nærheten."))
            } else {
                empty(routeStore.companionLinked ? tr("iPhone connected", "iPhone tilkoblet") : tr("Your workouts are saved locally and queued for sync when iPhone is available.", "Øktene lagres lokalt og synkroniseres når iPhone er tilgjengelig."))
            }
            NavigationLink {
                page(tr("Training sensors", "Treningssensorer")) {
                    Label(tr("Bluetooth heart-rate belt", "Bluetooth-pulsbelte"), systemImage: "heart.text.square")
                        .font(.headline)
                    empty(tr("Pair a compatible belt in Apple Watch Settings → Bluetooth. HealthKit supplies the measured heart rate during the workout; ATHLTH does not create a second connection.", "Koble til et kompatibelt pulsbelte i Innstillinger → Bluetooth på Apple Watch. HealthKit leverer målt puls under økten. ATHLTH oppretter ikke en ekstra tilkobling."))
                    empty(tr("During training, the pulse page shows the latest valid measurement. This does not verify which physical sensor produced it.", "Under trening viser pulssiden siste gyldige måling. Dette bekrefter ikke hvilken fysisk sensor målingen kommer fra."))
                    empty(tr("Other sensors and gym equipment require compatible hardware and separate integration.", "Andre sensorer og treningsapparater krever kompatibelt utstyr og egen integrasjon."))
                }
            } label: {
                Label(tr("Training sensors", "Treningssensorer"), systemImage: "sensor.tag.radiowaves.forward")
                    .font(.caption)
            }
            if let message = workoutManager.errorMessage { empty(message) }
            Button { routeStore.requestTodayWorkoutSnapshot() } label: {
                Label(tr("Sync with iPhone", "Synkroniser med iPhone"), systemImage: "arrow.clockwise")
            }.font(.caption)
        }
    }
}

private struct WatchRoutesListView: View {
    @EnvironmentObject private var routeStore: WatchRouteStore

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if routeStore.routes.isEmpty {
                    VStack(spacing: 8) {
                        Image(
                            systemName: "map"
                        )
                        .font(.title2)
                        .foregroundStyle(
                            WatchNightTheme.accent
                        )

                        Text("No routes yet")
                            .font(.headline)

                        Text(
                            "Send a route from ATHLTH on iPhone."
                        )
                        .font(.caption2)
                        .foregroundStyle(
                            WatchNightTheme.secondary
                        )
                        .multilineTextAlignment(
                            .center
                        )
                    }
                    .padding(14)
                    .watchSurface()
                } else {
                    ForEach(
                        routeStore.routes
                    ) { route in
                        NavigationLink {
                            WatchRouteDetailView(
                                route: route
                            )
                        } label: {
                            HStack(
                                spacing: 10
                            ) {
                                ZStack {
                                    Circle()
                                        .fill(
                                            WatchNightTheme.accent
                                                .opacity(
                                                    0.14
                                                )
                                        )
                                        .frame(
                                            width: 36,
                                            height: 36
                                        )

                                    Image(
                                        systemName:
                                            "map.fill"
                                    )
                                    .foregroundStyle(
                                        WatchNightTheme.accent
                                    )
                                }

                                VStack(
                                    alignment:
                                        .leading,
                                    spacing: 2
                                ) {
                                    Text(
                                        route.title
                                    )
                                    .font(
                                        .system(
                                            size: 13,
                                            weight:
                                                .semibold
                                        )
                                    )
                                    .lineLimit(1)

                                    Text(
                                        String(
                                            format:
                                                "%.1f km",
                                            route
                                                .distanceKilometers
                                        )
                                    )
                                    .font(
                                        .system(
                                            size: 10
                                        )
                                    )
                                    .foregroundStyle(
                                        WatchNightTheme.secondary
                                    )
                                }

                                Spacer()

                                Image(
                                    systemName:
                                        "chevron.right"
                                )
                                .font(
                                    .system(
                                        size: 9,
                                        weight:
                                            .semibold
                                    )
                                )
                                .foregroundStyle(
                                    WatchNightTheme.secondary
                                )
                            }
                            .padding(10)
                            .watchSurface()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
        .background(
            WatchNightTheme.canvas
                .ignoresSafeArea()
        )
        .foregroundStyle(
            WatchNightTheme.ink
        )
        .navigationTitle("Routes")
    }
}


private struct ATHLTHWatchNavigationHandler: ViewModifier {
    let navigate: (String) -> Void
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("athlth.watch.navigation.signal.v1",
                store: UserDefaults(suiteName: ATHLTHWatchFaceFormSnapshot.suite))
    private var navigationSignal = ""

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(watchOS 26.0, *) {
            content
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { consumePending() }
                }
                .onChange(of: navigationSignal) { _, _ in
                    if scenePhase == .active { consumePending() }
                }
        } else {
            content
        }
    }

    private func consumePending() {
        let key = "athlth.watch.navigation.pending.v1"
        guard let defaults = UserDefaults(suiteName: ATHLTHWatchFaceFormSnapshot.suite),
              let request = defaults.dictionary(forKey: key) else { return }
        defaults.removeObject(forKey: key)
        guard let target = request["target"] as? String,
              let date = request["date"] as? Double,
              abs(Date().timeIntervalSince1970 - date) < 15 else { return }
        navigate(target)
    }
}


/// Only Ready/Start are actionable. All invitation edits remain on iPhone/iPad.
private struct WatchMinimalSharedLobby: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var routeStore: WatchRouteStore
    let reference: WatchSharedLobbyReference
    @State private var response: WatchSharedLobbyReply?
    @State private var busy = false
    @State private var disconnected = false
    @State private var launchingSince: Date?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(response.map { $0.title.isEmpty ? reference.title : $0.title } ?? reference.title)
                    .font(.headline).lineLimit(3)
                if let physical = response?.physical {
                    Label(physical ? tr("Together in person", "Fysisk sammen") : tr("Separate locations", "Hver for dere"),
                          systemImage: physical ? "person.2" : "location").font(.caption2)
                }
                ForEach(response?.people ?? []) { person in
                    HStack {
                        Text(person.name).lineLimit(1)
                        Spacer()
                        Image(systemName: person.ready ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(person.ready ? Color.green : WatchNightTheme.secondary)
                    }.font(.caption)
                }
                if disconnected {
                    Text(tr("Connect to your iPhone to check the lobby.", "Koble til iPhone for å sjekke lobbyen.")).font(.caption)
                    Button(tr("Retry", "Prøv igjen")) { Task { await load(.status) } }.disabled(busy)
                } else if let response {
                    switch response.phase {
                    case .ready:
                        Button(tr("Ready", "Klar")) { Task { await load(.ready) } }.buttonStyle(.borderedProminent).disabled(busy)
                    case .start:
                        Button(tr("Start", "Start")) { Task { await load(.start) } }.buttonStyle(.borderedProminent).disabled(busy)
                    case .waiting:
                        Label(tr("Waiting for others", "Venter på de andre"), systemImage: "clock").font(.caption)
                    case .countdown:
                        if let start = response.startAt {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(String(max(0, Int(ceil(start.timeIntervalSince(context.date)))))).font(.largeTitle.monospacedDigit())
                            }
                        }
                    case .launching:
                        if let launchingSince, Date().timeIntervalSince(launchingSince) > 20 {
                            Text(tr("Check the workout on your iPhone before trying again.", "Kontroller økten på iPhone før du prøver igjen.")).font(.caption)
                        } else {
                            Label(tr("Starting workout…", "Starter økten…"), systemImage: "figure.run").font(.caption)
                        }
                    case .failed:
                        Text(tr("Workout could not start. Check your iPhone.", "Økten kunne ikke starte. Sjekk iPhone.")).font(.caption)
                    case .ended:
                        Label(tr("Workout ended", "Økten er avsluttet"), systemImage: "checkmark.circle").font(.caption)
                    case .needsApproval:
                        Text(tr("Resolve the invitation on iPhone first.", "Avklar invitasjonen på iPhone først.")).font(.caption)
                    case .needsPhone:
                        Text(tr("Open the shared lobby on iPhone first.", "Åpne felleslobbyen på iPhone først.")).font(.caption)
                    case .unavailable:
                        Text(tr("Lobby unavailable. Checking again…", "Lobby ikke tilgjengelig. Sjekker på nytt…")).font(.caption)
                    }
                } else { ProgressView() }
            }.padding(8)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            var missedReplies = 0
            while !Task.isCancelled {
                await load(.status)
                guard !Task.isCancelled else { return }
                missedReplies = disconnected ? min(3, missedReplies + 1) : 0
                if response?.phase == .failed || response?.phase == .ended { break }
                // Poll only while the lobby is visible. Close to the actual
                // start time, use a shorter cadence to reduce relay latency.
                let delay = response?.phase == .countdown ? 1 : 3 * max(1, missedReplies)
                do { try await Task.sleep(for: .seconds(delay)) } catch { break }
            }
        }
    }

    @MainActor private func load(_ action: WatchSharedLobbyRequest.Action) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let reply = await routeStore.requestSharedLobby(reference, action: action)
        guard !Task.isCancelled else { return }
        disconnected = reply == nil
        if reply?.phase == .launching {
            if launchingSince == nil { launchingSince = Date() }
        } else if reply != nil {
            launchingSince = nil
        }
        response = reply
    }
}
